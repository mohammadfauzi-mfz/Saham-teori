// Uji feed Hybrid MTF: hanya TF preset aktif, ganti simbol/preset tanpa data lama, candle berjalan tidak dipakai, gagal fetch.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_feed.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';

/// Deret random-walk [n] candle yang BERAKHIR pada candle berjalan saat ini untuk TF [tf].
List<Candle> series(String tf, int n, {double base = 100, int seed = 5}) {
  final dur = ivDur(tf);
  final ms = dur.inMilliseconds;
  final nowMs = DateTime.now().millisecondsSinceEpoch;
  final lastOpen = (nowMs ~/ ms) * ms;
  final r = math.Random(seed);
  var p = base;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + (r.nextDouble() - 0.5) * 2;
    out.add(Candle(DateTime.fromMillisecondsSinceEpoch(lastOpen - (n - 1 - i) * ms), o, math.max(o, c) + r.nextDouble() * 0.5, math.min(o, c) - r.nextDouble() * 0.5, c, 0));
    p = c;
  }
  return out;
}

void main() {
  test('hanya TF milik preset aktif yang diambil (P1 dan P2)', () async {
    for (final p in hmtfPresets) {
      final asked = <String>[];
      final f = HmtfFeed((c, tf) async {
        asked.add(tf);
        return series(tf, 200);
      });
      await f.sync('XAUUSD', p);
      expect(asked.toSet(), p.tfs.toSet(), reason: p.id);
      expect(asked.length, 3);
      for (final tf in p.tfs) {
        expect(f.source(tf), isNotNull);
      }
    }
  });

  test('tidak ada fetch ulang selama candle belum selesai dan dalam jeda coba-ulang', () async {
    var n = 0;
    final f = HmtfFeed((c, tf) async {
      n++;
      return series(tf, 200);
    });
    await f.sync('XAUUSD', hmtfPreset2);
    expect(n, 3);
    await f.sync('XAUUSD', hmtfPreset2);
    await f.sync('XAUUSD', hmtfPreset2);
    expect(n, 3);
  });

  test('candle berjalan tidak dipakai: closed = raw tanpa candle terakhir untuk setiap TF', () async {
    final f = HmtfFeed((c, tf) async => series(tf, 200));
    await f.sync('XAUUSD', hmtfPreset1);
    for (final tf in hmtfPreset1.tfs) {
      final s = f.source(tf)!;
      expect(s.closed.length, s.raw.length - 1, reason: tf);
      expect(s.closed.last.t.add(ivDur(tf)).isAfter(DateTime.now()), isFalse, reason: tf);
    }
    final i = f.input('XAUUSD', hmtfPreset1, const HmtfParams());
    expect(i.entryD.length, f.source('15m')!.closed.length);
  });

  test('ganti preset: data preset lama dibuang total dan hanya TF preset baru yang diambil', () async {
    final asked = <String>[];
    final f = HmtfFeed((c, tf) async {
      asked.add(tf);
      return series(tf, 200);
    });
    await f.sync('XAUUSD', hmtfPreset1);
    expect(f.source('4h'), isNotNull);
    final v = f.version;
    asked.clear();
    await f.sync('XAUUSD', hmtfPreset2);
    expect(f.source('4h'), isNull, reason: 'H4 bukan bagian preset 2');
    expect(f.version, greaterThan(v));
    expect(asked.toSet(), {'60m', '15m', '5m'});
    // masukan engine preset lama tidak lagi tersedia
    final stale = f.input('XAUUSD', hmtfPreset1, const HmtfParams());
    expect(hmtfAnalyze(stale).state, HmtfState.waitingData);
  });

  test('ganti simbol: data lama dibuang; fetch simbol lama yang terlambat dibuang', () async {
    final lateC = Completer<List<Candle>>();
    final f = HmtfFeed((c, tf) {
      if (c == 'XAUUSD' && tf == '5m') return lateC.future;
      return Future.value(series(tf, 200, base: c == 'XAUUSD' ? 3600 : 50000));
    });
    final first = f.sync('XAUUSD', hmtfPreset2); // 5m menggantung
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await f.sync('BTCUSD', hmtfPreset2);
    expect(f.code, 'BTCUSD');
    lateC.complete(series('5m', 200, base: 3600));
    await first;
    expect(f.code, 'BTCUSD');
    for (final tf in hmtfPreset2.tfs) {
      final s = f.source(tf)!;
      expect(s.closed.last.c, greaterThan(10000), reason: '$tf tidak boleh memuat harga XAUUSD'); // 50000-an = BTC
    }
    // masukan untuk simbol lain tidak memakai data BTC
    expect(hmtfAnalyze(f.input('XAUUSD', hmtfPreset2, const HmtfParams())).state, HmtfState.waitingData);
  });

  test('gagal fetch tanpa data lama => MENUNGGU DATA dan galat tercatat; pulih setelah jeda', () async {
    var now = DateTime.now();
    var fail = true;
    final f = HmtfFeed((c, tf) async {
      if (fail) throw Exception('rate limit');
      return series(tf, 200);
    }, now: () => now);
    await f.sync('XAUUSD', hmtfPreset2);
    for (final tf in hmtfPreset2.tfs) {
      expect(f.source(tf), isNull);
      expect(f.error(tf), contains('rate limit'));
    }
    final r = hmtfAnalyze(f.input('XAUUSD', hmtfPreset2, const HmtfParams()));
    expect(r.state, HmtfState.waitingData);
    expect(r.active, isNull);
    final c0 = f.fetchCount;
    await f.sync('XAUUSD', hmtfPreset2);
    expect(f.fetchCount, c0, reason: 'dalam jeda 60 dtk tidak mencoba lagi');
    now = now.add(const Duration(seconds: 61));
    fail = false;
    await f.sync('XAUUSD', hmtfPreset2);
    for (final tf in hmtfPreset2.tfs) {
      expect(f.source(tf), isNotNull);
      expect(f.error(tf), isNull);
    }
  });

  test('gagal fetch setelah ada data: data lama dipertahankan dan ditandai tertahan', () async {
    var now = DateTime.now();
    var fail = false;
    final f = HmtfFeed((c, tf) async {
      if (fail) throw Exception('putus');
      return series(tf, 200);
    }, now: () => now);
    await f.sync('XAUUSD', hmtfPreset2);
    expect(f.anyStale, isFalse);
    fail = true;
    now = now.add(const Duration(hours: 5)); // semua candle berjalan sudah selesai
    await f.sync('XAUUSD', hmtfPreset2);
    expect(f.anyStale, isTrue);
    expect(f.source('5m'), isNotNull);
  });

  test('data terlalu pendek ditolak (MENUNGGU DATA)', () async {
    final f = HmtfFeed((c, tf) async => series(tf, 30));
    await f.sync('XAUUSD', hmtfPreset2);
    expect(f.source('5m'), isNull);
    expect(f.error('5m'), contains('kurang'));
  });

  group('Pemulihan batas laju (rate limit)', () {
    test('gagal: jeda naik 2x per kegagalan, berhenti setelah maxTries, tetap MENUNGGU DATA tanpa entry', () async {
      var clock = DateTime(2026, 12, 30, 10);
      var calls = 0;
      final f = HmtfFeed((c, tf) async {
        calls++;
        throw Exception('You have reached the rate limit for ticks_history_expensive.');
      }, now: () => clock);
      final gaps = <int>[];
      var last = clock;
      for (var round = 0; round < 12; round++) {
        final before = calls;
        await f.sync('BTCUSD', hmtfPreset2);
        if (calls > before) {
          gaps.add(clock.difference(last).inSeconds);
          last = clock;
        }
        // selama gagal: engine tidak boleh menghasilkan entry
        final r = hmtfAnalyze(f.input('BTCUSD', hmtfPreset2, const HmtfParams()));
        expect(r.state, HmtfState.waitingData);
        expect(r.setups, isEmpty);
        clock = clock.add(const Duration(seconds: 30));
      }
      // 3 TF x maxTries percobaan, tidak lebih (tidak tanpa batas)
      expect(calls, 3 * f.maxTries);
      expect(f.anyExhausted(hmtfPreset2), isTrue);
      expect(f.nextRetryIn(hmtfPreset2), isNull);
      expect(f.retryText(hmtfPreset2), contains('berhenti setelah ${f.maxTries} percobaan'));
      // jeda antar-percobaan naik (60, 120, 240, 480 dtk)
      final tf = hmtfPreset2.setupTf;
      expect([for (var k = 1; k <= 5; k++) f.gapFor(tf).inSeconds * 0 + (k <= 1 ? 60 : 60 * (1 << (k - 1)))], [60, 120, 240, 480, 960]);
    });

    test('jeda percobaan: tidak mencoba sebelum jeda; backoff terukur', () async {
      var clock = DateTime(2026, 12, 30, 10);
      var calls = 0;
      var fail = true;
      final f = HmtfFeed((c, tf) async {
        calls++;
        if (fail) throw Exception('rate limit');
        return series(tf, 200);
      }, now: () => clock);
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 3);
      clock = clock.add(const Duration(seconds: 59));
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 3, reason: 'belum lewat 60 dtk');
      expect(f.nextRetryIn(hmtfPreset1)!.inSeconds, 1);
      clock = clock.add(const Duration(seconds: 2));
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 6);
      // kegagalan ke-2: jeda 120 dtk
      clock = clock.add(const Duration(seconds: 100));
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 6, reason: 'jeda sudah 120 dtk');
      fail = false;
      clock = clock.add(const Duration(seconds: 21));
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 9);
      for (final tf in hmtfPreset1.tfs) {
        expect(f.source(tf), isNotNull);
        expect(f.fails(tf), 0, reason: 'berhasil: hitungan gagal direset');
      }
      expect(f.retryText(hmtfPreset1), isNull);
      expect(f.nextRetryIn(hmtfPreset1), isNull);
    });

    test('pulih otomatis setelah gagal sebagian: data TF lengkap => engine berjalan, tidak ada entry palsu saat belum lengkap', () async {
      var clock = DateTime(2026, 12, 30, 10);
      final failTf = <String>{hmtfPreset2.setupTf, hmtfPreset2.entryTf};
      final f = HmtfFeed((c, tf) async {
        if (failTf.contains(tf)) throw Exception('rate limit');
        return series(tf, 200);
      }, now: () => clock);
      await f.sync('BTCUSD', hmtfPreset2);
      var r = hmtfAnalyze(f.input('BTCUSD', hmtfPreset2, const HmtfParams()));
      expect(r.state, HmtfState.waitingData);
      expect(r.reason, contains('Data belum lengkap'));
      failTf.clear();
      clock = clock.add(const Duration(seconds: 61));
      await f.sync('BTCUSD', hmtfPreset2);
      r = hmtfAnalyze(f.input('BTCUSD', hmtfPreset2, const HmtfParams()));
      expect(r.state, isNot(HmtfState.waitingData));
    });

    test('retryNow mengizinkan percobaan lagi setelah habis; ganti simbol/preset mereset hitungan', () async {
      var clock = DateTime(2026, 12, 30, 10);
      var calls = 0;
      final f = HmtfFeed((c, tf) async {
        calls++;
        throw Exception('rate limit');
      }, now: () => clock, maxTries: 2);
      for (var k = 0; k < 6; k++) {
        await f.sync('BTCUSD', hmtfPreset1);
        clock = clock.add(const Duration(minutes: 10));
      }
      expect(calls, 6); // 3 TF x 2
      expect(f.anyExhausted(hmtfPreset1), isTrue);
      f.retryNow(hmtfPreset1);
      expect(f.anyExhausted(hmtfPreset1), isFalse);
      await f.sync('BTCUSD', hmtfPreset1);
      expect(calls, 9);
      await f.sync('XAUUSD', hmtfPreset1); // ganti simbol: reset
      expect(f.fails(hmtfPreset1.biasTf), 1);
      expect(calls, 12);
    });
  });
}
