use std::{
    cmp::Reverse,
    collections::{BinaryHeap, HashMap},
};

use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Postgres, Transaction};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{
    api::public::{DataEnvelope, EnvelopeMeta},
    app_state::AppState,
    config::MagmaMode,
    error::AppError,
};

pub const VALID_TRAVEL_PROFILES: &[&str] =
    &["WALK", "WHEELCHAIR", "MOTORCYCLE", "CAR", "EVAC_VEHICLE"];

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct GeoPointDto {
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, Clone, Serialize)]
pub struct RoadNodeDto {
    pub node_id: Uuid,
    pub label: String,
    pub kind: String,
    pub lat: f64,
    pub lon: f64,
    pub site_id: Option<Uuid>,
    pub manual_start_allowed: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct RoutingDestinationDto {
    pub site_id: Uuid,
    pub node_id: Uuid,
    pub label: String,
    pub kind: String,
    pub state: String,
    pub eligible: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct RoadSegmentDto {
    pub segment_id: Uuid,
    pub from_node_id: Uuid,
    pub to_node_id: Uuid,
    pub geometry: Vec<GeoPointDto>,
    pub length_m: i64,
    pub direction: String,
    pub travel_profiles: Vec<String>,
    /// Conservative aggregate across directions (`ONE_WAY`/`TWO_WAY`) and travel profiles for map display;
    /// `calculate_public_route` evaluates restriction directionality and profile per request.
    pub status: Option<String>,
    pub review_due: Option<String>,
    pub source_ref: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct PublicRoadsData {
    pub graph_version: i64,
    pub routing_revision: i64,
    pub as_of: String,
    pub source_ref: String,
    pub mode: String,
    pub data_mode: &'static str,
    pub nodes: Vec<RoadNodeDto>,
    pub destinations: Vec<RoutingDestinationDto>,
    pub segments: Vec<RoadSegmentDto>,
    pub observations: Vec<PublicRoadObservation>,
}

#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct PublicRoadObservation {
    pub report_id: Uuid,
    pub segment_id: Uuid,
    pub category: String,
    pub state: String,
    pub observed_at: String,
    pub corroboration_count: i64,
    pub has_photo: bool,
}

#[derive(Debug, Deserialize)]
pub struct PublicRoadsQuery {
    pub community: String,
    pub mode: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct RouteCalculateRequest {
    pub community: String,
    pub mode: Option<String>,
    pub graph_version: i64,
    pub routing_revision: i64,
    pub start_node_id: Uuid,
    pub destination_site_id: Uuid,
    pub profile: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct RouteCalculateData {
    pub status: &'static str,
    pub reason: Option<String>,
    pub edge_ids: Vec<Uuid>,
    pub geometry: Vec<GeoPointDto>,
    pub distance_m: Option<i64>,
    pub graph_version: i64,
    pub routing_revision: i64,
    pub computed_at: String,
    pub valid_until: Option<String>,
    pub source_ref: String,
    pub mode: String,
    pub data_mode: &'static str,
    pub is_safety_guarantee: bool,
}

#[derive(Debug, sqlx::FromRow)]
struct RoutingGraphRow {
    id: Uuid,
    mode: String,
    graph_version: i64,
    routing_revision: i64,
    source_ref: String,
    published: bool,
}

#[derive(Debug, sqlx::FromRow)]
struct RoadNodeRow {
    id: Uuid,
    label: String,
    kind: String,
    lat: f64,
    lon: f64,
    site_id: Option<Uuid>,
    manual_start_allowed: bool,
}

#[derive(Debug, sqlx::FromRow)]
struct DestinationSiteRow {
    site_id: Uuid,
    node_id: Uuid,
    label: String,
    kind: String,
    state: String,
}

#[derive(Debug, sqlx::FromRow)]
struct RoadSegmentRow {
    id: Uuid,
    from_node_id: Uuid,
    to_node_id: Uuid,
    geometry: serde_json::Value,
    length_m: i64,
    direction: String,
    travel_profiles: Vec<String>,
    source_ref: String,
}

#[derive(Debug, Clone, sqlx::FromRow)]
struct ActiveRestrictionRow {
    segment_id: Uuid,
    direction: Option<String>,
    profile: Option<String>,
    state: String,
    review_due: Option<OffsetDateTime>,
}

fn format_utc(dt: OffsetDateTime) -> String {
    dt.replace_nanosecond(0)
        .unwrap_or(dt)
        .format(&Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".to_string())
}

fn current_meta(mode: MagmaMode) -> EnvelopeMeta {
    EnvelopeMeta {
        request_id: Uuid::new_v4().to_string(),
        server_time: format_utc(OffsetDateTime::now_utc()),
        mode: mode.as_str(),
    }
}

/// Anonymous public endpoints serve the operational namespace only.
/// `ROUTING_LIFECYCLE_CONTRACT.md`: drill must go through an authenticated, scoped endpoint,
/// never through the unauthenticated public projection.
fn parse_public_mode(raw: Option<&str>) -> Result<&'static str, AppError> {
    match raw.map(str::trim).filter(|s| !s.is_empty()) {
        None | Some("operational") => Ok("operational"),
        Some("drill") => Err(AppError::InvalidInput(
            "mode 'drill' tidak tersedia pada endpoint publik; gunakan endpoint drill terautentikasi."
                .to_string(),
        )),
        _ => Err(AppError::InvalidInput(
            "mode harus 'operational' pada endpoint publik.".to_string(),
        )),
    }
}

async fn resolve_published_graph_tx(
    tx: &mut Transaction<'_, Postgres>,
    community: &str,
    mode: &str,
) -> Result<RoutingGraphRow, AppError> {
    let trimmed = community.trim();
    if trimmed.is_empty() || trimmed.len() > 64 {
        return Err(AppError::InvalidInput(
            "parameter community wajib diisi (1-64 karakter).".to_string(),
        ));
    }

    let slug = trimmed.to_ascii_lowercase();
    let parsed_uuid = Uuid::parse_str(trimmed).ok();

    let graph = sqlx::query_as::<_, RoutingGraphRow>(
        r#"
        SELECT g.id, g.mode, g.graph_version, g.routing_revision, g.source_ref, g.published
        FROM routing_graphs g
        JOIN communities c ON c.id = g.community_id
        WHERE g.mode = $1
          AND (
              g.community_slug = $2
              OR LOWER(c.label) = $2
              OR ($3::UUID IS NOT NULL AND g.community_id = $3)
          )
        LIMIT 1
        "#,
    )
    .bind(mode)
    .bind(&slug)
    .bind(parsed_uuid)
    .fetch_optional(&mut **tx)
    .await?
    .ok_or(AppError::NotFound)?;

    if !graph.published {
        return Err(AppError::ServiceUnavailable(
            "Graph koridor evakuasi belum dipublikasikan.".to_string(),
        ));
    }

    Ok(graph)
}

fn effective_restriction_state(
    restriction: &ActiveRestrictionRow,
    now: OffsetDateTime,
) -> &'static str {
    let expired = restriction.review_due.is_some_and(|due| due <= now);
    match restriction.state.as_str() {
        "CLOSED" => "CLOSED",
        "OPEN_REVIEWED" => {
            // `OPEN_REVIEWED` requires affirmative recent evidence: a missing `review_due`
            // has no freshness bound at all, so it degrades to UNKNOWN exactly like an
            // expired one (`ROUTING_LIFECYCLE_CONTRACT.md`).
            if expired || restriction.review_due.is_none() {
                "UNKNOWN"
            } else {
                "OPEN_REVIEWED"
            }
        }
        "UNKNOWN" => "UNKNOWN",
        "LIMITED" => {
            if expired {
                "UNKNOWN"
            } else {
                "LIMITED"
            }
        }
        _ => "UNKNOWN",
    }
}

fn restriction_applies_to_direction(restriction_dir: Option<&str>, is_reverse: bool) -> bool {
    match restriction_dir {
        // Explicit contract: NULL or TWO_WAY restricts both traversal directions;
        // ONE_WAY restricts only the canonical segment direction (from_node -> to_node).
        None | Some("TWO_WAY") => true,
        Some("ONE_WAY") => !is_reverse,
        _ => true,
    }
}

fn evaluate_edge_restrictions(
    restrictions: Option<&Vec<ActiveRestrictionRow>>,
    profile: &str,
    is_reverse: bool,
    now: OffsetDateTime,
) -> (bool, u8, Option<OffsetDateTime>) {
    let mut is_closed = false;
    let mut tier = 0u8;
    let mut earliest_due: Option<OffsetDateTime> = None;

    if let Some(list) = restrictions {
        for r in list {
            let profile_matches = r.profile.as_deref().is_none_or(|p| p == profile);
            if !profile_matches
                || !restriction_applies_to_direction(r.direction.as_deref(), is_reverse)
            {
                continue;
            }
            let eff = effective_restriction_state(r, now);
            match eff {
                "CLOSED" => {
                    is_closed = true;
                    break;
                }
                "UNKNOWN" => {
                    tier = tier.max(2);
                }
                "LIMITED" => {
                    tier = tier.max(1);
                }
                _ => {}
            }
            if let Some(due) = r.review_due {
                if due > now {
                    earliest_due = Some(match earliest_due {
                        Some(cur) if cur <= due => cur,
                        _ => due,
                    });
                }
            }
        }
    }

    (is_closed, tier, earliest_due)
}

fn restriction_severity_rank(state: &str) -> u8 {
    match state {
        "CLOSED" => 4,
        "UNKNOWN" => 3,
        "LIMITED" => 2,
        "OPEN_REVIEWED" => 1,
        _ => 0,
    }
}

/// Summarizes active restrictions for `/api/v1/public/roads` as a conservative aggregate across
/// all directions and travel profiles (severity order: `CLOSED` > `LIMITED` > `UNCONFIRMED` > `OPEN_REVIEWED`).
/// Unlike `calculate_public_route`, this overview intentionally reflects worst-case active status on the segment.
fn summarize_segment_restrictions(
    restrictions: &[ActiveRestrictionRow],
    now: OffsetDateTime,
) -> (Option<String>, Option<String>) {
    let mut best_state: Option<&'static str> = None;
    let mut best_rank = 0u8;
    let mut earliest_due: Option<OffsetDateTime> = None;

    for r in restrictions {
        let eff = effective_restriction_state(r, now);
        let rank = restriction_severity_rank(eff);
        if rank > best_rank {
            best_rank = rank;
            best_state = Some(eff);
        }
        if let Some(due) = r.review_due {
            earliest_due = Some(match earliest_due {
                Some(cur) if cur <= due => cur,
                _ => due,
            });
        }
    }

    (
        best_state.map(ToString::to_string),
        earliest_due.map(format_utc),
    )
}

pub async fn get_public_roads(
    State(state): State<AppState>,
    Query(query): Query<PublicRoadsQuery>,
) -> Result<(StatusCode, Json<DataEnvelope<PublicRoadsData>>), AppError> {
    let mode = parse_public_mode(query.mode.as_deref())?;
    let mut tx = state.db.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        .execute(&mut *tx)
        .await?;

    let graph = resolve_published_graph_tx(&mut tx, &query.community, mode).await?;
    let now = OffsetDateTime::now_utc();

    let node_rows = sqlx::query_as::<_, RoadNodeRow>(
        r#"
        SELECT n.id, n.label, n.kind, n.lat, n.lon,
               CASE WHEN s.public_visible IS TRUE THEN n.site_id ELSE NULL END AS site_id,
               n.manual_start_allowed
        FROM road_nodes n
        LEFT JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1
          AND (n.site_id IS NULL OR s.public_visible IS TRUE)
        ORDER BY n.label ASC, n.id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;
    let visible_node_ids: std::collections::HashSet<Uuid> =
        node_rows.iter().map(|n| n.id).collect();

    let dest_rows = sqlx::query_as::<_, DestinationSiteRow>(
        r#"
        SELECT s.id AS site_id, n.id AS node_id, s.label, s.kind, s.state
        FROM road_nodes n
        JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1 AND s.public_visible = TRUE
        ORDER BY s.label ASC, s.id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;

    let seg_rows = sqlx::query_as::<_, RoadSegmentRow>(
        r#"
        SELECT id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref
        FROM road_segments
        WHERE graph_id = $1
        ORDER BY id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;

    let restriction_rows = sqlx::query_as::<_, ActiveRestrictionRow>(
        r#"
        SELECT segment_id, direction, profile, state, review_due
        FROM road_restrictions
        WHERE graph_id = $1 AND active = TRUE
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;

    let visible_ids = visible_node_ids.iter().copied().collect::<Vec<_>>();
    let observations = sqlx::query_as::<_, PublicRoadObservation>(
        "SELECT r.id AS report_id, r.segment_id, r.category, r.state,
                to_char(r.observed_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') AS observed_at,
                (SELECT COUNT(*) FROM road_report_corroborations c WHERE c.report_id = r.id)
                  AS corroboration_count, r.photo_jpeg IS NOT NULL AS has_photo
         FROM road_reports r JOIN road_segments s ON s.id = r.segment_id
         WHERE r.graph_id = $1 AND r.graph_version = $2 AND r.mode = $3
           AND r.state IN ('PENDING', 'VERIFIED')
           AND s.from_node_id = ANY($4) AND s.to_node_id = ANY($4)
         ORDER BY r.received_at DESC, r.id DESC LIMIT 30",
    )
    .bind(graph.id)
    .bind(graph.graph_version)
    .bind(&graph.mode)
    .bind(&visible_ids)
    .fetch_all(&mut *tx)
    .await?;

    tx.commit().await?;

    let mut restrictions_by_seg: HashMap<Uuid, Vec<ActiveRestrictionRow>> = HashMap::new();
    for r in restriction_rows {
        restrictions_by_seg.entry(r.segment_id).or_default().push(r);
    }

    let nodes = node_rows
        .into_iter()
        .map(|n| RoadNodeDto {
            node_id: n.id,
            label: n.label,
            kind: n.kind,
            lat: n.lat,
            lon: n.lon,
            site_id: n.site_id,
            manual_start_allowed: n.manual_start_allowed,
        })
        .collect();

    let destinations = dest_rows
        .into_iter()
        .map(|d| {
            let eligible = matches!(d.state.as_str(), "open" | "limited");
            RoutingDestinationDto {
                site_id: d.site_id,
                node_id: d.node_id,
                label: d.label,
                kind: d.kind,
                state: d.state,
                eligible,
            }
        })
        .collect();

    let segments = seg_rows
        .into_iter()
        .filter(|s| {
            // A segment touching a hidden node would leak that site's location through its
            // geometry, so it must be dropped from the public projection entirely.
            visible_node_ids.contains(&s.from_node_id) && visible_node_ids.contains(&s.to_node_id)
        })
        .map(|s| {
            let geom: Vec<GeoPointDto> = serde_json::from_value(s.geometry).unwrap_or_default();
            let (status, review_due) = restrictions_by_seg
                .get(&s.id)
                .map(|list| summarize_segment_restrictions(list, now))
                .unwrap_or((None, None));
            RoadSegmentDto {
                segment_id: s.id,
                from_node_id: s.from_node_id,
                to_node_id: s.to_node_id,
                geometry: geom,
                length_m: s.length_m,
                direction: s.direction,
                travel_profiles: s.travel_profiles,
                status,
                review_due,
                source_ref: s.source_ref,
            }
        })
        .collect();

    let data = PublicRoadsData {
        graph_version: graph.graph_version,
        routing_revision: graph.routing_revision,
        as_of: format_utc(now),
        source_ref: graph.source_ref,
        mode: graph.mode,
        data_mode: state.magma_mode.as_str(),
        nodes,
        destinations,
        segments,
        observations,
    };

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data,
            meta: current_meta(state.magma_mode),
        }),
    ))
}

#[derive(Debug, Clone)]
struct DirectedEdge {
    segment_id: Uuid,
    to_node: Uuid,
    length_m: i64,
    geometry: Vec<GeoPointDto>,
    tier: u8, // 0 = clean/OPEN_REVIEWED, 1 = LIMITED, 2 = UNKNOWN (review required)
    review_due: Option<OffsetDateTime>,
}

fn empty_route_result(
    status: &'static str,
    reason: impl Into<String>,
    graph: &RoutingGraphRow,
    data_mode: &'static str,
    now: OffsetDateTime,
) -> RouteCalculateData {
    RouteCalculateData {
        status,
        reason: Some(reason.into()),
        edge_ids: Vec::new(),
        geometry: Vec::new(),
        distance_m: None,
        graph_version: graph.graph_version,
        routing_revision: graph.routing_revision,
        computed_at: format_utc(now),
        valid_until: None,
        source_ref: graph.source_ref.clone(),
        mode: graph.mode.clone(),
        data_mode,
        is_safety_guarantee: false,
    }
}

async fn check_latest_graph_linearization(
    pool: &PgPool,
    snapshot: &RoutingGraphRow,
) -> Result<Option<(i64, i64)>, AppError> {
    let latest: (i64, i64) =
        sqlx::query_as("SELECT graph_version, routing_revision FROM routing_graphs WHERE id = $1")
            .bind(snapshot.id)
            .fetch_one(pool)
            .await?;
    if latest.0 != snapshot.graph_version || latest.1 != snapshot.routing_revision {
        Ok(Some(latest))
    } else {
        Ok(None)
    }
}

pub async fn calculate_public_route(
    State(state): State<AppState>,
    Json(req): Json<RouteCalculateRequest>,
) -> Result<(StatusCode, Json<DataEnvelope<RouteCalculateData>>), AppError> {
    let mode = parse_public_mode(req.mode.as_deref())?;
    if req.graph_version < 1 || req.routing_revision < 1 {
        return Err(AppError::InvalidInput(
            "graph_version dan routing_revision minimal 1.".to_string(),
        ));
    }
    if !VALID_TRAVEL_PROFILES.contains(&req.profile.as_str()) {
        return Err(AppError::InvalidInput(
            "profile perjalanan tidak valid.".to_string(),
        ));
    }

    let mut tx = state.db.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        .execute(&mut *tx)
        .await?;

    let graph = resolve_published_graph_tx(&mut tx, &req.community, mode).await?;
    let now = OffsetDateTime::now_utc();
    let data_mode = state.magma_mode.as_str();

    // 1. Stale graph / revision check -> HTTP 200 STALE_GRAPH (never 409)
    if req.graph_version != graph.graph_version || req.routing_revision != graph.routing_revision {
        tx.commit().await?;
        let data = empty_route_result(
            "STALE_GRAPH",
            "Versi peta koridor atau revisi kondisi jalan telah berubah; muat ulang snapshot terbaru sebelum menghitung rute.",
            &graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    }

    // 2. Start node coverage check (must exist, be public, and allow manual start)
    let start_node: Option<(Uuid, bool, bool)> = sqlx::query_as(
        r#"
        SELECT n.id,
               n.manual_start_allowed,
               (n.site_id IS NULL OR s.public_visible IS TRUE) AS node_visible
        FROM road_nodes n
        LEFT JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1 AND n.id = $2
        "#,
    )
    .bind(graph.id)
    .bind(req.start_node_id)
    .fetch_optional(&mut *tx)
    .await?;
    let start_allowed = start_node.is_some_and(|(_, manual_ok, visible)| manual_ok && visible);
    if !start_allowed {
        tx.commit().await?;
        let data = empty_route_result(
            "OUTSIDE_COVERAGE",
            "Titik awal berada di luar cakupan graph koridor evakuasi yang dipublikasikan atau tidak diizinkan sebagai titik awal manual.",
            &graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    }

    // 3. Destination site availability check (must be public_visible)
    let dest = sqlx::query_as::<_, DestinationSiteRow>(
        r#"
        SELECT s.id AS site_id, n.id AS node_id, s.label, s.kind, s.state
        FROM road_nodes n
        JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1 AND s.id = $2 AND s.public_visible = TRUE
        LIMIT 1
        "#,
    )
    .bind(graph.id)
    .bind(req.destination_site_id)
    .fetch_optional(&mut *tx)
    .await?;

    let Some(dest_row) = dest else {
        tx.commit().await?;
        let data = empty_route_result(
            "DESTINATION_UNAVAILABLE",
            "Posko tujuan tidak ditemukan pada koridor evakuasi yang dipublikasikan.",
            &graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    };

    if !matches!(dest_row.state.as_str(), "open" | "limited") {
        tx.commit().await?;
        let data = empty_route_result(
            "DESTINATION_UNAVAILABLE",
            "Posko tujuan saat ini berstatus tertutup atau belum terkonfirmasi terbuka.",
            &graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    }

    // Trivial case: already at destination node
    if req.start_node_id == dest_row.node_id {
        let node_pt: (f64, f64) = sqlx::query_as("SELECT lat, lon FROM road_nodes WHERE id = $1")
            .bind(req.start_node_id)
            .fetch_one(&mut *tx)
            .await?;
        tx.commit().await?;

        if let Some((latest_gv, latest_rev)) =
            check_latest_graph_linearization(&state.db, &graph).await?
        {
            let mut stale_graph = graph;
            stale_graph.graph_version = latest_gv;
            stale_graph.routing_revision = latest_rev;
            let data = empty_route_result(
                "STALE_GRAPH",
                "Revisi kondisi jalan berubah saat perhitungan rute; muat ulang snapshot terbaru.",
                &stale_graph,
                data_mode,
                now,
            );
            return Ok((
                StatusCode::OK,
                Json(DataEnvelope {
                    data,
                    meta: current_meta(state.magma_mode),
                }),
            ));
        }

        let data = RouteCalculateData {
            status: "AVAILABLE",
            reason: None,
            edge_ids: Vec::new(),
            geometry: vec![GeoPointDto {
                lat: node_pt.0,
                lon: node_pt.1,
            }],
            distance_m: Some(0),
            graph_version: graph.graph_version,
            routing_revision: graph.routing_revision,
            computed_at: format_utc(now),
            valid_until: None,
            source_ref: graph.source_ref,
            mode: graph.mode,
            data_mode,
            is_safety_guarantee: false,
        };
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    }

    // 4. Load segments & active restrictions inside same REPEATABLE READ snapshot
    let visible_node_ids: std::collections::HashSet<Uuid> = sqlx::query_scalar(
        r#"
        SELECT n.id
        FROM road_nodes n
        LEFT JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1
          AND (n.site_id IS NULL OR s.public_visible IS TRUE)
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?
    .into_iter()
    .collect();

    let seg_rows = sqlx::query_as::<_, RoadSegmentRow>(
        r#"
        SELECT id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref
        FROM road_segments
        WHERE graph_id = $1
        ORDER BY id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;

    let restriction_rows = sqlx::query_as::<_, ActiveRestrictionRow>(
        r#"
        SELECT segment_id, direction, profile, state, review_due
        FROM road_restrictions
        WHERE graph_id = $1 AND active = TRUE
        "#,
    )
    .bind(graph.id)
    .fetch_all(&mut *tx)
    .await?;

    tx.commit().await?;

    let mut restrictions_by_seg: HashMap<Uuid, Vec<ActiveRestrictionRow>> = HashMap::new();
    for r in restriction_rows {
        restrictions_by_seg.entry(r.segment_id).or_default().push(r);
    }

    let mut adj: HashMap<Uuid, Vec<DirectedEdge>> = HashMap::new();
    for seg in seg_rows {
        // Never route through a node bound to a non-public site: the path geometry would
        // otherwise reveal the hidden location.
        if !visible_node_ids.contains(&seg.from_node_id)
            || !visible_node_ids.contains(&seg.to_node_id)
        {
            continue;
        }
        if !seg.travel_profiles.iter().any(|p| p == &req.profile) {
            continue;
        }

        let geom: Vec<GeoPointDto> = serde_json::from_value(seg.geometry).unwrap_or_default();
        let seg_restrictions = restrictions_by_seg.get(&seg.id);

        let (fwd_closed, fwd_tier, fwd_due) =
            evaluate_edge_restrictions(seg_restrictions, &req.profile, false, now);
        if !fwd_closed {
            adj.entry(seg.from_node_id).or_default().push(DirectedEdge {
                segment_id: seg.id,
                to_node: seg.to_node_id,
                length_m: seg.length_m,
                geometry: geom.clone(),
                tier: fwd_tier,
                review_due: fwd_due,
            });
        }

        if seg.direction == "TWO_WAY" {
            let (rev_closed, rev_tier, rev_due) =
                evaluate_edge_restrictions(seg_restrictions, &req.profile, true, now);
            if !rev_closed {
                let mut rev_geom = geom;
                rev_geom.reverse();
                adj.entry(seg.to_node_id).or_default().push(DirectedEdge {
                    segment_id: seg.id,
                    to_node: seg.from_node_id,
                    length_m: seg.length_m,
                    geometry: rev_geom,
                    tier: rev_tier,
                    review_due: rev_due,
                });
            }
        }
    }

    // Deterministic multi-label Dijkstra over `(node_id, max_tier)` minimizing `(max_tier, total_distance_m)`.
    // Using `(node_id, tier)` states prevents pruning a higher-tier shorter prefix that becomes optimal
    // when sharing a higher-tier suffix.
    for edges in adj.values_mut() {
        edges.sort_by_key(|e| (e.tier, e.length_m, e.segment_id));
    }
    let mut dist: HashMap<(Uuid, u8), i64> = HashMap::new();
    let mut prev: HashMap<(Uuid, u8), ((Uuid, u8), DirectedEdge)> = HashMap::new();
    let mut heap: BinaryHeap<Reverse<(u8, i64, Uuid)>> = BinaryHeap::new();
    let mut goal_cost: Option<(u8, i64)> = None;

    dist.insert((req.start_node_id, 0), 0);
    heap.push(Reverse((0, 0, req.start_node_id)));

    while let Some(Reverse((cur_tier, cur_dist, node))) = heap.pop() {
        if let Some(best_goal) = goal_cost {
            if (cur_tier, cur_dist) > best_goal {
                break;
            }
        }
        if let Some(&best_d) = dist.get(&(node, cur_tier)) {
            if cur_dist > best_d {
                continue;
            }
        }
        if node == dest_row.node_id {
            goal_cost = Some(match goal_cost {
                Some(g) if g <= (cur_tier, cur_dist) => g,
                _ => (cur_tier, cur_dist),
            });
            continue;
        }
        if let Some(edges) = adj.get(&node) {
            for edge in edges {
                let next_tier = cur_tier.max(edge.tier);
                let next_dist = cur_dist.saturating_add(edge.length_m);
                let next_state = (edge.to_node, next_tier);
                let is_better = match dist.get(&next_state) {
                    None => true,
                    Some(&best_d) if next_dist < best_d => true,
                    Some(&best_d) if next_dist == best_d => match prev.get(&next_state) {
                        Some(((p_node, _), p_edge)) => {
                            (node, edge.segment_id) < (*p_node, p_edge.segment_id)
                        }
                        None => false,
                    },
                    _ => false,
                };
                if is_better {
                    dist.insert(next_state, next_dist);
                    prev.insert(next_state, ((node, cur_tier), edge.clone()));
                    heap.push(Reverse((next_tier, next_dist, edge.to_node)));
                }
            }
        }
    }

    // 5. Linearization check before emitting result: if a concurrent closure/reopen committed
    // while our repeatable-read snapshot executed, return STALE_GRAPH with the new revision.
    if let Some((latest_gv, latest_rev)) =
        check_latest_graph_linearization(&state.db, &graph).await?
    {
        let mut stale_graph = graph;
        stale_graph.graph_version = latest_gv;
        stale_graph.routing_revision = latest_rev;
        let data = empty_route_result(
            "STALE_GRAPH",
            "Revisi kondisi jalan berubah saat perhitungan rute; muat ulang snapshot terbaru.",
            &stale_graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    }

    let Some((final_tier, total_distance_m)) = goal_cost else {
        let data = empty_route_result(
            "NO_ROUTE",
            "Rute tidak tersedia: tidak ada koridor terbuka yang memenuhi ketentuan dan profil perjalanan saat ini.",
            &graph,
            data_mode,
            now,
        );
        return Ok((
            StatusCode::OK,
            Json(DataEnvelope {
                data,
                meta: current_meta(state.magma_mode),
            }),
        ));
    };

    // Reconstruct path from (start_node_id, 0) -> (dest_row.node_id, final_tier)
    let mut used_edges = Vec::new();
    let mut cursor_state = (dest_row.node_id, final_tier);
    while cursor_state != (req.start_node_id, 0) {
        let Some((parent_state, edge)) = prev.get(&cursor_state) else {
            break;
        };
        used_edges.push(edge.clone());
        cursor_state = *parent_state;
    }
    used_edges.reverse();

    let mut edge_ids = Vec::with_capacity(used_edges.len());
    let mut geometry: Vec<GeoPointDto> = Vec::new();
    let mut valid_until: Option<OffsetDateTime> = None;

    for edge in &used_edges {
        edge_ids.push(edge.segment_id);
        for pt in &edge.geometry {
            if geometry.last() != Some(pt) {
                geometry.push(pt.clone());
            }
        }
        if let Some(due) = edge.review_due {
            valid_until = Some(match valid_until {
                Some(cur) if cur <= due => cur,
                _ => due,
            });
        }
    }

    // Paths touching UNKNOWN / expired OPEN_REVIEWED segments (tier >= 2) are never emitted as
    // navigable routes: omit edge_ids, geometry, distance_m, and valid_until fail-closed.
    let data = if final_tier >= 2 || valid_until.is_some_and(|d| d <= now) {
        empty_route_result(
            "REVIEW_REQUIRED",
            "Rute melewati ruas dengan kondisi belum terverifikasi ulang atau melewati batas tinjau; verifikasi petugas diperlukan.",
            &graph,
            data_mode,
            now,
        )
    } else {
        let (reason, valid_until) = if final_tier == 1 {
            (
                Some(
                    "Rute melewati ruas dengan akses terbatas; ikuti arahan petugas lapangan."
                        .to_string(),
                ),
                valid_until,
            )
        } else {
            (None, valid_until)
        };

        RouteCalculateData {
            status: "AVAILABLE",
            reason,
            edge_ids,
            geometry,
            distance_m: Some(total_distance_m),
            graph_version: graph.graph_version,
            routing_revision: graph.routing_revision,
            computed_at: format_utc(now),
            valid_until: valid_until.map(format_utc),
            source_ref: graph.source_ref,
            mode: graph.mode,
            data_mode,
            is_safety_guarantee: false,
        }
    };

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data,
            meta: current_meta(state.magma_mode),
        }),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use time::macros::datetime;

    #[test]
    fn expired_open_reviewed_degrades_to_unknown_while_closed_stays_closed() {
        let t0 = datetime!(2026-12-11 10:00:00 UTC);

        let fresh_open = ActiveRestrictionRow {
            segment_id: Uuid::new_v4(),
            direction: None,
            profile: None,
            state: "OPEN_REVIEWED".to_string(),
            review_due: Some(datetime!(2026-12-11 10:05:00 UTC)),
        };
        assert_eq!(
            effective_restriction_state(&fresh_open, t0),
            "OPEN_REVIEWED"
        );

        let exact_boundary_open = ActiveRestrictionRow {
            review_due: Some(t0),
            ..fresh_open.clone()
        };
        assert_eq!(
            effective_restriction_state(&exact_boundary_open, t0),
            "UNKNOWN"
        );

        let past_open = ActiveRestrictionRow {
            review_due: Some(datetime!(2026-12-11 09:59:59 UTC)),
            ..fresh_open
        };
        assert_eq!(effective_restriction_state(&past_open, t0), "UNKNOWN");

        let past_limited = ActiveRestrictionRow {
            segment_id: Uuid::new_v4(),
            direction: None,
            profile: None,
            state: "LIMITED".to_string(),
            review_due: Some(t0),
        };
        assert_eq!(effective_restriction_state(&past_limited, t0), "UNKNOWN");

        let past_closed = ActiveRestrictionRow {
            segment_id: Uuid::new_v4(),
            direction: None,
            profile: None,
            state: "CLOSED".to_string(),
            review_due: Some(datetime!(2026-12-11 08:00:00 UTC)),
        };
        assert_eq!(effective_restriction_state(&past_closed, t0), "CLOSED");
    }

    #[test]
    fn one_way_restriction_blocks_only_canonical_forward_direction() {
        let now = datetime!(2026-12-11 10:00:00 UTC);
        let seg_id = Uuid::new_v4();
        let list = vec![ActiveRestrictionRow {
            segment_id: seg_id,
            direction: Some("ONE_WAY".to_string()),
            profile: None,
            state: "CLOSED".to_string(),
            review_due: None,
        }];

        let (fwd_closed, _, _) = evaluate_edge_restrictions(Some(&list), "WALK", false, now);
        let (rev_closed, _, _) = evaluate_edge_restrictions(Some(&list), "WALK", true, now);
        assert!(fwd_closed, "ONE_WAY CLOSED must block forward direction");
        assert!(
            !rev_closed,
            "ONE_WAY CLOSED must leave reverse direction passable"
        );
    }
}
