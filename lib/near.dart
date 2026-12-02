import 'package:shared_preferences/shared_preferences.dart';

/// Batas jarak harga ke entry/zona agar notifikasi dikirim. Satuan ATR timeframe instrumen.
/// 0 = hanya saat menyentuh, >0 = juga saat mendekati dalam jarak itu, -1 = tanpa batas.
class NearGate {
  static const options = [0.0, 0.5, 1.0, 2.0, -1.0];
  static const names = ['Menyentuh saja', 'Dekat ≤0,5 ATR', 'Dekat ≤1 ATR', 'Dekat ≤2 ATR', 'Tanpa batas'];

  static Future<double> lim() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getDouble('nr_atr') ?? 1.0;
  }

  static Future<void> setLim(double v) async => (await SharedPreferences.getInstance()).setDouble('nr_atr', v);

  /// Harga [price] dianggap menyentuh/dekat zona [lo, hi] bila jaraknya ≤ [lim] ATR (toleransi 0,1 ATR untuk "menyentuh").
  static bool near(double price, double lo, double hi, double atr, double lim) {
    if (lim < 0) return true;
    if (atr <= 0) return true;
    final dist = price < lo ? lo - price : (price > hi ? price - hi : 0.0);
    return dist <= (lim == 0 ? 0.1 : lim) * atr;
  }
}
