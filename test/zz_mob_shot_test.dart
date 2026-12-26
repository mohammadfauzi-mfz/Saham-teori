// SEMENTARA (hanya di cabang validasi): tangkapan layar Multi OB pada data nyata XAUUSD, dicetak base64 ke log CI.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/multi_ob_view.dart';
import 'package:saham_teori/smc.dart';
import 'multi_ob_test.dart' show load;

List<MobZone> zonesOf(List<Candle> raw, String tf) {
  final closed = closedOnly(raw, tf, 'XAUUSD');
  return mobZonesOf(analyzeSmc(closed, idx: false, live: raw.last.c), closed, tf);
}

void main() {
  testWidgets('tangkapan layar Multi OB', (t) async {
    final cands = ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf'];
    for (final p in cands) {
      final f = File(p);
      // ignore: avoid_print
      print('FONT_CEK $p ada=${f.existsSync()}');
      if (!f.existsSync()) continue;
      final bytes = ByteData.view(f.readAsBytesSync().buffer);
      for (final fam in ['Roboto', 'FlutterTest', 'Ahem']) {
        final l = FontLoader(fam)..addFont(Future.value(bytes));
        await l.load();
      }
      break;
    }
    final m5all = load('XAUUSD_M5'), m15all = load('XAUUSD_M15');
    // cari jendela nyata: ada irisan searah M15 x M5 yang mulai di 120 candle terakhir dan berada di rentang harga yang terlihat
    int? pick;
    late List<Candle> m5s, m15s;
    late List<MobZone> z15, z5;
    late List<MobOverlap> ovs;
    for (var e = m5all.length - 200; e > 20000 && pick == null; e -= 37) {
      final a = m5all.sublist(e - 3000, e);
      final endT = a.last.t.add(const Duration(minutes: 5));
      final b0 = [for (final c in m15all) if (!c.t.add(const Duration(minutes: 15)).isAfter(endT)) c];
      if (b0.length < 3000) continue;
      final b = b0.sublist(b0.length - 3000);
      final zz5 = zonesOf(a, '5m'), zz15 = zonesOf(b, '15m');
      final o = mobOverlaps(zz15, zz5);
      final vis = a.sublist(a.length - 150);
      final lo = vis.map((c) => c.l).reduce(math.min), hi = vis.map((c) => c.h).reduce(math.max);
      final rng = hi - lo;
      final good = [for (final x in o) if (!x.t.isBefore(vis[30].t) && x.lo >= lo + rng * 0.1 && x.hi <= hi - rng * 0.1 && (x.hi - x.lo) > rng * 0.03) x];
      if (good.isNotEmpty && zz15.length >= 2 && zz5.length >= 2) {
        pick = e;
        m5s = a;
        m15s = b;
        z15 = zz15;
        z5 = zz5;
        ovs = good;
      }
    }
    expect(pick, isNotNull, reason: 'tidak ada jendela dengan irisan yang terlihat');
    // ignore: avoid_print
    print('SHOT_E $pick M15=${z15.length} M5=${z5.length} irisan_terlihat=${ovs.length} dari=${ovs.first.lo}-${ovs.first.hi} ${ovs.first.bull ? 'bullish' : 'bearish'} sejak=${ovs.first.t}');

    t.view.physicalSize = const Size(1080, 1900);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);

    Future<void> shot(String name, bool on, int count, int offset) async {
      final key = GlobalKey();
      final smc = analyzeSmc(closedOnly(m5s, '5m', 'XAUUSD'), idx: false, live: m5s.last.c);
      final ind = Indicators(m5s);
      final ov = on ? multiObOverlay(chart: m5s, z1: z15, z2: z5, overlaps: mobOverlaps(z15, z5), tf1: '15m', tf2: '5m') : null;
      final s15 = MobSource('15m', m15s, m15s, null, z15, DateTime.now()), s5 = MobSource('5m', m5s, m5s, null, z5, DateTime.now());
      await t.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(useMaterial3: true).copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto')),
              home: Scaffold(
                  body: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('XAUUSD • M5 • ${on ? 'Multi OB ON' : 'Multi OB OFF'}  (render CI, data nyata)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, children: [
                          FilterChip(label: const Text('Multi OB', style: TextStyle(fontSize: 12)), selected: on, visualDensity: VisualDensity.compact, onSelected: (_) {}),
                          if (on) ...[
                            const Chip(visualDensity: VisualDensity.compact, label: Text('OB1: 15 mnt', style: TextStyle(fontSize: 12, color: mobTeal))),
                            const Chip(visualDensity: VisualDensity.compact, label: Text('OB2: 5 mnt', style: TextStyle(fontSize: 12, color: mobBlue))),
                          ],
                        ]),
                        if (on) MobStrip(tf1: '15m', tf2: '5m', s1: s15, s2: s5, overlaps: ovs.length),
                        const SizedBox(height: 8),
                        SizedBox(
                            height: 420,
                            width: double.infinity,
                            child: ClipRect(child: CustomPaint(painter: PricePainter(d: m5s, ind: ind, count: count, offset: offset, smc: smc, oSMC: true, overlay: ov)))),
                      ]))))));
      await t.pump();
      late Uint8List bytes;
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1.0);
        bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      final s = base64Encode(bytes);
      for (var i = 0; i < s.length; i += 3000) {
        print('PNGB64 $name ${i ~/ 3000} ${s.substring(i, i + 3000 > s.length ? s.length : i + 3000)}');
      }
    }

    await shot('1_off', false, 150, 0);
    await shot('2_on', true, 150, 0);
    await shot('3_on_zoom_pan', true, 70, 25);
  });
}
