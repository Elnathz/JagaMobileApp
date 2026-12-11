use std::{convert::Infallible, time::Duration};

use axum::{
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode},
    response::sse::{Event, KeepAlive, Sse},
    Json,
};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use tokio_stream::{wrappers::BroadcastStream, Stream, StreamExt};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{format_utc, parse_cycle_mode},
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::{AppState, SseHint},
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Deserialize, Default)]
pub struct StreamQuery {
    pub mode: Option<String>,
    pub since: Option<i64>,
}

#[derive(Debug, Serialize)]
struct SseConnectedPayload {
    mode: String,
    scope_epoch: i64,
    latest_seq: i64,
}

#[derive(Debug, Serialize)]
struct SseInvalidatePayload {
    mode: String,
    seq: i64,
    entity_kind: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct InboxQuery {
    pub mode: Option<String>,
    pub unread_only: Option<bool>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct InboxDbRow {
    id: Uuid,
    mode: String,
    kind: String,
    audience_role: Option<String>,
    audience_area_id: Option<Uuid>,
    ref_entity_kind: String,
    ref_entity_id: Uuid,
    change_seq: Option<i64>,
    created_at: OffsetDateTime,
    read_at: Option<OffsetDateTime>,
}

#[derive(Debug, Serialize)]
pub struct InboxItemDto {
    pub id: Uuid,
    pub mode: String,
    pub kind: String,
    pub audience_role: Option<String>,
    pub audience_area_id: Option<Uuid>,
    pub ref_entity_kind: String,
    pub ref_entity_id: Uuid,
    pub change_seq: Option<i64>,
    pub is_read: bool,
    pub read_at: Option<String>,
    pub created_at: String,
}

#[derive(Debug, Serialize)]
pub struct InboxListData {
    pub mode: String,
    pub unread_count: i64,
    pub items: Vec<InboxItemDto>,
}

#[derive(Debug, Serialize)]
pub struct MarkInboxReadData {
    pub id: Uuid,
    pub is_read: bool,
    pub read_at: String,
    pub persisted_server_side: bool,
}

fn hint_visible_to_member(hint: &SseHint, member: &ActiveMember, target_mode: &str) -> bool {
    if hint.community_id != member.community_id || hint.mode != target_mode {
        return false;
    }
    if member.is_desa_coordinator() {
        return true;
    }
    if member.role == "coordinator" || member.role == "volunteer" {
        return hint.scope_area_id.is_none() || hint.scope_area_id == member.area_id;
    }
    // Residents receive non-PII invalidation hints for community cycles or their own area.
    hint.entity_kind == "cycle"
        || hint.scope_area_id.is_none()
        || (member.area_id.is_some() && hint.scope_area_id == member.area_id)
}

/// Authenticated foreground SSE wake stream (`event: connected`, `event: invalidate`).
/// Never carries PII; clients follow up via scoped `/api/v1/sync/pull` or `/api/v1/inbox`.
pub async fn stream_events(
    State(state): State<AppState>,
    member: ActiveMember,
    headers: HeaderMap,
    Query(query): Query<StreamQuery>,
) -> Result<Sse<impl Stream<Item = Result<Event, Infallible>>>, AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?.to_string();

    let header_since = headers
        .get("last-event-id")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.trim().parse::<i64>().ok());
    let since = query.since.or(header_since).unwrap_or(0).max(0);

    // Subscribe BEFORE querying latest_seq so no event committed during handshake is missed.
    let rx = state.sse_tx.subscribe();

    let latest_seq: i64 = sqlx::query_scalar(
        "SELECT COALESCE(MAX(seq), 0)::BIGINT FROM changes WHERE community_id = $1 AND mode = $2",
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_one(&state.db)
    .await?;

    let mut initial_events: Vec<Result<Event, Infallible>> = Vec::with_capacity(2);
    let connected_json = serde_json::to_string(&SseConnectedPayload {
        mode: mode.clone(),
        scope_epoch: member.scope_epoch,
        latest_seq,
    })
    .unwrap_or_else(|_| "{}".to_string());
    initial_events.push(Ok(Event::default()
        .event("connected")
        .id(latest_seq.to_string())
        .data(connected_json)));

    if latest_seq > since {
        let catchup_json = serde_json::to_string(&SseInvalidatePayload {
            mode: mode.clone(),
            seq: latest_seq,
            entity_kind: "catchup".to_string(),
        })
        .unwrap_or_else(|_| "{}".to_string());
        initial_events.push(Ok(Event::default()
            .event("invalidate")
            .id(latest_seq.to_string())
            .data(catchup_json)));
    }

    let initial_stream = tokio_stream::iter(initial_events);
    let live_stream = BroadcastStream::new(rx).filter_map(move |msg| match msg {
        Ok(hint) if hint_visible_to_member(&hint, &member, &mode) => {
            let payload = serde_json::to_string(&SseInvalidatePayload {
                mode: hint.mode,
                seq: hint.seq,
                entity_kind: hint.entity_kind,
            })
            .unwrap_or_else(|_| "{}".to_string());
            Some(Ok(Event::default()
                .event("invalidate")
                .id(hint.seq.to_string())
                .data(payload)))
        }
        Err(tokio_stream::wrappers::errors::BroadcastStreamRecvError::Lagged(_)) => {
            let payload = serde_json::to_string(&SseInvalidatePayload {
                mode: mode.clone(),
                seq: 0,
                entity_kind: "resync".to_string(),
            })
            .unwrap_or_else(|_| "{}".to_string());
            Some(Ok(Event::default().event("invalidate").data(payload)))
        }
        _ => None,
    });

    let combined = initial_stream.chain(live_stream);

    Ok(Sse::new(combined).keep_alive(
        KeepAlive::new()
            .interval(Duration::from_secs(15))
            .text("ping"),
    ))
}

async fn resolve_member_area_id(
    state: &AppState,
    member: &ActiveMember,
) -> Result<Option<Uuid>, AppError> {
    if member.area_id.is_some() {
        return Ok(member.area_id);
    }
    if let Some(hh_id) = member.household_id {
        let area: Option<Uuid> = sqlx::query_scalar(
            "SELECT area_id FROM households WHERE community_id = $1 AND id = $2",
        )
        .bind(member.community_id)
        .bind(hh_id)
        .fetch_optional(&state.db)
        .await?;
        return Ok(area);
    }
    Ok(None)
}

pub async fn list_inbox(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<InboxQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<InboxListData>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let unread_only = query.unread_only.unwrap_or(false);
    let limit = query.limit.unwrap_or(50).clamp(1, 100);

    let effective_area_id = if member.is_desa_coordinator() {
        None
    } else {
        resolve_member_area_id(&state, &member).await?
    };

    let rows = sqlx::query_as::<_, InboxDbRow>(
        r#"
        SELECT i.id, i.mode, i.kind, i.audience_role, i.audience_area_id,
               i.ref_entity_kind, i.ref_entity_id, i.change_seq, i.created_at,
               rs.read_at
        FROM inbox_items i
        LEFT JOIN read_state rs
          ON rs.inbox_item_id = i.id
         AND $5::UUID IS NOT NULL
         AND rs.device_id = $5
        WHERE i.community_id = $1
          AND i.mode = $2
          AND (i.audience_membership_id IS NULL OR i.audience_membership_id = $3)
          AND (i.audience_role IS NULL OR i.audience_role = $4)
          AND (
              $6::BOOL = TRUE
              OR i.audience_area_id IS NULL
              OR i.audience_area_id = $7
          )
          AND ($8::BOOL = FALSE OR rs.read_at IS NULL)
        ORDER BY i.created_at DESC
        LIMIT $9
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(member.membership_id)
    .bind(&member.role)
    .bind(member.device_id)
    .bind(member.is_desa_coordinator())
    .bind(effective_area_id)
    .bind(unread_only)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let unread_count: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM inbox_items i
        LEFT JOIN read_state rs
          ON rs.inbox_item_id = i.id
         AND $5::UUID IS NOT NULL
         AND rs.device_id = $5
        WHERE i.community_id = $1
          AND i.mode = $2
          AND (i.audience_membership_id IS NULL OR i.audience_membership_id = $3)
          AND (i.audience_role IS NULL OR i.audience_role = $4)
          AND (
              $6::BOOL = TRUE
              OR i.audience_area_id IS NULL
              OR i.audience_area_id = $7
          )
          AND rs.read_at IS NULL
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(member.membership_id)
    .bind(&member.role)
    .bind(member.device_id)
    .bind(member.is_desa_coordinator())
    .bind(effective_area_id)
    .fetch_one(&state.db)
    .await?;

    let items = rows
        .into_iter()
        .map(|r| InboxItemDto {
            id: r.id,
            mode: r.mode,
            kind: r.kind,
            audience_role: r.audience_role,
            audience_area_id: r.audience_area_id,
            ref_entity_kind: r.ref_entity_kind,
            ref_entity_id: r.ref_entity_id,
            change_seq: r.change_seq,
            is_read: r.read_at.is_some(),
            read_at: r.read_at.map(format_utc),
            created_at: format_utc(r.created_at),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            InboxListData {
                mode: mode.to_string(),
                unread_count,
                items,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn mark_inbox_read(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(inbox_id): Path<Uuid>,
) -> Result<(StatusCode, Json<ApiEnvelope<MarkInboxReadData>>), AppError> {
    let effective_area_id = if member.is_desa_coordinator() {
        None
    } else {
        resolve_member_area_id(&state, &member).await?
    };

    let visible: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM inbox_items i
            WHERE i.id = $1
              AND i.community_id = $2
              AND (i.audience_membership_id IS NULL OR i.audience_membership_id = $3)
              AND (i.audience_role IS NULL OR i.audience_role = $4)
              AND (
                  $5::BOOL = TRUE
                  OR i.audience_area_id IS NULL
                  OR i.audience_area_id = $6
              )
        )
        "#,
    )
    .bind(inbox_id)
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(&member.role)
    .bind(member.is_desa_coordinator())
    .bind(effective_area_id)
    .fetch_one(&state.db)
    .await?;

    if !visible {
        return Err(AppError::NotFound);
    }

    let now = OffsetDateTime::now_utc();
    let persisted = if let Some(dev_id) = member.device_id {
        sqlx::query(
            r#"
            INSERT INTO read_state (inbox_item_id, device_id, read_at)
            VALUES ($1, $2, $3)
            ON CONFLICT (inbox_item_id, device_id) DO UPDATE SET read_at = EXCLUDED.read_at
            "#,
        )
        .bind(inbox_id)
        .bind(dev_id)
        .bind(now)
        .execute(&state.db)
        .await?;
        true
    } else {
        false
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            MarkInboxReadData {
                id: inbox_id,
                is_read: true,
                read_at: format_utc(now),
                persisted_server_side: persisted,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
