use std::net::SocketAddr;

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
        }

        Ok(Self {
            bind_addr,
            database_url,
            magma_mode,
            magma_base_url,
            magma_app_id,
            magma_secret_key,
        })
    }
}

fn non_empty_env(key: &str) -> Option<String> {
    std::env::var(key)
        .ok()
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}
