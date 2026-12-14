use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use time::OffsetDateTime;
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

#[derive(Debug, Deserialize, Default)]
pub struct ListContingencyQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct JournalMappingDto {
    pub id: Uuid,
    pub operation_id: Uuid,
    pub approved_by: Uuid,
    pub reason: String,
    pub approved_at: String,
}

#[derive(Debug, Serialize)]
pub struct ContingencyJournalDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub authority_ref: String,
    pub authority_source: String,
    pub authority_observed_at: String,
    pub actor_id: Uuid,
    pub status: String,
    pub created_at: String,
    pub mapping: Option<JournalMappingDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct ContingencyJoinRow {
    id: Uuid,
    community_id: Uuid,
    mode: String,
    authority_ref: String,
    authority_source: String,
    authority_observed_at: OffsetDateTime,
    actor_id: Uuid,
    status: String,
    created_at: OffsetDateTime,
    mapping_id: Option<Uuid>,
    mapping_operation_id: Option<Uuid>,
    mapping_approved_by: Option<Uuid>,
    mapping_reason: Option<String>,
    mapping_approved_at: Option<OffsetDateTime>,
}

impl ContingencyJoinRow {
    fn into_dto(self) -> ContingencyJournalDto {
        let mapping = match (
            self.mapping_id,
            self.mapping_operation_id,
            self.mapping_approved_by,
            self.mapping_reason,
            self.mapping_approved_at,
        ) {
            (Some(id), Some(operation_id), Some(approved_by), Some(reason), Some(approved_at)) => {
                Some(JournalMappingDto {
                    id,
                    operation_id,
                    approved_by,
                    reason,
                    approved_at: format_utc(approved_at),
                })
            }
            _ => None,
        };
        ContingencyJournalDto {
            id: self.id,
            community_id: self.community_id,
            mode: self.mode,
            authority_ref: self.authority_ref,
            authority_source: self.authority_source,
            authority_observed_at: format_utc(self.authority_observed_at),
            actor_id: self.actor_id,
            status: self.status,
            created_at: format_utc(self.created_at),
            mapping,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct MapContingencyRequest {
    pub operation_id: Uuid,
    pub reason: String,
}

pub async fn list_contingency_journals(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListContingencyQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ContingencyJournalDto>>>), AppError> {
    member.require_coordinator()?;

    let mode = match query
        .mode
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(parse_cycle_mode(Some(raw))?.to_string()),
        None => None,
    };
    let status = match query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(s) => {
            if !matches!(s, "PROVISIONAL" | "MAPPED" | "REJECTED") {
                return Err(AppError::InvalidInput(
                    "status kontingensi tidak valid.".to_string(),
                ));
            }
            Some(s.to_string())
        }
        None => None,
    };
    let limit = query.limit.unwrap_or(50).clamp(1, 200);

    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };

    let rows = sqlx::query_as::<_, ContingencyJoinRow>(
        r#"
        SELECT
            cj.id,
            cj.community_id,
            cj.mode,
            cj.authority_ref,
            cj.authority_source,
            cj.authority_observed_at,
            cj.actor_id,
            cj.status,
            cj.created_at,
            jm.id AS mapping_id,
            jm.operation_id AS mapping_operation_id,
            jm.approved_by AS mapping_approved_by,
            jm.reason AS mapping_reason,
            jm.approved_at AS mapping_approved_at
        FROM contingency_journals cj
        LEFT JOIN journal_mappings jm ON jm.journal_id = cj.id
        WHERE cj.community_id = $1
          AND ($2::text IS NULL OR cj.mode = $2)
          AND ($3::text IS NULL OR cj.status = $3)
          AND (
              $4::bool
              OR cj.actor_id = $5
              OR (
                  $6::uuid IS NOT NULL
                  AND EXISTS (
                      SELECT 1 FROM memberships m
                      WHERE m.community_id = cj.community_id
                        AND m.account_id = cj.actor_id
                        AND m.area_id = $6
                        AND m.active = TRUE
                  )
              )
          )
        ORDER BY cj.created_at DESC
        LIMIT $7
        "#,
    )
    .bind(member.community_id)
    .bind(mode.as_deref())
    .bind(status.as_deref())
    .bind(is_desa_coord)
    .bind(member.account_id)
    .bind(rt_area_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let dtos = rows.into_iter().map(ContingencyJoinRow::into_dto).collect();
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
struct ContingencyJournalLockRow {
    id: Uuid,
    mode: String,
    authority_ref: String,
    authority_source: String,
    authority_observed_at: OffsetDateTime,
    actor_id: Uuid,
    status: String,
    created_at: OffsetDateTime,
}

pub async fn map_contingency_journal(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(journal_id): Path<Uuid>,
    Json(req): Json<MapContingencyRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ContingencyJournalDto>>), AppError> {
    member.require_coordinator()?;

    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 500 {
        return Err(AppError::InvalidInput(
            "reason pemetaan kontingensi wajib diisi (1-500 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let journal = sqlx::query_as::<_, ContingencyJournalLockRow>(
        r#"
        SELECT id, mode, authority_ref, authority_source, authority_observed_at, actor_id, status, created_at
        FROM contingency_journals
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(journal_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(ContingencyJournalLockRow {
        id,
        mode,
        authority_ref,
        authority_source,
        authority_observed_at,
        actor_id,
        status,
        created_at,
    }) = journal
    else {
        return Err(AppError::NotFound);
    };

    if status != "PROVISIONAL" {
        return Err(AppError::Conflict(
            "CONTINGENCY_ALREADY_PROCESSED",
            format!("Jurnal kontingensi sudah berstatus {status}."),
        ));
    }

    let op_info: Option<(String, String)> =
        sqlx::query_as("SELECT mode, status FROM operations WHERE id = $1 AND community_id = $2")
            .bind(req.operation_id)
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;

    let Some((op_mode, op_status)) = op_info else {
        return Err(AppError::NotFound);
    };
    if op_mode != mode {
        return Err(AppError::InvalidInput(format!(
            "Mode operasi ({op_mode}) tidak cocok dengan mode jurnal kontingensi ({mode})."
        )));
    }
    if op_status == "CLOSED" {
        return Err(AppError::Conflict(
            "OPERATION_CLOSED",
            "Jurnal kontingensi tidak dapat dipetakan ke operasi yang sudah ditutup.".to_string(),
        ));
    }

    if !member.is_desa_coordinator() {
        let rt_area_id = if member.is_rt_coordinator() {
            let Some(rt_area) = member.area_id else {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Koordinator RT tanpa area tidak berwenang memetakan jurnal kontingensi."
                        .to_string(),
                ));
            };
            Some(rt_area)
        } else if member.role == "volunteer" {
            None
        } else {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak berwenang memetakan jurnal kontingensi.".to_string(),
            ));
        };

        let journal_in_scope: bool = actor_id == member.account_id
            || match member.area_id {
                Some(caller_area) => {
                    sqlx::query_scalar(
                        r#"
                    SELECT EXISTS(
                        SELECT 1 FROM memberships m
                        WHERE m.community_id = $1
                          AND m.account_id = $2
                          AND m.area_id = $3
                          AND m.active = TRUE
                    )
                    "#,
                    )
                    .bind(member.community_id)
                    .bind(actor_id)
                    .bind(caller_area)
                    .fetch_one(&mut *tx)
                    .await?
                }
                None => false,
            };

        let has_op_grant: bool = sqlx::query_scalar(
            r#"
            SELECT EXISTS(
                SELECT 1 FROM staff_grants g
                WHERE g.community_id = $1
                  AND g.membership_id = $2
                  AND g.mode = $3
                  AND g.revoked_at IS NULL
                  AND (g.expires_at IS NULL OR g.expires_at > NOW())
                  AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                  AND g.capability IN ('contingency_record', 'manage_operation')
                  AND (g.operation_id IS NULL OR g.operation_id = $4)
                  AND ($5::UUID IS NULL OR g.area_id IS NULL OR g.area_id = $5)
                  AND (
                      g.site_id IS NULL
                      OR EXISTS (
                          SELECT 1 FROM operation_sites os
                          WHERE os.community_id = g.community_id
                            AND os.operation_id = $4
                            AND os.site_id = g.site_id
                      )
                  )
                  AND (
                      COALESCE(g.area_id, $5::UUID) IS NULL
                      OR EXISTS (
                          SELECT 1 FROM operation_targets ot
                          WHERE ot.community_id = g.community_id
                            AND ot.operation_id = $4
                            AND ot.area_id_snapshot = COALESCE(g.area_id, $5::UUID)
                            AND ot.excluded_at IS NULL
                      )
                  )
            )
            "#,
        )
        .bind(member.community_id)
        .bind(member.membership_id)
        .bind(&mode)
        .bind(req.operation_id)
        .bind(rt_area_id)
        .fetch_one(&mut *tx)
        .await?;

        if !journal_in_scope || !has_op_grant {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak berwenang memetakan jurnal kontingensi untuk wilayah atau operasi ini."
                    .to_string(),
            ));
        }
    }

    let mapping_id = Uuid::new_v4();
    let approved_at: OffsetDateTime = sqlx::query_scalar(
        r#"
        INSERT INTO journal_mappings (id, journal_id, operation_id, approved_by, reason)
        VALUES ($1, $2, $3, $4, $5)
        RETURNING approved_at
        "#,
    )
    .bind(mapping_id)
    .bind(id)
    .bind(req.operation_id)
    .bind(member.account_id)
    .bind(reason)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query("UPDATE contingency_journals SET status = 'MAPPED' WHERE id = $1")
        .bind(id)
        .execute(&mut *tx)
        .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'contingency.map', 'contingency_journal', $4, $5, 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &mode,
            entity_kind: "contingency_journal",
            entity_id: id,
            op: "upsert",
            entity_version: None,
            scope_area_id: None,
            scope_operation_id: Some(req.operation_id),
            scope_site_id: None,
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, &mode, seq, "contingency_journal", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            ContingencyJournalDto {
                id,
                community_id: member.community_id,
                mode,
                authority_ref,
                authority_source,
                authority_observed_at: format_utc(authority_observed_at),
                actor_id,
                status: "MAPPED".to_string(),
                created_at: format_utc(created_at),
                mapping: Some(JournalMappingDto {
                    id: mapping_id,
                    operation_id: req.operation_id,
                    approved_by: member.account_id,
                    reason: reason.to_string(),
                    approved_at: format_utc(approved_at),
                }),
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize, Default)]
pub struct ListReviewsQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub kind: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize, sqlx::FromRow)]
pub struct ReviewEvidenceDto {
    pub review_id: Uuid,
    pub evidence_kind: String,
    pub evidence_id: Uuid,
    pub selected: bool,
}

#[derive(Debug, Serialize)]
pub struct ReviewCaseDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub kind: String,
    pub subject_kind: String,
    pub subject_id: Uuid,
    pub expected_version: Option<i64>,
    pub status: String,
    pub assigned_reviewer_id: Option<Uuid>,
    pub disposition: Option<String>,
    pub disposition_reason: Option<String>,
    pub correction_event_id: Option<Uuid>,
    pub version: i64,
    pub created_at: String,
    pub resolved_at: Option<String>,
    pub evidence: Vec<ReviewEvidenceDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct ReviewCaseRow {
    id: Uuid,
    community_id: Uuid,
    mode: String,
    kind: String,
    subject_kind: String,
    subject_id: Uuid,
    expected_version: Option<i64>,
    status: String,
    assigned_reviewer_id: Option<Uuid>,
    disposition: Option<String>,
    disposition_reason: Option<String>,
    correction_event_id: Option<Uuid>,
    version: i64,
    created_at: OffsetDateTime,
    resolved_at: Option<OffsetDateTime>,
}

impl ReviewCaseRow {
    fn into_dto(self, evidence: Vec<ReviewEvidenceDto>) -> ReviewCaseDto {
        ReviewCaseDto {
            id: self.id,
            community_id: self.community_id,
            mode: self.mode,
            kind: self.kind,
            subject_kind: self.subject_kind,
            subject_id: self.subject_id,
            expected_version: self.expected_version,
            status: self.status,
            assigned_reviewer_id: self.assigned_reviewer_id,
            disposition: self.disposition,
            disposition_reason: self.disposition_reason,
            correction_event_id: self.correction_event_id,
            version: self.version,
            created_at: format_utc(self.created_at),
            resolved_at: self.resolved_at.map(format_utc),
            evidence,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct ResolveReviewRequest {
    pub disposition: String,
    pub reason: String,
    pub selected_evidence_id: Option<Uuid>,
    #[serde(default)]
    pub selected_evidence_ids: Vec<Uuid>,
    pub operation_id: Option<Uuid>,
    pub version: Option<i64>,
}

pub async fn list_review_cases(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListReviewsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ReviewCaseDto>>>), AppError> {
    member.require_coordinator()?;

    let mode = match query
        .mode
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(parse_cycle_mode(Some(raw))?.to_string()),
        None => None,
    };
    let status = match query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(s) => {
            if !matches!(s, "OPEN" | "ASSIGNED" | "RESOLVED") {
                return Err(AppError::InvalidInput(
                    "status review case tidak valid.".to_string(),
                ));
            }
            Some(s.to_string())
        }
        None => None,
    };
    let kind = match query
        .kind
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(k) => {
            if !matches!(
                k,
                "whereabouts_conflict"
                    | "expired_lease"
                    | "contingency_mapping"
                    | "paper_transcription"
                    | "visitor_match"
                    | "priority_rule_change"
            ) {
                return Err(AppError::InvalidInput(
                    "kind review case tidak valid.".to_string(),
                ));
            }
            Some(k.to_string())
        }
        None => None,
    };
    let limit = query.limit.unwrap_or(50).clamp(1, 200);

    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };

    let cases = sqlx::query_as::<_, ReviewCaseRow>(
        r#"
        SELECT
            rc.id, rc.community_id, rc.mode, rc.kind, rc.subject_kind, rc.subject_id, rc.expected_version,
            rc.status, rc.assigned_reviewer_id, rc.disposition, rc.disposition_reason,
            rc.correction_event_id, rc.version, rc.created_at, rc.resolved_at
        FROM review_cases rc
        WHERE rc.community_id = $1
          AND ($2::text IS NULL OR rc.mode = $2)
          AND ($3::text IS NULL OR rc.status = $3)
          AND ($4::text IS NULL OR rc.kind = $4)
          AND (
              $5::bool
              OR rc.assigned_reviewer_id = $6
              OR (
                  $7::uuid IS NOT NULL
                  AND (
                      (
                          rc.subject_kind = 'resident'
                          AND EXISTS (
                              SELECT 1 FROM residents r
                              JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                              WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $7
                          )
                      )
                      OR (
                          rc.subject_kind = 'household'
                          AND EXISTS (
                              SELECT 1 FROM households h
                              WHERE h.community_id = rc.community_id AND h.id = rc.subject_id AND h.area_id = $7
                          )
                      )
                      OR (
                          rc.subject_kind = 'help_request'
                          AND EXISTS (
                              SELECT 1 FROM help_requests hr
                              LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
                              LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                              LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                              WHERE hr.community_id = rc.community_id AND hr.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $7
                          )
                      )
                      OR (
                          rc.subject_kind = 'task'
                          AND EXISTS (
                              SELECT 1 FROM tasks t
                              LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                              LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                              LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                              WHERE t.community_id = rc.community_id AND t.id = rc.subject_id AND COALESCE(h.area_id, h_res.area_id) = $7
                          )
                      )
                      OR (
                          rc.subject_kind = 'person_operation_state'
                          AND EXISTS (
                              SELECT 1 FROM residents r
                              JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                              WHERE r.community_id = rc.community_id AND r.id = rc.subject_id AND h.area_id = $7
                          )
                      )
                  )
              )
          )
        ORDER BY rc.created_at DESC
        LIMIT $8
        "#,
    )
    .bind(member.community_id)
    .bind(mode.as_deref())
    .bind(status.as_deref())
    .bind(kind.as_deref())
    .bind(is_desa_coord)
    .bind(member.account_id)
    .bind(rt_area_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let case_ids: Vec<Uuid> = cases.iter().map(|c| c.id).collect();
    let evidence_rows = if case_ids.is_empty() {
        Vec::new()
    } else {
        sqlx::query_as::<_, ReviewEvidenceDto>(
            r#"
            SELECT review_id, evidence_kind, evidence_id, selected
            FROM review_evidence
            WHERE review_id = ANY($1)
            ORDER BY evidence_kind ASC, evidence_id ASC
            "#,
        )
        .bind(&case_ids)
        .fetch_all(&state.db)
        .await?
    };

    let dtos = cases
        .into_iter()
        .map(|case| {
            let cid = case.id;
            let attached: Vec<ReviewEvidenceDto> = evidence_rows
                .iter()
                .filter(|e| e.review_id == cid)
                .map(|e| ReviewEvidenceDto {
                    review_id: e.review_id,
                    evidence_kind: e.evidence_kind.clone(),
                    evidence_id: e.evidence_id,
                    selected: e.selected,
                })
                .collect();
            case.into_dto(attached)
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
struct SelectedObservationRow {
    id: Uuid,
    operation_id: Uuid,
    resident_id: Uuid,
    kind: String,
    site_id: Option<Uuid>,
    area_id: Option<Uuid>,
    observed_at: OffsetDateTime,
}

pub async fn resolve_review_case(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(review_id): Path<Uuid>,
    Json(req): Json<ResolveReviewRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ReviewCaseDto>>), AppError> {
    member.require_coordinator()?;

    let disposition = req.disposition.trim();
    if disposition.is_empty() || disposition.chars().count() > 64 {
        return Err(AppError::InvalidInput(
            "disposition review wajib diisi (1-64 karakter).".to_string(),
        ));
    }
    let reason = req.reason.trim();
    if reason.is_empty() || reason.chars().count() > 500 {
        return Err(AppError::InvalidInput(
            "reason resolusi review wajib diisi (1-500 karakter).".to_string(),
        ));
    }

    let mut selected_ids = req.selected_evidence_ids;
    if let Some(single) = req.selected_evidence_id {
        if !selected_ids.contains(&single) {
            selected_ids.push(single);
        }
    }

    let mut tx = state.db.begin().await?;

    let case = sqlx::query_as::<_, ReviewCaseRow>(
        r#"
        SELECT
            id, community_id, mode, kind, subject_kind, subject_id, expected_version,
            status, assigned_reviewer_id, disposition, disposition_reason,
            correction_event_id, version, created_at, resolved_at
        FROM review_cases
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(review_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(case) = case else {
        return Err(AppError::NotFound);
    };

    if !member.is_desa_coordinator() && case.assigned_reviewer_id != Some(member.account_id) {
        let in_rt_scope: bool = match member.area_id {
            Some(rt_area) => {
                sqlx::query_scalar(
                    r#"
                    SELECT
                        ($2 = 'resident' AND EXISTS (
                            SELECT 1 FROM residents r
                            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                            WHERE r.community_id = $1 AND r.id = $3 AND h.area_id = $4
                        ))
                        OR ($2 = 'household' AND EXISTS (
                            SELECT 1 FROM households h
                            WHERE h.community_id = $1 AND h.id = $3 AND h.area_id = $4
                        ))
                        OR ($2 = 'help_request' AND EXISTS (
                            SELECT 1 FROM help_requests hr
                            LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
                            LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                            LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                            WHERE hr.community_id = $1 AND hr.id = $3 AND COALESCE(h.area_id, h_res.area_id) = $4
                        ))
                        OR ($2 = 'task' AND EXISTS (
                            SELECT 1 FROM tasks t
                            LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                            LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                            LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                            WHERE t.community_id = $1 AND t.id = $3 AND COALESCE(h.area_id, h_res.area_id) = $4
                        ))
                        OR ($2 = 'person_operation_state' AND EXISTS (
                            SELECT 1 FROM residents r
                            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                            WHERE r.community_id = $1 AND r.id = $3 AND h.area_id = $4
                        ))
                    "#,
                )
                .bind(member.community_id)
                .bind(&case.subject_kind)
                .bind(case.subject_id)
                .bind(rt_area)
                .fetch_one(&mut *tx)
                .await?
            }
            None => false,
        };
        if !in_rt_scope {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak berwenang menyelesaikan review case di luar wilayah Anda.".to_string(),
            ));
        }
    }

    if let Some(expected_ver) = req.version {
        if expected_ver != case.version {
            return Err(AppError::Conflict(
                "VERSION_CONFLICT",
                format!(
                    "Versi review case tidak cocok (diharapkan {expected_ver}, aktual {}).",
                    case.version
                ),
            ));
        }
    }
    if case.status == "RESOLVED" {
        return Err(AppError::Conflict(
            "REVIEW_ALREADY_RESOLVED",
            "Review case ini sudah diselesaikan.".to_string(),
        ));
    }

    let existing_evidence = sqlx::query_as::<_, ReviewEvidenceDto>(
        r#"
        SELECT review_id, evidence_kind, evidence_id, selected
        FROM review_evidence
        WHERE review_id = $1
        ORDER BY evidence_kind ASC, evidence_id ASC
        FOR UPDATE
        "#,
    )
    .bind(case.id)
    .fetch_all(&mut *tx)
    .await?;

    for sid in &selected_ids {
        if !existing_evidence.iter().any(|e| e.evidence_id == *sid) {
            return Err(AppError::InvalidInput(format!(
                "evidence_id {sid} tidak terdaftar pada review case ini."
            )));
        }
    }

    if !selected_ids.is_empty() {
        sqlx::query(
            r#"
            UPDATE review_evidence
            SET selected = (evidence_id = ANY($2))
            WHERE review_id = $1
            "#,
        )
        .bind(case.id)
        .bind(&selected_ids)
        .execute(&mut *tx)
        .await?;
    }

    let mut scope_area_id: Option<Uuid> = None;
    let mut scope_operation_id: Option<Uuid> = req.operation_id;

    if case.kind == "whereabouts_conflict" && case.subject_kind == "resident" {
        let selected_obs_id = existing_evidence
            .iter()
            .rev()
            .find(|e| e.evidence_kind == "observation" && selected_ids.contains(&e.evidence_id))
            .map(|e| e.evidence_id);

        if let Some(obs_id) = selected_obs_id {
            let obs = sqlx::query_as::<_, SelectedObservationRow>(
                r#"
                SELECT id, operation_id, resident_id, kind, site_id, area_id, observed_at
                FROM whereabouts_observations
                WHERE id = $1 AND community_id = $2
                "#,
            )
            .bind(obs_id)
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;

            if let Some(obs) = obs {
                if let Some(req_op) = req.operation_id {
                    if req_op != obs.operation_id {
                        return Err(AppError::InvalidInput(
                            "operation_id tidak sesuai dengan observasi bukti yang dipilih."
                                .to_string(),
                        ));
                    }
                }
                let target_op = obs.operation_id;
                scope_operation_id = Some(target_op);
                scope_area_id = obs.area_id;

                // Keep active stays consistent when the selected observation confirms a shelter or other status.
                if obs.kind == "VERIFIED_SHELTER" {
                    if let Some(target_site) = obs.site_id {
                        sqlx::query(
                            r#"
                            UPDATE shelter_stays
                            SET checked_out_at = COALESCE(checked_out_at, NOW())
                            WHERE operation_id = $1 AND resident_id = $2 AND site_id <> $3 AND checked_out_at IS NULL
                            "#,
                        )
                        .bind(target_op)
                        .bind(obs.resident_id)
                        .bind(target_site)
                        .execute(&mut *tx)
                        .await?;

                        let has_target_stay: bool = sqlx::query_scalar(
                            "SELECT EXISTS(SELECT 1 FROM shelter_stays WHERE operation_id = $1 AND resident_id = $2 AND site_id = $3 AND checked_out_at IS NULL)",
                        )
                        .bind(target_op)
                        .bind(obs.resident_id)
                        .bind(target_site)
                        .fetch_one(&mut *tx)
                        .await?;

                        if !has_target_stay {
                            sqlx::query(
                                r#"
                                INSERT INTO shelter_stays (
                                    id, community_id, operation_id, resident_id, site_id,
                                    arrival_observation_id, opened_at
                                )
                                VALUES ($1, $2, $3, $4, $5, $6, $7)
                                ON CONFLICT DO NOTHING
                                "#,
                            )
                            .bind(Uuid::new_v4())
                            .bind(member.community_id)
                            .bind(target_op)
                            .bind(obs.resident_id)
                            .bind(target_site)
                            .bind(obs.id)
                            .bind(obs.observed_at)
                            .execute(&mut *tx)
                            .await?;
                        }
                    }
                } else if matches!(
                    obs.kind.as_str(),
                    "VERIFIED_DEPARTED"
                        | "VERIFIED_ASSEMBLY"
                        | "VERIFIED_ELSEWHERE"
                        | "VERIFIED_RETURNED"
                        | "VERIFIED_SAFE"
                        | "RETURNED_HOME"
                        | "NOT_FOUND"
                ) {
                    sqlx::query(
                        r#"
                        UPDATE shelter_stays
                        SET checked_out_at = COALESCE(checked_out_at, NOW())
                        WHERE operation_id = $1 AND resident_id = $2 AND checked_out_at IS NULL
                        "#,
                    )
                    .bind(target_op)
                    .bind(obs.resident_id)
                    .execute(&mut *tx)
                    .await?;
                }

                let updated_pos: Option<(i64, Uuid)> = sqlx::query_as(
                    r#"
                    UPDATE person_operation_state pos
                    SET status = $3,
                        last_verified_observation_id = $4,
                        conflict = FALSE,
                        version = pos.version + 1,
                        as_of = GREATEST(pos.as_of, $5)
                    FROM operation_targets ot
                    WHERE pos.operation_id = $1
                      AND pos.resident_id = $2
                      AND ot.operation_id = pos.operation_id
                      AND ot.resident_id = pos.resident_id
                    RETURNING pos.version, ot.area_id_snapshot
                    "#,
                )
                .bind(target_op)
                .bind(obs.resident_id)
                .bind(&obs.kind)
                .bind(obs.id)
                .bind(obs.observed_at)
                .fetch_optional(&mut *tx)
                .await?;

                if let Some((pos_ver, pos_area)) = updated_pos {
                    let pos_seq = append_scoped_change_tx(
                        &mut tx,
                        ScopedChangeLogEntry {
                            community_id: member.community_id,
                            mode: &case.mode,
                            entity_kind: "person_operation_state",
                            entity_id: obs.resident_id,
                            op: "upsert",
                            entity_version: Some(pos_ver),
                            scope_area_id: Some(pos_area),
                            scope_operation_id: Some(target_op),
                            scope_site_id: obs.site_id,
                        },
                    )
                    .await?;
                    scope_area_id = Some(pos_area);
                    let _ = pos_seq;
                }
            }
        } else {
            return Err(AppError::InvalidInput(
                "Resolusi konflik keberadaan wajib memilih bukti observasi yang sah.".to_string(),
            ));
        }
    } else if case.kind == "paper_transcription" && case.subject_kind == "resident" {
        let is_rejected = matches!(
            disposition.to_ascii_lowercase().as_str(),
            "reject" | "rejected" | "dismiss" | "dismissed"
        );
        let transcription_id = existing_evidence
            .iter()
            .rev()
            .find(|e| {
                e.evidence_kind == "transcription"
                    && (is_rejected || selected_ids.contains(&e.evidence_id))
            })
            .map(|e| e.evidence_id)
            .ok_or_else(|| {
                AppError::InvalidInput(
                    "Resolusi transkripsi kertas memerlukan bukti yang sah.".to_string(),
                )
            })?;

        #[derive(sqlx::FromRow)]
        struct ReviewTranscriptionRow {
            operation_id: Option<Uuid>,
            operation_in_scope: bool,
            area_id: Uuid,
            need_code: Option<String>,
            observed_at: OffsetDateTime,
        }

        let tx_row = sqlx::query_as::<_, ReviewTranscriptionRow>(
            r#"
            SELECT t.operation_id, (t.operation_id IS NULL OR o.id IS NOT NULL) AS operation_in_scope,
                   t.area_id, t.need_code, t.observed_at
            FROM paper_transcriptions t
            LEFT JOIN operations o
                ON o.id = t.operation_id AND o.community_id = t.community_id AND o.mode = t.mode
            WHERE t.id = $1 AND t.community_id = $2 AND t.mode = $3
              AND t.review_case_id = $4 AND t.subject_kind = 'resident' AND t.subject_id = $5
            "#,
        )
        .bind(transcription_id)
        .bind(case.community_id)
        .bind(&case.mode)
        .bind(case.id)
        .bind(case.subject_id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| {
            AppError::InvalidInput("Bukti transkripsi kertas tidak sesuai dengan kasus.".to_string())
        })?;

        scope_area_id = Some(tx_row.area_id);
        scope_operation_id = tx_row.operation_id.filter(|_| tx_row.operation_in_scope);
        if (!is_rejected && !tx_row.operation_in_scope)
            || req
                .operation_id
                .is_some_and(|id| Some(id) != scope_operation_id)
        {
            return Err(AppError::InvalidInput(
                "Operasi tidak sesuai dengan bukti transkripsi kertas.".to_string(),
            ));
        }

        // The resident_needs projection belongs to operational mode only.
        if !is_rejected && case.mode == "operational" {
            if let Some(need_code) = tx_row.need_code {
                let existing_need: Option<(Uuid, i64)> = sqlx::query_as(
                    r#"
                    SELECT id, version
                    FROM resident_needs
                    WHERE community_id = $1
                      AND resident_id = $2
                      AND need_code = $3
                      AND state IN ('reported', 'verified', 'unknown')
                    FOR UPDATE
                    "#,
                )
                .bind(member.community_id)
                .bind(case.subject_id)
                .bind(&need_code)
                .fetch_optional(&mut *tx)
                .await?;

                let need_ver = if let Some((need_id, cur_ver)) = existing_need {
                    let next_ver = cur_ver + 1;
                    sqlx::query(
                        r#"
                        UPDATE resident_needs
                        SET source_method = 'paper_transcribed',
                            state = 'verified',
                            observed_at = GREATEST(observed_at, $2),
                            reviewed_by = $3,
                            reviewed_at = NOW(),
                            version = $4
                        WHERE id = $1
                        "#,
                    )
                    .bind(need_id)
                    .bind(tx_row.observed_at)
                    .bind(member.account_id)
                    .bind(next_ver)
                    .execute(&mut *tx)
                    .await?;
                    next_ver
                } else {
                    sqlx::query(
                        r#"
                        INSERT INTO resident_needs (
                            id, community_id, resident_id, need_code, source_method, state,
                            observed_at, reviewed_by, reviewed_at
                        )
                        VALUES ($1, $2, $3, $4, 'paper_transcribed', 'verified', $5, $6, NOW())
                        "#,
                    )
                    .bind(Uuid::new_v4())
                    .bind(member.community_id)
                    .bind(case.subject_id)
                    .bind(&need_code)
                    .bind(tx_row.observed_at)
                    .bind(member.account_id)
                    .execute(&mut *tx)
                    .await?;
                    1
                };

                let _ = append_scoped_change_tx(
                    &mut tx,
                    ScopedChangeLogEntry {
                        community_id: member.community_id,
                        mode: &case.mode,
                        entity_kind: "resident",
                        entity_id: case.subject_id,
                        op: "upsert",
                        entity_version: Some(need_ver),
                        scope_area_id: Some(tx_row.area_id),
                        scope_operation_id,
                        scope_site_id: None,
                    },
                )
                .await?;
            }
        }
    }

    let updated_case = sqlx::query_as::<_, ReviewCaseRow>(
        r#"
        UPDATE review_cases
        SET status = 'RESOLVED',
            assigned_reviewer_id = COALESCE(assigned_reviewer_id, $2),
            disposition = $3,
            disposition_reason = $4,
            version = version + 1,
            resolved_at = NOW()
        WHERE id = $1
        RETURNING
            id, community_id, mode, kind, subject_kind, subject_id, expected_version,
            status, assigned_reviewer_id, disposition, disposition_reason,
            correction_event_id, version, created_at, resolved_at
        "#,
    )
    .bind(case.id)
    .bind(member.account_id)
    .bind(disposition)
    .bind(reason)
    .fetch_one(&mut *tx)
    .await?;

    let updated_evidence = sqlx::query_as::<_, ReviewEvidenceDto>(
        r#"
        SELECT review_id, evidence_kind, evidence_id, selected
        FROM review_evidence
        WHERE review_id = $1
        ORDER BY evidence_kind ASC, evidence_id ASC
        "#,
    )
    .bind(case.id)
    .fetch_all(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'review.resolve', 'review_case', $4, $5, 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(case.id)
    .bind(format!("{disposition}: {reason}"))
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &case.mode,
            entity_kind: "review_case",
            entity_id: case.id,
            op: "upsert",
            entity_version: Some(updated_case.version),
            scope_area_id,
            scope_operation_id,
            scope_site_id: None,
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        &case.mode,
        seq,
        "review_case",
        scope_area_id,
    );

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            updated_case.into_dto(updated_evidence),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize, Default)]
pub struct ListHandoversQuery {
    pub status: Option<String>,
    pub operation_id: Option<Uuid>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize, sqlx::FromRow)]
pub(super) struct HandoverRow {
    id: Uuid,
    community_id: Uuid,
    pub(super) operation_id: Option<Uuid>,
    pub(super) site_id: Option<Uuid>,
    outgoing_actor_id: Uuid,
    incoming_actor_id: Uuid,
    pending_manifest: Value,
    unresolved_case_ids: Vec<Uuid>,
    pub(super) status: String,
    created_at: OffsetDateTime,
    acknowledged_at: Option<OffsetDateTime>,
}

#[derive(Debug, Serialize)]
pub struct HandoverDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub operation_id: Option<Uuid>,
    pub site_id: Option<Uuid>,
    pub outgoing_actor_id: Uuid,
    pub incoming_actor_id: Uuid,
    pub pending_manifest: Value,
    pub unresolved_case_ids: Vec<Uuid>,
    pub status: String,
    pub created_at: String,
    pub acknowledged_at: Option<String>,
}

impl HandoverRow {
    fn into_dto(self) -> HandoverDto {
        HandoverDto {
            id: self.id,
            community_id: self.community_id,
            operation_id: self.operation_id,
            site_id: self.site_id,
            outgoing_actor_id: self.outgoing_actor_id,
            incoming_actor_id: self.incoming_actor_id,
            pending_manifest: self.pending_manifest,
            unresolved_case_ids: self.unresolved_case_ids,
            status: self.status,
            created_at: format_utc(self.created_at),
            acknowledged_at: self.acknowledged_at.map(format_utc),
        }
    }
}

const MAX_HANDOVER_CASES: usize = 50;
const MAX_HANDOVER_MANIFEST_ITEMS: usize = 50;
const MAX_HANDOVER_MANIFEST_BYTES: usize = 16 * 1024;
const MAX_HANDOVER_NOTE_CHARS: usize = 160;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HandoverManifestItem {
    pub kind: String,
    pub id: Uuid,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CreateHandoverRequest {
    pub operation_id: Option<Uuid>,
    pub site_id: Option<Uuid>,
    pub incoming_actor_id: Uuid,
    pub pending_manifest: Option<Value>,
    #[serde(default)]
    pub unresolved_case_ids: Vec<Uuid>,
}

#[derive(Debug, Deserialize)]
pub struct AckHandoverRequest {
    pub status: Option<String>,
    pub reason: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct HandoverListRow {
    #[sqlx(flatten)]
    row: HandoverRow,
    mode: String,
}

/// The membership and target being checked for handover authority.
struct HandoverAuthorityQuery<'a> {
    community_id: Uuid,
    membership_id: Uuid,
    role: &'a str,
    area_id: Option<Uuid>,
    mode: &'a str,
    operation_id: Option<Uuid>,
    site_id: Option<Uuid>,
}

/// Returns true when the queried membership currently holds shift authority over the handover
/// target `(operation_id, site_id)` in `mode`.
///
/// Rules:
/// - Desa coordinator holds community-wide handover authority.
/// - Task assignments (`tasks`) never grant shift/site/operation handover authority.
/// - Every non-null grant dimension (`operation_id`, `site_id`, `area_id`) must match the actual
///   handed-over resource (never merely `member.area_id`).
/// - An area-bounded grant or RT coordinator only covers a site with proven active targets/stays
///   in that area, and only covers an operation-wide (`site_id = None`) handover when all active
///   targets of that operation belong exclusively to that area and capability is `manage_operation`.
async fn handover_target_authority<'e, E>(
    exec: E,
    q: HandoverAuthorityQuery<'_>,
) -> Result<bool, AppError>
where
    E: sqlx::PgExecutor<'e>,
{
    let HandoverAuthorityQuery {
        community_id,
        membership_id,
        role,
        area_id,
        mode,
        operation_id,
        site_id,
    } = q;
    if role == "coordinator" && area_id.is_none() {
        return Ok(true);
    }
    if role == "resident" || (operation_id.is_none() && site_id.is_none()) {
        return Ok(false);
    }
    let rt_area_id = if role == "coordinator" {
        let Some(rt_area) = area_id else {
            return Ok(false);
        };
        Some(rt_area)
    } else if role == "volunteer" {
        None
    } else {
        return Ok(false);
    };

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS(
            SELECT 1 FROM staff_grants g
            WHERE g.community_id = $1
              AND g.membership_id = $2
              AND g.mode = $3
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
              AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
              AND g.capability IN ('manage_operation', 'manage_sites', 'verify_whereabouts')
              AND ($6::UUID IS NOT NULL OR g.capability = 'manage_operation')
              AND ($4::UUID IS NULL OR g.area_id IS NULL OR g.area_id = $4)
              AND (g.operation_id IS NULL OR ($5::UUID IS NOT NULL AND g.operation_id = $5))
              AND (g.site_id IS NULL OR ($6::UUID IS NOT NULL AND g.site_id = $6))
              AND (
                  COALESCE(g.area_id, $4::UUID) IS NULL
                  OR (
                      $6::UUID IS NOT NULL
                      AND (
                          EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              JOIN operations ss_op
                                ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                              JOIN operation_targets ot
                                ON ot.community_id = ss.community_id
                               AND ot.operation_id = ss.operation_id
                               AND ot.resident_id = ss.resident_id
                              WHERE ss.community_id = $1
                                AND ss.site_id = $6
                                AND ss_op.mode = $3
                                AND ($5::UUID IS NULL OR ss.operation_id = $5)
                                AND ot.area_id_snapshot = COALESCE(g.area_id, $4::UUID)
                                AND ot.excluded_at IS NULL
                          )
                          OR (
                              $5::UUID IS NOT NULL
                              AND EXISTS (
                                  SELECT 1 FROM operation_sites os
                                  WHERE os.community_id = $1
                                    AND os.operation_id = $5
                                    AND os.site_id = $6
                              )
                              AND EXISTS (
                                  SELECT 1 FROM operation_targets ot
                                  WHERE ot.community_id = $1
                                    AND ot.operation_id = $5
                                    AND ot.area_id_snapshot = COALESCE(g.area_id, $4::UUID)
                                    AND ot.excluded_at IS NULL
                              )
                              AND NOT EXISTS (
                                  SELECT 1 FROM operation_targets ot2
                                  WHERE ot2.community_id = $1
                                    AND ot2.operation_id = $5
                                    AND ot2.area_id_snapshot <> COALESCE(g.area_id, $4::UUID)
                                    AND ot2.excluded_at IS NULL
                              )
                          )
                      )
                  )
                  OR (
                      $6::UUID IS NULL
                      AND $5::UUID IS NOT NULL
                      AND EXISTS (
                          SELECT 1 FROM operation_targets ot
                          WHERE ot.community_id = $1
                            AND ot.operation_id = $5
                            AND ot.area_id_snapshot = COALESCE(g.area_id, $4::UUID)
                            AND ot.excluded_at IS NULL
                      )
                      AND NOT EXISTS (
                          SELECT 1 FROM operation_targets ot2
                          WHERE ot2.community_id = $1
                            AND ot2.operation_id = $5
                            AND ot2.area_id_snapshot <> COALESCE(g.area_id, $4::UUID)
                            AND ot2.excluded_at IS NULL
                      )
                  )
              )
        )
        "#,
    )
    .bind(community_id)
    .bind(membership_id)
    .bind(mode)
    .bind(rt_area_id)
    .bind(operation_id)
    .bind(site_id)
    .fetch_one(exec)
    .await?;
    Ok(allowed)
}

fn parse_and_validate_handover_manifest(
    raw: Option<Value>,
) -> Result<(Value, Vec<HandoverManifestItem>), AppError> {
    let Some(val) = raw else {
        return Ok((Value::Array(Vec::new()), Vec::new()));
    };
    let Value::Array(arr) = val else {
        return Err(AppError::InvalidInput(
            "pending_manifest harus berupa array JSON.".to_string(),
        ));
    };
    if arr.len() > MAX_HANDOVER_MANIFEST_ITEMS {
        return Err(AppError::InvalidInput(format!(
            "pending_manifest maksimal {MAX_HANDOVER_MANIFEST_ITEMS} item."
        )));
    }
    let raw_bytes = serde_json::to_vec(&arr).map_err(|_| {
        AppError::InvalidInput("pending_manifest mengandung JSON tidak valid.".to_string())
    })?;
    if raw_bytes.len() > MAX_HANDOVER_MANIFEST_BYTES {
        return Err(AppError::InvalidInput(format!(
            "Ukuran pending_manifest melebihi batas {MAX_HANDOVER_MANIFEST_BYTES} byte."
        )));
    }

    let mut normalized = Vec::with_capacity(arr.len());
    for item_val in arr {
        let parsed: HandoverManifestItem = serde_json::from_value(item_val).map_err(|_| {
            AppError::InvalidInput(
                "Setiap item pending_manifest wajib memiliki field {kind, id: UUID, note?} yang valid."
                    .to_string(),
            )
        })?;
        let kind = parsed.kind.trim();
        if !matches!(
            kind,
            "site"
                | "help_request"
                | "task"
                | "visitor"
                | "recovery_case"
                | "review_case"
                | "followup_case"
        ) {
            return Err(AppError::InvalidInput(format!(
                "kind pending_manifest '{}' tidak didukung.",
                parsed.kind
            )));
        }
        let note = match parsed.note {
            Some(n) => {
                let trimmed = n.trim();
                if trimmed.is_empty() {
                    None
                } else {
                    if trimmed.chars().count() > MAX_HANDOVER_NOTE_CHARS
                        || trimmed.chars().any(char::is_control)
                    {
                        return Err(AppError::InvalidInput(format!(
                            "note pada pending_manifest maksimal {MAX_HANDOVER_NOTE_CHARS} karakter tanpa karakter kontrol."
                        )));
                    }
                    Some(trimmed.to_string())
                }
            }
            None => None,
        };
        normalized.push(HandoverManifestItem {
            kind: kind.to_string(),
            id: parsed.id,
            note,
        });
    }
    let canonical = serde_json::to_value(&normalized)
        .map_err(|_| AppError::InvalidInput("Gagal menormalisasi pending_manifest.".to_string()))?;
    Ok((canonical, normalized))
}

struct HandoverPartyContext<'a> {
    community_id: Uuid,
    account_id: Uuid,
    membership_id: Uuid,
    role: &'a str,
    area_id: Option<Uuid>,
}

impl HandoverPartyContext<'_> {
    fn is_desa(&self) -> bool {
        self.role == "coordinator" && self.area_id.is_none()
    }

    fn rt_area(&self) -> Option<Uuid> {
        if self.role == "coordinator" {
            self.area_id
        } else {
            None
        }
    }

    fn is_volunteer(&self) -> bool {
        self.role == "volunteer"
    }
}

/// Returns one visibility decision per case, in input order. An empty kind is used
/// only for legacy unresolved_case_ids, whose API accepts untyped case references.
async fn handover_case_access<'e, E>(
    exec: E,
    party: &HandoverPartyContext<'_>,
    mode: &str,
    handover_op_id: Option<Uuid>,
    handover_site_id: Option<Uuid>,
    case_ids: &[Uuid],
    kinds: &[&str],
) -> Result<Vec<bool>, AppError>
where
    E: sqlx::PgExecutor<'e>,
{
    if case_ids.is_empty() {
        return Ok(Vec::new());
    }
    let allowed = sqlx::query_scalar(
        r#"
        SELECT (
            (u.kind IN ('', 'recovery_case') AND EXISTS(
                SELECT 1 FROM recovery_cases rc
                WHERE rc.community_id = $1
                  AND rc.mode = $2
                  AND rc.id = u.cid
                  AND ($4::UUID IS NULL OR rc.source_operation_id = $4)
                  AND (
                      $5::UUID IS NULL
                      OR EXISTS (
                          SELECT 1 FROM shelter_stays ss
                          WHERE ss.community_id = rc.community_id
                            AND ss.operation_id = rc.source_operation_id
                            AND ss.site_id = $5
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
                  AND (
                      $6::BOOL
                      OR ($7::UUID IS NOT NULL AND (rc.area_id = $7 OR rc.assignee_membership_id = $9))
                      OR (
                          ($7::UUID IS NOT NULL OR $8::BOOL)
                          AND (
                              rc.assignee_membership_id = $9
                              OR EXISTS (
                                  SELECT 1 FROM staff_grants g
                                  WHERE g.community_id = rc.community_id
                                    AND g.membership_id = $9
                                    AND g.mode = rc.mode
                                    AND g.revoked_at IS NULL
                                    AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                    AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                    AND g.capability IN ('manage_recovery', 'manage_operation', 'review_conflict')
                                    AND ($7::UUID IS NULL OR rc.area_id = $7)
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
                  )
            ))
            OR (u.kind IN ('', 'followup_case') AND EXISTS(
                SELECT 1 FROM followup_cases fc
                WHERE fc.community_id = $1
                  AND fc.mode = $2
                  AND fc.id = u.cid
                  AND EXISTS (
                      SELECT 1 FROM operations op
                      WHERE op.community_id = fc.community_id AND op.mode = fc.mode
                        AND ($4::UUID IS NULL OR op.id = $4)
                        AND (
                            op.id = fc.context_id
                            OR EXISTS (
                                SELECT 1 FROM tasks t
                                WHERE t.community_id = fc.community_id AND t.mode = fc.mode
                                  AND t.id = fc.task_id AND t.cycle_id = fc.context_id
                                  AND t.operation_id = op.id
                            )
                        )
                        AND ($5::UUID IS NULL OR EXISTS (
                            SELECT 1 FROM shelter_stays ss
                            JOIN residents sr ON sr.community_id = ss.community_id AND sr.id = ss.resident_id
                            WHERE ss.community_id = fc.community_id AND ss.operation_id = op.id
                              AND ss.site_id = $5 AND ss.checked_out_at IS NULL
                              AND ((fc.subject_kind = 'resident' AND sr.id = fc.subject_id)
                                OR (fc.subject_kind = 'household' AND sr.household_id = fc.subject_id))
                        ) OR (fc.subject_kind = 'visitor' AND EXISTS (
                            SELECT 1 FROM visitors v
                            WHERE v.community_id = fc.community_id AND v.id = fc.subject_id
                              AND v.operation_id = op.id AND v.site_id = $5
                        )))
                  )
                  AND (
                      $6::BOOL
                      OR fc.pic_membership_id = $9
                      OR (
                          $7::UUID IS NOT NULL
                          AND (
                              (fc.subject_kind = 'resident' AND EXISTS (
                                  SELECT 1 FROM residents r
                                  JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                                  WHERE r.community_id = fc.community_id AND r.id = fc.subject_id AND h.area_id = $7
                              ))
                              OR (fc.subject_kind = 'household' AND EXISTS (
                                  SELECT 1 FROM households h
                                  WHERE h.community_id = fc.community_id AND h.id = fc.subject_id AND h.area_id = $7
                              ))
                          )
                      )
                      OR (
                          $8::BOOL
                          AND fc.task_id IS NOT NULL
                          AND EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = fc.community_id
                                AND t.id = fc.task_id AND t.mode = fc.mode
                                AND t.assignee_membership_id = $9
                          )
                      )
                  )
            ))
            OR (
                u.kind IN ('', 'review_case') AND ($6::BOOL OR $7::UUID IS NOT NULL)
                AND EXISTS(
                    SELECT 1 FROM review_cases rev
                    WHERE rev.community_id = $1
                      AND rev.mode = $2
                      AND rev.id = u.cid
                      AND EXISTS (
                          SELECT 1 FROM operations op
                          WHERE op.community_id = rev.community_id AND op.mode = rev.mode
                            AND ($4::UUID IS NULL OR op.id = $4)
                            AND (
                                (rev.subject_kind = 'visitor' AND EXISTS (
                                    SELECT 1 FROM visitors v
                                    WHERE v.community_id = rev.community_id AND v.id = rev.subject_id
                                      AND v.operation_id = op.id AND ($5::UUID IS NULL OR v.site_id = $5)
                                ))
                                OR EXISTS (
                                    SELECT 1 FROM review_evidence ev
                                    JOIN whereabouts_observations obs ON obs.id = ev.evidence_id
                                    WHERE ev.review_id = rev.id AND ev.evidence_kind = 'observation'
                                      AND obs.community_id = rev.community_id AND obs.operation_id = op.id
                                      AND ($5::UUID IS NULL OR obs.site_id = $5)
                                )
                                OR ($5::UUID IS NULL AND rev.subject_kind = 'contingency_journal' AND EXISTS (
                                    SELECT 1 FROM journal_mappings jm
                                    JOIN contingency_journals cj ON cj.id = jm.journal_id
                                    WHERE cj.id = rev.subject_id AND cj.community_id = rev.community_id
                                      AND cj.mode = rev.mode AND jm.operation_id = op.id
                                ))
                            )
                      )
                      AND (
                          $6::BOOL
                          OR rev.assigned_reviewer_id = $10
                          OR (
                              $7::UUID IS NOT NULL
                              AND (
                                  (rev.subject_kind IN ('resident', 'person_operation_state') AND EXISTS (
                                      SELECT 1 FROM residents r
                                      JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                                      WHERE r.community_id = rev.community_id AND r.id = rev.subject_id AND h.area_id = $7
                                  ))
                                  OR (rev.subject_kind = 'household' AND EXISTS (
                                      SELECT 1 FROM households h
                                      WHERE h.community_id = rev.community_id AND h.id = rev.subject_id AND h.area_id = $7
                                  ))
                              )
                          )
                      )
                )
            )
        ) AS allowed
        FROM UNNEST($3::uuid[], $11::text[]) WITH ORDINALITY AS u(cid, kind, position)
        ORDER BY u.position
        "#,
    )
    .bind(party.community_id)
    .bind(mode)
    .bind(case_ids)
    .bind(handover_op_id)
    .bind(handover_site_id)
    .bind(party.is_desa())
    .bind(party.rt_area())
    .bind(party.is_volunteer())
    .bind(party.membership_id)
    .bind(party.account_id)
    .bind(kinds)
    .fetch_all(exec)
    .await?;

    Ok(allowed)
}

async fn handover_manifest_access(
    conn: &mut sqlx::PgConnection,
    party: &HandoverPartyContext<'_>,
    mode: &str,
    handover_op_id: Option<Uuid>,
    handover_site_id: Option<Uuid>,
    items: &[HandoverManifestItem],
) -> Result<Vec<bool>, AppError> {
    if items.is_empty() {
        return Ok(Vec::new());
    }
    let kinds: Vec<String> = items.iter().map(|i| i.kind.clone()).collect();
    let ids: Vec<Uuid> = items.iter().map(|i| i.id).collect();

    let allowed = sqlx::query_scalar(
        r#"
        SELECT (
            (
                u.kind = 'site'
                AND ($5::UUID IS NULL OR u.eid = $5)
                AND EXISTS (
                    SELECT 1 FROM sites s
                    WHERE s.community_id = $1
                      AND s.id = u.eid
                      AND (
                          $4::UUID IS NULL
                          OR EXISTS (
                              SELECT 1 FROM operation_sites os
                              WHERE os.community_id = s.community_id
                                AND os.operation_id = $4
                                AND os.site_id = s.id
                          )
                          OR EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              WHERE ss.community_id = s.community_id
                                AND ss.operation_id = $4
                                AND ss.site_id = s.id
                          )
                      )
                )
            )
            OR (
                u.kind = 'visitor'
                AND EXISTS (
                    SELECT 1
                    FROM visitors v
                    LEFT JOIN operations op
                      ON op.community_id = v.community_id AND op.id = v.operation_id
                    LEFT JOIN contingency_journals cj
                      ON cj.community_id = v.community_id AND cj.id = v.journal_id
                    WHERE v.community_id = $1
                      AND v.id = u.eid
                      AND COALESCE(op.mode, cj.mode) = $2
                      AND (op.mode IS NULL OR cj.mode IS NULL OR op.mode = cj.mode)
                      AND ($4::UUID IS NULL OR v.operation_id = $4)
                      AND ($5::UUID IS NULL OR v.site_id = $5)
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
                                    AND ($7::UUID IS NULL OR g.area_id IS NULL OR g.area_id = $7)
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
                )
            )
            OR (
                u.kind = 'help_request'
                AND EXISTS (
                    SELECT 1
                    FROM help_requests hr
                    LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
                    LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
                    LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                    WHERE hr.community_id = $1
                      AND hr.mode = $2
                      AND hr.id = u.eid
                      AND ($4::UUID IS NULL OR hr.operation_id = $4)
                      AND ($5::UUID IS NULL OR EXISTS (
                          SELECT 1 FROM shelter_stays ss
                          JOIN operations op ON op.community_id = ss.community_id AND op.id = ss.operation_id
                          JOIN residents sr ON sr.community_id = ss.community_id AND sr.id = ss.resident_id
                          WHERE ss.community_id = hr.community_id AND ss.operation_id = hr.operation_id
                            AND op.mode = hr.mode AND ss.site_id = $5 AND ss.checked_out_at IS NULL
                            AND ((hr.subject_kind = 'resident' AND sr.id = hr.resident_id)
                              OR (hr.subject_kind = 'household' AND sr.household_id = hr.household_id))
                      ))
                      AND (
                          $6::BOOL
                          OR ($7::UUID IS NOT NULL AND COALESCE(h.area_id, h_res.area_id) = $7)
                          OR (
                              $8::BOOL
                              AND (
                                  EXISTS (
                                      SELECT 1 FROM tasks t
                                      WHERE t.community_id = hr.community_id
                                        AND t.request_id = hr.id AND t.mode = hr.mode
                                        AND t.assignee_membership_id = $9
                                        AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                  )
                                  OR EXISTS (
                                      SELECT 1 FROM staff_grants g
                                      WHERE g.community_id = hr.community_id
                                        AND g.membership_id = $9
                                        AND g.mode = hr.mode
                                        AND g.revoked_at IS NULL
                                        AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                        AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                        AND g.capability IN (
                                            'verify_whereabouts',
                                            'transcribe_paper',
                                            'contingency_record',
                                            'review_priority',
                                            'manage_operation'
                                        )
                                        AND (g.area_id IS NULL OR g.area_id = COALESCE(h.area_id, h_res.area_id))
                                        AND g.site_id IS NULL
                                        AND (g.operation_id IS NULL OR g.operation_id = hr.operation_id)
                                  )
                              )
                          )
                      )
                )
            )
            OR (
                u.kind = 'task'
                AND EXISTS (
                    SELECT 1
                    FROM tasks t
                    LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
                    LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                    LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
                    WHERE t.community_id = $1
                      AND t.mode = $2
                      AND t.id = u.eid
                      AND ($4::UUID IS NULL OR t.operation_id = $4)
                      AND ($5::UUID IS NULL OR EXISTS (
                          SELECT 1 FROM shelter_stays ss
                          JOIN operations op ON op.community_id = ss.community_id AND op.id = ss.operation_id
                          JOIN residents sr ON sr.community_id = ss.community_id AND sr.id = ss.resident_id
                          WHERE ss.community_id = t.community_id AND ss.operation_id = t.operation_id
                            AND op.mode = t.mode AND ss.site_id = $5 AND ss.checked_out_at IS NULL
                            AND ((t.subject_kind = 'resident' AND sr.id = t.resident_id)
                              OR (t.subject_kind = 'household' AND sr.household_id = t.household_id))
                      ))
                      AND (
                          $6::BOOL
                          OR ($7::UUID IS NOT NULL AND COALESCE(h.area_id, h_res.area_id) = $7)
                          OR (
                              $8::BOOL AND t.assignee_membership_id = $9
                              AND ($12::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $12)
                          )
                      )
                )
            )
        ) AS allowed
        FROM UNNEST($3::text[], $11::uuid[]) WITH ORDINALITY AS u(kind, eid, position)
        ORDER BY u.position
        "#,
    )
    .bind(party.community_id)
    .bind(mode)
    .bind(&kinds)
    .bind(handover_op_id)
    .bind(handover_site_id)
    .bind(party.is_desa())
    .bind(party.rt_area())
    .bind(party.is_volunteer())
    .bind(party.membership_id)
    .bind(party.account_id)
    .bind(&ids)
    .bind(party.area_id)
    .fetch_all(&mut *conn)
    .await?;

    Ok(allowed)
}

impl<'a> From<&'a ActiveMember> for HandoverPartyContext<'a> {
    fn from(member: &'a ActiveMember) -> Self {
        Self {
            community_id: member.community_id,
            account_id: member.account_id,
            membership_id: member.membership_id,
            role: &member.role,
            area_id: member.area_id,
        }
    }
}

struct HandoverContents<'a> {
    mode: &'a str,
    operation_id: Option<Uuid>,
    site_id: Option<Uuid>,
    items: &'a [HandoverManifestItem],
    cases: &'a [Uuid],
}

impl HandoverContents<'_> {
    async fn access(
        &self,
        conn: &mut sqlx::PgConnection,
        party: &HandoverPartyContext<'_>,
    ) -> Result<(Vec<bool>, Vec<bool>), AppError> {
        let mut item_access = handover_manifest_access(
            conn,
            party,
            self.mode,
            self.operation_id,
            self.site_id,
            self.items,
        )
        .await?;
        if self.site_id.is_none() {
            for (item, allowed) in self.items.iter().zip(&mut item_access) {
                if item.kind == "site" && *allowed {
                    *allowed = handover_target_authority(
                        &mut *conn,
                        HandoverAuthorityQuery {
                            community_id: party.community_id,
                            membership_id: party.membership_id,
                            role: party.role,
                            area_id: party.area_id,
                            mode: self.mode,
                            operation_id: self.operation_id,
                            site_id: Some(item.id),
                        },
                    )
                    .await?;
                }
            }
        }
        let typed_cases: Vec<_> = self
            .items
            .iter()
            .enumerate()
            .filter(|(_, item)| {
                matches!(
                    item.kind.as_str(),
                    "recovery_case" | "review_case" | "followup_case"
                )
            })
            .collect();
        let mut case_ids: Vec<_> = typed_cases.iter().map(|(_, item)| item.id).collect();
        let mut kinds: Vec<_> = typed_cases
            .iter()
            .map(|(_, item)| item.kind.as_str())
            .collect();
        case_ids.extend_from_slice(self.cases);
        kinds.resize(case_ids.len(), "");
        let mut case_access = handover_case_access(
            &mut *conn,
            party,
            self.mode,
            self.operation_id,
            self.site_id,
            &case_ids,
            &kinds,
        )
        .await?;
        let unresolved_access = case_access.split_off(typed_cases.len());
        for ((index, _), allowed) in typed_cases.into_iter().zip(case_access) {
            item_access[index] = allowed;
        }
        Ok((item_access, unresolved_access))
    }

    async fn all_visible(
        &self,
        conn: &mut sqlx::PgConnection,
        party: &HandoverPartyContext<'_>,
    ) -> Result<bool, AppError> {
        let (items, cases) = self.access(conn, party).await?;
        Ok(items.into_iter().chain(cases).all(|allowed| allowed))
    }
}

impl HandoverRow {
    fn contents<'a>(
        &'a self,
        mode: &'a str,
        items: &'a [HandoverManifestItem],
    ) -> HandoverContents<'a> {
        HandoverContents {
            mode,
            operation_id: self.operation_id,
            site_id: self.site_id,
            items,
            cases: &self.unresolved_case_ids,
        }
    }

    async fn target_authority(
        &self,
        conn: &mut sqlx::PgConnection,
        member: &ActiveMember,
        mode: &str,
    ) -> Result<bool, AppError> {
        handover_target_authority(
            conn,
            HandoverAuthorityQuery {
                community_id: member.community_id,
                membership_id: member.membership_id,
                role: &member.role,
                area_id: member.area_id,
                mode,
                operation_id: self.operation_id,
                site_id: self.site_id,
            },
        )
        .await
    }

    fn parsed_items(&self) -> Option<Vec<HandoverManifestItem>> {
        if self.unresolved_case_ids.len() > MAX_HANDOVER_CASES {
            return None;
        }
        // Old handovers may contain untyped JSON. Their metadata is still safe to show.
        parse_and_validate_handover_manifest(Some(self.pending_manifest.clone()))
            .ok()
            .map(|(_, items)| items)
    }

    async fn visible_dto(
        mut self,
        conn: &mut sqlx::PgConnection,
        member: &ActiveMember,
        mode: &str,
    ) -> Result<HandoverDto, AppError> {
        let Some(items) = self.parsed_items() else {
            self.pending_manifest = Value::Array(Vec::new());
            self.unresolved_case_ids.clear();
            return Ok(self.into_dto());
        };
        if items.is_empty() && self.unresolved_case_ids.is_empty() {
            self.pending_manifest = Value::Array(Vec::new());
            return Ok(self.into_dto());
        }

        if self.target_authority(conn, member, mode).await? {
            let (item_access, case_access) = self
                .contents(mode, &items)
                .access(conn, &member.into())
                .await?;
            let visible: Vec<_> = items
                .into_iter()
                .zip(item_access)
                .filter_map(|(item, allowed)| allowed.then_some(item))
                .collect();
            self.pending_manifest = serde_json::json!(visible);
            self.unresolved_case_ids = self
                .unresolved_case_ids
                .into_iter()
                .zip(case_access)
                .filter_map(|(id, allowed)| allowed.then_some(id))
                .collect();
        } else {
            self.pending_manifest = Value::Array(Vec::new());
            self.unresolved_case_ids.clear();
        }
        Ok(self.into_dto())
    }

    pub(super) async fn can_ack(
        &self,
        conn: &mut sqlx::PgConnection,
        member: &ActiveMember,
        mode: &str,
    ) -> Result<bool, AppError> {
        if self.incoming_actor_id != member.account_id
            || !self.target_authority(conn, member, mode).await?
        {
            return Ok(false);
        }
        let Some(items) = self.parsed_items() else {
            return Ok(false);
        };
        self.contents(mode, &items)
            .all_visible(conn, &member.into())
            .await
    }
}

pub(super) async fn lock_handover(
    conn: &mut sqlx::PgConnection,
    member: &ActiveMember,
    id: Uuid,
) -> Result<Option<(HandoverRow, String)>, AppError> {
    let found = sqlx::query_as::<_, HandoverListRow>(
        r#"
        SELECT h.*, COALESCE(o.mode, 'operational') AS mode
        FROM handovers h
        LEFT JOIN operations o ON o.community_id = h.community_id AND o.id = h.operation_id
        WHERE h.id = $1 AND h.community_id = $2
          AND (h.operation_id IS NULL OR o.id IS NOT NULL)
        FOR UPDATE OF h
        "#,
    )
    .bind(id)
    .bind(member.community_id)
    .fetch_optional(conn)
    .await?;
    Ok(found.map(|r| (r.row, r.mode)))
}

struct HandoverSelection<'a> {
    status: Option<&'a str>,
    operation_id: Option<Uuid>,
    id: Option<Uuid>,
    mode: Option<&'a str>,
    limit: i64,
}

// Match metadata visibility across list and sync. Participants can retain history,
// while RT oversight requires both a participating membership and a target in that RT.
async fn load_visible_handovers(
    conn: &mut sqlx::PgConnection,
    member: &ActiveMember,
    selection: HandoverSelection<'_>,
) -> Result<Vec<HandoverListRow>, AppError> {
    let rows = sqlx::query_as::<_, HandoverListRow>(
        r#"
        SELECT h.*, COALESCE(o.mode, 'operational') AS mode
        FROM handovers h
        LEFT JOIN operations o ON o.community_id = h.community_id AND o.id = h.operation_id
        WHERE h.community_id = $1
          AND (h.operation_id IS NULL OR o.id IS NOT NULL)
          AND ($2::text IS NULL OR h.status = $2)
          AND ($3::uuid IS NULL OR h.operation_id = $3)
          AND ($8::uuid IS NULL OR h.id = $8)
          AND ($9::text IS NULL OR COALESCE(o.mode, 'operational') = $9)
          AND (
              $4::bool
              OR $5 IN (h.outgoing_actor_id, h.incoming_actor_id)
              OR (
                      $6::UUID IS NOT NULL
                      AND (h.operation_id IS NOT NULL OR h.site_id IS NOT NULL)
                      AND (
                          (
                              h.site_id IS NOT NULL
                              AND (
                                  EXISTS (
                                      SELECT 1 FROM shelter_stays ss
                                      JOIN operations ss_op
                                        ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                                      JOIN operation_targets ot
                                        ON ot.community_id = ss.community_id
                                       AND ot.operation_id = ss.operation_id
                                       AND ot.resident_id = ss.resident_id
                                      WHERE ss.community_id = h.community_id
                                        AND ss.site_id = h.site_id
                                        AND ss_op.mode = COALESCE(o.mode, 'operational')
                                        AND (h.operation_id IS NULL OR ss.operation_id = h.operation_id)
                                        AND ot.area_id_snapshot = $6
                                        AND ot.excluded_at IS NULL
                                  )
                                  OR (
                                      h.operation_id IS NOT NULL
                                      AND EXISTS (
                                          SELECT 1 FROM operation_sites os
                                          WHERE os.community_id = h.community_id
                                            AND os.operation_id = h.operation_id
                                            AND os.site_id = h.site_id
                                      )
                                      AND EXISTS (
                                          SELECT 1 FROM operation_targets ot
                                          WHERE ot.community_id = h.community_id
                                            AND ot.operation_id = h.operation_id
                                            AND ot.area_id_snapshot = $6
                                            AND ot.excluded_at IS NULL
                                      )
                                      AND NOT EXISTS (
                                          SELECT 1 FROM operation_targets ot2
                                          WHERE ot2.community_id = h.community_id
                                            AND ot2.operation_id = h.operation_id
                                            AND ot2.area_id_snapshot <> $6
                                            AND ot2.excluded_at IS NULL
                                      )
                                  )
                              )
                          )
                          OR (
                              h.site_id IS NULL
                              AND h.operation_id IS NOT NULL
                              AND EXISTS (
                                  SELECT 1 FROM operation_targets ot
                                  WHERE ot.community_id = h.community_id
                                    AND ot.operation_id = h.operation_id
                                    AND ot.area_id_snapshot = $6
                                    AND ot.excluded_at IS NULL
                              )
                              AND NOT EXISTS (
                                  SELECT 1 FROM operation_targets ot2
                                  WHERE ot2.community_id = h.community_id
                                    AND ot2.operation_id = h.operation_id
                                    AND ot2.area_id_snapshot <> $6
                                    AND ot2.excluded_at IS NULL
                              )
                          )
                      )
                      AND EXISTS (
                          SELECT 1 FROM memberships m
                          WHERE m.community_id = h.community_id
                            AND m.account_id IN (h.outgoing_actor_id, h.incoming_actor_id)
                            AND m.area_id = $6
                            AND m.active = TRUE
                      )
              )
          )
        ORDER BY h.created_at DESC, h.id DESC
        LIMIT $7
        "#,
    )
    .bind(member.community_id)
    .bind(selection.status)
    .bind(selection.operation_id)
    .bind(member.is_desa_coordinator())
    .bind(member.account_id)
    .bind(if member.is_rt_coordinator() { member.area_id } else { None })
    .bind(selection.limit)
    .bind(selection.id)
    .bind(selection.mode)
    .fetch_all(conn)
    .await?;
    Ok(rows)
}

pub(super) async fn handover_sync_projection(
    conn: &mut sqlx::PgConnection,
    member: &ActiveMember,
    mode: &str,
    id: Uuid,
) -> Result<Option<Value>, AppError> {
    if member.role == "resident" {
        return Ok(None);
    }
    let rows = load_visible_handovers(
        conn,
        member,
        HandoverSelection {
            status: None,
            operation_id: None,
            id: Some(id),
            mode: Some(mode),
            limit: 1,
        },
    )
    .await?;
    match rows.into_iter().next() {
        Some(row) => Ok(Some(serde_json::json!(
            row.row.visible_dto(conn, member, &row.mode).await?
        ))),
        None => Ok(None),
    }
}

pub async fn list_handovers(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListHandoversQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<HandoverDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Warga tidak memiliki akses daftar handover petugas.".to_string(),
        ));
    }

    let status = match query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(s) => {
            if !matches!(s, "PENDING" | "ACKNOWLEDGED" | "REVIEW") {
                return Err(AppError::InvalidInput(
                    "status handover tidak valid.".to_string(),
                ));
            }
            Some(s.to_string())
        }
        None => None,
    };
    let limit = query.limit.unwrap_or(50).clamp(1, 200);

    let mut conn = state.db.acquire().await?;
    let rows = load_visible_handovers(
        &mut conn,
        &member,
        HandoverSelection {
            status: status.as_deref(),
            operation_id: query.operation_id,
            id: None,
            mode: None,
            limit,
        },
    )
    .await?;
    let mut dtos = Vec::with_capacity(rows.len());
    for entry in rows {
        dtos.push(
            entry
                .row
                .visible_dto(&mut conn, &member, &entry.mode)
                .await?,
        );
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

#[derive(Debug, Serialize)]
pub struct HandoverRecipientDto {
    pub account_id: Uuid,
    pub username: String,
    pub role_kind: String,
    pub area_id: Option<Uuid>,
    pub area_label: String,
}

#[derive(Debug, sqlx::FromRow)]
struct HandoverRecipientRow {
    account_id: Uuid,
    username_norm: String,
    role: String,
    area_id: Option<Uuid>,
    area_name: Option<String>,
    has_posko_grant: bool,
}

pub async fn list_handover_recipients(
    State(state): State<AppState>,
    member: ActiveMember,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<HandoverRecipientDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Warga tidak memiliki akses daftar penerima serah terima.".to_string(),
        ));
    }

    let is_desa = member.is_desa_coordinator();
    let is_rt = member.is_rt_coordinator();
    let rt_area_id = if is_rt { member.area_id } else { None };

    let rows = sqlx::query_as::<_, HandoverRecipientRow>(
        r#"
        SELECT
            m.account_id,
            a.username_norm,
            m.role,
            m.area_id,
            ar.label AS area_name,
            EXISTS(
                SELECT 1
                FROM staff_grants g
                WHERE g.community_id = m.community_id
                  AND g.membership_id = m.id
                  AND g.capability = 'verify_whereabouts'
                  AND g.revoked_at IS NULL
                  AND (g.expires_at IS NULL OR g.expires_at > NOW())
            ) AS has_posko_grant
        FROM memberships m
        JOIN accounts a ON a.id = m.account_id
        LEFT JOIN areas ar ON ar.id = m.area_id AND ar.community_id = m.community_id
        WHERE m.community_id = $1
          AND m.active = TRUE
          AND a.disabled = FALSE
          AND m.account_id <> $2
          AND m.role IN ('coordinator', 'volunteer')
          AND ($3::bool OR NOT (m.role = 'coordinator' AND m.area_id IS NULL))
          AND (NOT $4::bool OR m.area_id IS NULL OR m.area_id = $5)
        ORDER BY
            CASE
                WHEN m.role = 'coordinator' AND m.area_id IS NULL THEN 1
                WHEN m.role = 'coordinator' THEN 2
                ELSE 3
            END,
            a.username_norm ASC
        LIMIT 100
        "#,
    )
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(is_desa)
    .bind(is_rt)
    .bind(rt_area_id)
    .fetch_all(&state.db)
    .await?;

    let dtos = rows
        .into_iter()
        .map(|row| {
            let role_kind = if row.role == "coordinator" && row.area_id.is_none() {
                "koordinator_desa"
            } else if row.role == "coordinator" {
                "koordinator_rt"
            } else if row.has_posko_grant {
                "petugas_posko"
            } else {
                "relawan"
            };
            let area_label = row.area_name.unwrap_or_else(|| {
                if role_kind == "koordinator_desa" {
                    "Seluruh Wilayah Desa".to_string()
                } else {
                    "Posko / Lintas RT".to_string()
                }
            });
            HandoverRecipientDto {
                account_id: row.account_id,
                username: row.username_norm,
                role_kind: role_kind.to_string(),
                area_id: row.area_id,
                area_label,
            }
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

pub async fn create_handover(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateHandoverRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<HandoverDto>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Warga tidak dapat membuat handover shift.".to_string(),
        ));
    }
    if req.operation_id.is_none() && req.site_id.is_none() {
        return Err(AppError::InvalidInput(
            "Handover wajib menyertakan minimal operation_id atau site_id.".to_string(),
        ));
    }
    if req.incoming_actor_id == member.account_id {
        return Err(AppError::InvalidInput(
            "incoming_actor_id tidak boleh sama dengan pengirim handover.".to_string(),
        ));
    }
    if req.unresolved_case_ids.len() > MAX_HANDOVER_CASES {
        return Err(AppError::InvalidInput(format!(
            "unresolved_case_ids maksimal {MAX_HANDOVER_CASES} item."
        )));
    }
    let mut seen_cases = std::collections::HashSet::with_capacity(req.unresolved_case_ids.len());
    let unique_case_ids: Vec<Uuid> = req
        .unresolved_case_ids
        .into_iter()
        .filter(|cid| seen_cases.insert(*cid))
        .collect();

    let (manifest, manifest_items) = parse_and_validate_handover_manifest(req.pending_manifest)?;

    let mut tx = state.db.begin().await?;

    let incoming: Option<(Uuid, String, Option<Uuid>)> = sqlx::query_as(
        r#"
        SELECT id, role, area_id
        FROM memberships
        WHERE community_id = $1
          AND account_id = $2
          AND active = TRUE
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(req.incoming_actor_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some((incoming_membership_id, incoming_role, incoming_area_id)) = incoming else {
        return Err(AppError::InvalidInput(
            "Penerima handover bukan anggota aktif komunitas ini.".to_string(),
        ));
    };
    if incoming_role == "resident" {
        return Err(AppError::InvalidInput(
            "Penerima handover harus koordinator atau relawan aktif.".to_string(),
        ));
    }
    let incoming_is_desa = incoming_role == "coordinator" && incoming_area_id.is_none();
    if (member.role == "volunteer" || member.is_rt_coordinator()) && incoming_is_desa {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Relawan, petugas posko, dan Koordinator RT tidak dapat menyerahkan akses Koordinator Desa."
                .to_string(),
        ));
    }
    if member.is_rt_coordinator()
        && incoming_area_id.is_some()
        && incoming_area_id != member.area_id
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Serah terima Koordinator RT hanya diperbolehkan untuk petugas pada wilayah RT yang sama."
                .to_string(),
        ));
    }

    let mode = if let Some(op_id) = req.operation_id {
        let op_mode: Option<String> =
            sqlx::query_scalar("SELECT mode FROM operations WHERE id = $1 AND community_id = $2")
                .bind(op_id)
                .bind(member.community_id)
                .fetch_optional(&mut *tx)
                .await?;
        let Some(op_mode) = op_mode else {
            return Err(AppError::NotFound);
        };
        op_mode
    } else {
        "operational".to_string()
    };

    if let Some(site_id) = req.site_id {
        let site_exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM sites WHERE id = $1 AND community_id = $2)",
        )
        .bind(site_id)
        .bind(member.community_id)
        .fetch_one(&mut *tx)
        .await?;
        if !site_exists {
            return Err(AppError::NotFound);
        }
        // A site only belongs to a handover when it is actually part of the operation
        // (registered operation site or a real stay). A site from the same community but a
        // different operation must not be attachable to this shift handover.
        if let Some(op_id) = req.operation_id {
            let site_in_op: bool = sqlx::query_scalar(
                r#"
                SELECT EXISTS(
                    SELECT 1 FROM operation_sites os
                    WHERE os.community_id = $1 AND os.operation_id = $2 AND os.site_id = $3
                )
                OR EXISTS(
                    SELECT 1 FROM shelter_stays ss
                    WHERE ss.community_id = $1 AND ss.operation_id = $2 AND ss.site_id = $3
                )
                "#,
            )
            .bind(member.community_id)
            .bind(op_id)
            .bind(site_id)
            .fetch_one(&mut *tx)
            .await?;
            if !site_in_op {
                return Err(AppError::InvalidInput(
                    "site_id tidak terhubung dengan operation_id yang dipilih.".to_string(),
                ));
            }
        }
    }

    let outgoing_authorized = handover_target_authority(
        &mut *tx,
        HandoverAuthorityQuery {
            community_id: member.community_id,
            membership_id: member.membership_id,
            role: &member.role,
            area_id: member.area_id,
            mode: &mode,
            operation_id: req.operation_id,
            site_id: req.site_id,
        },
    )
    .await?;
    if !outgoing_authorized {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang membuat handover untuk operasi atau posko ini.".to_string(),
        ));
    }

    // The incoming officer must already hold authority over the handed-over target. Otherwise
    // `incoming_actor_id` would become a permanent read/ack bypass around operation/site scope.
    let incoming_authorized = handover_target_authority(
        &mut *tx,
        HandoverAuthorityQuery {
            community_id: member.community_id,
            membership_id: incoming_membership_id,
            role: &incoming_role,
            area_id: incoming_area_id,
            mode: &mode,
            operation_id: req.operation_id,
            site_id: req.site_id,
        },
    )
    .await?;
    if !incoming_authorized {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Penerima handover tidak memiliki otoritas pada operasi atau posko ini.".to_string(),
        ));
    }

    let sender_party = HandoverPartyContext {
        community_id: member.community_id,
        account_id: member.account_id,
        membership_id: member.membership_id,
        role: &member.role,
        area_id: member.area_id,
    };
    let recipient_party = HandoverPartyContext {
        community_id: member.community_id,
        account_id: req.incoming_actor_id,
        membership_id: incoming_membership_id,
        role: &incoming_role,
        area_id: incoming_area_id,
    };

    let contents = HandoverContents {
        mode: &mode,
        operation_id: req.operation_id,
        site_id: req.site_id,
        items: &manifest_items,
        cases: &unique_case_ids,
    };
    if !contents.all_visible(&mut tx, &sender_party).await?
        || !contents.all_visible(&mut tx, &recipient_party).await?
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Isi handover tidak sesuai dengan cakupan operasi, posko, atau akses petugas."
                .to_string(),
        ));
    }

    let handover_id = Uuid::new_v4();
    let row = sqlx::query_as::<_, HandoverRow>(
        r#"
        INSERT INTO handovers (
            id, community_id, operation_id, site_id,
            outgoing_actor_id, incoming_actor_id,
            pending_manifest, unresolved_case_ids, status
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'PENDING')
        RETURNING
            id, community_id, operation_id, site_id,
            outgoing_actor_id, incoming_actor_id,
            pending_manifest, unresolved_case_ids,
            status, created_at, acknowledged_at
        "#,
    )
    .bind(handover_id)
    .bind(member.community_id)
    .bind(req.operation_id)
    .bind(req.site_id)
    .bind(member.account_id)
    .bind(req.incoming_actor_id)
    .bind(&manifest)
    .bind(&unique_case_ids)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'handover.create', 'handover', $4, 'shift_or_device_handover', 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(handover_id)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &mode,
            entity_kind: "handover",
            entity_id: handover_id,
            op: "upsert",
            entity_version: None,
            scope_area_id: member.area_id,
            scope_operation_id: req.operation_id,
            scope_site_id: req.site_id,
        },
    )
    .await?;

    append_inbox_item_tx(
        &mut tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &mode,
            kind: "assignment",
            audience_role: None,
            audience_membership_id: Some(incoming_membership_id),
            audience_area_id: incoming_area_id,
            ref_entity_kind: "handover",
            ref_entity_id: handover_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, &mode, seq, "handover", member.area_id);

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            row.into_dto(),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn ack_handover(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(handover_id): Path<Uuid>,
    Json(req): Json<AckHandoverRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<HandoverDto>>), AppError> {
    let next_status = req
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("ACKNOWLEDGED");
    if !matches!(next_status, "ACKNOWLEDGED" | "REVIEW") {
        return Err(AppError::InvalidInput(
            "status ack handover harus ACKNOWLEDGED atau REVIEW.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let (row, mode) = lock_handover(&mut tx, &member, handover_id)
        .await?
        .ok_or(AppError::NotFound)?;
    if !row.can_ack(&mut tx, &member, &mode).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Penerima tidak lagi memiliki akses ke serah terima atau isi di dalamnya.".to_string(),
        ));
    }

    if row.status == "ACKNOWLEDGED" {
        return Err(AppError::Conflict(
            "HANDOVER_ALREADY_ACKNOWLEDGED",
            "Handover sudah dikonfirmasi sebelumnya.".to_string(),
        ));
    }

    let updated = sqlx::query_as::<_, HandoverRow>(
        r#"
        UPDATE handovers
        SET status = $2,
            acknowledged_at = CASE WHEN $2 = 'ACKNOWLEDGED' THEN NOW() ELSE acknowledged_at END
        WHERE id = $1
        RETURNING
            id, community_id, operation_id, site_id,
            outgoing_actor_id, incoming_actor_id,
            pending_manifest, unresolved_case_ids,
            status, created_at, acknowledged_at
        "#,
    )
    .bind(row.id)
    .bind(next_status)
    .fetch_one(&mut *tx)
    .await?;

    let reason = req
        .reason
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(next_status);

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'handover.ack', 'handover', $4, $5, 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(updated.id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &mode,
            entity_kind: "handover",
            entity_id: updated.id,
            op: "upsert",
            entity_version: None,
            scope_area_id: member.area_id,
            scope_operation_id: updated.operation_id,
            scope_site_id: updated.site_id,
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, &mode, seq, "handover", member.area_id);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            updated.into_dto(),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize, Default)]
pub struct ListFollowupsQuery {
    pub mode: Option<String>,
    pub status: Option<String>,
    pub reason_kind: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct FollowupCaseRow {
    id: Uuid,
    community_id: Uuid,
    mode: String,
    context_id: Uuid,
    subject_kind: String,
    subject_id: Uuid,
    reason_kind: String,
    status: String,
    pic_membership_id: Option<Uuid>,
    due_at: Option<OffsetDateTime>,
    task_id: Option<Uuid>,
    close_reason: Option<String>,
    version: i64,
    created_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct FollowupCaseDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub context_id: Uuid,
    pub subject_kind: String,
    pub subject_id: Uuid,
    pub reason_kind: String,
    pub status: String,
    pub pic_membership_id: Option<Uuid>,
    pub due_at: Option<String>,
    pub task_id: Option<Uuid>,
    pub close_reason: Option<String>,
    pub version: i64,
    pub created_at: String,
}

impl FollowupCaseRow {
    fn into_dto(self) -> FollowupCaseDto {
        FollowupCaseDto {
            id: self.id,
            community_id: self.community_id,
            mode: self.mode,
            context_id: self.context_id,
            subject_kind: self.subject_kind,
            subject_id: self.subject_id,
            reason_kind: self.reason_kind,
            status: self.status,
            pic_membership_id: self.pic_membership_id,
            due_at: self.due_at.map(format_utc),
            task_id: self.task_id,
            close_reason: self.close_reason,
            version: self.version,
            created_at: format_utc(self.created_at),
        }
    }
}

pub async fn list_followup_cases(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListFollowupsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<FollowupCaseDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Daftar kasus tindak lanjut hanya untuk koordinator atau relawan berwenang."
                .to_string(),
        ));
    }

    let mode = match query
        .mode
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(parse_cycle_mode(Some(raw))?.to_string()),
        None => None,
    };
    let status = match query
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(s) => {
            if !matches!(s, "OPEN" | "ASSIGNED" | "IN_REVIEW" | "CLOSED") {
                return Err(AppError::InvalidInput(
                    "status follow-up tidak valid.".to_string(),
                ));
            }
            Some(s.to_string())
        }
        None => None,
    };
    let reason_kind = match query
        .reason_kind
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(r) => {
            if !matches!(
                r,
                "info_gap"
                    | "unmet_need"
                    | "conflict"
                    | "stale_report"
                    | "unlisted_visitor"
                    | "unverified_target"
            ) {
                return Err(AppError::InvalidInput(
                    "reason_kind follow-up tidak valid.".to_string(),
                ));
            }
            Some(r.to_string())
        }
        None => None,
    };
    let limit = query.limit.unwrap_or(50).clamp(1, 200);

    let rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, FollowupCaseRow>(
            r#"
            SELECT id, community_id, mode, context_id, subject_kind, subject_id,
                   reason_kind, status, pic_membership_id, due_at, task_id,
                   close_reason, version, created_at
            FROM followup_cases
            WHERE community_id = $1
              AND ($2::text IS NULL OR mode = $2)
              AND ($3::text IS NULL OR status = $3)
              AND ($4::text IS NULL OR reason_kind = $4)
            ORDER BY created_at DESC, id DESC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(mode.as_deref())
        .bind(status.as_deref())
        .bind(reason_kind.as_deref())
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else if member.is_rt_coordinator() {
        sqlx::query_as::<_, FollowupCaseRow>(
            r#"
            SELECT fc.id, fc.community_id, fc.mode, fc.context_id, fc.subject_kind, fc.subject_id,
                   fc.reason_kind, fc.status, fc.pic_membership_id, fc.due_at, fc.task_id,
                   fc.close_reason, fc.version, fc.created_at
            FROM followup_cases fc
            WHERE fc.community_id = $1
              AND ($2::text IS NULL OR fc.mode = $2)
              AND ($3::text IS NULL OR fc.status = $3)
              AND ($4::text IS NULL OR fc.reason_kind = $4)
              AND (
                  fc.pic_membership_id = $5
                  OR (
                      fc.subject_kind = 'household'
                      AND EXISTS (
                          SELECT 1 FROM households h
                          WHERE h.community_id = fc.community_id
                            AND h.id = fc.subject_id
                            AND h.area_id = $6
                      )
                  )
                  OR (
                      fc.subject_kind = 'resident'
                      AND EXISTS (
                          SELECT 1 FROM residents r
                          JOIN households h ON h.id = r.household_id
                          WHERE r.community_id = fc.community_id
                            AND r.id = fc.subject_id
                            AND h.area_id = $6
                      )
                  )
              )
            ORDER BY fc.created_at DESC, fc.id DESC
            LIMIT $7
            "#,
        )
        .bind(member.community_id)
        .bind(mode.as_deref())
        .bind(status.as_deref())
        .bind(reason_kind.as_deref())
        .bind(member.membership_id)
        .bind(member.area_id)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else {
        sqlx::query_as::<_, FollowupCaseRow>(
            r#"
            SELECT fc.id, fc.community_id, fc.mode, fc.context_id, fc.subject_kind, fc.subject_id,
                   fc.reason_kind, fc.status, fc.pic_membership_id, fc.due_at, fc.task_id,
                   fc.close_reason, fc.version, fc.created_at
            FROM followup_cases fc
            WHERE fc.community_id = $1
              AND ($2::text IS NULL OR fc.mode = $2)
              AND ($3::text IS NULL OR fc.status = $3)
              AND ($4::text IS NULL OR fc.reason_kind = $4)
              AND (
                  fc.pic_membership_id = $5
                  OR (
                      fc.task_id IS NOT NULL
                      AND EXISTS (
                          SELECT 1 FROM tasks t
                          WHERE t.community_id = fc.community_id
                            AND t.id = fc.task_id
                            AND t.assignee_membership_id = $5
                      )
                  )
              )
            ORDER BY fc.created_at DESC, fc.id DESC
            LIMIT $6
            "#,
        )
        .bind(member.community_id)
        .bind(mode.as_deref())
        .bind(status.as_deref())
        .bind(reason_kind.as_deref())
        .bind(member.membership_id)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    };

    let dtos = rows.into_iter().map(FollowupCaseRow::into_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize)]
pub struct CreatePaperTranscriptionRequest {
    pub mode: String,
    pub subject_id: Uuid,
    pub operation_id: Option<Uuid>,
    pub need_code: String,
    pub observed_state: String,
    pub original_observer_label: String,
    pub observed_at: String,
    pub evidence_ref: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct PaperTranscriptionDto {
    pub transcription_id: Uuid,
    pub review_case_id: Uuid,
    pub mode: String,
    pub subject_id: Uuid,
    pub area_id: Uuid,
    pub need_code: String,
    pub observed_state: String,
    pub status: String,
}

pub async fn create_paper_transcription(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreatePaperTranscriptionRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<PaperTranscriptionDto>>), AppError> {
    if !matches!(req.mode.as_str(), "operational" | "drill") {
        return Err(AppError::InvalidInput(
            "mode harus 'operational' atau 'drill'.".to_string(),
        ));
    }
    if !matches!(
        req.need_code.as_str(),
        "mobility_support"
            | "assistive_device"
            | "escort"
            | "transport"
            | "medication_continuity"
            | "health_worker_support"
            | "communication_access"
            | "unaccompanied_child"
            | "pregnancy_support"
            | "other_functional"
    ) {
        return Err(AppError::InvalidInput("need_code tidak valid.".to_string()));
    }
    if !matches!(req.observed_state.as_str(), "reported" | "unknown") {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Transkripsi kertas hanya dapat mencatat status 'reported' atau 'unknown' dan wajib melalui review."
                .to_string(),
        ));
    }
    let observer_label = req.original_observer_label.trim();
    if observer_label.is_empty() || observer_label.chars().count() > 160 {
        return Err(AppError::InvalidInput(
            "original_observer_label wajib diisi (1-160 karakter).".to_string(),
        ));
    }
    let observed_at = OffsetDateTime::parse(
        req.observed_at.trim(),
        &time::format_description::well_known::Rfc3339,
    )
    .map_err(|_| AppError::InvalidInput("observed_at harus berformat RFC3339.".to_string()))?;

    if let Some(ref raw_ref) = req.evidence_ref {
        let parsed = Uuid::parse_str(raw_ref.trim()).map_err(|_| {
            AppError::InvalidInput("evidence_ref harus berupa canonical UUID v4.".to_string())
        })?;
        if parsed.get_version_num() != 4 || raw_ref.trim() != parsed.hyphenated().to_string() {
            return Err(AppError::InvalidInput(
                "evidence_ref harus berupa canonical lowercase UUID v4.".to_string(),
            ));
        }
    }

    let mut tx = state.db.begin().await?;

    let area_id: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT h.area_id
        FROM residents r
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE r.community_id = $1 AND r.id = $2
        "#,
    )
    .bind(member.community_id)
    .bind(req.subject_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(area_id) = area_id else {
        return Err(AppError::NotFound);
    };

    match member.role.as_str() {
        "resident" => {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Warga tidak dapat mengirim transkripsi kertas.".to_string(),
            ));
        }
        "coordinator" => {
            if !member.can_manage_area(Some(area_id)) {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Koordinator RT hanya dapat mengakses area miliknya.".to_string(),
                ));
            }
        }
        _ => {
            if !member
                .has_scoped_capability_exec(
                    &mut *tx,
                    "transcribe_paper",
                    Some(&req.mode),
                    Some(area_id),
                    None,
                    req.operation_id,
                )
                .await?
            {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Memerlukan grant transcribe_paper yang aktif dan sesuai scope.".to_string(),
                ));
            }
        }
    }

    if let Some(operation_id) = req.operation_id {
        let operation_in_scope: bool = sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3)",
        )
        .bind(operation_id)
        .bind(member.community_id)
        .bind(&req.mode)
        .fetch_one(&mut *tx)
        .await?;
        if !operation_in_scope {
            return Err(AppError::NotFound);
        }
    }

    let transcription_id = Uuid::new_v4();
    let review_case_id = Uuid::new_v4();

    sqlx::query(
        r#"
        INSERT INTO review_cases (
            id, community_id, mode, kind, subject_kind, subject_id, status
        )
        VALUES ($1, $2, $3, 'paper_transcription', 'resident', $4, 'OPEN')
        "#,
    )
    .bind(review_case_id)
    .bind(member.community_id)
    .bind(&req.mode)
    .bind(req.subject_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO paper_transcriptions (
            id, community_id, mode, subject_kind, subject_id, operation_id, area_id,
            need_code, observed_state, source_method, original_observer_label,
            observed_at, transcribed_by, evidence_ref, review_case_id
        )
        VALUES ($1, $2, $3, 'resident', $4, $5, $6, $7, $8, 'paper_transcribed', $9, $10, $11, $12, $13)
        "#,
    )
    .bind(transcription_id)
    .bind(member.community_id)
    .bind(&req.mode)
    .bind(req.subject_id)
    .bind(req.operation_id)
    .bind(area_id)
    .bind(&req.need_code)
    .bind(&req.observed_state)
    .bind(observer_label)
    .bind(observed_at)
    .bind(member.account_id)
    .bind(req.evidence_ref.as_deref().map(str::trim))
    .bind(review_case_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO review_evidence (review_id, evidence_kind, evidence_id)
        VALUES ($1, 'transcription', $2)
        ON CONFLICT DO NOTHING
        "#,
    )
    .bind(review_case_id)
    .bind(transcription_id)
    .execute(&mut *tx)
    .await?;

    // Only operational transcriptions can add provisional entries to resident_needs.
    if req.mode == "operational" {
        sqlx::query(
            r#"
            INSERT INTO resident_needs (
                id, community_id, resident_id, need_code, source_method, state,
                observed_at, reviewed_by, reviewed_at
            )
            VALUES ($1, $2, $3, $4, 'paper_transcribed', $5, $6, NULL, NULL)
            ON CONFLICT (resident_id, need_code)
            WHERE state IN ('reported', 'verified', 'unknown') DO NOTHING
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(req.subject_id)
        .bind(&req.need_code)
        .bind(&req.observed_state)
        .bind(observed_at)
        .execute(&mut *tx)
        .await?;
    }

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'paper_transcription.submit', 'review_case', $4, $5, 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(review_case_id)
    .bind(format!("need={}; observer={observer_label}", req.need_code))
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &req.mode,
            entity_kind: "review_case",
            entity_id: review_case_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(area_id),
            scope_operation_id: req.operation_id,
            scope_site_id: None,
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        &req.mode,
        seq,
        "review_case",
        Some(area_id),
    );

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            PaperTranscriptionDto {
                transcription_id,
                review_case_id,
                mode: req.mode,
                subject_id: req.subject_id,
                area_id,
                need_code: req.need_code,
                observed_state: req.observed_state,
                status: "OPEN".to_string(),
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
