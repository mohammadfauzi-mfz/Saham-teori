// SEMENTARA (cabang validasi): menjalankan APLIKASI ASLI (main) di emulator Android dengan halaman Analisis sebenarnya dan data jaringan nyata.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saham_teori/analysis_page.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/main.dart' as app;
import 'package:saham_teori/store.dart';
import 'package:saham_teori/ui.dart';
import 'package:saham_teori/multi_ob_view.dart';

void log(String s) => print('MOBLOG $s'); // ignore: avoid_print

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Multi OB pada aplikasi asli', (t) async {
    var fails = 0;
    // Penjadwalan AndroidAlarmManager (notifikasi) melempar PlatformException async di build debug uji; itu di luar Multi OB.
    // Dicatat, bukan dianggap kegagalan tes. Error lain tetap diteruskan ke penanganan asli.
    final origOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exception is PlatformException) {
        log('PlatformException diabaikan (bukan Multi OB): ${(d.exception as PlatformException).message?.split('\n').first}');
      } else {
        log('FlutterError: ${d.exceptionAsString().split('\n').first}');
        origOnError?.call(d);
      }
    };
    AnalysisPageState st() => t.state<AnalysisPageState>(find.byType(AnalysisPage));
    MobStrip? strip() => find.byType(MobStrip).evaluate().isEmpty ? null : t.widget<MobStrip>(find.byType(MobStrip));

    Future<bool> waitUntil(bool Function() cond, {int secs = 60, void Function()? each}) async {
      final end = DateTime.now().add(Duration(seconds: secs));
      while (DateTime.now().isBefore(end)) {
        await t.pump(const Duration(milliseconds: 250));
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
    // gulir halaman agar widget (yang sudah terbangun) berada dekat sisi atas layar
    Future<void> viewTop(Finder f, {double alignment = 0.03}) async {
      await t.pump(const Duration(milliseconds: 200));
      await Scrollable.ensureVisible(t.element(f.first), alignment: alignment, duration: Duration.zero);
      await t.pump(const Duration(milliseconds: 300));
    }

    // naik ke atas halaman sampai finder terbangun (ListView malas)
    Future<void> reveal(Finder f) async {
      if (f.evaluate().isEmpty) {
        await t.dragUntilVisible(f, pageScroll.first, const Offset(0, 350));
      }
      await t.pump(const Duration(milliseconds: 200));
    }

    Future<void> tapText(String text, {Type? of}) async {
      final f = of == null ? find.text(text) : find.widgetWithText(of, text);
      if (f.evaluate().isEmpty) await reveal(f);
      expect(f, findsWidgets, reason: 'tidak ada "$text"');
      await t.ensureVisible(f.first);
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(f.first);
      await t.pump(const Duration(milliseconds: 300));
    }

    // Inisialisasi sama dengan main() asli, kecuali Notifier/Monitor (layanan latar/komponen Android yang melempar PlatformException async di build uji dan
    // dianggap kegagalan tes oleh flutter_test). Halaman Analisis, toolbar, feed data, dan overlay adalah yang ASLI.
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
      for (final d in find.byType(AlertDialog).evaluate()) {
        log('DIALOG terbuka: ${d.widget}');
      }
    });
    await shot('00_start');

    await step('pilih_M5', () async {
      await tapText('5 mnt', of: ChoiceChip);
      expect(await waitUntil(() => st().interval == '5m' && st().loadedCode == 'XAUUSD' && !st().loading && st().data.isNotEmpty, secs: 120), isTrue, reason: 'XAUUSD M5 gagal dimuat: err=${st().err}');
      log('XAUUSD M5 candles=${st().data.length} last=${st().data.last.t} close=${st().data.last.c} count=${st().count} off=${st().off} mobOn=${st().mobOn}');
    });
    final chart0 = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PricePainter);
    await step('tampilan_OFF', () async {
      await viewTop(find.widgetWithText(FilterChip, 'Multi OB'), alignment: 0.1);
      await shot('01a_OFF_toolbar');
      await viewTop(chart0, alignment: 0.0);
    });
    await shot('01b_OFF_chart');

    await step('multiob_ON', () async {
      await tapText('Multi OB', of: FilterChip);
      expect(st().mobOn, isTrue);
      expect(await waitUntil(() => strip()?.s1 != null && strip()?.s2 != null, secs: 120), isTrue, reason: 'OB TF sumber tidak termuat');
      final s = strip()!;
      log('ON: tf1=${st().mobTf1} tf2=${st().mobTf2} zona15=${s.s1!.zones.length} zona5=${s.s2!.zones.length} irisan=${s.overlaps} tfsumber=${s.s1!.tf}/${s.s2!.tf} candle15=${s.s1!.raw.length} candle5=${s.s2!.raw.length}');
      for (final z in [...s.s1!.zones, ...s.s2!.zones]) {
        log('  zona ${z.tf} ${z.bull ? 'bull' : 'bear'} ${z.lo}-${z.hi} sejak ${z.t}');
      }
      expect(st().mobTf1, '15m');
      expect(st().mobTf2, '5m');
    });
    await step('tampilan_ON', () async {
      await viewTop(find.widgetWithText(FilterChip, 'Multi OB'), alignment: 0.1);
      await shot('02a_ON_toolbar');
      await viewTop(chart0, alignment: 0.0);
    });
    await shot('02b_ON_chart_M15_M5');

    final chart = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PricePainter);
    Future<void> pinch(double from, double to) async {
      final c = t.getCenter(chart.first);
      final g1 = await t.startGesture(c - Offset(from, 0), pointer: 21);
      final g2 = await t.startGesture(c + Offset(from, 0), pointer: 22);
      for (var k = 1; k <= 8; k++) {
        final d = from + (to - from) * k / 8;
        await g1.moveTo(c - Offset(d, 0));
        await g2.moveTo(c + Offset(d, 0));
        await t.pump(const Duration(milliseconds: 40));
      }
      await g1.up();
      await g2.up();
      await t.pump(const Duration(milliseconds: 300));
    }

    await step('zoom_pan', () async {
      await viewTop(chart.first, alignment: 0.0);
      final c0 = st().count, o0 = st().off;
      await pinch(40, 120);
      log('zoom: count $c0 -> ${st().count}, off $o0 -> ${st().off}');
      await viewTop(chart.first, alignment: 0.0);
      await shot('03_ON_zoom_in');
      final o1 = st().off;
      await t.drag(chart.first, const Offset(160, 0));
      await t.pump(const Duration(milliseconds: 400));
      log('pan: off $o1 -> ${st().off}');
      await viewTop(chart.first, alignment: 0.0);
      await shot('04_ON_pan');
      expect(strip()!.s1, isNotNull);
    });

    // OB terbaru: arahkan tepi kanan chart ke beberapa candle setelah awal zona (label zona dekat tepi kanan harus tetap utuh)
    await step('zona_dekat_tepi_kanan', () async {
      final s = strip()!;
      final all = [...s.s1!.zones, ...s.s2!.zones]..sort((a, b) => b.t.compareTo(a.t));
      final pick = all.first;
      final d = st().data;
      var idx = 0;
      for (var i = 0; i < d.length; i++) {
        if (!d[i].t.isAfter(pick.t)) idx = i;
      }
      for (final after in [2, 9]) {
        st().setState(() {
          st().count = 40;
          st().off = (d.length - (idx + after + 1)).toDouble();
        });
        await t.pump(const Duration(milliseconds: 500));
        log('tepi kanan: zona ${pick.tf} ${pick.bull ? 'bull' : 'bear'} ${pick.lo}-${pick.hi} mulai ${pick.t} (idx $idx), tepi kanan = idx+$after, off=${st().off}');
        await viewTop(chart.first, alignment: 0.0);
        await shot('05_ON_zona_dekat_tepi_kanan_$after');
      }
    });

    await step('ganti_TF_chart', () async {
      final before = strip()!;
      for (final tf in [('15 mnt', '15m'), ('1 jam', '60m'), ('5 mnt', '5m')]) {
        await tapText(tf.$1, of: ChoiceChip);
        expect(await waitUntil(() => st().interval == tf.$2 && !st().loading && st().data.isNotEmpty, secs: 120), isTrue, reason: 'TF ${tf.$2}');
        await t.pump(const Duration(seconds: 2));
        final s = strip()!;
        log('TF chart ${tf.$2}: candles=${st().data.length} mobOn=${st().mobOn} s1sama=${identical(s.s1, before.s1)} s2sama=${identical(s.s2, before.s2)} zona15=${s.s1?.zones.length} zona5=${s.s2?.zones.length}');
        expect(s.s1, isNotNull);
        expect(s.s2, isNotNull);
        expect(s.s1!.tf, '15m');
        expect(s.s2!.tf, '5m');
        await viewTop(chart.first, alignment: 0.0);
        await shot('06_ON_chartTF_${tf.$2}');
      }
    });

    await step('ganti_TF_OB', () async {
      await tapText('OB2: 5 mnt', of: Chip);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      await t.tap(find.text('1 jam').last);
      await t.pump(const Duration(milliseconds: 300));
      expect(await waitUntil(() => strip()?.s2?.tf == '60m', secs: 120), isTrue);
      for (final src in [strip()!.s1!, strip()!.s2!]) {
        final h = <int, int>{};
        for (var i = 1; i < src.raw.length; i++) {
          final m = src.raw[i].t.difference(src.raw[i - 1].t).inMinutes;
          h[m] = (h[m] ?? 0) + 1;
        }
        final top = (h.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).map((e) => '${e.key}mnt x${e.value}').join(', ');
        log('sumber ${src.tf}: candle=${src.raw.length} zona=${src.zones.length} awal=${src.raw.first.t} akhir=${src.raw.last.t} selisih-terbanyak: $top');
      }
      await viewTop(chart.first, alignment: 0.0);
      await shot('07_ON_OB1_M15_OB2_H1');
      // Bukti OB2 H1: jumlah OB, daftar zona, dan screenshot zona H1 satu per satu (jendela diarahkan ke awal zona)
      {
        final h1 = strip()!.s2!;
        log('H1 BUKTI: OB H1=${h1.zones.length} OB M15=${strip()!.s1!.zones.length} irisan(M15,H1)=${strip()!.overlaps} candleH1=${h1.raw.length} tertutup=${h1.closed.length}');
        for (final z in h1.zones) {
          log('H1 zona: ${z.bull ? 'bull' : 'bear'} ${z.lo}-${z.hi} mulai ${z.t} status=${z.status}');
        }
        final d = st().data;
        final zs = [...h1.zones]..sort((a, b) => b.t.compareTo(a.t));
        var n = 0;
        for (final z in zs.take(2)) {
          var idx = 0;
          for (var i = 0; i < d.length; i++) {
            if (!d[i].t.isAfter(z.t)) idx = i;
          }
          st().setState(() {
            st().count = 120;
            st().off = (d.length - (idx + 61)).toDouble();
          });
          await t.pump(const Duration(milliseconds: 500));
          final sl = d.sublist(st().off > 0 ? (d.length - st().off - st().count).clamp(0, d.length).toInt() : 0, (d.length - st().off).clamp(0, d.length).toInt());
          final vlo = sl.map((c) => c.l).reduce((a, b) => a < b ? a : b), vhi = sl.map((c) => c.h).reduce((a, b) => a > b ? a : b);
          log('H1 shot${n + 1}: zona H1 ${z.bull ? 'bull' : 'bear'} ${z.lo}-${z.hi} mulai ${z.t} idx=$idx; rentang harga chart terlihat ~$vlo-$vhi; zona dalam rentang=${z.hi >= vlo && z.lo <= vhi}');
          await viewTop(chart.first, alignment: 0.0);
          await shot('11_ON_OB2_H1_zona${n + 1}');
          n++;
        }
      }
      await tapText('OB2: 1 jam', of: Chip);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      await t.tap(find.text('5 mnt').last);
      await t.pump(const Duration(milliseconds: 300));
      expect(await waitUntil(() => strip()?.s2?.tf == '5m', secs: 120), isTrue);
    });

    Future<void> ganti(String code, String shotName) async {
      var salah = 0, sampel = 0;
      final futureLoad = st().loadCode(code);
      void cek() {
        final s = strip();
        final a = st();
        if (s == null || a.data.isEmpty || a.loadedCode.isEmpty) return;
        for (final src in [s.s1, s.s2]) {
          if (src == null) continue;
          sampel++;
          final r = src.raw.last.c / a.data.last.c;
          if (r < 0.8 || r > 1.25) {
            salah++;
            log('  CAMPUR! loadedCode=${a.loadedCode} chart=${a.data.last.c} OB-sumber=${src.raw.last.c} tf=${src.tf}');
          }
        }
      }

      final ok = await waitUntil(() => st().loadedCode == code && !st().loading && st().data.isNotEmpty, secs: 120, each: cek);
      await futureLoad;
      expect(ok, isTrue, reason: 'gagal memuat $code err=${st().err}');
      bool baru() => strip()?.s1 != null && strip()?.s2 != null && (strip()!.s1!.raw.last.c / st().data.last.c) > 0.8 && (strip()!.s1!.raw.last.c / st().data.last.c) < 1.25;
      var done = await waitUntil(baru, secs: 70, each: cek);
      if (!done) {
        log('  sumber belum lengkap: {s.failed} -> aktifkan ulang Multi OB (memicu muat ulang)'.replaceAll('{s.failed}', '${strip()?.failed}'));
        await tapText('Multi OB', of: FilterChip);
        await t.pump(const Duration(milliseconds: 500));
        await tapText('Multi OB', of: FilterChip);
        done = await waitUntil(baru, secs: 120, each: cek);
      }
      final s = strip()!;
      log('ganti $code: gagalDimuat=${s.failed} chartClose=${st().data.last.c} s1close=${s.s1?.raw.last.c} s2close=${s.s2?.raw.last.c} sampel=$sampel campur=$salah dimuatSimbolBaru=$done zona15=${s.s1?.zones.length} zona5=${s.s2?.zones.length}');
      expect(salah, 0, reason: 'data OB simbol lama tampil bersama chart simbol baru');
      expect(done, isTrue);
      await viewTop(chart.first, alignment: 0.0);
      await shot(shotName);
    }

    await step('ganti_simbol_BTCUSD', () => ganti('BTCUSD', '08_ON_simbol_BTCUSD'));
    await step('ganti_simbol_kembali_XAUUSD', () => ganti('XAUUSD', '09_ON_kembali_XAUUSD'));

    await step('multiob_OFF_kembali', () async {
      await tapText('Multi OB', of: FilterChip);
      await t.pump(const Duration(milliseconds: 500));
      expect(st().mobOn, isFalse);
      expect(find.byType(MobStrip), findsNothing);
    });
    await shot('10_OFF_kembali');
    log('RINGKAS gagal=$fails');
    expect(fails, 0);
  });
}
