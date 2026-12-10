pub mod api;
pub mod app_state;
pub mod config;
pub mod error;
pub mod magma;
pub mod sync;

use axum::{routing::get, Router};
use tower_http::{
    limit::RequestBodyLimitLayer,
    request_id::{MakeRequestUuid, PropagateRequestIdLayer, SetRequestIdLayer},
    trace::TraceLayer,
};

use crate::{
    api::{
        health::{health, ready},
        public::{list_public_volcanoes, list_volcano_reports},
    },
    app_state::AppState,
};

const MAX_BODY_BYTES: usize = 256 * 1024;

pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/ready", get(ready))
        .route("/api/v1/public/volcanoes", get(list_public_volcanoes))
        .route(
            "/api/v1/public/volcanoes/{id}/reports",
            get(list_volcano_reports),
        )
        .with_state(state)
        .layer(RequestBodyLimitLayer::new(MAX_BODY_BYTES))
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
}
