// H3 OUTCOME (konfirmatori). TIDAK dipicu workflow mana pun. Hanya boleh dijalankan setelah persetujuan eksplisit pengguna yang terpisah,
// terhadap data beku research_data_h3/ (diverifikasi SHA-256). Spesifikasi terkunci; tidak ada penyesuaian adaptif.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'research/series_io.dart';
import 'research/h3_events.dart';
import 'research/h3_outcome.dart';

final _t0Ms = DateTime.utc(2026, 12, 14).millisecondsSinceEpoch;

void main() {
  test('H3 outcome konfirmatori', () {
    if ((Platform.environment['H3_OUTCOME_APPROVED'] ?? '') != 'YES-USER-APPROVED') fail('H3_OUTCOME_APPROVED tidak diset: persetujuan eksplisit belum ada');
    const dir = 'research_data_h3';
    if (!File('$dir/manifest.json').existsSync()) fail('NO-GO: $dir/manifest.json tidak ada');
    for (final l in File('$dir/SHA256SUMS').readAsLinesSync()) {
      final parts = l.split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      final got = sha256Hex(File('$dir/${parts[1]}').readAsBytesSync());
      if (got != parts[0]) fail('NO-GO: SHA-256 ${parts[1]} tidak cocok');
    }
    final rows = <TradeRow>[];
    final rowsBack = <TradeRow>[], rows24 = <TradeRow>[];
    final lines = <String>[];
    for (final code in ['XAUUSD', 'BTCUSD']) {
      final a = loadCandlesGz('$dir/${code}_15m.csv.gz');
      final inv = buildSample(code, a, t0Ms: _t0Ms);
      final pool = inv.where((e) => e.inPool).toList();
      List<TradeRow> build(List<H3Event> es, int h) {
        final cost = h3Costs[code]![h3CostIndexPrimary];
        return [for (final e in es) rowFor(a, e, simulateTrade(a, e).net(h, cost))];
      }
      rows.addAll(build(inv.where((e) => e.thin80).toList(), 0));
      rows24.addAll(build(inv.where((e) => e.thin80).toList(), 1));
      rowsBack.addAll(build(thinBackward(pool, h3Gap), 0));
    }
    final res = bootstrapH3(rows);
    lines
      ..add('# H3 hasil konfirmatori (spesifikasi terkunci)')
      ..add('n=${rows.length} kuat=${rows.where((r) => r.strong).length} weak=${rows.where((r) => !r.strong).length}')
      ..add(res.primary.describe())
      ..add(res.adjusted.describe())
      ..add(res.body.describe());
    for (var s = 0; s < 2; s++) {
      final st = rows.where((r) => r.instr == s && r.strong).map((r) => r.y).toList();
      final wk = rows.where((r) => r.instr == s && !r.strong).map((r) => r.y).toList();
      double m(List<double> x) => x.fold<double>(0, (p, e) => p + e) / x.length;
      lines.add('S3 instrumen=${s == 0 ? 'XAUUSD' : 'BTCUSD'} kuat=${st.length} weak=${wk.length} diff=${st.isEmpty || wk.isEmpty ? 'NA' : (m(st) - m(wk)).toStringAsFixed(3)}');
    }
    final w2 = stratumWeights(rows24), wb = stratumWeights(rowsBack);
    lines
      ..add('sensitivitas horizon24 diff=${stratifiedDiff(rows24, w2)}')
      ..add('sensitivitas penjarangan-mundur diff=${stratifiedDiff(rowsBack, wb)}');
    Directory('h3_outcome_out').createSync(recursive: true);
    File('h3_outcome_out/report.md').writeAsStringSync(lines.join('\n'));
    // ignore: avoid_print
    print(lines.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 90)));
}
