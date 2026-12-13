# JAGA — Jaringan Akuntabilitas dan Kesiapsiagaan Geologi Komunitas

**JAGA** adalah aplikasi mobile Android (Flutter) dan backend API (Rust + PostgreSQL) untuk mendukung kesiapsiagaan, tanggap darurat evakuasi, dan pemulihan pascabencana geologi di tingkat komunitas (Desa/Kelurahan dan RT). JAGA menjembatani laporan resmi aktivitas gunung api serta peta bahaya geologi dari **MAGMA Indonesia (PVMBG)** dengan koordinasi operasional warga, relawan posko, dan koordinator lapangan—termasuk saat jaringan seluler terputus (*offline-first*).

> **Posisi & Batas Kewenangan:** JAGA merupakan sarana koordinasi dan akuntabilitas komunitas, **bukan** kanal peringatan dini resmi pemerintah dan **bukan** penentu keselamatan jalan. Setiap layar informasi gunung api menampilkan atribusi **`MAGMA Indonesia, PVMBG`** beserta penafian **`"JAGA bukan kanal peringatan resmi PVMBG"`**.

---

## 1. Permasalahan yang Diselesaikan

Saat aktivitas gunung api naik ke **Level III (Siaga)** atau **Level IV (Awas)**, buletin dan rekomendasi resmi PVMBG sudah tersedia untuk publik. Namun di tingkat desa dan RT, pelaksanaan di lapangan kerap terkendala oleh empat celah operasional:

1. **Diseminasi Informasi Tidak Terukur:** Pesan berantai di grup percakapan sering dianggap sudah menjangkau semua warga, padahal pengurus RT belum tahu Kepala Keluarga (KK) mana yang benar-benar telah membaca dan memahami rekomendasi resmi PVMBG.
2. **Warga Rentan Tanpa Ponsel/Akun Tertinggal:** Lansia, penyandang disabilitas, ibu hamil, dan warga dengan kebutuhan obat rutin sulit diprioritaskan apabila sistem menuntut setiap orang mendaftarkan akun mandiri.
3. **Sinyal Seluler Putus & Konflik Pencatatan Posko:** Jaringan di lereng gunung kerap terputus saat krisis. Pencatatan kertas di beberapa posko berisiko menimbulkan hitungan ganda saat pengungsi berpindah tempat, menyulitkan pelacakan keluarga terpisah, dan memicu selisih data saat jaringan kembali pulih.
4. **Jalan Desa Tertutup Mendadak & Kasus Tercecer ke Pemulihan:** Penutupan jalur evakuasi lokal oleh material vulkanik atau pohon tumbang sering tidak terpropagasi cepat ke warga, sementara permintaan bantuan darurat yang belum tuntas sering hilang ketika fase beralih ke pemulihan (*recovery*).

---

## 2. Fitur Utama dan Cara Kerja Aplikasi

### Empat Pilar Fungsional

1. **Diseminasi Terukur & Evakuasi Inklusif**
   - **Siklus Informasi Terikat Versi Laporan:** Koordinator membuka siklus informasi yang dikunci pada salinan tetap (*immutable snapshot*) versi laporan aktivitas gunung api. Cakupan penerimaan dihitung independen per KK dari bukti nyata (aplikasi, kunjungan relawan, radio, atau formulir kertas); pesan siaran tidak pernah dihitung otomatis sebagai konfirmasi.
   - **Registri Individu Tanpa Akun & Prioritas Fungsional:** Pengurus RT mendata anggota keluarga secara individual meskipun yang bersangkutan tidak memegang ponsel atau akun. Urutan prioritas bantuan dihitung deterministik dari kebutuhan fungsional yang belum terpenuhi (`mobility_support`, `assistive_device`, `escort`, `transport`, `medication_continuity`, dll.) disertai alasan (*reason tags*) dan jejak audit *override* koordinator.
   - **Akuntabilitas Keberadaan (*Whereabouts*):** Membedakan laporan mandiri warga (*self-report*) dari verifikasi fisik petugas posko (`VERIFIED_SHELTER`, `VERIFIED_ASSEMBLY`, `VERIFIED_DEPARTED`), mencegah satu warga memiliki dua *active stay* sekaligus, serta memisahkan pengunjung luar desa (*unlisted visitors*) dari daftar target warga.

2. **Rute Koridor Evakuasi Adaptif**
   - Menghitung rute koridor jalan kaki/evakuasi terarah menuju posko terdekat menggunakan algoritma Dijkstra bertingkat: prioritas koridor aktif **<= 500 m**, fallback **<= 800 m**, atau mengembalikan status jujur **`NO_ROUTE`** bila seluruh jalur terverifikasi tertutup.
   - Relawan dapat melaporkan hambatan/penutupan ruas jalan dari lapangan; status penutupan baru aktif setelah diverifikasi koordinator (*Compare-And-Swap* / revisi graf), lalu menyebar melalui *Server-Sent Events* (SSE) dan sinkronisasi klien. Pada tahap rilis saat ini, graf lokal memakai data sintetis berlabel `SIMULASI`.

3. **Ketahanan Operasi Offline & Estafet QR `JAGA2`**
   - Seluruh mutasi lapangan dikemas sebagai amplop **`JAGA2`** berkanonikalisasi *strict* RFC 8785 (JCS) dan ditandatangani di perangkat memakai kunci **Ed25519** yang terikat pada *Offline Capability Lease* berbatas waktu dari server.
   - **Durable Outbox SQLite & QR Relay:** Saat internet mati, event tersimpan atomik di SQLite lokal (`drift`) dan tetap aman meski aplikasi ditutup paksa. Relawan di posko tanpa sinyal dapat menampilkan paket `JAGA2` sebagai **QR Code** untuk dipindai ponsel kurir yang menuju area bersinyal. Server memverifikasi tanda tangan dan *grant* aktor asli secara idempoten (*exact-once*, tanpa *Last-Write-Wins* diam-diam), lalu mengarahkan benturan observasi atau transkripsi formulir kertas ke antrean **`review_cases`**.

4. **Kontinuitas Fase Bencana, Laporan Agregat & Isolasi Latihan (`Drill`)**
   - Mengelola transisi fase **Kesiapsiagaan -> Tanggap Darurat -> Pemulihan (*Recovery*)**: permintaan bantuan yang belum selesai saat operasi ditutup otomatis dibawa (*carry-over*) ke antrean pemulihan beserta penugasan dan evaluasi akhir, ditambah fitur ekspor/pratinjau CSV teragregasi (`reporting.rs`).
   - **Mode `drill` Terisolasi Penuh:** Latihan warga/relawan menggunakan ruang penyimpanan, *cursor* sinkronisasi, dan hitungan okupansi terpisah sehingga tidak pernah mencemari data operasional nyata.

### Matriks Peran Pengguna (*Server-Enforced Scope*)

| Peran | Hak Akses & Ruang Lingkup |
|---|---|
| **Pengunjung Publik (Tanpa Login)** | Melihat katalog gunung api, status & laporan VAR MAGMA, peta KRB & posko publik, rute koridor publik (GPS opsional / titik awal manual), serta panduan resmi kesiapsiagaan. |
| **Warga** | Mengonfirmasi penerimaan informasi bagi KK sendiri, memperbarui keberadaan mandiri & kebutuhan fungsional anggota keluarga, mengajukan permintaan bantuan. |
| **Relawan** | Mengakses hanya tugas aktif dan resource yang tercakup dalam *scoped grant* (per mode, area RT, posko, operasi, dan kapabilitas seperti `verify_whereabouts`, `transcribe_paper`, `contingency_record`). |
| **Koordinator RT** | Mengelola daftar warga, verifikasi kebutuhan, dan penyelesaian *review case* terbatas pada area RT miliknya sendiri (`member.area_id`). |
| **Koordinator Desa** | Memiliki wewenang lintas RT dalam komunitas untuk membuka siklus informasi & operasi evakuasi, verifikasi penutupan jalan, menerbitkan *grant*, dan transisi fase pemulihan. |

---

## 3. Pemanfaatan API MAGMA

Integrasi dengan **PVMBG MAGMA Open API v2** dan layanan peta geologi publik dijalankan dari `services/backend/src/magma/live.rs` sesuai ketentuan teknis panitia (lihat rincian lengkap di [docs/MAGMA_MAPPING.md](docs/MAGMA_MAPPING.md)):

| Komponen | Endpoint Resmi (`https://vsi.esdm.go.id/data`) | Implementasi & Pengamanan di JAGA |
|---|---|---|
| **Autentikasi Stakeholder** | `POST /api/login/stakeholder` | Berjalan 100% di sisi server (kredensial tidak pernah masuk ke APK atau git). Token dienkripsi **ChaCha20-Poly1305 AEAD** di PostgreSQL (`upstream_token_state`), *cooldown* maks. **1 login berhasil/jam** & *budget* maks. **10 percobaan gagal/jam**. |
| **Katalog & Status Gunung Api** | `GET /api/v2/volcano/list` & `GET /api/v2/volcano/list/status` | Menyinkronkan `ga_code`, nama, koordinat WGS84 tervalidasi, dan status resmi `1..4` -> `Level I (Normal)` s.d. `Level IV (Awas)` secara verbatim. Dijaga *atomic quota gate* di database (**60 req/menit & 5.000 req/hari**) + *cache* server (`TTL >= 180s`). |
| **Laporan Aktivitas (VAR)** | `GET /api/v2/volcano/var` & `GET /api/v2/volcano/var/{code}` | Menyimpan `noticenumber`, tanggal, visual, kegempaan, serta `rekomendasi` resmi apa adanya ke `report_versions` dengan *content hash* SHA-256 sebagai dasar pembukaan siklus informasi. |
| **Peta Bahaya (WMS) & Cek Titik** | `GET /api/public/geohazard/map-layer/wms` & `GET /api/public/geohazard/my-location` | Mendukung overlay peta kawasan rawan bencana ruang kerja `pmbgi` (`pmbgi:KRB_GA_2023_KSP`, `pmbgi:ga_rek`, dll.) serta pemeriksaan koordinat lokasi. |

- **Status Kesegaran Data (*Freshness*):** Setiap respons menyertakan `mode` (`live` | `fixture`) dan `freshness` (`live` | `cached` | `stale` | `unavailable`). Bila upstream terkena batas kuota atau pembatasan jaringan/WAF, sistem menyajikan salinan terakhir berlabel `stale` atau menjalankan mode simulasi deterministik (`MAGMA_MODE=fixture`) secara transparan.

---

## 4. Teknologi yang Digunakan

- **Mobile Client (`apps/mobile`):** Flutter 3 / Dart 3 (`sdk >=3.10.0 <4.0.0`), `flutter_riverpod`, `go_router`, `dio` (HTTP + SSE client), `drift` & `drift_flutter` (SQLite *outbox* & proyeksi terlingkup), `flutter_secure_storage`, `cryptography` & `crypto` (Ed25519 `JAGA2` & SHA-256), `qr_flutter` & `mobile_scanner`, `flutter_map`, `latlong2`, `geolocator`, `share_plus`, `url_launcher`.
- **Backend API (`services/backend`):** Rust (`axum 0.8`, `tokio`, `sqlx 0.8`, `reqwest 0.12`, `tower-http`, `tracing`, `argon2`, `ed25519-dalek`, `chacha20poly1305`, `sha2`).
- **Database:** PostgreSQL 16 dengan pemisahan peran DDL (`jaga_migrator`) dan DML runtime (`jaga_runtime`), transaksi penomoran *change-log cursor* per komunitas+mode, serta *advisory/row lock* untuk konkurensi.
- **Deployment, Keamanan & CI/CD:** Docker multi-stage build non-root (`read_only` rootfs, `cap_drop: ALL`, `infra/docker-compose.prod.yml` & `infra/docker-compose.edge.yml`), TLS reverse proxy Caddy/Nginx (`infra/proxy/`), serta GitHub Actions (`cargo fmt`, `cargo clippy`, `cargo audit`, `cargo deny`, 79+ *integration tests*, *container smoke test*, dan uji `pg_dump`/`pg_restore` terisolasi via `scripts/backup_restore_verify.sh`).
- Inventaris lengkap versi terkunci dan lisensi pihak ketiga tersedia di [docs/LICENSES.md](docs/LICENSES.md).

---

## 5. Petunjuk Instalasi dan Penggunaan

### Prasyarat
- Docker dan Docker Compose
- Toolchain Rust stabil (`rustc` & `cargo`)
- Flutter SDK (`>= 3.10`) dan Android SDK / Android Emulator (atau perangkat Android)

### Menjalankan Database & Backend (Mode Fixture Deterministik)

```bash
# 1. Clone repository
git clone https://github.com/Elnathz/JagaMobileApp.git
cd JagaMobileApp

# 2. Salin environment contoh (bawaan: MAGMA_MODE=fixture, aman tanpa kredensial live)
cp .env.example .env

# 3. Jalankan PostgreSQL 16 lokal
docker compose -p jaga-dev up -d db

# 4. Jalankan migrasi & isi data simulasi deterministik
#    (12 KK, 24 warga sintetis, 16 target operasi, 2 posko, graf rute A-B-D / A-C-D)
cd services/backend
cargo run --locked --bin seed

# 5. Jalankan server API (default http://127.0.0.1:18081)
cargo run --locked --bin jaga_backend
```

Verifikasi kesiapan backend dengan `curl -fsS http://127.0.0.1:18081/health` dan `curl -fsS http://127.0.0.1:18081/ready`.  
*(Untuk mengaktifkan `MAGMA_MODE=live`, lengkapi `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, `MAGMA_LIVE_MAPPING_VERIFIED=true`, `LEASE_SIGNING_KEY_ID`, dan `LEASE_SIGNING_KEY_HEX` di berkas `.env` lokal sesuai [docs/MAGMA_MAPPING.md](docs/MAGMA_MAPPING.md). Jangan pernah commit berkas `.env`.)*

### Menjalankan Aplikasi Flutter / Build APK

```bash
cd apps/mobile
flutter pub get

# Jalankan di Android Emulator (10.0.2.2 mengarah ke localhost komputer induk)
flutter run --dart-define=API_URL=http://10.0.2.2:18081

# Build APK rilis (pada build release, API_URL wajib memakai https://)
flutter build apk --release --dart-define=API_URL=https://<domain-server-jaga>
```

> Jika `--dart-define=API_URL` tidak diisi, aplikasi berjalan dalam mode pratinjau lokal (`FakeJagaRepository`, berlabel `SIMULASI`).

### Akun Simulasi (*Seed Accounts*)

Program `seed` menyediakan akun percobaan berikut dengan kata sandi awal **`JagaDemo2026!Simulasi`**:

| Peran | Username | Cakupan Wilayah | Skenario Uji |
|---|---|---|---|
| **Publik / Tamu** | *(Tanpa Login)* | Data publik | Katalog gunung api, laporan VAR, peta posko, rute koridor `500m`/`800m`, panduan resmi. |
| **Koordinator Desa** | `koordinator_demo` | Seluruh Komunitas (`RT 01` & `RT 03`) | Dashboard siklus `7/12` KK, operasi `16` target, verifikasi jalan tertutup, resolusi *review case*, fase *recovery*, CSV export. |
| **Koordinator RT** | `rt01_first_login_demo` | Khusus `RT 01` | Alur wajib ganti kata sandi login pertama dan isolasi akses antar-RT. |
| **Relawan** | `relawan_demo` | `RT 01` (*Scoped Grant*) | *Rapid check-in* offline, ketahanan SQLite saat *force-close*, QR relay `JAGA2`, lapor jalan tutup, transkripsi kertas. |
| **Warga** | `warga_demo` | Keluarga sendiri (`RT 01`) | Konfirmasi penerimaan informasi KK, laporan keberadaan mandiri, kebutuhan fungsional, permintaan bantuan. |

---

## 6. Struktur Repository & Dokumen Rujukan

```text
JagaMobileApp/
├── apps/mobile/          # Aplikasi Flutter Android (UI, Drift SQLite, JAGA2 crypto, SSE client)
├── services/backend/     # Peladen Rust (Axum, SQLx migrations, MAGMA adapter, 79+ integration tests)
├── contracts/            # Kontrak API OpenAPI (contracts/openapi.yaml)
├── infra/                # Compose produksi/edge, role DB (db_roles.sql), template env & Caddy/Nginx TLS
├── scripts/              # Preflight VPS, deploy/rollback, dan backup_restore_verify.sh
├── fixtures/             # Vektor uji golden JAGA2 & fixture deterministik
└── docs/                 # Dokumentasi arsitektur, kontrak, keamanan, dan pengujian
```

### Indeks Dokumentasi Utama
- **Produk & Arsitektur:** [docs/PRD.md](docs/PRD.md) · [docs/TDD.md](docs/TDD.md) · [docs/FLOWCHART.md](docs/FLOWCHART.md) · [docs/ROUTING_LIFECYCLE_CONTRACT.md](docs/ROUTING_LIFECYCLE_CONTRACT.md)
- **Integrasi MAGMA & Kontrak API:** [docs/MAGMA_MAPPING.md](docs/MAGMA_MAPPING.md) · [contracts/openapi.yaml](contracts/openapi.yaml)
- **Deployment, HTTPS & Keamanan:** [docs/ARCHITECTURE_DEPLOYMENT.md](docs/ARCHITECTURE_DEPLOYMENT.md) · [docs/RELEASE_AND_ROLLBACK.md](docs/RELEASE_AND_ROLLBACK.md) · [docs/HTTPS_PROXY_RUNBOOK.md](docs/HTTPS_PROXY_RUNBOOK.md) · [docs/VPS_PREFLIGHT.md](docs/VPS_PREFLIGHT.md)
- **Pengujian, Lisensi & Kepatuhan:** [docs/TEST_PLAN.md](docs/TEST_PLAN.md) · [docs/LICENSES.md](docs/LICENSES.md) · [docs/AI_USAGE.md](docs/AI_USAGE.md) · [docs/RULEBOOK.md](docs/RULEBOOK.md)
