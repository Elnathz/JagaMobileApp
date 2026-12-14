use axum::{
    extract::{Path, Query, State},
    Json,
};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{append_community_change_tx, ChangeLogEntry},
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Deserialize)]
pub struct FamilyRequestQuery {
    mode: String,
    household_id: Option<Uuid>,
}

#[derive(Deserialize)]
pub struct CreateFamilyRequest {
    id: Uuid,
    mode: String,
    resident_id: Option<Uuid>,
    proposed_name: String,
    age_band: Option<String>,
    reason: Option<String>,
}

#[derive(Serialize, sqlx::FromRow)]
pub struct FamilyRequest {
    id: Uuid,
    resident_id: Option<Uuid>,
    proposed_name: String,
    age_band: Option<String>,
    reason: Option<String>,
    status: String,
    #[serde(with = "time::serde::rfc3339")]
    created_at: OffsetDateTime,
}

fn validate_mode(mode: &str) -> Result<(), AppError> {
    if matches!(mode, "operational" | "drill") {
        return Ok(());
    }
    Err(AppError::InvalidInput(
        "Pilih jenis pencatatan yang tersedia.".into(),
    ))
}

pub async fn list_family_requests(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(q): Query<FamilyRequestQuery>,
) -> Result<Json<ApiEnvelope<Vec<FamilyRequest>>>, AppError> {
    validate_mode(&q.mode)?;
    let household = if member.role == "resident" {
        member.household_id.ok_or(AppError::NotFound)?
    } else {
        member.require_coordinator()?;
        q.household_id.ok_or(AppError::NotFound)?
    };
    let records = sqlx::query_as::<_, FamilyRequest>(
        "SELECT f.id, f.resident_id, f.proposed_name, f.age_band, f.reason, f.created_at, f.status
         FROM family_roster_requests f JOIN households h ON h.id = f.household_id
         WHERE f.community_id = $1 AND f.mode = $2 AND h.id = $3 AND h.active
           AND ($4::uuid IS NULL OR h.area_id = $4)
         ORDER BY f.created_at DESC LIMIT 50",
    )
    .bind(member.community_id)
    .bind(&q.mode)
    .bind(household)
    .bind(if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    })
    .fetch_all(&state.db)
    .await?;
    Ok(Json(wrap_response(
        records,
        state.magma_mode,
        Some(member.scope_epoch),
    )))
}

pub async fn create_family_request(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(q): Json<CreateFamilyRequest>,
) -> Result<Json<ApiEnvelope<FamilyRequest>>, AppError> {
    validate_mode(&q.mode)?;
    if member.role != "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Ajukan perubahan dari akun keluarga.".into(),
        ));
    }
    let household = member.household_id.ok_or(AppError::NotFound)?;
    let name = q.proposed_name.trim();
    let reason = q
        .reason
        .as_deref()
        .map(str::trim)
        .filter(|value| !value.is_empty());
    if !(2..=120).contains(&name.chars().count())
        || reason.is_some_and(|r| r.chars().count() > 240)
        || q.age_band
            .as_deref()
            .is_some_and(|age| !matches!(age, "INFANT" | "CHILD" | "ADULT" | "ELDERLY"))
    {
        return Err(AppError::InvalidInput(
            "Periksa nama, usia, dan catatan pengajuan.".into(),
        ));
    }
    let row = sqlx::query_as::<_, FamilyRequest>(
        "INSERT INTO family_roster_requests (id, community_id, household_id, resident_id, submitted_by, mode, proposed_name, age_band, reason, resident_version)
         SELECT $1, h.community_id, h.id, $4, $5, $6, $7, $8, $9, r.version FROM households h
         LEFT JOIN residents r ON r.id = $4 AND r.household_id = h.id AND r.active
         WHERE h.community_id = $2 AND h.id = $3 AND h.active
           AND ($4::uuid IS NULL OR r.id IS NOT NULL)
         ON CONFLICT (id) DO UPDATE SET id = family_roster_requests.id
            WHERE family_roster_requests.submitted_by = EXCLUDED.submitted_by
              AND family_roster_requests.community_id = EXCLUDED.community_id
              AND family_roster_requests.mode = EXCLUDED.mode
              AND family_roster_requests.household_id = EXCLUDED.household_id
              AND family_roster_requests.resident_id IS NOT DISTINCT FROM EXCLUDED.resident_id
              AND family_roster_requests.proposed_name = EXCLUDED.proposed_name
              AND family_roster_requests.age_band IS NOT DISTINCT FROM EXCLUDED.age_band
              AND family_roster_requests.reason IS NOT DISTINCT FROM EXCLUDED.reason
         RETURNING id, resident_id, proposed_name, age_band, reason, created_at, status",
    ).bind(q.id).bind(member.community_id).bind(household).bind(q.resident_id).bind(member.account_id)
        .bind(&q.mode).bind(name).bind(&q.age_band).bind(reason).fetch_optional(&state.db).await?
        .ok_or(AppError::NotFound)?;
    Ok(Json(wrap_response(
        row,
        state.magma_mode,
        Some(member.scope_epoch),
    )))
}

#[derive(Deserialize)]
pub struct ReviewFamilyRequest {
    mode: String,
    accept: bool,
}

pub async fn review_family_request(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(id): Path<Uuid>,
    Json(q): Json<ReviewFamilyRequest>,
) -> Result<Json<ApiEnvelope<serde_json::Value>>, AppError> {
    validate_mode(&q.mode)?;
    member.require_coordinator()?;
    let mut tx = state.db.begin().await?;
    let (household, area, resident, name, age, status, resident_version): (
        Uuid,
        Uuid,
        Option<Uuid>,
        String,
        Option<String>,
        String,
        Option<i64>,
    ) = sqlx::query_as(
        "SELECT h.id, h.area_id, f.resident_id, f.proposed_name, f.age_band, f.status, f.resident_version
         FROM family_roster_requests f JOIN households h ON h.id = f.household_id
         WHERE f.id = $1 AND f.community_id = $2 AND f.mode = $3 AND h.active FOR UPDATE OF f",
    )
    .bind(id)
    .bind(member.community_id)
    .bind(&q.mode)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;
    if !member.can_manage_area(Some(area)) {
        return Err(AppError::NotFound);
    }
    let outcome = if q.accept { "ACCEPTED" } else { "REJECTED" };
    if status != "PENDING" && status != outcome {
        return Err(AppError::Conflict(
            "ALREADY_REVIEWED",
            "Pengajuan ini sudah diperiksa.".into(),
        ));
    }
    let mut change = None;
    if status == "PENDING" && q.accept && q.mode == "operational" {
        let (resident_id, version) = if let Some(resident) = resident {
            let version: i64 = sqlx::query_scalar(
                "UPDATE residents SET display_name = $1, age_band = COALESCE($2, age_band), updated_at = NOW(), version = version + 1
                 WHERE id = $3 AND household_id = $4 AND community_id = $5 AND version = $6 AND active RETURNING version",
            ).bind(&name).bind(&age).bind(resident).bind(household).bind(member.community_id).bind(resident_version)
                .fetch_optional(&mut *tx).await?.ok_or_else(|| AppError::Conflict(
                    "RESIDENT_CHANGED", "Data warga sudah berubah sejak pengajuan diterima.".into(),
                ))?;
            (resident, version)
        } else {
            let resident = Uuid::new_v4();
            let _household_lock: Uuid =
                sqlx::query_scalar("SELECT id FROM households WHERE id = $1 FOR UPDATE")
                    .bind(household)
                    .fetch_one(&mut *tx)
                    .await?;
            let duplicate: bool = sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM residents WHERE household_id = $1 AND active AND lower(display_name) = lower($2))")
                .bind(household).bind(&name).fetch_one(&mut *tx).await?;
            if duplicate {
                return Err(AppError::Conflict(
                    "DUPLICATE_RESIDENT",
                    "Nama ini sudah ada di daftar keluarga. Periksa sebelum menambah anggota."
                        .into(),
                ));
            }
            let version: i64 = sqlx::query_scalar(
                "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active)
                 VALUES ($1, $2, $3, $4, $5, TRUE) RETURNING version",
            ).bind(resident).bind(member.community_id).bind(household).bind(&name).bind(&age)
                .fetch_one(&mut *tx).await?;
            (resident, version)
        };
        let seq = append_community_change_tx(
            &mut tx,
            ChangeLogEntry {
                community_id: member.community_id,
                mode: "operational",
                entity_kind: "resident",
                entity_id: resident_id,
                op: "upsert",
                entity_version: Some(version),
                scope_area_id: Some(area),
            },
        )
        .await?;
        change = Some(seq);
    }
    if status == "PENDING" {
        sqlx::query("UPDATE family_roster_requests SET status = $1, reviewed_by = $2, reviewed_at = NOW() WHERE id = $3")
            .bind(outcome).bind(member.account_id).bind(id).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    if let Some(seq) = change {
        state.notify_invalidate(
            member.community_id,
            "operational",
            seq,
            "resident",
            Some(area),
        );
    }
    Ok(Json(wrap_response(
        serde_json::json!({"status": outcome}),
        state.magma_mode,
        Some(member.scope_epoch),
    )))
}
