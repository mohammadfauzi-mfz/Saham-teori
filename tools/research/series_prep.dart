// H3.3.4: pengambilan tervalidasi + klasifikasi gap sumber + status candle batas. Tanpa event/outcome. Tidak menyimpan candle.
import 'package:saham_teori/data.dart';
import 'deriv_client.dart';
import 'pagination.dart';
import 'gaps.dart';
import 'coverage.dart';
import 'tick_fetch.dart';

class PreparedSeries {
  final List<Candle> candles; // seri kanonik apa adanya (candle parsial tidak diubah/dihapus)
  final Set<int> partialMs; // open (ms) candle PARTIAL_BOUNDARY_CANDLE (memblokir eligibility event)
  final MergeResult merge;
  final GapResolution resolution;
  final List<BoundaryFinding> boundaries;
  final List<String> failures;
  final CoverageReport? coverage;
  const PreparedSeries(this.candles, this.partialMs, this.merge, this.resolution, this.boundaries, this.failures, [this.coverage]);
  bool get ok => failures.isEmpty;
}

Future<PreparedSeries> prepareSeries(String code, String sym, {int step = 900, int maxPages = 16, int? t0Ms, int? eMs}) async {
  final c = DerivClient(pauseMs: 1000);
  await c.open();
  try {
    Future<RawPage> src(Object end) async {
      final j = await c.req({'ticks_history': sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': step});
      final cs = (j['candles'] as List?) ?? const [];
      return RawPage(end, [
        for (final x in cs)
          RawCandle((x['epoch'] as num).toInt(), (x['open'] as num).toDouble(), (x['high'] as num).toDouble(), (x['low'] as num).toDouble(), (x['close'] as num).toDouble())
      ]);
    }

    final m = await fetchValidated(src, step: step, maxPages: maxPages, gapPolicy: gapPolicyFor(code));
    Future<ProbeResult> run(String source, int first, int lastEnd) async {
      try {
        if (source == 'TICK') {
          final j = await c.req({'ticks_history': sym, 'start': first, 'end': lastEnd, 'count': 5000, 'style': 'ticks'});
          final t = (((j['history'] as Map?)?['times'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
          return probeFromEpochs('TICK', t, first, lastEnd);
        }
        final j = await c.req({'ticks_history': sym, 'adjust_start_time': 1, 'start': first, 'end': lastEnd, 'style': 'candles', 'granularity': source == 'M15' ? 900 : 60});
        final e = ((j['candles'] as List?) ?? const []).map((x) => (x['epoch'] as num).toInt()).toList();
        return probeFromEpochs(source, e, first, lastEnd);
      } catch (e) {
        return ProbeResult(source, 0, error: '${classifyRequestError(e)}: $e');
      }
    }

    final res = await resolveGaps(m, (f, l) => probeSequence((s) => run(s, f, l)), step: step);
    final fails = <String>[...effectiveFailures(m, res)];
    // candle batas: tick pada bucket masing-masing; galat/bukti kosong menggagalkan validasi (tidak ditelan)
    final bv = await verifyBoundaries(boundaryTargets(m.report.gaps), (bucket) async {
      final r = await fetchTicksComplete((s, e, n) async {
        final j = await c.req({'ticks_history': sym, 'start': s, 'end': e, 'count': n, 'style': 'ticks'});
        final h = j['history'];
        if (h is! Map || h['times'] is! List || h['prices'] is! List) return null;
        return TickPage([for (final x in (h['times'] as List)) (x as num).toInt()], [for (final x in (h['prices'] as List)) (x as num).toDouble()]);
      }, start: bucket, end: bucket + step - 1);
      if (r.ok) return [for (final k in r.ticks) k.t];
      if (r.empty) return <int>[];
      throw TickFetchFailure(r.status, r.detail ?? '');
    }, step: step, proven: true);
    fails.addAll(bv.failures);
    final findings = bv.findings;
    CoverageReport? cov;
    if (t0Ms != null && eMs != null) {
      cov = checkCoverage(m.candles, termination: m.report.termination, t0Ms: t0Ms, eMs: eMs, step: step, maxPages: maxPages, pagesFetched: m.report.pages);
      fails.addAll(cov.failures);
    }
    final pe = partialEpochs(findings); // hanya PARTIAL_BOUNDARY_CANDLE yang memblokir eligibility; sisanya gagal validasi
    return PreparedSeries(m.candles, {for (final e in pe) e * 1000}, m, res, findings, fails, cov);
  } finally {
    await c.close();
  }
}
