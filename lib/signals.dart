import 'confirm.dart';
import 'notiflog.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'decision.dart';
import 'deriv.dart';
import 'session.dart';
import 'indicators.dart';
import 'mtf.dart';
import 'near.dart';
import 'journal.dart';
import 'smc.dart';
import 'store.dart';
import 'theories.dart';

/// Aturan notifikasi sinyal: kode saham/forex/Deriv + timeframe (+ opsi pemicu setup SMC).
class SigRule {
  final String code, iv;
  final bool smc;
  SigRule(this.code, this.iv, this.smc);
  String get key => '$code|$iv';
  Map<String, dynamic> toJson() => {'code': code, 'iv': iv, 'smc': smc};
  factory SigRule.fromJson(Map<String, dynamic> j) =>
      SigRule(j['code'] as String, j['iv'] as String, (j['smc'] as bool?) ?? false);
}

class SigResult {
  final String verdict; // BUY | SELL | NETRAL
  final int bull, total;
  final double price;
  final String smcKey, smcText;
  final String buyPlan, sellPlan; // 'Entry … • SL … • TP1 …' dari rekomendasi
  final double atr, buyIdeal, sellIdeal; // untuk menilai kedekatan harga ke entry
  final int bearN; // jumlah teori yang aktif bearish (forex)
  final String? vGate; // alasan konfirmasi searah GAGAL untuk arah verdict indikator (null = lolos / bukan BUY-SELL)
  SigResult(this.verdict, this.bull, this.total, this.price, this.smcKey, this.smcText,
      {this.buyPlan = '', this.sellPlan = '', this.atr = 0, this.buyIdeal = 0, this.sellIdeal = 0, this.bearN = 0, this.vGate});
}

/// Hitung sinyal terkini untuk satu kode & timeframe (BUY jika >=60% teori hijau, SELL jika >=60% teori bearish aktif).
Future<SigResult> evalSignal(String code, String iv, {bool smc = false}) async {
  final all = await fetchCandles(code, range: rangeFor(iv), interval: iv);
  final d = closedOnly(all, iv, code); // analisis dari candle close; harga live hanya untuk kedekatan/zona
  final live = all.last.c;
  if (d.length < 60) throw Exception('Data $code terlalu sedikit');
  final fx = isForex(code);
  priceDec = decFor(code);
  swingOverride = (fx || isIntraday(iv)) ? autoSwing(d) : 0;
  final ind = Indicators(d);
  final s = analyze(d, ind, Fund(), forex: fx);
  var buyPlan = '', sellPlan = '';
  var bIdeal = 0.0, sIdeal = 0.0;
  var planAtr = ind.atr.isEmpty || ind.atr.last.isNaN ? 0.0 : ind.atr.last;
  try {
    // metode zona "TF zona gaya": rencana entry dihitung dari TF zona (sama dengan kartu), bukan TF analisis.
    // Bila TF zona gagal diambil, rencana dikosongkan (tidak dicampur dengan TF lain).
    var zd = d;
    var zi = ind;
    var zs = s;
    if (zoneIvFor(iv) != null) {
      final zc = await zoneCandles(code, iv);
      if (zc == null) throw Exception('zona TF besar belum terambil');
      zd = zc;
      zi = Indicators(zd);
      swingOverride = (fx || isIntraday(iv)) ? autoSwing(zd) : 0;
      zs = analyze(zd, zi, Fund(), forex: fx);
      planAtr = zi.atr.isEmpty || zi.atr.last.isNaN ? planAtr : zi.atr.last;
    }
    final lr = recommend(zd, zi, zs);
    bIdeal = lr.ideal;
    buyPlan = 'Entry ${f0(lr.ideal)} • SL ${f0(lr.stop)} • TP1 ${f0(lr.t1)}';
    if (fx) {
      final sr = recommendShort(zd, zi, zs);
      sIdeal = sr.ideal;
      sellPlan = 'Entry ${f0(sr.ideal)} • SL ${f0(sr.stop)} • TP1 ${f0(sr.t1)}';
    }
  } catch (_) {}
  swingOverride = 0;
  final bull = s.where((e) => e.ok).length;
  final bearN = s.where((e) => e.bear).length;
  final v = verdictOf(s, fx);
  var key = '', txt = '';
  final sm = smc ? analyzeSmc(d, live: live) : null;
  final u = sm?.setup;
  if (sm != null && u != null) {
    final e = await evaluateSetup(code, iv, d, sm);
    final sp = await SharedPreferences.getInstance();
    await sp.reload();
    final minSc = sp.getInt('ns_min') ?? 60;
    final go = decide(e, u, session: hasFxSessions(code) ? fxSession(code, DateTime.now()) : null, dayLimit: await Journal.dailyLimit()).level == 2;
    if (e.status == 'SIAP' && go && (e.score ?? 0) >= minSc && Confirm.gate(u.buy, d, live) == null && await ltfGate(code, iv, u.buy, live) == null) {
      key = '${u.buy ? 'B' : 'S'}${u.lo.toStringAsFixed(priceDec)}';
      txt = '${entryPlanText(u, live, sm.atr, f0)} • skor ${e.score}${await htfAgainst(code, iv, u.buy) == true ? ' • ⚠ lawan TF besar' : ''}';
    }
  }
  return SigResult(v, bull, s.length, live, key, txt, buyPlan: buyPlan, sellPlan: sellPlan,
      atr: planAtr, buyIdeal: bIdeal, sellIdeal: sIdeal, bearN: bearN,
      vGate: (v == 'BUY' || v == 'SELL') ? (Confirm.gate(v == 'BUY', d, live) ?? await ltfGate(code, iv, v == 'BUY', live, needMss: true)) : null);
}

final FlutterLocalNotificationsPlugin _np = FlutterLocalNotificationsPlugin();

class Signals {
  static Future<SharedPreferences> _p() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p;
  }

  static Future<bool> on() async => (await _p()).getBool('sg_on') ?? false;
  static Future<void> setOn(bool v) async => (await SharedPreferences.getInstance()).setBool('sg_on', v);
  static Future<bool> indOn() async => (await _p()).getBool('sg_ind') ?? true;
  static Future<void> setIndOn(bool v) async => (await SharedPreferences.getInstance()).setBool('sg_ind', v);

  static Future<List<SigRule>> rules() async {
    final s = (await _p()).getString('sg_rules');
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => SigRule.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> setRules(List<SigRule> l) async =>
      (await SharedPreferences.getInstance()).setString('sg_rules', jsonEncode(l.map((e) => e.toJson()).toList()));

  /// Dipanggil AlarmManager (isolate latar belakang). Notifikasi hanya saat status BERUBAH ke BUY/SELL.
  static Future<void> backgroundCheck({Set<String>? only}) async {
    if (!await on()) return;
    final rs = await rules();
    if (rs.isEmpty) return;
    await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    final p = await SharedPreferences.getInstance();
    final state = Map<String, dynamic>.from(jsonDecode(p.getString('sg_state') ?? '{}') as Map);
    final indOn = p.getBool('sg_ind') ?? true;
    final smcOn = p.getBool('ns_on') ?? true; // saklar "Notifikasi setup SMC baru" juga mengatur SIAP per instrumen
    final lim = await NearGate.lim();
    var id = 2000;
    for (final r in rs) {
      if (only != null && !only.contains(r.key)) continue;
      try {
        final x = await evalSignal(r.code, r.iv, smc: r.smc);
        final prev = state[r.key] as String?;
        final cur = x.verdict;
        final ideal = cur == 'BUY' ? x.buyIdeal : x.sellIdeal;
        // hanya beri tahu bila harga menyentuh/dekat entry; bila belum, status lama dipertahankan agar dicoba lagi
        final isNear = (ideal <= 0 || NearGate.near(x.price, ideal - 0.3 * x.atr, ideal + 0.3 * x.atr, x.atr, lim)) && x.vGate == null; // + konfirmasi searah
        final defer = prev != null && cur != prev && cur != 'NETRAL' && !isNear;
        if (prev != null && cur != prev && cur != 'NETRAL' && isNear) {
          if (indOn) await _show(id++, r, '🔔 SINYAL INDIKATOR ${cur == 'BUY' ? '🟢' : '🔴'} $cur ${r.code} ${tfLabel(r.iv)}',
              '${(cur == 'BUY' ? x.buyPlan : x.sellPlan).isEmpty ? 'Entry: tidak ada rekomendasi' : (cur == 'BUY' ? x.buyPlan : x.sellPlan)} • ${cur == 'BUY' ? x.bull : x.bearN}/${x.total} teori');
        }
        if (!defer) state[r.key] = cur;
        if (r.smc && smcOn) {
          final sk = 'smc:${r.key}';
          // sk = kunci SIAP yang TERAKHIR diberitahukan (tidak dikosongkan saat gerbang konfirmasi sesaat menahan,
          // agar SIAP yang sama tidak diumumkan berulang); diumumkan lagi bila kunci berganti atau lewat 3 jam.
          final prevS = state[sk] as String? ?? '';
          final tk = 'smcT:${r.key}';
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final lastT = (state[tk] as num?)?.toInt() ?? 0;
          if (!state.containsKey(sk)) {
            state[sk] = x.smcKey;
            state[tk] = nowMs;
          } else if (x.smcKey.isNotEmpty &&
              (x.smcKey != prevS || nowMs - lastT > 3 * 3600 * 1000) &&
              // pendinginan: arah sama dengan SIAP terakhir dalam 3 candle = bukan SIAP baru (mis. harga menembus zona demi zona)
              !(prevS.isNotEmpty && prevS[0] == x.smcKey[0] && nowMs - lastT < 3 * ivDur(r.iv).inMilliseconds)) {
            await _show(id++, r, '✅ SIAP ${x.smcKey.startsWith('B') ? '🟢 BUY' : '🔴 SELL'} ${r.code} ${tfLabel(r.iv)}', x.smcText);
            state[sk] = x.smcKey;
            state[tk] = nowMs;
          }
        }
      } catch (_) {}
    }
    await p.setString('sg_state', jsonEncode(state));
  }

  static Future<void> _show(int id, SigRule r, String title, String body) => NotifLog.show(_np, 
      id,
      title,
      body,
      const NotificationDetails(
          android: AndroidNotificationDetails('signals', 'Sinyal Buy/Sell',
              channelDescription: 'Pemberitahuan saat sinyal berubah',
              importance: Importance.high,
              priority: Priority.high)));
}
