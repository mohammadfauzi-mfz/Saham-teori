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


// ---- Diagnostik pemetaan rekaman (Phase 1.8.1): hanya mencatat; tidak mengubah rumus/horizon/aturan evaluasi ----
class _Diag {
  final String code, iv;
  final int t;
  final String cat; // dinilai | tidak_ada_skenario_layak | ts_tidak_ditemukan | candle_hilang | masa_depan_kurang | dilewati
  final String why;
  final int avail; // candle tersedia sesudah candle t (-1 bila tidak berlaku)
  final double? px, close; // px di log vs close candle Deriv
  final DateTime? ready; // perkiraan waktu seluruh horizon kejadian tersedia
  _Diag(this.code, this.iv, this.t, this.cat, this.why, {this.avail = -1, this.px, this.close, this.ready});
  double? get dAbs => (px != null && close != null) ? (px! - close!).abs() : null;
  double? get dPct => (dAbs != null && close != null && close! != 0) ? dAbs! / close!.abs() * 100 : null;
}

/// Klasifikasi tepat satu kategori per rekaman. [obsCount] = jumlah observasi yang benar-benar dihasilkan evaluator dari rekaman ini.
_Diag classifyRec(Map<String, dynamic> r, List<Candle> d, Map<int, int> byMs, int gran, int obsCount) {
  final code = '${r['code']}', iv = '${r['iv']}';
  final t = (r['t'] as num).toInt();
  final idx = byMs[t];
  if (idx == null) {
    final gms = gran * 1000;
    if (d.isEmpty) return _Diag(code, iv, t, 'candle_hilang', 'seri Deriv kosong');
    final first = d.first.t.toUtc().millisecondsSinceEpoch, last = d.last.t.toUtc().millisecondsSinceEpoch;
    if (t % gms != 0) return _Diag(code, iv, t, 'ts_tidak_ditemukan', 'waktu tidak sejajar grid $gran dtk');
    if (t < first || t > last) return _Diag(code, iv, t, 'ts_tidak_ditemukan', 'di luar rentang data terunduh');
    return _Diag(code, iv, t, 'candle_hilang', 'sejajar grid & dalam rentang, tetapi candle tidak ada (celah data Deriv)');
  }
  final avail = d.length - 1 - idx;
  final px = (r['px'] as num?)?.toDouble();
  final ready = DateTime.fromMillisecondsSinceEpoch(t + (horizon + 1) * gran * 1000, isUtc: true);
  if (avail < horizon) {
    return _Diag(code, iv, t, 'masa_depan_kurang', 'tersedia $avail < kebutuhan kejadian $horizon', avail: avail, px: px, close: d[idx].c, ready: ready);
  }
  final tradeNote = avail < fillWait + tradeMax ? ' (trade simulasi butuh ${fillWait + tradeMax}, tersedia $avail)' : '';
  if (obsCount > 0) return _Diag(code, iv, t, 'dinilai', '$obsCount observasi$tradeNote', avail: avail, px: px, close: d[idx].c, ready: ready);
  return _Diag(code, iv, t, 'tidak_ada_skenario_layak', 'data cukup, tetapi tidak ada skenario tahap ≥ swept/valid untuk dinilai$tradeNote', avail: avail, px: px, close: d[idx].c, ready: ready);
}

String _diagReport(List<_Diag> ds) {
  final b = StringBuffer('\n## Diagnostik pemetaan rekaman → candle Deriv (Phase 1.8.1)\n\nSetiap rekaman diklasifikasikan tepat satu kali. Kebutuhan: kejadian $horizon candle ke depan; trade simulasi ${fillWait + tradeMax}.\n\n');
  final cats = <String, int>{};
  for (final x in ds) {
    cats[x.cat] = (cats[x.cat] ?? 0) + 1;
  }
  b.writeln('Total rekaman diklasifikasi: ${ds.length}\n');
  b.writeln('| kategori | jumlah |\n|---|---|');
  for (final k in ['dinilai', 'tidak_ada_skenario_layak', 'masa_depan_kurang', 'ts_tidak_ditemukan', 'candle_hilang', 'dilewati']) {
    b.writeln('| $k | ${cats[k] ?? 0} |');
  }
  final matched = ds.where((x) => x.close != null).toList();
  b.writeln('\nTimestamp cocok dengan candle Deriv: ${matched.length} dari ${ds.length}; tidak cocok: ${ds.length - matched.length}.');
  if (matched.isNotEmpty) {
    final ps = matched.map((x) => x.dPct ?? 0).toList()..sort();
    final mean = ps.reduce((a, c) => a + c) / ps.length;
    b.writeln('Selisih px(log) vs close Deriv: rata-rata ${mean.toStringAsFixed(4)}%, maks ${ps.last.toStringAsFixed(4)}%.');
  }
  final ready = ds.where((x) => x.cat == 'masa_depan_kurang' && x.ready != null).map((x) => x.ready!).toList()..sort();
  if (ready.isNotEmpty) b.writeln('Rekaman terakhir baru bisa dinilai kejadiannya sekitar ${ready.last.toIso8601String()} (UTC).');
  b.writeln('\n| # | instrumen | TF | t (UTC) | kategori | tersedia/butuh | px log | close Deriv | |Δ| | Δ% | keterangan |\n|---|---|---|---|---|---|---|---|---|---|---|');
  var n = 0;
  for (final x in ds) {
    n++;
    final tt = DateTime.fromMillisecondsSinceEpoch(x.t, isUtc: true).toIso8601String();
    String f(double? v, int k) => v == null ? '-' : v.toStringAsFixed(k);
    b.writeln('| $n | ${x.code} | ${x.iv} | $tt | ${x.cat} | ${x.avail < 0 ? '-' : '${x.avail}/$horizon'} | ${f(x.px, 3)} | ${f(x.close, 3)} | ${f(x.dAbs, 3)} | ${f(x.dPct, 4)}% | ${x.why} |');
  }
  return b.toString();
}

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
    final diags = <_Diag>[];
    for (final e in series.entries) {
      final parts = e.key.split('|');
      final code = parts[0], iv = parts[1];
      final gran = _grans[iv];
      if (gran == null || (code != 'XAUUSD' && code != 'BTCUSD')) {
        fails.add('${e.key}: dilewati (hanya XAUUSD/BTCUSD M5/M15/H1/H4)');
        for (final r in e.value) {
          diags.add(_Diag('${r['code']}', '${r['iv']}', (r['t'] as num).toInt(), 'dilewati', 'instrumen/TF tidak didukung evaluator'));
        }
        continue;
      }
      List<Candle> d;
      try {
        d = await fetchPages(code == 'BTCUSD' ? 'cry$code' : 'frx$code', gran, 6);
      } catch (x) {
        fails.add('${e.key}: GAGAL unduh (${x.runtimeType})');
        for (final r in e.value) {
          diags.add(_Diag('${r['code']}', '${r['iv']}', (r['t'] as num).toInt(), 'candle_hilang', 'seri Deriv gagal diunduh'));
        }
        continue;
      }
      final byMs = <int, int>{for (var i = 0; i < d.length; i++) d[i].t.toUtc().millisecondsSinceEpoch: i};
      final rs = e.value..sort((a, c) => (a['t'] as num).compareTo(c['t'] as num));
      final seen = <String>{};
      Map<String, dynamic>? prev;
      for (final r in rs) {
        final idx = byMs[(r['t'] as num).toInt()];
        if (idx == null) {
          diags.add(classifyRec(r, d, byMs, gran, 0));
          continue;
        }
        final obsBefore = obs.length;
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
        diags.add(classifyRec(r, d, byMs, gran, obs.length - obsBefore));
        prev = r;
      }
    }
    markIndependent(obs.where((o) => !o.isTrade).toList(), horizon);
    markIndependent(obs.where((o) => o.isTrade).toList(), fillWait + tradeMax);
    b.write(_diagReport(diags));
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

  test('klasifikasi diagnostik: satu kategori per rekaman (candle buatan, hanya untuk uji logika pengelompokan)', () {
    const gran = 300;
    final t0 = DateTime.utc(2026, 1, 5);
    final d = <Candle>[for (var i = 0; i < 60; i++) if (i != 10) Candle(t0.add(Duration(seconds: gran * i)), 100, 101, 99, 100.5, 0)];
    final byMs = {for (var i = 0; i < d.length; i++) d[i].t.millisecondsSinceEpoch: i};
    Map<String, dynamic> rec(int i, {double px = 100.5}) => {'code': 'XAUUSD', 'iv': '5m', 't': t0.add(Duration(seconds: gran * i)).millisecondsSinceEpoch, 'px': px};
    expect(classifyRec(rec(5), d, byMs, gran, 2).cat, 'dinilai');
    expect(classifyRec(rec(5), d, byMs, gran, 0).cat, 'tidak_ada_skenario_layak');
    expect(classifyRec(rec(50), d, byMs, gran, 0).cat, 'masa_depan_kurang');
    expect(classifyRec(rec(10), d, byMs, gran, 0).cat, 'candle_hilang'); // celah di data
    expect(classifyRec(rec(200), d, byMs, gran, 0).cat, 'ts_tidak_ditemukan'); // di luar rentang
    final off = rec(5)..['t'] = (rec(5)['t'] as int) + 7000;
    expect(classifyRec(off, d, byMs, gran, 0).cat, 'ts_tidak_ditemukan'); // tidak sejajar grid
    final x = classifyRec(rec(5, px: 101.0), d, byMs, gran, 1);
    expect(x.dAbs, closeTo(0.5, 1e-9));
    expect(x.dPct, closeTo(0.5 / 100.5 * 100, 1e-9));
  });
}
