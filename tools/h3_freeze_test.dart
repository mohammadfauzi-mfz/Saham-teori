// H3 PENGAMBILAN FINAL + FREEZE. Dijalankan hanya lewat workflow h3_freeze.yml yang dipicu research/triggers/H3_FREEZE.trigger setelah persetujuan
// eksplisit pengguna. Tidak mengimpor bt_common.dart atau simulator outcome. Menulis ke folder BARU research_data_h3/ (tidak menimpa research_data/).
// Semua pemeriksaan dilakukan sebelum menulis apa pun; bila ada kegagalan -> NO-GO dan tidak ada berkas ditulis.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_fetch.dart';
import 'research/series_io.dart';
import 'research/series_qa.dart';
import 'research/pagination.dart';
import 'research/series_prep.dart';
import 'research/gaps.dart';
import 'research/h3_events.dart';
import 'research/eligibility_report.dart';

final _t0Ms = DateTime.utc(2026, 12, 14).millisecondsSinceEpoch;
const _checkpointWeeks = [24, 28, 32, 36, 40];
const _stepMs = 900000, _minOverlap = 1000;
const _scripts = [
  'research/H3_PREREG.md',
  'tools/research/deriv_fetch.dart',
  'tools/research/series_io.dart',
  'tools/research/series_qa.dart',
  'tools/research/h3_events.dart',
  'tools/research/h3_count_report.dart',
  'tools/research/h3_outcome.dart',
  'tools/research/pagination.dart',
  'tools/research/gaps.dart',
  'tools/research/series_prep.dart',
  'tools/research/coverage.dart',
  'tools/research/eligibility_report.dart',
  'tools/research/deriv_client.dart',
  'tools/h3_count_test.dart',
  'tools/h3_freeze_test.dart',
  'tools/h3_outcome_test.dart',
];

void main() {
  test('H3 final: ambil, verifikasi overlap, bekukan', () async {
    final eStr = Platform.environment['H3_E_UTC'] ?? '';
    final e = DateTime.tryParse(eStr);
    if (e == null || !e.isUtc) fail('H3_E_UTC wajib berformat UTC (diterima: "$eStr")');
    final eMs = e.millisecondsSinceEpoch;
    final week = (eMs - _t0Ms) / 86400000 / 7;
    if (week != week.roundToDouble() || !_checkpointWeeks.contains(week.round())) fail('E bukan titik yang diizinkan (minggu ${_checkpointWeeks.join('/')} sejak T0)');
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (eMs > nowMs) fail('E berada di masa depan');
    if (Directory('research_data_h3').existsSync()) fail('research_data_h3/ sudah ada; tidak boleh menimpa');
    final files = <String, List<int>>{};
    final meta = <String, Object>{'e_utc': e.toIso8601String(), 't0_utc': '2026-12-14T00:00:00.000Z', 'week_from_t0': week.round(), 'frozen_at_utc': DateTime.now().toUtc().toIso8601String()};
    final series = <Object>[];
    final events = StringBuffer('$h3EventsCsvHeader\n');
    final elig = <InstrElig>[];
    final problems = <String>[];
    for (final code in ['XAUUSD', 'BTCUSD']) {
      final ps = await prepareSeries(code, derivSymbol(code), t0Ms: _t0Ms, eMs: eMs);
      final rp = ps.merge.report;
      if (!ps.ok) problems.add('$code: validasi pagination/gap/candle batas gagal: ${ps.failures.take(10).join('; ')}');
      final a = cutSeries(ps.candles, eMs: eMs, nowMs: nowMs, stepMs: _stepMs);
      final q = seriesQuality(a, 900);
      if (!q.ok) problems.add('$code: kualitas data gagal (urutan tak naik ${q.nonMono}, OHLC rusak ${q.badOhlc})');
      if (!coversT0(a, _t0Ms, _stepMs)) problems.add('$code: riwayat tidak mencakup T0 + warm-up 600 candle');
      final frozen = loadCandlesGz('research_data/${code}_15m.csv.gz');
      final ov = compareOverlapValidated(frozen, a);
      if (!ov.feasible(_minOverlap)) problems.add('$code: candle valid yang cocok ${ov.matched} < $_minOverlap');
      series.add({
        'code': code,
        'candles': a.length,
        'first_epoch': a.isEmpty ? null : a.first.t.millisecondsSinceEpoch ~/ 1000,
        'last_epoch': a.isEmpty ? null : a.last.t.millisecondsSinceEpoch ~/ 1000,
        'pagination': rp.summary(),
        'pagination_dikecualikan': [for (final x in rp.excluded) x.toString()],
        'pagination_beda_tepi': [for (final x in rp.edgeDiffs) '${x.epoch} tepi=${x.edge.show()} dipilih=${x.chosen.show()}'],
        'gap_klasifikasi': [for (final v in ps.resolution.verdicts) v.show()],
        'candle_batas': [for (final f in ps.boundaries) f.show()],
        'candle_parsial_ms': ps.partialMs.toList()..sort(),
        'toleransi_batas_detik': boundaryToleranceSec,
        'cakupan': ps.coverage?.show() ?? 'tidak_diperiksa',
        'pagination_gap': [for (final g in rp.gaps) '${g.fromEpoch}->${g.toEpoch} slot=${g.slots} alasan=${g.reason ?? 'BELUM_TERJELASKAN'}'],
        'overlap': ov.summary(),
        'overlap_dikecualikan': [for (final e in ov.excluded.entries) '${e.key} ${e.value}'],
        'overlap_tidak_cocok': ov.mismatched,
        'overlap_hilang_di_baru': ov.missingInFresh,
        'quality_not_multiple_of_step': q.notMultiple,
      });
      if (problems.isNotEmpty) continue;
      files['${code}_15m.csv.gz'] = gzipText(candlesToCsv(a));
      final inv = buildSample(code, a, t0Ms: _t0Ms, partialMs: ps.partialMs);
      final ref = buildSample(code, a, t0Ms: _t0Ms); // inventaris baru tanpa aturan boundary (referensi kehilangan sampel)
      elig.add(buildInstrElig(code, a, inv, ref, ps.boundaries));
      final csv = eventsCsv(a, inv).split('\n');
      for (final l in csv.skip(1)) {
        if (l.trim().isNotEmpty) events.writeln(l);
      }
    }
    meta['series'] = series;
    if (problems.isNotEmpty) fail('NO-GO: ${problems.join('; ')} | meta=$meta');
    files['events_h3.csv'] = utf8.encode(events.toString());
    final eligText = renderEligibilityReport(elig, eUtc: e.toIso8601String(), weekFromT0: week.round());
    if (!isEligibilityReportAllowed(eligText)) fail('laporan eligibility melanggar daftar putih');
    files['eligibility_report.md'] = utf8.encode(eligText);
    // ignore: avoid_print
    print(eligText);
    final sc = <String, String>{};
    for (final p in _scripts) {
      final f = File(p);
      if (f.existsSync()) sc[p] = sha256Hex(f.readAsBytesSync());
    }
    meta['script_sha256'] = sc;
    final manifest = writeFrozen('research_data_h3', files, meta);
    // ignore: avoid_print
    print('beku: ${manifest['files']}');
  }, timeout: const Timeout(Duration(minutes: 60)));
}
