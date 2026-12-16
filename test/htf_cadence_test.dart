// Uji jadwal fetch HTF (cadence): jeda panjang saat data tidak berubah, reset saat berubah/ganti instrumen. Jam palsu, tanpa jaringan.
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/htf_feed.dart';

List<Candle> series(int n, DateTime start, Duration step, {int seed = 3, double bump = 0}) {
  final r = math.Random(seed);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 0.6;
    out.add(Candle(start.add(step * i), o, math.max(o, p) + 0.1, math.min(o, p) - 0.1, p + (i == n - 1 ? bump : 0), 10));
  }
  return out;
}

const durs = {'4h': Duration(hours: 4), '60m': Duration(hours: 1), '15m': Duration(minutes: 15)};
const quiet = {'4h': 15, '60m': 15, '15m': 5};

void main() {
  for (final tf in ['4h', '60m', '15m']) {
    test('$tf: data tidak berubah -> tidak fetch ulang sebelum ${quiet[tf]} menit (pasar tutup)', () async {
      final d = series(200, DateTime.utc(2026, 1, 1), durs[tf]!);
      var clock = d.last.t.add(durs[tf]! * 3); // candle berikutnya sudah lewat, tapi server tidak punya yang baru
      var n = 0;
      final f = HtfFeed((c, t) async {
        n++;
        return d;
      }, now: () => clock);
      await f.sync('X', [tf]); // fetch 1 (awal)
      clock = clock.add(const Duration(seconds: 61));
      await f.sync('X', [tf]); // fetch 2: tidak berubah (1x)
      clock = clock.add(const Duration(seconds: 61));
      await f.sync('X', [tf]); // fetch 3: tidak berubah (2x) -> mulai jeda panjang
      expect(n, 3);
      final t0 = clock;
      while (clock.difference(t0) < Duration(minutes: quiet[tf]!) - const Duration(seconds: 30)) {
        clock = clock.add(const Duration(seconds: 30)); // tick refresh tiap 30 dtk
        await f.sync('X', [tf]);
      }
      expect(n, 3, reason: 'tidak ada fetch selama jeda');
      clock = t0.add(Duration(minutes: quiet[tf]!, seconds: 1));
      await f.sync('X', [tf]);
      expect(n, 4, reason: 'setelah jeda habis fetch lagi');
    });
  }

  test('candle baru setelah jeda: langsung diproses (sync = true) dan jadwal kembali normal', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 1));
    final d2 = series(201, DateTime.utc(2026, 1, 1), const Duration(hours: 1));
    var clock = d.last.t.add(const Duration(hours: 3));
    var cur = d;
    var n = 0;
    final f = HtfFeed((c, t) async {
      n++;
      return cur;
    }, now: () => clock);
    await f.sync('X', ['60m']);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['60m']);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['60m']); // jeda panjang mulai
    final nq = n;
    clock = clock.add(const Duration(minutes: 10));
    await f.sync('X', ['60m']);
    expect(n, nq, reason: 'masih dalam jeda');
    cur = d2; // candle baru muncul di server
    clock = clock.add(const Duration(minutes: 15, seconds: 1));
    expect(await f.sync('X', ['60m']), true);
    expect(f.candles('60m').length, 201);
    // berubah -> jeda dihapus: perubahan berikutnya tidak menunggu 15 menit
    cur = series(202, DateTime.utc(2026, 1, 1), const Duration(hours: 1));
    clock = clock.add(const Duration(seconds: 61));
    final before = n;
    await f.sync('X', ['60m']);
    expect(n, before + 1);
    expect(f.candles('60m').length, 202);
  });

  test('pasar aktif: keterlambatan server singkat tidak menunda (fetch ulang dalam 60 dtk)', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    final d2 = series(201, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    var clock = d.last.t.add(const Duration(hours: 8, seconds: 5)); // candle berikutnya baru saja close
    var n = 0;
    final f = HtfFeed((c, t) async => ++n == 1 ? d : d2, now: () => clock);
    await f.sync('X', ['4h']);
    expect(await f.sync('X', ['4h']), false, reason: 'dalam retryGap tidak fetch');
    clock = clock.add(const Duration(seconds: 61));
    expect(await f.sync('X', ['4h']), true);
    expect(n, 2);
    expect(f.candles('4h').length, 201);
  });

  test('fetch gagal: data valid terakhir dipertahankan, tertahan = true, jadwal retry normal', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    var clock = d.last.t.add(const Duration(hours: 9));
    var fail = false;
    var n = 0;
    final f = HtfFeed((c, t) async {
      n++;
      if (fail) throw Exception('x');
      return d;
    }, now: () => clock);
    await f.sync('X', ['4h']);
    final ids = f.linesFor(['4h']).map((e) => e.id).toList();
    fail = true;
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['4h']);
    expect(f.stale('4h'), true);
    expect(f.candles('4h').length, 200);
    expect(f.linesFor(['4h']).map((e) => e.id).toList(), ids);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['4h']);
    expect(n, 3, reason: 'gagal tidak memicu jeda panjang');
    fail = false;
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['4h']);
    expect(f.stale('4h'), false);
  });

  test('ganti instrumen: jadwal/jeda instrumen sebelumnya dibuang, instrumen baru fetch langsung', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    var clock = d.last.t.add(const Duration(hours: 9));
    final calls = <String>[];
    final f = HtfFeed((c, t) async {
      calls.add(c);
      return d;
    }, now: () => clock);
    await f.sync('X', ['4h']);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['4h']);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('X', ['4h']); // jeda panjang aktif
    await f.sync('X', ['4h']);
    await f.sync('Y', ['4h']);
    expect(calls, ['X', 'X', 'X', 'Y']);
    clock = clock.add(const Duration(seconds: 61));
    await f.sync('Y', ['4h']);
    await f.sync('X', ['4h']); // kembali ke X: mulai dari nol
    expect(calls.where((e) => e == 'X').length, 4);
  });

  test('resume/panggilan bersamaan/rebuild/pan-zoom tidak membuat request duplikat', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    final clock = d.last.t.add(const Duration(hours: 9));
    var n = 0;
    final f = HtfFeed((c, t) async {
      n++;
      return d;
    }, now: () => clock);
    await Future.wait([for (var i = 0; i < 5; i++) f.sync('X', ['4h', '4h'])]);
    expect(n, 1);
    for (var i = 0; i < 20; i++) {
      f.display(['4h']); // rebuild / pan / zoom hanya membaca
      f.linesFor(['4h']);
      await f.sync('X', ['4h']); // resume berulang pada waktu yang sama
    }
    expect(n, 1);
  });

  test('ganti TF grafik: series HTF yang sama dipakai ulang tanpa fetch', () async {
    final d = series(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
    final clock = d.last.t.add(const Duration(hours: 1)); // belum due
    var n = 0;
    final f = HtfFeed((c, t) async {
      n++;
      return d;
    }, now: () => clock);
    await f.sync('X', ['4h', '60m']);
    final after = n;
    await f.sync('X', ['4h']); // grafik pindah TF: 4h sama
    await f.sync('X', ['4h', '60m']);
    expect(n, after);
  });
}
