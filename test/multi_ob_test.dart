// Uji Multi OB: overlap searah, pemetaan timestamp, zoom/pan, tidak mengubah rentang harga chart, feed (tanpa data lama, tanpa fetch berulang),
// dan bukti bahwa mesin existing tidak berubah. Visual saja.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_view.dart' show composeOverlays;
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/multi_ob_view.dart';
import 'package:saham_teori/price_axis.dart';
import 'package:saham_teori/smc.dart';

const _dir = 'test/amd_parity_data';
final _cache = <String, List<Candle>>{};
List<Candle> load(String key) => _cache.putIfAbsent(key, () {
      final raw = utf8.decode(gzip.decode(File('$_dir/$key.csv.gz').readAsBytesSync()));
      final d = <Candle>[];
      for (final line in raw.split('\n')) {
        if (line.isEmpty) continue;
        final p = line.split(',');
        d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0));
      }
      return d;
    });

final t0 = DateTime.utc(2026, 1, 5, 8);
MobZone z(String tf, int minutes, double lo, double hi, bool bull) => MobZone(tf, t0.add(Duration(minutes: minutes)), lo, hi, bull, ZStatus.fresh);

List<Candle> m5(int n, {int seed = 3, DateTime? start}) {
  final r = math.Random(seed);
  var p = 100.0;
  var t = start ?? t0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 0.4;
    out.add(Candle(t, o, math.max(o, p) + 0.1, math.min(o, p) - 0.1, p, 10));
    t = t.add(const Duration(minutes: 5));
  }
  return out;
}

String fp(Smc? s) => s == null ? 'null' : '${s.trend}|${s.trendMajor}|${[for (final o in s.obs) '${o.from}:${o.lo}:${o.hi}:${o.bull}:${o.status.name}'].join(',')}|${[for (final f in s.fvgs) '${f.from}:${f.lo}:${f.hi}'].join(',')}';

/// Gambar overlay pada kanvas 400x300 dengan pemetaan linear; kembalikan piksel RGBA.
Future<({ByteData px, int w, int h})> paintOv(PriceOverlay ov, {required double Function(int) x, required double Function(double) y, int st = 0, int end = 100}) async {
  const w = 400, h = 300;
  final rec = ui.PictureRecorder();
  final cv = Canvas(rec);
  ov(cv, const Size(400, 300), x, y, st, end);
  final img = await rec.endRecording().toImage(w, h);
  final bd = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  return (px: bd, w: w, h: h);
}

List<int> pix(({ByteData px, int w, int h}) r, int x, int y) {
  final o = (y * r.w + x) * 4;
  return [r.px.getUint8(o), r.px.getUint8(o + 1), r.px.getUint8(o + 2), r.px.getUint8(o + 3)];
}

void main() {
  group('overlap (pure)', () {
    test('bullish: 2000-2010 x 2005-2012 => 2005-2010', () {
      final o = mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 10, 2005, 2012, true)]);
      expect(o.length, 1);
      expect([o[0].lo, o[0].hi, o[0].bull], [2005, 2010, true]);
    });
    test('bearish: overlap terdeteksi', () {
      final o = mobOverlaps([z('15m', 0, 2000, 2010, false)], [z('5m', 10, 1995, 2004, false)]);
      expect(o.length, 1);
      expect([o[0].lo, o[0].hi, o[0].bull], [2000, 2004, false]);
    });
    test('tidak beririsan (terpisah / hanya bersentuhan) => tanpa overlap', () {
      expect(mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 0, 2011, 2020, true)]), isEmpty);
      expect(mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 0, 2010, 2020, true)]), isEmpty, reason: 'High == Low bukan irisan (harus High > Low)');
      expect(mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 0, 1980, 1999.99, true)]), isEmpty);
      expect(mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 0, 2009.99, 2020, true)]).length, 1);
    });
    test('arah berlawanan => bukan confluence searah', () {
      expect(mobOverlaps([z('15m', 0, 2000, 2010, true)], [z('5m', 0, 2005, 2012, false)]), isEmpty);
      expect(mobOverlaps([z('15m', 0, 2000, 2010, false)], [z('5m', 0, 2005, 2012, true)]), isEmpty);
    });
    test('beberapa zona: hanya pasangan searah yang beririsan; OB asli tidak diubah', () {
      final a = [z('15m', 0, 2000, 2010, true), z('15m', 5, 2030, 2040, false)];
      final b = [z('5m', 0, 2005, 2012, true), z('5m', 5, 2035, 2050, false), z('5m', 9, 2001, 2002, false)];
      final o = mobOverlaps(a, b);
      expect(o.map((e) => [e.lo, e.hi, e.bull]).toList(), [
        [2005.0, 2010.0, true],
        [2035.0, 2040.0, false]
      ]);
      expect([a[0].lo, a[0].hi, b[0].lo, b[0].hi], [2000, 2010, 2005, 2012]); // batas OB asli utuh
      expect(o[0].t, b[0].t.isAfter(a[0].t) ? b[0].t : a[0].t);
    });
  });

  group('pemetaan timestamp', () {
    test('mobIndexAt: tepat, di antara, sebelum, sesudah', () {
      final d = m5(30);
      expect(mobIndexAt(d, d[7].t), 7);
      expect(mobIndexAt(d, d[7].t.add(const Duration(minutes: 3))), 7);
      expect(mobIndexAt(d, d[0].t.subtract(const Duration(minutes: 1))), -1);
      expect(mobIndexAt(d, d.last.t.add(const Duration(hours: 9))), 29);
    });
    test('OB M15 dipetakan ke candle yang memuat waktunya pada chart M5 maupun chart M15 (bukan indeks sumber)', () {
      final c5 = m5(90);
      final c15 = [for (var i = 0; i < 30; i++) Candle(t0.add(Duration(minutes: 15 * i)), 1, 1, 1, 1, 0)];
      final zt = t0.add(const Duration(minutes: 15 * 12)); // open candle M15 ke-12
      final i5 = mobIndexAt(c5, zt), i15 = mobIndexAt(c15, zt);
      expect(i5, 36);
      expect(i15, 12);
      expect(c5[i5].t, zt);
      expect(c15[i15].t, zt);
      // chart H1 yang lebih kasar: candle H1 yang memuat waktu itu
      final h1 = [for (var i = 0; i < 8; i++) Candle(t0.add(Duration(hours: i)), 1, 1, 1, 1, 0)];
      expect(mobIndexAt(h1, zt), 3);
    });
    testWidgets('sisi kiri zona tepat di tepi candle pembentuk, mengikuti zoom dan pan', (t) async {
      await t.runAsync(() async {
        final chart = m5(60);
        final zone = MobZone('15m', chart[20].t, 100.0, 110.0, true, ZStatus.fresh);
        final ov = multiObOverlay(chart: chart, z1: [zone], z2: const [], overlaps: const [], tf1: '15m', tf2: '5m');
        double Function(int) xf(int st, double cw) => (i) => (i - st + 0.5) * cw;
        double yf(double p) => 300 - (p - 90) * 10; // 110 -> 100, 100 -> 200
        for (final c in [(0, 4.0), (10, 8.0), (15, 20.0)]) {
          final st = c.$1, cw = c.$2;
          final r = await paintOv(ov, x: xf(st, cw), y: yf, st: st, end: st + (400 ~/ cw));
          final left = ((20 - st + 0.5) * cw - cw / 2).round();
          expect(pix(r, left + 2, 150)[3], greaterThan(0), reason: 'di dalam zona (cw=$cw)');
          expect(pix(r, left - 3, 150)[3], 0, reason: 'sebelum tepi kiri (cw=$cw)');
          expect(pix(r, 395, 150)[3], greaterThan(0), reason: 'memanjang ke kanan');
        }
        // zoom vertikal: batas atas/bawah mengikuti y()
        final r2 = await paintOv(ov, x: xf(0, 8), y: (p) => 300 - (p - 90) * 5, st: 0, end: 50);
        expect(pix(r2, 390, 150)[3], 0, reason: 'di atas 110 pada skala baru (zona y=200..250)');
        expect(pix(r2, 390, 225)[3], greaterThan(0));
        expect(pix(r2, 390, 280)[3], 0);
      });
    });
  });

  group('visual', () {
    testWidgets('ON menggambar dua OB (teal/biru) + irisan kuning; di luar zona kosong', (t) async {
      await t.runAsync(() async {
        final chart = m5(60);
        final a = MobZone('15m', chart[5].t, 100.0, 110.0, true, ZStatus.fresh); // teal
        final b = MobZone('5m', chart[5].t, 106.0, 118.0, true, ZStatus.fresh); // biru; irisan 106-110
        final ov = multiObOverlay(chart: chart, z1: [a], z2: [b], overlaps: mobOverlaps([a], [b]), tf1: '15m', tf2: '5m');
        final r = await paintOv(ov, x: (i) => (i + 0.5) * 6, y: (p) => 300 - (p - 90) * 10, end: 60);
        // y: 118 -> 120, 110 -> 200, 106 -> 240, 100 -> 300... (y=300 - (p-90)*10)
        final ytealOnly = 300 - (103 - 90) * 10; // 170? (harga 103) => 170
        final yblueOnly = 300 - (114 - 90) * 10; // harga 114 => 60
        final yover = 300 - (108 - 90) * 10; // harga 108 => 120
        final pt = pix(r, 380, ytealOnly), pb = pix(r, 380, yblueOnly), po = pix(r, 380, yover);
        expect(pt[3], greaterThan(0));
        expect(pt[1], greaterThan(pt[0]), reason: 'teal: G > R');
        expect(pb[3], greaterThan(0));
        expect(pb[2], greaterThan(pb[0]), reason: 'biru: B > R');
        expect(po[3], greaterThan(pt[3]), reason: 'irisan lebih pekat');
        expect(po[0], greaterThan(po[2]), reason: 'kuning: R > B');
        expect(pix(r, 380, 10)[3], 0, reason: 'di luar semua zona');
      });
    });
    test('mobLabelX: label selalu muat di dalam lebar gambar', () {
      expect(mobLabelX(10, 40, 360), 10);
      expect(mobLabelX(350, 40, 360), 317);
      expect(mobLabelX(-5, 40, 360), 0);
      expect(mobLabelX(100, 500, 360), 0, reason: 'label lebih lebar dari area: mulai dari kiri');
      for (var w = 100.0; w < 500; w += 37) {
        for (var x = -20.0; x < 600; x += 13) {
          final l = mobLabelX(x, 60, w);
          expect(l, greaterThanOrEqualTo(0));
          expect(l + 60, lessThanOrEqualTo(w + 0.001), reason: 'x=$x w=$w');
        }
      }
    });
    testWidgets('zona yang mulai dekat tepi kanan: label tetap utuh di dalam area; zona/irisan tidak bergeser', (t) async {
      await t.runAsync(() async {
        final chart = m5(60);
        final a = MobZone('15m', chart[57].t, 100.0, 110.0, true, ZStatus.fresh);
        final b = MobZone('5m', chart[57].t, 104.0, 112.0, true, ZStatus.fresh);
        final ov = multiObOverlay(chart: chart, z1: [a], z2: [b], overlaps: mobOverlaps([a], [b]), tf1: '15m', tf2: '5m');
        double Function(int) xf() => (i) => (i + 0.5) * (400 / 60);
        double yf(double p) => 300 - (p - 90) * 10;
        final r = await paintOv(ov, x: xf(), y: yf, end: 60);
        final zoneLeft = (57 + 0.5) * (400 / 60) - (400 / 60) / 2; // 380
        // y=185: di dalam OB TF1 (100..110 => y 100..200) di luar irisan/label
        expect(pix(r, zoneLeft.round() + 3, 185)[3], greaterThan(0), reason: 'zona mulai di x asli');
        expect(pix(r, zoneLeft.round() - 4, 185)[3], 0, reason: 'zona tidak digeser ke kiri');
        // label OB1 (teks teal, font uji = blok padat) harus bergeser KE KIRI agar muat: ada piksel teal pekat di sebelah kiri tepi zona (x 330..376).
        // Tanpa clamp, label baru mulai di x=383 dan area itu kosong.
        var teal = 0;
        for (var yy = 96; yy < 125; yy++) {
          for (var xx = 330; xx < 377; xx++) {
            final p = pix(r, xx, yy);
            if (p[3] > 200 && p[1] > 150 && p[0] < 90) teal++;
          }
        }
        expect(teal, greaterThan(100), reason: 'label ter-clamp ke dalam area (tidak terpotong di tepi kanan)');
      });
    });
    testWidgets('tanpa irisan: tidak ada warna kuning', (t) async {
      await t.runAsync(() async {
        final chart = m5(60);
        final a = MobZone('15m', chart[5].t, 100.0, 104.0, true, ZStatus.fresh);
        final b = MobZone('5m', chart[5].t, 106.0, 118.0, true, ZStatus.fresh);
        final ov = multiObOverlay(chart: chart, z1: [a], z2: [b], overlaps: mobOverlaps([a], [b]), tf1: '15m', tf2: '5m');
        final r = await paintOv(ov, x: (i) => (i + 0.5) * 6, y: (p) => 300 - (p - 90) * 10, end: 60);
        for (var yy = 0; yy < 300; yy += 3) {
          final p = pix(r, 380, yy);
          if (p[3] > 0) expect(p[0] > p[2], isFalse, reason: 'y=\$yy: tidak boleh kuning');
        }
      });
    });
    testWidgets('OB yang dimulai setelah area terlihat tidak digambar; OB lebih tua dari data mulai dari tepi kiri', (t) async {
      await t.runAsync(() async {
        final chart = m5(60);
        final lateZ = MobZone('15m', chart[55].t, 100.0, 110.0, true, ZStatus.fresh);
        final old = MobZone('15m', chart[0].t.subtract(const Duration(days: 3)), 100.0, 110.0, true, ZStatus.fresh);
        double yf(double p) => 300 - (p - 90) * 10;
        final r1 = await paintOv(multiObOverlay(chart: chart, z1: [lateZ], z2: const [], overlaps: const [], tf1: '15m', tf2: '5m'), x: (i) => (i + 0.5) * 6, y: yf, end: 40);
        expect(pix(r1, 390, 150)[3], 0);
        final r2 = await paintOv(multiObOverlay(chart: chart, z1: [old], z2: const [], overlaps: const [], tf1: '15m', tf2: '5m'), x: (i) => (i + 0.5) * 6, y: yf, end: 60);
        expect(pix(r2, 1, 150)[3], greaterThan(0));
      });
    });
  });

  group('integrasi chart (tidak mengubah chart)', () {
    test('OFF: mobStack(null, x) mengembalikan x APA ADANYA; ON digambar di bawah overlay lain', () {
      final log = <String>[];
      void other(Canvas c, Size s, double Function(int) x, double Function(double) y, int a, int b) => log.add('tl');
      void mob(Canvas c, Size s, double Function(int) x, double Function(double) y, int a, int b) => log.add('mob');
      expect(identical(mobStack(null, other), other), isTrue);
      expect(identical(mobStack(mob, null), mob), isTrue);
      expect(mobStack(null, null), isNull);
      mobStack(mob, other)!(Canvas(ui.PictureRecorder()), const Size(1, 1), (i) => 0, (p) => 0, 0, 1);
      expect(log, ['mob', 'tl']);
      expect(identical(composeOverlays(null, other), other), isTrue);
    });
    testWidgets('rentang harga, skala, dan level chart identik dengan/tanpa Multi OB (crosshair/skala harga tidak terpengaruh)', (t) async {
      await t.runAsync(() async {
        final d = m5(200);
        final ind = Indicators(d);
        Future<PriceView> run(PriceOverlay? ov) async {
          final v = PriceView();
          final p = PricePainter(d: d, ind: ind, count: 120, offset: 0, oSMC: false, overlay: ov, view: v, crossPrice: 100.0, cross: 150);
          final rec = ui.PictureRecorder();
          p.paint(Canvas(rec), const Size(400, 300));
          await rec.endRecording().toImage(400, 300);
          return v;
        }

        final zone = MobZone('15m', d[100].t, 99.0, 101.0, true, ZStatus.fresh);
        final off = await run(null);
        final on = await run(multiObOverlay(chart: d, z1: [zone], z2: [zone], overlaps: mobOverlaps([zone], [zone]), tf1: '15m', tf2: '5m'));
        expect([on.mn, on.mx, on.h, on.levels.length], [off.mn, off.mx, off.h, off.levels.length]);
        expect(off.ok, isTrue);
      });
    });
  });

  group('MobFeed', () {
    test('satu fetch per TF; tidak fetch ulang selama belum ada candle baru; refresh saat candle baru selesai', () async {
      final d = m5(200, start: DateTime.utc(2026, 2, 28, 18));
      var now = d.last.t.add(const Duration(minutes: 2)); // candle terakhir masih berjalan
      final calls = <String>[];
      final f = MobFeed((c, tf) async {
        calls.add('$c:$tf');
        return d.where((e) => !e.t.isAfter(now)).toList();
      }, now: () => now);
      expect(await f.sync('XAUUSD', ['15m', '5m', '5m']), isTrue);
      expect(calls, ['XAUUSD:15m', 'XAUUSD:5m']);
      expect(await f.sync('XAUUSD', ['15m', '5m']), isFalse);
      now = now.add(const Duration(seconds: 90));
      await f.sync('XAUUSD', ['15m', '5m']);
      expect(calls.length, 2, reason: 'candle belum selesai: tidak ada fetch berulang');
      now = d.last.t.add(const Duration(minutes: 6)); // candle M5 selesai, candle M15 belum
      await f.sync('XAUUSD', ['15m', '5m']);
      expect(calls, ['XAUUSD:15m', 'XAUUSD:5m', 'XAUUSD:5m']);
      expect(f.source('5m'), isNotNull);
    });
    test('ganti simbol membuang data lama; hasil fetch terlambat simbol lama diabaikan', () async {
      var now = DateTime.utc(2026, 3, 1, 12);
      final d = m5(200, start: DateTime.utc(2026, 2, 28, 18));
      final gate = Completer<void>();
      final f = MobFeed((c, tf) async {
        if (c == 'A' && tf == '15m') await gate.future;
        return d;
      }, now: () => now);
      await f.sync('A', ['5m']);
      expect(f.source('5m'), isNotNull);
      final slow = f.sync('A', ['15m']);
      await f.sync('B', ['5m']); // ganti simbol saat A/15m masih menunggu
      expect(f.code, 'B');
      expect(f.source('15m'), isNull, reason: 'tidak ada data simbol lama');
      gate.complete();
      await slow;
      expect(f.source('15m'), isNull, reason: 'hasil terlambat simbol A dibuang');
      expect(f.code, 'B');
      expect(f.source('5m'), isNotNull);
    });
    test('fetch simbol lama yang terlambat tidak membuka fetch ganda untuk simbol baru (penanda sibuk per simbol+TF)', () async {
      final d = m5(200, start: DateTime.utc(2026, 2, 28, 18));
      var now = d.last.t.add(const Duration(minutes: 2));
      final gA = Completer<void>(), gB = Completer<void>();
      final calls = <String>[];
      final f = MobFeed((c, tf) async {
        calls.add('$c:$tf');
        await (c == 'A' ? gA.future : gB.future);
        return d;
      }, now: () => now);
      final a = f.sync('A', ['15m']);
      final b = f.sync('B', ['15m']); // ganti simbol; fetch B berjalan
      gA.complete();
      await a; // fetch A selesai (dibuang) saat fetch B masih berjalan
      final b2 = f.sync('B', ['15m']); // panggilan lagi saat B belum selesai: tidak boleh fetch ganda
      gB.complete();
      await Future.wait([b, b2]);
      expect(calls, ['A:15m', 'B:15m']);
      expect(f.code, 'B');
      expect(f.source('15m'), isNotNull);
    });
    test('gagal fetch tanpa data: error tercatat per TF, tidak ada zona, dan tercatat hilang setelah berhasil; ganti simbol membersihkan error', () async {
      final d = m5(200, start: DateTime.utc(2026, 2, 28, 18));
      var now = d.last.t.add(const Duration(minutes: 2));
      var fail = true;
      final f = MobFeed((c, tf) async {
        if (fail) throw Exception('rate limit');
        return d;
      }, now: () => now);
      await f.sync('A', ['15m']);
      expect(f.source('15m'), isNull);
      expect(f.error('15m'), contains('rate limit'));
      expect(await f.sync('A', ['15m']), isFalse, reason: 'jeda coba ulang 60 dtk');
      now = now.add(const Duration(seconds: 61));
      fail = false;
      expect(await f.sync('A', ['15m']), isTrue);
      expect(f.error('15m'), isNull);
      expect(f.source('15m'), isNotNull);
      fail = true;
      f.reset('B');
      await f.sync('B', ['15m']);
      expect(f.error('15m'), contains('rate limit'));
      f.reset('C');
      expect(f.error('15m'), isNull);
    });
    test('candle berjalan tidak ikut analisis (closed-only); harga live dari candle berjalan; indeks zona selalu dalam candle close', () async {
      // data berakhir pada candle M5 yang MASIH berjalan menurut jam sistem
      final nowT = DateTime.now().toUtc();
      final open = DateTime.utc(nowT.year, nowT.month, nowT.day, nowT.hour, nowT.minute - nowT.minute % 5);
      final base = load('XAUUSD_M5');
      final seg = base.sublist(base.length - 400);
      final shift = open.difference(seg.last.t);
      final raw = [for (final c in seg) Candle(c.t.add(shift), c.o, c.h, c.l, c.c, c.v)];
      final f = MobFeed((c, tf) async => raw);
      await f.sync('XAUUSD', ['5m']);
      final s = f.source('5m')!;
      expect(s.raw.length, 400);
      expect(s.closed.length, 399, reason: 'candle yang belum close dibuang');
      expect(s.closed.last.t, raw[398].t);
      for (final z in s.zones) {
        expect(z.t.isAfter(s.closed.last.t), isFalse, reason: 'zona hanya berasal dari candle close');
      }
      expect(fp(s.smc), fp(analyzeSmc(raw.sublist(0, 399), idx: false, live: raw.last.c)));
    });
    test('gagal fetch: data valid terakhir dipertahankan dan ditandai tertahan; data kurang tidak dipakai', () async {
      var now = DateTime.utc(2026, 3, 1, 12);
      var fail = false;
      final d = m5(200, start: DateTime.utc(2026, 2, 28, 18));
      final f = MobFeed((c, tf) async {
        if (fail) throw Exception('x');
        return d;
      }, now: () => now);
      await f.sync('A', ['5m']);
      final s = f.source('5m')!;
      expect(s.stale, isFalse);
      fail = true;
      now = now.add(const Duration(hours: 1));
      expect(await f.sync('A', ['5m']), isTrue);
      expect(f.source('5m')!.stale, isTrue);
      expect(identical(f.source('5m'), s), isTrue);
      final g = MobFeed((c, tf) async => m5(10), now: () => now);
      await g.sync('A', ['5m']);
      expect(g.source('5m'), isNull);
    });
  });

  group('mesin existing tidak berubah (data nyata)', () {
    test('zona = hasil analyzeSmc existing apa adanya; fingerprint mesin identik sebelum/sesudah Multi OB', () async {
      final m15 = load('XAUUSD_M15'), m5r = load('XAUUSD_M5');
      final src15 = m15.sublist(m15.length - 3000), src5 = m5r.sublist(m5r.length - 3000);
      final before15 = fp(analyzeSmc(closedOnly(src15, '15m', 'XAUUSD'), idx: false, live: src15.last.c));
      final before5 = fp(analyzeSmc(closedOnly(src5, '5m', 'XAUUSD'), idx: false, live: src5.last.c));
      final f = MobFeed((c, tf) async => tf == '15m' ? src15 : src5);
      await f.sync('XAUUSD', ['15m', '5m']);
      final s15 = f.source('15m')!, s5 = f.source('5m')!;
      // OB persis dari mesin existing (batas harga tidak diubah)
      for (final s in [s15, s5]) {
        final eng = analyzeSmc(s.closed, idx: false, live: s.raw.last.c)!;
        expect(s.zones.length, eng.obs.length);
        for (var i = 0; i < eng.obs.length; i++) {
          expect([s.zones[i].lo, s.zones[i].hi, s.zones[i].bull, s.zones[i].t], [eng.obs[i].lo, eng.obs[i].hi, eng.obs[i].bull, s.closed[eng.obs[i].from].t]);
        }
      }
      // overlap pada data nyata: invarian
      final ov = mobOverlaps(s15.zones, s5.zones);
      for (final o in ov) {
        expect(o.a.bull, o.b.bull);
        expect(o.hi, greaterThan(o.lo));
        expect(o.hi, lessThanOrEqualTo(math.min(o.a.hi, o.b.hi)));
        expect(o.lo, greaterThanOrEqualTo(math.max(o.a.lo, o.b.lo)));
      }
      // sumber candle sesuai TF masing-masing (bukan candle chart aktif)
      expect(s15.closed[1].t.difference(s15.closed[0].t), const Duration(minutes: 15));
      expect(s5.closed[1].t.difference(s5.closed[0].t), const Duration(minutes: 5));
      // menggambar overlay tidak mengubah apa pun pada data/mesin
      final chart = src5.sublist(src5.length - 400);
      final ovFn = multiObOverlay(chart: chart, z1: s15.zones, z2: s5.zones, overlaps: ov, tf1: '15m', tf2: '5m');
      final rec = ui.PictureRecorder();
      ovFn(Canvas(rec), const Size(400, 300), (i) => i * 1.0, (p) => p, 0, 400);
      rec.endRecording();
      expect(fp(analyzeSmc(closedOnly(src15, '15m', 'XAUUSD'), idx: false, live: src15.last.c)), before15);
      expect(fp(analyzeSmc(closedOnly(src5, '5m', 'XAUUSD'), idx: false, live: src5.last.c)), before5);
      // ignore: avoid_print
      print('MOB_REAL OB15=${s15.zones.length} OB5=${s5.zones.length} overlap=${ov.length}');
    });
    test('label TF singkat', () {
      expect([tfLabelShort('5m'), tfLabelShort('15m'), tfLabelShort('60m'), tfLabelShort('4h'), tfLabelShort('1d'), tfLabelShort('1wk')], ['M5', 'M15', 'H1', 'H4', 'D1', 'W1']);
    });
  });
}
