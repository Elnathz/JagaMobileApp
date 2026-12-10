use axum::{extract::State, http::StatusCode, Json};
use serde::Serialize;

use crate::{app_state::AppState, config::MagmaMode, error::AppError};

#[derive(Debug, Serialize)]
pub struct HealthResponse {
    pub status: &'static str,
}

#[derive(Debug, Serialize)]
pub struct ReadyResponse {
    pub status: &'static str,
    pub mode: &'static str,
    pub live_gate_ready: bool,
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

    let applied_migrations: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM _sqlx_migrations WHERE success = TRUE")
            .fetch_one(&state.db)
            .await
            .map_err(|err| {
                tracing::warn!(error = %err, "readiness migrations check failed");
                AppError::ServiceUnavailable("Migrasi database belum lengkap.".to_string())
            })?;

    if applied_migrations == 0 {
        return Err(AppError::ServiceUnavailable(
            "Migrasi database belum dijalankan.".to_string(),
        ));
    }

    if state.magma_mode == MagmaMode::Live && !state.live_gate_ready {
        return Err(AppError::ServiceUnavailable(
            "MAGMA_MODE=live belum memenuhi gate G01/G06 (mapping/kuota/TTL belum terverifikasi)."
                .to_string(),
        ));
    }

    Ok((
        StatusCode::OK,
        Json(ReadyResponse {
            status: "ready",
            mode: state.magma_mode.as_str(),
            live_gate_ready: state.live_gate_ready,
        }),
    ))
}
