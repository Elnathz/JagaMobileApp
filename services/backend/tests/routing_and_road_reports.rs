use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use http_body_util::BodyExt;
use jaga_backend::{
    app_state::AppState, auth::password::hash_password_sync, build_router, config::MagmaMode,
};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use tower::ServiceExt;
use uuid::Uuid;

struct TempDb {
    admin_url: String,
    db_name: String,
    pool: PgPool,
}

impl TempDb {
    async fn create() -> Self {
        let _ = dotenvy::dotenv();
        let base_url = std::env::var("DATABASE_URL").unwrap_or_else(|_| {
            "postgres://jaga:jaga_dev_local_only@127.0.0.1:5432/jaga_fixture".to_string()
        });
        let (prefix, _) = base_url
            .rsplit_once('/')
            .expect("DATABASE_URL must contain '/'");
        let admin_url = format!("{prefix}/postgres");
        let db_name = format!("jaga_test_{}", Uuid::new_v4().simple());
        let test_url = format!("{prefix}/{db_name}");

        let admin_pool = PgPoolOptions::new()
            .max_connections(2)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&admin_url)
            .await
            .expect("connect to postgres admin db");

        sqlx::query(&format!(r#"CREATE DATABASE "{db_name}""#))
            .execute(&admin_pool)
            .await
            .expect("create temp test database");
        admin_pool.close().await;

        let pool = PgPoolOptions::new()
            .max_connections(5)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&test_url)
            .await
            .expect("connect to temp test database");

        sqlx::migrate!("./migrations")
            .run(&pool)
            .await
            .expect("run migrations on temp test database");

        Self {
            admin_url,
            db_name,
            pool,
        }
    }

    async fn cleanup(self) {
        self.pool.close().await;
        let admin_pool = PgPoolOptions::new()
            .max_connections(1)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&self.admin_url)
            .await
            .expect("reconnect admin db for cleanup");
        let _ = sqlx::query(
            "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()",
        )
        .bind(&self.db_name)
        .execute(&admin_pool)
        .await;
        let _ = sqlx::query(&format!(r#"DROP DATABASE IF EXISTS "{}""#, self.db_name))
            .execute(&admin_pool)
            .await;
        admin_pool.close().await;
    }
}

async fn send_req(
    app: &Router,
    method: Method,
    uri: &str,
    bearer: Option<&str>,
    idem_key: Option<Uuid>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = bearer {
        builder = builder.header(AUTHORIZATION, format!("Bearer {tok}"));
    }
    if let Some(key) = idem_key {
        builder = builder.header("idempotency-key", key.to_string());
    }
    let req = match body {
        Some(val) => builder
            .header("content-type", "application/json")
            .body(Body::from(val.to_string()))
            .expect("build json req"),
        None => builder.body(Body::empty()).expect("build empty req"),
    };

    let resp = app.clone().oneshot(req).await.expect("oneshot resp");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .expect("read body");
    let val = serde_json::from_slice(&bytes).unwrap_or_else(|_| json!({}));
    (status, val)
}

struct CorridorFixture {
    site_a_id: Uuid,
    site_closed_id: Uuid,
    op_node_a: Uuid,
    op_seg_ab: Uuid,
    op_seg_bd: Uuid,
    op_seg_ac: Uuid,
    op_seg_cd: Uuid,
    drill_node_a: Uuid,
    drill_seg_ab: Uuid,
    coord_token: String,
    rt_coord_token: String,
    vol_token: String,
    resident_token: String,
}

async fn seed_corridor_fixture(pool: &PgPool, app: &Router) -> CorridorFixture {
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let site_a_id = Uuid::new_v4();
    let site_closed_id = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Contoh', TRUE)",
    )
    .bind(community_id)
    .execute(pool)
    .await
    .expect("insert community");
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 01', TRUE)")
        .bind(rt01_id)
        .bind(community_id)
        .execute(pool)
        .await
        .expect("insert rt01");
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(pool)
            .await
            .expect("insert community_seq");
    }

    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, latitude, longitude, coords_verified, state, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Simulasi A', -7.616, 110.421, TRUE, 'open', TRUE, 'SIMULASI')",
    )
    .bind(site_a_id)
    .bind(community_id)
    .execute(pool)
    .await
    .expect("insert site_a");

    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, latitude, longitude, coords_verified, state, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Tutup', -7.619, 110.425, TRUE, 'closed', TRUE, 'SIMULASI')",
    )
    .bind(site_closed_id)
    .bind(community_id)
    .execute(pool)
    .await
    .expect("insert site_closed");

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).expect("hash");
    let mut tokens = Vec::new();
    for (uname, role, area) in [
        ("coord_v06", "coordinator", None),
        ("rtcoord_v06", "coordinator", Some(rt01_id)),
        ("vol_v06", "volunteer", Some(rt01_id)),
        ("warga_v06", "resident", Some(rt01_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&pw_hash)
        .execute(pool)
        .await
        .expect("insert acc");
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area)
        .execute(pool)
        .await
        .expect("insert mem");

        let (st, body) = send_req(
            app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        assert_eq!(st, StatusCode::OK, "login {uname}: {body}");
        tokens.push(
            body["data"]["access_token"]
                .as_str()
                .expect("token")
                .to_string(),
        );
    }

    let mut op_ids = None;
    let mut drill_ids = None;

    for mode in ["operational", "drill"] {
        let graph_id = Uuid::new_v4();
        let node_a = Uuid::new_v4();
        let node_b = Uuid::new_v4();
        let node_c = Uuid::new_v4();
        let node_d = Uuid::new_v4();
        let node_e = Uuid::new_v4();
        let seg_ab = Uuid::new_v4();
        let seg_bd = Uuid::new_v4();
        let seg_ac = Uuid::new_v4();
        let seg_cd = Uuid::new_v4();
        let source_ref = "SIMULASI - Koridor Evakuasi Sintetis v0.6";

        sqlx::query(
            "INSERT INTO routing_graphs (id, community_id, community_slug, mode, graph_version, routing_revision, source_ref, published) VALUES ($1, $2, 'komunitas-contoh', $3, 1, 1, $4, TRUE)",
        )
        .bind(graph_id)
        .bind(community_id)
        .bind(mode)
        .bind(source_ref)
        .execute(pool)
        .await
        .expect("insert graph");

        for (nid, label, kind, lat, lon, site_opt, manual_ok) in [
            (node_a, "Titik A", "ASSEMBLY", -7.610, 110.420, None, true),
            (node_b, "Simpang B", "JUNCTION", -7.612, 110.422, None, true),
            (node_c, "Simpang C", "JUNCTION", -7.614, 110.418, None, true),
            (
                node_d,
                "Posko Simulasi A",
                "SHELTER",
                -7.616,
                110.421,
                Some(site_a_id),
                false,
            ),
            (
                node_e,
                "Posko Tutup",
                "SHELTER",
                -7.619,
                110.425,
                Some(site_closed_id),
                false,
            ),
        ] {
            sqlx::query(
                "INSERT INTO road_nodes (id, graph_id, label, kind, lat, lon, site_id, manual_start_allowed) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
            )
            .bind(nid)
            .bind(graph_id)
            .bind(label)
            .bind(kind)
            .bind(lat)
            .bind(lon)
            .bind(site_opt)
            .bind(manual_ok)
            .execute(pool)
            .await
            .expect("insert node");
        }

        let profiles = vec!["WALK", "WHEELCHAIR", "MOTORCYCLE", "CAR", "EVAC_VEHICLE"];
        for (sid, from_n, to_n, len_m, geom) in [
            (
                seg_ab,
                node_a,
                node_b,
                250_i64,
                json!([{"lat": -7.610, "lon": 110.420}, {"lat": -7.612, "lon": 110.422}]),
            ),
            (
                seg_bd,
                node_b,
                node_d,
                250_i64,
                json!([{"lat": -7.612, "lon": 110.422}, {"lat": -7.616, "lon": 110.421}]),
            ),
            (
                seg_ac,
                node_a,
                node_c,
                400_i64,
                json!([{"lat": -7.610, "lon": 110.420}, {"lat": -7.614, "lon": 110.418}]),
            ),
            (
                seg_cd,
                node_c,
                node_d,
                400_i64,
                json!([{"lat": -7.614, "lon": 110.418}, {"lat": -7.616, "lon": 110.421}]),
            ),
        ] {
            sqlx::query(
                "INSERT INTO road_segments (id, graph_id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref) VALUES ($1, $2, $3, $4, $5, $6, 'TWO_WAY', $7, $8)",
            )
            .bind(sid)
            .bind(graph_id)
            .bind(from_n)
            .bind(to_n)
            .bind(geom)
            .bind(len_m)
            .bind(&profiles)
            .bind(source_ref)
            .execute(pool)
            .await
            .expect("insert seg");
        }

        if mode == "operational" {
            op_ids = Some((node_a, seg_ab, seg_bd, seg_ac, seg_cd));
        } else {
            drill_ids = Some((node_a, seg_ab));
        }
    }

    let (op_node_a, op_seg_ab, op_seg_bd, op_seg_ac, op_seg_cd) = op_ids.unwrap();
    let (drill_node_a, drill_seg_ab) = drill_ids.unwrap();

    CorridorFixture {
        site_a_id,
        site_closed_id,
        op_node_a,
        op_seg_ab,
        op_seg_bd,
        op_seg_ac,
        op_seg_cd,
        drill_node_a,
        drill_seg_ab,
        coord_token: tokens[0].clone(),
        rt_coord_token: tokens[1].clone(),
        vol_token: tokens[2].clone(),
        resident_token: tokens[3].clone(),
    }
}

#[tokio::test]
async fn t35_t40_vertical_slice_route_report_verify_reroute_no_route_and_sse_inbox() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // 1. GET /api/v1/public/roads
    let (st, roads) = send_req(
        &app,
        Method::GET,
        "/api/v1/public/roads?community=komunitas-contoh&mode=operational",
        None,
        None,
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "public roads: {roads}");
    assert_eq!(roads["data"]["graph_version"], 1);
    assert_eq!(roads["data"]["routing_revision"], 1);
    assert_eq!(roads["data"]["mode"], "operational");
    assert_eq!(roads["data"]["data_mode"], "fixture");
    assert_eq!(roads["data"]["segments"].as_array().unwrap().len(), 4);

    // 2. Initial route A -> Posko Simulasi A picks A-B-D (500m), is_safety_guarantee=false
    let (st, route1) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "route1: {route1}");
    assert_eq!(route1["data"]["status"], "AVAILABLE");
    assert_eq!(route1["data"]["distance_m"], 500);
    assert_eq!(route1["data"]["is_safety_guarantee"], false);
    assert_eq!(
        route1["data"]["edge_ids"],
        json!([fix.op_seg_ab, fix.op_seg_bd])
    );

    // 3. Guest cannot submit road report (401)
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        None,
        Some(Uuid::new_v4()),
        Some(json!({
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T07:00:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    // 4. Resident submits road report on seg_ab -> 201 PENDING (idempotent replay 200, mismatch 409)
    let rep_key = Uuid::new_v4();
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new(&mut jpeg)
        .encode_image(&image::RgbImage::from_pixel(
            10,
            10,
            image::Rgb([64, 128, 192]),
        ))
        .unwrap();
    let rep_payload = json!({
        "mode": "operational",
        "graph_version": 1,
        "segment_id": fix.op_seg_ab,
        "category": "CLOSED",
        "observed_at": "2026-12-11T07:05:00Z",
        "note": "Jembatan tertutup material simulasi",
        "photo_base64": STANDARD.encode(jpeg)
    });
    let (st, rep_created) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(rep_key),
        Some(rep_payload.clone()),
    )
    .await;
    let report_id_for_public = rep_created["data"]["report_id"].as_str().unwrap();
    let public_roads = "/api/v1/public/roads?community=komunitas-contoh&mode=operational";
    let (_, public) = send_req(&app, Method::GET, public_roads, None, None, None).await;
    let observation = &public["data"]["observations"][0];
    assert_eq!(observation["report_id"], report_id_for_public);
    assert_eq!(observation["state"], "PENDING");
    assert!(observation.get("note").is_none());
    assert!(observation.get("reporter_account_id").is_none());
    assert_eq!(observation["has_photo"], true);
    let photo_path = format!("/api/v1/road-reports/{report_id_for_public}/photo?mode=operational");
    let (status, _) = send_req(&app, Method::GET, &photo_path, None, None, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, photo) = send_req(
        &app,
        Method::GET,
        &photo_path,
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(STANDARD
        .decode(photo["data"]["photo_base64"].as_str().unwrap())
        .unwrap()
        .starts_with(&[0xff, 0xd8]));

    let corroboration_path = format!("/api/v1/road-reports/{report_id_for_public}/corroborate");
    let (status, _) = send_req(
        &app,
        Method::POST,
        &corroboration_path,
        Some(&fix.resident_token),
        None,
        Some(json!({"mode": "operational"})),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    for (token, expected) in [
        (&fix.vol_token, 1),
        (&fix.vol_token, 1),
        (&fix.coord_token, 2),
        (&fix.rt_coord_token, 3),
    ] {
        let (status, result) = send_req(
            &app,
            Method::POST,
            &corroboration_path,
            Some(token),
            None,
            Some(json!({"mode": "operational"})),
        )
        .await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(result["data"]["corroboration_count"], expected);
    }
    let (_, public) = send_req(&app, Method::GET, public_roads, None, None, None).await;
    assert_eq!(public["data"]["observations"][0]["corroboration_count"], 3);
    assert_eq!(public["data"]["observations"][0]["state"], "PENDING");
    assert_eq!(st, StatusCode::CREATED, "create report: {rep_created}");
    assert_eq!(rep_created["data"]["state"], "PENDING");
    let report_id = rep_created["data"]["report_id"]
        .as_str()
        .unwrap()
        .to_string();

    // Exact replay -> 200 OK same report_id
    let (st, rep_replay) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(rep_key),
        Some(rep_payload),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(rep_replay["data"]["report_id"], report_id);

    // Mismatched body with same Idempotency-Key -> 409 IDEMPOTENCY_KEY_REUSE
    let (st, rep_conflict) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(rep_key),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "HAZARD",
            "observed_at": "2026-12-11T07:05:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(rep_conflict["error"]["code"], "IDEMPOTENCY_KEY_REUSE");

    // 5. CRITICAL: Unverified PENDING report NEVER closes a road -> route still A-B-D (500m)
    let (st, route_pending) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(route_pending["data"]["distance_m"], 500);

    // 6. Resident & ungranted volunteer are forbidden from verifying (403)
    for tok in [&fix.resident_token, &fix.vol_token] {
        let (st, _) = send_req(
            &app,
            Method::POST,
            &format!("/api/v1/road-reports/{report_id}/verify"),
            Some(tok),
            None,
            Some(json!({
                "decision": "CLOSED",
                "expected_version": 1,
                "expected_routing_revision": 1,
                "reason": "Coba verifikasi tanpa otoritas"
            })),
        )
        .await;
        assert_eq!(st, StatusCode::FORBIDDEN);
    }

    // 7. Coordinator verifies seg_ab as CLOSED (with optional Idempotency-Key) -> atomic restriction + rev 2 + SSE + inbox
    let verify_key = Uuid::new_v4();
    let verify_body = json!({
        "decision": "CLOSED",
        "expected_version": 1,
        "expected_routing_revision": 1,
        "reason": "Terkonfirmasi tertutup oleh petugas lapangan"
    });
    let (st, ver_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/verify"),
        Some(&fix.coord_token),
        Some(verify_key),
        Some(verify_body.clone()),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "verify: {ver_ok}");
    assert_eq!(ver_ok["data"]["report_state"], "VERIFIED");
    assert_eq!(ver_ok["data"]["report_version"], 2);
    assert_eq!(ver_ok["data"]["routing_revision"], 2);
    assert_eq!(ver_ok["data"]["restriction"]["state"], "CLOSED");

    // Lost-response retry with same Idempotency-Key returns 200 OK identically
    let (st, ver_retry) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/verify"),
        Some(&fix.coord_token),
        Some(verify_key),
        Some(verify_body),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ver_retry["data"], ver_ok["data"]);

    // Verify durable inbox item & SSE catch-up frame exist
    let (st, inbox) = send_req(
        &app,
        Method::GET,
        "/api/v1/inbox?mode=operational",
        Some(&fix.coord_token),
        None,
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "inbox: {inbox}");
    assert!(inbox["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .any(|item| item["kind"] == "road_restriction"));

    let sse_req = Request::builder()
        .method(Method::GET)
        .uri("/api/v1/stream?mode=operational&since=0")
        .header(AUTHORIZATION, format!("Bearer {}", fix.coord_token))
        .body(Body::empty())
        .unwrap();
    let sse_resp = app.clone().oneshot(sse_req).await.unwrap();
    assert_eq!(sse_resp.status(), StatusCode::OK);
    let mut sse_body = sse_resp.into_body();
    let _connected = tokio::time::timeout(Duration::from_secs(2), sse_body.frame())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    let inv_frame = tokio::time::timeout(Duration::from_secs(2), sse_body.frame())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    let inv_text = String::from_utf8_lossy(inv_frame.data_ref().unwrap()).to_string();
    assert!(
        inv_text.contains("event: invalidate"),
        "inv_text: {inv_text}"
    );
    assert!(
        inv_text.contains("\"entity_kind\":\"catchup\""),
        "inv_text: {inv_text}"
    );

    // 8. Calculate route with stale routing_revision=1 -> HTTP 200 STALE_GRAPH (never 409)
    let (st, route_stale) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(route_stale["data"]["status"], "STALE_GRAPH");
    assert_eq!(route_stale["data"]["routing_revision"], 2);

    // 9. Calculate route with fresh routing_revision=2 -> reroutes via A-C-D (800m)!
    let (st, route2) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 2,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "route2: {route2}");
    assert_eq!(route2["data"]["status"], "AVAILABLE");
    assert_eq!(route2["data"]["distance_m"], 800);
    assert_eq!(route2["data"]["is_safety_guarantee"], false);
    assert_eq!(
        route2["data"]["edge_ids"],
        json!([fix.op_seg_ac, fix.op_seg_cd])
    );

    // 10. Close alternate seg_ac too -> routing_revision=3 -> HTTP 200 NO_ROUTE
    let (st, rep2) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.vol_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ac,
            "category": "CLOSED",
            "observed_at": "2026-12-11T07:10:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let rep2_id = rep2["data"]["report_id"].as_str().unwrap();

    let (st, ver2) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{rep2_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 2,
            "reason": "Jalur selatan juga tertutup"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ver2["data"]["routing_revision"], 3);

    // Live SSE subscriber receives real-time zero-PII road_restriction invalidation hint
    let live_frame = tokio::time::timeout(Duration::from_secs(2), sse_body.frame())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    let live_text = String::from_utf8_lossy(live_frame.data_ref().unwrap()).to_string();
    assert!(
        live_text.contains("event: invalidate"),
        "live_text: {live_text}"
    );
    assert!(
        live_text.contains("\"entity_kind\":\"road_restriction\""),
        "live_text: {live_text}"
    );

    let (st, route_none) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 3,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(route_none["data"]["status"], "NO_ROUTE");
    assert!(route_none["data"]["distance_m"].is_null());
    assert_eq!(route_none["data"]["edge_ids"], json!([]));
    assert_eq!(route_none["data"]["is_safety_guarantee"], false);

    temp.cleanup().await;
}

#[tokio::test]
async fn t41_t43_cas_conflicts_rejection_mode_isolation_and_domain_edge_cases() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // 1. Report in DRILL mode, verify CLOSED -> drill rev=2, operational rev stays 1!
    let (st, drill_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "drill",
            "graph_version": 1,
            "segment_id": fix.drill_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T07:20:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let drill_rep_id = drill_rep["data"]["report_id"].as_str().unwrap();

    // Wrong expected_version -> 409 VERSION_CONFLICT
    let (st, vc) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{drill_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 99,
            "expected_routing_revision": 1,
            "reason": "Mismatch version"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(vc["error"]["code"], "VERSION_CONFLICT");

    // Wrong expected_routing_revision -> 409 ROUTING_REVISION_STALE
    let (st, rrs) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{drill_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 99,
            "reason": "Mismatch rev"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(rrs["error"]["code"], "ROUTING_REVISION_STALE");

    // Verify CLOSED in drill mode
    let (st, ver_drill) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{drill_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Penutupan drill"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ver_drill["data"]["routing_revision"], 2);

    // Drill graphs stay isolated in the database, but the anonymous public route endpoint must
    // never serve the drill namespace: drill needs an authenticated, scoped endpoint.
    let (st, drill_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "drill",
            "graph_version": 1,
            "routing_revision": 2,
            "start_node_id": fix.drill_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "anonymous drill route must be rejected: {drill_route}"
    );
    assert_eq!(drill_route["error"]["code"], "INVALID_INPUT");

    // Public roads overview must reject the drill namespace for anonymous callers too.
    let (st, drill_roads) = send_req(
        &app,
        Method::GET,
        "/api/v1/public/roads?community=komunitas-contoh&mode=drill",
        None,
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "anonymous drill roads must be rejected: {drill_roads}"
    );
    assert_eq!(drill_roads["error"]["code"], "INVALID_INPUT");

    let (st, op_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(op_route["data"]["distance_m"], 500);

    // 2. REJECTED decision does NOT create restriction or bump routing_revision
    let (st, false_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T07:25:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let false_rep_id = false_rep["data"]["report_id"].as_str().unwrap();

    let (st, rej) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{false_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "REJECTED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Laporan tidak sesuai kondisi lapangan"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(rej["data"]["report_state"], "REJECTED");
    assert_eq!(rej["data"]["routing_revision"], 1);
    assert!(rej["data"]["restriction"].is_null());

    // 3. OUTSIDE_COVERAGE and DESTINATION_UNAVAILABLE return HTTP 200
    let (st, outside) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": Uuid::new_v4(),
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(outside["data"]["status"], "OUTSIDE_COVERAGE");
    assert_eq!(outside["data"]["is_safety_guarantee"], false);

    // 3b. A node whose manual_start_allowed = FALSE must be rejected as a manual start point,
    // even when it is also the destination node (would otherwise return a trivial 0 m route).
    let non_start_node: Uuid = sqlx::query_scalar(
        r#"
        SELECT n.id FROM road_nodes n
        JOIN routing_graphs g ON g.id = n.graph_id
        WHERE g.community_slug = 'komunitas-contoh'
          AND g.mode = 'operational'
          AND n.site_id = $1
        "#,
    )
    .bind(fix.site_a_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    let manual_flag: bool =
        sqlx::query_scalar("SELECT manual_start_allowed FROM road_nodes WHERE id = $1")
            .bind(non_start_node)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert!(!manual_flag, "fixture must expose a non-start node");

    let (st, manual_denied) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": non_start_node,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        manual_denied["data"]["status"], "OUTSIDE_COVERAGE",
        "manual_start_allowed = FALSE node must not be usable as start: {manual_denied}"
    );
    assert!(manual_denied["data"]["edge_ids"]
        .as_array()
        .unwrap()
        .is_empty());

    let (st, dest_unavail) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_closed_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(dest_unavail["data"]["status"], "DESTINATION_UNAVAILABLE");
    assert_eq!(dest_unavail["data"]["is_safety_guarantee"], false);

    temp.cleanup().await;
}

#[tokio::test]
async fn concurrent_verify_and_calculate_never_mixes_revisions_or_returns_stale_available() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    let (st, rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T08:00:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let report_id = rep["data"]["report_id"].as_str().unwrap().to_string();

    let barrier = std::sync::Arc::new(tokio::sync::Barrier::new(5));

    let b0 = barrier.clone();
    let app0 = app.clone();
    let coord_tok = fix.coord_token.clone();
    let rep_id_clone = report_id.clone();
    let verify_fut = async move {
        b0.wait().await;
        send_req(
            &app0,
            Method::POST,
            &format!("/api/v1/road-reports/{rep_id_clone}/verify"),
            Some(&coord_tok),
            Some(Uuid::new_v4()),
            Some(json!({
                "decision": "CLOSED",
                "expected_version": 1,
                "expected_routing_revision": 1,
                "reason": "Barrier concurrency closure"
            })),
        )
        .await
    };

    let calc_futs = (0..2).map(|_| {
        let b = barrier.clone();
        let a = app.clone();
        let start = fix.op_node_a;
        let dest = fix.site_a_id;
        async move {
            b.wait().await;
            send_req(
                &a,
                Method::POST,
                "/api/v1/public/routes/calculate",
                None,
                None,
                Some(json!({
                    "community": "komunitas-contoh",
                    "mode": "operational",
                    "graph_version": 1,
                    "routing_revision": 1,
                    "start_node_id": start,
                    "destination_site_id": dest,
                    "profile": "WALK"
                })),
            )
            .await
        }
    });

    let snap_futs = (0..2).map(|_| {
        let b = barrier.clone();
        let a = app.clone();
        async move {
            b.wait().await;
            send_req(
                &a,
                Method::GET,
                "/api/v1/public/roads?community=komunitas-contoh&mode=operational",
                None,
                None,
                None,
            )
            .await
        }
    });

    let mut calc_iter = calc_futs;
    let c0 = calc_iter.next().unwrap();
    let c1 = calc_iter.next().unwrap();
    let mut snap_iter = snap_futs;
    let s0 = snap_iter.next().unwrap();
    let s1 = snap_iter.next().unwrap();

    let (v_res, c0_res, c1_res, s0_res, s1_res) = tokio::join!(verify_fut, c0, c1, s0, s1);
    assert_eq!(v_res.0, StatusCode::OK);
    assert_eq!(v_res.1["data"]["routing_revision"], 2);

    // Neither calculate response may mix old revision 1 with post-commit path or return AVAILABLE stale.
    for (st, body) in [c0_res, c1_res] {
        assert_eq!(st, StatusCode::OK);
        let status = body["data"]["status"].as_str().unwrap();
        let rev = body["data"]["routing_revision"].as_i64().unwrap();
        if status == "AVAILABLE" {
            assert_eq!(rev, 1);
            assert_eq!(body["data"]["distance_m"], 500);
        } else {
            assert_eq!(status, "STALE_GRAPH");
            assert_eq!(rev, 2);
        }
    }

    // Neither snapshot may combine revision N=1 with CLOSED restriction from N=2 (nor N=2 without CLOSED).
    for (st, body) in [s0_res, s1_res] {
        assert_eq!(st, StatusCode::OK);
        let rev = body["data"]["routing_revision"].as_i64().unwrap();
        let seg_ab = body["data"]["segments"]
            .as_array()
            .unwrap()
            .iter()
            .find(|s| s["segment_id"] == fix.op_seg_ab.to_string())
            .unwrap();
        if rev == 1 {
            assert!(seg_ab["status"].is_null());
        } else {
            assert_eq!(rev, 2);
            assert_eq!(seg_ab["status"], "CLOSED");
        }
    }

    temp.cleanup().await;
}

#[tokio::test]
async fn expired_open_reviewed_valid_until_one_way_stale_graph_version_and_idempotency_race() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // 1. Concurrent create with identical Idempotency-Key MUST NOT return 500
    let shared_idem = Uuid::new_v4();
    let payload = json!({
        "mode": "operational",
        "graph_version": 1,
        "segment_id": fix.op_seg_ab,
        "category": "PARTIAL",
        "observed_at": "2026-12-11T08:00:00Z"
    });
    let (r1, r2) = tokio::join!(
        send_req(
            &app,
            Method::POST,
            "/api/v1/road-reports",
            Some(&fix.resident_token),
            Some(shared_idem),
            Some(payload.clone()),
        ),
        send_req(
            &app,
            Method::POST,
            "/api/v1/road-reports",
            Some(&fix.resident_token),
            Some(shared_idem),
            Some(payload),
        ),
    );
    assert!(matches!(r1.0, StatusCode::CREATED | StatusCode::OK));
    assert!(matches!(r2.0, StatusCode::CREATED | StatusCode::OK));
    assert_eq!(r1.1["data"]["report_id"], r2.1["data"]["report_id"]);

    // 2. Expired OPEN_REVIEWED on BOTH seg_ab and seg_ac forces REVIEW_REQUIRED (not clean AVAILABLE)
    let graph_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM routing_graphs WHERE mode = 'operational' AND community_slug = 'komunitas-contoh'",
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    let coord_id: Uuid =
        sqlx::query_scalar("SELECT id FROM accounts WHERE username_norm = 'coord_v06'")
            .fetch_one(&temp.pool)
            .await
            .unwrap();

    for seg in [fix.op_seg_ab, fix.op_seg_ac] {
        sqlx::query(
            r#"
            INSERT INTO road_restrictions (
                id, community_id, graph_id, mode, segment_id, state,
                review_due, reason, actor_id, active
            )
            SELECT $1, community_id, id, 'operational', $2, 'OPEN_REVIEWED',
                   NOW() - INTERVAL '5 minutes', 'Review expired', $3, TRUE
            FROM routing_graphs WHERE id = $4
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(seg)
        .bind(coord_id)
        .bind(graph_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let (st, expired_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(expired_route["data"]["status"], "REVIEW_REQUIRED");
    assert!(
        expired_route["data"]["valid_until"].is_null(),
        "REVIEW_REQUIRED route must not advertise valid_until"
    );
    assert!(
        expired_route["data"]["edge_ids"]
            .as_array()
            .unwrap()
            .is_empty(),
        "REVIEW_REQUIRED must not expose navigable edge_ids: {expired_route}"
    );
    assert!(
        expired_route["data"]["geometry"]
            .as_array()
            .unwrap()
            .is_empty(),
        "REVIEW_REQUIRED must not expose navigable geometry: {expired_route}"
    );
    assert!(
        expired_route["data"]["distance_m"].is_null(),
        "REVIEW_REQUIRED must not expose distance_m: {expired_route}"
    );

    // Explicit UNKNOWN (OPEN_REVIEWED with review_due = NULL) without clean alternative also omits path payload
    sqlx::query(
        "UPDATE road_restrictions SET review_due = NULL WHERE graph_id = $1 AND segment_id IN ($2, $3)",
    )
    .bind(graph_id)
    .bind(fix.op_seg_ab)
    .bind(fix.op_seg_ac)
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, unknown_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(unknown_route["data"]["status"], "REVIEW_REQUIRED");
    assert!(unknown_route["data"]["edge_ids"]
        .as_array()
        .unwrap()
        .is_empty());
    assert!(unknown_route["data"]["geometry"]
        .as_array()
        .unwrap()
        .is_empty());
    assert!(unknown_route["data"]["distance_m"].is_null());
    assert!(unknown_route["data"]["valid_until"].is_null());

    // Update seg_ab restriction to future review_due -> returns AVAILABLE with valid_until != null
    sqlx::query(
        "UPDATE road_restrictions SET review_due = NOW() + INTERVAL '2 hours' WHERE graph_id = $1 AND segment_id = $2",
    )
    .bind(graph_id)
    .bind(fix.op_seg_ab)
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, fresh_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(fresh_route["data"]["status"], "AVAILABLE");
    assert!(fresh_route["data"]["valid_until"].is_string());

    // 2b. OPEN_REVIEWED with review_due = NULL can never be treated as clean/open:
    // there is no evidence freshness bound, so it must degrade to UNKNOWN.
    sqlx::query(
        "UPDATE road_restrictions SET review_due = NULL WHERE graph_id = $1 AND segment_id = $2",
    )
    .bind(graph_id)
    .bind(fix.op_seg_ab)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, null_due_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        null_due_route["data"]["status"], "REVIEW_REQUIRED",
        "OPEN_REVIEWED without review_due must degrade to UNKNOWN: {null_due_route}"
    );
    assert!(
        null_due_route["data"]["valid_until"].is_null(),
        "a NULL review_due route must not advertise valid_until"
    );

    // 2c. Verify OPEN_REVIEWED without review_due is rejected server-side (422).
    let (st, due_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_bd,
            "category": "OTHER",
            "observed_at": "2026-12-11T08:30:00Z"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CREATED,
        "create report for review_due: {due_rep}"
    );
    let due_rep_id = due_rep["data"]["report_id"].as_str().unwrap();
    let (st, missing_due) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{due_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "OPEN_REVIEWED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Membuka kembali tanpa batas tinjau"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "OPEN_REVIEWED without review_due must be rejected: {missing_due}"
    );
    assert_eq!(missing_due["error"]["code"], "INVALID_INPUT");

    // 3. Explicit ONE_WAY direction restriction on TWO_WAY segment blocks forward A->B while B->A remains open
    // Close seg_ac cleanly so only A->B->D connects A to D, then add ONE_WAY CLOSED on seg_ab:
    sqlx::query("DELETE FROM road_restrictions WHERE graph_id = $1")
        .bind(graph_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (seg, dir) in [(fix.op_seg_ac, None), (fix.op_seg_ab, Some("ONE_WAY"))] {
        sqlx::query(
            r#"
            INSERT INTO road_restrictions (
                id, community_id, graph_id, mode, segment_id, direction, state,
                reason, actor_id, active
            )
            SELECT $1, community_id, id, 'operational', $2, $3, 'CLOSED',
                   'Test directional closure', $4, TRUE
            FROM routing_graphs WHERE id = $5
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(seg)
        .bind(dir)
        .bind(coord_id)
        .bind(graph_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let (st, fwd_blocked) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": fix.site_a_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(fwd_blocked["data"]["status"], "NO_ROUTE");

    // Check reverse direction B -> A passes on TWO_WAY seg_ab despite ONE_WAY forward closure!
    let node_b_id: Uuid = sqlx::query_scalar("SELECT to_node_id FROM road_segments WHERE id = $1")
        .bind(fix.op_seg_ab)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    let rev_dest_site_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, state, public_visible, source) SELECT $1, community_id, 'ASSEMBLY', 'Titik A', 'open', TRUE, 'SIMULASI' FROM routing_graphs WHERE id = $2",
    )
    .bind(rev_dest_site_id)
    .bind(graph_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query("UPDATE road_nodes SET site_id = $1 WHERE id = $2")
        .bind(rev_dest_site_id)
        .bind(fix.op_node_a)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (st, rev_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": node_b_id,
            "destination_site_id": rev_dest_site_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(rev_open["data"]["status"], "AVAILABLE");

    // 4. Future graph_version rejected on create (422); stale graph_version rejected on verify CLOSED (409 GRAPH_VERSION_STALE)
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 99,
            "segment_id": fix.op_seg_bd,
            "category": "CLOSED",
            "observed_at": "2026-12-11T08:05:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    let (st, old_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_bd,
            "category": "CLOSED",
            "observed_at": "2026-12-11T08:05:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let old_rep_id = old_rep["data"]["report_id"].as_str().unwrap();

    // Bump graph_version from 1 -> 2
    sqlx::query("UPDATE routing_graphs SET graph_version = 2 WHERE id = $1")
        .bind(graph_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (st, stale_gv_res) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{old_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Harus ditolak karena graph_version berubah"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CONFLICT,
        "stale graph verify: {stale_gv_res}"
    );
    assert_eq!(stale_gv_res["error"]["code"], "GRAPH_VERSION_STALE");

    // Closing out obsolete report via REJECTED remains allowed cleanly
    let (st, reject_obsolete) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{old_rep_id}/verify"),
        Some(&fix.coord_token),
        None,
        Some(json!({
            "decision": "REJECTED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Tutup laporan versi graph lama"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(reject_obsolete["data"]["report_state"], "REJECTED");

    temp.cleanup().await;
}

#[tokio::test]
async fn list_queue_requires_verify_grant_and_hidden_sites_never_leak_or_route() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // 1. Resident creates a pending report containing a reporter note
    let (st, created) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T08:10:00Z",
            "note": "Laporan sensitif antrean petugas"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create report: {created}");

    // 2. Volunteer without verify_road_report grant MUST receive 403 FORBIDDEN on GET queue
    let (st, deny_vol) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports?mode=operational",
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "ungranted volunteer denied: {deny_vol}"
    );
    assert_eq!(deny_vol["error"]["code"], "FORBIDDEN");

    // 2b. RT-scoped coordinator (area_id IS NOT NULL) has no desa-wide authority: must be denied.
    let (st, deny_rt) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports?mode=operational",
        Some(&fix.rt_coord_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT coordinator must not read the community-wide queue: {deny_rt}"
    );
    assert_eq!(deny_rt["error"]["code"], "FORBIDDEN");

    // 2c. Area-scoped grant must fail closed while no segment->area mapping exists.
    let rt_area_id: Uuid = sqlx::query_scalar(
        "SELECT m.area_id FROM memberships m JOIN accounts a ON a.id = m.account_id WHERE a.username_norm = 'vol_v06'",
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    // 3. Grant verify_road_report only for operational mode -> operational succeeds, drill stays 403
    let (community_id, coord_acc_id, vol_mem_id): (Uuid, Uuid, Uuid) = sqlx::query_as(
        r#"
        SELECT m_vol.community_id, a_coord.id, m_vol.id
        FROM memberships m_vol
        JOIN accounts a_vol ON a_vol.id = m_vol.account_id AND a_vol.username_norm = 'vol_v06'
        JOIN memberships m_coord ON m_coord.community_id = m_vol.community_id
        JOIN accounts a_coord ON a_coord.id = m_coord.account_id AND a_coord.username_norm = 'coord_v06'
        "#,
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, mode, granted_by
        ) VALUES ($1, $2, $3, 'verify_road_report', 'operational', $4)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(vol_mem_id)
    .bind(coord_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, allow_op) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports?mode=operational",
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "granted volunteer reads operational queue: {allow_op}"
    );
    assert_eq!(allow_op["data"]["items"].as_array().unwrap().len(), 1);

    let (st, deny_drill) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports?mode=drill",
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "mode-scoped grant must not expose drill queue: {deny_drill}"
    );

    // 3b. An area-scoped grant must fail closed while no segment->area mapping exists.
    let (community_id2, coord_acc_id2, vol_mem_id2): (Uuid, Uuid, Uuid) = sqlx::query_as(
        r#"
        SELECT m_vol.community_id, a_coord.id, m_vol.id
        FROM memberships m_vol
        JOIN accounts a_vol ON a_vol.id = m_vol.account_id AND a_vol.username_norm = 'vol_v06'
        JOIN memberships m_coord ON m_coord.community_id = m_vol.community_id
        JOIN accounts a_coord ON a_coord.id = m_coord.account_id AND a_coord.username_norm = 'coord_v06'
        "#,
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    // Retire the earlier unscoped grant so only the area-scoped one remains.
    sqlx::query("UPDATE staff_grants SET revoked_at = NOW() WHERE membership_id = $1")
        .bind(vol_mem_id2)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, mode, area_id, granted_by
        ) VALUES ($1, $2, $3, 'verify_road_report', 'operational', $4, $5)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id2)
    .bind(vol_mem_id2)
    .bind(rt_area_id)
    .bind(coord_acc_id2)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, deny_area) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports?mode=operational",
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "area-scoped grant must fail closed without a segment->area mapping: {deny_area}"
    );
    assert_eq!(deny_area["error"]["code"], "FORBIDDEN");

    // 3c. RT coordinator must not be able to verify either (authority is desa-wide only).
    let (st, rt_report) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_cd,
            "category": "HAZARD",
            "observed_at": "2026-12-11T08:20:00Z"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CREATED,
        "create report for RT verify: {rt_report}"
    );
    let rt_report_id = rt_report["data"]["report_id"].as_str().unwrap();
    let (st, deny_rt_verify) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{rt_report_id}/verify"),
        Some(&fix.rt_coord_token),
        None,
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "RT mencoba verifikasi lintas area"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT coordinator must not verify community-wide reports: {deny_rt_verify}"
    );
    assert_eq!(deny_rt_verify["error"]["code"], "FORBIDDEN");

    // 4. Hidden site (public_visible = FALSE) must not appear in /public/roads and must return DESTINATION_UNAVAILABLE
    let op_graph_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM routing_graphs WHERE community_id = $1 AND mode = 'operational' AND published = TRUE",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    let hidden_site_id = Uuid::new_v4();
    let hidden_node_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, latitude, longitude, coords_verified, state, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Rahasia Internal', -7.618, 110.424, TRUE, 'open', FALSE, 'SIMULASI')",
    )
    .bind(hidden_site_id)
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO road_nodes (id, graph_id, label, kind, lat, lon, site_id, manual_start_allowed) VALUES ($1, $2, 'Simpul Posko Internal', 'SHELTER', -7.618, 110.424, $3, FALSE)",
    )
    .bind(hidden_node_id)
    .bind(op_graph_id)
    .bind(hidden_site_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        r#"
        INSERT INTO road_segments (id, graph_id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref)
        VALUES ($1, $2, $3, $4, '[{"lat":-7.610,"lon":110.420},{"lat":-7.618,"lon":110.424}]'::jsonb, 400, 'TWO_WAY', ARRAY['WALK','MOTORCYCLE','CAR','EMERGENCY'], 'SIMULASI')
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(op_graph_id)
    .bind(fix.op_node_a)
    .bind(hidden_node_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, roads_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/public/roads?community=komunitas-contoh&mode=operational",
        None,
        None,
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "public roads: {roads_body}");
    let hidden_site_str = hidden_site_id.to_string();
    let hidden_node_str = hidden_node_id.to_string();

    let dests = roads_body["data"]["destinations"].as_array().unwrap();
    assert!(
        !dests
            .iter()
            .any(|d| d["site_id"].as_str() == Some(hidden_site_str.as_str())),
        "hidden site leaked into public destinations: {dests:?}"
    );

    // A node bound to a non-public site must not leak label, kind, coordinates, or site_id at all.
    let hidden_node = roads_body["data"]["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|n| n["node_id"].as_str() == Some(hidden_node_str.as_str()));
    assert!(
        hidden_node.is_none(),
        "node of a non-public site leaked into the public snapshot: {hidden_node:?}"
    );
    let roads_serialized = roads_body.to_string();
    assert!(
        !roads_serialized.contains("Posko Rahasia Internal"),
        "hidden site label leaked into public snapshot: {roads_serialized}"
    );
    assert!(
        !roads_serialized.contains("-7.618"),
        "hidden site coordinates leaked into public snapshot: {roads_serialized}"
    );

    // Segments touching a hidden node must be dropped, otherwise their geometry reveals the location.
    let leaked_segments: Vec<&Value> = roads_body["data"]["segments"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|s| {
            s["from_node_id"].as_str() == Some(hidden_node_str.as_str())
                || s["to_node_id"].as_str() == Some(hidden_node_str.as_str())
        })
        .collect();
    assert!(
        leaked_segments.is_empty(),
        "segments touching a hidden node leaked geometry: {leaked_segments:?}"
    );
    assert_eq!(
        roads_body["data"]["segments"].as_array().unwrap().len(),
        4,
        "only the four public corridor segments remain: {roads_body}"
    );

    let (st, hidden_route) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": fix.op_node_a,
            "destination_site_id": hidden_site_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(hidden_route["data"]["status"], "DESTINATION_UNAVAILABLE");

    temp.cleanup().await;
}

#[tokio::test]
async fn concurrent_verify_on_same_report_allows_only_one_and_bumps_revision_once() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // Grant verify_road_report to volunteer so two distinct authorized actors race on verify.
    let (community_id, coord_acc_id, vol_mem_id): (Uuid, Uuid, Uuid) = sqlx::query_as(
        r#"
        SELECT m_vol.community_id, a_coord.id, m_vol.id
        FROM memberships m_vol
        JOIN accounts a_vol ON a_vol.id = m_vol.account_id AND a_vol.username_norm = 'vol_v06'
        JOIN memberships m_coord ON m_coord.community_id = m_vol.community_id
        JOIN accounts a_coord ON a_coord.id = m_coord.account_id AND a_coord.username_norm = 'coord_v06'
        "#,
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, mode, granted_by
        ) VALUES ($1, $2, $3, 'verify_road_report', 'operational', $4)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(vol_mem_id)
    .bind(coord_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, created) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_bd,
            "category": "CLOSED",
            "observed_at": "2026-12-11T08:15:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let report_id = created["data"]["report_id"].as_str().unwrap().to_string();

    let payload_coord = json!({
        "decision": "CLOSED",
        "expected_version": 1,
        "expected_routing_revision": 1,
        "reason": "Koordinator verifikasi penutupan segmen BD"
    });
    let payload_vol = json!({
        "decision": "CLOSED",
        "expected_version": 1,
        "expected_routing_revision": 1,
        "reason": "Relawan verifikasi penutupan segmen BD"
    });

    let verify_url = format!("/api/v1/road-reports/{report_id}/verify");
    let ((s1, b1), (s2, b2)) = tokio::join!(
        send_req(
            &app,
            Method::POST,
            &verify_url,
            Some(&fix.coord_token),
            Some(Uuid::new_v4()),
            Some(payload_coord),
        ),
        send_req(
            &app,
            Method::POST,
            &verify_url,
            Some(&fix.vol_token),
            Some(Uuid::new_v4()),
            Some(payload_vol),
        )
    );

    let (ok_body, err_st, err_body) = match (s1, s2) {
        (StatusCode::OK, st_err) => (b1, st_err, b2),
        (st_err, StatusCode::OK) => (b2, st_err, b1),
        _ => panic!("expected one 200 OK and one 409 CONFLICT, got ({s1}, {b1}) and ({s2}, {b2})"),
    };
    assert_eq!(err_st, StatusCode::CONFLICT, "loser response: {err_body}");
    let err_code = err_body["error"]["code"].as_str().unwrap_or("");
    assert!(
        matches!(err_code, "VERSION_CONFLICT" | "ROUTING_REVISION_STALE"),
        "unexpected conflict code: {err_body}"
    );
    assert_eq!(ok_body["data"]["routing_revision"], 2);

    // Atomicity & state checks in Postgres: revision bumped exactly once, single active restriction, audit & change feed written.
    let current_rev: i64 = sqlx::query_scalar(
        "SELECT routing_revision FROM routing_graphs WHERE community_id = $1 AND mode = 'operational' AND published = TRUE",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(current_rev, 2);

    let active_restrictions: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM road_restrictions WHERE segment_id = $1 AND active = TRUE",
    )
    .bind(fix.op_seg_bd)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(active_restrictions, 1);

    let audit_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM audit_records WHERE community_id = $1 AND action = 'road_report.verify'",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(audit_count, 1);

    let change_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM changes WHERE community_id = $1 AND mode = 'operational' AND entity_kind = 'road_restriction'",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(change_count, 1);

    let inbox_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM inbox_items WHERE community_id = $1 AND mode = 'operational' AND kind = 'road_restriction'",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(inbox_count, 1);

    temp.cleanup().await;
}

#[tokio::test]
async fn multi_tier_dijkstra_prefers_shorter_path_on_shared_suffix_and_ties_deterministically() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    let (community_id, coord_acc_id, op_graph_id): (Uuid, Uuid, Uuid) = sqlx::query_as(
        r#"
        SELECT g.community_id, a.id, g.id
        FROM routing_graphs g
        JOIN memberships m ON m.community_id = g.community_id
        JOIN accounts a ON a.id = m.account_id AND a.username_norm = 'coord_v06'
        WHERE g.mode = 'operational' AND g.published = TRUE
        LIMIT 1
        "#,
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    // Build @Elnathz counterexample:
    //   Start(node_s) --[seg_sx_clean, tier 0, 1000m]--> X
    //   Start(node_s) --[seg_sx_limited, tier 1, 100m]--> X
    //   X --[seg_xd_limited, tier 1, 100m]--> Dest(node_dest)
    // Both paths to Dest have max_tier == 1 (LIMITED); optimal path MUST be 100 + 100 = 200m.
    let node_s = Uuid::new_v4();
    let node_x = Uuid::new_v4();
    let node_dest = Uuid::new_v4();
    let dest_site_id = Uuid::new_v4();
    let seg_sx_clean = Uuid::new_v4();
    let seg_sx_limited = Uuid::new_v4();
    let seg_xd_limited = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, latitude, longitude, coords_verified, state, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Counterexample', -7.620, 110.430, TRUE, 'open', TRUE, 'SIMULASI')",
    )
    .bind(dest_site_id)
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    for (nid, label, kind, site_opt) in [
        (node_s, "Start Counterexample", "ASSEMBLY", None),
        (node_x, "Junction X", "JUNCTION", None),
        (
            node_dest,
            "Dest Counterexample",
            "SHELTER",
            Some(dest_site_id),
        ),
    ] {
        sqlx::query(
            "INSERT INTO road_nodes (id, graph_id, label, kind, lat, lon, site_id, manual_start_allowed) VALUES ($1, $2, $3, $4, -7.620, 110.430, $5, TRUE)",
        )
        .bind(nid)
        .bind(op_graph_id)
        .bind(label)
        .bind(kind)
        .bind(site_opt)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    for (sid, from, to, len) in [
        (seg_sx_clean, node_s, node_x, 1000i64),
        (seg_sx_limited, node_s, node_x, 100i64),
        (seg_xd_limited, node_x, node_dest, 100i64),
    ] {
        sqlx::query(
            r#"
            INSERT INTO road_segments (id, graph_id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref)
            VALUES ($1, $2, $3, $4, '[{"lat":-7.620,"lon":110.430},{"lat":-7.621,"lon":110.431}]'::jsonb, $5, 'ONE_WAY', ARRAY['WALK','MOTORCYCLE','CAR','EMERGENCY'], 'SIMULASI')
            "#,
        )
        .bind(sid)
        .bind(op_graph_id)
        .bind(from)
        .bind(to)
        .bind(len)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    for seg_id in [seg_sx_limited, seg_xd_limited] {
        sqlx::query(
            r#"
            INSERT INTO road_restrictions (id, community_id, graph_id, mode, segment_id, state, reason, actor_id, active)
            VALUES ($1, $2, $3, 'operational', $4, 'LIMITED', 'Bahu jalan sempit', $5, TRUE)
            "#,
        )
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(op_graph_id)
        .bind(seg_id)
        .bind(coord_acc_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let (st, res) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": node_s,
            "destination_site_id": dest_site_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(res["data"]["status"], "AVAILABLE", "route res: {res}");
    assert_eq!(
        res["data"]["distance_m"], 200,
        "must pick shorter (tier 1, 200m) instead of (tier 1, 1100m): {res}"
    );
    let edge_ids = res["data"]["edge_ids"].as_array().unwrap();
    assert_eq!(
        edge_ids,
        &vec![json!(seg_sx_limited), json!(seg_xd_limited)],
        "must use seg_sx_limited -> seg_xd_limited"
    );

    // Deterministic tie-breaking when two paths share identical (max_tier, total_distance_m)
    let seg_sx_tie = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO road_segments (id, graph_id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref)
        VALUES ($1, $2, $3, $4, '[{"lat":-7.620,"lon":110.430},{"lat":-7.621,"lon":110.431}]'::jsonb, 100, 'ONE_WAY', ARRAY['WALK','MOTORCYCLE','CAR','EMERGENCY'], 'SIMULASI')
        "#,
    )
    .bind(seg_sx_tie)
    .bind(op_graph_id)
    .bind(node_s)
    .bind(node_x)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        r#"
        INSERT INTO road_restrictions (id, community_id, graph_id, mode, segment_id, state, reason, actor_id, active)
        VALUES ($1, $2, $3, 'operational', $4, 'LIMITED', 'Tie test', $5, TRUE)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(op_graph_id)
    .bind(seg_sx_tie)
    .bind(coord_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (_, run1) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": node_s,
            "destination_site_id": dest_site_id,
            "profile": "WALK"
        })),
    )
    .await;
    let (_, run2) = send_req(
        &app,
        Method::POST,
        "/api/v1/public/routes/calculate",
        None,
        None,
        Some(json!({
            "community": "komunitas-contoh",
            "mode": "operational",
            "graph_version": 1,
            "routing_revision": 1,
            "start_node_id": node_s,
            "destination_site_id": dest_site_id,
            "profile": "WALK"
        })),
    )
    .await;
    assert_eq!(run1["data"]["edge_ids"], run2["data"]["edge_ids"]);
    let expected_first = seg_sx_limited.min(seg_sx_tie);
    assert_eq!(run1["data"]["edge_ids"][0], json!(expected_first));

    let _ = fix.site_a_id;
    temp.cleanup().await;
}

#[tokio::test]
async fn reporter_cannot_self_approve_own_road_report_but_distinct_reviewer_succeeds() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    let (community_id, coord_acc_id, vol_mem_id): (Uuid, Uuid, Uuid) = sqlx::query_as(
        r#"
        SELECT m_vol.community_id, a_coord.id, m_vol.id
        FROM memberships m_vol
        JOIN accounts a_vol ON a_vol.id = m_vol.account_id AND a_vol.username_norm = 'vol_v06'
        JOIN memberships m_coord ON m_coord.community_id = m_vol.community_id
        JOIN accounts a_coord ON a_coord.id = m_coord.account_id AND a_coord.username_norm = 'coord_v06'
        "#,
    )
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, mode, granted_by
        ) VALUES ($1, $2, $3, 'verify_road_report', 'operational', $4)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(vol_mem_id)
    .bind(coord_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // 1. Coordinator creates a report and attempts to verify their own report -> 403 SELF_APPROVAL_FORBIDDEN
    let (st, coord_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.coord_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T09:00:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let coord_rep_id = coord_rep["data"]["report_id"].as_str().unwrap();

    let (st, self_verify_coord) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{coord_rep_id}/verify"),
        Some(&fix.coord_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Coba verifikasi laporan sendiri"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "coord self-verify: {self_verify_coord}"
    );
    assert_eq!(
        self_verify_coord["error"]["code"],
        "SELF_APPROVAL_FORBIDDEN"
    );

    // 2. Granted volunteer creates a report and attempts to verify their own report -> 403 SELF_APPROVAL_FORBIDDEN
    let (st, vol_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.vol_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_bd,
            "category": "CLOSED",
            "observed_at": "2026-12-11T09:05:00Z"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let vol_rep_id = vol_rep["data"]["report_id"].as_str().unwrap();

    let (st, self_verify_vol) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{vol_rep_id}/verify"),
        Some(&fix.vol_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Relawan coba verifikasi laporan sendiri"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "vol self-verify: {self_verify_vol}"
    );
    assert_eq!(self_verify_vol["error"]["code"], "SELF_APPROVAL_FORBIDDEN");

    // 3. Distinct authorized reviewer (coordinator) CAN verify the volunteer's report -> 200 OK
    let (st, distinct_verify) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{vol_rep_id}/verify"),
        Some(&fix.coord_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "decision": "CLOSED",
            "expected_version": 1,
            "expected_routing_revision": 1,
            "reason": "Verifikasi independen koordinator desa"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "distinct reviewer verify: {distinct_verify}"
    );
    assert_eq!(distinct_verify["data"]["report_state"], "VERIFIED");
    assert_eq!(distinct_verify["data"]["routing_revision"], 2);

    temp.cleanup().await;
}

#[tokio::test]
async fn t_iqbal_road_photo_and_two_endorsements_auto_verify() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_corridor_fixture(&temp.pool, &app).await;

    // Invalid photo format rejected
    let (st, bad_photo) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T09:10:00Z",
            "photo_data_url": "https://example.com/not-inline.jpg"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "invalid photo format rejected: {bad_photo}"
    );

    // Citizen submits road report with compressed JPEG data URL
    let sample_photo = "data:image/jpeg;base64,/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=";
    let (st, created) = send_req(
        &app,
        Method::POST,
        "/api/v1/road-reports",
        Some(&fix.resident_token),
        Some(Uuid::new_v4()),
        Some(json!({
            "mode": "operational",
            "graph_version": 1,
            "segment_id": fix.op_seg_ab,
            "category": "CLOSED",
            "observed_at": "2026-12-11T09:11:00Z",
            "note": "Jembatan tertutup material lahar",
            "photo_data_url": sample_photo
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create with photo: {created}");
    assert_eq!(created["data"]["photo_data_url"], sample_photo);
    assert_eq!(created["data"]["endorsement_count"], 0);
    assert_eq!(created["data"]["required_endorsements"], 2);
    let report_id = created["data"]["report_id"].as_str().unwrap();

    // Community endpoint exposes unverified report to volunteer while private verify queue stays 403
    let (st, community_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/road-reports/community?mode=operational",
        Some(&fix.vol_token),
        None,
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "community feed visible before verification: {community_list}"
    );
    assert_eq!(
        community_list["data"]["items"][0]["report_id"], report_id,
        "new pending report visible in community feed"
    );

    // Self-endorsement blocked
    let (st, self_endorse) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/endorse"),
        Some(&fix.resident_token),
        None,
        Some(json!({"mode": "operational"})),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "self-endorse blocked: {self_endorse}"
    );
    assert_eq!(self_endorse["error"]["code"], "SELF_APPROVAL_FORBIDDEN");

    // 1st endorsement (volunteer) -> stays PENDING (1/2), duplicate repeat stays 1/2
    let (st, first_endorse) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/endorse"),
        Some(&fix.vol_token),
        None,
        Some(json!({"mode": "operational"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "1st endorse: {first_endorse}");
    assert_eq!(first_endorse["data"]["report"]["state"], "PENDING");
    assert_eq!(first_endorse["data"]["report"]["endorsement_count"], 1);
    assert_eq!(first_endorse["data"]["routing_revision"], 1);

    let (st, dup_endorse) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/endorse"),
        Some(&fix.vol_token),
        None,
        Some(json!({"mode": "operational"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(dup_endorse["data"]["report"]["endorsement_count"], 1);

    // 2nd endorsement (RT coordinator) -> reaches 2/2, auto-VERIFIED + activates CLOSED restriction
    let (st, second_endorse) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/road-reports/{report_id}/endorse"),
        Some(&fix.rt_coord_token),
        None,
        Some(json!({"mode": "operational"})),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "2nd endorse auto-verifies: {second_endorse}"
    );
    assert_eq!(second_endorse["data"]["report"]["state"], "VERIFIED");
    assert_eq!(second_endorse["data"]["report"]["endorsement_count"], 2);
    assert_eq!(second_endorse["data"]["routing_revision"], 2);
    assert_eq!(second_endorse["data"]["restriction"]["state"], "CLOSED");

    temp.cleanup().await;
}
