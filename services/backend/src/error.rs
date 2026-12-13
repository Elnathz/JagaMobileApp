use axum::{
    http::{header, HeaderValue, StatusCode},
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
    #[error("invalid credentials")]
    InvalidCredentials,
    #[error("unauthorized ({0}): {1}")]
    Unauthorized(&'static str, String),
    #[error("password change required")]
    PasswordChangeRequired,
    #[error("forbidden ({0}): {1}")]
    Forbidden(&'static str, String),
    #[error("not found")]
    NotFound,
    #[error("conflict ({0}): {1}")]
    Conflict(&'static str, String),
    #[error("rate limited")]
    RateLimited { retry_after_secs: u64 },
    #[error("service not ready: {0}")]
    ServiceUnavailable(String),
    #[error("internal server error")]
    Internal(#[from] sqlx::Error),
    #[error("internal error: {0}")]
    InternalMsg(String),
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let mut retry_after: Option<u64> = None;
        let (status, code, message) = match self {
            Self::InvalidInput(msg) => (StatusCode::UNPROCESSABLE_ENTITY, "INVALID_INPUT", msg),
            Self::InvalidCredentials => (
                StatusCode::UNAUTHORIZED,
                "INVALID_CREDENTIALS",
                "Username atau kata sandi tidak valid.".to_string(),
            ),
            Self::Unauthorized(code, msg) => (StatusCode::UNAUTHORIZED, code, msg),
            Self::PasswordChangeRequired => (
                StatusCode::FORBIDDEN,
                "PASSWORD_CHANGE_REQUIRED",
                "Wajib mengganti kata sandi awal terlebih dahulu.".to_string(),
            ),
            Self::Forbidden(code, msg) => (StatusCode::FORBIDDEN, code, msg),
            Self::NotFound => (
                StatusCode::NOT_FOUND,
                "NOT_FOUND",
                "Data tidak ditemukan.".to_string(),
            ),
            Self::Conflict(code, msg) => (StatusCode::CONFLICT, code, msg),
            Self::RateLimited { retry_after_secs } => {
                retry_after = Some(retry_after_secs.max(1));
                (
                    StatusCode::TOO_MANY_REQUESTS,
                    "RATE_LIMITED",
                    "Terlalu banyak percobaan. Coba lagi nanti.".to_string(),
                )
            }
            Self::ServiceUnavailable(msg) => (StatusCode::SERVICE_UNAVAILABLE, "NOT_READY", msg),
            Self::Internal(err) => {
                tracing::error!(error = %err, "internal database error");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "INTERNAL_ERROR",
                    "Terjadi kesalahan internal.".to_string(),
                )
            }
            Self::InternalMsg(err) => {
                tracing::error!(error = %err, "internal server error");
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

        let mut resp = (status, Json(body)).into_response();
        if let Some(secs) = retry_after {
            if let Ok(val) = HeaderValue::from_str(&secs.to_string()) {
                resp.headers_mut().insert(header::RETRY_AFTER, val);
            }
        }
        resp
    }
}
