// SEMENTARA: tangkapan layar tab Observer dari CI (dicetak sebagai base64 di log). Dihapus sebelum merge.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/observer_page.dart';
import 'package:saham_teori/ui.dart';
import 'observer_test.dart' show window, load;

void main() {
  testWidgets('tangkapan layar Observer', (t) async {
    for (final p in ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf']) {
      final f = File(p);
      if (f.existsSync()) {
        final l = FontLoader('Roboto')..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
        await l.load();
        break;
      }
    }
    var end = 30000;
    final c = ObsController(fetch: (code, iv) async {
      final w = window(code, end);
      return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
    });
    for (final e in [12000, 17000, 22000, 26000, 30000, 34000, 38000, 42000, 46000, 50000, 54000, 58000, 62000, 66000]) {
      end = e;
      await c.load();
    }
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(theme: appTheme(), home: ObserverPage(controller: c))));
    await t.pump();
    Future<void> shot(String name) async {
      await t.pump();
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      late Uint8List bytes;
      await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 1.0);
        bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      final s = base64Encode(bytes);
      for (var i = 0; i < s.length; i += 3000) {
        print('PNGB64 $name ${i ~/ 3000} ${s.substring(i, i + 3000 > s.length ? s.length : i + 3000)}');
      }
    }

    await shot('1_top');
    final sc = find.byType(Scrollable).first;
    for (final (name, title) in [('2_poi', 'B. M15 POI'), ('3_ob', 'E. M5 Order Block'), ('4_sim', 'F. Simulasi'), ('5_log', 'G. Historical'), ('6_stat', 'H. Statistical')]) {
      await t.scrollUntilVisible(find.textContaining(title), 200, scrollable: sc);
      await t.tap(find.textContaining(title).first);
      await t.pumpAndSettle();
      await t.drag(sc, const Offset(0, -150));
      await t.pumpAndSettle();
      await shot(name);
    }
  });
}
