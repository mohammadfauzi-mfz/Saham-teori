// Uji Tahap 3: overlay HTF Trend Line (koordinat, pan/zoom, gap akhir pekan, feed, preferensi). Visual saja.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/htf_feed.dart';
import 'package:saham_teori/htf_trend.dart';
import 'package:saham_teori/htf_trend_paint.dart';
import 'package:saham_teori/indicators.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sz = Size(400, 460);

/// Candle M5 sintetis yang MELEWATI akhir pekan (Sabtu-Minggu tidak ada candle).
List<Candle> m5(int n, {int seed = 5}) {
  final r = math.Random(seed);
  var t = DateTime.utc(2026, 1, 9, 14, 0); // Jumat 14:00 UTC
  var p = 100.0;
  final out = <Candle>[];
  while (out.length < n) {
    if (t.weekday == DateTime.saturday || t.weekday == DateTime.sunday) {
      t = t.add(const Duration(minutes: 5));
      continue;
    }
    final o = p;
    p += (r.nextDouble() - 0.5) * 0.3;
    out.add(Candle(t, o, math.max(o, p) + r.nextDouble() * 0.15, math.min(o, p) - r.nextDouble() * 0.15, p, 10));
    t = t.add(const Duration(minutes: 5));
  }
  return out;
}

TrendLine mk(String tf, DateTime t1, double p1, DateTime t2, double p2, {TlStatus st = TlStatus.active, bool bull = true}) => TrendLine(
    tf: tf,
    dir: bull ? TlDir.bull : TlDir.bear,
    i1: 0,
    i2: 10,
    t1: t1,
    t2: t2,
    p1: p1,
    p2: p2,
    slope: (p2 - p1) / (t2.millisecondsSinceEpoch - t1.millisecondsSinceEpoch),
    confirmedAt: 13,
    atIndex: 20,
    touches: 3,
    postTouches: 0,
    wickPens: 0,
    closeBreak: st == TlStatus.broken,
    displacement: false,
    retested: false,
    falseBreak: false,
    brokenAt: st == TlStatus.broken ? 15 : null,
    quality: 80,
    status: st);

class Cap {
  double Function(int)? x;
  double Function(double)? y;
  int st = 0, end = 0;
}

TestRecordingCanvas paintWith(List<Candle> d, List<TrendLine> lines, Cap cap,
    {int count = 120, int offset = 0, double vZoom = 1, double vPan = 0, String iv = '5m', bool stale = false, bool withOverlay = true}) {
  final c = TestRecordingCanvas();
  PricePainter(
      d: d,
      ind: Indicators(d),
      count: count,
      offset: offset,
      vZoom: vZoom,
      vPan: vPan,
      oBB: false,
      oMA: false,
      oSR: false,
      overlay: withOverlay
          ? (cv, s, x, y, st, end) {
              cap
                ..x = x
                ..y = y
                ..st = st
                ..end = end;
              paintTrendLines(cv, s, lines: lines, d: d, iv: iv, st: st, end: end, x: x, y: y, stale: stale);
            }
          : null).paint(c, sz);
  return c;
}

String rec(TestRecordingCanvas c) => c.invocations.map((r) => '${r.invocation.memberName}:${r.invocation.positionalArguments}').join('\n');

/// Segmen drawLine yang memakai gaya TF tertentu (warna + tebal).
List<List<Offset>> segs(TestRecordingCanvas c, String tf, {bool bull = true}) {
  final s = tlStyle(tf, bull);
  final out = <List<Offset>>[];
  for (final r in c.invocations) {
    if (r.invocation.memberName != #drawLine) continue;
    final a = r.invocation.positionalArguments;
    final p = a[2] as Paint;
    if ((p.strokeWidth - s.width).abs() < 1e-3 && p.color.red == s.color.red && p.color.green == s.color.green && p.color.blue == s.color.blue) {
      out.add([a[0] as Offset, a[1] as Offset]);
    }
  }
  return out;
}

void main() {
  final d = m5(1100);
  final iLast = d.length - 1;

  test('0. data uji benar-benar melewati akhir pekan', () {
    var gaps = 0;
    for (var i = 1; i < d.length; i++) {
      if (d[i].t.difference(d[i - 1].t) > const Duration(hours: 24)) gaps++;
    }
    expect(gaps, 1);
  });

  test('1. overlay OFF (null) identik; overlay kosong tidak menggambar apa pun', () {
    final a = rec(paintWith(d, [], Cap(), withOverlay: false));
    expect(a.length, greaterThan(1000));
    final c = TestRecordingCanvas();
    PricePainter(d: d, ind: Indicators(d), count: 120, offset: 0, oBB: false, oMA: false, oSR: false).paint(c, sz);
    expect(rec(c), a, reason: 'tanpa parameter overlay = overlay: null');
    final withNoop = TestRecordingCanvas();
    PricePainter(d: d, ind: Indicators(d), count: 120, offset: 0, oBB: false, oMA: false, oSR: false, overlay: (c, s, x, y, st, e) {}).paint(withNoop, sz);
    expect(rec(withNoop), a, reason: 'hook tanpa gambar tidak mengubah apa pun');
  });

  test('2. overlay ON hanya MENAMBAH panggilan gambar di akhir; semua panggilan candle/zona sebelumnya identik', () {
    final base = paintWith(d, [], Cap(), withOverlay: false).invocations.length;
    final t1 = d[100].t, t2 = d[700].t;
    final on = paintWith(d, [mk('4h', t1, 99.0, t2, 101.0)], Cap());
    expect(on.invocations.length, greaterThan(base));
    final a = paintWith(d, [], Cap(), withOverlay: false).invocations.map((r) => '${r.invocation.memberName}:${r.invocation.positionalArguments}').toList();
    final b = on.invocations.map((r) => '${r.invocation.memberName}:${r.invocation.positionalArguments}').toList();
    expect(b.sublist(0, a.length), a);
  });

  test('3. koordinat: garis H4 pada grafik M5 = harga di WAKTU tiap candle, lewat x()/y() painter yang sama dengan candle', () {
    final cap = Cap();
    final L = mk('4h', d[100].t, 99.5, d[700].t, 100.5);
    final c = paintWith(d, [L], cap, count: 1100, offset: 0);
    final s = segs(c, '4h');
    expect(s, isNotEmpty);
    // titik-titik berurutan: setiap titik = (x(i), y(priceAt(d[i].t)))
    final from = math.max(cap.st, 100);
    for (var k = 0; k < s.length; k++) {
      final i = from + k;
      expect(s[k][0].dx, closeTo(cap.x!(i), 1e-9));
      expect(s[k][0].dy, closeTo(cap.y!(L.priceAt(d[i].t)), 1e-9));
      expect(s[k][1].dx, closeTo(cap.x!(i + 1), 1e-9));
    }
    // garis memulai dari pivot pertama dan melewati kedua titik pembentuk persis
    expect(s.first[0].dx, closeTo(cap.x!(100), 1e-9));
    expect(s.first[0].dy, closeTo(cap.y!(99.5), 1e-9));
    final at700 = s.firstWhere((e) => (e[0].dx - cap.x!(700)).abs() < 1e-9);
    expect(at700[0].dy, closeTo(cap.y!(100.5), 1e-9));
    // sumbu x sama dengan x candle: wick candle ke-i digambar pada x(i)
    final wick = c.invocations.where((r) => r.invocation.memberName == #drawLine && (r.invocation.positionalArguments[0] as Offset).dx == cap.x!(300) && (r.invocation.positionalArguments[2] as Paint).strokeWidth != 2.4).isNotEmpty;
    expect(wick, true);
  });

  test('4. weekend gap: harga dihitung dari WAKTU (bukan jumlah candle); loncatan akhir pekan tampak di harga, bukan di x', () {
    final gi = [for (var i = 1; i < d.length; i++) if (d[i].t.difference(d[i - 1].t) > const Duration(hours: 24)) i].first;
    final L = mk('4h', d[gi - 60].t, 99.0, d[gi + 60].t, 101.0);
    final cap = Cap();
    final s = tlSamples(L, d, const Duration(minutes: 5), 0, d.length);
    final pre = s.firstWhere((e) => e.i == gi - 1).p, post = s.firstWhere((e) => e.i == gi).p;
    final normalStep = s.firstWhere((e) => e.i == 5 + (gi - 59)).p - s.firstWhere((e) => e.i == 4 + (gi - 59)).p;
    expect(post - pre, greaterThan(normalStep * 100), reason: '48 jam jeda = kenaikan harga garis jauh lebih besar dari 1 langkah');
    final gapMs = d[gi].t.difference(d[gi - 1].t).inMilliseconds;
    expect(post - pre, closeTo(L.slope * gapMs, 1e-9));
    paintWith(d, [L], cap, count: 1100);
    expect(cap.x!(gi) - cap.x!(gi - 1), closeTo(cap.x!(1) - cap.x!(0), 1e-9), reason: 'x berbasis indeks: tanpa lubang di sumbu x');
  });

  test('5. H1 dan M15 bersama H4 pada grafik M5: tiga gaya berbeda (warna, tebal, pola), label terbaca dan tidak saling menimpa', () {
    final ls = [
      mk('4h', d[100].t, 99.0, d[600].t, 100.5),
      mk('60m', d[300].t, 99.2, d[800].t, 100.7, bull: false),
      mk('15m', d[500].t, 99.4, d[900].t, 100.9, st: TlStatus.broken),
    ];
    final c = paintWith(d, ls, Cap(), count: 1100);
    final styles = {for (final t in ['4h', '60m', '15m']) t: tlStyle(t)};
    expect(tlStyle('4h', true).color.value == tlStyle('4h', false).color.value, false, reason: 'arah dibedakan warna');
    expect({for (final s in styles.values) s.width}.length, 3);
    expect(styles['4h']!.off, 0);
    expect(styles['60m']!.off, greaterThan(0));
    expect(styles['60m']!.on, isNot(styles['15m']!.on));
    for (final t in ['4h', '60m', '15m']) {
      expect(segs(c, t, bull: t != '60m'), isNotEmpty, reason: t);
    }
    final bg = c.invocations.where((r) => r.invocation.memberName == #drawRect && (r.invocation.positionalArguments[1] as Paint).color.red == 0x0B && (r.invocation.positionalArguments[1] as Paint).color.alpha > 100 && (r.invocation.positionalArguments[1] as Paint).color.alpha < 160).map((r) => r.invocation.positionalArguments[0] as Rect).toList();
    final cap2 = Cap();
    paintWith(d, ls, cap2, count: 1100);
    var visible = 0;
    for (final l in ls) {
      if (tlSamples(l, d, const Duration(minutes: 5), cap2.st, cap2.end).any((q) {
        final yy = cap2.y!(q.p);
        return yy >= 4 && yy <= sz.height - 18;
      })) {
        visible++;
      }
    }
    expect(visible, greaterThanOrEqualTo(1));
    expect(bg.length, visible, reason: 'satu label per garis yang terlihat');
    for (final r in bg) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(sz.width));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(sz.height));
    }
    for (var a = 0; a < bg.length; a++) {
      for (var b = a + 1; b < bg.length; b++) {
        expect(bg[a].overlaps(bg[b]), false, reason: 'label tidak boleh saling menimpa');
      }
    }
  });

  test('5b. garis di luar layar secara vertikal tidak menaruh label di dalam grafik', () {
    final far = mk('4h', d[100].t, 500.0, d[700].t, 510.0);
    final c = paintWith(d, [far], Cap(), count: 1100);
    final bg = c.invocations.where((r) => r.invocation.memberName == #drawRect && (r.invocation.positionalArguments[1] as Paint).color.red == 0x0B && (r.invocation.positionalArguments[1] as Paint).color.alpha > 100 && (r.invocation.positionalArguments[1] as Paint).color.alpha < 160);
    expect(bg, isEmpty);
  });

  test('6. pan horizontal & zoom: titik garis selalu sejajar candle yang sama (x dari fungsi painter yang sama)', () {
    final L = mk('4h', d[100].t, 99.5, d[900].t, 100.5);
    final seen = <double>[];
    for (final cfg in [(120, 0), (120, 40), (120, -15), (60, 25), (300, 0), (30, 300)]) {
      final cap = Cap();
      final c = paintWith(d, [L], cap, count: cfg.$1, offset: cfg.$2);
      final s = segs(c, '4h');
      expect(s, isNotEmpty, reason: '$cfg');
      final first = math.max(cap.st, 100);
      for (var k = 0; k < s.length; k++) {
        expect(s[k][0].dx, closeTo(cap.x!(first + k), 1e-9), reason: '$cfg k=$k');
        expect(s[k][0].dy, closeTo(cap.y!(L.priceAt(tlTimeAt(d, first + k, const Duration(minutes: 5)))), 1e-9));
      }
      seen.add(s.first[0].dx);
    }
    expect(seen.toSet().length, greaterThan(3), reason: 'pan/zoom benar-benar menggeser garis');
  });

  test('7. zoom & geser VERTIKAL: y garis mengikuti skala harga yang sama dengan candle', () {
    final L = mk('4h', d[100].t, 99.8, d[900].t, 100.2);
    final ys = <double>[];
    for (final cfg in [(1.0, 0.0), (2.0, 0.0), (3.0, 0.2), (1.5, -0.3), (0.6, 0.1)]) {
      final cap = Cap();
      final c = paintWith(d, [L], cap, count: 150, offset: 0, vZoom: cfg.$1, vPan: cfg.$2);
      final s = segs(c, '4h');
      for (var k = 0; k < s.length; k++) {
        expect(s[k][0].dy, closeTo(cap.y!(L.priceAt(tlTimeAt(d, math.max(cap.st, 100) + k, const Duration(minutes: 5)))), 1e-9), reason: '$cfg');
      }
      // candle terakhir yang terlihat: badan candle memakai y() yang sama
      final i = d.length - 1 - 0;
      final body = c.invocations.where((r) => r.invocation.memberName == #drawLine && (r.invocation.positionalArguments[0] as Offset).dx == cap.x!(i)).toList();
      expect(body, isNotEmpty);
      expect((body.first.invocation.positionalArguments[0] as Offset).dy, closeTo(cap.y!(d[i].h), 1e-9));
      ys.add(s.first[0].dy);
    }
    expect(ys.toSet().length, ys.length, reason: 'skala vertikal berbeda = posisi y berbeda');
  });

  test('8. proyeksi ke kanan memakai waktu TF grafik dan TIDAK mengubah titik pembentuk/identitas garis', () {
    final L = mk('60m', d[200].t, 99.0, d[600].t, 100.0);
    final idBefore = L.id;
    final dur = const Duration(minutes: 5);
    final s = tlSamples(L, d, dur, 1000, d.length + 30);
    expect(s.last.i, d.length + 29);
    final tFut = d.last.t.add(dur * 30);
    expect(s.last.p, closeTo(L.priceAt(tFut), 1e-9));
    expect(L.id, idBefore);
    expect([L.p1, L.p2, L.t1, L.t2], [99.0, 100.0, d[200].t, d[600].t]);
    // offset negatif (ruang kosong di kanan): painter tidak error dan garis diproyeksikan
    final cap = Cap();
    final c = paintWith(d, [L], cap, count: 100, offset: -20);
    expect(segs(c, '60m'), isNotEmpty);
    expect(cap.end, greaterThan(d.length));
  });

  test('9. garis sebelum data grafik dimulai dari tepi kiri; garis setelah semua candle tidak digambar', () {
    final early = mk('4h', d.first.t.subtract(const Duration(days: 3)), 99.0, d[300].t, 100.0);
    final s = tlSamples(early, d, const Duration(minutes: 5), 0, d.length);
    expect(s.first.i, 0);
    expect(s.first.p, closeTo(early.priceAt(d.first.t), 1e-9));
    expect(tlSamples(mk('4h', d.last.t.add(const Duration(days: 1)), 1, d.last.t.add(const Duration(days: 2)), 2), d, const Duration(minutes: 5), 0, d.length), isEmpty);
    expect(tlSamples(early, const [], const Duration(minutes: 5), 0, 10), isEmpty);
  });

  test('10. tanda HTF tertahan hanya muncul saat stale; pivot pembentuk bertanda lingkaran pada koordinat tepat', () {
    final L = mk('4h', d[100].t, 99.5, d[700].t, 100.5);
    final cap = Cap();
    final c0 = paintWith(d, [L], cap, count: 1100);
    final circ = c0.invocations.where((r) => r.invocation.memberName == #drawCircle).map((r) => r.invocation.positionalArguments[0] as Offset).toList();
    expect(circ.any((o) => (o.dx - cap.x!(100)).abs() < 1e-9 && (o.dy - cap.y!(99.5)).abs() < 1e-9), true);
    expect(circ.any((o) => (o.dx - cap.x!(700)).abs() < 1e-9 && (o.dy - cap.y!(100.5)).abs() < 1e-9), true);
    final base = paintWith(d, [L], Cap(), count: 1100).invocations.length;
    final st = paintWith(d, [L], Cap(), count: 1100, stale: true).invocations.length;
    expect(st, greaterThan(base));
  });

  test('11. deterministik: lukisan ulang dengan masukan sama menghasilkan perintah identik (tanpa repaint/jitter)', () {
    final L = mk('4h', d[100].t, 99.5, d[700].t, 100.5);
    expect(rec(paintWith(d, [L], Cap())), rec(paintWith(d, [L], Cap())));
  });

  test('12. integrasi mesin: garis dari buildTrendLines (H4) dapat dipetakan ke M5 tanpa error dan konsisten dengan priceAt', () {
    final r = math.Random(2);
    final h4 = <Candle>[];
    final t0 = d.first.t.subtract(const Duration(days: 30));
    for (var i = 0; i < 300; i++) {
      final c = 100 + 0.2 * i + 3 * math.sin(2 * math.pi * i / 20) + (r.nextDouble() - 0.5) * 0.1;
      final o = i == 0 ? c : h4.last.c;
      h4.add(Candle(t0.add(Duration(hours: 4 * i)), o, math.max(o, c) + 0.1, math.min(o, c) - 0.1, c, 1));
    }
    final ls = buildTrendLines(h4, '4h');
    expect(ls, isNotEmpty);
    final cap = Cap();
    final c = paintWith(d, ls, cap, count: 600);
    expect(c.invocations, isNotEmpty);
    for (final l in ls) {
      final s = tlSamples(l, d, const Duration(minutes: 5), cap.st, cap.end);
      for (final q in s.where((e) => e.i < d.length)) {
        expect(q.p, closeTo(l.priceAt(d[q.i].t), 1e-9));
      }
    }
  });

  group('HtfFeed', () {
    List<Candle> h(int n, DateTime start, Duration step) {
      final r = math.Random(4);
      final out = <Candle>[];
      for (var i = 0; i < n; i++) {
        final c = 100 + 0.2 * i + 3 * math.sin(2 * math.pi * i / 20) + (r.nextDouble() - 0.5) * 0.1;
        final o = i == 0 ? c : out.last.c;
        out.add(Candle(start.add(step * i), o, math.max(o, c) + 0.4, math.min(o, c) - 0.4, c, 1));
      }
      return out;
    }

    test('13. fetch sekali; refresh hanya saat candle HTF baru selesai; gagal = data terakhir dipertahankan + stale', () async {
      var clock = DateTime.utc(2026, 3, 2, 12, 0);
      final start = clock.subtract(const Duration(hours: 4 * 200)); // candle close terakhir dibuka 4 jam lalu
      var calls = 0;
      var fail = false;
      final feed = HtfFeed((c, tf) async {
        calls++;
        if (fail) throw Exception('jaringan');
        return h(200, start, const Duration(hours: 4));
      }, now: () => clock);
      expect(await feed.sync('EURUSD', ['4h']), true);
      expect(calls, 1);
      final lines0 = feed.linesFor(['4h']);
      expect(lines0, isNotEmpty);
      // belum ada candle HTF baru yang close: tidak fetch
      clock = clock.add(const Duration(minutes: 30));
      expect(await feed.sync('EURUSD', ['4h']), false);
      expect(calls, 1);
      // candle HTF baru selesai tetapi jaringan gagal: pertahankan garis terakhir, tandai tertahan
      clock = clock.add(const Duration(hours: 8));
      fail = true;
      await feed.sync('EURUSD', ['4h']);
      expect(calls, 2);
      expect(feed.stale('4h'), true);
      expect(feed.anyStale(['4h']), true);
      expect(feed.linesFor(['4h']).map((e) => e.id), lines0.map((e) => e.id));
      // pembatasan percobaan ulang (tidak membanjiri)
      await feed.sync('EURUSD', ['4h']);
      expect(calls, 2);
      // pulih
      clock = clock.add(const Duration(seconds: 61));
      fail = false;
      await feed.sync('EURUSD', ['4h']);
      expect(calls, 3);
      expect(feed.stale('4h'), false);
    });

    test('14. gagal sejak awal: tidak ada garis, tidak melempar, tidak ditandai tertahan (belum ada data lama)', () async {
      final feed = HtfFeed((c, tf) async => throw Exception('x'));
      expect(await feed.sync('EURUSD', ['4h', '60m']), false);
      expect(feed.linesFor(['4h', '60m']), isEmpty);
      expect(feed.anyStale(['4h', '60m']), false);
      final short = HtfFeed((c, tf) async => h(10, DateTime.utc(2026), const Duration(hours: 4)));
      expect(await short.sync('EURUSD', ['4h']), false);
    });

    test('15. ganti instrumen membuang data lama; hasil fetch yang terlambat dari instrumen lama diabaikan', () async {
      final gate = Completer<List<Candle>>();
      var n = 0;
      final feed = HtfFeed((c, tf) {
        n++;
        if (c == 'AAA') return gate.future;
        return Future.value(h(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4)));
      }, now: () => DateTime.utc(2027, 1, 1));
      final slow = feed.sync('AAA', ['4h']);
      await Future<void>.delayed(Duration.zero);
      expect(await feed.sync('BBB', ['4h']), true);
      expect(feed.code, 'BBB');
      final idsB = feed.linesFor(['4h']).map((e) => e.id).toList();
      gate.complete(h(200, DateTime.utc(2025, 6, 1), const Duration(hours: 4)));
      await slow;
      expect(feed.code, 'BBB');
      expect(feed.linesFor(['4h']).map((e) => e.id).toList(), idsB);
      expect(n, 2);
    });

    test('16. ganti TF grafik: TF sumber yang sama dipakai ulang tanpa fetch; TF yang tampil mengikuti htfTfsFor', () async {
      var calls = 0;
      final N = DateTime.utc(2026, 6, 1);
      final feed = HtfFeed((c, tf) async {
        calls++;
        final st = tf == '4h' ? const Duration(hours: 4) : tf == '60m' ? const Duration(hours: 1) : const Duration(minutes: 15);
        return h(200, N.subtract(st * 200), st);
      }, now: () => N);
      await feed.sync('X', htfTfsFor('5m'));
      expect(calls, 3);
      await feed.sync('X', htfTfsFor('15m'));
      await feed.sync('X', htfTfsFor('60m'));
      expect(calls, 3, reason: 'tanpa fetch ulang saat TF grafik berganti');
      expect(feed.linesFor(htfTfsFor('60m')).every((l) => l.tf == '4h'), true);
      expect(htfTfsFor('1d'), isEmpty);
    });

    test('17. data tidak berubah = tidak ada perubahan/repaint (garis identik)', () async {
      final data = h(200, DateTime.utc(2026, 1, 1), const Duration(hours: 4));
      var clock = data.last.t.add(const Duration(hours: 9));
      final feed = HtfFeed((c, tf) async => data, now: () => clock);
      await feed.sync('X', ['4h']);
      final a = feed.linesFor(['4h']).map((e) => e.id).toList();
      clock = clock.add(const Duration(minutes: 5));
      expect(await feed.sync('X', ['4h']), false);
      expect(feed.linesFor(['4h']).map((e) => e.id).toList(), a);
    });
  });

  test('18. toggle tersimpan setelah aplikasi ditutup dan dibuka kembali; default pertama = H4 + H1', () async {
    SharedPreferences.setMockInitialValues({});
    var v = await HtfPrefs.load();
    expect([v.h4, v.h1, v.m15, v.dim], [true, true, false, false]);
    await HtfPrefs.save(true, false, true);
    SharedPreferences.resetStatic(); // simulasi proses aplikasi baru
    v = await HtfPrefs.load();
    expect([v.h4, v.h1, v.m15], [true, false, true]);
    await HtfPrefs.save(false, false, false);
    expect((await HtfPrefs.load()).m15, false);
  });

  test('19. kemurnian & isolasi: HTF tidak masuk mesin trading; charts.dart hanya mendapat hook', () {
    String src(String f) => File('lib/$f').readAsStringSync();
    for (final f in Directory('lib').listSync().whereType<File>()) {
      final n = f.path.split('/').last;
      if (n == 'analysis_page.dart' || n.startsWith('htf_')) continue;
      final t = f.readAsStringSync();
      expect(t.contains('htf_trend') || t.contains('htf_feed') || t.contains('HtfFeed') || t.contains('TrendLine'), false, reason: '$n tidak boleh memakai trend line HTF');
    }
    final charts = src('charts.dart');
    expect(charts.contains('htf'), false, reason: 'charts.dart tidak mengenal HTF, hanya hook generik');
    expect(charts.contains('final PriceOverlay? overlay;'), true);
    final feedImports = RegExp(r"^import '([^']+)'", multiLine: true).allMatches(src('htf_feed.dart')).map((m) => m.group(1)!).toList();
    expect(feedImports, ['dart:math', 'package:shared_preferences/shared_preferences.dart', 'data.dart', 'htf_trend.dart']);
    final paintImports = RegExp(r"^import '([^']+)'", multiLine: true).allMatches(src('htf_trend_paint.dart')).map((m) => m.group(1)!).toList();
    expect(paintImports, ['dart:math', 'package:flutter/material.dart', 'data.dart', 'htf_bias.dart', 'htf_trend.dart']);
    final page = src('analysis_page.dart');
    expect(page.contains('overlay: composeOverlays(_tlOverlay(), amdOverlayOf('), true, reason: 'overlay HTF tetap ada; AMD (OFF=null) hanya digabung lewat composeOverlays');
    final helper = page.substring(page.indexOf('// HTF Trend Line (alat bantu visual'), page.indexOf('PriceOverlay? _tlOverlay()'));
    expect(helper.contains('Timer'), false, reason: 'tanpa timer tambahan');
    expect(helper.contains('lifecycleState'), true, reason: 'lewati saat background');
    // data HTF tidak boleh masuk analisis/skor: tidak ada pemanggilan analyze*/recommend/evaluateSetup yang membawa _htf
    for (final m in RegExp(r'(analyze|analyzeSmc|recommend\w*|evaluateSetup)\([^;]*_htf[^;]*;').allMatches(page)) {
      fail('HTF masuk analisis: ${m.group(0)}');
    }
  });
}
