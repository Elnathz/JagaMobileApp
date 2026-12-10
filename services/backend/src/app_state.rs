use std::sync::Arc;

use ed25519_dalek::SigningKey;
use sqlx::PgPool;
use tokio::sync::Semaphore;
use uuid::Uuid;

use crate::{
    auth::rate_limit::LoginRateLimiter,
    config::{Config, MagmaMode, DEFAULT_FIXTURE_LEASE_KEY_ID, DEFAULT_FIXTURE_LEASE_SEED},
};

pub const MAX_HASH_WORKERS: usize = 2;

#[derive(Debug, Clone)]
pub struct AppState {
    pub db: PgPool,
    pub magma_mode: MagmaMode,
    pub live_gate_ready: bool,
    pub hash_semaphore: Arc<Semaphore>,
    pub login_limiter: Arc<LoginRateLimiter>,
    pub lease_signing_key: Arc<SigningKey>,
    pub lease_signing_key_id: Uuid,
}

impl AppState {
    pub fn new(db: PgPool, magma_mode: MagmaMode) -> Self {
        let key_id = Uuid::parse_str(DEFAULT_FIXTURE_LEASE_KEY_ID)
            .unwrap_or_else(|_| Uuid::from_u128(0x10000000_0000_4000_8000_000000000099));
        Self::with_keys(db, magma_mode, false, key_id, DEFAULT_FIXTURE_LEASE_SEED)
    }

    pub fn from_config(db: PgPool, cfg: &Config) -> Self {
        Self::with_keys(
            db,
            cfg.magma_mode,
            cfg.is_live_gate_ready(),
            cfg.lease_signing_key_id,
            cfg.lease_signing_seed,
        )
    }

    pub fn with_keys(
        db: PgPool,
        magma_mode: MagmaMode,
        live_gate_ready: bool,
        lease_signing_key_id: Uuid,
        lease_signing_seed: [u8; 32],
    ) -> Self {
        Self {
            db,
            magma_mode,
            live_gate_ready,
            hash_semaphore: Arc::new(Semaphore::new(MAX_HASH_WORKERS)),
            login_limiter: Arc::new(LoginRateLimiter::new()),
            lease_signing_key: Arc::new(SigningKey::from_bytes(&lease_signing_seed)),
            lease_signing_key_id,
        }
    }

    pub async fn ensure_server_trust_key(&self) -> Result<(), sqlx::Error> {
        let pub_bytes = self.lease_signing_key.verifying_key().to_bytes();
        sqlx::query(
            r#"
            INSERT INTO trust_keys (key_id, purpose, public_key)
            VALUES ($1, 'lease_signing', $2)
            ON CONFLICT (key_id) DO NOTHING
            "#,
        )
        .bind(self.lease_signing_key_id)
        .bind(pub_bytes.as_slice())
        .execute(&self.db)
        .await?;
        Ok(())
    }
}
