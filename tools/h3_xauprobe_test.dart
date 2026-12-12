// H3.3.7 probe tick XAUUSD terbatas pada candle batas gap historis (rencana deterministik: tools/research/probe_plan.dart).
// Hanya dipicu research/triggers/H3_XAUPROBE.trigger. Tanpa event/outcome. Tidak menyimpan data; hanya mencetak timestamp dan status.
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/deriv_fetch.dart';
import 'research/gaps.dart';
import 'research/probe_plan.dart';
import 'research/series_io.dart';

String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');

void main() {
  test('H3.3.7 probe tick XAUUSD terbatas', () async {
    final frozen = loadCandlesGz('research_data/XAUUSD_15m.csv.gz');
    final plan = planXauProbe([for (final c in frozen) c.t.millisecondsSinceEpoch ~/ 1000]);
    final out = StringBuffer('# H3.3.7 probe tick XAUUSD\n');
    out.writeln('toleransi_detik=$boundaryToleranceSec gap_dipilih=${plan.length} permintaan=${plan.length * 2}');
    final c = DerivClient(pauseMs: 1500);
    await c.open();
    final tally = <String, Map<String, int>>{};
    try {
      for (final t in plan) {
        out.writeln('\n## ${t.category} #${t.gapIndex} gap ${_ts(t.fromEpoch)} -> ${_ts(t.toEpoch)} slot_hilang=${t.missingSlots}');
        final v = await verifyBoundaries(t.buckets, (bucket) async {
          final j = await c.req({'ticks_history': derivSymbol('XAUUSD'), 'start': bucket, 'end': bucket + 899, 'count': 5000, 'style': 'ticks'});
          final h = j['history'];
          if (h is! Map || h['times'] is! List) return null;
          return [for (final e in (h['times'] as List)) (e as num).toInt()];
        });
        for (final f in v.findings) {
          out.writeln('${f.side} bucket=${_ts(f.epoch)} status=${f.status} probe=${f.probe} tick_pertama=${f.firstTick == null ? '-' : _ts(f.firstTick!)} '
              'tick_terakhir=${f.lastTick == null ? '-' : _ts(f.lastTick!)} selisih_detik=${f.offsetSec}${f.detail == null ? '' : ' detail=${f.detail}'}');
          final m = tally.putIfAbsent('${t.category}/${f.side}', () => {});
          m[f.status] = (m[f.status] ?? 0) + 1;
        }
      }
    } finally {
      await c.close();
    }
    out.writeln('\n## ringkasan');
    for (final k in tally.keys.toList()..sort()) {
      out.writeln('$k: ${tally[k]}');
    }
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
