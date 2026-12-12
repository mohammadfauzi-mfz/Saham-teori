// H3.3.2 fixture sintetis untuk pagination/validasi. TANPA jaringan, TANPA data Deriv.
// Server palsu meniru perilaku yang terbukti pada diagnostik H3.3.1: bucket pada `end` terpotong, `end` tepat di grid memberi stub datar,
// awal jendela off-grid memberi stub tick tunggal, ukuran halaman dibatasi.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/pagination.dart';
import 'research/series_qa.dart';

const _step = 900;
const _b = 1800000000 - (1800000000 % 900); // epoch grid dasar

RawCandle rc(int slot, double o, double h, double l, double c) => RawCandle(_b + slot * _step, o, h, l, c);

/// Seri benar (grid, tanpa gap) dengan sedikit candle datar sah.
List<RawCandle> truthSeries(int n, {Set<int> skip = const {}, Set<int> flat = const {}, int seed = 5}) {
  final r = math.Random(seed);
  final out = <RawCandle>[];
  var p = 1000.0;
  for (var i = 0; i < n; i++) {
    if (skip.contains(i)) continue;
    final o = p, c = p + (r.nextDouble() - 0.5) * 4;
    final hi = math.max(o, c) + r.nextDouble() * 2, lo = math.min(o, c) - r.nextDouble() * 2;
    out.add(flat.contains(i) ? rc(i, o, o, o, o) : rc(i, o, hi, lo, c));
    p = flat.contains(i) ? o : c;
  }
  return out;
}

class FakeServer {
  final List<RawCandle> truth;
  final int count;
  final bool stubStart;
  final List<Object> log = [];
  FakeServer(this.truth, {this.count = 400, this.stubStart = false});
  RawCandle _trunc(RawCandle c) => RawCandle(c.epoch, c.o, c.h, c.l, (c.o + c.c) / 2); // close berubah, tetap valid
  Future<RawPage> call(Object end) async {
    log.add(end);
    final endE = end == 'latest' ? truth.last.epoch + 2 * _step : end as int;
    var cs = [for (final c in truth) if (c.epoch <= endE) c];
    if (cs.isEmpty) return RawPage(end, const []);
    if (end != 'latest') {
      final last = cs.last;
      if (endE == last.epoch) {
        cs[cs.length - 1] = RawCandle(last.epoch, last.o, last.o, last.o, last.o); // stub datar di slot grid
      } else if (endE < last.epoch + _step) {
        cs[cs.length - 1] = _trunc(last); // bucket pada end terpotong
      }
    }
    final take = stubStart ? count - 1 : count;
    cs = cs.length > take ? cs.sublist(cs.length - take) : cs;
    if (stubStart && cs.length == take) {
      final f = cs.first;
      cs = [RawCandle(f.epoch - 1, f.o, f.o, f.o, f.o), ...cs];
    }
    return RawPage(end, cs);
  }
}

List<int> ep(MergeResult m) => [for (final c in m.candles) c.t.millisecondsSinceEpoch ~/ 1000];
String key(MergeResult m) => '${m.report.summary()}|${m.candles.map((c) => '${c.t.millisecondsSinceEpoch}:${c.o}:${c.h}:${c.l}:${c.c}').join(',')}';

void expectEqualsTruth(MergeResult m, List<RawCandle> truth) {
  final t = {for (final c in truth) c.epoch: c};
  final e = ep(m);
  expect(e.toSet().length, e.length, reason: 'tidak ada duplikat');
  for (var i = 1; i < e.length; i++) {
    expect(e[i] > e[i - 1], isTrue);
  }
  for (final c in m.candles) {
    final x = t[c.t.millisecondsSinceEpoch ~/ 1000];
    expect(x, isNotNull, reason: 'tidak ada candle buatan/interpolasi');
    expect([c.o, c.h, c.l, c.c], [x!.o, x.h, x.l, x.c], reason: 'OHLC sama persis dengan sumber');
  }
}

void main() {
  final truth = truthSeries(1500);

  test('D1 candle lengkap muncul pada dua halaman overlap; hasil = sumber tanpa tepi seri', () async {
    final s = FakeServer(truth);
    final m = await fetchValidated(s.call, maxPages: 20);
    expect(m.report.ok, isTrue, reason: m.report.summary());
    expect(m.report.pages, greaterThan(3));
    expect(m.report.duplicateVersions, greaterThan(0));
    expectEqualsTruth(m, truth);
    expect(ep(m), [for (final c in truth.sublist(1, truth.length - 1)) c.epoch]); // tepi seri tertua/terbaru dikecualikan
    expect(m.report.excluded.map((e) => e.reason).toSet(), {'tepi_halaman_tanpa_versi_interior'});
    expect(m.report.termination, isNot('batas_halaman'));
  });

  test('D2 candle terakhir halaman terpotong tidak dipilih; versi interior dipakai dan beda tepi dilaporkan', () async {
    final s = FakeServer(truth);
    final m = await fetchValidated(s.call, maxPages: 20);
    expect(m.report.edgeDiffs, isNotEmpty);
    for (final d in m.report.edgeDiffs) {
      final tc = truth.firstWhere((c) => c.epoch == d.epoch);
      expect(d.edge.c, isNot(tc.c));
      expect(d.chosen.c, tc.c);
    }
    expectEqualsTruth(m, truth);
  });

  test('D3 candle pertama halaman berikutnya berupa stub off-grid: dikecualikan, dicatat, tidak digeser', () async {
    final s = FakeServer(truth, stubStart: true);
    final m = await fetchValidated(s.call, maxPages: 20);
    expect(m.report.ok, isTrue, reason: m.report.summary());
    final off = m.report.excluded.where((e) => e.reason == 'off_grid').toList();
    expect(off, isNotEmpty);
    for (final e in off) {
      expect(e.epoch % _step, isNot(0));
      expect(e.candle, isNotNull);
      expect(ep(m).contains(e.epoch), isFalse);
      expect(ep(m).contains(e.epoch + 1), isTrue); // grid sebenarnya tetap ada sebagai candle asli (tidak digeser)
    }
    expectEqualsTruth(m, truth);
  });

  test('D4 dua versi interior berbeda OHLC: konflik, validasi gagal, tidak dipilih diam-diam', () {
    final a = RawPage(0, [for (var i = 0; i < 10; i++) rc(i, 10, 12, 9, 11)]);
    final b = RawPage(0, [for (var i = 5; i < 15; i++) rc(i, 10, 12, 9, i == 8 ? 10.5 : 11)]);
    final m = mergePages([a, b]);
    expect(m.report.conflicts.length, 1);
    expect(m.report.conflicts.first.epoch, _b + 8 * _step);
    expect(m.report.conflicts.first.versions.length, 2);
    expect(m.report.ok, isFalse);
    expect(m.report.failures.any((f) => f.startsWith('konflik_ohlc_interior')), isTrue);
    expect(ep(m).contains(_b + 8 * _step), isFalse);
  });

  test('D5 timestamp off-grid dicatat dengan OHLC, tidak masuk seri kanonik, tidak digeser', () {
    final cs = [for (var i = 0; i < 6; i++) rc(i, 10, 12, 9, 11)];
    final off = RawCandle(_b + 3 * _step + 17, 5, 6, 4, 5.5);
    final m = mergePages([RawPage(0, [...cs.sublist(0, 3), off, ...cs.sublist(3)])]);
    final e = m.report.excluded.where((x) => x.reason == 'off_grid').single;
    expect(e.epoch, off.epoch);
    expect([e.candle!.o, e.candle!.h, e.candle!.l, e.candle!.c], [5, 6, 4, 5.5]);
    expect(ep(m).any((x) => x % _step != 0), isFalse);
    expect(m.candles.length, 4); // 6 grid, tepi pertama dan terakhir dikecualikan
  });

  test('D6 candle datar sah (interior) dipertahankan; datar hanya di tepi dikecualikan', () async {
    final tr = truthSeries(1500, flat: {700});
    final m = await fetchValidated(FakeServer(tr).call, maxPages: 20);
    expect(m.report.ok, isTrue, reason: m.report.summary());
    expect(m.report.flatInterior, greaterThanOrEqualTo(1));
    final fc = tr[700];
    expect(m.candles.any((c) => c.t.millisecondsSinceEpoch ~/ 1000 == fc.epoch && c.o == c.h && c.h == c.l), isTrue);
    // datar hanya di tepi: halaman dengan stub datar pada slot grid terakhir
    final a = [for (var i = 0; i < 5; i++) rc(i, 10, 12, 9, 11)];
    final p = RawPage(0, [...a, rc(5, 10, 10, 10, 10)]);
    final m2 = mergePages([p]);
    expect(m2.report.flatEdgeOnly, 1);
    expect(m2.report.excluded.any((e) => e.epoch == _b + 5 * _step && e.reason == 'tepi_halaman_tanpa_versi_interior'), isTrue);
  });

  test('D7 gap M15 terjelaskan (daftar disetujui) lolos dan alasannya dicatat', () async {
    final skip = {for (var i = 600; i < 608; i++) i};
    final tr = truthSeries(1500, skip: skip);
    final pol = approvedGaps([
      [_b + 600 * _step, _b + 607 * _step]
    ], 'uji_disetujui');
    final m = await fetchValidated(FakeServer(tr).call, maxPages: 20, gapPolicy: pol);
    expect(m.report.ok, isTrue, reason: m.report.summary());
    final g = m.report.gaps.single;
    expect(g.slots, 8);
    expect(g.reason, 'uji_disetujui');
    expectEqualsTruth(m, tr); // tidak ada interpolasi mengisi gap
  });

  test('D8 gap M15 belum terjelaskan menggagalkan validasi', () async {
    final tr = truthSeries(1500, skip: {for (var i = 600; i < 608; i++) i});
    final m = await fetchValidated(FakeServer(tr).call, maxPages: 20);
    expect(m.report.ok, isFalse);
    expect(m.report.unexplainedGaps, 1);
    expect(m.report.failures.any((f) => f.startsWith('gap_belum_terjelaskan')), isTrue);
    expect(m.candles.length, lessThan(tr.length)); // tidak diisi
  });

  test('D8b kebijakan FX: akhir pekan dan jeda harian terjelaskan; libur khusus tidak', () {
    int e(int y, int mo, int d, int h, int mi) => DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch ~/ 1000;
    List<int> slots(int a, int b) => [for (var t = a; t < b; t += 900) t];
    expect(fxClosureGaps(slots(e(2026, 11, 20, 21, 0), e(2026, 11, 23, 0, 0))), 'akhir_pekan'); // Jum 21:00 -> Sen 00:00
    expect(fxClosureGaps(slots(e(2026, 11, 17, 21, 0), e(2026, 11, 17, 22, 0))), 'jeda_harian');
    expect(fxClosureGaps(slots(e(2026, 11, 16, 18, 45), e(2026, 11, 17, 0, 0))), isNull); // Sen 18:45 -> Sel 00:00
    expect(noKnownGaps(slots(e(2026, 11, 20, 21, 0), e(2026, 11, 23, 0, 0))), isNull);
  });

  test('D9 halaman kosong: berhenti, tidak ada seri valid', () async {
    final m = await fetchValidated((end) async => RawPage(end, const []));
    expect(m.report.termination, 'halaman_kosong');
    expect(m.candles, isEmpty);
    expect(m.report.ok, isFalse);
    expect(m.report.failures, contains('seri_kosong'));
  });

  test('D10 halaman berulang: berhenti tanpa loop tak hingga dan tanpa duplikasi', () async {
    var calls = 0;
    final page = [for (var i = 0; i < 20; i++) rc(i, 10, 12, 9, 11)];
    final m = await fetchValidated((end) async {
      calls++;
      return RawPage(end, page);
    }, maxPages: 50);
    expect(calls, 2);
    expect(m.report.termination, 'halaman_berulang');
    expect(m.report.repeatedPages, 1);
    expect(m.report.pages, 1);
    expect(ep(m).toSet().length, ep(m).length);
    // halaman berbeda tetapi tanpa kemajuan
    var n = 0;
    final m2 = await fetchValidated((end) async {
      n++;
      return RawPage(end, [for (var i = 0; i < 20; i++) rc(i, 10, 12, 9 - (n % 2 == 0 ? 0.0 : 0.5), 11)]);
    }, maxPages: 50);
    expect(n, lessThanOrEqualTo(3));
    expect(m2.report.termination, anyOf('tanpa_kemajuan', 'halaman_berulang'));
  });

  test('D11 batas jumlah halaman dipatuhi', () async {
    final m = await fetchValidated(FakeServer(truth, count: 100).call, maxPages: 5);
    expect(m.report.pages, 5);
    expect(m.report.termination, 'batas_halaman');
    expect(m.report.ok, isTrue, reason: m.report.summary());
    expectEqualsTruth(m, truth);
    final e = ep(m);
    expect(e.length, greaterThan(300));
    for (var i = 1; i < e.length; i++) {
      expect(e[i] - e[i - 1], _step); // tanpa lubang
    }
  });

  test('D12 hasil akhir deterministik meski urutan halaman berubah', () async {
    final s = FakeServer(truth, stubStart: true, count: 300);
    final src = <RawPage>[];
    Object end = 'latest';
    for (var i = 0; i < 5; i++) {
      final p = await s.call(end);
      src.add(p);
      final g = [for (final c in p.candles) if (c.epoch % _step == 0) c.epoch];
      end = g[2] + _step - 1;
    }
    final base = key(mergePages(src));
    final r = math.Random(11);
    for (var k = 0; k < 12; k++) {
      final sh = [...src]..shuffle(r);
      expect(key(mergePages(sh)), base);
      expect(key(mergePages([...sh, sh.first])), key(mergePages(sh)).replaceFirst('berulang=0', 'berulang=1')); // halaman duplikat tidak mengubah seri
    }
  });

  test('overlap halaman kurang (tidak ada irisan 3 candle) menggagalkan validasi', () {
    final a = RawPage(0, [for (var i = 0; i < 10; i++) rc(i, 10, 12, 9, 11)]);
    final b = RawPage(0, [for (var i = 20; i < 30; i++) rc(i, 10, 12, 9, 11)]);
    final m = mergePages([a, b]);
    expect(m.report.ok, isFalse);
    expect(m.report.failures.any((f) => f.startsWith('overlap_halaman_kurang')), isTrue);
    expect(m.report.failures.any((f) => f.startsWith('gap_belum_terjelaskan')), isTrue);
  });

  test('OHLC tidak valid tidak lolos', () {
    final bad = RawCandle(_b + 2 * _step, 10, 9, 11, 10); // high < low
    final m = mergePages([RawPage(0, [rc(0, 10, 12, 9, 11), rc(1, 10, 12, 9, 11), bad, rc(3, 10, 12, 9, 11), rc(4, 10, 12, 9, 11)])]);
    expect(m.report.ok, isFalse);
    expect(m.report.excluded.any((e) => e.reason == 'ohlc_tidak_valid'), isTrue);
  });

  group('overlap dengan data beku (tanpa toleransi)', () {
    Candle cd(int e, double o, double h, double l, double c) => Candle(DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true), o, h, l, c, 0);
    test('stub beku dan candle yang mendahuluinya dikecualikan dengan alasan; sisanya cocok', () {
      final fresh = [for (final c in truth.sublist(0, 1300)) cd(c.epoch, c.o, c.h, c.l, c.c)];
      final frozen = <Candle>[];
      for (var i = 0; i < 1300; i++) {
        final c = truth[i];
        if (i == 500) {
          frozen.add(cd(c.epoch, c.o, c.h, c.l, c.c + 0.01)); // candle terpotong sebelum stub
          frozen.add(cd(truth[i + 1].epoch - 1, 1, 1, 1, 1)); // stub off-grid
          continue;
        }
        frozen.add(cd(c.epoch, c.o, c.h, c.l, c.c));
      }
      final r = compareOverlapValidated(frozen, fresh);
      expect(r.excluded.length, 2);
      expect(r.excluded.keys, contains(truth[500].epoch));
      expect(r.excluded.keys, contains(truth[501].epoch - 1));
      expect(r.excluded.values.every((v) => v.isNotEmpty), isTrue);
      expect(r.mismatched, isEmpty);
      expect(r.matched, 1299);
      expect(r.feasible(1000), isTrue);
      expect(r.feasible(1300), isFalse);
    });
    test('perbedaan OHLC yang tidak dapat dijelaskan tetap dilaporkan sebagai tidak cocok; tanpa toleransi', () {
      final fresh = [for (final c in truth.sublist(0, 1200)) cd(c.epoch, c.o, c.h, c.l, c.c)];
      final frozen = [for (final c in truth.sublist(0, 1200)) cd(c.epoch, c.o, c.h, c.l, c.c)];
      frozen[700] = cd(truth[700].epoch, truth[700].o, truth[700].h, truth[700].l, truth[700].c + 1e-9);
      final r = compareOverlapValidated(frozen, fresh);
      expect(r.mismatched, [truth[700].epoch]);
      expect(r.matched, 1199);
      expect(r.excluded, isEmpty);
    });
    test('kurang dari 1.000 candle valid: tidak layak (ambang tidak diturunkan)', () {
      final fresh = [for (final c in truth.sublist(0, 999)) cd(c.epoch, c.o, c.h, c.l, c.c)];
      final r = compareOverlapValidated(fresh, fresh);
      expect(r.feasible(1000), isFalse);
      expect(r.validUsed, 999);
    });
  });

  test('runner count/freeze memakai pagination tervalidasi, bukan fetch lama', () {
    for (final f in ['tools/h3_count_test.dart', 'tools/h3_freeze_test.dart']) {
      final s = File(f).readAsStringSync();
      expect(s.contains('fetchCandlesValidated'), isTrue, reason: f);
      expect(s.contains('fetchCandlePages'), isFalse, reason: f);
    }
  });
}

