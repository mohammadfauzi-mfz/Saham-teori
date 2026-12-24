// SEMENTARA: tangkapan layar kartu Klasifikasi (rencana simulasi) pada 360 dan 320 px. Dihapus sebelum merge.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/obs_snapshot.dart';
import 'package:saham_teori/observer/obs_summary.dart';
import 'package:saham_teori/observer/obs_types.dart';
import 'package:saham_teori/observer/observer_page.dart';
import 'package:saham_teori/ui.dart';
import 'observer_test.dart' show window;

void main() {
  testWidgets('tangkapan layar rencana simulasi', (t) async {
    final root = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (fam, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      final f = File('$root/$file');
      if (f.existsSync()) {
        final l = FontLoader(fam)..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
        await l.load();
      }
    }
    // cari jendela data nyata dengan rencana aktif (utamakan yang punya peringatan)
    String? code;
    int? end;
    var bestW = -1;
    for (final cd in ['XAUUSD', 'BTCUSD']) {
      for (var e = 12000; e <= 66000; e += 500) {
        final s = buildObsSnapshot(window(cd, e), const ObsParams());
        if (s == null) continue;
        final x = obsPlan(s, const ObsParams(), 'A', fresh: true);
        if (x.active && x.warnings.length > bestW) {
          bestW = x.warnings.length;
          code = cd;
          end = e;
        }
      }
    }
    print('JENDELA $code $end warnings=$bestW');
    final cd = code ?? 'BTCUSD';
    final w = window(cd, end ?? 60000);
    final close = w.m5.last.t.add(const Duration(minutes: 5));
    final c = ObsController(clock: () => close.add(const Duration(minutes: 1)), fetch: (k, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
    await c.setCode(cd);
    final key = GlobalKey();
    Future<void> open(double lw, double lh, Key k) async {
      t.view.physicalSize = Size(lw * 3, lh * 3);
      t.view.devicePixelRatio = 3;
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(theme: appTheme(), home: ObserverPage(key: k, controller: c))));
      await t.pump();
    }

    Future<void> shot(String name) async {
      await t.pump();
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      late Uint8List bytes;
      await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1.5);
        bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      final s = base64Encode(bytes);
      for (var i = 0; i < s.length; i += 3000) {
        print('PNGB64 $name ${i ~/ 3000} ${s.substring(i, i + 3000 > s.length ? s.length : i + 3000)}');
      }
    }

    Future<void> toPlan(double off) async {
      final sc = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('RENCANA SIMULASI (bukan sinyal)'), 200, scrollable: sc);
      Scrollable.ensureVisible(t.element(find.text('RENCANA SIMULASI (bukan sinyal)')), alignment: 0.02, duration: Duration.zero);
      await t.pump();
      if (off != 0) {
        await t.drag(sc, Offset(0, -off));
        await t.pumpAndSettle();
      }
    }

    addTearDown(t.view.reset);
    await open(360, 780, const ValueKey('a'));
    await toPlan(0);
    await shot('360_modelA');
    await t.tap(find.text('Model C'));
    await t.pumpAndSettle();
    await toPlan(0);
    await shot('360_modelC');
    await open(320, 568, const ValueKey('b'));
    await toPlan(0);
    await shot('320_modelA_atas');
    await toPlan(330);
    await shot('320_modelA_bawah');
    await toPlan(0);
    await t.tap(find.text('Model B'));
    await t.pumpAndSettle();
    await toPlan(0);
    await shot('320_modelB');
  });
}
