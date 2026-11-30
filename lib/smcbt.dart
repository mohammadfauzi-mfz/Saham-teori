import 'dart:math' as math;
import 'smc.dart';
import 'data.dart';

class BtStat {
  int n = 0, wins = 0;
  double sumR = 0, eq = 0, peak = 0, dd = 0;
  void add(double r) {
    n++;
    if (r > 0) wins++;
    sumR += r;
    eq += r;
    peak = math.max(peak, eq);
    dd = math.max(dd, peak - eq);
  }

  double get winRate => n == 0 ? 0 : wins / n * 100;
  double get avgR => n == 0 ? 0 : sumR / n;
}

class BtTrade {
  final double net, rr;
  final int kind, hour; // kind: 0 = SL, 1 = TP1, 2 = habis waktu; hour = jam UTC saat terisi
  final bool aligned;
  final String ref; // jenis zona setup: OB | FVG | IFVG
  BtTrade(this.net, this.rr, this.kind, this.hour, this.aligned, [this.ref = '']);
}

class SmcBtResult {
  int setups = 0, filled = 0, unfilled = 0, timeouts = 0;
  final trades = <BtTrade>[];
  final all = BtStat(), aligned = BtStat();
  String note = '';
}

/// Uji setup SMC pada data historis. Aturan: setup dihitung dari data sampai candle itu saja;
/// limit order menunggu maks [maxWait] candle; keluar di SL/TP1 (jika satu candle menyentuh keduanya dianggap SL dulu)
/// atau ditutup di candle ke-[maxHold]. Hasil dalam satuan R (1R = jarak entry ke SL). Spread/komisi tidak dihitung.
Future<SmcBtResult> backtestSmc(List<Candle> d,
    {bool allowSell = true, int maxWait = 20, int maxHold = 40, int step = 3, double spread = 0}) async {
  final r = SmcBtResult();
  final n = d.length;
  if (n < 160) {
    r.note = 'Data terlalu sedikit (butuh minimal 160 candle).';
    return r;
  }
  var i = 100, iter = 0;
  while (i < n - 3) {
    if (++iter % 6 == 0) await Future.delayed(Duration.zero);
    final sm = analyzeSmc(d.sublist(0, i + 1));
    final u = sm?.setup;
    if (sm == null || u == null || (!u.buy && !allowSell)) {
      i += step;
      continue;
    }
    final buy = u.buy;
    final risk = (u.entry - u.sl).abs();
    if (risk <= 0) {
      i += step;
      continue;
    }
    r.setups++;
    int? fill = u.inZone ? i : null;
    if (fill == null) {
      for (var j = i + 1; j < n && j <= i + maxWait; j++) {
        if (buy ? d[j].l <= u.entry : d[j].h >= u.entry) {
          fill = j;
          break;
        }
        if (buy ? d[j].h >= u.tp1 : d[j].l <= u.tp1) break; // target tercapai tanpa pernah menyentuh entry
      }
    }
    if (fill == null) {
      r.unfilled++;
      i += maxWait;
      continue;
    }
    r.filled++;
    final lastM = math.min(n - 1, fill + maxHold);
    double? res;
    var kind = 2;
    var exit = fill;
    for (var m = fill + 1; m <= lastM; m++) {
      final slHit = buy ? d[m].l <= u.sl : d[m].h >= u.sl;
      final tpHit = buy ? d[m].h >= u.tp1 : d[m].l <= u.tp1;
      if (slHit) {
        res = -1;
        kind = 0;
        exit = m;
        break;
      }
      if (tpHit) {
        res = u.rr;
        kind = 1;
        exit = m;
        break;
      }
    }
    if (res == null) {
      if (fill + maxHold > n - 1) break; // data habis sebelum transaksi selesai
      res = (buy ? d[lastM].c - u.entry : u.entry - d[lastM].c) / risk;
      exit = lastM;
      r.timeouts++;
    }
    final net = res - spread / risk; // biaya spread satu kali per transaksi
    r.all.add(net);
    r.trades.add(BtTrade(net, u.rr, kind, d[fill].t.toUtc().hour, buy == (sm.trend == 1), u.ref));
    if (buy == (sm.trend == 1)) r.aligned.add(net);
    i = exit + 1;
  }
  return r;
}
