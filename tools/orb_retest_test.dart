// ORB Tahap 4a — RETEST TERBATAS: tick historis (start/end eksplisit, validasi jendela) dan spread API per instrumen.
// Satu koneksi WebSocket BARU per instrumen & per bagian; TANPA paging M1 sebelumnya. Tidak mengulang inventaris M5.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'orb_inventory_test.dart' show Ws, utc, kV, kT, kN, kA, xau, btc;
import 'bt_common.dart' show wsUrl;

Future<void> tickTest(String sym, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n### Tick historis $sym (koneksi baru; start & end eksplisit; semua timestamp wajib ∈ [start,end])');
  Ws? w;
  var fails = 0;
  final res = <String, dynamic>{};
  try {
    final t0 = DateTime.now();
    w = await Ws.open();
    sb.writeln('- Koneksi dibuka dalam ${DateTime.now().difference(t0).inMilliseconds} ms');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    for (final d in [1, 3, 7, 14, 30, 90, 180, 365]) {
      // jendela 10 menit pada hari kerja terdekat (hindari akhir pekan XAU) pukul 10:00 UTC
      var base = DateTime.fromMillisecondsSinceEpoch((now - d * 86400) * 1000, isUtc: true);
      base = DateTime.utc(base.year, base.month, base.day, 10, 0, 0);
      if (sym == xau) {
        while (base.weekday > 5) {
          base = base.subtract(const Duration(days: 1));
        }
      }
      final start = base.millisecondsSinceEpoch ~/ 1000, end = start + 600;
      final sw = Stopwatch()..start();
      try {
        final j = await w.req({'ticks_history': sym, 'start': start, 'end': end, 'count': 20, 'style': 'ticks'}, timeoutS: 30);
        final ts = (((j['history'] as Map?)?['times']) as List? ?? const []).map((x) => (x as num).toInt()).toList();
        if (ts.isEmpty) {
          sb.writeln('- ±$d hari lalu, jendela ${utc(start)}…${utc(end)}: KOSONG (${sw.elapsedMilliseconds} ms) $kN');
          res['d$d'] = 'kosong';
        } else {
          final out = ts.where((t) => t < start || t > end).length;
          if (out > 0) {
            sb.writeln('- ±$d hari lalu: GAGAL — $out dari ${ts.length} tick di LUAR jendela (${utc(ts.first)}…${utc(ts.last)}); sesuai aturan = pengujian gagal, tick terbaru/bukan historis (${sw.elapsedMilliseconds} ms) $kN');
            res['d$d'] = 'gagal_luar_jendela';
          } else {
            sb.writeln('- ±$d hari lalu: BERHASIL — ${ts.length} tick, semua ∈ jendela ${utc(start)}…${utc(end)} (pertama ${utc(ts.first)}, terakhir ${utc(ts.last)}; ${sw.elapsedMilliseconds} ms) $kV');
            res['d$d'] = 'ok:${ts.length}';
          }
        }
        fails = 0;
      } catch (e) {
        fails++;
        sb.writeln('- ±$d hari lalu: ERROR "$e" setelah ${sw.elapsedMilliseconds} ms $kN');
        res['d$d'] = 'error';
        if (fails >= 2) {
          sb.writeln('- Dihentikan setelah 2 error beruntun (batas percobaan; tidak diulang tanpa batas) → sisa kedalaman $kN');
          break;
        }
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  } catch (e) {
    sb.writeln('- Koneksi gagal: "$e" $kN');
  } finally {
    await w?.close();
  }
  js['tick_$sym'] = res;
}

Future<void> spreadTest(String sym, StringBuffer sb, Map<String, dynamic> js, {int secs = 90}) async {
  sb.writeln('\n### Spread API $sym (koneksi baru; langganan tick $secs dtk)');
  Ws? w;
  try {
    w = await Ws.open();
    final t0 = DateTime.now().toUtc();
    final sw = Stopwatch()..start();
    try {
      await w.req({'ticks': sym, 'subscribe': 1}, timeoutS: 30);
    } catch (e) {
      sb.writeln('- subscribe ERROR "$e" setelah ${sw.elapsedMilliseconds} ms $kN');
      return;
    }
    await Future<void>.delayed(Duration(seconds: secs));
    final dur = sw.elapsed.inSeconds;
    try {
      await w.req({'forget_all': 'ticks'}, timeoutS: 10);
    } catch (_) {}
    final tk = [for (final t in w.ticks) if ('${t['symbol']}' == sym) t];
    final sp = <double>[];
    for (final t in tk) {
      final a = t['ask'], b = t['bid'];
      if (a is num && b is num) sp.add((a - b).toDouble());
    }
    final conn = w.ws.closeCode == null ? 'terbuka sampai akhir' : 'terputus (kode ${w.ws.closeCode})';
    if (tk.isEmpty || sp.isEmpty) {
      sb.writeln('- ${tk.length} tick, ${sp.length} dengan ask/bid; durasi ${dur}s; koneksi $conn $kN');
      return;
    }
    final ep = tk.map((t) => (t['epoch'] as num).toInt()).toList();
    sp.sort();
    double q(double p) => sp[math.min(sp.length - 1, (p * (sp.length - 1)).round())];
    sb.writeln('- sampel ${sp.length}; durasi ${dur}s; mulai ${t0.toIso8601String()}; tick ${utc(ep.first)}…${utc(ep.last)}; koneksi $conn');
    sb.writeln('- spread (ask−bid): min ${sp.first.toStringAsFixed(4)}, median ${q(.5).toStringAsFixed(4)}, p95 ${q(.95).toStringAsFixed(4)}, maks ${sp.last.toStringAsFixed(4)} $kT (satu cuplikan di jam ${t0.hour} UTC; BUKAN spread MT5 — INDIKATIF)');
    js['spread_$sym'] = {'n': sp.length, 'median': q(.5), 'p95': q(.95), 'max': sp.last, 'sec': dur};
  } catch (e) {
    sb.writeln('- ERROR "$e" $kN');
  } finally {
    await w?.close();
  }
}

void main() {
  test('ORB 4a retest: tick historis + spread', () async {
    final sb = StringBuffer();
    final js = <String, dynamic>{};
    sb.writeln('# ORB Tahap 4a — Retest terbatas');
    sb.writeln('Dibuat: ${DateTime.now().toUtc().toIso8601String()} UTC. Endpoint: $wsUrl');
    sb.writeln('Aturan: bila respons historis berisi tick di luar jendela, uji dianggap GAGAL. Tidak ada pengulangan tanpa batas.');
    for (final s in [xau, btc]) {
      await tickTest(s, sb, js);
    }
    for (final s in [xau, btc]) {
      await spreadTest(s, sb, js);
    }
    sb.writeln('\nSemua hasil API di atas belum divalidasi terhadap MT5 ⇒ INDIKATIF $kA.');
    Directory('backtest_out').createSync(recursive: true);
    File('backtest_out/orb_4a_retest.md').writeAsStringSync(sb.toString());
    stdout.writeln(sb.toString());
  }, timeout: const Timeout(Duration(minutes: 20)));
}
