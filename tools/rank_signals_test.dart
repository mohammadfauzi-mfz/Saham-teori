// FULL METHOD STATISTICAL RANKING — ekstraksi sinyal KAUSAL dari metode aplikasi apa adanya (lib/ dipanggil read-only, TIDAK diubah).
// Setiap candle M5 (stride 1): semua detektor dijalankan HANYA pada jendela candle sampai candle itu. Output: status teori (T), event (EV), konteks HTF (HTF).
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'package:saham_teori/theories.dart';
import 'package:saham_teori/store.dart' show Fund;
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/bollinger.dart';
import 'package:saham_teori/harmonic.dart';
import 'package:saham_teori/aodiv.dart';
import 'package:saham_teori/rsidiv.dart';
import 'package:saham_teori/ob_confirm.dart';

const g = 300;
const W = 1000;
int ep(Candle c) => c.t.millisecondsSinceEpoch ~/ 1000;

List<Candle> loadCandles(String inst) {
  final raw = utf8.decode(gzip.decode(File('tools/orb_data/m5_${inst}_raw.csv.gz').readAsBytesSync()));
  final first = <int, List<double>>{};
  final bad = <int>{};
  for (final ln in raw.split('\n')) {
    final p = ln.trim().split(',');
    if (p.length != 5) continue;
    final e = int.parse(p[0]);
    if (e % g != 0) continue;
    final v = [for (var i = 1; i < 5; i++) double.parse(p[i])];
    if (!(v[2] <= (v[0] < v[3] ? v[0] : v[3]) && (v[0] > v[3] ? v[0] : v[3]) <= v[1] && v[2] > 0)) {
      bad.add(e);
      continue;
    }
    final q = first[e];
    if (q == null) {
      first[e] = v;
    } else if (q[0] != v[0] || q[1] != v[1] || q[2] != v[2] || q[3] != v[3]) {
      bad.add(e);
    }
  }
  final ks = first.keys.where((e) => !bad.contains(e)).toList()..sort();
  return [for (final e in ks) Candle(DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true), first[e]![0], first[e]![1], first[e]![2], first[e]![3], 0)];
}

/// Candle HTF lengkap (semua sub-candle M5 ada). Mengembalikan list bucket dan peta indeks M5 terakhir -> indeks bucket.
({List<Candle> c, Map<int, int> lastIdx}) agg(List<Candle> d, int minutes) {
  final per = minutes * 60;
  final cs = <Candle>[];
  final last = <int, int>{};
  var i = 0;
  while (i < d.length) {
    final b = (ep(d[i]) ~/ per) * per;
    var j = i;
    while (j < d.length && ep(d[j]) < b + per) j++;
    final cnt = j - i;
    if (cnt == per ~/ g && ep(d[j - 1]) == b + per - g) {
      var h = d[i].h, l = d[i].l;
      for (var k = i; k < j; k++) {
        if (d[k].h > h) h = d[k].h;
        if (d[k].l < l) l = d[k].l;
      }
      cs.add(Candle(DateTime.fromMillisecondsSinceEpoch(b * 1000, isUtc: true), d[i].o, h, l, d[j - 1].c, 0));
      last[j - 1] = cs.length - 1;
    }
    i = j;
  }
  return (c: cs, lastIdx: last);
}

Map<String, Map<String, dynamic>> smcEvents(Smc sm, List<Candle> d) {
  final n = d.length;
  final out = <String, Map<String, dynamic>>{};
  for (final b in sm.allBreaks) {
    if (b.to >= n || b.kind == BreakKind.init) continue;
    final dir = b.bull ? 1 : -1;
    final f = ep(d[b.to]);
    final ty = b.kind == BreakKind.bos ? 'BOS' : 'CHOCH';
    out['$ty|$dir|$f'] = {'ty': ty, 'd': dir, 'f': f, 'c': f};
    if (b.isMss && b.confirmedAt != null && b.confirmedAt! < n) out['MSS|$dir|$f'] = {'ty': 'MSS', 'd': dir, 'f': f, 'c': ep(d[b.confirmedAt!])};
  }
  for (final z in sm.hist) {
    if (z.brk >= n) continue;
    final dir = z.bull ? 1 : -1;
    if (z.kind == 'FVG') {
      final f = ep(d[z.brk]);
      out['FVG|$dir|$f'] = {'ty': 'FVG', 'd': dir, 'f': f, 'c': f};
    } else if (z.kind == 'OB') {
      final f = ep(d[z.from]);
      out['OB|$dir|$f'] = {'ty': 'OB', 'd': dir, 'f': f, 'c': ep(d[z.brk])};
    } else if (z.kind == 'IFVG' && z.invIdx != null && z.invIdx! < n) {
      final f = ep(d[z.from]);
      out['IFVG|$dir|$f'] = {'ty': 'IFVG', 'd': dir, 'f': f, 'c': ep(d[z.invIdx!])};
    }
  }
  for (final e in sm.liqEvents) {
    if (!e.isSweep || e.confirmedAt >= n || e.eventIdx >= n) continue;
    out['SWEEP|${e.id}'] = {'ty': 'SWEEP', 'd': e.reversalBull == true ? 1 : -1, 'f': ep(d[e.eventIdx]), 'c': ep(d[e.confirmedAt])};
  }
  return out;
}

void emit(String tag, String inst, StringBuffer sb) {
  final z = base64.encode(gzip.encode(utf8.encode(sb.toString())));
  for (var i = 0; i < z.length; i += 3000) {
    stdout.writeln('B|$tag|$inst|${i ~/ 3000}|${z.substring(i, i + 3000 > z.length ? z.length : i + 3000)}');
  }
  stdout.writeln('BEND|$tag|$inst|${(z.length + 2999) ~/ 3000}');
}

void main() {
  final limit = int.parse(Platform.environment['RK_LIMIT'] ?? '0');
  final insts = (Platform.environment['RK_INST'] ?? 'XAUUSD,BTCUSD').split(',');
  for (final inst in insts) {
    test('signals $inst', () {
      final d = loadCandles(inst);
      var chk = 0;
      for (final c in d) chk = (chk + ep(c)) % 1000000007;
      stdout.writeln('META|$inst|n=${d.length}|chk=$chk|W=$W');
      final t = StringBuffer(), ev = StringBuffer(), htf = StringBuffer();
      final seen = <String>{};
      final err = <String, int>{};
      void bump(String k) => err[k] = (err[k] ?? 0) + 1;
      // HTF
      final tfs = {15: agg(d, 15), 60: agg(d, 60), 240: agg(d, 240)};
      final sw = Stopwatch()..start();
      var calls = 0, nev = 0;
      var names = <String>[];
      final fx = true; // XAUUSD dan BTCUSD diperlakukan sebagai forex oleh aplikasi (isForex)
      for (var i = W - 1; i < d.length; i++) {
        if (limit > 0 && calls >= limit) break;
        final sl = d.sublist(i - W + 1, i + 1);
        final cur = ep(d[i]);
        calls++;
        final first = calls == 1;
        void put(String key, Map<String, dynamic> v) {
          if (seen.contains(key)) return;
          seen.add(key);
          if (first) return;
          ev.writeln(jsonEncode({'i': inst, 'ty': v['ty'], 'd': v['d'], 'f': v['f'], 'c': v['c'], 'k': cur, 'a': v['a']}));
          nev++;
        }
        // 1) teori indikator (analyze, mode forex, swingOverride seperti signals.dart)
        try {
          swingOverride = autoSwing(sl);
          final ind = Indicators(sl);
          final s = analyze(sl, ind, Fund(), forex: fx);
          swingOverride = 0;
          if (names.isEmpty) {
            names = [for (final x in s) x.name];
            stdout.writeln('NAMES|${jsonEncode(names)}');
          }
          var ok = 0, br = 0;
          for (var j = 0; j < s.length; j++) {
            if (s[j].ok) ok |= (1 << j);
            if (s[j].bear) br |= (1 << j);
          }
          t.writeln('$cur|$ok|$br|${verdictOf(s, fx)[0]}');
        } catch (e) {
          bump('theories');
          swingOverride = 0;
        }
        // 2) SMC (event + setup)
        Smc? sm;
        try {
          sm = analyzeSmc(sl);
          if (sm != null) {
            smcEvents(sm, sl).forEach((k, v) => put(k, v));
            final u = sm.setup;
            if (u != null) {
              final key = 'SETUP|${u.buy}|${u.ref}|${u.lo}|${u.hi}';
              put(key, {'ty': 'SETUP', 'd': u.buy ? 1 : -1, 'f': cur, 'c': cur, 'a': {'ref': u.ref, 'inZone': u.inZone}});
              if (u.inZone) put('SETUPZ|${u.buy}|${u.ref}|${u.lo}|${u.hi}', {'ty': 'SETUPZ', 'd': u.buy ? 1 : -1, 'f': cur, 'c': cur, 'a': {'ref': u.ref}});
            }
            // OB entry confirmed (fungsi murni aplikasi), untuk OB yang masih hidup
            for (final z in sm.live) {
              if (z.kind != 'OB') continue;
              final r = evalObConfirm(sl, sm.allBreaks, bull: z.bull, zLo: z.lo, zHi: z.hi, since: sl[z.brk].t, obValid: true);
              if (r.confirmed) put('OBCONF|${z.bull}|${ep(sl[z.from])}', {'ty': 'OBCONF', 'd': z.bull ? 1 : -1, 'f': ep(sl[z.from]), 'c': cur});
            }
          }
        } catch (e) {
          bump('smc');
        }
        // 3) Bollinger (modul app)
        try {
          final r = detectBb(sl, gold: inst == 'XAUUSD');
          if (r != null) {
            for (final s in r.setups) {
              put('BB|${s.kind}|${s.buy}|${s.t.millisecondsSinceEpoch}', {'ty': 'BB${s.kind}', 'd': s.buy ? 1 : -1, 'f': s.t.millisecondsSinceEpoch ~/ 1000, 'c': cur});
            }
          }
        } catch (e) {
          bump('bb');
        }
        // 4) Butterfly
        try {
          final b = detectButterfly(sl, sl);
          if (b != null && b.confirmed) put('BFLY|${b.bull}|${b.cIdx}', {'ty': 'BFLY', 'd': b.bull ? 1 : -1, 'f': b.cIdx ~/ 1000, 'c': cur, 'a': {'rrOk': b.rrOk}});
        } catch (e) {
          bump('bfly');
        }
        // 5) AO divergence
        try {
          for (final bull in [true, false]) {
            for (final pts in [2, 3]) {
              final a = aoDivergence(sl, bull, pts);
              if (a != null) put('AO$pts|$bull|${ep(sl[a.idx.last])}', {'ty': 'AODIV$pts', 'd': bull ? 1 : -1, 'f': ep(sl[a.idx.last]), 'c': cur});
            }
          }
        } catch (e) {
          bump('ao');
        }
        // 6) RSI divergence
        try {
          for (final r in rsiDivergences(sl)) {
            put('RSID|${r.bull}|${r.regular}|${ep(sl[r.i2])}', {'ty': r.regular ? 'RSIDIV_REG' : 'RSIDIV_HID', 'd': r.bull ? 1 : -1, 'f': ep(sl[r.i2]), 'c': cur});
          }
        } catch (e) {
          bump('rsid');
        }
        // 7) konteks HTF (struktur SMC pada candle HTF lengkap, hanya saat bucket selesai)
        for (final tf in tfs.keys) {
          final bi = tfs[tf]!.lastIdx[i];
          if (bi == null || bi < 80) continue;
          try {
            final hc = tfs[tf]!.c.sublist(bi + 1 > 700 ? bi + 1 - 700 : 0, bi + 1);
            final hs = analyzeSmc(hc);
            if (hs != null) htf.writeln('$tf|${cur + g}|${hs.trend}|${hs.trendMajor}');
          } catch (e) {
            bump('htf');
          }
        }
        if (calls % 5000 == 0) stdout.writeln('PROG|$inst|calls=$calls|events=$nev|sec=${sw.elapsed.inSeconds}');
      }
      stdout.writeln('DONE|$inst|calls=$calls|events=$nev|sec=${sw.elapsed.inSeconds}|err=${jsonEncode(err)}');
      emit('T', inst, t);
      emit('EV', inst, ev);
      emit('HTF', inst, htf);
    }, timeout: const Timeout(Duration(hours: 5)));
  }
}
