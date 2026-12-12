// H3.3 uji kelayakan akses + kedalaman + overlap Deriv. Hanya dipicu research/triggers/H3_FEAS.trigger. Tanpa event, tanpa outcome, tanpa simpan candle.
// Mengimpor hanya fetch, QA, dan SHA-256; tidak mengimpor h3_events/h3_outcome/bt_common.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/deriv_fetch.dart';
import 'research/series_io.dart';
import 'research/series_qa.dart';

const _step = 900000, _minOverlap = 1000;
final _t0 = DateTime.utc(2026, 12, 14).millisecondsSinceEpoch;
String _ts(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

void main() {
  test('H3.3 kelayakan data Deriv', () async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final out = StringBuffer('# H3.3 kelayakan data Deriv\nwaktu_cek_utc: ${_ts(nowMs)}\n');
    var allOk = true;
    for (final code in ['XAUUSD', 'BTCUSD']) {
      List<Candle> raw;
      try {
        raw = await fetchCandlePages(derivSymbol(code), 900, 15);
      } catch (e) {
        out.writeln('$code koneksi=GAGAL ($e)');
        allOk = false;
        continue;
      }
      final a = cutSeries(raw, eMs: nowMs + 86400000, nowMs: nowMs, stepMs: _step);
      if (a.isEmpty) {
        out.writeln('$code koneksi=OK candle=0');
        allOk = false;
        continue;
      }
      final q = seriesQuality(a, 900);
      var dup = 0;
      for (var i = 1; i < a.length; i++) {
        if (a[i].t == a[i - 1].t) dup++;
      }
      final first = a.first.t.millisecondsSinceEpoch, last = a.last.t.millisecondsSinceEpoch;
      final frozen = loadCandlesGz('research_data/${code}_15m.csv.gz');
      final ov = compareOverlap(frozen, a);
      final depthMs = last - first;
      out
        ..writeln('$code koneksi=OK candle=${a.length}')
        ..writeln('$code tertua=${_ts(first)} terbaru=${_ts(last)} kedalaman_hari=${(depthMs / 86400000).toStringAsFixed(1)}')
        ..writeln('$code kualitas: urutan_tak_naik=${q.nonMono} duplikat_timestamp=$dup bukan_kelipatan_15m=${q.notMultiple} ohlc_rusak=${q.badOhlc} ok=${q.ok && dup == 0}')
        ..writeln('$code overlap_candle=${ov.overlap} beda_ohlc=${ov.mismatches} beku_hilang_di_baru=${ov.onlyFrozenInRange} ambang=$_minOverlap lulus=${ov.feasible(_minOverlap)}')
        ..writeln('$code mencakup_T0_warmup600=${coversT0(a, _t0, _step)}')
        ..writeln('$code sha256_csv_data_uji=${sha256Hex(candlesToCsv(a).codeUnits)}');
      // Proyeksi (asumsi kedalaman tetap = rentang waktu saat ini): awal riwayat saat E, dan irisan dengan data beku.
      for (final w in [24, 28, 32, 36, 40]) {
        final e = _t0 + w * 7 * 86400000;
        final start = e - depthMs;
        final needStart = _t0 - 600 * _step;
        final fOv = frozen.where((c) => c.t.millisecondsSinceEpoch >= start).length;
        out.writeln('$code proyeksi_minggu_$w awal_riwayat=${_ts(start)} mencakup_T0_warmup=${start <= needStart} perkiraan_overlap_beku=$fOv');
      }
      if (!(q.ok && dup == 0) || !ov.feasible(_minOverlap)) allOk = false;
    }
    out.writeln('KESIMPULAN: ${allOk ? 'GO' : 'NO-GO'}');
    // ignore: avoid_print
    print('=====REPORT-BEGIN=====\n$out=====REPORT-END=====');
    expect(allOk, isTrue, reason: 'NO-GO');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
