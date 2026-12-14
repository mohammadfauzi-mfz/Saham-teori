// Uji navigasi grafik utama (hanya tampilan): viewport horizontal/vertikal, cubit berfokus, skala harga, auto-follow/bebas, reset,
// crosshair, dan bukti bahwa PricePainter default identik serta semua elemen mengikuti satu transformasi y().
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/chart_viewport.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/theories.dart' show f0;
import 'chart_mirror_test.dart' show walk, snapOf;

const sz = Size(400, 460);

List<Invocation> record(PricePainter p) {
  final c = TestRecordingCanvas();
  p.paint(c, sz);
  return [for (final r in c.invocations) r.invocation];
}

PricePainter mk(List<Candle> d,
    {double vZoom = 1.0, double vPan = 0.0, bool smc = true, bool reco = true, bool ma = true, bool bb = true, int? cross, int count = 120, int offset = 0}) {
  final s = snapOf(d).extras;
  return PricePainter(
      d: d,
      ind: Indicators(d),
      count: count,
      offset: offset,
      reco: reco ? s.reco : null,
      smc: smc ? s.smc : null,
      oSMC: smc,
      sr: reco ? s.sr : const [],
      oMA: ma,
      oBB: bb,
      vZoom: vZoom,
      vPan: vPan,
      cross: cross);
}

List<List<dynamic>> lines(List<Invocation> inv) => [for (final i in inv) if (i.memberName == #drawLine) i.positionalArguments];
List<List<dynamic>> rects(List<Invocation> inv) => [for (final i in inv) if (i.memberName == #drawRect) i.positionalArguments];
String sig(List<Invocation> inv) => inv.map((i) => '${i.memberName}:${i.positionalArguments}').join('\n');

// ignore: deprecated_member_use
bool isC(Color a, Color b) => a.value == b.value; // Paint.color mengembalikan Color polos; bandingkan nilai ARGB

/// y' = z*y + h*(0.5 - 0.5*z + z*pan): hubungan pasti antara y default dan y setelah vZoom/vPan.
double mapY(double y, double z, double pan) => z * y + sz.height * (0.5 - 0.5 * z + z * pan);

void main() {
  final src = File('lib/charts.dart').readAsStringSync();
  final page = File('lib/analysis_page.dart').readAsStringSync();

  group('matematika viewport', () {
    test('1. pan horizontal: arah, batas, dan tidak mengubah data candle', () {
      final d = walk(300, 5);
      final copy = [for (final c in d) Candle(c.t, c.o, c.h, c.l, c.c, c.v)];
      var off = 0.0;
      off = ChartViewport.panH(off, 40, 400, 100, 300); // jari ke kanan = melihat riwayat
      expect(off, closeTo(40 / 4, 1e-9));
      expect(ChartViewport.panH(off, -1000, 400, 100, 300), -50.0, reason: 'batas ruang kosong kanan = -count/2');
      expect(ChartViewport.panH(off, 100000, 400, 100, 300), 200.0, reason: 'batas riwayat = n-count');
      for (var i = 0; i < d.length; i++) {
        expect(d[i].c, copy[i].c);
        expect(d[i].t, copy[i].t);
      }
      expect(ChartViewport.clampOff(7.5, 100, 300), 7.5);
    });

    test('2. pan vertikal: grafik ikut jari dan nilai harga tidak berubah', () {
      const mn = 100.0, mx = 200.0, z = 2.0, h = 400.0, dy = 40.0;
      final w0 = ChartViewport.window(mn, mx, z, 0);
      final p = ChartViewport.priceAt(w0.mn, w0.mx, 0.4);
      final pan = ChartViewport.panV(0, z, dy, h);
      final w1 = ChartViewport.window(mn, mx, z, pan);
      expect(w1.mx, greaterThan(w0.mx), reason: 'jari turun = jendela harga naik');
      final a1 = (w1.mx - p) / (w1.mx - w1.mn);
      expect(a1, closeTo(0.4 + dy / h, 1e-9), reason: 'harga yang sama turun tepat sejauh jari');
      // harga tetap harga: dipetakan ke layar lalu dikembalikan
      for (final zz in [0.3, 1.0, 2.5, 6.0]) {
        for (final pp in [-1.0, 0.0, 0.7]) {
          final w = ChartViewport.window(mn, mx, zz, pp);
          for (final price in [100.0, 123.45, 200.0]) {
            final a = (w.mx - price) / (w.mx - w.mn);
            expect(ChartViewport.priceAt(w.mn, w.mx, a), closeTo(price, 1e-9));
          }
        }
      }
    });

    test('3. window default (1,0) mengembalikan nilai asli persis; batas zoom/pan', () {
      final w = ChartViewport.window(1.2345678901234, 9.87654321098765, 1.0, 0.0);
      expect(w.mn, 1.2345678901234);
      expect(w.mx, 9.87654321098765);
      expect(ChartViewport.clampZoom(100), ChartViewport.vZoomMax);
      expect(ChartViewport.clampZoom(0.0001), ChartViewport.vZoomMin);
      expect(ChartViewport.clampPan(50), ChartViewport.vPanLimit);
      expect(ChartViewport.clampPan(-50), -ChartViewport.vPanLimit);
    });

    test('4. seret skala harga: ke atas memperbesar, ke bawah memperkecil, dibatasi', () {
      expect(ChartViewport.scaleDrag(1.0, -50, 400), greaterThan(1.0));
      expect(ChartViewport.scaleDrag(1.0, 50, 400), lessThan(1.0));
      expect(ChartViewport.scaleDrag(7.9, -4000, 400), ChartViewport.vZoomMax);
      expect(ChartViewport.scaleDrag(0.21, 4000, 400), ChartViewport.vZoomMin);
    });

    test('5. cubit vertikal: harga di bawah titik fokus berpindah ke titik fokus baru', () {
      const z0 = 1.5, pan0 = 0.1, h = 460.0;
      for (final f in [0.6, 1.0, 1.7]) {
        final v = ChartViewport.pinchV(zoom0: z0, pan0: pan0, height: h, fy0: 200, fy1: 230, factor: f);
        final w0 = ChartViewport.window(0, 1, z0, pan0);
        final price = ChartViewport.priceAt(w0.mn, w0.mx, 200 / h);
        final w2 = ChartViewport.window(0, 1, v.zoom, v.pan);
        final a = (w2.mx - price) / (w2.mx - w2.mn);
        expect(a, closeTo(230 / h, 1e-9), reason: 'faktor $f');
      }
    });

    test('6. cubit horizontal: candle di bawah fokus tetap di bawah jari; zoom tidak merusak posisi candle', () {
      const n = 500, w = 400.0;
      for (final f in [0.5, 0.8, 1.5, 2.0]) {
        final r = ChartViewport.pinchH(count0: 100, off0: 30, n: n, width: w, fx0: 300, fx1: 300, factor: f);
        final st0 = n - 30 - 100;
        final idx0 = st0 + (300 / w) * 100;
        final st2 = n - r.off - r.count;
        final idx2 = st2 + (300 / w) * r.count;
        expect(idx2, closeTo(idx0, 1e-6), reason: 'faktor $f');
        expect(r.count, ChartViewport.clampCount((100 * f).round(), n));
      }
      // fokus bergerak: candle yang tadi di fx0 kini berada di fx1
      final r = ChartViewport.pinchH(count0: 100, off0: 30, n: n, width: w, fx0: 200, fx1: 260, factor: 1.0);
      final st2 = n - r.off - r.count;
      expect(st2 + (260 / w) * r.count, closeTo(n - 30 - 100 + (200 / w) * 100, 1e-6));
      expect(ChartViewport.clampCount(5, n), 20);
      expect(ChartViewport.clampCount(9999, n), n);
    });

    test('7. AUTO-FOLLOW dan FREE: candle baru tidak memaksa grafik kembali ke terbaru; status AUTO/BEBAS', () {
      const n = 300;
      // BEBAS: sedang melihat riwayat; candle yang terlihat di kanan tetap sama
      final offB = ChartViewport.afterData(10, 3);
      expect(offB, 13);
      expect(n + 3 - offB.round() - 1, n - 10 - 1, reason: 'candle paling kanan yang terlihat tidak berubah');
      // AUTO: off<=0 tidak diubah, candle baru ikut tampil
      expect(ChartViewport.afterData(0, 3), 0);
      expect(ChartViewport.afterData(-18, 5), -18);
      expect(ChartViewport.afterData(10, 0), 10);
      expect(ChartViewport.isAuto(-18, 1, 0), true);
      expect(ChartViewport.isAuto(0, 1, 0), true);
      expect(ChartViewport.isAuto(5, 1, 0), false, reason: 'melihat riwayat');
      expect(ChartViewport.isAuto(0, 2, 0), false, reason: 'skala harga manual');
      expect(ChartViewport.isAuto(0, 1, 0.2), false);
    });

    test('8. reset mengembalikan viewport ke default produksi (jumlah candle, ruang kanan 15%)', () {
      expect(ChartViewport.defaultCount(400), 120);
      expect(ChartViewport.defaultCount(90), 90);
      expect(ChartViewport.defaultOff(120), -(120 * 0.15));
      expect(ChartViewport.window(10, 20, 1.0, 0.0).mn, 10);
    });
  });

  group('crosshair', () {
    test('9. indeks dan posisi x sesuai candle (bolak-balik) dan sama dengan rumus ketuk lama', () {
      const n = 400, count = 120, w = 400.0;
      for (final off in [0.0, -18.0, 25.0, 100.0]) {
        final r = ChartViewport.range(n, count, off);
        for (var i = math.max(0, r[0]); i < math.min(n, r[1]); i += 7) {
          final x = ChartViewport.candleX(i, w, count, off, n);
          expect(ChartViewport.crossIndex(x, w, count, off, n), i, reason: 'off=$off i=$i');
          // rumus ketuk lama di analysis_page: rr[0] + floor(dx/cw)
          final legacy = (r[0] + (x / (w / count)).floor()).clamp(0, n - 1).toInt();
          expect(ChartViewport.crossIndex(x, w, count, off, n), legacy);
        }
      }
    });

    test('10. label crosshair memuat waktu dan harga candle yang ditunjuk', () {
      final d = walk(50, 2, stepMin: 15);
      final old = intradayFmt;
      intradayFmt = true;
      final c = d[17];
      final t = ChartViewport.crossLabel(c);
      expect(t, contains(fd(c.t)));
      expect(t, contains(f0(c.c)));
      expect(t, contains('${c.t.hour.toString().padLeft(2, '0')}:${c.t.minute.toString().padLeft(2, '0')}'));
      intradayFmt = old;
    });

    test('11. garis crosshair di PricePainter: x tepat di candle, y mengikuti transformasi harga', () {
      final d = walk(400, 3);
      const cr = 350;
      List<List<dynamic>> cl(List<Invocation> inv) => [for (final l in lines(inv)) if (isC((l[2] as Paint).color, Colors.white54) && (l[2] as Paint).strokeWidth == 1) l];
      final a = cl(record(mk(d, smc: false, reco: false, cross: cr)));
      expect(a.length, 2, reason: 'satu garis vertikal + satu horizontal');
      const z = 1.7, pan = -0.15;
      final b = cl(record(mk(d, smc: false, reco: false, cross: cr, vZoom: z, vPan: pan)));
      expect(b.length, 2);
      final n = d.length, st = n - 0 - 120;
      final wantX = (cr - st + 0.5) * (sz.width / 120);
      for (final l in [...a, ...b]) {
        if ((l[0] as Offset).dx == (l[1] as Offset).dx) expect((l[0] as Offset).dx, closeTo(wantX, 1e-9));
      }
      final ha = a.firstWhere((l) => (l[0] as Offset).dy == (l[1] as Offset).dy);
      final hb = b.firstWhere((l) => (l[0] as Offset).dy == (l[1] as Offset).dy);
      expect((hb[0] as Offset).dy, closeTo(mapY((ha[0] as Offset).dy, z, pan), 1e-6), reason: 'harga close candle terpilih');
    });
  });

  group('PricePainter', () {
    test('12. default identik: (vZoom=1, vPan=0) menghasilkan urutan gambar yang sama persis dengan tanpa parameter', () {
      final d = walk(400, 3);
      final s = snapOf(d).extras;
      final base = PricePainter(d: d, ind: Indicators(d), count: 120, offset: 0, reco: s.reco, smc: s.smc, sr: s.sr);
      final explicit = mk(d, vZoom: 1.0, vPan: 0.0);
      expect(sig(record(explicit)), sig(record(base)));
      expect(record(base).length, greaterThan(250), reason: 'pengujian benar-benar menggambar grafik');
    });

    test('13. koordinat candle: x tidak berubah, wick dan badan mengikuti transformasi y yang sama', () {
      final d = walk(400, 3);
      const z = 0.6, pan = 0.2;
      final a = record(mk(d, smc: false, reco: false, ma: false, bb: false));
      final b = record(mk(d, smc: false, reco: false, ma: false, bb: false, vZoom: z, vPan: pan));
      List<List<dynamic>> wick(List<Invocation> inv) => [for (final l in lines(inv)) if ((l[0] as Offset).dx == (l[1] as Offset).dx) l];
      final wa = wick(a), wb = wick(b);
      expect(wa.length, 120);
      expect(wb.length, wa.length);
      for (var i = 0; i < wa.length; i++) {
        expect((wb[i][0] as Offset).dx, (wa[i][0] as Offset).dx, reason: 'x candle tidak berubah');
        expect((wb[i][0] as Offset).dy, closeTo(mapY((wa[i][0] as Offset).dy, z, pan), 1e-6), reason: 'high candle $i');
        expect((wb[i][1] as Offset).dy, closeTo(mapY((wa[i][1] as Offset).dy, z, pan), 1e-6), reason: 'low candle $i');
      }
      // badan candle: sisi atas (y(max(o,c)))
      final ra = [for (final r in rects(a)) if (r[0] is Rect && (r[0] as Rect).width < 10) r[0] as Rect];
      final rb = [for (final r in rects(b)) if (r[0] is Rect && (r[0] as Rect).width < 10) r[0] as Rect];
      expect(ra.length, 120);
      expect(rb.length, ra.length);
      for (var i = 0; i < ra.length; i++) {
        expect(rb[i].left, ra[i].left);
        expect(rb[i].top, closeTo(mapY(ra[i].top, z, pan), 1e-6));
      }
    });

    test('14. zona (OB/FVG/IFVG), zona beli, stop dan level S/R tetap tepat pada harga asalnya saat vZoom/vPan berubah', () {
      final d = walk(400, 3);
      const z = 0.8, pan = 0.05;
      final a = record(mk(d));
      final b = record(mk(d, vZoom: z, vPan: pan));
      // persegi yang membentang ke tepi kanan = zona SMC dan zona beli; cocokkan sisi atas melalui transformasi harga
      final za = [for (final r in rects(a)) if ((r[0] as Rect).right == sz.width) r[0] as Rect];
      final zb = [for (final r in rects(b)) if ((r[0] as Rect).right == sz.width) r[0] as Rect];
      expect(za, isNotEmpty, reason: 'ada zona yang digambar');
      for (final r in za) {
        final want = mapY(r.top, z, pan);
        expect(zb.any((q) => (q.left - r.left).abs() < 1e-9 && (q.top - want).abs() < 1e-6), true, reason: 'zona top=${r.top} harus berpindah ke $want');
      }
      // garis stop (merah, tebal 1) dan level S/R (merah/hijau 35%) horizontal
      bool isLvl(List<dynamic> l) {
        final p = l[2] as Paint;
        return (l[0] as Offset).dy == (l[1] as Offset).dy &&
            (isC(p.color, Colors.redAccent) && p.strokeWidth == 1 ||
                isC(p.color, Colors.redAccent.withOpacity(0.35)) ||
                isC(p.color, Colors.greenAccent.withOpacity(0.35)));
      }

      final la = [for (final l in lines(a)) if (isLvl(l)) l];
      final lb = [for (final l in lines(b)) if (isLvl(l)) l];
      expect(la, isNotEmpty);
      for (final l in la) {
        final want = mapY((l[0] as Offset).dy, z, pan);
        expect(lb.any((q) => ((q[0] as Offset).dy - want).abs() < 1e-6), true, reason: 'level y=${(l[0] as Offset).dy}');
      }
    });

    test('15. semua elemen memakai SATU transformasi y(): penjaga sumber', () {
      expect(RegExp(r'double y\(double v\) =>').allMatches(src).length, 2, reason: 'satu di PricePainter, satu di SubPainter (tidak tersentuh)');
      expect(src, contains('if (vZoom != 1.0 || vPan != 0.0) {'));
      final i = src.indexOf('if (vZoom != 1.0 || vPan != 0.0) {');
      final j = src.indexOf('double y(double v) =>');
      expect(i, lessThan(j), reason: 'jendela harga diubah SEBELUM y() didefinisikan, sehingga semua elemen ikut');
      expect(src.contains('vZoom'), true);
      // SubPainter/VolPainter tidak menerima vZoom/vPan (hanya sinkron horizontal)
      expect(src.substring(src.indexOf('class VolPainter')), isNot(contains('vZoom')));
    });
  });

  group('halaman Analisis (penjaga sumber)', () {
    test('16. scroll halaman tetap seperti sebelumnya bila Navigasi Bebas mati; sub-panel hanya sinkron horizontal', () {
      expect(page, contains('physics: pinching ? const NeverScrollableScrollPhysics() : null'));
      expect(page, contains('onPanUpdate: navFree'));
      expect(page, contains('onHorizontalDragUpdate: navFree'));
      final tail = page.substring(page.indexOf("if (pVol && !fx) panel('Volume'"));
      expect(tail.substring(0, tail.indexOf('List<int> _range')), isNot(contains('vZoom')), reason: 'sub-panel tidak memakai viewport vertikal');
      expect(page, contains('VolPainter(data, count, offset)'));
      expect(page, contains('count, offset,'), reason: 'sub-panel memakai count/offset yang sama dengan grafik utama');
    });

    test('17. Chart Mirror tidak berubah: viewport vertikal tidak ikut dikirim (auto-scale), protokol utuh', () {
      final cmView = page.substring(page.indexOf('ChartView _cmView()'), page.indexOf('ChartSnapshot? _cmBuild()'));
      expect(cmView, isNot(contains('vZoom')));
      expect(cmView, isNot(contains('vPan')));
      for (final f in ['chart_snapshot.dart', 'chart_mirror.dart', 'fxlive.dart']) {
        final t = File('lib/$f').readAsStringSync();
        expect(t, isNot(contains('vZoom')), reason: f);
        expect(t, isNot(contains('chart_viewport')), reason: f);
      }
    });

    test('18. viewport vertikal di-reset saat instrumen/timeframe dimuat ulang; reset dan tombol tersedia', () {
      expect(page, contains('vZoom = 1.0; // skala harga kembali otomatis'));
      expect(page, contains('void _resetView()'));
      expect(page, contains('void _goLatest()'));
      expect(page, contains("'Ke candle terbaru'"));
      expect(page, contains("'Reset tampilan'"));
      expect(page, contains('ChartViewport.afterData(off, added)'));
    });
  });
}
