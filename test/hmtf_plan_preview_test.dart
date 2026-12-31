// PRATINJAU rencana Entry/SL/TP Hybrid MTF (MENUNGGU RETEST / MENUNGGU CHoCH): berlabel, bukan entry, tidak mengubah level terkonfirmasi.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

import 'hmtf_engine_test.dart' hide main;

int shortFor(HmtfPreset p) => 25 * ivDur(p.setupTf).inMinutes ~/ ivDur(p.entryTf).inMinutes + 100;

void main() {
  for (final p in hmtfPresets) {
    group('Pratinjau ${p.name}', () {
      test('MENUNGGU RETEST: pratinjau ada; Entry/SL/TP resmi tetap null', () {
        final r = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null)));
        expect(r.state, HmtfState.waitingRetest);
        final s = r.active!;
        expect(s.entry, isNull);
        expect(s.sl, isNull);
        expect(s.tp1, isNull);
        expect(s.confirmedT, isNull);
        final v = s.preview!;
        expect(v.zoneLo, s.ob.lo);
        expect(v.zoneHi, s.ob.hi);
        expect(v.entry!.price, s.ob.hi, reason: 'bullish: referensi di sisi dekat (atas) OB');
        expect(v.sl!.price, lessThan(s.ob.lo!), reason: 'SL di luar sisi jauh OB');
        expect(v.sl!.price, lessThan(v.entry!.price));
        if (v.tp1 != null) {
          expect(v.tp1!.price, greaterThan(v.entry!.price));
          expect(v.rr!, greaterThanOrEqualTo(1.0));
        }
        expect(v.entry!.basis, contains('PRATINJAU'));
      });
      test('MENUNGGU CHoCH: pratinjau ada; resmi null', () {
        final s = hmtfAnalyze(build(Sc(preset: p, choch: null, entryLen: shortFor(p)))).active!;
        expect(s.state, HmtfState.waitingChoch);
        expect(s.preview, isNotNull);
        expect(s.entry, isNull);
        expect(s.sl, isNull);
      });
      test('ENTRY CONFIRMED: tanpa pratinjau, level resmi seperti sebelumnya', () {
        final s = hmtfAnalyze(build(Sc(preset: p))).active!;
        expect(s.state, HmtfState.entryConfirmed);
        expect(s.preview, isNull);
        expect(s.entry, isNotNull);
        expect(s.sl, isNotNull);
      });
      test('INVALID: rencana tetap ada, ditandai DIBATALKAN; tanpa setup/data: tanpa pratinjau', () {
        final inv = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null, deadAt: 50))).active!;
        expect(inv.state, HmtfState.invalidated);
        expect(inv.preview, isNotNull);
        expect(inv.entry, isNull);
        expect(hmtfPreviewText(inv, p), contains('RENCANA DIBATALKAN (INVALID'));
        expect(hmtfPreviewText(inv, p), isNot(contains('PRATINJAU')));
        final nosetup = hmtfAnalyze(build(Sc(preset: p, withSweep: false)));
        expect(nosetup.active, isNull);
        final i = build(Sc(preset: p, touch: null, choch: null));
        final st = hmtfAnalyze(HmtfInput(i.code, p, i.params, i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, i.entryS, staleTfs: [p.entryTf]));
        expect(st.state, HmtfState.waitingData);
        expect(st.active, isNull);
      });
      test('pratinjau tidak mengubah hasil resmi: ID/rantai sama dan pratinjau berubah deterministik', () {
        final a = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null))).active!;
        final b = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null))).active!;
        expect(a.id, b.id);
        expect(a.preview!.sl!.price, b.preview!.sl!.price);
        expect(a.preview!.entry!.price, b.preview!.entry!.price);
      });
      testWidgets('panel menampilkan PRATINJAU berlabel dan tidak menulis ENTRY CONFIRMED', (t) async {
        final r = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null)));
        await t.pumpWidget(MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: HmtfStrip(preset: p, params: const HmtfParams(), result: r, failed: const {}, stale: false, onDetail: () {}, onParams: () {})))));
        final tx = t.widgetList<Text>(find.byType(Text)).map((e) => e.textSpan?.toPlainText() ?? e.data ?? '').toList();
        final line = tx.firstWhere((x) => x.startsWith('PRATINJAU rencana'));
        expect(line, contains('BUKAN entry'));
        expect(line, contains('area entry OB'));
        expect(line, contains('SL*'));
        expect(tx.any((x) => x.contains('ENTRY CONFIRMED')), isFalse);
        expect(tx.any((x) => x.startsWith('Entry ') && !x.startsWith('Entry*')), isFalse, reason: 'tidak ada baris Entry resmi');
      });
    });
  }

  testWidgets('rincian: bagian pratinjau berlabel * dan basis PRATINJAU', (t) async {
    final p = hmtfPreset2;
    final r = hmtfAnalyze(build(Sc(preset: p, touch: null, choch: null)));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showHmtfDetail(c, p, const HmtfParams(), r), child: const Text('buka'))))));
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.textContaining('PRATINJAU rencana', findRichText: true), findsWidgets);
    expect(find.textContaining('SL*', findRichText: true), findsWidgets);
    expect(find.textContaining('Level (referensi, bukan order)', findRichText: true), findsNothing);
  });

  test('isolasi: pratinjau hanya di lib/hmtf (levels hanya menambah parameter opsional)', () {
    final lv = File('lib/hmtf/hmtf_levels.dart').readAsStringSync();
    expect(lv.contains('entryOverride'), isTrue);
    expect(File('lib/analysis_page.dart').readAsStringSync().contains('preview'), isFalse);
  });
}
