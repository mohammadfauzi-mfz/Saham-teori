import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_distribution.dart';
import 'package:saham_teori/amd/amd_manipulation.dart';
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/smc.dart' show SmcBreak, SmcParams, analyzeSmc;

// SMC NYATA pada data Deriv beku (test/amd_parity_data). Deskriptif + invarian; BUKAN backtest.
// (A) prefix ketat pada 3.500 candle pertama; (B) pindai seluruh data dengan jendela bergulir (SMC dihitung pada d[w0..asOf]).
const _dir = 'test/amd_parity_data';

List<Candle> _load(String key, [int? n]) {
  final raw = utf8.decode(gzip.decode(File('$_dir/$key.csv.gz').readAsBytesSync()));
  final d = <Candle>[];
  for (final line in raw.split('\n')) {
    if (line.isEmpty) continue;
    final p = line.split(',');
    d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]),
        double.parse(p[3]), double.parse(p[4]), 0));
    if (n != null && d.length >= n) break;
  }
  return d;
}

String _tfOf(String key) => key.endsWith('M5') ? '5m' : (key.endsWith('M15') ? '15m' : (key.endsWith('H1') ? '1h' : '4h'));

class _Step {
  List<SmcBreak> brk = const [];
  final AmdAccResult acc;
  final AmdManipResult man;
  final AmdDistResult dist;
  _Step(this.acc, this.man, this.dist);
}

_Step? _run(List<Candle> dd, String tf) {
  final sm = analyzeSmc(dd);
  if (sm == null) return null;
  final acc = amdAccumulation(dd, tf: tf);
  final man = amdManipulationFromSmc(dd, sm, tf: tf, acc: acc);
  final dist = amdDistribution(dd, tf: tf, acc: acc, man: man, breaks: sm.allBreaks);
  return _Step(acc, man, dist)..brk = sm.allBreaks;
}

void _invariants(_Step s, int a) {
  final ids = <String>{}, bos = <String>{}, conf = {for (final c in s.man.confirmations) c.id};
  final usedConf = <String>{};
  for (final x in s.dist.distributions) {
    expect(ids.add(x.id), isTrue, reason: 'ID ganda ${x.id}');
    expect(x.events.isNotEmpty && x.events.first.status == AmdDistStatus.developing, isTrue, reason: x.id);
    var last = -1;
    for (var i = 0; i < x.events.length; i++) {
      final e = x.events[i];
      expect(e.knownIdx <= a && e.knownIdx >= last, isTrue, reason: '${e.id} urutan/kausal');
      last = e.knownIdx;
      if (e.status == AmdDistStatus.invalidated) expect(i, x.events.length - 1, reason: '${x.id} terminal bukan terakhir');
    }
    expect(x.status == AmdDistStatus.invalidated, x.invalidReason != null, reason: x.id);
    if (x.events.any((e) => e.status == AmdDistStatus.weakening)) expect(x.weakReason, isNotNull, reason: x.id);
    if (x.origin == 'manipulation') {
      expect(conf.contains(x.confirmationId), isTrue, reason: x.id);
      expect(usedConf.add(x.confirmationId!), isTrue, reason: 'satu konfirmasi >1 Distribution');
      expect(x.manipulationIds.isNotEmpty, isTrue);
      expect(x.breakoutId, isNull);
    } else {
      expect(x.manipulationIds.isEmpty && x.confirmationId == null, isTrue, reason: x.id);
      expect(x.bosId, isNotNull, reason: 'breakout tanpa struktur tidak boleh tercatat ${x.id}');
    }
    if (x.confirmed) {
      expect(x.bosId, isNotNull, reason: x.id);
      expect(bos.add(x.bosId!), isTrue, reason: 'BOS dipakai >1 Distribution: ${x.bosId}');
    }
  }
}

void main() {
  for (final key in const ['BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_M15']) {
    test('(A) prefix ketat SMC nyata $key (3.500 candle pertama)', () {
      final d = _load(key, 3500), tf = _tfOf(key);
      _Step? prev;
      var steps = 0, bad = 0;
      final viol = <String>[];
      for (var a = 400; a < d.length; a += 25) {
        final s = _run(d.sublist(0, a + 1), tf);
        if (s == null) continue;
        steps++;
        _invariants(s, a);
        if (prev != null) {
          final cm = {for (final x in s.dist.distributions) x.id: x};
          final mi = {for (final m in prev.man.manips) m.id: m};
          for (final x in prev.dist.distributions) {
            // analyzeSmc hanya memakai 600 candle terakhir: struktur di awal jendela (break lama / klasifikasi init) berubah ketika jendela
            // bergeser. Itu ketergantungan jendela (retensi), bukan look-ahead: hanya bandingkan asal yang >= 150 candle di dalam jendela.
            if (x.anchorIdx < (a + 1 - 600) + 150) continue;
            if (x.origin == 'manipulation') {
              // sweep asal harus masih dalam jendela pencatatan SMC pada asOf berikutnya (bukan look-ahead)
              final inWin = x.manipulationIds.every((id) => mi[id] != null && mi[id]!.eventIdx >= a - SmcParams.sweepLookback + 1);
              if (!inWin) continue;
            }
            final o = cm[x.id];
            if (o == null) {
              bad++;
              viol.add('${x.id} hilang asOf=$a asal=${x.origin} a0=${x.anchorIdx} bos=${x.bosIdx} events=${[for (final e in x.events) "${e.status.code}@${e.knownIdx}"]} '
                  'brkPrev=${[for (final b in prev.brk) if (b.to >= x.anchorIdx - 3 && b.to <= x.anchorIdx + 40) "${b.kind.name}${b.bull ? "U" : "D"}@${b.to}"]} '
                  'brkNow=${[for (final b in s.brk) if (b.to >= x.anchorIdx - 3 && b.to <= x.anchorIdx + 40) "${b.kind.name}${b.bull ? "U" : "D"}@${b.to}"]} '
                  'distNow=${[for (final y in s.dist.distributions) if ((y.anchorIdx - x.anchorIdx).abs() < 60) "${y.id}:${y.origin}:${y.direction}:a0=${y.anchorIdx}"]}');
              continue;
            }
            final oe = {for (final e in o.events) e.id: e.knownIdx};
            for (final e in x.events) {
              if (oe[e.id] != e.knownIdx) {
                bad++;
                viol.add('${e.id} dulu=${e.knownIdx} kini=${oe[e.id]} asOf=$a events_dulu=${[for (final e2 in x.events) "${e2.status.code}@${e2.knownIdx}"]} '
                    'events_kini=${[for (final e2 in o.events) "${e2.status.code}@${e2.knownIdx}"]} bosPrev=${x.bosIdx} bosNow=${o.bosIdx} '
                    'brkPrev=${[for (final b in prev.brk) if (b.to >= x.anchorIdx - 3 && b.to <= x.anchorIdx + 40) "${b.kind.name}${b.bull ? "U" : "D"}@${b.to}"]} '
                    'brkNow=${[for (final b in s.brk) if (b.to >= x.anchorIdx - 3 && b.to <= x.anchorIdx + 40) "${b.kind.name}${b.bull ? "U" : "D"}@${b.to}"]}');
              }
            }
          }
        }
        prev = s;
      }
      // ignore: avoid_print
      print('DIST-PREFIX $key langkah=$steps bukti_berubah=$bad');
      for (final v in viol.take(3)) {
        // ignore: avoid_print
        print('  BEDA-PREFIX $key $v');
      }
      expect(bad, 0, reason: viol.take(5).join('\n'));
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  for (final key in const ['XAUUSD_M5', 'XAUUSD_M15', 'XAUUSD_H1', 'XAUUSD_H4', 'BTCUSD_M5', 'BTCUSD_M15', 'BTCUSD_H1', 'BTCUSD_H4']) {
    test('(B) pindai seluruh data $key: invarian + statistik deskriptif', () {
      final d = _load(key), tf = _tfOf(key);
      const win = 2000, step = 40;
      final sw = Stopwatch()..start();
      final dists = <String, AmdDistribution>{};
      final manips = <String, AmdManip>{};
      final confs = <String>{}, brks = <String>{};
      var steps = 0;
      for (var a = 400; a < d.length + step - 1; a += step) {
        final e = a >= d.length ? d.length - 1 : a;
        final s = _run(d.sublist(e + 1 > win ? e + 1 - win : 0, e + 1), tf);
        if (s == null) continue;
        steps++;
        _invariants(s, e + 1 > win ? win - 1 : e);
        for (final x in s.dist.distributions) {
          dists[x.id] = x;
        }
        for (final m in s.man.manips) {
          manips[m.id] = m;
        }
        confs.addAll(s.man.confirmations.map((c) => c.id));
        brks.addAll(s.man.breakouts.map((b) => b.id));
      }
      final st = <String, int>{}, orig = <String, int>{}, dirc = <String, int>{}, weak = <String, int>{}, inv = <String, int>{};
      var conf = 0;
      for (final x in dists.values) {
        st[x.status.code] = (st[x.status.code] ?? 0) + 1;
        orig[x.origin] = (orig[x.origin] ?? 0) + 1;
        dirc[x.direction] = (dirc[x.direction] ?? 0) + 1;
        if (x.weakReason != null) weak[x.weakReason!] = (weak[x.weakReason!] ?? 0) + 1;
        if (x.invalidReason != null) inv[x.invalidReason!] = (inv[x.invalidReason!] ?? 0) + 1;
        if (x.confirmed) conf++;
      }
      // ignore: avoid_print
      print('DIST $key n=${d.length} langkah=$steps sweep_relevan=${manips.length} konfirmasi_independen=${confs.length} breakout_valid=${brks.length} '
          'DISTRIBUTION=${dists.length} asal=$orig arah=$dirc pernah_confirmed=$conf status_akhir=$st lemah=$weak batal=$inv [${sw.elapsed.inSeconds}s]');
      var shown = 0;
      for (final x in dists.values) {
        if (shown++ >= 2) break;
        // ignore: avoid_print
        print('  CONTOH $key ${x.id} ${x.origin} ${x.direction} ${[for (final e in x.events) "${e.status.code}@${e.knownIdx}"].join(" > ")}'
            '${x.weakReason != null ? " weak=${x.weakReason}" : ""}${x.invalidReason != null ? " inv=${x.invalidReason}" : ""}');
      }
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
