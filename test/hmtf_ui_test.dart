// Uji UI Hybrid MTF: pin sumber analysis_page (default OFF, isolasi, urutan overlay), overlay piksel = hasil engine, panel menampilkan status/parameter.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart' show PriceOverlay;
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_overlay.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';
import 'package:saham_teori/multi_ob_view.dart' show mobStack;

import 'hmtf_engine_test.dart' hide main;

Future<ByteData> raster(PriceOverlay o, Size size, double Function(int) x, double Function(double) y, int st, int end) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  o(c, size, x, y, st, end);
  final img = await rec.endRecording().toImage(size.width.toInt(), size.height.toInt());
  return (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
}

// piksel premultiplied
List<int> px(ByteData b, int w, int xx, int yy) {
  final o = (yy * w + xx) * 4;
  return [b.getUint8(o), b.getUint8(o + 1), b.getUint8(o + 2), b.getUint8(o + 3)];
}

void main() {
  final page = File('lib/analysis_page.dart').readAsStringSync();

  group('Integrasi analysis_page (pin sumber)', () {
    test('default OFF dan toggle independen dari Multi OB/AMD', () {
      expect(page.contains('bool hmtfOn = false;'), isTrue);
      expect(page.contains('bool mobOn = false;'), isTrue);
      expect(RegExp(r"fc\('Hybrid MTF', hmtfOn, \(v\) \{\s*hmtfOn = v;\s*if \(v\) _hmtfTick\(\);").hasMatch(page), isTrue);
      expect(RegExp(r"fc\('Multi OB', mobOn, \(v\) \{\s*mobOn = v;\s*if \(v\) _mobTick\(\);").hasMatch(page), isTrue);
      // tidak ada kode Hybrid yang menulis state Multi OB/AMD atau sebaliknya
      final hm = page.substring(page.indexOf('// Hybrid MTF (observasi'), page.indexOf('Widget _mobPick(int n)'));
      for (final w in ['mobOn', 'mobTf1', '_mob.', 'oAmd', 'amdHist']) {
        expect(hm.contains(w), isFalse, reason: 'blok Hybrid tidak menyentuh $w');
      }
    });

    test('tick dan hasil engine hanya berjalan saat ON; overlay null saat OFF', () {
      expect(RegExp(r'void _hmtfTick\(\) \{\s*if \(!hmtfOn \|\|').hasMatch(page), isTrue);
      expect(RegExp(r'HmtfResult\? _hmtfResult\(\) \{\s*if \(!hmtfOn \|\|').hasMatch(page), isTrue);
      expect(page.contains('if (r == null || r.active == null || data.isEmpty) return null;'), isTrue);
    });

    test('urutan overlay: Multi OB → Hybrid MTF → Trend Line HTF; baris overlay AMD tidak berubah', () {
      expect(page.contains('PriceOverlay? _tlOverlay() => mobStack(mobStack(_mobOverlay(), _hmtfOverlay()), _tlOverlayBase());'), isTrue);
      expect(page.contains('overlay: composeOverlays(_tlOverlay(), amdOverlayOf(_amdView(), data, interval, history: amdHist, cross: cross)),'), isTrue);
    });

    test('feed hanya dimuat lewat sync preset aktif; ganti preset mereset', () {
      expect(page.contains('_hm.sync(c, pr)'), isTrue);
      expect(page.contains("_hm.presetId != hmtfPreset.id"), isTrue);
    });

    test('tick dipanggil pada titik pembaruan yang sama dengan Multi OB (3 titik)', () {
      expect('_hmtfTick();'.allMatches(page).length, greaterThanOrEqualTo(4)); // 3 titik + preset/toggle
      expect(RegExp(r'_mobTick\(\);\s*_hmtfTick\(\);').allMatches(page).length, 3);
    });
  });

  group('mobStack: urutan gambar dan identitas', () {
    test('OFF: tidak membungkus; ON: urutan Multi OB, Hybrid, Trend', () {
      final log = <String>[];
      PriceOverlay mk(String n) => (c, s, x, y, st, e) => log.add(n);
      final m = mk('mob'), t = mk('tl');
      expect(identical(mobStack(mobStack(m, null), null), m), isTrue);
      mobStack(mobStack(m, mk('hm')), t)!(Canvas(ui.PictureRecorder()), const Size(1, 1), (i) => 0, (p) => 0, 0, 1);
      expect(log, ['mob', 'hm', 'tl']);
    });
  });

  group('Overlay = hasil engine', () {
    const w = 700;
    double x(int i) => 10.0 + i * 2;
    double y(double p) => 300 - (p - 85) * 7.5;

    test('ENTRY CONFIRMED: OB oranye, FVG ungu, SL merah, TP hijau pada harga/waktu dari engine; timestamp, bukan indeks', () async {
      final inp = build(Sc());
      final r = hmtfAnalyze(inp);
      final s = r.active!;
      expect(r.state, HmtfState.entryConfirmed);
      final chart = inp.entryD; // chart = candle TF entry
      final ob = hmtfOverlay(chart: chart, setup: s, preset: hmtfPreset2);
      final b = await raster(ob, const Size(700, 300), x, y, 0, chart.length);
      // OB (100–101): tengah zona, jauh di kanan awal zona, di luar label
      var p = px(b, w, 450, y(100.5).round());
      expect(p[3], greaterThan(0));
      expect(p[0], greaterThan(p[1]));
      expect(p[1], greaterThan(p[2]));
      // FVG (101.2–101.8)
      p = px(b, w, 450, y(101.5).round());
      expect(p[3], greaterThan(0));
      expect(p[2], greaterThan(p[0]));
      expect(p[0], greaterThan(p[1]));
      // SL merah tepat di harga SL (garis putus-putus: cari piksel merah pada baris SL di rentang x)
      final slY = y(s.sl!.price).round();
      expect(slY, inInclusiveRange(2, 297), reason: 'SL ${s.sl!.price}');
      var red = 0;
      for (var yy = slY - 1; yy <= slY + 1; yy++) {
        for (var xx = 420; xx < 560; xx++) {
          final q = px(b, w, xx, yy);
          if (q[3] > 40 && q[0] > q[1] + 40 && q[0] > q[2] + 40) red++;
        }
      }
      expect(red, greaterThan(10), reason: 'SL ${s.sl!.price} y=$slY');
      // TP1 hijau
      final tpY = y(s.tp1!.price).round();
      expect(tpY, inInclusiveRange(2, 297), reason: 'TP ${s.tp1!.price}');
      var green = 0;
      for (var yy = tpY - 1; yy <= tpY + 1; yy++) {
        for (var xx = 420; xx < 560; xx++) {
          final q = px(b, w, xx, yy);
          if (q[3] > 40 && q[1] > q[0] + 40) green++;
        }
      }
      expect(green, greaterThan(10), reason: 'TP ${s.tp1!.price} y=$tpY');
      // sebelum awal zona OB (kiri) tidak ada isi OB
      final obX = hmtfIndexAt(chart, s.ob.t);
      expect(chart[obX].t, s.ob.t, reason: 'OB TF setup dipetakan ke candle chart dengan timestamp yang sama');
      p = px(b, w, (x(obX) - 20).round(), y(100.5).round());
      expect(p[3], 0);
    });

    test('pemetaan timestamp benar untuk chart TF berbeda (M15 vs M5)', () {
      final inp = build(Sc());
      final s = hmtfAnalyze(inp).active!;
      final i5 = hmtfIndexAt(inp.entryD, s.ob.t);
      final i15 = hmtfIndexAt(inp.setupD, s.ob.t);
      expect(inp.entryD[i5].t, s.ob.t);
      expect(inp.setupD[i15].t, s.ob.t);
      expect(i15, 20);
      expect(hmtfIndexAt(inp.setupD, s.ob.t.subtract(const Duration(days: 30))), -1);
    });

    test('MENUNGGU CHoCH: zona tergambar; Entry/SL/TP resmi null (hanya pratinjau berlabel *)', () async {
      final inp = build(Sc(choch: null, entryLen: shortLen));
      final s = hmtfAnalyze(inp).active!;
      expect(s.state, HmtfState.waitingChoch);
      final b = await raster(hmtfOverlay(chart: inp.entryD, setup: s, preset: hmtfPreset2), const Size(700, 300), x, y, 0, inp.entryD.length);
      expect(px(b, w, 450, y(100.5).round())[3], greaterThan(0)); // OB
      expect(s.entry, isNull);
      expect(s.sl, isNull);
      expect(s.preview, isNotNull);
    });

    test('MENUNGGU CHoCH: pratinjau SL/TP digambar putus-putus (berlabel *) tepat di harga rencana', () async {
      final inp = build(Sc(choch: null, entryLen: shortLen));
      final s = hmtfAnalyze(inp).active!;
      final pv = s.preview!;
      expect(pv.sl, isNotNull);
      final b = await raster(hmtfOverlay(chart: inp.entryD, setup: s, preset: hmtfPreset2), const Size(700, 300), x, y, 0, inp.entryD.length);
      final slY = y(pv.sl!.price).round();
      expect(slY, inInclusiveRange(2, 297));
      var red = 0;
      for (var yy = slY - 1; yy <= slY + 1; yy++) {
        for (var xx = 420; xx < 560; xx++) {
          final q = px(b, w, xx, yy);
          if (q[3] > 40 && q[0] > q[1] + 30 && q[0] > q[2] + 30) red++;
        }
      }
      expect(red, greaterThan(8), reason: 'SL* ${pv.sl!.price} y=$slY');
    });

    test('INVALID: digambar redup dan berlabel; label dalam batas area', () async {
      final inp = build(Sc(touch: null, choch: null, deadAt: 50));
      final s = hmtfAnalyze(inp).active!;
      expect(s.state, HmtfState.invalidated);
      final b = await raster(hmtfOverlay(chart: inp.entryD, setup: s, preset: hmtfPreset2), const Size(700, 300), x, y, 0, inp.entryD.length);
      final p = px(b, w, 450, y(100.5).round());
      expect(p[3], lessThan(60)); // redup
      expect(p[3], greaterThan(0));
    });

    test('zoom/pan: zona yang mulai setelah tepi kanan tidak digambar; label tidak keluar area', () async {
      final inp = build(Sc());
      final s = hmtfAnalyze(inp).active!;
      final obX = hmtfIndexAt(inp.entryD, s.ob.t);
      final b = await raster(hmtfOverlay(chart: inp.entryD, setup: s, preset: hmtfPreset2), const Size(700, 300), x, y, 0, obX - 1);
      expect(px(b, w, 450, y(100.5).round())[3], 0, reason: 'OB mulai setelah area terlihat');
      expect(hmtfLabelX(690, 60, 700), lessThanOrEqualTo(640));
      expect(hmtfLabelX(-5, 60, 700), 0);
    });
  });

  group('Panel', () {
    testWidgets('menampilkan preset, bias, status, alasan, rantai, parameter dan catatan bukan-sinyal', (t) async {
      final r = hmtfAnalyze(build(Sc()));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: HmtfStrip(preset: hmtfPreset2, params: const HmtfParams(), result: r, failed: const {}, stale: false, onDetail: () {}, onParams: () {})))));
      expect(find.textContaining('Preset H1 › M15 › M5'), findsOneWidget);
      expect(find.textContaining('Bias aktif H1 (struktur SMC)'), findsOneWidget);
      expect(find.textContaining('peristiwa terpisah'), findsOneWidget);
      expect(find.textContaining('ENTRY CONFIRMED'), findsOneWidget);
      expect(find.textContaining('Entry '), findsWidgets);
      expect(find.textContaining('sweepWin 20'), findsOneWidget);
      expect(find.textContaining('Bukan sinyal'), findsOneWidget);
      expect(find.text('Rincian'), findsOneWidget);
    });

    testWidgets('MENUNGGU DATA: tanpa Entry/SL/TP dan pesan gagal muat', (t) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: HmtfStrip(preset: hmtfPreset1, params: const HmtfParams(), result: null, failed: const {'4h'}, stale: false, onDetail: () {}, onParams: () {}))));
      expect(find.textContaining('MENUNGGU DATA'), findsOneWidget);
      expect(find.textContaining('H4 gagal dimuat'), findsOneWidget);
      expect(find.textContaining('Entry '), findsNothing);
    });

    testWidgets('status MENUNGGU RETEST dan INVALID tampil dengan alasan', (t) async {
      for (final c in [(Sc(touch: null, choch: null), 'MENUNGGU RETEST'), (Sc(touch: null, choch: null, deadAt: 50), 'INVALID —')]) {
        final r = hmtfAnalyze(build(c.$1));
        await t.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: HmtfStrip(preset: hmtfPreset2, params: const HmtfParams(), result: r, failed: const {}, stale: false, onDetail: () {}, onParams: () {})))));
        expect(find.textContaining(c.$2), findsOneWidget);
        expect(find.textContaining('Entry '), findsNothing);
      }
    });
  });
}
