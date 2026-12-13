use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header::AUTHORIZATION, Method, Request, StatusCode},
    Router,
};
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

#[tokio::test]
async fn t43_t44_t45_recovery_carryover_phase_cas_and_evaluation_suppression() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res1 = Uuid::new_v4();
    let res2 = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Pemulihan', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)")
            .bind(aid)
            .bind(community_id)
            .bind(label)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-rec-01', 'fixture', 'Gunung Simulasi')")
        .bind(volcano_id)
        .execute(&temp.pool)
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
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (rid, hid, name) in [
        (res1, hh01_id, "Warga Rahasia Satu"),
        (res2, hh03_id, "Warga Rahasia Dua"),
    ] {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ELDERLY', TRUE)")
            .bind(rid)
            .bind(community_id)
            .bind(hid)
            .bind(name)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO resident_needs (id, community_id, resident_id, need_code, source_method, state, observed_at) VALUES ($1, $2, $3, 'mobility_support', 'staff_verified', 'verified', NOW())")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(res1)
        .execute(&temp.pool)
        .await
        .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut tokens = Vec::new();
    let mut vol_mem_id = Uuid::nil();
    let mut coord_acc_id = Uuid::nil();
    for (uname, role, area, hh) in [
        ("desa_rec", "coordinator", None, None),
        ("vol_rec", "volunteer", Some(rt01_id), None),
        ("warga_rec", "resident", Some(rt01_id), Some(hh01_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        if uname == "vol_rec" {
            vol_mem_id = mem_id;
        } else if uname == "desa_rec" {
            coord_acc_id = acc_id;
        }
        sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)")
            .bind(acc_id)
            .bind(uname)
            .bind(&pw_hash)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)")
            .bind(mem_id)
            .bind(acc_id)
            .bind(community_id)
            .bind(role)
            .bind(area)
            .bind(hh)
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
        tokens.push(login["data"]["access_token"].as_str().unwrap().to_string());
    }
    let coord_tok = &tokens[0];
    let vol_tok = &tokens[1];
    let res_tok = &tokens[2];

    // 1. Default lifecycle phase is PREPAREDNESS (never auto-switched)
    let (st, phase0) = send_req(
        &app,
        Method::GET,
        "/api/v1/lifecycle/phase",
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(phase0["data"]["phase"], "PREPAREDNESS");
    assert_eq!(phase0["data"]["manual_authority_only"], true);

    // Create & open operation
    let (_, op_created) = send_req(
        &app,
        Method::POST,
        "/api/v1/operations",
        Some(coord_tok),
        Some(json!({
            "mode": "operational",
            "volcano_id": volcano_id,
            "authority_ref": "SK-OPS-1",
            "authority_source": "BPBD",
            "authority_issued_at": "2026-12-11T10:00:00Z",
            "target_person_ids": [res1, res2]
        })),
    )
    .await;
    let op_id = Uuid::parse_str(op_created["data"]["id"].as_str().unwrap()).unwrap();
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/open"),
        Some(coord_tok),
        Some(json!({ "expected_version": 1, "reason": "Mulai tanggap darurat" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // Operation open does NOT automatically flip phase; explicit coordinator authority transition works
    let (st, phase1) = send_req(
        &app,
        Method::POST,
        "/api/v1/lifecycle/phase",
        Some(coord_tok),
        Some(json!({
            "mode": "operational",
            "expected_version": 0,
            "phase": "RESPONSE",
            "authority_ref": "SK-RESP-01",
            "authority_source": "BPBD",
            "authority_issued_at": "2026-12-11T10:01:00Z",
            "operation_id": op_id,
            "reason": "Penetapan fase respons resmi"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "phase1: {phase1}");
    assert_eq!(phase1["data"]["phase"], "RESPONSE");
    assert_eq!(phase1["data"]["version"], 1);

    // Volunteer/resident forbidden from transitioning phase (403)
    for tok in [vol_tok, res_tok] {
        let (st, _) = send_req(
            &app,
            Method::POST,
            "/api/v1/lifecycle/phase",
            Some(tok),
            Some(json!({
                "mode": "operational",
                "expected_version": 1,
                "phase": "RECOVERY",
                "authority_ref": "INVALID",
                "authority_source": "UNAUTHORIZED",
                "authority_issued_at": "2026-12-11T10:02:00Z",
                "reason": "Coba ubah fase"
            })),
        )
        .await;
        assert_eq!(st, StatusCode::FORBIDDEN);
    }

    // 2. Seed unresolved OPEN help request on op_id BEFORE closing op_id
    let help_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, $5, 'mobility', 'OPEN', $6, $7)",
    )
    .bind(help_id)
    .bind(community_id)
    .bind(hh01_id)
    .bind(res1)
    .bind(op_id)
    .bind(coord_acc_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    // Close operation -> leaves help_request OPEN, preserves RESPONSE phase until explicit transition,
    // AND carries over unresolved help_request into recovery_cases!
    let (st, closed) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/close"),
        Some(coord_tok),
        Some(json!({
            "expected_version": 2,
            "reason": "Fase tanggap darurat ditutup, lanjut pemulihan"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(closed["data"]["status"], "CLOSED");
    assert_eq!(closed["data"]["preserved_open_help_requests"], 1);

    let help_status: String = sqlx::query_scalar("SELECT status FROM help_requests WHERE id = $1")
        .bind(help_id)
        .fetch_one(&temp.pool)
        .await
        .unwrap();
    assert_eq!(
        help_status, "OPEN",
        "closing op must never auto-resolve help"
    );

    let (_, phase_still_resp) = send_req(
        &app,
        Method::GET,
        "/api/v1/lifecycle/phase",
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(phase_still_resp["data"]["phase"], "RESPONSE");

    // Coordinator explicitly moves phase to RECOVERY with authority ref
    let (st, phase2) = send_req(
        &app,
        Method::POST,
        "/api/v1/lifecycle/phase",
        Some(coord_tok),
        Some(json!({
            "mode": "operational",
            "expected_version": 1,
            "phase": "RECOVERY",
            "authority_ref": "SK-RECOV-01",
            "authority_source": "BPBD",
            "authority_issued_at": "2026-12-11T10:10:00Z",
            "operation_id": op_id,
            "reason": "Transisi ke fase pemulihan"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(phase2["data"]["phase"], "RECOVERY");

    // 3. Verify carried-over recovery_case exists, contains NO resident PII, and deduplicates replay
    let (st, cases) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases?mode=operational&source_operation_id={op_id}"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "list recovery: {cases}");
    let items = cases["data"]["items"].as_array().unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0]["original_help_id"], help_id.to_string());
    assert_eq!(items[0]["status"], "OPEN");
    assert!(!cases.to_string().contains("Warga Rahasia"));
    let case_id = items[0]["case_id"].as_str().unwrap().to_string();

    // Idempotent duplicate carry-over returns 200 OK same case_id
    let (st, dup_case) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(coord_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "original_help_id": help_id,
            "subject_kind": "resident",
            "subject_id": res1,
            "category": "mobility"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(dup_case["data"]["case_id"], case_id);

    // 4. Case lifecycle actions + CAS + role boundaries (T44)
    let (st, assigned) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(coord_tok),
        Some(json!({
            "expected_version": 1,
            "action": "ASSIGN",
            "assignee_membership_id": vol_mem_id,
            "reason": "Tugaskan relawan RT 01 untuk pendampingan lanjutan"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "assign: {assigned}");
    assert_eq!(assigned["data"]["version"], 2);
    assert!(assigned["data"]["assignee_ref"]
        .as_str()
        .unwrap()
        .starts_with("staff:"));

    // Assigned volunteer can START & SUBMIT_VERIFICATION, but CANNOT RESOLVE (403)
    let (st, started) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(vol_tok),
        Some(json!({
            "expected_version": 2,
            "action": "START",
            "reason": "Kunjungan awal keluarga"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(started["data"]["status"], "IN_PROGRESS");

    let (st, waiting) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(vol_tok),
        Some(json!({
            "expected_version": 3,
            "action": "SUBMIT_VERIFICATION",
            "reason": "Alat bantu mobilitas telah diantar",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(waiting["data"]["status"], "WAITING_VERIFICATION");

    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(vol_tok),
        Some(json!({
            "expected_version": 4,
            "action": "RESOLVE",
            "reason": "Coba tutup sendiri",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Stale version returns 409 VERSION_CONFLICT
    let (st, cas_err) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(coord_tok),
        Some(json!({
            "expected_version": 2,
            "action": "RESOLVE",
            "reason": "Verifikasi koordinator",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CONFLICT);
    assert_eq!(cas_err["error"]["code"], "VERSION_CONFLICT");

    // Coordinator resolves -> reopens -> closes
    let (st, resolved) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(coord_tok),
        Some(json!({
            "expected_version": 4,
            "action": "RESOLVE",
            "reason": "Terverifikasi koordinator dengan berita acara",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(resolved["data"]["status"], "RESOLVED");

    let (st, reopened) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(coord_tok),
        Some(json!({
            "expected_version": 5,
            "action": "REOPEN",
            "reason": "Perlu pengecekan ulang kebutuhan lanjutan"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(reopened["data"]["status"], "OPEN");

    let (st, hist) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{case_id}/history"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(hist["data"].as_array().unwrap().len(), 6);

    // Drill mode recovery cases remain isolated (0 items)
    let (st, drill_cases) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=drill",
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(drill_cases["data"]["items"].as_array().unwrap().len(), 0);

    // 5. Evaluation API & external small-cell suppression (T45)
    let (st, eval_int) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "eval internal: {eval_int}");
    assert_eq!(eval_int["data"]["metrics"]["initial_targets_count"], 2);
    assert_eq!(eval_int["data"]["metrics"]["unmet_needs_open"], 1);
    assert_eq!(eval_int["data"]["metrics"]["help_requests_open"], 1);
    assert_eq!(eval_int["data"]["metrics"]["recovery_cases_open"], 1);
    assert_eq!(eval_int["data"]["small_cell_suppressed"], false);

    // External view suppresses small cells (< 5) to null and hides PII
    let (st, eval_ext) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation?external=true"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "eval external: {eval_ext}");
    assert_eq!(eval_ext["data"]["small_cell_suppressed"], true);
    let cells = eval_ext["data"]["metrics"]["area_breakdown"]
        .as_array()
        .unwrap();
    assert_eq!(cells[0]["suppressed"], true);
    assert!(cells[0]["total_targets"].is_null());
    assert!(!eval_ext.to_string().contains("Warga Rahasia"));

    // Save immutable versioned evaluation snapshot
    let (st, snap) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(coord_tok),
        Some(json!({ "notes": "Evaluasi awal pasca-operasi", "external_suppressed": true })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "snap eval: {snap}");
    assert_eq!(snap["data"]["snapshot_version"], 1);
    let snap_as_of = snap["data"]["as_of"].as_str().unwrap().to_string();

    // Test 10: Mutating source data after snapshot does NOT alter `GET /evaluation` (snapshot stays consistent),
    // while `?live=true` computes fresh metrics with `snapshot_version: null` and `notes: null`.
    let hr_post_snap = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, $5, 'transport', 'OPEN', $6, $7)",
    )
    .bind(hr_post_snap)
    .bind(community_id)
    .bind(hh01_id)
    .bind(res1)
    .bind(op_id)
    .bind(coord_acc_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, eval_after_mutate) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::OK,
        "eval snapshot read: {eval_after_mutate}"
    );
    assert_eq!(eval_after_mutate["data"]["snapshot_version"], 1);
    assert_eq!(eval_after_mutate["data"]["as_of"], snap_as_of);
    assert_eq!(
        eval_after_mutate["data"]["metrics"]["help_requests_open"],
        1
    );
    assert_eq!(
        eval_after_mutate["data"]["notes"],
        "Evaluasi awal pasca-operasi"
    );

    let (st, eval_live) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation?live=true"),
        Some(coord_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "eval live preview: {eval_live}");
    assert!(eval_live["data"]["snapshot_version"].is_null());
    assert!(eval_live["data"]["notes"].is_null());
    assert_eq!(eval_live["data"]["metrics"]["help_requests_open"], 2);

    temp.cleanup().await;
}

#[tokio::test]
async fn recovery_case_history_enforces_rt_area_and_assignee_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let res1_id = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas History Scope', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)")
            .bind(aid)
            .bind(community_id)
            .bind(label)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, 'operational')")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT01-001', TRUE)")
        .bind(hh01_id)
        .bind(community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga RT01', 'ADULT', TRUE)")
        .bind(res1_id)
        .bind(community_id)
        .bind(hh01_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut tokens = Vec::new();
    let mut vol1_mem_id = Uuid::nil();
    let mut desa_acc_id = Uuid::nil();

    for (uname, role, area) in [
        ("desa_hist", "coordinator", None),
        ("rt01_hist", "coordinator", Some(rt01_id)),
        ("rt03_hist", "coordinator", Some(rt03_id)),
        ("vol1_hist", "volunteer", Some(rt01_id)),
        ("vol2_hist", "volunteer", Some(rt03_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        if uname == "vol1_hist" {
            vol1_mem_id = mem_id;
        } else if uname == "desa_hist" {
            desa_acc_id = acc_id;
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
            .bind(community_id)
            .bind(role)
            .bind(area)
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
        tokens.push(login["data"]["access_token"].as_str().unwrap().to_string());
    }

    let desa_tok = &tokens[0];
    let rt01_tok = &tokens[1];
    let rt03_tok = &tokens[2];
    let vol1_tok = &tokens[3];
    let vol2_tok = &tokens[4];

    let volcano_id = Uuid::new_v4();
    let op_id = Uuid::new_v4();
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-hist-01', 'fixture', 'Gunung Hist')")
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-HIST-01', 'BPBD Simulasi', NOW(), 'CLOSED', $4)")
        .bind(op_id)
        .bind(community_id)
        .bind(volcano_id)
        .bind(desa_acc_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Create a recovery case in RT01 and assign it to vol1
    let (st, created) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "original_help_id": null,
            "subject_kind": "resident",
            "subject_id": res1_id,
            "category": "mobility"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "create recovery case: {created}");
    let case_id = created["data"]["case_id"].as_str().unwrap().to_string();

    let (st, assigned) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{case_id}/actions"),
        Some(desa_tok),
        Some(json!({
            "expected_version": 1,
            "action": "ASSIGN",
            "assignee_membership_id": vol1_mem_id,
            "reason": "Tugaskan relawan RT 01"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "assign recovery case: {assigned}");

    // RT03 coordinator cannot read RT01 recovery case history -> 403
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{case_id}/history"),
        Some(rt03_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Out-of-scope volunteer cannot read recovery case history -> 403
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{case_id}/history"),
        Some(vol2_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // RT01 coordinator, assigned volunteer, and desa coordinator can read -> 200
    for tok in [rt01_tok, vol1_tok, desa_tok] {
        let (st, hist) = send_req(
            &app,
            Method::GET,
            &format!("/api/v1/recovery/cases/{case_id}/history"),
            Some(tok),
            None,
        )
        .await;
        assert_eq!(
            st,
            StatusCode::OK,
            "expected 200 for authorized caller: {hist}"
        );
        assert!(!hist["data"].as_array().unwrap().is_empty());
    }

    temp.cleanup().await;
}

#[tokio::test]
async fn recovery_cases_list_isolates_residents_and_carryover_validates_help_relation() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res1_id = Uuid::new_v4();
    let res3_id = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Resident Scope', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query(
            "INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)",
        )
        .bind(aid)
        .bind(community_id)
        .bind(label)
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, 'operational')")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (hid, aid, code) in [
        (hh01_id, rt01_id, "RT01-001"),
        (hh03_id, rt03_id, "RT03-001"),
    ] {
        sqlx::query(
            "INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)",
        )
        .bind(hid)
        .bind(community_id)
        .bind(aid)
        .bind(code)
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    for (rid, hid, name) in [
        (res1_id, hh01_id, "Warga Satu"),
        (res3_id, hh03_id, "Warga Tiga"),
    ] {
        sqlx::query(
            "INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)",
        )
        .bind(rid)
        .bind(community_id)
        .bind(hid)
        .bind(name)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut tokens = Vec::new();
    let mut desa_acc_id = Uuid::nil();
    for (uname, role, area, hh) in [
        ("desa_res_scope", "coordinator", None, None),
        ("vol_no_scope", "volunteer", Some(rt01_id), None),
        ("warga_rt01", "resident", Some(rt01_id), Some(hh01_id)),
    ] {
        let acc_id = Uuid::new_v4();
        let mem_id = Uuid::new_v4();
        if uname == "desa_res_scope" {
            desa_acc_id = acc_id;
        }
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
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, $6, TRUE)",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area)
        .bind(hh)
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
        tokens.push(login["data"]["access_token"].as_str().unwrap().to_string());
    }
    let desa_tok = &tokens[0];
    let vol_tok = &tokens[1];
    let warga_tok = &tokens[2];

    let volcano_id = Uuid::new_v4();
    let op_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-res-01', 'fixture', 'Gunung Res')",
    )
    .bind(volcano_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-RES-01', 'BPBD', NOW(), 'CLOSED', $4)",
    )
    .bind(op_id)
    .bind(community_id)
    .bind(volcano_id)
    .bind(desa_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();

    // Create 1 case for res1 (warga_rt01's household) and 1 case for res3 (other household)
    let (st, c1) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "original_help_id": null,
            "subject_kind": "resident",
            "subject_id": res1_id,
            "category": "mobility"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "c1: {c1}");

    let (st, c3) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "original_help_id": null,
            "subject_kind": "resident",
            "subject_id": res3_id,
            "category": "transport"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "c3: {c3}");

    // Resident is forbidden from staff recovery case list -> 403
    let (st, res_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=operational",
        Some(warga_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN, "warga list: {res_list}");

    // Volunteer without grant/assignment sees 0 cases (no area bypass)
    let (st, vol_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=operational",
        Some(vol_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "vol list: {vol_list}");
    assert_eq!(vol_list["data"]["items"].as_array().unwrap().len(), 0);

    // Carry-over with mismatched help_request (belongs to res3/RT03, not res1/RT01) -> 400
    let hr_rt03 = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'escort', 'OPEN', $5, $6)",
    )
    .bind(hr_rt03)
    .bind(community_id)
    .bind(res3_id)
    .bind(op_id)
    .bind(desa_acc_id)
    .bind(Uuid::new_v4())
    .execute(&temp.pool)
    .await
    .unwrap();

    let (st, bad_carry) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "original_help_id": hr_rt03,
            "subject_kind": "resident",
            "subject_id": res1_id,
            "category": "mobility"
        })),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::UNPROCESSABLE_ENTITY,
        "mismatched carry-over: {bad_carry}"
    );

    // Volunteer with site-scoped grant (no stays at that site) sees 0 recovery cases
    let site_only_id = Uuid::new_v4();
    let vol_site_acc = Uuid::new_v4();
    let vol_site_mem = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Terbatas', 'open', 20, TRUE, 'test')",
    )
    .bind(site_only_id)
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_site_only_rec', $2, FALSE)",
    )
    .bind(vol_site_acc)
    .bind(&pw_hash)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'volunteer', TRUE)",
    )
    .bind(vol_site_mem)
    .bind(vol_site_acc)
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'verify_whereabouts', $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(vol_site_mem)
    .bind(site_only_id)
    .bind(desa_acc_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let (_, vol_site_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "vol_site_only_rec", "password": pw })),
    )
    .await;
    let vol_site_tok = vol_site_login["data"]["access_token"].as_str().unwrap();
    let (st, site_rec_list) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=operational",
        Some(vol_site_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(site_rec_list["data"]["items"].as_array().unwrap().len(), 0);

    // Recovery action rejects free text, prefixed names/slugs, phone numbers, nil/uppercase UUIDs
    let c1_id = c1["data"]["case_id"].as_str().unwrap();
    for bad_ev in [
        "Siti",
        "ev-siti-01",
        "ref-budi-02",
        "ref-siti-aminah",
        "ba-budi-santoso-01",
        "ba-serah-terima-01",
        "081234567890",
        "Budi Santoso",
        "ref-081234567890",
        "doc-081234567890",
        "doc:0812-3456-7890",
        "ref_6281234567890",
        "ev-08123456",
        "00000000-0000-0000-0000-000000000000",
        "550E8400-E29B-41D4-A716-446655440000",
    ] {
        let (st, _) = send_req(
            &app,
            Method::POST,
            &format!("/api/v1/recovery/cases/{c1_id}/actions"),
            Some(desa_tok),
            Some(json!({
                "expected_version": 1,
                "action": "START",
                "reason": "Mulai tindak lanjut",
                "evidence_ref": bad_ev
            })),
        )
        .await;
        assert_eq!(
            st,
            StatusCode::UNPROCESSABLE_ENTITY,
            "expected 422 for bad evidence_ref '{bad_ev}'"
        );
    }

    temp.cleanup().await;
}

#[tokio::test]
async fn recovery_manage_grant_consistency_and_phase_first_write_race() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res1_id = Uuid::new_v4();
    let res3_id = Uuid::new_v4();
    let desa_acc = Uuid::new_v4();
    let desa_mem = Uuid::new_v4();
    let op_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let site_a = Uuid::new_v4();
    let site_b = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Grant Race', TRUE)")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (aid, lbl) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)")
            .bind(aid)
            .bind(community_id)
            .bind(lbl)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (hid, aid, code) in [
        (hh01_id, rt01_id, "RT01-001"),
        (hh03_id, rt03_id, "RT03-001"),
    ] {
        sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)")
            .bind(hid)
            .bind(community_id)
            .bind(aid)
            .bind(code)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (rid, hid, name) in [
        (res1_id, hh01_id, "Warga Satu"),
        (res3_id, hh03_id, "Warga Tiga"),
    ] {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)")
            .bind(rid)
            .bind(community_id)
            .bind(hid)
            .bind(name)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    let pw = "JagaLocalPass#2026!";
    let pw_hash = hash_password_sync(pw).unwrap();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'desa_race', $2, FALSE)")
        .bind(desa_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'coordinator', TRUE)")
        .bind(desa_mem)
        .bind(desa_acc)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-race', 'fixture', 'Gunung Uji')")
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-RACE', 'BPBD', NOW(), 'OPEN', $4)")
        .bind(op_id)
        .bind(community_id)
        .bind(volcano_id)
        .bind(desa_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (sid, lbl) in [(site_a, "Posko A"), (site_b, "Posko B")] {
        sqlx::query("INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', $3, 'open', 20, TRUE, 'test')")
            .bind(sid)
            .bind(community_id)
            .bind(lbl)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    let (_, desa_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "desa_race", "password": pw })),
    )
    .await;
    let desa_tok = desa_login["data"]["access_token"]
        .as_str()
        .unwrap()
        .to_string();

    // 1. Concurrent first-write POST /api/v1/lifecycle/phase when community_phases row does not exist:
    //    exactly one succeeds (v1) and one fails with 409 VERSION_CONFLICT.
    let phase_body_1 = json!({
        "mode": "operational",
        "expected_version": 0,
        "phase": "RESPONSE",
        "authority_ref": "SK-RACE-01",
        "authority_source": "BPBD",
        "authority_issued_at": "2026-12-12T10:00:00Z",
        "operation_id": op_id,
        "reason": "Permintaan pertama"
    });
    let phase_body_2 = json!({
        "mode": "operational",
        "expected_version": 0,
        "phase": "RECOVERY",
        "authority_ref": "SK-RACE-02",
        "authority_source": "BPBD",
        "authority_issued_at": "2026-12-12T10:00:01Z",
        "operation_id": op_id,
        "reason": "Permintaan kedua bersamaan"
    });
    let ((st1, r1), (st2, r2)) = tokio::join!(
        send_req(
            &app,
            Method::POST,
            "/api/v1/lifecycle/phase",
            Some(&desa_tok),
            Some(phase_body_1)
        ),
        send_req(
            &app,
            Method::POST,
            "/api/v1/lifecycle/phase",
            Some(&desa_tok),
            Some(phase_body_2)
        ),
    );
    let ok_count = [st1, st2]
        .into_iter()
        .filter(|&s| s == StatusCode::OK)
        .count();
    let conflict_count = [st1, st2]
        .into_iter()
        .filter(|&s| s == StatusCode::CONFLICT)
        .count();
    assert_eq!(ok_count, 1, "expected 1 winner: ({st1} {r1}), ({st2} {r2})");
    assert_eq!(
        conflict_count, 1,
        "expected 1 conflict: ({st1} {r1}), ({st2} {r2})"
    );
    let db_ver: i64 = sqlx::query_scalar(
        "SELECT version FROM community_phases WHERE community_id = $1 AND mode = 'operational'",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(db_ver, 1);

    // 2. Consistent manage_recovery capability policy across list / history / actions
    let (st, c_rt01) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(&desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "subject_kind": "resident",
            "subject_id": res1_id,
            "category": "mobility"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let c1_id = c_rt01["data"]["case_id"].as_str().unwrap().to_string();

    let (st, c_rt03) = send_req(
        &app,
        Method::POST,
        "/api/v1/recovery/cases",
        Some(&desa_tok),
        Some(json!({
            "mode": "operational",
            "source_operation_id": op_id,
            "subject_kind": "resident",
            "subject_id": res3_id,
            "category": "medical"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);
    let c3_id = c_rt03["data"]["case_id"].as_str().unwrap().to_string();

    // Grant ONLY `manage_recovery` for RT 01 + op_id to a volunteer with NO assignment
    let vol_acc = Uuid::new_v4();
    let vol_mem = Uuid::new_v4();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_manage_rec', $2, FALSE)")
        .bind(vol_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'volunteer', TRUE)")
        .bind(vol_mem)
        .bind(vol_acc)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, area_id, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_recovery', $4, $5, $6)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(vol_mem)
        .bind(rt01_id)
        .bind(op_id)
        .bind(desa_acc)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (_, vol_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "vol_manage_rec", "password": pw })),
    )
    .await;
    let vol_tok = vol_login["data"]["access_token"].as_str().unwrap();

    // List sees ONLY RT 01 case (even without assignment)
    let (st, list_res) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=operational",
        Some(vol_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "list manage_recovery: {list_res}");
    let list_items = list_res["data"]["items"].as_array().unwrap();
    assert_eq!(list_items.len(), 1);
    assert_eq!(list_items[0]["case_id"], c1_id);

    // History succeeds on RT 01 and forbids RT 03
    let (st, h1) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{c1_id}/history"),
        Some(vol_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "history rt01: {h1}");
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{c3_id}/history"),
        Some(vol_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Action succeeds on RT 01 and forbids RT 03
    let (st, act1) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{c1_id}/actions"),
        Some(vol_tok),
        Some(json!({
            "expected_version": 1,
            "action": "RESOLVE",
            "reason": "Selesai oleh pemegang grant manage_recovery",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "action rt01: {act1}");
    assert_eq!(act1["data"]["status"], "RESOLVED");

    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/recovery/cases/{c3_id}/actions"),
        Some(vol_tok),
        Some(json!({
            "expected_version": 1,
            "action": "RESOLVE",
            "reason": "Coba RT 03 di luar scope",
            "evidence_ref": Uuid::new_v4().to_string()
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // Volunteer with site-scoped `manage_recovery` on site_a sees 0 cases before stay at site_a
    let vol_site_acc = Uuid::new_v4();
    let vol_site_mem = Uuid::new_v4();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'vol_rec_site_a', $2, FALSE)")
        .bind(vol_site_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'volunteer', TRUE)")
        .bind(vol_site_mem)
        .bind(vol_site_acc)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, site_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_recovery', $4, $5)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(vol_site_mem)
        .bind(site_a)
        .bind(desa_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    let (_, vol_site_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "vol_rec_site_a", "password": pw })),
    )
    .await;
    let vol_site_tok = vol_site_login["data"]["access_token"].as_str().unwrap();

    let (st, site_list_empty) = send_req(
        &app,
        Method::GET,
        "/api/v1/recovery/cases?mode=operational",
        Some(vol_site_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    assert_eq!(
        site_list_empty["data"]["items"].as_array().unwrap().len(),
        0
    );
    let (st, _) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases/{c1_id}/history"),
        Some(vol_site_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    temp.cleanup().await;
}

/// RT evaluation must stay inside the RT area, and a community-wide lifecycle phase must never be
/// mutable by an operation-scoped `manage_operation` grant.
#[tokio::test]
async fn rt_evaluation_stays_in_area_and_operation_grant_cannot_move_community_phase() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let hh03_id = Uuid::new_v4();
    let res1_id = Uuid::new_v4();
    let res3_id = Uuid::new_v4();
    let op_id = Uuid::new_v4();
    let site_a = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Evaluasi RT', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (aid, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE)")
            .bind(aid)
            .bind(community_id)
            .bind(label)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (hid, aid, code) in [
        (hh01_id, rt01_id, "RT01-001"),
        (hh03_id, rt03_id, "RT03-001"),
    ] {
        sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, $4, TRUE)")
            .bind(hid)
            .bind(community_id)
            .bind(aid)
            .bind(code)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    for (rid, hid, name) in [
        (res1_id, hh01_id, "Warga Eval RT01"),
        (res3_id, hh03_id, "Warga Eval RT03"),
    ] {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)")
            .bind(rid)
            .bind(community_id)
            .bind(hid)
            .bind(name)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-eval-rt', 'fixture', 'Gunung Evaluasi')")
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let mut ids = std::collections::HashMap::new();
    for (uname, role, area) in [
        ("desa_eval", "coordinator", None),
        ("rt01_eval", "coordinator", Some(rt01_id)),
        ("vol_op_eval", "volunteer", None),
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
        sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, area_id, household_id, active) VALUES ($1, $2, $3, $4, $5, NULL, TRUE)")
            .bind(mem_id)
            .bind(acc_id)
            .bind(community_id)
            .bind(role)
            .bind(area)
            .execute(&temp.pool)
            .await
            .unwrap();
        ids.insert(uname, (acc_id, mem_id));
    }

    sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-EVAL-RT', 'BPBD', NOW(), 'OPEN', $4)")
        .bind(op_id)
        .bind(community_id)
        .bind(volcano_id)
        .bind(ids["desa_eval"].0)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (rid, hid, aid) in [(res1_id, hh01_id, rt01_id), (res3_id, hh03_id, rt03_id)] {
        sqlx::query(
            "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE)",
        )
        .bind(community_id)
        .bind(op_id)
        .bind(rid)
        .bind(hid)
        .bind(aid)
        .execute(&temp.pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'UNKNOWN')",
        )
        .bind(community_id)
        .bind(op_id)
        .bind(rid)
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    sqlx::query("INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko Eval', 'open', 30, TRUE, 'test')")
        .bind(site_a)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // One OPEN help request per RT, plus unmatched visitors that carry only a site (no area).
    for (hid, rid, cat) in [
        (hh01_id, res1_id, "mobility"),
        (hh03_id, res3_id, "transport"),
    ] {
        sqlx::query(
            "INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, $5, $6, 'OPEN', $7, $8)",
        )
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(hid)
        .bind(rid)
        .bind(op_id)
        .bind(cat)
        .bind(ids["desa_eval"].0)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    }
    for code in ["eval-vis-1", "eval-vis-2", "eval-vis-3"] {
        sqlx::query(
            "INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu Eval', $5, $6, NOW(), 'UNMATCHED')",
        )
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(op_id)
        .bind(site_a)
        .bind(code)
        .bind(ids["desa_eval"].0)
        .execute(&temp.pool)
        .await
        .unwrap();
    }

    // Operation-wide snapshot with notes authored for the whole operation (via real POST /evaluation).
    let (_, desa_eval_login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "desa_eval", "password": pw })),
    )
    .await;
    let (st, _) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(desa_eval_login["data"]["access_token"].as_str().unwrap()),
        Some(json!({ "notes": "Catatan mencakup RT 01 dan RT 03", "external_suppressed": false })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED);

    let mut tokens = std::collections::HashMap::new();
    for uname in ["desa_eval", "rt01_eval", "vol_op_eval"] {
        let (st, login) = send_req(
            &app,
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "username": uname, "password": pw })),
        )
        .await;
        assert_eq!(st, StatusCode::OK, "login {uname}: {login}");
        tokens.insert(
            uname,
            login["data"]["access_token"].as_str().unwrap().to_string(),
        );
    }

    // 1. Desa coordinator sees the whole operation.
    let (st, eval_desa) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(&tokens["desa_eval"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "desa eval: {eval_desa}");
    assert_eq!(eval_desa["data"]["metrics"]["initial_targets_count"], 2);
    assert_eq!(eval_desa["data"]["metrics"]["help_requests_open"], 2);
    assert_eq!(
        eval_desa["data"]["metrics"]["unlisted_visitors_unmatched"],
        3
    );
    assert_eq!(
        eval_desa["data"]["notes"], "Catatan mencakup RT 01 dan RT 03",
        "desa coordinator keeps operation-wide notes"
    );

    // 2. RT 01 coordinator: metrics, aggregates and notes stay inside RT 01.
    let (st, eval_rt) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_id}/evaluation"),
        Some(&tokens["rt01_eval"]),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt eval: {eval_rt}");
    assert_eq!(
        eval_rt["data"]["metrics"]["initial_targets_count"], 1,
        "only RT 01 targets: {eval_rt}"
    );
    assert_eq!(
        eval_rt["data"]["metrics"]["help_requests_open"], 1,
        "only RT 01 help requests: {eval_rt}"
    );
    assert!(
        eval_rt["data"]["metrics"]["unlisted_visitors_unmatched"].is_null(),
        "visitors have no authoritative area, so an RT view must not report a global count: {eval_rt}"
    );
    assert!(
        eval_rt["data"]["notes"].is_null(),
        "operation-wide snapshot notes must not leak to an RT view: {eval_rt}"
    );
    let cells = eval_rt["data"]["metrics"]["area_breakdown"]
        .as_array()
        .unwrap();
    assert_eq!(cells.len(), 1);
    assert_eq!(cells[0]["area_label"], "RT 01");

    // 3. RT 03 coordinator is out of scope for an operation with no RT 03 target.
    let op_no_rt03 = Uuid::new_v4();
    sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-EVAL-RT2', 'BPBD', NOW(), 'DRAFT', $4)")
        .bind(op_no_rt03)
        .bind(community_id)
        .bind(volcano_id)
        .bind(ids["desa_eval"].0)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE)",
    )
    .bind(community_id)
    .bind(op_no_rt03)
    .bind(res3_id)
    .bind(hh03_id)
    .bind(rt03_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    let (st, out_of_scope) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/operations/{op_no_rt03}/evaluation"),
        Some(&tokens["rt01_eval"]),
        None,
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "operation without an RT 01 target is out of scope: {out_of_scope}"
    );

    // 4. Operation-scoped manage_operation grant must not mutate the community-wide phase.
    sqlx::query(
        "INSERT INTO staff_grants (id, community_id, membership_id, mode, capability, operation_id, granted_by) VALUES ($1, $2, $3, 'operational', 'manage_operation', $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(community_id)
    .bind(ids["vol_op_eval"].1)
    .bind(op_id)
    .bind(ids["desa_eval"].0)
    .execute(&temp.pool)
    .await
    .unwrap();

    let phase_body = json!({
        "mode": "operational",
        "expected_version": 0,
        "phase": "RESPONSE",
        "authority_ref": "SK-VOL-01",
        "authority_source": "BPBD",
        "authority_issued_at": "2026-12-12T10:00:00Z",
        "operation_id": op_id,
        "reason": "Coba ubah fase lewat grant operasi"
    });
    let (st, vol_phase) = send_req(
        &app,
        Method::POST,
        "/api/v1/lifecycle/phase",
        Some(&tokens["vol_op_eval"]),
        Some(phase_body.clone()),
    )
    .await;
    assert_eq!(
        st,
        StatusCode::FORBIDDEN,
        "operation-scoped grant must not move the community phase: {vol_phase}"
    );
    let phase_rows: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM community_phases WHERE community_id = $1")
            .bind(community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert_eq!(phase_rows, 0, "rejected transition must not write a row");

    // Desa coordinator still can.
    let (st, desa_phase) = send_req(
        &app,
        Method::POST,
        "/api/v1/lifecycle/phase",
        Some(&tokens["desa_eval"]),
        Some(phase_body),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "desa phase: {desa_phase}");
    assert_eq!(desa_phase["data"]["phase"], "RESPONSE");

    temp.cleanup().await;
}

/// Regression test 9 + concurrent `create_recovery_case` idempotency:
/// - Closing an operation preserves unresolved requests in its scope and their original statuses.
///   Closing the next operation keeps the original case and history for an unbound request.
/// - Parallel `POST /api/v1/recovery/cases` with identical `original_help_id` both return success
///   pointing to the exact same `case_id` with zero 500/409 errors.
#[tokio::test]
async fn carryover_handles_op_bound_unbound_other_op_and_concurrent_create_idempotency() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let hh01_id = Uuid::new_v4();
    let res1 = Uuid::new_v4();
    let desa_acc = Uuid::new_v4();
    let desa_mem = Uuid::new_v4();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Carryover', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 01', TRUE)")
        .bind(rt01_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, 'operational')")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-co-01', 'fixture', 'Gunung CO')")
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'RT01-CO-1', TRUE)")
        .bind(hh01_id)
        .bind(community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga CO', 'ADULT', TRUE)")
        .bind(res1)
        .bind(community_id)
        .bind(hh01_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'desa_co', $2, FALSE)")
        .bind(desa_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'coordinator', TRUE)")
        .bind(desa_mem)
        .bind(desa_acc)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let (_, login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "desa_co", "password": pw })),
    )
    .await;
    let tok = login["data"]["access_token"].as_str().unwrap().to_string();

    let op1_id = Uuid::new_v4();
    let op2_id = Uuid::new_v4();
    for (oid, st, sk) in [(op1_id, "OPEN", "SK-CO-1"), (op2_id, "DRAFT", "SK-CO-2")] {
        sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, version, created_by) VALUES ($1, $2, 'operational', $3, $4, 'BPBD', NOW(), $5, 1, $6)")
            .bind(oid)
            .bind(community_id)
            .bind(volcano_id)
            .bind(sk)
            .bind(st)
            .bind(desa_acc)
            .execute(&temp.pool)
            .await
            .unwrap();
        sqlx::query("INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5)")
            .bind(community_id)
            .bind(oid)
            .bind(res1)
            .bind(hh01_id)
            .bind(rt01_id)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    let rep_ver_id = Uuid::new_v4();
    let cycle_id = Uuid::new_v4();
    let drill_cycle_id = Uuid::new_v4();
    sqlx::query("INSERT INTO report_versions (id, volcano_id, mode, version_seq, content_hash, level_raw) VALUES ($1, $2, 'fixture', 1, decode(repeat('00', 32), 'hex'), 'Siaga')")
        .bind(rep_ver_id)
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (cycle, mode) in [(cycle_id, "operational"), (drill_cycle_id, "drill")] {
        sqlx::query("INSERT INTO info_cycles (id, community_id, mode, report_version_id, status, opened_by) VALUES ($1, $2, $3, $4, 'OPEN', $5)")
            .bind(cycle)
            .bind(community_id)
            .bind(mode)
            .bind(rep_ver_id)
            .bind(desa_acc)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    let hr_op1 = Uuid::new_v4();
    let hr_assigned = Uuid::new_v4();
    let hr_unbound = Uuid::new_v4();
    let hr_op2 = Uuid::new_v4();
    let hr_race = Uuid::new_v4();
    let requests = [
        (hr_op1, "operational", Some(op1_id), None, "OPEN"),
        (hr_assigned, "operational", Some(op1_id), None, "ASSIGNED"),
        (
            hr_unbound,
            "operational",
            None,
            Some(cycle_id),
            "IN_PROGRESS",
        ),
        (hr_op2, "operational", Some(op2_id), None, "ASSIGNED"),
        (
            Uuid::new_v4(),
            "operational",
            Some(op1_id),
            None,
            "RESOLVED",
        ),
        (
            Uuid::new_v4(),
            "operational",
            Some(op1_id),
            None,
            "CANCELLED",
        ),
        (Uuid::new_v4(), "drill", None, Some(drill_cycle_id), "OPEN"),
    ];
    for (hid, mode, bound_op, bound_cycle, status) in requests {
        sqlx::query("INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, resident_id, cycle_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, $3, 'resident', $4, $5, $6, $7, 'mobility', $8, $9, $10)")
            .bind(hid)
            .bind(community_id)
            .bind(mode)
            .bind(hh01_id)
            .bind(res1)
            .bind(bound_cycle)
            .bind(bound_op)
            .bind(status)
            .bind(desa_acc)
            .bind(Uuid::new_v4())
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    let (st, closed) = send_req(
        &app,
        Method::POST,
        &format!("/api/v1/operations/{op1_id}/close"),
        Some(&tok),
        Some(json!({ "expected_version": 1, "reason": "Tutup op1" })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "close op1: {closed}");
    assert_eq!(closed["data"]["preserved_open_help_requests"], 3);

    let (st, rec_list) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/recovery/cases?mode=operational&source_operation_id={op1_id}"),
        Some(&tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);
    let carried_helps: Vec<&str> = rec_list["data"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|c| c["original_help_id"].as_str())
        .collect();
    assert_eq!(carried_helps.len(), 3);
    assert!(carried_helps.contains(&hr_op1.to_string().as_str()));
    assert!(carried_helps.contains(&hr_assigned.to_string().as_str()));
    assert!(carried_helps.contains(&hr_unbound.to_string().as_str()));
    assert!(!carried_helps.contains(&hr_op2.to_string().as_str()));
    for (id, _, _, _, status) in requests {
        let source: (String, i64) =
            sqlx::query_as("SELECT status, version FROM help_requests WHERE id = $1")
                .bind(id)
                .fetch_one(&temp.pool)
                .await
                .unwrap();
        assert_eq!(source, (status.to_string(), 1));
    }

    // Concurrent POST /api/v1/recovery/cases with identical original_help_id -> zero errors, 1 case row
    sqlx::query("INSERT INTO help_requests (id, community_id, mode, subject_kind, household_id, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, $5, 'transport', 'OPEN', $6, $7)")
        .bind(hr_race)
        .bind(community_id)
        .bind(hh01_id)
        .bind(res1)
        .bind(op2_id)
        .bind(desa_acc)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();

    let body = json!({
        "mode": "operational",
        "source_operation_id": op2_id,
        "original_help_id": hr_race,
        "subject_kind": "resident",
        "subject_id": res1,
        "category": "transport"
    });
    let ((st1, r1), (st2, r2)) = tokio::join!(
        send_req(
            &app,
            Method::POST,
            "/api/v1/recovery/cases",
            Some(&tok),
            Some(body.clone())
        ),
        send_req(
            &app,
            Method::POST,
            "/api/v1/recovery/cases",
            Some(&tok),
            Some(body)
        ),
    );
    assert!(
        matches!(st1, StatusCode::CREATED | StatusCode::OK),
        "concurrent create 1 failed: {st1} {r1}"
    );
    assert!(
        matches!(st2, StatusCode::CREATED | StatusCode::OK),
        "concurrent create 2 failed: {st2} {r2}"
    );
    assert_eq!(r1["data"]["case_id"], r2["data"]["case_id"]);
    let count_for_help: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM recovery_cases WHERE community_id = $1 AND original_help_id = $2",
    )
    .bind(community_id)
    .bind(hr_race)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(count_for_help, 1);

    for (transition, version) in [("open", 1), ("close", 2)] {
        let (st, result) = send_req(
            &app,
            Method::POST,
            &format!("/api/v1/operations/{op2_id}/{transition}"),
            Some(&tok),
            Some(json!({ "expected_version": version, "reason": "Transisi operasi kedua" })),
        )
        .await;
        assert_eq!(st, StatusCode::OK, "{transition} op2: {result}");
        if transition == "close" {
            assert_eq!(result["data"]["preserved_open_help_requests"], 3);
        }
    }
    let sources: Vec<Uuid> = sqlx::query_scalar(
        "SELECT c.source_operation_id FROM recovery_cases c
         JOIN recovery_case_history h ON h.case_id = c.id AND h.action = 'CARRY_OVER'
         WHERE c.original_help_id = $1",
    )
    .bind(hr_unbound)
    .fetch_all(&temp.pool)
    .await
    .unwrap();
    assert_eq!(sources, vec![op1_id]);

    temp.cleanup().await;
}
