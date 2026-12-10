use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
use jaga_backend::{
    app_state::AppState,
    auth::password::hash_password_sync,
    build_router,
    config::MagmaMode,
    magma::{record_report_version_if_changed, Freshness, NormalizedReport},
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

async fn login_user(app: &Router, username: &str, password: &str) -> String {
    let (status, body) = send_req(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({
            "username": username,
            "password": password,
            "device_label": "test-device"
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "login failed: {body}");
    body["data"]["access_token"]
        .as_str()
        .expect("access_token string")
        .to_string()
}

struct SeedIds {
    community_id: Uuid,
    rt01_id: Uuid,
    rt03_id: Uuid,
    hh_rt01_a: Uuid,
    hh_rt01_b: Uuid,
    hh_rt03_a: Uuid,
    volcano_id: Uuid,
    coord_account_id: Uuid,
}

async fn seed_test_fixture(pool: &PgPool) -> SeedIds {
    let password_hash = hash_password_sync("JagaTestPass2026!").expect("hash test password");
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh_rt01_a = Uuid::new_v4();
    let hh_rt01_b = Uuid::new_v4();
    let hh_rt03_a = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let coord_account_id = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Uji', TRUE)")
        .bind(community_id)
        .execute(pool)
        .await
        .expect("insert community");

    for (area_id, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query(
            "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)",
        )
        .bind(area_id)
        .bind(community_id)
        .bind(label)
        .execute(pool)
        .await
        .expect("insert area");
    }

    for (hh_id, area_id, code) in [
        (hh_rt01_a, rt01_id, "RT01-001"),
        (hh_rt01_b, rt01_id, "RT01-002"),
        (hh_rt03_a, rt03_id, "RT03-001"),
    ] {
        sqlx::query(
            "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)",
        )
        .bind(hh_id)
        .bind(community_id)
        .bind(area_id)
        .bind(code)
        .execute(pool)
        .await
        .expect("insert household");
    }

    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-merapi-uji', 'fixture', 'Gunung Uji (SIMULASI)')",
    )
    .bind(volcano_id)
    .execute(pool)
    .await
    .expect("insert volcano");

    let rt01_acc = Uuid::new_v4();
    let res_acc = Uuid::new_v4();

    for (acc_id, uname, role, area_opt, hh_opt) in [
        (coord_account_id, "koor_desa", "coordinator", None, None),
        (rt01_acc, "koor_rt01", "coordinator", Some(rt01_id), None),
        (
            res_acc,
            "warga_rt01",
            "resident",
            Some(rt01_id),
            Some(hh_rt01_a),
        ),
    ] {
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&password_hash)
        .execute(pool)
        .await
        .expect("insert account");

        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(Uuid::new_v4())
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area_opt)
        .bind(hh_opt)
        .execute(pool)
        .await
        .expect("insert membership");
    }

    SeedIds {
        community_id,
        rt01_id,
        rt03_id,
        hh_rt01_a,
        hh_rt01_b,
        hh_rt03_a,
        volcano_id,
        coord_account_id,
    }
}

fn sample_report(source_report_id: &str, recommendation: &str) -> NormalizedReport {
    NormalizedReport {
        source_key: "sim-merapi-uji".to_string(),
        volcano_name: "Gunung Uji (SIMULASI)".to_string(),
        source_report_id: Some(source_report_id.to_string()),
        source_revision_key: None,
        title: Some("Laporan Uji".to_string()),
        level_raw: Some("Level III (Siaga)".to_string()),
        recommendation_raw: Some(recommendation.to_string()),
        issued_at: Some("2026-12-10T06:00:00Z".to_string()),
        updated_at: Some("2026-12-10T06:00:00Z".to_string()),
        source_url: None,
        source_attribution: "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG",
        disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
        freshness: Freshness::Partial,
        mode: "fixture",
    }
}

#[tokio::test]
async fn t05_report_version_idempotency_and_endpoints() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let ids = seed_test_fixture(&db.pool).await;
    let app = build_router(state);

    let report_a = sample_report("rep-A", "Jauhi radius 5 km dari puncak.");
    let (id_a1, seq_a1, created_a1) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &report_a)
            .await
            .expect("insert report A");
    assert_eq!(seq_a1, 1);
    assert!(created_a1);

    // Same report again -> idempotent no-op
    let (id_a_dup, seq_a_dup, created_a_dup) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &report_a)
            .await
            .expect("duplicate report A");
    assert_eq!(id_a_dup, id_a1);
    assert_eq!(seq_a_dup, 1);
    assert!(!created_a_dup);

    // Recommendation changed, level unchanged -> v2 created
    let report_b = sample_report("rep-B", "Perluas radius aman menjadi 7 km.");
    let (id_b, seq_b, created_b) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &report_b)
            .await
            .expect("insert report B");
    assert_ne!(id_b, id_a1);
    assert_eq!(seq_b, 2);
    assert!(created_b);

    // A -> B -> A must create distinct v3 (chronology preserved)
    let (id_a3, seq_a3, created_a3) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &report_a)
            .await
            .expect("re-insert report A as v3");
    assert_ne!(id_a3, id_a1);
    assert_ne!(id_a3, id_b);
    assert_eq!(seq_a3, 3);
    assert!(created_a3);

    let token = login_user(&app, "koor_desa", "JagaTestPass2026!").await;
    let (st_list, body_list) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/reports?volcano_id={}", ids.volcano_id),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(st_list, StatusCode::OK, "list reports: {body_list}");
    let items = body_list["data"].as_array().expect("reports array");
    assert_eq!(items.len(), 3);
    assert_eq!(items[0]["version_seq"], 3);
    assert_eq!(items[0]["is_current"], true);
    assert_eq!(items[0]["is_historical"], false);
    assert_eq!(items[1]["is_current"], false);
    assert_eq!(items[1]["is_historical"], true);
    assert_eq!(
        items[0]["disclaimer"],
        "JAGA bukan kanal peringatan resmi PVMBG"
    );

    let (st_detail, body_detail) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/reports/{id_b}"),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(st_detail, StatusCode::OK);
    assert_eq!(body_detail["data"]["version_seq"], 2);
    assert_eq!(body_detail["data"]["is_current"], false);
    assert_eq!(body_detail["data"]["is_historical"], true);
    assert_eq!(
        body_detail["data"]["recommendation_raw"],
        "Perluas radius aman menjadi 7 km."
    );

    // Delayed older report (05:00 < 06:00) gets out_of_order_chronology, does NOT become current head
    let mut delayed_report = sample_report("rep-delayed", "Imbauan tertunda 05:00.");
    delayed_report.issued_at = Some("2026-12-10T05:00:00Z".to_string());
    delayed_report.updated_at = Some("2026-12-10T05:00:00Z".to_string());
    let (id_delayed, seq_delayed, _) = record_report_version_if_changed(
        &db.pool,
        ids.volcano_id,
        MagmaMode::Fixture,
        &delayed_report,
    )
    .await
    .expect("insert delayed report");
    assert_eq!(seq_delayed, 4);

    let (st_list2, body_list2) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/reports?volcano_id={}", ids.volcano_id),
        Some(&token),
        None,
    )
    .await;
    assert_eq!(st_list2, StatusCode::OK);
    let items2 = body_list2["data"].as_array().expect("reports2 array");
    assert_eq!(items2[0]["id"], id_a3.to_string());
    assert_eq!(items2[0]["is_current"], true);
    let delayed_item = items2
        .iter()
        .find(|x| x["id"] == id_delayed.to_string())
        .expect("delayed item present");
    assert_eq!(delayed_item["is_current"], false);
    assert_eq!(delayed_item["is_historical"], true);
    assert_eq!(
        delayed_item["quality_flags"],
        json!(["out_of_order_chronology"])
    );

    // Opening cycle with delayed/non-current report rejected by default (409 HISTORICAL_REPORT_REQUIRES_OVERRIDE)
    let (st_rej_delayed, body_rej_delayed) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&token),
        Some(json!({ "report_version_id": id_delayed })),
    )
    .await;
    assert_eq!(st_rej_delayed, StatusCode::CONFLICT);
    assert_eq!(
        body_rej_delayed["error"]["code"],
        "HISTORICAL_REPORT_REQUIRES_OVERRIDE"
    );

    // Opening cycle with current head succeeds; superseding with historical v2 rejected without override, allowed with audit override
    let (st_open_ok, body_open_ok) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&token),
        Some(json!({ "report_version_id": id_a3 })),
    )
    .await;
    assert_eq!(st_open_ok, StatusCode::CREATED);
    let cyc_id = body_open_ok["data"]["id"].as_str().unwrap();

    let (st_sup_rej, body_sup_rej) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cyc_id}/supersede"),
        Some(&token),
        Some(json!({
            "expected_version": 1,
            "report_version_id": id_b
        })),
    )
    .await;
    assert_eq!(st_sup_rej, StatusCode::CONFLICT);
    assert_eq!(
        body_sup_rej["error"]["code"],
        "HISTORICAL_REPORT_REQUIRES_OVERRIDE"
    );

    let (st_sup_ov, body_sup_ov) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cyc_id}/supersede"),
        Some(&token),
        Some(json!({
            "expected_version": 1,
            "report_version_id": id_b,
            "allow_historical_override": true,
            "override_reason": "Kembali ke v2 atas arahan BPBD"
        })),
    )
    .await;
    assert_eq!(st_sup_ov, StatusCode::CREATED);
    let new_cyc_id = Uuid::parse_str(
        body_sup_ov["data"]["new_cycle"]["id"]
            .as_str()
            .expect("new cycle id"),
    )
    .expect("valid uuid");
    let old_cyc_uuid = Uuid::parse_str(cyc_id).expect("valid old cycle uuid");

    let supersede_audit_reason: Option<String> = sqlx::query_scalar(
        "SELECT reason FROM audit_records WHERE action = 'cycle.supersede' AND entity_id = $1 ORDER BY server_at DESC LIMIT 1",
    )
    .bind(old_cyc_uuid)
    .fetch_one(&db.pool)
    .await
    .expect("fetch supersede audit");
    assert!(supersede_audit_reason.is_some());

    let override_audit_reason: Option<String> = sqlx::query_scalar(
        "SELECT reason FROM audit_records WHERE action = 'cycle.open' AND entity_id = $1 ORDER BY server_at DESC LIMIT 1",
    )
    .bind(new_cyc_id)
    .fetch_one(&db.pool)
    .await
    .expect("fetch historical override audit on superseded new cycle");
    assert_eq!(
        override_audit_reason.as_deref(),
        Some("historical_override: Kembali ke v2 atas arahan BPBD")
    );

    db.cleanup().await;
}

#[tokio::test]
async fn t05_concurrent_open_cycle_allows_only_one() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let ids = seed_test_fixture(&db.pool).await;
    let app = build_router(state);

    let report_a = sample_report("rep-concurrent", "Siapkan jalur evakuasi.");
    let (rep_id, _, _) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &report_a)
            .await
            .expect("insert report");

    let token = login_user(&app, "koor_desa", "JagaTestPass2026!").await;
    let payload = json!({
        "report_version_id": rep_id,
        "mode": "operational",
        "local_note": "Pembukaan siklus awal"
    });

    let ((st1, body1), (st2, body2)) = tokio::join!(
        send_req(
            &app,
            Method::POST,
            "/api/v1/cycles",
            Some(&token),
            Some(payload.clone())
        ),
        send_req(
            &app,
            Method::POST,
            "/api/v1/cycles",
            Some(&token),
            Some(payload)
        ),
    );

    let outcomes = [(st1, body1), (st2, body2)];
    let created_count = outcomes
        .iter()
        .filter(|(s, _)| *s == StatusCode::CREATED)
        .count();
    let conflict_count = outcomes
        .iter()
        .filter(|(s, b)| *s == StatusCode::CONFLICT && b["error"]["code"] == "OPEN_CYCLE_EXISTS")
        .count();

    assert_eq!(created_count, 1, "expected 1 created: {outcomes:?}");
    assert_eq!(
        conflict_count, 1,
        "expected 1 OPEN_CYCLE_EXISTS: {outcomes:?}"
    );

    db.cleanup().await;
}

#[tokio::test]
async fn t05_snapshot_supersede_dashboard_isolation_and_scope() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let ids = seed_test_fixture(&db.pool).await;
    let app = build_router(state);

    let rep_v1 = sample_report("rep-v1", "Imbauan v1.");
    let (rep_v1_id, _, _) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &rep_v1)
            .await
            .expect("insert v1");

    let desa_token = login_user(&app, "koor_desa", "JagaTestPass2026!").await;
    let rt01_token = login_user(&app, "koor_rt01", "JagaTestPass2026!").await;
    let warga_token = login_user(&app, "warga_rt01", "JagaTestPass2026!").await;

    // Authorization guards
    let (st_warga_dash, _) = send_req(
        &app,
        Method::GET,
        "/api/v1/dashboard",
        Some(&warga_token),
        None,
    )
    .await;
    assert_eq!(st_warga_dash, StatusCode::FORBIDDEN);

    let (st_rt_open, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&rt01_token),
        Some(json!({ "report_version_id": rep_v1_id })),
    )
    .await;
    assert_eq!(st_rt_open, StatusCode::FORBIDDEN);

    // Open operational cycle v1 -> frozen snapshot of 3 households (2 in RT 01, 1 in RT 03)
    let (st_open, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&desa_token),
        Some(json!({
            "report_version_id": rep_v1_id,
            "mode": "operational",
            "local_note": "Siklus v1"
        })),
    )
    .await;
    assert_eq!(st_open, StatusCode::CREATED, "open cycle: {body_open}");
    let cycle_v1_id = Uuid::parse_str(body_open["data"]["id"].as_str().expect("cycle v1 id"))
        .expect("valid uuid");
    assert_eq!(body_open["data"]["snapshot_households"], 3);

    // Insert 1 acknowledgement in v1 + 1 OPEN help_request in RT 01
    sqlx::query(
        r#"
        INSERT INTO acknowledgements (id, community_id, cycle_id, household_id, report_version_id, event_id, channel, confirmation_method, actor_id)
        VALUES ($1, $2, $3, $4, $5, $6, 'app', 'self', $7)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(ids.community_id)
    .bind(cycle_v1_id)
    .bind(ids.hh_rt01_a)
    .bind(rep_v1_id)
    .bind(Uuid::new_v4())
    .bind(ids.coord_account_id)
    .execute(&db.pool)
    .await
    .expect("insert v1 ack");

    sqlx::query(
        r#"
        INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, cycle_id, category, status, created_by, created_event_id)
        VALUES ($1, $2, 'operational', 'household', $3, $4, 'transport', 'OPEN', $5, $6)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(ids.community_id)
    .bind(ids.hh_rt01_a)
    .bind(cycle_v1_id)
    .bind(ids.coord_account_id)
    .bind(Uuid::new_v4())
    .execute(&db.pool)
    .await
    .expect("insert open help request");

    // New official report v2 arrives -> active cycle needs version review
    let rep_v2 = sample_report("rep-v2", "Imbauan v2 diperketat.");
    let (rep_v2_id, _, _) =
        record_report_version_if_changed(&db.pool, ids.volcano_id, MagmaMode::Fixture, &rep_v2)
            .await
            .expect("insert v2");

    let (st_dash1, body_dash1) = send_req(
        &app,
        Method::GET,
        "/api/v1/dashboard",
        Some(&desa_token),
        None,
    )
    .await;
    assert_eq!(st_dash1, StatusCode::OK, "dash1: {body_dash1}");
    assert_eq!(body_dash1["data"]["needs_version_review"], true);
    assert_eq!(body_dash1["data"]["cycle"]["total_households"], 3);
    assert_eq!(body_dash1["data"]["cycle"]["confirmed_households"], 1);
    assert_eq!(body_dash1["data"]["assistance"]["open_requests"], 1);

    // Deactivate 1 household in RT 01 BEFORE superseding
    sqlx::query("UPDATE households SET active = FALSE WHERE id = $1")
        .bind(ids.hh_rt01_b)
        .execute(&db.pool)
        .await
        .expect("deactivate hh_rt01_b");

    // Supersede v1 -> v2
    let (st_sup, body_sup) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cycle_v1_id}/supersede"),
        Some(&desa_token),
        Some(json!({
            "expected_version": 1,
            "report_version_id": rep_v2_id,
            "local_note": "Update ke v2",
            "reason": "Pembaruan laporan v2"
        })),
    )
    .await;
    assert_eq!(st_sup, StatusCode::CREATED, "supersede: {body_sup}");
    assert_eq!(body_sup["data"]["superseded_version"], 2);
    let cycle_v2_id = Uuid::parse_str(
        body_sup["data"]["new_cycle"]["id"]
            .as_str()
            .expect("cycle v2 id"),
    )
    .expect("valid uuid");
    assert_eq!(body_sup["data"]["new_cycle"]["snapshot_households"], 2);
    assert_eq!(body_sup["data"]["new_cycle"]["status"], "OPEN");

    // Operational dashboard now reflects v2: 2 active households, 0 confirmed (no ack inheritance), open help request persists!
    let (st_dash2, body_dash2) = send_req(
        &app,
        Method::GET,
        "/api/v1/dashboard",
        Some(&desa_token),
        None,
    )
    .await;
    assert_eq!(st_dash2, StatusCode::OK);
    assert_eq!(body_dash2["data"]["needs_version_review"], false);
    assert_eq!(body_dash2["data"]["cycle"]["id"], cycle_v2_id.to_string());
    assert_eq!(body_dash2["data"]["cycle"]["total_households"], 2);
    assert_eq!(body_dash2["data"]["cycle"]["confirmed_households"], 0);
    assert_eq!(body_dash2["data"]["assistance"]["open_requests"], 1);

    // Historical cycle_id query preserves frozen v1 snapshot (3 households, 1 confirmed)
    let (st_hist, body_hist) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/dashboard?cycle_id={cycle_v1_id}"),
        Some(&desa_token),
        None,
    )
    .await;
    assert_eq!(st_hist, StatusCode::OK);
    assert_eq!(body_hist["data"]["cycle"]["status"], "CLOSED");
    assert_eq!(
        body_hist["data"]["cycle"]["superseded_by"],
        cycle_v2_id.to_string()
    );
    assert_eq!(body_hist["data"]["cycle"]["total_households"], 3);
    assert_eq!(body_hist["data"]["cycle"]["confirmed_households"], 1);

    // Drill mode isolated from operational
    let (st_drill, body_drill) = send_req(
        &app,
        Method::GET,
        "/api/v1/dashboard?mode=drill",
        Some(&desa_token),
        None,
    )
    .await;
    assert_eq!(st_drill, StatusCode::OK);
    assert!(body_drill["data"]["cycle"].is_null());
    assert_eq!(body_drill["data"]["assistance"]["open_requests"], 0);

    // RT 01 coordinator denied access to RT 03 dashboard
    let (st_cross, body_cross) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/dashboard?area_id={}", ids.rt03_id),
        Some(&rt01_token),
        None,
    )
    .await;
    assert_eq!(st_cross, StatusCode::FORBIDDEN);
    assert_eq!(body_cross["error"]["code"], "FORBIDDEN");

    // RT 01 coordinator gets only RT 01 scope in v2 (1 active household left in RT 01)
    let (st_rt01, body_rt01) = send_req(
        &app,
        Method::GET,
        "/api/v1/dashboard",
        Some(&rt01_token),
        None,
    )
    .await;
    assert_eq!(st_rt01, StatusCode::OK);
    assert_eq!(body_rt01["data"]["area_id"], ids.rt01_id.to_string());
    assert_eq!(body_rt01["data"]["cycle"]["total_households"], 1);
    assert_eq!(body_rt01["data"]["cycle"]["confirmed_households"], 0);
    assert_eq!(body_rt01["data"]["assistance"]["open_requests"], 1);
    let _unused = ids.hh_rt03_a;

    // Close cycle v2 CAS conflict + happy close + double-close conflict
    let (st_bad_ver, body_bad_ver) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cycle_v2_id}/close"),
        Some(&desa_token),
        Some(json!({ "expected_version": 99, "reason": "Salah versi" })),
    )
    .await;
    assert_eq!(st_bad_ver, StatusCode::CONFLICT);
    assert_eq!(body_bad_ver["error"]["code"], "VERSION_CONFLICT");

    let (st_close, body_close) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cycle_v2_id}/close"),
        Some(&desa_token),
        Some(json!({ "expected_version": 1, "reason": "Latihan selesai" })),
    )
    .await;
    assert_eq!(st_close, StatusCode::OK);
    assert_eq!(body_close["data"]["status"], "CLOSED");
    assert_eq!(body_close["data"]["version"], 2);

    let (st_reclose, body_reclose) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/cycles/{cycle_v2_id}/close"),
        Some(&desa_token),
        Some(json!({ "expected_version": 2, "reason": "Tutup ulang" })),
    )
    .await;
    assert_eq!(st_reclose, StatusCode::CONFLICT);
    assert_eq!(body_reclose["error"]["code"], "CYCLE_CLOSED");

    db.cleanup().await;
}
