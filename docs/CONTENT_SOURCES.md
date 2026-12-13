# Source verification register

Official baseline rulebook: `https://drive.google.com/file/d/1FqRTBiuHuyhVWzDpIKevedxJ82jlkTDF/view` (`docs/RULEBOOK.md` transcription retained).
Every external disaster report, preparedness guide, official SOP, authority reference, emergency contact, operational site, map polygon, basemap, and bundled media asset requires verifiable operator/URL, date/version, scope, reviewer sign-off, license/permission, and expiry/freshness state. No fabricated contact, site, coordinate, or official recommendation is permitted. Demo operational records remain synthetic and isolated under `DataMode.fixture`. Government reporting Juklak 9/2023 compatibility remains unverified pending official document review.

## 1. Geohazard & PVMBG / MAGMA sources (`FR02–03`, `G01/G06`)
- **Primary API specification (`VERIFIED` in `docs/MAGMA_MAPPING.md`):** `MAGMA - OPEN API v2 (Public)` Postman collection (`https://documenter.getpostman.com/view/8106830/2sBY4Mu1rW`, operator: PVMBG, Badan Geologi, Kementerian ESDM; server base `https://vsi.esdm.go.id/data`). Accessed strictly server-side (`services/backend`); Flutter client never calls PVMBG directly. Hackathon test credentials referenced in `docs/MAGMA_MAPPING.md` expire `2026-12-14 07:00 WIB` (`2026-12-14T00:00:00Z`).
- **PVMBG education & portal URLs referenced inside MAGMA Open API v2 payloads:**
  - `https://magma.esdm.go.id/v1/edukasi/tingkat-aktivitas-gunung-api` (official Level I–IV status definition)
  - `https://magma.esdm.go.id/v1/edukasi/glossary/skala-richter` and `https://magma.esdm.go.id/v1/edukasi/glossary/skala-mmi-modified-mercally-intensity`
  - `https://vsi.esdm.go.id/portalmbg/` (Portal Mitigasi Bencana Geologi PVMBG)
  - Verification note (`2026-12-13`): URLs appear verbatim in the official PVMBG Postman collection; automated CLI `HEAD/GET` probes timed out from this environment, so team browser/backend verification is still required before exposing clickable external links or excerpting text in `live` mode.
- **Postman collection items NOT yet mapped/verified in `docs/MAGMA_MAPPING.md` or `services/backend` (future backend-contract scope, owner: Iqbal):**
  - Listed in the team's `MAGMA - OPEN API v2 (Public)` Postman collection only (no sanitized sample/mapping row, schema check, or backend reference in repo yet): `/api/v2/press-release`, `/api/v2/home/esdm`, `/api/v2/volcano/{ven,vona,visual,helicorder}`, `/api/v2/ground-movement`, `/api/v2/earthquake-tsunami`, `/api/public/cap/...`, `/api/public/geohazard/map-layer/layers`, WMS `GetFeatureInfo`/`GetLegendGraphic`, and optional advisory/workspace variants beyond `GetMap` on `pmbgi`. Do not treat these as verified or live-enabled unless Iqbal adds sanitized mapping + reviewer sign-off to `docs/MAGMA_MAPPING.md`.
  - Upstream VAR `rekomendasi` payloads may mention PVMBG Bandung contact `(022) 7272606` or specific volcano observation post numbers inside technical advisories; these do not replace `112`/BPBD dispatch.

## 2. Preparedness guides (`FR06` — household & community)
- **Official national handbook reference:** *Buku Saku Tanggap Tangkas Tangguh Menghadapi Bencana*, Badan Nasional Penanggulangan Bencana (BNPB), Cetakan ke-5 (2020) / Cetakan ke-4 (2019) (covers family emergency planning, Tas Siaga Bencana, volcanic eruption, earthquake, landslide, and evacuation preparedness).
- **Official BNPB & digital library references checked (`2026-12-13`):**
  - Official BNPB publication page (Cetakan Kelima, 2020): `https://www.bnpb.go.id/buku/buku-saku-tanggap-tangkas-tangguh-cetakan-kelima-2020` (confirmed via web index; direct automated `HEAD/GET` on `bnpb.go.id` returned `403 Forbidden`).
  - Portal Perpustakaan BNPB (`200 OK`): `https://perpustakaan.bnpb.go.id/`
  - PPID Pemerintah Provinsi Jawa Tengah (`200 OK`): `https://ppid.jatengprov.go.id/tanggap-tangkas-tangguh-menghadapi-bencana/`
  - Verification note: curated PDF archive/excerpt approval by Farros + Iqbal/Satria remains required before releasing fixture guide cards (`apps/mobile/lib/core/repository/fake_jaga_repository.dart`) from practice labeling.

## 3. Emergency contacts & directory provenance (`FR06`)
- **National emergency single-number service (`112`):** Operated by Kementerian Komunikasi dan Digital RI (Kemkomdigi) in coordination with regional governments under Permenkominfo Nomor 10 Tahun 2016 (toll-free, works across emergency dispatch categories where regional Pemda call centers are active).
  - Verified URLs checked (`200 OK`, `2026-12-13`):
    - Service catalog: `https://layanan.komdigi.go.id/layanan/detail/?id=48`
    - Open Data Pemda 112 adoption list (2021 dataset): `https://data.komdigi.go.id/opendata/dataset/daftar-pemerintah-daerah-yang-menerapkan-layanan-panggilan-darurat-112-per-tahun-2021`
  - Verification note: `https://layanan112.komdigi.go.id/` returned `503 Service Unavailable` on `2026-12-13`. Because `112` coverage depends on kabupaten/kota readiness, UI copy retains the explicit disclaimer that JAGA does not guarantee call connectivity.
- **Regional BPBD, desa posko, and puskesmas numbers:** Currently **unverified / no curated live dataset** in the repository. Synthetic/fixture post contacts must remain clearly isolated (`DataMode.fixture`), and no real hotline or command-post number may be added without official source URL/document, verification date, and reviewer approval.

## 4. Bundled UI visual, brand, and font assets (`apps/mobile/assets/`)
All static media assets below were committed on `2026-12-10` in commit `5c4de8b` (PR #3, `[1.03]`, author `Elnathz` / Farros):
- **Font:** `PlusJakartaSans-{Regular,Medium,SemiBold,Bold}.ttf` + `OFL.txt` (`https://github.com/tokotype/PlusJakartaSans`, SIL Open Font License 1.1).
- **Brand marks:** `apps/mobile/assets/branding/jaga_logo_mark.png`, `jaga_logo_full.png` — original JAGA team brand assets (`Project owned`).
- **Vector pattern:** `apps/mobile/assets/illustrations/pattern_topo_contour.svg` (git blob 976 B) — original non-attributed SVG contour graphic (`Team original`, no third-party map polygon claims).
- **Editorial illustrations:** `apps/mobile/assets/illustrations/hero_merapi_editorial.jpg` (38,049 B), `icon_panduan.png` (55,627 B), and `icon_pendampingan.png` (70,057 B) — introduced in `5c4de8b` (`2026-12-10`, PR #3) to match D-001 visual language with no real household PII or third-party stock photo claims. **HKI / generator tool attestation note:** exact image-generation tool/prompt attestation in `LICENSES.md` and `AI_USAGE.md` remains explicitly marked pending Farros final competition HKI submission.

## 5. Basemap & PVMBG WMS overlay (`G15` sign-off — 2026-12-13)
- **OpenStreetMap standard raster tiles (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`, OpenStreetMap Foundation):** Open-source basemap (`ODbL` / [Tile policy](https://operations.osmfoundation.org/policies/tiles/), non-proprietary per `RULEBOOK.md` Bagian II §10). Approved by Project Lead (`Farros` / `Elnathz`, 2026-12-13) for default interactive app builds via `AppConfig.fromEnvironment()` (`ENABLE_ONLINE_MAP_TILES`, default `true` in `main.dart`; unit/widget tests default `false`), configured with explicit `userAgentPackageName: id.jaga.jaga_mobile`, `DisabledMapCachingProvider` (no bulk caching), mandatory `© OpenStreetMap contributors` attribution on canvas, and automatic `_CoordinateGrid` + location list fallback when offline or tiles fail.
- **Official PVMBG KRB WMS layer (`pmbgi:KRB_GA_2023_KSP`):** Proxied strictly server-side through JAGA backend `GET /api/v1/public/geohazard/map-layer/wms` (`GetMap` EPSG:3857 `version=1.1.1` `tiled=true` + `GetLegendGraphic`, allowlisted `pmbgi`/`stakeholder_pvmbg` layers only, `Cache-Control: public, max-age=3600`, no mobile calls to PVMBG). UI remains fail-closed (`KrbLayerState.error` / `unavailable`, never fabricating legend classes/colors) unless `GetLegendGraphic` PNG bytes succeed from the backend proxy. Note (`2026-12-13`): upstream `https://vsi.esdm.go.id/data/api/public/geohazard/map-layer/layers` timed out from the local test network (`curl` exit 28), so runtime fallback behavior is verified via loopback proxy mock and live verification remains gated on upstream reachability.

## 6. v0.6 road and lifecycle provenance
Source of product change: lecturer feedback relayed by Farros and approval 10 Dec 2026 (not official SOP). D-001 visual baseline from GitHub PR #3. Official graph/road geometry, approved corridor, site accessibility, authority and recovery SOP remain unverified. Store dataset URL/operator, version/coverage/license, source geometry accuracy, reviewer/approval ref/time, allowed travel profiles, valid/review period. Each report retains source observation time, public restriction shows verified scope/source/as-of only. Synthetic graph uses fictional A/B/C/D nodes and Posko Simulasi A. OSM data/tiles licenses distinct; do not assert OSM proves route passability or government approval. G21–G24 pending.
