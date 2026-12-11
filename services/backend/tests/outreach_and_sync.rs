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

fn sign_raw_event(creds: &DeviceCreds, body_bytes: &[u8]) -> Value {
    let mut msg = Vec::with_capacity(JAGA2_DOMAIN_PREFIX.len() + body_bytes.len());
    msg.extend_from_slice(JAGA2_DOMAIN_PREFIX);
    msg.extend_from_slice(body_bytes);
    let sig = creds.signing_key.sign(&msg);
    json!({
        "body_b64": URL_SAFE_NO_PAD.encode(body_bytes),
        "signature_b64": URL_SAFE_NO_PAD.encode(sig.to_bytes()),
    })
}

fn sign_event(creds: &DeviceCreds, event_val: &Value) -> Value {
    let body_bytes = serde_json::to_vec(event_val).expect("serialize canonical event");
    sign_raw_event(creds, &body_bytes)
}

fn utc_now_plus(secs: i64) -> String {
    let fmt = time::format_description::parse_borrowed::<2>(
        "[year]-[month]-[day]T[hour]:[minute]:[second]Z",
    )
    .unwrap();
    (time::OffsetDateTime::now_utc() + time::Duration::seconds(secs))
        .format(&fmt)
        .expect("format utc")
}

struct Fixture {
    community_id: Uuid,
    rt01_id: Uuid,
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

    let mut koor_acc_id = Uuid::new_v4();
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
        if uname == "koor_desa" {
            koor_acc_id = acc_id;
        }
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

    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, area_id, mode, granted_by
        )
        VALUES ($1, $2, $3, 'verify_whereabouts', $4, 'operational', $5)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(vol_mem)
    .bind(rt01_id)
    .bind(koor_acc_id)
    .execute(pool)
    .await
    .expect("grant verify_whereabouts");

    Fixture {
        community_id,
        rt01_id,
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
        "occurred_at": utc_now_plus(1),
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
        "occurred_at": utc_now_plus(2),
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
    assert_eq!(body_ack1["data"]["receipts"][0]["duplicate"], false);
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
        "occurred_at": utc_now_plus(3),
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

    // 4. Exact duplicate event_id replay preserves original receipt semantics for OutboxDao.
    let (st_dup, body_dup) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &ack_ev)] })),
    )
    .await;
    assert_eq!(st_dup, StatusCode::OK);
    let r1 = &body_ack1["data"]["receipts"][0];
    let rdup = &body_dup["data"]["receipts"][0];
    assert_eq!(rdup["result"], r1["result"]);
    assert_eq!(rdup["applied"], r1["applied"]);
    assert_eq!(rdup["duplicate"], true);
    assert_eq!(rdup["code"], r1["code"]);
    assert_eq!(rdup["body_sha256_hex"], r1["body_sha256_hex"]);
    assert_eq!(rdup["change_seq"], r1["change_seq"]);
    assert_eq!(rdup["resource_version"], r1["resource_version"]);
    assert_eq!(rdup["server_received_at"], r1["server_received_at"]);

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
    assert_eq!(body_tamp["data"]["receipts"][0]["duplicate"], false);
    assert_eq!(
        body_tamp["data"]["receipts"][0]["code"],
        "EVENT_ID_PAYLOAD_CONFLICT"
    );
    let conflict_audits: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)::BIGINT FROM audit_records WHERE action = 'sync.event_hash_conflict' AND entity_id = $1",
    )
    .bind(ack_ev_id)
    .fetch_one(&db.pool)
    .await
    .unwrap();
    assert_eq!(conflict_audits, 1);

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
        "occurred_at": utc_now_plus(4),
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
        "occurred_at": utc_now_plus(1),
        "expected_version": null,
        "payload": { "category": "transport", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let signed_help = sign_event(&warga, &help_ev);
    let (st_h1, body_h1) = send_req(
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
    assert_eq!(body_h2["data"]["receipts"][0]["applied"], true);
    assert_eq!(body_h2["data"]["receipts"][0]["duplicate"], true);
    assert_eq!(
        body_h2["data"]["receipts"][0]["code"],
        body_h1["data"]["receipts"][0]["code"]
    );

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
        "occurred_at": utc_now_plus(2),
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
        "occurred_at": utc_now_plus(3),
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
        "occurred_at": utc_now_plus(1),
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
        "occurred_at": utc_now_plus(2),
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
        "occurred_at": utc_now_plus(3),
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
        "occurred_at": utc_now_plus(4),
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

#[tokio::test]
async fn t09_strict_jcs_batch_precommit_lease_window_and_least_privilege() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let fx = seed_sync_fixture(&db.pool).await;
    let app = build_router(state);

    let koor = login_and_provision_device(&app, "koor_desa", "JagaSyncPass2026!", 0x81).await;
    let warga = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x82).await;

    let (_, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&koor.access_token),
        Some(json!({ "report_version_id": fx.report_id })),
    )
    .await;
    let cycle_id = Uuid::parse_str(body_open["data"]["id"].as_str().unwrap()).unwrap();

    // Seed an unscoped ungranted volunteer + RT01 ungranted volunteer + resident entity
    let pw_hash = hash_password_sync("JagaSyncPass2026!").unwrap();
    let vol_unscoped_acc = Uuid::new_v4();
    let vol_unscoped_mem = Uuid::new_v4();
    let vol_rt01_ng_acc = Uuid::new_v4();
    let vol_rt01_ng_mem = Uuid::new_v4();
    let resident_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, active) VALUES ($1, $2, $3, 'Warga Satu', TRUE)",
    )
    .bind(resident_id)
    .bind(fx.community_id)
    .bind(fx.hh_rt01)
    .execute(&db.pool)
    .await
    .unwrap();

    for (acc, mem, uname, area_opt) in [
        (vol_unscoped_acc, vol_unscoped_mem, "relawan_null", None),
        (
            vol_rt01_ng_acc,
            vol_rt01_ng_mem,
            "relawan_rt01_nogrant",
            Some(fx.rt01_id),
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
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'volunteer', $4, TRUE)",
        )
        .bind(mem)
        .bind(acc)
        .bind(fx.community_id)
        .bind(area_opt)
        .execute(&db.pool)
        .await
        .unwrap();
    }
    let vol_null =
        login_and_provision_device(&app, "relawan_null", "JagaSyncPass2026!", 0x83).await;
    let vol_rt01_ng =
        login_and_provision_device(&app, "relawan_rt01_nogrant", "JagaSyncPass2026!", 0x84).await;

    // 1. Batch pre-commit rejection: item 0 valid + item 1 non-canonical whitespace -> 422 and ZERO commits.
    let valid_ev_id = Uuid::new_v4();
    let valid_ev = json!({
        "schema_version": 2,
        "event_id": valid_ev_id,
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": resident_id,
        "actor_id": warga.account_id,
        "device_id": warga.device_id,
        "key_id": warga.key_id,
        "lease_id": warga.lease_id,
        "occurred_at": utc_now_plus(1),
        "expected_version": null,
        "payload": { "category": "mobility", "subject_ref_id": resident_id, "task_id": null }
    });
    let mut non_canon_bytes = serde_json::to_vec(&valid_ev).unwrap();
    non_canon_bytes.push(b' ');
    let (st_nc, body_nc) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &valid_ev), sign_raw_event(&warga, &non_canon_bytes)] })),
    )
    .await;
    assert_eq!(
        st_nc,
        StatusCode::UNPROCESSABLE_ENTITY,
        "non_canon: {body_nc}"
    );
    assert_eq!(body_nc["error"]["code"], "INVALID_INPUT");
    assert!(
        body_nc["error"]["message"]
            .as_str()
            .unwrap()
            .contains("RFC 8785 JCS"),
        "expected RFC 8785 JCS message, got {body_nc}"
    );
    let committed_after_nc: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM events WHERE event_id = $1")
            .bind(valid_ev_id)
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert_eq!(committed_after_nc, 0);

    // Escaped duplicate key rejected before commit
    let dup_key_raw = format!(
        r#"{{"actor_id":"{}","community_id":"{}","cycle_id":"{}","device_id":"{}","event_id":"{}","expected_version":null,"journal_id":null,"key_id":"{}","lease_id":"{}","mode":"operational","occurred_at":"{}","operation_id":null,"payload":{{"category":"mobility","subject_ref_id":"{}","task_id":null}},"report_version_id":"{}","schema_version":2,"subject_id":"{}","subject_kind":"resident","type":"HELP_REQUESTED","\u0074ype":"HELP_REQUESTED"}}"#,
        warga.account_id,
        fx.community_id,
        cycle_id,
        warga.device_id,
        Uuid::new_v4(),
        warga.key_id,
        warga.lease_id,
        utc_now_plus(2),
        resident_id,
        fx.report_id,
        resident_id
    );
    let (st_dk, body_dk) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_raw_event(&warga, dup_key_raw.as_bytes())] })),
    )
    .await;
    assert_eq!(
        st_dk,
        StatusCode::UNPROCESSABLE_ENTITY,
        "dup_key: {body_dk}"
    );
    assert_eq!(body_dk["error"]["code"], "INVALID_INPUT");
    assert!(
        body_dk["error"]["message"]
            .as_str()
            .unwrap()
            .contains("duplikat"),
        "expected duplicate key message, got {body_dk}"
    );

    // 2. Lease capture window anomalies -> review_required + review_cases(kind='expired_lease')
    for (offset_secs, expected_code) in [
        (-120, "CLOCK_BEFORE_LEASE_ISSUE"),
        (80 * 3600, "LEASE_EXPIRED_AT_CAPTURE"),
        (600, "CLOCK_IN_FUTURE"),
    ] {
        let rev_ev_id = Uuid::new_v4();
        let rev_ev = json!({
            "schema_version": 2,
            "event_id": rev_ev_id,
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
            "occurred_at": utc_now_plus(offset_secs),
            "expected_version": null,
            "payload": { "channel": "app", "confirmation_method": "self", "task_id": null }
        });
        let (st_rev, body_rev) = send_req(
            &app,
            Method::POST,
            "/api/v1/sync/events",
            Some(&warga.access_token),
            Some(json!({ "events": [sign_event(&warga, &rev_ev)] })),
        )
        .await;
        assert_eq!(st_rev, StatusCode::OK, "clock anomaly: {body_rev}");
        assert_eq!(body_rev["data"]["receipts"][0]["result"], "review_required");
        assert_eq!(body_rev["data"]["receipts"][0]["applied"], false);
        assert_eq!(body_rev["data"]["receipts"][0]["code"], expected_code);
    }
    let review_case_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)::BIGINT FROM review_cases WHERE community_id = $1 AND kind = 'expired_lease'",
    )
    .bind(fx.community_id)
    .fetch_one(&db.pool)
    .await
    .unwrap();
    assert_eq!(review_case_count, 3);

    // 3. Submit valid resident HELP_REQUESTED then verify create_task rejects nullable/mismatched resident & cycle
    let (st_hr, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga.access_token),
        Some(json!({ "events": [sign_event(&warga, &valid_ev)] })),
    )
    .await;
    assert_eq!(st_hr, StatusCode::OK);
    let (_, body_hrs) = send_req(
        &app,
        Method::GET,
        "/api/v1/help-requests",
        Some(&koor.access_token),
        None,
    )
    .await;
    let req_id = Uuid::parse_str(body_hrs["data"][0]["id"].as_str().unwrap()).unwrap();

    let (st_mismatch, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor.access_token),
        Some(json!({
            "kind": "ASSISTANCE",
            "request_id": req_id,
            "subject_kind": "household",
            "household_id": fx.hh_rt01,
            "resident_id": null,
            "cycle_id": cycle_id,
            "assignee_membership_id": fx.vol_mem
        })),
    )
    .await;
    assert_eq!(st_mismatch, StatusCode::UNPROCESSABLE_ENTITY);

    let other_cycle_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO info_cycles (id, community_id, mode, report_version_id, status, version, opened_by)
        VALUES ($1, $2, 'operational', $3, 'CLOSED', 1, $4)
        "#,
    )
    .bind(other_cycle_id)
    .bind(fx.community_id)
    .bind(fx.report_id)
    .bind(koor.account_id)
    .execute(&db.pool)
    .await
    .unwrap();

    let (st_bad_cyc, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/tasks",
        Some(&koor.access_token),
        Some(json!({
            "kind": "ASSISTANCE",
            "request_id": req_id,
            "subject_kind": "resident",
            "resident_id": resident_id,
            "cycle_id": other_cycle_id,
            "assignee_membership_id": fx.vol_mem
        })),
    )
    .await;
    assert_eq!(st_bad_cyc, StatusCode::UNPROCESSABLE_ENTITY);

    // 4. Ungranted volunteer (null-area & RT01-area) least privilege & scope_epoch check
    for v_creds in [&vol_null, &vol_rt01_ng] {
        let (st_hr_v, body_hr_v) = send_req(
            &app,
            Method::GET,
            "/api/v1/help-requests",
            Some(&v_creds.access_token),
            None,
        )
        .await;
        assert_eq!(st_hr_v, StatusCode::OK);
        assert_eq!(body_hr_v["data"].as_array().unwrap().len(), 0);

        let (st_t_false, _) = send_req(
            &app,
            Method::GET,
            "/api/v1/tasks?assignee_only=false",
            Some(&v_creds.access_token),
            None,
        )
        .await;
        assert_eq!(st_t_false, StatusCode::FORBIDDEN);

        let unauth_ack = json!({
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
            "actor_id": v_creds.account_id,
            "device_id": v_creds.device_id,
            "key_id": v_creds.key_id,
            "lease_id": v_creds.lease_id,
            "occurred_at": utc_now_plus(5),
            "expected_version": null,
            "payload": { "channel": "visit", "confirmation_method": "assisted", "task_id": null }
        });
        let (st_ua, body_ua) = send_req(
            &app,
            Method::POST,
            "/api/v1/sync/events",
            Some(&v_creds.access_token),
            Some(json!({ "events": [sign_event(v_creds, &unauth_ack)] })),
        )
        .await;
        assert_eq!(st_ua, StatusCode::OK);
        assert_eq!(body_ua["data"]["receipts"][0]["result"], "rejected");
        assert_eq!(body_ua["data"]["receipts"][0]["code"], "FORBIDDEN");

        let (st_chg_v, body_chg_v) = send_req(
            &app,
            Method::GET,
            "/api/v1/sync/changes?since=0&limit=50",
            Some(&v_creds.access_token),
            None,
        )
        .await;
        assert_eq!(st_chg_v, StatusCode::OK);
        let kinds: Vec<&str> = body_chg_v["data"]["changes"]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c["entity_kind"].as_str().unwrap())
            .collect();
        assert!(!kinds.contains(&"help_request"));
    }

    let (st_se, body_se) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&scope_epoch=999",
        Some(&vol_rt01_ng.access_token),
        None,
    )
    .await;
    assert_eq!(st_se, StatusCode::CONFLICT);
    assert_eq!(body_se["error"]["code"], "CURSOR_RESET_REQUIRED");

    db.cleanup().await;
}

#[tokio::test]
async fn t10_post_expiry_replay_midbatch_retryable_site_grant_and_concurrency() {
    let db = TempDb::create().await;
    let state = AppState::new(db.pool.clone(), MagmaMode::Fixture);
    state.ensure_server_trust_key().await.expect("trust key");
    let fx = seed_sync_fixture(&db.pool).await;
    let app = build_router(state);

    let koor = login_and_provision_device(&app, "koor_desa", "JagaSyncPass2026!", 0x91).await;
    let koor_acc_id = koor.account_id;
    let (_, body_open) = send_req(
        &app,
        Method::POST,
        "/api/v1/cycles",
        Some(&koor.access_token),
        Some(json!({ "report_version_id": fx.report_id })),
    )
    .await;
    let cycle_id = Uuid::parse_str(body_open["data"]["id"].as_str().unwrap()).unwrap();

    // Seed site, site-only volunteer, and second volunteer with CANCELLED & REVIEWED tasks only.
    let pw_hash = hash_password_sync("JagaSyncPass2026!").unwrap();
    let site_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, source) VALUES ($1, $2, 'SHELTER', 'Posko RT01', 'SIMULASI')",
    )
    .bind(site_id)
    .bind(fx.community_id)
    .execute(&db.pool)
    .await
    .unwrap();

    let vol_site_mem = Uuid::new_v4();
    let vol_task_mem = Uuid::new_v4();
    for (uname, mem_id) in [
        ("relawan_site_only", vol_site_mem),
        ("relawan_done_task", vol_task_mem),
    ] {
        let acc_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&db.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'volunteer', $4, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(fx.community_id)
        .bind(fx.rt01_id)
        .execute(&db.pool)
        .await
        .unwrap();
    }
    sqlx::query(
        r#"
        INSERT INTO staff_grants (
            id, community_id, membership_id, capability, area_id, site_id, mode, granted_by
        )
        VALUES ($1, $2, $3, 'verify_whereabouts', $4, $5, 'operational', $6)
        "#,
    )
    .bind(Uuid::new_v4())
    .bind(fx.community_id)
    .bind(vol_site_mem)
    .bind(fx.rt01_id)
    .bind(site_id)
    .bind(koor_acc_id)
    .execute(&db.pool)
    .await
    .unwrap();

    let vol_site =
        login_and_provision_device(&app, "relawan_site_only", "JagaSyncPass2026!", 0x92).await;
    let vol_task =
        login_and_provision_device(&app, "relawan_done_task", "JagaSyncPass2026!", 0x93).await;
    let warga_d1 = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x94).await;
    let warga_d2 = login_and_provision_device(&app, "warga_rt01", "JagaSyncPass2026!", 0x95).await;

    // Resident creates help_request; coordinator attaches CANCELLED and REVIEWED tasks to vol_task.
    let hr_ev_id = Uuid::new_v4();
    let hr_ev = json!({
        "schema_version": 2,
        "event_id": hr_ev_id,
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga_d1.account_id,
        "device_id": warga_d1.device_id,
        "key_id": warga_d1.key_id,
        "lease_id": warga_d1.lease_id,
        "occurred_at": utc_now_plus(1),
        "expected_version": null,
        "payload": { "category": "transport", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let (st_hr, body_hr) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &hr_ev)] })),
    )
    .await;
    assert_eq!(st_hr, StatusCode::OK, "hr_ev: {body_hr}");
    let hr_r0 = &body_hr["data"]["receipts"][0];
    assert_eq!(hr_r0["applied"], true);

    let (_, body_hrs) = send_req(
        &app,
        Method::GET,
        "/api/v1/help-requests",
        Some(&koor.access_token),
        None,
    )
    .await;
    let req_id = Uuid::parse_str(body_hrs["data"][0]["id"].as_str().unwrap()).unwrap();

    // 1. Site-only grant MUST NOT authorize unscoped household help_request, feed metadata, or assisted ACK.
    let (st_site_hr, body_site_hr) = send_req(
        &app,
        Method::GET,
        "/api/v1/help-requests",
        Some(&vol_site.access_token),
        None,
    )
    .await;
    assert_eq!(st_site_hr, StatusCode::OK);
    assert_eq!(body_site_hr["data"].as_array().unwrap().len(), 0);

    let (st_site_chg, body_site_chg) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/changes?since=0&limit=50",
        Some(&vol_site.access_token),
        None,
    )
    .await;
    assert_eq!(st_site_chg, StatusCode::OK);
    let site_kinds: Vec<&str> = body_site_chg["data"]["changes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["entity_kind"].as_str().unwrap())
        .collect();
    assert!(!site_kinds.contains(&"help_request"));

    let site_ack = json!({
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
        "actor_id": vol_site.account_id,
        "device_id": vol_site.device_id,
        "key_id": vol_site.key_id,
        "lease_id": vol_site.lease_id,
        "occurred_at": utc_now_plus(2),
        "expected_version": null,
        "payload": { "channel": "visit", "confirmation_method": "assisted", "task_id": null }
    });
    let (st_site_ack, body_site_ack) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol_site.access_token),
        Some(json!({ "events": [sign_event(&vol_site, &site_ack)] })),
    )
    .await;
    assert_eq!(st_site_ack, StatusCode::OK);
    assert_eq!(body_site_ack["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(body_site_ack["data"]["receipts"][0]["code"], "FORBIDDEN");

    // 2. CANCELLED / REVIEWED task assignments do NOT confer help_request, feed, or ACK authority.
    let task_cancel_id = Uuid::new_v4();
    let task_rev_id = Uuid::new_v4();
    for (tid, st_val) in [(task_cancel_id, "CANCELLED"), (task_rev_id, "REVIEWED")] {
        sqlx::query(
            r#"
            INSERT INTO tasks (
                id, community_id, mode, kind, request_id, subject_kind,
                household_id, cycle_id, assignee_membership_id, status, version, created_by
            )
            VALUES ($1, $2, 'operational', 'ASSISTANCE', $3, 'household', $4, $5, $6, $7, 1, $8)
            "#,
        )
        .bind(tid)
        .bind(fx.community_id)
        .bind(req_id)
        .bind(fx.hh_rt01)
        .bind(cycle_id)
        .bind(vol_task_mem)
        .bind(st_val)
        .bind(koor_acc_id)
        .execute(&db.pool)
        .await
        .unwrap();
    }

    let (st_done_hr, body_done_hr) = send_req(
        &app,
        Method::GET,
        "/api/v1/help-requests",
        Some(&vol_task.access_token),
        None,
    )
    .await;
    assert_eq!(st_done_hr, StatusCode::OK);
    assert_eq!(body_done_hr["data"].as_array().unwrap().len(), 0);

    for tid in [task_cancel_id, task_rev_id] {
        let dead_task_ack = json!({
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
            "actor_id": vol_task.account_id,
            "device_id": vol_task.device_id,
            "key_id": vol_task.key_id,
            "lease_id": vol_task.lease_id,
            "occurred_at": utc_now_plus(3),
            "expected_version": null,
            "payload": { "channel": "visit", "confirmation_method": "assisted", "task_id": tid }
        });
        let (st_dta, body_dta) = send_req(
            &app,
            Method::POST,
            "/api/v1/sync/events",
            Some(&vol_task.access_token),
            Some(json!({ "events": [sign_event(&vol_task, &dead_task_ack)] })),
        )
        .await;
        assert_eq!(st_dta, StatusCode::OK);
        assert_eq!(body_dta["data"]["receipts"][0]["result"], "rejected");
        assert_eq!(body_dta["data"]["receipts"][0]["code"], "FORBIDDEN");
    }

    // 3. Authenticated replay AFTER lease expiry preserves original persisted receipt (and rejects brand-new events).
    sqlx::query("UPDATE leases SET issued_at = NOW() - INTERVAL '10 minutes', expires_at = NOW() - INTERVAL '2 minutes' WHERE id = $1")
        .bind(warga_d1.lease_id)
        .execute(&db.pool)
        .await
        .unwrap();

    let (st_exp_rep, body_exp_rep) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &hr_ev)] })),
    )
    .await;
    assert_eq!(
        st_exp_rep,
        StatusCode::OK,
        "post-expiry replay: {body_exp_rep}"
    );
    let rep_r0 = &body_exp_rep["data"]["receipts"][0];
    assert_eq!(rep_r0["result"], hr_r0["result"]);
    assert_eq!(rep_r0["applied"], hr_r0["applied"]);
    assert_eq!(rep_r0["duplicate"], true);
    assert_eq!(rep_r0["code"], hr_r0["code"]);
    assert_eq!(rep_r0["change_seq"], hr_r0["change_seq"]);
    assert_eq!(rep_r0["resource_version"], hr_r0["resource_version"]);
    assert_eq!(rep_r0["server_received_at"], hr_r0["server_received_at"]);

    let new_on_expired = json!({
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
        "actor_id": warga_d1.account_id,
        "device_id": warga_d1.device_id,
        "key_id": warga_d1.key_id,
        "lease_id": warga_d1.lease_id,
        "occurred_at": utc_now_plus(4),
        "expected_version": null,
        "payload": { "category": "escort", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let (st_new_exp, body_new_exp) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &new_on_expired)] })),
    )
    .await;
    assert_eq!(st_new_exp, StatusCode::FORBIDDEN);
    assert_eq!(body_new_exp["error"]["code"], "LEASE_INVALID_OR_EXPIRED");

    // Re-extend warga_d1 lease for subsequent tests.
    sqlx::query("UPDATE leases SET issued_at = NOW() - INTERVAL '1 minute', expires_at = NOW() + INTERVAL '1 hour' WHERE id = $1")
        .bind(warga_d1.lease_id)
        .execute(&db.pool)
        .await
        .unwrap();

    // 4. Deterministic revocation BETWEEN batch items: item 0 commits, item 1 sees revoked lease -> retryable (NOT terminal review_required, zero DB rows for item 1).
    let ev_a_id = Uuid::new_v4();
    let ev_b_id = Uuid::new_v4();
    let ev_a = json!({
        "schema_version": 2,
        "event_id": ev_a_id,
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga_d1.account_id,
        "device_id": warga_d1.device_id,
        "key_id": warga_d1.key_id,
        "lease_id": warga_d1.lease_id,
        "occurred_at": utc_now_plus(5),
        "expected_version": null,
        "payload": { "category": "mobility", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let ev_b = json!({
        "schema_version": 2,
        "event_id": ev_b_id,
        "type": "HELP_REQUESTED",
        "community_id": fx.community_id,
        "mode": "operational",
        "cycle_id": cycle_id,
        "report_version_id": fx.report_id,
        "operation_id": null,
        "journal_id": null,
        "subject_kind": "household",
        "subject_id": fx.hh_rt01,
        "actor_id": warga_d2.account_id,
        "device_id": warga_d2.device_id,
        "key_id": warga_d2.key_id,
        "lease_id": warga_d2.lease_id,
        "occurred_at": utc_now_plus(6),
        "expected_version": null,
        "payload": { "category": "other", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });

    let mut tx_hold = db.pool.begin().await.unwrap();
    sqlx::query("SELECT id FROM leases WHERE id = $1 FOR UPDATE")
        .bind(warga_d2.lease_id)
        .execute(&mut *tx_hold)
        .await
        .unwrap();

    let batch_req = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d2.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &ev_a), sign_event(&warga_d2, &ev_b)] })),
    );
    let db_poll = db.pool.clone();
    let revoke_after_ev_a = async move {
        loop {
            let cnt: i64 =
                sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM events WHERE event_id = $1")
                    .bind(ev_a_id)
                    .fetch_one(&db_poll)
                    .await
                    .unwrap();
            if cnt == 1 {
                break;
            }
            tokio::task::yield_now().await;
        }
        sqlx::query("UPDATE leases SET revoked_at = NOW() WHERE id = $1")
            .bind(warga_d2.lease_id)
            .execute(&mut *tx_hold)
            .await
            .unwrap();
        tx_hold.commit().await.unwrap();
    };
    let ((st_mid, body_mid), _) = tokio::join!(batch_req, revoke_after_ev_a);
    assert_eq!(st_mid, StatusCode::OK, "mid-batch: {body_mid}");
    assert_eq!(body_mid["data"]["receipts"][0]["result"], "accepted");
    assert_eq!(body_mid["data"]["receipts"][0]["applied"], true);
    assert_eq!(body_mid["data"]["receipts"][1]["result"], "retryable");
    assert_eq!(body_mid["data"]["receipts"][1]["applied"], false);
    assert_eq!(
        body_mid["data"]["receipts"][1]["code"],
        "LEASE_INVALID_OR_EXPIRED"
    );
    let persisted_b: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM events WHERE event_id = $1")
            .bind(ev_b_id)
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert_eq!(persisted_b, 0);

    // 5. Concurrent requests on the SAME device (two distinct events + replay) must NOT deadlock.
    let ev_c1 = json!({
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
        "actor_id": warga_d1.account_id,
        "device_id": warga_d1.device_id,
        "key_id": warga_d1.key_id,
        "lease_id": warga_d1.lease_id,
        "occurred_at": utc_now_plus(7),
        "expected_version": null,
        "payload": { "category": "information_access", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let ev_c2 = json!({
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
        "actor_id": warga_d1.account_id,
        "device_id": warga_d1.device_id,
        "key_id": warga_d1.key_id,
        "lease_id": warga_d1.lease_id,
        "occurred_at": utc_now_plus(8),
        "expected_version": null,
        "payload": { "category": "escort", "subject_ref_id": fx.hh_rt01, "task_id": null }
    });
    let f1 = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &ev_c1)] })),
    );
    let f2 = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &ev_c2)] })),
    );
    let f3 = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&warga_d1.access_token),
        Some(json!({ "events": [sign_event(&warga_d1, &hr_ev)] })),
    );
    let ((st1, b1), (st2, b2), (st3, b3)) = tokio::join!(f1, f2, f3);
    assert_eq!(st1, StatusCode::OK, "c1: {b1}");
    assert_eq!(st2, StatusCode::OK, "c2: {b2}");
    assert_eq!(st3, StatusCode::OK, "replay: {b3}");
    assert_eq!(b1["data"]["receipts"][0]["applied"], true);
    assert_eq!(b2["data"]["receipts"][0]["applied"], true);
    assert_eq!(b3["data"]["receipts"][0]["duplicate"], true);

    db.cleanup().await;
}
