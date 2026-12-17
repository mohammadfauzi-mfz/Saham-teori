# SMC STATISTICAL RESEARCH — PHASE 1
Penelitian statistik komponen SMC yang sudah ada di Saham Teori, XAUUSD dan BTCUSD (M5).
Branch riset `research/smc-phase1`. `lib/`, `main`, APK, sinyal: **tidak disentuh**. Semua hasil berlabel **data Deriv API** (bukan MT5).

## Ringkasan eksekutif

1. **Fitur SMC mana yang memiliki nilai informasi?** **Tidak ada yang terbukti** pada Tahap 1. Untuk 16 hipotesis primer (Sweep, BOS, CHoCH, FVG × bull/bear × XAU/BTC; h=10 candle M5), excess return terhadap kontrol strata berkisar −0.15 sampai +0.07 ATR, semua CI95 blok-minggu mencakup 0, p-BH terkecil 0.81.
2. **Fitur mana yang tidak terbukti?** Semuanya: Sweep (reversal), BOS (continuation), CHoCH/MSS (arah struktur baru), FVG (arah gap). P(searah) event 44–53% dan berdekatan dengan kontrol (49–51%). Ini bukan bukti bahwa fitur tidak berguna, melainkan **tidak ada bukti informasi tambahan** pada resolusi dan sampel ini.
3. **Pada rezim apa fitur bekerja lebih baik?** **Belum dapat disimpulkan**: Tahap 3 tidak dijalankan karena Tahap 1 tidak memberi alasan (instruksi: lanjut hanya bila ada alasan).
4. **Apakah MTF memberi informasi tambahan?** **Belum diuji** (Tahap 4 tidak dijalankan; M15/H1/H4 perlu diagregasi dari M5).
5. **Seberapa kuat bukti OOS?** Lemah/eksploratori. OOS ≈ 21 minggu independen efektif; tidak ada efek IS yang bertahan di OOS. Satu-satunya sinyal IS (XAU CHoCH bull, −0.249 ATR, p=0.004) menjadi −0.005 di OOS dan berarah **negatif**.
6. **Apa yang belum dapat disimpulkan?** Tahap 2–5 (kombinasi, rezim, MTF, Monte Carlo); event di luar 4 tipe (IFVG, OB); horizon di luar 5–20 candle; efek pada timeframe lebih tinggi; dan apakah fitur berguna sebagai **konteks** (bukan prediktor arah). Data hanya ~1 tahun API Deriv.

Tidak ada klaim edge. Hasil negatif adalah hasil sah.

## 1. Data

Lihat `SMC_DATA_AUDIT.md`. XAUUSD: 70.037 candle valid (2025-12-15 s/d 2026-12-17), BTCUSD: 105.069 candle valid (2025-12-17 s/d 2026-12-17). Karantina: duplikat konflik 1+1, tak sejajar 26+14, tidak ada OHLC tak valid. Hanya M5 tersedia; tidak ada data baru ditarik. IS/OOS 60/40 kronologis dibekukan (XAU 2026-07-24 13:15 UTC; BTC 2026-07-24 09:35 UTC).

## 2. Audit ketersediaan fitur (dibaca dari `lib/smc.dart` dkk., tanpa perubahan)

| Fitur | Definisi mesin | Pembentukan, waktu diketahui | Arah / indeks | Berubah saat data diperpanjang? | Status |
|---|---|---|---|---|---|
| Liquidity sweep | `Smc.liqEvents` (`isSweep`): level EQ/swing/harian disapu wick; `kind` fast (konfirmasi di candle breach) atau slow (close kembali di dalam jendela) | `eventIdx` = candle breach pertama, `confirmedAt` = candle konfirmasi; ID stabil berbasis waktu | `reversalBull` (sweep low → bull) | Sangat stabil di dalam retensi; hanya event dalam **60 candle** terakhir terlihat (retensi) | **Tersedia** |
| BOS | `SmcBreak.kind=bos`: close melewati swing pivot (k=3) searah tren | candle penembus `to`; diketahui saat close `to` | `bull` / `to` | Stabil; hilang hanya dekat batas jendela 600 candle | **Tersedia** |
| CHoCH | `SmcBreak.kind=choch`: break berlawanan tren sebelumnya | idem | idem | idem | **Tersedia** |
| MSS | `isMss` = CHoCH + displacement (body ≥1.0 ATR, body/range ≥0.6, searah; atau break meninggalkan FVG ≥0.15 ATR) | diketahui di `confirmedAt` (= `to`, atau `to+1` jalur FVG) | idem | Stabil | **Tersedia** (subset CHoCH) |
| FVG | gap 3 candle, candle tengah range ≥0.8 rata-rata, gap > `minGap`; `Smc.hist` memuat semua gap dengan status | candle ketiga `brk`; **tetapi** ambang dinormalisasi pada jendela, sehingga sebagian FVG baru muncul beberapa candle setelah terbentuk | `bull` / `brk` | **Tidak stabil**: ±20% FVG ditemukan terlambat; ±13% event berubah/hilang di luar retensi | **Tersedia, dengan catatan** |
| IFVG | `SmcZone` kind IFVG (`invIdx` = candle inversi) | diketahui di `invIdx` | `bull` | tidak diuji | **Tersedia, tidak diuji** (di luar 4 event Tahap 1) |
| Displacement mandiri | Tidak ada detektor candle displacement; hanya metadata pada break (dipakai di MSS) | — | — | — | **Belum tersedia** (tidak dibuat proxy) |

Tidak ada kebutuhan perubahan mesin produksi.

## 3. Metodologi dan hasil Tahap 1

Rinci di `SMC_EVENT_STUDY.md` (definisi, kontrol strata, bootstrap blok-minggu, BH 16 hipotesis, IS/OOS, h=5/10/20, MFE/MAE) dan grafik 1–4.

Jumlah event mentah yang dipakai (h=10, arah dipisah): XAU Sweep 3.624/3.476 (bull/bear), BOS 1.215/1.295, CHoCH 1.246/1.246, FVG 6.018/5.850; BTC Sweep 5.364/5.323, BOS 1.900/1.931, CHoCH 1.986/1.994, FVG 9.855/9.871. Setelah menghilangkan tumpang-tindih (jarak ≥10 candle) jumlahnya turun 1–50% (terbesar pada FVG dan Sweep), dan seluruh sampel hanya mencakup 53 minggu, jadi sampel independen efektif jauh lebih kecil daripada jumlah event.

Hasil singkat: tabel primer di `SMC_EVENT_STUDY.md`; semua CI95 mencakup 0; p-BH ≥ 0.81; IS/OOS tidak konsisten; h=5/20 dan MFE/MAE tidak menunjukkan pola konsisten.

## 4. Audit look-ahead dan stabilitas

Rinci di `SMC_LOOKAHEAD_AUDIT.md`. Ringkas: pengukuran memakai snapshot kausal per candle (tidak ada data setelah event yang dimuat) dan titik awal = waktu pertama diketahui. Stabilitas: sweep, BOS, CHoCH, MSS stabil (≤0.7% event berubah di luar retensi jendela). **FVG tidak stabil**: ±20% FVG baru dikenali setelah candle pembentuk (ambang bergantung jendela), dan ±13% berubah atau hilang di luar retensi saat data diperpanjang. Implikasi: FVG di app bisa berbeda dari FVG yang tampak waktu itu; hasil event study FVG mengukur FVG sebagaimana **diketahui kausal**, bukan sebagaimana tampak pada grafik historis.

## 5. Tahap 2–5: tidak dijalankan

Sesuai instruksi (lanjut hanya jika hasil sebelumnya memberi alasan) dan pilihan cakupan Anda (Tahap 1 + audit): Tahap 1 tidak memberi alasan statistik, sehingga **Tahap 2 (kombinasi), 3 (rezim), 4 (MTF) dan 5 (Monte Carlo) tidak dikerjakan**, termasuk grafik 5–7. Monte Carlo tidak layak dilakukan karena tidak ada kelompok dengan bukti prediktif.

## 6. Keterbatasan

- Data Deriv API (bukan MT5), sekitar 1 tahun; 53 minggu.
- Kontrol sederhana (24 sel); event SMC tidak independen satu sama lain (FVG menyertai break).
- Horizon M5 pendek (5–20 candle) dan definisi arah mengikuti hipotesis tiap fitur; arah/horizon lain tidak diuji.
- Event hanya yang dilaporkan mesin dalam retensinya (sweep 60 candle, jendela 600–700 candle).
- Klasifikasi penyebab ketidakstabilan bersifat heuristik tanpa ablasi.
- Sinyal sekunder (h=5/20, IS/OOS, MSS) tidak dikoreksi multiplisitas dan diperlakukan eksploratori.

## 7. Kesimpulan

Dalam data ini, peristiwa SMC yang ada (sweep, BOS, CHoCH/MSS, FVG) **tidak menunjukkan nilai informasi statistik** terhadap pergerakan harga 5–20 candle M5 dibandingkan kondisi pasar yang sebanding, baik untuk XAUUSD maupun BTCUSD. Konsisten dengan riset ORB+SMC sebelumnya. Hasil ini tidak membuktikan fitur tidak berguna untuk keperluan lain (konteks, manajemen risiko, visualisasi), dan tidak menguji strategi.

## Berhenti

Tidak ada perubahan aplikasi, sinyal, APK, atau baseline terdahulu. Seluruh hasil diserahkan; menunggu evaluasi dan persetujuan Anda sebelum tahap berikutnya.

File: `SMC_STATISTICAL_RESEARCH_PHASE1.md`, `SMC_DATA_AUDIT.md`, `SMC_EVENT_STUDY.md`, `SMC_LOOKAHEAD_AUDIT.md`, 4 grafik, data event (`ev_*.jsonl`, `aud_*.jsonl`), skrip `tools/smc_py/`, `tools/smc_events_test.dart`.
