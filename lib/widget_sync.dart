import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'smc.dart';
import 'store.dart';
import 'zonealert.dart';

/// Widget layar utama 4x1 (native Android, tanpa plugin): Dart hanya menulis data ke SharedPreferences,
/// widget membaca file yang sama dan menggambar ulang sendiri tiap beberapa menit.
class WidgetSync {
  /// Instrumen yang dikunci untuk widget ("KODE|interval"), null = ikuti instrumen terakhir dibuka.
  static Future<String?> pinned() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final v = p.getString('wg_pin');
      return (v == null || v.isEmpty) ? null : v;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setPin(String? v) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('wg_pin', v ?? '');
    } catch (_) {}
  }

  static Future<bool> on() async {
    try {
      return (await SharedPreferences.getInstance()).getBool('wg_on') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Pilihan isi widget (kunci → nama). Dibaca juga oleh widget native lewat SharedPreferences ("wg_opts").
  static const optNames = {
    'code': 'Kode instrumen',
    'sub': 'Timeframe & jam pembaruan',
    'price': 'Harga',
    'chg': 'Perubahan %',
    'status': 'Status SMC / BUY-SELL',
    'score': 'Skor setup',
    'setup': 'Rencana: arah, entry, SL, TP1',
    'zone': 'Zona beli/jual (Rekomendasi & zona)',
    'reco': 'Kondisi rekomendasi (Kuat/Netral/Lemah)',
  };
  static const optDefault = ['code', 'sub', 'price', 'chg', 'status', 'score', 'reco'];

  static Future<List<String>> opts() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final v = p.getString('wg_opts');
      if (v == null) return [...optDefault];
      return v.split(',').where(optNames.containsKey).toList();
    } catch (_) {
      return [...optDefault];
    }
  }

  static Future<void> setOpts(List<String> o) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('wg_opts', o.join(','));
    } catch (_) {}
  }

  static String _hex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// Tulis data ke widget lalu minta Android menggambar ulang.
  static Future<void> push(String code, String iv, List<Candle> d, {SetupEval? ev, String? verdict, SmcSetup? su}) async {
    if (d.length < 2) return;
    final pin = await pinned();
    if (pin != null && pin != '$code|$iv') return; // widget dikunci ke instrumen lain
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('wg_code', code);
      await p.setString('wg_iv', iv);
      await p.setBool('wg_on', true);
    } catch (_) {}
    try {
      final sp = await SharedPreferences.getInstance();
      final dec = decFor(code);
      final last = d.last.c, prev = d[d.length - 2].c;
      final pct = prev == 0 ? 0.0 : (last - prev) / prev * 100;
      final up = pct >= 0;
      final t = DateTime.now(); // jam pembaruan data (bukan jam candle)
      String two(int n) => n.toString().padLeft(2, '0');
      var status = '', sc = 0xFFFFFF, scoreTxt = '';
      if (ev != null) {
        scoreTxt = ev.score == null ? '' : '${ev.score}';
        status = ev.status;
        sc = ev.status == 'SIAP' ? 0x2EE6A6 : (ev.status == 'BENTROK HTF' || ev.status == 'PASAR TUTUP' ? 0xFF5C6C : 0xFFC247);
      } else if (verdict != null) {
        status = verdict;
        sc = verdict == 'BUY' ? 0x2EE6A6 : (verdict == 'SELL' ? 0xFF5C6C : 0xFFC247);
      }
      await sp.setString('wg_code', code);
      await sp.setString('wg_sub', '${tfLabel(iv)} • upd ${two(t.hour)}:${two(t.minute)}');
      await sp.setString('wg_price', last.toStringAsFixed(dec));
      await sp.setString('wg_chg', '${up ? '+' : ''}${pct.toStringAsFixed(2)}%');
      await sp.setString('wg_chg_col', _hex(up ? 0x2EE6A6 : 0xFF5C6C));
      await sp.setString('wg_st', status);
      await sp.setString('wg_sc', scoreTxt);
      await sp.setString('wg_status', status + (scoreTxt.isEmpty ? '' : '\nSkor $scoreTxt'));
      String zt = '', rc = '';
      try {
        final oo = await opts();
        if (oo.contains('zone')) zt = ZoneAlert.widgetText(code, closedOnly(d, iv, code), iv, d);
        if (oo.contains('reco')) rc = ZoneAlert.condText(code, closedOnly(d, iv, code), iv, d);
      } catch (_) {}
      await sp.setString('wg_zone', zt);
      await sp.setString('wg_reco', rc);
      await sp.setString('wg_setup', su == null ? '' : '${su.buy ? 'BUY' : 'SELL'} ${su.entry.toStringAsFixed(dec)} • SL ${su.sl.toStringAsFixed(dec)} • TP ${su.tp1.toStringAsFixed(dec)}');
      await sp.setString('wg_status_col', _hex(sc));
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
    final all = await fetchCandles(code, range: rangeFor(iv), interval: iv);
    final d = closedOnly(all, iv, code);
    if (d.length < 80) return;
    final live = all.last.c;
    SetupEval? ev;
    try {
      final sm = analyzeSmc(d, idx: !isForex(code), live: live);
      if (sm != null && !isDeriv0(code)) ev = await evaluateSetup(code, iv, d, sm);
    } catch (_) {}
    SmcSetup? su;
    try {
      su = analyzeSmc(d, idx: !isForex(code), live: live)?.setup;
    } catch (_) {}
    await push(code, iv, all, ev: ev, su: su);
  }

  static bool isDeriv0(String c) => RegExp(r'^(R_|1HZ|BOOM|CRASH)').hasMatch(c);
}
