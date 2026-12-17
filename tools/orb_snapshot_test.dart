// ORB 4c: mengambil snapshot M5 mentah (semua baris, urutan diterima) dan mencetaknya (gzip+base64) ke log agar bisa dibekukan di repo.
// Riset murni; tidak mengubah baseline 4b.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'orb_inventory_test.dart' show Ws;

Future<List<String>> pull(String sym) async {
  final rows = <String>[];
  Ws? w;
  Object end = 'latest';
  var prev = 1 << 40, rec = 0, cnt = 5000;
  try {
    w = await Ws.open();
    for (var pg = 0; pg < 80; pg++) {
      Map j;
      try {
        j = await w!.req({'ticks_history': sym, 'adjust_start_time': 1, 'count': cnt, 'end': end, 'start': 1, 'style': 'candles', 'granularity': 300}, timeoutS: 60);
      } catch (e) {
        if (rec >= 8) break;
        rec++;
        if ('$e'.contains('timed out') && cnt > 1000) cnt ~/= 2;
        await w!.close();
        await Future<void>.delayed(Duration(seconds: 15 * rec));
        w = await Ws.open();
        pg--;
        continue;
      }
      final cs = (j['candles'] as List?) ?? const [];
      if (cs.isEmpty) break;
      for (final x in cs) {
        rows.add('${x['epoch']},${x['open']},${x['high']},${x['low']},${x['close']}');
      }
      final first = (cs.first['epoch'] as num).toInt();
      if (first >= prev) break;
      prev = first;
      end = first - 1;
      if (cnt < 5000) cnt = cnt * 2 > 5000 ? 5000 : cnt * 2;
      await Future<void>.delayed(const Duration(milliseconds: 2200));
    }
  } finally {
    await w?.close();
  }
  return rows;
}

void main() {
  test('snapshot M5 mentah', () async {
    for (final sym in ['frxXAUUSD', 'cryBTCUSD']) {
      List<String> rows = [];
      for (var at = 0; at < 4; at++) {
        rows = await pull(sym);
        if (rows.length > 60000) break;
        await Future<void>.delayed(const Duration(seconds: 90));
      }
      final b64 = base64.encode(gzip.encode(utf8.encode(rows.join('\n'))));
      stdout.writeln('SNAPBEGIN|$sym|rows=${rows.length}|b64len=${b64.length}');
      for (var i = 0; i < b64.length; i += 3000) {
        stdout.writeln('SNAP|$sym|${b64.substring(i, i + 3000 > b64.length ? b64.length : i + 3000)}');
      }
      stdout.writeln('SNAPEND|$sym');
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
