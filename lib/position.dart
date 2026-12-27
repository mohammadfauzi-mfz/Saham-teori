import 'notiflog.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'deriv.dart';
import 'smc.dart';

/// Setup SMC yang "dikunci": rencana entry/SL/TP tetap, tidak ikut berubah saat rekomendasi berganti.
class LockedPos {
  final int id; // waktu dikunci (ms)
  final String code, iv;
  final bool buy;
  final double entry, sl, tp1, tp2, zlo, zhi, rr;
  String status; // MENUNGGU | AKTIF | TP1 | SL | BATAL
  double? closeR;
  String notified;
  bool auto; // dicatat otomatis oleh aplikasi untuk uji maju (tanpa notifikasi)
  int? score;
  List<String> feats;
  LockedPos(this.id, this.code, this.iv, this.buy, this.entry, this.sl, this.tp1, this.tp2, this.zlo, this.zhi, this.rr,
      this.status, this.closeR, this.notified, [this.auto = false, this.score, this.feats = const []]);
  double get risk => (entry - sl).abs();
  bool get active => status == 'MENUNGGU' || status == 'AKTIF';
  Map<String, dynamic> toJson() => {
        'id': id, 'code': code, 'iv': iv, 'buy': buy, 'entry': entry, 'sl': sl, 'tp1': tp1, 'tp2': tp2,
        'zlo': zlo, 'zhi': zhi, 'rr': rr, 'status': status, 'closeR': closeR, 'notified': notified, 'auto': auto, 'score': score, 'feats': feats,
      };
  factory LockedPos.fromJson(Map<String, dynamic> j) {
    double g(String k) => (j[k] as num).toDouble();
    return LockedPos((j['id'] as num).toInt(), j['code'] as String, j['iv'] as String, j['buy'] as bool, g('entry'),
        g('sl'), g('tp1'), g('tp2'), g('zlo'), g('zhi'), g('rr'), j['status'] as String,
        (j['closeR'] as num?)?.toDouble(), (j['notified'] as String?) ?? (j['status'] as String), (j['auto'] as bool?) ?? false, (j['score'] as num?)?.toInt(),
        ((j['feats'] as List?) ?? const []).map((e) => e.toString()).toList());
  }
  static LockedPos fromSetup(String code, String iv, SmcSetup u) {
    final st = u.inZone ? 'AKTIF' : 'MENUNGGU';
    return LockedPos(DateTime.now().millisecondsSinceEpoch, code, iv, u.buy, u.entry, u.sl, u.tp1, u.tp2, u.lo, u.hi,
        u.rr, st, null, st);
  }
}

/// Untung/rugi berjalan dalam R pada harga [price].
double liveR(LockedPos p, double price) =>
    p.risk <= 0 ? 0 : (p.buy ? price - p.entry : p.entry - price) / p.risk;

/// Perbarui status dari candle sesudah dikunci (SL dianggap kena lebih dulu bila satu candle menyentuh SL dan TP).
/// true jika status berubah.
bool evalPos(LockedPos p, List<Candle> d) {
  if (!p.active || d.isEmpty) return false;
  final before = p.status;
  final buy = p.buy;
  final cs = <Candle>[
    ...d.where((c) => c.t.millisecondsSinceEpoch > p.id),
    Candle(d.last.t, d.last.c, d.last.c, d.last.c, d.last.c, 0),
  ];
  for (final c in cs) {
    if (p.status == 'MENUNGGU') {
      final touch = buy ? c.l <= p.entry : c.h >= p.entry;
      if (touch) {
        p.status = 'AKTIF';
        if (buy ? c.l <= p.sl : c.h >= p.sl) {
          p.status = 'SL';
          p.closeR = -1;
          break;
        }
        continue;
      }
      if (buy ? c.h >= p.tp1 : c.l <= p.tp1) {
        p.status = 'BATAL';
        break;
      }
    } else {
      if (buy ? c.l <= p.sl : c.h >= p.sl) {
        p.status = 'SL';
        p.closeR = -1;
        break;
      }
      if (buy ? c.h >= p.tp1 : c.l <= p.tp1) {
        p.status = 'TP1';
        p.closeR = p.rr;
        break;
      }
    }
  }
  return p.status != before;
}

/// Peringatan untuk posisi aktif: bukan perintah keluar, hanya info agar keputusan tetap sesuai rencana.
List<String> posWarnings(LockedPos p, Smc? sm, List<Candle> d) {
  final w = <String>[];
  if (p.status != 'AKTIF' || d.isEmpty) return w;
  final price = d.last.c;
  if (p.buy ? price < p.zlo : price > p.zhi) {
    w.add('Harga sudah di luar zona setup (sisi invalidasi). Ikuti rencana SL.');
  }
  if (sm != null && sm.breaks.any((b) => b.choch && b.bull != p.buy && b.to >= d.length - 10)) {
    w.add('CHoCH/MSS berlawanan muncul: struktur mulai berbalik. Ini peringatan, bukan setup baru. Keluar hanya jika sesuai rencana (SL/invalidasi).');
  }
  final r = liveR(p, price);
  if (r <= -0.7) w.add('Harga sudah ${(-r * 100).toStringAsFixed(0)}% menuju SL.');
  if (r >= 0.8 * p.rr && r < p.rr) w.add('Mendekati TP1. Pertimbangkan amankan sebagian atau geser SL ke entry.');
  return w;
}

final FlutterLocalNotificationsPlugin _pp = FlutterLocalNotificationsPlugin();

class Positions {
  static Future<SharedPreferences> _p() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p;
  }

  static Future<List<LockedPos>> all() async {
    final s = (await _p()).getString('pos_list');
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => LockedPos.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> save(List<LockedPos> l) async =>
      (await SharedPreferences.getInstance()).setString('pos_list', jsonEncode(l.map((e) => e.toJson()).toList()));

  static Future<void> add(LockedPos p) async {
    final l = await all();
    l.add(p);
    await save(l);
  }

  /// Uji maju: setiap setup berstatus SIAP dicatat otomatis (sekali) supaya hasil nyatanya bisa diukur.
  static String _kind(List<String> f) => f.contains('z_all') ? 'z' : f.contains('bf_all') ? 'b' : f.contains('bb_all') ? 'p' : 's';

  static Future<void> autoLog(String code, String iv, SmcSetup u, int? score, [List<String> feats = const [], bool zone = false]) async {
    final l = await all();
    final risk = (u.entry - u.sl).abs();
    final now = DateTime.now().millisecondsSinceEpoch;
    final dup = l.any((e) =>
        _kind(e.feats) == _kind(feats) &&
        e.code == code &&
        e.iv == iv &&
        e.buy == u.buy &&
        ((e.active && (e.entry - u.entry).abs() < (risk <= 0 ? 1 : risk)) ||
            (now - e.id < 6 * 3600 * 1000 && (e.entry - u.entry).abs() < 0.5 * (risk <= 0 ? 1 : risk))));
    if (dup) return;
    final p = LockedPos.fromSetup(code, iv, u);
    p.auto = true;
    // Zona Rekomendasi: entry harus benar-benar tercapai dulu (MENUNGGU → AKTIF) sebelum dinilai TP1/SL.
    // Zona yang hanya menyentuh tepi luar tanpa mencapai entry berakhir BATAL dan tidak masuk statistik.
    if (feats.contains('z_all')) p.status = p.notified = 'MENUNGGU';
    p.score = score;
    p.feats = List<String>.from(feats);
    l.add(p);
    // simpan maksimal 400 catatan otomatis terbaru
    final au = l.where((e) => e.auto && !e.active).toList();
    if (au.length > 400) {
      au.sort((a, b) => a.id.compareTo(b.id));
      for (final x in au.take(au.length - 400)) {
        l.remove(x);
      }
    }
    await save(l);
  }

  /// Catatan otomatis yang kelamaan terbuka (≈40 candle, min 2 jam, maks 3 hari) dibatalkan agar tidak menghalangi catatan baru.
  static void expire(LockedPos p) {
    if (!p.auto || !p.active) return;
    const tf = {'1m': 1, '5m': 5, '15m': 15, '30m': 30, '60m': 60, '4h': 240, '1d': 1440, '1wk': 10080};
    final lim = ((tf[p.iv] ?? 60) * 40).clamp(120, 4320);
    if (DateTime.now().millisecondsSinceEpoch - p.id > lim * 60000) p.status = 'BATAL';
  }

  static Future<void> remove(int id) async {
    final l = await all();
    l.removeWhere((e) => e.id == id);
    await save(l);
  }

  static Future<bool> anyActive() async => (await all()).any((e) => e.active);

  /// Dipanggil halaman Analisis dengan data terbaru. Mengembalikan posisi yang statusnya berubah.
  static Future<List<LockedPos>> sync(String code, String iv, List<Candle> d) async {
    final l = await all();
    final changed = <LockedPos>[];
    for (final p in l.where((e) => e.code == code && e.iv == iv && e.active)) {
      expire(p);
      if (evalPos(p, d) || !p.active) {
        p.notified = p.status; // sudah ditampilkan di aplikasi, tak perlu notifikasi lagi
        if (!p.auto) changed.add(p);
      }
    }
    await save(l);
    return changed;
  }

  static String msg(LockedPos p) {
    final dec = decFor(p.code);
    switch (p.status) {
      case 'AKTIF':
        return 'Terisi ${p.entry.toStringAsFixed(dec)} • SL ${p.sl.toStringAsFixed(dec)} • TP1 ${p.tp1.toStringAsFixed(dec)} • TP2 ${p.tp2.toStringAsFixed(dec)}';
      case 'TP1':
        return 'TP1 tercapai (+${p.rr.toStringAsFixed(1)}R) • amankan profit / geser SL ke entry';
      case 'SL':
        return 'Kena SL ${p.sl.toStringAsFixed(dec)} (-1R) • pastikan posisi di broker tertutup';
      default:
        return 'TP tercapai tanpa menyentuh entry • setup batal';
    }
  }

  /// Latar belakang (±15 menit): cek posisi terkunci dan kirim notifikasi saat status berubah.
  static Future<void> backgroundCheck() async {
    final l = await all();
    final act = l.where((e) => e.active).toList();
    if (act.isEmpty) return;
    await _pp.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    var id = 3000, changed = false;
    for (final p in act) {
      try {
        final d = await fetchCandles(p.code, range: rangeFor(p.iv), interval: p.iv);
        evalPos(p, d);
        expire(p);
        if (p.status != p.notified) {
          p.notified = p.status;
          changed = true;
          if (p.auto) continue;
          await NotifLog.show(_pp, 
              id++,
              '📌 ${p.buy ? '🟢 BUY' : '🔴 SELL'} ${p.code} ${tfLabel(p.iv)} • ${p.status}',
              msg(p),
              const NotificationDetails(
                  android: AndroidNotificationDetails('positions', 'Posisi terkunci',
                      channelDescription: 'Status setup yang dikunci (terisi, TP, SL)',
                      importance: Importance.high,
                      priority: Priority.high)));
        }
      } catch (_) {}
    }
    if (changed) await save(l);
  }
}
