import 'dart:math' as math;
import 'data.dart';
import 'liqsample.dart' show liqSession;
import 'smc.dart';

/// Fungsi analisis tambahan MODE BAYANGAN (Fase 0): berdiri sendiri, murni (tanpa I/O, tanpa state global), TIDAK dipanggil oleh
/// autoscan, skor, Learner, keputusan, maupun notifikasi. Hanya membaca data candle (dan hasil Smc yang sudah ada) tanpa mengubahnya.
/// Semua fungsi memakai candle SELESAI dan hanya data sampai indeks yang diminta (tanpa look-ahead).

// ====================================================================================================================
// 1. Adaptive Volatility Regime (persentil ATR historis)
// ====================================================================================================================

enum VolRegime { unknown, low, normal, high, extreme }

/// Parameter eksperimen (BUKAN final). Batas regime adalah PERINGKAT PERSENTIL terhadap riwayat ATR instrumen itu sendiri
/// (bukan angka ATR tetap), jadi otomatis menyesuaikan XAUUSD, BTCUSD, dan timeframe berbeda.
class VolParams {
  static const period = 14; // ATR(14) rata-rata sederhana TR, sama dengan ATR yang dipakai engine SMC
  static const lookback = 500; // jumlah nilai ATR historis (sebelum candle saat ini) sebagai pembanding
  static const minSample = 100; // riwayat minimum; kurang dari ini = unknown
  static const pLow = 0.20; // peringkat < 20% = rendah
  static const pHigh = 0.80; // peringkat >= 80% = tinggi
  static const pExtreme = 0.95; // peringkat >= 95% = ekstrem
}

class VolState {
  final VolRegime regime;
  final double atr; // ATR(14) pada indeks yang dinilai (0 bila tidak diketahui)
  final double? pct; // peringkat persentil 0..1 terhadap riwayat (null bila unknown)
  final int sample; // jumlah nilai ATR riwayat yang dipakai
  final String why;
  const VolState(this.regime, this.atr, this.pct, this.sample, this.why);
}

double _tr(List<Candle> d, int i) =>
    math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));

/// Regime volatilitas pada candle [idx] (default: candle terakhir). Hanya memakai d[0..idx].
/// Peringkat = (jumlah ATR riwayat lebih kecil + 0,5 x jumlah yang sama) / jumlah riwayat. Riwayat TIDAK memuat ATR candle [idx] sendiri.
VolState volRegimeAt(List<Candle> d, [int? idx, int lookback = VolParams.lookback, int minSample = VolParams.minSample]) {
  final i = idx ?? d.length - 1;
  if (i < 0 || i >= d.length) return const VolState(VolRegime.unknown, 0, null, 0, 'indeks di luar data');
  if (i < VolParams.period) return const VolState(VolRegime.unknown, 0, null, 0, 'data kurang untuk ATR');
  final first = math.max(VolParams.period, i - lookback); // indeks ATR pertama yang dipakai
  final tr = <double>[for (var j = first - VolParams.period + 1; j <= i; j++) _tr(d, j)];
  final atrs = <double>[];
  var s = 0.0;
  for (var j = 0; j < VolParams.period; j++) {
    s += tr[j];
  }
  atrs.add(s / VolParams.period);
  for (var j = VolParams.period; j < tr.length; j++) {
    s += tr[j] - tr[j - VolParams.period];
    atrs.add(s / VolParams.period);
  }
  final cur = atrs.last;
  final n = atrs.length - 1; // riwayat = semua kecuali candle saat ini
  if (n < minSample) return VolState(VolRegime.unknown, cur, null, n, 'riwayat ATR kurang ($n < $minSample)');
  if (!(cur > 0) || cur.isInfinite) return VolState(VolRegime.unknown, 0, null, n, 'ATR nol atau tidak valid');
  var less = 0, eq = 0;
  for (var j = 0; j < n; j++) {
    if (atrs[j] < cur) {
      less++;
    } else if (atrs[j] == cur) {
      eq++;
    }
  }
  final p = (less + 0.5 * eq) / n;
  final r = p < VolParams.pLow
      ? VolRegime.low
      : (p < VolParams.pHigh ? VolRegime.normal : (p < VolParams.pExtreme ? VolRegime.high : VolRegime.extreme));
  return VolState(r, cur, p, n, 'ATR ${cur.toStringAsFixed(4)} peringkat ${(p * 100).toStringAsFixed(0)}% dari $n riwayat');
}

// ====================================================================================================================
// 2. Liquidity Sweep + Displacement Classification
// ====================================================================================================================

/// pending = jendela pengamatan belum habis dan belum ada konfirmasi; none = jendela habis tanpa konfirmasi;
/// displacementOnly = ada candle displacement searah reversal tetapi tanpa CHoCH/MSS; choch = CHoCH searah reversal tanpa displacement;
/// mss = CHoCH searah reversal dengan displacement (definisi MSS engine SMC).
enum SweepGrade { pending, none, displacementOnly, choch, mss }

class SweepParams {
  static const gapAtr = 0.15; // celah FVG minimum (x ATR) agar candle displacement lewat jalur FVG
  static const rejWick = 0.5; // penolakan: porsi wick (sisi yang disapu) terhadap range candle penutup-kembali minimal ini
}

class SweepSignal {
  final String id; // id LiqEvent (satu kejadian = satu sinyal)
  final LiqKind kind; // fast | slow
  final bool bullReversal; // true = sweep low (reversal naik), false = sweep high (reversal turun)
  final int eventIdx, confirmedIdx;
  final SweepGrade grade;
  final int? breakIdx; // candle break CHoCH/MSS searah reversal
  final int? breakKnownIdx; // candle saat klasifikasi break itu benar-benar diketahui (MSS jalur FVG = candle sesudah break)
  final int? dispIdx; // candle displacement pertama setelah sweep
  final double dispBodyAtr; // body/ATR terkuat dari candle searah reversal dalam jendela (0 bila tak ada)
  final bool windowDone; // jendela pengamatan (confirmedIdx + window) sudah lengkap pada asOf
  final bool mssPending; // break sudah CHoCH tetapi kriteria displacement-nya belum diketahui pada asOf
  final bool primary; // false = konfirmasi yang sama sudah dipakai kejadian sebelumnya (BUKAN sinyal independen)
  final String? sharedWith; // id kejadian primer yang memakai konfirmasi yang sama
  const SweepSignal(this.id, this.kind, this.bullReversal, this.eventIdx, this.confirmedIdx, this.grade, this.breakIdx, this.breakKnownIdx,
      this.dispIdx, this.dispBodyAtr, this.windowDone, this.mssPending, this.primary, this.sharedWith);
}

bool _dirCandle(Candle c, bool bull) => bull ? c.c > c.o : c.c < c.o;

double _bodyAtr(List<Candle> d, int i, bool bull) {
  if (i < 1 || !_dirCandle(d[i], bull)) return 0;
  final atr = atrAtIndex(d, i - 1);
  return atr > 0 ? (d[i].c - d[i].o).abs() / atr : 0;
}

/// Candle displacement searah [bull] pada indeks [i] (kriteria sama dengan MSS engine SMC: body/ATR dan body/range, atau FVG searah).
/// Jalur FVG butuh candle i+1, jadi hanya sah bila i+1 <= [asOf].
bool _isDisp(List<Candle> d, int i, bool bull, int asOf) {
  if (i < 1 || i > asOf) return false;
  final c = d[i];
  if (!_dirCandle(c, bull)) return false;
  final atr = atrAtIndex(d, i - 1);
  if (!(atr > 0)) return false;
  final body = (c.c - c.o).abs(), rg = c.h - c.l;
  if (rg > 0 && body >= SmcParams.mssBodyAtr * atr && body / rg >= SmcParams.mssBodyRatio) return true;
  if (i + 1 <= asOf) {
    final gap = bull ? d[i + 1].l - d[i - 1].h : d[i - 1].l - d[i + 1].h;
    if (gap > SweepParams.gapAtr * atr) return true;
  }
  return false;
}

/// Klasifikasi setiap sweep (fast/slow; breakout dilewati) pada waktu [asOf] (default candle terakhir), hanya memakai candle dan break
/// yang SUDAH diketahui pada [asOf]. Aturan:
/// - Konfirmasi dicari pada candle SESUDAH candle konfirmasi sweep sampai confirmedIdx + [window] (selaras dengan tindak lanjut 3C-1).
/// - Break harus CHoCH searah reversal (sweep low -> CHoCH bullish). MSS bila break itu memenuhi displacement DAN kriterianya sudah diketahui.
/// - Satu konfirmasi yang sama (break atau candle displacement yang sama) hanya menjadi sinyal PRIMER untuk kejadian pertama;
///   kejadian lain yang memakainya ditandai primary=false (bukan sinyal independen).
/// Catatan: [breaks] harus berasal dari analisis atas data yang sama dengan [d] (mis. Smc.allBreaks).
List<SweepSignal> classifySweeps(List<Candle> d, List<LiqEvent> events, List<SmcBreak> breaks, {int? asOf, int? window}) {
  final last = d.length - 1;
  final at = math.min(asOf ?? last, last);
  final w = window ?? SmcParams.sweepConfirmN;
  final evs = [...events.where((e) => e.isSweep && e.confirmedAt <= at)]
    ..sort((a, b) {
      final c = a.eventIdx.compareTo(b.eventIdx);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final bks = [...breaks]..sort((a, b) => a.to.compareTo(b.to));
  final used = <String, String>{}; // kunci konfirmasi -> id kejadian primer
  final out = <SweepSignal>[];
  for (final e in evs) {
    final bull = !e.high;
    final end = math.min(at, e.confirmedAt + w);
    final done = at >= e.confirmedAt + w;
    SmcBreak? bk;
    for (final b in bks) {
      if (b.kind == BreakKind.choch && b.bull == bull && b.to > e.confirmedAt && b.to <= end) {
        bk = b;
        break;
      }
    }
    var mssKnown = false, mssPending = false;
    int? knownIdx;
    if (bk != null) {
      if (bk.isMss) {
        final ca = bk.confirmedAt;
        if (ca != null && ca <= at) {
          mssKnown = true;
        } else {
          mssPending = true;
        }
      }
      knownIdx = mssKnown ? bk.confirmedAt : bk.to;
    }
    int? dIdx;
    var maxBody = 0.0;
    for (var i = e.confirmedAt + 1; i <= end; i++) {
      final ba = _bodyAtr(d, i, bull);
      if (ba > maxBody) maxBody = ba;
      if (dIdx == null && _isDisp(d, i, bull, at)) dIdx = i;
    }
    SweepGrade g;
    if (bk != null && mssKnown) {
      g = SweepGrade.mss;
    } else if (bk != null) {
      g = SweepGrade.choch;
    } else if (dIdx != null) {
      g = SweepGrade.displacementOnly;
    } else {
      g = done ? SweepGrade.none : SweepGrade.pending;
    }
    String? key;
    if (bk != null) {
      key = 'b${bk.to}';
    } else if (dIdx != null) {
      key = 'd$dIdx${bull ? 'U' : 'D'}';
    }
    var primary = true;
    String? shared;
    if (key != null) {
      final k2 = '$key${bull ? 'U' : 'D'}';
      final prev = used[k2];
      if (prev == null) {
        used[k2] = e.id;
      } else {
        primary = false;
        shared = prev;
      }
    }
    out.add(SweepSignal(e.id, e.kind, bull, e.eventIdx, e.confirmedAt, g, bk?.to, knownIdx, dIdx, maxBody, done, mssPending, primary, shared));
  }
  return out;
}

/// Pembungkus: klasifikasi dari hasil analisis SMC yang sudah ada (hanya dibaca).
List<SweepSignal> sweepSignals(List<Candle> d, Smc sm, {int? asOf, int? window}) =>
    classifySweeps(d, sm.liqEvents, sm.allBreaks, asOf: asOf, window: window);

/// Jumlah sinyal independen (primer) per kelas; sinyal yang berbagi konfirmasi tidak dihitung ganda.
Map<SweepGrade, int> countIndependent(List<SweepSignal> s) {
  final m = <SweepGrade, int>{for (final g in SweepGrade.values) g: 0};
  for (final x in s) {
    if (x.primary) m[x.grade] = m[x.grade]! + 1;
  }
  return m;
}

// ====================================================================================================================
// 3. Structural Premium / Discount (pembanding range 100 candle)
// ====================================================================================================================

enum PdZone { unknown, discount, equilibrium, premium, outside }

class PdParams {
  static const k = 10; // swing struktur utama (sama dengan struktur utama engine SMC)
  static const maxBars = 600; // jendela data yang dipindai
  static const discountBelow = 45.0; // sama dengan zoneName engine SMC saat ini (agar sebanding)
  static const premiumAbove = 55.0;
}

class StructPivot {
  final int idx;
  final bool high;
  final double p;
  const StructPivot(this.idx, this.high, this.p);
}

/// Pivot fractal mentah (k candle kiri dan kanan; aturan seri sama dengan engine SMC) yang sudah terkonfirmasi pada [idx] (i + k <= idx).
List<StructPivot> rawPivots(List<Candle> d, int idx, {int k = PdParams.k, int maxBars = PdParams.maxBars}) {
  final end = math.min(idx, d.length - 1);
  final start = math.max(0, end - maxBars + 1);
  final raw = <StructPivot>[];
  for (var i = start + k; i + k <= end; i++) {
    var hh = true, ll = true;
    for (var j = i - k; j <= i + k; j++) {
      if (j == i) continue;
      if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
      if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
    }
    if (hh) raw.add(StructPivot(i, true, d[i].h));
    if (ll) raw.add(StructPivot(i, false, d[i].l));
  }
  return raw;
}

/// Swing fractal (k candle kiri dan kanan; aturan seri sama dengan engine SMC) yang SUDAH TERKONFIRMASI pada [idx]: pivot i sah bila i + k <= idx.
/// Pivot beruntun satu jenis digabung (yang lebih ekstrem dipertahankan) sehingga urutannya selalu bergantian high/low.
List<StructPivot> confirmedSwings(List<Candle> d, int idx, {int k = PdParams.k, int maxBars = PdParams.maxBars}) {
  final raw = rawPivots(d, idx, k: k, maxBars: maxBars);
  final out = <StructPivot>[];
  for (final p in raw) {
    if (out.isNotEmpty && out.last.high == p.high) {
      if (p.high ? p.p >= out.last.p : p.p <= out.last.p) {
        out[out.length - 1] = p;
      }
    } else {
      out.add(p);
    }
  }
  return out;
}

class StructRange {
  final double hi, lo, eq;
  final int hiIdx, loIdx;
  final int confirmedAt; // candle saat kedua ujung range sudah terkonfirmasi (pivot terbaru + k)
  final bool legUp; // true = pivot terbaru adalah high (kaki naik: low -> high)
  const StructRange(this.hi, this.lo, this.eq, this.hiIdx, this.loIdx, this.confirmedAt, this.legUp);
}

/// Dealing range = dua swing struktur terkonfirmasi terakhir yang berlawanan jenis. null bila belum ada pasangan high/low terkonfirmasi.
StructRange? structuralRange(List<Candle> d, int idx, {int k = PdParams.k}) {
  final sw = confirmedSwings(d, idx, k: k);
  if (sw.length < 2) return null;
  final a = sw[sw.length - 1], b = sw[sw.length - 2]; // bergantian: pasti berlawanan jenis
  final hiP = a.high ? a : b, loP = a.high ? b : a;
  if (!(hiP.p > loP.p)) return null;
  return StructRange(hiP.p, loP.p, (hiP.p + loP.p) / 2, hiP.idx, loP.idx, math.max(a.idx, b.idx) + k, a.high);
}

PdZone _zoneOf(double pd) => pd < PdParams.discountBelow ? PdZone.discount : (pd > PdParams.premiumAbove ? PdZone.premium : PdZone.equilibrium);

/// Posisi harga (close candle [idx]) dalam range 100 candle terakhir: rumus yang SAMA dengan Smc.pd saat ini (tanpa harga live).
double? rangePd100(List<Candle> d, [int? idx]) {
  final e = idx ?? d.length - 1;
  if (e < 0 || e >= d.length) return null;
  final r0 = math.max(0, e + 1 - 100);
  var hi = -double.infinity, lo = double.infinity;
  for (var i = r0; i <= e; i++) {
    hi = math.max(hi, d[i].h);
    lo = math.min(lo, d[i].l);
  }
  return hi > lo ? (d[e].c - lo) / (hi - lo) * 100 : 50.0;
}

class PdCompare {
  final StructRange? range;
  final double? pdStruct; // bisa < 0 atau > 100 bila harga di luar dealing range
  final double? pd100;
  final PdZone zoneStruct, zone100;
  final bool agree; // kedua metode memberi zona sama (hanya bermakna bila keduanya diketahui)
  final double? diff; // pdStruct - pd100 (poin persen)
  const PdCompare(this.range, this.pdStruct, this.pd100, this.zoneStruct, this.zone100, this.agree, this.diff);
}

/// Bandingkan Premium/Discount struktural dengan range 100 candle pada candle [idx] (default terakhir). Tidak mengganti metode yang berjalan.
PdCompare comparePd(List<Candle> d, [int? idx, int k = PdParams.k]) {
  final e = idx ?? d.length - 1;
  final p100 = rangePd100(d, e);
  final z100 = p100 == null ? PdZone.unknown : _zoneOf(p100);
  final r = e < 0 || e >= d.length ? null : structuralRange(d, e, k: k);
  if (r == null) return PdCompare(null, null, p100, PdZone.unknown, z100, false, null);
  final px = d[e].c;
  final pd = (px - r.lo) / (r.hi - r.lo) * 100;
  final zs = (px > r.hi || px < r.lo) ? PdZone.outside : _zoneOf(pd);
  return PdCompare(r, pd, p100, zs, z100, zs == z100 && zs != PdZone.unknown, p100 == null ? null : pd - p100);
}

// ====================================================================================================================
// 4. Liquidity pools + peta likuiditas (Predictive Liquidity Mapping, mode bayangan)
// ====================================================================================================================
// Pool = area tempat stop/order menumpuk. Ini PEMETAAN, bukan prediksi: tidak ada klaim probabilitas atau kepastian bahwa harga menuju level itu.

enum PoolSide { bsl, ssl } // BSL = likuiditas di atas high (buy side), SSL = di bawah low (sell side)
enum PoolScope { internal, external, unknown } // terhadap dealing range struktural: di dalam range / di ujung atau di luar range
enum PoolStatus { active, swept }

class PoolParams {
  static const approachAtr = 1.5; // jarak (x ATR) di bawah ini = APPROACHING
  static const swingKs = [10, 3]; // k pivot: struktur utama lalu internal
  static const maxSwingPerSide = 6; // swing pool aktif terdekat per sisi per k
  static const minSessionBars = 3; // sesi sebelumnya dengan candle lebih sedikit diabaikan
}

class LiqPool {
  final String id, kind, iv; // kind: EQH EQL PDH PDL PSH PSL SWH SWL
  final PoolSide side;
  final double level;
  final double? lo, hi; // batas zona (EQ: sebaran klaster); null bila level tunggal
  final int knownIdx; // candle ketika pool sah diketahui (tidak ada informasi dari candle sesudahnya)
  final PoolStatus status;
  final int? sweptIdx; // candle pertama yang wick-nya melewati level (sampai asOf)
  final PoolScope scope;
  final double distAtr; // (level - close) / ATR: positif di atas harga, negatif di bawah
  const LiqPool(this.id, this.kind, this.iv, this.side, this.level, this.lo, this.hi, this.knownIdx, this.status, this.sweptIdx, this.scope, this.distAtr);
  bool get active => status == PoolStatus.active;
}

/// Membangun pool pada candle [asOf] (default terakhir) hanya dari d[0..asOf]. [eqLevels] = Smc.eqLevels (hanya dibaca; harus berasal dari analisis
/// atas data yang sama). Sumber: EQH/EQL, PDH/PDL, High/Low sesi sebelumnya, swing high/low yang belum disapu.
List<LiqPool> buildPools(List<Candle> d, {List<EqLevel> eqLevels = const [], String iv = '', int? asOf}) {
  final at = math.min(asOf ?? d.length - 1, d.length - 1);
  if (at < 2) return const [];
  final atr = atrAtIndex(d, at);
  final px = d[at].c;
  final rng = structuralRange(d, at);
  PoolScope scopeOf(PoolSide s, double lv) {
    if (rng == null) return PoolScope.unknown;
    return s == PoolSide.bsl ? (lv >= rng.hi ? PoolScope.external : PoolScope.internal) : (lv <= rng.lo ? PoolScope.external : PoolScope.internal);
  }

  int? sweptFrom(int from, double lv, bool high) {
    for (var j = math.max(0, from); j <= at; j++) {
      if (high ? d[j].h > lv : d[j].l < lv) return j;
    }
    return null;
  }

  final out = <LiqPool>[];
  void add(String id, String kind, PoolSide s, double lv, int known, int scanFrom, {double? lo, double? hi}) {
    final sw = sweptFrom(scanFrom, lv, s == PoolSide.bsl);
    out.add(LiqPool(id, kind, iv, s, lv, lo, hi, known, sw == null ? PoolStatus.active : PoolStatus.swept, sw, scopeOf(s, lv), atr > 0 ? (lv - px) / atr : 0));
  }

  // --- EQH / EQL (klaster dari engine 3A; hanya yang sudah sah dan belum terlalu tua pada asOf) ---
  for (final e in eqLevels) {
    if (e.confirmedAt > at) continue;
    if (at - e.lastIdx > SmcParams.eqMaxAge) continue;
    final s = e.high ? PoolSide.bsl : PoolSide.ssl;
    add(e.id, e.high ? 'EQH' : 'EQL', s, e.level, e.confirmedAt, e.lastIdx + 1,
        lo: e.high ? e.level - e.tol : e.level, hi: e.high ? e.level : e.level + e.tol);
  }

  // --- PDH / PDL: hari UTC sebelumnya (hari dengan candle terakhir sebelum hari ini; hari parsial di awal data dilewati) ---
  int dayOf(Candle c) => c.t.toUtc().millisecondsSinceEpoch ~/ 86400000;
  final cur = dayOf(d[at]);
  var f = at;
  while (f > 0 && dayOf(d[f - 1]) == cur) {
    f--;
  }
  // Hari UTC "sebelumnya" yang hanya berisi sebagian kecil sesi (mis. pembukaan Minggu malam emas/forex ±22:00 UTC) bukan hari perdagangan sebenarnya:
  // pada TF intraday hari semacam itu (rentang < 6 jam) dilewati dan hari penuh sebelumnya yang dipakai. TF harian/tanpa iv tidak difilter.
  final minSpan = (iv.isNotEmpty && ivDur(iv) < const Duration(hours: 12)) ? const Duration(hours: 6) : Duration.zero;
  var endEx = f; // indeks akhir eksklusif blok hari kandidat
  for (var tries = 0; tries < 4 && endEx > 0; tries++) {
    final pk = dayOf(d[endEx - 1]);
    var s0 = endEx - 1;
    while (s0 > 0 && dayOf(d[s0 - 1]) == pk) {
      s0--;
    }
    if (d[endEx - 1].t.difference(d[s0].t) < minSpan) {
      endEx = s0;
      continue;
    }
    final t0 = d[s0].t.toUtc();
    if (s0 > 0 || (t0.hour == 0 && t0.minute == 0)) {
      var hi = -double.infinity, lo = double.infinity;
      for (var i = s0; i < endEx; i++) {
        hi = math.max(hi, d[i].h);
        lo = math.min(lo, d[i].l);
      }
      add('PDH@$pk', 'PDH', PoolSide.bsl, hi, f, f);
      add('PDL@$pk', 'PDL', PoolSide.ssl, lo, f, f);
    }
    break;
  }

  // --- High/Low sesi sebelumnya (sesi UTC sama dengan liqSession; 'off' tidak dihitung) ---
  final blocks = <List<int>>[]; // [start, end]
  String? lastKey;
  for (var i = 0; i <= at; i++) {
    final ss = liqSession(d[i].t);
    final key = ss == 'off' ? null : '${dayOf(d[i])}|$ss';
    if (key != null && key == lastKey) {
      blocks.last[1] = i;
    } else if (key != null) {
      blocks.add([i, i]);
    }
    lastKey = key;
  }
  List<int>? prev;
  for (final b in blocks) {
    if (b[1] < at) prev = b;
  }
  if (prev != null && prev[1] - prev[0] + 1 >= PoolParams.minSessionBars) {
    final st = d[prev[0]].t.toUtc();
    final startHour = {'asia': 0, 'london': 7, 'ny': 13}[liqSession(d[prev[0]].t)]!;
    if (prev[0] > 0 || (st.hour == startHour && st.minute == 0)) {
      var hi = -double.infinity, lo = double.infinity;
      for (var i = prev[0]; i <= prev[1]; i++) {
        hi = math.max(hi, d[i].h);
        lo = math.min(lo, d[i].l);
      }
      final ms = st.millisecondsSinceEpoch;
      final nm = liqSession(d[prev[0]].t);
      add('PSH:$nm@$ms', 'PSH', PoolSide.bsl, hi, prev[1] + 1, prev[1] + 1);
      add('PSL:$nm@$ms', 'PSL', PoolSide.ssl, lo, prev[1] + 1, prev[1] + 1);
    }
  }

  // --- Swing high/low yang belum disapu (k=10 struktur utama, k=3 internal; pivot kembar k=3 yang sama dengan k=10 dilewati) ---
  final seen = <String>{};
  for (final k in PoolParams.swingKs) {
    final cand = <LiqPool>[];
    for (final p in rawPivots(d, at, k: k)) {
      final key = '${p.idx}${p.high}';
      if (seen.contains(key)) continue;
      if (sweptFrom(p.idx + 1, p.p, p.high) != null) continue; // yang sudah disapu bukan pool aktif (riwayat ada di kejadian sweep)
      seen.add(key);
      final s = p.high ? PoolSide.bsl : PoolSide.ssl;
      cand.add(LiqPool('SW$k${p.high ? 'H' : 'L'}@${d[p.idx].t.toUtc().millisecondsSinceEpoch}', p.high ? 'SWH' : 'SWL', iv, s, p.p, null, null,
          p.idx + k, PoolStatus.active, null, scopeOf(s, p.p), atr > 0 ? (p.p - px) / atr : 0));
    }
    for (final s in [PoolSide.bsl, PoolSide.ssl]) {
      final l = cand.where((c) => c.side == s).toList()..sort((a, b) => a.distAtr.abs().compareTo(b.distAtr.abs()));
      out.addAll(l.take(PoolParams.maxSwingPerSide));
    }
  }
  return out;
}

/// Peta likuiditas pada [asOf]: pool aktif terdekat di atas/bawah harga, pool yang sedang didekati, dan breakout (dipisah dari sweep).
class LiqMap {
  final int asOf;
  final double price, atr;
  final List<LiqPool> pools;
  final List<LiqEvent> breakouts; // penembusan yang BUKAN sweep (tidak close kembali dalam jendela): tidak dianggap reversal
  const LiqMap(this.asOf, this.price, this.atr, this.pools, this.breakouts);
  List<LiqPool> get above => [for (final p in pools) if (p.active && p.side == PoolSide.bsl) p]..sort((a, b) => a.distAtr.compareTo(b.distAtr));
  List<LiqPool> get below => [for (final p in pools) if (p.active && p.side == PoolSide.ssl) p]..sort((a, b) => b.distAtr.compareTo(a.distAtr));
  LiqPool? get nearestAbove => above.isEmpty ? null : above.first;
  LiqPool? get nearestBelow => below.isEmpty ? null : below.first;
  List<LiqPool> get approaching => [for (final p in pools) if (p.active && p.distAtr.abs() <= PoolParams.approachAtr) p];
}

LiqMap mapLiquidity(List<Candle> d, List<LiqPool> pools, List<LiqEvent> events, {int? asOf}) {
  final at = math.min(asOf ?? d.length - 1, d.length - 1);
  return LiqMap(at, at < 0 ? 0 : d[at].c, at < 2 ? 0 : atrAtIndex(d, at), pools,
      [for (final e in events) if (!e.isSweep && e.confirmedAt <= at) e]);
}

// ====================================================================================================================
// 5. Skenario likuiditas 7 tahap (BUKAN sinyal BUY/SELL)
// ====================================================================================================================

/// Urutan tahap skenario: Liquidity Pool → Sweep → Rejection → Displacement → MSS/CHoCH → OB/FVG → Potential Entry.
/// Tahap lebih tinggi hanya bila kondisinya terpenuhi; sentuhan zona atau wick saja tidak pernah menaikkan tahap melewati SWEPT/REJECTED.
enum LiqStage { identified, approaching, swept, rejected, displacement, confirmed, entrySetup }

class LiqCase {
  final String id; // id pool (identified/approaching) atau id kejadian sweep
  final bool bull; // true = skenario naik (SSL disapu), false = skenario turun (BSL disapu)
  final LiqStage stage;
  final double level;
  final String? poolId, eventId;
  final int? sweepIdx, dispIdx, breakIdx;
  final SweepGrade? grade;
  final bool rejection; // wick/penutupan menolak level setelah sweep
  final bool contested; // ada impuls berlawanan yang sama kuat/lebih kuat: momentum dominan belum tentu berbalik
  final bool invalidated; // close melewati ekstrem sweep sesudah konfirmasi: skenario gugur
  final SmcZone? zone;
  final double? entry, sl, target, rr;
  final String why;
  const LiqCase(this.id, this.bull, this.stage, this.level, this.poolId, this.eventId, this.sweepIdx, this.dispIdx, this.breakIdx, this.grade,
      this.rejection, this.contested, this.invalidated, this.zone, this.entry, this.sl, this.target, this.rr, this.why);
}

bool _rejected(List<Candle> d, LiqEvent e) {
  final c = d[e.confirmedAt];
  final rg = c.h - c.l;
  if (!(rg > 0)) return false;
  final wick = e.high ? c.h - math.max(c.o, c.c) : math.min(c.o, c.c) - c.l;
  final opp = e.high ? c.c < c.o : c.c > c.o;
  return wick / rg >= SweepParams.rejWick || (opp && (c.c - c.o).abs() / rg >= 0.5);
}

/// Membangun skenario pada [asOf] (default terakhir) hanya dari d[0..asOf]. [signals] = classifySweeps(..., asOf: asOf) dan [events] = Smc.liqEvents
/// dari analisis atas data yang sama; [zones] = Smc.obs + Smc.fvgs (hanya OB/FVG dipakai; validitas zona dinilai ulang dari candle sampai asOf,
/// bukan dari status engine yang bisa memuat informasi lebih baru).
List<LiqCase> buildCases(List<Candle> d, List<LiqPool> pools, List<SweepSignal> signals, List<LiqEvent> events, List<SmcZone> zones, {int? asOf}) {
  final at = math.min(asOf ?? d.length - 1, d.length - 1);
  final out = <LiqCase>[];
  if (at < 2) return out;
  final evById = {for (final e in events) e.id: e};
  // 1) pool aktif: IDENTIFIED / APPROACHING
  for (final p in pools) {
    if (!p.active) continue;
    final near = p.distAtr.abs() <= PoolParams.approachAtr;
    out.add(LiqCase(p.id, p.side == PoolSide.ssl, near ? LiqStage.approaching : LiqStage.identified, p.level, p.id, null, null, null, null, null,
        false, false, false, null, null, null, null, null, near ? 'Harga ${p.distAtr.abs().toStringAsFixed(1)} ATR dari ${p.kind}: belum ada sweep.' : 'Pool ${p.kind} teridentifikasi.'));
  }
  // 2) kejadian sweep
  for (final sg in signals) {
    final e = evById[sg.id];
    if (e == null || e.confirmedAt > at) continue;
    final bull = !e.high;
    var stage = LiqStage.swept;
    final rej = _rejected(d, e);
    if (rej) stage = LiqStage.rejected;
    if (sg.dispIdx != null) stage = LiqStage.displacement;
    final confirmed = sg.grade == SweepGrade.choch || sg.grade == SweepGrade.mss;
    if (confirmed) stage = LiqStage.confirmed;
    // gugur: close melewati ekstrem sweep setelah candle konfirmasi sweep
    var invalid = false;
    for (var j = e.confirmedAt + 1; j <= at; j++) {
      if (bull ? d[j].c < e.extreme : d[j].c > e.extreme) {
        invalid = true;
        break;
      }
    }
    if (invalid) stage = LiqStage.swept;
    // momentum berlawanan: impuls searah level yang sama kuat atau lebih kuat dari impuls reversal dalam jendela
    var oppMax = 0.0;
    final wEnd = math.min(at, e.confirmedAt + SmcParams.sweepConfirmN);
    for (var j = e.confirmedAt + 1; j <= wEnd; j++) {
      if (_isDisp(d, j, !bull, at)) {
        final b = _bodyAtr(d, j, !bull);
        if (b > oppMax) oppMax = b;
      }
    }
    final contested = oppMax > 0 && oppMax >= sg.dispBodyAtr;
    // OB/FVG valid + retracement + invalidasi + RR (hanya bila terkonfirmasi, tidak gugur, tidak diperebutkan)
    SmcZone? zone;
    double? entry, sl, target, rr;
    if (stage == LiqStage.confirmed && !contested && sg.breakKnownIdx != null) {
      final known = sg.breakKnownIdx!;
      final zs = [...zones.where((z) => (z.kind == 'OB' || z.kind == 'FVG') && z.bull == bull && z.from >= e.extremeIdx && z.brk <= at)]
        ..sort((a, b) => b.from.compareTo(a.from));
      for (final z in zs) {
        var dead = false;
        for (var j = z.brk + 1; j <= at; j++) {
          if (bull ? d[j].c < z.lo : d[j].c > z.hi) {
            dead = true;
            break;
          }
        }
        if (dead) continue;
        var touched = false;
        for (var j = known + 1; j <= at; j++) {
          if (d[j].l <= z.hi && d[j].h >= z.lo) {
            touched = true;
            break;
          }
        }
        if (!touched) continue;
        final en = bull ? z.hi : z.lo;
        final risk = bull ? en - e.extreme : e.extreme - en;
        if (!(risk > 0)) continue;
        LiqPool? tg;
        for (final p in pools) {
          if (!p.active || p.side != (bull ? PoolSide.bsl : PoolSide.ssl)) continue;
          if (bull ? p.level <= en : p.level >= en) continue;
          if (tg == null || (bull ? p.level < tg.level : p.level > tg.level)) tg = p;
        }
        if (tg == null) continue;
        zone = z;
        entry = en;
        sl = e.extreme;
        target = tg.level;
        rr = (tg.level - en).abs() / risk;
        stage = LiqStage.entrySetup;
        break;
      }
    }
    final why = StringBuffer(bull ? 'Sweep SSL ' : 'Sweep BSL ')
      ..write('${e.tag.isEmpty ? e.source : e.tag} ${e.level.toStringAsFixed(2)}')
      ..write(' (${e.kind == LiqKind.fast ? 'cepat' : 'lambat'}). ');
    if (invalid) {
      why.write('Gugur: close melewati ekstrem sweep. ');
    } else if (stage == LiqStage.entrySetup) {
      why.write('Terkonfirmasi ${sg.grade == SweepGrade.mss ? 'MSS' : 'CHoCH'}, retracement ke ${zone!.kind}; invalidasi di ekstrem sweep. ');
    } else if (stage == LiqStage.confirmed) {
      why.write(contested ? 'Terkonfirmasi tetapi momentum berlawanan masih kuat. ' : 'Terkonfirmasi ${sg.grade == SweepGrade.mss ? 'MSS' : 'CHoCH'}; belum ada retracement ke OB/FVG valid. ');
    } else if (stage == LiqStage.displacement) {
      why.write('Ada displacement tetapi belum ada CHoCH/MSS. ');
    } else if (stage == LiqStage.rejected) {
      why.write('Ada penolakan, belum ada displacement/CHoCH. ');
    } else {
      why.write('Hanya sweep (wick); belum ada konfirmasi. ');
    }
    out.add(LiqCase(e.id, bull, stage, e.level, null, e.id, e.eventIdx, sg.dispIdx, sg.breakIdx, sg.grade, rej, contested, invalid, zone, entry, sl, target, rr, why.toString()));
  }
  return out;
}

// ====================================================================================================================
// 6. Pembungkus mode bayangan + pembanding dengan mesin existing (hanya baca)
// ====================================================================================================================

/// Candle terakhir yang belum selesai (waktu buka + durasi > [now]) dibuang. Pemanggil yang memberi data live memakai ini sebelum analisis.
List<Candle> closedFor(List<Candle> d, String iv, DateTime now) {
  if (d.length < 2) return d;
  return d.last.t.add(ivDur(iv)).isAfter(now) ? d.sublist(0, d.length - 1) : d;
}

class ShadowView {
  final int asOf;
  final bool droppedForming; // candle terakhir belum selesai: diabaikan (asOf = candle selesai terakhir)
  final VolState vol;
  final PdCompare pd;
  final LiqMap map;
  final List<SweepSignal> signals;
  final List<LiqCase> cases;
  const ShadowView(this.asOf, this.droppedForming, this.vol, this.pd, this.map, this.signals, this.cases);
  /// Tahap tertinggi skenario yang masih berlaku untuk arah [bull] (null bila tidak ada).
  LiqStage? best(bool bull) {
    LiqStage? b;
    for (final c in cases) {
      if (c.bull != bull || c.invalidated) continue;
      if (b == null || c.stage.index > b.index) b = c.stage;
    }
    return b;
  }
}

/// Analisis bayangan lengkap. [sm] harus berasal dari analisis atas data [d] yang sama. Bila [now] dan [iv] diberikan dan candle terakhir belum
/// selesai, seluruh perhitungan berakhir pada candle selesai terakhir (kejadian/zona/break yang bergantung candle itu tidak dipakai).
ShadowView shadowAnalyze(List<Candle> d, Smc sm, {String iv = '', DateTime? now}) {
  var at = d.length - 1;
  var dropped = false;
  if (now != null && iv.isNotEmpty && d.length >= 2 && d.last.t.add(ivDur(iv)).isAfter(now)) {
    at = d.length - 2;
    dropped = true;
  }
  final vol = volRegimeAt(d, at);
  final pd = comparePd(d, at);
  final pools = buildPools(d, eqLevels: sm.eqLevels, iv: iv, asOf: at);
  final map = mapLiquidity(d, pools, sm.liqEvents, asOf: at);
  final sig = classifySweeps(d, sm.liqEvents, sm.allBreaks, asOf: at);
  final cases = buildCases(d, pools, sig, sm.liqEvents, [...sm.obs, ...sm.fvgs], asOf: at);
  return ShadowView(at, dropped, vol, pd, map, sig, cases);
}

enum ShadowAgreement { noExisting, aligned, weakShadow, conflict }

class ShadowCompare {
  final ShadowAgreement agreement;
  final bool? existingBuy;
  final LiqStage? sameDir, oppositeDir; // tahap tertinggi skenario searah / berlawanan dengan setup existing
  final String note;
  const ShadowCompare(this.agreement, this.existingBuy, this.sameDir, this.oppositeDir, this.note);
}

/// Membandingkan setup mesin existing (sm.setup, hanya dibaca) dengan skenario bayangan. Tidak memengaruhi keputusan apa pun.
ShadowCompare compareWithExisting(Smc sm, ShadowView v) {
  final u = sm.setup;
  if (u == null) {
    final b = v.best(true), s = v.best(false);
    final hi = (b != null && b.index >= LiqStage.confirmed.index) || (s != null && s.index >= LiqStage.confirmed.index);
    return ShadowCompare(ShadowAgreement.noExisting, null, null, null, hi ? 'Mesin existing tanpa setup; skenario bayangan sudah terkonfirmasi.' : 'Keduanya tanpa setup terkonfirmasi.');
  }
  final same = v.best(u.buy), opp = v.best(!u.buy);
  bool conf(LiqStage? s) => s != null && s.index >= LiqStage.confirmed.index;
  if (conf(same)) return ShadowCompare(ShadowAgreement.aligned, u.buy, same, opp, 'Setup existing searah skenario likuiditas terkonfirmasi.');
  if (conf(opp)) return ShadowCompare(ShadowAgreement.conflict, u.buy, same, opp, 'Skenario likuiditas terkonfirmasi BERLAWANAN dengan setup existing.');
  return ShadowCompare(ShadowAgreement.weakShadow, u.buy, same, opp, 'Setup existing tanpa dukungan skenario likuiditas terkonfirmasi.');
}
