use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, Transaction};
use time::{format_description::well_known::Rfc3339, Duration, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{append_community_change_tx, format_utc, ChangeLogEntry},
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

const DEFAULT_RULE_VERSION: &str = "jaga-synthetic-v1";

#[derive(Debug, Serialize)]
pub struct AreaDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub parent_id: Option<Uuid>,
    pub kind: String,
    pub label: String,
    pub active: bool,
    pub version: i64,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct AreaRow {
    id: Uuid,
    community_id: Uuid,
    parent_id: Option<Uuid>,
    kind: String,
    label: String,
    active: bool,
    version: i64,
    created_at: OffsetDateTime,
    updated_at: OffsetDateTime,
}

#[derive(Debug, Deserialize)]
pub struct CreateAreaRequest {
    pub parent_id: Option<Uuid>,
    pub kind: String,
    pub label: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListHouseholdsQuery {
    pub area_id: Option<Uuid>,
    pub active: Option<bool>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct HouseholdDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub area_id: Uuid,
    pub local_code: String,
    pub active: bool,
    pub version: i64,
    pub roster_verified_at: Option<String>,
    pub roster_source: Option<String>,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct HouseholdRow {
    id: Uuid,
    community_id: Uuid,
    area_id: Uuid,
    local_code: String,
    active: bool,
    version: i64,
    roster_verified_at: Option<OffsetDateTime>,
    roster_source: Option<String>,
    created_at: OffsetDateTime,
    updated_at: OffsetDateTime,
}

#[derive(Debug, Deserialize)]
pub struct CreateHouseholdRequest {
    pub area_id: Uuid,
    pub local_code: String,
    pub roster_source: Option<String>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListResidentsQuery {
    pub household_id: Option<Uuid>,
    pub area_id: Option<Uuid>,
    pub active: Option<bool>,
    pub limit: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct ResidentDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub household_id: Uuid,
    pub area_id: Uuid,
    pub display_name: String,
    pub age_band: Option<String>,
    pub active: bool,
    pub assessed_at: Option<String>,
    pub assessed_source: Option<String>,
    pub version: i64,
    pub priority_band: String,
    pub priority_reason_codes: Vec<String>,
    pub is_priority_override: bool,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct ResidentListRow {
    id: Uuid,
    community_id: Uuid,
    household_id: Uuid,
    area_id: Uuid,
    display_name: String,
    age_band: Option<String>,
    active: bool,
    assessed_at: Option<OffsetDateTime>,
    assessed_source: Option<String>,
    version: i64,
    priority_band: Option<String>,
    priority_reason_codes: Option<Vec<String>>,
    is_priority_override: Option<bool>,
    override_expires_at: Option<OffsetDateTime>,
    computed_band: Option<String>,
    created_at: OffsetDateTime,
    updated_at: OffsetDateTime,
}

#[derive(Debug, Deserialize)]
pub struct CreateResidentRequest {
    pub household_id: Uuid,
    pub display_name: String,
    pub age_band: Option<String>,
    pub assessed_source: Option<String>,
    pub mark_assessed: Option<bool>,
}

#[derive(Debug, Serialize)]
pub struct ResidentNeedDto {
    pub id: Uuid,
    pub resident_id: Uuid,
    pub need_code: String,
    pub source_method: String,
    pub state: String,
    pub observed_at: String,
    pub reviewed_by: Option<Uuid>,
    pub reviewed_at: Option<String>,
    pub version: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct ResidentNeedRow {
    id: Uuid,
    resident_id: Uuid,
    need_code: String,
    source_method: String,
    state: String,
    observed_at: OffsetDateTime,
    reviewed_by: Option<Uuid>,
    reviewed_at: Option<OffsetDateTime>,
    version: i64,
}

#[derive(Debug, Deserialize)]
pub struct UpsertResidentNeedRequest {
    pub need_code: String,
    pub source_method: String,
    pub state: String,
    pub observed_at: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct PriorityAssessmentDto {
    pub id: Option<Uuid>,
    pub resident_id: Uuid,
    pub rule_version: String,
    pub band: String,
    pub computed_band: String,
    pub reason_codes: Vec<String>,
    pub is_override: bool,
    pub override_expired: bool,
    pub override_reason: Option<String>,
    pub override_expires_at: Option<String>,
    pub assessor_id: Option<Uuid>,
    pub source: String,
    pub assessed_at: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct PriorityAssessmentRow {
    id: Uuid,
    resident_id: Uuid,
    rule_version: String,
    band: String,
    computed_band: String,
    reason_codes: Vec<String>,
    is_override: bool,
    override_reason: Option<String>,
    override_expires_at: Option<OffsetDateTime>,
    assessor_id: Option<Uuid>,
    source: String,
    assessed_at: OffsetDateTime,
}

#[derive(Debug, Deserialize)]
pub struct PriorityOverrideRequest {
    pub band: String,
    pub override_reason: String,
    pub override_expires_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct ResidentScopeRow {
    id: Uuid,
    household_id: Uuid,
    area_id: Uuid,
    assessed_at: Option<OffsetDateTime>,
}

fn to_area_dto(r: AreaRow) -> AreaDto {
    AreaDto {
        id: r.id,
        community_id: r.community_id,
        parent_id: r.parent_id,
        kind: r.kind,
        label: r.label,
        active: r.active,
        version: r.version,
        created_at: format_utc(r.created_at),
        updated_at: format_utc(r.updated_at),
    }
}

fn to_household_dto(r: HouseholdRow) -> HouseholdDto {
    HouseholdDto {
        id: r.id,
        community_id: r.community_id,
        area_id: r.area_id,
        local_code: r.local_code,
        active: r.active,
        version: r.version,
        roster_verified_at: r.roster_verified_at.map(format_utc),
        roster_source: r.roster_source,
        created_at: format_utc(r.created_at),
        updated_at: format_utc(r.updated_at),
    }
}

fn to_resident_dto(r: ResidentListRow, now: OffsetDateTime) -> ResidentDto {
    let is_override_flag = r.is_priority_override.unwrap_or(false);
    let override_expired =
        is_override_flag && r.override_expires_at.map(|exp| exp <= now).unwrap_or(false);
    let effective_band = if override_expired {
        r.computed_band
            .clone()
            .unwrap_or_else(|| "UNASSESSED".to_string())
    } else {
        r.priority_band
            .clone()
            .unwrap_or_else(|| "UNASSESSED".to_string())
    };
    let reasons = r
        .priority_reason_codes
        .unwrap_or_else(|| vec!["profile_unassessed".to_string()]);

    ResidentDto {
        id: r.id,
        community_id: r.community_id,
        household_id: r.household_id,
        area_id: r.area_id,
        display_name: r.display_name,
        age_band: r.age_band,
        active: r.active,
        assessed_at: r.assessed_at.map(format_utc),
        assessed_source: r.assessed_source,
        version: r.version,
        priority_band: effective_band,
        priority_reason_codes: reasons,
        is_priority_override: is_override_flag && !override_expired,
        created_at: format_utc(r.created_at),
        updated_at: format_utc(r.updated_at),
    }
}

fn to_need_dto(r: ResidentNeedRow) -> ResidentNeedDto {
    ResidentNeedDto {
        id: r.id,
        resident_id: r.resident_id,
        need_code: r.need_code,
        source_method: r.source_method,
        state: r.state,
        observed_at: format_utc(r.observed_at),
        reviewed_by: r.reviewed_by,
        reviewed_at: r.reviewed_at.map(format_utc),
        version: r.version,
    }
}

/// Deterministic, auditable priority rule computation (no numerical risk score, no medical triage).
/// Age band alone never triggers a higher priority band for an assessed independent resident.
pub fn compute_deterministic_priority(
    is_assessed: bool,
    active_needs: &[(String, String)], // (need_code, state)
) -> (&'static str, Vec<String>) {
    let mut urgent_reasons = Vec::new();
    let mut assistance_reasons = Vec::new();
    let mut followup_reasons = Vec::new();

    for (code, state) in active_needs {
        if state == "resolved" {
            continue;
        }
        if state == "unknown" {
            followup_reasons.push(format!("need_unknown:{code}"));
            continue;
        }
        match code.as_str() {
            "unaccompanied_child" | "health_worker_support" | "medication_continuity" => {
                urgent_reasons.push(format!("need:{code}:{state}"));
            }
            "mobility_support"
            | "assistive_device"
            | "escort"
            | "transport"
            | "pregnancy_support"
            | "communication_access" => {
                assistance_reasons.push(format!("need:{code}:{state}"));
            }
            _ => {
                followup_reasons.push(format!("need:{code}:{state}"));
            }
        }
    }

    if !urgent_reasons.is_empty() {
        urgent_reasons.sort();
        urgent_reasons.dedup();
        return ("URGENT_REVIEW", urgent_reasons);
    }
    if !assistance_reasons.is_empty() {
        assistance_reasons.sort();
        assistance_reasons.dedup();
        return ("ASSISTANCE_PRIORITY", assistance_reasons);
    }
    if !followup_reasons.is_empty() {
        followup_reasons.sort();
        followup_reasons.dedup();
        return ("FOLLOW_UP", followup_reasons);
    }
    if !is_assessed {
        return ("UNASSESSED", vec!["profile_unassessed".to_string()]);
    }
    ("ROUTINE", vec!["assessed_no_active_needs".to_string()])
}

async fn ensure_default_rule_set_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
) -> Result<Uuid, AppError> {
    if let Some(existing) = sqlx::query_scalar::<_, Uuid>(
        "SELECT id FROM priority_rule_sets WHERE rule_version = $1 LIMIT 1",
    )
    .bind(DEFAULT_RULE_VERSION)
    .fetch_optional(&mut **tx)
    .await?
    {
        return Ok(existing);
    }

    let id = Uuid::new_v4();
    let inserted: Uuid = sqlx::query_scalar(
        r#"
        WITH ins AS (
            INSERT INTO priority_rule_sets (
                id, community_id, rule_version, status, effective_at, approved_by, rules
            )
            VALUES ($1, $2, $3, 'synthetic_demo', NOW(), 'synthetic_fixture', $4)
            ON CONFLICT (rule_version) DO NOTHING
            RETURNING id
        )
        SELECT id FROM ins
        UNION ALL
        SELECT id FROM priority_rule_sets WHERE rule_version = $3
        LIMIT 1
        "#,
    )
    .bind(id)
    .bind(community_id)
    .bind(DEFAULT_RULE_VERSION)
    .bind(serde_json::json!({
        "kind": "deterministic_functional_needs",
        "urgent_review_codes": ["unaccompanied_child", "health_worker_support", "medication_continuity"],
        "assistance_priority_codes": ["mobility_support", "assistive_device", "escort", "transport", "pregnancy_support", "communication_access"],
        "unknown_profile_band": "UNASSESSED"
    }))
    .fetch_one(&mut **tx)
    .await?;

    Ok(inserted)
}

async fn check_resident_read_access(
    state: &AppState,
    member: &ActiveMember,
    resident_id: Uuid,
) -> Result<ResidentScopeRow, AppError> {
    let row = sqlx::query_as::<_, ResidentScopeRow>(
        r#"
        SELECT r.id, r.household_id, h.area_id, r.assessed_at
        FROM residents r
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE r.community_id = $1 AND r.id = $2
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or(AppError::NotFound)?;

    if member.is_desa_coordinator() {
        return Ok(row);
    }
    if member.role == "coordinator" || member.role == "volunteer" {
        if member.area_id.is_some() && member.area_id == Some(row.area_id) {
            return Ok(row);
        }
        return Err(AppError::Forbidden(
            "OUT_OF_SCOPE",
            "Warga berada di luar cakupan wilayah Anda.".to_string(),
        ));
    }

    // Resident role: only own household or explicitly granted account_subjects
    if member.household_id == Some(row.household_id) {
        return Ok(row);
    }
    let has_subject: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM account_subjects
            WHERE community_id = $1
              AND membership_id = $2
              AND revoked_at IS NULL
              AND (resident_id = $3 OR household_id = $4)
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(row.id)
    .bind(row.household_id)
    .fetch_one(&state.db)
    .await?;

    if has_subject {
        Ok(row)
    } else {
        Err(AppError::Forbidden(
            "OUT_OF_SCOPE",
            "Tidak berwenang mengakses profil warga ini.".to_string(),
        ))
    }
}

pub async fn list_areas(
    State(state): State<AppState>,
    member: ActiveMember,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<AreaDto>>>), AppError> {
    let rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, AreaRow>(
            r#"
            SELECT id, community_id, parent_id, kind, label, active, version, created_at, updated_at
            FROM areas
            WHERE community_id = $1
            ORDER BY label ASC
            "#,
        )
        .bind(member.community_id)
        .fetch_all(&state.db)
        .await?
    } else if let Some(area_id) = member.area_id {
        sqlx::query_as::<_, AreaRow>(
            r#"
            SELECT id, community_id, parent_id, kind, label, active, version, created_at, updated_at
            FROM areas
            WHERE community_id = $1 AND id = $2
            ORDER BY label ASC
            "#,
        )
        .bind(member.community_id)
        .bind(area_id)
        .fetch_all(&state.db)
        .await?
    } else if let Some(hh_id) = member.household_id {
        sqlx::query_as::<_, AreaRow>(
            r#"
            SELECT a.id, a.community_id, a.parent_id, a.kind, a.label, a.active, a.version, a.created_at, a.updated_at
            FROM areas a
            JOIN households h ON h.community_id = a.community_id AND h.area_id = a.id
            WHERE a.community_id = $1 AND h.id = $2
            ORDER BY a.label ASC
            "#,
        )
        .bind(member.community_id)
        .bind(hh_id)
        .fetch_all(&state.db)
        .await?
    } else {
        Vec::new()
    };

    let dtos = rows.into_iter().map(to_area_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_area(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateAreaRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<AreaDto>>), AppError> {
    if !member.is_desa_coordinator() {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa yang dapat membuat wilayah.".to_string(),
        ));
    }

    let kind = req.kind.trim().to_ascii_uppercase();
    if !matches!(kind.as_str(), "DESA" | "DUSUN" | "RW" | "RT") {
        return Err(AppError::InvalidInput(
            "kind wilayah harus salah satu dari DESA, DUSUN, RW, RT.".to_string(),
        ));
    }
    let label = req.label.trim().to_string();
    if label.is_empty() || label.len() > 100 {
        return Err(AppError::InvalidInput(
            "label wilayah wajib diisi (1-100 karakter).".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    if let Some(pid) = req.parent_id {
        let exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM areas WHERE community_id = $1 AND id = $2)",
        )
        .bind(member.community_id)
        .bind(pid)
        .fetch_one(&mut *tx)
        .await?;
        if !exists {
            return Err(AppError::InvalidInput(
                "parent_id wilayah tidak ditemukan di komunitas ini.".to_string(),
            ));
        }
    }

    let area_id = Uuid::new_v4();
    let row = sqlx::query_as::<_, AreaRow>(
        r#"
        INSERT INTO areas (id, community_id, parent_id, kind, label, active)
        VALUES ($1, $2, $3, $4, $5, TRUE)
        RETURNING id, community_id, parent_id, kind, label, active, version, created_at, updated_at
        "#,
    )
    .bind(area_id)
    .bind(member.community_id)
    .bind(req.parent_id)
    .bind(&kind)
    .bind(&label)
    .fetch_one(&mut *tx)
    .await
    .map_err(|err| {
        if let sqlx::Error::Database(ref db_err) = err {
            if db_err.code().as_deref() == Some("23505") {
                return AppError::Conflict(
                    "AREA_ALREADY_EXISTS",
                    format!("Wilayah '{label}' sudah terdaftar."),
                );
            }
        }
        AppError::Internal(err)
    })?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "area",
            entity_id: row.id,
            op: "upsert",
            entity_version: Some(row.version),
            scope_area_id: Some(row.id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'area.create', 'area', $4, $5, 'created')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(row.id)
    .bind(&label)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "area",
        Some(row.id),
    );

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            to_area_dto(row),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn list_households(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListHouseholdsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<HouseholdDto>>>), AppError> {
    let limit = query.limit.unwrap_or(50).clamp(1, 100);

    let rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, HouseholdRow>(
            r#"
            SELECT id, community_id, area_id, local_code, active, version,
                   roster_verified_at, roster_source, created_at, updated_at
            FROM households
            WHERE community_id = $1
              AND ($2::UUID IS NULL OR area_id = $2)
              AND ($3::BOOL IS NULL OR active = $3)
            ORDER BY local_code ASC
            LIMIT $4
            "#,
        )
        .bind(member.community_id)
        .bind(query.area_id)
        .bind(query.active)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else if member.role == "coordinator" || member.role == "volunteer" {
        let Some(scoped_area) = member.area_id else {
            return Ok((
                StatusCode::OK,
                Json(wrap_response(
                    Vec::new(),
                    state.magma_mode,
                    Some(member.scope_epoch),
                )),
            ));
        };
        if let Some(req_area) = query.area_id {
            if req_area != scoped_area {
                return Err(AppError::Forbidden(
                    "OUT_OF_SCOPE",
                    "Tidak berwenang melihat rumah tangga di wilayah lain.".to_string(),
                ));
            }
        }
        sqlx::query_as::<_, HouseholdRow>(
            r#"
            SELECT id, community_id, area_id, local_code, active, version,
                   roster_verified_at, roster_source, created_at, updated_at
            FROM households
            WHERE community_id = $1
              AND area_id = $2
              AND ($3::BOOL IS NULL OR active = $3)
            ORDER BY local_code ASC
            LIMIT $4
            "#,
        )
        .bind(member.community_id)
        .bind(scoped_area)
        .bind(query.active)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else {
        sqlx::query_as::<_, HouseholdRow>(
            r#"
            SELECT h.id, h.community_id, h.area_id, h.local_code, h.active, h.version,
                   h.roster_verified_at, h.roster_source, h.created_at, h.updated_at
            FROM households h
            WHERE h.community_id = $1
              AND ($2::BOOL IS NULL OR h.active = $2)
              AND (
                  h.id = $3
                  OR EXISTS (
                      SELECT 1 FROM account_subjects asub
                      WHERE asub.community_id = h.community_id
                        AND asub.membership_id = $4
                        AND asub.revoked_at IS NULL
                        AND asub.household_id = h.id
                  )
              )
            ORDER BY h.local_code ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(query.active)
        .bind(member.household_id)
        .bind(member.membership_id)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    };

    let dtos = rows.into_iter().map(to_household_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_household(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateHouseholdRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<HouseholdDto>>), AppError> {
    if !member.can_manage_area(Some(req.area_id)) {
        return Err(AppError::Forbidden(
            "OUT_OF_SCOPE",
            "Hanya koordinator yang berwenang di wilayah ini yang dapat menambah rumah tangga."
                .to_string(),
        ));
    }

    let local_code = req.local_code.trim().to_string();
    if local_code.is_empty() || local_code.len() > 60 {
        return Err(AppError::InvalidInput(
            "local_code wajib diisi (1-60 karakter).".to_string(),
        ));
    }
    let roster_source = req
        .roster_source
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    if roster_source.as_ref().is_some_and(|s| s.len() > 120) {
        return Err(AppError::InvalidInput(
            "roster_source maksimal 120 karakter.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let area_exists: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM areas WHERE community_id = $1 AND id = $2 AND active = TRUE)",
    )
    .bind(member.community_id)
    .bind(req.area_id)
    .fetch_one(&mut *tx)
    .await?;
    if !area_exists {
        return Err(AppError::InvalidInput(
            "Wilayah tidak ditemukan atau tidak aktif.".to_string(),
        ));
    }

    let hh_id = Uuid::new_v4();
    let row = sqlx::query_as::<_, HouseholdRow>(
        r#"
        INSERT INTO households (id, community_id, area_id, local_code, active, roster_source)
        VALUES ($1, $2, $3, $4, TRUE, $5)
        RETURNING id, community_id, area_id, local_code, active, version,
                  roster_verified_at, roster_source, created_at, updated_at
        "#,
    )
    .bind(hh_id)
    .bind(member.community_id)
    .bind(req.area_id)
    .bind(&local_code)
    .bind(&roster_source)
    .fetch_one(&mut *tx)
    .await
    .map_err(|err| {
        if let sqlx::Error::Database(ref db_err) = err {
            if db_err.code().as_deref() == Some("23505") {
                return AppError::Conflict(
                    "HOUSEHOLD_ALREADY_EXISTS",
                    format!(
                        "Rumah tangga dengan kode '{local_code}' sudah terdaftar di wilayah ini."
                    ),
                );
            }
        }
        AppError::Internal(err)
    })?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "household",
            entity_id: row.id,
            op: "upsert",
            entity_version: Some(row.version),
            scope_area_id: Some(row.area_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'household.create', 'household', $4, $5, 'created')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(row.id)
    .bind(&local_code)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "household",
        Some(row.area_id),
    );

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            to_household_dto(row),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn list_residents(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListResidentsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ResidentDto>>>), AppError> {
    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let now = OffsetDateTime::now_utc();

    let rows = if member.is_desa_coordinator() {
        sqlx::query_as::<_, ResidentListRow>(
            r#"
            SELECT r.id, r.community_id, r.household_id, h.area_id, r.display_name, r.age_band,
                   r.active, r.assessed_at, r.assessed_source, r.version,
                   pa.band AS priority_band, pa.reason_codes AS priority_reason_codes,
                   pa.is_override AS is_priority_override, pa.override_expires_at,
                   pa.computed_band, r.created_at, r.updated_at
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            LEFT JOIN priority_assessments pa
              ON pa.community_id = r.community_id
             AND pa.resident_id = r.id
             AND pa.superseded_at IS NULL
            WHERE r.community_id = $1
              AND ($2::UUID IS NULL OR r.household_id = $2)
              AND ($3::UUID IS NULL OR h.area_id = $3)
              AND ($4::BOOL IS NULL OR r.active = $4)
            ORDER BY r.display_name ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(query.household_id)
        .bind(query.area_id)
        .bind(query.active)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else if member.role == "coordinator" || member.role == "volunteer" {
        let Some(scoped_area) = member.area_id else {
            return Ok((
                StatusCode::OK,
                Json(wrap_response(
                    Vec::new(),
                    state.magma_mode,
                    Some(member.scope_epoch),
                )),
            ));
        };
        if let Some(req_area) = query.area_id {
            if req_area != scoped_area {
                return Err(AppError::Forbidden(
                    "OUT_OF_SCOPE",
                    "Tidak berwenang melihat daftar warga di wilayah lain.".to_string(),
                ));
            }
        }
        sqlx::query_as::<_, ResidentListRow>(
            r#"
            SELECT r.id, r.community_id, r.household_id, h.area_id, r.display_name, r.age_band,
                   r.active, r.assessed_at, r.assessed_source, r.version,
                   pa.band AS priority_band, pa.reason_codes AS priority_reason_codes,
                   pa.is_override AS is_priority_override, pa.override_expires_at,
                   pa.computed_band, r.created_at, r.updated_at
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            LEFT JOIN priority_assessments pa
              ON pa.community_id = r.community_id
             AND pa.resident_id = r.id
             AND pa.superseded_at IS NULL
            WHERE r.community_id = $1
              AND h.area_id = $2
              AND ($3::UUID IS NULL OR r.household_id = $3)
              AND ($4::BOOL IS NULL OR r.active = $4)
            ORDER BY r.display_name ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(scoped_area)
        .bind(query.household_id)
        .bind(query.active)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    } else {
        sqlx::query_as::<_, ResidentListRow>(
            r#"
            SELECT r.id, r.community_id, r.household_id, h.area_id, r.display_name, r.age_band,
                   r.active, r.assessed_at, r.assessed_source, r.version,
                   pa.band AS priority_band, pa.reason_codes AS priority_reason_codes,
                   pa.is_override AS is_priority_override, pa.override_expires_at,
                   pa.computed_band, r.created_at, r.updated_at
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            LEFT JOIN priority_assessments pa
              ON pa.community_id = r.community_id
             AND pa.resident_id = r.id
             AND pa.superseded_at IS NULL
            WHERE r.community_id = $1
              AND ($2::UUID IS NULL OR r.household_id = $2)
              AND ($3::BOOL IS NULL OR r.active = $3)
              AND (
                  r.household_id = $4
                  OR EXISTS (
                      SELECT 1 FROM account_subjects asub
                      WHERE asub.community_id = r.community_id
                        AND asub.membership_id = $5
                        AND asub.revoked_at IS NULL
                        AND (asub.resident_id = r.id OR asub.household_id = r.household_id)
                  )
              )
            ORDER BY r.display_name ASC
            LIMIT $6
            "#,
        )
        .bind(member.community_id)
        .bind(query.household_id)
        .bind(query.active)
        .bind(member.household_id)
        .bind(member.membership_id)
        .bind(limit)
        .fetch_all(&state.db)
        .await?
    };

    let dtos = rows.into_iter().map(|r| to_resident_dto(r, now)).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_resident(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateResidentRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ResidentDto>>), AppError> {
    let display_name = req.display_name.trim().to_string();
    if display_name.is_empty() || display_name.len() > 120 {
        return Err(AppError::InvalidInput(
            "display_name wajib diisi (1-120 karakter).".to_string(),
        ));
    }

    let age_band = match req
        .age_band
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => {
            let up = raw.to_ascii_uppercase();
            if !matches!(up.as_str(), "INFANT" | "CHILD" | "ADULT" | "ELDERLY") {
                return Err(AppError::InvalidInput(
                    "age_band harus salah satu dari INFANT, CHILD, ADULT, ELDERLY.".to_string(),
                ));
            }
            Some(up)
        }
        None => None,
    };

    let assessed_source = req
        .assessed_source
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    if assessed_source.as_ref().is_some_and(|s| s.len() > 120) {
        return Err(AppError::InvalidInput(
            "assessed_source maksimal 120 karakter.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let hh_area: Option<Uuid> = sqlx::query_scalar(
        "SELECT area_id FROM households WHERE community_id = $1 AND id = $2 AND active = TRUE",
    )
    .bind(member.community_id)
    .bind(req.household_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(area_id) = hh_area else {
        return Err(AppError::InvalidInput(
            "Rumah tangga tidak ditemukan atau tidak aktif.".to_string(),
        ));
    };

    if !member.can_manage_area(Some(area_id)) {
        return Err(AppError::Forbidden(
            "OUT_OF_SCOPE",
            "Hanya koordinator yang berwenang di wilayah rumah tangga ini yang dapat menambah warga."
                .to_string(),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let is_assessed = req.mark_assessed.unwrap_or(false);
    let assessed_at = if is_assessed { Some(now) } else { None };
    let resident_id = Uuid::new_v4();

    let (created_at, updated_at, version): (OffsetDateTime, OffsetDateTime, i64) = sqlx::query_as(
        r#"
        INSERT INTO residents (
            id, community_id, household_id, display_name, age_band, active,
            assessed_at, assessed_source
        )
        VALUES ($1, $2, $3, $4, $5, TRUE, $6, $7)
        RETURNING created_at, updated_at, version
        "#,
    )
    .bind(resident_id)
    .bind(member.community_id)
    .bind(req.household_id)
    .bind(&display_name)
    .bind(&age_band)
    .bind(assessed_at)
    .bind(&assessed_source)
    .fetch_one(&mut *tx)
    .await?;

    let rule_set_id = ensure_default_rule_set_tx(&mut tx, member.community_id).await?;
    let (band, reasons) = compute_deterministic_priority(is_assessed, &[]);

    sqlx::query(
        r#"
        INSERT INTO priority_assessments (
            id, community_id, resident_id, rule_set_id, band, reason_codes,
            computed_band, is_override, assessor_id, source, assessed_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $5, FALSE, $7, $8, $9)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(resident_id)
    .bind(rule_set_id)
    .bind(band)
    .bind(&reasons)
    .bind(member.account_id)
    .bind(assessed_source.as_deref().unwrap_or("roster_create"))
    .bind(now)
    .execute(&mut *tx)
    .await?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "resident",
            entity_id: resident_id,
            op: "upsert",
            entity_version: Some(version),
            scope_area_id: Some(area_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'resident.create', 'resident', $4, $5, 'created')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(resident_id)
    .bind(&display_name)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "resident",
        Some(area_id),
    );

    let dto = ResidentDto {
        id: resident_id,
        community_id: member.community_id,
        household_id: req.household_id,
        area_id,
        display_name,
        age_band,
        active: true,
        assessed_at: assessed_at.map(format_utc),
        assessed_source,
        version,
        priority_band: band.to_string(),
        priority_reason_codes: reasons,
        is_priority_override: false,
        created_at: format_utc(created_at),
        updated_at: format_utc(updated_at),
    };

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            dto,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Deserialize)]
pub struct UpdateResidentProfile {
    expected_version: i64,
    mode: Option<String>,
    display_name: String,
    age_band: Option<String>,
    need_codes: Vec<String>,
    mark_assessed: bool,
    priority_override_band: Option<String>,
    priority_override_reason: Option<String>,
    priority_override_expiry_hours: Option<i64>,
}

pub async fn update_resident_profile(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(resident_id): Path<Uuid>,
    Json(req): Json<UpdateResidentProfile>,
) -> Result<(StatusCode, Json<ApiEnvelope<serde_json::Value>>), AppError> {
    member.require_coordinator()?;
    if req
        .mode
        .as_deref()
        .is_some_and(|mode| mode != "operational")
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Akhiri latihan sebelum mengubah data warga.".into(),
        ));
    }
    let name = req.display_name.trim();
    if name.is_empty() || name.chars().count() > 120 {
        return Err(AppError::InvalidInput(
            "Isi nama warga, maksimal 120 karakter.".into(),
        ));
    }
    if req
        .age_band
        .as_deref()
        .is_some_and(|age| !matches!(age, "INFANT" | "CHILD" | "ADULT" | "ELDERLY"))
    {
        return Err(AppError::InvalidInput(
            "Pilih kelompok usia yang tersedia.".into(),
        ));
    }
    if req.need_codes.len() > 10
        || req.need_codes.iter().any(|code| {
            !matches!(
                code.as_str(),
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
            )
        })
    {
        return Err(AppError::InvalidInput(
            "Periksa pilihan kebutuhan pendampingan.".into(),
        ));
    }
    let priority_override = match req.priority_override_band.as_deref() {
        Some(band) => {
            let reason = req
                .priority_override_reason
                .as_deref()
                .unwrap_or_default()
                .trim();
            let hours = req.priority_override_expiry_hours.unwrap_or_default();
            if !matches!(
                band,
                "URGENT_REVIEW" | "ASSISTANCE_PRIORITY" | "FOLLOW_UP" | "ROUTINE" | "UNASSESSED"
            ) || reason.is_empty()
                || reason.chars().count() > 240
                || !(1..=720).contains(&hours)
            {
                return Err(AppError::InvalidInput(
                    "Periksa alasan dan masa berlaku perubahan prioritas.".into(),
                ));
            }
            Some((
                band,
                reason,
                OffsetDateTime::now_utc() + Duration::hours(hours),
            ))
        }
        None => None,
    };

    let mut tx = state.db.begin().await?;
    let (area_id, version): (Uuid, i64) = sqlx::query_as(
        "SELECT h.area_id, r.version FROM residents r JOIN households h ON h.id = r.household_id
         WHERE r.id = $1 AND r.community_id = $2 AND r.active AND h.active FOR UPDATE OF r",
    )
    .bind(resident_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;
    if !member.can_manage_area(Some(area_id)) {
        return Err(AppError::Forbidden(
            "OUT_OF_SCOPE",
            "Warga ini berada di luar wilayah tugas kamu.".into(),
        ));
    }
    if version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Data warga baru saja berubah. Buka kembali profil untuk memeriksa data terbaru."
                .into(),
        ));
    }
    let next_version: i64 = sqlx::query_scalar(
        "UPDATE residents SET display_name = $1, age_band = $2, updated_at = NOW(), version = version + 1,
           assessed_at = CASE WHEN $3 THEN NOW() ELSE assessed_at END,
           assessed_source = CASE WHEN $3 THEN 'coordinator_review' ELSE assessed_source END
         WHERE id = $4 AND community_id = $5 RETURNING version",
    ).bind(name).bind(&req.age_band).bind(req.mark_assessed).bind(resident_id).bind(member.community_id)
        .fetch_one(&mut *tx).await?;

    if req.mark_assessed {
        sqlx::query(
            "UPDATE resident_needs SET state = 'resolved', reviewed_by = $1, reviewed_at = NOW(), version = version + 1
             WHERE community_id = $2 AND resident_id = $3 AND state <> 'resolved' AND NOT (need_code = ANY($4))",
        ).bind(member.account_id).bind(member.community_id).bind(resident_id).bind(&req.need_codes)
            .execute(&mut *tx).await?;
        for code in &req.need_codes {
            sqlx::query(
                "INSERT INTO resident_needs (id, community_id, resident_id, need_code, state, source_method, observed_at, reviewed_by, reviewed_at)
                 VALUES ($1, $2, $3, $4, 'verified', 'staff_verified', NOW(), $5, NOW())
                 ON CONFLICT (resident_id, need_code) WHERE state IN ('reported', 'verified', 'unknown')
                 DO UPDATE SET state = 'verified', reviewed_by = EXCLUDED.reviewed_by,
                      reviewed_at = NOW(), version = resident_needs.version + 1",
            ).bind(Uuid::new_v4()).bind(member.community_id).bind(resident_id).bind(code).bind(member.account_id)
                .execute(&mut *tx).await?;
        }
        let active_needs = req
            .need_codes
            .iter()
            .map(|code| (code.clone(), "verified".to_string()))
            .collect::<Vec<_>>();
        let (band, reasons) = compute_deterministic_priority(true, &active_needs);
        let rule_set_id = ensure_default_rule_set_tx(&mut tx, member.community_id).await?;
        let changed = sqlx::query(
            "UPDATE priority_assessments SET superseded_at = NOW() WHERE resident_id = $1 AND superseded_at IS NULL
             AND NOT (is_override AND override_expires_at > NOW())",
        ).bind(resident_id).execute(&mut *tx).await?;
        if changed.rows_affected() == 0 {
            sqlx::query("UPDATE priority_assessments SET computed_band = $1 WHERE resident_id = $2 AND superseded_at IS NULL AND is_override")
                .bind(band).bind(resident_id).execute(&mut *tx).await?;
        }
        sqlx::query(
            "INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, reason_codes, computed_band, assessor_id, source)
             VALUES ($1, $2, $3, $4, $5, $6, $5, $7, 'coordinator_review')
             ON CONFLICT (resident_id) WHERE superseded_at IS NULL DO NOTHING",
        ).bind(Uuid::new_v4()).bind(member.community_id).bind(resident_id).bind(rule_set_id)
            .bind(band).bind(reasons).bind(member.account_id).execute(&mut *tx).await?;
    }
    if let Some((band, reason, expires)) = priority_override {
        let computed_band: Option<String> = sqlx::query_scalar(
            "SELECT computed_band FROM priority_assessments WHERE resident_id = $1 AND superseded_at IS NULL",
        ).bind(resident_id).fetch_optional(&mut *tx).await?;
        let computed_band = computed_band.as_deref().unwrap_or("UNASSESSED");
        let rule_set_id = ensure_default_rule_set_tx(&mut tx, member.community_id).await?;
        sqlx::query("UPDATE priority_assessments SET superseded_at = NOW() WHERE resident_id = $1 AND superseded_at IS NULL")
            .bind(resident_id).execute(&mut *tx).await?;
        sqlx::query(
            "INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, computed_band,
                is_override, override_reason, override_expires_at, assessor_id, source)
             VALUES ($1, $2, $3, $4, $5, $6, TRUE, $7, $8, $9, 'coordinator_override')",
        ).bind(Uuid::new_v4()).bind(member.community_id).bind(resident_id).bind(rule_set_id)
            .bind(band).bind(computed_band).bind(reason).bind(expires).bind(member.account_id)
            .execute(&mut *tx).await?;
    }
    sqlx::query(
        "INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
         VALUES ($1, $2, $3, 'resident.profile_update', 'resident', $4, 'updated')",
    ).bind(Uuid::new_v4()).bind(member.community_id).bind(member.account_id).bind(resident_id).execute(&mut *tx).await?;
    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "resident",
            entity_id: resident_id,
            op: "upsert",
            entity_version: Some(next_version),
            scope_area_id: Some(area_id),
        },
    )
    .await?;
    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "resident",
        Some(area_id),
    );
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            serde_json::json!({"id": resident_id, "version": next_version}),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn get_resident_needs(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(resident_id): Path<Uuid>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ResidentNeedDto>>>), AppError> {
    let _scope = check_resident_read_access(&state, &member, resident_id).await?;

    let rows = sqlx::query_as::<_, ResidentNeedRow>(
        r#"
        SELECT id, resident_id, need_code, source_method, state,
               observed_at, reviewed_by, reviewed_at, version
        FROM resident_needs
        WHERE community_id = $1 AND resident_id = $2
        ORDER BY created_at DESC
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .fetch_all(&state.db)
    .await?;

    let dtos = rows.into_iter().map(to_need_dto).collect();
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            dtos,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn upsert_resident_need(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(resident_id): Path<Uuid>,
    Json(req): Json<UpsertResidentNeedRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ResidentNeedDto>>), AppError> {
    let scope = check_resident_read_access(&state, &member, resident_id).await?;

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
    if !matches!(
        req.source_method.as_str(),
        "self_report" | "family_report" | "staff_observed" | "staff_verified" | "paper_transcribed"
    ) {
        return Err(AppError::InvalidInput(
            "source_method tidak valid.".to_string(),
        ));
    }
    if !matches!(
        req.state.as_str(),
        "reported" | "verified" | "resolved" | "unknown"
    ) {
        return Err(AppError::InvalidInput(
            "state kebutuhan tidak valid.".to_string(),
        ));
    }

    if req.source_method == "paper_transcribed"
        && !matches!(req.state.as_str(), "reported" | "unknown")
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Transkripsi kertas tidak dapat langsung berstatus verified/resolved sebelum review."
                .to_string(),
        ));
    }

    // Role-based authorization on need state & verification:
    // - resident: only self/family-report as 'reported'
    // - coordinator: may record any valid state; 'verified' and 'resolved' record reviewer metadata
    // - other non-coordinator roles (e.g. volunteer): field observation only ('reported' | 'unknown'),
    //   cannot set 'verified'/'resolved' or 'staff_verified'.
    match member.role.as_str() {
        "resident" => {
            if !matches!(req.source_method.as_str(), "self_report" | "family_report")
                || req.state != "reported"
            {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Warga hanya dapat melaporkan kebutuhan sebagai 'reported'.".to_string(),
                ));
            }
        }
        "coordinator" => {}
        _ => {
            if matches!(req.state.as_str(), "verified" | "resolved")
                || req.source_method == "staff_verified"
            {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Hanya koordinator berwenang yang dapat memverifikasi atau menyelesaikan kebutuhan warga."
                        .to_string(),
                ));
            }
        }
    }

    let now = OffsetDateTime::now_utc();
    let observed_at = match req.observed_at.as_deref() {
        Some(raw) => OffsetDateTime::parse(raw.trim(), &Rfc3339).map_err(|_| {
            AppError::InvalidInput("observed_at harus berformat RFC3339.".to_string())
        })?,
        None => now,
    };

    let reviewed_by =
        if member.role == "coordinator" && matches!(req.state.as_str(), "verified" | "resolved") {
            Some(member.account_id)
        } else {
            None
        };
    let reviewed_at = reviewed_by.map(|_| now);

    let mut tx = state.db.begin().await?;

    let existing_row: Option<(Uuid, String, OffsetDateTime)> = sqlx::query_as(
        r#"
        SELECT id, state, observed_at FROM resident_needs
        WHERE community_id = $1
          AND resident_id = $2
          AND need_code = $3
          AND state IN ('reported', 'verified', 'unknown')
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .bind(&req.need_code)
    .fetch_optional(&mut *tx)
    .await?;

    if req.source_method == "paper_transcribed" {
        if let Some((_, cur_state, cur_observed_at)) = &existing_row {
            if matches!(cur_state.as_str(), "verified" | "resolved")
                || observed_at < *cur_observed_at
            {
                return Err(AppError::Conflict(
                    "CONFLICT",
                    "Kebutuhan terverifikasi atau observasi lebih baru tidak dapat ditimpa oleh transkripsi kertas sebelum review."
                        .to_string(),
                ));
            }
        }
    }

    let saved = if let Some((eid, _, _)) = existing_row {
        sqlx::query_as::<_, ResidentNeedRow>(
            r#"
            UPDATE resident_needs
            SET source_method = $2,
                state = $3,
                observed_at = $4,
                reviewed_by = COALESCE($5, reviewed_by),
                reviewed_at = COALESCE($6, reviewed_at),
                version = version + 1
            WHERE id = $1
            RETURNING id, resident_id, need_code, source_method, state,
                      observed_at, reviewed_by, reviewed_at, version
            "#,
        )
        .bind(eid)
        .bind(&req.source_method)
        .bind(&req.state)
        .bind(observed_at)
        .bind(reviewed_by)
        .bind(reviewed_at)
        .fetch_one(&mut *tx)
        .await?
    } else {
        sqlx::query_as::<_, ResidentNeedRow>(
            r#"
            INSERT INTO resident_needs (
                id, community_id, resident_id, need_code, source_method, state,
                observed_at, reviewed_by, reviewed_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
            RETURNING id, resident_id, need_code, source_method, state,
                      observed_at, reviewed_by, reviewed_at, version
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(resident_id)
        .bind(&req.need_code)
        .bind(&req.source_method)
        .bind(&req.state)
        .bind(observed_at)
        .bind(reviewed_by)
        .bind(reviewed_at)
        .fetch_one(&mut *tx)
        .await?
    };

    // Mark resident assessed_at if staff observed/verified
    let is_assessed = if scope.assessed_at.is_some() {
        true
    } else if member.role != "resident" {
        sqlx::query("UPDATE residents SET assessed_at = NOW(), updated_at = NOW() WHERE id = $1")
            .bind(resident_id)
            .execute(&mut *tx)
            .await?;
        true
    } else {
        false
    };

    // Recompute deterministic priority unless an active non-expired staff override is in place
    let active_override: Option<(bool, Option<OffsetDateTime>)> = sqlx::query_as(
        r#"
        SELECT is_override, override_expires_at
        FROM priority_assessments
        WHERE community_id = $1 AND resident_id = $2 AND superseded_at IS NULL
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .fetch_optional(&mut *tx)
    .await?;

    let has_active_override = matches!(
        active_override,
        Some((true, Some(exp))) if exp > now
    );

    if !has_active_override {
        let active_needs: Vec<(String, String)> = sqlx::query_as(
            r#"
            SELECT need_code, state
            FROM resident_needs
            WHERE community_id = $1 AND resident_id = $2 AND state <> 'resolved'
            "#,
        )
        .bind(member.community_id)
        .bind(resident_id)
        .fetch_all(&mut *tx)
        .await?;

        let (band, reasons) = compute_deterministic_priority(is_assessed, &active_needs);
        let rule_set_id = ensure_default_rule_set_tx(&mut tx, member.community_id).await?;

        sqlx::query(
            "UPDATE priority_assessments SET superseded_at = NOW() WHERE community_id = $1 AND resident_id = $2 AND superseded_at IS NULL",
        )
        .bind(member.community_id)
        .bind(resident_id)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO priority_assessments (
                id, community_id, resident_id, rule_set_id, band, reason_codes,
                computed_band, is_override, assessor_id, source, assessed_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $5, FALSE, $7, 'need_recompute', NOW())
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(resident_id)
        .bind(rule_set_id)
        .bind(band)
        .bind(&reasons)
        .bind(member.account_id)
        .execute(&mut *tx)
        .await?;
    }

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "resident",
            entity_id: resident_id,
            op: "upsert",
            entity_version: Some(saved.version),
            scope_area_id: Some(scope.area_id),
        },
    )
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "resident",
        Some(scope.area_id),
    );

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            to_need_dto(saved),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn get_resident_priority(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(resident_id): Path<Uuid>,
) -> Result<(StatusCode, Json<ApiEnvelope<PriorityAssessmentDto>>), AppError> {
    let _scope = check_resident_read_access(&state, &member, resident_id).await?;
    let now = OffsetDateTime::now_utc();

    let row = sqlx::query_as::<_, PriorityAssessmentRow>(
        r#"
        SELECT pa.id, pa.resident_id, rs.rule_version, pa.band, pa.computed_band,
               pa.reason_codes, pa.is_override, pa.override_reason, pa.override_expires_at,
               pa.assessor_id, pa.source, pa.assessed_at
        FROM priority_assessments pa
        JOIN priority_rule_sets rs ON rs.id = pa.rule_set_id
        WHERE pa.community_id = $1
          AND pa.resident_id = $2
          AND pa.superseded_at IS NULL
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .fetch_optional(&state.db)
    .await?;

    let dto = match row {
        Some(r) => {
            let override_expired =
                r.is_override && r.override_expires_at.map(|exp| exp <= now).unwrap_or(false);
            let effective_band = if override_expired {
                r.computed_band.clone()
            } else {
                r.band
            };
            PriorityAssessmentDto {
                id: Some(r.id),
                resident_id: r.resident_id,
                rule_version: r.rule_version,
                band: effective_band,
                computed_band: r.computed_band,
                reason_codes: r.reason_codes,
                is_override: r.is_override && !override_expired,
                override_expired,
                override_reason: r.override_reason,
                override_expires_at: r.override_expires_at.map(format_utc),
                assessor_id: r.assessor_id,
                source: r.source,
                assessed_at: Some(format_utc(r.assessed_at)),
            }
        }
        None => PriorityAssessmentDto {
            id: None,
            resident_id,
            rule_version: DEFAULT_RULE_VERSION.to_string(),
            band: "UNASSESSED".to_string(),
            computed_band: "UNASSESSED".to_string(),
            reason_codes: vec!["profile_unassessed".to_string()],
            is_override: false,
            override_expired: false,
            override_reason: None,
            override_expires_at: None,
            assessor_id: None,
            source: "unassessed_default".to_string(),
            assessed_at: None,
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

pub async fn override_resident_priority(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(resident_id): Path<Uuid>,
    Json(req): Json<PriorityOverrideRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<PriorityAssessmentDto>>), AppError> {
    let scope = check_resident_read_access(&state, &member, resident_id).await?;

    let allowed = member.can_manage_area(Some(scope.area_id))
        || member
            .has_scoped_capability(
                &state.db,
                "priority_override",
                Some("operational"),
                Some(scope.area_id),
                None,
                None,
            )
            .await?;
    if !allowed {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melakukan override prioritas untuk warga ini.".to_string(),
        ));
    }

    let band = req.band.trim().to_ascii_uppercase();
    if !matches!(
        band.as_str(),
        "URGENT_REVIEW" | "ASSISTANCE_PRIORITY" | "FOLLOW_UP" | "ROUTINE" | "UNASSESSED"
    ) {
        return Err(AppError::InvalidInput(
            "band prioritas tidak valid.".to_string(),
        ));
    }

    let reason = req.override_reason.trim().to_string();
    if reason.is_empty() || reason.len() > 300 {
        return Err(AppError::InvalidInput(
            "override_reason wajib diisi (1-300 karakter).".to_string(),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let expires_at =
        OffsetDateTime::parse(req.override_expires_at.trim(), &Rfc3339).map_err(|_| {
            AppError::InvalidInput("override_expires_at harus berformat RFC3339.".to_string())
        })?;
    if expires_at <= now || expires_at > now + Duration::days(30) {
        return Err(AppError::InvalidInput(
            "override_expires_at harus di masa depan dan maksimal 30 hari.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let active_needs: Vec<(String, String)> = sqlx::query_as(
        r#"
        SELECT need_code, state
        FROM resident_needs
        WHERE community_id = $1 AND resident_id = $2 AND state <> 'resolved'
        "#,
    )
    .bind(member.community_id)
    .bind(resident_id)
    .fetch_all(&mut *tx)
    .await?;

    let (computed_band, mut reasons) =
        compute_deterministic_priority(scope.assessed_at.is_some(), &active_needs);
    reasons.push("staff_override".to_string());

    let rule_set_id = ensure_default_rule_set_tx(&mut tx, member.community_id).await?;

    sqlx::query(
        "UPDATE priority_assessments SET superseded_at = NOW() WHERE community_id = $1 AND resident_id = $2 AND superseded_at IS NULL",
    )
    .bind(member.community_id)
    .bind(resident_id)
    .execute(&mut *tx)
    .await?;

    let new_id = Uuid::new_v4();
    let assessed_at: OffsetDateTime = sqlx::query_scalar(
        r#"
        INSERT INTO priority_assessments (
            id, community_id, resident_id, rule_set_id, band, reason_codes,
            computed_band, is_override, override_reason, override_expires_at,
            assessor_id, source, assessed_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, TRUE, $8, $9, $10, 'staff_override', NOW())
        RETURNING assessed_at
        "#,
    )
    .bind(new_id)
    .bind(member.community_id)
    .bind(resident_id)
    .bind(rule_set_id)
    .bind(&band)
    .bind(&reasons)
    .bind(computed_band)
    .bind(&reason)
    .bind(expires_at)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "priority_assessment",
            entity_id: new_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(scope.area_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'priority.override', 'priority_assessment', $4, $5, $6)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(resident_id)
    .bind(&reason)
    .bind(&band)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    state.notify_invalidate(
        member.community_id,
        "operational",
        seq,
        "priority_assessment",
        Some(scope.area_id),
    );

    let dto = PriorityAssessmentDto {
        id: Some(new_id),
        resident_id,
        rule_version: DEFAULT_RULE_VERSION.to_string(),
        band,
        computed_band: computed_band.to_string(),
        reason_codes: reasons,
        is_override: true,
        override_expired: false,
        override_reason: Some(reason),
        override_expires_at: Some(format_utc(expires_at)),
        assessor_id: Some(member.account_id),
        source: "staff_override".to_string(),
        assessed_at: Some(format_utc(assessed_at)),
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deterministic_priority_distinguishes_unassessed_and_routine_independent_elder() {
        let (band, reasons) = compute_deterministic_priority(false, &[]);
        assert_eq!(band, "UNASSESSED");
        assert_eq!(reasons, vec!["profile_unassessed".to_string()]);

        let (band_ok, _) = compute_deterministic_priority(true, &[]);
        assert_eq!(band_ok, "ROUTINE");

        let (band_assist, _) = compute_deterministic_priority(
            true,
            &[("mobility_support".to_string(), "verified".to_string())],
        );
        assert_eq!(band_assist, "ASSISTANCE_PRIORITY");

        let (band_urgent, _) = compute_deterministic_priority(
            true,
            &[
                ("mobility_support".to_string(), "verified".to_string()),
                ("unaccompanied_child".to_string(), "reported".to_string()),
            ],
        );
        assert_eq!(band_urgent, "URGENT_REVIEW");
    }
}
