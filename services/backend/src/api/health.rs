use std::collections::HashMap;

use axum::{extract::State, http::StatusCode, Json};
use serde::Serialize;

use crate::{app_state::AppState, config::MagmaMode, error::AppError};

static MIGRATOR: sqlx::migrate::Migrator = sqlx::migrate!("./migrations");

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

    let applied: HashMap<i64, Vec<u8>> = sqlx::query_as::<_, (i64, Vec<u8>)>(
        "SELECT version, checksum FROM _sqlx_migrations WHERE success = TRUE",
    )
    .fetch_all(&state.db)
    .await
    .map_err(|err| {
        tracing::warn!(error = %err, "readiness migrations check failed");
        AppError::ServiceUnavailable("Migrasi database belum lengkap.".to_string())
    })?
    .into_iter()
    .collect();

    let invalid_migration = MIGRATOR
        .iter()
        .filter(|m| !m.migration_type.is_down_migration())
        .any(|m| applied.get(&m.version).map(Vec::as_slice) != Some(m.checksum.as_ref()));

    if invalid_migration {
        return Err(AppError::ServiceUnavailable(
            "Migrasi database belum lengkap atau tidak cocok dengan versi aplikasi.".to_string(),
        ));
    }

    if state.magma_mode == MagmaMode::Live && !state.live_gate_ready {
        return Err(AppError::ServiceUnavailable(
            "MAGMA_MODE=live dinonaktifkan (fail-closed) sampai adapter live terpasang dan gate G01/G06 terverifikasi."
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
