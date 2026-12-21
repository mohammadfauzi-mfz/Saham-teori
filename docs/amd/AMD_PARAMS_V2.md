# AMD Accumulation — Parameter awal penelitian (skema `amd-p2`)

Status: DIBEKUKAN sebagai parameter awal penelitian (D4). Tidak dioptimasi. Tidak boleh dituning dari hasil uji yang sama atau dari data OOS.
Sidik konfigurasi (`AmdParams.fingerprint`) memuat seluruh 16 nilai di bawah dan dicatat bersama hasil riset/log.

| # | Parameter | Nilai | Asal | Arti |
|---|---|---|---|---|
| 1 | minBars | 20 | dokumen 3.2 | durasi minimum jendela range (candle TF analisis) |
| 2 | widthAtrMin | 1,5 | dokumen | lebar range minimum (x ATR14 titik-waktu sebelum jendela) |
| 3 | widthAtrMax | 6,0 | dokumen | lebar range maksimum |
| 4 | touchTolAtr | 0,15 | dokumen | toleransi menguji batas (selaras eqTolAtr SMC) |
| 5 | minTouches | 2 | dokumen | pengujian minimum per sisi untuk CONFIRMED |
| 6 | minTouchGap | 3 | dokumen | jarak minimum antar pengujian (candle) |
| 7 | closeBufAtr | 0,25 | dokumen | buffer close di luar batas |
| 8 | compression | 1,0 | dokumen | TR rata-rata jendela <= x TR rata-rata baseBars candle sebelum jendela |
| 9 | baseBars | 50 | dokumen | panjang baseline kompresi |
| 10 | edgeStabilityAtr | 0,5 | dokumen | wick maksimum yang memperluas batas selama DEVELOPING |
| 11 | eqBonusAtr | 0,5 | dokumen | jarak EQH/EQL ke batas sebagai bukti tambahan |
| 12 | sweepSlowMax | 3 | dokumen (= SmcParams.sweepSlowMax) | close di luar sampai candle ke-3 sesudah breach = range patah |
| 13 | driftMax | 0,5 | TAMBAHAN Tahap 1 | penyaring tren: net move / lebar |
| 14 | minMidCross | 2 | TAMBAHAN Tahap 1 | penyaring sideways: penyeberangan garis tengah |
| 15 | maxBars | 200 | TAMBAHAN Tahap 1 | umur maksimum range (alasan `stale`) |
| 16 | developMaxBars | 40 | TAMBAHAN revisi Tahap 1 | batas waktu DEVELOPING sampai CONFIRMED (alasan `unconfirmed`); a priori = 2 x minBars |

## Riwayat perubahan
- `amd-p1` (commit f188409): 15 parameter.
- `amd-p2`: menambah `developMaxBars` (parameter 16) untuk melepas range DEVELOPING yang tidak pernah terkonfirmasi. Tidak ada nilai lain yang berubah.

## Evaluasi masalah "DEVELOPING memblokir deteksi" (deskriptif, bukan tuning)
Metode: cermin Python dari algoritma yang sama dijalankan pada snapshot Deriv beku (XAUUSD 70.037 dan BTCUSD 105.069 candle M5 bersih; M15 = agregasi M5, hanya bucket lengkap). Nilai 40 ditetapkan sebelum pengukuran dan tidak diubah sesudahnya. Cermin Python TIDAK diverifikasi paritasnya terhadap Dart pada data nyata (Dart diuji pada fixture; paritas data nyata bisa dibuktikan di CI bila diminta).

| Seri | Mode | Range | CONFIRMED | Tidak pernah confirmed | Candle dalam range tak-confirmed | DEVELOPING terpanjang |
|---|---|---|---|---|---|---|
| XAUUSD M5 | lama | 860 | 321 | 539 | 21,8% | 131 |
| XAUUSD M5 | developMaxBars=40 | 902 | 297 | 605 | 20,8% | 41 |
| BTCUSD M5 | lama | 1.251 | 548 | 703 | 27,5% | 182 |
| BTCUSD M5 | developMaxBars=40 | 1.583 | 529 | 1.054 | 26,2% | 41 |
| XAUUSD M15 | lama = baru | 174 | 16 | 158 | 5,7% | 23 |
| BTCUSD M15 | lama | 407 | 169 | 238 | 30,5% | 182 |
| BTCUSD M15 | developMaxBars=40 | 519 | 160 | 359 | 28,1% | 41 |

Temuan: (1) ekor panjang hilang (terpanjang 131/182 menjadi 41 candle); (2) deteksi bertambah (BTC M5 +27% range) karena tracker tidak terkunci; (3) harga yang dibayar: 24 (XAU M5) dan 19 (BTC M5) range yang dulu terkonfirmasi setelah > 40 candle kini tidak terkonfirmasi (7,5% dan 3,5% dari yang lama); (4) sebagian besar candle "tak-confirmed" berasal dari range yang berakhir cepat karena breakout/gap, bukan dari blokir panjang, sehingga persentasenya hanya turun sekitar 1 poin.
Catatan: sebagian besar range yang terdeteksi tidak pernah CONFIRMED (sekitar 65-70% di M5). Itu fakta tentang parameter awal, bukan bukti bahwa deteksinya bermakna; validitas dinilai lewat H-A2 pada backtest.
