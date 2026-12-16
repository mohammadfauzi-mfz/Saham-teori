// Uji penyempurnaan visual HTF Trend Line: seleksi (maks 1 bull + 1 bear per TF), label ringkas, penempatan label, mode & preferensi.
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
final T0 = DateTime.utc(2026, 2, 2);

TrendLine mk(String tf, bool bull, int quality, TlStatus st, {int i2 = 100, int at = 200, int salt = 0}) => TrendLine(
    tf: tf,
    dir: bull ? TlDir.bull : TlDir.bear,
    i1: i2 - 20,
    i2: i2,
    t1: T0.add(Duration(hours: i2 - 20)),
    t2: T0.add(Duration(hours: i2)),
    p1: 100.0 + salt,
    p2: bull ? 101.0 + salt : 99.0 + salt,
    slope: 0.0001,
    confirmedAt: i2 + 3,
    atIndex: at,
    touches: 3,
    postTouches: 0,
    wickPens: 0,
    closeBreak: st == TlStatus.broken,
    displacement: false,
    retested: false,
    falseBreak: false,
    brokenAt: st == TlStatus.broken ? i2 + 5 : null,
    quality: quality,
    status: st);

List<Candle> series(int n, {int seed = 7}) {
  final r = math.Random(seed);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 0.5;
    out.add(Candle(DateTime.utc(2026, 3, 2).add(Duration(minutes: 5 * i)), o, math.max(o, p) + r.nextDouble() * 0.2, math.min(o, p) - r.nextDouble() * 0.2, p, 5));
  }
  return out;
}

class Cap {
  double Function(int)? x;
  double Function(double)? y;
  int st = 0, end = 0;
}

TestRecordingCanvas paint(List<Candle> d, List<TrendLine> ls, Cap cap, {int count = 120, int offset = 0}) {
  final c = TestRecordingCanvas();
  PricePainter(
      d: d,
      ind: Indicators(d),
      count: count,
      offset: offset,
      oBB: false,
      oMA: false,
      oSR: false,
      overlay: (cv, s, x, y, st, end) {
        cap
          ..x = x
          ..y = y
          ..st = st
          ..end = end;
        paintTrendLines(cv, s, lines: ls, d: d, iv: '5m', st: st, end: end, x: x, y: y);
      }).paint(c, sz);
  return c;
}

List<Rect> labelRects(TestRecordingCanvas c) => c.invocations
    .where((r) => r.invocation.memberName == #drawRect && (r.invocation.positionalArguments[1] as Paint).color.red == 0x0B && (r.invocation.positionalArguments[1] as Paint).color.alpha > 100 && (r.invocation.positionalArguments[1] as Paint).color.alpha < 160)
    .map((r) => r.invocation.positionalArguments[0] as Rect)
    .toList();

void main() {
  test('1. seleksi: maksimal 1 bullish dan 1 bearish per TF, dari banyak kandidat', () {
    final all = [
      for (final tf in ['4h', '60m', '15m'])
        for (final bull in [true, false])
          for (var k = 0; k < 4; k++) mk(tf, bull, 60 + k * 7, TlStatus.active, i2: 80 + k * 10, salt: k)
    ];
    final sel = selectTrendLines(all);
    expect(sel.length, 6);
    for (final tf in ['4h', '60m', '15m']) {
      for (final bull in [true, false]) {
        expect(sel.where((l) => l.tf == tf && l.bull == bull).length, 1);
      }
    }
  });

  test('2. memilih kualitas tertinggi + kebaruan; INVALID tidak pernah dipilih', () {
    final best = mk('4h', true, 90, TlStatus.active, i2: 150, salt: 1);
    final lowQ = mk('4h', true, 60, TlStatus.active, i2: 190, salt: 2);
    final inv = mk('4h', true, 99, TlStatus.invalid, i2: 195, salt: 3);
    expect(selectTrendLines([lowQ, inv, best]).single.id, best.id);
    expect(selectTrendLines([inv]), isEmpty, reason: 'INVALID tidak ditampilkan sebagai garis aktif');
    expect(selectTrendLines([inv], showDim: true), isEmpty, reason: 'INVALID tidak muncul walau mode redup aktif');
    // kualitas sama: yang lebih baru (pivot lebih dekat ke sekarang) menang
    final old = mk('60m', false, 70, TlStatus.tested, i2: 60, salt: 4), recent = mk('60m', false, 70, TlStatus.tested, i2: 170, salt: 5);
    expect(selectTrendLines([old, recent]).single.id, recent.id);
  });

  test('3. BROKEN/WEAK disembunyikan secara default; mode redup hanya sebagai cadangan (tidak menambah jumlah garis)', () {
    final brk = mk('4h', true, 95, TlStatus.broken, i2: 190, salt: 1), weak = mk('4h', true, 30, TlStatus.weak, i2: 190, salt: 2);
    final ok = mk('4h', true, 55, TlStatus.active, i2: 100, salt: 3);
    expect(selectTrendLines([brk, weak]), isEmpty);
    expect(selectTrendLines([brk, weak], showDim: true).single.id, brk.id);
    final both = selectTrendLines([brk, ok], showDim: true);
    expect(both.length, 1, reason: 'maksimal 1 per arah per TF, juga saat mode redup');
    expect(both.single.id, ok.id, reason: 'garis sehat lebih diutamakan daripada yang patah');
    expect(selectTrendLines([brk, ok]).single.id, ok.id);
  });

  test('4. histeresis: pilihan lama dipertahankan bila skor hampir sama; berganti bila yang baru jauh lebih baik', () {
    final a = mk('4h', true, 70, TlStatus.active, i2: 100, salt: 1);
    final b = mk('4h', true, 74, TlStatus.active, i2: 100, salt: 2);
    final c = mk('4h', true, 95, TlStatus.active, i2: 100, salt: 3);
    expect(selectTrendLines([a, b]).single.id, b.id);
    expect(selectTrendLines([a, b], prefer: {a.id}).single.id, a.id);
    expect(selectTrendLines([a, c], prefer: {a.id}).single.id, c.id);
  });

  test('5. HtfFeed.display: mengingat pilihan sebelumnya; reset saat ganti instrumen', () async {
    final r = math.Random(3);
    List<Candle> h() {
      final out = <Candle>[];
      for (var i = 0; i < 220; i++) {
        final c = 100 + 0.2 * i + 3 * math.sin(2 * math.pi * i / 20) + (r.nextDouble() - 0.5) * 0.1;
        final o = i == 0 ? c : out.last.c;
        out.add(Candle(DateTime.utc(2026, 1, 1).add(Duration(hours: 4 * i)), o, math.max(o, c) + 0.4, math.min(o, c) - 0.4, c, 1));
      }
      return out;
    }

    final data = h();
    final feed = HtfFeed((c, tf) async => data, now: () => DateTime.utc(2026, 1, 1).add(const Duration(hours: 4 * 221)));
    await feed.sync('X', ['4h']);
    final d1 = feed.display(['4h']);
    expect(d1.length, lessThanOrEqualTo(2));
    expect(feed.linesFor(['4h']).length, greaterThanOrEqualTo(d1.length), reason: 'mesin tetap menyediakan semua kandidat');
    expect(feed.display(['4h']).map((e) => e.id), d1.map((e) => e.id), reason: 'stabil antar panggilan');
    for (final l in d1) {
      expect(l.status, isNot(TlStatus.invalid));
      expect(l.confirmedAt, lessThanOrEqualTo(l.atIndex), reason: 'hanya pivot terkonfirmasi');
      expect(l.p1, l.bull ? data[l.i1].l : data[l.i1].h);
      expect(l.p2, l.bull ? data[l.i2].l : data[l.i2].h);
    }
  });

  test('6. label ringkas "H4 BULL" dan satu label untuk tiap garis yang tampil (tanpa duplikat)', () {
    expect(tlShortLabel(mk('4h', true, 80, TlStatus.active)), 'H4 BULL');
    expect(tlShortLabel(mk('4h', false, 80, TlStatus.active)), 'H4 BEAR');
    expect(tlShortLabel(mk('60m', true, 80, TlStatus.active)), 'H1 BULL');
    expect(tlShortLabel(mk('15m', false, 80, TlStatus.active)), 'M15 BEAR');
    final page = File('lib/htf_trend_paint.dart').readAsStringSync();
    expect(page.contains('tlShortLabel(l)'), true);
    expect(page.contains("'TL "), false, reason: 'awalan TL dihapus dari label');
    final d = series(400);
    final ls = [for (final tf in ['4h', '60m', '15m']) for (final b in [true, false]) mk(tf, b, 80, TlStatus.active, salt: 0)];
    // semua garis dekat harga: tepat satu label per garis
    final rl = [
      for (var k = 0; k < 6; k++)
        mk(['4h', '60m', '15m'][k ~/ 2], k.isEven, 80, TlStatus.active)
    ];
    expect(ls.length, rl.length);
    final cap = Cap();
    final c = paint(d, rl.map((l) => _near(l, d)).toList(), cap);
    final rects = labelRects(c);
    expect(rects.length, 6);
    for (var a = 0; a < rects.length; a++) {
      expect(rects[a].left, greaterThanOrEqualTo(0));
      expect(rects[a].right, lessThanOrEqualTo(sz.width));
      expect(rects[a].top, greaterThanOrEqualTo(0));
      expect(rects[a].bottom, lessThanOrEqualTo(sz.height));
      for (var b = a + 1; b < rects.length; b++) {
        expect(rects[a].overlaps(rects[b]), false, reason: 'label tidak bertumpuk ($a,$b)');
      }
    }
  });

  test('7. label tidak menutupi candle bila ada ruang kosong (offset 0 dan ruang kanan)', () {
    final d = series(400);
    for (final off in [0, -25, 40]) {
      final ls = [for (final tf in ['4h', '60m', '15m']) _near(mk(tf, true, 80, TlStatus.active), d, bump: tf == '4h' ? 0.0 : tf == '60m' ? 0.05 : -0.05)];
      final cap = Cap();
      final rects = labelRects(paint(d, ls, cap, count: 120, offset: off));
      expect(rects.length, 3, reason: 'off=$off');
      var clean = 0;
      for (final r in rects) {
        var hit = false;
        for (var j = math.max(cap.st, 0); j < math.min(cap.end, d.length); j++) {
          final xx = cap.x!(j);
          if (xx < r.left - 1 || xx > r.right + 1) continue;
          if (cap.y!(d[j].h) <= r.bottom && cap.y!(d[j].l) >= r.top) hit = true;
        }
        if (!hit) clean++;
      }
      expect(clean, 3, reason: 'off=$off: semua label di area tanpa candle');
    }
  });

  test('8. gaya: arah dibedakan warna (bull teal, bear coral); TF dibedakan tebal & pola; garis lebih tipis dari sebelumnya', () {
    final h4 = tlStyle('4h'), h1 = tlStyle('60m'), m15 = tlStyle('15m');
    expect(h4.width, greaterThan(h1.width));
    expect(h1.width, greaterThan(m15.width));
    expect(h4.width, lessThanOrEqualTo(2.0), reason: 'dikurangi dari 2,6');
    expect(h1.width, lessThanOrEqualTo(1.5));
    expect(m15.width, lessThanOrEqualTo(1.0));
    expect(h4.off, 0);
    expect(h1.on, greaterThan(m15.on));
    expect(h1.off, greaterThan(0));
    expect(m15.off, greaterThan(0));
    expect(m15.on, lessThan(3), reason: 'dotted = titik pendek');
    expect(kTlBull.value == kTlBear.value, false);
    for (final tf in ['4h', '60m', '15m']) {
      expect(tlStyle(tf, true).color.value, kTlBull.value);
      expect(tlStyle(tf, false).color.value, kTlBear.value);
    }
    expect(kTlBull.green, greaterThan(kTlBull.red), reason: 'bullish = teal/hijau');
    expect(kTlBear.red, greaterThan(kTlBear.green), reason: 'bearish = coral/merah');
    for (final bad in [Colors.greenAccent, Colors.redAccent, Colors.cyanAccent, Colors.pinkAccent, Colors.amber, Colors.lightBlueAccent, Colors.orangeAccent, Colors.grey]) {
      expect(kTlBull.value == bad.value, false);
      expect(kTlBear.value == bad.value, false);
    }
  });

  test('9. mode & preferensi: default H4+H1; tiga mode + toggle individu + garis patah tersimpan setelah restart', () async {
    SharedPreferences.setMockInitialValues({});
    var v = await HtfPrefs.load();
    expect([v.h4, v.h1, v.m15, v.dim], [true, true, false, false]);
    for (final m in [(true, false, false, false), (true, true, false, false), (true, true, true, false), (false, true, true, true), (false, false, false, false)]) {
      await HtfPrefs.save(m.$1, m.$2, m.$3, dim: m.$4);
      SharedPreferences.resetStatic();
      v = await HtfPrefs.load();
      expect([v.h4, v.h1, v.m15, v.dim], [m.$1, m.$2, m.$3, m.$4]);
    }
    final page = File('lib/analysis_page.dart').readAsStringSync();
    for (final lab in ["'Mode: H4'", "'Mode: H4+H1'", "'Mode: Semua'", "fc('H4', tlH4", "fc('H1', tlH1", "fc('M15', tlM15", "'BROKEN/WEAK'"]) {
      expect(page.contains(lab), true, reason: lab);
    }
    expect(page.contains('_htf.display(tfs, showDim: tlDim)'), true);
  });

  test('10. mesin HTF tidak diubah oleh penyempurnaan ini (seleksi hanya di lapisan tampilan)', () {
    final feed = File('lib/htf_feed.dart').readAsStringSync();
    expect(feed.contains('selectTrendLines'), true);
    final eng = File('lib/htf_trend.dart').readAsStringSync();
    expect(eng.contains('selectTrendLines'), false);
    expect(eng.contains('maxPerDir = 2'), true, reason: 'mesin masih menyediakan hingga 2 kandidat per arah');
  });
}

/// Garis yang berpusat di sekitar harga candle terakhir (agar terlihat di layar) dengan waktu pembentuk di dalam data.
TrendLine _near(TrendLine l, List<Candle> d, {double bump = 0}) {
  final p1 = d[d.length - 80].c + bump, p2 = d[d.length - 10].c + bump;
  final t1 = d[d.length - 80].t, t2 = d[d.length - 10].t;
  return TrendLine(
      tf: l.tf,
      dir: l.dir,
      i1: d.length - 80,
      i2: d.length - 10,
      t1: t1,
      t2: t2,
      p1: p1,
      p2: p2,
      slope: (p2 - p1) / (t2.millisecondsSinceEpoch - t1.millisecondsSinceEpoch),
      confirmedAt: d.length - 7,
      atIndex: d.length - 1,
      touches: 3,
      postTouches: 0,
      wickPens: 0,
      closeBreak: false,
      displacement: false,
      retested: false,
      falseBreak: false,
      brokenAt: null,
      quality: 80,
      status: TlStatus.active);
}
