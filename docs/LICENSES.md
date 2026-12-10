# Dependency and asset inventory (fill actual versions)
No backend dependency installed/verified yet. For every Cargo/Flutter package, font, map tile/data, SDK, runtime service, dataset, asset: name | pinned version/digest | source URL | license | obligations | runtime/dev-only | verification evidence | owner. Use Cargo.lock/pubspec.lock; record OS SDK exception per RULEBOOK.

## Verified mobile assets and packages (apps/mobile)
| Name | Pinned version / file | Source URL | License | Obligations | Scope | Verification | Owner |
|---|---|---|---|---|---|---|---|
| Flutter SDK / Dart | Flutter 3.50.2 / Dart 3.14.2 | https://flutter.dev | BSD-3-Clause | Preserve copyright notice | Runtime/SDK | `flutter --version` verified | Farros |
| material_ui | ^1.1.0 (pinned in `pubspec.lock`) | https://pub.dev/packages/material_ui | BSD-3-Clause | Preserve copyright notice | Runtime | `flutter pub get` verified | Farros |
| cupertino_icons | 1.0.9 (pinned in `pubspec.lock`) | https://pub.dev/packages/cupertino_icons | MIT | Preserve license notice | Runtime | `flutter pub get` verified | Farros |
| flutter_lints | ^6.0.0 (pinned in `pubspec.lock`) | https://pub.dev/packages/flutter_lints | BSD-3-Clause | Preserve copyright notice | Dev-only | `flutter analyze` | Farros |
| Plus Jakarta Sans (static TTF) | Regular/Medium/SemiBold/Bold + `OFL.txt` | https://github.com/tokotype/PlusJakartaSans | SIL OFL-1.1 | Bundle `OFL.txt`, no selling font standalone | Runtime (local asset) | Bundled in `apps/mobile/assets/fonts/` | Farros |
| JAGA Brand Assets | `jaga_logo_mark.png`, `jaga_logo_full.png` | Original team asset | Project owned | Subject to competition HKI terms | Runtime (local asset) | Bundled in `apps/mobile/assets/branding/` | Farros |

Proposed (not yet installed/verified): Riverpod, Dio, Drift, SQLx, Axum, PostgreSQL, rustls, ed25519 libraries, geolocator, flutter_map, map provider, local notifications. Background provider proprietary conditional on approved alternative/permission. No public OSM bulk tile cache. Audit `cargo audit`/equivalent, Flutter dependency review and secret scan, actual output only.
