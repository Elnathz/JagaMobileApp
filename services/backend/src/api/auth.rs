use std::net::{IpAddr, SocketAddr};

use axum::{
    extract::{ConnectInfo, State},
    http::{Extensions, HeaderMap, StatusCode},
    Json,
};
use serde::{Deserialize, Serialize};
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::envelope::{wrap_response, ApiEnvelope},
    app_state::AppState,
    auth::{
        password::{hash_password, normalize_username, validate_password_policy, verify_password},
        tokens::{
            generate_opaque_token, hash_opaque_token, ACCESS_TOKEN_TTL_SECS, REFRESH_TOKEN_TTL_SECS,
        },
    },
    error::AppError,
    middleware::auth::AuthenticatedAccount,
};

type MembershipTuple = (Uuid, Uuid, String, Option<Uuid>, Option<Uuid>, i64);

#[derive(Debug, Deserialize)]
pub struct LoginRequest {
    pub username: String,
    pub password: String,
    pub device_label: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct AuthTokenData {
    pub account_id: Uuid,
    pub membership_id: Option<Uuid>,
    pub community_id: Option<Uuid>,
    pub role: Option<String>,
    pub area_id: Option<Uuid>,
    pub household_id: Option<Uuid>,
    pub must_change_password: bool,
    pub device_registered: bool,
    pub access_token: String,
    pub access_expires_in: i64,
    pub refresh_token: String,
    pub refresh_expires_in: i64,
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordRequest {
    pub current_password: String,
    pub new_password: String,
}

#[derive(Debug, Serialize)]
pub struct ChangePasswordData {
    pub account_id: Uuid,
    pub must_change_password: bool,
}

#[derive(Debug, Deserialize)]
pub struct RefreshRequest {
    pub refresh_token: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct LogoutRequest {
    pub revoke_device: Option<bool>,
}

#[derive(Debug, Serialize)]
pub struct LogoutData {
    pub logged_out: bool,
}

fn client_ip_from_proxy(
    ext: &Extensions,
    headers: &HeaderMap,
    trusted_proxy: Option<IpAddr>,
) -> Result<String, AppError> {
    let peer = match ext.get::<ConnectInfo<SocketAddr>>() {
        Some(info) => info.0.ip(),
        None if trusted_proxy.is_none() => IpAddr::from([127, 0, 0, 1]),
        None => {
            return Err(AppError::ServiceUnavailable(
                "Identitas koneksi tidak tersedia.".to_string(),
            ))
        }
    };
    if Some(peer) != trusted_proxy {
        return Ok(peer.to_string());
    }
    let mut values = headers.get_all("x-real-ip").iter();
    let ip = values
        .next()
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.parse::<IpAddr>().ok())
        .ok_or_else(|| {
            AppError::ServiceUnavailable("Identitas koneksi tidak valid.".to_string())
        })?;
    if values.next().is_some() {
        return Err(AppError::ServiceUnavailable(
            "Identitas koneksi tidak valid.".to_string(),
        ));
    }
    Ok(ip.to_string())
}

pub async fn login(
    State(state): State<AppState>,
    ext: Extensions,
    headers: HeaderMap,
    Json(req): Json<LoginRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<AuthTokenData>>), AppError> {
    let ip = client_ip_from_proxy(&ext, &headers, state.trusted_proxy_ip)?;
    state.login_limiter.check_and_record_ip(&ip)?;

    let Ok(username_norm) = normalize_username(&req.username) else {
        return Err(AppError::InvalidCredentials);
    };
    if req.password.is_empty() || req.password.len() > 256 {
        return Err(AppError::InvalidCredentials);
    }
    if let Some(ref lbl) = req.device_label {
        if lbl.chars().count() > 64 {
            return Err(AppError::InvalidInput(
                "device_label maksimal 64 karakter.".to_string(),
            ));
        }
    }

    state.login_limiter.check_account(&username_norm)?;

    let account_row: Option<(Uuid, String, bool, bool)> = sqlx::query_as(
        r#"
        SELECT id, password_hash, must_change_password, disabled
        FROM accounts
        WHERE username_norm = $1
        LIMIT 1
        "#,
    )
    .bind(&username_norm)
    .fetch_optional(&state.db)
    .await?;

    let Some((account_id, password_hash, must_change_password, disabled)) = account_row else {
        state.login_limiter.record_account_failure(&username_norm);
        return Err(AppError::InvalidCredentials);
    };

    let valid = verify_password(&state.hash_semaphore, &req.password, &password_hash).await?;
    if !valid || disabled {
        state.login_limiter.record_account_failure(&username_norm);
        return Err(AppError::InvalidCredentials);
    }

    state.login_limiter.clear_account_failures(&username_norm);

    let mem_row: Option<MembershipTuple> = sqlx::query_as(
        r#"
        SELECT id, community_id, role, area_id, household_id, scope_epoch
        FROM memberships
        WHERE account_id = $1 AND active = TRUE
        ORDER BY created_at ASC
        LIMIT 1
        "#,
    )
    .bind(account_id)
    .fetch_optional(&state.db)
    .await?;

    let (membership_id, community_id, role, area_id, household_id, scope_epoch) = match mem_row {
        Some((m_id, c_id, r, a_id, h_id, epoch)) => {
            (Some(m_id), Some(c_id), Some(r), a_id, h_id, Some(epoch))
        }
        None => (None, None, None, None, None, None),
    };

    let now = OffsetDateTime::now_utc();
    let access_expires_at = now + Duration::seconds(ACCESS_TOKEN_TTL_SECS);
    let refresh_expires_at = now + Duration::seconds(REFRESH_TOKEN_TTL_SECS);

    let (access_token, access_hash) = generate_opaque_token();
    let (refresh_token, refresh_hash) = generate_opaque_token();
    let family_id = Uuid::new_v4();
    let session_id = Uuid::new_v4();

    let mut tx = state.db.begin().await?;

    sqlx::query(
        r#"
        INSERT INTO refresh_families (id, account_id, created_at, absolute_expires_at)
        VALUES ($1, $2, $3, $4)
        "#,
    )
    .bind(family_id)
    .bind(account_id)
    .bind(now)
    .bind(refresh_expires_at)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO sessions (
            id, account_id, membership_id, device_id, family_id,
            access_token_hash, access_expires_at, refresh_token_hash, refresh_expires_at, created_at
        )
        VALUES ($1, $2, $3, NULL, $4, $5, $6, $7, $8, $9)
        "#,
    )
    .bind(session_id)
    .bind(account_id)
    .bind(membership_id)
    .bind(family_id)
    .bind(access_hash.as_slice())
    .bind(access_expires_at)
    .bind(refresh_hash.as_slice())
    .bind(refresh_expires_at)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'auth.login', 'session', $4, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(account_id)
    .bind(session_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    let data = AuthTokenData {
        account_id,
        membership_id,
        community_id,
        role,
        area_id,
        household_id,
        must_change_password,
        device_registered: false,
        access_token,
        access_expires_in: ACCESS_TOKEN_TTL_SECS,
        refresh_token,
        refresh_expires_in: REFRESH_TOKEN_TTL_SECS,
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(data, state.magma_mode, scope_epoch)),
    ))
}

pub async fn change_password(
    State(state): State<AppState>,
    auth: AuthenticatedAccount,
    Json(req): Json<ChangePasswordRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ChangePasswordData>>), AppError> {
    validate_password_policy(&req.new_password)?;
    if req.current_password == req.new_password {
        return Err(AppError::InvalidInput(
            "Kata sandi baru harus berbeda dari kata sandi saat ini.".to_string(),
        ));
    }

    let current_hash: Option<String> =
        sqlx::query_scalar("SELECT password_hash FROM accounts WHERE id = $1 AND disabled = FALSE")
            .bind(auth.account_id)
            .fetch_optional(&state.db)
            .await?;

    let Some(phc_hash) = current_hash else {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Akun tidak aktif.".to_string(),
        ));
    };

    let valid = verify_password(&state.hash_semaphore, &req.current_password, &phc_hash).await?;
    if !valid {
        return Err(AppError::InvalidCredentials);
    }

    let new_hash = hash_password(&state.hash_semaphore, &req.new_password).await?;

    let mut tx = state.db.begin().await?;

    let locked_account: Option<(String, bool)> =
        sqlx::query_as("SELECT password_hash, disabled FROM accounts WHERE id = $1 FOR UPDATE")
            .bind(auth.account_id)
            .fetch_optional(&mut *tx)
            .await?;

    let Some((locked_hash, disabled)) = locked_account else {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Akun tidak ditemukan.".to_string(),
        ));
    };
    if disabled {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Akun tidak aktif.".to_string(),
        ));
    }
    if locked_hash != phc_hash {
        return Err(AppError::Conflict(
            "PASSWORD_CHANGE_CONFLICT",
            "Kata sandi baru saja berubah; silakan ulangi permintaan.".to_string(),
        ));
    }

    sqlx::query(
        r#"
        UPDATE accounts
        SET password_hash = $2, must_change_password = FALSE, updated_at = NOW()
        WHERE id = $1 AND password_hash = $3
        "#,
    )
    .bind(auth.account_id)
    .bind(&new_hash)
    .bind(&phc_hash)
    .execute(&mut *tx)
    .await?;

    // Revoke other refresh families while keeping current session active
    sqlx::query(
        r#"
        UPDATE refresh_families
        SET revoked_at = NOW(), revoke_reason = 'password_changed'
        WHERE account_id = $1 AND id <> $2 AND revoked_at IS NULL
        "#,
    )
    .bind(auth.account_id)
    .bind(auth.family_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        UPDATE sessions
        SET revoked_at = NOW()
        WHERE account_id = $1 AND family_id <> $2 AND revoked_at IS NULL
        "#,
    )
    .bind(auth.account_id)
    .bind(auth.family_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, 'auth.change_password', 'account', $2, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(auth.account_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            ChangePasswordData {
                account_id: auth.account_id,
                must_change_password: false,
            },
            state.magma_mode,
            None,
        )),
    ))
}

#[allow(clippy::type_complexity)]
pub async fn refresh_session(
    State(state): State<AppState>,
    Json(req): Json<RefreshRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<AuthTokenData>>), AppError> {
    let trimmed = req.refresh_token.trim();
    if trimmed.is_empty() || trimmed.len() > 128 {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Refresh token tidak valid.".to_string(),
        ));
    }

    let refresh_hash = hash_opaque_token(trimmed);
    let now = OffsetDateTime::now_utc();

    let mut tx = state.db.begin().await?;

    let row: Option<(
        Uuid,
        Uuid,
        Option<Uuid>,
        Option<Uuid>,
        Uuid,
        OffsetDateTime,
        Option<OffsetDateTime>,
        Option<OffsetDateTime>,
        OffsetDateTime,
        Option<OffsetDateTime>,
        bool,
        bool,
    )> = sqlx::query_as(
        r#"
        SELECT s.id, s.account_id, s.membership_id, s.device_id, s.family_id,
               s.refresh_expires_at, s.rotated_at, s.revoked_at,
               rf.absolute_expires_at, rf.revoked_at,
               a.must_change_password, a.disabled
        FROM sessions s
        JOIN refresh_families rf ON rf.id = s.family_id
        JOIN accounts a ON a.id = s.account_id
        WHERE s.refresh_token_hash = $1
        FOR UPDATE OF s, rf
        "#,
    )
    .bind(refresh_hash.as_slice())
    .fetch_optional(&mut *tx)
    .await?;

    let Some((
        old_session_id,
        account_id,
        membership_id,
        device_id,
        family_id,
        refresh_expires_at,
        rotated_at,
        session_revoked_at,
        family_abs_expires_at,
        family_revoked_at,
        must_change_password,
        disabled,
    )) = row
    else {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Refresh token tidak dikenali.".to_string(),
        ));
    };

    // Reuse detection: old rotated refresh token replayed -> revoke entire family & commit!
    if rotated_at.is_some() {
        sqlx::query(
            r#"
            UPDATE refresh_families
            SET revoked_at = COALESCE(revoked_at, NOW()), revoke_reason = 'refresh_token_reuse'
            WHERE id = $1
            "#,
        )
        .bind(family_id)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            "UPDATE sessions SET revoked_at = COALESCE(revoked_at, NOW()) WHERE family_id = $1",
        )
        .bind(family_id)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO audit_records (id, actor_id, action, entity_kind, entity_id, reason, outcome)
            VALUES ($1, $2, 'auth.refresh_reuse_revoked', 'refresh_family', $3, 'refresh_token_reuse', 'revoked')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(account_id)
        .bind(family_id)
        .execute(&mut *tx)
        .await?;

        tx.commit().await?;
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Sesi dicabut karena deteksi penggunaan ulang refresh token.".to_string(),
        ));
    }

    if disabled
        || session_revoked_at.is_some()
        || family_revoked_at.is_some()
        || now >= refresh_expires_at
        || now >= family_abs_expires_at
    {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Sesi telah berakhir atau dicabut.".to_string(),
        ));
    }

    if let Some(dev_id) = device_id {
        let dev_active: Option<i32> =
            sqlx::query_scalar("SELECT 1 FROM devices WHERE id = $1 AND status = 'active' LIMIT 1")
                .bind(dev_id)
                .fetch_optional(&mut *tx)
                .await?;
        if dev_active.is_none() {
            return Err(AppError::Unauthorized(
                "KEY_REVOKED",
                "Perangkat telah dicabut.".to_string(),
            ));
        }
    }

    let mem_info: Option<(Uuid, Uuid, String, Option<Uuid>, Option<Uuid>, i64)> =
        if let Some(m_id) = membership_id {
            sqlx::query_as(
                r#"
                SELECT id, community_id, role, area_id, household_id, scope_epoch
                FROM memberships
                WHERE id = $1 AND active = TRUE
                LIMIT 1
                "#,
            )
            .bind(m_id)
            .fetch_optional(&mut *tx)
            .await?
        } else {
            None
        };

    if membership_id.is_some() && mem_info.is_none() {
        return Err(AppError::Unauthorized(
            "SCOPE_REVOKED",
            "Keanggotaan telah dinonaktifkan.".to_string(),
        ));
    }

    let new_access_expires = now + Duration::seconds(ACCESS_TOKEN_TTL_SECS);
    let candidate_refresh_expires = now + Duration::seconds(REFRESH_TOKEN_TTL_SECS);
    let new_refresh_expires = candidate_refresh_expires.min(family_abs_expires_at);
    let refresh_ttl_secs = (new_refresh_expires - now).whole_seconds().max(0);
    if refresh_ttl_secs == 0 {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Batas waktu sesi berakhir.".to_string(),
        ));
    }

    let (new_access, new_access_hash) = generate_opaque_token();
    let (new_refresh, new_refresh_hash) = generate_opaque_token();
    let new_session_id = Uuid::new_v4();

    sqlx::query("UPDATE sessions SET rotated_at = $2, revoked_at = $2 WHERE id = $1")
        .bind(old_session_id)
        .bind(now)
        .execute(&mut *tx)
        .await?;

    sqlx::query(
        r#"
        INSERT INTO sessions (
            id, account_id, membership_id, device_id, family_id,
            access_token_hash, access_expires_at, refresh_token_hash, refresh_expires_at, created_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
        "#,
    )
    .bind(new_session_id)
    .bind(account_id)
    .bind(membership_id)
    .bind(device_id)
    .bind(family_id)
    .bind(new_access_hash.as_slice())
    .bind(new_access_expires)
    .bind(new_refresh_hash.as_slice())
    .bind(new_refresh_expires)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    let (m_opt, c_opt, r_opt, a_opt, h_opt, epoch_opt) = match mem_info {
        Some((m_id, c_id, r, a_id, h_id, ep)) => {
            (Some(m_id), Some(c_id), Some(r), a_id, h_id, Some(ep))
        }
        None => (None, None, None, None, None, None),
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            AuthTokenData {
                account_id,
                membership_id: m_opt,
                community_id: c_opt,
                role: r_opt,
                area_id: a_opt,
                household_id: h_opt,
                must_change_password,
                device_registered: device_id.is_some(),
                access_token: new_access,
                access_expires_in: ACCESS_TOKEN_TTL_SECS,
                refresh_token: new_refresh,
                refresh_expires_in: refresh_ttl_secs,
            },
            state.magma_mode,
            epoch_opt,
        )),
    ))
}

pub async fn logout(
    State(state): State<AppState>,
    auth: AuthenticatedAccount,
    req: Option<Json<LogoutRequest>>,
) -> Result<(StatusCode, Json<ApiEnvelope<LogoutData>>), AppError> {
    let revoke_device = req.and_then(|Json(r)| r.revoke_device).unwrap_or(false);

    let mut tx = state.db.begin().await?;

    sqlx::query(
        r#"
        UPDATE refresh_families
        SET revoked_at = COALESCE(revoked_at, NOW()), revoke_reason = 'logout'
        WHERE id = $1
        "#,
    )
    .bind(auth.family_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        "UPDATE sessions SET revoked_at = COALESCE(revoked_at, NOW()) WHERE family_id = $1",
    )
    .bind(auth.family_id)
    .execute(&mut *tx)
    .await?;

    if revoke_device {
        if let Some(dev_id) = auth.device_id {
            sqlx::query(
                "UPDATE devices SET status = 'revoked', revoked_at = COALESCE(revoked_at, NOW()) WHERE id = $1",
            )
            .bind(dev_id)
            .execute(&mut *tx)
            .await?;

            sqlx::query(
                "UPDATE leases SET revoked_at = COALESCE(revoked_at, NOW()) WHERE device_id = $1",
            )
            .bind(dev_id)
            .execute(&mut *tx)
            .await?;
        }
    }

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, 'auth.logout', 'session', $3, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(auth.account_id)
    .bind(auth.session_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            LogoutData { logged_out: true },
            state.magma_mode,
            None,
        )),
    ))
}

#[cfg(test)]
mod proxy_ip_tests {
    use super::*;
    use axum::{
        body::Body,
        http::{HeaderMap, HeaderValue, Request},
    };
    use std::net::IpAddr;
    use tower::ServiceExt;

    fn extensions(ip: &str) -> Extensions {
        let mut ext = Extensions::new();
        ext.insert(ConnectInfo(SocketAddr::new(
            ip.parse::<IpAddr>().unwrap(),
            1234,
        )));
        ext
    }

    #[test]
    fn trusted_proxy_uses_single_valid_overwritten_client_ip() {
        let trusted = "172.19.0.4".parse().unwrap();
        let mut headers = HeaderMap::new();
        headers.insert("x-real-ip", HeaderValue::from_static("203.0.113.8"));
        assert_eq!(
            client_ip_from_proxy(&extensions("172.19.0.4"), &headers, Some(trusted)).unwrap(),
            "203.0.113.8"
        );
        assert_eq!(
            client_ip_from_proxy(&extensions("192.0.2.9"), &headers, Some(trusted)).unwrap(),
            "192.0.2.9"
        );
        assert_eq!(
            client_ip_from_proxy(&extensions("172.19.0.4"), &headers, None).unwrap(),
            "172.19.0.4"
        );
    }

    #[test]
    fn trusted_proxy_rejects_missing_invalid_and_duplicate_client_ip() {
        let trusted = "172.19.0.4".parse().unwrap();
        let ext = extensions("172.19.0.4");
        let mut headers = HeaderMap::new();
        assert!(client_ip_from_proxy(&Extensions::new(), &headers, Some(trusted)).is_err());
        assert!(client_ip_from_proxy(&ext, &headers, Some(trusted)).is_err());
        headers.insert(
            "x-real-ip",
            HeaderValue::from_static("203.0.113.8, 192.0.2.1"),
        );
        assert!(client_ip_from_proxy(&ext, &headers, Some(trusted)).is_err());
        headers.insert("x-real-ip", HeaderValue::from_static("203.0.113.8"));
        headers.append("x-real-ip", HeaderValue::from_static("192.0.2.1"));
        assert!(client_ip_from_proxy(&ext, &headers, Some(trusted)).is_err());
    }

    #[test]
    fn trusted_proxy_configuration_rejects_non_ip_values() {
        let result = crate::config::Config::from_lookup(|key| match key {
            "DATABASE_URL" => Some("postgres://fixture/fixture".to_string()),
            "TRUSTED_PROXY_IP" => Some("172.19.0.4/16".to_string()),
            _ => None,
        });
        assert!(result.is_err());
    }

    #[tokio::test]
    async fn login_rate_limits_clients_separately_behind_trusted_proxy() {
        let db = sqlx::postgres::PgPoolOptions::new()
            .connect_lazy("postgres://unused:unused@127.0.0.1:59999/fixture")
            .unwrap();
        let mut state = crate::app_state::AppState::new(db, crate::config::MagmaMode::Fixture);
        state.trusted_proxy_ip = Some("172.19.0.4".parse().unwrap());
        let router = crate::build_router(state);
        for host in 1..=31 {
            let mut request = Request::post("/api/v1/auth/login")
                .header("content-type", "application/json")
                .header("x-real-ip", format!("203.0.113.{host}"))
                .body(Body::from(r#"{"username":"user","password":""}"#))
                .unwrap();
            request.extensions_mut().insert(ConnectInfo(SocketAddr::new(
                "172.19.0.4".parse().unwrap(),
                1234,
            )));
            let response = router.clone().oneshot(request).await.unwrap();
            assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
        }
    }

    #[tokio::test]
    async fn untrusted_peer_cannot_bypass_ip_limit_with_spoofed_headers() {
        let db = sqlx::postgres::PgPoolOptions::new()
            .connect_lazy("postgres://unused:unused@127.0.0.1:59999/fixture")
            .unwrap();
        let mut state = crate::app_state::AppState::new(db, crate::config::MagmaMode::Fixture);
        state.trusted_proxy_ip = Some("172.19.0.4".parse().unwrap());
        let router = crate::build_router(state);
        for host in 1..=31 {
            let mut request = Request::post("/api/v1/auth/login")
                .header("content-type", "application/json")
                .header("x-real-ip", format!("203.0.113.{host}"))
                .body(Body::from(r#"{"username":"user","password":""}"#))
                .unwrap();
            request.extensions_mut().insert(ConnectInfo(SocketAddr::new(
                "192.0.2.9".parse().unwrap(),
                1234,
            )));
            let response = router.clone().oneshot(request).await.unwrap();
            let expected = if host <= 30 {
                StatusCode::UNAUTHORIZED
            } else {
                StatusCode::TOO_MANY_REQUESTS
            };
            assert_eq!(response.status(), expected);
        }
    }
}
