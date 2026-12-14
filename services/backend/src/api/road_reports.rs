use axum::{
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode},
    Json,
};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use image::{codecs::jpeg::JpegEncoder, ImageFormat, ImageReader};
use serde::{Deserialize, Serialize};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::{
        cycles::{append_community_change_tx, format_utc, ChangeLogEntry},
        envelope::{wrap_response, ApiEnvelope},
        routing::VALID_TRAVEL_PROFILES,
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
    sync::canonical_hash_sha256,
};

const VALID_REPORT_CATEGORIES: &[&str] = &["CLOSED", "PARTIAL", "HAZARD", "OTHER"];
const VALID_DIRECTIONS: &[&str] = &["ONE_WAY", "TWO_WAY"];
const VALID_VERIFY_DECISIONS: &[&str] =
    &["CLOSED", "LIMITED", "UNKNOWN", "OPEN_REVIEWED", "REJECTED"];
const MAX_ROAD_PHOTO_BYTES: usize = 150 * 1024;
const REQUIRED_COMMUNITY_ENDORSEMENTS: i64 = 2;
const MAX_PHOTO_DATA_URL_LEN: usize = 950_000;

#[derive(Debug, Deserialize)]
pub struct CreateRoadReportRequest {
    pub mode: Option<String>,
    pub graph_version: i64,
    pub segment_id: Uuid,
    #[serde(default)]
    pub proposed_pin: Option<serde_json::Value>,
    pub category: String,
    pub direction: Option<String>,
    pub profile: Option<String>,
    pub observed_at: String,
    pub note: Option<String>,
    #[serde(default)]
    pub photo_base64: Option<String>,
    #[serde(default)]
    pub photo_data_url: Option<String>,
}

fn sanitize_road_photo(encoded: &str) -> Result<Vec<u8>, AppError> {
    let bad_photo = || AppError::InvalidInput("Pilih foto JPEG yang lebih kecil.".into());
    if encoded.len() > MAX_ROAD_PHOTO_BYTES.div_ceil(3) * 4 {
        return Err(bad_photo());
    }
    let bytes = STANDARD.decode(encoded).map_err(|_| bad_photo())?;
    if bytes.len() > MAX_ROAD_PHOTO_BYTES || !bytes.starts_with(&[0xff, 0xd8]) {
        return Err(bad_photo());
    }
    let read_jpeg = || ImageReader::with_format(std::io::Cursor::new(&bytes), ImageFormat::Jpeg);
    let (width, height) = read_jpeg().into_dimensions().map_err(|_| bad_photo())?;
    if width == 0 || height == 0 || width > 1280 || height > 1280 {
        return Err(bad_photo());
    }
    let pixels = read_jpeg().decode().map_err(|_| bad_photo())?.to_rgb8();
    let mut output = Vec::new();
    JpegEncoder::new_with_quality(&mut output, 65)
        .encode_image(&pixels)
        .map_err(|_| bad_photo())?;
    if output.len() > MAX_ROAD_PHOTO_BYTES {
        return Err(bad_photo());
    }
    Ok(output)
}

pub async fn get_road_report_photo(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(report_id): Path<Uuid>,
    Query(query): Query<ListRoadReportsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<serde_json::Value>>), AppError> {
    let mode = parse_mode(query.mode.as_deref())?;
    let photo: Vec<u8> = sqlx::query_scalar(
        "SELECT r.photo_jpeg FROM road_reports r JOIN routing_graphs g ON g.id = r.graph_id
         JOIN road_segments s ON s.id = r.segment_id
         JOIN road_nodes n1 ON n1.id = s.from_node_id JOIN road_nodes n2 ON n2.id = s.to_node_id
         LEFT JOIN sites a ON a.id = n1.site_id LEFT JOIN sites b ON b.id = n2.site_id
         WHERE r.id = $1 AND r.community_id = $2 AND r.mode = $3 AND g.published
           AND (n1.site_id IS NULL OR a.public_visible) AND (n2.site_id IS NULL OR b.public_visible)
           AND r.graph_version = g.graph_version AND r.state <> 'REJECTED' AND r.photo_jpeg IS NOT NULL",
    ).bind(report_id).bind(member.community_id).bind(mode).fetch_optional(&state.db).await?
        .ok_or(AppError::NotFound)?;
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            serde_json::json!({"photo_base64": STANDARD.encode(photo)}),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RoadReportDto {
    pub report_id: Uuid,
    pub graph_version: i64,
    pub segment_id: Uuid,
    pub category: String,
    pub direction: Option<String>,
    pub profile: Option<String>,
    pub observed_at: String,
    pub received_at: String,
    pub state: String,
    pub version: i64,
    pub note: Option<String>,
    pub photo_data_url: Option<String>,
    pub endorsement_count: i64,
    pub required_endorsements: i64,
    pub has_own_endorsement: bool,
    pub is_own_report: bool,
}

#[derive(Debug, Deserialize, Default)]
pub struct EndorseRoadReportRequest {
    pub mode: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EndorseRoadReportData {
    pub report: RoadReportDto,
    pub routing_revision: i64,
    pub restriction: Option<RoadRestrictionDto>,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListRoadReportsQuery {
    pub mode: Option<String>,
    pub state: Option<String>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CorroborateRoadReportRequest {
    pub mode: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct RoadReportCorroboration {
    pub corroboration_count: i64,
}

pub async fn corroborate_road_report(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(report_id): Path<Uuid>,
    Json(req): Json<CorroborateRoadReportRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<RoadReportCorroboration>>), AppError> {
    let mode = parse_mode(req.mode.as_deref())?;
    let mut tx = state.db.begin().await?;
    let report: Option<(Uuid, String)> = sqlx::query_as(
        "SELECT r.reporter_account_id, r.state FROM road_reports r
         JOIN routing_graphs g ON g.id = r.graph_id
         WHERE r.id = $1 AND r.community_id = $2 AND r.mode = $3 AND g.published
           AND r.graph_version = g.graph_version FOR UPDATE OF r",
    )
    .bind(report_id)
    .bind(member.community_id)
    .bind(mode)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((author, report_state)) = report else {
        return Err(AppError::NotFound);
    };
    if author == member.account_id {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Pelapor tidak bisa menguatkan laporannya sendiri.".to_string(),
        ));
    }
    if report_state != "PENDING" {
        let replay: bool = sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM road_report_corroborations WHERE report_id = $1 AND account_id = $2)")
            .bind(report_id).bind(member.account_id).fetch_one(&mut *tx).await?;
        if !replay {
            return Err(AppError::Conflict(
                "ROAD_REPORT_ALREADY_REVIEWED",
                "Petugas sudah meninjau laporan ini.".to_string(),
            ));
        }
    }
    sqlx::query(
        "INSERT INTO road_report_corroborations (report_id, account_id) VALUES ($1, $2)
         ON CONFLICT DO NOTHING",
    )
    .bind(report_id)
    .bind(member.account_id)
    .execute(&mut *tx)
    .await?;
    let corroboration_count =
        sqlx::query_scalar("SELECT COUNT(*) FROM road_report_corroborations WHERE report_id = $1")
            .bind(report_id)
            .fetch_one(&mut *tx)
            .await?;
    tx.commit().await?;
    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RoadReportCorroboration {
                corroboration_count,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, Serialize)]
pub struct RoadReportsPageData {
    pub items: Vec<RoadReportDto>,
    pub next_cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct VerifyRoadReportRequest {
    pub decision: String,
    pub expected_version: i64,
    pub expected_routing_revision: i64,
    pub reason: String,
    pub review_due: Option<String>,
    pub source_ref: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RoadRestrictionDto {
    pub restriction_id: Uuid,
    pub segment_id: Uuid,
    pub direction: Option<String>,
    pub profile: Option<String>,
    pub state: String,
    pub effective_from: String,
    pub review_due: Option<String>,
    pub version: i64,
    pub reason: String,
    pub source_ref: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerifyRoadReportData {
    pub report_id: Uuid,
    pub report_state: String,
    pub report_version: i64,
    pub routing_revision: i64,
    pub restriction: Option<RoadRestrictionDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct RoadReportRow {
    id: Uuid,
    graph_id: Uuid,
    mode: String,
    graph_version: i64,
    segment_id: Uuid,
    reporter_account_id: Uuid,
    request_hash: Vec<u8>,
    category: String,
    direction: Option<String>,
    profile: Option<String>,
    observed_at: OffsetDateTime,
    received_at: OffsetDateTime,
    state: String,
    version: i64,
    note: Option<String>,
    photo_data_url: Option<String>,
    verify_idempotency_key: Option<Uuid>,
    verify_request_hash: Option<Vec<u8>>,
    verify_response_snapshot: Option<serde_json::Value>,
}

impl RoadReportRow {
    fn into_dto(
        self,
        viewer_account_id: Uuid,
        endorsement_count: i64,
        has_own_endorsement: bool,
    ) -> RoadReportDto {
        let is_own_report = self.reporter_account_id == viewer_account_id;
        RoadReportDto {
            report_id: self.id,
            graph_version: self.graph_version,
            segment_id: self.segment_id,
            category: self.category,
            direction: self.direction,
            profile: self.profile,
            observed_at: format_utc(self.observed_at),
            received_at: format_utc(self.received_at),
            state: self.state,
            version: self.version,
            note: self.note,
            photo_data_url: self.photo_data_url,
            endorsement_count,
            required_endorsements: REQUIRED_COMMUNITY_ENDORSEMENTS,
            has_own_endorsement,
            is_own_report,
        }
    }
}

async fn hydrate_road_report_dtos<'e, E: sqlx::PgExecutor<'e>>(
    exec: E,
    rows: Vec<RoadReportRow>,
    viewer_account_id: Uuid,
) -> Result<Vec<RoadReportDto>, AppError> {
    if rows.is_empty() {
        return Ok(Vec::new());
    }
    let ids: Vec<Uuid> = rows.iter().map(|r| r.id).collect();
    let stats: Vec<(Uuid, i64, bool)> = sqlx::query_as(
        r#"
        SELECT report_id,
               COUNT(*)::BIGINT AS total,
               COALESCE(BOOL_OR(account_id = $2), FALSE) AS has_own
        FROM road_report_endorsements
        WHERE report_id = ANY($1)
        GROUP BY report_id
        "#,
    )
    .bind(&ids)
    .bind(viewer_account_id)
    .fetch_all(exec)
    .await?;

    let mut stat_map = std::collections::HashMap::with_capacity(stats.len());
    for (id, total, has_own) in stats {
        stat_map.insert(id, (total, has_own));
    }

    Ok(rows
        .into_iter()
        .map(|row| {
            let (total, has_own) = stat_map.get(&row.id).copied().unwrap_or((0, false));
            row.into_dto(viewer_account_id, total, has_own)
        })
        .collect())
}

#[derive(Debug, sqlx::FromRow)]
struct RoadRestrictionRow {
    id: Uuid,
    segment_id: Uuid,
    direction: Option<String>,
    profile: Option<String>,
    state: String,
    effective_from: OffsetDateTime,
    review_due: Option<OffsetDateTime>,
    version: i64,
    reason: String,
    source_ref: Option<String>,
}

impl From<RoadRestrictionRow> for RoadRestrictionDto {
    fn from(r: RoadRestrictionRow) -> Self {
        Self {
            restriction_id: r.id,
            segment_id: r.segment_id,
            direction: r.direction,
            profile: r.profile,
            state: r.state,
            effective_from: format_utc(r.effective_from),
            review_due: r.review_due.map(format_utc),
            version: r.version,
            reason: r.reason,
            source_ref: r.source_ref,
        }
    }
}

fn parse_mode(raw: Option<&str>) -> Result<&'static str, AppError> {
    match raw.map(str::trim).filter(|s| !s.is_empty()) {
        None | Some("operational") => Ok("operational"),
        Some("drill") => Ok("drill"),
        _ => Err(AppError::InvalidInput(
            "mode harus 'operational' atau 'drill'.".to_string(),
        )),
    }
}

fn parse_required_idempotency_key(headers: &HeaderMap) -> Result<Uuid, AppError> {
    let raw = headers
        .get("idempotency-key")
        .and_then(|v| v.to_str().ok())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| {
            AppError::InvalidInput("Header Idempotency-Key (UUID) wajib diisi.".to_string())
        })?;
    Uuid::parse_str(raw).map_err(|_| {
        AppError::InvalidInput("Header Idempotency-Key harus berupa UUID valid.".to_string())
    })
}

fn parse_optional_idempotency_key(headers: &HeaderMap) -> Result<Option<Uuid>, AppError> {
    let Some(val) = headers.get("idempotency-key") else {
        return Ok(None);
    };
    let raw = val
        .to_str()
        .ok()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| {
            AppError::InvalidInput("Header Idempotency-Key harus berupa UUID valid.".to_string())
        })?;
    Uuid::parse_str(raw).map(Some).map_err(|_| {
        AppError::InvalidInput("Header Idempotency-Key harus berupa UUID valid.".to_string())
    })
}

fn compute_create_report_hash(
    mode: &str,
    req: &CreateRoadReportRequest,
    note_clean: Option<&str>,
    photo_clean: Option<&str>,
) -> [u8; 32] {
    let mut payload = serde_json::json!({
        "category": req.category,
        "direction": req.direction,
        "graph_version": req.graph_version,
        "mode": mode,
        "note": note_clean,
        "observed_at": req.observed_at.trim(),
        "photo_data_url": photo_clean,
        "profile": req.profile,
        "segment_id": req.segment_id,
    });
    if let Some(photo) = &req.photo_base64 {
        payload["photo_base64"] = serde_json::Value::String(photo.clone());
    }
    canonical_hash_sha256(payload.to_string().as_bytes())
}

fn validate_photo_data_url(raw: Option<&str>) -> Result<Option<String>, AppError> {
    let Some(trimmed) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(None);
    };
    if trimmed.len() > MAX_PHOTO_DATA_URL_LEN {
        return Err(AppError::InvalidInput(
            "Ukuran foto terlalu besar (maksimal 650 KB setelah dikompres).".to_string(),
        ));
    }
    let allowed = [
        "data:image/jpeg;base64,",
        "data:image/jpg;base64,",
        "data:image/png;base64,",
        "data:image/webp;base64,",
    ];
    if !allowed.iter().any(|prefix| trimmed.starts_with(prefix)) {
        return Err(AppError::InvalidInput(
            "Format foto harus JPEG, PNG, atau WebP.".to_string(),
        ));
    }
    Ok(Some(trimmed.to_string()))
}

fn compute_verify_hash(
    req: &VerifyRoadReportRequest,
    reason_clean: &str,
    source_ref_clean: Option<&str>,
) -> [u8; 32] {
    let payload = serde_json::json!({
        "decision": req.decision,
        "expected_routing_revision": req.expected_routing_revision,
        "expected_version": req.expected_version,
        "reason": reason_clean,
        "review_due": req.review_due.as_deref().map(str::trim),
        "source_ref": source_ref_clean,
    })
    .to_string();
    canonical_hash_sha256(payload.as_bytes())
}

/// Road-report verification is a community-wide authority. Only the desa coordinator
/// (`area_id IS NULL`) holds it implicitly; every other member needs an unscoped
/// `verify_road_report` grant. Area/site/operation-scoped grants fail closed because a
/// segment→area mapping does not exist yet — better to deny than to widen the scope.
async fn has_road_verify_authority<'e, E: sqlx::PgExecutor<'e>>(
    exec: E,
    member: &ActiveMember,
    mode: &str,
) -> Result<bool, AppError> {
    member
        .has_community_wide_capability_exec(exec, "verify_road_report", Some(mode))
        .await
}

pub async fn create_road_report(
    State(state): State<AppState>,
    member: ActiveMember,
    headers: HeaderMap,
    Json(req): Json<CreateRoadReportRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<RoadReportDto>>), AppError> {
    let idem_key = parse_required_idempotency_key(&headers)?;
    let mode = parse_mode(req.mode.as_deref())?;

    if req.graph_version < 1 {
        return Err(AppError::InvalidInput(
            "graph_version minimal 1.".to_string(),
        ));
    }
    if req.proposed_pin.is_some() {
        return Err(AppError::InvalidInput(
            "proposed_pin harus null; laporan kondisi jalan wajib mengacu pada segment_id koridor."
                .to_string(),
        ));
    }
    if !VALID_REPORT_CATEGORIES.contains(&req.category.as_str()) {
        return Err(AppError::InvalidInput(
            "category harus CLOSED, PARTIAL, HAZARD, atau OTHER.".to_string(),
        ));
    }
    if let Some(dir) = req.direction.as_deref() {
        if !VALID_DIRECTIONS.contains(&dir) {
            return Err(AppError::InvalidInput(
                "direction harus ONE_WAY atau TWO_WAY.".to_string(),
            ));
        }
    }
    if let Some(prof) = req.profile.as_deref() {
        if !VALID_TRAVEL_PROFILES.contains(&prof) {
            return Err(AppError::InvalidInput(
                "profile perjalanan tidak valid.".to_string(),
            ));
        }
    }

    let observed_at = OffsetDateTime::parse(req.observed_at.trim(), &Rfc3339)
        .map_err(|_| AppError::InvalidInput("observed_at harus berformat RFC3339.".to_string()))?;

    let note_clean = req
        .note
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);
    if note_clean
        .as_deref()
        .is_some_and(|n| n.chars().count() > 240)
    {
        return Err(AppError::InvalidInput(
            "note maksimal 240 karakter.".to_string(),
        ));
    }
    let photo_clean = validate_photo_data_url(req.photo_data_url.as_deref())?;

    let req_hash =
        compute_create_report_hash(mode, &req, note_clean.as_deref(), photo_clean.as_deref());
    let photo_jpeg = match req.photo_base64.clone() {
        Some(encoded) => Some(
            tokio::task::spawn_blocking(move || sanitize_road_photo(&encoded))
                .await
                .map_err(|_| AppError::InvalidInput("Foto belum dapat diproses.".into()))??,
        ),
        None => None,
    };

    let mut tx = state.db.begin().await?;

    // 1. Check idempotency key for this reporter + community
    let existing = sqlx::query_as::<_, RoadReportRow>(
        r#"
        SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
               direction, profile, observed_at, received_at, state, version, note, photo_data_url,
               verify_idempotency_key, verify_request_hash, verify_response_snapshot
        FROM road_reports
        WHERE community_id = $1
          AND reporter_account_id = $2
          AND idempotency_key = $3
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(idem_key)
    .fetch_optional(&mut *tx)
    .await?;

    if let Some(found) = existing {
        if found.request_hash.as_slice() == req_hash.as_slice() {
            let mut dtos =
                hydrate_road_report_dtos(&mut *tx, vec![found], member.account_id).await?;
            let dto = dtos.remove(0);
            tx.commit().await?;
            return Ok((
                StatusCode::OK,
                Json(wrap_response(
                    dto,
                    state.magma_mode,
                    Some(member.scope_epoch),
                )),
            ));
        }
        return Err(AppError::Conflict(
            "IDEMPOTENCY_KEY_REUSE",
            "Idempotency-Key sudah digunakan untuk payload laporan jalan yang berbeda.".to_string(),
        ));
    }

    // 2. Verify segment belongs to this community's routing graph for `mode`
    let graph_row: Option<(Uuid, i64)> = sqlx::query_as(
        r#"
        SELECT g.id, g.graph_version
        FROM routing_graphs g
        JOIN road_segments s ON s.graph_id = g.id
        WHERE g.community_id = $1
          AND g.mode = $2
          AND s.id = $3
        LIMIT 1
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(req.segment_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some((graph_id, current_graph_version)) = graph_row else {
        return Err(AppError::InvalidInput(
            "segment_id tidak ditemukan pada graph koridor komunitas untuk mode ini.".to_string(),
        ));
    };
    if req.graph_version > current_graph_version {
        return Err(AppError::InvalidInput(
            "graph_version laporan melebihi versi graph koridor saat ini.".to_string(),
        ));
    }

    let report_id = Uuid::new_v4();
    let insert_res = sqlx::query_as::<_, RoadReportRow>(
        r#"
        INSERT INTO road_reports (
            id, community_id, graph_id, mode, graph_version, segment_id,
            reporter_account_id, reporter_membership_id, idempotency_key, request_hash,
            category, direction, profile, observed_at, state, version, note, photo_jpeg, photo_data_url
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, 'PENDING', 1, $15, $16, $17)
        RETURNING id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
                  direction, profile, observed_at, received_at, state, version, note, photo_data_url,
                  verify_idempotency_key, verify_request_hash, verify_response_snapshot
        "#,
    )
    .bind(report_id)
    .bind(member.community_id)
    .bind(graph_id)
    .bind(mode)
    .bind(req.graph_version)
    .bind(req.segment_id)
    .bind(member.account_id)
    .bind(member.membership_id)
    .bind(idem_key)
    .bind(req_hash.as_slice())
    .bind(&req.category)
    .bind(&req.direction)
    .bind(&req.profile)
    .bind(observed_at)
    .bind(&note_clean)
    .bind(photo_jpeg)
    .bind(&photo_clean)
    .fetch_one(&mut *tx)
    .await;

    let inserted = match insert_res {
        Ok(row) => row,
        Err(sqlx::Error::Database(db_err)) if db_err.code().as_deref() == Some("23505") => {
            // Concurrent retry with same Idempotency-Key lost insert race: clean replay/409 lookup.
            drop(tx);
            let raced = sqlx::query_as::<_, RoadReportRow>(
                r#"
                SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
                       direction, profile, observed_at, received_at, state, version, note, photo_data_url,
                       verify_idempotency_key, verify_request_hash, verify_response_snapshot
                FROM road_reports
                WHERE community_id = $1
                  AND reporter_account_id = $2
                  AND idempotency_key = $3
                LIMIT 1
                "#,
            )
            .bind(member.community_id)
            .bind(member.account_id)
            .bind(idem_key)
            .fetch_optional(&state.db)
            .await?;

            if let Some(found) = raced {
                if found.request_hash.as_slice() == req_hash.as_slice() {
                    let mut dtos =
                        hydrate_road_report_dtos(&state.db, vec![found], member.account_id).await?;
                    return Ok((
                        StatusCode::OK,
                        Json(wrap_response(
                            dtos.remove(0),
                            state.magma_mode,
                            Some(member.scope_epoch),
                        )),
                    ));
                }
                return Err(AppError::Conflict(
                    "IDEMPOTENCY_KEY_REUSE",
                    "Idempotency-Key sudah digunakan untuk payload laporan jalan yang berbeda."
                        .to_string(),
                ));
            }
            return Err(AppError::Conflict(
                "IDEMPOTENCY_KEY_REUSE",
                "Idempotency-Key konflik saat pemrosesan konkuren.".to_string(),
            ));
        }
        Err(err) => return Err(AppError::from(err)),
    };

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'road_report.create', 'road_report', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(report_id)
    .bind(&req.category)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            inserted.into_dto(member.account_id, 0, false),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn list_road_reports(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListRoadReportsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<RoadReportsPageData>>), AppError> {
    let mode = parse_mode(query.mode.as_deref())?;
    if member.role == "resident" || !has_road_verify_authority(&state.db, &member, mode).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Antrean verifikasi laporan jalan hanya untuk petugas/koordinator berwenang."
                .to_string(),
        ));
    }
    if let Some(st) = query.state.as_deref() {
        if !matches!(st, "PENDING" | "VERIFIED" | "REJECTED") {
            return Err(AppError::InvalidInput(
                "state harus PENDING, VERIFIED, atau REJECTED.".to_string(),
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

    let rows = sqlx::query_as::<_, RoadReportRow>(
        r#"
        SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
               direction, profile, observed_at, received_at, state, version, note, photo_data_url,
               verify_idempotency_key, verify_request_hash, verify_response_snapshot
        FROM road_reports
        WHERE community_id = $1
          AND mode = $2
          AND ($3::TEXT IS NULL OR state = $3)
        ORDER BY received_at DESC, id DESC
        LIMIT $4 OFFSET $5
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(&query.state)
    .bind(limit + 1)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let has_more = rows.len() as i64 > limit;
    let sliced: Vec<RoadReportRow> = rows.into_iter().take(limit as usize).collect();
    let items = hydrate_road_report_dtos(&state.db, sliced, member.account_id).await?;
    let next_cursor = if has_more {
        Some((offset + limit).to_string())
    } else {
        None
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RoadReportsPageData { items, next_cursor },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

/// Community-wide visibility endpoint so citizens, volunteers, posko officers,
/// and RT coordinators can see unverified road closures and collectively endorse them.
pub async fn list_community_road_reports(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListRoadReportsQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<RoadReportsPageData>>), AppError> {
    let mode = parse_mode(query.mode.as_deref())?;
    if let Some(st) = query.state.as_deref() {
        if !matches!(st, "PENDING" | "VERIFIED" | "REJECTED") {
            return Err(AppError::InvalidInput(
                "state harus PENDING, VERIFIED, atau REJECTED.".to_string(),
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

    let rows = sqlx::query_as::<_, RoadReportRow>(
        r#"
        SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
               direction, profile, observed_at, received_at, state, version, note, photo_data_url,
               verify_idempotency_key, verify_request_hash, verify_response_snapshot
        FROM road_reports
        WHERE community_id = $1
          AND mode = $2
          AND ($3::TEXT IS NULL OR state = $3)
        ORDER BY received_at DESC, id DESC
        LIMIT $4 OFFSET $5
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(&query.state)
    .bind(limit + 1)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let has_more = rows.len() as i64 > limit;
    let sliced: Vec<RoadReportRow> = rows.into_iter().take(limit as usize).collect();
    let items = hydrate_road_report_dtos(&state.db, sliced, member.account_id).await?;
    let next_cursor = if has_more {
        Some((offset + limit).to_string())
    } else {
        None
    };

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            RoadReportsPageData { items, next_cursor },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

/// Collective road-report endorsement by citizens, volunteers, posko officers,
/// or RT coordinators. Reaching >= 2 independent accounts auto-verifies the report.
pub async fn endorse_road_report(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(report_id): Path<Uuid>,
    body: Option<Json<EndorseRoadReportRequest>>,
) -> Result<(StatusCode, Json<ApiEnvelope<EndorseRoadReportData>>), AppError> {
    if let Some(Json(req)) = body {
        if let Some(m) = req.mode.as_deref() {
            let _ = parse_mode(Some(m))?;
        }
    }

    let mut tx = state.db.begin().await?;

    let mut report = sqlx::query_as::<_, RoadReportRow>(
        r#"
        SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
               direction, profile, observed_at, received_at, state, version, note, photo_data_url,
               verify_idempotency_key, verify_request_hash, verify_response_snapshot
        FROM road_reports
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(report_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if report.reporter_account_id == member.account_id {
        return Err(AppError::Forbidden(
            "SELF_APPROVAL_FORBIDDEN",
            "Pelapor tidak diizinkan menyetujui laporannya sendiri.".to_string(),
        ));
    }

    if report.state == "REJECTED" {
        return Err(AppError::Conflict(
            "ROAD_REPORT_ALREADY_RESOLVED",
            "Laporan jalan ini sudah ditolak oleh koordinator.".to_string(),
        ));
    }

    let (current_graph_version, current_routing_revision): (i64, i64) = sqlx::query_as(
        "SELECT graph_version, routing_revision FROM routing_graphs WHERE id = $1 FOR UPDATE",
    )
    .bind(report.graph_id)
    .fetch_one(&mut *tx)
    .await?;

    let mut final_routing_revision = current_routing_revision;
    let mut restriction_dto: Option<RoadRestrictionDto> = None;
    let mut notify_seq: Option<(i64, String)> = None;

    if report.state == "PENDING" {
        let inserted = sqlx::query(
            r#"
            INSERT INTO road_report_endorsements (id, community_id, report_id, account_id)
            VALUES ($1, $2, $3, $4)
            ON CONFLICT (report_id, account_id) DO NOTHING
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(report.id)
        .bind(member.account_id)
        .execute(&mut *tx)
        .await?;

        let total_endorsements: i64 = sqlx::query_scalar(
            "SELECT COUNT(*)::BIGINT FROM road_report_endorsements WHERE report_id = $1",
        )
        .bind(report.id)
        .fetch_one(&mut *tx)
        .await?;

        let now = OffsetDateTime::now_utc();
        if inserted.rows_affected() > 0 && total_endorsements < REQUIRED_COMMUNITY_ENDORSEMENTS {
            report.version += 1;
            sqlx::query("UPDATE road_reports SET version = $2 WHERE id = $1")
                .bind(report.id)
                .bind(report.version)
                .execute(&mut *tx)
                .await?;
        }

        if total_endorsements >= REQUIRED_COMMUNITY_ENDORSEMENTS {
            if report.graph_version != current_graph_version {
                return Err(AppError::Conflict(
                    "GRAPH_VERSION_STALE",
                    "Laporan berasal dari versi peta jalan lama; buat laporan baru pada peta terbaru."
                        .to_string(),
                ));
            }

            let decision_state = if report.category == "CLOSED" {
                "CLOSED"
            } else {
                "LIMITED"
            };
            let reason_clean = format!(
                "Terverifikasi kolektif oleh {} persetujuan warga/relawan ({}).",
                total_endorsements, report.category
            );

            sqlx::query(
                r#"
                UPDATE road_restrictions
                SET active = FALSE
                WHERE graph_id = $1
                  AND segment_id = $2
                  AND direction IS NOT DISTINCT FROM $3
                  AND profile IS NOT DISTINCT FROM $4
                  AND active = TRUE
                "#,
            )
            .bind(report.graph_id)
            .bind(report.segment_id)
            .bind(&report.direction)
            .bind(&report.profile)
            .execute(&mut *tx)
            .await?;

            let restriction_id = Uuid::new_v4();
            let saved_restriction = sqlx::query_as::<_, RoadRestrictionRow>(
                r#"
                INSERT INTO road_restrictions (
                    id, community_id, graph_id, mode, segment_id, source_report_id,
                    direction, profile, state, effective_from, review_due, version,
                    reason, source_ref, actor_id, active
                )
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, NULL, 1, $11, 'CROWD_VERIFIED', $12, TRUE)
                RETURNING id, segment_id, direction, profile, state, effective_from, review_due,
                          version, reason, source_ref
                "#,
            )
            .bind(restriction_id)
            .bind(member.community_id)
            .bind(report.graph_id)
            .bind(&report.mode)
            .bind(report.segment_id)
            .bind(report.id)
            .bind(&report.direction)
            .bind(&report.profile)
            .bind(decision_state)
            .bind(now)
            .bind(&reason_clean)
            .bind(member.account_id)
            .fetch_one(&mut *tx)
            .await?;

            final_routing_revision = current_routing_revision + 1;
            sqlx::query(
                "UPDATE routing_graphs SET routing_revision = $2, updated_at = $3 WHERE id = $1",
            )
            .bind(report.graph_id)
            .bind(final_routing_revision)
            .bind(now)
            .execute(&mut *tx)
            .await?;

            report.state = "VERIFIED".to_string();
            report.version += 1;
            sqlx::query(
                r#"
                UPDATE road_reports
                SET state = 'VERIFIED',
                    version = $2,
                    verified_by = $3,
                    verified_at = $4,
                    verify_reason = $5
                WHERE id = $1
                "#,
            )
            .bind(report.id)
            .bind(report.version)
            .bind(member.account_id)
            .bind(now)
            .bind(&reason_clean)
            .execute(&mut *tx)
            .await?;

            let seq = append_community_change_tx(
                &mut tx,
                ChangeLogEntry {
                    community_id: member.community_id,
                    mode: &report.mode,
                    entity_kind: "road_restriction",
                    entity_id: restriction_id,
                    op: "upsert",
                    entity_version: Some(final_routing_revision),
                    scope_area_id: None,
                },
            )
            .await?;

            sqlx::query(
                r#"
                INSERT INTO inbox_items (
                    id, community_id, mode, kind, audience_role, audience_membership_id,
                    audience_area_id, ref_entity_kind, ref_entity_id, change_seq
                )
                VALUES ($1, $2, $3, 'road_restriction', NULL, NULL, NULL, 'road_restriction', $4, $5)
                "#,
            )
            .bind(Uuid::new_v4())
            .bind(member.community_id)
            .bind(&report.mode)
            .bind(restriction_id)
            .bind(seq)
            .execute(&mut *tx)
            .await?;

            sqlx::query(
                r#"
                INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
                VALUES ($1, $2, $3, 'road_report.endorse_verify', 'road_restriction', $4, $5, 'ok')
                "#,
            )
            .bind(Uuid::new_v4())
            .bind(member.community_id)
            .bind(member.account_id)
            .bind(restriction_id)
            .bind(&reason_clean)
            .execute(&mut *tx)
            .await?;

            restriction_dto = Some(RoadRestrictionDto::from(saved_restriction));
            notify_seq = Some((seq, report.mode.clone()));
        } else {
            sqlx::query(
                r#"
                INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
                VALUES ($1, $2, $3, 'road_report.endorse', 'road_report', $4, 'endorse', 'ok')
                "#,
            )
            .bind(Uuid::new_v4())
            .bind(member.community_id)
            .bind(member.account_id)
            .bind(report.id)
            .execute(&mut *tx)
            .await?;
        }
    }

    let mut dtos = hydrate_road_report_dtos(&mut *tx, vec![report], member.account_id).await?;
    let report_dto = dtos.remove(0);
    tx.commit().await?;

    if let Some((seq, mode_name)) = notify_seq {
        state.notify_invalidate(
            member.community_id,
            &mode_name,
            seq,
            "road_restriction",
            None,
        );
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            EndorseRoadReportData {
                report: report_dto,
                routing_revision: final_routing_revision,
                restriction: restriction_dto,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn verify_road_report(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(report_id): Path<Uuid>,
    headers: HeaderMap,
    Json(req): Json<VerifyRoadReportRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<VerifyRoadReportData>>), AppError> {
    let verify_idem_key = parse_optional_idempotency_key(&headers)?;

    if !VALID_VERIFY_DECISIONS.contains(&req.decision.as_str()) {
        return Err(AppError::InvalidInput(
            "decision harus CLOSED, LIMITED, UNKNOWN, OPEN_REVIEWED, atau REJECTED.".to_string(),
        ));
    }
    if req.expected_version < 1 || req.expected_routing_revision < 1 {
        return Err(AppError::InvalidInput(
            "expected_version dan expected_routing_revision minimal 1.".to_string(),
        ));
    }
    let reason_clean = req.reason.trim();
    if reason_clean.is_empty() || reason_clean.chars().count() > 240 {
        return Err(AppError::InvalidInput(
            "reason wajib diisi (1-240 karakter).".to_string(),
        ));
    }
    let source_ref_clean = req
        .source_ref
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);
    if source_ref_clean
        .as_deref()
        .is_some_and(|s| s.chars().count() > 120)
    {
        return Err(AppError::InvalidInput(
            "source_ref maksimal 120 karakter.".to_string(),
        ));
    }
    let review_due = match req
        .review_due
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(raw) => Some(OffsetDateTime::parse(raw, &Rfc3339).map_err(|_| {
            AppError::InvalidInput("review_due harus berformat RFC3339.".to_string())
        })?),
        None => None,
    };
    if req.decision == "OPEN_REVIEWED" && review_due.is_none() {
        return Err(AppError::InvalidInput(
            "review_due wajib diisi untuk keputusan OPEN_REVIEWED agar status tidak bersih selamanya."
                .to_string(),
        ));
    }

    let verify_req_hash = compute_verify_hash(&req, reason_clean, source_ref_clean.as_deref());

    let mut tx = state.db.begin().await?;

    // Lock report row FOR UPDATE
    let report = sqlx::query_as::<_, RoadReportRow>(
        r#"
        SELECT id, graph_id, mode, graph_version, segment_id, reporter_account_id, request_hash, category,
               direction, profile, observed_at, received_at, state, version, note, photo_data_url,
               verify_idempotency_key, verify_request_hash, verify_response_snapshot
        FROM road_reports
        WHERE id = $1 AND community_id = $2
        FOR UPDATE
        "#,
    )
    .bind(report_id)
    .bind(member.community_id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if !has_road_verify_authority(&mut *tx, &member, &report.mode).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator atau petugas dengan grant verify_road_report yang dapat memverifikasi laporan jalan."
                .to_string(),
        ));
    }

    // P0 rule (ROUTING_LIFECYCLE_CONTRACT.md §4): reporters must never approve/verify their own report.
    if report.reporter_account_id == member.account_id {
        return Err(AppError::Forbidden(
            "SELF_APPROVAL_FORBIDDEN",
            "Pelapor tidak diizinkan memverifikasi atau menyetujui laporannya sendiri.".to_string(),
        ));
    }

    // Idempotent retry check if optional Idempotency-Key header was supplied
    if let Some(idem) = verify_idem_key {
        if report.verify_idempotency_key == Some(idem) {
            if report.verify_request_hash.as_deref() == Some(verify_req_hash.as_slice()) {
                if let Some(snap) = report.verify_response_snapshot {
                    let data: VerifyRoadReportData =
                        serde_json::from_value(snap).map_err(|_| {
                            AppError::ServiceUnavailable(
                                "Gagal membaca snapshot verifikasi.".into(),
                            )
                        })?;
                    tx.commit().await?;
                    return Ok((
                        StatusCode::OK,
                        Json(wrap_response(
                            data,
                            state.magma_mode,
                            Some(member.scope_epoch),
                        )),
                    ));
                }
            }
            return Err(AppError::Conflict(
                "IDEMPOTENCY_KEY_REUSE",
                "Idempotency-Key verifikasi sudah dipakai dengan payload berbeda.".to_string(),
            ));
        }
    }

    // Lock parent routing graph row FOR UPDATE
    let (current_graph_version, current_routing_revision): (i64, i64) = sqlx::query_as(
        "SELECT graph_version, routing_revision FROM routing_graphs WHERE id = $1 FOR UPDATE",
    )
    .bind(report.graph_id)
    .fetch_one(&mut *tx)
    .await?;

    // Distinct CAS conflict codes per OpenAPI v0.6 contract
    if report.version != req.expected_version || report.state != "PENDING" {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Versi laporan jalan telah berubah atau laporan sudah diproses.".to_string(),
        ));
    }
    if current_routing_revision != req.expected_routing_revision {
        return Err(AppError::Conflict(
            "ROUTING_REVISION_STALE",
            "Revisi kondisi jalan (routing_revision) telah berubah; muat ulang sebelum verifikasi."
                .to_string(),
        ));
    }
    if req.decision != "REJECTED" && report.graph_version != current_graph_version {
        return Err(AppError::Conflict(
            "GRAPH_VERSION_STALE",
            "Laporan dibuat pada versi graph koridor lama; lakukan revalidasi segmen pada graph_version terbaru sebelum menerapkan pembatasan jalan."
                .to_string(),
        ));
    }

    let now = OffsetDateTime::now_utc();
    let new_report_version = report.version + 1;

    if req.decision == "REJECTED" {
        let result_data = VerifyRoadReportData {
            report_id: report.id,
            report_state: "REJECTED".to_string(),
            report_version: new_report_version,
            routing_revision: current_routing_revision,
            restriction: None,
        };
        let snapshot_val = serde_json::to_value(&result_data).map_err(|_| {
            AppError::ServiceUnavailable("Gagal serialisasi snapshot verifikasi.".into())
        })?;

        sqlx::query(
            r#"
            UPDATE road_reports
            SET state = 'REJECTED',
                version = $2,
                verified_by = $3,
                verified_at = $4,
                verify_reason = $5,
                verify_idempotency_key = COALESCE($6, verify_idempotency_key),
                verify_request_hash = COALESCE($7, verify_request_hash),
                verify_response_snapshot = $8
            WHERE id = $1
            "#,
        )
        .bind(report.id)
        .bind(new_report_version)
        .bind(member.account_id)
        .bind(now)
        .bind(reason_clean)
        .bind(verify_idem_key)
        .bind(verify_idem_key.map(|_| verify_req_hash.as_slice()))
        .bind(&snapshot_val)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            r#"
            INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
            VALUES ($1, $2, $3, 'road_report.reject', 'road_report', $4, $5, 'ok')
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(member.community_id)
        .bind(member.account_id)
        .bind(report.id)
        .bind(reason_clean)
        .execute(&mut *tx)
        .await?;

        tx.commit().await?;
        return Ok((
            StatusCode::OK,
            Json(wrap_response(
                result_data,
                state.magma_mode,
                Some(member.scope_epoch),
            )),
        ));
    }

    // Verified restriction path: atomic restriction update + routing_revision bump + change_feed + durable inbox + audit
    sqlx::query(
        r#"
        UPDATE road_restrictions
        SET active = FALSE
        WHERE graph_id = $1
          AND segment_id = $2
          AND direction IS NOT DISTINCT FROM $3
          AND profile IS NOT DISTINCT FROM $4
          AND active = TRUE
        "#,
    )
    .bind(report.graph_id)
    .bind(report.segment_id)
    .bind(&report.direction)
    .bind(&report.profile)
    .execute(&mut *tx)
    .await?;

    let restriction_id = Uuid::new_v4();
    let saved_restriction = sqlx::query_as::<_, RoadRestrictionRow>(
        r#"
        INSERT INTO road_restrictions (
            id, community_id, graph_id, mode, segment_id, source_report_id,
            direction, profile, state, effective_from, review_due, version,
            reason, source_ref, actor_id, active
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 1, $12, $13, $14, TRUE)
        RETURNING id, segment_id, direction, profile, state, effective_from, review_due,
                  version, reason, source_ref
        "#,
    )
    .bind(restriction_id)
    .bind(member.community_id)
    .bind(report.graph_id)
    .bind(&report.mode)
    .bind(report.segment_id)
    .bind(report.id)
    .bind(&report.direction)
    .bind(&report.profile)
    .bind(&req.decision)
    .bind(now)
    .bind(review_due)
    .bind(reason_clean)
    .bind(&source_ref_clean)
    .bind(member.account_id)
    .fetch_one(&mut *tx)
    .await?;

    let new_routing_revision = current_routing_revision + 1;
    sqlx::query("UPDATE routing_graphs SET routing_revision = $2, updated_at = $3 WHERE id = $1")
        .bind(report.graph_id)
        .bind(new_routing_revision)
        .bind(now)
        .execute(&mut *tx)
        .await?;

    let result_data = VerifyRoadReportData {
        report_id: report.id,
        report_state: "VERIFIED".to_string(),
        report_version: new_report_version,
        routing_revision: new_routing_revision,
        restriction: Some(RoadRestrictionDto::from(saved_restriction)),
    };
    let snapshot_val = serde_json::to_value(&result_data).map_err(|_| {
        AppError::ServiceUnavailable("Gagal serialisasi snapshot verifikasi.".into())
    })?;

    sqlx::query(
        r#"
        UPDATE road_reports
        SET state = 'VERIFIED',
            version = $2,
            verified_by = $3,
            verified_at = $4,
            verify_reason = $5,
            verify_idempotency_key = COALESCE($6, verify_idempotency_key),
            verify_request_hash = COALESCE($7, verify_request_hash),
            verify_response_snapshot = $8
        WHERE id = $1
        "#,
    )
    .bind(report.id)
    .bind(new_report_version)
    .bind(member.account_id)
    .bind(now)
    .bind(reason_clean)
    .bind(verify_idem_key)
    .bind(verify_idem_key.map(|_| verify_req_hash.as_slice()))
    .bind(&snapshot_val)
    .execute(&mut *tx)
    .await?;

    let seq = append_community_change_tx(
        &mut tx,
        ChangeLogEntry {
            community_id: member.community_id,
            mode: &report.mode,
            entity_kind: "road_restriction",
            entity_id: restriction_id,
            op: "upsert",
            entity_version: Some(new_routing_revision),
            scope_area_id: None,
        },
    )
    .await?;

    // Durable inbox notification for community-wide route invalidation awareness
    sqlx::query(
        r#"
        INSERT INTO inbox_items (
            id, community_id, mode, kind, audience_role, audience_membership_id,
            audience_area_id, ref_entity_kind, ref_entity_id, change_seq
        )
        VALUES ($1, $2, $3, 'road_restriction', NULL, NULL, NULL, 'road_restriction', $4, $5)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(&report.mode)
    .bind(restriction_id)
    .bind(seq)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'road_report.verify', 'road_restriction', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(restriction_id)
    .bind(reason_clean)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    // Publish zero-PII SSE invalidation hint for connected foreground clients
    state.notify_invalidate(
        member.community_id,
        &report.mode,
        seq,
        "road_restriction",
        None,
    );

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            result_data,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
