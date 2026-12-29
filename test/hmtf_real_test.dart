// Hybrid MTF pada data nyata (fixture XAUUSD/BTCUSD H4/H1/M15/M5): tidak melempar, deterministik, urutan waktu rantai benar (tanpa look-ahead),
// level hanya pada ENTRY CONFIRMED, dan hasil analyzeSmc tidak berubah oleh engine.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';
import 'package:saham_teori/smc.dart';

List<Candle> load(String key) {
  final raw = utf8.decode(gzip.decode(File('test/amd_parity_data/$key.csv.gz').readAsBytesSync()));
  final d = <Candle>[];
  for (final line in raw.split('\n')) {
    if (line.isEmpty) continue;
    final p = line.split(',');
    d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0));
  }
  return d;
}

String fp(Smc? s) => s == null ? 'null' : '${s.allBreaks.length}|${s.obs.length}|${s.hist.length}|${s.fvgs.length}|${s.trend}|${s.allBreaks.fold<double>(0, (a, b) => a + b.p)}';

void main() {
  for (final sym in ['XAUUSD', 'BTCUSD']) {
    for (final pr in hmtfPresets) {
      test('$sym ${pr.name}: berjalan, deterministik, tanpa look-ahead', () {
        final tfk = {'4h': 'H4', '60m': 'H1', '15m': 'M15', '5m': 'M5'};
        final bd = load('${sym}_${tfk[pr.biasTf]}'), sd = load('${sym}_${tfk[pr.setupTf]}'), ed = load('${sym}_${tfk[pr.entryTf]}');
        final bs = analyzeSmc(bd), ss = analyzeSmc(sd), es = analyzeSmc(ed);
        final before = [fp(bs), fp(ss), fp(es)];
        final inp = HmtfInput(sym, pr, const HmtfParams(), bd, sd, ed, bs, ss, es);
        final r1 = hmtfAnalyze(inp), r2 = hmtfAnalyze(inp);
        expect(r1.state, r2.state);
        expect(r1.reason, r2.reason);
        expect(r1.setups.map((s) => s.id).toList(), r2.setups.map((s) => s.id).toList());
        expect([fp(analyzeSmc(bd)), fp(analyzeSmc(sd)), fp(analyzeSmc(ed))], before, reason: 'mesin SMC tidak berubah');
        expect(r1.setups.map((s) => s.id).toSet().length, r1.setups.length, reason: 'ID setup unik');
        for (final s in r1.setups) {
          expect(s.sweep.knownT.isAfter(s.bos.knownT), isFalse);
          expect(s.bos.knownT.isAfter(s.readyT), isFalse);
          if (s.retest != null) {
            expect(s.retest!.knownT.isBefore(s.readyT), isFalse, reason: 'retest sesudah setup siap');
            expect(s.retest!.t.isAfter(entryEnd(ed)), isFalse);
          }
          if (s.choch != null) {
            expect(s.retest, isNotNull);
            expect(s.choch!.t.isAfter(s.retest!.t), isTrue, reason: 'CHoCH sesudah retest');
            expect(s.choch!.bull, s.bull);
          }
          if (s.state == HmtfState.entryConfirmed) {
            expect(s.entry, isNotNull);
            expect(s.sl, isNotNull);
            expect(s.bull ? s.sl!.price < s.entry!.price : s.sl!.price > s.entry!.price, isTrue, reason: 'SL di sisi yang benar');
            if (s.tp1 != null) expect(s.bull ? s.tp1!.price > s.entry!.price : s.tp1!.price < s.entry!.price, isTrue);
          } else {
            expect(s.entry == null && s.sl == null && s.tp1 == null && s.tp2 == null, isTrue, reason: 'level hanya saat ENTRY CONFIRMED (${s.state})');
          }
        }
        // tidak ada setup yang menggunakan data setelah akhir data entry
        // ignore: avoid_print
        print('HMTFREAL $sym ${pr.id} state=${hmtfStateName(r1.state)} setups=${r1.setups.length} confirmed=${r1.setups.where((s) => s.state == HmtfState.entryConfirmed).length}');
      });
    }
  }
}

DateTime entryEnd(List<Candle> d) => d.last.t;
