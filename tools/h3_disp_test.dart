// H3.1 — INVENTARIS METADATA DISPLACEMENT PER OB (data beku H2.1.2). TANPA OUTCOME: tidak ada TP/SL/R/win/MFE/MAE yang dihitung.
// Tanpa threshold baru: memakai SmcParams.mssBodyAtr/mssBodyRatio/mssFvgGap apa adanya. Tanpa perubahan lib/.
// Definisi sampel H3 (tanpa klasifikasi HTF): tersentuh pertama -> bukan A1 -> tidak tersensor (touchIdx+80 <= n-1) -> bukan S1 -> penjarangan jarak 80.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'h2_inventory2_test.dart' show Ev, loadSeries, scan, cmpEv, thinFwd, thinBwd, weekOf;

const _warm = 600, _win = 600, _hor = 80, _gap = 80;
const _grp = ['ATR-only', 'FVG-only', 'ATR+FVG', 'Weak'];
const _budget = Duration(minutes: 80);

class Md {
  double atrPrev = 0, bodyAtr = 0, bodyRatio = 0;
  bool dirOk = false, dBA = false, dR = false, fvg = false, pending = false;
  int? confirmedAt;
  bool get atrPath => dirOk && dBA && dR;
  int get g => (atrPath && fvg) ? 2 : (atrPath ? 0 : (fvg ? 1 : 3));
  String get validity => atrPrev <= 0 ? 'invalid(atr<=0)' : (pending ? 'pending(brk=candle terakhir)' : 'valid');
}

/// Implementasi independen (rumus sama dengan _evalDisp) dari seri a pada candle break i.
Md calc(List<Candle> a, int i, bool bull) {
  final m = Md(), c = a[i], n = a.length;
  final rg = c.h - c.l, body = (c.c - c.o).abs();
  m.atrPrev = atrAtIndex(a, i - 1);
  m.bodyAtr = m.atrPrev > 0 ? body / m.atrPrev : 0;
  m.bodyRatio = rg > 0 ? body / rg : 0;
  m.dirOk = bull ? c.c > c.o : c.c < c.o;
  m.dBA = m.atrPrev > 0 && m.bodyAtr >= SmcParams.mssBodyAtr;
  m.dR = rg > 0 && m.bodyRatio >= SmcParams.mssBodyRatio;
  if (i + 1 < n && i >= 1) {
    final i0 = math.max(0, i - 100);
    var rs = 0.0;
    for (var j = i0; j < i; j++) {
      rs += a[j].h - a[j].l;
    }
    final minGap = SmcParams.mssFvgGap * rs / (i - i0);
    m.fvg = bull ? a[i + 1].l - a[i - 1].h > minGap : a[i - 1].l - a[i + 1].h > minGap;
  } else {
    m.pending = true;
  }
  m.confirmedAt = m.atrPath ? i : (m.fvg ? i + 1 : null);
  return m;
}

class D {
  final Ev e;
  final Md md;
  final String kind; // INIT / BOS / CHoCH (dari SmcBreak.kind pada jendela pembentukan)
  final Md pend; // metadata menurut _evalDisp pada jendela yang berakhir di brk (keadaan pending)
  bool sensor = false, s1 = false, pool = false, t80 = false, t81 = false;
  D(this.e, this.md, this.kind, this.pend);
  int get g => md.g;
  bool get strong => md.g != 3;
  double get zoneAtr => md.atrPrev > 0 ? (e.hi - e.lo) / md.atrPrev : double.nan;
  String get sess {
    final h = DateTime.fromMillisecondsSinceEpoch(e.touchMs, isUtc: true).hour;
    return h < 7 ? 'Asia' : (h < 13 ? 'Eropa' : (h < 21 ? 'AS' : 'Lain'));
  }
}

extension on Ev {
  int get touchMs => _tm[this] ?? 0;
}

final _tm = Expando<int>('tm');

double med(List<double> x) {
  final y = x.where((v) => !v.isNaN).toList()..sort();
  if (y.isEmpty) return double.nan;
  final m = y.length ~/ 2;
  return y.length.isOdd ? y[m] : (y[m - 1] + y[m]) / 2;
}

String f(double x, [int d = 2]) => x.isNaN ? '-' : x.toStringAsFixed(d);
String pc(int a, int b) => b == 0 ? '-' : '${(a * 100 / b).toStringAsFixed(1)}%';

double mdeOf(int a, int b, double m) => 2.8 * 1.3 * math.sqrt(1 / a + 1 / b) * math.sqrt(1 + (m - 1) * 0.05);

String grpTable(String title, List<D> xs) {
  final s = StringBuffer('| $title | ${_grp.join(' | ')} | total | kuat (3 pertama) |\n|---|---|---|---|---|---|---|\n');
  for (final lab in ['bull', 'bear', 'semua']) {
    final z = xs.where((d) => lab == 'semua' || (lab == 'bull') == d.e.bull).toList();
    s.writeln('| $lab | ${[for (var g = 0; g < 4; g++) z.where((d) => d.g == g).length].join(' | ')} | ${z.length} | ${z.where((d) => d.strong).length} (${pc(z.where((d) => d.strong).length, z.length)}) |');
  }
  return s.toString();
}

List<D> randThin(List<D> xs, int seed) {
  final s = [...xs]..shuffle(math.Random(seed));
  final acc = <D>[];
  for (final d in s) {
    if (acc.every((q) => (q.e.touchIdx - d.e.touchIdx).abs() >= _gap)) acc.add(d);
  }
  return acc;
}

void main() {
  test('H3.1 inventaris metadata displacement (tanpa outcome)', () async {
    final started = DateTime.now();
    final rep = StringBuffer(), csv = StringBuffer();
    final fails = <String>[];
    csv.writeln('code,id,fromIdx,brkIdx,touchIdx,bull,kind,group,bodyAtr,bodyRatio,atrPrev,validity,zoneAtr,touched,a1,s1,sensor,pool,thin80,thin81');
    rep.writeln('# H3.1 — Inventaris metadata displacement per OB (data beku H2.1.2; TANPA outcome)\n');
    rep.writeln('Dibuat ${DateTime.now().toUtc().toIso8601String()}. Tidak ada TP/SL/R/win rate/MFE/MAE yang dihitung. Ambang = SmcParams apa adanya '
        '(mssBodyAtr=${SmcParams.mssBodyAtr}, mssBodyRatio=${SmcParams.mssBodyRatio}, mssFvgGap=${SmcParams.mssFvgGap}); tidak ada threshold baru. SHA-256 data beku diverifikasi di langkah workflow.\n');
    final sampleByInstr = <String, List<D>>{};
    final weeksByInstr = <String, List<int>>{};
    var truncated = false;

    for (final code in ['XAUUSD', 'BTCUSD']) {
      final a = loadSeries(code, '15m');
      final n = a.length;
      rep.writeln('\n## $code M15 (n=$n)\n');
      // ---- inventaris stride 1, jendela 600 (pembentukan OB sama dengan H2) ----
      final ds = <D>[];
      final ids = <String>{};
      final fk = <String>{};
      var dupId = 0;
      for (var t = _warm; t < n; t++) {
        if (t % 500 == 0 && DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('$code: dipotong di t=$t');
          break;
        }
        final ws = t - (_win - 1);
        final sm = analyzeSmc(a.sublist(ws, t + 1));
        if (sm == null) continue;
        for (final z in sm.hist) {
          if (z.kind != 'OB' || ws + z.brk != t) continue;
          final e = Ev(code, z.bull, ws + z.from, t, a[ws + z.from].t.millisecondsSinceEpoch, a[t].t.millisecondsSinceEpoch, z.lo, z.hi);
          if (!ids.add(e.id) || !fk.add('${e.dir}|${e.fromIdx}|${e.brkIdx}')) {
            dupId++;
            continue;
          }
          SmcBreak? b;
          for (final x in sm.allBreaks) {
            if (x.to == z.brk && x.bull == z.bull) b = x;
          }
          if (b == null) {
            fails.add('$code: break tidak ditemukan untuk ${e.id}');
            continue;
          }
          final p = Md()
            ..atrPrev = b.atrPrev
            ..bodyAtr = b.bodyAtr
            ..bodyRatio = b.bodyRatio
            ..dirOk = b.dirOk
            ..dBA = b.dispBodyAtr
            ..dR = b.dispRatio
            ..fvg = b.dispFvg
            ..pending = b.fvgPending
            ..confirmedAt = b.confirmedAt == null ? null : ws + b.confirmedAt!;
          final kind = b.kind == BreakKind.init ? 'INIT' : (b.kind == BreakKind.bos ? 'BOS' : 'CHoCH');
          ds.add(D(e, calc(a, t, z.bull), kind, p));
        }
      }
      if (dupId > 0) fails.add('$code: $dupId OB ganda');
      for (final d in ds) {
        scan(a, d.e);
        if (d.e.touched) _tm[d.e] = a[d.e.touchIdx].t.millisecondsSinceEpoch;
      }

      // ---- validasi teknis: kecocokan dengan _evalDisp (jendela brk+1, prefix penuh) dan keadaan pending ----
      var cmpWin = 0, cmpPre = 0, missWin = 0, missPre = 0;
      final diffs = <String, int>{};
      var pendDiffGroup = 0, pendFvgFlag = 0, pendNotPending = 0, checked = 0;
      void cmp(String src, Md x, Md y, int off) {
        void d(String k, bool bad) {
          if (bad) diffs['$src:$k'] = (diffs['$src:$k'] ?? 0) + 1;
        }

        d('atrPrev', (x.atrPrev - y.atrPrev).abs() > 1e-9 * math.max(1.0, x.atrPrev.abs()));
        d('bodyAtr', (x.bodyAtr - y.bodyAtr).abs() > 1e-9);
        d('bodyRatio', (x.bodyRatio - y.bodyRatio).abs() > 1e-9);
        d('dirOk', x.dirOk != y.dirOk);
        d('dispBodyAtr', x.dBA != y.dBA);
        d('dispRatio', x.dR != y.dR);
        d('dispFvg', x.fvg != y.fvg);
        d('fvgPending', x.pending != y.pending);
        d('confirmedAt', x.confirmedAt != (y.confirmedAt == null ? null : y.confirmedAt! + off));
      }

      for (final d in ds) {
        if (DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('$code: validasi dipotong');
          break;
        }
        final i = d.e.brkIdx;
        checked++;
        // keadaan pending (jendela berakhir di brk) vs final
        if (!d.pend.pending && i + 1 < n) pendNotPending++;
        if (d.pend.g != d.md.g) pendDiffGroup++;
        if (d.md.fvg && !d.pend.fvg) pendFvgFlag++;
        // jendela 600 yang berakhir di brk+1
        if (i + 1 < n) {
          final ws = i + 1 - (_win - 1);
          for (final src in ['win', 'pre']) {
            final dd = src == 'win' ? a.sublist(ws, i + 2) : a.sublist(0, i + 2);
            final off = src == 'win' ? ws : 0;
            final sm = analyzeSmc(dd);
            SmcBreak? b;
            if (sm != null) {
              for (final x in sm.allBreaks) {
                if (x.to + off == i && x.bull == d.e.bull) b = x;
              }
            }
            if (b == null) {
              if (src == 'win') {
                missWin++;
              } else {
                missPre++;
              }
              continue;
            }
            final y = Md()
              ..atrPrev = b.atrPrev
              ..bodyAtr = b.bodyAtr
              ..bodyRatio = b.bodyRatio
              ..dirOk = b.dirOk
              ..dBA = b.dispBodyAtr
              ..dR = b.dispRatio
              ..fvg = b.dispFvg
              ..pending = b.fvgPending
              ..confirmedAt = b.confirmedAt;
            cmp(src, d.md, y, off);
            if (src == 'win') {
              cmpWin++;
            } else {
              cmpPre++;
            }
          }
        }
      }
      // ---- keterlambatan informasi (look-ahead) ----
      var availViol = 0, touchAtB1 = 0;
      final tb1 = List.filled(4, 0), tb1FvgDep = List.filled(4, 0);
      for (final d in ds) {
        final e = d.e;
        if (!e.touched) continue;
        final entryMs = e.touchIdx + 1 < n ? a[e.touchIdx + 1].t.millisecondsSinceEpoch : null;
        if (entryMs == null) continue;
        final atrAvail = a[e.brkIdx].t.millisecondsSinceEpoch + 900000;
        final fvgAvail = a[e.brkIdx + 1].t.millisecondsSinceEpoch + 900000;
        if (atrAvail > entryMs || (d.md.confirmedAt != null && d.md.confirmedAt! > e.touchIdx)) availViol++;
        if (d.md.fvg && fvgAvail > entryMs) availViol++;
        if (e.touchIdx == e.brkIdx + 1) {
          touchAtB1++;
          tb1[d.g]++;
          if (d.md.fvg && !d.md.atrPath) tb1FvgDep[d.g]++;
        }
      }
      if (availViol > 0) fails.add('$code: $availViol pelanggaran waktu ketersediaan metadata vs entri');
      for (final k in diffs.keys) {
        fails.add('$code: perbedaan metadata $k = ${diffs[k]}');
      }
      if (missWin > 0 || missPre > 0) fails.add('$code: break tak ditemukan ulang (jendela $missWin, prefix $missPre)');
      rep.writeln('### Validasi teknis\n');
      rep.writeln('- OB tercatat ${ds.length}; ID ganda $dupId; (arah,fromIdx,brkIdx) ganda dicek bersama. Index absolut vs timestamp: a[brkIdx].t == brkMs untuk semua OB: '
          '${ds.every((d) => a[d.e.brkIdx].t.millisecondsSinceEpoch == d.e.brkMs && a[d.e.fromIdx].t.millisecondsSinceEpoch == d.e.fromMs) ? 'ya' : 'TIDAK'}.');
      rep.writeln('- Kesetaraan metadata hitungan saya vs `_evalDisp` pada jendela 600 berakhir di brk+1: dibandingkan $cmpWin, tak ditemukan $missWin; '
          'prefix penuh sampai brk+1: dibandingkan $cmpPre, tak ditemukan $missPre. Perbedaan: ${diffs.isEmpty ? 'tidak ada' : diffs.toString()}.');
      rep.writeln('- Keadaan "pending" (jendela berakhir di brk, seperti inventaris H2): OB yang kelompoknya berbeda dari kelompok final = $pendDiffGroup dari $checked '
          '(${pc(pendDiffGroup, checked)}); OB yang FVG-nya baru terlihat setelah brk+1 = $pendFvgFlag; `fvgPending` tidak true padahal data brk+1 belum ada = $pendNotPending. '
          'Artinya metadata dari jendela inventaris H2 TIDAK boleh dipakai langsung; harus dibaca setelah candle brk+1.');
      rep.writeln('- Waktu ketersediaan: ATR/ratio diketahui saat candle brk selesai; FVG saat candle brk+1 selesai. Pelanggaran terhadap waktu entri (open touchIdx+1): $availViol.');
      rep.writeln('- Kasus touchIdx = brk+1 (candle brk+1 sekaligus first-touch): $touchAtB1 OB; per kelompok ${_grp.asMap().entries.map((x) => '${x.value}=${tb1[x.key]}').join(', ')}; '
          'di antaranya yang kelompoknya bergantung pada candle itu (FVG-only) = ${tb1FvgDep[1]}.\n');

      // ---- inventaris dan distribusi ----
      final nBreak = {for (final k in ['INIT', 'BOS', 'CHoCH']) k: ds.where((d) => d.kind == k).length};
      rep.writeln('### Inventaris OB\n');
      rep.writeln('OB: ${ds.length} (bull ${ds.where((d) => d.e.bull).length}, bear ${ds.where((d) => !d.e.bull).length}). Jenis break: INIT ${nBreak['INIT']}, BOS ${nBreak['BOS']}, CHoCH ${nBreak['CHoCH']}. '
          'Validitas metadata: valid ${ds.where((d) => d.md.validity == 'valid').length}, pending ${ds.where((d) => d.md.pending).length}, invalid(atr<=0) ${ds.where((d) => d.md.atrPrev <= 0).length}. '
          'Kelompok "tanpa metadata valid" = ${ds.where((d) => d.md.validity != 'valid').length}.\n');
      rep.writeln(grpTable('Semua OB', ds));
      // kontinu
      rep.writeln('\nNilai kontinu (median [P25–P75]) per kelompok — hanya candle, bukan outcome:\n');
      rep.writeln('| kelompok | n | bodyAtr | bodyRatio | tinggi zona ÷ ATR | umur sentuh (candle dari brk, median) |');
      rep.writeln('|---|---|---|---|---|---|');
      String q(List<double> v) {
        final s = v.where((x) => !x.isNaN).toList()..sort();
        if (s.isEmpty) return '-';
        return '${f(med(s))} [${f(s[(s.length * 0.25).floor()])}–${f(s[math.min(s.length - 1, (s.length * 0.75).floor())])}]';
      }
      for (var g = 0; g < 4; g++) {
        final z = ds.where((d) => d.g == g).toList();
        rep.writeln('| ${_grp[g]} | ${z.length} | ${q(z.map((d) => d.md.bodyAtr).toList())} | ${q(z.map((d) => d.md.bodyRatio).toList())} | ${q(z.map((d) => d.zoneAtr).toList())} | '
            '${f(med(z.where((d) => d.e.touched).map((d) => (d.e.touchIdx - d.e.brkIdx).toDouble()).toList()), 0)} |');
      }
      rep.writeln('\nJenis break per kelompok (INIT/BOS/CHoCH):\n');
      rep.writeln('| kelompok | INIT | BOS | CHoCH |\n|---|---|---|---|');
      for (var g = 0; g < 4; g++) {
        final z = ds.where((d) => d.g == g).toList();
        rep.writeln('| ${_grp[g]} | ${z.where((d) => d.kind == 'INIT').length} | ${z.where((d) => d.kind == 'BOS').length} | ${z.where((d) => d.kind == 'CHoCH').length} |');
      }

      // ---- pipeline sampel ----
      final touched = ds.where((d) => d.e.touched).toList();
      for (final d in touched) {
        d.sensor = d.e.touchIdx + _hor > n - 1;
        d.s1 = !d.sensor && !d.e.a1 && (d.e.bull ? a[d.e.touchIdx + 1].o < d.e.lo : a[d.e.touchIdx + 1].o > d.e.hi);
      }
      final pool = touched.where((d) => !d.e.a1 && !d.sensor && !d.s1).toList();
      for (final d in pool) {
        d.pool = true;
      }
      final byEv = {for (final d in pool) d.e: d};
      List<D> back(List<Ev> es) => [for (final e in es) byEv[e]!];
      final t80 = back(thinFwd(pool.map((d) => d.e).toList(), _gap)), t81 = back(thinFwd(pool.map((d) => d.e).toList(), 81));
      for (final d in t80) {
        d.t80 = true;
      }
      for (final d in t81) {
        d.t81 = true;
      }
      rep.writeln('\n### Distribusi menurut tahap (selection bias)\n');
      rep.writeln(grpTable('1. tersentuh', touched));
      rep.writeln(grpTable('2. bukan A1', touched.where((d) => !d.e.a1).toList()));
      rep.writeln(grpTable('3. pool (tak tersensor, bukan S1)', pool));
      rep.writeln(grpTable('4. sampel utama (penjarangan 80, maju)', t80));
      rep.writeln('\nLaju per kelompok (bukan outcome): tersentuh, A1, S1, retensi penjarangan.\n');
      rep.writeln('| kelompok | OB | tersentuh | % tersentuh | A1 | % A1 (dari tersentuh) | S1 | pool | sampel utama | % retensi (utama/pool) |');
      rep.writeln('|---|---|---|---|---|---|---|---|---|---|');
      for (var g = 0; g < 4; g++) {
        final all = ds.where((d) => d.g == g).length, tt = touched.where((d) => d.g == g).length, a1 = touched.where((d) => d.g == g && d.e.a1).length;
        final s1 = touched.where((d) => d.g == g && d.s1).length, pp = pool.where((d) => d.g == g).length, tn = t80.where((d) => d.g == g).length;
        rep.writeln('| ${_grp[g]} | $all | $tt | ${pc(tt, all)} | $a1 | ${pc(a1, tt)} | $s1 | $pp | $tn | ${pc(tn, pp)} |');
      }
      // keseimbangan kovariat pada sampel utama (kuat vs lemah)
      rep.writeln('\nKeseimbangan kovariat pada sampel utama (kuat = 3 kelompok pertama vs lemah; tanpa outcome):\n');
      rep.writeln('| kovariat | kuat | lemah |\n|---|---|---|');
      final st = t80.where((d) => d.strong).toList(), wk = t80.where((d) => !d.strong).toList();
      rep.writeln('| n | ${st.length} | ${wk.length} |');
      rep.writeln('| % bull | ${pc(st.where((d) => d.e.bull).length, st.length)} | ${pc(wk.where((d) => d.e.bull).length, wk.length)} |');
      for (final k in ['INIT', 'BOS', 'CHoCH']) {
        rep.writeln('| % $k | ${pc(st.where((d) => d.kind == k).length, st.length)} | ${pc(wk.where((d) => d.kind == k).length, wk.length)} |');
      }
      for (final k in ['Asia', 'Eropa', 'AS', 'Lain']) {
        rep.writeln('| % sesi sentuh $k (UTC) | ${pc(st.where((d) => d.sess == k).length, st.length)} | ${pc(wk.where((d) => d.sess == k).length, wk.length)} |');
      }
      rep.writeln('| median tinggi zona ÷ ATR | ${f(med(st.map((d) => d.zoneAtr).toList()))} | ${f(med(wk.map((d) => d.zoneAtr).toList()))} |');
      rep.writeln('| median umur sentuh (candle) | ${f(med(st.map((d) => (d.e.touchIdx - d.e.brkIdx).toDouble()).toList()), 0)} | ${f(med(wk.map((d) => (d.e.touchIdx - d.e.brkIdx).toDouble()).toList()), 0)} |');

      // sensitivitas penjarangan (ukuran kelompok saja)
      final tb = back(thinBwd(pool.map((d) => d.e).toList(), _gap));
      final shares = <double>[], sizes = <int>[], weakN = <int>[];
      for (var s = 0; s < 200; s++) {
        final r = randThin(pool, 20261212 + s);
        sizes.add(r.length);
        weakN.add(r.where((d) => !d.strong).length);
        shares.add(r.where((d) => d.strong).length / r.length);
      }
      shares.sort();
      weakN.sort();
      sizes.sort();
      rep.writeln('\nUkuran kelompok menurut metode penjarangan (kuat/lemah): utama ${st.length}/${wk.length}; jarak 81 ${t81.where((d) => d.strong).length}/${t81.where((d) => !d.strong).length}; '
          'dari akhir ${tb.where((d) => d.strong).length}/${tb.where((d) => !d.strong).length}; 200 seed acak: n ${sizes.first}–${sizes.last}, lemah ${weakN.first}–${weakN.last}, '
          'porsi kuat P2,5=${f(shares[5], 3)}, median=${f(shares[100], 3)}, P97,5=${f(shares[194], 3)}.\n');
      // ---- CSV ----
      for (final d in ds) {
        final e = d.e;
        csv.writeln('$code,${e.id},${e.fromIdx},${e.brkIdx},${e.touchIdx},${e.bull ? 1 : 0},${d.kind},${_grp[d.g]},${d.md.bodyAtr},${d.md.bodyRatio},${d.md.atrPrev},${d.md.validity},${d.zoneAtr},'
            '${e.touched ? 1 : 0},${e.a1 ? 1 : 0},${d.s1 ? 1 : 0},${d.sensor ? 1 : 0},${d.pool ? 1 : 0},${d.t80 ? 1 : 0},${d.t81 ? 1 : 0}');
      }
      // duplikasi di sampel utama
      final tsel = t80.map((d) => d.e.touchIdx).toList()..sort();
      for (var i = 1; i < tsel.length; i++) {
        if (tsel[i] - tsel[i - 1] < _gap) fails.add('$code: jarak < $_gap di sampel utama');
      }
      sampleByInstr[code] = t80;
      weeksByInstr[code] = [for (final d in t80) weekOf(a[d.e.touchIdx + 1].t.millisecondsSinceEpoch)];
    }

    // ---- MDE ----
    rep.writeln('\n## Estimasi MDE (dari ukuran kelompok aktual; ASUMSI σ=1,3R, ρ=0,05, α=0,05 dua sisi, daya 80%; bukan hasil)\n');
    rep.writeln('| sampel | kuat | lemah | pekan unik | event/pekan | MDE (R) |\n|---|---|---|---|---|---|');
    double? pooledMde;
    int pooledN = 0;
    double pooledShare = 0.5;
    final allWeeks = <int>{};
    var allStrong = 0, allWeak = 0;
    for (final c in ['XAUUSD', 'BTCUSD']) {
      final xs = sampleByInstr[c]!;
      final s = xs.where((d) => d.strong).length, w = xs.length - s;
      final wk = weeksByInstr[c]!.toSet();
      allWeeks.addAll(wk);
      allStrong += s;
      allWeak += w;
      rep.writeln('| $c | $s | $w | ${wk.length} | ${f(xs.length / wk.length, 1)} | ${s == 0 || w == 0 ? '-' : f(mdeOf(s, w, xs.length / wk.length))} |');
    }
    if (allStrong > 0 && allWeak > 0) {
      pooledN = allStrong + allWeak;
      pooledShare = allStrong / pooledN;
      pooledMde = mdeOf(allStrong, allWeak, pooledN / allWeeks.length);
      rep.writeln('| XAU+BTC gabungan | $allStrong | $allWeak | ${allWeeks.length} | ${f(pooledN / allWeeks.length, 1)} | ${f(pooledMde)} |');
    }
    // akrual untuk Opsi B (data baru): laju per pekan kalender
    final cal = <int>[...weeksByInstr['XAUUSD']!, ...weeksByInstr['BTCUSD']!];
    final span = cal.reduce((p, q) => math.max(p, q)) - cal.reduce((p, q) => math.min(p, q)) + 1;
    final rate = pooledN / span;
    rep.writeln('\nAkrual (Opsi B: data baru setelah pembekuan 2026-12-12): sampel gabungan ≈ ${f(rate, 1)} event independen/pekan kalender (n=$pooledN pada $span pekan), porsi kuat ${f(pooledShare, 2)}. '
        'Asumsi laju sama pada data baru (belum tentu).');
    for (final target in [0.5, 0.4, 0.3]) {
      var w = 1;
      while (w < 2000) {
        final nn = rate * w;
        final a1 = (nn * pooledShare).round(), b1 = (nn * (1 - pooledShare)).round();
        if (a1 > 1 && b1 > 1 && mdeOf(a1, b1, nn / w) <= target) break;
        w++;
      }
      rep.writeln('- MDE ≤ ${target}R membutuhkan ± $w pekan (≈ ${f(w / 4.345, 1)} bulan) data baru, di bawah asumsi di atas.');
    }

    rep.writeln('\n## Pelanggaran validasi\n\n${fails.isEmpty ? 'Tidak ada.' : fails.map((x) => '- $x').join('\n')}');
    if (truncated) rep.writeln('\n**Dipotong oleh batas waktu.**');
    rep.writeln('\nTidak ada outcome trading yang dibaca atau dihitung. Data H2 bukan OOS independen untuk H3 (Opsi B dipilih).');
    Directory('h2_out6').createSync(recursive: true);
    File('h2_out6/report_H3_1.md').writeAsStringSync(rep.toString());
    File('h2_out6/events_h3.csv').writeAsStringSync(csv.toString());
    // ignore: avoid_print
    print('H3.1 selesai: pelanggaran=${fails.length}');
    expect(fails, isEmpty, reason: fails.take(5).join('; '));
  }, timeout: const Timeout(Duration(minutes: 110)));
}
