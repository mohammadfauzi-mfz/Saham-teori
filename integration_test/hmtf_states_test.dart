// SEMENTARA (cabang validasi): tampilan panel + overlay untuk status hasil revisi, dengan font asli di emulator.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_overlay.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

import '../test/hmtf_engine_test.dart' hide main;

class _P extends CustomPainter {
  final HmtfInput inp;
  final HmtfSetup s;
  _P(this.inp, this.s);
  @override
  void paint(Canvas c, Size size) {
    final d = inp.entryD;
    const st = 40, end = 260;
    double x(int i) => 8 + (i - st) * (size.width - 60) / (end - st);
    double y(double p) => size.height - 10 - (p - 96) * (size.height - 20) / 12;
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B1220));
    final path = Path();
    for (var i = st; i < end && i < d.length; i++) {
      final px = x(i), py = y(d[i].c);
      i == st ? path.moveTo(px, py) : path.lineTo(px, py);
    }
    c.drawPath(path, Paint()..color = Colors.white54..style = PaintingStyle.stroke);
    hmtfOverlay(chart: d, setup: s, preset: inp.preset)(c, size, x, y, st, end);
  }

  @override
  bool shouldRepaint(_) => false;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('status hasil revisi', (t) async {
    final ok = build(Sc());
    final inv = build(Sc(deadAt: 110));
    final flip = build(Sc(biasFlipAfter: true));
    final rOk = hmtfAnalyze(ok), rInv = hmtfAnalyze(inv), rFlip = hmtfAnalyze(flip);
    expect(rInv.active!.invalidatedAfterEntry, isTrue);
    Widget strip(HmtfResult? r, {Set<String> failed = const {}, Map<String, String> errors = const {}, String? retry, bool exh = false}) => HmtfStrip(
        preset: hmtfPreset2, params: const HmtfParams(), result: r, failed: failed, errors: errors, retryInfo: retry, exhausted: exh, onRetry: () {}, stale: false, onDetail: () {}, onParams: () {});
    Widget page(List<Widget> kids) => MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: Column(children: kids)))));
    var converted = false;
    Future<void> shot(String n) async {
      if (!converted) {
        await binding.convertFlutterSurfaceToImage();
        converted = true;
      }
      await t.pump(const Duration(milliseconds: 500));
      await binding.takeScreenshot(n);
    }

    await t.pumpWidget(page([strip(rOk), const SizedBox(height: 8), strip(rInv)]));
    await shot('r1_entry_confirmed_vs_invalidated_panel');
    await t.pumpWidget(page([strip(rFlip)]));
    await shot('r2_bias_flip_after_confirm_panel');
    await t.pumpWidget(page([
      strip(hmtfAnalyze(HmtfInput('BTCUSD', hmtfPreset2, const HmtfParams(), const [], const [], const [], null, null, null)),
          failed: {'60m', '5m'},
          errors: {'60m': 'Exception: You have reached the rate limit for ticks_history_expensive.', '5m': 'Exception: You have reached the rate limit for ticks_history_expensive.'},
          retry: 'H1: percobaan 2/5 gagal, otomatis ulang ±95 dtk • M5: percobaan 2/5 gagal, otomatis ulang ±95 dtk'),
      const SizedBox(height: 8),
      strip(hmtfAnalyze(HmtfInput('BTCUSD', hmtfPreset2, const HmtfParams(), const [], const [], const [], null, null, null)),
          failed: {'60m', '5m'}, errors: {'60m': 'Exception: rate limit', '5m': 'Exception: rate limit'}, retry: 'H1: berhenti setelah 5 percobaan • M5: berhenti setelah 5 percobaan', exh: true),
    ]));
    await shot('r3_rate_limit_retry_panel');
    for (final c in [(inv, rInv, 'r4_chart_invalidated_after_entry'), (ok, rOk, 'r5_chart_entry_confirmed')]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 380, height: 300, child: CustomPaint(painter: _P(c.$1, c.$2.active!)))))));
      await shot(c.$3);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
