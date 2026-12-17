// ORB 3 jam + SMC — ekstraksi fitur SMC PRE-ENTRY memakai mesin SMC yang ADA (lib/smc.dart dipanggil apa adanya, TIDAK diubah).
// Untuk tiap breakout: analyzeSmc dijalankan HANYA pada candle tertutup sebelum candle trigger (maks 1500 candle terakhir, seperti app).
// Fitur dicatat bersama waktu terbentuk dan waktu pertama diketahui. Pemeriksaan look-ahead: dijalankan ulang dengan prefix lebih panjang
// lalu hanya fitur yang diketahui <= batas yang sama dibandingkan.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';

const g = 300;

List<Candle> loadCandles() {
  final raw = utf8.decode(gzip.decode(File('tools/orb_data/m5_XAUUSD_raw.csv.gz').readAsBytesSync()));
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

int ep(Candle c) => c.t.millisecondsSinceEpoch ~/ 1000;

/// Fitur yang DIKETAHUI pada/ sebelum epoch [limit] (open time candle terakhir yang sudah tertutup) dan terbentuk sejak [ws].
Map<String, dynamic> feat(Smc sm, List<Candle> d, int limit, int ws) {
  final n = d.length;
  final br = <Map<String, dynamic>>[];
  for (final b in sm.allBreaks) {
    if (b.to >= n) continue;
    final te = ep(d[b.to]);
    if (te < ws || te > limit) continue;
    int? conf;
    if (b.confirmedAt != null && b.confirmedAt! < n) conf = ep(d[b.confirmedAt!]);
    final knownDisp = conf != null && conf <= limit;
    br.add({'t': te, 'bull': b.bull, 'kind': b.kind.name, 'disp': b.displacement && knownDisp, 'mss': b.isMss && knownDisp, 'conf': knownDisp ? conf : null, 'bodyAtr': double.parse(b.bodyAtr.toStringAsFixed(3))});
  }
  final fv = <Map<String, dynamic>>[];
  for (final z in sm.hist) {
    if (z.kind != 'FVG') continue;
    if (z.brk >= n) continue;
    final te = ep(d[z.brk]); // diketahui saat candle ketiga tertutup
    if (te < ws || te > limit) continue;
    fv.add({'t': te, 'bull': z.bull, 'lo': z.origLo, 'hi': z.origHi, 'q': z.quality});
  }
  final sw = <Map<String, dynamic>>[];
  for (final e in sm.liqEvents) {
    if (!e.isSweep) continue;
    if (e.confirmedAt >= n || e.eventIdx >= n) continue;
    final ce = ep(d[e.confirmedAt]);
    if (ep(d[e.eventIdx]) < ws || ce > limit) continue;
    sw.add({'t': ep(d[e.eventIdx]), 'conf': ce, 'revBull': e.reversalBull, 'kind': e.kind.name, 'src': e.source, 'level': e.level});
  }
  br.sort((a, b) => (a['t'] as int).compareTo(b['t'] as int));
  fv.sort((a, b) => (a['t'] as int).compareTo(b['t'] as int));
  sw.sort((a, b) => (a['t'] as int).compareTo(b['t'] as int));
  return {'breaks': br, 'fvgs': fv, 'sweeps': sw};
}

void main() {
  test('fitur SMC pre-entry untuk setiap breakout ORB 3 jam', () {
    final d = loadCandles();
    final pos = <int, int>{for (var i = 0; i < d.length; i++) ep(d[i]): i};
    final lines = File('tools/orb_data/hasil_3h_smc/triggers.csv').readAsLinesSync().skip(1).where((l) => l.trim().isNotEmpty);
    var mism24 = 0, mism = 0, checked = 0, nul = 0;
    final out = StringBuffer();
    var k = 0;
    for (final l in lines) {
      final p = l.split(',');
      final date = p[0];
      final trig = int.parse(p[1]), orStart = int.parse(p[2]);
      final dir = int.parse(p[3]);
      final last = trig - g; // candle tertutup terakhir sebelum candle trigger
      final li = pos[last];
      if (li == null) {
        nul++;
        continue;
      }
      final lo = li + 1 > 1500 ? li + 1 - 1500 : 0;
      final sl = d.sublist(lo, li + 1);
      final sm = analyzeSmc(sl);
      if (sm == null) {
        nul++;
        continue;
      }
      final f = feat(sm, sl, last, orStart);
      Map<String, dynamic>? chk;
      // pemeriksaan look-ahead: prefix diperpanjang 36 candle, fitur dibatasi pada pengetahuan <= last
      if (k % 3 == 0 && li + 36 < d.length) {
        final lo2 = li + 37 > 1500 ? li + 37 - 1500 : 0;
        final sl2 = d.sublist(lo2, li + 37);
        final sm2 = analyzeSmc(sl2);
        if (sm2 != null) {
          final f2 = feat(sm2, sl2, last, orStart);
          checked++;
          final same = jsonEncode(f['breaks'].map((b) => [b['t'], b['bull'], b['kind'], b['disp'], b['mss']]).toList()) == jsonEncode(f2['breaks'].map((b) => [b['t'], b['bull'], b['kind'], b['disp'], b['mss']]).toList()) &&
              jsonEncode(f['fvgs'].map((b) => [b['t'], b['bull']]).toList()) == jsonEncode(f2['fvgs'].map((b) => [b['t'], b['bull']]).toList()) &&
              jsonEncode(f['sweeps'].map((b) => [b['t'], b['conf'], b['revBull']]).toList()) == jsonEncode(f2['sweeps'].map((b) => [b['t'], b['conf'], b['revBull']]).toList());
          if (!same) mism++;
          // pembandingan terbatas: hanya fitur dalam 24 candle terakhir sebelum 'last' (rentang yang pasti dipertahankan mesin, lookback sweep 60 candle)
          final cut = last - 24 * g;
          bool inCut(x) => (x['t'] as int) >= cut;
          int rd = 0;
          for (final key in ['breaks', 'fvgs', 'sweeps']) {
            final a = {for (final x in f[key] as List) if (inCut(x)) jsonEncode(x)};
            final b = {for (final x in f2[key] as List) if (inCut(x)) jsonEncode(x)};
            if (a.length != b.length || a.difference(b).isNotEmpty) rd++;
          }
          if (rd > 0) mism24++;
          Map<String, dynamic> dif = {};
          for (final key in ['breaks', 'fvgs', 'sweeps']) {
            final a = {for (final x in f[key] as List) jsonEncode(x)};
            final b = {for (final x in f2[key] as List) jsonEncode(x)};
            final onlyA = a.difference(b).toList(), onlyB = b.difference(a).toList();
            if (onlyA.isNotEmpty || onlyB.isNotEmpty) dif[key] = {'only_short': onlyA.take(3).toList(), 'only_long': onlyB.take(3).toList(), 'na': a.length, 'nb': b.length};
          }
          chk = {'same': same, 'dif': dif};
        }
      }
      k++;
      out.writeln('FEAT|${jsonEncode({'date': date, 'trig': trig, 'dir': dir, 'last': last, 'orStart': orStart, 'n': sl.length, 'f': f, 'chk': chk})}');
    }
    stdout.writeln('FEATSUMMARY|checked=$checked|mismatch=$mism|mismatch24=$mism24|nullSmc=$nul');
    stdout.write(out.toString());
    stdout.writeln('FEATEND');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
