// Evaluasi LIVE bayangan: membaca ekspor log dari aplikasi (live/shadow_export.jsonl, diekspor lewat tombol di halaman Sinyal) dan menilai
// pergerakan harga SESUDAH tiap rekaman memakai candle nyata Deriv. Tanpa data sintetis; bila ekspor belum ada/kosong → "belum mencukupi".
// Hanya alat evaluasi (tidak masuk APK). Dijalankan oleh workflow live_eval.yml.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/data.dart';
import 'bt_common.dart';

const _stages = ['identified', 'approaching', 'swept', 'rejected', 'displacement', 'confirmed', 'entrySetup'];
const _grans = {'5m': 300, '15m': 900, '60m': 3600, '1h': 3600, '4h': 14400};

void main() {
  test('evaluasi live bayangan dari ekspor log', () async {
    final f = File('live/shadow_export.jsonl');
    final b = StringBuffer('# Evaluasi LIVE Shadow (data dari perangkat)\n');
    final recs = <Map<String, dynamic>>[];
    if (f.existsSync()) {
      for (final l in const LineSplitter().convert(f.readAsStringSync())) {
        try {
          final j = jsonDecode(l);
          if (j is Map) recs.add(Map<String, dynamic>.from(j));
        } catch (_) {}
      }
    }
    Directory('backtest_out').createSync(recursive: true);
    if (recs.isEmpty) {
      b.writeln('\n**Belum ada data live**: `live/shadow_export.jsonl` tidak ada atau kosong. Jalankan aplikasi (pindai) beberapa hari/minggu, ekspor lewat ikon di halaman Sinyal, lalu taruh berkasnya di folder `live/` repo.');
      File('backtest_out/live_report.md').writeAsStringSync(b.toString());
      return;
    }
    // audit data log
    final keys = <String>{};
    var dupes = 0, badTs = 0;
    for (final r in recs) {
      final k = '${r['code']}|${r['iv']}|${r['t']}';
      if (!keys.add(k)) dupes++;
      final t = r['t'], at = r['at'];
      if (t is! num || at is! num || at < t) badTs++; // waktu catat harus >= waktu candle
    }
    b.writeln('\nRekaman: ${recs.length}; kembaran (code+iv+t): $dupes; timestamp tidak konsisten: $badTs; rentang ${DateTime.fromMillisecondsSinceEpoch((recs.map((r) => r['t'] as num).reduce((a, c) => a < c ? a : c)).toInt(), isUtc: true).toIso8601String()} .. ${DateTime.fromMillisecondsSinceEpoch((recs.map((r) => r['t'] as num).reduce((a, c) => a > c ? a : c)).toInt(), isUtc: true).toIso8601String()}');
    final series = <String, List<Map<String, dynamic>>>{};
    for (final r in recs) {
      series.putIfAbsent('${r['code']}|${r['iv']}', () => []).add(r);
    }
    final obs = <Obs>[];
    final fails = <String>[];
    for (final e in series.entries) {
      final parts = e.key.split('|');
      final code = parts[0], iv = parts[1];
      final gran = _grans[iv];
      if (gran == null || (code != 'XAUUSD' && code != 'BTCUSD')) {
        fails.add('${e.key}: dilewati (hanya XAUUSD/BTCUSD M5/M15/H1/H4)');
        continue;
      }
      List<Candle> d;
      try {
        d = await fetchPages(code == 'BTCUSD' ? 'cry$code' : 'frx$code', gran, 6);
      } catch (x) {
        fails.add('${e.key}: GAGAL unduh (${x.runtimeType})');
        continue;
      }
      final byMs = <int, int>{for (var i = 0; i < d.length; i++) d[i].t.toUtc().millisecondsSinceEpoch: i};
      final rs = e.value..sort((a, c) => (a['t'] as num).compareTo(c['t'] as num));
      final seen = <String>{};
      Map<String, dynamic>? prev;
      for (final r in rs) {
        final idx = byMs[(r['t'] as num).toInt()];
        if (idx == null) continue;
        final atr = ((r['vol'] as Map?)?['a'] as num?)?.toDouble() ?? 0;
        final ses = '${r['ses']}';
        final vol = '${(r['vol'] as Map?)?['r']}';
        final ts = (r['t'] as num).toInt();
        for (final c in (r['cases'] as List? ?? const [])) {
          final st = _stages.indexOf('${c['st']}');
          if (st < 2 || c['inv'] == true) continue; // swept ke atas
          final bull = c['bull'] == true;
          if (!seen.add('${c['id']}|${c['st']}')) continue;
          if (c['st'] == 'entrySetup' && c['en'] != null && c['sl'] != null && c['tg'] != null) {
            final t = trade(d, idx, bull, (c['en'] as num).toDouble(), (c['sl'] as num).toDouble(), (c['tg'] as num).toDouble());
            if (t != null) obs.add(Obs('entry_setup', code, iv, ses, vol, '-', false, t.res, t.mfe, t.mae, t.r, ((c['en'] as num) - (c['sl'] as num)).abs().toDouble(), ts, idx, bull ? 1 : -1));
          }
          final fw = fwd(d, idx, bull ? 1 : -1, atr);
          if (fw != null) obs.add(Obs('st_${c['st']}', code, iv, ses, vol, '-', false, fw.res, fw.mfe, fw.mae, 0, 0, ts, idx, bull ? 1 : -1));
        }
        final ex = r['ex'] as Map?;
        final pex = prev?['ex'] as Map?;
        if (ex != null && (pex == null || pex['buy'] != ex['buy'] || pex['ref'] != ex['ref'])) {
          final t = trade(d, idx, ex['buy'] == true, (ex['entry'] as num).toDouble(), (ex['sl'] as num).toDouble(), (ex['tp1'] as num).toDouble());
          if (t != null) {
            obs.add(Obs('ex_${r['cmp']}', code, iv, ses, vol, '-', false, t.res, t.mfe, t.mae, t.r, ((ex['entry'] as num) - (ex['sl'] as num)).abs().toDouble(), ts, idx, ex['buy'] == true ? 1 : -1));
          }
        }
        prev = r;
      }
    }
    markIndependent(obs.where((o) => !o.isTrade).toList(), horizon);
    markIndependent(obs.where((o) => o.isTrade).toList(), fillWait + tradeMax);
    if (fails.isNotEmpty) {
      b.writeln('\n## Catatan');
      for (final x in fails) {
        b.writeln('- $x');
      }
    }
    final nInd = obs.where((o) => o.indep).length;
    b.writeln('\nObservasi dinilai: ${obs.length} (independen: $nInd). ${nInd < 100 ? '**Data live BELUM MENCUKUPI untuk kesimpulan (n_ind < 100).** Angka di bawah hanya deskriptif.' : ''}');
    b.writeln('\nCatatan: log hanya menyimpan 3 skenario teratas per rekaman dan hanya saat keadaan berubah; pembanding tanpa-kejadian tidak tersedia di jalur live (excess tidak dihitung).');
    for (final code in ['XAUUSD', 'BTCUSD']) {
      b.writeln('\n## $code — kejadian (hit = 1 ATR searah skenario sebelum 1 ATR berlawanan)\n\n$evHead');
      for (final iv in ['5m', '15m', '60m', '4h']) {
        for (final st in _stages.skip(2)) {
          final xs = obs.where((o) => o.code == code && o.iv == iv && o.type == 'st_$st').toList();
          if (xs.isNotEmpty) b.writeln(evRow('$iv • $st', xs));
        }
      }
      b.writeln('\n## $code — trade simulasi\n\n$trHead');
      for (final ty in ['entry_setup', 'ex_aligned', 'ex_weakShadow', 'ex_conflict', 'ex_noExisting']) {
        for (final iv in ['5m', '15m', '60m', '4h']) {
          final xs = obs.where((o) => o.code == code && o.iv == iv && o.type == ty).toList();
          if (xs.isNotEmpty) b.writeln(trRow('$ty • $iv', xs));
        }
      }
      b.writeln('\n### Per sesi\n\n$evHead');
      for (final ses in ['asia', 'london', 'ny', 'off']) {
        final xs = obs.where((o) => o.code == code && o.type.startsWith('st_') && o.ses == ses).toList();
        if (xs.isNotEmpty) b.writeln(evRow('semua tahap • $ses', xs));
      }
      b.writeln('\n### Per regime volatilitas\n\n$evHead');
      for (final vr in ['low', 'normal', 'high', 'extreme']) {
        final xs = obs.where((o) => o.code == code && o.type.startsWith('st_') && o.vol == vr).toList();
        if (xs.isNotEmpty) b.writeln(evRow('semua tahap • $vr', xs));
      }
    }
    File('backtest_out/live_report.md').writeAsStringSync(b.toString());
  }, timeout: const Timeout(Duration(minutes: 20)));
}
