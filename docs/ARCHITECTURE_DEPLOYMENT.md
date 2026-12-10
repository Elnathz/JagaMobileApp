# JAGA v0.6 — Infrastructure, auth, database and realtime runbook
Status: design baseline, not deployed/tested. 10 December 2026. Read TDD normative contracts. VPS user-provided: 2 vCPU, 4 GB RAM, 30 GB disk; shared with Pulih. No host access or telemetry available. Do not change Pulih, its ports, networks, proxy, credentials, volume or database. No claim that capacity is sufficient without measurement.

## 1. Technology and version policy
| Layer | Selected | Responsibility / justification |
|---|---|---|
| App | Flutter stable/Dart SDK bundled; Riverpod; go_router; Dio | Farros presentation; Satria networking/core; one app, permission-aware route guards |
| Storage | Drift SQLite, flutter_secure_storage; encrypted private DB via compatible SQLCipher/secure-storage approach after spike | Durable events and projections; key Keystore/Keychain, public cache separate; no production PII if encryption not validated |
| Native | geolocator, permission APIs, share_plus, mobile_scanner, qr_flutter, cryptography (Ed25519), flutter_local_notifications conditional | Validate exact plugin versions, licenses, ABI/platform compatibility; no QR PII; no background GPS |
| Map | flutter_map + latlong2 or equivalent; licensed basemap; offline authorized markers/list | No Google Maps dependency; no tile mass download from public OSM service; attribution mandatory |
| Backend | Rust stable, Axum/Tokio, tower/tower-http, serde/serde_json, reqwest rustls | Async modular monolith; Result/?, typed error; upstream adapter server-only |
| Database | PostgreSQL 16 (proposed supported major; pin exact patch after check), SQLx with postgres/migrate/runtime-tokio-rustls | FK/partial unique indexes, immutable event receipts, transactions; SQLx offline metadata if needed |
| Auth/crypto | argon2, rand/getrandom, SHA-256, ed25519-dalek, uuid, time/chrono, RFC8785-compatible canonicalization | Password hash and opaque token hash; deterministic vectors between Rust/Dart; no custom crypto |
| Realtime | Axum SSE (tokio broadcast/Notify as wake hint) + durable per-scope change log/inbox | No broker/Redis; reconnect/pull from DB; HTTP SSE only online foreground |
| Tooling | Docker Compose v2, GitHub Actions, existing reverse proxy Caddy/Nginx/Traefik (inspect actual), tracing JSON logs, curl/k6 own host only | Pin images to patch/digest; no build on shared VPS; automated fixture tests, resource limits |

Exact versions are NOT verified/pinned yet; Iqbal/Satria record SDK versions + Cargo.lock/pubspec.lock + licenses and compatibility evidence before freeze. No invented versions. Runtime OSS license or approved exception per rulebook. Android API24/iOS15 target contingent on plugin verification; demo Android. Sources: https://docs.docker.com/engine/containers/resource_constraints/ ; https://developer.android.com/develop/ui/views/notifications/notification-permission ; https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages . No existing Pulih stack assumed.

## 2. Login and provisioning
Guest public routes: no registration, no token, rate-limited; cached data optional. No social login, SMS OTP or Google account required. Account is independent of resident person. Coordinator desa seeded by local CLI with temporary credential read from stdin or protected file, not CLI history; create RT coordinators/relawan via scoped UI. Username unique normalized globally (or unique community code + username, choose global for MVP), randomly generated password presented once through secure direct handoff, mandatory password change first authenticated session; only change-password/logout allowed before change. No plaintext storage or email to group. Resident account invited by authorized RT coordinator and explicitly linked to permitted household/person; no automatic account for every resident. No account for minors needed. Staff membership has RT/desa/site/operation grant, not caller-provided role. Forgot password: authorized coordinator reset after local identity verification; revoke all sessions/keys, force password change, keep prior outbox reviewable. Reset coordinator desa via authorized CLI. No public self-signup.

Login POST /api/v1/auth/login {username,password,device_label}; HTTPS online; rate limit account+IP (initial 5 failed/15min per account, 30/IP/15min configurable, generic 401; avoid permanent lockout, no account enumeration). Argon2id initial proposal m=19456 KiB,t=2,p=1 or stronger after benchmark; unique salt, bounded hash workers (2 on shared VPS), avoid logging passwords. Opaque CSPRNG 32-byte tokens, store SHA-256 hashes only; access 15min, refresh absolute 7d rotating, reuse detection revokes family transactionally; single-flight refresh on client. POST /auth/change-password, /auth/refresh, /auth/logout, /devices/provision after change; revoke server sessions on disabled role/device, enforce on every request and stream. New device generates Ed25519 locally; register public key, signed scope lease max 72h and trust roster. Offline unlock device PIN/biometric only as locally protected cache gate; not equivalent to server auth. First launch offline guest cached only; revoked/expired/uncertain clock locks private views/new events; pending encrypted outbox survives. Logout warning and purge only when pending resolved or explicitly export/review authorized; no other account sees data. Password/credentials never in fixtures committed; synthetic accounts provisioned via runtime seed from env. Never use shared admin password.

## 3. DB decision and setup
Prefer dedicated JAGA PostgreSQL database and non-superuser role on an existing PostgreSQL instance ONLY if Pulih already has compatible Postgres, owner authorizes and headroom/backup verified; otherwise own PostgreSQL container and named volume with limits. Do not reuse Pulih database/schema/role. Separate app runtime role (DML scoped) and migration role (DDL), revoke public connect where appropriate, separate credentials. Local dev always `docker compose -p jaga-dev up -d db` with bind 127.0.0.1 only if native backend requires it; VPS DB private Docker network, never publish 5432. No PostGIS for simple marker/nearby: validate WGS84 coordinates, compute Haversine local; add only if actual official polygon queries warrant it. No raw resident GPS. DB migration files reviewed by Iqbal+Satria; schema versions backward-compatible via expand/contract, backup before migrations, no destructive rollback. SQLx pool start max 5/min 0, acquire timeout 3s, statement timeout 5s normal queries; 1 worker for MAGMA; pagination 50, no full-table polling; index scoped lookups. On separate instance start shared_buffers 128MB, work_mem 4MB, max_connections 20, maintenance_work_mem 64MB; tune measured. Do not change shared Postgres server config without Pulih owner. Fixture DB physically separate from live; drill logical namespace within its own operational database with composite FK, private access; no real resident data during competition.

## 4. Realtime and notifications
Durable notification/inbox row and change log written in same transaction as committed report, cycle, assignment, operation, review or receipt. A single Tokio task sends non-sensitive wake hints after commit; SSE `/api/v1/stream` authenticates bearer via header, no token in URL; payload `event: invalidate\ndata: {"kind":"changes_available"}\n\n` (no names, health, exact location, or confidential payload). Per account one active stream/device; heartbeat comment 20s, proxy read timeout >=75s, buffering disabled, no gzip buffering, disconnect on token expiry/scope change, client reconnect jitter 1/2/4/8/16/30s cap; 401 one refresh, 403 lock and rebootstrap. No holding SQL transaction or connection per SSE connection. DB cursor is authoritative: on reconnect or hint, single-flight `/sync/pull` using last persisted scoped cursor; atomic page/projection+cursor; use durable inbox IDs for unread; dedup, no ack implied. Guest refresh uses cached public catalog; no per-client upstream request. Foreground fallback 30–60s internal polling jitter, not upstream MAGMA. On app resume or network restoration, refresh and push pending first, then pull. Connectivity flag is hint, not proof. Record last server contact and freshness. App closed/offline no guarantee; keep HT/WA/direct communication. Local notifications only for already received update, respect Android permission/system and reduced interruption; no emergency alarm, no sensitive lockscreen data. Push provider interface optional P1: FCM/APNs only if rulebook allowance/approved alternative or written permission documented; token stored server-side with scope, revoke/rotate, no PII, payload generic 'Ada pembaruan JAGA', data fetched on open; no auto-ack. OSS alternative assessment (UnifiedPush compatible Android distributor, not iOS parity; verify usability/permissions, do not claim universal support). Local notifications not remote push. No provider provisioned now. Measure own demo target commit-to-visible <=3s p95 for connected foreground (not upstream delay); test network loss, duplicate hints, restart, missed events, denied permission and expired session. Upstream freshness constrained by official quota, not realtime guarantee.

## 5. Shared VPS sizing and preflight
Before deploy, ask owner/inspect authorized host via `free -h`, `df -h`, `df -i`, `uptime`, `docker stats --no-stream`, `docker system df`, `docker ps --format '{{.Names}} {{.Ports}}'`, `ss -ltn`, `du -sh` only agreed volumes, observe peak Pulih load and proxy. No command executed here. Avoid showing env/inspect secrets. Minimum proposed gate: available RAM >=1.5 GiB under normal peak before adding JAGA; disk >=10 GiB free; CPU sustained <60% pre-deploy; actual memory/CPU/disk test both projects. If not met, run local Android+backend or upgrade/second VPS. Do not rely on swap as capacity. Keep at least 0.75–1 GiB host/Pulih safety reserve after deployment, >=6 GiB free disk and avoid OOM. Values are planning thresholds, not benchmarks.

| Resource | Starting ceiling if headroom passes | Notes |
|---|---|---|
| JAGA API | 0.5 CPU / 384 MiB RAM | includes adapter/SSE; tune after measurements |
| JAGA dedicated Postgres (if needed) | 0.5 CPU / 640 MiB RAM | private volume; avoid second instance if shared safely |
| Combined JAGA | <=1 CPU / about 1 GiB container limits | actual usage may vary; Pulih not capped/modified by JAGA |
| Storage | app image <=300 MB target, DB+WAL <=2 GB initial budget, log rotation <=150 MB combined, backup <=1 GB local temporary | no offline map tiles hosted on VPS; off-host encrypted backups; prune only JAGA unused tags after verify |

Docker standalone Compose example (illustrative, not executable until Dockerfiles, migrations and env completed):
```yaml
name: jaga
services:
  api:
    image: ${JAGA_IMAGE:?pin immutable digest}
    restart: unless-stopped
    env_file: ./api.env
    cpus: 0.5
    mem_limit: 384m
    expose: ["8080"]
    networks: [jaga_private, existing_proxy]
    depends_on:
      db: {condition: service_healthy}
    logging: {driver: json-file, options: {max-size: "10m", max-file: "3"}}
  db:
    image: postgres:16 # replace with reviewed pinned digest
    restart: unless-stopped
    env_file: ./db.env
    cpus: 0.5
    mem_limit: 640m
    volumes: [jaga_pg:/var/lib/postgresql/data]
    networks: [jaga_private]
    healthcheck:
      test: [CMD-SHELL, 'pg_isready -U "$${POSTGRES_USER}" -d "$${POSTGRES_DB}"']
      interval: 10s
      timeout: 3s
      retries: 5
    logging: {driver: json-file, options: {max-size: "10m", max-file: "3"}}
volumes:
  jaga_pg: {}
networks:
  jaga_private: {}
  existing_proxy:
    external: true
    name: ${PROXY_NETWORK:?inspect existing proxy first}
```
If proxy is host-based, instead bind API `127.0.0.1:18081:8080` only after port check, and remove external network; proxy uses loopback. Never expose DB; firewall only approved SSH/HTTPS. Existing proxy config add isolated host `jaga.<approved-domain>` after TLS DNS ownership and owner approval; don't replace Pulih config or bind second :80/:443. Validate config before reload. SSE proxy disables buffering and read timeout. One API replica for demo; no HA claim, single VPS failure handled by offline contingency and paper. No deployment credentials in mobile/repo/AI. Env 0600 with `DATABASE_URL`, `MAGMA_MODE`, `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, `MAGMA_BASE_URL`, verified quota/TTL, `TOKEN_PEPPER` if used, server lease signing key path, `APP_ENV`, `RUST_LOG`, limits; unset placeholders fail ready in live; don't start unverified scheduler. Use per-project names, networks, volume.

## 6. Deployment, CI, monitoring and rollback
`main` stable; `deployment` integrated staging; personal `dev-*` branches. CI on PRs runs cargo fmt/clippy/test --locked, Flutter analyze/test, fixture schema/golden vectors; dependency and secret audit, no real MAGMA credentials on PR. Build image in Actions or local machine (never compile on VPS); push immutable SHA tag to approved registry, judge runtime OSS licensing verified; deploy only after approved PR/gates and protected environment. Pull image on VPS, verify backup, run reviewed migration with migration role, start `docker compose -p jaga up -d`; `/health` liveness (no secret), `/ready` DB+migration+config (upstream outage separate degraded state), smoke login/fixture and SSE. Record image digest/build SHA/API_URL. Judge APK release with HTTPS, not emulator loopback. Local: cargo init existing backend dirs, flutter create preserving AGENTS, compose DB, cargo migrate/seed/run, flutter run debug 10.0.2.2:8080 or adb reverse. No cloud deployment required if judging permits local. If remote judge requires access, HTTPS mandatory. Rollback app previous digest only when schema backward-compatible; otherwise reviewed recovery migration; never delete volume or `docker compose down -v` on shared host. Backup `pg_dump` custom format encrypted off-host, restore test to isolated database, proposed RPO 24h/RTO 2h for demo only, actual test; before migration additional backup. B08 device/shift handover: outgoing pending count, sync/QR relay before revoking if available; new device provision; lost device revoke; no lost pending recovery promise. Observe CPU/RSS, DB pool, disk/WAL, errors, 429, SSE connections, queue lag and age; redact IDs/PII; log retention 7 days proposed. Own backend k6 10/25/50 concurrent guest/auth stream and realistic writes in fixture, never test MAGMA or overload Pulih. Target p95 own cached GET <500ms, mutation <1s at 25 concurrent, SSE <3s p95, no dropped/duplicated writes; measure both service health, stop if CPU >85% 2 min, memory available <500MB, disk <6GB, Pulih error/latency regression. Upgrade or separate VPS if headroom fails. No capacity claim for thousands of residents based only on specs.

## 7. v0.6 routing and recovery deployment
Add a Rust module/library (`petgraph` candidate, license/version audit pending), not another container. Small fixture graph in PostgreSQL, cache versioned read-only snapshot; no dedicated geospatial engine or PostGIS requirement. For actual geometry store WGS84 JSON/ordered points with validation; set maximum nodes/edges/path length and response bytes after benchmark, rate-limit route compute and reports, never call MAGMA per routing request. Route graph CPU/memory and cache size measured separately, stop tests if Pulih impacted. SSE wake generic routing revision, no exact origin or reporter details; polling own backend only. Route cache/drafts per data-mode, community, mode and account where private; offline stale explicit. No new cloud dependency. Graph licenses and permission before distribution, no OSM public tile prefetch. GPS transient, no server log or tracking; manual node ID selection. Recovery case scoped API and audit reuse DB, no new microservice. Existing host preflight and HTTPS requirements remain. Existing local scaffold must not be recreated. G21–24 pending; no production route or recovery claim.
