// Simulasi observasi Model A/B/C. Murni penelitian: tidak ada order, tidak ada koneksi MT5/Deriv.
// Asumsi (sengaja konservatif, ditampilkan di UI): tanpa spread/slippage; bila SL dan TP tersentuh pada candle yang sama -> SL (kecuali M1 menunjukkan urutan);
// candle pengisian hanya dievaluasi untuk SL.
import 'dart:math' as math;
import '../data.dart' show Candle, contractSize;
import 'obs_types.dart';

/// Sesi (UTC): Asia 00-07, London 07-13, New York 13-22, selain itu Lainnya.
String obsSession(DateTime t) {
  final h = t.toUtc().hour;
  if (h < 7) return 'Asia';
  if (h < 13) return 'London';
  if (h < 22) return 'New York';
  return 'Lainnya';
}

String? _firstHit(List<Candle>? m1, DateTime t0, bool bull, double sl, double tp) {
  if (m1 == null || m1.isEmpty) return null;
  final t1 = t0.add(const Duration(minutes: 5));
  var any = false;
  for (final c in m1) {
    if (c.t.isBefore(t0) || !c.t.isBefore(t1)) continue;
    any = true;
    final hitSl = bull ? c.l <= sl : c.h >= sl;
    final hitTp = bull ? c.h >= tp : c.l <= tp;
    if (hitSl) return 'sl'; // SL dan TP pada M1 yang sama -> SL (konservatif)
    if (hitTp) return 'tp';
  }
  return any ? null : null;
}

ObsModelSim simulateModel({
  required String model,
  required String code,
  required bool bull,
  required double proximal,
  required double distal,
  double? sweepExtreme,
  required double atr5,
  required double atr15,
  required ObsParams p,
  required List<Candle> d5,
  required int readyIdx,
  List<Candle>? m1,
}) {
  if (model == 'C' && sweepExtreme == null) return ObsModelSim('C', note: 'N/A: tanpa sweep');
  final entry = model == 'B' ? (proximal + distal) / 2 : proximal;
  final buf = p.bufM5 * atr5 + p.bufM15 * atr15;
  final base = model == 'C' ? (bull ? math.min(distal, sweepExtreme!) : math.max(distal, sweepExtreme!)) : distal;
  final sl = bull ? base - buf : base + buf;
  final dist = (entry - sl).abs();
  if (!(dist > 0) || dist.isNaN) return ObsModelSim(model, note: 'N/A: jarak SL tidak valid');
  final tp = bull ? entry + p.rr * dist : entry - p.rr * dist;
  final riskUsd = dist * contractSize(code) * p.lot;
  final sim = ObsModelSim(model, entry: entry, sl: sl, tp: tp, slDist: dist, tpDist: (tp - entry).abs(), rr: p.rr, riskUsd: riskUsd);
  final n = d5.length;
  final limit = model == 'C' ? p.cRetest : p.maxFill;
  final lastFill = math.min(n - 1, readyIdx + limit);
  var f = -1;
  for (var k = readyIdx + 1; k <= lastFill; k++) {
    final c = d5[k];
    if (bull ? c.l <= entry : c.h >= entry) {
      f = k;
      break;
    }
    if (bull ? c.c < distal : c.c > distal) {
      sim.outcome = ObsOutcome.noFill;
      sim.note = 'zona gugur (close melewati distal) sebelum terisi';
      return sim;
    }
  }
  if (f < 0) {
    if (readyIdx + limit <= n - 1) {
      sim.outcome = ObsOutcome.noFill;
      sim.note = 'tidak terisi dalam $limit candle';
    } else {
      sim.note = 'menunggu harga kembali ke entry';
    }
    return sim;
  }
  sim.fillT = d5[f].t;
  final fc = d5[f];
  var mfe = 0.0, mae = 0.0;
  double adverse(Candle c) => bull ? (entry - c.l) / dist : (c.h - entry) / dist;
  double favor(Candle c) => bull ? (c.h - entry) / dist : (entry - c.l) / dist;
  mae = math.max(mae, adverse(fc));
  if (bull ? fc.l <= sl : fc.h >= sl) {
    sim.outcome = ObsOutcome.sl;
    sim.r = -1.0;
    sim.mfe = 0;
    sim.mae = math.max(1.0, mae);
    sim.exitT = fc.t;
    sim.note = 'SL tersentuh pada candle pengisian (konservatif)';
    return sim;
  }
  final lastHold = math.min(n - 1, f + p.maxHold);
  for (var k = f + 1; k <= lastHold; k++) {
    final c = d5[k];
    final hitSl = bull ? c.l <= sl : c.h >= sl;
    final hitTp = bull ? c.h >= tp : c.l <= tp;
    if (hitSl || hitTp) {
      var res = hitSl ? 'sl' : 'tp';
      if (hitSl && hitTp) {
        final m = _firstHit(m1, c.t, bull, sl, tp);
        res = m ?? 'sl';
        sim.note = m == null ? 'SL dan TP pada candle yang sama -> SL (konservatif)' : 'urutan SL/TP ditentukan dari M1';
      }
      mae = math.max(mae, adverse(c));
      mfe = math.max(mfe, favor(c));
      if (res == 'sl') {
        sim.outcome = ObsOutcome.sl;
        sim.r = -1.0;
        mae = math.max(mae, 1.0);
      } else {
        sim.outcome = ObsOutcome.tp;
        sim.r = p.rr;
        mfe = math.max(mfe, p.rr);
      }
      sim.exitT = c.t;
      sim.mfe = mfe;
      sim.mae = mae;
      return sim;
    }
    mae = math.max(mae, adverse(c));
    mfe = math.max(mfe, favor(c));
  }
  sim.mfe = mfe;
  sim.mae = mae;
  if (f + p.maxHold <= n - 1) {
    final c = d5[f + p.maxHold];
    sim.outcome = ObsOutcome.expired;
    sim.r = bull ? (c.c - entry) / dist : (entry - c.c) / dist;
    sim.exitT = c.t;
    sim.note = 'batas waktu ${p.maxHold} candle: hasil = close pada batas waktu';
  } else {
    sim.note = 'posisi simulasi masih berjalan';
  }
  return sim;
}
