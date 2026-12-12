# Trigger-file H3 (JANGAN dibuat tanpa persetujuan tertulis pengguna)

Workflow `h3_count.yml` dan `h3_freeze.yml` HANYA terpicu oleh push berkas `H3_COUNT.trigger` / `H3_FREEZE.trigger` di folder ini.
Perubahan skrip tidak memicu pengambilan data. Isi berkas:

```
APPROVED_BY_USER=yes
E=2027-05-31T00:00:00Z
```

`E` harus salah satu titik pengecekan (minggu 24/28/32/36/40 sejak T0 = 2026-12-14 00:00 UTC).
