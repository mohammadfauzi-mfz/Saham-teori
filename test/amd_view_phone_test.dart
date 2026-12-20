// DIAGNOSTIK Tahap 4 (HP): render dengan font Roboto sebenarnya pada skala layar Android + analisis perbedaan SMC halaman vs AMD.
// Hanya mencetak hasil; tidak mengubah kode aplikasi.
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

int _items(AmdView v, int cnt, bool hist) {
  final lo = v.n - cnt;
  var k = 0;
  for (final r in v.ranges) {
    if (!hist && !r.active) continue;
    if ((r.active ? v.n - 1 : (r.endIdx ?? 0) + v.off) >= lo) k++;
  }
  for (final m in v.man.manips) {
    if (!hist && !v.liveManips.contains(m)) continue;
    if (m.eventIdx + v.off >= lo) k++;
  }
  for (final x in v.dist.distributions) {
    if (!hist && x.status == AmdDistStatus.invalidated) continue;
    if (x.startIdx + v.off >= lo) k++;
  }
  return k;
}

const dpr = 2.75; // kepadatan layar Android umum

Future<List<int>> _png(List<Candle> d, PriceOverlay? ov, Size size, int count, {int? cross}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(dpr);
  c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B1220));
  PricePainter(d: d, ind: Indicators(d), count: count, offset: 0, oMA: false, oBB: false, oSR: false, oSMC: false, overlay: ov, cross: cross).paint(c, size);
  final img = await rec.endRecording().toImage((size.width * dpr).round(), (size.height * dpr).round());
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void _emit(String name, List<int> png) {
  final b = base64Encode(png);
  for (var i = 0; i < b.length; i += 3000) {
    // ignore: avoid_print
    print('PNGB64 $name ${i ~/ 3000} ${b.substring(i, i + 3000 > b.length ? b.length : i + 3000)}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('HP: font Roboto asli, 9 vs 10 dp', (t) async {
    await t.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      final fd = Directory('$root/bin/cache/artifacts/material_fonts');
      final names = fd.existsSync() ? [for (final f in fd.listSync()) f.path.split('/').last] : <String>[];
      // ignore: avoid_print
      print('FONTS $names');
      final rb = FontLoader('RobotoTest');
      for (final n in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
        final f = File('${fd.path}/$n');
        if (f.existsSync()) rb.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
      }
      await rb.load();
      final dj = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      final sym = FontLoader('SymTest')..addFont(Future.value(ByteData.view(dj.readAsBytesSync().buffer)));
      await sym.load();

      var maxH = -1;
      List<Candle>? dH;
      AmdView? vH;
      String? kH;
      for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
        final all = _load(key);
        for (var e = 1500; e <= all.length; e += 120) {
          final d = all.sublist(0, e);
          final v = buildAmdView(d, _tf(key));
          if (v == null) continue;
          final h = _items(v, 120, true);
          if (h > maxH) {
            maxH = h;
            dH = d;
            vH = v;
            kH = key;
          }
        }
      }
      final d = dH!, v = vH!, tf = _tf(kH!);
      // lebar label terpanjang dengan font asli
      for (final fs in [9.0, 10.0]) {
        final ws = <String>[];
        for (final s in ['DIS▼ WKN·M', 'ACC INV·unconfirmed', 'SWP·REJ', 'MAN ✓']) {
          final tp = TextPainter(
              text: TextSpan(text: s, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w600, fontFamily: 'RobotoTest', fontFamilyFallback: const ['SymTest'])),
              textDirection: TextDirection.ltr)
            ..layout();
          ws.add('$s=${tp.width.toStringAsFixed(0)}dp(${(100 * tp.width / 344).toStringAsFixed(0)}%) h=${tp.height.toStringAsFixed(0)}');
        }
        // ignore: avoid_print
        print('LEBAR font=$fs: ${ws.join(' | ')}');
      }
      for (final w in [320.0, 360.0]) {
        final size = Size(w - 16, 400);
        final off = await _png(d, null, size, 120);
        _emit('hp${w.round()}_off', off);
        for (final fs in [9.0, 10.0]) {
          final on = await _png(d, amdOverlayOf(v, d, tf, history: true, fontSize: fs, fontFamily: 'RobotoTest', fontFallback: const ['SymTest']), size, 120);
          _emit('hp${w.round()}_on_f${fs.round()}', on);
        }
      }
      // crosshair aktif: cari jendela dengan kotak Accumulation AKTIF yang terlihat; crosshair di tengah kotak
      AmdView? vA;
      List<Candle>? dA;
      String? kA;
      var best = -1;
      for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
        final all = _load(key);
        for (var e = 1500; e <= all.length; e += 120) {
          final dd = all.sublist(0, e);
          final vv = buildAmdView(dd, _tf(key));
          final r = vv?.acc.active;
          if (vv == null || r == null) continue;
          final w = vv.n - (r.startIdx + vv.off);
          if (w >= 25 && w <= 100 && w > best) {
            best = w;
            vA = vv;
            dA = dd;
            kA = key;
          }
        }
      }
      final size = const Size(344, 400);
      final r = vA!.acc.active!;
      final cr = vA.n - 1 - ((vA.n - 1 - (r.startIdx + vA.off)) / 2).round();
      final offC = await _png(dA!, null, size, 120, cross: cr);
      final onC = await _png(dA, amdOverlayOf(vA, dA, _tf(kA!), history: false, cross: cr, fontFamily: 'RobotoTest', fontFallback: const ['SymTest']), size, 120, cross: cr);
      final onN = await _png(dA, amdOverlayOf(vA, dA, _tf(kA), history: false, fontFamily: 'RobotoTest', fontFallback: const ['SymTest']), size, 120, cross: cr);
      _emit('cross_off', offC);
      _emit('cross_on', onC);
      _emit('cross_on_tanpa_potong', onN);
      // ignore: avoid_print
      print('SHOTINFO seri=$kH item=${_items(v, 120, true)} n=${d.length}');
    });
  });

  test('SMC halaman vs AMD: identifikasi jendela berbeda', () {
    String t(List<Candle> d, int i) => (i >= 0 && i < d.length) ? '${d[i].t.toUtc().toIso8601String()}' : '?$i';
    List<String> brk(dynamic sm, int o) => [for (final b in sm.allBreaks) '${b.from + o},${b.to + o},${b.bull},${b.kind.index},${b.isMss}'];
    List<String> liq(dynamic sm, int o) => [for (final e in sm.liqEvents) '${e.eventIdx + o},${e.confirmedAt + o},${e.kind.index},${e.isSweep}'];
    var win = 0, diff = 0;
    final cause = <String, int>{};
    for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
      final all = _load(key);
      for (var e = 1700; e <= all.length; e += 400) {
        final d = all.sublist(0, e);
        final off = d.length > 1500 ? d.length - 1500 : 0;
        final sl = off == 0 ? d : d.sublist(off);
        final a = analyzeSmc(sl); // AMD: irisan, default
        final b = analyzeSmc(d); // penuh, default
        final c = analyzeSmc(d, idx: true, live: d.last.c * 1.002); // halaman: penuh + idx + live
        final dd = analyzeSmc(sl, idx: true, live: d.last.c * 1.002); // irisan + idx + live
        if (a == null || c == null || b == null || dd == null) continue;
        win++;
        String sg(dynamic sm, int o) => '${brk(sm, o).join(';')}|${liq(sm, o).join(';')}';
        final sa = sg(a, off), sb = sg(b, 0), sc = sg(c, 0), sd = sg(dd, off);
        if (sa == sc) continue;
        diff++;
        final tag = 'irisan-vs-penuh=${sa != sb} idx/live(penuh)=${sb != sc} idx/live(irisan)=${sa != sd}';
        cause[tag] = (cause[tag] ?? 0) + 1;
        final ba = brk(a, off), bc = brk(c, 0), la = liq(a, off), lc = liq(c, 0);
        String first(List<String> x, List<String> y) {
          for (var i = 0; i < math(x.length, y.length); i++) {
            final p = i < x.length ? x[i] : '-', q = i < y.length ? y[i] : '-';
            if (p != q) return 'ke-$i AMD[$p] halaman[$q]';
          }
          return 'sama';
        }
        final lo = d.length - 600;
        // ignore: avoid_print
        print('SMCDIFF $key n=${d.length} windowStart=$lo ($tag) breaks AMD=${ba.length}/halaman=${bc.length} ${first(ba, bc)} | liq AMD=${la.length}/halaman=${lc.length} ${first(la, lc)} | trend AMD=${a.trend} halaman=${c.trend} | waktu(n-1)=${t(d, d.length - 1)}');
      }
    }
    // ignore: avoid_print
    print('SMCDIFF-RINGKAS jendela=$win beda=$diff penyebab=$cause');
  });
}

int math(int a, int b) => a > b ? a : b;
