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
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

const SMALL_CELL_THRESHOLD: i64 = 5;

#[derive(Debug, Serialize)]
pub struct RecoveryCaseDto {
    pub case_id: Uuid,
    pub mode: String,
    pub source_operation_id: Uuid,
    pub original_help_id: Option<Uuid>,
    pub subject_kind: String,
    pub subject_ref: String,
    pub category: String,
    pub status: String,
    pub assignee_ref: Option<String>,
    pub next_review_at: Option<String>,
    pub version: i64,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Serialize)]
pub struct RecoveryCasesPageData {
    pub items: Vec<RecoveryCaseDto>,
    pub next_cursor: Option<String>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListRecoveryCasesQuery {
    pub mode: Option<String>,
    pub source_operation_id: Option<Uuid>,
    pub status: Option<String>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CreateRecoveryCaseRequest {
    pub mode: Option<String>,
    pub source_operation_id: Uuid,
    pub original_help_id: Option<Uuid>,
    pub subject_kind: String,
    pub subject_id: Uuid,
    pub category: String,
    pub authority_ref: Option<String>,
    pub next_review_at: Option<String>,
    pub reason: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct RecoveryCaseActionRequest {
    pub expected_version: i64,
    pub action: String,
    pub assignee_membership_id: Option<Uuid>,
    pub reason: String,
    pub evidence_ref: Option<String>,
    pub next_review_at: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct RecoveryCaseHistoryDto {
    pub id: Uuid,
    pub case_id: Uuid,
    pub action: String,
    pub old_status: Option<String>,
    pub new_status: String,
    pub old_version: Option<i64>,
    pub new_version: i64,
    pub reason: String,
    pub evidence_ref: Option<String>,
    pub actor_id: Uuid,
    pub created_at: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct LifecyclePhaseQuery {
    pub mode: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct TransitionPhaseRequest {
    pub mode: Option<String>,
    pub expected_version: Option<i64>,
    pub phase: String,
    pub authority_ref: String,
    pub authority_source: String,
    pub authority_issued_at: String,
    pub operation_id: Option<Uuid>,
    pub reason: String,
}

#[derive(Debug, Serialize)]
pub struct LifecyclePhaseDto {
    pub community_id: Uuid,
    pub mode: String,
    pub phase: String,
    pub authority_ref: Option<String>,
    pub authority_source: Option<String>,
    pub authority_issued_at: Option<String>,
    pub operation_id: Option<Uuid>,
    pub version: i64,
    pub updated_at: Option<String>,
    pub manual_authority_only: bool,
}

#[derive(Debug, Deserialize, Default)]
pub struct EvaluationQuery {
    pub external: Option<bool>,
    pub live: Option<bool>,
    pub snapshot_version: Option<i64>,
}

#[derive(Debug, Deserialize)]
pub struct CreateEvaluationRequest {
    pub notes: Option<String>,
    pub external_suppressed: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AreaEvaluationCellDto {
    pub area_label: String,
    pub total_targets: Option<i64>,
    pub verified_shelter: Option<i64>,
    pub verified_other: Option<i64>,
    pub unknown: Option<i64>,
    pub suppressed: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EvaluationMetricsDto {
    pub initial_targets_count: i64,
    pub active_targets_count: i64,
    pub verified_shelter: i64,
    pub verified_assembly: i64,
    pub verified_departed: i64,
    pub verified_elsewhere: i64,
    pub verified_checked_out: i64,
    pub verified_returned: i64,
    pub reported_unverified: i64,
    pub unknown: i64,
    pub conflicts: i64,
    /// `None` when the caller is area-scoped: unlisted visitors have no authoritative area
    /// attribution, so an RT-scoped view must not report an operation-wide count.
    pub unlisted_visitors_unmatched: Option<i64>,
    pub unmet_needs_open: i64,
    pub help_requests_open: i64,
    pub recovery_cases_open: i64,
    pub recovery_cases_resolved: i64,
    pub recovery_cases_closed: i64,
    pub area_breakdown: Vec<AreaEvaluationCellDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StoredAreaEvaluation {
    area_id: Uuid,
    metrics: EvaluationMetricsDto,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StoredEvaluationPayload {
    #[serde(flatten)]
    overall: EvaluationMetricsDto,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    per_area_raw: Vec<StoredAreaEvaluation>,
}

fn apply_external_suppression_to_metrics(
    metrics: &mut EvaluationMetricsDto,
    suppress: bool,
) -> bool {
    let mut any_suppressed = false;
    for cell in &mut metrics.area_breakdown {
        if cell.suppressed {
            any_suppressed = true;
            continue;
        }
        let mut cell_sup = false;
        for slot in [
            &mut cell.total_targets,
            &mut cell.verified_shelter,
            &mut cell.verified_other,
            &mut cell.unknown,
        ] {
            if let Some(v) = *slot {
                let (next_val, did_sup) = suppress_small(v, suppress);
                *slot = next_val;
                if did_sup {
                    cell_sup = true;
                }
            }
        }
        if cell_sup {
            cell.suppressed = true;
            any_suppressed = true;
        }
    }
    any_suppressed
}

#[derive(Debug, Serialize)]
pub struct OperationEvaluationDto {
    pub operation_id: Uuid,
    pub mode: String,
    pub operation_status: String,
    pub snapshot_version: Option<i64>,
    pub small_cell_suppressed: bool,
    pub external_view: bool,
    pub notes: Option<String>,
    pub as_of: String,
    pub metrics: EvaluationMetricsDto,
    pub disclaimer: &'static str,
}

#[derive(Debug, sqlx::FromRow)]
struct RecoveryCaseRow {
    id: Uuid,
    mode: String,
    source_operation_id: Uuid,
    original_help_id: Option<Uuid>,
    subject_kind: String,
    area_id: Option<Uuid>,
    subject_ref: String,
    category: String,
    status: String,
    assignee_membership_id: Option<Uuid>,
    assignee_ref: Option<String>,
    next_review_at: Option<OffsetDateTime>,
    version: i64,
    created_at: OffsetDateTime,
    updated_at: OffsetDateTime,
}

impl From<RecoveryCaseRow> for RecoveryCaseDto {
    fn from(r: RecoveryCaseRow) -> Self {
        Self {
            case_id: r.id,
            mode: r.mode,
            source_operation_id: r.source_operation_id,
            original_help_id: r.original_help_id,
            subject_kind: r.subject_kind,
            subject_ref: r.subject_ref,
            category: r.category,
            status: r.status,
            assignee_ref: r.assignee_ref,
            next_review_at: r.next_review_at.map(format_utc),
            version: r.version,
            created_at: format_utc(r.created_at),
            updated_at: format_utc(r.updated_at),
        }
    }
}

pub(crate) fn opaque_subject_ref(kind: &str, id: Uuid) -> String {
    let hex = id.simple().to_string();
    let short = &hex[..12];
    match kind {
        "household" => format!("hh:{short}"),
        "resident" => format!("res:{short}"),
        _ => format!("subj:{short}"),
    }
}

pub(crate) fn opaque_assignee_ref(membership_id: Uuid) -> String {
    let hex = membership_id.simple().to_string();
    format!("staff:{}", &hex[..12])
}

async fn has_recovery_authority_for_case_tx<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    area_id: Option<Uuid>,
    op_id: Uuid,
    subject_kind: &str,
    subject_id: Uuid,
) -> Result<bool, AppError>
where
    E: sqlx::PgExecutor<'e>,
{
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    if member.role == "resident" {
        return Ok(false);
    }
    if member.is_rt_coordinator() {
        let Some(rt_area) = member.area_id else {
            return Ok(false);
        };
        if area_id != Some(rt_area) {
            return Ok(false);
        }
        let op_in_rt_or_untargeted: bool = sqlx::query_scalar(
            r#"
            SELECT
                NOT EXISTS (
                    SELECT 1 FROM operation_targets ot0
                    WHERE ot0.community_id = $1 AND ot0.operation_id = $2
                )
                OR EXISTS (
                    SELECT 1 FROM operation_targets ot
                    WHERE ot.community_id = $1
                      AND ot.operation_id = $2
                      AND ot.area_id_snapshot = $3
                      AND ot.excluded_at IS NULL
                )
            "#,
        )
        .bind(member.community_id)
        .bind(op_id)
        .bind(rt_area)
        .fetch_one(executor)
        .await?;
        return Ok(op_in_rt_or_untargeted);
    }
    if member.role != "volunteer" {
        return Ok(false);
    }

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM staff_grants g
            WHERE g.community_id = $1
              AND g.membership_id = $2
              AND g.mode = $3
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
              AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
              AND g.capability IN ('manage_recovery', 'manage_operation', 'review_conflict')
              AND (g.area_id IS NULL OR g.area_id = $4)
              AND (g.operation_id IS NULL OR g.operation_id = $5)
              AND (
                  g.area_id IS NULL
                  OR g.operation_id IS NOT NULL
                  OR NOT EXISTS (
                      SELECT 1 FROM operation_targets ot0
                      WHERE ot0.community_id = $1 AND ot0.operation_id = $5
                  )
                  OR EXISTS (
                      SELECT 1 FROM operation_targets ot
                      WHERE ot.community_id = $1
                        AND ot.operation_id = $5
                        AND ot.area_id_snapshot = g.area_id
                        AND ot.excluded_at IS NULL
                  )
              )
              AND (
                  g.site_id IS NULL
                  OR EXISTS (
                      SELECT 1 FROM shelter_stays ss
                      WHERE ss.community_id = $1
                        AND ss.operation_id = $5
                        AND ss.site_id = g.site_id
                        AND (
                            ($6 = 'resident' AND ss.resident_id = $7)
                            OR (
                                $6 = 'household'
                                AND EXISTS (
                                    SELECT 1 FROM residents r
                                    WHERE r.community_id = $1
                                      AND r.id = ss.resident_id
                                      AND r.household_id = $7
                                )
                            )
                        )
                  )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(mode)
    .bind(area_id)
    .bind(op_id)
    .bind(subject_kind)
    .bind(subject_id)
    .fetch_one(executor)
    .await?;
    Ok(allowed)
}

async fn resolve_subject_scope_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    subject_kind: &str,
    subject_id: Uuid,
) -> Result<Option<Uuid>, AppError> {
    match subject_kind {
        "household" => {
            sqlx::query_scalar("SELECT area_id FROM households WHERE community_id = $1 AND id = $2")
                .bind(community_id)
                .bind(subject_id)
                .fetch_optional(&mut **tx)
                .await
                .map_err(AppError::from)
        }
        "resident" => sqlx::query_scalar(
            r#"
                SELECT h.area_id
                FROM residents r
                JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                WHERE r.community_id = $1 AND r.id = $2
                "#,
        )
        .bind(community_id)
        .bind(subject_id)
        .fetch_optional(&mut **tx)
        .await
        .map_err(AppError::from),
        _ => Ok(None),
    }
}

/// Atomically carries over unresolved help requests tied to `operation_id` (or open in the
/// community/mode without operation binding) into `recovery_cases` when an operation closes.
/// Preserves existing help requests `OPEN` and deduplicates via `original_help_id`.
pub(crate) async fn carryover_unresolved_help_on_close_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    mode: &str,
    operation_id: Uuid,
    actor_id: Uuid,
) -> Result<usize, AppError> {
    #[derive(sqlx::FromRow)]
    struct UnresolvedHelpRow {
        id: Uuid,
        subject_kind: String,
        household_id: Option<Uuid>,
        resident_id: Option<Uuid>,
        category: String,
    }

    let pending_helps = sqlx::query_as::<_, UnresolvedHelpRow>(
        r#"
        SELECT id, subject_kind, household_id, resident_id, category
        FROM help_requests
        WHERE community_id = $1
          AND mode = $2
          AND status = 'OPEN'
          AND (operation_id = $3 OR operation_id IS NULL)
        ORDER BY created_at ASC
        FOR UPDATE
        "#,
    )
    .bind(community_id)
    .bind(mode)
    .bind(operation_id)
    .fetch_all(&mut **tx)
    .await?;

    let mut created_count = 0usize;
    for help in pending_helps {
        let (subject_kind, subject_id) = match (
            help.subject_kind.as_str(),
            help.resident_id,
            help.household_id,
        ) {
            ("resident", Some(rid), _) => ("resident", rid),
            ("household", _, Some(hid)) => ("household", hid),
            (_, Some(rid), _) => ("resident", rid),
            (_, _, Some(hid)) => ("household", hid),
            _ => continue,
        };

        let area_id = resolve_subject_scope_tx(tx, community_id, subject_kind, subject_id).await?;
        let candidate_case_id = Uuid::new_v4();
        let subj_ref = opaque_subject_ref(subject_kind, subject_id);

        let inserted_id: Option<Uuid> = sqlx::query_scalar(
            r#"
            INSERT INTO recovery_cases (
                id, community_id, mode, source_operation_id, original_help_id,
                subject_kind, subject_id, area_id, subject_ref, category,
                status, authority_ref, version, created_by
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'OPEN', 'carry_over_on_close', 1, $11)
            ON CONFLICT (community_id, mode, original_help_id)
            WHERE original_help_id IS NOT NULL
            DO NOTHING
            RETURNING id
            "#,
        )
        .bind(candidate_case_id)
        .bind(community_id)
        .bind(mode)
        .bind(operation_id)
        .bind(help.id)
        .bind(subject_kind)
        .bind(subject_id)
        .bind(area_id)
        .bind(&subj_ref)
        .bind(&help.category)
        .bind(actor_id)
        .fetch_optional(&mut **tx)
        .await?;

        let Some(case_id) = inserted_id else {
            continue;
        };

        sqlx::query(
            r#"
            INSERT INTO recovery_case_history (
                id, case_id, action, old_status, new_status, old_version, new_version, reason, actor_id
            )
            VALUES ($1, $2, 'CARRY_OVER', NULL, 'OPEN', NULL, 1, 'Carry-over permintaan bantuan belum selesai saat operasi ditutup.', $3)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(case_id)
        .bind(actor_id)
        .execute(&mut **tx)
        .await?;

        let seq = append_scoped_change_tx(
            tx,
            ScopedChangeLogEntry {
                community_id,
                mode,
                entity_kind: "recovery_case",
                entity_id: case_id,
                op: "upsert",
                entity_version: Some(1),
                scope_area_id: area_id,
                scope_operation_id: Some(operation_id),
                scope_site_id: None,
            },
        )
        .await?;

        append_inbox_item_tx(
            tx,
            InboxItemInput {
                community_id,
                mode,
                kind: "recovery_case",
                audience_role: Some("coordinator"),
                audience_membership_id: None,
                audience_area_id: area_id,
                ref_entity_kind: "recovery_case",
                ref_entity_id: case_id,
                change_seq: Some(seq),
            },
        )
        .await?;

        created_count += 1;
    }

    Ok(created_count)
}

pub async fn list_recovery_cases(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListRecoveryCasesQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<RecoveryCasesPageData>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Daftar kasus pemulihan hanya untuk petugas dan koordinator.".to_string(),
        ));
    }

    let mode = parse_cycle_mode(query.mode.as_deref())?;
    if let Some(st) = query.status.as_deref() {
        if !matches!(
            st,
            "OPEN" | "IN_PROGRESS" | "WAITING_VERIFICATION" | "RESOLVED" | "CLOSED"
        ) {
            return Err(AppError::InvalidInput(
                "status recovery case tidak valid.".to_string(),
            ));
        }
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let offset = query
        .cursor
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.parse::<i64>())
        .transpose()
        .map_err(|_| AppError::InvalidInput("cursor tidak valid.".to_string()))?
        .unwrap_or(0)
        .max(0);

    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let rows = sqlx::query_as::<_, RecoveryCaseRow>(
        r#"
        SELECT rc.id, rc.mode, rc.source_operation_id, rc.original_help_id, rc.subject_kind,
               rc.area_id, rc.subject_ref, rc.category, rc.status, rc.assignee_membership_id,
               rc.assignee_ref, rc.next_review_at, rc.version, rc.created_at, rc.updated_at
        FROM recovery_cases rc
        WHERE rc.community_id = $1
          AND rc.mode = $2
          AND ($3::UUID IS NULL OR rc.source_operation_id = $3)
          AND ($4::TEXT IS NULL OR rc.status = $4)
          AND (
              $5::BOOL
              OR ($6::UUID IS NOT NULL AND (rc.area_id = $6 OR rc.assignee_membership_id = $8))
              OR (
                  ($6::UUID IS NOT NULL OR $7::BOOL)
                  AND (
                      rc.assignee_membership_id = $8
                      OR EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = rc.community_id
                            AND g.membership_id = $8
                            AND g.mode = rc.mode
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN ('manage_recovery', 'manage_operation', 'review_conflict')
                            AND (g.area_id IS NULL OR g.area_id = rc.area_id)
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
                                                  SELECT 1 FROM residents r
                                                  WHERE r.community_id = rc.community_id
                                                    AND r.id = ss.resident_id
                                                    AND r.household_id = rc.subject_id
                                              )
                                          )
                                      )
                                )
                            )
                      )
                  )
              )
              OR (
                  NOT $5::BOOL AND $6::UUID IS NULL AND NOT $7::BOOL
                  AND (
                      (
                          rc.subject_kind = 'household'
                          AND (
                              rc.subject_id = $9
                              OR EXISTS (
                                  SELECT 1 FROM account_subjects asub
                                  WHERE asub.community_id = rc.community_id
                                    AND asub.membership_id = $8
                                    AND asub.revoked_at IS NULL
                                    AND asub.household_id = rc.subject_id
                              )
                          )
                      )
                      OR (
                          rc.subject_kind = 'resident'
                          AND EXISTS (
                              SELECT 1 FROM residents r
                              WHERE r.community_id = rc.community_id
                                AND r.id = rc.subject_id
                                AND (
                                    r.household_id = $9
                                    OR EXISTS (
                                        SELECT 1 FROM account_subjects asub
                                        WHERE asub.community_id = rc.community_id
                                          AND asub.membership_id = $8
                                          AND asub.revoked_at IS NULL
                                          AND (asub.household_id = r.household_id OR asub.resident_id = r.id)
                                    )
                                )
                          )
                      )
                  )
              )
          )
        ORDER BY rc.updated_at DESC, rc.id DESC
        LIMIT $10 OFFSET $11
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(query.source_operation_id)
    .bind(&query.status)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(member.household_id)
    .bind(limit + 1)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let has_more = rows.len() as i64 > limit;
    let items: Vec<RecoveryCaseDto> = rows
        .into_iter()
        .take(limit as usize)
        .map(RecoveryCaseDto::from)
        .collect();
    let next_cursor = if has_more {
        Some((offset + limit).to_string())
    } else {
        None
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RecoveryCasesPageData { items, next_cursor },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_recovery_case(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateRecoveryCaseRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<RecoveryCaseDto>>), AppError> {
    let mode = parse_cycle_mode(req.mode.as_deref())?;
    if !matches!(req.subject_kind.as_str(), "household" | "resident") {
        return Err(AppError::InvalidInput(
            "subject_kind harus 'household' atau 'resident'.".to_string(),
        ));
    }
    let category = req.category.trim();
    if category.is_empty() || category.chars().count() > 64 {
        return Err(AppError::InvalidInput(
            "category wajib diisi (1-64 karakter).".to_string(),
        ));
    }
    let next_review_at = match req
        .next_review_at
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(OffsetDateTime::parse(raw, &Rfc3339).map_err(|_| {
            AppError::InvalidInput("next_review_at harus berformat RFC3339.".to_string())
        })?),
        None => None,
    };

    let mut tx = state.db.begin().await?;

    // Operation must belong to this community & mode (CLOSED or OPEN allowed for recovery).
    let op_exists: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM operations WHERE community_id = $1 AND mode = $2 AND id = $3)",
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(req.source_operation_id)
    .fetch_one(&mut *tx)
    .await?;
    if !op_exists {
        return Err(AppError::NotFound);
    }

    let area_opt = resolve_subject_scope_tx(
        &mut tx,
        member.community_id,
        &req.subject_kind,
        req.subject_id,
    )
    .await?;
    let Some(area_id) = area_opt else {
        return Err(AppError::NotFound);
    };

    if !has_recovery_authority_for_case_tx(
        &mut *tx,
        &member,
        mode,
        Some(area_id),
        req.source_operation_id,
        &req.subject_kind,
        req.subject_id,
    )
    .await?
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang membuat kasus pemulihan pada wilayah atau operasi ini.".to_string(),
        ));
    }

    // When `source_operation_id` defines explicit targets, verify that the subject or its area is
    // actually associated with that operation (target snapshot, shelter stay, or bound/unbound help request).
    let subject_linked_to_op: bool = sqlx::query_scalar(
        r#"
        SELECT
            NOT EXISTS (
                SELECT 1 FROM operation_targets ot0
                WHERE ot0.community_id = $1 AND ot0.operation_id = $2
            )
            OR EXISTS (
                SELECT 1 FROM operation_targets ot
                WHERE ot.community_id = $1
                  AND ot.operation_id = $2
                  AND ot.area_id_snapshot = $3
            )
            OR EXISTS (
                SELECT 1 FROM shelter_stays ss
                WHERE ss.community_id = $1
                  AND ss.operation_id = $2
                  AND (
                      ($4 = 'resident' AND ss.resident_id = $5)
                      OR (
                          $4 = 'household'
                          AND EXISTS (
                              SELECT 1 FROM residents r
                              WHERE r.community_id = $1
                                AND r.id = ss.resident_id
                                AND r.household_id = $5
                          )
                      )
                  )
            )
            OR (
                $6::UUID IS NOT NULL
                AND EXISTS (
                    SELECT 1 FROM help_requests hr
                    WHERE hr.community_id = $1
                      AND hr.id = $6
                      AND (hr.operation_id = $2 OR hr.operation_id IS NULL)
                )
            )
        "#,
    )
    .bind(member.community_id)
    .bind(req.source_operation_id)
    .bind(area_id)
    .bind(&req.subject_kind)
    .bind(req.subject_id)
    .bind(req.original_help_id)
    .fetch_one(&mut *tx)
    .await?;
    if !subject_linked_to_op {
        return Err(AppError::InvalidInput(
            "Subjek atau wilayah kasus pemulihan tidak terkait dengan source_operation_id yang dipilih."
                .to_string(),
        ));
    }

    // Idempotent carry-over check by original_help_id (serialize concurrent creates via FOR UPDATE OF hr
    // AND ON CONFLICT DO NOTHING on uq_recovery_carryover_help).
    if let Some(help_id) = req.original_help_id {
        #[allow(clippy::type_complexity)]
        let help_meta: Option<(
            String,
            Option<Uuid>,
            Option<Uuid>,
            Option<Uuid>,
            Option<Uuid>,
        )> = sqlx::query_as(
            r#"
                SELECT hr.subject_kind, hr.household_id, hr.resident_id, hr.operation_id,
                       COALESCE(h.area_id, h_res.area_id) AS area_id
                FROM help_requests hr
                LEFT JOIN households h
                  ON h.community_id = hr.community_id AND h.id = hr.household_id
                LEFT JOIN residents r
                  ON r.community_id = hr.community_id AND r.id = hr.resident_id
                LEFT JOIN households h_res
                  ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                WHERE hr.community_id = $1 AND hr.mode = $2 AND hr.id = $3
                FOR UPDATE OF hr
                "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(help_id)
        .fetch_optional(&mut *tx)
        .await?;

        let Some((help_subj_kind, help_hh_id, help_res_id, help_op_id, help_area_id)) = help_meta
        else {
            return Err(AppError::InvalidInput(
                "original_help_id tidak ditemukan pada komunitas dan mode ini.".to_string(),
            ));
        };

        if let Some(op_id) = help_op_id {
            if op_id != req.source_operation_id {
                return Err(AppError::InvalidInput(
                    "original_help_id berasal dari operasi yang berbeda dengan source_operation_id."
                        .to_string(),
                ));
            }
        }
        if help_area_id.is_some() && help_area_id != Some(area_id) {
            return Err(AppError::InvalidInput(
                "original_help_id berada di wilayah berbeda dengan subjek kasus pemulihan."
                    .to_string(),
            ));
        }
        let subject_matches = help_subj_kind == req.subject_kind
            && match req.subject_kind.as_str() {
                "resident" => help_res_id == Some(req.subject_id),
                "household" => help_hh_id == Some(req.subject_id),
                _ => false,
            };
        if !subject_matches {
            return Err(AppError::InvalidInput(
                "original_help_id tidak sesuai dengan subjek kasus pemulihan.".to_string(),
            ));
        }

        if let Some(existing) = sqlx::query_as::<_, RecoveryCaseRow>(
            r#"
            SELECT id, mode, source_operation_id, original_help_id, subject_kind,
                   area_id, subject_ref, category, status, assignee_membership_id,
                   assignee_ref, next_review_at, version, created_at, updated_at
            FROM recovery_cases
            WHERE community_id = $1 AND mode = $2 AND original_help_id = $3
            LIMIT 1
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(help_id)
        .fetch_optional(&mut *tx)
        .await?
        {
            tx.commit().await?;
            return Ok((
                StatusCode::OK,
                Json(wrap_response(
                    RecoveryCaseDto::from(existing),
                    state.magma_mode,
                    Some(member.scope_epoch),
                )),
            ));
        }
    }

    let case_id = Uuid::new_v4();
    let subj_ref = opaque_subject_ref(&req.subject_kind, req.subject_id);
    let action_kind = if req.original_help_id.is_some() {
        "CARRY_OVER"
    } else {
        "CREATED"
    };
    let reason = req
        .reason
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("Kasus tindak lanjut pemulihan dicatat.");

    let maybe_inserted = sqlx::query_as::<_, RecoveryCaseRow>(
        r#"
        INSERT INTO recovery_cases (
            id, community_id, mode, source_operation_id, original_help_id,
            subject_kind, subject_id, area_id, subject_ref, category,
            status, authority_ref, next_review_at, version, created_by
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'OPEN', $11, $12, 1, $13)
        ON CONFLICT (community_id, mode, original_help_id)
        WHERE original_help_id IS NOT NULL
        DO NOTHING
        RETURNING id, mode, source_operation_id, original_help_id, subject_kind,
                  area_id, subject_ref, category, status, assignee_membership_id,
                  assignee_ref, next_review_at, version, created_at, updated_at
        "#,
    )
    .bind(case_id)
    .bind(member.community_id)
    .bind(mode)
    .bind(req.source_operation_id)
    .bind(req.original_help_id)
    .bind(&req.subject_kind)
    .bind(req.subject_id)
    .bind(area_id)
    .bind(&subj_ref)
    .bind(category)
    .bind(req.authority_ref.as_deref().map(str::trim))
    .bind(next_review_at)
    .bind(member.account_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(inserted) = maybe_inserted else {
        let help_id = req.original_help_id.ok_or_else(|| {
            AppError::ServiceUnavailable(
                "Konflik tak terduga saat membuat recovery case.".to_string(),
            )
        })?;
        let existing = sqlx::query_as::<_, RecoveryCaseRow>(
            r#"
            SELECT id, mode, source_operation_id, original_help_id, subject_kind,
                   area_id, subject_ref, category, status, assignee_membership_id,
                   assignee_ref, next_review_at, version, created_at, updated_at
            FROM recovery_cases
            WHERE community_id = $1 AND mode = $2 AND original_help_id = $3
            LIMIT 1
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(help_id)
        .fetch_one(&mut *tx)
        .await?;
        tx.commit().await?;
        return Ok((
            StatusCode::OK,
            Json(wrap_response(
                RecoveryCaseDto::from(existing),
                state.magma_mode,
                Some(member.scope_epoch),
            )),
        ));
    };

    sqlx::query(
        r#"
        INSERT INTO recovery_case_history (
            id, case_id, action, old_status, new_status, old_version, new_version, reason, actor_id
        )
        VALUES ($1, $2, $3, NULL, 'OPEN', NULL, 1, $4, $5)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(case_id)
    .bind(action_kind)
    .bind(reason)
    .bind(member.account_id)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode,
            entity_kind: "recovery_case",
            entity_id: case_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(area_id),
            scope_operation_id: Some(req.source_operation_id),
            scope_site_id: None,
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode,
            kind: "recovery_case",
            audience_role: Some("coordinator"),
            audience_membership_id: None,
            audience_area_id: Some(area_id),
            ref_entity_kind: "recovery_case",
            ref_entity_id: case_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'recovery_case.create', 'recovery_case', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(case_id)
    .bind(category)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, mode, seq, "recovery_case", None);

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            RecoveryCaseDto::from(inserted),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn act_on_recovery_case(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(case_id): Path<Uuid>,
    Json(req): Json<RecoveryCaseActionRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<RecoveryCaseDto>>), AppError> {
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
    if !matches!(
        req.action.as_str(),
        "ASSIGN" | "START" | "SUBMIT_VERIFICATION" | "RESOLVE" | "CLOSE" | "REOPEN"
    ) {
        return Err(AppError::InvalidInput(
            "action harus ASSIGN, START, SUBMIT_VERIFICATION, RESOLVE, CLOSE, atau REOPEN."
                .to_string(),
        ));
    }
    let evidence_ref = req
        .evidence_ref
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);
    if evidence_ref
        .as_deref()
        .is_some_and(|e| !crate::api::sync::is_valid_opaque_evidence_ref(e))
    {
        return Err(AppError::InvalidInput(
            "evidence_ref harus berupa UUID v4 kanonis lowercase (opaque tanpa PII).".to_string(),
        ));
    }
    let next_review_at = match req
        .next_review_at
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(OffsetDateTime::parse(raw, &Rfc3339).map_err(|_| {
            AppError::InvalidInput("next_review_at harus berformat RFC3339.".to_string())
        })?),
        None => None,
    };

    let mut tx = state.db.begin().await?;
    let case_row = sqlx::query_as::<_, RecoveryCaseRow>(
        r#"
        SELECT id, mode, source_operation_id, original_help_id, subject_kind,
               area_id, subject_ref, category, status, assignee_membership_id,
               assignee_ref, next_review_at, version, created_at, updated_at
        FROM recovery_cases
        WHERE community_id = $1 AND id = $2
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(case_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if case_row.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Versi kasus pemulihan telah berubah; muat ulang sebelum mengirim aksi.".to_string(),
        ));
    }

    let subject_id: Uuid = sqlx::query_scalar(
        "SELECT subject_id FROM recovery_cases WHERE community_id = $1 AND id = $2",
    )
    .bind(member.community_id)
    .bind(case_id)
    .fetch_one(&mut *tx)
    .await?;

    let is_assignee = case_row.assignee_membership_id == Some(member.membership_id);
    let can_review_or_coord = has_recovery_authority_for_case_tx(
        &mut *tx,
        &member,
        &case_row.mode,
        case_row.area_id,
        case_row.source_operation_id,
        &case_row.subject_kind,
        subject_id,
    )
    .await?;

    // Authorization per action: volunteers assigned may START / SUBMIT_VERIFICATION,
    // while ASSIGN / RESOLVE / CLOSE / REOPEN require coordinator or recovery grant.
    let action_allowed = match req.action.as_str() {
        "START" | "SUBMIT_VERIFICATION" => can_review_or_coord || is_assignee,
        "ASSIGN" | "RESOLVE" | "CLOSE" | "REOPEN" => {
            can_review_or_coord && member.role != "resident"
        }
        _ => false,
    };
    if !action_allowed {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melakukan aksi ini pada kasus pemulihan.".to_string(),
        ));
    }

    let (next_status, history_action, new_assignee_id, new_assignee_ref) = match req.action.as_str()
    {
        "ASSIGN" => {
            if !matches!(case_row.status.as_str(), "OPEN" | "IN_PROGRESS") {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    format!(
                        "Tidak dapat menugaskan kasus berstatus '{}'.",
                        case_row.status
                    ),
                ));
            }
            let target_mem = req.assignee_membership_id.ok_or_else(|| {
                AppError::InvalidInput("assignee_membership_id wajib diisi untuk ASSIGN.".into())
            })?;
            let mem_ok: bool = sqlx::query_scalar(
                "SELECT EXISTS(SELECT 1 FROM memberships WHERE community_id = $1 AND id = $2 AND active = TRUE AND role IN ('coordinator', 'volunteer'))",
            )
            .bind(member.community_id)
            .bind(target_mem)
            .fetch_one(&mut *tx)
            .await?;
            if !mem_ok {
                return Err(AppError::InvalidInput(
                    "assignee_membership_id bukan petugas aktif di komunitas ini.".to_string(),
                ));
            }
            (
                case_row.status.clone(),
                "ASSIGN",
                Some(target_mem),
                Some(opaque_assignee_ref(target_mem)),
            )
        }
        "START" => {
            if case_row.status != "OPEN" {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    format!(
                        "Hanya kasus OPEN yang dapat dimulai (saat ini '{}').",
                        case_row.status
                    ),
                ));
            }
            (
                "IN_PROGRESS".to_string(),
                "PROGRESS",
                case_row.assignee_membership_id,
                case_row.assignee_ref.clone(),
            )
        }
        "SUBMIT_VERIFICATION" => {
            if !matches!(case_row.status.as_str(), "OPEN" | "IN_PROGRESS") {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    format!(
                        "Status '{}' tidak dapat diajukan verifikasi.",
                        case_row.status
                    ),
                ));
            }
            (
                "WAITING_VERIFICATION".to_string(),
                "SUBMIT_VERIFICATION",
                case_row.assignee_membership_id,
                case_row.assignee_ref.clone(),
            )
        }
        "RESOLVE" => {
            if matches!(case_row.status.as_str(), "RESOLVED" | "CLOSED") {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    format!("Kasus sudah berstatus '{}'.", case_row.status),
                ));
            }
            if evidence_ref.is_none() {
                return Err(AppError::InvalidInput(
                    "evidence_ref wajib diisi untuk menyelesaikan kasus pemulihan (RESOLVE)."
                        .to_string(),
                ));
            }
            (
                "RESOLVED".to_string(),
                "RESOLVE",
                case_row.assignee_membership_id,
                case_row.assignee_ref.clone(),
            )
        }
        "CLOSE" => {
            if case_row.status == "CLOSED" {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    "Kasus pemulihan sudah ditutup.".to_string(),
                ));
            }
            (
                "CLOSED".to_string(),
                "CLOSE",
                case_row.assignee_membership_id,
                case_row.assignee_ref.clone(),
            )
        }
        "REOPEN" => {
            if !matches!(case_row.status.as_str(), "RESOLVED" | "CLOSED") {
                return Err(AppError::Conflict(
                    "INVALID_CASE_STATE",
                    "Hanya kasus RESOLVED atau CLOSED yang dapat dibuka ulang.".to_string(),
                ));
            }
            (
                "OPEN".to_string(),
                "REOPEN",
                case_row.assignee_membership_id,
                case_row.assignee_ref.clone(),
            )
        }
        _ => unreachable!(),
    };

    let now = OffsetDateTime::now_utc();
    let new_ver = case_row.version + 1;
    let updated = sqlx::query_as::<_, RecoveryCaseRow>(
        r#"
        UPDATE recovery_cases
        SET status = $2,
            assignee_membership_id = $3,
            assignee_ref = $4,
            evidence_ref = COALESCE($5, evidence_ref),
            next_review_at = COALESCE($6, next_review_at),
            version = $7,
            updated_at = $8
        WHERE id = $1
        RETURNING id, mode, source_operation_id, original_help_id, subject_kind,
                  area_id, subject_ref, category, status, assignee_membership_id,
                  assignee_ref, next_review_at, version, created_at, updated_at
        "#,
    )
    .bind(case_row.id)
    .bind(&next_status)
    .bind(new_assignee_id)
    .bind(&new_assignee_ref)
    .bind(&evidence_ref)
    .bind(next_review_at)
    .bind(new_ver)
    .bind(now)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO recovery_case_history (
            id, case_id, action, old_status, new_status, old_version, new_version,
            reason, evidence_ref, actor_id, created_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(case_row.id)
    .bind(history_action)
    .bind(&case_row.status)
    .bind(&next_status)
    .bind(case_row.version)
    .bind(new_ver)
    .bind(reason)
    .bind(&evidence_ref)
    .bind(member.account_id)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    let case_mode = updated.mode.clone();
    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &case_mode,
            entity_kind: "recovery_case",
            entity_id: case_row.id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: case_row.area_id,
            scope_operation_id: Some(case_row.source_operation_id),
            scope_site_id: None,
        },
    )
    .await?;

    if let Some(assignee_id) = new_assignee_id.filter(|_| req.action == "ASSIGN") {
        append_inbox_item_tx(
            &mut tx,
            InboxItemInput {
                community_id: member.community_id,
                mode: &case_mode,
                kind: "recovery_case",
                audience_role: None,
                audience_membership_id: Some(assignee_id),
                audience_area_id: case_row.area_id,
                ref_entity_kind: "recovery_case",
                ref_entity_id: case_row.id,
                change_seq: Some(seq),
            },
        )
        .await?;
    }

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'recovery_case.action', 'recovery_case', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(case_row.id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, &case_mode, seq, "recovery_case", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RecoveryCaseDto::from(updated),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct RecoveryHistoryRow {
    id: Uuid,
    case_id: Uuid,
    action: String,
    old_status: Option<String>,
    new_status: String,
    old_version: Option<i64>,
    new_version: i64,
    reason: String,
    evidence_ref: Option<String>,
    actor_id: Uuid,
    created_at: OffsetDateTime,
}

pub async fn list_recovery_case_history(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(case_id): Path<Uuid>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<RecoveryCaseHistoryDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Riwayat kasus pemulihan hanya untuk petugas berwenang.".to_string(),
        ));
    }

    #[allow(clippy::type_complexity)]
    let case_scope: Option<(String, Uuid, String, Uuid, Option<Uuid>, Option<Uuid>)> =
        sqlx::query_as(
            "SELECT mode, source_operation_id, subject_kind, subject_id, area_id, assignee_membership_id FROM recovery_cases WHERE community_id = $1 AND id = $2",
        )
        .bind(member.community_id)
        .bind(case_id)
        .fetch_optional(&state.db)
        .await?;

    let Some((mode, source_op_id, subject_kind, subject_id, area_id, assignee_mem)) = case_scope
    else {
        return Err(AppError::NotFound);
    };

    let has_authority = assignee_mem == Some(member.membership_id)
        || has_recovery_authority_for_case_tx(
            &state.db,
            &member,
            &mode,
            area_id,
            source_op_id,
            &subject_kind,
            subject_id,
        )
        .await?;
    if !has_authority {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melihat riwayat kasus pemulihan ini.".to_string(),
        ));
    }

    let rows = sqlx::query_as::<_, RecoveryHistoryRow>(
        r#"
        SELECT id, case_id, action, old_status, new_status, old_version, new_version,
               reason, evidence_ref, actor_id, created_at
        FROM recovery_case_history
        WHERE case_id = $1
        ORDER BY created_at ASC, id ASC
        "#,
    )
    .bind(case_id)
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<RecoveryCaseHistoryDto> = rows
        .into_iter()
        .map(|r| RecoveryCaseHistoryDto {
            id: r.id,
            case_id: r.case_id,
            action: r.action,
            old_status: r.old_status,
            new_status: r.new_status,
            old_version: r.old_version,
            new_version: r.new_version,
            reason: r.reason,
            evidence_ref: r.evidence_ref,
            actor_id: r.actor_id,
            created_at: format_utc(r.created_at),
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
struct PhaseDbRow {
    phase: String,
    authority_ref: String,
    authority_source: String,
    authority_issued_at: OffsetDateTime,
    operation_id: Option<Uuid>,
    version: i64,
    updated_at: OffsetDateTime,
}

pub async fn get_lifecycle_phase(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<LifecyclePhaseQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<LifecyclePhaseDto>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let row = sqlx::query_as::<_, PhaseDbRow>(
        r#"
        SELECT phase, authority_ref, authority_source, authority_issued_at, operation_id, version, updated_at
        FROM community_phases
        WHERE community_id = $1 AND mode = $2
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .fetch_optional(&state.db)
    .await?;

    let dto = match row {
        Some(r) => LifecyclePhaseDto {
            community_id: member.community_id,
            mode: mode.to_string(),
            phase: r.phase,
            authority_ref: Some(r.authority_ref),
            authority_source: Some(r.authority_source),
            authority_issued_at: Some(format_utc(r.authority_issued_at)),
            operation_id: r.operation_id,
            version: r.version,
            updated_at: Some(format_utc(r.updated_at)),
            manual_authority_only: true,
        },
        None => LifecyclePhaseDto {
            community_id: member.community_id,
            mode: mode.to_string(),
            phase: "PREPAREDNESS".to_string(),
            authority_ref: None,
            authority_source: None,
            authority_issued_at: None,
            operation_id: None,
            version: 0,
            updated_at: None,
            manual_authority_only: true,
        },
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn transition_lifecycle_phase(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<TransitionPhaseRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<LifecyclePhaseDto>>), AppError> {
    let mode = parse_cycle_mode(req.mode.as_deref())?;
    if !matches!(req.phase.as_str(), "PREPAREDNESS" | "RESPONSE" | "RECOVERY") {
        return Err(AppError::InvalidInput(
            "phase harus PREPAREDNESS, RESPONSE, atau RECOVERY.".to_string(),
        ));
    }
    let auth_ref = req.authority_ref.trim();
    let auth_source = req.authority_source.trim();
    let reason = req.reason.trim();
    if auth_ref.is_empty() || auth_ref.chars().count() > 128 {
        return Err(AppError::InvalidInput(
            "authority_ref resmi wajib diisi (1-128 karakter).".to_string(),
        ));
    }
    if auth_source.is_empty() || auth_source.chars().count() > 120 {
        return Err(AppError::InvalidInput(
            "authority_source wajib diisi (1-120 karakter).".to_string(),
        ));
    }
    if reason.is_empty() || reason.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason wajib diisi (1-240 karakter).".to_string(),
        ));
    }
    let auth_issued_at =
        OffsetDateTime::parse(req.authority_issued_at.trim(), &Rfc3339).map_err(|_| {
            AppError::InvalidInput("authority_issued_at harus berformat RFC3339.".to_string())
        })?;

    let mut tx = state.db.begin().await?;
    // `community_phases` is keyed by (community_id, mode): it is a community-wide lifecycle
    // state, not an operation record. An operation-scoped `manage_operation` grant must never
    // mutate it, so only the desa coordinator (community-wide authority) may transition it.
    let authorized = member.is_desa_coordinator();
    if !authorized {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa yang dapat mengganti fase bencana komunitas.".to_string(),
        ));
    }

    if let Some(op_id) = req.operation_id {
        let op_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operations WHERE community_id = $1 AND mode = $2 AND id = $3)",
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(op_id)
        .fetch_one(&mut *tx)
        .await?;
        if !op_ok {
            return Err(AppError::InvalidInput(
                "operation_id tidak ditemukan pada komunitas dan mode ini.".to_string(),
            ));
        }
    }

    // Serialize per-(community_id, mode) phase transitions including the first-write insert
    // when no row exists yet in `community_phases` so concurrent initializers cannot bypass
    // optimistic concurrency checks.
    sqlx::query("SELECT pg_advisory_xact_lock(hashtextextended('community_phase:' || $1::text || ':' || $2, 0))")
        .bind(member.community_id)
        .bind(mode)
        .execute(&mut *tx)
        .await?;

    let current_ver: Option<i64> = sqlx::query_scalar(
        "SELECT version FROM community_phases WHERE community_id = $1 AND mode = $2 FOR UPDATE",
    )
    .bind(member.community_id)
    .bind(mode)
    .fetch_optional(&mut *tx)
    .await?;

    if let Some(cur) = current_ver {
        if req.expected_version != Some(cur) {
            return Err(AppError::Conflict(
                "VERSION_CONFLICT",
                "Versi fase bencana telah berubah; muat ulang sebelum melakukan transisi."
                    .to_string(),
            ));
        }
    } else if req.expected_version.is_some_and(|v| v != 0) {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Fase belum diinisialisasi; gunakan expected_version 0 atau null.".to_string(),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let new_ver = current_ver.unwrap_or(0) + 1;
    let saved = if let Some(expected_cur) = current_ver {
        sqlx::query_as::<_, PhaseDbRow>(
            r#"
            UPDATE community_phases
            SET phase = $3,
                authority_ref = $4,
                authority_source = $5,
                authority_issued_at = $6,
                operation_id = $7,
                version = $8,
                updated_by = $9,
                updated_at = $10
            WHERE community_id = $1
              AND mode = $2
              AND version = $11
            RETURNING phase, authority_ref, authority_source, authority_issued_at, operation_id, version, updated_at
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(&req.phase)
        .bind(auth_ref)
        .bind(auth_source)
        .bind(auth_issued_at)
        .bind(req.operation_id)
        .bind(new_ver)
        .bind(member.account_id)
        .bind(now)
        .bind(expected_cur)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| {
            AppError::Conflict(
                "VERSION_CONFLICT",
                "Versi fase bencana telah berubah; muat ulang sebelum melakukan transisi."
                    .to_string(),
            )
        })?
    } else {
        sqlx::query_as::<_, PhaseDbRow>(
            r#"
            INSERT INTO community_phases (
                community_id, mode, phase, authority_ref, authority_source,
                authority_issued_at, operation_id, version, updated_by, updated_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
            ON CONFLICT (community_id, mode) DO NOTHING
            RETURNING phase, authority_ref, authority_source, authority_issued_at, operation_id, version, updated_at
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(&req.phase)
        .bind(auth_ref)
        .bind(auth_source)
        .bind(auth_issued_at)
        .bind(req.operation_id)
        .bind(new_ver)
        .bind(member.account_id)
        .bind(now)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| {
            AppError::Conflict(
                "VERSION_CONFLICT",
                "Fase bencana telah diinisialisasi oleh permintaan lain.".to_string(),
            )
        })?
    };

    let phase_entity_id = req.operation_id.unwrap_or(member.community_id);
    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode,
            entity_kind: "phase_change",
            entity_id: phase_entity_id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: None,
            scope_operation_id: req.operation_id,
            scope_site_id: None,
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode,
            kind: "phase_change",
            audience_role: None,
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "phase_change",
            ref_entity_id: phase_entity_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'lifecycle.phase_transition', 'community_phase', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(phase_entity_id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, mode, seq, "phase_change", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            LifecyclePhaseDto {
                community_id: member.community_id,
                mode: mode.to_string(),
                phase: saved.phase,
                authority_ref: Some(saved.authority_ref),
                authority_source: Some(saved.authority_source),
                authority_issued_at: Some(format_utc(saved.authority_issued_at)),
                operation_id: saved.operation_id,
                version: saved.version,
                updated_at: Some(format_utc(saved.updated_at)),
                manual_authority_only: true,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct OpEvalCountsRow {
    initial_targets_count: i64,
    active_targets_count: i64,
    verified_shelter: i64,
    verified_assembly: i64,
    verified_departed: i64,
    verified_elsewhere: i64,
    verified_checked_out: i64,
    verified_returned: i64,
    reported_unverified: i64,
    unknown: i64,
    conflicts: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct RawAreaCellRow {
    area_label: String,
    total_targets: i64,
    verified_shelter: i64,
    verified_other: i64,
    unknown: i64,
}

fn suppress_small(val: i64, suppress: bool) -> (Option<i64>, bool) {
    if suppress && val > 0 && val < SMALL_CELL_THRESHOLD {
        (None, true)
    } else {
        (Some(val), false)
    }
}

async fn compute_evaluation_metrics_tx(
    conn: &mut sqlx::PgConnection,
    community_id: Uuid,
    op_id: Uuid,
    mode: &str,
    area_scope: Option<Uuid>,
    external: bool,
) -> Result<(EvaluationMetricsDto, bool), AppError> {
    let counts = sqlx::query_as::<_, OpEvalCountsRow>(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE ot.in_initial_snapshot)::BIGINT AS initial_targets_count,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL)::BIGINT AS active_targets_count,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_SHELTER')::BIGINT AS verified_shelter,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_ASSEMBLY')::BIGINT AS verified_assembly,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_DEPARTED')::BIGINT AS verified_departed,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_ELSEWHERE')::BIGINT AS verified_elsewhere,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_CHECKED_OUT')::BIGINT AS verified_checked_out,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_RETURNED')::BIGINT AS verified_returned,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status LIKE 'REPORTED_%')::BIGINT AS reported_unverified,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND COALESCE(pos.status, 'UNKNOWN') = 'UNKNOWN')::BIGINT AS unknown,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = TRUE)::BIGINT AS conflicts
        FROM operation_targets ot
        LEFT JOIN person_operation_state pos
          ON pos.operation_id = ot.operation_id AND pos.resident_id = ot.resident_id
        WHERE ot.community_id = $1
          AND ot.operation_id = $2
          AND ($3::UUID IS NULL OR ot.area_id_snapshot = $3)
        "#,
    )
    .bind(community_id)
    .bind(op_id)
    .bind(area_scope)
    .fetch_one(&mut *conn)
    .await?;

    let unlisted_visitors_unmatched: Option<i64> = if area_scope.is_some() {
        // Visitors carry a site, not an area. Without an authoritative area attribution a
        // scoped (RT) view cannot claim a community-wide count, so report it as unavailable
        // instead of leaking an operation-wide aggregate.
        None
    } else {
        Some(
            sqlx::query_scalar(
                "SELECT COUNT(*)::BIGINT FROM visitors WHERE community_id = $1 AND operation_id = $2 AND status = 'UNMATCHED'",
            )
            .bind(community_id)
            .bind(op_id)
            .fetch_one(&mut *conn)
            .await?,
        )
    };

    let unmet_needs_open: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(DISTINCT rn.resident_id)::BIGINT
        FROM resident_needs rn
        JOIN operation_targets ot
          ON ot.community_id = rn.community_id
         AND ot.resident_id = rn.resident_id
         AND ot.operation_id = $2
         AND ot.excluded_at IS NULL
        WHERE rn.community_id = $1
          AND rn.state IN ('reported', 'verified')
          AND ($3::UUID IS NULL OR ot.area_id_snapshot = $3)
        "#,
    )
    .bind(community_id)
    .bind(op_id)
    .bind(area_scope)
    .fetch_one(&mut *conn)
    .await?;

    let help_requests_open: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM help_requests hr
        LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
        LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE hr.community_id = $1
          AND hr.mode = $2
          AND hr.operation_id = $3
          AND hr.status = 'OPEN'
          AND (
              $4::UUID IS NULL
              OR COALESCE(h.area_id, h_res.area_id) = $4
          )
        "#,
    )
    .bind(community_id)
    .bind(mode)
    .bind(op_id)
    .bind(area_scope)
    .fetch_one(&mut *conn)
    .await?;

    let (recovery_cases_open, recovery_cases_resolved, recovery_cases_closed): (i64, i64, i64) =
        sqlx::query_as(
            r#"
            SELECT
                COUNT(*) FILTER (WHERE status IN ('OPEN', 'IN_PROGRESS', 'WAITING_VERIFICATION'))::BIGINT,
                COUNT(*) FILTER (WHERE status = 'RESOLVED')::BIGINT,
                COUNT(*) FILTER (WHERE status = 'CLOSED')::BIGINT
            FROM recovery_cases
            WHERE community_id = $1
              AND mode = $2
              AND source_operation_id = $3
              AND ($4::UUID IS NULL OR area_id = $4)
            "#,
        )
        .bind(community_id)
        .bind(mode)
        .bind(op_id)
        .bind(area_scope)
        .fetch_one(&mut *conn)
        .await?;

    let raw_cells = sqlx::query_as::<_, RawAreaCellRow>(
        r#"
        SELECT
            a.label AS area_label,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL)::BIGINT AS total_targets,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_SHELTER')::BIGINT AS verified_shelter,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND pos.status IN ('VERIFIED_ASSEMBLY', 'VERIFIED_DEPARTED', 'VERIFIED_ELSEWHERE', 'VERIFIED_CHECKED_OUT', 'VERIFIED_RETURNED'))::BIGINT AS verified_other,
            COUNT(*) FILTER (WHERE ot.excluded_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE AND COALESCE(pos.status, 'UNKNOWN') = 'UNKNOWN')::BIGINT AS unknown
        FROM operation_targets ot
        JOIN areas a ON a.community_id = ot.community_id AND a.id = ot.area_id_snapshot
        LEFT JOIN person_operation_state pos
          ON pos.operation_id = ot.operation_id AND pos.resident_id = ot.resident_id
        WHERE ot.community_id = $1
          AND ot.operation_id = $2
          AND ($3::UUID IS NULL OR ot.area_id_snapshot = $3)
        GROUP BY a.label
        ORDER BY a.label ASC
        "#,
    )
    .bind(community_id)
    .bind(op_id)
    .bind(area_scope)
    .fetch_all(&mut *conn)
    .await?;

    let mut any_suppressed = false;
    let area_breakdown = raw_cells
        .into_iter()
        .map(|c| {
            let (total_targets, s1) = suppress_small(c.total_targets, external);
            let (verified_shelter, s2) = suppress_small(c.verified_shelter, external);
            let (verified_other, s3) = suppress_small(c.verified_other, external);
            let (unknown, s4) = suppress_small(c.unknown, external);
            let cell_sup = s1 || s2 || s3 || s4;
            if cell_sup {
                any_suppressed = true;
            }
            AreaEvaluationCellDto {
                area_label: c.area_label,
                total_targets,
                verified_shelter,
                verified_other,
                unknown,
                suppressed: cell_sup,
            }
        })
        .collect();

    Ok((
        EvaluationMetricsDto {
            initial_targets_count: counts.initial_targets_count,
            active_targets_count: counts.active_targets_count,
            verified_shelter: counts.verified_shelter,
            verified_assembly: counts.verified_assembly,
            verified_departed: counts.verified_departed,
            verified_elsewhere: counts.verified_elsewhere,
            verified_checked_out: counts.verified_checked_out,
            verified_returned: counts.verified_returned,
            reported_unverified: counts.reported_unverified,
            unknown: counts.unknown,
            conflicts: counts.conflicts,
            unlisted_visitors_unmatched,
            unmet_needs_open,
            help_requests_open,
            recovery_cases_open,
            recovery_cases_resolved,
            recovery_cases_closed,
            area_breakdown,
        },
        any_suppressed,
    ))
}

pub async fn get_operation_evaluation(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Query(query): Query<EvaluationQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationEvaluationDto>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Ringkasan evaluasi operasi hanya untuk koordinator atau petugas berwenang."
                .to_string(),
        ));
    }

    let op_meta: Option<(String, String)> =
        sqlx::query_as("SELECT mode, status FROM operations WHERE community_id = $1 AND id = $2")
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&state.db)
            .await?;
    let Some((mode, op_status)) = op_meta else {
        return Err(AppError::NotFound);
    };

    let area_scope = if member.is_desa_coordinator() {
        None
    } else if member.role == "coordinator" {
        // RT coordinator: the operation must actually contain an active target in their area,
        // otherwise the operation is out of scope and no aggregate may be disclosed.
        if !crate::api::scope::can_read_operation(&state.db, &member, &mode, op_id).await? {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Operasi ini di luar wilayah kewenangan Anda.".to_string(),
            ));
        }
        member.area_id
    } else {
        let can_read = member
            .has_scoped_capability(
                &state.db,
                "manage_operation",
                Some(&mode),
                member.area_id,
                None,
                Some(op_id),
            )
            .await?
            || member
                .has_scoped_capability(
                    &state.db,
                    "manage_recovery",
                    Some(&mode),
                    member.area_id,
                    None,
                    Some(op_id),
                )
                .await?;
        if !can_read {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak berwenang melihat evaluasi operasi ini.".to_string(),
            ));
        }
        member.area_id
    };

    let external = query.external.unwrap_or(false);
    let live = query.live.unwrap_or(false);
    if let Some(sv) = query.snapshot_version {
        if sv < 1 {
            return Err(AppError::InvalidInput(
                "snapshot_version minimal 1.".to_string(),
            ));
        }
        if live {
            return Err(AppError::InvalidInput(
                "Parameter live=true tidak dapat digabung dengan snapshot_version.".to_string(),
            ));
        }
    }

    let mut conn = state.db.acquire().await?;

    #[derive(sqlx::FromRow)]
    struct StoredEvaluationRow {
        snapshot_version: i64,
        as_of: OffsetDateTime,
        aggregate_metrics: serde_json::Value,
        small_cell_suppressed: bool,
        notes: Option<String>,
    }

    if !live {
        let saved_row = if let Some(sv) = query.snapshot_version {
            let row = sqlx::query_as::<_, StoredEvaluationRow>(
                r#"
                SELECT snapshot_version, as_of, aggregate_metrics, small_cell_suppressed, notes
                FROM operation_evaluations
                WHERE community_id = $1 AND operation_id = $2 AND snapshot_version = $3
                LIMIT 1
                "#,
            )
            .bind(member.community_id)
            .bind(op_id)
            .bind(sv)
            .fetch_optional(&mut *conn)
            .await?;
            if row.is_none() {
                return Err(AppError::NotFound);
            }
            row
        } else {
            sqlx::query_as::<_, StoredEvaluationRow>(
                r#"
                SELECT snapshot_version, as_of, aggregate_metrics, small_cell_suppressed, notes
                FROM operation_evaluations
                WHERE community_id = $1 AND operation_id = $2
                ORDER BY snapshot_version DESC
                LIMIT 1
                "#,
            )
            .bind(member.community_id)
            .bind(op_id)
            .fetch_optional(&mut *conn)
            .await?
        };

        if let Some(saved) = saved_row {
            let enforce_suppression = external || saved.small_cell_suppressed;
            if let Ok(stored_payload) =
                serde_json::from_value::<StoredEvaluationPayload>(saved.aggregate_metrics)
            {
                let scoped_metrics_opt = match area_scope {
                    None => Some(stored_payload.overall),
                    Some(rt_area) => {
                        if stored_payload.per_area_raw.is_empty() {
                            None
                        } else {
                            let mut slice = stored_payload
                                .per_area_raw
                                .into_iter()
                                .find(|entry| entry.area_id == rt_area)
                                .map(|entry| entry.metrics)
                                .unwrap_or(EvaluationMetricsDto {
                                    initial_targets_count: 0,
                                    active_targets_count: 0,
                                    verified_shelter: 0,
                                    verified_assembly: 0,
                                    verified_departed: 0,
                                    verified_elsewhere: 0,
                                    verified_checked_out: 0,
                                    verified_returned: 0,
                                    reported_unverified: 0,
                                    unknown: 0,
                                    conflicts: 0,
                                    unlisted_visitors_unmatched: None,
                                    unmet_needs_open: 0,
                                    help_requests_open: 0,
                                    recovery_cases_open: 0,
                                    recovery_cases_resolved: 0,
                                    recovery_cases_closed: 0,
                                    area_breakdown: Vec::new(),
                                });
                            slice.unlisted_visitors_unmatched = None;
                            Some(slice)
                        }
                    }
                };

                if let Some(mut metrics) = scoped_metrics_opt {
                    let suppressed =
                        apply_external_suppression_to_metrics(&mut metrics, enforce_suppression);
                    // Snapshot notes are authored for the whole operation, so an area-scoped (RT)
                    // caller must never receive them.
                    let notes = if area_scope.is_some() {
                        None
                    } else {
                        saved.notes
                    };
                    return Ok((
                        StatusCode::OK,
                        Json(wrap_response(
                            OperationEvaluationDto {
                                operation_id: op_id,
                                mode,
                                operation_status: op_status,
                                snapshot_version: Some(saved.snapshot_version),
                                small_cell_suppressed: suppressed,
                                external_view: enforce_suppression,
                                notes,
                                as_of: format_utc(saved.as_of),
                                metrics,
                                disclaimer:
                                    "Ringkasan dihitung dari data otoritatif; bukan klaim keselamatan.",
                            },
                            state.magma_mode,
                            Some(member.scope_epoch),
                        )),
                    ));
                }
            }
        }
    }

    // Live preview (either no saved snapshot exists yet, or `?live=true` was explicitly requested):
    // `snapshot_version` and `notes` are intentionally `None` so live metrics never claim to belong
    // to an older persisted snapshot version.
    let (metrics, suppressed) = compute_evaluation_metrics_tx(
        &mut conn,
        member.community_id,
        op_id,
        &mode,
        area_scope,
        external,
    )
    .await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            OperationEvaluationDto {
                operation_id: op_id,
                mode,
                operation_status: op_status,
                snapshot_version: None,
                small_cell_suppressed: suppressed,
                external_view: external,
                notes: None,
                as_of: format_utc(OffsetDateTime::now_utc()),
                metrics,
                disclaimer: "Ringkasan dihitung dari data otoritatif; bukan klaim keselamatan.",
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_operation_evaluation(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(op_id): Path<Uuid>,
    Json(req): Json<CreateEvaluationRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<OperationEvaluationDto>>), AppError> {
    let notes = req
        .notes
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);
    if notes.as_deref().is_some_and(|n| n.chars().count() > 500) {
        return Err(AppError::InvalidInput(
            "notes maksimal 500 karakter.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let op_meta: Option<(String, String)> = sqlx::query_as(
        "SELECT mode, status FROM operations WHERE community_id = $1 AND id = $2 FOR UPDATE",
    )
    .bind(member.community_id)
    .bind(op_id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((mode, op_status)) = op_meta else {
        return Err(AppError::NotFound);
    };

    let authorized = member.is_desa_coordinator()
        || member
            .has_scoped_capability_exec(
                &mut *tx,
                "manage_operation",
                Some(&mode),
                None,
                None,
                Some(op_id),
            )
            .await?
        || member
            .has_scoped_capability_exec(
                &mut *tx,
                "manage_recovery",
                Some(&mode),
                None,
                None,
                Some(op_id),
            )
            .await?;
    if !authorized {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa / pemegang grant operasi yang dapat menyimpan snapshot evaluasi."
                .to_string(),
        ));
    }

    let external = req.external_suppressed.unwrap_or(false);
    let (raw_overall, _) =
        compute_evaluation_metrics_tx(&mut tx, member.community_id, op_id, &mode, None, false)
            .await?;

    let op_areas: Vec<Uuid> = sqlx::query_scalar(
        r#"
        SELECT DISTINCT area_id_snapshot
        FROM operation_targets
        WHERE community_id = $1 AND operation_id = $2
        ORDER BY area_id_snapshot ASC
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .fetch_all(&mut *tx)
    .await?;

    let mut per_area_raw = Vec::with_capacity(op_areas.len());
    for aid in op_areas {
        let (area_metrics, _) = compute_evaluation_metrics_tx(
            &mut tx,
            member.community_id,
            op_id,
            &mode,
            Some(aid),
            false,
        )
        .await?;
        per_area_raw.push(StoredAreaEvaluation {
            area_id: aid,
            metrics: area_metrics,
        });
    }

    let mut response_metrics = raw_overall.clone();
    let suppressed = apply_external_suppression_to_metrics(&mut response_metrics, external);
    let stored_overall = if external {
        response_metrics.clone()
    } else {
        raw_overall
    };
    let stored_payload = StoredEvaluationPayload {
        overall: stored_overall,
        per_area_raw,
    };

    let max_ver: Option<i64> = sqlx::query_scalar(
        "SELECT MAX(snapshot_version) FROM operation_evaluations WHERE operation_id = $1",
    )
    .bind(op_id)
    .fetch_one(&mut *tx)
    .await?;
    let next_ver = max_ver.unwrap_or(0) + 1;
    let now = OffsetDateTime::now_utc();
    let metrics_json = serde_json::to_value(&stored_payload).map_err(|_| {
        AppError::ServiceUnavailable("Gagal serialisasi metrik evaluasi.".to_string())
    })?;

    sqlx::query(
        r#"
        INSERT INTO operation_evaluations (
            id, community_id, operation_id, mode, snapshot_version, as_of,
            aggregate_metrics, small_cell_suppressed, notes, reviewer_id, created_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $6)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(op_id)
    .bind(&mode)
    .bind(next_ver)
    .bind(now)
    .bind(&metrics_json)
    .bind(suppressed)
    .bind(&notes)
    .bind(member.account_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'operation.evaluation_snapshot', 'operation', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(op_id)
    .bind(format!("snapshot v{next_ver}"))
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            OperationEvaluationDto {
                operation_id: op_id,
                mode,
                operation_status: op_status,
                snapshot_version: Some(next_ver),
                small_cell_suppressed: suppressed,
                external_view: external,
                notes,
                as_of: format_utc(now),
                metrics: response_metrics,
                disclaimer: "Ringkasan dihitung dari data otoritatif; bukan klaim keselamatan.",
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
