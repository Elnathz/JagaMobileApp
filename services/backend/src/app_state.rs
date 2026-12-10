use sqlx::PgPool;

use crate::config::{Config, MagmaMode};

#[derive(Debug, Clone)]
pub struct AppState {
    pub db: PgPool,
    pub magma_mode: MagmaMode,
    pub live_gate_ready: bool,
}

impl AppState {
    pub fn new(db: PgPool, magma_mode: MagmaMode) -> Self {
        Self {
            db,
            magma_mode,
            live_gate_ready: false,
        }
    }

    pub fn from_config(db: PgPool, cfg: &Config) -> Self {
        Self {
            db,
            magma_mode: cfg.magma_mode,
            live_gate_ready: cfg.is_live_gate_ready(),
        }
    }
}
