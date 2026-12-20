import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_manipulation.dart';
import 'package:saham_teori/amd/amd_params.dart';
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/smc.dart' show SmcParams, analyzeSmc;

// Integrasi dengan analisis SMC NYATA pada data Deriv beku (test/amd_parity_data). Deskriptif + invarian; BUKAN backtest.
// Setiap titik asOf: analyzeSmc(d[0..asOf]) lalu acc + manipulation memakai data yang sama (tanpa candle masa depan).
const _dir = 'test/amd_parity_data';

List<Candle> _load(String key, int n) {
  final raw = utf8.decode(gzip.decode(File('$_dir/$key.csv.gz').readAsBytesSync()));
  final d = <Candle>[];
  for (final line in raw.split('\n')) {
    if (line.isEmpty) continue;
    final p = line.split(',');
    d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]),
        double.parse(p[3]), double.parse(p[4]), 0));
    if (d.length >= n) break;
  }
  return d;
}

void main() {
  const mp = AmdManipParams();
  for (final c in const [
    ['BTCUSD_M5', '5m', 3500],
    ['XAUUSD_M5', '5m', 3500],
    ['BTCUSD_M15', '15m', 3500],
  ]) {
    final key = c[0] as String, tf = c[1] as String, n = c[2] as int;
    test('SMC nyata $key: invarian + konsistensi prefix + statistik deskriptif', () {
      final d = _load(key, n);
      final sw = Stopwatch()..start();
      final latest = <String, AmdManip>{}; // id -> instance pada asOf terakhir ia terlihat
      final brk = <String, AmdBreakout>{};
      final confAll = <String, AmdConfirmation>{};
      AmdManipResult? prev;
      var steps = 0, subsetViol = 0;
      final viol = <String>[];
      for (var a = 400; a < d.length; a += 25) {
        final dd = d.sublist(0, a + 1);
        final sm = analyzeSmc(dd);
        if (sm == null) continue;
        final acc = amdAccumulation(dd, tf: tf);
        final res = amdManipulationFromSmc(dd, sm, tf: tf, acc: acc);
        steps++;
        expect(res.asOf, a);
        final ranges = {for (final r in [...acc.ended, if (acc.active != null) acc.active!]) r.id: r};
        final ids = <String>{};
        for (final m in res.manips) {
          expect(ids.add(m.id), isTrue, reason: 'ID ganda ${m.id}');
          final r = ranges[m.rangeId]!;
          // relevansi
          expect(r.confirmedIdx != null && m.eventIdx > r.confirmedIdx!, isTrue, reason: m.id);
          expect((m.level - m.edge).abs() <= mp.edgeTolAtr * r.atrRef + 1e-9, isTrue, reason: m.id);
          expect(m.high ? m.extreme > m.edge : m.extreme < m.edge, isTrue, reason: m.id);
          // bukti: kausal, terurut, konsisten dengan status
          var last = -1;
          for (final e in m.events) {
            expect(e.knownIdx <= a, isTrue, reason: '${e.id} knownIdx>asOf');
            expect(e.knownIdx >= last, isTrue, reason: '${m.id} urutan');
            expect(e.knownIdx >= m.confirmedIdx, isTrue, reason: '${m.id} bukti sebelum sweep terkonfirmasi');
            last = e.knownIdx;
          }
          expect(m.events.first.status, AmdManipStatus.sweepDetected);
          expect(m.failed, m.failReason != null);
          if (m.failed) expect(m.events.where((e) => e.status == AmdManipStatus.sweepFailed).length, 1);
          if (m.confirmed) expect(m.grade == 'choch' || m.grade == 'mss', isTrue, reason: m.id);
          latest[m.id] = m;
        }
        // hubungan sweep <-> konfirmasi: 1 sweep terkonfirmasi tepat di 1 konfirmasi; 1 primer per konfirmasi; tidak ada hitung ganda
        final mById = {for (final m in res.manips) m.id: m};
        final inConf = <String>[];
        for (final c in res.confirmations) {
          expect(c.sweepIds.isNotEmpty && c.sweepIds.first == c.primarySweepId, isTrue, reason: c.id);
          for (final sid in c.sweepIds) {
            final m = mById[sid]!;
            expect(m.confirmId, c.id);
            expect(m.primary, sid == c.primarySweepId, reason: sid);
            expect(m.sharedWith, sid == c.primarySweepId ? null : c.primarySweepId, reason: sid);
            inConf.add(sid);
          }
          confAll[c.id] = c;
        }
        expect(inConf.toSet().length, inConf.length, reason: 'sweep di >1 konfirmasi');
        expect(inConf.toSet(), {for (final m in res.manips) if (m.confirmed) m.id}, reason: 'asOf=$a');
        for (final b in res.breakouts) {
          expect(b.knownIdx <= a, isTrue);
          brk[b.id] = b;
        }
        // konsistensi prefix: bukti lama tetap sama pada asOf berikutnya (untuk sweep yang masih dalam sweepLookback analisis berikutnya)
        if (prev != null) {
          final bm = {for (final m in res.manips) m.id: m};
          for (final m in prev.manips) {
            if (m.eventIdx < a - SmcParams.sweepLookback + 1) continue; // keluar dari jendela pencatatan SMC (bukan look-ahead)
            final o = bm[m.id];
            if (o == null) {
              subsetViol++;
              viol.add('${m.id} hilang pada asOf=$a');
              continue;
            }
            final oe = {for (final e in o.events) e.id: e.knownIdx};
            for (final e in m.events) {
              if (oe[e.id] != e.knownIdx) {
                subsetViol++;
                viol.add('${e.id} asOf=$a dulu=${e.knownIdx} kini=${oe[e.id]}');
              }
            }
          }
        }
        prev = res;
      }
      final st = <String, int>{}, fr = <String, int>{};
      var conf = 0, rej = 0, shared = 0;
      for (final m in latest.values) {
        st[m.status.code] = (st[m.status.code] ?? 0) + 1;
        if (m.failReason != null) fr[m.failReason!] = (fr[m.failReason!] ?? 0) + 1;
        if (m.confirmed) conf++;
        if (m.rejection) rej++;
        if (!m.primary) shared++;
      }
      final upBrk = brk.values.where((b) => b.up).length;
      // ignore: avoid_print
      print('REAL $key n=${d.length} langkah=$steps sweep_relevan=${latest.length} status_akhir=$st gagal=$fr pernah_terkonfirmasi=$conf '
          'rejection=$rej sweep_terkonfirmasi=$conf konfirmasi_independen=${confAll.length} sweep_berbagi_konfirmasi=$shared breakout=${brk.length}(atas=$upBrk bawah=${brk.length - upBrk}) '
          'bukti_berubah=$subsetViol [${sw.elapsed.inSeconds}s]');
      var shown = 0;
      for (final m in latest.values) {
        if (shown++ >= 4) break;
        // ignore: avoid_print
        print('  CONTOH $key ${m.id} ${m.high ? "sweep-atas" : "sweep-bawah"} ${m.kind} rej=${m.rejection} grade=${m.grade} '
            '${[for (final e in m.events) "${e.status.code}@${e.knownIdx}"].join(" > ")}${m.failReason != null ? " (${m.failReason})" : ""}');
      }
      for (final v in viol.take(5)) {
        // ignore: avoid_print
        print('  BEDA-PREFIX $key $v');
      }
      expect(subsetViol, 0, reason: viol.take(5).join('\n'));
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
