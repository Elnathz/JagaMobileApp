use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{
            append_community_change_tx, append_inbox_item_tx, format_utc, parse_cycle_mode,
            ChangeLogEntry, InboxItemInput,
        },
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Deserialize, Default)]
pub struct HelpRequestsQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct HelpRequestRow {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub subject_kind: String,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub category: String,
    pub status: String,
    pub version: i64,
    pub created_by: Uuid,
    pub close_reason: Option<String>,
    pub resolved_by: Option<Uuid>,
    pub created_at: OffsetDateTime,
    pub updated_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct HelpRequestDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub subject_kind: String,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub category: String,
    pub status: String,
    pub version: i64,
    pub created_by: Uuid,
    pub close_reason: Option<String>,
    pub resolved_by: Option<Uuid>,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Deserialize)]
pub struct ResolveHelpRequest {
    pub expected_version: i64,
    pub status: Option<String>,
    pub reason: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct TasksQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub assignee_only: Option<bool>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct TaskRow {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub kind: String,
    pub request_id: Option<Uuid>,
    pub subject_kind: String,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub assignee_membership_id: Uuid,
    pub status: String,
    pub outcome: Option<String>,
    pub version: i64,
    pub created_by: Uuid,
    pub created_at: OffsetDateTime,
    pub updated_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct TaskDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub kind: String,
    pub request_id: Option<Uuid>,
    pub subject_kind: String,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub assignee_membership_id: Uuid,
    pub status: String,
    pub outcome: Option<String>,
    pub version: i64,
    pub created_by: Uuid,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Deserialize)]
pub struct CreateTaskRequest {
    pub mode: Option<String>,
    pub kind: String,
    pub request_id: Option<Uuid>,
    pub subject_kind: String,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub assignee_membership_id: Uuid,
}

#[derive(Debug, Deserialize)]
pub struct ReviewTaskRequest {
    pub expected_version: i64,
    pub resolve_request: Option<bool>,
    pub reason: Option<String>,
}

fn to_help_dto(r: HelpRequestRow) -> HelpRequestDto {
    HelpRequestDto {
        id: r.id,
        community_id: r.community_id,
        mode: r.mode,
        subject_kind: r.subject_kind,
        household_id: r.household_id,
        resident_id: r.resident_id,
        cycle_id: r.cycle_id,
        operation_id: r.operation_id,
        category: r.category,
        status: r.status,
        version: r.version,
        created_by: r.created_by,
        close_reason: r.close_reason,
        resolved_by: r.resolved_by,
        created_at: format_utc(r.created_at),
        updated_at: format_utc(r.updated_at),
    }
}

fn to_task_dto(t: TaskRow) -> TaskDto {
    TaskDto {
        id: t.id,
        community_id: t.community_id,
        mode: t.mode,
        kind: t.kind,
        request_id: t.request_id,
        subject_kind: t.subject_kind,
        household_id: t.household_id,
        resident_id: t.resident_id,
        cycle_id: t.cycle_id,
        operation_id: t.operation_id,
        assignee_membership_id: t.assignee_membership_id,
        status: t.status,
        outcome: t.outcome,
        version: t.version,
        created_by: t.created_by,
        created_at: format_utc(t.created_at),
        updated_at: format_utc(t.updated_at),
    }
}

pub async fn list_help_requests(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<HelpRequestsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<HelpRequestDto>>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let status_filter = query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let rows = sqlx::query_as::<_, HelpRequestRow>(
        r#"
        SELECT
            hr.id, hr.community_id, hr.mode, hr.subject_kind, hr.household_id, hr.resident_id,
            hr.cycle_id, hr.operation_id, hr.category, hr.status, hr.version, hr.created_by,
            hr.close_reason, hr.resolved_by, hr.created_at, hr.updated_at
        FROM help_requests hr
        LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
        LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE hr.community_id = $1
          AND hr.mode = $2
          AND ($3::TEXT IS NULL OR hr.status = $3)
          AND (
              (
                  $4 = 'coordinator'
                  AND ($5::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $5)
              )
              OR (
                  $4 = 'volunteer'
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
                            AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority')
                            AND ($5::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $5)
                            AND (g.area_id IS NULL OR g.area_id = COALESCE(h.area_id, h_res.area_id))
                            AND g.site_id IS NULL
                            AND (g.operation_id IS NULL OR g.operation_id = hr.operation_id)
                      )
                  )
              )
              OR (
                  $4 = 'resident'
                  AND (
                      COALESCE(hr.household_id, r.household_id) = $6
                      OR EXISTS (
                          SELECT 1 FROM account_subjects asub
                          WHERE asub.community_id = $1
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
        ORDER BY hr.created_at DESC
        LIMIT $8
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(status_filter)
    .bind(&member.role)
    .bind(member.area_id)
    .bind(member.household_id)
    .bind(member.membership_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<HelpRequestDto> = rows.into_iter().map(to_help_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn resolve_help_request(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(request_id): Path<Uuid>,
    Json(req): Json<ResolveHelpRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<HelpRequestDto>>), AppError> {
    member.require_coordinator()?;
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
    let target_status = match req.status.as_deref().map(str::trim) {
        None | Some("RESOLVED") => "RESOLVED",
        Some("CANCELLED") => "CANCELLED",
        Some(_) => {
            return Err(AppError::InvalidInput(
                "status harus 'RESOLVED' atau 'CANCELLED'.".to_string(),
            ));
        }
    };

    let mut tx = state.db.begin().await?;
    let existing = sqlx::query_as::<_, HelpRequestRow>(
        r#"
        SELECT
            id, community_id, mode, subject_kind, household_id, resident_id,
            cycle_id, operation_id, category, status, version, created_by,
            close_reason, resolved_by, created_at, updated_at
        FROM help_requests
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(request_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(hr) = existing else {
        return Err(AppError::NotFound);
    };

    let area_opt: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT COALESCE(h.area_id, h_res.area_id)
        FROM help_requests hr
        LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
        LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE hr.id = $1
        "#,
    )
    .bind(request_id)
    .fetch_one(&mut *tx)
    .await?;

    if !member.can_manage_area(area_opt) {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak memiliki akses wilayah untuk permintaan bantuan ini.".to_string(),
        ));
    }
    if hr.status == "RESOLVED" || hr.status == "CANCELLED" {
        return Err(AppError::Conflict(
            "REQUEST_ALREADY_CLOSED",
            "Permintaan bantuan sudah ditutup.".to_string(),
        ));
    }
    if hr.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            format!(
                "Versi permintaan saat ini {}, bukan {}.",
                hr.version, req.expected_version
            ),
        ));
    }

    let updated = sqlx::query_as::<_, HelpRequestRow>(
        r#"
        UPDATE help_requests
        SET status = $2, version = version + 1, close_reason = $3, resolved_by = $4, updated_at = NOW()
        WHERE id = $1
        RETURNING
            id, community_id, mode, subject_kind, household_id, resident_id,
            cycle_id, operation_id, category, status, version, created_by,
            close_reason, resolved_by, created_at, updated_at
        "#,
    )
    .bind(request_id)
    .bind(target_status)
    .bind(reason)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await?;

    let _seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &updated.mode,
            entity_kind: "help_request",
            entity_id: updated.id,
            op: "upsert",
            entity_version: Some(updated.version),
            scope_area_id: area_opt,
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'help_request.resolve', 'help_request', $4, $5, $6)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(updated.id)
    .bind(reason)
    .bind(target_status)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            to_help_dto(updated),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn list_tasks(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<TasksQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<TaskDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Warga tidak memiliki akses daftar tugas lapangan.".to_string(),
        ));
    }
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let status_filter = query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    if member.role == "volunteer" && query.assignee_only == Some(false) {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Relawan hanya dapat melihat daftar tugas yang ditugaskan kepada dirinya.".to_string(),
        ));
    }
    let assignee_only = if member.role == "volunteer" {
        true
    } else {
        query.assignee_only.unwrap_or(false)
    };

    let rows = sqlx::query_as::<_, TaskRow>(
        r#"
        SELECT
            t.id, t.community_id, t.mode, t.kind, t.request_id, t.subject_kind,
            t.household_id, t.resident_id, t.cycle_id, t.operation_id,
            t.assignee_membership_id, t.status, t.outcome, t.version,
            t.created_by, t.created_at, t.updated_at
        FROM tasks t
        LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
        LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE t.community_id = $1
          AND t.mode = $2
          AND ($3::TEXT IS NULL OR t.status = $3)
          AND (NOT $4 OR t.assignee_membership_id = $5)
          AND ($6::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $6)
        ORDER BY t.created_at DESC
        LIMIT $7
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(status_filter)
    .bind(assignee_only)
    .bind(member.membership_id)
    .bind(member.area_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<TaskDto> = rows.into_iter().map(to_task_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_task(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateTaskRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<TaskDto>>), AppError> {
    member.require_coordinator()?;
    let mode = parse_cycle_mode(req.mode.as_deref())?;

    if !matches!(
        req.kind.as_str(),
        "ASSISTANCE" | "OUTREACH" | "EVAC_SUPPORT"
    ) {
        return Err(AppError::InvalidInput(
            "kind harus 'ASSISTANCE', 'OUTREACH', atau 'EVAC_SUPPORT'.".to_string(),
        ));
    }
    if req.kind == "ASSISTANCE" && req.request_id.is_none() {
        return Err(AppError::InvalidInput(
            "Tugas ASSISTANCE wajib menyertakan request_id.".to_string(),
        ));
    }
    if req.kind != "ASSISTANCE" && req.request_id.is_some() {
        return Err(AppError::InvalidInput(
            "request_id hanya boleh diisi untuk tugas ASSISTANCE.".to_string(),
        ));
    }
    if !matches!(req.subject_kind.as_str(), "household" | "resident") {
        return Err(AppError::InvalidInput(
            "subject_kind harus 'household' atau 'resident'.".to_string(),
        ));
    }
    if req.subject_kind == "household" && req.household_id.is_none() {
        return Err(AppError::InvalidInput(
            "household_id wajib diisi untuk subject_kind 'household'.".to_string(),
        ));
    }
    if req.subject_kind == "resident" && req.resident_id.is_none() {
        return Err(AppError::InvalidInput(
            "resident_id wajib diisi untuk subject_kind 'resident'.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let assignee_meta: Option<(String, Option<Uuid>)> = sqlx::query_as(
        r#"
        SELECT role, area_id
        FROM memberships
        WHERE id = $1 AND community_id = $2 AND active = TRUE
        "#,
    )
    .bind(req.assignee_membership_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((assignee_role, assignee_area_id)) = assignee_meta else {
        return Err(AppError::InvalidInput(
            "assignee_membership_id tidak aktif pada komunitas ini.".to_string(),
        ));
    };
    if assignee_role == "resident" {
        return Err(AppError::InvalidInput(
            "Tugas lapangan tidak dapat diberikan ke akun warga.".to_string(),
        ));
    }
    if member.is_rt_coordinator()
        && assignee_area_id.is_some()
        && assignee_area_id != member.area_id
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Koordinator RT tidak dapat menugaskan staf dari wilayah lain.".to_string(),
        ));
    }

    if let Some(cycle_id) = req.cycle_id {
        let cycle_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM info_cycles WHERE id = $1 AND community_id = $2 AND mode = $3)",
        )
        .bind(cycle_id)
        .bind(member.community_id)
        .bind(mode)
        .fetch_one(&mut *tx)
        .await?;
        if !cycle_ok {
            return Err(AppError::NotFound);
        }
    }
    if let Some(op_id) = req.operation_id {
        let op_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3)",
        )
        .bind(op_id)
        .bind(member.community_id)
        .bind(mode)
        .fetch_one(&mut *tx)
        .await?;
        if !op_ok {
            return Err(AppError::NotFound);
        }
    }

    let (resolved_hh_id, subject_area): (Option<Uuid>, Option<Uuid>) =
        if let Some(res_id) = req.resident_id {
            let row: Option<(Uuid, Uuid)> = sqlx::query_as(
                r#"
            SELECT r.household_id, h.area_id
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            WHERE r.id = $1 AND r.community_id = $2
            "#,
            )
            .bind(res_id)
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;
            match row {
                Some((res_hh, area)) => {
                    if let Some(hh_id) = req.household_id {
                        if hh_id != res_hh {
                            return Err(AppError::InvalidInput(
                                "household_id tidak sesuai dengan resident_id.".to_string(),
                            ));
                        }
                    }
                    (req.household_id.or(Some(res_hh)), Some(area))
                }
                None => (req.household_id, None),
            }
        } else if let Some(hh_id) = req.household_id {
            let area: Option<Uuid> = sqlx::query_scalar(
                "SELECT area_id FROM households WHERE id = $1 AND community_id = $2",
            )
            .bind(hh_id)
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;
            (Some(hh_id), area)
        } else {
            (None, None)
        };

    let Some(area_id) = subject_area else {
        return Err(AppError::NotFound);
    };
    if !member.can_manage_area(Some(area_id)) {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak dapat menugaskan tugas di luar wilayah wewenang.".to_string(),
        ));
    }

    let effective_hh_id = if req.subject_kind == "household" {
        resolved_hh_id
    } else {
        req.household_id
    };

    #[derive(sqlx::FromRow)]
    struct HelpRequestTargetRow {
        status: String,
        subject_kind: String,
        household_id: Option<Uuid>,
        resident_id: Option<Uuid>,
        cycle_id: Option<Uuid>,
        operation_id: Option<Uuid>,
    }

    let (effective_cycle_id, effective_op_id) = if let Some(req_id) = req.request_id {
        let hr_row = sqlx::query_as::<_, HelpRequestTargetRow>(
            "SELECT status, subject_kind, household_id, resident_id, cycle_id, operation_id FROM help_requests WHERE id = $1 AND community_id = $2 AND mode = $3 FOR UPDATE",
        )
        .bind(req_id)
        .bind(member.community_id)
        .bind(mode)
        .fetch_optional(&mut *tx)
        .await?;

        let Some(hr) = hr_row else {
            return Err(AppError::NotFound);
        };
        if hr.status == "RESOLVED" || hr.status == "CANCELLED" {
            return Err(AppError::Conflict(
                "REQUEST_ALREADY_CLOSED",
                "Permintaan bantuan sudah ditutup.".to_string(),
            ));
        }
        let target_mismatch = hr.subject_kind != req.subject_kind
            || hr.resident_id != req.resident_id
            || if hr.subject_kind == "household" {
                hr.household_id != resolved_hh_id
            } else {
                hr.household_id.is_some() && hr.household_id != effective_hh_id
            }
            || (req.cycle_id.is_some() && hr.cycle_id != req.cycle_id)
            || (req.operation_id.is_some() && hr.operation_id != req.operation_id);
        if target_mismatch {
            return Err(AppError::InvalidInput(
                "Sasaran atau konteks tugas tidak cocok dengan help_request terkait.".to_string(),
            ));
        }
        if hr.status == "OPEN" {
            let new_hr_ver: i64 = sqlx::query_scalar(
                "UPDATE help_requests SET status = 'ASSIGNED', version = version + 1, updated_at = NOW() WHERE id = $1 RETURNING version",
            )
            .bind(req_id)
            .fetch_one(&mut *tx)
            .await?;

            append_community_change_tx(
                &mut tx,
                ChangeLogEntry {
                    community_id: member.community_id,
                    mode,
                    entity_kind: "help_request",
                    entity_id: req_id,
                    op: "upsert",
                    entity_version: Some(new_hr_ver),
                    scope_area_id: Some(area_id),
                },
            )
            .await?;
        }
        (
            req.cycle_id.or(hr.cycle_id),
            req.operation_id.or(hr.operation_id),
        )
    } else {
        (req.cycle_id, req.operation_id)
    };

    let task_id = Uuid::new_v4();
    let task = sqlx::query_as::<_, TaskRow>(
        r#"
        INSERT INTO tasks (
            id, community_id, mode, kind, request_id, subject_kind,
            household_id, resident_id, cycle_id, operation_id,
            assignee_membership_id, status, version, created_by
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 'ASSIGNED', 1, $12)
        RETURNING
            id, community_id, mode, kind, request_id, subject_kind,
            household_id, resident_id, cycle_id, operation_id,
            assignee_membership_id, status, outcome, version,
            created_by, created_at, updated_at
        "#,
    )
    .bind(task_id)
    .bind(member.community_id)
    .bind(mode)
    .bind(&req.kind)
    .bind(req.request_id)
    .bind(&req.subject_kind)
    .bind(effective_hh_id)
    .bind(req.resident_id)
    .bind(effective_cycle_id)
    .bind(effective_op_id)
    .bind(req.assignee_membership_id)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await
    .map_err(|err| {
        if let sqlx::Error::Database(ref db_err) = err {
            if db_err.code().as_deref() == Some("23505") {
                return AppError::Conflict(
                    "TASK_ALREADY_ACTIVE",
                    "Sudah ada tugas aktif untuk permintaan/sasaran ini.".to_string(),
                );
            }
        }
        AppError::Internal(err)
    })?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode,
            entity_kind: "task",
            entity_id: task.id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(area_id),
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode,
            kind: "assignment",
            audience_role: None,
            audience_membership_id: Some(req.assignee_membership_id),
            audience_area_id: Some(area_id),
            ref_entity_kind: "task",
            ref_entity_id: task.id,
            change_seq: Some(seq),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'task.create', 'task', $4, 'created')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(task.id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            to_task_dto(task),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn review_task(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(task_id): Path<Uuid>,
    Json(req): Json<ReviewTaskRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<TaskDto>>), AppError> {
    member.require_coordinator()?;
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    let review_reason = req
        .reason
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    if let Some(r) = review_reason {
        if r.chars().count() > 240 {
            return Err(AppError::InvalidInput(
                "reason maksimal 240 karakter.".to_string(),
            ));
        }
    }

    let mut tx = state.db.begin().await?;
    let existing = sqlx::query_as::<_, TaskRow>(
        r#"
        SELECT
            id, community_id, mode, kind, request_id, subject_kind,
            household_id, resident_id, cycle_id, operation_id,
            assignee_membership_id, status, outcome, version,
            created_by, created_at, updated_at
        FROM tasks
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(task_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(task) = existing else {
        return Err(AppError::NotFound);
    };

    let task_area_opt: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT COALESCE(h.area_id, h_res.area_id)
        FROM tasks t
        LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
        LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE t.id = $1
        "#,
    )
    .bind(task_id)
    .fetch_one(&mut *tx)
    .await?;

    if !member.can_manage_area(task_area_opt) {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak memiliki akses wilayah untuk mereview tugas ini.".to_string(),
        ));
    }

    if task.status != "OUTCOME_RECORDED" {
        return Err(AppError::Conflict(
            "INVALID_TASK_STATUS",
            "Tugas belum berstatus OUTCOME_RECORDED untuk direview.".to_string(),
        ));
    }
    if task.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            format!(
                "Versi tugas saat ini {}, bukan {}.",
                task.version, req.expected_version
            ),
        ));
    }

    let updated = sqlx::query_as::<_, TaskRow>(
        r#"
        UPDATE tasks
        SET status = 'REVIEWED', version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING
            id, community_id, mode, kind, request_id, subject_kind,
            household_id, resident_id, cycle_id, operation_id,
            assignee_membership_id, status, outcome, version,
            created_by, created_at, updated_at
        "#,
    )
    .bind(task_id)
    .fetch_one(&mut *tx)
    .await?;

    if req.resolve_request == Some(true) {
        if let Some(req_id) = updated.request_id {
            let resolve_reason = review_reason.unwrap_or("Diselesaikan setelah review tugas");
            let resolved_ver: Option<i64> = sqlx::query_scalar(
                r#"
                UPDATE help_requests
                SET status = 'RESOLVED', version = version + 1, close_reason = $2, resolved_by = $3, updated_at = NOW()
                WHERE id = $1 AND status NOT IN ('RESOLVED', 'CANCELLED')
                RETURNING version
                "#,
            )
            .bind(req_id)
            .bind(resolve_reason)
            .bind(member.account_id)
            .fetch_optional(&mut *tx)
            .await?;

            if let Some(hr_ver) = resolved_ver {
                append_community_change_tx(
                    &mut tx,
                    ChangeLogEntry {
                        community_id: member.community_id,
                        mode: &updated.mode,
                        entity_kind: "help_request",
                        entity_id: req_id,
                        op: "upsert",
                        entity_version: Some(hr_ver),
                        scope_area_id: task_area_opt,
                    },
                )
                .await?;

                sqlx::query(
                    r#"
                    INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
                    VALUES ($1, $2, $3, 'help_request.resolve', 'help_request', $4, $5, 'RESOLVED')
                    "#,
                )
                .bind(Uuid::new_v4())
                .bind(member.community_id)
                .bind(member.account_id)
                .bind(req_id)
                .bind(resolve_reason)
                .execute(&mut *tx)
                .await?;
            }
        }
    }

    let _seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &updated.mode,
            entity_kind: "task",
            entity_id: updated.id,
            op: "upsert",
            entity_version: Some(updated.version),
            scope_area_id: task_area_opt,
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'task.review', 'task', $4, $5, 'REVIEWED')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(updated.id)
    .bind(review_reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            to_task_dto(updated),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
