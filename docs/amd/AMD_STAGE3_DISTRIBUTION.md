# AMD Tahap 3 - Distribution (observasional)

Berkas: `lib/amd/amd_distribution.dart` (parameter `amd-d1`). Tidak mengubah Accumulation/Manipulation/SMC/Confluence/sinyal/UI. Tanpa confidence engine, prediksi, atau entry.

## Alur
```
d[0..asOf] -> analyzeSmc -> allBreaks (SmcBreak: BOS/CHoCH/MSS/displacement)   (hanya dibaca)
           -> amdAccumulation -> amdManipulation (AmdConfirmation, AmdBreakout)  (Tahap 1-2, hanya dibaca)
amdDistribution: asal (anchor) -> struktur lanjutan -> bukti berstempel knownIdx -> status
```
Asal tanpa memaksakan urutan AMD:
- `manipulation`: satu `AmdConfirmation` (CHoCH/MSS) = satu Distribution; arah = arah reversal.
- `breakout`: satu `AmdBreakout`. Breakout SAJA bukan Distribution; baru dicatat bila ada BOS searah (struktur) dan struktur itu datang sebelum bukti berlawanan/penutupan.
  Breakout searah dengan Distribution manipulasi pada range yang sama TIDAK menjadi instance kedua (ditautkan `linkedBreakoutId`).

## Status
| Status | manipulation | breakout |
|---|---|---|
| DEVELOPING | CHoCH/MSS terkonfirmasi | breakout + BOS searah (struktur, belum displacement) |
| CONFIRMED | BOS searah sesudah CHoCH/MSS dalam `developMaxBars` (20) | BOS searah yang memenuhi displacement (kriteria SMC) dalam `developMaxBars` |
| WEAKENING | CHoCH/MSS berlawanan sesudah asal, ATAU close kembali melewati tengah range melawan arah (hanya bila sebelumnya sudah melewati tengah searah). Tanpa pemulihan. | sama |
| INVALIDATED | `extreme` (close melewati ekstrem sweep), `manipInvalidated` (sweep terkait gugur), `expired` (tanpa lanjutan dalam 20 candle), `stale` (>60 candle), `gap` | `failedBreakout` (close kembali ke dalam melewati batas yang ditembus), `expired`, `stale`, `gap` |
Bullish dan bearish memakai kode yang sama (bendera `bull`); diuji simetris. Distribution tidak otomatis reversal: asal `breakout` adalah kelanjutan.

## Identitas dan pencatatan
ID `AMD:DIS:MAN:{tf}:{detik CHoCH}:{U|D}` atau `AMD:DIS:BRK:{tf}:{detik awal range}`; event `{id}:{STATUS}`; BOS `AMD:BOS:{tf}:{detik}:{U|D}`. Setiap instance memuat: instrumen/TF (via `tf` + sumber data), `accumulationId`, `manipulationIds`, `confirmationId`/`breakoutId`, arah, `anchorIdx`/`startIdx`, bukti displacement dan struktur (`anchorGrade`, `displacementIdx`, `bosId`, `bosDisplacement`), status, `weakReason`, `invalidReason`.
Tanpa hitung ganda: satu event BOS hanya mengonfirmasi SATU Distribution (asal paling awal); satu konfirmasi = satu Distribution; breakout searah pada range yang sama digabung.

## Parameter baru (a priori, tidak dituning)
`developMaxBars` = 20 (= 2 x confirmWindow), `maxBars` = 60 (= setupMaxBars pada rancangan). Tercatat di fingerprint bersama `mssBodyAtr/mssBodyRatio`.

## Keterbatasan penting
- `analyzeSmc` hanya memakai 600 candle terakhir. Break lama keluar dari jendela dan break di awal jendela dapat diklasifikasi ulang (`init`). Ini ketergantungan jendela (bukan look-ahead): Distribution konsisten antar-asOf hanya untuk asal >= ~150 candle di dalam jendela; riset historis harus menghitung per titik asOf (rolling) dan mengarsipkan event lewat ID.
- Manipulation hanya pada range CONFIRMED (Tahap 2) dan XAUUSD H1/H4 belum terdeteksi (Tahap 1): tidak ada Distribution asal `manipulation` di sana; asal `breakout` juga nol karena range tidak terdeteksi.
- CONFIRMED asal manipulation tidak mensyaratkan displacement pada BOS; asal breakout mensyaratkannya (breakout tidak memiliki bukti pergeseran struktur seperti CHoCH). Asimetri disengaja dan terdokumentasi.
- Zona retracement (OB/FVG) pada rancangan awal tidak dipakai (FVG tidak stabil; OB belum diaudit untuk AMD).
- Jumlah dan rasio di bawah deskriptif pada data beku; bukan bukti keandalan atau keuntungan.

## Jumlah deteksi (data Deriv beku, SMC dihitung rolling jendela 2.000 candle langkah 40)
| Seri | Sweep relevan | Konfirmasi independen | Breakout valid | Distribution | asal manip / breakout | bullish / bearish | pernah CONFIRMED |
|---|---|---|---|---|---|---|---|
| XAU M5 | 286 | 71 | 433 | 230 | 71 / 159 | 110 / 120 | 130 |
| XAU M15 | 6 | 2 | 1 | 3 | 2 / 1 | 1 / 2 | 1 |
| XAU H1 | 0 | 0 | 0 | 0 | - | - | 0 |
| XAU H4 | 0 | 0 | 0 | 0 | - | - | 0 |
| BTC M5 | 487 | 139 | 1.037 | 461 | 139 / 322 | 229 / 232 | 279 |
| BTC M15 | 149 | 38 | 329 | 134 | 38 / 96 | 62 / 72 | 76 |
| BTC H1 | 47 | 8 | 56 | 30 | 8 / 22 | 15 / 15 | 20 |
| BTC H4 | 3 | 0 | 2 | 1 | 0 / 1 | 0 / 1 | 1 |
Status akhir didominasi INVALIDATED karena jendela pengamatan `stale` (60 candle) menutup instance; WEAKENING terbanyak dari CHoCH berlawanan.
