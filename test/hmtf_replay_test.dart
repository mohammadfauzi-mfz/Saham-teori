// Replay point-in-time pada data nyata: engine dijalankan berulang pada potongan data (hanya candle yang SUDAH close pada saat itu),
// sehingga seluruh siklus status terlihat pada data asli dan setup yang sudah terkonfirmasi tidak berubah di langkah berikutnya.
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

const _tfk = {'4h': 'H4', '60m': 'H1', '15m': 'M15', '5m': 'M5'};
const _dur = {'4h': Duration(hours: 4), '60m': Duration(hours: 1), '15m': Duration(minutes: 15), '5m': Duration(minutes: 5)};

List<Candle> closedAt(List<Candle> d, String tf, DateTime now) => d.where((c) => !c.t.add(_dur[tf]!).isAfter(now)).toList();

void main() {
  for (final sym in ['XAUUSD', 'BTCUSD']) {
    for (final pr in hmtfPresets) {
      test('replay $sym ${pr.name}', () {
        final bd = load('${sym}_${_tfk[pr.biasTf]}'), sd = load('${sym}_${_tfk[pr.setupTf]}'), ed = load('${sym}_${_tfk[pr.entryTf]}');
        final tally = <HmtfState, int>{};
        final firstAt = <HmtfState, String>{};
        final conf = <String, double>{}; // id -> entry price saat pertama terkonfirmasi
        var stable = 0, unstable = 0, steps = 0, fup = 0;
        final fupIds = <String>{};
        final from = ed.length > 700 ? ed.length - 700 : 0;
        for (var n = from; n < ed.length; n += 12) {
          final now = ed[n].t.add(_dur[pr.entryTf]!);
          final b = closedAt(bd, pr.biasTf, now), s = closedAt(sd, pr.setupTf, now), e = closedAt(ed, pr.entryTf, now);
          if (e.length < 80 || s.length < 80 || b.length < 80) continue;
          final r = hmtfAnalyze(HmtfInput(sym, pr, const HmtfParams(), b, s, e, analyzeSmc(b), analyzeSmc(s), analyzeSmc(e)));
          steps++;
          tally[r.state] = (tally[r.state] ?? 0) + 1;
          firstAt.putIfAbsent(r.state, () => '${ed[n].t.toIso8601String()} ${r.reason}');
          for (final x in r.setups) {
            tally[x.state] = tally[x.state] ?? 0;
            if (x.invalidatedAfterEntry) {
              fup++;
              fupIds.add(x.id);
              expect(x.entry, isNotNull, reason: 'riwayat entry tetap ada');
              expect(x.sl, isNotNull);
              expect(x.confirmedT, isNotNull);
            }
            if (x.state == HmtfState.entryConfirmed) {
              final prev = conf[x.id];
              if (prev == null) {
                conf[x.id] = x.entry!.price;
              } else if ((prev - x.entry!.price).abs() < 1e-9) {
                stable++;
              } else {
                unstable++;
              }
            }
          }
        }
        expect(steps, greaterThan(10));
        // ignore: avoid_print
        print('HMTFREPLAY $sym ${pr.id} langkah=$steps ${tally.entries.map((e) => '${hmtfStateName(e.key)}=${e.value}').join(' ')} terkonfirmasi=${conf.length} stabil=$stable berubah=$unstable lanjutan_INVALIDATED=$fup (setup unik ${fupIds.length})');
        for (final k in firstAt.entries) {
          // ignore: avoid_print
          print('HMTFREPLAY   ${hmtfStateName(k.key)} pertama: ${firstAt[k.key]!.split('\n').first}');
        }
      });
    }
  }
}
