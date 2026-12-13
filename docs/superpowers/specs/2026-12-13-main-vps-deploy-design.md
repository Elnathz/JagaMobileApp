# Deployment otomatis dari main

Push ke `main` menjalankan verifikasi backend dan menerbitkan image immutable. Setelah verifikasi berhasil, GitHub Actions meminta VPS menjalankan rilis fixture melalui SSH dengan kunci khusus dan forced command. VPS memeriksa SHA `main`, digest image, checkout, kapasitas, status Pulih, migrasi, dan smoke test. Deployment harus serial dan berhenti saat pemeriksaan gagal.

Fixture dan live harus memakai environment, direktori, database, volume, dan secret terpisah. Fixture dapat diaktifkan setelah akses SSH dan registry diuji. Live tetap dinonaktifkan sampai konfigurasi tersendiri, backup/restore, HTTPS, dan gate live terbukti. Tidak ada perubahan jaringan atau data Pulih.

Opsi yang dipilih: GitHub Actions mengirim permintaan melalui SSH terbatas. VPS polling tidak dipilih karena menambah proses berkala dan keterlambatan rilis. Key deploy tidak memberikan shell interaktif; host key diverifikasi dan input dibatasi. Image dikaitkan dengan SHA commit yang telah diuji, bukan tag mutable.
