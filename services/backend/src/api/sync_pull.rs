use std::collections::HashMap;

use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use serde::{Deserialize, Serialize};
use sqlx::{PgConnection, Postgres, QueryBuilder};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{format_utc, parse_cycle_mode},
        envelope::{wrap_response, ApiEnvelope},
        scope::{can_read_operation, can_read_site, can_read_visitor},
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

async fn resolve_effective_area_id<'e, E>(
    executor: E,
    member: &ActiveMember,
) -> Result<Option<Uuid>, AppError>
where
    E: sqlx::PgExecutor<'e>,
{
    if member.area_id.is_some() {
        return Ok(member.area_id);
    }
    if let Some(hh_id) = member.household_id {
        let area: Option<Uuid> = sqlx::query_scalar(
            "SELECT area_id FROM households WHERE community_id = $1 AND id = $2",
        )
        .bind(member.community_id)
        .bind(hh_id)
        .fetch_optional(executor)
        .await?;
        return Ok(area);
    }
    Ok(None)
}

#[derive(Clone, Copy)]
enum SyncProjection {
    OperationTarget,
    Stay,
    InboxItem,
}

fn scoped_projection_query<'a>(
    projection: SyncProjection,
    member: &'a ActiveMember,
    mode: &'a str,
    effective_area_id: Option<Uuid>,
) -> QueryBuilder<'a, Postgres> {
    let sql = match projection {
        SyncProjection::OperationTarget => {
            r#"
            SELECT ot.resident_id AS entity_id, ot.operation_id AS operation_id,
                   jsonb_build_object(
                'community_id', ot.community_id,
                'operation_id', ot.operation_id,
                'resident_id', ot.resident_id,
                'household_id_snapshot', ot.household_id_snapshot,
                'area_id_snapshot', ot.area_id_snapshot,
                'in_initial_snapshot', ot.in_initial_snapshot,
                'excluded_at', ot.excluded_at
            ) AS entity
            FROM operation_targets ot
            JOIN operations o ON o.community_id = ot.community_id AND o.id = ot.operation_id
            CROSS JOIN member_scope m
            WHERE ot.community_id = m.community_id
              AND o.mode = m.mode
              AND (
                  m.is_desa::BOOL
                  OR (m.rt_area_id::UUID IS NOT NULL AND ot.area_id_snapshot = m.rt_area_id)
                  OR (
                      m.is_volunteer::BOOL
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = ot.community_id
                                AND g.membership_id = m.membership_id
                                AND g.mode = o.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN ('verify_whereabouts', 'manage_operation')
                                AND (m.member_area_id::UUID IS NULL OR g.area_id IS NULL OR ot.area_id_snapshot = m.member_area_id)
                                AND (g.area_id IS NULL OR g.area_id = ot.area_id_snapshot)
                                AND (g.operation_id IS NULL OR g.operation_id = ot.operation_id)
                                AND (
                                    g.site_id IS NULL
                                    OR EXISTS (
                                        SELECT 1 FROM shelter_stays ss
                                        WHERE ss.community_id = ot.community_id
                                          AND ss.operation_id = ot.operation_id
                                          AND ss.resident_id = ot.resident_id
                                          AND ss.site_id = g.site_id
                                    )
                                )
                          )
                          OR EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = ot.community_id
                                AND t.operation_id = ot.operation_id
                                AND t.assignee_membership_id = m.membership_id
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = ot.resident_id OR t.household_id = ot.household_id_snapshot)
                          )
                      )
                  )
                  OR (
                      NOT m.is_desa::BOOL AND m.rt_area_id::UUID IS NULL AND NOT m.is_volunteer::BOOL
                      AND (
                          ot.household_id_snapshot = m.household_id
                          OR EXISTS (
                              SELECT 1 FROM account_subjects asub
                              WHERE asub.community_id = ot.community_id
                                AND asub.membership_id = m.membership_id
                                AND asub.revoked_at IS NULL
                                AND (asub.household_id = ot.household_id_snapshot OR asub.resident_id = ot.resident_id)
                          )
                      )
                  )
              )
        "#
        }
        SyncProjection::Stay => {
            r#"
            SELECT ss.id AS entity_id, ss.operation_id AS operation_id, ss.opened_at AS sort_time,
                   jsonb_build_object(
                'id', ss.id,
                'operation_id', ss.operation_id,
                'resident_id', ss.resident_id,
                'site_id', ss.site_id,
                'arrival_observation_id', ss.arrival_observation_id,
                'checkout_observation_id', ss.checkout_observation_id,
                'opened_at', ss.opened_at,
                'checked_out_at', ss.checked_out_at,
                'conflict', COALESCE(pos.conflict, FALSE)
            ) AS entity
            FROM shelter_stays ss
            JOIN operations o ON o.community_id = ss.community_id AND o.id = ss.operation_id
            JOIN residents r ON r.community_id = ss.community_id AND r.id = ss.resident_id
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            LEFT JOIN person_operation_state pos
              ON pos.operation_id = ss.operation_id AND pos.resident_id = ss.resident_id
            CROSS JOIN member_scope m
            WHERE ss.community_id = m.community_id
              AND o.mode = m.mode
              AND (
                  m.is_desa::BOOL
                  OR (m.rt_area_id::UUID IS NOT NULL AND h.area_id = m.rt_area_id)
                  OR (
                      m.is_volunteer::BOOL
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = ss.community_id
                                AND g.membership_id = m.membership_id
                                AND g.mode = o.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN ('verify_whereabouts', 'manage_operation')
                                AND (g.operation_id IS NULL OR g.operation_id = ss.operation_id)
                                AND (g.site_id IS NULL OR g.site_id = ss.site_id)
                                AND (g.area_id IS NULL OR g.area_id = h.area_id)
                          )
                          OR EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = ss.community_id
                                AND t.operation_id = ss.operation_id
                                AND t.assignee_membership_id = m.membership_id
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = ss.resident_id OR t.household_id = r.household_id)
                          )
                      )
                  )
                  OR (
                      NOT m.is_desa::BOOL AND m.rt_area_id::UUID IS NULL AND NOT m.is_volunteer::BOOL
                      AND (
                          r.household_id = m.household_id
                          OR EXISTS (
                              SELECT 1 FROM account_subjects asub
                              WHERE asub.community_id = ss.community_id
                                AND asub.membership_id = m.membership_id
                                AND asub.revoked_at IS NULL
                                AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                          )
                      )
                  )
              )
        "#
        }
        SyncProjection::InboxItem => {
            r#"
            SELECT ii.id AS entity_id, NULL::UUID AS operation_id, ii.created_at AS sort_time,
                   jsonb_build_object(
                'id', ii.id,
                'mode', ii.mode,
                'kind', ii.kind,
                'audience_role', ii.audience_role,
                'audience_area_id', ii.audience_area_id,
                'ref_entity_kind', ii.ref_entity_kind,
                'ref_entity_id', ii.ref_entity_id,
                'change_seq', ii.change_seq,
                'created_at', ii.created_at,
                'read_at', rs.read_at
            ) AS entity
            FROM inbox_items ii
            CROSS JOIN member_scope m
            LEFT JOIN read_state rs
              ON rs.inbox_item_id = ii.id
             AND m.device_id::UUID IS NOT NULL
             AND rs.device_id = m.device_id
            WHERE ii.community_id = m.community_id
              AND ii.mode = m.mode
              AND (ii.audience_role IS NULL OR ii.audience_role = m.role)
              AND (
                  ii.audience_membership_id = m.membership_id
                  OR (
                      ii.audience_membership_id IS NULL
                      AND (
                          m.is_desa
                          OR ii.audience_area_id IS NULL
                          OR (m.effective_area_id::UUID IS NOT NULL AND ii.audience_area_id = m.effective_area_id)
                      )
                  )
              )
        "#
        }
    };

    let mut query = QueryBuilder::new("WITH member_scope AS (SELECT ");
    query
        .push_bind(member.community_id)
        .push("::uuid AS community_id, ")
        .push_bind(mode)
        .push("::text AS mode, ")
        .push_bind(member.is_desa_coordinator())
        .push("::bool AS is_desa, ")
        .push_bind(member.area_id.filter(|_| member.is_rt_coordinator()))
        .push("::uuid AS rt_area_id, ")
        .push_bind(member.role == "volunteer")
        .push("::bool AS is_volunteer, ")
        .push_bind(member.area_id)
        .push("::uuid AS member_area_id, ")
        .push_bind(member.membership_id)
        .push("::uuid AS membership_id, ")
        .push_bind(member.household_id)
        .push("::uuid AS household_id, ")
        .push_bind(&member.role)
        .push("::text AS role, ")
        .push_bind(effective_area_id)
        .push("::uuid AS effective_area_id, ")
        .push_bind(member.device_id)
        .push("::uuid AS device_id), projection AS (")
        .push(sql)
        .push(") ");
    query
}

async fn load_bootstrap_projection(
    conn: &mut PgConnection,
    projection: SyncProjection,
    member: &ActiveMember,
    mode: &str,
    effective_area_id: Option<Uuid>,
) -> Result<Vec<serde_json::Value>, AppError> {
    let mut query = scoped_projection_query(projection, member, mode, effective_area_id);
    query
        .push("SELECT entity FROM projection ORDER BY ")
        .push(match projection {
            SyncProjection::OperationTarget => "operation_id ASC, entity_id ASC",
            SyncProjection::Stay | SyncProjection::InboxItem => "sort_time DESC, entity_id DESC",
        });
    Ok(query.build_query_scalar().fetch_all(conn).await?)
}

#[derive(sqlx::FromRow)]
struct ScopedProjectionChange {
    #[sqlx(flatten)]
    change: ChangeRow,
    entity: serde_json::Value,
}

async fn load_projection_changes(
    conn: &mut PgConnection,
    member: &ActiveMember,
    mode: &str,
    since: i64,
    limit: i64,
) -> Result<Vec<ScopedProjectionChange>, AppError> {
    let effective_area_id = resolve_effective_area_id(&mut *conn, member).await?;
    let mut changes = Vec::new();
    for (projection, kind) in [
        (SyncProjection::OperationTarget, "operation_target"),
        (SyncProjection::Stay, "stay"),
        (SyncProjection::InboxItem, "inbox_item"),
    ] {
        let mut query = scoped_projection_query(projection, member, mode, effective_area_id);
        query
            .push(
                r#"
                SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                       c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at,
                       p.entity
                FROM changes c
                JOIN projection p
                  ON p.entity_id = c.entity_id
                 AND (p.operation_id IS NULL OR p.operation_id = c.scope_operation_id)
                CROSS JOIN member_scope m
                WHERE c.community_id = m.community_id AND c.mode = m.mode
                  AND (c.scope_device_id IS NULL OR c.scope_device_id = m.device_id)
                  AND c.entity_kind =
                "#,
            )
            .push_bind(kind)
            .push(" AND c.seq > ")
            .push_bind(since)
            .push(" ORDER BY c.seq ASC LIMIT ")
            .push_bind(limit);
        changes.extend(query.build_query_as().fetch_all(&mut *conn).await?);
    }
    Ok(changes)
}

async fn hydrate_projection(
    conn: &mut PgConnection,
    member: &ActiveMember,
    mode: &str,
    entity_kind: &str,
    entity_id: Uuid,
    scope_operation_id: Option<Uuid>,
    include_override_reason: bool,
) -> Result<Option<serde_json::Value>, AppError> {
    let community_id = member.community_id;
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
            .await?
        }
        "resident" => {
            let is_volunteer = member.role == "volunteer";
            sqlx::query_scalar(
                r#"
                SELECT jsonb_build_object(
                    'id', r.id,
                    'community_id', r.community_id,
                    'household_id', r.household_id,
                    'area_id', h.area_id,
                    'display_name', r.display_name,
                    'age_band', CASE WHEN (
                        NOT $3::BOOL
                        OR EXISTS (
                            SELECT 1 FROM tasks t_fp
                            WHERE t_fp.community_id = r.community_id
                              AND t_fp.mode = $5
                              AND t_fp.assignee_membership_id = $4
                              AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                              AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                        )
                        OR EXISTS (
                            SELECT 1 FROM staff_grants g_fp
                            WHERE g_fp.community_id = r.community_id
                              AND g_fp.membership_id = $4
                              AND g_fp.mode = $5
                              AND g_fp.revoked_at IS NULL
                              AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                              AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                              AND g_fp.capability = 'review_priority'
                              AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                              AND g_fp.site_id IS NULL
                              AND (
                                  g_fp.operation_id IS NULL
                                  OR EXISTS (
                                      SELECT 1 FROM operation_targets ot_fp
                                      JOIN operations o_fp
                                        ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                                      WHERE ot_fp.community_id = r.community_id
                                        AND o_fp.mode = $5
                                        AND ot_fp.operation_id = g_fp.operation_id
                                        AND ot_fp.resident_id = r.id
                                        AND ot_fp.excluded_at IS NULL
                                  )
                              )
                        )
                    ) THEN r.age_band ELSE NULL END,
                    'active', r.active,
                    'assessed_at', CASE WHEN (
                        NOT $3::BOOL
                        OR EXISTS (
                            SELECT 1 FROM tasks t_fp
                            WHERE t_fp.community_id = r.community_id
                              AND t_fp.mode = $5
                              AND t_fp.assignee_membership_id = $4
                              AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                              AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                        )
                        OR EXISTS (
                            SELECT 1 FROM staff_grants g_fp
                            WHERE g_fp.community_id = r.community_id
                              AND g_fp.membership_id = $4
                              AND g_fp.mode = $5
                              AND g_fp.revoked_at IS NULL
                              AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                              AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                              AND g_fp.capability = 'review_priority'
                              AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                              AND g_fp.site_id IS NULL
                              AND (
                                  g_fp.operation_id IS NULL
                                  OR EXISTS (
                                      SELECT 1 FROM operation_targets ot_fp
                                      JOIN operations o_fp
                                        ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                                      WHERE ot_fp.community_id = r.community_id
                                        AND o_fp.mode = $5
                                        AND ot_fp.operation_id = g_fp.operation_id
                                        AND ot_fp.resident_id = r.id
                                        AND ot_fp.excluded_at IS NULL
                                  )
                              )
                        )
                    ) THEN r.assessed_at ELSE NULL END,
                    'version', r.version,
                    'priority_band', CASE WHEN (
                        NOT $3::BOOL
                        OR EXISTS (
                            SELECT 1 FROM tasks t_fp
                            WHERE t_fp.community_id = r.community_id
                              AND t_fp.mode = $5
                              AND t_fp.assignee_membership_id = $4
                              AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                              AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                        )
                        OR EXISTS (
                            SELECT 1 FROM staff_grants g_fp
                            WHERE g_fp.community_id = r.community_id
                              AND g_fp.membership_id = $4
                              AND g_fp.mode = $5
                              AND g_fp.revoked_at IS NULL
                              AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                              AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                              AND g_fp.capability = 'review_priority'
                              AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                              AND g_fp.site_id IS NULL
                              AND (
                                  g_fp.operation_id IS NULL
                                  OR EXISTS (
                                      SELECT 1 FROM operation_targets ot_fp
                                      JOIN operations o_fp
                                        ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                                      WHERE ot_fp.community_id = r.community_id
                                        AND o_fp.mode = $5
                                        AND ot_fp.operation_id = g_fp.operation_id
                                        AND ot_fp.resident_id = r.id
                                        AND ot_fp.excluded_at IS NULL
                                  )
                              )
                        )
                    ) THEN COALESCE(pa.band, 'UNASSESSED') ELSE NULL END,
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
            .bind(is_volunteer)
            .bind(member.membership_id)
            .bind(mode)
            .fetch_optional(&mut *conn)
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
                    'override_reason', CASE WHEN $3::BOOL THEN pa.override_reason ELSE NULL END,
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
            .bind(include_override_reason)
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
            .await?
        }
        "person_operation_state" => {
            // `person_operation_state` is keyed per (operation, resident). The change row
            // carries the operation it belongs to; never fall back to another operation's
            // newer state for the same resident.
            match scope_operation_id {
                Some(op_id) => {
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
                        WHERE community_id = $1 AND resident_id = $2 AND operation_id = $3
                        "#,
                    )
                    .bind(community_id)
                    .bind(entity_id)
                    .bind(op_id)
                    .fetch_optional(&mut *conn)
                    .await?
                }
                None => None,
            }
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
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
            .fetch_optional(&mut *conn)
            .await?
        }
        "handover" => {
            super::governance::handover_sync_projection(&mut *conn, member, mode, entity_id).await?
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

    let mut tx = state.db.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        .execute(&mut *tx)
        .await?;

    let current_epoch: i64 =
        sqlx::query_scalar("SELECT epoch FROM community_seq WHERE community_id = $1 AND mode = $2")
            .bind(member.community_id)
            .bind(&mode)
            .fetch_optional(&mut *tx)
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

    let mut rt_handover_projections = HashMap::new();
    let mut rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1 AND mode = $2 AND seq > $3
              AND entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
            ORDER BY seq ASC
            LIMIT $4
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(limit + 1)
        .fetch_all(&mut *tx)
        .await?
    } else if member.is_rt_coordinator() {
        let candidates = sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1
              AND entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
              AND mode = $2
              AND seq > $3
              AND (scope_area_id IS NULL OR scope_area_id = $4 OR entity_kind = 'handover')
            ORDER BY seq ASC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(member.area_id)
        .fetch_all(&mut *tx)
        .await?;
        let mut filtered = Vec::with_capacity((limit + 1) as usize);
        for row in candidates {
            let allowed = if row.entity_kind == "handover" {
                if let std::collections::hash_map::Entry::Vacant(entry) =
                    rt_handover_projections.entry(row.entity_id)
                {
                    let Some(projection) = super::governance::handover_sync_projection(
                        &mut tx,
                        &member,
                        &mode,
                        row.entity_id,
                    )
                    .await?
                    else {
                        continue;
                    };
                    entry.insert(projection);
                }
                true
            } else if row.scope_area_id.is_some() || row.entity_kind == "cycle" {
                true
            } else {
                match row.entity_kind.as_str() {
                    "operation" => {
                        can_read_operation(&mut *tx, &member, &mode, row.entity_id).await?
                    }
                    "site" => can_read_site(&mut *tx, &member, &mode, row.entity_id, false).await?,
                    "visitor" => can_read_visitor(&mut *tx, &member, &mode, row.entity_id).await?,
                    _ => {
                        if let Some(op_id) = row.scope_operation_id {
                            can_read_operation(&mut *tx, &member, &mode, op_id).await?
                        } else if let Some(site_id) = row.scope_site_id {
                            can_read_site(&mut *tx, &member, &mode, site_id, false).await?
                        } else {
                            false
                        }
                    }
                }
            };
            if allowed {
                filtered.push(row);
                if filtered.len() > limit as usize {
                    break;
                }
            }
        }
        filtered
    } else if member.role == "volunteer" {
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                   c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at
            FROM changes c
            WHERE c.community_id = $1
              AND c.entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
              AND c.mode = $2
              AND c.seq > $3
              AND (
                  c.entity_kind = 'cycle'
                  OR (
                      c.entity_kind = 'task'
                      AND EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = c.community_id
                            AND t.id = c.entity_id
                            AND t.assignee_membership_id = $4
                      )
                  )
                  OR (
                      c.entity_kind = 'recovery_case'
                      AND EXISTS (
                          SELECT 1 FROM recovery_cases rc
                          WHERE rc.community_id = c.community_id
                            AND rc.mode = c.mode
                            AND rc.id = c.entity_id
                            AND rc.assignee_membership_id = $4
                      )
                  )
                  OR (
                      c.entity_kind = 'handover'
                      AND EXISTS (
                          SELECT 1 FROM handovers h
                          WHERE h.community_id = c.community_id
                            AND h.id = c.entity_id
                            AND (h.outgoing_actor_id = $6 OR h.incoming_actor_id = $6)
                      )
                  )
                  OR (
                      c.entity_kind = 'priority_assessment'
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = c.community_id
                                AND g.membership_id = $4
                                AND g.mode = c.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability = 'review_priority'
                                AND (g.area_id IS NULL OR (c.scope_area_id IS NOT NULL AND g.area_id = c.scope_area_id))
                                AND g.site_id IS NULL
                                AND (g.operation_id IS NULL OR (c.scope_operation_id IS NOT NULL AND g.operation_id = c.scope_operation_id))
                                AND (c.scope_area_id IS NOT NULL OR c.scope_operation_id IS NOT NULL)
                          )
                          OR EXISTS (
                              SELECT 1 FROM priority_assessments pa
                              JOIN residents r ON r.community_id = pa.community_id AND r.id = pa.resident_id
                              JOIN tasks t ON t.community_id = pa.community_id
                              WHERE pa.community_id = c.community_id
                                AND pa.id = c.entity_id
                                AND t.mode = c.mode
                                AND t.assignee_membership_id = $4
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = r.id OR t.household_id = r.household_id)
                          )
                      )
                  )
                  OR (
                      c.entity_kind NOT IN ('task', 'priority_assessment', 'handover')
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = c.community_id
                                AND g.membership_id = $4
                                AND g.mode = c.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND (
                                    (c.entity_kind IN ('resident', 'household') AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation'))
                                    OR (c.entity_kind NOT IN ('resident', 'household') AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation', 'manage_sites', 'manage_recovery', 'review_conflict'))
                                )
                                AND (g.area_id IS NULL OR (c.scope_area_id IS NOT NULL AND g.area_id = c.scope_area_id))
                                AND (g.operation_id IS NULL OR (c.scope_operation_id IS NOT NULL AND g.operation_id = c.scope_operation_id))
                                AND (g.site_id IS NULL OR (c.scope_site_id IS NOT NULL AND g.site_id = c.scope_site_id))
                                AND (c.scope_area_id IS NOT NULL OR c.scope_operation_id IS NOT NULL OR c.scope_site_id IS NOT NULL)
                          )
                          OR (
                              c.entity_kind = 'help_request'
                              AND EXISTS (
                                  SELECT 1 FROM tasks t
                                  WHERE t.community_id = c.community_id
                                    AND t.request_id = c.entity_id
                                    AND t.assignee_membership_id = $4
                                    AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                              )
                          )
                      )
                  )
              )
            ORDER BY c.seq ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(since)
        .bind(member.membership_id)
        .bind(limit + 1)
        .bind(member.account_id)
        .fetch_all(&mut *tx)
        .await?
    } else {
        // Resident: only cycles + own/granted household & resident projections
        sqlx::query_as::<_, ChangeRow>(
            r#"
            SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                   c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at
            FROM changes c
            WHERE c.community_id = $1
              AND c.entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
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
        .fetch_all(&mut *tx)
        .await?
    };

    let mut projection_entities = HashMap::new();
    for row in load_projection_changes(&mut tx, &member, &mode, since, limit + 1).await? {
        projection_entities.insert(row.change.seq, row.entity);
        rows.push(row.change);
    }
    rows.sort_unstable_by_key(|row| row.seq);

    let has_more = rows.len() > limit as usize;
    if has_more {
        rows.truncate(limit as usize);
    }

    let last_seq = rows.last().map(|r| r.seq).unwrap_or(since);
    let mut items = Vec::with_capacity(rows.len());
    for row in rows {
        let entity = if row.op == "delete" {
            None
        } else if let Some(entity) = projection_entities.remove(&row.seq) {
            Some(entity)
        } else if row.entity_kind == "handover" && member.is_rt_coordinator() {
            rt_handover_projections.get(&row.entity_id).cloned()
        } else {
            hydrate_projection(
                &mut tx,
                &member,
                &mode,
                &row.entity_kind,
                row.entity_id,
                row.scope_operation_id,
                member.is_desa_coordinator() || member.is_rt_coordinator(),
            )
            .await?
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

    tx.commit().await?;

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
    pub capabilities: Vec<String>,
}

#[derive(Debug, Serialize)]
pub struct BootstrapCountsDto {
    pub open_help_requests: i64,
    pub unread_inbox_items: i64,
    pub open_reviews: i64,
}

#[derive(Debug, Serialize)]
pub struct BootstrapSnapshotDto {
    pub areas: Vec<serde_json::Value>,
    pub households: Vec<serde_json::Value>,
    pub cycles: Vec<serde_json::Value>,
    pub acknowledgements: Vec<serde_json::Value>,
    pub operations: Vec<serde_json::Value>,
    pub operation_targets: Vec<serde_json::Value>,
    pub sites: Vec<serde_json::Value>,
    pub residents: Vec<serde_json::Value>,
    pub priority_assessments: Vec<serde_json::Value>,
    pub person_operation_state: Vec<serde_json::Value>,
    pub visitors: Vec<serde_json::Value>,
    pub help_requests: Vec<serde_json::Value>,
    pub tasks: Vec<serde_json::Value>,
    pub stays: Vec<serde_json::Value>,
    pub recovery_cases: Vec<serde_json::Value>,
    pub contingency_journals: Vec<serde_json::Value>,
    pub review_cases: Vec<serde_json::Value>,
    pub inbox_items: Vec<serde_json::Value>,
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
    pub snapshot: BootstrapSnapshotDto,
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

    let is_coord = member.role == "coordinator";
    let is_desa_coord = member.is_desa_coordinator();
    let is_rt_coord = member.is_rt_coordinator();
    let is_volunteer = member.role == "volunteer";
    let rt_area_id = if is_rt_coord { member.area_id } else { None };
    let effective_area_id = if is_desa_coord {
        None
    } else {
        resolve_effective_area_id(&mut *tx, &member).await?
    };

    let open_op_candidates: Vec<Uuid> = sqlx::query_scalar(
        r#"
        SELECT id
        FROM operations
        WHERE community_id = $1 AND mode = $2 AND status = 'OPEN'
        ORDER BY opened_at DESC NULLS LAST, created_at DESC, id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_all(&mut *tx)
    .await?;

    let active_operation_id: Option<Uuid> = if is_coord || is_volunteer {
        let mut allowed_open = None;
        for cid in open_op_candidates {
            if can_read_operation(&mut *tx, &member, &mode, cid).await? {
                allowed_open = Some(cid);
                break;
            }
        }
        allowed_open
    } else {
        sqlx::query_scalar(
            r#"
            SELECT o.id
            FROM operations o
            WHERE o.community_id = $1
              AND o.mode = $2
              AND o.status = 'OPEN'
              AND (
                  EXISTS (
                      SELECT 1 FROM operation_targets ot
                      WHERE ot.community_id = o.community_id
                        AND ot.operation_id = o.id
                        AND ot.excluded_at IS NULL
                        AND (
                            ot.household_id_snapshot = $4
                            OR EXISTS (
                                SELECT 1 FROM account_subjects asub
                                WHERE asub.community_id = o.community_id
                                  AND asub.membership_id = $3
                                  AND asub.revoked_at IS NULL
                                  AND (asub.household_id = ot.household_id_snapshot OR asub.resident_id = ot.resident_id)
                            )
                        )
                  )
                  OR EXISTS (
                      SELECT 1 FROM shelter_stays ss
                      JOIN residents r ON r.community_id = ss.community_id AND r.id = ss.resident_id
                      WHERE ss.community_id = o.community_id
                        AND ss.operation_id = o.id
                        AND (
                            r.household_id = $4
                            OR EXISTS (
                                SELECT 1 FROM account_subjects asub
                                WHERE asub.community_id = o.community_id
                                  AND asub.membership_id = $3
                                  AND asub.revoked_at IS NULL
                                  AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                            )
                        )
                  )
              )
            ORDER BY o.opened_at DESC NULLS LAST, o.created_at DESC, o.id ASC
            LIMIT 1
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.membership_id)
        .bind(member.household_id)
        .fetch_optional(&mut *tx)
        .await?
    };

    let open_help_requests: i64 = if member.is_desa_coordinator() {
        sqlx::query_scalar(
            "SELECT COUNT(*)::bigint FROM help_requests WHERE community_id = $1 AND mode = $2 AND status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS')",
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_one(&mut *tx)
        .await?
    } else if member.is_rt_coordinator() {
        sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::bigint
            FROM help_requests hr
            LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
            LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
            LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
            WHERE hr.community_id = $1
              AND hr.mode = $2
              AND hr.status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS')
              AND COALESCE(h.area_id, h_res.area_id) = $3
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.area_id)
        .fetch_one(&mut *tx)
        .await?
    } else if member.role == "volunteer" {
        sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::bigint
            FROM help_requests hr
            LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
            LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
            LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
            WHERE hr.community_id = $1
              AND hr.mode = $2
              AND hr.status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS')
              AND (
                  EXISTS (
                      SELECT 1 FROM tasks t
                      WHERE t.community_id = hr.community_id
                        AND t.request_id = hr.id
                        AND t.assignee_membership_id = $3
                        AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                  )
                  OR EXISTS (
                      SELECT 1 FROM staff_grants g
                      WHERE g.community_id = hr.community_id
                        AND g.membership_id = $3
                        AND g.mode = hr.mode
                        AND g.revoked_at IS NULL
                        AND (g.expires_at IS NULL OR g.expires_at > NOW())
                        AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                        AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation')
                        AND (g.area_id IS NULL OR g.area_id = COALESCE(h.area_id, h_res.area_id))
                        AND g.site_id IS NULL
                        AND (g.operation_id IS NULL OR g.operation_id = hr.operation_id)
                  )
              )
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.membership_id)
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
              AND hr.status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS')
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

    let open_reviews: i64 = if member.is_desa_coordinator() {
        sqlx::query_scalar(
            "SELECT COUNT(*)::bigint FROM review_cases WHERE community_id = $1 AND mode = $2 AND status IN ('OPEN', 'ASSIGNED')",
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_one(&mut *tx)
        .await?
    } else if member.is_rt_coordinator() {
        sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::bigint
            FROM review_cases rc
            WHERE rc.community_id = $1
              AND rc.mode = $2
              AND rc.status IN ('OPEN', 'ASSIGNED')
              AND (
                  rc.assigned_reviewer_id = $3
                  OR (
                      rc.subject_kind = 'resident'
                      AND EXISTS (
                          SELECT 1 FROM residents r
                          JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                          WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $4
                      )
                  )
                  OR (
                      rc.subject_kind = 'household'
                      AND EXISTS (
                          SELECT 1 FROM households h
                          WHERE h.community_id = rc.community_id AND h.id = rc.subject_id AND h.area_id = $4
                      )
                  )
                  OR (
                      rc.subject_kind = 'help_request'
                      AND EXISTS (
                          SELECT 1 FROM help_requests hr
                          LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
                          LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                          LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                          WHERE hr.community_id = rc.community_id AND hr.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $4
                      )
                  )
                  OR (
                      rc.subject_kind = 'task'
                      AND EXISTS (
                          SELECT 1 FROM tasks t
                          LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                          LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                          LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                          WHERE t.community_id = rc.community_id AND t.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $4
                      )
                  )
                  OR (
                      rc.subject_kind = 'person_operation_state'
                      AND EXISTS (
                          SELECT 1 FROM residents r
                          JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                          WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $4
                      )
                  )
              )
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.account_id)
        .bind(member.area_id)
        .fetch_one(&mut *tx)
        .await?
    } else {
        0
    };

    let cycles: Vec<serde_json::Value> = sqlx::query_scalar(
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
        WHERE community_id = $1 AND mode = $2
        ORDER BY opened_at DESC, id DESC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .fetch_all(&mut *tx)
    .await?;

    let operations: Vec<serde_json::Value> = if is_coord || is_volunteer {
        let candidate_ops: Vec<(Uuid, serde_json::Value)> = sqlx::query_as(
            r#"
            SELECT o.id, jsonb_build_object(
                'id', o.id,
                'community_id', o.community_id,
                'mode', o.mode,
                'volcano_id', o.volcano_id,
                'authority_ref', o.authority_ref,
                'status', o.status,
                'version', o.version,
                'opened_at', o.opened_at,
                'closed_at', o.closed_at
            )
            FROM operations o
            WHERE o.community_id = $1
              AND o.mode = $2
            ORDER BY o.opened_at DESC, o.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_all(&mut *tx)
        .await?;
        let mut allowed_ops = Vec::with_capacity(candidate_ops.len());
        for (op_id, val) in candidate_ops {
            if can_read_operation(&mut *tx, &member, &mode, op_id).await? {
                allowed_ops.push(val);
            }
        }
        allowed_ops
    } else {
        sqlx::query_scalar(
            r#"
            SELECT jsonb_build_object(
                'id', o.id,
                'community_id', o.community_id,
                'mode', o.mode,
                'volcano_id', o.volcano_id,
                'authority_ref', o.authority_ref,
                'status', o.status,
                'version', o.version,
                'opened_at', o.opened_at,
                'closed_at', o.closed_at
            )
            FROM operations o
            WHERE o.community_id = $1
              AND o.mode = $2
              AND (
                  EXISTS (
                      SELECT 1 FROM operation_targets ot
                      WHERE ot.community_id = o.community_id
                        AND ot.operation_id = o.id
                        AND ot.excluded_at IS NULL
                        AND (
                            ot.household_id_snapshot = $4
                            OR EXISTS (
                                SELECT 1 FROM account_subjects asub
                                WHERE asub.community_id = o.community_id
                                  AND asub.membership_id = $3
                                  AND asub.revoked_at IS NULL
                                  AND (asub.household_id = ot.household_id_snapshot OR asub.resident_id = ot.resident_id)
                            )
                        )
                  )
                  OR EXISTS (
                      SELECT 1 FROM shelter_stays ss
                      JOIN residents r ON r.community_id = ss.community_id AND r.id = ss.resident_id
                      WHERE ss.community_id = o.community_id
                        AND ss.operation_id = o.id
                        AND (
                            r.household_id = $4
                            OR EXISTS (
                                SELECT 1 FROM account_subjects asub
                                WHERE asub.community_id = o.community_id
                                  AND asub.membership_id = $3
                                  AND asub.revoked_at IS NULL
                                  AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                            )
                        )
                  )
              )
            ORDER BY o.opened_at DESC, o.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(member.membership_id)
        .bind(member.household_id)
        .fetch_all(&mut *tx)
        .await?
    };

    let sites: Vec<serde_json::Value> = if is_coord || is_volunteer {
        let candidate_sites: Vec<(Uuid, serde_json::Value)> = sqlx::query_as(
            r#"
            SELECT s.id, jsonb_build_object(
                'id', s.id,
                'community_id', s.community_id,
                'kind', s.kind,
                'label', s.label,
                'state', s.state,
                'capacity', s.capacity,
                'public_visible', s.public_visible,
                'version', s.version,
                'reviewed_at', s.reviewed_at
            )
            FROM sites s
            WHERE s.community_id = $1
            ORDER BY s.label ASC, s.id ASC
            "#,
        )
        .bind(member.community_id)
        .fetch_all(&mut *tx)
        .await?;
        let mut allowed_sites = Vec::with_capacity(candidate_sites.len());
        for (site_id, val) in candidate_sites {
            if can_read_site(&mut *tx, &member, &mode, site_id, false).await? {
                allowed_sites.push(val);
            }
        }
        allowed_sites
    } else {
        sqlx::query_scalar(
            r#"
            SELECT jsonb_build_object(
                'id', s.id,
                'community_id', s.community_id,
                'kind', s.kind,
                'label', s.label,
                'state', s.state,
                'capacity', s.capacity,
                'public_visible', s.public_visible,
                'version', s.version,
                'reviewed_at', s.reviewed_at
            )
            FROM sites s
            WHERE s.community_id = $1
              AND s.public_visible = TRUE
            ORDER BY s.label ASC, s.id ASC
            "#,
        )
        .bind(member.community_id)
        .fetch_all(&mut *tx)
        .await?
    };

    let residents: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', r.id,
            'community_id', r.community_id,
            'household_id', r.household_id,
            'area_id', h.area_id,
            'display_name', r.display_name,
            'age_band', CASE WHEN (
                NOT $4::BOOL
                OR EXISTS (
                    SELECT 1 FROM tasks t_fp
                    WHERE t_fp.community_id = r.community_id
                      AND t_fp.mode = $7
                      AND t_fp.assignee_membership_id = $6
                      AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                      AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                )
                OR EXISTS (
                    SELECT 1 FROM staff_grants g_fp
                    WHERE g_fp.community_id = r.community_id
                      AND g_fp.membership_id = $6
                      AND g_fp.mode = $7
                      AND g_fp.revoked_at IS NULL
                      AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                      AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                      AND g_fp.capability = 'review_priority'
                      AND ($5::UUID IS NULL OR g_fp.area_id IS NULL OR h.area_id = $5)
                      AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                      AND g_fp.site_id IS NULL
                      AND (
                          g_fp.operation_id IS NULL
                          OR EXISTS (
                              SELECT 1 FROM operation_targets ot_fp
                              JOIN operations o_fp
                                ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                              WHERE ot_fp.community_id = r.community_id
                                AND o_fp.mode = $7
                                AND ot_fp.operation_id = g_fp.operation_id
                                AND ot_fp.resident_id = r.id
                                AND ot_fp.excluded_at IS NULL
                          )
                      )
                )
            ) THEN r.age_band ELSE NULL END,
            'active', r.active,
            'assessed_at', CASE WHEN (
                NOT $4::BOOL
                OR EXISTS (
                    SELECT 1 FROM tasks t_fp
                    WHERE t_fp.community_id = r.community_id
                      AND t_fp.mode = $7
                      AND t_fp.assignee_membership_id = $6
                      AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                      AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                )
                OR EXISTS (
                    SELECT 1 FROM staff_grants g_fp
                    WHERE g_fp.community_id = r.community_id
                      AND g_fp.membership_id = $6
                      AND g_fp.mode = $7
                      AND g_fp.revoked_at IS NULL
                      AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                      AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                      AND g_fp.capability = 'review_priority'
                      AND ($5::UUID IS NULL OR g_fp.area_id IS NULL OR h.area_id = $5)
                      AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                      AND g_fp.site_id IS NULL
                      AND (
                          g_fp.operation_id IS NULL
                          OR EXISTS (
                              SELECT 1 FROM operation_targets ot_fp
                              JOIN operations o_fp
                                ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                              WHERE ot_fp.community_id = r.community_id
                                AND o_fp.mode = $7
                                AND ot_fp.operation_id = g_fp.operation_id
                                AND ot_fp.resident_id = r.id
                                AND ot_fp.excluded_at IS NULL
                          )
                      )
                )
            ) THEN r.assessed_at ELSE NULL END,
            'version', r.version,
            'priority_band', CASE WHEN (
                NOT $4::BOOL
                OR EXISTS (
                    SELECT 1 FROM tasks t_fp
                    WHERE t_fp.community_id = r.community_id
                      AND t_fp.mode = $7
                      AND t_fp.assignee_membership_id = $6
                      AND t_fp.status NOT IN ('CANCELLED', 'REVIEWED')
                      AND (t_fp.resident_id = r.id OR t_fp.household_id = r.household_id)
                )
                OR EXISTS (
                    SELECT 1 FROM staff_grants g_fp
                    WHERE g_fp.community_id = r.community_id
                      AND g_fp.membership_id = $6
                      AND g_fp.mode = $7
                      AND g_fp.revoked_at IS NULL
                      AND (g_fp.expires_at IS NULL OR g_fp.expires_at > NOW())
                      AND (g_fp.area_id IS NOT NULL OR g_fp.site_id IS NOT NULL OR g_fp.operation_id IS NOT NULL)
                      AND g_fp.capability = 'review_priority'
                      AND ($5::UUID IS NULL OR g_fp.area_id IS NULL OR h.area_id = $5)
                      AND (g_fp.area_id IS NULL OR g_fp.area_id = h.area_id)
                      AND g_fp.site_id IS NULL
                      AND (
                          g_fp.operation_id IS NULL
                          OR EXISTS (
                              SELECT 1 FROM operation_targets ot_fp
                              JOIN operations o_fp
                                ON o_fp.community_id = ot_fp.community_id AND o_fp.id = ot_fp.operation_id
                              WHERE ot_fp.community_id = r.community_id
                                AND o_fp.mode = $7
                                AND ot_fp.operation_id = g_fp.operation_id
                                AND ot_fp.resident_id = r.id
                                AND ot_fp.excluded_at IS NULL
                          )
                      )
                )
            ) THEN COALESCE(pa.band, 'UNASSESSED') ELSE NULL END,
            'updated_at', r.updated_at
        )
        FROM residents r
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        LEFT JOIN priority_assessments pa
          ON pa.community_id = r.community_id
         AND pa.resident_id = r.id
         AND pa.superseded_at IS NULL
        WHERE r.community_id = $1
          AND (
              $2::BOOL
              OR ($3::UUID IS NOT NULL AND h.area_id = $3)
              OR (
                  $4::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = r.community_id
                            AND g.membership_id = $6
                            AND g.mode = $7
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation')
                            AND ($5::UUID IS NULL OR g.area_id IS NULL OR h.area_id = $5)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                            AND (
                                g.operation_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    JOIN operations o ON o.community_id = ot.community_id AND o.id = ot.operation_id
                                    WHERE ot.community_id = r.community_id
                                      AND o.mode = $7
                                      AND ot.operation_id = g.operation_id
                                      AND ot.resident_id = r.id
                                      AND ot.excluded_at IS NULL
                                )
                            )
                            AND (
                                g.site_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM shelter_stays ss
                                    JOIN operations o ON o.community_id = ss.community_id AND o.id = ss.operation_id
                                    JOIN operation_targets ot
                                      ON ot.community_id = ss.community_id
                                     AND ot.operation_id = ss.operation_id
                                     AND ot.resident_id = ss.resident_id
                                    WHERE ss.community_id = r.community_id
                                      AND o.mode = $7
                                      AND ss.resident_id = r.id
                                      AND ss.site_id = g.site_id
                                      AND ss.checked_out_at IS NULL
                                      AND ot.excluded_at IS NULL
                                      AND (g.operation_id IS NULL OR ss.operation_id = g.operation_id)
                                )
                            )
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = r.community_id
                            AND t.mode = $7
                            AND t.assignee_membership_id = $6
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND (t.resident_id = r.id OR t.household_id = r.household_id)
                      )
                  )
              )
              OR (
                  NOT $2::BOOL AND $3::UUID IS NULL AND NOT $4::BOOL
                  AND (
                      r.household_id = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          WHERE asub.community_id = r.community_id
                            AND asub.membership_id = $6
                            AND asub.revoked_at IS NULL
                            AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                      )
                  )
              )
          )
        ORDER BY r.display_name ASC, r.id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(&mode)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let help_requests: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', hr.id,
            'community_id', hr.community_id,
            'mode', hr.mode,
            'subject_kind', hr.subject_kind,
            'household_id', hr.household_id,
            'resident_id', hr.resident_id,
            'cycle_id', hr.cycle_id,
            'operation_id', hr.operation_id,
            'category', hr.category,
            'status', hr.status,
            'version', hr.version,
            'close_reason', hr.close_reason,
            'updated_at', hr.updated_at
        )
        FROM help_requests hr
        LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
        LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE hr.community_id = $1
          AND hr.mode = $2
          AND (
              $3::BOOL
              OR ($4::UUID IS NOT NULL AND COALESCE(h.area_id, h_res.area_id) = $4)
              OR (
                  $5::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = hr.community_id
                            AND t.request_id = hr.id
                            AND t.assignee_membership_id = $7
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                      )
                      OR EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = hr.community_id
                            AND g.membership_id = $7
                            AND g.mode = hr.mode
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation')
                            AND ($6::UUID IS NULL OR g.area_id IS NULL OR COALESCE(h.area_id, h_res.area_id) = $6)
                            AND (g.area_id IS NULL OR g.area_id = COALESCE(h.area_id, h_res.area_id))
                            AND g.site_id IS NULL
                            AND (g.operation_id IS NULL OR g.operation_id = hr.operation_id)
                      )
                  )
              )
              OR (
                  NOT $3::BOOL AND $4::UUID IS NULL AND NOT $5::BOOL
                  AND (
                      COALESCE(hr.household_id, r.household_id) = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          WHERE asub.community_id = hr.community_id
                            AND asub.membership_id = $7
                            AND asub.revoked_at IS NULL
                            AND (
                                asub.household_id = COALESCE(hr.household_id, r.household_id)
                                OR asub.resident_id = hr.resident_id
                            )
                      )
                  )
              )
          )
        ORDER BY hr.updated_at DESC, hr.id DESC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let tasks: Vec<serde_json::Value> = if is_coord || is_volunteer {
        sqlx::query_scalar(
            r#"
            SELECT jsonb_build_object(
                'id', t.id,
                'community_id', t.community_id,
                'mode', t.mode,
                'kind', t.kind,
                'request_id', t.request_id,
                'subject_kind', t.subject_kind,
                'household_id', t.household_id,
                'resident_id', t.resident_id,
                'cycle_id', t.cycle_id,
                'operation_id', t.operation_id,
                'assignee_membership_id', t.assignee_membership_id,
                'status', t.status,
                'outcome', t.outcome,
                'version', t.version,
                'updated_at', t.updated_at
            )
            FROM tasks t
            LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
            LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
            LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
            WHERE t.community_id = $1
              AND t.mode = $2
              AND (
                  $3::BOOL
                  OR t.assignee_membership_id = $5
                  OR ($4::UUID IS NOT NULL AND COALESCE(h.area_id, h_res.area_id) = $4)
              )
            ORDER BY t.updated_at DESC, t.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(is_desa_coord)
        .bind(rt_area_id)
        .bind(member.membership_id)
        .fetch_all(&mut *tx)
        .await?
    } else {
        Vec::new()
    };

    let stays = load_bootstrap_projection(
        &mut tx,
        SyncProjection::Stay,
        &member,
        &mode,
        effective_area_id,
    )
    .await?;

    let inbox_items = load_bootstrap_projection(
        &mut tx,
        SyncProjection::InboxItem,
        &member,
        &mode,
        effective_area_id,
    )
    .await?;

    let unread_inbox_items = inbox_items
        .iter()
        .filter(|item| item["read_at"].is_null())
        .count() as i64;

    let is_resident = member.role == "resident";
    let areas: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', a.id,
            'community_id', a.community_id,
            'parent_id', a.parent_id,
            'kind', a.kind,
            'label', a.label,
            'active', a.active,
            'version', a.version,
            'updated_at', a.updated_at
        )
        FROM areas a
        WHERE a.community_id = $1
          AND (
              $2::BOOL
              OR a.kind = 'DESA'
              OR ($3::UUID IS NOT NULL AND a.id = $3)
              OR (
                  $4::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = a.community_id
                            AND g.membership_id = $5
                            AND g.mode = $6
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.area_id = a.id
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                          LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                          LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                          WHERE t.community_id = a.community_id
                            AND t.mode = $6
                            AND t.assignee_membership_id = $5
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND COALESCE(h.area_id, h_res.area_id) = a.id
                      )
                  )
              )
              OR (
                  $7::BOOL
                  AND EXISTS (
                      SELECT 1 FROM account_subjects asub
                      LEFT JOIN households h_sub ON h_sub.community_id = asub.community_id AND h_sub.id = asub.household_id
                      LEFT JOIN residents r_sub ON r_sub.community_id = asub.community_id AND r_sub.id = asub.resident_id
                      LEFT JOIN households hr_sub ON hr_sub.community_id = r_sub.community_id AND hr_sub.id = r_sub.household_id
                      WHERE asub.community_id = a.community_id
                          AND asub.membership_id = $5
                          AND asub.revoked_at IS NULL
                          AND COALESCE(h_sub.area_id, hr_sub.area_id) = a.id
                  )
              )
          )
        ORDER BY a.label ASC, a.id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(is_desa_coord)
    .bind(effective_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(&mode)
    .bind(is_resident)
    .fetch_all(&mut *tx)
    .await?;

    let households: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', h.id,
            'community_id', h.community_id,
            'area_id', h.area_id,
            'local_code', h.local_code,
            'active', h.active,
            'version', h.version,
            'roster_source', h.roster_source,
            'updated_at', h.updated_at
        )
        FROM households h
        WHERE h.community_id = $1
          AND (
              $2::BOOL
              OR ($3::UUID IS NOT NULL AND h.area_id = $3)
              OR (
                  $4::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = h.community_id
                            AND g.membership_id = $6
                            AND g.mode = $7
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority', 'manage_operation')
                            AND ($5::UUID IS NULL OR g.area_id IS NULL OR h.area_id = $5)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                            AND (
                                g.operation_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    JOIN operations o ON o.community_id = ot.community_id AND o.id = ot.operation_id
                                    WHERE ot.community_id = h.community_id
                                      AND o.mode = $7
                                      AND ot.operation_id = g.operation_id
                                      AND ot.household_id_snapshot = h.id
                                      AND ot.excluded_at IS NULL
                                )
                            )
                            AND (
                                g.site_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM shelter_stays ss
                                    JOIN operations o ON o.community_id = ss.community_id AND o.id = ss.operation_id
                                    JOIN residents r ON r.community_id = ss.community_id AND r.id = ss.resident_id
                                    JOIN operation_targets ot
                                      ON ot.community_id = ss.community_id
                                     AND ot.operation_id = ss.operation_id
                                     AND ot.resident_id = ss.resident_id
                                    WHERE ss.community_id = h.community_id
                                      AND o.mode = $7
                                      AND r.household_id = h.id
                                      AND ss.site_id = g.site_id
                                      AND ss.checked_out_at IS NULL
                                      AND ot.excluded_at IS NULL
                                      AND (g.operation_id IS NULL OR ss.operation_id = g.operation_id)
                                )
                            )
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                          WHERE t.community_id = h.community_id
                            AND t.mode = $7
                            AND t.assignee_membership_id = $6
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND COALESCE(t.household_id, r.household_id) = h.id
                      )
                  )
              )
              OR (
                  NOT $2::BOOL AND $3::UUID IS NULL AND NOT $4::BOOL
                  AND (
                      h.id = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          LEFT JOIN residents r ON r.community_id = asub.community_id AND r.id = asub.resident_id
                          WHERE asub.community_id = h.community_id
                            AND asub.membership_id = $6
                            AND asub.revoked_at IS NULL
                            AND COALESCE(asub.household_id, r.household_id) = h.id
                      )
                  )
              )
          )
        ORDER BY h.local_code ASC, h.id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(&mode)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let acknowledgements: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', a.id,
            'community_id', a.community_id,
            'cycle_id', a.cycle_id,
            'household_id', a.household_id,
            'report_version_id', a.report_version_id,
            'channel', a.channel,
            'confirmation_method', a.confirmation_method,
            'actor_id', a.actor_id,
            'task_id', a.task_id,
            'client_at', a.client_at,
            'server_received_at', a.server_received_at
        )
        FROM acknowledgements a
        JOIN info_cycles ic ON ic.community_id = a.community_id AND ic.id = a.cycle_id
        JOIN households h ON h.community_id = a.community_id AND h.id = a.household_id
        WHERE a.community_id = $1
          AND ic.mode = $2
          AND (
              $3::BOOL
              OR ($4::UUID IS NOT NULL AND h.area_id = $4)
              OR (
                  $5::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = a.community_id
                            AND g.membership_id = $7
                            AND g.mode = ic.mode
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority')
                            AND ($6::UUID IS NULL OR h.area_id = $6)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                            AND g.site_id IS NULL
                            AND g.operation_id IS NULL
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                          WHERE t.community_id = a.community_id
                            AND t.mode = ic.mode
                            AND t.assignee_membership_id = $7
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND COALESCE(t.household_id, r.household_id) = a.household_id
                      )
                  )
              )
              OR (
                  NOT $3::BOOL AND $4::UUID IS NULL AND NOT $5::BOOL
                  AND (
                      a.household_id = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          LEFT JOIN residents r ON r.community_id = asub.community_id AND r.id = asub.resident_id
                          WHERE asub.community_id = a.community_id
                            AND asub.membership_id = $7
                            AND asub.revoked_at IS NULL
                            AND COALESCE(asub.household_id, r.household_id) = a.household_id
                      )
                  )
              )
          )
        ORDER BY a.server_received_at DESC, a.id DESC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let person_operation_state: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'operation_id', pos.operation_id,
            'resident_id', pos.resident_id,
            'status', pos.status,
            'version', pos.version,
            'conflict', pos.conflict,
            'last_verified_observation_id', pos.last_verified_observation_id,
            'latest_report_observation_id', pos.latest_report_observation_id,
            'as_of', pos.as_of
        )
        FROM person_operation_state pos
        JOIN operations o ON o.community_id = pos.community_id AND o.id = pos.operation_id
        JOIN residents r ON r.community_id = pos.community_id AND r.id = pos.resident_id
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE pos.community_id = $1
          AND o.mode = $2
          AND (
              $3::BOOL
              OR ($4::UUID IS NOT NULL AND h.area_id = $4)
              OR (
                  $5::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = pos.community_id
                            AND g.membership_id = $7
                            AND g.mode = o.mode
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('verify_whereabouts', 'manage_operation')
                            AND ($6::UUID IS NULL OR g.area_id IS NULL OR h.area_id = $6)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                            AND (g.operation_id IS NULL OR g.operation_id = pos.operation_id)
                            AND (
                                g.site_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM shelter_stays ss
                                    WHERE ss.community_id = pos.community_id
                                      AND ss.operation_id = pos.operation_id
                                      AND ss.resident_id = pos.resident_id
                                      AND ss.site_id = g.site_id
                                )
                            )
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = pos.community_id
                            AND t.operation_id = pos.operation_id
                            AND t.assignee_membership_id = $7
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND (t.resident_id = pos.resident_id OR t.household_id = r.household_id)
                      )
                  )
              )
              OR (
                  NOT $3::BOOL AND $4::UUID IS NULL AND NOT $5::BOOL
                  AND (
                      r.household_id = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          WHERE asub.community_id = pos.community_id
                            AND asub.membership_id = $7
                            AND asub.revoked_at IS NULL
                            AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                      )
                  )
              )
          )
        ORDER BY pos.as_of DESC, pos.resident_id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let visitors: Vec<serde_json::Value> = if is_coord || is_volunteer {
        let candidate_visitors: Vec<(Uuid, serde_json::Value)> = sqlx::query_as(
            r#"
            SELECT v.id, jsonb_build_object(
                'id', v.id,
                'operation_id', v.operation_id,
                'site_id', v.site_id,
                'minimal_label', v.minimal_label,
                'observation_code', v.observation_code,
                'status', v.status,
                'observed_at', v.observed_at
            )
            FROM visitors v
            LEFT JOIN operations o ON o.community_id = v.community_id AND o.id = v.operation_id
            LEFT JOIN contingency_journals cj ON cj.community_id = v.community_id AND cj.id = v.journal_id
            WHERE v.community_id = $1
              AND COALESCE(o.mode, cj.mode) = $2
            ORDER BY v.observed_at DESC, v.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .fetch_all(&mut *tx)
        .await?;
        let mut allowed_visitors = Vec::with_capacity(candidate_visitors.len());
        for (vis_id, val) in candidate_visitors {
            if can_read_visitor(&mut *tx, &member, &mode, vis_id).await? {
                allowed_visitors.push(val);
            }
        }
        allowed_visitors
    } else {
        Vec::new()
    };

    let recovery_cases: Vec<serde_json::Value> = if is_coord || is_volunteer {
        sqlx::query_scalar(
            r#"
            SELECT jsonb_build_object(
                'case_id', rc.id,
                'mode', rc.mode,
                'source_operation_id', rc.source_operation_id,
                'original_help_id', rc.original_help_id,
                'subject_kind', rc.subject_kind,
                'subject_ref', rc.subject_ref,
                'category', rc.category,
                'status', rc.status,
                'assignee_ref', rc.assignee_ref,
                'next_review_at', rc.next_review_at,
                'version', rc.version,
                'created_at', rc.created_at,
                'updated_at', rc.updated_at
            )
            FROM recovery_cases rc
            LEFT JOIN households h
              ON rc.subject_kind = 'household'
             AND h.community_id = rc.community_id
             AND h.id = rc.subject_id
            LEFT JOIN residents r
              ON rc.subject_kind = 'resident'
             AND r.community_id = rc.community_id
             AND r.id = rc.subject_id
            LEFT JOIN households h_res
              ON h_res.community_id = r.community_id
             AND h_res.id = r.household_id
            WHERE rc.community_id = $1
              AND rc.mode = $2
              AND (
                  $3::BOOL
                  OR rc.assignee_membership_id = $5
                  OR ($4::UUID IS NOT NULL AND COALESCE(rc.area_id, h.area_id, h_res.area_id) = $4)
                  OR (
                      ($4::UUID IS NOT NULL OR $6::BOOL)
                      AND EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = rc.community_id
                            AND g.membership_id = $5
                            AND g.mode = rc.mode
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('manage_recovery', 'manage_operation', 'review_conflict')
                            AND (g.area_id IS NULL OR g.area_id = COALESCE(rc.area_id, h.area_id, h_res.area_id))
                            AND (g.operation_id IS NULL OR g.operation_id = rc.source_operation_id)
                            AND (
                                g.site_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM shelter_stays ss
                                    WHERE ss.community_id = rc.community_id
                                      AND ss.operation_id = rc.source_operation_id
                                      AND ss.site_id = g.site_id
                                      AND (
                                          (rc.subject_kind = 'resident' AND ss.resident_id = rc.subject_id)
                                          OR (
                                              rc.subject_kind = 'household'
                                              AND EXISTS (
                                                  SELECT 1 FROM residents r2
                                                  WHERE r2.community_id = rc.community_id
                                                    AND r2.id = ss.resident_id
                                                    AND r2.household_id = rc.subject_id
                                              )
                                          )
                                      )
                                )
                            )
                      )
                  )
              )
            ORDER BY rc.updated_at DESC, rc.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(is_desa_coord)
        .bind(rt_area_id)
        .bind(member.membership_id)
        .bind(is_volunteer)
        .fetch_all(&mut *tx)
        .await?
    } else {
        Vec::new()
    };

    let contingency_journals: Vec<serde_json::Value> = if is_coord || is_volunteer {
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
            WHERE community_id = $1
              AND mode = $2
              AND ($3::BOOL OR actor_id = $4)
            ORDER BY created_at DESC, id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(is_desa_coord)
        .bind(member.account_id)
        .fetch_all(&mut *tx)
        .await?
    } else {
        Vec::new()
    };

    let review_cases: Vec<serde_json::Value> = if is_coord {
        sqlx::query_scalar(
            r#"
            SELECT jsonb_build_object(
                'id', rc.id,
                'community_id', rc.community_id,
                'mode', rc.mode,
                'kind', rc.kind,
                'subject_kind', rc.subject_kind,
                'subject_id', rc.subject_id,
                'status', rc.status,
                'disposition', rc.disposition,
                'disposition_reason', rc.disposition_reason,
                'version', rc.version,
                'resolved_at', rc.resolved_at
            )
            FROM review_cases rc
            WHERE rc.community_id = $1
              AND rc.mode = $2
              AND (
                  $3::BOOL
                  OR (
                      $4::UUID IS NOT NULL
                      AND (
                          rc.assigned_reviewer_id = $5
                          OR (
                              rc.subject_kind = 'resident'
                              AND EXISTS (
                                  SELECT 1 FROM residents r
                                  JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                                  WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $4
                              )
                          )
                          OR (
                              rc.subject_kind = 'household'
                              AND EXISTS (
                                  SELECT 1 FROM households h
                                  WHERE h.community_id = rc.community_id AND h.id = rc.subject_id AND h.area_id = $4
                              )
                          )
                          OR (
                              rc.subject_kind = 'help_request'
                              AND EXISTS (
                                  SELECT 1 FROM help_requests hr
                                  LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
                                  LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                                  LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                                  WHERE hr.community_id = rc.community_id AND hr.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $4
                              )
                          )
                          OR (
                              rc.subject_kind = 'task'
                              AND EXISTS (
                                  SELECT 1 FROM tasks t
                                  LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                                  LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                                  LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                                  WHERE t.community_id = rc.community_id AND t.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $4
                              )
                          )
                          OR (
                              rc.subject_kind = 'person_operation_state'
                              AND EXISTS (
                                  SELECT 1 FROM residents r
                                  JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                                  WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $4
                              )
                          )
                      )
                  )
              )
            ORDER BY rc.created_at DESC, rc.id DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&mode)
        .bind(is_desa_coord)
        .bind(rt_area_id)
        .bind(member.account_id)
        .fetch_all(&mut *tx)
        .await?
    } else {
        Vec::new()
    };

    let operation_targets = load_bootstrap_projection(
        &mut tx,
        SyncProjection::OperationTarget,
        &member,
        &mode,
        effective_area_id,
    )
    .await?;

    let priority_assessments: Vec<serde_json::Value> = sqlx::query_scalar(
        r#"
        SELECT jsonb_build_object(
            'id', pa.id,
            'resident_id', pa.resident_id,
            'rule_version', rs.rule_version,
            'band', pa.band,
            'computed_band', pa.computed_band,
            'reason_codes', pa.reason_codes,
            'is_override', pa.is_override,
            'override_reason', CASE WHEN $2::BOOL OR $3::UUID IS NOT NULL THEN pa.override_reason ELSE NULL END,
            'override_expires_at', pa.override_expires_at,
            'assessed_at', pa.assessed_at
        )
        FROM priority_assessments pa
        JOIN priority_rule_sets rs ON rs.id = pa.rule_set_id
        JOIN residents r ON r.community_id = pa.community_id AND r.id = pa.resident_id
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE pa.community_id = $1
          AND pa.superseded_at IS NULL
          AND (
              $2::BOOL
              OR ($3::UUID IS NOT NULL AND h.area_id = $3)
              OR (
                  $4::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = r.community_id
                            AND g.membership_id = $6
                            AND g.mode = $7
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability = 'review_priority'
                            AND ($5::UUID IS NULL OR g.area_id IS NULL OR h.area_id = $5)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                            AND g.site_id IS NULL
                            AND (
                                g.operation_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    JOIN operations o ON o.community_id = ot.community_id AND o.id = ot.operation_id
                                    WHERE ot.community_id = r.community_id
                                      AND o.mode = $7
                                      AND ot.operation_id = g.operation_id
                                      AND ot.resident_id = r.id
                                      AND ot.excluded_at IS NULL
                                )
                            )
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = r.community_id
                            AND t.mode = $7
                            AND t.assignee_membership_id = $6
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND (t.resident_id = r.id OR t.household_id = r.household_id)
                      )
                  )
              )
              OR (
                  NOT $2::BOOL AND $3::UUID IS NULL AND NOT $4::BOOL
                  AND (
                      r.household_id = $8
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          WHERE asub.community_id = r.community_id
                            AND asub.membership_id = $6
                            AND asub.revoked_at IS NULL
                            AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                      )
                  )
              )
          )
        ORDER BY pa.assessed_at DESC, pa.id DESC
        "#,
    )
    .bind(member.community_id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.area_id)
    .bind(member.membership_id)
    .bind(&mode)
    .bind(member.household_id)
    .fetch_all(&mut *tx)
    .await?;

    let capabilities: Vec<String> = sqlx::query_scalar(
        r#"
        SELECT DISTINCT capability
        FROM staff_grants
        WHERE community_id = $1
          AND membership_id = $2
          AND revoked_at IS NULL
          AND (expires_at IS NULL OR expires_at > NOW())
          AND (mode IS NULL OR mode = $3)
        ORDER BY capability ASC
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(&mode)
    .fetch_all(&mut *tx)
    .await?;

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
                    capabilities,
                },
                counts: BootstrapCountsDto {
                    open_help_requests,
                    unread_inbox_items,
                    open_reviews,
                },
                snapshot: BootstrapSnapshotDto {
                    areas,
                    households,
                    cycles,
                    acknowledgements,
                    operations,
                    operation_targets,
                    sites,
                    residents,
                    priority_assessments,
                    person_operation_state,
                    visitors,
                    help_requests,
                    tasks,
                    stays,
                    recovery_cases,
                    contingency_journals,
                    review_cases,
                    inbox_items,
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
