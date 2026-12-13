use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signer, SigningKey};
use jaga_backend::{
    app_state::AppState, auth::password::hash_password_sync, build_router, config::MagmaMode,
};
use serde_json::{json, Map, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use time::{format_description::well_known::Rfc3339, Duration as TimeDuration, OffsetDateTime};
use tower::ServiceExt;
use uuid::Uuid;

fn rfc3339_offset(secs: i64) -> String {
    let dt = OffsetDateTime::now_utc() + TimeDuration::seconds(secs);
    dt.replace_nanosecond(0)
        .unwrap_or(dt)
        .format(&Rfc3339)
        .unwrap()
}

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

fn canonicalize_jcs(value: &Value) -> String {
    match value {
        Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort();
            let mut out = String::from("{");
            for (idx, key) in keys.iter().enumerate() {
                if idx > 0 {
                    out.push(',');
                }
                out.push_str(&serde_json::to_string(key).unwrap());
                out.push(':');
                out.push_str(&canonicalize_jcs(&map[*key]));
            }
            out.push('}');
            out
        }
        Value::Array(arr) => {
            let mut out = String::from("[");
            for (idx, item) in arr.iter().enumerate() {
                if idx > 0 {
                    out.push(',');
                }
                out.push_str(&canonicalize_jcs(item));
            }
            out.push(']');
            out
        }
        _ => serde_json::to_string(value).unwrap(),
    }
}

struct DeviceCreds {
    access_token: String,
    account_id: Uuid,
    device_id: Uuid,
    key_id: Uuid,
    lease_id: Uuid,
    signing_key: SigningKey,
}

impl DeviceCreds {
    fn sign_event(&self, raw_body: Value) -> Value {
        let mut obj: Map<String, Value> = serde_json::from_value(raw_body).unwrap();
        obj.insert("actor_id".to_string(), json!(self.account_id));
        obj.insert("device_id".to_string(), json!(self.device_id));
        obj.insert("key_id".to_string(), json!(self.key_id));
        obj.insert("lease_id".to_string(), json!(self.lease_id));
        let canonical = canonicalize_jcs(&Value::Object(obj));
        let bytes = canonical.as_bytes();

        let mut domain_msg = Vec::with_capacity(14 + bytes.len());
        domain_msg.extend_from_slice(b"JAGA-EVENT-V2\0");
        domain_msg.extend_from_slice(bytes);
        let sig = self.signing_key.sign(&domain_msg);

        json!({
            "body_b64": URL_SAFE_NO_PAD.encode(bytes),
            "signature_b64": URL_SAFE_NO_PAD.encode(sig.to_bytes()),
        })
    }
}

async fn login_and_provision(
    app: &Router,
    username: &str,
    password: &str,
    seed_byte: u8,
) -> DeviceCreds {
    let (st, login) = send_req(
        app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": username, "password": password })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "login {username}: {login}");
    let access_token = login["data"]["access_token"].as_str().unwrap().to_string();
    let account_id = Uuid::parse_str(login["data"]["account_id"].as_str().unwrap()).unwrap();

    let signing_key = SigningKey::from_bytes(&[seed_byte; 32]);
    let pub_b64 = URL_SAFE_NO_PAD.encode(signing_key.verifying_key().to_bytes());
    let key_id = Uuid::new_v4();
    let (st, prov) = send_req(
        app,
        Method::POST,
        "/api/v1/devices/provision",
        Some(&access_token),
        Some(json!({
            "key_id": key_id,
            "public_key_b64": pub_b64,
            "label": format!("dev-{username}")
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "provision {username}: {prov}");

    DeviceCreds {
        access_token,
        account_id,
        device_id: Uuid::parse_str(prov["data"]["device_id"].as_str().unwrap()).unwrap(),
        key_id,
        lease_id: Uuid::parse_str(prov["data"]["lease"]["lease_id"].as_str().unwrap()).unwrap(),
        signing_key,
    }
}

struct OpFixture {
    community_id: Uuid,
    volcano_id: Uuid,
    hh01_id: Uuid,
    res_rt01: Uuid,
    res_rt03: Uuid,
    res_extra: Uuid,
    coord: DeviceCreds,
    vol_mem_id: Uuid,
    resident: DeviceCreds,
}

async fn seed_op_fixture(pool: &PgPool, app: &Router) -> OpFixture {
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt01 = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    let res_extra = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Uji Op', TRUE)",
    )
    .bind(community_id)
    .execute(pool)
    .await
    .unwrap();
    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)")
            .bind(aid)
            .bind(community_id)
            .bind(label)
            .execute(pool)
            .await
            .unwrap();
    }
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-op-01', 'fixture', 'Gunung Simulasi')")
        .bind(volcano_id)
        .execute(pool)
        .await
        .unwrap();

    for (hid, aid, code) in [
        (hh01_id, rt01_id, "RT01-001"),
        (hh03_id, rt03_id, "RT03-001"),
    ] {
        sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)")
            .bind(hid)
            .bind(community_id)
            .bind(aid)
            .bind(code)
            .execute(pool)
            .await
            .unwrap();
    }
    for (rid, hid, name) in [
        (res_rt01, hh01_id, "Warga Uji RT01"),
        (res_rt03, hh03_id, "Warga Uji RT03"),
        (res_extra, hh03_id, "Warga Tambahan RT03"),
    ] {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)")
            .bind(rid)
            .bind(community_id)
            .bind(hid)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
    }

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut vol_mem_id = Uuid::nil();

    for (uname, role, area, hh) in [
        ("desa_op", "coordinator", None, None),
        ("vol_op", "volunteer", Some(rt01_id), None),
        ("warga_op", "resident", Some(rt01_id), Some(hh01_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        if uname == "vol_op" {
            vol_mem_id = mem_id;
        }
        sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)")
            .bind(acc_id)
            .bind(uname)
            .bind(&pw_hash)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)")
            .bind(mem_id)
            .bind(acc_id)
            .bind(community_id)
            .bind(role)
            .bind(area)
            .bind(hh)
            .execute(pool)
            .await
            .unwrap();
    }

    let coord = login_and_provision(app, "desa_op", pw, 11).await;
    let resident = login_and_provision(app, "warga_op", pw, 13).await;

    OpFixture {
        community_id,
        volcano_id,
        hh01_id,
        res_rt01,
        res_rt03,
        res_extra,
        coord,
        vol_mem_id,
        resident,
    }
}

#[tokio::test]
async fn t09_t15_sites_operations_authority_gate_amendments_and_map() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    // 1. Create public shelter site with unknown (null) capacity & tri-state facilities
    let (st, site_a) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko Utama Simulasi",
            "latitude": -7.615,
            "longitude": 110.420,
            "state": "open",
            "capacity": null,
            "public_visible": true,
            "source": "SIMULASI",
            "facilities": { "accessible": true, "water": true, "toilet": null, "health_post": false }
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create site: {site_a}");
    let site_a_id = Uuid::parse_str(site_a["data"]["id"].as_str().unwrap()).unwrap();
    assert!(site_a["data"]["capacity"].is_null());

    // Guest GET /api/v1/public/sites shows only public_visible verified sites
    let (st, pub_sites) = send_req(&app, Method::GET, "/api/v1/public/sites", None, None).await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(pub_sites["data"].as_array().unwrap().len(), 1);
    assert_eq!(
        pub_sites["data"][0]["facilities"]["accessible"],
        json!(true)
    );
    assert!(pub_sites["data"][0]["facilities"]["toilet"].is_null());

    // Resident cannot PATCH site (403); coordinator CAS mismatch returns 409
    let (st, _) = send_req(
        &app,
        Method::PATCH,
        &format!("/api/v1/sites/{site_a_id}"),
        Some(&fix.resident.access_token),
        Some(json!({ "expected_version": 1, "state": "closed" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, conflict_site) = send_req(
        &app,
        Method::PATCH,
        &format!("/api/v1/sites/{site_a_id}"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 99, "state": "limited" })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(conflict_site["error"]["code"], "VERSION_CONFLICT");

    // 2. Operations authority gate: empty authority_ref or empty targets rejected (422)
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "   ",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:00:00Z",
            "target_person_ids": [fix.res_rt01]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-SIM-001",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:00:00Z",
            "target_person_ids": []
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    // Create draft operational operation with 2 targets
    let (st, op1) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-SIM-001",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:00:00Z",
            "target_person_ids": [fix.res_rt01, fix.res_rt03],
            "site_ids": [site_a_id]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create op1: {op1}");
    assert_eq!(op1["data"]["status"], "DRAFT");
    assert_eq!(op1["data"]["initial_targets_count"], 2);
    let op1_id = op1["data"]["id"].as_str().unwrap().to_string();

    // Open op1
    let (st, op1_open) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op1_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Aktivasi evakuasi simulasi" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(op1_open["data"]["status"], "OPEN");
    assert_eq!(op1_open["data"]["version"], 2);

    // Opening a second operational op fails with 409 OPERATION_ALREADY_OPEN
    let (st, op2) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-SIM-002",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:10:00Z",
            "target_person_ids": [fix.res_rt01]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let op2_id = op2["data"]["id"].as_str().unwrap();

    let (st, dup_open) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op2_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Ganda" })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(dup_open["error"]["code"], "OPERATION_ALREADY_OPEN");

    // Drill operation in parallel opens cleanly (isolated mode)
    let (st, drill_op) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "drill",
            "volcano_id": fix.volcano_id,
            "authority_ref": "DRILL-SIM-01",
            "authority_source": "Latihan Komunitas",
            "authority_issued_at": "2026-12-11T08:15:00Z",
            "target_person_ids": [fix.res_rt01]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let drill_op_id = drill_op["data"]["id"].as_str().unwrap();
    let (st, drill_open) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{drill_op_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Mulai drill" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(drill_open["data"]["status"], "OPEN");

    // 3. Amend target ADD + EXCLUDE preserves initial_targets_count
    let (st, bootstrap) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "{bootstrap}");
    let cursor = bootstrap["data"]["cursor"].as_str().unwrap();

    let (st, amended) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op1_id}/amend-targets"),
        Some(&fix.coord.access_token),
        Some(json!({
            "expected_version": 2,
            "action": "ADD",
            "resident_id": fix.res_extra,
            "reason": "Pendataan warga tambahan RT 03"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "amend ADD: {amended}");
    assert_eq!(amended["data"]["initial_targets_count"], 2);
    assert_eq!(amended["data"]["active_targets_count"], 3);
    assert_eq!(amended["data"]["version"], 3);

    let (st, excluded) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op1_id}/amend-targets"),
        Some(&fix.coord.access_token),
        Some(json!({
            "expected_version": 3,
            "action": "EXCLUDE",
            "resident_id": fix.res_extra,
            "reason": "Sudah pindah domisili sebelum evakuasi"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(excluded["data"]["initial_targets_count"], 2);
    assert_eq!(excluded["data"]["active_targets_count"], 2);
    assert_eq!(excluded["data"]["version"], 4);

    let (st, pulled) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "{pulled}");
    let target_changes: Vec<_> = pulled["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|item| item["entity_kind"] == "operation_target")
        .collect();
    assert_eq!(target_changes.len(), 2);
    for change in target_changes {
        assert_eq!(change["entity_id"], fix.res_extra.to_string());
        assert_eq!(change["scope_operation_id"], op1_id);
        assert_eq!(change["op"], "upsert");
        assert_eq!(change["entity"]["in_initial_snapshot"], false);
        assert!(change["entity"]["excluded_at"].is_string());
    }

    // 4. GET /api/v1/map/operational returns RT aggregates + site markers, zero resident PII
    let (st, map_resp) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/map/operational?mode=operational&operation_id={op1_id}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "map operational: {map_resp}");
    assert_eq!(
        map_resp["data"]["area_aggregates"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
    let map_str = map_resp.to_string();
    assert!(!map_str.contains("Warga Uji"));

    // 5. Close op1 preserves open help requests untouched (T43)
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'household', $3, $4, 'mobility', 'OPEN', $5, $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(fix.hh01_id)
    .bind(Uuid::parse_str(&op1_id).unwrap())
    .bind(fix.resident.account_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, closed) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op1_id}/close"),
        Some(&fix.coord.access_token),
        Some(json!({
            "expected_version": 4,
            "reason": "Fase tanggap darurat selesai sesuai arahan BPBD"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "close op1: {closed}");
    assert_eq!(closed["data"]["status"], "CLOSED");
    assert_eq!(closed["data"]["preserved_open_help_requests"], 1);

    temp.cleanup().await;
}

#[tokio::test]
async fn t12_t13_t14_t17_whereabouts_stays_visitors_and_conflict_resolution() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    // Create Site A and Site B
    let (_, s_a) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko A",
            "state": "open",
            "capacity": 30,
            "public_visible": true
        })),
    )
    .await;
    let site_a_id = Uuid::parse_str(s_a["data"]["id"].as_str().unwrap()).unwrap();

    let (_, s_b) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko B",
            "state": "open",
            "capacity": 20,
            "public_visible": true
        })),
    )
    .await;
    let site_b_id = Uuid::parse_str(s_b["data"]["id"].as_str().unwrap()).unwrap();

    // Grant cross-RT verify_whereabouts on Site A (area_id = NULL) to volunteer
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": fix.vol_mem_id,
            "capability": "verify_whereabouts",
            "site_id": site_a_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "issue site grant: {g_resp}");

    // Re-login & provision volunteer after grant bump so lease carries current scope_epoch
    let vol = login_and_provision(&app, "vol_op", "JagaTest2026!Secure", 22).await;

    // Open operation covering RT01, RT03, extra
    let (_, op_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-WB-01",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T09:00:00Z",
            "target_person_ids": [fix.res_rt01, fix.res_rt03],
            "site_ids": [site_a_id, site_b_id]
        })),
    )
    .await;
    let op_id = Uuid::parse_str(op_res["data"]["id"].as_str().unwrap()).unwrap();
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Mulai operasi" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // 1. Resident submits WHEREABOUTS_REPORTED for self (REPORTED_IN_TRANSIT) -> version=2
    let ev_rep = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_REPORTED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(1),
        "expected_version": null,
        "payload": {
            "status": "REPORTED_IN_TRANSIT",
            "site_id": site_a_id,
            "report_method": "self_report"
        }
    }));
    let (st, r1) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.resident.access_token),
        Some(json!({ "events": [ev_rep] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(r1["data"]["receipts"][0]["code"], "WHEREABOUTS_REPORTED");
    assert_eq!(r1["data"]["receipts"][0]["resource_version"], 2);

    // Resident tries to submit WHEREABOUTS_VERIFIED -> rejected FORBIDDEN
    let ev_forb = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(2),
        "expected_version": 2,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a_id,
            "method": "officer_physical",
            "evidence_ref": null
        }
    }));
    let (_, rf) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.resident.access_token),
        Some(json!({ "events": [ev_forb] })),
    )
    .await;
    assert_eq!(rf["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(rf["data"]["receipts"][0]["code"], "FORBIDDEN");

    // 2. Volunteer (site grant on Site A, cross-RT for res_rt03!) verifies arrival at Site A -> version=2 (from 1)
    let ev_ver_rt03 = vol.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt03,
        "occurred_at": rfc3339_offset(3),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a_id,
            "method": "officer_physical",
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (st, rv1) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol.access_token),
        Some(json!({ "events": [ev_ver_rt03] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rv1: {rv1}");
    assert_eq!(rv1["data"]["receipts"][0]["code"], "WHEREABOUTS_VERIFIED");
    assert_eq!(rv1["data"]["receipts"][0]["resource_version"], 2);

    // Volunteer verifies res_rt01 at Site A (expected_version = 2) -> version=3
    let ev_ver_rt01 = vol.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(4),
        "expected_version": 2,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a_id,
            "method": "officer_physical",
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (st, rv2) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol.access_token),
        Some(json!({ "events": [ev_ver_rt01] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rv2: {rv2}");
    assert_eq!(rv2["data"]["receipts"][0]["code"], "WHEREABOUTS_VERIFIED");
    assert_eq!(rv2["data"]["receipts"][0]["resource_version"], 3);

    // Later unverified self-report MUST NOT overwrite VERIFIED_SHELTER projection!
    let ev_late_rep = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_REPORTED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(5),
        "expected_version": null,
        "payload": {
            "status": "REPORTED_ELSEWHERE",
            "site_id": null,
            "report_method": "self_report"
        }
    }));
    let (_, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.resident.access_token),
        Some(json!({ "events": [ev_late_rep] })),
    )
    .await;

    let (st, targets) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/targets"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt01_proj = targets["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|t| t["resident_id"] == fix.res_rt01.to_string())
        .unwrap();
    assert_eq!(rt01_proj["status"], "VERIFIED_SHELTER");
    assert!(!rt01_proj["latest_report_observation_id"].is_null());

    let (st, bootstrap) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "{bootstrap}");
    let cursor = bootstrap["data"]["cursor"].as_str().unwrap();

    // 3. Conflicting arrival for res_rt03 at Site B with stale expected_version=1 -> review_required (no LWW)
    let ev_conflict = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt03,
        "occurred_at": rfc3339_offset(6),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_b_id,
            "method": "officer_physical",
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (_, rconf) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [ev_conflict] })),
    )
    .await;
    assert_eq!(rconf["data"]["receipts"][0]["result"], "review_required");
    assert_eq!(rconf["data"]["receipts"][0]["code"], "WHEREABOUTS_CONFLICT");

    // Check occupancy Site A: verified_occupancy=1 (res_rt01), disputed_occupancy=1 (res_rt03)
    let (st, occ_a) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_a_id}/occupancy?mode=operational&operation_id={op_id}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "occ_a: {occ_a}");
    assert_eq!(occ_a["data"]["verified_occupancy"], 1);
    assert_eq!(occ_a["data"]["disputed_occupancy"], 1);

    // 4. STAY_CHECKED_OUT closes res_rt01 stay at Site A -> VERIFIED_CHECKED_OUT, then transfer to Site B works!
    let ev_checkout = vol.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "STAY_CHECKED_OUT",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(7),
        "expected_version": 4,
        "payload": {
            "site_id": site_a_id,
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (st, rco) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol.access_token),
        Some(json!({ "events": [ev_checkout] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rco: {rco}");
    assert_eq!(rco["data"]["receipts"][0]["code"], "STAY_CHECKED_OUT");
    assert_eq!(rco["data"]["receipts"][0]["resource_version"], 5);

    let (st, pulled) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "{pulled}");
    let stays: Vec<_> = pulled["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|item| item["entity_kind"] == "stay")
        .map(|item| &item["entity"])
        .collect();
    assert!(stays
        .iter()
        .any(|stay| stay["resident_id"] == fix.res_rt03.to_string() && stay["conflict"] == true));
    assert!(stays
        .iter()
        .any(|stay| stay["resident_id"] == fix.res_rt01.to_string()
            && stay["checked_out_at"].is_string()
            && stay["checkout_observation_id"].is_string()));

    // 5. VISITOR_OBSERVED at Site A keeps unlisted_visitors separate, then match + amend
    let visitor_id = Uuid::new_v4();
    let ev_vis = vol.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "VISITOR_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "visitor",
        "subject_id": visitor_id,
        "occurred_at": rfc3339_offset(8),
        "expected_version": null,
        "payload": {
            "site_id": site_a_id,
            "observation_code": "WALK_IN"
        }
    }));
    let (st, rvis) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol.access_token),
        Some(json!({ "events": [ev_vis] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rvis: {rvis}");
    assert_eq!(rvis["data"]["receipts"][0]["code"], "VISITOR_OBSERVED");

    let (_, occ_after) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_a_id}/occupancy?mode=operational&operation_id={op_id}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(occ_after["data"]["verified_occupancy"], 0);
    assert_eq!(occ_after["data"]["historical_arrivals_count"], 2);
    assert_eq!(occ_after["data"]["unlisted_visitors_count"], 1);

    let (st, visitors) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/visitors?mode=operational&operation_id={op_id}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(visitors["data"].as_array().unwrap().len(), 1);

    let (st, matched) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{visitor_id}/match"),
        Some(&fix.coord.access_token),
        Some(json!({
            "decision": "MATCH",
            "resident_id": fix.res_extra,
            "reason": "Terverifikasi sebagai warga RT 03",
            "amend_into_operation": true,
            "expected_operation_version": 2
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "match visitor: {matched}");
    assert_eq!(matched["data"]["status"], "MATCHED");
    assert!(!matched["data"]["target_amendment_id"].is_null());

    // Whereabouts & Stays endpoints return complete audit history
    let (st, wb_list) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/whereabouts"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(wb_list["data"].as_array().unwrap().len() >= 5);

    let (st, stays_list) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(stays_list["data"].as_array().unwrap().len(), 2);

    temp.cleanup().await;
}

#[tokio::test]
async fn operation_stays_enforces_rt_area_and_volunteer_grant_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    let area_rows: Vec<(Uuid, String)> =
        sqlx::query_as("SELECT id, label FROM areas WHERE community_id = $1 ORDER BY label ASC")
            .bind(fix.community_id)
            .fetch_all(&temp.pool)
            .await
            .unwrap();
    let rt01_id = area_rows.iter().find(|(_, l)| l == "RT 01").unwrap().0;
    let rt03_id = area_rows.iter().find(|(_, l)| l == "RT 03").unwrap().0;

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut scoped_tokens = Vec::new();
    let mut vol_scoped_mem_id = Uuid::nil();

    for (uname, role, area_id) in [
        ("rt01_stays", "coordinator", Some(rt01_id)),
        ("rt03_stays", "coordinator", Some(rt03_id)),
        ("vol_stays", "volunteer", Some(rt01_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        if uname == "vol_stays" {
            vol_scoped_mem_id = mem_id;
        }
        sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)")
            .bind(acc_id)
            .bind(uname)
            .bind(&pw_hash)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)")
            .bind(mem_id)
            .bind(acc_id)
            .bind(fix.community_id)
            .bind(role)
            .bind(area_id)
            .execute(&temp.pool)
            .await
            .unwrap();

        let (st, login) = send_req(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        assert_eq!(st, StatusCode::OK, "login {uname}: {login}");
        scoped_tokens.push(login["data"]["access_token"].as_str().unwrap().to_string());
    }
    let rt01_tok = &scoped_tokens[0];
    let rt03_tok = &scoped_tokens[1];

    let (st, bootstrap) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "{bootstrap}");
    let cursor = bootstrap["data"]["cursor"].as_str().unwrap();

    let (_, s_a) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko A",
            "state": "open",
            "capacity": 50,
            "public_visible": true
        })),
    )
    .await;
    let site_a = Uuid::parse_str(s_a["data"]["id"].as_str().unwrap()).unwrap();

    let (_, s_b) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko B",
            "state": "open",
            "capacity": 50,
            "public_visible": true
        })),
    )
    .await;
    let site_b = Uuid::parse_str(s_b["data"]["id"].as_str().unwrap()).unwrap();

    let (_, op_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-STAYS-01",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T09:00:00Z",
            "target_person_ids": [fix.res_rt01, fix.res_rt03],
            "site_ids": [site_a, site_b]
        })),
    )
    .await;
    let op_id = Uuid::parse_str(op_res["data"]["id"].as_str().unwrap()).unwrap();
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Mulai operasi" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // Verify shelter stays for res_rt01 at site_a and res_rt03 at site_b via WHEREABOUTS_VERIFIED
    let ev_a = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(1),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a,
            "method": "officer_physical",
            "evidence_ref": null
        }
    }));
    let ev_b = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt03,
        "occurred_at": rfc3339_offset(2),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_b,
            "method": "officer_physical",
            "evidence_ref": null
        }
    }));
    let (st, ev_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [ev_a, ev_b] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "verify stays: {ev_resp}");

    // Grant volunteer verify_whereabouts ONLY for site_a in op_id, then re-login so token has updated scope_epoch
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_scoped_mem_id,
            "capability": "verify_whereabouts",
            "site_id": site_a,
            "operation_id": op_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "issue site grant: {g_resp}");

    let (_, vol_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "vol_stays", "password": pw })),
    )
    .await;
    let vol_tok = vol_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();
    let vol_tok = &vol_tok;

    // RT01 coordinator sees only res_rt01 stay (and querying site_b yields 0)
    let (st, rt01_stays) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt01 stays: {rt01_stays}");
    let rt01_rows = rt01_stays["data"].as_array().unwrap();
    assert_eq!(rt01_rows.len(), 1);
    assert_eq!(
        rt01_rows[0]["resident_id"].as_str().unwrap(),
        fix.res_rt01.to_string()
    );

    let (st, rt01_site_b) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays?site_id={site_b}"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(rt01_site_b["data"].as_array().unwrap().len(), 0);

    // RT03 coordinator sees only res_rt03 stay
    let (st, rt03_stays) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays"),
        Some(rt03_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt03 stays: {rt03_stays}");
    let rt03_rows = rt03_stays["data"].as_array().unwrap();
    assert_eq!(rt03_rows.len(), 1);
    assert_eq!(
        rt03_rows[0]["resident_id"].as_str().unwrap(),
        fix.res_rt03.to_string()
    );

    // Scoped volunteer sees only site_a stay
    let (st, vol_stays) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays"),
        Some(vol_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol stays: {vol_stays}");
    let vol_rows = vol_stays["data"].as_array().unwrap();
    assert_eq!(vol_rows.len(), 1);
    assert_eq!(vol_rows[0]["site_id"].as_str().unwrap(), site_a.to_string());

    // Desa coordinator sees both stays
    let (st, desa_stays) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/stays"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "desa stays: {desa_stays}");
    assert_eq!(desa_stays["data"].as_array().unwrap().len(), 2);

    for (token, resident_id, uri) in [
        (
            rt01_tok,
            fix.res_rt01,
            format!("/api/v1/sync/pull?cursor={cursor}"),
        ),
        (
            rt03_tok,
            fix.res_rt03,
            "/api/v1/sync/pull?mode=operational".to_owned(),
        ),
        (
            vol_tok,
            fix.res_rt01,
            "/api/v1/sync/pull?mode=operational".to_owned(),
        ),
    ] {
        let (st, pulled) = send_req(&app, Method::GET, &uri, Some(token), None).await;
        assert_eq!(st, StatusCode::OK, "{pulled}");
        for kind in ["operation_target", "stay"] {
            let changes: Vec<_> = pulled["data"]["items"]
                .as_array()
                .unwrap()
                .iter()
                .filter(|item| item["entity_kind"] == kind)
                .collect();
            assert!(!changes.is_empty(), "missing {kind}");
            for item in changes {
                assert_eq!(item["scope_operation_id"], op_id.to_string());
                assert_eq!(item["entity"]["resident_id"], resident_id.to_string());
            }
        }
    }

    temp.cleanup().await;
}

#[tokio::test]
async fn rt_coordinator_requires_grant_and_evidence_ref_rejects_pii() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let rt01_acc = Uuid::new_v4();
    let rt01_mem = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'rt01_grant_chk', $2, FALSE)",
    )
    .bind(rt01_acc)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'coordinator', $4, TRUE)",
    )
    .bind(rt01_mem)
    .bind(rt01_acc)
    .bind(fix.community_id)
    .bind(rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (_, s_a) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko Grant Check",
            "state": "open",
            "capacity": 40,
            "public_visible": true
        })),
    )
    .await;
    let site_a = Uuid::parse_str(s_a["data"]["id"].as_str().unwrap()).unwrap();

    let (_, op_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(&fix.coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": fix.volcano_id,
            "authority_ref": "SK-RT-GRANT",
            "authority_source": "BPBD",
            "authority_issued_at": "2026-12-11T09:00:00Z",
            "target_person_ids": [fix.res_rt01],
            "site_ids": [site_a]
        })),
    )
    .await;
    let op_id = Uuid::parse_str(op_res["data"]["id"].as_str().unwrap()).unwrap();
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/open"),
        Some(&fix.coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Mulai" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // 1. RT01 coordinator WITHOUT verify_whereabouts grant -> FORBIDDEN
    let rt01_dev = login_and_provision(&app, "rt01_grant_chk", pw, 91).await;
    let ev_no_grant = rt01_dev.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(1),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a,
            "method": "officer_physical",
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (st, res_no_grant) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&rt01_dev.access_token),
        Some(json!({ "events": [ev_no_grant] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(res_no_grant["data"]["receipts"][0]["code"], "FORBIDDEN");

    // 2. Grant verify_whereabouts to RT01 coordinator and re-provision
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": rt01_mem,
            "capability": "verify_whereabouts",
            "area_id": rt01_id,
            "site_id": site_a,
            "operation_id": op_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "grant rt01: {g_resp}");
    let rt01_granted = login_and_provision(&app, "rt01_grant_chk", pw, 92).await;

    // 3. Reject free text, prefixed names/slugs, phone numbers, nil/uppercase UUIDs in evidence_ref
    for bad_ref in [
        "Budi Santoso",
        "Siti",
        "ev-siti-01",
        "ref-budi-02",
        "ref-siti-aminah",
        "ba-budi-santoso-01",
        "ev-01",
        "081234567890",
        "0812-3456-7890",
        "ref-081234567890",
        "doc-081234567890",
        "doc:0812-3456-7890",
        "ref_6281234567890",
        "ev-08123456",
        "wa:08123456789",
        "00000000-0000-0000-0000-000000000000",
        "550E8400-E29B-41D4-A716-446655440000",
    ] {
        let ev_pii = rt01_granted.sign_event(json!({
            "schema_version": 2,
            "event_id": Uuid::new_v4(),
            "type": "WHEREABOUTS_VERIFIED",
            "community_id": fix.community_id,
            "mode": "operational",
            "cycle_id": null,
            "report_version_id": null,
            "operation_id": op_id,
            "journal_id": null,
            "subject_kind": "resident",
            "subject_id": fix.res_rt01,
            "occurred_at": rfc3339_offset(2),
            "expected_version": 1,
            "payload": {
                "verified_kind": "VERIFIED_SHELTER",
                "site_id": site_a,
                "method": "officer_physical",
                "evidence_ref": bad_ref
            }
        }));
        let (st, res_pii) = send_req(
            &app,
            Method::POST,
            "/api/v1/sync/events",
            Some(&rt01_granted.access_token),
            Some(json!({ "events": [ev_pii] })),
        )
        .await;
        assert_eq!(st, StatusCode::OK);
        assert_eq!(
            res_pii["data"]["receipts"][0]["code"],
            "INVALID_EVIDENCE_REF"
        );
    }

    // 4. Valid opaque evidence_ref succeeds with grant, and STAY_CHECKED_OUT succeeds
    let ev_ok = rt01_granted.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(3),
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": site_a,
            "method": "officer_physical",
            "evidence_ref": Uuid::new_v4().to_string()
        }
    }));
    let (st, res_ok) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&rt01_granted.access_token),
        Some(json!({ "events": [ev_ok] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        res_ok["data"]["receipts"][0]["code"],
        "WHEREABOUTS_VERIFIED"
    );

    let ev_co_pii = rt01_granted.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "STAY_CHECKED_OUT",
        "community_id": fix.community_id,
        "mode": "operational",
        "cycle_id": null,
        "report_version_id": null,
        "operation_id": op_id,
        "journal_id": null,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": rfc3339_offset(4),
        "expected_version": 2,
        "payload": {
            "site_id": site_a,
            "evidence_ref": "Siti Aminah"
        }
    }));
    let (st, res_co_pii) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&rt01_granted.access_token),
        Some(json!({ "events": [ev_co_pii] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        res_co_pii["data"]["receipts"][0]["code"],
        "INVALID_EVIDENCE_REF"
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn access_matrix_sites_operations_visitors_map_bootstrap_and_mode_occupancy() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;
    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 03'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let hh03_id: Uuid = sqlx::query_scalar(
        "SELECT household_id FROM residents WHERE community_id = $1 AND id = $2",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt03)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();

    // Create 3 sites: 1 public, 1 private for RT01 (site_a), 1 private for RT03 (site_b)
    let (st, s_pub) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko Publik Umum",
            "state": "open",
            "capacity": 80,
            "public_visible": true,
            "source": "desa"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "s_pub: {s_pub}");
    let site_pub = Uuid::parse_str(s_pub["data"]["id"].as_str().unwrap()).unwrap();

    let (st, s_a) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko Privat RT01",
            "state": "open",
            "capacity": 40,
            "public_visible": false,
            "source": "desa"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "s_a: {s_a}");
    let site_a = Uuid::parse_str(s_a["data"]["id"].as_str().unwrap()).unwrap();

    let (st, s_b) = send_req(
        &app,
        Method::POST,
        "/api/v1/sites",
        Some(&fix.coord.access_token),
        Some(json!({
            "kind": "SHELTER",
            "label": "Posko Privat RT03",
            "state": "open",
            "capacity": 40,
            "public_visible": false,
            "source": "desa"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "s_b: {s_b}");
    let site_b = Uuid::parse_str(s_b["data"]["id"].as_str().unwrap()).unwrap();

    // Seed Op1 (operational, RT01 target only, linked to site_a) and Op2 (operational, RT03 target only, linked to site_b)
    // plus OpDrill (drill, RT01 target, linked to site_a) to verify mode-separated occupancy on site_a!
    let op1 = Uuid::new_v4();
    let op2 = Uuid::new_v4();
    let op_drill = Uuid::new_v4();
    for (oid, mode, status, aref, res_id, hh_id, area_id, sid) in [
        (
            op1,
            "operational",
            "OPEN",
            "SK-MX-OP1",
            fix.res_rt01,
            fix.hh01_id,
            rt01_id,
            site_a,
        ),
        (
            op2,
            "operational",
            "CLOSED",
            "SK-MX-OP2",
            fix.res_rt03,
            hh03_id,
            rt03_id,
            site_b,
        ),
        (
            op_drill,
            "drill",
            "OPEN",
            "SK-MX-DRILL",
            fix.res_rt01,
            fix.hh01_id,
            rt01_id,
            site_a,
        ),
    ] {
        sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, $3, $4, $5, 'BPBD', NOW(), $6, $7)")
            .bind(oid)
            .bind(fix.community_id)
            .bind(mode)
            .bind(fix.volcano_id)
            .bind(aref)
            .bind(status)
            .bind(fix.coord.account_id)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO operation_sites (community_id, operation_id, site_id) VALUES ($1, $2, $3)",
        )
        .bind(fix.community_id)
        .bind(oid)
        .bind(sid)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query("INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5)")
            .bind(fix.community_id)
            .bind(oid)
            .bind(res_id)
            .bind(hh_id)
            .bind(area_id)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'VERIFIED_SHELTER')")
            .bind(fix.community_id)
            .bind(oid)
            .bind(res_id)
            .execute(&temp.pool)
            .await
            .unwrap();
        let obs_id = Uuid::new_v4();
        sqlx::query("INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())")
            .bind(obs_id)
            .bind(fix.community_id)
            .bind(oid)
            .bind(res_id)
            .bind(sid)
            .bind(fix.coord.account_id)
            .bind(Uuid::new_v4())
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW())")
            .bind(Uuid::new_v4())
            .bind(fix.community_id)
            .bind(oid)
            .bind(res_id)
            .bind(sid)
            .bind(obs_id)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    // Seed Visitor A at (op1, site_a) and Visitor B at (op2, site_b)
    let vis_a = Uuid::new_v4();
    let vis_b = Uuid::new_v4();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu Posko A', 'vis-a-01', $5, NOW(), 'UNMATCHED')")
        .bind(vis_a)
        .bind(fix.community_id)
        .bind(op1)
        .bind(site_a)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu Posko B', 'vis-b-01', $5, NOW(), 'UNMATCHED')")
        .bind(vis_b)
        .bind(fix.community_id)
        .bind(op2)
        .bind(site_b)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Create actors: RT01 coord, volunteer without grant (area RT01), volunteer without grant (area NULL), volunteer with grant on site_a
    let mut actor_tokens = std::collections::HashMap::new();
    let mut vol_site_a_mem = Uuid::nil();
    for (uname, role, area_opt) in [
        ("mx_rt01", "coordinator", Some(rt01_id)),
        ("mx_vol_nogrant_rt", "volunteer", Some(rt01_id)),
        ("mx_vol_nogrant_null", "volunteer", None),
        ("mx_vol_site_a", "volunteer", None),
    ] {
        let acc = Uuid::new_v4();
        let mem = Uuid::new_v4();
        sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)")
            .bind(acc)
            .bind(uname)
            .bind(&pw_hash)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)")
            .bind(mem)
            .bind(acc)
            .bind(fix.community_id)
            .bind(role)
            .bind(area_opt)
            .execute(&temp.pool)
            .await
            .unwrap();
        if uname == "mx_vol_site_a" {
            vol_site_a_mem = mem;
        }
        let (_, lg) = send_req(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        actor_tokens.insert(
            uname,
            lg["data"]["access_token"].as_str().unwrap().to_string(),
        );
    }

    // Grant verify_whereabouts strictly on site_a (operational) to mx_vol_site_a
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'verify_whereabouts', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(vol_site_a_mem)
        .bind(site_a)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let desa_tok = fix.coord.access_token.as_str();
    let rt01_tok = actor_tokens["mx_rt01"].as_str();
    let vol_ng_rt_tok = actor_tokens["mx_vol_nogrant_rt"].as_str();
    let vol_ng_null_tok = actor_tokens["mx_vol_nogrant_null"].as_str();
    let vol_sa_tok = actor_tokens["mx_vol_site_a"].as_str();
    let res_tok = fix.resident.access_token.as_str();

    let id_set = |arr: &[Value], key: &str| -> std::collections::HashSet<String> {
        arr.iter()
            .filter_map(|v| v[key].as_str().map(ToString::to_string))
            .collect()
    };

    // === 1. list_sites & mode-separated occupancy ===
    let (st, desa_sites_op) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational",
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let ds_op_arr = desa_sites_op["data"].as_array().unwrap();
    let ds_ids = id_set(ds_op_arr, "id");
    assert!(ds_ids.contains(&site_pub.to_string()));
    assert!(ds_ids.contains(&site_a.to_string()));
    assert!(ds_ids.contains(&site_b.to_string()));
    // Mode separation: site_a has 1 stay in operational AND 1 stay in drill -> operational MUST report 1, NOT 2!
    let site_a_op_dto = ds_op_arr
        .iter()
        .find(|s| s["id"] == site_a.to_string())
        .unwrap();
    assert_eq!(site_a_op_dto["active_stays_warning"], 1);
    let (st, desa_sites_drill) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=drill",
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let site_a_dr_dto = desa_sites_drill["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|s| s["id"] == site_a.to_string())
        .unwrap();
    assert_eq!(site_a_dr_dto["active_stays_warning"], 1);

    // RT01 sees public + site_a (RT01), NOT private site_b (RT03)
    let (st, rt_sites) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational",
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_sids = id_set(rt_sites["data"].as_array().unwrap(), "id");
    assert!(rt_sids.contains(&site_pub.to_string()));
    assert!(rt_sids.contains(&site_a.to_string()));
    assert!(
        !rt_sids.contains(&site_b.to_string()),
        "RT01 must not see private site_b: {rt_sids:?}"
    );

    // Volunteers without grant (both with RT area and area NULL) see 0 private sites (even when passing ?public_visible=false!)
    for (lbl, tok) in [
        ("vol_ng_rt", vol_ng_rt_tok),
        ("vol_ng_null", vol_ng_null_tok),
    ] {
        let (st, vs) = send_req(
            &app,
            Method::GET,
            "/api/v1/sites?mode=operational&public_visible=false",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::OK, "{lbl}: {vs}");
        assert_eq!(
            vs["data"].as_array().unwrap().len(),
            0,
            "{lbl} must not see private sites: {vs}"
        );
    }

    // Volunteer with grant on site_a sees public + site_a, NOT private site_b
    let (st, vsa) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational",
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let vsa_ids = id_set(vsa["data"].as_array().unwrap(), "id");
    assert!(vsa_ids.contains(&site_a.to_string()));
    assert!(
        !vsa_ids.contains(&site_b.to_string()),
        "site_a grant must not open site_b"
    );

    // Guest sees ONLY public site; resident gets 403 on private /api/v1/sites
    let (st, pub_sites) = send_req(&app, Method::GET, "/api/v1/public/sites", None, None).await;
    assert_eq!(st, StatusCode::OK);
    let pub_ids = id_set(pub_sites["data"].as_array().unwrap(), "id");
    assert!(pub_ids.contains(&site_pub.to_string()));
    assert!(!pub_ids.contains(&site_a.to_string()));
    assert!(!pub_ids.contains(&site_b.to_string()));
    let (st, _) = send_req(&app, Method::GET, "/api/v1/sites", Some(res_tok), None).await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // === 2. list_operations ===
    let (st, desa_ops) = send_req(
        &app,
        Method::GET,
        "/api/v1/operations?mode=operational",
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let d_op_ids = id_set(desa_ops["data"].as_array().unwrap(), "id");
    assert!(d_op_ids.contains(&op1.to_string()) && d_op_ids.contains(&op2.to_string()));

    let (st, rt_ops) = send_req(
        &app,
        Method::GET,
        "/api/v1/operations?mode=operational",
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_op_ids = id_set(rt_ops["data"].as_array().unwrap(), "id");
    assert!(rt_op_ids.contains(&op1.to_string()));
    assert!(
        !rt_op_ids.contains(&op2.to_string()),
        "RT01 must not see RT03-only op2"
    );

    for tok in [vol_ng_rt_tok, vol_ng_null_tok] {
        let (st, v_ops) = send_req(
            &app,
            Method::GET,
            "/api/v1/operations?mode=operational",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::OK);
        assert_eq!(v_ops["data"].as_array().unwrap().len(), 0);
    }

    let (st, vsa_ops) = send_req(
        &app,
        Method::GET,
        "/api/v1/operations?mode=operational",
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let vsa_op_ids = id_set(vsa_ops["data"].as_array().unwrap(), "id");
    assert!(vsa_op_ids.contains(&op1.to_string()));
    assert!(!vsa_op_ids.contains(&op2.to_string()));

    // === 3. get_site_occupancy ===
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_a}/occupancy?mode=operational"),
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_b}/occupancy?mode=operational"),
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_a}/occupancy?mode=operational"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_b}/occupancy?mode=operational"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT01 must not read site_b occupancy"
    );

    for tok in [vol_ng_rt_tok, vol_ng_null_tok, res_tok] {
        let (st, _) = send_req(
            &app,
            Method::GET,
            &format!("/api/v1/sites/{site_a}/occupancy?mode=operational"),
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::FORBIDDEN);
    }

    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_a}/occupancy?mode=operational"),
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_b}/occupancy?mode=operational"),
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // === 4. list_visitors (WITHOUT optional site_id/operation_id query filters!) ===
    let (st, d_vis) = send_req(
        &app,
        Method::GET,
        "/api/v1/visitors?mode=operational",
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let d_vids = id_set(d_vis["data"].as_array().unwrap(), "id");
    assert!(d_vids.contains(&vis_a.to_string()) && d_vids.contains(&vis_b.to_string()));

    let (st, rt_vis) = send_req(
        &app,
        Method::GET,
        "/api/v1/visitors?mode=operational",
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_vids = id_set(rt_vis["data"].as_array().unwrap(), "id");
    assert!(rt_vids.contains(&vis_a.to_string()));
    assert!(
        !rt_vids.contains(&vis_b.to_string()),
        "RT01 must not see RT03 visitor"
    );

    for tok in [vol_ng_rt_tok, vol_ng_null_tok, res_tok] {
        let (st, _) = send_req(
            &app,
            Method::GET,
            "/api/v1/visitors?mode=operational",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::FORBIDDEN);
    }

    let (st, vsa_vis) = send_req(
        &app,
        Method::GET,
        "/api/v1/visitors?mode=operational",
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol site_a visitors: {vsa_vis}");
    let vsa_vids = id_set(vsa_vis["data"].as_array().unwrap(), "id");
    assert!(vsa_vids.contains(&vis_a.to_string()));
    assert!(
        !vsa_vids.contains(&vis_b.to_string()),
        "site_a grant must not open site_b visitor"
    );

    // === 5. get_operational_map ===
    let (st, d_map) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/map/operational?mode=operational&operation_id={op1}"),
        Some(desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let dm_sids = id_set(d_map["data"]["sites"].as_array().unwrap(), "site_id");
    assert!(dm_sids.contains(&site_a.to_string()) && dm_sids.contains(&site_b.to_string()));

    let (st, rt_map) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/map/operational?mode=operational&operation_id={op1}"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rtm_sids = id_set(rt_map["data"]["sites"].as_array().unwrap(), "site_id");
    assert!(rtm_sids.contains(&site_a.to_string()));
    assert!(
        !rtm_sids.contains(&site_b.to_string()),
        "RT01 map must not include private site_b"
    );
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/map/operational?mode=operational&operation_id={op2}"),
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT01 must not view map for RT03-only op2"
    );

    for tok in [vol_ng_rt_tok, vol_ng_null_tok, res_tok] {
        let (st, _) = send_req(
            &app,
            Method::GET,
            "/api/v1/map/operational?mode=operational",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(
            st,
            StatusCode::FORBIDDEN,
            "unscoped user must be forbidden on operational map"
        );
    }

    let (st, vsa_map) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/map/operational?mode=operational&operation_id={op1}"),
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vsa_map: {vsa_map}");
    let vsam_sids = id_set(vsa_map["data"]["sites"].as_array().unwrap(), "site_id");
    assert!(vsam_sids.contains(&site_a.to_string()));
    assert!(!vsam_sids.contains(&site_b.to_string()));

    // === 6. bootstrap snapshot ===
    let (st, rt_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rtb_sids = id_set(
        rt_boot["data"]["snapshot"]["sites"].as_array().unwrap(),
        "id",
    );
    let rtb_oids = id_set(
        rt_boot["data"]["snapshot"]["operations"]
            .as_array()
            .unwrap(),
        "id",
    );
    let rtb_vids = id_set(
        rt_boot["data"]["snapshot"]["visitors"].as_array().unwrap(),
        "id",
    );
    assert!(rtb_sids.contains(&site_a.to_string()) && !rtb_sids.contains(&site_b.to_string()));
    assert!(rtb_oids.contains(&op1.to_string()) && !rtb_oids.contains(&op2.to_string()));
    assert!(rtb_vids.contains(&vis_a.to_string()) && !rtb_vids.contains(&vis_b.to_string()));

    for tok in [vol_ng_rt_tok, vol_ng_null_tok] {
        let (st, vb) = send_req(
            &app,
            Method::GET,
            "/api/v1/bootstrap?mode=operational",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::OK);
        let vb_sids = id_set(vb["data"]["snapshot"]["sites"].as_array().unwrap(), "id");
        assert!(vb_sids.contains(&site_pub.to_string()));
        assert!(!vb_sids.contains(&site_a.to_string()) && !vb_sids.contains(&site_b.to_string()));
        assert_eq!(
            vb["data"]["snapshot"]["operations"]
                .as_array()
                .unwrap()
                .len(),
            0
        );
        assert_eq!(
            vb["data"]["snapshot"]["visitors"].as_array().unwrap().len(),
            0
        );
    }

    let (st, vsa_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(vol_sa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let vsab_sids = id_set(
        vsa_boot["data"]["snapshot"]["sites"].as_array().unwrap(),
        "id",
    );
    let vsab_oids = id_set(
        vsa_boot["data"]["snapshot"]["operations"]
            .as_array()
            .unwrap(),
        "id",
    );
    let vsab_vids = id_set(
        vsa_boot["data"]["snapshot"]["visitors"].as_array().unwrap(),
        "id",
    );
    assert!(vsab_sids.contains(&site_a.to_string()) && !vsab_sids.contains(&site_b.to_string()));
    assert!(vsab_oids.contains(&op1.to_string()) && !vsab_oids.contains(&op2.to_string()));
    assert!(vsab_vids.contains(&vis_a.to_string()) && !vsab_vids.contains(&vis_b.to_string()));

    let (st, res_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(res_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rb_sids = id_set(
        res_boot["data"]["snapshot"]["sites"].as_array().unwrap(),
        "id",
    );
    assert!(rb_sids.contains(&site_pub.to_string()));
    assert!(!rb_sids.contains(&site_a.to_string()) && !rb_sids.contains(&site_b.to_string()));

    temp.cleanup().await;
}

#[tokio::test]
async fn shared_site_multi_op_occupancy_task_only_mixed_rt_op_and_deterministic_map_regression() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 03'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let hh03_id: Uuid = sqlx::query_scalar(
        "SELECT household_id FROM residents WHERE community_id = $1 AND id = $2",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt03)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    // Create sites:
    // - site_shared (private): shared by op_rt01 (RT01) AND op_rt03_open (RT03)
    // - site_pub (public): has an active stay in op_rt03_open
    // - site_mix_rt01 (private) & site_mix_rt03 (private): attached to mixed-RT op_mix
    let mut created_sites = Vec::new();
    for (label, pub_vis) in [
        ("Posko Bersama Lintas Op", false),
        ("Posko Publik Lintas Op", true),
        ("Posko Mix Khusus RT01", false),
        ("Posko Mix Khusus RT03", false),
    ] {
        let (st, s_res) = send_req(
            &app,
            Method::POST,
            "/api/v1/sites",
            Some(&fix.coord.access_token),
            Some(json!({
                "kind": "SHELTER",
                "label": label,
                "state": "open",
                "capacity": 50,
                "public_visible": pub_vis,
                "source": "desa"
            })),
        )
        .await;
        assert_eq!(st, StatusCode::CREATED, "create site {label}: {s_res}");
        created_sites.push(Uuid::parse_str(s_res["data"]["id"].as_str().unwrap()).unwrap());
    }
    let site_shared = created_sites[0];
    let site_pub = created_sites[1];
    let site_mix_rt01 = created_sites[2];
    let site_mix_rt03 = created_sites[3];

    // Add a second RT03 resident so op_rt03_open can have 1 stay at site_shared AND 1 stay at site_pub
    let res_rt03_b = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03 Kedua', 'ADULT', TRUE)",
    )
    .bind(res_rt03_b)
    .bind(fix.community_id)
    .bind(hh03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Seed op_rt01 (CLOSED, operational, RT01 target staying at site_shared)
    // and op_rt03_open (OPEN, operational, RT03 targets staying at site_shared and site_pub)
    let op_rt01 = Uuid::new_v4();
    let op_rt03_open = Uuid::new_v4();
    let op_mix = Uuid::new_v4();
    for (oid, st_str, aref) in [
        (op_rt01, "CLOSED", "SK-SHARED-OP1"),
        (op_rt03_open, "OPEN", "SK-SHARED-OP2-OPEN"),
        (op_mix, "DRAFT", "SK-MIXED-RT01-RT03"),
    ] {
        sqlx::query(
            "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, opened_at, created_by) VALUES ($1, $2, 'operational', $3, $4, 'BPBD', NOW(), $5, CASE WHEN $5 = 'OPEN' THEN NOW() ELSE NULL END, $6)",
        )
        .bind(oid)
        .bind(fix.community_id)
        .bind(fix.volcano_id)
        .bind(aref)
        .bind(st_str)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    for (oid, sid) in [
        (op_rt01, site_shared),
        (op_rt03_open, site_shared),
        (op_rt03_open, site_pub),
        (op_mix, site_mix_rt01),
        (op_mix, site_mix_rt03),
    ] {
        sqlx::query(
            "INSERT INTO operation_sites (community_id, operation_id, site_id) VALUES ($1, $2, $3)",
        )
        .bind(fix.community_id)
        .bind(oid)
        .bind(sid)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    for (oid, res_id, hh_id, area_id, sid) in [
        (op_rt01, fix.res_rt01, fix.hh01_id, rt01_id, site_shared),
        (op_rt03_open, fix.res_rt03, hh03_id, rt03_id, site_shared),
        (op_rt03_open, res_rt03_b, hh03_id, rt03_id, site_pub),
        (op_mix, fix.res_rt01, fix.hh01_id, rt01_id, site_mix_rt01),
        (op_mix, fix.res_rt03, hh03_id, rt03_id, site_mix_rt03),
    ] {
        sqlx::query(
            "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE)",
        )
        .bind(fix.community_id)
        .bind(oid)
        .bind(res_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'VERIFIED_SHELTER')",
        )
        .bind(fix.community_id)
        .bind(oid)
        .bind(res_id)
        .execute(&temp.pool)
        .await
        .unwrap();
        let obs_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())",
        )
        .bind(obs_id)
        .bind(fix.community_id)
        .bind(oid)
        .bind(res_id)
        .bind(sid)
        .bind(fix.coord.account_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW())",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(oid)
        .bind(res_id)
        .bind(sid)
        .bind(obs_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Visitors on site_shared: 1 in op_rt01, 1 in op_rt03_open, plus 1 on site_pub in op_rt03_open
    for (oid, sid, code) in [
        (op_rt01, site_shared, "vis-shared-op1"),
        (op_rt03_open, site_shared, "vis-shared-op2"),
        (op_rt03_open, site_pub, "vis-pub-op2"),
    ] {
        sqlx::query(
            "INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu Uji', $5, $6, NOW(), 'UNMATCHED')",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(oid)
        .bind(sid)
        .bind(code)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Create actors:
    // - sh_rt01: RT01 coordinator
    // - sh_vol_op1: volunteer with multi-dimensional grant (site_shared + op_rt01 + rt01_id)
    // - sh_vol_bad_dim: volunteer with mismatched grant (site_shared + op_rt01 + rt03_id -> op_rt01 has no RT03!)
    // - sh_vol_task_only: volunteer with ONLY an active assigned task on fix.res_rt01 in op_rt01 (no staff_grants)
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut toks = std::collections::HashMap::new();
    let mut mems = std::collections::HashMap::new();
    for (uname, role, area_opt) in [
        ("sh_rt01", "coordinator", Some(rt01_id)),
        ("sh_vol_op1", "volunteer", None),
        ("sh_vol_bad_dim", "volunteer", None),
        ("sh_vol_task_only", "volunteer", None),
    ] {
        let acc = Uuid::new_v4();
        let mem = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)",
        )
        .bind(mem)
        .bind(acc)
        .bind(fix.community_id)
        .bind(role)
        .bind(area_opt)
        .execute(&temp.pool)
        .await
        .unwrap();
        mems.insert(uname, mem);
        let (_, lg) = send_req(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        toks.insert(
            uname,
            lg["data"]["access_token"].as_str().unwrap().to_string(),
        );
    }

    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'verify_whereabouts', $4, $5, $6, $7)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(mems["sh_vol_op1"])
    .bind(site_shared)
    .bind(op_rt01)
    .bind(rt01_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'verify_whereabouts', $4, $5, $6, $7)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(mems["sh_vol_bad_dim"])
    .bind(site_shared)
    .bind(op_rt01)
    .bind(rt03_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'OUTREACH', 'resident', $3, $4, $5, 'ASSIGNED', $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(op_rt01)
    .bind(mems["sh_vol_task_only"])
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // 1. Desa coordinator sees combined occupancy = 2 across op_rt01 + op_rt03_open when operation_id is omitted
    let (st, desa_occ_all) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(desa_occ_all["data"]["verified_occupancy"], 2);
    assert_eq!(desa_occ_all["data"]["unlisted_visitors_count"], 2);

    // 2. Volunteer with grant (site_shared + op_rt01 + RT01):
    //    - with operation_id=op_rt01 -> 200 OK, occupancy=1, visitors=1
    //    - WITHOUT operation_id -> 200 OK, ONLY op_rt01's occupancy=1, visitors=1 (NEVER leaks op_rt03_open!)
    //    - with operation_id=op_rt03_open -> 403 FORBIDDEN!
    let (st, v1_occ_op1) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational&operation_id={op_rt01}"),
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol op1 occupancy: {v1_occ_op1}");
    assert_eq!(v1_occ_op1["data"]["verified_occupancy"], 1);
    assert_eq!(v1_occ_op1["data"]["unlisted_visitors_count"], 1);

    let (st, v1_occ_no_op) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "vol op1 occupancy without op_id: {v1_occ_no_op}"
    );
    assert_eq!(
        v1_occ_no_op["data"]["verified_occupancy"], 1,
        "must not leak op_rt03_open occupancy on shared site"
    );
    assert_eq!(
        v1_occ_no_op["data"]["unlisted_visitors_count"], 1,
        "must not leak op_rt03_open visitors on shared site"
    );
    assert_eq!(v1_occ_no_op["data"]["historical_arrivals_count"], 1);

    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!(
            "/api/v1/sites/{site_shared}/occupancy?mode=operational&operation_id={op_rt03_open}"
        ),
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "op1 grant must be forbidden from op_rt03_open occupancy"
    );

    // list_sites for sh_vol_op1: active_stays_warning on site_shared is 1 (not 2!), and 0 on site_pub!
    let (st, v1_sites) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational",
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let v1_s_arr = v1_sites["data"].as_array().unwrap();
    let v1_shared_dto = v1_s_arr
        .iter()
        .find(|s| s["id"] == site_shared.to_string())
        .unwrap();
    assert_eq!(v1_shared_dto["active_stays_warning"], 1);
    let v1_pub_dto = v1_s_arr
        .iter()
        .find(|s| s["id"] == site_pub.to_string())
        .unwrap();
    assert_eq!(
        v1_pub_dto["active_stays_warning"], 0,
        "public site visibility must not expose unauthorized occupancy warning"
    );

    // 3. Mismatched AND-grant (site_shared + op_rt01 + RT03) -> site_id match alone MUST NOT bypass area dimension!
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&toks["sh_vol_bad_dim"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);
    let (st, bad_dim_sites) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational&public_visible=false",
        Some(&toks["sh_vol_bad_dim"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(bad_dim_sites["data"].as_array().unwrap().len(), 0);

    // 4. Task-only volunteer (no staff_grants) requesting occupancy with or without operation_id -> 403 FORBIDDEN!
    for url in [
        format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        format!("/api/v1/sites/{site_shared}/occupancy?mode=operational&operation_id={op_rt01}"),
    ] {
        let (st, _) = send_req(
            &app,
            Method::GET,
            &url,
            Some(&toks["sh_vol_task_only"]),
            None,
        )
        .await;
        assert_eq!(
            st,
            StatusCode::FORBIDDEN,
            "task-only volunteer must not read site occupancy aggregate: {url}"
        );
    }
    let (st, task_sites) = send_req(
        &app,
        Method::GET,
        "/api/v1/sites?mode=operational",
        Some(&toks["sh_vol_task_only"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let ts_shared = task_sites["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|s| s["id"] == site_shared.to_string())
        .expect("task-only volunteer sees site location metadata");
    assert_eq!(
        ts_shared["active_stays_warning"], 0,
        "task-only volunteer must not receive site occupancy warning"
    );

    // 5. Mixed-RT operation (op_mix: RT01 + RT03 targets, site_mix_rt01 + site_mix_rt03):
    //    RT01 coordinator must only see RT01 target counts (1) and site_mix_rt01 (not site_mix_rt03)!
    let (st, desa_ops) = send_req(
        &app,
        Method::GET,
        "/api/v1/operations?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let desa_mix = desa_ops["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|o| o["id"] == op_mix.to_string())
        .unwrap();
    assert_eq!(desa_mix["initial_targets_count"], 2);
    assert_eq!(desa_mix["active_targets_count"], 2);
    assert_eq!(desa_mix["site_ids"].as_array().unwrap().len(), 2);

    let (st, rt01_ops) = send_req(
        &app,
        Method::GET,
        "/api/v1/operations?mode=operational",
        Some(&toks["sh_rt01"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt01_mix = rt01_ops["data"]
        .as_array()
        .unwrap()
        .iter()
        .find(|o| o["id"] == op_mix.to_string())
        .expect("RT01 sees mixed op metadata");
    assert_eq!(
        rt01_mix["initial_targets_count"], 1,
        "RT01 must not see RT03 target count in OperationDto"
    );
    assert_eq!(rt01_mix["active_targets_count"], 1);
    let rt01_mix_sites: Vec<String> = rt01_mix["site_ids"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_string())
        .collect();
    assert_eq!(rt01_mix_sites, vec![site_mix_rt01.to_string()]);

    // 6. Operational map when OPEN operation (op_rt03_open) is outside RT01 / sh_vol_op1 scope:
    //    must return operation_id = null, area_aggregates = [], and 0 marker occupancy/visitors (never cross-op fallback!)
    for (lbl, tok) in [
        ("rt01", toks["sh_rt01"].as_str()),
        ("vol_op1", toks["sh_vol_op1"].as_str()),
    ] {
        let (st, mp) = send_req(
            &app,
            Method::GET,
            "/api/v1/map/operational?mode=operational",
            Some(tok),
            None,
        )
        .await;
        assert_eq!(st, StatusCode::OK, "{lbl} map: {mp}");
        assert!(
            mp["data"]["operation_id"].is_null(),
            "{lbl} must not bind out-of-scope OPEN op_rt03_open"
        );
        assert_eq!(mp["data"]["area_aggregates"].as_array().unwrap().len(), 0);
        for marker in mp["data"]["sites"].as_array().unwrap() {
            assert_eq!(
                marker["verified_occupancy"], 0,
                "{lbl} map marker must not fall back to cross-op occupancy: {marker}"
            );
            assert_eq!(
                marker["unlisted_visitors_count"], 0,
                "{lbl} map marker must not fall back to cross-op visitors: {marker}"
            );
        }
    }

    // 7. Expired & revoked grants MUST fail closed (403 on occupancy, 0 private sites)
    sqlx::query(
        "UPDATE staff_grants SET expires_at = NOW() - INTERVAL '5 minutes' WHERE membership_id = $1",
    )
    .bind(mems["sh_vol_op1"])
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "expired grant must be forbidden from site occupancy"
    );

    sqlx::query(
        "UPDATE staff_grants SET expires_at = NOW() + INTERVAL '1 hour', revoked_at = NOW() WHERE membership_id = $1",
    )
    .bind(mems["sh_vol_op1"])
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&toks["sh_vol_op1"]),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "revoked grant must be forbidden from site occupancy"
    );

    // 8. Visitor with operation_id = NULL on a site with a drill stay MUST NOT leak into operational mode!
    let op_drill = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, opened_at, created_by) VALUES ($1, $2, 'drill', $3, 'SK-DRILL-VIS', 'BPBD', NOW(), 'OPEN', NOW(), $4)",
    )
    .bind(op_drill)
    .bind(fix.community_id)
    .bind(fix.volcano_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE)",
    )
    .bind(fix.community_id)
    .bind(op_drill)
    .bind(fix.res_rt01)
    .bind(fix.hh01_id)
    .bind(rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let drill_obs = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())",
    )
    .bind(drill_obs)
    .bind(fix.community_id)
    .bind(op_drill)
    .bind(fix.res_rt01)
    .bind(site_shared)
    .bind(fix.coord.account_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW())",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(op_drill)
    .bind(fix.res_rt01)
    .bind(site_shared)
    .bind(drill_obs)
    .execute(&temp.pool)
    .await
    .unwrap();

    let drill_journal_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO contingency_journals (id, community_id, mode, authority_ref, authority_source, authority_observed_at, actor_id, status) VALUES ($1, $2, 'drill', 'SK-DRILL-JRN', 'BPBD', NOW(), $3, 'PROVISIONAL')",
    )
    .bind(drill_journal_id)
    .bind(fix.community_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let null_op_vis_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO visitors (id, community_id, operation_id, journal_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, NULL, $3, $4, 'Tamu Drill Tanpa Op', 'vis-null-op', $5, NOW(), 'UNMATCHED')",
    )
    .bind(null_op_vis_id)
    .bind(fix.community_id)
    .bind(drill_journal_id)
    .bind(site_shared)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, rt_vis_op) = send_req(
        &app,
        Method::GET,
        "/api/v1/visitors?mode=operational",
        Some(&toks["sh_rt01"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_vis_ids: Vec<&str> = rt_vis_op["data"]
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|v| v["id"].as_str())
        .collect();
    assert!(
        !rt_vis_ids.contains(&null_op_vis_id.to_string().as_str()),
        "visitor with operation_id=NULL must not leak into operational visitors list"
    );

    let (st, desa_occ_after_null_vis) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sites/{site_shared}/occupancy?mode=operational"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        desa_occ_after_null_vis["data"]["unlisted_visitors_count"], 2,
        "visitor with operation_id=NULL must not be counted in operational occupancy"
    );

    temp.cleanup().await;
}

/// Regression tests 1-4 for `POST /api/v1/visitors/{id}/match`:
/// 1. Operational grant cannot match a drill contingency-journal visitor with `operation_id = NULL`.
/// 2. RT01 area-only grant cannot match a visitor in an RT03 site/operation.
/// 3. `review_conflict` without `manage_operation` can MATCH/NO_MATCH but cannot `amend_into_operation = true`.
/// 4. Amending into a CLOSED operation is rejected (409), while a valid amend increments `operations.version`
///    and emits `operation` + `person_operation_state` change log rows.
#[tokio::test]
async fn visitor_match_enforces_mode_resource_area_manage_operation_and_version_changelog() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_op_fixture(&temp.pool, &app).await;

    let site_a = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko A Match', 'open', 30, TRUE, 'test')",
    )
    .bind(site_a)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    let res_rt03_extra = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 Match', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-M-001', TRUE)",
    )
    .bind(hh03_id)
    .bind(fix.community_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for (rid, name) in [
        (res_rt03, "Warga RT03 Match"),
        (res_rt03_extra, "Warga Tambahan Amend"),
    ] {
        sqlx::query(
            "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)",
        )
        .bind(rid)
        .bind(fix.community_id)
        .bind(hh03_id)
        .bind(name)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let site_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko RT03 Match', 'open', 20, FALSE, 'test')",
    )
    .bind(site_rt03)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let op_rt03_id = Uuid::new_v4();
    let volcano_id = fix.volcano_id;
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, version, created_by) VALUES ($1, $2, 'operational', $3, 'SK-M-RT03', 'BPBD', NOW(), 'OPEN', 1, $4)",
    )
    .bind(op_rt03_id)
    .bind(fix.community_id)
    .bind(volcano_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_sites (community_id, operation_id, site_id) VALUES ($1, $2, $3)",
    )
    .bind(fix.community_id)
    .bind(op_rt03_id)
    .bind(site_rt03)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5)",
    )
    .bind(fix.community_id)
    .bind(op_rt03_id)
    .bind(res_rt03)
    .bind(hh03_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'UNKNOWN')",
    )
    .bind(fix.community_id)
    .bind(op_rt03_id)
    .bind(res_rt03)
    .execute(&temp.pool)
    .await
    .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut mems = std::collections::HashMap::new();
    for (uname, role, area) in [
        ("vol_op_drill_chk", "volunteer", Some(rt01_id)),
        ("vol_rt01_area_only", "volunteer", Some(rt01_id)),
        ("vol_rev_only_match", "volunteer", None),
        ("vol_mgr_match", "volunteer", None),
    ] {
        let acc = Uuid::new_v4();
        let mem = Uuid::new_v4();
        sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)")
            .bind(acc)
            .bind(uname)
            .bind(&pw_hash)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)")
            .bind(mem)
            .bind(acc)
            .bind(fix.community_id)
            .bind(role)
            .bind(area)
            .execute(&temp.pool)
            .await
            .unwrap();
        mems.insert(uname, mem);
    }

    // Grant operational review_conflict on fix.site_a for vol_op_drill_chk, plus a drill grant on site_a for drill test
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'review_conflict', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(mems["vol_op_drill_chk"])
        .bind(site_a)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let vol_drill_tok_acc = Uuid::new_v4();
    let vol_drill_tok_mem = Uuid::new_v4();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_drill_only', $2, FALSE)")
        .bind(vol_drill_tok_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'volunteer', $4, TRUE)")
        .bind(vol_drill_tok_mem)
        .bind(vol_drill_tok_acc)
        .bind(fix.community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'drill', 'review_conflict', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(vol_drill_tok_mem)
        .bind(site_a)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Area-only RT01 grant for vol_rt01_area_only
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'review_conflict', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(mems["vol_rt01_area_only"])
        .bind(rt01_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // review_conflict-only grant on op_rt03_id + site_rt03
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, operation_id, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'review_conflict', $4, $5, $6)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(mems["vol_rev_only_match"])
        .bind(op_rt03_id)
        .bind(site_rt03)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // manage_operation grant on op_rt03_id + site_rt03
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, operation_id, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_operation', $4, $5, $6)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(mems["vol_mgr_match"])
        .bind(op_rt03_id)
        .bind(site_rt03)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let mut toks = std::collections::HashMap::new();
    for (idx, uname) in [
        "vol_op_drill_chk",
        "vol_drill_only",
        "vol_rt01_area_only",
        "vol_rev_only_match",
        "vol_mgr_match",
    ]
    .iter()
    .enumerate()
    {
        let dev = login_and_provision(&app, uname, pw, 220 + idx as u8).await;
        toks.insert(*uname, dev.access_token);
    }

    // Test 1: Drill contingency journal visitor with operation_id = NULL
    let drill_journal_id = Uuid::new_v4();
    sqlx::query("INSERT INTO contingency_journals (id, community_id, mode, authority_ref, authority_source, authority_observed_at, actor_id, status) VALUES ($1, $2, 'drill', 'SK-DRILL-MATCH', 'BPBD', NOW(), $3, 'PROVISIONAL')")
        .bind(drill_journal_id)
        .bind(fix.community_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let vis_drill_null_op = Uuid::new_v4();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, journal_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, NULL, $3, $4, 'Tamu Drill Journal', 'vis-drl-m1', $5, NOW(), 'UNMATCHED')")
        .bind(vis_drill_null_op)
        .bind(fix.community_id)
        .bind(drill_journal_id)
        .bind(site_a)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (st, op_on_drill) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_drill_null_op}/match"),
        Some(&toks["vol_op_drill_chk"]),
        Some(json!({ "decision": "NO_MATCH", "reason": "Coba token operational" })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "operational grant must not mutate drill journal visitor: {op_on_drill}"
    );
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_drill_null_op}/match"),
        Some(&toks["vol_drill_only"]),
        Some(json!({"decision": "MATCH", "resident_id": fix.res_rt01, "reason": "Periksa penugasan posko"})),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);
    let (st, drill_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_drill_null_op}/match"),
        Some(&toks["vol_drill_only"]),
        Some(json!({ "decision": "NO_MATCH", "reason": "Token drill sah" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "drill grant must succeed: {drill_ok}");

    // Test 2 & 3 & 4: RT03 visitor on op_rt03_id + site_rt03
    let vis_rt03_a = Uuid::new_v4();
    let vis_rt03_b = Uuid::new_v4();
    for (vid, code) in [(vis_rt03_a, "vis-rt03-a"), (vis_rt03_b, "vis-rt03-b")] {
        sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu RT03', $5, $6, NOW(), 'UNMATCHED')")
            .bind(vid)
            .bind(fix.community_id)
            .bind(op_rt03_id)
            .bind(site_rt03)
            .bind(code)
            .bind(fix.coord.account_id)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    // Test 2: RT01 area-only grant rejected for RT03 visitor
    let (st, rt01_on_rt03) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_rt03_a}/match"),
        Some(&toks["vol_rt01_area_only"]),
        Some(json!({ "decision": "NO_MATCH", "reason": "Area RT01 lintas ke RT03" })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT01 area-only grant must not match RT03 visitor: {rt01_on_rt03}"
    );

    // Test 3: `review_conflict` without `manage_operation` cannot `amend_into_operation = true`
    let match_path = format!("/api/v1/visitors/{vis_rt03_a}/match");
    let (st, _) = send_req(
        &app,
        Method::POST,
        &match_path,
        Some(&toks["vol_rev_only_match"]),
        Some(json!({"decision": "MATCH", "resident_id": fix.res_rt01, "reason": "Cek cakupan warga"})),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    for fields in [
        json!({"resident_id": res_rt03}),
        json!({"amend_into_operation": true}),
    ] {
        let mut request = json!({"decision": "NO_MATCH", "reason": "Identitas belum cocok"});
        request
            .as_object_mut()
            .unwrap()
            .extend(fields.as_object().unwrap().clone());
        let (st, _) = send_req(
            &app,
            Method::POST,
            &match_path,
            Some(&toks["vol_rev_only_match"]),
            Some(request),
        )
        .await;
        assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);
    }

    let (st, rev_amend_forb) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_rt03_a}/match"),
        Some(&toks["vol_rev_only_match"]),
        Some(json!({
            "decision": "MATCH",
            "resident_id": res_rt03_extra,
            "reason": "Coba amend hanya dengan review_conflict",
            "amend_into_operation": true,
            "expected_operation_version": 1
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "review_conflict must not amend operation_targets: {rev_amend_forb}"
    );
    let (st, _) = send_req(
        &app, Method::POST, &match_path, Some(&toks["vol_rev_only_match"]),
        Some(json!({"decision": "MATCH", "resident_id": res_rt03, "reason": "Target belum terkait posko"})),
    ).await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let arrival = Uuid::new_v4();
    sqlx::query("INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, kind, site_id, method, observer_id, observed_at) VALUES ($1, $2, $3, $4, 'VERIFIED_SHELTER', $5, 'officer_physical', $6, NOW())")
        .bind(arrival).bind(fix.community_id).bind(op_rt03_id).bind(res_rt03).bind(site_rt03)
        .bind(fix.coord.account_id).execute(&temp.pool).await.unwrap();
    sqlx::query("INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW())")
        .bind(Uuid::new_v4()).bind(fix.community_id).bind(op_rt03_id).bind(res_rt03).bind(site_rt03)
        .bind(arrival).execute(&temp.pool).await.unwrap();

    // Matching in scope does not require an operation version.
    let (st, rev_match_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_rt03_a}/match"),
        Some(&toks["vol_rev_only_match"]),
        Some(json!({
            "decision": "MATCH",
            "resident_id": res_rt03,
            "reason": "Match tanpa amend target",
            "amend_into_operation": false
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "review_conflict MATCH without amend: {rev_match_ok}"
    );

    // Test 4a: Valid amend via `manage_operation` increments `operations.version` and emits `operation` + `person_operation_state` changes
    for (version, expected_status) in [
        (None, StatusCode::UNPROCESSABLE_ENTITY),
        (Some(2), StatusCode::CONFLICT),
    ] {
        let mut request = json!({
            "decision": "MATCH",
            "resident_id": res_rt03_extra,
            "reason": "Tambah target operasi",
            "amend_into_operation": true
        });
        if let Some(version) = version {
            request["expected_operation_version"] = json!(version);
        }
        let (st, body) = send_req(
            &app,
            Method::POST,
            &format!("/api/v1/visitors/{vis_rt03_b}/match"),
            Some(&toks["vol_mgr_match"]),
            Some(request),
        )
        .await;
        assert_eq!(st, expected_status, "{body}");
        if st == StatusCode::CONFLICT {
            assert_eq!(body["error"]["code"], "VERSION_CONFLICT");
        }
        let untouched: bool = sqlx::query_scalar(
            "SELECT v.status = 'UNMATCHED' AND o.version = 1
               AND NOT EXISTS (SELECT 1 FROM visitor_matches WHERE visitor_id = v.id)
               AND NOT EXISTS (SELECT 1 FROM operation_targets WHERE operation_id = o.id AND resident_id = $2)
               AND NOT EXISTS (SELECT 1 FROM target_amendments WHERE operation_id = o.id AND resident_id = $2)
               AND NOT EXISTS (SELECT 1 FROM person_operation_state WHERE operation_id = o.id AND resident_id = $2)
               AND NOT EXISTS (SELECT 1 FROM audit_records WHERE entity_id = v.id)
               AND NOT EXISTS (SELECT 1 FROM changes WHERE entity_id IN (o.id, v.id, $2))
             FROM visitors v JOIN operations o ON o.id = v.operation_id WHERE v.id = $1",
        )
        .bind(vis_rt03_b)
        .bind(res_rt03_extra)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
        assert!(untouched);
    }
    let (st, mgr_amend_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_rt03_b}/match"),
        Some(&toks["vol_mgr_match"]),
        Some(json!({
            "decision": "MATCH",
            "resident_id": res_rt03_extra,
            "reason": "Amend sah lewat manage_operation",
            "amend_into_operation": true,
            "expected_operation_version": 1
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "manage_operation MATCH + amend: {mgr_amend_ok}"
    );
    assert!(!mgr_amend_ok["data"]["target_amendment_id"].is_null());

    let new_op_ver: i64 = sqlx::query_scalar("SELECT version FROM operations WHERE id = $1")
        .bind(op_rt03_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(
        new_op_ver, 2,
        "operation version must increment on visitor amend"
    );

    let op_change_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM changes WHERE community_id = $1 AND entity_kind = 'operation' AND entity_id = $2",
    )
    .bind(fix.community_id)
    .bind(op_rt03_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(op_change_count, 1, "operation change event must be emitted");

    let pos_change_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM changes WHERE community_id = $1 AND entity_kind = 'person_operation_state' AND entity_id = $2 AND scope_operation_id = $3",
    )
    .bind(fix.community_id)
    .bind(res_rt03_extra)
    .bind(op_rt03_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(
        pos_change_count, 1,
        "person_operation_state change event must be emitted"
    );

    // Test 4b: Amending visitor into a CLOSED operation must return 409 OPERATION_CLOSED
    let vis_closed = Uuid::new_v4();
    let res_closed_extra = Uuid::new_v4();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga Closed Op', 'ADULT', TRUE)")
        .bind(res_closed_extra)
        .bind(fix.community_id)
        .bind(hh03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("UPDATE operations SET status = 'CLOSED', closed_at = NOW() WHERE id = $1")
        .bind(op_rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu Op Tutup', 'vis-closed', $5, NOW(), 'UNMATCHED')")
        .bind(vis_closed)
        .bind(fix.community_id)
        .bind(op_rt03_id)
        .bind(site_rt03)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let (st, closed_amend_err) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/visitors/{vis_closed}/match"),
        Some(&fix.coord.access_token),
        Some(json!({
            "decision": "MATCH",
            "resident_id": res_closed_extra,
            "reason": "Coba amend ke operasi tertutup",
            "amend_into_operation": true,
            "expected_operation_version": 2
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CONFLICT,
        "amend on CLOSED op must fail 409: {closed_amend_err}"
    );
    assert_eq!(closed_amend_err["error"]["code"], "OPERATION_CLOSED");

    temp.cleanup().await;
}
