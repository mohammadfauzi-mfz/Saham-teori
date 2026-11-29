import 'data.dart';
import 'mtf.dart';
import 'position.dart';
import 'signals.dart';
import 'smc.dart';
import 'store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pemindaian latar belakang (±15 menit): memeriksa instrumen penting dan mencatat setup SIAP ke Uji maju,
/// meski aplikasi tidak dibuka. Instrumen: terakhir dibuka, aturan notifikasi sinyal, dan watchlist.
class AutoScan {
  static Future<void> run() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final targets = <String, List<String>>{};
    void add(String c, String iv) => targets.putIfAbsent('$c|$iv', () => [c, iv]);
    final lc = p.getString('last_code'), li = p.getString('last_iv');
    if (lc != null && li != null) add(lc, li);
    try {
      for (final r in await Signals.rules()) {
        add(r.code, r.iv);
      }
    } catch (_) {}
    try {
      for (final c in await Store.watch()) {
        add(c, isForex(c) ? '15m' : '1d');
      }
    } catch (_) {}
    await Settings.load();
    var n = 0;
    for (final t in targets.values) {
      if (n++ >= 8) break;
      try {
        final d = await fetchCandles(t[0], range: rangeFor(t[1]), interval: t[1]);
        if (d.length < 100) continue;
        final sm = analyzeSmc(d, idx: !isForex(t[0]));
        if (sm == null || sm.setup == null) continue;
        // hindari evaluasi berat bila belum di zona: SIAP mensyaratkan harga sudah di zona
        if (!sm.setup!.inZone) continue;
        final e = await evaluateSetup(t[0], t[1], d, sm);
        if (e.status == 'SIAP') await Positions.autoLog(t[0], t[1], sm.setup!, e.score, e.feats);
      } catch (_) {}
    }
  }
}
