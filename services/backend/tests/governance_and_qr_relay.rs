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
            .expect("build json req"),
        None => builder.body(Body::empty()).expect("build empty req"),
    };

    let resp = app.clone().oneshot(req).await.expect("oneshot resp");
    let status = resp.status();
    let bytes = to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .expect("read body");
    let parsed = serde_json::from_slice(&bytes).unwrap_or_else(|_| json!({}));
    (status, parsed)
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

struct M3Fixture {
    community_id: Uuid,
    res_rt01: Uuid,
    site_a: Uuid,
    site_b: Uuid,
    coord: DeviceCreds,
    volunteer: DeviceCreds,
    resident: DeviceCreds,
    resident2: DeviceCreds,
    op_id: Uuid,
    drill_op_id: Uuid,
}

async fn seed_m3_fixture(pool: &PgPool, app: &Router) -> M3Fixture {
    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let rep_ver_id = Uuid::new_v4();
    let cycle_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh02_id = Uuid::new_v4();
    let res_rt01 = Uuid::new_v4();
    let res_rt02 = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Uji M3', TRUE)",
    )
    .bind(community_id)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 01', TRUE)",
    )
    .bind(rt01_id)
    .bind(community_id)
    .execute(pool)
    .await
    .unwrap();
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-m3-01', 'fixture', 'Gunung Simulasi M3')")
        .bind(volcano_id)
        .execute(pool)
        .await
        .unwrap();

    sqlx::query(
        r#"
        INSERT INTO report_versions (id, volcano_id, version_seq, source_report_id, title, content_hash, mode)
        VALUES ($1, $2, 1, 'sim-rep-m3', 'Laporan Simulasi M3', $3, 'fixture')
        "#,
    )
    .bind(rep_ver_id)
    .bind(volcano_id)
    .bind(vec![7_u8; 32].as_slice())
    .execute(pool)
    .await
    .unwrap();

    for (hid, code) in [(hh01_id, "RT01-001"), (hh02_id, "RT01-002")] {
        sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)")
            .bind(hid)
            .bind(community_id)
            .bind(rt01_id)
            .bind(code)
            .execute(pool)
            .await
            .unwrap();
    }
    for (rid, hid, name) in [
        (res_rt01, hh01_id, "Warga M3 Satu"),
        (res_rt02, hh02_id, "Warga M3 Dua"),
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

    for (uname, role, area, hh) in [
        ("desa_m3", "coordinator", None, None),
        ("vol_m3", "volunteer", Some(rt01_id), None),
        ("warga1_m3", "resident", Some(rt01_id), Some(hh01_id)),
        ("warga2_m3", "resident", Some(rt01_id), Some(hh02_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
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

    let coord = login_and_provision(app, "desa_m3", pw, 41).await;
    let volunteer = login_and_provision(app, "vol_m3", pw, 42).await;
    let resident = login_and_provision(app, "warga1_m3", pw, 43).await;
    let resident2 = login_and_provision(app, "warga2_m3", pw, 44).await;

    sqlx::query(
        r#"
        INSERT INTO info_cycles (id, community_id, mode, report_version_id, opened_by, status)
        VALUES ($1, $2, 'operational', $3, $4, 'OPEN')
        "#,
    )
    .bind(cycle_id)
    .bind(community_id)
    .bind(rep_ver_id)
    .bind(coord.account_id)
    .execute(pool)
    .await
    .unwrap();

    // Create 2 verified sites via API
    let mut site_ids = Vec::new();
    for (idx, label) in ["Posko M3 Alpha", "Posko M3 Beta"].iter().enumerate() {
        let (st, s_body) = send_req(
            app,
            Method::POST,
            "/api/v1/sites",
            Some(&coord.access_token),
            Some(json!({
                "kind": "SHELTER",
                "label": label,
                "latitude": -7.615 + (idx as f64) * 0.01,
                "longitude": 110.420,
                "state": "open",
                "capacity": 100,
                "public_visible": true,
                "source": "SIMULASI",
                "facilities": { "accessible": true, "water": true, "toilet": true, "health_post": false }
            })),
        )
        .await;
        assert_eq!(st, StatusCode::CREATED, "create site: {s_body}");
        site_ids.push(Uuid::parse_str(s_body["data"]["id"].as_str().unwrap()).unwrap());
    }

    // Create and open an operational evacuation
    let (st, op_body) = send_req(
        app,
        Method::POST,
        "/api/v1/operations",
        Some(&coord.access_token),
        Some(json!({
            "mode": "operational",
            "volcano_id": volcano_id,
            "authority_ref": "SK-M3-OP-001",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:00:00Z",
            "target_person_ids": [res_rt01, res_rt02],
            "site_ids": site_ids
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create op: {op_body}");
    let op_id = Uuid::parse_str(op_body["data"]["id"].as_str().unwrap()).unwrap();

    let (st, open_body) = send_req(
        app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/open"),
        Some(&coord.access_token),
        Some(json!({ "expected_version": 1, "reason": "Aktivasi evakuasi M3" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "open op: {open_body}");

    // Create a drill operation for cross-mode mapping validation
    let drill_cycle_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO info_cycles (id, community_id, mode, report_version_id, opened_by, status)
        VALUES ($1, $2, 'drill', $3, $4, 'OPEN')
        "#,
    )
    .bind(drill_cycle_id)
    .bind(community_id)
    .bind(rep_ver_id)
    .bind(coord.account_id)
    .execute(pool)
    .await
    .unwrap();

    let (st, drill_op_body) = send_req(
        app,
        Method::POST,
        "/api/v1/operations",
        Some(&coord.access_token),
        Some(json!({
            "mode": "drill",
            "volcano_id": volcano_id,
            "authority_ref": "SK-M3-DRILL-001",
            "authority_source": "BPBD Simulasi",
            "authority_issued_at": "2026-12-11T08:00:00Z",
            "target_person_ids": [res_rt01],
            "site_ids": [site_ids[0]]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create drill op: {drill_op_body}");
    let drill_op_id = Uuid::parse_str(drill_op_body["data"]["id"].as_str().unwrap()).unwrap();

    M3Fixture {
        community_id,
        res_rt01,
        site_a: site_ids[0],
        site_b: site_ids[1],
        coord,
        volunteer,
        resident,
        resident2,
        op_id,
        drill_op_id,
    }
}

fn utc_now_str() -> String {
    OffsetDateTime::now_utc()
        .replace_nanosecond(0)
        .unwrap()
        .format(&Rfc3339)
        .unwrap()
}

#[tokio::test]
async fn t301_t311_t316_guides_bootstrap_reviews_contingency_and_handovers() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    // 1. Guest public guides: no fabricated phone numbers + simulation label
    let (st, guides_body) = send_req(&app, Method::GET, "/api/v1/public/guides", None, None).await;
    assert_eq!(st, StatusCode::OK, "guides: {guides_body}");
    let guides = guides_body["data"].as_array().unwrap();
    assert!(!guides.is_empty());
    for g in guides {
        assert_eq!(g["data_mode"], "fixture");
        assert!(g["source_label"].as_str().unwrap().contains("SIMULASI"));
        assert!(
            g["public_contact_phone"].is_null(),
            "guides must not fabricate external emergency phone numbers"
        );
    }

    // 2. Bootstrap repeatable-read snapshot
    let (st, boot_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "bootstrap: {boot_body}");
    assert_eq!(boot_body["data"]["mode"], "operational");
    assert_eq!(boot_body["data"]["data_mode"], "fixture");
    assert_eq!(
        boot_body["data"]["session"]["account_id"],
        fix.coord.account_id.to_string()
    );
    assert_eq!(
        boot_body["data"]["active_operation_id"],
        fix.op_id.to_string()
    );
    assert!(boot_body["data"]["cursor"].as_str().is_some());

    // 3. Trigger whereabouts conflict -> list reviews -> resolve clearing conflict cleanly
    let now_s = utc_now_str();
    let verify_a = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": fix.site_a,
            "method": "officer_physical"
        }
    }));
    let verify_b_conflict = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "expected_version": 1,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": fix.site_b,
            "method": "trusted_counterpart"
        }
    }));

    let (st, sync_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [verify_a, verify_b_conflict] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "whereabouts conflict sync: {sync_res}");
    assert_eq!(sync_res["data"]["receipts"][0]["applied"], true);
    assert_eq!(sync_res["data"]["receipts"][1]["result"], "review_required");
    assert_eq!(
        sync_res["data"]["receipts"][1]["code"],
        "WHEREABOUTS_CONFLICT"
    );

    let (st, rev_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/reviews?status=OPEN&kind=whereabouts_conflict",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "list reviews: {rev_list}");
    let rev_items = rev_list["data"].as_array().unwrap();
    assert_eq!(rev_items.len(), 1);
    let rev_id = rev_items[0]["id"].as_str().unwrap();
    let evidence = rev_items[0]["evidence"].as_array().unwrap();
    assert_eq!(evidence.len(), 2);
    let selected_obs_id = evidence[1]["evidence_id"].as_str().unwrap();

    // Non-coordinator cannot resolve review case
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{rev_id}/resolve"),
        Some(&fix.volunteer.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "percobaan non-koordinator",
            "selected_evidence_id": selected_obs_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Coordinator resolves review case selecting one observation
    let (st, resolved) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{rev_id}/resolve"),
        Some(&fix.coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Verifikasi ulang oleh petugas posko",
            "selected_evidence_id": selected_obs_id,
            "operation_id": fix.op_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "resolve review: {resolved}");
    assert_eq!(resolved["data"]["status"], "RESOLVED");

    let conflict_flag: bool = sqlx::query_scalar(
        "SELECT conflict FROM person_operation_state WHERE operation_id = $1 AND resident_id = $2",
    )
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert!(!conflict_flag, "conflict must be cleared after resolution");

    let obs_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)::bigint FROM whereabouts_observations WHERE operation_id = $1 AND resident_id = $2",
    )
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(
        obs_count, 2,
        "immutable observations must never be deleted on conflict resolution"
    );

    // 4. Contingency journal -> cross-mode guard -> map to operational
    let journal_id = Uuid::new_v4();
    let cont_ev = fix.coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "CONTINGENCY_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "subject_kind": "journal",
        "subject_id": journal_id,
        "occurred_at": now_s,
        "payload": {
            "authority_ref": "BPBD-SURAT-01",
            "site_id": fix.site_a,
            "kind": "posko_darurat"
        }
    }));
    let (st, cont_sync) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [cont_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "contingency sync: {cont_sync}");
    assert_eq!(cont_sync["data"]["receipts"][0]["applied"], true);

    let (st, cont_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/contingency?status=PROVISIONAL",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "list contingency: {cont_list}");
    assert_eq!(cont_list["data"].as_array().unwrap().len(), 1);

    // Cross-mode mapping (operational journal -> drill op) rejected
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/contingency/{journal_id}/map"),
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.drill_op_id,
            "reason": "uji beda mode"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    // Valid operational mapping succeeds
    let (st, mapped) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/contingency/{journal_id}/map"),
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "reason": "Dipetakan ke operasi evakuasi aktif"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "map contingency: {mapped}");
    assert_eq!(mapped["data"]["status"], "MAPPED");
    assert_eq!(
        mapped["data"]["mapping"]["operation_id"],
        fix.op_id.to_string()
    );

    // 5. Handover lifecycle: self-handover 422, non-recipient ack 403, incoming ack 200
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    // Incoming officer must already hold authority on the handover target: a volunteer with
    // no grant cannot be the recipient (403).
    let (st, ho_no_scope) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.volunteer.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "unscoped recipient must be rejected: {ho_no_scope}"
    );

    // A recipient with a grant on a DIFFERENT site is still out of scope for this handover.
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let other_acc = Uuid::new_v4();
    let other_mem = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_wrong_scope', $2, FALSE)",
    )
    .bind(other_acc)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, 'volunteer', NULL, NULL, TRUE)",
    )
    .bind(other_mem)
    .bind(other_acc)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_sites', $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(other_mem)
    .bind(fix.site_b)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, ho_wrong_scope) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": other_acc,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "recipient scoped to another site must be rejected: {ho_wrong_scope}"
    );

    // P2: a site that exists in the community but is not part of the chosen operation is 422.
    let (st, ho_site_mismatch) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.drill_op_id,
            "site_id": fix.site_b,
            "incoming_actor_id": fix.volunteer.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "site must belong to the operation: {ho_site_mismatch}"
    );

    // Grant the volunteer the handed-over site+operation, then the handover is legitimate.
    let vol_mem_id: Uuid = sqlx::query_scalar(
        "SELECT m.id FROM memberships m JOIN accounts a ON a.id = m.account_id WHERE a.username_norm = 'vol_m3' AND m.community_id = $1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_sites', $4, $5, $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(vol_mem_id)
    .bind(fix.site_a)
    .bind(fix.op_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, created_ho) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.volunteer.account_id,
            "pending_manifest": [{"kind": "site", "id": fix.site_a, "note": "follow up logistik"}]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create handover: {created_ho}");
    let ho_id = created_ho["data"]["id"].as_str().unwrap();

    // Outgoing coordinator cannot ack handover meant for volunteer
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/handovers/{ho_id}/ack"),
        Some(&fix.coord.access_token),
        Some(json!({ "status": "ACKNOWLEDGED" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    let (st, acked_ho) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/handovers/{ho_id}/ack"),
        Some(&fix.volunteer.access_token),
        Some(json!({ "status": "ACKNOWLEDGED", "reason": "Shift diterima" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "ack handover: {acked_ho}");
    assert_eq!(acked_ho["data"]["status"], "ACKNOWLEDGED");

    temp.cleanup().await;
}

#[tokio::test]
async fn t306_qr_relay_preserves_signer_and_enforces_original_privileges() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let now_s = utc_now_str();
    let need_event_id = Uuid::new_v4();
    let resident_need_ev = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": need_event_id,
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "need_code": "mobility_support",
            "observed_state": "reported",
            "source_method": "self_report"
        }
    }));

    // 1. Another resident cannot relay someone else's signed QR event
    let (st, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.resident2.access_token),
        Some(json!({ "events": [resident_need_ev.clone()] })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Coordinator relays resident's unchanged signed event
    let (st, relayed) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [resident_need_ev.clone()] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "qr relay: {relayed}");
    assert_eq!(relayed["data"]["receipts"][0]["result"], "accepted");
    assert_eq!(relayed["data"]["receipts"][0]["applied"], true);

    // Check DB persisted both actor_id (resident) and relay_actor_id (coordinator)
    let ev_row: (Uuid, Option<Uuid>) =
        sqlx::query_as("SELECT actor_id, relay_actor_id FROM events WHERE event_id = $1")
            .bind(need_event_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert_eq!(ev_row.0, fix.resident.account_id);
    assert_eq!(ev_row.1, Some(fix.coord.account_id));

    // Confirm need stayed 'reported' (never silently auto-verified)
    let need_state: (String, Option<Uuid>) = sqlx::query_as(
        "SELECT state, reviewed_by FROM resident_needs WHERE community_id = $1 AND resident_id = $2 AND need_code = 'mobility_support'",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(need_state.0, "reported");
    assert!(need_state.1.is_none());

    // Replay of relayed event returns duplicate receipt cleanly
    let (st, replay_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [resident_need_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "qr relay replay: {replay_res}");
    assert_eq!(replay_res["data"]["receipts"][0]["duplicate"], true);

    // 3. Relay NEVER escalates privileges: resident signs WHEREABOUTS_VERIFIED -> rejected FORBIDDEN
    let forged_priv_ev = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "WHEREABOUTS_VERIFIED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "verified_kind": "VERIFIED_SHELTER",
            "site_id": fix.site_a,
            "method": "officer_physical"
        }
    }));
    let (st, esc_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [forged_priv_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "privilege relay test: {esc_res}");
    assert_eq!(esc_res["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(esc_res["data"]["receipts"][0]["code"], "FORBIDDEN");

    // 4. Handover acknowledged via HANDOVER_OBSERVED JAGA2 event
    let vol_mem_id: Uuid = sqlx::query_scalar(
        "SELECT m.id FROM memberships m JOIN accounts a ON a.id = m.account_id WHERE a.username_norm = 'vol_m3' AND m.community_id = $1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_sites', $4, $5, $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(vol_mem_id)
    .bind(fix.site_a)
    .bind(fix.op_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, created_ho) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.volunteer.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "handover create: {created_ho}");
    let ho_id = Uuid::parse_str(created_ho["data"]["id"].as_str().unwrap()).unwrap();

    let ho_ev = fix.volunteer.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "HANDOVER_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "handover",
        "subject_id": ho_id,
        "occurred_at": now_s,
        "payload": {
            "handover_id": ho_id,
            "ack_code": "ACKNOWLEDGED"
        }
    }));
    let (st, ho_sync) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [ho_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "handover observed relay: {ho_sync}");
    assert_eq!(ho_sync["data"]["receipts"][0]["result"], "accepted");
    assert_eq!(ho_sync["data"]["receipts"][0]["code"], "HANDOVER_OBSERVED");

    let ho_status: String = sqlx::query_scalar("SELECT status FROM handovers WHERE id = $1")
        .bind(ho_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(ho_status, "ACKNOWLEDGED");

    // 5. Revoking original sender device blocks relaying new events from that device
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/devices/{}/revoke", fix.resident.device_id),
        Some(&fix.coord.access_token),
        Some(json!({ "reason": "perangkat hilang" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    let revoked_ev = fix.resident.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "need_code": "escort",
            "observed_state": "reported",
            "source_method": "self_report"
        }
    }));
    let (st, revoked_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&fix.coord.access_token),
        Some(json!({ "events": [revoked_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN, "revoked relay: {revoked_res}");
    assert_eq!(revoked_res["error"]["code"], "DEVICE_REVOKED_OR_INVALID");

    temp.cleanup().await;
}

#[tokio::test]
async fn list_followups_enforces_role_area_and_volunteer_assignment_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    // Add RT02 area + household + RT02 coordinator to verify cross-area scoping
    let rt02_id = Uuid::new_v4();
    let hh_rt02 = Uuid::new_v4();
    let rt02_coord_acc = Uuid::new_v4();
    let rt02_coord_mem = Uuid::new_v4();
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();

    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 02', TRUE)")
        .bind(rt02_id)
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT02-001', TRUE)")
        .bind(hh_rt02)
        .bind(fix.community_id)
        .bind(rt02_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'rt02_m3', $2, FALSE)")
        .bind(rt02_coord_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'coordinator', $4, TRUE)")
        .bind(rt02_coord_mem)
        .bind(rt02_coord_acc)
        .bind(fix.community_id)
        .bind(rt02_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let rt02_coord = login_and_provision(&app, "rt02_m3", pw, 49).await;

    let vol_mem_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM memberships WHERE community_id = $1 AND account_id = $2",
    )
    .bind(fix.community_id)
    .bind(fix.volunteer.account_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    let fu_rt01 = Uuid::new_v4();
    let fu_rt02 = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO followup_cases (id, community_id, mode, context_id, subject_kind, subject_id, reason_kind, status, pic_membership_id)
        VALUES
            ($1, $3, 'operational', $4, 'resident', $5, 'unmet_need', 'OPEN', $6),
            ($2, $3, 'operational', $4, 'household', $7, 'info_gap', 'OPEN', NULL)
        "#,
    )
    .bind(fu_rt01)
    .bind(fu_rt02)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .bind(vol_mem_id)
    .bind(hh_rt02)
    .execute(&temp.pool)
    .await
    .unwrap();

    // 1. Resident is forbidden (403)
    let (st, _) = send_req(
        &app,
        Method::GET,
        "/api/v1/followups",
        Some(&fix.resident.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Desa coordinator sees both RT01 & RT02 cases
    let (st, desa_fu) = send_req(
        &app,
        Method::GET,
        "/api/v1/followups?mode=operational&status=OPEN",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "desa followups: {desa_fu}");
    assert_eq!(desa_fu["data"].as_array().unwrap().len(), 2);

    // 3. RT02 coordinator sees ONLY RT02 household case
    let (st, rt02_fu) = send_req(
        &app,
        Method::GET,
        "/api/v1/followups",
        Some(&rt02_coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt02 followups: {rt02_fu}");
    let rt02_items = rt02_fu["data"].as_array().unwrap();
    assert_eq!(rt02_items.len(), 1);
    assert_eq!(rt02_items[0]["id"], fu_rt02.to_string());

    // 4. Volunteer sees ONLY assigned case (fu_rt01)
    let (st, vol_fu) = send_req(
        &app,
        Method::GET,
        "/api/v1/followups",
        Some(&fix.volunteer.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol followups: {vol_fu}");
    let vol_items = vol_fu["data"].as_array().unwrap();
    assert_eq!(vol_items.len(), 1);
    assert_eq!(vol_items[0]["id"], fu_rt01.to_string());

    temp.cleanup().await;
}

#[tokio::test]
async fn bootstrap_snapshot_and_sync_pull_cursor_continuity() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    // Seed initial help_request + change at seq = 1 before bootstrap
    let hr_old = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'transport', 'OPEN', $5, $6)",
    )
    .bind(hr_old)
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(fix.op_id)
    .bind(fix.coord.account_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    let seq1: i64 = sqlx::query_scalar(
        "SELECT next_seq FROM community_seq WHERE community_id = $1 AND mode = 'operational'",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "UPDATE community_seq SET next_seq = $2 WHERE community_id = $1 AND mode = 'operational'",
    )
    .bind(fix.community_id)
    .bind(seq1 + 1)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_operation_id) VALUES ($1, 'operational', $2, 'help_request', $3, 'upsert', 1, $4)",
    )
    .bind(fix.community_id)
    .bind(seq1)
    .bind(hr_old)
    .bind(fix.op_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Seed preexisting household acknowledgement, person_operation_state, and recovery_case before bootstrap
    let (cycle_id, rep_ver_id): (Uuid, Uuid) = sqlx::query_as(
        "SELECT id, report_version_id FROM info_cycles WHERE community_id = $1 AND mode = 'operational' ORDER BY opened_at DESC LIMIT 1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    let (hh_rt01_id, area_rt01_id): (Uuid, Uuid) =
        sqlx::query_as("SELECT household_id, h.area_id FROM residents r JOIN households h ON h.id = r.household_id WHERE r.id = $1")
            .bind(fix.res_rt01)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let ack_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO cycle_households (community_id, cycle_id, household_id, area_id_snapshot, area_label_snapshot, household_code_snapshot) VALUES ($1, $2, $3, $4, 'RT 01', 'RT01-001') ON CONFLICT DO NOTHING",
    )
    .bind(fix.community_id)
    .bind(cycle_id)
    .bind(hh_rt01_id)
    .bind(area_rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO acknowledgements (id, community_id, cycle_id, household_id, report_version_id, event_id, channel, confirmation_method, actor_id, client_at) VALUES ($1, $2, $3, $4, $5, $6, 'app', 'self', $7, NOW())",
    )
    .bind(ack_id)
    .bind(fix.community_id)
    .bind(cycle_id)
    .bind(hh_rt01_id)
    .bind(rep_ver_id)
    .bind(Uuid::new_v4())
    .bind(fix.resident.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let rec_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO recovery_cases (id, community_id, mode, source_operation_id, subject_kind, subject_id, subject_ref, category, status, created_by) VALUES ($1, $2, 'operational', $3, 'resident', $4, 'res:rt01', 'mobility', 'OPEN', $5)",
    )
    .bind(rec_id)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let pa_rule_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO priority_rule_sets (id, community_id, rule_version, status, effective_at, rules) VALUES ($1, $2, 'v1-boot', 'approved', NOW(), '{}'::jsonb)",
    )
    .bind(pa_rule_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let pa_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, computed_band, reason_codes, is_override, override_reason, override_expires_at, assessor_id, source) VALUES ($1, $2, $3, $4, 'ASSISTANCE_PRIORITY', 'ROUTINE', ARRAY['elderly'], TRUE, 'Catatan sensitif keluarga untuk koordinator', NOW() + INTERVAL '7 days', $5, 'staff_verified')",
    )
    .bind(pa_id)
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(pa_rule_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let vol_mem_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM memberships WHERE community_id = $1 AND account_id = $2",
    )
    .bind(fix.community_id)
    .bind(fix.volunteer.account_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'review_priority', $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(vol_mem_id)
    .bind(area_rt01_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Bootstrap empty client
    let (st, boot_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "bootstrap: {boot_body}");
    assert_eq!(boot_body["data"]["last_seq"], seq1);
    let cursor = boot_body["data"]["cursor"].as_str().unwrap().to_string();

    let snap = &boot_body["data"]["snapshot"];
    assert!(!snap["areas"].as_array().unwrap().is_empty());
    assert!(!snap["households"].as_array().unwrap().is_empty());
    assert!(!snap["cycles"].as_array().unwrap().is_empty());
    assert!(!snap["operations"].as_array().unwrap().is_empty());
    assert!(!snap["operation_targets"].as_array().unwrap().is_empty());
    assert!(!snap["sites"].as_array().unwrap().is_empty());
    assert!(!snap["residents"].as_array().unwrap().is_empty());
    assert_eq!(snap["priority_assessments"].as_array().unwrap().len(), 1);
    assert_eq!(snap["priority_assessments"][0]["id"], pa_id.to_string());
    assert_eq!(
        snap["priority_assessments"][0]["override_reason"],
        "Catatan sensitif keluarga untuk koordinator"
    );
    assert_eq!(snap["acknowledgements"].as_array().unwrap().len(), 1);
    assert_eq!(snap["acknowledgements"][0]["id"], ack_id.to_string());
    assert!(!snap["person_operation_state"]
        .as_array()
        .unwrap()
        .is_empty());
    assert_eq!(snap["recovery_cases"].as_array().unwrap().len(), 1);
    assert_eq!(snap["recovery_cases"][0]["case_id"], rec_id.to_string());
    let snap_hrs = snap["help_requests"].as_array().unwrap();
    assert_eq!(snap_hrs.len(), 1);
    assert_eq!(snap_hrs[0]["id"], hr_old.to_string());

    // Resident bootstrap also receives own household & preexisting acknowledgement
    let (st, res_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.resident.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "res boot: {res_boot}");
    assert_eq!(
        res_boot["data"]["snapshot"]["households"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        res_boot["data"]["snapshot"]["acknowledgements"]
            .as_array()
            .unwrap()[0]["id"],
        ack_id.to_string()
    );
    assert!(
        res_boot["data"]["snapshot"]["priority_assessments"][0]["override_reason"].is_null(),
        "resident must not receive raw override_reason"
    );

    // Volunteer with grant receives priority_assessment without raw free-text override_reason
    let (st, vol_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.volunteer.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol boot: {vol_boot}");
    let vol_pas = vol_boot["data"]["snapshot"]["priority_assessments"]
        .as_array()
        .unwrap();
    assert_eq!(vol_pas.len(), 1);
    assert_eq!(vol_pas[0]["id"], pa_id.to_string());
    assert_eq!(vol_pas[0]["is_override"], true);
    assert!(
        vol_pas[0]["override_reason"].is_null(),
        "volunteer snapshot must redact override_reason: {vol_pas:?}"
    );
    let vol_cursor = vol_boot["data"]["cursor"].as_str().unwrap().to_string();

    // Commit a new change AFTER bootstrap at seq2 = seq1 + 1
    let seq2 = seq1 + 1;
    let hr_new = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'mobility', 'ASSIGNED', $5, $6)",
    )
    .bind(hr_new)
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(fix.op_id)
    .bind(fix.coord.account_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "UPDATE community_seq SET next_seq = $2 WHERE community_id = $1 AND mode = 'operational'",
    )
    .bind(fix.community_id)
    .bind(seq2 + 1)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_operation_id) VALUES ($1, 'operational', $2, 'help_request', $3, 'upsert', 1, $4)",
    )
    .bind(fix.community_id)
    .bind(seq2)
    .bind(hr_new)
    .bind(fix.op_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let seq3 = seq2 + 1;
    sqlx::query(
        "UPDATE community_seq SET next_seq = $2 WHERE community_id = $1 AND mode = 'operational'",
    )
    .bind(fix.community_id)
    .bind(seq3 + 1)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_area_id) VALUES ($1, 'operational', $2, 'priority_assessment', $3, 'upsert', 1, $4)",
    )
    .bind(fix.community_id)
    .bind(seq3)
    .bind(pa_id)
    .bind(area_rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Sync pull from bootstrap cursor yields seq2 and seq3 (no gaps, no duplicates)
    let (st, pull_body) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "sync pull: {pull_body}");
    let items = pull_body["data"]["items"].as_array().unwrap();
    assert_eq!(items.len(), 2);
    assert_eq!(items[0]["seq"], seq2);
    assert_eq!(items[0]["entity_id"], hr_new.to_string());
    assert_eq!(items[1]["seq"], seq3);
    assert_eq!(
        items[1]["entity"]["override_reason"],
        "Catatan sensitif keluarga untuk koordinator"
    );

    // Volunteer sync/pull also redacts override_reason on hydrated priority_assessment
    let (st, vol_pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?mode=operational&cursor={vol_cursor}"),
        Some(&fix.volunteer.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol sync pull: {vol_pull}");
    let vol_items = vol_pull["data"]["items"].as_array().unwrap();
    let vol_pa_item = vol_items
        .iter()
        .find(|i| i["entity_kind"] == "priority_assessment")
        .expect("volunteer sees priority_assessment delta");
    assert!(
        vol_pa_item["entity"]["override_reason"].is_null(),
        "volunteer sync pull must redact override_reason: {vol_pa_item}"
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn bootstrap_counts_use_canonical_help_statuses_and_authority_scoping() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03', TRUE)")
        .bind(rt03_id)
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-001', TRUE)")
        .bind(hh03_id)
        .bind(fix.community_id)
        .bind(rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03', 'ADULT', TRUE)")
        .bind(res_rt03)
        .bind(fix.community_id)
        .bind(hh03_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Seed RT01 help requests: OPEN, ASSIGNED, IN_PROGRESS, RESOLVED (3 open)
    for status in ["OPEN", "ASSIGNED", "IN_PROGRESS", "RESOLVED"] {
        sqlx::query(
            "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'escort', $5, $6, $7)",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(fix.res_rt01)
        .bind(fix.op_id)
        .bind(status)
        .bind(fix.coord.account_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    // Seed RT03 help request: ASSIGNED (1 open in RT03)
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'other', 'ASSIGNED', $5, $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(res_rt03)
    .bind(fix.op_id)
    .bind(fix.coord.account_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    // Seed review_cases: 1 in RT01, 1 in RT03
    for res_id in [fix.res_rt01, res_rt03] {
        sqlx::query(
            "INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, status) VALUES ($1, $2, 'operational', 'whereabouts_conflict', 'resident', $3, 'OPEN')",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(res_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    for (uname, role, area) in [
        ("rt01_boot", "coordinator", Some(rt01_id)),
        ("vol_unscoped_boot", "volunteer", None),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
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
            .bind(area)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    let rt01_coord = login_and_provision(&app, "rt01_boot", pw, 141).await;
    let unscoped_vol = login_and_provision(&app, "vol_unscoped_boot", pw, 142).await;

    // Desa coordinator sees 4 open help requests and 2 open reviews
    let (st, desa_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "desa boot: {desa_boot}");
    assert_eq!(desa_boot["data"]["counts"]["open_help_requests"], 4);
    assert_eq!(desa_boot["data"]["counts"]["open_reviews"], 2);

    // RT01 coordinator sees ONLY 3 open help requests and 1 open review
    let (st, rt01_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&rt01_coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt01 boot: {rt01_boot}");
    assert_eq!(rt01_boot["data"]["counts"]["open_help_requests"], 3);
    assert_eq!(rt01_boot["data"]["counts"]["open_reviews"], 1);
    assert_eq!(
        rt01_boot["data"]["snapshot"]["help_requests"]
            .as_array()
            .unwrap()
            .len(),
        4
    );

    // Unscoped volunteer (area_id = NULL, no grants/tasks) sees 0 open help requests and 0 open reviews
    let (st, vol_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&unscoped_vol.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol boot: {vol_boot}");
    assert_eq!(vol_boot["data"]["counts"]["open_help_requests"], 0);
    assert_eq!(vol_boot["data"]["counts"]["open_reviews"], 0);
    assert_eq!(
        vol_boot["data"]["snapshot"]["help_requests"]
            .as_array()
            .unwrap()
            .len(),
        0
    );

    // Resident sees only own household's 3 open help requests, 0 tasks, 0 reviews
    let (st, res_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.resident.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "res boot: {res_boot}");
    assert_eq!(res_boot["data"]["counts"]["open_help_requests"], 3);
    assert_eq!(res_boot["data"]["counts"]["open_reviews"], 0);
    assert_eq!(
        res_boot["data"]["snapshot"]["tasks"]
            .as_array()
            .unwrap()
            .len(),
        0
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn bootstrap_snapshot_scopes_area_volunteer_by_grant_and_task_only() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-001', TRUE)",
    )
    .bind(hh03_id)
    .bind(fix.community_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga Rahasia RT03', 'ADULT', TRUE)",
    )
    .bind(res_rt03)
    .bind(fix.community_id)
    .bind(hh03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let hr_rt01 = Uuid::new_v4();
    let hr_rt01_other = Uuid::new_v4();
    let hr_rt03 = Uuid::new_v4();
    for (hr_id, res_id) in [
        (hr_rt01, fix.res_rt01),
        (hr_rt01_other, fix.res_rt01),
        (hr_rt03, res_rt03),
    ] {
        sqlx::query(
            "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'escort', 'OPEN', $5, $6)",
        )
        .bind(hr_id)
        .bind(fix.community_id)
        .bind(res_id)
        .bind(fix.op_id)
        .bind(fix.coord.account_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let vol_task_mem = Uuid::new_v4();
    let vol_grant_mem = Uuid::new_v4();
    for (uname, mem_id) in [
        ("vol_area_task", vol_task_mem),
        ("vol_area_grant", vol_grant_mem),
    ] {
        let acc_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'volunteer', $4, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(fix.community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Seed another volunteer's task in RT01 (must NOT be visible to vol_area_task)
    let task_other = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO tasks (id, community_id, mode, kind, request_id, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'ASSISTANCE', $3, 'resident', $4, $5, $6, 'ASSIGNED', $7)",
    )
    .bind(task_other)
    .bind(fix.community_id)
    .bind(hr_rt01_other)
    .bind(fix.res_rt01)
    .bind(fix.op_id)
    .bind(vol_grant_mem)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let vol_task_dev = login_and_provision(&app, "vol_area_task", pw, 151).await;

    // 1. Area-scoped volunteer WITHOUT grants or tasks sees NO private residents, help_requests, or tasks
    let (st, boot_empty) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&vol_task_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol empty boot: {boot_empty}");
    assert_eq!(
        boot_empty["data"]["snapshot"]["residents"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(
        boot_empty["data"]["snapshot"]["help_requests"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(
        boot_empty["data"]["snapshot"]["tasks"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(boot_empty["data"]["counts"]["open_help_requests"], 0);

    // 2. Assign a task for hr_rt01/res_rt01 to vol_area_task -> sees ONLY that resident, help_request, and task
    let task_assigned = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO tasks (id, community_id, mode, kind, request_id, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'ASSISTANCE', $3, 'resident', $4, $5, $6, 'ASSIGNED', $7)",
    )
    .bind(task_assigned)
    .bind(fix.community_id)
    .bind(hr_rt01)
    .bind(fix.res_rt01)
    .bind(fix.op_id)
    .bind(vol_task_mem)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, boot_task) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&vol_task_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol task boot: {boot_task}");
    let task_residents = boot_task["data"]["snapshot"]["residents"]
        .as_array()
        .unwrap();
    assert_eq!(task_residents.len(), 1);
    assert_eq!(task_residents[0]["id"], fix.res_rt01.to_string());
    let task_hrs = boot_task["data"]["snapshot"]["help_requests"]
        .as_array()
        .unwrap();
    assert_eq!(task_hrs.len(), 1);
    assert_eq!(task_hrs[0]["id"], hr_rt01.to_string());
    let task_rows = boot_task["data"]["snapshot"]["tasks"].as_array().unwrap();
    assert_eq!(task_rows.len(), 1);
    assert_eq!(task_rows[0]["id"], task_assigned.to_string());
    assert_eq!(boot_task["data"]["counts"]["open_help_requests"], 1);

    // 3. Area-scoped volunteer WITH RT01 verify_whereabouts grant sees ONLY RT01 residents/help_requests and 0 unassigned tasks
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_grant_mem,
            "capability": "verify_whereabouts",
            "area_id": rt01_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "issue rt01 grant: {g_resp}");

    let vol_grant_dev = login_and_provision(&app, "vol_area_grant", pw, 152).await;
    let (st, boot_grant) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&vol_grant_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol grant boot: {boot_grant}");
    let grant_residents = boot_grant["data"]["snapshot"]["residents"]
        .as_array()
        .unwrap();
    assert!(!grant_residents.is_empty());
    assert!(grant_residents
        .iter()
        .all(|r| r["area_id"] == rt01_id.to_string()));
    assert!(!boot_grant.to_string().contains("Warga Rahasia RT03"));
    let grant_hrs = boot_grant["data"]["snapshot"]["help_requests"]
        .as_array()
        .unwrap();
    assert_eq!(grant_hrs.len(), 2);
    assert!(grant_hrs.iter().all(|hr| hr["id"] != hr_rt03.to_string()));
    let grant_tasks = boot_grant["data"]["snapshot"]["tasks"].as_array().unwrap();
    assert_eq!(grant_tasks.len(), 1);
    assert_eq!(grant_tasks[0]["id"], task_other.to_string());

    temp.cleanup().await;
}

#[tokio::test]
async fn bootstrap_snapshot_and_counts_enforce_operation_grant_and_reviewer_account_id() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    let res_non_target = Uuid::new_v4();
    let hh01_id: Uuid = sqlx::query_scalar("SELECT household_id FROM residents WHERE id = $1")
        .bind(fix.res_rt01)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-001', TRUE)",
    )
    .bind(hh03_id)
    .bind(fix.community_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga Op2', 'ADULT', TRUE), ($4, $2, $5, 'Warga Non Target', 'ADULT', TRUE)",
    )
    .bind(res_rt03)
    .bind(fix.community_id)
    .bind(hh03_id)
    .bind(res_non_target)
    .bind(hh01_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Create dedicated op1 targeting ONLY fix.res_rt01, and op2 targeting ONLY res_rt03
    let volcano_id: Uuid = sqlx::query_scalar("SELECT volcano_id FROM operations WHERE id = $1")
        .bind(fix.op_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    let op1_id = Uuid::new_v4();
    let op2_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-OP1', 'BPBD', NOW(), 'CLOSED', $4), ($5, $2, 'operational', $3, 'SK-OP2', 'BPBD', NOW(), 'CLOSED', $4)",
    )
    .bind(op1_id)
    .bind(fix.community_id)
    .bind(volcano_id)
    .bind(fix.coord.account_id)
    .bind(op2_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5), ($1, $6, $7, $8, $9)",
    )
    .bind(fix.community_id)
    .bind(op1_id)
    .bind(fix.res_rt01)
    .bind(hh01_id)
    .bind(rt01_id)
    .bind(op2_id)
    .bind(res_rt03)
    .bind(hh03_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let vol_op1_mem = Uuid::new_v4();
    let rt01_rev_acc = Uuid::new_v4();
    let rt01_rev_mem = Uuid::new_v4();
    for (uname, acc_id, mem_id, role, area) in [
        (
            "vol_op1_scope",
            Uuid::new_v4(),
            vol_op1_mem,
            "volunteer",
            None,
        ),
        (
            "rt01_reviewer",
            rt01_rev_acc,
            rt01_rev_mem,
            "coordinator",
            Some(rt01_id),
        ),
    ] {
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(fix.community_id)
        .bind(role)
        .bind(area)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Grant volunteer operation_id = op1_id with site_id = NULL, area_id = NULL
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_op1_mem,
            "capability": "verify_whereabouts",
            "operation_id": op1_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "issue op1 grant: {g_resp}");

    let vol_op1_dev = login_and_provision(&app, "vol_op1_scope", pw, 161).await;
    let (st, boot_op1) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&vol_op1_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol op1 boot: {boot_op1}");
    let op1_residents = boot_op1["data"]["snapshot"]["residents"]
        .as_array()
        .unwrap();
    assert_eq!(op1_residents.len(), 1);
    assert_eq!(op1_residents[0]["id"], fix.res_rt01.to_string());

    // Assign a non-area review_case to rt01_rev_acc (accounts.id) and verify RT01 open_reviews & review_cases
    let rc_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, status, assigned_reviewer_id) VALUES ($1, $2, 'operational', 'contingency_mapping', 'contingency_journal', $3, 'ASSIGNED', $4)",
    )
    .bind(rc_id)
    .bind(fix.community_id)
    .bind(Uuid::new_v4())
    .bind(rt01_rev_acc)
    .execute(&temp.pool)
    .await
    .unwrap();

    let rt01_rev_dev = login_and_provision(&app, "rt01_reviewer", pw, 162).await;
    let (st, boot_rev) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&rt01_rev_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt01 rev boot: {boot_rev}");
    assert_eq!(boot_rev["data"]["counts"]["open_reviews"], 1);
    let rev_cases = boot_rev["data"]["snapshot"]["review_cases"]
        .as_array()
        .unwrap();
    assert_eq!(rev_cases.len(), 1);
    assert_eq!(rev_cases[0]["id"], rc_id.to_string());

    temp.cleanup().await;
}

#[tokio::test]
async fn conflict_resolution_requires_evidence_and_handover_requires_scoped_grant() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    // 1. whereabouts_conflict review_case without selected evidence cannot be resolved
    let rc_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, status) VALUES ($1, $2, 'operational', 'whereabouts_conflict', 'resident', $3, 'OPEN')",
    )
    .bind(rc_id)
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "UPDATE person_operation_state SET conflict = TRUE WHERE operation_id = $1 AND resident_id = $2",
    )
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, no_ev_res) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{rc_id}/resolve"),
        Some(&fix.coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Coba tutup tanpa bukti"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "resolve without evidence: {no_ev_res}"
    );
    let still_conflict: bool = sqlx::query_scalar(
        "SELECT conflict FROM person_operation_state WHERE operation_id = $1 AND resident_id = $2",
    )
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert!(still_conflict);

    // 2. Volunteer without grant cannot create handover -> 403
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let vol_acc = Uuid::new_v4();
    let vol_mem = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_handover_chk', $2, FALSE)",
    )
    .bind(vol_acc)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'volunteer', TRUE)",
    )
    .bind(vol_mem)
    .bind(vol_acc)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let vol_dev = login_and_provision(&app, "vol_handover_chk", pw, 171).await;

    let (st, ho_no_grant) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&vol_dev.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [],
            "notes": "Tanpa grant"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "handover no grant: {ho_no_grant}"
    );

    // 3. Grant volunteer ONLY site_a on fix.op_id -> site_b forbidden, site_a succeeds
    let (st, g_resp) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_mem,
            "capability": "manage_sites",
            "site_id": fix.site_a,
            "operation_id": fix.op_id,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "grant site_a: {g_resp}");
    let vol_granted = login_and_provision(&app, "vol_handover_chk", pw, 172).await;

    let (st, ho_wrong_site) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&vol_granted.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_b,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [],
            "notes": "Posko salah"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "handover wrong site: {ho_wrong_site}"
    );

    let (st, ho_ok) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&vol_granted.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [],
            "notes": "Serah terima sah"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "handover ok: {ho_ok}");

    // 4. Handover with out-of-scope unresolved_case_ids (recovery_case in RT03) -> 403
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 HO', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-HO-001', TRUE)",
    )
    .bind(hh03_id)
    .bind(fix.community_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03 HO', 'ADULT', TRUE)",
    )
    .bind(res_rt03)
    .bind(fix.community_id)
    .bind(hh03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let rt03_rec_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO recovery_cases (id, community_id, mode, source_operation_id, subject_kind, subject_id, area_id, subject_ref, category, status, created_by) VALUES ($1, $2, 'operational', $3, 'resident', $4, $5, 'res:rt03', 'mobility', 'OPEN', $6)",
    )
    .bind(rt03_rec_id)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(res_rt03)
    .bind(rt03_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, ho_bad_case) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&vol_granted.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [],
            "unresolved_case_ids": [rt03_rec_id],
            "notes": "Bawa kasus RT03"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "handover bad case: {ho_bad_case}"
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn rt_coordinator_cannot_access_cross_area_reviews_journals_or_handovers() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 Gov', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-GOV-001', TRUE)",
    )
    .bind(hh03_id)
    .bind(fix.community_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03 Gov', 'ADULT', TRUE)",
    )
    .bind(res_rt03)
    .bind(fix.community_id)
    .bind(hh03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let rt01_acc = Uuid::new_v4();
    let rt03_acc = Uuid::new_v4();
    for (uname, acc_id, area_id) in [
        ("rt01_gov_scope", rt01_acc, rt01_id),
        ("rt03_gov_scope", rt03_acc, rt03_id),
    ] {
        sqlx::query(
            "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, 'coordinator', $4, TRUE)",
        )
        .bind(Uuid::new_v4())
        .bind(acc_id)
        .bind(fix.community_id)
        .bind(area_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    let rt01_dev = login_and_provision(&app, "rt01_gov_scope", pw, 181).await;

    // Seed RT03 review_case, contingency_journal, and handover
    let rc_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, status) VALUES ($1, $2, 'operational', 'whereabouts_conflict', 'resident', $3, 'OPEN')",
    )
    .bind(rc_rt03)
    .bind(fix.community_id)
    .bind(res_rt03)
    .execute(&temp.pool)
    .await
    .unwrap();

    let j_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO contingency_journals (id, community_id, mode, authority_ref, authority_source, authority_observed_at, actor_id, status) VALUES ($1, $2, 'operational', 'SK-RT03', 'BPBD', NOW(), $3, 'PROVISIONAL')",
    )
    .bind(j_rt03)
    .bind(fix.community_id)
    .bind(rt03_acc)
    .execute(&temp.pool)
    .await
    .unwrap();

    let ho_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO handovers (id, community_id, operation_id, site_id, outgoing_actor_id, incoming_actor_id, pending_manifest, unresolved_case_ids, status) VALUES ($1, $2, $3, $4, $5, $6, '[]'::jsonb, '{}', 'PENDING')",
    )
    .bind(ho_rt03)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(fix.site_a)
    .bind(rt03_acc)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // RT01 cannot list or resolve RT03 review_case
    let (st, rev_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/reviews?mode=operational",
        Some(&rt01_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(rev_list["data"].as_array().unwrap().len(), 0);

    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{rc_rt03}/resolve"),
        Some(&rt01_dev.access_token),
        Some(json!({ "disposition": "accept_selected", "reason": "Lintas RT" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // RT01 cannot list or map RT03 contingency_journal
    let (st, j_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/contingency?mode=operational",
        Some(&rt01_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(j_list["data"].as_array().unwrap().len(), 0);

    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/contingency/{j_rt03}/map"),
        Some(&rt01_dev.access_token),
        Some(json!({ "operation_id": fix.op_id, "reason": "Lintas RT" })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // RT01 cannot list RT03 handover
    let (st, ho_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/handovers",
        Some(&rt01_dev.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(ho_list["data"].as_array().unwrap().len(), 0);

    temp.cleanup().await;
}

#[tokio::test]
async fn bootstrap_and_sync_pull_null_area_inbox_active_op_and_site_grant_profile_minimization() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let hh01_id: Uuid = sqlx::query_scalar("SELECT household_id FROM residents WHERE id = $1")
        .bind(fix.res_rt01)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    let volcano_id: Uuid = sqlx::query_scalar("SELECT volcano_id FROM operations WHERE id = $1")
        .bind(fix.op_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();

    // Create RT 03 + household + resident, plus a second RT 01 household + resident (res_rt01_other)
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    let hh01_other_id = Uuid::new_v4();
    let res_rt01_other = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 Boot', TRUE)",
    )
    .bind(rt03_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for (hid, aid, code) in [
        (hh03_id, rt03_id, "RT03-BOOT-001"),
        (hh01_other_id, rt01_id, "RT01-BOOT-002"),
    ] {
        sqlx::query(
            "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)",
        )
        .bind(hid)
        .bind(fix.community_id)
        .bind(aid)
        .bind(code)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Both fix.res_rt01 and res_rt01_other have age_band, assessed_at, and priority_assessments, and both stay at fix.site_a!
    sqlx::query("UPDATE residents SET age_band = 'ELDERLY', assessed_at = NOW() WHERE id = $1")
        .bind(fix.res_rt01)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO residents (id, community_id, household_id, display_name, age_band, assessed_at, active) VALUES ($1, $2, $3, 'Warga SiteA Tanpa Tugas', 'ELDERLY', NOW(), TRUE), ($4, $2, $5, 'Warga RT03 OpenOp', 'ADULT', NOW(), TRUE)",
    )
    .bind(res_rt01_other)
    .bind(fix.community_id)
    .bind(hh01_other_id)
    .bind(res_rt03)
    .bind(hh03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let rule_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO priority_rule_sets (id, community_id, rule_version, status, effective_at, rules) VALUES ($1, $2, 'v1-min-test', 'approved', NOW(), '{}'::jsonb)",
    )
    .bind(rule_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for rid in [fix.res_rt01, res_rt01_other] {
        sqlx::query(
            "INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, computed_band, reason_codes, is_override, assessor_id, source) VALUES ($1, $2, $3, $4, 'ASSISTANCE_PRIORITY', 'ASSISTANCE_PRIORITY', ARRAY['mobility_support'], FALSE, $5, 'staff_verified')",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(rid)
        .bind(rule_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Add both fix.res_rt01 and res_rt01_other as active shelter_stays at fix.site_a on fix.op_id
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5) ON CONFLICT (operation_id, resident_id) DO NOTHING",
    )
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(res_rt01_other)
    .bind(hh01_other_id)
    .bind(rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'VERIFIED_SHELTER') ON CONFLICT (operation_id, resident_id) DO UPDATE SET status = 'VERIFIED_SHELTER'",
    )
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(res_rt01_other)
    .execute(&temp.pool)
    .await
    .unwrap();
    for rid in [fix.res_rt01, res_rt01_other] {
        let obs_id = Uuid::new_v4();
        sqlx::query(
            "INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())",
        )
        .bind(obs_id)
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(rid)
        .bind(fix.site_a)
        .bind(fix.coord.account_id)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW()) ON CONFLICT DO NOTHING",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(rid)
        .bind(fix.site_a)
        .bind(obs_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Close fix.op_id and open a new op_rt03_open that ONLY targets res_rt03 (outside RT01 & Site A scope!)
    sqlx::query("UPDATE operations SET status = 'CLOSED', closed_at = NOW() WHERE id = $1")
        .bind(fix.op_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let op_rt03_open = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, opened_at, created_by) VALUES ($1, $2, 'operational', $3, 'SK-RT03-OPEN', 'BPBD', NOW(), 'OPEN', NOW(), $4)",
    )
    .bind(op_rt03_open)
    .bind(fix.community_id)
    .bind(volcano_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5)",
    )
    .bind(fix.community_id)
    .bind(op_rt03_open)
    .bind(res_rt03)
    .bind(hh03_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Seed actors:
    // - rt01_coord (role coordinator, area RT01)
    // - vol_null_nogrant (role volunteer, area NULL, no grants/tasks)
    // - vol_site_a_task1 (role volunteer, area NULL, verify_whereabouts grant on site_a + active task ONLY on fix.res_rt01)
    // - vol_manage_sites_a (role volunteer, area NULL, manage_sites grant on site_a, no tasks)
    // - res_null_area (role resident, area NULL, household_id = hh01_id)
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut mems = std::collections::HashMap::new();
    let mut toks = std::collections::HashMap::new();
    for (uname, role, area_opt, hh_opt) in [
        ("boot_rt01_c", "coordinator", Some(rt01_id), None),
        ("boot_vol_null_ng", "volunteer", None, None),
        ("boot_vol_site_a", "volunteer", None, None),
        ("boot_vol_ms_a", "volunteer", None, None),
        ("boot_res_null_area", "resident", None, Some(hh01_id)),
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
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(mem)
        .bind(acc)
        .bind(fix.community_id)
        .bind(role)
        .bind(area_opt)
        .bind(hh_opt)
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
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'verify_whereabouts', $4, $5), ($6, $2, $7, 'operational', 'manage_sites', $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(mems["boot_vol_site_a"])
    .bind(fix.site_a)
    .bind(fix.coord.account_id)
    .bind(Uuid::new_v4())
    .bind(mems["boot_vol_ms_a"])
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'OUTREACH', 'resident', $3, $4, $5, 'ASSIGNED', $6)",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(fix.op_id)
    .bind(mems["boot_vol_site_a"])
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Clear pre-seeded inbox items so counts are crisp and deterministic
    sqlx::query("DELETE FROM inbox_items WHERE community_id = $1")
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Seed inbox items:
    // - inb_rt03_vol (role=volunteer, area=RT03)
    // - inb_rt03_coord (role=coordinator, area=RT03)
    // - inb_rt03_any (role=NULL, area=RT03)
    // - inb_global_vol (role=volunteer, area=NULL)
    // - inb_direct_vol (membership=boot_vol_null_ng, area=RT03)
    let inb_rt03_vol = Uuid::new_v4();
    let inb_rt03_coord = Uuid::new_v4();
    let inb_rt03_any = Uuid::new_v4();
    let inb_global_vol = Uuid::new_v4();
    let inb_direct_vol = Uuid::new_v4();
    for (iid, role_opt, mem_opt, area_opt) in [
        (inb_rt03_vol, Some("volunteer"), None, Some(rt03_id)),
        (inb_rt03_coord, Some("coordinator"), None, Some(rt03_id)),
        (inb_rt03_any, None, None, Some(rt03_id)),
        (inb_global_vol, Some("volunteer"), None, None),
        (
            inb_direct_vol,
            None,
            Some(mems["boot_vol_null_ng"]),
            Some(rt03_id),
        ),
    ] {
        sqlx::query(
            "INSERT INTO inbox_items (id, community_id, mode, kind, audience_role, audience_membership_id, audience_area_id, ref_entity_kind, ref_entity_id, change_seq) VALUES ($1, $2, 'operational', 'review', $3, $4, $5, 'operation', $6, 1)",
        )
        .bind(iid)
        .bind(fix.community_id)
        .bind(role_opt)
        .bind(mem_opt)
        .bind(area_opt)
        .bind(op_rt03_open)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // 1. Desa coordinator sees RT03 coordinator/broadcast inbox items (2), all areas, and active_operation_id = op_rt03_open
    let (st, desa_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        desa_b["data"]["active_operation_id"],
        op_rt03_open.to_string()
    );
    assert_eq!(desa_b["data"]["counts"]["unread_inbox_items"], 2);
    let desa_inb_ids: Vec<String> = desa_b["data"]["snapshot"]["inbox_items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["id"].as_str().unwrap().to_string())
        .collect();
    assert!(desa_inb_ids.contains(&inb_rt03_coord.to_string()));
    assert!(desa_inb_ids.contains(&inb_rt03_any.to_string()));

    // 2. Volunteer with area_id = NULL (boot_vol_null_ng):
    //    - MUST NOT see inb_rt03_vol or inb_rt03_any (neither in snapshot nor unread count!)
    //    - Sees ONLY inb_global_vol + inb_direct_vol (count = 2)
    //    - MUST NOT receive RT areas in snapshot.areas
    //    - active_operation_id MUST be null!
    let (st, vn_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&toks["boot_vol_null_ng"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(vn_b["data"]["active_operation_id"].is_null());
    assert_eq!(vn_b["data"]["counts"]["unread_inbox_items"], 2);
    let vn_inb_ids: Vec<String> = vn_b["data"]["snapshot"]["inbox_items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["id"].as_str().unwrap().to_string())
        .collect();
    assert!(vn_inb_ids.contains(&inb_global_vol.to_string()));
    assert!(vn_inb_ids.contains(&inb_direct_vol.to_string()));
    assert!(!vn_inb_ids.contains(&inb_rt03_vol.to_string()));
    assert!(!vn_inb_ids.contains(&inb_rt03_any.to_string()));
    assert_eq!(
        vn_b["data"]["snapshot"]["areas"].as_array().unwrap().len(),
        0,
        "unscoped volunteer with area_id=NULL must not receive community RT list"
    );

    // 3. RT01 coordinator & resident with area_id = NULL:
    //    - RT01 coordinator gets 0 RT03 inbox items, active_operation_id = null, only RT01 area
    //    - Resident with area_id = NULL (household in RT01) gets 0 RT03 inbox items and only RT01 area
    let (st, rt_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&toks["boot_rt01_c"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(rt_b["data"]["active_operation_id"].is_null());
    assert_eq!(rt_b["data"]["counts"]["unread_inbox_items"], 0);
    assert_eq!(
        rt_b["data"]["snapshot"]["inbox_items"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    let rt_areas = rt_b["data"]["snapshot"]["areas"].as_array().unwrap();
    assert_eq!(rt_areas.len(), 1);
    assert_eq!(rt_areas[0]["id"], rt01_id.to_string());

    let (st, res_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&toks["boot_res_null_area"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(res_b["data"]["counts"]["unread_inbox_items"], 0);
    assert_eq!(
        res_b["data"]["snapshot"]["inbox_items"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    let res_areas = res_b["data"]["snapshot"]["areas"].as_array().unwrap();
    assert_eq!(res_areas.len(), 1);
    assert_eq!(res_areas[0]["id"], rt01_id.to_string());

    // 4. Data minimization for site grants:
    //    - manage_sites-only volunteer on Site A receives 0 residents and 0 priority_assessments!
    let (st, ms_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&toks["boot_vol_ms_a"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        ms_b["data"]["snapshot"]["residents"]
            .as_array()
            .unwrap()
            .len(),
        0,
        "manage_sites grant must not expose resident roster"
    );
    assert_eq!(
        ms_b["data"]["snapshot"]["priority_assessments"]
            .as_array()
            .unwrap()
            .len(),
        0
    );

    //    - verify_whereabouts volunteer on Site A WITH task ONLY on fix.res_rt01:
    //      * res_rt01_other (at Site A, no task): minimum lookup ONLY (age_band=null, assessed_at=null, priority_band=null, absent from priority_assessments!)
    //      * fix.res_rt01 (assigned task): retains age_band & priority_band (and priority_assessments entry with override_reason=null)
    let (st, vsa_b) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&toks["boot_vol_site_a"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vsa bootstrap: {vsa_b}");
    let vsa_res = vsa_b["data"]["snapshot"]["residents"].as_array().unwrap();
    let r_assigned = vsa_res
        .iter()
        .find(|r| r["id"] == fix.res_rt01.to_string())
        .expect("assigned task resident present");
    assert_eq!(r_assigned["age_band"], "ELDERLY");
    assert_eq!(r_assigned["priority_band"], "ASSISTANCE_PRIORITY");

    let r_unassigned = vsa_res
        .iter()
        .find(|r| r["id"] == res_rt01_other.to_string())
        .expect("Site A target lookup present");
    assert_eq!(r_unassigned["display_name"], "Warga SiteA Tanpa Tugas");
    assert!(
        r_unassigned["age_band"].is_null(),
        "site grant without task must redact age_band: {r_unassigned}"
    );
    assert!(
        r_unassigned["assessed_at"].is_null(),
        "site grant without task must redact assessed_at: {r_unassigned}"
    );
    assert!(
        r_unassigned["priority_band"].is_null(),
        "site grant without task must redact priority_band: {r_unassigned}"
    );

    let vsa_pas = vsa_b["data"]["snapshot"]["priority_assessments"]
        .as_array()
        .unwrap();
    assert_eq!(
        vsa_pas.len(),
        1,
        "only task-assigned resident priority_assessment allowed: {vsa_pas:?}"
    );
    assert_eq!(vsa_pas[0]["resident_id"], fix.res_rt01.to_string());

    // 5. Sync pull delta for res_rt01_other also redacts age_band/priority_band for site-grant volunteer
    let vsa_cursor = vsa_b["data"]["cursor"].as_str().unwrap().to_string();
    let next_seq: i64 = sqlx::query_scalar(
        "INSERT INTO community_seq (community_id, mode, epoch, next_seq) VALUES ($1, 'operational', 1, 2) ON CONFLICT (community_id, mode) DO UPDATE SET next_seq = community_seq.next_seq + 1 RETURNING next_seq - 1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_site_id) VALUES ($1, 'operational', $2, 'resident', $3, 'upsert', 2, $4)",
    )
    .bind(fix.community_id)
    .bind(next_seq)
    .bind(res_rt01_other)
    .bind(fix.site_a)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, vsa_pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={vsa_cursor}"),
        Some(&toks["boot_vol_site_a"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vsa pull: {vsa_pull}");
    let pulled_res = &vsa_pull["data"]["items"][0]["entity"];
    assert_eq!(pulled_res["id"], res_rt01_other.to_string());
    assert!(pulled_res["age_band"].is_null());
    assert!(pulled_res["priority_band"].is_null());

    temp.cleanup().await;
}

/// Regression for review: an `IssueGrantRequest` with `area_id`/`site_id`/`operation_id`
/// all NULL used to be accepted for volunteers, and each NULL dimension then behaved as a
/// community-wide wildcard in every read predicate. Issuance must now fail closed.
#[tokio::test]
async fn issue_grant_rejects_volunteer_grant_without_any_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let vol_mem: Uuid = sqlx::query_scalar(
        "SELECT m.id FROM memberships m JOIN accounts a ON a.id = m.account_id WHERE a.username_norm = 'vol_m3' AND m.community_id = $1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    // All three scope dimensions NULL -> 422 INVALID_INPUT.
    let (st, body) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_mem,
            "capability": "verify_whereabouts",
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "unscoped volunteer grant must be rejected: {body}"
    );
    assert_eq!(body["error"]["code"], "INVALID_INPUT");

    // Control: one explicit scope dimension is still accepted.
    let (st, body) = send_req(
        &app,
        Method::POST,
        "/api/v1/grants",
        Some(&fix.coord.access_token),
        Some(json!({
            "membership_id": vol_mem,
            "capability": "verify_whereabouts",
            "site_id": fix.site_a,
            "mode": "operational"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CREATED,
        "scoped grant must still work: {body}"
    );

    temp.cleanup().await;
}

/// Regression for review: a grant row already present in the database with every scope
/// dimension NULL (legacy data / direct SQL) must never act as a community-wide wildcard.
/// Bootstrap and sync/pull must both keep resident roster and priority profile scoped.
#[tokio::test]
async fn legacy_unscoped_volunteer_grant_does_not_widen_bootstrap_or_sync_pull() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    // Give res_rt01 a priority profile so a grant-wildcard leak would be observable.
    let rule_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO priority_rule_sets (id, community_id, rule_version, status, effective_at, rules) VALUES ($1, $2, 'v1-legacy-null', 'approved', NOW(), '{}'::jsonb)",
    )
    .bind(rule_id)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, computed_band, reason_codes, is_override, assessor_id, source) VALUES ($1, $2, $3, $4, 'ASSISTANCE_PRIORITY', 'ASSISTANCE_PRIORITY', ARRAY['mobility_support'], FALSE, $5, 'staff_verified')",
    )
    .bind(Uuid::new_v4())
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(rule_id)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Volunteer with area_id = NULL and NO tasks: the only thing that could open data is
    // the legacy all-NULL grant row inserted directly below (issuance now rejects it).
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let acc = Uuid::new_v4();
    let mem = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'legacy_vol_null', $2, FALSE)",
    )
    .bind(acc)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, 'volunteer', NULL, NULL, TRUE)",
    )
    .bind(mem)
    .bind(acc)
    .bind(fix.community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for capability in ["verify_whereabouts", "review_priority"] {
        sqlx::query(
            "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, granted_by) VALUES ($1, $2, $3, 'operational', $4, $5)",
        )
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(mem)
        .bind(capability)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let (st, login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "legacy_vol_null", "password": pw })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let tok = login["data"]["access_token"].as_str().unwrap().to_string();

    // Bootstrap: no roster, no households, no priority profile, no active operation.
    let (st, boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(
        boot["data"]["active_operation_id"].is_null(),
        "all-NULL grant must not open operation scope: {boot}"
    );
    assert_eq!(
        boot["data"]["snapshot"]["residents"]
            .as_array()
            .unwrap()
            .len(),
        0,
        "all-NULL grant must not open community roster: {boot}"
    );
    assert_eq!(
        boot["data"]["snapshot"]["households"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(
        boot["data"]["snapshot"]["priority_assessments"]
            .as_array()
            .unwrap()
            .len(),
        0,
        "all-NULL review_priority grant must not open priority profile: {boot}"
    );
    assert_eq!(
        boot["data"]["snapshot"]["areas"].as_array().unwrap().len(),
        0
    );

    // sync/pull: a resident change inside RT01 must not be emitted either.
    let cursor = boot["data"]["cursor"].as_str().unwrap().to_string();
    let next_seq: i64 = sqlx::query_scalar(
        "INSERT INTO community_seq (community_id, mode, epoch, next_seq) VALUES ($1, 'operational', 1, 2) ON CONFLICT (community_id, mode) DO UPDATE SET next_seq = community_seq.next_seq + 1 RETURNING next_seq - 1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_area_id) VALUES ($1, 'operational', $2, 'resident', $3, 'upsert', 2, $4)",
    )
    .bind(fix.community_id)
    .bind(next_seq)
    .bind(fix.res_rt01)
    .bind(rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "pull: {pull}");
    let leaked = pull["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .any(|item| {
            item["entity_kind"] == "resident" && item["entity_id"] == fix.res_rt01.to_string()
        });
    assert!(
        !leaked,
        "all-NULL grant must not emit resident change across scope: {pull}"
    );

    // Sanity: the seeded fixture really had a roster/profile the grant could have exposed.
    let (st, coord_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(!coord_boot["data"]["snapshot"]["residents"]
        .as_array()
        .unwrap()
        .is_empty());
    assert!(!coord_boot["data"]["snapshot"]["priority_assessments"]
        .as_array()
        .unwrap()
        .is_empty());

    temp.cleanup().await;
}

/// Incremental sync/pull must hydrate `person_operation_state` for the operation carried by the
/// change row. Before the fix it selected the newest state for the resident across all
/// operations, so a change for Operation 1 could return Operation 2's state.
#[tokio::test]
async fn sync_pull_hydrates_person_operation_state_of_the_change_operation() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let (hh_id, area_id): (Uuid, Uuid) = sqlx::query_as(
        "SELECT household_id_snapshot, area_id_snapshot FROM operation_targets WHERE community_id = $1 AND operation_id = $2 AND resident_id = $3",
    )
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();

    // Second operation for the same resident with a NEWER state row.
    let op2 = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO operations (
            id, community_id, mode, volcano_id, authority_ref, authority_source,
            authority_issued_at, status, created_by
        )
        SELECT $1, $2, mode, volcano_id, 'SK-M3-OP-002', 'BPBD Simulasi', NOW(), 'DRAFT', created_by
        FROM operations WHERE community_id = $2 AND id = $3
        "#,
    )
    .bind(op2)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE)",
    )
    .bind(fix.community_id)
    .bind(op2)
    .bind(fix.res_rt01)
    .bind(hh_id)
    .bind(area_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    sqlx::query(
        "UPDATE person_operation_state SET status = 'VERIFIED_SHELTER', as_of = NOW() - INTERVAL '2 hours' WHERE operation_id = $1 AND resident_id = $2",
    )
    .bind(fix.op_id)
    .bind(fix.res_rt01)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status, as_of) VALUES ($1, $2, $3, 'VERIFIED_DEPARTED', NOW())",
    )
    .bind(fix.community_id)
    .bind(op2)
    .bind(fix.res_rt01)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "coordinator bootstrap: {boot}");
    let cursor = boot["data"]["cursor"].as_str().unwrap().to_string();

    let mut seqs = Vec::new();
    for scope in [Some(fix.op_id), None] {
        let seq: i64 = sqlx::query_scalar(
            "INSERT INTO community_seq (community_id, mode, epoch, next_seq) VALUES ($1, 'operational', 1, 2) ON CONFLICT (community_id, mode) DO UPDATE SET next_seq = community_seq.next_seq + 1 RETURNING next_seq - 1",
        )
        .bind(fix.community_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO changes (community_id, mode, seq, entity_kind, entity_id, op, entity_version, scope_area_id, scope_operation_id) VALUES ($1, 'operational', $2, 'person_operation_state', $3, 'upsert', 2, $4, $5)",
        )
        .bind(fix.community_id)
        .bind(seq)
        .bind(fix.res_rt01)
        .bind(area_id)
        .bind(scope)
        .execute(&temp.pool)
        .await
        .unwrap();
        seqs.push(seq);
    }

    let (st, pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "pull: {pull}");
    let items = pull["data"]["items"].as_array().unwrap();
    let find = |seq: i64| {
        items
            .iter()
            .find(|item| item["seq"].as_i64() == Some(seq))
            .unwrap_or_else(|| panic!("missing change seq {seq} in {pull}"))
    };

    let op1_item = find(seqs[0]);
    assert_eq!(
        op1_item["entity"]["operation_id"],
        fix.op_id.to_string(),
        "state must come from the change operation, not the newest row: {op1_item}"
    );
    assert_eq!(
        op1_item["entity"]["status"], "VERIFIED_SHELTER",
        "operation 1 state must be returned for an operation 1 change: {op1_item}"
    );

    let unscoped_item = find(seqs[1]);
    assert!(
        unscoped_item["entity"].is_null(),
        "a state change without operation scope must not hydrate any cross-operation row: {unscoped_item}"
    );

    temp.cleanup().await;
}

/// Regression tests 5-8:
/// 5. Area-only RT01 grant cannot receive/create handover for RT03 site or multi-RT operation.
/// 6. Task-only volunteer at Site A cannot authorize Site B or operation-wide handover.
/// 7. Handover cannot include `unresolved_case_ids` or `pending_manifest` unreadable by recipient;
///    revoked sender has manifest/case IDs redacted on `GET /api/v1/handovers`.
/// 8. Assigned volunteer receives `recovery_case` via `/api/v1/sync/pull` even without grant.
#[tokio::test]
async fn handover_scope_manifest_redaction_and_recovery_assignee_sync_regressions() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 HO2', TRUE)")
        .bind(rt03_id)
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-HO2-1', TRUE)")
        .bind(hh03_id)
        .bind(fix.community_id)
        .bind(rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03 HO2', 'ADULT', TRUE)")
        .bind(res_rt03)
        .bind(fix.community_id)
        .bind(hh03_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Make fix.op_id mixed-RT (RT01 + RT03) and bind site_a -> RT01 stay, site_b -> RT03 stay
    sqlx::query("INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5) ON CONFLICT DO NOTHING")
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(res_rt03)
        .bind(hh03_id)
        .bind(rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO operation_sites (community_id, operation_id, site_id) VALUES ($1, $2, $3), ($1, $2, $4) ON CONFLICT DO NOTHING")
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(fix.site_a)
        .bind(fix.site_b)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (rid, sid) in [(fix.res_rt01, fix.site_a), (res_rt03, fix.site_b)] {
        let obs_id = Uuid::new_v4();
        sqlx::query("INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())")
            .bind(obs_id)
            .bind(fix.community_id)
            .bind(fix.op_id)
            .bind(rid)
            .bind(sid)
            .bind(fix.coord.account_id)
            .bind(Uuid::new_v4())
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW()) ON CONFLICT DO NOTHING")
            .bind(Uuid::new_v4())
            .bind(fix.community_id)
            .bind(fix.op_id)
            .bind(rid)
            .bind(sid)
            .bind(obs_id)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut actors = std::collections::HashMap::new();
    for (uname, role, area) in [
        ("vol_ho_rt01_area", "volunteer", Some(rt01_id)),
        ("vol_ho_task_only", "volunteer", Some(rt01_id)),
        ("vol_ho_site_a", "volunteer", None),
        ("vol_ho_rec_assignee", "volunteer", Some(rt03_id)),
        ("rt_ho_review", "coordinator", Some(rt01_id)),
        ("vol_ho_cross_site", "volunteer", Some(rt01_id)),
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
        actors.insert(uname, (acc, mem));
    }

    // Area-only RT01 grant (`manage_operation`, area_id = RT01, site_id = NULL, operation_id = NULL)
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_operation', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(actors["vol_ho_rt01_area"].1)
        .bind(rt01_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Task-only volunteer assigned to res_rt01 (stay at site_a) on fix.op_id
    sqlx::query("INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'OUTREACH', 'resident', $3, $4, $5, 'ASSIGNED', $6)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(fix.res_rt01)
        .bind(fix.op_id)
        .bind(actors["vol_ho_task_only"].1)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Site A grant for vol_ho_site_a (manage_operation on site_a covers handover + site_a recovery cases)
    let site_a_grant_id = Uuid::new_v4();
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_operation', $4, $5, $6)")
        .bind(site_a_grant_id)
        .bind(fix.community_id)
        .bind(actors["vol_ho_site_a"].1)
        .bind(fix.site_a)
        .bind(fix.op_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let mut devs = std::collections::HashMap::new();
    for (idx, uname) in [
        "vol_ho_rt01_area",
        "vol_ho_task_only",
        "vol_ho_site_a",
        "vol_ho_rec_assignee",
        "rt_ho_review",
        "vol_ho_cross_site",
    ]
    .iter()
    .enumerate()
    {
        devs.insert(
            *uname,
            login_and_provision(&app, uname, pw, 230 + idx as u8).await,
        );
    }

    // Test 5a: Area-only RT01 grant cannot receive handover for Site B (RT03)
    let (st, ho_rt03_site) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_b,
            "incoming_actor_id": actors["vol_ho_rt01_area"].0,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT01 area-only grant must not receive RT03 site handover: {ho_rt03_site}"
    );

    // Test 5b: Area-only RT01 grant cannot receive operation-wide handover on mixed RT01+RT03 op
    let (st, ho_mixed_op) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": null,
            "incoming_actor_id": actors["vol_ho_rt01_area"].0,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT01 area-only grant must not receive multi-RT operation handover: {ho_mixed_op}"
    );

    // Test 6: Task-only volunteer cannot create or receive Site B or operation-wide handover
    let (st, ho_task_recv) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_b,
            "incoming_actor_id": actors["vol_ho_task_only"].0,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "task-only volunteer must not receive Site B handover: {ho_task_recv}"
    );
    let (st, ho_task_send) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&devs["vol_ho_task_only"].access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": null,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "task-only volunteer must not send operation-wide handover: {ho_task_send}"
    );

    // An RT01 participant's membership does not make an RT03 site part of RT01 oversight.
    let cross_site_grant = Uuid::new_v4();
    let (cross_site_account, cross_site_member) = actors["vol_ho_cross_site"];
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_sites', $4, $5, $6)")
        .bind(cross_site_grant).bind(fix.community_id).bind(cross_site_member)
        .bind(fix.site_b).bind(fix.op_id).bind(fix.coord.account_id)
        .execute(&temp.pool).await.unwrap();

    let mut ids = Vec::new();
    for (site_id, recipient) in [
        (fix.site_a, actors["vol_ho_rt01_area"].0),
        (fix.site_b, cross_site_account),
    ] {
        let (status, body) = send_req(
            &app,
            Method::POST,
            "/api/v1/handovers",
            Some(&fix.coord.access_token),
            Some(json!({
                "operation_id": fix.op_id, "site_id": site_id, "incoming_actor_id": recipient,
                "pending_manifest": [{"kind": "site", "id": site_id}]
            })),
        )
        .await;
        assert_eq!(status, StatusCode::CREATED, "{body}");
        ids.push(body["data"]["id"].clone());
    }
    for path in [
        "/api/v1/handovers",
        "/api/v1/sync/pull?mode=operational&limit=100",
    ] {
        let (status, body) = send_req(
            &app,
            Method::GET,
            path,
            Some(&devs["rt_ho_review"].access_token),
            None,
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        let (rows, id_field) = if path.contains("/sync/") {
            (body["data"]["items"].as_array().unwrap(), "entity_id")
        } else {
            (body["data"].as_array().unwrap(), "id")
        };
        assert!(
            rows.iter().any(|row| row[id_field] == ids[0]),
            "missing in-scope handover on {path}"
        );
        assert!(
            rows.iter().all(|row| row[id_field] != ids[1]),
            "out-of-scope handover on {path}"
        );
    }

    // A matching site grant must not widen the volunteer's task access.
    let cross_area_task = Uuid::new_v4();
    sqlx::query("INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'EVAC_SUPPORT', 'resident', $3, $4, $5, 'ASSIGNED', $6)")
        .bind(cross_area_task).bind(fix.community_id).bind(res_rt03).bind(fix.op_id)
        .bind(cross_site_member).bind(fix.coord.account_id).execute(&temp.pool).await.unwrap();
    let (status, tasks) = send_req(
        &app,
        Method::GET,
        "/api/v1/tasks?mode=operational",
        Some(&devs["vol_ho_cross_site"].access_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{tasks}");
    assert!(tasks["data"]
        .as_array()
        .unwrap()
        .iter()
        .all(|task| task["id"] != json!(cross_area_task)));
    let (status, body) = send_req(
        &app, Method::POST, "/api/v1/handovers", Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id, "site_id": fix.site_b, "incoming_actor_id": cross_site_account,
            "pending_manifest": [{"kind": "task", "id": cross_area_task}]
        })),
    ).await;
    assert_eq!(
        status,
        StatusCode::FORBIDDEN,
        "task area scope must match the task API: {body}"
    );

    sqlx::query("UPDATE staff_grants SET revoked_at = NOW() WHERE id = $1")
        .bind(cross_site_grant)
        .execute(&temp.pool)
        .await
        .unwrap();
    for path in [
        "/api/v1/handovers",
        "/api/v1/sync/pull?mode=operational&limit=100",
    ] {
        let (status, body) = send_req(
            &app,
            Method::GET,
            path,
            Some(&devs["vol_ho_cross_site"].access_token),
            None,
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        let dto = if path.contains("/sync/") {
            &body["data"]["items"]
                .as_array()
                .unwrap()
                .iter()
                .find(|item| item["entity_id"] == ids[1])
                .expect("recipient history")["entity"]
        } else {
            body["data"]
                .as_array()
                .unwrap()
                .iter()
                .find(|row| row["id"] == ids[1])
                .expect("recipient history")
        };
        assert_eq!(dto["site_id"], json!(fix.site_b));
        assert_eq!(dto["pending_manifest"], json!([]));
        assert_eq!(dto["unresolved_case_ids"], json!([]));
    }

    // Test 7: Desa sender cannot pass RT03 recovery_case (or RT03 manifest item) to Site A recipient
    let rec_rt03_id = Uuid::new_v4();
    sqlx::query("INSERT INTO recovery_cases (id, community_id, mode, source_operation_id, subject_kind, subject_id, area_id, subject_ref, category, status, created_by) VALUES ($1, $2, 'operational', $3, 'resident', $4, $5, 'res:rt03', 'mobility', 'OPEN', $6)")
        .bind(rec_rt03_id)
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(res_rt03)
        .bind(rt03_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (st, ho_bad_case) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": actors["vol_ho_site_a"].0,
            "pending_manifest": [],
            "unresolved_case_ids": [rec_rt03_id]
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "handover must reject unresolved_case_ids outside recipient scope: {ho_bad_case}"
    );

    let (st, ho_bad_manifest) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": actors["vol_ho_site_a"].0,
            "pending_manifest": [{"kind": "recovery_case", "id": rec_rt03_id, "note": "Kasus RT03"}]
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "handover must reject pending_manifest item outside recipient scope: {ho_bad_manifest}"
    );

    // Valid Site A handover created by vol_ho_site_a, then grant revoked -> manifest redacted on list
    let rec_site_a_id = Uuid::new_v4();
    sqlx::query("INSERT INTO recovery_cases (id, community_id, mode, source_operation_id, subject_kind, subject_id, area_id, subject_ref, category, status, created_by) VALUES ($1, $2, 'operational', $3, 'resident', $4, $5, 'res:rt01', 'mobility', 'OPEN', $6)")
        .bind(rec_site_a_id)
        .bind(fix.community_id)
        .bind(fix.op_id)
        .bind(fix.res_rt01)
        .bind(rt01_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let task_id = Uuid::new_v4();
    sqlx::query("INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'EVAC_SUPPORT', 'resident', $3, $4, $5, 'ASSIGNED', $6)")
        .bind(task_id).bind(fix.community_id).bind(res_rt03).bind(fix.op_id)
        .bind(actors["vol_ho_site_a"].1).bind(fix.coord.account_id)
        .execute(&temp.pool).await.unwrap();

    for (kind, id) in [("review_case", rec_site_a_id), ("task", task_id)] {
        let (status, _) = send_req(
            &app,
            Method::POST,
            "/api/v1/handovers",
            Some(&fix.coord.access_token),
            Some(json!({
                "operation_id": fix.op_id, "site_id": fix.site_a,
                "incoming_actor_id": actors["vol_ho_site_a"].0,
                "pending_manifest": [{"kind": kind, "id": id}]
            })),
        )
        .await;
        assert_eq!(
            status,
            StatusCode::FORBIDDEN,
            "kind and site must both match: {kind}"
        );
    }

    sqlx::query("UPDATE tasks SET resident_id = $2 WHERE id = $1")
        .bind(task_id)
        .bind(fix.res_rt01)
        .execute(&temp.pool)
        .await
        .unwrap();
    let (recipient, recipient_membership) = actors["vol_ho_site_a"];
    let help_id = Uuid::new_v4();
    sqlx::query("INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'transport', 'OPEN', $5, $6)")
        .bind(help_id).bind(fix.community_id).bind(fix.res_rt01).bind(fix.op_id)
        .bind(fix.coord.account_id).bind(Uuid::new_v4()).execute(&temp.pool).await.unwrap();
    sqlx::query("UPDATE tasks SET kind = 'ASSISTANCE', request_id = $2 WHERE id = $1")
        .bind(task_id)
        .bind(help_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // A household row does not establish the particular resident's site.
    let sibling = Uuid::new_v4();
    let hh: Uuid = sqlx::query_scalar("SELECT household_id FROM residents WHERE id = $1")
        .bind(fix.res_rt01)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band) VALUES ($1, $2, $3, 'Anggota tanpa penempatan', 'ADULT')")
        .bind(sibling).bind(fix.community_id).bind(hh).execute(&temp.pool).await.unwrap();
    sqlx::query("UPDATE help_requests SET resident_id = $2, household_id = $3 WHERE id = $1")
        .bind(help_id)
        .bind(sibling)
        .bind(hh)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("UPDATE tasks SET resident_id = $2, household_id = $3 WHERE id = $1")
        .bind(task_id)
        .bind(sibling)
        .bind(hh)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (kind, id) in [("help_request", help_id), ("task", task_id)] {
        let (status, body) = send_req(
            &app,
            Method::POST,
            "/api/v1/handovers",
            Some(&fix.coord.access_token),
            Some(json!({
                "operation_id": fix.op_id, "site_id": fix.site_a,
                "incoming_actor_id": recipient,
                "pending_manifest": [{"kind": kind, "id": id}]
            })),
        )
        .await;
        assert_eq!(status, StatusCode::FORBIDDEN, "{kind}: {body}");
    }
    sqlx::query("UPDATE help_requests SET resident_id = $2 WHERE id = $1")
        .bind(help_id)
        .bind(fix.res_rt01)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("UPDATE tasks SET resident_id = $2 WHERE id = $1")
        .bind(task_id)
        .bind(fix.res_rt01)
        .execute(&temp.pool)
        .await
        .unwrap();

    let followup_id = Uuid::new_v4();
    let cycle: Uuid = sqlx::query_scalar(
        "SELECT id FROM info_cycles WHERE community_id = $1 AND mode = 'operational' LIMIT 1",
    )
    .bind(fix.community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    sqlx::query("UPDATE tasks SET cycle_id = $2 WHERE id = $1")
        .bind(task_id)
        .bind(cycle)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO followup_cases (id, community_id, mode, context_id, subject_kind, subject_id, reason_kind, pic_membership_id, task_id) VALUES ($1, $2, 'operational', $3, 'resident', $4, 'unmet_need', $5, $6)")
        .bind(followup_id).bind(fix.community_id).bind(cycle).bind(fix.res_rt01)
        .bind(recipient_membership).bind(task_id).execute(&temp.pool).await.unwrap();

    let visitor_id = Uuid::new_v4();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at) VALUES ($1, $2, $3, $4, 'Tamu', 'manifest-visitor', $5, NOW())")
        .bind(visitor_id).bind(fix.community_id).bind(fix.op_id).bind(fix.site_a)
        .bind(fix.coord.account_id).execute(&temp.pool).await.unwrap();

    let manifest = json!([
        {"kind":"site", "id":fix.site_a, "note":"Posko"},
        {"kind":"task", "id":task_id, "note":"Tugas"},
        {"kind":"help_request", "id":help_id},
        {"kind":"followup_case", "id":followup_id},
        {"kind":"visitor", "id":visitor_id},
        {"kind":"recovery_case", "id":rec_site_a_id}
    ]);
    let (status, created) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(json!({
            "operation_id": fix.op_id, "site_id": fix.site_a,
            "incoming_actor_id": recipient,
            "pending_manifest": manifest
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{created}");
    let handover = &created["data"]["id"];
    for active in [true, false] {
        if !active {
            sqlx::query("UPDATE tasks SET assignee_membership_id = $2 WHERE id = $1")
                .bind(task_id)
                .bind(actors["vol_ho_task_only"].1)
                .execute(&temp.pool)
                .await
                .unwrap();
        }
        for path in [
            "/api/v1/handovers",
            "/api/v1/sync/pull?mode=operational&limit=100",
        ] {
            let (status, result) = send_req(
                &app,
                Method::GET,
                path,
                Some(&devs["vol_ho_site_a"].access_token),
                None,
            )
            .await;
            assert_eq!(status, StatusCode::OK);
            let dto = if path.contains("/sync/") {
                &result["data"]["items"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|i| i["entity_id"] == *handover)
                    .unwrap()["entity"]
            } else {
                result["data"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|i| i["id"] == *handover)
                    .unwrap()
            };
            let expected = if active {
                manifest.clone()
            } else {
                json!([manifest[0], manifest[3], manifest[4], manifest[5]])
            };
            assert_eq!(dto["pending_manifest"], expected, "{path}");
        }
    }
    let (status, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/handovers/{}/ack", handover.as_str().unwrap()),
        Some(&devs["vol_ho_site_a"].access_token),
        Some(json!({})),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&devs["vol_ho_site_a"].access_token),
        Some(json!({
            "operation_id": fix.op_id, "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [{"kind": "task", "id": task_id}]
        })),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN, "sender lost task access");

    let ho_id = Uuid::parse_str(handover.as_str().unwrap()).unwrap();
    let signed_ack = devs["vol_ho_site_a"].sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "HANDOVER_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "handover",
        "subject_id": ho_id,
        "occurred_at": utc_now_str(),
        "payload": {"handover_id": ho_id, "ack_code": "ACKNOWLEDGED"}
    }));
    let (status, ack) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&devs["vol_ho_site_a"].access_token),
        Some(json!({"events": [signed_ack]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{ack}");
    assert_eq!(ack["data"]["receipts"][0]["result"], "rejected", "{ack}");
    assert_eq!(ack["data"]["receipts"][0]["code"], "FORBIDDEN");
    let stored_status: String = sqlx::query_scalar("SELECT status FROM handovers WHERE id = $1")
        .bind(ho_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(stored_status, "PENDING");

    let (reviewer, reviewer_membership) = actors["rt_ho_review"];
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_sites', $4, $5, $6)")
        .bind(Uuid::new_v4()).bind(fix.community_id).bind(reviewer_membership)
        .bind(fix.site_a).bind(fix.op_id).bind(fix.coord.account_id)
        .execute(&temp.pool).await.unwrap();
    let review_id = Uuid::new_v4();
    sqlx::query("INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, assigned_reviewer_id) VALUES ($1, $2, 'operational', 'whereabouts_conflict', 'resident', $3, $4)")
        .bind(review_id).bind(fix.community_id).bind(fix.res_rt01).bind(reviewer)
        .execute(&temp.pool).await.unwrap();
    let review_request = json!({
        "operation_id": fix.op_id, "site_id": fix.site_a,
        "incoming_actor_id": reviewer,
        "pending_manifest": [{"kind": "review_case", "id": review_id}],
        "unresolved_case_ids": [review_id]
    });
    let (status, _) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(review_request.clone()),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::FORBIDDEN,
        "subject alone does not prove the operation or site"
    );
    sqlx::query("INSERT INTO review_evidence (review_id, evidence_kind, evidence_id) SELECT $1, 'observation', arrival_observation_id FROM shelter_stays WHERE community_id = $2 AND operation_id = $3 AND resident_id = $4 AND site_id = $5")
        .bind(review_id).bind(fix.community_id).bind(fix.op_id).bind(fix.res_rt01).bind(fix.site_a)
        .execute(&temp.pool).await.unwrap();
    let (status, result) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&fix.coord.access_token),
        Some(review_request),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "{result}");

    let (st, ho_valid) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&devs["vol_ho_site_a"].access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": [{"kind": "site", "id": fix.site_a, "note": "Logistik Posko A"}],
            "unresolved_case_ids": [rec_site_a_id]
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "valid Site A handover: {ho_valid}");

    // Revoke outgoing sender's grant -> list_handovers redacts pending_manifest & unresolved_case_ids
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/grants/{site_a_grant_id}/revoke"),
        Some(&fix.coord.access_token),
        Some(json!({ "reason": "Selesai shift" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let vol_site_a_after = login_and_provision(&app, "vol_ho_site_a", pw, 236).await;
    let (st, list_after_revoke) = send_req(
        &app,
        Method::GET,
        "/api/v1/handovers",
        Some(&vol_site_a_after.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let ho_items = list_after_revoke["data"].as_array().unwrap();
    assert_eq!(
        ho_items.len(),
        2,
        "both directions remain visible as history"
    );
    for id in [handover, &ho_valid["data"]["id"]] {
        let history = ho_items.iter().find(|row| row["id"] == *id).unwrap();
        assert_eq!(history["pending_manifest"], json!([]));
        assert_eq!(history["unresolved_case_ids"], json!([]));
    }

    // Test 8: Assigned volunteer (no grant!) receives `recovery_case` via incremental `/api/v1/sync/pull`
    let (st, assignee_boot) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(&devs["vol_ho_rec_assignee"].access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let assignee_cursor = assignee_boot["data"]["cursor"].as_str().unwrap();

    let (st, assigned_res) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{rec_rt03_id}/actions"),
        Some(&fix.coord.access_token),
        Some(json!({
            "expected_version": 1,
            "action": "ASSIGN",
            "assignee_membership_id": actors["vol_ho_rec_assignee"].1,
            "reason": "Tugaskan ke relawan assignee tanpa grant"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "assign recovery_case: {assigned_res}");

    let (st, assignee_pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={assignee_cursor}"),
        Some(&devs["vol_ho_rec_assignee"].access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "assignee sync pull: {assignee_pull}");
    let pull_items = assignee_pull["data"]["items"].as_array().unwrap();
    assert!(
        pull_items.iter().any(|it| {
            it["entity_kind"] == "recovery_case"
                && it["entity_id"] == rec_rt03_id.to_string()
                && !it["entity"].is_null()
        }),
        "assigned volunteer without grant must receive recovery_case delta via sync/pull: {assignee_pull}"
    );

    temp.cleanup().await;
}

/// WBS 3.11.2: Paper transcription (`transcribe_paper` + `POST /api/v1/paper-transcriptions` +
/// `NEED_OBSERVED` `paper_transcribed` -> immutable `paper_transcriptions` + `review_cases` ->
/// coordinator review):
/// - Residents and volunteers lacking a matching active area/operation grant are rejected.
/// - The supplied operation must match the community and mode.
/// - Drill transcriptions and their reviews leave operational needs untouched.
/// - Neither volunteer nor coordinator can self-verify a `paper_transcribed` observation.
/// - Existing `verified` `resident_needs` (and newer `observed_at`) are NEVER overwritten by
///   newer or older paper transcriptions before explicit coordinator review.
/// - Duplicate `NEED_OBSERVED` `event_id` is idempotent (single provenance + review case).
/// - Resolving with `reject` leaves `resident_needs` untouched; resolving with `accept_selected`
///   promotes to `verified` with `reviewed_by`/`reviewed_at`; RT03 cannot resolve RT01 case.
#[tokio::test]
async fn paper_transcription_enforces_grant_scope_non_verification_and_review_audit() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let rt01_id: Uuid =
        sqlx::query_scalar("SELECT id FROM areas WHERE community_id = $1 AND label = 'RT 01'")
            .bind(fix.community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    let rt03_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res_rt03 = Uuid::new_v4();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 03 Paper', TRUE)")
        .bind(rt03_id)
        .bind(fix.community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT03-P-001', TRUE)")
        .bind(hh03_id)
        .bind(fix.community_id)
        .bind(rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT03 Paper', 'ADULT', TRUE)")
        .bind(res_rt03)
        .bind(fix.community_id)
        .bind(hh03_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut actors = std::collections::HashMap::new();
    for (uname, role, area) in [
        ("vol_paper_rt01", "volunteer", Some(rt01_id)),
        ("vol_site_paper", "volunteer", Some(rt01_id)),
        ("vol_no_grant", "volunteer", Some(rt01_id)),
        ("vol_revoked", "volunteer", Some(rt01_id)),
        ("rt01_paper_coord", "coordinator", Some(rt01_id)),
        ("rt03_paper_coord", "coordinator", Some(rt03_id)),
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
        actors.insert(uname, (acc, mem));
    }

    // Active `transcribe_paper` grant in RT01 (operational only) for vol_paper_rt01
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, granted_by) VALUES ($1, $2, $3, 'operational', 'transcribe_paper', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(actors["vol_paper_rt01"].1)
        .bind(rt01_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Revoked grant for vol_revoked
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, revoked_at, granted_by) VALUES ($1, $2, $3, 'operational', 'transcribe_paper', $4, NOW(), $5)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(actors["vol_revoked"].1)
        .bind(rt01_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, site_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'transcribe_paper', $4, $5, $6, $7)")
        .bind(Uuid::new_v4())
        .bind(fix.community_id)
        .bind(actors["vol_site_paper"].1)
        .bind(rt01_id)
        .bind(fix.site_a)
        .bind(fix.op_id)
        .bind(fix.coord.account_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let other_community_id = Uuid::new_v4();
    let other_operation_id = Uuid::new_v4();
    sqlx::query("INSERT INTO communities (id, label) VALUES ($1, 'Komunitas Uji Paper Lain')")
        .bind(other_community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query(
        r#"
        INSERT INTO operations (
            id, community_id, mode, volcano_id, authority_ref, authority_source,
            authority_issued_at, created_by
        )
        SELECT $1, $2, mode, volcano_id, authority_ref, authority_source,
               authority_issued_at, created_by
        FROM operations WHERE community_id = $3 AND id = $4
        "#,
    )
    .bind(other_operation_id)
    .bind(other_community_id)
    .bind(fix.community_id)
    .bind(fix.op_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let vol_paper = login_and_provision(&app, "vol_paper_rt01", pw, 241).await;
    let vol_site_paper = login_and_provision(&app, "vol_site_paper", pw, 246).await;
    let vol_no_grant = login_and_provision(&app, "vol_no_grant", pw, 244).await;
    let vol_revoked = login_and_provision(&app, "vol_revoked", pw, 245).await;
    let rt01_coord = login_and_provision(&app, "rt01_paper_coord", pw, 242).await;
    let rt03_coord = login_and_provision(&app, "rt03_paper_coord", pw, 243).await;

    let now_s = utc_now_str();
    let older_s = now_s.clone();

    // 1. No-grant, revoked-grant, drill-mode, and resident rejections on POST /api/v1/paper-transcriptions
    for (label, token, mode_val, subject_val, state_val) in [
        (
            "resident",
            &fix.resident.access_token,
            "operational",
            fix.res_rt01,
            "reported",
        ),
        (
            "no_grant",
            &vol_no_grant.access_token,
            "operational",
            fix.res_rt01,
            "reported",
        ),
        (
            "revoked_grant",
            &vol_revoked.access_token,
            "operational",
            fix.res_rt01,
            "reported",
        ),
        (
            "site_scoped_grant",
            &vol_site_paper.access_token,
            "operational",
            fix.res_rt01,
            "reported",
        ),
        (
            "cross_rt",
            &vol_paper.access_token,
            "operational",
            res_rt03,
            "reported",
        ),
        (
            "drill_mode",
            &vol_paper.access_token,
            "drill",
            fix.res_rt01,
            "reported",
        ),
        (
            "vol_self_verify",
            &vol_paper.access_token,
            "operational",
            fix.res_rt01,
            "verified",
        ),
        (
            "coord_self_verify",
            &rt01_coord.access_token,
            "operational",
            fix.res_rt01,
            "verified",
        ),
    ] {
        let (st, _) = send_req(
            &app,
            Method::POST,
            "/api/v1/paper-transcriptions",
            Some(token),
            Some(json!({
                "mode": mode_val,
                "subject_id": subject_val,
                "operation_id": fix.op_id,
                "need_code": "escort",
                "observed_state": state_val,
                "original_observer_label": "Relawan Posko RT01",
                "observed_at": now_s
            })),
        )
        .await;
        assert_eq!(st, StatusCode::FORBIDDEN, "expected 403 for case {label}");
    }

    for operation_id in [other_operation_id, fix.drill_op_id, Uuid::new_v4()] {
        let (status, _) = send_req(
            &app,
            Method::POST,
            "/api/v1/paper-transcriptions",
            Some(&rt01_coord.access_token),
            Some(json!({
                "mode": "operational",
                "subject_id": fix.res_rt01,
                "operation_id": operation_id,
                "need_code": "escort",
                "observed_state": "reported",
                "original_observer_label": "Kertas Posko RT01",
                "observed_at": now_s
            })),
        )
        .await;
        assert_eq!(status, StatusCode::NOT_FOUND);
    }
    let transcription_count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM paper_transcriptions")
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(transcription_count, 0);

    // 2. Existing verified resident need MUST NOT be overwritten by newer or older paper transcription
    let verified_need_id = Uuid::new_v4();
    sqlx::query(
        r#"
        INSERT INTO resident_needs (
            id, community_id, resident_id, need_code, source_method, state,
            observed_at, reviewed_by, reviewed_at, version
        )
        VALUES ($1, $2, $3, 'mobility_support', 'staff_verified', 'verified', NOW() + INTERVAL '1 hour', $4, NOW(), 5)
        "#,
    )
    .bind(verified_need_id)
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .bind(fix.coord.account_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let paper_older_ev = vol_paper.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": older_s,
        "payload": {
            "need_code": "mobility_support",
            "observed_state": "reported",
            "source_method": "paper_transcribed"
        }
    }));
    let dup_event_id = Uuid::new_v4();
    let paper_newer_ev = vol_paper.sign_event(json!({
        "schema_version": 2,
        "event_id": dup_event_id,
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "need_code": "mobility_support",
            "observed_state": "reported",
            "source_method": "paper_transcribed"
        }
    }));
    let (st, sync_res) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&vol_paper.access_token),
        Some(json!({ "events": [paper_older_ev, paper_newer_ev, paper_newer_ev] })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "sync paper: {sync_res}");
    assert_eq!(sync_res["data"]["receipts"][0]["result"], "accepted");
    assert_eq!(sync_res["data"]["receipts"][1]["result"], "accepted");
    assert_eq!(sync_res["data"]["receipts"][2]["duplicate"], true);

    let (kept_state, kept_source, kept_ver, kept_rev): (String, String, i64, Option<Uuid>) =
        sqlx::query_as(
            "SELECT state, source_method, version, reviewed_by FROM resident_needs WHERE id = $1",
        )
        .bind(verified_need_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(kept_state, "verified");
    assert_eq!(kept_source, "staff_verified");
    assert_eq!(kept_ver, 5);
    assert_eq!(kept_rev, Some(fix.coord.account_id));

    let dup_tx_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM paper_transcriptions WHERE community_id = $1 AND source_event_id = $2",
    )
    .bind(fix.community_id)
    .bind(dup_event_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(dup_tx_count, 1, "duplicate event_id must be idempotent");

    // 3. End-to-end POST /api/v1/paper-transcriptions -> review_cases -> reject & accept resolution
    let (st, created_reject) = send_req(
        &app,
        Method::POST,
        "/api/v1/paper-transcriptions",
        Some(&vol_paper.access_token),
        Some(json!({
            "mode": "operational",
            "subject_id": fix.res_rt01,
            "operation_id": fix.op_id,
            "need_code": "escort",
            "observed_state": "reported",
            "original_observer_label": "Kertas Posko RT01 #1",
            "observed_at": now_s
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::CREATED,
        "create reject case: {created_reject}"
    );
    let reject_rev_id = created_reject["data"]["review_case_id"].as_str().unwrap();
    let reject_tx_id = created_reject["data"]["transcription_id"].as_str().unwrap();

    // Unreviewed need is `reported` with `reviewed_by = NULL`
    let (escort_state, escort_rev): (String, Option<Uuid>) = sqlx::query_as(
        "SELECT state, reviewed_by FROM resident_needs WHERE community_id = $1 AND resident_id = $2 AND need_code = 'escort'",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(escort_state, "reported");
    assert!(escort_rev.is_none());

    // RT03 coordinator cannot see or resolve RT01's review case
    let (st, rt03_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/reviews?mode=operational&kind=paper_transcription",
        Some(&rt03_coord.access_token),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert!(rt03_list["data"].as_array().unwrap().is_empty());

    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{reject_rev_id}/resolve"),
        Some(&rt03_coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Coba lintas RT",
            "selected_evidence_id": reject_tx_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // RT01 coordinator rejects -> `resident_needs` remains `reported` with `reviewed_by = NULL`
    let (st, rej_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{reject_rev_id}/resolve"),
        Some(&rt01_coord.access_token),
        Some(json!({
            "disposition": "reject",
            "reason": "Tulisan kertas tidak terbaca"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "reject paper: {rej_ok}");
    assert_eq!(rej_ok["data"]["status"], "RESOLVED");
    let rejected_scope: (Option<Uuid>, Option<Uuid>) = sqlx::query_as(
        "SELECT scope_area_id, scope_operation_id FROM changes WHERE community_id = $1 AND mode = 'operational' AND entity_kind = 'review_case' AND entity_id = $2 AND entity_version = 2",
    )
    .bind(fix.community_id)
    .bind(Uuid::parse_str(reject_rev_id).unwrap())
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(rejected_scope, (Some(rt01_id), Some(fix.op_id)));

    let (still_state, still_rev): (String, Option<Uuid>) = sqlx::query_as(
        "SELECT state, reviewed_by FROM resident_needs WHERE community_id = $1 AND resident_id = $2 AND need_code = 'escort'",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(still_state, "reported");
    assert!(still_rev.is_none());

    // New transcription accepted -> promotes `escort` to `verified` with `reviewed_by = rt01_coord`
    let (st, created_accept) = send_req(
        &app,
        Method::POST,
        "/api/v1/paper-transcriptions",
        Some(&vol_paper.access_token),
        Some(json!({
            "mode": "operational",
            "subject_id": fix.res_rt01,
            "need_code": "escort",
            "observed_state": "reported",
            "original_observer_label": "Kertas Posko RT01 #2",
            "observed_at": now_s
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let accept_rev_id = created_accept["data"]["review_case_id"].as_str().unwrap();
    let accept_tx_id = created_accept["data"]["transcription_id"].as_str().unwrap();

    let (status, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{accept_rev_id}/resolve"),
        Some(&rt01_coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Form kertas RT01 cocok dengan arsip posko",
            "selected_evidence_id": accept_tx_id,
            "operation_id": fix.drill_op_id
        })),
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);

    let (st, rev_ok) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{accept_rev_id}/resolve"),
        Some(&rt01_coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Form kertas RT01 cocok dengan arsip posko",
            "selected_evidence_id": accept_tx_id
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "accept paper: {rev_ok}");
    assert_eq!(rev_ok["data"]["status"], "RESOLVED");

    let (final_state, final_rev): (String, Option<Uuid>) = sqlx::query_as(
        "SELECT state, reviewed_by FROM resident_needs WHERE community_id = $1 AND resident_id = $2 AND need_code = 'escort'",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(final_state, "verified");
    assert_eq!(final_rev, Some(rt01_coord.account_id));

    let (status, drill_paper) = send_req(
        &app,
        Method::POST,
        "/api/v1/paper-transcriptions",
        Some(&rt01_coord.access_token),
        Some(json!({
            "mode": "drill",
            "subject_id": fix.res_rt01,
            "operation_id": fix.drill_op_id,
            "need_code": "transport",
            "observed_state": "unknown",
            "original_observer_label": "Kertas Latihan RT01",
            "observed_at": now_s
        })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED, "create drill: {drill_paper}");

    let drill_review_id = drill_paper["data"]["review_case_id"].as_str().unwrap();
    let drill_transcription_id = drill_paper["data"]["transcription_id"].as_str().unwrap();
    let (status, drill_review) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/reviews/{drill_review_id}/resolve"),
        Some(&rt01_coord.access_token),
        Some(json!({
            "disposition": "accept_selected",
            "reason": "Form latihan RT01 cocok dengan arsip posko",
            "selected_evidence_id": drill_transcription_id
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "review drill: {drill_review}");
    assert_eq!(drill_review["data"]["mode"], "drill");

    let mismatched_operation = rt01_coord.sign_event(json!({
        "schema_version": 2,
        "event_id": Uuid::new_v4(),
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "operational",
        "operation_id": fix.drill_op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "need_code": "transport",
            "observed_state": "reported",
            "source_method": "paper_transcribed"
        }
    }));
    let (status, mismatched) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&rt01_coord.access_token),
        Some(json!({"events": [mismatched_operation]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(mismatched["data"]["receipts"][0]["result"], "rejected");
    assert_eq!(
        mismatched["data"]["receipts"][0]["code"],
        "OPERATION_NOT_FOUND"
    );

    let signed_drill_id = Uuid::new_v4();
    let signed_drill = rt01_coord.sign_event(json!({
        "schema_version": 2,
        "event_id": signed_drill_id,
        "type": "NEED_OBSERVED",
        "community_id": fix.community_id,
        "mode": "drill",
        "operation_id": fix.drill_op_id,
        "subject_kind": "resident",
        "subject_id": fix.res_rt01,
        "occurred_at": now_s,
        "payload": {
            "need_code": "transport",
            "observed_state": "unknown",
            "source_method": "paper_transcribed"
        }
    }));
    let (status, signed_result) = send_req(
        &app,
        Method::POST,
        "/api/v1/sync/events",
        Some(&rt01_coord.access_token),
        Some(json!({"events": [signed_drill]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(signed_result["data"]["receipts"][0]["result"], "accepted");
    let mode: String =
        sqlx::query_scalar("SELECT mode FROM paper_transcriptions WHERE source_event_id = $1")
            .bind(signed_drill_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert_eq!(mode, "drill");

    let drill_need_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM resident_needs WHERE community_id = $1 AND resident_id = $2 AND need_code = 'transport'",
    )
    .bind(fix.community_id)
    .bind(fix.res_rt01)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(
        drill_need_count, 0,
        "drill must not update operational needs"
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn rt_coordinator_cannot_handover_to_desa_coordinator() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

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
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'rt01_ho_ceiling', $2, FALSE)",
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
    let rt01_dev = login_and_provision(&app, "rt01_ho_ceiling", pw, 241).await;

    // Ensure fix.op_id targets only RT01 so RT01 coordinator has genuine authority;
    // the request must still be rejected specifically by the RT -> Desa role ceiling.
    sqlx::query(
        "DELETE FROM operation_targets WHERE community_id = $1 AND operation_id = $2 AND area_id_snapshot <> $3",
    )
    .bind(fix.community_id)
    .bind(fix.op_id)
    .bind(rt01_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, body) = send_req(
        &app,
        Method::POST,
        "/api/v1/handovers",
        Some(&rt01_dev.access_token),
        Some(json!({
            "operation_id": fix.op_id,
            "site_id": fix.site_a,
            "incoming_actor_id": fix.coord.account_id,
            "pending_manifest": []
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "RT coordinator must not create handover to Desa coordinator: {body}"
    );
    assert!(
        body["error"]["message"]
            .as_str()
            .unwrap_or("")
            .contains("Koordinator Desa"),
        "expected explicit RT->Desa ceiling message: {body}"
    );

    temp.cleanup().await;
}

#[tokio::test]
async fn list_accounts_enforces_role_and_area_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);
    let fix = seed_m3_fixture(&temp.pool, &app).await;

    let (st_desa, desa_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/accounts",
        Some(&fix.coord.access_token),
        None,
    )
    .await;
    assert_eq!(st_desa, StatusCode::OK, "desa list accounts: {desa_body}");
    let desa_rows = desa_body["data"].as_array().expect("accounts array");
    assert!(
        desa_rows.iter().any(|r| r["username"] == "vol_m3"),
        "desa coordinator should see registered volunteer account: {desa_body}"
    );

    let (st_vol, vol_body) = send_req(
        &app,
        Method::GET,
        "/api/v1/accounts",
        Some(&fix.volunteer.access_token),
        None,
    )
    .await;
    assert_eq!(st_vol, StatusCode::OK, "volunteer list staff: {vol_body}");
    let vol_rows = vol_body["data"].as_array().expect("staff array");
    assert!(
        vol_rows.iter().all(|r| r["role"] != "resident"),
        "volunteer account listing must exclude resident accounts: {vol_body}"
    );

    let (st_res, _) = send_req(
        &app,
        Method::GET,
        "/api/v1/accounts",
        Some(&fix.resident.access_token),
        None,
    )
    .await;
    assert_eq!(st_res, StatusCode::FORBIDDEN);

    temp.cleanup().await;
}
