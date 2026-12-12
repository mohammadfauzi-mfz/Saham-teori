// H3 MONITORING (hanya hitungan). Dijalankan hanya lewat workflow h3_count.yml yang dipicu berkas research/triggers/H3_COUNT.trigger
// setelah persetujuan eksplisit pengguna. Tidak mengimpor bt_common.dart, h3_outcome.dart, atau simulator apa pun. Tidak menyimpan candle.
// Keluaran hanya field yang diizinkan preregistrasi (lihat research/h3_count_report.dart); satu-satunya berkas yang ditulis: h3_count_out/report.md.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_fetch.dart';
import 'research/series_qa.dart';
import 'research/series_prep.dart';
import 'research/h3_events.dart';
import 'research/h3_count_report.dart';

final _t0Ms = DateTime.utc(2026, 12, 14).millisecondsSinceEpoch;
const _checkpointWeeks = [24, 28, 32, 36, 40];
const _stepMs = 900000;

void main() {
  test('H3 monitoring: hitungan sampel pada titik pengecekan', () async {
    final eStr = Platform.environment['H3_E_UTC'] ?? '';
    final e = DateTime.tryParse(eStr);
    if (e == null || !e.isUtc) fail('H3_E_UTC wajib berformat UTC, mis. 2027-05-31T00:00:00Z (diterima: "$eStr")');
    final eMs = e.millisecondsSinceEpoch;
    final days = (eMs - _t0Ms) / 86400000;
    final week = days / 7;
    if (week != week.roundToDouble() || !_checkpointWeeks.contains(week.round())) {
      fail('E bukan titik pengecekan yang diizinkan (minggu ${_checkpointWeeks.join('/')} sejak T0): minggu=$week');
    }
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (eMs > nowMs) fail('E berada di masa depan; belum boleh dihitung');
    final xs = <InstrCounts>[];
    for (final code in ['XAUUSD', 'BTCUSD']) {
      final ps = await prepareSeries(code, derivSymbol(code), t0Ms: _t0Ms, eMs: eMs);
      if (!ps.ok) fail('NO-GO: validasi pagination/gap/candle batas $code gagal: ${ps.failures.take(10).join('; ')} | ${ps.merge.report.summary()}');
      final a = cutSeries(ps.candles, eMs: eMs, nowMs: nowMs, stepMs: _stepMs);
      if (!coversT0(a, _t0Ms, _stepMs)) fail('NO-GO: riwayat $code tidak mencakup T0 beserta warm-up 600 candle (pertama: ${a.isEmpty ? 'kosong' : a.first.t.toIso8601String()})');
      final inv = buildSample(code, a, t0Ms: _t0Ms, partialMs: ps.partialMs);
      xs.add(countSample(code, a, inv));
    }
    final report = renderCountReport(xs, eUtc: e.toIso8601String(), weekFromT0: week.round());
    expect(isReportAllowed(report), isTrue, reason: 'laporan melanggar daftar putih');
    Directory('h3_count_out').createSync(recursive: true);
    File('h3_count_out/report.md').writeAsStringSync(report);
    // ignore: avoid_print
    print(report);
  }, timeout: const Timeout(Duration(minutes: 60)));
}
