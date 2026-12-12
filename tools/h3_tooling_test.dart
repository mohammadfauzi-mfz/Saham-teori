// Uji perangkat riset H3 (C1-C8). Hanya fixture sintetis/mainan; TANPA jaringan, TANPA data Deriv, TANPA data riil.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/series_io.dart';
import 'research/series_qa.dart';
import 'research/h3_events.dart';
import 'research/h3_count_report.dart';
import 'research/h3_outcome.dart';

const _step = 900000;
final _base = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;

Candle _c(int ms, double o, double h, double l, double c) => Candle(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), o, h, l, c, 100);

/// Seri sintetis deterministik (gelombang + derau + impuls), indeks global [from, to) pada grid 15 menit.
List<Candle> master(int n, {int seed = 7}) {
  final r = math.Random(seed);
  final out = <Candle>[];
  var prev = 100.0;
  for (var i = 0; i < n; i++) {
    final target = 100 + 8 * math.sin(i / 23) + 4 * math.sin(i / 7 + 1) + (i % 17 == 0 ? 1.5 : 0);
    final o = prev;
    final cl = target + (r.nextDouble() - 0.5) * 0.8;
    final h = math.max(o, cl) + r.nextDouble() * 0.5, l = math.min(o, cl) - r.nextDouble() * 0.5;
    out.add(_c(_base + i * _step, o, h, l, cl));
    prev = cl;
  }
  return out;
}

Set<String> ids(List<H3Event> e) => {for (final x in e) x.id};

void main() {
  final m = master(2600);
  final t0 = m[1300].t.millisecondsSinceEpoch;

  group('C1 filter T0 dan cut-off E', () {
    test('cutSeries: open < E dan candle berjalan dibuang', () {
      final eMs = m[500].t.millisecondsSinceEpoch;
      final now = m[499].t.millisecondsSinceEpoch + 400000; // candle 499 belum selesai
      final cut = cutSeries(m, eMs: eMs, nowMs: now, stepMs: _step);
      expect(cut.last.t.millisecondsSinceEpoch, m[498].t.millisecondsSinceEpoch);
      final cut2 = cutSeries(m, eMs: eMs, nowMs: eMs + 10 * _step, stepMs: _step);
      expect(cut2.length, 500);
      expect(cut2.every((c) => c.t.millisecondsSinceEpoch < eMs), isTrue);
    });
    test('inventoryOb: fromMs>=T0 dan brkMs>=T0', () {
      final inv = inventoryOb('XAUUSD', m.sublist(0, 2400), t0Ms: t0);
      expect(inv, isNotEmpty);
      expect(inv.every((e) => e.fromMs >= t0 && e.brkMs >= t0), isTrue);
      final all = inventoryOb('XAUUSD', m.sublist(0, 2400), t0Ms: 0);
      expect(ids(inv).difference(ids(all)), isEmpty);
      expect(all.length >= inv.length, isTrue);
    });
    test('coversT0 membutuhkan warm-up 600 candle', () {
      expect(coversT0(m, t0, _step), isTrue);
      expect(coversT0(m.sublist(800), t0, _step), isFalse);
      expect(coversT0(<Candle>[], t0, _step), isFalse);
    });
  });

  group('C2 identitas event lintas berkas', () {
    test('seri dengan offset awal dan akhir berbeda menghasilkan id yang sama', () {
      final a = m.sublist(0, 2400), b = m.sublist(300, 2600);
      final lim = m[2390].t.millisecondsSinceEpoch;
      final ia = {for (final e in inventoryOb('XAUUSD', a, t0Ms: t0)) if (e.brkMs < lim) e.id};
      final ib = {for (final e in inventoryOb('XAUUSD', b, t0Ms: t0)) if (e.brkMs < lim) e.id};
      expect(ia, isNotEmpty);
      expect(ia, ib);
      expect(ia.every((s) => RegExp(r'^XAUUSD\|15m\|[BS]\|\d+\|\d+$').hasMatch(s)), isTrue);
    });
  });

  group('C3 overlap timestamp + OHLC', () {
    test('overlap dihitung dan beda OHLC terdeteksi', () {
      final frozen = m.sublist(0, 1500), fresh = m.sublist(400, 2000);
      var r = compareOverlap(frozen, fresh);
      expect(r.overlap, 1100);
      expect(r.mismatches, 0);
      expect(r.feasible(1000), isTrue);
      expect(r.feasible(1101), isFalse);
      final mod = [...fresh];
      final c = mod[10];
      mod[10] = _c(c.t.millisecondsSinceEpoch, c.o, c.h + 0.01, c.l, c.c);
      r = compareOverlap(frozen, mod);
      expect(r.mismatches, 1);
    });
    test('candle beku yang hilang pada seri baru terdeteksi', () {
      final fresh = [...m.sublist(400, 2000)]..removeAt(100);
      final r = compareOverlap(m.sublist(0, 1500), fresh);
      expect(r.onlyFrozenInRange, 1);
      expect(r.overlap, 1099);
    });
    test('tanpa irisan atau seri kosong: tidak layak', () {
      expect(compareOverlap(m.sublist(0, 100), m.sublist(500, 700)).feasible(1000), isFalse);
      expect(compareOverlap(m, <Candle>[]).overlap, 0);
    });
    test('kualitas data', () {
      expect(seriesQuality(m, 900).ok, isTrue);
      final bad = [...m];
      bad[5] = _c(bad[5].t.millisecondsSinceEpoch, 1, 0.5, 2, 1);
      expect(seriesQuality(bad, 900).ok, isFalse);
      final dup = [...m.sublist(0, 10), m[9]];
      expect(seriesQuality(dup, 900).nonMono, 1);
    });
  });

  group('C4 SHA-256 dan freeze tanpa overwrite', () {
    test('vektor uji baku', () {
      expect(sha256Hex(utf8.encode('abc')), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(sha256Hex(<int>[]), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256Hex(utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')), '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1');
    });
    test('csv bolak-balik dan gzip', () {
      final sub = m.sublist(0, 50);
      final back = parseCandlesCsv(gunzipText(gzipText(candlesToCsv(sub))));
      expect(back.length, 50);
      for (var i = 0; i < 50; i++) {
        expect(back[i].t, sub[i].t);
        expect([back[i].o, back[i].h, back[i].l, back[i].c], [sub[i].o, sub[i].h, sub[i].l, sub[i].c]);
      }
    });
    test('writeFrozen: manifest cocok dan tidak menimpa', () {
      final tmp = Directory.systemTemp.createTempSync('h3frz');
      final d = '${tmp.path}/beku';
      final files = {'a.bin': utf8.encode('abc'), 'b.bin': <int>[1, 2, 3]};
      final man = writeFrozen(d, files, {'k': 'v'});
      expect(File('$d/SHA256SUMS').readAsStringSync(), contains('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  a.bin'));
      expect((man['files'] as List).length, 2);
      final before = File('$d/a.bin').readAsBytesSync();
      expect(() => writeFrozen(d, {'a.bin': utf8.encode('lain')}, {}), throwsStateError);
      expect(File('$d/a.bin').readAsBytesSync(), before);
      Directory('${tmp.path}/kosong').createSync();
      expect(writeFrozen('${tmp.path}/kosong', {'x': <int>[0]}, {}), isNotEmpty);
      tmp.deleteSync(recursive: true);
    });
  });

  group('C5 daftar putih laporan monitoring', () {
    final xs = [InstrCounts('XAUUSD', 70, 45, {1, 2, 3}), InstrCounts('BTCUSD', 90, 50, {2, 3, 4})];
    test('laporan normal lolos', () {
      final r = renderCountReport(xs, eUtc: '2027-05-31T00:00:00.000Z', weekFromT0: 24);
      expect(isReportAllowed(r), isTrue);
      expect(r, contains('GABUNGAN kuat=160 weak=95'));
    });
    test('baris di luar daftar putih ditolak', () {
      const base = '# H3 monitoring (hanya hitungan)\n';
      for (final bad in [
        'win_rate: 0.5',
        'XAUUSD kuat=1 weak=1 pekan_unik=1 event_per_pekan=1.0 mde_R=1.0 avgR=0.2',
        'R=0.3',
        'TP=2 SL=1',
        'mfe=1.0',
        'XAUUSD kuat=1 weak=1 pekan_unik=1 event_per_pekan=1.0 mde_R=1.0\nlist: 2027-01-01T00:00:00Z',
      ]) {
        expect(isReportAllowed('$base$bad'), isFalse, reason: bad);
      }
    });
  });

  group('C6 monitoring tidak punya dependensi ke simulator outcome', () {
    final forbidden = ['bt_common.dart', 'h3_outcome.dart', 'h2_outcome_test.dart', 'h2_oos_test.dart', 'h3_outcome_test.dart'];
    String norm(String p) => File(p).absolute.uri.normalizePath().toFilePath();
    Set<String> reach(String root) {
      final seen = <String>{};
      void walk(String p) {
        final n = norm(p);
        if (!seen.add(n)) return;
        final f = File(n);
        if (!f.existsSync()) return;
        final re = RegExp(r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''', multiLine: true);
        for (final mt in re.allMatches(f.readAsStringSync())) {
          final u = mt.group(1)!;
          if (u.startsWith('dart:') || u.startsWith('package:flutter') || u.startsWith('package:test') || u.startsWith('package:crypto')) continue;
          if (u.startsWith('package:saham_teori/')) {
            walk('lib/${u.substring('package:saham_teori/'.length)}');
          } else if (u.startsWith('package:')) {
            continue;
          } else {
            walk('${File(n).parent.path}/$u');
          }
        }
      }
      walk(root);
      return seen;
    }

    test('kontrol negatif: pembaca graf menemukan jalur outcome', () {
      final r = reach('tools/h3_outcome_test.dart').map((e) => e.split('/').last).toSet();
      expect(r, contains('h3_outcome.dart'));
      expect(r, contains('h3_events.dart'));
    });
    for (final root in ['tools/h3_count_test.dart', 'tools/h3_freeze_test.dart']) {
      test('$root tidak mencapai simulator/outcome', () {
        final r = reach(root);
        final names = r.map((e) => e.split('/').last).toSet();
        for (final f in forbidden) {
          expect(names.contains(f), isFalse, reason: '$root mencapai $f');
        }
        expect(names, contains('h3_events.dart'));
        // ignore: avoid_print
        print('$root -> ${(r.map((e) => e.replaceFirst(Directory.current.path, '.')).toList()..sort()).join(', ')}');
      });
    }
    test('monitoring tidak mengimpor series_io dan tidak menyimpan candle', () {
      final r = reach('tools/h3_count_test.dart').map((e) => e.split('/').last).toSet();
      expect(r.contains('series_io.dart'), isFalse);
      final src = File('tools/h3_count_test.dart').readAsStringSync();
      expect(src.contains('writeAsBytes'), isFalse);
      expect(src.contains('gzip'), isFalse);
      expect(RegExp('writeAsStringSync').allMatches(src).length, 1);
      expect(src.contains('upload-artifact'), isFalse);
    });
    test('sumber monitoring tanpa pengenal outcome', () {
      final re = RegExp(r'simulateTrade|TradeSim|TradeRow|netR|\bmfe\b|\bmae\b|winRate|tpHit|slHit|bootstrapH3|olsFit');
      for (final f in [
        'tools/h3_count_test.dart',
        'tools/research/deriv_fetch.dart',
        'tools/research/series_qa.dart',
        'tools/research/h3_events.dart',
        'tools/research/h3_count_report.dart',
        'tools/research/pagination.dart',
        'tools/research/gaps.dart',
        'tools/research/series_prep.dart',
        'tools/research/deriv_client.dart',
      ]) {
        expect(re.hasMatch(File(f).readAsStringSync()), isFalse, reason: f);
      }
    });
    test('workflow monitoring tidak membaca data/outcome dan tidak mengunggah artifact', () {
      final w = File('.github/workflows/h3_count.yml');
      if (!w.existsSync()) return;
      final s = w.readAsStringSync();
      expect(s.contains('upload-artifact'), isFalse);
      expect(s.contains('contents: write'), isFalse);
      expect(s.contains('h3_outcome'), isFalse);
      expect(s.contains('research/triggers/H3_COUNT.trigger'), isTrue);
    });
  });

  group('C7 OLS, simulator, bootstrap', () {
    final rnd = math.Random(3);
    List<TradeRow> toyRows(int n, {double effect = 0.5, int weeks = 30, bool xauWeakOnlyOneWeek = false, bool constChoch = false, bool collinear = false}) {
      final out = <TradeRow>[];
      for (var i = 0; i < n; i++) {
        final instr = i % 2, strong = rnd.nextDouble() < 0.6;
        var wk = rnd.nextInt(weeks);
        if (xauWeakOnlyOneWeek && instr == 0 && !strong) wk = 0;
        final bull = rnd.nextBool();
        final choch = constChoch ? false : (collinear ? bull : rnd.nextBool());
        final y = (strong ? effect : 0.0) + (rnd.nextDouble() - 0.5) * 2;
        out.add(TradeRow(instr, strong, bull, choch, rnd.nextInt(4), rnd.nextDouble() - 0.5, rnd.nextDouble() - 0.5, math.log(0.05 + rnd.nextDouble() * 2), wk, y));
      }
      return out;
    }

    test('OLS memulihkan koefisien (noise nol) dan menolak rank-deficient', () {
      final beta = [0.3, 1.5, -0.7, 0.2, -0.4, 0.1, 0.05, -0.2, 0.9, -1.1];
      final x = <List<double>>[];
      final y = <double>[];
      for (var i = 0; i < 80; i++) {
        final row = [1.0, ...List.generate(9, (_) => rnd.nextDouble() * 2 - 1)];
        x.add(row);
        y.add([for (var j = 0; j < 10; j++) row[j] * beta[j]].reduce((a, b) => a + b));
      }
      final f = olsFit(x, y)!;
      for (var j = 0; j < 10; j++) {
        expect(f[j], closeTo(beta[j], 1e-8));
      }
      final dup = [for (final r in x) [...r.sublist(0, 9), r[3]]];
      expect(olsFit(dup, y), isNull);
      expect(olsFit(x.sublist(0, 10), y.sublist(0, 10)), isNull); // n <= p
    });
    test('desain berisi tepat 10 kolom; kolom kunci menurut model', () {
      final rows = toyRows(50);
      final s = Stdz.fit(rows);
      expect(designRow(rows[0], s, ModelKind.strong).length, h3ModelColumns);
      expect(h3ModelColumns, 10);
      expect(designRow(rows[0], s, ModelKind.strong)[1], rows[0].strong ? 1.0 : 0.0);
      expect(designRow(rows[0], s, ModelKind.body)[1], rows[0].lnBody);
    });
    test('bootstrap sehat: semua replikasi valid, CI menutup efek', () {
      final rows = toyRows(400);
      final r = bootstrapH3(rows, reps: 400, minValid: 380);
      expect(r.primary.estimable, isTrue);
      expect(r.primary.valid, 400);
      expect(r.adjusted.estimable, isTrue);
      expect(r.body.estimable, isTrue);
      expect(r.primary.lo!, lessThan(0.5));
      expect(r.primary.hi!, greaterThan(0.5));
      final r2 = bootstrapH3(rows, reps: 400, minValid: 380);
      expect(r2.primary.describe(), r.primary.describe()); // seed tetap
    });
    test('default: tepat 10.000 undian, seed 20270115, ambang 9.500', () {
      final rows = toyRows(160, weeks: 14);
      final r = bootstrapH3(rows);
      expect(r.primary.valid + r.primary.failed, 10000);
      final r2 = bootstrapH3(rows, reps: 10000, seed: 20270115, minValid: 9500);
      expect(r2.primary.describe(), r.primary.describe());
      expect(r.adjusted.valid + r.adjusted.failed, 10000);
    }, timeout: const Timeout(Duration(minutes: 10)));
    test('stratum kehilangan kelompok: replikasi dibuang, tidak diganti; di bawah ambang -> tidak dapat diestimasi', () {
      final rows = toyRows(300, xauWeakOnlyOneWeek: true, weeks: 20);
      final r = bootstrapH3(rows, reps: 400, minValid: 380);
      expect(r.primary.failed, greaterThan(0));
      expect(r.primary.valid + r.primary.failed, 400);
      expect(r.primary.reasons['stratum_hilang_kelompok'], r.primary.failed);
      expect(r.primary.estimable, isFalse);
      expect(r.primary.note, contains('replikasi valid <'));
    });
    test('kategori biner konstan pada sampel penuh -> tidak dapat diestimasi', () {
      final r = bootstrapH3(toyRows(300, constChoch: true), reps: 200, minValid: 190);
      expect(r.adjusted.estimable, isFalse);
      expect(r.adjusted.note, contains('sampel penuh'));
      expect(r.primary.estimable, isTrue);
    });
    test('rank-deficient (CHoCH == arah) -> tidak dapat diestimasi', () {
      final r = bootstrapH3(toyRows(300, collinear: true), reps: 200, minValid: 190);
      expect(r.adjusted.estimable, isFalse);
      expect(r.body.estimable, isFalse);
    });
    test('blok < 12 -> tidak dapat diestimasi', () {
      final r = bootstrapH3(toyRows(100, weeks: 8), reps: 100, minValid: 95);
      expect(r.primary.estimable, isFalse);
      expect(r.primary.note, contains('blok'));
    });
    test('batas replikasi valid tepat: valid == minValid diterima, minValid+1 ditolak', () {
      final rows = toyRows(300, xauWeakOnlyOneWeek: true, weeks: 20);
      final base = bootstrapH3(rows, reps: 400, minValid: 1);
      final v = base.primary.valid;
      expect(v, greaterThan(0));
      expect(bootstrapH3(rows, reps: 400, minValid: v).primary.estimable, isTrue);
      expect(bootstrapH3(rows, reps: 400, minValid: v + 1).primary.estimable, isFalse);
    });

    // simulator dengan fixture mainan: 120 candle datar (range 2, close=open=101), ATR=2.
    List<Candle> flat(int n) => [for (var i = 0; i < n; i++) _c(_base + i * _step, 101, 102, 100, 101)];
    H3Event ev(bool bull, int touch) => H3Event('XAUUSD', 'BOS', bull, 10, 20, 0, 0, 100, 102, Md())..touchIdx = touch;
    List<Candle> scn(int touch, Map<int, Candle> at) {
      final a = flat(touch + 90);
      at.forEach((k, v) => a[touch + k] = _c(_base + (touch + k) * _step, v.o, v.h, v.l, v.c));
      return a;
    }

    test('long: TP 2R dihit (risk=3, SL=98, TP=107)', () {
      final a = scn(50, {2: _c(0, 101, 108, 100.5, 107)});
      final t = simulateTrade(a, ev(true, 50));
      expect(t.risk, closeTo(3, 1e-9));
      expect(t.type[0], 'W');
      expect(t.gross[0], closeTo(2, 1e-9));
      expect(t.net(0, 0.5), closeTo(2 - 0.5 / 3, 1e-9));
    });
    test('long: SL didahulukan bila SL dan TP pada candle yang sama', () {
      final a = scn(50, {2: _c(0, 101, 108, 97, 101)});
      final t = simulateTrade(a, ev(true, 50));
      expect(t.type[0], 'L');
      expect(t.gross[0], -1);
      expect(t.sameCandle[0], isTrue);
    });
    test('long: gap melewati SL diisi di open, tanpa batas -1R', () {
      final a = scn(50, {3: _c(0, 96, 97, 95, 96)});
      final t = simulateTrade(a, ev(true, 50));
      expect(t.gapExit[0], isTrue);
      expect(t.gross[0], closeTo(-5 / 3, 1e-9));
      expect(t.grossCap[0], -1);
    });
    test('timeout di close candle touchIdx+80; horizon 24 terpisah', () {
      final a = scn(50, {30: _c(0, 101, 108, 100.5, 107)});
      final t = simulateTrade(a, ev(true, 50));
      expect(t.type[0], 'W');
      expect(t.type[1], 'T');
      expect(t.gross[1], closeTo(0, 1e-9));
    });
    test('short: cermin (SL=104, TP=95)', () {
      final a = scn(50, {2: _c(0, 101, 101.5, 94, 95)});
      final t = simulateTrade(a, ev(false, 50));
      expect(t.risk, closeTo(3, 1e-9));
      expect(t.type[0], 'W');
      expect(t.gross[0], closeTo(2, 1e-9));
    });
    test('penanda jeda > 8 jam dalam jendela', () {
      final a = flat(200);
      expect(windowHasGapOver8h(a, 50, 130, 900), isFalse);
      final b = [for (var i = 0; i < 200; i++) _c(_base + (i + (i > 80 ? 40 : 0)) * _step, 101, 102, 100, 101)];
      expect(windowHasGapOver8h(b, 50, 130, 900), isTrue);
    });
    test('estimator terstratifikasi dan sesi', () {
      final r = [
        TradeRow(0, true, true, false, 0, 0, 0, 0, 1, 1.0),
        TradeRow(0, false, true, false, 0, 0, 0, 0, 1, 0.0),
        TradeRow(1, true, true, false, 0, 0, 0, 0, 1, 2.0),
        TradeRow(1, false, true, false, 0, 0, 0, 0, 1, 0.0),
      ];
      expect(stratifiedDiff(r, stratumWeights(r)), closeTo(1.5, 1e-12));
      expect(stratifiedDiff(r.sublist(0, 3), [0.5, 0.5]), isNull);
      expect([0, 7, 13, 21, 23].map((h) => sessionOf(DateTime.utc(2027, 1, 1, h).millisecondsSinceEpoch)).toList(), [0, 1, 2, 3, 3]);
    });
  });

  group('C8 jalur data dan outcome tidak terbaca lewat monitoring', () {
    test('runner outcome tidak dipicu workflow mana pun dan butuh persetujuan', () {
      for (final f in Directory('.github/workflows').listSync().whereType<File>()) {
        for (final l in f.readAsLinesSync()) {
          if (l.contains('h3_outcome')) {
            expect(RegExp(r'flutter test|dart run|dart test').hasMatch(l), isFalse, reason: '${f.path}: $l');
          }
        }
      }
      expect(File('tools/h3_outcome_test.dart').readAsStringSync(), contains('H3_OUTCOME_APPROVED'));
    });
    test('workflow monitoring/freeze hanya dipicu trigger-file dan butuh persetujuan', () {
      for (final n in ['count', 'freeze']) {
        final f = File('.github/workflows/h3_$n.yml');
        expect(f.existsSync(), isTrue);
        final s = f.readAsStringSync();
        final up = n.toUpperCase();
        expect(s, contains("'research/triggers/H3_$up.trigger'"));
        expect(s, contains('APPROVED_BY_USER=yes'));
        final paths = RegExp(r"^\s+- '([^']+)'", multiLine: true).allMatches(s.substring(s.indexOf('paths:'), s.indexOf('permissions:'))).map((x) => x.group(1)).toList();
        expect(paths, ['research/triggers/H3_$up.trigger']);
      }
    });
    test('berkas trigger tidak ada saat ini (belum ada persetujuan mengambil data)', () {
      expect(File('research/triggers/H3_COUNT.trigger').existsSync(), isFalse);
      expect(File('research/triggers/H3_FREEZE.trigger').existsSync(), isFalse);
    });
  });
}
