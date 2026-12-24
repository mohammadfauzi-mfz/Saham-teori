// Read-Only Data Adapter + kalkulasi Observer.
// Engine existing (analyzeSmc, Indicators) hanya DIPANGGIL/DIBACA; tidak ada yang ditulis/diubah. Kalkulasi tambahan (HH/HL, kualitas OB point-in-time, setup,
// klasifikasi) hidup di sini saja.
import 'dart:math' as math;
import '../data.dart';
import '../indicators.dart';
import '../smc.dart';
import 'obs_sim.dart';
import 'obs_types.dart';

/// Satu timeframe: candle tertutup + hasil engine (dibaca).
class ObsFrame {
  final String iv;
  final List<Candle> d;
  final Smc? sm;
  final Indicators? ind;
  const ObsFrame(this.iv, this.d, this.sm, this.ind);
  bool get ok => sm != null && ind != null && d.length >= 60;
  double? atrAt(int i) {
    final a = ind?.atr;
    if (a == null || i < 0 || i >= a.length) return null;
    final v = a[i];
    return (v.isNaN || !(v > 0)) ? null : v;
  }
}

/// Adapter read-only: memanggil engine yang sudah ada (analyzeSmc + Indicators) pada candle masukan.
ObsFrame obsFrame(String iv, List<Candle> d) {
  if (d.length < 60) return ObsFrame(iv, d, null, null);
  return ObsFrame(iv, d, analyzeSmc(d, live: d.last.c), Indicators(d));
}

String _trName(int t) => t == 1 ? 'Bullish' : (t == -1 ? 'Bearish' : 'Netral');

/// Tren pada waktu [knownT] (point-in-time): arah break terakhir yang candle penembusnya SUDAH TERTUTUP pada waktu itu.
int obsTrendAt(ObsFrame f, DateTime knownT) {
  final sm = f.sm;
  if (sm == null) return 0;
  var tr = 0;
  final dur = ivDur(f.iv);
  for (final b in sm.allBreaks) {
    if (b.to >= f.d.length) continue;
    if (f.d[b.to].t.add(dur).isAfter(knownT)) break;
    tr = b.bull ? 1 : -1;
  }
  return tr;
}

int _lastClosedAt(List<Candle> d, String iv, DateTime knownT) {
  final dur = ivDur(iv);
  for (var i = d.length - 1; i >= 0; i--) {
    if (!d[i].t.add(dur).isAfter(knownT)) return i;
  }
  return -1;
}

// ---------------------------------------------------------------- H1
class ObsSwing {
  final int idx;
  final bool high;
  final double p;
  final String label; // HH | LH | HL | LL | H | L (pivot pertama)
  final DateTime t;
  const ObsSwing(this.idx, this.high, this.p, this.label, this.t);
}

/// Pivot fraktal k=3 (definisi sama dengan engine) dengan label HH/LH/HL/LL. Hanya pivot yang sudah terkonfirmasi (k candle di kanan).
List<ObsSwing> obsSwings(List<Candle> d, {int k = 3}) {
  final out = <ObsSwing>[];
  double? ph, pl;
  for (var i = k; i < d.length - k; i++) {
    var hh = true, ll = true;
    for (var j = i - k; j <= i + k; j++) {
      if (j == i) continue;
      if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
      if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
    }
    if (hh) {
      out.add(ObsSwing(i, true, d[i].h, ph == null ? 'H' : (d[i].h > ph ? 'HH' : 'LH'), d[i].t));
      ph = d[i].h;
    }
    if (ll) {
      out.add(ObsSwing(i, false, d[i].l, pl == null ? 'L' : (d[i].l > pl ? 'HL' : 'LL'), d[i].t));
      pl = d[i].l;
    }
  }
  return out;
}

class ObsBreakRow {
  final String type; // BOS | MSS | CHoCH | INIT
  final bool bull;
  final double level;
  final int idx;
  final DateTime t;
  const ObsBreakRow(this.type, this.bull, this.level, this.idx, this.t);
}

class ObsLiqPool {
  final String side; // Buy-side | Sell-side
  final String tag;
  final double level;
  final bool swept;
  const ObsLiqPool(this.side, this.tag, this.level, this.swept);
}

class ObsH1 {
  final String trend, trendMajor;
  final List<ObsSwing> swings; // 6 terakhir
  final ObsSwing? lastHigh, lastLow;
  final ObsBreakRow? lastBos, lastMss;
  final double? atr, price;
  final List<ObsLiqPool> pools;
  const ObsH1(this.trend, this.trendMajor, this.swings, this.lastHigh, this.lastLow, this.lastBos, this.lastMss, this.atr, this.price, this.pools);

  /// HTF Alignment: struktur internal (Bias H1) vs struktur utama. Konflik TIDAK disederhanakan menjadi satu arah.
  String get alignment => obsHtfAlignment(trend, trendMajor);

  /// Pembacaan urutan swing terakhir (label swing high & swing low terakhir) — pembacaan ketiga, terpisah.
  String get swingRead => obsSwingRead(lastHigh?.label, lastLow?.label);
}

String obsHtfAlignment(String internal, String major) {
  if (internal == 'Bullish' && major == 'Bullish') return 'ALIGNED BULLISH';
  if (internal == 'Bearish' && major == 'Bearish') return 'ALIGNED BEARISH';
  if ((internal == 'Bullish' && major == 'Bearish') || (internal == 'Bearish' && major == 'Bullish')) return 'CONFLICT';
  return 'NEUTRAL';
}

String obsSwingRead(String? highLabel, String? lowLabel) {
  if (highLabel == null || lowLabel == null) return 'N/A';
  if (highLabel == 'HH' && lowLabel == 'HL') return 'Bullish (HH + HL)';
  if (highLabel == 'LH' && lowLabel == 'LL') return 'Bearish (LH + LL)';
  if (highLabel == 'HH' && lowLabel == 'LL') return 'Melebar (HH + LL)';
  if (highLabel == 'LH' && lowLabel == 'HL') return 'Menyempit (LH + HL)';
  return 'Belum jelas ($highLabel + $lowLabel)';
}

ObsBreakRow _row(ObsFrame f, SmcBreak b) => ObsBreakRow(b.typeName, b.bull, b.p, b.to, f.d[b.to].t);

List<ObsLiqPool> _pools(Smc sm, {int max = 8}) {
  final out = <ObsLiqPool>[];
  for (final e in sm.eqActive) {
    out.add(ObsLiqPool(e.high ? 'Buy-side' : 'Sell-side', e.high ? 'EQH' : 'EQL', e.level, false));
  }
  for (final l in sm.lvls) {
    if (!l.swept) out.add(ObsLiqPool(l.high ? 'Buy-side' : 'Sell-side', l.tag, l.p, false));
  }
  return out.take(max).toList();
}

ObsH1? obsH1(ObsFrame f) {
  final sm = f.sm;
  if (!f.ok || sm == null) return null;
  final sw = obsSwings(f.d);
  ObsSwing? lh, ll;
  for (var i = sw.length - 1; i >= 0 && (lh == null || ll == null); i--) {
    if (sw[i].high && lh == null) lh = sw[i];
    if (!sw[i].high && ll == null) ll = sw[i];
  }
  ObsBreakRow? bos, mss;
  for (final b in sm.allBreaks.reversed) {
    if (b.to >= f.d.length) continue;
    if (bos == null && b.isBos) bos = _row(f, b);
    if (mss == null && b.isMss) mss = _row(f, b);
  }
  return ObsH1(_trName(sm.trend), _trName(sm.trendMajor), sw.length > 6 ? sw.sublist(sw.length - 6) : sw, lh, ll, bos, mss, f.atrAt(f.d.length - 1), f.d.last.c, _pools(sm));
}

// ---------------------------------------------------------------- M15 POI
class ObsPoi {
  final String id, kind; // kind: OB | FVG | IFVG
  final bool bull;
  final double lo, hi, mid;
  final double? eq; // equilibrium 50% range engine
  final String pd; // Premium | Discount | Equilibrium | N/A (posisi tengah zona terhadap EQ)
  final double dist; // jarak harga ke zona (0 = di dalam)
  final String side; // 'di dalam' | 'harga di atas zona' | 'harga di bawah zona'
  final int touches;
  final String status;
  final DateTime t;
  const ObsPoi(this.id, this.kind, this.bull, this.lo, this.hi, this.mid, this.eq, this.pd, this.dist, this.side, this.touches, this.status, this.t);
}

String poiId(Candle c, SmcZone z) => 'POI:${c.t.toUtc().millisecondsSinceEpoch}:${z.bull ? 'B' : 'S'}:${z.kind}';

List<ObsPoi> obsPoi(ObsFrame f, double price) {
  final sm = f.sm;
  if (!f.ok || sm == null) return const [];
  final out = <ObsPoi>[];
  for (final z in sm.live) {
    if (z.from >= f.d.length) continue;
    final mid = (z.lo + z.hi) / 2;
    final eq = sm.eq;
    final pd = eq == null ? 'N/A' : (mid > eq ? 'Premium' : (mid < eq ? 'Discount' : 'Equilibrium'));
    double dist = 0;
    String side = 'di dalam';
    if (price > z.hi) {
      dist = price - z.hi;
      side = 'harga di atas zona';
    } else if (price < z.lo) {
      dist = z.lo - price;
      side = 'harga di bawah zona';
    }
    out.add(ObsPoi(poiId(f.d[z.from], z), z.kind, z.bull, z.lo, z.hi, mid, eq, pd, dist, side, z.touches, z.status.name, f.d[z.from].t));
  }
  out.sort((a, b) => a.dist.compareTo(b.dist));
  return out;
}

// ---------------------------------------------------------------- M5 likuiditas / displacement
class ObsLiqRow {
  final String side, tag;
  final double level;
  final bool swept;
  final double? sweepPrice, depth, depthAtr;
  final DateTime? t;
  final String? kind;
  const ObsLiqRow(this.side, this.tag, this.level, this.swept, {this.sweepPrice, this.depth, this.depthAtr, this.t, this.kind});
}

List<ObsLiqRow> obsLiquidity(ObsFrame f) {
  final sm = f.sm;
  if (!f.ok || sm == null) return const [];
  final out = <ObsLiqRow>[];
  for (final e in sm.liqEvents.reversed.take(8)) {
    out.add(ObsLiqRow(e.high ? 'Buy-side' : 'Sell-side', e.tag, e.level, e.isSweep, sweepPrice: e.extreme, depth: e.wickDepth, depthAtr: e.wickDepthAtr, t: e.eventT, kind: e.kind.name));
  }
  for (final p in _pools(sm)) {
    out.add(ObsLiqRow(p.side, p.tag, p.level, false));
  }
  return out;
}

class ObsDispRow {
  final bool bull;
  final String type;
  final double body, range, level;
  final double? bodyAtr, rangeAtr;
  final int idx;
  final DateTime t;
  final String status; // Terkonfirmasi | Tidak memenuhi | Menunggu candle berikut
  const ObsDispRow(this.bull, this.type, this.body, this.range, this.bodyAtr, this.rangeAtr, this.level, this.idx, this.t, this.status);
}

List<ObsDispRow> obsDisplacements(ObsFrame f, {int max = 6}) {
  final sm = f.sm;
  if (!f.ok || sm == null) return const [];
  final out = <ObsDispRow>[];
  for (final b in sm.allBreaks.reversed) {
    if (b.to >= f.d.length) continue;
    final c = f.d[b.to];
    final body = (c.c - c.o).abs(), rg = c.h - c.l;
    final a = b.atrPrev > 0 ? b.atrPrev : null;
    out.add(ObsDispRow(b.bull, b.typeName, body, rg, a == null ? null : body / a, a == null ? null : rg / a, b.p, b.to, c.t,
        b.displacement ? 'Terkonfirmasi' : (b.fvgPending ? 'Menunggu candle berikut' : 'Tidak memenuhi')));
    if (out.length >= max) break;
  }
  return out;
}

// ---------------------------------------------------------------- kualitas OB (point-in-time)
class ObsObQ {
  final double proximal, distal, mid;
  final int age, mitigations;
  final double penetrationPct;
  final String state; // Fresh | Mitigated | Invalid
  const ObsObQ(this.proximal, this.distal, this.mid, this.age, this.mitigations, this.penetrationPct, this.state);
}

/// Kualitas OB pada saat [evalIdx] — HANYA memakai candle sampai evalIdx (tanpa look-ahead).
ObsObQ obsObQuality(List<Candle> d, SmcZone z, int evalIdx) {
  final lo = z.lo, hi = z.hi, h = hi - lo;
  final prox = z.bull ? hi : lo, dist = z.bull ? lo : hi;
  var mit = 0;
  var inside = false;
  var pen = 0.0;
  var invalid = false;
  final end = math.min(evalIdx, d.length - 1);
  for (var k = z.brk + 1; k <= end; k++) {
    final c = d[k];
    final enter = z.bull ? (c.l <= hi && c.h >= lo) : (c.h >= lo && c.l <= hi);
    if (enter && !inside) mit++;
    inside = enter;
    if (enter && h > 0) {
      final depth = z.bull ? (hi - math.max(c.l, lo)) / h : (math.min(c.h, hi) - lo) / h;
      pen = math.max(pen, depth.clamp(0.0, 1.0));
    }
    if (z.bull ? c.c < lo : c.c > hi) {
      invalid = true;
      break;
    }
  }
  final state = invalid ? 'Invalid' : (mit > 0 ? 'Mitigated' : 'Fresh');
  return ObsObQ(prox, dist, (lo + hi) / 2, end - z.brk, mit, pen * 100, state);
}

class ObsPoiRel {
  final String id, kind;
  final double overlapPct;
  const ObsPoiRel(this.id, this.kind, this.overlapPct);
}

/// Hubungan OB M5 dengan POI M15 yang SUDAH ADA (tertutup) pada waktu [knownT]. Persentase = bagian tinggi OB yang berada di dalam zona M15.
ObsPoiRel? obsPoiRelation(ObsFrame m15, double lo, double hi, bool bull, DateTime knownT) {
  final sm = m15.sm;
  if (!m15.ok || sm == null) return null;
  final dur = ivDur(m15.iv);
  ObsPoiRel? best;
  final h = hi - lo;
  if (!(h > 0)) return null;
  for (final z in [...sm.obs, ...sm.fvgs, ...sm.hist]) {
    if (z.bull != bull || z.brk >= m15.d.length) continue;
    if (m15.d[z.brk].t.add(dur).isAfter(knownT)) continue; // zona belum ada pada waktu itu
    final ov = math.min(hi, z.hi) - math.max(lo, z.lo);
    if (ov <= 0) continue;
    final pct = ov / h * 100;
    if (best == null || pct > best.overlapPct) best = ObsPoiRel(poiId(m15.d[z.from], z), z.kind, pct);
  }
  return best;
}

// ---------------------------------------------------------------- setup
String obsSetupId(String code, SmcZone z, DateTime obT, String kind, String psig, {String tf = 'M5'}) => 'OBS:$code:$tf:${obT.toUtc().millisecondsSinceEpoch}:${z.bull ? 'B' : 'S'}:${kind == 'REVERSAL' ? 'R' : 'C'}|$psig';

/// Mengidentifikasi setup M5 dari output engine (dibaca): OB yang lahir dari break berdisplacement.
///  REVERSAL    = MSS/CHoCH berdisplacement + sweep likuiditas searah reversal dalam [sweepWin] candle sebelum break.
///  CONTINUATION = BOS berdisplacement searah tren H1 DAN M15 pada waktu itu (sweep tidak wajib; bila ada, ditandai).
/// Setup dianggap SIAP pada candle terakhir yang dibutuhkan (break/displacement/sweep/OB). Simulasi mulai dari candle sesudahnya.
///
/// [tf] = timeframe OB ('5m' bawaan = perilaku lama). Untuk '15m' (fallback hierarkis): [m5] diisi frame M15, [h1] dan [m15] diisi frame H1 (tren dan POI tingkat atas),
/// ATR "tingkat atas" = ATR H1, waktu siap memakai durasi candle M15, dan M1 tidak dipakai.
List<ObsSetup> obsDetectSetups(ObsData data, ObsFrame h1, ObsFrame m15, ObsFrame m5, ObsParams p, {String tf = '5m'}) {
  final sm = m5.sm;
  if (!m5.ok || sm == null) return const [];
  final d = m5.d;
  final out = <ObsSetup>[];
  final seen = <int>{};
  final zones = <SmcZone>[
    for (final z in [...sm.obs, ...sm.hist])
      if (z.kind == 'OB' && z.brk < d.length && seen.add(z.from * 4 + (z.bull ? 1 : 0))) z
  ];
  for (final z in zones) {
    SmcBreak? b;
    for (final x in sm.allBreaks) {
      if (x.to == z.brk && x.bull == z.bull) {
        b = x;
        break;
      }
    }
    if (b == null || !b.displacement) continue;
    final confIdx = b.confirmedAt ?? b.to;
    LiqEvent? sw;
    for (final e in sm.liqEvents) {
      if (!e.isSweep || e.reversalBull != z.bull) continue;
      if (e.confirmedAt > b.to || e.eventIdx < b.to - p.sweepWin) continue;
      if (sw == null || e.confirmedAt > sw.confirmedAt) sw = e;
    }
    final ready = math.max(math.max(confIdx, z.brk), sw?.confirmedAt ?? 0);
    if (ready >= d.length) continue;
    final readyT = d[ready].t.add(ivDur(tf)); // waktu pengetahuan = penutupan candle siap
    final h1Tr = obsTrendAt(h1, readyT), m15Tr = obsTrendAt(m15, readyT);
    final dir = z.bull ? 1 : -1;
    String kind;
    if (b.choch && sw != null) {
      kind = 'REVERSAL';
    } else if (b.isBos && h1Tr == dir && m15Tr == dir) {
      kind = 'CONTINUATION';
    } else {
      continue;
    }
    final q = obsObQuality(d, z, ready);
    if (q.state == 'Invalid') continue;
    final a5 = m5.atrAt(ready);
    final i15 = _lastClosedAt(m15.d, m15.iv, readyT);
    final a15 = i15 < 0 ? null : m15.atrAt(i15);
    if (a5 == null || a15 == null) continue;
    final obT = d[z.from].t;
    final id = obsSetupId(data.code, z, obT, kind, p.sig, tf: tf == '5m' ? 'M5' : 'M15');
    final rel = obsPoiRelation(m15, z.lo, z.hi, z.bull, readyT);
    final bc = d[b.to];
    final body = (bc.c - bc.o).abs(), rg = bc.h - bc.l;
    final models = [
      for (final m in const ['A', 'B', 'C'])
        simulateModel(
            model: m,
            code: data.code,
            bull: z.bull,
            proximal: q.proximal,
            distal: q.distal,
            sweepExtreme: sw?.extreme,
            atr5: a5,
            atr15: a15,
            p: p,
            d5: d,
            readyIdx: ready,
            m1: tf == '5m' ? data.m1 : null)
    ];
    out.add(ObsSetup(id, data.code, p.sig, kind, z.bull, obT, readyT.toUtc(), z.from, z.brk, ready, z.lo, z.hi, q.proximal, q.distal, q.mid, a5, a15, obsSession(readyT), _trName(h1Tr), _trName(m15Tr),
        sw != null, sw?.id, sw?.level, sw?.extreme, sw?.wickDepth, sw?.wickDepthAtr, sw?.eventT, b.typeName, b.p, bc.t, body, rg, b.atrPrev > 0 ? body / b.atrPrev : 0, b.atrPrev > 0 ? rg / b.atrPrev : 0,
        q.state, q.age, q.mitigations, q.penetrationPct, rel?.id, rel?.kind, rel?.overlapPct, models));
  }
  out.sort((a, b) => a.readyIdx.compareTo(b.readyIdx));
  return out;
}

// ---------------------------------------------------------------- klasifikasi saat ini
class ObsClassification {
  final ObsClass cls;
  final String why;
  final ObsSetup? setup;
  const ObsClassification(this.cls, this.why, this.setup);
}

/// Klasifikasi observasi (BUKAN sinyal BUY/SELL).
ObsClassification obsClassify(ObsFrame m5, List<ObsSetup> setups, ObsParams p) {
  final sm = m5.sm;
  if (!m5.ok || sm == null) return const ObsClassification(ObsClass.noSetup, 'Data M5 belum cukup', null);
  final n = m5.d.length;
  ObsSetup? last;
  for (final s in setups) {
    if (s.readyIdx >= n - p.activeWin) last = s;
  }
  final ls = last;
  if (ls != null) {
    final z = [...sm.obs, ...sm.hist].where((x) => x.kind == 'OB' && x.from == ls.obIdx && x.bull == ls.bull).toList();
    if (z.isNotEmpty) {
      final q = obsObQuality(m5.d, z.first, n - 1);
      if (q.state == 'Invalid') return ObsClassification(ObsClass.invalidated, 'Close melewati sisi distal OB setelah setup terbentuk', ls);
    }
    return ObsClassification(ls.kind == 'REVERSAL' ? ObsClass.reversal : ObsClass.continuation,
        ls.kind == 'REVERSAL' ? 'MSS/CHoCH berdisplacement setelah sweep likuiditas; OB tersedia' : 'BOS berdisplacement searah H1 dan M15; OB tersedia', ls);
  }
  for (final e in sm.liqEvents) {
    if (e.isSweep && e.confirmedAt >= n - p.activeWin) {
      return const ObsClassification(ObsClass.waiting, 'Sweep likuiditas terjadi; menunggu MSS/CHoCH berdisplacement dan OB', null);
    }
  }
  for (final b in sm.allBreaks) {
    if (b.to < n && b.fvgPending && b.to >= n - 3) return const ObsClassification(ObsClass.waiting, 'Break baru terjadi; displacement menunggu candle berikutnya', null);
  }
  return const ObsClassification(ObsClass.noSetup, 'Tidak ada setup aktif menurut definisi Observer', null);
}
