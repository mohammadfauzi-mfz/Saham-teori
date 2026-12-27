import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/confviz.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/smc.dart';

List<Candle> _walk(int n, int seed, {Duration step = const Duration(minutes: 15)}) {
  final r = math.Random(seed);
  final t0 = DateTime.utc(2026, 1, 5);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + (r.nextDouble() - 0.5) * 1.2;
    out.add(Candle(t0.add(step * i), o, math.max(o, c) + r.nextDouble() * 0.4, math.min(o, c) - r.nextDouble() * 0.4, c, 0));
    p = c;
  }
  return out;
}

void _paint(List<Candle> d, Smc sm, ShadowView? sh, {int count = 120, int offset = 0, bool oSMC = true}) {
  final rec = PictureRecorder();
  final cv = Canvas(rec);
  PricePainter(d: d, ind: Indicators(d), count: count, offset: offset, smc: sm, oSMC: oSMC, shadow: sh).paint(cv, const Size(400, 300));
  rec.endRecording();
}

void main() {
  final d = _walk(400, 7);
  final sm = analyzeSmc(d, idx: false, live: d.last.c)!;
  final now = d.last.t.add(const Duration(hours: 1));

  group('Phase 1.7 – visualisasi Confluence', () {
    test('toggle OFF: cache tidak menghitung, hasil null', () {
      final c = ShadowCache();
      var calls = 0;
      for (var i = 0; i < 50; i++) {
        expect(c.get(false, 'k', () { calls++; return shadowAnalyze(d, sm, iv: '15m', now: now); }), isNull);
      }
      expect(calls, 0);
      expect(c.computes, 0);
    });

    test('toggle ON: hitung sekali per kunci, ulang hanya saat kunci berubah', () {
      final c = ShadowCache();
      var calls = 0;
      ShadowView mk() { calls++; return shadowAnalyze(d, sm, iv: '15m', now: now); }
      final a = c.get(true, 'k1', mk);
      for (var i = 0; i < 20; i++) { expect(identical(c.get(true, 'k1', mk), a), isTrue); }
      expect(calls, 1);
      c.get(true, 'k2', mk);
      expect(calls, 2);
    });

    test('kegagalan komputasi tidak melempar ke chart', () {
      final c = ShadowCache();
      expect(c.get(true, 'x', () => throw StateError('x')), isNull);
    });

    test('rencana gambar di-cache per instans (repaint tidak menghitung ulang)', () {
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      final b0 = confVizBuilds;
      for (var i = 0; i < 100; i++) { confVizOf(v, d); }
      expect(confVizBuilds, b0 + 1);
    });

    test('penanda dibatasi 10 sweep primer terbaru; yang lebih lama dan non-primer tidak digambar', () {
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      final sigs = [
        for (var i = 0; i < 25; i++)
          SweepSignal('s$i', LiqKind.fast, i.isEven, 50 + i * 10, 50 + i * 10, SweepGrade.none, null, null, null, 0, true, false, i != 24, null),
      ];
      final p = buildConfViz(ShadowView(v.asOf, v.droppedForming, v.vol, v.pd, v.map, sigs, v.cases), d);
      expect(VizParams.maxSignals, 10);
      expect(p.marks.map((m) => m.idx).toSet(), {for (var i = 14; i < 24; i++) 50 + i * 10});
      expect(p.marks.every((m) => m.label == 'Sweep'), isTrue);
    });

    test('OFF: painter tidak menyentuh modul viz; ON: menggambar tanpa error', () {
      final b0 = confVizBuilds;
      _paint(d, sm, null);
      expect(confVizBuilds, b0);
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      _paint(d, sm, v);
      expect(confVizBuilds, b0 + 1);
      _paint(d, sm, v, offset: 50); // geser
      _paint(d, sm, v, count: 30); // zoom
      _paint(d, sm, v, oSMC: false); // SMC off, Confluence on
      expect(confVizBuilds, b0 + 1);
    });

    test('rencana: batas jumlah, indeks valid, sinkron dengan asOf & data', () {
      for (final seed in [1, 2, 3, 4, 5]) {
        final dd = _walk(500, seed);
        final s = analyzeSmc(dd, idx: false, live: dd.last.c)!;
        final v = shadowAnalyze(dd, s, iv: '15m', now: dd.last.t.add(const Duration(hours: 1)));
        final p = buildConfViz(v, dd);
        expect(p.asOf, v.asOf);
        expect(p.lines.length, lessThanOrEqualTo(VizParams.linesPerSide * 2));
        for (final l in p.lines) { expect(l.fromIdx, lessThanOrEqualTo(v.asOf)); }
        for (final m in p.marks) { expect(m.idx >= 0 && m.idx < dd.length, isTrue); }
        expect(p.stages.length, lessThanOrEqualTo(2));
      }
    });

    test('sinkronisasi timeframe: pool/penanda mengikuti data TF masing-masing', () {
      final m15 = _walk(1200, 11);
      final h1 = <Candle>[];
      for (var i = 0; i + 3 < m15.length; i += 4) {
        final g = m15.sublist(i, i + 4);
        h1.add(Candle(g.first.t, g.first.o, g.map((e) => e.h).reduce(math.max), g.map((e) => e.l).reduce(math.min), g.last.c, 0));
      }
      final s15 = analyzeSmc(m15, idx: false, live: m15.last.c)!, s1h = analyzeSmc(h1, idx: false, live: h1.last.c)!;
      final v15 = shadowAnalyze(m15, s15, iv: '15m', now: m15.last.t.add(const Duration(hours: 5)));
      final v1h = shadowAnalyze(h1, s1h, iv: '1h', now: h1.last.t.add(const Duration(hours: 5)));
      final p15 = buildConfViz(v15, m15), p1h = buildConfViz(v1h, h1);
      expect(p15.asOf, m15.length - 1);
      expect(p1h.asOf, h1.length - 1);
      for (final m in p1h.marks) { expect(m.idx, lessThan(h1.length)); }
    });

    test('overlay tidak mengubah analisis SMC existing (zona OB/FVG/IFVG, break, level)', () {
      String snap(Smc s) => [
            for (final z in s.obs) '${z.kind}${z.bull}${z.from}${z.lo}${z.hi}',
            for (final z in s.fvgs) '${z.kind}${z.bull}${z.from}${z.lo}${z.hi}',
            '${s.trend}${s.breaks.length}${s.allBreaks.length}${s.liqEvents.length}'
          ].join('|');
      final before = snap(sm);
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      confVizOf(v, d);
      _paint(d, sm, v);
      expect(snap(sm), before);
      final again = analyzeSmc(d, idx: false, live: d.last.c)!;
      expect(snap(again), before);
    });

    test('label bertuliskan observasi, bukan sinyal', () {
      for (final s in LiqStage.values) {
        final t = stageLabel(s);
        expect(t.contains('BUY') || t.contains('SELL'), isFalse);
      }
    });
  });

  group('Phase 1.7.1 – penempatan label', () {
    const sizes = [Size(360, 300), Size(360, 520), Size(411, 700), Size(300, 220)];
    bool inside(Rect r, Size c) => r.left >= 0 && r.top >= 0 && r.right <= c.width && r.bottom <= c.height;

    test('label tetap di dalam chart pada semua ukuran, termasuk jangkar di tepi', () {
      for (final c in sizes) {
        for (final a in [Offset(0, 0), Offset(c.width, 0), Offset(0, c.height), Offset(c.width, c.height), Offset(c.width / 2, 2), Offset(c.width / 2, c.height - 2)]) {
          for (final up in [true, false]) {
            final r = ConfPlace.label(c, const Size(40, 12), a, up, []);
            expect(inside(r, c), isTrue, reason: '$c $a up=$up -> $r');
          }
        }
      }
    });

    test('label menjauhi titik jangkar (tidak menutupi candle)', () {
      final c = const Size(360, 400);
      final a = Offset(180, 200);
      final up = ConfPlace.label(c, const Size(40, 12), a, true, []);
      final dn = ConfPlace.label(c, const Size(40, 12), a, false, []);
      expect(up.bottom, lessThan(a.dy));
      expect(dn.top, greaterThan(a.dy));
    });

    test('marker berdekatan tidak bertumpuk', () {
      final c = const Size(360, 400);
      final taken = <Rect>[];
      for (var i = 0; i < 4; i++) {
        final r = ConfPlace.label(c, const Size(40, 12), Offset(180 + i * 3.0, 200), true, taken);
        expect(taken.any((t) => t.overlaps(r)), isFalse);
        taken.add(r);
      }
    });

    test('jarak ikut skala tinggi chart (bukan piksel tetap)', () {
      final small = ConfPlace.gap(const Size(360, 200)), big = ConfPlace.gap(const Size(360, 800));
      expect(big, greaterThan(small));
    });

    test('panel status menghindari label lain dan tetap di dalam chart', () {
      const c = Size(360, 300);
      final taken = [const Rect.fromLTWH(4, 4, 150, 14)];
      final r = ConfPlace.panel(c, const Size(200, 14), taken);
      expect(taken.any((t) => t.overlaps(r)), isFalse);
      expect(inside(r, c), isTrue);
    });

    test('ringkasan status satu baris, tanpa kata BUY/SELL', () {
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      final line = ConfPlace.stageLine(confVizOf(v, d));
      expect(line.contains('BUY') || line.contains('SELL'), isFalse);
    });

    test('painter ON pada berbagai zoom/pan/ukuran tanpa error; OFF tidak menyentuh viz', () {
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      final b0 = confVizBuilds;
      for (final c in sizes) {
        for (final cfg in [[120, 0], [30, 0], [300, 40], [60, 200]]) {
          final rec = PictureRecorder();
          PricePainter(d: d, ind: Indicators(d), count: cfg[0], offset: cfg[1], smc: sm, shadow: v).paint(Canvas(rec), c);
          rec.endRecording();
        }
      }
      expect(confVizBuilds, b0 + 1);
      final b1 = confVizBuilds;
      _paint(d, sm, null);
      expect(confVizBuilds, b1);
    });
  });

  group('Phase 1.7.2 – tabrakan label', () {
    bool inside(Rect r, Size c) => r.left >= 0 && r.top >= 0 && r.right <= c.width && r.bottom <= c.height;
    test('label menghindari rintangan lunak (zona/candle) bila ada ruang', () {
      const c = Size(360, 400);
      final zone = const Rect.fromLTWH(0, 150, 360, 40);
      final r = ConfPlace.label(c, const Size(40, 12), const Offset(180, 200), true, [], soft: [zone]);
      expect(zone.overlaps(r), isFalse);
      expect(inside(r, c), isTrue);
    });
    test('tanpa ruang bebas: tetap di dalam chart dan tidak menimpa label keras', () {
      const c = Size(360, 120);
      final hardR = const Rect.fromLTWH(160, 20, 60, 14);
      final r = ConfPlace.label(c, const Size(40, 12), const Offset(180, 60), true, [hardR], soft: [Rect.fromLTWH(0, 0, 360, 120)]);
      expect(hardR.overlaps(r), isFalse);
      expect(inside(r, c), isTrue);
    });
    test('tiga penanda pada candle sama tersusun vertikal tanpa tumpang tindih', () {
      const c = Size(360, 400);
      final taken = <Rect>[];
      for (var i = 0; i < 3; i++) {
        final dot = const Offset(200, 120);
        final r = ConfPlace.label(c, const Size(34, 11), dot, true, taken);
        expect(taken.any((t) => t.overlaps(r)), isFalse);
        expect(inside(r, c), isTrue);
        taken.add(r);
      }
    });
    test('label BSL/SSL (keras) tidak ditimpa penanda', () {
      const c = Size(360, 300);
      final lineLbl = ConfPlace.label(c, const Size(70, 12), const Offset(0, 100), true, [], leftAlign: true, gapOverride: 2);
      final mk = ConfPlace.label(c, const Size(34, 11), const Offset(30, 110), true, [lineLbl]);
      expect(lineLbl.overlaps(mk), isFalse);
    });
    test('teks panel ringkas dan berlabel observasi', () {
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      final line = ConfPlace.stageLine(confVizOf(v, d));
      if (line.isNotEmpty) expect(line.startsWith('OBS '), isTrue);
      expect(line.contains('BUY') || line.contains('SELL'), isFalse);
    });
  });
}
