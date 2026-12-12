import 'data.dart';
import 'keylevel.dart';
import 'ob_config.dart';
import 'smc.dart';

/// Gerbang keterkaitan antara rencana Fibonacci dari fibPlanOf (satu rencana global, tidak mengenal OB) dan sebuah OB.
/// TIDAK ada algoritma Fibonacci baru: hanya membandingkan hasil fibPlanOf dengan OB.
/// Konvensi (arah anchor, definisi CB/DB, rumus ekstensi) BELUM diverifikasi: selama ObConfig.fibConventionVerified == false
/// hasil ini hanya informasi dan TIDAK menambah skor.
enum ObFibResult { related, continuation, notRelated, unavailable }

class ObFibInfo {
  final ObFibResult result;
  final FibPlan? plan;
  final bool g1, g2, g3, g4; // G1 arah, G2 peristiwa sama, G3 OB di dalam rentang, G4 OB sah
  final double overlap; // fraksi tinggi OB yang beririsan dengan zona Entry 0,236-0,5 (0..1)
  final bool finalAnchor; // false = PROVISIONAL (ujung anchor masih baru, bisa bergeser)
  final int? tipIdx;
  final String note;
  const ObFibInfo(this.result, this.plan, this.g1, this.g2, this.g3, this.g4, this.overlap, this.finalAnchor, this.tipIdx, this.note);

  bool get usable => result == ObFibResult.related || (result == ObFibResult.continuation && ObConfig.fibAllowContinuation);

  /// Teks untuk UI/skor (informatif).
  String get noteText {
    switch (result) {
      case ObFibResult.related:
        return 'Fib ${plan?.name ?? ''} terkait OB ini${finalAnchor ? '' : ' (PROVISIONAL)'}';
      case ObFibResult.continuation:
        return 'Fib dari CHoCH (kelanjutan, tidak dihitung)';
      case ObFibResult.notRelated:
        return 'Fib tidak terkait OB ini ($note)';
      case ObFibResult.unavailable:
        return 'FIBONACCI UNAVAILABLE ($note)';
    }
  }
}

double _atr14(List<Candle> d) {
  final n = d.length;
  if (n < 14) return 0;
  var s = 0.0;
  for (var i = n - 14; i < n; i++) {
    s += d[i].h - d[i].l;
  }
  return s / 14;
}

/// Indeks ujung (tip) anchor: candle terakhir yang high-nya (bullish) / low-nya (bearish) sama dengan ujung plan.
int? _tipIdx(List<Candle> d, FibPlan p) {
  final from = p.idx < 0 ? 0 : p.idx;
  for (var i = d.length - 1; i >= from; i--) {
    if (p.bull ? d[i].h == p.hi : d[i].l == p.lo) return i;
  }
  return null;
}

/// Gerbang untuk plan yang sudah diketahui. [d] = candle close.
ObFibInfo obFibGate(List<Candle> d, FibPlan? plan, SmcZone z) {
  if (plan == null) return const ObFibInfo(ObFibResult.unavailable, null, false, false, false, false, 0, false, null, 'tidak ada anchor valid');
  final atr = _atr14(d);
  final tol = ObConfig.gateTolAtr * atr;
  final tip = _tipIdx(d, plan);
  final fin = tip != null && (d.length - 1 - tip) >= ObConfig.anchorProvisionalCandles;

  final g1 = plan.bull == z.bull;
  bool g2;
  if (plan.kind == 'CB') {
    g2 = plan.idx == z.brk;
  } else {
    final edge = plan.bull ? (z.lo - plan.lo).abs() : (z.hi - plan.hi).abs();
    g2 = edge <= tol && z.from <= plan.idx;
  }
  final g3 = z.lo >= plan.lo - tol && z.hi <= plan.hi + tol;
  final g4 = z.status != ZStatus.invalidated && z.status != ZStatus.expired && z.status != ZStatus.filled;

  var ov = 0.0;
  final a = plan.retr(0.236), b = plan.retr(0.5);
  final lo = (a < b ? a : b) > z.lo ? (a < b ? a : b) : z.lo;
  final hi = (a < b ? b : a) < z.hi ? (a < b ? b : a) : z.hi;
  final h = z.hi - z.lo;
  if (h > 0 && hi > lo) ov = (hi - lo) / h;

  if (g1 && g2 && g3 && g4) return ObFibInfo(ObFibResult.related, plan, g1, g2, g3, g4, ov, fin, tip, '');
  // aturan lanjutan (OFF secara default): OB terbentuk sesudah candle break plan CB, searah, di dalam rentang
  if (g1 && g3 && g4 && !g2 && plan.kind == 'CB' && z.from > plan.idx) {
    return ObFibInfo(ObFibResult.continuation, plan, g1, g2, g3, g4, ov, fin, tip, 'OB sesudah CHoCH plan');
  }
  final why = <String>[
    if (!g1) 'arah beda',
    if (!g2) 'bukan peristiwa yang sama',
    if (!g3) 'di luar rentang',
    if (!g4) 'OB tidak sah',
  ].join(', ');
  return ObFibInfo(ObFibResult.notRelated, plan, g1, g2, g3, g4, ov, fin, tip, why);
}

/// Rencana dari fibPlanOf yang sudah ada (tanpa diubah). Galat = tidak ada plan.
FibPlan? obPlanOf(List<Candle> d, Smc sm) {
  try {
    return fibPlanOf(d, sm);
  } catch (_) {
    return null;
  }
}

/// Pakai fibPlanOf lalu gerbang. [d] = candle close.
ObFibInfo obFibFor(List<Candle> d, Smc sm, SmcZone z) => obFibGate(d, obPlanOf(d, sm), z);
