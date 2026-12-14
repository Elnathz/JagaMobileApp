# Rilis dan rollback backend JAGA

WBS `1.13`, `4.03.1`, dan `4.03.2`. Rilis awal menggunakan `jaga-fixture` pada VPS bersama Pulih. Lihat [preflight VPS](./VPS_PREFLIGHT.md) untuk temuan operator dan pemeriksaan ulang.

## Topologi dan rilis

- PostgreSQL 16 memakai network internal dan volume `jaga-fixture` tanpa port host. Limit DB `0.50` CPU dan `640m` RAM. Migrator dibatasi `0.25` CPU dan `192m` RAM.
- API dibatasi `0.50` CPU dan `384m` RAM, UID/GID `10001`, filesystem read-only, dan bind default `127.0.0.1:18081`. Runtime hanya menggunakan peran operasional dan izin baca riwayat SQLx untuk `/ready`.
- Gunakan Compose dasar, data sintetis, dan signing key yang dibuat khusus fixture. `jaga-prod` dicadangkan untuk live. Caddy, `pulih_edge`, dan MAGMA live memerlukan persetujuan terpisah.
- Bangun dan uji image melalui [workflow release](../.github/workflows/backend-release.yml) di GitHub-hosted runner. Pemilik repo memasang required reviewer pada environment `jaga-release` dan menetapkan variabel `JAGA_RELEASE_GATE_CONFIGURED=true`. Saat workflow belum terdaftar di default branch, operator rilis dapat memublikasikan lightweight tag `jaga-fixture-*` pada commit terbaru `deployment` yang telah disetujui. Setelah workflow terdaftar, manual dispatch menerima commit `deployment` atau `main` dan input `release_sha` yang cocok. Workflow menguji dan memublikasikan image ke GHCR tanpa deploy otomatis. Ambil SHA penuh, digest, dan bukti dari run yang disetujui.

Audit memakai `cargo audit` dan `cargo deny --locked check`. Pengecualian RustSec yang didokumentasikan di workflow perlu diperiksa setiap rilis. Pengecualian saat ini mencakup `RUSTSEC-2026-0620` pada `curve25519-dalek` serta `RUSTSEC-2026-0459` dan `RUSTSEC-2023-0071` pada dependensi driver SQLx di luar PostgreSQL.

## Otomatisasi fixture dari main

Push ke `main` tetap menguji dan membangun image. Selama variabel repository `JAGA_FIXTURE_AUTO_ENABLED` belum bernilai `true`, GitHub Actions melewati publish otomatis dan deploy VPS. Jalur `workflow_dispatch` tetap memakai environment `jaga-release` untuk publish manual. Atur variabel repository itu hanya setelah prasyarat di bawah terpenuhi dan bootstrap VPS lulus.

Pada VPS publik saat ini, API dan web JAGA memakai alias khusus yang dipasang lewat `docker network connect`. Sebelum mengaktifkan deploy otomatis, pastikan pembuatan ulang container tidak mendaftarkan nama `api` atau `web` di `pulih_edge`, karena kedua nama itu digunakan Pulih.

Workflow `backend-release` dapat menerbitkan image setelah push ke `main` dan meminta deploy fixture lewat SSH. Otomatisasi ini tidak aktif sampai environment `jaga-fixture-auto`, akses GHCR, host key, dan kunci SSH khusus dikonfigurasi dan diuji. Environment itu memerlukan variabel `JAGA_RELEASE_GATE_CONFIGURED=true`, `JAGA_VPS_HOST`, `JAGA_VPS_USER`, serta secret `JAGA_VPS_SSH_KEY` dan `JAGA_VPS_KNOWN_HOSTS`. Batasi environment ke `main`. Pastikan repository punya akses tulis package GHCR. Jangan menggunakan token pribadi sebagai secret workflow.

Gunakan key Ed25519 terpisah dengan `restrict,command="/bin/bash /opt/jaga/scripts/ssh_release.sh"` pada entri `authorized_keys`. Verifikasi fingerprint host melalui kanal tepercaya sebelum mengisi known hosts. Jangan memberikan shell, forwarding, atau PTY pada key ini. Akun host yang memiliki akses Docker tetap berisiko setara root; pembatasan key tidak mengurangi hak akun operator itu sendiri. Key hanya boleh diaktifkan setelah pengujian fixture dan review keamanan.

Buat `infra/env/automation-host` berisi satu hostname yang disetujui dan `infra/env/automation-pulih` berisi satu baris nama container serving Pulih yang disetujui. Kedua file harus milik operator dan mode `0600`. Entrypoint hanya menerima SHA head `main` dan digest GHCR yang valid, menahan lock deploy, menolak checkout tidak bersih atau non-descendant, dan menjalankan deploy fixture yang sama. Periksa hasil workflow dan `infra/env/.jaga-state/releases.log` sesudahnya. Jika checkout atau migrasi gagal, jangan ulangi secara buta; periksa manifest, skema, dan status fixture terlebih dahulu.

Jika exposure HTTPS fixture sudah diaktifkan secara terpisah, operator juga menyiapkan `infra/env/automation-https-exposure` miliknya dengan mode `0600` dan isi `1`. Tanpa file ini otomatisasi tetap memakai preflight fixture privat dan menolak API yang sudah tersambung ke `pulih_edge`. File yang salah atau tidak privat menghentikan deploy. IP Caddy tetap diperiksa ulang oleh preflight; file ini tidak mengaktifkan exposure atau mengubah Caddy dengan sendirinya.

Bootstrap wajib sebelum memasang key: rilis manual commit `main` yang sudah memuat perbaikan preflight container tanpa healthcheck dan skrip otomatisasi ini. Pastikan checkout, manifest, dan image pada host cocok, lalu jalankan preflight dan smoke. Checkout lama PR #41 belum memiliki perbaikan tersebut dan tidak dapat dipakai sebagai titik awal otomatisasi. Jangan memasang key atau mengaktifkan workflow sebelum bootstrap ini lolos.

Release `deployment` ke `main` harus mempertahankan ancestry melalui merge commit biasa. Entrypoint memperdalam riwayat maksimum 200 commit; riwayat yang lebih dangkal atau release squash/rebase dapat menyebabkan penolakan aman. Jika ancestry tidak dapat dibuktikan, operator memeriksa riwayat dan menjalankan prosedur manual yang direview; jangan memaksa checkout atau menonaktifkan pemeriksaan.

Otomatisasi live belum tersedia dan tetap terkunci. Jangan memakai database fixture atau jaringan Pulih untuk live. Siapkan lingkungan, secret, backup, HTTPS, dan gate live terpisah sebelum merancang aktivasi live.

## File lingkungan

File aktual mode `0600`, milik operator, dan disimpan hanya pada host deploy. Git menyimpan template.

| File | Variabel | Pengguna |
|---|---|---|
| `infra/env/release.env` | `JAGA_IMAGE_REF`, `JAGA_RELEASE_SHA`, `JAGA_HOST_PORT` opsional | Compose dan skrip rilis |
| `infra/env/db.env` | `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` | Bootstrap, provisioning, backup |
| `infra/env/migrate.env` | `MIGRATION_DATABASE_URL`, `DEMO_SEED_PASSWORD`, `LEASE_SIGNING_KEY_ID`, `LEASE_SIGNING_KEY_HEX` | DDL dan seed |
| `infra/env/api.env` | `DATABASE_URL`, `LEASE_SIGNING_KEY_ID`, `LEASE_SIGNING_KEY_HEX` | API runtime |

Pemilik host menyediakan `/opt/jaga` untuk operator `deploy`. Checkout commit rilis dan siapkan akses pull GHCR bila package privat. Jalankan blok berikut sekali untuk fixture baru. `noclobber` mencegah penimpaan file. Untuk upgrade, perbarui manifest release operator setelah memperoleh SHA dan digest baru. Pertahankan kredensial database, material signing, dan port fixture yang sudah dipakai. Pilih port saat instalasi pertama. Untuk upgrade aplikasi, checkout SHA rilis baru dengan file Git bersih sebelum menjalankan preflight.

```bash
cd /opt/jaga
(
    set +x
    set -euo pipefail
    set -o noclobber
    umask 077
    mkdir -p infra/env
    read -r -p 'SHA commit release penuh: ' release_sha
    read -r -p 'Digest image SHA-256 (64 hex tanpa prefix): ' image_digest
    [[ "$release_sha" =~ ^([a-f0-9]{40}|[a-f0-9]{64})$ ]]
    [[ "$image_digest" =~ ^[a-f0-9]{64}$ ]]
    [[ "$(git rev-parse HEAD)" == "$release_sha" ]]
    db_password="$(openssl rand -hex 32)"
    migrator_password="$(openssl rand -hex 32)"
    runtime_password="$(openssl rand -hex 32)"
    demo_password="$(openssl rand -hex 32)"
    signing_key="$(openssl rand -hex 32)"
    signing_id="$(cat /proc/sys/kernel/random/uuid)"

    printf 'JAGA_IMAGE_REF=ghcr.io/elnathz/jagamobileapp-backend@sha256:%s\nJAGA_RELEASE_SHA=%s\nJAGA_HOST_PORT=18081\n' \
        "$image_digest" "$release_sha" > infra/env/release.env
    printf 'POSTGRES_USER=jaga_admin\nPOSTGRES_PASSWORD=%s\nPOSTGRES_DB=jaga_fixture\n' \
        "$db_password" > infra/env/db.env
    printf 'MIGRATION_DATABASE_URL=postgres://jaga_migrator:%s@db:5432/jaga_fixture\nDEMO_SEED_PASSWORD=%s\nLEASE_SIGNING_KEY_ID=%s\nLEASE_SIGNING_KEY_HEX=%s\n' \
        "$migrator_password" "$demo_password" "$signing_id" "$signing_key" > infra/env/migrate.env
    printf 'DATABASE_URL=postgres://jaga_runtime:%s@db:5432/jaga_fixture\nLEASE_SIGNING_KEY_ID=%s\nLEASE_SIGNING_KEY_HEX=%s\n' \
        "$runtime_password" "$signing_id" "$signing_key" > infra/env/api.env
)
```

## Deploy fixture privat

Siapkan `EXPECTED_HOST` dan `PULIH_CONTAINERS` sesuai [preflight](./VPS_PREFLIGHT.md). Jalankan dari `/opt/jaga` pada VPS terotorisasi.

```bash
bash scripts/preflight.sh "$EXPECTED_HOST"
bash scripts/deploy.sh "$EXPECTED_HOST"
```

Deploy mengulang preflight dalam lock, menarik image, dan mencocokkan label revisi OCI dengan SHA release. Setelah API lama berhenti, Compose menyiapkan database khusus JAGA. Deploy membackup volume yang sudah ada, menyediakan peran, menjalankan migrasi, menyiapkan seed saat inisialisasi, dan memverifikasi izin sebelum menghidupkan API. Smoke memeriksa `/health`, `/ready` mode fixture, dan isi katalog gunung. Deploy membandingkan status serving, healthcheck, restart count Pulih, dan hasil URL health jika diisi. Setelah sukses, SHA dan digest dicatat pada `infra/env/.jaga-state/releases.log`.

Upgrade aplikasi menyimpan container PostgreSQL yang ada. Jika digest PostgreSQL atau konfigurasinya berubah, preflight menghentikan rilis. Iqbal perlu menjadwalkan upgrade PostgreSQL terpisah setelah backup dan verifikasi restore.

Jika langkah gagal setelah API mulai, skrip mencoba menghentikan API fixture. Volume tetap tersedia untuk diagnosis. Untuk mengakses API dari workstation, gunakan host SSH terotorisasi.

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18081:127.0.0.1:18081 deploy@AUTHORIZED_SSH_HOST
```

Gunakan port sesuai manifest jika operator mengubah default. Koordinasikan base URL Flutter dan jalur privat perangkat dengan Satria. Perubahan Caddy menunggu persetujuan exposure, validasi DNS/HTTPS, backup dan validasi config, serta hasil pemeriksaan Pulih production dan staging.

## Backup dan verifikasi restore

Dump upgrade tersimpan di `infra/env/.jaga-state/pre-deploy-*.dump` dengan mode `0600`. Catat ukuran, waktu UTC, dan SHA rilis sebelumnya di kanal operator. Gunakan retensi 7–14 hari dan simpan salinan terenkripsi off-host pada lokasi yang disetujui.

Pemeriksaan daftar isi membuktikan arsip dapat dibaca. Pengujian restore membutuhkan database terpisah. [Skrip verifikasi](../scripts/backup_restore_verify.sh) membandingkan versi, checksum, status migrasi, daftar tabel publik, dan jumlah baris tiap tabel. Skrip menghapus dump sementara setelah tes.

Untuk mengulang verifikasi pada instance fixture terisolasi dari pengguna, hentikan write selama snapshot. Perintah ini membuat dan membersihkan satu database sementara di PostgreSQL fixture.

```bash
docker compose --project-name jaga-fixture --env-file infra/env/release.env \
  -f infra/docker-compose.prod.yml exec -T db bash -c '
    export DATABASE_URL="postgresql:///${POSTGRES_DB}?user=${POSTGRES_USER}&host=/var/run/postgresql"
    export PGPASSWORD="$POSTGRES_PASSWORD"
    exec bash -s
  ' < scripts/backup_restore_verify.sh
```

## Rollback API

Iqbal memeriksa apakah image sebelumnya kompatibel dengan skema dan data pascamigrasi. Buktikan pada salinan fixture terisolasi sebelum memberi flag `--schema-compatible`. `/ready` mencocokkan versi migrasi wajib dan checksum tertanam. Uji kompatibilitas data tetap diperlukan.

- Jika upgrade gagal sebelum tercatat sukses, pilih `current` untuk rilis terakhir yang lolos.
- Jika upgrade sudah tercatat sukses, pilih `previous` untuk rilis sukses sebelumnya. Cocokkan SHA dan digest file yang dipilih.
- Pada deploy pertama tanpa rilis sukses sebelumnya, lakukan perbaikan forward dengan volume fixture yang sama.

```bash
bash scripts/rollback.sh "$EXPECTED_HOST" current --schema-compatible
# Untuk membatalkan upgrade yang sudah tercatat sukses, pakai previous.
```

Rollback menarik image immutable dan membuat ulang API fixture saja. Migrasi tidak dijalankan. Setelah smoke dan pengecekan Pulih lulus, manifest menunjuk digest rollback.

Jika skema tidak kompatibel, hentikan API fixture dan gunakan recovery migration yang sudah direview. Database yang pernah menerapkan `0010_paper_transcriptions` memerlukan rencana upgrade tersendiri karena `0010` kini berisi migrasi lain. Jangan mengubah checksum SQLx secara manual atau menghapus volume.

Jika perlu restore, hentikan write, ambil backup insiden, dan catat potensi write yang belum tercakup serta waktu pemulihan aktual. Pulihkan ke database terpisah, lalu verifikasi migrasi, owner, grant, tabel, jumlah baris, dan smoke sebelum cutover dengan persetujuan operator. Jangan gunakan `pg_restore --clean` terhadap database aktif atau perintah Docker prune dan `docker compose down -v` pada VPS bersama.

## Bukti penerimaan

| WBS | Bukti yang diperlukan |
|---|---|
| `1.13` | Preflight pada VPS terotorisasi, sampling CPU, headroom dan baseline Pulih |
| `4.03.1` | SHA, digest GHCR, run CI, hasil migrasi/role, smoke fixture, Pulih sebelum/sesudah |
| `4.03.2` | Dump yang bisa dipulihkan, hasil restore terisolasi, dan rollback image kompatibel |

Snapshot operator sudah tercatat. Status selesai menunggu bukti aktual dan review non-author. MAGMA live, exposure publik, dan kapasitas produksi memerlukan verifikasi serta persetujuan terpisah.
