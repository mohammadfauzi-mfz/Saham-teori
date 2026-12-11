// Phase 1.6: riset konfirmasi entry LEBIH AWAL setelah liquidity sweep (data nyata Deriv, XAUUSD/BTCUSD, M5/M15/H1/H4).
// Murni riset: hanya MEMBACA keluaran analyzeSmc/shadowAnalyze; tidak mengubah mesin produksi. Dijalankan oleh workflow early_entry.yml.
// Semua definisi hipotesis dan parameter di bawah ditetapkan SEBELUM melihat hasil dan tidak disetel ulang.
//
// Model trade seragam untuk semua hipotesis (supaya sebanding dan keterlambatan terhukum otomatis):
//   entry = penutupan candle pemicu (kecuali E: tepi OB), SL = ekstrem sweep ∓ 0,1 ATR (risiko minimum 0,5 ATR), TP = 2R, batas 60 candle,
//   candle yang menyentuh SL dan TP = SL. Hit kejadian = 1 ATR searah sebelum 1 ATR berlawanan dalam 24 candle dari candle pemicu.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/liqsample.dart' show liqSession;
import 'package:saham_teori/smc.dart';
import 'bt_common.dart';

const _hyps = ['S', 'CH', 'MSS', 'A', 'B', 'C', 'D', 'E', 'F'];
const _names = {
  'S': 'Sweep saja (pembanding)',
  'CH': 'Sweep + CHoCH (pembanding)',
  'MSS': 'Sweep + MSS (pembanding)',
  'A': 'A: Sweep + Rejection',
  'B': 'B: Sweep + Displacement',
  'C': 'C: Sweep + Micro Structure Shift',
  'D': 'D: Sweep + IFVG',
  'E': 'E: Sweep + OB Retest',
  'F': 'F: Sweep + Konfirmasi MTF',
};
const _window = 10; // pemicu hanya sah sampai 10 candle sesudah konfirmasi sweep (sama dengan jendela mesin)
const _htfOf = {'5m': '60m', '15m': '4h', '60m': '4h'}; // ditetapkan sebelum pengujian
const _ivs = ['5m', '15m', '60m', '4h'];
const _gran = {'5m': 300, '15m': 900, '60m': 3600, '4h': 14400};
const _pages = {'5m': 15, '15m': 15, '60m': 10, '4h': 12};
const _budget = Duration(minutes: 40);

String _sym(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';

class _Htf {
  final List<Candle> d;
  final Duration dur;
  final _cache = <int, int>{};
  _Htf(this.d, this.dur);

  /// Tren (1/-1/0) mesin SMC pada candle HTF yang sudah SELESAI sebelum [closeMs].
  int trendAt(int closeMs) {
    var lo = 0, hi = d.length - 1, k = -1;
    while (lo <= hi) {
      final m = (lo + hi) >> 1;
      if (d[m].t.millisecondsSinceEpoch + dur.inMilliseconds <= closeMs) {
        k = m;
        lo = m + 1;
      } else {
        hi = m - 1;
      }
    }
    if (k < 100) return 0;
    return _cache.putIfAbsent(k, () {
      final sm = analyzeSmc(d.sublist(math.max(0, k - 599), k + 1), idx: false);
      return sm?.trend ?? 0;
    });
  }
}

({String res, double r, double mfe, double mae, double risk})? _sim(List<Candle> d, int t, bool buy, double entry, double ext, double atr, {bool sameCandle = false}) {
  var risk = (entry - (buy ? ext - 0.1 * atr : ext + 0.1 * atr)).abs();
  if (buy ? entry <= ext : entry >= ext) return null; // entry sudah melewati ekstrem sweep: skenario tidak valid
  if (risk < 0.5 * atr) risk = 0.5 * atr;
  final sl = buy ? entry - risk : entry + risk;
  final tp = buy ? entry + 2 * risk : entry - 2 * risk;
  if (t + tradeMax > d.length - 1) return null;
  var mfe = 0.0, mae = 0.0;
  for (var i = sameCandle ? t : t + 1; i <= t + tradeMax; i++) {
    final hitSl = buy ? d[i].l <= sl : d[i].h >= sl;
    final hitTp = i > t && (buy ? d[i].h >= tp : d[i].l <= tp);
    final fav = (buy ? d[i].h - entry : entry - d[i].l) / risk;
    final adv = (buy ? entry - d[i].l : d[i].h - entry) / risk;
    if (fav > mfe) mfe = fav;
    if (adv > mae) mae = adv;
    if (hitSl) return (res: 'loss', r: -1.0, mfe: mfe, mae: mae, risk: risk);
    if (hitTp) return (res: 'win', r: 2.0, mfe: mfe, mae: mae, risk: risk);
  }
  final last = d[t + tradeMax].c;
  return (res: 'timeout', r: (buy ? last - entry : entry - last) / risk, mfe: mfe, mae: mae, risk: risk);
}

void main() {
  test('riset entry awal setelah sweep (data nyata, tanpa perubahan mesin)', () async {
    final started = DateTime.now();
    final nowUtc = DateTime.now().toUtc();
    final fails = <String>[];
    final cover = <String>[];
    final data = <String, List<Candle>>{};
    for (final code in ['XAUUSD', 'BTCUSD']) {
      for (final iv in _ivs) {
        try {
          List<Candle> raw;
          if (iv == '4h' && !isCrypto(code)) {
            raw = aggregate4h(await fetchPages(_sym(code), 3600, 12)); // sama dengan aplikasi (batas MT5)
          } else {
            raw = await fetchPages(_sym(code), _gran[iv]!, _pages[iv]!);
          }
          if (raw.isNotEmpty && raw.last.t.add(ivDur(iv)).isAfter(nowUtc)) raw = raw.sublist(0, raw.length - 1);
          if (raw.length < 400) {
            fails.add('$code $iv: data terlalu sedikit (${raw.length})');
            continue;
          }
          data['$code|$iv'] = raw;
          cover.add('| $code | $iv | ${raw.length} | ${raw.first.t.toUtc().toIso8601String()} | ${raw.last.t.toUtc().toIso8601String()} |');
        } catch (e) {
          fails.add('$code $iv: GAGAL unduh Deriv (${e.runtimeType}: $e)');
        }
      }
    }

    final obs = <Obs>[];
    var truncated = false;
    for (final key in data.keys) {
      final parts = key.split('|');
      final code = parts[0], iv = parts[1];
      final all = data[key]!;
      final htfKey = _htfOf[iv] == null ? null : '$code|${_htfOf[iv]}';
      final htf = htfKey != null && data.containsKey(htfKey) ? _Htf(data[htfKey]!, ivDur(_htfOf[iv]!)) : null;
      const warm = 300;
      final split = warm + ((all.length - warm) * 0.6).floor();
      final seen = <String>{};
      for (var t = warm; t < all.length - 1; t++) {
        if (DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('$key: dipotong di candle $t/${all.length} (batas waktu)');
          break;
        }
        final w = all.sublist(math.max(0, t - 599), t + 1);
        final sm = analyzeSmc(w, idx: false);
        if (sm == null) continue;
        final v = shadowAnalyze(w, sm, iv: iv);
        final atr = v.vol.atr;
        if (!(atr > 0)) continue;
        final L = w.length - 1;
        final ses = liqSession(all[t].t);
        final vol = v.vol.regime.name;
        final oos = t >= split;
        final ts = all[t].t.toUtc().millisecondsSinceEpoch;

        void add(String type, String res, double mfe, double mae, double r, double risk, int dir, {double dist = 0, int delay = 0}) {
          obs.add(Obs(type, code, iv, ses, vol, '-', oos, res, mfe, mae, r, risk, ts, t, dir, lag: dist, lagBars: delay));
        }

        final up = fwd(all, t, 1, atr), dn = fwd(all, t, -1, atr);
        if (up != null) add('base_up', up.res, up.mfe, up.mae, 0, 0, 1);
        if (dn != null) add('base_dn', dn.res, dn.mfe, dn.mae, 0, 0, -1);

        final evById = {for (final e in sm.liqEvents) e.id: e};
        for (final sg in v.signals) {
          if (!sg.primary) continue;
          final age = L - sg.confirmedIdx;
          if (age < 0 || age > _window) continue;
          final ev = evById[sg.id];
          if (ev == null) continue;
          final dir = sg.bullReversal ? 1 : -1;
          final bull = dir > 0;
          final e0 = ev.extremeIdx;
          final ext = ev.extreme;

          void fire(String h, double entry, {bool limit = false}) {
            if (!seen.add('${sg.id}|$h')) return;
            final dist = (bull ? entry - ext : ext - entry) / atr;
            final f = fwd(all, t, dir, atr);
            if (f != null) add('ev_$h', f.res, f.mfe, f.mae, 0, 0, dir, dist: dist, delay: age);
            final r = _sim(all, t, bull, entry, ext, atr, sameCandle: limit);
            if (r != null) add('tr_$h', r.res, r.mfe, r.mae, r.r, r.risk, dir, dist: dist, delay: age);
          }

          final c = w[L];
          // S: sweep saja, pada candle konfirmasi
          if (age == 0) fire('S', c.c);
          // CH / MSS: klasifikasi mesin (dikenali pertama kali pada candle ini)
          if (sg.grade == SweepGrade.choch || sg.grade == SweepGrade.mss) fire('CH', c.c);
          if (sg.grade == SweepGrade.mss) fire('MSS', c.c);
          // A: rejection pada candle konfirmasi (wick >= 50% range, atau body searah reversal >= 50% range)
          if (age == 0) {
            final rg = c.h - c.l;
            if (rg > 0) {
              final wick = bull ? math.min(c.o, c.c) - c.l : c.h - math.max(c.o, c.c);
              final body = bull ? c.c - c.o : c.o - c.c;
              if (wick / rg >= 0.5 || body / rg >= 0.5) fire('A', c.c);
            }
          }
          // B: displacement setelah sweep (definisi mesin: candle impuls searah reversal), pada candle displacement
          if (sg.dispIdx != null && sg.dispIdx! <= L) fire('B', c.c);
          // C: micro structure shift: close menembus pivot mikro (k=1) terakhir yang terbentuk SESUDAH ekstrem sweep
          if (age >= 1 && L - 2 > e0) {
            int? pj;
            for (var j = L - 2; j > e0; j--) {
              final isP = bull ? (w[j].h > w[j - 1].h && w[j].h >= w[j + 1].h) : (w[j].l < w[j - 1].l && w[j].l <= w[j + 1].l);
              if (isP) {
                pj = j;
                break;
              }
            }
            if (pj != null && (bull ? c.c > w[pj].h : c.c < w[pj].l)) fire('C', c.c);
          }
          // D: IFVG searah reversal yang terbentuk (break) sesudah ekstrem sweep
          for (final z in sm.fvgs) {
            if (z.kind == 'IFVG' && z.bull == bull && z.brk > e0 && z.brk <= L) {
              fire('D', c.c);
              break;
            }
          }
          // E: OB searah reversal yang terbentuk sesudah ekstrem sweep, lalu diretest (harga menyentuh zona); entry limit di tepi dekat zona
          for (final z in sm.obs) {
            if (z.bull == bull && z.from > e0 && z.brk < L && z.brk > e0 && (bull ? c.l <= z.hi && c.h >= z.lo : c.h >= z.lo && c.l <= z.hi)) {
              final entry = bull ? math.min(z.hi, c.o) : math.max(z.lo, c.o);
              fire('E', entry, limit: true);
              break;
            }
          }
          // F: konfirmasi MTF: tren SMC TF lebih tinggi (candle selesai) searah reversal pada candle konfirmasi
          if (age == 0 && htf != null) {
            final closeMs = all[t].t.millisecondsSinceEpoch + ivDur(iv).inMilliseconds;
            if (htf.trendAt(closeMs) == dir) fire('F', c.c);
          }
        }
        // Mesin existing (referensi, memakai entry/SL/TP1-nya sendiri; identitas setup = arah+ref+batas zona)
        final u = sm.setup;
        if (u != null && seen.add('ex|${u.buy}|${u.ref}|${u.lo}|${u.hi}')) {
          final r = trade(all, t, u.buy, u.entry, u.sl, u.tp1);
          if (r != null) add('tr_EX', r.res, r.mfe, r.mae, r.r, (u.entry - u.sl).abs(), u.buy ? 1 : -1);
        }
      }
    }

    // p0 pembanding; independensi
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
    markIndependent(obs.where((o) => o.isTrade).toList(), tradeMax + 20);

    // ---------------- laporan ----------------
    final b = StringBuffer();
    b.writeln('# Phase 1.6 — Riset entry lebih awal setelah liquidity sweep (data NYATA Deriv, hanya riset)');
    b.writeln('\nDibuat: ${nowUtc.toIso8601String()} (UTC). Mesin produksi tidak diubah. Langkah analisis tiap candle (tanpa stride). Hipotesis diuji TERPISAH (tidak digabung); definisi dan parameter tetap, tidak disetel.');
    b.writeln('\n**Model trade seragam:** entry = penutupan candle pemicu (E: tepi dekat OB, limit), SL = ekstrem sweep ∓0,1 ATR (risiko minimum 0,5 ATR), TP = 2R, maks ${tradeMax} candle, SL dan TP di candle sama = SL. '
        'Pemicu sah ≤$_window candle sesudah konfirmasi sweep. Entry terlambat → risiko (jarak ke ekstrem sweep) lebih besar → R lebih kecil: keterlambatan terhukum otomatis. '
        '**Hit kejadian** = 1 ATR searah sebelum 1 ATR berlawanan dalam $horizon candle dari candle pemicu; **gagal** = kebalikannya (false reversal). '
        'Existing (EX) memakai entry/SL/TP1 mesinnya sendiri: referensi saja, bukan model yang sama.');
    b.writeln('\n**Statistik:** n_ind = sampel independen (dijarangkan: ≥$horizon candle antar kejadian, ≥${tradeMax + 20} candle antar trade, per instrumen/TF/jenis). CI = block bootstrap pekan UTC pada semua observasi. '
        'Biaya = ASUMSI (${costScenarios.entries.map((e) => '${e.key} ${e.value.join('/')}').join('; ')} per trade, rendah/sedang/tinggi); kolom neto memakai SEDANG. '
        'Uji signifikansi: H0 "R neto-sedang ≤ 0", p satu sisi dari block bootstrap, dikoreksi Holm–Bonferroni di seluruh sel (hipotesis × instrumen × TF) per paruh data (60% observasi / 40% out-of-sample).');
    b.writeln('\n## Cakupan data\n\n| instrumen | TF | candle | awal (UTC) | akhir (UTC) |\n|---|---|---|---|---|');
    for (final c in cover) {
      b.writeln(c);
    }
    if (fails.isNotEmpty) {
      b.writeln('\n## Kegagalan / keterbatasan\n');
      for (final f in fails) {
        b.writeln('- $f');
      }
    }
    if (truncated) b.writeln('\n**Analisis dipotong oleh batas waktu.**');

    List<Obs> sel(String type, String code, String? iv, {bool? oos}) =>
        obs.where((o) => o.type == type && o.code == code && (iv == null || o.iv == iv) && (oos == null || o.oos == oos)).toList();

    String row(String label, String h, String code, String? iv) {
      final ev = sel('ev_$h', code, iv), tr = h == 'EX' ? <Obs>[] : <Obs>[];
      final trs = sel('tr_$h', code, iv);
      final evInd = ev.where((o) => o.indep && o.decided).toList();
      final hit = evInd.where((o) => o.res == 'hit').length;
      final (wl, wh) = wilson(hit, evInd.length);
      final exc = ev.isEmpty ? null : blockBoot(ev, excessNum, decDen);
      final ti = trs.where((o) => o.indep && o.filled).toList();
      double mean(double Function(Obs) f) => ti.isEmpty ? 0 : ti.map(f).reduce((a, c) => a + c) / ti.length;
      final win = ti.where((o) => o.res == 'win').length, loss = ti.where((o) => o.res == 'loss').length;
      final gb = blockBoot(trs, rNum, filledDen), nb = blockBoot(trs, netNum(1), filledDen);
      String f2(Ci? c) => c == null ? 'n/a' : '${c.pt.toStringAsFixed(2)} [${c.lo.toStringAsFixed(2)}; ${c.hi.toStringAsFixed(2)}]';
      final dl = trs.where((o) => o.indep).map((o) => o.lagBars).toList()..sort();
      final dist = trs.where((o) => o.indep).map((o) => o.lag).toList();
      tr.clear();
      return '| $label | ${ti.length} | ${dl.isEmpty ? '-' : dl[dl.length ~/ 2]} | ${dist.isEmpty ? '-' : (dist.reduce((a, c) => a + c) / dist.length).toStringAsFixed(2)} | '
          '${evInd.isEmpty ? '-' : pct(hit / evInd.length)} (${pct(wl)}–${pct(wh)}) | ${evInd.isEmpty ? '-' : pct(1 - hit / evInd.length)} | '
          '${exc == null ? 'n/a' : '${(exc.pt * 100).toStringAsFixed(1)}pp [${(exc.lo * 100).toStringAsFixed(1)}; ${(exc.hi * 100).toStringAsFixed(1)}]'} | '
          '${win + loss == 0 ? '-' : pct(win / (win + loss))} | ${mean((o) => o.r).toStringAsFixed(2)} ${f2(gb)} | ${mean((o) => o.netR(1)).toStringAsFixed(2)} ${f2(nb)} | '
          '${mean((o) => o.mfe).toStringAsFixed(2)} / ${mean((o) => o.mae).toStringAsFixed(2)} |';
    }

    const head = '| hipotesis | n_ind (trade terisi) | median tunda (candle) | jarak entry dari ekstrem sweep (ATR) | hit kejadian (ind) (Wilson) | false reversal (ind) | excess hit vs tanpa-kejadian, boot | menang/(m+k) | R bruto (ind) [boot CI semua] | R neto-sedang (ind) [boot CI semua] | MFE/MAE (R) |\n|---|---|---|---|---|---|---|---|---|---|---|';
    for (final code in ['XAUUSD', 'BTCUSD']) {
      for (final iv in [null, ..._ivs]) {
        if (iv != null && !data.containsKey('$code|$iv')) continue;
        b.writeln('\n## $code — ${iv == null ? 'semua TF (tumpang tindih antar-TF; hanya informatif)' : 'TF $iv'}\n\n$head');
        for (final h in _hyps) {
          if (sel('tr_$h', code, iv).isEmpty && sel('ev_$h', code, iv).isEmpty) continue;
          b.writeln(row(_names[h]!, h, code, iv));
        }
        if (sel('tr_EX', code, iv).isNotEmpty) b.writeln(row('EX: mesin existing (referensi, model sendiri)', 'EX', code, iv));
      }
    }

    // out-of-sample + Holm
    final cells = <List<dynamic>>[]; // [h, code, iv, nObs, meanObs, pObs, nOos, meanOos, pOos]
    for (final code in ['XAUUSD', 'BTCUSD']) {
      for (final iv in _ivs) {
        for (final h in _hyps) {
          final a = sel('tr_$h', code, iv, oos: false), o = sel('tr_$h', code, iv, oos: true);
          final ai = a.where((x) => x.indep && x.filled).toList(), oi = o.where((x) => x.indep && x.filled).toList();
          if (ai.length < 30 || oi.length < 30) continue; // sampel independen terlalu kecil: tidak diuji
          double m(List<Obs> l) => l.map((x) => x.netR(1)).reduce((s, c) => s + c) / l.length;
          cells.add([h, code, iv, ai.length, m(ai), blockBootP(a, netNum(1), filledDen), oi.length, m(oi), blockBootP(o, netNum(1), filledDen)]);
        }
      }
    }
    final hA = holm([for (final c in cells) c[5] as double?]);
    final hO = holm([for (final c in cells) c[8] as double?]);
    b.writeln('\n## Validasi out-of-sample dan koreksi multiple testing\n\nSel diuji hanya bila n_ind terisi ≥30 di kedua paruh. Jumlah sel (m) = ${cells.length} per paruh. '
        'p mentah → p Holm. "LOLOS" = p Holm < 0,05 di paruh observasi DAN R neto > 0 serta p mentah < 0,05 di OOS (OOS hanya dianggap konfirmasi, tidak ada penyetelan).\n\n'
        '| hipotesis | instrumen | TF | n obs | R neto obs | p / Holm obs | n OOS | R neto OOS | p / Holm OOS | status |\n|---|---|---|---|---|---|---|---|---|---|');
    var pass = 0;
    for (var i = 0; i < cells.length; i++) {
      final c = cells[i];
      String ps(double? p, double adj) => p == null ? 'n/a' : '${p.toStringAsFixed(3)} / ${adj.toStringAsFixed(3)}';
      final ok = hA[i] < 0.05 && (c[7] as double) > 0 && ((c[8] as double?) ?? 1) < 0.05;
      if (ok) pass++;
      b.writeln('| ${c[0]} | ${c[1]} | ${c[2]} | ${c[3]} | ${(c[4] as double).toStringAsFixed(2)} | ${ps(c[5] as double?, hA[i])} | ${c[6]} | ${(c[7] as double).toStringAsFixed(2)} | ${ps(c[8] as double?, hO[i])} | ${ok ? '**LOLOS**' : (hA[i] < 0.05 ? 'signifikan obs saja' : '-')} |');
    }
    b.writeln('\n**Sel yang lolos kedua kriteria: $pass dari ${cells.length}.**');

    // keterlambatan: S vs hipotesis lain (semua TF, per instrumen)
    b.writeln('\n## Keterlambatan dan harga entry (independen)\n\n| instrumen | hipotesis | n_ind | median tunda (candle) | rata jarak dari ekstrem sweep (ATR) |\n|---|---|---|---|---|');
    for (final code in ['XAUUSD', 'BTCUSD']) {
      for (final h in _hyps) {
        final xs = sel('tr_$h', code, null).where((o) => o.indep).toList();
        if (xs.isEmpty) continue;
        final dl = xs.map((o) => o.lagBars).toList()..sort();
        b.writeln('| $code | ${_names[h]} | ${xs.length} | ${dl[dl.length ~/ 2]} | ${(xs.map((o) => o.lag).reduce((a, c) => a + c) / xs.length).toStringAsFixed(2)} |');
      }
    }

    Directory('backtest_out').createSync(recursive: true);
    File('backtest_out/early_entry_report.md').writeAsStringSync(b.toString());
    // ignore: avoid_print
    print('EARLY selesai: obs=${obs.length} independen=${obs.where((o) => o.indep).length} sel=${cells.length} lolos=$pass dipotong=$truncated gagal=${fails.length}');
    expect(data.isNotEmpty, true, reason: 'tidak ada data Deriv nyata yang berhasil diunduh: ${fails.join('; ')}');
  }, timeout: const Timeout(Duration(minutes: 55)));
}
