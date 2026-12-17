# ORB 3 Jam + Konfirmasi SMC — Laporan Backtest (XAUUSD)

Branch riset `research/orb-3h-smc` · data: snapshot beku `m5_XAUUSD_raw.csv.gz` (tanpa data baru) · baseline ORB 3h 09:00–12:00 WITA tidak diubah · `lib/`, `main`, APK, sinyal: **tidak disentuh**.

## 0. Ringkasan (baca ini dulu)

- **Tidak ada fitur SMC yang terbukti meningkatkan kualitas entry ORB 3 jam.** Tidak satu pun dari 4 hipotesis primer lolos koreksi (p-BH = 1.00 untuk B, C, D; E tak dapat diuji).
- Dengan definisi pre-entry baku (fitur terbentuk sejak awal range sampai candle tertutup terakhir sebelum trigger), fitur **hampir selalu ada**: Displacement 89%, CHoCH 84%, Sweep 81%, FVG 99% dari trade. Filter hanya membuang 0–19% trade, jadi hasilnya nyaris sama dengan baseline.
- Perbaikan angka pada C dan D (Exp +6.80 → +7.9/+7.8 pts, PF 1.47 → 1.54) **berada di dalam ketidakpastian**: selisih fitur-vs-tanpa-fitur CI95 mencakup 0 dan p mentah 0.39–0.77. Gain kecil itu mudah dijelaskan oleh pembuangan trade lemah acak.
- Versi eksploratori "fitur terbentuk ≤6 bar sebelum trigger" tidak konsisten (tanda selisih berubah antar fitur dan antara SEMUA/OOS).
- Fitur "displacement candle" mandiri **belum tersedia** di mesin SMC; tidak dibuat proxy.
- Pengujian post-breakout (entry tertunda setelah konfirmasi) **belum dijalankan** (butuh persetujuan; lihat §3).
- Semua hasil OOS **eksploratori**: OOS hanya 22 minggu (≈ sampel independen efektif), jauh di bawah 100.

## 1. Audit ketersediaan fitur SMC (kode `lib/smc.dart`, `mtf.dart`, `confluence.dart`, `zonectx.dart`; hanya dibaca)

| Fitur yang diminta | Sumber di mesin yang ADA | Status |
|---|---|---|
| A Displacement | Tidak ada detektor candle displacement mandiri. Hanya metadata pada `SmcBreak` (`displacement` = body ≥1.0 ATR & rasio body ≥0.6 & searah, atau FVG ≥0.15 ATR) dan kualitas FVG | **Candle displacement mandiri: belum tersedia.** Dipakai: displacement *pada break* (bos/choch), apa adanya |
| B MSS/CHoCH | `Smc.allBreaks`: `kind` (init/bos/choch), `isMss` (= choch & displacement), `confirmedAt` | Tersedia |
| C Liquidity sweep | `Smc.liqEvents` (`isSweep`, `reversalBull`, `eventIdx`, `confirmedAt`) | Tersedia, dengan batas: hanya event dalam 60 candle terakhir (`sweepLookback`) |
| D FVG | `SmcZone` kind `FVG` di `Smc.hist` (indeks tengah/ketiga, lo/hi, `quality`) | Tersedia; pemindaian 400 candle terakhir; ambang (avgR, minGap) dinormalisasi pada jendela terakhir |

Mesin dipanggil **apa adanya** (parameter default, jendela 1500 candle seperti app; internal menganalisis 600 terakhir) lewat tes riset Dart di CI (`tools/orb_smc_features_test.dart`, hanya mengimpor `package:saham_teori/smc.dart`). Tidak ada perubahan pada mesin. Tidak ada kebutuhan perubahan kode produksi.

Pemetaan ke label grup di instruksi: kandidat A (displacement) → grup B; kandidat B (MSS/CHoCH) → grup C; kandidat C (sweep) → grup D; kandidat D (FVG) → grup E.

## 2. Definisi grup (semua pre-entry, searah breakout)

Jendela: dari awal range (01:00 UTC = 09:00 WITA) sampai **candle tertutup terakhir sebelum candle trigger**. `analyzeSmc` dipanggil hanya pada candle sampai titik itu (prefix, tanpa data setelahnya).

- **A** baseline: semua trade ORB 3h (255 trade dari 259 sesi valid).
- **B +Displacement**: ada break dengan `displacement=true` dan arah = arah breakout, dan displacement sudah terkonfirmasi (`confirmedAt`) sebelum trigger.
- **C +CHoCH**: ada break `kind=choch` searah breakout. (MSS searah dilaporkan deskriptif.)
- **D +Sweep**: ada sweep dengan `reversalBull` = arah breakout (sweep likuiditas sisi berlawanan lalu pembalikan searah breakout), terkonfirmasi sebelum trigger. (Sweep reversal berlawanan arah breakout: deskriptif.)
- **E +FVG**: ada FVG searah breakout yang terbentuk (candle ketiga tertutup) sebelum trigger.
- **F kombinasi**: **tidak dijalankan** (B–E tidak cukup menarik).

Setiap fitur dicatat dengan waktu terbentuk dan waktu pertama diketahui (`features_log.txt.gz`). Jarak median fitur terakhir ke trigger: B 12 bar, C 18, D 18, E 6 (bar M5).

## 3. Pre-entry vs post-breakout

- **Pre-entry (diuji):** semua grup di atas. Fitur terbentuk dan diketahui sebelum candle trigger dibuka; dipakai hanya sebagai filter (trade dilewati atau diambil), entry/SL/biaya identik dengan baseline.
- **Post-breakout (TIDAK diuji):** fitur yang baru terbentuk setelah trigger tidak dipakai sebagai filter. Eksperimen entry tertunda setelah konfirmasi (harga entry aktual, SL, biaya, risiko keterlambatan) **belum dikerjakan**; perlu persetujuan karena menambah aturan eksekusi.

## Prevalensi fitur pre-entry (dalam 255 trade baseline)

| Fitur | n trade dgn fitur | % | median jarak ke trigger (bar M5) |
|---|---|---|---|
| B +Displacement | 227 | 89.0% | 12 |
| C +CHoCH | 215 | 84.3% | 18 |
| D +Sweep | 206 | 80.8% | 18 |
| E +FVG | 253 | 99.2% | 6 |
| (deskriptif) MSS searah | 155 | 60.8% | - |
| (deskriptif) Sweep dengan reversal berlawanan arah breakout | 250 | 98.0% | - |

## Hasil per grup — SEMUA (biaya CM, 255 trade baseline)

| Grup | Trade | BUY/SELL | WR | Exp (pts) | Exp (%Open) | Exp (R) | PF | MaxDD | Rata2 menang / kalah | SL | Kembali ke range | CI95 blok-minggu (pts) | Minggu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| A baseline ORB 3h (disaring 0) | 255 | 124/131 | 49.8% | +6.80 | +0.159% | +0.236 | 1.47 | 279.7 | 42.9 / -29.0 | 33% | 94% | [+2.0; +11.7] | 53 |
| B +Displacement (disaring 28) | 227 | 111/116 | 49.8% | +7.12 | +0.164% | +0.217 | 1.50 | 293.6 | 43.2 / -28.6 | 33% | 93% | [+1.7; +12.5] | 53 |
| C +CHoCH (disaring 40) | 215 | 103/112 | 51.6% | +7.91 | +0.184% | +0.267 | 1.54 | 334.2 | 43.5 / -30.0 | 32% | 93% | [+2.4; +13.5] | 53 |
| D +Sweep (disaring 49) | 206 | 100/106 | 51.0% | +7.76 | +0.182% | +0.256 | 1.54 | 300.6 | 43.3 / -29.1 | 33% | 94% | [+2.3; +13.3] | 53 |
| E +FVG (disaring 2) | 253 | 123/130 | 49.8% | +6.67 | +0.157% | +0.229 | 1.46 | 279.7 | 42.7 / -29.1 | 33% | 94% | [+1.8; +11.5] | 53 |

## Hasil per grup — IS (biaya CM, 152 trade baseline)

| Grup | Trade | BUY/SELL | WR | Exp (pts) | Exp (%Open) | Exp (R) | PF | MaxDD | Rata2 menang / kalah | SL | Kembali ke range | CI95 blok-minggu (pts) | Minggu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| A baseline ORB 3h (disaring 0) | 152 | 78/74 | 47.4% | +5.65 | +0.125% | +0.226 | 1.34 | 279.7 | 46.9 / -31.4 | 36% | 93% | [-1.0; +11.7] | 32 |
| B +Displacement (disaring 18) | 134 | 70/64 | 46.3% | +5.85 | +0.125% | +0.202 | 1.36 | 293.6 | 47.9 / -30.4 | 35% | 93% | [-1.7; +13.3] | 32 |
| C +CHoCH (disaring 26) | 126 | 63/63 | 49.2% | +6.84 | +0.148% | +0.266 | 1.41 | 334.2 | 48.2 / -33.2 | 36% | 92% | [-0.6; +13.9] | 32 |
| D +Sweep (disaring 25) | 127 | 65/62 | 48.8% | +7.14 | +0.157% | +0.248 | 1.45 | 300.6 | 47.3 / -31.1 | 35% | 93% | [-0.4; +14.3] | 32 |
| E +FVG (disaring 2) | 150 | 77/73 | 47.3% | +5.41 | +0.120% | +0.213 | 1.33 | 279.7 | 46.5 / -31.5 | 36% | 93% | [-1.2; +11.5] | 32 |

## Hasil per grup — OOS (biaya CM, 103 trade baseline)

| Grup | Trade | BUY/SELL | WR | Exp (pts) | Exp (%Open) | Exp (R) | PF | MaxDD | Rata2 menang / kalah | SL | Kembali ke range | CI95 blok-minggu (pts) | Minggu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| A baseline ORB 3h (disaring 0) | 103 | 46/57 | 53.4% | +8.50 | +0.210% | +0.251 | 1.73 | 158.7 | 37.7 / -25.0 | 28% | 95% | [+1.1; +16.2] | 22 |
| B +Displacement (disaring 10) | 93 | 41/52 | 54.8% | +8.94 | +0.221% | +0.239 | 1.78 | 158.7 | 37.3 / -25.5 | 29% | 95% | [+1.1; +17.1] | 22 |
| C +CHoCH (disaring 14) | 89 | 40/49 | 55.1% | +9.43 | +0.233% | +0.268 | 1.84 | 127.0 | 37.5 / -24.9 | 26% | 96% | [+1.3; +18.4] | 21 |
| D +Sweep (disaring 24) | 79 | 35/44 | 54.4% | +8.75 | +0.223% | +0.268 | 1.75 | 113.5 | 37.5 / -25.6 | 29% | 95% | [+0.3; +17.6] | 22 |
| E +FVG (disaring 0) | 103 | 46/57 | 53.4% | +8.50 | +0.210% | +0.251 | 1.73 | 158.7 | 37.7 / -25.0 | 28% | 95% | [+1.1; +16.2] | 22 |

Referensi ORB 15 menit (aturan sama, tak diubah): n=259, exp=+5.75 pts, expR=+0.482, PF=1.45, MaxDD=349.7

## Sensitivitas biaya (Exp pts / PF), semua periode

| Grup | CL | CM | CH |
|---|---|---|---|
| A baseline ORB 3h | +7.10 / 1.49 | +6.80 / 1.47 | +6.30 / 1.43 |
| B +Displacement | +7.42 / 1.52 | +7.12 / 1.50 | +6.62 / 1.45 |
| C +CHoCH | +8.21 / 1.57 | +7.91 / 1.54 | +7.41 / 1.50 |
| D +Sweep | +8.06 / 1.57 | +7.76 / 1.54 | +7.26 / 1.50 |
| E +FVG | +6.97 / 1.48 | +6.67 / 1.46 | +6.17 / 1.42 |

## Kontras fitur vs tanpa-fitur (di dalam trade baseline yang sama; Exp pts CM)

| Fitur | Periode | n ada | n tidak | Exp ada | Exp tidak | Selisih | CI95 blok-minggu selisih | p permutasi | p-BH (4 hipotesis, SEMUA) |
|---|---|---|---|---|---|---|---|---|---|
| B +Displacement | SEMUA | 227 | 28 | +7.12 | +4.27 | +2.84 | [-14.5; +21.1] | 0.766 | 1.000 |
| C +CHoCH | SEMUA | 215 | 40 | +7.91 | +0.85 | +7.06 | [-5.5; +19.2] | 0.391 | 1.000 |
| D +Sweep | SEMUA | 206 | 49 | +7.76 | +2.78 | +4.98 | [-6.0; +17.7] | 0.513 | 1.000 |
| E +FVG | SEMUA | sampel terlalu kecil |
| B +Displacement | IS | 134 | 18 | +5.85 | +4.23 | +1.62 | [-23.6; +30.2] | 0.902 | - |
| C +CHoCH | IS | 126 | 26 | +6.84 | -0.09 | +6.93 | [-10.3; +22.7] | 0.547 | - |
| D +Sweep | IS | 127 | 25 | +7.14 | -1.91 | +9.06 | [-6.2; +27.7] | 0.437 | - |
| E +FVG | IS | sampel terlalu kecil |
| B +Displacement | OOS | 93 | 10 | +8.94 | +4.36 | +4.58 | [-13.4; +22.6] | 0.727 | - |
| C +CHoCH | OOS | 89 | 14 | +9.43 | +2.61 | +6.82 | [-13.6; +27.0] | 0.551 | - |
| D +Sweep | OOS | 79 | 24 | +8.75 | +7.67 | +1.08 | [-14.4; +19.3] | 0.908 | - |
| E +FVG | OOS | sampel terlalu kecil |

### Sensitivitas eksploratori: fitur terbentuk ≤6 bar M5 (30 menit) sebelum trigger — SEMUA / OOS (p mentah, tanpa koreksi)

| Fitur | n ada | % | Exp ada | Exp tidak | Selisih | CI95 | p (SEMUA) | selisih OOS (n ada OOS) |
|---|---|---|---|---|---|---|---|---|
| B +Displacement ≤6 bar | 75 | 29% | +9.14 | +5.83 | +3.32 | [-10.2; +18.6] | 0.624 | -12.97 (28) |
| C +CHoCH ≤6 bar | 41 | 16% | +4.42 | +7.26 | -2.84 | [-18.6; +12.6] | 0.729 | +2.00 (20) |
| D +Sweep ≤6 bar | 27 | 11% | +2.93 | +7.26 | -4.33 | [-19.7; +11.5] | 0.653 | -24.68 (7) |
| E +FVG ≤6 bar | 129 | 51% | +5.13 | +8.51 | -3.38 | [-15.0; +8.4] | 0.586 | -5.98 (63) |

### Deskriptif (bukan hipotesis primer, tanpa koreksi): MSS searah; sweep berlawanan arah

- MSS searah: n ada 155, tidak 100, Exp +9.37 vs +2.82, selisih +6.55 (CI [-6.3; +20.3], p=0.286)
- Sweep dengan reversal berlawanan arah breakout: n ada 250, tidak 5, Exp +7.40 vs -23.17, selisih +30.57 (CI [+15.8; +45.4], p=0.145)

## Independensi

- Trade maksimal 1 per hari; minggu berbeda pada baseline: 53 (SEMUA), 22 (OOS). Autokorelasi lag-1 P&L harian baseline: -0.168. Sampel independen efektif ≈ jumlah minggu (blok bootstrap), jauh < 100 pada OOS → semua hasil OOS **eksploratori**.

## Keputusan lanjutan

Fitur "menarik" (p-BH<0.10, selisih OOS>0, Exp OOS subset > baseline): TIDAK ADA → robustness bulan/BUY-SELL dan grup F tidak dijalankan (sesuai instruksi: hanya bila menarik).

## Cek look-ahead (sampel 85 trade)

- Prefix diperpanjang +36 candle: breaks (displacement/CHoCH/MSS) identik pada 85/85; selisih terdapat pada fvgs/sweeps (kedua arah).
## Grafik

- `ORB_3H_SMC_equity.png`: ekuitas kumulatif **semua** grup A–E (garis putus = batas IS/OOS).
- `ORB_3H_SMC_perbandingan.png`: Expectancy, PF, MaxDD, dan jumlah trade tersisa (SEMUA/IS/OOS).

## Interpretasi

1. **Jumlah trade vs perbaikan.** C membuang 40 trade (16%) untuk menaikkan Exp +1.1 pts; D membuang 49 trade (19%) untuk +1.0 pts. Total P&L (pts × trade) justru turun: baseline 255×6.80 ≈ 1.734 pts; C 215×7.91 ≈ 1.700; D 206×7.76 ≈ 1.599. Artinya filter membuang trade yang rata-rata positif dan tidak memperbaiki hasil total.
2. **Drawdown.** MaxDD naik pada B (293.6) dan C (334.2) dibanding baseline (279.7); hanya D menurun di OOS (113.5 vs 158.7) dengan 24 trade dibuang, namun OOS ini eksploratori (22 minggu).
3. **IS/OOS.** Arah perbaikan C/D sama di IS dan OOS, tetapi CI selisih lebar dan mencakup 0 pada keduanya. B hampir tidak berubah. E tidak menyaring apa pun (2 trade).
4. **Kontras sweep.** 250 dari 255 trade punya sweep dengan reversal berlawanan arah breakout, jadi fitur itu tidak diskriminatif.
5. **Ketergantungan.** Satu trade per hari, autokorelasi lag-1 −0.17; sampel independen efektif ≈ 53 minggu (SEMUA), 22 (OOS). Tidak ada bukti cukup untuk menyatakan sebuah filter lebih baik.

## Cek look-ahead

- Fitur dihitung dari prefix yang berakhir di candle tertutup terakhir sebelum trigger; tidak ada data setelahnya yang dimuat ke mesin.
- Displacement hanya dihitung bila `confirmedAt` ≤ batas itu (jalur FVG-displacement bisa dikonfirmasi satu candle setelah break).
- Stabilitas prefix (85 trade, prefix diperpanjang +36 candle): break/displacement/CHoCH/MSS identik pada 85/85. FVG dan sweep berbeda pada sebagian trade, di kedua arah (ada yang hilang dan ada yang muncul pada prefix panjang). Penyebabnya sifat mesin: ambang FVG (avgR, minGap) dan retensi sweep (60 candle) dihitung ulang pada jendela terakhir, jadi isinya bergantung pada titik snapshot. Versi prefix pendek hanya melihat data sampai sebelum trigger, jadi bebas look-ahead dengan konstruksi; perbedaan itu bukan kebocoran, tetapi berarti fitur FVG/sweep sedikit bergantung pada titik analisis (juga di app).
- Kebijakan intrabar identik dengan baseline (konservatif; kedua level tersentuh dalam satu bar = rugi 1R).

## Keterbatasan data dan eksekusi

- Data API Deriv (bukan MT5), biaya skenario CL/CM/CH asumsi; hasil berlabel INDIKATIF. Video sumber ORB 3 jam tidak tersedia; aturan non-instruksi adalah asumsi.
- Sampel kecil: 255 trade, 53 minggu; OOS 103 trade, 22 minggu. Fitur hampir selalu ada karena jendela tiga jam, sehingga daya uji rendah.
- Jendela pre-entry baku (sejak awal range) adalah pilihan saya; varian ≤6 bar hanya sensitivitas eksploratori. Kedua varian tidak dipakai untuk memilih parameter.
- Sweep dibatasi 60 candle terakhir oleh mesin; displacement mandiri tidak tersedia.
- Koreksi multiplisitas: BH atas 4 hipotesis primer (B–E). Varian ≤6 bar dan MSS/sweep berlawanan: deskriptif tanpa koreksi.

## Kesimpulan

**Fitur dengan indikasi manfaat:** CHoCH searah (C) dan Sweep searah (D) menunjukkan kenaikan Exp dan PF yang kecil dan konsisten arahnya di IS dan OOS, tetapi tidak signifikan, dengan CI lebar dan trade yang dibuang sebanding dengan gain (total P&L turun). Ini **bukan** bukti manfaat.
**Fitur tanpa indikasi manfaat:** Displacement (B) dan FVG (E) praktis identik dengan baseline; varian ≤6 bar tidak konsisten.
Berdasarkan data ini, konfirmasi SMC belum terbukti meningkatkan kualitas ORB 3 jam. Tidak ada klaim edge.

## Berhenti

Sesuai instruksi, penelitian berhenti di sini: tidak ada kombinasi lanjutan, tidak ada perubahan app, tidak ada sinyal baru, tidak ada integrasi ORB–SMC. Menunggu persetujuan Anda.

File: `tools/orb_py/orb3h_lib.py`, `orb3h_smc_analyze.py`, `tools/orb_smc_features_test.dart`, `.github/workflows/orb_smc.yml`, `tools/orb_data/hasil_3h_smc/`.
