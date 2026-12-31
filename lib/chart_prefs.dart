// Pilihan indikator/overlay grafik Analisis yang diingat antar sesi (hanya preferensi tampilan; tidak memengaruhi analisis).
import 'package:shared_preferences/shared_preferences.dart';

class ChartPrefs {
  static const key = 'ui_chart_toggles';

  static String encode(Map<String, bool> m) => m.entries.map((e) => '${e.key}=${e.value ? 1 : 0}').join(',');

  /// Hanya kunci dikenal ([allowed]) dan nilai 0/1 yang diterima; selain itu diabaikan (tahan data rusak).
  static Map<String, bool> decode(String? s, Iterable<String> allowed) {
    final ok = allowed.toSet();
    final r = <String, bool>{};
    if (s == null || s.isEmpty) return r;
    for (final part in s.split(',')) {
      final kv = part.split('=');
      if (kv.length != 2 || !ok.contains(kv[0]) || (kv[1] != '0' && kv[1] != '1')) continue;
      r[kv[0]] = kv[1] == '1';
    }
    return r;
  }

  static Future<Map<String, bool>> load(Iterable<String> allowed) async {
    try {
      return decode((await SharedPreferences.getInstance()).getString(key), allowed);
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(Map<String, bool> m) async {
    try {
      await (await SharedPreferences.getInstance()).setString(key, encode(m));
    } catch (_) {}
  }
}
