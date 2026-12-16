// Uji regresi penempatan label & warna arah HTF Trend Line (rendering saja; geometri garis tidak boleh berubah).
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/htf_trend.dart';
import 'package:saham_teori/htf_trend_paint.dart';
import 'package:saham_teori/indicators.dart';

const sz = Size(400, 460);

List<Candle> series(int n) {
  final r = math.Random(11);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 0.5;
    out.add(Candle(DateTime.utc(2026, 3, 2).add(Duration(hours: i)), o, math.max(o, p) + r.nextDouble() * 0.2, math.min(o, p) - r.nextDouble() * 0.2, p, 5));
  }
  return out;
}

TrendLine line(String tf, bool bull, List<Candle> d, {double bump = 0}) {
  final i1 = d.length - 80, i2 = d.length - 10;
  final p1 = d[i1].c + bump, p2 = d[i2].c + bump;
  final t1 = d[i1].t, t2 = d[i2].t;
  return TrendLine(
      tf: tf,
      dir: bull ? TlDir.bull : TlDir.bear,
      i1: i1,
      i2: i2,
      t1: t1,
      t2: t2,
      p1: p1,
      p2: p2,
      slope: (p2 - p1) / (t2.millisecondsSinceEpoch - t1.millisecondsSinceEpoch),
      confirmedAt: i2 + 3,
      atIndex: d.length - 1,
      touches: 3,
      postTouches: 0,
      wickPens: 0,
      closeBreak: false,
      displacement: false,
      retested: false,
      falseBreak: false,
      brokenAt: null,
      quality: 80,
      status: TlStatus.active);
}

class Out {
  final TestRecordingCanvas c;
  final List<Rect> labels;
  final List<Rect> occ;
  final double Function(int) x;
  final double Function(double) y;
  Out(this.c, this.labels, this.occ, this.x, this.y);
}

Out run(List<Candle> d, List<TrendLine> ls, {List<Rect> extra = const [], bool useOcc = true, int offset = 0, int count = 120}) {
  final c = TestRecordingCanvas();
  List<Rect> occ = [];
  late double Function(int) fx;
  late double Function(double) fy;
  PricePainter(
      d: d,
      ind: Indicators(d),
      count: count,
      offset: offset,
      oBB: false,
      oMA: false,
      oSR: false,
      overlay: (cv, s, x, y, st, end) {
        fx = x;
        fy = y;
        occ = [if (useOcc) ...placedLabelRects(), ...extra];
        paintTrendLines(cv, s, lines: ls, d: d, iv: '60m', st: st, end: end, x: x, y: y, occupied: occ);
      }).paint(c, sz);
  final labels = c.invocations
      .where((r) => r.invocation.memberName == #drawRect && (r.invocation.positionalArguments[1] as Paint).color.red == 0x0B && (r.invocation.positionalArguments[1] as Paint).color.alpha > 100 && (r.invocation.positionalArguments[1] as Paint).color.alpha < 160)
      .map((r) => r.invocation.positionalArguments[0] as Rect)
      .toList();
  return Out(c, labels, occ, fx, fy);
}

List<List<Offset>> segsOf(TestRecordingCanvas c, Color col, double w) => [
      for (final r in c.invocations)
        if (r.invocation.memberName == #drawLine &&
            ((r.invocation.positionalArguments[2] as Paint).strokeWidth - w).abs() < 1e-3 &&
            (r.invocation.positionalArguments[2] as Paint).color.red == col.red &&
            (r.invocation.positionalArguments[2] as Paint).color.green == col.green &&
            (r.invocation.positionalArguments[2] as Paint).color.blue == col.blue)
          [r.invocation.positionalArguments[0] as Offset, r.invocation.positionalArguments[1] as Offset]
    ];

void main() {
  final d = series(300);

  test('1. warna menurut arah: garis bullish teal, bearish coral (TF tetap dibedakan tebal)', () {
    final o = run(d, [line('4h', true, d), line('4h', false, d, bump: 0.3)]);
    expect(segsOf(o.c, kTlBull, tlStyle('4h').width), isNotEmpty);
    expect(segsOf(o.c, kTlBear, tlStyle('4h', false).width), isNotEmpty);
    final o2 = run(d, [line('60m', true, d), line('15m', false, d, bump: 0.3)]);
    expect(segsOf(o2.c, kTlBull, tlStyle('60m').width), isNotEmpty);
    expect(segsOf(o2.c, kTlBear, tlStyle('15m', false).width), isNotEmpty);
  });

  test('2. label tidak menimpa label lain yang sudah ada (OB/IFVG/SMC/harga lewat placedLabelRects)', () {
    final base = run(d, [line('4h', true, d)]);
    expect(base.occ, isNotEmpty, reason: 'label grafik lama tercatat sebagai rintangan');
    for (final l in base.labels) {
      for (final q in base.occ) {
        expect(l.overlaps(q), false);
      }
    }
    // rintangan buatan tepat di tempat label pertama: label harus pindah
    final first = base.labels.single;
    final moved = run(d, [line('4h', true, d)], extra: [first.inflate(2)]);
    expect(moved.labels.length, 1);
    expect(moved.labels.single.overlaps(first.inflate(2)), false);
    expect(moved.labels.single, isNot(first));
  });

  test('3. dua label H4 BULL dan H4 BEAR tidak bertumpuk walau garis berdekatan', () {
    final o = run(d, [line('4h', true, d), line('4h', false, d, bump: 0.01)]);
    expect(o.labels.length, 2);
    expect(o.labels[0].overlaps(o.labels[1]), false);
  });

  test('4. tanpa ruang di area dekat garis: label KECIL di tepi kanan, tidak menimpa rintangan', () {
    final normal = run(d, [line('4h', true, d)]).labels.single;
    // blokir seluruh area kecuali strip tepi kanan 60 px (font uji Ahem: label normal 67 px, kecil 55,5 px)
    final block = Rect.fromLTRB(0, 0, sz.width - 60, sz.height);
    final o = run(d, [line('4h', true, d)], extra: [block]);
    expect(o.labels.length, 1);
    final r = o.labels.single;
    expect(r.overlaps(block), false);
    expect(r.right, lessThanOrEqualTo(sz.width));
    expect(r.width, lessThan(normal.width), reason: 'label kecil');
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(sz.height));
  });

  test('5. benar-benar penuh: label dilewati (tidak menutupi informasi), garis tetap digambar', () {
    final o = run(d, [line('4h', true, d)], extra: [const Rect.fromLTWH(0, 0, 400, 460)]);
    expect(o.labels, isEmpty);
    expect(segsOf(o.c, kTlBull, tlStyle('4h').width), isNotEmpty);
  });

  test('6. GEOMETRI GARIS tidak berubah oleh penempatan label/rintangan/warna: titik garis tetap (x(i), y(harga di waktu candle i))', () {
    final L = line('4h', true, d);
    final a = run(d, [L]);
    final b = run(d, [L], extra: [const Rect.fromLTWH(0, 0, 400, 460)]);
    final c0 = run(d, [L], useOcc: false);
    final sa = segsOf(a.c, kTlBull, tlStyle('4h').width), sb = segsOf(b.c, kTlBull, tlStyle('4h').width), sc = segsOf(c0.c, kTlBull, tlStyle('4h').width);
    expect(sa, isNotEmpty);
    expect(sb.map((e) => '$e').toList(), sa.map((e) => '$e').toList());
    expect(sc.map((e) => '$e').toList(), sa.map((e) => '$e').toList());
    // dan sama persis dengan harga mesin pada waktu candle
    final st = d.length - 120;
    for (var k = 0; k < sa.length; k++) {
      final i = math.max(st, d.length - 80) + k;
      expect(sa[k][0].dx, closeTo(a.x(i), 1e-9));
      expect(sa[k][0].dy, closeTo(a.y(L.priceAt(d[i].t)), 1e-9));
    }
    // identitas & titik pembentuk tidak tersentuh
    expect(L.p1, d[d.length - 80].c);
    expect(L.p2, d[d.length - 10].c);
  });

  test('7. pan/zoom: label tetap dalam kanvas, tidak bertumpuk, dan tidak menimpa rintangan pada banyak konfigurasi', () {
    final ls = [line('4h', true, d), line('4h', false, d, bump: 0.2), line('60m', true, d, bump: -0.2), line('60m', false, d, bump: 0.4)];
    for (final cfg in [(120, 0), (60, 10), (200, -20), (40, 100), (300, 0)]) {
      final o = run(d, ls, count: cfg.$1, offset: cfg.$2);
      for (var i = 0; i < o.labels.length; i++) {
        final r = o.labels[i];
        expect(r.left, greaterThanOrEqualTo(0), reason: '$cfg');
        expect(r.right, lessThanOrEqualTo(sz.width), reason: '$cfg');
        expect(r.top, greaterThanOrEqualTo(0), reason: '$cfg');
        expect(r.bottom, lessThanOrEqualTo(sz.height), reason: '$cfg');
        for (final q in o.occ) {
          expect(r.overlaps(q), false, reason: '$cfg rintangan');
        }
        for (var j = i + 1; j < o.labels.length; j++) {
          expect(r.overlaps(o.labels[j]), false, reason: '$cfg tumpuk');
        }
      }
    }
  });

  test('8. placedLabelRects adalah salinan: mengubahnya tidak memengaruhi painter; charts.dart hanya BERTAMBAH', () {
    final o = run(d, [line('4h', true, d)]);
    final n = o.occ.length;
    o.occ.clear();
    final again = run(d, [line('4h', true, d)]);
    expect(again.occ.length, n);
    final charts = File('lib/charts.dart').readAsStringSync();
    expect(charts.contains('List<Rect> placedLabelRects() => List<Rect>.of(_placed);'), true);
    expect(charts.contains('htf'), false);
    final page = File('lib/analysis_page.dart').readAsStringSync();
    expect(page.contains('occupied: placedLabelRects()'), true);
  });

  test('9. mesin HTF tidak berubah: tidak ada perubahan pada seleksi/kualitas, hanya pembacaan gaya baru', () {
    final eng = File('lib/htf_trend.dart').readAsStringSync();
    for (final w in ['tlStyle', 'kTlBull', 'placedLabelRects', 'Color', 'Canvas']) {
      expect(eng.contains(w), false, reason: w);
    }
  });
}
