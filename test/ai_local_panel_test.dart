// Widget test Tahap 4. Fixture deterministik; tidak ada jaringan. Membuktikan perilaku tampilan, bukan kemampuan prediksi.
import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/ai/ai_local.dart';
import 'package:saham_teori/ai/ai_local_panel.dart';
import 'package:saham_teori/ai/ai_models.dart';

final _t = DateTime.utc(2026, 12, 1, 10, 0);
final _gen = DateTime.utc(2026, 12, 1, 10, 20);
const _ind = AiIndicators(ma20: 103, rsi: 40, macd: -1.0, macdSig: -0.5, macdHist: -0.5, bbMid: 103, atr: 2);
const _supply = AiZone('OB', false, 101.0, 102.0, 0, 'fresh', null);
AiEvalRef _ev({List<AiHtf>? htf}) => AiEvalRef('MENUNGGU ZONA', 55, 'Sedang', htf ?? const [AiHtf('1h', -1, -1, false)], '5m', null, const [], const []);

AiSnapshot snap({
  String id = 'ID-1',
  String code = 'XAUUSD',
  String tf = '15m',
  AiValidity validity = AiValidity.valid,
  List<String> issues = const [],
  double price = 101.5,
  AiCandle? last,
  bool noEval = false,
  AiEvalRef? ev,
}) =>
    AiSnapshot(
      snapshotId: id, instrument: code, timeframe: tf, dataSource: 'Deriv', calculationVersion: aiCalcVersion,
      candleTimestamp: _t, generatedAt: _gen, validity: validity, issues: issues, candleCount: 300,
      lastCandle: last ?? AiCandle(_t, 100.5, 101.6, 100.4, 101.5), indicators: _ind, trend: -1, trendMajor: -1, price: price, atr: 2,
      zones: const [_supply], zonesTotal: 1, breaks: const [AiBreak('CHoCH', false, 103.0, null)],
      setup: const AiSetupRef(false, 'OB', 101, 102, 101.5, 103, 98, 96, 2.5, false, true, 'n'),
      eval: noEval ? null : (ev ?? _ev()), decision: const AiDecisionRef('TUNGGU', 'alasan', 1, []),
    );

Future<void> host(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(800, 9000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: SingleChildScrollView(child: w))));
}

Widget sec(String? id, AiSnapshot Function() b, {AiLocalResult Function(AiSnapshot)? ev}) =>
    AiLocalSection(identity: id, buildSnapshot: b, evaluate: ev ?? evaluateAiLocal);

Future<void> analyze(WidgetTester t) async {
  await t.tap(find.text('ANALISIS LOKAL'));
  await t.pump(const Duration(milliseconds: 300));
  await t.pumpAndSettle();
}

Iterable<String> allTexts(WidgetTester t) => t.widgetList<Text>(find.byType(Text)).map((e) => e.data ?? e.textSpan?.toPlainText() ?? '');

void main() {
  testWidgets('1. tombol ANALISIS LOKAL tampil', (t) async {
    await host(t, sec('A', () => snap()));
    expect(find.text('ANALISIS LOKAL'), findsOneWidget);
    expect(find.textContaining('Snapshot ID'), findsNothing); // belum ada hasil sebelum ditekan
  });

  testWidgets('tombol nonaktif bila data belum siap (identity null)', (t) async {
    await host(t, sec(null, () => snap()));
    final b = t.widget<FilledButton>(find.byType(FilledButton));
    expect(b.onPressed, isNull);
    expect(find.textContaining('Data belum siap'), findsOneWidget);
  });

  testWidgets('2. evaluasi berjalan hanya saat tombol ditekan', (t) async {
    var n = 0;
    await host(t, sec('A', () => snap(), ev: (s) { n++; return evaluateAiLocal(s); }));
    await t.pump(const Duration(seconds: 5));
    expect(n, 0);
    await analyze(t);
    expect(n, 1);
    await t.pump(const Duration(seconds: 5));
    expect(n, 1); // tidak berulang otomatis
  });

  testWidgets('3. hasil valid tampil: ringkasan, snapshot id, validitas, kesiapan', (t) async {
    await host(t, sec('A', () => snap()));
    await analyze(t);
    expect(find.text('Ringkasan: XAUUSD 15m'), findsOneWidget);
    expect(find.text('Snapshot ID: ID-1'), findsOneWidget);
    expect(find.text('Validitas data: VALID'), findsOneWidget);
    expect(find.textContaining('Candle close terakhir: 2026-12-01 10:00:00 UTC'), findsOneWidget);
    expect(find.textContaining('Waktu analisis: 2026-12-01 10:20:00 UTC'), findsOneWidget);
    expect(find.text('Market Trend: BEARISH'), findsOneWidget);
    expect(find.textContaining('SMC Structure:'), findsOneWidget);
  });

  testWidgets('4. status invalid -> ANALYSIS UNAVAILABLE', (t) async {
    await host(t, sec('A', () => snap(validity: AiValidity.invalid, issues: ['OHLC rusak'])));
    await analyze(t);
    expect(find.text('ANALYSIS UNAVAILABLE'), findsWidgets);
    expect(find.textContaining('Market Trend'), findsNothing);
    expect(find.text('• OHLC rusak'), findsOneWidget);
  });

  testWidgets('5. status stale tidak menampilkan kesimpulan market', (t) async {
    await host(t, sec('A', () => snap(validity: AiValidity.stale, issues: ['data lama'])));
    await analyze(t);
    expect(find.textContaining('STALE'), findsWidgets);
    expect(find.textContaining('TIDAK ADA (data stale)'), findsOneWidget);
    final txt = allTexts(t).join('\n');
    expect(txt.contains('BULLISH') || txt.contains('BEARISH') || txt.contains('INSIDE ZONE'), isFalse);
    expect(find.textContaining('Market Trend'), findsNothing);
    expect(find.textContaining('Referensi existing'), findsNothing);
  });

  testWidgets('6. partial: info tersedia + missing data', (t) async {
    await host(t, sec('A', () => snap(validity: AiValidity.partial, issues: ['evaluasi setup (SetupEval) tidak tersedia'], noEval: true)));
    await analyze(t);
    expect(find.text('ANALYSIS INCOMPLETE'), findsOneWidget);
    expect(find.text('Market Trend: BEARISH'), findsOneWidget); // bagian yang tersedia tetap tampil
    expect(find.textContaining('Data tidak tersedia'), findsOneWidget);
    expect(find.text('• evaluasi setup (SetupEval) tidak tersedia'), findsOneWidget);
    expect(find.text('Multi-Timeframe: UNAVAILABLE'), findsOneWidget);
  });

  testWidgets('7. INSIDE ZONE ditampilkan tepat', (t) async {
    await host(t, sec('A', () => snap()));
    await analyze(t);
    expect(find.text('Zone Context: INSIDE ZONE'), findsOneWidget);
    expect(find.textContaining('supply (bearish) OB 101.0–102.0'), findsOneWidget);
    expect(find.textContaining('BUKAN sinyal entry'), findsOneWidget);
  });

  testWidgets('8. ZONE EXIT AFTER TOUCH menampilkan peringatan geometri OHLC', (t) async {
    await host(t, sec('A', () => snap(price: 100.2, last: AiCandle(_t, 100.4, 101.5, 100.0, 100.2))));
    await analyze(t);
    expect(find.text('Zone Context: ZONE EXIT AFTER TOUCH'), findsOneWidget);
    expect(find.textContaining('hanya berdasarkan geometri OHLC candle terakhir. BUKAN bukti rejection atau displacement LTF yang terkonfirmasi'), findsOneWidget);
    expect(find.text('POTENTIAL SETUP'), findsNothing);
  });

  testWidgets('9. momentum menampilkan indikator individual + diagnostik', (t) async {
    await host(t, sec('A', () => snap()));
    await analyze(t);
    for (final k in ['• RSI', '• MACD', 'MA20', 'Bollinger']) {
      expect(find.textContaining(k), findsWidgets, reason: k);
    }
    expect(find.textContaining('Diagnostik:'), findsOneWidget);
    expect(find.textContaining('bukan gate kesiapan'), findsOneWidget);
    expect(allTexts(t).any((e) => e.toUpperCase().contains('MOMENTUM STRONG')), isFalse);
    expect(find.textContaining('Momentum: SUPPORTIVE'), findsOneWidget);
  });

  testWidgets('10. MTF conflict ditampilkan', (t) async {
    await host(t, sec('A', () => snap(ev: _ev(htf: const [AiHtf('1h', 1, 1, false), AiHtf('4h', -1, -1, false)]))));
    await analyze(t);
    expect(find.text('Multi-Timeframe: CONFLICT'), findsOneWidget);
    expect(find.textContaining('Konflik antar-timeframe'), findsOneWidget);
    expect(find.text('LTF UNKNOWN'), findsOneWidget);
  });

  testWidgets('11. setup readiness sama dengan hasil evaluator', (t) async {
    for (final s in [snap(), snap(price: 100.2, last: AiCandle(_t, 100.4, 101.5, 100.0, 100.2)), snap(validity: AiValidity.partial, noEval: true)]) {
      await host(t, sec('A', () => s));
      await analyze(t);
      expect(find.text(evaluateAiLocal(s).readiness.label), findsWidgets);
    }
  });

  testWidgets('12. Decision & skor existing tampil terpisah dan tidak diubah', (t) async {
    await host(t, sec('A', () => snap()));
    await analyze(t);
    expect(find.textContaining('Referensi existing'), findsOneWidget);
    expect(find.text('Decision: TUNGGU'), findsOneWidget);
    expect(find.text('SetupEval.score: 55'), findsOneWidget);
    expect(find.textContaining('Setup existing (Smc.setup existing (disalin)): entry 101.5, SL 103.0, TP1 98.0, TP2 96.0, RR 2.5'), findsOneWidget);
  });

  testWidgets('13. tidak ada label BUY/SELL baru', (t) async {
    await host(t, sec('A', () => snap()));
    await analyze(t);
    for (final e in allTexts(t)) {
      expect(e.trim(), isNot(anyOf('BUY', 'SELL', 'AI BUY', 'AI SELL', 'MASUK BUY', 'MASUK SELL')));
      expect(e.contains('AI BUY') || e.contains('AI SELL'), isFalse);
    }
    final src = File('lib/ai/ai_local_panel.dart').readAsStringSync();
    expect(RegExp(r'\b(BUY|SELL)\b').hasMatch(src), isFalse);
  });

  testWidgets('14. ganti instrumen membersihkan hasil lama', (t) async {
    await host(t, sec('XAUUSD|15m|1|300', () => snap(id: 'ID-X')));
    await analyze(t);
    expect(find.text('Snapshot ID: ID-X'), findsOneWidget);
    await host(t, sec('BTCUSD|15m|1|300', () => snap(id: 'ID-B', code: 'BTCUSD')));
    expect(find.textContaining('Snapshot ID'), findsNothing);
    expect(find.textContaining('XAUUSD'), findsNothing);
    expect(find.textContaining('dibersihkan'), findsOneWidget);
  });

  testWidgets('15. ganti timeframe membersihkan hasil lama', (t) async {
    await host(t, sec('XAUUSD|15m|1|300', () => snap(id: 'ID-15')));
    await analyze(t);
    expect(find.text('Ringkasan: XAUUSD 15m'), findsOneWidget);
    await host(t, sec('XAUUSD|1h|1|300', () => snap(id: 'ID-60', tf: '1h')));
    expect(find.textContaining('Ringkasan'), findsNothing);
    expect(find.textContaining('dibersihkan'), findsOneWidget);
  });

  testWidgets('16. snapshot lama tidak tampil sebagai terbaru (candle baru / data loading)', (t) async {
    var id = 'ID-OLD';
    await host(t, sec('XAUUSD|15m|100|300', () => snap(id: id)));
    await analyze(t);
    expect(find.text('Snapshot ID: ID-OLD'), findsOneWidget);
    // candle baru: identitas berubah -> hasil lama hilang
    id = 'ID-NEW';
    await host(t, sec('XAUUSD|15m|101|300', () => snap(id: id)));
    expect(find.text('Snapshot ID: ID-OLD'), findsNothing);
    await analyze(t);
    expect(find.text('Snapshot ID: ID-NEW'), findsOneWidget);
    expect(find.text('Snapshot ID: ID-OLD'), findsNothing);
    // data sedang dimuat (identity null): hasil hilang dan tombol nonaktif
    await host(t, sec(null, () => snap(id: 'ID-X')));
    expect(find.textContaining('Snapshot ID'), findsNothing);
  });

  testWidgets('17. tidak ada jaringan/timer/proses latar di kode tampilan', (t) async {
    for (final f in ['lib/ai/ai_local_panel.dart', 'lib/ai/ai_local.dart', 'lib/ai/ai_data_adapter.dart']) {
      final src = File(f).readAsStringSync();
      for (final w in ['dart:io', 'package:http', 'WebSocket', 'deriv.dart', 'Timer', 'AlarmManager', 'flutter_background_service', 'Notification', 'SharedPreferences']) {
        expect(src.contains(w), isFalse, reason: '$f memakai $w');
      }
    }
    final page = File('lib/analysis_page.dart').readAsStringSync();
    final block = page.substring(page.indexOf('Widget aiLocalSection()'), page.indexOf('Widget decisionBanner('));
    for (final w in ['fetchCandles', 'mergeRecent', 'analyzeSmc(', 'Indicators(', 'evaluateSetup(', 'decide(', 'recommend(', 'http', 'Timer']) {
      expect(block.contains(w), isFalse, reason: 'aiLocalSection memakai $w');
    }
  });

  testWidgets('18. tekan cepat berulang tidak menjalankan analisis bersamaan', (t) async {
    var n = 0;
    await host(t, sec('A', () => snap(), ev: (s) { n++; return evaluateAiLocal(s); }));
    final b = find.text('ANALISIS LOKAL');
    await t.tap(b);
    await t.tap(b);
    await t.tap(b);
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(n, 1);
  });

  testWidgets('galat internal ditangani: ANALYSIS UNAVAILABLE, tanpa crash', (t) async {
    await host(t, sec('A', () => snap(), ev: (s) => throw StateError('x')));
    await analyze(t);
    expect(find.textContaining('ANALYSIS UNAVAILABLE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
