use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{format_utc, parse_cycle_mode},
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Deserialize, Default)]
pub struct SyncPullQuery {
    pub cursor: Option<String>,
    pub mode: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize, Deserialize)]
struct OpaqueCursor {
    v: u8,
    mode: String,
    epoch: i64,
    scope_epoch: i64,
    seq: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct ChangeRow {
    seq: i64,
    entity_kind: String,
    entity_id: Uuid,
    op: String,
    entity_version: Option<i64>,
    scope_area_id: Option<Uuid>,
    scope_operation_id: Option<Uuid>,
    scope_site_id: Option<Uuid>,
    created_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct SyncPullItemDto {
    pub seq: i64,
    pub entity_kind: String,
    pub entity_id: Uuid,
    pub op: String,
    pub entity_version: Option<i64>,
    pub scope_area_id: Option<Uuid>,
    pub scope_operation_id: Option<Uuid>,
    pub scope_site_id: Option<Uuid>,
    pub created_at: String,
    pub entity: Option<serde_json::Value>,
}

#[derive(Debug, Serialize)]
pub struct SyncPullData {
    pub mode: String,
    pub epoch: i64,
    pub scope_epoch: i64,
    pub last_seq: i64,
    pub next_cursor: String,
    pub has_more: bool,
    pub items: Vec<SyncPullItemDto>,
}

pub fn encode_cursor(mode: &str, epoch: i64, scope_epoch: i64, seq: i64) -> String {
    let payload = OpaqueCursor {
        v: 1,
        mode: mode.to_string(),
        epoch,
        scope_epoch,
        seq,
    };
    let bytes = serde_json::to_vec(&payload).unwrap_or_default();
    URL_SAFE_NO_PAD.encode(bytes)
}

fn decode_cursor(raw: &str) -> Result<OpaqueCursor, AppError> {
    let bytes = URL_SAFE_NO_PAD
        .decode(raw.trim())
        .map_err(|_| AppError::InvalidInput("cursor tidak valid.".to_string()))?;
    let parsed: OpaqueCursor = serde_json::from_slice(&bytes)
        .map_err(|_| AppError::InvalidInput("Format cursor tidak valid.".to_string()))?;
    if parsed.v != 1 || parsed.seq < 0 || parsed.epoch < 1 || parsed.scope_epoch < 1 {
        return Err(AppError::InvalidInput(
            "Nilai cursor tidak valid.".to_string(),
        ));
    }
    let _ = parse_cycle_mode(Some(&parsed.mode))?;
    Ok(parsed)
}

async fn hydrate_projection(
    state: &AppState,
    community_id: Uuid,
    entity_kind: &str,
    entity_id: Uuid,
) -> Result<Option<serde_json::Value>, AppError> {
    let val: Option<serde_json::Value> = match entity_kind {
        "cycle" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'report_version_id', report_version_id,
                    'status', status,
                    'version', version,
                    'local_note', local_note,
                    'opened_at', opened_at,
                    'closed_at', closed_at,
                    'superseded_by', superseded_by
                )
                FROM info_cycles
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "help_request" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'subject_kind', subject_kind,
                    'household_id', household_id,
                    'resident_id', resident_id,
                    'cycle_id', cycle_id,
                    'operation_id', operation_id,
                    'category', category,
                    'status', status,
                    'version', version,
                    'close_reason', close_reason,
                    'updated_at', updated_at
                )
                FROM help_requests
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "task" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'kind', kind,
                    'request_id', request_id,
                    'subject_kind', subject_kind,
                    'household_id', household_id,
                    'resident_id', resident_id,
                    'cycle_id', cycle_id,
                    'operation_id', operation_id,
                    'assignee_membership_id', assignee_membership_id,
                    'status', status,
                    'outcome', outcome,
                    'version', version,
                    'updated_at', updated_at
                )
                FROM tasks
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "acknowledgement" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'cycle_id', cycle_id,
                    'household_id', household_id,
                    'channel', channel,
                    'confirmation_method', confirmation_method,
                    'recorded_by', recorded_by,
                    'occurred_at', occurred_at,
                    'received_at', received_at
                )
                FROM acknowledgements
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "area" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'parent_id', parent_id,
                    'kind', kind,
                    'label', label,
                    'active', active,
                    'version', version,
                    'updated_at', updated_at
                )
                FROM areas
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "household" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'area_id', area_id,
                    'local_code', local_code,
                    'active', active,
                    'version', version,
                    'roster_source', roster_source,
                    'updated_at', updated_at
                )
                FROM households
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "resident" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', r.id,
                    'community_id', r.community_id,
                    'household_id', r.household_id,
                    'area_id', h.area_id,
                    'display_name', r.display_name,
                    'age_band', r.age_band,
                    'active', r.active,
                    'assessed_at', r.assessed_at,
                    'version', r.version,
                    'priority_band', COALESCE(pa.band, 'UNASSESSED'),
                    'updated_at', r.updated_at
                )
                FROM residents r
                JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                LEFT JOIN priority_assessments pa
                  ON pa.community_id = r.community_id
                 AND pa.resident_id = r.id
                 AND pa.superseded_at IS NULL
                WHERE r.community_id = $1 AND r.id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "priority_assessment" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', pa.id,
                    'resident_id', pa.resident_id,
                    'rule_version', rs.rule_version,
                    'band', pa.band,
                    'computed_band', pa.computed_band,
                    'reason_codes', pa.reason_codes,
                    'is_override', pa.is_override,
                    'override_reason', pa.override_reason,
                    'override_expires_at', pa.override_expires_at,
                    'assessed_at', pa.assessed_at
                )
                FROM priority_assessments pa
                JOIN priority_rule_sets rs ON rs.id = pa.rule_set_id
                WHERE pa.community_id = $1 AND pa.id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "site" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'kind', kind,
                    'label', label,
                    'state', state,
                    'capacity', capacity,
                    'public_visible', public_visible,
                    'version', version,
                    'reviewed_at', reviewed_at
                )
                FROM sites
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "operation" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'volcano_id', volcano_id,
                    'authority_ref', authority_ref,
                    'status', status,
                    'version', version,
                    'opened_at', opened_at,
                    'closed_at', closed_at
                )
                FROM operations
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "person_operation_state" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'operation_id', operation_id,
                    'resident_id', resident_id,
                    'status', status,
                    'version', version,
                    'conflict', conflict,
                    'last_verified_observation_id', last_verified_observation_id,
                    'latest_report_observation_id', latest_report_observation_id,
                    'as_of', as_of
                )
                FROM person_operation_state
                WHERE community_id = $1 AND resident_id = $2
                ORDER BY as_of DESC
                LIMIT 1
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "visitor" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'operation_id', operation_id,
                    'site_id', site_id,
                    'minimal_label', minimal_label,
                    'observation_code', observation_code,
                    'status', status,
                    'observed_at', observed_at
                )
                FROM visitors
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "recovery_case" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'case_id', id,
                    'mode', mode,
                    'source_operation_id', source_operation_id,
                    'original_help_id', original_help_id,
                    'subject_kind', subject_kind,
                    'subject_ref', subject_ref,
                    'category', category,
                    'status', status,
                    'assignee_ref', assignee_ref,
                    'next_review_at', next_review_at,
                    'version', version,
                    'created_at', created_at,
                    'updated_at', updated_at
                )
                FROM recovery_cases
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "contingency_journal" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'authority_ref', authority_ref,
                    'authority_source', authority_source,
                    'authority_observed_at', authority_observed_at,
                    'actor_id', actor_id,
                    'status', status,
                    'created_at', created_at
                )
                FROM contingency_journals
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "review_case" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'mode', mode,
                    'kind', kind,
                    'subject_kind', subject_kind,
                    'subject_id', subject_id,
                    'status', status,
                    'disposition', disposition,
                    'disposition_reason', disposition_reason,
                    'version', version,
                    'resolved_at', resolved_at
                )
                FROM review_cases
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        "handover" => {
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', id,
                    'community_id', community_id,
                    'operation_id', operation_id,
                    'site_id', site_id,
                    'outgoing_actor_id', outgoing_actor_id,
                    'incoming_actor_id', incoming_actor_id,
                    'pending_manifest', pending_manifest,
                    'unresolved_case_ids', unresolved_case_ids,
                    'status', status,
                    'created_at', created_at,
                    'acknowledged_at', acknowledged_at
                )
                FROM handovers
                WHERE community_id = $1 AND id = $2
                "#,
            )
            .bind(community_id)
            .bind(entity_id)
            .fetch_optional(&state.db)
            .await?
        }
        _ => None,
    };

    Ok(val)
}

pub async fn pull_sync_projections(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<SyncPullQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<SyncPullData>>), AppError> {
    let limit = query.limit.unwrap_or(50).clamp(1, 100);

    let (mode, since, cursor_epoch, cursor_scope_epoch) = match query
        .cursor
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "initial")
    {
        Some(raw) => {
            let decoded = decode_cursor(raw)?;
            (
                decoded.mode,
                decoded.seq,
                Some(decoded.epoch),
                Some(decoded.scope_epoch),
            )
        }
        None => {
            let mode = parse_cycle_mode(query.mode.as_deref())?.to_string();
            (mode, 0_i64, None, None)
        }
    };

    let current_epoch: i64 =
        sqlx::query_scalar("SELECT epoch FROM community_seq WHERE community_id = $1 AND mode = $2")
            .bind(member.community_id)
            .bind(&mode)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or(1);

    if let Some(ce) = cursor_epoch {
        if ce != current_epoch {
            return Err(AppError::Conflict(
                "CURSOR_RESET_REQUIRED",
                format!(
                    "Epoch sinkronisasi berubah menjadi {current_epoch}; lakukan resync penuh."
                ),
            ));
        }
    }
    if let Some(cse) = cursor_scope_epoch {
        if cse != member.scope_epoch {
            return Err(AppError::Conflict(
                "CURSOR_RESET_REQUIRED",
                format!(
                    "Scope epoch berubah menjadi {}; lakukan resync penuh.",
                    member.scope_epoch
                ),
            ));
        }
    }

    let mut rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1 AND mode = $2 AND seq > $3
            ORDER BY seq ASC
            LIMIT $4
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else if member.is_rt_coordinator() {
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1
              AND mode = $2
              AND seq > $3
              AND (scope_area_id IS NULL OR scope_area_id = $4)
            ORDER BY seq ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(member.area_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else if member.role == "volunteer" {
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                   c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at
            FROM changes c
            WHERE c.community_id = $1
              AND c.mode = $2
              AND c.seq > $3
              AND (
                  c.entity_kind = 'cycle'
                  OR (c.scope_area_id IS NOT NULL AND c.scope_area_id = $4)
                  OR (
                      c.entity_kind = 'task'
                      AND EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = c.community_id
                            AND t.id = c.entity_id
                            AND t.assignee_membership_id = $5
                      )
                  )
              )
            ORDER BY c.seq ASC
            LIMIT $6
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(member.area_id)
        .bind(member.membership_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else {
        // Resident: only cycles + own/granted household & resident projections
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                   c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at
            FROM changes c
            WHERE c.community_id = $1
              AND c.mode = $2
              AND c.seq > $3
              AND (
                  c.entity_kind = 'cycle'
                  OR (
                      c.entity_kind = 'household'
                      AND (
                          c.entity_id = $4
                          OR EXISTS (
                              SELECT 1 FROM account_subjects asub
                              WHERE asub.community_id = c.community_id
                                AND asub.membership_id = $5
                                AND asub.revoked_at IS NULL
                                AND asub.household_id = c.entity_id
                          )
                      )
                  )
                  OR (
                      c.entity_kind = 'resident'
                      AND EXISTS (
                          SELECT 1 FROM residents r
                          WHERE r.community_id = c.community_id
                            AND r.id = c.entity_id
                            AND (
                                r.household_id = $4
                                OR EXISTS (
                                    SELECT 1 FROM account_subjects asub
                                    WHERE asub.community_id = c.community_id
                                      AND asub.membership_id = $5
                                      AND asub.revoked_at IS NULL
                                      AND (asub.resident_id = r.id OR asub.household_id = r.household_id)
                                )
                            )
                      )
                  )
                  OR (
                      c.entity_kind = 'help_request'
                      AND EXISTS (
                          SELECT 1
                          FROM help_requests hr
                          LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                          WHERE hr.community_id = c.community_id
                            AND hr.id = c.entity_id
                            AND (
                                COALESCE(hr.household_id, r.household_id) = $4
                                OR EXISTS (
                                    SELECT 1 FROM account_subjects asub
                                    WHERE asub.community_id = c.community_id
                                      AND asub.membership_id = $5
                                      AND asub.revoked_at IS NULL
                                      AND (
                                          asub.household_id = COALESCE(hr.household_id, r.household_id)
                                          OR asub.resident_id = hr.resident_id
                                      )
                                )
                            )
                      )
                  )
                  OR (
                      c.entity_kind = 'acknowledgement'
                      AND EXISTS (
                          SELECT 1 FROM acknowledgements a
                          WHERE a.community_id = c.community_id
                            AND a.id = c.entity_id
                            AND (
                                a.household_id = $4
                                OR EXISTS (
                                    SELECT 1 FROM account_subjects asub
                                    WHERE asub.community_id = c.community_id
                                      AND asub.membership_id = $5
                                      AND asub.revoked_at IS NULL
                                      AND asub.household_id = a.household_id
                                )
                            )
                      )
                  )
              )
            ORDER BY c.seq ASC
            LIMIT $6
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(member.household_id)
        .bind(member.membership_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    };

    let has_more = rows.len() > limit as usize;
    if has_more {
        rows.truncate(limit as usize);
    }

    let last_seq = rows.last().map(|r| r.seq).unwrap_or(since);
    let mut items = Vec::with_capacity(rows.len());
    for row in rows {
        let entity = if row.op == "delete" {
            None
        } else {
            hydrate_projection(&state, member.community_id, &row.entity_kind, row.entity_id).await?
        };
        items.push(SyncPullItemDto {
            seq: row.seq,
            entity_kind: row.entity_kind,
            entity_id: row.entity_id,
            op: row.op,
            entity_version: row.entity_version,
            scope_area_id: row.scope_area_id,
            scope_operation_id: row.scope_operation_id,
            scope_site_id: row.scope_site_id,
            created_at: format_utc(row.created_at),
            entity,
        });
    }

    let next_cursor = encode_cursor(&mode, current_epoch, member.scope_epoch, last_seq);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            SyncPullData {
                mode,
                epoch: current_epoch,
                scope_epoch: member.scope_epoch,
                last_seq,
                next_cursor,
                has_more,
                items,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize, Default)]
pub struct BootstrapQuery {
    pub mode: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct BootstrapSessionDto {
    pub account_id: Uuid,
    pub membership_id: Uuid,
    pub community_id: Uuid,
    pub role: String,
    pub area_id: Option<Uuid>,
    pub household_id: Option<Uuid>,
    pub scope_epoch: i64,
}

#[derive(Debug, Serialize)]
pub struct BootstrapCountsDto {
    pub open_help_requests: i64,
    pub unread_inbox_items: i64,
    pub open_reviews: i64,
}

#[derive(Debug, Serialize)]
pub struct BootstrapData {
    pub mode: String,
    pub data_mode: &'static str,
    pub epoch: i64,
    pub last_seq: i64,
    pub cursor: String,
    pub server_time_utc: String,
    pub active_cycle_id: Option<Uuid>,
    pub active_operation_id: Option<Uuid>,
    pub session: BootstrapSessionDto,
    pub counts: BootstrapCountsDto,
}

pub async fn get_bootstrap(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<BootstrapQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<BootstrapData>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?.to_string();

    let mut tx = state.db.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        .execute(&mut *tx)
        .await?;

    let seq_row: Option<(i64, i64)> = sqlx::query_as(
        "SELECT epoch, GREATEST(next_seq - 1, 0) FROM community_seq WHERE community_id = $1 AND mode = $2",
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_optional(&mut *tx)
    .await?;
    let (epoch, last_seq) = seq_row.unwrap_or((1, 0));

    let active_cycle_id: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM info_cycles WHERE community_id = $1 AND mode = $2 AND status = 'OPEN' ORDER BY opened_at DESC LIMIT 1",
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_optional(&mut *tx)
    .await?;

    let active_operation_id: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM operations WHERE community_id = $1 AND mode = $2 AND status = 'OPEN' ORDER BY created_at DESC LIMIT 1",
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_optional(&mut *tx)
    .await?;

    let open_help_requests: i64 = if member.is_desa_coordinator() {
        sqlx::query_scalar(
            "SELECT COUNT(*)::bigint FROM help_requests WHERE community_id = $1 AND mode = $2 AND status IN ('OPEN', 'ACKED')",
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_one(&mut *tx)
        .await?
    } else if member.is_rt_coordinator() || member.role == "volunteer" {
        sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::bigint
            FROM help_requests hr
            LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
            LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = COALESCE(hr.household_id, r.household_id)
            WHERE hr.community_id = $1
              AND hr.mode = $2
              AND hr.status IN ('OPEN', 'ACKED')
              AND ($3::uuid IS NULL OR h.area_id = $3)
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.area_id)
        .fetch_one(&mut *tx)
        .await?
    } else {
        sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::bigint
            FROM help_requests hr
            LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
            WHERE hr.community_id = $1
              AND hr.mode = $2
              AND hr.status IN ('OPEN', 'ACKED')
              AND (
                  COALESCE(hr.household_id, r.household_id) = $3
                  OR EXISTS (
                      SELECT 1 FROM account_subjects asub
                      WHERE asub.community_id = hr.community_id
                        AND asub.membership_id = $4
                        AND asub.revoked_at IS NULL
                        AND (
                            asub.household_id = COALESCE(hr.household_id, r.household_id)
                            OR asub.resident_id = hr.resident_id
                        )
                  )
              )
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.household_id)
        .bind(member.membership_id)
        .fetch_one(&mut *tx)
        .await?
    };

    let unread_inbox_items: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::bigint
        FROM inbox_items ii
        WHERE ii.community_id = $1
          AND ii.mode = $2
          AND NOT EXISTS (
              SELECT 1 FROM read_state rs
              WHERE rs.inbox_item_id = ii.id
                AND ($6::uuid IS NULL OR rs.device_id = $6)
          )
          AND (ii.audience_membership_id = $3 OR (ii.audience_membership_id IS NULL AND (ii.audience_role IS NULL OR ii.audience_role = $4)))
          AND (ii.audience_area_id IS NULL OR $5::uuid IS NULL OR ii.audience_area_id = $5)
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .bind(member.membership_id)
    .bind(&member.role)
    .bind(member.area_id)
    .bind(member.device_id)
    .fetch_one(&mut *tx)
    .await?;

    let open_reviews: i64 = if member.role == "coordinator" {
        sqlx::query_scalar(
            "SELECT COUNT(*)::bigint FROM review_cases WHERE community_id = $1 AND mode = $2 AND status IN ('OPEN', 'ASSIGNED')",
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_one(&mut *tx)
        .await?
    } else {
        0
    };

    tx.commit().await?;

    let cursor = encode_cursor(&mode, epoch, member.scope_epoch, last_seq);
    let server_time_utc = format_utc(OffsetDateTime::now_utc());

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            BootstrapData {
                mode,
                data_mode: state.magma_mode.as_str(),
                epoch,
                last_seq,
                cursor,
                server_time_utc,
                active_cycle_id,
                active_operation_id,
                session: BootstrapSessionDto {
                    account_id: member.account_id,
                    membership_id: member.membership_id,
                    community_id: member.community_id,
                    role: member.role,
                    area_id: member.area_id,
                    household_id: member.household_id,
                    scope_epoch: member.scope_epoch,
                },
                counts: BootstrapCountsDto {
                    open_help_requests,
                    unread_inbox_items,
                    open_reviews,
                },
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn opaque_cursor_roundtrip_works() {
        let encoded = encode_cursor("operational", 2, 5, 42);
        let decoded = decode_cursor(&encoded).expect("valid cursor");
        assert_eq!(decoded.mode, "operational");
        assert_eq!(decoded.epoch, 2);
        assert_eq!(decoded.scope_epoch, 5);
        assert_eq!(decoded.seq, 42);
    }
}
