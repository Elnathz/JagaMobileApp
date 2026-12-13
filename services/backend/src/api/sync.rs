use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, Transaction};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{
            append_community_change_tx, append_inbox_item_tx, append_scoped_change_tx, format_utc,
            hex_encode, parse_cycle_mode, ChangeLogEntry, InboxItemInput, ScopedChangeLogEntry,
        },
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
    sync::{
        canonical_hash_sha256, parse_strict_canonical_jcs_object, verify_jaga2_signature,
        EnvelopeError, MAX_CANONICAL_BODY_BYTES,
    },
};
use time::{Duration, UtcOffset};

const MAX_SYNC_BATCH: usize = 25;

#[derive(Debug, Deserialize)]
pub struct SubmitEventsRequest {
    pub events: Vec<SignedEventSubmission>,
}

#[derive(Debug, Deserialize)]
pub struct SignedEventSubmission {
    pub body_b64: String,
    pub signature_b64: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct JagaEventBody {
    schema_version: i16,
    event_id: Uuid,
    #[serde(rename = "type")]
    event_type: String,
    community_id: Uuid,
    mode: String,
    cycle_id: Option<Uuid>,
    report_version_id: Option<Uuid>,
    operation_id: Option<Uuid>,
    #[allow(dead_code)]
    journal_id: Option<Uuid>,
    subject_kind: String,
    subject_id: Uuid,
    actor_id: Uuid,
    device_id: Uuid,
    key_id: Uuid,
    lease_id: Uuid,
    occurred_at: String,
    expected_version: Option<i64>,
    payload: serde_json::Value,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct AckPayload {
    channel: String,
    confirmation_method: String,
    task_id: Option<Uuid>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct DistributionPayload {
    channel: String,
    distribution_ref: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct HelpRequestedPayload {
    category: String,
    subject_ref_id: Uuid,
    #[allow(dead_code)]
    task_id: Option<Uuid>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct EmptyPayload {}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct TaskOutcomePayload {
    outcome: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct WhereaboutsReportedPayload {
    status: String,
    site_id: Option<Uuid>,
    report_method: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct WhereaboutsVerifiedPayload {
    verified_kind: String,
    site_id: Option<Uuid>,
    method: String,
    evidence_ref: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct StayCheckedOutPayload {
    site_id: Uuid,
    evidence_ref: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct VisitorObservedPayload {
    site_id: Uuid,
    observation_code: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct NeedObservedPayload {
    need_code: String,
    observed_state: String,
    source_method: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct ContingencyObservedPayload {
    authority_ref: String,
    site_id: Option<Uuid>,
    kind: String,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct HandoverObservedPayload {
    handover_id: Uuid,
    ack_code: String,
}

#[derive(Debug, Serialize)]
pub struct EventReceiptDto {
    pub event_id: Uuid,
    pub body_sha256_hex: String,
    pub result: String,
    pub applied: bool,
    pub duplicate: bool,
    pub code: String,
    pub server_received_at: String,
    pub change_seq: Option<i64>,
    pub resource_version: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct SubmitEventsData {
    pub receipts: Vec<EventReceiptDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct DeviceAuthRow {
    public_key: Vec<u8>,
    status: String,
    revoked_at: Option<OffsetDateTime>,
}

#[derive(Debug, sqlx::FromRow)]
struct LeaseAuthRow {
    scope_epoch: i64,
    issued_at: OffsetDateTime,
    expires_at: OffsetDateTime,
    revoked_at: Option<OffsetDateTime>,
}

#[derive(Debug, sqlx::FromRow)]
struct ExistingReceiptRow {
    community_id: Uuid,
    actor_id: Uuid,
    canonical_hash: Vec<u8>,
    result: String,
    applied: bool,
    code: String,
    change_seq: Option<i64>,
    resource_version: Option<i64>,
    server_received_at: OffsetDateTime,
}

#[derive(Debug, sqlx::FromRow)]
struct TaskRow {
    id: Uuid,
    status: String,
    version: i64,
    assignee_membership_id: Uuid,
    household_id: Option<Uuid>,
    resident_id: Option<Uuid>,
    cycle_id: Option<Uuid>,
    operation_id: Option<Uuid>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ChangesQuery {
    pub mode: Option<String>,
    pub since: Option<i64>,
    pub epoch: Option<i64>,
    pub scope_epoch: Option<i64>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct ChangeDbRow {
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
pub struct ChangeItemDto {
    pub seq: i64,
    pub entity_kind: String,
    pub entity_id: Uuid,
    pub op: String,
    pub entity_version: Option<i64>,
    pub scope_area_id: Option<Uuid>,
    pub scope_operation_id: Option<Uuid>,
    pub scope_site_id: Option<Uuid>,
    pub created_at: String,
}

#[derive(Debug, Serialize)]
pub struct ChangesData {
    pub mode: String,
    pub epoch: i64,
    pub last_seq: i64,
    pub has_more: bool,
    pub changes: Vec<ChangeItemDto>,
}

struct EventOutcome {
    result: &'static str,
    applied: bool,
    code: &'static str,
    change_seq: Option<i64>,
    resource_version: Option<i64>,
}

impl EventOutcome {
    fn accepted(
        code: &'static str,
        change_seq: Option<i64>,
        resource_version: Option<i64>,
    ) -> Self {
        Self {
            result: "accepted",
            applied: true,
            code,
            change_seq,
            resource_version,
        }
    }

    fn accepted_noop(code: &'static str, resource_version: Option<i64>) -> Self {
        Self {
            result: "accepted",
            applied: false,
            code,
            change_seq: None,
            resource_version,
        }
    }

    fn rejected(code: &'static str) -> Self {
        Self {
            result: "rejected",
            applied: false,
            code,
            change_seq: None,
            resource_version: None,
        }
    }

    fn review_required(code: &'static str) -> Self {
        Self {
            result: "review_required",
            applied: false,
            code,
            change_seq: None,
            resource_version: None,
        }
    }
}

struct ValidatedEventInput {
    body_bytes: Vec<u8>,
    sig_bytes: Vec<u8>,
    canonical_hash: [u8; 32],
    body: JagaEventBody,
    occurred_at: OffsetDateTime,
}

fn validate_event_input(
    member: &ActiveMember,
    submission: &SignedEventSubmission,
) -> Result<ValidatedEventInput, AppError> {
    let body_bytes = URL_SAFE_NO_PAD
        .decode(&submission.body_b64)
        .map_err(|_| AppError::InvalidInput("body_b64 bukan base64url valid.".to_string()))?;
    if body_bytes.is_empty() || body_bytes.len() > MAX_CANONICAL_BODY_BYTES {
        return Err(AppError::InvalidInput(format!(
            "Ukuran canonical body harus 1-{MAX_CANONICAL_BODY_BYTES} byte."
        )));
    }

    let sig_bytes = URL_SAFE_NO_PAD
        .decode(&submission.signature_b64)
        .map_err(|_| AppError::InvalidInput("signature_b64 bukan base64url valid.".to_string()))?;
    if sig_bytes.len() != 64 {
        return Err(AppError::InvalidInput(
            "signature_b64 harus 64 byte.".to_string(),
        ));
    }

    let canonical_val =
        parse_strict_canonical_jcs_object(&body_bytes).map_err(|err| match err {
            EnvelopeError::DuplicateJsonKey => AppError::InvalidInput(
                "Canonical body event memiliki kunci JSON duplikat.".to_string(),
            ),
            EnvelopeError::NonCanonicalJson => AppError::InvalidInput(
                "Body event wajib berbentuk RFC 8785 JCS canonical bytes.".to_string(),
            ),
            _ => AppError::InvalidInput(
                "Canonical body event harus berupa JSON object UTF-8 valid.".to_string(),
            ),
        })?;

    let body: JagaEventBody = serde_json::from_value(canonical_val)
        .map_err(|err| AppError::InvalidInput(format!("Schema event tidak valid: {err}")))?;

    if body.schema_version != 2 {
        return Err(AppError::InvalidInput(
            "schema_version harus bernilai 2.".to_string(),
        ));
    }
    if body.mode != "operational" && body.mode != "drill" {
        return Err(AppError::InvalidInput(
            "mode event harus 'operational' atau 'drill'.".to_string(),
        ));
    }
    if body.expected_version.is_some_and(|v| v < 1) {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    if !body.payload.is_object() {
        return Err(AppError::InvalidInput(
            "payload event harus berupa JSON object.".to_string(),
        ));
    }

    let occurred_at = OffsetDateTime::parse(&body.occurred_at, &Rfc3339)
        .map_err(|_| AppError::InvalidInput("occurred_at harus format RFC3339 UTC.".to_string()))?;
    if occurred_at.offset() != UtcOffset::UTC {
        return Err(AppError::InvalidInput(
            "occurred_at harus menggunakan UTC ('Z').".to_string(),
        ));
    }

    if body.community_id != member.community_id {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "community_id event tidak cocok dengan sesi aktif.".to_string(),
        ));
    }
    if body.actor_id != member.account_id && member.role != "coordinator" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator yang diizinkan melakukan QR relay event milik anggota lain."
                .to_string(),
        ));
    }

    let canonical_hash = canonical_hash_sha256(&body_bytes);
    Ok(ValidatedEventInput {
        body_bytes,
        sig_bytes,
        canonical_hash,
        body,
        occurred_at,
    })
}

#[derive(Debug, sqlx::FromRow)]
struct MembershipActorRow {
    id: Uuid,
    role: String,
    area_id: Option<Uuid>,
    household_id: Option<Uuid>,
    scope_epoch: i64,
}

impl MembershipActorRow {
    fn into_active_member(self, template: &ActiveMember, account_id: Uuid) -> ActiveMember {
        ActiveMember {
            session_id: template.session_id,
            family_id: template.family_id,
            account_id,
            device_id: None,
            refresh_expires_at: template.refresh_expires_at,
            membership_id: self.id,
            community_id: template.community_id,
            role: self.role,
            area_id: self.area_id,
            household_id: self.household_id,
            scope_epoch: self.scope_epoch,
        }
    }
}

async fn resolve_event_actor_db(
    state: &AppState,
    member: &ActiveMember,
    actor_id: Uuid,
) -> Result<ActiveMember, AppError> {
    if actor_id == member.account_id {
        return Ok(member.clone());
    }
    let row = sqlx::query_as::<_, MembershipActorRow>(
        r#"
        SELECT id, role, area_id, household_id, scope_epoch
        FROM memberships
        WHERE community_id = $1 AND account_id = $2 AND active = TRUE
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(actor_id)
    .fetch_optional(&state.db)
    .await?;

    let Some(row) = row else {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Aktor asal event relay tidak memiliki keanggotaan aktif pada komunitas ini."
                .to_string(),
        ));
    };

    Ok(row.into_active_member(member, actor_id))
}

async fn verify_batch_auth_precommit(
    state: &AppState,
    member: &ActiveMember,
    items: &[ValidatedEventInput],
) -> Result<(), AppError> {
    for item in items {
        let actor = resolve_event_actor_db(state, member, item.body.actor_id).await?;

        let device_row = sqlx::query_as::<_, DeviceAuthRow>(
            r#"
            SELECT public_key, status, revoked_at
            FROM devices
            WHERE id = $1
              AND community_id = $2
              AND membership_id = $3
              AND account_id = $4
              AND key_id = $5
            "#,
        )
        .bind(item.body.device_id)
        .bind(actor.community_id)
        .bind(actor.membership_id)
        .bind(actor.account_id)
        .bind(item.body.key_id)
        .fetch_optional(&state.db)
        .await?;

        let Some(device) = device_row else {
            return Err(AppError::Forbidden(
                "DEVICE_REVOKED_OR_INVALID",
                "Perangkat atau key_id tidak aktif.".to_string(),
            ));
        };
        if device.status != "active" || device.revoked_at.is_some() {
            return Err(AppError::Forbidden(
                "DEVICE_REVOKED_OR_INVALID",
                "Perangkat atau key_id telah dicabut.".to_string(),
            ));
        }

        let pub_key: [u8; 32] = device
            .public_key
            .try_into()
            .map_err(|_| AppError::InternalMsg("invalid stored device public key length".into()))?;
        verify_jaga2_signature(&pub_key, &item.body_bytes, &item.sig_bytes).map_err(|_| {
            AppError::Unauthorized(
                "INVALID_SIGNATURE",
                "Tanda tangan JAGA2 tidak valid.".to_string(),
            )
        })?;

        let existing_owner: Option<(Uuid, Uuid)> =
            sqlx::query_as("SELECT community_id, actor_id FROM events WHERE event_id = $1")
                .bind(item.body.event_id)
                .fetch_optional(&state.db)
                .await?;

        if let Some((ev_comm, ev_actor)) = existing_owner {
            if ev_comm != actor.community_id || ev_actor != actor.account_id {
                return Err(AppError::Forbidden(
                    "FORBIDDEN",
                    "event_id sudah digunakan oleh aktor atau komunitas lain.".to_string(),
                ));
            }
            // Persisted event owned by this authenticated actor/device: allow replay
            // lookup in process_single_event even if lease later expired.
            continue;
        }

        let lease_row = sqlx::query_as::<_, LeaseAuthRow>(
            r#"
            SELECT scope_epoch, issued_at, expires_at, revoked_at
            FROM leases
            WHERE id = $1
              AND community_id = $2
              AND device_id = $3
              AND membership_id = $4
            "#,
        )
        .bind(item.body.lease_id)
        .bind(actor.community_id)
        .bind(item.body.device_id)
        .bind(actor.membership_id)
        .fetch_optional(&state.db)
        .await?;

        let Some(lease) = lease_row else {
            return Err(AppError::Forbidden(
                "LEASE_INVALID_OR_EXPIRED",
                "Lease perangkat tidak ditemukan.".to_string(),
            ));
        };
        if lease.revoked_at.is_some()
            || lease.expires_at <= OffsetDateTime::now_utc()
            || lease.scope_epoch != actor.scope_epoch
        {
            return Err(AppError::Forbidden(
                "LEASE_INVALID_OR_EXPIRED",
                "Lease perangkat tidak valid, kadaluarsa, atau scope_epoch usang.".to_string(),
            ));
        }
    }
    Ok(())
}

pub async fn submit_sync_events(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<SubmitEventsRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<SubmitEventsData>>), AppError> {
    if req.events.is_empty() || req.events.len() > MAX_SYNC_BATCH {
        return Err(AppError::InvalidInput(format!(
            "Jumlah event per batch harus 1-{MAX_SYNC_BATCH}."
        )));
    }

    // Validate entire batch structure, strict JCS bytes, duplicate keys, signatures,
    // and device/lease state BEFORE committing any item so a 4xx never follows partial commits.
    let mut validated = Vec::with_capacity(req.events.len());
    for submission in &req.events {
        validated.push(validate_event_input(&member, submission)?);
    }
    verify_batch_auth_precommit(&state, &member, &validated).await?;

    let mut receipts = Vec::with_capacity(validated.len());
    for (idx, item) in validated.iter().enumerate() {
        let receipt = process_single_event(&state, &member, item, idx > 0).await?;
        receipts.push(receipt);
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            SubmitEventsData { receipts },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

fn retryable_receipt(event_id: Uuid, body_hash_hex: String, code: &'static str) -> EventReceiptDto {
    EventReceiptDto {
        event_id,
        body_sha256_hex: body_hash_hex,
        result: "retryable".to_string(),
        applied: false,
        duplicate: false,
        code: code.to_string(),
        server_received_at: format_utc(OffsetDateTime::now_utc()),
        change_seq: None,
        resource_version: None,
    }
}

async fn load_existing_receipt_tx(
    tx: &mut Transaction<'_, Postgres>,
    event_id: Uuid,
) -> Result<Option<ExistingReceiptRow>, AppError> {
    sqlx::query_as::<_, ExistingReceiptRow>(
        r#"
        SELECT e.community_id, e.actor_id, r.canonical_hash, r.result, r.applied, r.code,
               r.change_seq, r.resource_version, r.server_received_at
        FROM events e
        JOIN receipts r ON r.event_id = e.event_id
        WHERE e.event_id = $1
        FOR SHARE OF r
        "#,
    )
    .bind(event_id)
    .fetch_optional(&mut **tx)
    .await
    .map_err(AppError::from)
}

async fn resolve_existing_receipt_tx(
    mut tx: Transaction<'_, Postgres>,
    member: &ActiveMember,
    input: &ValidatedEventInput,
    body_hash_hex: String,
    prev: ExistingReceiptRow,
    prior_items_committed: bool,
) -> Result<EventReceiptDto, AppError> {
    if prev.community_id != member.community_id || prev.actor_id != input.body.actor_id {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "event_id sudah digunakan oleh aktor atau komunitas lain.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            input.body.event_id,
            body_hash_hex,
            "EVENT_ID_OWNERSHIP_MISMATCH",
        ));
    }

    if prev.canonical_hash.as_slice() != input.canonical_hash.as_slice() {
        sqlx::query(
            r#"
            INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
            VALUES ($1, $2, $3, 'sync.event_hash_conflict', 'event', $4, 'EVENT_ID_PAYLOAD_CONFLICT', 'rejected')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(member.account_id)
        .bind(input.body.event_id)
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;

        return Ok(EventReceiptDto {
            event_id: input.body.event_id,
            body_sha256_hex: body_hash_hex,
            result: "rejected".to_string(),
            applied: false,
            duplicate: false,
            code: "EVENT_ID_PAYLOAD_CONFLICT".to_string(),
            server_received_at: format_utc(OffsetDateTime::now_utc()),
            change_seq: None,
            resource_version: None,
        });
    }

    tx.commit().await?;
    Ok(EventReceiptDto {
        event_id: input.body.event_id,
        body_sha256_hex: hex_encode(&prev.canonical_hash),
        result: prev.result,
        applied: prev.applied,
        duplicate: true,
        code: prev.code,
        server_received_at: format_utc(prev.server_received_at),
        change_seq: prev.change_seq,
        resource_version: prev.resource_version,
    })
}

async fn process_single_event(
    state: &AppState,
    member: &ActiveMember,
    input: &ValidatedEventInput,
    prior_items_committed: bool,
) -> Result<EventReceiptDto, AppError> {
    let body = &input.body;
    let body_hash_hex = hex_encode(&input.canonical_hash);
    let mut tx = state.db.begin().await?;

    // Lock hierarchy aligned across sync, device revoke, and account lifecycle:
    // memberships -> devices -> leases -> domain rows -> community_seq.
    let mem_row: Option<(bool, i64)> = sqlx::query_as(
        "SELECT active, scope_epoch FROM memberships WHERE id = $1 AND community_id = $2 FOR SHARE",
    )
    .bind(member.membership_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let scope_valid = mem_row.is_some_and(|(active, epoch)| active && epoch == member.scope_epoch);
    if !scope_valid {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "SCOPE_REVOKED",
                "Keanggotaan atau scope_epoch berubah saat pemrosesan.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            body.event_id,
            body_hash_hex,
            "SCOPE_REVOKED",
        ));
    }

    let is_relay = body.actor_id != member.account_id;
    let effective_actor: ActiveMember = if is_relay {
        let orig_row = sqlx::query_as::<_, MembershipActorRow>(
            r#"
            SELECT id, role, area_id, household_id, scope_epoch
            FROM memberships
            WHERE community_id = $1 AND account_id = $2 AND active = TRUE
            FOR SHARE
            "#,
        )
        .bind(member.community_id)
        .bind(body.actor_id)
        .fetch_optional(&mut *tx)
        .await?;

        let Some(orig) = orig_row else {
            if !prior_items_committed {
                return Err(AppError::Forbidden(
                    "SCOPE_REVOKED",
                    "Keanggotaan aktor asal event relay tidak aktif.".to_string(),
                ));
            }
            return Ok(retryable_receipt(
                body.event_id,
                body_hash_hex,
                "SCOPE_REVOKED",
            ));
        };
        orig.into_active_member(member, body.actor_id)
    } else {
        member.clone()
    };

    // Lock device FOR UPDATE from outset to avoid FOR SHARE -> UPDATE last_seen_at deadlock
    // under concurrent ingest or device revocation on the same device.
    let device_row = sqlx::query_as::<_, DeviceAuthRow>(
        r#"
        SELECT public_key, status, revoked_at
        FROM devices
        WHERE id = $1
          AND community_id = $2
          AND membership_id = $3
          AND account_id = $4
          AND key_id = $5
        FOR UPDATE
        "#,
    )
    .bind(body.device_id)
    .bind(effective_actor.community_id)
    .bind(effective_actor.membership_id)
    .bind(effective_actor.account_id)
    .bind(body.key_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(device) = device_row else {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "DEVICE_REVOKED_OR_INVALID",
                "Perangkat atau key_id tidak aktif.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            body.event_id,
            body_hash_hex,
            "DEVICE_REVOKED_OR_INVALID",
        ));
    };

    if device.status != "active" || device.revoked_at.is_some() {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "DEVICE_REVOKED_OR_INVALID",
                "Perangkat atau key_id telah dicabut.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            body.event_id,
            body_hash_hex,
            "DEVICE_REVOKED_OR_INVALID",
        ));
    }

    let pub_key: [u8; 32] = device
        .public_key
        .try_into()
        .map_err(|_| AppError::InternalMsg("invalid stored device public key length".into()))?;
    verify_jaga2_signature(&pub_key, &input.body_bytes, &input.sig_bytes).map_err(|_| {
        AppError::Unauthorized(
            "INVALID_SIGNATURE",
            "Tanda tangan JAGA2 tidak valid.".to_string(),
        )
    })?;

    // Check existing persisted event/receipt BEFORE current lease expiry gate so authenticated
    // replay after lease expiry still returns the original persisted receipt without applying new effects.
    if let Some(prev) = load_existing_receipt_tx(&mut tx, body.event_id).await? {
        return resolve_existing_receipt_tx(
            tx,
            member,
            input,
            body_hash_hex,
            prev,
            prior_items_committed,
        )
        .await;
    }

    let lease_row = sqlx::query_as::<_, LeaseAuthRow>(
        r#"
        SELECT scope_epoch, issued_at, expires_at, revoked_at
        FROM leases
        WHERE id = $1
          AND community_id = $2
          AND device_id = $3
          AND membership_id = $4
        FOR SHARE
        "#,
    )
    .bind(body.lease_id)
    .bind(effective_actor.community_id)
    .bind(body.device_id)
    .bind(effective_actor.membership_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(lease) = lease_row else {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "LEASE_INVALID_OR_EXPIRED",
                "Lease perangkat tidak ditemukan.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            body.event_id,
            body_hash_hex,
            "LEASE_INVALID_OR_EXPIRED",
        ));
    };

    let now_utc = OffsetDateTime::now_utc();
    if lease.revoked_at.is_some()
        || lease.expires_at <= now_utc
        || lease.scope_epoch != effective_actor.scope_epoch
    {
        if !prior_items_committed {
            return Err(AppError::Forbidden(
                "LEASE_INVALID_OR_EXPIRED",
                "Lease perangkat tidak valid, kadaluarsa, atau scope_epoch usang.".to_string(),
            ));
        }
        return Ok(retryable_receipt(
            body.event_id,
            body_hash_hex,
            "LEASE_INVALID_OR_EXPIRED",
        ));
    }

    let relay_actor_id = is_relay.then_some(member.account_id);
    let inserted = sqlx::query(
        r#"
        INSERT INTO events (
            event_id, community_id, mode, type, schema_version, actor_id,
            relay_actor_id, device_id, key_id, lease_id, subject_kind, subject_id,
            canonical_hash, signed_body, signature, occurred_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(body.event_id)
    .bind(body.community_id)
    .bind(&body.mode)
    .bind(&body.event_type)
    .bind(body.schema_version)
    .bind(body.actor_id)
    .bind(relay_actor_id)
    .bind(body.device_id)
    .bind(body.key_id)
    .bind(body.lease_id)
    .bind(&body.subject_kind)
    .bind(body.subject_id)
    .bind(input.canonical_hash.as_slice())
    .bind(&input.body_bytes)
    .bind(&input.sig_bytes)
    .bind(input.occurred_at)
    .execute(&mut *tx)
    .await?;

    if inserted.rows_affected() == 0 {
        let Some(prev) = load_existing_receipt_tx(&mut tx, body.event_id).await? else {
            return Err(AppError::InternalMsg(
                "missing persisted receipt for existing event_id".to_string(),
            ));
        };
        return resolve_existing_receipt_tx(
            tx,
            member,
            input,
            body_hash_hex,
            prev,
            prior_items_committed,
        )
        .await;
    }

    sqlx::query("UPDATE devices SET last_seen_at = NOW() WHERE id = $1")
        .bind(body.device_id)
        .execute(&mut *tx)
        .await?;

    // Check occurred_at within lease capture window [issued_at_sec, expires_at_sec] and not >5m in future.
    let issued_sec = lease
        .issued_at
        .replace_nanosecond(0)
        .unwrap_or(lease.issued_at);
    let expires_sec = lease
        .expires_at
        .replace_nanosecond(0)
        .unwrap_or(lease.expires_at);
    let clock_anomaly_code: Option<&'static str> = if input.occurred_at < issued_sec {
        Some("CLOCK_BEFORE_LEASE_ISSUE")
    } else if input.occurred_at > expires_sec {
        Some("LEASE_EXPIRED_AT_CAPTURE")
    } else if input.occurred_at > now_utc + Duration::minutes(5) {
        Some("CLOCK_IN_FUTURE")
    } else {
        None
    };

    let outcome = if let Some(review_code) = clock_anomaly_code {
        sqlx::query(
            r#"
            INSERT INTO review_cases (
                id, community_id, mode, kind, subject_kind, subject_id,
                expected_version, status
            )
            VALUES ($1, $2, $3, 'expired_lease', $4, $5, $6, 'OPEN')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(&body.subject_kind)
        .bind(body.subject_id)
        .bind(body.expected_version)
        .execute(&mut *tx)
        .await?;

        EventOutcome::review_required(review_code)
    } else {
        match body.event_type.as_str() {
            "ACK_RECEIVED" => {
                handle_ack_received(&mut tx, &effective_actor, body, input.occurred_at).await?
            }
            "DISTRIBUTION_RECORDED" => {
                handle_distribution_recorded(&mut tx, &effective_actor, body).await?
            }
            "HELP_REQUESTED" => handle_help_requested(&mut tx, &effective_actor, body).await?,
            "TASK_STARTED" => handle_task_started(&mut tx, &effective_actor, body).await?,
            "TASK_OUTCOME" => handle_task_outcome(&mut tx, &effective_actor, body).await?,
            "WHEREABOUTS_REPORTED" => {
                handle_whereabouts_reported(&mut tx, &effective_actor, body, input.occurred_at)
                    .await?
            }
            "WHEREABOUTS_VERIFIED" => {
                handle_whereabouts_verified(&mut tx, &effective_actor, body, input.occurred_at)
                    .await?
            }
            "STAY_CHECKED_OUT" => {
                handle_stay_checked_out(&mut tx, &effective_actor, body, input.occurred_at).await?
            }
            "VISITOR_OBSERVED" => {
                handle_visitor_observed(&mut tx, &effective_actor, body, input.occurred_at).await?
            }
            "NEED_OBSERVED" => {
                handle_need_observed(&mut tx, &effective_actor, body, input.occurred_at).await?
            }
            "CONTINGENCY_OBSERVED" => {
                handle_contingency_observed(&mut tx, &effective_actor, body, input.occurred_at)
                    .await?
            }
            "HANDOVER_OBSERVED" => {
                handle_handover_observed(&mut tx, &effective_actor, body, input.occurred_at).await?
            }
            _ => EventOutcome::rejected("UNSUPPORTED_EVENT_TYPE"),
        }
    };

    let server_received_at: OffsetDateTime = sqlx::query_scalar(
        r#"
        INSERT INTO receipts (
            event_id, canonical_hash, result, applied, code, change_seq, resource_version
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        RETURNING server_received_at
        "#,
    )
    .bind(body.event_id)
    .bind(input.canonical_hash.as_slice())
    .bind(outcome.result)
    .bind(outcome.applied)
    .bind(outcome.code)
    .bind(outcome.change_seq)
    .bind(outcome.resource_version)
    .fetch_one(&mut *tx)
    .await?;

    tx.commit().await?;

    if let Some(seq) = outcome.change_seq {
        state.notify_invalidate(member.community_id, &body.mode, seq, &body.event_type, None);
    }

    Ok(EventReceiptDto {
        event_id: body.event_id,
        body_sha256_hex: body_hash_hex,
        result: outcome.result.to_string(),
        applied: outcome.applied,
        duplicate: false,
        code: outcome.code.to_string(),
        server_received_at: format_utc(server_received_at),
        change_seq: outcome.change_seq,
        resource_version: outcome.resource_version,
    })
}

async fn has_household_subject_access(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    household_id: Uuid,
) -> Result<bool, AppError> {
    if member.household_id == Some(household_id) {
        return Ok(true);
    }
    let has_grant: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS(
            SELECT 1
            FROM account_subjects
            WHERE community_id = $1
              AND membership_id = $2
              AND household_id = $3
              AND revoked_at IS NULL
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(household_id)
    .fetch_one(&mut **tx)
    .await?;
    Ok(has_grant)
}

async fn has_staff_outreach_grant_tx(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    mode: &str,
    area_id: Option<Uuid>,
    operation_id: Option<Uuid>,
    capabilities: &[&str],
) -> Result<bool, AppError> {
    if member.can_manage_area(area_id) {
        return Ok(true);
    }
    if member.role != "volunteer" {
        return Ok(false);
    }
    for cap in capabilities {
        if member
            .has_scoped_capability_exec(&mut **tx, cap, Some(mode), area_id, None, operation_id)
            .await?
        {
            return Ok(true);
        }
    }
    Ok(false)
}

async fn handle_ack_received(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<AckPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if !matches!(
        payload.channel.as_str(),
        "app" | "wa_reply" | "phone" | "radio_reply" | "visit"
    ) {
        return Ok(EventOutcome::rejected("INVALID_CHANNEL"));
    }
    if !matches!(payload.confirmation_method.as_str(), "self" | "assisted") {
        return Ok(EventOutcome::rejected("INVALID_METHOD"));
    }
    if body.subject_kind != "household" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    let (Some(cycle_id), Some(report_version_id)) = (body.cycle_id, body.report_version_id) else {
        return Ok(EventOutcome::rejected("MISSING_CYCLE_OR_REPORT"));
    };

    let cycle_row: Option<(String, Uuid)> = sqlx::query_as(
        r#"
        SELECT status, report_version_id
        FROM info_cycles
        WHERE id = $1 AND community_id = $2 AND mode = $3
        FOR SHARE
        "#,
    )
    .bind(cycle_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .fetch_optional(&mut **tx)
    .await?;

    let Some((cycle_status, cycle_report_id)) = cycle_row else {
        return Ok(EventOutcome::rejected("CYCLE_NOT_FOUND"));
    };
    if cycle_status != "OPEN" {
        return Ok(EventOutcome::rejected("CYCLE_CLOSED"));
    }
    if cycle_report_id != report_version_id {
        return Ok(EventOutcome::rejected("REPORT_VERSION_MISMATCH"));
    }

    let area_id_opt: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT area_id_snapshot
        FROM cycle_households
        WHERE community_id = $1 AND cycle_id = $2 AND household_id = $3
        "#,
    )
    .bind(member.community_id)
    .bind(cycle_id)
    .bind(body.subject_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some(area_id_snapshot) = area_id_opt else {
        return Ok(EventOutcome::rejected("HOUSEHOLD_NOT_IN_CYCLE"));
    };

    #[derive(sqlx::FromRow)]
    struct AckTaskTargetRow {
        assignee_membership_id: Uuid,
        household_id: Option<Uuid>,
        resident_id: Option<Uuid>,
        cycle_id: Option<Uuid>,
        status: String,
    }

    let task_row: Option<AckTaskTargetRow> = if let Some(task_id) = payload.task_id {
        let row = sqlx::query_as::<_, AckTaskTargetRow>(
            r#"
            SELECT t.assignee_membership_id, t.household_id, t.resident_id, t.cycle_id, t.status
            FROM tasks t
            WHERE t.id = $1
              AND t.community_id = $2
              AND t.mode = $3
            FOR SHARE
            "#,
        )
        .bind(task_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .fetch_optional(&mut **tx)
        .await?;
        let Some(task) = row else {
            return Ok(EventOutcome::rejected("TASK_NOT_FOUND"));
        };
        if task.cycle_id.is_some() && task.cycle_id != Some(cycle_id) {
            return Ok(EventOutcome::rejected("TASK_NOT_FOUND"));
        }
        let household_matches = if task.household_id == Some(body.subject_id) {
            true
        } else if task.household_id.is_none() {
            if let Some(rid) = task.resident_id {
                sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM residents WHERE id = $1 AND community_id = $2 AND household_id = $3)",
                )
                .bind(rid)
                .bind(member.community_id)
                .bind(body.subject_id)
                .fetch_one(&mut **tx)
                .await?
            } else {
                false
            }
        } else {
            false
        };
        if !household_matches {
            return Ok(EventOutcome::rejected("TASK_NOT_FOUND"));
        }
        Some(task)
    } else {
        None
    };

    let authorized = if payload.confirmation_method == "self" {
        payload.task_id.is_none()
            && has_household_subject_access(tx, member, body.subject_id).await?
    } else if member.can_manage_area(Some(area_id_snapshot)) {
        true
    } else if member.role == "volunteer" {
        let has_grant = has_staff_outreach_grant_tx(
            tx,
            member,
            &body.mode,
            Some(area_id_snapshot),
            None,
            &["verify_whereabouts"],
        )
        .await?;
        if let Some(task) = task_row {
            (task.assignee_membership_id == member.membership_id
                && !matches!(task.status.as_str(), "CANCELLED" | "REVIEWED"))
                || has_grant
        } else if has_grant {
            true
        } else {
            sqlx::query_scalar(
                r#"
                SELECT EXISTS(
                    SELECT 1 FROM tasks t
                    LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                    WHERE t.community_id = $1
                      AND t.mode = $2
                      AND t.assignee_membership_id = $3
                      AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                      AND (t.cycle_id IS NULL OR t.cycle_id = $4)
                      AND COALESCE(t.household_id, r.household_id) = $5
                )
                "#,
            )
            .bind(member.community_id)
            .bind(&body.mode)
            .bind(member.membership_id)
            .bind(cycle_id)
            .bind(body.subject_id)
            .fetch_one(&mut **tx)
            .await?
        }
    } else {
        false
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    let ack_id = Uuid::new_v4();
    let res = sqlx::query(
        r#"
        INSERT INTO acknowledgements (
            id, community_id, cycle_id, household_id, report_version_id,
            event_id, channel, confirmation_method, actor_id, task_id, client_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        ON CONFLICT (cycle_id, household_id) DO NOTHING
        "#,
    )
    .bind(ack_id)
    .bind(member.community_id)
    .bind(cycle_id)
    .bind(body.subject_id)
    .bind(report_version_id)
    .bind(body.event_id)
    .bind(&payload.channel)
    .bind(&payload.confirmation_method)
    .bind(member.account_id)
    .bind(payload.task_id)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    if res.rows_affected() == 0 {
        return Ok(EventOutcome::accepted_noop("ACK_ALREADY_RECORDED", None));
    }

    let seq = append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "acknowledgement",
            entity_id: ack_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(area_id_snapshot),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, outcome)
        VALUES ($1, $2, $3, 'ack.record', 'acknowledgement', $4, $5)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(ack_id)
    .bind(&payload.confirmation_method)
    .execute(&mut **tx)
    .await?;

    Ok(EventOutcome::accepted("ACK_APPLIED", Some(seq), Some(1)))
}

async fn handle_distribution_recorded(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
) -> Result<EventOutcome, AppError> {
    if member.role != "volunteer" && member.role != "coordinator" {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }
    let Ok(payload) = serde_json::from_value::<DistributionPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if !matches!(
        payload.channel.as_str(),
        "app" | "wa_broadcast" | "phone" | "radio" | "visit" | "poster" | "other"
    ) {
        return Ok(EventOutcome::rejected("INVALID_CHANNEL"));
    }
    if payload
        .distribution_ref
        .as_deref()
        .is_some_and(|r| r.chars().count() > 64)
    {
        return Ok(EventOutcome::rejected("INVALID_DISTRIBUTION_REF"));
    }
    let Some(cycle_id) = body.cycle_id else {
        return Ok(EventOutcome::rejected("MISSING_CYCLE_ID"));
    };

    let cycle_exists: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM info_cycles WHERE id = $1 AND community_id = $2 AND mode = $3 FOR SHARE)",
    )
    .bind(cycle_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .fetch_one(&mut **tx)
    .await?;
    if !cycle_exists {
        return Ok(EventOutcome::rejected("CYCLE_NOT_FOUND"));
    }

    let authorized = if member.role == "coordinator" {
        true
    } else if member.role == "volunteer" {
        let has_grant = has_staff_outreach_grant_tx(
            tx,
            member,
            &body.mode,
            member.area_id,
            body.operation_id,
            &[
                "verify_whereabouts",
                "transcribe_paper",
                "contingency_record",
            ],
        )
        .await?;
        let has_cycle_task: bool = sqlx::query_scalar(
            r#"
            SELECT EXISTS(
                SELECT 1 FROM tasks
                WHERE community_id = $1
                  AND mode = $2
                  AND assignee_membership_id = $3
                  AND cycle_id = $4
                  AND status NOT IN ('CANCELLED', 'REVIEWED')
            )
            "#,
        )
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(member.membership_id)
        .bind(cycle_id)
        .fetch_one(&mut **tx)
        .await?;
        has_grant || has_cycle_task
    } else {
        false
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    let dist_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO distribution_logs (
            id, community_id, cycle_id, channel, distribution_ref, actor_id, event_id
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(dist_id)
    .bind(member.community_id)
    .bind(cycle_id)
    .bind(&payload.channel)
    .bind(payload.distribution_ref.as_deref())
    .bind(member.account_id)
    .bind(body.event_id)
    .execute(&mut **tx)
    .await?;

    let seq = append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "distribution_log",
            entity_id: dist_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: member.area_id,
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "DISTRIBUTION_RECORDED",
        Some(seq),
        Some(1),
    ))
}

async fn resolve_subject_area_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    subject_kind: &str,
    subject_id: Uuid,
) -> Result<Option<(Option<Uuid>, Option<Uuid>, Uuid)>, AppError> {
    match subject_kind {
        "household" => {
            let area: Option<Uuid> = sqlx::query_scalar(
                "SELECT area_id FROM households WHERE id = $1 AND community_id = $2",
            )
            .bind(subject_id)
            .bind(community_id)
            .fetch_optional(&mut **tx)
            .await?;
            Ok(area.map(|a| (Some(subject_id), None, a)))
        }
        "resident" => {
            let row: Option<(Uuid, Uuid)> = sqlx::query_as(
                r#"
                SELECT r.household_id, h.area_id
                FROM residents r
                JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
                WHERE r.id = $1 AND r.community_id = $2
                "#,
            )
            .bind(subject_id)
            .bind(community_id)
            .fetch_optional(&mut **tx)
            .await?;
            Ok(row.map(|(hh, area)| (Some(hh), Some(subject_id), area)))
        }
        _ => Ok(None),
    }
}

async fn handle_help_requested(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<HelpRequestedPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if !matches!(
        payload.category.as_str(),
        "mobility" | "information_access" | "transport" | "escort" | "other"
    ) {
        return Ok(EventOutcome::rejected("INVALID_CATEGORY"));
    }
    if body.cycle_id.is_none() && body.operation_id.is_none() {
        return Ok(EventOutcome::rejected("MISSING_CONTEXT"));
    }

    let Some((hh_opt, res_opt, area_id)) =
        resolve_subject_area_tx(tx, member.community_id, &body.subject_kind, body.subject_id)
            .await?
    else {
        return Ok(EventOutcome::rejected("SUBJECT_NOT_FOUND"));
    };

    if let Some(cycle_id) = body.cycle_id {
        let cycle_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM info_cycles WHERE id = $1 AND community_id = $2 AND mode = $3 FOR SHARE)",
        )
        .bind(cycle_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .fetch_one(&mut **tx)
        .await?;
        if !cycle_ok {
            return Ok(EventOutcome::rejected("CYCLE_NOT_FOUND"));
        }
    }
    if let Some(operation_id) = body.operation_id {
        let op_ok: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3 FOR SHARE)",
        )
        .bind(operation_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .fetch_one(&mut **tx)
        .await?;
        if !op_ok {
            return Ok(EventOutcome::rejected("OPERATION_NOT_FOUND"));
        }
    }

    let _ref_id = payload.subject_ref_id;
    let authorized = if member.role == "resident" {
        let hh_ok = match hh_opt {
            Some(hh_id) => has_household_subject_access(tx, member, hh_id).await?,
            None => false,
        };
        if hh_ok {
            true
        } else if let Some(res_id) = res_opt {
            sqlx::query_scalar(
                r#"
                SELECT EXISTS(
                    SELECT 1 FROM account_subjects
                    WHERE community_id = $1
                      AND membership_id = $2
                      AND resident_id = $3
                      AND revoked_at IS NULL
                )
                "#,
            )
            .bind(member.community_id)
            .bind(member.membership_id)
            .bind(res_id)
            .fetch_one(&mut **tx)
            .await?
        } else {
            false
        }
    } else if member.can_manage_area(Some(area_id)) {
        true
    } else if member.role == "volunteer" {
        let has_grant = has_staff_outreach_grant_tx(
            tx,
            member,
            &body.mode,
            Some(area_id),
            body.operation_id,
            &[
                "verify_whereabouts",
                "transcribe_paper",
                "contingency_record",
            ],
        )
        .await?;
        let has_subject_task: bool = sqlx::query_scalar(
            r#"
            SELECT EXISTS(
                SELECT 1 FROM tasks t
                LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
                WHERE t.community_id = $1
                  AND t.mode = $2
                  AND t.assignee_membership_id = $3
                  AND t.status IN ('ASSIGNED', 'IN_PROGRESS')
                  AND ($4::UUID IS NULL OR t.cycle_id IS NULL OR t.cycle_id = $4)
                  AND ($5::UUID IS NULL OR t.operation_id IS NULL OR t.operation_id = $5)
                  AND (
                      ($6::UUID IS NOT NULL AND COALESCE(t.household_id, r.household_id) = $6)
                      OR ($7::UUID IS NOT NULL AND t.resident_id = $7)
                  )
            )
            "#,
        )
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(member.membership_id)
        .bind(body.cycle_id)
        .bind(body.operation_id)
        .bind(hh_opt)
        .bind(res_opt)
        .fetch_one(&mut **tx)
        .await?;
        has_grant || has_subject_task
    } else {
        false
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    let help_hh_id = if body.subject_kind == "household" {
        hh_opt
    } else {
        None
    };

    let req_id = Uuid::new_v4();
    let inserted = sqlx::query(
        r#"
        INSERT INTO help_requests (
            id, community_id, mode, subject_kind, household_id, resident_id,
            cycle_id, operation_id, category, status, version, created_by, created_event_id
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 'OPEN', 1, $10, $11)
        ON CONFLICT (created_event_id) DO NOTHING
        "#,
    )
    .bind(req_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .bind(&body.subject_kind)
    .bind(help_hh_id)
    .bind(res_opt)
    .bind(body.cycle_id)
    .bind(body.operation_id)
    .bind(&payload.category)
    .bind(member.account_id)
    .bind(body.event_id)
    .execute(&mut **tx)
    .await?;

    if inserted.rows_affected() == 0 {
        return Ok(EventOutcome::accepted_noop(
            "HELP_REQUEST_DUPLICATE",
            Some(1),
        ));
    }

    let seq = append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "help_request",
            entity_id: req_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: Some(area_id),
        },
    )
    .await?;

    append_inbox_item_tx(
        tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &body.mode,
            kind: "assignment",
            audience_role: Some("coordinator"),
            audience_membership_id: None,
            audience_area_id: Some(area_id),
            ref_entity_kind: "help_request",
            ref_entity_id: req_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "HELP_REQUEST_CREATED",
        Some(seq),
        Some(1),
    ))
}

async fn resolve_task_area_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    task: &TaskRow,
) -> Result<Option<Uuid>, AppError> {
    if let Some(hh_id) = task.household_id {
        let area: Option<Uuid> = sqlx::query_scalar(
            "SELECT area_id FROM households WHERE id = $1 AND community_id = $2",
        )
        .bind(hh_id)
        .bind(community_id)
        .fetch_optional(&mut **tx)
        .await?;
        return Ok(area);
    }
    if let Some(res_id) = task.resident_id {
        let area: Option<Uuid> = sqlx::query_scalar(
            r#"
            SELECT h.area_id
            FROM residents r
            JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
            WHERE r.id = $1 AND r.community_id = $2
            "#,
        )
        .bind(res_id)
        .bind(community_id)
        .fetch_optional(&mut **tx)
        .await?;
        return Ok(area);
    }
    Ok(None)
}

async fn load_task_for_event(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
) -> Result<Result<(TaskRow, Option<Uuid>), EventOutcome>, AppError> {
    if body.subject_kind != "task" {
        return Ok(Err(EventOutcome::rejected("INVALID_SUBJECT_KIND")));
    }

    let row = sqlx::query_as::<_, TaskRow>(
        r#"
        SELECT id, status, version, assignee_membership_id, household_id, resident_id, cycle_id, operation_id
        FROM tasks
        WHERE id = $1 AND community_id = $2 AND mode = $3
        FOR UPDATE
        "#,
    )
    .bind(body.subject_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .fetch_optional(&mut **tx)
    .await?;

    let Some(task) = row else {
        return Ok(Err(EventOutcome::rejected("TASK_NOT_FOUND")));
    };

    let area_opt = resolve_task_area_tx(tx, member.community_id, &task).await?;
    let authorized = task.assignee_membership_id == member.membership_id
        || (member.role == "coordinator" && member.can_manage_area(area_opt));
    if !authorized {
        return Ok(Err(EventOutcome::rejected("FORBIDDEN")));
    }

    if body.expected_version != Some(task.version) {
        return Ok(Err(EventOutcome::rejected("VERSION_CONFLICT")));
    }

    Ok(Ok((task, area_opt)))
}

async fn handle_task_started(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
) -> Result<EventOutcome, AppError> {
    let Ok(_payload) = serde_json::from_value::<EmptyPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };

    let (task, area_opt) = match load_task_for_event(tx, member, body).await? {
        Ok(pair) => pair,
        Err(rej) => return Ok(rej),
    };

    if task.status != "ASSIGNED" {
        return Ok(EventOutcome::rejected("INVALID_TASK_STATUS"));
    }

    let new_ver: i64 = sqlx::query_scalar(
        r#"
        UPDATE tasks
        SET status = 'IN_PROGRESS', version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING version
        "#,
    )
    .bind(task.id)
    .fetch_one(&mut **tx)
    .await?;

    let seq = append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "task",
            entity_id: task.id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: area_opt,
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "TASK_STARTED",
        Some(seq),
        Some(new_ver),
    ))
}

async fn handle_task_outcome(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<TaskOutcomePayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if !matches!(
        payload.outcome.as_str(),
        "DELIVERED" | "ASSISTED" | "UNREACHABLE" | "FOLLOW_UP_REQUIRED"
    ) {
        return Ok(EventOutcome::rejected("INVALID_OUTCOME"));
    }

    let (task, area_opt) = match load_task_for_event(tx, member, body).await? {
        Ok(pair) => pair,
        Err(rej) => return Ok(rej),
    };

    if task.status != "ASSIGNED" && task.status != "IN_PROGRESS" {
        return Ok(EventOutcome::rejected("INVALID_TASK_STATUS"));
    }

    // Recording a task outcome NEVER creates an acknowledgement and NEVER auto-resolves a help_request.
    let new_ver: i64 = sqlx::query_scalar(
        r#"
        UPDATE tasks
        SET status = 'OUTCOME_RECORDED', outcome = $2, version = version + 1, updated_at = NOW()
        WHERE id = $1
        RETURNING version
        "#,
    )
    .bind(task.id)
    .bind(&payload.outcome)
    .fetch_one(&mut **tx)
    .await?;

    if matches!(
        payload.outcome.as_str(),
        "UNREACHABLE" | "FOLLOW_UP_REQUIRED"
    ) {
        if let Some(context_id) = task.cycle_id.or(task.operation_id) {
            let (subject_kind, subject_id) = if let Some(res_id) = task.resident_id {
                ("resident", Some(res_id))
            } else {
                ("household", task.household_id)
            };
            if let Some(sid) = subject_id {
                sqlx::query(
                    r#"
                    INSERT INTO followup_cases (
                        id, community_id, mode, context_id, subject_kind, subject_id,
                        reason_kind, status, task_id
                    )
                    VALUES ($1, $2, $3, $4, $5, $6, 'info_gap', 'OPEN', $7)
                    ON CONFLICT DO NOTHING
                    "#,
                )
                .bind(Uuid::new_v4())
                .bind(member.community_id)
                .bind(&body.mode)
                .bind(context_id)
                .bind(subject_kind)
                .bind(sid)
                .bind(task.id)
                .execute(&mut **tx)
                .await?;
            }
        }
    }

    let seq = append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "task",
            entity_id: task.id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: area_opt,
        },
    )
    .await?;

    append_inbox_item_tx(
        tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &body.mode,
            kind: "review",
            audience_role: Some("coordinator"),
            audience_membership_id: None,
            audience_area_id: area_opt,
            ref_entity_kind: "task",
            ref_entity_id: task.id,
            change_seq: Some(seq),
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "TASK_OUTCOME_RECORDED",
        Some(seq),
        Some(new_ver),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct OpTargetStateRow {
    household_id_snapshot: Uuid,
    area_id_snapshot: Uuid,
    excluded_at: Option<OffsetDateTime>,
    status: String,
    version: i64,
    last_verified_observation_id: Option<Uuid>,
    conflict: bool,
}

async fn load_open_op_target_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    mode: &str,
    operation_id: Uuid,
    resident_id: Uuid,
) -> Result<Result<OpTargetStateRow, EventOutcome>, AppError> {
    let op_status: Option<String> = sqlx::query_scalar(
        "SELECT status FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3 FOR SHARE",
    )
    .bind(operation_id)
    .bind(community_id)
    .bind(mode)
    .fetch_optional(&mut **tx)
    .await?;

    match op_status.as_deref() {
        None => return Ok(Err(EventOutcome::rejected("OPERATION_NOT_FOUND"))),
        Some(st) if st != "OPEN" => return Ok(Err(EventOutcome::rejected("OPERATION_NOT_OPEN"))),
        Some(_) => {}
    }

    let row = sqlx::query_as::<_, OpTargetStateRow>(
        r#"
        SELECT ot.household_id_snapshot, ot.area_id_snapshot, ot.excluded_at,
               pos.status, pos.version, pos.last_verified_observation_id, pos.conflict
        FROM operation_targets ot
        JOIN person_operation_state pos
          ON pos.operation_id = ot.operation_id AND pos.resident_id = ot.resident_id
        WHERE ot.community_id = $1
          AND ot.operation_id = $2
          AND ot.resident_id = $3
        FOR UPDATE OF pos
        "#,
    )
    .bind(community_id)
    .bind(operation_id)
    .bind(resident_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some(target) = row else {
        return Ok(Err(EventOutcome::rejected("TARGET_NOT_IN_OPERATION")));
    };
    if target.excluded_at.is_some() {
        return Ok(Err(EventOutcome::rejected("TARGET_EXCLUDED")));
    }

    Ok(Ok(target))
}

async fn validate_optional_site_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    site_id: Option<Uuid>,
) -> Result<bool, AppError> {
    let Some(sid) = site_id else {
        return Ok(true);
    };
    let exists: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM sites WHERE community_id = $1 AND id = $2)",
    )
    .bind(community_id)
    .bind(sid)
    .fetch_one(&mut **tx)
    .await?;
    Ok(exists)
}

async fn has_resident_subject_access_tx(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    household_id: Uuid,
    resident_id: Uuid,
) -> Result<bool, AppError> {
    if member.household_id == Some(household_id) {
        return Ok(true);
    }
    let has_grant: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS(
            SELECT 1
            FROM account_subjects
            WHERE community_id = $1
              AND membership_id = $2
              AND revoked_at IS NULL
              AND (household_id = $3 OR resident_id = $4)
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(household_id)
    .bind(resident_id)
    .fetch_one(&mut **tx)
    .await?;
    Ok(has_grant)
}

async fn handle_whereabouts_reported(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<WhereaboutsReportedPayload>(body.payload.clone())
    else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "resident" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    if !matches!(
        payload.status.as_str(),
        "REPORTED_HOME" | "REPORTED_ELSEWHERE" | "REPORTED_IN_TRANSIT"
    ) {
        return Ok(EventOutcome::rejected("INVALID_WHEREABOUTS_STATUS"));
    }
    if !matches!(
        payload.report_method.as_str(),
        "self_report" | "family_report"
    ) {
        return Ok(EventOutcome::rejected("INVALID_REPORT_METHOD"));
    }
    let Some(op_id) = body.operation_id else {
        return Ok(EventOutcome::rejected("MISSING_OPERATION"));
    };
    if !validate_optional_site_tx(tx, member.community_id, payload.site_id).await? {
        return Ok(EventOutcome::rejected("SITE_NOT_FOUND"));
    }

    let target =
        match load_open_op_target_tx(tx, member.community_id, &body.mode, op_id, body.subject_id)
            .await?
        {
            Ok(t) => t,
            Err(rej) => return Ok(rej),
        };

    let authorized = if member.role == "resident" {
        has_resident_subject_access_tx(tx, member, target.household_id_snapshot, body.subject_id)
            .await?
    } else {
        has_staff_outreach_grant_tx(
            tx,
            member,
            &body.mode,
            Some(target.area_id_snapshot),
            Some(op_id),
            &[
                "verify_whereabouts",
                "transcribe_paper",
                "contingency_record",
            ],
        )
        .await?
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    let obs_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO whereabouts_observations (
            id, community_id, operation_id, resident_id, kind, site_id, area_id,
            method, observer_id, event_id, observed_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(obs_id)
    .bind(member.community_id)
    .bind(op_id)
    .bind(body.subject_id)
    .bind(&payload.status)
    .bind(payload.site_id)
    .bind(target.area_id_snapshot)
    .bind(&payload.report_method)
    .bind(body.actor_id)
    .bind(body.event_id)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    // Unverified self/family report NEVER overwrites a VERIFIED_* projection status.
    let next_status = if target.last_verified_observation_id.is_some() {
        target.status.clone()
    } else {
        payload.status.clone()
    };
    let new_ver = target.version + 1;
    sqlx::query(
        r#"
        UPDATE person_operation_state
        SET status = $3,
            latest_report_observation_id = $4,
            version = $5,
            as_of = GREATEST(as_of, $6)
        WHERE operation_id = $1 AND resident_id = $2
        "#,
    )
    .bind(op_id)
    .bind(body.subject_id)
    .bind(&next_status)
    .bind(obs_id)
    .bind(new_ver)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "person_operation_state",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: Some(target.area_id_snapshot),
            scope_operation_id: Some(op_id),
            scope_site_id: payload.site_id,
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "WHEREABOUTS_REPORTED",
        Some(seq),
        Some(new_ver),
    ))
}

/// Validates that `evidence_ref` is strictly a canonical lowercase RFC-4122 UUID v4
/// (system/app-generated opaque identifier carrying zero free-text or PII).
pub fn is_valid_opaque_evidence_ref(raw: &str) -> bool {
    if raw.len() != 36
        || !raw
            .bytes()
            .all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f' | b'-'))
    {
        return false;
    }
    match Uuid::parse_str(raw) {
        Ok(u) => {
            u.get_version_num() == 4
                && u.get_variant() == uuid::Variant::RFC4122
                && u.hyphenated().to_string() == raw
        }
        Err(_) => false,
    }
}

async fn handle_whereabouts_verified(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<WhereaboutsVerifiedPayload>(body.payload.clone())
    else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "resident" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    if !matches!(
        payload.verified_kind.as_str(),
        "VERIFIED_DEPARTED"
            | "VERIFIED_ASSEMBLY"
            | "VERIFIED_SHELTER"
            | "VERIFIED_ELSEWHERE"
            | "VERIFIED_RETURNED"
    ) {
        return Ok(EventOutcome::rejected("INVALID_VERIFIED_KIND"));
    }
    if !matches!(
        payload.method.as_str(),
        "officer_physical" | "trusted_counterpart"
    ) {
        return Ok(EventOutcome::rejected("INVALID_VERIFICATION_METHOD"));
    }
    if payload
        .evidence_ref
        .as_deref()
        .is_some_and(|r| !is_valid_opaque_evidence_ref(r))
    {
        return Ok(EventOutcome::rejected("INVALID_EVIDENCE_REF"));
    }
    if matches!(
        payload.verified_kind.as_str(),
        "VERIFIED_SHELTER" | "VERIFIED_ASSEMBLY"
    ) && payload.site_id.is_none()
    {
        return Ok(EventOutcome::rejected("SITE_REQUIRED"));
    }
    let Some(op_id) = body.operation_id else {
        return Ok(EventOutcome::rejected("MISSING_OPERATION"));
    };
    if !validate_optional_site_tx(tx, member.community_id, payload.site_id).await? {
        return Ok(EventOutcome::rejected("SITE_NOT_FOUND"));
    }

    let target =
        match load_open_op_target_tx(tx, member.community_id, &body.mode, op_id, body.subject_id)
            .await?
        {
            Ok(t) => t,
            Err(rej) => return Ok(rej),
        };

    // Residents can NEVER verify arrivals or departures; require desa coordinator or verify_whereabouts grant.
    let authorized = if member.role == "resident" {
        false
    } else if member.is_desa_coordinator() {
        true
    } else {
        member
            .has_scoped_capability_exec(
                &mut **tx,
                "verify_whereabouts",
                Some(&body.mode),
                Some(target.area_id_snapshot),
                payload.site_id,
                Some(op_id),
            )
            .await?
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    // Preserve immutable observation evidence even if a conflict is detected.
    let obs_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO whereabouts_observations (
            id, community_id, operation_id, resident_id, kind, site_id, area_id,
            method, observer_id, event_id, evidence_ref, observed_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(obs_id)
    .bind(member.community_id)
    .bind(op_id)
    .bind(body.subject_id)
    .bind(&payload.verified_kind)
    .bind(payload.site_id)
    .bind(target.area_id_snapshot)
    .bind(&payload.method)
    .bind(body.actor_id)
    .bind(body.event_id)
    .bind(payload.evidence_ref.as_deref())
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    // Check active stay for VERIFIED_SHELTER one_active_stay invariant
    let active_stay: Option<(Uuid, Uuid)> = sqlx::query_as(
        "SELECT id, site_id FROM shelter_stays WHERE operation_id = $1 AND resident_id = $2 AND checked_out_at IS NULL FOR UPDATE",
    )
    .bind(op_id)
    .bind(body.subject_id)
    .fetch_optional(&mut **tx)
    .await?;

    // Version conflict or incompatible concurrent arrival -> stage review_case without LWW overwrite!
    let version_stale = body.expected_version.is_some_and(|ev| ev != target.version);
    let incompatible_shelter = payload.verified_kind == "VERIFIED_SHELTER"
        && active_stay.is_some_and(|(_, existing_site)| Some(existing_site) != payload.site_id);

    if version_stale || incompatible_shelter {
        sqlx::query(
            "UPDATE person_operation_state SET conflict = TRUE WHERE operation_id = $1 AND resident_id = $2",
        )
        .bind(op_id)
        .bind(body.subject_id)
        .execute(&mut **tx)
        .await?;

        let review_id = Uuid::new_v4();
        sqlx::query(
            r#"
            INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, expected_version, status)
            VALUES ($1, $2, $3, 'whereabouts_conflict', 'resident', $4, $5, 'OPEN')
            "#,
        )
        .bind(review_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(body.subject_id)
        .bind(body.expected_version)
        .execute(&mut **tx)
        .await?;

        if let Some(prev_obs) = target.last_verified_observation_id {
            sqlx::query(
                "INSERT INTO review_evidence (review_id, evidence_kind, evidence_id) VALUES ($1, 'observation', $2) ON CONFLICT DO NOTHING",
            )
            .bind(review_id)
            .bind(prev_obs)
            .execute(&mut **tx)
            .await?;
        }
        sqlx::query(
            "INSERT INTO review_evidence (review_id, evidence_kind, evidence_id) VALUES ($1, 'observation', $2) ON CONFLICT DO NOTHING",
        )
        .bind(review_id)
        .bind(obs_id)
        .execute(&mut **tx)
        .await?;

        let seq = append_scoped_change_tx(
            tx,
            ScopedChangeLogEntry {
                community_id: member.community_id,
                mode: &body.mode,
                entity_kind: "person_operation_state",
                entity_id: body.subject_id,
                op: "upsert",
                entity_version: Some(target.version),
                scope_area_id: Some(target.area_id_snapshot),
                scope_operation_id: Some(op_id),
                scope_site_id: payload.site_id,
            },
        )
        .await?;

        append_inbox_item_tx(
            tx,
            InboxItemInput {
                community_id: member.community_id,
                mode: &body.mode,
                kind: "review",
                audience_role: Some("coordinator"),
                audience_membership_id: None,
                audience_area_id: Some(target.area_id_snapshot),
                ref_entity_kind: "review_case",
                ref_entity_id: review_id,
                change_seq: Some(seq),
            },
        )
        .await?;

        return Ok(EventOutcome::review_required("WHEREABOUTS_CONFLICT"));
    }

    // Same-site repeated shelter verification when no intervening changes -> idempotent no-op
    if !target.conflict
        && target.status == payload.verified_kind
        && payload.verified_kind == "VERIFIED_SHELTER"
        && active_stay.is_some_and(|(_, existing_site)| Some(existing_site) == payload.site_id)
    {
        return Ok(EventOutcome::accepted_noop(
            "WHEREABOUTS_ALREADY_AT_SITE",
            Some(target.version),
        ));
    }

    if payload.verified_kind == "VERIFIED_SHELTER" {
        if let Some(site_id) = payload.site_id {
            if active_stay.is_none() {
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
                .bind(op_id)
                .bind(body.subject_id)
                .bind(site_id)
                .bind(obs_id)
                .bind(occurred_at)
                .execute(&mut **tx)
                .await?;
            }
        }
    }

    let new_ver = target.version + 1;
    sqlx::query(
        r#"
        UPDATE person_operation_state
        SET status = $3,
            last_verified_observation_id = $4,
            version = $5,
            as_of = GREATEST(as_of, $6)
        WHERE operation_id = $1 AND resident_id = $2
        "#,
    )
    .bind(op_id)
    .bind(body.subject_id)
    .bind(&payload.verified_kind)
    .bind(obs_id)
    .bind(new_ver)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "person_operation_state",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: Some(target.area_id_snapshot),
            scope_operation_id: Some(op_id),
            scope_site_id: payload.site_id,
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "WHEREABOUTS_VERIFIED",
        Some(seq),
        Some(new_ver),
    ))
}

async fn handle_stay_checked_out(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<StayCheckedOutPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "resident" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    if payload
        .evidence_ref
        .as_deref()
        .is_some_and(|r| !is_valid_opaque_evidence_ref(r))
    {
        return Ok(EventOutcome::rejected("INVALID_EVIDENCE_REF"));
    }
    let Some(op_id) = body.operation_id else {
        return Ok(EventOutcome::rejected("MISSING_OPERATION"));
    };

    let target =
        match load_open_op_target_tx(tx, member.community_id, &body.mode, op_id, body.subject_id)
            .await?
        {
            Ok(t) => t,
            Err(rej) => return Ok(rej),
        };

    let authorized = if member.role == "resident" {
        false
    } else if member.is_desa_coordinator() {
        true
    } else {
        member
            .has_scoped_capability_exec(
                &mut **tx,
                "verify_whereabouts",
                Some(&body.mode),
                Some(target.area_id_snapshot),
                Some(payload.site_id),
                Some(op_id),
            )
            .await?
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    if body.expected_version.is_some_and(|ev| ev != target.version) {
        return Ok(EventOutcome::review_required("VERSION_CONFLICT"));
    }

    let stay_id: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT id FROM shelter_stays
        WHERE community_id = $1
          AND operation_id = $2
          AND resident_id = $3
          AND site_id = $4
          AND checked_out_at IS NULL
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .bind(body.subject_id)
    .bind(payload.site_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some(stay_id) = stay_id else {
        return Ok(EventOutcome::rejected("ACTIVE_STAY_NOT_FOUND"));
    };

    let obs_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO whereabouts_observations (
            id, community_id, operation_id, resident_id, kind, site_id, area_id,
            method, observer_id, event_id, evidence_ref, observed_at
        )
        VALUES ($1, $2, $3, $4, 'VERIFIED_CHECKED_OUT', $5, $6, 'officer_physical', $7, $8, $9, $10)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(obs_id)
    .bind(member.community_id)
    .bind(op_id)
    .bind(body.subject_id)
    .bind(payload.site_id)
    .bind(target.area_id_snapshot)
    .bind(body.actor_id)
    .bind(body.event_id)
    .bind(payload.evidence_ref.as_deref())
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        "UPDATE shelter_stays SET checked_out_at = $2, checkout_observation_id = $3 WHERE id = $1",
    )
    .bind(stay_id)
    .bind(occurred_at)
    .bind(obs_id)
    .execute(&mut **tx)
    .await?;

    // Check-out updates projection to VERIFIED_CHECKED_OUT ONLY (never VERIFIED_RETURNED).
    let new_ver = target.version + 1;
    sqlx::query(
        r#"
        UPDATE person_operation_state
        SET status = 'VERIFIED_CHECKED_OUT',
            last_verified_observation_id = $3,
            version = $4,
            as_of = GREATEST(as_of, $5)
        WHERE operation_id = $1 AND resident_id = $2
        "#,
    )
    .bind(op_id)
    .bind(body.subject_id)
    .bind(obs_id)
    .bind(new_ver)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "person_operation_state",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: Some(target.area_id_snapshot),
            scope_operation_id: Some(op_id),
            scope_site_id: Some(payload.site_id),
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "STAY_CHECKED_OUT",
        Some(seq),
        Some(new_ver),
    ))
}

async fn handle_visitor_observed(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<VisitorObservedPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "visitor" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    let obs_code = payload.observation_code.trim();
    if obs_code.is_empty() || obs_code.chars().count() > 32 {
        return Ok(EventOutcome::rejected("INVALID_OBSERVATION_CODE"));
    }
    if body.operation_id.is_none() && body.journal_id.is_none() {
        return Ok(EventOutcome::rejected("MISSING_CONTEXT"));
    }
    if !validate_optional_site_tx(tx, member.community_id, Some(payload.site_id)).await? {
        return Ok(EventOutcome::rejected("SITE_NOT_FOUND"));
    }
    if let Some(op_id) = body.operation_id {
        let op_ok: Option<String> = sqlx::query_scalar(
            "SELECT status FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3 FOR SHARE",
        )
        .bind(op_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .fetch_optional(&mut **tx)
        .await?;
        match op_ok.as_deref() {
            None => return Ok(EventOutcome::rejected("OPERATION_NOT_FOUND")),
            Some(st) if st != "OPEN" => return Ok(EventOutcome::rejected("OPERATION_NOT_OPEN")),
            Some(_) => {}
        }
    }

    let authorized = if member.role == "resident" {
        false
    } else if member.is_desa_coordinator() {
        true
    } else {
        member
            .has_scoped_capability_exec(
                &mut **tx,
                "verify_whereabouts",
                Some(&body.mode),
                member.area_id,
                Some(payload.site_id),
                body.operation_id,
            )
            .await?
            || member
                .has_scoped_capability_exec(
                    &mut **tx,
                    "contingency_record",
                    Some(&body.mode),
                    member.area_id,
                    Some(payload.site_id),
                    body.operation_id,
                )
                .await?
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    let minimal_label = format!("Tamu Posko ({obs_code})");
    sqlx::query(
        r#"
        INSERT INTO visitors (
            id, community_id, operation_id, journal_id, site_id, minimal_label,
            observation_code, observer_id, event_id, observed_at, status
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'UNMATCHED')
        ON CONFLICT (id) DO NOTHING
        "#,
    )
    .bind(body.subject_id)
    .bind(member.community_id)
    .bind(body.operation_id)
    .bind(body.journal_id)
    .bind(payload.site_id)
    .bind(&minimal_label)
    .bind(obs_code)
    .bind(body.actor_id)
    .bind(body.event_id)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "visitor",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: None,
            scope_operation_id: body.operation_id,
            scope_site_id: Some(payload.site_id),
        },
    )
    .await?;

    append_inbox_item_tx(
        tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &body.mode,
            kind: "review",
            audience_role: Some("coordinator"),
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "visitor",
            ref_entity_id: body.subject_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "VISITOR_OBSERVED",
        Some(seq),
        Some(1),
    ))
}

async fn handle_need_observed(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<NeedObservedPayload>(body.payload.clone()) else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "resident" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    if !matches!(
        payload.need_code.as_str(),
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
        return Ok(EventOutcome::rejected("INVALID_NEED_CODE"));
    }
    if !matches!(
        payload.observed_state.as_str(),
        "reported" | "verified" | "resolved" | "unknown"
    ) {
        return Ok(EventOutcome::rejected("INVALID_OBSERVED_STATE"));
    }
    if !matches!(
        payload.source_method.as_str(),
        "self_report" | "family_report" | "staff_observed" | "staff_verified" | "paper_transcribed"
    ) {
        return Ok(EventOutcome::rejected("INVALID_SOURCE_METHOD"));
    }

    let is_paper = payload.source_method == "paper_transcribed";
    if is_paper && !matches!(payload.observed_state.as_str(), "reported" | "unknown") {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }
    if let (true, Some(operation_id)) = (is_paper, body.operation_id) {
        let operation_in_scope: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM operations WHERE community_id = $1 AND mode = $2 AND id = $3 FOR SHARE)",
        )
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(operation_id)
        .fetch_one(&mut **tx)
        .await?;
        if !operation_in_scope {
            return Ok(EventOutcome::rejected("OPERATION_NOT_FOUND"));
        }
    }

    let res_row: Option<(Uuid, Uuid)> = sqlx::query_as(
        r#"
        SELECT r.household_id, h.area_id
        FROM residents r
        JOIN households h ON h.id = r.household_id
        WHERE r.community_id = $1 AND r.id = $2
        FOR SHARE
        "#,
    )
    .bind(member.community_id)
    .bind(body.subject_id)
    .fetch_optional(&mut **tx)
    .await?;

    let Some((household_id, area_id)) = res_row else {
        return Ok(EventOutcome::rejected("SUBJECT_NOT_FOUND"));
    };

    // Role & scope enforcement aligned with online roster policy; unverified observations never
    // silently promote official verification or auto-escalate priority bands.
    match member.role.as_str() {
        "resident" => {
            if !has_household_subject_access(tx, member, household_id).await? {
                return Ok(EventOutcome::rejected("FORBIDDEN"));
            }
            if !matches!(
                payload.source_method.as_str(),
                "self_report" | "family_report"
            ) || payload.observed_state != "reported"
            {
                return Ok(EventOutcome::rejected("FORBIDDEN"));
            }
        }
        "coordinator" => {
            if !member.can_manage_area(Some(area_id)) {
                return Ok(EventOutcome::rejected("FORBIDDEN"));
            }
        }
        _ => {
            let allowed_caps: &[&str] = if is_paper {
                &["transcribe_paper"]
            } else {
                &["verify_whereabouts", "assess_needs"]
            };
            let can_observe = has_staff_outreach_grant_tx(
                tx,
                member,
                &body.mode,
                Some(area_id),
                body.operation_id,
                allowed_caps,
            )
            .await?;
            if !can_observe {
                return Ok(EventOutcome::rejected("FORBIDDEN"));
            }
            if matches!(payload.observed_state.as_str(), "verified" | "resolved")
                || payload.source_method == "staff_verified"
            {
                return Ok(EventOutcome::rejected("FORBIDDEN"));
            }
        }
    }

    let reviewed_by = if !is_paper
        && member.role == "coordinator"
        && matches!(payload.observed_state.as_str(), "verified" | "resolved")
    {
        Some(member.account_id)
    } else {
        None
    };
    let reviewed_at = reviewed_by.map(|_| occurred_at);

    if is_paper {
        let transcription_id = Uuid::new_v4();
        let review_id = Uuid::new_v4();

        sqlx::query(
            r#"
            INSERT INTO review_cases (
                id, community_id, mode, kind, subject_kind, subject_id, expected_version, status
            )
            VALUES ($1, $2, $3, 'paper_transcription', 'resident', $4, $5, 'OPEN')
            "#,
        )
        .bind(review_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(body.subject_id)
        .bind(body.expected_version)
        .execute(&mut **tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO paper_transcriptions (
                id, community_id, mode, subject_kind, subject_id, operation_id, area_id,
                need_code, observed_state, source_method, original_observer_label,
                observed_at, transcribed_by, source_event_id, review_case_id
            )
            VALUES ($1, $2, $3, 'resident', $4, $5, $6, $7, $8, 'paper_transcribed', $9, $10, $11, $12, $13)
            "#,
        )
        .bind(transcription_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(body.subject_id)
        .bind(body.operation_id)
        .bind(area_id)
        .bind(&payload.need_code)
        .bind(&payload.observed_state)
        .bind("paper_transcribed")
        .bind(occurred_at)
        .bind(member.account_id)
        .bind(body.event_id)
        .bind(review_id)
        .execute(&mut **tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO review_evidence (review_id, evidence_kind, evidence_id)
            VALUES ($1, 'transcription', $2)
            ON CONFLICT DO NOTHING
            "#,
        )
        .bind(review_id)
        .bind(transcription_id)
        .execute(&mut **tx)
        .await?;
        // Drill evidence is durable, but resident_needs is operational only.
        if body.mode == "drill" {
            let seq = append_scoped_change_tx(
                tx,
                ScopedChangeLogEntry {
                    community_id: member.community_id,
                    mode: &body.mode,
                    entity_kind: "review_case",
                    entity_id: review_id,
                    op: "upsert",
                    entity_version: Some(1),
                    scope_area_id: Some(area_id),
                    scope_operation_id: body.operation_id,
                    scope_site_id: None,
                },
            )
            .await?;
            return Ok(EventOutcome::accepted("NEED_OBSERVED", Some(seq), None));
        }
    }

    let existing: Option<(Uuid, i64, String, OffsetDateTime)> = sqlx::query_as(
        r#"
        SELECT id, version, state, observed_at
        FROM resident_needs
        WHERE community_id = $1
          AND resident_id = $2
          AND need_code = $3
          AND state IN ('reported', 'verified', 'unknown')
        FOR UPDATE
        "#,
    )
    .bind(member.community_id)
    .bind(body.subject_id)
    .bind(&payload.need_code)
    .fetch_optional(&mut **tx)
    .await?;

    let new_ver = if let Some((need_id, cur_ver, cur_state, cur_observed_at)) = existing {
        if is_paper
            && (matches!(cur_state.as_str(), "verified" | "resolved")
                || occurred_at < cur_observed_at)
        {
            // Never overwrite an already-verified projection or newer observation with an
            // unreviewed/older paper transcription; coordinator review resolves via review_cases.
            cur_ver
        } else {
            let next_ver = cur_ver + 1;
            sqlx::query(
                r#"
                UPDATE resident_needs
                SET source_method = $2,
                    state = $3,
                    observed_at = GREATEST(observed_at, $4),
                    reviewed_by = COALESCE($5, reviewed_by),
                    reviewed_at = COALESCE($6, reviewed_at),
                    version = $7
                WHERE id = $1
                "#,
            )
            .bind(need_id)
            .bind(&payload.source_method)
            .bind(&payload.observed_state)
            .bind(occurred_at)
            .bind(reviewed_by)
            .bind(reviewed_at)
            .bind(next_ver)
            .execute(&mut **tx)
            .await?;
            next_ver
        }
    } else {
        sqlx::query(
            r#"
            INSERT INTO resident_needs (
                id, community_id, resident_id, need_code, source_method, state,
                observed_at, reviewed_by, reviewed_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(body.subject_id)
        .bind(&payload.need_code)
        .bind(&payload.source_method)
        .bind(&payload.observed_state)
        .bind(occurred_at)
        .bind(reviewed_by)
        .bind(reviewed_at)
        .execute(&mut **tx)
        .await?;
        1
    };

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "resident",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(new_ver),
            scope_area_id: Some(area_id),
            scope_operation_id: body.operation_id,
            scope_site_id: None,
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "NEED_OBSERVED",
        Some(seq),
        Some(new_ver),
    ))
}

async fn handle_contingency_observed(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<ContingencyObservedPayload>(body.payload.clone())
    else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "journal" {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    let authority_ref = payload.authority_ref.trim();
    let kind = payload.kind.trim();
    if authority_ref.is_empty()
        || authority_ref.chars().count() > 64
        || kind.is_empty()
        || kind.chars().count() > 32
    {
        return Ok(EventOutcome::rejected("INVALID_CONTINGENCY_FIELDS"));
    }
    if !validate_optional_site_tx(tx, member.community_id, payload.site_id).await? {
        return Ok(EventOutcome::rejected("SITE_NOT_FOUND"));
    }

    let authorized = if member.role == "resident" {
        false
    } else if member.is_desa_coordinator() {
        true
    } else {
        member
            .has_scoped_capability_exec(
                &mut **tx,
                "contingency_record",
                Some(&body.mode),
                member.area_id,
                payload.site_id,
                body.operation_id,
            )
            .await?
            || member
                .has_scoped_capability_exec(
                    &mut **tx,
                    "verify_whereabouts",
                    Some(&body.mode),
                    member.area_id,
                    payload.site_id,
                    body.operation_id,
                )
                .await?
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    // Create provisional contingency journal only; official operations/targets stay untouched
    // until coordinator maps it via POST /api/v1/contingency/{id}/map.
    let res = sqlx::query(
        r#"
        INSERT INTO contingency_journals (
            id, community_id, mode, authority_ref, authority_source,
            authority_observed_at, actor_id, status
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, 'PROVISIONAL')
        ON CONFLICT (id) DO NOTHING
        "#,
    )
    .bind(body.subject_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .bind(authority_ref)
    .bind(kind)
    .bind(occurred_at)
    .bind(body.actor_id)
    .execute(&mut **tx)
    .await?;

    if res.rows_affected() == 0 {
        return Ok(EventOutcome::accepted_noop(
            "CONTINGENCY_ALREADY_RECORDED",
            None,
        ));
    }

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "contingency_journal",
            entity_id: body.subject_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: member.area_id,
            scope_operation_id: body.operation_id,
            scope_site_id: payload.site_id,
        },
    )
    .await?;

    append_inbox_item_tx(
        tx,
        InboxItemInput {
            community_id: member.community_id,
            mode: &body.mode,
            kind: "review",
            audience_role: Some("coordinator"),
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "contingency_journal",
            ref_entity_id: body.subject_id,
            change_seq: Some(seq),
        },
    )
    .await?;

    Ok(EventOutcome::accepted(
        "CONTINGENCY_OBSERVED",
        Some(seq),
        Some(1),
    ))
}

async fn handle_handover_observed(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    body: &JagaEventBody,
    occurred_at: OffsetDateTime,
) -> Result<EventOutcome, AppError> {
    let Ok(payload) = serde_json::from_value::<HandoverObservedPayload>(body.payload.clone())
    else {
        return Ok(EventOutcome::rejected("INVALID_PAYLOAD"));
    };
    if body.subject_kind != "handover" || payload.handover_id != body.subject_id {
        return Ok(EventOutcome::rejected("INVALID_SUBJECT_KIND"));
    }
    if !matches!(payload.ack_code.as_str(), "ACKNOWLEDGED" | "REVIEW") {
        return Ok(EventOutcome::rejected("INVALID_ACK_CODE"));
    }

    let Some((row, mode)) =
        super::governance::lock_handover(tx, member, payload.handover_id).await?
    else {
        return Ok(EventOutcome::rejected("HANDOVER_NOT_FOUND"));
    };
    if mode != body.mode || !row.can_ack(tx, member, &mode).await? {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }
    let operation_id = row.operation_id;
    let site_id = row.site_id;
    if row.status == "ACKNOWLEDGED" {
        return Ok(EventOutcome::accepted_noop(
            "HANDOVER_ALREADY_ACKNOWLEDGED",
            None,
        ));
    }

    sqlx::query(
        r#"
        UPDATE handovers
        SET status = $2,
            acknowledged_at = CASE WHEN $2 = 'ACKNOWLEDGED' THEN COALESCE(acknowledged_at, $3) ELSE acknowledged_at END
        WHERE id = $1
        "#,
    )
    .bind(payload.handover_id)
    .bind(&payload.ack_code)
    .bind(occurred_at)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'handover.observed', 'handover', $4, $5, 'applied')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(payload.handover_id)
    .bind(&payload.ack_code)
    .execute(&mut **tx)
    .await?;

    let seq = append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: &body.mode,
            entity_kind: "handover",
            entity_id: payload.handover_id,
            op: "upsert",
            entity_version: None,
            scope_area_id: member.area_id,
            scope_operation_id: operation_id,
            scope_site_id: site_id,
        },
    )
    .await?;

    Ok(EventOutcome::accepted("HANDOVER_OBSERVED", Some(seq), None))
}

pub async fn pull_sync_changes(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ChangesQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<ChangesData>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    let since = query.since.unwrap_or(0).max(0);
    let limit = query.limit.unwrap_or(50).clamp(1, 100);

    let seq_row: Option<(i64,)> =
        sqlx::query_as("SELECT epoch FROM community_seq WHERE community_id = $1 AND mode = $2")
            .bind(member.community_id)
            .bind(mode)
            .fetch_optional(&state.db)
            .await?;

    let current_epoch = seq_row.map(|(e,)| e).unwrap_or(1);
    if let Some(client_epoch) = query.epoch {
        if client_epoch != current_epoch {
            return Err(AppError::Conflict(
                "CURSOR_RESET_REQUIRED",
                format!(
                    "Epoch sinkronisasi berubah menjadi {current_epoch}; lakukan resync penuh."
                ),
            ));
        }
    }
    if let Some(client_scope_epoch) = query.scope_epoch {
        if client_scope_epoch != member.scope_epoch {
            return Err(AppError::Conflict(
                "CURSOR_RESET_REQUIRED",
                format!(
                    "Scope epoch berubah menjadi {}; lakukan resync penuh.",
                    member.scope_epoch
                ),
            ));
        }
    }

    let mut rows = if member.role == "resident" {
        sqlx::query_as::<_, ChangeDbRow>(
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
                          SELECT 1
                          FROM acknowledgements a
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
        .bind(mode)
        .bind(since)
        .bind(member.household_id)
        .bind(member.membership_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else if member.is_desa_coordinator() {
        sqlx::query_as::<_, ChangeDbRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1
              AND entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
              AND mode = $2
              AND seq > $3
            ORDER BY seq ASC
            LIMIT $4
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(since)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else if member.is_rt_coordinator() {
        sqlx::query_as::<_, ChangeDbRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1
              AND entity_kind NOT IN ('operation_target', 'stay', 'inbox_item')
              AND mode = $2
              AND seq > $3
              AND (
                  entity_kind = 'cycle'
                  OR scope_area_id = $4
              )
            ORDER BY seq ASC
            LIMIT $5
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(since)
        .bind(member.area_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    } else {
        sqlx::query_as::<_, ChangeDbRow>(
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
                      c.entity_kind = 'help_request'
                      AND (
                          EXISTS (
                              SELECT 1 FROM tasks t
                              WHERE t.community_id = c.community_id
                                AND t.request_id = c.entity_id
                                AND t.assignee_membership_id = $4
                                AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                          )
                          OR EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = c.community_id
                                AND g.membership_id = $4
                                AND g.mode = c.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record', 'review_priority')
                                AND ($5::UUID IS NULL OR c.scope_area_id = $5)
                                AND (g.area_id IS NULL OR g.area_id = c.scope_area_id)
                                AND (g.site_id IS NULL OR g.site_id = c.scope_site_id)
                                AND (g.operation_id IS NULL OR g.operation_id = c.scope_operation_id)
                          )
                      )
                  )
                  OR (
                      c.entity_kind IN ('acknowledgement', 'distribution_log')
                      AND (
                          (
                              c.entity_kind = 'acknowledgement'
                              AND EXISTS (
                                  SELECT 1
                                  FROM acknowledgements a
                                  JOIN tasks t ON t.community_id = a.community_id AND t.id = a.task_id
                                  WHERE a.community_id = c.community_id
                                    AND a.id = c.entity_id
                                    AND t.assignee_membership_id = $4
                                    AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                              )
                          )
                          OR EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = c.community_id
                                AND g.membership_id = $4
                                AND g.mode = c.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN ('verify_whereabouts', 'transcribe_paper', 'contingency_record')
                                AND ($5::UUID IS NULL OR c.scope_area_id = $5)
                                AND (g.area_id IS NULL OR g.area_id = c.scope_area_id)
                                AND (g.site_id IS NULL OR g.site_id = c.scope_site_id)
                                AND (g.operation_id IS NULL OR g.operation_id = c.scope_operation_id)
                          )
                      )
                  )
              )
            ORDER BY c.seq ASC
            LIMIT $6
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .bind(since)
        .bind(member.membership_id)
        .bind(member.area_id)
        .bind(limit + 1)
        .fetch_all(&state.db)
        .await?
    };

    let has_more = rows.len() > limit as usize;
    if has_more {
        rows.truncate(limit as usize);
    }

    let last_seq = rows.last().map(|r| r.seq).unwrap_or(since);
    let changes = rows
        .into_iter()
        .map(|r| ChangeItemDto {
            seq: r.seq,
            entity_kind: r.entity_kind,
            entity_id: r.entity_id,
            op: r.op,
            entity_version: r.entity_version,
            scope_area_id: r.scope_area_id,
            scope_operation_id: r.scope_operation_id,
            scope_site_id: r.scope_site_id,
            created_at: format_utc(r.created_at),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            ChangesData {
                mode: mode.to_string(),
                epoch: current_epoch,
                last_seq,
                has_more,
                changes,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
