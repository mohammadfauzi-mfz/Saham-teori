import 'data.dart';
import 'indicators.dart';

/// RSI divergence (RSI 14, close) dari dua swing berurutan pada candle close.
/// Regular: harga membuat ekstrem baru tetapi RSI tidak mengikuti (peringatan pembalikan).
/// Hidden: harga membuat koreksi lebih dangkal tetapi RSI membuat ekstrem lebih jauh (petunjuk kelanjutan tren).
/// Bukan sinyal entry tunggal. Ambang (swing 3 candle, jarak 5-60 candle, umur ≤25 candle, selisih RSI ≥2, selisih harga ≥0,1 ATR)
/// adalah angka sendiri, belum teruji.
class RsiDiv {
  final bool bull, regular;
  final int i1, i2; // indeks dua swing yang dibandingkan
  final double p1, p2, r1, r2; // harga dan RSI di kedua swing
  final DateTime t2;
  const RsiDiv(this.bull, this.regular, this.i1, this.i2, this.p1, this.p2, this.r1, this.r2, this.t2);

  String get name => '${regular ? 'Regular' : 'Hidden'} ${bull ? 'Bullish' : 'Bearish'}';
  String get meaning => regular
      ? (bull ? 'momentum turun melemah, peluang naik' : 'momentum naik melemah, peluang turun')
      : (bull ? 'tren naik berpeluang berlanjut' : 'tren turun berpeluang berlanjut');
}

const rsiDivK = 3;
const rsiDivMinGap = 5;
const rsiDivMaxGap = 60;
const rsiDivMaxAge = 25;
const rsiDivMinRsi = 2.0;
const rsiDivMinAtr = 0.1;

/// Divergence aktif (swing kedua ≤ [rsiDivMaxAge] candle lalu dan belum dilanggar harga). Maksimal satu untuk swing low dan satu untuk swing high.
List<RsiDiv> rsiDivergences(List<Candle> d) {
  final n = d.length;
  if (n < 60) return const [];
  final r = rsiCalc([for (final x in d) x.c], 14);
  var atr = 0.0;
  for (var i = n - 14; i < n; i++) {
    atr += d[i].h - d[i].l;
  }
  atr /= 14;
  if (atr <= 0) return const [];
  final lows = <int>[], highs = <int>[];
  for (var i = rsiDivK; i < n - rsiDivK; i++) {
    if (r[i].isNaN) continue;
    var isL = true, isH = true;
    for (var j = i - rsiDivK; j <= i + rsiDivK; j++) {
      if (j == i) continue;
      if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) isL = false;
      if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) isH = false;
    }
    if (isL) lows.add(i);
    if (isH) highs.add(i);
  }
  final out = <RsiDiv>[];
  bool okPair(List<int> p) {
    if (p.length < 2) return false;
    final a = p[p.length - 2], b = p.last;
    return b - a >= rsiDivMinGap && b - a <= rsiDivMaxGap && n - 1 - b <= rsiDivMaxAge;
  }

  if (okPair(lows)) {
    final a = lows[lows.length - 2], b = lows.last;
    var broken = false;
    for (var i = b + 1; i < n; i++) {
      if (d[i].l < d[b].l) broken = true;
    }
    if (!broken) {
      final dp = d[b].l - d[a].l;
      final dr = r[b] - r[a];
      if (dp < -rsiDivMinAtr * atr && dr > rsiDivMinRsi) {
        out.add(RsiDiv(true, true, a, b, d[a].l, d[b].l, r[a], r[b], d[b].t));
      } else if (dp > rsiDivMinAtr * atr && dr < -rsiDivMinRsi) {
        out.add(RsiDiv(true, false, a, b, d[a].l, d[b].l, r[a], r[b], d[b].t));
      }
    }
  }
  if (okPair(highs)) {
    final a = highs[highs.length - 2], b = highs.last;
    var broken = false;
    for (var i = b + 1; i < n; i++) {
      if (d[i].h > d[b].h) broken = true;
    }
    if (!broken) {
      final dp = d[b].h - d[a].h;
      final dr = r[b] - r[a];
      if (dp > rsiDivMinAtr * atr && dr < -rsiDivMinRsi) {
        out.add(RsiDiv(false, true, a, b, d[a].h, d[b].h, r[a], r[b], d[b].t));
      } else if (dp < -rsiDivMinAtr * atr && dr > rsiDivMinRsi) {
        out.add(RsiDiv(false, false, a, b, d[a].h, d[b].h, r[a], r[b], d[b].t));
      }
    }
  }
  return out;
}
