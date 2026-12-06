import 'notiflog.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class NewsEv {
  final String title, cur;
  final DateTime t; // UTC
  NewsEv(this.title, this.cur, this.t);
}

/// Kalender ekonomi (berita berdampak tinggi). Sumber: feed publik mingguan; disimpan 3 jam agar hemat data.
final _nn = FlutterLocalNotificationsPlugin();

class News {
  static Future<bool> remindOn() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('nw_on') ?? false;
  }

  static Future<void> setRemind(bool v) async => (await SharedPreferences.getInstance()).setBool('nw_on', v);

  /// Berita berdampak tinggi dalam rentang waktu (urut waktu).
  static Future<List<NewsEv>> between(DateTime fromUtc, DateTime toUtc) async {
    final l = (await events()).where((e) => !e.t.isBefore(fromUtc) && e.t.isBefore(toUtc)).toList()..sort((a, b) => a.t.compareTo(b.t));
    return l;
  }

  /// Notifikasi pengingat ≤30 menit sebelum berita berdampak tinggi yang memengaruhi [codes] (sekali per berita).
  static Future<void> remind(Set<String> codes) async {
    try {
      if (!await remindOn()) return;
      final now = DateTime.now().toUtc();
      final p = await SharedPreferences.getInstance();
      final seen = (p.getStringList('nw_seen') ?? <String>[]).toList();
      var init = false;
      for (final e in await events()) {
        final m = e.t.difference(now).inMinutes;
        if (m < 0 || m > 30) continue;
        final key = '${e.cur}|${e.title}|${e.t.millisecondsSinceEpoch}';
        if (seen.contains(key)) continue;
        final aff = codes.where((c) => currencies(c).contains(e.cur)).toList();
        if (aff.isEmpty) continue;
        if (!init) {
          await _nn.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
          init = true;
        }
        final lt = e.t.toLocal();
        final hm = '${lt.hour.toString().padLeft(2, '0')}:${lt.minute.toString().padLeft(2, '0')}';
        await NotifLog.show(_nn, 
            7000 + (e.t.millisecondsSinceEpoch ~/ 60000) % 900,
            'Berita besar ${m <= 1 ? 'sebentar lagi' : '$m menit lagi'}: ${e.cur} ${e.title}',
            'Rilis $hm (jam HP). Memengaruhi ${aff.take(4).join(', ')}. Spread melebar dan harga bisa loncat; hindari entry baru dan jangan menaruh SL ketat.',
            const NotificationDetails(
                android: AndroidNotificationDetails('news_remind', 'Pengingat berita besar',
                    channelDescription: 'Pengingat sebelum berita ekonomi berdampak tinggi', importance: Importance.high, priority: Priority.high)));
        seen.add(key);
      }
      if (seen.length > 60) seen.removeRange(0, seen.length - 60);
      await p.setStringList('nw_seen', seen);
    } catch (_) {}
  }

  static List<NewsEv>? _mem;
  static DateTime? _at;

  static Future<List<NewsEv>> events() async {
    if (_mem != null && _at != null && DateTime.now().difference(_at!).inMinutes < 180) return _mem!;
    String? raw;
    try {
      final p = await SharedPreferences.getInstance();
      final at = p.getInt('news_at') ?? 0;
      raw = p.getString('news_raw');
      if (raw == null || DateTime.now().millisecondsSinceEpoch - at > 3 * 3600 * 1000) {
        try {
          final r = await http
              .get(Uri.parse('https://nfs.faireconomy.media/ff_calendar_thisweek.json'), headers: {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(seconds: 10));
          if (r.statusCode == 200 && r.body.startsWith('[')) {
            raw = r.body;
            await p.setString('news_raw', raw);
          }
        } catch (_) {}
        await p.setInt('news_at', DateTime.now().millisecondsSinceEpoch); // jangan coba terus-menerus bila gagal
      }
    } catch (_) {}
    final out = <NewsEv>[];
    if (raw != null) {
      try {
        for (final e in jsonDecode(raw) as List) {
          if ((e['impact'] ?? '').toString() != 'High') continue;
          final t = DateTime.tryParse((e['date'] ?? '').toString());
          if (t == null) continue;
          out.add(NewsEv((e['title'] ?? '').toString(), (e['country'] ?? '').toString(), t.toUtc()));
        }
      } catch (_) {}
    }
    _mem = out;
    _at = DateTime.now();
    return out;
  }

  /// Mata uang yang terpengaruh oleh instrumen [code].
  static Set<String> currencies(String code) {
    final c = code.toUpperCase();
    if (c.startsWith('XAU') || c.startsWith('XAG')) return {'USD'};
    if (RegExp(r'^[A-Z]{6}$').hasMatch(c)) return {c.substring(0, 3), c.substring(3)};
    return {};
  }

  /// Berita berdampak tinggi yang akan rilis ≤ [before] menit lagi atau baru rilis ≤ [after] menit lalu.
  static Future<NewsEv?> near(String code, {int before = 30, int after = 15}) async {
    final cur = currencies(code);
    if (cur.isEmpty) return null;
    final now = DateTime.now().toUtc();
    for (final e in await events()) {
      if (!cur.contains(e.cur)) continue;
      final m = e.t.difference(now).inMinutes;
      if (m <= before && m >= -after) return e;
    }
    return null;
  }

  /// Berita berdampak tinggi berikutnya (≤ 24 jam).
  static Future<NewsEv?> next(String code) async {
    final cur = currencies(code);
    final now = DateTime.now().toUtc();
    NewsEv? best;
    for (final e in await events()) {
      if (!cur.contains(e.cur) || e.t.isBefore(now) || e.t.difference(now).inHours > 24) continue;
      if (best == null || e.t.isBefore(best.t)) best = e;
    }
    return best;
  }
}
