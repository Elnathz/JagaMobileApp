use std::{collections::HashMap, process::Command, time::Duration};

use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
};
use jaga_backend::{
    app_state::AppState,
    build_router,
    config::{validate_fixture_seed_target, Config, ConfigError, MagmaMode},
    error::AppError,
    magma::{
        record_report_version_if_changed, reserve_official_quota, reserve_quota_tx, Freshness,
        NormalizedReport,
    },
};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use time::{macros::datetime, OffsetDateTime};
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
            .max_connections(8)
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

fn lookup_from_map<'a>(map: &'a HashMap<&'a str, &'a str>) -> impl Fn(&str) -> Option<String> + 'a {
    move |key| map.get(key).map(|v| (*v).to_string())
}

#[test]
fn blocker1_seed_guard_rejects_live_and_unqualified_databases() {
    assert!(matches!(
        validate_fixture_seed_target(
            MagmaMode::Live,
            "postgres://jaga:pass@127.0.0.1:5432/jaga_fixture"
        ),
        Err(ConfigError::UnsafeSeedTarget(_))
    ));

    for unsafe_url in [
        "postgres://jaga:pass@127.0.0.1:5432/jaga_live",
        "postgres://jaga:pass@127.0.0.1:5432/jaga_prod",
        "postgres://jaga:pass@127.0.0.1:5432/prod_fixture",
        "postgres://jaga:pass@127.0.0.1:5432/jaga",
        "postgres://jaga:pass@127.0.0.1:5432/postgres",
        "postgres://jaga:pass@127.0.0.1:5432/",
    ] {
        assert!(
            matches!(
                validate_fixture_seed_target(MagmaMode::Fixture, unsafe_url),
                Err(ConfigError::UnsafeSeedTarget(_))
            ),
            "expected seed guard rejection for {unsafe_url}"
        );
    }

    assert_eq!(
        validate_fixture_seed_target(
            MagmaMode::Fixture,
            "postgres://jaga:pass@127.0.0.1:5432/jaga_fixture?sslmode=disable"
        )
        .expect("jaga_fixture allowed"),
        "jaga_fixture"
    );

    // Negative test against actual seed binary: must fail BEFORE connecting/migrating.
    let output = Command::new(env!("CARGO_BIN_EXE_seed"))
        .env("MAGMA_MODE", "fixture")
        .env(
            "DATABASE_URL",
            "postgres://jaga:pass@127.0.0.1:59999/jaga_live",
        )
        .output()
        .expect("execute seed binary");
    assert!(
        !output.status.success(),
        "seed binary must reject jaga_live before DB connect"
    );
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        stderr.contains("UnsafeSeedTarget") || stderr.contains("unsafe seed target"),
        "expected UnsafeSeedTarget error in stderr, got: {stderr}"
    );
}

#[tokio::test]
async fn blocker2_live_config_and_ready_fail_closed_until_gates_verified() {
    // Only 3 credentials without G01/G06 verification -> fail closed.
    let mut env_map = HashMap::from([
        (
            "DATABASE_URL",
            "postgres://jaga:pass@127.0.0.1:5432/jaga_live",
        ),
        ("MAGMA_MODE", "live"),
        ("MAGMA_BASE_URL", "https://vsi.esdm.go.id/data"),
        ("MAGMA_APP_ID", "app-1"),
        ("MAGMA_SECRET_KEY", "secret-1"),
    ]);
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::LiveGateUnverified(_))
    ));

    // Verified flag true, but missing paths/quotas/TTL -> still fail closed.
    env_map.insert("MAGMA_LIVE_MAPPING_VERIFIED", "true");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::MissingLiveConfig(_))
    ));

    // Add approved paths/quotas with invalid TTL (< 3s) -> rejected.
    env_map.insert("MAGMA_AUTH_PATH", "/api/login/stakeholder");
    env_map.insert("MAGMA_VOLCANOES_PATH", "/api/v2/volcano/list");
    env_map.insert("MAGMA_REPORTS_PATH", "/api/v2/volcano/var");
    env_map.insert("MAGMA_QUOTA_PER_MINUTE", "10");
    env_map.insert("MAGMA_QUOTA_PER_DAY", "100");
    env_map.insert("MAGMA_CACHE_TTL_SECONDS", "2");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::InvalidValue("MAGMA_CACHE_TTL_SECONDS", _))
    ));

    // Placeholder URL -> rejected.
    env_map.insert("MAGMA_CACHE_TTL_SECONDS", "30");
    env_map.insert("MAGMA_BASE_URL", "https://example.com/api");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::LiveGateUnverified("MAGMA_BASE_URL"))
    ));

    // Unapproved base origin or unapproved endpoint path -> rejected fail-closed.
    env_map.insert("MAGMA_BASE_URL", "https://unapproved.esdm.go.id/data");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::InvalidValue("MAGMA_BASE_URL", _))
    ));
    env_map.insert("MAGMA_BASE_URL", "https://vsi.esdm.go.id/data");
    env_map.insert("MAGMA_AUTH_PATH", "/v1/unapproved-login");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::InvalidValue("MAGMA_AUTH_PATH", _))
    ));
    env_map.insert("MAGMA_AUTH_PATH", "/api/login/stakeholder");

    // Quota ceiling enforcement: 61/min and 5001/day rejected fail-closed; 60/min & 5000/day accepted.
    env_map.insert(
        "LEASE_SIGNING_KEY_ID",
        "10000000-0000-4000-8000-000000000098",
    );
    env_map.insert(
        "LEASE_SIGNING_KEY_HEX",
        "1111111111111111111111111111111111111111111111111111111111111111",
    );
    env_map.insert("MAGMA_QUOTA_PER_MINUTE", "61");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::InvalidValue("MAGMA_QUOTA_PER_MINUTE", _))
    ));
    env_map.insert("MAGMA_QUOTA_PER_MINUTE", "60");
    env_map.insert("MAGMA_QUOTA_PER_DAY", "5001");
    assert!(matches!(
        Config::from_lookup(lookup_from_map(&env_map)),
        Err(ConfigError::InvalidValue("MAGMA_QUOTA_PER_DAY", _))
    ));
    env_map.insert("MAGMA_QUOTA_PER_DAY", "5000");

    // Valid G01/G06 config at exact boundary (60/min, 5000/day) -> parses cleanly & redacts secrets.
    let valid_live = Config::from_lookup(lookup_from_map(&env_map)).expect("valid live config");
    let debug_str = format!("{valid_live:?}");
    assert!(
        !debug_str.contains("secret-1"),
        "Debug must redact secret_key"
    );
    assert!(!debug_str.contains("app-1"), "Debug must redact app_id");
    assert!(
        !debug_str.contains("jaga:pass"),
        "Debug must redact database_url"
    );
    assert!(
        valid_live.is_live_gate_ready(),
        "live_gate_ready must be true once G01 verified and live adapter is wired"
    );

    // /ready fails closed (503) when live_gate_ready is false (e.g. AppState::new in Live mode),
    // and succeeds (200 OK) when fully verified live config is passed via AppState::from_config.
    let db = TempDb::create().await;
    let unverified_live_app = build_router(AppState::new(db.pool.clone(), MagmaMode::Live));
    let resp_unverified = unverified_live_app
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .expect("ready req"),
        )
        .await
        .expect("ready resp");
    assert_eq!(resp_unverified.status(), StatusCode::SERVICE_UNAVAILABLE);

    let verified_live_app = build_router(AppState::from_config(db.pool.clone(), &valid_live));
    let resp_live = verified_live_app
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .expect("ready req"),
        )
        .await
        .expect("ready resp");
    assert_eq!(resp_live.status(), StatusCode::OK);

    // /ready returns 200 OK on fully migrated DB in Fixture mode.
    let fixture_app = build_router(AppState::new(db.pool.clone(), MagmaMode::Fixture));
    let resp_fix = fixture_app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .expect("ready req"),
        )
        .await
        .expect("ready resp");
    assert_eq!(resp_fix.status(), StatusCode::OK);

    sqlx::query("UPDATE _sqlx_migrations SET checksum = decode('00', 'hex') WHERE version = 10")
        .execute(&db.pool)
        .await
        .expect("change fixture checksum");
    let resp_mismatch = fixture_app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .expect("ready req"),
        )
        .await
        .expect("ready resp");
    assert_eq!(resp_mismatch.status(), StatusCode::SERVICE_UNAVAILABLE);

    // /ready returns 503 if any expected migration version is missing.
    sqlx::query("DELETE FROM _sqlx_migrations WHERE version = 10")
        .execute(&db.pool)
        .await
        .expect("delete latest migration record");
    let resp_incomplete = fixture_app
        .oneshot(
            Request::builder()
                .uri("/ready")
                .body(Body::empty())
                .expect("ready req"),
        )
        .await
        .expect("ready resp");
    assert_eq!(resp_incomplete.status(), StatusCode::SERVICE_UNAVAILABLE);

    db.cleanup().await;
}

fn make_report(
    rev_key: Option<&str>,
    rec: &str,
    issued_at: &str,
    updated_at: &str,
    source_url: Option<&str>,
) -> NormalizedReport {
    NormalizedReport {
        source_key: "sim-merapi-01".to_string(),
        volcano_name: "Gunung Uji".to_string(),
        source_report_id: Some("rep-01".to_string()),
        source_revision_key: rev_key.map(ToString::to_string),
        title: Some("Laporan Gunung Uji".to_string()),
        level_raw: Some("Level III".to_string()),
        recommendation_raw: Some(rec.to_string()),
        issued_at: Some(issued_at.to_string()),
        updated_at: Some(updated_at.to_string()),
        source_url: source_url.map(ToString::to_string),
        source_attribution: "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG",
        disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
        freshness: Freshness::Partial,
        mode: "fixture",
    }
}

#[tokio::test]
async fn blocker3_report_versioning_concurrency_chronology_fields_and_public_dto() {
    let db = TempDb::create().await;
    let volcano_id = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-merapi-01', 'fixture', 'Gunung Uji')",
    )
    .bind(volcano_id)
    .execute(&db.pool)
    .await
    .expect("insert volcano");

    // 1. Concurrent first inserts (2 identical r1, 1 distinct r2, 1 distinct r3) must serialize cleanly on parent volcano row.
    let r1 = make_report(
        Some("rev-100"),
        "Rekomendasi A",
        "2026-12-10T10:00:00Z",
        "2026-12-10T10:00:00Z",
        Some("https://simulasi.local/rep/100"),
    );
    let r2 = make_report(
        Some("rev-200"),
        "Rekomendasi B",
        "2026-12-10T11:00:00Z",
        "2026-12-10T11:00:00Z",
        Some("https://simulasi.local/rep/200"),
    );
    let r3 = make_report(
        Some("rev-300"),
        "Rekomendasi C",
        "2026-12-10T12:00:00Z",
        "2026-12-10T12:00:00Z",
        Some("https://simulasi.local/rep/300"),
    );

    let (res1a, res1b, res2, res3) = tokio::join!(
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &r1),
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &r1),
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &r2),
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &r3),
    );
    let out1a = res1a.expect("r1a ok");
    let out1b = res1b.expect("r1b ok");
    let _out2 = res2.expect("r2 ok");
    let _out3 = res3.expect("r3 ok");
    assert_eq!(out1a.0, out1b.0, "duplicate rev-100 must dedupe to same id");
    assert_ne!(
        out1a.2, out1b.2,
        "only one of concurrent duplicates creates"
    );

    let count: i64 =
        sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM report_versions WHERE volcano_id = $1")
            .bind(volcano_id)
            .fetch_one(&db.pool)
            .await
            .expect("count versions");
    assert_eq!(count, 3);

    // 2. Delayed replay of rev-100 returns existing row idempotently (no duplicate error, no v4).
    let replay = record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &r1)
        .await
        .expect("delayed replay r1");
    assert_eq!(replay.0, out1a.0);
    assert_eq!(replay.1, out1a.1);
    assert!(!replay.2);

    // 3. Same source_revision_key with different content -> Conflict REVISION_CONTENT_MISMATCH.
    let tampered = make_report(
        Some("rev-100"),
        "Rekomendasi DIUBAH",
        "2026-12-10T10:00:00Z",
        "2026-12-10T10:00:00Z",
        None,
    );
    assert!(matches!(
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &tampered).await,
        Err(AppError::Conflict("REVISION_CONTENT_MISMATCH", _))
    ));

    // 4. Unseen older delayed report arrives after 12:00 -> preserved with out_of_order_chronology flag.
    let delayed_old = make_report(
        Some("rev-050"),
        "Rekomendasi Lama Tertunda",
        "2026-12-10T09:00:00Z",
        "2026-12-10T09:00:00Z",
        Some("https://simulasi.local/rep/050"),
    );
    let (old_id, old_seq, old_created) =
        record_report_version_if_changed(&db.pool, volcano_id, MagmaMode::Fixture, &delayed_old)
            .await
            .expect("insert delayed old report");
    assert_eq!(old_seq, 4);
    assert!(old_created);

    // 5. Verify current head stays rev-300 (12:00) while delayed old_id (09:00) is marked historical.
    let app = build_router(AppState::new(db.pool.clone(), MagmaMode::Fixture));
    let resp1 = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{volcano_id}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(resp1.status(), StatusCode::OK);
    let bytes1 = to_bytes(resp1.into_body(), 1024 * 1024)
        .await
        .expect("body");
    let json1: Value = serde_json::from_slice(&bytes1).expect("json");
    let arr1 = json1["data"].as_array().expect("reports array");
    assert_eq!(arr1.len(), 4);
    assert_eq!(arr1[0]["is_current"], true);
    assert_eq!(arr1[0]["is_historical"], false);
    assert_ne!(arr1[0]["id"], old_id.to_string());
    let delayed_dto = arr1
        .iter()
        .find(|item| item["id"] == old_id.to_string())
        .expect("delayed old report present in history");
    assert_eq!(delayed_dto["is_current"], false);
    assert_eq!(delayed_dto["is_historical"], true);
    assert_eq!(delayed_dto["issued_at"], "2026-12-10T09:00:00Z");
    assert_eq!(delayed_dto["updated_at"], "2026-12-10T09:00:00Z");
    assert_eq!(delayed_dto["source_url"], "https://simulasi.local/rep/050");
    assert_eq!(
        delayed_dto["quality_flags"],
        json!(["out_of_order_chronology"])
    );
    assert_eq!(delayed_dto["freshness"], "partial");
    assert!(
        delayed_dto["fetched_at"].is_null(),
        "fetched_at must stay null when upstream_cache absent (never equate to received_at)"
    );

    // 6. Exact chronology regression: A(10:00) -> B(12:00) -> delayed C(09:00) -> delayed D(11:00) -> E(13:00).
    let chrono_volcano = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-chrono-01', 'fixture', 'Gunung Kronologi')",
    )
    .bind(chrono_volcano)
    .execute(&db.pool)
    .await
    .expect("insert chrono volcano");

    let rep_a = make_report(
        Some("c-A"),
        "Rekomendasi A",
        "2026-12-10T10:00:00Z",
        "2026-12-10T10:00:00Z",
        None,
    );
    let rep_b = make_report(
        Some("c-B"),
        "Rekomendasi B",
        "2026-12-10T12:00:00Z",
        "2026-12-10T12:00:00Z",
        None,
    );
    let rep_c = make_report(
        Some("c-C"),
        "Rekomendasi C (09:00)",
        "2026-12-10T09:00:00Z",
        "2026-12-10T09:00:00Z",
        None,
    );
    let rep_d = make_report(
        Some("c-D"),
        "Rekomendasi D (11:00)",
        "2026-12-10T11:00:00Z",
        "2026-12-10T11:00:00Z",
        None,
    );
    let rep_e = make_report(
        Some("c-E"),
        "Rekomendasi E (13:00)",
        "2026-12-10T13:00:00Z",
        "2026-12-10T13:00:00Z",
        None,
    );

    record_report_version_if_changed(&db.pool, chrono_volcano, MagmaMode::Fixture, &rep_a)
        .await
        .expect("insert A");
    let (id_b, _, _) =
        record_report_version_if_changed(&db.pool, chrono_volcano, MagmaMode::Fixture, &rep_b)
            .await
            .expect("insert B");
    let (id_c, _, _) =
        record_report_version_if_changed(&db.pool, chrono_volcano, MagmaMode::Fixture, &rep_c)
            .await
            .expect("insert C");
    let (id_d, _, _) =
        record_report_version_if_changed(&db.pool, chrono_volcano, MagmaMode::Fixture, &rep_d)
            .await
            .expect("insert D");

    let resp_mid = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{chrono_volcano}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(resp_mid.status(), StatusCode::OK);
    let json_mid: Value = serde_json::from_slice(
        &to_bytes(resp_mid.into_body(), 1024 * 1024)
            .await
            .expect("body"),
    )
    .expect("json");
    let arr_mid = json_mid["data"].as_array().expect("chrono array");
    assert_eq!(
        arr_mid[0]["id"],
        id_b.to_string(),
        "B(12:00) must remain current head after delayed C(09:00) and D(11:00)"
    );
    assert_eq!(arr_mid[0]["is_current"], true);
    let c_item = arr_mid
        .iter()
        .find(|item| item["id"] == id_c.to_string())
        .expect("C present");
    let d_item = arr_mid
        .iter()
        .find(|item| item["id"] == id_d.to_string())
        .expect("D present");
    assert_eq!(c_item["is_historical"], true);
    assert_eq!(c_item["quality_flags"], json!(["out_of_order_chronology"]));
    assert_eq!(d_item["is_historical"], true);
    assert_eq!(d_item["quality_flags"], json!(["out_of_order_chronology"]));

    let (id_e, _, _) =
        record_report_version_if_changed(&db.pool, chrono_volcano, MagmaMode::Fixture, &rep_e)
            .await
            .expect("insert E");
    let resp_e = app
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{chrono_volcano}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    let json_e: Value = serde_json::from_slice(
        &to_bytes(resp_e.into_body(), 1024 * 1024)
            .await
            .expect("body"),
    )
    .expect("json");
    let arr_e = json_e["data"].as_array().expect("chrono after E");
    assert_eq!(arr_e[0]["id"], id_e.to_string());
    assert_eq!(arr_e[0]["is_current"], true);
    assert_eq!(arr_e[0]["quality_flags"], json!([]));

    // 7. Valid chronology A(10:00) -> B(11:00) -> A(12:00) still creates v3 as current head.
    let aba_volcano = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-aba-01', 'fixture', 'Gunung ABA')",
    )
    .bind(aba_volcano)
    .execute(&db.pool)
    .await
    .expect("insert aba volcano");
    let aba_1 = make_report(
        None,
        "Level A",
        "2026-12-10T10:00:00Z",
        "2026-12-10T10:00:00Z",
        None,
    );
    let aba_2 = make_report(
        None,
        "Level B",
        "2026-12-10T11:00:00Z",
        "2026-12-10T11:00:00Z",
        None,
    );
    let aba_3 = make_report(
        None,
        "Level A",
        "2026-12-10T12:00:00Z",
        "2026-12-10T12:00:00Z",
        None,
    );
    let (_, s1, c1) =
        record_report_version_if_changed(&db.pool, aba_volcano, MagmaMode::Fixture, &aba_1)
            .await
            .expect("aba1");
    let (_, s2, c2) =
        record_report_version_if_changed(&db.pool, aba_volcano, MagmaMode::Fixture, &aba_2)
            .await
            .expect("aba2");
    let (_, s3, c3) =
        record_report_version_if_changed(&db.pool, aba_volcano, MagmaMode::Fixture, &aba_3)
            .await
            .expect("aba3");
    assert_eq!((s1, c1, s2, c2, s3, c3), (1, true, 2, true, 3, true));

    // 8. Freshness=live from upstream_cache applies ONLY to current row, never to historical rows.
    let live_volcano = Uuid::new_v4();
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'live-01', 'live', 'Gunung Live')",
    )
    .bind(live_volcano)
    .execute(&db.pool)
    .await
    .expect("insert live volcano");
    let mut live_1 = make_report(
        Some("l-1"),
        "Live v1",
        "2026-12-10T10:00:00Z",
        "2026-12-10T10:00:00Z",
        None,
    );
    live_1.mode = "live";
    let mut live_2 = make_report(
        Some("l-2"),
        "Live v2",
        "2026-12-10T11:00:00Z",
        "2026-12-10T11:00:00Z",
        None,
    );
    live_2.mode = "live";
    record_report_version_if_changed(&db.pool, live_volcano, MagmaMode::Live, &live_1)
        .await
        .expect("live1");
    let (live_2_id, _, _) =
        record_report_version_if_changed(&db.pool, live_volcano, MagmaMode::Live, &live_2)
            .await
            .expect("live2");

    let cache_fetched_at = datetime!(2026-12-10 12:30:00 UTC);
    let cache_expires_at = OffsetDateTime::now_utc() + time::Duration::minutes(30);
    sqlx::query(
        "INSERT INTO upstream_cache (cache_key, classification, fetched_at, expires_at) VALUES ($1, 'live', $2, $3)",
    )
    .bind(format!("volcano_reports:live:{live_volcano}"))
    .bind(cache_fetched_at)
    .bind(cache_expires_at)
    .execute(&db.pool)
    .await
    .expect("insert live upstream_cache");

    let live_app = build_router(AppState::new(db.pool.clone(), MagmaMode::Live));
    let resp_live = live_app
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{live_volcano}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(resp_live.status(), StatusCode::OK);
    let json_live: Value = serde_json::from_slice(
        &to_bytes(resp_live.into_body(), 1024 * 1024)
            .await
            .expect("body"),
    )
    .expect("json");
    let arr_live = json_live["data"].as_array().expect("live array");
    assert_eq!(arr_live[0]["id"], live_2_id.to_string());
    assert_eq!(arr_live[0]["is_current"], true);
    assert_eq!(arr_live[0]["freshness"], "live");
    assert_eq!(arr_live[0]["fetched_at"], "2026-12-10T12:30:00Z");
    assert_ne!(arr_live[0]["fetched_at"], arr_live[0]["received_at"]);
    assert_eq!(arr_live[1]["is_current"], false);
    assert_eq!(arr_live[1]["is_historical"], true);
    assert_eq!(arr_live[1]["freshness"], "cached");
    assert!(arr_live[1]["fetched_at"].is_null());

    db.cleanup().await;
}

#[tokio::test]
async fn blocker4_quota_rejects_nonpositive_updates_limit_and_rolls_back_atomically() {
    let db = TempDb::create().await;
    let now: OffsetDateTime = datetime!(2026-12-10 14:15:32 UTC);

    // 1. limit <= 0 rejected immediately with zero rows inserted.
    let mut tx = db.pool.begin().await.expect("tx");
    assert!(
        !reserve_quota_tx(&mut tx, "fp1", "reports", "minute", now, 0)
            .await
            .expect("zero limit")
    );
    assert!(
        !reserve_quota_tx(&mut tx, "fp1", "reports", "minute", now, -5)
            .await
            .expect("negative limit")
    );
    tx.commit().await.expect("commit");
    assert!(
        !reserve_official_quota(&db.pool, "fp1", "reports", now, 0, 10)
            .await
            .expect("zero minute limit")
    );

    let quota_rows: i64 = sqlx::query_scalar("SELECT COUNT(*)::BIGINT FROM upstream_quota")
        .fetch_one(&db.pool)
        .await
        .expect("count quota");
    assert_eq!(quota_rows, 0);

    // 2. Limit lowered mid-window (5 -> 2 after 2 uses) denies the 3rd request.
    assert!(
        reserve_official_quota(&db.pool, "fp-shrink", "reports", now, 5, 20)
            .await
            .expect("use 1")
    );
    assert!(
        reserve_official_quota(&db.pool, "fp-shrink", "reports", now, 5, 20)
            .await
            .expect("use 2")
    );
    assert!(
        !reserve_official_quota(&db.pool, "fp-shrink", "reports", now, 2, 20)
            .await
            .expect("denied after limit lowered")
    );

    // 3. Atomic minute/day reservation: consume full day_limit=2 at 14:15, then attempt at 14:16.
    // Minute 14:16 has capacity (0 < 2), day is full (2 >= 2) -> must deny and roll back 14:16 minute row!
    assert!(
        reserve_official_quota(&db.pool, "fp-atomic", "reports", now, 2, 2)
            .await
            .expect("first ok")
    );
    assert!(
        reserve_official_quota(&db.pool, "fp-atomic", "reports", now, 2, 2)
            .await
            .expect("second ok")
    );
    let next_minute = datetime!(2026-12-10 14:16:05 UTC);
    assert!(
        !reserve_official_quota(&db.pool, "fp-atomic", "reports", next_minute, 2, 2)
            .await
            .expect("third fails on day limit")
    );
    let leaked_next_min: i64 = sqlx::query_scalar(
        "SELECT COUNT(*)::BIGINT FROM upstream_quota WHERE credential_fingerprint = 'fp-atomic' AND window_kind = 'minute' AND window_start = $1",
    )
    .bind(datetime!(2026-12-10 14:16:00 UTC))
    .fetch_one(&db.pool)
    .await
    .expect("minute window count");
    assert_eq!(
        leaked_next_min, 0,
        "rolled back minute reservation on day failure"
    );

    // 4. Concurrency: 5 parallel calls with minute_limit=2, day_limit=10 -> exactly 2 allowed.
    let (a, b, c, d, e) = tokio::join!(
        reserve_official_quota(&db.pool, "fp-conc", "reports", now, 2, 10),
        reserve_official_quota(&db.pool, "fp-conc", "reports", now, 2, 10),
        reserve_official_quota(&db.pool, "fp-conc", "reports", now, 2, 10),
        reserve_official_quota(&db.pool, "fp-conc", "reports", now, 2, 10),
        reserve_official_quota(&db.pool, "fp-conc", "reports", now, 2, 10),
    );
    let granted = [a, b, c, d, e]
        .into_iter()
        .map(|r| r.expect("quota call ok"))
        .filter(|ok| *ok)
        .count();
    assert_eq!(granted, 2);

    db.cleanup().await;
}
