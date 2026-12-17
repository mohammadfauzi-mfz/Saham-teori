// SMC Statistical Research Phase 1 — ekstraksi event KAUSAL memakai mesin SMC yang ADA (lib/smc.dart dipanggil apa adanya, TIDAK diubah).
// Untuk setiap candle M5 (stride SMC_STRIDE, default 1) analyzeSmc dijalankan HANYA pada candle sampai candle itu (jendela W candle terakhir).
// Event dicatat saat PERTAMA KALI terlihat; waktu terbentuk (f), waktu konfirmasi mesin (c), dan waktu pertama diketahui (k) disimpan.
// Audit prefix (K): pada sampel titik, snapshot di T dibandingkan dengan snapshot prefix lebih panjang (+12, +60 candle).
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';

const g = 300;
const W = 700;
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

/// Event yang SUDAH dikenal mesin pada snapshot [d] (indeks terakhir = n-1). Kunci stabil -> {ty,d,f,c,a}.
Map<String, Map<String, dynamic>> events(Smc sm, List<Candle> d) {
  final n = d.length;
  final out = <String, Map<String, dynamic>>{};
  for (final b in sm.allBreaks) {
    if (b.to >= n || b.kind == BreakKind.init) continue;
    final dir = b.bull ? 1 : -1;
    final f = ep(d[b.to]);
    final ty = b.kind == BreakKind.bos ? 'BOS' : 'CHOCH';
    out['$ty|$dir|$f'] = {'ty': ty, 'd': dir, 'f': f, 'c': f, 'a': {'bodyAtr': double.parse(b.bodyAtr.toStringAsFixed(3))}};
    if (b.isMss && b.confirmedAt != null && b.confirmedAt! < n) {
      out['MSS|$dir|$f'] = {'ty': 'MSS', 'd': dir, 'f': f, 'c': ep(d[b.confirmedAt!]), 'a': {'path': b.confirmedAt == b.to ? 'atr' : 'fvg'}};
    }
  }
  for (final z in sm.hist) {
    if (z.kind != 'FVG' || z.brk >= n) continue;
    final dir = z.bull ? 1 : -1;
    final f = ep(d[z.brk]);
    out['FVG|$dir|$f'] = {'ty': 'FVG', 'd': dir, 'f': f, 'c': f, 'a': {'lo': z.origLo, 'hi': z.origHi, 'q': z.quality}};
  }
  for (final e in sm.liqEvents) {
    if (!e.isSweep || e.confirmedAt >= n || e.eventIdx >= n) continue;
    final dir = e.reversalBull == true ? 1 : -1;
    out['SWEEP|${e.id}'] = {'ty': 'SWEEP', 'd': dir, 'f': ep(d[e.eventIdx]), 'c': ep(d[e.confirmedAt]), 'a': {'kind': e.kind.name, 'src': e.source, 'level': e.level}};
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
  final stride = int.parse(Platform.environment['SMC_STRIDE'] ?? '1');
  final limit = int.parse(Platform.environment['SMC_LIMIT'] ?? '0');
  final insts = (Platform.environment['SMC_INST'] ?? 'XAUUSD,BTCUSD').split(',');
  final aud = int.parse(Platform.environment['SMC_AUDIT_EVERY'] ?? '400');
  for (final inst in insts) {
    test('events $inst', () {
      final d = loadCandles(inst);
      var chk = 0;
      for (final c in d) chk = (chk + ep(c)) % 1000000007;
      stdout.writeln('META|$inst|n=${d.length}|first=${ep(d.first)}|last=${ep(d.last)}|chk=$chk|stride=$stride|W=$W');
      final seen = <String>{};
      final ev = StringBuffer();
      final au = StringBuffer();
      final sw = Stopwatch()..start();
      var calls = 0, nev = 0;
      var maxI = d.length - 1;
      for (var i = W - 1; i <= maxI; i += stride) {
        if (limit > 0 && calls >= limit) break;
        final sl = d.sublist(i - W + 1, i + 1);
        final sm = analyzeSmc(sl);
        calls++;
        if (sm == null) continue;
        final cur = ep(d[i]);
        final es = events(sm, sl);
        final firstCall = calls == 1;
        es.forEach((k, v) {
          if (seen.contains(k)) return;
          seen.add(k);
          final c = v['c'] as int;
          if (firstCall && c < cur) return; // riwayat awal jendela: bukan event 'baru'
          final rec = {'i': inst, 'ty': v['ty'], 'd': v['d'], 'f': v['f'], 'c': c, 'k': cur, 'late': (cur - c) ~/ g, 'a': v['a']};
          ev.writeln(jsonEncode(rec));
          nev++;
        });
        // audit prefix
        if (calls % aud == 0 && i + 60 < d.length) {
          final base = {for (final e in es.entries) if ((e.value['c'] as int) <= cur) e.key: e.value};
          for (final dl in [12, 60]) {
            final sl2 = d.sublist(i + dl - W + 1, i + dl + 1);
            final sm2 = analyzeSmc(sl2);
            if (sm2 == null) continue;
            final es2 = events(sm2, sl2);
            final oldest2 = ep(sl2.first);
            for (final e in base.entries) {
              final o = es2[e.key];
              if (o == null) {
                au.writeln(jsonEncode({'i': inst, 'T': cur, 'dl': dl, 'id': e.key, 'ty': e.value['ty'], 'chg': 'missing', 'f': e.value['f'], 'ageLong': (ep(sl2.last) - (e.value['f'] as int)) ~/ g, 'inWin': (e.value['f'] as int) >= oldest2}));
              } else if (jsonEncode(o['a']) != jsonEncode(e.value['a']) || o['c'] != e.value['c']) {
                au.writeln(jsonEncode({'i': inst, 'T': cur, 'dl': dl, 'id': e.key, 'ty': e.value['ty'], 'chg': 'attr', 'f': e.value['f'], 'a0': e.value['a'], 'a1': o['a'], 'c0': e.value['c'], 'c1': o['c']}));
              }
            }
            for (final e in es2.entries) {
              if (!base.containsKey(e.key) && (e.value['c'] as int) <= cur) {
                au.writeln(jsonEncode({'i': inst, 'T': cur, 'dl': dl, 'id': e.key, 'ty': e.value['ty'], 'chg': 'new', 'f': e.value['f'], 'c1': e.value['c']}));
              }
            }
          }
        }
        if (calls % 5000 == 0) stdout.writeln('PROG|$inst|calls=$calls|events=$nev|sec=${sw.elapsed.inSeconds}');
      }
      stdout.writeln('DONE|$inst|calls=$calls|events=$nev|sec=${sw.elapsed.inSeconds}');
      emit('EV', inst, ev);
      emit('AUD', inst, au);
    }, timeout: const Timeout(Duration(hours: 5)));
  }
}
