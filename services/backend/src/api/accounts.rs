use axum::{
    extract::{Path, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::envelope::{wrap_response, ApiEnvelope},
    app_state::AppState,
    auth::password::{hash_password, normalize_username, validate_password_policy},
    error::AppError,
    middleware::auth::ActiveMember,
};

const VALID_ROLES: &[&str] = &["resident", "volunteer", "coordinator"];
const VALID_CAPABILITIES: &[&str] = &[
    "verify_whereabouts",
    "review_conflict",
    "manage_sites",
    "manage_operation",
    "manage_roster",
    "issue_grants",
    "transcribe_paper",
    "contingency_record",
    "review_priority",
];

#[derive(Debug, Deserialize)]
pub struct CreateAccountRequest {
    pub username: String,
    pub initial_password: String,
    pub role: String,
    pub area_id: Option<Uuid>,
    pub household_id: Option<Uuid>,
    pub resident_id: Option<Uuid>,
}

#[derive(Debug, Serialize)]
pub struct CreatedAccountData {
    pub account_id: Uuid,
    pub membership_id: Uuid,
    pub username: String,
    pub role: String,
    pub area_id: Option<Uuid>,
    pub household_id: Option<Uuid>,
    pub must_change_password: bool,
}

#[derive(Debug, Deserialize)]
pub struct ResetAccountPasswordRequest {
    pub temporary_password: String,
    pub reason: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct AccountStatusData {
    pub account_id: Uuid,
    pub membership_id: Uuid,
    pub disabled: bool,
    pub must_change_password: bool,
    pub new_scope_epoch: i64,
}

#[derive(Debug, Deserialize, Default)]
pub struct DisableAccountRequest {
    pub reason: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct IssueGrantRequest {
    pub membership_id: Uuid,
    pub capability: String,
    pub area_id: Option<Uuid>,
    pub site_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub mode: Option<String>,
    pub expires_at: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct GrantData {
    pub grant_id: Uuid,
    pub membership_id: Uuid,
    pub capability: String,
    pub mode: String,
    pub new_scope_epoch: i64,
}

#[derive(Debug, Deserialize, Default)]
pub struct RevokeGrantRequest {
    pub reason: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct RevokeGrantData {
    pub grant_id: Uuid,
    pub status: &'static str,
    pub new_scope_epoch: i64,
}

#[derive(Debug, Serialize)]
pub struct ManagedAccountGrantDto {
    pub id: Uuid,
    pub membership_id: Uuid,
    pub capability: String,
    pub mode: String,
    pub area_id: Option<Uuid>,
    pub area_label: Option<String>,
    pub site_id: Option<Uuid>,
    pub site_label: Option<String>,
    pub operation_id: Option<Uuid>,
    pub expires_at: Option<String>,
    pub revoked_at: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct ManagedAccountDto {
    pub account_id: Uuid,
    pub membership_id: Uuid,
    pub username: String,
    pub role: String,
    pub disabled: bool,
    pub must_change_password: bool,
    pub scope_epoch: i64,
    pub area_id: Option<Uuid>,
    pub area_label: Option<String>,
    pub household_id: Option<Uuid>,
    pub household_code: Option<String>,
    pub resident_id: Option<Uuid>,
    pub resident_name: Option<String>,
    pub active_grants: Vec<ManagedAccountGrantDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct ManagedAccountRow {
    account_id: Uuid,
    membership_id: Uuid,
    username: String,
    role: String,
    disabled: bool,
    must_change_password: bool,
    scope_epoch: i64,
    area_id: Option<Uuid>,
    area_label: Option<String>,
    household_id: Option<Uuid>,
    household_code: Option<String>,
    resident_id: Option<Uuid>,
    resident_name: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct ManagedGrantRow {
    id: Uuid,
    membership_id: Uuid,
    capability: String,
    mode: String,
    area_id: Option<Uuid>,
    area_label: Option<String>,
    site_id: Option<Uuid>,
    site_label: Option<String>,
    operation_id: Option<Uuid>,
    expires_at: Option<OffsetDateTime>,
    revoked_at: Option<OffsetDateTime>,
}

pub async fn list_accounts(
    State(state): State<AppState>,
    member: ActiveMember,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ManagedAccountDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Warga tidak memiliki akses ke daftar akun komunitas.".to_string(),
        ));
    }

    let is_desa = member.is_desa_coordinator();
    let is_rt = member.is_rt_coordinator();

    let rows = sqlx::query_as::<_, ManagedAccountRow>(
        r#"
        SELECT
            a.id AS account_id,
            m.id AS membership_id,
            a.username_norm AS username,
            m.role,
            a.disabled,
            a.must_change_password,
            m.scope_epoch,
            m.area_id,
            ar.label AS area_label,
            m.household_id,
            h.local_code AS household_code,
            sub.resident_id,
            res.display_name AS resident_name
        FROM memberships m
        JOIN accounts a ON a.id = m.account_id
        LEFT JOIN areas ar ON ar.community_id = m.community_id AND ar.id = m.area_id
        LEFT JOIN households h ON h.community_id = m.community_id AND h.id = m.household_id
        LEFT JOIN LATERAL (
            SELECT s.resident_id
            FROM account_subjects s
            WHERE s.community_id = m.community_id
              AND s.membership_id = m.id
              AND s.resident_id IS NOT NULL
            ORDER BY s.granted_at ASC
            LIMIT 1
        ) sub ON TRUE
        LEFT JOIN residents res ON res.community_id = m.community_id AND res.id = sub.resident_id
        WHERE m.community_id = $1
          AND m.active = TRUE
          AND (
              $2::BOOL
              OR (
                  $3::BOOL AND (
                      m.account_id = $4
                      OR m.area_id = $5
                      OR (m.role = 'volunteer' AND m.area_id IS NULL)
                  )
              )
              OR (
                  NOT $2::BOOL AND NOT $3::BOOL
                  AND m.role <> 'resident'
                  AND a.disabled = FALSE
              )
          )
        ORDER BY
            CASE m.role
                WHEN 'coordinator' THEN 0
                WHEN 'volunteer' THEN 1
                ELSE 2
            END,
            a.username_norm ASC
        LIMIT 200
        "#,
    )
    .bind(member.community_id)
    .bind(is_desa)
    .bind(is_rt)
    .bind(member.account_id)
    .bind(member.area_id)
    .fetch_all(&state.db)
    .await?;

    let membership_ids: Vec<Uuid> = rows.iter().map(|r| r.membership_id).collect();
    let grant_rows = if membership_ids.is_empty() {
        Vec::new()
    } else {
        sqlx::query_as::<_, ManagedGrantRow>(
            r#"
            SELECT
                g.id,
                g.membership_id,
                g.capability,
                g.mode,
                g.area_id,
                ar.label AS area_label,
                g.site_id,
                st.label AS site_label,
                g.operation_id,
                g.expires_at,
                g.revoked_at
            FROM staff_grants g
            LEFT JOIN areas ar ON ar.community_id = g.community_id AND ar.id = g.area_id
            LEFT JOIN sites st ON st.community_id = g.community_id AND st.id = g.site_id
            WHERE g.community_id = $1
              AND g.membership_id = ANY($2)
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
            ORDER BY g.granted_at DESC
            "#,
        )
        .bind(member.community_id)
        .bind(&membership_ids)
        .fetch_all(&state.db)
        .await?
    };

    let mut grants_by_mem: std::collections::HashMap<Uuid, Vec<ManagedAccountGrantDto>> =
        std::collections::HashMap::new();
    for g in grant_rows {
        grants_by_mem
            .entry(g.membership_id)
            .or_default()
            .push(ManagedAccountGrantDto {
                id: g.id,
                membership_id: g.membership_id,
                capability: g.capability,
                mode: g.mode,
                area_id: g.area_id,
                area_label: g.area_label,
                site_id: g.site_id,
                site_label: g.site_label,
                operation_id: g.operation_id,
                expires_at: g.expires_at.and_then(|t| t.format(&Rfc3339).ok()),
                revoked_at: g.revoked_at.and_then(|t| t.format(&Rfc3339).ok()),
            });
    }

    let dtos: Vec<ManagedAccountDto> = rows
        .into_iter()
        .map(|r| ManagedAccountDto {
            active_grants: grants_by_mem.remove(&r.membership_id).unwrap_or_default(),
            account_id: r.account_id,
            membership_id: r.membership_id,
            username: r.username,
            role: r.role,
            disabled: r.disabled,
            must_change_password: r.must_change_password,
            scope_epoch: r.scope_epoch,
            area_id: r.area_id,
            area_label: r.area_label,
            household_id: r.household_id,
            household_code: r.household_code,
            resident_id: r.resident_id,
            resident_name: r.resident_name,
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

pub async fn create_account(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateAccountRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<CreatedAccountData>>), AppError> {
    member.require_coordinator()?;

    let username_norm = normalize_username(&req.username)?;
    validate_password_policy(&req.initial_password)?;

    let role = req.role.trim().to_ascii_lowercase();
    if !VALID_ROLES.contains(&role.as_str()) {
        return Err(AppError::InvalidInput("Role tidak valid.".to_string()));
    }

    // Scope rules:
    // - Desa coordinator can create RT coordinator (requires area_id), volunteer, or resident.
    // - RT coordinator can ONLY create volunteer or resident in their own RT area_id.
    if role == "coordinator" {
        if !member.is_desa_coordinator() {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Hanya koordinator desa yang dapat membuat akun koordinator RT.".to_string(),
            ));
        }
        if req.area_id.is_none() {
            return Err(AppError::InvalidInput(
                "Akun koordinator baru wajib terikat ke area_id (RT).".to_string(),
            ));
        }
    }

    let effective_area_id = if member.is_rt_coordinator() {
        if let Some(requested_area) = req.area_id {
            if Some(requested_area) != member.area_id {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Koordinator RT tidak dapat membuat akun untuk area lain.".to_string(),
                ));
            }
        }
        member.area_id
    } else {
        req.area_id
    };

    if role == "resident" && req.household_id.is_none() {
        return Err(AppError::InvalidInput(
            "Akun warga wajib memiliki household_id.".to_string(),
        ));
    }
    if role != "resident" && req.household_id.is_some() {
        return Err(AppError::InvalidInput(
            "household_id hanya berlaku untuk akun warga.".to_string(),
        ));
    }

    let password_hash = hash_password(&state.hash_semaphore, &req.initial_password).await?;

    let mut tx = state.db.begin().await?;

    let exists: Option<i32> =
        sqlx::query_scalar("SELECT 1 FROM accounts WHERE username_norm = $1 LIMIT 1")
            .bind(&username_norm)
            .fetch_optional(&mut *tx)
            .await?;
    if exists.is_some() {
        return Err(AppError::Conflict(
            "USERNAME_TAKEN",
            "Username sudah digunakan.".to_string(),
        ));
    }

    if let Some(a_id) = effective_area_id {
        let area_ok: Option<i32> = sqlx::query_scalar(
            "SELECT 1 FROM areas WHERE id = $1 AND community_id = $2 AND active = TRUE LIMIT 1",
        )
        .bind(a_id)
        .bind(member.community_id)
        .fetch_optional(&mut *tx)
        .await?;
        if area_ok.is_none() {
            return Err(AppError::NotFound);
        }
    }

    let mut resolved_area_id = effective_area_id;
    if let Some(hh_id) = req.household_id {
        let hh_area: Option<Uuid> = sqlx::query_scalar(
            "SELECT area_id FROM households WHERE id = $1 AND community_id = $2 AND active = TRUE LIMIT 1",
        )
        .bind(hh_id)
        .bind(member.community_id)
        .fetch_optional(&mut *tx)
        .await?;
        let Some(actual_hh_area) = hh_area else {
            return Err(AppError::NotFound);
        };
        if let Some(expected_area) = resolved_area_id {
            if expected_area != actual_hh_area {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Rumah tangga berada di luar cakupan area.".to_string(),
                ));
            }
        } else {
            resolved_area_id = Some(actual_hh_area);
        }
    }

    if let Some(res_id) = req.resident_id {
        let res_hh: Option<Uuid> = sqlx::query_scalar(
            "SELECT household_id FROM residents WHERE id = $1 AND community_id = $2 AND active = TRUE LIMIT 1",
        )
        .bind(res_id)
        .bind(member.community_id)
        .fetch_optional(&mut *tx)
        .await?;
        let Some(actual_res_hh) = res_hh else {
            return Err(AppError::NotFound);
        };
        if let Some(hh_id) = req.household_id {
            if actual_res_hh != hh_id {
                return Err(AppError::InvalidInput(
                    "resident_id tidak sesuai dengan household_id.".to_string(),
                ));
            }
        }
    }

    let account_id = Uuid::new_v4();
    let membership_id = Uuid::new_v4();

    sqlx::query(
        r#"
        INSERT INTO accounts (id, username_norm, password_hash, must_change_password, disabled)
        VALUES ($1, $2, $3, TRUE, FALSE)
        "#,
    )
    .bind(account_id)
    .bind(&username_norm)
    .bind(&password_hash)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active, scope_epoch)
        VALUES ($1, $2, $3, $4, $5, $6, TRUE, 1)
        "#,
    )
    .bind(membership_id)
    .bind(account_id)
    .bind(member.community_id)
    .bind(&role)
    .bind(resolved_area_id)
    .bind(req.household_id)
    .execute(&mut *tx)
    .await?;

    if req.household_id.is_some() || req.resident_id.is_some() {
        sqlx::query(
            r#"
            INSERT INTO account_subjects (id, community_id, membership_id, household_id, resident_id, granted_by)
            VALUES ($1, $2, $3, $4, $5, $6)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(membership_id)
        .bind(req.household_id)
        .bind(req.resident_id)
        .bind(member.account_id)
        .execute(&mut *tx)
        .await?;
    }

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'account.create', 'account', $4, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(account_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            CreatedAccountData {
                account_id,
                membership_id,
                username: username_norm,
                role,
                area_id: resolved_area_id,
                household_id: req.household_id,
                must_change_password: true,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

async fn authorize_coordinator_target<'c>(
    tx: &mut sqlx::Transaction<'c, sqlx::Postgres>,
    actor: &ActiveMember,
    target_account_id: Uuid,
) -> Result<(Uuid, String, Option<Uuid>), AppError> {
    actor.require_coordinator()?;
    if target_account_id == actor.account_id {
        return Err(AppError::InvalidInput(
            "Tidak dapat mengubah status atau mereset akun sendiri lewat endpoint admin."
                .to_string(),
        ));
    }

    let row: Option<(Uuid, String, Option<Uuid>)> = sqlx::query_as(
        r#"
        SELECT m.id, m.role, m.area_id
        FROM memberships m
        JOIN accounts a ON a.id = m.account_id
        WHERE m.account_id = $1 AND m.community_id = $2
        FOR UPDATE OF m, a
        "#,
    )
    .bind(target_account_id)
    .bind(actor.community_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some((target_mem_id, target_role, target_area_id)) = row else {
        return Err(AppError::NotFound);
    };

    if actor.is_rt_coordinator()
        && (target_role == "coordinator" || !actor.can_manage_area(target_area_id))
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Koordinator RT hanya dapat mengelola akun warga/relawan di RT sendiri.".to_string(),
        ));
    }
    // Even desa coordinator cannot reset/disable another desa coordinator via UI API
    if target_role == "coordinator" && target_area_id.is_none() {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Reset/nonaktifkan koordinator desa harus melalui CLI terotorisasi.".to_string(),
        ));
    }

    Ok((target_mem_id, target_role, target_area_id))
}

async fn revoke_all_account_credentials<'c>(
    tx: &mut sqlx::Transaction<'c, sqlx::Postgres>,
    target_account_id: Uuid,
    target_membership_id: Uuid,
    reason: &'static str,
) -> Result<(), AppError> {
    sqlx::query(
        r#"
        UPDATE refresh_families
        SET revoked_at = COALESCE(revoked_at, NOW()), revoke_reason = $2
        WHERE account_id = $1
        "#,
    )
    .bind(target_account_id)
    .bind(reason)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        "UPDATE sessions SET revoked_at = COALESCE(revoked_at, NOW()) WHERE account_id = $1",
    )
    .bind(target_account_id)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        "UPDATE devices SET status = 'revoked', revoked_at = COALESCE(revoked_at, NOW()) WHERE membership_id = $1",
    )
    .bind(target_membership_id)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        "UPDATE leases SET revoked_at = COALESCE(revoked_at, NOW()) WHERE membership_id = $1",
    )
    .bind(target_membership_id)
    .execute(&mut **tx)
    .await?;

    Ok(())
}

pub async fn reset_account_password(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(target_account_id): Path<Uuid>,
    Json(req): Json<ResetAccountPasswordRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<AccountStatusData>>), AppError> {
    validate_password_policy(&req.temporary_password)?;
    let new_hash = hash_password(&state.hash_semaphore, &req.temporary_password).await?;

    let mut tx = state.db.begin().await?;
    let (target_mem_id, _, _) =
        authorize_coordinator_target(&mut tx, &member, target_account_id).await?;

    sqlx::query(
        r#"
        UPDATE accounts
        SET password_hash = $2, must_change_password = TRUE, updated_at = NOW()
        WHERE id = $1
        "#,
    )
    .bind(target_account_id)
    .bind(&new_hash)
    .execute(&mut *tx)
    .await?;

    revoke_all_account_credentials(&mut tx, target_account_id, target_mem_id, "admin_reset")
        .await?;

    let new_scope_epoch: i64 = sqlx::query_scalar(
        r#"
        UPDATE memberships
        SET scope_epoch = scope_epoch + 1, version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING scope_epoch
        "#,
    )
    .bind(target_mem_id)
    .fetch_one(&mut *tx)
    .await?;

    let disabled: bool = sqlx::query_scalar("SELECT disabled FROM accounts WHERE id = $1")
        .bind(target_account_id)
        .fetch_one(&mut *tx)
        .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'account.reset_password', 'account', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(target_account_id)
    .bind(req.reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            AccountStatusData {
                account_id: target_account_id,
                membership_id: target_mem_id,
                disabled,
                must_change_password: true,
                new_scope_epoch,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn disable_account(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(target_account_id): Path<Uuid>,
    req: Option<Json<DisableAccountRequest>>,
) -> Result<(StatusCode, Json<ApiEnvelope<AccountStatusData>>), AppError> {
    let reason = req.and_then(|Json(r)| r.reason);

    let mut tx = state.db.begin().await?;
    let (target_mem_id, _, _) =
        authorize_coordinator_target(&mut tx, &member, target_account_id).await?;

    let must_change_password: bool = sqlx::query_scalar(
        r#"
        UPDATE accounts
        SET disabled = TRUE, updated_at = NOW()
        WHERE id = $1
        RETURNING must_change_password
        "#,
    )
    .bind(target_account_id)
    .fetch_one(&mut *tx)
    .await?;

    revoke_all_account_credentials(
        &mut tx,
        target_account_id,
        target_mem_id,
        "account_disabled",
    )
    .await?;

    sqlx::query(
        "UPDATE staff_grants SET revoked_at = COALESCE(revoked_at, NOW()) WHERE membership_id = $1",
    )
    .bind(target_mem_id)
    .execute(&mut *tx)
    .await?;

    let new_scope_epoch: i64 = sqlx::query_scalar(
        r#"
        UPDATE memberships
        SET active = FALSE, scope_epoch = scope_epoch + 1, version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING scope_epoch
        "#,
    )
    .bind(target_mem_id)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'account.disable', 'account', $4, $5, 'disabled')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(target_account_id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            AccountStatusData {
                account_id: target_account_id,
                membership_id: target_mem_id,
                disabled: true,
                must_change_password,
                new_scope_epoch,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn issue_grant(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<IssueGrantRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<GrantData>>), AppError> {
    if req.membership_id == member.membership_id {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak dapat menerbitkan grant untuk diri sendiri.".to_string(),
        ));
    }

    let capability = req.capability.trim().to_string();
    if !VALID_CAPABILITIES.contains(&capability.as_str()) {
        return Err(AppError::InvalidInput(
            "Capability tidak valid.".to_string(),
        ));
    }

    let mode = req
        .mode
        .unwrap_or_else(|| "operational".to_string())
        .trim()
        .to_ascii_lowercase();
    if mode != "operational" && mode != "drill" {
        return Err(AppError::InvalidInput(
            "Mode grant tidak valid.".to_string(),
        ));
    }

    let expires_at: Option<OffsetDateTime> = match req.expires_at {
        Some(ref raw) => {
            let parsed = OffsetDateTime::parse(raw.trim(), &Rfc3339).map_err(|_| {
                AppError::InvalidInput("Format expires_at harus RFC3339.".to_string())
            })?;
            if parsed <= OffsetDateTime::now_utc() {
                return Err(AppError::InvalidInput(
                    "expires_at harus di masa depan.".to_string(),
                ));
            }
            Some(parsed)
        }
        None => None,
    };

    let mut tx = state.db.begin().await?;

    if !member.is_desa_coordinator() {
        if capability == "issue_grants" {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Hanya koordinator desa yang dapat mendelegasikan izin issue_grants.".to_string(),
            ));
        }
        if let Some(actor_area) = member.area_id {
            if req.area_id != Some(actor_area) {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "Pemegang grant wilayah hanya dapat menerbitkan grant pada wilayahnya sendiri."
                        .to_string(),
                ));
            }
        }
        let matching_expiries = member
            .matching_grant_expiries_exec(
                &mut *tx,
                "issue_grants",
                Some(&mode),
                req.area_id,
                req.site_id,
                req.operation_id,
            )
            .await?;
        if matching_expiries.is_empty() {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak memiliki izin menerbitkan grant untuk scope/mode tersebut.".to_string(),
            ));
        }
        if !matching_expiries.iter().any(Option::is_none) {
            if let Some(max_actor_expiry) = matching_expiries.into_iter().flatten().max() {
                match expires_at {
                    None => {
                        return Err(AppError::Forbidden(
                            "FORBIDDEN",
                            "Grant turunan wajib memiliki expires_at yang tidak melebihi batas grant aktor."
                                .to_string(),
                        ));
                    }
                    Some(child_exp) if child_exp > max_actor_expiry => {
                        return Err(AppError::Forbidden(
                            "FORBIDDEN",
                            "expires_at grant turunan melebihi batas waktu grant aktor."
                                .to_string(),
                        ));
                    }
                    Some(_) => {}
                }
            }
        }
    }

    let target_mem: Option<(String, Option<Uuid>)> = sqlx::query_as(
        "SELECT role, area_id FROM memberships WHERE id = $1 AND community_id = $2 AND active = TRUE FOR UPDATE",
    )
    .bind(req.membership_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some((role, target_area_id)) = target_mem else {
        return Err(AppError::NotFound);
    };
    if role == "resident" {
        return Err(AppError::InvalidInput(
            "staff_grants tidak dapat diberikan ke membership warga.".to_string(),
        ));
    }
    // Fail-closed: a volunteer grant without any scope dimension used to behave as a
    // community-wide wildcard in every read predicate. TDD §3 allows volunteers only task
    // scope or an explicit site/operation/area grant, so refuse to issue an unscoped one.
    if role == "volunteer"
        && req.area_id.is_none()
        && req.site_id.is_none()
        && req.operation_id.is_none()
    {
        return Err(AppError::InvalidInput(
            "Grant relawan wajib memiliki minimal satu scope: area_id, site_id, atau operation_id."
                .to_string(),
        ));
    }
    if !member.is_desa_coordinator()
        && (role == "coordinator" || (member.area_id.is_some() && target_area_id != member.area_id))
    {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak dapat menerbitkan grant untuk koordinator atau anggota lintas wilayah."
                .to_string(),
        ));
    }

    if let Some(area_id) = req.area_id {
        let area_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM areas WHERE id = $1 AND community_id = $2)",
        )
        .bind(area_id)
        .bind(member.community_id)
        .fetch_one(&mut *tx)
        .await?;
        if !area_ok {
            return Err(AppError::NotFound);
        }
    }
    if let Some(site_id) = req.site_id {
        let site_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM sites WHERE id = $1 AND community_id = $2)",
        )
        .bind(site_id)
        .bind(member.community_id)
        .fetch_one(&mut *tx)
        .await?;
        if !site_ok {
            return Err(AppError::NotFound);
        }
    }
    if let Some(op_id) = req.operation_id {
        let op_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3)",
        )
        .bind(op_id)
        .bind(member.community_id)
        .bind(&mode)
        .fetch_one(&mut *tx)
        .await?;
        if !op_ok {
            return Err(AppError::NotFound);
        }
    }

    let grant_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability,
            area_id, site_id, operation_id, mode, granted_by, expires_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
        "#,
    )
    .bind(grant_id)
    .bind(member.community_id)
    .bind(req.membership_id)
    .bind(&capability)
    .bind(req.area_id)
    .bind(req.site_id)
    .bind(req.operation_id)
    .bind(&mode)
    .bind(member.account_id)
    .bind(expires_at)
    .execute(&mut *tx)
    .await?;

    let new_scope_epoch: i64 = sqlx::query_scalar(
        r#"
        UPDATE memberships
        SET scope_epoch = scope_epoch + 1, version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING scope_epoch
        "#,
    )
    .bind(req.membership_id)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'grant.issue', 'staff_grant', $4, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(grant_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            GrantData {
                grant_id,
                membership_id: req.membership_id,
                capability,
                mode,
                new_scope_epoch,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn revoke_grant(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(grant_id): Path<Uuid>,
    req: Option<Json<RevokeGrantRequest>>,
) -> Result<(StatusCode, Json<ApiEnvelope<RevokeGrantData>>), AppError> {
    let reason = req.and_then(|Json(r)| r.reason);

    let mut tx = state.db.begin().await?;

    #[derive(sqlx::FromRow)]
    struct TargetGrantRow {
        membership_id: Uuid,
        mode: String,
        area_id: Option<Uuid>,
        site_id: Option<Uuid>,
        operation_id: Option<Uuid>,
        target_role: String,
        target_mem_area: Option<Uuid>,
    }

    let target_grant = sqlx::query_as::<_, TargetGrantRow>(
        r#"
        SELECT
            g.membership_id,
            g.mode,
            g.area_id,
            g.site_id,
            g.operation_id,
            m.role AS target_role,
            m.area_id AS target_mem_area
        FROM staff_grants g
        JOIN memberships m ON m.community_id = g.community_id AND m.id = g.membership_id
        WHERE g.id = $1 AND g.community_id = $2
        FOR UPDATE OF g
        "#,
    )
    .bind(grant_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(target) = target_grant else {
        return Err(AppError::NotFound);
    };
    let target_membership_id = target.membership_id;

    if target_membership_id == member.membership_id {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak dapat mencabut grant milik sendiri.".to_string(),
        ));
    }

    if !member.is_desa_coordinator() {
        let has_scoped = member
            .has_scoped_capability_exec(
                &mut *tx,
                "issue_grants",
                Some(&target.mode),
                target.area_id,
                target.site_id,
                target.operation_id,
            )
            .await?;
        if !has_scoped
            || target.target_role == "coordinator"
            || (member.area_id.is_some()
                && (target.area_id != member.area_id || target.target_mem_area != member.area_id))
        {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak memiliki izin mencabut grant untuk scope/mode tersebut.".to_string(),
            ));
        }
    }

    sqlx::query("UPDATE staff_grants SET revoked_at = COALESCE(revoked_at, NOW()) WHERE id = $1")
        .bind(grant_id)
        .execute(&mut *tx)
        .await?;

    let new_scope_epoch: i64 = sqlx::query_scalar(
        r#"
        UPDATE memberships
        SET scope_epoch = scope_epoch + 1, version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING scope_epoch
        "#,
    )
    .bind(target_membership_id)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'grant.revoke', 'staff_grant', $4, $5, 'revoked')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(grant_id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RevokeGrantData {
                grant_id,
                status: "revoked",
                new_scope_epoch,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
