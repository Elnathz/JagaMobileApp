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
use sqlx::PgPool;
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

fn parse_mode(raw: Option<&str>) -> Result<&'static str, AppError> {
    match raw.map(str::trim).filter(|s| !s.is_empty()) {
        None | Some("operational") => Ok("operational"),
        Some("drill") => Ok("drill"),
        _ => Err(AppError::InvalidInput(
            "mode harus 'operational' atau 'drill'.".to_string(),
        )),
    }
}

async fn resolve_published_graph(
    pool: &PgPool,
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
    .fetch_optional(pool)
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
    let expired = restriction.review_due.is_some_and(|due| due < now);
    match restriction.state.as_str() {
        "CLOSED" => "CLOSED",
        "OPEN_REVIEWED" => "OPEN_REVIEWED",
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

fn restriction_severity_rank(state: &str) -> u8 {
    match state {
        "CLOSED" => 4,
        "UNKNOWN" => 3,
        "LIMITED" => 2,
        "OPEN_REVIEWED" => 1,
        _ => 0,
    }
}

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
    let mode = parse_mode(query.mode.as_deref())?;
    let graph = resolve_published_graph(&state.db, &query.community, mode).await?;
    let now = OffsetDateTime::now_utc();

    let node_rows = sqlx::query_as::<_, RoadNodeRow>(
        r#"
        SELECT id, label, kind, lat, lon, site_id, manual_start_allowed
        FROM road_nodes
        WHERE graph_id = $1
        ORDER BY label ASC, id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&state.db)
    .await?;

    let dest_rows = sqlx::query_as::<_, DestinationSiteRow>(
        r#"
        SELECT s.id AS site_id, n.id AS node_id, s.label, s.kind, s.state
        FROM road_nodes n
        JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1
        ORDER BY s.label ASC, s.id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&state.db)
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
    .fetch_all(&state.db)
    .await?;

    let restriction_rows = sqlx::query_as::<_, ActiveRestrictionRow>(
        r#"
        SELECT segment_id, profile, state, review_due
        FROM road_restrictions
        WHERE graph_id = $1 AND active = TRUE
        "#,
    )
    .bind(graph.id)
    .fetch_all(&state.db)
    .await?;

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

pub async fn calculate_public_route(
    State(state): State<AppState>,
    Json(req): Json<RouteCalculateRequest>,
) -> Result<(StatusCode, Json<DataEnvelope<RouteCalculateData>>), AppError> {
    let mode = parse_mode(req.mode.as_deref())?;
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

    let graph = resolve_published_graph(&state.db, &req.community, mode).await?;
    let now = OffsetDateTime::now_utc();
    let data_mode = state.magma_mode.as_str();

    // 1. Stale graph / revision check -> HTTP 200 STALE_GRAPH (never 409)
    if req.graph_version != graph.graph_version || req.routing_revision != graph.routing_revision {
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

    // 2. Start node coverage check
    let start_exists: Option<Uuid> =
        sqlx::query_scalar("SELECT id FROM road_nodes WHERE graph_id = $1 AND id = $2")
            .bind(graph.id)
            .bind(req.start_node_id)
            .fetch_optional(&state.db)
            .await?;
    if start_exists.is_none() {
        let data = empty_route_result(
            "OUTSIDE_COVERAGE",
            "Titik awal berada di luar cakupan graph koridor evakuasi yang dipublikasikan.",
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

    // 3. Destination site availability check
    let dest = sqlx::query_as::<_, DestinationSiteRow>(
        r#"
        SELECT s.id AS site_id, n.id AS node_id, s.label, s.kind, s.state
        FROM road_nodes n
        JOIN sites s ON s.id = n.site_id
        WHERE n.graph_id = $1 AND s.id = $2
        LIMIT 1
        "#,
    )
    .bind(graph.id)
    .bind(req.destination_site_id)
    .fetch_optional(&state.db)
    .await?;

    let Some(dest_row) = dest else {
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
            .fetch_one(&state.db)
            .await?;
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

    // 4. Load segments & active restrictions and build deterministic Dijkstra graph
    let seg_rows = sqlx::query_as::<_, RoadSegmentRow>(
        r#"
        SELECT id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref
        FROM road_segments
        WHERE graph_id = $1
        ORDER BY id ASC
        "#,
    )
    .bind(graph.id)
    .fetch_all(&state.db)
    .await?;

    let restriction_rows = sqlx::query_as::<_, ActiveRestrictionRow>(
        r#"
        SELECT segment_id, profile, state, review_due
        FROM road_restrictions
        WHERE graph_id = $1 AND active = TRUE
        "#,
    )
    .bind(graph.id)
    .fetch_all(&state.db)
    .await?;

    let mut restrictions_by_seg: HashMap<Uuid, Vec<ActiveRestrictionRow>> = HashMap::new();
    for r in restriction_rows {
        restrictions_by_seg.entry(r.segment_id).or_default().push(r);
    }

    let mut adj: HashMap<Uuid, Vec<DirectedEdge>> = HashMap::new();
    for seg in seg_rows {
        if !seg.travel_profiles.iter().any(|p| p == &req.profile) {
            continue;
        }

        // Evaluate profile-matching active restrictions on this segment
        let mut is_closed = false;
        let mut tier = 0u8;
        let mut earliest_due: Option<OffsetDateTime> = None;

        if let Some(list) = restrictions_by_seg.get(&seg.id) {
            for r in list {
                let profile_matches = r
                    .profile
                    .as_deref()
                    .is_none_or(|p| p == req.profile.as_str());
                if !profile_matches {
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
                    earliest_due = Some(match earliest_due {
                        Some(cur) if cur <= due => cur,
                        _ => due,
                    });
                }
            }
        }

        // Never route through a confirmed CLOSED segment
        if is_closed {
            continue;
        }

        let geom: Vec<GeoPointDto> = serde_json::from_value(seg.geometry).unwrap_or_default();
        adj.entry(seg.from_node_id).or_default().push(DirectedEdge {
            segment_id: seg.id,
            to_node: seg.to_node_id,
            length_m: seg.length_m,
            geometry: geom.clone(),
            tier,
            review_due: earliest_due,
        });

        if seg.direction == "TWO_WAY" {
            let mut rev_geom = geom;
            rev_geom.reverse();
            adj.entry(seg.to_node_id).or_default().push(DirectedEdge {
                segment_id: seg.id,
                to_node: seg.from_node_id,
                length_m: seg.length_m,
                geometry: rev_geom,
                tier,
                review_due: earliest_due,
            });
        }
    }

    // Deterministic Dijkstra minimizing (max_tier, total_distance_m)
    let mut dist: HashMap<Uuid, (u8, i64)> = HashMap::new();
    let mut prev: HashMap<Uuid, (Uuid, DirectedEdge)> = HashMap::new();
    let mut heap: BinaryHeap<Reverse<(u8, i64, Uuid)>> = BinaryHeap::new();

    dist.insert(req.start_node_id, (0, 0));
    heap.push(Reverse((0, 0, req.start_node_id)));

    while let Some(Reverse((cur_tier, cur_dist, node))) = heap.pop() {
        if node == dest_row.node_id {
            break;
        }
        if let Some(&best) = dist.get(&node) {
            if (cur_tier, cur_dist) > best {
                continue;
            }
        }
        if let Some(edges) = adj.get(&node) {
            for edge in edges {
                let next_cost = (
                    cur_tier.max(edge.tier),
                    cur_dist.saturating_add(edge.length_m),
                );
                let is_better = match dist.get(&edge.to_node) {
                    None => true,
                    Some(&best) => next_cost < best,
                };
                if is_better {
                    dist.insert(edge.to_node, next_cost);
                    prev.insert(edge.to_node, (node, edge.clone()));
                    heap.push(Reverse((next_cost.0, next_cost.1, edge.to_node)));
                }
            }
        }
    }

    let Some(&(final_tier, total_distance_m)) = dist.get(&dest_row.node_id) else {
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

    // Reconstruct path from start_node_id -> dest_row.node_id
    let mut used_edges = Vec::new();
    let mut cursor = dest_row.node_id;
    while cursor != req.start_node_id {
        let Some((parent, edge)) = prev.get(&cursor) else {
            break;
        };
        used_edges.push(edge.clone());
        cursor = *parent;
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

    let (status, reason) = if final_tier >= 2 {
        (
            "REVIEW_REQUIRED",
            Some(
                "Rute melewati ruas dengan kondisi belum terverifikasi ulang atau melewati batas tinjau; verifikasi petugas diperlukan."
                    .to_string(),
            ),
        )
    } else if final_tier == 1 {
        (
            "AVAILABLE",
            Some(
                "Rute melewati ruas dengan akses terbatas; ikuti arahan petugas lapangan."
                    .to_string(),
            ),
        )
    } else {
        ("AVAILABLE", None)
    };

    let data = RouteCalculateData {
        status,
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
    };

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data,
            meta: current_meta(state.magma_mode),
        }),
    ))
}
