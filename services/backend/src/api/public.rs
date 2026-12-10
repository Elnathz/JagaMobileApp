use axum::{
    extract::{Path, State},
    http::StatusCode,
    Json,
};
use serde::Serialize;
use uuid::Uuid;

use crate::{app_state::AppState, error::AppError};

#[derive(Debug, Serialize)]
pub struct EnvelopeMeta {
    pub request_id: String,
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

#[derive(Debug, Serialize, sqlx::FromRow)]
pub struct PublicReportDto {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub mode: String,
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
        LIMIT 50
        "#,
    )
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: rows,
            meta: EnvelopeMeta {
                request_id: Uuid::new_v4().to_string(),
                mode: state.magma_mode.as_str(),
            },
        }),
    ))
}

pub async fn list_volcano_reports(
    State(state): State<AppState>,
    Path(volcano_id): Path<Uuid>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicReportDto>>>), AppError> {
    let rows = sqlx::query_as::<_, PublicReportDto>(
        r#"
        SELECT id, volcano_id, version_seq, title, level_raw, recommendation_raw, mode
        FROM report_versions
        WHERE volcano_id = $1 AND mode = $2
        ORDER BY version_seq DESC
        LIMIT 50
        "#,
    )
    .bind(volcano_id)
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: rows,
            meta: EnvelopeMeta {
                request_id: Uuid::new_v4().to_string(),
                mode: state.magma_mode.as_str(),
            },
        }),
    ))
}
