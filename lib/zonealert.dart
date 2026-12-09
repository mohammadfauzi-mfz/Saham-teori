import 'confirm.dart';
import 'notiflog.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'signals.dart';
import 'news.dart';
import 'near.dart';
import 'data.dart';
import 'indicators.dart';
import 'smc.dart';
import 'store.dart';
import 'mtf.dart';
import 'theories.dart';
import 'position.dart';
import 'zonectx.dart';

/// Zona beli/jual dari kartu "Rekomendasi & zona" (konfluensi MA, Bollinger, Fibonacci, swing).
class ZoneInfo {
  final bool buy;
  final double lo, hi, ideal, stop, t1, t2, price;
  final bool touched;
  final double dist; // jarak harga ke zona (0 bila di dalam/tersentuh)
  final int score, total; // teori yang mendukung arah ini
  ZoneInfo(this.buy, this.lo, this.hi, this.ideal, this.stop, this.t1, this.t2, this.price, this.touched, this.dist, this.score, this.total);

  /// Kondisi rekomendasi: Kuat (≥60% teori), Netral (≥35%), Lemah.
  String get label => total == 0 ? '-' : const ['Lemah', 'Netral', 'Netral+', 'Netral++', 'Kuat'][ZoneAlert.stepOf(this)];
}

/// Rencana dari Rekomendasi & zona sebagai setup yang bisa dikunci (entry = titik ideal; menunggu harga mencapainya).
SmcSetup recoSetup(bool buy, double lo, double hi, double ideal, double stop, double t1, double t2) {
  final risk = (ideal - stop).abs();
  final rr = risk <= 0 ? 0.0 : (t1 - ideal).abs() / risk;
  return SmcSetup(buy, 'REKO', lo, hi, ideal, stop, t1, t2, rr, false, 'Dari Rekomendasi & zona (entry di titik ideal)');
}

SmcSetup zoneSetup(ZoneInfo z) => recoSetup(z.buy, z.lo, z.hi, z.ideal, z.stop, z.t1, z.t2);

final _zc = <String, List<Object>>{}; // cache: kunci → [waktu, daftar]
final _np = FlutterLocalNotificationsPlugin();

class ZoneAlert {
  static Future<bool> on() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('zn_on') ?? false;
  }

  /// Tingkat zona 0-4 dari dukungan teori (skor ÷ total): <35% Lemah, ≥35% Netral, ≥43% Netral+, ≥52% Netral++, ≥60% Kuat.
  /// Ambang 43% dan 52% membagi rata rentang Netral-Kuat; semua ambang angka sendiri, belum teruji.
  static int stepOf(ZoneInfo z) {
    final r = z.total == 0 ? 0.0 : z.score / z.total;
    return r >= 0.6 ? 4 : (r >= 0.52 ? 3 : (r >= 0.43 ? 2 : (r >= 0.35 ? 1 : 0)));
  }

  /// Level minimal notifikasi zona: 0 Semua, 1 Netral, 2 Netral+, 3 Netral++, 4 Kuat. Kunci lama 'zn_lv' (0 semua, 1 Netral+, 2 Kuat) dipetakan 0/1/4.
  static Future<int> minLevel() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final v = p.getInt('zn_lv2');
    if (v != null) return v.clamp(0, 4);
    final old = p.getInt('zn_lv') ?? 0;
    return old == 2 ? 4 : old;
  }

  static Future<void> setMinLevel(int v) async => (await SharedPreferences.getInstance()).setInt('zn_lv2', v);

  static int levelOf(ZoneInfo z) {
    final r = z.total == 0 ? 0.0 : z.score / z.total;
    return r >= 0.6 ? 2 : (r >= 0.35 ? 1 : 0);
  }

  /// Notifikasi percobaan untuk memastikan izin dan saluran notifikasi bekerja.
  static Future<bool> test() async {
    try {
      await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await NotifLog.show(_np, 
          7999,
          'Tes: harga menyentuh ZONA BELI',
          'Jika notifikasi ini muncul, saluran zona beli/jual bekerja. Notifikasi asli hanya muncul saat harga benar-benar di zona.',
          const NotificationDetails(
              android: AndroidNotificationDetails('zone_touch', 'Zona beli/jual tersentuh',
                  channelDescription: 'Harga menyentuh zona beli/jual dari Rekomendasi & zona',
                  importance: Importance.high,
                  priority: Priority.high)));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setOn(bool v) async => (await SharedPreferences.getInstance()).setBool('zn_on', v);

  /// Zona beli (semua instrumen) dan zona jual (forex). "Tersentuh" bila candle terbaru (±30 menit terakhir) beririsan dengan zona.
  /// Jumlah candle terakhir yang dihitung untuk "menyentuh": kira-kira 30 menit terakhir (min. 1 candle),
  /// jadi di timeframe besar hanya candle berjalan, bukan sentuhan berhari-hari lalu.
  static int _win(String iv) {
    const mins = {'1m': 1, '5m': 5, '15m': 15, '30m': 30, '60m': 60, '4h': 240, '1d': 1440, '1wk': 10080};
    final m = mins[iv] ?? 15;
    return (30 / m).ceil().clamp(1, 30).toInt();
  }

  /// [recent]: candle TF analisis TERMASUK yang masih berjalan; dipakai hanya untuk harga live dan sentuhan zona
  /// (30 menit terakhir). Level zona/SL/TP tetap dari [d] (candle close).
  static List<ZoneInfo> zones(String code, List<Candle> d, [String iv = '15m', List<Candle>? recent]) {
    if (d.length < 60) return [];
    final rc = recent != null && recent.isNotEmpty ? recent : null;
    final key = '$code|$iv|${d.length}|${d.last.t.millisecondsSinceEpoch}|${rc?.last.c}|${rc?.last.h}|${rc?.last.l}';
    final c = _zc[key];
    if (c != null && DateTime.now().difference(c[0] as DateTime).inSeconds < 60) return c[1] as List<ZoneInfo>;
    final out = <ZoneInfo>[];
    final keepSw = swingOverride;
    try {
      final fx = isForex(code);
      final ind = Indicators(d);
      // sama dengan kartu Rekomendasi & zona: target (swing low/high) bergantung pada swing otomatis
      swingOverride = (fx || isIntraday(iv)) ? autoSwing(d) : 0;
      final sg = analyze(d, ind, Fund(), forex: fx);
      final px = rc != null ? rc.last.c : d.last.c;
      var lo3 = rc != null ? rc.last.l : d.last.l, hi3 = rc != null ? rc.last.h : d.last.h;
      if (rc != null) {
        final t0 = rc.last.t.subtract(const Duration(minutes: 30));
        for (var i = rc.length - 1; i >= 0 && !rc[i].t.isBefore(t0); i--) {
          if (rc[i].l < lo3) lo3 = rc[i].l;
          if (rc[i].h > hi3) hi3 = rc[i].h;
        }
      } else {
        for (var i = d.length - _win(iv); i < d.length; i++) {
          if (i < 0) continue;
          if (d[i].l < lo3) lo3 = d[i].l;
          if (d[i].h > hi3) hi3 = d[i].h;
        }
      }
      void add(bool buy, Reco r) {
        // buyHigh/buyLow pada Reco terpotong oleh harga; pulihkan batas penuh zona dari titik ideal
        final lo = buy ? r.buyLow : 2 * r.ideal - r.buyHigh;
        final hi = buy ? 2 * r.ideal - r.buyLow : r.buyHigh;
        final touched = lo3 <= hi && hi3 >= lo;
        final dist = touched ? 0.0 : (px > hi ? px - hi : lo - px);
        out.add(ZoneInfo(buy, lo, hi, r.ideal, r.stop, r.t1, r.t2, px, touched, dist, r.score, r.total));
      }
      add(true, recommend(d, ind, sg));
      if (fx) add(false, recommendShort(d, ind, sg));
    } catch (_) {
    } finally {
      swingOverride = keepSw;
    }
    _zc[key] = [DateTime.now(), out];
    return out;
  }

  /// Ringkasan kondisi rekomendasi, mis. "Beli: Lemah 6/17 • Jual: Kuat 14/17" (saham: beli saja).
  static String condText(String code, List<Candle> d, [String iv = '15m', List<Candle>? recent]) {
    final z = zones(code, d, iv, recent);
    if (z.isEmpty) return '';
    return z.map((x) => '${x.buy ? 'Beli' : 'Jual'}: ${x.label} ${x.score}/${x.total}').join(' • ');
  }

  /// Zona terdekat dengan harga untuk ditampilkan di widget.
  static String widgetText(String code, List<Candle> d, [String iv = '15m', List<Candle>? recent]) {
    final z = zones(code, d, iv, recent);
    if (z.isEmpty) return '';
    z.sort((a, b) => a.dist.compareTo(b.dist));
    final x = z.first;
    final dec = decFor(code);
    String f(double v) => v.toStringAsFixed(dec == 0 ? 0 : (dec > 2 ? 2 : dec));
    final s = 'Zona ${x.buy ? 'beli' : 'jual'} ${f(x.lo)}–${f(x.hi)}';
    return x.touched ? '$s ✓ tersentuh' : '$s (${x.buy ? 'turun' : 'naik'} ${f(x.dist)})';
  }

  /// Beri notifikasi bila harga menyentuh zona (sekali per 3 jam per zona). [live] = dari jendela melayang (disertai getar).
  static Future<void> check(String code, String iv0, List<Candle> d0, {bool live = false, List<Candle>? recent}) async {
    final notifyOn = await on(); // pencatatan Uji maju tetap jalan walau notifikasi zona dimatikan
    if (await News.near(code) != null) return; // ±30 mnt sebelum / 15 mnt sesudah berita besar: tahan notifikasi zona
    if (live) {
      // Indikator melayang hanya memberi notifikasi zona untuk instrumen di daftar sinyal atau watchlist.
      var ok = false;
      try {
        ok = (await Signals.rules()).any((r) => r.code == code && r.iv == iv0) || (await Store.watch()).contains(code);
      } catch (_) {}
      if (!ok) return;
    }
    // metode zona: dari TF zona gaya trading (bila dipilih), bukan TF analisis
    var iv = iv0;
    var d = d0;
    if (zoneIvFor(iv0) != null) {
      List<Candle>? zc;
      try {
        zc = await zoneCandles(code, iv0);
      } catch (_) {}
      if (zc == null) return;
      d = zc;
      iv = zoneIvFor(iv0)!;
    }
    final lv = await minLevel();
    final lim = await NearGate.lim();
    var atr = 0.0;
    try {
      final a = Indicators(d).atr;
      atr = a.isEmpty || a.last.isNaN ? 0 : a.last;
    } catch (_) {}
    final cand = zones(code, d, iv, recent ?? d0).where((z) => z.touched || (lim > 0 && atr > 0 && z.dist <= lim * atr)).toList();
    if (cand.isEmpty) return;
    // konteks tiap zona: searah TF besar, konfirmasi TF kecil, bertumpuk SMC, segar, gugur
    final cx = <ZoneInfo, ZoneCtx>{};
    for (final z in cand) {
      try {
        cx[z] = await zoneContext(code, iv0, z, d, d0);
      } catch (_) {}
    }
    // Uji maju: catat zona yang benar-benar tersentuh (Netral ke atas, belum gugur)
    for (final z in cand) {
      final c = cx[z];
      if (c == null || c.dead || !z.touched || levelOf(z) < 1) continue;
      try {
        await Positions.autoLog(code, iv0, zoneSetup(z), null, c.feats(z, iv != iv0), true);
      } catch (_) {}
    }
    if (!notifyOn) return;
    // zona gugur tidak diberitahukan; zona melawan TF besar diturunkan satu level
    final zs0 = cand.where((z) {
      final c = cx[z];
      if (c != null && c.dead) return false;
      final eff = stepOf(z) - (c?.htfOk == false ? 2 : 0); // melawan TF besar: turun dua tingkat (dulu satu dari tiga)
      if (eff < lv) return false;
      // konfirmasi searah: tahan bila momentum kuat melawan arah zona; zona yang sudah tersentuh juga butuh candle close searah
      final lp = (recent != null && recent.isNotEmpty) ? recent.last.c : d0.last.c;
      if (!z.touched) return true; // zona "mendekati" = pra-peringatan, tanpa gerbang momentum
      if (!NearGate.near(lp, z.lo, z.hi, atr, lim)) return false; // sudah tersentuh tetapi harga kini lari jauh dari zona: entry tak relevan
      return Confirm.gate(z.buy, d0, lp) == null;
    }).toList();
    // konfirmasi dari candle terbaru di TF yang lebih kecil
    final zs = <ZoneInfo>[];
    for (final z in zs0) {
      final lp = (recent != null && recent.isNotEmpty) ? recent.last.c : d0.last.c;
      if (!z.touched || await ltfGate(code, iv0, z.buy, lp, needMss: true) == null) zs.add(z);
    }
    if (zs.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final seen = <String, dynamic>{};
    try {
      seen.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('zn_seen') ?? '{}') as Map));
    } catch (_) {}
    final now = DateTime.now().millisecondsSinceEpoch;
    seen.removeWhere((k, v) => v is! num || now - v > 3 * 3600 * 1000);
    var fired = false;
    for (final z in zs) {
      final c = cx[z];
      final confOk = z.touched && c?.conf == true; // TERKONFIRMASI hanya untuk zona yang sedang tersentuh (bukan sisa konfirmasi kunjungan lama)
      final k = '$code|$iv|${z.buy ? 'B' : 'S'}${confOk ? '|C' : ''}'; // konfirmasi baru memicu notifikasi kedua
      if (seen.containsKey(k)) continue;
      final lpNow = (recent != null && recent.isNotEmpty) ? recent.last.c : d0.last.c;
      final dec = decFor(code);
      String f(double v) => v.toStringAsFixed(dec);
      try {
        await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
        await NotifLog.show(_np, 
            7000 + (k.hashCode & 0xfff),
            '${z.touched ? '📍' : '⏳'} ZONA ${z.buy ? 'BELI' : 'JUAL'} ${z.label.toUpperCase()} ${z.buy ? '🟢' : '🔴'} $code ${tfLabel(iv)}${confOk ? ' • TERKONFIRMASI' : (z.touched ? '' : ' • mendekati, belum entry')}',
            !z.touched
                ? '${f(z.lo)}–${f(z.hi)} • ${z.score}/${z.total} • tunggu konfirmasi ${tfLabel(ltfFor(iv0) ?? iv0)}${c?.htfOk == false ? ' • ⚠ lawan TF besar' : ''}'
                : '${f(z.lo)}–${f(z.hi)} • Entry ${f(z.ideal)} • SL ${f(z.stop)} • TP ${f(z.t1)} • ${z.score}/${z.total}${z.touched ? ' • kini ${f(lpNow)}' : ''}${c?.htfOk == false ? ' • ⚠ lawan TF besar' : ''}',
            const NotificationDetails(
                android: AndroidNotificationDetails('zone_touch', 'Zona beli/jual tersentuh',
                    channelDescription: 'Harga menyentuh zona beli/jual dari Rekomendasi & zona',
                    importance: Importance.high,
                    priority: Priority.high)));
        seen[k] = now; // dianggap terkirim hanya bila pemanggilan berhasil (gagal = dicoba lagi di pindai berikutnya)
        fired = true;
      } catch (_) {}
    }
    if (fired && live) {
      try {
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }
    try {
      await p.setString('zn_seen', jsonEncode(seen));
    } catch (_) {}
  }
}
