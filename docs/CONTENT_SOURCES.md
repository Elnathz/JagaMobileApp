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
- **Additional verified endpoints in MAGMA Open API v2 Postman collection (backend-contract scope, owner: Iqbal):**
  - Geohazard & status feeds: `/api/v2/press-release`, `/api/v2/home/esdm`, `/api/v2/volcano/ven`, `/api/v2/volcano/vona`, `/api/v2/volcano/visual`, `/api/v2/volcano/helicorder`, `/api/v2/ground-movement`, `/api/v2/earthquake-tsunami`, CAP XML (`/api/public/cap/...`).
  - Public geospatial endpoints: `/api/public/geohazard/my-location` (returns KRB `indga` 1–3 and provisional lahar/rombakan `volcano_advisory` `indga=0` disclaimer), `/api/public/geohazard/map-layer/wms` (`version=1.1.1&tiled=true`, `GetMap`/`GetFeatureInfo`/`GetLegendGraphic`, workspaces `pmbgi` and `stakeholder_pvmbg`, live KRB overlay gated under `G15`), `/api/public/geohazard/map-layer/layers`.
  - Upstream VAR / press-release `rekomendasi` payloads may contain PVMBG Bandung contact `(022) 7272606` or specific volcano observation post phone numbers; these belong to technical PVMBG advisories and do not replace `112`/BPBD dispatch.

## 2. Preparedness guides (`FR06` — household & community)
- **Official national handbook reference:** *Buku Saku Tanggap Tangkas Tangguh Menghadapi Bencana*, Badan Nasional Penanggulangan Bencana (BNPB), Cetakan ke-4 (2019) / Cetakan ke-5 (2020) (covers family emergency planning, Tas Siaga Bencana, volcanic eruption, earthquake, landslide, and evacuation preparedness).
- **Verified public portal URLs checked (`200 OK`, `2026-12-13`):**
  - Perpustakaan Nasional RI (BintangPusnas): `https://bintangpusnas.perpusnas.go.id/konten/BK84028/tanggap-tangkas-tangguh-menghadapi-bencana-alam/preview`
  - Portal Perpustakaan BNPB: `https://perpustakaan.bnpb.go.id/`
  - PPID Pemerintah Provinsi Jawa Tengah (catalog/publication page): `https://ppid.jatengprov.go.id/tanggap-tangkas-tangguh-menghadapi-bencana/`
  - Verification note: direct `https://bnpb.go.id` requests returned `403 Forbidden` to automated scripts. Bundled fixture guide cards (`apps/mobile/lib/core/repository/fake_jaga_repository.dart`) remain labeled as practice/fixture content until curated, edition-pinned BNPB/BPBD excerpts are reviewed by Farros + Iqbal/Satria for `live` mode.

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
- **Vector pattern:** `apps/mobile/assets/illustrations/pattern_topo_contour.svg` (991 B) — original non-attributed SVG contour graphic (`Team original`, no third-party map polygon claims).
- **Editorial illustrations:** `apps/mobile/assets/illustrations/hero_merapi_editorial.jpg` (38,049 B), `icon_panduan.png` (55,627 B), and `icon_pendampingan.png` (70,057 B) — team/AI-generated editorial artwork introduced in `5c4de8b` (PR #3) to match D-001 visual language; contains no real household PII or unattributed third-party news photography. Any commercial/HKI license submission detail remains owned by Farros for competition sign-off.

## 5. Basemap candidate — G15 pending
- OpenStreetMap standard raster tiles: `https://tile.openstreetmap.org/{z}/{x}/{y}.png`, operated by OpenStreetMap Foundation. Candidate for interactive display only; no pinned coverage/date and no offline bundle. [Tile policy](https://operations.osmfoundation.org/policies/tiles/) and [data attribution](https://www.openstreetmap.org/copyright) are separate. This entry is not approval: reviewer/date and permission or compliant alternative remain pending. Default builds use a neutral coordinate grid for verified points and a location list fallback. Do not enable the tile candidate for demo or release before G15 clears.

## 6. v0.6 road and lifecycle provenance
Source of product change: lecturer feedback relayed by Farros and approval 10 Dec 2026 (not official SOP). D-001 visual baseline from GitHub PR #3. Official graph/road geometry, approved corridor, site accessibility, authority and recovery SOP remain unverified. Store dataset URL/operator, version/coverage/license, source geometry accuracy, reviewer/approval ref/time, allowed travel profiles, valid/review period. Each report retains source observation time, public restriction shows verified scope/source/as-of only. Synthetic graph uses fictional A/B/C/D nodes and Posko Simulasi A. OSM data/tiles licenses distinct; do not assert OSM proves route passability or government approval. G21–G24 pending.
