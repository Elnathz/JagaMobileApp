use std::{
    fmt,
    net::{IpAddr, SocketAddr},
};

use uuid::Uuid;

pub const MIN_POLL_INTERVAL_SECONDS: u64 = 3;
pub const MAX_QUOTA_PER_MINUTE: i64 = 60;
pub const MAX_QUOTA_PER_DAY: i64 = 5_000;
pub const APPROVED_MAGMA_BASE_URL: &str = "https://vsi.esdm.go.id/data";
pub const APPROVED_MAGMA_AUTH_PATH: &str = "/api/login/stakeholder";
pub const APPROVED_MAGMA_VOLCANOES_PATH: &str = "/api/v2/volcano/list";
pub const APPROVED_MAGMA_REPORTS_PATH: &str = "/api/v2/volcano/var";
/// Enabled once the official PVMBG MAGMA Open API v2 live adapter is wired and G01 verified.
pub const LIVE_ADAPTER_WIRED: bool = true;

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

#[derive(Clone, PartialEq, Eq)]
pub struct LiveMagmaConfig {
    pub base_url: String,
    pub app_id: String,
    pub secret_key: String,
    pub auth_path: String,
    pub volcanoes_path: String,
    pub reports_path: String,
    pub quota_per_minute: i64,
    pub quota_per_day: i64,
    pub cache_ttl_seconds: i64,
}

impl fmt::Debug for LiveMagmaConfig {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("LiveMagmaConfig")
            .field("base_url", &self.base_url)
            .field("app_id", &"[REDACTED]")
            .field("secret_key", &"[REDACTED]")
            .field("auth_path", &self.auth_path)
            .field("volcanoes_path", &self.volcanoes_path)
            .field("reports_path", &self.reports_path)
            .field("quota_per_minute", &self.quota_per_minute)
            .field("quota_per_day", &self.quota_per_day)
            .field("cache_ttl_seconds", &self.cache_ttl_seconds)
            .finish()
    }
}

#[derive(Clone)]
pub struct Config {
    pub bind_addr: SocketAddr,
    pub trusted_proxy_ip: Option<IpAddr>,
    pub database_url: String,
    pub magma_mode: MagmaMode,
    pub live_magma: Option<LiveMagmaConfig>,
    pub lease_signing_key_id: Uuid,
    pub lease_signing_seed: [u8; 32],
}

impl fmt::Debug for Config {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Config")
            .field("bind_addr", &self.bind_addr)
            .field("database_url", &"[REDACTED]")
            .field("magma_mode", &self.magma_mode)
            .field("live_magma", &self.live_magma)
            .field("lease_signing_key_id", &self.lease_signing_key_id)
            .field("lease_signing_seed", &"[REDACTED]")
            .finish()
    }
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
    #[error("MAGMA_MODE=live blocked (gate G01/G06 unverified): {0}")]
    LiveGateUnverified(&'static str),
    #[error("invalid configuration for {0}: {1}")]
    InvalidValue(&'static str, String),
    #[error("unsafe seed target rejected: {0}")]
    UnsafeSeedTarget(String),
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| {
            std::env::var(key)
                .ok()
                .map(|v| v.trim().to_string())
                .filter(|v| !v.is_empty())
        })
    }

    pub fn from_lookup<F>(lookup: F) -> Result<Self, ConfigError>
    where
        F: Fn(&str) -> Option<String>,
    {
        let bind_raw = lookup("BIND_ADDR").unwrap_or_else(|| "127.0.0.1:8080".to_string());
        let bind_addr = bind_raw
            .parse::<SocketAddr>()
            .map_err(|e| ConfigError::InvalidBindAddr(bind_raw, e))?;

        let database_url = lookup("DATABASE_URL").ok_or(ConfigError::MissingEnv("DATABASE_URL"))?;
        let trusted_proxy_ip = lookup("TRUSTED_PROXY_IP")
            .map(|value| {
                value.parse::<IpAddr>().map_err(|_| {
                    ConfigError::InvalidValue(
                        "TRUSTED_PROXY_IP",
                        "must be a single IP address".to_string(),
                    )
                })
            })
            .transpose()?;

        let mode_raw = lookup("MAGMA_MODE").unwrap_or_else(|| "fixture".to_string());
        let magma_mode = match mode_raw.trim().to_ascii_lowercase().as_str() {
            "fixture" => MagmaMode::Fixture,
            "live" => MagmaMode::Live,
            other => return Err(ConfigError::InvalidMagmaMode(other.to_string())),
        };

        let key_id_opt =
            match lookup("LEASE_SIGNING_KEY_ID") {
                Some(raw) => Some(Uuid::parse_str(&raw).map_err(|e| {
                    ConfigError::InvalidValue("LEASE_SIGNING_KEY_ID", e.to_string())
                })?),
                None => None,
            };
        let seed_opt = match lookup("LEASE_SIGNING_KEY_HEX") {
            Some(raw) => Some(parse_hex_32(&raw).map_err(|msg| {
                ConfigError::InvalidValue("LEASE_SIGNING_KEY_HEX", msg.to_string())
            })?),
            None => None,
        };

        let live_magma = if magma_mode == MagmaMode::Live {
            let parsed = parse_live_magma_config(&lookup)?;
            if key_id_opt.is_none() {
                return Err(ConfigError::MissingLiveConfig("LEASE_SIGNING_KEY_ID"));
            }
            if seed_opt.is_none() {
                return Err(ConfigError::MissingLiveConfig("LEASE_SIGNING_KEY_HEX"));
            }
            Some(parsed)
        } else {
            None
        };

        let lease_signing_key_id = match key_id_opt {
            Some(id) => id,
            None => Uuid::parse_str(DEFAULT_FIXTURE_LEASE_KEY_ID).map_err(|e| {
                ConfigError::InvalidValue("DEFAULT_FIXTURE_LEASE_KEY_ID", e.to_string())
            })?,
        };
        let lease_signing_seed = seed_opt.unwrap_or(DEFAULT_FIXTURE_LEASE_SEED);

        Ok(Self {
            bind_addr,
            trusted_proxy_ip,
            database_url,
            magma_mode,
            live_magma,
            lease_signing_key_id,
            lease_signing_seed,
        })
    }

    pub fn is_live_gate_ready(&self) -> bool {
        self.magma_mode == MagmaMode::Live && self.live_magma.is_some() && LIVE_ADAPTER_WIRED
    }
}

fn parse_live_magma_config<F>(lookup: &F) -> Result<LiveMagmaConfig, ConfigError>
where
    F: Fn(&str) -> Option<String>,
{
    let verified = lookup("MAGMA_LIVE_MAPPING_VERIFIED")
        .map(|v| v.eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    if !verified {
        return Err(ConfigError::LiveGateUnverified(
            "MAGMA_LIVE_MAPPING_VERIFIED must be 'true' after G01/G06 verification",
        ));
    }

    let raw_base_url = require_non_placeholder(lookup, "MAGMA_BASE_URL")?;
    if !raw_base_url.starts_with("https://") {
        return Err(ConfigError::InvalidValue(
            "MAGMA_BASE_URL",
            "must start with https://".to_string(),
        ));
    }
    let base_url = raw_base_url.trim_end_matches('/').to_string();
    if base_url != APPROVED_MAGMA_BASE_URL {
        return Err(ConfigError::InvalidValue(
            "MAGMA_BASE_URL",
            format!("must match approved MAGMA base URL ({APPROVED_MAGMA_BASE_URL})"),
        ));
    }

    let app_id = require_non_placeholder(lookup, "MAGMA_APP_ID")?;
    let secret_key = require_non_placeholder(lookup, "MAGMA_SECRET_KEY")?;
    let auth_path = require_approved_api_path(lookup, "MAGMA_AUTH_PATH", APPROVED_MAGMA_AUTH_PATH)?;
    let volcanoes_path = require_approved_api_path(
        lookup,
        "MAGMA_VOLCANOES_PATH",
        APPROVED_MAGMA_VOLCANOES_PATH,
    )?;
    let reports_path =
        require_approved_api_path(lookup, "MAGMA_REPORTS_PATH", APPROVED_MAGMA_REPORTS_PATH)?;

    let quota_per_minute =
        require_bounded_i64(lookup, "MAGMA_QUOTA_PER_MINUTE", 1, MAX_QUOTA_PER_MINUTE)?;
    let quota_per_day = require_bounded_i64(
        lookup,
        "MAGMA_QUOTA_PER_DAY",
        quota_per_minute,
        MAX_QUOTA_PER_DAY,
    )?;
    let cache_ttl_seconds = require_positive_i64(
        lookup,
        "MAGMA_CACHE_TTL_SECONDS",
        MIN_POLL_INTERVAL_SECONDS as i64,
    )?;

    Ok(LiveMagmaConfig {
        base_url,
        app_id,
        secret_key,
        auth_path,
        volcanoes_path,
        reports_path,
        quota_per_minute,
        quota_per_day,
        cache_ttl_seconds,
    })
}

fn require_non_placeholder<F>(lookup: &F, key: &'static str) -> Result<String, ConfigError>
where
    F: Fn(&str) -> Option<String>,
{
    let val = lookup(key).ok_or(ConfigError::MissingLiveConfig(key))?;
    if is_placeholder_value(&val) {
        return Err(ConfigError::LiveGateUnverified(key));
    }
    Ok(val)
}

fn require_approved_api_path<F>(
    lookup: &F,
    key: &'static str,
    approved: &'static str,
) -> Result<String, ConfigError>
where
    F: Fn(&str) -> Option<String>,
{
    let val = require_non_placeholder(lookup, key)?;
    if !val.starts_with('/') || val.len() < 2 {
        return Err(ConfigError::InvalidValue(
            key,
            "must be a valid path starting with '/'".to_string(),
        ));
    }
    if val != approved {
        return Err(ConfigError::InvalidValue(
            key,
            format!("must match approved MAGMA endpoint path ({approved})"),
        ));
    }
    Ok(val)
}

fn require_bounded_i64<F>(
    lookup: &F,
    key: &'static str,
    min_value: i64,
    max_value: i64,
) -> Result<i64, ConfigError>
where
    F: Fn(&str) -> Option<String>,
{
    let parsed = require_positive_i64(lookup, key, min_value)?;
    if parsed > max_value {
        return Err(ConfigError::InvalidValue(
            key,
            format!("must be <= {max_value} (official MAGMA quota ceiling)"),
        ));
    }
    Ok(parsed)
}

fn require_positive_i64<F>(
    lookup: &F,
    key: &'static str,
    min_value: i64,
) -> Result<i64, ConfigError>
where
    F: Fn(&str) -> Option<String>,
{
    let raw = lookup(key).ok_or(ConfigError::MissingLiveConfig(key))?;
    let parsed = raw
        .parse::<i64>()
        .map_err(|_| ConfigError::InvalidValue(key, "must be a valid integer".to_string()))?;
    if parsed < min_value {
        return Err(ConfigError::InvalidValue(
            key,
            format!("must be >= {min_value}"),
        ));
    }
    Ok(parsed)
}

fn is_placeholder_value(val: &str) -> bool {
    let lower = val.trim().to_ascii_lowercase();
    lower.is_empty()
        || lower == "tbd"
        || lower.contains("changeme")
        || lower.contains("change_me")
        || lower.contains("placeholder")
        || lower.contains("example.com")
        || lower.contains("example.org")
        || (lower.starts_with('<') && lower.ends_with('>'))
}

pub fn extract_postgres_db_name(database_url: &str) -> Option<String> {
    let rest = database_url
        .trim()
        .strip_prefix("postgres://")
        .or_else(|| database_url.trim().strip_prefix("postgresql://"))?;
    let no_frag = rest.split('#').next().unwrap_or(rest);
    let no_query = no_frag.split('?').next().unwrap_or(no_frag);
    let (_, db_part) = no_query.split_once('/')?;
    let db_name = db_part.trim().trim_end_matches('/');
    if db_name.is_empty() || db_name.contains('/') {
        return None;
    }
    Some(db_name.to_string())
}

/// Refuses running synthetic fixture seed on anything other than an explicit fixture/test database
/// with MAGMA_MODE=fixture.
pub fn validate_fixture_seed_target(
    mode: MagmaMode,
    database_url: &str,
) -> Result<String, ConfigError> {
    if mode != MagmaMode::Fixture {
        return Err(ConfigError::UnsafeSeedTarget(
            "seed hanya diizinkan pada MAGMA_MODE=fixture".to_string(),
        ));
    }

    let db_name = extract_postgres_db_name(database_url).ok_or_else(|| {
        ConfigError::UnsafeSeedTarget(
            "DATABASE_URL harus mencantumkan nama database PostgreSQL yang eksplisit".to_string(),
        )
    })?;

    let lower = db_name.to_ascii_lowercase();
    if lower.contains("live") || lower.contains("prod") {
        return Err(ConfigError::UnsafeSeedTarget(format!(
            "nama database '{db_name}' terindikasi live/production"
        )));
    }
    if !lower.contains("fixture") && !lower.contains("test") {
        return Err(ConfigError::UnsafeSeedTarget(format!(
            "nama database '{db_name}' harus eksplisit mengandung 'fixture' atau 'test'"
        )));
    }

    Ok(db_name)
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
