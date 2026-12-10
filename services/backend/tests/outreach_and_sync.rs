use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signer, SigningKey};
use jaga_backend::{
    app_state::AppState,
    auth::password::hash_password_sync,
    build_router,
    config::MagmaMode,
    magma::{record_report_version_if_changed, Freshness, NormalizedReport},
    sync::JAGA2_DOMAIN_PREFIX,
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

struct DeviceCreds {
    access_token: String,
    account_id: Uuid,
    device_id: Uuid,
    key_id: Uuid,
    lease_id: Uuid,
    signing_key: SigningKey,
}

async fn login_and_provision_device(
    app: &Router,
    username: &str,
    password: &str,
    seed_byte: u8,
) -> DeviceCreds {
    let (st_login, body_login) = send_req(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({
            "username": username,
            "password": password,
            "device_label": format!("dev-{username}")
        })),
    )
    .await;
    assert_eq!(st_login, StatusCode::OK, "login failed: {body_login}");
    let access_token = body_login["data"]["access_token"]
        .as_str()
        .expect("access_token")
        .to_string();
    let account_id = Uuid::parse_str(
        body_login["data"]["account_id"]
            .as_str()
            .expect("account_id"),
    )
    .expect("valid uuid");

    let signing_key = SigningKey::from_bytes(&[seed_byte; 32]);
    let pub_b64 = URL_SAFE_NO_PAD.encode(signing_key.verifying_key().to_bytes());
    let key_id = Uuid::new_v4();
    let (st_prov, body_prov) = send_req(
        app,
        Method::POST,
        "/api/v1/devices/provision",
        Some(&access_token),
        Some(json!({
            "key_id": key_id,
            "public_key_b64": pub_b64,
            "label": format!("hp-{username}")
        })),
    )
    .await;
    assert_eq!(
        st_prov,
        StatusCode::CREATED,
        "provision failed: {body_prov}"
    );
    let device_id =
        Uuid::parse_str(body_prov["data"]["device_id"].as_str().expect("device_id")).expect("uuid");
    let lease_id = Uuid::parse_str(
        body_prov["data"]["lease"]["lease_id"]
            .as_str()
            .expect("lease_id"),
    )
    .expect("uuid");

    DeviceCreds {
        access_token,
        account_id,
        device_id,
        key_id,
        lease_id,
        signing_key,
    }
}

fn sign_event(creds: &DeviceCreds, event_val: &Value) -> Value {
    let body_bytes = serde_json::to_vec(event_val).expect("serialize canonical event");
    let mut msg = Vec::with_capacity(JAGA2_DOMAIN_PREFIX.len() + body_bytes.len());
    msg.extend_from_slice(JAGA2_DOMAIN_PREFIX);
    msg.extend_from_slice(&body_bytes);
    let sig = creds.signing_key.sign(&msg);
    json!({
        "body_b64": URL_SAFE_NO_PAD.encode(&body_bytes),
        "signature_b64": URL_SAFE_NO_PAD.encode(sig.to_bytes()),
    })
}

struct Fixture {
    community_id: Uuid,
    hh_rt01: Uuid,
    hh_rt03: Uuid,
    vol_mem: Uuid,
    report_id: Uuid,
}

async fn seed_sync_fixture(pool: &PgPool) -> Fixture {
    let password_hash = hash_password_sync("JagaSyncPass2026!").expect("hash");
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh_rt01 = Uuid::new_v4();
    let hh_rt03 = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let vol_mem = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Sync Uji', TRUE)")
        .bind(community_id)
        .execute(pool)
        .await
        .expect("community");

    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query(
            "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)",
        )
        .bind(aid)
        .bind(community_id)
        .bind(label)
        .execute(pool)
        .await
        .expect("area");
    }

    for (hh, aid, code) in [
        (hh_rt01, rt01_id, "RT01-001"),
        (hh_rt03, rt03_id, "RT03-001"),
    ] {
        sqlx::query(
            "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)",
        )
        .bind(hh)
        .bind(community_id)
        .bind(aid)
        .bind(code)
        .execute(pool)
        .await
        .expect("hh");
    }

    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-sync-01', 'fixture', 'Gunung Sync')",
    )
    .bind(volcano_id)
    .execute(pool)
    .await
    .expect("volcano");

    let rep = NormalizedReport {
        source_key: "sim-sync-01".to_string(),
        volcano_name: "Gunung Sync".to_string(),
        source_report_id: Some("rep-1".to_string()),
        source_revision_key: Some("rev-1".to_string()),
        title: Some("Laporan Sync".to_string()),
        level_raw: Some("Level III".to_string()),
        recommendation_raw: Some("Tetap waspada.".to_string()),
        issued_at: Some("2026-12-10T08:00:00Z".to_string()),
        updated_at: Some("2026-12-10T08:00:00Z".to_string()),
        source_url: None,
        source_attribution: "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG",
        disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
        freshness: Freshness::Partial,
        mode: "fixture",
    };
    let (report_id, _, _) =
        record_report_version_if_changed(pool, volcano_id, MagmaMode::Fixture, &rep)
            .await
            .expect("report");

    for (uname, mem_id, role, area_opt, hh_opt) in [
        ("koor_desa", Uuid::new_v4(), "coordinator", None, None),
        ("relawan_rt01", vol_mem, "volunteer", Some(rt01_id), None),
        (
            "warga_rt01",
            Uuid::new_v4(),
            "resident",
            Some(rt01_id),
            Some(hh_rt01),
        ),
    ] {
        let acc_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&password_hash)
        .execute(pool)
        .await
        .expect("acc");
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area_opt)
        .bind(hh_opt)
        .execute(pool)
        .await
        .expect("mem");
    }

    Fixture {
        community_id,
        hh_rt01,
        hh_rt03,
        vol_mem,
        report_id,
    }
}

#[tokio::test]
async fn t06_broadcast_ack_uniqueness_duplicate_and_revocation() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let fx = seed_sync_fixture(&db.pool).await;
    let app = build_router(state);

    let koor = login_and_provision_device(&app, "koor_desa", "JagaSyncPass2026!", 0x11).await;
    let relawan = login_and_provision_device(&app, "relawan_rt01", "JagaSyncPass2026!", 0x22).await;
    let warga = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x33).await;

    let (st_open, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&koor.access_token),
        Some(json!({ "report_version_id": fx.report_id })),
    )
    .await;
    assert_eq!(st_open, StatusCode::CREATED);
    let cycle_id = Uuid::parse_str(body_open["data"]["id"].as_str().expect("cycle_id")).unwrap();

    // 1. Broadcast distribution log does NOT create an acknowledgement.
    let dist_ev = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "DISTRIBUTION_RECORDED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "cycle",
        "subject_id": cycle_id,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:00:00Z",
        "expected_version": null,
        "payload": { "channel": "wa_broadcast", "distribution_ref": "WA-RT01-01" }
    });
    let (st_dist, body_dist) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&relawan.access_token),
        Some(json!({ "events": [sign_event(&relawan, &dist_ev)] })),
    )
    .await;
    assert_eq!(st_dist, StatusCode::OK, "dist: {body_dist}");
    assert_eq!(body_dist["data"]["receipts"][0]["applied"], true);

    let ack_count_after_dist: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM acknowledgements")
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert_eq!(ack_count_after_dist, 0);

    // 2. Resident submits self ACK_RECEIVED -> applied=true.
    let ack_ev_id = Uuid::new_v4();
    let ack_ev = json!({
        "schema_version": 2,
        "event_id": ack_ev_id,
        "type": "ACK_RECEIVED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga.account_id,
        "device_id": warga.device_id,
        "key_id": warga.key_id,
        "lease_id": warga.lease_id,
        "occurred_at": "2026-12-10T09:05:00Z",
        "expected_version": null,
        "payload": { "channel": "app", "confirmation_method": "self", "task_id": null }
    });
    let (st_ack1, body_ack1) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &ack_ev)] })),
    )
    .await;
    assert_eq!(st_ack1, StatusCode::OK, "ack1: {body_ack1}");
    assert_eq!(body_ack1["data"]["receipts"][0]["applied"], true);
    assert_eq!(body_ack1["data"]["receipts"][0]["code"], "ACK_APPLIED");

    // 3. Volunteer submits assisted ACK for the same household/cycle -> accepted no-op (first valid effective).
    let ack_ev2 = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "ACK_RECEIVED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:06:00Z",
        "expected_version": null,
        "payload": { "channel": "visit", "confirmation_method": "assisted", "task_id": null }
    });
    let (st_ack2, body_ack2) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&relawan.access_token),
        Some(json!({ "events": [sign_event(&relawan, &ack_ev2)] })),
    )
    .await;
    assert_eq!(st_ack2, StatusCode::OK);
    assert_eq!(body_ack2["data"]["receipts"][0]["result"], "accepted");
    assert_eq!(body_ack2["data"]["receipts"][0]["applied"], false);
    assert_eq!(
        body_ack2["data"]["receipts"][0]["code"],
        "ACK_ALREADY_RECORDED"
    );

    // 4. Exact duplicate event_id replay vs tampered payload with same event_id.
    let (st_dup, body_dup) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &ack_ev)] })),
    )
    .await;
    assert_eq!(st_dup, StatusCode::OK);
    assert_eq!(body_dup["data"]["receipts"][0]["applied"], false);
    assert_eq!(
        body_dup["data"]["receipts"][0]["code"],
        "DUPLICATE:ACK_APPLIED"
    );

    let mut tampered = ack_ev.clone();
    tampered["payload"]["channel"] = json!("wa_reply");
    let (st_tamp, body_tamp) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &tampered)] })),
    )
    .await;
    assert_eq!(st_tamp, StatusCode::OK);
    assert_eq!(body_tamp["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(
        body_tamp["data"]["receipts"][0]["code"],
        "EVENT_ID_PAYLOAD_CONFLICT"
    );

    // 5. Volunteer cannot assisted-ack RT 03 household (outside RT 01 area).
    let ack_rt03 = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "ACK_RECEIVED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt03,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:07:00Z",
        "expected_version": null,
        "payload": { "channel": "visit", "confirmation_method": "assisted", "task_id": null }
    });
    let (st_scope, body_scope) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&relawan.access_token),
        Some(json!({ "events": [sign_event(&relawan, &ack_rt03)] })),
    )
    .await;
    assert_eq!(st_scope, StatusCode::OK);
    assert_eq!(body_scope["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(body_scope["data"]["receipts"][0]["code"], "FORBIDDEN");

    db.cleanup().await;
}

#[tokio::test]
async fn t07_help_request_retry_task_outcome_no_auto_ack_or_resolve_and_changes_cursor() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let fx = seed_sync_fixture(&db.pool).await;
    let app = build_router(state);

    let koor = login_and_provision_device(&app, "koor_desa", "JagaSyncPass2026!", 0x44).await;
    let relawan = login_and_provision_device(&app, "relawan_rt01", "JagaSyncPass2026!", 0x55).await;
    let warga = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x66).await;

    let (_, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&koor.access_token),
        Some(json!({ "report_version_id": fx.report_id })),
    )
    .await;
    let cycle_id = Uuid::parse_str(body_open["data"]["id"].as_str().expect("cycle_id")).unwrap();

    // 1. Offline HELP_REQUESTED submitted + retried -> creates exactly 1 OPEN help_request.
    let help_ev = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga.account_id,
        "device_id": warga.device_id,
        "key_id": warga.key_id,
        "lease_id": warga.lease_id,
        "occurred_at": "2026-12-10T09:10:00Z",
        "expected_version": null,
        "payload": { "category": "transport", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let signed_help = sign_event(&warga, &help_ev);
    let (st_h1, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [signed_help.clone()] })),
    )
    .await;
    let (st_h2, body_h2) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [signed_help] })),
    )
    .await;
    assert_eq!(st_h1, StatusCode::OK);
    assert_eq!(st_h2, StatusCode::OK);
    assert_eq!(body_h2["data"]["receipts"][0]["applied"], false);

    let (st_list_hr, body_list_hr) = send_req(
        &app,
        Method::GET,
        "/api/v1/help-requests",
        Some(&koor.access_token),
        None,
    )
    .await;
    assert_eq!(st_list_hr, StatusCode::OK);
    let hrs = body_list_hr["data"].as_array().unwrap();
    assert_eq!(hrs.len(), 1);
    let req_id = Uuid::parse_str(hrs[0]["id"].as_str().unwrap()).unwrap();
    assert_eq!(hrs[0]["status"], "OPEN");

    // 2. Coordinator assigns ASSISTANCE task online -> duplicate active task rejected (409 TASK_ALREADY_ACTIVE).
    let (st_task, body_task) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor.access_token),
        Some(json!({
            "kind": "ASSISTANCE",
            "request_id": req_id,
            "subject_kind": "household",
            "household_id": fx.hh_rt01,
            "cycle_id": cycle_id,
            "assignee_membership_id": fx.vol_mem
        })),
    )
    .await;
    assert_eq!(st_task, StatusCode::CREATED, "create task: {body_task}");
    let task_id = Uuid::parse_str(body_task["data"]["id"].as_str().unwrap()).unwrap();

    let (st_dup_task, body_dup_task) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor.access_token),
        Some(json!({
            "kind": "ASSISTANCE",
            "request_id": req_id,
            "subject_kind": "household",
            "household_id": fx.hh_rt01,
            "cycle_id": cycle_id,
            "assignee_membership_id": fx.vol_mem
        })),
    )
    .await;
    assert_eq!(st_dup_task, StatusCode::CONFLICT);
    assert_eq!(body_dup_task["error"]["code"], "TASK_ALREADY_ACTIVE");

    // 3. Volunteer starts task & records DELIVERED outcome -> NEVER auto-acks or auto-resolves help_request!
    let start_ev = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "TASK_STARTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": null,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "task",
        "subject_id": task_id,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:15:00Z",
        "expected_version": 1,
        "payload": {}
    });
    let outcome_ev = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "TASK_OUTCOME",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": null,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "task",
        "subject_id": task_id,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:20:00Z",
        "expected_version": 2,
        "payload": { "outcome": "DELIVERED" }
    });
    let (st_exec, body_exec) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&relawan.access_token),
        Some(json!({
            "events": [sign_event(&relawan, &start_ev), sign_event(&relawan, &outcome_ev)]
        })),
    )
    .await;
    assert_eq!(st_exec, StatusCode::OK, "exec: {body_exec}");
    assert_eq!(body_exec["data"]["receipts"][0]["applied"], true);
    assert_eq!(body_exec["data"]["receipts"][1]["applied"], true);
    assert_eq!(body_exec["data"]["receipts"][1]["resource_version"], 3);

    // Check invariants: help_request stays ASSIGNED, acknowledgements stays 0!
    let hr_status: String = sqlx::query_scalar("SELECT status FROM help_requests WHERE id = $1")
        .bind(req_id)
        .fetch_one(&db.pool)
        .await
        .unwrap();
    assert_eq!(hr_status, "ASSIGNED");
    let ack_cnt: i64 = sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM acknowledgements")
        .fetch_one(&db.pool)
        .await
        .unwrap();
    assert_eq!(ack_cnt, 0);

    // 4. Coordinator explicitly reviews task with resolve_request=true.
    let (st_rev, body_rev) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/tasks/{task_id}/review"),
        Some(&koor.access_token),
        Some(json!({
            "expected_version": 3,
            "resolve_request": true,
            "reason": "Selesai dibantu di lokasi"
        })),
    )
    .await;
    assert_eq!(st_rev, StatusCode::OK, "review: {body_rev}");
    assert_eq!(body_rev["data"]["status"], "REVIEWED");

    let hr_status_after: String =
        sqlx::query_scalar("SELECT status FROM help_requests WHERE id = $1")
            .bind(req_id)
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert_eq!(hr_status_after, "RESOLVED");

    // 5. Incremental cursor pull & epoch mismatch check.
    let (st_chg, body_chg) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&epoch=1&limit=50",
        Some(&relawan.access_token),
        None,
    )
    .await;
    assert_eq!(st_chg, StatusCode::OK, "changes: {body_chg}");
    assert!(!body_chg["data"]["changes"].as_array().unwrap().is_empty());

    let (st_bad_ep, body_bad_ep) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&epoch=99",
        Some(&relawan.access_token),
        None,
    )
    .await;
    assert_eq!(st_bad_ep, StatusCode::CONFLICT);
    assert_eq!(body_bad_ep["error"]["code"], "CURSOR_RESET_REQUIRED");

    db.cleanup().await;
}

#[tokio::test]
async fn t06_t07_scope_resident_isolation_fk_rejections_and_revoked_device() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let fx = seed_sync_fixture(&db.pool).await;
    let app = build_router(state);

    let area_rows: Vec<(Uuid, String)> =
        sqlx::query_as("SELECT id, label FROM areas WHERE community_id = $1")
            .bind(fx.community_id)
            .fetch_all(&db.pool)
            .await
            .unwrap();
    let rt01_id = area_rows.iter().find(|(_, l)| l == "RT 01").unwrap().0;
    let rt03_id = area_rows.iter().find(|(_, l)| l == "RT 03").unwrap().0;

    let pw_hash = hash_password_sync("JagaSyncPass2026!").unwrap();
    let koor_rt01_acc = Uuid::new_v4();
    let koor_rt01_mem = Uuid::new_v4();
    let warga2_acc = Uuid::new_v4();
    let warga2_mem = Uuid::new_v4();
    let hh_rt01_2 = Uuid::new_v4();
    let koor_rt03_acc = Uuid::new_v4();
    let koor_rt03_mem = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT01-002', TRUE)",
    )
    .bind(hh_rt01_2)
    .bind(fx.community_id)
    .bind(rt01_id)
    .execute(&db.pool)
    .await
    .unwrap();

    for (acc, mem, uname, role, area_opt, hh_opt) in [
        (
            koor_rt01_acc,
            koor_rt01_mem,
            "koor_rt01",
            "coordinator",
            Some(rt01_id),
            None,
        ),
        (
            koor_rt03_acc,
            koor_rt03_mem,
            "koor_rt03",
            "coordinator",
            Some(rt03_id),
            None,
        ),
        (
            warga2_acc,
            warga2_mem,
            "warga_rt01_2",
            "resident",
            Some(rt01_id),
            Some(hh_rt01_2),
        ),
    ] {
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&db.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(mem)
        .bind(acc)
        .bind(fx.community_id)
        .bind(role)
        .bind(area_opt)
        .bind(hh_opt)
        .execute(&db.pool)
        .await
        .unwrap();
    }

    let koor_desa = login_and_provision_device(&app, "koor_desa", "JagaSyncPass2026!", 0x71).await;
    let koor_rt01 = login_and_provision_device(&app, "koor_rt01", "JagaSyncPass2026!", 0x72).await;
    let relawan = login_and_provision_device(&app, "relawan_rt01", "JagaSyncPass2026!", 0x73).await;
    let warga1 = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x74).await;
    let warga2 = login_and_provision_device(&app, "warga_rt01_2", "JagaSyncPass2026!", 0x75).await;

    let (_, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&koor_desa.access_token),
        Some(json!({ "report_version_id": fx.report_id })),
    )
    .await;
    let cycle_id = Uuid::parse_str(body_open["data"]["id"].as_str().unwrap()).unwrap();

    // 1. Clean rejection receipts (no 500 FK violation) for bad cycle_id or bad task_id
    let bad_help = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": Uuid::new_v4(),
        "report_version_id": null,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga1.account_id,
        "device_id": warga1.device_id,
        "key_id": warga1.key_id,
        "lease_id": warga1.lease_id,
        "occurred_at": "2026-12-10T09:10:00Z",
        "expected_version": null,
        "payload": { "category": "transport", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let bad_ack = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "ACK_RECEIVED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga1.account_id,
        "device_id": warga1.device_id,
        "key_id": warga1.key_id,
        "lease_id": warga1.lease_id,
        "occurred_at": "2026-12-10T09:11:00Z",
        "expected_version": null,
        "payload": { "channel": "app", "confirmation_method": "self", "task_id": Uuid::new_v4() }
    });
    let (st_bad, body_bad) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga1.access_token),
        Some(json!({ "events": [sign_event(&warga1, &bad_help), sign_event(&warga1, &bad_ack)] })),
    )
    .await;
    assert_eq!(st_bad, StatusCode::OK, "bad refs: {body_bad}");
    assert_eq!(body_bad["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(body_bad["data"]["receipts"][0]["code"], "CYCLE_NOT_FOUND");
    assert_eq!(body_bad["data"]["receipts"][1]["result"], "rejected");
    assert_eq!(body_bad["data"]["receipts"][1]["code"], "TASK_NOT_FOUND");

    // 2. Valid help_request + task on hh_rt01 + task on hh_rt03
    let good_help = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga1.account_id,
        "device_id": warga1.device_id,
        "key_id": warga1.key_id,
        "lease_id": warga1.lease_id,
        "occurred_at": "2026-12-10T09:12:00Z",
        "expected_version": null,
        "payload": { "category": "escort", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let (st_gh, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga1.access_token),
        Some(json!({ "events": [sign_event(&warga1, &good_help)] })),
    )
    .await;
    assert_eq!(st_gh, StatusCode::OK);

    // Assigning task to resident rejected (400); RT01 coordinator assigning to RT03 staff rejected (403)
    let (st_res_assign, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor_desa.access_token),
        Some(json!({
            "kind": "OUTREACH",
            "subject_kind": "household",
            "household_id": fx.hh_rt01,
            "cycle_id": cycle_id,
            "assignee_membership_id": warga2_mem
        })),
    )
    .await;
    assert_eq!(st_res_assign, StatusCode::UNPROCESSABLE_ENTITY);

    let (st_cross_staff, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor_rt01.access_token),
        Some(json!({
            "kind": "OUTREACH",
            "subject_kind": "household",
            "household_id": fx.hh_rt01,
            "cycle_id": cycle_id,
            "assignee_membership_id": koor_rt03_mem
        })),
    )
    .await;
    assert_eq!(st_cross_staff, StatusCode::FORBIDDEN);

    // Desa coordinator creates task in RT 03, records outcome directly, and RT 01 coordinator tries to review -> 403!
    let (st_t03, body_t03) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor_desa.access_token),
        Some(json!({
            "kind": "OUTREACH",
            "subject_kind": "household",
            "household_id": fx.hh_rt03,
            "cycle_id": cycle_id,
            "assignee_membership_id": koor_rt03_mem
        })),
    )
    .await;
    assert_eq!(st_t03, StatusCode::CREATED);
    let task_rt03_id = Uuid::parse_str(body_t03["data"]["id"].as_str().unwrap()).unwrap();
    sqlx::query("UPDATE tasks SET status = 'OUTCOME_RECORDED', version = 2 WHERE id = $1")
        .bind(task_rt03_id)
        .execute(&db.pool)
        .await
        .unwrap();

    let (st_rev_cross, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/tasks/{task_rt03_id}/review"),
        Some(&koor_rt01.access_token),
        Some(json!({ "expected_version": 2 })),
    )
    .await;
    assert_eq!(st_rev_cross, StatusCode::FORBIDDEN);

    // 3. Resident privacy isolation in GET /api/v1/sync/changes:
    // warga_rt01_2 (same RT 01, different household) sees cycle, NEVER warga_rt01's help_request or tasks!
    let (st_w2_chg, body_w2_chg) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&limit=50",
        Some(&warga2.access_token),
        None,
    )
    .await;
    assert_eq!(st_w2_chg, StatusCode::OK);
    let w2_kinds: Vec<&str> = body_w2_chg["data"]["changes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["entity_kind"].as_str().unwrap())
        .collect();
    assert!(w2_kinds.contains(&"cycle"));
    assert!(!w2_kinds.contains(&"help_request"));
    assert!(!w2_kinds.contains(&"task"));

    // warga1 sees cycle + its own help_request, still never staff tasks!
    let (st_w1_chg, body_w1_chg) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&limit=50",
        Some(&warga1.access_token),
        None,
    )
    .await;
    assert_eq!(st_w1_chg, StatusCode::OK);
    let w1_kinds: Vec<&str> = body_w1_chg["data"]["changes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["entity_kind"].as_str().unwrap())
        .collect();
    assert!(w1_kinds.contains(&"help_request"));
    assert!(!w1_kinds.contains(&"task"));

    // 4. Revoked volunteer device rejects old session (401) and fresh session using revoked device key (403)
    let (st_rev_dev, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/devices/{}/revoke", relawan.device_id),
        Some(&koor_desa.access_token),
        Some(json!({ "reason": "alat diganti" })),
    )
    .await;
    assert_eq!(st_rev_dev, StatusCode::OK);

    let rev_ev = json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "DISTRIBUTION_RECORDED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "cycle",
        "subject_id": cycle_id,
        "actor_id": relawan.account_id,
        "device_id": relawan.device_id,
        "key_id": relawan.key_id,
        "lease_id": relawan.lease_id,
        "occurred_at": "2026-12-10T09:30:00Z",
        "expected_version": null,
        "payload": { "channel": "radio", "distribution_ref": null }
    });
    let (st_rev_old_tok, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&relawan.access_token),
        Some(json!({ "events": [sign_event(&relawan, &rev_ev)] })),
    )
    .await;
    assert_eq!(st_rev_old_tok, StatusCode::UNAUTHORIZED);

    let (st_relogin, body_relogin) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "relawan_rt01", "password": "JagaSyncPass2026!" })),
    )
    .await;
    assert_eq!(st_relogin, StatusCode::OK);
    let fresh_tok = body_relogin["data"]["access_token"].as_str().unwrap();

    let (st_rev_sub, body_rev_sub) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(fresh_tok),
        Some(json!({ "events": [sign_event(&relawan, &rev_ev)] })),
    )
    .await;
    assert_eq!(st_rev_sub, StatusCode::FORBIDDEN);
    assert_eq!(body_rev_sub["error"]["code"], "DEVICE_REVOKED_OR_INVALID");

    db.cleanup().await;
}
