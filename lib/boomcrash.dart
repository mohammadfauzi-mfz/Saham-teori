import 'data.dart';

/// Boom/Crash (Deriv): harga drift pelan satu arah + spike acak ke arah sebaliknya.
bool isBoomCrash(String c) => RegExp(r'^(BOOM|CRASH)\d+N?$').hasMatch(c);
bool isBoom(String c) => c.startsWith('BOOM');
int bcNominal(String c) => int.tryParse(RegExp(r'\d+').stringMatch(c) ?? '') ?? 1000;

class BcInfo {
  final int spikes, sinceLast; // sinceLast = jumlah candle sejak spike terakhir
  final double avgGap, maxGap, biggest, medRange;
  final DateTime? lastAt;
  BcInfo(this.spikes, this.sinceLast, this.avgGap, this.maxGap, this.biggest, this.medRange, this.lastAt);
}

BcInfo? analyzeBc(String code, List<Candle> d) {
  if (d.length < 60) return null;
  final boom = isBoom(code);
  final rs = [for (final c in d) c.h - c.l]..sort();
  final med = rs[rs.length ~/ 2];
  if (med <= 0) return null;
  final idx = <int>[];
  var big = 0.0;
  for (var i = 0; i < d.length; i++) {
    final c = d[i], r = c.h - c.l, body = (c.c - c.o).abs();
    final dirOk = boom ? c.c > c.o : c.c < c.o;
    if (dirOk && r > 5 * med && body >= 0.6 * r) {
      idx.add(i);
      if (body > big) big = body;
    }
  }
  if (idx.isEmpty) return BcInfo(0, d.length, 0, 0, 0, med, null);
  final gaps = <int>[];
  for (var i = 1; i < idx.length; i++) {
    gaps.add(idx[i] - idx[i - 1]);
  }
  final avg = gaps.isEmpty ? 0.0 : gaps.reduce((a, b) => a + b) / gaps.length;
  final mx = gaps.isEmpty ? 0.0 : gaps.reduce((a, b) => a > b ? a : b).toDouble();
  return BcInfo(idx.length, d.length - 1 - idx.last, avg, mx, big, med, d[idx.last].t);
}
