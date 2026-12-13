# HTTPS Remote Judge / Mobile Access Proxy Runbook (WBS 4.08)

Dokumen ini mengatur eksposur HTTPS untuk backend JAGA (`18081`) tanpa membuka port PostgreSQL (`5432`) atau endpoint backend mentah ke publik.

> **Status aktual**: Konfigurasi proxy dan runbook disiapkan untuk review; **TLS live dan cutover di VPS target masih pending eksekusi terotorisasi** (belum ada klaim TLS live verified).

---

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
3. **Jalankan Backend JAGA pada Network `pulih_edge` (koordinasi dengan `infra/docker-compose.prod.yml`):**
   ```bash
   docker compose -f infra/docker-compose.prod.yml -f infra/proxy/docker-compose.pulih-edge.yml --env-file .env.prod up -d
   ```
4. **Pasang Site Template Terpisah:** salin [jaga.caddy.example](../infra/proxy/jaga.caddy.example) ke `/opt/pulih/infra/caddy/sites/jaga.caddy` dan **ganti placeholder `jaga.example.invalid`** dengan domain yang disetujui (upstream `jaga-api:18081`, matcher SSE `@sse path /api/v1/stream` dengan `flush_interval -1`).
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
