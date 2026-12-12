// H3.3.8 probe tick XAUUSD: 38 gap akhir pekan tersisa (sebelum dan sesudah gap). Aturan dan toleransi 60 detik yang dikunci; tanpa pengecualian.
// Hanya dipicu research/triggers/H3_XAUWEEKEND.trigger. Tanpa event/outcome. Tidak menyimpan data; hanya mencetak timestamp dan status.
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/deriv_fetch.dart';
import 'research/gaps.dart';
import 'research/probe_plan.dart';
import 'research/series_io.dart';

String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');

void main() {
  test('H3.3.8 probe tick XAUUSD 38 gap akhir pekan', () async {
    final frozen = loadCandlesGz('research_data/XAUUSD_15m.csv.gz');
    final plan = planRemainingWeekend([for (final c in frozen) c.t.millisecondsSinceEpoch ~/ 1000]);
    final out = StringBuffer('# H3.3.8 probe tick XAUUSD akhir pekan\n');
    out.writeln('toleransi_detik=$boundaryToleranceSec gap=${plan.length} permintaan=${plan.length * 2}');
    final c = DerivClient(pauseMs: 1500);
    await c.open();
    final tally = <String, int>{};
    final offs = <String, List<int>>{'before': [], 'after': []};
    try {
      for (final t in plan) {
        final v = await verifyBoundaries(t.buckets, (bucket) async {
          final j = await c.req({'ticks_history': derivSymbol('XAUUSD'), 'start': bucket, 'end': bucket + 899, 'count': 5000, 'style': 'ticks'});
          final h = j['history'];
          if (h is! Map || h['times'] is! List) return null;
          return [for (final e in (h['times'] as List)) (e as num).toInt()];
        });
        out.writeln('\n## gap #${t.gapIndex} ${_ts(t.fromEpoch)} -> ${_ts(t.toEpoch)} slot_hilang=${t.missingSlots}');
        for (final f in v.findings) {
          out.writeln('${f.side} bucket=${_ts(f.epoch)} status=${f.status} probe=${f.probe} tick_pertama=${f.firstTick == null ? '-' : _ts(f.firstTick!)} '
              'tick_terakhir=${f.lastTick == null ? '-' : _ts(f.lastTick!)} selisih_detik=${f.offsetSec}${f.detail == null ? '' : ' detail=${f.detail}'}');
          final k = '${f.side}/${f.status}${f.status == probeFailedBoundary ? '/${f.probe}' : ''}';
          tally[k] = (tally[k] ?? 0) + 1;
          if (f.offsetSec != null) offs[f.side]!.add(f.offsetSec!);
        }
      }
    } finally {
      await c.close();
    }
    out.writeln('\n## ringkasan');
    for (final k in tally.keys.toList()..sort()) {
      out.writeln('$k: ${tally[k]}');
    }
    for (final s in offs.keys) {
      final o = [...offs[s]!]..sort();
      if (o.isNotEmpty) out.writeln('selisih_detik $s: min=${o.first} maks=${o.last} nilai_unik=${o.toSet().toList()..sort()}');
    }
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
