# SAHAM TEORI — FULL METHOD STATISTICAL RANKING

Penelitian statistik seluruh metode analisis aplikasi Saham Teori pada XAUUSD dan BTCUSD (M5). Branch riset `research/full-method-ranking`. `lib/`, `main`, APK, UI, sinyal: **tidak disentuh**. Sumber data: **Deriv API** (bukan MT5), snapshot beku. Ini pengujian statistik, bukan klaim strategi.

## Bagian 1 — Ringkasan Eksekutif

**Temuan utama: tidak ada metode yang terbukti memiliki win rate lebih tinggi daripada pembanding acak dengan bukti memadai di OOS, pada XAUUSD maupun BTCUSD.** Tidak ada metode di kategori "Kinerja terbaik dengan bukti memadai" (0) maupun "Menarik tetapi masih eksploratori" (0).

- **Cakupan:** 36 metode non-zona (BB S6/S7 hanya XAUUSD) (+3 event zona dilaporkan terpisah) dari kode aplikasi; 168,200 sinyal (XAU) dan 250,065 sinyal (BTC) setelah deduplikasi rising-edge, menghasilkan 126,082 dan 188,346 trade simulasi (satu posisi per metode). Hasil IS/OOS 60/40 dibekukan; pembanding = entri acak pada setiap candle dengan arah yang sama.
- **Win rate tertinggi (OOS, sampel ≥30 trade berputusan):** XAUUSD: OB Entry Confirmed (WR OOS 54.8%, n=42, excess +4.6 pp [-10.3; +20.7], p-BH 0.89); T:Inverse Head & Shoulders (WR OOS 54.2%, n=463, excess +4.6 pp [+0.3; +9.1], p-BH 0.49); T:Double Bottom (WR OOS 52.1%, n=1168, excess +2.3 pp [-0.4; +5.3], p-BH 0.70). BTCUSD: BB S5 div AO2+breakout (WR OOS 66.7%, n=30, excess +17.0 pp [-1.6; +33.3], p-BH 0.53); BB S2 breakout (WR OOS 57.6%, n=34, excess +7.9 pp [-3.7; +22.4], p-BH 0.71); Divergence AO 3 titik (WR OOS 54.0%, n=100, excess +4.3 pp [-7.0; +15.3], p-BH 0.88). Semua selisih terhadap acak tidak signifikan setelah koreksi Benjamini-Hochberg (66 uji), dan CI95 hampir selalu mencakup 0.
- **Expectancy terbaik (OOS):** XAUUSD: OB Entry Confirmed (Exp +0.095 R, PF 1.21, n=42); T:Inverse Head & Shoulders (Exp +0.082 R, PF 1.18, n=463); T:Double Bottom (Exp +0.041 R, PF 1.09, n=1168). BTCUSD: BB S5 div AO2+breakout (Exp +0.333 R, PF 2.00, n=30); BB S2 breakout (Exp +0.158 R, PF 1.38, n=34); Divergence AO 3 titik (Exp +0.080 R, PF 1.17, n=100). Nilai ini kecil dan tidak signifikan; protokol 1R=1 ATR tanpa biaya (spread/slippage tidak dimodelkan) sehingga hasil nyata akan lebih rendah.
- **Konsistensi OOS:** Dari 66 uji OOS, 1 metode nominal lebih baik dari acak (p<0.05) dan 5 **lebih buruk** dari acak; total 6 uji ini hanya sedikit di atas yang diharapkan secara kebetulan (≈3.3 untuk dua sisi), tetapi condong ke sisi negatif. Setelah BH, 3 uji bertahan: BTC SMC BOS, BTC T:Fibonacci Retracement, BTC T:MACD; semuanya **lebih buruk** dari acak (BTCUSD). Ini tidak diperlakukan sebagai bukti prediktif terbalik: tidak ada hipotesis arah-terbalik yang ditetapkan sebelumnya dan sampelnya hanya satu tahun.
- **XAUUSD vs BTCUSD:** tidak menunjukkan pola yang sama: korelasi peringkat (Spearman) excess WR OOS antar instrumen untuk 31 metode yang diuji di keduanya = -0.17.
- **Multi-timeframe:** keselarasan arah struktur M15/H1/H4 dengan sinyal M5 **tidak** meningkatkan win rate (selisih selaras−konflik −1.2 s/d +0.5 pp, semua CI mencakup 0).
- **Volatilitas:** tidak ada rezim volatilitas dengan excess yang konsisten; (pooled) BTC rezim normal paling lemah (−1.5 pp OOS), XAU rezim tinggi sedikit negatif; selebihnya tidak berbeda dari 0.
- **Kombinasi:** tidak dijalankan karena hasil single method tidak memberi alasan (tidak ada metode yang layak dikombinasikan).
- **Tanpa bukti prediktif:** hampir semua metode (60 dari 72 kombinasi metode×instrumen, termasuk 3 yang signifikan lebih buruk dari acak) tidak menunjukkan keunggulan; 6 tidak dapat diuji (sampel OOS <30); 4 tidak stabil IS/OOS.

## Bagian 2 — Inventaris Metode

Dibaca dari kode aktual (`lib/*.dart`, 60+ berkas). Hanya metode yang menghasilkan arah BUY/SELL secara objektif dan dapat dihitung tanpa I/O diuji.

| Kelompok | Metode (lokasi) | Definisi sinyal dan parameter bawaan | BUY / SELL / netral | Diketahui | Dapat diuji? | Catatan |
|---|---|---|---|---|---|---|
| A. Teori indikator | 17 teori pada `analyze()` mode forex (`lib/theories.dart`): Dow, Elliott, Fibonacci, Candlestick, Double Bottom, Inverse H&S, Golden Cross, Ichimoku, RSI, MACD, Stochastic, Bollinger (indikator), ADX/DI, Breakout Resistance, Parabolic SAR, CCI, Ascending Triangle | Tiap teori: `ok` (bullish) dan `bear` (cermin bearish) dihitung dari candle close terakhir; swing zigzag memakai `autoSwing` seperti `signals.dart` | BUY = `ok`; SELL = `bear`; netral = keduanya false | Setelah candle close | **Ya** | Sinyal = transisi MASUK ke status (rising edge). 4 teori (Wyckoff, Volume, MFI, RS vs IHSG) dimatikan oleh aplikasi untuk forex; teori fundamental hanya saham |
| A. Verdict indikator | `verdictOf()` (`theories.dart`), dipakai `evalSignal` di `signals.dart` | BUY bila ≥60% teori hijau; SELL bila ≥60% teori teknikal bearish; selain itu NETRAL | BUY / SELL / NETRAL | Setelah candle close | **Ya** | Gerbang tambahan (konfirmasi searah, `ltfGate`, kedekatan entry) tidak diuji (butuh live/HTF jaringan) |
| B. SMC struktur | Liquidity Sweep (`Smc.liqEvents`), BOS, CHoCH, MSS (`Smc.allBreaks`) (`lib/smc.dart`) | Sesuai audit Fase 1 SMC; sweep: fast/slow, arah reversal; MSS = CHoCH + displacement | arah event; tanpa netral | Saat konfirmasi/penutupan candle | **Ya** | Sinyal = event pertama kali diketahui (snapshot kausal stride 1) |
| B. SMC setup | `Smc.setup` (OB/FVG + struktur) (`smc.dart`) | Zona OB/FVG searah tren struktur yang belum termitigasi; "harga di zona" bila `inZone` | `buy` bool | Setelah candle close | **Ya (mentah)** | Setup berstatus "SIAP" (`evaluateSetup`, skor, sesi, gerbang) **tidak dapat diuji**: butuh SharedPreferences, penarikan HTF dari jaringan, dan state |
| B. OB entry confirmed | `evalObConfirm` (`lib/ob_confirm.dart`) | Zona OB disentuh → MSS searah → candle tindak lanjut bertahan | arah OB | Candle close | **Ya** | Dievaluasi untuk OB yang masih hidup |
| B. Zona SMC | FVG, IFVG, OB (`Smc.hist`) | Zona, bukan sinyal arah aplikasi | arah zona | Saat terbentuk/inversi | **Event/reaksi** | Dilaporkan terpisah, **tidak** masuk ranking |
| B. Lain SMC | Equal High/Low (`eqLevels`), displacement, premium/discount, `ob_strength`, `ob_quality` | Level atau skor deskriptif | - | - | **Tidak** | Bukan generator sinyal arah. Displacement mandiri tidak ada (hanya metadata break) |
| C. Bollinger | `detectBb` (`lib/bollinger.dart`): S1 pantulan sideways, S2 breakout, S3 pullback mid, S4 div AO 3T + mid, S5 div AO 2T + breakout, S6 breakout Asia, S7 sweep Asia | Parameter: BB 20, 2σ; ambang datar/mengembang buatan sendiri (kode menyatakan belum teruji) | `buy` bool per setup | Candle terakhir dianggap live oleh modul; kami menyuplai prefix tertutup | **Ya** | S6/S7 hanya XAUUSD (`gold`) |
| C. Harmonic | `detectButterfly` (`lib/harmonic.dart`) | Pola Butterfly XABCD; diuji hanya yang `confirmed` | `bull` | Setelah candle konfirmasi | **Ya** | Sampel kecil |
| C. Divergence | `aoDivergence` 2/3 titik (`lib/aodiv.dart`), `rsiDivergences` regular/hidden (`lib/rsidiv.dart`) | Swing 3 candle, umur ≤25 candle | `bull` | Setelah pivot terkonfirmasi (+3 candle) | **Ya** | |
| D. Volatilitas | ATR (`Indicators`), `volRegimeAt` (`lib/confluence.dart`) | Konteks, bukan sinyal | - | - | **Sebagai konteks** | Rezim memakai tercile ATR/close dari IS (definisi riset ini, bukan `VolParams` aplikasi) |
| E. MTF | `htfTrendFor`, `mtf.dart`, `htf_bias.dart`, `htf_trend.dart` | Arah struktur TF besar | +1/-1/0 | Candle HTF close | **Ya (versi agregasi)** | Aplikasi menarik H1/H4 dari jaringan; riset memakai agregasi M5 beku dan `analyzeSmc().trend` pada candle HTF lengkap |
| Lain-lain | `confluence.dart` (mode bayangan), `keylevel.dart` (DB/CB, Fib), `zonealert`/`recommend` (zona rekomendasi), `astro.dart`, `confirm.dart`/`near.dart`/`ltfGate` (gerbang), `decision.dart`, `learner.dart`, `liqsample.dart` | Konteks, gerbang, zona, skor, atau penyimpanan | tidak ada sinyal BUY/SELL mandiri | - | **Tidak diuji** | Mode bayangan tidak dipanggil keputusan; zona rekomendasi tanpa arah sinyal mandiri |
| Backtest bawaan | `backtest.dart` (beli ≥60%, jual <35%, SL 2 ATR, TP 3 ATR) dan `smcbt.dart` | Aturan evaluasi lain | - | - | Tidak dipakai | Aturan SELL bawaan berbeda dari `verdictOf`; riset ini memakai protokol standar tunggal |

Fundamental saham, Wyckoff/Volume/MFI/RS (dimatikan untuk forex) dan seluruh modul UI/notifikasi/penyimpanan tidak relevan.

## Bagian 3 — Audit Data

Rincian per instrumen: `SMC_DATA_AUDIT.md` (riset sebelumnya; snapshot yang sama, tidak diubah).

| | XAUUSD | BTCUSD |
|---|---|---|
| Sumber | Deriv API, snapshot beku M5 mentah | idem |
| Rentang (UTC) | 2025-12-15 06:55 – 2026-12-17 09:55 | 2025-12-17 10:00 – 2026-12-17 09:50 |
| Candle valid | 70.037 (mentah 71.403) | 105.069 (mentah 107.075) |
| Karantina | dup konflik 1, tak sejajar 26, duplikat identik dibuang 1.338 | dup konflik 1, tak sejajar 14, duplikat identik 1.990 |
| Gap | 262 gap (akhir pekan/jeda pasar); tidak diisi | 14 gap kecil (≈50 candle) |
| Split IS/OOS | batas 2026-07-24 13:15 UTC (60/40 kronologis) | batas 2026-07-24 09:35 UTC |

M15/H1/H4: diagregasi dari M5 hanya bila semua sub-candle ada (candle HTF lengkap); tidak ada data baru ditarik.

## Bagian 4 — Metodologi

- **Sinyal:** dihitung dari jendela candle sampai candle tertutup k (1000 candle terakhir; SMC memakai 700, analisis internal 600), stride 1, sehingga tidak ada informasi masa depan. Sinyal bergaya status (teori, verdict) dihitung sebagai **transisi masuk** ke status; sinyal bergaya event dicatat saat pertama kali diketahui.
- **Entry:** Open candle k+1. Jika candle k+1 tidak berurutan (gap data), sinyal dibuang.
- **Protokol standar (seragam untuk semua metode; bukan strategi asli metode):** 1R = ATR14 (rata-rata TR 14 candle) pada candle k; TP +1R; SL −1R; maksimum holding 20 candle; bila TP dan SL sama-sama tersentuh dalam satu candle → SL dahulu; gap melewati level → harga open yang realistis (rugi lebih besar dari 1R atau untung lebih besar); belum tersentuh sampai candle ke-20 → keluar di close (time exit); gap data → keluar di close candle terakhir sebelum gap. **Tanpa biaya transaksi.**
- **Deduplikasi:** satu posisi per metode per instrumen; sinyal baru saat posisi terbuka dilewati. Jumlah trade = sampel yang kira-kira independen secara waktu; independensi sebenarnya dibatasi oleh minggu (blok bootstrap).
- **Win rate:** TP/(TP+SL), time exit dikeluarkan dari penyebut karena tidak mempunyai hasil menang/kalah; time exit dilaporkan terpisah (umumnya <3%) dan masuk expectancy/PF. **Akurasi arah** (terpisah): d×(Close[k+h] − Open[k+1]) > 0 untuk h = 5, 10 (utama), 20.
- **Pembanding (baseline):** protokol yang sama pada SETIAP candle dengan arah yang sama (beli saja / jual saja), per periode. Baseline XAUUSD OOS: beli 48.0%, jual 51.3%; BTCUSD OOS: beli 49.3%, jual 50.1%. Excess = WR metode − baseline arah yang sama.
- **Statistik:** bootstrap blok-minggu (3.000 resample) untuk CI95 dan p dua sisi (terhadap baseline); koreksi Benjamini-Hochberg atas 66 uji OOS non-zona (keluarga terpisah untuk 3 zona); autokorelasi lag-1 hasil trade dicatat di CSV; metode dengan <30 trade berputusan di OOS diberi label "Tidak dapat diuji" (hasil ditampilkan sebagai deskriptif).
- **IS/OOS:** 60/40 kronologis per instrumen, batas dibekukan (sama dengan riset SMC Fase 1). Tidak ada parameter diubah atau dipilih; ranking utama memakai OOS.
- **Kategori:** *Kinerja terbaik dengan bukti memadai* = excess OOS>0, CI95 bawah>0, p-BH<0.10, ≥100 trade OOS, excess IS searah; *Menarik tetapi eksploratori* = excess OOS>0, p mentah<0.05, IS searah, tetapi tidak memenuhi bukti memadai; *Tidak stabil* = tanda excess IS dan OOS berbeda dengan p<0.10 di salah satunya; *Tidak dapat diuji* = <30 trade OOS; sisanya *Tidak menunjukkan keunggulan* (dengan catatan bila signifikan lebih buruk dari acak).
- **Look-ahead:** semua sinyal dihitung dari prefix (tidak ada candle masa depan). Kestabilan terhadap perpanjangan data hanya diaudit untuk event SMC (`SMC_LOOKAHEAD_AUDIT.md`: break/sweep stabil, FVG tidak stabil); detektor lain (teori, Bollinger, Butterfly, divergence) dihitung kausal tetapi **kestabilan prefix belum diaudit terpisah**. `analyze()` di aplikasi memakai seluruh data yang dimuat sehingga `autoSwing` dan indikator bergantung pada panjang jendela; riset memakai 1000 candle.

## Bagian 5 — Ranking XAUUSD (win rate OOS, protokol standar)

Urut win rate OOS; semua metode non-zona. Excess dalam poin persentase terhadap baseline arah sama; MaxDD dalam R.

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | BB S2 breakout | 25 (13/12) | 44.7% | 56.0% | 49.6% | +6.4 pp [-10.4; +21.7] | 0.417 / - | +0.120 | 1.27 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | Harmonic Butterfly (terkonfirmasi) | 27 (13/14) | 64.0% | 55.6% | 49.7% | +5.8 pp [-10.2; +19.6] | 0.461 / - | +0.111 | 1.25 | 3.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 3 | OB Entry Confirmed | 42 (15/27) | 59.5% | 54.8% | 50.1% | +4.6 pp [-10.3; +20.7] | 0.570 / 0.894 | +0.095 | 1.21 | 5.0 | 0% | Tidak menunjukkan keunggulan |
| 4 | T:Inverse Head & Shoulders | 463 (239/224) | 49.6% | 54.2% | 49.6% | +4.6 pp [+0.3; +9.1] | 0.039 / 0.491 | +0.082 | 1.18 | 13.0 | 2% | Tidak stabil antara IS dan OOS |
| 5 | T:Double Bottom | 1168 (537/631) | 50.0% | 52.1% | 49.8% | +2.3 pp [-0.4; +5.3] | 0.095 / 0.699 | +0.041 | 1.09 | 20.0 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S6 breakout Asia | 96 (43/53) | 49.6% | 51.0% | 49.8% | +1.2 pp [-9.4; +10.4] | 0.792 / 0.940 | +0.022 | 1.05 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | T:Ascending Triangle | 871 (446/425) | 49.1% | 51.0% | 49.6% | +1.4 pp [-1.8; +4.6] | 0.385 / 0.881 | +0.022 | 1.04 | 30.4 | 1% | Tidak menunjukkan keunggulan |
| 8 | T:RSI | 3180 (1321/1859) | 50.1% | 50.6% | 49.9% | +0.7 pp [-1.1; +2.6] | 0.467 / 0.881 | +0.011 | 1.02 | 43.2 | 1% | Tidak menunjukkan keunggulan |
| 9 | BB S3 pullback mid | 251 (107/144) | 47.1% | 50.6% | 49.9% | +0.7 pp [-4.4; +5.8] | 0.822 / 0.940 | +0.008 | 1.02 | 14.1 | 2% | Tidak menunjukkan keunggulan |
| 10 | BB S7 sweep Asia | 416 (213/203) | 48.3% | 50.6% | 49.6% | +1.0 pp [-2.9; +5.2] | 0.626 / 0.896 | +0.013 | 1.03 | 19.0 | 1% | Tidak menunjukkan keunggulan |
| 11 | T:MACD | 3974 (1993/1981) | 49.8% | 50.5% | 49.6% | +0.9 pp [-0.7; +2.4] | 0.290 / 0.881 | +0.010 | 1.02 | 92.7 | 2% | Tidak menunjukkan keunggulan |
| 12 | T:Dow Theory | 850 (404/446) | 50.5% | 50.5% | 49.7% | +0.7 pp [-2.7; +4.5] | 0.727 / 0.923 | +0.012 | 1.02 | 31.4 | 1% | Tidak menunjukkan keunggulan |
| 13 | T:ADX / DI | 1325 (674/651) | 49.5% | 50.4% | 49.6% | +0.8 pp [-2.0; +3.8] | 0.588 / 0.894 | +0.009 | 1.02 | 27.8 | 1% | Tidak menunjukkan keunggulan |
| 14 | T:Parabolic SAR | 2507 (1262/1245) | 50.3% | 50.2% | 49.6% | +0.6 pp [-1.2; +2.4] | 0.502 / 0.891 | +0.005 | 1.01 | 55.8 | 1% | Tidak menunjukkan keunggulan |
| 15 | SMC BOS | 1016 (461/555) | 47.3% | 50.1% | 49.8% | +0.3 pp [-2.5; +2.9] | 0.826 / 0.940 | +0.001 | 1.00 | 20.2 | 1% | Tidak menunjukkan keunggulan |
| 16 | T:Bollinger Bands | 3800 (1881/1919) | 49.5% | 50.0% | 49.7% | +0.4 pp [-1.0; +1.7] | 0.596 / 0.894 | -0.001 | 1.00 | 65.9 | 1% | Tidak menunjukkan keunggulan |
| 17 | T:CCI | 6092 (3059/3033) | 50.3% | 50.0% | 49.6% | +0.4 pp [-0.7; +1.5] | 0.511 / 0.891 | +0.000 | 1.00 | 77.2 | 1% | Tidak menunjukkan keunggulan |
| 18 | Divergence RSI hidden | 325 (160/165) | 49.5% | 50.0% | 49.7% | +0.3 pp [-5.0; +6.3] | 0.901 / 0.967 | -0.007 | 0.99 | 22.7 | 3% | Tidak menunjukkan keunggulan |
| 19 | Divergence RSI regular | 340 (184/156) | 55.7% | 50.0% | 49.5% | +0.5 pp [-4.8; +6.4] | 0.916 / 0.967 | -0.001 | 1.00 | 28.1 | 2% | Tidak menunjukkan keunggulan |
| 20 | BB S1 pantulan sideways | 534 (267/267) | 48.5% | 49.9% | 49.7% | +0.3 pp [-5.0; +5.0] | 0.916 / 0.967 | -0.001 | 1.00 | 29.0 | 1% | Tidak menunjukkan keunggulan |
| 21 | SMC Liquidity Sweep (arah reversal) | 2600 (1317/1283) | 50.8% | 49.7% | 49.6% | +0.1 pp [-2.1; +2.4] | 0.932 / 0.967 | -0.006 | 0.99 | 58.8 | 1% | Tidak menunjukkan keunggulan |
| 22 | T:Stochastic | 5454 (2791/2663) | 49.6% | 49.7% | 49.6% | +0.1 pp [-1.2; +1.4] | 0.876 / 0.967 | -0.006 | 0.99 | 84.6 | 2% | Tidak menunjukkan keunggulan |
| 23 | Divergence AO 2 titik | 513 (270/243) | 54.5% | 49.4% | 49.6% | -0.2 pp [-4.9; +4.4] | 0.990 / 0.990 | -0.009 | 0.98 | 24.7 | 3% | Tidak stabil antara IS dan OOS |
| 24 | T:Breakout Resistance | 2069 (946/1123) | 47.0% | 49.1% | 49.8% | -0.7 pp [-2.8; +1.4] | 0.513 / 0.891 | -0.019 | 0.96 | 66.3 | 1% | Tidak menunjukkan keunggulan |
| 25 | T:Golden Cross | 280 (137/143) | 45.2% | 48.9% | 49.7% | -0.8 pp [-6.5; +5.5] | 0.804 / 0.940 | -0.021 | 0.96 | 19.0 | 1% | Tidak menunjukkan keunggulan |
| 26 | SMC CHoCH | 1031 (514/517) | 47.2% | 48.8% | 49.7% | -0.8 pp [-4.0; +2.5] | 0.610 / 0.894 | -0.027 | 0.95 | 39.6 | 1% | Tidak menunjukkan keunggulan |
| 27 | SMC MSS | 615 (317/298) | 46.2% | 48.8% | 49.6% | -0.8 pp [-3.4; +2.2] | 0.541 / 0.893 | -0.028 | 0.95 | 35.5 | 1% | Tidak menunjukkan keunggulan |
| 28 | T:Candlestick Bullish | 4325 (2166/2159) | 49.3% | 48.7% | 49.6% | -1.0 pp [-2.1; +0.2] | 0.090 / 0.699 | -0.028 | 0.95 | 142.6 | 1% | Tidak menunjukkan keunggulan |
| 29 | SMC Setup OB/FVG (muncul) | 3049 (1500/1549) | 47.3% | 48.4% | 49.7% | -1.3 pp [-3.0; +0.5] | 0.161 / 0.715 | -0.034 | 0.93 | 107.6 | 1% | Tidak menunjukkan keunggulan |
| 30 | T:Fibonacci Retracement | 1499 (757/742) | 49.2% | 48.0% | 49.6% | -1.6 pp [-4.0; +0.7] | 0.171 / 0.715 | -0.040 | 0.92 | 80.5 | 2% | Tidak menunjukkan keunggulan |
| 31 | T:Ichimoku Cloud | 1337 (646/691) | 49.5% | 47.9% | 49.7% | -1.8 pp [-4.0; +0.4] | 0.121 / 0.715 | -0.043 | 0.92 | 66.0 | 1% | Tidak menunjukkan keunggulan |
| 32 | SMC Setup OB/FVG (harga di zona) | 708 (350/358) | 47.8% | 47.6% | 49.7% | -2.1 pp [-6.4; +2.4] | 0.365 / 0.881 | -0.050 | 0.90 | 48.0 | 2% | Tidak menunjukkan keunggulan |
| 33 | T:Elliott Wave | 267 (114/153) | 46.3% | 46.4% | 49.9% | -3.5 pp [-8.5; +1.6] | 0.173 / 0.715 | -0.068 | 0.87 | 31.0 | 1% | Tidak menunjukkan keunggulan |
| 34 | BB S5 div AO2+breakout | 18 (10/8) | 69.0% | 44.4% | 49.5% | -5.0 pp [-23.4; +17.1] | 0.705 / - | -0.111 | 0.80 | 5.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 35 | BB S4 div AO3+mid | 40 (28/12) | 48.2% | 43.6% | 49.0% | -5.4 pp [-19.7; +7.9] | 0.416 / 0.881 | -0.129 | 0.77 | 11.2 | 2% | Tidak menunjukkan keunggulan |
| 36 | Divergence AO 3 titik | 75 (48/27) | 54.9% | 42.5% | 49.2% | -6.7 pp [-17.6; +4.9] | 0.242 / 0.798 | -0.145 | 0.74 | 13.1 | 3% | Tidak menunjukkan keunggulan |

**Ranking expectancy (R, OOS):**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | BB S2 breakout | 25 (13/12) | 44.7% | 56.0% | 49.6% | +6.4 pp [-10.4; +21.7] | 0.417 / - | +0.120 | 1.27 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | Harmonic Butterfly (terkonfirmasi) | 27 (13/14) | 64.0% | 55.6% | 49.7% | +5.8 pp [-10.2; +19.6] | 0.461 / - | +0.111 | 1.25 | 3.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 3 | OB Entry Confirmed | 42 (15/27) | 59.5% | 54.8% | 50.1% | +4.6 pp [-10.3; +20.7] | 0.570 / 0.894 | +0.095 | 1.21 | 5.0 | 0% | Tidak menunjukkan keunggulan |
| 4 | T:Inverse Head & Shoulders | 463 (239/224) | 49.6% | 54.2% | 49.6% | +4.6 pp [+0.3; +9.1] | 0.039 / 0.491 | +0.082 | 1.18 | 13.0 | 2% | Tidak stabil antara IS dan OOS |
| 5 | T:Double Bottom | 1168 (537/631) | 50.0% | 52.1% | 49.8% | +2.3 pp [-0.4; +5.3] | 0.095 / 0.699 | +0.041 | 1.09 | 20.0 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S6 breakout Asia | 96 (43/53) | 49.6% | 51.0% | 49.8% | +1.2 pp [-9.4; +10.4] | 0.792 / 0.940 | +0.022 | 1.05 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | T:Ascending Triangle | 871 (446/425) | 49.1% | 51.0% | 49.6% | +1.4 pp [-1.8; +4.6] | 0.385 / 0.881 | +0.022 | 1.04 | 30.4 | 1% | Tidak menunjukkan keunggulan |
| 8 | BB S7 sweep Asia | 416 (213/203) | 48.3% | 50.6% | 49.6% | +1.0 pp [-2.9; +5.2] | 0.626 / 0.896 | +0.013 | 1.03 | 19.0 | 1% | Tidak menunjukkan keunggulan |
| 9 | T:Dow Theory | 850 (404/446) | 50.5% | 50.5% | 49.7% | +0.7 pp [-2.7; +4.5] | 0.727 / 0.923 | +0.012 | 1.02 | 31.4 | 1% | Tidak menunjukkan keunggulan |
| 10 | T:RSI | 3180 (1321/1859) | 50.1% | 50.6% | 49.9% | +0.7 pp [-1.1; +2.6] | 0.467 / 0.881 | +0.011 | 1.02 | 43.2 | 1% | Tidak menunjukkan keunggulan |
| 11 | T:MACD | 3974 (1993/1981) | 49.8% | 50.5% | 49.6% | +0.9 pp [-0.7; +2.4] | 0.290 / 0.881 | +0.010 | 1.02 | 92.7 | 2% | Tidak menunjukkan keunggulan |
| 12 | T:ADX / DI | 1325 (674/651) | 49.5% | 50.4% | 49.6% | +0.8 pp [-2.0; +3.8] | 0.588 / 0.894 | +0.009 | 1.02 | 27.8 | 1% | Tidak menunjukkan keunggulan |

**Ranking Profit Factor (OOS), 10 teratas:**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | BB S2 breakout | 25 (13/12) | 44.7% | 56.0% | 49.6% | +6.4 pp [-10.4; +21.7] | 0.417 / - | +0.120 | 1.27 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | Harmonic Butterfly (terkonfirmasi) | 27 (13/14) | 64.0% | 55.6% | 49.7% | +5.8 pp [-10.2; +19.6] | 0.461 / - | +0.111 | 1.25 | 3.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 3 | OB Entry Confirmed | 42 (15/27) | 59.5% | 54.8% | 50.1% | +4.6 pp [-10.3; +20.7] | 0.570 / 0.894 | +0.095 | 1.21 | 5.0 | 0% | Tidak menunjukkan keunggulan |
| 4 | T:Inverse Head & Shoulders | 463 (239/224) | 49.6% | 54.2% | 49.6% | +4.6 pp [+0.3; +9.1] | 0.039 / 0.491 | +0.082 | 1.18 | 13.0 | 2% | Tidak stabil antara IS dan OOS |
| 5 | T:Double Bottom | 1168 (537/631) | 50.0% | 52.1% | 49.8% | +2.3 pp [-0.4; +5.3] | 0.095 / 0.699 | +0.041 | 1.09 | 20.0 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S6 breakout Asia | 96 (43/53) | 49.6% | 51.0% | 49.8% | +1.2 pp [-9.4; +10.4] | 0.792 / 0.940 | +0.022 | 1.05 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | T:Ascending Triangle | 871 (446/425) | 49.1% | 51.0% | 49.6% | +1.4 pp [-1.8; +4.6] | 0.385 / 0.881 | +0.022 | 1.04 | 30.4 | 1% | Tidak menunjukkan keunggulan |
| 8 | BB S7 sweep Asia | 416 (213/203) | 48.3% | 50.6% | 49.6% | +1.0 pp [-2.9; +5.2] | 0.626 / 0.896 | +0.013 | 1.03 | 19.0 | 1% | Tidak menunjukkan keunggulan |
| 9 | T:Dow Theory | 850 (404/446) | 50.5% | 50.5% | 49.7% | +0.7 pp [-2.7; +4.5] | 0.727 / 0.923 | +0.012 | 1.02 | 31.4 | 1% | Tidak menunjukkan keunggulan |
| 10 | T:RSI | 3180 (1321/1859) | 50.1% | 50.6% | 49.9% | +0.7 pp [-1.1; +2.6] | 0.467 / 0.881 | +0.011 | 1.02 | 43.2 | 1% | Tidak menunjukkan keunggulan |

**Akurasi arah (terpisah dari win rate; OOS, dari Open k+1):**

| Metode | n | Akurasi h=5 | h=10 (utama) | h=20 | Baseline h=10 (campuran arah) | Selisih h=10 |
|---|---|---|---|---|---|---|
| Harmonic Butterfly (terkonfirmasi) | 27 | 44.4% | 63.0% | 59.3% | 50.1% | +12.9 pp |
| OB Entry Confirmed | 42 | 64.3% | 61.9% | 56.1% | 50.6% | +11.3 pp |
| T:Inverse Head & Shoulders | 455 | 55.3% | 53.4% | 50.6% | 49.9% | +3.5 pp |
| Divergence RSI hidden | 308 | 52.1% | 53.2% | 48.6% | 50.0% | +3.2 pp |
| BB S7 sweep Asia | 405 | 47.9% | 51.9% | 50.9% | 49.9% | +1.9 pp |
| T:ADX / DI | 1296 | 48.5% | 51.2% | 49.6% | 50.0% | +1.2 pp |
| T:Double Bottom | 1154 | 49.7% | 51.2% | 51.2% | 50.2% | +1.0 pp |
| T:Golden Cross | 277 | 51.4% | 50.9% | 50.0% | 50.0% | +0.9 pp |
| T:Bollinger Bands | 3704 | 50.7% | 50.8% | 50.2% | 50.0% | +0.7 pp |
| SMC CHoCH | 998 | 48.8% | 50.6% | 51.7% | 50.0% | +0.6 pp |
| BB S3 pullback mid | 244 | 53.6% | 50.8% | 49.8% | 50.3% | +0.5 pp |
| BB S1 pantulan sideways | 524 | 49.3% | 50.4% | 52.3% | 50.0% | +0.4 pp |
| BB S5 div AO2+breakout | 18 | 38.9% | 50.0% | 47.1% | 49.7% | +0.3 pp |
| T:Dow Theory | 839 | 48.5% | 50.3% | 51.6% | 50.1% | +0.2 pp |
| SMC Liquidity Sweep (arah reversal) | 2543 | 49.6% | 50.1% | 50.0% | 50.0% | +0.2 pp |
| T:RSI | 3110 | 50.3% | 50.5% | 50.8% | 50.4% | +0.1 pp |
| Divergence AO 2 titik | 492 | 49.3% | 50.0% | 49.2% | 49.9% | +0.1 pp |
| T:Ascending Triangle | 855 | 50.2% | 49.8% | 49.7% | 49.9% | -0.1 pp |
| T:Candlestick Bullish | 4202 | 49.3% | 49.9% | 49.3% | 50.0% | -0.1 pp |
| T:MACD | 3871 | 50.2% | 49.8% | 51.0% | 50.0% | -0.2 pp |
| T:Parabolic SAR | 2450 | 50.4% | 49.3% | 48.9% | 50.0% | -0.6 pp |
| T:Elliott Wave | 262 | 48.7% | 49.6% | 50.2% | 50.3% | -0.7 pp |
| Divergence AO 3 titik | 72 | 47.9% | 48.6% | 45.7% | 49.4% | -0.8 pp |
| T:Stochastic | 5321 | 50.4% | 49.1% | 48.9% | 49.9% | -0.8 pp |
| Divergence RSI regular | 331 | 49.9% | 48.9% | 51.4% | 49.8% | -0.9 pp |
| T:Fibonacci Retracement | 1451 | 48.3% | 49.1% | 48.0% | 50.0% | -0.9 pp |
| T:Breakout Resistance | 2025 | 48.5% | 49.3% | 49.8% | 50.2% | -0.9 pp |
| SMC Setup OB/FVG (muncul) | 2963 | 48.1% | 48.9% | 48.9% | 50.0% | -1.1 pp |
| T:Ichimoku Cloud | 1304 | 47.8% | 48.9% | 48.3% | 50.1% | -1.1 pp |
| SMC MSS | 593 | 50.1% | 48.7% | 51.9% | 49.9% | -1.2 pp |
| T:CCI | 5949 | 49.8% | 48.6% | 49.4% | 50.0% | -1.4 pp |
| SMC BOS | 990 | 48.8% | 48.3% | 49.5% | 50.2% | -1.9 pp |
| BB S6 breakout Asia | 96 | 50.0% | 46.9% | 61.3% | 50.2% | -3.4 pp |
| SMC Setup OB/FVG (harga di zona) | 685 | 47.0% | 45.8% | 47.3% | 50.0% | -4.2 pp |
| BB S4 div AO3+mid | 40 | 40.0% | 40.0% | 40.5% | 49.1% | -9.1 pp |
| BB S2 breakout | 25 | 44.0% | 40.0% | 36.0% | 49.9% | -9.9 pp |

**Event zona (bukan sinyal arah aplikasi; tidak masuk ranking):**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | IFVG | 3364 (1678/1686) | 49.8% | 49.6% | 49.6% | -0.1 pp [-1.9; +1.7] | 0.920 / 0.920 | -0.010 | 0.98 | 86.1 | 2% | Tidak menunjukkan keunggulan |
| 2 | OB | 1824 (863/961) | 46.7% | 49.3% | 49.7% | -0.4 pp [-2.7; +1.9] | 0.706 / 0.920 | -0.016 | 0.97 | 46.0 | 1% | Tidak menunjukkan keunggulan |
| 3 | FVG | 3847 (1869/1978) | 48.8% | 48.9% | 49.7% | -0.7 pp [-2.4; +0.8] | 0.339 / 0.677 | -0.021 | 0.96 | 119.8 | 1% | Tidak menunjukkan keunggulan |

## Bagian 6 — Ranking BTCUSD

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Harmonic Butterfly (terkonfirmasi) | 26 (16/10) | 61.1% | 69.2% | 49.6% | +19.7 pp [+6.4; +34.5] | 0.003 / - | +0.385 | 2.25 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | BB S5 div AO2+breakout | 30 (15/15) | 44.7% | 66.7% | 49.7% | +17.0 pp [-1.6; +33.3] | 0.056 / 0.528 | +0.333 | 2.00 | 3.0 | 0% | Tidak stabil antara IS dan OOS |
| 3 | BB S2 breakout | 34 (17/17) | 70.9% | 57.6% | 49.7% | +7.9 pp [-3.7; +22.4] | 0.173 / 0.715 | +0.158 | 1.38 | 2.0 | 3% | Tidak menunjukkan keunggulan |
| 4 | Divergence AO 3 titik | 100 (50/50) | 51.5% | 54.0% | 49.7% | +4.3 pp [-7.0; +15.3] | 0.460 / 0.881 | +0.080 | 1.17 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 5 | T:Elliott Wave | 350 (180/170) | 53.5% | 52.6% | 49.7% | +2.9 pp [-2.4; +8.9] | 0.310 / 0.881 | +0.054 | 1.12 | 16.1 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S4 div AO3+mid | 59 (32/27) | 48.4% | 52.5% | 49.6% | +2.9 pp [-13.6; +16.6] | 0.726 / 0.923 | +0.051 | 1.11 | 8.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | Divergence RSI hidden | 545 (275/270) | 49.5% | 51.6% | 49.7% | +1.9 pp [-3.0; +6.4] | 0.421 / 0.881 | +0.031 | 1.06 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 8 | BB S1 pantulan sideways | 870 (443/427) | 49.6% | 51.1% | 49.7% | +1.4 pp [-1.7; +4.4] | 0.361 / 0.881 | +0.022 | 1.05 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 9 | T:Ascending Triangle | 1260 (614/646) | 50.3% | 50.3% | 49.7% | +0.6 pp [-1.6; +2.7] | 0.589 / 0.894 | +0.008 | 1.02 | 24.0 | 0% | Tidak menunjukkan keunggulan |
| 10 | T:Bollinger Bands | 5768 (2856/2912) | 49.2% | 50.1% | 49.7% | +0.5 pp [-0.8; +1.7] | 0.431 / 0.881 | +0.004 | 1.01 | 84.7 | 0% | Tidak menunjukkan keunggulan |
| 11 | T:Stochastic | 8216 (4155/4061) | 50.5% | 49.9% | 49.7% | +0.3 pp [-1.1; +1.6] | 0.690 / 0.923 | -0.001 | 1.00 | 102.7 | 0% | Tidak menunjukkan keunggulan |
| 12 | BB S3 pullback mid | 378 (166/212) | 49.0% | 49.9% | 49.7% | +0.2 pp [-5.5; +5.9] | 0.939 / 0.967 | -0.004 | 0.99 | 19.3 | 1% | Tidak menunjukkan keunggulan |
| 13 | SMC Liquidity Sweep (arah reversal) | 3907 (1965/1942) | 49.7% | 49.9% | 49.7% | +0.2 pp [-1.1; +1.5] | 0.762 / 0.931 | -0.003 | 0.99 | 62.4 | 0% | Tidak menunjukkan keunggulan |
| 14 | OB Entry Confirmed | 103 (63/40) | 49.2% | 49.5% | 49.6% | -0.1 pp [-10.7; +10.2] | 0.952 / 0.967 | -0.010 | 0.98 | 9.0 | 0% | Tidak menunjukkan keunggulan |
| 15 | T:Ichimoku Cloud | 2079 (1062/1017) | 49.1% | 49.3% | 49.7% | -0.3 pp [-2.5; +2.0] | 0.760 / 0.931 | -0.013 | 0.97 | 60.3 | 0% | Tidak menunjukkan keunggulan |
| 16 | T:RSI | 4578 (1967/2611) | 50.4% | 49.3% | 49.7% | -0.4 pp [-1.8; +0.9] | 0.532 / 0.893 | -0.015 | 0.97 | 122.7 | 0% | Tidak menunjukkan keunggulan |
| 17 | T:Candlestick Bullish | 6702 (3292/3410) | 48.9% | 49.2% | 49.7% | -0.5 pp [-1.7; +0.7] | 0.435 / 0.881 | -0.017 | 0.97 | 123.3 | 1% | Tidak menunjukkan keunggulan |
| 18 | T:Double Bottom | 1787 (905/882) | 47.7% | 49.1% | 49.7% | -0.5 pp [-3.3; +2.7] | 0.724 / 0.923 | -0.016 | 0.97 | 102.1 | 0% | Tidak menunjukkan keunggulan |
| 19 | T:CCI | 9077 (4539/4538) | 49.1% | 49.1% | 49.7% | -0.6 pp [-1.4; +0.3] | 0.231 / 0.798 | -0.018 | 0.96 | 214.9 | 0% | Tidak menunjukkan keunggulan |
| 20 | SMC Setup OB/FVG (harga di zona) | 1072 (531/541) | 48.8% | 49.0% | 49.7% | -0.7 pp [-4.5; +3.1] | 0.725 / 0.923 | -0.020 | 0.96 | 49.0 | 0% | Tidak menunjukkan keunggulan |
| 21 | SMC Setup OB/FVG (muncul) | 4644 (2308/2336) | 48.8% | 48.8% | 49.7% | -0.9 pp [-2.2; +0.5] | 0.199 / 0.771 | -0.024 | 0.95 | 135.3 | 0% | Tidak menunjukkan keunggulan |
| 22 | Divergence RSI regular | 490 (255/235) | 52.5% | 48.8% | 49.6% | -0.9 pp [-4.6; +2.4] | 0.638 / 0.896 | -0.024 | 0.95 | 30.2 | 1% | Tidak menunjukkan keunggulan |
| 23 | T:Parabolic SAR | 3464 (1735/1729) | 50.4% | 48.3% | 49.7% | -1.4 pp [-3.2; +0.5] | 0.157 / 0.715 | -0.034 | 0.93 | 152.7 | 1% | Tidak menunjukkan keunggulan |
| 24 | SMC MSS | 1077 (547/530) | 49.0% | 48.3% | 49.7% | -1.4 pp [-4.4; +1.5] | 0.374 / 0.881 | -0.035 | 0.93 | 51.9 | 0% | Tidak menunjukkan keunggulan |
| 25 | Divergence AO 2 titik | 762 (366/396) | 51.6% | 48.0% | 49.7% | -1.7 pp [-6.4; +3.1] | 0.467 / 0.881 | -0.039 | 0.92 | 66.7 | 0% | Tidak menunjukkan keunggulan |
| 26 | SMC CHoCH | 1600 (796/804) | 49.9% | 48.0% | 49.7% | -1.6 pp [-4.1; +1.0] | 0.222 / 0.798 | -0.039 | 0.93 | 76.6 | 0% | Tidak menunjukkan keunggulan |
| 27 | T:Dow Theory | 1239 (622/617) | 48.9% | 47.9% | 49.7% | -1.8 pp [-5.5; +1.9] | 0.335 / 0.881 | -0.039 | 0.93 | 90.2 | 0% | Tidak menunjukkan keunggulan |
| 28 | T:ADX / DI | 1847 (944/903) | 48.0% | 47.6% | 49.7% | -2.1 pp [-4.1; -0.1] | 0.045 / 0.491 | -0.049 | 0.91 | 119.1 | 0% | Tidak menunjukkan keunggulan |
| 29 | T:MACD | 6069 (2947/3122) | 49.2% | 47.5% | 49.7% | -2.2 pp [-3.4; -0.9] | 0.002 / 0.044 | -0.050 | 0.90 | 348.7 | 0% | Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan) |
| 30 | T:Inverse Head & Shoulders | 792 (393/399) | 48.5% | 47.1% | 49.7% | -2.5 pp [-7.4; +2.1] | 0.306 / 0.881 | -0.058 | 0.89 | 72.9 | 1% | Tidak menunjukkan keunggulan |
| 31 | T:Breakout Resistance | 2870 (1381/1489) | 46.9% | 46.9% | 49.7% | -2.8 pp [-4.7; -0.8] | 0.007 / 0.121 | -0.062 | 0.88 | 200.2 | 0% | Tidak menunjukkan keunggulan |
| 32 | T:Fibonacci Retracement | 2525 (1299/1226) | 50.0% | 46.8% | 49.7% | -2.9 pp [-4.7; -1.2] | 0.001 / 0.044 | -0.065 | 0.88 | 164.0 | 0% | Tidak stabil antara IS dan OOS |
| 33 | SMC BOS | 1517 (756/761) | 46.9% | 46.8% | 49.7% | -2.9 pp [-4.8; -1.1] | 0.001 / 0.044 | -0.065 | 0.88 | 113.4 | 0% | Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan) |
| 34 | T:Golden Cross | 266 (134/132) | 49.9% | 45.3% | 49.7% | -4.4 pp [-10.5; +1.2] | 0.111 / 0.715 | -0.094 | 0.83 | 29.1 | 0% | Tidak menunjukkan keunggulan |

**Ranking expectancy (R, OOS):**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Harmonic Butterfly (terkonfirmasi) | 26 (16/10) | 61.1% | 69.2% | 49.6% | +19.7 pp [+6.4; +34.5] | 0.003 / - | +0.385 | 2.25 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | BB S5 div AO2+breakout | 30 (15/15) | 44.7% | 66.7% | 49.7% | +17.0 pp [-1.6; +33.3] | 0.056 / 0.528 | +0.333 | 2.00 | 3.0 | 0% | Tidak stabil antara IS dan OOS |
| 3 | BB S2 breakout | 34 (17/17) | 70.9% | 57.6% | 49.7% | +7.9 pp [-3.7; +22.4] | 0.173 / 0.715 | +0.158 | 1.38 | 2.0 | 3% | Tidak menunjukkan keunggulan |
| 4 | Divergence AO 3 titik | 100 (50/50) | 51.5% | 54.0% | 49.7% | +4.3 pp [-7.0; +15.3] | 0.460 / 0.881 | +0.080 | 1.17 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 5 | T:Elliott Wave | 350 (180/170) | 53.5% | 52.6% | 49.7% | +2.9 pp [-2.4; +8.9] | 0.310 / 0.881 | +0.054 | 1.12 | 16.1 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S4 div AO3+mid | 59 (32/27) | 48.4% | 52.5% | 49.6% | +2.9 pp [-13.6; +16.6] | 0.726 / 0.923 | +0.051 | 1.11 | 8.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | Divergence RSI hidden | 545 (275/270) | 49.5% | 51.6% | 49.7% | +1.9 pp [-3.0; +6.4] | 0.421 / 0.881 | +0.031 | 1.06 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 8 | BB S1 pantulan sideways | 870 (443/427) | 49.6% | 51.1% | 49.7% | +1.4 pp [-1.7; +4.4] | 0.361 / 0.881 | +0.022 | 1.05 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 9 | T:Ascending Triangle | 1260 (614/646) | 50.3% | 50.3% | 49.7% | +0.6 pp [-1.6; +2.7] | 0.589 / 0.894 | +0.008 | 1.02 | 24.0 | 0% | Tidak menunjukkan keunggulan |
| 10 | T:Bollinger Bands | 5768 (2856/2912) | 49.2% | 50.1% | 49.7% | +0.5 pp [-0.8; +1.7] | 0.431 / 0.881 | +0.004 | 1.01 | 84.7 | 0% | Tidak menunjukkan keunggulan |
| 11 | T:Stochastic | 8216 (4155/4061) | 50.5% | 49.9% | 49.7% | +0.3 pp [-1.1; +1.6] | 0.690 / 0.923 | -0.001 | 1.00 | 102.7 | 0% | Tidak menunjukkan keunggulan |
| 12 | SMC Liquidity Sweep (arah reversal) | 3907 (1965/1942) | 49.7% | 49.9% | 49.7% | +0.2 pp [-1.1; +1.5] | 0.762 / 0.931 | -0.003 | 0.99 | 62.4 | 0% | Tidak menunjukkan keunggulan |

**Ranking Profit Factor (OOS), 10 teratas:**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Harmonic Butterfly (terkonfirmasi) | 26 (16/10) | 61.1% | 69.2% | 49.6% | +19.7 pp [+6.4; +34.5] | 0.003 / - | +0.385 | 2.25 | 2.0 | 0% | Tidak dapat diuji (OOS < 30 trade) |
| 2 | BB S5 div AO2+breakout | 30 (15/15) | 44.7% | 66.7% | 49.7% | +17.0 pp [-1.6; +33.3] | 0.056 / 0.528 | +0.333 | 2.00 | 3.0 | 0% | Tidak stabil antara IS dan OOS |
| 3 | BB S2 breakout | 34 (17/17) | 70.9% | 57.6% | 49.7% | +7.9 pp [-3.7; +22.4] | 0.173 / 0.715 | +0.158 | 1.38 | 2.0 | 3% | Tidak menunjukkan keunggulan |
| 4 | Divergence AO 3 titik | 100 (50/50) | 51.5% | 54.0% | 49.7% | +4.3 pp [-7.0; +15.3] | 0.460 / 0.881 | +0.080 | 1.17 | 6.0 | 0% | Tidak menunjukkan keunggulan |
| 5 | T:Elliott Wave | 350 (180/170) | 53.5% | 52.6% | 49.7% | +2.9 pp [-2.4; +8.9] | 0.310 / 0.881 | +0.054 | 1.12 | 16.1 | 1% | Tidak menunjukkan keunggulan |
| 6 | BB S4 div AO3+mid | 59 (32/27) | 48.4% | 52.5% | 49.6% | +2.9 pp [-13.6; +16.6] | 0.726 / 0.923 | +0.051 | 1.11 | 8.0 | 0% | Tidak menunjukkan keunggulan |
| 7 | Divergence RSI hidden | 545 (275/270) | 49.5% | 51.6% | 49.7% | +1.9 pp [-3.0; +6.4] | 0.421 / 0.881 | +0.031 | 1.06 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 8 | BB S1 pantulan sideways | 870 (443/427) | 49.6% | 51.1% | 49.7% | +1.4 pp [-1.7; +4.4] | 0.361 / 0.881 | +0.022 | 1.05 | 32.0 | 0% | Tidak menunjukkan keunggulan |
| 9 | T:Ascending Triangle | 1260 (614/646) | 50.3% | 50.3% | 49.7% | +0.6 pp [-1.6; +2.7] | 0.589 / 0.894 | +0.008 | 1.02 | 24.0 | 0% | Tidak menunjukkan keunggulan |
| 10 | T:Bollinger Bands | 5768 (2856/2912) | 49.2% | 50.1% | 49.7% | +0.5 pp [-0.8; +1.7] | 0.431 / 0.881 | +0.004 | 1.01 | 84.7 | 0% | Tidak menunjukkan keunggulan |

**Akurasi arah (OOS):**

| Metode | n | Akurasi h=5 | h=10 (utama) | h=20 | Baseline h=10 (campuran arah) | Selisih h=10 |
|---|---|---|---|---|---|---|
| BB S5 div AO2+breakout | 29 | 63.3% | 69.0% | 65.5% | 50.0% | +19.0 pp |
| BB S2 breakout | 33 | 50.0% | 66.7% | 54.5% | 50.0% | +16.7 pp |
| BB S4 div AO3+mid | 59 | 52.5% | 59.3% | 49.2% | 50.0% | +9.3 pp |
| BB S1 pantulan sideways | 865 | 52.8% | 54.3% | 54.6% | 50.0% | +4.3 pp |
| Divergence AO 3 titik | 100 | 54.0% | 54.0% | 47.0% | 50.0% | +4.0 pp |
| Harmonic Butterfly (terkonfirmasi) | 26 | 53.8% | 53.8% | 61.5% | 49.9% | +3.9 pp |
| SMC Liquidity Sweep (arah reversal) | 3897 | 52.0% | 53.3% | 51.1% | 50.0% | +3.3 pp |
| T:Stochastic | 8203 | 51.4% | 51.7% | 51.0% | 50.0% | +1.8 pp |
| Divergence AO 2 titik | 761 | 48.8% | 51.4% | 48.1% | 50.0% | +1.4 pp |
| Divergence RSI hidden | 545 | 52.7% | 51.2% | 49.3% | 50.0% | +1.2 pp |
| T:Elliott Wave | 350 | 50.9% | 51.1% | 49.7% | 50.0% | +1.2 pp |
| T:Ascending Triangle | 1259 | 53.4% | 50.3% | 52.2% | 50.0% | +0.3 pp |
| T:Candlestick Bullish | 6689 | 49.0% | 50.1% | 49.5% | 50.0% | +0.1 pp |
| SMC Setup OB/FVG (harga di zona) | 1071 | 50.9% | 50.0% | 50.2% | 50.0% | +0.0 pp |
| Divergence RSI regular | 490 | 49.2% | 49.8% | 50.5% | 50.0% | -0.2 pp |
| T:CCI | 9058 | 49.8% | 49.8% | 49.2% | 50.0% | -0.2 pp |
| T:RSI | 4571 | 50.2% | 49.3% | 49.5% | 50.0% | -0.8 pp |
| T:Ichimoku Cloud | 2072 | 47.9% | 49.1% | 48.8% | 50.0% | -0.9 pp |
| T:Fibonacci Retracement | 2520 | 48.2% | 49.0% | 51.0% | 50.0% | -1.0 pp |
| T:Parabolic SAR | 3460 | 48.9% | 48.7% | 49.0% | 50.0% | -1.3 pp |
| T:Bollinger Bands | 5758 | 48.5% | 48.4% | 49.1% | 50.0% | -1.6 pp |
| T:ADX / DI | 1843 | 46.9% | 48.3% | 48.5% | 50.0% | -1.6 pp |
| OB Entry Confirmed | 102 | 51.5% | 48.0% | 49.0% | 49.9% | -1.9 pp |
| SMC CHoCH | 1597 | 48.1% | 48.0% | 47.6% | 50.0% | -2.0 pp |
| T:MACD | 6057 | 47.1% | 47.6% | 47.8% | 50.0% | -2.4 pp |
| SMC MSS | 1075 | 49.1% | 47.2% | 48.4% | 50.0% | -2.8 pp |
| SMC Setup OB/FVG (muncul) | 4636 | 47.0% | 47.1% | 47.5% | 50.0% | -2.9 pp |
| T:Inverse Head & Shoulders | 790 | 47.2% | 47.1% | 47.1% | 50.0% | -2.9 pp |
| T:Golden Cross | 266 | 43.2% | 47.0% | 42.5% | 50.0% | -3.0 pp |
| T:Dow Theory | 1237 | 46.6% | 45.8% | 47.3% | 50.0% | -4.2 pp |
| BB S3 pullback mid | 377 | 48.3% | 45.6% | 44.6% | 50.0% | -4.4 pp |
| SMC BOS | 1513 | 43.7% | 45.1% | 45.9% | 50.0% | -4.9 pp |
| T:Breakout Resistance | 2863 | 45.0% | 44.5% | 45.4% | 50.0% | -5.5 pp |
| T:Double Bottom | 1783 | 46.6% | 44.2% | 45.2% | 50.0% | -5.8 pp |

**Event zona:**

| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | FVG | 5949 (2945/3004) | 48.8% | 49.8% | 49.7% | +0.1 pp [-0.9; +1.3] | 0.793 / 0.920 | -0.004 | 0.99 | 124.3 | 0% | Tidak stabil antara IS dan OOS |
| 2 | IFVG | 5196 (2518/2678) | 48.7% | 48.5% | 49.7% | -1.2 pp [-2.5; +0.3] | 0.106 / 0.318 | -0.029 | 0.94 | 189.4 | 0% | Tidak menunjukkan keunggulan |
| 3 | OB | 2807 (1399/1408) | 48.6% | 47.3% | 49.7% | -2.4 pp [-4.0; -0.6] | 0.006 / 0.036 | -0.054 | 0.90 | 163.2 | 0% | Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan) |

### Ranking gabungan XAUUSD + BTCUSD (hanya metrik ternormalisasi)

Hanya metode dengan ≥30 trade berputusan OOS di kedua instrumen; metrik = excess WR (pp) dan excess ExpR terhadap baseline, dirata-rata.

| # | Metode | Excess WR rata-rata (pp) | Excess WR XAU / BTC (pp) | Excess ExpR rata-rata | Kategori XAU / BTC |
|---|---|---|---|---|---|
| 1 | OB Entry Confirmed | +2.29 | +4.6 / -0.1 | +0.046 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 2 | Divergence RSI hidden | +1.12 | +0.3 / +1.9 | +0.019 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 3 | T:Inverse Head & Shoulders | +1.04 | +4.6 / -2.5 | +0.019 | Tidak stabil antara IS dan OOS / Tidak menunjukkan keunggulan |
| 4 | T:Ascending Triangle | +1.02 | +1.4 / +0.6 | +0.022 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 5 | T:Double Bottom | +0.90 | +2.3 / -0.5 | +0.018 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 6 | BB S1 pantulan sideways | +0.85 | +0.3 / +1.4 | +0.017 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 7 | BB S3 pullback mid | +0.43 | +0.7 / +0.2 | +0.006 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 8 | T:Bollinger Bands | +0.42 | +0.4 / +0.5 | +0.008 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 9 | T:Stochastic | +0.19 | +0.1 / +0.3 | +0.004 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 10 | SMC Liquidity Sweep (arah reversal) | +0.16 | +0.1 / +0.2 | +0.003 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 11 | T:RSI | +0.12 | +0.7 / -0.4 | +0.001 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 12 | T:CCI | -0.11 | +0.4 / -0.6 | -0.002 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 13 | Divergence RSI regular | -0.19 | +0.5 / -0.9 | -0.004 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 14 | T:Elliott Wave | -0.28 | -3.5 / +2.9 | -0.002 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 15 | T:Parabolic SAR | -0.38 | +0.6 / -1.4 | -0.008 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 16 | T:Dow Theory | -0.51 | +0.7 / -1.8 | -0.008 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 17 | T:ADX / DI | -0.64 | +0.8 / -2.1 | -0.013 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 18 | T:MACD | -0.67 | +0.9 / -2.2 | -0.013 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan) |
| 19 | T:Candlestick Bullish | -0.72 | -1.0 / -0.5 | -0.016 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 20 | Divergence AO 2 titik | -0.90 | -0.2 / -1.7 | -0.016 | Tidak stabil antara IS dan OOS / Tidak menunjukkan keunggulan |
| 21 | T:Ichimoku Cloud | -1.06 | -1.8 / -0.3 | -0.021 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 22 | SMC Setup OB/FVG (muncul) | -1.08 | -1.3 / -0.9 | -0.022 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 23 | SMC MSS | -1.10 | -0.8 / -1.4 | -0.024 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 24 | Divergence AO 3 titik | -1.18 | -6.7 / +4.3 | -0.021 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 25 | SMC CHoCH | -1.23 | -0.8 / -1.6 | -0.026 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 26 | BB S4 div AO3+mid | -1.25 | -5.4 / +2.9 | -0.025 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 27 | SMC BOS | -1.30 | +0.3 / -2.9 | -0.027 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan) |
| 28 | SMC Setup OB/FVG (harga di zona) | -1.41 | -2.1 / -0.7 | -0.028 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 29 | T:Breakout Resistance | -1.73 | -0.7 / -2.8 | -0.035 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |
| 30 | T:Fibonacci Retracement | -2.27 | -1.6 / -2.9 | -0.045 | Tidak menunjukkan keunggulan / Tidak stabil antara IS dan OOS |
| 31 | T:Golden Cross | -2.58 | -0.8 / -4.4 | -0.051 | Tidak menunjukkan keunggulan / Tidak menunjukkan keunggulan |

### Konsistensi IS/OOS (30 baris pertama; yang arahnya berbeda lebih dulu)

| Inst | Metode | Excess WR IS (pp) | Excess WR OOS (pp) | Arah sama? | |WR IS − WR OOS| (pp) |
|---|---|---|---|---|---|
| BTC | T:Breakout Resistance | -2.8 | -2.8 | ya | 0.0 |
| BTC | SMC Setup OB/FVG (muncul) | -0.9 | -0.9 | ya | 0.0 |
| BTC | T:Ascending Triangle | +0.6 | +0.6 | ya | 0.0 |
| XAU | T:Dow Theory | +0.9 | +0.7 | ya | 0.0 |
| XAU | T:Parabolic SAR | +0.6 | +0.6 | ya | 0.1 |
| BTC | T:CCI | -0.5 | -0.6 | ya | 0.1 |
| XAU | T:Elliott Wave | -3.4 | -3.5 | ya | 0.1 |
| BTC | SMC BOS | -2.8 | -2.9 | ya | 0.1 |
| BTC | SMC Liquidity Sweep (arah reversal) | +0.0 | +0.2 | ya | 0.2 |
| BTC | T:Ichimoku Cloud | -0.5 | -0.3 | ya | 0.2 |
| BTC | SMC Setup OB/FVG (harga di zona) | -0.9 | -0.7 | ya | 0.2 |
| XAU | SMC Setup OB/FVG (harga di zona) | -1.9 | -2.1 | ya | 0.2 |
| XAU | T:CCI | +0.6 | +0.4 | ya | 0.3 |
| BTC | OB Entry Confirmed | -0.5 | -0.1 | ya | 0.3 |
| BTC | T:Candlestick Bullish | -0.8 | -0.5 | ya | 0.3 |
| BTC | T:ADX / DI | -1.6 | -2.1 | ya | 0.4 |
| XAU | T:RSI | +0.2 | +0.7 | ya | 0.5 |
| BTC | T:Stochastic | +0.8 | +0.3 | ya | 0.5 |
| XAU | T:Candlestick Bullish | -0.3 | -1.0 | ya | 0.7 |
| XAU | T:MACD | +0.1 | +0.9 | ya | 0.7 |
| BTC | SMC MSS | -0.7 | -1.4 | ya | 0.7 |
| BTC | T:Elliott Wave | +3.9 | +2.9 | ya | 0.9 |
| BTC | T:Dow Theory | -0.8 | -1.8 | ya | 1.0 |
| XAU | SMC Liquidity Sweep (arah reversal) | +1.1 | +0.1 | ya | 1.0 |
| XAU | SMC Setup OB/FVG (muncul) | -2.4 | -1.3 | ya | 1.1 |
| XAU | T:Fibonacci Retracement | -0.4 | -1.6 | ya | 1.2 |
| BTC | T:Inverse Head & Shoulders | -1.2 | -2.5 | ya | 1.4 |
| XAU | BB S6 breakout Asia | +0.1 | +1.2 | ya | 1.4 |
| BTC | T:Double Bottom | -2.0 | -0.5 | ya | 1.5 |
| XAU | SMC CHoCH | -2.5 | -0.8 | ya | 1.6 |

### Metode dengan sampel OOS di bawah ambang (deskriptif, tidak boleh jadi juara)

| Inst | Metode | Trade IS / OOS | WR IS | WR OOS (n putusan) | Baseline OOS | Excess OOS [CI95] | p mentah |
|---|---|---|---|---|---|---|---|
| XAU | BB S2 breakout | 39 / 25 | 44.7% | 56.0% (25) | 49.6% | +6.4 pp [-10.4; +21.7] | 0.417 |
| XAU | BB S5 div AO2+breakout | 30 / 18 | 69.0% | 44.4% (18) | 49.5% | -5.0 pp [-23.4; +17.1] | 0.705 |
| XAU | Harmonic Butterfly (terkonfirmasi) | 25 / 27 | 64.0% | 55.6% (27) | 49.7% | +5.8 pp [-10.2; +19.6] | 0.461 |
| BTC | Harmonic Butterfly (terkonfirmasi) | 36 / 26 | 61.1% | 69.2% (26) | 49.6% | +19.7 pp [+6.4; +34.5] | 0.003 |

Catatan multiplisitas: Butterfly BTCUSD tampak menonjol (p mentah 0.003) tetapi hanya 26 trade OOS; dengan ≈70 uji, p terkoreksi BH ≈ 0.19 (tidak signifikan). Layak diamati lagi pada data lebih panjang, bukan disimpulkan.

## Bagian 7 — Perbandingan Multi-Timeframe

Definisi: struktur TF besar = `analyzeSmc().trend` pada candle HTF **lengkap** (agregasi M5 beku), tersedia sejak penutupan candle HTF terakhir. *Selaras* = arah sinyal sama dengan struktur HTF; *Konflik* = berlawanan. Excess dihitung terhadap baseline pada kondisi keselarasan yang sama; dipooled atas semua metode non-zona (kelompok sinyal saling tumpang-tindih antar metode, sehingga n ini bukan sampel independen; CI memakai blok-minggu).

| Inst | TF | Periode | Selaras: n / excess WR [CI] | Konflik: n / excess WR [CI] | Selaras − Konflik (pp) [CI95] | p |
|---|---|---|---|---|---|---|
| XAU | M15 | SEMUA | 71398 / +0.12 pp [-0.6; +0.8] | 70344 / -0.26 pp [-1.0; +0.5] | +0.38 [-0.8; +1.6] | 0.536 |
| XAU | M15 | OOS | 28800 / +0.36 pp [-0.7; +1.4] | 28560 / -0.08 pp [-1.2; +1.0] | +0.45 [-1.5; +2.4] | 0.642 |
| XAU | H1 | SEMUA | 70352 / -0.31 pp [-1.1; +0.5] | 71238 / +0.19 pp [-0.6; +0.9] | -0.50 [-1.8; +0.8] | 0.517 |
| XAU | H1 | OOS | 28394 / +0.15 pp [-1.1; +1.3] | 28915 / +0.14 pp [-1.0; +1.3] | +0.01 [-2.1; +2.3] | 0.988 |
| XAU | H4 | SEMUA | 67383 / -0.36 pp [-1.2; +0.5] | 67220 / +0.15 pp [-0.7; +1.1] | -0.52 [-2.0; +1.1] | 0.522 |
| XAU | H4 | OOS | 28640 / -0.29 pp [-1.5; +1.0] | 28662 / +0.62 pp [-0.6; +1.9] | -0.90 [-3.2; +1.5] | 0.443 |
| BTC | M15 | SEMUA | 107320 / -0.72 pp [-1.2; -0.2] | 107087 / -0.20 pp [-0.8; +0.4] | -0.52 [-1.5; +0.5] | 0.334 |
| BTC | M15 | OOS | 43283 / -1.32 pp [-2.1; -0.5] | 43272 / -0.16 pp [-1.1; +0.7] | -1.16 [-2.6; +0.4] | 0.144 |
| BTC | H1 | SEMUA | 106649 / -0.62 pp [-1.3; +0.0] | 107635 / -0.27 pp [-1.0; +0.4] | -0.36 [-1.6; +0.9] | 0.536 |
| BTC | H1 | OOS | 43108 / -1.12 pp [-2.1; -0.1] | 43431 / -0.33 pp [-1.2; +0.5] | -0.79 [-2.5; +0.9] | 0.400 |
| BTC | H4 | SEMUA | 104208 / -0.56 pp [-1.2; +0.1] | 104075 / -0.35 pp [-1.0; +0.4] | -0.20 [-1.4; +1.0] | 0.677 |
| BTC | H4 | OOS | 43342 / -0.98 pp [-1.9; -0.0] | 43184 / -0.50 pp [-1.3; +0.3] | -0.48 [-2.2; +1.2] | 0.576 |

Per metode (hanya metode kunci; OOS):

| Inst | Metode | TF | WR semua (OOS) | WR selaras (n) | WR konflik (n) | Baseline selaras/konflik |
|---|---|---|---|---|---|---|
| XAU | SMC BOS | M15 | 50.1% | 50.1% (710) | 50.0% (309) | 49.9% / 49.6% |
| XAU | SMC BOS | H1 | 50.1% | 50.1% (532) | 50.0% (487) | 50.0% / 49.6% |
| XAU | SMC BOS | H4 | 50.1% | 49.5% (525) | 50.6% (494) | 50.0% / 49.6% |
| XAU | SMC CHoCH | M15 | 48.8% | 51.8% (391) | 47.2% (643) | 49.8% / 49.6% |
| XAU | SMC CHoCH | H1 | 48.8% | 50.6% (478) | 47.5% (556) | 49.8% / 49.5% |
| XAU | SMC CHoCH | H4 | 48.8% | 49.9% (516) | 48.0% (518) | 49.9% / 49.4% |
| BTC | SMC BOS | M15 | 46.8% | 47.1% (1040) | 45.8% (480) | 49.7% / 49.7% |
| BTC | SMC BOS | H1 | 46.8% | 45.7% (809) | 48.0% (713) | 49.7% / 49.7% |
| BTC | SMC BOS | H4 | 46.8% | 46.3% (746) | 47.2% (775) | 49.8% / 49.6% |
| BTC | SMC CHoCH | M15 | 48.0% | 46.5% (602) | 48.7% (1006) | 49.7% / 49.7% |
| BTC | SMC CHoCH | H1 | 48.0% | 47.6% (745) | 48.0% (863) | 49.7% / 49.7% |
| BTC | SMC CHoCH | H4 | 48.0% | 46.7% (802) | 49.0% (806) | 49.7% / 49.6% |

**Kesimpulan MTF:** tidak ada bukti bahwa keselarasan M5 dengan M15/H1/H4 meningkatkan win rate; konflik arah juga tidak meningkatkan risiko pembalikan secara terukur.

### Kondisi volatilitas (pooled semua metode; tercile ATR/close dari IS, dibekukan)

| Inst | Rezim volatilitas | Periode | n trade (semua metode, pooled) | Excess WR [CI95] | Excess ExpR [CI95] |
|---|---|---|---|---|---|
| XAU | Rendah | SEMUA | 46396 | +0.18 pp [-0.6; +0.9] | +0.003 [-0.012; +0.018] |
| XAU | Rendah | OOS | 22090 | +0.73 pp [-0.4; +1.7] | +0.014 [-0.008; +0.033] |
| XAU | Normal | SEMUA | 43244 | -0.09 pp [-0.7; +0.5] | -0.002 [-0.014; +0.010] |
| XAU | Normal | OOS | 17816 | -0.05 pp [-0.9; +0.9] | -0.002 [-0.019; +0.018] |
| XAU | Tinggi | SEMUA | 36442 | -0.63 pp [-1.3; +0.0] | -0.013 [-0.027; +0.001] |
| XAU | Tinggi | OOS | 11276 | -1.12 pp [-2.5; +0.2] | -0.023 [-0.050; +0.003] |
| BTC | Rendah | SEMUA | 69829 | -0.22 pp [-0.8; +0.4] | -0.005 [-0.015; +0.007] |
| BTC | Rendah | OOS | 30978 | -0.65 pp [-1.4; +0.2] | -0.013 [-0.029; +0.004] |
| BTC | Normal | SEMUA | 60174 | -0.98 pp [-1.6; -0.3] | -0.019 [-0.032; -0.007] |
| BTC | Normal | OOS | 23011 | -1.45 pp [-2.2; -0.6] | -0.029 [-0.044; -0.012] |
| BTC | Tinggi | SEMUA | 58343 | -0.31 pp [-0.9; +0.3] | -0.006 [-0.018; +0.005] |
| BTC | Tinggi | OOS | 22114 | -0.18 pp [-1.4; +0.9] | -0.004 [-0.027; +0.018] |

## Bagian 8 — Combination Test

**Tidak dijalankan.** Aturan instruksi: kombinasi hanya bila single method memberi alasan. Tidak ada metode dengan bukti memadai maupun yang "menarik" di OOS yang layak dipasangkan; menjalankan kombinasi hanya akan menambah uji tanpa dasar (risiko data mining). Hasilnya: belum diuji, bukan gagal.

## Bagian 9 — Grafik

![Ranking win rate](g1_ranking_winrate.png)
![Ranking expectancy](g2_ranking_expectancy.png)
![Ranking Profit Factor](g3_ranking_pf.png)
![IS vs OOS](g4_is_vs_oos.png)
![Ekuitas metode utama](g5_equity.png)
![Distribusi hasil](g6_distribusi.png)

Warna: hijau = bukti memadai, oranye = eksploratori, ungu = tidak stabil IS/OOS, merah = signifikan lebih buruk dari acak, abu pucat = tidak dapat diuji, abu = tidak menunjukkan keunggulan.

## Bagian 10 — Kesimpulan dan Rekomendasi

1. **Metode paling menjanjikan:** tidak ada yang terbukti. Yang tampak tertinggi (OB Entry Confirmed, Inverse H&S di XAU; Harmonic Butterfly, BB S2/S5 di BTC) memiliki sampel kecil atau tidak stabil IS/OOS dan tidak signifikan setelah koreksi.
2. **Metode tidak terbukti:** seluruh teori indikator, verdict ≥60%, sweep/BOS/CHoCH/MSS, setup OB/FVG mentah, FVG/IFVG/OB sebagai event zona, divergence RSI/AO, dan MTF alignment. Beberapa metode di BTCUSD (MACD, Fibonacci, BOS, OB zona) **signifikan lebih buruk dari entri acak** pada protokol ini.
3. **Pertanyaan 1–7 instruksi:** (1) paling akurat arah: tidak ada yang berbeda nyata dari ~50% (lihat tabel akurasi); (2) win rate tertinggi: lihat Bagian 5–6, tanpa pemenang terbukti; (3) expectancy terbaik: ≤ +0.12 R, tidak signifikan; (4) konsistensi lintas instrumen: rendah; (5) volatilitas: tidak ada rezim yang konsisten; (6) kombinasi: belum diuji; (7) tanpa nilai prediktif: mayoritas metode.
4. **Keterbatasan:** satu tahun data Deriv API; protokol seragam 1 ATR/1 ATR pada M5 sangat dipengaruhi noise (win rate ≈50% secara struktural) dan tidak mewakili cara tiap metode dipakai (zona, SL/TP rencana sendiri, gerbang tambahan, setup "SIAP" yang tak dapat diuji); tanpa biaya; sampel independen terbatas pada 53 minggu; teori dihitung dengan jendela 1000 candle (bukan seluruh data aplikasi); audit kestabilan prefix hanya untuk SMC; MTF memakai agregasi M5 dan satu definisi struktur.
5. **Layak diteliti lebih lanjut (bukan rekomendasi implementasi):** Harmonic Butterfly dan Bollinger S2/S5 (sampel kecil, perlu data lebih panjang atau MT5); evaluasi metode dengan rencana entry/SL/TP aslinya (bukan protokol seragam); horizon dan ukuran risiko lain; validasi di MT5. Tidak ada perubahan aplikasi yang direkomendasikan dari hasil ini.

## Berhenti

Sesuai instruksi: tidak ada optimasi lanjutan, perubahan aplikasi, APK, integrasi, atau penelitian baru. Menunggu evaluasi Anda.

File pendukung: `hasil_semua_metode.csv` (seluruh statistik per metode/instrumen/periode), `g1`–`g6` PNG, skrip `tools/rank_py/`, ekstraktor `tools/rank_signals_test.dart`, data sinyal `t_*.txt`, `ev_*.txt`, `htf_*.txt`.
