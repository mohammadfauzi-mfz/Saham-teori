// DIAGNOSTIK Tahap 4 (pemeriksaan visual, ukuran HP). Tidak mengubah kode aplikasi. Mencetak PNG base64 + statistik kepadatan.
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
import 'package:saham_teori/data.dart' show Candle, ivDur;
import 'package:saham_teori/smc.dart' show analyzeSmc;
import 'package:saham_teori/indicators.dart';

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

/// item AMD yang terlihat pada [cnt] candle terakhir (history = termasuk arsip)
int _items(AmdView v, int cnt, bool hist) {
  final lo = v.n - cnt;
  var k = 0;
  for (final r in v.ranges) {
    if (!hist && !r.active) continue;
    final e = r.active ? v.n - 1 : (r.endIdx ?? 0) + v.off;
    if (e >= lo) k++;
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

Future<List<int>> _png(List<Candle> d, PriceOverlay? ov, Size size, int count) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B1220));
  PricePainter(d: d, ind: Indicators(d), count: count, offset: 0, oMA: false, oBB: false, oSR: false, oSMC: false, overlay: ov).paint(c, size);
  final img = await rec.endRecording().toImage(size.width.round() * 3, size.height.round() * 3);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('diagnostik HP', (t) async {
    await t.runAsync(() async {
      for (final p in ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf']) {
        // ignore: avoid_print
        print('FONT $p ada=${File(p).existsSync()}');
      }
      final dj = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      if (dj.existsSync()) {
        final l = FontLoader('Roboto')..addFont(Future.value(ByteData.view(dj.readAsBytesSync().buffer)));
        await l.load();
      }
      // kepadatan + pilih jendela terpadat (arsip ON) dan jendela "terbaik" (aktif)
      var maxH = -1, maxL = -1;
      List<Candle>? dH, dL;
      AmdView? vH, vL;
      String? kH, kL;
      final hist = <int>[], live = <int>[];
      for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
        final all = _load(key);
        for (var e = 1500; e <= all.length; e += 120) {
          final d = all.sublist(0, e);
          final v = buildAmdView(d, _tf(key));
          if (v == null) continue;
          final h = _items(v, 120, true), l = _items(v, 120, false);
          hist.add(h);
          live.add(l);
          if (h > maxH) { maxH = h; dH = d; vH = v; kH = key; }
          if (l > maxL) { maxL = l; dL = d; vL = v; kL = key; }
        }
      }
      hist.sort();
      live.sort();
      int q(List<int> a, double f) => a[((a.length - 1) * f).round()];
      // ignore: avoid_print
      print('KEPADATAN item/120 candle: arsip n=${hist.length} median=${q(hist, .5)} p90=${q(hist, .9)} maks=$maxH | aktif median=${q(live, .5)} p90=${q(live, .9)} maks=$maxL');
      const phone = Size(344, 400);
      final shots = <String, (List<Candle>, AmdView, String, int, bool)>{
        'padat_arsip_120': (dH!, vH!, kH!, 120, true),
        'padat_aktif_120': (dL!, vL!, kL!, 120, false),
        'padat_arsip_60': (dH, vH, kH, 60, true),
      };
      for (final e in shots.entries) {
        final (d, v, k, cnt, h) = e.value;
        final off = await _png(d, null, phone, cnt);
        final on = await _png(d, amdOverlayOf(v, d, _tf(k), history: h), phone, cnt);
        // ignore: avoid_print
        print('SHOTINFO ${e.key} seri=$k item=${_items(v, cnt, h)}');
        for (final z in {'${e.key}_off': off, '${e.key}_on': on}.entries) {
          final b = base64Encode(z.value);
          for (var i = 0; i < b.length; i += 3000) {
            // ignore: avoid_print
            print('PNGB64 ${z.key} ${i ~/ 3000} ${b.substring(i, i + 3000 > b.length ? b.length : i + 3000)}');
          }
        }
      }
    });
  });

  test('konsistensi timestamp objek AMD + SMC halaman vs AMD (struktur)', () {
    var objs = 0, bad = 0, smcWin = 0, smcBad = 0;
    String sig(dynamic sm) =>
        '${[for (final b in sm.allBreaks) '${b.from},${b.to},${b.bull},${b.kind.index},${b.isMss}'].join(';')}|${[for (final e in sm.liqEvents) '${e.eventIdx},${e.confirmedAt},${e.kind.index}'].join(';')}';
    for (final key in ['BTCUSD_M15', 'BTCUSD_M5', 'XAUUSD_M5', 'BTCUSD_H1']) {
      final all = _load(key);
      final tf = _tf(key);
      final dur = ivDur(tf);
      for (var e = 1700; e <= all.length; e += 400) {
        final d = all.sublist(0, e);
        final v = buildAmdView(d, tf);
        if (v == null) continue;
        void chk(int idx, DateTime kt) {
          objs++;
          if (idx + v.off >= d.length || d[idx + v.off].t.add(dur) != kt) bad++;
        }
        for (final r in v.ranges) {
          if (r.startIdx + v.off >= d.length || d[r.startIdx + v.off].t != r.startT) bad++;
          objs++;
          for (final ev in r.events) {
            chk(ev.knownIdx, ev.knownT);
          }
        }
        for (final m in v.man.manips) {
          for (final ev in m.events) {
            chk(ev.knownIdx, ev.knownT);
          }
        }
        for (final b in v.man.breakouts) {
          chk(b.knownIdx, b.knownT);
        }
        for (final c in v.man.confirmations) {
          chk(c.breakIdx, c.knownT);
        }
        for (final x in v.dist.distributions) {
          for (final ev in x.events) {
            chk(ev.knownIdx, ev.knownT);
          }
        }
        // struktur SMC: halaman memakai seluruh candle selesai + idx/live; AMD memakai <=1500 terakhir + opsi default
        final pg = analyzeSmc(d, idx: true, live: d.last.c * 1.002);
        final am = analyzeSmc(d.length > 1500 ? d.sublist(d.length - 1500) : d);
        if (pg != null && am != null) {
          smcWin++;
          // indeks beda bila diiris -> bandingkan pada waktu candle (indeks digeser)
          final off = d.length > 1500 ? d.length - 1500 : 0;
          String sg(dynamic sm, int o) =>
              '${[for (final b in sm.allBreaks) '${b.from + o},${b.to + o},${b.bull},${b.kind.index},${b.isMss}'].join(';')}|${[for (final e in sm.liqEvents) '${e.eventIdx + o},${e.confirmedAt + o},${e.kind.index}'].join(';')}';
          if (sg(pg, 0) != sg(am, off)) smcBad++;
        }
      }
    }
    // ignore: avoid_print
    print('TSCHK objek=$objs salah=$bad | SMCCHK jendela=$smcWin beda_struktur=$smcBad');
    expect(bad, 0);
    sig(0 == 0 ? analyzeSmc(_load('BTCUSD_M15').sublist(0, 1000))! : null);
  });
}
