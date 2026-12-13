# Deployment otomatis dari main Implementation Plan

> **For agentic workers:** Use the executing-plans skill. Track steps with checkboxes.

**Goal:** Deploy image fixture yang telah diuji dari main ke VPS lewat SSH terbatas, dengan live tetap terkunci.

**Architecture:** Workflow memverifikasi dan menerbitkan image berdasarkan digest; forced command di VPS memvalidasi SHA main dan menjalankan deploy fixture yang sudah ada. Rilis serial dan berhenti jika salah satu pemeriksaan gagal.

**Tech Stack:** GitHub Actions, Bash, Git, Docker Compose, SSH.

**Spec:** `docs/superpowers/specs/2026-12-13-main-vps-deploy-design.md`

## Global Constraints

- Tidak mengubah Pulih, tidak membuka database, dan tidak menyalakan mode live.
- Tidak melewati validasi kapasitas, digest, migrasi, backup, atau smoke test.
- Jangan tampilkan atau commit secret; SSH key harus khusus dan tanpa akses shell.
- Jangan mengaktifkan otomatisasi sampai diuji pada fixture dan semua akses tersedia.

## Review Focus

- Perintah SSH rusak atau berisi shell injection ditolak sebelum side effect.
- SHA yang bukan head main dan digest tidak valid ditolak.
- Run bersamaan tidak mengubah checkout atau manifest secara bersamaan.
- Gagal checkout, migrasi, atau smoke tidak dinyatakan sukses.
- Kegagalan registry atau Pulih menghentikan rilis; live tetap terkunci.

## Tasks

1. Buat tes gagal untuk parser SSH, validasi SHA/digest, dan penolakan perintah shell.
2. Implementasikan forced command fixture dengan lock, validasi main dan checkout bersih, serta panggilan preflight/deploy yang ada; jalankan tes.
3. Tambahkan workflow push main yang menjalankan CI, publish digest, lalu SSH dengan host key terverifikasi. Pastikan job live terkunci.
4. Dokumentasikan provisioning key dan izin registry, mode gagal serta rollback. Verifikasi YAML, shell, tes, dan diff; lakukan review keamanan sebelum mengaktifkan key.
