// Uji mesin HTF Trend Line (Tahap 2): pivot terkonfirmasi, tanpa look-ahead/repaint, identitas stabil, status & breakout, koordinat waktu.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/htf_trend.dart';

final t0 = DateTime.utc(2026, 1, 5, 0, 0);
const stepMin = 60;

/// Seri sintetis: tren (drift per candle) + osilasi sinus -> pivot low/high teratur. Deterministik (seed).
List<Candle> zig(int n, {double drift = 0.2, double amp = 3, int period = 20, int seed = 1}) {
  final r = math.Random(seed);
  final out = <Candle>[];
  var prev = 100.0;
  for (var i = 0; i < n; i++) {
    final c = 100 + drift * i + amp * math.sin(2 * math.pi * i / period) + (r.nextDouble() - 0.5) * 0.1;
    final o = i == 0 ? c : prev;
    out.add(Candle(t0.add(Duration(minutes: stepMin * i)), o, math.max(o, c) + 0.4, math.min(o, c) - 0.4, c, 1000));
    prev = c;
  }
  return out;
}

List<Candle> walk(int n, int seed) {
  final r = math.Random(seed);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 2.4 + math.sin(i / 9) * 0.5;
    out.add(Candle(t0.add(Duration(minutes: stepMin * i)), o, math.max(o, p) + r.nextDouble() * 0.8, math.min(o, p) - r.nextDouble() * 0.8, p, 1000));
  }
  return out;
}

Candle nxt(Candle prev, double o, double h, double l, double c) => Candle(prev.t.add(const Duration(minutes: stepMin)), o, h, l, c, 1000);

String sig(List<TrendLine> l) => l.map((x) => '${x.id}#${x.status.name}#${x.quality}#${x.touches}#${x.closeBreak}#${x.atIndex}').join('\n');

void main() {
  final base = zig(300);

  test('1. pivot hanya yang sudah terkonfirmasi: i2 + k <= indeks evaluasi', () {
    for (final T in [60, 100, 150, 200, 250, 299]) {
      for (final l in buildTrendLines(base, '60m', upTo: T)) {
        expect(l.confirmedAt, l.i2 + 3);
        expect(l.confirmedAt, lessThanOrEqualTo(T), reason: 'T=$T ${l.id}');
        expect(l.atIndex, T);
      }
    }
  });

  test('2. tanpa look-ahead: mengubah candle SESUDAH T tidak mengubah hasil di T (dan sama dengan data terpotong)', () {
    for (final T in [90, 140, 199, 260]) {
      final junk = [for (var i = 0; i < base.length; i++) i <= T ? base[i] : Candle(base[i].t, 500 + i.toDouble(), 600 + i.toDouble(), 10, 20 + (i % 7).toDouble(), 1)];
      final a = buildTrendLines(base, '60m', upTo: T);
      expect(sig(buildTrendLines(junk, '60m', upTo: T)), sig(a), reason: 'T=$T');
      expect(sig(buildTrendLines(base.sublist(0, T + 1), '60m')), sig(a), reason: 'terpotong T=$T');
      expect(a, isNotEmpty);
    }
  });

  test('3. tidak repaint: garis yang bertahan setelah candle baru close memiliki geometri identik; hanya status/kualitas berevolusi', () {
    var kept = 0, total = 0;
    for (var T = 80; T < 290; T += 5) {
      final a = buildTrendLines(base, '60m', upTo: T), b = buildTrendLines(base, '60m', upTo: T + 1);
      for (final la in a) {
        total++;
        final m = b.where((x) => x.id == la.id);
        if (m.isEmpty) continue;
        kept++;
        final lb = m.first;
        expect([lb.i1, lb.i2, lb.t1, lb.t2, lb.p1, lb.p2, lb.slope, lb.confirmedAt], [la.i1, la.i2, la.t1, la.t2, la.p1, la.p2, la.slope, la.confirmedAt]);
        expect(lb.atIndex, T + 1);
      }
    }
    expect(total, greaterThan(20));
    expect(kept / total, greaterThan(0.6), reason: 'garis stabil dari candle ke candle');
  });

  test('4. uptrend: garis bullish (HL) dengan kemiringan positif, kualitas tinggi, tidak ada garis bearish', () {
    final ls = buildTrendLines(base, '60m');
    final bull = ls.where((l) => l.bull).toList();
    expect(bull, isNotEmpty);
    expect(ls.where((l) => !l.bull), isEmpty, reason: 'LH tidak terbentuk pada uptrend teratur');
    for (final l in bull) {
      expect(l.p2, greaterThan(l.p1), reason: 'Higher Low');
      expect(l.slope, greaterThan(0));
      expect(l.touches, greaterThanOrEqualTo(3));
      expect(l.label, 'TL H1 BULL');
    }
    expect(bull.first.quality, greaterThanOrEqualTo(60));
    expect([TlStatus.active, TlStatus.tested], contains(bull.first.status));
  });

  test('5. downtrend: garis bearish (LH) dengan kemiringan negatif, tidak ada garis bullish', () {
    final ls = buildTrendLines(zig(300, drift: -0.2), '15m');
    expect(ls.where((l) => !l.bull), isNotEmpty);
    expect(ls.where((l) => l.bull), isEmpty);
    for (final l in ls) {
      expect(l.p2, lessThan(l.p1), reason: 'Lower High');
      expect(l.slope, lessThan(0));
      expect(l.label, 'TL M15 BEAR');
    }
  });

  test('6. minimal dua pivot terkonfirmasi: data pendek atau tanpa pivot menghasilkan kosong', () {
    expect(buildTrendLines(base.sublist(0, 30), '60m'), isEmpty);
    final mono = [for (var i = 0; i < 200; i++) Candle(t0.add(Duration(minutes: 60 * i)), 100.0 + i, 100.5 + i, 99.5 + i, 100.5 + i, 1)];
    expect(buildTrendLines(mono, '60m'), isEmpty, reason: 'tanpa swing tidak ada garis');
    // satu pivot saja tidak cukup
    expect(evaluateLine(base, '60m', 5, 5, TlDir.bull), isNull);
  });

  group('breakout (ditest pada garis yang sama lewat evaluateLine)', () {
    final L0 = buildTrendLines(base, '60m').firstWhere((l) => l.bull);
    List<Candle> ext(List<Candle> add) => [...base, ...add];
    double v(int k) => L0.priceAt(base.last.t.add(Duration(minutes: stepMin * k)));
    TrendLine ev(List<Candle> c) => evaluateLine(c, '60m', L0.i1, L0.i2, TlDir.bull)!;

    test('7a. wick menembus tetapi close bertahan = penetrasi wick, BUKAN breakout', () {
      final x = nxt(base.last, v(1) + 1.0, v(1) + 1.2, v(1) - 1.5, v(1) + 0.8);
      final l = ev(ext([x]));
      expect(l.closeBreak, false);
      expect(l.wickPens, greaterThanOrEqualTo(1));
      expect(l.status, isNot(TlStatus.broken));
      expect(l.brokenAt, isNull);
    });

    test('7b. candle close menembus tanpa displacement = BROKEN (bukan displacement)', () {
      final x = nxt(base.last, v(1) - 0.4, v(1) - 0.3, v(1) - 1.2, v(1) - 1.0);
      final l = ev(ext([x]));
      expect(l.closeBreak, true);
      expect(l.displacement, false);
      expect(l.status, TlStatus.broken);
      expect(l.brokenAt, base.length);
    });

    test('7c. breakout dengan displacement (badan besar, close jauh melewati garis)', () {
      final x = nxt(base.last, v(1) + 0.5, v(1) + 0.6, v(1) - 2.7, v(1) - 2.5);
      final l = ev(ext([x]));
      expect(l.closeBreak, true);
      expect(l.displacement, true);
      expect(l.status, TlStatus.broken);
    });

    test('7d. close kembali ke sisi semula dalam jendela singkat = POTENTIAL FALSE BREAK (garis tidak dianggap patah)', () {
      final x1 = nxt(base.last, v(1) - 0.4, v(1) - 0.3, v(1) - 1.2, v(1) - 1.0);
      final x2 = nxt(x1, v(1) - 1.0, v(2) + 1.0, v(1) - 1.1, v(2) + 0.8);
      final l = ev(ext([x1, x2]));
      expect(l.falseBreak, true);
      expect(l.closeBreak, false);
      expect(l.status, isNot(TlStatus.broken));
    });

    test('7e. setelah tembus, harga kembali menguji garis dari bawah lalu ditolak = retest', () {
      final x1 = nxt(base.last, v(1) + 0.5, v(1) + 0.6, v(1) - 2.7, v(1) - 2.5);
      final x2 = nxt(x1, v(1) - 2.5, v(2) + 0.05, v(1) - 2.6, v(2) - 0.8);
      final l = ev(ext([x1, x2]));
      expect(l.closeBreak, true);
      expect(l.retested, true);
      expect(l.status, TlStatus.broken);
    });

    test('7f. breakout tertahan lama (tanpa kembali) tetap BROKEN dan identitas garis tidak berubah', () {
      final x1 = nxt(base.last, v(1) - 0.4, v(1) - 0.3, v(1) - 1.2, v(1) - 1.0);
      final xs = <Candle>[x1];
      for (var j = 2; j <= 8; j++) {
        xs.add(nxt(xs.last, xs.last.c, xs.last.c + 0.2, xs.last.c - 0.9, xs.last.c - 0.5));
      }
      final l = ev(ext(xs));
      expect(l.status, TlStatus.broken);
      expect(l.id, L0.id, reason: 'identitas stabil: hanya status yang berevolusi');
    });

    test('7g. identitas tidak berubah saat candle netral ditambahkan', () {
      final c2 = ext([nxt(base.last, base.last.c, base.last.c + 0.3, base.last.c - 0.3, base.last.c + 0.1)]);
      expect(ev(c2).id, L0.id);
      expect(ev(c2).atIndex, base.length);
    });
  });

  test('8. invarian pada random walk (banyak seed dan titik evaluasi)', () {
    for (var seed = 1; seed <= 6; seed++) {
      final c = walk(420, seed);
      for (var T = 120; T < 420; T += 23) {
        final ls = buildTrendLines(c, '4h', upTo: T);
        final ids = <String>{};
        for (final l in ls) {
          expect(ids.add(l.id), true, reason: 'id unik');
          expect(l.status, isNot(TlStatus.invalid), reason: 'INVALID tidak ditampilkan');
          expect(l.quality, inInclusiveRange(0, 100));
          expect(l.i2, greaterThan(l.i1));
          expect(l.confirmedAt, l.i2 + 3);
          expect(l.confirmedAt, lessThanOrEqualTo(T));
          expect(l.touches, greaterThanOrEqualTo(2));
          expect(l.p1, l.bull ? c[l.i1].l : c[l.i1].h, reason: 'titik pembentuk = harga pivot sebenarnya');
          expect(l.p2, l.bull ? c[l.i2].l : c[l.i2].h);
          expect(l.t1, c[l.i1].t);
          expect(l.bull ? l.p2 > l.p1 : l.p2 < l.p1, true, reason: 'HL / LH');
          if (l.status == TlStatus.broken) {
            expect(l.closeBreak, true);
            expect(l.brokenAt, isNotNull);
            expect(l.brokenAt!, greaterThan(l.i2));
          }
          if (l.displacement || l.retested) expect(l.closeBreak, true);
          if (l.status == TlStatus.weak) expect(l.quality, lessThan(45));
          if (l.status == TlStatus.active) expect(l.postTouches == 0 && l.wickPens == 0, true);
          if (l.status == TlStatus.tested) expect(l.postTouches > 0 || l.wickPens > 0, true);
        }
        for (final bull in [true, false]) {
          final g = ls.where((l) => l.bull == bull).toList();
          expect(g.length, lessThanOrEqualTo(2));
          if (g.length == 2) {
            expect(g[0].i1 != g[1].i1 && g[0].i2 != g[1].i2, true, reason: 'tidak berbagi pivot');
          }
        }
      }
    }
  });

  test('9. kualitas rendah = WEAK (ambang dapat diatur) dan tidak mengubah geometri', () {
    final a = buildTrendLines(base, '60m');
    final b = buildTrendLines(base, '60m', p: const TlParams(weakBelow: 101));
    expect(b, isNotEmpty);
    for (final l in b) {
      expect(l.status, TlStatus.weak);
    }
    expect([for (final l in a) l.id], [for (final l in b) l.id]);
  });

  test('10. koordinat: harga garis linear terhadap WAKTU dan konsisten saat dipetakan ke TF lebih kecil (H4 pada M5)', () {
    final l = buildTrendLines(base, '4h').firstWhere((x) => x.bull);
    expect(l.priceAt(l.t1), closeTo(l.p1, 1e-9));
    expect(l.priceAt(l.t2), closeTo(l.p2, 1e-9));
    final mid = l.t1.add(Duration(milliseconds: (l.t2.difference(l.t1).inMilliseconds / 2).round()));
    expect(l.priceAt(mid), closeTo((l.p1 + l.p2) / 2, 1e-6));
    // ekstrapolasi ke kanan melewati candle terakhir (proyeksi)
    final fut = l.t2.add(const Duration(hours: 12));
    expect(l.priceAt(fut), closeTo(l.p2 + l.slope * 12 * 3600 * 1000, 1e-6));
    // candle M5 di antara dua pivot: harga monoton naik dan berada di antara p1..p2
    var prev = l.priceAt(l.t1);
    for (var t = l.t1; t.isBefore(l.t2); t = t.add(const Duration(minutes: 5))) {
      final p = l.priceAt(t);
      expect(p, greaterThanOrEqualTo(prev - 1e-9));
      expect(p, inInclusiveRange(l.p1 - 1e-9, l.p2 + 1e-9));
      prev = p;
    }
  });

  test('11. TF yang ditampilkan menurut TF grafik dan label identitas timeframe', () {
    expect(htfTfsFor('5m'), ['4h', '60m', '15m']);
    expect(htfTfsFor('1m'), ['4h', '60m', '15m']);
    expect(htfTfsFor('15m'), ['4h', '60m']);
    expect(htfTfsFor('60m'), ['4h']);
    expect(htfTfsFor('4h'), isEmpty);
    expect(htfTfsFor('1d'), isEmpty);
    expect(tfShort('4h'), 'H4');
    expect(tfShort('60m'), 'H1');
    expect(tfShort('15m'), 'M15');
    final l4 = buildTrendLines(zig(300), '4h').first;
    expect(l4.label, startsWith('TL H4 '));
  });

  test('12. mesin murni: hanya bergantung pada data.dart + dart:math; tidak menyentuh SMC/keputusan/notifikasi', () {
    final src = File('lib/htf_trend.dart').readAsStringSync();
    final imports = RegExp(r"^import '([^']+)';", multiLine: true).allMatches(src).map((m) => m.group(1)!).toList();
    expect(imports, ['dart:math', 'data.dart']);
    for (final f in ['smc', 'decision', 'notifier', 'monitor', 'mtf', 'confluence', 'ob_strength', 'ob_quality']) {
      expect(src.contains("'$f.dart'"), false, reason: f);
    }
  });
}
