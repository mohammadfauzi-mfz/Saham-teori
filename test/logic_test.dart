import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/bollinger.dart';
import 'package:saham_teori/confirm.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/decision.dart';
import 'package:saham_teori/keylevel.dart';
import 'package:saham_teori/aodiv.dart';
import 'package:saham_teori/zonealert.dart';
import 'package:saham_teori/zonectx.dart';
import 'package:saham_teori/sesiwita.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/mtf.dart';
import 'package:saham_teori/bollinger.dart';
import 'package:saham_teori/near.dart';
import 'package:saham_teori/rsidiv.dart';
import 'package:saham_teori/liqsample.dart';
import 'package:saham_teori/liqlog.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/smc.dart';
import 'package:saham_teori/theories.dart' show f0;

/// Candle buatan: jalan acak bertren [drift] per candle dengan volatilitas [vol].
List<Candle> walk(int n, {int seed = 1, double start = 1000, double drift = 0, double vol = 1}) {
  final r = math.Random(seed);
  final out = <Candle>[];
  var p = start;
  final t0 = DateTime.utc(2026, 1, 1);
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + drift + (r.nextDouble() - 0.5) * 2 * vol;
    final h = math.max(o, c) + r.nextDouble() * vol * 0.5;
    final l = math.min(o, c) - r.nextDouble() * vol * 0.5;
    out.add(Candle(t0.add(Duration(minutes: 15 * i)), o, h, l, c, 100));
    p = c;
  }
  return out;
}

Candle after(Candle prev, double o, double c, {double wick = 0.2}) =>
    Candle(prev.t.add(const Duration(minutes: 15)), o, math.max(o, c) + wick, math.min(o, c) - wick, c, 100);

void main() {
  group('Confirm.gate', () {
    // Pasar tenang: close bergantian 1000,2 / 1000,0 dengan sumbu 0,5 (ATR ≈ 1,2).
    List<Candle> calm(int n) {
      final out = <Candle>[];
      final t0 = DateTime.utc(2026, 1, 1);
      var p = 1000.0;
      for (var i = 0; i < n; i++) {
        final c = i.isEven ? 1000.2 : 1000.0;
        out.add(Candle(t0.add(Duration(minutes: 15 * i)), p, math.max(p, c) + 0.5, math.min(p, c) - 0.5, c, 100));
        p = c;
      }
      return out;
    }

    test('BUY lolos bila candle close terakhir bullish dan harga tidak lari melawan', () {
      final d = calm(60);
      d.add(after(d.last, 1000.0, 1000.2, wick: 0.5));
      expect(Confirm.gate(true, d, 1000.2), isNull);
    });

    test('pisau jatuh: candle bearish impulsif menahan BUY', () {
      final d = calm(60);
      d.add(after(d.last, 1000.0, 994.0, wick: 0.5)); // badan 6 >> 1 ATR
      expect(Confirm.gate(true, d, 994.0), isNotNull);
    });

    test('harga live sudah turun >0,6 ATR dari close terakhir menahan BUY', () {
      final d = calm(60);
      d.add(after(d.last, 1000.0, 1000.2, wick: 0.5));
      expect(Confirm.gate(true, d, 997.0), isNotNull);
    });

    test('candle terakhir bearish (belum searah) menahan BUY', () {
      final d = calm(60);
      d.add(after(d.last, 1000.0, 999.7, wick: 0.5));
      expect(Confirm.gate(true, d, 999.7), isNotNull);
    });

    test('SELL: cerminan - candle bullish impulsif menahan SELL', () {
      final d = calm(60);
      d.add(after(d.last, 1000.0, 1006.0, wick: 0.5));
      expect(Confirm.gate(false, d, 1006.0), isNotNull);
    });

    test('data kurang (<25 candle) menahan, bukan meloloskan', () {
      expect(Confirm.gate(true, calm(10), 1000), isNotNull);
    });
  });

  group('NearGate.near', () {
    test('menyentuh saja: di zona dan ≤0,1 ATR di luar = dekat; 0,2 ATR = tidak', () {
      expect(NearGate.near(105, 100, 110, 10, 0), isTrue);
      expect(NearGate.near(99.5, 100, 110, 10, 0), isTrue);
      expect(NearGate.near(98, 100, 110, 10, 0), isFalse);
    });
    test('tanpa batas selalu dekat; ≤1 ATR', () {
      expect(NearGate.near(500, 100, 110, 10, -1), isTrue);
      expect(NearGate.near(95, 100, 110, 10, 1), isTrue);
      expect(NearGate.near(80, 100, 110, 10, 1), isFalse);
    });
  });

  group('entryPlanText', () {
    String f(double x) => x.toStringAsFixed(1);
    final u = SmcSetup(true, 'OB', 100, 104, 104, 96, 120, 130, 2.0, true, '');

    test('dekat zona: entry asli', () {
      final s = entryPlanText(u, 104.1, 4, f);
      expect(s.startsWith('Entry'), isTrue);
    });
    test('menjauh 0,5 ATR: ada Pasar dan Retest', () {
      final s = entryPlanText(u, 106, 4, f);
      expect(s.contains('Pasar'), isTrue);
      expect(s.contains('Retest'), isTrue);
    });
    test('lari >1 ATR: hanya Retest', () {
      final s = entryPlanText(u, 112, 4, f);
      expect(s.startsWith('Lari'), isTrue);
      expect(s.contains('Pasar'), isFalse);
    });
  });

  group('RSI divergence', () {
    // Bangun candle dari rangkaian close: 60 candle datar lalu kaki-kaki (jumlah, langkah). [mirror] membalik harga.
    List<Candle> build(List<List<double>> legs, {bool mirror = false}) {
      final c = <double>[100.0];
      for (var i = 1; i < 60; i++) {
        c.add(i.isOdd ? 100.2 : 100.0);
      }
      for (final l in legs) {
        for (var k = 0; k < l[0].toInt(); k++) {
          c.add(c.last + l[1]);
        }
      }
      final t0 = DateTime.utc(2026, 1, 1);
      final out = <Candle>[];
      for (var i = 0; i < c.length; i++) {
        final o = i == 0 ? c[0] : c[i - 1];
        final cl = c[i];
        var h = math.max(o, cl) + 0.05, l = math.min(o, cl) - 0.05;
        var oo = o, cc = cl;
        if (mirror) {
          oo = 400 - o;
          cc = 400 - cl;
          final nh = 400 - l, nl = 400 - h;
          h = nh;
          l = nl;
        }
        out.add(Candle(t0.add(Duration(minutes: 15 * i)), oo, h, l, cc, 100));
      }
      return out;
    }

    final List<List<double>> regBull = [[12, -2], [10, 1.5], [14, -1.2], [5, 1]];
    final List<List<double>> hidBull = [[15, 2], [6, -1], [10, 2], [6, -3], [5, 1]];

    test('regular bullish: harga LL, RSI HL', () {
      final r = rsiDivergences(build(regBull));
      expect(r.any((x) => x.bull && x.regular), isTrue);
    });
    test('regular bearish (cermin)', () {
      final r = rsiDivergences(build(regBull, mirror: true));
      expect(r.any((x) => !x.bull && x.regular), isTrue);
    });
    test('hidden bullish: harga HL, RSI LL', () {
      final r = rsiDivergences(build(hidBull));
      expect(r.any((x) => x.bull && !x.regular), isTrue);
    });
    test('hidden bearish (cermin)', () {
      final r = rsiDivergences(build(hidBull, mirror: true));
      expect(r.any((x) => !x.bull && !x.regular), isTrue);
    });
    test('pasar datar: tidak ada divergence', () {
      expect(rsiDivergences(build([[40, 0]])), isEmpty);
    });
    test('divergence basi (swing kedua >25 candle lalu) tidak dilaporkan', () {
      final legs = <List<double>>[...regBull, [30, 0.3]];
      expect(rsiDivergences(build(legs)).where((x) => x.bull && x.regular), isEmpty);
    });
    test('acak: tidak error dan indeks valid', () {
      for (var seed = 1; seed <= 30; seed++) {
        final d = walk(300, seed: seed, vol: 1 + (seed % 3) * 0.4);
        for (final x in rsiDivergences(d)) {
          expect(x.i1 < x.i2 && x.i2 < d.length, isTrue);
        }
      }
    });
  });

  group('invarian acak (tidak boleh error, harga masuk akal)', () {
    test('Bollinger: setup valid (BUY: SL<entry<TP; SELL kebalikan)', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(260, seed: seed, drift: (seed % 3 - 1) * 0.15, vol: 1 + (seed % 4) * 0.3);
        final r = detectBb(d);
        expect(r, isNotNull);
        expect(r!.fromMin.isFinite, isTrue, reason: 'fromMin seed $seed');
        expect(r.widthText.contains('lebar'), isTrue);
        for (final s in r.setups) {
          if (s.buy) {
            expect(s.sl < s.entry && s.entry < s.tp, isTrue, reason: 'BUY ${s.name} seed $seed');
          } else {
            expect(s.sl > s.entry && s.entry > s.tp, isTrue, reason: 'SELL ${s.name} seed $seed');
          }
        }
      }
    });

    test('SMC: setup valid dan tidak error', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(320, seed: seed, drift: (seed % 3 - 1) * 0.2, vol: 1 + (seed % 4) * 0.3);
        final sm = analyzeSmc(d, live: d.last.c);
        expect(sm, isNotNull);
        final u = sm!.setup;
        if (u == null) continue;
        if (u.buy) {
          expect(u.sl < u.entry && u.tp1 > u.entry, isTrue, reason: 'BUY seed $seed');
        } else {
          expect(u.sl > u.entry && u.tp1 < u.entry, isTrue, reason: 'SELL seed $seed');
        }
        expect(u.rr > 0 && u.rr.isFinite, isTrue, reason: 'RR seed $seed');
      }
    });

    test('SMC: struktur utama terbaca pada tren zig-zag naik/turun yang jelas', () {
      // Naik 15 candle (+1), koreksi 12 candle (-0,5): bersih +9 per siklus (dan cermin untuk tren turun).
      // Catatan: pada jalan acak sangat mulus tanpa koreksi, swing 10 candle tidak terbentuk dan struktur utama = 0 (wajar).
      for (final dir in [1.0, -1.0]) {
        final out = <Candle>[];
        final t0 = DateTime.utc(2026, 1, 1);
        var p = 1000.0;
        for (var cyc = 0; cyc < 12; cyc++) {
          for (var k = 0; k < 27; k++) {
            final step = (k < 15 ? 1.0 : -0.5) * dir;
            final c = p + step;
            out.add(Candle(t0.add(Duration(minutes: 15 * out.length)), p, math.max(p, c) + 0.05, math.min(p, c) - 0.05, c, 100));
            p = c;
          }
        }
        final sm = analyzeSmc(out, live: out.last.c);
        expect(sm, isNotNull);
        expect(sm!.trendMajor, dir.toInt(), reason: 'arah $dir');
      }
    });
  });

  group('Fibonacci CB/DB & candle key level', () {
    Candle k(int i, double o, double h, double l, double c) =>
        Candle(DateTime(2026, 1, 1).add(Duration(minutes: 15 * i)), o, h, l, c, 100);

    test('FibPlan bullish: retracement & ekstensi tafsiran 1', () {
      final f = FibPlan(true, 'CB', 50, 100, 120);
      expect(f.retr(0.5), closeTo(110, 1e-9));
      expect(f.retr(0.236), closeTo(115.28, 1e-9));
      expect(f.ext(1.618), closeTo(132.36, 1e-9));
      expect(f.ext(2.618), closeTo(152.36, 1e-9));
      expect(f.inEntry(112), isTrue);
      expect(f.inEntry(118), isFalse);
    });

    test('FibPlan bearish: cermin', () {
      final f = FibPlan(false, 'DB', 50, 100, 120);
      expect(f.retr(0.5), closeTo(110, 1e-9));
      expect(f.retr(0.236), closeTo(104.72, 1e-9));
      expect(f.ext(1.618), closeTo(87.64, 1e-9));
      expect(f.inEntry(106), isTrue);
    });

    test('DB bullish terdeteksi, dan gugur bila kaki dilanggar', () {
      final out = <Candle>[];
      for (var i = 0; i < 30; i++) {
        out.add(k(i, 100, 100.6, 99.6, 100.2));
      }
      out.add(k(30, 100, 103, 98, 100)); // candle dominan
      for (var i = 31; i < 34; i++) {
        out.add(k(i, 100, 100.4, 99.8, 100.1)); // di dalam range
      }
      out.add(k(34, 100.2, 104.5, 100, 104)); // break close di atas
      for (var i = 35; i < 45; i++) {
        out.add(k(i, 104.1, 104.4, 104.0, 104.2));
      }
      final f = fibPlanOf(out, null);
      expect(f, isNotNull);
      expect(f!.kind, 'DB');
      expect(f.bull, isTrue);
      expect(f.idx, 34);
      expect(f.lo, 98);
      expect(f.hi, 104.5);
      out.add(k(45, 104, 104.1, 97, 97.5)); // melanggar low kaki
      expect(fibPlanOf(out, null), isNull);
    });

    test('keyLevelRead: urutan beli lengkap (tanpa break swing)', () {
      final out = <Candle>[];
      for (var i = 0; i < 25; i++) {
        out.add(k(i, 110, 110.5, 109.5, 110.1));
      }
      out.addAll([
        k(25, 104, 104.2, 101.8, 102),
        k(26, 102, 102.2, 100.3, 100.5),
        k(27, 100.5, 100.8, 99.5, 100.3),
        k(28, 100.3, 100.6, 99.7, 100.25),
        k(29, 100.3, 101.7, 100.2, 101.5),
      ]);
      final r = keyLevelRead(out, true, 99, 100.5);
      expect(r, isNotNull);
      expect(r!.shrink, isTrue);
      expect(r.reject, isTrue);
      expect(r.close, isTrue);
      expect(r.brk, isFalse);
    });

    test('keyLevelRead: break swing minor terdeteksi; null bila jauh dari zona', () {
      final out = <Candle>[];
      for (var i = 0; i < 25; i++) {
        out.add(k(i, 100, i == 17 ? 103 : 100.5, 99.5, 100));
      }
      out.add(k(25, 100, 104.2, 99.9, 104));
      final r = keyLevelRead(out, true, 99, 100.4);
      expect(r, isNotNull);
      expect(r!.brk, isTrue);
      expect(keyLevelRead(out, true, 50, 51), isNull);
    });

    test('invarian: jalan acak tidak melempar, jangkar valid', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(200, seed: seed, drift: seed.isEven ? 0.05 : -0.05, vol: 1);
        final sm = analyzeSmc(d, live: d.last.c);
        final f = fibPlanOf(d, sm);
        if (f != null) {
          expect(f.hi, greaterThan(f.lo));
          expect(f.idx, lessThan(d.length));
        }
        final r = keyLevelRead(d, true, d.last.l - 1, d.last.h + 1);
        if (r != null) expect(r.count, inInclusiveRange(0, 4));
      }
    });
  });

  group('Divergence AO & setup Bollinger S4/S5', () {
    Candle k(int i, double l, double h) => Candle(DateTime(2026, 1, 1).add(Duration(minutes: 15 * i)), 100, h, l, 100, 100);

    // 105 candle datar (l=99, h=101) dengan tiga swing low di 60, 75, 90 dan AO buatan sendiri
    List<Candle> lows(List<double> sw, {double? extra}) {
      final d = [for (var i = 0; i < 105; i++) k(i, 99, 101)];
      for (var q = 0; q < 3; q++) {
        d[60 + 15 * q] = k(60 + 15 * q, sw[q], 101);
      }
      if (extra != null) d[103] = k(103, extra, 101);
      return d;
    }

    List<double> aoOf(List<double> v) {
      final a = List<double>.filled(105, -1);
      for (var q = 0; q < 3; q++) {
        a[60 + 15 * q] = v[q];
      }
      return a;
    }

    test('aoCalc: NaN awal, nol pada harga datar', () {
      final d = [for (var i = 0; i < 60; i++) k(i, 99, 101)];
      final a = aoCalc(d);
      expect(a[32].isNaN, isTrue);
      expect(a[33], closeTo(0, 1e-9));
      expect(a[59], closeTo(0, 1e-9));
    });

    test('divergence positif 3 titik dan 2 titik', () {
      final d = lows([95, 94, 93]);
      final a = aoOf([-5, -4, -3]);
      final r3 = aoDivergence(d, true, 3, ao: a);
      expect(r3, isNotNull);
      expect(r3!.idx, [60, 75, 90]);
      final r2 = aoDivergence(d, true, 2, ao: a);
      expect(r2!.idx, [75, 90]);
    });

    test('AO membuat lower low juga: bukan divergence', () {
      final d = lows([95, 94, 93]);
      expect(aoDivergence(d, true, 3, ao: aoOf([-5, -4, -6])), isNull);
      expect(aoDivergence(d, true, 2, ao: aoOf([-5, -4, -6])), isNull);
    });

    test('swing terakhir dilanggar harga: gugur', () {
      final d = lows([95, 94, 93], extra: 92);
      expect(aoDivergence(d, true, 3, ao: aoOf([-5, -4, -3])), isNull);
    });

    test('divergence negatif (cermin)', () {
      final d = [for (var i = 0; i < 105; i++) k(i, 99, 101)];
      final hs = [105.0, 106.0, 107.0];
      for (var q = 0; q < 3; q++) {
        d[60 + 15 * q] = k(60 + 15 * q, 99, hs[q]);
      }
      final a = List<double>.filled(105, 1);
      final av = [5.0, 4.0, 3.0];
      for (var q = 0; q < 3; q++) {
        a[60 + 15 * q] = av[q];
      }
      final r = aoDivergence(d, false, 3, ao: a);
      expect(r, isNotNull);
      expect(r!.bull, isFalse);
    });

    test('invarian detectBb: sisi entry/SL/TP benar dan jenis 1-5', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(320, seed: seed, drift: seed.isEven ? 0.08 : -0.08, vol: 1);
        final r = detectBb(d);
        if (r == null) continue;
        for (final s in r.setups) {
          expect(s.kind, inInclusiveRange(1, 5));
          if (s.buy) {
            expect(s.sl, lessThan(s.entry));
            expect(s.tp, greaterThan(s.entry));
          } else {
            expect(s.sl, greaterThan(s.entry));
            expect(s.tp, lessThan(s.entry));
          }
        }
      }
    });
  });

  group('Level zona & MA10', () {
    ZoneInfo z(int s, int t) => ZoneInfo(true, 99, 101, 100, 95, 105, 110, 100, true, 0, s, t);

    test('stepOf dan label: ambang 35/43/52/60 %', () {
      expect(ZoneAlert.stepOf(z(5, 17)), 0); // 29%
      expect(ZoneAlert.stepOf(z(6, 17)), 1); // 35,3%
      expect(ZoneAlert.stepOf(z(8, 17)), 2); // 47%
      expect(ZoneAlert.stepOf(z(9, 17)), 3); // 52,9%
      expect(ZoneAlert.stepOf(z(11, 17)), 4); // 64,7%
      expect(z(8, 17).label, 'Netral+');
      expect(z(9, 17).label, 'Netral++');
      expect(z(11, 17).label, 'Kuat');
      expect(z(5, 17).label, 'Lemah');
      expect(z(0, 0).label, '-');
    });

    test('MA10 = rata-rata 10 close', () {
      final d = walk(60, seed: 3);
      final ind = Indicators(d);
      var s = 0.0;
      for (var i = 50; i < 60; i++) {
        s += d[i].c;
      }
      expect(ind.ma10.last, closeTo(s / 10, 1e-9));
    });
  });

  group('Konfirmasi zona: kunjungan terakhir', () {
    Candle k(int i, double l, double h) => Candle(DateTime(2026, 1, 1).add(Duration(minutes: 5 * i)), 100, h, l, 100, 100);
    ZoneInfo z() => ZoneInfo(false, 110, 112, 111, 115, 105, 100, 105, false, 0, 6, 17);

    test('awal kunjungan terakhir, bukan yang lama', () {
      final d = [for (var i = 0; i < 60; i++) k(i, 100, 101)];
      for (final i in [40, 41, 52, 53, 54]) {
        d[i] = k(i, 109, 113); // menyentuh zona 110-112
      }
      expect(zoneLastVisitStart(d, z()), 52);
    });

    test('tanpa kunjungan dalam 30 candle terakhir = -1', () {
      final d = [for (var i = 0; i < 60; i++) k(i, 100, 101)];
      d[10] = k(10, 109, 113);
      expect(zoneLastVisitStart(d, z()), -1);
    });
  });

  group('Sesi WITA & range Asia', () {
    test('witaSes: Asia/London/New York dalam WITA', () {
      expect(witaSes(DateTime.utc(2026, 1, 6, 23)).idx, 0); // 07.00 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 6, 59)).idx, 0); // 14.59 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 7)).idx, 1); // 15.00 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 12, 59)).idx, 1); // 20.59 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 13)).idx, 2); // 21.00 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 20)).idx, 2); // 04.00 WITA
      expect(witaSes(DateTime.utc(2026, 1, 6, 8)).label, 'London (15.00–21.00 WITA)');
    });

    test('asiaRangeOf: high/low Asia, selesai, tengah range', () {
      final t0 = DateTime.utc(2026, 1, 5, 21);
      final d = <Candle>[];
      for (var i = 0; i < 56; i++) {
        final tt = t0.add(Duration(minutes: 15 * i));
        final asia = i >= 4 && i < 40; // 22.00-07.00 UTC
        d.add(Candle(tt, 100, asia ? 101 : 105, asia ? 99 : 95, 100, 100));
      }
      final r = asiaRangeOf(d);
      expect(r, isNotNull);
      expect(r!.hi, 101);
      expect(r.lo, 99);
      expect(r.done, isTrue);
      expect(r.after, 40);
      expect(r.inMiddle(100), isTrue);
      expect(r.inMiddle(100.8), isFalse);
    });

    test('asiaRangeOf: terlalu sedikit candle Asia = null', () {
      final t0 = DateTime.utc(2026, 1, 6, 10);
      final d = [for (var i = 0; i < 30; i++) Candle(t0.add(Duration(minutes: 15 * i)), 100, 101, 99, 100, 100)];
      expect(asiaRangeOf(d), isNull);
    });

    test('detectBb: kind 6-7 hanya untuk gold, sisi entry/SL/TP benar', () {
      for (var seed = 1; seed <= 30; seed++) {
        final d = walk(320, seed: seed, drift: seed.isEven ? 0.08 : -0.08, vol: 1);
        final r0 = detectBb(d);
        if (r0 != null) expect(r0.setups.where((s) => s.kind >= 6), isEmpty);
        final r = detectBb(d, gold: true);
        if (r == null) continue;
        for (final s in r.setups) {
          expect(s.kind, inInclusiveRange(1, 7));
          if (s.buy) {
            expect(s.sl, lessThan(s.entry));
            expect(s.tp, greaterThan(s.entry));
          } else {
            expect(s.sl, greaterThan(s.entry));
            expect(s.tp, lessThan(s.entry));
          }
        }
      }
    });
  });

  group('Setup S7 sweep Asia (terarah)', () {
    // 200 candle M15 datar; candle terakhir (forming) pukul 09:00 UTC = 17.00 WITA (London). Range Asia = 99.5-100.5.
    List<Candle> series(List<List<double>> tail) {
      final out = <Candle>[];
      final tEnd = DateTime.utc(2026, 1, 6, 9);
      for (var i = 0; i < 200; i++) {
        final tt = tEnd.subtract(Duration(minutes: 15 * (199 - i)));
        final c = 100.0 + 0.1 * ((i % 3) - 1);
        out.add(Candle(tt, 100, 100.5, 99.5, c, 100));
      }
      // tail: [o,h,l,c] untuk indeks 197 (sweep), 198 (konfirmasi), 199 (berjalan)
      for (var q = 0; q < 3; q++) {
        final i = 197 + q;
        out[i] = Candle(out[i].t, tail[q][0], tail[q][1], tail[q][2], tail[q][3], 100);
      }
      return out;
    }

    test('sweep Asian Low lalu close di atas high candle sweep = BUY kind 7', () {
      final d = series([
        [99.9, 100.0, 98.8, 99.8], // wick menembus 99.5, close kembali di dalam
        [99.9, 100.5, 99.8, 100.4], // close > high candle sweep (100.0)
        [100.4, 100.6, 100.3, 100.45],
      ]);
      final r = detectBb(d, gold: true);
      expect(r, isNotNull);
      final s = r!.setups.where((x) => x.kind == 7).toList();
      expect(s, isNotEmpty);
      expect(s.first.buy, isTrue);
      expect(s.first.entry, closeTo(100.4, 1e-9));
      expect(s.first.sl, lessThan(98.8));
      expect(s.first.tp, greaterThan(100.4));
      expect(detectBb(d)!.setups.where((x) => x.kind == 7), isEmpty); // bukan gold: tidak ada
    });

    test('sweep Asian High lalu close di bawah low candle sweep = SELL kind 7', () {
      final d = series([
        [100.1, 101.2, 100.0, 100.2],
        [100.1, 100.2, 99.5, 99.6],
        [99.6, 99.7, 99.5, 99.55],
      ]);
      final r = detectBb(d, gold: true);
      final s = r!.setups.where((x) => x.kind == 7).toList();
      expect(s, isNotEmpty);
      expect(s.first.buy, isFalse);
      expect(s.first.sl, greaterThan(101.2));
      expect(s.first.tp, lessThan(99.6));
    });

    test('tanpa konfirmasi (close tidak melewati high sweep) = tidak ada S7', () {
      final d = series([
        [99.9, 100.0, 98.8, 99.8],
        [99.8, 99.95, 99.6, 99.9],
        [99.9, 100.0, 99.8, 99.95],
      ]);
      final r = detectBb(d, gold: true);
      expect(r!.setups.where((x) => x.kind == 7), isEmpty);
    });
  });

  group('Konfirmasi TF kecil 2 candle', () {
    Candle k(int i, double o, double c) => Candle(DateTime.utc(2026, 1, 1, 0, i), o, math.max(o, c) + 0.1, math.min(o, c) - 0.1, c, 1);
    test('BUY: satu hijau di tengah turun ditahan', () {
      final c = [k(0, 10, 9.8), k(1, 9.8, 9.5), k(2, 9.5, 9.6)];
      expect(ltfDirReason(c, true), isNotNull);
    });
    test('BUY: dua hijau berurutan lolos', () {
      final c = [k(0, 10, 9.8), k(1, 9.8, 9.9), k(2, 9.9, 10.0)];
      expect(ltfDirReason(c, true), isNull);
    });
    test('SELL: dua merah berurutan lolos, satu tidak', () {
      expect(ltfDirReason([k(0, 10, 10.1), k(1, 10.1, 10.0), k(2, 10.0, 9.9)], false), isNull);
      expect(ltfDirReason([k(0, 10, 10.1), k(1, 10.1, 10.2), k(2, 10.2, 10.1)], false), isNotNull);
    });
    test('hijau tapi close tak melewati close sebelumnya ditahan', () {
      final c = [k(0, 10, 10.0), k(1, 10.3, 10.5), k(2, 9.9, 10.1)];
      expect(ltfDirReason(c, true), isNotNull);
    });
  });

  group('Mesin SMC deterministik (OB, FVG, IFVG, struktur)', () {
    final t0 = DateTime.utc(2026, 1, 5);
    // candle: [o, h, l, c]
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    // cermin harga (naik <-> turun) untuk menguji arah berlawanan dengan data yang sama
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    // pivot high 102 lalu (opsional) candle bearish, lalu candle displacement yang close-nya menembus 102
    List<List<double>> obLeg({required bool opposing, double dispClose = 103.2, double tailP = 103}) => [
          ...flat(70),
          [100, 102, 99.8, 101], // pivot high (P)
          ...flat(3),
          if (opposing) [100.3, 100.4, 99.6, 99.8], // candle bearish (lawan arah)
          [99.9, 103.5, 99.8, dispClose], // displacement
          ...flat(8, tailP),
        ];

    test('T-OB-01 bullish OB dari candle bearish, batas zona tepat', () {
      final sm = analyzeSmc(mk(obLeg(opposing: true)))!;
      final ob = sm.obs.where((z) => z.bull && z.kind == 'OB').toList();
      expect(ob, hasLength(1));
      expect(ob.first.lo, closeTo(99.6, 1e-9));
      expect(ob.first.hi, closeTo(100.4, 1e-9));
    });
    test('T-OB-02 bearish OB dari candle bullish (cermin)', () {
      final sm = analyzeSmc(mk(mir(obLeg(opposing: true))))!;
      final ob = sm.obs.where((z) => !z.bull && z.kind == 'OB').toList();
      expect(ob, hasLength(1));
      expect(ob.first.lo, closeTo(99.6, 1e-9));
      expect(ob.first.hi, closeTo(100.4, 1e-9));
    });
    test('T-OB-03 tanpa candle lawan arah: tidak ada OB palsu (bullish dan bearish)', () {
      expect(analyzeSmc(mk(obLeg(opposing: false)))!.obs, isEmpty);
      expect(analyzeSmc(mk(mir(obLeg(opposing: false))))!.obs, isEmpty);
    });
    test('T-STR-01/02 wick menembus swing tanpa close = bukan BOS; close menembus = BOS', () {
      final wick = analyzeSmc(mk(obLeg(opposing: true, dispClose: 101.5, tailP: 101)))!;
      expect(wick.breaks, isEmpty);
      final close = analyzeSmc(mk(obLeg(opposing: true)))!;
      expect(close.breaks, hasLength(1));
      expect(close.breaks.first.bull, isTrue);
    });

    // FVG bullish: candle1 high 100.5, candle3 low = gapTop; candle tengah besar
    List<List<double>> fvgSeq(double gapTop) => [
          ...flat(70),
          [100, 100.5, 99.5, 100], // c1
          [100, 103, 99.8, 102.8], // c2 (displacement)
          [102.8, 104, gapTop, 103.5], // c3
          ...flat(6, 103),
        ];
    test('T-FVG-01/02 FVG bullish dan bearish (cermin) dengan batas tepat', () {
      final b = analyzeSmc(mk(fvgSeq(101)))!.fvgs.where((z) => z.kind == 'FVG').toList();
      expect(b.where((z) => z.bull), hasLength(1));
      expect(b.firstWhere((z) => z.bull).lo, closeTo(100.5, 1e-9));
      expect(b.firstWhere((z) => z.bull).hi, closeTo(101, 1e-9));
      final s = analyzeSmc(mk(mir(fvgSeq(101))))!.fvgs.where((z) => z.kind == 'FVG' && !z.bull).toList();
      expect(s, hasLength(1));
      expect(s.first.lo, closeTo(99, 1e-9));
      expect(s.first.hi, closeTo(99.5, 1e-9));
    });
    test('T-FVG-03 batas sama persis bukan gap', () {
      final z = analyzeSmc(mk(fvgSeq(100.5)))!.fvgs.where((z) => z.kind == 'FVG' && z.bull);
      expect(z, isEmpty);
    });

    // FVG bullish lalu candle inversi; [tail] = candle sesudahnya
    List<List<double>> ifvgSeq(List<double> inv, {int tail = 5, double tailP = 100}) => [
          ...fvgSeq(101).sublist(0, 73),
          [103, 103.2, 102.8, 103], // c4 tenang
          inv, // candle inversi / uji
          ...flat(tail, tailP),
        ];
    test('T-IFVG-01/02 FVG bullish yang ditembus close = IFVG bearish; cermin = IFVG bullish', () {
      final z = analyzeSmc(mk(ifvgSeq([103, 103, 99, 100])))!.fvgs.where((z) => z.kind == 'IFVG').toList();
      expect(z, hasLength(1));
      expect(z.first.bull, isFalse);
      expect(z.first.lo, closeTo(100.5, 1e-9));
      expect(z.first.hi, closeTo(101, 1e-9));
      final m = analyzeSmc(mk(mir(ifvgSeq([103, 103, 99, 100]))))!.fvgs.where((z) => z.kind == 'IFVG').toList();
      expect(m, hasLength(1));
      expect(m.first.bull, isTrue);
    });
    test('T-IFVG-03 wick menembus tanpa close = tidak ada IFVG', () {
      final z = analyzeSmc(mk(ifvgSeq([103, 103, 99, 100.8], tailP: 100.8)))!.fvgs.where((z) => z.kind == 'IFVG');
      expect(z, isEmpty);
    });
    test('T-IFVG-04 close kembali menembus sisi asal = IFVG gugur', () {
      final seq = ifvgSeq([103, 103, 99, 100], tail: 0)..add([100, 102, 99.8, 101.5])..addAll(flat(3, 101.5));
      final z = analyzeSmc(mk(seq))!.fvgs.where((z) => z.kind == 'IFVG');
      expect(z, isEmpty);
    });
    test('T-IFVG-05 umur: 120 candle masih ada, 121 hilang', () {
      int cnt(int tail) => analyzeSmc(mk(ifvgSeq([103, 103, 99, 100], tail: tail)))!.fvgs.where((z) => z.kind == 'IFVG').length;
      expect(cnt(120), 1);
      expect(cnt(121), 0);
    });
    test('T-UI-01 IFVG tetap berjenis IFVG dan terpisah dari FVG (BISI/SIBI)', () {
      final z = analyzeSmc(mk(ifvgSeq([103, 103, 99, 100])))!.fvgs;
      expect(z.where((q) => q.kind == 'IFVG').every((q) => zoneName(q.kind, q.bull) == 'IFVG'), isTrue);
      expect(zoneName('FVG', true), 'BISI');
      expect(zoneName('FVG', false), 'SIBI');
    });
  });

  group('Tahap 1 – OB candle lawan arah terakhir + metadata', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    // dua candle bearish: B1 (lebih awal, low lebih rendah) dan B2 (terakhir, low lebih tinggi)
    List<List<double>> two() => [
          ...flat(70),
          [100, 102, 99.8, 101], // pivot high
          ...flat(3),
          [100.4, 100.5, 99.2, 99.7], // B1: low terendah
          ...flat(1),
          [100.2, 100.4, 99.6, 99.8], // B2: bearish terakhir
          [99.9, 103.5, 99.8, 103.2], // displacement + BOS
          ...flat(8, 103),
        ];
    test('OB bullish memakai candle bearish TERAKHIR (bukan low terendah) + metadata asal', () {
      final sm = analyzeSmc(mk(two()))!;
      final ob = sm.obs.where((z) => z.bull && z.kind == 'OB').single;
      expect(ob.lo, closeTo(99.6, 1e-9)); // B2
      expect(ob.hi, closeTo(100.4, 1e-9));
      expect(ob.originIdx, 70 + 1 + 3 + 1 + 1);
      expect(ob.brkIdx, ob.originIdx + 1);
      expect(ob.swingP, closeTo(102, 1e-9));
      expect(ob.why, isNotEmpty);
      // aturan lama (low terendah) akan memilih B1: bukti perbedaan perilaku
      final d = mk(two());
      var old = -1;
      for (var j = ob.brkIdx - 15; j < ob.brkIdx; j++) {
        if (d[j].c < d[j].o && (old == -1 || d[j].l <= d[old].l)) old = j;
      }
      // ignore: avoid_print
      print('OB lama: ${d[old].l}–${d[old].h}  | OB baru: ${ob.lo}–${ob.hi}');
      expect(old, isNot(ob.originIdx));
    });
    test('OB bearish memakai candle bullish TERAKHIR (cermin)', () {
      final ob = analyzeSmc(mk(mir(two())))!.obs.where((z) => !z.bull && z.kind == 'OB').single;
      expect(ob.lo, closeTo(99.6, 1e-9));
      expect(ob.hi, closeTo(100.4, 1e-9));
      expect(ob.swingP, closeTo(98, 1e-9));
    });
  });

  group('Tahap 1 – FVG valid vs berkualitas (metadata)', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    List<List<double>> seq(List<double> mid) => [
          ...flat(70),
          [100, 100.5, 99.5, 100], // c1
          mid, // c2
          [102.8, 104, 101, 103.5], // c3: low 101 > high c1 100.5 -> gap 100.5–101
          ...flat(6, 103),
        ];
    SmcZone fvg(List<Candle> c, bool bull) => analyzeSmc(c)!.fvgs.where((z) => z.kind == 'FVG' && z.bull == bull).single;

    test('body searah, body/range tepat 50%, body >= 0,8 ATR: berkualitas', () {
      final z = fvg(mk(seq([100, 103.75, 99.75, 102])), true);
      expect(z.qRatio, closeTo(0.5, 1e-12));
      expect(z.qBodyAtr, greaterThan(0.8));
      expect(z.quality, isTrue);
      expect(z.origLo, closeTo(100.5, 1e-9));
      expect(z.origHi, closeTo(101, 1e-9));
    });
    test('wick besar body kecil: tetap FVG valid (tidak hilang) tapi tidak berkualitas', () {
      final z = fvg(mk(seq([100, 103, 99.8, 100.5])), true);
      expect(z.quality, isFalse);
      expect(z.qRatio, lessThan(0.5));
    });
    test('body berlawanan arah gap: valid tapi tidak berkualitas', () {
      final z = fvg(mk(seq([102, 103, 99.8, 100.2])), true);
      expect(z.quality, isFalse);
    });
    test('cermin: FVG bearish berkualitas', () {
      final z = fvg(mk(mir(seq([100, 103.75, 99.75, 102]))), false);
      expect(z.quality, isTrue);
    });
    test('parameter eksperimen dapat diubah dan memengaruhi hanya metadata', () {
      final c = mk(seq([100, 103.75, 99.75, 102]));
      final before = analyzeSmc(c)!.fvgs.length;
      final keep = SmcParams.fvgBodyAtr;
      try {
        SmcParams.fvgBodyAtr = 50;
        final sm = analyzeSmc(c)!;
        expect(sm.fvgs.length, before);
        expect(sm.fvgs.firstWhere((z) => z.kind == 'FVG' && z.bull).quality, isFalse);
      } finally {
        SmcParams.fvgBodyAtr = keep;
      }
    });
  });

  group('Tahap 1 – status zona, IFVG parent, riwayat', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];

    // ---- OB bullish [99.6, 100.4] lalu candle uji ----
    List<List<double>> ob([List<double>? probe]) => [
          ...flat(70),
          [100, 102, 99.8, 101],
          ...flat(3),
          [100.2, 100.4, 99.6, 99.8], // OB
          [99.9, 103.5, 99.8, 103.2], // displacement + BOS
          ...flat(8, 103),
          if (probe != null) probe,
          ...flat(2, 103),
        ];
    SmcZone obZ(List<List<double>> r, {bool bear = false}) {
      final sm = analyzeSmc(mk(bear ? mir(r) : r))!;
      return [...sm.hist].firstWhere((z) => z.kind == 'OB' && z.bull == !bear);
    }

    test('T-OB-04 fresh / wick touch / close di dalam / partial / invalidated', () {
      expect(obZ(ob()).status, ZStatus.fresh);
      expect(obZ(ob()).touches, 0);
      final wick = obZ(ob([103, 103, 100.3, 102])); // wick masuk 12,5%, close di luar
      expect(wick.status, ZStatus.touched);
      expect(wick.wickOnly, isTrue);
      expect(wick.depth, closeTo(0.125, 1e-9));
      expect(wick.firstTouchPrice, closeTo(100.3, 1e-9));
      final body = obZ(ob([103, 103, 100.0, 100.3])); // close di dalam zona, depth 50% -> partial
      expect(body.wickOnly, isFalse);
      expect(body.status, ZStatus.partial);
      final part = obZ(ob([103, 103, 99.9, 102])); // wick 62,5% tanpa close di dalam
      expect(part.status, ZStatus.partial);
      expect(part.wickOnly, isTrue);
      final inv = obZ(ob([103, 103, 99.0, 99.5])); // close menembus sisi jauh
      expect(inv.status, ZStatus.invalidated);
    });
    test('OB invalidated tetap di riwayat tetapi tidak di daftar aktif dan tidak jadi kandidat setup', () {
      final sm = analyzeSmc(mk(ob([103, 103, 99.0, 99.5])))!;
      expect(sm.obs.where((z) => z.kind == 'OB'), isEmpty);
      expect(sm.hist.where((z) => z.kind == 'OB' && z.status == ZStatus.invalidated), hasLength(1));
      expect(sm.setup?.zone?.kind == 'OB', isNot(true));
    });
    test('cermin: OB bearish memakai arah penetrasi yang benar', () {
      final w = obZ(ob([103, 103, 100.3, 102]), bear: true); // cermin: wick naik ke dalam zona
      expect(w.status, ZStatus.touched);
      expect(w.depth, closeTo(0.125, 1e-9));
      expect(obZ(ob([103, 103, 99.9, 102]), bear: true).status, ZStatus.partial);
      expect(obZ(ob([103, 103, 99.0, 99.5]), bear: true).status, ZStatus.invalidated);
    });
    test('OB tidak pernah FILLED (definisi FILLED hanya untuk FVG)', () {
      expect(obZ(ob([103, 103, 99.7, 102])).status, isNot(ZStatus.filled));
    });
    test('EXPIRED: umur OB parameter yang dapat diubah; tetap di riwayat, tidak jadi kandidat', () {
      final keep = SmcParams.obMaxAge;
      try {
        SmcParams.obMaxAge = 5;
        final sm = analyzeSmc(mk(ob()))!;
        final z = sm.hist.firstWhere((q) => q.kind == 'OB');
        expect(z.status, ZStatus.expired);
        expect(sm.setup?.zone?.kind == 'OB', isNot(true));
      } finally {
        SmcParams.obMaxAge = keep;
      }
      expect(obZ(ob()).status, ZStatus.fresh);
    });

    // ---- FVG bullish [100.5, 101] (candle tengah idx 71) lalu candle uji ----
    List<List<double>> fv([List<double>? probe]) => [
          ...flat(70),
          [100, 100.5, 99.5, 100],
          [100, 103, 99.8, 102.8],
          [102.8, 104, 101, 103.5],
          ...flat(6, 103),
          if (probe != null) probe,
          ...flat(2, 103),
        ];
    SmcZone fz(List<List<double>> r) => analyzeSmc(mk(r))!.hist.firstWhere((z) => z.kind == 'FVG' && z.bull && z.from == 71);

    test('T-FVG-05 partial lalu full fill: status benar dan batas asli tetap', () {
      final t = fz(fv([103, 103, 100.9, 102]));
      expect(t.status, ZStatus.touched);
      final p = fz(fv([103, 103, 100.7, 102])); // depth 60%
      expect(p.status, ZStatus.partial);
      expect(p.origLo, closeTo(100.5, 1e-9));
      expect(p.origHi, closeTo(101, 1e-9));
      final f = fz(fv([103, 103, 100.4, 101.5])); // wick menembus seluruh gap, close tetap di atas
      expect(f.status, ZStatus.filled);
      final i = fz(fv([103, 103, 99.5, 100.0])); // close menembus sisi jauh
      expect(i.status, ZStatus.invalidated);
      // FVG yang terisi penuh tidak aktif, tetapi tetap di riwayat
      final sm = analyzeSmc(mk(fv([103, 103, 100.4, 101.5])))!;
      expect(sm.fvgs.where((q) => q.kind == 'FVG' && q.bull && q.from == 71), isEmpty);
    });
    test('FVG partial aktif: batas aktif menyusut, batas asli tetap', () {
      final sm = analyzeSmc(mk(fv([103, 103, 100.7, 102])))!;
      final a = sm.fvgs.firstWhere((q) => q.kind == 'FVG' && q.bull && q.from == 71);
      expect(a.hi, closeTo(100.7, 1e-9));
      expect(a.origHi, closeTo(101, 1e-9));
      expect(a.status, ZStatus.partial);
    });

    // ---- IFVG: FVG bullish lalu candle inversi (idx 74); FVG induk idx 71 ----
    List<List<double>> iv([List<double>? after]) => [
          ...fv().sublist(0, 73),
          [103, 103.2, 102.8, 103],
          [103, 103, 99, 100], // inversi: close di bawah 100.5
          if (after != null) after,
          ...flat(4, 100),
        ];
    test('T-IFVG parent dapat ditelusuri, termasuk saat induk sudah tidak aktif', () {
      final sm = analyzeSmc(mk(iv()))!;
      final z = sm.fvgs.firstWhere((q) => q.kind == 'IFVG');
      expect(z.parent, 71);
      expect(z.invIdx, 74);
      final parent = sm.hist.where((q) => q.kind == 'FVG' && q.from == z.parent && q.bull).single;
      expect(parent.status, ZStatus.invalidated); // induk tidak aktif
      expect(sm.fvgs.where((q) => q.kind == 'FVG' && q.from == 71), isEmpty);
    });
    test('IFVG gugur: tetap di riwayat dengan parent, tidak di daftar aktif', () {
      final sm = analyzeSmc(mk(iv([100, 102, 99.8, 101.5])))!;
      expect(sm.fvgs.where((q) => q.kind == 'IFVG'), isEmpty);
      final z = sm.hist.firstWhere((q) => q.kind == 'IFVG' && q.parent == 71);
      expect(z.status, ZStatus.invalidated);
    });
    test('IFVG umur melewati batas: EXPIRED di riwayat', () {
      final keep = SmcParams.ifvgMaxAge;
      try {
        SmcParams.ifvgMaxAge = 2;
        final sm = analyzeSmc(mk(iv()))!;
        expect(sm.fvgs.where((q) => q.kind == 'IFVG'), isEmpty);
        expect(sm.hist.firstWhere((q) => q.kind == 'IFVG').status, ZStatus.expired);
      } finally {
        SmcParams.ifvgMaxAge = keep;
      }
    });

    test('invarian pada data acak: status konsisten dengan touches, zona aktif tidak invalidated/filled/expired menjadi kandidat', () {
      for (var seed = 1; seed <= 12; seed++) {
        final sm = analyzeSmc(walk(400, seed: seed, vol: 1 + (seed % 3) * 0.5))!;
        for (final z in [...sm.obs, ...sm.fvgs]) {
          expect(z.status == ZStatus.invalidated || z.status == ZStatus.filled, isFalse, reason: 'seed $seed ${z.kind}');
          if (z.status != ZStatus.expired) expect(z.status == ZStatus.fresh, z.touches == 0, reason: 'seed $seed ${z.kind}');
        }
        final sz = sm.setup?.zone;
        if (sz != null) {
          expect([ZStatus.invalidated, ZStatus.filled, ZStatus.expired].contains(sz.status), isFalse, reason: 'seed $seed');
        }
        for (final z in sm.hist.where((q) => q.kind == 'IFVG')) {
          expect(z.parent, isNotNull);
          expect(z.invIdx, isNotNull);
        }
      }
    });
  });

  group('Pemeriksaan Tahap 1 – batas asli, prioritas status, konsumen zona, indeks', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    // FVG bullish [100.5, 101], candle tengah idx 71; [probes] = candle uji berurutan
    List<List<double>> fv(List<List<double>> probes, {double tail = 103}) => [
          ...flat(70),
          [100, 100.5, 99.5, 100],
          [100, 103, 99.8, 102.8],
          [102.8, 104, 101, 103.5],
          ...flat(6, 103),
          ...probes,
          ...flat(2, tail),
        ];
    SmcZone hz(List<List<double>> p, {bool bear = false}) {
      final r = fv(p);
      return analyzeSmc(mk(bear ? mir(r) : r))!.hist.firstWhere((z) => z.kind == 'FVG' && z.bull == !bear && z.from == 71);
    }

    test('1. kedalaman/PARTIAL/FILLED memakai batas ASLI walau batas aktif menyusut', () {
      // candle 1 wick ke 100.7 (batas aktif menyusut jadi 100.7); candle 2 hanya low 100.8 (di atas batas aktif, di dalam gap asli)
      final z = hz([[103, 103, 100.7, 102], [103, 103, 100.8, 102]]);
      expect(z.status, ZStatus.partial);
      expect(z.depth, closeTo(0.6, 1e-9)); // dari batas asli (101-100.7)/0.5
      // dua candle masing-masing menembus lebih dalam bertahap sampai 100.55: depth 0.9, belum FILLED
      final z2 = hz([[103, 103, 100.7, 102], [103, 103, 100.55, 102]]);
      expect(z2.status, ZStatus.partial);
      expect(z2.depth, closeTo(0.9, 1e-9));
      // baru FILLED saat wick mencapai batas jauh asli (100.5)
      expect(hz([[103, 103, 100.7, 102], [103, 103, 100.5, 102]]).status, ZStatus.filled);
      expect(hz([[103, 103, 100.7, 102], [103, 103, 100.5, 102]]).origLo, closeTo(100.5, 1e-9));
    });
    test('2a. wick menembus seluruh gap tanpa close melewati sisi jauh = FILLED (bull dan cermin bear)', () {
      expect(hz([[103, 103, 100.4, 101.5]]).status, ZStatus.filled);
      expect(hz([[103, 103, 100.4, 101.5]], bear: true).status, ZStatus.filled);
    });
    test('2b. close melewati sisi jauh = INVALIDATED; wick + close pada candle SAMA = INVALIDATED (prioritas)', () {
      expect(hz([[103, 103, 99.5, 100.0]]).status, ZStatus.invalidated); // wick dan close di candle yang sama
      expect(hz([[103, 103, 99.5, 100.0]], bear: true).status, ZStatus.invalidated);
      // close tepat di sisi jauh bukan penembusan (strict)
      expect(hz([[103, 103, 100.0, 100.5]]).status, ZStatus.filled);
    });
    test('2c. urutan waktu: FILLED lebih dulu tetap FILLED; PARTIAL lalu close tembus = INVALIDATED', () {
      expect(hz([[103, 103, 100.4, 101.5], [101.5, 101.5, 99.0, 99.5]]).status, ZStatus.filled);
      expect(hz([[103, 103, 100.7, 102], [102, 102, 99.0, 99.5]]).status, ZStatus.invalidated);
    });
    test('3. konsumen zona: EXPIRED/FILLED/INVALIDATED tidak ada di Smc.live, setup, maupun daftar aktif', () {
      final sm = analyzeSmc(mk(fv([[103, 103, 100.4, 101.5]])))!; // FILLED
      expect(sm.live.where((z) => z.kind == 'FVG' && z.from == 71), isEmpty);
      final sm2 = analyzeSmc(mk(fv([[103, 103, 99.5, 100.0]], tail: 100)))!; // INVALIDATED; harga tetap di bawah sisi asal sehingga IFVG sah
      expect(sm2.live.where((z) => z.kind == 'FVG' && z.from == 71), isEmpty);
      expect(sm2.live.where((z) => z.kind == 'IFVG' && z.parent == 71), isNotEmpty); // IFVG sah dari induk invalid tetap aktif
      final ob = <List<double>>[
        ...flat(70),
        [100, 102, 99.8, 101],
        ...flat(3),
        [100.2, 100.4, 99.6, 99.8],
        [99.9, 103.5, 99.8, 103.2],
        ...flat(8, 103),
      ];
      final keep = SmcParams.obMaxAge;
      try {
        SmcParams.obMaxAge = 5;
        final sm3 = analyzeSmc(mk(ob))!;
        expect(sm3.obs.where((z) => z.kind == 'OB'), isNotEmpty); // masih ditampilkan
        expect(sm3.live.where((z) => z.kind == 'OB'), isEmpty); // tetapi bukan kandidat/konteks keputusan
        expect(sm3.setup?.zone?.kind == 'OB', isNot(true));
      } finally {
        SmcParams.obMaxAge = keep;
      }
      // acak: tidak satu pun zona live berstatus akhir
      for (var seed = 1; seed <= 12; seed++) {
        final s = analyzeSmc(walk(400, seed: seed, vol: 1 + (seed % 3) * 0.5))!;
        for (final z in s.live) {
          expect([ZStatus.expired, ZStatus.filled, ZStatus.invalidated].contains(z.status), isFalse);
        }
      }
    });
    test('4. indeks metadata menunjuk candle yang sama saat candle bertambah dan saat jendela data bergeser', () {
      final all = mk([
        ...flat(80),
        [100, 102, 99.8, 101],
        ...flat(3),
        [100.2, 100.4, 99.6, 99.8], // OB
        [99.9, 103.5, 99.8, 103.2], // BOS
        ...flat(3, 103),
        [103, 103.2, 102.8, 103],
        [103, 103, 99, 100], // inversi FVG (bullish) -> IFVG
        ...flat(6, 100),
      ]);
      Map<String, DateTime> pts(List<Candle> d) {
        final sm = analyzeSmc(d)!;
        final m = <String, DateTime>{};
        for (final z in sm.hist) {
          m['${z.kind}${z.bull}-origin'] = d[z.originIdx].t;
          m['${z.kind}${z.bull}-brk'] = d[z.brkIdx].t;
          if (z.parent != null) m['${z.kind}${z.bull}-parent'] = d[z.parent!].t;
          if (z.invIdx != null) m['${z.kind}${z.bull}-inv'] = d[z.invIdx!].t;
        }
        return m;
      }

      final base = pts(all.sublist(0, all.length - 4)); // tanpa 4 candle terakhir
      final more = pts(all); // candle bertambah
      final shifted = pts(all.sublist(10)); // 10 candle awal terbuang (jendela bergeser)
      expect(base, isNotEmpty);
      for (final e in base.entries) {
        expect(more[e.key], e.value, reason: 'bertambah: ${e.key}');
        expect(shifted[e.key], e.value, reason: 'bergeser: ${e.key}');
      }
      // dan tiap indeks menunjuk candle bermakna: parent = candle tengah FVG, inv = candle yang close-nya menembus
      final sm = analyzeSmc(all)!;
      final ifv = sm.hist.firstWhere((z) => z.kind == 'IFVG');
      expect(all[ifv.parent!].h - all[ifv.parent!].l, greaterThan(3));
      expect(all[ifv.invIdx!].c, lessThan(ifv.origLo!));
      final ob = sm.hist.firstWhere((z) => z.kind == 'OB');
      expect(all[ob.originIdx].c, lessThan(all[ob.originIdx].o));
      expect(all[ob.brkIdx].c, greaterThan(ob.swingP!));
    });
  });

  group('Tahap 2A – BOS dan INIT (metadata, tanpa mengubah sinyal)', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    // pivot high 102 (idx 70); break pertama (INIT) idx 74; pivot high 104 (idx 78); BOS idx 82; pivot low 102 (idx 86); CHoCH idx 90
    List<List<double>> full() => [
          ...flat(70),
          [100, 102, 99.8, 101], // 70 pivot high
          ...flat(3),
          [99.9, 103.5, 99.8, 103.2], // 74 INIT (close > 102)
          ...flat(3, 103),
          [103, 104, 102.8, 103.5], // 78 pivot high 104
          ...flat(3, 103),
          [103.2, 105.2, 103.1, 105], // 82 BOS (close > 104)
          ...flat(3, 105),
          [105, 105.1, 102, 102.5], // 86 pivot low 102
          ...flat(3, 104),
          [103.5, 103.6, 100.5, 101], // 90 CHoCH (close < 102)
          ...flat(2, 101),
        ];
    test('urutan INIT -> BOS -> CHoCH dengan prevTrend, level, close, dan konfirmasi pivot', () {
      final sm = analyzeSmc(mk(full()))!;
      final b = sm.breaks;
      expect(b.map((e) => e.kind).toList(), [BreakKind.init, BreakKind.bos, BreakKind.choch]);
      expect(b.map((e) => e.prevTrend).toList(), [0, 1, 1]);
      expect(b.map((e) => e.bull).toList(), [true, true, false]);
      expect(b.map((e) => e.to).toList(), [74, 82, 90]);
      expect(b.map((e) => e.pivotIdx).toList(), [70, 78, 86]);
      expect(b.map((e) => e.pivotConfirmedAt).toList(), [73, 81, 89]); // pivot + k (k=3)
      expect(b[0].p, closeTo(102, 1e-9));
      expect(b[1].p, closeTo(104, 1e-9));
      expect(b[2].p, closeTo(102, 1e-9));
      expect(b[0].closeP, closeTo(103.2, 1e-9));
      expect(b[1].closeP, closeTo(105, 1e-9));
      expect(b[2].closeP, closeTo(101, 1e-9));
    });
    test('INIT bukan BOS terkonfirmasi dan bukan MSS; label UI tidak berubah', () {
      final b = analyzeSmc(mk(full()))!.breaks;
      expect(b[0].isBos, isFalse);
      expect(b[0].choch, isFalse);
      expect(b[0].label, 'BOS'); // tampilan lama dipertahankan
      expect(b[1].isBos, isTrue);
      expect(b[1].label, 'BOS');
      expect(b[2].isBos, isFalse);
      expect(b[2].choch, isTrue);
      expect(b[2].label, b[2].typeName); // CHoCH atau MSS sesuai displacement
      expect(b[2].label, isIn(['CHoCH', 'MSS']));
    });
    test('close tepat di level bukan break; wick tanpa close bukan break (strict)', () {
      List<List<double>> one(double close, double high) => [
            ...flat(70),
            [100, 102, 99.8, 101],
            ...flat(3),
            [99.9, high, 99.8, close],
            ...flat(4, 101),
          ];
      expect(analyzeSmc(mk(one(102.0, 103)))!.breaks, isEmpty); // close == level
      expect(analyzeSmc(mk(one(101.5, 105)))!.breaks, isEmpty); // wick jauh, close di bawah
      expect(analyzeSmc(mk(one(102.01, 103)))!.breaks, hasLength(1));
    });
    test('k=2 mengubah konfirmasi pivot (pivot + k)', () {
      final b = analyzeSmc(mk(full()), k: 2)!.breaks;
      expect(b.first.pivotConfirmedAt, b.first.pivotIdx + 2);
    });
    test('tanpa regresi: bull/choch/level/indeks identik dengan algoritma lama pada data acak', () {
      // referensi: salinan logika break lama (tanpa metadata baru)
      List<List<Object>> ref(List<Candle> d, int k) {
        final n = d.length, s0 = math.max(0, n - 600);
        final isH = List<bool>.filled(n, false), isL = List<bool>.filled(n, false);
        for (var i = s0 + k; i < n - k; i++) {
          var hh = true, ll = true;
          for (var j = i - k; j <= i + k; j++) {
            if (j == i) continue;
            if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
            if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
          }
          isH[i] = hh;
          isL[i] = ll;
        }
        var trend = 0, hIdx = -1, lIdx = -1;
        var hP = 0.0, lP = 0.0, hB = true, lB = true;
        final out = <List<Object>>[];
        for (var i = s0; i < n; i++) {
          final pi = i - k;
          if (pi >= s0 + k) {
            if (isH[pi]) {
              hIdx = pi;
              hP = d[pi].h;
              hB = false;
            }
            if (isL[pi]) {
              lIdx = pi;
              lP = d[pi].l;
              lB = false;
            }
          }
          if (!hB && d[i].c > hP) {
            out.add([hIdx, i, hP, true, trend == -1]);
            trend = 1;
            hB = true;
          } else if (!lB && d[i].c < lP) {
            out.add([lIdx, i, lP, false, trend == 1]);
            trend = -1;
            lB = true;
          }
        }
        return out.length > 6 ? out.sublist(out.length - 6) : out;
      }

      var total = 0;
      for (var seed = 1; seed <= 12; seed++) {
        for (final k in [2, 3]) {
          final d = walk(350, seed: seed, vol: 1 + (seed % 3) * 0.5);
          final got = analyzeSmc(d, k: k)!.breaks;
          final want = ref(d, k);
          expect(got.length, want.length, reason: 'seed $seed k $k');
          for (var i = 0; i < got.length; i++) {
            expect([got[i].from, got[i].to, got[i].p, got[i].bull, got[i].choch], want[i], reason: 'seed $seed k $k #$i');
          }
          // kind konsisten dengan bendera lama
          for (final b in got) {
            if (b.kind == BreakKind.choch) expect(b.choch, isTrue);
            if (b.kind == BreakKind.bos || b.kind == BreakKind.init) expect(b.choch, isFalse);
          }
          total += got.length;
        }
      }
      expect(total, greaterThan(20)); // tes bermakna: ada break yang dibandingkan
    });
    test('tanpa repaint: candle berjalan dibuang closedOnly sehingga tidak ada break dari candle yang belum selesai', () {
      final now = DateTime.now().toUtc();
      final base = <Candle>[
        for (var i = 0; i < 80; i++) Candle(now.subtract(Duration(minutes: 15 * (90 - i))), 100, 100.5, 99.5, 100, 1),
      ];
      // pivot high 102 lalu 3 candle rendah, semuanya sudah close
      base[70] = Candle(base[70].t, 100, 102, 99.8, 101, 1);
      final closed = analyzeSmc(closedOnly(base, '15m', 'XAUUSD'))!;
      expect(closed.breaks, isEmpty);
      // candle berjalan (open 1 menit lalu) yang CLOSE sementara di atas 102 harus diabaikan
      final forming = [...base, Candle(now.subtract(const Duration(minutes: 1)), 100, 104, 99.9, 103.5, 1)];
      final cut = closedOnly(forming, '15m', 'XAUUSD');
      expect(cut.length, base.length);
      expect(analyzeSmc(cut)!.breaks, isEmpty);
      // tanpa pemotongan, struktur akan berubah: inilah repaint yang dicegah closedOnly
      expect(analyzeSmc(forming)!.breaks, isNotEmpty);
      // setelah candle itu selesai (15 menit berlalu) barulah break sah
      final done = [...base, Candle(now.subtract(const Duration(minutes: 16)), 100, 104, 99.9, 103.5, 1)];
      expect(closedOnly(done, '15m', 'XAUUSD').length, done.length);
    });
  });

  group('Tahap 2B – CHoCH vs MSS (displacement sebagai metadata)', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    // INIT bullish (idx 74) -> pivot low 102 (idx 91) -> candle break [brk] idx 95 -> [next] idx 96
    List<List<double>> cho(List<double> brk, List<double> next) => [
          ...flat(70),
          [100, 102, 99.8, 101],
          ...flat(3),
          [99.9, 103.5, 99.8, 103.2],
          ...flat(16, 103),
          [103, 103.5, 102, 102.5],
          ...flat(3, 103),
          brk,
          next,
          ...flat(3, 101.5),
        ];
    const noFvg = [101.0, 102.6, 100.8, 101.2]; // high >= low candle sebelum break (102.5): tidak ada gap
    SmcBreak last(List<List<double>> r) => analyzeSmc(mk(r))!.breaks.last;
    double atrBefore(List<Candle> d, int i) {
      var s = 0.0;
      for (var j = i - 14; j < i; j++) {
        s += math.max(d[j].h - d[j].l, math.max((d[j].h - d[j - 1].c).abs(), (d[j].l - d[j - 1].c).abs()));
      }
      return s / 14;
    }

    test('MSS bearish: ATR dan body/range terpenuhi, FVG tidak; metadata tiap kriteria terpisah', () {
      final d = mk(cho([103, 103.1, 100.0, 100.2], noFvg));
      final b = analyzeSmc(d)!.breaks.last;
      expect(b.kind, BreakKind.choch);
      expect(b.to, 95);
      expect(b.dispBodyAtr, isTrue);
      expect(b.dispRatio, isTrue);
      expect(b.dirOk, isTrue);
      expect(b.dispFvg, isFalse);
      expect(b.displacement, isTrue);
      expect(b.isMss, isTrue);
      expect(b.typeName, 'MSS');
      expect(b.label, 'MSS'); // CHoCH + displacement
      expect(b.dispWhy, contains('FVG ✗'));
    });
    test('ATR dihitung dari 14 candle SEBELUM break candle (tidak memasukkan break candle)', () {
      final d = mk(cho([103, 103.1, 100.0, 100.2], noFvg));
      final b = analyzeSmc(d)!.breaks.last;
      expect(b.atrPrev, closeTo(atrBefore(d, 95), 1e-9));
      // bila break candle ikut dihitung, ATR akan lebih besar: membuktikan ia memang dikeluarkan
      var incl = 0.0;
      for (var j = 95 - 13; j <= 95; j++) {
        incl += math.max(d[j].h - d[j].l, math.max((d[j].h - d[j - 1].c).abs(), (d[j].l - d[j - 1].c).abs()));
      }
      expect(b.atrPrev, lessThan(incl / 14));
      expect(b.bodyAtr, closeTo(2.8 / b.atrPrev, 1e-9));
      expect(b.bodyRatio, closeTo(2.8 / 3.1, 1e-9));
    });
    test('MSS bullish (cermin)', () {
      final b = last(mir(cho([103, 103.1, 100.0, 100.2], noFvg)));
      expect(b.bull, isTrue);
      expect(b.kind, BreakKind.choch);
      expect(b.isMss, isTrue);
      expect(b.dirOk, isTrue);
    });
    test('body besar dengan wick panjang (ATR ✓, body/range ✗): CHoCH biasa', () {
      final b = last(cho([102.9, 106, 100.0, 101.0], noFvg));
      expect(b.dispBodyAtr, isTrue);
      expect(b.dispRatio, isFalse);
      expect(b.isMss, isFalse);
      expect(b.typeName, 'CHoCH');
      expect(b.label, 'CHoCH'); // tanpa displacement: label UI bukan MSS
    });
    test('ATR terpenuhi, body/range sedikit di bawah 0,6: CHoCH biasa; parameter eksperimen dapat diubah', () {
      final r = cho([102.9, 103.0, 99.8, 101.0], noFvg); // body 1,9 / range 3,2 = 0,59375
      final b = last(r);
      expect(b.dispBodyAtr, isTrue);
      expect(b.dispRatio, isFalse);
      expect(b.isMss, isFalse);
      final keep = SmcParams.mssBodyRatio;
      try {
        SmcParams.mssBodyRatio = 0.55;
        expect(last(r).isMss, isTrue);
      } finally {
        SmcParams.mssBodyRatio = keep;
      }
    });
    test('body/range terpenuhi tetapi ATR tidak: CHoCH biasa', () {
      final b = last(cho([102.5, 102.6, 101.6, 101.8], [101.8, 102.6, 101.7, 101.9]));
      expect(b.dispRatio, isTrue);
      expect(b.dispBodyAtr, isFalse);
      expect(b.dispFvg, isFalse);
      expect(b.isMss, isFalse);
    });
    test('FVG terbentuk tetapi ATR/ratio tidak: tetap MSS lewat kriteria FVG saja', () {
      final b = last(cho([102.4, 102.5, 101.5, 101.9], [101.0, 101.2, 100.5, 101.0]));
      expect(b.dispBodyAtr, isFalse);
      expect(b.dispRatio, isFalse);
      expect(b.dispFvg, isTrue);
      expect(b.isMss, isTrue);
    });
    test('hanya salah satu kriteria dan tanpa FVG: bukan MSS (CHoCH biasa)', () {
      final b = last(cho([102.4, 102.5, 101.5, 101.9], [101.9, 102.6, 101.5, 101.9]));
      expect(b.dispBodyAtr, isFalse);
      expect(b.dispRatio, isFalse);
      expect(b.dispFvg, isFalse);
      expect(b.isMss, isFalse);
      expect(b.kind, BreakKind.choch);
      expect(b.typeName, 'CHoCH');
    });
    test('body berlawanan arah break: displacement ATR/ratio tidak sah', () {
      final b = last(cho([99.0, 101.9, 98.9, 101.0], noFvg)); // break turun tetapi body bullish
      expect(b.dispBodyAtr, isTrue);
      expect(b.dispRatio, isTrue);
      expect(b.dirOk, isFalse);
      expect(b.isMss, isFalse);
    });
    test('BOS dan INIT dengan displacement kuat tetap BOS/INIT, bukan MSS', () {
      final d = mk(cho([103, 103.1, 100.0, 100.2], noFvg));
      final init = analyzeSmc(d)!.breaks.first;
      expect(init.kind, BreakKind.init); // break pertama setelah kondisi sideways
      expect(init.displacement, isTrue);
      expect(init.isMss, isFalse);
      expect(init.typeName, 'INIT');
      // BOS searah dengan candle displacement
      final r = <List<double>>[
        ...flat(70),
        [100, 102, 99.8, 101],
        ...flat(3),
        [99.9, 103.5, 99.8, 103.2],
        ...flat(3, 103),
        [103, 104, 102.8, 103.5],
        ...flat(3, 103),
        [103.2, 105.2, 103.1, 105],
        ...flat(3, 105),
      ];
      final bos = analyzeSmc(mk(r))!.breaks.last;
      expect(bos.kind, BreakKind.bos);
      expect(bos.displacement, isTrue);
      expect(bos.isMss, isFalse);
      expect(bos.typeName, 'BOS');
    });
    test('candle sesudah break belum ada: FVG menunggu; klasifikasi hanya berubah setelah candle berikut SELESAI', () {
      final full = cho([102.4, 102.5, 101.5, 101.9], [101.0, 101.2, 100.5, 101.0]);
      final pend = analyzeSmc(mk(full.sublist(0, 96)))!.breaks.last; // break candle = candle terakhir
      expect(pend.to, 95);
      expect(pend.fvgPending, isTrue);
      expect(pend.dispFvg, isFalse);
      expect(pend.isMss, isFalse);
      expect(pend.dispWhy, contains('menunggu'));
      expect(pend.label, 'CHoCH');
      final done = analyzeSmc(mk(full.sublist(0, 97)))!.breaks.last;
      expect(done.fvgPending, isFalse);
      expect(done.isMss, isTrue);
      expect(done.label, 'MSS');
    });
    test('candle break yang belum selesai dibuang closedOnly: tidak ada CHoCH/MSS dari candle berjalan', () {
      final r = cho([103, 103.1, 100.0, 100.2], noFvg).sublist(0, 95); // sampai sebelum break
      final base = mk(r);
      final now = DateTime.now().toUtc();
      final forming = [...base, Candle(now.subtract(const Duration(minutes: 1)), 103, 103.1, 100.0, 100.2, 1)];
      final cut = closedOnly(forming, '15m', 'XAUUSD');
      expect(cut.length, base.length);
      expect(analyzeSmc(cut)!.breaks.where((b) => b.kind == BreakKind.choch), isEmpty);
      expect(analyzeSmc(forming)!.breaks.where((b) => b.kind == BreakKind.choch), isNotEmpty); // repaint yang dicegah
    });
    test('tanpa regresi: bendera lama (choch/bull/level) tidak berubah oleh klasifikasi baru', () {
      for (var seed = 1; seed <= 12; seed++) {
        for (final b in analyzeSmc(walk(350, seed: seed, vol: 1 + (seed % 3) * 0.5))!.breaks) {
          expect(b.label, b.choch ? (b.isMss ? 'MSS' : 'CHoCH') : 'BOS');
          if (b.isMss) expect(b.choch, isTrue);
          if (b.kind != BreakKind.choch) expect(b.isMss, isFalse);
        }
      }
    });
  });

  group('Tahap 2B – konfirmasi MSS tanpa backdating', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    List<List<double>> cho(List<double> brk, List<double> next) => [
          ...flat(70),
          [100, 102, 99.8, 101],
          ...flat(3),
          [99.9, 103.5, 99.8, 103.2],
          ...flat(16, 103),
          [103, 103.5, 102, 102.5],
          ...flat(3, 103),
          brk,
          next,
          ...flat(3, 101.5),
        ];
    const noFvg = [101.0, 102.6, 100.8, 101.2];
    SmcBreak at95(List<List<double>> r, {bool bull = false}) => analyzeSmc(mk(r))!.breaks.firstWhere((b) => b.to == 95);

    test('jalur ATR: MSS terkonfirmasi di candle break tanpa menunggu candle ketiga', () {
      final sm = analyzeSmc(mk(cho([103, 103.1, 100.0, 100.2], noFvg).sublist(0, 96)))!; // break candle = candle terakhir
      final b = sm.breaks.last;
      expect(b.to, 95);
      expect(b.fvgPending, isTrue); // info FVG belum ada, tetapi jalur ATR sudah lengkap
      expect(b.isMss, isTrue);
      expect(b.confirmedAt, 95);
      expect(b.confirmedAt, b.breakIdx);
      expect(structFeat(sm, false, 96), 'mss_d');
    });
    test('jalur FVG: belum MSS final sebelum candle ketiga selesai; confirmedAt = candle sesudah break (beda dari breakIdx)', () {
      final full = cho([102.4, 102.5, 101.5, 101.9], [101.0, 101.2, 100.5, 101.0]);
      final p = analyzeSmc(mk(full.sublist(0, 96)))!;
      final pb = p.breaks.last;
      expect(pb.fvgPending, isTrue);
      expect(pb.isMss, isFalse);
      expect(pb.confirmedAt, isNull);
      expect(structFeat(p, false, 96), 'choch_p'); // bukan mss_d: tidak ada backdating
      final f = analyzeSmc(mk(full.sublist(0, 97)))!;
      final fb = f.breaks.firstWhere((b) => b.to == 95);
      expect(fb.isMss, isTrue);
      expect(fb.breakIdx, 95);
      expect(fb.confirmedAt, 96);
      expect(fb.confirmedAt, isNot(fb.breakIdx));
      expect(structFeat(f, false, 97), 'mss_d');
    });
    test('CHoCH tanpa displacement: choch_nd; lebih dari 40 candle lalu: tidak dicatat', () {
      final r = cho([102.4, 102.5, 101.5, 101.9], [101.9, 102.6, 101.5, 101.9]);
      expect(structFeat(analyzeSmc(mk(r))!, false, r.length), 'choch_nd');
      final old = [...r, ...flat(45, 101.5)];
      expect(structFeat(analyzeSmc(mk(old))!, false, old.length), isNull);
      expect(structFeat(analyzeSmc(mk(r))!, true, r.length), isNull); // arah setup berbeda
    });
    test('FVG berlawanan arah tidak mengonfirmasi: break bearish dengan gap bullish, dan sebaliknya', () {
      final bearBreakUpGap = cho([102.4, 102.5, 101.5, 101.9], [105, 106, 104.5, 105.5]); // candle sesudahnya melompat NAIK
      final b = at95(bearBreakUpGap);
      expect(b.bull, isFalse);
      expect(b.dispFvg, isFalse);
      expect(b.isMss, isFalse);
      final bullBreakDownGap = mir(bearBreakUpGap);
      final m = at95(bullBreakDownGap);
      expect(m.bull, isTrue);
      expect(m.dispFvg, isFalse);
      expect(m.isMss, isFalse);
    });
    test('FVG searah mengonfirmasi: bullish untuk break bullish (cermin), bearish untuk break bearish', () {
      final r = cho([102.4, 102.5, 101.5, 101.9], [101.0, 101.2, 100.5, 101.0]);
      expect(at95(r).dispFvg, isTrue);
      final m = at95(mir(r));
      expect(m.bull, isTrue);
      expect(m.dispFvg, isTrue);
      expect(m.isMss, isTrue);
      expect(m.confirmedAt, 96);
    });
    test('INIT dan BOS tidak pernah mendapat fitur MSS walau displacement kuat', () {
      final sm = analyzeSmc(mk(cho([103, 103.1, 100.0, 100.2], noFvg).sublist(0, 80)))!; // hanya INIT bullish
      expect(sm.breaks.single.kind, BreakKind.init);
      expect(sm.breaks.single.displacement, isTrue);
      expect(structFeat(sm, true, 80), isNull);
    });
  });

  group('Tahap 2C – internal vs major trend', () {
    final t0 = DateTime.utc(2026, 1, 5);
    List<Candle> mk(List<List<double>> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 15 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 1)];
    List<List<double>> flat(int n, [double p = 100]) => [for (var i = 0; i < n; i++) [p, p + 0.5, p - 0.5, p]];
    List<List<double>> mir(List<List<double>> r) => [for (final c in r) [200 - c[0], 200 - c[2], 200 - c[1], 200 - c[3]]];
    // pivot besar 110 (k=10) -> turun -> pivot low besar 85 -> close 84 (idx 62): major bearish -> pantulan kecil, CHoCH internal bullish (idx 70)
    List<List<double>> maj() => [
          ...flat(40),
          [100, 110, 99.8, 105],
          for (var t = 1; t <= 10; t++) [105 - (t - 1) * 1.5, 105 - (t - 1) * 1.5 + 0.2, 105 - t * 1.5 - 0.2, 105 - t * 1.5],
          [90, 90.2, 85, 88],
          ...flat(10, 90),
          [90, 90.2, 83.0, 84], // 62: close < 85
          [84, 85.5, 83.8, 85],
          [85, 87, 84.8, 86.8],
          [86.8, 89, 86.6, 88.8],
          [88.8, 92, 88.6, 91.5], // 66: pivot high kecil 92
          [91.5, 91.8, 89, 90],
          [90, 91, 88.5, 89],
          [89, 90.5, 88, 89.5],
          [89.5, 94, 89.4, 93.5], // 70: close > 92
          ...flat(3, 93),
        ];
    test('internal bullish tetapi major bearish: conflict benar', () {
      final sm = analyzeSmc(mk(maj()))!;
      expect(sm.trend, 1);
      expect(sm.trendInternal, 1);
      expect(sm.trendMajor, -1);
      expect(sm.conflict, isTrue);
    });
    test('internal bearish tetapi major bullish (cermin)', () {
      final sm = analyzeSmc(mk(mir(maj())))!;
      expect(sm.trend, -1);
      expect(sm.trendMajor, 1);
      expect(sm.conflict, isTrue);
    });
    test('searah: tidak conflict; sebelum break ada salah satu 0: tidak conflict', () {
      final a = analyzeSmc(mk(maj().sublist(0, 63)))!; // break turun di idx 62: internal -1 dan major -1
      expect(a.trend, -1);
      expect(a.trendMajor, -1);
      expect(a.conflict, isFalse);
      final b = analyzeSmc(mk(maj().sublist(0, 62)))!; // belum ada break
      expect(b.trend, 0);
      expect(b.trendMajor, 0);
      expect(b.conflict, isFalse);
    });
    test('data tidak cukup: < 60 candle tidak dianalisis; data datar 60 candle = belum jelas', () {
      expect(analyzeSmc(mk(flat(59))), isNull);
      final s = analyzeSmc(mk(flat(60)))!;
      expect(s.trend, 0);
      expect(s.trendMajor, 0);
      expect(s.conflict, isFalse);
    });
    test('candle berjalan: closedOnly mencegah break dari candle yang belum selesai pada struktur internal dan major', () {
      final base = mk(maj().sublist(0, 62));
      final now = DateTime.now().toUtc();
      final forming = [...base, Candle(now.subtract(const Duration(minutes: 1)), 90, 90.2, 83.0, 84, 1)];
      final cut = closedOnly(forming, '15m', 'XAUUSD');
      expect(cut.length, base.length);
      final c = analyzeSmc(cut)!;
      expect(c.trend, 0);
      expect(c.trendMajor, 0);
      final raw = analyzeSmc(forming)!; // tanpa pemotongan: struktur berubah (repaint yang dicegah)
      expect(raw.trend, -1);
      expect(raw.trendMajor, -1);
    });
    test('jumlah candle bertambah tanpa break baru: hasil struktur stabil', () {
      final a = analyzeSmc(mk(maj().sublist(0, 63)))!;
      final b = analyzeSmc(mk(maj().sublist(0, 66)))!;
      expect([b.trend, b.trendMajor], [a.trend, a.trendMajor]);
    });
    test('tanpa regresi: trendMajor identik dengan algoritma lama pada data acak (berbagai panjang)', () {
      int oldMajor(List<Candle> d, int s0, int k) {
        final n = d.length;
        if (n < s0 + 2 * k + 10) return 0;
        var trend = 0, hP = 0.0, lP = 0.0;
        var hBroken = true, lBroken = true;
        for (var i = s0; i < n; i++) {
          final pi = i - k;
          if (pi >= s0 + k) {
            var hh = true, ll = true;
            for (var j = pi - k; j <= pi + k; j++) {
              if (j == pi) continue;
              if (j < pi ? d[j].h >= d[pi].h : d[j].h > d[pi].h) hh = false;
              if (j < pi ? d[j].l <= d[pi].l : d[j].l < d[pi].l) ll = false;
            }
            if (hh) {
              hP = d[pi].h;
              hBroken = false;
            }
            if (ll) {
              lP = d[pi].l;
              lBroken = false;
            }
          }
          if (!hBroken && d[i].c > hP) {
            trend = 1;
            hBroken = true;
          } else if (!lBroken && d[i].c < lP) {
            trend = -1;
            lBroken = true;
          }
        }
        return trend;
      }

      var nz = 0;
      for (var seed = 1; seed <= 20; seed++) {
        for (final n in [90, 200, 350, 700]) {
          final d = walk(n, seed: seed, drift: (seed % 3 - 1) * 0.1, vol: 1 + (seed % 3) * 0.5);
          final sm = analyzeSmc(d)!;
          expect(sm.trendMajor, oldMajor(d, math.max(0, n - 600), 10), reason: 'seed $seed n $n');
          if (sm.trendMajor != 0) nz++;
        }
      }
      expect(nz, greaterThan(10)); // tes bermakna: banyak kasus bukan 0
    });
    test('struktur internal di analyzeSmc setara dengan structureOf (k=2 dan k=3)', () {
      for (var seed = 1; seed <= 12; seed++) {
        for (final k in [2, 3]) {
          final d = walk(350, seed: seed, vol: 1 + (seed % 3) * 0.5);
          final sm = analyzeSmc(d, k: k)!;
          final st = structureOf(d, math.max(0, d.length - 600), k);
          expect(sm.trend, st.trend, reason: 'seed $seed k $k');
          final tail = st.breaks.length > 6 ? st.breaks.sublist(st.breaks.length - 6) : st.breaks;
          expect(sm.breaks.length, tail.length);
          for (var i = 0; i < tail.length; i++) {
            expect([sm.breaks[i].from, sm.breaks[i].to, sm.breaks[i].p, sm.breaks[i].bull, sm.breaks[i].choch],
                [tail[i].from, tail[i].to, tail[i].p, tail[i].bull, tail[i].choch]);
          }
        }
      }
    });
  });

  group('Tahap 2C – conflict vs unclear (dokumentasi perilaku)', () {
    test('9 kombinasi internal x major: agree / conflict / unclear saling lepas', () {
      final exp = {
        '1,1': 'agree', '-1,-1': 'agree',
        '1,-1': 'conflict', '-1,1': 'conflict',
        '0,0': 'unclear', '0,1': 'unclear', '0,-1': 'unclear', '1,0': 'unclear', '-1,0': 'unclear',
      };
      exp.forEach((k, v) {
        final p = k.split(',').map(int.parse).toList();
        expect(trendState(p[0], p[1]), v, reason: k);
      });
    });
    test('aturan peringatan UI lama (major != 0 && major != internal) = conflict ATAU unclear dengan internal 0', () {
      for (final i in [-1, 0, 1]) {
        for (final m in [-1, 0, 1]) {
          final ui = m != 0 && m != i;
          final st = trendState(i, m);
          expect(ui, (st == 'conflict') || (st == 'unclear' && i == 0 && m != 0), reason: '$i,$m');
        }
      }
    });
  });

  group('Tahap 3A – klaster EQH/EQL (metadata)', () {
    // Candle datar: range 1, ATR(14) = 1 -> toleransi 0,15. Pivot diberikan eksplisit agar tes tidak bergantung deteksi fraktal.
    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void setH(List<Candle> d, int i, double h, {double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h, d[i].l, c ?? d[i].c, d[i].v);
    void setL(List<Candle> d, int i, double l, {double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, d[i].h, l, c ?? d[i].c, d[i].v);

    test('batas toleransi: selisih 0,14 ATR bergabung, 0,16 ATR tidak', () {
      final a = bars(60);
      setH(a, 10, 101.0);
      setH(a, 20, 100.86); // selisih 0,14
      expect(buildEqLevels(a, [10, 20], true, 3).length, 1);
      final b = bars(60);
      setH(b, 10, 101.0);
      setH(b, 20, 100.84); // selisih 0,16
      expect(buildEqLevels(b, [10, 20], true, 3), isEmpty);
    });

    test('tiga pivot dalam toleransi = SATU klaster dengan semua metadata', () {
      final d = bars(80);
      setH(d, 10, 100.9);
      setH(d, 25, 101.0);
      setH(d, 40, 100.95);
      final r = buildEqLevels(d, [10, 25, 40], true, 3);
      expect(r.length, 1);
      final e = r.first;
      expect(e.high, true);
      expect(e.level, 101.0); // representatif = tertinggi
      expect(e.members, [10, 25, 40]);
      expect(e.count, 3);
      expect(e.firstIdx, 10);
      expect(e.lastIdx, 40);
      expect(e.confirmedAt, 43);
      expect(e.tol, closeTo(0.15, 1e-9));
      expect(e.status, EqStatus.active);
    });

    test('rantai tidak menyeret: sebaran seluruh klaster tetap <= toleransi, tanpa level duplikat', () {
      final d = bars(100);
      final hs = [100.8, 100.9, 101.0, 101.1];
      final piv = [10, 25, 40, 55];
      for (var i = 0; i < 4; i++) {
        setH(d, piv[i], hs[i]);
      }
      final r = buildEqLevels(d, piv, true, 3);
      final used = <int>{};
      for (final e in r) {
        final hh = [for (final m in e.members) d[m].h];
        expect(hh.reduce(math.max) - hh.reduce(math.min), lessThanOrEqualTo(e.tol + 1e-9));
        for (final m in e.members) {
          expect(used.add(m), true, reason: 'pivot $m ada di dua klaster');
        }
      }
      expect(r.length, 2);
    });

    test('jarak antar pivot < eqMinGap tidak bergabung', () {
      final d = bars(60);
      setH(d, 10, 101.0);
      setH(d, 14, 101.0); // gap 4 < 5
      expect(buildEqLevels(d, [10, 14], true, 3), isEmpty);
      setH(d, 15, 101.0); // gap 5
      expect(buildEqLevels(d, [10, 15], true, 3).length, 1);
    });

    test('toleransi titik-waktu: ATR terbaru yang membesar tidak mengubah klaster historis', () {
      final d = bars(80);
      setH(d, 10, 101.0);
      setH(d, 25, 100.9);
      setH(d, 40, 101.0);
      setH(d, 50, 101.3); // selisih 0,3 (> 0,15 saat itu)
      final r1 = buildEqLevels(d, [10, 25, 40, 50], true, 3);
      // data lanjutan sangat volatil -> ATR terbaru besar
      final d2 = [...d];
      for (var i = 0; i < 30; i++) {
        d2.add(Candle(d2.last.t.add(const Duration(minutes: 5)), 100, 110, 90, 100, 100));
      }
      final r2 = buildEqLevels(d2, [10, 25, 40, 50], true, 3);
      String sig(List<EqLevel> r) => r.map((e) => '${e.members}|${e.level}|${e.tol.toStringAsFixed(6)}').join(';');
      expect(sig(r2), sig(r1));
      expect(r1.length, 1);
      expect(r1.first.members, [10, 25, 40]); // pivot 50 (selisih 0,3) tidak ikut, meski ATR kini besar
    });

    test('cermin EQL', () {
      final d = bars(80);
      setL(d, 10, 99.0);
      setL(d, 25, 99.1);
      setL(d, 40, 99.05);
      final r = buildEqLevels(d, [10, 25, 40], false, 3);
      expect(r.length, 1);
      expect(r.first.high, false);
      expect(r.first.level, 99.0); // terendah
      expect(r.first.members, [10, 25, 40]);
    });

    test('candle di antara anggota yang melewati level + toleransi membatalkan penggabungan', () {
      final d = bars(60);
      setH(d, 10, 101.0);
      setH(d, 20, 103.0); // lonjakan di antara
      setH(d, 30, 101.0);
      expect(buildEqLevels(d, [10, 30], true, 3), isEmpty);
    });

    test('status: active / swept (wick lalu close kembali) / broken (close di luar) + riwayat tetap tersimpan', () {
      var d = bars(80);
      setH(d, 10, 101.0);
      setH(d, 25, 101.0);
      var e = buildEqLevels(d, [10, 25], true, 3).first;
      expect(e.status, EqStatus.active);
      expect(e.breachIdx, isNull);
      d = bars(80);
      setH(d, 10, 101.0);
      setH(d, 25, 101.0);
      setH(d, 40, 101.4, c: 100.2); // wick melewati, close kembali
      e = buildEqLevels(d, [10, 25], true, 3).first;
      expect(e.status, EqStatus.swept);
      expect(e.breachIdx, 40);
      d = bars(80);
      setH(d, 10, 101.0);
      setH(d, 25, 101.0);
      setH(d, 40, 101.6, c: 101.4); // close di luar level
      e = buildEqLevels(d, [10, 25], true, 3).first;
      expect(e.status, EqStatus.broken);
      expect(e.breachIdx, 40);
    });

    test('sentuhan sesudah anggota terakhir dihitung per episode (tanpa breach)', () {
      final d = bars(90);
      setH(d, 10, 101.0);
      setH(d, 25, 101.0);
      setH(d, 40, 100.95); // dekat (dalam tol) – episode 1
      setH(d, 41, 100.95); // masih episode 1
      setH(d, 60, 100.9); // episode 2
      final e = buildEqLevels(d, [10, 25], true, 3).first;
      expect(e.touchesAfter, 2);
      expect(e.status, EqStatus.active);
    });

    test('invarian pada data acak: anggota >= minGap, sebaran <= tol, tanpa pivot ganda, pivot sudah terkonfirmasi', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(260, seed: seed, vol: 1 + (seed % 3) * 0.4);
        final sm = analyzeSmc(d, k: seed.isEven ? 3 : 2);
        expect(sm, isNotNull);
        final used = <String>{};
        for (final e in sm!.eqLevels) {
          expect(e.count, greaterThanOrEqualTo(2));
          expect(e.confirmedAt, lessThanOrEqualTo(d.length - 1), reason: 'seed $seed');
          for (var i = 1; i < e.members.length; i++) {
            expect(e.members[i] - e.members[i - 1], greaterThanOrEqualTo(SmcParams.eqMinGap));
          }
          final hh = [for (final m in e.members) e.high ? d[m].h : d[m].l];
          expect(hh.reduce(math.max) - hh.reduce(math.min), lessThanOrEqualTo(e.tol + 1e-9));
          expect(e.level, e.high ? hh.reduce(math.max) : hh.reduce(math.min));
          for (final m in e.members) {
            expect(used.add('${e.high}$m'), true, reason: 'seed $seed pivot $m ganda');
          }
        }
      }
    });
  });

  group('Tahap 3B – sweep cepat/lambat, breakout (metadata)', () {
    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    // swing high 101,0 di indeks 10 (atau swing low 99,0), tanpa klaster EQ.
    List<LiqEvent> ev(List<Candle> d, {bool high = true, int piv = 10}) =>
        buildLiqEvents(d, 3, high ? [piv] : [], high ? [] : [piv], const [], const []);

    List<Candle> hi() => bars(60)..[10] = Candle(DateTime.utc(2026, 1, 1), 100, 101.0, 99.5, 100, 100);
    List<Candle> lo() => bars(60)..[10] = Candle(DateTime.utc(2026, 1, 1), 100, 100.5, 99.0, 100, 100);

    test('sweep cepat bearish (sweep high): wick + close kembali di candle yang sama', () {
      final d = hi();
      put(d, 30, h: 101.4, c: 100.2);
      final r = ev(d);
      expect(r.length, 1);
      final e = r.first;
      expect(e.kind, LiqKind.fast);
      expect(e.isSweep, true);
      expect(e.source, 'swing');
      expect(e.tag, 'SWH');
      expect(e.eventIdx, 30);
      expect(e.confirmedAt, 30);
      expect(e.reversalBull, false);
      expect(e.wickDepth, closeTo(0.4, 1e-9));
      expect(e.wickDepthAtr, closeTo(0.4, 1e-9));
      expect(e.closeDist, closeTo(0.8, 1e-9));
      expect(e.extremeIdx, 30);
      expect(e.slowOpen, false);
    });

    test('sweep cepat bullish (sweep low) – cermin', () {
      final d = lo();
      put(d, 30, l: 98.6, c: 99.8);
      final e = ev(d, high: false).single;
      expect(e.kind, LiqKind.fast);
      expect(e.tag, 'SWL');
      expect(e.reversalBull, true);
      expect(e.wickDepth, closeTo(0.4, 1e-9));
      expect(e.closeDist, closeTo(0.8, 1e-9));
    });

    test('sweep lambat bearish: breach close di luar, candle berikutnya close kembali; eventIdx dan confirmedAt terpisah', () {
      final d = hi();
      put(d, 30, h: 101.4, c: 101.2);
      put(d, 31, h: 101.7, c: 100.9); // ekstrem wick di candle kedua
      final e = ev(d).single;
      expect(e.kind, LiqKind.slow);
      expect(e.eventIdx, 30);
      expect(e.confirmedAt, 31);
      expect(e.extremeIdx, 31);
      expect(e.extreme, 101.7);
      expect(e.wickDepth, closeTo(0.7, 1e-9));
      expect(e.closeDist, closeTo(0.1, 1e-9));
      expect(e.reversalBull, false);
    });

    test('sweep lambat bullish – cermin, close kembali di candle ke-3 setelah breach (batas jendela)', () {
      final d = lo();
      put(d, 30, l: 98.7, c: 98.8);
      put(d, 31, l: 98.6, c: 98.9);
      put(d, 32, l: 98.8, c: 98.95);
      put(d, 33, l: 98.9, c: 99.3); // breach + 3 = batas
      final e = ev(d, high: false).single;
      expect(e.kind, LiqKind.slow);
      expect(e.eventIdx, 30);
      expect(e.confirmedAt, 33);
      expect(e.extreme, 98.6);
      expect(e.reversalBull, true);
    });

    test('close kembali di luar jendela (breach+4) = breakout, dan tidak menjadi kejadian kedua', () {
      final d = hi();
      for (var i = 30; i <= 33; i++) {
        put(d, i, h: 101.5, c: 101.3);
      }
      put(d, 34, h: 101.5, c: 100.5); // close kembali terlambat
      final r = ev(d);
      expect(r.length, 1);
      expect(r.single.kind, LiqKind.breakout);
      expect(r.single.isSweep, false);
      expect(r.single.reversalBull, isNull);
      expect(r.single.slowOpen, false);
      expect(r.single.closeDist, lessThan(0));
    });

    test('breakout murni dan tidak ikut sweepEvents', () {
      final d = hi();
      for (var i = 30; i < 60; i++) {
        put(d, i, h: 102.0, c: 101.8);
      }
      final r = ev(d);
      expect(r.single.kind, LiqKind.breakout);
      expect(r.where((e) => e.isSweep), isEmpty);
    });

    test('tanpa backdating: breach di candle terakhir = breakout slowOpen; sweep lambat baru ada setelah candle close kembali selesai', () {
      final d = hi().sublist(0, 31);
      put(d, 30, h: 101.4, c: 101.2);
      final a = ev(d).single;
      expect(a.kind, LiqKind.breakout);
      expect(a.slowOpen, true);
      final d2 = [...d, after(d.last, 101.2, 100.8)];
      final b = ev(d2).single;
      expect(b.id, a.id); // identitas kejadian sama
      expect(b.kind, LiqKind.slow);
      expect(b.confirmedAt, 31);
      expect(b.eventIdx, 30);
    });

    test('satu level = satu kejadian: wick berulang sesudah breach pertama tidak membuat kejadian baru', () {
      final d = hi();
      put(d, 30, h: 101.4, c: 100.2);
      put(d, 35, h: 101.6, c: 100.1);
      put(d, 45, h: 101.3, c: 100.3);
      final r = ev(d);
      expect(r.length, 1);
      expect(r.single.eventIdx, 30);
    });

    test('breach lebih lama dari sweepLookback tidak dicatat', () {
      final d = bars(120)..[10] = Candle(DateTime.utc(2026, 1, 1), 100, 101.0, 99.5, 100, 100);
      put(d, 30, h: 101.4, c: 100.2);
      expect(ev(d), isEmpty);
    });

    test('klaster EQ: anggota tidak dihitung ganda sebagai swing; sweep lambat tetap terdeteksi walau status 3A = broken', () {
      final d = bars(70);
      put(d, 10, h: 101.0);
      put(d, 25, h: 101.0);
      put(d, 40, h: 101.4, c: 101.2);
      put(d, 41, h: 101.3, c: 100.8);
      final eqs = buildEqLevels(d, [10, 25], true, 3);
      expect(eqs.single.status, EqStatus.broken); // 3A: candle breach close di luar
      final r = buildLiqEvents(d, 3, [10, 25], const [], eqs, const []);
      expect(r.length, 1);
      expect(r.single.source, 'eq');
      expect(r.single.tag, 'EQH');
      expect(r.single.kind, LiqKind.slow);
      expect(r.single.eventIdx, 40);
      expect(r.single.confirmedAt, 41);
      expect(eqs.single.breachIdx, 40); // riwayat breach pertama tetap tersimpan
    });

    test('klaster EQL – sweep cepat bullish', () {
      final d = bars(70);
      put(d, 10, l: 99.0);
      put(d, 25, l: 99.0);
      put(d, 40, l: 98.6, c: 99.7);
      final eqs = buildEqLevels(d, [10, 25], false, 3);
      final r = buildLiqEvents(d, 3, const [], [10, 25], eqs, const []);
      expect(r.length, 1);
      expect(r.single.tag, 'EQL');
      expect(r.single.kind, LiqKind.fast);
      expect(r.single.reversalBull, true);
    });

    test('breach sebelum klaster dikenal (< confirmedAt): dicatat sekali sebagai sweep swing, bukan kejadian EQ (tanpa hitung ganda)', () {
      final d = bars(70);
      put(d, 10, h: 101.0);
      put(d, 25, h: 100.95);
      put(d, 27, h: 101.3, c: 100.2); // sebelum confirmedAt = 28
      final eqs = buildEqLevels(d, [10, 25], true, 3);
      expect(eqs.length, 1);
      final r = buildLiqEvents(d, 3, [10, 25], const [], eqs, const []);
      expect(r.length, 1);
      expect(r.single.source, 'swing');
      expect(r.single.level, 101.0); // level terluar
      expect(r.single.eventIdx, 27);
      expect(r.single.merged, isEmpty); // pivot 25 (100,95) belum terkonfirmasi saat candle 27 (25+3=28): tidak dipakai
    });

    test('eqMaxAge: klaster tua kedaluwarsa (tetap di riwayat, bukan likuiditas aktif, tanpa kejadian)', () {
      final d = bars(400);
      put(d, 10, h: 101.0);
      put(d, 25, h: 101.0);
      put(d, 390, h: 101.4, c: 100.2);
      final eqs = buildEqLevels(d, [10, 25], true, 3);
      expect(eqs.length, 1); // tetap tercatat sebagai riwayat
      expect(eqs.single.age, 374);
      expect(eqs.single.expired, true);
      expect(buildLiqEvents(d, 3, const [], const [], eqs, const []), isEmpty);
      final d2 = bars(200);
      put(d2, 10, h: 101.0);
      put(d2, 25, h: 101.0);
      final e2 = buildEqLevels(d2, [10, 25], true, 3).single;
      expect(e2.expired, false);
    });

    test('Smc.eqActive hanya memuat klaster belum kedaluwarsa dan belum disentuh wick (data acak, n=420)', () {
      for (var seed = 1; seed <= 15; seed++) {
        final sm = analyzeSmc(walk(420, seed: seed, vol: 1 + (seed % 3) * 0.4))!;
        for (final e in sm.eqLevels) {
          expect(e.expired, e.age > SmcParams.eqMaxAge);
        }
        for (final e in sm.eqActive) {
          expect(e.expired, false);
          expect(e.status, EqStatus.active);
        }
      }
    });

    test('sumber level harian/pekan/Asia', () {
      final d = bars(60);
      put(d, 30, h: 101.4, c: 100.2);
      final r = buildLiqEvents(d, 3, const [], const [], const [], [SmcLvl('PDH', 101.0, true, 5, false)]);
      expect(r.single.source, 'lvl');
      expect(r.single.tag, 'PDH');
      expect(r.single.kind, LiqKind.fast);
    });

    test('invarian pada data acak: id unik, jarak eventIdx-confirmedAt sesuai jenis, kedalaman > 0', () {
      for (var seed = 1; seed <= 40; seed++) {
        final d = walk(260, seed: seed, vol: 1 + (seed % 3) * 0.4);
        final sm = analyzeSmc(d, k: seed.isEven ? 3 : 2)!;
        final ids = <String>{};
        for (final e in sm.liqEvents) {
          expect(ids.add(e.id), true, reason: 'seed $seed id ganda ${e.id}');
          expect(e.confirmedAt, lessThanOrEqualTo(d.length - 1));
          expect(e.eventIdx, greaterThanOrEqualTo(d.length - SmcParams.sweepLookback));
          expect(e.wickDepth, greaterThan(0));
          if (e.source != 'lvl') {
            // tidak ada look-ahead: pivot terakhir yang dipakai sudah terkonfirmasi saat kejadian
            expect(e.levelIdx + (seed.isEven ? 3 : 2), lessThan(e.eventIdx), reason: 'seed $seed ${e.id}');
          }
          if (e.kind == LiqKind.fast) {
            expect(e.confirmedAt, e.eventIdx);
            expect(e.closeDist, greaterThan(0));
          } else if (e.kind == LiqKind.slow) {
            expect(e.confirmedAt - e.eventIdx, inInclusiveRange(1, SmcParams.sweepSlowMax));
            expect(e.closeDist, greaterThan(0));
          } else {
            expect(e.confirmedAt, e.eventIdx);
            expect(e.closeDist, lessThanOrEqualTo(0));
          }
        }
        expect(sm.sweepEvents.length + sm.breakouts.length, sm.liqEvents.length);
      }
    });

    test('tanpa backdating pada data acak: sweep yang sudah terkonfirmasi di potongan data identik (id, indeks, jenis, level) di data penuh', () {
      var checked = 0;
      for (var seed = 1; seed <= 30; seed++) {
        final d = walk(260, seed: seed, vol: 1 + (seed % 3) * 0.4);
        final full = analyzeSmc(d)!;
        for (final m in [200, 230, 250]) {
          final pre = analyzeSmc(d.sublist(0, m + 1))!;
          final pm = {for (final e in pre.liqEvents) e.id: e};
          for (final f in full.liqEvents.where((e) => e.isSweep && e.confirmedAt <= m && e.eventIdx >= m - SmcParams.sweepLookback)) {
            final e = pm[f.id];
            expect(e, isNotNull, reason: 'seed $seed m $m ${f.id}');
            expect(e!.eventIdx, f.eventIdx);
            final lvl = f.source == 'lvl' || e.source == 'lvl' || f.merged.any((x) => x.startsWith('lvl')) || e.merged.any((x) => x.startsWith('lvl'));
            if (!lvl) {
              expect(e.kind, f.kind);
              expect(e.confirmedAt, f.confirmedAt);
              expect(e.level, f.level);
            }
            checked++;
          }
          final fm = {for (final e in full.liqEvents) e.id: e};
          for (final e in pre.liqEvents.where((e) => !e.isSweep && !e.slowOpen && e.source != 'lvl')) {
            final f = fm[e.id];
            if (f != null && f.source != 'lvl') expect(f.kind, LiqKind.breakout, reason: 'seed $seed m $m ${e.id}');
          }
        }
      }
      expect(checked, greaterThan(0));
    });
  });

  group('Tahap 3B – identitas kejadian stabil (berbasis waktu)', () {
    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    test('A. pivot baru bergabung ke klaster SESUDAH sweep: id, level, dan jumlah kejadian tidak berubah', () {
      final d = bars(100);
      put(d, 10, h: 101.0);
      put(d, 25, h: 100.95);
      put(d, 40, h: 101.12, c: 100.2); // sweep cepat di dalam toleransi
      put(d, 60, h: 101.05); // pivot ketiga, bergabung sesudah sweep
      // data sampai sebelum pivot ketiga
      final pre = d.sublist(0, 55);
      final eqPre = buildEqLevels(pre, [10, 25], true, 3);
      final evPre = buildLiqEvents(pre, 3, [10, 25], const [], eqPre, const []);
      // data penuh dengan pivot ketiga
      final eqFull = buildEqLevels(d, [10, 25, 60], true, 3);
      final evFull = buildLiqEvents(d, 3, [10, 25, 60], const [], eqFull, const []);
      expect(eqPre.single.members, [10, 25]);
      expect(eqFull.single.members, [10, 25, 60]); // pivot ketiga memang bergabung
      expect(eqFull.single.level, 101.05); // level klaster berubah ...
      expect(eqFull.single.id, eqPre.single.id); // ... tetapi identitas klaster tetap
      expect(evPre.length, 1);
      expect(evFull.length, 1); // tidak tercatat ulang, tidak ada kejadian swing ganda
      expect(evFull.single.id, evPre.single.id);
      expect(evFull.single.level, 101.0); // level saat kejadian (titik-waktu)
      expect(evFull.single.kind, LiqKind.fast);
      expect(evFull.single.eventIdx, 40);
      expect(evFull.single.anchorT, d[10].t);
      expect(evFull.single.eventT, d[40].t);
      expect(evFull.single.confirmedT, d[40].t);
    });

    test('A2. id = waktu candle breach: EQ dan swing yang disapu candle yang sama menjadi satu kejadian (level terluar)', () {
      final d = bars(200);
      put(d, 40, h: 101.0);
      put(d, 55, h: 101.0);
      put(d, 90, h: 100.8);
      put(d, 160, h: 101.4, c: 100.2);
      final eqs = buildEqLevels(d, [40, 55], true, 3);
      final r = buildLiqEvents(d, 3, [40, 55, 90], const [], eqs, const []);
      expect(r.length, 1); // satu candle + satu sisi = satu kejadian
      expect(r.single.source, 'eq'); // level terluar 101,0 (EQH) vs swing 100,8
      expect(r.single.level, 101.0);
      expect(r.single.merged, ['swing:SWH']);
      expect(r.single.id, 'LIQ:${d[160].t.toUtc().millisecondsSinceEpoch}:H');
      expect(r.single.anchorT, d[40].t);
    });

    test('B. pergeseran jendela: buang 20 candle awal -> kejadian historis tetap dikenali lewat id waktu (indeks bergeser)', () {
      final d = bars(200);
      put(d, 40, h: 101.0);
      put(d, 55, h: 101.0);
      put(d, 90, h: 100.8);
      put(d, 160, h: 101.4, c: 100.2);
      final eqs = buildEqLevels(d, [40, 55], true, 3);
      final a = buildLiqEvents(d, 3, [40, 55, 90], const [], eqs, const []);
      const cut = 20;
      final d2 = d.sublist(cut);
      final eqs2 = buildEqLevels(d2, [40 - cut, 55 - cut], true, 3);
      final b = buildLiqEvents(d2, 3, [40 - cut, 55 - cut, 90 - cut], const [], eqs2, const []);
      expect(b.length, a.length);
      final bm = {for (final e in b) e.id: e};
      for (final e in a) {
        final f = bm[e.id];
        expect(f, isNotNull, reason: e.id);
        expect(f!.kind, e.kind);
        expect(f.eventIdx, e.eventIdx - cut);
        expect(f.confirmedAt, e.confirmedAt - cut);
        expect(f.level, e.level);
        expect(f.anchorT, e.anchorT);
        expect(f.eventT, e.eventT);
      }
      expect(eqs2.single.id, eqs.single.id);
    });

    test('B2. data acak: kejadian swing sweep tetap dikenali setelah 15 candle awal dibuang (id sama, indeks bergeser)', () {
      var checked = 0;
      for (var seed = 1; seed <= 25; seed++) {
        final d = walk(260, seed: seed, vol: 1 + (seed % 3) * 0.4);
        final a = analyzeSmc(d)!;
        final b = analyzeSmc(d.sublist(15))!;
        final bm = {for (final e in b.liqEvents) e.id: e};
        for (final e in a.liqEvents.where((e) => e.source == 'swing' && e.isSweep && e.levelIdx >= 40)) {
          final f = bm[e.id];
          expect(f, isNotNull, reason: 'seed $seed ${e.id}');
          expect(f!.eventIdx, e.eventIdx - 15);
          expect(f.kind, e.kind);
          checked++;
        }
      }
      expect(checked, greaterThan(0));
    });
  });

  group('Tahap 3B – anchor terbuang dan look-ahead', () {
    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    List<LiqEvent> run(List<Candle> d, List<int> ph, List<int> pl) => buildLiqEvents(
        d, 3, ph, pl, [...buildEqLevels(d, ph, true, 3), ...buildEqLevels(d, pl, false, 3)], const []);

    test('anchor klaster (anggota pertama, level tertinggi) terbuang dari jendela: kejadian sama, bukan kejadian baru', () {
      final d = bars(200);
      put(d, 40, h: 101.0);
      put(d, 55, h: 100.95);
      put(d, 70, h: 100.97);
      put(d, 160, h: 101.4, c: 100.2);
      final a = run(d, [40, 55, 70], const []).single;
      expect(a.source, 'eq');
      expect(a.anchorT, d[40].t);
      const cut = 45; // candle idx 40 (anchor) ikut terbuang
      final d2 = d.sublist(cut);
      final b = run(d2, [55 - cut, 70 - cut], const []).single;
      expect(b.id, a.id);
      expect(b.eventT, a.eventT);
      expect(b.kind, a.kind);
      expect(b.eventIdx, a.eventIdx - cut);
      expect(b.anchorT, d[55].t); // anchor bergeser (metadata), identitas tidak
      expect(b.level, 100.97); // level mengikuti anggota yang tersisa (metadata, bukan identitas)
    });

    test('klaster dua anggota kehilangan anchor: tinggal satu pivot, kejadian yang sama muncul sebagai swing dengan id yang sama', () {
      final d = bars(200);
      put(d, 40, h: 101.0);
      put(d, 55, h: 101.0);
      put(d, 160, h: 101.4, c: 100.2);
      final a = run(d, [40, 55], const []).single;
      expect(a.source, 'eq');
      const cut = 45;
      final b = run(d.sublist(cut), [55 - cut], const []).single;
      expect(b.source, 'swing'); // klaster hilang; label sumber berubah
      expect(b.id, a.id); // tetapi identitas kejadian sama -> tidak dihitung kejadian baru
      expect(b.eventT, a.eventT);
    });

    test('batas konfirmasi: pivot idx 100 (k=3, terkonfirmasi saat candle 103 ditutup) dipakai mulai candle 104, bukan 103', () {
      for (final s in [101, 102, 103, 104, 105]) {
        final d = bars(130);
        put(d, 40, h: 101.0);
        put(d, 100, h: 100.9);
        put(d, s, h: 101.4, c: 100.2);
        final eqs = buildEqLevels(d, [40, 100], true, 3);
        expect(eqs.single.confirmedAt, 103);
        final r = buildLiqEvents(d, 3, [40, 100], const [], eqs, const []);
        expect(r.length, 1, reason: 's=$s');
        final e = r.single;
        expect(e.eventIdx, s);
        expect(e.levelIdx + 3, lessThan(e.eventIdx)); // pivot terakhir yang dipakai sudah SELESAI dikonfirmasi sebelum candle kejadian
        if (s <= 103) {
          expect(e.source, 'swing', reason: 's=$s'); // pivot 100 belum boleh dipakai (102, 103)
          expect(e.levelIdx, 40);
          expect(e.level, 101.0);
          expect(e.merged, isEmpty);
        } else {
          expect(e.source, 'eq', reason: 's=$s'); // 104: boleh
          expect(e.levelIdx, 100);
          expect(e.level, 101.0);
        }
        // prefix: hanya data dan pivot yang sudah ada pada candle kejadian
        final pre = d.sublist(0, s + 1);
        final ph = [40, if (s >= 104) 100];
        final preEv = buildLiqEvents(pre, 3, ph, const [], buildEqLevels(pre, ph, true, 3), const []);
        expect(preEv.length, 1, reason: 'prefix s=$s');
        expect(preEv.single.id, e.id);
        expect(preEv.single.level, e.level);
        expect(preEv.single.source, e.source);
        expect(preEv.single.kind, e.kind);
      }
    });

    test('tidak ada kejadian ganda saat sumber berubah swing -> EQ: sweep di 103 lalu wick lagi di 110 tetap satu kejadian (id candle 103)', () {
      final d = bars(130);
      put(d, 40, h: 101.0);
      put(d, 100, h: 100.9);
      put(d, 103, h: 101.4, c: 100.2);
      put(d, 110, h: 101.3, c: 100.2); // klaster sudah dikenal, tetapi levelnya sudah disapu di 103
      final eqs = buildEqLevels(d, [40, 100], true, 3);
      final r = buildLiqEvents(d, 3, [40, 100], const [], eqs, const []);
      expect(r.length, 1);
      expect(r.single.eventIdx, 103);
      expect(r.single.source, 'swing');
      // prefix sampai 103 memberi id yang sama
      final pre = d.sublist(0, 104);
      final p0 = buildLiqEvents(pre, 3, [40], const [], buildEqLevels(pre, [40], true, 3), const []);
      expect(p0.single.id, r.single.id);
      // sweep di 104 (klaster sudah boleh dipakai) lalu wick di 110: tetap satu kejadian, sumber eq
      final d2 = bars(130);
      put(d2, 40, h: 101.0);
      put(d2, 100, h: 100.9);
      put(d2, 104, h: 101.4, c: 100.2);
      put(d2, 110, h: 101.3, c: 100.2);
      final eq2 = buildEqLevels(d2, [40, 100], true, 3);
      final r2 = buildLiqEvents(d2, 3, [40, 100], const [], eq2, const []);
      expect(r2.length, 1);
      expect(r2.single.eventIdx, 104);
      expect(r2.single.source, 'eq');
    });

    test('eventT dan confirmedT dibedakan: slow = breach di eventT, close kembali di confirmedT', () {
      final d = bars(80);
      put(d, 10, h: 101.0);
      put(d, 50, h: 101.4, c: 101.2);
      put(d, 51, h: 101.3, c: 100.8);
      final e = run(d, [10], const []).single;
      expect(e.kind, LiqKind.slow);
      expect(e.eventT, d[50].t);
      expect(e.confirmedT, d[51].t);
      expect(e.confirmedT.isAfter(e.eventT), true);
      final f = (d..[50] = Candle(d[50].t, 100, 101.4, 99.5, 100.2, 100));
      final fast = run(f, [10], const []).single;
      expect(fast.kind, LiqKind.fast);
      expect(fast.confirmedT, fast.eventT);
      expect(fast.id, e.id); // jenis berubah (breakout->slow/fast) tetapi identitas = candle breach, sama
    });
  });

  group('Tahap 3B – regresi: liq, sweep, sweepBull identik dengan algoritma lama', () {
    // Salinan algoritma lama (sebelum EQH/EQL klaster dan kejadian likuiditas ditambahkan).
    Map<String, Object?> oldLiq(List<Candle> d, int k, Smc sm) {
      final n = d.length;
      final s0 = math.max(0, n - 600);
      final isH = List<bool>.filled(n, false), isL = List<bool>.filled(n, false);
      for (var i = s0 + k; i < n - k; i++) {
        var hh = true, ll = true;
        for (var j = i - k; j <= i + k; j++) {
          if (j == i) continue;
          if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
          if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
        }
        isH[i] = hh;
        isL[i] = ll;
      }
      final pivH = <int>[], pivL = <int>[];
      for (var pi = s0 + k; pi <= n - 1 - k; pi++) {
        if (isH[pi]) pivH.add(pi);
        if (isL[pi]) pivL.add(pi);
      }
      final atr = sm.atr;
      final tol = 0.15 * atr;
      final liq = <List<Object>>[];
      final pH = pivH.where((i) => i >= n - 300).toList();
      final pL = pivL.where((i) => i >= n - 300).toList();
      for (var x = 0; x < pH.length; x++) {
        for (var y = x + 1; y < pH.length; y++) {
          final a = pH[x], b = pH[y];
          if (b - a < 5 || (d[a].h - d[b].h).abs() > tol) continue;
          final lvl = math.max(d[a].h, d[b].h);
          var swept = false;
          for (var j = b + 1; j < n; j++) {
            if (d[j].h > lvl) {
              swept = true;
              break;
            }
          }
          if (!swept && !liq.any((q) => q[2] == true && ((q[1] as double) - lvl).abs() <= tol)) liq.add([b, lvl, true]);
        }
      }
      for (var x = 0; x < pL.length; x++) {
        for (var y = x + 1; y < pL.length; y++) {
          final a = pL[x], b = pL[y];
          if (b - a < 5 || (d[a].l - d[b].l).abs() > tol) continue;
          final lvl = math.min(d[a].l, d[b].l);
          var swept = false;
          for (var j = b + 1; j < n; j++) {
            if (d[j].l < lvl) {
              swept = true;
              break;
            }
          }
          if (!swept && !liq.any((q) => q[2] == false && ((q[1] as double) - lvl).abs() <= tol)) liq.add([b, lvl, false]);
        }
      }
      String? sweep;
      bool? sweepBull;
      for (var j = n - 1; j >= n - 6 && sweep == null; j--) {
        for (final p in pivH.reversed) {
          if (p >= j - 1) continue;
          final lvl = d[p].h;
          if (d[j].h > lvl && d[j].c < lvl) {
            var prior = false;
            for (var q = p + 1; q < j; q++) {
              if (d[q].h > lvl) {
                prior = true;
                break;
              }
            }
            if (!prior) {
              sweep = 'Sweep high ${f0(lvl)} (${n - 1 - j} candle lalu): likuiditas atas diambil, waspada reversal turun';
              sweepBull = false;
              break;
            }
          }
        }
        if (sweep != null) break;
        for (final p in pivL.reversed) {
          if (p >= j - 1) continue;
          final lvl = d[p].l;
          if (d[j].l < lvl && d[j].c > lvl) {
            var prior = false;
            for (var q = p + 1; q < j; q++) {
              if (d[q].l < lvl) {
                prior = true;
                break;
              }
            }
            if (!prior) {
              sweep = 'Sweep low ${f0(lvl)} (${n - 1 - j} candle lalu): likuiditas bawah diambil, waspada reversal naik';
              sweepBull = true;
              break;
            }
          }
        }
      }
      if (sweep == null) {
        for (var j = n - 1; j >= n - 6 && sweep == null; j--) {
          for (final lv in sm.lvls) {
            if (j < lv.from) continue;
            var prior = false;
            for (var q = lv.from; q < j; q++) {
              if (lv.high ? d[q].h > lv.p : d[q].l < lv.p) {
                prior = true;
                break;
              }
            }
            if (prior) continue;
            if (lv.high ? (d[j].h > lv.p && d[j].c < lv.p) : (d[j].l < lv.p && d[j].c > lv.p)) {
              sweep = 'Sweep ${lv.tag} ${f0(lv.p)} (${n - 1 - j} candle lalu): likuiditas ${lv.high ? 'atas' : 'bawah'} diambil, waspada reversal ${lv.high ? 'turun' : 'naik'}';
              sweepBull = !lv.high;
              break;
            }
          }
        }
      }
      return {'liq': liq, 'sweep': sweep, 'sweepBull': sweepBull};
    }

    test('liq, sweep, sweepBull sama persis dengan algoritma lama pada 80 data acak (k=2 dan 3), termasuk data yang berakhir tepat sesudah sweep', () {
      var withLiq = 0, withSweep = 0;
      for (var seed = 1; seed <= 80; seed++) {
        final k = seed.isEven ? 3 : 2;
        final d = walk(180 + (seed % 5) * 40, seed: seed, vol: 1 + (seed % 4) * 0.3, drift: (seed % 3 - 1) * 0.1);
        for (final cut in [d.length, d.length - 3]) {
          final dd = d.sublist(0, cut);
          final sm = analyzeSmc(dd, k: k)!;
          final o = oldLiq(dd, k, sm);
          final nl = [for (final q in sm.liq) [q.i, q.p, q.high]];
          expect(nl.toString(), (o['liq'] as List).toString(), reason: 'liq seed $seed');
          expect(sm.sweep, o['sweep'], reason: 'sweep seed $seed');
          expect(sm.sweepBull, o['sweepBull'], reason: 'sweepBull seed $seed');
          if (nl.isNotEmpty) withLiq++;
          if (sm.sweep != null) withSweep++;
        }
      }
      expect(withLiq, greaterThan(0));
      expect(withSweep, greaterThan(0));
    });
  });

  group('Tahap 3C-1 – model sampel Uji maju kejadian likuiditas', () {
    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    SmcBreak brk(int to, {required bool bull, bool mss = false, bool fvg = false, int? confAt}) {
      final b = SmcBreak(to - 5, to, 100, bull, true, prevTrend: 1);
      if (mss) {
        b.dirOk = true;
        b.dispBodyAtr = true;
        b.dispRatio = true;
        b.confirmedAt = confAt ?? to;
      }
      if (fvg) {
        b.dispFvg = true;
        b.confirmedAt = confAt ?? to + 1;
      }
      return b;
    }

    // data datar + swing high 101,0 di idx 10 + sweep di candle yang ditentukan
    List<Candle> base(int n) {
      final d = bars(n);
      put(d, 10, h: 101.0);
      return d;
    }

    LiqEvent ev1(List<Candle> d, {bool high = true, int piv = 10}) {
      final r = buildLiqEvents(d, 3, high ? [piv] : const [], high ? const [] : [piv], const [], const []);
      expect(r.length, 1);
      return r.single;
    }

    test('Smc.allBreaks: memuat seluruh break berurutan; Smc.breaks lama tetap 6 terakhir (objek yang sama)', () {
      var more = 0;
      for (var seed = 1; seed <= 30; seed++) {
        final sm = analyzeSmc(walk(400, seed: seed, vol: 1 + (seed % 3) * 0.4))!;
        expect(sm.allBreaks.length, greaterThanOrEqualTo(sm.breaks.length));
        if (sm.allBreaks.length > 6) {
          more++;
          expect(sm.breaks.length, 6);
        }
        final tail = sm.allBreaks.sublist(sm.allBreaks.length - sm.breaks.length);
        for (var i = 0; i < tail.length; i++) {
          expect(identical(tail[i], sm.breaks[i]), true);
        }
        for (var i = 1; i < sm.allBreaks.length; i++) {
          expect(sm.allBreaks[i].to, greaterThanOrEqualTo(sm.allBreaks[i - 1].to));
        }
      }
      expect(more, greaterThan(0)); // ada data uji yang memang memotong breaks lama
    });

    test('sesi UTC: batas 06:59/07:00, 12:59/13:00, 20:59/21:00, 00:00', () {
      String s(int h, int m) => liqSession(DateTime.utc(2026, 1, 1, h, m));
      expect([s(0, 0), s(6, 59), s(7, 0), s(12, 59), s(13, 0), s(20, 59), s(21, 0), s(23, 59)],
          ['asia', 'asia', 'london', 'london', 'ny', 'ny', 'off', 'off']);
    });

    test('indexOfTime: ditemukan, tidak ada, dan tetap benar setelah jendela bergeser', () {
      final d = bars(50);
      expect(indexOfTime(d, d[17].t), 17);
      expect(indexOfTime(d, d[17].t.add(const Duration(minutes: 1))), -1);
      final d2 = d.sublist(10);
      expect(indexOfTime(d2, d[17].t), 7);
      expect(indexOfTime(d2, d[3].t), -1);
    });

    // ---------- tindak lanjut struktur ----------
    group('tindak lanjut (status)', () {
      final d = bars(80);
      put(d, 40, h: 101.4, c: 100.2);
      LiqFollow f(List<SmcBreak> b, {bool high = true, double ext = 101.4, int? n}) =>
          liqFollowUp(n == null ? d : d.sublist(0, n), b, high: high, extreme: ext, confirmedIdx: 40);

      test('confirmed (CHoCH bearish setelah sweep high), kind choch, tanpa displacement', () {
        final r = f([brk(43, bull: false)]);
        expect(r.status, LiqStatus.confirmed);
        expect(r.kind, 'choch');
        expect(r.confirmIdx, 43);
        expect(r.resolvedIdx, 43);
      });
      test('confirmed MSS (displacement ATR/ratio) dikenali sebagai mss', () {
        final r = f([brk(43, bull: false, mss: true)]);
        expect(r.status, LiqStatus.confirmed);
        expect(r.kind, 'mss');
      });
      test('arah salah (break bullish setelah sweep high) tidak mengonfirmasi -> expired pada batas jendela', () {
        final r = f([brk(43, bull: true)]);
        expect(r.status, LiqStatus.expired);
        expect(r.resolvedIdx, 50);
        expect(f([brk(43, bull: true)], n: 50).status, LiqStatus.pending); // idx terakhir 49
        expect(f([brk(43, bull: true)], n: 51).status, LiqStatus.expired); // idx terakhir 50
      });
      test('failed: close di atas ekstrem wick (sweep high); close di bawah ekstrem (sweep low)', () {
        final a = bars(80);
        put(a, 40, h: 101.4, c: 100.2);
        put(a, 45, c: 101.6);
        final r = liqFollowUp(a, [brk(47, bull: false)], high: true, extreme: 101.4, confirmedIdx: 40);
        expect(r.status, LiqStatus.failed);
        expect(r.failIdx, 45);
        final b = bars(80);
        put(b, 40, l: 98.6, c: 99.8);
        put(b, 44, c: 98.4);
        final r2 = liqFollowUp(b, [brk(47, bull: true)], high: false, extreme: 98.6, confirmedIdx: 40);
        expect(r2.status, LiqStatus.failed);
        expect(r2.failIdx, 44);
      });
      test('candle yang sama: failed didahulukan dari konfirmasi (konservatif)', () {
        final a = bars(80);
        put(a, 40, h: 101.4, c: 100.2);
        put(a, 45, c: 101.6);
        final r = liqFollowUp(a, [brk(45, bull: false)], high: true, extreme: 101.4, confirmedIdx: 40);
        expect(r.status, LiqStatus.failed);
      });
      test('konfirmasi lebih dulu lalu close di atas ekstrem: tetap confirmed (final tidak dibalik)', () {
        final a = bars(80);
        put(a, 40, h: 101.4, c: 100.2);
        put(a, 46, c: 101.9);
        final r = liqFollowUp(a, [brk(42, bull: false)], high: true, extreme: 101.4, confirmedIdx: 40);
        expect(r.status, LiqStatus.confirmed);
        expect(r.confirmIdx, 42);
      });
      test('cermin sweep low: butuh CHoCH bullish', () {
        final r = liqFollowUp(d, [brk(44, bull: true)], high: false, extreme: 98.0, confirmedIdx: 40);
        expect(r.status, LiqStatus.confirmed);
        final r2 = liqFollowUp(d, [brk(44, bull: false)], high: false, extreme: 98.0, confirmedIdx: 40);
        expect(r2.status, LiqStatus.expired);
      });
      test('break pada candle konfirmasi itu sendiri tidak dihitung (hanya metadata); upgrade MSS yang diketahui sesudahnya dihitung', () {
        final r = f([brk(40, bull: false)]);
        expect(r.status, LiqStatus.expired);
        expect(r.chochOnConfirm, true);
        final r2 = f([brk(40, bull: false, fvg: true)]); // displacement diketahui di 41
        expect(r2.status, LiqStatus.confirmed);
        expect(r2.kind, 'mss');
        expect(r2.confirmIdx, 41);
      });
      test('batas jendela: break di candle ke-10 sesudah konfirmasi masih dihitung, ke-11 tidak', () {
        expect(f([brk(50, bull: false)]).status, LiqStatus.confirmed);
        expect(f([brk(51, bull: false)]).status, LiqStatus.expired);
      });
      test('CHoCH tanpa displacement: confirmed di 43, klasifikasi menunggu satu candle lalu final choch', () {
        var r = f([brk(43, bull: false)], n: 44); // data berakhir di candle break
        expect(r.status, LiqStatus.confirmed);
        expect(r.confirmIdx, 43);
        expect(r.kind, isNull);
        expect(r.kindFinal, false);
        r = f([brk(43, bull: false)], n: 45);
        expect(r.kind, 'choch');
        expect(r.kindFinal, true);
        expect(r.confirmIdx, 43);
        expect(r.classifiedIdx, 44);
      });
      test('CHoCH dengan displacement (ATR+ratio) pada candle yang sama: mss final langsung di 43', () {
        final r = f([brk(43, bull: false, mss: true)], n: 44);
        expect(r.kind, 'mss');
        expect(r.kindFinal, true);
        expect(r.confirmIdx, 43);
        expect(r.classifiedIdx, 43);
      });
      test('FVG baru memenuhi kriteria pada candle berikutnya: confirmed di 43, mss final di 44 (tidak terkunci sebagai choch)', () {
        var r = f([brk(43, bull: false, fvg: true)], n: 44);
        expect(r.status, LiqStatus.confirmed);
        expect(r.kind, isNull);
        expect(r.kindFinal, false);
        r = f([brk(43, bull: false, fvg: true)], n: 45);
        expect(r.kind, 'mss');
        expect(r.confirmIdx, 43);
        expect(r.classifiedIdx, 44);
      });
      test('prefix vs data penuh: tampilan break pada potongan (FVG menunggu) lalu data penuh memberi klasifikasi yang konsisten', () {
        final pre = brk(43, bull: false); // pada n=44: displacement FVG belum diketahui
        final full = brk(43, bull: false, fvg: true); // tampilan penuh: displacement diketahui di 44
        for (var n = 44; n <= 70; n++) {
          final r = f([n == 44 ? pre : full], n: n);
          expect(r.status, LiqStatus.confirmed, reason: 'n=$n');
          expect(r.confirmIdx, 43, reason: 'n=$n');
          if (n == 44) {
            expect(r.kindFinal, false);
          } else {
            expect(r.kind, 'mss', reason: 'n=$n');
          }
        }
        // break yang tidak pernah memenuhi displacement: final choch sejak n=45 dan tetap
        for (var n = 45; n <= 70; n++) {
          expect(f([brk(43, bull: false)], n: n).kind, 'choch', reason: 'n=$n');
        }
      });
      test('klasifikasi boleh memakai satu candle di luar jendela, konfirmasi tidak: break di candle ke-10 -> final di candle ke-11', () {
        var r = f([brk(50, bull: false, fvg: true)], n: 51);
        expect(r.status, LiqStatus.confirmed);
        expect(r.kindFinal, false);
        r = f([brk(50, bull: false, fvg: true)], n: 52);
        expect(r.kind, 'mss');
        expect(f([brk(51, bull: false, fvg: true)], n: 70).status, LiqStatus.expired);
      });
      test('close di luar ekstrem pada candle klasifikasi tidak membatalkan konfirmasi yang sudah ada', () {
        final a = bars(80);
        put(a, 40, h: 101.4, c: 100.2);
        put(a, 44, c: 101.9);
        final r = liqFollowUp(a, [brk(43, bull: false, fvg: true)], high: true, extreme: 101.4, confirmedIdx: 40);
        expect(r.status, LiqStatus.confirmed);
        expect(r.kind, 'mss');
      });
      test('tanpa backdating: status pada potongan data = pending sampai candle pengetahuan, lalu sama dengan data penuh', () {
        final bs = [brk(43, bull: false)];
        for (var n = 41; n <= 70; n++) {
          final r = f(bs, n: n);
          if (n - 1 < 43) {
            expect(r.status, LiqStatus.pending, reason: 'n=$n');
          } else {
            expect(r.status, LiqStatus.confirmed, reason: 'n=$n');
            expect(r.confirmIdx, 43);
          }
        }
        // break "masa depan" pada daftar tidak memengaruhi potongan data yang belum mencapainya
        expect(f([brk(60, bull: false)], n: 50).status, LiqStatus.pending);
      });
    });

    // ---------- hasil / ekskursi ----------
    group('ekskursi hasil', () {
      List<Candle> flat() {
        final d = bars(120);
        put(d, 40, h: 101.4, c: 100.2); // candle konfirmasi; acuan = close 100,2
        for (var i = 41; i < d.length; i++) {
          put(d, i, h: 100.3, l: 100.1, c: 100.2); // sesudah konfirmasi: sempit, agar ekskursi hanya dari candle yang disetel
        }
        return d;
      }

      test('hit pertama: arah berlawanan sisi yang ditembus = rev; searah = adv; satu candle menyentuh keduanya = adv', () {
        var d = flat();
        put(d, 41, l: 99.1); // turun >= 1 ATR (<= 99,2) lebih dulu
        var o = liqOutcome(d, 40, high: true, atr: 1.0);
        expect(o.first1, 'rev');
        d = flat();
        put(d, 42, h: 101.3);
        o = liqOutcome(d, 40, high: true, atr: 1.0);
        expect(o.first1, 'adv');
        d = flat();
        put(d, 41, h: 101.3, l: 99.1);
        expect(liqOutcome(d, 40, high: true, atr: 1.0).first1, 'adv');
        // cermin: sweep low, rev = naik
        d = flat();
        put(d, 41, h: 101.3);
        expect(liqOutcome(d, 40, high: false, atr: 1.0).first1, 'rev');
      });
      test('ekskursi per horizon (H10/H20/H40) dan done', () {
        final d = flat();
        put(d, 45, h: 100.9, l: 99.6); // H10: up 0,7 dn 0,6
        put(d, 55, h: 101.0, l: 99.4); // H20: up 0,8 dn 0,8
        put(d, 70, h: 101.1, l: 99.3); // H40: up 0,9 dn 0,9
        final o = liqOutcome(d, 40, high: true, atr: 1.0);
        expect(o.up[0], closeTo(0.7, 1e-9));
        expect(o.dn[0], closeTo(0.6, 1e-9));
        expect(o.up[1], closeTo(0.8, 1e-9));
        expect(o.dn[1], closeTo(0.8, 1e-9));
        expect(o.up[2], closeTo(0.9, 1e-9));
        expect(o.dn[2], closeTo(0.9, 1e-9));
        expect(o.first1, 'none');
        expect(o.done, true);
      });
      test('horizon belum lengkap = null; first1 belum ditentukan; done false', () {
        final d = flat();
        var o = liqOutcome(d.sublist(0, 46), 40, high: true, atr: 1.0); // 5 candle sesudah konfirmasi
        expect(o.up, [null, null, null]);
        expect(o.first1, isNull);
        expect(o.done, false);
        o = liqOutcome(d.sublist(0, 56), 40, high: true, atr: 1.0); // H10 lengkap, H20 belum
        expect(o.up[0], isNotNull);
        expect(o.up[1], isNull);
        expect(o.done, false);
      });
      test('tanpa look-ahead: candle pada dan sebelum konfirmasi (high/low) tidak memengaruhi hasil; candle sesudahnya memengaruhi', () {
        final a = flat();
        final base = liqOutcome(a, 40, high: true, atr: 1.0);
        final b = flat();
        put(b, 40, h: 110.0, l: 90.0); // candle konfirmasi sendiri (acuan hanya close)
        put(b, 39, h: 120.0, l: 80.0);
        put(b, 10, h: 130.0, l: 70.0);
        final o = liqOutcome(b, 40, high: true, atr: 1.0);
        expect(o.up, base.up);
        expect(o.dn, base.dn);
        expect(o.first1, base.first1);
        final c = flat();
        put(c, 41, h: 103.0);
        expect(liqOutcome(c, 40, high: true, atr: 1.0).up[0], isNot(base.up[0]));
      });
      test('atr <= 0 atau indeks tidak valid: tidak menghitung', () {
        final d = flat();
        expect(liqOutcome(d, 40, high: true, atr: 0).done, false);
        expect(liqOutcome(d, -1, high: true, atr: 1).up, [null, null, null]);
      });
    });

    test('sensitivitas sweepSlowMax: lag close-back pertama (1..6), selesai bila jendela lengkap', () {
      final d = base(80);
      for (var i = 30; i <= 33; i++) {
        put(d, i, h: 101.5, c: 101.3);
      }
      put(d, 34, c: 100.5); // lag 4
      var b = liqBackInside(d, 30, high: true, level: 101.0);
      expect(b.lag, 4);
      expect(b.done, true);
      for (var i = 30; i <= 36; i++) {
        put(d, i, h: 101.5, c: 101.3);
      }
      b = liqBackInside(d, 30, high: true, level: 101.0);
      expect(b.lag, isNull);
      expect(b.done, true); // 6 candle lewat, tidak ada close-back
      b = liqBackInside(d.sublist(0, 34), 30, high: true, level: 101.0);
      expect(b.done, false);
    });

    // ---------- konteks titik-waktu ----------
    test('konteks: hanya data sampai indeks tersebut; mengubah/menambah candle sesudahnya tidak berubah', () {
      for (var seed = 1; seed <= 8; seed++) {
        final d = walk(300, seed: seed, vol: 1 + (seed % 3) * 0.4);
        final c = liqContextAt(d, 180);
        expect(c.ok, true);
        final d2 = [...d];
        for (var i = 181; i < d2.length; i++) {
          d2[i] = Candle(d2[i].t, 500, 900, 100, 700, 1);
        }
        expect(liqContextAt(d2, 180), c, reason: 'seed $seed');
        expect(liqContextAt(d.sublist(0, 181), 180), c, reason: 'seed $seed');
        expect(liqContextAt(d.sublist(0, 250), 180), c);
      }
      expect(liqContextAt(bars(40), 30).ok, false); // data terlalu pendek untuk analisis
      expect(liqContextAt(bars(40), 99).ok, false);
    });

    // ---------- pembentukan sampel ----------
    test('fast: sampel lahir pada candle breach; slow: hanya SETELAH candle close-back selesai, eventT != confirmedT', () {
      final d = base(200);
      put(d, 155, h: 101.4, c: 101.2); // breach: close di luar
      put(d, 156, h: 101.3, c: 100.8); // close kembali (lag 1)
      // data berakhir di breach: masih breakout slowOpen -> belum ada sampel
      final e0 = ev1(d.sublist(0, 156));
      expect(e0.kind, LiqKind.breakout);
      expect(e0.slowOpen, true);
      expect(liqSampleFromEvent('XAUUSD', '5m', e0, d.sublist(0, 156), const []), isNull);
      // sesudah close-back selesai: slow
      final dd = d.sublist(0, 157);
      final e = ev1(dd);
      expect(e.kind, LiqKind.slow);
      final s = liqSampleFromEvent('XAUUSD', '5m', e, dd, const [])!;
      expect(s.kind, 'slow');
      expect(s.eventMs, _msOf(d[155].t));
      expect(s.confirmedMs, _msOf(d[156].t));
      expect(s.confirmedMs, isNot(s.eventMs));
      expect(s.lagToClose, 1);
      expect(s.seenLag, 0);
      expect(s.key, 'XAUUSD|5m|${e.id}');
      // konteks event dan confirmed dihitung pada data yang dipotong di waktunya masing-masing (di sini beda sesi: 12:55 vs 13:00 UTC)
      expect(s.eventCtx.sess, 'london');
      expect(s.confirmedCtx.sess, 'ny');
      expect(s.eventCtx, liqContextAt(d.sublist(0, 156), 155));
      expect(s.confirmedCtx, liqContextAt(d.sublist(0, 157), 156));
      // fast: eventT == confirmedT, konteks sama
      final f = base(200);
      put(f, 150, h: 101.4, c: 100.2);
      final fe = ev1(f);
      final fs = liqSampleFromEvent('XAUUSD', '5m', fe, f, const [])!;
      expect(fs.kind, 'fast');
      expect(fs.eventMs, fs.confirmedMs);
      expect(fs.eventCtx, fs.confirmedCtx);
      expect(fs.lagToClose, 0);
      expect(fs.high, true);
      expect(fs.wickDepth, closeTo(0.4, 1e-9));
    });

    test('breakout (kontrol) lahir setelah jendela sweepSlowMax habis; confirmedT = breach + 3 candle (bukan saat breach)', () {
      final d = base(200);
      for (var i = 155; i <= 158; i++) {
        put(d, i, h: 101.5, c: 101.3);
      }
      put(d, 159, c: 100.5); // close-back terlambat (lag 4)
      for (final n in [156, 157, 158]) {
        final e = ev1(d.sublist(0, n));
        expect(e.slowOpen, true, reason: 'n=$n');
        expect(liqSampleFromEvent('XAUUSD', '5m', e, d.sublist(0, n), const []), isNull, reason: 'n=$n');
      }
      final dd = d.sublist(0, 159); // idx terakhir 158 = breach + 3
      final e = ev1(dd);
      expect(e.kind, LiqKind.breakout);
      expect(e.slowOpen, false);
      final s = liqSampleFromEvent('XAUUSD', '5m', e, dd, const [])!;
      expect(s.kind, 'breakout');
      expect(s.eventMs, _msOf(d[155].t));
      expect(s.confirmedMs, _msOf(d[158].t));
      expect(s.lagToClose, 3);
      expect(s.backDone, false); // lag close-back 4..6 belum bisa diamati
      // data bertambah: lag 4 teramati; hasil dihitung HANYA dari candle sesudah d[158]
      final full = d.sublist(0, 200);
      expect(evaluateSample(s, full, const []), true);
      expect(s.backLag, 4);
      expect(s.backDone, true);
      expect(s.up[0], isNotNull);
    });

    test('hasil sampel tidak bergantung pada candle jauh sebelum konfirmasi (di luar jendela ATR), hanya pada candle sesudahnya', () {
      final d = base(200);
      put(d, 150, h: 101.4, c: 100.2);
      put(d, 155, h: 101.0, l: 99.3);
      final a = liqSampleFromEvent('XAUUSD', '5m', ev1(d), d, const [])!;
      final d2 = base(200);
      put(d2, 150, h: 101.4, c: 100.2);
      put(d2, 155, h: 101.0, l: 99.3);
      put(d2, 120, h: 100.9, l: 99.0);
      put(d2, 100, h: 100.9, l: 99.0);
      final b = liqSampleFromEvent('XAUUSD', '5m', ev1(d2), d2, const [])!;
      expect(b.up, a.up);
      expect(b.dn, a.dn);
      expect(b.first1, a.first1);
      final d3 = base(200);
      put(d3, 150, h: 101.4, c: 100.2);
      put(d3, 155, h: 101.0, l: 99.3);
      put(d3, 152, h: 100.9, l: 98.0); // candle sesudah konfirmasi: harus berpengaruh
      final c = liqSampleFromEvent('XAUUSD', '5m', ev1(d3), d3, const [])!;
      expect(c.dn[0], isNot(a.dn[0]));
    });

    test('evaluateSample: maju bertahap; bagian final tidak berubah walau data berikutnya sangat berbeda', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final bs = [brk(103, bull: false)];
      final s = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 105)), d.sublist(0, 105), bs)!;
      expect(s.status, LiqStatus.confirmed);
      expect(s.up[0], isNull);
      expect(s.isFinal, false);
      expect(evaluateSample(s, d.sublist(0, 111), bs), true); // H10 lengkap
      expect(s.up[0], isNotNull);
      final h10 = s.up[0];
      // data berikutnya berbeda drastis pada candle yang sudah dipakai: nilai H10 tidak ditimpa
      final w = [...d];
      for (var i = 101; i < w.length; i++) {
        w[i] = Candle(w[i].t, 100, 150, 60, 100, 1);
      }
      evaluateSample(s, w, bs);
      expect(s.up[0], h10);
      expect(s.up[1], isNotNull); // horizon baru terisi dari data yang ada
      expect(s.isFinal, true);
      final snap = jsonEncode(s.toJson());
      final w2 = [...d];
      for (var i = 90; i < w2.length; i++) {
        w2[i] = Candle(w2[i].t, 100, 300, 10, 200, 1);
      }
      expect(evaluateSample(s, w2, [brk(101, bull: true)]), false);
      expect(jsonEncode(s.toJson()), snap);
    });

    test('candle kejadian keluar dari jendela data: pending/hasil belum lengkap = LOST (bukan failed); yang sudah final tetap', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      // pending: belum ada konfirmasi
      final p = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 105)), d.sublist(0, 105), const [])!;
      expect(p.status, LiqStatus.pending);
      expect(evaluateSample(p, d.sublist(101), const []), true); // jendela mulai sesudah candle konfirmasi
      expect(p.status, LiqStatus.lost);
      expect(p.outcomeLost, true);
      expect(p.status, isNot(LiqStatus.failed));
      expect(p.isFinal, true);
      // confirmed (final) lalu hasil belum lengkap: status tetap confirmed, hasil lost
      final bs = [brk(103, bull: false)];
      final c = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 108)), d.sublist(0, 108), bs)!;
      expect(c.status, LiqStatus.confirmed);
      evaluateSample(c, d.sublist(105, 120), bs);
      expect(c.status, LiqStatus.confirmed);
      expect(c.outcomeLost, true);
      expect(c.up[0], isNull);
      // data lebih lama dari kejadian: tidak ada perubahan
      final q = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 105)), d.sublist(0, 105), const [])!;
      expect(evaluateSample(q, d.sublist(0, 90), const []), false);
      expect(q.status, LiqStatus.pending);
    });

    test('jendela bergeser tetapi masih mencakup candle konfirmasi: kunci dan hasil identik', () {
      final d = base(220);
      put(d, 190, h: 101.4, c: 100.2);
      put(d, 202, h: 101.2, l: 99.4);
      final a = liqSampleFromEvent('XAUUSD', '5m', ev1(d), d, const [])!;
      final sh = d.sublist(5); // pivot ikut bergeser ke idx 5
      final b = liqSampleFromEvent('XAUUSD', '5m', ev1(sh, piv: 5), sh, const [])!;
      expect(b.key, a.key); // satu kejadian = satu kunci walau indeks bergeser
      expect(b.eventMs, a.eventMs);
      expect(b.confirmedMs, a.confirmedMs);
      expect(b.level, a.level);
      expect(b.extreme, a.extreme);
      expect(b.up, a.up);
      expect(b.dn, a.dn);
      expect(b.first1, a.first1);
    });

    test('sampel: klasifikasi CHoCH/MSS menunggu satu candle lalu terkunci; waktu konfirmasi tidak berubah; final tidak berubah lagi', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final pre = [brk(103, bull: false)]; // tampilan pada n=104: belum ada displacement
      final s = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 104)), d.sublist(0, 104), pre)!;
      expect(s.status, LiqStatus.confirmed);
      expect(s.confirmMs, _msOf(d[103].t));
      expect(s.kindDone, false);
      expect(s.confirmKind, isNull);
      expect(s.isFinal, false);
      final full = [brk(103, bull: false, fvg: true)]; // candle 104 memenuhi FVG -> MSS
      expect(evaluateSample(s, d.sublist(0, 105), full), true);
      expect(s.confirmKind, 'mss');
      expect(s.kindDone, true);
      expect(s.classMs, _msOf(d[104].t));
      expect(s.confirmMs, _msOf(d[103].t)); // waktu konfirmasi struktur tidak bergeser
      // data lain sesudahnya tidak mengubah klasifikasi final
      evaluateSample(s, d, [brk(103, bull: false)]);
      expect(s.confirmKind, 'mss');
      // tanpa displacement: choch
      final s2 = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 104)), d.sublist(0, 104), pre)!;
      evaluateSample(s2, d.sublist(0, 105), pre);
      expect(s2.confirmKind, 'choch');
      expect(s2.kindDone, true);
    });

    test('klasifikasi menunggu: data berakhir di q tetap menunggu (pemindaian berulang), q+1 menentukan, sampel baru pada data penuh sama', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final pre = [brk(103, bull: false)];
      final fvg = [brk(103, bull: false, fvg: true)];
      final s = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 104)), d.sublist(0, 104), pre)!;
      for (var i = 0; i < 5; i++) {
        expect(evaluateSample(s, d.sublist(0, 104), pre), false, reason: 'ulang $i'); // data masih berakhir di q: tidak ada perubahan
        expect(s.status, LiqStatus.confirmed);
        expect(s.kindDone, false);
        expect(s.confirmKind, isNull);
      }
      // data yang lebih tua dari q (mis. respons usang): tetap menunggu, bukan lost
      expect(evaluateSample(s, d.sublist(0, 100), pre), false);
      expect(s.kindDone, false);
      expect(s.confirmKind, isNull);
      // candle q+1 tersedia
      expect(evaluateSample(s, d.sublist(0, 105), fvg), true);
      expect(s.confirmKind, 'mss');
      expect(s.kindDone, true);
      expect(s.classMs, _msOf(d[104].t));
      // sampel yang baru dibuat pada data penuh memberi klasifikasi dan waktu yang sama
      for (final n in [105, 110, 130]) {
        final t = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, n)), d.sublist(0, n), fvg)!;
        expect(t.confirmKind, 'mss', reason: 'n=$n');
        expect(t.confirmMs, s.confirmMs);
        expect(t.classMs, s.classMs);
      }
    });

    test('data bergeser: candle q dan q+1 masih ada (candle sweep sudah keluar) -> klasifikasi tetap ditentukan; hasil ekskursi lost', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final s = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 104)), d.sublist(0, 104), [brk(103, bull: false)])!;
      expect(s.kindDone, false);
      evaluateSample(s, d.sublist(101, 105), [brk(2, bull: false, fvg: true)]); // q = idx 2, q+1 = idx 3
      expect(s.status, LiqStatus.confirmed);
      expect(s.confirmKind, 'mss');
      expect(s.kindDone, true);
      expect(s.kindUsable, true);
      expect(s.outcomeLost, true);
    });

    test('lost klasifikasi hanya bila candle q sudah tidak tersedia atau break-nya tak ditemukan; status confirmed tetap', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final mk = () => liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 104)), d.sublist(0, 104), [brk(103, bull: false)])!;
      final a = mk();
      evaluateSample(a, d.sublist(104), const []); // jendela mulai sesudah q
      expect(a.status, LiqStatus.confirmed);
      expect(a.confirmKind, 'lost');
      expect(a.kindDone, true);
      expect(a.kindUsable, false);
      final b = mk();
      evaluateSample(b, d.sublist(0, 106), const []); // q ada, tetapi break berlawanan tidak ada lagi di analisis
      expect(b.status, LiqStatus.confirmed);
      expect(b.confirmKind, 'lost');
      expect(b.kindUsable, false);
    });

    test('statistik klasifikasi terpisah dari konfirmasi: lost-klasifikasi tetap confirmed, tidak masuk perbandingan CHoCH vs MSS', () {
      LiqSample mk(LiqStatus st, {String? kind, bool done = true}) {
        final x = LiqSample.fromJson({'v': 1, 'code': 'X', 'iv': '5m', 'id': 'LIQ:${st.index}:${kind ?? 'n'}:$done'})!;
        x.status = st;
        x.confirmKind = kind;
        x.kindDone = done;
        return x;
      }

      final xs = [
        mk(LiqStatus.confirmed, kind: 'choch'),
        mk(LiqStatus.confirmed, kind: 'mss'),
        mk(LiqStatus.confirmed, done: false),
        mk(LiqStatus.confirmed, kind: 'lost'),
        mk(LiqStatus.failed),
        mk(LiqStatus.lost),
      ];
      expect(liqKindCounts(xs), {'choch': 1, 'mss': 1, 'waiting': 1, 'lost': 1});
      expect(liqClassRate(xs), closeTo(2 / 4, 1e-12));
      expect(liqConfirmRate(xs), closeTo(4 / 5, 1e-12)); // lost-klasifikasi tetap confirmed; status lost tidak di penyebut
      expect([for (final x in xs) x.kindUsable], [true, true, false, false, false, false]);
      expect(liqClassRate([mk(LiqStatus.failed), mk(LiqStatus.lost)]), isNull);
    });

    test('statistik: lost dan pending tidak dihitung sebagai failed/kerugian dan tidak masuk penyebut tingkat konfirmasi', () {
      LiqSample mk(LiqStatus st) {
        final x = LiqSample.fromJson({'v': 1, 'code': 'X', 'iv': '5m', 'id': 'LIQ:${st.index}:H'})!;
        x.status = st;
        return x;
      }

      final xs = [mk(LiqStatus.confirmed), mk(LiqStatus.confirmed), mk(LiqStatus.failed), mk(LiqStatus.expired), mk(LiqStatus.lost), mk(LiqStatus.lost), mk(LiqStatus.pending)];
      final c = liqStatusCounts(xs);
      expect(c, {'pending': 1, 'confirmed': 2, 'failed': 1, 'expired': 1, 'lost': 2});
      expect(liqConfirmRate(xs), closeTo(2 / 4, 1e-12)); // penyebut = confirmed+failed+expired
      expect(liqConfirmRate([mk(LiqStatus.lost), mk(LiqStatus.pending)]), isNull);
      expect(mk(LiqStatus.lost).statusUsable, false);
      expect(mk(LiqStatus.pending).statusUsable, false);
      expect(mk(LiqStatus.failed).statusUsable, true);
      final lostOut = mk(LiqStatus.confirmed)..outcomeLost = true;
      expect(lostOut.outcomeUsable, false);
      // lost hanya berasal dari evaluateSample (data tidak cukup), tidak pernah dari aturan failed
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final p = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 105)), d.sublist(0, 105), const [])!;
      evaluateSample(p, d.sublist(101), const []);
      expect(p.status, LiqStatus.lost);
      expect(p.failMs, isNull);
      expect(p.statusUsable, false);
    });

    test('JSON: bolak-balik utuh, kunci hilang ditoleransi, skema asing diabaikan', () {
      final d = base(220);
      put(d, 100, h: 101.4, c: 100.2);
      final s = liqSampleFromEvent('XAUUSD', '5m', ev1(d.sublist(0, 108)), d.sublist(0, 108), [brk(103, bull: false)])!;
      evaluateSample(s, d, [brk(103, bull: false)]);
      final j = jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>;
      final r = LiqSample.fromJson(j)!;
      expect(jsonEncode(r.toJson()), jsonEncode(s.toJson()));
      expect(r.key, s.key);
      expect(r.status, s.status);
      expect(r.eventCtx, s.eventCtx);
      final bad = Map<String, dynamic>.from(j)..['v'] = 2;
      expect(LiqSample.fromJson(bad), isNull);
      final lean = {'v': 1, 'code': 'X', 'iv': '5m', 'id': 'LIQ:1:H'};
      final l = LiqSample.fromJson(lean)!;
      expect(l.status, LiqStatus.pending);
      expect(l.up, [null, null, null]);
    });
  });

  group('Tahap 3C-2 – penyimpanan JSON sampel likuiditas (liqlog)', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('liqlog'));
    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    List<Candle> bars(int n) {
      final t0 = DateTime.utc(2026, 1, 1);
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    SmcBreak brk(int to, {required bool bull, bool fvg = false}) {
      final b = SmcBreak(to - 5, to, 100, bull, true, prevTrend: 1);
      if (fvg) {
        b.dispFvg = true;
        b.confirmedAt = to + 1;
      }
      return b;
    }

    List<Candle> dat(int breach, int n) {
      final d = bars(n);
      put(d, 10, h: 101.0);
      put(d, breach, h: 101.4, c: 100.2);
      return d;
    }

    // sampel pending: breach di idx [i], data berakhir 3 candle sesudahnya, tanpa break
    LiqSample mk(int i, {String code = 'XAUUSD'}) {
      final d = dat(i, i + 3);
      final e = buildLiqEvents(d, 3, [10], const [], const [], const []).single;
      return liqSampleFromEvent(code, '5m', e, d, const [])!;
    }

    LiqSample fin(LiqSample s) {
      s.status = LiqStatus.confirmed;
      s.kindDone = true;
      s.confirmKind = 'choch';
      s.confirmMs = s.eventMs + 300000;
      s.classMs = s.eventMs + 600000;
      s.outcomeDone = true;
      s.backDone = true;
      return s;
    }

    LiqLog lg({int maxFinal = 1000, int maxTotal = 5000, Future<void> Function()? br}) => LiqLog(tmp.path, maxFinal: maxFinal, maxTotal: maxTotal, beforeRename: br);

    test('simpan lalu baca ulang: seluruh kolom sama; berkas JSON sah, satu sampel per baris, terurut', () async {
      final a = mk(100), b = mk(60);
      final w = await lg().upsert([a, b]);
      expect(w.ok, true);
      expect(w.added, 2);
      final l = await lg().load();
      expect(l.status, 'ok');
      expect(l.samples.length, 2);
      final byKey = {for (final s in l.samples) s.key: s};
      expect(jsonEncode(byKey[a.key]!.toJson()), jsonEncode(a.toJson()));
      expect(jsonEncode(byKey[b.key]!.toJson()), jsonEncode(b.toJson()));
      final text = File(lg().mainPath).readAsStringSync();
      final j = jsonDecode(text) as Map;
      expect(j['liqlog'], 1);
      expect(j['n'], 2);
      final lines = text.split('\n');
      expect(lines.length, 4); // header, 2 sampel, penutup
      expect((j['samples'] as List).map((e) => e['ev']).toList(), [b.eventMs, a.eventMs]); // terurut waktu kejadian
    });

    test('ID sama tidak ganda: upsert berulang dan data cadangan yang sama idempoten', () async {
      final a = mk(100);
      for (var i = 0; i < 4; i++) {
        await lg().upsert([a]);
      }
      final before = File(lg().mainPath).readAsStringSync().split('\n').sublist(1);
      await lg().upsert([mk(100)]);
      final l = await lg().load();
      expect(l.samples.length, 1);
      expect(File(lg().mainPath).readAsStringSync().split('\n').sublist(1), before);
      // kode/TF berbeda = kunci berbeda
      await lg().upsert([mk(100, code: 'EURUSD')]);
      expect((await lg().load()).samples.length, 2);
    });

    test('metadata kejadian dan konteks tidak tertimpa walau sampel masuk berisi nilai lain', () async {
      final a = mk(100);
      await lg().upsert([a]);
      final x = mk(100);
      final j = x.toJson();
      j['lvl'] = 999.0;
      j['ctxE'] = {'ok': false};
      j['seen'] = 1;
      j['src'] = 'lain';
      await lg().upsert([LiqSample.fromJson(j)!]);
      final s = (await lg().load()).samples.single;
      expect(s.level, a.level);
      expect(s.seenMs, a.seenMs);
      expect(s.source, a.source);
      expect(jsonEncode(s.eventCtx.toJson()), jsonEncode(a.eventCtx.toJson()));
    });

    test('pending diperbarui oleh refresh (tanpa menjadi lost); final tidak berubah lagi', () async {
      final d = dat(100, 200);
      final e = buildLiqEvents(d.sublist(0, 103), 3, [10], const [], const [], const []).single;
      final s = liqSampleFromEvent('XAUUSD', '5m', e, d.sublist(0, 103), const [])!;
      expect(s.status, LiqStatus.pending);
      await lg().upsert([s]);
      // refresh berulang pada data yang sama: tetap pending
      for (var i = 0; i < 3; i++) {
        await lg().refresh('XAUUSD', '5m', d.sublist(0, 103), const []);
      }
      expect((await lg().load()).samples.single.status, LiqStatus.pending);
      // jendela habis tanpa konfirmasi: expired (bukan lost)
      final w = await lg().refresh('XAUUSD', '5m', d, const []);
      expect(w.ok, true);
      final x = (await lg().load()).samples.single;
      expect(x.status, LiqStatus.expired);
      expect(x.isFinal, true);
      // final: upsert/refresh dengan data lain tidak mengubah
      final snap = jsonEncode(x.toJson());
      await lg().refresh('XAUUSD', '5m', d, [brk(103, bull: false)]);
      await lg().upsert([s]);
      expect(jsonEncode((await lg().load()).samples.single.toJson()), snap);
    });

    test('aturan waiting: tanpa batas waktu; q+1 belum ada tetap menunggu; q+1 datang lanjut; q hilang -> lost (confirmed tetap)', () async {
      final d = dat(100, 220);
      final pre = [brk(103, bull: false)];
      final s = liqSampleFromEvent('XAUUSD', '5m', buildLiqEvents(d.sublist(0, 104), 3, [10], const [], const [], const []).single, d.sublist(0, 104), pre)!;
      expect(s.kindDone, false);
      await lg().upsert([s]);
      for (var i = 0; i < 4; i++) {
        await lg().refresh('XAUUSD', '5m', d.sublist(0, 104), pre);
      }
      var x = (await lg().load()).samples.single;
      expect(x.status, LiqStatus.confirmed);
      expect(x.kindDone, false);
      expect(x.confirmKind, isNull);
      expect(x.isFinal, false);
      // aplikasi berhenti lama; candle q+1 tersedia kemudian -> lanjut
      await lg().refresh('XAUUSD', '5m', d.sublist(0, 105), [brk(103, bull: false, fvg: true)]);
      x = (await lg().load()).samples.single;
      expect(x.confirmKind, 'mss');
      expect(x.kindDone, true);
      // sampel lain: q sudah keluar dari data -> lost, status tetap confirmed
      final t = liqSampleFromEvent('XAUUSD', '5m', buildLiqEvents(d.sublist(0, 104), 3, [10], const [], const [], const []).single, d.sublist(0, 104), pre)!;
      final l2 = LiqLog('${tmp.path}/b');
      await l2.upsert([t]);
      await l2.refresh('XAUUSD', '5m', d.sublist(110, 130), const []);
      final y = (await l2.load()).samples.single;
      expect(y.status, LiqStatus.confirmed);
      expect(y.confirmKind, 'lost');
      expect(y.kindUsable, false);
    });

    test('berkas utama rusak: dipulihkan dari cadangan, salinan rusak dikarantina (tidak dihapus), tidak diganti kosong', () async {
      await lg().upsert([mk(100)]);
      await lg().upsert([mk(60)]); // sekarang ada .bak berisi 1 sampel
      final main = File(lg().mainPath);
      main.writeAsStringSync('{"liqlog":1,"samples":[\n{"v":1,"id":"X'); // terpotong
      final l = await lg().load();
      expect(l.status, 'recovered-bak');
      expect(l.samples.length, 2);
      expect(main.readAsStringSync().startsWith('{"liqlog":1,"samples":[\n{"v":1,"id":"X'), true); // load() tidak menulis
      final w = await lg().upsert([mk(40)]);
      expect(w.ok, true);
      expect(w.loadStatus, 'recovered-bak');
      expect((await lg().load()).samples.length, 3);
      expect(tmp.listSync().whereType<File>().where((f) => f.path.contains('.corrupt-')).length, 1);
    });

    test('berkas rusak tanpa cadangan: baris utuh diselamatkan; tak ada yang bisa dibaca -> unrecoverable dan tidak ditimpa kosong', () async {
      final a = mk(100), b = mk(60);
      await lg().upsert([a, b]);
      if (File(lg().bakPath).existsSync()) File(lg().bakPath).deleteSync();
      final text = File(lg().mainPath).readAsStringSync();
      final cut = text.substring(0, text.length - 40); // buang ekor: baris terakhir terpotong
      File(lg().mainPath).writeAsStringSync(cut);
      final l = await lg().load();
      expect(l.status, 'salvaged');
      expect(l.samples.length, 1);
      // total rusak
      File(lg().mainPath).writeAsStringSync('@@@ bukan json');
      final l2 = await lg().load();
      expect(l2.status, 'unrecoverable');
      expect(l2.samples, isEmpty);
      expect(File(lg().mainPath).readAsStringSync(), '@@@ bukan json'); // belum diubah oleh baca
      final w = await lg().upsert([mk(40)]); // penulisan memulai dokumen baru, tetapi isi rusak tetap tersimpan sebagai karantina
      expect(w.ok, true);
      expect(w.loadStatus, 'unrecoverable');
      final q = tmp.listSync().whereType<File>().where((f) => f.path.contains('.corrupt-')).toList();
      expect(q.any((f) => f.readAsStringSync() == '@@@ bukan json'), true);
    });

    test('penulisan terputus sebelum rename: berkas utama utuh, sisa .tmp dibersihkan, ulang berhasil tanpa duplikat', () async {
      await lg().upsert([mk(100)]);
      final before = File(lg().mainPath).readAsStringSync();
      final w = await lg(br: () async => throw StateError('mati')).upsert([mk(60)]);
      expect(w.ok, false);
      expect(w.error, 'io');
      expect(File(lg().mainPath).readAsStringSync(), before);
      expect(tmp.listSync().whereType<File>().where((f) => f.path.contains('.tmp.')).length, 1); // peninggalan
      expect(File(lg().lockPath).existsSync(), false); // kunci dilepas
      final w2 = await lg().upsert([mk(60)]);
      expect(w2.ok, true);
      expect(tmp.listSync().whereType<File>().where((f) => f.path.contains('.tmp.')).length, 0);
      expect((await lg().load()).samples.length, 2);
    });

    test('dua penulis bersamaan (dua instans, Future.wait): tidak ada sampel hilang atau tertimpa', () async {
      final A = LiqLog(tmp.path), B = LiqLog(tmp.path);
      final as = [for (var i = 0; i < 6; i++) mk(40 + i * 7)];
      final bs = [for (var i = 0; i < 6; i++) mk(41 + i * 7)];
      final rs = await Future.wait([for (var i = 0; i < 6; i++) ...[A.upsert([as[i]]), B.upsert([bs[i]])]]);
      expect(rs.every((r) => r.ok), true);
      final l = await A.load();
      expect(l.samples.length, 12);
      expect({for (final s in l.samples) s.key}.length, 12);
    });

    test('dua penulis bersamaan lintas isolate nyata: kedua himpunan tersimpan lengkap', () async {
      final as = [for (var i = 0; i < 5; i++) mk(40 + i * 9)];
      final bs = [for (var i = 0; i < 5; i++) mk(43 + i * 9)];
      Future<bool> run(List<LiqSample> xs) async {
        final rp = ReceivePort();
        await Isolate.spawn(_liqIsoEntry, [rp.sendPort, tmp.path, xs.map((s) => jsonEncode(s.toJson())).toList()]);
        final r = await rp.first;
        rp.close();
        return r == true;
      }

      final r = await Future.wait([run(as), run(bs), run(as)]);
      expect(r, [true, true, true]);
      final l = await lg().load();
      expect(l.samples.length, 10);
      expect(l.status, 'ok');
    });

    test('kunci basi diambil alih; kunci segar menahan lalu gagal dengan error lock tanpa mengubah data', () async {
      await lg().upsert([mk(100)]);
      final lk = File(lg().lockPath)..writeAsStringSync('mati');
      lk.setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));
      final w = await lg().upsert([mk(60)]);
      expect(w.ok, true);
      expect(File(lg().lockPath).existsSync(), false);
      File(lg().lockPath).writeAsStringSync('hidup');
      final before = File(lg().mainPath).readAsStringSync();
      final w2 = await LiqLog(tmp.path, lockWait: const Duration(milliseconds: 150)).upsert([mk(40)]);
      expect(w2.ok, false);
      expect(w2.error, 'lock');
      expect(File(lg().mainPath).readAsStringSync(), before);
      expect(File(lg().lockPath).existsSync(), true); // bukan milik kita: tidak dihapus
    });

    test('kapasitas: hanya sampel FINAL tertua dibuang; pending tidak pernah dibuang; maxTotal menolak sampel baru', () async {
      final pend = [mk(100), mk(101)];
      final fins = [for (var i = 0; i < 5; i++) fin(mk(30 + i))];
      final w = await lg(maxFinal: 3).upsert([...pend, ...fins]);
      expect(w.trimmed, 2);
      final l = await lg(maxFinal: 3).load();
      expect(l.samples.length, 5);
      expect(l.samples.where((s) => s.isFinal).length, 3);
      expect(l.samples.where((s) => !s.isFinal).length, 2);
      final keep = l.samples.where((s) => s.isFinal).map((s) => s.eventMs).toList()..sort();
      final all = fins.map((s) => s.eventMs).toList()..sort();
      expect(keep, all.sublist(2)); // tertua dibuang
      // maxTotal: sampel baru ditolak, yang ada tidak dihapus
      final w2 = await lg(maxFinal: 3, maxTotal: 5).upsert([mk(120), mk(121)]);
      expect(w2.rejected, 2);
      expect(w2.added, 0);
      expect((await lg(maxFinal: 3).load()).samples.length, 5);
      // pending yang sudah ada masih bisa diperbarui walau penuh
      expect((await lg(maxFinal: 3, maxTotal: 5).upsert([pend[0]])).ok, true);
    });

    test('skema/versi: berkas lebih baru tak ditulis ulang; daftar polos v0 dimigrasi; sampel skema asing dipertahankan verbatim', () async {
      final a = mk(100);
      final f = File(lg().mainPath);
      f.writeAsStringSync('{"liqlog":2,"samples":[\n{"v":9}\n]}');
      final l = await lg().load();
      expect(l.status, 'unsupported');
      final w = await lg().upsert([a]);
      expect(w.ok, false);
      expect(w.error, 'unsupported');
      expect(f.readAsStringSync(), '{"liqlog":2,"samples":[\n{"v":9}\n]}');
      // v0 (daftar polos)
      f.writeAsStringSync(jsonEncode([a.toJson()]));
      final l0 = await lg().load();
      expect(l0.status, 'legacy');
      expect(l0.samples.length, 1);
      await lg().upsert([mk(60)]);
      final j = jsonDecode(f.readAsStringSync()) as Map;
      expect(j['liqlog'], 1);
      expect((j['samples'] as List).length, 2);
      // sampel dengan skema asing di dalam berkas v1
      final u = {'v': 7, 'id': 'zzz', 'extra': [1, 2]};
      f.writeAsStringSync('{"liqlog":1,"n":2,"samples":[\n${jsonEncode(a.toJson())},\n${jsonEncode(u)}\n]}');
      final l1 = await lg().load();
      expect(l1.samples.length, 1);
      expect(l1.unknown.length, 1);
      await lg().upsert([mk(60)]);
      final l2 = await lg().load();
      expect(l2.unknown.single['v'], 7);
      expect(l2.samples.length, 2);
    });

    LiqLog lk2({Duration stale = const Duration(milliseconds: 250), Duration hb = Duration.zero, Future<void> Function()? br, Duration wait = const Duration(seconds: 10)}) =>
        LiqLog(tmp.path, staleLock: stale, heartbeat: hb, lockWait: wait, beforeRename: br);

    test('kunci: penulisan lebih lama dari batas basi tidak diambil alih selama heartbeat berjalan; kedua penulis selesai tanpa kehilangan', () async {
      final a = mk(100), b = mk(60);
      var first = true;
      final A = lk2(hb: const Duration(milliseconds: 40), br: () async {
        if (first) {
          first = false;
          await Future.delayed(const Duration(milliseconds: 900)); // 3,6x batas basi
        }
      });
      final B = lk2(hb: const Duration(milliseconds: 40));
      final fa = A.upsert([a]);
      await Future.delayed(const Duration(milliseconds: 100));
      final fb = B.upsert([b]); // harus menunggu A, bukan mengambil alih
      final r = await Future.wait([fa, fb]);
      expect(r.every((x) => x.ok), true);
      expect(r[0].error, isNull);
      final l = await lg().load();
      expect(l.samples.length, 2);
      expect(tmp.listSync().whereType<File>().where((f) => f.path.contains('.tmp.') || f.path.contains('.stale.')).length, 0);
      expect(File(lg().lockPath).existsSync(), false);
    });

    test('kunci: A beku (tanpa heartbeat) diambil alih B; A bangun tidak menimpa hasil B, tidak melepas kunci B, lalu menggabung ulang; semua sampel utuh', () async {
      final a = mk(100), b = mk(60);
      final compA = Completer<void>(), compB = Completer<void>();
      var firstA = true;
      final A = lk2(br: () async {
        if (firstA) {
          firstA = false;
          await compA.future; // A "beku" di antara menulis temp dan rename
        }
      });
      final B = lk2(hb: const Duration(milliseconds: 40), br: () async => await compB.future); // B hidup (heartbeat) tetapi lambat
      final fa = A.upsert([a]);
      await Future.delayed(const Duration(milliseconds: 600)); // > batas basi 250 ms, tanpa heartbeat
      final fb = B.upsert([b]); // mengambil alih kunci basi A
      await Future.delayed(const Duration(milliseconds: 300));
      expect(File(lg().lockPath).existsSync(), true);
      final tokenB = File(lg().lockPath).readAsStringSync();
      compA.complete(); // A bangun: kepemilikan sudah hilang
      await Future.delayed(const Duration(milliseconds: 300));
      expect(File(lg().mainPath).existsSync(), false, reason: 'A tidak boleh menulis berkas utama');
      expect(File(lg().lockPath).existsSync(), true, reason: 'A tidak boleh melepas kunci milik B');
      expect(File(lg().lockPath).readAsStringSync(), tokenB);
      compB.complete(); // B menyelesaikan penulisan
      final rb = await fb;
      expect(rb.ok, true);
      final ra = await fa; // A mengulang setelah B selesai: menggabung, bukan menimpa
      expect(ra.ok, true);
      final l = await lg().load();
      expect(l.samples.length, 2);
      expect({for (final s in l.samples) s.key}, {a.key, b.key});
      expect(File(lg().lockPath).existsSync(), false);
    });

    test('kunci: berkas utama diubah penulis lain sesudah A membaca -> A membatalkan rename dan menggabung ulang (hasil B tidak hilang)', () async {
      final a = mk(100), b = mk(60);
      var firstA = true;
      final A = LiqLog(tmp.path, beforeRename: () async {
        if (firstA) {
          firstA = false;
          // penulis lain menyelesaikan penulisan sementara A tertunda (di sini langsung menulis berkas utama)
          File(lg().mainPath).writeAsStringSync('{"liqlog":1,"saved":1,"n":1,"samples":[\n${jsonEncode(b.toJson())}\n]}');
        }
      });
      final r = await A.upsert([a]);
      expect(r.ok, true);
      final l = await lg().load();
      expect({for (final s in l.samples) s.key}, {a.key, b.key});
    });

    test('kunci: dua pengambil alih kunci basi bersamaan (4 instans + 3 isolate) -> semua sukses, tidak ada sampel hilang/ganda, kunci bersih', () async {
      File(lg().lockPath)
        ..writeAsStringSync('mati')
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));
      final xs = [for (var i = 0; i < 4; i++) mk(40 + i * 5)];
      final r1 = Future.wait([for (final x in xs) LiqLog(tmp.path).upsert([x])]);
      final r1v = await r1;
      expect(r1v.every((x) => x.ok), true);
      expect((await lg().load()).samples.length, 4);
      // ulang dengan isolate nyata
      File(lg().lockPath)
        ..writeAsStringSync('mati')
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));
      final ys = [for (var i = 0; i < 3; i++) [mk(80 + i * 5), mk(81 + i * 5)]];
      Future<bool> run(List<LiqSample> p) async {
        final rp = ReceivePort();
        await Isolate.spawn(_liqIsoEntry, [rp.sendPort, tmp.path, p.map((s) => jsonEncode(s.toJson())).toList()]);
        final r = await rp.first;
        rp.close();
        return r == true;
      }

      expect(await Future.wait([for (final p in ys) run(p)]), [true, true, true]);
      final l = await lg().load();
      expect(l.samples.length, 4 + 6);
      expect({for (final s in l.samples) s.key}.length, 10);
      expect(File(lg().lockPath).existsSync(), false);
      expect(tmp.listSync().whereType<File>().where((f) => f.path.contains('.stale.')).length, 0);
    });

    test('kunci: setiap kunci berisi token unik; pelepasan hanya oleh pemilik', () async {
      final toks = <String>{};
      final hold = Completer<void>();
      final A = LiqLog(tmp.path, lockWait: const Duration(milliseconds: 400), beforeRename: () async => await hold.future);
      final fa = A.upsert([mk(100)]);
      await Future.delayed(const Duration(milliseconds: 150));
      toks.add(File(lg().lockPath).readAsStringSync());
      // pihak asing mengganti isi kunci -> A tidak boleh menghapusnya saat selesai
      File(lg().lockPath).writeAsStringSync('milik-orang-lain');
      hold.complete();
      final r = await fa;
      expect(r.ok, false);
      expect(['lost', 'lock'].contains(r.error), true); // batal; pengulangan menemui kunci asing yang segar -> 'lock'
      expect(File(lg().mainPath).existsSync(), false);
      expect(File(lg().lockPath).readAsStringSync(), 'milik-orang-lain');
      expect(toks.single.isNotEmpty && toks.single != 'milik-orang-lain', true);
      // dua kunci berurutan memakai token berbeda
      File(lg().lockPath).deleteSync();
      final h2 = Completer<void>();
      final B = LiqLog(tmp.path, beforeRename: () async => await h2.future);
      final fb = B.upsert([mk(60)]);
      await Future.delayed(const Duration(milliseconds: 150));
      toks.add(File(lg().lockPath).readAsStringSync());
      h2.complete();
      await fb;
      expect(toks.length, 2);
    });

    test('crash recovery: proses mati di tiap tahap pergantian berkas utama -> data lama tidak hilang; berkas utama robek tetap pulih dari .bak', () async {
      for (final stage in ['tmp', 'bak', 'check', 'renamed', 'bak2']) {
        final dir = Directory('${tmp.path}/c$stage')..createSync();
        final a1 = mk(100), a2 = mk(60), b = mk(40);
        await LiqLog(dir.path).upsert([a1, a2]);
        final dead = LiqLog(dir.path, onStage: (s) async {
          if (s == stage) throw StateError('mati di $s');
        });
        final r = await dead.upsert([b]);
        expect(r.ok, false, reason: stage);
        expect(dead.unsavedCount, 1, reason: stage); // hanya di memori: tidak diklaim tersimpan
        // proses mati sungguhan meninggalkan kunci basi
        File('${dir.path}/liq_log.lock')
          ..writeAsStringSync('mati')
          ..setLastModifiedSync(DateTime.now().subtract(const Duration(minutes: 5)));
        final keys = {a1.key, a2.key};
        var l = await LiqLog(dir.path).load();
        expect(l.samples.map((s) => s.key).toSet().containsAll(keys), true, reason: '$stage: utama utuh');
        expect(['ok', 'recovered-bak'].contains(l.status), true, reason: stage);
        // kerusakan tambahan: berkas utama robek -> harus pulih dari .bak (a1, a2 ada di cadangan pada semua tahap)
        final mainF = File('${dir.path}/liq_log.json');
        final txt = mainF.readAsStringSync();
        mainF.writeAsStringSync(txt.substring(0, txt.length ~/ 2));
        l = await LiqLog(dir.path).load();
        expect(l.samples.map((s) => s.key).toSet().containsAll(keys), true, reason: '$stage: pulih dari bak/salvage');
        // pemulihan penuh: penulisan berikutnya berhasil, tanpa sisa temp, semua sampel ada, tanpa duplikat
        final w = await LiqLog(dir.path).upsert([b]);
        expect(w.ok, true, reason: stage);
        l = await LiqLog(dir.path).load();
        expect(l.samples.map((s) => s.key).toSet(), {a1.key, a2.key, b.key}, reason: stage);
        expect(l.samples.length, 3);
        expect(dir.listSync().whereType<File>().where((f) => f.path.contains('.tmp.')).length, 0, reason: stage);
      }
      // mati saat penulisan PERTAMA (belum ada berkas apa pun): tidak ada berkas setengah jadi yang terbaca
      for (final stage in ['tmp', 'bak', 'check']) {
        final dir = Directory('${tmp.path}/f$stage')..createSync();
        final dead = LiqLog(dir.path, onStage: (s) async {
          if (s == stage) throw StateError('mati');
        });
        expect((await dead.upsert([mk(100)])).ok, false);
        expect((await LiqLog(dir.path).load()).samples, isEmpty);
        expect((await LiqLog(dir.path).load()).status, 'empty');
      }
    });

    test('race rename: A beku tepat setelah cek terakhir, B mengambil alih dan commit; temp A sudah dibersihkan B -> A gagal, hasil B utuh, data A tidak hilang', () async {
      final a = mk(100), b = mk(60);
      final compA = Completer<void>();
      var first = true;
      final A = LiqLog(tmp.path, staleLock: const Duration(milliseconds: 250), heartbeat: Duration.zero, onStage: (s) async {
        if (s == 'check' && first) {
          first = false;
          await compA.future;
        }
      });
      final fa = A.upsert([a]);
      await Future.delayed(const Duration(milliseconds: 700));
      final rb = await LiqLog(tmp.path, staleLock: const Duration(milliseconds: 250)).upsert([b]); // B mengambil alih dan selesai
      expect(rb.ok, true);
      final afterB = File(lg().mainPath).readAsStringSync();
      compA.complete();
      final ra = await fa;
      expect(ra.ok, false); // A tidak bisa rename (temp-nya dibersihkan pemilik baru)
      expect(File(lg().mainPath).readAsStringSync(), afterB); // hasil B tidak tertimpa
      expect(A.unsavedCount, 1); // data A hanya di memori, tidak diklaim tersimpan
      expect((await lg().load()).samples.map((s) => s.key).toSet(), {b.key});
      // percobaan berikutnya menyimpan data A
      final r2 = await A.refresh('XAUUSD', '5m', bars(10), const []);
      expect(r2.ok, true);
      expect(A.unsavedCount, 0);
      expect((await lg().load()).samples.map((s) => s.key).toSet(), {a.key, b.key});
    });

    test('race rename (terburuk): temp A masih ada saat A bangun -> A menimpa berkas utama, mendeteksi kehilangan kunci, menggabung ulang dari cadangan; sampel A dan B utuh', () async {
      final a = mk(100), b = mk(60);
      final compA = Completer<void>();
      var first = true;
      String? tmpName, tmpText;
      final A = LiqLog(tmp.path, staleLock: const Duration(milliseconds: 250), heartbeat: Duration.zero, onStage: (s) async {
        if (s == 'check' && first) {
          first = false;
          final f = tmp.listSync().whereType<File>().firstWhere((f) => f.path.contains('liq_log.json.tmp.') && !f.path.contains('.tmp.bak.'));
          tmpName = f.path;
          tmpText = f.readAsStringSync();
          await compA.future;
          File(tmpName!).writeAsStringSync(tmpText!); // simulasi: pembersihan temp oleh B gagal/terlewat
        }
      });
      final fa = A.upsert([a]);
      await Future.delayed(const Duration(milliseconds: 700));
      final rb = await LiqLog(tmp.path, staleLock: const Duration(milliseconds: 250)).upsert([b]);
      expect(rb.ok, true);
      expect((await lg().load()).samples.map((s) => s.key).toSet(), {b.key});
      compA.complete();
      final ra = await fa;
      expect(ra.ok, true); // menimpa lalu memulihkan lewat cadangan
      final l = await lg().load();
      expect(l.samples.map((s) => s.key).toSet(), {a.key, b.key});
      expect(l.samples.length, 2);
      expect(A.unsavedCount, 0);
    });

    test('retry: 3 percobaan semuanya gagal -> ok=false, data tetap di antrean memori (tidak diklaim tersimpan) dan ditulis pada operasi berikutnya', () async {
      final a = mk(100);
      final foreign = <LiqSample>[];
      var n = 0;
      final A = LiqLog(tmp.path, beforeRename: () async {
        // penulis lain mengubah berkas utama pada SETIAP percobaan -> A selalu batal ('lost')
        foreign.add(mk(30 + n++));
        File(lg().mainPath).writeAsStringSync('{"liqlog":1,"saved":$n,"n":${foreign.length},"samples":[\n${foreign.map((s) => jsonEncode(s.toJson())).join(',\n')}\n]}');
      });
      final r = await A.upsert([a]);
      expect(n, 3);
      expect(r.ok, false);
      expect(r.error, 'lost');
      expect(A.unsavedCount, 1);
      expect((await lg().load()).samples.any((s) => s.key == a.key), false); // belum tersimpan di disk
      expect(File(lg().lockPath).existsSync(), false);
      // operasi berikutnya (bahkan refresh tanpa data baru) menulis antrean; penulis lain tidak hilang
      final A2 = LiqLog(tmp.path);
      expect(A2.unsavedCount, 0); // instans baru TIDAK punya antrean: bukti bahwa antrean hanya memori
      final r2 = await LiqLog(tmp.path).upsert([a]);
      expect(r2.ok, true);
      final l = await lg().load();
      expect(l.samples.map((s) => s.key).toSet(), {a.key, ...foreign.map((s) => s.key)});
    });

    test('retry: kegagalan kunci dan io juga mengantre; refresh berikutnya menulis antrean tanpa duplikat', () async {
      final a = mk(100), b = mk(60);
      File(lg().lockPath).writeAsStringSync('hidup');
      final A = LiqLog(tmp.path, lockWait: const Duration(milliseconds: 150));
      expect((await A.upsert([a])).error, 'lock');
      expect(A.unsavedCount, 1);
      expect((await A.upsert([a, b])).error, 'lock'); // sampel sama tidak diantre ganda
      expect(A.unsavedCount, 2);
      File(lg().lockPath).deleteSync();
      final r = await A.refresh('XAUUSD', '5m', bars(10), const []);
      expect(r.ok, true);
      expect(A.unsavedCount, 0);
      expect((await lg().load()).samples.map((s) => s.key).toSet(), {a.key, b.key});
      expect((await lg().load()).samples.length, 2);
    });

    test('observe (hook autoscan): dibatasi maxNew per panggilan, melewati kejadian yang sudah tercatat, konvergen ke himpunan penuh; panggilan ulang tidak menambah', () async {
      var done = 0;
      for (var seed = 1; seed <= 60 && done == 0; seed++) {
        final d = walk(400, seed: seed, vol: 1.2);
        final sm = analyzeSmc(d);
        if (sm == null) continue;
        final full = LiqLog('${tmp.path}/full$seed');
        await full.observe('XAUUSD', '5m', d, sm);
        final want = {for (final s in (await full.load()).samples) s.key};
        if (want.length < 3) continue;
        done++;
        final step = LiqLog('${tmp.path}/step$seed');
        var prev = 0;
        for (var i = 0; i < 40; i++) {
          final w = await step.observe('XAUUSD', '5m', d, sm, maxNew: 1);
          expect(w.ok, true);
          expect(w.added, lessThanOrEqualTo(1));
          final n = (await step.load()).samples.length;
          expect(n, greaterThanOrEqualTo(prev));
          prev = n;
        }
        expect({for (final s in (await step.load()).samples) s.key}, want);
        final again = await step.observe('XAUUSD', '5m', d, sm);
        expect(again.added, 0);
      }
      expect(done, 1);
    });

    test('diagnostik: teks status pencatatan membedakan tersimpan / tanpa sampel baru / lock / akses penyimpanan / antrean; ✓ hanya bila benar-benar di disk', () async {
      const ok1 = LiqWrite(true, 2, 1, 0, 0, null, 'ok');
      const ok0 = LiqWrite(true, 0, 0, 0, 0, null, 'ok');
      const lock = LiqWrite(false, 0, 0, 0, 0, 'lock', 'ok');
      const io = LiqWrite(false, 0, 0, 0, 0, 'io', 'ok');
      final s1 = liqDiagText('manual', '10:05', w: ok1, disk: 14, queue: 0);
      expect(s1, contains('✓ tersimpan +2 ~1'));
      expect(s1, contains('disk 14'));
      expect(s1, contains('LOG[manual]'));
      expect(liqDiagText('alarm', '10:05', w: ok0, disk: 14), contains('tak ada sampel baru'));
      expect(liqDiagText('alarm', '10:05', w: ok0, disk: 14), isNot(contains('✓')));
      final l = liqDiagText('alarm', '10:05', w: lock, disk: 14, queue: 2);
      expect(l, contains('GAGAL LOCK'));
      expect(l, contains('antre 2'));
      expect(l, contains('belum di disk'));
      expect(l, isNot(contains('✓')));
      final i = liqDiagText('monitor', '10:05', w: io, disk: 3, queue: 1, detail: 'FileSystemException: x');
      expect(i, contains('GAGAL AKSES PENYIMPANAN [FileSystemException: x]'));
      expect(i, isNot(contains('✓')));
      final e = liqDiagText('alarm', '10:05', err: 'path MissingPluginException: no impl', queue: 0);
      expect(e, contains('ERR path MissingPluginException'));
      expect(e, isNot(contains('✓')));
      expect(liqDiagText('alarm', '10:05', skip: 'dilewati (IDX 1d/1wk)'), contains('dilewati'));
      expect(liqErrShort('x' * 500).length, 90);
    });

    test('diagnostik nyata: kegagalan I/O mengisi lastError; antrean dan disk terpisah (disk = berkas, antre = memori)', () async {
      final A = LiqLog(tmp.path, onStage: (s) async {
        if (s == 'check') throw StateError('disk penuh');
      });
      final w = await A.upsert([mk(100)]);
      expect(w.ok, false);
      expect(A.lastError, contains('StateError'));
      expect(A.lastError, contains('disk penuh'));
      expect(A.unsavedCount, 1);
      expect((await A.load()).samples.length, 0); // disk 0, antre 1
      final txt = liqDiagText('alarm', '10:00', w: w, disk: (await A.load()).samples.length, queue: A.unsavedCount, detail: A.lastError);
      expect(txt, contains('disk 0'));
      expect(txt, contains('antre 1'));
      expect(txt, isNot(contains('✓')));
      // pulih: sukses -> lastError dibersihkan, antre 0, disk 1
      final B = LiqLog(tmp.path);
      final w2 = await B.upsert([mk(100)]);
      expect(w2.ok, true);
      expect(B.lastError, isNull);
      final t2 = liqDiagText('manual', '10:01', w: w2, disk: (await B.load()).samples.length, queue: B.unsavedCount);
      expect(t2, contains('✓ tersimpan +1'));
      expect(t2, contains('disk 1'));
      expect(t2, contains('antre 0'));
    });

    test('observe: sampel dari Smc.liqEvents disimpan sekali dan digabung pada pemanggilan berikutnya', () async {
      var got = 0;
      for (var seed = 1; seed <= 40 && got == 0; seed++) {
        final d = walk(400, seed: seed, vol: 1.2);
        final sm = analyzeSmc(d);
        if (sm == null || sm.liqEvents.isEmpty) continue;
        got++;
        final dir = Directory('${tmp.path}/o$seed');
        final lgx = LiqLog(dir.path);
        final w1 = await lgx.observe('XAUUSD', '5m', d, sm);
        final n1 = (await lgx.load()).samples.length;
        final w2 = await lgx.observe('XAUUSD', '5m', d, sm);
        expect(w1.ok && w2.ok, true);
        expect(w2.added, 0);
        expect((await lgx.load()).samples.length, n1);
        expect({for (final s in (await lgx.load()).samples) s.key}.length, n1);
      }
      expect(got, 1);
    });
  });

  group('Phase 0 – confluence (mode bayangan)', () {
    final t0 = DateTime.utc(2026, 1, 1);
    List<Candle> bars(int n, {DateTime? start}) {
      final s = start ?? t0;
      return [for (var i = 0; i < n; i++) Candle(s.add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100, 100)];
    }

    void put(List<Candle> d, int i, {double? o, double? h, double? l, double? c}) =>
        d[i] = Candle(d[i].t, o ?? d[i].o, h ?? d[i].h, l ?? d[i].l, c ?? d[i].c, d[i].v);

    // candle dengan close konstan 100 dan range r[i]: TR = r[i], ATR = rata-rata r
    List<Candle> volData(List<double> r) =>
        [for (var i = 0; i < r.length; i++) Candle(t0.add(Duration(minutes: 5 * i)), 100, 100 + r[i] / 2, 100 - r[i] / 2, 100, 100)];

    SmcBreak brk(int to, {required bool bull, bool mss = false, bool fvg = false, int? confAt}) {
      final b = SmcBreak(to - 5, to, 100, bull, true, prevTrend: 1);
      if (mss) {
        b.dirOk = true;
        b.dispBodyAtr = true;
        b.dispRatio = true;
        b.confirmedAt = confAt ?? to;
      }
      if (fvg) {
        b.dispFvg = true;
        b.confirmedAt = confAt ?? to + 1;
      }
      return b;
    }

    // data datar + swing high [lvl] di idx 10
    List<Candle> base(int n, {double lvl = 101.0}) {
      final d = bars(n);
      put(d, 10, h: lvl);
      return d;
    }

    List<LiqEvent> evs(List<Candle> d, {bool high = true, int piv = 10}) =>
        buildLiqEvents(d, 3, high ? [piv] : const [], high ? const [] : [piv], const [], const []);

    String sig(ShadowView v) =>
        '${v.asOf}|${v.vol.regime}|${v.vol.pct}|${v.pd.pdStruct}|${v.pd.pd100}|${v.map.pools.map((p) => '${p.id}:${p.level}:${p.status}:${p.sweptIdx}:${p.scope}:${p.distAtr}').join(',')}|'
        '${v.signals.map((s) => '${s.id}:${s.grade}:${s.dispIdx}:${s.breakIdx}:${s.primary}').join(',')}|'
        '${v.cases.map((c) => '${c.id}:${c.bull}:${c.stage}:${c.rejection}:${c.contested}:${c.invalidated}:${c.rr}').join(',')}';

    List<LiqCase> cases(List<Candle> d, List<SweepSignal> s, List<LiqEvent> e, List<SmcZone> z, {List<LiqPool> pools = const []}) =>
        buildCases(d, pools, s, e, z);

    LiqCase one(List<LiqCase> c) => c.singleWhere((x) => x.eventId != null);

    // ---------- 1. regime volatilitas ----------
    test('ATR percentile: unknown bila riwayat kurang; normal/high/extreme/low; konstan = normal; deterministik dan tidak bergantung candle sesudahnya', () {
      expect(volRegimeAt(volData([for (var i = 0; i < 100; i++) 1.0])).regime, VolRegime.unknown);
      expect(volRegimeAt(volData([for (var i = 0; i < 400; i++) 1.0])).regime, VolRegime.normal); // semua sama: peringkat 50%
      final saw = volData([for (var i = 0; i < 500; i++) 1 + (i % 100) / 100]);
      expect(volRegimeAt(saw, 350).regime, VolRegime.normal);
      expect(volRegimeAt(saw, 384).regime, VolRegime.high);
      expect(volRegimeAt(saw, 399).regime, VolRegime.extreme);
      final low = volData([for (var i = 0; i < 330; i++) i < 300 ? 1.0 : 0.4]);
      expect(volRegimeAt(low).regime, VolRegime.low);
      final spike = volData([for (var i = 0; i < 314; i++) i < 300 ? 1.0 : 3.0]);
      final sp = volRegimeAt(spike);
      expect(sp.regime, VolRegime.extreme);
      expect(sp.pct, 1.0);
      // sama input -> sama output; candle sesudah idx tidak berpengaruh
      expect(volRegimeAt(saw, 384).pct, volRegimeAt(saw, 384).pct);
      expect(volRegimeAt(saw, 384).pct, volRegimeAt(saw.sublist(0, 385)).pct);
      final mut = [...saw.sublist(0, 385), for (var i = 385; i < 500; i++) Candle(saw[i].t, 100, 900, 1, 50, 1)];
      expect(volRegimeAt(mut, 384).pct, volRegimeAt(saw, 384).pct);
      // data tidak valid: indeks di luar rentang
      expect(volRegimeAt(saw, 9999).regime, VolRegime.unknown);
      expect(volRegimeAt(<Candle>[]).regime, VolRegime.unknown);
    });

    // ---------- 2-3. dealing range struktural dan premium/discount ----------
    List<Candle> zig(int n) {
      double p(int i) => i <= 20 ? 100 - i * 0.5 : (i <= 60 ? 90 + (i - 20) * 0.5 : (i <= 100 ? 110 - (i - 60) * 0.25 : 100 - (i - 100) * 0.2));
      return [for (var i = 0; i < n; i++) Candle(t0.add(Duration(minutes: 5 * i)), p(i), p(i) + 0.1, p(i) - 0.1, p(i), 100)];
    }

    test('dealing range struktural: hanya swing TERKONFIRMASI; equilibrium; premium dan discount; pembanding range 100 candle', () {
      final d = zig(141);
      expect(structuralRange(d, 65), isNull); // high idx 60 baru sah di idx 70
      final r = structuralRange(d, 70)!;
      expect(r.hiIdx, 60);
      expect(r.loIdx, 20);
      expect(r.confirmedAt, 70);
      expect(r.hi, closeTo(110.1, 1e-9));
      expect(r.lo, closeTo(89.9, 1e-9));
      expect(r.eq, closeTo(100.0, 1e-9));
      final mid = comparePd(d, 100); // close 100 = equilibrium
      expect(mid.zoneStruct, PdZone.equilibrium);
      final prem = comparePd(d, 85); // close 103.75
      expect(prem.zoneStruct, PdZone.premium);
      expect(prem.pdStruct!, greaterThan(55));
      final dis = comparePd(d, 140); // close 92: discount; pivot low baru belum terkonfirmasi, range tetap
      expect(dis.zoneStruct, PdZone.discount);
      expect(dis.zone100, PdZone.discount);
      expect(dis.agree, true);
      expect(dis.range!.lo, closeTo(89.9, 1e-9));
      // harga di luar dealing range
      final out = [...zig(101), Candle(t0.add(const Duration(minutes: 505)), 100, 112, 99, 111, 100)];
      expect(comparePd(out, 101).zoneStruct, PdZone.outside);
      // konfirmasi struktur tidak berubah oleh candle sesudahnya
      final mutd = [...d.sublist(0, 101), for (var i = 101; i < 141; i++) Candle(d[i].t, 500, 900, 1, 700, 1)];
      expect(structuralRange(mutd, 100)!.eq, structuralRange(d, 100)!.eq);
      expect(comparePd(<Candle>[]).zoneStruct, PdZone.unknown);
    });

    // ---------- 4-5. EQH/EQL, BSL/SSL ----------
    test('pool EQH/EQL: BSL di atas dan SSL di bawah; band klaster; jarak ATR; tersapu terdeteksi; klaster belum sah atau terlalu tua dilewati', () {
      final d = bars(80);
      put(d, 10, h: 101.0);
      put(d, 20, h: 101.0);
      put(d, 12, l: 99.0);
      put(d, 22, l: 99.0);
      final eh = EqLevel(true, 101.0, [10, 20], 0.15, 3)..anchorT = d[10].t;
      final el = EqLevel(false, 99.0, [12, 22], 0.15, 3)..anchorT = d[12].t;
      final pools = buildPools(d, eqLevels: [eh, el], iv: '5m');
      final h = pools.singleWhere((p) => p.kind == 'EQH');
      final l = pools.singleWhere((p) => p.kind == 'EQL');
      expect(h.side, PoolSide.bsl);
      expect(l.side, PoolSide.ssl);
      expect(h.active && l.active, true);
      expect(h.lo, closeTo(100.85, 1e-9));
      expect(h.hi, 101.0);
      expect(l.lo, 99.0);
      expect(h.distAtr, greaterThan(0));
      expect(l.distAtr, lessThan(0));
      expect(h.iv, '5m');
      expect(h.knownIdx, 23);
      final m = mapLiquidity(d, pools, const []);
      expect(m.above.any((p) => p.id == h.id), true);
      expect(m.below.any((p) => p.id == l.id), true);
      expect(m.above.every((p) => p.distAtr > 0), true);
      expect(m.below.every((p) => p.distAtr < 0), true);
      // asOf sebelum klaster sah (idx 23): tidak ada pool EQ
      expect(buildPools(d, eqLevels: [eh], asOf: 22).where((p) => p.kind == 'EQH'), isEmpty);
      // tersapu
      final d2 = [...d]..[50] = Candle(d[50].t, 100, 101.3, 99.9, 100, 100);
      final ph = buildPools(d2, eqLevels: [eh]).singleWhere((p) => p.kind == 'EQH');
      expect(ph.status, PoolStatus.swept);
      expect(ph.sweptIdx, 50);
      expect(mapLiquidity(d2, [ph], const []).above, isEmpty);
      // sweptIdx tidak melihat masa depan: asOf=40 -> masih aktif
      expect(buildPools(d2, eqLevels: [eh], asOf: 40).singleWhere((p) => p.kind == 'EQH').active, true);
      // terlalu tua
      final old = bars(400);
      put(old, 10, h: 101.0);
      put(old, 20, h: 101.0);
      expect(buildPools(old, eqLevels: [EqLevel(true, 101.0, [10, 20], 0.15, 3)..anchorT = old[10].t]).where((p) => p.kind == 'EQH'), isEmpty);
    });

    // ---------- 6. PDH / PDL dan sesi sebelumnya ----------
    test('PDH/PDL dan high/low sesi sebelumnya: nilai, waktu sah, tersapu; hari/sesi parsial di awal data dilewati', () {
      final d = bars(700); // mulai 00:00 UTC; 288 candle per hari
      put(d, 100, h: 105.0); // hari 1, sesi london (07:00-13:00 = idx 84..155)
      put(d, 150, l: 95.0);
      put(d, 200, h: 103.0); // hari 1, sesi NY (13:00-21:00 = idx 156..251)
      final p = buildPools(d, asOf: 300); // hari 2 pukul 01:00 (sesi Asia berjalan)
      final pdh = p.singleWhere((x) => x.kind == 'PDH');
      final pdl = p.singleWhere((x) => x.kind == 'PDL');
      expect(pdh.level, 105.0);
      expect(pdl.level, 95.0);
      expect(pdh.knownIdx, 288);
      expect(pdh.active && pdl.active, true);
      final psh = p.singleWhere((x) => x.kind == 'PSH');
      expect(psh.id.startsWith('PSH:ny@'), true); // sesi lengkap terakhir = NY hari 1
      expect(psh.level, 103.0);
      expect(psh.knownIdx, 252);
      // asOf di sesi london hari 1 (idx 120): sebelumnya = Asia hari 1; belum ada PDH (tidak ada hari sebelumnya)
      final p2 = buildPools(d, asOf: 120);
      expect(p2.where((x) => x.kind == 'PDH'), isEmpty);
      expect(p2.singleWhere((x) => x.kind == 'PSH').id.startsWith('PSH:asia@'), true);
      // tersapu hari 2
      final d2 = [...d]..[320] = Candle(d[320].t, 100, 106.0, 99, 100, 100);
      final q = buildPools(d2, asOf: 330);
      expect(q.singleWhere((x) => x.kind == 'PDH').status, PoolStatus.swept);
      expect(q.singleWhere((x) => x.kind == 'PDH').sweptIdx, 320);
      expect(buildPools(d2, asOf: 310).singleWhere((x) => x.kind == 'PDH').active, true); // tanpa melihat idx 320
      // data dimulai di tengah hari: hari/sesi parsial tidak dipakai
      final part = bars(700, start: DateTime.utc(2026, 1, 1, 3));
      final pp = buildPools(part, asOf: 330);
      expect(pp.where((x) => x.kind == 'PDH' || x.kind == 'PDL'), isEmpty);
      expect(pp.where((x) => x.kind == 'PSH' && x.id.startsWith('PSH:asia')), isEmpty);
    });

    // ---------- swing pool ----------
    test('swing high/low belum disapu menjadi pool aktif; yang sudah disapu tidak; scope internal/eksternal terhadap dealing range', () {
      final d = zig(101);
      final p = buildPools(d);
      final swh = p.where((x) => x.kind == 'SWH' && x.id.startsWith('SW10H')).single;
      final swl = p.where((x) => x.kind == 'SWL' && x.id.startsWith('SW10L')).single;
      expect(swh.level, closeTo(110.1, 1e-9));
      expect(swh.side, PoolSide.bsl);
      expect(swh.scope, PoolScope.external); // tepat di ujung dealing range
      expect(swl.scope, PoolScope.external);
      expect(swh.knownIdx, 70);
      final f = base(80);
      put(f, 50, h: 101.2); // menyapu high idx 10
      expect(buildPools(f).where((x) => x.kind == 'SWH' && (x.level - 101.0).abs() < 1e-9), isEmpty);
      expect(buildPools(f, asOf: 40).where((x) => x.kind == 'SWH' && (x.level - 101.0).abs() < 1e-9).length, 1);
    });

    // ---------- 7. sweep vs breakout ----------
    test('sweep (close kembali) dibedakan dari breakout (close bertahan di luar): breakout masuk peta, bukan skenario reversal', () {
      final s = base(120);
      put(s, 100, h: 101.4, c: 100.2);
      final se = evs(s.sublist(0, 108));
      expect(se.single.kind, LiqKind.fast);
      expect(_ss(s.sublist(0, 108), se).length, 1);
      final b = base(120);
      for (var i = 100; i < 108; i++) {
        put(b, i, o: 101.5, h: 101.8, l: 101.2, c: 101.6);
      }
      final be = evs(b.sublist(0, 108));
      expect(be.single.kind, LiqKind.breakout);
      expect(_ss(b.sublist(0, 108), be), isEmpty);
      final m = mapLiquidity(b.sublist(0, 108), const [], be);
      expect(m.breakouts.length, 1);
      expect(buildCases(b.sublist(0, 108), const [], _ss(b.sublist(0, 108), be), be, const []).where((c) => c.eventId != null), isEmpty);
    });

    // ---------- 8-12. tahap skenario ----------
    test('sweep tanpa displacement dan tanpa CHoCH/MSS: berhenti di REJECTED (wick) atau SWEPT; tidak pernah confirmed', () {
      final s = base(160);
      put(s, 100, h: 101.4, c: 100.2); // wick atas 63% range: penolakan
      for (final n in [104, 130, 150]) {
        final d = s.sublist(0, n);
        final e = evs(d);
        final c = one(cases(d, _ss(d, e), e, const []));
        expect(c.bull, false);
        expect(c.stage, LiqStage.rejected, reason: 'n=$n');
        expect(c.rejection, true);
        expect(c.grade == SweepGrade.pending || c.grade == SweepGrade.none, true);
      }
      expect(_ss(s.sublist(0, 104), evs(s.sublist(0, 104))).single.grade, SweepGrade.pending);
      expect(_ss(s.sublist(0, 130), evs(s.sublist(0, 130))).single.grade, SweepGrade.none);
      // tanpa penolakan (close kembali dekat high, bukan wick panjang): hanya SWEPT
      final w = base(160);
      put(w, 100, o: 100.3, h: 101.05, l: 100.2, c: 100.98); // wick atas kecil, close naik: bukan penolakan
      final dw = w.sublist(0, 110);
      final ew = evs(dw);
      expect(one(cases(dw, _ss(dw, ew), ew, const [])).stage, LiqStage.swept);
    });

    test('sweep dengan displacement tetapi tanpa CHoCH/MSS: DISPLACEMENT, belum CONFIRMED', () {
      final s = base(160);
      put(s, 100, h: 101.4, c: 100.2);
      put(s, 101, o: 100.3, h: 100.4, l: 98.2, c: 98.3); // body 2.0, range 2.2
      final d = s.sublist(0, 104);
      final e = evs(d);
      final sg = _ss(d, e).single;
      expect(sg.grade, SweepGrade.displacementOnly);
      expect(sg.dispIdx, 101);
      final c = one(cases(d, [sg], e, const []));
      expect(c.stage, LiqStage.displacement);
      expect(c.stage.index, lessThan(LiqStage.confirmed.index));
    });

    test('sweep + CHoCH bearish = CONFIRMED (CHoCH) atau MSS; konfirmasi struktur setelah sweep; break berlawanan arah tidak dihitung', () {
      final s = base(160);
      put(s, 100, h: 101.4, c: 100.2);
      final d = s.sublist(0, 108);
      final e = evs(d);
      final choch = classifySweeps(d, e, [brk(103, bull: false)]);
      expect(choch.single.grade, SweepGrade.choch);
      expect(one(cases(d, choch, e, const [])).stage, LiqStage.confirmed);
      final mss = classifySweeps(d, e, [brk(103, bull: false, mss: true)]);
      expect(mss.single.grade, SweepGrade.mss);
      expect(one(cases(d, mss, e, const [])).stage, LiqStage.confirmed);
      final wrong = classifySweeps(d, e, [brk(103, bull: true)]); // CHoCH bullish tidak mengonfirmasi sweep high
      expect(wrong.single.grade, isNot(SweepGrade.choch));
      expect(wrong.single.grade, isNot(SweepGrade.mss));
      // break sebelum candle konfirmasi sweep tidak dihitung
      expect(classifySweeps(d, e, [brk(98, bull: false)]).single.grade, isNot(SweepGrade.choch));
    });

    test('ENTRY SETUP: konfirmasi + retracement ke OB valid + invalidasi + RR; gugur bila close melewati ekstrem; tanpa target/retracement tidak naik', () {
      final s = base(160);
      put(s, 100, h: 101.4, c: 100.2);
      put(s, 108, h: 100.9, l: 99.9, c: 100.0); // retracement ke zona OB bearish [100.6, 101.2]
      final d = s.sublist(0, 112);
      final e = evs(d);
      final sg = classifySweeps(d, e, [brk(103, bull: false)]);
      final zone = SmcZone(101, 103, 100.6, 101.2, false, 'OB');
      final tg = LiqPool('T', 'SWL', '5m', PoolSide.ssl, 98.0, null, null, 50, PoolStatus.active, null, PoolScope.unknown, -2);
      final c = one(cases(d, sg, e, [zone], pools: [tg]));
      expect(c.stage, LiqStage.entrySetup);
      expect(c.entry, 100.6);
      expect(c.sl, closeTo(101.4, 1e-9));
      expect(c.target, 98.0);
      expect(c.rr, closeTo((100.6 - 98.0) / (101.4 - 100.6), 1e-9));
      expect(c.zone, same(zone));
      // tanpa target likuiditas: RR tak bisa dihitung -> tetap CONFIRMED
      expect(one(cases(d, sg, e, [zone])).stage, LiqStage.confirmed);
      // tanpa retracement: candle 108 tidak menyentuh zona
      final nr = base(160);
      put(nr, 100, h: 101.4, c: 100.2);
      final dn = nr.sublist(0, 112);
      final en = evs(dn);
      expect(one(cases(dn, classifySweeps(dn, en, [brk(103, bull: false)]), en, [zone], pools: [tg])).stage, LiqStage.confirmed);
      // zona IFVG tidak dipakai sebagai entry (hanya OB/FVG)
      final ifv = SmcZone(101, 103, 100.6, 101.2, false, 'IFVG');
      expect(one(cases(d, sg, e, [ifv], pools: [tg])).stage, LiqStage.confirmed);
      // zona bullish tidak cocok untuk skenario turun
      final wrongZ = SmcZone(101, 103, 100.6, 101.2, true, 'OB');
      expect(one(cases(d, sg, e, [wrongZ], pools: [tg])).stage, LiqStage.confirmed);
      // gugur: close di atas ekstrem sweep
      final iv = [...s]..[109] = Candle(s[109].t, 100.0, 101.8, 100.0, 101.6, 100);
      final di = iv.sublist(0, 112);
      final ei = evs(di);
      final ci = one(cases(di, classifySweeps(di, ei, [brk(103, bull: false)]), ei, [zone], pools: [tg]));
      expect(ci.invalidated, true);
      expect(ci.stage, LiqStage.swept);
      expect(ci.stage, isNot(LiqStage.entrySetup));
    });

    test('momentum berlawanan masih dominan (impuls searah level lebih kuat dari reversal): tidak naik ke ENTRY SETUP', () {
      final s = base(160);
      put(s, 100, h: 101.4, c: 100.2);
      put(s, 102, o: 98.9, h: 101.3, l: 98.8, c: 101.2); // impuls naik kuat, tetap di bawah ekstrem sweep
      put(s, 108, h: 100.9, l: 99.9, c: 100.0);
      final d = s.sublist(0, 112);
      final e = evs(d);
      final sg = classifySweeps(d, e, [brk(103, bull: false)]);
      final zone = SmcZone(101, 103, 100.6, 101.2, false, 'OB');
      final tg = LiqPool('T', 'SWL', '5m', PoolSide.ssl, 98.0, null, null, 50, PoolStatus.active, null, PoolScope.unknown, -2);
      final c = one(cases(d, sg, e, [zone], pools: [tg]));
      expect(c.contested, true);
      expect(c.stage, LiqStage.confirmed);
      expect(c.stage, isNot(LiqStage.entrySetup));
    });

    test('pool aktif: IDENTIFIED bila jauh, APPROACHING bila dalam batas ATR; pool tersapu tidak menjadi skenario pool', () {
      final d = base(80);
      final pools = buildPools(d);
      final swh = pools.firstWhere((p) => p.kind == 'SWH');
      final far = base(80, lvl: 110.0);
      final pf = buildPools(far);
      final cf = buildCases(far, pf, const [], const [], const []);
      expect(cf.firstWhere((c) => c.poolId == pf.firstWhere((p) => p.kind == 'SWH').id).stage, LiqStage.identified);
      final cn = buildCases(d, pools, const [], const [], const []);
      expect(cn.firstWhere((c) => c.poolId == swh.id).stage, LiqStage.approaching); // 101.0 vs close 100: 1 ATR
      expect(cn.firstWhere((c) => c.poolId == swh.id).bull, false);
    });

    // ---------- 15. kasus XAUUSD 11 Desember ----------
    test('XAUUSD 11 Des (konseptual): sentuhan zona IFVG dengan momentum bullish kuat BUKAN konfirmasi SELL; wick sweep tanpa displacement/MSS bearish tidak confirmed; kelanjutan naik menggugurkan', () {
      // harga naik bertahap menuju pool BSL 103,0 (PDH/swing) dan masuk zona IFVG bearish [102,0-102,6]; RSI/MACD tidak dimodelkan: hanya struktur harga
      final d = base(130, lvl: 103.0);
      for (var i = 100; i < 115; i++) {
        final c = 100 + (i - 99) * 0.17;
        put(d, i, o: c - 0.17, h: c + 0.3, l: c - 0.3, c: c);
      }
      final ifvg = SmcZone(60, 62, 102.0, 102.6, false, 'IFVG');
      // langkah 1: harga hanya menyentuh zona IFVG
      final d1 = d.sublist(0, 115);
      final e1 = evs(d1);
      expect(e1, isEmpty);
      final c1 = buildCases(d1, buildPools(d1), classifySweeps(d1, e1, const []), e1, [ifvg]);
      expect(c1.where((c) => !c.bull && c.stage.index >= LiqStage.confirmed.index), isEmpty);
      expect(c1.where((c) => !c.bull && c.stage == LiqStage.approaching).length, greaterThanOrEqualTo(1));
      expect(c1.where((c) => c.stage == LiqStage.entrySetup), isEmpty);
      // langkah 2: wick menyapu 103,0 lalu close kembali, tanpa displacement turun dan tanpa CHoCH bearish
      put(d, 115, o: 102.4, h: 103.4, l: 102.3, c: 102.7);
      final d2 = d.sublist(0, 117);
      final e2 = evs(d2);
      expect(e2.single.kind, LiqKind.fast);
      final c2 = one(buildCases(d2, buildPools(d2), classifySweeps(d2, e2, const []), e2, [ifvg]));
      expect(c2.bull, false);
      expect(c2.stage.index, lessThanOrEqualTo(LiqStage.rejected.index));
      expect(c2.stage.index, lessThan(LiqStage.confirmed.index));
      // langkah 3: momentum bullish berlanjut dan close di atas ekstrem sweep -> skenario SELL gugur
      put(d, 117, o: 102.7, h: 104.3, l: 102.6, c: 104.2);
      final d3 = d.sublist(0, 119);
      final e3 = evs(d3);
      final c3 = one(buildCases(d3, buildPools(d3), classifySweeps(d3, e3, const []), e3, [ifvg]));
      expect(c3.invalidated, true);
      expect(c3.stage, LiqStage.swept);
      // langkah 4: tidak pernah ada ENTRY SETUP pada urutan ini, bahkan dengan zona IFVG yang disentuh
      for (final n in [115, 117, 119]) {
        final dd = d.sublist(0, n);
        final ee = evs(dd);
        final cc = buildCases(dd, buildPools(dd), classifySweeps(dd, ee, const []), ee, [ifvg]);
        expect(cc.where((c) => c.stage == LiqStage.entrySetup), isEmpty, reason: 'n=$n');
      }
    });

    // ---------- candle belum selesai, look-ahead, determinisme ----------
    test('candle belum selesai: closedFor membuang candle berjalan; shadowAnalyze tidak memakai candle itu', () {
      final now = DateTime.utc(2026, 3, 3, 10, 0);
      final d = bars(5);
      final a = [...d.sublist(0, 4), Candle(now.subtract(const Duration(minutes: 2)), 100, 101, 99, 100, 1)];
      final b = [...d.sublist(0, 4), Candle(now.subtract(const Duration(minutes: 6)), 100, 101, 99, 100, 1)];
      expect(closedFor(a, '5m', now).length, 4);
      expect(closedFor(b, '5m', now).length, 5);
      final w = walk(300, seed: 5, vol: 1.1);
      final sm = analyzeSmc(w)!;
      final nowW = w.last.t.add(const Duration(minutes: 3)); // candle terakhir (15m) belum selesai
      final v1 = shadowAnalyze(w, sm, iv: '15m', now: nowW);
      expect(v1.droppedForming, true);
      expect(v1.asOf, 298);
      final w2 = [...w.sublist(0, 299), Candle(w.last.t, 1, 99999, 0.5, 5000, 1)]; // candle berjalan berubah liar
      expect(sig(shadowAnalyze(w2, sm, iv: '15m', now: nowW)), sig(v1)); // hasil tidak bergantung candle berjalan
      final v2 = shadowAnalyze(w, sm, iv: '15m', now: w.last.t.add(const Duration(minutes: 20)));
      expect(v2.droppedForming, false);
      expect(v2.asOf, 299);
    });

    test('tanpa look-ahead: hasil pada asOf sama walau candle sesudahnya diganti; deterministik untuk input sama', () {
      var checked = 0;
      for (var seed = 1; seed <= 6; seed++) {
        final d0 = walk(320, seed: seed, vol: 1.2);
        final sm = analyzeSmc(d0);
        if (sm == null) continue;
        final junk = walk(120, seed: 90 + seed, start: 5000, vol: 8);
        final d1 = [...d0, ...junk];
        final at = d0.length - 1;
        List<LiqPool> pools(List<Candle> x) => buildPools(x, eqLevels: sm.eqLevels, iv: '15m', asOf: at);
        final p0 = pools(d0), p1 = pools(d1);
        String ps(List<LiqPool> l) => l.map((p) => '${p.id}:${p.level}:${p.status}:${p.sweptIdx}:${p.scope}:${p.distAtr}').join(',');
        expect(ps(p1), ps(p0));
        expect(ps(pools(d0)), ps(p0)); // deterministik
        final s0 = classifySweeps(d0, sm.liqEvents, sm.allBreaks, asOf: at);
        final s1 = classifySweeps(d1, sm.liqEvents, sm.allBreaks, asOf: at);
        String ss(List<SweepSignal> l) => l.map((s) => '${s.id}:${s.grade}:${s.dispIdx}:${s.breakIdx}:${s.primary}:${s.dispBodyAtr}').join(',');
        expect(ss(s1), ss(s0));
        final c0 = buildCases(d0, p0, s0, sm.liqEvents, [...sm.obs, ...sm.fvgs], asOf: at);
        final c1 = buildCases(d1, p1, s1, sm.liqEvents, [...sm.obs, ...sm.fvgs], asOf: at);
        String cs(List<LiqCase> l) => l.map((c) => '${c.id}:${c.stage}:${c.rejection}:${c.contested}:${c.invalidated}:${c.rr}').join(',');
        expect(cs(c1), cs(c0));
        expect(volRegimeAt(d1, at).pct, volRegimeAt(d0, at).pct);
        expect(comparePd(d1, at).pdStruct, comparePd(d0, at).pdStruct);
        checked++;
      }
      expect(checked, greaterThan(0));
    });

    test('sinyal sweep: dua sweep berbagi satu CHoCH hanya menghasilkan satu sinyal primer; yang lain ditandai non-primer', () {
      final d = base(160);
      put(d, 10, h: 102.0);
      put(d, 20, h: 101.0);
      put(d, 100, h: 101.4, c: 100.2); // sweep level 101 (idx 20)
      put(d, 104, h: 102.3, c: 101.2); // sweep level 102 (idx 10)
      final dd = d.sublist(0, 112);
      final e = buildLiqEvents(dd, 3, [10, 20], const [], const [], const []);
      expect(e.length, 2);
      final s = classifySweeps(dd, e, [brk(106, bull: false)]);
      expect(s.length, 2);
      expect(s.every((x) => x.grade == SweepGrade.choch), true);
      expect(s.where((x) => x.primary).length, 1);
      expect(s.where((x) => !x.primary).single.sharedWith, s.singleWhere((x) => x.primary).id);
      expect(countIndependent(s)[SweepGrade.choch], 1);
    });

    test('shadow vs mesin existing: ringkasan pada data acak; tidak ada exception; invarian ENTRY SETUP; hasil tidak mengubah sm.setup', () {
      var n = 0, withSetup = 0, aligned = 0, weak = 0, conflict = 0, noEx = 0, entry = 0, confirmed = 0, swept = 0;
      final sw = Stopwatch();
      for (var seed = 1; seed <= 10; seed++) {
        final full = walk(500, seed: seed, vol: 1 + (seed % 3) * 0.4);
        for (final len in [260, 330, 400, 500]) {
          final d = full.sublist(0, len);
          final sm = analyzeSmc(d);
          if (sm == null) continue;
          final before = sm.setup;
          final bk = before == null ? null : '${before.buy}${before.lo}${before.hi}${before.entry}${before.sl}${before.tp1}';
          sw.start();
          final v = shadowAnalyze(d, sm, iv: '15m');
          sw.stop();
          n++;
          final cmp = compareWithExisting(sm, v);
          expect(sm.setup == null ? null : '${sm.setup!.buy}${sm.setup!.lo}${sm.setup!.hi}${sm.setup!.entry}${sm.setup!.sl}${sm.setup!.tp1}', bk);
          if (before != null) withSetup++;
          switch (cmp.agreement) {
            case ShadowAgreement.aligned:
              aligned++;
              break;
            case ShadowAgreement.weakShadow:
              weak++;
              break;
            case ShadowAgreement.conflict:
              conflict++;
              // Audit conflict (hanya cetak, tidak memengaruhi apa pun): setup existing vs skenario bayangan, lalu 40 candle berikutnya (bila ada di seri penuh).
              {
                final u = sm.setup!;
                final risk = (u.entry - u.sl).abs();
                var res = 'belum putus';
                for (var j = len; j < math.min(full.length, len + 40); j++) {
                  final hitSl = u.buy ? full[j].l <= u.sl : full[j].h >= u.sl;
                  final hitTp = u.buy ? full[j].h >= u.tp1 : full[j].l <= u.tp1;
                  if (hitSl) {
                    res = 'SL tersentuh (candle +${j - len + 1})';
                    break;
                  }
                  if (hitTp) {
                    res = 'TP1 tersentuh (candle +${j - len + 1})';
                    break;
                  }
                }
                // ignore: avoid_print
                print('CONFLICT seed=$seed len=$len existing=${u.buy ? 'BUY' : 'SELL'} ${u.ref} entry=${u.entry} sl=${u.sl} tp1=${u.tp1} rr=${u.rr} inZone=${u.inZone} '
                    'trend=${sm.trend} trendMajor=${sm.trendMajor} harga=${d.last.c} vol=${v.vol.regime.name} pd=${v.pd.zoneStruct.name} '
                    'bullBest=${v.best(true)} bearBest=${v.best(false)} cmp="${cmp.note}" same=${cmp.sameDir} opp=${cmp.oppositeDir} '
                    'bsl=${v.map.nearestAbove?.kind}@${v.map.nearestAbove?.level} ssl=${v.map.nearestBelow?.kind}@${v.map.nearestBelow?.level} '
                    'kasus=[${v.cases.map((c) => '${c.bull ? 'BULL' : 'BEAR'}:${c.stage.name}${c.contested ? '/contested' : ''}${c.invalidated ? '/inv' : ''}').join(',')}] hasil_existing=$res');
              }
              break;
            case ShadowAgreement.noExisting:
              noEx++;
              break;
          }
          for (final c in v.cases) {
            if (c.stage == LiqStage.entrySetup) {
              entry++;
              expect(c.rr, isNotNull);
              expect(c.zone, isNotNull);
              expect(c.invalidated, false);
              expect(c.contested, false);
              expect(c.bull ? c.sl! < c.entry! : c.sl! > c.entry!, true);
            }
            if (c.stage.index >= LiqStage.confirmed.index) confirmed++;
            if (c.stage == LiqStage.swept) swept++;
            if (c.eventId != null) expect(c.stage.index >= LiqStage.swept.index, true);
          }
        }
      }
      // ignore: avoid_print
      print('SHADOW: tampilan=$n setup_existing=$withSetup aligned=$aligned weak=$weak conflict=$conflict tanpa_existing=$noEx '
          'kasus>=confirmed=$confirmed entry_setup=$entry swept=$swept waktu_total_ms=${sw.elapsedMilliseconds} (mesin CI, bukan Android)');
      expect(n, greaterThan(0));
    });

    test('pengukuran waktu fungsi (500 candle, mesin CI): hanya informasi', () {
      final d = walk(600, seed: 3, vol: 1.2);
      final sm = analyzeSmc(d)!;
      final sw = Stopwatch()..start();
      for (var i = 0; i < 50; i++) {
        volRegimeAt(d);
      }
      final tv = sw.elapsedMicroseconds / 50;
      sw.reset();
      for (var i = 0; i < 50; i++) {
        buildPools(d, eqLevels: sm.eqLevels, iv: '15m');
      }
      final tp = sw.elapsedMicroseconds / 50;
      sw.reset();
      for (var i = 0; i < 50; i++) {
        comparePd(d);
      }
      final td = sw.elapsedMicroseconds / 50;
      sw.reset();
      for (var i = 0; i < 20; i++) {
        shadowAnalyze(d, sm, iv: '15m');
      }
      final ts = sw.elapsedMicroseconds / 20;
      sw.reset();
      for (var i = 0; i < 5; i++) {
        analyzeSmc(d);
      }
      final ta = sw.elapsedMicroseconds / 5;
      // ignore: avoid_print
      print('WAKTU(us, mesin CI): volRegime=${tv.round()} pools=${tp.round()} comparePd=${td.round()} shadowAnalyze=${ts.round()} analyzeSmc(pembanding)=${ta.round()}');
      expect(ts, greaterThan(0));
    });
  });
}

int _msOf(DateTime t) => t.toUtc().millisecondsSinceEpoch;

Future<void> _liqIsoEntry(List m) async {
  final sp = m[0] as SendPort;
  try {
    final lg = LiqLog(m[1] as String, lockWait: const Duration(seconds: 30));
    for (final s in (m[2] as List)) {
      final w = await lg.upsert([LiqSample.fromJson(jsonDecode(s as String) as Map<String, dynamic>)!]);
      if (!w.ok) {
        sp.send(false);
        return;
      }
    }
    sp.send(true);
  } catch (_) {
    sp.send(false);
  }
}

List<SweepSignal> _ss(List<Candle> d, List<LiqEvent> e) => classifySweeps(d, e, const []);
