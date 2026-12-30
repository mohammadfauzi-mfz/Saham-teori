// Bias "tidak diketahui" saat MENUNGGU DATA (berbeda dari Netral hasil hitung) dan validasi konteks internal HmtfResult.withHistory.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

import 'hmtf_engine_test.dart' hide main;

HmtfInput withCode(HmtfInput i, String code, {List<String> stale = const []}) =>
    HmtfInput(code, i.preset, i.params, i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, i.entryS, staleTfs: stale);

HmtfInput neutral(HmtfPreset p) {
  final i = build(Sc(preset: p));
  return HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, i.entryD, fakeSmc(), i.setupS, i.entryS);
}

Future<List<String>> panelTexts(WidgetTester t, HmtfPreset p, HmtfResult? r, {bool stale = false}) async {
  await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: HmtfStrip(preset: p, params: const HmtfParams(), result: r, failed: const {}, stale: stale, onDetail: () {}, onParams: () {})))));
  return t.widgetList<Text>(find.byType(Text)).map((e) => e.textSpan?.toPlainText() ?? e.data ?? '').toList();
}

void main() {
  for (final p in hmtfPresets) {
    group('Bias ${p.name}', () {
      test('Netral dihitung dari data lengkap: biasKnown true, nama Netral', () {
        final r = hmtfAnalyze(neutral(p));
        expect(r.state, HmtfState.waitingSetup);
        expect(r.bias, 0);
        expect(r.biasKnown, isTrue);
        expect(r.biasName, 'Netral');
      });
      test('Bullish/Bearish dihitung tetap benar', () {
        final r = hmtfAnalyze(build(Sc(preset: p)));
        expect(r.biasKnown, isTrue);
        expect(r.biasName, 'Bullish');
        expect(hmtfAnalyze(build(Sc(preset: p, bull: false, chochBullFlag: false))).biasName, 'Bearish');
      });
      test('data tidak lengkap => MENUNGGU DATA, bias tidak diketahui (bukan Netral)', () {
        final i = build(Sc(preset: p));
        final empty = HmtfInput(i.code, p, i.params, const [], const [], const [], null, null, null);
        final r = hmtfAnalyze(empty);
        expect(r.state, HmtfState.waitingData);
        expect(r.biasKnown, isFalse);
        expect(r.biasName, 'Tidak diketahui (data tertahan)');
        expect(r.biasName, isNot('Netral'));
      });
      for (final tf in {p.biasTf, p.setupTf, p.entryTf}) {
        test('TF ${tfLabelH(tf)} stale => bias tidak diketahui; bias sebelumnya tidak dipakai', () {
          final r = hmtfAnalyze(withCode(build(Sc(preset: p)), 'XAUUSD', stale: [tf]));
          expect(r.state, HmtfState.waitingData);
          expect(r.biasKnown, isFalse);
          expect(r.biasName, 'Tidak diketahui (data tertahan)');
          expect(r.biasEvent, isNull);
          expect(r.bias, 0);
        });
      }
      testWidgets('panel: MENUNGGU DATA => "Tidak diketahui (data tertahan)", tanpa kata Netral; Netral hitung => dilabeli data lengkap', (t) async {
        final stale = hmtfAnalyze(withCode(build(Sc(preset: p)), 'XAUUSD', stale: [p.entryTf]));
        var tx = await panelTexts(t, p, stale, stale: true);
        final line = tx.firstWhere((x) => x.startsWith('Bias aktif'));
        expect(line, contains('Tidak diketahui (data tertahan)'));
        expect(line, isNot(contains('Netral')));
        expect(line, isNot(contains('sejak')));
        final nl = hmtfAnalyze(neutral(p));
        tx = await panelTexts(t, p, nl);
        final l2 = tx.firstWhere((x) => x.startsWith('Bias aktif'));
        expect(l2, contains('Netral (dihitung dari data lengkap)'));
        expect(l2, isNot(contains('Tidak diketahui')));
        final bull = hmtfAnalyze(build(Sc(preset: p)));
        tx = await panelTexts(t, p, bull);
        expect(tx.firstWhere((x) => x.startsWith('Bias aktif')), contains('Bullish'));
        tx = await panelTexts(t, p, null);
        expect(tx.firstWhere((x) => x.startsWith('Bias aktif')), contains('…'));
      });
    });
  }

  group('withHistory menolak konteks lain (pemanggilan langsung)', () {
    HmtfResult valid(HmtfPreset p, String code, {double obLo = 100}) => hmtfAnalyze(withCode(build(Sc(preset: p, obLo: obLo)), code));
    HmtfResult stale(HmtfPreset p, String code) => hmtfAnalyze(withCode(build(Sc(preset: p)), code, stale: [p.entryTf]));

    test('konteks sama: riwayat disalin utuh', () {
      for (final p in hmtfPresets) {
        for (final c in ['XAUUSD', 'BTCUSD']) {
          final v = valid(p, c);
          final h = stale(p, c).withHistory(v);
          expect(h.history.length, 1, reason: '$c ${p.id}');
          expect(h.history.single.id, v.active!.id);
          expect(h.history.single.entry!.price, v.active!.entry!.price);
          expect(h.history.single.sl!.price, v.active!.sl!.price);
        }
      }
    });
    test('lintas simbol ditolak (kedua arah, kedua preset)', () {
      for (final p in hmtfPresets) {
        expect(stale(p, 'BTCUSD').withHistory(valid(p, 'XAUUSD')).history, isEmpty);
        expect(stale(p, 'XAUUSD').withHistory(valid(p, 'BTCUSD')).history, isEmpty);
      }
    });
    test('lintas preset ditolak (kedua arah, kedua simbol)', () {
      for (final c in ['XAUUSD', 'BTCUSD']) {
        expect(stale(hmtfPreset2, c).withHistory(valid(hmtfPreset1, c)).history, isEmpty);
        expect(stale(hmtfPreset1, c).withHistory(valid(hmtfPreset2, c)).history, isEmpty);
      }
    });
    test('lintas simbol DAN preset ditolak', () {
      expect(stale(hmtfPreset2, 'BTCUSD').withHistory(valid(hmtfPreset1, 'XAUUSD')).history, isEmpty);
      expect(stale(hmtfPreset1, 'BTCUSD').withHistory(valid(hmtfPreset2, 'XAUUSD')).history, isEmpty);
    });
    test('null, hasil asal tertahan/tanpa data, atau hasil tanpa kode => ditolak', () {
      final s = stale(hmtfPreset2, 'XAUUSD');
      expect(s.withHistory(null).history, isEmpty);
      expect(s.withHistory(s).history, isEmpty, reason: 'hasil asal tertahan');
      final i = build(Sc());
      final nodata = hmtfAnalyze(HmtfInput('XAUUSD', hmtfPreset2, i.params, const [], const [], const [], null, null, null));
      expect(s.withHistory(nodata).history, isEmpty);
      const noCode = HmtfResult(hmtfPreset2, HmtfParams(), HmtfState.waitingData, 'x', 0, null, null, []);
      expect(noCode.withHistory(valid(hmtfPreset2, 'XAUUSD')).history, isEmpty, reason: 'konteks tujuan tanpa kode');
    });
    test('hasil asal berisi setup berkode lain di daftarnya tetap disaring', () {
      final v = valid(hmtfPreset2, 'XAUUSD');
      final forged = HmtfResult(v.preset, v.params, v.state, v.reason, v.bias, v.biasEvent, v.active, v.setups, biasHist: v.biasHist, code: 'BTCUSD');
      expect(stale(hmtfPreset2, 'BTCUSD').withHistory(forged).history, isEmpty, reason: 'ID setup tidak berawalan BTCUSD');
    });
    test('hasil normal tidak membawa riwayat; stale berulang tidak menumpuk; pemulihan identik', () {
      for (final p in hmtfPresets) {
        final v = valid(p, 'XAUUSD');
        expect(v.history, isEmpty);
        var cur = stale(p, 'XAUUSD').withHistory(v);
        for (var k = 0; k < 5; k++) {
          cur = stale(p, 'XAUUSD').withHistory(v);
          expect(cur.history.length, 1);
        }
        final back = valid(p, 'XAUUSD');
        expect(back.history, isEmpty);
        expect(back.active!.id, v.active!.id);
        expect(back.active!.entry!.price, v.active!.entry!.price);
        expect(back.active!.confirmedT, v.active!.confirmedT);
      }
    });
  });
}
