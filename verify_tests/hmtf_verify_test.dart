// VERIFIKASI AKHIR (sementara, cabang validasi): menguji perilaku yang diminta pemeriksaan, tanpa mengubah kode fitur.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_feed.dart';
import 'package:saham_teori/hmtf/hmtf_overlay.dart';
import 'package:saham_teori/hmtf/hmtf_panel.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';
import 'package:saham_teori/smc.dart';

import 'hmtf_engine_test.dart' hide main;
import 'hmtf_ui_test.dart' show raster, px;

void v(String s) => print('VERIFY $s'); // ignore: avoid_print

List<Candle> series(String tf, int n, {int seed = 5}) {
  final dur = ivDur(tf);
  final ms = dur.inMilliseconds;
  final lastOpen = (DateTime.now().millisecondsSinceEpoch ~/ ms) * ms;
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + ((i * 7 + seed) % 11 - 5) * 0.2;
    out.add(Candle(DateTime.fromMillisecondsSinceEpoch(lastOpen - (n - 1 - i) * ms), o, (o > c ? o : c) + 0.3, (o < c ? o : c) - 0.3, c, 0));
    p = c;
  }
  return out;
}

List<Candle> loadFx(String key) {
  final raw = utf8.decode(gzip.decode(File('test/amd_parity_data/$key.csv.gz').readAsBytesSync()));
  return [
    for (final line in raw.split('\n'))
      if (line.isNotEmpty)
        () {
          final p = line.split(',');
          return Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0);
        }()
  ];
}

void main() {
  group('V1 konsistensi status ENTRY CONFIRMED → SETUP INVALIDATED', () {
    final base = hmtfAnalyze(build(Sc()));
    final invR = hmtfAnalyze(build(Sc(deadAt: 110)));
    final b = base.active!, s = invR.active!;

    testWidgets('panel: status, riwayat entry, waktu konfirmasi, SL/TP historis, alasan', (t) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: HmtfStrip(preset: hmtfPreset2, params: const HmtfParams(), result: invR, failed: const {}, stale: false, onDetail: () {}, onParams: () {})))));
      expect(find.textContaining('ENTRY CONFIRMED'), findsWidgets);
      expect(find.textContaining('SETUP INVALIDATED'), findsWidgets);
      expect(find.textContaining('Riwayat entry ${hmtfFmt(s.entry!.price)}'), findsOneWidget);
      expect(find.textContaining('konfirmasi ${hmtfTime(s.confirmedT!)}'), findsOneWidget);
      expect(find.textContaining('SL ${hmtfFmt(s.sl!.price)}'), findsOneWidget);
      expect(find.textContaining('TP1 ${hmtfFmt(s.tp1!.price)}'), findsOneWidget);
      expect(find.textContaining('catatan historis'), findsOneWidget);
      v('panel OK: entry=${s.entry!.price} sl=${s.sl!.price} tp1=${s.tp1?.price} tp2=${s.tp2?.price} konfirmasi=${s.confirmedT} invalid=${s.invalidT}');
    });

    testWidgets('rincian setup: status lengkap, level historis, waktu konfirmasi, alasan', (t) async {
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      showHmtfDetail(ctx, hmtfPreset2, const HmtfParams(), invR);
      await t.pumpAndSettle();
      expect(find.textContaining('ENTRY CONFIRMED → SETUP INVALIDATED'), findsWidgets);
      expect(find.textContaining('historis saat konfirmasi'), findsOneWidget);
      expect(find.textContaining('dikonfirmasi ${hmtfTime(s.confirmedT!)}'), findsOneWidget);
      expect(find.textContaining('Entry ${hmtfFmt(s.entry!.price)}'), findsOneWidget);
      expect(find.textContaining('• SETUP INVALIDATED ${hmtfTime(s.invalidT!)}'), findsOneWidget);
      expect(find.textContaining(s.id), findsNothing, reason: 'ID bukan teks UI, tetapi ID event ada di rantai');
    });

    test('riwayat: setup yang sama (ID) tetap ada di daftar setups; tidak diganti/dihapus', () {
      expect(invR.setups.where((x) => x.id == b.id).length, 1);
      expect(invR.setups.length, base.setups.length);
      expect(s.id, b.id);
      expect(invR.setups.firstWhere((x) => x.id == s.id).invalidatedAfterEntry, isTrue);
    });

    test('data tidak berubah setelah invalidasi: ID, entry, SL, TP1, TP2, RR, waktu konfirmasi, rantai event', () {
      expect(s.entry!.price, b.entry!.price);
      expect(s.entry!.basis, b.entry!.basis);
      expect(s.sl!.price, b.sl!.price);
      expect(s.tp1?.price, b.tp1?.price);
      expect(s.tp2?.price, b.tp2?.price);
      expect(s.rr, b.rr);
      expect(s.confirmedT, b.confirmedT);
      expect(s.chain.map((e) => e.id).toList(), b.chain.map((e) => e.id).toList());
      expect(s.state, HmtfState.entryConfirmed);
    });

    test('waktu nyata: potongan data sebelum dan sesudah penembusan OB menghasilkan nilai historis identik', () {
      // CHoCH di indeks 170, OB ditembus di indeks 185 (data entry M5). Panjang data bervariasi = waktu berjalan.
      final out = <String>[];
      for (final len in [176, 184, 185, 186, 190, 250, 400]) {
        final r = hmtfAnalyze(build(Sc(deadAt: 110, entryLen: len)));
        final x = r.active!;
        expect(x.state, HmtfState.entryConfirmed, reason: 'len=$len ${r.reason}');
        expect(x.id, b.id, reason: 'len=$len');
        expect(x.entry!.price, b.entry!.price);
        expect(x.sl!.price, b.sl!.price);
        expect(x.tp1?.price, b.tp1?.price);
        expect(x.tp2?.price, b.tp2?.price);
        expect(x.confirmedT, b.confirmedT);
        out.add('len=$len invalid=${x.invalidatedAfterEntry}');
      }
      v('urutan waktu: ${out.join(' | ')}');
      // sebelum penembusan: belum invalid; sesudah: invalid
      expect(hmtfAnalyze(build(Sc(deadAt: 110, entryLen: 180))).active!.invalidatedAfterEntry, isFalse);
      expect(hmtfAnalyze(build(Sc(deadAt: 110, entryLen: 300))).active!.invalidatedAfterEntry, isTrue);
    });

    test('overlay: garis Entry/SL/TP historis tetap digambar di posisi sama setelah invalidasi (redup), OB berlabel SETUP INVALIDATED', () async {
      const w = 700;
      double x(int i) => 10.0 + i * 2;
      double y(double p) => 300 - (p - 85) * 7.5;
      final ib = build(Sc()), ii = build(Sc(deadAt: 110));
      final ob = await raster(hmtfOverlay(chart: ib.entryD, setup: b, preset: hmtfPreset2), const Size(700, 300), x, y, 0, ib.entryD.length);
      final oi = await raster(hmtfOverlay(chart: ii.entryD, setup: s, preset: hmtfPreset2), const Size(700, 300), x, y, 0, ii.entryD.length);
      int count(ByteData d, double price, bool red) {
        var n = 0;
        final yy = y(price).round();
        for (var r = yy - 1; r <= yy + 1; r++) {
          for (var xx = 420; xx < 560; xx++) {
            final q = px(d, w, xx, r);
            if (q[3] > 20 && (red ? q[0] > q[1] + 25 : q[1] > q[0] + 25)) n++;
          }
        }
        return n;
      }

      expect(count(ob, b.sl!.price, true), greaterThan(5));
      expect(count(oi, s.sl!.price, true), greaterThan(5), reason: 'SL historis tetap tergambar');
      expect(count(oi, s.tp1!.price, false), greaterThan(5), reason: 'TP1 historis tetap tergambar');
      // redup: alpha rata-rata garis lebih kecil dari yang aktif
      int maxA(ByteData d, double price) {
        var m = 0;
        final yy = y(price).round();
        for (var r = yy - 1; r <= yy + 1; r++) {
          for (var xx = 420; xx < 560; xx++) {
            final a = px(d, w, xx, r)[3];
            if (a > m) m = a;
          }
        }
        return m;
      }

      expect(maxA(oi, s.sl!.price), lessThan(maxA(ob, b.sl!.price)));
      final src = File('lib/hmtf/hmtf_overlay.dart').readAsStringSync();
      expect(src.contains("s.invalidatedAfterEntry ? ' • SETUP INVALIDATED'"), isTrue);
      expect(src.contains('s.state == HmtfState.entryConfirmed && ch != null'), isTrue, reason: 'level digambar berdasarkan state, bukan terminal');
    });

    test('tidak ada klasifikasi hasil transaksi (rugi/untung/menang/kalah/PnL) di modul Hybrid MTF', () {
      final bad = RegExp(r'rugi|untung|\bloss\b|profit|pnl|menang|kalah|win ?rate|stopped|stop[- ]?out|hasil transaksi', caseSensitive: false);
      for (final f in Directory('lib/hmtf').listSync().whereType<File>()) {
        final src = f.readAsStringSync();
        expect(bad.hasMatch(src), isFalse, reason: f.path);
      }
      // kondisi lanjutan hanya menyimpan waktu + alasan; tidak ada field hasil/skor
      final t = File('lib/hmtf/hmtf_types.dart').readAsStringSync();
      expect(t.contains('invalidReason') && t.contains('invalidT'), isTrue);
    });

    test('invalidasi SEBELUM konfirmasi: tidak ada entry, SL, TP, waktu konfirmasi', () {
      final cases = <String, Sc>{
        'OB tembus sebelum retest': Sc(touch: null, choch: null, deadAt: 50),
        'OB tembus sesudah retest sebelum CHoCH': Sc(choch: null, deadAt: 92),
        'OB tembus sebelum CHoCH muncul': Sc(choch: 100, deadAt: 96),
        'bias berbalik sebelum konfirmasi': Sc(biasFlipAfter: true, biasFlipTo: 20),
        'bias berbalik saat menunggu retest': Sc(touch: null, choch: null, biasFlipAfter: true),
      };
      for (final e in cases.entries) {
        final r = hmtfAnalyze(build(e.value));
        final x = r.active!;
        expect(r.state, HmtfState.invalidated, reason: '${e.key}: ${r.reason}');
        expect(x.entry, isNull, reason: e.key);
        expect(x.sl, isNull);
        expect(x.tp1, isNull);
        expect(x.tp2, isNull);
        expect(x.confirmedT, isNull);
        expect(x.invalidatedAfterEntry, isFalse);
        v('invalid-sebelum-konfirmasi OK: ${e.key} → ${hmtfStateName(r.state)}');
      }
    });
  });

  group('V2 feed: stale, retry, request ganda, hasil lama', () {
    test('stale: sumber lama dipertahankan tetapi DITANDAI stale; tidak dianggap terbaru (anyStale, fails, retryText); retry terbatas', () async {
      var clock = DateTime.now();
      var fail = false;
      var calls = 0;
      final f = HmtfFeed((c, tf) async {
        calls++;
        if (fail) throw Exception('rate limit');
        return series(tf, 200);
      }, now: () => clock);
      await f.sync('XAUUSD', hmtfPreset2);
      expect(f.anyStale, isFalse);
      fail = true;
      clock = clock.add(const Duration(hours: 1)); // candle baru sudah seharusnya ada => due
      await f.sync('XAUUSD', hmtfPreset2);
      expect(f.anyStale, isTrue, reason: 'refresh gagal => ditandai stale');
      for (final tf in hmtfPreset2.tfs) {
        expect(f.source(tf)!.stale, isTrue);
        expect(f.fails(tf), 1);
      }
      expect(f.retryText(hmtfPreset2), isNotNull);
      // tidak ada percobaan di dalam jeda
      final c0 = calls;
      await f.sync('XAUUSD', hmtfPreset2);
      expect(calls, c0);
      // bounded
      for (var k = 0; k < 20; k++) {
        clock = clock.add(const Duration(minutes: 10));
        await f.sync('XAUUSD', hmtfPreset2);
      }
      expect(calls, 3 + 3 * f.maxTries, reason: 'total fetch awal 3 + 3 TF x maxTries; tidak tanpa batas');
      expect(f.anyExhausted(hmtfPreset2), isTrue);
      // pulih
      fail = false;
      f.retryNow(hmtfPreset2);
      await f.sync('XAUUSD', hmtfPreset2);
      expect(f.anyStale, isFalse);
      v('stale/retry OK: fetch=$calls, setelah retryNow stale=${f.anyStale}');
    });

    test('FAKTA: saat salah satu TF stale (refresh gagal) engine TETAP memakai data lama TF itu (tidak kembali ke MENUNGGU DATA)', () async {
      var clock = DateTime.now();
      var failTf = <String>{};
      final f = HmtfFeed((c, tf) async {
        if (failTf.contains(tf)) throw Exception('rate limit');
        return series(tf, 200);
      }, now: () => clock);
      await f.sync('XAUUSD', hmtfPreset2);
      final before = hmtfAnalyze(f.input('XAUUSD', hmtfPreset2, const HmtfParams()));
      failTf = {hmtfPreset2.setupTf};
      clock = clock.add(const Duration(hours: 1));
      await f.sync('XAUUSD', hmtfPreset2);
      final after = hmtfAnalyze(f.input('XAUUSD', hmtfPreset2, const HmtfParams()));
      v('setup TF stale: sebelum=${hmtfStateName(before.state)} sesudah=${hmtfStateName(after.state)} stale=${f.source(hmtfPreset2.setupTf)!.stale}');
      expect(f.source(hmtfPreset2.setupTf)!.stale, isTrue);
      // dicatat apa adanya (bukan asersi kebijakan): engine tidak menerima penanda stale
      v('engine menerima penanda stale? ${File('lib/hmtf/hmtf_engine.dart').readAsStringSync().contains('stale')}');
    });

    test('kegagalan di load awal (salah satu TF) => MENUNGGU DATA, tanpa setup/entry', () async {
      for (final p in hmtfPresets) {
        for (final bad in p.tfs) {
          final f = HmtfFeed((c, tf) async {
            if (tf == bad) throw Exception('rate limit');
            return series(tf, 200);
          });
          await f.sync('XAUUSD', p);
          final r = hmtfAnalyze(f.input('XAUUSD', p, const HmtfParams()));
          expect(r.state, HmtfState.waitingData, reason: '${p.id} gagal $bad');
          expect(r.setups, isEmpty);
          expect(r.active, isNull);
        }
      }
      v('gagal-satu-TF => MENUNGGU DATA OK untuk 2 preset x 3 TF');
    });

    test('request ganda: banyak sync() bersamaan (tick + jadwal retry) => 1 fetch per TF', () async {
      final counts = <String, int>{};
      final comp = <String, Completer<List<Candle>>>{};
      final f = HmtfFeed((c, tf) {
        counts[tf] = (counts[tf] ?? 0) + 1;
        return (comp[tf] = Completer<List<Candle>>()).future;
      });
      final futs = [for (var i = 0; i < 8; i++) f.sync('XAUUSD', hmtfPreset1)];
      await Future<void>.delayed(Duration.zero);
      // selesaikan berurutan agar loop sync() maju
      for (var round = 0; round < 3; round++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        for (final e in comp.entries.toList()) {
          if (!e.value.isCompleted) e.value.complete(series(e.key, 200));
        }
      }
      await Future.wait(futs);
      v('fetch per TF dengan 8 sync bersamaan: $counts');
      for (final tf in hmtfPreset1.tfs) {
        expect(counts[tf], 1, reason: tf);
      }
    });

    test('hasil fetch LAMA dibuang saat simbol atau preset berubah', () async {
      for (final mode in ['simbol', 'preset']) {
        final comp = <Completer<List<Candle>>>[];
        final asked = <String>[];
        final f = HmtfFeed((c, tf) {
          asked.add('$c/$tf');
          final x = Completer<List<Candle>>();
          comp.add(x);
          return x.future;
        });
        final first = f.sync('XAUUSD', hmtfPreset1);
        await Future<void>.delayed(Duration.zero);
        final second = mode == 'simbol' ? f.sync('BTCUSD', hmtfPreset1) : f.sync('XAUUSD', hmtfPreset2);
        await Future<void>.delayed(Duration.zero);
        comp.first.complete(series('4h', 200)); // hasil lama datang terlambat
        await first;
        for (final tf in hmtfPreset1.tfs) {
          expect(f.source(tf), isNull, reason: '$mode: hasil lama tidak boleh masuk ($tf)');
        }
        var done = false;
        second.then((_) => done = true);
        for (var k = 0; k < 40 && !done; k++) {
          for (final x in comp.toList()) {
            if (!x.isCompleted) x.complete(series('15m', 200));
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await second;
        v('hasil lama dibuang saat ganti $mode: OK (permintaan: ${asked.length})');
      }
    });

    test('CATATAN: simbol A→B→A cepat: hitung permintaan dan pastikan tidak ada data campur', () async {
      final comp = <(String, String, Completer<List<Candle>>)>[];
      final f = HmtfFeed((c, tf) {
        final x = Completer<List<Candle>>();
        comp.add((c, tf, x));
        return x.future;
      });
      final a1 = f.sync('XAUUSD', hmtfPreset1);
      await Future<void>.delayed(Duration.zero);
      final b1 = f.sync('BTCUSD', hmtfPreset1);
      await Future<void>.delayed(Duration.zero);
      final a2 = f.sync('XAUUSD', hmtfPreset1);
      await Future<void>.delayed(Duration.zero);
      v('A→B→A: permintaan sejauh ini ${comp.map((e) => '${e.$1}/${e.$2}').toList()}');
      for (var k = 0; k < 12; k++) {
        for (final e in comp.toList()) {
          if (!e.$3.isCompleted) e.$3.complete(series(e.$2, 200, seed: e.$1 == 'BTCUSD' ? 9 : 5));
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await Future.wait([a1, b1, a2]);
      final total = comp.length;
      final xauDup = comp.where((e) => e.$1 == 'XAUUSD' && e.$2 == '4h').length;
      v('A→B→A: total permintaan=$total, XAUUSD/H4 diminta $xauDup kali; kode aktif=${f.code}');
      expect(f.code, 'XAUUSD');
    });
  });

  group('V4 dua preset: satu engine, tanpa percampuran', () {
    test('satu fungsi engine; engine/levels/feed tidak bercabang menurut ID preset', () {
      var defs = 0;
      for (final f in Directory('lib/hmtf').listSync().whereType<File>()) {
        defs += RegExp(r'HmtfResult hmtfAnalyze\(').allMatches(f.readAsStringSync()).length;
      }
      expect(defs, 1);
      for (final n in ['hmtf_engine.dart', 'hmtf_levels.dart', 'hmtf_feed.dart', 'hmtf_overlay.dart']) {
        final src = File('lib/hmtf/$n').readAsStringSync();
        expect(RegExp(r"hmtfPreset1|hmtfPreset2|== 'p1'|== 'p2'|\.id == ").hasMatch(src), isFalse, reason: n);
      }
      v('satu hmtfAnalyze; tidak ada percabangan preset di engine/levels/feed/overlay');
    });

    test('data nyata: p1,p2,p1,p2 bergantian => hasil sama dengan jalan sendiri (tanpa state bersama); ID per preset terpisah', () {
      final tfk = {'4h': 'H4', '60m': 'H1', '15m': 'M15', '5m': 'M5'};
      for (final sym in ['XAUUSD', 'BTCUSD']) {
        final inputs = <String, HmtfInput>{};
        for (final p in hmtfPresets) {
          final bd = loadFx('${sym}_${tfk[p.biasTf]}'), sd = loadFx('${sym}_${tfk[p.setupTf]}'), ed = loadFx('${sym}_${tfk[p.entryTf]}');
          inputs[p.id] = HmtfInput(sym, p, const HmtfParams(), bd, sd, ed, analyzeSmc(bd), analyzeSmc(sd), analyzeSmc(ed));
        }
        String fp(HmtfResult r) => '${r.state.name}|${r.bias}|${r.reason}|${r.setups.map((s) => '${s.id}:${s.state.name}:${s.entry?.price}:${s.sl?.price}:${s.invalidT}').join(',')}';
        final solo = {for (final k in inputs.keys) k: fp(hmtfAnalyze(inputs[k]!))};
        for (final k in ['p1', 'p2', 'p1', 'p2', 'p2', 'p1']) {
          final r = hmtfAnalyze(inputs[k]!);
          expect(fp(r), solo[k], reason: '$sym $k');
          expect(r.preset.id, k);
          for (final s in r.setups) {
            expect(s.id, contains(':$k:'));
            expect(s.id, isNot(contains(k == 'p1' ? ':p2:' : ':p1:')));
          }
        }
        final ids1 = hmtfAnalyze(inputs['p1']!).setups.map((s) => s.id).toSet(), ids2 = hmtfAnalyze(inputs['p2']!).setups.map((s) => s.id).toSet();
        expect(ids1.intersection(ids2), isEmpty);
        v('$sym: bergantian=solo, ID p1=${ids1.length} p2=${ids2.length}, irisan=0');
      }
    });

    test('feed: ganti preset membuang TF preset lama dan hanya memuat TF preset baru', () async {
      final asked = <String>[];
      final f = HmtfFeed((c, tf) async {
        asked.add(tf);
        return series(tf, 200);
      });
      await f.sync('XAUUSD', hmtfPreset1);
      expect(asked.toSet(), hmtfPreset1.tfs.toSet());
      asked.clear();
      await f.sync('XAUUSD', hmtfPreset2);
      expect(asked.toSet(), hmtfPreset2.tfs.toSet());
      expect(f.source('4h'), isNull, reason: 'H4 milik P1 harus dibuang');
      expect(f.presetId, 'p2');
    });
  });
}
