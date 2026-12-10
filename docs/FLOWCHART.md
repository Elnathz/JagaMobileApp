# JAGA v0.6 | Application flowcharts
**Community-Based Disaster Preparedness, Response & Recovery System** · 10 Desember 2026

Baseline normatif rancangan, bukan hasil implementasi. Baca bersama PRD §18, TDD §11, DESIGN §11, ROUTING_LIFECYCLE_CONTRACT.md, WBS dan RULEBOOK. Semua skenario operasional dan graph untuk kompetisi menggunakan data SIMULASI. Mermaid dapat dirender di GitHub atau editor dengan Mermaid; preview Drive mungkin hanya menunjukkan source Markdown. Diagram memakai ID stabil agar dapat dipindahkan ke repo tanpa gambar statis. Tidak ada perpindahan tahap otomatis akibat level MAGMA.

## 1. End-to-end: sebelum, saat, sesudah bencana
```mermaid
flowchart TD
  A[Mulai JAGA] --> B[Informasi publik MAGMA dan panduan]
  B --> C{Kebutuhan pengguna}
  C -->|Sebelum| P[Preparedness: roster, kebutuhan, posko dan koridor]
  P --> P1[Latihan terisolasi dan review kesiapan]
  P1 --> Q{Arahan resmi keadaan darurat tercatat?}
  Q -->|Belum| P
  Q -->|Ya, diverifikasi petugas| R[Koordinator buka operasi dan snapshot target]
  C -->|Saat operasi| R0{Operasi sah aktif?}
  R0 -->|Tidak| P
  R0 -->|Ya| R1[Distribusi versi info dan konfirmasi household]
  R --> R1
  R1 --> R2[Pendampingan dan koridor menuju tujuan yang dipilih]
  R2 --> R3[Catat kondisi jalan, verifikasi, invalidasi rute]
  R3 --> R4[Check-in per individu, bantuan dan rekonsiliasi]
  R4 --> X{Arahan penutupan atau kepulangan sah?}
  X -->|Belum| R2
  X -->|Ya| Y[Catat checkout atau verified return sesuai bukti]
  C -->|Sesudah| Y0[Kasus pemulihan yang sudah berwenang]
  Y --> Y0
  Y0 --> Y1[Carry-over bantuan belum selesai, PIC dan tindak lanjut]
  Y1 --> Y2[Evaluasi agregat, histori dan pembelajaran]
  Y2 --> P
```
Preparedness dapat terus berjalan bersamaan dengan response/recovery. Operasi dapat CLOSED tanpa menutup kasus pemulihan. Tahap bukan role atau mode. `operational/drill` dan `fixture/live` terpisah. FR01–41.

## 2. Entry point, auth dan role routing
```mermaid
flowchart TD
  A[Splash dan Welcome] --> B{Masuk akun atau tamu?}
  B -->|Tamu| G[Beranda, Peta, Panduan publik]
  B -->|Masuk| L[Username dan password dari koordinator]
  L --> V{Online dan kredensial valid?}
  V -->|Tidak| E[Pesan error atau akses publik]
  E --> G
  V -->|Ya| F{Password sementara?}
  F -->|Ya| F1[Ganti password dahulu]
  F -->|Tidak| H[Bootstrap scoped snapshot dan lease]
  F1 --> H
  H --> S{Grant dan scope sah?}
  S -->|Tidak| G
  S -->|Ya| T{Role efektif server}
  T -->|Warga| W[Beranda, Peta, Keluarga, Profil]
  T -->|Relawan| R[Tugas, Posko sesuai grant, QR, Profil]
  T -->|Petugas posko| PO[Komponen relawan dengan grant posko]
  T -->|Koordinator RT| RT[Ringkasan RT, Warga, Operasi, Profil]
  T -->|Koordinator desa| D[Ringkasan desa, Warga, Operasi, Profil]
  W --> K{Lease dicabut atau tidak tepercaya?}
  R --> K
  PO --> K
  RT --> K
  D --> K
  K -->|Ya| X[Lock private view, pertahankan outbox terlindung]
  X --> G
  K -->|Tidak| I[Inbox dan Sync Center sesuai scope]
```
Tamu read-only; role bukan pilihan bebas. Offline lease valid hanya pada perangkat yang telah diprovision dan dipercaya. Login pertama perlu internet. FR01, FR24–31.

## 3. Alur informasi resmi MAGMA dan preparedness
```mermaid
flowchart TD
  A[Scheduler backend, bukan dari setiap klien] --> B{G01/G06 live verified?}
  B -->|Tidak| F[Fixture terpisah atau unavailable]
  B -->|Ya| C{Cache masih valid?}
  C -->|Ya| D[Gunakan cache dan provenance]
  C -->|Tidak| E{Token dan kuota mengizinkan?}
  E -->|Tidak| K[Cache stale atau unavailable]
  E -->|Ya| H[Fetch resmi, validasi schema]
  H --> I{Data valid?}
  I -->|Tidak| K
  I -->|Ya| J[Material hash, chronology dan current head]
  J --> D
  F --> L[UI sumber, waktu, freshness, SIMULASI bila fixture]
  K --> L
  D --> L
  L --> M[Review versi oleh koordinator]
  M --> N{Buka atau supersede cycle berwenang?}
  N -->|Ya| O[Snapshot household dan distribusi]
  N -->|Tidak| P[Informasi publik saja]
  O --> Q[ACK eksplisit app, WA reply, radio, phone atau visit]
  Q --> R[Gap coverage dan follow-up]
  L --> S[Panduan, roster dan posko siap, review koridor]
```
Laporan lama tidak mengganti current head. Status/rekomendasi raw, null tidak dikarang. Broadcast bukan acknowledgement. Operasi tidak otomatis dibuka. FR02–06, FR19, FR32, FR39.

## 4. Alur warga dan keluarga
```mermaid
flowchart TD
  W[Warga login scoped] --> A[Lihat info terbaru dan status tahap]
  A --> B{Informasi cycle sudah dikonfirmasi?}
  B -->|Belum| C[Konfirmasi penerimaan versi spesifik]
  C --> C1[Pending lokal atau diterima server]
  B -->|Sudah| D[Keluarga dan kebutuhan]
  C1 --> D
  D --> E{Perlu bantuan?}
  E -->|Ya| F[Ajukan bantuan anggota ber-ID dan kategori]
  F --> F1[Receipt dan follow-up terpisah]
  E -->|Tidak| G[Peta atau panduan]
  F1 --> G
  G --> H[Pilih tujuan posko atau titik kumpul]
  H --> I[Flow routing 6]
  I --> J[Laporan keberadaan mandiri jika diperlukan]
  J --> K[Petugas memverifikasi secara terpisah]
  D --> L[Recovery keluarga: kebutuhan dan histori]
  L --> M[Status kepulangan tercatat, bukan aman]
```
ACK household berbeda dari verifikasi person. Warga tidak mengesahkan sendiri kedatangan fisik. FR05/07/08/33–40.

## 5. Operasi, relawan dan posko
```mermaid
flowchart TD
  A[Koordinator desa] --> B{Referensi arahan resmi lengkap?}
  B -->|Tidak| X[Operasi tidak dibuka; review atau kertas]
  B -->|Ya| C[Open op dan freeze target snapshot]
  C --> D[Identifikasi kebutuhan, beri tugas manusia]
  D --> E[Relawan menerima tugas scoped]
  E --> F[Observasi, assisted ACK atau laporan akses]
  F --> G{Ada grant verifikasi posko?}
  G -->|Tidak| H[Laporan mandiri/observasi, bukan verified arrival]
  G -->|Ya| I[Pilih orang yang benar-benar diamati]
  I --> J[Event per individu dan expected version]
  J --> K{Koneksi tersedia?}
  K -->|Tidak| L[Outbox atau QR relay sesuai lease]
  K -->|Ya| M[Server validasi grant, mode, idempotensi]
  L --> M
  M --> N{Bukti konsisten?}
  N -->|Ya| O[Projection dan receipt committed]
  N -->|Tidak| P[Review konflik, pertahankan kedua bukti]
  P --> Q[Reviewer authorized memilih koreksi]
  Q --> O
  O --> R[Occupancy sekarang, visitor terpisah, follow-up]
  R --> S[Checkout atau transfer dengan evidence]
```
Tidak menunda bantuan karena aplikasi atau daftar. Grant site tidak otomatis melekat pada relawan. FR08–18/21–29.

## 6. Adaptive route calculation
```mermaid
flowchart TD
  A[Buka Peta, pilih tujuan yang diizinkan] --> B{Tujuan status dan akses masih layak?}
  B -->|Tidak atau unknown| N[DESTINATION_UNAVAILABLE atau REVIEW_REQUIRED]
  B -->|Ya| C{GPS sekali diizinkan dan akurat?}
  C -->|Ya| D[Usulkan node yang dapat diakses]
  C -->|Tidak| E[Pilih node awal terdaftar secara manual]
  D --> F{Akses ke node dikonfirmasi, di dalam graph?}
  E --> F
  F -->|Tidak| O[OUTSIDE_COVERAGE atau NO_ROUTE]
  F -->|Ya| H{Graph dan restriction snapshot current?}
  H -->|Tidak| Z[Last-known snapshot dengan timestamp, bukan rute current]
  H -->|Ya| I[Filter edge approved, direction, moda, restriction, freshness]
  I --> J[Dijkstra di graph lokal]
  J --> K{Path mencapai tujuan?}
  K -->|Tidak| O
  K -->|Ya| L[Return edge IDs, geometry, distance dan revision]
  L --> M{Revision masih current sebelum tampil?}
  M -->|Tidak| H
  M -->|Ya| P[Polyline dan list, sumber dan batasan]
  N --> Q[Ikuti arahan petugas; tidak memilih tujuan otomatis]
  O --> Q
  Z --> Q
```
Origin node dipilih lokal, exact GPS tidak disimpan atau dikirim. Dijkstra menghitung jalur eligible, bukan tingkat keselamatan. Tidak ada konektor GPS-ke-node fiktif. FR32–33/36/38.

## 7. Laporan akses jalan dan verifikasi
```mermaid
flowchart TD
  A[Warga atau relawan terautentikasi] --> B[Pilih ruas terdaftar atau pin untuk review]
  B --> C[Isi kategori, waktu observasi, arah/moda, catatan]
  C --> D{Online?}
  D -->|Tidak| E[Draft lokal jika storage teruji, belum terkirim]
  E --> F[Submit ulang UUID yang sama ketika online]
  D -->|Ya| F
  F --> G{Scope, mode, UUID, input valid?}
  G -->|Tidak| X[Reject dengan alasan; tidak ada efek]
  G -->|Ya| H[Observation PENDING, audit]
  H --> I{Laporan kredibel dan berpotensi berbahaya?}
  I -->|Ya| J[Caution hold sementara, bukan closure resmi]
  I -->|Tidak| K[Antrean review]
  J --> K
  K --> L{Reviewer berwenang dan version cocok?}
  L -->|Tidak| M[Conflict/forbidden, re-review]
  L -->|Ya| N{Keputusan}
  N -->|Tolak| P[REJECTED, alasan; evaluasi hold yang tersisa]
  N -->|Konfirmasi penutupan| Q[Restriction CLOSED/LIMITED]
  N -->|Konfirmasi pembukaan| R[Reopen hanya bukti baru dan authority]
  P --> S[Commit revision bila eligibility berubah]
  Q --> S
  R --> S
  S --> T[Audit dan inbox dalam transaksi]
  T --> U[SSE wake dan pull snapshot]
```
Reporter tidak otomatis menjadi reviewer. Foto opsional P1, tidak mendekati bahaya. Review due lewat berarti unknown/review, bukan jalan otomatis terbuka. FR34–35.

## 8. Invalidation, alternative dan no-route
```mermaid
flowchart TD
  A[Graph, restriction, destination revision berubah] --> B[Commit state + audit + durable inbox]
  B --> C[SSE generic wake hint]
  C --> D{Perangkat online?}
  D -->|Tidak| E[Last-known cache, not current]
  E --> F[Resume atau reconnect dan pull]
  D -->|Ya| F
  F --> G[Fetch snapshot revision]
  G --> H{Rute aktif masih eligible dan revision cocok?}
  H -->|Ya| I[Perbarui as-of, tampilkan sesuai sumber]
  H -->|Tidak| J[Tandai rute lama tidak berlaku]
  J --> K{Tujuan masih layak dan node awal dikonfirmasi?}
  K -->|Tidak| L[No route, arahan petugas]
  K -->|Ya| M[Hitung alternatif dari graph terbaru]
  M --> N{Alternatif ditemukan?}
  N -->|Ya| O[Tampilkan alternatif, user memilih, bukan auto-navigate]
  N -->|Tidak| L
```
SSE bukan sumber kebenaran, tidak menjamin background delivery. Tidak menyimpan lokasi perjalanan atau otomatis memilih posko lain. FR36–38.

## 9. Offline, sync, QR dan conflict
```mermaid
flowchart TD
  A[Aksi lapangan yang termasuk JAGA2] --> B{Lease dan scope valid?}
  B -->|Tidak| P[Paper SOP, catat original observer, reauth]
  B -->|Ya| C[Canonical body, Ed25519, UUID, atomic outbox]
  C --> D[Pending lokal, authoritative projection tidak berubah]
  D --> E{Internet?}
  E -->|Ya| H[Push signed events]
  E -->|Tidak| F[QR relay jika event/grant didukung]
  F --> G[Receiver verify dan dedup, bukan accepted]
  G --> H
  H --> I[Server verify signature, lease, scope, mode, version]
  I --> J{Receipt}
  J -->|Accepted/duplicate| K[Atomic apply receipt + pull cursor]
  J -->|Review required| L[Preserve evidence dan review]
  J -->|Rejected| M[Alasan dan koreksi, jangan retry buta]
  J -->|Retryable| N[Backoff terbatas dan idempotensi]
  N --> H
  L --> K
```
Road report dan recovery extension P0 memakai REST idempotent online; draft offline terpisah. Tidak menambahkan wire type baru ke QR/JAGA2 tanpa kontrak/schema/golden yang disepakati. FR24–31/34/37.

## 10. Recovery dan after-action review
```mermaid
flowchart TD
  A[Operasi masih berjalan atau akan ditutup] --> B{Arahan resmi kepulangan/penutupan tercatat?}
  B -->|Tidak| C[Terus tangani kebutuhan, tidak auto return]
  B -->|Ya| D[Catat keputusan dan waktu oleh petugas]
  D --> E[Checkout dan return observation terpisah]
  E --> F{Bukti return disahkan?}
  F -->|Tidak| G[Status belum terverifikasi]
  F -->|Ya| H[Verified return pada waktu tertentu]
  C --> I[Periksa bantuan belum resolved]
  G --> I
  H --> I
  I --> J{Kasus masih membutuhkan bantuan?}
  J -->|Ya| K[Carry-over linked recovery case]
  K --> L[Assign PIC dan next review]
  L --> M{Bukti penyelesaian disetujui?}
  M -->|Tidak| L
  M -->|Ya| N[RESOLVED; reopen bila bukti baru]
  J -->|Tidak| O[Summary tanpa mengubah status lain]
  N --> O
  O --> P[Evaluasi coverage, whereabouts, needs, route disruptions]
  P --> Q[Perbaikan preparedness untuk operasi berikutnya]
```
Case tidak auto-resolve ketika CLOSED; `VERIFIED_RETURNED` bukan rumah layak huni atau orang aman. FR39–41.

## 11. System architecture and transaction boundaries
```mermaid
flowchart LR
  M[MAGMA API resmi] --> A[Rust adapter cache/quota server-only]
  A --> DB[(PostgreSQL)]
  U[Flutter public and scoped UI] --> C[Riverpod repository / Dio]
  C --> API[Axum auth/scope and REST]
  API --> D[Registry, cycle, operation, sync]
  API --> R[Road reports, routing, recovery]
  R --> G[petgraph Dijkstra local approved graph]
  R --> DB
  D --> DB
  DB --> I[Commit ordered changes, audit, inbox]
  I --> SSE[SSE wake hint]
  SSE --> C
  C --> S[(Drift scoped cache, outbox, drafts)]
  S --> C
```
No separate routing container, no direct app→MAGMA credential access, no persistent origin tracking. Offline view not authoritative. Shared VPS subject to preflight and HTTPS. FR01–41.

## 12. Traceability and demo order
| Diagram | Related screen | Core acceptance |
|---|---|---|
| 1–3 | UI01–07, UI31–33, UI56 | T01–06, T42–43 |
| 4–5 | UI08–30, UI35–42, UI57 | T07–15, T23–25 |
| 6 | UI51–52 | T35–36 |
| 7 | UI53–54 | T37–39 |
| 8 | UI55 | T39–41 |
| 9 | UI06, UI16–18, UI43–49 | T16–22, T41–42 |
| 10 | UI57–60 | T43–45 |
| 11 | All | T26–34, T47 |

Demo: login/guest → preparedness → valid fixture operation → choose route 500 m → road report → verified closure → route 800 m → all blocked → no route → checkout/verified return → linked recovery case → aggregate summary. Tests and limitations must be stated, not inferred from diagram. All new development is pending at specification time.
