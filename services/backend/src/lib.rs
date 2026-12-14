pub mod api;
pub mod app_state;
pub mod auth;
pub mod config;
pub mod devices;
pub mod error;
pub mod magma;
pub mod middleware;
pub mod sync;

use axum::{
    extract::DefaultBodyLimit,
    routing::{get, patch, post},
    Router,
};
use tower_http::{
    limit::RequestBodyLimitLayer,
    request_id::{MakeRequestUuid, PropagateRequestIdLayer, SetRequestIdLayer},
    trace::TraceLayer,
};

use crate::{
    api::{
        accounts::{
            create_account, disable_account, issue_grant, list_accounts, reset_account_password,
            revoke_grant,
        },
        assistance::{
            create_task, list_help_requests, list_tasks, resolve_help_request, review_task,
        },
        auth::{change_password, login, logout, refresh_session},
        cycles::{close_cycle, get_report_detail, list_reports, open_cycle, supersede_cycle},
        dashboard::get_dashboard,
        devices::{get_device_trust, provision_device, revoke_device},
        governance::{
            ack_handover, create_handover, create_paper_transcription, list_contingency_journals,
            list_followup_cases, list_handover_recipients, list_handovers, list_review_cases,
            map_contingency_journal, resolve_review_case,
        },
        health::{health, ready},
        operations::{
            amend_operation_targets, close_operation, create_operation, get_operational_map,
            list_operation_stays, list_operation_targets, list_operation_whereabouts,
            list_operations, list_visitors, match_visitor, open_operation,
        },
        public::{list_public_guides, list_public_volcanoes, list_volcano_reports},
        realtime::{list_inbox, mark_inbox_read, stream_events},
        recovery::{
            act_on_recovery_case, create_operation_evaluation, create_recovery_case,
            get_lifecycle_phase, get_operation_evaluation, list_recovery_case_history,
            list_recovery_cases, transition_lifecycle_phase,
        },
        reporting::{commit_csv_import, export_aggregate_report, preview_csv_import},
        road_reports::{
            corroborate_road_report, create_road_report, endorse_road_report,
            get_road_report_photo, list_community_road_reports, list_road_reports,
            verify_road_report,
        },
        roster::{
            create_area, create_household, create_resident, get_resident_needs,
            get_resident_priority, list_areas, list_households, list_residents,
            override_resident_priority, update_resident_profile, upsert_resident_need,
        },
        routing::{calculate_public_route, get_public_roads},
        sites::{create_site, get_site_occupancy, list_public_sites, list_sites, patch_site},
        sync::{pull_sync_changes, submit_sync_events},
        sync_pull::{get_bootstrap, pull_sync_projections},
        wms::proxy_geohazard_wms,
    },
    app_state::AppState,
};

const MAX_BODY_BYTES: usize = 256 * 1024;
const MAX_SYNC_BODY_BYTES: usize = 64 * 1024;
const MAX_ADMIN_BODY_BYTES: usize = 16 * 1024;
const MAX_ROAD_REPORT_BODY_BYTES: usize = 1_500_000;

pub fn build_router(state: AppState) -> Router {
    let admin_auth_routes = Router::new()
        .route(
            "/api/v1/family-roster-requests/{id}/review",
            post(api::family_corrections::review_family_request),
        )
        .route(
            "/api/v1/family-roster-requests",
            get(api::family_corrections::list_family_requests)
                .post(api::family_corrections::create_family_request),
        )
        .route("/api/v1/auth/login", post(login))
        .route("/api/v1/auth/change-password", post(change_password))
        .route("/api/v1/auth/refresh", post(refresh_session))
        .route("/api/v1/auth/logout", post(logout))
        .route("/api/v1/devices/provision", post(provision_device))
        .route("/api/v1/devices/trust", get(get_device_trust))
        .route("/api/v1/devices/{id}/revoke", post(revoke_device))
        .route("/api/v1/accounts", get(list_accounts).post(create_account))
        .route("/api/v1/accounts/{id}/reset", post(reset_account_password))
        .route("/api/v1/accounts/{id}/disable", post(disable_account))
        .route("/api/v1/grants", post(issue_grant))
        .route("/api/v1/grants/{id}/revoke", post(revoke_grant))
        .route("/api/v1/reports", get(list_reports))
        .route("/api/v1/reports/{id}", get(get_report_detail))
        .route("/api/v1/cycles", post(open_cycle))
        .route("/api/v1/cycles/{id}/close", post(close_cycle))
        .route("/api/v1/cycles/{id}/supersede", post(supersede_cycle))
        .route("/api/v1/dashboard", get(get_dashboard))
        .route("/api/v1/help-requests", get(list_help_requests))
        .route(
            "/api/v1/help-requests/{id}/resolve",
            post(resolve_help_request),
        )
        .route("/api/v1/tasks", get(list_tasks).post(create_task))
        .route("/api/v1/tasks/{id}/review", post(review_task))
        .route("/api/v1/bootstrap", get(get_bootstrap))
        .route("/api/v1/sync/changes", get(pull_sync_changes))
        .route("/api/v1/sync/pull", get(pull_sync_projections))
        .route("/api/v1/stream", get(stream_events))
        .route("/api/v1/inbox", get(list_inbox))
        .route("/api/v1/inbox/{id}/read", post(mark_inbox_read))
        .route("/api/v1/areas", get(list_areas).post(create_area))
        .route(
            "/api/v1/households",
            get(list_households).post(create_household),
        )
        .route(
            "/api/v1/residents",
            get(list_residents).post(create_resident),
        )
        .route(
            "/api/v1/residents/{id}/needs",
            get(get_resident_needs).post(upsert_resident_need),
        )
        .route(
            "/api/v1/residents/{id}/profile",
            post(update_resident_profile),
        )
        .route(
            "/api/v1/residents/{id}/priority",
            get(get_resident_priority),
        )
        .route(
            "/api/v1/residents/{id}/priority/override",
            post(override_resident_priority),
        )
        .route(
            "/api/v1/road-reports/community",
            get(list_community_road_reports),
        )
        .route(
            "/api/v1/road-reports/{id}/endorse",
            post(endorse_road_report),
        )
        .route("/api/v1/road-reports/{id}/verify", post(verify_road_report))
        .route(
            "/api/v1/road-reports/{id}/corroborate",
            post(corroborate_road_report),
        )
        .route(
            "/api/v1/road-reports/{id}/photo",
            get(get_road_report_photo),
        )
        .route("/api/v1/sites", get(list_sites).post(create_site))
        .route("/api/v1/sites/{id}", patch(patch_site))
        .route("/api/v1/sites/{id}/occupancy", get(get_site_occupancy))
        .route(
            "/api/v1/operations",
            get(list_operations).post(create_operation),
        )
        .route("/api/v1/operations/{id}/open", post(open_operation))
        .route(
            "/api/v1/operations/{id}/amend-targets",
            post(amend_operation_targets),
        )
        .route("/api/v1/operations/{id}/close", post(close_operation))
        .route(
            "/api/v1/operations/{id}/targets",
            get(list_operation_targets),
        )
        .route(
            "/api/v1/operations/{id}/whereabouts",
            get(list_operation_whereabouts),
        )
        .route("/api/v1/operations/{id}/stays", get(list_operation_stays))
        .route("/api/v1/visitors", get(list_visitors))
        .route("/api/v1/visitors/{id}/match", post(match_visitor))
        .route("/api/v1/map/operational", get(get_operational_map))
        .route(
            "/api/v1/recovery/cases",
            get(list_recovery_cases).post(create_recovery_case),
        )
        .route(
            "/api/v1/recovery/cases/{id}/actions",
            post(act_on_recovery_case),
        )
        .route(
            "/api/v1/recovery/cases/{id}/history",
            get(list_recovery_case_history),
        )
        .route(
            "/api/v1/lifecycle/phase",
            get(get_lifecycle_phase).post(transition_lifecycle_phase),
        )
        .route(
            "/api/v1/operations/{id}/evaluation",
            get(get_operation_evaluation).post(create_operation_evaluation),
        )
        .route("/api/v1/contingency", get(list_contingency_journals))
        .route(
            "/api/v1/contingency/{id}/map",
            post(map_contingency_journal),
        )
        .route("/api/v1/reviews", get(list_review_cases))
        .route("/api/v1/reviews/{id}/resolve", post(resolve_review_case))
        .route(
            "/api/v1/paper-transcriptions",
            post(create_paper_transcription),
        )
        .route(
            "/api/v1/handovers",
            get(list_handovers).post(create_handover),
        )
        .route(
            "/api/v1/handovers/recipients",
            get(list_handover_recipients),
        )
        .route("/api/v1/handovers/{id}/ack", post(ack_handover))
        .route("/api/v1/followups", get(list_followup_cases))
        .route(
            "/api/v1/reports/aggregate/export",
            get(export_aggregate_report),
        )
        .layer(RequestBodyLimitLayer::new(MAX_ADMIN_BODY_BYTES));

    let csv_import_routes = Router::new()
        .route("/api/v1/roster/import/preview", post(preview_csv_import))
        .route("/api/v1/roster/import/commit", post(commit_csv_import))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES));

    let sync_event_routes = Router::new()
        .route("/api/v1/sync/events", post(submit_sync_events))
        .layer(RequestBodyLimitLayer::new(MAX_SYNC_BODY_BYTES));

    let road_report_routes = Router::new()
        .route(
            "/api/v1/road-reports",
            get(list_road_reports).post(create_road_report),
        )
        .layer(DefaultBodyLimit::max(MAX_ROAD_REPORT_BODY_BYTES));

    Router::new()
        .route("/health", get(health))
        .route("/ready", get(ready))
        .route("/api/v1/public/volcanoes", get(list_public_volcanoes))
        .route(
            "/api/v1/public/volcanoes/{id}/reports",
            get(list_volcano_reports),
        )
        .route("/api/v1/public/roads", get(get_public_roads))
        .route(
            "/api/v1/public/routes/calculate",
            post(calculate_public_route),
        )
        .route("/api/v1/public/sites", get(list_public_sites))
        .route("/api/v1/public/guides", get(list_public_guides))
        .route(
            "/api/v1/public/volcanoes/{id}/notices",
            get(api::public::list_volcano_notices),
        )
        .route(
            "/api/v1/public/geohazard/map-layer/wms",
            get(proxy_geohazard_wms),
        )
        .route(
            "/api/v1/public/geohazard/point",
            post(api::wms::check_volcanic_hazard_point),
        )
        .merge(admin_auth_routes)
        .merge(csv_import_routes)
        .merge(sync_event_routes)
        .with_state(state.clone())
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        .merge(road_report_routes.with_state(state))
        .layer(TraceLayer::new_for_http())
        .layer(PropagateRequestIdLayer::x_request_id())
        .layer(SetRequestIdLayer::x_request_id(MakeRequestUuid))
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{
        body::Body,
        http::{Request, StatusCode},
    };
    use sqlx::postgres::PgPoolOptions;
    use tower::ServiceExt;

    use crate::config::MagmaMode;

    fn lazy_test_state() -> AppState {
        let pool = PgPoolOptions::new()
            .connect_lazy("postgres://jaga:unused@127.0.0.1:5432/jaga_fixture")
            .expect("valid test postgres URL");
        AppState::new(pool, MagmaMode::Fixture)
    }

    #[tokio::test]
    async fn health_returns_200_ok() {
        let app = build_router(lazy_test_state());
        let response = app
            .oneshot(
                Request::builder()
                    .uri("/health")
                    .body(Body::empty())
                    .expect("request"),
            )
            .await
            .expect("response");

        assert_eq!(response.status(), StatusCode::OK);
    }

    #[tokio::test]
    async fn ready_returns_503_when_db_unreachable() {
        let pool = PgPoolOptions::new()
            .acquire_timeout(std::time::Duration::from_millis(150))
            .connect_lazy("postgres://jaga:unused@127.0.0.1:59999/jaga_fixture")
            .expect("valid test postgres URL");
        let app = build_router(AppState::new(pool, MagmaMode::Fixture));

        let response = app
            .oneshot(
                Request::builder()
                    .uri("/ready")
                    .body(Body::empty())
                    .expect("request"),
            )
            .await
            .expect("response");

        assert_eq!(response.status(), StatusCode::SERVICE_UNAVAILABLE);
    }

    #[tokio::test]
    async fn wms_proxy_rejects_unlisted_layer_caches_png_and_handles_unreachable_upstream() {
        use http_body_util::BodyExt;
        use std::sync::{
            atomic::{AtomicUsize, Ordering},
            Arc,
        };

        let upstream_calls = Arc::new(AtomicUsize::new(0));
        let upstream_calls_srv = upstream_calls.clone();
        let mock_upstream = Router::new().route(
            "/wms",
            get(move || {
                let calls = upstream_calls_srv.clone();
                async move {
                    calls.fetch_add(1, Ordering::SeqCst);
                    let mut png_bytes = Vec::from(b"\x89PNG\r\n\x1a\n".as_slice());
                    png_bytes.extend_from_slice(b"FAKEPNGTILE");
                    (
                        StatusCode::OK,
                        [(axum::http::header::CONTENT_TYPE, "image/png")],
                        png_bytes,
                    )
                }
            }),
        );
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
            .await
            .expect("bind mock wms upstream");
        let addr = listener.local_addr().expect("local addr");
        let srv = tokio::spawn(async move {
            axum::serve(listener, mock_upstream).await.unwrap();
        });

        let app =
            build_router(lazy_test_state().with_wms_upstream_url(format!("http://{addr}/wms")));

        // 1. Unlisted layer rejected 422
        let invalid = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/api/v1/public/geohazard/map-layer/wms?service=WMS&request=GetMap&version=1.1.1&format=image/png&srs=EPSG:3857&layers=evil:layer&width=256&height=256&bbox=11000000,-800000,12000000,-700000")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(invalid.status(), StatusCode::UNPROCESSABLE_ENTITY);

        // 2. Approved GetMap cached across repeated identical calls
        let valid_uri = "/api/v1/public/geohazard/map-layer/wms?service=WMS&request=GetMap&version=1.1.1&tiled=true&format=image/png&transparent=true&srs=EPSG:3857&layers=pmbgi:KRB_GA_2023_KSP&width=256&height=256&bbox=11000000,-800000,12000000,-700000";
        let resp1 = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri(valid_uri)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp1.status(), StatusCode::OK);
        assert_eq!(
            resp1
                .headers()
                .get(axum::http::header::CACHE_CONTROL)
                .and_then(|v| v.to_str().ok()),
            Some("public, max-age=3600")
        );
        let body1 = resp1.into_body().collect().await.unwrap().to_bytes();
        assert!(body1.starts_with(b"\x89PNG\r\n\x1a\n"));

        let resp2 = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri(valid_uri)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp2.status(), StatusCode::OK);
        assert_eq!(upstream_calls.load(Ordering::SeqCst), 1);

        // 3. GetLegendGraphic proxied & cached cleanly
        let legend_resp = app
            .oneshot(
                Request::builder()
                    .uri("/api/v1/public/geohazard/map-layer/wms?service=WMS&request=GetLegendGraphic&version=1.1.1&format=image/png&layer=pmbgi:KRB_GA_2023_KSP")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(legend_resp.status(), StatusCode::OK);
        assert_eq!(upstream_calls.load(Ordering::SeqCst), 2);

        srv.abort();

        // 4. Closed/unreachable upstream fails closed with 503
        let offline_app =
            build_router(lazy_test_state().with_wms_upstream_url(format!("http://{addr}/wms")));
        let err_resp = offline_app
            .oneshot(
                Request::builder()
                    .uri(valid_uri)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(err_resp.status(), StatusCode::SERVICE_UNAVAILABLE);
    }
}
