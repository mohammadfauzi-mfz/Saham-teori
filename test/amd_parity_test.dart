import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_params.dart';
import 'package:saham_teori/data.dart' show Candle, ivDur;

// UJI PARITAS Dart vs prototipe Python (docs/amd/parity). Data: Deriv beku (XAUUSD/BTCUSD), M5 + agregasi M15/H1/H4.
// Bandingkan SETIAP range berdasarkan id + semua field (bukan hanya jumlah). Tanpa tuning; parameter = default AmdParams.
const _dir = 'test/amd_parity_data';
const _series = [
  'XAUUSD_M5', 'XAUUSD_M15', 'XAUUSD_H1', 'XAUUSD_H4',
  'BTCUSD_M5', 'BTCUSD_M15', 'BTCUSD_H1', 'BTCUSD_H4',
];

List<int> _gunzip(String path) => gzip.decode(File(path).readAsBytesSync());

int _fnv(List<int> b) {
  var h = 0xcbf29ce484222325; // wrap 64-bit pada Dart VM
  for (final x in b) {
    h = (h ^ x) * 0x100000001b3;
  }
  return h;
}

class _Data {
  final List<Candle> d;
  final Map<String, dynamic> man;
  final List<dynamic> exp;
  final String tf;
  _Data(this.d, this.man, this.exp, this.tf);
}

final Map<String, dynamic> _manifest = jsonDecode(File('$_dir/manifest.json').readAsStringSync()) as Map<String, dynamic>;
final _cache = <String, _Data>{};

_Data _load(String key) => _cache.putIfAbsent(key, () {
      final m = (_manifest['series'] as Map<String, dynamic>)[key] as Map<String, dynamic>;
      final raw = _gunzip('$_dir/$key.csv.gz');
      final h = _fnv(raw);
      final chk = ((h >>> 32) & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0') + (h & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
      expect(chk, m['fnv1a64'], reason: 'checksum data $key');
      final d = <Candle>[];
      for (final line in utf8.decode(raw).split('\n')) {
        if (line.isEmpty) continue;
        final p = line.split(',');
        d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]),
            double.parse(p[3]), double.parse(p[4]), 0));
      }
      expect(d.length, m['n'], reason: 'jumlah candle $key');
      expect(d.first.t.millisecondsSinceEpoch ~/ 1000, m['firstT']);
      expect(d.last.t.millisecondsSinceEpoch ~/ 1000, m['lastT']);
      final exp = jsonDecode(utf8.decode(_gunzip('$_dir/exp_$key.json.gz'))) as List<dynamic>;
      expect(exp.length, m['ranges'], reason: 'jumlah range acuan $key');
      return _Data(d, m, exp, m['tf'] as String);
    });

List<AmdRange> _all(AmdAccResult r) => [...r.ended, if (r.active != null) r.active!];

const _tolFields = ['atrRef', 'widthAtr', 'compression', 'drift']; // turunan float: toleransi relatif 1e-9 (urutan penjumlahan Python vs Dart)

/// Daftar perbedaan (kosong = identik) antara satu range Dart dan acuan Python.
List<String> _diff(AmdRange r, Map<String, dynamic> e, int n) {
  final out = <String>[];
  void eq(String k, Object? a, Object? b) {
    if (a != b) out.add('$k dart=$a py=$b');
  }

  eq('id', r.id, e['id']);
  eq('startIdx', r.startIdx, e['startIdx']);
  eq('detectedIdx', r.detectedIdx, e['detectedIdx']);
  eq('hi', r.hi, e['hi']);
  eq('lo', r.lo, e['lo']);
  eq('status', r.status.name, e['status']);
  eq('touchesHi', r.touchesHi, e['touchesHi']);
  eq('touchesLo', r.touchesLo, e['touchesLo']);
  eq('confirmedIdx', r.confirmedIdx, e['confirmedIdx']);
  eq('endIdx', r.endIdx, e['endIdx']);
  eq('breachIdx', r.breachIdx, e['breachIdx']);
  eq('endReason', r.endReason, e['endReason']);
  eq('probes', r.probes, e['probes']);
  eq('expansions', r.expansions, e['expansions']);
  eq('midCross', r.midCross, e['midCross']);
  eq('bars', (r.endIdx ?? n - 1) - r.startIdx + 1, e['bars']);
  final m = {'atrRef': r.atrRef, 'widthAtr': r.widthAtr, 'compression': r.compression, 'drift': r.drift};
  for (final k in _tolFields) {
    final a = m[k]!, b = (e[k] as num).toDouble();
    if ((a - b).abs() > 1e-9 * (b.abs() > 1 ? b.abs() : 1)) out.add('$k dart=$a py=$b');
  }
  return out;
}

void main() {
  final rows = <String>[];
  var totalDiff = 0;

  test('fingerprint parameter Dart == Python', () {
    expect(const AmdParams().fingerprint, _manifest['params']);
  });

  for (final key in _series) {
    test('paritas $key: setiap range identik (id + semua field)', () {
      final x = _load(key);
      final res = amdAccumulation(x.d, tf: x.tf);
      final got = _all(res);
      final exp = x.exp;
      final byId = <String, Map<String, dynamic>>{for (final e in exp) e['id'] as String: e as Map<String, dynamic>};
      var ident = 0, differ = 0, missingPy = 0;
      final examples = <String>[];
      final seen = <String>{};
      for (final r in got) {
        seen.add(r.id);
        final e = byId[r.id];
        if (e == null) {
          missingPy++;
          if (examples.length < 5) examples.add('hanya Dart: ${r.id}');
          continue;
        }
        final df = _diff(r, e, x.d.length);
        if (df.isEmpty) {
          ident++;
        } else {
          differ++;
          if (examples.length < 5) examples.add('${r.id}: ${df.join('; ')}');
        }
      }
      final missingDart = byId.keys.where((k) => !seen.contains(k)).length;
      // urutan juga harus sama
      var orderOk = got.length == exp.length;
      for (var i = 0; orderOk && i < got.length; i++) {
        if (got[i].id != exp[i]['id']) orderOk = false;
      }
      final reasons = <String, int>{};
      for (final r in got) {
        final k = r.endReason ?? 'aktif';
        reasons[k] = (reasons[k] ?? 0) + 1;
      }
      final conf = got.where((r) => r.confirmedIdx != null).length;
      final bad = differ + missingPy + missingDart + (orderOk ? 0 : 1);
      totalDiff += bad;
      rows.add('PARITAS $key n=${x.d.length} py=${exp.length} dart=${got.length} identik=$ident beda=$differ hanyaDart=$missingPy '
          'hanyaPy=$missingDart urutan=${orderOk ? "sama" : "BEDA"} confirmed=$conf alasan=$reasons');
      // ignore: avoid_print
      print(rows.last);
      for (final s in examples) {
        // ignore: avoid_print
        print('  CONTOH BEDA $key: $s');
      }
      expect(bad, 0, reason: examples.join('\n'));
    });
  }

  // ---- C. aturan developMaxBars + invarian (data nyata) ----
  for (final key in _series) {
    test('invarian developMaxBars/gap/pelepasan $key', () {
      final x = _load(key);
      final p = const AmdParams();
      final dur = ivDur(x.tf);
      final res = amdAccumulation(x.d, tf: x.tf);
      final rs = _all(res);
      var prevBlock = -1;
      for (final r in rs) {
        // awal range sesudah cooldown range sebelumnya (tidak ada status yang menahan)
        expect(r.startIdx > prevBlock, true, reason: '${r.id} mulai ${r.startIdx} <= blok sebelumnya $prevBlock');
        if (r.endReason == 'unconfirmed') {
          expect(r.confirmedIdx, null, reason: 'unconfirmed tapi pernah confirmed: ${r.id}');
          expect(r.endIdx! - r.detectedIdx, p.developMaxBars, reason: r.id);
        }
        if (r.confirmedIdx != null) {
          // CONFIRMED tidak terkena aturan kedaluwarsa DEVELOPING
          expect(r.endReason == 'unconfirmed', false, reason: r.id);
        }
        if (r.status == AmdAccStatus.developing) {
          expect((x.d.length - 1) - r.detectedIdx < p.developMaxBars, true, reason: 'DEVELOPING aktif kedaluwarsa ${r.id}');
        }
        // gap: hanya alasan 'gap' yang boleh berakhir pada loncatan waktu; tidak ada loncatan di dalam range
        final last = r.endIdx ?? (x.d.length - 1);
        final from = r.startIdx - p.baseBars - 1; // jendela + baseline harus berurutan
        for (var j = from + 1; j <= last; j++) {
          if (j < 1) continue;
          final isGap = x.d[j].t.difference(x.d[j - 1].t) != dur;
          if (isGap) {
            expect(r.endReason == 'gap' && j == last, true, reason: 'gap di dalam range ${r.id} idx $j');
          }
        }
        if (r.endReason == 'gap') {
          expect(x.d[r.endIdx!].t.difference(x.d[r.endIdx! - 1].t) != dur, true, reason: r.id);
        }
        prevBlock = r.breachIdx ?? r.endIdx ?? prevBlock;
        if (r.endIdx == null) prevBlock = r.startIdx;
      }
    });
  }

  // ---- prefix + poison pada data nyata ----
  for (final key in ['XAUUSD_M15', 'BTCUSD_M15', 'BTCUSD_H1', 'BTCUSD_H4', 'XAUUSD_M5']) {
    test('prefix + poison data nyata $key', () {
      final x = _load(key);
      final full = amdAccumulation(x.d, tf: x.tf);
      final n = x.d.length;
      final pts = [n ~/ 5, n ~/ 3, n ~/ 2, (n * 2) ~/ 3, (n * 9) ~/ 10];
      for (final a in pts) {
        final pre = amdAccumulation(x.d, tf: x.tf, asOf: a);
        // range berakhir sampai asOf harus identik dengan hasil penuh
        final fe = full.ended.where((r) => r.endIdx! <= a).map((r) => jsonEncode(r.toMap())).toList();
        expect(pre.ended.map((r) => jsonEncode(r.toMap())).toList(), fe, reason: 'ended prefix $key asOf=$a');
        // aktif: id & awal sama dengan range penuh yang mencakup a
        final cover = _all(full).where((r) => r.startIdx <= a && (r.endIdx == null || r.endIdx! > a) && r.detectedIdx <= a).toList();
        if (pre.active == null) {
          expect(cover.isEmpty, true, reason: 'aktif hilang $key asOf=$a');
        } else {
          expect(cover.length, 1, reason: '$key asOf=$a');
          expect(pre.active!.id, cover.first.id);
          expect(pre.active!.detectedIdx, cover.first.detectedIdx);
        }
        // poison: ubah semua candle SESUDAH asOf -> hasil tak boleh berubah
        final poisoned = [
          ...x.d.sublist(0, a + 1),
          for (final c in x.d.sublist(a + 1)) Candle(c.t, c.o * 3, c.h * 5, c.l * 0.1, c.c * 0.5, 0),
        ];
        final po = amdAccumulation(poisoned, tf: x.tf, asOf: a);
        expect(jsonEncode(po.toMap()), jsonEncode(pre.toMap()), reason: 'poison $key asOf=$a');
      }
    });
  }

  tearDownAll(() {
    // ignore: avoid_print
    print('RINGKAS PARITAS: total_beda=$totalDiff dari ${_series.length} seri');
    for (final r in rows) {
      // ignore: avoid_print
      print(r);
    }
  });
}
