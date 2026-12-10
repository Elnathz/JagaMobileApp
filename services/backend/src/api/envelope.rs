use serde::Serialize;
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::config::MagmaMode;

#[derive(Debug, Serialize)]
pub struct ApiMeta {
    pub request_id: String,
    pub server_time: String,
    pub mode: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub scope_epoch: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct ApiEnvelope<T: Serialize> {
    pub data: T,
    pub meta: ApiMeta,
}

pub fn wrap_response<T: Serialize>(
    data: T,
    mode: MagmaMode,
    scope_epoch: Option<i64>,
) -> ApiEnvelope<T> {
    let now = OffsetDateTime::now_utc();
    let server_time = now
        .replace_nanosecond(0)
        .unwrap_or(now)
        .format(&Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".to_string());

    ApiEnvelope {
        data,
        meta: ApiMeta {
            request_id: Uuid::new_v4().to_string(),
            server_time,
            mode: mode.as_str(),
            scope_epoch,
        },
    }
}
