import 'notiflog.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'store.dart';

class MoveChg {
  final double chg, ref; // perubahan persen, harga acuan
  MoveChg(this.chg, this.ref);
}

/// Alert pergerakan harga ekstrem (forex, emas, BTC): memberi tahu saat harga naik/turun >= X% dalam 24 jam terakhir.
/// Hanya untuk instrumen forex di Watchlist yang diberi ambang; datanya dari Deriv (tanpa Yahoo).
class Movement {
  static final _np = FlutterLocalNotificationsPlugin();
  static DateTime? _last;

  /// Ambang per instrumen dalam persen, mis. {'XAUUSD': 10.0}.
  static Future<Map<String, double>> rules() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    try {
      final m = jsonDecode(p.getString('mv_rules') ?? '{}') as Map;
      return {for (final e in m.entries) e.key as String: (e.value as num).toDouble()};
    } catch (_) {
      return {};
    }
  }

  static Future<void> setRule(String code, double? pct) async {
    final r = await rules();
    if (pct == null || pct <= 0) {
      r.remove(code);
    } else {
      r[code] = pct;
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('mv_rules', jsonEncode(r));
    if (pct == null || pct <= 0) {
      // buang status lama agar aturan baru mulai dari nol
      final st = <String, dynamic>{};
      try {
        st.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('mv_state') ?? '{}') as Map));
      } catch (_) {}
      st.remove(code);
      await p.setString('mv_state', jsonEncode(st));
    }
  }

  /// Perubahan persen harga terakhir dibanding penutupan 24 jam sebelumnya (candle terakhir yang waktunya <= 24 jam lalu).
  /// Setelah akhir pekan acuannya penutupan terakhir sebelum jeda. null bila data tidak cukup (tidak menebak).
  static MoveChg? change24h(List<Candle> d) {
    if (d.length < 10) return null;
    final last = d.last;
    final target = last.t.subtract(const Duration(hours: 24));
    Candle? ref;
    for (final c in d) {
      if (c.t.isAfter(target)) break;
      ref = c;
    }
    if (ref == null) {
      // data dimulai kurang dari 24 jam lalu: pakai candle pertama hanya bila cakupannya >= 20 jam
      if (last.t.difference(d.first.t).inHours < 20) return null;
      ref = d.first;
    }
    if (ref.c <= 0) return null;
    return MoveChg((last.c - ref.c) / ref.c * 100, ref.c);
  }

  /// Dipanggil dari pemindaian latar belakang (dibatasi minimal 3 menit antar pemeriksaan).
  static Future<void> check() async {
    final now = DateTime.now();
    if (_last != null && now.difference(_last!).inMinutes < 3) return;
    _last = now;
    final rs = await rules();
    if (rs.isEmpty) return;
    final watch = await Store.watch();
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final st = <String, dynamic>{};
    try {
      st.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('mv_state') ?? '{}') as Map));
    } catch (_) {}
    var changed = false;
    var inited = false;
    for (final e in rs.entries) {
      final code = e.key, th = e.value;
      if (!isForex(code) || !watch.contains(code)) continue;
      try {
        final d = await fetchCandles(code, range: '1d', interval: '15m', strict: true); // 120 candle (~30 jam): cukup untuk acuan 24 jam
        final r = change24h(d);
        if (r == null) continue;
        final dir = r.chg < 0 ? 'dn' : 'up';
        final cur = st[code] as String?;
        if (r.chg.abs() >= th) {
          if (cur == dir) continue; // sudah diberi tahu untuk pergerakan ini
          st[code] = dir;
          changed = true;
          if (!inited) {
            inited = true;
            try {
              await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
            } catch (_) {}
          }
          final dec = decFor(code);
          await NotifLog.show(_np, 
              13000 + (code.hashCode & 0xfff),
              '⚠️ $code ${r.chg < 0 ? 'TURUN' : 'NAIK'} ${r.chg.abs().toStringAsFixed(1)}% (24 jam)',
              'Harga ${d.last.c.toStringAsFixed(dec)} dari ${r.ref.toStringAsFixed(dec)} • ambang ${th.toStringAsFixed(th == th.roundToDouble() ? 0 : 1)}%. '
                  'Pergerakan ekstrem: cek berita dan jangan memaksa entry.',
              const NotificationDetails(
                  android: AndroidNotificationDetails('move', 'Pergerakan harga ekstrem',
                      channelDescription: 'Harga naik/turun tajam dalam 24 jam di instrumen watchlist',
                      importance: Importance.high,
                      priority: Priority.high)));
        } else if (cur != null && r.chg.abs() < 0.7 * th) {
          st.remove(code); // kembali tenang: alert aktif lagi untuk pergerakan berikutnya
          changed = true;
        }
      } catch (_) {}
    }
    if (changed) await p.setString('mv_state', jsonEncode(st));
  }
}
