import 'data.dart';
import 'risk.dart';

/// Konteks makro untuk emas & pasangan USD: arah indeks dolar (DXY) dan imbal hasil obligasi AS 10 tahun.
class MacroInfo {
  final double dxy, dxy5, dxy20; // level, perubahan 5 & 20 hari (%)
  final double y10, y5, y20; // level (%), perubahan 5 & 20 hari (poin %)
  final DateTime at;
  MacroInfo(this.dxy, this.dxy5, this.dxy20, this.y10, this.y5, this.y20, this.at);

  int get dxyDir => dxy20 > 0.7 ? 1 : (dxy20 < -0.7 ? -1 : 0);
  int get yDir => y20 > 0.15 ? 1 : (y20 < -0.15 ? -1 : 0);

  /// Bias dolar: positif = dolar menguat (menekan emas & EURUSD dll.), -2..2.
  int get usdBias => dxyDir + yDir;

  /// +1 = makro mendukung setup, -1 = melawan, 0 = netral/tak berkaitan.
  int support(String code, bool buy) {
    final s = usdSide(code, buy);
    if (s == 0 || usdBias == 0) return 0;
    return (s * usdBias) > 0 ? 1 : -1;
  }

  String get summary {
    String d(int x) => x > 0 ? 'naik' : (x < 0 ? 'turun' : 'datar');
    return 'DXY ${dxy.toStringAsFixed(2)} (${dxy5 >= 0 ? '+' : ''}${dxy5.toStringAsFixed(2)}% 5 hari, ${dxy20 >= 0 ? '+' : ''}${dxy20.toStringAsFixed(2)}% 20 hari: ${d(dxyDir)}) • '
        'US10Y ${y10.toStringAsFixed(2)}% (${y5 >= 0 ? '+' : ''}${y5.toStringAsFixed(2)} poin 5 hari, ${y20 >= 0 ? '+' : ''}${y20.toStringAsFixed(2)} poin 20 hari: ${d(yDir)})';
  }
}

MacroInfo? _cache;

double _chg(List<Candle> d, int n, {bool pct = true}) {
  if (d.length <= n) return 0;
  final a = d[d.length - 1 - n].c, b = d.last.c;
  return pct ? (b / a - 1) * 100 : b - a;
}

Future<MacroInfo?> fetchMacro() async {
  if (_cache != null && DateTime.now().difference(_cache!.at).inMinutes < 30) return _cache;
  try {
    final dx = await fetchCandles('DX-Y.NYB', range: '6mo', interval: '1d');
    final yy = await fetchCandles('^TNX', range: '6mo', interval: '1d');
    if (dx.length < 25 || yy.length < 25) return _cache;
    _cache = MacroInfo(dx.last.c, _chg(dx, 5), _chg(dx, 20), yy.last.c, _chg(yy, 5, pct: false), _chg(yy, 20, pct: false), DateTime.now());
  } catch (_) {}
  return _cache;
}
