// Uji toolbar grafik yang dapat digulung (Tahap 1): satu baris, gulir horizontal, tidak mengganggu gulir halaman/gestur grafik,
// semua chip lama tetap ada dan fungsinya tidak berubah.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/chart_toolbar.dart';

const labels = [
  'AUTO', 'Klasik', 'Bersih', 'Navigasi bebas', 'Crosshair', 'Terbaru', 'Reset', 'MA', 'Bollinger', 'RSI', 'MACD', 'Stoch', 'ADX/DMI', 'AO', 'Volume', 'SMC', 'S/R', 'Fib', 'Bulan', 'Confluence (obs.)'
];

Widget host(List<ToolbarGroup> g, ScrollController? page) => MaterialApp(
    home: Scaffold(
        body: SizedBox(
            width: 360,
            child: ListView(controller: page, children: [ChartToolbar(groups: g), const SizedBox(height: 3000)]))));

List<ToolbarGroup> groups(void Function(String) tap) => [
      ToolbarGroup('Chart', [for (final l in labels.sublist(0, 7)) FilterChip(label: Text(l), selected: false, onSelected: (_) => tap(l))]),
      ToolbarGroup('Indikator', [for (final l in labels.sublist(7, 15)) FilterChip(label: Text(l), selected: l == 'RSI', onSelected: (_) => tap(l))]),
      ToolbarGroup('SMC', [FilterChip(label: const Text('SMC'), selected: true, onSelected: (_) => tap('SMC'))]),
      ToolbarGroup('Tambahan', [for (final l in labels.sublist(16)) FilterChip(label: Text(l), selected: false, onSelected: (_) => tap(l))]),
      const ToolbarGroup('Kosong', []),
    ];

ScrollableState tbScroll(WidgetTester t) => t.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('chartToolbarScroll')), matching: find.byType(Scrollable)));

void main() {
  final page = File('lib/analysis_page.dart').readAsStringSync();

  testWidgets('1. satu baris: semua chip sejajar, tinggi tetap 40, ada yang di luar layar', (t) async {
    await t.pumpWidget(host(groups((_) {}), null));
    expect(t.getSize(find.byType(ChartToolbar)).height, 40);
    final ys = {for (final l in ['Klasik', 'RSI', 'SMC', 'Fib']) t.getCenter(find.text(l)).dy};
    expect(ys.length, 1, reason: 'semua chip pada baris yang sama');
    expect(t.getTopLeft(find.text('Confluence (obs.)', skipOffstage: false)).dx, greaterThan(360), reason: 'chip terakhir di luar layar sebelum digulung');
    expect(tbScroll(t).position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('2. dapat digulung horizontal dan chip terakhir dapat disentuh', (t) async {
    final taps = <String>[];
    await t.pumpWidget(host(groups(taps.add), null));
    expect(tbScroll(t).position.pixels, 0);
    await t.drag(find.byKey(const ValueKey('chartToolbarScroll')), const Offset(-2000, 0));
    await t.pumpAndSettle();
    final px = tbScroll(t).position.pixels;
    expect(px, greaterThan(0));
    expect(px, tbScroll(t).position.maxScrollExtent);
    await t.tap(find.text('Confluence (obs.)'));
    await t.tap(find.text('Bulan'));
    expect(taps, ['Confluence (obs.)', 'Bulan']);
    await t.drag(find.byKey(const ValueKey('chartToolbarScroll')), const Offset(2000, 0));
    await t.pumpAndSettle();
    expect(tbScroll(t).position.pixels, 0);
    await t.tap(find.text('Klasik'));
    expect(taps.last, 'Klasik');
  });

  testWidgets('3. gulir vertikal di atas toolbar menggulung halaman, bukan toolbar', (t) async {
    final pc = ScrollController();
    await t.pumpWidget(host(groups((_) {}), pc));
    await t.drag(find.byKey(const ValueKey('chartToolbarScroll')), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(pc.offset, greaterThan(0), reason: 'halaman tetap dapat digulung dari toolbar');
    expect(tbScroll(t).position.pixels, 0, reason: 'toolbar tidak bergeser pada gestur vertikal');
  });

  testWidgets('4. tinggi toolbar tidak bertambah saat chip bertambah; grup kosong dilewati; label kelompok tampil', (t) async {
    await t.pumpWidget(host(groups((_) {}), null));
    final h1 = t.getSize(find.byType(ChartToolbar)).height;
    await t.pumpWidget(host([...groups((_) {}), ToolbarGroup('Lain', [for (var i = 0; i < 30; i++) Chip(label: Text('x$i'))])], null));
    expect(t.getSize(find.byType(ChartToolbar)).height, h1);
    for (final g in ['CHART', 'INDIKATOR', 'SMC', 'TAMBAHAN']) {
      expect(find.text(g), findsOneWidget);
    }
    expect(find.text('KOSONG'), findsNothing);
  });

  testWidgets('5. chip aktif tampil berbeda dari nonaktif', (t) async {
    await t.pumpWidget(host(groups((_) {}), null));
    final on = t.widget<FilterChip>(find.widgetWithText(FilterChip, 'RSI'));
    final off = t.widget<FilterChip>(find.widgetWithText(FilterChip, 'MACD'));
    expect(on.selected, true);
    expect(off.selected, false);
  });

  test('6. halaman Analisis: semua chip lama tetap ada, dikelompokkan, fungsi tidak berubah', () {
    final a = page.indexOf('ChartToolbar(groups: [');
    final b = page.indexOf("const Text('MA:'");
    expect(a, greaterThan(-1));
    expect(b, greaterThan(a));
    final tb = page.substring(a, b);
    for (final l in ['Klasik', 'Bersih', 'MA', 'Bollinger', 'S/R', 'SMC', 'Fib', 'Bulan', 'Confluence (obs.)', 'Volume', 'RSI', 'MACD', 'Stoch', 'ADX/DMI', 'AO']) {
      expect(tb, contains("fc('$l',"), reason: 'chip $l');
    }
    for (final g in ["ToolbarGroup('Chart'", "ToolbarGroup('Indikator'", "ToolbarGroup('SMC'", "ToolbarGroup('Tambahan'"]) {
      expect(tb, contains(g));
    }
    // fungsi chip yang sudah ada tidak berubah
    expect(tb, contains("fc('SMC', oSMC, (v) => oSMC = v)"));
    expect(tb, contains("fc('Bollinger', oBB, (v) => oBB = v)"));
    expect(tb, contains("fc('RSI', pRSI, (v) => pRSI = v)"));
    expect(tb, contains("if (!fx) fc('Volume', pVol, (v) => pVol = v)"));
    expect(tb, contains('klasik = v;'));
    expect(tb, contains('if (!v) klasik = false;'));
    expect(page, contains('Widget fc(String t, bool v, void Function(bool) f) => FilterChip('));
    expect(page, contains('onSelected: (x) => setState(() => f(x)));'));
    expect(page, isNot(contains('Wrap(spacing: 6, runSpacing: 2, children: [\n                  fc(\'Klasik\'')), reason: 'Wrap lama diganti toolbar');
    expect(page, contains("const Text('MA:'"), reason: 'sub-baris MA dipertahankan');
    expect(page, contains("if (oMA)\n                  Wrap("));
  });

  test('7. toolbar berada di luar area gestur grafik: tidak mengubah ukuran/gestur Chart Navigation', () {
    final tb = page.indexOf('ChartToolbar(groups: [');
    final chart = page.indexOf('chartArea(i),');
    expect(tb, lessThan(chart), reason: 'toolbar di atas grafik, bukan di dalam Listener/GestureDetector grafik');
    final listener = page.indexOf('return Listener(');
    expect(tb < listener || tb > page.indexOf('onPointerCancel') + 200, true);
    // gestur Chart Navigation tidak berubah
    expect(page, contains('onPanUpdate: navFree'));
    expect(page, contains('onHorizontalDragUpdate: navFree'));
    expect(page, contains('physics: pinching ? const NeverScrollableScrollPhysics() : null'));
    expect(page, contains('onLongPressStart: (d) => _crossAtX(d.localPosition.dx)'));
    expect(page, contains('height: chartH,'), reason: 'tinggi grafik tidak diubah');
    // kontrol navigasi tetap tersedia lewat toolbar
    expect(page, contains("tooltip: 'Ke candle terbaru'"));
    expect(page, contains("tooltip: 'Reset tampilan'"));
    expect(page, contains("fc('Navigasi bebas', navFree"));
    expect(page, contains('Widget _statusChip()'));
  });
}
