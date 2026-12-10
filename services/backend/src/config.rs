use std::net::SocketAddr;
use uuid::Uuid;

pub const DEFAULT_FIXTURE_LEASE_KEY_ID: &str = "10000000-0000-4000-8000-000000000099";
pub const DEFAULT_FIXTURE_LEASE_SEED: [u8; 32] = [0x22; 32];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MagmaMode {
    Fixture,
    Live,
}

impl MagmaMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Fixture => "fixture",
            Self::Live => "live",
        }
    }
}

#[derive(Debug, Clone)]
pub struct Config {
    pub bind_addr: SocketAddr,
    pub database_url: String,
    pub magma_mode: MagmaMode,
    pub magma_base_url: Option<String>,
    pub magma_app_id: Option<String>,
    pub magma_secret_key: Option<String>,
    pub lease_signing_key_id: Uuid,
    pub lease_signing_seed: [u8; 32],
}

#[derive(Debug, thiserror::Error)]
pub enum ConfigError {
    #[error("missing required environment variable: {0}")]
    MissingEnv(&'static str),
    #[error("invalid BIND_ADDR '{0}': {1}")]
    InvalidBindAddr(String, std::net::AddrParseError),
    #[error("invalid MAGMA_MODE '{0}': expected 'fixture' or 'live'")]
    InvalidMagmaMode(String),
    #[error("MAGMA_MODE=live requires {0} to be set and non-empty")]
    MissingLiveConfig(&'static str),
    #[error("invalid {0}: {1}")]
    InvalidValue(&'static str, String),
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        let bind_raw = std::env::var("BIND_ADDR").unwrap_or_else(|_| "127.0.0.1:8080".to_string());
        let bind_addr = bind_raw
            .parse::<SocketAddr>()
            .map_err(|e| ConfigError::InvalidBindAddr(bind_raw, e))?;

        let database_url =
            non_empty_env("DATABASE_URL").ok_or(ConfigError::MissingEnv("DATABASE_URL"))?;

        let mode_raw = std::env::var("MAGMA_MODE").unwrap_or_else(|_| "fixture".to_string());
        let magma_mode = match mode_raw.trim().to_ascii_lowercase().as_str() {
            "fixture" => MagmaMode::Fixture,
            "live" => MagmaMode::Live,
            other => return Err(ConfigError::InvalidMagmaMode(other.to_string())),
        };

        let magma_base_url = non_empty_env("MAGMA_BASE_URL");
        let magma_app_id = non_empty_env("MAGMA_APP_ID");
        let magma_secret_key = non_empty_env("MAGMA_SECRET_KEY");

        let key_id_opt =
            match non_empty_env("LEASE_SIGNING_KEY_ID") {
                Some(raw) => Some(Uuid::parse_str(&raw).map_err(|e| {
                    ConfigError::InvalidValue("LEASE_SIGNING_KEY_ID", e.to_string())
                })?),
                None => None,
            };
        let seed_opt = match non_empty_env("LEASE_SIGNING_KEY_HEX") {
            Some(raw) => Some(parse_hex_32(&raw).map_err(|msg| {
                ConfigError::InvalidValue("LEASE_SIGNING_KEY_HEX", msg.to_string())
            })?),
            None => None,
        };

        if magma_mode == MagmaMode::Live {
            if magma_base_url.is_none() {
                return Err(ConfigError::MissingLiveConfig("MAGMA_BASE_URL"));
            }
            if magma_app_id.is_none() {
                return Err(ConfigError::MissingLiveConfig("MAGMA_APP_ID"));
            }
            if magma_secret_key.is_none() {
                return Err(ConfigError::MissingLiveConfig("MAGMA_SECRET_KEY"));
            }
            if key_id_opt.is_none() {
                return Err(ConfigError::MissingLiveConfig("LEASE_SIGNING_KEY_ID"));
            }
            if seed_opt.is_none() {
                return Err(ConfigError::MissingLiveConfig("LEASE_SIGNING_KEY_HEX"));
            }
        }

        let lease_signing_key_id = match key_id_opt {
            Some(id) => id,
            None => Uuid::parse_str(DEFAULT_FIXTURE_LEASE_KEY_ID).map_err(|e| {
                ConfigError::InvalidValue("DEFAULT_FIXTURE_LEASE_KEY_ID", e.to_string())
            })?,
        };
        let lease_signing_seed = seed_opt.unwrap_or(DEFAULT_FIXTURE_LEASE_SEED);

        Ok(Self {
            bind_addr,
            database_url,
            magma_mode,
            magma_base_url,
            magma_app_id,
            magma_secret_key,
            lease_signing_key_id,
            lease_signing_seed,
        })
    }
}

fn parse_hex_32(s: &str) -> Result<[u8; 32], &'static str> {
    if s.len() != 64 {
        return Err("expected 64 hex characters (32 bytes)");
    }
    let mut out = [0u8; 32];
    for (i, chunk) in s.as_bytes().as_chunks::<2>().0.iter().enumerate() {
        let hi = hex_nibble(chunk[0]).ok_or("invalid hex character")?;
        let lo = hex_nibble(chunk[1]).ok_or("invalid hex character")?;
        out[i] = (hi << 4) | lo;
    }
    Ok(out)
}

fn hex_nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn non_empty_env(key: &str) -> Option<String> {
    std::env::var(key)
        .ok()
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}
