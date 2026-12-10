use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header, Request, StatusCode},
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::SigningKey;
use jaga_backend::{
    app_state::AppState, auth::password::hash_password_sync, build_router, config::MagmaMode,
    devices::verify_lease_signature, middleware::auth::ActiveMember,
};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use time::{format_description::well_known::Rfc3339, Duration as TimeDuration, OffsetDateTime};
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
        let slash_idx = base_url
            .rfind('/')
            .expect("valid DATABASE_URL with db name");
        let admin_url = format!("{}/postgres", &base_url[..slash_idx]);
        let db_name = format!("jaga_test_201_{}", Uuid::new_v4().simple());
        let target_url = format!("{}/{}", &base_url[..slash_idx], db_name);

        let admin_pool = PgPoolOptions::new()
            .max_connections(1)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&admin_url)
            .await
            .expect("connect maintenance postgres");

        sqlx::query(&format!("CREATE DATABASE \"{db_name}\""))
            .execute(&admin_pool)
            .await
            .expect("create temp test db");

        let pool = PgPoolOptions::new()
            .max_connections(5)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&target_url)
            .await
            .expect("connect temp test db");

        sqlx::migrate!("./migrations")
            .run(&pool)
            .await
            .expect("run migrations on temp test db");

        Self {
            admin_url,
            db_name,
            pool,
        }
    }

    async fn cleanup(self) {
        self.pool.close().await;
        if let Ok(admin_pool) = PgPoolOptions::new()
            .max_connections(1)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&self.admin_url)
            .await
        {
            let _ = sqlx::query(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()",
            )
            .bind(&self.db_name)
            .execute(&admin_pool)
            .await;
            let _ = sqlx::query(&format!("DROP DATABASE IF EXISTS \"{}\"", self.db_name))
                .execute(&admin_pool)
                .await;
        }
    }
}

async fn send_json(
    app: &axum::Router,
    method: &str,
    uri: &str,
    bearer: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = bearer {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {tok}"));
    }
    let req = match body {
        Some(val) => builder
            .header(header::CONTENT_TYPE, "application/json")
            .body(Body::from(val.to_string()))
            .expect("build request"),
        None => builder.body(Body::empty()).expect("build request"),
    };
    let resp = app.clone().oneshot(req).await.expect("oneshot");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .expect("collect body");
    let parsed: Value = serde_json::from_slice(&bytes).unwrap_or_else(|_| json!({}));
    (status, parsed)
}

#[tokio::test]
async fn t01_t02_t03_auth_grants_refresh_and_device_lease_lifecycle() {
    let temp_db = TempDb::create().await;
    let pool = temp_db.pool.clone();

    let state = AppState::new(pool.clone(), MagmaMode::Fixture);
    state
        .ensure_server_trust_key()
        .await
        .expect("seed trust key");
    let app = build_router(state.clone());

    // Seed two isolated communities (C1 & C2)
    let c1_id = Uuid::new_v4();
    let c2_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let desa_acc = Uuid::new_v4();
    let desa_mem = Uuid::new_v4();
    let rt01_coord_acc = Uuid::new_v4();
    let rt01_coord_mem = Uuid::new_v4();
    let c2_dev_id = Uuid::new_v4();
    let c2_acc = Uuid::new_v4();
    let c2_mem = Uuid::new_v4();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).expect("argon2 hash");

    sqlx::query("INSERT INTO communities (id, label) VALUES ($1, 'Desa C1'), ($2, 'Desa C2')")
        .bind(c1_id)
        .bind(c2_id)
        .execute(&pool)
        .await
        .unwrap();

    sqlx::query("INSERT INTO areas (id, community_id, kind, label) VALUES ($1, $3, 'RT', 'RT 01'), ($2, $3, 'RT', 'RT 03')")
        .bind(rt01_id)
        .bind(rt03_id)
        .bind(c1_id)
        .execute(&pool)
        .await
        .unwrap();

    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code) VALUES ($1, $3, $4, 'RT01-001'), ($2, $3, $5, 'RT03-001')")
        .bind(hh01_id)
        .bind(hh03_id)
        .bind(c1_id)
        .bind(rt01_id)
        .bind(rt03_id)
        .execute(&pool)
        .await
        .unwrap();

    // Desa coordinator (must_change_password = false), RT01 coordinator (must_change_password = true), and C2 account
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'desa_c1', $4, FALSE), ($2, 'rt01_first', $4, TRUE), ($3, 'desa_c2', $4, FALSE)",
    )
    .bind(desa_acc)
    .bind(rt01_coord_acc)
    .bind(c2_acc)
    .bind(&pw_hash)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id) VALUES ($1, $4, $7, 'coordinator', NULL), ($2, $5, $7, 'coordinator', $8), ($3, $6, $9, 'coordinator', NULL)",
    )
    .bind(desa_mem)
    .bind(rt01_coord_mem)
    .bind(c2_mem)
    .bind(desa_acc)
    .bind(rt01_coord_acc)
    .bind(c2_acc)
    .bind(c1_id)
    .bind(rt01_id)
    .bind(c2_id)
    .execute(&pool)
    .await
    .unwrap();

    let c2_pub = SigningKey::from_bytes(&[0x44; 32])
        .verifying_key()
        .to_bytes();
    sqlx::query(
        "INSERT INTO devices (id, community_id, membership_id, account_id, key_id, public_key, status) VALUES ($1, $2, $3, $4, $5, $6, 'active')",
    )
    .bind(c2_dev_id)
    .bind(c2_id)
    .bind(c2_mem)
    .bind(c2_acc)
    .bind(Uuid::new_v4())
    .bind(c2_pub.as_slice())
    .execute(&pool)
    .await
    .unwrap();

    // --- T01: Wrong password -> 401 generic; first-login forced change gate ---
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "desa_c1", "password": "wrong-password-123"})),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    let (st, login_rt) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "rt01_first", "password": pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(login_rt["data"]["must_change_password"], true);
    let rt_access = login_rt["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // Private API blocked before password change
    let (st, blocked) =
        send_json(&app, "GET", "/api/v1/devices/trust", Some(&rt_access), None).await;
    assert_eq!(st, StatusCode::FORBIDDEN);
    assert_eq!(blocked["error"]["code"], "PASSWORD_CHANGE_REQUIRED");

    // Change password succeeds and unlocks private API
    let rt_new_pw = "Rt01NewPass!2026";
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/change-password",
        Some(&rt_access),
        Some(json!({"current_password": pw, "new_password": rt_new_pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, _) = send_json(&app, "GET", "/api/v1/devices/trust", Some(&rt_access), None).await;
    assert_eq!(st, StatusCode::OK);

    // --- T02: Scope & role isolation ---
    // RT01 coordinator cannot create account in RT03 or create a coordinator
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/accounts",
        Some(&rt_access),
        Some(json!({
            "username": "warga_rt03_bad",
            "initial_password": "TempPass123456!",
            "role": "resident",
            "area_id": rt03_id,
            "household_id": hh03_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/accounts",
        Some(&rt_access),
        Some(json!({
            "username": "coord_bad",
            "initial_password": "TempPass123456!",
            "role": "coordinator",
            "area_id": rt01_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // RT01 coordinator creates resident in RT01
    let (st, created_res) = send_json(
        &app,
        "POST",
        "/api/v1/accounts",
        Some(&rt_access),
        Some(json!({
            "username": "warga_rt01_a",
            "initial_password": "TempPass123456!",
            "role": "resident",
            "household_id": hh01_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let res_acc_id = created_res["data"]["account_id"]
        .as_str()
        .unwrap()
        .to_string();

    // Login resident & verify password change, then confirm resident cannot create accounts (403)
    let (st, res_login) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "warga_rt01_a", "password": "TempPass123456!"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let res_access = res_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();
    let res_refresh_1 = res_login["data"]["refresh_token"]
        .as_str()
        .unwrap()
        .to_string();

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/change-password",
        Some(&res_access),
        Some(json!({"current_password": "TempPass123456!", "new_password": "WargaNewPass!2026"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/accounts",
        Some(&res_access),
        Some(json!({
            "username": "should_fail",
            "initial_password": "TempPass123456!",
            "role": "resident",
            "household_id": hh01_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Desa coordinator cannot revoke cross-community C2 device -> 404
    let (st, desa_login) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "desa_c1", "password": pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let desa_access = desa_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/devices/{c2_dev_id}/revoke"),
        Some(&desa_access),
        Some(json!({"reason": "cross community test"})),
    )
    .await;
    assert_eq!(st, StatusCode::NOT_FOUND);

    // --- T03: Refresh rotation, reuse detection revokes family, device provision & lease verification ---
    let (st, rot1) = send_json(
        &app,
        "POST",
        "/api/v1/auth/refresh",
        None,
        Some(json!({"refresh_token": res_refresh_1})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let res_refresh_2 = rot1["data"]["refresh_token"].as_str().unwrap().to_string();
    let res_access_2 = rot1["data"]["access_token"].as_str().unwrap().to_string();

    // Replay old res_refresh_1 -> 401 AND revokes entire family (so res_refresh_2 & res_access_2 fail!)
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/refresh",
        None,
        Some(json!({"refresh_token": res_refresh_1})),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/refresh",
        None,
        Some(json!({"refresh_token": res_refresh_2})),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    let (st, _) = send_json(
        &app,
        "GET",
        "/api/v1/devices/trust",
        Some(&res_access_2),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    // Provision device & verify server-signed lease (JAGA-LEASE-V2\0)
    let dev_key_id = Uuid::new_v4();
    let dev_pub = SigningKey::from_bytes(&[0x33; 32])
        .verifying_key()
        .to_bytes();
    let (st, prov) = send_json(
        &app,
        "POST",
        "/api/v1/devices/provision",
        Some(&desa_access),
        Some(json!({
            "key_id": dev_key_id,
            "public_key_b64": URL_SAFE_NO_PAD.encode(dev_pub),
            "label": "HP Koordinator Desa"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let claims_b64 = prov["data"]["lease"]["claims_b64"].as_str().unwrap();
    let sig_b64 = prov["data"]["lease"]["signature_b64"].as_str().unwrap();
    let server_pub = state.lease_signing_key.verifying_key().to_bytes();
    let claims_bytes = verify_lease_signature(&server_pub, claims_b64, sig_b64)
        .expect("server lease signature must verify");
    let claims_json: Value = serde_json::from_slice(&claims_bytes).unwrap();
    assert_eq!(claims_json["v"], 2);
    let rv1 = prov["data"]["lease"]["roster_version"].as_i64().unwrap();
    let prov_lease_id = prov["data"]["lease"]["lease_id"].as_str().unwrap();
    assert!(rv1 >= 2);

    // GET /api/v1/devices/trust must return roster_version + active lease_id & lease_expires_at
    let (st, trust_1) = send_json(
        &app,
        "GET",
        "/api/v1/devices/trust",
        Some(&desa_access),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(trust_1["data"]["roster_version"], rv1);
    let trust_devs = trust_1["data"]["devices"].as_array().unwrap();
    assert_eq!(trust_devs.len(), 1);
    assert_eq!(trust_devs[0]["lease_id"], prov_lease_id);
    assert!(trust_devs[0]["lease_expires_at"].is_string());

    // Provision a second device (RT01 coordinator) then revoke it -> roster_version must advance!
    let rt_key_id = Uuid::new_v4();
    let rt_pub = SigningKey::from_bytes(&[0x55; 32])
        .verifying_key()
        .to_bytes();
    let (st, prov_rt) = send_json(
        &app,
        "POST",
        "/api/v1/devices/provision",
        Some(&rt_access),
        Some(json!({
            "key_id": rt_key_id,
            "public_key_b64": URL_SAFE_NO_PAD.encode(rt_pub),
            "label": "HP Koordinator RT01"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let rt_dev_id = prov_rt["data"]["device_id"].as_str().unwrap();
    let rv2 = prov_rt["data"]["lease"]["roster_version"].as_i64().unwrap();
    assert!(rv2 > rv1);

    let (st, rev_rt) = send_json(
        &app,
        "POST",
        &format!("/api/v1/devices/{rt_dev_id}/revoke"),
        Some(&desa_access),
        Some(json!({"reason": "perangkat hilang"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rv3 = rev_rt["data"]["new_roster_version"].as_i64().unwrap();
    assert!(rv3 > rv2);

    let (st, trust_2) = send_json(
        &app,
        "GET",
        "/api/v1/devices/trust",
        Some(&desa_access),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(trust_2["data"]["roster_version"], rv3);
    assert_eq!(trust_2["data"]["devices"].as_array().unwrap().len(), 1);

    // Refresh RT01 access token after device revoke (since scope_epoch incremented)
    let (st, rt_relogin) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "rt01_first", "password": rt_new_pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let rt_access_fresh = rt_relogin["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // Grant scope & delegation guards:
    // 1. Self-grant rejected (403)
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_access),
        Some(json!({
            "membership_id": desa_mem,
            "capability": "verify_whereabouts"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Drill issue_grants holder cannot issue operational grant (403)
    let (st, drill_grant_resp) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_access),
        Some(json!({
            "membership_id": rt01_coord_mem,
            "capability": "issue_grants",
            "area_id": rt01_id,
            "mode": "drill"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let drill_grant_id = drill_grant_resp["data"]["grant_id"].as_str().unwrap();

    // Create a volunteer in RT01 to test scoped delegation
    let (st, vol_resp) = send_json(
        &app,
        "POST",
        "/api/v1/accounts",
        Some(&desa_access),
        Some(json!({
            "username": "relawan_rt01",
            "initial_password": "TempPass123456!",
            "role": "volunteer",
            "area_id": rt01_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let vol_mem_id = vol_resp["data"]["membership_id"].as_str().unwrap();

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&rt_access_fresh),
        Some(json!({
            "membership_id": vol_mem_id,
            "capability": "verify_whereabouts",
            "area_id": rt01_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Revoke drill grant, then give operational issue_grants in RT01 to rt01_coord
    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{drill_grant_id}/revoke"),
        Some(&desa_access),
        Some(json!({"reason": "test"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, op_ig_resp) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_access),
        Some(json!({
            "membership_id": rt01_coord_mem,
            "capability": "issue_grants",
            "area_id": rt01_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let op_ig_id = op_ig_resp["data"]["grant_id"].as_str().unwrap();

    // Scoped RT01 issue_grants holder cannot escalate to issue_grants or issue cross-RT (rt03_id)
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&rt_access_fresh),
        Some(json!({
            "membership_id": vol_mem_id,
            "capability": "issue_grants",
            "area_id": rt01_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&rt_access_fresh),
        Some(json!({
            "membership_id": vol_mem_id,
            "capability": "verify_whereabouts",
            "area_id": rt03_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Scoped RT01 issue_grants holder CAN issue verify_whereabouts in RT01 & revoke it
    let (st, scoped_grant) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&rt_access_fresh),
        Some(json!({
            "membership_id": vol_mem_id,
            "capability": "verify_whereabouts",
            "area_id": rt01_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let scoped_grant_id = scoped_grant["data"]["grant_id"].as_str().unwrap();

    // RT01 cannot revoke desa-issued grant targeting itself (403), but CAN revoke its RT01 volunteer grant (200)
    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{op_ig_id}/revoke"),
        Some(&rt_access_fresh),
        Some(json!({"reason": "self revoke blocked"})),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{scoped_grant_id}/revoke"),
        Some(&rt_access_fresh),
        Some(json!({"reason": "end shift"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // Issue grant & disable resident account
    let (st, grant_resp) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_access),
        Some(json!({
            "membership_id": rt01_coord_mem,
            "capability": "verify_whereabouts",
            "area_id": rt01_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let grant_id = grant_resp["data"]["grant_id"].as_str().unwrap();

    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{grant_id}/revoke"),
        Some(&desa_access),
        Some(json!({"reason": "end shift"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let (st, dis) = send_json(
        &app,
        "POST",
        &format!("/api/v1/accounts/{res_acc_id}/disable"),
        Some(&desa_access),
        Some(json!({"reason": "test disable"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(dis["data"]["disabled"], true);

    // Disabled user cannot login anymore
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "warga_rt01_a", "password": "WargaNewPass!2026"})),
    )
    .await;
    assert_eq!(st, StatusCode::UNAUTHORIZED);

    temp_db.cleanup().await;
}

#[tokio::test]
async fn t02_scoped_grant_containment_and_delegation_expiry() {
    let temp_db = TempDb::create().await;
    let pool = temp_db.pool.clone();
    let state = AppState::new(pool.clone(), MagmaMode::Fixture);
    state
        .ensure_server_trust_key()
        .await
        .expect("seed trust key");
    let app = build_router(state);

    let c1_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let site_a = Uuid::new_v4();
    let site_b = Uuid::new_v4();
    let op_1 = Uuid::new_v4();
    let op_2 = Uuid::new_v4();
    let desa_acc = Uuid::new_v4();
    let desa_mem = Uuid::new_v4();
    let lead_vol_acc = Uuid::new_v4();
    let lead_vol_mem = Uuid::new_v4();
    let field_vol_acc = Uuid::new_v4();
    let field_vol_mem = Uuid::new_v4();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).expect("argon2 hash");

    sqlx::query("INSERT INTO communities (id, label) VALUES ($1, 'Desa Scoped')")
        .bind(c1_id)
        .execute(&pool)
        .await
        .unwrap();

    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-scope', 'fixture', 'Gunung Simulasi')",
    )
    .bind(volcano_id)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, source) VALUES ($1, $3, 'SHELTER', 'Posko Simulasi A', 'SIMULASI'), ($2, $3, 'SHELTER', 'Posko Simulasi B', 'SIMULASI')",
    )
    .bind(site_a)
    .bind(site_b)
    .bind(c1_id)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'desa_s', $4, FALSE), ($2, 'lead_vol', $4, FALSE), ($3, 'field_vol', $4, FALSE)",
    )
    .bind(desa_acc)
    .bind(lead_vol_acc)
    .bind(field_vol_acc)
    .bind(&pw_hash)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id) VALUES ($1, $4, $7, 'coordinator', NULL), ($2, $5, $7, 'volunteer', NULL), ($3, $6, $7, 'volunteer', NULL)",
    )
    .bind(desa_mem)
    .bind(lead_vol_mem)
    .bind(field_vol_mem)
    .bind(desa_acc)
    .bind(lead_vol_acc)
    .bind(field_vol_acc)
    .bind(c1_id)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $3, 'operational', $4, 'SIM-OP-1', 'SIMULASI', NOW(), 'DRAFT', $5), ($2, $3, 'operational', $4, 'SIM-OP-2', 'SIMULASI', NOW(), 'DRAFT', $5)",
    )
    .bind(op_1)
    .bind(op_2)
    .bind(c1_id)
    .bind(volcano_id)
    .bind(desa_acc)
    .execute(&pool)
    .await
    .unwrap();

    let (st, desa_login) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "desa_s", "password": pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let desa_token = desa_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // Give lead_vol a narrow issue_grants grant tied strictly to site_a + op_1 with a +2h expiry.
    let now = OffsetDateTime::now_utc();
    let actor_exp = (now + TimeDuration::hours(2)).format(&Rfc3339).unwrap();
    let valid_child_exp = (now + TimeDuration::hours(1)).format(&Rfc3339).unwrap();
    let excess_child_exp = (now + TimeDuration::hours(5)).format(&Rfc3339).unwrap();

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_token),
        Some(json!({
            "membership_id": lead_vol_mem,
            "capability": "issue_grants",
            "site_id": site_a,
            "operation_id": op_1,
            "mode": "operational",
            "expires_at": actor_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);

    // Direct ActiveMember check: narrow grant MUST fail closed for unscoped (None) or mismatched site/op!
    let lead_member = ActiveMember {
        session_id: Uuid::new_v4(),
        family_id: Uuid::new_v4(),
        account_id: lead_vol_acc,
        device_id: None,
        refresh_expires_at: now + TimeDuration::days(1),
        membership_id: lead_vol_mem,
        community_id: c1_id,
        role: "volunteer".to_string(),
        area_id: None,
        household_id: None,
        scope_epoch: 1,
    };
    assert!(
        !lead_member
            .has_capability(&pool, "issue_grants")
            .await
            .unwrap(),
        "narrow site/op grant must NOT pass unscoped has_capability"
    );
    assert!(
        !lead_member
            .has_scoped_capability(
                &pool,
                "issue_grants",
                Some("operational"),
                None,
                Some(site_a),
                None
            )
            .await
            .unwrap(),
        "grant tied to op_1 must NOT pass when operation_id is None"
    );
    assert!(
        !lead_member
            .has_scoped_capability(
                &pool,
                "issue_grants",
                Some("operational"),
                None,
                Some(site_b),
                Some(op_1)
            )
            .await
            .unwrap(),
        "grant tied to site_a must NOT pass for site_b"
    );
    assert!(
        lead_member
            .has_scoped_capability(
                &pool,
                "issue_grants",
                Some("operational"),
                None,
                Some(site_a),
                Some(op_1)
            )
            .await
            .unwrap(),
        "exact site_a + op_1 scope must pass"
    );

    let (st, lead_login) = send_json(
        &app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({"username": "lead_vol", "password": pw})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let lead_token = lead_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // 1. Narrow actor cannot issue unscoped grant (missing site_id or operation_id) -> 403
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "mode": "operational",
            "expires_at": valid_child_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_a,
            "mode": "operational",
            "expires_at": valid_child_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Narrow actor cannot issue for site_b or op_2 -> 403
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_b,
            "operation_id": op_1,
            "mode": "operational",
            "expires_at": valid_child_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 3. Timed actor cannot issue child grant without expires_at or with expires_at > actor_exp -> 403
    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_a,
            "operation_id": op_1,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_a,
            "operation_id": op_1,
            "mode": "operational",
            "expires_at": excess_child_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 4. Valid child grant within exact site_a + op_1 + bounded expiry -> 201, and revocable by same actor -> 200
    let (st, child_grant_ok) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&lead_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_a,
            "operation_id": op_1,
            "mode": "operational",
            "expires_at": valid_child_exp
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let child_grant_id = child_grant_ok["data"]["grant_id"].as_str().unwrap();

    // Actor cannot revoke an unscoped or site_b grant created by desa -> 403
    let (st, wider_grant) = send_json(
        &app,
        "POST",
        "/api/v1/grants",
        Some(&desa_token),
        Some(json!({
            "membership_id": field_vol_mem,
            "capability": "verify_whereabouts",
            "site_id": site_b,
            "operation_id": op_1,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let wider_grant_id = wider_grant["data"]["grant_id"].as_str().unwrap();

    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{wider_grant_id}/revoke"),
        Some(&lead_token),
        Some(json!({"reason": "out of scope"})),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, _) = send_json(
        &app,
        "POST",
        &format!("/api/v1/grants/{child_grant_id}/revoke"),
        Some(&lead_token),
        Some(json!({"reason": "valid scoped revoke"})),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    temp_db.cleanup().await;
}
