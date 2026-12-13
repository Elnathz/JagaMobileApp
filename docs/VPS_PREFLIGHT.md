# Preflight VPS fixture JAGA

WBS `1.13` dan `4.03.1`. Target awal `jaga-fixture` di `/opt/jaga`, diakses melalui SSH tunnel. `jaga-prod` dicadangkan untuk deployment live dengan database, jaringan, volume, dan persetujuan sendiri.

## Snapshot operator

Operator melaporkan kondisi berikut pada 13 Desember 2026. Snapshot belum mengukur kapasitas pada jam sibuk atau kesiapan produksi.

| Komponen | Temuan operator |
|---|---|
| Host | `Pulih-Production`, `x86_64`, 2 vCPU Intel Xeon E5-2680 v4 |
| Memori | 3,8 GiB total, 2,9 GiB tersedia, swap nonaktif |
| Filesystem | 28 GiB total, 15 GiB tersedia, penggunaan inode 18% |
| Docker | Engine 29.10.1, Compose 5.8.1 |
| Pulih | Lima container, total pemakaian memori 603,84 MiB |
| Port | Publik 22, 80, dan 443. Port 18081 tersedia saat snapshot |
| Proxy | `pulih-caddy-1` terhubung ke `pulih_edge` (bridge, `internal=false`) dan `pulih_pulih_internal` |
| Caddy | `/opt/pulih/infra/caddy/Caddyfile` mengimpor `/etc/caddy/sites/*.caddy`. Direktori modular host `/opt/pulih/infra/caddy/sites/` |
| PostgreSQL Pulih | Layanan lokal tidak terdeteksi. Topologi dan kredensial belum diketahui |
| Operator | User `deploy` dapat menjalankan Docker dan tidak memiliki akses `sudo` |

## Pemeriksaan SSH pada 13 Desember 2026

Pemeriksaan baca-saja dilakukan melalui user `deploy` pada host yang disetujui operator. Host mengembalikan nama `Pulih-Production` dan arsitektur `x86_64`.

| Pemeriksaan aktual | Hasil |
|---|---|
| RAM tersedia | 2.890 MiB dari 3.910 MiB |
| Disk tersedia | 15.707.236 KiB pada filesystem checkout dan data Docker |
| Inode tersedia | 2.984.975 dari 3.637.760 |
| CPU | 1%, 3%, dan 4% pada tiga interval 10 detik |
| Pulih production dan staging | Empat container aplikasi healthy, Caddy running |
| Port fixture 18081 | Tidak ada listener saat pemeriksaan |
| Direktori `/opt/jaga` | Milik deploy, mode 0750 |
| Subdirektori infra, scripts, backups | Milik root, mode 0700. User deploy belum dapat memakainya |

Sampling ini memenuhi ambang awal saat pengukuran. Beban puncak dan kondisi setelah JAGA menyala belum diuji. Pemilik direktori, persetujuan release, image GHCR yang disetujui, dan preflight ulang perlu diverifikasi sebelum menjalankan deployment. Pemeriksaan ini tidak mengubah container atau konfigurasi Pulih.

## Pemeriksaan ulang

Pastikan operator memiliki akses `/opt/jaga`. Siapkan manifest release dan file lingkungan sesuai [runbook](./RELEASE_AND_ROLLBACK.md). Gunakan hostname persis dan daftar container serving Pulih production serta staging yang sudah disetujui.

```bash
cd /opt/jaga
read -r -p 'Hostname VPS yang disetujui: ' EXPECTED_HOST
read -r -p 'Nama container serving Pulih, dipisahkan spasi: ' PULIH_CONTAINERS
export PULIH_CONTAINERS
# Opsional, hanya endpoint HTTPS yang disetujui operator.
# export PULIH_PRODUCTION_HEALTH_URL='https://production.example.invalid/health'
# export PULIH_STAGING_HEALTH_URL='https://staging.example.invalid/health'
bash scripts/preflight.sh "$EXPECTED_HOST"
```

Skrip membaca daemon Docker lokal dan status container terpilih. Status `running` pada container tanpa healthcheck membuktikan proses hidup. Healthcheck yang tersedia wajib `healthy`. Jika URL health belum tersedia, catat batas bukti tersebut dan periksa route production dan staging secara terpisah sebelum dan sesudah deploy.

| Ambang | Pemeriksaan |
|---|---|
| RAM tersedia ≥1,5 GiB | `MemAvailable` aktual |
| Disk tersedia ≥10 GiB dan inode tersedia | Filesystem `/opt/jaga` dan direktori data Docker. Cek mount penyimpanan image Docker juga jika terpisah |
| CPU <60% | Tiga pengukuran berturut-turut, masing-masing 10 detik, dari penghitung kernel |
| Port fixture | Loopback `127.0.0.1:18081` secara default. Port aktif harus milik API fixture dengan bind yang sama |
| Isolasi | Network dan volume dengan nama proyek milik `jaga-fixture`. API fixture tidak tersambung ke `pulih_edge` |
| Release dan secret | Format digest GHCR, SHA commit penuh, dan file release/secret mode `0600` milik operator |

Jalankan pada waktu yang mewakili beban Pulih. Catat hasil sebelum dan sesudah deploy pada kanal operator tanpa isi file lingkungan atau payload. Hentikan deploy jika ambang gagal atau Pulih memburuk. Ikuti batas reserve dan pemantauan pada [runbook infrastruktur](./ARCHITECTURE_DEPLOYMENT.md).
