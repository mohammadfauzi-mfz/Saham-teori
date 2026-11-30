import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'position.dart';
import 'signals.dart';
import 'smc.dart';
import 'store.dart';
import 'zonealert.dart';

final FlutterLocalNotificationsPlugin _sn = FlutterLocalNotificationsPlugin();

/// Pemindaian latar belakang (±15 menit): memeriksa instrumen penting, mencatat setup SIAP ke Uji maju,
/// dan memberi notifikasi "setup baru terbentuk" (agar sempat memasang limit order) serta "SIAP".
/// Instrumen: terakhir dibuka, aturan notifikasi sinyal, dan watchlist.
class AutoScan {
  static Future<bool> newOn() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('ns_on') ?? true;
  }

  static Future<int> minScore() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getInt('ns_min') ?? 60;
  }

  static Future<void> setNewOn(bool v) async => (await SharedPreferences.getInstance()).setBool('ns_on', v);
  static Future<void> setMinScore(int v) async => (await SharedPreferences.getInstance()).setInt('ns_min', v);

  static Future<void> run() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final notifyNew = p.getBool('ns_on') ?? true;
    final minSc = p.getInt('ns_min') ?? 60;
    final targets = <String, List<String>>{};
    void add(String c, String iv) => targets.putIfAbsent('$c|$iv', () => [c, iv]);
    final lc = p.getString('last_code'), li = p.getString('last_iv');
    if (lc != null && li != null) add(lc, li);
    final smcRules = <String>{};
    try {
      for (final r in await Signals.rules()) {
        add(r.code, r.iv);
        if (r.smc) smcRules.add(r.key);
      }
    } catch (_) {}
    try {
      for (final c in await Store.watch()) {
        add(c, isForex(c) ? '15m' : '1d');
      }
    } catch (_) {}
    await Settings.load();
    try {
      await _sn.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    } catch (_) {}
    final seen = <String, dynamic>{};
    try {
      seen.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('ns_seen') ?? '{}') as Map));
    } catch (_) {}
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    seen.removeWhere((k, v) => v is! List || nowMs - (v[1] as num) > 12 * 3600 * 1000);
    var n = 0;
    for (final t in targets.values) {
      if (n++ >= 8) break;
      try {
        final code = t[0], iv = t[1];
        final d = await fetchCandles(code, range: rangeFor(iv), interval: iv);
        if (d.length < 100) continue;
        await ZoneAlert.check(code, iv, d);
        final sm = analyzeSmc(d, idx: !isForex(code));
        final u = sm?.setup;
        if (sm == null || u == null) continue;
        if (!u.inZone && !notifyNew) continue;
        final e = await evaluateSetup(code, iv, d, sm);
        if (e.status == 'SIAP') await Positions.autoLog(code, iv, u, e.score, e.feats);
        if (!notifyNew) continue;
        final dec = decFor(code);
        final key = '$code|$iv|${u.buy ? 'B' : 'S'}|${u.lo.toStringAsFixed(dec)}';
        final st = seen[key] is List ? (seen[key] as List)[0] as String : null;
        final side = u.buy ? 'BUY' : 'SELL';
        String f(double x) => x.toStringAsFixed(dec);
        final plan = 'Entry ${f(u.entry)} • SL ${f(u.sl)} • TP1 ${f(u.tp1)} (RR 1:${u.rr.toStringAsFixed(1)})';
        final id = 4000 + (key.hashCode & 0xfff);
        if (st == null && (e.score ?? 0) >= minSc && e.status != 'PASAR TUTUP' && e.status != 'BENTROK HTF' && e.status != 'TAHAN: BERITA') {
          await _show(id, '$code ${tfLabel(iv)}: setup $side baru (skor ${e.score})',
              '${u.buy ? 'Buy Limit' : 'Sell Limit'} bisa dipasang. $plan. Status: ${e.status}.');
          seen[key] = ['new', nowMs];
        }
        if (e.status == 'SIAP' && st != 'siap' && !smcRules.contains('$code|$iv')) {
          await _show(id + 5000, '$code ${tfLabel(iv)}: setup $side SIAP', '$plan. Cek checklist sebelum entry.');
          seen[key] = ['siap', nowMs];
        }
      } catch (_) {}
    }
    try {
      await p.setString('ns_seen', jsonEncode(seen));
    } catch (_) {}
  }

  static Future<void> _show(int id, String title, String body) => _sn.show(
      id,
      title,
      body,
      const NotificationDetails(
          android: AndroidNotificationDetails('new_setup', 'Setup baru & SIAP',
              channelDescription: 'Setup SMC baru terbentuk atau siap dieksekusi',
              importance: Importance.high,
              priority: Priority.high)));
}
