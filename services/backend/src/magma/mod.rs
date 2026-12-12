pub mod live;

use serde::Serialize;
use sqlx::{Acquire, PgPool, Postgres, Transaction};
use time::{format_description::well_known::Rfc3339, OffsetDateTime, Time};
use uuid::Uuid;

use crate::{config::MagmaMode, error::AppError, sync::canonical_hash_sha256};

pub use crate::config::{LIVE_ADAPTER_WIRED, MIN_POLL_INTERVAL_SECONDS};
pub const MIN_LOGIN_INTERVAL_SECONDS: i64 = 3600;
/// `MAGMA_MAPPING.md`: at most 10 failed login attempts per hour per `app_id`.
pub const MAX_FAILED_LOGIN_ATTEMPTS_PER_HOUR: i64 = 10;
/// Short local backoff between failed login attempts; keeps the 10/hour budget usable
/// without hammering upstream on a persistent outage.
pub const LOGIN_FAILURE_BACKOFF_SECONDS: i64 = 60;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Freshness {
    Live,
    Partial,
    Cached,
    Stale,
    Unavailable,
}

#[derive(Debug, Clone, Serialize)]
pub struct NormalizedReport {
    pub source_key: String,
    pub volcano_name: String,
    pub source_report_id: Option<String>,
    pub source_revision_key: Option<String>,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub issued_at: Option<String>,
    pub updated_at: Option<String>,
    pub source_url: Option<String>,
    pub source_attribution: &'static str,
    pub disclaimer: &'static str,
    pub freshness: Freshness,
    pub mode: &'static str,
}

#[derive(Debug, sqlx::FromRow)]
struct ExistingRevisionRow {
    id: Uuid,
    version_seq: i64,
    content_hash: Vec<u8>,
}

#[derive(Debug, sqlx::FromRow)]
struct LatestReportRow {
    id: Uuid,
    version_seq: i64,
    content_hash: Vec<u8>,
    source_revision_key: Option<String>,
    issued_at: Option<OffsetDateTime>,
    updated_at: Option<OffsetDateTime>,
}

#[derive(Debug, sqlx::FromRow)]
struct HistoricalMatchRow {
    id: Uuid,
    version_seq: i64,
}

pub fn fixture_report_sample() -> NormalizedReport {
    NormalizedReport {
        source_key: "sim-volcano-01".to_string(),
        volcano_name: "Gunung Contoh (SIMULASI)".to_string(),
        source_report_id: Some("sim-rep-001".to_string()),
        source_revision_key: Some("sim-rev-1".to_string()),
        title: Some("Laporan Simulasi v1".to_string()),
        level_raw: None,
        recommendation_raw: None,
        issued_at: None,
        updated_at: None,
        source_url: None,
        source_attribution: "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG",
        disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
        freshness: Freshness::Partial,
        mode: MagmaMode::Fixture.as_str(),
    }
}

/// Computes material hash from official report fields only (fetch_at excluded).
pub fn compute_material_hash(
    source_key: &str,
    source_report_id: Option<&str>,
    title: Option<&str>,
    level_raw: Option<&str>,
    recommendation_raw: Option<&str>,
    issued_at: Option<&str>,
    updated_at: Option<&str>,
) -> [u8; 32] {
    let canonical = serde_json::json!({
        "issued_at": issued_at,
        "level_raw": level_raw,
        "recommendation_raw": recommendation_raw,
        "source_key": source_key,
        "source_report_id": source_report_id,
        "title": title,
        "updated_at": updated_at,
    })
    .to_string();
    canonical_hash_sha256(canonical.as_bytes())
}

pub fn login_cooldown_elapsed(last_attempt: Option<OffsetDateTime>, now: OffsetDateTime) -> bool {
    match last_attempt {
        None => true,
        Some(prev) => (now - prev).whole_seconds() >= MIN_LOGIN_INTERVAL_SECONDS,
    }
}

pub fn window_start_minute_utc(now: OffsetDateTime) -> OffsetDateTime {
    let utc = now.to_offset(time::UtcOffset::UTC);
    let truncated = utc
        .time()
        .replace_second(0)
        .and_then(|t| t.replace_nanosecond(0))
        .unwrap_or(Time::MIDNIGHT);
    utc.replace_time(truncated)
}

pub fn window_start_day_utc(now: OffsetDateTime) -> OffsetDateTime {
    now.to_offset(time::UtcOffset::UTC)
        .replace_time(Time::MIDNIGHT)
}

pub async fn reserve_quota_tx(
    tx: &mut Transaction<'_, Postgres>,
    fingerprint: &str,
    bucket: &str,
    window_kind: &str,
    window_start: OffsetDateTime,
    limit_value: i64,
) -> Result<bool, sqlx::Error> {
    if limit_value <= 0 || (window_kind != "minute" && window_kind != "day") {
        return Ok(false);
    }

    let updated: Option<i64> = sqlx::query_scalar(
        r#"
        INSERT INTO upstream_quota (credential_fingerprint, bucket, window_kind, window_start, used, limit_value)
        VALUES ($1, $2, $3, $4, 1, $5)
        ON CONFLICT (credential_fingerprint, bucket, window_kind, window_start)
        DO UPDATE SET
            used = upstream_quota.used + 1,
            limit_value = EXCLUDED.limit_value
        WHERE upstream_quota.used < EXCLUDED.limit_value
        RETURNING used
        "#,
    )
    .bind(fingerprint)
    .bind(bucket)
    .bind(window_kind)
    .bind(window_start)
    .bind(limit_value)
    .fetch_optional(&mut **tx)
    .await?;

    Ok(updated.is_some())
}

/// Atomically reserves both minute and day official quotas; if either fails or any limit <= 0,
/// neither counter is incremented.
pub async fn reserve_official_quota_tx(
    tx: &mut Transaction<'_, Postgres>,
    fingerprint: &str,
    bucket: &str,
    now: OffsetDateTime,
    minute_limit: i64,
    day_limit: i64,
) -> Result<bool, sqlx::Error> {
    if minute_limit <= 0 || day_limit <= 0 || day_limit < minute_limit {
        return Ok(false);
    }

    let minute_start = window_start_minute_utc(now);
    let day_start = window_start_day_utc(now);

    let mut sp = tx.begin().await?;
    let minute_ok = reserve_quota_tx(
        &mut sp,
        fingerprint,
        bucket,
        "minute",
        minute_start,
        minute_limit,
    )
    .await?;
    if !minute_ok {
        sp.rollback().await?;
        return Ok(false);
    }

    let day_ok =
        reserve_quota_tx(&mut sp, fingerprint, bucket, "day", day_start, day_limit).await?;
    if !day_ok {
        sp.rollback().await?;
        return Ok(false);
    }

    sp.commit().await?;
    Ok(true)
}

pub async fn reserve_official_quota(
    pool: &PgPool,
    fingerprint: &str,
    bucket: &str,
    now: OffsetDateTime,
    minute_limit: i64,
    day_limit: i64,
) -> Result<bool, sqlx::Error> {
    if minute_limit <= 0 || day_limit <= 0 || day_limit < minute_limit {
        return Ok(false);
    }
    let mut tx = pool.begin().await?;
    let ok = reserve_official_quota_tx(&mut tx, fingerprint, bucket, now, minute_limit, day_limit)
        .await?;
    if ok {
        tx.commit().await?;
    } else {
        tx.rollback().await?;
    }
    Ok(ok)
}

fn parse_optional_rfc3339(
    raw: Option<&str>,
    field_name: &'static str,
) -> Result<Option<OffsetDateTime>, AppError> {
    let Some(val) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(None);
    };
    OffsetDateTime::parse(val, &Rfc3339)
        .map(Some)
        .map_err(|err| AppError::InvalidInput(format!("{field_name} bukan RFC3339 valid: {err}")))
}

/// Inserts a new immutable report_version serialized on parent volcano row, enforcing revision
/// key uniqueness/replay idempotency and flagging out-of-order delayed chronology.
pub async fn record_report_version_if_changed(
    pool: &PgPool,
    volcano_id: Uuid,
    mode: MagmaMode,
    report: &NormalizedReport,
) -> Result<(Uuid, i64, bool), AppError> {
    let issued_at = parse_optional_rfc3339(report.issued_at.as_deref(), "issued_at")?;
    let updated_at = parse_optional_rfc3339(report.updated_at.as_deref(), "updated_at")?;

    let hash = compute_material_hash(
        &report.source_key,
        report.source_report_id.as_deref(),
        report.title.as_deref(),
        report.level_raw.as_deref(),
        report.recommendation_raw.as_deref(),
        report.issued_at.as_deref(),
        report.updated_at.as_deref(),
    );

    let mut tx = pool.begin().await?;

    // Serialize all writers per volcano/mode (including concurrent first inserts).
    let locked_volcano: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM public_volcanoes WHERE id = $1 AND mode = $2 FOR UPDATE",
    )
    .bind(volcano_id)
    .bind(mode.as_str())
    .fetch_optional(&mut *tx)
    .await?;

    if locked_volcano.is_none() {
        return Err(AppError::NotFound);
    }

    if let Some(rev_key) = report.source_revision_key.as_deref() {
        let existing_rev = sqlx::query_as::<_, ExistingRevisionRow>(
            r#"
            SELECT id, version_seq, content_hash
            FROM report_versions
            WHERE volcano_id = $1 AND mode = $2 AND source_revision_key = $3
            LIMIT 1
            "#,
        )
        .bind(volcano_id)
        .bind(mode.as_str())
        .bind(rev_key)
        .fetch_optional(&mut *tx)
        .await?;

        if let Some(found) = existing_rev {
            if found.content_hash.as_slice() == hash.as_slice() {
                tx.commit().await?;
                return Ok((found.id, found.version_seq, false));
            }
            return Err(AppError::Conflict(
                "REVISION_CONTENT_MISMATCH",
                format!("source_revision_key '{rev_key}' sudah tercatat dengan konten berbeda."),
            ));
        }
    }

    let latest = sqlx::query_as::<_, LatestReportRow>(
        r#"
        SELECT id, version_seq, content_hash, source_revision_key, issued_at, updated_at
        FROM report_versions
        WHERE volcano_id = $1
          AND mode = $2
          AND NOT ('out_of_order_chronology' = ANY(quality_flags))
        ORDER BY version_seq DESC
        LIMIT 1
        "#,
    )
    .bind(volcano_id)
    .bind(mode.as_str())
    .fetch_optional(&mut *tx)
    .await?;

    let max_seq: Option<i64> = sqlx::query_scalar(
        "SELECT MAX(version_seq) FROM report_versions WHERE volcano_id = $1 AND mode = $2",
    )
    .bind(volcano_id)
    .bind(mode.as_str())
    .fetch_one(&mut *tx)
    .await?;
    let next_seq = max_seq.unwrap_or(0) + 1;

    let quality_flags = if let Some(latest_row) = latest {
        let same_hash = latest_row.content_hash.as_slice() == hash.as_slice();
        let same_rev = report.source_revision_key.is_none()
            || latest_row.source_revision_key == report.source_revision_key;
        if same_hash && same_rev {
            tx.commit().await?;
            return Ok((latest_row.id, latest_row.version_seq, false));
        }

        let incoming_ts = updated_at.or(issued_at);
        let latest_ts = latest_row.updated_at.or(latest_row.issued_at);
        let is_older_than_latest = matches!(
            (incoming_ts, latest_ts),
            (Some(inc), Some(lat)) if inc < lat
        );

        if is_older_than_latest {
            if report.source_revision_key.is_none() {
                let hist_match = sqlx::query_as::<_, HistoricalMatchRow>(
                    r#"
                    SELECT id, version_seq
                    FROM report_versions
                    WHERE volcano_id = $1
                      AND mode = $2
                      AND content_hash = $3
                      AND issued_at IS NOT DISTINCT FROM $4
                      AND updated_at IS NOT DISTINCT FROM $5
                    ORDER BY version_seq ASC
                    LIMIT 1
                    "#,
                )
                .bind(volcano_id)
                .bind(mode.as_str())
                .bind(hash.as_slice())
                .bind(issued_at)
                .bind(updated_at)
                .fetch_optional(&mut *tx)
                .await?;

                if let Some(found) = hist_match {
                    tx.commit().await?;
                    return Ok((found.id, found.version_seq, false));
                }
            }

            vec!["out_of_order_chronology".to_string()]
        } else {
            Vec::new()
        }
    } else {
        Vec::new()
    };

    let new_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO report_versions (
            id, volcano_id, mode, version_seq, source_report_id, source_revision_key,
            content_hash, title, level_raw, recommendation_raw, issued_at, updated_at,
            source_url, quality_flags
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
        "#,
    )
    .bind(new_id)
    .bind(volcano_id)
    .bind(mode.as_str())
    .bind(next_seq)
    .bind(&report.source_report_id)
    .bind(&report.source_revision_key)
    .bind(hash.as_slice())
    .bind(&report.title)
    .bind(&report.level_raw)
    .bind(&report.recommendation_raw)
    .bind(issued_at)
    .bind(updated_at)
    .bind(&report.source_url)
    .bind(&quality_flags)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    Ok((new_id, next_seq, true))
}

#[cfg(test)]
mod tests {
    use super::*;
    use time::Duration;

    #[test]
    fn material_hash_ignores_fetch_time_and_detects_changes() {
        let h1 = compute_material_hash(
            "v1",
            Some("r1"),
            Some("Judul A"),
            Some("Level II"),
            None,
            None,
            None,
        );
        let h2 = compute_material_hash(
            "v1",
            Some("r1"),
            Some("Judul A"),
            Some("Level II"),
            None,
            None,
            None,
        );
        let h3 = compute_material_hash(
            "v1",
            Some("r2"),
            Some("Judul A"),
            Some("Level III"),
            None,
            None,
            None,
        );
        assert_eq!(h1, h2);
        assert_ne!(h1, h3);
    }

    #[test]
    fn login_cooldown_enforces_one_hour_minimum() {
        let now = OffsetDateTime::now_utc();
        assert!(login_cooldown_elapsed(None, now));
        assert!(!login_cooldown_elapsed(
            Some(now - Duration::minutes(59)),
            now
        ));
        assert!(login_cooldown_elapsed(Some(now - Duration::hours(1)), now));
    }
}
