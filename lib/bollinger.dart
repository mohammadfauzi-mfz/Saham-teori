import 'aodiv.dart';
import 'sesiwita.dart';
import 'confirm.dart';
import 'notiflog.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'news.dart';
import 'position.dart';
import 'signals.dart';
import 'smc.dart';
import 'store.dart';

/// Metode Bollinger Band (video "Rahasia Analisa Market dengan Bollinger Band").
/// Parameter di bawah mudah diubah; angka "datar" dan "mengembang" adalah definisi operasional kami (video tidak memberi angka).
const bbPeriod = 20; // BB = MA20 ± 2 standar deviasi
const bbK = 2.0;
const bbFlatMidAtr = 0.8; // datar: kemiringan MA20 dalam 10 candle <= 0,8 ATR
const bbFlatWidth = 0.9; // datar: lebar band <= 0,9 x rata-rata lebar 100 candle (pasar sedang menyempit/sideways)
const bbMinFlat = 10; // minimal candle datar berturut-turut sebelum breakout (Setup 2 & 3)
const bbExpand = 1.15; // mengembang: lebar band >= 1,15 x lebar 5 candle lalu dan masih melebar
const bbExpandPct = 15.0; // status MENGEMBANG: lebar close terakhir >= 15% di atas lebar terkecil 5 candle close sebelumnya, dan naik dari candle sebelumnya
const bbMaxRiskAtr = 4.0; // SL lebih jauh dari 4 ATR dianggap tidak layak

class BbData {
  final List<double> mid, up, lo, w; // w = lebar relatif (up-lo)/mid
  BbData(this.mid, this.up, this.lo, this.w);
}

BbData bbCalc(List<Candle> d) {
  final n = d.length;
  final mid = List<double>.filled(n, double.nan), up = List<double>.filled(n, double.nan);
  final lo = List<double>.filled(n, double.nan), w = List<double>.filled(n, double.nan);
  for (var i = bbPeriod - 1; i < n; i++) {
    var s = 0.0;
    for (var j = i - bbPeriod + 1; j <= i; j++) {
      s += d[j].c;
    }
    final m = s / bbPeriod;
    var v = 0.0;
    for (var j = i - bbPeriod + 1; j <= i; j++) {
      v += (d[j].c - m) * (d[j].c - m);
    }
    final sd = math.sqrt(v / bbPeriod);
    mid[i] = m;
    up[i] = m + bbK * sd;
    lo[i] = m - bbK * sd;
    w[i] = m == 0 ? double.nan : (up[i] - lo[i]) / m;
  }
  return BbData(mid, up, lo, w);
}

double _atrAt(List<Candle> d, int e) {
  var s = 0.0;
  var n = 0;
  for (var i = math.max(1, e - 13); i <= e; i++) {
    s += math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));
    n++;
  }
  return n == 0 ? 0 : s / n;
}

class BbSetup {
  final int kind; // 1 = pantulan sideways, 2 = breakout, 3 = pullback ke mid BB, 4 = divergence AO 3 titik + close melewati mid BB, 5 = divergence AO 2 titik + dua close di luar band, 6 = breakout range Asia (XAUUSD), 7 = sweep range Asia + CHoCH kecil (XAUUSD)
  final bool buy;
  final double entry, sl, tp, mid;
  final DateTime t; // waktu candle sinyal
  BbSetup(this.kind, this.buy, this.entry, this.sl, this.tp, this.mid, this.t);
  double get rr => (tp - entry).abs() / (entry - sl).abs();
  String get name => const {1: 'S1 Pantulan sideways', 2: 'S2 Breakout', 3: 'S3 Pullback mid BB', 4: 'S4 Div AO 3T + Mid BB', 5: 'S5 Div AO 2T + breakout', 6: 'S6 Breakout Asia', 7: 'S7 Sweep Asia + CHoCH'}[kind]!;
  String key(String code, String iv) => 'bb|$code|$iv|$kind|${buy ? 'B' : 'S'}|${t.millisecondsSinceEpoch}';
}

class BbResult {
  final String state; // DATAR (sideways) | MENGEMBANG | NETRAL
  final double widthRatio; // lebar sekarang / rata-rata 100 candle
  final int flatLen; // jumlah candle datar berturut-turut sampai sekarang
  final double mid, up, lo;
  final List<BbSetup> setups;
  final double rank; // persentil lebar sekarang di antara 100 candle terakhir (0-100)
  final double fromMin; // lebar candle close terakhir vs lebar terkecil 5 candle close sebelumnya (%)
  final bool above; // close terakhir di atas Mid BB (pemisah tren menurut modul)
  final String sesText; // konteks sesi WITA (XAUUSD), kosong untuk instrumen lain
  final bool asiaMid; // XAUUSD, sesi Asia, harga di tengah range Asia berjalan
  BbResult(this.state, this.widthRatio, this.flatLen, this.mid, this.up, this.lo, this.setups,
      {this.rank = 0, this.fromMin = 0, this.above = true, this.sesText = '', this.asiaMid = false});
  String get sideText => 'close ${above ? 'di atas' : 'di bawah'} Mid BB (konteks ${above ? 'bullish' : 'bearish'} relatif)';
  /// Ringkasan lebar: rasio ke rata-rata, persentil, dan arah (melebar/menyempit).
  String get widthText =>
      'lebar ${(widthRatio * 100).toStringAsFixed(0)}% rata-rata • persentil ${rank.toStringAsFixed(0)} • '
      '${fromMin >= 0 ? '+' : ''}${fromMin.toStringAsFixed(0)}% dari lebar terkecil 5 candle close';
}

bool _ok(double x) => !x.isNaN;

double _avgW(BbData b, int i) {
  var s = 0.0;
  for (var j = i - 99; j <= i; j++) {
    s += b.w[j];
  }
  return s / 100;
}

/// BB datar (sideways) pada candle i.
bool _flat(BbData b, int i, double atr) {
  if (i < bbPeriod + 99 || !_ok(b.w[i]) || !_ok(b.w[i - 5]) || !_ok(b.mid[i - 10])) return false;
  return b.w[i] <= bbFlatWidth * _avgW(b, i) &&
      (b.mid[i] - b.mid[i - 10]).abs() <= bbFlatMidAtr * atr &&
      b.w[i] <= 1.1 * b.w[i - 5];
}

/// BB mengembang pada candle i: jarak top-low melebar.
bool _expand(BbData b, int i) {
  if (i < bbPeriod + 5 || !_ok(b.w[i]) || !_ok(b.w[i - 5])) return false;
  return b.w[i] >= bbExpand * b.w[i - 5] && b.w[i] > b.w[i - 1];
}

int _flatRun(BbData b, int e, double atr) {
  var c = 0;
  for (var i = e; i >= bbPeriod + 99 && c < 80; i--) {
    if (!_flat(b, i, atr)) break;
    c++;
  }
  return c;
}

/// Deteksi tiga setup Bollinger pada candle yang SUDAH close (candle terakhir dianggap masih berjalan).
BbResult? detectBb(List<Candle> d0, {bool gold = false}) {
  if (d0.length < 150) return null;
  final d = d0.length > 400 ? d0.sublist(d0.length - 400) : d0;
  final n = d.length;
  final b = bbCalc(d);
  final atr = _atrAt(d, n - 1);
  if (atr <= 0 || !_ok(b.mid[n - 1])) return null;
  final last = d[n - 1];
  final flatNow = _flat(b, n - 1, atr);
  final cl = n - 2; // candle close terakhir (candle n-1 dianggap masih berjalan)
  final fromMin = _fromMin(b, cl);
  final expNow = fromMin >= bbExpandPct && _ok(b.w[cl - 1]) && b.w[cl] > b.w[cl - 1];
  final run = flatNow ? _flatRun(b, n - 1, atr) : 0;
  final out = <BbSetup>[];
  final ao = aoCalc(d);
  final spMin = n > 1 ? d[n - 1].t.difference(d[n - 2].t).inMinutes : 0;
  final intra = spMin >= 5 && spMin <= 60; // setup sesi hanya untuk TF intraday M5-H1
  final ses = gold ? witaSes(last.t) : null;
  final asia = gold ? asiaRangeOf(d) : null;
  final asiaMid = ses != null && ses.idx == 0 && asia != null && !asia.done && asia.inMiddle(last.c);

  for (final buy in [true, false]) {
    bool outside(int i) => buy ? d[i].c > b.up[i] : d[i].c < b.lo[i];
    // Setup 2 (breakout): dua candle close di luar band setelah sideways, band mengembang. Mengembalikan data pola di indeks k.
    BbSetup? s2At(int k) {
      if (k < bbPeriod + 110) return null;
      if (!(outside(k) && outside(k - 1) && !outside(k - 2))) return null;
      if (!_expand(b, k)) return null;
      final fl = _flatRun(b, k - 2, atr);
      if (fl < bbMinFlat) return null;
      final entry = d[k].c;
      final sl = buy ? b.lo[k] - 0.1 * atr : b.up[k] + 0.1 * atr; // panduan: SL dekat band berlawanan
      final risk = (entry - sl).abs();
      if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) return null;
      return BbSetup(2, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[k], d[k].t);
    }

    // Momentum untuk Setup 3 (tren): dua close berturut-turut di luar band saat band mengembang, tanpa syarat konsolidasi datar.
    bool momAt(int k) => k >= bbPeriod + 5 && outside(k) && outside(k - 1) && !outside(k - 2) && _expand(b, k);

    bool fresh(BbSetup s) {
      final risk = (s.entry - s.sl).abs();
      if (buy ? (last.c <= s.sl || last.c >= s.tp) : (last.c >= s.sl || last.c <= s.tp)) return false; // sudah kena SL/TP
      return (last.c - s.entry).abs() <= 0.5 * risk; // harga belum lari jauh dari entry
    }

    // Setup 1: pantulan di sideways (hanya satu candle yang keluar/menyentuh band, lalu kembali ke tengah)
    for (final k in [n - 2, n - 3]) {
      if (!_flat(b, k, atr) || !_ok(b.lo[k - 1])) continue;
      final touch = buy ? d[k].l <= b.lo[k] : d[k].h >= b.up[k];
      final prevOut = buy ? d[k - 1].c < b.lo[k - 1] : d[k - 1].c > b.up[k - 1];
      if (!touch || prevOut) continue;
      var bad = false; // setelah sinyal tidak boleh ada close kedua di luar band
      for (var j = k + 1; j <= n - 2; j++) {
        if (buy ? d[j].c < b.lo[j] : d[j].c > b.up[j]) bad = true;
      }
      if (bad) continue;
      final entry = last.c;
      final mid = b.mid[n - 1];
      final dist = buy ? mid - entry : entry - mid;
      if (dist < 0.5 * atr) continue; // target terlalu dekat (kalah oleh spread)
      out.add(BbSetup(1, buy, entry, buy ? entry - dist : entry + dist, mid, mid, d[k].t));
      break;
    }
    // Setup 2: entry di close candle kedua
    for (final k in [n - 2, n - 3]) {
      final s = s2At(k);
      if (s != null && fresh(s)) {
        out.add(s);
        break;
      }
    }
    // Setup 3: breakout (dalam 45 candle terakhir) lalu harga kembali menyentuh mid BB dan bertahan
    BbSetup? s3;
    for (var bi = n - 4; bi >= n - 45 && s3 == null; bi--) {
      if (!momAt(bi)) continue;
      for (final j in [n - 2, n - 3]) {
        if (j <= bi) continue;
        final touch = buy ? (d[j].l <= b.mid[j] && d[j].c >= b.mid[j]) : (d[j].h >= b.mid[j] && d[j].c <= b.mid[j]);
        if (!touch) continue;
        var held = true; // sebelum pullback harga tidak boleh kehilangan mid BB
        for (var x = bi; x < j; x++) {
          if (buy ? d[x].c <= b.mid[x] : d[x].c >= b.mid[x]) held = false;
        }
        if (!held) continue;
        var ext = buy ? double.infinity : -double.infinity;
        for (var x = bi - 1; x <= j; x++) {
          ext = buy ? math.min(ext, d[x].l) : math.max(ext, d[x].h);
        }
        final entry = d[j].c;
        var sl = buy ? ext - 0.1 * atr : ext + 0.1 * atr;
        var risk = (entry - sl).abs();
        if (risk > bbMaxRiskAtr * atr) {
          // alternatif dari video: di luar band
          sl = buy ? b.lo[j] - 0.1 * atr : b.up[j] + 0.1 * atr;
          risk = (entry - sl).abs();
        }
        if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) continue;
        final s = BbSetup(3, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[j], d[j].t);
        if (fresh(s)) {
          s3 = s;
          break;
        }
      }
    }
    if (s3 != null) out.add(s3);
    // Setup 4 (modul): divergence AO 3 titik, lalu candle close melewati Mid BB (cross). SL di luar swing terakhir, RR 1:1.
    for (final k in [n - 2, n - 3]) {
      if (k < 40 || !_ok(b.mid[k]) || !_ok(b.mid[k - 1])) continue;
      final cross = buy ? (d[k].c > b.mid[k] && d[k - 1].c <= b.mid[k - 1]) : (d[k].c < b.mid[k] && d[k - 1].c >= b.mid[k - 1]);
      if (!cross) continue;
      final dv = aoDivergence(d, buy, 3, end: k, ao: ao);
      if (dv == null) continue;
      final entry = d[k].c;
      final sl = buy ? dv.price.last - 0.1 * atr : dv.price.last + 0.1 * atr;
      final risk = (entry - sl).abs();
      if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) continue;
      final s = BbSetup(4, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[k], d[k].t);
      if (fresh(s)) {
        out.add(s);
        break;
      }
    }
    // Setup 5 (modul): divergence AO 2 titik terbentuk SEBELUM dua candle close di luar band yang mengembang searah. SL dekat band berlawanan seperti S2.
    for (final k in [n - 2, n - 3]) {
      if (!momAt(k)) continue;
      final dv = aoDivergence(d, buy, 2, end: k - 2, ao: ao);
      if (dv == null) continue;
      final entry = d[k].c;
      final sl = buy ? b.lo[k] - 0.1 * atr : b.up[k] + 0.1 * atr;
      final risk = (entry - sl).abs();
      if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) continue;
      final s = BbSetup(5, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[k], d[k].t);
      if (fresh(s)) {
        out.add(s);
        break;
      }
    }
    // Setup 6 (modul sesi, XAUUSD): close TF intraday menembus Asian High/Low setelah Asia selesai, band mengembang, Mid BB miring searah.
    // Setup 7: sweep (wick menembus, close kembali ke dalam range) lalu close menembus ekstrem candle sweep (CHoCH kecil). RR 1:1.
    if (asia != null && asia.done && intra) {
      final lvl = buy ? asia.hi : asia.lo;
      for (final k in [n - 2, n - 3]) {
        if (k < asia.after || k < bbPeriod + 5 || !_ok(b.mid[k - 3])) continue;
        final brk = buy ? (d[k].c > lvl && d[k - 1].c <= lvl) : (d[k].c < lvl && d[k - 1].c >= lvl);
        if (!brk || !_expand(b, k) || (buy ? b.mid[k] <= b.mid[k - 3] : b.mid[k] >= b.mid[k - 3])) continue;
        final entry = d[k].c;
        final ref = buy ? math.min(lvl, b.mid[k]) : math.max(lvl, b.mid[k]);
        final sl = buy ? ref - 0.1 * atr : ref + 0.1 * atr;
        final risk = (entry - sl).abs();
        if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) continue;
        final s = BbSetup(6, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[k], d[k].t);
        if (fresh(s)) {
          out.add(s);
          break;
        }
      }
      for (final k in [n - 2, n - 3]) {
        var done = false;
        for (var j = k - 1; j >= k - 6 && j >= asia.after && !done; j--) {
          final swept = buy ? (d[j].l < asia.lo && d[j].c >= asia.lo) : (d[j].h > asia.hi && d[j].c <= asia.hi);
          if (!swept) continue;
          if (buy ? d[k].c <= d[j].h : d[k].c >= d[j].l) continue;
          var ext = buy ? d[j].l : d[j].h;
          for (var q = j; q <= k; q++) {
            ext = buy ? math.min(ext, d[q].l) : math.max(ext, d[q].h);
          }
          final entry = d[k].c;
          final sl = buy ? ext - 0.1 * atr : ext + 0.1 * atr;
          final risk = (entry - sl).abs();
          if ((buy ? entry <= sl : entry >= sl) || risk > bbMaxRiskAtr * atr || risk < 0.3 * atr) continue;
          final s = BbSetup(7, buy, entry, sl, buy ? entry + risk : entry - risk, b.mid[k], d[k].t);
          if (fresh(s)) {
            out.add(s);
            done = true;
          }
        }
        if (done) break;
      }
    }
  }
  final aw = _avgW(b, cl);
  return BbResult(flatNow ? 'DATAR (sideways)' : (expNow ? 'MENGEMBANG (trending)' : 'NETRAL'), aw > 0 ? b.w[cl] / aw : 0, run, b.mid[cl],
      b.up[cl], b.lo[cl], out,
      rank: _rank(b, cl), fromMin: fromMin, above: d[cl].c >= b.mid[cl], sesText: ses == null ? '' : '${ses.label}: ${ses.hint}', asiaMid: asiaMid);
}

double _rank(BbData b, int i) {
  var c = 0;
  for (var j = i - 99; j <= i; j++) {
    if (b.w[j] < b.w[i]) c++;
  }
  return c * 100.0 / 100;
}

/// Lebar di candle i vs lebar terkecil dari 5 candle sebelumnya (%): + = sudah membuka dari titik tersempit.
double _fromMin(BbData b, int i) {
  var m = double.infinity;
  for (var j = i - 5; j < i; j++) {
    if (_ok(b.w[j]) && b.w[j] < m) m = b.w[j];
  }
  return (m.isFinite && m > 0 && _ok(b.w[i])) ? (b.w[i] / m - 1) * 100 : 0;
}

/// Notifikasi dan pencatatan Uji maju untuk setup Bollinger.
class Bband {
  static final _np = FlutterLocalNotificationsPlugin();
  static Future<bool> on() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('bb_on') ?? true;
  }

  static Future<void> setOn(bool v) async => (await SharedPreferences.getInstance()).setBool('bb_on', v);

  static Future<void> check(String code, String iv0, List<Candle> d, {bool live = false}) async {
    try {
      final notifyOn = await on();
      if (await News.near(code) != null) return;
      if (live) {
        var ok = false;
        try {
          ok = (await Signals.rules()).any((r) => r.code == code && r.iv == iv0) || (await Store.watch()).contains(code);
        } catch (_) {}
        if (!ok) return;
      }
      final r = detectBb(d, gold: code.startsWith('XAU'));
      if (r == null || r.setups.isEmpty) return;
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final now = DateTime.now().millisecondsSinceEpoch;
      final logged = <String, dynamic>{}, seen = <String, dynamic>{};
      try {
        logged.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('bb_logged') ?? '{}') as Map));
        seen.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('bb_seen') ?? '{}') as Map));
      } catch (_) {}
      logged.removeWhere((k, v) => v is! num || now - v > 7 * 24 * 3600 * 1000);
      seen.removeWhere((k, v) => v is! num || now - v > 24 * 3600 * 1000);
      final dec = decFor(code);
      String f(double x) => x.toStringAsFixed(dec);
      var dirty = false, init = false;
      for (final s in r.setups) {
        if (!isForex(code) && !s.buy) continue; // saham tidak bisa di-short
        final k = s.key(code, iv0);
        if (!logged.containsKey(k)) {
          try {
            final a = _atrAt(d, d.length - 1) * 0.05;
            final u = SmcSetup(s.buy, 'BB', s.entry - a, s.entry + a, s.entry, s.sl, s.tp, s.tp, 1.0, true, 'Bollinger ${s.name}');
            await Positions.autoLog(code, iv0, u, null, ['bb_all', 'bb_s${s.kind}', s.buy ? 'bb_buy' : 'bb_sell', if (code.startsWith('XAU')) witaSes(s.t).tag]);
            logged[k] = now;
            dirty = true;
          } catch (_) {}
        }
        if (!notifyOn || seen.containsKey(k)) continue;
        if (Confirm.gate(s.buy, closedOnly(d, iv0, code), d.last.c) != null || await ltfGate(code, iv0, s.buy, d.last.c, needMss: true) != null) continue; // belum terkonfirmasi searah
        final anti = await htfAgainst(code, iv0, s.buy) == true;
        seen[k] = now;
        dirty = true;
        if (!init) {
          init = true;
          try {
            await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
          } catch (_) {}
        }
        await NotifLog.show(_np, 
            30000 + (k.hashCode & 0xfff),
            '📈 BOLLINGER ${s.name} ${s.buy ? '🟢 BUY' : '🔴 SELL'} $code ${tfLabel(iv0)}',
            'Entry ${f(s.entry)} • SL ${f(s.sl)} • TP ${f(s.tp)} • RR 1:1${r.asiaMid ? ' • ⚠ tengah range Asia' : ''}${anti ? ' • ⚠ lawan TF besar' : ''}',
            const NotificationDetails(
                android: AndroidNotificationDetails('bollinger', 'Setup Bollinger Band',
                    channelDescription: 'Setup Bollinger Band: pantulan sideways, breakout, pullback ke mid BB',
                    importance: Importance.high,
                    priority: Priority.high)));
      }
      if (dirty) {
        await p.setString('bb_logged', jsonEncode(logged));
        await p.setString('bb_seen', jsonEncode(seen));
      }
    } catch (_) {}
  }
}
