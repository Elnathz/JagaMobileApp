use std::collections::HashSet;

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, Transaction};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{
            append_inbox_item_tx, append_scoped_change_tx, format_utc, parse_cycle_mode,
            InboxItemInput, ScopedChangeLogEntry,
        },
        envelope::{wrap_response, ApiEnvelope},
        recovery::carryover_unresolved_help_on_close_tx,
        scope::{
            can_read_operation, can_read_site, can_read_site_in_op, compute_scoped_site_occupancy,
            has_any_visitor_endpoint_scope, has_operational_map_authority,
        },
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Serialize)]
pub struct OperationDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub volcano_id: Uuid,
    pub authority_ref: String,
    pub authority_source: String,
    pub authority_issued_at: String,
    pub status: String,
    pub version: i64,
    pub created_at: String,
    pub opened_at: Option<String>,
    pub closed_at: Option<String>,
    pub close_reason: Option<String>,
    pub initial_targets_count: i64,
    pub active_targets_count: i64,
    pub site_ids: Vec<Uuid>,
    pub preserved_open_help_requests: Option<i64>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListOperationsQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Deserialize)]
pub struct CreateOperationRequest {
    pub mode: Option<String>,
    pub volcano_id: Uuid,
    pub authority_ref: String,
    pub authority_source: String,
    pub authority_issued_at: String,
    pub target_person_ids: Vec<Uuid>,
    pub site_ids: Option<Vec<Uuid>>,
}

#[derive(Debug, Deserialize)]
pub struct TransitionOperationRequest {
    pub expected_version: i64,
    pub reason: String,
}

#[derive(Debug, Deserialize)]
pub struct AmendTargetsRequest {
    pub expected_version: i64,
    pub action: String,
    pub resident_id: Uuid,
    pub reason: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct OperationTargetsQuery {
    pub status: Option<String>,
    pub conflict_only: Option<bool>,
    pub include_excluded: Option<bool>,
    pub limit: Option<i64>,
    pub cursor: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct OperationTargetProjectionDto {
    pub operation_id: Uuid,
    pub resident_id: Uuid,
    pub display_name: String,
    pub household_id: Uuid,
    pub area_id: Uuid,
    pub in_initial_snapshot: bool,
    pub excluded_at: Option<String>,
    pub status: String,
    pub version: i64,
    pub conflict: bool,
    pub last_verified_observation_id: Option<Uuid>,
    pub latest_report_observation_id: Option<Uuid>,
    pub as_of: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct WhereaboutsQuery {
    pub resident_id: Option<Uuid>,
    pub kind: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct WhereaboutsObservationDto {
    pub id: Uuid,
    pub operation_id: Uuid,
    pub resident_id: Uuid,
    pub kind: String,
    pub site_id: Option<Uuid>,
    pub area_id: Option<Uuid>,
    pub method: String,
    pub observer_id: Uuid,
    pub event_id: Option<Uuid>,
    pub evidence_ref: Option<String>,
    pub observed_at: String,
    pub received_at: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct StaysQuery {
    pub active_only: Option<bool>,
    pub site_id: Option<Uuid>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct ShelterStayDto {
    pub id: Uuid,
    pub operation_id: Uuid,
    pub resident_id: Uuid,
    pub site_id: Uuid,
    pub arrival_observation_id: Uuid,
    pub checkout_observation_id: Option<Uuid>,
    pub opened_at: String,
    pub checked_out_at: Option<String>,
    pub conflict: bool,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListVisitorsQuery {
    pub mode: Option<String>,
    pub operation_id: Option<Uuid>,
    pub site_id: Option<Uuid>,
    pub status: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct VisitorDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub operation_id: Option<Uuid>,
    pub journal_id: Option<Uuid>,
    pub site_id: Uuid,
    pub minimal_label: String,
    pub observation_code: String,
    pub observer_id: Uuid,
    pub event_id: Option<Uuid>,
    pub observed_at: String,
    pub status: String,
}

#[derive(Debug, Deserialize)]
pub struct MatchVisitorRequest {
    pub decision: String,
    pub resident_id: Option<Uuid>,
    pub reason: String,
    pub amend_into_operation: Option<bool>,
    pub expected_operation_version: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct VisitorMatchDto {
    pub id: Uuid,
    pub visitor_id: Uuid,
    pub status: String,
    pub decision: String,
    pub resident_id: Option<Uuid>,
    pub target_amendment_id: Option<Uuid>,
    pub reason: String,
    pub decided_at: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct OperationalMapQuery {
    pub operation_id: Option<Uuid>,
    pub mode: Option<String>,
}

#[derive(Debug, Serialize, sqlx::FromRow)]
pub struct MapAreaAggregateDto {
    pub area_id: Uuid,
    pub area_label: String,
    pub total_targets: i64,
    pub verified_shelter: i64,
    pub verified_assembly: i64,
    pub verified_other: i64,
    pub reported_unverified: i64,
    pub unknown: i64,
    pub conflicts: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct MapSiteMetaRow {
    site_id: Uuid,
    label: String,
    kind: String,
    state: String,
    lat: Option<f64>,
    lon: Option<f64>,
    coords_verified: bool,
    capacity: Option<i32>,
}

#[derive(Debug, Serialize)]
pub struct MapSiteMarkerDto {
    pub site_id: Uuid,
    pub label: String,
    pub kind: String,
    pub state: String,
    pub lat: Option<f64>,
    pub lon: Option<f64>,
    pub coords_verified: bool,
    pub capacity: Option<i32>,
    pub verified_occupancy: i64,
    pub unlisted_visitors_count: i64,
}

#[derive(Debug, Serialize)]
pub struct OperationalMapData {
    pub mode: String,
    pub operation_id: Option<Uuid>,
    pub as_of: String,
    pub area_aggregates: Vec<MapAreaAggregateDto>,
    pub sites: Vec<MapSiteMarkerDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct OperationRow {
    id: Uuid,
    community_id: Uuid,
    mode: String,
    volcano_id: Uuid,
    authority_ref: String,
    authority_source: String,
    authority_issued_at: OffsetDateTime,
    status: String,
    version: i64,
    created_at: OffsetDateTime,
    opened_at: Option<OffsetDateTime>,
    closed_at: Option<OffsetDateTime>,
    close_reason: Option<String>,
}

async fn has_manage_operation_authority(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    mode: Option<&str>,
    op_id: Option<Uuid>,
) -> Result<bool, AppError> {
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    member
        .has_scoped_capability_exec(
            &mut **tx,
            "manage_operation",
            mode,
            member.area_id,
            None,
            op_id,
        )
        .await
}

async fn has_op_read_authority(
    state: &AppState,
    member: &ActiveMember,
    mode: &str,
    op_id: Uuid,
) -> Result<bool, AppError> {
    can_read_operation(&state.db, member, mode, op_id).await
}

async fn hydrate_operation_dto(
    conn: &mut sqlx::PgConnection,
    member: &ActiveMember,
    row: OperationRow,
    preserved_open_help_requests: Option<i64>,
) -> Result<OperationDto, AppError> {
    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let (initial_targets_count, active_targets_count): (i64, i64) = sqlx::query_as(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE ot.in_initial_snapshot)::BIGINT,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL)::BIGINT
        FROM operation_targets ot
        WHERE ot.community_id = $1
          AND ot.operation_id = $2
          AND (
              $3::BOOL
              OR ($4::UUID IS NOT NULL AND ot.area_id_snapshot = $4)
              OR (
                  ($4::UUID IS NOT NULL OR $5::BOOL)
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = ot.community_id
                            AND g.membership_id = $6
                            AND g.mode = $7
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN (
                                'manage_operation',
                                'verify_whereabouts',
                                'manage_sites',
                                'manage_recovery',
                                'review_conflict'
                            )
                            AND (g.operation_id IS NULL OR g.operation_id = ot.operation_id)
                            AND (g.area_id IS NULL OR g.area_id = ot.area_id_snapshot)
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
                      OR (
                          $5::BOOL
                          AND EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = ot.community_id
                                AND t.mode = $7
                                AND t.operation_id = ot.operation_id
                                AND t.assignee_membership_id = $6
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = ot.resident_id OR t.household_id = ot.household_id_snapshot)
                          )
                      )
                  )
              )
          )
        "#,
    )
    .bind(row.community_id)
    .bind(row.id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(&row.mode)
    .fetch_one(&mut *conn)
    .await?;

    let candidate_site_ids: Vec<Uuid> = sqlx::query_scalar(
        "SELECT site_id FROM operation_sites WHERE operation_id = $1 ORDER BY site_id",
    )
    .bind(row.id)
    .fetch_all(&mut *conn)
    .await?;

    let site_ids = if is_desa_coord {
        candidate_site_ids
    } else {
        let mut visible = Vec::with_capacity(candidate_site_ids.len());
        for sid in candidate_site_ids {
            if can_read_site_in_op(&mut *conn, member, &row.mode, sid, Some(row.id), false).await? {
                visible.push(sid);
            }
        }
        visible
    };

    Ok(OperationDto {
        id: row.id,
        community_id: row.community_id,
        mode: row.mode,
        volcano_id: row.volcano_id,
        authority_ref: row.authority_ref,
        authority_source: row.authority_source,
        authority_issued_at: format_utc(row.authority_issued_at),
        status: row.status,
        version: row.version,
        created_at: format_utc(row.created_at),
        opened_at: row.opened_at.map(format_utc),
        closed_at: row.closed_at.map(format_utc),
        close_reason: row.close_reason,
        initial_targets_count,
        active_targets_count,
        site_ids,
        preserved_open_help_requests,
    })
}

pub async fn list_operations(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListOperationsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<OperationDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Daftar operasi evakuasi hanya untuk petugas berwenang.".to_string(),
        ));
    }

    let mode_filter = match query.mode.as_deref() {
        Some(raw) => Some(parse_cycle_mode(Some(raw))?.to_string()),
        None => None,
    };
    if let Some(st) = query.status.as_deref() {
        if !matches!(st, "DRAFT" | "OPEN" | "CLOSED") {
            return Err(AppError::InvalidInput(
                "status operasi harus DRAFT, OPEN, atau CLOSED.".to_string(),
            ));
        }
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100) as usize;
    let rows = sqlx::query_as::<_, OperationRow>(
        r#"
        SELECT id, community_id, mode, volcano_id, authority_ref, authority_source,
               authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        FROM operations
        WHERE community_id = $1
          AND ($2::TEXT IS NULL OR mode = $2)
          AND ($3::TEXT IS NULL OR status = $3)
        ORDER BY created_at DESC, id DESC
        "#,
    )
    .bind(member.community_id)
    .bind(&mode_filter)
    .bind(&query.status)
    .fetch_all(&state.db)
    .await?;

    let mut conn = state.db.acquire().await?;
    let mut dtos = Vec::with_capacity(rows.len().min(limit));
    for row in rows {
        if has_op_read_authority(&state, &member, &row.mode, row.id).await? {
            dtos.push(hydrate_operation_dto(&mut conn, &member, row, None).await?);
            if dtos.len() >= limit {
                break;
            }
        }
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_operation(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateOperationRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationDto>>), AppError> {
    let mode = parse_cycle_mode(req.mode.as_deref())?;
    let auth_ref = req.authority_ref.trim();
    if auth_ref.is_empty() || auth_ref.chars().count() > 128 {
        return Err(AppError::InvalidInput(
            "authority_ref wajib diisi (1-128 karakter) sebelum membuat operasi.".to_string(),
        ));
    }
    let auth_source = req.authority_source.trim();
    if auth_source.is_empty() || auth_source.chars().count() > 120 {
        return Err(AppError::InvalidInput(
            "authority_source wajib diisi (1-120 karakter).".to_string(),
        ));
    }
    let auth_issued_at =
        OffsetDateTime::parse(req.authority_issued_at.trim(), &Rfc3339).map_err(|_| {
            AppError::InvalidInput("authority_issued_at harus berformat RFC3339.".to_string())
        })?;

    if req.target_person_ids.is_empty() {
        return Err(AppError::InvalidInput(
            "target_person_ids tidak boleh kosong; pilih minimal satu warga sasaran.".to_string(),
        ));
    }

    // Deduplicate target IDs preserving order
    let mut seen_targets = HashSet::new();
    let unique_targets: Vec<Uuid> = req
        .target_person_ids
        .into_iter()
        .filter(|id| seen_targets.insert(*id))
        .collect();

    let mut seen_sites = HashSet::new();
    let unique_sites: Vec<Uuid> = req
        .site_ids
        .unwrap_or_default()
        .into_iter()
        .filter(|id| seen_sites.insert(*id))
        .collect();

    let mut tx = state.db.begin().await?;
    if !has_manage_operation_authority(&mut tx, &member, Some(mode), None).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa atau petugas dengan grant manage_operation yang berwenang membuat operasi."
                .to_string(),
        ));
    }

    let volcano_exists: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM public_volcanoes WHERE id = $1 AND mode = $2)",
    )
    .bind(req.volcano_id)
    .bind(state.magma_mode.as_str())
    .fetch_one(&mut *tx)
    .await?;
    if !volcano_exists {
        return Err(AppError::InvalidInput(
            "volcano_id tidak ditemukan pada katalog mode server saat ini.".to_string(),
        ));
    }

    // Validate all sites belong to community
    for site_id in &unique_sites {
        let site_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM sites WHERE community_id = $1 AND id = $2)",
        )
        .bind(member.community_id)
        .bind(site_id)
        .fetch_one(&mut *tx)
        .await?;
        if !site_ok {
            return Err(AppError::InvalidInput(format!(
                "site_id {site_id} tidak ditemukan di komunitas ini."
            )));
        }
    }

    let op_id = Uuid::new_v4();
    let op_row = sqlx::query_as::<_, OperationRow>(
        r#"
        INSERT INTO operations (
            id, community_id, mode, volcano_id, authority_ref, authority_source,
            authority_issued_at, status, version, created_by
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, 'DRAFT', 1, $8)
        RETURNING id, community_id, mode, volcano_id, authority_ref, authority_source,
                  authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        "#,
    )
    .bind(op_id)
    .bind(member.community_id)
    .bind(mode)
    .bind(req.volcano_id)
    .bind(auth_ref)
    .bind(auth_source)
    .bind(auth_issued_at)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await?;

    for site_id in &unique_sites {
        sqlx::query(
            "INSERT INTO operation_sites (community_id, operation_id, site_id) VALUES ($1, $2, $3)",
        )
        .bind(member.community_id)
        .bind(op_id)
        .bind(site_id)
        .execute(&mut *tx)
        .await?;
    }

    for res_id in &unique_targets {
        let target_info: Option<(Uuid, Uuid)> = sqlx::query_as(
            r#"
            SELECT r.household_id, h.area_id
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            WHERE r.community_id = $1 AND r.id = $2 AND r.active = TRUE
            "#,
        )
        .bind(member.community_id)
        .bind(res_id)
        .fetch_optional(&mut *tx)
        .await?;

        let Some((hh_id, area_id)) = target_info else {
            return Err(AppError::InvalidInput(format!(
                "resident {res_id} tidak ditemukan atau tidak aktif di komunitas ini."
            )));
        };

        sqlx::query(
            r#"
            INSERT INTO operation_targets (
                community_id, operation_id, resident_id, household_id_snapshot,
                area_id_snapshot, in_initial_snapshot
            )
            VALUES ($1, $2, $3, $4, $5, TRUE)
            "#,
        )
        .bind(member.community_id)
        .bind(op_id)
        .bind(res_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO person_operation_state (community_id, operation_id, resident_id, status, version)
            VALUES ($1, $2, $3, 'UNKNOWN', 1)
            "#,
        )
        .bind(member.community_id)
        .bind(op_id)
        .bind(res_id)
        .execute(&mut *tx)
        .await?;
    }

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode,
            entity_kind: "operation",
            entity_id: op_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: None,
            scope_operation_id: Some(op_id),
            scope_site_id: None,
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'operation.create', 'operation', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(op_id)
    .bind(auth_ref)
    .execute(&mut *tx)
    .await?;

    let dto = hydrate_operation_dto(&mut tx, &member, op_row, None).await?;
    tx.commit().await?;
    state.notify_invalidate(member.community_id, mode, seq, "operation", None);

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn open_operation(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Json(req): Json<TransitionOperationRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationDto>>), AppError> {
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason wajib diisi (1-240 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let op = sqlx::query_as::<_, OperationRow>(
        r#"
        SELECT id, community_id, mode, volcano_id, authority_ref, authority_source,
               authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        FROM operations
        WHERE community_id = $1 AND id = $2
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if !has_manage_operation_authority(&mut tx, &member, Some(&op.mode), Some(op.id)).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang membuka operasi evakuasi ini.".to_string(),
        ));
    }

    if op.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Versi operasi telah berubah; muat ulang sebelum membuka.".to_string(),
        ));
    }
    if op.status != "DRAFT" {
        return Err(AppError::Conflict(
            "INVALID_OPERATION_STATE",
            format!(
                "Operasi berstatus '{}'; hanya DRAFT yang dapat dibuka.",
                op.status
            ),
        ));
    }

    let other_open: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM operations WHERE community_id = $1 AND mode = $2 AND status = 'OPEN')",
    )
    .bind(member.community_id)
    .bind(&op.mode)
    .fetch_one(&mut *tx)
    .await?;
    if other_open {
        return Err(AppError::Conflict(
            "OPERATION_ALREADY_OPEN",
            format!(
                "Sudah ada operasi OPEN untuk mode '{}'; tutup operasi aktif terlebih dahulu.",
                op.mode
            ),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let updated = sqlx::query_as::<_, OperationRow>(
        r#"
        UPDATE operations
        SET status = 'OPEN',
            opened_at = $2,
            version = version + 1
        WHERE id = $1
        RETURNING id, community_id, mode, volcano_id, authority_ref, authority_source,
                  authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        "#,
    )
    .bind(op.id)
    .bind(now)
    .fetch_one(&mut *tx)
    .await?;

    let op_mode = updated.mode.clone();
    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &op_mode,
            entity_kind: "operation",
            entity_id: op.id,
            op: "upsert",
            entity_version: Some(updated.version),
            scope_area_id: None,
            scope_operation_id: Some(op.id),
            scope_site_id: None,
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &op_mode,
            kind: "operation_change",
            audience_role: None,
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "operation",
            ref_entity_id: op.id,
            change_seq: Some(seq),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'operation.open', 'operation', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(op.id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    let dto = hydrate_operation_dto(&mut tx, &member, updated, None).await?;
    tx.commit().await?;
    state.notify_invalidate(member.community_id, &op_mode, seq, "operation", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

struct AppliedTargetAmendment {
    updated_op: OperationRow,
    amendment_id: Option<Uuid>,
    last_change_seq: Option<i64>,
}

struct TargetAmendmentParams<'a> {
    op_id: Uuid,
    expected_version: Option<i64>,
    action: &'a str,
    resident_id: Uuid,
    reason: &'a str,
    context_site_id: Option<Uuid>,
    strict_already_active: bool,
}

async fn apply_operation_target_amendment_tx(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    params: TargetAmendmentParams<'_>,
) -> Result<AppliedTargetAmendment, AppError> {
    let op = sqlx::query_as::<_, OperationRow>(
        r#"
        SELECT id, community_id, mode, volcano_id, authority_ref, authority_source,
               authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        FROM operations
        WHERE community_id = $1 AND id = $2
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(params.op_id)
    .fetch_optional(&mut **tx)
    .await?
    .ok_or(AppError::NotFound)?;

    let resident_info: Option<(Uuid, Uuid, bool)> = sqlx::query_as(
        r#"
        SELECT r.household_id, h.area_id, (r.active AND h.active)
        FROM residents r
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE r.community_id = $1 AND r.id = $2
        "#,
    )
    .bind(member.community_id)
    .bind(params.resident_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some((hh_id, area_id, is_active)) = resident_info else {
        return Err(AppError::NotFound);
    };

    if !crate::api::scope::can_manage_operation_target(
        &mut **tx,
        member,
        &op.mode,
        op.id,
        area_id,
        params.context_site_id,
    )
    .await?
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang mengubah target operasi.".to_string(),
        ));
    }

    if let Some(expected_ver) = params.expected_version {
        if op.version != expected_ver {
            return Err(AppError::Conflict(
                "VERSION_CONFLICT",
                "Versi operasi telah berubah; muat ulang sebelum mengubah target.".to_string(),
            ));
        }
    }
    if op.status == "CLOSED" {
        return Err(AppError::Conflict(
            "OPERATION_CLOSED",
            "Operasi sudah ditutup dan targetnya tidak dapat diubah.".to_string(),
        ));
    }
    if params.action == "ADD" && !is_active {
        return Err(AppError::InvalidInput(
            "Warga atau rumah tangga tidak aktif tidak dapat ditambahkan sebagai target operasi."
                .to_string(),
        ));
    }

    let mut pos_version_to_emit: Option<i64> = None;
    if params.action == "ADD" {
        let already_active: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operation_targets WHERE operation_id = $1 AND resident_id = $2 AND excluded_at IS NULL)",
        )
        .bind(op.id)
        .bind(params.resident_id)
        .fetch_one(&mut **tx)
        .await?;
        if already_active {
            if params.strict_already_active {
                return Err(AppError::Conflict(
                    "TARGET_ALREADY_ACTIVE",
                    "Warga sudah tercatat sebagai target aktif operasi ini.".to_string(),
                ));
            }
            return Ok(AppliedTargetAmendment {
                updated_op: op,
                amendment_id: None,
                last_change_seq: None,
            });
        }

        sqlx::query(
            r#"
            INSERT INTO operation_targets (
                community_id, operation_id, resident_id, household_id_snapshot,
                area_id_snapshot, in_initial_snapshot, excluded_at
            )
            VALUES ($1, $2, $3, $4, $5, FALSE, NULL)
            ON CONFLICT (operation_id, resident_id) DO UPDATE SET excluded_at = NULL
            "#,
        )
        .bind(member.community_id)
        .bind(op.id)
        .bind(params.resident_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&mut **tx)
        .await?;

        let pos_ver: i64 = sqlx::query_scalar(
            r#"
            INSERT INTO person_operation_state (community_id, operation_id, resident_id, status, version)
            VALUES ($1, $2, $3, 'UNKNOWN', 1)
            ON CONFLICT (operation_id, resident_id)
            DO UPDATE SET version = person_operation_state.version
            RETURNING version
            "#,
        )
        .bind(member.community_id)
        .bind(op.id)
        .bind(params.resident_id)
        .fetch_one(&mut **tx)
        .await?;
        pos_version_to_emit = Some(pos_ver);
    } else {
        let updated_rows = sqlx::query(
            r#"
            UPDATE operation_targets
            SET excluded_at = NOW()
            WHERE operation_id = $1 AND resident_id = $2 AND excluded_at IS NULL
            "#,
        )
        .bind(op.id)
        .bind(params.resident_id)
        .execute(&mut **tx)
        .await?;
        if updated_rows.rows_affected() == 0 {
            return Err(AppError::Conflict(
                "TARGET_NOT_ACTIVE",
                "Warga tidak sedang aktif pada daftar target operasi ini.".to_string(),
            ));
        }
    }

    let amend_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO target_amendments (id, community_id, operation_id, resident_id, action, reason, actor_id)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        "#,
    )
    .bind(amend_id)
    .bind(member.community_id)
    .bind(op.id)
    .bind(params.resident_id)
    .bind(params.action)
    .bind(params.reason)
    .bind(member.account_id)
    .execute(&mut **tx)
    .await?;

    let updated = sqlx::query_as::<_, OperationRow>(
        r#"
        UPDATE operations
        SET version = version + 1
        WHERE id = $1
        RETURNING id, community_id, mode, volcano_id, authority_ref, authority_source,
                  authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        "#,
    )
    .bind(op.id)
    .fetch_one(&mut **tx)
    .await?;

    let op_mode = updated.mode.clone();
    let mut seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &op_mode,
            entity_kind: "operation",
            entity_id: op.id,
            op: "upsert",
            entity_version: Some(updated.version),
            scope_area_id: Some(area_id),
            scope_operation_id: Some(op.id),
            scope_site_id: params.context_site_id,
        },
    )
    .await?;

    if let Some(pos_ver) = pos_version_to_emit {
        seq = append_scoped_change_tx(
            tx,
            ScopedChangeLogEntry {
                community_id: member.community_id,
                mode: &op_mode,
                entity_kind: "person_operation_state",
                entity_id: params.resident_id,
                op: "upsert",
                entity_version: Some(pos_ver),
                scope_area_id: Some(area_id),
                scope_operation_id: Some(op.id),
                scope_site_id: params.context_site_id,
            },
        )
        .await?;
    }

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'operation.amend_target', 'operation', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(op.id)
    .bind(params.reason)
    .execute(&mut **tx)
    .await?;

    Ok(AppliedTargetAmendment {
        updated_op: updated,
        amendment_id: Some(amend_id),
        last_change_seq: Some(seq),
    })
}

pub async fn amend_operation_targets(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Json(req): Json<AmendTargetsRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationDto>>), AppError> {
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    if !matches!(req.action.as_str(), "ADD" | "EXCLUDE") {
        return Err(AppError::InvalidInput(
            "action harus 'ADD' atau 'EXCLUDE'.".to_string(),
        ));
    }
    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason wajib diisi (1-240 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let applied = apply_operation_target_amendment_tx(
        &mut tx,
        &member,
        TargetAmendmentParams {
            op_id,
            expected_version: Some(req.expected_version),
            action: &req.action,
            resident_id: req.resident_id,
            reason,
            context_site_id: None,
            strict_already_active: true,
        },
    )
    .await?;

    let op_mode = applied.updated_op.mode.clone();
    let seq = applied.last_change_seq.unwrap_or(0);
    let dto = hydrate_operation_dto(&mut tx, &member, applied.updated_op, None).await?;
    tx.commit().await?;
    if seq > 0 {
        state.notify_invalidate(member.community_id, &op_mode, seq, "operation", None);
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn close_operation(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Json(req): Json<TransitionOperationRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationDto>>), AppError> {
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason penutupan operasi wajib diisi (1-240 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let op = sqlx::query_as::<_, OperationRow>(
        r#"
        SELECT id, community_id, mode, volcano_id, authority_ref, authority_source,
               authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        FROM operations
        WHERE community_id = $1 AND id = $2
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if !has_manage_operation_authority(&mut tx, &member, Some(&op.mode), Some(op.id)).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang menutup operasi evakuasi ini.".to_string(),
        ));
    }

    if op.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Versi operasi telah berubah; muat ulang sebelum menutup.".to_string(),
        ));
    }
    if op.status != "OPEN" {
        return Err(AppError::Conflict(
            "INVALID_OPERATION_STATE",
            format!(
                "Hanya operasi OPEN yang dapat ditutup (saat ini '{}').",
                op.status
            ),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let updated = sqlx::query_as::<_, OperationRow>(
        r#"
        UPDATE operations
        SET status = 'CLOSED',
            closed_at = $2,
            close_reason = $3,
            version = version + 1
        WHERE id = $1
        RETURNING id, community_id, mode, volcano_id, authority_ref, authority_source,
                  authority_issued_at, status, version, created_at, opened_at, closed_at, close_reason
        "#,
    )
    .bind(op.id)
    .bind(now)
    .bind(reason)
    .fetch_one(&mut *tx)
    .await?;

    // Preserve unresolved help_requests belonging to this operation (or unbound in the same mode)
    // untouched and carry them over idempotently to recovery_cases, never touching other operations.
    let open_help_requests: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)::BIGINT FROM help_requests WHERE community_id = $1 AND mode = $2 AND status = 'OPEN' AND (operation_id = $3 OR operation_id IS NULL)",
    )
    .bind(member.community_id)
    .bind(&updated.mode)
    .bind(op.id)
    .fetch_one(&mut *tx)
    .await?;

    let op_mode = updated.mode.clone();
    let _carried_over = carryover_unresolved_help_on_close_tx(
        &mut tx,
        member.community_id,
        &op_mode,
        op.id,
        member.account_id,
    )
    .await?;
    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &op_mode,
            entity_kind: "operation",
            entity_id: op.id,
            op: "upsert",
            entity_version: Some(updated.version),
            scope_area_id: None,
            scope_operation_id: Some(op.id),
            scope_site_id: None,
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &op_mode,
            kind: "operation_change",
            audience_role: None,
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "operation",
            ref_entity_id: op.id,
            change_seq: Some(seq),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'operation.close', 'operation', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(op.id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    let dto = hydrate_operation_dto(&mut tx, &member, updated, Some(open_help_requests)).await?;
    tx.commit().await?;
    state.notify_invalidate(member.community_id, &op_mode, seq, "operation", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct TargetProjectionRow {
    operation_id: Uuid,
    resident_id: Uuid,
    display_name: String,
    household_id_snapshot: Uuid,
    area_id_snapshot: Uuid,
    in_initial_snapshot: bool,
    excluded_at: Option<OffsetDateTime>,
    status: String,
    version: i64,
    conflict: bool,
    last_verified_observation_id: Option<Uuid>,
    latest_report_observation_id: Option<Uuid>,
    as_of: OffsetDateTime,
}

pub async fn list_operation_targets(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Query(query): Query<OperationTargetsQuery>,
) -> Result<
    (
        StatusCode,
        Json<ApiEnvelope<Vec<OperationTargetProjectionDto>>>,
    ),
    AppError,
> {
    let op_mode: Option<String> =
        sqlx::query_scalar("SELECT mode FROM operations WHERE community_id = $1 AND id = $2")
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&state.db)
            .await?;

    let Some(mode) = op_mode else {
        return Err(AppError::NotFound);
    };

    if !has_op_read_authority(&state, &member, &mode, op_id).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melihat daftar target operasi.".to_string(),
        ));
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let offset = query.cursor.unwrap_or(0).max(0);
    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let rows = sqlx::query_as::<_, TargetProjectionRow>(
        r#"
        SELECT ot.operation_id, ot.resident_id, r.display_name,
               ot.household_id_snapshot, ot.area_id_snapshot, ot.in_initial_snapshot,
               ot.excluded_at, pos.status, pos.version, pos.conflict,
               pos.last_verified_observation_id, pos.latest_report_observation_id, pos.as_of
        FROM operation_targets ot
        JOIN residents r ON r.community_id = ot.community_id AND r.id = ot.resident_id
        JOIN person_operation_state pos
          ON pos.operation_id = ot.operation_id AND pos.resident_id = ot.resident_id
        WHERE ot.community_id = $1
          AND ot.operation_id = $2
          AND (
              $8::BOOL
              OR ($9::UUID IS NOT NULL AND ot.area_id_snapshot = $9)
              OR (
                  ($9::UUID IS NOT NULL OR $10::BOOL)
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = ot.community_id
                            AND g.membership_id = $11
                            AND g.mode = $12
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('manage_operation', 'verify_whereabouts', 'manage_sites')
                            AND (g.operation_id IS NULL OR g.operation_id = ot.operation_id)
                            AND (g.area_id IS NULL OR g.area_id = ot.area_id_snapshot)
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
                      OR (
                          $10::BOOL
                          AND EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = ot.community_id
                                AND t.mode = $12
                                AND t.operation_id = ot.operation_id
                                AND t.assignee_membership_id = $11
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = ot.resident_id OR t.household_id = ot.household_id_snapshot)
                          )
                      )
                  )
              )
          )
          AND ($3::BOOL = TRUE OR ot.excluded_at IS NULL)
          AND ($4::TEXT IS NULL OR pos.status = $4)
          AND ($5::BOOL IS NOT TRUE OR pos.conflict = TRUE)
        ORDER BY r.display_name ASC, ot.resident_id ASC
        LIMIT $6 OFFSET $7
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .bind(query.include_excluded.unwrap_or(false))
    .bind(&query.status)
    .bind(query.conflict_only.unwrap_or(false))
    .bind(limit)
    .bind(offset)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(&mode)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<OperationTargetProjectionDto> = rows
        .into_iter()
        .map(|r| OperationTargetProjectionDto {
            operation_id: r.operation_id,
            resident_id: r.resident_id,
            display_name: r.display_name,
            household_id: r.household_id_snapshot,
            area_id: r.area_id_snapshot,
            in_initial_snapshot: r.in_initial_snapshot,
            excluded_at: r.excluded_at.map(format_utc),
            status: r.status,
            version: r.version,
            conflict: r.conflict,
            last_verified_observation_id: r.last_verified_observation_id,
            latest_report_observation_id: r.latest_report_observation_id,
            as_of: format_utc(r.as_of),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct WhereaboutsRow {
    id: Uuid,
    operation_id: Uuid,
    resident_id: Uuid,
    kind: String,
    site_id: Option<Uuid>,
    area_id: Option<Uuid>,
    method: String,
    observer_id: Uuid,
    event_id: Option<Uuid>,
    evidence_ref: Option<String>,
    observed_at: OffsetDateTime,
    received_at: OffsetDateTime,
}

pub async fn list_operation_whereabouts(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Query(query): Query<WhereaboutsQuery>,
) -> Result<
    (
        StatusCode,
        Json<ApiEnvelope<Vec<WhereaboutsObservationDto>>>,
    ),
    AppError,
> {
    let op_mode: Option<String> =
        sqlx::query_scalar("SELECT mode FROM operations WHERE community_id = $1 AND id = $2")
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&state.db)
            .await?;
    let Some(mode) = op_mode else {
        return Err(AppError::NotFound);
    };

    if !has_op_read_authority(&state, &member, &mode, op_id).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melihat riwayat keberadaan warga.".to_string(),
        ));
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let rows = sqlx::query_as::<_, WhereaboutsRow>(
        r#"
        SELECT w.id, w.operation_id, w.resident_id, w.kind, w.site_id, w.area_id,
               w.method, w.observer_id, w.event_id, w.evidence_ref, w.observed_at, w.received_at
        FROM whereabouts_observations w
        JOIN operation_targets ot
          ON ot.operation_id = w.operation_id AND ot.resident_id = w.resident_id
        WHERE w.community_id = $1
          AND w.operation_id = $2
          AND (
              $6::BOOL
              OR ($7::UUID IS NOT NULL AND ot.area_id_snapshot = $7)
              OR (
                  ($7::UUID IS NOT NULL OR $8::BOOL)
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = w.community_id
                            AND g.membership_id = $9
                            AND g.mode = $10
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('manage_operation', 'verify_whereabouts', 'manage_sites')
                            AND (g.operation_id IS NULL OR g.operation_id = w.operation_id)
                            AND (g.area_id IS NULL OR g.area_id = ot.area_id_snapshot)
                            AND (g.site_id IS NULL OR g.site_id = w.site_id)
                      )
                      OR (
                          $8::BOOL
                          AND EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = w.community_id
                                AND t.mode = $10
                                AND t.operation_id = w.operation_id
                                AND t.assignee_membership_id = $9
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = w.resident_id OR t.household_id = ot.household_id_snapshot)
                          )
                      )
                  )
              )
          )
          AND ($3::UUID IS NULL OR w.resident_id = $3)
          AND ($4::TEXT IS NULL OR w.kind = $4)
        ORDER BY w.observed_at DESC, w.received_at DESC, w.id DESC
        LIMIT $5
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .bind(query.resident_id)
    .bind(&query.kind)
    .bind(limit)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(&mode)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<WhereaboutsObservationDto> = rows
        .into_iter()
        .map(|r| WhereaboutsObservationDto {
            id: r.id,
            operation_id: r.operation_id,
            resident_id: r.resident_id,
            kind: r.kind,
            site_id: r.site_id,
            area_id: r.area_id,
            method: r.method,
            observer_id: r.observer_id,
            event_id: r.event_id,
            evidence_ref: r.evidence_ref,
            observed_at: format_utc(r.observed_at),
            received_at: format_utc(r.received_at),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct ShelterStayRow {
    id: Uuid,
    operation_id: Uuid,
    resident_id: Uuid,
    site_id: Uuid,
    arrival_observation_id: Uuid,
    checkout_observation_id: Option<Uuid>,
    opened_at: OffsetDateTime,
    checked_out_at: Option<OffsetDateTime>,
    conflict: bool,
}

pub async fn list_operation_stays(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Query(query): Query<StaysQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ShelterStayDto>>>), AppError> {
    let op_mode: Option<String> =
        sqlx::query_scalar("SELECT mode FROM operations WHERE community_id = $1 AND id = $2")
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&state.db)
            .await?;
    let Some(mode) = op_mode else {
        return Err(AppError::NotFound);
    };

    let has_stay_read = if member.role == "volunteer" {
        sqlx::query_scalar(
            r#"
            SELECT EXISTS(
                SELECT 1 FROM staff_grants g
                WHERE g.community_id = $1
                  AND g.membership_id = $2
                  AND g.mode = $3
                  AND g.revoked_at IS NULL
                  AND (g.expires_at IS NULL OR g.expires_at > NOW())
                  AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                  AND g.capability IN ('manage_operation', 'verify_whereabouts', 'manage_sites')
                  AND (g.operation_id IS NULL OR g.operation_id = $4)
                  AND ($5::UUID IS NULL OR g.site_id IS NULL OR g.site_id = $5)
            )
            OR EXISTS(
                SELECT 1 FROM tasks t
                WHERE t.community_id = $1
                  AND t.operation_id = $4
                  AND t.assignee_membership_id = $2
                  AND t.status NOT IN ('CANCELLED', 'REVIEWED')
            )
            "#,
        )
        .bind(member.community_id)
        .bind(member.membership_id)
        .bind(&mode)
        .bind(op_id)
        .bind(query.site_id)
        .fetch_one(&state.db)
        .await?
    } else {
        has_op_read_authority(&state, &member, &mode, op_id).await?
    };

    if !has_stay_read {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melihat data tinggal di posko.".to_string(),
        ));
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";
    let rows = sqlx::query_as::<_, ShelterStayRow>(
        r#"
        SELECT ss.id, ss.operation_id, ss.resident_id, ss.site_id,
               ss.arrival_observation_id, ss.checkout_observation_id,
               ss.opened_at, ss.checked_out_at,
               COALESCE(pos.conflict, FALSE) AS conflict
        FROM shelter_stays ss
        JOIN residents r
          ON r.community_id = ss.community_id AND r.id = ss.resident_id
        JOIN households h
          ON h.community_id = r.community_id AND h.id = r.household_id
        LEFT JOIN person_operation_state pos
          ON pos.operation_id = ss.operation_id AND pos.resident_id = ss.resident_id
        WHERE ss.community_id = $1
          AND ss.operation_id = $2
          AND ($3::BOOL IS NOT TRUE OR ss.checked_out_at IS NULL)
          AND ($4::UUID IS NULL OR ss.site_id = $4)
          AND (
              $6::BOOL
              OR ($7::UUID IS NOT NULL AND h.area_id = $7)
              OR (
                  $8::BOOL
                  AND (
                      EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = ss.community_id
                            AND g.membership_id = $9
                            AND g.mode = $10
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('manage_sites', 'verify_whereabouts', 'manage_operation')
                            AND (g.operation_id IS NULL OR g.operation_id = ss.operation_id)
                            AND (g.site_id IS NULL OR g.site_id = ss.site_id)
                            AND (g.area_id IS NULL OR g.area_id = h.area_id)
                      )
                      OR EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = ss.community_id
                            AND t.operation_id = ss.operation_id
                            AND t.assignee_membership_id = $9
                            AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                            AND (t.resident_id = ss.resident_id OR t.household_id = r.household_id)
                      )
                  )
              )
          )
        ORDER BY ss.opened_at DESC, ss.id DESC
        LIMIT $5
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .bind(query.active_only.unwrap_or(false))
    .bind(query.site_id)
    .bind(limit)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(&mode)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<ShelterStayDto> = rows
        .into_iter()
        .map(|r| ShelterStayDto {
            id: r.id,
            operation_id: r.operation_id,
            resident_id: r.resident_id,
            site_id: r.site_id,
            arrival_observation_id: r.arrival_observation_id,
            checkout_observation_id: r.checkout_observation_id,
            opened_at: format_utc(r.opened_at),
            checked_out_at: r.checked_out_at.map(format_utc),
            conflict: r.conflict,
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct VisitorRow {
    id: Uuid,
    community_id: Uuid,
    operation_id: Option<Uuid>,
    journal_id: Option<Uuid>,
    site_id: Uuid,
    minimal_label: String,
    observation_code: String,
    observer_id: Uuid,
    event_id: Option<Uuid>,
    observed_at: OffsetDateTime,
    status: String,
}

pub async fn list_visitors(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListVisitorsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<VisitorDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Daftar tamu/pendatang tidak tercatat hanya untuk petugas berwenang.".to_string(),
        ));
    }

    let mode = parse_cycle_mode(query.mode.as_deref())?;
    if !has_any_visitor_endpoint_scope(&state.db, &member, mode).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak memiliki grant posko/operasi untuk melihat daftar tamu.".to_string(),
        ));
    }

    if let Some(st) = query.status.as_deref() {
        if !matches!(st, "UNMATCHED" | "MATCHED" | "NO_MATCH") {
            return Err(AppError::InvalidInput(
                "status tamu harus UNMATCHED, MATCHED, atau NO_MATCH.".to_string(),
            ));
        }
    }
    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";
    let limit_i64 = query.limit.unwrap_or(50).clamp(1, 100);

    let rows = sqlx::query_as::<_, VisitorRow>(
        r#"
        SELECT v.id, v.community_id, v.operation_id, v.journal_id, v.site_id,
               v.minimal_label, v.observation_code, v.observer_id, v.event_id,
               v.observed_at, v.status
        FROM visitors v
        LEFT JOIN operations op ON op.community_id = v.community_id AND op.id = v.operation_id
        LEFT JOIN contingency_journals cj ON cj.community_id = v.community_id AND cj.id = v.journal_id
        WHERE v.community_id = $1
          AND COALESCE(op.mode, cj.mode) = $2
          AND ($3::UUID IS NULL OR v.operation_id = $3)
          AND ($4::UUID IS NULL OR v.site_id = $4)
          AND ($5::TEXT IS NULL OR v.status = $5)
          AND (
              $6::BOOL
              OR v.observer_id = $10
              OR (
                  $7::UUID IS NOT NULL
                  AND (
                      EXISTS (
                          SELECT 1 FROM shelter_stays ss
                          JOIN operations ss_op
                            ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                          JOIN operation_targets ot
                            ON ot.community_id = ss.community_id
                           AND ot.operation_id = ss.operation_id
                           AND ot.resident_id = ss.resident_id
                          WHERE ss.community_id = v.community_id
                            AND ss.site_id = v.site_id
                            AND ss_op.mode = $2
                            AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                            AND ot.area_id_snapshot = $7
                            AND ot.excluded_at IS NULL
                      )
                      OR (
                          v.operation_id IS NOT NULL
                          AND EXISTS (
                              SELECT 1 FROM operation_targets ot
                              WHERE ot.community_id = v.community_id
                                AND ot.operation_id = v.operation_id
                                AND ot.area_id_snapshot = $7
                                AND ot.excluded_at IS NULL
                          )
                          AND NOT EXISTS (
                              SELECT 1 FROM operation_targets ot2
                              WHERE ot2.community_id = v.community_id
                                AND ot2.operation_id = v.operation_id
                                AND ot2.area_id_snapshot <> $7
                                AND ot2.excluded_at IS NULL
                          )
                      )
                  )
              )
              OR (
                  ($7::UUID IS NOT NULL OR $8::BOOL)
                  AND EXISTS (
                      SELECT 1 FROM staff_grants g
                      WHERE g.community_id = v.community_id
                        AND g.membership_id = $9
                        AND g.mode = $2
                        AND g.revoked_at IS NULL
                        AND (g.expires_at IS NULL OR g.expires_at > NOW())
                        AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                        AND g.capability IN (
                            'verify_whereabouts',
                            'contingency_record',
                            'manage_operation',
                            'review_conflict',
                            'manage_sites'
                        )
                        AND (g.operation_id IS NULL OR g.operation_id = v.operation_id)
                        AND (g.site_id IS NULL OR g.site_id = v.site_id)
                        AND (
                            g.area_id IS NULL
                            OR EXISTS (
                                SELECT 1 FROM shelter_stays ss
                                JOIN operations ss_op
                                  ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                                JOIN operation_targets ot
                                  ON ot.community_id = ss.community_id
                                 AND ot.operation_id = ss.operation_id
                                 AND ot.resident_id = ss.resident_id
                                WHERE ss.community_id = v.community_id
                                  AND ss.site_id = v.site_id
                                  AND ss_op.mode = $2
                                  AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                  AND ot.area_id_snapshot = g.area_id
                                  AND ot.excluded_at IS NULL
                            )
                            OR (
                                v.operation_id IS NOT NULL
                                AND EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    WHERE ot.community_id = v.community_id
                                      AND ot.operation_id = v.operation_id
                                      AND ot.area_id_snapshot = g.area_id
                                      AND ot.excluded_at IS NULL
                                )
                                AND NOT EXISTS (
                                    SELECT 1 FROM operation_targets ot2
                                    WHERE ot2.community_id = v.community_id
                                      AND ot2.operation_id = v.operation_id
                                      AND ot2.area_id_snapshot <> g.area_id
                                      AND ot2.excluded_at IS NULL
                                )
                            )
                        )
                  )
              )
          )
        ORDER BY v.observed_at DESC, v.id DESC
        LIMIT $11
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(query.operation_id)
    .bind(query.site_id)
    .bind(&query.status)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(member.account_id)
    .bind(limit_i64)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<VisitorDto> = rows
        .into_iter()
        .map(|r| VisitorDto {
            id: r.id,
            community_id: r.community_id,
            operation_id: r.operation_id,
            journal_id: r.journal_id,
            site_id: r.site_id,
            minimal_label: r.minimal_label,
            observation_code: r.observation_code,
            observer_id: r.observer_id,
            event_id: r.event_id,
            observed_at: format_utc(r.observed_at),
            status: r.status,
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn match_visitor(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(visitor_id): Path<Uuid>,
    Json(req): Json<MatchVisitorRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<VisitorMatchDto>>), AppError> {
    if !matches!(req.decision.as_str(), "MATCH" | "NO_MATCH") {
        return Err(AppError::InvalidInput(
            "decision harus 'MATCH' atau 'NO_MATCH'.".to_string(),
        ));
    }
    if req.decision == "MATCH" && req.resident_id.is_none() {
        return Err(AppError::InvalidInput(
            "resident_id wajib diisi ketika decision = 'MATCH'.".to_string(),
        ));
    }
    let amend = req.amend_into_operation.unwrap_or(false);
    if req.decision == "NO_MATCH" && (req.resident_id.is_some() || amend) {
        return Err(AppError::InvalidInput(
            "NO_MATCH tidak dapat menyertakan warga atau menambah target operasi.".to_string(),
        ));
    }
    if amend && req.expected_operation_version.is_none() {
        return Err(AppError::InvalidInput(
            "expected_operation_version wajib diisi saat menambah target operasi.".to_string(),
        ));
    }
    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason wajib diisi (1-240 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let visitor = sqlx::query_as::<_, VisitorRow>(
        r#"
        SELECT id, community_id, operation_id, journal_id, site_id, minimal_label,
               observation_code, observer_id, event_id, observed_at, status
        FROM visitors
        WHERE community_id = $1 AND id = $2
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(visitor_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if let Some(exp_ver) = req.expected_operation_version {
        if exp_ver < 1 {
            return Err(AppError::InvalidInput(
                "expected_operation_version minimal 1.".to_string(),
            ));
        }
    }

    let op_mode: Option<String> = match visitor.operation_id {
        Some(op_id) => Some(
            sqlx::query_scalar::<_, String>(
                "SELECT mode FROM operations WHERE community_id = $1 AND id = $2",
            )
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| {
                AppError::Forbidden(
                    "FORBIDDEN",
                    "Operasi konteks tamu tidak ditemukan.".to_string(),
                )
            })?,
        ),
        None => None,
    };
    let journal_mode: Option<String> = match visitor.journal_id {
        Some(journal_id) => Some(
            sqlx::query_scalar::<_, String>(
                "SELECT mode FROM contingency_journals WHERE community_id = $1 AND id = $2",
            )
            .bind(member.community_id)
            .bind(journal_id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| {
                AppError::Forbidden(
                    "FORBIDDEN",
                    "Jurnal kontingensi konteks tamu tidak ditemukan.".to_string(),
                )
            })?,
        ),
        None => None,
    };

    let change_mode = match (op_mode, journal_mode) {
        (Some(om), Some(jm)) if om == jm => om,
        (Some(_), Some(_)) => {
            return Err(AppError::InvalidInput(
                "Mode operasi dan jurnal kontingensi pada tamu tidak konsisten.".to_string(),
            ));
        }
        (Some(m), None) | (None, Some(m)) => m,
        (None, None) => {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Mode konteks tamu tidak dapat ditentukan.".to_string(),
            ));
        }
    };
    if !matches!(change_mode.as_str(), "operational" | "drill") {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Mode konteks tamu tidak valid.".to_string(),
        ));
    }

    if !crate::api::scope::can_read_visitor(&mut *tx, &member, &change_mode, visitor.id).await?
        || !crate::api::scope::can_review_visitor(
            &mut *tx,
            &member,
            &change_mode,
            visitor.id,
            req.resident_id,
            amend,
        )
        .await?
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang memverifikasi kecocokan tamu/pendatang ini.".to_string(),
        ));
    }

    if visitor.status != "UNMATCHED" {
        return Err(AppError::Conflict(
            "VISITOR_ALREADY_DECIDED",
            format!("Tamu sudah diproses dengan status '{}'.", visitor.status),
        ));
    }

    let mut target_amendment_id = None;

    if let Some(res_id) = req.resident_id {
        let res_active: Option<bool> = sqlx::query_scalar(
            r#"
            SELECT (r.active AND h.active)
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            WHERE r.community_id = $1 AND r.id = $2
            "#,
        )
        .bind(member.community_id)
        .bind(res_id)
        .fetch_optional(&mut *tx)
        .await?;

        let Some(is_active) = res_active else {
            return Err(AppError::NotFound);
        };

        // Only amend into operation_targets when explicitly requested (amend_into_operation=true),
        // which strictly requires `manage_operation` (not merely `review_conflict`) and reuses
        // `apply_operation_target_amendment_tx` so CLOSED checks, version increments, and change
        // events (`operation` + `person_operation_state`) are never bypassed.
        if amend {
            let Some(op_id) = visitor.operation_id else {
                return Err(AppError::InvalidInput(
                    "Tamu dari jurnal kontingensi yang belum dipetakan ke operasi tidak dapat langsung ditambahkan ke target operasi."
                        .to_string(),
                ));
            };
            let applied = apply_operation_target_amendment_tx(
                &mut tx,
                &member,
                TargetAmendmentParams {
                    op_id,
                    expected_version: req.expected_operation_version,
                    action: "ADD",
                    resident_id: res_id,
                    reason,
                    context_site_id: Some(visitor.site_id),
                    strict_already_active: false,
                },
            )
            .await?;
            target_amendment_id = applied.amendment_id;
        } else if req.decision == "MATCH" && !is_active {
            return Err(AppError::InvalidInput(
                "Warga yang sudah tidak aktif tidak dapat dicocokkan.".to_string(),
            ));
        }
    }

    let new_status = if req.decision == "MATCH" {
        "MATCHED"
    } else {
        "NO_MATCH"
    };
    sqlx::query("UPDATE visitors SET status = $2 WHERE id = $1")
        .bind(visitor.id)
        .bind(new_status)
        .execute(&mut *tx)
        .await?;

    let match_id = Uuid::new_v4();
    let now = OffsetDateTime::now_utc();
    sqlx::query(
        r#"
        INSERT INTO visitor_matches (id, visitor_id, resident_id, decision, reason, reviewer_id, target_amendment_id, decided_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
        "#,
    )
    .bind(match_id)
    .bind(visitor.id)
    .bind(req.resident_id)
    .bind(&req.decision)
    .bind(reason)
    .bind(member.account_id)
    .bind(target_amendment_id)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &change_mode,
            entity_kind: "visitor",
            entity_id: visitor.id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: None,
            scope_operation_id: visitor.operation_id,
            scope_site_id: Some(visitor.site_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'visitor.match', 'visitor', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(visitor.id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, &change_mode, seq, "visitor", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            VisitorMatchDto {
                id: match_id,
                visitor_id: visitor.id,
                status: new_status.to_string(),
                decision: req.decision,
                resident_id: req.resident_id,
                target_amendment_id,
                reason: reason.to_string(),
                decided_at: format_utc(now),
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn get_operational_map(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<OperationalMapQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationalMapData>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Peta operasional hanya untuk petugas berwenang; gunakan endpoint publik.".to_string(),
        ));
    }

    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let mut conn = state.db.acquire().await?;
    let requested_op_id = query.operation_id;
    let active_op_id = match requested_op_id {
        Some(id) => {
            let exists: bool = sqlx::query_scalar(
                "SELECT EXISTS(SELECT 1 FROM operations WHERE community_id = $1 AND mode = $2 AND id = $3)",
            )
            .bind(member.community_id)
            .bind(mode)
            .bind(id)
            .fetch_one(&mut *conn)
            .await?;
            if !exists {
                return Err(AppError::NotFound);
            }
            if !can_read_operation(&mut *conn, &member, mode, id).await? {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Tidak berwenang melihat peta operasional untuk operasi ini.".to_string(),
                ));
            }
            Some(id)
        }
        None => {
            let candidates: Vec<Uuid> = sqlx::query_scalar(
                r#"
                SELECT id
                FROM operations
                WHERE community_id = $1
                  AND mode = $2
                  AND status = 'OPEN'
                ORDER BY opened_at DESC NULLS LAST, created_at DESC, id ASC
                "#,
            )
            .bind(member.community_id)
            .bind(mode)
            .fetch_all(&mut *conn)
            .await?;
            let mut matched = None;
            for cid in candidates {
                if can_read_operation(&mut *conn, &member, mode, cid).await? {
                    matched = Some(cid);
                    break;
                }
            }
            matched
        }
    };

    if !has_operational_map_authority(&mut *conn, &member, mode, requested_op_id).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak memiliki otoritas atau grant aktif untuk melihat peta operasional.".to_string(),
        ));
    }

    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let area_aggregates = if let Some(op_id) = active_op_id {
        sqlx::query_as::<_, MapAreaAggregateDto>(
            r#"
            SELECT
                a.id AS area_id,
                a.label AS area_label,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL)::BIGINT AS total_targets,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_SHELTER')::BIGINT AS verified_shelter,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_ASSEMBLY')::BIGINT AS verified_assembly,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status IN ('VERIFIED_DEPARTED', 'VERIFIED_ELSEWHERE', 'VERIFIED_CHECKED_OUT', 'VERIFIED_RETURNED'))::BIGINT AS verified_other,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status LIKE 'REPORTED_%')::BIGINT AS reported_unverified,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND COALESCE(pos.status, 'UNKNOWN') = 'UNKNOWN')::BIGINT AS unknown,
                COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = TRUE)::BIGINT AS conflicts
            FROM operation_targets ot
            JOIN areas a ON a.community_id = ot.community_id AND a.id = ot.area_id_snapshot
            LEFT JOIN person_operation_state pos
              ON pos.operation_id = ot.operation_id AND pos.resident_id = ot.resident_id
            WHERE ot.community_id = $1
              AND ot.operation_id = $2
              AND (
                  $3::BOOL
                  OR ($4::UUID IS NOT NULL AND ot.area_id_snapshot = $4)
                  OR (
                      $5::BOOL
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = ot.community_id
                                AND g.membership_id = $6
                                AND g.mode = $7
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN (
                                    'manage_operation',
                                    'verify_whereabouts',
                                    'manage_sites',
                                    'contingency_record',
                                    'review_priority',
                                    'manage_recovery'
                                )
                                AND (g.operation_id IS NULL OR g.operation_id = ot.operation_id)
                                AND (
                                    (g.area_id IS NULL AND g.site_id IS NULL AND g.operation_id = ot.operation_id)
                                    OR (g.area_id IS NOT NULL AND g.area_id = ot.area_id_snapshot AND g.site_id IS NULL)
                                    OR (
                                        g.site_id IS NOT NULL
                                        AND (g.area_id IS NULL OR g.area_id = ot.area_id_snapshot)
                                        AND EXISTS (
                                            SELECT 1 FROM shelter_stays ss
                                            WHERE ss.community_id = ot.community_id
                                              AND ss.operation_id = ot.operation_id
                                              AND ss.resident_id = ot.resident_id
                                              AND ss.site_id = g.site_id
                                        )
                                    )
                                )
                          )
                          OR EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = ot.community_id
                                AND t.mode = $7
                                AND t.operation_id = ot.operation_id
                                AND t.assignee_membership_id = $6
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                AND (t.resident_id = ot.resident_id OR t.household_id = ot.household_id_snapshot)
                          )
                      )
                  )
              )
            GROUP BY a.id, a.label
            ORDER BY a.label ASC
            "#,
        )
        .bind(member.community_id)
        .bind(op_id)
        .bind(is_desa_coord)
        .bind(rt_area_id)
        .bind(is_volunteer)
        .bind(member.membership_id)
        .bind(mode)
        .fetch_all(&mut *conn)
        .await?
    } else {
        Vec::new()
    };

    let candidate_sites = sqlx::query_as::<_, MapSiteMetaRow>(
        r#"
        SELECT
            s.id AS site_id,
            s.label,
            s.kind,
            s.state,
            s.latitude AS lat,
            s.longitude AS lon,
            s.coords_verified,
            s.capacity
        FROM sites s
        WHERE s.community_id = $1
        ORDER BY s.label ASC, s.id ASC
        "#,
    )
    .bind(member.community_id)
    .fetch_all(&mut *conn)
    .await?;

    let mut sites = Vec::with_capacity(candidate_sites.len());
    for site in candidate_sites {
        let visible = match active_op_id {
            Some(op_id) => {
                can_read_site_in_op(&mut *conn, &member, mode, site.site_id, Some(op_id), false)
                    .await?
            }
            None => can_read_site(&mut *conn, &member, mode, site.site_id, false).await?,
        };
        if !visible {
            continue;
        }
        // When no accessible OPEN operation exists (`active_op_id == None`), never fall back to
        // mode-wide cross-operation occupancy/visitor aggregates.
        let (verified_occupancy, unlisted_visitors_count) = match active_op_id {
            Some(op_id) => {
                let metrics = compute_scoped_site_occupancy(
                    &mut conn,
                    &member,
                    mode,
                    site.site_id,
                    Some(op_id),
                )
                .await?;
                (metrics.verified_occupancy, metrics.unlisted_visitors_count)
            }
            None => (0, 0),
        };
        sites.push(MapSiteMarkerDto {
            site_id: site.site_id,
            label: site.label,
            kind: site.kind,
            state: site.state,
            lat: site.lat,
            lon: site.lon,
            coords_verified: site.coords_verified,
            capacity: site.capacity,
            verified_occupancy,
            unlisted_visitors_count,
        });
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            OperationalMapData {
                mode: mode.to_string(),
                operation_id: active_op_id,
                as_of: format_utc(OffsetDateTime::now_utc()),
                area_aggregates,
                sites,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
