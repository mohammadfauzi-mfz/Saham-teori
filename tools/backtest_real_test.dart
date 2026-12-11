// Backtest HISTORIS NYATA (Deriv) untuk Confluence Engine, mode bayangan (Phase 1.5). Dijalankan HANYA oleh workflow backtest.yml
// (`flutter test tools/backtest_real_test.dart`); tidak masuk APK dan tidak dijalankan oleh `flutter test` biasa (hanya folder test/).
// Tanpa data sintetis: bila unduhan Deriv gagal, seri itu dilaporkan GAGAL dan tidak ada angka yang dikarang.
// Tidak ada optimasi parameter (semua parameter = bawaan Phase 0). Pembagian waktu 60%/40% hanya untuk cek kestabilan, bukan memilih parameter.
// Statistik: observasi dijarangkan (independen) per seri; CI memakai Wilson pada sampel independen dan block bootstrap (blok = pekan UTC) pada semua observasi.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/liqsample.dart' show liqSession;
import 'package:saham_teori/smc.dart';
import 'bt_common.dart';

const _budget = Duration(minutes: 30); // batas waktu total (tidak ada pekerjaan tak terbatas)

class _Ser {
  final String code, iv;
  final int gran, pages, stride;
  final bool agg4h; // H4 emas disusun dari H1 (sama dengan aplikasi: batas MT5, +2 jam)
  const _Ser(this.code, this.iv, this.gran, this.pages, this.stride, {this.agg4h = false});
}

const _series = [
  _Ser('XAUUSD', '5m', 300, 15, 3),
  _Ser('XAUUSD', '15m', 900, 15, 2),
  _Ser('XAUUSD', '60m', 3600, 10, 1),
  _Ser('XAUUSD', '4h', 3600, 12, 1, agg4h: true),
  _Ser('BTCUSD', '5m', 300, 15, 3),
  _Ser('BTCUSD', '15m', 900, 15, 2),
  _Ser('BTCUSD', '60m', 3600, 10, 1),
  _Ser('BTCUSD', '4h', 14400, 8, 1),
];

String _sym(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';

/// Audit agregasi H1 -> H4: bandingkan (a) agregasi UTC dari H1 dan (b) agregasi aplikasi (batas MT5) dengan candle H4 asli Deriv.
Future<String> _auditH4(String code) async {
  final b = StringBuffer('\n### $code\n\n');
  try {
    final h1 = await fetchPages(_sym(code), 3600, 10);
    final h4 = await fetchPages(_sym(code), 14400, 4);
    if (h4.length < 10) {
      b.writeln('- H4 asli Deriv: hanya ${h4.length} candle (tidak cukup untuk dibandingkan).');
      return b.toString();
    }
    // agregasi UTC dari H1
    final bk = <int, List<Candle>>{};
    for (final c in h1) {
      bk.putIfAbsent(c.t.millisecondsSinceEpoch ~/ 1000 ~/ 14400, () => []).add(c);
    }
    var cmp = 0, exact = 0, partial = 0, missing = 0;
    var maxDiff = 0.0, sumDiff = 0.0;
    final nativeByBucket = <int, Candle>{for (final c in h4) c.t.millisecondsSinceEpoch ~/ 1000 ~/ 14400: c};
    final lastNative = h4.last.t.millisecondsSinceEpoch ~/ 1000 ~/ 14400;
    for (final e in nativeByBucket.entries) {
      if (e.key == lastNative) continue; // candle terakhir mungkin belum selesai
      final hs = bk[e.key];
      if (hs == null) {
        missing++;
        continue;
      }
      if (hs.length < 4) partial++;
      final o = hs.first.o, c = hs.last.c;
      final hi = hs.map((x) => x.h).reduce(math.max), lo = hs.map((x) => x.l).reduce(math.min);
      final n = e.value;
      final dif = [(o - n.o).abs(), (hi - n.h).abs(), (lo - n.l).abs(), (c - n.c).abs()].reduce(math.max);
      cmp++;
      if (dif < 1e-9) exact++;
      maxDiff = math.max(maxDiff, dif);
      sumDiff += dif;
    }
    b.writeln('- Candle H4 asli Deriv: ${h4.length} (${h4.first.t.toIso8601String()} .. ${h4.last.t.toIso8601String()}); H1: ${h1.length}.');
    b.writeln('- Agregasi UTC dari H1 vs H4 asli: dibandingkan $cmp, identik OHLC $exact (${cmp == 0 ? '-' : pct(exact / cmp)}), tanpa pasangan H1 $missing, bucket H1 tidak lengkap (<4 candle) $partial. '
        'Selisih maks ${maxDiff.toStringAsFixed(4)}, rata-rata ${cmp == 0 ? '-' : (sumDiff / cmp).toStringAsFixed(5)} (satuan harga).');
    final app = aggregate4h(h1);
    final hist = <int, int>{};
    for (final c in app) {
      hist[c.t.toUtc().hour] = (hist[c.t.toUtc().hour] ?? 0) + 1;
    }
    var aligned = 0;
    for (final c in app) {
      if (nativeByBucket.containsKey(c.t.millisecondsSinceEpoch ~/ 1000 ~/ 14400) && c.t.toUtc().hour % 4 == 0) aligned++;
    }
    final hk = hist.keys.toList()..sort();
    b.writeln('- Agregasi aplikasi `aggregate4h` (offset ${h4ServerOffsetHours}j): jam mulai (UTC) = {${hk.map((k) => '$k:${hist[k]}').join(', ')}}; '
        'selaras dengan batas H4 asli Deriv: $aligned dari ${app.length}. ${aligned < app.length / 2 ? '**Batas candle berbeda dari H4 asli Deriv**: OHLC H4 emas di aplikasi tidak sama dengan H4 Deriv/UTC (sengaja mengikuti MT5).' : ''}');
  } catch (e) {
    b.writeln('- GAGAL audit H4 $code: ${e.runtimeType}: $e');
  }
  return b.toString();
}

void main() {
  test('backtest historis nyata Deriv (bayangan, tanpa data sintetis)', () async {
    final started = DateTime.now();
    final obs = <Obs>[];
    final cover = <String>[];
    final fails = <String>[];
    var truncated = false;
    final nowUtc = DateTime.now().toUtc();

    for (final s in _series) {
      if (DateTime.now().difference(started) > _budget) {
        truncated = true;
        fails.add('${s.code} ${s.iv}: DILEWATI (batas waktu ${_budget.inMinutes} menit tercapai)');
        continue;
      }
      List<Candle> all;
      try {
        var raw = await fetchPages(_sym(s.code), s.gran, s.pages);
        if (s.agg4h) raw = aggregate4h(raw);
        all = raw;
      } catch (e) {
        fails.add('${s.code} ${s.iv}: GAGAL unduh Deriv (${e.runtimeType}: $e)');
        continue;
      }
      if (all.isNotEmpty && all.last.t.add(ivDur(s.iv)).isAfter(nowUtc)) all = all.sublist(0, all.length - 1); // buang candle berjalan
      if (all.length < 400) {
        fails.add('${s.code} ${s.iv}: data terlalu sedikit (${all.length} candle)');
        continue;
      }
      cover.add('| ${s.code} | ${s.iv} | ${all.length} | ${all.first.t.toUtc().toIso8601String()} | ${all.last.t.toUtc().toIso8601String()} | stride ${s.stride} |');

      const warm = 300;
      final split = warm + ((all.length - warm) * 0.6).floor();
      final seen = <String>{};
      for (var t = warm; t < all.length - 1; t += s.stride) {
        if (DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('${s.code} ${s.iv}: dipotong di candle $t/${all.length} (batas waktu)');
          break;
        }
        final w = all.sublist(math.max(0, t - 599), t + 1); // hanya data sampai t: tanpa look-ahead
        final sm = analyzeSmc(w, idx: false);
        if (sm == null) continue;
        final v = shadowAnalyze(w, sm, iv: s.iv);
        final atr = v.vol.atr;
        final ses = liqSession(all[t].t);
        final vol = v.vol.regime.name;
        final oos = t >= split;
        final ts = all[t].t.toUtc().millisecondsSinceEpoch;

        void ev(String type, int dir, String grade, {double lag = 0, int lagBars = 0}) {
          final f = fwd(all, t, dir, atr);
          if (f == null) return;
          obs.add(Obs(type, s.code, s.iv, ses, vol, grade, oos, f.res, f.mfe, f.mae, 0, 0, ts, t, dir, lag: lag, lagBars: lagBars));
        }

        ev('base_up', 1, '-');
        ev('base_dn', -1, '-');

        for (final sg in v.signals) {
          if (!sg.primary) continue; // sinyal yang berbagi konfirmasi dengan sinyal lain tidak dihitung ulang
          final dir = sg.bullReversal ? 1 : -1;
          final grades = <String>['sweep'];
          if (sg.grade == SweepGrade.displacementOnly) grades.add('displacementOnly');
          if (sg.grade == SweepGrade.choch) grades.add('choch');
          if (sg.grade == SweepGrade.mss) grades.addAll(['choch', 'mss']);
          for (final g in grades) {
            if (!seen.add('${sg.id}|$g')) continue;
            final lagBars = w.length - 1 - sg.confirmedIdx;
            final lag = atr > 0 ? dir * (w.last.c - w[sg.confirmedIdx].c) / atr : 0.0;
            ev('sw_$g', dir, g, lag: lag, lagBars: lagBars);
          }
        }
        for (final b in v.map.breakouts) {
          if (!seen.add('bo|${b.id}')) continue;
          ev('breakout', b.high ? 1 : -1, '-');
        }
        for (final c in v.cases) {
          if (c.stage != LiqStage.entrySetup || c.invalidated || c.entry == null || c.sl == null || c.target == null) continue;
          if (!seen.add('en|${c.id}|${c.bull}')) continue;
          final r = trade(all, t, c.bull, c.entry!, c.sl!, c.target!);
          if (r == null) continue;
          obs.add(Obs('entry_setup', s.code, s.iv, ses, vol, c.grade?.name ?? '-', oos, r.res, r.mfe, r.mae, r.r, (c.entry! - c.sl!).abs(), ts, t, c.bull ? 1 : -1));
        }
        final u = sm.setup;
        // identitas setup existing = arah + referensi + batas zona (BUKAN entry/SL yang bergeser tiap candle), agar satu setup dihitung sekali
        if (u != null && seen.add('ex|${u.buy}|${u.ref}|${u.lo}|${u.hi}')) {
          final cmp = compareWithExisting(sm, v);
          final r = trade(all, t, u.buy, u.entry, u.sl, u.tp1);
          if (r != null) {
            obs.add(Obs('ex_${cmp.agreement.name}', s.code, s.iv, ses, vol, '-', oos, r.res, r.mfe, r.mae, r.r, (u.entry - u.sl).abs(), ts, t, u.buy ? 1 : -1,
                sameSt: cmp.sameDir?.index ?? -1, oppSt: cmp.oppositeDir?.index ?? -1));
          }
        }
      }
    }

    // pembanding tanpa kejadian per (seri, arah) -> p0 untuk uji kelebihan; penjarangan independen
    final p0 = <String, double>{};
    {
      final h = <String, int>{}, n = <String, int>{};
      for (final o in obs) {
        if (!o.type.startsWith('base_') || !o.decided) continue;
        final k = '${o.code}|${o.iv}|${o.dir}';
        n[k] = (n[k] ?? 0) + 1;
        if (o.res == 'hit') h[k] = (h[k] ?? 0) + 1;
      }
      for (final k in n.keys) {
        p0[k] = (h[k] ?? 0) / n[k]!;
      }
    }
    for (final o in obs) {
      o.p0 = p0['${o.code}|${o.iv}|${o.dir}'] ?? 0.5;
    }
    markIndependent(obs.where((o) => !o.isTrade).toList(), horizon);
    markIndependent(obs.where((o) => o.isTrade).toList(), fillWait + tradeMax);

    // ---------- laporan ----------
    final b = StringBuffer();
    b.writeln('# Backtest bayangan Confluence Engine — data NYATA Deriv (Phase 1.5)');
    b.writeln('\nDibuat: ${nowUtc.toIso8601String()} (UTC). Parameter = bawaan Phase 0, tidak dioptimasi. Horizon kejadian $horizon candle: hit = 1 ATR searah sebelum 1 ATR berlawanan '
        '(candle yang menyentuh keduanya = gagal). Trade: limit di entry, fill ≤$fillWait candle, maks $tradeMax candle, SL=-1R, SL dan TP di candle sama = SL, TP tidak dihitung di candle fill.');
    b.writeln('\n**Independensi:** observasi dijarangkan per (instrumen, TF, jenis): satu yang diambil per ≥$horizon candle (kejadian) / ≥${fillWait + tradeMax} candle (trade); '
        'n_ind = ukuran sampel efektif. CI Wilson dihitung pada sampel independen; "boot" = block bootstrap (blok pekan UTC, 1000 ulangan) pada SEMUA observasi. '
        'Pembanding "excess" = hit − tingkat hit tanpa kejadian untuk (seri, arah) yang sama; CI excess juga block bootstrap.');
    b.writeln('\n**Biaya (ASUMSI, bukan pengukuran):** spread+slippage pulang-pergi per trade dalam harga: '
        '${costScenarios.entries.map((e) => '${e.key} ${e.value.join(' / ')}').join('; ')} (rendah / sedang / tinggi); komisi 0 (CFD Deriv berbasis spread). Biaya dibagi risiko trade (jarak entry–SL) menjadi R.');
    b.writeln('\n## Cakupan data\n\n| instrumen | TF | candle | awal (UTC) | akhir (UTC) | langkah |\n|---|---|---|---|---|---|');
    for (final c in cover) {
      b.writeln(c);
    }
    if (fails.isNotEmpty) {
      b.writeln('\n## Kegagalan / keterbatasan\n');
      for (final f in fails) {
        b.writeln('- $f');
      }
    }
    if (truncated) b.writeln('\n**Analisis dipotong oleh batas waktu: hasil tidak mencakup seluruh data.**');

    b.writeln('\n## Audit agregasi H1 → H4');
    for (final code in ['XAUUSD', 'BTCUSD']) {
      b.write(await _auditH4(code));
    }

    final codes = obs.map((o) => o.code).toSet().toList()..sort();
    if (codes.isEmpty) b.writeln('\n**Tidak ada data nyata yang berhasil diunduh/dianalisis: tidak ada hasil.**');
    const evTypes = ['base_up', 'base_dn', 'sw_sweep', 'sw_choch', 'sw_mss', 'breakout'];
    const trTypes = ['entry_setup', 'ex_aligned', 'ex_weakShadow', 'ex_conflict'];

    b.writeln('\n## Ukuran sampel: semua vs independen (per instrumen, TF, jenis)\n\n| instrumen | TF | jenis | n semua | n_ind | faktor (design effect) |\n|---|---|---|---|---|---|');
    for (final code in codes) {
      for (final iv in ['5m', '15m', '60m', '4h']) {
        for (final ty in [...evTypes.skip(2), ...trTypes]) {
          final xs = obs.where((o) => o.code == code && o.iv == iv && o.type == ty).toList();
          if (xs.isEmpty) continue;
          final ni = xs.where((o) => o.indep).length;
          b.writeln('| $code | $iv | $ty | ${xs.length} | $ni | ${ni == 0 ? '-' : (xs.length / ni).toStringAsFixed(1)} |');
        }
      }
    }

    for (final code in codes) {
      b.writeln('\n## $code — reversal/kelanjutan (sweep: arah berlawanan sweep; breakout: searah penembusan; base: tanpa kejadian)');
      for (final iv in ['5m', '15m', '60m', '4h', 'semua']) {
        b.writeln('\n### TF $iv${iv == 'semua' ? ' (gabungan TF: tumpang tindih antar-TF, hanya informatif)' : ''}\n\n$evHead');
        for (final ty in evTypes) {
          final xs = obs.where((o) => o.code == code && o.type == ty && (iv == 'semua' || o.iv == iv)).toList();
          if (xs.isNotEmpty) b.writeln(evRow(ty, xs));
        }
      }
      b.writeln('\n### Per sesi UTC (sw_sweep / sw_choch / sw_mss, semua TF; n_ind kecil → hati-hati)\n\n$evHead');
      for (final ty in ['sw_sweep', 'sw_choch', 'sw_mss']) {
        for (final ses in ['asia', 'london', 'ny', 'off']) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.ses == ses).toList();
          if (xs.isNotEmpty) b.writeln(evRow('$ty • $ses', xs));
        }
      }
      b.writeln('\n### Per regime volatilitas\n\n$evHead');
      for (final ty in ['sw_sweep', 'sw_mss']) {
        for (final vr in ['low', 'normal', 'high', 'extreme']) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.vol == vr).toList();
          if (xs.isNotEmpty) b.writeln(evRow('$ty • $vr', xs));
        }
      }
      b.writeln('\n### Stabilitas waktu (observasi 60% vs OOS 40%)\n\n$evHead');
      for (final ty in ['sw_sweep', 'sw_mss']) {
        for (final oos in [false, true]) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.oos == oos).toList();
          if (xs.isNotEmpty) b.writeln(evRow('$ty • ${oos ? 'OOS' : 'observasi'}', xs));
        }
      }
      b.writeln('\n### Keterlambatan: gerak (ATR) searah reversal yang sudah terjadi sejak konfirmasi sweep hingga CHoCH/MSS diketahui (independen)\n\n| jenis | n_ind | rata gerak (ATR) | median candle sejak sweep |\n|---|---|---|---|');
      for (final ty in ['sw_choch', 'sw_mss']) {
        final xs = obs.where((o) => o.code == code && o.type == ty && o.indep).toList();
        if (xs.isEmpty) continue;
        final lb = xs.map((o) => o.lagBars).toList()..sort();
        b.writeln('| $ty | ${xs.length} | ${(xs.map((o) => o.lag).reduce((a, c) => a + c) / xs.length).toStringAsFixed(2)} | ${lb[lb.length ~/ 2]} |');
      }

      b.writeln('\n## $code — trade simulasi (bruto vs neto biaya asumsi)');
      for (final iv in ['5m', '15m', '60m', '4h', 'semua']) {
        b.writeln('\n### TF $iv\n\n$trHead');
        for (final ty in trTypes) {
          final xs = obs.where((o) => o.code == code && o.type == ty && (iv == 'semua' || o.iv == iv)).toList();
          if (xs.isNotEmpty) b.writeln(trRow(ty, xs));
        }
      }
      b.writeln('\n### Per sesi (entry_setup dan setup existing, semua TF)\n\n$trHead');
      for (final ty in ['entry_setup', 'ex_aligned', 'ex_weakShadow', 'ex_conflict']) {
        for (final ses in ['asia', 'london', 'ny', 'off']) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.ses == ses).toList();
          if (xs.isNotEmpty) b.writeln(trRow('$ty • $ses', xs));
        }
      }
      b.writeln('\n### Per regime volatilitas\n\n$trHead');
      for (final ty in ['entry_setup', 'ex_aligned', 'ex_weakShadow', 'ex_conflict']) {
        for (final vr in ['low', 'normal', 'high', 'extreme']) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.vol == vr).toList();
          if (xs.isNotEmpty) b.writeln(trRow('$ty • $vr', xs));
        }
      }
    }

    final dir = Directory('backtest_out')..createSync(recursive: true);
    File('backtest_out/report.md').writeAsStringSync(b.toString());
    // ignore: avoid_print
    print('BACKTEST selesai: obs=${obs.length} independen=${obs.where((o) => o.indep).length} gagal=${fails.length} dipotong=$truncated dir=${dir.path}');
    expect(codes.isNotEmpty, true, reason: 'tidak ada data Deriv nyata yang berhasil diproses: ${fails.join('; ')}');
  }, timeout: const Timeout(Duration(minutes: 36)));
}
