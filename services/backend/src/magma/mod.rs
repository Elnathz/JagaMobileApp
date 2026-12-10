use serde::Serialize;
use sqlx::{PgPool, Postgres, Transaction};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{config::MagmaMode, error::AppError, sync::canonical_hash_sha256};

pub const MIN_LOGIN_INTERVAL_SECONDS: i64 = 3600;
pub const MIN_POLL_INTERVAL_SECONDS: u64 = 3;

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

pub async fn reserve_quota_tx(
    tx: &mut Transaction<'_, Postgres>,
    fingerprint: &str,
    bucket: &str,
    window_kind: &str,
    window_start: OffsetDateTime,
    limit_value: i64,
) -> Result<bool, sqlx::Error> {
    let updated: Option<i64> = sqlx::query_scalar(
        r#"
        INSERT INTO upstream_quota (credential_fingerprint, bucket, window_kind, window_start, used, limit_value)
        VALUES ($1, $2, $3, $4, 1, $5)
        ON CONFLICT (credential_fingerprint, bucket, window_kind, window_start)
        DO UPDATE SET used = upstream_quota.used + 1
        WHERE upstream_quota.used < upstream_quota.limit_value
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

/// Inserts a new immutable report_version only when the latest version differs
/// in material hash or revision key (A -> A is no-op; A -> B -> A creates v3).
pub async fn record_report_version_if_changed(
    pool: &PgPool,
    volcano_id: Uuid,
    mode: MagmaMode,
    report: &NormalizedReport,
) -> Result<(Uuid, i64, bool), AppError> {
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

    let latest: Option<(Uuid, i64, Vec<u8>, Option<String>)> = sqlx::query_as(
        r#"
        SELECT id, version_seq, content_hash, source_revision_key
        FROM report_versions
        WHERE volcano_id = $1 AND mode = $2
        ORDER BY version_seq DESC
        LIMIT 1
        FOR UPDATE
        "#,
    )
    .bind(volcano_id)
    .bind(mode.as_str())
    .fetch_optional(&mut *tx)
    .await?;

    if let Some((existing_id, seq, existing_hash, existing_rev)) = latest {
        let same_hash = existing_hash.as_slice() == hash.as_slice();
        let same_rev = existing_rev == report.source_revision_key;
        if same_hash && same_rev {
            tx.commit().await?;
            return Ok((existing_id, seq, false));
        }
        let next_seq = seq + 1;
        let new_id = Uuid::new_v4();
        sqlx::query(
            r#"
            INSERT INTO report_versions (id, volcano_id, mode, version_seq, source_report_id, source_revision_key, content_hash, title, level_raw, recommendation_raw)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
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
        .execute(&mut *tx)
        .await?;

        tx.commit().await?;
        return Ok((new_id, next_seq, true));
    }

    let new_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO report_versions (id, volcano_id, mode, version_seq, source_report_id, source_revision_key, content_hash, title, level_raw, recommendation_raw)
        VALUES ($1, $2, $3, 1, $4, $5, $6, $7, $8, $9)
        "#,
    )
    .bind(new_id)
    .bind(volcano_id)
    .bind(mode.as_str())
    .bind(&report.source_report_id)
    .bind(&report.source_revision_key)
    .bind(hash.as_slice())
    .bind(&report.title)
    .bind(&report.level_raw)
    .bind(&report.recommendation_raw)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    Ok((new_id, 1, true))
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
