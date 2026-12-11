// Hybrid AI – Tahap 2: adapter READ-ONLY. Hanya MENYALIN nilai dari objek yang sudah dihitung mesin teknikal.
// Tidak memanggil analyzeSmc / Indicators / recommend / evaluateSetup / decide, tidak mengubah objek sumber, tidak membuat skor atau status BUY/SELL.
import 'dart:math' as math;
import '../data.dart';
import '../decision.dart';
import '../indicators.dart';
import '../mtf.dart';
import '../smc.dart';
import '../theories.dart';
import 'ai_models.dart';

/// [d] = candle analisis (candle close; hasil closedOnly yang sama dengan yang dipakai [sm]/[ind]).
/// [now] hanya untuk generated_at dan uji kesegaran; bila null dipakai waktu sekarang.
AiSnapshot buildAiSnapshot({
  required String code,
  required String iv,
  required List<Candle> d,
  required Indicators? ind,
  required Smc? sm,
  SetupEval? eval,
  Decision? decision,
  Reco? reco,
  String dataSource = 'Deriv',
  DateTime? now,
  int maxAgeIntervals = 2,
  int maxZones = 8,
  int maxBreaks = 5,
  int maxSweeps = 5,
}) {
  final gen = (now ?? DateTime.now()).toUtc();
  final issues = <String>[];
  var invalid = false, stale = false, partial = false;
  void bad(String m) {
    issues.add(m);
    invalid = true;
  }

  // ---- validasi candle ----
  final n = d.length;
  AiCandle? last;
  DateTime candleTs = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  if (n == 0) {
    bad('tidak ada candle');
  } else {
    for (var i = 0; i < n; i++) {
      final c = d[i];
      if (c.o.isNaN || c.h.isNaN || c.l.isNaN || c.c.isNaN || c.o.isInfinite || c.h.isInfinite || c.l.isInfinite || c.c.isInfinite) {
        bad('OHLC tidak lengkap/NaN pada indeks $i');
        break;
      }
      if (c.o <= 0 || c.h <= 0 || c.l <= 0 || c.c <= 0) {
        bad('OHLC tidak positif pada indeks $i');
        break;
      }
      if (c.h < c.l || c.h < math.max(c.o, c.c) || c.l > math.min(c.o, c.c)) {
        bad('OHLC tidak konsisten (high/low) pada indeks $i');
        break;
      }
      if (i > 0 && !c.t.isAfter(d[i - 1].t)) {
        bad('timestamp tidak naik pada indeks $i');
        break;
      }
    }
    final lc = d.last;
    candleTs = lc.t.toUtc();
    last = AiCandle(candleTs, lc.o, lc.h, lc.l, lc.c);
    final dur = ivDur(iv);
    final end = candleTs.add(dur);
    if (candleTs.isAfter(gen)) {
      bad('candle terakhir bertanggal di masa depan');
    } else if (end.isAfter(gen)) {
      partial = true;
      issues.add('candle terakhir belum selesai');
    } else if (gen.difference(end) > dur * maxAgeIntervals) {
      stale = true;
      issues.add('data lama: candle terakhir selesai ${gen.difference(end).inMinutes} menit lalu (batas ${(dur * maxAgeIntervals).inMinutes} menit; pasar bisa tutup)');
    }
  }
  if (n > 0 && n < 100) {
    partial = true;
    issues.add('candle kurang dari 100 ($n)');
  }

  // ---- indikator: hanya nilai terakhir yang sudah dihitung, bila selaras dengan candle ----
  AiIndicators? ai;
  if (ind == null) {
    partial = true;
    issues.add('indikator tidak tersedia');
  } else if (ind.d.length != n || n == 0) {
    partial = true;
    issues.add('indikator tidak selaras dengan candle (${ind.d.length} vs $n)');
  } else {
    double? v(List<double> a) => a.length == n && !a[n - 1].isNaN && !a[n - 1].isInfinite ? a[n - 1] : null;
    ai = AiIndicators(
      ma5: v(ind.ma5), ma10: v(ind.ma10), ma20: v(ind.ma20), rsi: v(ind.rsi), macd: v(ind.macd), macdSig: v(ind.macdSig),
      macdHist: v(ind.macdHist), bbUp: v(ind.bbUp), bbMid: v(ind.bbMid), bbLow: v(ind.bbLow), atr: v(ind.atr),
    );
    if (ai.rsi == null || ai.macd == null || ai.ma20 == null || ai.atr == null) {
      partial = true;
      issues.add('sebagian nilai indikator belum tersedia');
    }
  }

  // ---- struktur SMC ----
  DateTime? at(int i) => i >= 0 && i < n ? d[i].t.toUtc() : null;
  var zones = <AiZone>[];
  var zonesTotal = 0;
  var breaks = <AiBreak>[];
  var sweeps = <AiSweep>[];
  var eqs = <AiEq>[];
  AiSetupRef? setup;
  if (sm == null) {
    bad('analisis SMC tidak tersedia');
  } else {
    final live = sm.live;
    zonesTotal = live.length;
    final p = sm.price;
    final near = [...live]..sort((a, b) => ((a.lo + a.hi) / 2 - p).abs().compareTo(((b.lo + b.hi) / 2 - p).abs()));
    zones = [for (final z in near.take(maxZones)) AiZone(z.kind, z.bull, z.lo, z.hi, z.touches, z.status.name, at(z.from))];
    final bs = sm.breaks.length > maxBreaks ? sm.breaks.sublist(sm.breaks.length - maxBreaks) : sm.breaks;
    breaks = [for (final b in bs) AiBreak(b.typeName, b.bull, b.p, at(b.to))];
    final sw = sm.sweepEvents;
    final sws = sw.length > maxSweeps ? sw.sublist(sw.length - maxSweeps) : sw;
    sweeps = [for (final e in sws) AiSweep(e.id, e.high, e.level, e.kind.name, at(e.eventIdx), at(e.confirmedAt))];
    eqs = [for (final e in sm.eqActive) AiEq(e.id, e.high, e.level)];
    final su = sm.setup;
    if (su != null) setup = AiSetupRef(su.buy, su.ref, su.lo, su.hi, su.entry, su.sl, su.tp1, su.tp2, su.rr, su.inZone, su.fresh, su.note);
  }

  // ---- evaluasi/keputusan/rekomendasi existing: salin apa adanya; tidak ada = null (tidak diisi nilai bawaan) ----
  AiEvalRef? ev;
  if (eval == null) {
    partial = true;
    issues.add('evaluasi setup (SetupEval) tidak tersedia');
  } else {
    ev = AiEvalRef(
      eval.status, eval.score, eval.label,
      [for (final h in eval.htf) AiHtf(h.iv, h.trend, h.ema, h.ranging)],
      eval.ltfIv, eval.ltfOk,
      [for (final c in eval.checks) AiCheck(c.name, c.ok, c.detail)],
      List<String>.of(eval.notes),
    );
  }
  AiDecisionRef? dc;
  if (decision == null) {
    partial = true;
    issues.add('keputusan existing (Decision) tidak tersedia');
  } else {
    dc = AiDecisionRef(decision.label, decision.why, decision.level, List<String>.of(decision.cautions));
  }
  AiRecoRef? rc;
  if (reco != null) {
    rc = AiRecoRef(reco.price, reco.buyLow, reco.buyHigh, reco.ideal, reco.stop, reco.t1, reco.t2, reco.rr, reco.score, reco.total, reco.verdict);
  }

  final validity = invalid ? AiValidity.invalid : (stale ? AiValidity.stale : (partial ? AiValidity.partial : AiValidity.valid));
  double? fin(double? x) => x == null || x.isNaN || x.isInfinite ? null : x;

  final proto = AiSnapshot(
    snapshotId: '',
    instrument: code,
    timeframe: iv,
    dataSource: dataSource,
    calculationVersion: aiCalcVersion,
    candleTimestamp: candleTs,
    generatedAt: gen,
    validity: validity,
    issues: List<String>.unmodifiable(issues),
    candleCount: n,
    lastCandle: last,
    indicators: ai,
    trend: sm?.trend,
    trendMajor: sm?.trendMajor,
    price: sm == null ? null : fin(sm.price),
    atr: sm == null ? null : fin(sm.atr),
    pd: fin(sm?.pd),
    eq: fin(sm?.eq),
    rangeHi: fin(sm?.rangeHi),
    rangeLo: fin(sm?.rangeLo),
    zones: zones,
    zonesTotal: zonesTotal,
    breaks: breaks,
    sweeps: sweeps,
    eqActive: eqs,
    setup: setup,
    eval: ev,
    decision: dc,
    reco: rc,
  );
  return AiSnapshot(
    snapshotId: _id(proto),
    instrument: proto.instrument,
    timeframe: proto.timeframe,
    dataSource: proto.dataSource,
    calculationVersion: proto.calculationVersion,
    candleTimestamp: proto.candleTimestamp,
    generatedAt: proto.generatedAt,
    validity: proto.validity,
    issues: proto.issues,
    candleCount: proto.candleCount,
    lastCandle: proto.lastCandle,
    indicators: proto.indicators,
    trend: proto.trend,
    trendMajor: proto.trendMajor,
    price: proto.price,
    atr: proto.atr,
    pd: proto.pd,
    eq: proto.eq,
    rangeHi: proto.rangeHi,
    rangeLo: proto.rangeLo,
    zones: proto.zones,
    zonesTotal: proto.zonesTotal,
    breaks: proto.breaks,
    sweeps: proto.sweeps,
    eqActive: proto.eqActive,
    setup: proto.setup,
    eval: proto.eval,
    decision: proto.decision,
    reco: proto.reco,
  );
}

/// ID deterministik dari ISI data (tanpa generated_at): instrumen|TF|candle|hash FNV-1a 64-bit (dipotong 32 bit tampilan).
String _id(AiSnapshot s) {
  final str = s.toJsonStringContentOnly();
  var h = 0x811c9dc5; // FNV-1a 32-bit
  for (final u in str.codeUnits) {
    h ^= u;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return '${s.instrument}|${s.timeframe}|${s.candleTimestamp.millisecondsSinceEpoch}|${h.toRadixString(16).padLeft(8, '0')}';
}
