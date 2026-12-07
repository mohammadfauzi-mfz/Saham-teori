import 'data.dart';
import 'smc.dart';

/// Metode dari panduan video (DB/CB, Fibonacci template, candle di key level).
/// Semua ambang di sini (2x rentang, 3-8 candle, umur 60 candle, 0,8 / 2x wick / 0,15 doji) adalah angka sendiri, belum teruji.

double _atr14(List<Candle> d) {
  final n = d.length;
  if (n < 14) return 0;
  var s = 0.0;
  for (var i = n - 14; i < n; i++) {
    s += d[i].h - d[i].l;
  }
  return s / 14;
}

double _body(Candle c) => (c.c - c.o).abs();

// ---------------------------------------------------------------- Fibonacci CB/DB

class FibLevel {
  final double ratio, price;
  final String role; // Base / Entry / TP1 / TP2 / Siklus
  const FibLevel(this.ratio, this.price, this.role);
}

class FibPlan {
  final bool bull;
  final String kind; // 'CB' atau 'DB'
  final int idx; // indeks candle penembus
  final double lo, hi; // jangkar: kaki yang menghasilkan break
  const FibPlan(this.bull, this.kind, this.idx, this.lo, this.hi);

  double get range => hi - lo;
  String get name => '$kind ${bull ? 'bullish' : 'bearish'}';

  /// Retracement dari ujung kaki: 0 = ujung (high untuk bullish, low untuk bearish).
  double retr(double x) => bull ? hi - range * x : lo + range * x;

  /// Ekstensi: 1.618 = ujung kaki + 0.618 x range searah break (tafsiran 1).
  double ext(double x) => bull ? hi + (x - 1) * range : lo - (x - 1) * range;

  List<FibLevel> get levels => [
        FibLevel(0, retr(0), 'Base'),
        for (final x in const [0.236, 0.382, 0.5]) FibLevel(x, retr(x), 'Entry'),
        for (final x in const [1.618, 1.88]) FibLevel(x, ext(x), 'TP1'),
        for (final x in const [2.618, 2.88]) FibLevel(x, ext(x), 'TP2'),
        for (final x in const [4.23, 4.88]) FibLevel(x, ext(x), 'Siklus'),
      ];

  /// Harga di dalam zona entry template (0,236 - 0,5)?
  bool inEntry(double p) {
    final a = retr(0.236), b = retr(0.5);
    return p >= (a < b ? a : b) && p <= (a < b ? b : a);
  }
}

const fibMaxAge = 60;

/// Cari jangkar Fibonacci terbaru dari CB (MSS/CHoCH pada [sm]) atau DB (candle dominan ditembus).
/// [d] = candle close. Gugur bila swing awal kaki sudah dilanggar.
FibPlan? fibPlanOf(List<Candle> d, Smc? sm) {
  final n = d.length;
  if (n < 40) return null;
  final atr = _atr14(d);
  if (atr <= 0) return null;
  FibPlan? best;

  // CB: break swing terakhir dari tren sebelumnya (MSS).
  if (sm != null) {
    for (var q = sm.breaks.length - 1; q >= 0; q--) {
      final b = sm.breaks[q];
      if (!b.choch) continue;
      final to = b.to >= n ? n - 1 : b.to;
      final from = b.from > to ? to : b.from;
      if (n - 1 - to > fibMaxAge) break;
      var lo = double.infinity, hi = -double.infinity;
      if (b.bull) {
        for (var i = from; i <= to; i++) {
          if (d[i].l < lo) lo = d[i].l;
        }
        for (var i = to; i < n; i++) {
          if (d[i].h > hi) hi = d[i].h;
        }
      } else {
        for (var i = from; i <= to; i++) {
          if (d[i].h > hi) hi = d[i].h;
        }
        for (var i = to; i < n; i++) {
          if (d[i].l < lo) lo = d[i].l;
        }
      }
      if (hi - lo > 0.3 * atr) best = FibPlan(b.bull, 'CB', to, lo, hi);
      break;
    }
  }

  // DB: candle dominan (rentang >= 2x rata-rata 20 candle sebelumnya) ditembus close dalam 3-8 candle.
  for (var j = n - 4; j >= 21 && j >= n - 1 - fibMaxAge; j--) {
    var avg = 0.0;
    for (var i = j - 20; i < j; i++) {
      avg += d[i].h - d[i].l;
    }
    avg /= 20;
    final rj = d[j].h - d[j].l;
    if (avg <= 0 || rj < 2 * avg) continue;
    for (var k = j + 3; k <= j + 8 && k < n; k++) {
      var inside = true;
      for (var i = j + 1; i < k; i++) {
        if (d[i].c > d[j].h || d[i].c < d[j].l) inside = false;
      }
      if (!inside) break;
      final up = d[k].c > d[j].h, dn = d[k].c < d[j].l;
      if (!up && !dn) continue;
      var lo = d[j].l, hi = d[j].h;
      if (up) {
        hi = -double.infinity;
        for (var i = k; i < n; i++) {
          if (d[i].h > hi) hi = d[i].h;
        }
      } else {
        lo = double.infinity;
        for (var i = k; i < n; i++) {
          if (d[i].l < lo) lo = d[i].l;
        }
      }
      if (hi - lo > 0.3 * atr && (best == null || k > best.idx)) best = FibPlan(up, 'DB', k, lo, hi);
      break;
    }
    if (best != null && best.kind == 'DB') break;
  }

  if (best == null) return null;
  // gugur bila kaki dilanggar sesudah break
  for (var i = best.idx + 1; i < n; i++) {
    if (best.bull ? d[i].l < best.lo : d[i].h > best.hi) return null;
  }
  return best;
}

// ---------------------------------------------------------------- candle di key level

class KeyRead {
  final bool buy, shrink, reject, close, brk;
  const KeyRead(this.buy, this.shrink, this.reject, this.close, this.brk);
  int get count => [shrink, reject, close, brk].where((x) => x).length;
  String get text =>
      'Candle di key level: mengecil ${shrink ? '✓' : '✗'} • penolakan ${reject ? '✓' : '✗'} • close ${buy ? 'naik' : 'turun'} ${close ? '✓' : '✗'} • break swing minor ${brk ? '✓' : '✗'}';
}

/// Urutan di zona [zLo]-[zHi] (candle close [d]): candle pendekatan mengecil -> penolakan (ekor panjang/doji) ->
/// candle searah yang ditutup -> break swing minor. Null bila 3 candle terakhir tidak menyentuh area zona.
KeyRead? keyLevelRead(List<Candle> d, bool buy, double zLo, double zHi) {
  final n = d.length;
  if (n < 20) return null;
  final atr = _atr14(d);
  if (atr <= 0) return null;
  bool touch(Candle c) => buy ? c.l <= zHi + 0.1 * atr && c.h >= zLo : c.h >= zLo - 0.1 * atr && c.l <= zHi;
  if (!(touch(d[n - 1]) || touch(d[n - 2]) || touch(d[n - 3]))) return null;

  final shrink = (_body(d[n - 3]) + _body(d[n - 2])) / 2 < 0.8 * (_body(d[n - 5]) + _body(d[n - 4])) / 2;

  var reject = false;
  for (var i = n - 3; i < n; i++) {
    final c = d[i];
    if (!touch(c)) continue;
    final rng = c.h - c.l;
    final wick = buy ? (c.o < c.c ? c.o : c.c) - c.l : c.h - (c.o > c.c ? c.o : c.c);
    if (rng >= 0.3 * atr && ((_body(c) > 0 && wick >= 2 * _body(c)) || _body(c) <= 0.15 * rng)) reject = true;
  }

  final last = d[n - 1];
  final close = buy ? last.c > last.o : last.c < last.o;

  // swing minor (fraktal 2 candle) terbaru di antara n-14 .. n-3
  var brk = false;
  for (var i = n - 3; i >= n - 14 && i >= 2; i--) {
    final isP = buy
        ? d[i].h > d[i - 1].h && d[i].h > d[i - 2].h && d[i].h > d[i + 1].h && d[i].h > d[i + 2].h
        : d[i].l < d[i - 1].l && d[i].l < d[i - 2].l && d[i].l < d[i + 1].l && d[i].l < d[i + 2].l;
    if (!isP) continue;
    brk = buy ? last.c > d[i].h : last.c < d[i].l;
    break;
  }
  return KeyRead(buy, shrink, reject, close, brk);
}
