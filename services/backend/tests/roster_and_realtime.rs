use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::SigningKey;
use http_body_util::BodyExt;
use jaga_backend::{
    app_state::AppState, auth::password::hash_password_sync, build_router, config::MagmaMode,
};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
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
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = bearer {
        builder = builder.header(AUTHORIZATION, format!("Bearer {tok}"));
    }
    let req = match body {
        Some(val) => builder
            .header("content-type", "application/json")
            .body(Body::from(val.to_string()))
            .expect("build json request"),
        None => builder.body(Body::empty()).expect("build empty request"),
    };

    let resp = app
        .clone()
        .oneshot(req)
        .await
        .expect("router oneshot response");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .expect("read response body");
    let json_val = serde_json::from_slice(&bytes).unwrap_or_else(|_| json!({}));
    (status, json_val)
}

struct SeedFixture {
    community_id: Uuid,
    rt01_id: Uuid,
    hh01_id: Uuid,
    desa_token: String,
    rt01_token: String,
    resident_token: String,
}

async fn seed_base_fixture(pool: &PgPool, app: &Router) -> SeedFixture {
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Uji', TRUE)")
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
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT01-001', TRUE)")
        .bind(hh01_id)
        .bind(community_id)
        .bind(rt01_id)
        .execute(pool)
        .await
        .expect("insert hh01");

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).expect("hash password");

    let mut tokens = Vec::new();
    for (uname, role, area_id, household_id) in [
        ("desa_coord", "coordinator", None, None),
        ("rt01_coord", "coordinator", Some(rt01_id), None),
        ("warga_rt01", "resident", Some(rt01_id), Some(hh01_id)),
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
        .expect("insert account");
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area_id)
        .bind(household_id)
        .execute(pool)
        .await
        .expect("insert membership");

        let (st, body) = send_req(
            app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        assert_eq!(st, StatusCode::OK, "login failed for {uname}: {body}");
        tokens.push(
            body["data"]["access_token"]
                .as_str()
                .expect("access_token")
                .to_string(),
        );
    }

    SeedFixture {
        community_id,
        rt01_id,
        hh01_id,
        desa_token: tokens[0].clone(),
        rt01_token: tokens[1].clone(),
        resident_token: tokens[2].clone(),
    }
}

#[tokio::test]
async fn member_can_submit_and_coordinator_can_review_family_request_once() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_base_fixture(&temp.pool, &app).await;
    let id = Uuid::new_v4();
    let path = "/api/v1/family-roster-requests";
    let payload =
        json!({"id": id, "mode": "operational", "proposed_name": "Siti", "age_band": "ADULT"});
    for _ in 0..2 {
        let (status, row) = send_req(
            &app,
            Method::POST,
            path,
            Some(&fix.resident_token),
            Some(payload.clone()),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{row}");
        assert_eq!(row["data"]["status"], "PENDING");
    }
    let review = format!("{path}/{id}/review");
    let payload = json!({"mode": "operational", "accept": true});
    let (status, _) = send_req(
        &app,
        Method::POST,
        &review,
        Some(&fix.resident_token),
        Some(payload.clone()),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    for _ in 0..2 {
        let (status, row) = send_req(
            &app,
            Method::POST,
            &review,
            Some(&fix.rt01_token),
            Some(payload.clone()),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{row}");
        assert_eq!(row["data"]["status"], "ACCEPTED");
    }
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM residents WHERE household_id = $1 AND display_name = 'Siti'",
    )
    .bind(fix.hh01_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(count, 1);
    let (_, list) = send_req(
        &app,
        Method::GET,
        &format!("{path}?mode=operational"),
        Some(&fix.resident_token),
        None,
    )
    .await;
    assert_eq!(list["data"][0]["status"], "ACCEPTED");
    let (_, drills) = send_req(
        &app,
        Method::GET,
        &format!("{path}?mode=drill"),
        Some(&fix.resident_token),
        None,
    )
    .await;
    assert_eq!(drills["data"], json!([]));
    temp.cleanup().await;
}

#[tokio::test]
async fn roster_crud_scope_and_deterministic_priority_override() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_base_fixture(&temp.pool, &app).await;

    // 1. Desa coordinator creates RT 02
    let (st, area_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/areas",
        Some(&fix.desa_token),
        Some(json!({ "kind": "RT", "label": "RT 02" })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create area: {area_body}");
    let rt02_id = area_body["data"]["id"].as_str().expect("rt02 id");

    // 2. RT 01 coordinator is forbidden from creating a household in RT 02
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/households",
        Some(&fix.rt01_token),
        Some(json!({ "area_id": rt02_id, "local_code": "RT02-999" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 3. Desa coordinator creates household & unassessed resident in RT 02
    let (st, hh_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/households",
        Some(&fix.desa_token),
        Some(json!({
            "area_id": rt02_id,
            "local_code": "RT02-001",
            "roster_source": "pendataan_uji"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create household: {hh_body}");
    let hh_id = hh_body["data"]["id"].as_str().expect("hh_id");

    let (st, res_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/residents",
        Some(&fix.desa_token),
        Some(json!({
            "household_id": hh_id,
            "display_name": "Warga Simulasi RT02",
            "age_band": "ELDERLY",
            "mark_assessed": false
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create resident: {res_body}");
    assert_eq!(res_body["data"]["priority_band"], "UNASSESSED");
    let res_id = res_body["data"]["id"].as_str().expect("res_id");

    let profile = format!("/api/v1/residents/{res_id}/profile");
    let edit = json!({
        "expected_version": res_body["data"]["version"], "display_name": "Siti",
        "age_band": "ADULT", "need_codes": ["mobility_support"], "mark_assessed": true,
    });
    let (status, _) = send_req(
        &app,
        Method::POST,
        &profile,
        Some(&fix.rt01_token),
        Some(edit.clone()),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, saved) = send_req(
        &app,
        Method::POST,
        &profile,
        Some(&fix.desa_token),
        Some(edit.clone()),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "update resident profile: {saved}");
    let row: (String, String) =
        sqlx::query_as("SELECT display_name, age_band FROM residents WHERE id::text = $1")
            .bind(res_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert_eq!(row, ("Siti".into(), "ADULT".into()));
    let (status, _) = send_req(
        &app,
        Method::POST,
        &profile,
        Some(&fix.desa_token),
        Some(edit),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);

    // 4. Resident in RT 01 cannot view RT 02 resident's needs or priority
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&fix.resident_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 5. Adding verified mobility_support recomputes deterministic priority to ASSISTANCE_PRIORITY
    let (st, need_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&fix.desa_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_verified",
            "state": "verified"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "upsert need: {need_body}");

    let (st, prio_body) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/residents/{res_id}/priority"),
        Some(&fix.desa_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "get priority: {prio_body}");
    assert_eq!(prio_body["data"]["band"], "ASSISTANCE_PRIORITY");
    assert_eq!(prio_body["data"]["is_override"], false);

    // 6. Staff override sets URGENT_REVIEW with reason & future expiry while preserving computed_band
    let expires_at = (OffsetDateTime::now_utc() + time::Duration::hours(24))
        .format(&Rfc3339)
        .expect("format rfc3339");
    let (st, ov_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/priority/override"),
        Some(&fix.desa_token),
        Some(json!({
            "band": "URGENT_REVIEW",
            "override_reason": "Perlu tinjauan langsung petugas lapangan",
            "override_expires_at": expires_at
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "override priority: {ov_body}");
    assert_eq!(ov_body["data"]["band"], "URGENT_REVIEW");
    assert_eq!(ov_body["data"]["computed_band"], "ASSISTANCE_PRIORITY");
    assert_eq!(ov_body["data"]["is_override"], true);

    temp.cleanup().await;
}

#[tokio::test]
async fn sync_pull_opaque_cursor_pagination_and_epoch_reset() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_base_fixture(&temp.pool, &app).await;

    // Create 3 changes (area + household + resident)
    let (st, area_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/areas",
        Some(&fix.desa_token),
        Some(json!({ "kind": "RT", "label": "RT 04" })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let rt04_id = area_body["data"]["id"].as_str().expect("rt04 id");

    let (st, hh_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/households",
        Some(&fix.desa_token),
        Some(json!({ "area_id": rt04_id, "local_code": "RT04-001" })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let hh_id = hh_body["data"]["id"].as_str().expect("hh_id");

    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/residents",
        Some(&fix.desa_token),
        Some(json!({
            "household_id": hh_id,
            "display_name": "Warga Pull Uji",
            "mark_assessed": true
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);

    // First page: limit=2
    let (st, page1) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/pull?mode=operational&limit=2",
        Some(&fix.desa_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "pull page1: {page1}");
    assert_eq!(page1["data"]["items"].as_array().expect("items").len(), 2);
    assert_eq!(page1["data"]["has_more"], true);
    assert!(page1["data"]["items"][0]["entity"].is_object());
    let cursor1 = page1["data"]["next_cursor"]
        .as_str()
        .expect("next_cursor")
        .to_string();

    // Second page using opaque cursor
    let (st, page2) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor1}&limit=2"),
        Some(&fix.desa_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "pull page2: {page2}");
    assert_eq!(page2["data"]["items"].as_array().expect("items").len(), 1);
    assert_eq!(page2["data"]["has_more"], false);
    assert_eq!(
        page2["data"]["items"][0]["entity"]["display_name"],
        "Warga Pull Uji"
    );

    // Bump membership scope_epoch -> old cursor must return 409 CURSOR_RESET_REQUIRED
    sqlx::query("UPDATE memberships SET scope_epoch = scope_epoch + 1 WHERE community_id = $1")
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .expect("bump scope_epoch");

    let (st, err_body) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor1}&limit=2"),
        Some(&fix.desa_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT, "expected 409: {err_body}");
    assert_eq!(err_body["error"]["code"], "CURSOR_RESET_REQUIRED");

    temp.cleanup().await;
}

#[tokio::test]
async fn durable_inbox_scope_and_sse_stream_hints() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state.clone());
    let fix = seed_base_fixture(&temp.pool, &app).await;

    // Seed two inbox items: one in RT 01, one in a separate RT 09
    let rt09_id = Uuid::new_v4();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 09', TRUE)")
        .bind(rt09_id)
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .expect("insert rt09");

    let inbox_rt01 = Uuid::new_v4();
    let inbox_rt09 = Uuid::new_v4();
    for (id, area_id) in [(inbox_rt01, fix.rt01_id), (inbox_rt09, rt09_id)] {
        sqlx::query(
            r#"
            INSERT INTO inbox_items (
                id, community_id, mode, kind, audience_role, audience_area_id,
                ref_entity_kind, ref_entity_id, change_seq
            )
            VALUES ($1, $2, 'operational', 'review', 'coordinator', $3, 'task', $4, 1)
            "#,
        )
        .bind(id)
        .bind(fix.community_id)
        .bind(area_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .expect("insert inbox item");
    }

    // RT 01 coordinator sees only RT 01 inbox item
    let (st, inbox_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/inbox?mode=operational",
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "list inbox: {inbox_body}");
    let items = inbox_body["data"]["items"].as_array().expect("items");
    assert_eq!(items.len(), 1);
    assert_eq!(items[0]["id"], inbox_rt01.to_string());
    assert_eq!(inbox_body["data"]["unread_count"], 1);

    // RT 01 coordinator gets 404 when trying to mark RT 09 inbox item read
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/inbox/{inbox_rt09}/read"),
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::NOT_FOUND);

    // Mark RT 01 inbox item read
    let (st, read_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/inbox/{inbox_rt01}/read"),
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "mark read: {read_body}");
    assert_eq!(read_body["data"]["is_read"], true);

    // Trigger a change via roster endpoint, then connect to SSE stream with since=0
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/households",
        Some(&fix.rt01_token),
        Some(json!({ "area_id": fix.rt01_id, "local_code": "RT01-SSE" })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);

    let req = Request::builder()
        .method(Method::GET)
        .uri("/api/v1/stream?mode=operational&since=0")
        .header(AUTHORIZATION, format!("Bearer {}", fix.rt01_token))
        .body(Body::empty())
        .expect("sse request");
    let resp = app.clone().oneshot(req).await.expect("sse response");
    assert_eq!(resp.status(), StatusCode::OK);
    let content_type = resp
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    assert!(
        content_type.starts_with("text/event-stream"),
        "expected text/event-stream, got {content_type}"
    );

    let mut body = resp.into_body();
    let frame1 = tokio::time::timeout(Duration::from_secs(2), body.frame())
        .await
        .expect("frame1 timeout")
        .expect("frame1 present")
        .expect("frame1 ok");
    let text1 = String::from_utf8_lossy(frame1.data_ref().expect("data1")).to_string();
    assert!(text1.contains("event: connected"), "frame1: {text1}");

    let frame2 = tokio::time::timeout(Duration::from_secs(2), body.frame())
        .await
        .expect("frame2 timeout")
        .expect("frame2 present")
        .expect("frame2 ok");
    let text2 = String::from_utf8_lossy(frame2.data_ref().expect("data2")).to_string();
    assert!(text2.contains("event: invalidate"), "frame2: {text2}");
    // Verify no PII in SSE hint
    assert!(
        !text2.contains("RT01-SSE"),
        "SSE must not leak entity payload"
    );

    // Publish a live broadcast hint and verify stream receives it
    state.notify_invalidate(fix.community_id, "operational", 99, "cycle", None);
    let frame3 = tokio::time::timeout(Duration::from_secs(2), body.frame())
        .await
        .expect("frame3 timeout")
        .expect("frame3 present")
        .expect("frame3 ok");
    let text3 = String::from_utf8_lossy(frame3.data_ref().expect("data3")).to_string();
    assert!(text3.contains("event: invalidate"), "frame3: {text3}");
    assert!(text3.contains("\"seq\":99"), "frame3: {text3}");

    temp.cleanup().await;
}

#[tokio::test]
async fn inbox_pull_filters_audience_and_syncs_read_only_to_the_requesting_device() {
    let temp = TempDb::create().await;
    let app = build_router(AppState::new(temp.pool.clone(), MagmaMode::Fixture));
    let fix = seed_base_fixture(&temp.pool, &app).await;
    let (status, second_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "rt01_coord", "password": "JagaTest2026!Secure"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{second_login}");
    let second_token = second_login["data"]["access_token"].as_str().unwrap();
    for (index, token) in [fix.rt01_token.as_str(), second_token]
        .into_iter()
        .enumerate()
    {
        let key = SigningKey::from_bytes(&[7 + index as u8; 32]);
        let (status, provision) = send_req(
            &app,
            Method::POST,
            "/api/v1/devices/provision",
            Some(token),
            Some(json!({
                "key_id": Uuid::new_v4(),
                "public_key_b64": URL_SAFE_NO_PAD.encode(key.verifying_key().to_bytes()),
                "label": format!("fixture-{index}")
            })),
        )
        .await;
        assert_eq!(status, StatusCode::CREATED, "{provision}");
    }

    let membership_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM memberships WHERE community_id = $1 AND area_id = $2 AND role = 'coordinator'",
    )
    .bind(fix.community_id)
    .bind(fix.rt01_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    let (status, initial) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap",
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{initial}");
    let cursor = initial["data"]["cursor"].as_str().unwrap();

    let visible_id = Uuid::new_v4();
    for (id, mode, role) in [
        (Uuid::new_v4(), "operational", "volunteer"),
        (Uuid::new_v4(), "drill", "coordinator"),
        (visible_id, "operational", "coordinator"),
    ] {
        sqlx::query(
            "INSERT INTO inbox_items (id, community_id, mode, kind, audience_role, audience_membership_id, audience_area_id, ref_entity_kind, ref_entity_id)
            VALUES ($1, $2, $3, 'assignment', $4, $5, $6, 'task', $7)",
        )
        .bind(id)
        .bind(fix.community_id)
        .bind(mode)
        .bind(role)
        .bind(membership_id)
        .bind(fix.rt01_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    let (status, pulled) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}&limit=1"),
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{pulled}");
    assert_eq!(pulled["data"]["has_more"], false);
    let items = pulled["data"]["items"].as_array().unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0]["entity_kind"], "inbox_item");
    assert_eq!(items[0]["entity_id"], visible_id.to_string());
    assert!(items[0]["entity"]["read_at"].is_null());

    let (status, snapshot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap",
        Some(second_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{snapshot}");
    assert_eq!(snapshot["data"]["counts"]["unread_inbox_items"], 1);
    assert_eq!(
        snapshot["data"]["snapshot"]["inbox_items"],
        json!([items[0]["entity"]])
    );

    let (status, marked) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/inbox/{visible_id}/read"),
        Some(&fix.rt01_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{marked}");
    assert_eq!(marked["data"]["persisted_server_side"], true);
    let read_cursor = snapshot["data"]["cursor"].as_str().unwrap();
    let uri = format!("/api/v1/sync/pull?cursor={read_cursor}");
    let (status, first_device) =
        send_req(&app, Method::GET, &uri, Some(&fix.rt01_token), None).await;
    assert_eq!(status, StatusCode::OK, "{first_device}");
    let read_items = first_device["data"]["items"].as_array().unwrap();
    assert_eq!(read_items.len(), 1);
    assert_eq!(read_items[0]["entity_id"], visible_id.to_string());
    assert!(read_items[0]["entity"]["read_at"].is_string());

    let (status, second_device) = send_req(&app, Method::GET, &uri, Some(second_token), None).await;
    assert_eq!(status, StatusCode::OK, "{second_device}");
    assert_eq!(second_device["data"]["items"], json!([]));

    temp.cleanup().await;
}

#[tokio::test]
async fn resident_need_verification_requires_authorized_coordinator() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_base_fixture(&temp.pool, &app).await;

    // Seed a volunteer account scoped to RT 01
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).expect("hash password");
    let vol_acc_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'relawan_rt01', $2, FALSE)",
    )
    .bind(vol_acc_id)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .expect("insert volunteer account");
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, 'volunteer', $4, NULL, TRUE)",
    )
    .bind(Uuid::new_v4())
    .bind(vol_acc_id)
    .bind(fix.community_id)
    .bind(fix.rt01_id)
    .execute(&temp.pool)
    .await
    .expect("insert volunteer membership");

    let (st, vol_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "relawan_rt01", "password": pw })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "volunteer login: {vol_login}");
    let vol_token = vol_login["data"]["access_token"]
        .as_str()
        .expect("vol access_token")
        .to_string();

    // Create a resident in RT 01 household
    let hh_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM households WHERE community_id = $1 AND local_code = 'RT01-001'",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .expect("fetch rt01 household");

    let (st, res_body) = send_req(
        &app,
        Method::POST,
        "/api/v1/residents",
        Some(&fix.rt01_token),
        Some(json!({
            "household_id": hh_id,
            "display_name": "Warga RT01 Uji Verifikasi",
            "age_band": "ADULT"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create resident: {res_body}");
    let res_id = res_body["data"]["id"].as_str().expect("res_id");

    // 1. Volunteer MUST be forbidden from setting state='verified'
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&vol_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_observed",
            "state": "verified"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Volunteer MUST be forbidden from setting state='resolved'
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&vol_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_observed",
            "state": "resolved"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 3. Volunteer MUST be forbidden from using source_method='staff_verified'
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&vol_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_verified",
            "state": "reported"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 4. Volunteer MAY record field observation as 'reported' (reviewed_by/at stay null)
    let (st, obs_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&vol_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_observed",
            "state": "reported"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "volunteer report: {obs_body}");
    assert_eq!(obs_body["data"]["state"], "reported");
    assert!(obs_body["data"]["reviewed_by"].is_null());
    assert!(obs_body["data"]["reviewed_at"].is_null());

    // 5. Resident MUST still be forbidden from verifying or using staff_observed
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&fix.resident_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "self_report",
            "state": "verified"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 6. Authorized RT 01 coordinator MAY verify and records reviewed_by + reviewed_at
    let (st, ver_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&fix.rt01_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_verified",
            "state": "verified"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "coordinator verify: {ver_body}");
    assert_eq!(ver_body["data"]["state"], "verified");
    assert!(!ver_body["data"]["reviewed_by"].is_null());
    assert!(!ver_body["data"]["reviewed_at"].is_null());

    // 7. Authorized coordinator MAY resolve and preserves reviewer metadata
    let (st, resolved_body) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/residents/{res_id}/needs"),
        Some(&fix.rt01_token),
        Some(json!({
            "need_code": "mobility_support",
            "source_method": "staff_verified",
            "state": "resolved"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "coordinator resolve: {resolved_body}");
    assert_eq!(resolved_body["data"]["state"], "resolved");
    assert!(!resolved_body["data"]["reviewed_by"].is_null());
    assert!(!resolved_body["data"]["reviewed_at"].is_null());

    temp.cleanup().await;
}
