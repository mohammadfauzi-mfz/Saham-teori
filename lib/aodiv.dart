import 'data.dart';

/// Awesome Oscillator (SMA5 - SMA34 dari titik tengah (H+L)/2); NaN sebelum indeks 33.
List<double> aoCalc(List<Candle> d) {
  final n = d.length;
  final r = List<double>.filled(n, double.nan);
  for (var i = 33; i < n; i++) {
    var s5 = 0.0, s34 = 0.0;
    for (var j = i - 33; j <= i; j++) {
      final m = (d[j].h + d[j].l) / 2;
      s34 += m;
      if (j > i - 5) s5 += m;
    }
    r[i] = s5 / 5 - s34 / 34;
  }
  return r;
}

/// Divergence AO (modul Bollinger+AO). Positif: harga Lower Low sementara AO Higher Low di setiap pasangan swing berurutan.
/// Negatif: harga Higher High sementara AO Lower High. [pts] = jumlah titik swing (2 atau 3).
/// Ambang (swing 3 candle, jarak 5-60 candle, umur ≤25 candle, selisih harga ≥0,1 ATR, titik AO = ekstrem histogram ±2 candle) adalah angka sendiri, belum teruji.
class AoDiv {
  final bool bull;
  final List<int> idx;
  final List<double> price, ao;
  const AoDiv(this.bull, this.idx, this.price, this.ao);
  int get pts => idx.length;
}

const aoDivK = 3;
const aoDivMinGap = 5;
const aoDivMaxGap = 60;
const aoDivMaxAge = 25;
const aoDivMinAtr = 0.1;

AoDiv? aoDivergence(List<Candle> d, bool bull, int pts, {int? end, List<double>? ao}) {
  final e = end ?? d.length - 1;
  if (e < 50 || e >= d.length) return null;
  final a = ao ?? aoCalc(d);
  var atr = 0.0;
  for (var i = e - 13; i <= e; i++) {
    atr += d[i].h - d[i].l;
  }
  atr /= 14;
  if (atr <= 0) return null;
  final sw = <int>[];
  for (var i = 36; i <= e - aoDivK; i++) {
    var ok = true;
    for (var j = i - aoDivK; j <= i + aoDivK && ok; j++) {
      if (j == i) continue;
      if (bull) {
        if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ok = false;
      } else {
        if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) ok = false;
      }
    }
    if (ok) sw.add(i);
  }
  if (sw.length < pts) return null;
  final pick = sw.sublist(sw.length - pts);
  if (e - pick.last > aoDivMaxAge) return null;
  for (var j = pick.last + 1; j <= e; j++) {
    if (bull ? d[j].l < d[pick.last].l : d[j].h > d[pick.last].h) return null; // swing terakhir sudah dilanggar
  }
  final pr = <double>[], av = <double>[];
  for (final i in pick) {
    pr.add(bull ? d[i].l : d[i].h);
    var v = double.nan;
    for (var j = i - 2; j <= i + 2 && j <= e; j++) {
      if (a[j].isNaN) continue;
      if (v.isNaN || (bull ? a[j] < v : a[j] > v)) v = a[j];
    }
    if (v.isNaN) return null;
    av.add(v);
  }
  for (var t = 1; t < pts; t++) {
    final gap = pick[t] - pick[t - 1];
    if (gap < aoDivMinGap || gap > aoDivMaxGap) return null;
    if (bull) {
      if (!(pr[t] < pr[t - 1] - aoDivMinAtr * atr && av[t] > av[t - 1])) return null;
    } else {
      if (!(pr[t] > pr[t - 1] + aoDivMinAtr * atr && av[t] < av[t - 1])) return null;
    }
  }
  return AoDiv(bull, pick, pr, av);
}
