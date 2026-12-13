# JAGA: Aplikasi Pendamping Warga dan Relawan untuk Kesiapsiagaan hingga Pemulihan Bencana

**JAGA** adalah aplikasi Android yang membantu warga, relawan posko, dan pengurus RT/desa saling terhubung saat menghadapi ancaman bencana geologi (seperti erupsi gunung api). Aplikasi ini menampilkan informasi resmi gunung api dari **MAGMA Indonesia (PVMBG)** dalam bahasa yang mudah dipahami, sekaligus membantu pencatatan warga, penunjuk jalur evakuasi ke posko, hingga tindak lanjut bantuan setelah kondisi membaik.

JAGA dirancang agar tetap bisa dipakai di wilayah lereng gunung atau posko darurat yang **sinyal internetnya terputus**.

> **Catatan Penting:** JAGA adalah alat bantu koordinasi warga dan relawan, **bukan** kanal peringatan dini resmi pemerintah dan **bukan** penentu aman atau tidaknya suatu jalan. Setiap informasi gunung api di dalam aplikasi selalu mencantumkan sumber **`MAGMA Indonesia, PVMBG`** beserta keterangan **`JAGA bukan kanal peringatan resmi PVMBG.`**.

---

## Unduh Aplikasi

Aplikasi Android JAGA dapat diunduh melalui situs berikut:

- **https://jaga.mulaipullih.my.id** <br>
Atau Link Berikut:
- **https://drive.google.com/file/d/1WrLFn8paKlVdZvdPyXTprVtLnwyDP-Wy/view?usp=drive_link**

---

## Mengapa JAGA Dibuat?

Saat status gunung api naik ke **Siaga (Level III)** atau **Awas (Level IV)**, informasi resmi sebenarnya sudah dirilis oleh pemerintah. Namun di lapangan, pengurus RT, relawan, dan warga sering menghadapi kendala nyata:

1. **Pesan grup tidak menjamin semua warga tahu.** Broadcast di grup percakapan sering tenggelam, sehingga pengurus RT tidak tahu keluarga mana yang sudah membaca arahan dan mana yang belum tersampaikan.
2. **Warga rentan sering terlewat.** Lansia, penyandang disabilitas, ibu hamil, atau warga tanpa ponsel sering tertinggal jika aplikasi mewajibkan setiap orang membuat akun sendiri.
3. **Sinyal mati saat kondisi genting.** Pencatatan manual di kertas pada beberapa posko berisiko membuat satu warga tercatat ganda atau anggota keluarga terpisah sulit dilacak.
4. **Jalan desa tertutup dan bantuan tercecer.** Jalur evakuasi bisa mendadak tertutup material atau pohon tumbang, sementara permintaan bantuan yang belum selesai saat evakuasi sering hilang begitu masa tanggap darurat berakhir.

---

## Cara Kerja JAGA di Tiga Fase Bencana

JAGA mendampingi komunitas secara utuh dalam tiga tahap: **sebelum kejadian**, **saat kejadian**, dan **sesudah kejadian**.

### 1. Sebelum Kejadian (Kesiapsiagaan)

Tahap ini membantu warga dan pengurus lingkungan bersiap sebelum keadaan darurat terjadi:

- **Pantau status resmi tanpa login:** Siapa saja bisa melihat daftar gunung api, level aktivitas resmi (`Level I Normal` sampai `Level IV Awas`), laporan aktivitas terbaru dari MAGMA Indonesia (PVMBG), peta kawasan rawan bencana, letak posko, serta panduan kesiapsiagaan.
- **Pendataan warga termasuk yang tanpa ponsel:** Pengurus RT bisa mendata anggota keluarga satu per satu beserta kebutuhan khususnya (seperti bantuan mobilitas, alat bantu, pendamping, transportasi, atau obat rutin). Warga yang tidak memiliki ponsel tetap tercatat dan bisa diprioritaskan.
- **Latihan evakuasi terpisah (`Mode Latihan`):** Desa atau RT bisa mengadakan simulasi atau latihan bencana menggunakan ruang data terpisah, sehingga catatan latihan tidak akan tercampur dengan data kejadian nyata.

### 2. Saat Kejadian (Tanggap Darurat & Evakuasi)

Saat pengurus desa membuka operasi evakuasi berdasarkan arahan pihak berwenang, JAGA membantu koordinasi lapangan dengan cepat dan rapi:

- **Memastikan informasi benar-benar sampai ke setiap keluarga:** Konfirmasi penerimaan informasi dihitung per Kepala Keluarga (KK) melalui aplikasi warga, kunjungan relawan, radio, atau formulir kertas, bukan dari sekadar pesan siaran.
- **Menentukan prioritas bantuan secara jelas:** Sistem mengurutkan kebutuhan bantuan warga berdasarkan kondisi dan kebutuhan fungsional yang belum terpenuhi, lengkap dengan alasan dan catatan perubahan jika koordinator melakukan penyesuaian.
- **Rute jalur evakuasi ke posko terdekat:** Warga dan relawan bisa melihat rute koridor menuju posko. Jika ada jalan yang tertutup, relawan dapat melaporkannya dari lapangan. Setelah diverifikasi oleh koordinator, rute di aplikasi otomatis diperbarui ke jalur alternatif atau secara jujur menampilkan bahwa rute belum tersedia jika semua jalur tertutup. *(Pada tahap rilis saat ini, peta rute koridor masih memakai data simulasi bertanda `SIMULASI`.)*
- **Pencatatan posko dan keberadaan warga:** Membedakan laporan mandiri warga dari pengecekan langsung oleh petugas posko, sehingga satu warga tidak tercatat aktif di dua posko sekaligus.
- **Tetap berjalan tanpa internet (Offline + Estafet QR Code):** Saat sinyal seluler mati, semua catatan tersimpan aman di memori ponsel dan tidak hilang meskipun aplikasi ditutup. Relawan di posko tanpa sinyal dapat menampilkan data catatannya sebagai **QR Code** agar dipindai ponsel relawan lain yang bergerak menuju area bersinyal.

### 3. Sesudah Kejadian (Pemulihan)

Ketika masa tanggap darurat mereda, pekerjaan di lapangan belum selesai. JAGA memastikan proses pemulihan tetap tertib:

- **Peralihan fase sesuai arahan berwenang:** Status operasi hanya berpindah ke fase pemulihan berdasarkan keputusan pihak berwenang, bukan otomatis berubah hanya karena status gunung api turun.
- **Bantuan yang belum selesai tidak hilang:** Permintaan bantuan warga yang belum tertangani saat evakuasi otomatis terbawa ke daftar tindak lanjut di fase pemulihan.
- **Kepulangan warga dicatat terpisah dari tuntasnya pemulihan:** Warga yang sudah pulang ke rumah tetap tercatat terpisah dari status penyelesaian bantuan atau evaluasi kerusakan, ditambah fitur pratinjau dan ekspor laporan desa/RT.

---

## Sistem Snapshot & Cadangan Offline MAGMA (`LIVE`, `DATA ARSIP`, `DATA DEMO`)

Agar aplikasi tetap bisa digunakan di lapangan maupun saat pengujian ketika layanan eksternal MAGMA sulit dijangkau, timeout, dibatasi jaringan, atau ponsel sedang mode pesawat, JAGA memakai tiga mode sumber data yang selalu diberi penanda jelas di layar:

- **LIVE (`MAGMA`):** Data terbaru diambil langsung dari MAGMA melalui server backend JAGA dan waktu pengambilannya dicatat otomatis. Setiap respons yang valid disimpan sebagai snapshot arsip dan tidak pernah ditimpa oleh respons kosong atau error.
- **DATA ARSIP (`archive`):** Saat koneksi ke MAGMA atau server sedang terganggu setelah sebelumnya pernah berhasil sinkron, sistem menampilkan data snapshot terakhir yang valid beserta jam pengambilan arsip dan peringatan bahwa data bukan kondisi real-time.
- **DATA DEMO (`demo`):** Jika belum ada arsip tersimpan sama sekali (misalnya baru pertama kali memasang aplikasi tanpa internet), aplikasi memuat data contoh resmi dari dokumentasi MAGMA dengan label **`DATA DEMO`** dan peringatan jelas bahwa informasi tersebut hanya contoh demonstrasi, bukan kondisi bencana aktual.

Selain katalog dan laporan aktivitas gunung api (VAR), aplikasi juga mendukung tampilan **Gempa Bumi**, **Potensi Tsunami**, dan **Gerakan Tanah (Longsor)** dari skema MAGMA dengan fitur pencarian dan penanda mode data yang sama.

---

## Siapa Saja yang Bisa Menggunakan?

- **Publik / Tamu (Tanpa Login):** Melihat status gunung api, laporan MAGMA Indonesia (PVMBG), info gempa bumi, potensi tsunami, dan gerakan tanah (longsor), peta posko, rute evakuasi publik, dan panduan resmi, tetap dapat diakses offline lewat snapshot arsip maupun data demo.
- **Warga:** Mengonfirmasi penerimaan arahan untuk keluarganya, melaporkan keberadaan mandiri, memperbarui kebutuhan khusus keluarga, dan mengirim permintaan bantuan.
- **Relawan:** Melihat tugas di wilayah tugasnya, mencatat kedatangan warga di posko, melaporkan jalan tertutup, memindahkan data offline lewat QR Code, dan menyalin catatan kertas ke sistem.
- **Koordinator RT:** Mengelola daftar warga di RT miliknya, memverifikasi kebutuhan warga, dan memeriksa catatan yang bentrok.
- **Koordinator Desa:** Membuka siklus informasi dan operasi evakuasi, memverifikasi laporan penutupan jalan, mengatur hak akses relawan, mengelola transisi ke fase pemulihan, dan mengunduh rekap laporan.

---

## Penjelasan Teknis Singkat

Di balik tampilan yang sederhana untuk warga, JAGA dibangun dengan arsitektur berikut:

- **Aplikasi Mobile (`apps/mobile`):** Dibangun menggunakan **Flutter** dan **Dart** dengan penyimpanan lokal **SQLite (`drift`)** agar semua aksi lapangan masuk ke antrean *outbox* secara atomik saat offline. Setiap paket data offline (`JAGA2`) disusun dengan kanonikalisasi RFC 8785 (JCS) dan ditandatangani di perangkat memakai **Ed25519** yang terikat pada *lease* berbatas waktu, lalu disinkronkan melalui **REST + Server-Sent Events (SSE)** saat foreground atau lewat **QR Relay**. Peta menggunakan **`flutter_map`** dan perhitungan rute koridor memakai algoritma **Dijkstra** bertingkat (`<= 500 m`, fallback `<= 800 m`, atau `NO_ROUTE`).
- **Backend API (`services/backend`):** Dibangun menggunakan **Rust (`axum`, `sqlx`)** dan **PostgreSQL 16** dengan pemisahan hak akses database (`jaga_migrator` untuk skema dan `jaga_runtime` untuk operasi harian), pemrosesan event idempoten (*exact-once*) tanpa menimpa data diam-diam, serta antrean `review_cases` jika ada data bentrok dari dua posko.
- **Integrasi MAGMA Indonesia (PVMBG) & Snapshot Manager:** Koneksi ke `https://vsi.esdm.go.id/data` berjalan **100% di sisi server** (kredensial tidak pernah masuk ke aplikasi Android maupun repositori Git). Token login dienkripsi dengan **ChaCha20-Poly1305 AEAD** di database, dilindungi pembatas kuota atomik (**maks. 1 login/jam**, **60 req/menit**, **5.000 req/hari**), menyimpan snapshot valid di `upstream_cache` maupun penyimpanan lokal mobile, menangani error timeout/401/403/429 tanpa merusak arsip yang sudah ada, serta menampilkan status data (`live`, `archive`, atau `demo`) secara jujur ke pengguna.
- **Keamanan & Pengujian:** Container Docker multi-stage non-root (`read_only` rootfs), reverse proxy TLS (Caddy/Nginx), serta pipeline GitHub Actions (`cargo fmt`, `cargo clippy`, `cargo audit`, `cargo deny`, 79+ integration test backend, pengujian Flutter, dan verifikasi `pg_dump`/`pg_restore`).

---

## Cara Menjalankan Proyek (Untuk Pengembang)

### Prasyarat
- Docker dan Docker Compose
- Rust toolchain stabil (`rustc` dan `cargo`)
- Flutter SDK (`>= 3.10`) dan Android SDK / Android Emulator

### 1. Menjalankan Database & Backend (Mode Latihan / Fixture)

```bash
# 1. Clone repository
git clone https://github.com/Elnathz/JagaMobileApp.git
cd JagaMobileApp

# 2. Salin konfigurasi contoh (bawaan: MAGMA_MODE=fixture, aman tanpa kredensial live)
cp .env.example .env

# 3. Jalankan PostgreSQL 16 lokal
docker compose -p jaga-dev up -d db

# 4. Jalankan migrasi & isi data simulasi deterministik
cd services/backend
cargo run --locked --bin seed

# 5. Jalankan server API (default http://127.0.0.1:18081)
cargo run --locked --bin jaga_backend
```

Cek kesiapan server lewat `curl -fsS http://127.0.0.1:18081/health` dan `curl -fsS http://127.0.0.1:18081/ready`. Untuk menghubungkan ke API MAGMA secara langsung (`MAGMA_MODE=live`), lengkapi `MAGMA_APP_ID`, `MAGMA_SECRET_KEY`, `MAGMA_LIVE_MAPPING_VERIFIED=true`, `LEASE_SIGNING_KEY_ID`, dan `LEASE_SIGNING_KEY_HEX` di file `.env` lokal sesuai [docs/MAGMA_MAPPING.md](docs/MAGMA_MAPPING.md).

### 2. Menjalankan Aplikasi Android (Flutter)

```bash
cd apps/mobile
flutter pub get

# Jalankan di Android Emulator (10.0.2.2 mengarah ke localhost komputer induk)
flutter run --dart-define=API_URL=http://10.0.2.2:18081

# Build APK rilis (build release wajib memakai https://)
flutter build apk --release --dart-define=API_URL=https://<domain-server-jaga>
```

Jika `--dart-define=API_URL` tidak diisi, aplikasi berjalan dalam mode pratinjau lokal (`FakeJagaRepository`, berlabel `SIMULASI`).

### 3. Akun Percobaan (`seed`)

Perintah `seed` membuat akun percobaan berikut dengan kata sandi awal **`JagaDemo2026!Simulasi`**:

| Peran | Username | Wilayah | Kegunaan Uji |
|---|---|---|---|
| **Publik / Tamu** | *(Tanpa Login)* | Data publik | Katalog gunung api, laporan VAR, peta posko, rute koridor, panduan resmi. |
| **Koordinator Desa** | `koordinator_demo` | Seluruh Komunitas (`RT 01` & `RT 03`) | Pantau siklus `7/12` KK, operasi `16` target, verifikasi jalan tutup, selesaikan review case, fase pemulihan, ekspor CSV. |
| **Koordinator RT** | `rt01_first_login_demo` | Khusus `RT 01` | Alur wajib ganti kata sandi saat login pertama dan pembatasan akses antar-RT. |
| **Relawan** | `relawan_demo` | `RT 01` | Check-in offline, ketahanan SQLite saat aplikasi ditutup paksa, QR relay `JAGA2`, lapor jalan tutup, salin formulir kertas. |
| **Warga** | `warga_demo` | Keluarga sendiri (`RT 01`) | Konfirmasi penerimaan info KK, laporan keberadaan mandiri, kebutuhan khusus keluarga, permintaan bantuan. |

---

## Struktur Folder & Dokumentasi Lengkap

```text
JagaMobileApp/
├── apps/mobile/          # Aplikasi Flutter Android (UI, Drift SQLite, JAGA2 crypto, SSE client)
├── services/backend/     # Server Rust (Axum, SQLx migrations, MAGMA adapter, 79+ integration tests)
├── contracts/            # Kontrak API OpenAPI (contracts/openapi.yaml)
├── infra/                # Konfigurasi Docker produksi/edge, role DB, template env & Caddy/Nginx TLS
├── scripts/              # Script preflight VPS, deploy/rollback, dan backup_restore_verify.sh
├── fixtures/             # Vektor uji golden JAGA2 & data simulasi deterministik
└── docs/                 # Dokumentasi produk, arsitektur, keamanan, dan pengujian
```

- **Produk & Alur:** [docs/PRD.md](docs/PRD.md) · [docs/TDD.md](docs/TDD.md) · [docs/FLOWCHART.md](docs/FLOWCHART.md) · [docs/ROUTING_LIFECYCLE_CONTRACT.md](docs/ROUTING_LIFECYCLE_CONTRACT.md)
- **Integrasi MAGMA & API:** [docs/MAGMA_MAPPING.md](docs/MAGMA_MAPPING.md) · [contracts/openapi.yaml](contracts/openapi.yaml)
- **Deployment & Keamanan:** [docs/ARCHITECTURE_DEPLOYMENT.md](docs/ARCHITECTURE_DEPLOYMENT.md) · [docs/RELEASE_AND_ROLLBACK.md](docs/RELEASE_AND_ROLLBACK.md) · [docs/HTTPS_PROXY_RUNBOOK.md](docs/HTTPS_PROXY_RUNBOOK.md) · [docs/VPS_PREFLIGHT.md](docs/VPS_PREFLIGHT.md)
- **Pengujian & Kepatuhan:** [docs/TEST_PLAN.md](docs/TEST_PLAN.md) · [docs/LICENSES.md](docs/LICENSES.md) · [docs/AI_USAGE.md](docs/AI_USAGE.md) · [docs/RULEBOOK.md](docs/RULEBOOK.md)
