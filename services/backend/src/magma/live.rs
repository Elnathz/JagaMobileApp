use std::{collections::HashMap, time::Duration};

use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use chacha20poly1305::{
    aead::{Aead, KeyInit},
    ChaCha20Poly1305, Nonce,
};
use rand::RngCore;
use reqwest::{redirect::Policy as RedirectPolicy, StatusCode};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use sqlx::PgPool;
use time::{
    format_description::{self, well_known::Rfc3339},
    OffsetDateTime, PrimitiveDateTime,
};
use uuid::Uuid;

use crate::{
    config::{LiveMagmaConfig, MagmaMode},
    magma::{
        login_cooldown_elapsed, record_report_version_if_changed, reserve_official_quota,
        Freshness, NormalizedReport, LOGIN_FAILURE_BACKOFF_SECONDS,
        MAX_FAILED_LOGIN_ATTEMPTS_PER_HOUR, MIN_LOGIN_INTERVAL_SECONDS, MIN_POLL_INTERVAL_SECONDS,
    },
};

pub const LIVE_GLOBAL_CACHE_KEY: &str = "magma_sync:live:global";
pub const OFFICIAL_ATTRIBUTION: &str = "MAGMA Indonesia, PVMBG";
pub const OFFICIAL_DISCLAIMER: &str = "JAGA bukan kanal peringatan resmi PVMBG";
const TOKEN_REFRESH_MARGIN_SECONDS: i64 = 60;
const DEFAULT_RETRY_AFTER_SECONDS: i64 = 60;
const HTTP_TIMEOUT_SECONDS: u64 = 15;

#[derive(Debug, thiserror::Error)]
pub enum LiveSyncError {
    #[error("upstream credential is marked disabled (403)")]
    CredentialDisabled,
    #[error("login cooldown active (max 1 login per hour)")]
    LoginCooldownActive,
    #[error("login retry backoff active (retry_after_secs={retry_after_secs})")]
    LoginRetryBackoff { retry_after_secs: i64 },
    #[error("failed login attempt budget exhausted (max 10 failed attempts per hour)")]
    LoginFailureBudgetExhausted,
    #[error("upstream authentication rejected with status {0}")]
    AuthRejected(u16),
    #[error("upstream rate limited (retry_after_secs={retry_after_secs})")]
    RateLimited { retry_after_secs: i64 },
    #[error("local official quota budget exceeded")]
    QuotaExceeded,
    #[error("upstream HTTP error: {0}")]
    UpstreamHttp(String),
    #[error("upstream payload parse error: {0}")]
    UpstreamParse(String),
    #[error("token encryption/decryption failed")]
    TokenCrypto,
    #[error("database error: {0}")]
    Db(#[from] sqlx::Error),
    #[error("report normalization error: {0}")]
    Normalize(String),
}

#[derive(Debug, Clone, Default)]
pub struct LiveSyncReport {
    pub skipped_fresh_cache: bool,
    pub volcanoes_synced: usize,
    pub reports_processed: usize,
    pub reports_created: usize,
}

#[derive(Debug, Serialize, Deserialize)]
struct StoredTokenPayload {
    token: String,
    expired_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct TokenStateRow {
    encrypted_token_ref: Option<String>,
    last_successful_login_at: Option<OffsetDateTime>,
    failed_login_window_start: Option<OffsetDateTime>,
    failed_login_count: i64,
    next_login_attempt_at: Option<OffsetDateTime>,
    disabled: bool,
}

#[derive(Debug, sqlx::FromRow)]
struct GlobalCacheRow {
    classification: String,
    expires_at: Option<OffsetDateTime>,
    error_code: Option<String>,
}

#[derive(Debug, Deserialize)]
struct MagmaLoginResponse {
    token: String,
    #[serde(default)]
    expired_at: Option<String>,
}

#[derive(Debug, Deserialize)]
struct MagmaVolcanoListItem {
    ga_code: String,
    ga_nama_gapi: String,
    #[serde(default)]
    ga_status: Option<i32>,
    #[serde(default)]
    since: Option<MagmaCatalogueDate>,
    #[serde(default)]
    ga_lat_gapi: Option<f64>,
    #[serde(default)]
    ga_lon_gapi: Option<f64>,
}

#[derive(Debug, Deserialize)]
struct MagmaCatalogueDate {
    date: Option<String>,
}

#[derive(Debug, Deserialize)]
struct MagmaVarItem {
    gunung_api: MagmaVarVolcano,
    laporan_terakhir: MagmaVarReport,
    #[serde(default)]
    url: Option<String>,
    #[serde(default)]
    share: Option<MagmaVarShare>,
}

#[derive(Debug, Deserialize)]
struct MagmaVarVolcano {
    code: String,
    nama: String,
    #[serde(default)]
    status: Option<i32>,
    #[serde(default)]
    koordinat: Option<MagmaVarCoord>,
}

#[derive(Debug, Deserialize)]
struct MagmaVarCoord {
    latitude: Option<f64>,
    longitude: Option<f64>,
}

#[derive(Debug, Deserialize)]
struct MagmaVarReport {
    #[serde(default)]
    noticenumber: Option<String>,
    #[serde(default)]
    tanggal: Option<String>,
    #[serde(default)]
    rekomendasi: Option<String>,
    #[serde(default)]
    visual: Option<MagmaVisualObservation>,
    #[serde(default)]
    gempa: Option<MagmaSeismicObservation>,
}

#[derive(Debug, Deserialize)]
struct MagmaVisualObservation {
    deskripsi: Option<String>,
}

#[derive(Debug, Deserialize)]
struct MagmaSeismicObservation {
    deskripsi: Option<Vec<String>>,
}

#[derive(Debug, Deserialize)]
struct MagmaVarShare {
    #[serde(default)]
    url: Option<String>,
    #[serde(default)]
    description: Option<String>,
}

#[derive(Deserialize)]
struct MagmaPage<T> {
    data: Vec<T>,
}

#[derive(Deserialize)]
struct MagmaEruptionNotice {
    code_ga: String,
    iso_datetime: Option<String>,
    deskripsi: Option<String>,
    share: Option<MagmaVarShare>,
}

#[derive(Deserialize)]
struct MagmaSpecialReport {
    title: String,
    date: Option<String>,
    detail_url: Option<String>,
    volcano: Option<MagmaSpecialVolcano>,
}

#[derive(Deserialize)]
struct MagmaSpecialVolcano {
    code: String,
}

#[derive(Clone)]
pub struct LiveMagmaClient {
    http: reqwest::Client,
    cfg: LiveMagmaConfig,
    token_aead_key: [u8; 32],
    credential_fp: String,
}

impl std::fmt::Debug for LiveMagmaClient {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("LiveMagmaClient")
            .field("cfg", &self.cfg)
            .field("credential_fp", &self.credential_fp)
            .finish()
    }
}

impl LiveMagmaClient {
    pub fn new(cfg: LiveMagmaConfig, lease_signing_seed: [u8; 32]) -> Result<Self, reqwest::Error> {
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(HTTP_TIMEOUT_SECONDS))
            .redirect(RedirectPolicy::none())
            .user_agent("JAGA-Backend/0.6 (PVMBG-MAGMA-Client)")
            .build()?;
        let token_aead_key = derive_token_aead_key(&cfg.secret_key, &lease_signing_seed);
        let credential_fp = credential_fingerprint(&cfg.app_id);

        Ok(Self {
            http,
            cfg,
            token_aead_key,
            credential_fp,
        })
    }

    pub fn credential_fingerprint(&self) -> &str {
        &self.credential_fp
    }

    pub fn poll_interval(&self) -> Duration {
        let secs = (self.cfg.cache_ttl_seconds.max(0) as u64).max(MIN_POLL_INTERVAL_SECONDS);
        Duration::from_secs(secs)
    }

    fn endpoint_url(&self, path: &str) -> String {
        let base = self.cfg.base_url.trim_end_matches('/');
        let rel = if path.starts_with('/') {
            path.to_string()
        } else {
            format!("/{path}")
        };
        format!("{base}{rel}")
    }

    pub async fn sync_once(&self, pool: &PgPool) -> Result<LiveSyncReport, LiveSyncError> {
        self.sync_once_at(pool, OffsetDateTime::now_utc()).await
    }

    pub async fn sync_once_at(
        &self,
        pool: &PgPool,
        now: OffsetDateTime,
    ) -> Result<LiveSyncReport, LiveSyncError> {
        if let Some(cache) = sqlx::query_as::<_, GlobalCacheRow>(
            "SELECT classification, expires_at, error_code FROM upstream_cache WHERE cache_key = $1",
        )
        .bind(LIVE_GLOBAL_CACHE_KEY)
        .fetch_optional(pool)
        .await?
        {
            let still_valid = cache.expires_at.is_some_and(|exp| exp > now);
            if still_valid
                && (cache.classification == "live"
                    || cache.error_code.as_deref() == Some("RATE_LIMITED"))
            {
                return Ok(LiveSyncReport {
                    skipped_fresh_cache: true,
                    ..Default::default()
                });
            }
        }

        let token = match self.ensure_bearer_token(pool, now).await {
            Ok(t) => t,
            Err(err) => {
                let (code, backoff) = match &err {
                    LiveSyncError::RateLimited { retry_after_secs } => {
                        ("RATE_LIMITED", Some(*retry_after_secs))
                    }
                    LiveSyncError::LoginCooldownActive => ("LOGIN_COOLDOWN", None),
                    LiveSyncError::LoginRetryBackoff { retry_after_secs } => {
                        ("LOGIN_BACKOFF", Some(*retry_after_secs))
                    }
                    LiveSyncError::LoginFailureBudgetExhausted => ("LOGIN_FAILURE_BUDGET", None),
                    LiveSyncError::CredentialDisabled => ("CREDENTIAL_DISABLED", None),
                    LiveSyncError::AuthRejected(_) => ("AUTH_REJECTED", None),
                    _ => ("AUTH_ERROR", None),
                };
                self.mark_global_failure(pool, now, code, backoff).await?;
                return Err(err);
            }
        };

        // 1. Fetch volcano catalogue (reserve official minute + day quota atomically).
        let quota_volcanoes = reserve_official_quota(
            pool,
            &self.credential_fp,
            "api_v2",
            now,
            self.cfg.quota_per_minute,
            self.cfg.quota_per_day,
        )
        .await?;
        if !quota_volcanoes {
            self.mark_global_failure(pool, now, "QUOTA_EXCEEDED", None)
                .await?;
            return Err(LiveSyncError::QuotaExceeded);
        }

        let volcanoes_url = self.endpoint_url(&self.cfg.volcanoes_path);
        let volcanoes_items: Vec<MagmaVolcanoListItem> = match self
            .fetch_bearer_json(pool, &volcanoes_url, &token, now)
            .await
        {
            Ok(items) => items,
            Err(err) => {
                self.handle_fetch_error(pool, now, &err).await?;
                return Err(err);
            }
        };

        let mut volcano_ids: HashMap<String, Uuid> = HashMap::with_capacity(volcanoes_items.len());
        for item in &volcanoes_items {
            let code = item.ga_code.trim().to_ascii_uppercase();
            let name = item.ga_nama_gapi.trim();
            if code.is_empty() || name.is_empty() {
                continue;
            }
            let (lat, lon, verified) = normalize_coords(item.ga_lat_gapi, item.ga_lon_gapi);
            let id = upsert_live_volcano(
                pool,
                &code,
                name,
                (lat, lon, verified),
                item.ga_status,
                item.since
                    .as_ref()
                    .and_then(|since| since.date.as_deref())
                    .and_then(parse_catalogue_date),
            )
            .await?;
            volcano_ids.insert(code, id);
        }

        // 2. Fetch latest VAR reports (reserve official minute + day quota atomically).
        let quota_reports = reserve_official_quota(
            pool,
            &self.credential_fp,
            "api_v2",
            now,
            self.cfg.quota_per_minute,
            self.cfg.quota_per_day,
        )
        .await?;
        if !quota_reports {
            self.mark_global_failure(pool, now, "QUOTA_EXCEEDED", None)
                .await?;
            return Err(LiveSyncError::QuotaExceeded);
        }

        let reports_url = self.endpoint_url(&self.cfg.reports_path);
        let var_items: Vec<MagmaVarItem> = match self
            .fetch_bearer_json(pool, &reports_url, &token, now)
            .await
        {
            Ok(items) => items,
            Err(err) => {
                self.handle_fetch_error(pool, now, &err).await?;
                return Err(err);
            }
        };

        let expires_at = now + time::Duration::seconds(self.cfg.cache_ttl_seconds);
        let mut reports_processed = 0usize;
        let mut reports_created = 0usize;

        for item in &var_items {
            let code = item.gunung_api.code.trim().to_ascii_uppercase();
            let name = item.gunung_api.nama.trim();
            if code.is_empty() || name.is_empty() {
                continue;
            }

            let volcano_id = match volcano_ids.get(&code).copied() {
                Some(id) => id,
                None => {
                    let (lat, lon, verified) = normalize_coords(
                        item.gunung_api.koordinat.as_ref().and_then(|c| c.latitude),
                        item.gunung_api.koordinat.as_ref().and_then(|c| c.longitude),
                    );
                    let id =
                        upsert_live_volcano(pool, &code, name, (lat, lon, verified), None, None)
                            .await?;
                    volcano_ids.insert(code.clone(), id);
                    id
                }
            };

            let normalized = normalize_var_item(item, &code);
            let (report_id, _, created) =
                record_report_version_if_changed(pool, volcano_id, MagmaMode::Live, &normalized)
                    .await
                    .map_err(|e| LiveSyncError::Normalize(e.to_string()))?;

            let visual = item
                .laporan_terakhir
                .visual
                .as_ref()
                .and_then(|v| v.deskripsi.as_deref());
            let seismic = item
                .laporan_terakhir
                .gempa
                .as_ref()
                .and_then(|g| g.deskripsi.as_deref());
            if visual.is_some() || seismic.is_some() {
                sqlx::query("UPDATE report_versions SET visual_observation = COALESCE(visual_observation, $1),
                    seismic_observations = COALESCE(seismic_observations, $2) WHERE id = $3 AND mode = 'live'")
                    .bind(visual).bind(seismic).bind(report_id).execute(pool).await?;
            }

            reports_processed += 1;
            if created {
                reports_created += 1;
            }

            let per_volcano_key = format!("volcano_reports:live:{volcano_id}");
            upsert_cache_success(pool, &per_volcano_key, now, expires_at).await?;
        }

        upsert_cache_success(pool, LIVE_GLOBAL_CACHE_KEY, now, expires_at).await?;

        Ok(LiveSyncReport {
            skipped_fresh_cache: false,
            volcanoes_synced: volcano_ids.len(),
            reports_processed,
            reports_created,
        })
    }

    pub async fn ensure_bearer_token(
        &self,
        pool: &PgPool,
        now: OffsetDateTime,
    ) -> Result<String, LiveSyncError> {
        let mut tx = pool.begin().await?;

        sqlx::query(
            r#"
            INSERT INTO upstream_token_state (credential_fingerprint)
            VALUES ($1)
            ON CONFLICT (credential_fingerprint) DO NOTHING
            "#,
        )
        .bind(&self.credential_fp)
        .execute(&mut *tx)
        .await?;

        let state = sqlx::query_as::<_, TokenStateRow>(
            r#"
            SELECT encrypted_token_ref, last_successful_login_at,
                   failed_login_window_start, failed_login_count, next_login_attempt_at, disabled
            FROM upstream_token_state
            WHERE credential_fingerprint = $1
            FOR UPDATE
            "#,
        )
        .bind(&self.credential_fp)
        .fetch_one(&mut *tx)
        .await?;

        if state.disabled {
            tx.commit().await?;
            return Err(LiveSyncError::CredentialDisabled);
        }

        if let Some(enc_ref) = state.encrypted_token_ref.as_deref() {
            if let Ok(stored) = decrypt_token_payload(&self.token_aead_key, enc_ref) {
                if let Ok(exp) = OffsetDateTime::parse(&stored.expired_at, &Rfc3339) {
                    if exp > now + time::Duration::seconds(TOKEN_REFRESH_MARGIN_SECONDS) {
                        tx.commit().await?;
                        return Ok(stored.token);
                    }
                }
            }
        }

        // Successful-login cooldown: `MAGMA_MAPPING.md` allows at most 1 successful
        // login/hour. Transient failures must not consume this slot.
        if !login_cooldown_elapsed(state.last_successful_login_at, now) {
            tx.commit().await?;
            return Err(LiveSyncError::LoginCooldownActive);
        }

        // Short backoff between failed attempts; keeps the 10/hour failure budget usable.
        if let Some(next_at) = state.next_login_attempt_at {
            if next_at > now {
                let retry_after_secs = (next_at - now).whole_seconds().max(1);
                tx.commit().await?;
                return Err(LiveSyncError::LoginRetryBackoff { retry_after_secs });
            }
        }

        // Failed-attempt budget: 10 failures/hour, reset when the window rolls over.
        let failed_window_start = state
            .failed_login_window_start
            .filter(|start| (now - *start).whole_seconds() < MIN_LOGIN_INTERVAL_SECONDS);
        let failed_login_count = if failed_window_start.is_some() {
            state.failed_login_count
        } else {
            0
        };
        if failed_login_count >= MAX_FAILED_LOGIN_ATTEMPTS_PER_HOUR {
            tx.commit().await?;
            return Err(LiveSyncError::LoginFailureBudgetExhausted);
        }
        let failed_window_start = failed_window_start.unwrap_or(now);

        let prev_successful_login_at = state.last_successful_login_at;

        // Claim the attempt slot conservatively & durably BEFORE sending the HTTP request.
        // We persist BOTH `failed_login_count + 1` / retry backoff AND a conservative
        // `last_successful_login_at = now` upfront: if the process crashes or hits an ambiguous
        // outcome (timeout/reset after send or malformed HTTP 200 body) where upstream may have
        // issued a token, the 1/hour cooldown is already durably enforced in PostgreSQL.
        // Definite non-issuing failures (connect refused, 3xx, 401, 403, 429, 5xx) restore
        // `last_successful_login_at` to `prev_successful_login_at`.
        sqlx::query(
            r#"
            UPDATE upstream_token_state
            SET last_login_attempt_at = $2,
                last_login_result = 'in_progress',
                last_successful_login_at = $2,
                failed_login_window_start = $3,
                failed_login_count = $4,
                next_login_attempt_at = $5
            WHERE credential_fingerprint = $1
            "#,
        )
        .bind(&self.credential_fp)
        .bind(now)
        .bind(failed_window_start)
        .bind(failed_login_count + 1)
        .bind(now + time::Duration::seconds(LOGIN_FAILURE_BACKOFF_SECONDS))
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;

        // Execute login strictly server-side; never log query string or credentials.
        let auth_url = self.endpoint_url(&self.cfg.auth_path);
        let resp = match self
            .http
            .post(&auth_url)
            .query(&[
                ("app_id", self.cfg.app_id.as_str()),
                ("secret_key", self.cfg.secret_key.as_str()),
            ])
            .send()
            .await
        {
            Ok(resp) => resp,
            Err(e) => {
                let is_connect = e.is_connect();
                let sanitized = e.without_url();
                if is_connect {
                    // Definite pre-request failure (e.g. connection refused): restore previous
                    // `last_successful_login_at` so the 10/hour retry budget remains usable.
                    self.record_login_failure(
                        pool,
                        "transport_connect_error",
                        false,
                        None,
                        Some(prev_successful_login_at),
                    )
                    .await?;
                } else {
                    // Ambiguous transport error (timeout/reset after send): upstream may have
                    // issued a token, so retain the conservative 1-hour cooldown.
                    self.record_login_failure(pool, "transport_ambiguous", false, None, None)
                        .await?;
                }
                return Err(LiveSyncError::UpstreamHttp(format!(
                    "login request transport failed: {sanitized}"
                )));
            }
        };

        let status = resp.status();
        if status.is_redirection() {
            self.record_login_failure(
                pool,
                "redirect_rejected",
                false,
                None,
                Some(prev_successful_login_at),
            )
            .await?;
            return Err(LiveSyncError::UpstreamHttp(format!(
                "login upstream redirect rejected (HTTP {})",
                status.as_u16()
            )));
        }
        if status == StatusCode::UNAUTHORIZED {
            self.record_login_failure(
                pool,
                "401_invalid_credentials",
                false,
                None,
                Some(prev_successful_login_at),
            )
            .await?;
            return Err(LiveSyncError::AuthRejected(401));
        }
        if status == StatusCode::FORBIDDEN {
            self.record_login_failure(
                pool,
                "403_disabled_or_expired",
                true,
                None,
                Some(prev_successful_login_at),
            )
            .await?;
            return Err(LiveSyncError::CredentialDisabled);
        }
        if status == StatusCode::TOO_MANY_REQUESTS {
            let retry_after =
                parse_retry_after(resp.headers()).unwrap_or(MIN_LOGIN_INTERVAL_SECONDS);
            self.record_login_failure(
                pool,
                "429_rate_limited",
                false,
                Some(now + time::Duration::seconds(retry_after.max(1))),
                Some(prev_successful_login_at),
            )
            .await?;
            return Err(LiveSyncError::RateLimited {
                retry_after_secs: retry_after,
            });
        }
        if !status.is_success() {
            let code_label = format!("http_{}", status.as_u16());
            self.record_login_failure(
                pool,
                &code_label,
                false,
                None,
                Some(prev_successful_login_at),
            )
            .await?;
            return Err(LiveSyncError::UpstreamHttp(format!(
                "login returned HTTP {}",
                status.as_u16()
            )));
        }

        let body: MagmaLoginResponse = match resp.json().await {
            Ok(parsed) => parsed,
            Err(e) => {
                // HTTP 200 with malformed JSON is ambiguous (upstream may have issued a token):
                // keep the conservative 1-hour cooldown (`restore_successful_at = None`).
                self.record_login_failure(pool, "invalid_login_json", false, None, None)
                    .await?;
                return Err(LiveSyncError::UpstreamParse(format!("login body: {e}")));
            }
        };

        let token = body.token.trim().to_string();
        if token.is_empty() {
            self.record_login_failure(pool, "empty_token", false, None, None)
                .await?;
            return Err(LiveSyncError::UpstreamParse(
                "login response contained empty token".into(),
            ));
        }

        let Some(expired_at) = body
            .expired_at
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .and_then(parse_magma_expired_at)
        else {
            self.record_login_failure(pool, "invalid_expired_at", false, None, None)
                .await?;
            return Err(LiveSyncError::UpstreamParse(
                "login response missing or invalid expired_at".into(),
            ));
        };
        if expired_at <= now {
            self.record_login_failure(pool, "expired_token_received", false, None, None)
                .await?;
            return Err(LiveSyncError::AuthRejected(401));
        }
        let expired_rfc3339 = match expired_at
            .replace_nanosecond(0)
            .unwrap_or(expired_at)
            .format(&Rfc3339)
        {
            Ok(formatted) => formatted,
            Err(e) => {
                self.record_login_failure(pool, "invalid_expired_at", false, None, None)
                    .await?;
                return Err(LiveSyncError::UpstreamParse(format!(
                    "expired_at format: {e}"
                )));
            }
        };

        let encrypted = match encrypt_token_payload(
            &self.token_aead_key,
            &StoredTokenPayload {
                token: token.clone(),
                expired_at: expired_rfc3339,
            },
        ) {
            Ok(enc) => enc,
            Err(err) => {
                self.record_login_failure(pool, "token_encrypt_error", false, None, None)
                    .await?;
                return Err(err);
            }
        };

        self.record_login_success(pool, now, &encrypted).await?;

        Ok(token)
    }

    // A successful login resets the failed-attempt budget and starts the 1/hour
    // cooldown.
    async fn record_login_success(
        &self,
        pool: &PgPool,
        at: OffsetDateTime,
        encrypted_token_ref: &str,
    ) -> Result<(), sqlx::Error> {
        sqlx::query(
            r#"
            UPDATE upstream_token_state
            SET encrypted_token_ref = $2,
                token_obtained_at = $3,
                last_login_result = 'ok',
                disabled = false,
                last_successful_login_at = $3,
                failed_login_count = 0,
                failed_login_window_start = NULL,
                next_login_attempt_at = NULL
            WHERE credential_fingerprint = $1
            "#,
        )
        .bind(&self.credential_fp)
        .bind(encrypted_token_ref)
        .bind(at)
        .execute(pool)
        .await?;
        Ok(())
    }

    // Records the non-success outcome label, optional credential disable, optional longer
    // `Retry-After`, and (for definite non-issuing failures) restores `last_successful_login_at`
    // to `prev`. For ambiguous outcomes (`restore_successful_at == None`), the conservative 1-hour
    // cooldown written at pre-claim remains intact.
    async fn record_login_failure(
        &self,
        pool: &PgPool,
        result: &str,
        disabled: bool,
        next_attempt_at: Option<OffsetDateTime>,
        restore_successful_at: Option<Option<OffsetDateTime>>,
    ) -> Result<(), sqlx::Error> {
        let (should_restore, restored_val) = match restore_successful_at {
            Some(prev) => (true, prev),
            None => (false, None),
        };
        sqlx::query(
            r#"
            UPDATE upstream_token_state
            SET last_login_result = $2,
                disabled = $3,
                next_login_attempt_at = COALESCE($4, next_login_attempt_at),
                last_successful_login_at = CASE
                    WHEN $5 THEN $6
                    ELSE last_successful_login_at
                END
            WHERE credential_fingerprint = $1
            "#,
        )
        .bind(&self.credential_fp)
        .bind(result)
        .bind(disabled)
        .bind(next_attempt_at)
        .bind(should_restore)
        .bind(restored_val)
        .execute(pool)
        .await?;
        Ok(())
    }

    async fn clear_cached_token(&self, pool: &PgPool) -> Result<(), sqlx::Error> {
        sqlx::query(
            r#"
            UPDATE upstream_token_state
            SET encrypted_token_ref = NULL,
                last_login_result = '401_token_invalidated'
            WHERE credential_fingerprint = $1
            "#,
        )
        .bind(&self.credential_fp)
        .execute(pool)
        .await?;
        Ok(())
    }

    async fn mark_credential_disabled(
        &self,
        pool: &PgPool,
        result_label: &str,
    ) -> Result<(), sqlx::Error> {
        sqlx::query(
            r#"
            UPDATE upstream_token_state
            SET encrypted_token_ref = NULL,
                disabled = TRUE,
                last_login_result = $2
            WHERE credential_fingerprint = $1
            "#,
        )
        .bind(&self.credential_fp)
        .bind(result_label)
        .execute(pool)
        .await?;
        Ok(())
    }

    async fn fetch_bearer_json<T: for<'de> Deserialize<'de>>(
        &self,
        pool: &PgPool,
        url: &str,
        token: &str,
        _now: OffsetDateTime,
    ) -> Result<T, LiveSyncError> {
        let resp = self
            .http
            .get(url)
            .bearer_auth(token)
            .send()
            .await
            .map_err(|e| {
                let sanitized = e.without_url();
                LiveSyncError::UpstreamHttp(format!("upstream GET transport failed: {sanitized}"))
            })?;

        let status = resp.status();
        if status.is_redirection() {
            return Err(LiveSyncError::UpstreamHttp(format!(
                "upstream GET redirect rejected (HTTP {})",
                status.as_u16()
            )));
        }
        if status == StatusCode::UNAUTHORIZED {
            self.clear_cached_token(pool).await?;
            return Err(LiveSyncError::AuthRejected(401));
        }
        if status == StatusCode::FORBIDDEN {
            self.mark_credential_disabled(pool, "403_fetch_forbidden")
                .await?;
            return Err(LiveSyncError::CredentialDisabled);
        }
        if status == StatusCode::TOO_MANY_REQUESTS {
            let retry_after =
                parse_retry_after(resp.headers()).unwrap_or(DEFAULT_RETRY_AFTER_SECONDS);
            return Err(LiveSyncError::RateLimited {
                retry_after_secs: retry_after,
            });
        }
        if !status.is_success() {
            return Err(LiveSyncError::UpstreamHttp(format!(
                "GET returned HTTP {}",
                status.as_u16()
            )));
        }

        resp.json::<T>()
            .await
            .map_err(|e| LiveSyncError::UpstreamParse(format!("JSON decode failed: {e}")))
    }

    async fn refresh_volcano_notices(&self, pool: &PgPool) -> Result<(), LiveSyncError> {
        const KEY: &str = "volcano_notices:live";
        let now = OffsetDateTime::now_utc();
        let expires: Option<OffsetDateTime> =
            sqlx::query_scalar("SELECT expires_at FROM upstream_cache WHERE cache_key = $1")
                .bind(KEY)
                .fetch_optional(pool)
                .await?
                .flatten();
        if expires.is_some_and(|until| until > now) {
            return Ok(());
        }
        let token = self.ensure_bearer_token(pool, now).await?;
        let expires_at = now + time::Duration::minutes(30);
        // Reserve both requests against the same PVMBG quota as catalogue and VAR.
        if !reserve_official_quota(
            pool,
            &self.credential_fp,
            "api_v2",
            now,
            self.cfg.quota_per_minute,
            self.cfg.quota_per_day,
        )
        .await?
        {
            return Err(LiveSyncError::QuotaExceeded);
        }
        let eruptions: MagmaPage<MagmaEruptionNotice> = self
            .fetch_bearer_json(pool, &self.endpoint_url("/api/v2/volcano/ven"), &token, now)
            .await?;
        if !reserve_official_quota(
            pool,
            &self.credential_fp,
            "api_v2",
            now,
            self.cfg.quota_per_minute,
            self.cfg.quota_per_day,
        )
        .await?
        {
            return Err(LiveSyncError::QuotaExceeded);
        }
        let specials: MagmaPage<MagmaSpecialReport> = self
            .fetch_bearer_json(
                pool,
                &self.endpoint_url("/api/v2/press-release"),
                &token,
                now,
            )
            .await?;
        let records = eruptions.data.into_iter().take(30).map(|notice| serde_json::json!({
            "code": notice.code_ga.trim().to_ascii_uppercase(), "kind": "eruption",
            "date": notice.iso_datetime, "text": notice.deskripsi,
            "url": notice.share.and_then(|share| share.url),
        })).chain(specials.data.into_iter().take(30).filter_map(|notice| {
            let volcano = notice.volcano?;
            Some(serde_json::json!({"code": volcano.code.trim().to_ascii_uppercase(), "kind": "special",
                "date": notice.date, "text": notice.title, "url": notice.detail_url}))
        })).collect::<Vec<_>>();
        sqlx::query("INSERT INTO upstream_cache (cache_key, classification, payload_ref, fetched_at, last_success_at, expires_at, last_attempt_at)
            VALUES ($1, 'live', $2, $3, $3, $4, $3)
            ON CONFLICT (cache_key) DO UPDATE SET classification = 'live', payload_ref = EXCLUDED.payload_ref,
                fetched_at = EXCLUDED.fetched_at, last_success_at = EXCLUDED.last_success_at,
                expires_at = EXCLUDED.expires_at, last_attempt_at = EXCLUDED.last_attempt_at")
            .bind(KEY).bind(serde_json::json!(records)).bind(now).bind(expires_at).execute(pool).await?;
        Ok(())
    }

    async fn handle_fetch_error(
        &self,
        pool: &PgPool,
        now: OffsetDateTime,
        err: &LiveSyncError,
    ) -> Result<(), sqlx::Error> {
        let (code, backoff) = match err {
            LiveSyncError::RateLimited { retry_after_secs } => {
                ("RATE_LIMITED", Some(*retry_after_secs))
            }
            LiveSyncError::AuthRejected(401) => ("AUTH_401", None),
            LiveSyncError::AuthRejected(403) | LiveSyncError::CredentialDisabled => {
                ("CREDENTIAL_DISABLED", None)
            }
            LiveSyncError::UpstreamParse(_) => ("PARSE_ERROR", None),
            _ => ("UPSTREAM_ERROR", None),
        };
        self.mark_global_failure(pool, now, code, backoff).await
    }

    async fn mark_global_failure(
        &self,
        pool: &PgPool,
        now: OffsetDateTime,
        error_code: &str,
        backoff_secs: Option<i64>,
    ) -> Result<(), sqlx::Error> {
        let expires_at = backoff_secs.map(|s| now + time::Duration::seconds(s.max(3)));
        sqlx::query(
            r#"
            INSERT INTO upstream_cache (cache_key, classification, last_attempt_at, expires_at, error_code)
            VALUES ($1, 'unavailable', $2, $3, $4)
            ON CONFLICT (cache_key) DO UPDATE SET
                classification = CASE
                    WHEN upstream_cache.last_success_at IS NOT NULL THEN 'stale'
                    ELSE 'unavailable'
                END,
                last_attempt_at = EXCLUDED.last_attempt_at,
                expires_at = COALESCE(EXCLUDED.expires_at, upstream_cache.expires_at),
                error_code = EXCLUDED.error_code
            "#,
        )
        .bind(LIVE_GLOBAL_CACHE_KEY)
        .bind(now)
        .bind(expires_at)
        .bind(error_code)
        .execute(pool)
        .await?;

        // Degrade existing per-volcano live cache rows to stale on upstream failure.
        sqlx::query(
            r#"
            UPDATE upstream_cache
            SET classification = CASE
                    WHEN last_success_at IS NOT NULL THEN 'stale'
                    ELSE 'unavailable'
                END,
                last_attempt_at = $1,
                error_code = $2
            WHERE cache_key LIKE 'volcano_reports:live:%'
            "#,
        )
        .bind(now)
        .bind(error_code)
        .execute(pool)
        .await?;

        Ok(())
    }
}

pub fn spawn_live_magma_poller(
    client: LiveMagmaClient,
    pool: PgPool,
    supplemental_verified: bool,
) -> tokio::task::JoinHandle<()> {
    let interval = client.poll_interval();
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(interval);
        ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        loop {
            ticker.tick().await;
            match client.sync_once(&pool).await {
                Ok(report) => {
                    tracing::info!(
                        skipped_fresh_cache = report.skipped_fresh_cache,
                        volcanoes_synced = report.volcanoes_synced,
                        reports_processed = report.reports_processed,
                        reports_created = report.reports_created,
                        "magma live sync cycle completed"
                    );
                    if supplemental_verified && !report.skipped_fresh_cache {
                        if let Err(err) = client.refresh_volcano_notices(&pool).await {
                            if matches!(err, LiveSyncError::RateLimited { .. }) {
                                let _ = client
                                    .handle_fetch_error(&pool, OffsetDateTime::now_utc(), &err)
                                    .await;
                            }
                            tracing::warn!("magma supplemental notices unavailable");
                        }
                    }
                }
                Err(err) => {
                    tracing::warn!(error = %err, "magma live sync cycle degraded/failed");
                }
            }
        }
    })
}

pub fn credential_fingerprint(app_id: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(b"jaga-magma-cred-v1:");
    hasher.update(app_id.trim().as_bytes());
    let digest = hasher.finalize();
    let mut out = String::with_capacity(32);
    for b in &digest[..16] {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

fn derive_token_aead_key(secret_key: &str, lease_signing_seed: &[u8; 32]) -> [u8; 32] {
    let mut hasher = Sha256::new();
    hasher.update(b"jaga-upstream-token-aead-v1:");
    hasher.update(secret_key.as_bytes());
    hasher.update(lease_signing_seed);
    let digest = hasher.finalize();
    let mut key = [0u8; 32];
    key.copy_from_slice(&digest);
    key
}

fn encrypt_token_payload(
    key: &[u8; 32],
    payload: &StoredTokenPayload,
) -> Result<String, LiveSyncError> {
    let cipher = ChaCha20Poly1305::new(key.into());
    let mut nonce_bytes = [0u8; 12];
    rand::thread_rng().fill_bytes(&mut nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes);
    let plaintext = serde_json::to_vec(payload).map_err(|_| LiveSyncError::TokenCrypto)?;
    let ciphertext = cipher
        .encrypt(nonce, plaintext.as_ref())
        .map_err(|_| LiveSyncError::TokenCrypto)?;
    Ok(format!(
        "v1:{}:{}",
        B64.encode(nonce_bytes),
        B64.encode(ciphertext)
    ))
}

fn decrypt_token_payload(
    key: &[u8; 32],
    encoded: &str,
) -> Result<StoredTokenPayload, LiveSyncError> {
    let mut parts = encoded.split(':');
    let version = parts.next().ok_or(LiveSyncError::TokenCrypto)?;
    let nonce_b64 = parts.next().ok_or(LiveSyncError::TokenCrypto)?;
    let ct_b64 = parts.next().ok_or(LiveSyncError::TokenCrypto)?;
    if version != "v1" || parts.next().is_some() {
        return Err(LiveSyncError::TokenCrypto);
    }

    let nonce_vec = B64
        .decode(nonce_b64)
        .map_err(|_| LiveSyncError::TokenCrypto)?;
    if nonce_vec.len() != 12 {
        return Err(LiveSyncError::TokenCrypto);
    }
    let ct_vec = B64.decode(ct_b64).map_err(|_| LiveSyncError::TokenCrypto)?;

    let cipher = ChaCha20Poly1305::new(key.into());
    let plaintext = cipher
        .decrypt(Nonce::from_slice(&nonce_vec), ct_vec.as_ref())
        .map_err(|_| LiveSyncError::TokenCrypto)?;
    serde_json::from_slice(&plaintext).map_err(|_| LiveSyncError::TokenCrypto)
}

pub fn map_magma_status(status: i32) -> String {
    match status {
        1 => "Level I (Normal)".to_string(),
        2 => "Level II (Waspada)".to_string(),
        3 => "Level III (Siaga)".to_string(),
        4 => "Level IV (Awas)".to_string(),
        other => format!("Level {other}"),
    }
}

fn parse_magma_expired_at(raw: &str) -> Option<OffsetDateTime> {
    let trimmed = raw.trim();
    if let Ok(dt) = OffsetDateTime::parse(trimmed, &Rfc3339) {
        return Some(dt);
    }
    let fmt =
        format_description::parse_borrowed::<2>("[year]-[month]-[day] [hour]:[minute]:[second]")
            .ok()?;
    let pdt = PrimitiveDateTime::parse(trimmed, &fmt).ok()?;
    Some(pdt.assume_utc())
}

fn parse_magma_date_to_rfc3339(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() {
        return None;
    }
    if OffsetDateTime::parse(trimmed, &Rfc3339).is_ok() {
        return Some(trimmed.to_string());
    }
    let fmt = format_description::parse_borrowed::<2>("[year]-[month]-[day]").ok()?;
    let date = time::Date::parse(trimmed, &fmt).ok()?;
    Some(format!("{date}T00:00:00Z"))
}

fn parse_retry_after(headers: &reqwest::header::HeaderMap) -> Option<i64> {
    let val = headers.get("retry-after")?.to_str().ok()?.trim();
    val.parse::<i64>().ok().filter(|v| *v > 0)
}

fn normalize_coords(lat: Option<f64>, lon: Option<f64>) -> (Option<f64>, Option<f64>, bool) {
    match (lat, lon) {
        (Some(la), Some(lo))
            if la.is_finite()
                && lo.is_finite()
                && (-90.0..=90.0).contains(&la)
                && (-180.0..=180.0).contains(&lo) =>
        {
            (Some(la), Some(lo), true)
        }
        _ => (None, None, false),
    }
}

fn parse_catalogue_date(raw: &str) -> Option<time::Date> {
    let value = raw.trim().get(..10)?;
    let fmt = format_description::parse_borrowed::<2>("[year]-[month]-[day]").ok()?;
    time::Date::parse(value, &fmt).ok()
}

fn normalize_var_item(item: &MagmaVarItem, code: &str) -> NormalizedReport {
    let noticenumber = item
        .laporan_terakhir
        .noticenumber
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);

    let source_revision_key = noticenumber.as_deref().map(|nn| format!("{code}:{nn}"));

    let tanggal = item
        .laporan_terakhir
        .tanggal
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let title = item
        .share
        .as_ref()
        .and_then(|s| s.description.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .or_else(|| {
            let nama = item.gunung_api.nama.trim();
            match tanggal {
                Some(t) => Some(format!("Laporan Aktivitas Gunung Api {nama} ({t})")),
                None => Some(format!("Laporan Aktivitas Gunung Api {nama}")),
            }
        });

    let level_raw = item.gunung_api.status.map(map_magma_status);

    let recommendation_raw = item
        .laporan_terakhir
        .rekomendasi
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(ToString::to_string);

    let issued_at = parse_magma_date_to_rfc3339(tanggal);

    let source_url = item
        .share
        .as_ref()
        .and_then(|s| s.url.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| item.url.as_deref().map(str::trim).filter(|s| !s.is_empty()))
        .map(ToString::to_string);

    NormalizedReport {
        source_key: code.to_string(),
        volcano_name: item.gunung_api.nama.trim().to_string(),
        source_report_id: noticenumber,
        source_revision_key,
        title,
        level_raw,
        recommendation_raw,
        issued_at,
        updated_at: None,
        source_url,
        source_attribution: OFFICIAL_ATTRIBUTION,
        disclaimer: OFFICIAL_DISCLAIMER,
        freshness: Freshness::Live,
        mode: MagmaMode::Live.as_str(),
    }
}

async fn upsert_live_volcano(
    pool: &PgPool,
    source_key: &str,
    name: &str,
    coordinates: (Option<f64>, Option<f64>, bool),
    activity_level: Option<i32>,
    activity_since: Option<time::Date>,
) -> Result<Uuid, sqlx::Error> {
    let (lat, lon, coords_verified) = coordinates;
    let new_id = Uuid::new_v4();
    let id: Uuid = sqlx::query_scalar(
        r#"
        INSERT INTO public_volcanoes (id, source_key, mode, name, latitude, longitude, coords_verified, activity_level, activity_since)
        VALUES ($1, $2, 'live', $3, $4, $5, $6, $7, $8)
        ON CONFLICT (source_key, mode) DO UPDATE SET
            name = EXCLUDED.name,
            latitude = EXCLUDED.latitude,
            longitude = EXCLUDED.longitude,
            coords_verified = EXCLUDED.coords_verified,
            activity_level = EXCLUDED.activity_level,
            activity_since = EXCLUDED.activity_since,
            received_at = NOW()
        RETURNING id
        "#,
    )
    .bind(new_id)
    .bind(source_key)
    .bind(name)
    .bind(lat)
    .bind(lon)
    .bind(coords_verified)
    .bind(activity_level.filter(|level| (1..=4).contains(level)).map(|level| level as i16))
    .bind(activity_since.filter(|_| activity_level.is_some_and(|level| (1..=4).contains(&level))))
    .fetch_one(pool)
    .await?;
    Ok(id)
}

async fn upsert_cache_success(
    pool: &PgPool,
    cache_key: &str,
    now: OffsetDateTime,
    expires_at: OffsetDateTime,
) -> Result<(), sqlx::Error> {
    sqlx::query(
        r#"
        INSERT INTO upstream_cache (cache_key, classification, fetched_at, last_success_at, expires_at, last_attempt_at, error_code)
        VALUES ($1, 'live', $2, $2, $3, $2, NULL)
        ON CONFLICT (cache_key) DO UPDATE SET
            classification = 'live',
            fetched_at = EXCLUDED.fetched_at,
            last_success_at = EXCLUDED.last_success_at,
            expires_at = EXCLUDED.expires_at,
            last_attempt_at = EXCLUDED.last_attempt_at,
            error_code = NULL
        "#,
    )
    .bind(cache_key)
    .bind(now)
    .bind(expires_at)
    .execute(pool)
    .await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_aead_roundtrip_and_tamper_rejection() {
        let key = derive_token_aead_key("super-secret", &[0x42; 32]);
        let payload = StoredTokenPayload {
            token: "eyJhbGciOiJIUzI1NiJ9.secret-token".to_string(),
            expired_at: "2026-12-12T00:00:00Z".to_string(),
        };
        let enc = encrypt_token_payload(&key, &payload).expect("encrypt");
        assert!(
            !enc.contains("secret-token"),
            "encrypted_token_ref must never contain plaintext token"
        );
        let dec = decrypt_token_payload(&key, &enc).expect("decrypt");
        assert_eq!(dec.token, payload.token);
        assert_eq!(dec.expired_at, payload.expired_at);

        let wrong_key = derive_token_aead_key("other-secret", &[0x42; 32]);
        assert!(decrypt_token_payload(&wrong_key, &enc).is_err());
    }

    #[test]
    fn magma_status_and_date_mapping_are_exact() {
        assert_eq!(map_magma_status(1), "Level I (Normal)");
        assert_eq!(map_magma_status(2), "Level II (Waspada)");
        assert_eq!(map_magma_status(3), "Level III (Siaga)");
        assert_eq!(map_magma_status(4), "Level IV (Awas)");
        assert_eq!(
            parse_magma_date_to_rfc3339(Some("2026-12-04")).as_deref(),
            Some("2026-12-04T00:00:00Z")
        );
        assert!(parse_magma_expired_at("2028-04-09 00:00:00").is_some());
    }
}
