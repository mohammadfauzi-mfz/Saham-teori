import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/ob_config.dart';
import 'package:saham_teori/ob_fib.dart';
import 'package:saham_teori/ob_strength.dart';
import 'package:saham_teori/smc.dart';

final _t0 = DateTime.utc(2026, 1, 5);

/// n candle datar (~100), lalu isi khusus lewat [f].
List<Candle> flat(int n, {void Function(List<Candle> d)? f}) {
  final d = <Candle>[for (var i = 0; i < n; i++) Candle(_t0.add(Duration(minutes: 15 * i)), 100, 101, 99, 100, 0)];
  f?.call(d);
  return d;
}

Candle cd(int i, double o, double h, double l, double c) => Candle(_t0.add(Duration(minutes: 15 * i)), o, h, l, c, 0);

SmcBreak brk({bool bull = true, bool choch = true, int prev = -1, bool disp = true, int from = 90, int to = 101}) {
  final b = SmcBreak(from, to, 100.9, bull, choch, prevTrend: prev, closeP: 103);
  if (disp) {
    b
      ..dirOk = true
      ..dispBodyAtr = true
      ..dispRatio = true;
  }
  return b;
}

/// OB bullish di 100,0-100,6 (candle 100), break di 101, tiga candle sesudahnya searah dan close di atas zona.
List<Candle> bullFixture({bool followUp = true}) => flat(120, f: (d) {
      d[100] = cd(100, 100.5, 100.6, 99.9, 100.0);
      d[101] = cd(101, 100.0, 103.2, 99.9, 103.0);
      for (var i = 102; i <= 104; i++) {
        d[i] = followUp ? cd(i, 103.0, 103.8, 102.9, 103.5) : cd(i, 103.0, 103.1, 99.0, 99.5);
      }
    });

SmcZone bullZone({ZStatus st = ZStatus.fresh}) => SmcZone(100, 101, 100.0, 100.6, true, 'OB')..status = st;

void main() {
  tearDown(() {
    ObConfig.fibConventionVerified = false;
    ObConfig.fibAllowContinuation = false;
  });

  group('skor OB (karakteristik, bukan probabilitas)', () {
    test('OB CHoCH segar dengan displacement, momentum, TF besar searah = HIGH', () {
      final s = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_);
      expect(s.category, 'HIGH');
      expect(s.score, closeTo(100, 0.001));
      expect(s.coverage, closeTo(90, 0.001)); // Fibonacci tidak dihitung
      expect(s.label.contains('OB STRENGTH SCORE'), isTrue);
      expect(s.label.toLowerCase().contains('probab'), isFalse);
    });

    test('data TF besar tidak tersedia = tidak dihitung (bukan gagal, bukan otomatis positif)', () {
      final s = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.unavailable);
      final f = s.factors.firstWhere((x) => x.name == 'TF besar');
      expect(f.counted, isFalse);
      expect(s.coverage, closeTo(75, 0.001));
      expect(s.unmet.any((x) => x.name == 'TF besar'), isTrue);
    });

    test('melawan TF besar tidak pernah HIGH', () {
      final s = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.against);
      expect(s.category, isNot('HIGH'));
      expect(s.htfAgainst, isTrue);
    });

    test('satu candle besar tanpa tindak lanjut tidak dianggap momentum', () {
      final s = scoreOb(bullFixture(followUp: false), bullZone(), brk(), htf: ObHtf.with_);
      final m = s.factors.firstWhere((x) => x.name == 'Momentum');
      expect(m.counted, isTrue);
      expect(m.earned, 0);
      final ok = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_);
      expect(s.score, lessThan(ok.score)); // satu candle besar saja tidak memberi poin momentum
    });

    test('belum ada cukup candle sesudah break = momentum tidak tersedia', () {
      final d = bullFixture().sublist(0, 103); // break di 101, hanya 1 candle sesudahnya
      final s = scoreOb(d, bullZone(), brk(), htf: ObHtf.with_);
      expect(s.factors.firstWhere((x) => x.name == 'Momentum').counted, isFalse);
      // momentum belum tersedia: tidak boleh HIGH walau skor sisanya tinggi
      expect(s.momentumOk, isFalse);
      expect(s.score, greaterThanOrEqualTo(ObConfig.highMin));
      expect(s.category, 'MEDIUM');
    });

    test('momentum lemah (0 dari 3 atau 1 dari 3) tidak HIGH; 2 dari 3 memenuhi minimum', () {
      List<Candle> withFollow(List<bool> ok) => flat(120, f: (d) {
            d[100] = cd(100, 100.5, 100.6, 99.9, 100.0);
            d[101] = cd(101, 100.0, 103.2, 99.9, 103.0);
            for (var i = 0; i < 3; i++) {
              d[102 + i] = ok[i] ? cd(102 + i, 103.0, 103.8, 102.9, 103.5) : cd(102 + i, 103.0, 103.1, 99.0, 99.5);
            }
          });
      final s0 = scoreOb(withFollow([false, false, false]), bullZone(), brk(), htf: ObHtf.with_);
      final s1 = scoreOb(withFollow([true, false, false]), bullZone(), brk(), htf: ObHtf.with_);
      final s2 = scoreOb(withFollow([true, true, false]), bullZone(), brk(), htf: ObHtf.with_);
      final s3 = scoreOb(withFollow([true, true, true]), bullZone(), brk(), htf: ObHtf.with_);
      expect([s0.momentumOk, s1.momentumOk, s2.momentumOk, s3.momentumOk], [false, false, true, true]);
      expect(s0.category, 'MEDIUM');
      expect(s1.category, 'MEDIUM');
      expect(s2.category, 'HIGH');
      expect(s3.category, 'HIGH');
      expect(s0.score, greaterThanOrEqualTo(ObConfig.highMin)); // skor tinggi saja tidak cukup tanpa momentum
    });

    test('candle sesudah break yang searah tetapi kembali ke zona tidak dihitung', () {
      final d = flat(120, f: (d) {
        d[100] = cd(100, 100.5, 100.6, 99.9, 100.0);
        d[101] = cd(101, 100.0, 103.2, 99.9, 103.0);
        for (var i = 102; i <= 104; i++) {
          d[i] = cd(i, 99.5, 100.4, 99.4, 100.3); // searah (bullish) tetapi close di dalam zona 100,0-100,6
        }
      });
      final s = scoreOb(d, bullZone(), brk(), htf: ObHtf.with_);
      expect(s.momentumOk, isFalse);
      expect(s.category, isNot('HIGH'));
    });

    test('hysteresis juga mensyaratkan momentum', () {
      final weak = scoreOb(bullFixture(followUp: false), bullZone(), brk(), htf: ObHtf.with_);
      expect(stillHigh(weak), isFalse);
    });

    test('BOS bernilai lebih rendah dari CHoCH; INIT lebih rendah lagi', () {
      double st(SmcBreak b) => scoreOb(bullFixture(), bullZone(), b, htf: ObHtf.with_).factors.first.earned;
      expect(st(brk(choch: true)), 1.0);
      expect(st(brk(choch: false)), 0.8);
      expect(st(brk(prev: 0)), 0.4);
    });

    test('OB tidak aktif = LOW dan active=false', () {
      final s = scoreOb(bullFixture(), bullZone(st: ZStatus.invalidated), brk(), htf: ObHtf.with_);
      expect(s.category, 'LOW');
      expect(s.active, isFalse);
    });

    test('tanpa break pembentuk: struktur/displacement/momentum tidak dihitung', () {
      final s = scoreOb(bullFixture(), bullZone(), null, htf: ObHtf.with_);
      for (final n in ['Struktur', 'Displacement', 'Momentum']) {
        expect(s.factors.firstWhere((x) => x.name == n).counted, isFalse);
      }
    });

    test('hysteresis: masih HIGH selama skor >= batas keluar', () {
      final s = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_);
      expect(stillHigh(s), isTrue);
      final low = scoreOb(bullFixture(), bullZone(st: ZStatus.expired), brk(), htf: ObHtf.with_);
      expect(stillHigh(low), isFalse);
    });
  });

  group('S2: stillHigh selaras dengan kategori HIGH (hanya fresh/touched)', () {
    test('partial: statusOk=false, bukan HIGH, dan stillHigh=false walau skor tinggi', () {
      final s = scoreOb(bullFixture(), bullZone(st: ZStatus.partial), brk(), htf: ObHtf.with_);
      expect(s.statusOk, isFalse);
      expect(s.category, isNot('HIGH'));
      expect(s.score, greaterThanOrEqualTo(ObConfig.highExit)); // skor memadai, yang menahan hanya status
      expect(s.momentumOk, isTrue);
      expect(stillHigh(s), isFalse);
    });

    test('fresh dan touched: statusOk=true dan tetap bisa HIGH/stillHigh', () {
      for (final st in [ZStatus.fresh, ZStatus.touched]) {
        final s = scoreOb(bullFixture(), bullZone(st: st), brk(), htf: ObHtf.with_);
        expect(s.statusOk, isTrue, reason: st.name);
        expect(stillHigh(s), isTrue, reason: st.name);
      }
      expect(scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_).category, 'HIGH');
    });

    test('status tak aktif (invalidated/expired/filled): statusOk=false', () {
      for (final st in [ZStatus.invalidated, ZStatus.expired, ZStatus.filled]) {
        expect(scoreOb(bullFixture(), bullZone(st: st), brk(), htf: ObHtf.with_).statusOk, isFalse, reason: st.name);
      }
    });
  });

  group('Fibonacci tidak menambah skor sebelum konvensi diverifikasi', () {
    ObFibInfo fib({bool fin = true, double ov = 1.0, ObFibResult r = ObFibResult.related}) =>
        ObFibInfo(r, null, true, true, true, true, ov, fin, 10, '');

    test('fibConventionVerified=false: faktor Fibonacci tidak dihitung dan skor sama', () {
      final a = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_);
      final b = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_, fib: fib());
      expect(ObConfig.fibConventionVerified, isFalse);
      expect(b.score, a.score);
      expect(b.coverage, a.coverage);
      expect(b.factors.firstWhere((x) => x.name == 'Fibonacci').counted, isFalse);
    });

    test('terverifikasi tetapi anchor PROVISIONAL: tetap tidak dihitung', () {
      ObConfig.fibConventionVerified = true;
      final b = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_, fib: fib(fin: false));
      expect(b.factors.firstWhere((x) => x.name == 'Fibonacci').counted, isFalse);
    });

    test('terverifikasi + terkait + FINAL: dihitung sesuai overlap (tidak dipaksa)', () {
      ObConfig.fibConventionVerified = true;
      final zero = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_, fib: fib(ov: 0));
      final f = zero.factors.firstWhere((x) => x.name == 'Fibonacci');
      expect(f.counted, isTrue);
      expect(f.earned, 0);
      expect(zero.score, lessThan(100)); // overlap 0 = tidak dapat poin
    });

    test('tidak terkait / lanjutan (OFF): tidak dihitung', () {
      ObConfig.fibConventionVerified = true;
      for (final r in [ObFibResult.notRelated, ObFibResult.unavailable, ObFibResult.continuation]) {
        final b = scoreOb(bullFixture(), bullZone(), brk(), htf: ObHtf.with_, fib: fib(r: r));
        expect(b.factors.firstWhere((x) => x.name == 'Fibonacci').counted, isFalse, reason: '$r');
      }
    });
  });

  group('identitas stabil dan no-look-ahead', () {
    test('obId memakai waktu candle: tetap sama walau indeks bergeser', () {
      final d = bullFixture();
      final z = bullZone();
      final shifted = <Candle>[for (var i = 0; i < 10; i++) cd(-10 + i, 100, 101, 99, 100), ...d]; // 10 candle lebih awal
      final z2 = SmcZone(110, 111, 100.0, 100.6, true, 'OB');
      expect(obId('X', '15m', d, z), obId('X', '15m', shifted, z2));
    });

    test('skor tidak bergantung candle jauh sesudah break (tanpa look-ahead tersembunyi)', () {
      final base = bullFixture();
      // candle sesudah break+3 (indeks >= 105) diganti total; hasil harus identik
      final alt = <Candle>[...base.sublist(0, 105), for (var i = 105; i < 120; i++) cd(i, 50, 60, 40, 55)];
      final sa = scoreOb(base, bullZone(), brk(), htf: ObHtf.with_);
      final sb = scoreOb(alt, bullZone(), brk(), htf: ObHtf.with_);
      expect(sb.score, sa.score);
      expect(sb.category, sa.category);
      expect(sb.coverage, sa.coverage);
    });

    test('pipeline analyzeSmc + skor deterministik pada prefix yang sama', () {
      final r1 = math.Random(7), r2 = math.Random(99);
      List<Candle> walk(math.Random r, int from, int n, double p0) {
        final out = <Candle>[];
        var p = p0;
        for (var i = from; i < from + n; i++) {
          final o = p, c = o + (r.nextDouble() - 0.5) * 1.2;
          out.add(Candle(_t0.add(Duration(minutes: 15 * i)), o, math.max(o, c) + r.nextDouble() * 0.4, math.min(o, c) - r.nextDouble() * 0.4, c, 0));
          p = c;
        }
        return out;
      }
      final head = walk(r1, 0, 300, 100);
      final f1 = walk(r1, 300, 80, head.last.c), f2 = walk(r2, 300, 80, head.last.c);
      final s1 = analyzeSmc([...head, ...f1].sublist(0, 300))!;
      final s2 = analyzeSmc([...head, ...f2].sublist(0, 300))!;
      String sig(Smc s, List<Candle> d) => [
            for (final z in s.obs) '${z.from}|${z.brk}|${z.lo}|${z.hi}|${z.bull}|${z.status.name}|${scoreOb(d, z, obBreakOf(s, z), htf: ObHtf.unavailable).score}'
          ].join(';');
      expect(sig(s2, head), sig(s1, head));
    });
  });
}
