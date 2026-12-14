# MAGMA Mapping — Live Integration Gate (G01 / G06)

### Supplemental mapping checked 15 December 2026

The published PVMBG Postman examples were inspected without making requests to the live MAGMA data service. The catalogue supplies `ga_status` and optional `since.date`; JAGA stores the effective date and the catalogue fetch time separately from VAR dates. VAR supplies `laporan_terakhir.visual.deskripsi` and `laporan_terakhir.gempa.deskripsi[]`. The public point check accepts `lat` and `lng` and uses `data.provinsi`, `data.kab_kota`, and the optional `data.volcano.namobj` and `remark`. JAGA sends coordinates only for the requested check and does not store them.

`GET /api/v2/volcano/ven` supplies a paginated `data[]` with `code_ga`, `iso_datetime`, `deskripsi`, and optional `share.url`. `GET /api/v2/press-release` supplies `data[]` with `title`, `date`, `detail_url`, and an optional `volcano.code`. The supplemental worker normalizes these fields, uses the existing bearer and quota, and caches results for 30 minutes. `MAGMA_SUPPLEMENTAL_VERIFIED` remains off by default. Live enablement requires the source and contract review described in `docs/CONTENT_SOURCES.md`.

**Status: VERIFIED (2026-12-11).**
Official source: PVMBG MAGMA Open API v2 Postman Documentation (`https://documenter.getpostman.com/view/8106830/2sBY4Mu1rW`) & panitia MAGMA API Hackathon 2026 briefing (official GeoServer WMS workspace `pmbgi`).

- **Base URL:** `https://vsi.esdm.go.id/data`
- **Security & Rulebook Compliance (`RULEBOOK.md` Bagian II §2):**
  - Login and all upstream API requests MUST execute strictly server-side (`services/backend`).
  - `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, and issued Bearer tokens MUST NEVER be committed to git, embedded in Flutter/client builds, or logged in plaintext.
  - Persistent token storage in PostgreSQL (`upstream_token_state.encrypted_token_ref`) stores ONLY AEAD-encrypted token payloads (never plaintext).
  - Mandatory server-side cache and polling interval `>= 3s` (default `MAGMA_CACHE_TTL_SECONDS=180`).
  - `MAGMA_MODE=fixture` remains the default for local dev/testing; `MAGMA_MODE=live` fails closed unless `MAGMA_LIVE_MAPPING_VERIFIED=true`, all live config/quotas/TTL are valid, and `LEASE_SIGNING_KEY_*` are set.
  - Official attribution for live data: `MAGMA Indonesia, PVMBG`. Mandatory disclaimer on every response: `JAGA bukan kanal peringatan resmi PVMBG`.
  - Distinguish freshness states: `live`, `partial`, `cached`, `stale`, `unavailable` (and `mode: "fixture"` vs `mode: "live"`).

---

## 1. Verified Endpoint Mapping

| Required integration | Actual method / path / params | Response source fields, type / nullability | Cache / quota / error / permission | Status |
|---|---|---|---|---|
| **Auth** | `POST /api/login/stakeholder?app_id={app_id}&secret_key={secret_key}` (query params) | `200 OK`: `{ token: string, type: "Bearer", days_remaining: int, expired_at: "YYYY-MM-DD HH:MM:SS" }` (expires 00:00 UTC / 07:00 WIB) | **Max 1 successful login/hour** & 10 failed attempts/hour per `app_id`. Persist encrypted token & reuse until expiry. `401` invalid creds, `403` disabled/expired, `429` + `Retry-After`. | **VERIFIED** |
| **Volcano catalogue** | `GET /api/v2/volcano/list` (`Authorization: Bearer <token>`) | Plain JSON array (no wrapper): `ga_code` (string, PK `source_key`), `ga_nama_gapi` (string), `ga_lat_gapi` (float, WGS84, nullable), `ga_lon_gapi` (float, WGS84, nullable), `ga_elev_gapi` (float/int, mdpl), `ga_status` (int `1..4`), `has_vona` (bool), `url` (string), `since: { date, timezone_type, timezone }` | 60 req/min & 5,000 req/day per `app_id` (resets 00:00 UTC / 07:00 WIB). Server cache TTL `>= 3s` (default `180s`). Coordinates validated `[-90,90]` / `[-180,180]`; `coords_verified=true` only when valid pair present. | **VERIFIED** |
| **Activity status** | `GET /api/v2/volcano/list/status` (`Authorization: Bearer <token>`) or `ga_status` / `gunung_api.status` (`1..4`) | Official level mapping: `1` → `"Level I (Normal)"`, `2` → `"Level II (Waspada)"`, `3` → `"Level III (Siaga)"`, `4` → `"Level IV (Awas)"`. Stored verbatim in `report_versions.level_raw`. | Same 60/min & 5,000/day quota pool. Never paraphrase or downgrade/upgrade official status. | **VERIFIED** |
| **Reports / recommendations (VAR)** | `GET /api/v2/volcano/var` (latest VAR per volcano, plain JSON array) & `GET /api/v2/volcano/var/{code}` (paginated `{ data, links, meta }`) (`Authorization: Bearer <token>`) | `gunung_api: { code, nama, deskripsi, status (1..4), koordinat: { latitude, longitude }, elevation }`, `laporan_terakhir: { noticenumber (string), tanggal ("YYYY-MM-DD"), dibuat_oleh, visual: { deskripsi, lainnya, foto }, klimatologi: { deskripsi }, gempa: { deskripsi[], grafik }, rekomendasi (string, nullable) }`, `url`, `share: { url, description, photo }` | Same 60/min & 5,000/day quota pool. `source_report_id = noticenumber`, `source_revision_key = "{code}:{noticenumber}"`. `recommendation_raw = rekomendasi` verbatim. `source_url = share.url ?? url`. Material hash excludes `fetched_at`. | **VERIFIED** |
| **Geohazard WMS / KRB (Public)** | `GET /api/public/geohazard/map-layer/wms?service=WMS&request=GetMap&version=1.1.1&tiled=true&srs=EPSG:3857&layers=pmbgi:<layer>&bbox=...&width=256&height=256&format=image/png&transparent=true` (NO auth) | PNG tile overlay. Official `pmbgi` workspace layers from panitia: `pmbgi:KRB_GA_2023_KSP` (KRB Gunungapi), `pmbgi:ga_rek` (Peta Zona Rekomendasi Gunungapi), `pmbgi:zkgt_indonesia`, `pmbgi:krb_gempa_bumi_indonesia`, `pmbgi:krb_tsunami_indonesia`, `pmbgi:peta_potensi_tsunami_indonesia`, `pmbgi:prakiraan_{year}_{month}`. | Public endpoint (no Bearer token). Tile grid must align with EPSG:3857 `tiled=true`. Attribution: Badan Geologi / PVMBG. | **VERIFIED** |
| **Point-in-polygon hazard (Public)** | `GET /api/public/geohazard/my-location?lat={lat}&lng={lng}` (NO auth) | Hazard zone lookup at coordinate. | Public endpoint, 60 req/s per IP. Never equate straight-line distance to volcano with KRB hazard risk. | **VERIFIED** |
| **Error & rate-limit contract** | All `/api/v2/**` & `/api/login/stakeholder` | `401` (`{"message":"Invalid app_id or secret_key"}` or expired token), `403` (disabled/expired `app_id`), `429` (`Retry-After`, `X-RateLimit-Limit`). | Backend enforces atomic Postgres quota (`upstream_quota`: 60/min, 5,000/day) before calling upstream; on `429`/5xx/network error, marks `upstream_cache` `stale` (if cached data exists) or `unavailable` (if empty) and respects `Retry-After`. | **VERIFIED** |

---

## 2. Field Normalization & Material Hashing Rules

1. **Volcano Upsert (`public_volcanoes`):**
   - `source_key` = `ga_code` (trimmed, uppercase, e.g. `"MER"`, `"LEW"`, `"KRA"`).
   - `mode` = `"live"`.
   - `name` = `ga_nama_gapi` (or `gunung_api.nama`).
   - `latitude` / `longitude` = `ga_lat_gapi` / `ga_lon_gapi` (WGS84). Only stored when both are finite and within `[-90, 90]` and `[-180, 180]`; otherwise `(NULL, NULL, coords_verified = FALSE)`.
2. **VAR Normalization (`report_versions`):**
   - `source_report_id` = `laporan_terakhir.noticenumber`.
   - `source_revision_key` = `"{code}:{noticenumber}"`.
   - `title` = `share.description` (trimmed, if non-empty) else `"Laporan Aktivitas Gunung Api {nama} ({tanggal})"`.
   - `level_raw` = canonical PVMBG status string mapped from `status` (`1` → `"Level I (Normal)"`, `2` → `"Level II (Waspada)"`, `3` → `"Level III (Siaga)"`, `4` → `"Level IV (Awas)"`).
   - `recommendation_raw` = `laporan_terakhir.rekomendasi` verbatim (never edited or summarized).
   - `issued_at` = parsed from `laporan_terakhir.tanggal` (`YYYY-MM-DD` → `YYYY-MM-DDT00:00:00Z` UTC date anchor; `NULL` if missing/unparseable).
   - `updated_at` = `NULL` (MAGMA VAR only provides date `tanggal`, not separate `updated_at`; `fetched_at` is stored in `upstream_cache`, NEVER in `updated_at` or `content_hash`).
   - `source_url` = `share.url` if non-empty, else `url`.
   - `content_hash` = SHA-256 over canonical JSON of `{issued_at, level_raw, recommendation_raw, source_key, source_report_id, title, updated_at}` (`fetched_at` excluded).
3. **Freshness & Retention:**
   - Freshness on `/api/v1/public/volcanoes/{id}/reports` derives from `upstream_cache` (`volcano_reports:live:{volcano_id}`):
     - `live` when `classification='live'` and `now <= expires_at` (applied only to `is_current=true` row; historical rows remain `cached`).
     - `stale` when `classification='stale'` or `now > expires_at`.
     - `unavailable` when `classification IN ('unavailable', 'invalid')`.
   - Hackathon credentials expire `2026-12-14 07:00 WIB` (`2026-12-14T00:00:00Z`). Do not redistribute raw bulk PVMBG data beyond hackathon/community preparedness scope; always retain attribution `MAGMA Indonesia, PVMBG`.
