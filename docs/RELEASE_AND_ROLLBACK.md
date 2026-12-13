# JAGA Release, Audit, DB Topology & Rollback Runbook

Dokumen ini menutup artefak M4 Gate untuk WBS **1.13**, **3.10.2**, dan **4.03** (`4.03.1` & `4.03.2`) sesuai baseline [ARCHITECTURE_DEPLOYMENT.md](./ARCHITECTURE_DEPLOYMENT.md).

---

## 1. Decision Record: Local Dev vs Shared VPS Database (WBS `1.13`)

### Keputusan
- **Local Development (`compose.yaml`, project `jaga-dev`)**: memakai container `postgres:16-alpine` lokal dengan port terikat ke `127.0.0.1:5432`, volume `jaga_pg_dev`, dan mode default `MAGMA_MODE=fixture`.
- **Shared VPS Production (`infra/docker-compose.prod.yml`, project `jaga-prod`)**: memakai container `postgres:16-alpine` terpisah di dalam project `jaga-prod` (tidak berbagi instance Postgres dengan layanan Pulih) pada bridge network `jaga_internal` (`internal: true`, port `5432` **tidak** di-publish ke host/publik).
- **Resource Budget Container (Shared VPS 2 vCPU / 4 GB RAM / 30 GB Disk)**:
  - `db`: `0.50` CPU, `640m` RAM limit.
  - `api`: `0.50` CPU, `384m` RAM limit, `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, bind hanya ke `127.0.0.1:18081` di belakang reverse proxy TLS host.

### Catatan Telemetri Host VPS Pulih (`1.13.1`)
Akses SSH dan telemetri live dari VPS Pulih **tidak tersedia** dari environment pengembangan lokal. Sebelum cutover produksi pertama di VPS, operator wajib menjalankan pengecekan kapasitas host dan mencatat hasilnya:
```bash
free -m
df -h
docker stats --no-stream
```
Pastikan sisa RAM bebas >= `1.2 GB` dan sisa disk >= `5 GB` sebelum menyalakan stack `jaga-prod`.

---

## 2. Dependency & Secret Audit (WBS `3.10.2`)

Verifikasi dijalankan pada `services/backend/Cargo.toml` (`jaga_backend v0.1.0`, `Apache-2.0`) dengan `Cargo.lock` terkunci (`--locked`):
- **Dependency tree**: `cargo tree --manifest-path services/backend/Cargo.toml --locked --edges normal --depth 1` memverifikasi 20 direct runtime dependencies (axum, sqlx, tokio, ed25519-dalek, chacha20poly1305, argon2, reqwest, serde, tracing, uuid, dll.) tanpa dependency lokal/git tak terkunci.
- **Secret scan**: pemindaian pola kredensial (`MAGMA_SECRET_KEY`, `LEASE_SIGNING_KEY_HEX`, token AWS/GitHub, private key PEM) pada tracked files di luar test/docs/template hanya menemukan placeholder berkomentar pada `services/backend/.env.example`.
- **Aturan Secrets**: `.env` dan `.env.prod` wajib di-gitignore dan hanya disuntikkan di host/CI; jangan pernah commit `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, atau `LEASE_SIGNING_KEY_HEX`.

---

## 3. Release Packaging & Build Verification (WBS `4.03.1`)

- **Binary release build**:
  ```bash
  cd services/backend
  cargo build --release --locked
  ```
- **Container build (`services/backend/Dockerfile`)**:
  - Multi-stage build (`rust:1-bookworm` -> `debian:bookworm-slim`), menyalin binary `jaga_backend` (dengan SQLx migrations tertanam via `sqlx::migrate!("./migrations")`), berjalan sebagai user non-root `jaga` (`uid 10001`), dan memeriksa `/health` pada port `18081`.
  - Build image ber-tag rilis:
    ```bash
    docker compose -f infra/docker-compose.prod.yml build
    ```

---

## 4. Backup, Isolated Restore & Rollback Procedure (WBS `4.03.2`)

### Pre-Deploy Backup & Isolated Restore Verification
Gunakan `scripts/backup_restore_verify.sh` untuk mengambil `pg_dump --format=custom` non-destruktif, me-restore ke database sementara `jaga_restore_verify_<timestamp>`, memverifikasi `_sqlx_migrations` (`success = true`) dan jumlah tabel `public`, lalu membersihkan database sementara:
```bash
DATABASE_URL="postgres://<user>:<pass>@127.0.0.1:5432/<db>" ./scripts/backup_restore_verify.sh
```
Langkah ini juga dijalankan otomatis di CI `.github/workflows/backend.yml` pada service `postgres:16-alpine` setelah `cargo test --locked`.

Untuk backup produksi sebelum upgrade di VPS (`jaga-prod`):
```bash
mkdir -p /var/backups/jaga
docker compose -f infra/docker-compose.prod.yml exec -T db \
  pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --format=custom \
  > "/var/backups/jaga/jaga_pre_deploy_$(date -u +%Y%m%dT%H%M%SZ).dump"
```

### Rollback Procedure
1. **Hentikan container API baru** agar tidak menulis data tambahan:
   ```bash
   docker compose -f infra/docker-compose.prod.yml stop api
   ```
2. **Kembalikan tag image API sebelumnya** (`JAGA_IMAGE_TAG=<previous_sha_or_tag>`).
3. **Jika upgrade sempat menjalankan migrasi breaking**, restore dump pre-deploy ke DB bersih lalu verifikasi tabel sebelum menyalakan API:
   ```bash
   docker compose -f infra/docker-compose.prod.yml exec -T db \
     pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists \
     < /var/backups/jaga/<dump_file>.dump
   ```
4. **Nyalakan kembali API versi sebelumnya dan verifikasi `/health`**:
   ```bash
   JAGA_IMAGE_TAG=<previous_sha_or_tag> docker compose -f infra/docker-compose.prod.yml up -d api
   curl -fsS http://127.0.0.1:18081/health
   ```
