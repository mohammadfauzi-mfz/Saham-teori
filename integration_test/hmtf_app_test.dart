// SEMENTARA (cabang validasi, tidak di-merge): aplikasi asli di emulator Android, data jaringan nyata.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saham_teori/analysis_page.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';
import 'package:saham_teori/main.dart' as app;
import 'package:saham_teori/multi_ob_view.dart';
import 'package:saham_teori/store.dart';
import 'package:saham_teori/ui.dart';

void log(String s) => print('HMLOG $s'); // ignore: avoid_print

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Hybrid MTF pada aplikasi asli', (t) async {
    var fails = 0;
    final origOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exception is PlatformException) {
        log('PlatformException diabaikan: ${(d.exception as PlatformException).message?.split('\n').first}');
      } else {
        log('FlutterError: ${d.exceptionAsString().split('\n').first}');
        origOnError?.call(d);
      }
    };
    AnalysisPageState st() => t.state<AnalysisPageState>(find.byType(AnalysisPage));
    HmtfStrip? hs() => find.byType(HmtfStrip).evaluate().isEmpty ? null : t.widget<HmtfStrip>(find.byType(HmtfStrip));
    MobStrip? ms() => find.byType(MobStrip).evaluate().isEmpty ? null : t.widget<MobStrip>(find.byType(MobStrip));

    // dialog "Pembaruan tersedia" (cek rilis terbaru) menutupi layar; itu bukan bagian fitur, ditutup dengan "Nanti".
    Future<void> dismiss() async {
      final f = find.text('Nanti');
      if (f.evaluate().isNotEmpty) {
        log('dialog Pembaruan ditutup (Nanti)');
        await t.tap(f.first);
        await t.pump(const Duration(milliseconds: 400));
      }
    }

    Future<bool> waitUntil(bool Function() cond, {int secs = 60, void Function()? each}) async {
      final end = DateTime.now().add(Duration(seconds: secs));
      while (DateTime.now().isBefore(end)) {
        await t.pump(const Duration(milliseconds: 250));
        await dismiss();
        each?.call();
        try {
          if (cond()) return true;
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      try {
        return cond();
      } catch (_) {
        return false;
      }
    }

    var converted = false;
    Future<void> shot(String name) async {
      try {
        if (!converted) {
          await binding.convertFlutterSurfaceToImage();
          converted = true;
        }
        await dismiss();
        await t.pump(const Duration(milliseconds: 400));
        await binding.takeScreenshot(name);
        log('shot $name');
      } catch (e) {
        log('shot $name GAGAL $e');
      }
    }

    Future<void> step(String name, Future<void> Function() f) async {
      try {
        await f();
        log('OK $name');
      } catch (e) {
        fails++;
        log('GAGAL $name: $e');
      }
    }

    final pageScroll = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical);
    Future<void> viewTop(Finder f, {double alignment = 0.03}) async {
      if (f.evaluate().isEmpty) await t.dragUntilVisible(f, pageScroll.first, const Offset(0, 350));
      await t.pump(const Duration(milliseconds: 200));
      await Scrollable.ensureVisible(t.element(f.first), alignment: alignment, duration: Duration.zero);
      await t.pump(const Duration(milliseconds: 300));
    }

    Future<void> tapText(String text, {Type? of}) async {
      await dismiss();
      final f = of == null ? find.text(text) : find.widgetWithText(of, text);
      if (f.evaluate().isEmpty) await t.dragUntilVisible(f, pageScroll.first, const Offset(0, 350));
      expect(f, findsWidgets, reason: 'tidak ada "$text"');
      await t.ensureVisible(f.first);
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(f.first);
      await t.pump(const Duration(milliseconds: 300));
    }

    // ListView malas: panel yang digulir keluar layar tidak terbangun. Gulir ke panel agar bisa dibaca.
    Future<void> top() async {
      for (final f in [if (st().hmtfOn) find.byType(HmtfStrip), if (st().mobOn) find.byType(MobStrip)]) {
        if (f.evaluate().isEmpty) await t.dragUntilVisible(f, pageScroll.first, const Offset(0, 350));
      }
      await t.pump(const Duration(milliseconds: 200));
    }

    String sig() {
      final r = hs()?.result;
      if (r == null) return 'null';
      return '${r.preset.id}|${r.state.name}|${r.bias}|${r.setups.map((s) => '${s.id}:${s.state.name}:${s.entry?.price}').join(',')}';
    }

    String mobSig() {
      final m = ms();
      return m == null ? 'null' : '${m.s1?.zones.length}/${m.s2?.zones.length}/${m.overlaps}';
    }

    void rep(String tag) {
      final r = hs()?.result;
      final s = r?.active;
      log('$tag: sym=${st().loadedCode} preset=${hs()?.preset.id} status=${r == null ? 'MENUNGGU DATA(null)' : hmtfStateName(r.state)} bias=${r?.biasName} setups=${r?.setups.length} alasan=${r?.reason}');
      if (s != null) {
        log('   aktif ${s.id} ${s.bull ? 'BUY-side' : 'SELL-side'} state=${hmtfStateName(s.state)} ob=${s.ob.lo}-${s.ob.hi} sweepT=${s.sweep.t} bosT=${s.bos.t} retest=${s.retest?.t} choch=${s.choch?.t} entry=${s.entry?.price} sl=${s.sl?.price} tp1=${s.tp1?.price} tp2=${s.tp2?.price} rr=${s.rr}');
      }
    }

    Future<void> waitHm(String code, String preset, {int secs = 300}) async {
      await top();
      final t0 = DateTime.now();
      var lastLog = t0;
      final ok = await waitUntil(() {
        final r = hs()?.result;
        if (DateTime.now().difference(lastLog).inSeconds >= 20) {
          lastLog = DateTime.now();
          log('  ...menunggu $code/$preset: loaded=${st().loadedCode} loading=${st().loading} result=${r == null ? 'null' : '${r.preset.id}/${r.state.name}'} gagal=${hs()?.failed} galat=${hs()?.errors}');
        }
        return st().loadedCode == code && r != null && r.preset.id == preset && r.state != HmtfState.waitingData;
      }, secs: secs);
      log('  siap $code/$preset=$ok dalam ${DateTime.now().difference(t0).inSeconds}s gagal=${hs()?.failed} galat=${hs()?.errors} status=${hs()?.result?.state.name}');
      expect(ok, isTrue, reason: 'Hybrid $code/$preset tidak menghasilkan status selain MENUNGGU DATA; failed=${hs()?.failed}');
    }

    try {
      await Settings.load();
    } catch (_) {}
    try {
      await Ui.load();
    } catch (_) {}
    runApp(const app.App());
    await step('aplikasi_start', () async {
      expect(await waitUntil(() => find.byType(AnalysisPage).evaluate().isNotEmpty, secs: 60), isTrue);
      await t.pump(const Duration(seconds: 2));
    });
    await step('XAUUSD_M15', () async {
      await tapText('15 mnt', of: ChoiceChip);
      expect(await waitUntil(() => st().interval == '15m' && st().loadedCode == 'XAUUSD' && !st().loading && st().data.isNotEmpty, secs: 120), isTrue, reason: 'err=${st().err}');
      log('XAUUSD M15 candles=${st().data.length} hmtfOn=${st().hmtfOn} mobOn=${st().mobOn} oAmd=${st().oAmd}');
      expect(st().hmtfOn, isFalse, reason: 'default OFF');
      expect(find.byType(HmtfStrip), findsNothing);
    });
    final chart0 = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PricePainter);
    await step('OFF_dasar', () async {
      await viewTop(find.widgetWithText(FilterChip, 'Hybrid MTF'), alignment: 0.1);
      await shot('01a_OFF_toolbar');
      await viewTop(chart0, alignment: 0.0);
      await shot('01b_OFF_chart');
    });

    // === Preset 1 XAUUSD ===
    await step('P1_XAUUSD', () async {
      await tapText('Hybrid MTF', of: FilterChip);
      expect(st().hmtfOn, isTrue);
      log('segera setelah ON: status=${hs()?.result == null ? 'MENUNGGU DATA' : 'ada'}');
      await shot('02a_P1_XAUUSD_menunggu');
      await waitHm('XAUUSD', 'p1');
      rep('P1 XAUUSD');
      await viewTop(find.byType(HmtfStrip), alignment: 0.05);
      await shot('02b_P1_XAUUSD_panel');
      await viewTop(chart0, alignment: 0.0);
      await shot('02c_P1_XAUUSD_chart');
    });
    await step('detail_dialog', () async {
      await viewTop(find.byType(HmtfStrip), alignment: 0.05);
      await tapText('Rincian');
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Hybrid MTF — rincian'), findsOneWidget);
      await shot('02d_P1_XAUUSD_rincian');
      await tapText('Tutup');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Hybrid MTF — rincian'), findsNothing);
    });

    // === Preset 2 XAUUSD ===
    await step('P2_XAUUSD', () async {
      await viewTop(find.widgetWithText(FilterChip, 'Hybrid MTF'), alignment: 0.1);
      await tapText(hmtfPreset1.name);
      await tapText(hmtfPreset2.name);
      await t.pump(const Duration(milliseconds: 500));
      expect(st().hmtfPreset.id, 'p2');
      await waitHm('XAUUSD', 'p2');
      rep('P2 XAUUSD');
      await viewTop(find.byType(HmtfStrip), alignment: 0.05);
      await shot('03a_P2_XAUUSD_panel');
      await viewTop(chart0, alignment: 0.0);
      await shot('03b_P2_XAUUSD_chart');
    });

    // === Ganti simbol (preset 2 -> BTCUSD) ===
    Future<void> ganti(String code, String preset, String shotName) async {
      var campur = 0, sampel = 0;
      void cek() {
        final r = hs()?.result;
        if (r == null) return;
        for (final s in r.setups) {
          sampel++;
          if (!s.id.contains(':$code:') && st().loadedCode == code) campur++;
          if (st().loadedCode == code && !s.id.contains(':$code:')) log('  CAMPUR id=${s.id} loaded=${st().loadedCode}');
        }
      }

      await top();
      final f = st().loadCode(code);
      await waitUntil(() => st().loadedCode == code && !st().loading && st().data.isNotEmpty, secs: 120, each: cek);
      await f;
      await waitHm(code, preset);
      cek();
      rep('ganti $code');
      log('ganti $code: sampelSetup=$sampel campurSimbolLama=$campur');
      expect(campur, 0);
      await viewTop(find.byType(HmtfStrip), alignment: 0.05);
      await shot('${shotName}_panel');
      await viewTop(chart0, alignment: 0.0);
      await shot('${shotName}_chart');
    }

    // Penyedia data (Deriv) membatasi ticks_history_expensive untuk BTCUSD; beri jeda antar-permintaan BTCUSD agar yang diuji adalah aplikasi, bukan batas penyedia.
    Future<void> cooldown(int secs) async {
      log('jeda $secs detik (batas laju penyedia data)');
      final end = DateTime.now().add(Duration(seconds: secs));
      while (DateTime.now().isBefore(end)) {
        await t.pump(const Duration(milliseconds: 500));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    Future<void> setPreset(HmtfPreset from, HmtfPreset to) async {
      await viewTop(find.widgetWithText(FilterChip, 'Hybrid MTF'), alignment: 0.1);
      await tapText(from.name);
      await tapText(to.name);
      await t.pump(const Duration(milliseconds: 500));
      expect(st().hmtfPreset.id, to.id);
    }

    await step('preset_P1_lalu_ganti_BTCUSD', () async {
      await setPreset(hmtfPreset2, hmtfPreset1);
      await cooldown(60);
      await ganti('BTCUSD', 'p1', '04_P1_BTCUSD');
    });
    await step('P2_BTCUSD', () async {
      await cooldown(120);
      await setPreset(hmtfPreset1, hmtfPreset2);
      await waitHm('BTCUSD', 'p2');
      rep('P2 BTCUSD');
      await viewTop(find.byType(HmtfStrip), alignment: 0.05);
      await shot('05a_P2_BTCUSD_panel');
      await viewTop(chart0, alignment: 0.0);
      await shot('05b_P2_BTCUSD_chart');
    });
    await step('ganti_XAUUSD_P2', () async {
      await cooldown(30);
      await ganti('XAUUSD', 'p2', '06_P2_XAUUSD_kembali');
    });
    await step('P1_XAUUSD_kembali', () async {
      await setPreset(hmtfPreset2, hmtfPreset1);
      await waitHm('XAUUSD', 'p1');
      rep('P1 XAUUSD kembali');
    });

    // === Bersamaan: Hybrid + Multi OB + AMD, independensi ===
    late String hmBase;
    await step('bersamaan_ON', () async {
      await top();
      hmBase = sig();
      log('baseline Hybrid: $hmBase');
      await viewTop(find.widgetWithText(FilterChip, 'Multi OB'), alignment: 0.1);
      await tapText('Multi OB', of: FilterChip);
      await top();
      expect(await waitUntil(() => ms()?.s1 != null && ms()?.s2 != null, secs: 120), isTrue, reason: 'Multi OB tidak termuat');
      await t.pump(const Duration(seconds: 1));
      log('Multi OB ON: ${mobSig()} | Hybrid tetap sama: ${sig() == hmBase}');
      expect(sig(), hmBase, reason: 'Multi OB tidak boleh mengubah hasil Hybrid');
      final mobBase = mobSig();
      await tapText('AMD (obs.)', of: FilterChip);
      await t.pump(const Duration(seconds: 2));
      await top();
      expect(st().oAmd, isTrue);
      log('AMD ON: Hybrid sama=${sig() == hmBase} MultiOB sama=${mobSig() == mobBase}');
      expect(sig(), hmBase);
      expect(mobSig(), mobBase);
      expect(find.byType(HmtfStrip), findsOneWidget);
      expect(find.byType(MobStrip), findsOneWidget);
      await viewTop(find.widgetWithText(FilterChip, 'Hybrid MTF'), alignment: 0.1);
      await shot('07a_bersamaan_toolbar');
      await viewTop(find.byType(MobStrip), alignment: 0.03);
      await shot('07b_bersamaan_panel_mobstrip');
      await viewTop(find.byType(HmtfStrip), alignment: 0.03);
      await shot('07c_bersamaan_panel_hybrid');
      await viewTop(chart0, alignment: 0.0);
      await shot('07d_bersamaan_chart');
    });
    await step('independen_OFF_satu_per_satu', () async {
      await top();
      final hmBase2 = sig(), mobBase = mobSig();
      // AMD OFF
      await viewTop(find.widgetWithText(FilterChip, 'AMD (obs.)'), alignment: 0.1);
      await tapText('AMD (obs.)', of: FilterChip);
      await t.pump(const Duration(seconds: 1));
      await top();
      expect(st().oAmd, isFalse);
      expect(sig(), hmBase2);
      expect(mobSig(), mobBase);
      log('AMD OFF: Hybrid & Multi OB tidak berubah');
      // Hybrid OFF
      await tapText('Hybrid MTF', of: FilterChip);
      await t.pump(const Duration(seconds: 1));
      await top();
      expect(st().hmtfOn, isFalse);
      expect(find.byType(HmtfStrip), findsNothing);
      expect(mobSig(), mobBase);
      log('Hybrid OFF: panel hilang, Multi OB tetap ${mobSig()}');
      await viewTop(chart0, alignment: 0.0);
      await shot('08a_HybridOFF_MultiOB_ON');
      // Hybrid ON lagi, Multi OB OFF
      await viewTop(find.widgetWithText(FilterChip, 'Hybrid MTF'), alignment: 0.1);
      await tapText('Hybrid MTF', of: FilterChip);
      await waitHm('XAUUSD', 'p1');
      await top();
      final again = sig();
      log('Hybrid ON lagi: sama dengan sebelumnya=${again == hmBase2}');
      await tapText('Multi OB', of: FilterChip);
      await t.pump(const Duration(seconds: 1));
      await top();
      expect(sig(), again);
      expect(find.byType(MobStrip), findsNothing);
      log('Multi OB OFF: Hybrid tidak berubah');
      await viewTop(chart0, alignment: 0.0);
      await shot('08b_HybridON_MultiOB_OFF');
    });
    await shot('99_akhir');
    log('SELESAI gagal=$fails');
    FlutterError.onError = origOnError;
    expect(fails, 0);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
