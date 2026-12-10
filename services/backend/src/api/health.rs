use axum::{extract::State, http::StatusCode, Json};
use serde::Serialize;

use crate::{app_state::AppState, error::AppError};

#[derive(Debug, Serialize)]
pub struct HealthResponse {
    pub status: &'static str,
}

#[derive(Debug, Serialize)]
pub struct ReadyResponse {
    pub status: &'static str,
    pub mode: &'static str,
}

pub async fn health() -> (StatusCode, Json<HealthResponse>) {
    (StatusCode::OK, Json(HealthResponse { status: "ok" }))
}

pub async fn ready(
    State(state): State<AppState>,
) -> Result<(StatusCode, Json<ReadyResponse>), AppError> {
    sqlx::query_scalar::<_, i32>("SELECT 1")
        .fetch_one(&state.db)
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "readiness database check failed");
            AppError::ServiceUnavailable("Database belum siap.".to_string())
        })?;

    Ok((
        StatusCode::OK,
        Json(ReadyResponse {
            status: "ready",
            mode: state.magma_mode.as_str(),
        }),
    ))
}
