// AUDIT riwayat Hybrid MTF (sementara; cabang validasi): isolasi konteks, pemisahan aktif/historis, konsistensi pemulihan.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

import 'hmtf_engine_test.dart' hide main;

void a(String s) => print('AUDIT $s'); // ignore: avoid_print

HmtfInput ctx(Sc sc, String code, {List<String> stale = const [], HmtfParams? params}) {
  final i = build(sc, params: params ?? const HmtfParams());
  return HmtfInput(code, i.preset, i.params, i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, i.entryS, staleTfs: stale);
}

/// Replika PERSIS logika `_hmtfResult()` di analysis_page.dart (dijaga oleh pin sumber agar tidak melenceng).
class PageSim {
  ({HmtfResult r, String id})? last;
  HmtfResult result(HmtfInput i, String code, String presetId) {
    final id = '$code|$presetId';
    var r = hmtfAnalyze(i);
    if (r.dataStale) {
      r = r.withHistory(last?.id == id ? last!.r : null);
    } else if (r.state != HmtfState.waitingData) {
      last = (r: r, id: id);
    }
    return r;
  }
}

String sig(HmtfResult r) => [
      r.state.name,
      r.bias,
      for (final s in r.setups)
        [
          s.id, s.state.name, s.bull, s.readyT, s.chain.map((e) => '${e.id}@${e.t}/${e.knownT}/${e.lo}-${e.hi}/${e.price}').join(','),
          s.ob.lo, s.ob.hi, s.fvg.lo, s.fvg.hi, s.entry?.price, s.sl?.price, s.tp1?.price, s.tp2?.price, s.rr, s.confirmedT, s.invalidT, s.invalidReason, s.levelNote
        ].join('~')
    ].join('||');

void main() {
  final src = File('lib/analysis_page.dart').readAsStringSync();

  group('Pin sumber: replika sama dengan kode asli', () {
    test('logika _hmtfResult di analysis_page.dart', () {
      for (final l in [
        "final id = '\${_hm.code}|\${_hm.presetId}';",
        'if (r.dataStale) {',
        'r = r.withHistory(_hmLast?.id == id ? _hmLast!.r : null);',
        '} else if (r.state != HmtfState.waitingData) {',
        '_hmLast = (r: r, id: id);',
      ]) {
        expect(src.contains(l), isTrue, reason: l);
      }
      a('pin sumber OK: _hmLast muncul ${'_hmLast'.allMatches(src).length}x di analysis_page; kunci riwayat = kode|preset (tanpa tanda tangan parameter)');
    });
  });

  group('1. Isolasi riwayat', () {
    final xP1 = Sc(preset: hmtfPreset1, obLo: 100), bP1 = Sc(preset: hmtfPreset1, obLo: 100.4, obHi: 101.4);
    final xP2 = Sc(preset: hmtfPreset2, obLo: 100.2, obHi: 101.2), bP2 = Sc(preset: hmtfPreset2, obLo: 100.6, obHi: 101.6);
    final ctxs = {
      'XAUUSD|${hmtfPreset1.id}': xP1,
      'BTCUSD|${hmtfPreset1.id}': bP1,
      'XAUUSD|${hmtfPreset2.id}': xP2,
      'BTCUSD|${hmtfPreset2.id}': bP2,
    };
    final entryOf = {for (final e in ctxs.entries) e.key: hmtfAnalyze(ctx(e.value, e.key.split('|')[0])).active!.sl!.price};

    test('keempat konteks punya SL berbeda dan ID memuat kode+preset', () {
      expect(entryOf.values.toSet().length, 4, reason: '$entryOf');
      for (final e in ctxs.entries) {
        final r = hmtfAnalyze(ctx(e.value, e.key.split('|')[0]));
        expect(r.active!.id, startsWith('HMTF:${e.key.split('|')[0]}:${e.key.split('|')[1]}:'));
      }
    });

    test('XAUUSD ↔ BTCUSD dan P1 ↔ P2: riwayat tidak tertukar (skenario terarah)', () {
      final s = PageSim();
      HmtfResult at(String key, {bool stale = false}) {
        final c = key.split('|');
        return s.result(ctx(ctxs[key]!, c[0], stale: stale ? [ctxs[key]!.preset.entryTf] : const []), c[0], c[1]);
      }

      final k1 = 'XAUUSD|${hmtfPreset1.id}', k2 = 'BTCUSD|${hmtfPreset1.id}', k3 = 'XAUUSD|${hmtfPreset2.id}', k4 = 'BTCUSD|${hmtfPreset2.id}';
      expect(at(k1).state, HmtfState.entryConfirmed);
      expect(at(k2, stale: true).history, isEmpty, reason: 'BTCUSD tidak boleh memakai riwayat XAUUSD');
      expect(at(k2).state, HmtfState.entryConfirmed);
      expect(at(k1, stale: true).history, isEmpty, reason: 'kembali ke XAUUSD: riwayat BTCUSD tidak boleh muncul');
      expect(at(k3, stale: true).history, isEmpty, reason: 'P2 tidak boleh memakai riwayat P1');
      expect(at(k3).state, HmtfState.entryConfirmed);
      expect(at(k1, stale: true).history, isEmpty, reason: 'P1 tidak boleh memakai riwayat P2');
      expect(at(k4, stale: true).history, isEmpty);
      expect(at(k4).state, HmtfState.entryConfirmed);
      final own = at(k4, stale: true);
      expect(own.history.length, 1);
      expect(own.history.single.sl!.price, entryOf[k4]);
      expect(own.history.single.id, startsWith('HMTF:BTCUSD:${hmtfPreset2.id}:'));
      a('isolasi terarah OK (XAUUSD↔BTCUSD, P1↔P2): riwayat hanya dari konteks sendiri');
    });

    test('pergantian cepat acak (3000 langkah, stale acak): setiap entri riwayat milik konteks aktif', () {
      final keys = ctxs.keys.toList();
      var seed = 12345;
      int rnd(int n) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return (seed >> 8) % n;
      }

      final s = PageSim();
      var nHist = 0, nStale = 0, nValid = 0;
      for (var k = 0; k < 3000; k++) {
        final key = keys[rnd(keys.length)];
        final c = key.split('|');
        final stale = rnd(3) == 0;
        final pr = ctxs[key]!.preset;
        final r = s.result(ctx(ctxs[key]!, c[0], stale: stale ? [pr.entryTf] : const []), c[0], c[1]);
        if (stale) {
          nStale++;
          expect(r.state, HmtfState.waitingData);
          expect(r.active, isNull);
          expect(r.setups, isEmpty);
        } else {
          nValid++;
          expect(r.history, isEmpty);
        }
        for (final h in r.history) {
          nHist++;
          expect(h.id, startsWith('HMTF:${c[0]}:${c[1]}:'), reason: 'langkah $k $key');
          expect(h.sl!.price, entryOf[key], reason: 'langkah $k $key');
          expect(h.state, HmtfState.entryConfirmed);
        }
      }
      a('acak 3000 langkah: valid=$nValid stale=$nStale entri riwayat diperiksa=$nHist; tidak ada yang tertukar');
      expect(nHist, greaterThan(50));
    });

    test('aplikasi dibuka ulang: instance baru tanpa riwayat; riwayat tidak disimpan', () {
      final fresh = PageSim();
      final r = fresh.result(ctx(xP1, 'XAUUSD', stale: [hmtfPreset1.entryTf]), 'XAUUSD', hmtfPreset1.id);
      expect(r.history, isEmpty);
      final prefs = File('lib/hmtf/hmtf_prefs.dart').readAsStringSync();
      expect(prefs.contains('history') || prefs.contains('hist'), isFalse);
      expect(RegExp(r"'hmtf_\w+'").allMatches(prefs).map((m) => m.group(0)).toSet(), {"'hmtf_sweep_win'", "'hmtf_sl_buf'", "'hmtf_expire'", "'hmtf_min_rr'", "'hmtf_preset'"});
      for (final f in Directory('lib/hmtf').listSync().whereType<File>()) {
        if (f.path.endsWith('hmtf_prefs.dart')) continue;
        expect(f.readAsStringSync().contains('SharedPreferences'), isFalse, reason: f.path);
      }
      a('buka ulang: _hmLast hanya variabel memori State; prefs hanya preset + 4 parameter (tanpa riwayat, tanpa toggle)');
    });

    test('FAKTA: withHistory sendiri tidak memeriksa konteks; pagar ada di pemanggil', () {
      final p1ok = hmtfAnalyze(ctx(xP1, 'XAUUSD'));
      final p2stale = hmtfAnalyze(ctx(xP2, 'XAUUSD', stale: [hmtfPreset2.entryTf]));
      final mixed = p2stale.withHistory(p1ok);
      a('withHistory tanpa pemeriksaan konteks: hasil preset ${mixed.preset.id} menyalin ${mixed.history.length} entri dari preset ${p1ok.preset.id}');
      final mixedCode = hmtfAnalyze(ctx(xP1, 'BTCUSD', stale: [hmtfPreset1.entryTf])).withHistory(p1ok);
      a('withHistory lintas kode: hasil BTCUSD memuat riwayat kode ${mixedCode.history.map((h) => h.id.split(':')[1]).toSet()}');
    });

    test('FAKTA: kunci riwayat tidak memuat parameter; ganti parameter lalu stale membawa riwayat berparameter lama', () {
      const p0 = HmtfParams(), p1 = HmtfParams(slBufAtr: 1.5);
      final s = PageSim();
      final v0 = s.result(ctx(xP1, 'XAUUSD', params: p0), 'XAUUSD', hmtfPreset1.id);
      final v1 = hmtfAnalyze(ctx(xP1, 'XAUUSD', params: p1));
      final st = s.result(ctx(xP1, 'XAUUSD', stale: [hmtfPreset1.entryTf], params: p1), 'XAUUSD', hmtfPreset1.id);
      a('parameter: SL parameter lama=${v0.active!.sl!.price} SL parameter baru=${v1.active!.sl!.price} SL di riwayat saat stale=${st.history.single.sl!.price}');
    });
  });

  group('2. Pemisahan aktif vs historis', () {
    final rv = hmtfAnalyze(ctx(Sc(), 'XAUUSD'));
    test('stale: aktif MENUNGGU DATA, tanpa setup/entry; overlay aktif tidak ada; riwayat hanya di panel', () {
      for (final tf in [hmtfPreset2.biasTf, hmtfPreset2.setupTf, hmtfPreset2.entryTf]) {
        final r = hmtfAnalyze(ctx(Sc(), 'XAUUSD', stale: [tf])).withHistory(rv);
        expect(r.state, HmtfState.waitingData);
        expect(r.active, isNull);
        expect(r.setups, isEmpty);
        expect(r.history, isNotEmpty);
      }
      final i = src.indexOf('PriceOverlay? _hmtfOverlay()');
      final body = src.substring(i, src.indexOf('}', src.indexOf('return hmtfOverlay', i)));
      expect(body.contains('r.active == null'), isTrue);
      expect(body.contains('history'), isFalse);
      for (final f in Directory('lib/hmtf').listSync().whereType<File>()) {
        if (f.path.endsWith('hmtf_panel.dart') || f.path.endsWith('hmtf_types.dart')) continue;
        expect(f.readAsStringSync().contains('.history'), isFalse, reason: f.path);
      }
      expect(RegExp(r'\br\.history').allMatches(src).length, 0);
      a('overlay: _hmtfOverlay hanya memakai r.active (null saat stale); .history hanya dibaca di hmtf_panel.dart');
    });
    testWidgets('panel saat stale: MENUNGGU DATA + catatan historis; tak ada ENTRY CONFIRMED aktif', (t) async {
      final r = hmtfAnalyze(ctx(Sc(), 'XAUUSD', stale: [hmtfPreset2.setupTf])).withHistory(rv);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HmtfStrip(preset: hmtfPreset2, params: const HmtfParams(), result: r, failed: const {}, stale: true, onDetail: () {}, onParams: () {})))));
      expect(find.textContaining('MENUNGGU DATA'), findsWidgets);
      expect(find.textContaining('ENTRY CONFIRMED'), findsNothing);
      expect(find.textContaining('Catatan historis'), findsOneWidget);
      final texts = t.widgetList<Text>(find.byType(Text)).map((e) => e.textSpan?.toPlainText() ?? e.data ?? '').toList();
      a('panel stale, baris bias: ${texts.firstWhere((x) => x.startsWith('Bias aktif'), orElse: () => '(tidak ada)')}');
      a('panel stale, baris label: ${texts.firstWhere((x) => x.contains('Catatan historis'), orElse: () => '-')}');
      a('panel stale, baris riwayat: ${texts.firstWhere((x) => x.startsWith('Entry '), orElse: () => '-').split(' • id').first}');
    });
  });

  group('3. Konsistensi pemulihan', () {
    test('setelah stale lalu segar: seluruh hasil identik dengan analisis normal; tanpa riwayat', () {
      for (final p in hmtfPresets) {
        for (final sc in [Sc(preset: p), Sc(preset: p, deadAt: 110), Sc(preset: p, touch: null, choch: null)]) {
          final normal = hmtfAnalyze(ctx(sc, 'XAUUSD'));
          final s = PageSim();
          s.result(ctx(sc, 'XAUUSD'), 'XAUUSD', p.id);
          for (var k = 0; k < 3; k++) {
            final st = s.result(ctx(sc, 'XAUUSD', stale: [p.tfs[k]]), 'XAUUSD', p.id);
            expect(st.state, HmtfState.waitingData);
          }
          final back = s.result(ctx(sc, 'XAUUSD'), 'XAUUSD', p.id);
          expect(sig(back), sig(normal), reason: p.id);
          expect(back.history, isEmpty);
          expect(back.dataStale, isFalse);
        }
      }
      a('pemulihan identik (ID, rantai event, OB, FVG, Entry, SL, TP1, TP2, RR, waktu konfirmasi, invalidasi) untuk 2 preset × 3 skenario');
    });
    test('riwayat lama tidak ikut ke setup yang sama/baru yang belum terkonfirmasi', () {
      final confirmed = Sc(), later = [Sc(touch: null, choch: null), Sc(withSweep: false), Sc(deadAt: 40)];
      for (final nw in later) {
        final s = PageSim();
        final r0 = s.result(ctx(confirmed, 'XAUUSD'), 'XAUUSD', hmtfPreset2.id);
        final st = s.result(ctx(confirmed, 'XAUUSD', stale: [hmtfPreset2.entryTf]), 'XAUUSD', hmtfPreset2.id);
        expect(st.history.single.entry!.price, r0.active!.entry!.price);
        final back = s.result(ctx(nw, 'XAUUSD'), 'XAUUSD', hmtfPreset2.id);
        final solo = hmtfAnalyze(ctx(nw, 'XAUUSD'));
        expect(sig(back), sig(solo));
        expect(back.history, isEmpty);
        expect(back.active?.entry, isNull, reason: 'entry lama tidak boleh menempel pada setup yang belum terkonfirmasi');
        expect(back.active?.sl, isNull);
        expect(back.setups.any((x) => x.entry != null && x.state != HmtfState.entryConfirmed), isFalse);
        a('pulih dengan data berbeda (${solo.state.name}): history kosong, entry/SL setup = ${back.active?.entry?.price}/${back.active?.sl?.price}, identik dengan analisis normal');
      }
    });
    test('stale berulang tidak menumpuk riwayat', () {
      final s = PageSim();
      final sc = Sc();
      s.result(ctx(sc, 'XAUUSD'), 'XAUUSD', hmtfPreset2.id);
      for (var k = 0; k < 10; k++) {
        final st = s.result(ctx(sc, 'XAUUSD', stale: [hmtfPreset2.tfs[k % 3]]), 'XAUUSD', hmtfPreset2.id);
        expect(st.history.length, 1);
      }
    });
  });
}
