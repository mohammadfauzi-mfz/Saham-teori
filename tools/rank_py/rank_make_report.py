import sys, pickle, warnings; warnings.filterwarnings('ignore'); sys.path.insert(0, '.')
from rank_core import *
D = pickle.load(open('/tmp/rank_res.pkl', 'rb')); REP = pickle.load(open('/tmp/rank_rep.pkl', 'rb')); RES = D['RES']; BL = D['BL']
TAB, CT, CC, ACC, MTL, MTM, RGL, CAT, single = [REP[k] for k in ['TAB', 'CT', 'CC', 'ACC', 'MTL', 'MTM', 'RGL', 'CAT', 'single']]
meths = sorted({k[1] for k in single}); isz = lambda m: m.startswith('ZONA:')
ns = [m for m in meths if not isz(m)]
def g(i, m, p): return single.get((i, m, p))
# statistik ringkas
tests = [(i, m) for i in INST for m in ns if g(i, m, 'OOS') and g(i, m, 'OOS')['ex_wr'] and g(i, m, 'OOS')['win'] + g(i, m, 'OOS')['loss'] >= 30]
pos05 = sum(1 for i, m in tests if g(i, m, 'OOS')['ex_wr']['p'] < .05 and g(i, m, 'OOS')['ex_wr']['m'] > 0); neg05 = sum(1 for i, m in tests if g(i, m, 'OOS')['ex_wr']['p'] < .05 and g(i, m, 'OOS')['ex_wr']['m'] < 0)
sig = [(i, m) for i, m in tests if g(i, m, 'OOS').get('pbh', 1) < .10]
def top(i, k=3):
    r = [(m, g(i, m, 'OOS')) for m in ns if (i, m) in set(tests)]; r.sort(key=lambda x: -x[1]['wr']); return r[:k]
def topexp(i, k=3):
    r = [(m, g(i, m, 'OOS')) for m in ns if (i, m) in set(tests)]; r.sort(key=lambda x: -x[1]['expR']); return r[:k]
fmt = lambda i, L: '; '.join(f"{m} (WR OOS {100*o['wr']:.1f}%, n={o['n']}, excess {100*o['ex_wr']['m']:+.1f} pp [{100*o['ex_wr']['lo']:+.1f}; {100*o['ex_wr']['hi']:+.1f}], p-BH {o.get('pbh', float('nan')):.2f})" for m, o in L)
fmte = lambda i, L: '; '.join(f"{m} (Exp {o['expR']:+.3f} R, PF {o['pf']:.2f}, n={o['n']})" for m, o in L)
unt = [(i, m) for i in INST for m in ns if CAT[(i, m)].startswith('Tidak dapat') and g(i, m, 'OOS')]
UNT = ['| Inst | Metode | Trade IS / OOS | WR IS | WR OOS (n putusan) | Baseline OOS | Excess OOS [CI95] | p mentah |', '|---|---|---|---|---|---|---|---|']
for i, m in unt:
    o, s = g(i, m, 'OOS'), g(i, m, 'IS')
    UNT.append(f"| {i[:3]} | {m} | {s['n'] if s else 0} / {o['n']} | {100*s['wr']:.1f}% | {100*o['wr']:.1f}% ({o['win']+o['loss']}) | {100*o['blwr']:.1f}% | " + (f"{100*o['ex_wr']['m']:+.1f} pp [{100*o['ex_wr']['lo']:+.1f}; {100*o['ex_wr']['hi']:+.1f}]" if o['ex_wr'] else 'n/a') + f" | {o['ex_wr']['p']:.3f} |" if o['ex_wr'] else f"| {i[:3]} | {m} | - | - | - | - | n/a | - |")
from collections import Counter
import numpy as _np
_c = [(m, g('XAUUSD', m, 'OOS')['ex_wr']['m'], g('BTCUSD', m, 'OOS')['ex_wr']['m']) for m in ns if ('XAUUSD', m) in set(tests) and ('BTCUSD', m) in set(tests)]
def _rk(v): return _np.argsort(_np.argsort(v))
SPR = float(_np.corrcoef(_rk([x[1] for x in _c]), _rk([x[2] for x in _c]))[0, 1]); NC = len(_c)
cc = Counter(CAT[(i, m)] for i in INST for m in ns)
tot_sig = {i: sum(single[(i, m, 'SEMUA')]['tot'] for m in ns if (i, m, 'SEMUA') in single) for i in INST}; tot_tr = {i: sum(single[(i, m, 'SEMUA')]['n'] for m in ns if (i, m, 'SEMUA') in single) for i in INST}
bl = lambda i, d, p: BL[(i, p, d)]
INV = '''| Kelompok | Metode (lokasi) | Definisi sinyal dan parameter bawaan | BUY / SELL / netral | Diketahui | Dapat diuji? | Catatan |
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
| Backtest bawaan | `backtest.dart` (beli ≥60%, jual <35%, SL 2 ATR, TP 3 ATR) dan `smcbt.dart` | Aturan evaluasi lain | - | - | Tidak dipakai | Aturan SELL bawaan berbeda dari `verdictOf`; riset ini memakai protokol standar tunggal |'''
rep = f'''# SAHAM TEORI — FULL METHOD STATISTICAL RANKING

Penelitian statistik seluruh metode analisis aplikasi Saham Teori pada XAUUSD dan BTCUSD (M5). Branch riset `research/full-method-ranking`. `lib/`, `main`, APK, UI, sinyal: **tidak disentuh**. Sumber data: **Deriv API** (bukan MT5), snapshot beku. Ini pengujian statistik, bukan klaim strategi.

## Bagian 1 — Ringkasan Eksekutif

**Temuan utama: tidak ada metode yang terbukti memiliki win rate lebih tinggi daripada pembanding acak dengan bukti memadai di OOS, pada XAUUSD maupun BTCUSD.** Tidak ada metode di kategori "Kinerja terbaik dengan bukti memadai" ({cc.get("Kinerja terbaik dengan bukti memadai", 0)}) maupun "Menarik tetapi masih eksploratori" ({cc.get("Menarik tetapi masih eksploratori", 0)}).

- **Cakupan:** {len(ns)} metode non-zona (BB S6/S7 hanya XAUUSD) (+3 event zona dilaporkan terpisah) dari kode aplikasi; {tot_sig["XAUUSD"]:,} sinyal (XAU) dan {tot_sig["BTCUSD"]:,} sinyal (BTC) setelah deduplikasi rising-edge, menghasilkan {tot_tr["XAUUSD"]:,} dan {tot_tr["BTCUSD"]:,} trade simulasi (satu posisi per metode). Hasil IS/OOS 60/40 dibekukan; pembanding = entri acak pada setiap candle dengan arah yang sama.
- **Win rate tertinggi (OOS, sampel ≥30 trade berputusan):** XAUUSD: {fmt("XAUUSD", top("XAUUSD"))}. BTCUSD: {fmt("BTCUSD", top("BTCUSD"))}. Semua selisih terhadap acak tidak signifikan setelah koreksi Benjamini-Hochberg ({len(tests)} uji), dan CI95 hampir selalu mencakup 0.
- **Expectancy terbaik (OOS):** XAUUSD: {fmte("XAUUSD", topexp("XAUUSD"))}. BTCUSD: {fmte("BTCUSD", topexp("BTCUSD"))}. Nilai ini kecil dan tidak signifikan; protokol 1R=1 ATR tanpa biaya (spread/slippage tidak dimodelkan) sehingga hasil nyata akan lebih rendah.
- **Konsistensi OOS:** Dari {len(tests)} uji OOS, {pos05} metode nominal lebih baik dari acak (p<0.05) dan {neg05} **lebih buruk** dari acak; total {pos05+neg05} uji ini hanya sedikit di atas yang diharapkan secara kebetulan (≈{0.05*len(tests):.1f} untuk dua sisi), tetapi condong ke sisi negatif. Setelah BH, {len(sig)} uji bertahan: {', '.join(f'{i[:3]} {m}' for i, m in sig)}; semuanya **lebih buruk** dari acak (BTCUSD). Ini tidak diperlakukan sebagai bukti prediktif terbalik: tidak ada hipotesis arah-terbalik yang ditetapkan sebelumnya dan sampelnya hanya satu tahun.
- **XAUUSD vs BTCUSD:** tidak menunjukkan pola yang sama: korelasi peringkat (Spearman) excess WR OOS antar instrumen untuk {NC} metode yang diuji di keduanya = {SPR:+.2f}.
- **Multi-timeframe:** keselarasan arah struktur M15/H1/H4 dengan sinyal M5 **tidak** meningkatkan win rate (selisih selaras−konflik −1.2 s/d +0.5 pp, semua CI mencakup 0).
- **Volatilitas:** tidak ada rezim volatilitas dengan excess yang konsisten; (pooled) BTC rezim normal paling lemah (−1.5 pp OOS), XAU rezim tinggi sedikit negatif; selebihnya tidak berbeda dari 0.
- **Kombinasi:** tidak dijalankan karena hasil single method tidak memberi alasan (tidak ada metode yang layak dikombinasikan).
- **Tanpa bukti prediktif:** hampir semua metode ({cc.get("Tidak menunjukkan keunggulan", 0)} dari {len(INST)*len(ns)} kombinasi metode×instrumen, termasuk 3 yang signifikan lebih buruk dari acak) tidak menunjukkan keunggulan; {cc.get("Tidak dapat diuji (OOS < 30 trade)", 0)} tidak dapat diuji (sampel OOS <30); {cc.get("Tidak stabil antara IS dan OOS", 0)} tidak stabil IS/OOS.

## Bagian 2 — Inventaris Metode

Dibaca dari kode aktual (`lib/*.dart`, 60+ berkas). Hanya metode yang menghasilkan arah BUY/SELL secara objektif dan dapat dihitung tanpa I/O diuji.

{INV}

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
- **Pembanding (baseline):** protokol yang sama pada SETIAP candle dengan arah yang sama (beli saja / jual saja), per periode. Baseline XAUUSD OOS: beli {100*bl("XAUUSD", 1, "OOS")["wr"]:.1f}%, jual {100*bl("XAUUSD", -1, "OOS")["wr"]:.1f}%; BTCUSD OOS: beli {100*bl("BTCUSD", 1, "OOS")["wr"]:.1f}%, jual {100*bl("BTCUSD", -1, "OOS")["wr"]:.1f}%. Excess = WR metode − baseline arah yang sama.
- **Statistik:** bootstrap blok-minggu (3.000 resample) untuk CI95 dan p dua sisi (terhadap baseline); koreksi Benjamini-Hochberg atas {len(tests)} uji OOS non-zona (keluarga terpisah untuk 3 zona); autokorelasi lag-1 hasil trade dicatat di CSV; metode dengan <30 trade berputusan di OOS diberi label "Tidak dapat diuji" (hasil ditampilkan sebagai deskriptif).
- **IS/OOS:** 60/40 kronologis per instrumen, batas dibekukan (sama dengan riset SMC Fase 1). Tidak ada parameter diubah atau dipilih; ranking utama memakai OOS.
- **Kategori:** *Kinerja terbaik dengan bukti memadai* = excess OOS>0, CI95 bawah>0, p-BH<0.10, ≥100 trade OOS, excess IS searah; *Menarik tetapi eksploratori* = excess OOS>0, p mentah<0.05, IS searah, tetapi tidak memenuhi bukti memadai; *Tidak stabil* = tanda excess IS dan OOS berbeda dengan p<0.10 di salah satunya; *Tidak dapat diuji* = <30 trade OOS; sisanya *Tidak menunjukkan keunggulan* (dengan catatan bila signifikan lebih buruk dari acak).
- **Look-ahead:** semua sinyal dihitung dari prefix (tidak ada candle masa depan). Kestabilan terhadap perpanjangan data hanya diaudit untuk event SMC (`SMC_LOOKAHEAD_AUDIT.md`: break/sweep stabil, FVG tidak stabil); detektor lain (teori, Bollinger, Butterfly, divergence) dihitung kausal tetapi **kestabilan prefix belum diaudit terpisah**. `analyze()` di aplikasi memakai seluruh data yang dimuat sehingga `autoSwing` dan indikator bergantung pada panjang jendela; riset memakai 1000 candle.

## Bagian 5 — Ranking XAUUSD (win rate OOS, protokol standar)

Urut win rate OOS; semua metode non-zona. Excess dalam poin persentase terhadap baseline arah sama; MaxDD dalam R.

{TAB[("wr", "XAUUSD")]}

**Ranking expectancy (R, OOS):**

{chr(10).join(TAB[("exp", "XAUUSD")].split(chr(10))[:14])}

**Ranking Profit Factor (OOS), 10 teratas:**

{chr(10).join(TAB[("pf", "XAUUSD")].split(chr(10))[:12])}

**Akurasi arah (terpisah dari win rate; OOS, dari Open k+1):**

{ACC["XAUUSD"]}

**Event zona (bukan sinyal arah aplikasi; tidak masuk ranking):**

{TAB[("zone", "XAUUSD")]}

## Bagian 6 — Ranking BTCUSD

{TAB[("wr", "BTCUSD")]}

**Ranking expectancy (R, OOS):**

{chr(10).join(TAB[("exp", "BTCUSD")].split(chr(10))[:14])}

**Ranking Profit Factor (OOS), 10 teratas:**

{chr(10).join(TAB[("pf", "BTCUSD")].split(chr(10))[:12])}

**Akurasi arah (OOS):**

{ACC["BTCUSD"]}

**Event zona:**

{TAB[("zone", "BTCUSD")]}

### Ranking gabungan XAUUSD + BTCUSD (hanya metrik ternormalisasi)

Hanya metode dengan ≥30 trade berputusan OOS di kedua instrumen; metrik = excess WR (pp) dan excess ExpR terhadap baseline, dirata-rata.

{chr(10).join(CT)}

### Konsistensi IS/OOS (30 baris pertama; yang arahnya berbeda lebih dulu)

{chr(10).join(CC)}

### Metode dengan sampel OOS di bawah ambang (deskriptif, tidak boleh jadi juara)

{chr(10).join(UNT)}

Catatan multiplisitas: Butterfly BTCUSD tampak menonjol (p mentah 0.003) tetapi hanya 26 trade OOS; dengan ≈{len(tests)+len(unt)} uji, p terkoreksi BH ≈ {min(1, 0.0027*(len(tests)+len(unt))):.2f} (tidak signifikan). Layak diamati lagi pada data lebih panjang, bukan disimpulkan.

## Bagian 7 — Perbandingan Multi-Timeframe

Definisi: struktur TF besar = `analyzeSmc().trend` pada candle HTF **lengkap** (agregasi M5 beku), tersedia sejak penutupan candle HTF terakhir. *Selaras* = arah sinyal sama dengan struktur HTF; *Konflik* = berlawanan. Excess dihitung terhadap baseline pada kondisi keselarasan yang sama; dipooled atas semua metode non-zona (kelompok sinyal saling tumpang-tindih antar metode, sehingga n ini bukan sampel independen; CI memakai blok-minggu).

{chr(10).join(MTL)}

Per metode (hanya metode kunci; OOS):

{chr(10).join(MTM)}

**Kesimpulan MTF:** tidak ada bukti bahwa keselarasan M5 dengan M15/H1/H4 meningkatkan win rate; konflik arah juga tidak meningkatkan risiko pembalikan secara terukur.

### Kondisi volatilitas (pooled semua metode; tercile ATR/close dari IS, dibekukan)

{chr(10).join(RGL)}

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
'''
open('../rank_data/SAHAM_TEORI_FULL_METHOD_STATISTICAL_RANKING.md', 'w').write(rep); print(len(rep)); print(rep[:3800])
