// SEMENTARA: tangkapan layar blok Hierarchical OB Evaluation. Dihapus sebelum merge.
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
import 'package:saham_teori/observer/obs_types.dart';
import 'package:saham_teori/observer/observer_page.dart';
import 'package:saham_teori/ui.dart';
import 'observer_test.dart' show window;

void main() {
  testWidgets('tangkapan layar hierarki', (t) async {
    final root = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (fam, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      final f = File('$root/$file');
      if (f.existsSync()) {
        final l = FontLoader(fam)..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
        await l.load();
      }
    }
    final found = <String, (String, int)>{};
    for (final cd in ['XAUUSD', 'BTCUSD']) {
      for (var e = 12000; e <= 66000; e += 1500) {
        final h = buildObsSnapshot(window(cd, e), const ObsParams())?.hier;
        if (h != null) found.putIfAbsent(h.status, () => (cd, e));
      }
    }
    print('JENDELA $found');
    final key = GlobalKey();
    Future<void> run(String status, double lw, double lh, String name, {bool detail = false}) async {
      final f = found[status];
      if (f == null) return;
      final w = window(f.$1, f.$2);
      final close = w.m5.last.t.add(const Duration(minutes: 5));
      final c = ObsController(clock: () => close.add(const Duration(minutes: 1)), fetch: (k, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode(f.$1);
      t.view.physicalSize = Size(lw * 3, lh * 3);
      t.view.devicePixelRatio = 3;
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(theme: appTheme(), home: ObserverPage(key: ValueKey(name), controller: c))));
      await t.pump();
      final sc = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('HIERARCHICAL OB EVALUATION'), 200, scrollable: sc);
      Scrollable.ensureVisible(t.element(find.text('HIERARCHICAL OB EVALUATION')), alignment: 0.02, duration: Duration.zero);
      await t.pump();
      if (detail) {
        final d = find.textContaining('Rincian kriteria OB M5');
        if (d.evaluate().isNotEmpty) {
          await t.ensureVisible(d.first);
          await t.tap(d.first);
          await t.pumpAndSettle();
        }
        final d2 = find.textContaining('Rincian kriteria OB M15');
        if (d2.evaluate().isNotEmpty) {
          await t.ensureVisible(d2.first);
          await t.tap(d2.first);
          await t.pumpAndSettle();
        }
        Scrollable.ensureVisible(t.element(find.text('HIERARCHICAL OB EVALUATION')), alignment: 0.02, duration: Duration.zero);
        await t.pump();
      }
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
    await run('M15 FALLBACK', 360, 780, '360_fallback', detail: true);
    await run('M5 FIRST', 360, 780, '360_m5first');
    await run('WAITING', 320, 568, '320_waiting', detail: true);
  });
}
