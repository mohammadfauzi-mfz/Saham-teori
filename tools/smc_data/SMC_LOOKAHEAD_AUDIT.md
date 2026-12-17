# SMC_LOOKAHEAD_AUDIT — Stabilitas fitur SMC terhadap perpanjangan data

Metode: mesin `lib/smc.dart` (tidak diubah) dijalankan pada snapshot kausal (700 candle terakhir, stride 1). Pada titik sampel T (setiap 300 snapshot) event yang sudah dikenal di T dibandingkan dengan snapshot prefix lebih panjang (T+12 dan T+60 candle). Event dibandingkan menurut ID/kunci (tipe, arah, waktu terbentuk).

Klasifikasi selisih: **(1) look-ahead leakage** = event di T yang memakai info setelah T (tidak dapat dideteksi langsung; indikasinya event di T yang atributnya/keberadaannya berubah tanpa sebab 2–4); **(2) rolling normalization** = ambang bergantung rata-rata/ATR jendela (FVG: kualitas/ambang; break: bodyAtr); **(3) retensi/lookback** = event hilang karena umurnya melewati batas mesin (sweep 60, FVG 400, break 600 candle); **(4) konfirmasi pivot/displacement** = event baru ≤T baru dikenali setelah candle berikut, atau status MSS berubah.

## XAUUSD

- Titik audit: 230; perbandingan prefix +12 dan +60 candle.

| Tipe | event dikenal di T (denominator) | selisih total | hilang (retensi) | hilang (bukan retensi) | atribut berubah | baru ≤T (late discovery) | % event terdampak (di luar retensi) |
|---|---|---|---|---|---|---|---|
| SWEEP | 1350 | 1689 | 1687 | 1 | 1 | 0 | 0.1% |
| BOS | 3820 | 601 | 597 | 2 | 0 | 2 | 0.1% |
| CHOCH | 3805 | 572 | 571 | 0 | 0 | 1 | 0.0% |
| MSS | 2326 | 349 | 349 | 0 | 0 | 0 | 0.0% |
| FVG | 12747 | 4435 | 2439 | 1015 | 0 | 981 | 13.3% |

Contoh (timestamp UTC, ID event):

- SWEEP hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-18 17:10, ID `SWEEP|LIQ:1766077800000:L` umur=119 candle
- SWEEP hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-18 19:50, ID `SWEEP|LIQ:1766087400000:L` umur=87 candle
- SWEEP hilang-lain: T=2026-04-30 11:20, +12 candle, terbentuk 2026-04-30 10:20, ID `SWEEP|LIQ:1777544400000:H` umur=24 candle
- SWEEP atribut-berubah: T=2026-08-04 12:35, +12 candle, terbentuk 2026-08-04 11:45, ID `SWEEP|LIQ:1785843900000:H` a0={'kind': 'fast', 'src': 'swing', 'level': 4079.07} → a1={'kind': 'fast', 'src': 'swing', 'level': 4078.99}
- BOS hilang-retensi: T=2025-12-18 21:05, +12 candle, terbentuk 2025-12-16 19:45, ID `BOS|1|1765914300` umur=616 candle
- BOS hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-16 19:45, ID `BOS|1|1765914300` umur=664 candle
- BOS hilang-lain: T=2026-04-10 02:20, +12 candle, terbentuk 2026-04-08 04:05, ID `BOS|-1|1775621100` umur=567 candle
- BOS hilang-lain: T=2026-04-21 20:20, +60 candle, terbentuk 2026-04-20 04:30, ID `BOS|-1|1776659400` umur=550 candle
- BOS baru-late: T=2026-01-26 19:55, +60 candle, terbentuk 2026-01-22 20:55, ID `BOS|-1|1769115300`
- BOS baru-late: T=2026-05-05 19:20, +60 candle, terbentuk 2026-05-01 20:50, ID `BOS|1|1777668600`
- CHOCH hilang-retensi: T=2025-12-18 21:05, +12 candle, terbentuk 2025-12-16 18:30, ID `CHOCH|1|1765909800` umur=631 candle
- CHOCH hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-16 18:30, ID `CHOCH|1|1765909800` umur=679 candle
- CHOCH baru-late: T=2026-09-18 20:00, +12 candle, terbentuk 2026-09-16 18:55, ID `CHOCH|-1|1789584900`
- MSS hilang-retensi: T=2025-12-18 21:05, +12 candle, terbentuk 2025-12-16 18:30, ID `MSS|1|1765909800` umur=631 candle
- MSS hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-16 18:30, ID `MSS|1|1765909800` umur=679 candle
- FVG hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-17 12:20, ID `FVG|1|1765974000` umur=465 candle
- FVG hilang-retensi: T=2025-12-18 21:05, +60 candle, terbentuk 2025-12-17 13:05, ID `FVG|1|1765976700` umur=456 candle
- FVG hilang-lain: T=2025-12-23 04:05, +60 candle, terbentuk 2025-12-22 16:10, ID `FVG|1|1766419800` umur=203 candle
- FVG hilang-lain: T=2025-12-24 06:05, +12 candle, terbentuk 2025-12-22 23:35, ID `FVG|-1|1766446500` umur=378 candle
- FVG baru-late: T=2025-12-18 21:05, +12 candle, terbentuk 2025-12-17 13:20, ID `FVG|1|1765977600`
- FVG baru-late: T=2025-12-18 21:05, +12 candle, terbentuk 2025-12-18 18:45, ID `FVG|-1|1766083500`

Event dengan **penemuan terlambat** pada ekstraksi stride-1 (waktu pertama diketahui > waktu konfirmasi mesin): SWEEP 10/7285 (0.1%), CHOCH 63/2584 (2.4%), FVG 2415/12219 (19.8%), BOS 58/2579 (2.2%), MSS 42/1566 (2.7%). Titik awal pengukuran event study memakai waktu pertama diketahui (bukan waktu konfirmasi), sehingga keterlambatan ini tidak menimbulkan look-ahead.

## BTCUSD

- Titik audit: 347; perbandingan prefix +12 dan +60 candle.

| Tipe | event dikenal di T (denominator) | selisih total | hilang (retensi) | hilang (bukan retensi) | atribut berubah | baru ≤T (late discovery) | % event terdampak (di luar retensi) |
|---|---|---|---|---|---|---|---|
| SWEEP | 2118 | 2499 | 2493 | 0 | 6 | 0 | 0.3% |
| BOS | 7488 | 901 | 868 | 30 | 0 | 3 | 0.4% |
| CHOCH | 7772 | 899 | 850 | 46 | 0 | 3 | 0.6% |
| MSS | 5162 | 628 | 592 | 33 | 0 | 3 | 0.7% |
| FVG | 24784 | 7618 | 3637 | 1929 | 0 | 2052 | 13.4% |

Contoh (timestamp UTC, ID event):

- SWEEP hilang-retensi: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-20 17:10, ID `SWEEP|LIQ:1766250600000:L` umur=60 candle
- SWEEP hilang-retensi: T=2025-12-20 21:10, +60 candle, terbentuk 2025-12-20 17:10, ID `SWEEP|LIQ:1766250600000:L` umur=108 candle
- SWEEP atribut-berubah: T=2025-12-25 01:10, +12 candle, terbentuk 2025-12-24 22:05, ID `SWEEP|LIQ:1766613900000:H` a0={'kind': 'slow', 'src': 'swing', 'level': 87762.182} → a1={'kind': 'fast', 'src': 'swing', 'level': 87813.459}
- SWEEP atribut-berubah: T=2025-12-25 01:10, +12 candle, terbentuk 2025-12-24 22:10, ID `SWEEP|LIQ:1766614200000:H` a0={'kind': 'fast', 'src': 'eq', 'level': 87830.696} → a1={'kind': 'fast', 'src': 'swing', 'level': 87830.696}
- BOS hilang-retensi: T=2025-12-21 22:10, +60 candle, terbentuk 2025-12-20 00:50, ID `BOS|-1|1766191800` umur=604 candle
- BOS hilang-retensi: T=2025-12-22 23:10, +60 candle, terbentuk 2025-12-21 01:30, ID `BOS|-1|1766280600` umur=608 candle
- BOS hilang-lain: T=2026-01-07 14:10, +60 candle, terbentuk 2026-01-05 20:25, ID `BOS|1|1767644700` umur=561 candle
- BOS hilang-lain: T=2026-01-25 07:10, +60 candle, terbentuk 2026-01-23 13:10, ID `BOS|1|1769173800` umur=564 candle
- BOS baru-late: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 00:40, ID `BOS|-1|1766104800`
- BOS baru-late: T=2026-05-13 17:15, +12 candle, terbentuk 2026-05-11 19:00, ID `BOS|-1|1778526000`
- CHOCH hilang-retensi: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-18 21:15, ID `CHOCH|1|1766092500` umur=587 candle
- CHOCH hilang-retensi: T=2025-12-20 21:10, +60 candle, terbentuk 2025-12-18 21:15, ID `CHOCH|1|1766092500` umur=635 candle
- CHOCH hilang-lain: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 00:40, ID `CHOCH|-1|1766104800` umur=546 candle
- CHOCH hilang-lain: T=2025-12-21 22:10, +60 candle, terbentuk 2025-12-20 04:05, ID `CHOCH|-1|1766203500` umur=565 candle
- CHOCH baru-late: T=2026-03-10 02:55, +12 candle, terbentuk 2026-03-08 04:45, ID `CHOCH|-1|1772945100`
- CHOCH baru-late: T=2026-06-28 13:20, +12 candle, terbentuk 2026-06-26 15:35, ID `CHOCH|1|1782488100`
- MSS hilang-retensi: T=2025-12-20 21:10, +60 candle, terbentuk 2025-12-19 00:40, ID `MSS|-1|1766104800` umur=594 candle
- MSS hilang-retensi: T=2025-12-20 21:10, +60 candle, terbentuk 2025-12-19 01:25, ID `MSS|-1|1766107500` umur=585 candle
- MSS hilang-lain: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 00:40, ID `MSS|-1|1766104800` umur=546 candle
- MSS hilang-lain: T=2025-12-21 22:10, +60 candle, terbentuk 2025-12-20 04:05, ID `MSS|-1|1766203500` umur=565 candle
- MSS baru-late: T=2026-03-10 02:55, +12 candle, terbentuk 2026-03-08 04:45, ID `MSS|-1|1772945100`
- MSS baru-late: T=2026-06-28 13:20, +12 candle, terbentuk 2026-06-26 15:35, ID `MSS|1|1782488100`
- FVG hilang-retensi: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 11:55, ID `FVG|-1|1766145300` umur=411 candle
- FVG hilang-retensi: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 12:05, ID `FVG|-1|1766145900` umur=409 candle
- FVG hilang-lain: T=2025-12-21 22:10, +60 candle, terbentuk 2025-12-20 21:50, ID `FVG|-1|1766267400` umur=352 candle
- FVG hilang-lain: T=2025-12-21 22:10, +60 candle, terbentuk 2025-12-21 00:40, ID `FVG|-1|1766277600` umur=318 candle
- FVG baru-late: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-19 21:45, ID `FVG|-1|1766180700`
- FVG baru-late: T=2025-12-20 21:10, +12 candle, terbentuk 2025-12-20 03:25, ID `FVG|1|1766201100`

Event dengan **penemuan terlambat** pada ekstraksi stride-1 (waktu pertama diketahui > waktu konfirmasi mesin): BOS 88/3838 (2.3%), FVG 4444/19781 (22.5%), SWEEP 28/10712 (0.3%), CHOCH 103/3990 (2.6%), MSS 73/2653 (2.8%). Titik awal pengukuran event study memakai waktu pertama diketahui (bukan waktu konfirmasi), sehingga keterlambatan ini tidak menimbulkan look-ahead.

## Kesimpulan audit

- Pengukuran event study memakai hanya snapshot kausal: tidak ada data setelah waktu event yang dimuat ke mesin. Namun, **kestabilan** fitur tidak sempurna (lihat tabel): sebagian event berubah atau hilang saat data diperpanjang. Itu adalah sifat mesin (normalisasi jendela, retensi, konfirmasi), bukan kebocoran pada pengukuran, tetapi berarti fitur yang tampak di app saat ini dapat berbeda dari yang tercatat saat itu.
- Tidak diklaim bebas look-ahead semata karena tidak ada data masa depan yang diberikan; stabilitas diuji sebagaimana di atas. Penyebab setiap selisih diklasifikasi heuristik (tanpa ablasi), jadi pemisahan kategori 2 vs 4 bersifat indikatif.
