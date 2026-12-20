// Tahap 4 (visualisasi AMD). Isolasi: toggle OFF = perilaku lama; AMD tidak menyentuh SMC/sinyal; overlay selaras timestamp/TF;
// INVALIDATED tidak tampil seolah aktif. Render memakai PricePainter ASLI pada data Deriv beku; PNG ditulis ke build/amd_shots/.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_distribution.dart';
import 'package:saham_teori/amd/amd_view.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/smc.dart' show analyzeSmc;

const _dir = 'test/amd_parity_data';

List<Candle> _load(String key) {
  final raw = utf8.decode(gzip.decode(File('$_dir/$key.csv.gz').readAsBytesSync()));
  final d = <Candle>[];
  for (final line in raw.split('\n')) {
    if (line.isEmpty) continue;
    final p = line.split(',');
    d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]),
        double.parse(p[3]), double.parse(p[4]), 0));
  }
  return d;
}

String _tf(String k) => k.endsWith('M5') ? '5m' : (k.endsWith('M15') ? '15m' : (k.endsWith('H1') ? '1h' : '4h'));

class _Pick {
  final String key;
  final List<Candle> d;
  final AmdView v;
  final int score;
  _Pick(this.key, this.d, this.v, this.score);
}

int _score(AmdView v) {
  final recent = v.n - 140;
  var s = 0;
  if (v.acc.active != null) s += 3;
  for (final m in v.liveManips) {
    if (m.eventIdx + v.off >= recent) s += 2;
  }
  for (final x in v.liveDists) {
    if (x.startIdx + v.off >= recent) s += 3;
  }
  return s;
}

Future<Uint8List> _png(List<Candle> d, PriceOverlay? ov, {int count = 140}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  const size = Size(960, 520);
  c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B1220));
  PricePainter(d: d, ind: Indicators(d), count: count, offset: 0, oMA: false, oBB: false, oSR: false, oSMC: false, overlay: ov).paint(c, size);
  final img = await rec.endRecording().toImage(960, 520);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd!.buffer.asUint8List();
}

Future<void> _font() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final f = File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
  if (!f.existsSync()) return;
  final l = FontLoader('Roboto')..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
  await l.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final page = File('lib/analysis_page.dart').readAsStringSync();
  late _Pick pick;

  setUpAll(() {
    _Pick? best;
    for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
      final all = _load(key);
      for (var e = 1500; e <= all.length; e += 120) {
        final d = all.sublist(0, e);
        final v = buildAmdView(d, _tf(key));
        if (v == null) continue;
        final s = _score(v);
        if (best == null || s > best.score) best = _Pick(key, d, v, s);
      }
    }
    pick = best!;
  });

  group('isolasi (toggle OFF = perilaku lama)', () {
    test('1. composeOverlays: salah satu null mengembalikan yang lain APA ADANYA', () {
      void a(Canvas c, Size s, double Function(int) x, double Function(double) y, int st, int en) {}
      expect(identical(composeOverlays(a, null), a), isTrue, reason: 'AMD OFF: overlay Trend Line tidak dibungkus');
      expect(identical(composeOverlays(null, a), a), isTrue);
      expect(composeOverlays(null, null), isNull);
      var n = 0;
      final both = composeOverlays((c, s, x, y, st, en) => n += 1, (c, s, x, y, st, en) => n += 10)!;
      both(Canvas(ui.PictureRecorder()), const Size(10, 10), (i) => 0.0, (v) => 0.0, 0, 1);
      expect(n, 11);
    });

    test('2. halaman: oAmd default false; hook AMD hanya di titik yang diizinkan; baris lama tidak berubah', () {
      expect(page, contains('bool oAmd = false, amdHist = false;'));
      expect(page, contains('if (!oAmd || data.length < 100) return null;'), reason: 'OFF = tidak ada komputasi');
      final lines = page.split('\n');
      final hits = [for (var i = 0; i < lines.length; i++) if (RegExp(r'oAmd|amdHist|_amdView|_amdMemo|_amdKey|amdOverlayOf|AmdPanel|composeOverlays|AmdView|buildAmdView|amd/amd_view').hasMatch(lines[i])) i + 1];
      expect(hits.length, lessThanOrEqualTo(14), reason: 'perubahan halaman kecil dan terisolasi');
      // AMD tidak boleh muncul di jalur sinyal/rekomendasi/notifikasi
      for (final i in hits) {
        final l = lines[i - 1];
        expect(RegExp(r'reco|stop|\bsl\b|\btp\b|notif|evalSmc|decision|score', caseSensitive: false).hasMatch(l), isFalse, reason: 'baris $i: $l');
      }
      expect(page, contains("fc('Confluence (obs.)', oConf, (v) => oConf = v),"), reason: 'chip lama utuh');
      expect(page, contains('overlay: composeOverlays(_tlOverlay(), amdOverlayOf('));
    });

    test('3. modul AMD tidak mengimpor/menulis ke sinyal: amd_view hanya membaca (impor dibatasi)', () {
      final src = File('lib/amd/amd_view.dart').readAsStringSync();
      for (final bad in ['confluence.dart', 'decision.dart', 'risk.dart', 'service.dart', 'zonealert.dart', 'backtest.dart', 'shared_preferences']) {
        expect(src.contains(bad), isFalse, reason: bad);
      }
    });

    test('4. menjalankan AMD tidak mengubah hasil SMC maupun candle (sinyal tak terpengaruh)', () {
      final d = pick.d;
      String sig() {
        final s = analyzeSmc(d)!;
        return '${s.trend}|${s.allBreaks.length}|${s.liqEvents.length}|${[for (final b in s.allBreaks) '${b.from},${b.to},${b.bull},${b.kind.index}'].join(';')}';
      }

      final before = sig();
      final c0 = [for (final c in d) '${c.t.millisecondsSinceEpoch},${c.o},${c.h},${c.l},${c.c}'].join('|');
      buildAmdView(d, _tf(pick.key));
      expect(sig(), before);
      expect([for (final c in d) '${c.t.millisecondsSinceEpoch},${c.o},${c.h},${c.l},${c.c}'].join('|'), c0);
    });
  });

  group('kesesuaian timestamp / TF / aktif vs INVALIDATED', () {
    test('5. overlay hanya dibuat bila TF dan candle terakhir cocok', () {
      expect(amdOverlayOf(pick.v, pick.d, _tf(pick.key)), isNotNull);
      expect(amdOverlayOf(pick.v, pick.d, '1h' == _tf(pick.key) ? '4h' : '1h'), isNull, reason: 'TF berbeda');
      expect(amdOverlayOf(pick.v, pick.d.sublist(0, pick.d.length - 1), _tf(pick.key)), isNull, reason: 'data lebih pendek');
      final shifted = [for (final c in pick.d) Candle(c.t.add(const Duration(minutes: 1)), c.o, c.h, c.l, c.c, 0)];
      expect(amdOverlayOf(pick.v, shifted, _tf(pick.key)), isNull, reason: 'timestamp berbeda');
      expect(amdOverlayOf(null, pick.d, _tf(pick.key)), isNull);
      // candle berjalan (satu candle lebih) tetap boleh: indeks selesai sama
      final more = [...pick.d, Candle(pick.d.last.t.add(const Duration(minutes: 15)), 1, 2, 0.5, 1.5, 0)];
      expect(amdOverlayOf(pick.v, more, _tf(pick.key)), isNotNull);
    });

    test('6. item INVALIDATED / SWEEP_FAILED tidak masuk daftar aktif; hanya muncul di Arsip', () {
      final v = pick.v;
      for (final x in v.liveDists) {
        expect(x.status, isNot(AmdDistStatus.invalidated));
      }
      for (final m in v.liveManips) {
        expect(m.failed, isFalse);
      }
      final act = amdRows(v).where((r) => r.active).toList();
      final all = amdRows(v, history: true);
      expect(all.length, greaterThanOrEqualTo(amdRows(v).length));
      for (final r in all.where((r) => r.text.startsWith('Arsip'))) {
        expect(r.active, isFalse);
      }
      for (final r in act) {
        expect(r.text.contains('INVALIDATED'), isFalse, reason: r.text);
        expect(r.text.contains('SWEEP_FAILED'), isFalse, reason: r.text);
      }
      if (v.acc.active != null) {
        expect(act.any((r) => r.phase == 'ACC'), isTrue);
      }
    });

    test('7. pemindaian 4 seri: invarian tampilan (aktif tak pernah terminal) + AMD tak melempar', () {
      var views = 0, dists = 0, liveD = 0, ended = 0;
      for (final key in ['BTCUSD_M15', 'XAUUSD_M5', 'BTCUSD_H1', 'XAUUSD_H4']) {
        final all = _load(key);
        for (var e = 1500; e <= all.length; e += 600) {
          final v = buildAmdView(all.sublist(0, e), _tf(key));
          if (v == null) continue;
          views++;
          dists += v.dist.distributions.length;
          liveD += v.liveDists.length;
          ended += v.acc.ended.length;
          for (final x in v.liveDists) {
            expect(x.events.last.status, isNot(AmdDistStatus.invalidated));
          }
          for (final r in amdRows(v)) {
            expect(r.text, isNot(contains('INVALIDATED')));
          }
          expect(v.acc.active == null || v.acc.active!.active, isTrue);
        }
      }
      expect(views, greaterThan(0));
      // ignore: avoid_print
      print('views=$views dist=$dists live=$liveD ended=$ended');
    });
  });

  group('render (PricePainter asli, data Deriv beku)', () {
    testWidgets('8. toggle OFF identik dengan baseline; toggle ON hanya menambah gambar AMD', (t) async {
      await t.runAsync(() async {
        await _font();
        final d = pick.d;
        final tf = _tf(pick.key);
        final off1 = await _png(d, null);
        final off2 = await _png(d, composeOverlays(null, amdOverlayOf(null, d, tf)));
        expect(off1, equals(off2), reason: 'OFF: piksel identik dengan perilaku sebelum AMD');
        final on = await _png(d, composeOverlays(null, amdOverlayOf(pick.v, d, tf)));
        final onH = await _png(d, composeOverlays(null, amdOverlayOf(pick.v, d, tf, history: true)));
        expect(on, isNot(equals(off1)), reason: 'ON menambah gambar');
        final dir = Directory('build/amd_shots')..createSync(recursive: true);
        File('${dir.path}/amd_off.png').writeAsBytesSync(off1);
        File('${dir.path}/amd_on.png').writeAsBytesSync(on);
        File('${dir.path}/amd_on_arsip.png').writeAsBytesSync(onH);
        if (Platform.environment['AMD_SHOTS_B64'] == '1') {
          for (final e in {'off': off1, 'on': on, 'arsip': onH}.entries) {
            final b = base64Encode(e.value);
            for (var i = 0; i < b.length; i += 3000) {
              // ignore: avoid_print
              print('PNGB64 ${e.key} ${i ~/ 3000} ${b.substring(i, i + 3000 > b.length ? b.length : i + 3000)}');
            }
          }
        }
        File('${dir.path}/info.txt').writeAsStringSync(
            '${pick.key} n=${pick.d.length} score=${pick.score}\n${[for (final r in amdRows(pick.v, history: true)) '${r.phase} ${r.active ? 'AKTIF' : 'arsip'} ${r.text}'].join('\n')}\n');
      });
    });

    testWidgets('9. performa: overlay 140 candle dalam batas', (t) async {
      final d = pick.d;
      final ov = amdOverlayOf(pick.v, d, _tf(pick.key), history: true)!;
      final sw = Stopwatch()..start();
      await t.runAsync(() async {
        for (var i = 0; i < 20; i++) {
          await _png(d, ov);
        }
      });
      sw.stop();
      // ignore: avoid_print
      print('20 render (painter + AMD, termasuk encode PNG): ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds / 20, lessThan(400));
    });

    testWidgets('10. panel: ringkasan, Arsip, detail ID', (t) async {
      var hist = false;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: StatefulBuilder(
                  builder: (c, set) => SingleChildScrollView(child: AmdPanel(view: pick.v, history: hist, onHistory: (v) => set(() => hist = v)))))));
      expect(find.text('BUKAN SINYAL'), findsOneWidget);
      expect(find.textContaining('Accumulation'), findsWidgets);
      expect(find.textContaining('Manipulation'), findsWidgets);
      expect(find.textContaining('Distribution'), findsWidgets);
      await t.tap(find.text('Detail (ID & waktu)'));
      await t.pumpAndSettle();
      expect(find.textContaining('AMD:'), findsWidgets);
      final n0 = find.textContaining('Arsip:').evaluate().length;
      await t.tap(find.text('Arsip'));
      await t.pumpAndSettle();
      expect(find.textContaining('Arsip:').evaluate().length, greaterThanOrEqualTo(n0));
    });
  });

  group('perbaikan visual terbatas', () {
    testWidgets('11. isi kotak tidak menimpa crosshair (V5)', (t) async {
      await t.runAsync(() async {
        Future<ui.Image> r(double? cx, double? cy) async {
          final rec = ui.PictureRecorder();
          final c = Canvas(rec);
          c.drawRect(const Rect.fromLTWH(0, 0, 40, 40), Paint()..color = const Color(0xFF0B1220));
          amdFillExcept(c, const Rect.fromLTWH(2, 2, 36, 36), Paint()..color = kAmdAcc.withOpacity(0.5), cx: cx, cy: cy);
          return rec.endRecording().toImage(40, 40);
        }

        Future<int> px(ui.Image im, int x, int y) async {
          final b = (await im.toByteData())!;
          final o = (y * 40 + x) * 4;
          return (b.getUint8(o) << 16) | (b.getUint8(o + 1) << 8) | b.getUint8(o + 2);
        }

        final a = await r(20, 20), n = await r(null, null);
        const bg = 0x0B1220;
        expect(await px(a, 20, 10), bg, reason: 'kolom crosshair tidak tertint');
        expect(await px(a, 10, 20), bg, reason: 'baris crosshair tidak tertint');
        expect(await px(a, 10, 10), isNot(bg), reason: 'bagian lain tetap tertint');
        expect(await px(n, 20, 10), isNot(bg), reason: 'tanpa crosshair: isi penuh');
      });
    });

    testWidgets('12. panel: legenda singkatan + waktu lokal, tanpa UTC (V2, B3)', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AmdPanel(view: pick.v, history: true, onHistory: (_) {})))));
      for (final k in ['DEV=Developing', 'CNF=Confirmed', 'WKN=Weakening', 'INV=Invalidated', 'M=asal manipulation', 'B=asal breakout']) {
        expect(find.textContaining(k), findsOneWidget, reason: k);
      }
      await t.tap(find.text('Detail (ID & waktu)'));
      await t.pumpAndSettle();
      expect(find.textContaining('Waktu lokal'), findsOneWidget);
      expect(find.textContaining('UTC'), findsNothing);
    });

    test('13. waktu Detail = waktu lokal dari timestamp asli; ID tidak berubah (B3)', () {
      final a = pick.v.acc.active;
      if (a == null) return;
      final rows = amdRows(pick.v);
      final acc = rows.firstWhere((r) => r.phase == 'ACC' && r.active);
      final lt = a.events.first.knownT.toLocal();
      String z(int v) => v.toString().padLeft(2, '0');
      expect(acc.detail[0], a.id);
      expect(acc.detail[1], 'terdeteksi ${lt.year}-${z(lt.month)}-${z(lt.day)} ${z(lt.hour)}:${z(lt.minute)}');
      expect(a.id.startsWith('AMD:ACC:'), isTrue);
    });
  });

  group('isolasi kegagalan AMD (tidak boleh merambat ke sinyal/halaman)', () {
    test('14. buildAmdView tidak melempar pada data rusak/kosong/NaN', () {
      expect(buildAmdView(const [], '15m'), isNull);
      final base = pick.d.sublist(pick.d.length - 400);
      final bad = [
        for (var i = 0; i < base.length; i++)
          i % 7 == 0 ? Candle(base[i].t, double.nan, double.nan, double.nan, double.nan, 0) : base[i]
      ];
      expect(() => buildAmdView(bad, _tf(pick.key)), returnsNormally);
      expect(() => buildAmdView(base, 'tf-ngawur'), returnsNormally);
      final dup = [...base, ...base]; // timestamp tidak monoton
      expect(() => buildAmdView(dup, _tf(pick.key)), returnsNormally);
    });

    test('15. overlay yang melempar saat menggambar tidak merambat', () {
      final ov = amdOverlayOf(pick.v, pick.d, _tf(pick.key), history: true)!;
      double bad(int i) => throw StateError('x() rusak');
      expect(() => ov(Canvas(ui.PictureRecorder()), const Size(100, 100), bad, (v) => throw StateError('y()'), 0, 50), returnsNormally);
    });
  });
}
