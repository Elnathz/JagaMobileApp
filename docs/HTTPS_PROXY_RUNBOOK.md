# HTTPS Remote Judge / Mobile Access Proxy Runbook (WBS 4.08)

Dokumen ini mengatur eksposur HTTPS untuk backend JAGA (`18081`) tanpa membuka port PostgreSQL (`5432`) atau endpoint backend mentah ke publik.

> **Status aktual**: Konfigurasi proxy dan runbook disiapkan untuk review; **TLS live dan cutover di VPS target masih pending eksekusi terotorisasi** (belum ada klaim TLS live verified).

> **Gate publik:** Versi backend yang sekarang berjalan menggunakan alamat koneksi TCP sebagai identitas IP, sehingga pengguna di belakang Caddy berbagi satu batas login. Perubahan proxy tepercaya dalam branch ini memerlukan image baru yang telah lulus CI dan review sebelum API dibuka. Jangan mempercayai `X-Forwarded-For` dari klien secara langsung.

Untuk konfigurasi exposure yang sudah disetujui, operator harus mengatur `JAGA_HTTPS_EXPOSURE=1` pada setiap pemanggilan preflight, deploy, dan rollback. Nilai ini memilih override `infra/proxy/docker-compose.pulih-edge.yml` dan membaca IP Caddy pada `pulih_edge` untuk `TRUSTED_PROXY_IP`. Backend hanya menerima `X-Real-IP` dari IP tersebut; Caddy mengganti header dengan IP koneksi klien. Jika Caddy dibuat ulang dan IP-nya berubah, jalankan preflight dan redeploy API agar konfigurasinya diperbarui. Tanpa flag, preflight menolak API yang terhubung ke `pulih_edge`. Setelah start, deploy dan rollback memverifikasi bahwa API terhubung ke network tersebut dan database hanya terhubung ke network internal. Tetap verifikasi keunikan alias `jaga-api`, kondisi Pulih, dan kesehatan endpoint sebelum cutover. Port API yang diterbitkan Compose tetap dibatasi ke loopback host.

Landing page statis menggunakan `infra/proxy/docker-compose.web.yml` dan `infra/proxy/web.nginx.conf`. Konfigurasi `infra/proxy/jaga.caddy` mengarah ke `jaga-web:8080` dan `jaga-api:18081`. Deploy publik, file APK unduhan, sertifikat, dan perubahan VPS belum diverifikasi oleh perubahan ini.

Build APK pada workstation atau GitHub Actions, bukan VPS:

```bash
cd apps/mobile
flutter build apk --release --dart-define=API_BASE_URL=https://api.jaga.mulaipulih.my.id
```

Output adalah `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` dan saat ini memakai debug signing key. Setelah image backend dan HTTPS lolos gate, salin APK yang telah diverifikasi ke `/opt/jaga/downloads/jaga.apk`; cocokkan SHA-256 file sumber dan tujuan. Direktori unduhan dibaca sebagai volume read-only oleh container web. Tombol unduh hanya muncul ketika file dapat diakses. Workflow `android-apk.yml` mengunggah APK sebagai artefak pada push ke `main`; workflow ini tidak mengirimkannya ke VPS secara otomatis.

---

Compose memberi setiap container alias sesuai nama servicenya. Karena Pulih memakai `api` dan `web`, skrip deploy dan rollback menghubungkan backend lewat `docker network connect --alias jaga-api`, dan Compose landing page memakai nama service `jaga-web`. Sebelum migrasi landing page lama, jalankan service baru dan periksa health serta unduhan. Setelah service baru sehat, hentikan container lama `jaga-web-web-1` jika masih ada. Hindari `--remove-orphans` agar penghentian hanya menyasar container yang sudah diperiksa.

## 1. Fakta Preflight VPS Target (13 Des 2026)

- Host target sudah menjalankan container **`pulih-caddy-1`** yang mem-publish port `80` dan `443` pada network `pulih_edge` (`bridge`, `internal=false`) dan `pulih_pulih_internal`.
- Caddyfile existing mengimpor `/etc/caddy/sites/*.caddy` dari host path `/opt/pulih/infra/caddy/sites`.
- Nginx/Caddy systemd host tidak aktif; user deploy tidak memiliki akses `sudo`.
- Snapshot resource preflight: ~`2.9 GiB` RAM tersedia, ~`15 GiB` disk tersedia, CPU rendah (beban puncak *peak traffic* belum terverifikasi).
- Karena itu, **Opsi Utama** di VPS target adalah **menggunakan `pulih-caddy-1` yang sudah berjalan**, **bukan** menjalankan proxy kedua di `80/443` atau mengarah ke `127.0.0.1` (loopback milik container Caddy sendiri).

---

## 2. Opsi Utama (VPS Target) — Existing Containerized Caddy (`pulih-caddy-1`)

### Batasan Keamanan Wajib
- **Dilarang** membuat proxy kedua atau membuka port publik baru selain `80/443` yang sudah dipegang `pulih-caddy-1`.
- **Dilarang** menghubungkan service `db` JAGA ke `pulih_edge`; hanya container `api` (`jaga-api:18081`) yang terhubung ke `pulih_edge`.
- **Dilarang** mengubah `pulih_pulih_internal`, config site Pulih, atau me-restart/recreate stack Pulih.

### Langkah Pemasangan Aman
1. **Persetujuan DNS & Domain:** pastikan domain JAGA yang disetujui (mis. `jaga.<domain>`) sudah memiliki DNS `A`/`AAAA` record menuju IP VPS.
2. **Backup Konfigurasi Existing:**
   ```bash
   cp -a /opt/pulih/infra/caddy "/tmp/caddy-backup-$(date +%Y%m%d-%H%M%S)"
   ```
3. **Jalankan Backend JAGA pada Network `pulih_edge` setelah blocker publik dan gate rilis selesai:**
   ```bash
   JAGA_HTTPS_EXPOSURE=1 bash scripts/preflight.sh Pulih-Production
   JAGA_HTTPS_EXPOSURE=1 bash scripts/deploy.sh Pulih-Production
   ```
4. **Pasang Site Terpisah:** setelah landing page dan API tersedia, salin [jaga.caddy](../infra/proxy/jaga.caddy) ke `/opt/pulih/infra/caddy/sites/jaga.caddy`. Matcher SSE memakai `flush_interval -1`.
5. **Validasi Penuh Sebelum Reload:**
   ```bash
   docker exec pulih-caddy-1 caddy validate --config /etc/caddy/Caddyfile
   ```
6. **Graceful Reload (Tanpa Restart Stack Pulih):**
   ```bash
   docker exec pulih-caddy-1 caddy reload --config /etc/caddy/Caddyfile
   ```

---

## 3. Verifikasi Smoke (JAGA + Pulih) & Prosedur Rollback (`4.08.1` & `4.08.2`)

Jalankan pemeriksaan **sebelum dan sesudah** reload agar dipastikan layanan Pulih (prod + staging) tidak terdampak:
```bash
# 1. Verifikasi route Pulih prod & staging tetap 200/sehat sebelum & sesudah reload
curl -fsSI "https://<PULIH_PROD_DOMAIN>/"
curl -fsSI "https://<PULIH_STAGING_DOMAIN>/"

# 2. Verifikasi health, ready, dan catalog publik JAGA via HTTPS
curl -fsSI "https://${JAGA_API_DOMAIN}/health"
curl -fsS  "https://${JAGA_API_DOMAIN}/ready"
curl -fsS  "https://${JAGA_API_DOMAIN}/api/v1/public/volcanoes" | head -c 300

# 3. Verifikasi SSE `/api/v1/stream` terautentikasi (heartbeat 20s & reconnect, tanpa buffering)
curl -N --max-time 30 -H "Authorization: Bearer <ACCESS_TOKEN>" "https://${JAGA_API_DOMAIN}/api/v1/stream"

# 4. Pastikan HTTP redirect ke HTTPS dan DB tidak terekspos di pulih_edge / publik
curl -sSI "http://${JAGA_API_DOMAIN}/health" | grep -iE "301|308|location"
docker network inspect pulih_edge --format '{{range .Containers}}{{.Name}} {{end}}'
```

### Rollback Cepat (Jika Validasi / Smoke Gagal)
Hapus atau kembalikan **hanya** file site JAGA tanpa menyentuh konfigurasi Pulih, lalu validasi dan reload ulang:
```bash
rm -f /opt/pulih/infra/caddy/sites/jaga.caddy
docker exec pulih-caddy-1 caddy validate --config /etc/caddy/Caddyfile
docker exec pulih-caddy-1 caddy reload --config /etc/caddy/Caddyfile
```

---

## 4. Opsi Fallback (Untuk Host Selain VPS Target)

### Opsi B — Host Nginx (`systemd` / `/etc/nginx/sites-available`)
1. Salin [nginx-jaga.conf](../infra/proxy/nginx-jaga.conf) ke `/etc/nginx/sites-available/jaga-api.conf`, sesuaikan `server_name` serta path sertifikat TLS (`location = /api/v1/stream` sudah diset `proxy_buffering off` dan `proxy_read_timeout 3600s`).
2. Terbitkan sertifikat Let's Encrypt dan reload Nginx:
   ```bash
   sudo certbot --nginx -d <JAGA_API_DOMAIN>
   sudo nginx -t && sudo systemctl reload nginx
   ```

### Opsi C — Standalone Caddy Container (Hanya Bila Port `80/443` Kosong)
1. Pastikan image di [docker-compose.proxy.yml](../infra/proxy/docker-compose.proxy.yml) di-pin ke digest `@sha256:...` sebelum dipakai.
2. Jalankan dengan [Caddyfile](../infra/proxy/Caddyfile) (`@sse path /api/v1/stream`):
   ```bash
   JAGA_API_DOMAIN=<domain-anda> docker compose -f infra/proxy/docker-compose.proxy.yml up -d
   ```
