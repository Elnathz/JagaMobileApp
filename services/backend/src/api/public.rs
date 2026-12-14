use axum::{
    extract::{Path, State},
    http::StatusCode,
    Json,
};
use serde::Serialize;
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{app_state::AppState, config::MagmaMode, error::AppError, magma::Freshness};

#[derive(Debug, Serialize)]
pub struct EnvelopeMeta {
    pub request_id: String,
    pub server_time: String,
    pub mode: &'static str,
}

#[derive(Debug, Serialize)]
pub struct DataEnvelope<T: Serialize> {
    pub data: T,
    pub meta: EnvelopeMeta,
}

#[derive(Debug, Serialize, sqlx::FromRow)]
pub struct PublicVolcanoDto {
    pub id: Uuid,
    pub source_key: String,
    pub name: String,
    pub latitude: Option<f64>,
    pub longitude: Option<f64>,
    pub coords_verified: bool,
    pub mode: String,
    pub latest_level_raw: Option<String>,
    pub activity_since: Option<String>,
    pub activity_checked_at: Option<String>,
    pub activity_valid_until: Option<String>,
}

#[derive(Debug, sqlx::FromRow)]
struct PublicReportRow {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub visual_observation: Option<String>,
    pub seismic_observations: Option<Vec<String>>,
    pub issued_at: Option<OffsetDateTime>,
    pub updated_at: Option<OffsetDateTime>,
    pub received_at: OffsetDateTime,
    pub source_url: Option<String>,
    pub quality_flags: Vec<String>,
    pub mode: String,
}

#[derive(Debug, sqlx::FromRow)]
struct UpstreamCacheRow {
    pub classification: String,
    pub fetched_at: Option<OffsetDateTime>,
    pub expires_at: Option<OffsetDateTime>,
}

#[derive(Debug, Serialize)]
pub struct PublicReportDto {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub is_current: bool,
    pub is_historical: bool,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub recommendation_raw: Option<String>,
    pub visual_observation: Option<String>,
    pub seismic_observations: Option<Vec<String>>,
    pub issued_at: Option<String>,
    pub updated_at: Option<String>,
    pub received_at: String,
    pub fetched_at: Option<String>,
    pub freshness: Freshness,
    pub quality_flags: Vec<String>,
    pub source: &'static str,
    pub source_url: Option<String>,
    pub disclaimer: &'static str,
    pub mode: String,
}

fn format_utc(dt: OffsetDateTime) -> String {
    dt.replace_nanosecond(0)
        .unwrap_or(dt)
        .format(&Rfc3339)
        .unwrap_or_else(|_| "1970-01-01T00:00:00Z".to_string())
}

fn current_meta(mode: MagmaMode) -> EnvelopeMeta {
    EnvelopeMeta {
        request_id: Uuid::new_v4().to_string(),
        server_time: format_utc(OffsetDateTime::now_utc()),
        mode: mode.as_str(),
    }
}

fn derive_cache_status(
    cache: Option<UpstreamCacheRow>,
    mode: MagmaMode,
    now: OffsetDateTime,
) -> (Freshness, Option<String>) {
    match cache {
        Some(row) => {
            let fetched_at = row.fetched_at.map(format_utc);
            let expired = row.expires_at.is_some_and(|exp| exp < now);
            let freshness = match row.classification.as_str() {
                "invalid" | "unavailable" => Freshness::Unavailable,
                "stale" => Freshness::Stale,
                _ if expired => Freshness::Stale,
                "partial" => Freshness::Partial,
                "live" => {
                    if mode == MagmaMode::Live {
                        Freshness::Live
                    } else {
                        Freshness::Partial
                    }
                }
                _ => Freshness::Unavailable,
            };
            (freshness, fetched_at)
        }
        None => {
            let default_freshness = match mode {
                MagmaMode::Fixture => Freshness::Partial,
                MagmaMode::Live => Freshness::Cached,
            };
            (default_freshness, None)
        }
    }
}

pub async fn list_public_volcanoes(
    State(state): State<AppState>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicVolcanoDto>>>), AppError> {
    let rows = sqlx::query_as::<_, PublicVolcanoDto>(
        r#"
        SELECT v.id, v.source_key, v.name, v.latitude, v.longitude, v.coords_verified, v.mode,
               COALESCE(CASE v.activity_level
                   WHEN 1 THEN 'Level I (Normal)' WHEN 2 THEN 'Level II (Waspada)'
                   WHEN 3 THEN 'Level III (Siaga)' WHEN 4 THEN 'Level IV (Awas)'
               END, current_report.level_raw) AS latest_level_raw,
               to_char(v.activity_since, 'YYYY-MM-DD') AS activity_since,
               CASE WHEN v.activity_level IS NOT NULL AND v.mode = 'live'
                   THEN to_char(v.received_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
               END AS activity_checked_at,
               CASE WHEN v.activity_level IS NOT NULL AND catalogue.classification = 'live'
                   AND v.received_at >= catalogue.fetched_at
                   THEN to_char(catalogue.expires_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
               END AS activity_valid_until
        FROM public_volcanoes v
        LEFT JOIN upstream_cache catalogue ON catalogue.cache_key = 'magma_sync:live:global' AND v.mode = 'live'
        LEFT JOIN LATERAL (
            SELECT r.level_raw FROM report_versions r
            WHERE r.volcano_id = v.id AND r.mode = v.mode
              AND NOT ('out_of_order_chronology' = ANY(r.quality_flags))
            ORDER BY r.version_seq DESC LIMIT 1
        ) current_report ON TRUE
        WHERE v.mode = $1
        ORDER BY v.name ASC
        LIMIT 200
        "#,
    )
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: rows,
            meta: current_meta(state.magma_mode),
        }),
    ))
}

pub async fn list_volcano_reports(
    State(state): State<AppState>,
    Path(volcano_id): Path<Uuid>,
) -> Result<(StatusCode, Json<DataEnvelope<Vec<PublicReportDto>>>), AppError> {
    let rows = sqlx::query_as::<_, PublicReportRow>(
        r#"
        SELECT id, volcano_id, version_seq, title, level_raw, recommendation_raw, visual_observation, seismic_observations,
               issued_at, updated_at, received_at, source_url, quality_flags, mode
        FROM report_versions
        WHERE volcano_id = $1 AND mode = $2
        ORDER BY ('out_of_order_chronology' = ANY(quality_flags)) ASC, version_seq DESC
        LIMIT 50
        "#,
    )
    .bind(volcano_id)
    .bind(state.magma_mode.as_str())
    .fetch_all(&state.db)
    .await?;

    let current_id = rows
        .iter()
        .find(|r| {
            !r.quality_flags
                .iter()
                .any(|f| f == "out_of_order_chronology")
        })
        .map(|r| r.id);

    let cache_key = format!("volcano_reports:{}:{volcano_id}", state.magma_mode.as_str());
    let cache_row = sqlx::query_as::<_, UpstreamCacheRow>(
        "SELECT classification, fetched_at, expires_at FROM upstream_cache WHERE cache_key = $1",
    )
    .bind(&cache_key)
    .fetch_optional(&state.db)
    .await?;

    let (current_freshness, current_fetched_at) =
        derive_cache_status(cache_row, state.magma_mode, OffsetDateTime::now_utc());
    let historical_freshness = match state.magma_mode {
        MagmaMode::Fixture => Freshness::Partial,
        MagmaMode::Live => Freshness::Cached,
    };

    let dtos = rows
        .into_iter()
        .map(|r| {
            let is_current = current_id == Some(r.id);
            let (freshness, fetched_at) = if is_current {
                (current_freshness, current_fetched_at.clone())
            } else {
                (historical_freshness, None)
            };
            let source = if r.mode == "live" {
                "MAGMA Indonesia, PVMBG"
            } else {
                "SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG"
            };
            PublicReportDto {
                id: r.id,
                volcano_id: r.volcano_id,
                version_seq: r.version_seq,
                is_current,
                is_historical: !is_current,
                title: r.title,
                level_raw: r.level_raw,
                recommendation_raw: r.recommendation_raw,
                visual_observation: r.visual_observation,
                seismic_observations: r.seismic_observations,
                issued_at: r.issued_at.map(format_utc),
                updated_at: r.updated_at.map(format_utc),
                received_at: format_utc(r.received_at),
                fetched_at,
                freshness,
                quality_flags: r.quality_flags,
                source,
                source_url: r.source_url,
                disclaimer: "JAGA bukan kanal peringatan resmi PVMBG",
                mode: r.mode,
            }
        })
        .collect();

    Ok((
        StatusCode::OK,
        Json(DataEnvelope {
            data: dtos,
            meta: current_meta(state.magma_mode),
        }),
    ))
}

pub async fn list_volcano_notices(
    State(state): State<AppState>,
    Path(volcano_id): Path<Uuid>,
) -> Result<Json<DataEnvelope<serde_json::Value>>, AppError> {
    let mode = state.magma_mode;
    let items = if mode == MagmaMode::Live {
        sqlx::query_scalar::<_, serde_json::Value>(
            "SELECT jsonb_build_object('items', COALESCE((
                SELECT jsonb_agg(notice - 'code') FROM jsonb_array_elements(cache.payload_ref) notice
                WHERE notice->>'code' = v.source_key
              ), '[]'::jsonb), 'fetched_at', cache.fetched_at,
              'is_stale', COALESCE(cache.expires_at <= NOW(), TRUE))
             FROM public_volcanoes v LEFT JOIN upstream_cache cache ON cache.cache_key = 'volcano_notices:live'
             WHERE v.id = $1 AND v.mode = 'live'",
        ).bind(volcano_id).fetch_optional(&state.db).await?
    } else {
        None
    };
    Ok(Json(DataEnvelope {
        data: items.unwrap_or_else(|| serde_json::json!({"items": [], "is_stale": true})),
        meta: current_meta(mode),
    }))
}

#[derive(Debug, Serialize)]
pub struct PublicGuideDto {
    pub id: &'static str,
    pub title: &'static str,
    pub summary: &'static str,
    pub body: &'static str,
    pub source_label: &'static str,
    pub verified_at: &'static str,
    pub data_mode: &'static str,
    pub public_contact_phone: Option<&'static str>,
}

pub async fn list_public_guides(
    State(state): State<AppState>,
) -> (StatusCode, Json<DataEnvelope<Vec<PublicGuideDto>>>) {
    let data_mode = state.magma_mode.as_str();
    let source_label = match state.magma_mode {
        crate::config::MagmaMode::Fixture => {
            "SIMULASI - Panduan Kesiapsiagaan Terkurasi (bukan rilis resmi PVMBG/BNPB)"
        }
        crate::config::MagmaMode::Live => {
            "Panduan Kesiapsiagaan Terkurasi JAGA (perujuk utama: PVMBG/BNPB)"
        }
    };

    let guides = vec![
        PublicGuideDto {
            id: "guide-tas-siaga-01",
            title: "Menyiapkan Tas Siaga Bencana Keluarga",
            summary: "Daftar perlengkapan darurat minimal untuk bertahan 72 jam saat evakuasi mendadak.",
            body: "Siapkan air minum, makanan tahan lama, obat-obatan rutin keluarga, salinan dokumen penting dalam plastik kedap air, senter, baterai cadangan, masker debu, dan uang tunai secukupnya di lokasi yang mudah dijangkau dekat pintu keluar.",
            source_label,
            verified_at: "2026-12-01T00:00:00Z",
            data_mode,
            public_contact_phone: None,
        },
        PublicGuideDto {
            id: "guide-abu-vulkanik-02",
            title: "Perlindungan Diri Saat Hujan Abu Vulkanik",
            summary: "Langkah melindungi pernapasan, mata, dan sumber air bersih saat terjadi hujan abu.",
            body: "Tetap berada di dalam ruangan tertutup bila memungkinkan. Gunakan masker N95 atau masker medis berlapis serta kacamata pelindung bila terpaksa keluar rumah. Tutup bak penampungan air bersih dan bersihkan abu dari atap secara hati-hati setelah kondisi aman.",
            source_label,
            verified_at: "2026-12-01T00:00:00Z",
            data_mode,
            public_contact_phone: None,
        },
        PublicGuideDto {
            id: "guide-evakuasi-rentan-03",
            title: "Persiapan Evakuasi Kelompok Rentan",
            summary: "Pendataan awal lansia, ibu hamil, balita, dan penyandang disabilitas sebelum bencana.",
            body: "Pastikan kebutuhan mobilitas seperti kursi roda, tongkat bantu, susu balita, atau obat kronis tercatat pada profil keluarga bersama RT. Sepakati titik temu keluarga dan siapa pendamping utama jika evakuasi dilakukan lebih awal.",
            source_label,
            verified_at: "2026-12-01T00:00:00Z",
            data_mode,
            public_contact_phone: None,
        },
        PublicGuideDto {
            id: "guide-titik-kumpul-04",
            title: "Memastikan Jalur & Posko Rujukan Bersama",
            summary: "Verifikasi rute menuju posko yang dikonfirmasi terbuka sebelum mengikuti arahan petugas.",
            body: "Selalu periksa status penutupan jalan terbaru yang sudah diverifikasi petugas sebelum berangkat. Jangan melewati ruas jalan yang ditandai tertutup atau melampaui batas radius rekomendasi otoritas resmi.",
            source_label,
            verified_at: "2026-12-01T00:00:00Z",
            data_mode,
            public_contact_phone: None,
        },
    ];

    (
        StatusCode::OK,
        Json(DataEnvelope {
            data: guides,
            meta: current_meta(state.magma_mode),
        }),
    )
}
