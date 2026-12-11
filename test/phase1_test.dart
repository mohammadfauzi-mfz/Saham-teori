import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/liqsample.dart';
import 'package:saham_teori/shadowlog.dart';
import 'package:saham_teori/smc.dart';

List<Candle> _walk(int n, int seed, {Duration step = const Duration(minutes: 15), DateTime? start}) {
  final r = math.Random(seed);
  final t0 = start ?? DateTime.utc(2026, 1, 5);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + (r.nextDouble() - 0.5) * 1.2;
    final h = math.max(o, c) + r.nextDouble() * 0.4;
    final l = math.min(o, c) - r.nextDouble() * 0.4;
    out.add(Candle(t0.add(step * i), o, h, l, c, 0));
    p = c;
  }
  return out;
}

Map<String, dynamic> _rec(String code, String iv, int t, String sig, {String extra = ''}) =>
    {'v': 1, 't': t, 'code': code, 'iv': iv, 'sig': sig, 'x': extra};

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('shlog'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Phase 1A – Shadow Logging', () {
    test('dedup: candle sama = dup; keadaan sama di candle baru = same; keadaan berbeda = written', () async {
      final l = ShadowLog(tmp.path);
      expect((await l.record(_rec('XAUUSD', '15m', 1000, 'A'))).status, 'written');
      expect((await l.record(_rec('XAUUSD', '15m', 1000, 'A'))).status, 'dup');
      expect((await l.record(_rec('XAUUSD', '15m', 1000, 'B'))).status, 'dup'); // candle sama, bahkan tanda-tangan berbeda: tidak ditulis ulang
      expect((await l.record(_rec('XAUUSD', '15m', 2000, 'A'))).status, 'same');
      expect((await l.record(_rec('XAUUSD', '15m', 3000, 'B'))).status, 'written');
      expect((await l.record(_rec('XAUUSD', '5m', 3000, 'B'))).status, 'written'); // TF lain terpisah
      expect((await l.record(_rec('BTCUSD', '15m', 3000, 'B'))).status, 'written'); // instrumen lain terpisah
      final all = await l.readAll();
      expect(all.length, 4);
      expect(all.map((e) => '${e['code']}|${e['iv']}|${e['t']}').toSet().length, 4);
    });

    test('dua pemanggil (instansi) bersamaan tidak menggandakan rekaman yang sama', () async {
      final a = ShadowLog(tmp.path, tag: 'alarm'), b = ShadowLog(tmp.path, tag: 'manual');
      // jalur berbeda menulis ke berkas berbeda: tidak ada rekaman hilang walau serentak
      final rs = await Future.wait([a.record(_rec('XAUUSD', '15m', 500, 'A')), b.record(_rec('BTCUSD', '15m', 500, 'A'))]);
      expect(rs.every((r) => r.status == 'written'), true);
      expect((await a.readAll()).length, 2);
      expect(a.path == b.path, false);
      // pencatatan ulang dari jalur lain (sesudah selesai): dup
      expect((await b.record(_rec('XAUUSD', '15m', 500, 'A'))).status, 'dup');
      // balapan sebenarnya pada rekaman yang sama: boleh tertulis dua kali di dua berkas, tetapi pembacaan membuang kembarannya
      final rs2 = await Future.wait([a.record(_rec('ETH', '15m', 900, 'A')), b.record(_rec('ETH', '15m', 900, 'A'))]);
      expect(rs2.every((r) => r.ok), true);
      expect((await a.readAll()).where((e) => e['code'] == 'ETH').length, 1);
    });

    test('baris terakhir terpotong/rusak: tidak menggagalkan; rekaman berikutnya mulai di baris baru dan dapat dibaca', () async {
      final l = ShadowLog(tmp.path);
      await l.record(_rec('XAUUSD', '15m', 1, 'A'));
      File(l.path).writeAsStringSync('{"v":1,"t":2,"code":"XAUUS', mode: FileMode.append); // terpotong tanpa newline
      final w = await l.record(_rec('XAUUSD', '15m', 3, 'B'));
      expect(w.status, 'written');
      final all = await l.readAll();
      expect(all.map((e) => e['t']).toList(), [1, 3]);
    });

    test('rotasi: berkas melewati batas diputar ke .1 dan data lama tetap dapat dibaca; total terbatas', () async {
      final l = ShadowLog(tmp.path);
      final f = File(l.path)..createSync();
      final sink = f.openWrite();
      for (var i = 0; i < 1700; i++) {
        sink.writeln(jsonEncode({'v': 1, 't': i + 1, 'code': 'OLD', 'iv': '1h', 'sig': 'x', 'pad': 'z' * 900}));
      }
      await sink.close();
      expect(f.lengthSync() > shadowMaxBytes, true);
      final w = await l.record(_rec('XAUUSD', '15m', 100000, 'A'));
      expect(w.status, 'written');
      expect(File('${l.path}.1').existsSync(), true);
      expect(File(l.path).lengthSync() < 1000, true);
      final all = await l.readAll();
      expect(all.length, 1701);
      expect(all.last['code'], 'XAUUSD');
    });

    test('ekspor: gabungan semua jalur, urut waktu, tanpa kembaran, berkas JSONL valid', () async {
      final a = ShadowLog(tmp.path, tag: 'alarm'), m = ShadowLog(tmp.path, tag: 'manual'), x = ShadowLog(tmp.path, tag: 'export');
      await a.record(_rec('XAUUSD', '15m', 300, 'A'));
      await m.record(_rec('BTCUSD', '5m', 100, 'A'));
      await a.record(_rec('XAUUSD', '15m', 500, 'B'));
      final out = Directory('${tmp.path}/out')..createSync();
      final (path, n) = await x.exportMerged(toDir: out.path);
      expect(n, 3);
      final lines = File(path).readAsLinesSync().map((l) => jsonDecode(l) as Map).toList();
      expect(lines.map((e) => e['t']).toList(), [100, 300, 500]);
      // berkas ekspor tidak ikut terbaca sebagai log
      expect((await x.readAll()).length, 3);
    });

    test('kegagalan penyimpanan dikembalikan sebagai err (tidak melempar)', () async {
      final blocker = File('${tmp.path}/blok')..writeAsStringSync('x');
      final l = ShadowLog(blocker.path); // "direktori" adalah berkas biasa
      final w = await l.record(_rec('XAUUSD', '15m', 1, 'A'));
      expect(w.status, 'err');
      expect(w.ok, false);
      expect(w.error, isNotNull);
    });

    test('shadowRecord: deterministik, dapat di-JSON, memuat semua bidang yang diminta, dan tidak mengubah sm.setup', () async {
      var found = 0;
      for (var seed = 1; seed <= 12 && found < 3; seed++) {
        final d = _walk(500, seed);
        final sm = analyzeSmc(d, idx: false);
        if (sm == null) continue;
        found++;
        final before = sm.setup == null ? null : '${sm.setup!.buy}${sm.setup!.entry}${sm.setup!.sl}${sm.setup!.tp1}';
        final v = shadowAnalyze(d, sm, iv: '15m');
        final c = compareWithExisting(sm, v);
        final now = DateTime.utc(2026, 3, 1);
        final r1 = shadowRecord('XAUUSD', '15m', d, sm, v, c, live: d.last.c, now: now);
        final r2 = shadowRecord('XAUUSD', '15m', d, sm, v, c, live: d.last.c, now: now);
        expect(jsonEncode(r1), jsonEncode(r2));
        final back = jsonDecode(jsonEncode(r1)) as Map;
        for (final k in ['t', 'at', 'code', 'iv', 'px', 'ses', 'vol', 'pd', 'bsl', 'ssl', 'nb', 'ns', 'sw', 'cases', 'ex', 'cmp', 'sig']) {
          expect(back.containsKey(k), true, reason: 'bidang $k');
        }
        expect(back['t'], d.last.t.toUtc().millisecondsSinceEpoch);
        expect(back['px'], d.last.c);
        expect(sm.setup == null ? null : '${sm.setup!.buy}${sm.setup!.entry}${sm.setup!.sl}${sm.setup!.tp1}', before);
        if (sm.setup != null) expect((back['ex'] as Map)['buy'], sm.setup!.buy);
      }
      expect(found, greaterThan(0));
    });

    test('integrasi: rangkaian rekaman nyata dari data berjalan tidak menghasilkan baris ganda dan ukuran terbatas', () async {
      final full = _walk(520, 4);
      final l = ShadowLog(tmp.path);
      var written = 0, same = 0, dup = 0;
      for (var n = 300; n <= 520; n++) {
        final d = full.sublist(0, n);
        final sm = analyzeSmc(d, idx: false);
        if (sm == null) continue;
        final v = shadowAnalyze(d, sm, iv: '15m');
        final rec = shadowRecord('XAUUSD', '15m', d, sm, v, compareWithExisting(sm, v));
        for (var rep = 0; rep < 2; rep++) {
          // dua jalur memanggil untuk candle yang sama (alarm + manual)
          final w = await l.record(rec);
          if (rep == 0 && w.status == 'written') written++;
          if (rep == 0 && w.status == 'same') same++;
          if (rep == 1) {
            expect(w.status == 'dup' || w.status == 'same', true);
            if (w.status == 'dup') dup++;
          }
        }
      }
      final all = await l.readAll();
      expect(all.length, written);
      expect(dup, greaterThan(0));
      expect(all.map((e) => e['t']).toSet().length, all.length);
      expect(all.length + same, lessThanOrEqualTo(221));
      // ignore: avoid_print
      print('SHADOWLOG: tertulis=$written sama=$same dup=$dup ukuran=${File(l.path).lengthSync()}B untuk 221 candle');
    });
  });

  group('Phase 1E – audit waktu', () {
    test('sesi UTC: batas 07:00, 13:00, 21:00 tepat; waktu lokal tidak dipakai', () {
      String s(int h, int m) => liqSession(DateTime.utc(2026, 1, 5, h, m));
      expect(s(0, 0), 'asia');
      expect(s(6, 59), 'asia');
      expect(s(7, 0), 'london');
      expect(s(12, 59), 'london');
      expect(s(13, 0), 'ny');
      expect(s(20, 59), 'ny');
      expect(s(21, 0), 'off');
      expect(s(23, 59), 'off');
      // candle non-UTC (seperti DateTime.fromMillisecondsSinceEpoch lokal) memberi sesi yang sama dengan versi UTC
      final u = DateTime.utc(2026, 1, 5, 7, 0);
      expect(liqSession(DateTime.fromMillisecondsSinceEpoch(u.millisecondsSinceEpoch)), 'london');
    });

    test('PDH/PDL: hari UTC penuh sebelumnya; candle 23:45 ikut, 00:00 hari baru tidak; hasil sama untuk candle waktu-lokal', () {
      List<Candle> days(bool utc) {
        final d = <Candle>[];
        for (var i = 0; i < 96 * 3; i++) {
          final t = DateTime.utc(2026, 1, 5).add(Duration(minutes: 15 * i)); // Senin..Rabu, 15m
          final tt = utc ? t : DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch);
          d.add(Candle(tt, 100, 100.5, 99.5, 100, 0));
        }
        d[95] = Candle(d[95].t, 100, 103, 99.5, 100, 0); // 23:45 hari 1: puncak hari 1
        d[96] = Candle(d[96].t, 100, 108, 99.5, 100, 0); // 00:00 hari 2: BUKAN bagian hari 1
        d[40] = Candle(d[40].t, 100, 100.5, 97, 100, 0); // dasar hari 1
        return d;
      }

      for (final utc in [true, false]) {
        final d = days(utc);
        final p = buildPools(d, iv: '15m', asOf: 96 + 20); // hari 2, pukul 05:00
        expect(p.singleWhere((x) => x.kind == 'PDH').level, 103.0);
        expect(p.singleWhere((x) => x.kind == 'PDL').level, 97.0);
      }
    });

    test('PDH/PDL: pembukaan Minggu malam (sebagian hari, <6 jam) dilewati pada TF intraday; Jumat dipakai untuk Senin', () {
      final d = <Candle>[];
      // Jumat 2026-01-02 penuh (96 candle 15m), lalu Minggu 2026-01-04 22:00-24:00, lalu Senin 2026-01-05
      for (var i = 0; i < 96; i++) {
        d.add(Candle(DateTime.utc(2026, 1, 2).add(Duration(minutes: 15 * i)), 100, 101, 99, 100, 0));
      }
      d[30] = Candle(d[30].t, 100, 105, 99, 100, 0); // PDH Jumat = 105
      d[31] = Candle(d[31].t, 100, 101, 95, 100, 0); // PDL Jumat = 95
      final sunStart = d.length;
      for (var i = 0; i < 8; i++) {
        d.add(Candle(DateTime.utc(2026, 1, 4, 22).add(Duration(minutes: 15 * i)), 100, 100.2, 99.9, 100, 0)); // rentang sangat sempit
      }
      for (var i = 0; i < 40; i++) {
        d.add(Candle(DateTime.utc(2026, 1, 5).add(Duration(minutes: 15 * i)), 100, 100.3, 99.8, 100, 0));
      }
      final at = d.length - 1;
      final p = buildPools(d, iv: '15m', asOf: at);
      expect(p.singleWhere((x) => x.kind == 'PDH').level, 105.0, reason: 'harus Jumat, bukan Minggu malam');
      expect(p.singleWhere((x) => x.kind == 'PDL').level, 95.0);
      expect(sunStart, 96);
    });

    test('sinkronisasi timeframe: candle berjalan dibuang (asOf = candle selesai terakhir); seri yang sama di TF lain tidak saling memengaruhi', () {
      late List<Candle> d;
      late Smc sm;
      for (var seed = 1; seed < 20; seed++) {
        d = _walk(400, seed);
        final x = analyzeSmc(d, idx: false);
        if (x != null) {
          sm = x;
          break;
        }
      }
      final now = d.last.t.add(const Duration(minutes: 5)); // candle 15m terakhir belum selesai
      final v = shadowAnalyze(d, sm, iv: '15m', now: now);
      expect(v.droppedForming, true);
      expect(v.asOf, d.length - 2);
      final v2 = shadowAnalyze(d, sm, iv: '15m', now: d.last.t.add(const Duration(minutes: 15)));
      expect(v2.droppedForming, false);
      expect(v2.asOf, d.length - 1);
    });
  });
}
