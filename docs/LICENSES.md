# Dependency and asset inventory (reconcile lockfiles before release)
For every Cargo/Flutter package, font, map tile/data, SDK, runtime service, dataset, and asset: name | pinned version/digest | source URL | license | obligations | runtime/dev-only | verification evidence | owner. Use `Cargo.lock`/`pubspec.lock`; record OS SDK exception per `docs/RULEBOOK.md`. No public OSM bulk tile cache. Run `cargo audit`/equivalent, Flutter dependency/license check, and secret scan before release; record actual outputs only.

## Observed mobile dependencies & local assets (`apps/mobile/pubspec.yaml`)
| Name | Version / file | Source URL | License | Obligations | Scope | Verification | Owner |
|---|---|---|---|---|---|---|---|
| Flutter SDK / Dart | Flutter 3.50.2 / Dart 3.14.2 (constraint `>=3.10.0 <4.0.0`) | https://flutter.dev | BSD-3-Clause | Preserve copyright notice | Runtime/SDK | `flutter --version` verified (PR #2/#3) | Farros / Satria |
| `flutter_riverpod`, `go_router`, `dio` | `^2.6.1`, `^14.8.1`, `^5.11.1` (`pubspec.lock`) | https://pub.dev | MIT / BSD-3-Clause | Preserve license notices | Runtime | In `pubspec.yaml` (PR #2); final license audit pending | Satria |
| `drift`, `drift_flutter`, `path_provider`, `path`, `flutter_secure_storage` | `^2.35.4`, `^0.3.1`, `^2.1.6`, `^1.9.1`, `^9.2.4` (`pubspec.lock`) | https://pub.dev | MIT / BSD-3-Clause | Preserve license notices | Runtime | In `pubspec.yaml` (PR #2); final license audit pending | Satria |
| `cryptography`, `crypto`, `uuid` | `^2.9.0`, `^3.0.8`, `^4.7.0` (`pubspec.lock`) | https://pub.dev | Apache-2.0 / BSD-3-Clause / MIT | Preserve license/NOTICE | Runtime | In `pubspec.yaml` (PR #2); final license audit pending | Satria |
| `qr_flutter`, `mobile_scanner` | `^4.1.0`, `^6.0.11` (`pubspec.lock`) | https://pub.dev | BSD-3-Clause (NOTE: ML Kit Android dependency check needed for G03/Rulebook §10) | Verify OSS compliance or open-source fallback | Runtime | In `pubspec.yaml` (PR #2); **G03 license gate pending** | Satria |
| `flutter_map`, `latlong2`, `geolocator` | `^8.1.1`, `^0.9.1`, `^13.0.4` (`pubspec.lock`) | https://pub.dev | BSD-3-Clause / Apache-2.0 / MIT | Preserve license notices | Runtime | In `pubspec.yaml` (PR #2); final license audit pending | Satria |
| `share_plus`, `url_launcher`, `cupertino_icons`, `material_ui` | `^10.1.4`, `^6.3.3`, `1.0.9`, `^1.1.0` (`pubspec.lock`) | https://pub.dev | BSD-3-Clause / MIT | Preserve license notices | Runtime | In `pubspec.yaml` (PR #2/#3) | Farros / Satria |
| `flutter_lints`, `drift_dev`, `build_runner`, `integration_test`, `sqlite3` | `^6.0.0`, `^2.35.3`, `^2.17.1`, `sdk: flutter`, `3.9.3` | https://pub.dev | BSD-3-Clause / MIT | Dev/test-only | Dev-only | In `pubspec.yaml` + `pubspec.lock` (`WBS 4.01` audited on `dev-satria`) | Satria / Farros |
| Plus Jakarta Sans (static TTF) | Regular/Medium/SemiBold/Bold + `OFL.txt` | https://github.com/tokotype/PlusJakartaSans | SIL OFL-1.1 | Bundle `OFL.txt`, no standalone font resale | Runtime (local asset) | Planned/bundled on `dev-farros` (PR #3) | Farros |
| JAGA Brand Assets & Vector Pattern | `jaga_logo_mark.png`, `jaga_logo_full.png`, `pattern_topo_contour.svg` | Original team asset (`5c4de8b`, PR #3) | Project owned | Subject to competition HKI terms | Runtime (local asset) | Bundled on `dev-farros` (`5c4de8b`, 2026-12-10) | Farros |
| Editorial Illustrations | `hero_merapi_editorial.jpg`, `icon_panduan.png`, `icon_pendampingan.png` | Team/AI-generated asset (`5c4de8b`, PR #3) | Team-generated (pending Farros tool/HKI attestation before release) | Documented in `CONTENT_SOURCES.md` §4 & `AI_USAGE.md` | Runtime (local asset) | Commit provenance `5c4de8b` (`2026-12-10`, Elnathz) verified; no third-party stock photo/PII; generator tool attestation pending | Farros |

## Observed mobile release QA & size check (`WBS 4.01 / 4.04` on `dev-satria`)
- `flutter pub deps --no-dev --style=list` verified against `pubspec.lock` on `Flutter 3.50.2 / Dart 3.14.2` (`2026-12-13`).
- `flutter build apk --release --split-per-abi` output (`apps/mobile/build/app/outputs/flutter-apk/`):
  - `app-armeabi-v7a-release.apk`: `26,296,736` bytes (`25.08 MB`)
  - `app-arm64-v8a-release.apk`: `30,082,858` bytes (`28.69 MB`)
  - `app-x86_64-release.apk`: `32,425,769` bytes (`30.92 MB`)
  - Note: `armeabi-v7a` (`25.08 MB`) and `arm64-v8a` (`28.69 MB`) currently exceed the `<= 25 MB/ABI` target due to native ML Kit (`mobile_scanner`) + `sqlite3_flutter_libs`; `G03` ML Kit gate remains open.

## Observed backend dependencies (`services/backend/Cargo.toml` on `deployment`)
| Name | Version constraint | Source URL | License | Obligations | Scope | Verification | Owner |
|---|---|---|---|---|---|---|---|
| `axum`, `tokio`, `tower-http`, `serde`, `serde_json`, `sqlx`, `ed25519-dalek`, `sha2`, `base64`, `uuid`, `time`, `thiserror`, `tracing`, `tracing-subscriber`, `dotenvy` | Pinned in `services/backend/Cargo.lock` (PR #1) | https://crates.io | MIT / Apache-2.0 (dual/permissive; verify exact `cargo metadata`/`cargo audit` output) | Preserve license notices | Runtime | Merged on `deployment` (PR #1); `cargo audit` gate pending (`G08`/`T30`) | Iqbal |
| `tower` | `0.5` | https://crates.io | MIT | Dev-only | Dev-only | Merged on `deployment` (PR #1) | Iqbal |

## v0.6 candidates (not yet installed/verified)
- `petgraph` (https://github.com/petgraph/petgraph): candidate Rust graph library for WBS 2.19; pin exact version and verify MIT/Apache-2.0 license in `Cargo.lock` after integration.
- OpenStreetMap data & tiles (`https://www.openstreetmap.org/copyright`, `https://operations.osmfoundation.org/policies/tiles/`): ODbL data / CC-BY-SA-equivalent tile attribution `© OpenStreetMap contributors` rendered on map canvas (`volcano_map_screen.dart`); non-proprietary open-source basemap (`RULEBOOK.md` §10). Approved under `G15` by Project Lead (`Farros`, `2026-12-13`) with `DisabledMapCachingProvider` (no bulk public tile cache), `userAgentPackageName: id.jaga.jaga_mobile`, runtime `ENABLE_ONLINE_MAP_TILES` (`true` in `main.dart`, `false` default in widget tests), and neutral coordinate-grid fallback offline.
- PVMBG KRB WMS layer (`pmbgi:KRB_GA_2023_KSP`): official Badan Geologi / PVMBG public GeoServer WMS (`version=1.1.1`, `image/png`) proxied with bounded 1-hour cache (`max-age=3600`) via JAGA backend `/api/v1/public/geohazard/map-layer/wms` and rendered only after real `GetLegendGraphic` PNG verification (`X-JAGA-Source: Badan Geologi, PVMBG`).
- Real official route/road geometry requires explicit permission/version/source (`G21`); local demo uses synthetic team-generated graph clearly marked `SIMULASI`.
- Proprietary background push providers remain conditional on approved OSS alternative or written committee permission (`G18` / `RULEBOOK.md` Bagian II §10).
