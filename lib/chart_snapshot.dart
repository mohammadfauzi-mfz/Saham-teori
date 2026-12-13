// Chart Mirror: model snapshot grafik yang dapat diserialisasi (JSON).
// Hanya data yang sudah dihitung oleh halaman Analisis; TIDAK ada analisis di sini.
// Smc/Reco/FibPlan direkonstruksi lewat konstruktor publik apa adanya (render-only).
import 'data.dart';
import 'keylevel.dart';
import 'smc.dart';
import 'theories.dart';

double _f(double x) => x.isFinite ? x : 0.0;
double? _n(double? x) => (x == null || !x.isFinite) ? null : x;
double _d(dynamic x) => (x as num).toDouble();
double? _dn(dynamic x) => x == null ? null : (x as num).toDouble();

/// Pengaturan tampilan grafik (ringan; dikirim sering lewat pesan VIEW).
class ChartView {
  final int count;
  final double off;
  final int? cross;
  final bool oMA, oBB, oSR, oSMC, oFib, oMoon, klasik;
  final Set<int> maSel;
  final String zoneLabel;
  const ChartView({
    required this.count,
    required this.off,
    this.cross,
    this.oMA = true,
    this.oBB = true,
    this.oSR = true,
    this.oSMC = true,
    this.oFib = false,
    this.oMoon = false,
    this.klasik = false,
    this.maSel = const {5, 10, 20, 50, 200},
    this.zoneLabel = 'Zona beli',
  });

  int get offset => off.round();

  Map<String, dynamic> toJson() => {
        'c': count,
        'o': off,
        if (cross != null) 'x': cross,
        'f': [oMA, oBB, oSR, oSMC, oFib, oMoon, klasik],
        'ma': (maSel.toList()..sort()),
        'zl': zoneLabel,
      };

  factory ChartView.fromJson(Map<String, dynamic> j) {
    final f = (j['f'] as List).cast<bool>();
    return ChartView(
      count: j['c'] as int,
      off: _d(j['o']),
      cross: j['x'] as int?,
      oMA: f[0],
      oBB: f[1],
      oSR: f[2],
      oSMC: f[3],
      oFib: f[4],
      oMoon: f[5],
      klasik: f[6],
      maSel: (j['ma'] as List).cast<int>().toSet(),
      zoneLabel: j['zl'] as String,
    );
  }

  @override
  bool operator ==(Object o) =>
      o is ChartView &&
      o.count == count &&
      o.off == off &&
      o.cross == cross &&
      o.oMA == oMA &&
      o.oBB == oBB &&
      o.oSR == oSR &&
      o.oSMC == oSMC &&
      o.oFib == oFib &&
      o.oMoon == oMoon &&
      o.klasik == klasik &&
      o.zoneLabel == zoneLabel &&
      o.maSel.length == maSel.length &&
      o.maSel.containsAll(maSel);

  @override
  int get hashCode => Object.hash(count, off, cross, oMA, oBB, oSR, oSMC, oFib, oMoon, klasik, zoneLabel, maSel.length);
}

// ---------------- Candle ----------------
List<dynamic> candleToJson(Candle c) => [c.t.millisecondsSinceEpoch, c.o, c.h, c.l, c.c, c.v];

Candle candleFromJson(List<dynamic> a, bool utc) =>
    Candle(DateTime.fromMillisecondsSinceEpoch(a[0] as int, isUtc: utc), _d(a[1]), _d(a[2]), _d(a[3]), _d(a[4]), _d(a[5]));

bool sameCandle(Candle a, Candle b) =>
    a.t.millisecondsSinceEpoch == b.t.millisecondsSinceEpoch && a.o == b.o && a.h == b.h && a.l == b.l && a.c == b.c && a.v == b.v;

// ---------------- SMC ----------------
Map<String, dynamic> zoneToJson(SmcZone z) => {
      'f': z.from,
      'b': z.brk,
      'lo': _f(z.lo),
      'hi': _f(z.hi),
      'u': z.bull,
      'k': z.kind,
      'tc': z.touches,
      'st': z.status.index,
      'wo': z.wickOnly,
      'dp': _f(z.depth),
      if (z.swingP != null) 'sp': _n(z.swingP),
      if (z.origLo != null) 'ol': _n(z.origLo),
      if (z.origHi != null) 'oh': _n(z.origHi),
      if (z.parent != null) 'pa': z.parent,
      if (z.invIdx != null) 'iv': z.invIdx,
      if (z.firstTouchIdx != null) 'ft': z.firstTouchIdx,
      if (z.firstTouchPrice != null) 'fp': _n(z.firstTouchPrice),
    };

SmcZone zoneFromJson(Map<String, dynamic> j) {
  final z = SmcZone(j['f'] as int, j['b'] as int, _d(j['lo']), _d(j['hi']), j['u'] as bool, j['k'] as String);
  z.touches = j['tc'] as int;
  z.status = ZStatus.values[j['st'] as int];
  z.wickOnly = j['wo'] as bool;
  z.depth = _d(j['dp']);
  z.swingP = _dn(j['sp']);
  z.origLo = _dn(j['ol']);
  z.origHi = _dn(j['oh']);
  z.parent = j['pa'] as int?;
  z.invIdx = j['iv'] as int?;
  z.firstTouchIdx = j['ft'] as int?;
  z.firstTouchPrice = _dn(j['fp']);
  return z;
}

Map<String, dynamic> breakToJson(SmcBreak b) => {
      'f': b.from,
      't': b.to,
      'p': _f(b.p),
      'u': b.bull,
      'ch': b.choch,
      'pt': b.prevTrend,
      'cp': _f(b.closeP),
      'pc': b.pivotConfirmedAt,
      // metadata displacement (menentukan isMss/typeName); hanya disalin, tidak dihitung ulang
      'd': [b.dirOk, b.dispBodyAtr, b.dispRatio, b.dispFvg, b.fvgPending],
      'da': [_f(b.atrPrev), _f(b.bodyAtr), _f(b.bodyRatio)],
      if (b.confirmedAt != null) 'ca': b.confirmedAt,
    };

SmcBreak breakFromJson(Map<String, dynamic> j) {
  final b = SmcBreak(j['f'] as int, j['t'] as int, _d(j['p']), j['u'] as bool, j['ch'] as bool,
      prevTrend: j['pt'] as int, closeP: _d(j['cp']), pivotConfirmedAt: j['pc'] as int);
  final d = (j['d'] as List).cast<bool>();
  b.dirOk = d[0];
  b.dispBodyAtr = d[1];
  b.dispRatio = d[2];
  b.dispFvg = d[3];
  b.fvgPending = d[4];
  final da = (j['da'] as List).map(_d).toList();
  b.atrPrev = da[0];
  b.bodyAtr = da[1];
  b.bodyRatio = da[2];
  b.confirmedAt = j['ca'] as int?;
  return b;
}

Map<String, dynamic> setupToJson(SmcSetup s) => {
      'u': s.buy,
      'r': s.ref,
      'lo': _f(s.lo),
      'hi': _f(s.hi),
      'e': _f(s.entry),
      'sl': _f(s.sl),
      't1': _f(s.tp1),
      't2': _f(s.tp2),
      'rr': _f(s.rr),
      'iz': s.inZone,
      'n': s.note,
      'tc': s.touches,
    };

SmcSetup setupFromJson(Map<String, dynamic> j) => SmcSetup(j['u'] as bool, j['r'] as String, _d(j['lo']), _d(j['hi']), _d(j['e']),
    _d(j['sl']), _d(j['t1']), _d(j['t2']), _d(j['rr']), j['iz'] as bool, j['n'] as String,
    touches: j['tc'] as int);

/// Hanya bagian Smc yang dipakai pelukis grafik (zona, break, likuiditas, level, EQ, setup) + skalar dasar.
Map<String, dynamic> smcToJson(Smc s) => {
      'tr': s.trend,
      'tm': s.trendMajor,
      'pr': _f(s.price),
      'at': _f(s.atr),
      'br': [for (final b in s.breaks) breakToJson(b)],
      'ob': [for (final z in s.obs) zoneToJson(z)],
      'fv': [for (final z in s.fvgs) zoneToJson(z)],
      'lq': [
        for (final q in s.liq) [q.i, _f(q.p), q.high]
      ],
      'lv': [
        for (final l in s.lvls) [l.tag, _f(l.p), l.high, l.swept, l.from]
      ],
      if (s.sweep != null) 'sw': s.sweep,
      if (s.sweepBull != null) 'sb': s.sweepBull,
      if (s.eq != null) 'eq': _n(s.eq),
      if (s.rangeHi != null) 'rh': _n(s.rangeHi),
      if (s.rangeLo != null) 'rl': _n(s.rangeLo),
      if (s.pd != null) 'pd': _n(s.pd),
      if (s.setup != null) 'su': setupToJson(s.setup!),
      'sn': s.setupNote,
    };

Smc smcFromJson(Map<String, dynamic> j) {
  final brk = [for (final b in (j['br'] as List)) breakFromJson((b as Map).cast<String, dynamic>())];
  return Smc(
    j['tr'] as int,
    _d(j['pr']),
    _d(j['at']),
    brk,
    [for (final z in (j['ob'] as List)) zoneFromJson((z as Map).cast<String, dynamic>())],
    [for (final z in (j['fv'] as List)) zoneFromJson((z as Map).cast<String, dynamic>())],
    [for (final q in (j['lq'] as List)) SmcLiq(q[0] as int, _d(q[1]), q[2] as bool)],
    j['sw'] as String?,
    j['sb'] as bool?,
    _dn(j['eq']),
    _dn(j['rh']),
    _dn(j['rl']),
    _dn(j['pd']),
    j['su'] == null ? null : setupFromJson((j['su'] as Map).cast<String, dynamic>()),
    (j['sn'] as String?) ?? '',
    trendMajor: j['tm'] as int,
    lvls: [for (final l in (j['lv'] as List)) SmcLvl(l[0] as String, _d(l[1]), l[2] as bool, l[4] as int, l[3] as bool)],
  );
}

// ---------------- Reco / Fib ----------------
Map<String, dynamic> recoToJson(Reco r) => {
      'p': _f(r.price),
      'bl': _f(r.buyLow),
      'bh': _f(r.buyHigh),
      'id': _f(r.ideal),
      'st': _f(r.stop),
      't1': _f(r.t1),
      't2': _f(r.t2),
      'rr': _f(r.rr),
      'i': [r.score, r.total, r.techScore, r.techTotal, r.fundScore, r.fundTotal],
      'v': r.verdict,
      's': r.supports,
    };

Reco recoFromJson(Map<String, dynamic> j) {
  final i = (j['i'] as List).cast<int>();
  return Reco(
      price: _d(j['p']),
      buyLow: _d(j['bl']),
      buyHigh: _d(j['bh']),
      ideal: _d(j['id']),
      stop: _d(j['st']),
      t1: _d(j['t1']),
      t2: _d(j['t2']),
      rr: _d(j['rr']),
      score: i[0],
      total: i[1],
      techScore: i[2],
      techTotal: i[3],
      fundScore: i[4],
      fundTotal: i[5],
      verdict: j['v'] as String,
      supports: (j['s'] as List).cast<String>());
}

Map<String, dynamic> fibToJson(FibPlan f) => {'u': f.bull, 'k': f.kind, 'i': f.idx, 'lo': _f(f.lo), 'hi': _f(f.hi)};

FibPlan fibFromJson(Map<String, dynamic> j) => FibPlan(j['u'] as bool, j['k'] as String, j['i'] as int, _d(j['lo']), _d(j['hi']));

/// Bagian "data" snapshot (berubah saat refresh): kecuali candle, yang dikirim terpisah agar DELTA kecil.
class ChartExtras {
  final Reco? reco;
  final Smc? smc;
  final FibPlan? fib;
  final List<double> sr;
  const ChartExtras({this.reco, this.smc, this.fib, this.sr = const []});

  Map<String, dynamic> toJson() => {
        if (reco != null) 'rc': recoToJson(reco!),
        if (smc != null) 'sm': smcToJson(smc!),
        if (fib != null) 'fb': fibToJson(fib!),
        'sr': [for (final x in sr) _f(x)],
      };

  factory ChartExtras.fromJson(Map<String, dynamic> j) => ChartExtras(
        reco: j['rc'] == null ? null : recoFromJson((j['rc'] as Map).cast<String, dynamic>()),
        smc: j['sm'] == null ? null : smcFromJson((j['sm'] as Map).cast<String, dynamic>()),
        fib: j['fb'] == null ? null : fibFromJson((j['fb'] as Map).cast<String, dynamic>()),
        sr: [for (final x in (j['sr'] as List)) _d(x)],
      );
}

/// Snapshot lengkap grafik. Tidak berisi Canvas/Painter/BuildContext.
class ChartSnapshot {
  final String code, interval;
  final int priceDec;
  final int dataAt; // epoch ms saat data dikirim (untuk umur data)
  final List<Candle> candles;
  final ChartExtras extras;
  final ChartView view;
  const ChartSnapshot({
    required this.code,
    required this.interval,
    required this.priceDec,
    required this.dataAt,
    required this.candles,
    required this.extras,
    required this.view,
  });

  ChartSnapshot copyWith({ChartView? view, ChartExtras? extras, List<Candle>? candles, int? dataAt}) => ChartSnapshot(
      code: code,
      interval: interval,
      priceDec: priceDec,
      dataAt: dataAt ?? this.dataAt,
      candles: candles ?? this.candles,
      extras: extras ?? this.extras,
      view: view ?? this.view);

  bool get utc => candles.isNotEmpty && candles.first.t.isUtc;

  Map<String, dynamic> toJson() => {
        'code': code,
        'iv': interval,
        'pd': priceDec,
        'at': dataAt,
        'utc': utc,
        'cd': [for (final c in candles) candleToJson(c)],
        'ex': extras.toJson(),
        'vw': view.toJson(),
      };

  factory ChartSnapshot.fromJson(Map<String, dynamic> j) {
    final utc = j['utc'] as bool;
    return ChartSnapshot(
      code: j['code'] as String,
      interval: j['iv'] as String,
      priceDec: j['pd'] as int,
      dataAt: j['at'] as int,
      candles: [for (final a in (j['cd'] as List)) candleFromJson(a as List, utc)],
      extras: ChartExtras.fromJson((j['ex'] as Map).cast<String, dynamic>()),
      view: ChartView.fromJson((j['vw'] as Map).cast<String, dynamic>()),
    );
  }
}
