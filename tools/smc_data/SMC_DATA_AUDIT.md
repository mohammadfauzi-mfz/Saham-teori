# SMC_DATA_AUDIT — Inventaris data Fase 1

Sumber: **Deriv API (bukan MT5)**; snapshot beku M5 mentah, TIDAK ditarik ulang, tidak diubah. Hasil harus dibaca sebagai data API Deriv.

Hanya M5 yang tersedia sebagai snapshot. M15/H1/H4 **tidak ada** sebagai file; (untuk Tahap 4) dapat diagregasi dari M5 candle selesai. Tidak dikerjakan pada Fase 1 ini.

## XAUUSD

- Lokasi: `tools/orb_data/m5_XAUUSD_raw.csv.gz` (snapshot beku riset ORB 4c), timeframe M5, kolom epoch,o,h,l,c (ada OHLC lengkap; volume tidak tersedia).
- Rentang: 2025-12-15 06:55 s/d 2026-12-17 09:55 UTC.
- Baris mentah: 71,403; candle valid: 70,037.
- Duplikat identik dibuang: 1,338; duplikat konflik (karantina): 1; epoch tak sejajar 300 detik (karantina): 26; OHLC tak valid: 0.
- Gap antar-candle valid (> 5 menit): 262 gap; total candle hilang ≈ 35,696; gap terbesar (menit): [3065, 3135, 3300, 3300, 4505].
- Cek silang Dart–Python (jumlah epoch mod 1e9+7): Python 243535670; Dart (log CI) identik.
- Pembagian kronologis 60/40 (dibekukan): IS = 2025-12-15 06:55 s/d 2026-07-24 13:10; OOS = 2026-07-24 13:15 s/d 2026-12-17 09:55; epoch batas 1784898900.

- Catatan: XAUUSD tutup akhir pekan dan jeda harian, sehingga banyak gap normal. Event yang horizonnya melewati gap dikeluarkan (lihat laporan event study).

## BTCUSD

- Lokasi: `tools/orb_data/m5_BTCUSD_raw.csv.gz` (snapshot beku riset ORB 4c), timeframe M5, kolom epoch,o,h,l,c (ada OHLC lengkap; volume tidak tersedia).
- Rentang: 2025-12-17 10:00 s/d 2026-12-17 09:50 UTC.
- Baris mentah: 107,075; candle valid: 105,069.
- Duplikat identik dibuang: 1,990; duplikat konflik (karantina): 1; epoch tak sejajar 300 detik (karantina): 14; OHLC tak valid: 0.
- Gap antar-candle valid (> 5 menit): 14 gap; total candle hilang ≈ 50; gap terbesar (menit): [15, 20, 30, 50, 110].
- Cek silang Dart–Python (jumlah epoch mod 1e9+7): Python 915785872; Dart (log CI) identik.
- Pembagian kronologis 60/40 (dibekukan): IS = 2025-12-17 10:00 s/d 2026-07-24 09:30; OOS = 2026-07-24 09:35 s/d 2026-12-17 09:50; epoch batas 1784885700.

- Catatan: BTCUSD 24/7; gap yang ada adalah celah data API, bukan jam pasar.
