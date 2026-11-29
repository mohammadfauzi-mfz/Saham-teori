import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'smc.dart';
import 'store.dart';

/// Widget layar utama 4x1: menampilkan instrumen yang terakhir dibuka di aplikasi.
class WidgetSync {
  static const _provider = 'mfz.sahamteori.widget.SahamWidget';

  static Future<bool> on() async {
    try {
      return (await SharedPreferences.getInstance()).getBool('wg_on') ?? false;
    } catch (_) {
      return false;
    }
  }

  static String _hex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// Tulis data ke widget lalu minta Android menggambar ulang.
  static Future<void> push(String code, String iv, List<Candle> d, {SetupEval? ev, String? verdict}) async {
    if (d.length < 2) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('wg_code', code);
      await p.setString('wg_iv', iv);
      await p.setBool('wg_on', true);
    } catch (_) {}
    try {
      final dec = decFor(code);
      final last = d.last.c, prev = d[d.length - 2].c;
      final pct = prev == 0 ? 0.0 : (last - prev) / prev * 100;
      final up = pct >= 0;
      final t = d.last.t.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      var status = '', sc = 0xFFFFFF;
      if (ev != null) {
        status = ev.status + (ev.score == null ? '' : '\nSkor ${ev.score}');
        sc = ev.status == 'SIAP' ? 0x2EE6A6 : (ev.status == 'BENTROK HTF' || ev.status == 'PASAR TUTUP' ? 0xFF5C6C : 0xFFC247);
      } else if (verdict != null) {
        status = verdict;
        sc = verdict == 'BUY' ? 0x2EE6A6 : (verdict == 'SELL' ? 0xFF5C6C : 0xFFC247);
      }
      await HomeWidget.saveWidgetData<String>('wg_code', code);
      await HomeWidget.saveWidgetData<String>('wg_sub', '${tfLabel(iv)} • ${two(t.hour)}:${two(t.minute)}');
      await HomeWidget.saveWidgetData<String>('wg_price', last.toStringAsFixed(dec));
      await HomeWidget.saveWidgetData<String>('wg_chg', '${up ? '+' : ''}${pct.toStringAsFixed(2)}%');
      await HomeWidget.saveWidgetData<String>('wg_chg_col', _hex(up ? 0x2EE6A6 : 0xFF5C6C));
      await HomeWidget.saveWidgetData<String>('wg_status', status);
      await HomeWidget.saveWidgetData<String>('wg_status_col', _hex(sc));
      await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
    } catch (_) {}
  }

  /// Latar belakang (±15 menit): segarkan data widget untuk instrumen terakhir.
  static Future<void> backgroundRefresh() async {
    if (!await on()) return;
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final code = p.getString('wg_code'), iv = p.getString('wg_iv');
    if (code == null || iv == null) return;
    await Settings.load();
    final d = await fetchCandles(code, range: rangeFor(iv), interval: iv);
    if (d.length < 80) return;
    SetupEval? ev;
    try {
      final sm = analyzeSmc(d, idx: !isForex(code));
      if (sm != null && !isDeriv0(code)) ev = await evaluateSetup(code, iv, d, sm);
    } catch (_) {}
    await push(code, iv, d, ev: ev);
  }

  static bool isDeriv0(String c) => RegExp(r'^(R_|1HZ|BOOM|CRASH)').hasMatch(c);
}
