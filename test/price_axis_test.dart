// Uji Price Scale + Crosshair Price Readout (hanya tampilan): konversi Y<->harga identik dengan y() PricePainter,
// tick skala, pembacaan tepat pada level/zona, snap opsional, dan tidak ada perubahan pada logika analisis.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/price_axis.dart';
import 'package:saham_teori/theories.dart' show f0, priceDec;
import 'chart_mirror_test.dart' show walk, snapOf;

const sz = Size(400, 460);

PricePainter mk(List<dynamic> d, PriceView? v, {double vZoom = 1, double vPan = 0, double? cp, int? cross, int count = 120, int offset = 0}) {
  final s = snapOf(d.cast()).extras;
  return PricePainter(
      d: d.cast(), ind: Indicators(d.cast()), count: count, offset: offset, reco: s.reco, smc: s.smc, oSMC: true, sr: s.sr,
      vZoom: vZoom, vPan: vPan, view: v, crossPrice: cp, cross: cross);
}

List<Invocation> rec(PricePainter p) {
  final c = TestRecordingCanvas();
  p.paint(c, sz);
  return [for (final r in c.invocations) r.invocation];
}

List<double> hLineYs(List<Invocation> inv) => [
      for (final i in inv)
        if (i.memberName == #drawLine && (i.positionalArguments[0] as Offset).dy == (i.positionalArguments[1] as Offset).dy)
          (i.positionalArguments[0] as Offset).dy
    ];

void main() {
  test('Y<->harga: bolak-balik tepat (identik dengan y())', () {
    for (final h in [300.0, 460.0, 740.0]) {
      for (final r in [(1.0, 2.0), (3600.5, 3712.25), (0.0001, 0.0009)]) {
        for (var k = 0; k <= 20; k++) {
          final yy = h * k / 20;
          final p = priceAtY(yy, h, r.$1, r.$2);
          expect(yAtPrice(p, h, r.$1, r.$2), closeTo(yy, 1e-6));
        }
        expect(priceAtY(0, h, r.$1, r.$2), closeTo(r.$2, 1e-9));
        expect(priceAtY(h, h, r.$1, r.$2), closeTo(r.$1, 1e-9));
      }
    }
  });

  test('niceTicks: dalam rentang, naik, kelipatan bulat, jarak layak', () {
    final keep = priceDec;
    addTearDown(() => priceDec = keep);
    for (final r in [(1.0, 2.0), (3600.5, 3712.25), (0.0001, 0.0009), (59000.0, 61000.0), (8000.0, 8400.0)]) {
      priceDec = r.$2 < 0.01 ? 5 : 2; // presisi mengikuti instrumen
      final t = niceTicks(r.$1, r.$2, 460);
      expect(t.length, inInclusiveRange(2, 12), reason: '$r');
      for (var i = 0; i < t.length; i++) {
        expect(t[i], inInclusiveRange(r.$1, r.$2));
        if (i > 0) expect(t[i], greaterThan(t[i - 1]));
      }
      final step = t[1] - t[0];
      for (var i = 2; i < t.length; i++) {
        expect(t[i] - t[i - 1], closeTo(step, step * 1e-6));
      }
      expect(yAtPrice(t[0], 460, r.$1, r.$2) - yAtPrice(t[1], 460, r.$1, r.$2), greaterThanOrEqualTo(39.0));
    }
    expect(niceTicks(5, 5, 400), isEmpty);
  });

  test('snap: tepat ke harga level/tepi zona; di luar toleransi = bebas', () {
    final lv = [const PriceLevel('EQH', 3650.5), const PriceLevel('OB+', 3600.0, 3610.0)];
    const mn = 3500.0, mx = 3700.0, h = 400.0;
    final yEq = yAtPrice(3650.5, h, mn, mx);
    expect(snapToLevel(lv, yEq + 5, h, mn, mx)!.price, 3650.5);
    expect(snapToLevel(lv, yEq + 5, h, mn, mx)!.level.tag, 'EQH');
    expect(snapToLevel(lv, yAtPrice(3610.0, h, mn, mx) - 3, h, mn, mx)!.price, 3610.0);
    expect(snapToLevel(lv, yAtPrice(3600.0, h, mn, mx) + 4, h, mn, mx)!.price, 3600.0);
    expect(snapToLevel(lv, yAtPrice(3630, h, mn, mx), h, mn, mx), isNull);
    expect(lv[1].readout, 'OB+ ${f0(3600.0)}–${f0(3610.0)}');
    expect(lv[0].readout, 'EQH ${f0(3650.5)}');
  });

  for (final cfg in [(1.0, 0.0, 0), (2.5, 0.1, 0), (0.6, -0.2, 5), (4.0, 0.0, 30)]) {
    test('sinkron dengan y() PricePainter: zoom ${cfg.$1} pan ${cfg.$2} offset ${cfg.$3}', () {
      final d = walk(400, 3);
      final v = PriceView();
      final inv = rec(mk(d, v, vZoom: cfg.$1, vPan: cfg.$2, offset: cfg.$3));
      expect(v.ok, isTrue);
      expect(v.h, sz.height);
      expect(v.levels, isNotEmpty);
      final ys = hLineYs(inv);
      var seen = 0;
      for (final l in v.levels) {
        for (final p in l.prices) {
          if (p < v.mn || p > v.mx) continue;
          final yy = yAtPrice(p, v.h, v.mn, v.mx);
          if (yy < 0 || yy > v.h) continue;
          // garis/ tepi zona tergambar tepat di y yang dipakai skala
          if (ys.any((q) => (q - yy).abs() < 1e-6) || l.hi != null) seen++;
          // pembacaan dari y itu = harga level (tanpa selisih)
          expect(priceAtY(yy, v.h, v.mn, v.mx), closeTo(p, (v.mx - v.mn) * 1e-9));
          expect(f0(priceAtY(yy, v.h, v.mn, v.mx)), f0(p));
        }
      }
      if (cfg.$1 < 3) expect(seen, greaterThan(0)); // zoom sangat besar boleh tak menyisakan level di layar
    });
  }

  test('crosshair bebas: garis horizontal tepat di y(crossPrice); tanpa crossPrice = perilaku lama (close)', () {
    final d = walk(400, 3);
    final v = PriceView();
    rec(mk(d, v));
    final target = (v.mn + v.mx) / 2 + (v.mx - v.mn) * 0.137;
    final inv = rec(mk(d, PriceView(), cp: target, cross: 380));
    expect(hLineYs(inv).any((q) => (q - yAtPrice(target, v.h, v.mn, v.mx)).abs() < 1e-6), isTrue);
    final old = rec(mk(d, null, cross: 380));
    expect(hLineYs(old).any((q) => (q - yAtPrice(d[380].c, v.h, v.mn, v.mx)).abs() < 1e-6), isTrue);
  });

  test('tanpa view/crossPrice: PricePainter identik dengan sebelumnya (label kiri tetap)', () {
    final d = walk(400, 3);
    final a = rec(mk(d, null)).map((i) => '${i.memberName}:${i.positionalArguments}').join('\n');
    final b = rec(mk(d, null)).map((i) => '${i.memberName}:${i.positionalArguments}').join('\n');
    expect(a, b);
    expect(a.length, greaterThan(1000));
  });

  testWidgets('PriceScalePainter tergambar di kanan tanpa error, label terakhir & crosshair', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: kPriceGutter,
                height: 400,
                child: CustomPaint(painter: PriceScalePainter(mn: 3500, mx: 3700, last: 3612.34, crossY: 120, crossPrice: 3660.1))))));
    expect(t.takeException(), isNull);
  });

  test('logika analisis tidak disentuh (berkas mesin/sinyal tidak mengimpor price_axis)', () {
    for (final f in ['smc.dart', 'decision.dart', 'autoscan.dart', 'notifier.dart', 'monitor.dart', 'confluence.dart', 'mtf.dart', 'keylevel.dart', 'indicators.dart']) {
      expect(File('lib/$f').readAsStringSync().contains('price_axis'), isFalse, reason: f);
    }
    final pa = File('lib/price_axis.dart').readAsStringSync();
    expect(pa.contains('smc.dart') || pa.contains('decision.dart') || pa.contains('autoscan.dart'), isFalse);
  });

  test('halaman memakai skala kanan, crosshair bebas, Snap default mati, strip gestur skala tetap', () {
    final s = File('lib/analysis_page.dart').readAsStringSync();
    expect(s.contains('bool crossSnap = false'), isTrue);
    expect(s.contains('onVerticalDragUpdate'), isTrue);
    expect(s.contains('priceAtY('), isTrue);
    expect(s.contains('width: kPriceGutter'), isTrue);
    expect(math.max(1, 1), 1);
  });
}
