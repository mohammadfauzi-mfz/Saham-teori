// H3: simulasi outcome, OLS 10 kolom, dan bootstrap blok pekan dengan aturan replikasi tidak valid (preregistrasi bagian 5, 6, 8, 8A).
// PERANGKAT INI TIDAK BOLEH dipakai pada data riil sebelum persetujuan eksplisit; hanya diuji dengan fixture mainan.
// Berkas ini TIDAK diimpor oleh skrip monitoring/freeze.
import 'dart:math' as math;
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart' show atrAtIndex;
import 'h3_events.dart';

/// Biaya ASUMSI (satuan harga, pulang-pergi, sekali per trade): tanpa/rendah/sedang(primer)/tinggi.
const h3Costs = {
  'XAUUSD': [0.0, 0.20, 0.50, 1.00],
  'BTCUSD': [0.0, 5.0, 15.0, 40.0],
};
const h3CostIndexPrimary = 2;

class TradeSim {
  final int dir;
  final double entry, risk;
  final bool gap8; // jendela [touchIdx, touchIdx+80] memuat jeda > 8 jam
  // indeks 0 = horizon 80, 1 = horizon 24
  final gross = [0.0, 0.0], grossCap = [0.0, 0.0], mfe = [0.0, 0.0], mae = [0.0, 0.0];
  final type = ['T', 'T']; // W / L / T
  final gapExit = [false, false], sameCandle = [false, false];
  TradeSim(this.dir, this.entry, this.risk, this.gap8);
  double net(int h, double cost) => gross[h] - cost / risk;
  double netCap(int h, double cost) => grossCap[h] - cost / risk;
}

bool windowHasGapOver8h(List<Candle> a, int from, int to, int stepS) {
  for (var i = from + 1; i <= to; i++) {
    final d = (a[i].t.millisecondsSinceEpoch - a[i - 1].t.millisecondsSinceEpoch) ~/ 1000;
    if (d > stepS && (d - stepS) / 3600 > 8) return true;
  }
  return false;
}

/// Entri open candle touchIdx+1; SL = tepi jauh OB ∓ 1,0×ATR14 (candle sentuhan); TP = 2R; SL didahulukan; gap diisi di open aktual (tanpa cap -1R);
/// timeout = close candle touchIdx+H. Horizon 24 = trade yang sama dipotong.
TradeSim simulateTrade(List<Candle> a, H3Event e) {
  final t = e.touchIdx, t1 = t + 1;
  final atr = atrAtIndex(a, t);
  final long = e.bull;
  final dir = long ? 1 : -1;
  final entry = a[t1].o;
  final sl = long ? e.lo - atr : e.hi + atr;
  final risk = (entry - sl).abs();
  final tp = entry + dir * 2 * risk;
  final tr = TradeSim(dir, entry, risk, windowHasGapOver8h(a, t, t + h3Hor, 900));
  for (var hi = 0; hi < 2; hi++) {
    final h = hi == 0 ? h3Hor : 24;
    var mfe = 0.0, mae = 0.0, done = false;
    for (var j = t1; j <= t + h; j++) {
      final c = a[j];
      final gSL = j > t1 && (long ? c.o <= sl : c.o >= sl);
      final gTP = j > t1 && (long ? c.o >= tp : c.o <= tp);
      if (gSL || gTP) {
        final r = (c.o - entry) * dir / risk;
        mfe = math.max(mfe, r);
        mae = math.max(mae, -r);
        tr.gross[hi] = r;
        tr.grossCap[hi] = gTP ? 2.0 : -1.0;
        tr.type[hi] = gTP ? 'W' : 'L';
        tr.gapExit[hi] = true;
        done = true;
        break;
      }
      mfe = math.max(mfe, long ? (c.h - entry) / risk : (entry - c.l) / risk);
      mae = math.max(mae, long ? (entry - c.l) / risk : (c.h - entry) / risk);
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
      final r = (a[t + h].c - entry) * dir / risk;
      tr.gross[hi] = r;
      tr.grossCap[hi] = r;
    }
    tr.mfe[hi] = mfe;
    tr.mae[hi] = mae;
  }
  return tr;
}

// ------------------------------------------------------------------ baris regresi

/// Satu trade untuk estimator. Kovariat dihitung dari candle (tanpa outcome); y = R bersih.
class TradeRow {
  final int instr; // 0 XAUUSD, 1 BTCUSD
  final bool strong, bull, choch;
  final int sess; // 0 Asia 00-07, 1 Eropa 07-13, 2 AS 13-21, 3 Lain
  final double zone, vol, lnBody; // ln(tinggi zona/ATR14(brk-1)), ln(ATR14(brk-1)/rata2 range100), ln(max(bodyAtr,0.05))
  final int week;
  final double y;
  const TradeRow(this.instr, this.strong, this.bull, this.choch, this.sess, this.zone, this.vol, this.lnBody, this.week, this.y);
}

int sessionOf(int ms) {
  final h = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).hour;
  return h < 7 ? 0 : (h < 13 ? 1 : (h < 21 ? 2 : 3));
}

TradeRow rowFor(List<Candle> a, H3Event e, double y) {
  final i = e.brkIdx, i0 = math.max(0, i - 100);
  var rs = 0.0;
  for (var j = i0; j < i; j++) {
    rs += a[j].h - a[j].l;
  }
  final meanRange = rs / math.max(1, i - i0);
  return TradeRow(e.code == 'BTCUSD' ? 1 : 0, e.md.strong, e.bull, e.kind == 'CHoCH', sessionOf(a[e.touchIdx].t.millisecondsSinceEpoch),
      math.log((e.hi - e.lo) / e.md.atrPrev), math.log(e.md.atrPrev / meanRange), math.log(math.max(e.md.bodyAtr, 0.05)),
      weekOf(a[e.touchIdx + 1].t.millisecondsSinceEpoch), y);
}

// ------------------------------------------------------------------ OLS (QR Householder)

/// OLS dengan dekomposisi QR. Mengembalikan null bila matriks tidak berpangkat penuh (toleransi relatif 1e-8) atau n <= p.
List<double>? olsFit(List<List<double>> x, List<double> y) {
  final n = x.length;
  if (n == 0) return null;
  final p = x[0].length;
  if (n <= p) return null;
  final a = [for (final r in x) List<double>.from(r)];
  final b = List<double>.from(y);
  final scale = List<double>.generate(p, (j) {
    var s = 0.0;
    for (var i = 0; i < n; i++) {
      s += a[i][j] * a[i][j];
    }
    return math.sqrt(s);
  });
  for (var k = 0; k < p; k++) {
    var norm = 0.0;
    for (var i = k; i < n; i++) {
      norm += a[i][k] * a[i][k];
    }
    norm = math.sqrt(norm);
    if (!norm.isFinite || norm <= 1e-8 * math.max(scale[k], 1e-300)) return null;
    final alpha = a[k][k] > 0 ? -norm : norm;
    final v = List<double>.generate(n - k, (i) => a[k + i][k]);
    v[0] -= alpha;
    var vn = 0.0;
    for (final e in v) {
      vn += e * e;
    }
    for (var j = k; j < p; j++) {
      var dot = 0.0;
      for (var i = 0; i < v.length; i++) {
        dot += v[i] * a[k + i][j];
      }
      final f = 2 * dot / vn;
      for (var i = 0; i < v.length; i++) {
        a[k + i][j] -= f * v[i];
      }
    }
    var dot = 0.0;
    for (var i = 0; i < v.length; i++) {
      dot += v[i] * b[k + i];
    }
    final f = 2 * dot / vn;
    for (var i = 0; i < v.length; i++) {
      b[k + i] -= f * v[i];
    }
  }
  final beta = List<double>.filled(p, 0);
  for (var j = p - 1; j >= 0; j--) {
    var s = b[j];
    for (var m = j + 1; m < p; m++) {
      s -= a[j][m] * beta[m];
    }
    if (a[j][j].abs() <= 1e-12) return null;
    beta[j] = s / a[j][j];
  }
  return beta;
}

enum ModelKind { strong, body }

/// Standardisasi kovariat kontinu: rata-rata/SD dari SAMPEL AKHIR (tanpa outcome), tetap selama bootstrap.
class Stdz {
  final double zMean, zSd, vMean, vSd;
  const Stdz(this.zMean, this.zSd, this.vMean, this.vSd);
  static Stdz fit(List<TradeRow> r) {
    double m(double Function(TradeRow) f) => r.fold<double>(0, (p, e) => p + f(e)) / r.length;
    double sd(double Function(TradeRow) f, double mu) => math.sqrt(r.fold<double>(0, (p, e) => p + (f(e) - mu) * (f(e) - mu)) / math.max(1, r.length - 1));
    final zm = m((e) => e.zone), vm = m((e) => e.vol);
    return Stdz(zm, sd((e) => e.zone, zm), vm, sd((e) => e.vol, vm));
  }
}

/// Satu spesifikasi model, 10 kolom: intercept, kunci (kuat 0/1 atau ln bodyAtr), instrumen, arah, CHoCH, Asia, Eropa, AS (ref: Lain), zona z, vol z.
const h3ModelColumns = 10;
List<double> designRow(TradeRow r, Stdz s, ModelKind m) => [
      1.0,
      m == ModelKind.strong ? (r.strong ? 1.0 : 0.0) : r.lnBody,
      r.instr.toDouble(),
      r.bull ? 1.0 : 0.0,
      r.choch ? 1.0 : 0.0,
      r.sess == 0 ? 1.0 : 0.0,
      r.sess == 1 ? 1.0 : 0.0,
      r.sess == 2 ? 1.0 : 0.0,
      s.zSd > 0 ? (r.zone - s.zMean) / s.zSd : 0.0,
      s.vSd > 0 ? (r.vol - s.vMean) / s.vSd : 0.0,
    ];

/// Indikator biner yang harus bervariasi pada undian (kolom 1 hanya bila model `strong`).
bool binariesVary(List<List<double>> x, ModelKind m) {
  final cols = <int>[if (m == ModelKind.strong) 1, 2, 3, 4, 5, 6, 7];
  for (final c in cols) {
    var has0 = false, has1 = false;
    for (final r in x) {
      if (r[c] == 0.0) {
        has0 = true;
      } else {
        has1 = true;
      }
      if (has0 && has1) break;
    }
    if (!(has0 && has1)) return false;
  }
  return true;
}

// ------------------------------------------------------------------ estimator primer (stratifikasi per instrumen)

/// Δ = Σ_s w_s (mean kuat_s − mean weak_s), w_s = n_s / N dari [weightsFrom]. Null bila suatu stratum kehilangan satu kelompok.
double? stratifiedDiff(List<TradeRow> rows, List<double> w) {
  var d = 0.0;
  for (var s = 0; s < 2; s++) {
    var sa = 0.0, sb = 0.0;
    var na = 0, nb = 0;
    for (final r in rows) {
      if (r.instr != s) continue;
      if (r.strong) {
        sa += r.y;
        na++;
      } else {
        sb += r.y;
        nb++;
      }
    }
    if (na == 0 || nb == 0) return null;
    d += w[s] * (sa / na - sb / nb);
  }
  return d;
}

List<double> stratumWeights(List<TradeRow> rows) {
  final n0 = rows.where((r) => r.instr == 0).length, n1 = rows.length - n0;
  return [n0 / rows.length, n1 / rows.length];
}

// ------------------------------------------------------------------ bootstrap

class BootEst {
  final String name;
  final double? point, lo, hi, p;
  final int valid, failed, blocks;
  final Map<String, int> reasons;
  final String? note; // mis. 'tidak dapat diestimasi: ...'
  const BootEst(this.name, this.point, this.lo, this.hi, this.p, this.valid, this.failed, this.blocks, this.reasons, this.note);
  bool get estimable => lo != null;
  String describe() => '$name: titik=${point == null ? 'NA' : point!.toStringAsFixed(3)} '
      '${estimable ? 'CI95=[${lo!.toStringAsFixed(3)}; ${hi!.toStringAsFixed(3)}] p=${p!.toStringAsFixed(3)}' : 'CI TIDAK DAPAT DIESTIMASI'} '
      'valid=$valid gagal=$failed blok=$blocks alasan=$reasons${note == null ? '' : ' catatan=$note'}';
}

class BootResult {
  final BootEst primary, adjusted, body;
  const BootResult(this.primary, this.adjusted, this.body);
}

double _pct(List<double> s, double q) => s[((s.length - 1) * q).round()];

/// Tepat [reps] undian blok pekan (bersama kedua instrumen), seed tetap. Replikasi tidak valid dibuang dan TIDAK diganti.
/// CI hanya bila replikasi valid >= [minValid] dan blok >= [minBlocks]; selain itu "tidak dapat diestimasi".
BootResult bootstrapH3(List<TradeRow> rows, {int reps = 10000, int seed = 20270115, int minValid = 9500, int minBlocks = 12}) {
  final weeks = rows.map((r) => r.week).toSet().toList()..sort();
  final B = weeks.length;
  final byWeek = <int, List<int>>{};
  for (var i = 0; i < rows.length; i++) {
    byWeek.putIfAbsent(rows[i].week, () => []).add(i);
  }
  final groups = [for (final w in weeks) byWeek[w]!];
  final std = Stdz.fit(rows), w = stratumWeights(rows);
  final xS = [for (final r in rows) designRow(r, std, ModelKind.strong)];
  final xB = [for (final r in rows) designRow(r, std, ModelKind.body)];
  final ys = [for (final r in rows) r.y];
  List<List<double>> pick(List<List<double>> x, List<int> idx) => [for (final i in idx) x[i]];

  double? pointPrimary = stratifiedDiff(rows, w);
  double? fullCoef(List<List<double>> x, ModelKind m) {
    if (!binariesVary(x, m)) return null;
    return olsFit(x, ys)?[1];
  }

  final pointAdj = fullCoef(xS, ModelKind.strong), pointBody = fullCoef(xB, ModelKind.body);
  final dP = <double>[], dA = <double>[], dB = <double>[];
  final rP = <String, int>{}, rA = <String, int>{}, rB = <String, int>{};
  void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
  final rnd = math.Random(seed);
  if (B >= minBlocks) {
    for (var rep = 0; rep < reps; rep++) {
      final idx = <int>[];
      for (var k = 0; k < B; k++) {
        idx.addAll(groups[rnd.nextInt(B)]);
      }
      final sub = [for (final i in idx) rows[i]];
      // primer
      final dp = stratifiedDiff(sub, w);
      if (dp == null) {
        bump(rP, 'stratum_hilang_kelompok');
      } else {
        dP.add(dp);
      }
      // model penyesuaian (kuat)
      if (pointAdj != null) {
        final x = pick(xS, idx);
        if (!binariesVary(x, ModelKind.strong)) {
          bump(rA, 'kategori_konstan');
        } else {
          final beta = olsFit(x, [for (final i in idx) ys[i]]);
          if (beta == null) {
            bump(rA, 'rank_deficient');
          } else {
            dA.add(beta[1]);
          }
        }
      }
      // model S1 (ln bodyAtr)
      if (pointBody != null) {
        final x = pick(xB, idx);
        if (!binariesVary(x, ModelKind.body)) {
          bump(rB, 'kategori_konstan');
        } else {
          final beta = olsFit(x, [for (final i in idx) ys[i]]);
          if (beta == null) {
            bump(rB, 'rank_deficient');
          } else {
            dB.add(beta[1]);
          }
        }
      }
    }
  }
  BootEst make(String name, double? point, List<double> d, Map<String, int> reasons, {required bool skipped}) {
    if (B < minBlocks) return BootEst(name, point, null, null, null, 0, 0, B, reasons, 'blok < $minBlocks');
    if (point == null || skipped) return BootEst(name, point, null, null, null, 0, 0, B, reasons, 'sampel penuh tidak dapat diestimasi (stratum/kategori/pangkat)');
    final failed = reps - d.length;
    if (d.length < minValid) return BootEst(name, point, null, null, null, d.length, failed, B, reasons, 'replikasi valid < $minValid');
    final s = [...d]..sort();
    final le = s.where((x) => x <= 0).length / s.length, ge = s.where((x) => x >= 0).length / s.length;
    return BootEst(name, point, _pct(s, 0.025), _pct(s, 0.975), math.min(1.0, 2 * math.min(le, ge)), d.length, failed, B, reasons, null);
  }

  return BootResult(
    make('primer (stratifikasi instrumen)', pointPrimary, dP, rP, skipped: false),
    make('penyesuaian (koef. kuat)', pointAdj, dA, rA, skipped: pointAdj == null),
    make('S1 (koef. ln bodyAtr)', pointBody, dB, rB, skipped: pointBody == null),
  );
}
