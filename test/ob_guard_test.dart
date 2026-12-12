import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/ob_confirm.dart';
import 'package:saham_teori/ob_fib.dart';
import 'package:saham_teori/ob_strength.dart';
import 'package:saham_teori/smc.dart';

String src(String f) => File('lib/$f').readAsStringSync();

List<Candle> walk(int n, int seed) {
  final r = math.Random(seed);
  final t0 = DateTime.utc(2026, 1, 5);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p, c = o + (r.nextDouble() - 0.5) * 1.2;
    out.add(Candle(t0.add(Duration(minutes: 15 * i)), o, math.max(o, c) + r.nextDouble() * 0.4, math.min(o, c) - r.nextDouble() * 0.4, c, 0));
    p = c;
  }
  return out;
}

/// Sidik jari lengkap hasil analyzeSmc: struktur, break (+metadata displacement), OB/FVG/IFVG (+status), setup (sinyal SMC lama).
String fp(Smc s) {
  final b = StringBuffer('${s.trend}|${s.trendMajor}|${s.price}|${s.atr}|${s.sweep}|${s.eq}|${s.pd}\n');
  for (final x in s.allBreaks) {
    b.writeln('B ${x.from} ${x.to} ${x.p} ${x.bull} ${x.choch} ${x.prevTrend} ${x.displacement} ${x.dirOk} ${x.dispBodyAtr} ${x.dispRatio} ${x.dispFvg} ${x.confirmedAt}');
  }
  for (final z in [...s.obs, ...s.fvgs, ...s.hist]) {
    b.writeln('Z ${z.kind} ${z.from} ${z.brk} ${z.lo} ${z.hi} ${z.bull} ${z.status.name} ${z.touches} ${z.firstTouchIdx} ${z.wickOnly} ${z.depth}');
  }
  final u = s.setup;
  b.writeln(u == null ? 'S -' : 'S ${u.buy} ${u.ref} ${u.lo} ${u.hi} ${u.entry} ${u.sl} ${u.tp1} ${u.tp2} ${u.rr} ${u.inZone} ${u.touches}');
  return b.toString();
}

void main() {
  group('regresi: modul OB tidak mengubah hasil analyzeSmc dan sinyal SMC lama', () {
    for (final seed in [3, 11, 42]) {
      test('seed $seed', () {
        final d = walk(400, seed);
        final s = analyzeSmc(d)!;
        final before = fp(s);
        expect(fp(analyzeSmc(d)!), before); // deterministik
        // jalankan seluruh modul OB pada objek yang sama
        for (final z in s.obs) {
          final b = obBreakOf(s, z);
          final fib = obFibFor(d, s, z);
          scoreOb(d, z, b, htf: ObHtf.with_, fib: fib);
          obId('X', '15m', d, z);
          evalObConfirm(d.sublist(300), s.allBreaks, bull: z.bull, zLo: z.lo, zHi: z.hi, since: d[100].t);
        }
        expect(fp(s), before); // objek yang sama tidak dimutasi
        expect(fp(analyzeSmc(d)!), before); // analisis ulang sesudah modul OB berjalan: identik
      });
    }
  });

  group('perlindungan kode', () {
    test('autoscan.dart: tepat satu import dan satu pemanggilan ObAlert.check, tanpa try/catch tambahan', () {
      final s = src('autoscan.dart');
      expect(RegExp("import 'ob_alert.dart';").allMatches(s).length, 1);
      expect(RegExp(r'ObAlert\.').allMatches(s).length, 1);
      final lines = s.split('\n');
      final i = lines.indexWhere((l) => l.trim() == 'await ObAlert.check(code, iv, d, recent: all);');
      expect(i, greaterThan(0));
      expect(lines[i - 1].trim(), '} catch (_) {}'); // tepat sesudah blok ZoneAlert yang sudah ada
    });

    test('workflow uji OB: push hanya feature/ob-strength, tanpa build, rilis, atau rahasia', () {
      final w = File('.github/workflows/ob_test.yml').readAsStringSync();
      expect(w.contains('workflow_dispatch'), isTrue);
      expect(RegExp(r'^\s*(pull_request|pull_request_target|schedule|release|workflow_run|create|delete):', multiLine: true).hasMatch(w), isFalse);
      // blok pemicu (antara 'on:' dan 'permissions:'): push hanya boleh dengan daftar branch persis [feature/ob-strength]
      final on = w.substring(w.indexOf('\non:'), w.indexOf('\npermissions:'));
      final pushes = RegExp(r'^\s{2}push:', multiLine: true).allMatches(on).length;
      expect(pushes, 1);
      final lines = [for (final l in on.split('\n')) if (l.trim().isNotEmpty && !l.trim().startsWith('#')) l.trim()];
      final i = lines.indexOf('push:');
      expect(lines[i + 1], 'branches:');
      expect(lines[i + 2], '- feature/ob-strength');
      expect(lines[i + 3], 'workflow_dispatch:'); // tidak ada branch lain, tags, paths, atau branches-ignore
      expect(on.contains('branches-ignore'), isFalse);
      expect(on.contains('tags'), isFalse);
      expect(on.contains('main'), isFalse);
      expect(on.contains('*'), isFalse);
      final low = w.toLowerCase();
      for (final bad in ['flutter build', 'gh release', 'secrets.', 'apk', 'contents: write', 'keystore']) {
        expect(low.contains(bad), isFalse, reason: bad);
      }
      for (final good in ['flutter analyze', 'test/ob_*_test.dart', 'flutter test --reporter expanded', 'contents: read']) {
        expect(w.contains(good), isTrue, reason: good);
      }
    });

    test('workflow APK OB-Test: hanya push feature/ob-strength, artifact saja, tanpa Release/secret/kunci produksi', () {
      final w = File('.github/workflows/ob_apk.yml').readAsStringSync();
      final on = w.substring(w.indexOf('\non:'), w.indexOf('\npermissions:'));
      final lines = [for (final l in on.split('\n')) if (l.trim().isNotEmpty && !l.trim().startsWith('#')) l.trim()];
      expect(lines, ['on:', 'push:', 'branches:', '- feature/ob-strength']); // tidak ada dispatch/tag/branch lain
      expect(w.contains('contents: read'), isTrue);
      final low = w.toLowerCase();
      for (final bad in ['gh release', 'release create', 'secrets.', 'ks_', 'keystore', '.jks', 'contents: write', 'sahamteori2026', 'pull_request', 'schedule:']) {
        expect(low.contains(bad), isFalse, reason: bad);
      }
      for (final good in [
        'com.fauzi.saham_teori.obtest',
        'Saham Teori OB-Test',
        '--build-number=2000000000',
        'signingConfigs.getByName("debug")',
        'actions/upload-artifact@v4',
        'retention-days: 7',
        'if-no-files-found: error',
      ]) {
        expect(w.contains(good), isTrue, reason: good);
      }
    });

    test('modul ob_* tidak mengimpor jalur sinyal/notifikasi lama', () {
      for (final f in ['ob_config.dart', 'ob_strength.dart', 'ob_fib.dart', 'ob_confirm.dart', 'ob_alert.dart', 'ob_panel.dart']) {
        final s = src(f);
        for (final bad in ['notifier.dart', 'monitor.dart', 'decision.dart', 'autoscan.dart', 'zonealert.dart', 'learner.dart', 'confluence.dart', 'shadowlog.dart', 'signals.dart']) {
          expect(s.contains("'$bad'"), isFalse, reason: '$f mengimpor $bad');
        }
      }
    });

    test('ObAlert memakai kanal sendiri, bukan kanal sinyal lama', () {
      final s = src('ob_alert.dart');
      expect(s.contains("'new_setup'"), isFalse);
      expect(s.contains("'zone_touch'"), isFalse);
      expect(s.contains("'ob_watch'"), isTrue);
      expect(s.contains("'ob_setup'"), isTrue);
    });

    test('hanya modul OB membaca smc/mtf; tidak ada pemanggilan applyZoneStatus atau pembuatan zona', () {
      for (final f in ['ob_strength.dart', 'ob_fib.dart', 'ob_confirm.dart', 'ob_alert.dart']) {
        final s = src(f);
        expect(s.contains('applyZoneStatus'), isFalse, reason: f);
        expect(s.contains('SmcParams.'), isFalse, reason: f); // parameter SMC tidak diubah
      }
    });
  });
}
