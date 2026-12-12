// H3.3.4 pemeriksaan tick terbatas: dua candle BTCUSD setelah gap (2026-02-28 07:45 UTC dan 2026-08-07 21:45 UTC) + candle kontrol berikutnya.
// Hanya dipicu research/triggers/H3_TICK.trigger. Tanpa event/outcome. Tidak menyimpan data.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/gaps.dart';
import 'research/series_io.dart';

const _sym = 'cryBTCUSD';
String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');
int _e(int y, int mo, int d, int h, int mi) => DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch ~/ 1000;

void main() {
  test('H3.3.4 tick candle BTCUSD setelah gap', () async {
    final out = StringBuffer('# H3.3.4 pemeriksaan tick BTCUSD\n');
    final c = DerivClient(pauseMs: 2000);
    await c.open();
    for (final b in [_e(2026, 2, 28, 7, 45), _e(2026, 8, 7, 21, 45)]) {
      out.writeln('\n## bucket ${_ts(b)}');
      // candle M15 sekitar bucket (konteks)
      final cj = await c.req({'ticks_history': _sym, 'adjust_start_time': 1, 'start': b - 1800, 'end': b + 1800, 'style': 'candles', 'granularity': 900});
      final cs = ((cj['candles'] as List?) ?? const []).cast<Map>();
      Map? target, control;
      for (final x in cs) {
        final e = (x['epoch'] as num).toInt();
        out.writeln('M15 ${_ts(e)} o=${x['open']} h=${x['high']} l=${x['low']} c=${x['close']}');
        if (e == b) target = x;
        if (e == b + 900) control = x;
      }
      // tick pada bucket target dan bucket kontrol berikutnya
      for (final spec in [
        ['target', b, target],
        ['kontrol_berikutnya', b + 900, control]
      ]) {
        final bs = spec[1] as int, cand = spec[2] as Map?;
        final tj = await c.req({'ticks_history': _sym, 'start': bs, 'end': bs + 899, 'count': 5000, 'style': 'ticks'});
        final h = (tj['history'] as Map?) ?? const {};
        final times = ((h['times'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
        final prices = ((h['prices'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList();
        out.writeln('--- ${spec[0]} bucket ${_ts(bs)}: n_tick=${times.length}${times.length >= 5000 ? ' (BATAS 5000: mungkin terpotong)' : ''}');
        if (times.isEmpty) continue;
        final idx = List<int>.generate(times.length, (i) => i)..sort((a, b2) => times[a].compareTo(times[b2]));
        String tk(int i) => '${_ts(times[i])}@${prices[i]}';
        out.writeln('tick_pertama: ${idx.take(3).map(tk).toList()}');
        out.writeln('tick_terakhir: ${idx.reversed.take(3).toList().reversed.map(tk).toList()}');
        final inside = times.every((t) => t >= bs && t < bs + 900);
        out.writeln('semua_tick_dalam_bucket=$inside');
        final f = classifyBoundary(bucketStart: bs, side: 'after', firstTick: times[idx.first], lastTick: times[idx.last]);
        final fb = classifyBoundary(bucketStart: bs, side: 'before', firstTick: times[idx.first], lastTick: times[idx.last]);
        out.writeln('status_sisi_sesudah_gap: ${f.status} (tick_pertama - awal_bucket = ${f.offsetSec} s)');
        out.writeln('status_ekor_bucket: ${fb.status} (akhir_bucket - tick_terakhir = ${fb.offsetSec} s)');
        // jarak antar tick terbesar
        var maxGap = 0;
        for (var i = 1; i < idx.length; i++) {
          final g = times[idx[i]] - times[idx[i - 1]];
          if (g > maxGap) maxGap = g;
        }
        out.writeln('jarak_tick_terbesar_dalam_bucket=${maxGap}s');
        final o = ohlcFromTicks(times, prices)!;
        out.writeln('OHLC_dari_tick: o=${o.o} h=${o.h} l=${o.l} c=${o.c} n=${o.n}');
        if (cand != null) {
          final same = (cand['open'] as num).toDouble() == o.o && (cand['high'] as num).toDouble() == o.h && (cand['low'] as num).toDouble() == o.l && (cand['close'] as num).toDouble() == o.c;
          out.writeln('OHLC_candle_M15: o=${cand['open']} h=${cand['high']} l=${cand['low']} c=${cand['close']}');
          out.writeln('OHLC_tick_sama_dengan_candle=$same');
        } else {
          out.writeln('OHLC_candle_M15: tidak ada pada respons');
        }
      }
    }
    await c.close();
    final text = out.toString();
    out.writeln('\nsha256_laporan=${sha256Hex(utf8.encode(text))}');
    // ignore: avoid_print
    print('=====REPORT-BEGIN=====\n$out=====REPORT-END=====');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
