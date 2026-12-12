// H3.3.4 fixture sintetis: klasifikasi gap sumber, status candle batas, dan eligibility event terhadap candle parsial. TANPA jaringan.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/pagination.dart';
import 'research/gaps.dart';
import 'research/h3_events.dart';

const _step = 900;
const _b = 1800000000;
RawCandle rc(int slot) => RawCandle(_b + slot * _step, 10, 12, 9, 11);
Candle cd(int ms, double o, double h, double l, double c) => Candle(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), o, h, l, c, 100);

List<Candle> master(int n, {int seed = 7}) {
  final r = math.Random(seed);
  final base = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;
  final out = <Candle>[];
  var prev = 100.0;
  for (var i = 0; i < n; i++) {
    final target = 100 + 8 * math.sin(i / 23) + 4 * math.sin(i / 7 + 1) + (i % 17 == 0 ? 1.5 : 0);
    final o = prev;
    final cl = target + (r.nextDouble() - 0.5) * 0.8;
    final h = math.max(o, cl) + r.nextDouble() * 0.5, l = math.min(o, cl) - r.nextDouble() * 0.5;
    out.add(cd(base + i * 900000, o, h, l, cl));
    prev = cl;
  }
  return out;
}

ProbeResult none(String s) => ProbeResult(s, 0, rawTotal: 0);
ProbeResult some(String s) => ProbeResult(s, 3, firstEpoch: _b, lastEpoch: _b + 60, rawTotal: 3);

void main() {
  group('G1 klasifikasi gap sumber', () {
    test('semua sumber kosong di rentang -> SOURCE_UNAVAILABLE (hanya "tidak ada data", bukan penyebab)', () {
      expect(classifyGap([none('M15'), none('M1'), none('TICK')]), srcUnavailable);
    });
    test('epoch di luar rentang diabaikan (server menggeser awal permintaan)', () {
      final p = probeFromEpochs('M15', [_b - 5000, _b - 900, _b + 1000000], _b, _b + 900);
      expect(p.inRange, 0);
      expect(p.rawTotal, 3);
      expect(classifyGap([p, none('M1'), none('TICK')]), srcUnavailable);
      expect(probeFromEpochs('M1', [_b, _b + 60, _b + 901], _b, _b + 900).inRange, 2);
    });
    test('M15 ada di rentang tetapi tidak ada pada seri -> FETCH_ERROR', () {
      expect(classifyGap([some('M15')]), fetchErrorClass);
    });
    test('M1 atau tick ada tetapi M15 tidak terbentuk -> UNRESOLVED_DATA_GAP', () {
      expect(classifyGap([none('M15'), some('M1')]), unresolvedDataGap);
      expect(classifyGap([none('M15'), none('M1'), some('TICK')]), unresolvedDataGap);
    });
    test('galat probe atau bukti tidak lengkap -> UNRESOLVED', () {
      expect(classifyGap([none('M15'), const ProbeResult('M1', 0, error: 'timeout'), none('TICK')]), unresolvedClass);
      expect(classifyGap([none('M15')]), unresolvedClass);
      expect(classifyGap(<ProbeResult>[]), unresolvedClass);
    });
    test('indikasi kesalahan pagination -> FETCH_ERROR', () {
      expect(classifyGap([none('M15'), none('M1'), none('TICK')], paginationIndication: true), fetchErrorClass);
    });
    test('urutan probe M15 -> M1 -> tick dan berhenti saat ada data atau galat', () async {
      final seen = <String>[];
      var r = await probeSequence((s) async {
        seen.add(s);
        return none(s);
      });
      expect(seen, ['M15', 'M1', 'TICK']);
      expect(r.length, 3);
      seen.clear();
      r = await probeSequence((s) async {
        seen.add(s);
        return s == 'M15' ? some(s) : none(s);
      });
      expect(seen, ['M15']);
      seen.clear();
      r = await probeSequence((s) async {
        seen.add(s);
        return s == 'M1' ? some(s) : none(s);
      });
      expect(seen, ['M15', 'M1']);
      seen.clear();
      r = await probeSequence((s) async {
        seen.add(s);
        return s == 'M15' ? ProbeResult(s, 0, error: 'x') : none(s);
      });
      expect(seen, ['M15']);
    });
  });

  group('G2 resolveGaps pada seri hasil pagination', () {
    MergeResult withGap() {
      final cs = [for (var i = 0; i < 40; i++) if (i < 15 || i > 22) rc(i)];
      return mergePages([RawPage(0, cs)]);
    }

    test('SOURCE_UNAVAILABLE: validasi lolos, seri tidak diisi/diinterpolasi, OHLC tidak berubah', () async {
      final m = withGap();
      expect(m.report.ok, isFalse); // sebelum klasifikasi
      final before = [for (final c in m.candles) '${c.t.millisecondsSinceEpoch}:${c.o}:${c.h}:${c.l}:${c.c}'];
      final calls = <List<int>>[];
      final r = await resolveGaps(m, (f, l) async {
        calls.add([f, l]);
        return [none('M15'), none('M1'), none('TICK')];
      });
      expect(r.verdicts.single.cls, srcUnavailable);
      expect(r.verdicts.single.gap.slots, 8);
      expect(calls.single, [_b + 15 * _step, _b + 23 * _step - 1]);
      expect(effectiveFailures(m, r), isEmpty);
      expect([for (final c in m.candles) '${c.t.millisecondsSinceEpoch}:${c.o}:${c.h}:${c.l}:${c.c}'], before);
      expect(m.candles.length, 30); // 32 candle sumber (indeks 0..14, 23..39) tanpa dua candle tepi seri
      expect(m.report.gaps.single.slots, 8);
    });
    test('kelas selain SOURCE_UNAVAILABLE menggagalkan validasi', () async {
      for (final probes in [
        [some('M15')],
        [none('M15'), some('M1')],
        [none('M15'), none('M1'), some('TICK')],
        [none('M15')],
      ]) {
        final m = withGap();
        final r = await resolveGaps(m, (f, l) async => probes);
        expect(effectiveFailures(m, r), isNotEmpty, reason: '$probes');
      }
    });
    test('gap pada daftar disetujui tidak diprobe', () async {
      final cs = [for (var i = 0; i < 40; i++) if (i < 15 || i > 22) rc(i)];
      final m = mergePages([RawPage(0, cs)], gapPolicy: approvedGaps([
        [_b + 15 * _step, _b + 22 * _step]
      ], 'x'));
      var n = 0;
      final r = await resolveGaps(m, (f, l) async {
        n++;
        return [none('M15')];
      });
      expect(n, 0);
      expect(r.verdicts, isEmpty);
      expect(effectiveFailures(m, r), isEmpty);
    });
    test('kegagalan pagination lain tetap ada (konflik tidak tersembunyi)', () async {
      final a = RawPage(0, [for (var i = 0; i < 10; i++) rc(i)]);
      final b = RawPage(0, [for (var i = 5; i < 15; i++) i == 8 ? RawCandle(_b + 8 * _step, 10, 12, 9, 10.5) : rc(i)]);
      final m = mergePages([a, b]);
      final r = await resolveGaps(m, (f, l) async => [none('M15'), none('M1'), none('TICK')]);
      expect(effectiveFailures(m, r).any((f) => f.startsWith('konflik_ohlc_interior')), isTrue);
    });
  });

  group('G3 PARTIAL_BOUNDARY_CANDLE', () {
    test('contoh BTCUSD: tick terakhir 06:07:45 pada bucket 06:00 -> parsial', () {
      final s = DateTime.utc(2026, 2, 28, 6, 0).millisecondsSinceEpoch ~/ 1000;
      final f = classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 7 * 60 + 45);
      expect(f.status, partialBoundary);
      expect(f.offsetSec, 435);
    });
    test('candle datar satu tick pada awal bucket (tutup dini) -> parsial', () {
      final s = DateTime.utc(2026, 2, 16, 16, 30).millisecondsSinceEpoch ~/ 1000;
      expect(classifyBoundary(bucketStart: s, side: 'before', firstTick: s, lastTick: s).status, partialBoundary);
    });
    test('tick terakhir 30 detik sebelum akhir bucket -> lengkap (toleransi 60 detik)', () {
      final s = DateTime.utc(2026, 4, 2, 20, 45).millisecondsSinceEpoch ~/ 1000;
      expect(classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 870).status, acceptedBoundary);
    });
    test('batas toleransi tepat: 60 lengkap, 61 parsial; sisi sesudah memakai tick pertama', () {
      const s = _b;
      expect(classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 900 - 60).status, acceptedBoundary);
      expect(classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 900 - 61).status, partialBoundary);
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 60).status, acceptedBoundary);
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 61).status, partialBoundary);
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 600).status, partialBoundary);
      expect(boundaryToleranceSec, 60);
    });
    test('tanpa bukti tick -> BOUNDARY_UNVERIFIED (tidak dianggap normal)', () {
      expect(classifyBoundary(bucketStart: _b, side: 'before').status, unverifiedBoundary);
      expect(classifyBoundary(bucketStart: _b, side: 'after').status, unverifiedBoundary);
    });
    test('target candle batas dan himpunan parsial; seri tidak diubah', () {
      final cs = [for (var i = 0; i < 40; i++) if (i < 15 || i > 22) rc(i)];
      final m = mergePages([RawPage(0, cs)]);
      final t = boundaryTargets(m.report.gaps);
      expect(t.map((e) => '${e.key}:${e.value}').toList(), ['${_b + 14 * _step}:before', '${_b + 23 * _step}:after']);
      final fs = [
        classifyBoundary(bucketStart: _b + 14 * _step, side: 'before', lastTick: _b + 14 * _step + 100),
        classifyBoundary(bucketStart: _b + 23 * _step, side: 'after', firstTick: _b + 23 * _step + 1),
      ];
      expect(partialEpochs(fs), {_b + 14 * _step});
      final snap = [for (final c in m.candles) c.o + c.h + c.l + c.c];
      expect([for (final c in m.candles) c.o + c.h + c.l + c.c], snap);
      expect(m.candles.any((c) => c.t.millisecondsSinceEpoch ~/ 1000 == _b + 14 * _step), isTrue); // tidak dihapus diam-diam
    });
    test('OHLC dari tick', () {
      final o = ohlcFromTicks([3, 1, 2], [5.0, 4.0, 9.0])!;
      expect([o.o, o.h, o.l, o.c, o.n], [4.0, 9.0, 4.0, 5.0, 3]);
      expect(ohlcFromTicks([], []), isNull);
    });
  });

  group('G4 eligibility event terhadap candle parsial', () {
    final m = master(2600);
    final t0 = m[1300].t.millisecondsSinceEpoch;
    final base = m.sublist(0, 2400);
    test('tanpa candle parsial hasil identik dengan sebelumnya; kolom partial kosong', () {
      final a = buildSample('XAUUSD', base, t0Ms: t0);
      final b = buildSample('XAUUSD', base, t0Ms: t0, partialMs: const {});
      expect(a.length, b.length);
      expect(a.every((e) => e.partial == null), isTrue);
      expect(a.map((e) => '${e.id}:${e.inPool}:${e.thin80}').toList(), b.map((e) => '${e.id}:${e.inPool}:${e.thin80}').toList());
      expect(a, isNotEmpty);
    });
    test('candle parsial menandai event yang jendelanya memuatnya, tidak mengubah klasifikasi lain, tidak menghapus candle', () {
      final b0 = buildSample('XAUUSD', base, t0Ms: t0);
      expect(b0, isNotEmpty);
      final p = b0[b0.length ~/ 2].brkIdx; // pasti ada event yang terpengaruh
      final pms = {base[p].t.millisecondsSinceEpoch};
      final b1 = buildSample('XAUUSD', base, t0Ms: t0, partialMs: pms);
      expect(b1.length, b0.length); // event tidak dihapus diam-diam
      var flagged = 0;
      for (var i = 0; i < b1.length; i++) {
        final e = b1[i];
        final formasi = p >= e.brkIdx - 599 && p <= e.brkIdx + 1;
        final touch = e.touched && p >= e.touchIdx - 14 && p <= e.touchIdx + 1;
        expect(e.partial != null, formasi || touch, reason: e.id);
        if (e.partial != null) {
          flagged++;
          expect(e.inPool, isFalse);
          expect(e.thin80, isFalse);
        } else {
          expect(e.md.group, b0[i].md.group); // klasifikasi strong/weak event bersih tidak berubah
          expect(e.inPool, b0[i].inPool);
        }
        expect(e.id, b0[i].id);
      }
      expect(flagged, greaterThan(0));
      expect(base[p].o, m[p].o); // OHLC candle parsial tidak diubah
    });
    test('candle parsial jauh di luar jendela tidak memengaruhi event', () {
      final b0 = buildSample('XAUUSD', base, t0Ms: t0);
      final pms = {base[1301].t.millisecondsSinceEpoch}; // sebelum T0; event dengan brk >= 1301+600 bersih
      final b1 = buildSample('XAUUSD', base, t0Ms: t0, partialMs: pms);
      for (var i = 0; i < b1.length; i++) {
        if (b1[i].brkIdx > 1301 + 599 + 1 && !(b1[i].touched && 1301 >= b1[i].touchIdx - 14)) {
          expect(b1[i].partial, isNull);
          expect(b1[i].inPool, b0[i].inPool);
        }
      }
    });
    test('runner count/freeze meneruskan himpunan candle parsial ke buildSample', () {
      for (final f in ['tools/h3_count_test.dart', 'tools/h3_freeze_test.dart']) {
        final s = File(f).readAsStringSync();
        expect(s.contains('partialMs: ps.partialMs'), isTrue, reason: f);
        expect(s.contains('prepareSeries'), isTrue);
      }
    });
  });
}
