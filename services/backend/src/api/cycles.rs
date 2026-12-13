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
    api::envelope::{wrap_response, ApiEnvelope},
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

const MAX_NOTE_CHARS: usize = 240;

#[derive(Debug, Deserialize, Default)]
pub struct ListReportsQuery {
    pub volcano_id: Option<Uuid>,
    pub mode: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, sqlx::FromRow)]
struct ReportVersionRow {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub volcano_name: String,
    pub mode: String,
    pub version_seq: i64,
    pub source_report_id: Option<String>,
    pub source_revision_key: Option<String>,
    pub content_hash: Vec<u8>,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub issued_at: Option<OffsetDateTime>,
    pub updated_at: Option<OffsetDateTime>,
    pub source_url: Option<String>,
    pub quality_flags: Vec<String>,
    pub received_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct ReportVersionDto {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub volcano_name: String,
    pub mode: String,
    pub version_seq: i64,
    pub is_current: bool,
    pub is_historical: bool,
    pub source_report_id: Option<String>,
    pub source_revision_key: Option<String>,
    pub content_hash_hex: String,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub issued_at: Option<String>,
    pub updated_at: Option<String>,
    pub received_at: String,
    pub source_url: Option<String>,
    pub quality_flags: Vec<String>,
    pub source_attribution: &'static str,
    pub disclaimer: &'static str,
}

#[derive(Debug, Deserialize)]
pub struct OpenCycleRequest {
    pub report_version_id: Uuid,
    pub mode: Option<String>,
    pub local_note: Option<String>,
    pub allow_historical_override: Option<bool>,
    pub override_reason: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CloseCycleRequest {
    pub expected_version: i64,
    pub reason: String,
}

#[derive(Debug, Deserialize)]
pub struct SupersedeCycleRequest {
    pub expected_version: i64,
    pub report_version_id: Uuid,
    pub local_note: Option<String>,
    pub reason: Option<String>,
    pub allow_historical_override: Option<bool>,
    pub override_reason: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct CycleRow {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub report_version_id: Uuid,
    pub status: String,
    pub version: i64,
    pub local_note: Option<String>,
    pub opened_by: Uuid,
    pub opened_at: OffsetDateTime,
    pub closed_at: Option<OffsetDateTime>,
    pub close_reason: Option<String>,
    pub superseded_by: Option<Uuid>,
}

#[derive(Debug, Serialize)]
pub struct CycleDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub mode: String,
    pub report_version_id: Uuid,
    pub status: String,
    pub version: i64,
    pub local_note: Option<String>,
    pub opened_by: Uuid,
    pub opened_at: String,
    pub closed_at: Option<String>,
    pub close_reason: Option<String>,
    pub superseded_by: Option<Uuid>,
    pub snapshot_households: i64,
}

#[derive(Debug, Serialize)]
pub struct SupersedeCycleData {
    pub superseded_cycle_id: Uuid,
    pub superseded_version: i64,
    pub new_cycle: CycleDto,
}

pub(crate) fn format_utc(dt: OffsetDateTime) -> String {
    dt.replace_nanosecond(0)
        .unwrap_or(dt)
        .format(&Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".to_string())
}

pub(crate) fn parse_cycle_mode(raw: Option<&str>) -> Result<&'static str, AppError> {
    match raw.map(str::trim) {
        None | Some("operational") => Ok("operational"),
        Some("drill") => Ok("drill"),
        Some(_) => Err(AppError::InvalidInput(
            "mode harus bernilai 'operational' atau 'drill'.".to_string(),
        )),
    }
}

fn validate_optional_note(
    note: Option<&str>,
    field_name: &str,
) -> Result<Option<String>, AppError> {
    let Some(raw) = note else {
        return Ok(None);
    };
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    if trimmed.chars().count() > MAX_NOTE_CHARS {
        return Err(AppError::InvalidInput(format!(
            "{field_name} maksimal {MAX_NOTE_CHARS} karakter."
        )));
    }
    Ok(Some(trimmed.to_string()))
}

fn validate_required_reason(reason: &str, field_name: &str) -> Result<String, AppError> {
    let trimmed = reason.trim();
    if trimmed.is_empty() || trimmed.chars().count() > MAX_NOTE_CHARS {
        return Err(AppError::InvalidInput(format!(
            "{field_name} wajib diisi (1-{MAX_NOTE_CHARS} karakter)."
        )));
    }
    Ok(trimmed.to_string())
}

pub(crate) fn hex_encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write as _;
        let _ = write!(out, "{b:02x}");
    }
    out
}

fn to_report_dto(row: ReportVersionRow, is_current: bool) -> ReportVersionDto {
    let source_attribution = if row.mode == "live" {
        "MAGMA Indonesia, PVMBG"
    } else {
        "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG"
    };
    ReportVersionDto {
        id: row.id,
        volcano_id: row.volcano_id,
        volcano_name: row.volcano_name,
        mode: row.mode,
        version_seq: row.version_seq,
        is_current,
        is_historical: !is_current,
        source_report_id: row.source_report_id,
        source_revision_key: row.source_revision_key,
        content_hash_hex: hex_encode(&row.content_hash),
        title: row.title,
        level_raw: row.level_raw,
        recommendation_raw: row.recommendation_raw,
        issued_at: row.issued_at.map(format_utc),
        updated_at: row.updated_at.map(format_utc),
        received_at: format_utc(row.received_at),
        source_url: row.source_url,
        quality_flags: row.quality_flags,
        source_attribution,
        disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
    }
}

fn to_cycle_dto(row: CycleRow, snapshot_households: i64) -> CycleDto {
    CycleDto {
        id: row.id,
        community_id: row.community_id,
        mode: row.mode,
        report_version_id: row.report_version_id,
        status: row.status,
        version: row.version,
        local_note: row.local_note,
        opened_by: row.opened_by,
        opened_at: format_utc(row.opened_at),
        closed_at: row.closed_at.map(format_utc),
        close_reason: row.close_reason,
        superseded_by: row.superseded_by,
        snapshot_households,
    }
}

async fn ensure_report_version_for_cycle_tx(
    tx: &mut Transaction<'_, Postgres>,
    report_version_id: Uuid,
    magma_mode: &str,
    allow_historical_override: bool,
    override_reason: Option<&str>,
) -> Result<Option<String>, AppError> {
    let target: Option<(Uuid, i64, Vec<String>)> = sqlx::query_as(
        "SELECT volcano_id, version_seq, quality_flags FROM report_versions WHERE id = $1 AND mode = $2",
    )
    .bind(report_version_id)
    .bind(magma_mode)
    .fetch_optional(&mut **tx)
    .await?;

    let Some((volcano_id, _version_seq, quality_flags)) = target else {
        return Err(AppError::NotFound);
    };

    let current_head_id: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT id
        FROM report_versions
        WHERE volcano_id = $1
          AND mode = $2
          AND NOT ('out_of_order_chronology' = ANY(quality_flags))
        ORDER BY version_seq DESC
        LIMIT 1
        "#,
    )
    .bind(volcano_id)
    .bind(magma_mode)
    .fetch_optional(&mut **tx)
    .await?;

    let is_flagged_delayed = quality_flags.iter().any(|f| f == "out_of_order_chronology");
    let is_current = current_head_id == Some(report_version_id) && !is_flagged_delayed;

    if !is_current {
        if !allow_historical_override {
            return Err(AppError::Conflict(
                "HISTORICAL_REPORT_REQUIRES_OVERRIDE",
                "Versi laporan bukan head terbaru atau tertunda (out_of_order_chronology); aktifkan allow_historical_override beserta alasan audit."
                    .to_string(),
            ));
        }
        let reason_trimmed = override_reason
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| {
                AppError::InvalidInput(
                    "override_reason wajib diisi saat memakai allow_historical_override."
                        .to_string(),
                )
            })?;
        return Ok(Some(format!("historical_override: {reason_trimmed}")));
    }

    Ok(None)
}

pub(crate) struct ChangeLogEntry<'a> {
    pub community_id: Uuid,
    pub mode: &'a str,
    pub entity_kind: &'a str,
    pub entity_id: Uuid,
    pub op: &'a str,
    pub entity_version: Option<i64>,
    pub scope_area_id: Option<Uuid>,
}

pub(crate) struct ScopedChangeLogEntry<'a> {
    pub community_id: Uuid,
    pub mode: &'a str,
    pub entity_kind: &'a str,
    pub entity_id: Uuid,
    pub op: &'a str,
    pub entity_version: Option<i64>,
    pub scope_area_id: Option<Uuid>,
    pub scope_operation_id: Option<Uuid>,
    pub scope_site_id: Option<Uuid>,
}

pub(crate) async fn append_community_change_tx(
    tx: &mut Transaction<'_, Postgres>,
    entry: ChangeLogEntry<'_>,
) -> Result<i64, AppError> {
    append_scoped_change_tx(
        tx,
        ScopedChangeLogEntry {
            community_id: entry.community_id,
            mode: entry.mode,
            entity_kind: entry.entity_kind,
            entity_id: entry.entity_id,
            op: entry.op,
            entity_version: entry.entity_version,
            scope_area_id: entry.scope_area_id,
            scope_operation_id: None,
            scope_site_id: None,
        },
    )
    .await
}

pub(crate) async fn append_scoped_change_tx(
    tx: &mut Transaction<'_, Postgres>,
    entry: ScopedChangeLogEntry<'_>,
) -> Result<i64, AppError> {
    sqlx::query(
        "INSERT INTO community_seq (community_id, mode) VALUES ($1, $2) ON CONFLICT (community_id, mode) DO NOTHING",
    )
    .bind(entry.community_id)
    .bind(entry.mode)
    .execute(&mut **tx)
    .await?;

    let seq: i64 = sqlx::query_scalar(
        r#"
        UPDATE community_seq
        SET next_seq = next_seq + 1
        WHERE community_id = $1 AND mode = $2
        RETURNING next_seq - 1
        "#,
    )
    .bind(entry.community_id)
    .bind(entry.mode)
    .fetch_one(&mut **tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO changes (
            community_id, mode, seq, entity_kind, entity_id, op, entity_version,
            scope_area_id, scope_operation_id, scope_site_id
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
        "#,
    )
    .bind(entry.community_id)
    .bind(entry.mode)
    .bind(seq)
    .bind(entry.entity_kind)
    .bind(entry.entity_id)
    .bind(entry.op)
    .bind(entry.entity_version)
    .bind(entry.scope_area_id)
    .bind(entry.scope_operation_id)
    .bind(entry.scope_site_id)
    .execute(&mut **tx)
    .await?;

    Ok(seq)
}

pub(crate) struct InboxItemInput<'a> {
    pub community_id: Uuid,
    pub mode: &'a str,
    pub kind: &'a str,
    pub audience_role: Option<&'a str>,
    pub audience_membership_id: Option<Uuid>,
    pub audience_area_id: Option<Uuid>,
    pub ref_entity_kind: &'a str,
    pub ref_entity_id: Uuid,
    pub change_seq: Option<i64>,
}

pub(crate) async fn append_inbox_item_tx(
    tx: &mut Transaction<'_, Postgres>,
    item: InboxItemInput<'_>,
) -> Result<(), AppError> {
    sqlx::query(
        r#"
        INSERT INTO inbox_items (
            id, community_id, mode, kind, audience_role, audience_membership_id,
            audience_area_id, ref_entity_kind, ref_entity_id, change_seq
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(item.community_id)
    .bind(item.mode)
    .bind(item.kind)
    .bind(item.audience_role)
    .bind(item.audience_membership_id)
    .bind(item.audience_area_id)
    .bind(item.ref_entity_kind)
    .bind(item.ref_entity_id)
    .bind(item.change_seq)
    .execute(&mut **tx)
    .await?;

    Ok(())
}

async fn append_cycle_change_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    mode: &str,
    cycle_id: Uuid,
    entity_version: i64,
) -> Result<i64, AppError> {
    append_community_change_tx(
        tx,
        ChangeLogEntry {
            community_id,
            mode,
            entity_kind: "cycle",
            entity_id: cycle_id,
            op: "upsert",
            entity_version: Some(entity_version),
            scope_area_id: None,
        },
    )
    .await
}

async fn append_cycle_inbox_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    mode: &str,
    cycle_id: Uuid,
    change_seq: i64,
) -> Result<(), AppError> {
    append_inbox_item_tx(
        tx,
        InboxItemInput {
            community_id,
            mode,
            kind: "cycle_change",
            audience_role: None,
            audience_membership_id: None,
            audience_area_id: None,
            ref_entity_kind: "cycle",
            ref_entity_id: cycle_id,
            change_seq: Some(change_seq),
        },
    )
    .await
}

async fn snapshot_households_for_cycle_tx(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    cycle_id: Uuid,
) -> Result<i64, AppError> {
    let result = sqlx::query(
        r#"
        INSERT INTO cycle_households (
            community_id,
            cycle_id,
            household_id,
            area_id_snapshot,
            area_label_snapshot,
            household_code_snapshot
        )
        SELECT
            h.community_id,
            $2,
            h.id,
            h.area_id,
            a.label,
            h.local_code
        FROM households h
        JOIN areas a ON a.community_id = h.community_id AND a.id = h.area_id
        WHERE h.community_id = $1 AND h.active = TRUE AND a.active = TRUE
        ON CONFLICT (cycle_id, household_id) DO NOTHING
        "#,
    )
    .bind(community_id)
    .bind(cycle_id)
    .execute(&mut **tx)
    .await?;

    Ok(result.rows_affected() as i64)
}

fn map_open_cycle_err(err: sqlx::Error) -> AppError {
    if let sqlx::Error::Database(ref db_err) = err {
        if db_err.code().as_deref() == Some("23505") {
            return AppError::Conflict(
                "OPEN_CYCLE_EXISTS",
                "Sudah ada siklus informasi OPEN untuk mode ini. Gunakan supersede untuk mengganti versi.".to_string(),
            );
        }
    }
    AppError::Internal(err)
}

pub async fn list_reports(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListReportsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<ReportVersionDto>>>), AppError> {
    let mode_filter = match query.mode.as_deref().map(str::trim) {
        None => state.magma_mode.as_str(),
        Some("fixture") => "fixture",
        Some("live") => "live",
        Some(_) => {
            return Err(AppError::InvalidInput(
                "mode laporan harus 'fixture' atau 'live'.".to_string(),
            ));
        }
    };
    if mode_filter != state.magma_mode.as_str() {
        return Err(AppError::InvalidInput(
            "mode laporan harus sesuai mode server yang aktif.".to_string(),
        ));
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100);
    let rows = sqlx::query_as::<_, ReportVersionRow>(
        r#"
        SELECT
            rv.id,
            rv.volcano_id,
            pv.name AS volcano_name,
            rv.mode,
            rv.version_seq,
            rv.source_report_id,
            rv.source_revision_key,
            rv.content_hash,
            rv.title,
            rv.level_raw,
            rv.recommendation_raw,
            rv.issued_at,
            rv.updated_at,
            rv.source_url,
            rv.quality_flags,
            rv.received_at
        FROM report_versions rv
        JOIN public_volcanoes pv ON pv.id = rv.volcano_id
        WHERE rv.mode = $1
          AND ($2::UUID IS NULL OR rv.volcano_id = $2)
        ORDER BY ('out_of_order_chronology' = ANY(rv.quality_flags)) ASC, rv.version_seq DESC
        LIMIT $3
        "#,
    )
    .bind(mode_filter)
    .bind(query.volcano_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let mut current_by_volcano = std::collections::HashMap::<Uuid, Uuid>::new();
    for r in &rows {
        let is_flagged = r
            .quality_flags
            .iter()
            .any(|f| f == "out_of_order_chronology");
        if !is_flagged {
            current_by_volcano.entry(r.volcano_id).or_insert(r.id);
        }
    }

    let dtos: Vec<ReportVersionDto> = rows
        .into_iter()
        .map(|r| {
            let is_current = current_by_volcano.get(&r.volcano_id) == Some(&r.id);
            to_report_dto(r, is_current)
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

pub async fn get_report_detail(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(report_id): Path<Uuid>,
) -> Result<(StatusCode, Json<ApiEnvelope<ReportVersionDto>>), AppError> {
    let row = sqlx::query_as::<_, ReportVersionRow>(
        r#"
        SELECT
            rv.id,
            rv.volcano_id,
            pv.name AS volcano_name,
            rv.mode,
            rv.version_seq,
            rv.source_report_id,
            rv.source_revision_key,
            rv.content_hash,
            rv.title,
            rv.level_raw,
            rv.recommendation_raw,
            rv.issued_at,
            rv.updated_at,
            rv.source_url,
            rv.quality_flags,
            rv.received_at
        FROM report_versions rv
        JOIN public_volcanoes pv ON pv.id = rv.volcano_id
        WHERE rv.id = $1 AND rv.mode = $2
        "#,
    )
    .bind(report_id)
    .bind(state.magma_mode.as_str())
    .fetch_optional(&state.db)
    .await?;

    let Some(report) = row else {
        return Err(AppError::NotFound);
    };

    let current_head_id: Option<Uuid> = sqlx::query_scalar(
        r#"
        SELECT id
        FROM report_versions
        WHERE volcano_id = $1
          AND mode = $2
          AND NOT ('out_of_order_chronology' = ANY(quality_flags))
        ORDER BY version_seq DESC
        LIMIT 1
        "#,
    )
    .bind(report.volcano_id)
    .bind(&report.mode)
    .fetch_optional(&state.db)
    .await?;

    let is_current = current_head_id == Some(report.id);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            to_report_dto(report, is_current),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn open_cycle(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<OpenCycleRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<CycleDto>>), AppError> {
    if !member.is_desa_coordinator() {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa yang dapat membuka siklus informasi.".to_string(),
        ));
    }

    let mode = parse_cycle_mode(req.mode.as_deref())?;
    let local_note = validate_optional_note(req.local_note.as_deref(), "local_note")?;
    let override_reason =
        validate_optional_note(req.override_reason.as_deref(), "override_reason")?;

    let mut tx = state.db.begin().await?;

    let audit_override = ensure_report_version_for_cycle_tx(
        &mut tx,
        req.report_version_id,
        state.magma_mode.as_str(),
        req.allow_historical_override.unwrap_or(false),
        override_reason.as_deref(),
    )
    .await?;

    // Lock community row to serialize concurrent cycle openings cleanly alongside the partial unique index.
    let _comm_lock: Option<Uuid> =
        sqlx::query_scalar("SELECT id FROM communities WHERE id = $1 FOR UPDATE")
            .bind(member.community_id)
            .fetch_optional(&mut *tx)
            .await?;

    let existing_open: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM info_cycles WHERE community_id = $1 AND mode = $2 AND status = 'OPEN'",
    )
    .bind(member.community_id)
    .bind(mode)
    .fetch_optional(&mut *tx)
    .await?;

    if existing_open.is_some() {
        return Err(AppError::Conflict(
            "OPEN_CYCLE_EXISTS",
            "Sudah ada siklus informasi OPEN untuk mode ini. Gunakan supersede untuk mengganti versi.".to_string(),
        ));
    }

    let cycle_id = Uuid::new_v4();
    let cycle_row = sqlx::query_as::<_, CycleRow>(
        r#"
        INSERT INTO info_cycles (
            id, community_id, mode, report_version_id, status, version, local_note, opened_by
        )
        VALUES ($1, $2, $3, $4, 'OPEN', 1, $5, $6)
        RETURNING
            id, community_id, mode, report_version_id, status, version, local_note,
            opened_by, opened_at, closed_at, close_reason, superseded_by
        "#,
    )
    .bind(cycle_id)
    .bind(member.community_id)
    .bind(mode)
    .bind(req.report_version_id)
    .bind(&local_note)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await
    .map_err(map_open_cycle_err)?;

    let snapshot_count =
        snapshot_households_for_cycle_tx(&mut tx, member.community_id, cycle_id).await?;
    let seq = append_cycle_change_tx(&mut tx, member.community_id, mode, cycle_id, 1).await?;
    append_cycle_inbox_tx(&mut tx, member.community_id, mode, cycle_id, seq).await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'cycle.open', 'cycle', $4, $5, 'opened')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(cycle_id)
    .bind(audit_override.as_deref().or(local_note.as_deref()))
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            to_cycle_dto(cycle_row, snapshot_count),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn close_cycle(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(cycle_id): Path<Uuid>,
    Json(req): Json<CloseCycleRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<CycleDto>>), AppError> {
    if !member.is_desa_coordinator() {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa yang dapat menutup siklus informasi.".to_string(),
        ));
    }
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    let reason = validate_required_reason(&req.reason, "reason")?;

    let mut tx = state.db.begin().await?;

    let existing = sqlx::query_as::<_, CycleRow>(
        r#"
        SELECT
            id, community_id, mode, report_version_id, status, version, local_note,
            opened_by, opened_at, closed_at, close_reason, superseded_by
        FROM info_cycles
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(cycle_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(cycle) = existing else {
        return Err(AppError::NotFound);
    };
    if cycle.status != "OPEN" {
        return Err(AppError::Conflict(
            "CYCLE_CLOSED",
            "Siklus informasi sudah ditutup.".to_string(),
        ));
    }
    if cycle.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            format!(
                "Versi siklus saat ini {}, tidak cocok dengan expected_version {}.",
                cycle.version, req.expected_version
            ),
        ));
    }

    let updated = sqlx::query_as::<_, CycleRow>(
        r#"
        UPDATE info_cycles
        SET status = 'CLOSED', version = version + 1, closed_at = NOW(), close_reason = $2
        WHERE id = $1
        RETURNING
            id, community_id, mode, report_version_id, status, version, local_note,
            opened_by, opened_at, closed_at, close_reason, superseded_by
        "#,
    )
    .bind(cycle_id)
    .bind(&reason)
    .fetch_one(&mut *tx)
    .await?;

    let snapshot_count: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM cycle_households WHERE cycle_id = $1")
            .bind(cycle_id)
            .fetch_one(&mut *tx)
            .await?;

    let _seq = append_cycle_change_tx(
        &mut tx,
        member.community_id,
        &updated.mode,
        cycle_id,
        updated.version,
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'cycle.close', 'cycle', $4, $5, 'closed')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(cycle_id)
    .bind(&reason)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            to_cycle_dto(updated, snapshot_count),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn supersede_cycle(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(old_cycle_id): Path<Uuid>,
    Json(req): Json<SupersedeCycleRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<SupersedeCycleData>>), AppError> {
    if !member.is_desa_coordinator() {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa yang dapat melakukan supersede siklus informasi.".to_string(),
        ));
    }
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    let local_note = validate_optional_note(req.local_note.as_deref(), "local_note")?;
    let override_reason =
        validate_optional_note(req.override_reason.as_deref(), "override_reason")?;
    let reason = validate_optional_note(req.reason.as_deref(), "reason")?
        .unwrap_or_else(|| "Digantikan oleh siklus versi laporan terbaru".to_string());

    let mut tx = state.db.begin().await?;

    let audit_override = ensure_report_version_for_cycle_tx(
        &mut tx,
        req.report_version_id,
        state.magma_mode.as_str(),
        req.allow_historical_override.unwrap_or(false),
        override_reason.as_deref(),
    )
    .await?;

    let existing = sqlx::query_as::<_, CycleRow>(
        r#"
        SELECT
            id, community_id, mode, report_version_id, status, version, local_note,
            opened_by, opened_at, closed_at, close_reason, superseded_by
        FROM info_cycles
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(old_cycle_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(old_cycle) = existing else {
        return Err(AppError::NotFound);
    };
    if old_cycle.status != "OPEN" {
        return Err(AppError::Conflict(
            "CYCLE_CLOSED",
            "Siklus informasi sudah ditutup.".to_string(),
        ));
    }
    if old_cycle.version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            format!(
                "Versi siklus saat ini {}, tidak cocok dengan expected_version {}.",
                old_cycle.version, req.expected_version
            ),
        ));
    }

    // 1. Close old cycle BEFORE inserting the new OPEN cycle (enforced by one_open_cycle partial index).
    let closed_old_version: i64 = sqlx::query_scalar(
        r#"
        UPDATE info_cycles
        SET status = 'CLOSED', version = version + 1, closed_at = NOW(), close_reason = $2
        WHERE id = $1
        RETURNING version
        "#,
    )
    .bind(old_cycle_id)
    .bind(&reason)
    .fetch_one(&mut *tx)
    .await?;

    // 2. Insert new OPEN cycle for the same community and mode.
    let new_cycle_id = Uuid::new_v4();
    let new_cycle = sqlx::query_as::<_, CycleRow>(
        r#"
        INSERT INTO info_cycles (
            id, community_id, mode, report_version_id, status, version, local_note, opened_by
        )
        VALUES ($1, $2, $3, $4, 'OPEN', 1, $5, $6)
        RETURNING
            id, community_id, mode, report_version_id, status, version, local_note,
            opened_by, opened_at, closed_at, close_reason, superseded_by
        "#,
    )
    .bind(new_cycle_id)
    .bind(member.community_id)
    .bind(&old_cycle.mode)
    .bind(req.report_version_id)
    .bind(&local_note)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await
    .map_err(map_open_cycle_err)?;

    // 3. Record superseded_by FK on the old cycle.
    sqlx::query("UPDATE info_cycles SET superseded_by = $2 WHERE id = $1")
        .bind(old_cycle_id)
        .bind(new_cycle_id)
        .execute(&mut *tx)
        .await?;

    // 4. Snapshot active households into the new cycle without copying old acknowledgements or closing requests/tasks.
    let snapshot_count =
        snapshot_households_for_cycle_tx(&mut tx, member.community_id, new_cycle_id).await?;

    let _old_seq = append_cycle_change_tx(
        &mut tx,
        member.community_id,
        &old_cycle.mode,
        old_cycle_id,
        closed_old_version,
    )
    .await?;
    let new_seq = append_cycle_change_tx(
        &mut tx,
        member.community_id,
        &old_cycle.mode,
        new_cycle_id,
        1,
    )
    .await?;
    append_cycle_inbox_tx(
        &mut tx,
        member.community_id,
        &old_cycle.mode,
        new_cycle_id,
        new_seq,
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'cycle.supersede', 'cycle', $4, $5, 'superseded')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(old_cycle_id)
    .bind(&reason)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'cycle.open', 'cycle', $4, $5, 'opened')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(new_cycle_id)
    .bind(audit_override.as_deref().or(local_note.as_deref()))
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            SupersedeCycleData {
                superseded_cycle_id: old_cycle_id,
                superseded_version: closed_old_version,
                new_cycle: to_cycle_dto(new_cycle, snapshot_count),
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
