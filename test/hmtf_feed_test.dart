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
}
