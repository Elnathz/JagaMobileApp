use std::collections::{HashMap, HashSet};

use axum::{
    extract::{Query, State},
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use sqlx::{Postgres, Transaction};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{append_scoped_change_tx, ScopedChangeLogEntry},
        envelope::{wrap_response, ApiEnvelope},
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

const MAX_CSV_IMPORT_ROWS: usize = 500;
const MAX_HOUSEHOLD_CODE_LEN: usize = 60;
const DEFAULT_MIN_CELL_SIZE: i64 = 5;
const AGGREGATE_COMPATIBILITY_NOTICE: &str = "Ringkasan agregat internal JAGA dengan suppression sel kecil; kompatibilitas format pelaporan resmi pemerintah masih pending verifikasi.";

#[derive(Debug, Serialize, Deserialize)]
struct CsvIdempotencyRecord {
    endpoint: String,
    membership_id: Uuid,
    payload_sha256: String,
    area_ids: Vec<Uuid>,
    imported_households: usize,
    imported_residents: usize,
    skipped_duplicates: usize,
}

#[derive(Debug, Deserialize)]
pub struct CsvImportRequest {
    pub csv_content: String,
    #[serde(default = "default_operational_mode")]
    pub mode: String,
}

fn default_operational_mode() -> String {
    "operational".to_string()
}

#[derive(Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum CsvRowStatus {
    Valid,
    DuplicateInFile,
    DuplicateExisting,
    Invalid,
}

#[derive(Debug, Serialize)]
pub struct CsvPreviewRowDto {
    pub row_number: usize,
    pub area_label: String,
    pub household_code: String,
    pub display_name: String,
    pub age_band: String,
    pub status: CsvRowStatus,
    pub reason: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct CsvImportPreviewDto {
    pub total_rows: usize,
    pub valid_rows: usize,
    pub duplicate_rows: usize,
    pub invalid_rows: usize,
    pub can_commit: bool,
    pub rows: Vec<CsvPreviewRowDto>,
}

#[derive(Debug, Serialize)]
pub struct CsvImportCommitDto {
    pub imported_households: usize,
    pub imported_residents: usize,
    pub skipped_duplicates: usize,
}

#[derive(Debug, Deserialize)]
pub struct AggregateExportQuery {
    pub mode: Option<String>,
    pub min_cell_size: Option<i64>,
    pub format: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct AreaAggregateRowDto {
    pub area_id: Uuid,
    pub area_label: String,
    pub total_households: Option<i64>,
    pub total_residents: Option<i64>,
    pub elderly_count: Option<i64>,
    pub child_or_infant_count: Option<i64>,
    pub active_needs_count: Option<i64>,
    pub verified_needs_count: Option<i64>,
    pub suppressed_fields: Vec<String>,
}

#[derive(Debug, Serialize)]
pub struct AggregateExportDto {
    pub mode: String,
    pub suppression_threshold: i64,
    pub compatibility_notice: String,
    pub areas: Vec<AreaAggregateRowDto>,
}

struct EvaluatedRow {
    row_number: usize,
    area_id: Option<Uuid>,
    area_label: String,
    household_code: String,
    display_name: String,
    age_band: String,
    status: CsvRowStatus,
    reason: Option<String>,
}

struct EvaluatedImport {
    rows: Vec<EvaluatedRow>,
    valid_rows: usize,
    duplicate_rows: usize,
    invalid_rows: usize,
}

fn parse_csv_records(input: &str) -> Result<Vec<Vec<String>>, AppError> {
    let mut records: Vec<Vec<String>> = Vec::new();
    let mut current_row: Vec<String> = Vec::new();
    let mut current_field = String::new();
    let mut in_quotes = false;
    let mut just_closed_quote = false;
    let mut chars = input.chars().peekable();

    while let Some(ch) = chars.next() {
        if in_quotes {
            if ch == '"' {
                if chars.peek() == Some(&'"') {
                    current_field.push('"');
                    chars.next();
                } else {
                    in_quotes = false;
                    just_closed_quote = true;
                }
            } else {
                current_field.push(ch);
            }
        } else if just_closed_quote {
            match ch {
                ' ' | '\t' => {}
                ',' => {
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                    just_closed_quote = false;
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                    just_closed_quote = false;
                    if !(current_row.len() == 1 && current_row[0].is_empty()) {
                        records.push(current_row);
                    }
                    current_row = Vec::new();
                }
                '\n' => {
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                    just_closed_quote = false;
                    if !(current_row.len() == 1 && current_row[0].is_empty()) {
                        records.push(current_row);
                    }
                    current_row = Vec::new();
                }
                _ => {
                    return Err(AppError::InvalidInput(
                        "Karakter tidak valid setelah tanda kutip penutup CSV.".to_string(),
                    ));
                }
            }
        } else {
            match ch {
                '"' => {
                    if current_field.trim().is_empty() {
                        current_field.clear();
                        in_quotes = true;
                    } else {
                        return Err(AppError::InvalidInput(
                            "Format tanda kutip CSV tidak valid.".to_string(),
                        ));
                    }
                }
                ',' => {
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                    if !(current_row.len() == 1 && current_row[0].is_empty()) {
                        records.push(current_row);
                    }
                    current_row = Vec::new();
                }
                '\n' => {
                    current_row.push(current_field.trim().to_string());
                    current_field.clear();
                    if !(current_row.len() == 1 && current_row[0].is_empty()) {
                        records.push(current_row);
                    }
                    current_row = Vec::new();
                }
                _ => current_field.push(ch),
            }
        }
    }

    if in_quotes {
        return Err(AppError::InvalidInput(
            "Tanda kutip CSV tidak ditutup.".to_string(),
        ));
    }

    if !current_field.is_empty() || !current_row.is_empty() {
        current_row.push(current_field.trim().to_string());
        if !(current_row.len() == 1 && current_row[0].is_empty()) {
            records.push(current_row);
        }
    }

    Ok(records)
}

async fn evaluate_csv_import_tx(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    csv_content: &str,
) -> Result<EvaluatedImport, AppError> {
    let records = parse_csv_records(csv_content)?;
    if records.len() < 2 {
        return Err(AppError::InvalidInput(
            "CSV wajib memiliki header dan minimal 1 baris data.".to_string(),
        ));
    }
    if records.len() - 1 > MAX_CSV_IMPORT_ROWS {
        return Err(AppError::InvalidInput(format!(
            "Maksimal {MAX_CSV_IMPORT_ROWS} baris per impor CSV."
        )));
    }

    let headers: Vec<String> = records[0].iter().map(|h| h.to_ascii_lowercase()).collect();
    let expected = ["area_label", "household_code", "display_name", "age_band"];
    if headers.len() != expected.len() {
        return Err(AppError::InvalidInput(
            "Header CSV wajib tepat: area_label,household_code,display_name,age_band (tanpa kolom PII/diagnosa)."
                .to_string(),
        ));
    }
    let mut col_idx: HashMap<&str, usize> = HashMap::new();
    for key in expected {
        let Some(pos) = headers.iter().position(|h| h == key) else {
            return Err(AppError::InvalidInput(format!(
                "Kolom header wajib '{key}' tidak ditemukan."
            )));
        };
        col_idx.insert(key, pos);
    }

    let area_rows: Vec<(Uuid, String)> =
        sqlx::query_as("SELECT id, label FROM areas WHERE community_id = $1 AND active = TRUE")
            .bind(member.community_id)
            .fetch_all(&mut **tx)
            .await?;
    let area_by_label: HashMap<String, Uuid> = area_rows
        .into_iter()
        .map(|(id, label)| (label.trim().to_ascii_lowercase(), id))
        .collect();

    let hh_status_rows: Vec<(Uuid, String, bool)> = sqlx::query_as(
        "SELECT area_id, local_code, active FROM households WHERE community_id = $1",
    )
    .bind(member.community_id)
    .fetch_all(&mut **tx)
    .await?;
    let inactive_households: HashSet<(Uuid, String)> = hh_status_rows
        .into_iter()
        .filter(|(_, _, active)| !*active)
        .map(|(aid, code, _)| (aid, code.trim().to_ascii_lowercase()))
        .collect();

    let existing_rows: Vec<(Uuid, String, String)> = sqlx::query_as(
        r#"
        SELECT h.area_id, h.local_code, r.display_name
        FROM residents r
        JOIN households h ON h.community_id = r.community_id AND h.id = r.household_id
        WHERE r.community_id = $1 AND r.active = TRUE
        "#,
    )
    .bind(member.community_id)
    .fetch_all(&mut **tx)
    .await?;
    let existing_keys: HashSet<(Uuid, String, String)> = existing_rows
        .into_iter()
        .map(|(area_id, hh_code, name)| {
            (
                area_id,
                hh_code.trim().to_ascii_lowercase(),
                name.trim().to_ascii_lowercase(),
            )
        })
        .collect();

    let mut seen_in_file: HashSet<(Uuid, String, String)> = HashSet::new();
    let mut evaluated = Vec::with_capacity(records.len() - 1);
    let mut valid_rows = 0usize;
    let mut duplicate_rows = 0usize;
    let mut invalid_rows = 0usize;

    for (idx, row) in records.iter().skip(1).enumerate() {
        let row_number = idx + 2;
        if row.len() != expected.len() {
            invalid_rows += 1;
            evaluated.push(EvaluatedRow {
                row_number,
                area_id: None,
                area_label: String::new(),
                household_code: String::new(),
                display_name: String::new(),
                age_band: String::new(),
                status: CsvRowStatus::Invalid,
                reason: Some("Jumlah kolom tidak sesuai header.".to_string()),
            });
            continue;
        }

        let area_label = row[col_idx["area_label"]].trim().to_string();
        let household_code = row[col_idx["household_code"]].trim().to_string();
        let display_name = row[col_idx["display_name"]].trim().to_string();
        let age_band = row[col_idx["age_band"]].trim().to_ascii_uppercase();

        let area_id = area_by_label.get(&area_label.to_ascii_lowercase()).copied();
        let mut invalid_reason: Option<String> = None;

        if let Some(aid) = area_id {
            if !member.can_manage_area(Some(aid)) {
                invalid_reason = Some("Area di luar kewenangan RT Anda.".to_string());
            }
        } else {
            invalid_reason = Some(format!("Area '{area_label}' tidak ditemukan."));
        }

        if invalid_reason.is_none()
            && (household_code.is_empty()
                || household_code.chars().count() > MAX_HOUSEHOLD_CODE_LEN)
        {
            invalid_reason = Some(format!(
                "household_code wajib 1-{MAX_HOUSEHOLD_CODE_LEN} karakter."
            ));
        }
        if invalid_reason.is_none() {
            if let Some(aid) = area_id {
                if inactive_households.contains(&(aid, household_code.to_ascii_lowercase())) {
                    invalid_reason =
                        Some("Rumah tangga tidak aktif dan tidak dapat diimpor.".to_string());
                }
            }
        }
        if invalid_reason.is_none()
            && (display_name.is_empty() || display_name.chars().count() > 120)
        {
            invalid_reason = Some("display_name wajib 1-120 karakter.".to_string());
        }
        if invalid_reason.is_none()
            && !matches!(age_band.as_str(), "INFANT" | "CHILD" | "ADULT" | "ELDERLY")
        {
            invalid_reason = Some("age_band harus INFANT, CHILD, ADULT, atau ELDERLY.".to_string());
        }

        if let Some(reason) = invalid_reason {
            invalid_rows += 1;
            evaluated.push(EvaluatedRow {
                row_number,
                area_id,
                area_label,
                household_code,
                display_name,
                age_band,
                status: CsvRowStatus::Invalid,
                reason: Some(reason),
            });
            continue;
        }

        let aid = area_id.expect("validated area_id");
        let dedup_key = (
            aid,
            household_code.to_ascii_lowercase(),
            display_name.to_ascii_lowercase(),
        );
        if !seen_in_file.insert(dedup_key.clone()) {
            duplicate_rows += 1;
            evaluated.push(EvaluatedRow {
                row_number,
                area_id: Some(aid),
                area_label,
                household_code,
                display_name,
                age_band,
                status: CsvRowStatus::DuplicateInFile,
                reason: Some("Duplikat baris dalam file CSV.".to_string()),
            });
        } else if existing_keys.contains(&dedup_key) {
            duplicate_rows += 1;
            evaluated.push(EvaluatedRow {
                row_number,
                area_id: Some(aid),
                area_label,
                household_code,
                display_name,
                age_band,
                status: CsvRowStatus::DuplicateExisting,
                reason: Some("Warga sudah terdaftar pada rumah tangga ini.".to_string()),
            });
        } else {
            valid_rows += 1;
            evaluated.push(EvaluatedRow {
                row_number,
                area_id: Some(aid),
                area_label,
                household_code,
                display_name,
                age_band,
                status: CsvRowStatus::Valid,
                reason: None,
            });
        }
    }

    Ok(EvaluatedImport {
        rows: evaluated,
        valid_rows,
        duplicate_rows,
        invalid_rows,
    })
}

pub async fn preview_csv_import(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CsvImportRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<CsvImportPreviewDto>>), AppError> {
    member.require_coordinator()?;
    if req.mode != "operational" {
        return Err(AppError::InvalidInput(
            "Impor CSV roster hanya didukung pada mode 'operational'.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    let eval = evaluate_csv_import_tx(&mut tx, &member, &req.csv_content).await?;
    tx.rollback().await?;

    let total_rows = eval.rows.len();
    let can_commit = eval.invalid_rows == 0 && eval.valid_rows > 0;
    let rows = eval
        .rows
        .into_iter()
        .map(|r| CsvPreviewRowDto {
            row_number: r.row_number,
            area_label: r.area_label,
            household_code: r.household_code,
            display_name: r.display_name,
            age_band: r.age_band,
            status: r.status,
            reason: r.reason,
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            CsvImportPreviewDto {
                total_rows,
                valid_rows: eval.valid_rows,
                duplicate_rows: eval.duplicate_rows,
                invalid_rows: eval.invalid_rows,
                can_commit,
                rows,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

fn extract_optional_idempotency_key(headers: &HeaderMap) -> Result<Option<Uuid>, AppError> {
    let Some(raw) = headers.get("idempotency-key") else {
        return Ok(None);
    };
    let s = raw
        .to_str()
        .map_err(|_| {
            AppError::InvalidInput("Header Idempotency-Key harus UUID valid.".to_string())
        })?
        .trim();
    if s.is_empty() {
        return Err(AppError::InvalidInput(
            "Header Idempotency-Key tidak boleh kosong.".to_string(),
        ));
    }
    let parsed = Uuid::parse_str(s).map_err(|_| {
        AppError::InvalidInput("Header Idempotency-Key harus berupa UUID valid.".to_string())
    })?;
    Ok(Some(parsed))
}

fn sha256_hex(input: &str) -> String {
    let digest = Sha256::digest(input.as_bytes());
    let mut out = String::with_capacity(digest.len() * 2);
    for byte in digest {
        use std::fmt::Write;
        let _ = write!(&mut out, "{byte:02x}");
    }
    out
}

pub async fn commit_csv_import(
    State(state): State<AppState>,
    member: ActiveMember,
    headers: HeaderMap,
    Json(req): Json<CsvImportRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<CsvImportCommitDto>>), AppError> {
    member.require_coordinator()?;
    if req.mode != "operational" {
        return Err(AppError::InvalidInput(
            "Impor CSV roster hanya didukung pada mode 'operational'.".to_string(),
        ));
    }
    let idempotency_key = extract_optional_idempotency_key(&headers)?;
    let payload_hash = sha256_hex(&req.csv_content);

    let mut tx = state.db.begin().await?;
    sqlx::query("SELECT pg_advisory_xact_lock(hashtextextended('csv_import:' || $1::text, 0))")
        .bind(member.community_id)
        .execute(&mut *tx)
        .await?;

    if let Some(idem_key) = idempotency_key {
        let existing_reason: Option<String> = sqlx::query_scalar(
            r#"
            SELECT reason
            FROM audit_records
            WHERE community_id = $1
              AND actor_id = $2
              AND action = 'roster.csv_import'
              AND entity_kind = 'csv_import_idempotency'
              AND entity_id = $3
            ORDER BY server_at DESC, id DESC
            LIMIT 1
            "#,
        )
        .bind(member.community_id)
        .bind(member.account_id)
        .bind(idem_key)
        .fetch_optional(&mut *tx)
        .await?;

        if let Some(reason) = existing_reason {
            let record: CsvIdempotencyRecord = serde_json::from_str(&reason).map_err(|_| {
                AppError::Conflict(
                    "IDEMPOTENCY_CONFLICT",
                    "Catatan idempotency impor CSV tidak valid.".to_string(),
                )
            })?;
            if record.endpoint != "POST /api/v1/roster/import/commit"
                || record.membership_id != member.membership_id
                || record.payload_sha256 != payload_hash
            {
                return Err(AppError::Conflict(
                    "IDEMPOTENCY_CONFLICT",
                    "Idempotency-Key sudah digunakan untuk payload, endpoint, atau sesi berbeda."
                        .to_string(),
                ));
            }
            for aid in &record.area_ids {
                if !member.can_manage_area(Some(*aid)) {
                    return Err(AppError::Forbidden(
                        "FORBIDDEN",
                        "Cakupan area pada Idempotency-Key ini sudah di luar kewenangan Anda."
                            .to_string(),
                    ));
                }
                let area_active: bool = sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM areas WHERE community_id = $1 AND id = $2 AND active = TRUE)",
                )
                .bind(member.community_id)
                .bind(*aid)
                .fetch_one(&mut *tx)
                .await?;
                if !area_active {
                    return Err(AppError::Forbidden(
                        "FORBIDDEN",
                        "Area target impor sudah tidak aktif.".to_string(),
                    ));
                }
            }
            tx.rollback().await?;
            return Ok((
                StatusCode::OK,
                Json(wrap_response(
                    CsvImportCommitDto {
                        imported_households: record.imported_households,
                        imported_residents: record.imported_residents,
                        skipped_duplicates: record.skipped_duplicates,
                    },
                    state.magma_mode,
                    Some(member.scope_epoch),
                )),
            ));
        }
    }
    let eval = evaluate_csv_import_tx(&mut tx, &member, &req.csv_content).await?;
    if eval.invalid_rows > 0 {
        return Err(AppError::InvalidInput(format!(
            "Impor CSV ditolak secara atomik: ditemukan {} baris tidak valid.",
            eval.invalid_rows
        )));
    }

    let mut target_area_ids: HashSet<Uuid> = HashSet::new();
    for row in &eval.rows {
        if let Some(aid) = row.area_id {
            target_area_ids.insert(aid);
        }
    }

    let mut imported_households = 0usize;
    let mut imported_residents = 0usize;
    let mut hh_cache: HashMap<(Uuid, String), Uuid> = HashMap::new();
    let mut last_seq = None;

    for row in eval.rows {
        if row.status != CsvRowStatus::Valid {
            continue;
        }
        let area_id = row.area_id.expect("valid row has area_id");
        let hh_key = (area_id, row.household_code.to_ascii_lowercase());
        let hh_id = if let Some(cached) = hh_cache.get(&hh_key).copied() {
            cached
        } else {
            let existing_hh: Option<(Uuid, bool)> = sqlx::query_as(
                r#"
                SELECT id, active FROM households
                WHERE community_id = $1 AND area_id = $2 AND LOWER(local_code) = LOWER($3)
                "#,
            )
            .bind(member.community_id)
            .bind(area_id)
            .bind(&row.household_code)
            .fetch_optional(&mut *tx)
            .await?;

            let resolved = if let Some((id, active)) = existing_hh {
                if !active {
                    return Err(AppError::InvalidInput(
                        "Rumah tangga tidak aktif dan tidak dapat diimpor.".to_string(),
                    ));
                }
                id
            } else {
                let new_hh_id = Uuid::new_v4();
                sqlx::query(
                    r#"
                    INSERT INTO households (id, community_id, area_id, local_code, roster_source, active)
                    VALUES ($1, $2, $3, $4, 'csv_import', TRUE)
                    "#,
                )
                .bind(new_hh_id)
                .bind(member.community_id)
                .bind(area_id)
                .bind(&row.household_code)
                .execute(&mut *tx)
                .await?;
                imported_households += 1;

                let _hh_seq = append_scoped_change_tx(
                    &mut tx,
                    ScopedChangeLogEntry {
                        community_id: member.community_id,
                        mode: "operational",
                        entity_kind: "household",
                        entity_id: new_hh_id,
                        op: "upsert",
                        entity_version: Some(1),
                        scope_area_id: Some(area_id),
                        scope_operation_id: None,
                        scope_site_id: None,
                    },
                )
                .await?;
                new_hh_id
            };
            hh_cache.insert(hh_key, resolved);
            resolved
        };

        let resident_id = Uuid::new_v4();
        sqlx::query(
            r#"
            INSERT INTO residents (
                id, community_id, household_id, display_name, age_band, assessed_source, active
            )
            VALUES ($1, $2, $3, $4, $5, NULL, TRUE)
            "#,
        )
        .bind(resident_id)
        .bind(member.community_id)
        .bind(hh_id)
        .bind(&row.display_name)
        .bind(&row.age_band)
        .execute(&mut *tx)
        .await?;
        imported_residents += 1;

        let seq = append_scoped_change_tx(
            &mut tx,
            ScopedChangeLogEntry {
                community_id: member.community_id,
                mode: "operational",
                entity_kind: "resident",
                entity_id: resident_id,
                op: "upsert",
                entity_version: Some(1),
                scope_area_id: Some(area_id),
                scope_operation_id: None,
                scope_site_id: None,
            },
        )
        .await?;
        last_seq = Some(seq);
    }

    if let Some(idem_key) = idempotency_key {
        let mut sorted_areas: Vec<Uuid> = target_area_ids.into_iter().collect();
        sorted_areas.sort();
        let idem_record = CsvIdempotencyRecord {
            endpoint: "POST /api/v1/roster/import/commit".to_string(),
            membership_id: member.membership_id,
            payload_sha256: payload_hash,
            area_ids: sorted_areas,
            imported_households,
            imported_residents,
            skipped_duplicates: eval.duplicate_rows,
        };
        let reason_json = serde_json::to_string(&idem_record).map_err(|e| {
            AppError::Internal(sqlx::Error::Protocol(format!(
                "serialize csv idempotency: {e}"
            )))
        })?;
        sqlx::query(
            r#"
            INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
            VALUES ($1, $2, $3, 'roster.csv_import', 'csv_import_idempotency', $4, $5, 'applied')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(member.account_id)
        .bind(idem_key)
        .bind(reason_json)
        .execute(&mut *tx)
        .await?;
    } else {
        sqlx::query(
            r#"
            INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
            VALUES ($1, $2, $3, 'roster.csv_import', 'community', $2, $4, 'applied')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(member.account_id)
        .bind(format!(
            "imported_households={imported_households}; imported_residents={imported_residents}; skipped_duplicates={}",
            eval.duplicate_rows
        ))
        .execute(&mut *tx)
        .await?;
    }

    tx.commit().await?;
    if let Some(seq) = last_seq {
        state.notify_invalidate(member.community_id, "operational", seq, "resident", None);
    }

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            CsvImportCommitDto {
                imported_households,
                imported_residents,
                skipped_duplicates: eval.duplicate_rows,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

fn suppress_small_cell(
    value: i64,
    threshold: i64,
    field_name: &str,
    suppressed_fields: &mut Vec<String>,
) -> Option<i64> {
    if value > 0 && value < threshold {
        suppressed_fields.push(field_name.to_string());
        None
    } else {
        Some(value)
    }
}

fn format_csv_cell(val: Option<i64>, threshold: i64) -> String {
    match val {
        Some(v) => v.to_string(),
        None => format!("<{threshold}"),
    }
}

fn sanitize_csv_text(s: &str) -> String {
    let trimmed_start = s.trim_start();
    let starts_formula =
        trimmed_start.starts_with(['=', '+', '-', '@']) || s.starts_with(['\t', '\r', '\n']);
    let safe = if starts_formula {
        format!("'{s}")
    } else {
        s.to_string()
    };
    let escaped = safe.replace('"', "\"\"");
    format!("\"{escaped}\"")
}

#[derive(Debug, sqlx::FromRow)]
struct RawAreaAggregateRow {
    area_id: Uuid,
    area_label: String,
    total_households: i64,
    total_residents: i64,
    elderly_count: i64,
    child_or_infant_count: i64,
    active_needs_count: i64,
    verified_needs_count: i64,
}

pub async fn export_aggregate_report(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<AggregateExportQuery>,
) -> Result<Response, AppError> {
    member.require_coordinator()?;

    let mode = query.mode.as_deref().unwrap_or("operational");
    if mode != "operational" {
        return Err(AppError::InvalidInput(
            "Ekspor agregat roster hanya didukung pada mode 'operational' (tabel roster tidak memisahkan mode drill)."
                .to_string(),
        ));
    }
    let threshold = query
        .min_cell_size
        .unwrap_or(DEFAULT_MIN_CELL_SIZE)
        .max(DEFAULT_MIN_CELL_SIZE);
    let format = query.format.as_deref().unwrap_or("json");
    if !matches!(format, "json" | "csv") {
        return Err(AppError::InvalidInput(
            "format harus 'json' atau 'csv'.".to_string(),
        ));
    }

    let area_filter: Option<Uuid> = if member.is_desa_coordinator() {
        None
    } else {
        let Some(rt_area) = member.area_id else {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Koordinator RT tanpa area tidak memiliki akses ekspor agregat.".to_string(),
            ));
        };
        Some(rt_area)
    };

    let raw_rows = sqlx::query_as::<_, RawAreaAggregateRow>(
        r#"
        SELECT
            a.id AS area_id,
            a.label AS area_label,
            COUNT(DISTINCT h.id)::bigint AS total_households,
            COUNT(DISTINCT r.id)::bigint AS total_residents,
            COUNT(DISTINCT r.id) FILTER (WHERE r.age_band = 'ELDERLY')::bigint AS elderly_count,
            COUNT(DISTINCT r.id) FILTER (WHERE r.age_band IN ('CHILD', 'INFANT'))::bigint AS child_or_infant_count,
            COUNT(DISTINCT rn.id) FILTER (WHERE rn.state IN ('reported', 'verified', 'unknown'))::bigint AS active_needs_count,
            COUNT(DISTINCT rn.id) FILTER (WHERE rn.state = 'verified')::bigint AS verified_needs_count
        FROM areas a
        LEFT JOIN households h
            ON h.community_id = a.community_id AND h.area_id = a.id AND h.active = TRUE
        LEFT JOIN residents r
            ON r.community_id = h.community_id AND r.household_id = h.id AND r.active = TRUE
        LEFT JOIN resident_needs rn
            ON rn.community_id = r.community_id AND rn.resident_id = r.id
        WHERE a.community_id = $1
          AND a.active = TRUE
          AND ($2::uuid IS NULL OR a.id = $2)
        GROUP BY a.id, a.label
        ORDER BY a.label ASC
        "#,
    )
    .bind(member.community_id)
    .bind(area_filter)
    .fetch_all(&state.db)
    .await?;

    let areas: Vec<AreaAggregateRowDto> = raw_rows
        .into_iter()
        .map(|raw| {
            let mut suppressed = Vec::new();
            AreaAggregateRowDto {
                area_id: raw.area_id,
                area_label: raw.area_label,
                total_households: suppress_small_cell(
                    raw.total_households,
                    threshold,
                    "total_households",
                    &mut suppressed,
                ),
                total_residents: suppress_small_cell(
                    raw.total_residents,
                    threshold,
                    "total_residents",
                    &mut suppressed,
                ),
                elderly_count: suppress_small_cell(
                    raw.elderly_count,
                    threshold,
                    "elderly_count",
                    &mut suppressed,
                ),
                child_or_infant_count: suppress_small_cell(
                    raw.child_or_infant_count,
                    threshold,
                    "child_or_infant_count",
                    &mut suppressed,
                ),
                active_needs_count: suppress_small_cell(
                    raw.active_needs_count,
                    threshold,
                    "active_needs_count",
                    &mut suppressed,
                ),
                verified_needs_count: suppress_small_cell(
                    raw.verified_needs_count,
                    threshold,
                    "verified_needs_count",
                    &mut suppressed,
                ),
                suppressed_fields: suppressed,
            }
        })
        .collect();

    if format == "csv" {
        let mut out = String::from(
            "area_label,total_households,total_residents,elderly_count,child_or_infant_count,active_needs_count,verified_needs_count,compatibility_notice\n",
        );
        for row in &areas {
            out.push_str(&format!(
                "{},{},{},{},{},{},{},{}\n",
                sanitize_csv_text(&row.area_label),
                format_csv_cell(row.total_households, threshold),
                format_csv_cell(row.total_residents, threshold),
                format_csv_cell(row.elderly_count, threshold),
                format_csv_cell(row.child_or_infant_count, threshold),
                format_csv_cell(row.active_needs_count, threshold),
                format_csv_cell(row.verified_needs_count, threshold),
                sanitize_csv_text(AGGREGATE_COMPATIBILITY_NOTICE),
            ));
        }
        return Ok((
            StatusCode::OK,
            [(header::CONTENT_TYPE, "text/csv; charset=utf-8")],
            out,
        )
            .into_response());
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            AggregateExportDto {
                mode: mode.to_string(),
                suppression_threshold: threshold,
                compatibility_notice: AGGREGATE_COMPATIBILITY_NOTICE.to_string(),
                areas,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    )
        .into_response())
}
