use sqlx::PgPool;

use crate::config::MagmaMode;

#[derive(Debug, Clone)]
pub struct AppState {
    pub db: PgPool,
    pub magma_mode: MagmaMode,
}

impl AppState {
    pub fn new(db: PgPool, magma_mode: MagmaMode) -> Self {
        Self { db, magma_mode }
    }
}
