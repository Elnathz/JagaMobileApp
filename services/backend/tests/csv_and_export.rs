use std::time::Duration;

use axum::{
    body::{to_bytes, Body},
    http::{header, Request, StatusCode},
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
        let slash_idx = base_url.rfind('/').expect("valid DATABASE_URL");
        let admin_url = format!("{}/postgres", &base_url[..slash_idx]);
        let db_name = format!("jaga_test_410_{}", Uuid::new_v4().simple());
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

async fn send_req(
    app: &axum::Router,
    method: &str,
    uri: &str,
    bearer: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, String) {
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
    (status, String::from_utf8_lossy(&bytes).to_string())
}

async fn seed_actor_and_login(
    app: &axum::Router,
    pool: &PgPool,
    community_id: Uuid,
    username: &str,
    role: &str,
    area_id: Option<Uuid>,
) -> String {
    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();
    let acc_id = Uuid::new_v4();
    let mem_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, $2, $3, FALSE)",
    )
    .bind(acc_id)
    .bind(username)
    .bind(&pw_hash)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE)",
    )
    .bind(mem_id)
    .bind(acc_id)
    .bind(community_id)
    .bind(role)
    .bind(area_id)
    .execute(pool)
    .await
    .unwrap();

    let (st, raw) = send_req(
        app,
        "POST",
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": username, "password": pw })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "login {username}: {raw}");
    let v: Value = serde_json::from_str(&raw).unwrap();
    v["data"]["access_token"].as_str().unwrap().to_string()
}

#[tokio::test]
async fn csv_import_preview_duplicate_atomic_rollback_and_scope() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let desa_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Test 410', TRUE)")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'DESA', 'Desa Induk', TRUE)")
        .bind(desa_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, parent_id, kind, label, active) VALUES ($1, $2, $3, 'RT', 'RT 01', TRUE)")
        .bind(rt01_id)
        .bind(community_id)
        .bind(desa_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, parent_id, kind, label, active) VALUES ($1, $2, $3, 'RT', 'RT 03', TRUE)")
        .bind(rt03_id)
        .bind(community_id)
        .bind(desa_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // Seed existing household + resident to verify `duplicate_existing`
    let hh_existing = Uuid::new_v4();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'KK-001', TRUE)")
        .bind(hh_existing)
        .bind(community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Siti Existing', 'ADULT', TRUE)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(hh_existing)
        .execute(&temp.pool)
        .await
        .unwrap();

    let vol_tok = seed_actor_and_login(
        &app,
        &temp.pool,
        community_id,
        "vol_410",
        "volunteer",
        Some(rt01_id),
    )
    .await;
    let rt01_tok = seed_actor_and_login(
        &app,
        &temp.pool,
        community_id,
        "coord_rt01_410",
        "coordinator",
        Some(rt01_id),
    )
    .await;

    // 1. Volunteer cannot access CSV preview or aggregate export
    let (st, _) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&vol_tok),
        Some(json!({
            "csv_content": "area_label,household_code,display_name,age_band\nRT 01,KK-002,Budi,ADULT\n"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::FORBIDDEN);

    // 2. Reject CSV containing unexpected PII/diagnostic columns
    let (st, _) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&rt01_tok),
        Some(json!({
            "csv_content": "area_label,household_code,display_name,age_band,nik\nRT 01,KK-002,Budi,ADULT,33010101\n"
        })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    // 3. Preview detects valid, duplicate_in_file, duplicate_existing, and cross-RT invalid row
    let mixed_csv = "\
area_label,household_code,display_name,age_band
RT 01,KK-001,Siti Existing,ADULT
RT 01,KK-002,Budi Baru,ELDERLY
RT 01,KK-002,Budi Baru,ELDERLY
RT 03,KK-009,Warga Lintas RT,ADULT
";
    let (st, prev_raw) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&rt01_tok),
        Some(json!({ "csv_content": mixed_csv })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "preview: {prev_raw}");
    let prev: Value = serde_json::from_str(&prev_raw).unwrap();
    assert_eq!(prev["data"]["valid_rows"], 1);
    assert_eq!(prev["data"]["duplicate_rows"], 2);
    assert_eq!(prev["data"]["invalid_rows"], 1);
    assert_eq!(prev["data"]["can_commit"], false);

    // 4. Atomic commit MUST reject entire batch when invalid_rows > 0 (0 rows inserted)
    let (st, _) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/commit",
        Some(&rt01_tok),
        Some(json!({ "csv_content": mixed_csv })),
    )
    .await;
    assert_eq!(st, StatusCode::UNPROCESSABLE_ENTITY);

    let count_after_fail: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM residents WHERE community_id = $1")
            .bind(community_id)
            .fetch_one(&temp.pool)
            .await
            .unwrap();
    assert_eq!(count_after_fail, 1, "failed commit must be atomic");

    // 5. Valid CSV (with duplicate_in_file skipped) commits atomically + logs audit
    let clean_csv = "\
area_label,household_code,display_name,age_band
RT 01,KK-001,Siti Existing,ADULT
RT 01,KK-002,Budi Baru,ELDERLY
RT 01,KK-002,Budi Baru,ELDERLY
RT 01,KK-002,Ani Anak,CHILD
";
    let (st, commit_raw) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/commit",
        Some(&rt01_tok),
        Some(json!({ "csv_content": clean_csv })),
    )
    .await;
    assert_eq!(st, StatusCode::CREATED, "commit: {commit_raw}");
    let committed: Value = serde_json::from_str(&commit_raw).unwrap();
    assert_eq!(committed["data"]["imported_households"], 1);
    assert_eq!(committed["data"]["imported_residents"], 2);
    assert_eq!(committed["data"]["skipped_duplicates"], 2);

    let audit_count: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM audit_records WHERE community_id = $1 AND action = 'roster.csv_import'",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(audit_count, 1);

    // 6. Imported residents must remain UNASSESSED (assessed_source IS NULL)
    let non_null_assessed: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM residents WHERE community_id = $1 AND assessed_source IS NOT NULL",
    )
    .bind(community_id)
    .fetch_one(&temp.pool)
    .await
    .unwrap();
    assert_eq!(
        non_null_assessed, 0,
        "csv import must not set assessed_source"
    );

    // 7. Mode drill must be rejected on CSV preview & commit
    for path in [
        "/api/v1/roster/import/preview",
        "/api/v1/roster/import/commit",
    ] {
        let (st_drill, _) = send_req(
            &app,
            "POST",
            path,
            Some(&rt01_tok),
            Some(json!({ "csv_content": clean_csv, "mode": "drill" })),
        )
        .await;
        assert_eq!(st_drill, StatusCode::UNPROCESSABLE_ENTITY);
    }

    // 8. Concurrent duplicate commit must insert only once via advisory lock
    let race_csv = "\
area_label,household_code,display_name,age_band
RT 01,KK-003,Warga Konkuren,ADULT
";
    let (r1, r2) = tokio::join!(
        send_req(
            &app,
            "POST",
            "/api/v1/roster/import/commit",
            Some(&rt01_tok),
            Some(json!({ "csv_content": race_csv })),
        ),
        send_req(
            &app,
            "POST",
            "/api/v1/roster/import/commit",
            Some(&rt01_tok),
            Some(json!({ "csv_content": race_csv })),
        ),
    );
    assert_eq!(r1.0, StatusCode::CREATED);
    assert_eq!(r2.0, StatusCode::CREATED);
    let d1: Value = serde_json::from_str(&r1.1).unwrap();
    let d2: Value = serde_json::from_str(&r2.1).unwrap();
    let total_inserted = d1["data"]["imported_residents"].as_i64().unwrap()
        + d2["data"]["imported_residents"].as_i64().unwrap();
    assert_eq!(
        total_inserted, 1,
        "concurrent CSV commit must not duplicate residents"
    );

    // 9. Idempotency-Key replay returns 200 with same counts; different payload returns 409
    let idem_key = Uuid::new_v4().to_string();
    let idem_csv = "\
area_label,household_code,display_name,age_band
RT 01,KK-004,Warga Idempoten,ADULT
";
    let req1 = Request::builder()
        .method("POST")
        .uri("/api/v1/roster/import/commit")
        .header("authorization", format!("Bearer {rt01_tok}"))
        .header("content-type", "application/json")
        .header("idempotency-key", &idem_key)
        .body(Body::from(json!({ "csv_content": idem_csv }).to_string()))
        .unwrap();
    let resp1 = app.clone().oneshot(req1).await.unwrap();
    let st1 = resp1.status();
    let body1 = String::from_utf8_lossy(&to_bytes(resp1.into_body(), usize::MAX).await.unwrap())
        .into_owned();
    assert_eq!(st1, StatusCode::CREATED, "idem first commit: {body1}");

    let req2 = Request::builder()
        .method("POST")
        .uri("/api/v1/roster/import/commit")
        .header("authorization", format!("Bearer {rt01_tok}"))
        .header("content-type", "application/json")
        .header("idempotency-key", &idem_key)
        .body(Body::from(json!({ "csv_content": idem_csv }).to_string()))
        .unwrap();
    let resp2 = app.clone().oneshot(req2).await.unwrap();
    let st2 = resp2.status();
    let body2 = String::from_utf8_lossy(&to_bytes(resp2.into_body(), usize::MAX).await.unwrap())
        .into_owned();
    assert_eq!(st2, StatusCode::OK, "idem replay: {body2}");

    // Cross-RT actor cannot replay another actor's Idempotency-Key to get out-of-scope counts
    let rt03_tok = seed_actor_and_login(
        &app,
        &temp.pool,
        community_id,
        "coord_rt03_410",
        "coordinator",
        Some(rt03_id),
    )
    .await;
    let req_cross = Request::builder()
        .method("POST")
        .uri("/api/v1/roster/import/commit")
        .header("authorization", format!("Bearer {rt03_tok}"))
        .header("content-type", "application/json")
        .header("idempotency-key", &idem_key)
        .body(Body::from(json!({ "csv_content": idem_csv }).to_string()))
        .unwrap();
    let resp_cross = app.clone().oneshot(req_cross).await.unwrap();
    assert_eq!(resp_cross.status(), StatusCode::UNPROCESSABLE_ENTITY);

    let req_conflict = Request::builder()
        .method("POST")
        .uri("/api/v1/roster/import/commit")
        .header("authorization", format!("Bearer {rt01_tok}"))
        .header("content-type", "application/json")
        .header("idempotency-key", &idem_key)
        .body(Body::from(
            json!({ "csv_content": "area_label,household_code,display_name,age_band\nRT 01,KK-005,Lain,ADULT\n" })
                .to_string(),
        ))
        .unwrap();
    let resp_conflict = app.clone().oneshot(req_conflict).await.unwrap();
    assert_eq!(resp_conflict.status(), StatusCode::CONFLICT);

    // 10. Inactive household must be rejected on preview & commit (422, zero mutations)
    let hh_inactive = Uuid::new_v4();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'KK-INACTIVE', FALSE)")
        .bind(hh_inactive)
        .bind(community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let inactive_csv =
        "area_label,household_code,display_name,age_band\nRT 01,KK-INACTIVE,Warga Nonaktif,ADULT\n";
    let (st_prev_inact, prev_inact_raw) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&rt01_tok),
        Some(json!({ "csv_content": inactive_csv })),
    )
    .await;
    assert_eq!(
        st_prev_inact,
        StatusCode::OK,
        "inactive preview: {prev_inact_raw}"
    );
    let prev_inact: Value = serde_json::from_str(&prev_inact_raw).unwrap();
    assert_eq!(prev_inact["data"]["can_commit"], false);
    assert_eq!(prev_inact["data"]["invalid_rows"], 1);

    let (st_commit_inact, _) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/commit",
        Some(&rt01_tok),
        Some(json!({ "csv_content": inactive_csv })),
    )
    .await;
    assert_eq!(st_commit_inact, StatusCode::UNPROCESSABLE_ENTITY);

    // 11. New household inserted by CSV commit appears in scoped_change_log BEFORE its resident
    let change_rows: Vec<(String, i64)> = sqlx::query_as(
        "SELECT entity_kind, seq FROM scoped_change_log WHERE community_id = $1 AND mode = 'operational' ORDER BY seq ASC",
    )
    .bind(community_id)
    .fetch_all(&temp.pool)
    .await
    .unwrap();
    let first_hh_seq = change_rows
        .iter()
        .find(|(k, _)| k == "household")
        .map(|(_, s)| *s);
    let first_res_seq = change_rows
        .iter()
        .find(|(k, _)| k == "resident")
        .map(|(_, s)| *s);
    assert!(
        first_hh_seq.is_some()
            && first_res_seq.is_some()
            && first_hh_seq.unwrap() < first_res_seq.unwrap(),
        "household upsert must appear in scoped_change_log before resident upsert: {change_rows:?}"
    );

    // 12. >16 KiB CSV body within 256 KiB limit is accepted, and >256 KiB returns 413
    let mut big_csv = String::from("area_label,household_code,display_name,age_band\n");
    for i in 0..450 {
        big_csv.push_str(&format!(
            "RT 01,KK-BIG-{i:03},Warga Besar Nomor {i:03},ADULT\n"
        ));
    }
    assert!(big_csv.len() > 16 * 1024 && big_csv.len() < 256 * 1024);
    let (st_big, big_raw) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&rt01_tok),
        Some(json!({ "csv_content": big_csv })),
    )
    .await;
    assert_eq!(
        st_big,
        StatusCode::OK,
        ">16 KiB preview must succeed: {big_raw}"
    );

    let huge_payload = json!({ "csv_content": "a".repeat(260 * 1024) }).to_string();
    let req_413 = Request::builder()
        .method("POST")
        .uri("/api/v1/roster/import/preview")
        .header("authorization", format!("Bearer {rt01_tok}"))
        .header("content-type", "application/json")
        .body(Body::from(huge_payload))
        .unwrap();
    let resp_413 = app.clone().oneshot(req_413).await.unwrap();
    assert_eq!(resp_413.status(), StatusCode::PAYLOAD_TOO_LARGE);

    temp.cleanup().await;
}

#[tokio::test]
async fn aggregate_export_enforces_scope_and_small_cell_suppression() {
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let desa_id = Uuid::new_v4();
    let rt01_id = Uuid::new_v4();
    let rt03_id = Uuid::new_v4();

    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, 'Desa Export 410', TRUE)")
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'DESA', 'Desa Induk', TRUE)")
        .bind(desa_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, parent_id, kind, label, active) VALUES ($1, $2, $3, 'RT', 'RT 01', TRUE)")
        .bind(rt01_id)
        .bind(community_id)
        .bind(desa_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, parent_id, kind, label, active) VALUES ($1, $2, $3, 'RT', 'RT 03', TRUE)")
        .bind(rt03_id)
        .bind(community_id)
        .bind(desa_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    // RT01: 2 residents (small cell < 5)
    let hh01 = Uuid::new_v4();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'KK-1', TRUE)")
        .bind(hh01)
        .bind(community_id)
        .bind(rt01_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for (name, band) in [("Lansia 1", "ELDERLY"), ("Anak 1", "CHILD")] {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, $5, TRUE)")
            .bind(Uuid::new_v4())
            .bind(community_id)
            .bind(hh01)
            .bind(name)
            .bind(band)
            .execute(&temp.pool)
            .await
            .unwrap();
    }

    // RT03: 6 residents (5 ADULT + 1 ELDERLY -> total_residents=6 visible, elderly_count=1 suppressed)
    let hh03 = Uuid::new_v4();
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, active) VALUES ($1, $2, $3, 'KK-3', TRUE)")
        .bind(hh03)
        .bind(community_id)
        .bind(rt03_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for i in 0..5 {
        sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, $4, 'ADULT', TRUE)")
            .bind(Uuid::new_v4())
            .bind(community_id)
            .bind(hh03)
            .bind(format!("Dewasa {i}"))
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Lansia RT03', 'ELDERLY', TRUE)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(hh03)
        .execute(&temp.pool)
        .await
        .unwrap();

    let rt01_tok = seed_actor_and_login(
        &app,
        &temp.pool,
        community_id,
        "coord_rt01_exp",
        "coordinator",
        Some(rt01_id),
    )
    .await;
    let desa_tok = seed_actor_and_login(
        &app,
        &temp.pool,
        community_id,
        "coord_desa_exp",
        "coordinator",
        None,
    )
    .await;

    // RT01 sees ONLY RT01 and min_cell_size=1 is clamped to 5 (small cells suppressed as null)
    let (st, rt_raw) = send_req(
        &app,
        "GET",
        "/api/v1/reports/aggregate/export?min_cell_size=1",
        Some(&rt01_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "rt01 export: {rt_raw}");
    let rt_json: Value = serde_json::from_str(&rt_raw).unwrap();
    assert_eq!(rt_json["data"]["suppression_threshold"], 5);
    let areas = rt_json["data"]["areas"].as_array().unwrap();
    assert_eq!(areas.len(), 1);
    assert_eq!(areas[0]["area_label"], "RT 01");
    assert!(areas[0]["total_residents"].is_null());
    assert!(areas[0]["elderly_count"].is_null());

    // Desa sees all areas in JSON & CSV with small-cell `<5` suppression
    let (st, csv_raw) = send_req(
        &app,
        "GET",
        "/api/v1/reports/aggregate/export?format=csv",
        Some(&desa_tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK);

    // Drill mode export must be rejected (422) until drill-scoped aggregate tables exist
    let (st_drill_exp, _) = send_req(
        &app,
        "GET",
        "/api/v1/reports/aggregate/export?mode=drill",
        Some(&desa_tok),
        None,
    )
    .await;
    assert_eq!(st_drill_exp, StatusCode::UNPROCESSABLE_ENTITY);

    // Trailing chars after closing quote in CSV must be rejected (422)
    let (st_bad_quote, _) = send_req(
        &app,
        "POST",
        "/api/v1/roster/import/preview",
        Some(&rt01_tok),
        Some(json!({ "csv_content": "area_label,household_code,display_name,age_band\n\"RT 01\"bad,KK-1,Budi,ADULT\n" })),
    )
    .await;
    assert_eq!(st_bad_quote, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(csv_raw.contains("\"RT 03\",<5,6,<5,0,0,0,"));
    assert!(csv_raw.contains("pending verifikasi"));

    temp.cleanup().await;
}
