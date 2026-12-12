use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, Transaction};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{append_scoped_change_tx, format_utc, parse_cycle_mode, ScopedChangeLogEntry},
        envelope::{wrap_response, ApiEnvelope},
        public::{DataEnvelope, EnvelopeMeta},
        scope::can_read_site,
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

const VALID_SITE_KINDS: &[&str] = &["SHELTER", "ASSEMBLY", "HEALTH", "COORDINATION"];
const VALID_SITE_STATES: &[&str] = &["unknown", "open", "limited", "closed"];

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SiteFacilitiesDto {
    pub accessible: Option<bool>,
    pub water: Option<bool>,
    pub toilet: Option<bool>,
    pub health_post: Option<bool>,
}

#[derive(Debug, Serialize)]
pub struct PublicSiteDto {
    pub id: Uuid,
    pub kind: String,
    pub label: String,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: bool,
    pub state: String,
    pub capacity: Option<i32>,
    pub facilities: SiteFacilitiesDto,
    pub source: String,
    pub reviewed_at: Option<String>,
    pub version: i64,
    pub mode: &'static str,
}

#[derive(Debug, Serialize)]
pub struct SiteDto {
    pub id: Uuid,
    pub community_id: Uuid,
    pub kind: String,
    pub label: String,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: bool,
    pub state: String,
    pub capacity: Option<i32>,
    pub public_visible: bool,
    pub facilities: SiteFacilitiesDto,
    pub source: String,
    pub reviewed_at: Option<String>,
    pub version: i64,
    pub created_at: String,
    pub active_stays_warning: i64,
}

#[derive(Debug, Serialize)]
pub struct SiteOccupancyDto {
    pub site_id: Uuid,
    pub label: String,
    pub kind: String,
    pub state: String,
    pub mode: String,
    pub capacity: Option<i32>,
    pub verified_occupancy: i64,
    pub disputed_occupancy: i64,
    pub unlisted_visitors_count: i64,
    pub historical_arrivals_count: i64,
    pub as_of: String,
    pub reviewed_at: Option<String>,
    pub source: String,
}

#[derive(Debug, Deserialize, Default)]
pub struct ListSitesQuery {
    pub mode: Option<String>,
    pub kind: Option<String>,
    pub state: Option<String>,
    pub public_visible: Option<bool>,
    pub limit: Option<i64>,
}

#[derive(Debug, Deserialize, Default)]
pub struct OccupancyQuery {
    pub mode: Option<String>,
    pub operation_id: Option<Uuid>,
}

#[derive(Debug, Deserialize)]
pub struct CreateSiteRequest {
    pub kind: String,
    pub label: String,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: Option<bool>,
    pub state: Option<String>,
    pub capacity: Option<i32>,
    pub public_visible: Option<bool>,
    pub source: Option<String>,
    pub facilities: Option<SiteFacilitiesDto>,
}

#[derive(Debug, Deserialize)]
pub struct PatchSiteRequest {
    pub expected_version: i64,
    pub state: Option<String>,
    pub capacity: Option<i32>,
    pub clear_capacity: Option<bool>,
    pub public_visible: Option<bool>,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: Option<bool>,
    pub source: Option<String>,
    pub facilities: Option<SiteFacilitiesDto>,
}

#[derive(Debug, sqlx::FromRow)]
struct SiteJoinRow {
    id: Uuid,
    community_id: Uuid,
    kind: String,
    label: String,
    latitude: Option<f64>,
    longitude: Option<f64>,
    coords_verified: bool,
    state: String,
    capacity: Option<i32>,
    public_visible: bool,
    source: String,
    reviewed_at: Option<OffsetDateTime>,
    version: i64,
    created_at: OffsetDateTime,
    accessible: Option<bool>,
    water: Option<bool>,
    toilet: Option<bool>,
    health_post: Option<bool>,
}

impl SiteJoinRow {
    fn to_dto(&self, active_stays_warning: i64) -> SiteDto {
        SiteDto {
            id: self.id,
            community_id: self.community_id,
            kind: self.kind.clone(),
            label: self.label.clone(),
            latitude: self.latitude,
            longitude: self.longitude,
            coords_verified: self.coords_verified,
            state: self.state.clone(),
            capacity: self.capacity,
            public_visible: self.public_visible,
            facilities: SiteFacilitiesDto {
                accessible: self.accessible,
                water: self.water,
                toilet: self.toilet,
                health_post: self.health_post,
            },
            source: self.source.clone(),
            reviewed_at: self.reviewed_at.map(format_utc),
            version: self.version,
            created_at: format_utc(self.created_at),
            active_stays_warning,
        }
    }
}

fn validate_coords_pair(
    lat: Option<f64>,
    lon: Option<f64>,
    requested_verified: Option<bool>,
) -> Result<(Option<f64>, Option<f64>, bool), AppError> {
    match (lat, lon) {
        (None, None) => Ok((None, None, false)),
        (Some(la), Some(lo)) => {
            if !la.is_finite()
                || !lo.is_finite()
                || !(-90.0..=90.0).contains(&la)
                || !(-180.0..=180.0).contains(&lo)
            {
                return Err(AppError::InvalidInput(
                    "Koordinat latitude [-90,90] atau longitude [-180,180] tidak valid."
                        .to_string(),
                ));
            }
            Ok((Some(la), Some(lo), requested_verified.unwrap_or(true)))
        }
        _ => Err(AppError::InvalidInput(
            "latitude dan longitude harus diisi bersamaan atau keduanya null.".to_string(),
        )),
    }
}

async fn has_manage_sites_authority(
    tx: &mut Transaction<'_, Postgres>,
    member: &ActiveMember,
    site_id: Option<Uuid>,
) -> Result<bool, AppError> {
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    member
        .has_scoped_capability_exec(
            &mut **tx,
            "manage_sites",
            Some("operational"),
            member.area_id,
            site_id,
            None,
        )
        .await
}

async fn has_site_read_authority(
    state: &AppState,
    member: &ActiveMember,
    mode: &str,
    site_id: Uuid,
) -> Result<bool, AppError> {
    can_read_site(&state.db, member, mode, site_id, true).await
}

async fn load_site_row(
    tx: &mut Transaction<'_, Postgres>,
    community_id: Uuid,
    site_id: Uuid,
) -> Result<Option<SiteJoinRow>, AppError> {
    let row = sqlx::query_as::<_, SiteJoinRow>(
        r#"
        SELECT s.id, s.community_id, s.kind, s.label, s.latitude, s.longitude,
               s.coords_verified, s.state, s.capacity, s.public_visible, s.source,
               s.reviewed_at, s.version, s.created_at,
               sf.accessible, sf.water, sf.toilet, sf.health_post
        FROM sites s
        LEFT JOIN site_facilities sf ON sf.site_id = s.id
        WHERE s.community_id = $1 AND s.id = $2
        "#,
    )
    .bind(community_id)
    .bind(site_id)
    .fetch_optional(&mut **tx)
    .await?;
    Ok(row)
}

pub async fn list_public_sites(
    State(state): State<AppState>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicSiteDto>>>), AppError> {
    let rows = sqlx::query_as::<_, SiteJoinRow>(
        r#"
        SELECT s.id, s.community_id, s.kind, s.label, s.latitude, s.longitude,
               s.coords_verified, s.state, s.capacity, s.public_visible, s.source,
               s.reviewed_at, s.version, s.created_at,
               sf.accessible, sf.water, sf.toilet, sf.health_post
        FROM sites s
        LEFT JOIN site_facilities sf ON sf.site_id = s.id
        WHERE s.public_visible = TRUE
        ORDER BY s.label ASC, s.id ASC
        LIMIT 100
        "#,
    )
    .fetch_all(&state.db)
    .await?;

    let dtos: Vec<PublicSiteDto> = rows
        .into_iter()
        .map(|r| PublicSiteDto {
            id: r.id,
            kind: r.kind,
            label: r.label,
            latitude: r.latitude,
            longitude: r.longitude,
            coords_verified: r.coords_verified,
            state: r.state,
            capacity: r.capacity,
            facilities: SiteFacilitiesDto {
                accessible: r.accessible,
                water: r.water,
                toilet: r.toilet,
                health_post: r.health_post,
            },
            source: r.source,
            reviewed_at: r.reviewed_at.map(format_utc),
            version: r.version,
            mode: state.magma_mode.as_str(),
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: dtos,
            meta: EnvelopeMeta {
                request_id: Uuid::new_v4().to_string(),
                server_time: format_utc(OffsetDateTime::now_utc()),
                mode: state.magma_mode.as_str(),
            },
        }),
    ))
}

pub async fn list_sites(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<ListSitesQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<Vec<SiteDto>>>), AppError> {
    if member.role == "resident" {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Gunakan endpoint /api/v1/public/sites untuk daftar posko publik.".to_string(),
        ));
    }

    let mode = parse_cycle_mode(query.mode.as_deref())?;
    if let Some(k) = query.kind.as_deref() {
        if !VALID_SITE_KINDS.contains(&k) {
            return Err(AppError::InvalidInput(
                "kind posko tidak valid.".to_string(),
            ));
        }
    }
    if let Some(st) = query.state.as_deref() {
        if !VALID_SITE_STATES.contains(&st) {
            return Err(AppError::InvalidInput(
                "state posko tidak valid.".to_string(),
            ));
        }
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 100) as usize;
    let rows = sqlx::query_as::<_, SiteJoinRow>(
        r#"
        SELECT s.id, s.community_id, s.kind, s.label, s.latitude, s.longitude,
               s.coords_verified, s.state, s.capacity, s.public_visible, s.source,
               s.reviewed_at, s.version, s.created_at,
               sf.accessible, sf.water, sf.toilet, sf.health_post
        FROM sites s
        LEFT JOIN site_facilities sf ON sf.site_id = s.id
        WHERE s.community_id = $1
          AND ($2::TEXT IS NULL OR s.kind = $2)
          AND ($3::TEXT IS NULL OR s.state = $3)
          AND ($4::BOOL IS NULL OR s.public_visible = $4)
        ORDER BY s.label ASC, s.id ASC
        "#,
    )
    .bind(member.community_id)
    .bind(&query.kind)
    .bind(&query.state)
    .bind(query.public_visible)
    .fetch_all(&state.db)
    .await?;

    let mut out = Vec::with_capacity(rows.len().min(limit));
    for row in rows {
        if !can_read_site(&state.db, &member, mode, row.id, false).await? {
            continue;
        }
        // Separate active shelter stay count strictly by `mode` (operational vs drill).
        let active_stays: i64 = sqlx::query_scalar(
            r#"
            SELECT COUNT(*)::BIGINT
            FROM shelter_stays ss
            JOIN operations op
              ON op.community_id = ss.community_id AND op.id = ss.operation_id
            WHERE ss.community_id = $1
              AND ss.site_id = $2
              AND ss.checked_out_at IS NULL
              AND op.mode = $3
            "#,
        )
        .bind(member.community_id)
        .bind(row.id)
        .bind(mode)
        .fetch_one(&state.db)
        .await?;
        out.push(row.to_dto(active_stays));
        if out.len() >= limit {
            break;
        }
    }

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            out,
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn create_site(
    State(state): State<AppState>,
    member: ActiveMember,
    Json(req): Json<CreateSiteRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<SiteDto>>), AppError> {
    if !VALID_SITE_KINDS.contains(&req.kind.as_str()) {
        return Err(AppError::InvalidInput(
            "kind harus SHELTER, ASSEMBLY, HEALTH, atau COORDINATION.".to_string(),
        ));
    }
    let label = req.label.trim();
    if label.is_empty() || label.chars().count() > 120 {
        return Err(AppError::InvalidInput(
            "label posko wajib diisi (1-120 karakter).".to_string(),
        ));
    }
    let site_state = req.state.as_deref().unwrap_or("unknown");
    if !VALID_SITE_STATES.contains(&site_state) {
        return Err(AppError::InvalidInput(
            "state harus unknown, open, limited, atau closed.".to_string(),
        ));
    }
    if req.capacity.is_some_and(|c| c < 0) {
        return Err(AppError::InvalidInput(
            "capacity tidak boleh negatif (gunakan null jika tidak diketahui).".to_string(),
        ));
    }
    let (lat, lon, coords_verified) =
        validate_coords_pair(req.latitude, req.longitude, req.coords_verified)?;
    let source = req
        .source
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("coordinator_manual")
        .to_string();
    let facilities = req.facilities.unwrap_or_default();
    let public_visible = req.public_visible.unwrap_or(false);

    let mut tx = state.db.begin().await?;
    if !has_manage_sites_authority(&mut tx, &member, None).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa atau petugas dengan grant manage_sites yang dapat membuat posko."
                .to_string(),
        ));
    }

    let dup: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM sites WHERE community_id = $1 AND LOWER(label) = LOWER($2)",
    )
    .bind(member.community_id)
    .bind(label)
    .fetch_optional(&mut *tx)
    .await?;
    if dup.is_some() {
        return Err(AppError::Conflict(
            "DUPLICATE_SITE_LABEL",
            "Label posko sudah terdaftar di komunitas ini.".to_string(),
        ));
    }

    let site_id = Uuid::new_v4();
    let now = OffsetDateTime::now_utc();
    sqlx::query(
        r#"
        INSERT INTO sites (
            id, community_id, kind, label, latitude, longitude, coords_verified,
            state, capacity, public_visible, source, reviewed_at, version
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, 1)
        "#,
    )
    .bind(site_id)
    .bind(member.community_id)
    .bind(&req.kind)
    .bind(label)
    .bind(lat)
    .bind(lon)
    .bind(coords_verified)
    .bind(site_state)
    .bind(req.capacity)
    .bind(public_visible)
    .bind(&source)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO site_facilities (site_id, accessible, water, toilet, health_post, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6)
        "#,
    )
    .bind(site_id)
    .bind(facilities.accessible)
    .bind(facilities.water)
    .bind(facilities.toilet)
    .bind(facilities.health_post)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        r#"
        INSERT INTO site_status_history (id, site_id, state, capacity, actor_id, source, recorded_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(site_id)
    .bind(site_state)
    .bind(req.capacity)
    .bind(member.account_id)
    .bind(&source)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "site",
            entity_id: site_id,
            op: "upsert",
            entity_version: Some(1),
            scope_area_id: None,
            scope_operation_id: None,
            scope_site_id: Some(site_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'site.create', 'site', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(site_id)
    .bind(site_state)
    .execute(&mut *tx)
    .await?;

    let row = load_site_row(&mut tx, member.community_id, site_id)
        .await?
        .ok_or(AppError::NotFound)?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, "operational", seq, "site", None);

    Ok((
        StatusCode::CREATED,
        Json(wrap_response(
            row.to_dto(0),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

pub async fn patch_site(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(site_id): Path<Uuid>,
    Json(req): Json<PatchSiteRequest>,
) -> Result<(StatusCode, Json<ApiEnvelope<SiteDto>>), AppError> {
    if req.expected_version < 1 {
        return Err(AppError::InvalidInput(
            "expected_version minimal 1.".to_string(),
        ));
    }
    if let Some(st) = req.state.as_deref() {
        if !VALID_SITE_STATES.contains(&st) {
            return Err(AppError::InvalidInput(
                "state harus unknown, open, limited, atau closed.".to_string(),
            ));
        }
    }
    if req.capacity.is_some_and(|c| c < 0) {
        return Err(AppError::InvalidInput(
            "capacity tidak boleh negatif.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    if !has_manage_sites_authority(&mut tx, &member, Some(site_id)).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Hanya koordinator desa atau petugas dengan grant manage_sites pada posko ini yang berwenang."
                .to_string(),
        ));
    }

    let existing_version: Option<i64> = sqlx::query_scalar(
        "SELECT version FROM sites WHERE community_id = $1 AND id = $2 FOR UPDATE",
    )
    .bind(member.community_id)
    .bind(site_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(cur_version) = existing_version else {
        return Err(AppError::NotFound);
    };
    if cur_version != req.expected_version {
        return Err(AppError::Conflict(
            "VERSION_CONFLICT",
            "Versi data posko telah berubah; muat ulang sebelum memperbarui.".to_string(),
        ));
    }

    let current = load_site_row(&mut tx, member.community_id, site_id)
        .await?
        .ok_or(AppError::NotFound)?;

    let new_state = req.state.unwrap_or_else(|| current.state.clone());
    let new_capacity = if req.clear_capacity.unwrap_or(false) {
        None
    } else {
        req.capacity.or(current.capacity)
    };
    let new_public_visible = req.public_visible.unwrap_or(current.public_visible);
    let new_source = req
        .source
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .unwrap_or_else(|| current.source.clone());

    let (new_lat, new_lon, new_verified) = match (req.latitude, req.longitude) {
        (None, None) => (
            current.latitude,
            current.longitude,
            req.coords_verified.unwrap_or(current.coords_verified),
        ),
        (la, lo) => validate_coords_pair(la, lo, req.coords_verified)?,
    };

    let now = OffsetDateTime::now_utc();
    let new_version = cur_version + 1;

    sqlx::query(
        r#"
        UPDATE sites
        SET state = $2,
            capacity = $3,
            public_visible = $4,
            latitude = $5,
            longitude = $6,
            coords_verified = $7,
            source = $8,
            reviewed_at = $9,
            version = $10
        WHERE id = $1
        "#,
    )
    .bind(site_id)
    .bind(&new_state)
    .bind(new_capacity)
    .bind(new_public_visible)
    .bind(new_lat)
    .bind(new_lon)
    .bind(new_verified)
    .bind(&new_source)
    .bind(now)
    .bind(new_version)
    .execute(&mut *tx)
    .await?;

    if let Some(fac) = req.facilities {
        sqlx::query(
            r#"
            INSERT INTO site_facilities (site_id, accessible, water, toilet, health_post, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6)
            ON CONFLICT (site_id) DO UPDATE SET
                accessible = EXCLUDED.accessible,
                water = EXCLUDED.water,
                toilet = EXCLUDED.toilet,
                health_post = EXCLUDED.health_post,
                updated_at = EXCLUDED.updated_at
            "#,
        )
        .bind(site_id)
        .bind(fac.accessible)
        .bind(fac.water)
        .bind(fac.toilet)
        .bind(fac.health_post)
        .bind(now)
        .execute(&mut *tx)
        .await?;
    }

    sqlx::query(
        r#"
        INSERT INTO site_status_history (id, site_id, state, capacity, actor_id, source, recorded_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(site_id)
    .bind(&new_state)
    .bind(new_capacity)
    .bind(member.account_id)
    .bind(&new_source)
    .bind(now)
    .execute(&mut *tx)
    .await?;

    // Note: closing an occupied site never auto-relocates active shelter_stays; preserve operational warning count only.
    let active_stays: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM shelter_stays ss
        JOIN operations op
          ON op.community_id = ss.community_id AND op.id = ss.operation_id
        WHERE ss.community_id = $1
          AND ss.site_id = $2
          AND ss.checked_out_at IS NULL
          AND op.mode = 'operational'
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .fetch_one(&mut *tx)
    .await?;

    let seq = append_scoped_change_tx(
        &mut tx,
        ScopedChangeLogEntry {
            community_id: member.community_id,
            mode: "operational",
            entity_kind: "site",
            entity_id: site_id,
            op: "upsert",
            entity_version: Some(new_version),
            scope_area_id: None,
            scope_operation_id: None,
            scope_site_id: Some(site_id),
        },
    )
    .await?;

    sqlx::query(
        r#"
        INSERT INTO audit_records (id, community_id, actor_id, action, entity_kind, entity_id, reason, outcome)
        VALUES ($1, $2, $3, 'site.update', 'site', $4, $5, 'ok')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(member.community_id)
    .bind(member.account_id)
    .bind(site_id)
    .bind(&new_state)
    .execute(&mut *tx)
    .await?;

    let updated = load_site_row(&mut tx, member.community_id, site_id)
        .await?
        .ok_or(AppError::NotFound)?;

    tx.commit().await?;
    state.notify_invalidate(member.community_id, "operational", seq, "site", None);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            updated.to_dto(active_stays),
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}

#[derive(Debug, sqlx::FromRow)]
struct SiteOccupancyMetaRow {
    label: String,
    kind: String,
    state: String,
    capacity: Option<i32>,
    reviewed_at: Option<OffsetDateTime>,
    source: String,
}

pub async fn get_site_occupancy(
    State(state): State<AppState>,
    member: ActiveMember,
    Path(site_id): Path<Uuid>,
    Query(query): Query<OccupancyQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<SiteOccupancyDto>>), AppError> {
    let mode = parse_cycle_mode(query.mode.as_deref())?;
    if !has_site_read_authority(&state, &member, mode, site_id).await? {
        return Err(AppError::Forbidden(
            "FORBIDDEN",
            "Tidak berwenang melihat okupansi rinci posko ini.".to_string(),
        ));
    }

    let site_row = sqlx::query_as::<_, SiteOccupancyMetaRow>(
        "SELECT label, kind, state, capacity, reviewed_at, source FROM sites WHERE community_id = $1 AND id = $2",
    )
    .bind(member.community_id)
    .bind(site_id)
    .fetch_optional(&state.db)
    .await?;

    let Some(site_meta) = site_row else {
        return Err(AppError::NotFound);
    };

    // Active undisputed stays vs conflict-disputed stays (isolated per mode and optional operation_id)
    let (verified_occupancy, disputed_occupancy): (i64, i64) = sqlx::query_as(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE ss.checked_out_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE)::BIGINT,
            COUNT(*) FILTER (WHERE ss.checked_out_at IS NULL AND COALESCE(pos.conflict, FALSE) = TRUE)::BIGINT
        FROM shelter_stays ss
        JOIN operations op ON op.community_id = ss.community_id AND op.id = ss.operation_id
        LEFT JOIN person_operation_state pos
          ON pos.operation_id = ss.operation_id AND pos.resident_id = ss.resident_id
        WHERE ss.community_id = $1
          AND ss.site_id = $2
          AND op.mode = $3
          AND ($4::UUID IS NULL OR ss.operation_id = $4)
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(mode)
    .bind(query.operation_id)
    .fetch_one(&state.db)
    .await?;

    let historical_arrivals_count: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM shelter_stays ss
        JOIN operations op ON op.community_id = ss.community_id AND op.id = ss.operation_id
        WHERE ss.community_id = $1
          AND ss.site_id = $2
          AND op.mode = $3
          AND ($4::UUID IS NULL OR ss.operation_id = $4)
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(mode)
    .bind(query.operation_id)
    .fetch_one(&state.db)
    .await?;

    let unlisted_visitors_count: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM visitors v
        LEFT JOIN operations op ON op.community_id = v.community_id AND op.id = v.operation_id
        WHERE v.community_id = $1
          AND v.site_id = $2
          AND v.status = 'UNMATCHED'
          AND COALESCE(op.mode, 'operational') = $3
          AND ($4::UUID IS NULL OR v.operation_id = $4)
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(mode)
    .bind(query.operation_id)
    .fetch_one(&state.db)
    .await?;

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            SiteOccupancyDto {
                site_id,
                label: site_meta.label,
                kind: site_meta.kind,
                state: site_meta.state,
                mode: mode.to_string(),
                capacity: site_meta.capacity,
                verified_occupancy,
                disputed_occupancy,
                unlisted_visitors_count,
                historical_arrivals_count,
                as_of: format_utc(OffsetDateTime::now_utc()),
                reviewed_at: site_meta.reviewed_at.map(format_utc),
                source: site_meta.source,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
