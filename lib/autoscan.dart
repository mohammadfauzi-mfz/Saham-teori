import 'confirm.dart';
import 'notiflog.dart';
import 'ob_alert.dart';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bollinger.dart';
import 'data.dart';
import 'decision.dart';
import 'deriv.dart';
import 'harmonic.dart';
import 'liqlog.dart';
import 'confluence.dart';
import 'shadowlog.dart';
import 'news.dart';
import 'movement.dart';
import 'near.dart';
import 'journal.dart';
import 'mtf.dart';
import 'position.dart';
import 'session.dart';
import 'signals.dart';
import 'smc.dart';
import 'store.dart';
import 'zonealert.dart';

final FlutterLocalNotificationsPlugin _sn = FlutterLocalNotificationsPlugin();

/// Pemindaian latar belakang (±15 menit): memeriksa instrumen penting, mencatat setup SIAP ke Uji maju,
/// dan memberi notifikasi "setup baru terbentuk" (agar sempat memasang limit order) serta "SIAP".
/// Instrumen: aturan notifikasi sinyal dan watchlist (bukan lagi instrumen terakhir dibuka).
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

  /// Saklar SETUP BARU (pra-peringatan); bawaan mengikuti saklar SIAP bila belum pernah diatur.
  static Future<bool> setupOn() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('ns_new') ?? (p.getBool('ns_on') ?? true);
  }

  static Future<void> setSetupOn(bool v) async => (await SharedPreferences.getInstance()).setBool('ns_new', v);
  static Future<void> setNewOn(bool v) async => (await SharedPreferences.getInstance()).setBool('ns_on', v);
  static Future<void> setMinScore(int v) async => (await SharedPreferences.getInstance()).setInt('ns_min', v);

  /// Instrumen yang dipantau: aturan sinyal + watchlist. Kunci = 'KODE|tf'. Nilai = [kode, tf, smc ('1'/'0')].
  static Future<Map<String, List<String>>> targetMap() async {
    final targets = <String, List<String>>{};
    void add(String c, String iv, [bool smc = false]) {
      final t = targets.putIfAbsent('$c|$iv', () => [c, iv, '0']);
      if (smc) t[2] = '1';
    }
    try {
      for (final r in await Signals.rules()) {
        add(r.code, r.iv, r.smc);
      }
    } catch (_) {}
    try {
      for (final c in await Store.watch()) {
        add(c, isForex(c) ? '15m' : '1d');
      }
    } catch (_) {}
    return targets;
  }

  /// [only] = kunci instrumen yang diperiksa kali ini (null = semua).
  /// [via]: pembeda jalur pemanggil untuk diagnostik pencatatan ('alarm' = alarm latar belakang, 'manual' = tombol pindai, 'monitor').
  static Future<void> run({Set<String>? only, String via = 'alarm'}) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final siapOn = p.getBool('ns_on') ?? true;
    final setupOn = p.getBool('ns_new') ?? siapOn;
    final notifyNew = siapOn || setupOn;
    final minSc = p.getInt('ns_min') ?? 60;
    final lim = await NearGate.lim();
    final allT = await targetMap();
    final targets = <String, List<String>>{
      for (final e in allT.entries)
        if (only == null || only.contains(e.key)) e.key: e.value
    };
    final smcRules = <String>{for (final e in allT.entries) if (e.value[2] == '1') e.key};
    await Settings.load();
    try {
      await Movement.check(); // alert pergerakan ekstrem forex/emas/BTC (ambang diatur di Watchlist)
    } catch (_) {}
    await News.remind(allT.values.map((t) => t[0]).toSet());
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
    final diag = <String, dynamic>{};
    try {
      diag.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('scan_diag') ?? '{}') as Map));
    } catch (_) {}
    String two(int v) => v.toString().padLeft(2, '0');
    final liqDiag = <String, dynamic>{};
    try {
      liqDiag.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('liq_diag') ?? '{}') as Map));
    } catch (_) {}
    final shDiag = <String, dynamic>{}; // diagnostik Shadow Logging (hanya tampilan)
    try {
      shDiag.addAll(Map<String, dynamic>.from(jsonDecode(p.getString('shadow_diag') ?? '{}') as Map));
    } catch (_) {}
    ShadowLog? shLog;
    LiqLog? liqLog; // satu instans per pemindaian: penulisan berurutan (tanpa tumpang tindih), antrean gagal-tulis dipakai bersama
    for (final t in targets.values) {
      if (n++ >= 8) break;
      final code = t[0], iv = t[1];
      var msg = 'belum selesai diperiksa';
      try {
        final all = await fetchCandles(code, range: rangeFor(iv), interval: iv);
        final d = closedOnly(all, iv, code); // fondasi analisis = candle close
        if (d.length < 100) {
          msg = 'data kurang (${d.length} candle)';
          continue;
        }
        final live = all.last.c; // harga real-time hanya untuk kedekatan/zona
        // satu metode yang error tidak boleh menggagalkan metode lain (mis. SMC)
        try {
          await ZoneAlert.check(code, iv, d, recent: all);
        } catch (_) {}
        await ObAlert.check(code, iv, d, recent: all);
        try {
          await Bfly.check(code, iv, d);
        } catch (_) {}
        try {
          await Bband.check(code, iv, all);
        } catch (_) {}
        final sm = analyzeSmc(d, idx: !isForex(code), live: live);
        // Pencatat kejadian likuiditas (Uji maju sweep): hanya mencatat, tidak memengaruhi analisis/keputusan/notifikasi; kegagalan diabaikan.
        // IDX 1d/1wk dikecualikan (candle terakhir yang belum selesai belum dibuang closedOnly untuk TF itu).
        final tl = DateTime.now();
        final hm = '${two(tl.hour)}:${two(tl.minute)}';
        if (sm == null) {
          liqDiag['$code|$iv'] = liqDiagText(via, hm, skip: 'tanpa analisis SMC');
        } else if (!isForex(code) && (iv == '1d' || iv == '1wk')) {
          liqDiag['$code|$iv'] = liqDiagText(via, hm, skip: 'dilewati (IDX 1d/1wk)');
        } else {
          var phase = 'path';
          try {
            liqLog ??= await LiqLog.app(lockWait: const Duration(seconds: 1));
            phase = 'catat';
            final w = await liqLog.observe(code, iv, d, sm);
            phase = 'baca';
            final disk = (await liqLog.load()).samples.length;
            liqDiag['$code|$iv'] = liqDiagText(via, hm, w: w, disk: disk, queue: liqLog.unsavedCount, detail: liqLog.lastError);
          } catch (e) {
            liqDiag['$code|$iv'] = liqDiagText(via, hm, err: '$phase ${e.runtimeType}: ${liqErrShort(e)}', queue: liqLog?.unsavedCount ?? 0);
          }
        }
        // Shadow Logging (Phase 1A): hanya mencatat hasil Confluence Engine untuk observasi. Memakai `sm` yang sama (tanpa analyzeSmc baru), hanya membaca,
        // tidak memengaruhi setup/skor/notifikasi/Learner; kegagalan apa pun diabaikan (non-blocking).
        if (sm != null && isForex(code) && d.length >= 100) {
          var sp = 'path';
          try {
            final tl2 = DateTime.now();
            final hm2 = '${two(tl2.hour)}:${two(tl2.minute)}';
            shLog ??= await ShadowLog.app(tag: via);
            sp = 'analisis';
            final sv = shadowAnalyze(d, sm, iv: iv);
            final sc = compareWithExisting(sm, sv);
            sp = 'catat';
            final sw = await shLog.record(shadowRecord(code, iv, d, sm, sv, sc, live: live, now: tl2));
            shDiag['$code|$iv'] = shadowDiagText(via, hm2, w: sw);
          } catch (e) {
            shDiag['$code|$iv'] = shadowDiagText(via, '', err: '$sp ${e.runtimeType}');
          }
        }
        final u = sm?.setup;
        if (sm == null || u == null) {
          msg = sm == null ? 'analisis SMC belum bisa (data kurang)' : 'tidak ada setup: ${sm.setupNote}';
          continue;
        }
        if (!u.inZone && !notifyNew) {
          msg = 'setup ada tetapi notifikasi setup baru dimatikan';
          continue;
        }
        final e = await evaluateSetup(code, iv, d, sm);
        {
          final dist = live < u.lo ? u.lo - live : (live > u.hi ? live - u.hi : 0.0);
          final dd = decide(e, u, session: hasFxSessions(code) ? fxSession(code, DateTime.now()) : null, dayLimit: await Journal.dailyLimit());
          final why = <String>[];
          if ((e.score ?? 0) < minSc) why.add('skor ${e.score} < minimal $minSc');
          if (e.status != 'SIAP') why.add('status ${e.status}');
          if (dd.level != 2) why.add('keputusan ${dd.label}');
          final cg = Confirm.gate(u.buy, d, live) ?? await ltfGate(code, iv, u.buy, live);
          if (cg != null) why.add('konfirmasi searah: $cg');
          if (!NearGate.near(live, u.lo, u.hi, sm.atr, lim)) why.add('harga ${sm.atr > 0 ? (dist / sm.atr).toStringAsFixed(1) : '?'} ATR dari zona (batas ${lim < 0 ? 'tanpa batas' : '$lim ATR'})');
          msg = '${u.buy ? 'BUY' : 'SELL'} zona ${u.lo.toStringAsFixed(decFor(code))}–${u.hi.toStringAsFixed(decFor(code))} • skor ${e.score} • ${e.status} • RR 1:${u.rr.toStringAsFixed(1)}'
              '${why.isEmpty ? ' • lolos semua gerbang' : ' • ditahan: ${why.join('; ')}'}';
        }
        if (e.status == 'SIAP') await Positions.autoLog(code, iv, u, e.score, e.feats);
        if (!notifyNew) continue;
        final dec = decFor(code);
        final key = '$code|$iv|${u.buy ? 'B' : 'S'}|${u.lo.toStringAsFixed(dec)}';
        final st = seen[key] is List ? (seen[key] as List)[0] as String : null;
        final side = u.buy ? 'BUY' : 'SELL';
        String f(double x) => x.toStringAsFixed(dec);
        final dot = u.buy ? '🟢' : '🔴';
        final plan = 'Entry ${f(u.entry)} • SL ${f(u.sl)} • TP ${f(u.tp1)} • RR 1:${u.rr.toStringAsFixed(1)}';
        final id = 4000 + (key.hashCode & 0xfff);
        final isNear = NearGate.near(live, u.lo, u.hi, sm.atr, lim);
        final cfD = Confirm.gate(u.buy, d, live); // + candle close searah (untuk SIAP)
        if (setupOn && st == null && isNear && (e.score ?? 0) >= minSc && e.status != 'PASAR TUTUP' && e.status != 'BENTROK HTF' && e.status != 'TAHAN: BERITA') {
          // harga sudah di zona → wajib lolos konfirmasi searah; belum di zona → hanya peringatan "mendekati"
          final okNew = !u.inZone || (cfD == null && await ltfGate(code, iv, u.buy, live) == null);
          if (okNew) {
            final anti = await htfAgainst(code, iv, u.buy) == true;
            await _show(id, '⏳ SETUP BARU $dot $side $code ${tfLabel(iv)} (skor ${e.score})${u.inZone ? '' : ' • mendekati, belum entry'}',
                '$plan • ${u.buy ? 'Buy Limit' : 'Sell Limit'}${anti ? ' • ⚠ lawan TF besar' : ''}');
            seen[key] = ['new', nowMs];
          }
        }
        // SIAP hanya dikirim bila lolos keputusan akhir (decide): sesi berpenalti, RR di bawah batas, atau skor < 55 = TUNGGU
        final go = decide(e, u, session: hasFxSessions(code) ? fxSession(code, DateTime.now()) : null, dayLimit: await Journal.dailyLimit()).level == 2;
        final cdk = 'cd|$code|$iv|${u.buy ? 'B' : 'S'}'; // pendinginan SIAP searah: 3 candle (harga menembus zona demi zona bukan SIAP baru)
        final cdv = seen[cdk];
        final cool = cdv is List && nowMs - (cdv[1] as num) < 3 * ivDur(iv).inMilliseconds;
        if (siapOn && !cool && e.status == 'SIAP' && go && cfD == null && (e.score ?? 0) >= minSc && isNear && st != 'siap' && !smcRules.contains('$code|$iv')) {
          if (await ltfGate(code, iv, u.buy, live) == null) {
            final anti = await htfAgainst(code, iv, u.buy) == true;
            await _show(id + 5000, '✅ SIAP $dot $side $code ${tfLabel(iv)}', entryPlanText(u, live, sm.atr, f) + (anti ? ' • ⚠ lawan TF besar' : ''));
            seen[key] = ['siap', nowMs];
            seen[cdk] = ['cd', nowMs];
          }
        }
      } catch (e) {
        msg = 'error: $e';
      } finally {
        final tn = DateTime.now();
        diag['$code|$iv'] = '${two(tn.hour)}:${two(tn.minute)} • $msg';
      }
    }
    try {
      await p.setString('scan_diag', jsonEncode(diag));
    } catch (_) {}
    try {
      await p.setString('liq_diag', jsonEncode(liqDiag));
    } catch (_) {}
    try {
      await p.setString('shadow_diag', jsonEncode(shDiag));
    } catch (_) {}
    try {
      await p.setString('ns_seen', jsonEncode(seen));
    } catch (_) {}
  }

  static Future<void> _show(int id, String title, String body) => NotifLog.show(_sn, 
      id,
      title,
      body,
      const NotificationDetails(
          android: AndroidNotificationDetails('new_setup', 'Setup baru & SIAP',
              channelDescription: 'Setup SMC baru terbentuk atau siap dieksekusi',
              importance: Importance.high,
              priority: Priority.high)));
}
