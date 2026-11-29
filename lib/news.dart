import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class NewsEv {
  final String title, cur;
  final DateTime t; // UTC
  NewsEv(this.title, this.cur, this.t);
}

/// Kalender ekonomi (berita berdampak tinggi). Sumber: feed publik mingguan; disimpan 3 jam agar hemat data.
class News {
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
