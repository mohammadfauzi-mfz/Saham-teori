# AMD + SMC HYBRID ENGINE — AUDIT & RANCANGAN (Tahap 0, sebelum coding)

Status: **hanya dokumen. Tidak ada kode, test, workflow, atau konfigurasi yang diubah.**
Basis: `main` @ 5684ae0 (Release v1.0.206). Tanggal: 2026-12-21.
Instrumen: XAUUSD, BTCUSD. Timeframe: M5, M15, H1, H4.

---

## 0. Ringkasan dan keputusan yang diminta

**Temuan utama audit**

1. **Sebagian besar kebutuhan Manipulation dan Distribution sudah ada.** `confluence.dart` (mode bayangan) sudah memiliki rantai sweep → rejection → displacement → CHoCH/MSS → entry setup (`classifySweeps`, `buildCases`, `LiqStage`), pembeda sweep vs breakout (`LiqKind.fast/slow/breakout`), dan penilaian "diperebutkan" (`contested`) serta "gugur" (`invalidated`). AMD harus **membaca** ini lewat adapter, bukan membangun ulang.
2. **Yang benar-benar baru:** (a) deteksi Accumulation (range), (b) state machine berkelanjutan dengan ID deterministik, (c) pembagian peran MTF, (d) confidence engine terpisah, (e) visualisasi AMD.
3. **Mesin existing kausal untuk sweep/BOS/CHoCH/MSS, tidak untuk FVG.** Audit prefix saya sebelumnya (SMC Phase 1): sweep/BOS/CHoCH/MSS stabil (≤0,7% event terdampak di luar retensi), tetapi FVG tidak stabil (±20% ditemukan terlambat, ±13% berubah atau hilang di luar retensi). Karena itu **FVG tidak boleh menjadi bukti transisi state**; hanya menjadi area perhatian yang dinilai ulang dari candle sampai `asOf`.
4. **Bukti statistik sejauh ini tidak mendukung sweep sebagai prediktor.** Event study Phase 1: 16 hipotesis primer, tidak ada yang signifikan (p-BH ≥ 0,81). Ranking seluruh metode: tidak ada metode terbukti mengungguli entri acak. Maka AMD dirancang murni observasional, dan hipotesis nolnya (AMD tidak menambah akurasi) adalah hasil yang wajar dan sah.
5. Baseline regresi: **629 test lulus** pada build v1.0.206. Hitungan sebelum/sesudah per tahap akan dilaporkan dari log CI.

**Keputusan yang saya butuhkan sebelum Tahap 1** (rekomendasi di bagian 12):
D1 profil MTF, D2 bentuk visual awal, D3 hook shadow-log, D4 parameter awal tanpa optimasi, D5 asumsi biaya, D6 nama branch, D7 izin membaca output confluence.

---

## 1. Audit arsitektur existing

| Berkas | Peran | API relevan untuk AMD | Kausalitas |
|---|---|---|---|
| `data.dart` | `Candle(t,o,h,l,c,v)`, `ivDur`, `closedOnly(d, iv, code)` | `closedOnly` membuang candle yang belum selesai (waktu buka + durasi > sekarang) | Baik, tetapi **tergantung jam perangkat** |
| `smc.dart` (1145 baris) | `analyzeSmc(d, k=3, live:)` → `Smc` | `allBreaks` (BOS/CHoCH/INIT, displacement, `isMss`, `confirmedAt`, `pivotConfirmedAt`), `eqLevels` (EQH/EQL), `liqEvents` (fast/slow/breakout), `obs`, `fvgs`, `hist`, `lvls`, `trend`, `trendMajor`, `atrAtIndex` | Sweep/BOS/CHoCH/MSS stabil; **FVG tidak stabil**; jendela analisis 600 candle (retensi membuang event tua) |
| `confluence.dart` (728 baris) | Mesin bayangan | `volRegimeAt`, `comparePd`/`structuralRange`, `buildPools` (BSL/SSL), `mapLiquidity`, `classifySweeps` (`SweepGrade`), `buildCases` (`LiqStage`), `shadowAnalyze(d, sm, iv, now)` → `ShadowView`, `closedFor` | Semua menerima `asOf` dan hanya memakai candle sampai `asOf` (didesain kausal) |
| `confviz.dart` | Panel status OBS di luar plot chart | pola UI yang aman (tidak menimpa OB/FVG) | — |
| `mtf.dart` | Gerbang MTF, `evaluateSetup` | `ltfGate`, `zoneCandles`, `htfTrendFor` | **Mengambil tiap TF lewat jaringan terpisah** (`fetchCandles`), bukan agregasi M5. `evaluateSetup` butuh preferensi + jaringan: tidak bisa dipakai offline |
| `htf_trend.dart` / `htf_bias.dart` | Garis tren H4/H1/M15, `TfBias` (bullish/bearish/neutral/unknown/held), `TlStage` (termasuk `falseBreak`) | Konteks makro H4 | Menerima `upTo` |
| `ob_strength.dart`, `ob_quality.dart`, `ob_confirm.dart` | Skor OB, rating OB, konfirmasi OB di TF entry | Pola `evalObConfirm` (candle close saja, kedaluwarsa, stale) | Baik |
| `shadowlog.dart` | `ShadowLog(dir, tag)`, `record`, `readAll`, `exportMerged` | Dapat dipakai ulang dengan `tag: 'amd'` (log terpisah) | — |
| `autoscan.dart` | Pemindaian latar belakang, hook `ShadowLog` dan `ObAlert` | titik pemanggilan shadow-log | **Berkas terlindungi** |
| `analysis_page.dart` | Chip `fc('Confluence (obs.)', ...)`, `_shCache` | titik toggle UI | **Berkas terlindungi** |
| `backtest.dart` | Backtest bawaan (aturan sell < 35%) | tidak dipakai | Aturan berbeda dari riset |
| `tools/*.dart`, `tools/*_py` (branch riset) | Pipeline riset: snapshot Deriv beku, agregasi M5→HTF, audit prefix, bootstrap blok-minggu, BH | basis backtest AMD | — |

**Mekanisme closed candle yang ada.** (1) `closedOnly` (data.dart) di AutoScan/MTF; (2) `closedFor` dan `shadowAnalyze(now:)` di confluence; (3) `evalObConfirm(candleDur, now)`. Parameter `live` pada `analyzeSmc` hanya memengaruhi harga/zona/entry, bukan struktur. **Risiko:** semua bergantung `DateTime.now()` perangkat; AMD harus menerima `asOf` eksplisit agar replay dan backtest deterministik.

**Test dan CI.** `build.yml` menjalankan `flutter test` sebelum build; `analyze.yml` informasi saja. Baseline 629 test. Tidak ada Dart SDK di sandbox saya: kompilasi dan test hanya lewat CI.

---

## 2. Pemetaan komponen yang dapat dipakai ulang

| Kebutuhan AMD | Sudah ada | Celah (baru) |
|---|---|---|
| Range / Accumulation | `rawPivots`, `confirmedSwings`, `structuralRange`, `eqLevels`, `volRegimeAt`, `atrAtIndex` | Deteksi range, durasi, uji batas, kompresi volatilitas, status → **BARU** |
| Sweep | `Smc.liqEvents` (`LiqKind.fast/slow`), `SweepSignal`, `LiqCase.stage=swept` | Filter relevansi terhadap range → adapter tipis |
| Pembeda breakout vs sweep | `LiqKind.breakout` (close tetap di luar) | Aturan "failed breakout" dan "breakout valid" → adapter + state |
| Rejection | `LiqCase.rejection` (`_rejected`, wick ≥ 50% range) | — (baca) |
| Displacement | `SweepSignal.dispIdx/dispBodyAtr`, `SmcBreak.displacement/dispBodyAtr` | `_isDisp` privat → **tidak dipanggil langsung**; pakai field publik |
| MSS/CHoCH | `SmcBreak.isMss`, `SweepSignal.grade/breakKnownIdx` | — (baca) |
| Zona retracement | `Smc.obs/fvgs`, validitas dinilai ulang di `buildCases` | FVG hanya "area perhatian" |
| Target likuiditas | `buildPools` (pool sisi berlawanan), `LiqCase.target/rr` | Pemilihan target per instance |
| Konteks makro | `TfBias`, `trendMajor` | Peta peran TF |
| Log | `ShadowLog(tag)` | Skema rekaman AMD |
| Distribution (tracking WEAKENING/INVALIDATED) | `LiqCase.contested/invalidated` sebagian | State berkelanjutan → **BARU** |
| State machine, ID, dedup | — | **BARU** |
| Confidence | — (OB Strength/Quality bukan untuk ini) | **BARU** |

**Tidak boleh diubah:** `smc.dart`, `mtf.dart`, `confluence.dart`, `decision.dart`, `autoscan.dart` (kecuali 1 baris hook yang disetujui), seluruh deteksi OB/FVG/IFVG/BOS/MSS/CHoCH/EQH/EQL/Sweep, sinyal existing.

---

## 3. Rancangan algoritma

### 3.1 Prinsip kausal (berlaku untuk semuanya)
- Satu fungsi murni `AmdSnapshot amdAt(AmdInput in, {required int asOf})`. Tidak ada jaringan, tidak ada `DateTime.now()`.
- **Filter waktu-diketahui:** sebuah event dipakai hanya bila `knownIdx <= asOf`, dengan `knownIdx`:
  - sweep: `LiqEvent.confirmedAt` (fast = candle breach; slow = candle close kembali);
  - break: `max(to, pivotConfirmedAt)`, dan `confirmedAt`/`breakKnownIdx` bila jalur displacement-FVG (butuh satu candle lagi);
  - EQ: `EqLevel.confirmedAt`;
  - OB: `brk`; FVG: hanya sebagai area, dinilai ulang dari candle ≤ `asOf`.
- Instance state **tidak disimpan** di memori antar pemanggilan: dihitung ulang (replay) dari jendela analisis. Persistensi hanya lewat log. Ini menghilangkan masalah repainting akibat state lama.
- Replay: jalankan `amdAt` untuk `asOf` = tiap candle selesai dari awal jendela efektif sampai sekarang; transisi satu per candle.

### 3.2 Accumulation
Parameter awal (**titik awal konfigurasi, tidak dioptimasi, tidak boleh dituning dari OOS**), semua di `AmdParams`:

| Parameter | Nilai awal | Arti |
|---|---|---|
| `minBars` | 20 (TF analisis) | durasi minimum |
| `widthAtrMin / Max` | 1,5 / 6,0 × ATR(14) | lebar range relatif ATR |
| `touchTolAtr` | 0,15 | toleransi "menguji batas" (sama dengan `eqTolAtr`) |
| `minTouches` | 2 per sisi, jarak antar uji ≥ 3 candle | jumlah pengujian batas |
| `closeBufAtr` | 0,25 | close di luar batas + buffer = range patah |
| `compression` | rata-rata TR window ≤ 1,0 × rata-rata TR 50 candle sebelum window | volatilitas relatif |
| `edgeStability` | batas tidak melebar > 0,5 ATR setelah dikonfirmasi | stabilitas batas |
| `eqBonus` | ada EQH/EQL (`eqLevels`) dalam 0,5 ATR dari batas | bukti tambahan (bukan syarat) |

Algoritma pada `asOf`: cari window berakhir di `asOf` yang terpanjang yang memenuhi lebar dan tidak ada close di luar batas+buffer. Status:
- **DEVELOPING:** durasi ≥ `minBars`, lebar memenuhi, belum cukup uji batas.
- **CONFIRMED:** DEVELOPING + `minTouches` di kedua sisi + kompresi + stabilitas.
- **INVALIDATED:** close di luar batas + buffer **dan** tidak kembali dalam `sweepSlowMax` (3) candle (kembali ke dalam = kandidat sweep, bukan invalidasi), atau range sudah "terpakai" oleh distribusi.

Bukan sekadar hitung candle sideways: durasi hanya salah satu dari lima syarat. ID: `AMD:ACC:{tf}:{epoch-awal-range-terkunci}`; awal range dikunci saat DEVELOPING pertama kali dan tidak bergeser (batas boleh melebar hanya lewat event tercatat).

### 3.3 Manipulation
Hanya sweep yang **relevan**: level yang disapu adalah batas range (dalam `touchTolAtr`) atau pool EQ di tepi/ luar range.
Pemetaan status (adapter dari confluence, tanpa logika baru kecuali filter relevansi):

| Status AMD | Sumber existing |
|---|---|
| SWEEP_DETECTED | `LiqCase.stage >= swept`, `LiqEvent.kind` fast/slow, sisi sesuai (SSL → bullish, BSL → bearish) |
| REJECTION_OBSERVED | `LiqCase.rejection` |
| REVERSAL_POTENTIAL | `SweepSignal.dispIdx != null` (displacement setelah sweep) belum ada CHoCH/MSS |
| MANIPULATION_CONFIRMED | `SweepSignal.grade ∈ {choch, mss}` searah reversal |
| SWEEP_FAILED | `LiqCase.invalidated`, atau jendela `sweepConfirmN` (10) habis tanpa CHoCH/MSS, atau `LiqKind.breakout` dengan displacement searah breakout |

**Breakout vs sweep.** `LiqKind.breakout` (close tetap di luar) dengan displacement searah breakout dan tanpa kembali ke range dalam 3 candle = **breakout valid**, state → `FAILED_BREAKOUT`/siklus baru, **bukan** manipulasi. Sweep tidak pernah otomatis menghasilkan arah entry.

### 3.4 Distribution
Dimulai dari MANIPULATION_CONFIRMED.
- **DEVELOPING:** MSS/CHoCH terkonfirmasi (`isMss` diutamakan), struktur searah.
- **CONFIRMED:** setelah DEVELOPING, ada BOS searah (ekspansi berlanjut) **dan** zona retracement (OB; FVG hanya area) belum invalid.
- **WEAKENING:** impuls berlawanan sama/lebih kuat (`contested`), atau close kembali melewati tengah range ke arah sweep.
- **INVALIDATED:** close melewati ekstrem sweep (`LiqCase.invalidated`).
- Target: pool aktif sisi berlawanan (BSL untuk bullish, SSL untuk bearish) dari `buildPools`; RR dihitung, bukan syarat.

### 3.5 Entry validation (observasional)
Enam syarat spesifikasi dipetakan 1:1 ke state:
`ACC ≥ CONFIRMED` → `SWEEP_DETECTED` → `REVERSAL_POTENTIAL` → displacement → MSS/CHoCH **di TF entry** (pola `evalObConfirm`: hanya candle close, kedaluwarsa, stale) → harga retracement ke OB/FVG valid.
Hasil bernama **`AMD ENTRY CANDIDATE ↑/↓`** (bukan BUY/SELL; tidak masuk sinyal/notifikasi). Supply/demand/OB/FVG/IFVG hanya area perhatian; kandidat ditolak bila `contested` (momentum berlawanan masih dominan).

---

## 4. State machine

```
WAIT → ACCUMULATION → SWEEP_DETECTED → REVERSAL_POTENTIAL → DISTRIBUTION → ENTRY_CONFIRMED
```

| Dari → Ke | Bukti wajib (semua `knownIdx <= asOf`) |
|---|---|
| WAIT → ACCUMULATION | Range DEVELOPING pertama (bukan sekadar candle sideways) |
| ACCUMULATION → SWEEP_DETECTED | Range ≥ DEVELOPING + sweep relevan (3.3) |
| SWEEP_DETECTED → REVERSAL_POTENTIAL | Rejection **atau** displacement searah reversal |
| REVERSAL_POTENTIAL → DISTRIBUTION | MSS/CHoCH searah (MANIPULATION_CONFIRMED) |
| DISTRIBUTION → ENTRY_CONFIRMED | Konfirmasi TF entry + retracement ke zona valid (3.5) |

Jalur lain:
- **Failed sweep** → ACCUMULATION (range masih sah) atau WAIT.
- **Invalidated accumulation** → WAIT.
- **Failed breakout** (breakout lalu close kembali ke range) → ACCUMULATION dengan penanda.
- **Distribution weakening** → tetap, label WEAKENING; INVALIDATED → WAIT.
- **Setup expiration** (`setupMaxBars`, awal 60 candle sejak MANIPULATION_CONFIRMED) → WAIT.
- **New accumulation cycle** → instance baru dengan ID baru; instance lama ditutup.

Aturan keamanan: maksimal **satu transisi per instance per candle**; tidak ada loncat fase; tidak ada kemunduran fase kecuali lewat jalur gagal; ID event deterministik: `AMD:{inst}:{tf}:{fase}:{epoch candle bukti}`, jadi pemanggilan berulang pada data yang sama menghasilkan ID identik (dedup berdasarkan ID).

---

## 5. Model data (sketsa Dart)

```dart
enum AmdPhase { wait, accumulation, sweep, reversal, distribution, entry }
enum AmdAccStatus { developing, confirmed, invalidated }
enum AmdManipStatus { sweepDetected, rejectionObserved, reversalPotential, confirmed, failed }
enum AmdDistStatus { developing, confirmed, weakening, invalidated }

class AmdRange   { String id; int fromIdx, toIdx; double hi, lo; int touchesHi, touchesLo;
                   double widthAtr, compression; bool eqSupport; AmdAccStatus status; }
class AmdSweep   { String id; String liqEventId; bool bull; AmdManipStatus status;
                   int sweepIdx, knownIdx; double extreme; SweepGrade? grade; }
class AmdDist    { String id; bool bull; AmdDistStatus status; int? mssIdx, bosIdx;
                   double? target, rr; List<String> zoneRefs; }
class AmdEvent   { String id; String type; int knownIdx; DateTime knownT; Map<String,Object?> evidence; }
class AmdInstance{ String id; AmdPhase phase; AmdRange? range; AmdSweep? sweep; AmdDist? dist;
                   List<AmdEvent> events; AmdScore? score; String? expiredReason; }
class AmdSnapshot{ int asOf; DateTime asOfT; String tf; List<AmdInstance> instances;
                   AmdInstance? primary; Map<String,AmdMtfRole> mtf; }
```
Semua field turunan dari objek existing disimpan sebagai **referensi ID**, bukan salinan logika.

---

## 6. Multi-timeframe

| Peran | TF | Sumber | Catatan |
|---|---|---|---|
| Macro directional context | H4 | `TfBias`/`trendMajor` H4 | informasi, tidak memaksa arah |
| Accumulation + liquidity map | H1 | `amdAt` TF H1 | range dan pool |
| Manipulation + displacement | M15 | `amdAt` TF M15 | sweep di dalam range H1 |
| Entry confirmation | M5 | pola `evalObConfirm` | MSS/CHoCH + retracement |

- Setiap TF dianalisis dari **candle close TF itu sendiri**. Waktu keputusan T = waktu close candle M5 terakhir. Status HTF = candle HTF terakhir yang `waktu-close ≤ T` (bukan candle HTF yang sedang terbentuk).
- Aplikasi saat ini mengambil tiap TF dari jaringan; di backtest TF dibentuk dari agregasi M5 (hanya bucket lengkap, tanpa mengisi gap). Perbedaan sumber (kemungkinan selisih Deriv vs agregasi) adalah risiko yang diukur di tahap tes.
- Tidak ada syarat "semua TF searah". Hasil menampilkan `aligned / neutral / conflict` sebagai konteks terpisah, dan konflik menurunkan skor MTF, bukan membatalkan.
- Beban jaringan: H4/H1 memakai jeda 15 menit seperti HTF Trend Line; M15 5 menit.

---

## 7. Confidence engine

Skor **0–100 dengan tujuh komponen terpisah**, bukan probabilitas menang, ditampilkan beserta rinciannya. Bobot awal (belum divalidasi, tidak boleh dikalibrasi sebelum ada backtest memadai):

| Komponen | Bobot | Penilaian ringkas |
|---|---|---|
| Accumulation quality | 20 | lebar relatif, uji batas, kompresi, EQ pendukung |
| Sweep quality | 15 | kedalaman wick (×ATR), jenis fast/slow, level eksternal vs internal |
| Rejection evidence | 10 | porsi wick/ body penolakan |
| Displacement strength | 15 | body/ATR |
| Structure confirmation | 15 | MSS > CHoCH, BOS lanjutan |
| MTF context | 10 | aligned/neutral/conflict |
| Entry zone quality | 15 | OB valid/segar, FVG hanya bonus kecil, RR |

Anti double-counting: candle yang sama tidak dinilai dua kali (displacement dan MSS yang berbagi candle → kekuatan dihitung sekali; sweep dan rejection dari candle konfirmasi yang sama → rejection hanya poin tambahan bila rasio wick > ambang). Faktor tidak diketahui = 0 poin dan ditandai "?" (konvensi OB Quality).

---

## 8. Visualisasi dan UI

- Toggle **"AMD (Observational)"**, bawaan **OFF**.
- **Tahap awal: panel di luar plot** (pola `confviz`), berisi fase, status, skor, ID, dan alasan. Aman: tidak menyentuh OB/FVG/IFVG.
- **Tahap lanjut (perlu persetujuan terpisah):** overlay ringan — range berarsir (transparansi rendah), marker sweep, panah arah ekspansi, marker kandidat terpisah, teks status invalidasi — memakai painter baru (bukan mengubah `PricePainter`); butuh titik gantung di `charts.dart`/`analysis_page.dart` (berkas terlindungi).
- Mematikan AMD tidak mengubah hasil SMC: AMD hanya membaca objek `Smc` yang sama (tanpa `analyzeSmc` kedua).

---

## 9. Risiko look-ahead dan repainting

| # | Risiko | Dampak | Mitigasi | Verifikasi |
|---|---|---|---|---|
| R1 | FVG tidak stabil (±20% terlambat, ±13% berubah) | transisi berubah-ubah | FVG bukan bukti state; area perhatian dinilai ulang dari candle ≤ asOf | audit prefix |
| R2 | Pivot butuh k candle kanan (`pivotConfirmedAt`) | break "terlihat" lebih awal dari yang diketahui | pakai `knownIdx` | uji prefix |
| R3 | MSS jalur FVG butuh candle berikutnya | MSS bocor satu candle | `breakKnownIdx` | uji batas candle |
| R4 | Sweep lambat (≤3 candle) | sweep "berubah" setelah candle ke-3 | status sweep hanya setelah `confirmedAt` | uji sweep lambat |
| R5 | Awal range bergeser saat window bergulir | ID berubah, repaint | awal dikunci saat DEVELOPING; ID dari awal terkunci | uji determinisme |
| R6 | Retensi jendela 600 candle membuang event tua | instance tua hilang | diterima; instance tua tidak dipertahankan, log yang persisten | uji retensi |
| R7 | Candle HTF belum selesai | konfirmasi MTF bocor | `waktu-close ≤ T` | uji sinkronisasi |
| R8 | `DateTime.now()` perangkat | replay tidak deterministik | `asOf` eksplisit | uji replay |
| R9 | Data hilang / gap | range palsu | gap memutus window (tidak diisi) | uji data hilang |
| R10 | Parameter `live` pada `analyzeSmc` | harga live memengaruhi zona | AMD memakai Smc dari candle close | audit |
| R11 | Normalisasi ATR berjalan | ambang bergeser | ATR titik-waktu (`atrAtIndex(d, i-1)`) | uji prefix |
| R12 | Agregasi M5 vs TF dari broker berbeda | hasil backtest ≠ live | ukur selisih; label hasil "Deriv API ≠ MT5" | audit data |
| R13 | Sampel tidak independen (satu siklus → banyak candle) | CI terlalu sempit | unit = siklus; blok-minggu | analisis |

---

## 10. Rencana unit test dan backtest

**Unit test** (fixture sintetis kecil, deterministik; ini bukan backtest). 13 skenario spesifikasi: false accumulation, false sweep, breakout valid salah diklasifikasi sebagai manipulasi, sweep tanpa displacement, displacement tanpa MSS, MSS tanpa retracement, setup kedaluwarsa, event duplikat, sinkronisasi MTF, batas candle, look-ahead, repainting, data hilang. Ditambah: determinisme ID, satu transisi per candle, AMD OFF = hasil SMC identik, dan **uji prefix**: `amdAt(d[0..t])` sama dengan state pada `t` dari `amdAt(d[0..t+n])` (untuk semua event yang sudah diketahui).

**Regresi.** Seluruh 629 test existing tidak diubah; CI memeriksa bahwa berkas terlindungi identik dengan `main` (pola guard yang sudah dipakai). Jumlah test dilaporkan sebelum dan sesudah tiap tahap.

**Backtest (data nyata Deriv, snapshot beku, XAUUSD dan BTCUSD terpisah).**
- Pra-registrasi hipotesis (BH untuk semuanya): **H-A1** kandidat entry AMD vs entri acak searah di protokol seragam; **H-A2** sweep dengan konteks accumulation CONFIRMED vs sweep tanpa accumulation (apakah konteks Accumulation penting); **H-A3** sweep di batas range vs sweep di luar range; **H-A4** MTF aligned vs conflict. Hasil nol adalah hasil sah.
- Pemisahan: instrumen × TF (M5/M15/H1/H4) × BUY/SELL × sesi × rezim volatilitas.
- Metrik: win rate, expectancy, profit factor, MaxDD, average R, sampel independen (siklus, dedup), CI bootstrap blok-minggu, biaya.
- Validasi: pembagian kronologis 60/40 dengan batas tetap (sama dengan riset sebelumnya) **plus walk-forward** (fold ekspansif; parameter tidak dioptimasi, jadi walk-forward menguji stabilitas, bukan memilih).
- Biaya: data Deriv tidak memuat spread. Dilaporkan sensitivitas (mis. 0 / 0,1 / 0,2 × ATR per trade) dan dinyatakan sebagai asumsi; ekspor MT5 tetap validasi tertunda. Semua hasil berlabel **Deriv API (≠ MT5)**.
- Tidak ada klaim peningkatan akurasi tanpa bukti statistik yang lolos koreksi.

---

## 11. Rencana implementasi bertahap

Branch: `feature/amd-engine` dari `main`. Satu commit per tahap, CI per tahap, berhenti untuk persetujuan di antara tahap.

| Tahap | Isi | File | Berkas terlindungi disentuh |
|---|---|---|---|
| 0 | Dokumen ini | `docs/amd/` | — |
| 1 | `amd_params`, `amd_accumulation` + test | `lib/amd/*`, `test/amd_acc_test.dart` | tidak |
| 2 | `amd_manipulation` (adapter ke confluence) + test | `lib/amd/*` | tidak |
| 3 | `amd_distribution`, `amd_state_machine` + test determinisme/prefix | `lib/amd/*` | tidak |
| 4 | `amd_mtf`, `amd_confidence` + test | `lib/amd/*` | tidak |
| 5 | Panel UI + toggle OFF | `amd_visualization.dart` | `analysis_page.dart` (toggle + panel) |
| 6 | Shadow log (`ShadowLog(tag:'amd')`) | — | `autoscan.dart` (1 baris, mirip hook yang ada) |
| 7 | Riset backtest AMD (branch riset terpisah, tanpa produksi) | `tools/amd_*` | tidak |

Struktur `lib/amd/` sesuai spesifikasi (9 berkas). Repo existing memakai `lib/` datar; namespace baru ini tidak bertabrakan.

Tiap tahap melaporkan: daftar file, penjelasan, hasil test (jumlah sebelum/sesudah), hasil CI (analyze + test + build bila diminta), hash commit, risiko belum terselesaikan. APK/rilis hanya atas persetujuan eksplisit; tidak ada merge ke `main` tanpa izin.

---

## 12. Keputusan yang diminta (rekomendasi di depan)

1. **D1 Profil MTF.** Rekomendasi: satu profil intraday (H4 macro, H1 accumulation, M15 manipulation, M5 entry) **ditambah** mode TF tunggal (AMD berjalan di TF grafik yang dipilih). Profil swing ditunda.
2. **D2 Visual awal.** Rekomendasi: panel di luar plot dulu (Tahap 5); overlay ke grafik setelah Anda lihat panelnya.
3. **D3 Shadow log live.** Rekomendasi: setujui satu baris hook di `autoscan.dart` (Tahap 6) agar data live terkumpul untuk evaluasi, atau tunda dan evaluasi hanya lewat backtest.
4. **D4 Parameter awal (bagian 3.2, 7).** Rekomendasi: terima apa adanya, bekukan sebelum backtest, tanpa optimasi.
5. **D5 Biaya.** Rekomendasi: sensitivitas 0/0,1/0,2 ATR sampai ekspor MT5 tersedia.
6. **D6 Nama branch** `feature/amd-engine`. Setuju?
7. **D7** Izin AMD **membaca** `classifySweeps`/`buildCases`/`buildPools` dari `confluence.dart` tanpa mengubahnya.

## 13. Keterbatasan yang perlu diketahui

- Kompilasi dan test hanya lewat CI (tidak ada Dart SDK lokal), jadi siklus per tahap lebih lambat.
- Parameter Accumulation adalah titik awal; tidak ada bukti bahwa nilai tersebut mendeteksi "akumulasi" yang bermakna sampai diuji (H-A2).
- Bukti sebelumnya (sweep tidak prediktif; tidak ada metode mengungguli acak) membuat hasil nol paling mungkin. AMD tetap bernilai sebagai lapisan baca struktur, bukan pemberi sinyal.
