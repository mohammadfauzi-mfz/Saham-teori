// Kualitas data, pemotongan seri pada E, dan perbandingan overlap dengan data beku. Tanpa dependency ke simulasi outcome.
import 'package:saham_teori/data.dart';

class SeriesQuality {
  final int n, nonMono, notMultiple, badOhlc;
  const SeriesQuality(this.n, this.nonMono, this.notMultiple, this.badOhlc);
  /// Urutan waktu tidak naik atau OHLC rusak = hentikan (preregistrasi bagian 5).
  bool get ok => nonMono == 0 && badOhlc == 0;
}

SeriesQuality seriesQuality(List<Candle> d, int stepS) {
  var nm = 0, mult = 0, bad = 0;
  for (var i = 0; i < d.length; i++) {
    final c = d[i];
    if (!(c.o.isFinite && c.h.isFinite && c.l.isFinite && c.c.isFinite) || c.h < c.l || c.h < c.o || c.h < c.c || c.l > c.o || c.l > c.c) bad++;
    if ((c.t.millisecondsSinceEpoch ~/ 1000) % stepS != 0) mult++;
    if (i > 0 && c.t.millisecondsSinceEpoch <= d[i - 1].t.millisecondsSinceEpoch) nm++;
  }
  return SeriesQuality(d.length, nm, mult, bad);
}

/// Memotong seri: hanya candle yang dibuka < [eMs], dan membuang candle yang belum selesai pada [nowMs] (open + step > now).
List<Candle> cutSeries(List<Candle> d, {required int eMs, required int nowMs, required int stepMs}) {
  return [
    for (final c in d)
      if (c.t.millisecondsSinceEpoch < eMs && c.t.millisecondsSinceEpoch + stepMs <= nowMs) c
  ];
}

class OverlapResult {
  final int overlap, mismatches, onlyFrozenInRange;
  final int? firstFreshMs;
  const OverlapResult(this.overlap, this.mismatches, this.onlyFrozenInRange, this.firstFreshMs);
  /// Layak bila overlap >= [minOverlap] (ambang preregistrasi: 1.000 candle M15). Perbedaan OHLC dilaporkan terpisah.
  bool feasible(int minOverlap) => overlap >= minOverlap;
}

/// Membandingkan timestamp dan OHLC pada candle yang ada di kedua seri. `onlyFrozenInRange` = candle beku yang berada dalam rentang seri baru tetapi hilang di seri baru.
OverlapResult compareOverlap(List<Candle> frozen, List<Candle> fresh) {
  if (fresh.isEmpty) return const OverlapResult(0, 0, 0, null);
  final fm = {for (final c in fresh) c.t.millisecondsSinceEpoch: c};
  final firstFresh = fresh.first.t.millisecondsSinceEpoch, lastFresh = fresh.last.t.millisecondsSinceEpoch;
  var ov = 0, mis = 0, missing = 0;
  for (final c in frozen) {
    final ms = c.t.millisecondsSinceEpoch;
    final x = fm[ms];
    if (x != null) {
      ov++;
      if (x.o != c.o || x.h != c.h || x.l != c.l || x.c != c.c) mis++;
    } else if (ms >= firstFresh && ms <= lastFresh) {
      missing++;
    }
  }
  return OverlapResult(ov, mis, missing, firstFresh);
}

/// Riwayat baru harus mencakup T0 beserta warm-up [warmCandles] candle sebelum T0.
bool coversT0(List<Candle> fresh, int t0Ms, int stepMs, {int warmCandles = 600}) =>
    fresh.isNotEmpty && fresh.first.t.millisecondsSinceEpoch <= t0Ms - warmCandles * stepMs;
