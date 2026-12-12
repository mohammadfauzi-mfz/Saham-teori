// H2.3 — UJI OOS KONFIRMATORI (satu kali). Sesuai research/H2_PREREG.md. Kode simulasi identik dengan tools/h2_outcome_test.dart (IS).
// Hanya event OOS (touchIdx >= S, setelah embargo) yang disimulasikan; seri penuh dibaca hanya untuk inventaris OB dan HTF. Tanpa data baru.
// Parameter dikunci: lihat preregistrasi (warm-up 600, jendela 600, embargo 80, jarak 80, horizon 80/24, SL=tepi jauh OB -/+ 1 ATR14,
// TP=2R, SL didahulukan, gap diisi di open, biaya sedang primer, bootstrap blok pekan UTC 10.000 replikasi seed 20261212).
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'h2_inventory2_test.dart' show Ev, cls, loadSeries, scan, biasAt, cmpEv, thinFwd, thinBwd, weekOf, windowGap;

const _warm = 600, _win = 600, _embargo = 80, _hor = 80, _h24 = 24, _gap = 80;
const _reps = 10000, _seedIS = 20261213; // seed OOS preregistrasi
const _expect = {'XAUUSD|60m': [53, 27], 'XAUUSD|4h': [45, 35], 'BTCUSD|60m': [74, 45], 'BTCUSD|4h': [72, 47]}; // jumlah sampel OOS dari H2.1.2 (cek kebocoran/penyimpangan)
const _cost = {
  'XAUUSD': [0.0, 0.20, 0.50, 1.00],
  'BTCUSD': [0.0, 5.0, 15.0, 40.0],
};
const _costNames = ['tanpa biaya', 'rendah', 'sedang (primer)', 'tinggi'];

class Tr {
  final Ev e;
  final int dir;
  final double entry, risk;
  final int wk;
  final bool gap8; // jendela [touchIdx, touchIdx+80] memuat jeda > 8 jam
  // per horizon (0 = 80, 1 = 24)
  final gross = [0.0, 0.0], grossCap = [0.0, 0.0], mfe = [0.0, 0.0], mae = [0.0, 0.0];
  final type = ['T', 'T']; // W / L / T
  final gapExit = [false, false], sameCandle = [false, false];
  Tr(this.e, this.dir, this.entry, this.risk, this.wk, this.gap8);
  double net(int h, double c) => gross[h] - c / risk;
  double netCap(int h, double c) => grossCap[h] - c / risk;
}

Tr sim(List<Candle> a, Ev e) {
  final t = e.touchIdx, t1 = t + 1;
  final atr = atrAtIndex(a, t);
  final long = e.bull;
  final dir = long ? 1 : -1;
  final entry = a[t1].o;
  final sl = long ? e.lo - atr : e.hi + atr;
  final risk = (entry - sl).abs();
  final tp = entry + dir * 2 * risk;
  final tr = Tr(e, dir, entry, risk, weekOf(a[t1].t.millisecondsSinceEpoch), windowGap(a, t, t + _hor, 900) == 2);
  for (var hi = 0; hi < 2; hi++) {
    final H = hi == 0 ? _hor : _h24;
    var mfe = 0.0, mae = 0.0;
    var done = false;
    for (var j = t1; j <= t + H; j++) {
      final c = a[j];
      final gSL = j > t1 && (long ? c.o <= sl : c.o >= sl);
      final gTP = j > t1 && (long ? c.o >= tp : c.o <= tp);
      if (gSL || gTP) {
        final r = (c.o - entry) * dir / risk;
        mfe = math.max(mfe, r);
        mae = math.max(mae, -r);
        tr.gross[hi] = r;
        tr.grossCap[hi] = gTP ? 2.0 : r;
        tr.type[hi] = gTP ? 'W' : 'L';
        tr.gapExit[hi] = true;
        done = true;
        break;
      }
      final fav = long ? (c.h - entry) / risk : (entry - c.l) / risk;
      final adv = long ? (entry - c.l) / risk : (c.h - entry) / risk;
      mfe = math.max(mfe, fav);
      mae = math.max(mae, adv);
      final slHit = long ? c.l <= sl : c.h >= sl;
      final tpHit = long ? c.h >= tp : c.l <= tp;
      if (slHit || tpHit) {
        tr.sameCandle[hi] = slHit && tpHit;
        tr.gross[hi] = slHit ? -1.0 : 2.0;
        tr.grossCap[hi] = tr.gross[hi];
        tr.type[hi] = slHit ? 'L' : 'W';
        done = true;
        break;
      }
    }
    if (!done) {
      final r = (a[t + H].c - entry) * dir / risk;
      tr.gross[hi] = r;
      tr.grossCap[hi] = r;
      tr.type[hi] = 'T';
    }
    tr.mfe[hi] = mfe;
    tr.mae[hi] = mae;
  }
  return tr;
}

double mean(List<double> x) => x.isEmpty ? double.nan : x.reduce((p, q) => p + q) / x.length;
double median(List<double> x) {
  if (x.isEmpty) return double.nan;
  final s = [...x]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double pct(List<double> sorted, double p) => sorted[((sorted.length - 1) * p).round()];
String f(double x, [int d = 3]) => x.isNaN ? '-' : x.toStringAsFixed(d);

class Boot {
  final double diff, lo, hi, p;
  final int blocks, valid;
  Boot(this.diff, this.lo, this.hi, this.p, this.blocks, this.valid);
  String get txt => diff.isNaN ? '-' : '${f(diff)} [${f(lo)}; ${f(hi)}] p=${f(p, 3)} (blok ${blocks}${blocks < 12 ? ', <12 !' : ''})';
}

/// Bootstrap blok pekan UTC (seed tetap per baris), selisih rata-rata (searah - berlawanan) dihitung ulang tiap replikasi.
Boot boot(List<Tr> xs, double Function(Tr) v) {
  final al = xs.where((t) => cls(t.e, t.e.b0[_k]!) == 'al').toList(), op = xs.where((t) => cls(t.e, t.e.b0[_k]!) == 'op').toList();
  if (al.isEmpty || op.isEmpty) return Boot(double.nan, double.nan, double.nan, double.nan, 0, 0);
  final d0 = mean(al.map(v).toList()) - mean(op.map(v).toList());
  final wk = <int, int>{};
  for (final t in xs) {
    wk.putIfAbsent(t.wk, () => wk.length);
  }
  final B = wk.length;
  final sa = List.filled(B, 0.0), na = List.filled(B, 0), so = List.filled(B, 0.0), no = List.filled(B, 0);
  for (final t in xs) {
    final b = wk[t.wk]!;
    if (cls(t.e, t.e.b0[_k]!) == 'al') {
      sa[b] += v(t);
      na[b]++;
    } else {
      so[b] += v(t);
      no[b]++;
    }
  }
  final rnd = math.Random(_seedIS);
  final ds = <double>[];
  for (var r = 0; r < _reps; r++) {
    var A = 0.0, nA = 0, O = 0.0, nO = 0;
    for (var i = 0; i < B; i++) {
      final b = rnd.nextInt(B);
      A += sa[b];
      nA += na[b];
      O += so[b];
      nO += no[b];
    }
    if (nA == 0 || nO == 0) continue;
    ds.add(A / nA - O / nO);
  }
  ds.sort();
  final le = ds.where((d) => d <= 0).length / ds.length, ge = ds.where((d) => d >= 0).length / ds.length;
  return Boot(d0, pct(ds, 0.025), pct(ds, 0.975), math.min(1.0, 2 * math.min(le, ge)), B, ds.length);
}

String _k = '60m'; // HTF yang sedang dianalisis (dipakai cls/boot)

List<Ev> thinRandom(List<Ev> xs, int seed) {
  final s = [...xs]..shuffle(math.Random(seed));
  final acc = <Ev>[];
  for (final e in s) {
    if (acc.every((q) => (q.touchIdx - e.touchIdx).abs() >= _gap)) acc.add(e);
  }
  return acc;
}

void main() {
  test('H2.3 OOS konfirmatori sesuai preregistrasi', () async {
    final rep = StringBuffer();
    final fails = <String>[];
    rep.writeln('# H2.3 — HASIL OUT-OF-SAMPLE (uji konfirmatori, satu kali)\n');
    rep.writeln('Dibuat ${DateTime.now().toUtc().toIso8601String()}. Preregistrasi: `research/H2_PREREG.md`. Data beku diverifikasi `sha256sum -c` di langkah workflow. '
        'Biaya = skenario ASUMSI, bukan biaya aktual Deriv. \n');

    final data = <String, List<Candle>>{
      'XAUUSD|15m': loadSeries('XAUUSD', '15m'),
      'XAUUSD|60m': loadSeries('XAUUSD', '60m'),
      'BTCUSD|15m': loadSeries('BTCUSD', '15m'),
      'BTCUSD|60m': loadSeries('BTCUSD', '60m'),
      'BTCUSD|4h': loadSeries('BTCUSD', '4h'),
    };
    data['XAUUSD|4h'] = aggregate4h(data['XAUUSD|60m']!);

    for (final code in ['XAUUSD', 'BTCUSD']) {
      final full = data['$code|15m']!;
      final S = 600 + ((full.length - 600) * 0.6).floor();
      final a = full;
      final n = a.length;
      rep.writeln('\n## $code M15 — OOS: touchIdx ≥ $S (n=$n; embargo ${S - _embargo}..${S - 1} dikeluarkan)\n');
      final hs = {for (final h in ['60m', '4h']) h: data['$code|$h']!};

      // inventaris OB (jendela 600, stride 1) hanya pada seri IS
      final evs = <String, Ev>{};
      for (var t = _warm; t < n; t++) {
        final ws = t - (_win - 1);
        final sm = analyzeSmc(a.sublist(ws, t + 1));
        if (sm == null) continue;
        for (final z in sm.hist) {
          if (z.kind != 'OB' || ws + z.brk != t) continue;
          final e = Ev(code, z.bull, ws + z.from, t, a[ws + z.from].t.millisecondsSinceEpoch, a[t].t.millisecondsSinceEpoch, z.lo, z.hi);
          if (evs.containsKey(e.id)) fails.add('$code: identitas ganda ${e.id}');
          evs[e.id] = e;
        }
      }
      final list = evs.values.toList();
      for (final e in list) {
        scan(a, e);
      }
      final touched = list.where((e) => e.touched).toList();
      final caches = {'60m': <int, int>{}, '4h': <int, int>{}};
      for (final e in touched) {
        final tOpen = a[e.touchIdx].t.millisecondsSinceEpoch;
        for (final h in ['60m', '4h']) {
          e.b0[h] = biasAt(hs[h]!, h, tOpen, caches[h]!);
          e.b1[h] = biasAt(hs[h]!, h, tOpen + 900000, caches[h]!);
        }
      }
      rep.writeln('OB tercatat ${list.length}; tersentuh ${touched.length} (seluruh seri; hanya OOS dianalisis).\n');

      for (final h in ['60m', '4h']) {
        _k = h;
        final tag = '$code M15 / HTF ${h == '60m' ? 'H1 (utama)' : 'H4 (pembanding deskriptif)'}';
        final st2 = touched.where((e) => !e.a1);
        final st3 = st2.where((e) {
          final c0 = cls(e, e.b0[h]!), c1 = cls(e, e.b1[h]!);
          return c0 != 'nx' && c0 == c1;
        });
        final st4 = st3.where((e) => e.touchIdx + _hor <= n - 1);
        final s1 = st4.where((e) => e.bull ? a[e.touchIdx + 1].o < e.lo : a[e.touchIdx + 1].o > e.hi).map((e) => e.id).toSet();
        final st7 = st4.where((e) => !s1.contains(e.id) && e.touchIdx >= S).toList();
        final main80 = thinFwd(st7, _gap);
        final s81 = thinFwd(st7, 81), sBwd = thinBwd(st7, _gap);
        for (final e in main80) {
          if (e.touchIdx < S || e.touchIdx + _hor > n - 1) fails.add('$tag: event di luar batas OOS');
        }
        final trs = {for (final e in main80) e.id: sim(a, e)};
        List<Tr> mk(List<Ev> es) => [for (final e in es) trs[e.id] ?? sim(a, e)];
        List<Tr> cl(List<Tr> xs, String k) => xs.where((t) => cls(t.e, t.e.b0[h]!) == k).toList();
        final T = mk(main80);
        final ex0 = _expect['$code|$h']!;
        if (cl(T, 'al').length != ex0[0] || cl(T, 'op').length != ex0[1]) fails.add('$tag: jumlah sampel OOS ${cl(T, 'al').length}/${cl(T, 'op').length} != H2.1.2 ${ex0[0]}/${ex0[1]}');
        rep.writeln('\n### $tag\n');
        rep.writeln('Tahap (seluruh seri sampai pool; kolom OOS): OB tersentuh ${touched.length} → bukan A1 ${st2.length} → stabil-HTF ${st3.length} → tidak tersensor ${st4.length} → S1 ${s1.length} → OOS dapat dieksekusi ${st7.length} → **sampel utama OOS ${T.length}**.\n');
        final cA = costOf(code);
        // ---- tabel komposisi dan statistik ----
        for (final hi in [0, 1]) {
          rep.writeln('**Horizon ${hi == 0 ? 80 : 24}${hi == 0 ? ' (primer)' : ' (tambahan, trade sama dipotong)'}, biaya sedang**\n');
          rep.writeln('| kelas | n | win | loss | timeout | gap-SL | gap-TP | SL&TP satu candle | R bersih rata-rata | median | MFE rata-rata/median (R) | MAE rata-rata/median (R) |');
          rep.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|');
          for (final k in ['al', 'op']) {
            final x = cl(T, k);
            final nets = x.map((t) => t.net(hi, cA[2])).toList();
            rep.writeln('| ${k == 'al' ? 'searah' : 'berlawanan'} | ${x.length} | ${x.where((t) => t.type[hi] == 'W').length} | ${x.where((t) => t.type[hi] == 'L').length} | '
                '${x.where((t) => t.type[hi] == 'T').length} | ${x.where((t) => t.gapExit[hi] && t.type[hi] == 'L').length} | ${x.where((t) => t.gapExit[hi] && t.type[hi] == 'W').length} | '
                '${x.where((t) => t.sameCandle[hi]).length} | ${f(mean(nets))} | ${f(median(nets))} | ${f(mean(x.map((t) => t.mfe[hi]).toList()), 2)} / ${f(median(x.map((t) => t.mfe[hi]).toList()), 2)} | '
                '${f(mean(x.map((t) => t.mae[hi]).toList()), 2)} / ${f(median(x.map((t) => t.mae[hi]).toList()), 2)} |');
          }
          rep.writeln('\nSelisih R bersih (searah − berlawanan), bootstrap blok pekan: ${boot(T, (t) => t.net(hi, cA[2])).txt}\n');
        }
        // ---- biaya ----
        rep.writeln('**Skenario biaya (asumsi), horizon 80**\n');
        rep.writeln('| biaya | R bersih searah | R bersih berlawanan | selisih [CI95%] |');
        rep.writeln('|---|---|---|---|');
        for (var c = 0; c < 4; c++) {
          rep.writeln('| ${_costNames[c]} (${cA[c]}) | ${f(mean(cl(T, 'al').map((t) => t.net(0, cA[c])).toList()))} | ${f(mean(cl(T, 'op').map((t) => t.net(0, cA[c])).toList()))} | ${boot(T, (t) => t.net(0, cA[c])).txt} |');
        }
        // ---- sensitivitas ----
        rep.writeln('\n**Sensitivitas (horizon 80, biaya sedang)**\n');
        rep.writeln('| varian | n searah/berlawanan | selisih [CI95%] |');
        rep.writeln('|---|---|---|');
        String row(String name, List<Tr> xs, double Function(Tr) v) => '| $name | ${cl(xs, 'al').length}/${cl(xs, 'op').length} | ${boot(xs, v).txt} |';
        double med(Tr t) => t.net(0, cA[2]);
        rep.writeln(row('utama', T, med));
        rep.writeln(row('gap menguntungkan dicap di TP', T, (t) => t.netCap(0, cA[2])));
        final noGap = T.where((t) => !t.gap8).toList();
        rep.writeln(row('tanpa event jendela jeda >8 jam', noGap, med));
        rep.writeln(row('jarak 81', mk(s81), med));
        rep.writeln(row('penjarangan kronologis dari akhir (jarak 80)', mk(sBwd), med));
        final ex = T.where((t) => t.gap8).toList();
        rep.writeln('\nEvent dikecualikan pada sensitivitas jeda >8 jam (OOS): ${ex.length}/${T.length} (${f(ex.length * 100 / T.length, 1)}%); searah ${cl(ex, 'al').length}/${cl(T, 'al').length}, '
            'berlawanan ${cl(ex, 'op').length}/${cl(T, 'op').length}. ');
        // 200 seed acak
        final rd = <double>[];
        var rn = <int>[];
        for (var s = 0; s < 200; s++) {
          final xs = mk(thinRandom(st7, 20261212 + s));
          final al = cl(xs, 'al'), op = cl(xs, 'op');
          if (al.isEmpty || op.isEmpty) continue;
          rd.add(mean(al.map(med).toList()) - mean(op.map(med).toList()));
          rn.add(xs.length);
        }
        rd.sort();
        rn.sort();
        rep.writeln('\n200 seed penjarangan acak (selisih rata-rata, tanpa bootstrap): P2,5=${f(pct(rd, 0.025))}, median=${f(pct(rd, 0.5))}, P97,5=${f(pct(rd, 0.975))}; '
            'proporsi seed dengan selisih>0: ${f(rd.where((d) => d > 0).length / rd.length, 2)}; n sampel ${rn.first}–${rn.last}. Utama (kronologis awal): ${f(boot(T, med).diff)}.');
        final wkSet = T.map((t) => t.wk).toSet();
        rep.writeln('\nBlok pekan UTC pada sampel utama: ${wkSet.length} (minimum preregistrasi 12). Event/pekan ≈ ${f(T.length / wkSet.length, 1)}.');
      }
    }

    rep.writeln('\n## Keterbatasan\n');
    rep.writeln('- Hanya OOS (± 40% akhir data), satu rezim; sampel kecil per kelas; MDE OOS ≈ 0,93R (XAU H1) dan 0,78R (BTC H1) di bawah asumsi σ=1,3R, ρ=0,05 → uji primer "kurang daya" sejak preregistrasi.');
    rep.writeln('- Biaya = skenario asumsi. Gap diisi di open aktual (tanpa cap −1R); beberapa R bisa < −1.');
    rep.writeln('- Banyak baris tabel bersifat deskriptif/sensitivitas; satu-satunya uji primer = XAU M15 HTF H1 OOS; BTC H1 = validasi terpisah; H4 deskriptif. Nilai p lain tidak dikoreksi multiplisitas dan tidak menjadi keputusan.');
    rep.writeln('- Pelanggaran validasi: ${fails.length}${fails.isEmpty ? '' : '\n${fails.map((x) => '  - $x').join('\n')}'}');
    rep.writeln('\nTidak ada klaim keunggulan.');
    Directory('h2_out5').createSync(recursive: true);
    File('h2_out5/report_OOS.md').writeAsStringSync(rep.toString());
    // ignore: avoid_print
    print('H2.3 OOS selesai; pelanggaran=${fails.length}');
    expect(fails, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 90)));
}

List<double> costOf(String code) => _cost[code]!;
