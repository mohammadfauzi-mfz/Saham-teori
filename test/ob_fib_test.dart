import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/keylevel.dart';
import 'package:saham_teori/ob_config.dart';
import 'package:saham_teori/ob_fib.dart';
import 'package:saham_teori/smc.dart';

final _t0 = DateTime.utc(2026, 1, 5);
Candle cd(int i, double o, double h, double l, double c) => Candle(_t0.add(Duration(minutes: 15 * i)), o, h, l, c, 0);

/// n candle dengan rentang 4 (ATR 4); candle [tip] membawa ujung anchor.
List<Candle> series(int n, double mid, {int? tip, double? tipHigh, double? tipLow}) => [
      for (var i = 0; i < n; i++)
        if (i == tip) cd(i, mid, tipHigh ?? mid + 2, tipLow ?? mid - 2, mid) else cd(i, mid, mid + 2, mid - 2, mid)
    ];

void main() {
  tearDown(() {
    ObConfig.fibAllowContinuation = false;
    ObConfig.fibConventionVerified = false;
  });

  test('BUY CB: OB dari CHoCH yang sama = TERKAIT, overlap 0 bila OB di bawah zona Entry', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final plan = FibPlan(true, 'CB', 42, 2651.5, 2683.5);
    final z = SmcZone(41, 42, 2661, 2664, true, 'OB');
    final r = obFibGate(d, plan, z);
    expect(r.result, ObFibResult.related);
    expect([r.g1, r.g2, r.g3, r.g4], [true, true, true, true]);
    expect(r.overlap, 0);
    expect(r.finalAnchor, isTrue); // ujung 6 candle lalu
    expect(r.tipIdx, 49);
  });

  test('SELL CB (cermin): TERKAIT', () {
    final d = series(56, 2690, tip: 49, tipLow: 2676.5);
    final plan = FibPlan(false, 'CB', 42, 2676.5, 2708.5);
    final z = SmcZone(41, 42, 2696, 2699, false, 'OB');
    final r = obFibGate(d, plan, z);
    expect(r.result, ObFibResult.related);
    expect(r.overlap, 0);
    expect(r.finalAnchor, isTrue);
  });

  test('OB BOS pada leg yang sama: TIDAK TERKAIT (G2 gagal), overlap tetap informatif', () {
    final d = series(56, 2680, tip: 53, tipHigh: 2690.5);
    final plan = FibPlan(true, 'CB', 42, 2651.5, 2690.5);
    final z = SmcZone(50, 51, 2679, 2682, true, 'OB');
    final r = obFibGate(d, plan, z);
    expect(r.result, ObFibResult.continuation); // klasifikasi: kelanjutan...
    expect(r.g2, isFalse);
    expect(r.usable, isFalse); // ...tetapi OFF secara default: tidak dipakai
    expect(r.overlap, closeTo(0.765, 0.01));
    ObConfig.fibAllowContinuation = true;
    expect(r.usable, isTrue); // hanya bila saklar dinyalakan
  });

  test('OB yang terbentuk SEBELUM candle break plan dan bukan peristiwa yang sama = TIDAK TERKAIT', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final plan = FibPlan(true, 'CB', 42, 2651.5, 2683.5);
    final z = SmcZone(20, 21, 2661, 2664, true, 'OB'); // dibentuk break lain, lebih awal
    final r = obFibGate(d, plan, z);
    expect(r.result, ObFibResult.notRelated);
    expect(r.g2, isFalse);
  });

  test('arah berbeda = TIDAK TERKAIT (G1)', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final r = obFibGate(d, FibPlan(true, 'CB', 42, 2651.5, 2683.5), SmcZone(41, 42, 2661, 2664, false, 'OB'));
    expect(r.result, ObFibResult.notRelated);
    expect(r.g1, isFalse);
  });

  test('OB di luar rentang plan = TIDAK TERKAIT (G3)', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final r = obFibGate(d, FibPlan(true, 'CB', 42, 2651.5, 2683.5), SmcZone(41, 42, 2600, 2603, true, 'OB'));
    expect(r.result, ObFibResult.notRelated);
    expect(r.g3, isFalse);
  });

  test('OB invalidated = TIDAK TERKAIT (G4)', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final z = SmcZone(41, 42, 2661, 2664, true, 'OB')..status = ZStatus.invalidated;
    final r = obFibGate(d, FibPlan(true, 'CB', 42, 2651.5, 2683.5), z);
    expect(r.result, ObFibResult.notRelated);
    expect(r.g4, isFalse);
  });

  test('tanpa plan = FIBONACCI UNAVAILABLE', () {
    final r = obFibGate(series(56, 2670), null, SmcZone(41, 42, 2661, 2664, true, 'OB'));
    expect(r.result, ObFibResult.unavailable);
    expect(r.noteText.contains('FIBONACCI UNAVAILABLE'), isTrue);
  });

  test('DB: OB = candle dominan terkait; OB lain tidak; ujung baru = PROVISIONAL', () {
    final d = series(40, 2670, tip: 38, tipHigh: 2679.5);
    final plan = FibPlan(true, 'DB', 34, 2662.5, 2679.5);
    final a = obFibGate(d, plan, SmcZone(30, 34, 2662.5, 2671.0, true, 'OB'));
    expect(a.result, ObFibResult.related);
    expect(a.finalAnchor, isFalse); // ujung 1 candle lalu < 3
    final b = obFibGate(d, plan, SmcZone(33, 34, 2667.8, 2668.5, true, 'OB'));
    expect(b.result, ObFibResult.notRelated);
    expect(b.g2, isFalse);
  });

  test('overlap dengan zona Entry dihitung dari tinggi OB', () {
    final d = series(56, 2670, tip: 49, tipHigh: 2683.5);
    final plan = FibPlan(true, 'CB', 42, 2651.5, 2683.5); // Entry 0,236-0,5 = 2667.5-2675.95
    final z = SmcZone(41, 42, 2666, 2670, true, 'OB'); // 2667.5-2670 beririsan = 2.5 dari 4
    expect(obFibGate(d, plan, z).overlap, closeTo(0.625, 0.001));
  });

  test('tidak ada algoritma Fibonacci baru: ob_fib memakai fibPlanOf dan tidak mengubah keylevel', () {
    final src = File('lib/ob_fib.dart').readAsStringSync();
    expect(src.contains('fibPlanOf('), isTrue);
    expect(src.contains('class FibPlan'), isFalse);
    expect(ObConfig.fibConventionVerified, isFalse);
    expect(ObConfig.fibAllowContinuation, isFalse);
  });
}
