# JAGA Release, Audit, DB Topology & Rollback Runbook

Dokumen ini mendefinisikan prosedur rilis, audit dependensi/secret, pemisahan role database, verifikasi restore, dan rollback untuk baseline [ARCHITECTURE_DEPLOYMENT.md](./ARCHITECTURE_DEPLOYMENT.md).

---

## 1. Shared VPS Preflight & DB Topology (WBS `1.13`)

### Keputusan Topologi & Pemisahan Role DB (`1.13.2`)
- **Local Development ([compose.yaml](../compose.yaml), project `jaga-dev`)**: `postgres:16-alpine` lokal terikat ke `127.0.0.1:5432` dengan volume `jaga_pg_dev` dan `MAGMA_MODE=fixture`.
- **Shared VPS Production ([infra/docker-compose.prod.yml](../infra/docker-compose.prod.yml), project `jaga-prod`)**: instance `postgres:16-alpine` terpisah dari layanan Pulih pada Docker bridge network `jaga_internal` (`internal: true`, port `5432` **tidak** di-publish ke host/publik).
- **Pemisahan Role Database ([infra/db_roles.sql](../infra/db_roles.sql) & [infra/.env.prod.example](../infra/.env.prod.example))**:
  - `jaga_migrator` (DDL): dipakai **hanya** oleh service one-shot `migrate` (`--migrate-only` / `MIGRATION_DATABASE_URL`).
  - `jaga_runtime` (DML-only: `SELECT, INSERT, UPDATE, DELETE` + sequence `USAGE, SELECT`): dipakai oleh service `api` dengan `AUTO_MIGRATE=false`. Kredensial superuser (`POSTGRES_USER`) **tidak** dibagikan ke container `api`.
- **Resource Budget Container**:
  - `db`: `0.50` CPU, `640m` RAM limit.
  - `api`: `0.50` CPU, `384m` RAM limit, user non-root `jaga`, `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, bind `127.0.0.1:18081` di belakang reverse proxy TLS host.

### VPS Capacity Gate & Preflight (`1.13.1` — Pending Authorized VPS Telemetry)
Status **`1.13.1` masih pending** karena telemetri live dari VPS Pulih belum diambil dari host terotorisasi. Sebelum deploy ke VPS bersama Pulih, operator wajib menjalankan pengecekan pada host terotorisasi dan mencatat peak Pulih + JAGA:
```bash
free -m
df -h
df -i
docker stats --no-stream
ss -tulpn | grep -E '18081|5432' || true
```
**Syarat minimum sebelum deploy (PRD §147 & `ARCHITECTURE_DEPLOYMENT.md` §5):**
- Available RAM `>= 1.5 GiB` sebelum deploy dan menyisakan safety reserve setelah stack `jaga-prod` menyala.
- Free disk `>= 10 GiB` (dan inode tersedia memadai).
- Sustained CPU `< 60%` sebelum deploy.
- **Stop condition**: Jika salah satu ambang batas gagal atau port `18081` bentrok, hentikan deployment; **dilarang keras** melakukan build Rust di shared VPS.

---

## 2. Dependency, License & Secret Audit (WBS `3.10.2` / `4.03.1`)

Audit dijalankan pada `services/backend/Cargo.lock` dan [deny.toml](../services/backend/deny.toml) di CI (`.github/workflows/backend.yml`):
- **Advisory scan**: `cargo audit` terhadap `Cargo.lock` (RustSec advisory database).
- **Approved Exceptions (Transitive Dependencies pada `Cargo.lock`)**:
  - `RUSTSEC-2026-0620` (`curve25519-dalek 4.1.3`, transitive dari `ed25519-dalek 2.2.0`): fix berada pada major release `>=5.1.0` yang belum diadopsi `ed25519-dalek 2.x`; dipantau untuk upgrade saat `ed25519-dalek` merilis dukungan v5.
  - `RUSTSEC-2026-0459` (`libsqlite3-sys 0.30.1`, transitive dari `sqlx 0.8.6`): tidak digunakan di runtime JAGA (backend hanya memakai driver PostgreSQL).
  - `RUSTSEC-2023-0071` (`rsa 0.9.10`, transitive dari `sqlx 0.8.6` / MySQL auth): tidak digunakan di runtime JAGA (backend hanya memakai PostgreSQL + Ed25519).
- **License & source policy**: `cargo deny --locked check` memverifikasi semua transitive dependency berasal dari `crates.io-index`, tanpa wildcard, dan berlisensi permisif yang diizinkan di `deny.toml`.
- **Secret scan**: pemindaian pola kredensial pada tracked files di luar test/docs/template; `.env` dan `.env.prod` wajib di-gitignore dan disuntikkan hanya di host/CI.
- **Base image pinning ([Dockerfile](../services/backend/Dockerfile))**:
  - Builder: `rust:1.100.1-bookworm@sha256:e8e9a26557403bec5a37ba8b0c3f57ec0992f984ade7dee820071ab418a86b85`
  - Runtime: `debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e`

---

## 3. Release Packaging & Container Deployment (WBS `4.03.1`)

1. **Build di CI atau workstation (bukan di VPS)** menggunakan override [docker-compose.build.yml](../infra/docker-compose.build.yml):
   ```bash
   docker compose -f infra/docker-compose.prod.yml -f infra/docker-compose.build.yml build api
   ```
2. **Catat immutable digest** image yang lolos smoke test (`JAGA_IMAGE_REF=<registry_or_repo>@sha256:<digest>`), lalu distribusikan ke VPS (`docker pull` atau `docker load`).
3. **Jalankan migrasi & stack di VPS** memakai digest immutable di `.env.prod`:
   ```bash
   docker compose -f infra/docker-compose.prod.yml --profile migrate run --rm migrate
   docker compose -f infra/docker-compose.prod.yml up -d db api
   curl -fsS http://127.0.0.1:18081/health
   curl -fsS http://127.0.0.1:18081/ready
   ```

---

## 4. Backup, Isolated Restore & Safe Rollback (WBS `4.03.2`)

### Kebijakan Backup Produksi
- Ambil backup sebelum setiap rilis dengan permission ketat (`chmod 600`, owner khusus operator/backup):
  ```bash
  umask 077
  mkdir -p /var/backups/jaga
  docker compose -f infra/docker-compose.prod.yml exec -T db \
    pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --format=custom \
    > "/var/backups/jaga/jaga_pre_deploy_$(date -u +%Y%m%dT%H%M%SZ).dump"
  ```
- Simpan salinan terenkripsi off-host, terapkan retensi minimum 7–14 hari, dan catat log hasil verifikasi restore berkala.
- **Verifikasi terisolasi** menggunakan [scripts/backup_restore_verify.sh](../scripts/backup_restore_verify.sh): membuat database sementara berakhiran hex acak, membandingkan manifest `_sqlx_migrations` (`version`, `checksum`, `success`), daftar tabel `public`, dan row count tabel inti antara sumber dan hasil restore, lalu membersihkan database sementara milik proses tersebut saja.

### Prosedur Rollback (Tanpa Merusak DB Produksi)
- **Jalur Utama — Schema Kompatibel (Rollback Image Digest Immutable)**:
  1. Ubah `JAGA_IMAGE_REF` di `.env.prod` ke **digest `@sha256:...` versi sebelumnya** (immutable, bukan tag mutable).
  2. Jalankan ulang `api`:
     ```bash
     docker compose -f infra/docker-compose.prod.yml up -d api
     curl -fsS http://127.0.0.1:18081/health
     curl -fsS http://127.0.0.1:18081/ready
     ```
- **Jalur Schema Tidak Kompatibel — Forward/Recovery Migration**:
  1. Hentikan `api` (`docker compose -f infra/docker-compose.prod.yml stop api`).
  2. Prioritaskan **reviewed recovery migration** baru yang aman terhadap data eksisting sebelum menyalakan versi image target.
- **Disaster Recovery (Hanya Jika Data/Schema Rusak Berat — Jangan `pg_restore --clean` Langsung ke DB Produksi)**:
  1. **Stop writes**: `docker compose -f infra/docker-compose.prod.yml stop api`.
  2. **Catat RPO/RTO**: estimasikan potensi kehilangan write antara timestamp dump pre-deploy dan waktu insiden (`RPO = selisih waktu sejak backup`, target `RTO <= 30 menit`), dan komunikasikan ke koordinator/operator.
  3. **Backup kondisi saat ini terlebih dahulu** (`jaga_incident_<ts>.dump`) sebelum menyentuh data apa pun. **Dilarang** menghapus DB atau volume produksi (`jaga_pg_prod`).
  4. **Restore ke DB terpisah** (`jaga_prod_recovery_<ts>`), jalankan validasi integritas (`_sqlx_migrations`, tabel, row count, read query `/api/v1/public/volcanoes` di staging/fixture).
  5. **Controlled cutover**: setelah persetujuan operator, arahkan koneksi ke DB tervalidasi (atau rename DB dalam maintenance window) dan verifikasi `/health` + `/ready`.
