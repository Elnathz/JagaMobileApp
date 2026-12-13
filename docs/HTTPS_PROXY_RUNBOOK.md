# HTTPS Remote Judge / Mobile Access Proxy Runbook (WBS 4.08)

Dokumen ini menyediakan konfigurasi reverse proxy HTTPS untuk mengakses backend JAGA (`127.0.0.1:18081`) secara aman dari perangkat mobile / juri remote tanpa membuka port PostgreSQL (`5432`) atau port backend raw ke publik.

---

## 1. Pilihan Konfigurasi di VPS

### Opsi A — Shared VPS yang Sudah Menjalankan Nginx (Disarankan bila Pulih memakai Nginx)
1. Salin [nginx-jaga.conf](../infra/proxy/nginx-jaga.conf) ke `/etc/nginx/sites-available/jaga-api.conf` dan sesuaikan `server_name` serta path sertifikat TLS.
2. Terbitkan sertifikat Let's Encrypt sebelum mengaktifkan blok `443`:
   ```bash
   sudo certbot --nginx -d <JAGA_API_DOMAIN>
   sudo nginx -t && sudo systemctl reload nginx
   ```

### Opsi B — Standalone Caddy Container (Bila Port 80/443 Bebas)
1. Pastikan variabel `JAGA_API_DOMAIN` diset dan DNS `A` record sudah mengarah ke IP publik VPS.
2. Jalankan [docker-compose.proxy.yml](../infra/proxy/docker-compose.proxy.yml) (`0.25` CPU, `96m` RAM limit):
   ```bash
   JAGA_API_DOMAIN=<domain-anda> docker compose -f infra/proxy/docker-compose.proxy.yml up -d
   ```

---

## 2. Firewall & Larangan Eksposur DB
- Buka **hanya** port `22` (SSH), `80` (ACME/redirect), dan `443` (HTTPS):
  ```bash
  sudo ufw allow 80/tcp
  sudo ufw allow 443/tcp
  sudo ufw status
  ```
- Pastikan port `5432` (PostgreSQL) dan `18081` (backend HTTP mentah) **tidak** terbuka di `0.0.0.0` atau firewall publik.

---

## 3. Verifikasi TLS Smoke & Kesehatan Pulih (`4.08.1` & `4.08.2`)

> **Status aktual**: Telemetri live VPS Pulih dan smoke test domain HTTPS produksi masih **pending eksekusi di host VPS terotorisasi**.

Setelah proxy aktif di VPS, jalankan dan simpan output bukti berikut:
```bash
# 1. Verifikasi TLS & endpoint publik/health JAGA via HTTPS
curl -fsSI "https://${JAGA_API_DOMAIN}/health"
curl -fsS  "https://${JAGA_API_DOMAIN}/ready"
curl -fsS  "https://${JAGA_API_DOMAIN}/api/v1/public/volcanoes" | head -c 300

# 2. Pastikan HTTP redirect ke HTTPS dan DB tidak terekspos
curl -sSI "http://${JAGA_API_DOMAIN}/health" | grep -iE "301|308|location"
ss -tulpn | grep -E "5432|18081|443"

# 3. Verifikasi layanan Pulih tetap sehat & headroom resource aman
free -m
df -h
docker stats --no-stream
```
