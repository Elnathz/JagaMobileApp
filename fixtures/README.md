# Synthetic Fixtures (JAGA v0.5)

Seluruh data di folder ini dan di `services/backend/src/bin/seed.rs` adalah **data sintetis (SIMULASI)** untuk pengembangan dan pengujian lokal:
- 1 komunitas demo (`Komunitas Contoh`), 2 RT (`RT 01`, `RT 03`), 12 rumah tangga (`RT01-001..006`, `RT03-001..006`), 24 warga sintetis.
- Posko A (`SHELTER`, kapasitas 50) & Posko B (`ASSEMBLY`, kapasitas 40).
- 1 siklus informasi terbuka (`7` acknowledgement), 1 operasi evakuasi (`16` target individu: `10` shelter, `2` assembly, `1` departed, `1` transit, `2` unknown) + `1` unlisted visitor di luar denominator, `2` kebutuhan fungsional, `3` tugas, serta 1 namespace `drill` terisolasi.
- Tidak ada NIK, KK, alamat rumah presisi, data kesehatan/diagnosis, maupun kredensial MAGMA di sini.
