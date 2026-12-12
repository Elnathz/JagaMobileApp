use axum::{
    extract::{Path, State},
    http::StatusCode,
    Json,
};
use serde::Serialize;
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{app_state::AppState, config::MagmaMode, error::AppError, magma::Freshness};

#[derive(Debug, Serialize)]
pub struct EnvelopeMeta {
    pub request_id: String,
    pub server_time: String,
    pub mode: &'static str,
}

#[derive(Debug, Serialize)]
pub struct DataEnvelope<T: Serialize> {
    pub data: T,
    pub meta: EnvelopeMeta,
}

#[derive(Debug, Serialize, sqlx::FromRow)]
pub struct PublicVolcanoDto {
    pub id: Uuid,
    pub source_key: String,
    pub name: String,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: bool,
    pub mode: String,
}

#[derive(Debug, sqlx::FromRow)]
struct PublicReportRow {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub issued_at: Option<OffsetDateTime>,
    pub updated_at: Option<OffsetDateTime>,
    pub received_at: OffsetDateTime,
    pub source_url: Option<String>,
    pub quality_flags: Vec<String>,
    pub mode: String,
}

#[derive(Debug, sqlx::FromRow)]
struct UpstreamCacheRow {
    pub classification: String,
    pub fetched_at: Option<OffsetDateTime>,
    pub expires_at: Option<OffsetDateTime>,
}

#[derive(Debug, Serialize)]
pub struct PublicReportDto {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub is_current: bool,
    pub is_historical: bool,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub issued_at: Option<String>,
    pub updated_at: Option<String>,
    pub received_at: String,
    pub fetched_at: Option<String>,
    pub freshness: Freshness,
    pub quality_flags: Vec<String>,
    pub source: &'static str,
    pub source_url: Option<String>,
    pub disclaimer: &'static str,
    pub mode: String,
}

fn format_utc(dt: OffsetDateTime) -> String {
    dt.replace_nanosecond(0)
        .unwrap_or(dt)
        .format(&Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".to_string())
}

fn current_meta(mode: MagmaMode) -> EnvelopeMeta {
    EnvelopeMeta {
        request_id: Uuid::new_v4().to_string(),
        server_time: format_utc(OffsetDateTime::now_utc()),
        mode: mode.as_str(),
    }
}

fn derive_cache_status(
    cache: Option<UpstreamCacheRow>,
    mode: MagmaMode,
    now: OffsetDateTime,
) -> (Freshness, Option<String>) {
    match cache {
        Some(row) => {
            let fetched_at = row.fetched_at.map(format_utc);
            let expired = row.expires_at.is_some_and(|exp| exp < now);
            let freshness = match row.classification.as_str() {
                "invalid" | "unavailable" => Freshness::Unavailable,
                "stale" => Freshness::Stale,
                _ if expired => Freshness::Stale,
                "partial" => Freshness::Partial,
                "live" => {
                    if mode == MagmaMode::Live {
                        Freshness::Live
                    } else {
                        Freshness::Partial
                    }
                }
                _ => Freshness::Unavailable,
            };
            (freshness, fetched_at)
        }
        None => {
            let default_freshness = match mode {
                MagmaMode::Fixture => Freshness::Partial,
                MagmaMode::Live => Freshness::Cached,
            };
            (default_freshness, None)
        }
    }
}

pub async fn list_public_volcanoes(
    State(state): State<AppState>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicVolcanoDto>>>), AppError> {
    let rows = sqlx::query_as::<_, PublicVolcanoDto>(
        r#"
        SELECT id, source_key, name, latitude, longitude, coords_verified, mode
        FROM public_volcanoes
        WHERE mode = $1
        ORDER BY name ASC
        LIMIT 200
        "#,
    )
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: rows,
            meta: current_meta(state.magma_mode),
        }),
    ))
}

pub async fn list_volcano_reports(
    State(state): State<AppState>,
    Path(volcano_id): Path<Uuid>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicReportDto>>>), AppError> {
    let rows = sqlx::query_as::<_, PublicReportRow>(
        r#"
        SELECT id, volcano_id, version_seq, title, level_raw, recommendation_raw,
               issued_at, updated_at, received_at, source_url, quality_flags, mode
        FROM report_versions
        WHERE volcano_id = $1 AND mode = $2
        ORDER BY ('out_of_order_chronology' = ANY(quality_flags)) ASC, version_seq DESC
        LIMIT 50
        "#,
    )
    .bind(volcano_id)
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    let current_id = rows
        .iter()
        .find(|r| {
            !r.quality_flags
                .iter()
                .any(|f| f == "out_of_order_chronology")
        })
        .map(|r| r.id);

    let cache_key = format!("volcano_reports:{}:{volcano_id}", state.magma_mode.as_str());
    let cache_row = sqlx::query_as::<_, UpstreamCacheRow>(
        "SELECT classification, fetched_at, expires_at FROM upstream_cache WHERE cache_key = $1",
    )
    .bind(&cache_key)
    .fetch_optional(&state.db)
    .await?;

    let (current_freshness, current_fetched_at) =
        derive_cache_status(cache_row, state.magma_mode, OffsetDateTime::now_utc());
    let historical_freshness = match state.magma_mode {
        MagmaMode::Fixture => Freshness::Partial,
        MagmaMode::Live => Freshness::Cached,
    };

    let dtos = rows
        .into_iter()
        .map(|r| {
            let is_current = current_id == Some(r.id);
            let (freshness, fetched_at) = if is_current {
                (current_freshness, current_fetched_at.clone())
            } else {
                (historical_freshness, None)
            };
            let source = if r.mode == "live" {
                "MAGMA Indonesia, PVMBG"
            } else {
                "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG"
            };
            PublicReportDto {
                id: r.id,
                volcano_id: r.volcano_id,
                version_seq: r.version_seq,
                is_current,
                is_historical: !is_current,
                title: r.title,
                level_raw: r.level_raw,
                recommendation_raw: r.recommendation_raw,
                issued_at: r.issued_at.map(format_utc),
                updated_at: r.updated_at.map(format_utc),
                received_at: format_utc(r.received_at),
                fetched_at,
                freshness,
                quality_flags: r.quality_flags,
                source,
                source_url: r.source_url,
                disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
                mode: r.mode,
            }
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: dtos,
            meta: current_meta(state.magma_mode),
        }),
    ))
}
