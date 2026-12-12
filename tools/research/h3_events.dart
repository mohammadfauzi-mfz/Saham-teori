// H3: inventaris OB + metadata displacement + penyaringan sampel (T0, E, A1, sensor, S1-filter, penjarangan 80). TANPA outcome:
// tidak ada TP/SL/R/win/MFE/MAE di berkas ini. Tidak mengimpor bt_common.dart maupun h3_outcome.dart.
import 'dart:math' as math;
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';

const h3Warm = 600, h3Win = 600, h3Hor = 80, h3Gap = 80;
const h3Groups = ['ATR-only', 'FVG-only', 'ATR+FVG', 'Weak'];

/// Metadata displacement pada candle break i (rumus sama dengan `_evalDisp`; ambang = SmcParams apa adanya).
class Md {
  double atrPrev = 0, bodyAtr = 0, bodyRatio = 0;
  bool dirOk = false, dBA = false, dR = false, fvg = false, pending = false;
  bool get atrPath => dirOk && dBA && dR;
  int get group => (atrPath && fvg) ? 2 : (atrPath ? 0 : (fvg ? 1 : 3));
  bool get strong => group != 3;
  /// Valid: ATR sebelum break > 0 dan candle brk+1 sudah ada.
  bool get valid => atrPrev > 0 && !pending;
}

Md calcDisp(List<Candle> a, int i, bool bull) {
  final m = Md(), c = a[i], n = a.length;
  final rg = c.h - c.l, body = (c.c - c.o).abs();
  m.atrPrev = i >= 1 ? atrAtIndex(a, i - 1) : 0;
  m.bodyAtr = m.atrPrev > 0 ? body / m.atrPrev : 0;
  m.bodyRatio = rg > 0 ? body / rg : 0;
  m.dirOk = bull ? c.c > c.o : c.c < c.o;
  m.dBA = m.atrPrev > 0 && m.bodyAtr >= SmcParams.mssBodyAtr;
  m.dR = rg > 0 && m.bodyRatio >= SmcParams.mssBodyRatio;
  if (i + 1 < n && i >= 1) {
    final i0 = math.max(0, i - 100);
    var rs = 0.0;
    for (var j = i0; j < i; j++) {
      rs += a[j].h - a[j].l;
    }
    final minGap = SmcParams.mssFvgGap * rs / (i - i0);
    m.fvg = bull ? a[i + 1].l - a[i - 1].h > minGap : a[i - 1].l - a[i + 1].h > minGap;
  } else {
    m.pending = true;
  }
  return m;
}

class H3Event {
  final String code, kind; // kind: INIT / BOS / CHoCH
  final bool bull;
  final int fromIdx, brkIdx, fromMs, brkMs;
  final double lo, hi;
  Md md;
  int touchIdx = -1;
  bool a1 = false, sensor = false, s1Filter = false, inPool = false, thin80 = false;
  String state = 'open'; // touched | open | invalid | expired
  String? partial; // null | partial_smc_window | partial_touch_window: alasan eksklusi (candle parsial/tak terverifikasi pada jendela)
  H3Event(this.code, this.kind, this.bull, this.fromIdx, this.brkIdx, this.fromMs, this.brkMs, this.lo, this.hi, this.md);
  /// Kunci identitas lintas pengambilan = timestamp (bukan indeks).
  String get id => '$code|15m|${bull ? 'B' : 'S'}|$fromMs|$brkMs';
  bool get touched => touchIdx >= 0;
  int get dir => bull ? 1 : -1;
}

/// Sentuhan pertama (candle pertama setelah brk dengan l <= hi && h >= lo); invalid bila close lebih dulu melewati sisi jauh; kedaluwarsa > obMaxAge candle.
void scanTouch(List<Candle> a, H3Event e) {
  final n = a.length;
  for (var j = e.brkIdx + 1; j < n; j++) {
    if (j - e.brkIdx > SmcParams.obMaxAge) {
      e.state = 'expired';
      return;
    }
    final c = a[j];
    final ov = c.l <= e.hi && c.h >= e.lo;
    final far = e.bull ? c.c < e.lo : c.c > e.hi;
    if (ov) {
      e.touchIdx = j;
      e.state = 'touched';
      e.a1 = far;
      return;
    }
    if (far) {
      e.state = 'invalid';
      return;
    }
  }
  e.state = 'open';
}

/// Inventaris OB stride 1 dengan jendela 600 candle. Evaluasi hanya untuk candle break t dengan open >= T0 (candle sebelum T0 hanya konteks).
/// Event eligible bila candle OB (fromMs) DAN candle break (brkMs) dibuka pada/setelah T0.
List<H3Event> inventoryOb(String code, List<Candle> a, {required int t0Ms}) {
  final n = a.length;
  final i0 = a.indexWhere((c) => c.t.millisecondsSinceEpoch >= t0Ms);
  if (i0 < 0) return [];
  final out = <H3Event>[];
  final seen = <String>{};
  for (var t = math.max(h3Warm, i0); t < n; t++) {
    final ws = t - (h3Win - 1);
    final sm = analyzeSmc(a.sublist(ws, t + 1));
    if (sm == null) continue;
    for (final z in sm.hist) {
      if (z.kind != 'OB' || ws + z.brk != t) continue;
      final fromIdx = ws + z.from;
      final fromMs = a[fromIdx].t.millisecondsSinceEpoch, brkMs = a[t].t.millisecondsSinceEpoch;
      if (fromMs < t0Ms || brkMs < t0Ms) continue; // filter T0
      SmcBreak? b;
      for (final x in sm.allBreaks) {
        if (x.to == z.brk && x.bull == z.bull) b = x;
      }
      if (b == null) continue;
      final kind = b.kind == BreakKind.init ? 'INIT' : (b.kind == BreakKind.bos ? 'BOS' : 'CHoCH');
      final e = H3Event(code, kind, z.bull, fromIdx, t, fromMs, brkMs, z.lo, z.hi, calcDisp(a, t, z.bull));
      if (!seen.add(e.id)) continue; // duplikasi identitas
      out.add(e);
    }
  }
  return out;
}

int cmpEvents(H3Event x, H3Event y) {
  var c = x.touchIdx.compareTo(y.touchIdx);
  if (c != 0) return c;
  c = x.brkIdx.compareTo(y.brkIdx);
  return c != 0 ? c : x.fromIdx.compareTo(y.fromIdx);
}

/// Penjarangan kronologis dari awal: jarak touchIdx >= gap.
List<H3Event> thinForward(List<H3Event> xs, int gap) {
  final s = [...xs]..sort(cmpEvents);
  final out = <H3Event>[];
  for (final e in s) {
    if (out.isEmpty || e.touchIdx - out.last.touchIdx >= gap) out.add(e);
  }
  return out;
}

int weekOf(int ms) => (ms + 3 * 86400000) ~/ 604800000; // pekan UTC mulai Senin 00:00

/// Urutan penyaringan: tersentuh -> bukan A1 -> tak tersensor -> bukan S1-filter -> penjarangan 80. Metadata tidak valid dikeluarkan.
/// [a] harus sudah dipotong pada E dan tanpa candle berjalan.
List<H3Event> buildSample(String code, List<Candle> a, {required int t0Ms, List<H3Event>? inventory, Set<int> partialMs = const {}}) {
  final inv = inventory ?? inventoryOb(code, a, t0Ms: t0Ms);
  final n = a.length;
  final pIdx = [for (var i = 0; i < n; i++) if (partialMs.contains(a[i].t.millisecondsSinceEpoch)) i];
  bool anyIn(int lo, int hi) => pIdx.any((i) => i >= lo && i <= hi);
  for (final e in inv) {
    e.partial = anyIn(e.brkIdx - (h3Win - 1), e.brkIdx + 1) ? 'partial_smc_window' : null;
    scanTouch(a, e);
    if (e.touched && e.partial == null && anyIn(e.touchIdx - 14, e.touchIdx + 1)) e.partial = 'partial_touch_window';
    if (!e.touched) continue;
    e.sensor = e.touchIdx + h3Hor > n - 1;
    if (!e.sensor) {
      final o = a[e.touchIdx + 1].o;
      e.s1Filter = e.bull ? o < e.lo : o > e.hi;
    }
    e.inPool = !e.a1 && !e.sensor && !e.s1Filter && e.md.valid && e.partial == null;
  }
  final pool = inv.where((e) => e.inPool).toList();
  final thin = thinForward(pool, h3Gap);
  for (final e in thin) {
    e.thin80 = true;
  }
  return inv;
}

double mdeOf(int nStrong, int nWeak, double eventsPerWeek, {double sigma = 1.4, double rho = 0.05}) =>
    2.8 * sigma * math.sqrt(1 / nStrong + 1 / nWeak) * math.sqrt(1 + (eventsPerWeek - 1) * rho);

class InstrCounts {
  final String code;
  final int strong, weak;
  final Set<int> weeks;
  const InstrCounts(this.code, this.strong, this.weak, this.weeks);
  int get n => strong + weak;
  double get perWeek => weeks.isEmpty ? 0 : n / weeks.length;
  double get mde => (strong == 0 || weak == 0 || weeks.isEmpty) ? double.nan : mdeOf(strong, weak, perWeek);
}

/// Hitungan sampel utama (penjarangan 80) dari hasil [buildSample]; pekan menurut open candle entri (touchIdx+1).
InstrCounts countSample(String code, List<Candle> a, List<H3Event> inv) {
  var s = 0, w = 0;
  final wk = <int>{};
  for (final e in inv.where((e) => e.thin80)) {
    if (e.md.strong) {
      s++;
    } else {
      w++;
    }
    wk.add(weekOf(a[e.touchIdx + 1].t.millisecondsSinceEpoch));
  }
  return InstrCounts(code, s, w, wk);
}

/// Sensitivitas penjarangan (preregistrasi bagian 8): dari akhir dan acak (seed eksplisit).
List<H3Event> thinBackward(List<H3Event> xs, int gap) {
  final s = [...xs]..sort(cmpEvents);
  final out = <H3Event>[];
  for (final e in s.reversed) {
    if (out.isEmpty || out.last.touchIdx - e.touchIdx >= gap) out.add(e);
  }
  return out.reversed.toList();
}

List<H3Event> thinRandom(List<H3Event> xs, int seed, int gap) {
  final s = [...xs]..shuffle(math.Random(seed));
  final acc = <H3Event>[];
  for (final e in s) {
    if (acc.every((q) => (q.touchIdx - e.touchIdx).abs() >= gap)) acc.add(e);
  }
  return acc;
}

/// Daftar event (CSV) untuk pembekuan: identitas timestamp + kategori/kovariat. TANPA outcome (tidak ada R/TP/SL/win/MFE/MAE).
const h3EventsCsvHeader =
    'id,code,fromMs,brkMs,touchMs,fromIdx,brkIdx,touchIdx,bull,kind,group,bodyAtr,bodyRatio,atrPrev,zoneAtr,preVol,sess,state,a1,sensor,s1Filter,inPool,thin80,partial';

String eventsCsv(List<Candle> a, List<H3Event> inv) {
  final sb = StringBuffer('$h3EventsCsvHeader\n');
  final sorted = [...inv]..sort((x, y) => x.brkMs != y.brkMs ? x.brkMs.compareTo(y.brkMs) : x.fromMs.compareTo(y.fromMs));
  for (final e in sorted) {
    final i0 = math.max(0, e.brkIdx - 100);
    var rs = 0.0;
    for (var j = i0; j < e.brkIdx; j++) {
      rs += a[j].h - a[j].l;
    }
    final meanRange = rs / math.max(1, e.brkIdx - i0);
    final touchMs = e.touched ? a[e.touchIdx].t.millisecondsSinceEpoch : -1;
    final h = e.touched ? DateTime.fromMillisecondsSinceEpoch(touchMs, isUtc: true).hour : -1;
    final sess = h < 0 ? 'NA' : (h < 7 ? 'Asia' : (h < 13 ? 'Eropa' : (h < 21 ? 'AS' : 'Lain')));
    sb.writeln('${e.id},${e.code},${e.fromMs},${e.brkMs},$touchMs,${e.fromIdx},${e.brkIdx},${e.touchIdx},${e.bull ? 1 : 0},${e.kind},${h3Groups[e.md.group]},'
        '${e.md.bodyAtr},${e.md.bodyRatio},${e.md.atrPrev},${e.md.atrPrev > 0 ? (e.hi - e.lo) / e.md.atrPrev : 'NA'},${e.md.atrPrev > 0 && meanRange > 0 ? e.md.atrPrev / meanRange : 'NA'},'
        '$sess,${e.state},${e.a1 ? 1 : 0},${e.sensor ? 1 : 0},${e.s1Filter ? 1 : 0},${e.inPool ? 1 : 0},${e.thin80 ? 1 : 0},${e.partial ?? ''}');
  }
  return sb.toString();
}
