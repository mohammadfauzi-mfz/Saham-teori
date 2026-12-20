# AMD Tahap 2 - Manipulation (observasional)

Berkas: `lib/amd/amd_manipulation.dart` (versi parameter `amd-m1`). Tidak mengubah SMC, Confluence, AutoScan, sinyal, UI. Tanpa confidence engine/prediksi.

## Alur
```
Candle d[0..asOf] --analyzeSmc--> Smc.liqEvents (LiqEvent) + Smc.allBreaks         (SMC, hanya dibaca)
                  --amdAccumulation--> AmdAccResult (range CONFIRMED/ended)           (Tahap 1)
                  --classifySweeps(d, events, breaks, asOf)--> SweepSignal             (Confluence, hanya dibaca)
amdManipulation(): filter relevansi (range CONFIRMED + level di batas + ekstrem melewati batas)
                   -> bukti berstempel knownIdx -> status; kegagalan; breakout dari akhir range
```
Logika yang DIPAKAI ULANG: kejadian sweep (fast/slow), displacement, CHoCH/MSS, jendela konfirmasi, dedup konfirmasi (`primary`). Hanya `_rejected` (private di Confluence) disalin 6 baris dengan kriteria identik.

## Status (bukti terpisah)
| Status | Bukti | Bukan |
|---|---|---|
| SWEEP_DETECTED | wick melewati level di batas range CONFIRMED lalu close kembali (fast/slow) | reversal |
| REJECTION_OBSERVED | candle penutup-kembali menolak (wick >= 50% range atau body lawan >= 50%) | konfirmasi |
| REVERSAL_POTENTIAL | candle displacement searah reversal, belum ada CHoCH/MSS (dicatat bila belum terkonfirmasi) | konfirmasi |
| MANIPULATION_CONFIRMED | CHoCH/MSS searah reversal dalam `confirmWindow` (10) | sinyal trading |
| SWEEP_FAILED | `window` (jendela habis), `breakout` (range patah ke sisi yang disapu), `invalidated` (sama, setelah terkonfirmasi), `gap` | - |
Breakout: range CONFIRMED berakhir `breakout` (Tahap 1) = BREAKOUT_VALID (`AmdBreakout`), memuat arah, `withPriorMomentum` (deskriptif) dan `afterSweepId` bila ada sweep gagal di sisi yang sama.

## Keputusan desain yang perlu diketahui
- Relevan hanya terhadap range CONFIRMED (batas dibekukan, sudah diuji). Dokumen rancangan menyebut >= DEVELOPING; dipilih lebih ketat karena batas DEVELOPING masih bergeser dan tidak dapat direkonstruksi saat kejadian. Range DEVELOPING tidak menghasilkan manipulasi.
- Waktu bukti displacement = dispIdx + 1 (konservatif; jalur FVG butuh candle sesudahnya). Waktu bukti konfirmasi = candle CHoCH; naik ke MSS hanya mengubah `grade`, bukan waktu.
- Status bukan tangga wajib; SWEEP_DETECTED dan REJECTION_OBSERVED bisa pada candle yang sama.
- Gap dalam jendela bukti: bukti sesudah gap tidak dipercaya; sweep tak terkonfirmasi -> SWEEP_FAILED(gap).
- Parameter baru hanya dua: `edgeTolAtr` = 0.5 (= `AmdParams.eqBonusAtr`), `confirmWindow` = 10 (= `SmcParams.sweepConfirmN`); keduanya a priori, dicatat dalam fingerprint bersama nilai SMC/Confluence yang dibaca.
