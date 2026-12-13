use axum::{
    extract::{Path, State},
    http::StatusCode,
    Json,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::VerifyingKey;
use serde::{Deserialize, Serialize};
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::envelope::{wrap_response, ApiEnvelope},
    app_state::AppState,
    devices::{sign_lease_claims, MAX_LEASE_DURATION_SECS},
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Deserialize)]
pub struct ProvisionDeviceRequest {
    pub key_id: Uuid,
    pub public_key_b64: String,
    pub label: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct LeaseDto {
    pub lease_id: Uuid,
    pub claims_b64: String,
    pub signature_b64: String,
    pub server_key_id: Uuid,
    pub server_public_key_b64: String,
    pub issued_at: String,
    pub expires_at: String,
    pub scope_epoch: i64,
    pub roster_version: i64,
}

#[derive(Debug, Serialize)]
pub struct ProvisionDeviceData {
    pub device_id: Uuid,
    pub key_id: Uuid,
    pub lease: LeaseDto,
}

#[derive(Debug, Serialize)]
pub struct ServerTrustKeyDto {
    pub key_id: Uuid,
    pub public_key_b64: String,
}

#[derive(Debug, Serialize)]
pub struct RosterDeviceDto {
    pub device_id: Uuid,
    pub key_id: Uuid,
    pub membership_id: Uuid,
    pub account_id: Uuid,
    pub role: String,
    pub area_id: Option<Uuid>,
    pub public_key_b64: String,
    pub label: Option<String>,
    pub lease_id: Option<Uuid>,
    pub lease_expires_at: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct RosterDeviceRow {
    device_id: Uuid,
    key_id: Uuid,
    membership_id: Uuid,
    account_id: Uuid,
    role: String,
    area_id: Option<Uuid>,
    public_key: Vec<u8>,
    label: Option<String>,
    lease_id: Option<Uuid>,
    lease_expires_at: Option<OffsetDateTime>,
}

#[derive(Debug, Serialize)]
pub struct DeviceTrustData {
    pub roster_version: i64,
    pub server_keys: Vec<ServerTrustKeyDto>,
    pub devices: Vec<RosterDeviceDto>,
}

#[derive(Debug, Deserialize, Default)]
pub struct RevokeDeviceRequest {
    pub reason: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct RevokeDeviceData {
    pub device_id: Uuid,
    pub status: &'static str,
    pub new_scope_epoch: i64,
    pub new_roster_version: i64,
}

pub async fn provision_device(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<ProvisionDeviceRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<ProvisionDeviceData>>), AppError> {
    if let Some(ref lbl) = req.label {
        if lbl.chars().count() > 64 {
            return Err(AppError::InvalidInput(
                "Label perangkat maksimal 64 karakter.".to_string(),
            ));
        }
    }

    let pub_vec = URL_SAFE_NO_PAD
        .decode(req.public_key_b64.trim())
        .map_err(|_| AppError::InvalidInput("public_key_b64 bukan base64url valid.".to_string()))?;
    let pub_arr: [u8; 32] = pub_vec
        .try_into()
        .map_err(|_| AppError::InvalidInput("public_key Ed25519 harus 32 byte.".to_string()))?;
    VerifyingKey::from_bytes(&pub_arr)
        .map_err(|_| AppError::InvalidInput("public_key Ed25519 tidak valid.".to_string()))?;

    state.ensure_server_trust_key().await?;

    let now = OffsetDateTime::now_utc();
    let max_lease_exp = now + Duration::seconds(MAX_LEASE_DURATION_SECS);
    let expires_at = max_lease_exp.min(member.refresh_expires_at);
    if expires_at <= now {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Sesi hampir berakhir, silakan refresh sebelum provisi perangkat.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;

    let existing: Option<(Uuid, Uuid, Vec<u8>, String)> = sqlx::query_as(
        r#"
        SELECT id, membership_id, public_key, status
        FROM devices
        WHERE key_id = $1 OR public_key = $2
        LIMIT 1
        FOR UPDATE
        "#,
    )
    .bind(req.key_id)
    .bind(pub_arr.as_slice())
    .fetch_optional(&mut *tx)
    .await?;

    let device_id = if let Some((existing_id, existing_mem, existing_pub, existing_status)) =
        existing
    {
        if existing_mem != member.membership_id
            || existing_pub.as_slice() != pub_arr.as_slice()
            || existing_status != "active"
        {
            return Err(AppError::Conflict(
                "KEY_CONFLICT",
                "Kunci perangkat sudah terdaftar atau telah dicabut.".to_string(),
            ));
        }
        sqlx::query("UPDATE devices SET last_seen_at = NOW() WHERE id = $1")
            .bind(existing_id)
            .execute(&mut *tx)
            .await?;
        existing_id
    } else {
        let new_dev_id = Uuid::new_v4();
        sqlx::query(
            r#"
            INSERT INTO devices (
                id, community_id, membership_id, account_id, key_id, public_key, label, status, last_seen_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, 'active', NOW())
            "#,
        )
        .bind(new_dev_id)
        .bind(member.community_id)
        .bind(member.membership_id)
        .bind(member.account_id)
        .bind(req.key_id)
        .bind(pub_arr.as_slice())
        .bind(&req.label)
        .execute(&mut *tx)
        .await?;
        new_dev_id
    };

    sqlx::query("UPDATE sessions SET device_id = $2 WHERE id = $1")
        .bind(member.session_id)
        .bind(device_id)
        .execute(&mut *tx)
        .await?;

    let roster_version: i64 = sqlx::query_scalar(
        r#"
        UPDATE communities
        SET version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING version
        "#,
    )
    .bind(member.community_id)
    .fetch_one(&mut *tx)
    .await?;

    let lease_id = Uuid::new_v4();
    let signed = sign_lease_claims(
        &state.lease_signing_key,
        state.lease_signing_key_id,
        lease_id,
        member.community_id,
        member.membership_id,
        member.account_id,
        device_id,
        req.key_id,
        member.scope_epoch,
        roster_version,
        now,
        expires_at,
    )?;

    sqlx::query(
        r#"
        INSERT INTO leases (
            id, community_id, device_id, membership_id, scope_epoch,
            roster_version, issued_at, expires_at, signed_claims_hash
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
        "#,
    )
    .bind(lease_id)
    .bind(member.community_id)
    .bind(device_id)
    .bind(member.membership_id)
    .bind(member.scope_epoch)
    .bind(roster_version)
    .bind(now)
    .bind(expires_at)
    .bind(signed.claims_hash.as_slice())
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'device.provision', 'device', $4, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(device_id)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    let server_pub_b64 = URL_SAFE_NO_PAD.encode(state.lease_signing_key.verifying_key().to_bytes());

    let data = ProvisionDeviceData {
        device_id,
        key_id: req.key_id,
        lease: LeaseDto {
            lease_id,
            claims_b64: signed.claims_b64,
            signature_b64: signed.signature_b64,
            server_key_id: state.lease_signing_key_id,
            server_public_key_b64: server_pub_b64,
            issued_at: signed.issued_at_iso,
            expires_at: signed.expires_at_iso,
            scope_epoch: member.scope_epoch,
            roster_version,
        },
    };

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            data,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn get_device_trust(
    State(state): State<AppState>,
    member: ActiveMember,
) -> Result<(StatusCode, Json<ApiEnvelope<DeviceTrustData>>), AppError> {
    state.ensure_server_trust_key().await?;

    let roster_version: i64 =
        sqlx::query_scalar::<_, i64>("SELECT version FROM communities WHERE id = $1")
            .bind(member.community_id)
            .fetch_one(&state.db)
            .await?;

    let key_rows: Vec<(Uuid, Vec<u8>)> = sqlx::query_as(
        r#"
        SELECT key_id, public_key
        FROM trust_keys
        WHERE purpose = 'lease_signing' AND retired_at IS NULL
        ORDER BY created_at DESC
        "#,
    )
    .fetch_all(&state.db)
    .await?;

    let server_keys = key_rows
        .into_iter()
        .map(|(key_id, pk)| ServerTrustKeyDto {
            key_id,
            public_key_b64: URL_SAFE_NO_PAD.encode(pk),
        })
        .collect();

    // Residents only see their own registered devices; volunteers & coordinators see
    // active staff/volunteer devices in their community (plus own devices) for QR verification.
    let device_rows = if member.role == "resident" {
        sqlx::query_as::<_, RosterDeviceRow>(
            r#"
            SELECT
                d.id AS device_id, d.key_id, d.membership_id, d.account_id,
                m.role, m.area_id, d.public_key, d.label,
                l.id AS lease_id, l.expires_at AS lease_expires_at
            FROM devices d
            JOIN memberships m ON m.community_id = d.community_id AND m.id = d.membership_id
            LEFT JOIN LATERAL (
                SELECT id, expires_at
                FROM leases
                WHERE device_id = d.id
                  AND community_id = d.community_id
                  AND revoked_at IS NULL
                  AND expires_at > NOW()
                ORDER BY issued_at DESC
                LIMIT 1
            ) l ON TRUE
            WHERE d.community_id = $1 AND d.membership_id = $2 AND d.status = 'active' AND m.active = TRUE
            ORDER BY d.created_at ASC
            "#,
        )
        .bind(member.community_id)
        .bind(member.membership_id)
        .fetch_all(&state.db)
        .await?
    } else {
        sqlx::query_as::<_, RosterDeviceRow>(
            r#"
            SELECT
                d.id AS device_id, d.key_id, d.membership_id, d.account_id,
                m.role, m.area_id, d.public_key, d.label,
                l.id AS lease_id, l.expires_at AS lease_expires_at
            FROM devices d
            JOIN memberships m ON m.community_id = d.community_id AND m.id = d.membership_id
            LEFT JOIN LATERAL (
                SELECT id, expires_at
                FROM leases
                WHERE device_id = d.id
                  AND community_id = d.community_id
                  AND revoked_at IS NULL
                  AND expires_at > NOW()
                ORDER BY issued_at DESC
                LIMIT 1
            ) l ON TRUE
            WHERE d.community_id = $1
              AND d.status = 'active'
              AND m.active = TRUE
              AND (m.role IN ('volunteer', 'coordinator') OR d.membership_id = $2)
            ORDER BY d.created_at ASC
            "#,
        )
        .bind(member.community_id)
        .bind(member.membership_id)
        .fetch_all(&state.db)
        .await?
    };

    let devices = device_rows
        .into_iter()
        .map(|row| RosterDeviceDto {
            device_id: row.device_id,
            key_id: row.key_id,
            membership_id: row.membership_id,
            account_id: row.account_id,
            role: row.role,
            area_id: row.area_id,
            public_key_b64: URL_SAFE_NO_PAD.encode(row.public_key),
            label: row.label,
            lease_id: row.lease_id,
            lease_expires_at: row.lease_expires_at.map(crate::api::cycles::format_utc),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            DeviceTrustData {
                roster_version,
                server_keys,
                devices,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn revoke_device(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(target_device_id): Path<Uuid>,
    req: Option<Json<RevokeDeviceRequest>>,
) -> Result<(StatusCode, Json<ApiEnvelope<RevokeDeviceData>>), AppError> {
    let reason = req
        .and_then(|Json(r)| r.reason)
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    if let Some(ref r) = reason {
        if r.chars().count() > 240 {
            return Err(AppError::InvalidInput(
                "Alasan pencabutan maksimal 240 karakter.".to_string(),
            ));
        }
    }

    let mut tx = state.db.begin().await?;

    // Align lock order with sync ingest and account lifecycle: memberships -> devices -> leases.
    let target_mem_id: Option<Uuid> =
        sqlx::query_scalar("SELECT membership_id FROM devices WHERE id = $1 AND community_id = $2")
            .bind(target_device_id)
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;

    let Some(target_membership_id) = target_mem_id else {
        // Cross-community or unknown device returns 404 without leaking existence
        return Err(AppError::NotFound);
    };

    let mem_target: Option<(String, Option<Uuid>)> = sqlx::query_as(
        "SELECT role, area_id FROM memberships WHERE id = $1 AND community_id = $2 FOR UPDATE",
    )
    .bind(target_membership_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some((target_role, target_area_id)) = mem_target else {
        return Err(AppError::NotFound);
    };

    let target_account_id: Option<Uuid> = sqlx::query_scalar(
        "SELECT account_id FROM devices WHERE id = $1 AND community_id = $2 FOR UPDATE",
    )
    .bind(target_device_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(target_account_id) = target_account_id else {
        return Err(AppError::NotFound);
    };

    let is_self = target_account_id == member.account_id;
    if !is_self {
        member.require_coordinator()?;
        if member.is_rt_coordinator()
            && (target_role == "coordinator" || !member.can_manage_area(target_area_id))
        {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Koordinator RT hanya dapat mencabut perangkat warga/relawan di RT sendiri."
                    .to_string(),
            ));
        }
    }

    sqlx::query(
        "UPDATE devices SET status = 'revoked', revoked_at = COALESCE(revoked_at, NOW()) WHERE id = $1",
    )
    .bind(target_device_id)
    .execute(&mut *tx)
    .await?;

    sqlx::query("UPDATE leases SET revoked_at = COALESCE(revoked_at, NOW()) WHERE device_id = $1")
        .bind(target_device_id)
        .execute(&mut *tx)
        .await?;

    sqlx::query(
        "UPDATE sessions SET revoked_at = COALESCE(revoked_at, NOW()) WHERE device_id = $1",
    )
    .bind(target_device_id)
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

    let new_roster_version: i64 = sqlx::query_scalar(
        r#"
        UPDATE communities
        SET version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING version
        "#,
    )
    .bind(member.community_id)
    .fetch_one(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'device.revoke', 'device', $4, $5, 'revoked')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(target_device_id)
    .bind(reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    let response_epoch = if is_self {
        new_scope_epoch
    } else {
        member.scope_epoch
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RevokeDeviceData {
                device_id: target_device_id,
                status: "revoked",
                new_scope_epoch,
                new_roster_version,
            },
            state.magma_mode,
            Some(response_epoch),
        )),
    ))
}
