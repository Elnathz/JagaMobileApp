use std::time::Duration;

use jaga_backend::{
    app_state::AppState,
    build_router,
    config::Config,
    magma::live::{spawn_live_magma_poller, LiveMagmaClient},
};
use sqlx::postgres::PgPoolOptions;
use tokio::net::TcpListener;
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt, EnvFilter};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _ = dotenvy::dotenv();

    tracing_subscriber::registry()
        .with(EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")))
        .with(tracing_subscriber::fmt::layer().json())
        .init();

    let migrate_only = std::env::args().any(|a| a == "--migrate-only")
        || matches!(
            std::env::var("MIGRATE_ONLY").ok().as_deref(),
            Some("1" | "true" | "TRUE")
        );
    let auto_migrate = !matches!(
        std::env::var("AUTO_MIGRATE").ok().as_deref(),
        Some("0" | "false" | "FALSE")
    );

    if migrate_only {
        let migration_url = std::env::var("MIGRATION_DATABASE_URL")
            .or_else(|_| std::env::var("DATABASE_URL"))
            .map_err(|_| "MIGRATION_DATABASE_URL or DATABASE_URL must be set for --migrate-only")?;
        let db = PgPoolOptions::new()
            .max_connections(2)
            .min_connections(0)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&migration_url)
            .await?;
        sqlx::migrate!("./migrations").run(&db).await?;
        tracing::info!("database migrations applied (--migrate-only)");
        return Ok(());
    }

    let cfg = Config::from_env()?;

    let db = PgPoolOptions::new()
        .max_connections(5)
        .min_connections(0)
        .acquire_timeout(Duration::from_secs(3))
        .connect(&cfg.database_url)
        .await?;

    if auto_migrate {
        sqlx::migrate!("./migrations").run(&db).await?;
    }

    let state = AppState::from_config(db.clone(), &cfg);
    state.ensure_server_trust_key().await?;

    let poller_handle = if cfg.is_live_gate_ready() {
        if let Some(live_cfg) = cfg.live_magma.clone() {
            let live_client = LiveMagmaClient::new(live_cfg, cfg.lease_signing_seed)?;
            tracing::info!(
                poll_interval_secs = live_client.poll_interval().as_secs(),
                "starting background MAGMA live poller"
            );
            let supplemental_verified =
                std::env::var("MAGMA_SUPPLEMENTAL_VERIFIED").as_deref() == Ok("true");
            Some(spawn_live_magma_poller(
                live_client,
                db.clone(),
                supplemental_verified,
            ))
        } else {
            None
        }
    } else {
        None
    };

    let app = build_router(state);

    let listener = TcpListener::bind(cfg.bind_addr).await?;
    tracing::info!(
        addr = %cfg.bind_addr,
        mode = cfg.magma_mode.as_str(),
        live_gate_ready = cfg.is_live_gate_ready(),
        "jaga_backend listening"
    );

    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;

    if let Some(handle) = poller_handle {
        handle.abort();
    }

    Ok(())
}

async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };

    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut sig) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            sig.recv().await;
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
    tracing::info!("shutdown signal received");
}
