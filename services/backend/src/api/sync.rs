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
            append_community_change_tx, append_inbox_item_tx, format_utc, parse_cycle_mode,
            ChangeLogEntry, InboxItemInput,
        },
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
    sync::{canonical_hash_sha256, verify_jaga2_signature, MAX_CANONICAL_BODY_BYTES},
};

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

#[derive(Debug, Serialize)]
pub struct EventReceiptDto {
    pub event_id: Uuid,
    pub result: String,
    pub applied: bool,
    pub code: String,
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
}

#[derive(Debug, sqlx::FromRow)]
struct ExistingReceiptRow {
    canonical_hash: Vec<u8>,
    result: String,
    code: String,
    change_seq: Option<i64>,
    resource_version: Option<i64>,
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

    let mut receipts = Vec::with_capacity(req.events.len());
    for item in &req.events {
        let receipt = process_single_event(&state, &member, item).await?;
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

async fn process_single_event(
    state: &AppState,
    member: &ActiveMember,
    submission: &SignedEventSubmission,
) -> Result<EventReceiptDto, AppError> {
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

    let body: JagaEventBody = serde_json::from_slice(&body_bytes)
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
    let occurred_at = OffsetDateTime::parse(&body.occurred_at, &Rfc3339)
        .map_err(|_| AppError::InvalidInput("occurred_at harus format RFC3339 UTC.".to_string()))?;

    if body.community_id != member.community_id || body.actor_id != member.account_id {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "community_id atau actor_id event tidak cocok dengan sesi aktif.".to_string(),
        ));
    }

    let canonical_hash = canonical_hash_sha256(&body_bytes);
    let mut tx = state.db.begin().await?;

    let device_row = sqlx::query_as::<_, DeviceAuthRow>(
        r#"
        SELECT public_key
        FROM devices
        WHERE id = $1
          AND community_id = $2
          AND membership_id = $3
          AND account_id = $4
          AND key_id = $5
          AND status = 'active'
          AND revoked_at IS NULL
        FOR KEY SHARE
        "#,
    )
    .bind(body.device_id)
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(member.account_id)
    .bind(body.key_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(device) = device_row else {
        return Err(AppError::Forbidden(
            "DEVICE_REVOKED_OR_INVALID",
            "Perangkat atau key_id tidak aktif.".to_string(),
        ));
    };

    let pub_key: [u8; 32] = device
        .public_key
        .try_into()
        .map_err(|_| AppError::InternalMsg("invalid stored device public key length".into()))?;
    verify_jaga2_signature(&pub_key, &body_bytes, &sig_bytes).map_err(|_| {
        AppError::Unauthorized(
            "INVALID_SIGNATURE",
            "Tanda tangan JAGA2 tidak valid.".to_string(),
        )
    })?;

    let valid_lease: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS(
            SELECT 1
            FROM leases
            WHERE id = $1
              AND community_id = $2
              AND device_id = $3
              AND membership_id = $4
              AND scope_epoch = $5
              AND revoked_at IS NULL
              AND expires_at > NOW()
        )
        "#,
    )
    .bind(body.lease_id)
    .bind(member.community_id)
    .bind(body.device_id)
    .bind(member.membership_id)
    .bind(member.scope_epoch)
    .fetch_one(&mut *tx)
    .await?;

    if !valid_lease {
        return Err(AppError::Forbidden(
            "LEASE_INVALID_OR_EXPIRED",
            "Lease perangkat tidak valid, kadaluarsa, atau scope_epoch usang.".to_string(),
        ));
    }

    sqlx::query("UPDATE devices SET last_seen_at = NOW() WHERE id = $1")
        .bind(body.device_id)
        .execute(&mut *tx)
        .await?;

    let inserted = sqlx::query(
        r#"
        INSERT INTO events (
            event_id, community_id, mode, type, schema_version, actor_id,
            device_id, key_id, lease_id, subject_kind, subject_id,
            canonical_hash, signed_body, signature, occurred_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15)
        ON CONFLICT (event_id) DO NOTHING
        "#,
    )
    .bind(body.event_id)
    .bind(body.community_id)
    .bind(&body.mode)
    .bind(&body.event_type)
    .bind(body.schema_version)
    .bind(body.actor_id)
    .bind(body.device_id)
    .bind(body.key_id)
    .bind(body.lease_id)
    .bind(&body.subject_kind)
    .bind(body.subject_id)
    .bind(canonical_hash.as_slice())
    .bind(&body_bytes)
    .bind(&sig_bytes)
    .bind(occurred_at)
    .execute(&mut *tx)
    .await?;

    if inserted.rows_affected() == 0 {
        let existing = sqlx::query_as::<_, ExistingReceiptRow>(
            r#"
            SELECT canonical_hash, result, code, change_seq, resource_version
            FROM receipts
            WHERE event_id = $1
            "#,
        )
        .bind(body.event_id)
        .fetch_optional(&mut *tx)
        .await?;
        tx.commit().await?;

        return match existing {
            Some(prev) if prev.canonical_hash.as_slice() != canonical_hash.as_slice() => {
                Ok(EventReceiptDto {
                    event_id: body.event_id,
                    result: "rejected".to_string(),
                    applied: false,
                    code: "EVENT_ID_PAYLOAD_CONFLICT".to_string(),
                    change_seq: None,
                    resource_version: None,
                })
            }
            Some(prev) => Ok(EventReceiptDto {
                event_id: body.event_id,
                result: prev.result,
                applied: false,
                code: format!("DUPLICATE:{}", prev.code),
                change_seq: prev.change_seq,
                resource_version: prev.resource_version,
            }),
            None => Ok(EventReceiptDto {
                event_id: body.event_id,
                result: "accepted".to_string(),
                applied: false,
                code: "DUPLICATE_EVENT".to_string(),
                change_seq: None,
                resource_version: None,
            }),
        };
    }

    let outcome = match body.event_type.as_str() {
        "ACK_RECEIVED" => handle_ack_received(&mut tx, member, &body, occurred_at).await?,
        "DISTRIBUTION_RECORDED" => handle_distribution_recorded(&mut tx, member, &body).await?,
        "HELP_REQUESTED" => handle_help_requested(&mut tx, member, &body).await?,
        "TASK_STARTED" => handle_task_started(&mut tx, member, &body).await?,
        "TASK_OUTCOME" => handle_task_outcome(&mut tx, member, &body).await?,
        _ => EventOutcome::rejected("UNSUPPORTED_EVENT_TYPE"),
    };

    sqlx::query(
        r#"
        INSERT INTO receipts (
            event_id, canonical_hash, result, applied, code, change_seq, resource_version
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        "#,
    )
    .bind(body.event_id)
    .bind(canonical_hash.as_slice())
    .bind(outcome.result)
    .bind(outcome.applied)
    .bind(outcome.code)
    .bind(outcome.change_seq)
    .bind(outcome.resource_version)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok(EventReceiptDto {
        event_id: body.event_id,
        result: outcome.result.to_string(),
        applied: outcome.applied,
        code: outcome.code.to_string(),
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

fn can_staff_act_in_area(member: &ActiveMember, target_area_id: Uuid) -> bool {
    if member.can_manage_area(Some(target_area_id)) {
        return true;
    }
    member.role == "volunteer"
        && (member.area_id.is_none() || member.area_id == Some(target_area_id))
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

    let authorized = if payload.confirmation_method == "self" {
        has_household_subject_access(tx, member, body.subject_id).await?
    } else {
        (member.role == "volunteer" || member.role == "coordinator")
            && can_staff_act_in_area(member, area_id_snapshot)
    };
    if !authorized {
        return Ok(EventOutcome::rejected("FORBIDDEN"));
    }

    if let Some(task_id) = payload.task_id {
        let task_ok: bool = sqlx::query_scalar(
            r#"
            SELECT EXISTS(
                SELECT 1
                FROM tasks
                WHERE id = $1
                  AND community_id = $2
                  AND mode = $3
                  AND (household_id IS NULL OR household_id = $4)
            )
            "#,
        )
        .bind(task_id)
        .bind(member.community_id)
        .bind(&body.mode)
        .bind(body.subject_id)
        .fetch_one(&mut **tx)
        .await?;
        if !task_ok {
            return Ok(EventOutcome::rejected("TASK_NOT_FOUND"));
        }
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
        "SELECT EXISTS(SELECT 1 FROM info_cycles WHERE id = $1 AND community_id = $2 AND mode = $3)",
    )
    .bind(cycle_id)
    .bind(member.community_id)
    .bind(&body.mode)
    .fetch_one(&mut **tx)
    .await?;
    if !cycle_exists {
        return Ok(EventOutcome::rejected("CYCLE_NOT_FOUND"));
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
            "SELECT EXISTS(SELECT 1 FROM info_cycles WHERE id = $1 AND community_id = $2 AND mode = $3)",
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
            "SELECT EXISTS(SELECT 1 FROM operations WHERE id = $1 AND community_id = $2 AND mode = $3)",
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
    } else {
        can_staff_act_in_area(member, area_id)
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

    let mut rows = if member.role == "resident" {
        sqlx::query_as::<_, ChangeDbRow>(
            r#"
            SELECT c.seq, c.entity_kind, c.entity_id, c.op, c.entity_version,
                   c.scope_area_id, c.scope_operation_id, c.scope_site_id, c.created_at
            FROM changes c
            WHERE c.community_id = $1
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
    } else {
        sqlx::query_as::<_, ChangeDbRow>(
            r#"
            SELECT seq, entity_kind, entity_id, op, entity_version,
                   scope_area_id, scope_operation_id, scope_site_id, created_at
            FROM changes
            WHERE community_id = $1
              AND mode = $2
              AND seq > $3
              AND ($4::UUID IS NULL OR scope_area_id IS NULL OR scope_area_id = $4)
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
