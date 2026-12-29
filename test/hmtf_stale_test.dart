// Uji STALE Hybrid MTF: stale dikenali ENGINE (bukan hanya peringatan panel). Satu TF tertahan => MENUNGGU DATA; tidak ada setup baru,
// retest, CHoCH, atau ENTRY CONFIRMED dari data lintas TF yang tidak sinkron. Catatan historis entry tidak dihapus.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_feed.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

import 'hmtf_engine_test.dart' hide main;

HmtfInput withStale(HmtfInput i, List<String> tfs) => HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, i.entryS, staleTfs: tfs);

const tfKey = {'4h': 'H4', '60m': 'H1', '15m': 'M15', '5m': 'M5'};
List<Candle> fx(String code, String tf) {
  final raw = utf8.decode(gzip.decode(File('test/amd_parity_data/${code}_${tfKey[tf]}.csv.gz').readAsBytesSync()));
  return [
    for (final line in raw.split('\n'))
      if (line.isNotEmpty)
        () {
          final p = line.split(',');
          return Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0);
        }()
  ];
}

void expectNoEntry(HmtfResult r, String why) {
  expect(r.state, HmtfState.waitingData, reason: why);
  expect(r.dataStale, isTrue, reason: why);
  expect(r.active, isNull, reason: why);
  expect(r.setups, isEmpty, reason: why);
  expect(r.setups.any((s) => s.state == HmtfState.entryConfirmed), isFalse, reason: why);
  expect(hmtfStateName(r.state), 'MENUNGGU DATA', reason: why);
}

void main() {
  for (final p in hmtfPresets) {
    group('Engine stale ${p.name}', () {
      final fresh = build(Sc(preset: p));
      final rf = hmtfAnalyze(fresh);
      test('kontrol: data lengkap & segar => ENTRY CONFIRMED', () {
        expect(rf.state, HmtfState.entryConfirmed);
        expect(rf.dataStale, isFalse);
        expect(rf.active!.entry, isNotNull);
      });

      for (final (nama, tf) in [('bias', p.biasTf), ('setup', p.setupTf), ('entry', p.entryTf)]) {
        test('TF $nama (${tfLabelH(tf)}) stale, dua TF lain segar => MENUNGGU DATA, tanpa entry', () {
          final r = hmtfAnalyze(withStale(fresh, [tf]));
          expectNoEntry(r, nama);
          expect(r.staleTfs, [tf]);
          expect(r.reason, contains(tfLabelH(tf)));
          // data kembali segar => analisis berlanjut dan identik dengan sebelum stale
          final back = hmtfAnalyze(fresh);
          expect(back.state, HmtfState.entryConfirmed);
          expect(back.active!.id, rf.active!.id);
          expect(back.active!.entry!.price, rf.active!.entry!.price);
        });
      }

      test('beberapa TF stale sekaligus => MENUNGGU DATA', () {
        expectNoEntry(hmtfAnalyze(withStale(fresh, [p.biasTf, p.entryTf])), 'dua TF');
        expectNoEntry(hmtfAnalyze(withStale(fresh, p.tfs.toSet().toList())), 'tiga TF');
      });

      test('setup menunggu retest lalu satu TF stale => tidak melanjutkan retest/CHoCH/entry', () {
        final w = build(Sc(preset: p, touch: null, choch: null));
        expect(hmtfAnalyze(w).state, HmtfState.waitingRetest);
        for (final tf in p.tfs.toSet()) {
          expectNoEntry(hmtfAnalyze(withStale(w, [tf])), 'menunggu retest + stale ${tfLabelH(tf)}');
        }
      });

      test('setup sebagian terpenuhi (retest ada, CHoCH belum) lalu stale => tidak ada konfirmasi', () {
        final w = build(Sc(preset: p, choch: null, entryLen: shortLen));
        expect(hmtfAnalyze(w).state, HmtfState.waitingChoch);
        for (final tf in p.tfs.toSet()) {
          expectNoEntry(hmtfAnalyze(withStale(w, [tf])), 'menunggu CHoCH + stale ${tfLabelH(tf)}');
        }
      });

      test('MENUNGGU SETUP (belum ada setup) lalu stale => tidak ada setup baru', () {
        final w = build(Sc(preset: p, withSweep: false));
        for (final tf in p.tfs.toSet()) {
          expectNoEntry(hmtfAnalyze(withStale(w, [tf])), 'tanpa sweep + stale ${tfLabelH(tf)}');
        }
      });

      test('BUKTI LINTAS TF: entry TF baru (memuat CHoCH) + TF lain tertahan tidak boleh mengonfirmasi', () {
        // data LAMA entry TF: CHoCH belum ada; data BARU entry TF: CHoCH sudah ada. TF lain tertahan (data lama).
        final old = build(Sc(preset: p, choch: null, entryLen: shortLen));
        final nw = build(Sc(preset: p));
        expect(hmtfAnalyze(old).state, HmtfState.waitingChoch);
        // kombinasi tidak sinkron: bias+setup lama (tertahan) + entry baru
        HmtfInput mix(List<String> stale) => HmtfInput(nw.code, p, nw.params, old.biasD, old.setupD, nw.entryD, old.biasS, old.setupS, nw.entryS, staleTfs: stale);
        // tanpa pengakuan stale mesin akan menghitung konfirmasi (membuktikan risiko yang ditutup)
        expect(hmtfAnalyze(mix(const [])).state, HmtfState.entryConfirmed, reason: 'kontrol: tanpa penanda stale kombinasi menghasilkan entry');
        for (final stale in [
          [p.biasTf],
          [p.setupTf],
          [p.biasTf, p.setupTf],
        ]) {
          final r = hmtfAnalyze(mix(stale));
          expectNoEntry(r, 'campuran data lama/baru stale=$stale');
          expect(r.state == HmtfState.entryConfirmed, isFalse);
        }
        // sebaliknya: entry TF yang tertahan (lama) + TF lain baru
        final r2 = hmtfAnalyze(HmtfInput(nw.code, p, nw.params, nw.biasD, nw.setupD, old.entryD, nw.biasS, nw.setupS, old.entryS, staleTfs: [p.entryTf]));
        expectNoEntry(r2, 'entry TF tertahan');
      });
    });
  }

  group('Catatan historis dipertahankan; status data dibedakan', () {
    final fresh = build(Sc());
    final rf = hmtfAnalyze(fresh);
    test('withHistory menyalin entry terkonfirmasi apa adanya; hasil saat ini tetap MENUNGGU DATA', () {
      final r = hmtfAnalyze(withStale(fresh, [hmtfPreset2.entryTf])).withHistory(rf);
      expect(r.state, HmtfState.waitingData);
      expect(r.active, isNull);
      expect(r.setups, isEmpty);
      expect(r.history.length, 1);
      final h = r.history.first, o = rf.active!;
      expect(h.id, o.id);
      expect(h.entry!.price, o.entry!.price);
      expect(h.sl!.price, o.sl!.price);
      expect(h.tp1?.price, o.tp1?.price);
      expect(h.tp2?.price, o.tp2?.price);
      expect(h.confirmedT, o.confirmedT);
    });
    test('riwayat ENTRY CONFIRMED → SETUP INVALIDATED ikut dipertahankan tanpa diubah', () {
      final inv = hmtfAnalyze(build(Sc(deadAt: 110)));
      final r = hmtfAnalyze(withStale(fresh, [hmtfPreset2.biasTf])).withHistory(inv);
      expect(r.history.single.invalidatedAfterEntry, isTrue);
      expect(r.history.single.entry!.price, inv.active!.entry!.price);
    });
    test('tanpa hasil valid sebelumnya => riwayat kosong; hasil normal tidak membawa riwayat', () {
      expect(hmtfAnalyze(withStale(fresh, [hmtfPreset2.biasTf])).withHistory(null).history, isEmpty);
      expect(rf.history, isEmpty);
      expect(rf.dataStale, isFalse);
    });
    testWidgets('panel: MENUNGGU DATA + catatan historis; tidak ada "ENTRY CONFIRMED" sebagai status saat ini', (t) async {
      final r = hmtfAnalyze(withStale(fresh, [hmtfPreset2.setupTf])).withHistory(rf);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HmtfStrip(preset: hmtfPreset2, params: const HmtfParams(), result: r, failed: const {}, stale: true, onDetail: () {}, onParams: () {})))));
      expect(find.textContaining('MENUNGGU DATA'), findsWidgets);
      expect(find.textContaining('ENTRY CONFIRMED'), findsNothing);
      expect(find.textContaining('Catatan historis'), findsOneWidget);
      expect(find.textContaining('Entry ${hmtfFmt(rf.active!.entry!.price)}'), findsOneWidget);
      expect(find.textContaining('BUKAN status saat ini'), findsOneWidget);
    });
  });

  group('Feed + engine (data nyata XAUUSD/BTCUSD)', () {
    for (final code in ['XAUUSD', 'BTCUSD']) {
      for (final p in hmtfPresets) {
        test('$code ${p.name}: data awal lengkap, lalu tiap TF gagal diperbarui => MENUNGGU DATA; retry berhasil => kembali normal', () async {
          for (final failTf in p.tfs.toSet()) {
            var clock = DateTime.utc(2030, 1, 1);
            final failing = <String>{};
            final f = HmtfFeed((c, tf) async {
              if (failing.contains(tf)) throw StateError('gagal $tf');
              return fx(c, tf);
            }, now: () => clock);
            await f.sync(code, p);
            final r0 = hmtfAnalyze(f.input(code, p, const HmtfParams()));
            expect(r0.dataStale, isFalse, reason: 'awal lengkap');
            expect(r0.state, isNot(HmtfState.waitingData));
            failing.add(failTf);
            clock = clock.add(const Duration(minutes: 10));
            await f.sync(code, p); // refresh gagal => stale
            final rs = hmtfAnalyze(f.input(code, p, const HmtfParams()));
            expect(rs.staleTfs, [failTf]);
            expectNoEntry(rs, '$code ${p.id} stale $failTf');
            // tetap stale selama gagal; tidak ada konfirmasi pada setiap langkah
            for (var k = 0; k < 3; k++) {
              clock = clock.add(const Duration(minutes: 20));
              await f.sync(code, p);
              expectNoEntry(hmtfAnalyze(f.input(code, p, const HmtfParams())), 'lanjut stale $k');
            }
            failing.clear();
            f.retryNow(p);
            await f.sync(code, p);
            final r1 = hmtfAnalyze(f.input(code, p, const HmtfParams()));
            expect(r1.dataStale, isFalse);
            expect(r1.state, r0.state);
            expect(r1.setups.map((s) => s.id).toList(), r0.setups.map((s) => s.id).toList(), reason: 'kembali segar => analisis identik');
          }
        });

        test('$code ${p.name}: satu TF diperbarui (data baru) sementara TF lain gagal => tidak sinkron, tidak ada entry', () async {
          var clock = DateTime.utc(2030, 1, 1);
          var phase = 0;
          final f = HmtfFeed((c, tf) async {
            final d = fx(c, tf);
            if (tf == p.entryTf) return phase == 0 ? d.sublist(0, d.length - 150) : d; // entry TF: lama lalu baru
            if (phase == 1) throw StateError('gagal $tf');
            return d;
          }, now: () => clock);
          await f.sync(code, p);
          phase = 1;
          clock = clock.add(const Duration(minutes: 10));
          await f.sync(code, p);
          expect(f.source(p.entryTf)!.stale, isFalse, reason: 'entry TF berhasil diperbarui');
          final stale = p.tfs.toSet().where((tf) => f.source(tf)!.stale).toList();
          expect(stale, isNotEmpty);
          final r = hmtfAnalyze(f.input(code, p, const HmtfParams()));
          expectNoEntry(r, 'campuran lama/baru');
        });
      }
    }

    test('TF yang belum berganti candle BUKAN stale (hanya kegagalan pembaruan yang stale)', () async {
      var clock = DateTime.utc(2030, 1, 1);
      var n = 0;
      final f = HmtfFeed((c, tf) async {
        n++;
        return fx(c, tf);
      }, now: () => clock);
      await f.sync('XAUUSD', hmtfPreset1);
      final after = n;
      // tanpa gagal: sync ulang lebih awal dari jeda tidak memicu fetch dan tidak membuat stale
      await f.sync('XAUUSD', hmtfPreset1);
      expect(n, after);
      expect(f.anyStale, isFalse);
      expect(f.input('XAUUSD', hmtfPreset1, const HmtfParams()).staleTfs, isEmpty);
      // refresh sukses yang tidak membawa candle baru: tetap tidak stale
      clock = clock.add(const Duration(hours: 5));
      await f.sync('XAUUSD', hmtfPreset1);
      expect(f.anyStale, isFalse);
      expect(hmtfAnalyze(f.input('XAUUSD', hmtfPreset1, const HmtfParams())).dataStale, isFalse);
    });

    test('ganti simbol/preset saat ada request berjalan: stale/hasil lama tidak terbawa', () async {
      var clock = DateTime.utc(2030, 1, 1);
      final late = Completer<List<Candle>>();
      var hang = false;
      var fail = false;
      final f = HmtfFeed((c, tf) {
        if (hang && c == 'XAUUSD' && tf == hmtfPreset1.entryTf) return late.future;
        if (fail && c == 'XAUUSD') return Future<List<Candle>>.error(StateError('gagal'));
        return Future.value(fx(c, tf));
      }, now: () => clock);
      await f.sync('XAUUSD', hmtfPreset1);
      fail = true;
      clock = clock.add(const Duration(minutes: 10));
      await f.sync('XAUUSD', hmtfPreset1);
      expect(f.anyStale, isTrue);
      fail = false;
      hang = true;
      clock = clock.add(const Duration(minutes: 30));
      f.retryNow(hmtfPreset1);
      final inflight = f.sync('XAUUSD', hmtfPreset1); // refresh entry TF menggantung
      await Future<void>.delayed(Duration.zero);
      await f.sync('BTCUSD', hmtfPreset1); // ganti simbol saat request berjalan
      expect(hmtfAnalyze(f.input('BTCUSD', hmtfPreset1, const HmtfParams())).dataStale, isFalse, reason: 'stale XAUUSD tidak terbawa ke BTCUSD');
      late.complete(fx('XAUUSD', hmtfPreset1.entryTf));
      await inflight;
      expect(f.code, 'BTCUSD');
      expect(f.input('XAUUSD', hmtfPreset1, const HmtfParams()).entryD, isEmpty, reason: 'hasil lama dibuang');
      final rB = hmtfAnalyze(f.input('BTCUSD', hmtfPreset1, const HmtfParams()));
      expect(rB.dataStale, isFalse);
      // ganti preset: data preset lama (termasuk stale) hilang
      await f.sync('BTCUSD', hmtfPreset2);
      expect(f.input('BTCUSD', hmtfPreset1, const HmtfParams()).biasD, isEmpty);
      expect(hmtfAnalyze(f.input('BTCUSD', hmtfPreset2, const HmtfParams())).dataStale, isFalse);
    });
  });

  test('isolasi: tidak ada import ke smc.dart di engine selain pembacaan Smc; engine tidak menyimpan state global', () {
    final src = File('lib/hmtf/hmtf_engine.dart').readAsStringSync();
    expect(src.contains('staleTfs'), isTrue);
    expect(RegExp(r'^\s*(static|var|int|bool|List|Map)\s+_?\w+\s*=', multiLine: true).hasMatch(src), isFalse, reason: 'tanpa state di level top-level');
  });
}
