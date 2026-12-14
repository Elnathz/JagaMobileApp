use std::{
    collections::HashMap,
    sync::Arc,
    time::{Duration, Instant},
};

use axum::{
    body::Body,
    extract::{Query, State},
    http::{header, HeaderValue, StatusCode},
    response::Response,
    Json,
};
use reqwest::redirect::Policy as RedirectPolicy;
use serde::{Deserialize, Serialize};
use tokio::sync::{Mutex, RwLock};

use crate::{
    api::envelope::{wrap_response, ApiEnvelope},
    app_state::AppState,
    config::MagmaMode,
    error::AppError,
};

pub const DEFAULT_PVMBG_WMS_URL: &str =
    "https://vsi.esdm.go.id/data/api/public/geohazard/map-layer/wms";
pub const WMS_CACHE_TTL_SECONDS: u64 = 3600;
const WMS_CACHE_MAX_ENTRIES: usize = 512;
const WMS_HTTP_TIMEOUT_SECONDS: u64 = 10;
const WMS_MAX_IMAGE_BYTES: usize = 2 * 1024 * 1024;
const PNG_MAGIC: &[u8; 8] = b"\x89PNG\r\n\x1a\n";
const PVMBG_POINT_URL: &str = "https://vsi.esdm.go.id/data/api/public/geohazard/my-location";

#[derive(Deserialize)]
pub struct VolcanicHazardPoint {
    lat: f64,
    lng: f64,
}

#[derive(Deserialize, Serialize)]
pub struct VolcanicArea {
    namobj: Option<String>,
    remark: Option<String>,
}

#[derive(Deserialize, Serialize)]
pub struct VolcanicHazardLocation {
    provinsi: Option<String>,
    kab_kota: Option<String>,
    volcano: Option<VolcanicArea>,
}

#[derive(Deserialize)]
struct UpstreamHazardLocation {
    success: bool,
    data: Option<VolcanicHazardLocation>,
}

pub async fn check_volcanic_hazard_point(
    State(state): State<AppState>,
    Json(point): Json<VolcanicHazardPoint>,
) -> Result<Json<ApiEnvelope<VolcanicHazardLocation>>, AppError> {
    if !(-90.0..=90.0).contains(&point.lat) || !(-180.0..=180.0).contains(&point.lng) {
        return Err(AppError::InvalidInput(
            "Pilih titik yang tersedia di peta.".into(),
        ));
    }
    let unavailable = || {
        AppError::ServiceUnavailable("Pemeriksaan kawasan dari PVMBG sedang tidak tersedia.".into())
    };
    if state.magma_mode != MagmaMode::Live {
        return Err(unavailable());
    }
    {
        let mut last = state.wms_proxy.last_point_request.lock().await;
        let now = Instant::now();
        if last.is_some_and(|previous| now.duration_since(previous) < Duration::from_millis(250)) {
            return Err(AppError::RateLimited {
                retry_after_secs: 1,
            });
        }
        *last = Some(now);
    }
    let mut result = state
        .wms_proxy
        .http
        .get(PVMBG_POINT_URL)
        .query(&[("lat", point.lat), ("lng", point.lng)])
        .send()
        .await
        .map_err(|_| unavailable())?;
    if !result.status().is_success() {
        return Err(unavailable());
    }
    let mut raw = Vec::new();
    while let Some(chunk) = result.chunk().await.map_err(|_| unavailable())? {
        if raw.len() + chunk.len() > 64 * 1024 {
            return Err(unavailable());
        }
        raw.extend_from_slice(&chunk);
    }
    let data: UpstreamHazardLocation = serde_json::from_slice(&raw).map_err(|_| unavailable())?;
    if !data.success {
        return Err(unavailable());
    }
    Ok(Json(wrap_response(
        data.data.ok_or_else(unavailable)?,
        state.magma_mode,
        None,
    )))
}

/// Official PVMBG GeoServer workspace layers documented in `docs/MAGMA_MAPPING.md`
/// and the official Postman collection (`pmbgi`, `stakeholder_pvmbg`).
const APPROVED_WMS_LAYERS: &[&str] = &[
    "pmbgi:KRB_GA_2023_KSP",
    "pmbgi:ga_rek",
    "pmbgi:zkgt_indonesia",
    "pmbgi:krb_gempa_bumi_indonesia",
    "pmbgi:krb_tsunami_indonesia",
    "pmbgi:peta_potensi_tsunami_indonesia",
    "stakeholder_pvmbg:Jabar_Zonasi",
];

#[derive(Debug, Clone)]
struct CachedWmsBytes {
    bytes: Arc<Vec<u8>>,
    stored_at: Instant,
}

#[derive(Debug, Clone)]
pub struct WmsProxyState {
    pub http: reqwest::Client,
    pub upstream_url: String,
    cache: Arc<RwLock<HashMap<String, CachedWmsBytes>>>,
    last_point_request: Arc<Mutex<Option<Instant>>>,
}

impl WmsProxyState {
    pub fn new(upstream_url: String) -> Self {
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(WMS_HTTP_TIMEOUT_SECONDS))
            .redirect(RedirectPolicy::none())
            .user_agent("JAGA-Backend/0.6 (PVMBG-WMS-Proxy)")
            .build()
            .unwrap_or_else(|_| reqwest::Client::new());
        Self {
            http,
            upstream_url,
            cache: Arc::new(RwLock::new(HashMap::new())),
            last_point_request: Arc::new(Mutex::new(None)),
        }
    }

    pub fn default_pvmbg() -> Self {
        Self::new(DEFAULT_PVMBG_WMS_URL.to_string())
    }
}

#[derive(Debug, Deserialize)]
pub struct WmsProxyQuery {
    pub service: Option<String>,
    pub request: Option<String>,
    pub version: Option<String>,
    pub format: Option<String>,
    pub layers: Option<String>,
    pub layer: Option<String>,
    pub styles: Option<String>,
    pub transparent: Option<String>,
    pub tiled: Option<String>,
    pub srs: Option<String>,
    pub width: Option<String>,
    pub height: Option<String>,
    pub bbox: Option<String>,
}

fn ensure_approved_layer(raw: &str) -> Result<&'static str, AppError> {
    let trimmed = raw.trim();
    APPROVED_WMS_LAYERS
        .iter()
        .copied()
        .find(|allowed| *allowed == trimmed)
        .ok_or_else(|| {
            AppError::InvalidInput("Layer WMS KRB tidak terdaftar pada daftar resmi.".to_string())
        })
}

fn validate_dimension(raw: Option<&str>) -> Result<u16, AppError> {
    let val = raw
        .unwrap_or("256")
        .trim()
        .parse::<u16>()
        .map_err(|_| AppError::InvalidInput("Dimensi tile WMS tidak valid.".to_string()))?;
    if !(128..=512).contains(&val) {
        return Err(AppError::InvalidInput(
            "Dimensi tile WMS harus berada di antara 128 dan 512 piksel.".to_string(),
        ));
    }
    Ok(val)
}

fn validate_bbox(raw: &str) -> Result<String, AppError> {
    let parts: Vec<&str> = raw.split(',').map(str::trim).collect();
    if parts.len() != 4 {
        return Err(AppError::InvalidInput(
            "Parameter bbox WMS harus berisi 4 koordinat.".to_string(),
        ));
    }
    let mut coords = [0.0_f64; 4];
    for (idx, part) in parts.iter().enumerate() {
        let parsed = part
            .parse::<f64>()
            .map_err(|_| AppError::InvalidInput("Koordinat bbox WMS tidak valid.".to_string()))?;
        if !parsed.is_finite() || parsed.abs() > 20_050_000.0 {
            return Err(AppError::InvalidInput(
                "Koordinat bbox WMS berada di luar batas EPSG:3857.".to_string(),
            ));
        }
        coords[idx] = parsed;
    }
    if coords[0] >= coords[2] || coords[1] >= coords[3] {
        return Err(AppError::InvalidInput(
            "Batas min/max bbox WMS tidak valid.".to_string(),
        ));
    }
    Ok(parts.join(","))
}

fn png_response(bytes: Arc<Vec<u8>>) -> Response {
    let mut resp = Response::new(Body::from(bytes.as_ref().clone()));
    *resp.status_mut() = StatusCode::OK;
    resp.headers_mut()
        .insert(header::CONTENT_TYPE, HeaderValue::from_static("image/png"));
    resp.headers_mut().insert(
        header::CACHE_CONTROL,
        HeaderValue::from_static("public, max-age=3600"),
    );
    resp.headers_mut().insert(
        header::HeaderName::from_static("x-jaga-source"),
        HeaderValue::from_static("Badan Geologi, PVMBG"),
    );
    resp
}

pub async fn proxy_geohazard_wms(
    State(state): State<AppState>,
    Query(q): Query<WmsProxyQuery>,
) -> Result<Response, AppError> {
    let service = q.service.as_deref().unwrap_or("WMS").trim();
    if !service.eq_ignore_ascii_case("WMS") {
        return Err(AppError::InvalidInput(
            "Parameter service harus bernilai WMS.".to_string(),
        ));
    }
    let version = q.version.as_deref().unwrap_or("1.1.1").trim();
    if version != "1.1.1" {
        return Err(AppError::InvalidInput(
            "Endpoint WMS PVMBG mewajibkan version=1.1.1.".to_string(),
        ));
    }
    let format = q.format.as_deref().unwrap_or("image/png").trim();
    if !format.eq_ignore_ascii_case("image/png") {
        return Err(AppError::InvalidInput(
            "Format WMS hanya mendukung image/png.".to_string(),
        ));
    }

    let req_kind = q
        .request
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .ok_or_else(|| AppError::InvalidInput("Parameter request WMS wajib diisi.".to_string()))?;

    let (cache_key, upstream_params): (String, Vec<(&'static str, String)>) = if req_kind
        .eq_ignore_ascii_case("GetMap")
    {
        let raw_layer = q.layers.as_deref().ok_or_else(|| {
            AppError::InvalidInput("Parameter layers WMS wajib diisi.".to_string())
        })?;
        let layer = ensure_approved_layer(raw_layer)?;
        let srs = q.srs.as_deref().unwrap_or("EPSG:3857").trim();
        if !srs.eq_ignore_ascii_case("EPSG:3857") {
            return Err(AppError::InvalidInput(
                "Proyeksi WMS wajib EPSG:3857.".to_string(),
            ));
        }
        let width = validate_dimension(q.width.as_deref())?;
        let height = validate_dimension(q.height.as_deref())?;
        let raw_bbox = q
            .bbox
            .as_deref()
            .ok_or_else(|| AppError::InvalidInput("Parameter bbox WMS wajib diisi.".to_string()))?;
        let bbox = validate_bbox(raw_bbox)?;
        let transparent = q
            .transparent
            .as_deref()
            .map(str::trim)
            .filter(|v| !v.is_empty())
            .unwrap_or("true");
        if !transparent.eq_ignore_ascii_case("true") && !transparent.eq_ignore_ascii_case("false") {
            return Err(AppError::InvalidInput(
                "Parameter transparent WMS tidak valid.".to_string(),
            ));
        }
        let styles = q.styles.as_deref().unwrap_or("").trim();
        if !styles.is_empty() {
            return Err(AppError::InvalidInput(
                "Parameter styles WMS tidak didukung di luar default.".to_string(),
            ));
        }
        let _ = q.tiled; // GeoWebCache path always requests tiled=true.
        let key = format!("GetMap:{layer}:EPSG:3857:{width}x{height}:{bbox}:{transparent}");
        let params = vec![
            ("service", "WMS".to_string()),
            ("request", "GetMap".to_string()),
            ("version", "1.1.1".to_string()),
            ("tiled", "true".to_string()),
            ("srs", "EPSG:3857".to_string()),
            ("layers", layer.to_string()),
            ("styles", String::new()),
            ("format", "image/png".to_string()),
            ("transparent", transparent.to_ascii_lowercase()),
            ("width", width.to_string()),
            ("height", height.to_string()),
            ("bbox", bbox),
        ];
        (key, params)
    } else if req_kind.eq_ignore_ascii_case("GetLegendGraphic") {
        let raw_layer = q.layer.as_deref().or(q.layers.as_deref()).ok_or_else(|| {
            AppError::InvalidInput("Parameter layer untuk legenda WMS wajib diisi.".to_string())
        })?;
        let layer = ensure_approved_layer(raw_layer)?;
        let key = format!("GetLegendGraphic:{layer}");
        let params = vec![
            ("service", "WMS".to_string()),
            ("request", "GetLegendGraphic".to_string()),
            ("version", "1.1.1".to_string()),
            ("format", "image/png".to_string()),
            ("layer", layer.to_string()),
        ];
        (key, params)
    } else {
        return Err(AppError::InvalidInput(
            "Hanya operasi GetMap dan GetLegendGraphic yang diizinkan.".to_string(),
        ));
    };

    {
        let cache = state.wms_proxy.cache.read().await;
        if let Some(entry) = cache.get(&cache_key) {
            if entry.stored_at.elapsed() <= Duration::from_secs(WMS_CACHE_TTL_SECONDS) {
                return Ok(png_response(entry.bytes.clone()));
            }
        }
    }

    let upstream_resp = state
        .wms_proxy
        .http
        .get(&state.wms_proxy.upstream_url)
        .query(&upstream_params)
        .send()
        .await
        .map_err(|err| {
            tracing::warn!(error = %err, "PVMBG WMS upstream request failed");
            AppError::ServiceUnavailable("Layanan lapisan KRB PVMBG belum merespons.".to_string())
        })?;

    if !upstream_resp.status().is_success() {
        let upstream_status = upstream_resp.status().as_u16();
        tracing::warn!(status = upstream_status, "PVMBG WMS returned non-success");
        return Err(AppError::ServiceUnavailable(
            "Layanan lapisan KRB PVMBG sedang tidak tersedia.".to_string(),
        ));
    }

    let content_type_ok = upstream_resp
        .headers()
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(|ct| ct.to_ascii_lowercase().starts_with("image/png"))
        .unwrap_or(false);

    let bytes = upstream_resp.bytes().await.map_err(|err| {
        tracing::warn!(error = %err, "failed reading PVMBG WMS PNG bytes");
        AppError::ServiceUnavailable("Respons gambar KRB PVMBG terputus.".to_string())
    })?;

    if bytes.len() < PNG_MAGIC.len()
        || bytes.len() > WMS_MAX_IMAGE_BYTES
        || !content_type_ok
        || !bytes.starts_with(PNG_MAGIC)
    {
        return Err(AppError::ServiceUnavailable(
            "Respons peta KRB dari sumber bukan PNG valid.".to_string(),
        ));
    }

    let arc_bytes = Arc::new(bytes.to_vec());
    {
        let mut cache = state.wms_proxy.cache.write().await;
        if cache.len() >= WMS_CACHE_MAX_ENTRIES {
            let ttl = Duration::from_secs(WMS_CACHE_TTL_SECONDS);
            cache.retain(|_, v| v.stored_at.elapsed() <= ttl);
            if cache.len() >= WMS_CACHE_MAX_ENTRIES {
                cache.clear();
            }
        }
        cache.insert(
            cache_key,
            CachedWmsBytes {
                bytes: arc_bytes.clone(),
                stored_at: Instant::now(),
            },
        );
    }

    Ok(png_response(arc_bytes))
}
