// H3.3.4: pengambilan tervalidasi + klasifikasi gap sumber + status candle batas. Tanpa event/outcome. Tidak menyimpan candle.
import 'package:saham_teori/data.dart';
import 'deriv_client.dart';
import 'pagination.dart';
import 'gaps.dart';

class PreparedSeries {
  final List<Candle> candles; // seri kanonik apa adanya (candle parsial tidak diubah/dihapus)
  final Set<int> partialMs; // open candle parsial (ms)
  final MergeResult merge;
  final GapResolution resolution;
  final List<BoundaryFinding> boundaries;
  final List<String> failures;
  const PreparedSeries(this.candles, this.partialMs, this.merge, this.resolution, this.boundaries, this.failures);
  bool get ok => failures.isEmpty;
}

Future<PreparedSeries> prepareSeries(String code, String sym, {int step = 900, int maxPages = 16}) async {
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
        return ProbeResult(source, 0, error: '$e');
      }
    }

    final res = await resolveGaps(m, (f, l) => probeSequence((s) => run(s, f, l)), step: step);
    final fails = <String>[...effectiveFailures(m, res)];
    // candle batas: tick pada bucket masing-masing
    final findings = <BoundaryFinding>[];
    for (final t in boundaryTargets(m.report.gaps)) {
      final bucket = t.key;
      int? first, last;
      try {
        final j = await c.req({'ticks_history': sym, 'start': bucket, 'end': bucket + step - 1, 'count': 5000, 'style': 'ticks'});
        final ts = (((j['history'] as Map?)?['times'] as List?) ?? const []).map((e) => (e as num).toInt()).where((e) => e >= bucket && e < bucket + step).toList()..sort();
        if (ts.isNotEmpty && ts.length < 5000) {
          first = ts.first;
          last = ts.last;
        }
      } catch (_) {}
      findings.add(classifyBoundary(bucketStart: bucket, side: t.value, firstTick: first, lastTick: last, step: step));
    }
    for (final f in findings.where((f) => f.status == unverifiedBoundary)) {
      fails.add('candle_batas_tidak_terverifikasi epoch=${f.epoch} sisi=${f.side}');
    }
    final pe = partialEpochs(findings);
    return PreparedSeries(m.candles, {for (final e in pe) e * 1000}, m, res, findings, fails);
  } finally {
    await c.close();
  }
}
