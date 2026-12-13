use std::{
    sync::{
        atomic::{AtomicUsize, Ordering},
        Arc, Mutex,
    },
    time::Duration,
};

use axum::{
    body::{to_bytes, Body},
    extract::{Query, State},
    http::{HeaderMap, HeaderValue, Request, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use jaga_backend::{
    app_state::AppState,
    build_router,
    config::{LiveMagmaConfig, MagmaMode},
    magma::live::{LiveMagmaClient, LiveSyncError},
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use time::{macros::datetime, Duration as TimeDuration};
use tokio::net::TcpListener;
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

#[derive(Clone)]
struct MockMagmaState {
    login_calls: Arc<AtomicUsize>,
    volcano_calls: Arc<AtomicUsize>,
    var_calls: Arc<AtomicUsize>,
    redirect_trap_calls: Arc<AtomicUsize>,
    login_status: Arc<AtomicUsize>,
    data_status: Arc<AtomicUsize>,
    expected_token: String,
    login_expired_at: Arc<Mutex<Option<String>>>,
}

impl MockMagmaState {
    fn new() -> Self {
        Self {
            login_calls: Arc::new(AtomicUsize::new(0)),
            volcano_calls: Arc::new(AtomicUsize::new(0)),
            var_calls: Arc::new(AtomicUsize::new(0)),
            redirect_trap_calls: Arc::new(AtomicUsize::new(0)),
            login_status: Arc::new(AtomicUsize::new(200)),
            data_status: Arc::new(AtomicUsize::new(200)),
            expected_token: "mock-pvmbg-secret-bearer-token-999".to_string(),
            login_expired_at: Arc::new(Mutex::new(Some("2026-12-14 00:00:00".to_string()))),
        }
    }
}

#[derive(Deserialize)]
struct LoginQuery {
    app_id: String,
    secret_key: String,
}

async fn mock_login(State(st): State<MockMagmaState>, Query(q): Query<LoginQuery>) -> Response {
    st.login_calls.fetch_add(1, Ordering::SeqCst);
    let mut headers = HeaderMap::new();
    match st.login_status.load(Ordering::SeqCst) {
        302 => {
            headers.insert("location", HeaderValue::from_static("/redirect-trap"));
            (
                StatusCode::FOUND,
                headers,
                Json(json!({ "message": "Redirect" })),
            )
                .into_response()
        }
        401 => (
            StatusCode::UNAUTHORIZED,
            headers,
            Json(json!({ "message": "Invalid app_id or secret_key" })),
        )
            .into_response(),
        403 => (
            StatusCode::FORBIDDEN,
            headers,
            Json(json!({ "message": "Account disabled" })),
        )
            .into_response(),
        429 => {
            headers.insert("retry-after", HeaderValue::from_static("3600"));
            (
                StatusCode::TOO_MANY_REQUESTS,
                headers,
                Json(json!({ "message": "Too many login attempts" })),
            )
                .into_response()
        }
        500 => (
            StatusCode::INTERNAL_SERVER_ERROR,
            headers,
            Json(json!({ "message": "Upstream failure" })),
        )
            .into_response(),
        2001 => (StatusCode::OK, headers, "not-valid-json").into_response(),
        _ => {
            assert_eq!(q.app_id, "test-app-id");
            assert_eq!(q.secret_key, "test-secret-key");
            let mut body = json!({
                "token": st.expected_token,
                "type": "Bearer",
                "days_remaining": 3
            });
            if let Some(exp) = st.login_expired_at.lock().unwrap().clone() {
                body["expired_at"] = json!(exp);
            }
            (StatusCode::OK, headers, Json(body)).into_response()
        }
    }
}

async fn mock_volcano_list(
    State(st): State<MockMagmaState>,
    headers: HeaderMap,
) -> (StatusCode, HeaderMap, Json<Value>) {
    st.volcano_calls.fetch_add(1, Ordering::SeqCst);
    let auth = headers
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if auth != format!("Bearer {}", st.expected_token) {
        return (
            StatusCode::UNAUTHORIZED,
            HeaderMap::new(),
            Json(json!({ "message": "Unauthenticated" })),
        );
    }

    let mut resp_headers = HeaderMap::new();
    match st.data_status.load(Ordering::SeqCst) {
        302 => {
            resp_headers.insert("location", HeaderValue::from_static("/redirect-trap"));
            return (
                StatusCode::FOUND,
                resp_headers,
                Json(json!({ "message": "Redirect" })),
            );
        }
        403 => {
            return (
                StatusCode::FORBIDDEN,
                resp_headers,
                Json(json!({ "message": "Token/credential disabled" })),
            );
        }
        429 => {
            resp_headers.insert("retry-after", HeaderValue::from_static("120"));
            return (
                StatusCode::TOO_MANY_REQUESTS,
                resp_headers,
                Json(json!({ "message": "Rate limit exceeded" })),
            );
        }
        _ => {}
    }

    (
        StatusCode::OK,
        resp_headers,
        Json(json!([
            {
                "ga_code": "LEW",
                "smithsonian_id": 264230,
                "ga_nama_gapi": "Ili Lewotolok",
                "ga_lat_gapi": -8.272,
                "ga_lon_gapi": 123.505,
                "ga_elev_gapi": 1423,
                "ga_status": 2,
                "has_vona": false
            },
            {
                "ga_code": "MER",
                "smithsonian_id": 263250,
                "ga_nama_gapi": "Merapi",
                "ga_lat_gapi": -7.541,
                "ga_lon_gapi": 110.446,
                "ga_elev_gapi": 2968,
                "ga_status": 3,
                "has_vona": false
            }
        ])),
    )
}

async fn mock_volcano_var(
    State(st): State<MockMagmaState>,
    headers: HeaderMap,
) -> (StatusCode, HeaderMap, Json<Value>) {
    st.var_calls.fetch_add(1, Ordering::SeqCst);
    let auth = headers
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if auth != format!("Bearer {}", st.expected_token) {
        return (
            StatusCode::UNAUTHORIZED,
            HeaderMap::new(),
            Json(json!({ "message": "Unauthenticated" })),
        );
    }

    let mut resp_headers = HeaderMap::new();
    match st.data_status.load(Ordering::SeqCst) {
        302 => {
            resp_headers.insert("location", HeaderValue::from_static("/redirect-trap"));
            return (
                StatusCode::FOUND,
                resp_headers,
                Json(json!({ "message": "Redirect" })),
            );
        }
        403 => {
            return (
                StatusCode::FORBIDDEN,
                resp_headers,
                Json(json!({ "message": "Token/credential disabled" })),
            );
        }
        429 => {
            resp_headers.insert("retry-after", HeaderValue::from_static("120"));
            return (
                StatusCode::TOO_MANY_REQUESTS,
                resp_headers,
                Json(json!({ "message": "Rate limit exceeded" })),
            );
        }
        _ => {}
    }

    (
        StatusCode::OK,
        resp_headers,
        Json(json!([
            {
                "gunung_api": {
                    "code": "LEW",
                    "nama": "Ili Lewotolok",
                    "status": 2,
                    "koordinat": { "latitude": -8.272, "longitude": 123.505 }
                },
                "laporan_terakhir": {
                    "noticenumber": "202612112400",
                    "tanggal": "2026-12-11",
                    "rekomendasi": "1. Masyarakat tidak memasuki radius 2 km dari pusat aktivitas."
                },
                "url": "https://vsi.esdm.go.id/data/api/v2/volcano/var/LEW/202612112400",
                "share": {
                    "url": "https://magma.esdm.go.id/volcano/activity-report/lew-test/detail",
                    "description": "Laporan 24 Jam Aktivitas Gunung Api Ili Lewotolok. Tanggal 2026-12-11."
                }
            }
        ])),
    )
}

async fn mock_redirect_trap(State(st): State<MockMagmaState>) -> (StatusCode, Json<Value>) {
    st.redirect_trap_calls.fetch_add(1, Ordering::SeqCst);
    (StatusCode::OK, Json(json!({ "trapped": true })))
}

async fn spawn_mock_magma(state: MockMagmaState) -> (String, tokio::task::JoinHandle<()>) {
    let app = Router::new()
        .route("/api/login/stakeholder", post(mock_login))
        .route("/api/v2/volcano/list", get(mock_volcano_list))
        .route("/api/v2/volcano/var", get(mock_volcano_var))
        .route(
            "/redirect-trap",
            get(mock_redirect_trap).post(mock_redirect_trap),
        )
        .with_state(state);

    let listener = TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind mock magma");
    let addr = listener.local_addr().expect("mock magma addr");
    let handle = tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    (format!("http://{addr}"), handle)
}

fn mock_live_config(
    base_url: String,
    quota_per_minute: i64,
    quota_per_day: i64,
) -> LiveMagmaConfig {
    LiveMagmaConfig {
        base_url,
        app_id: "test-app-id".to_string(),
        secret_key: "test-secret-key".to_string(),
        auth_path: "/api/login/stakeholder".to_string(),
        volcanoes_path: "/api/v2/volcano/list".to_string(),
        reports_path: "/api/v2/volcano/var".to_string(),
        quota_per_minute,
        quota_per_day,
        cache_ttl_seconds: 180,
    }
}

#[tokio::test]
async fn sync_login_once_reuses_encrypted_token_and_normalizes_var() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x33; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    // 1. First sync logs in once, fetches volcano list + VAR, stores encrypted token.
    let rep1 = client
        .sync_once_at(&db.pool, t0)
        .await
        .expect("first sync ok");
    assert!(!rep1.skipped_fresh_cache);
    assert_eq!(rep1.volcanoes_synced, 2);
    assert_eq!(rep1.reports_processed, 1);
    assert_eq!(rep1.reports_created, 1);
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 1);
    assert_eq!(mock_state.var_calls.load(Ordering::SeqCst), 1);

    // Verify encrypted_token_ref does NOT contain plaintext bearer token.
    let stored_ref: Option<String> = sqlx::query_scalar(
        "SELECT encrypted_token_ref FROM upstream_token_state WHERE credential_fingerprint = $1",
    )
    .bind(client.credential_fingerprint())
    .fetch_one(&db.pool)
    .await
    .expect("read token state");
    let enc_ref = stored_ref.expect("encrypted_token_ref populated");
    assert!(enc_ref.starts_with("v1:"));
    assert!(
        !enc_ref.contains(&mock_state.expected_token),
        "token must never be stored in plaintext"
    );

    // 2. Second sync inside TTL (t0 + 10s) skips upstream completely.
    let rep2 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(10))
        .await
        .expect("cached sync ok");
    assert!(rep2.skipped_fresh_cache);
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 1);
    assert_eq!(mock_state.var_calls.load(Ordering::SeqCst), 1);

    // 3. Third sync after TTL expires (t0 + 200s) REUSES persisted encrypted token (no new login)
    // and dedupes unchanged VAR idempotently.
    let rep3 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(200))
        .await
        .expect("refreshed sync ok");
    assert!(!rep3.skipped_fresh_cache);
    assert_eq!(rep3.reports_processed, 1);
    assert_eq!(rep3.reports_created, 0);
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 2);
    assert_eq!(mock_state.var_calls.load(Ordering::SeqCst), 2);

    // 4. Verify public API returns live volcano + verbatim report + official attribution/disclaimer.
    let app = build_router(AppState::new(db.pool.clone(), MagmaMode::Live));
    let v_resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/public/volcanoes")
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(v_resp.status(), StatusCode::OK);
    let v_json: Value = serde_json::from_slice(
        &to_bytes(v_resp.into_body(), 1024 * 1024)
            .await
            .expect("body"),
    )
    .expect("json");
    let volcanoes = v_json["data"].as_array().expect("volcanoes array");
    assert_eq!(volcanoes.len(), 2);
    let lew = volcanoes
        .iter()
        .find(|v| v["source_key"] == "LEW")
        .expect("LEW volcano present");
    assert_eq!(lew["coords_verified"], true);
    let lew_id = lew["id"].as_str().expect("lew id");

    let r_resp = app
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{lew_id}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(r_resp.status(), StatusCode::OK);
    let r_json: Value = serde_json::from_slice(
        &to_bytes(r_resp.into_body(), 1024 * 1024)
            .await
            .expect("body"),
    )
    .expect("json");
    let reports = r_json["data"].as_array().expect("reports array");
    assert_eq!(reports.len(), 1);
    assert_eq!(reports[0]["level_raw"], "Level II (Waspada)");
    assert_eq!(
        reports[0]["recommendation_raw"],
        "1. Masyarakat tidak memasuki radius 2 km dari pusat aktivitas."
    );
    assert_eq!(reports[0]["source"], "MAGMA Indonesia, PVMBG");
    assert_eq!(
        reports[0]["disclaimer"],
        "JAGA bukan kanal peringatan resmi PVMBG"
    );
    assert_eq!(
        reports[0]["source_url"],
        "https://magma.esdm.go.id/volcano/activity-report/lew-test/detail"
    );

    server_handle.abort();
    db.cleanup().await;
}

/// A transient upstream failure must not burn the single successful-login slot:
/// `MAGMA_MAPPING.md` allows 1 successful login/hour and 10 failed attempts/hour.
#[tokio::test]
async fn transient_login_failure_retries_after_backoff_within_failed_attempt_budget() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(500, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x44; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    // 1. First login attempt fails with a transient 5xx.
    let err1 = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    assert!(
        matches!(err1, LiveSyncError::UpstreamHttp(_)),
        "expected transient upstream error, got {err1:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // 2. A retry inside the short failure backoff window is rejected locally.
    let err2 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(30))
        .await
        .unwrap_err();
    assert!(
        matches!(err2, LiveSyncError::LoginRetryBackoff { .. }),
        "expected short retry backoff, got {err2:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // 3. After the backoff the failure budget still allows another attempt (not a 1-hour lock).
    let err3 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(61))
        .await
        .unwrap_err();
    assert!(
        matches!(err3, LiveSyncError::UpstreamHttp(_)),
        "expected a second real upstream attempt, got {err3:?}"
    );
    assert_eq!(
        mock_state.login_calls.load(Ordering::SeqCst),
        2,
        "transient failure must not lock the login slot for an hour"
    );

    // 4. Recovery inside the same hour succeeds.
    mock_state.login_status.store(200, Ordering::SeqCst);
    client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(122))
        .await
        .expect("recovered login must succeed within the hour");

    server_handle.abort();
    db.cleanup().await;
}

/// The failed-attempt budget is capped at 10/hour; the 11th attempt fails locally with no HTTP call.
#[tokio::test]
async fn failed_login_budget_exhausts_after_ten_attempts_per_hour() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(500, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x44; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    // Ten failed attempts, each separated by the 60s failure backoff.
    for attempt in 0..10 {
        let at = t0 + TimeDuration::seconds(61 * attempt);
        client
            .sync_once_at(&db.pool, at)
            .await
            .expect_err("mock login always fails with 500");
    }
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 10);

    // The 11th attempt inside the same hour is refused without touching upstream.
    let err = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(61 * 10))
        .await
        .unwrap_err();
    assert!(
        matches!(err, LiveSyncError::LoginFailureBudgetExhausted),
        "expected exhausted failed-login budget, got {err:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 10);

    server_handle.abort();
    db.cleanup().await;
}

/// A successful login keeps its own 1/hour cooldown even when the cached token is gone.
#[tokio::test]
async fn successful_login_keeps_one_per_hour_cooldown() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x45; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    client
        .sync_once_at(&db.pool, t0)
        .await
        .expect("first login succeeds");
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // Simulate a lost cached token so the next cycle must log in again.
    sqlx::query("UPDATE upstream_token_state SET encrypted_token_ref = NULL")
        .execute(&db.pool)
        .await
        .expect("clear cached token");

    let err = client
        .sync_once_at(&db.pool, t0 + TimeDuration::minutes(10))
        .await
        .unwrap_err();
    assert!(
        matches!(err, LiveSyncError::LoginCooldownActive),
        "expected successful-login cooldown, got {err:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // After an hour the next successful login is allowed.
    client
        .sync_once_at(&db.pool, t0 + TimeDuration::minutes(61))
        .await
        .expect("login allowed after the hourly cooldown");
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 2);

    server_handle.abort();
    db.cleanup().await;
}

/// A login `429` must honour upstream `Retry-After` instead of the short local backoff.
#[tokio::test]
async fn login_rate_limit_honours_retry_after_before_next_attempt() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(429, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x47; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    let err1 = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    assert!(
        matches!(err1, LiveSyncError::RateLimited { .. }),
        "expected upstream rate limit, got {err1:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // Drop the cache-level backoff so the login gate itself is exercised.
    sqlx::query("UPDATE upstream_cache SET expires_at = NULL WHERE cache_key = $1")
        .bind("magma_sync:live:global")
        .execute(&db.pool)
        .await
        .expect("clear cache backoff");

    // Mock sends Retry-After: 3600, so a retry after only 10 minutes stays local.
    let err2 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::minutes(10))
        .await
        .unwrap_err();
    assert!(
        matches!(err2, LiveSyncError::LoginRetryBackoff { .. }),
        "expected Retry-After backoff, got {err2:?}"
    );
    assert_eq!(
        mock_state.login_calls.load(Ordering::SeqCst),
        1,
        "must not call upstream before Retry-After elapses"
    );

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn forbidden_login_disables_credential_permanently() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(403, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x46; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    let err1 = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    assert!(matches!(err1, LiveSyncError::CredentialDisabled));
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // Even 3 hours later, disabled credential NEVER calls login again.
    let err2 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::hours(3))
        .await
        .unwrap_err();
    assert!(matches!(err2, LiveSyncError::CredentialDisabled));
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn rate_limit_429_degrades_to_stale_and_respects_backoff() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x55; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    // Initial successful sync populates cache.
    client
        .sync_once_at(&db.pool, t0)
        .await
        .expect("initial sync ok");

    // Upstream starts returning 429 Retry-After: 120.
    mock_state.data_status.store(429, Ordering::SeqCst);
    let err = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(200))
        .await
        .unwrap_err();
    assert!(matches!(
        err,
        LiveSyncError::RateLimited {
            retry_after_secs: 120
        }
    ));

    // Per-volcano cache is degraded to stale (not deleted).
    let lew_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM public_volcanoes WHERE source_key = 'LEW' AND mode = 'live'",
    )
    .fetch_one(&db.pool)
    .await
    .expect("lew id");

    let app = build_router(AppState::new(db.pool.clone(), MagmaMode::Live));
    let resp = app
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{lew_id}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    assert_eq!(resp.status(), StatusCode::OK);
    let body: Value =
        serde_json::from_slice(&to_bytes(resp.into_body(), 1024 * 1024).await.expect("body"))
            .expect("json");
    assert_eq!(body["data"][0]["freshness"], "stale");

    // Attempt during 120s backoff skips upstream without making another HTTP call.
    let calls_before = mock_state.volcano_calls.load(Ordering::SeqCst);
    let skipped = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(230))
        .await
        .expect("backoff skipped");
    assert!(skipped.skipped_fresh_cache);
    assert_eq!(
        mock_state.volcano_calls.load(Ordering::SeqCst),
        calls_before
    );

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn quota_budget_blocks_excess_calls_before_hitting_upstream() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    // Allow only 1 request per minute -> volcano/list uses 1/1, volcano/var MUST be blocked locally.
    let client = LiveMagmaClient::new(mock_live_config(base_url, 1, 10), [0x66; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    let err = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    assert!(matches!(err, LiveSyncError::QuotaExceeded));
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 1);
    assert_eq!(
        mock_state.var_calls.load(Ordering::SeqCst),
        0,
        "local quota guard must prevent hitting upstream when budget exhausted"
    );

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn fetch_403_disables_credential_degrades_cache_and_stops_future_calls() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x77; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    client
        .sync_once_at(&db.pool, t0)
        .await
        .expect("initial sync ok");
    let calls_after_initial = mock_state.volcano_calls.load(Ordering::SeqCst);

    // Next poll hits HTTP 403 on GET -> must mark credential disabled, degrade cache, and NOT retry.
    mock_state.data_status.store(403, Ordering::SeqCst);
    let err1 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::seconds(200))
        .await
        .unwrap_err();
    assert!(matches!(err1, LiveSyncError::CredentialDisabled));
    assert_eq!(
        mock_state.volcano_calls.load(Ordering::SeqCst),
        calls_after_initial + 1
    );

    let lew_id: Uuid = sqlx::query_scalar(
        "SELECT id FROM public_volcanoes WHERE source_key = 'LEW' AND mode = 'live'",
    )
    .fetch_one(&db.pool)
    .await
    .expect("lew id");
    let app = build_router(AppState::new(db.pool.clone(), MagmaMode::Live));
    let resp = app
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/public/volcanoes/{lew_id}/reports"))
                .body(Body::empty())
                .expect("req"),
        )
        .await
        .expect("resp");
    let body: Value =
        serde_json::from_slice(&to_bytes(resp.into_body(), 1024 * 1024).await.expect("body"))
            .expect("json");
    assert_eq!(body["data"][0]["freshness"], "stale");

    // Subsequent poll hours later must fail closed immediately with ZERO HTTP requests.
    let err2 = client
        .sync_once_at(&db.pool, t0 + TimeDuration::hours(2))
        .await
        .unwrap_err();
    assert!(matches!(err2, LiveSyncError::CredentialDisabled));
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);
    assert_eq!(
        mock_state.volcano_calls.load(Ordering::SeqCst),
        calls_after_initial + 1
    );

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn upstream_redirect_fails_closed_without_following_or_leaking_secrets() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(302, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x88; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    let login_err = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    let msg = login_err.to_string();
    assert!(msg.contains("redirect rejected"));
    assert!(!msg.contains("test-app-id"));
    assert!(!msg.contains("test-secret-key"));
    assert_eq!(mock_state.redirect_trap_calls.load(Ordering::SeqCst), 0);

    // Also verify GET redirect fails closed without forwarding Bearer token.
    mock_state.login_status.store(200, Ordering::SeqCst);
    mock_state.data_status.store(302, Ordering::SeqCst);
    let get_err = client
        .sync_once_at(&db.pool, t0 + TimeDuration::minutes(65))
        .await
        .unwrap_err();
    assert!(get_err.to_string().contains("redirect rejected"));
    assert_eq!(mock_state.redirect_trap_calls.load(Ordering::SeqCst), 0);

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn login_rejects_missing_invalid_or_expired_expiry_fail_closed() {
    let db = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x89; 32])
        .expect("build live client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    // 1. Missing expired_at
    *mock_state.login_expired_at.lock().unwrap() = None;
    let missing_err = client.sync_once_at(&db.pool, t0).await.unwrap_err();
    assert!(matches!(missing_err, LiveSyncError::UpstreamParse(_)));
    let row: (Option<String>, Option<String>) = sqlx::query_as(
        "SELECT encrypted_token_ref, last_login_result FROM upstream_token_state LIMIT 1",
    )
    .fetch_one(&db.pool)
    .await
    .unwrap();
    assert!(row.0.is_none());
    assert_eq!(row.1.as_deref(), Some("invalid_expired_at"));
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 0);

    let reset_attempt = || async {
        sqlx::query(
            "UPDATE upstream_token_state
             SET last_login_attempt_at = NULL,
                 last_successful_login_at = NULL,
                 next_login_attempt_at = NULL,
                 failed_login_window_start = NULL,
                 failed_login_count = 0",
        )
        .execute(&db.pool)
        .await
        .unwrap();
    };

    // 2. Empty / invalid format expired_at
    for bad in ["   ", "not-a-timestamp"] {
        reset_attempt().await;
        *mock_state.login_expired_at.lock().unwrap() = Some(bad.to_string());
        let err = client.sync_once_at(&db.pool, t0).await.unwrap_err();
        assert!(matches!(err, LiveSyncError::UpstreamParse(_)));
        let (tok, res): (Option<String>, Option<String>) = sqlx::query_as(
            "SELECT encrypted_token_ref, last_login_result FROM upstream_token_state LIMIT 1",
        )
        .fetch_one(&db.pool)
        .await
        .unwrap();
        assert!(tok.is_none());
        assert_eq!(res.as_deref(), Some("invalid_expired_at"));
    }

    // 3. Already-expired / at-now expired_at
    for past in ["2026-12-11 08:00:00", "2026-12-11 07:59:59"] {
        reset_attempt().await;
        *mock_state.login_expired_at.lock().unwrap() = Some(past.to_string());
        let err = client.sync_once_at(&db.pool, t0).await.unwrap_err();
        assert!(matches!(err, LiveSyncError::AuthRejected(401)));
        let (tok, res): (Option<String>, Option<String>) = sqlx::query_as(
            "SELECT encrypted_token_ref, last_login_result FROM upstream_token_state LIMIT 1",
        )
        .fetch_one(&db.pool)
        .await
        .unwrap();
        assert!(tok.is_none());
        assert_eq!(res.as_deref(), Some("expired_token_received"));
    }
    assert_eq!(mock_state.volcano_calls.load(Ordering::SeqCst), 0);

    let live_count: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM upstream_cache WHERE classification = 'live'")
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert_eq!(live_count, 0);

    // 4. Valid future expired_at succeeds and marks cache live
    reset_attempt().await;
    *mock_state.login_expired_at.lock().unwrap() = Some("2026-12-14 00:00:00".to_string());
    let report = client.sync_once_at(&db.pool, t0).await.unwrap();
    assert!(report.volcanoes_synced >= 1);
    let (tok, res): (Option<String>, Option<String>) = sqlx::query_as(
        "SELECT encrypted_token_ref, last_login_result FROM upstream_token_state LIMIT 1",
    )
    .fetch_one(&db.pool)
    .await
    .unwrap();
    assert!(tok.is_some());
    assert_eq!(res.as_deref(), Some("ok"));
    let live_count_after: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM upstream_cache WHERE classification = 'live'")
            .fetch_one(&db.pool)
            .await
            .unwrap();
    assert!(live_count_after >= 1);

    server_handle.abort();
    db.cleanup().await;
}

#[tokio::test]
async fn definite_connect_failure_uses_budget_while_ambiguous_outcomes_enforce_one_hour_cooldown() {
    // 1. Definite connect failure (closed local port, is_connect() == true) keeps the 10/hour
    //    retry budget usable with 60s backoff and blocks the 11th attempt locally.
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let closed_port = listener.local_addr().unwrap().port();
    drop(listener);

    let db1 = TempDb::create().await;
    let client1 = LiveMagmaClient::new(
        mock_live_config(format!("http://127.0.0.1:{closed_port}"), 60, 5000),
        [0x91; 32],
    )
    .expect("build client");
    let t0 = datetime!(2026-12-11 08:00:00 UTC);

    for i in 0..10 {
        let err = client1
            .sync_once_at(&db1.pool, t0 + TimeDuration::seconds((i as i64) * 65))
            .await
            .unwrap_err();
        assert!(
            matches!(err, LiveSyncError::UpstreamHttp(_)),
            "attempt {i} expected transport UpstreamHttp, got {err:?}"
        );
    }
    let (count1, res1, succ1): (i64, Option<String>, Option<time::OffsetDateTime>) = sqlx::query_as(
        "SELECT failed_login_count, last_login_result, last_successful_login_at FROM upstream_token_state LIMIT 1",
    )
    .fetch_one(&db1.pool)
    .await
    .unwrap();
    assert_eq!(count1, 10);
    assert_eq!(res1.as_deref(), Some("transport_connect_error"));
    assert!(
        succ1.is_none(),
        "definite connect error must not consume the 1/hour successful-login slot"
    );

    let eleventh_err = client1
        .sync_once_at(&db1.pool, t0 + TimeDuration::seconds(10 * 65))
        .await
        .unwrap_err();
    assert!(matches!(
        eleventh_err,
        LiveSyncError::LoginFailureBudgetExhausted
    ));
    db1.cleanup().await;

    // 2. Ambiguous outcome: HTTP 200 with malformed JSON may have caused upstream to issue a
    //    token, so it MUST enforce a conservative 1-hour cooldown (LoginCooldownActive) without
    //    allowing 10 retries inside the hour.
    let db2 = TempDb::create().await;
    let mock_state = MockMagmaState::new();
    mock_state.login_status.store(2001, Ordering::SeqCst);
    let (base_url, server_handle) = spawn_mock_magma(mock_state.clone()).await;

    let client2 = LiveMagmaClient::new(mock_live_config(base_url, 60, 5000), [0x92; 32])
        .expect("build client2");

    let first_err = client2.sync_once_at(&db2.pool, t0).await.unwrap_err();
    assert!(matches!(first_err, LiveSyncError::UpstreamParse(_)));
    let (count2, res2, succ2): (i64, Option<String>, Option<time::OffsetDateTime>) = sqlx::query_as(
        "SELECT failed_login_count, last_login_result, last_successful_login_at FROM upstream_token_state LIMIT 1",
    )
    .fetch_one(&db2.pool)
    .await
    .unwrap();
    assert_eq!(count2, 1);
    assert_eq!(res2.as_deref(), Some("invalid_login_json"));
    assert!(succ2.is_some());
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // Retry after 65s backoff MUST be rejected by conservative 1-hour cooldown (0 extra upstream calls)
    let second_err = client2
        .sync_once_at(&db2.pool, t0 + TimeDuration::seconds(65))
        .await
        .unwrap_err();
    assert!(
        matches!(second_err, LiveSyncError::LoginCooldownActive),
        "expected conservative 1h cooldown, got {second_err:?}"
    );
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 1);

    // After 61 minutes, upstream recovers and login succeeds cleanly
    mock_state.login_status.store(200, Ordering::SeqCst);
    let recovered = client2
        .sync_once_at(&db2.pool, t0 + TimeDuration::minutes(61))
        .await
        .unwrap();
    assert!(recovered.volcanoes_synced >= 1);
    assert_eq!(mock_state.login_calls.load(Ordering::SeqCst), 2);

    server_handle.abort();
    db2.cleanup().await;

    // 3. Ambiguous transport error after send (server drops connection mid-response without sending
    //    HTTP status) MUST also retain the conservative 1-hour cooldown.
    let drop_listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let drop_port = drop_listener.local_addr().unwrap().port();
    let drop_calls = Arc::new(AtomicUsize::new(0));
    let drop_calls_srv = drop_calls.clone();
    let drop_handle = tokio::spawn(async move {
        while let Ok((socket, _)) = drop_listener.accept().await {
            drop_calls_srv.fetch_add(1, Ordering::SeqCst);
            drop(socket);
        }
    });

    let db3 = TempDb::create().await;
    let client3 = LiveMagmaClient::new(
        mock_live_config(format!("http://127.0.0.1:{drop_port}"), 60, 5000),
        [0x93; 32],
    )
    .expect("build client3");
    let drop_err = client3.sync_once_at(&db3.pool, t0).await.unwrap_err();
    assert!(matches!(drop_err, LiveSyncError::UpstreamHttp(_)));
    let (res3, succ3): (Option<String>, Option<time::OffsetDateTime>) = sqlx::query_as(
        "SELECT last_login_result, last_successful_login_at FROM upstream_token_state LIMIT 1",
    )
    .fetch_one(&db3.pool)
    .await
    .unwrap();
    assert_eq!(res3.as_deref(), Some("transport_ambiguous"));
    assert!(succ3.is_some());

    let retry_drop = client3
        .sync_once_at(&db3.pool, t0 + TimeDuration::seconds(65))
        .await
        .unwrap_err();
    assert!(matches!(retry_drop, LiveSyncError::LoginCooldownActive));
    assert_eq!(drop_calls.load(Ordering::SeqCst), 1);

    drop_handle.abort();
    db3.cleanup().await;
}
