# AMD Tahap 2 - Manipulation (observasional)

Berkas: `lib/amd/amd_manipulation.dart` (versi parameter `amd-m2`). Tidak mengubah SMC, Confluence, AutoScan, sinyal, UI. Tanpa confidence engine/prediksi.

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
- **Aturan range CONFIRMED (disetujui, dipertahankan):** Manipulation hanya dihitung terhadap range Accumulation berstatus CONFIRMED (batas dibekukan, sudah diuji). **Sweep pada range DEVELOPING TIDAK dicatat oleh AMD** (batas DEVELOPING masih bergeser dan tidak dapat direkonstruksi saat kejadian; dokumen rancangan awal menyebut >= DEVELOPING, diganti). Aturan Accumulation Tahap 1 tidak diubah.
- Waktu bukti displacement = dispIdx + 1 (konservatif; jalur FVG butuh candle sesudahnya). Waktu bukti konfirmasi = candle CHoCH; naik ke MSS hanya mengubah `grade`, bukan waktu.
- Status bukan tangga wajib; SWEEP_DETECTED dan REJECTION_OBSERVED bisa pada candle yang sama.
- Gap dalam jendela bukti: bukti sesudah gap tidak dipercaya; sweep tak terkonfirmasi -> SWEEP_FAILED(gap).
- Parameter baru hanya dua: `edgeTolAtr` = 0.5 (= `AmdParams.eqBonusAtr`), `confirmWindow` = 10 (= `SmcParams.sweepConfirmN`); keduanya a priori, dicatat dalam fingerprint bersama nilai SMC/Confluence yang dibaca.

## Hubungan sweep <-> CHoCH/MSS (amd-m2; aturan penghitungan)
- Setiap sweep = satu `AmdManip` dengan ID sendiri: `AMD:MAN:{tf}:{awalRange}:LIQ:{ms}:{H|L}`.
- Setiap CHoCH/MSS yang dipakai = satu `AmdConfirmation` dengan ID sendiri: `AMD:CNF:{tf}:{detik candle break}:{U|D}` (berbasis waktu, stabil; naik CHoCH -> MSS hanya mengubah `grade`).
- Hubungan eksplisit: `AmdManip.confirmId` -> `AmdConfirmation.sweepIds` (semua sweep yang memakai) dan `primarySweepId` (sweep AMD pertama menurut eventIdx).
  Sweep berikutnya: `primary=false`, `sharedWith` = id AmdManip primer. Primer dihitung di tingkat AMD (bukan bendera Confluence, karena sweep primer Confluence bisa sweep di luar range AMD).
- **Aturan evaluasi/backtest:** bukti konfirmasi independen = jumlah `AmdConfirmation` (`AmdManipResult.independentConfirmations`), BUKAN jumlah sweep berstatus MANIPULATION_CONFIRMED. Sweep berbagi dicatat tetapi tidak dihitung ganda.
- Koreksi laporan Tahap 2: angka "konfirmasi bersama" (6/17 di BTC M5) memakai bendera Confluence dan melibatkan sweep di luar range AMD. Dengan primer tingkat AMD pada data nyata yang sama: sweep terkonfirmasi 2 = konfirmasi independen 2 (BTC M5), 4 = 4 (XAU M5), 1 = 1 (BTC M15); tidak ada berbagi antar sweep AMD pada sampel ini. Berbagi tetap diuji pada fixture (dua sweep, satu CHoCH).
- Displacement yang dipakai bersama (REVERSAL_POTENTIAL) belum diberi ID tersendiri; bukan bukti konfirmasi dan tidak dihitung dalam statistik konfirmasi.
