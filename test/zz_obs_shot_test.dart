// SEMENTARA: tangkapan layar Observer (ukuran HP, font Roboto + MaterialIcons asli) dari CI. Dihapus sebelum merge.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/observer_page.dart';
import 'package:saham_teori/ui.dart';
import 'observer_test.dart' show window;

void main() {
  testWidgets('tangkapan layar Observer', (t) async {
    final root = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (fam, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      final f = File('$root/$file');
      print('FONT $fam ${f.existsSync()}');
      if (f.existsSync()) {
        final l = FontLoader(fam)..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
        await l.load();
      }
    }
    final w = window('BTCUSD', 60000);
    final close = w.m5.last.t.add(const Duration(minutes: 5));
    var now = close.add(const Duration(minutes: 2));
    final c = ObsController(clock: () => now, fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
    await c.setCode('BTCUSD');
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

    addTearDown(t.view.reset);
    await open(360, 780, const ValueKey('a'));
    await shot('1_fresh_top');
    final sc = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('HTF Alignment'), 200, scrollable: sc);
    await shot('2_h1_alignment');
    await t.scrollUntilVisible(find.textContaining('E. M5 Order Block'), 300, scrollable: sc);
    await t.tap(find.textContaining('E. M5 Order Block'));
    await t.pumpAndSettle();
    await t.drag(sc, const Offset(0, -250));
    await t.pumpAndSettle();
    await shot('3_ob_age');
    await t.scrollUntilVisible(find.textContaining('F. Simulasi'), 300, scrollable: sc);
    await t.tap(find.textContaining('F. Simulasi'));
    await t.pumpAndSettle();
    await t.drag(sc, const Offset(0, -150));
    await t.pumpAndSettle();
    await shot('4_sim_gross');
    now = close.add(const Duration(hours: 3));
    await open(360, 780, const ValueKey('b'));
    await shot('5_stale_top');
    await open(320, 568, const ValueKey('c'));
    await shot('6_small_320');
  });
}
