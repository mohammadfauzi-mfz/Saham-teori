import 'confirm.dart';
import 'notiflog.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'news.dart';
import 'signals.dart';
import 'position.dart';
import 'smc.dart';
import 'store.dart';
import 'zonealert.dart';

class _P {
  final int i;
  final double p;
  final bool high;
  _P(this.i, this.p, this.high);
}

/// Pivot fractal (k candle kiri-kanan), bergantian high/low.
List<_P> _pivots(List<Candle> d, int k) {
  final raw = <_P>[];
  for (var i = k; i < d.length - k; i++) {
    var h = true, l = true;
    for (var j = i - k; j <= i + k; j++) {
      if (j == i) continue;
      if (d[j].h >= d[i].h) h = false;
      if (d[j].l <= d[i].l) l = false;
    }
    if (h) raw.add(_P(i, d[i].h, true));
    if (l) raw.add(_P(i, d[i].l, false));
  }
  final out = <_P>[];
  for (final q in raw) {
    if (out.isNotEmpty && out.last.high == q.high) {
      if (q.high ? q.p > out.last.p : q.p < out.last.p) out[out.length - 1] = q;
    } else {
      out.add(q);
    }
  }
  return out;
}

/// Pola harmonic Butterfly (XABCD) menurut aturan: AB = retracement 0,786 dari XA; BC = 0,382–0,886 dari AB;
/// XD = extension 1,272–1,618 dari XA; CD = extension 1,618–2,618 dari BC. D melewati X. PRZ = area D.
class Butterfly {
  final bool bull;
  final double x, a, b, c;
  final double abR, bcR; // rasio aktual AB/XA dan BC/AB
  final double przLo, przHi;
  final bool converge; // selalu true: pola tanpa irisan XD∩CD ditolak
  final String state; // 'MENUJU PRZ', 'DI PRZ'
  final bool confirmed; // konfirmasi candle di PRZ
  final double entry, sl, tp1, tp2, rr;
  final int cIdx; // waktu (ms) candle C, bukan indeks
  Butterfly(this.bull, this.x, this.a, this.b, this.c, this.abR, this.bcR, this.przLo, this.przHi, this.converge, this.state,
      this.confirmed, this.entry, this.sl, this.tp1, this.tp2, this.rr, this.cIdx);

  /// RR minimum ke TP1: 1,2 untuk scalping, 1,5 untuk gaya lain.
  static double minRr() => Settings.style == 'scalp' ? 1.2 : 1.5;
  bool get rrOk => rr >= minRr();

  String get name => bull ? 'Bullish Butterfly' : 'Bearish Butterfly';
  bool get inPrz => state == 'DI PRZ';

  /// Kunci unik pola (agar notifikasi tidak berulang).
  String key(String code, String iv) => 'bf|$code|$iv|${bull ? 'B' : 'S'}|$cIdx';
}

/// [d] = candle untuk membentuk pola (TF zona/analisis), [ed] = candle TF entry untuk konfirmasi. Boleh sama.
Butterfly? detectButterfly(List<Candle> d, List<Candle> ed) {
  if (d.length < 60) return null;
  final pv = _pivots(d, 3);
  if (pv.length < 4) return null;
  final q = pv.sublist(pv.length - 4); // X, A, B, C terakhir yang sudah terkonfirmasi
  final bull = !q[0].high; // X swing low -> bullish
  if (q[1].high == q[0].high || q[2].high != q[0].high || q[3].high != q[1].high) return null;
  // ubah ke ruang bullish agar satu rumus berlaku untuk kedua arah
  double v(double p) => bull ? p : -p;
  final x = v(q[0].p), a = v(q[1].p), b = v(q[2].p), c = v(q[3].p);
  final xa = a - x;
  if (xa <= 0) return null;
  final abR = (a - b) / xa;
  if (abR < 0.736 || abR > 0.836) return null; // sekitar 78,6%
  final ab = a - b;
  final bcR = (c - b) / ab;
  if (bcR < 0.382 || bcR > 0.886) return null;
  if (d.length - 1 - q[3].i > 80) return null; // pola sudah terlalu lama
  // proyeksi D
  final xdLo = a - 1.618 * xa, xdHi = a - 1.272 * xa;
  final bc = c - b;
  final cdLo = c - 2.618 * bc, cdHi = c - 1.618 * bc;
  final lo0 = math.max(xdLo, cdLo), hi0 = math.min(xdHi, cdHi);
  // XD dan CD harus bertemu (konfluensi). Tanpa irisan = bukan Butterfly yang valid, bukan "XD saja".
  if (lo0 > hi0) return null;
  const converge = true;
  final lo = lo0, hi = hi0; // ruang bullish
  final last = d.last;
  final px = v(last.c);
  final atr = _atr(d);
  // pola batal: harga sudah menembus A (naik kembali) atau jauh melewati 1,618 XA
  if (v(last.c) > a) return null;
  if (px < xdLo - 0.5 * atr) return null;
  // harus sedang turun dari C ke arah PRZ
  if (px >= c) return null;
  // apakah harga menyentuh PRZ dalam 3 candle terakhir (ruang bullish: low' = -high untuk bearish)
  var touched = false;
  for (final k in d.sublist(d.length - 3)) {
    final lowV = bull ? k.l : -k.h; // titik terdalam candle di ruang bullish
    if (lowV <= hi) touched = true;
  }
  final state = touched ? 'DI PRZ' : 'MENUJU PRZ';
  // konfirmasi candle di TF entry
  var conf = false;
  if (touched && ed.length >= 4) {
    final e1 = ed[ed.length - 1], e0 = ed[ed.length - 2];
    final bodyBull = bull ? e1.c > e1.o : e1.c < e1.o; // candle searah pembalikan
    if (bodyBull) {
      final body = (e1.c - e1.o).abs();
      final rng = e1.h - e1.l;
      final wick = bull ? math.min(e1.o, e1.c) - e1.l : e1.h - math.max(e1.o, e1.c);
      final engulf = bull ? (e0.c < e0.o && e1.c >= e0.o && e1.o <= e0.c) : (e0.c > e0.o && e1.c <= e0.o && e1.o >= e0.c);
      final pin = rng > 0 && wick >= 2 * body && wick >= 0.5 * rng;
      final brk = bull ? e1.c > e0.h : e1.c < e0.l;
      var near = false;
      for (final k in ed.sublist(ed.length - 3)) {
        final lowV = bull ? k.l : -k.h;
        if (lowV <= hi) near = true;
      }
      conf = near && (engulf || pin || brk);
    }
  }
  final mid = (lo + hi) / 2;
  final entryV = conf ? v(ed.last.c) : mid;
  final slV = lo - 0.5 * atr; // sedikit di luar PRZ
  // TP standar harmonik: retracement 38,2% / 61,8% dari titik D aktual (ekstrem terdalam sejak C) ke C
  var dV = entryV;
  for (final k in d.sublist(q[3].i + 1)) {
    final lowV = bull ? k.l : -k.h;
    if (lowV < dV) dV = lowV;
  }
  final cdLeg = c - dV;
  final tp1V = dV + 0.382 * cdLeg;
  final tp2V = dV + 0.618 * cdLeg;
  final risk = entryV - slV;
  if (risk <= 0 || cdLeg <= 0) return null;
  final rr = (tp1V - entryV) / risk;
  double u(double p) => bull ? p : -p;
  final przA = u(lo), przB = u(hi);
  return Butterfly(bull, u(x), u(a), u(b), u(c), abR, bcR, math.min(przA, przB), math.max(przA, przB), converge, state, conf, u(entryV),
      u(slV), u(tp1V), u(tp2V), rr, d[q[3].i].t.millisecondsSinceEpoch); // kunci pola = waktu candle C (indeks bergeser saat data bergulir)
}

double _atr(List<Candle> d) {
  var s = 0.0;
  final n = math.min(14, d.length - 1);
  for (var i = d.length - n; i < d.length; i++) {
    s += math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));
  }
  return n == 0 ? 0 : s / n;
}

/// Notifikasi dan pencatatan Uji maju untuk Butterfly (otomatis, ikut pemeriksaan zona).
class Bfly {
  static final _np = FlutterLocalNotificationsPlugin();
  static Future<bool> on() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('bf_on') ?? true;
  }

  static Future<void> setOn(bool v) async => (await SharedPreferences.getInstance()).setBool('bf_on', v);

  /// Pola dari TF zona (bila metode itu dipilih) dengan konfirmasi dari TF entry.
  static Future<Butterfly?> find(String code, String iv0, List<Candle> ed) async {
    List<Candle>? zc;
    try {
      zc = await zoneCandles(code, iv0);
    } catch (_) {}
    if (zoneIvFor(iv0) != null && zc == null) return null;
    return detectButterfly(zc ?? ed, ed);
  }

  static Future<void> check(String code, String iv0, List<Candle> ed, {bool live = false}) async {
    try {
      final notifyOn = await on();
      if (await News.near(code) != null) return;
      if (live) {
        // indikator melayang hanya memeriksa instrumen di daftar sinyal atau watchlist (sama dengan notifikasi zona)
        var ok = false;
        try {
          ok = (await Signals.rules()).any((r) => r.code == code && r.iv == iv0) || (await Store.watch()).contains(code);
        } catch (_) {}
        if (!ok) return;
      }
      final b = await find(code, iv0, ed);
      if (b == null || !b.inPrz || !b.confirmed) return; // hanya saat di PRZ dan sudah ada konfirmasi
      if (!isForex(code) && !b.bull) return; // saham tidak bisa di-short oleh ritel (sama dengan SMC)
      if (b.rr < Butterfly.minRr()) return; // RR ke TP1 terlalu kecil: bukan setup sehat
      final dec = decFor(code);
      String f(double x) => x.toStringAsFixed(dec);
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final k = b.key(code, iv0);
      final now = DateTime.now().millisecondsSinceEpoch;
      // Uji maju: SATU catatan per pola. Entry (close konfirmasi) berubah tiap candle, jadi tanpa penanda ini pola yang sama
      // tercatat berulang dan menggelembungkan jumlah sampel.
      final logged = <String, dynamic>{};
      try {
        logged.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('bf_logged') ?? '{}') as Map));
      } catch (_) {}
      logged.removeWhere((kk, v) => v is! num || now - v > 7 * 24 * 3600 * 1000);
      if (!logged.containsKey(k)) {
        try {
          final u = SmcSetup(b.bull, 'BFLY', b.przLo, b.przHi, b.entry, b.sl, b.tp1, b.tp2, b.rr, true, 'Butterfly');
          await Positions.autoLog(code, iv0, u, null, ['bf_all', b.bull ? 'bf_bull' : 'bf_bear', if (zoneIvFor(iv0) != null) 'bf_htf']);
          logged[k] = now;
          await p.setString('bf_logged', jsonEncode(logged));
        } catch (_) {}
      }
      if (!notifyOn) return;
      final seen = <String, dynamic>{};
      try {
        seen.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('bf_seen') ?? '{}') as Map));
      } catch (_) {}
      seen.removeWhere((kk, v) => v is! num || now - v > 24 * 3600 * 1000);
      if (seen.containsKey(k)) return;
      if (Confirm.gate(b.bull, ed, ed.last.c) != null || await ltfGate(code, iv0, b.bull, ed.last.c, needMss: true) != null) return; // belum terkonfirmasi searah: coba lagi di pindai berikutnya
      seen[k] = now;
      await p.setString('bf_seen', jsonEncode(seen));
      try {
        await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      } catch (_) {}
      await NotifLog.show(_np, 
          20000 + (k.hashCode & 0xfff), // rentang id terpisah dari notifikasi zona (7000+)
          '🦋 BUTTERFLY ${b.bull ? '🟢 BUY' : '🔴 SELL'} $code ${tfLabel(iv0)}',
          'PRZ ${f(b.przLo)}–${f(b.przHi)} • Entry ${f(b.entry)} • SL ${f(b.sl)} • TP1 ${f(b.tp1)} • TP2 ${f(b.tp2)} • RR 1:${b.rr.toStringAsFixed(1)} • konfirmasi ✔',
          const NotificationDetails(
              android: AndroidNotificationDetails('butterfly', 'Pola Butterfly',
                  channelDescription: 'Pola harmonic Butterfly di PRZ dengan konfirmasi', importance: Importance.high, priority: Priority.high)));
    } catch (_) {}
  }
}
