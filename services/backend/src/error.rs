use axum::{
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct ErrorEnvelope {
    pub error: ErrorBody,
}

#[derive(Debug, Serialize)]
pub struct ErrorBody {
    pub code: &'static str,
    pub message: String,
    pub request_id: String,
}

#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("resource not found")]
    NotFound,
    #[error("conflict {0}: {1}")]
    Conflict(&'static str, String),
    #[error("service not ready: {0}")]
    ServiceUnavailable(String),
    #[error("internal server error")]
    Internal(#[from] sqlx::Error),
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let (status, code, message) = match self {
            Self::InvalidInput(msg) => (StatusCode::UNPROCESSABLE_ENTITY, "INVALID_INPUT", msg),
            Self::NotFound => (
                StatusCode::NOT_FOUND,
                "NOT_FOUND",
                "Sumber daya tidak ditemukan.".to_string(),
            ),
            Self::Conflict(code, msg) => (StatusCode::CONFLICT, code, msg),
            Self::ServiceUnavailable(msg) => (StatusCode::SERVICE_UNAVAILABLE, "NOT_READY", msg),
            Self::Internal(err) => {
                tracing::error!(error = %err, "internal database error");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "INTERNAL_ERROR",
                    "Terjadi kesalahan internal.".to_string(),
                )
            }
        };

        let body = ErrorEnvelope {
            error: ErrorBody {
                code,
                message,
                request_id: uuid::Uuid::new_v4().to_string(),
            },
        };

        (status, Json(body)).into_response()
    }
}
