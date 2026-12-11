// Hybrid AI – Tahap 3: Local Intelligence. HANYA MEMBACA AiSnapshot dan MENJELASKAN kondisi setup.
// Deterministik, tanpa jaringan/API, tanpa fetch, tanpa menghitung ulang indikator/SMC/evaluasi/keputusan.
// Bukan model prediksi. Tidak ada skor baru, tidak ada status BUY/SELL baru, tidak ada level harga baru:
// entry/SL/TP/RR/skor/Decision yang ditampilkan adalah SALINAN data existing (sumber ditandai).
import 'dart:convert';
import '../confluence.dart' show PoolParams; // hanya konstanta jarak "APPROACHING" (1,5 x ATR) yang sudah dipakai fitur Confluence
import 'ai_models.dart';

enum AiTrend { bullish('BULLISH'), bearish('BEARISH'), neutral('NEUTRAL'), unknown('UNKNOWN');
  final String label; const AiTrend(this.label); }
enum AiStructure { bullish('BULLISH STRUCTURE'), bearish('BEARISH STRUCTURE'), undetermined('UNDETERMINED'), unavailable('UNAVAILABLE');
  final String label; const AiStructure(this.label); }
enum AiZoneStatus { noRelevantZone('NO RELEVANT ZONE'), zoneApproaching('ZONE APPROACHING'), insideZone('INSIDE ZONE'),
  zoneRejected('ZONE REJECTED'), zoneInvalidated('ZONE INVALIDATED'), unknown('UNKNOWN');
  final String label; const AiZoneStatus(this.label); }
enum AiMomentum { supportive('SUPPORTIVE'), opposing('OPPOSING'), neutral('NEUTRAL'), unavailable('UNAVAILABLE');
  final String label; const AiMomentum(this.label); }
enum AiBias { bullish, bearish, neutral, unavailable }
enum AiMtf { aligned('ALIGNED'), conflict('CONFLICT'), neutral('NEUTRAL'), unavailable('UNAVAILABLE');
  final String label; const AiMtf(this.label); }
enum AiLtf { met('LTF CONFIRMATION MET (existing)'), notMet('LTF NOT CONFIRMED'), unknown('LTF UNKNOWN');
  final String label; const AiLtf(this.label); }
enum AiSide { bullish, bearish }
enum AiReadiness { noSetupContext('NO SETUP CONTEXT'), areaOfInterest('AREA OF INTEREST'), potentialSetup('POTENTIAL SETUP'),
  confirmationPresent('CONFIRMATION CONTEXT PRESENT'), waitForConfirmation('WAIT FOR CONFIRMATION'),
  incomplete('ANALYSIS INCOMPLETE'), unavailable('ANALYSIS UNAVAILABLE');
  final String label; const AiReadiness(this.label); }
enum AiOverall { complete('COMPLETE'), incomplete('INCOMPLETE'), stale('STALE'), unavailable('ANALYSIS UNAVAILABLE');
  final String label; const AiOverall(this.label); }

/// Salinan referensi existing (bukan perhitungan baru).
class AiLocalRefs {
  final String source; // asal data
  final bool? buy;
  final double? entry, sl, tp1, tp2, rr;
  const AiLocalRefs(this.source, this.buy, this.entry, this.sl, this.tp1, this.tp2, this.rr);
  Map<String, Object?> toJson() => {'source': source, 'buy': buy, 'entry': entry, 'sl': sl, 'tp1': tp1, 'tp2': tp2, 'rr': rr};
}

class AiLocalResult {
  final String instrument, timeframe, snapshotId;
  final DateTime candleTimestamp, generatedAt;
  final AiValidity validity;
  final AiTrend trend;
  final AiStructure structure;
  final AiZoneStatus zone;
  final String? zoneDetail; // zona utama (disalin dari snapshot)
  final AiSide? scenarioSide; // sisi area perhatian (dari zona utama); BUKAN keputusan
  final AiMomentum momentum;
  final AiBias momentumBias;
  final bool momentumStrong;
  final AiMtf mtf;
  final AiLtf ltf;
  final AiReadiness readiness;
  final AiOverall overall;
  final int? existingScore; // SetupEval.score existing (referensi saja)
  final String? existingDecision; // Decision.label existing (referensi saja)
  final AiLocalRefs? existingSetup;
  final List<String> reasons, warnings, missing;

  const AiLocalResult({
    required this.instrument, required this.timeframe, required this.snapshotId, required this.candleTimestamp,
    required this.generatedAt, required this.validity, required this.trend, required this.structure, required this.zone,
    this.zoneDetail, this.scenarioSide, required this.momentum, required this.momentumBias, required this.momentumStrong,
    required this.mtf, required this.ltf, required this.readiness, required this.overall,
    this.existingScore, this.existingDecision, this.existingSetup,
    required this.reasons, required this.warnings, required this.missing,
  });

  Map<String, Object?> toJson() => {
        'instrument': instrument, 'timeframe': timeframe, 'snapshot_id': snapshotId,
        'candle_timestamp': candleTimestamp.millisecondsSinceEpoch, 'generated_at': generatedAt.millisecondsSinceEpoch,
        'data_validity': validity.name, 'trend': trend.label, 'structure': structure.label, 'zone': zone.label,
        'zoneDetail': zoneDetail, 'scenarioSide': scenarioSide?.name, 'momentum': momentum.label, 'momentumBias': momentumBias.name,
        'momentumStrong': momentumStrong, 'mtf': mtf.label, 'ltf': ltf.label, 'readiness': readiness.label, 'overall': overall.label,
        'existingScore': existingScore, 'existingDecision': existingDecision, 'existingSetup': existingSetup?.toJson(),
        'reasons': reasons, 'warnings': warnings, 'missing': missing,
      };
  String toJsonString() => jsonEncode(toJson());
}

bool _fin(double? v) => v != null && !v.isNaN && !v.isInfinite;

AiLocalResult _gated(AiSnapshot s, AiOverall overall, List<String> reasons, List<String> missing) => AiLocalResult(
      instrument: s.instrument, timeframe: s.timeframe, snapshotId: s.snapshotId, candleTimestamp: s.candleTimestamp,
      generatedAt: s.generatedAt, validity: s.validity, trend: AiTrend.unknown, structure: AiStructure.unavailable,
      zone: AiZoneStatus.unknown, momentum: AiMomentum.unavailable, momentumBias: AiBias.unavailable, momentumStrong: false,
      mtf: AiMtf.unavailable, ltf: AiLtf.unknown, readiness: AiReadiness.unavailable, overall: overall,
      reasons: reasons, warnings: const [], missing: missing,
    );

/// Mengevaluasi [s]. Murni: tidak mengubah [s], tidak memakai waktu sekarang, hasil sama untuk input sama.
AiLocalResult evaluateAiLocal(AiSnapshot s) {
  // ---------- Data validation gate ----------
  if (s.validity == AiValidity.invalid) {
    return _gated(s, AiOverall.unavailable, ['Data tidak valid: analisis tidak dilakukan (src: data_validity)'], List.of(s.issues));
  }
  if (s.validity == AiValidity.stale) {
    return _gated(s, AiOverall.stale, ['Data lama (stale): tidak ada kesimpulan kondisi market terkini (src: data_validity)'], List.of(s.issues));
  }
  final lc = s.lastCandle;
  final incons = <String>[];
  if (s.instrument.trim().isEmpty) incons.add('instrumen kosong');
  if (s.timeframe.trim().isEmpty) incons.add('timeframe kosong');
  if (lc == null) {
    incons.add('candle terakhir tidak tersedia');
  } else {
    if (lc.t != s.candleTimestamp) incons.add('candle_timestamp tidak sama dengan candle terakhir');
    if (![lc.o, lc.h, lc.l, lc.c].every(_fin) || lc.h < lc.l) incons.add('OHLC candle terakhir tidak valid');
  }
  if (s.generatedAt.isBefore(s.candleTimestamp)) incons.add('generated_at lebih awal dari candle_timestamp');
  if (incons.isNotEmpty) {
    return _gated(s, AiOverall.unavailable, ['Snapshot tidak konsisten: ${incons.join('; ')} (src: lastCandle/candle_timestamp)'], incons);
  }

  final reasons = <String>[], warnings = <String>[], missing = <String>[];
  final partial = s.validity == AiValidity.partial;
  if (partial) {
    warnings.add('Snapshot PARTIAL: hanya bagian yang datanya tersedia dievaluasi (src: data_validity)');
    missing.addAll(s.issues);
  }
  final last = lc!;
  final double price = _fin(s.price) ? s.price! : last.c;
  if (!_fin(s.price)) {
    missing.add('price (dipakai close candle terakhir)');
  }
  final atr = _fin(s.atr) && s.atr! > 0 ? s.atr : null;

  // ---------- 1. Trend ----------
  AiTrend trend;
  if (s.trend == null) {
    trend = AiTrend.unknown;
    missing.add('trend');
  } else {
    trend = s.trend == 1 ? AiTrend.bullish : (s.trend == -1 ? AiTrend.bearish : AiTrend.neutral);
  }
  reasons.add('TREND ${trend.label}: ${s.trend == null ? 'data tren tidak ada' : 'tren struktur existing = ${s.trend} (1 bullish, -1 bearish, 0 belum jelas)'} (src: trend)');
  if (s.trend != null && s.trendMajor != null && s.trend != 0 && s.trendMajor != 0 && s.trend != s.trendMajor) {
    warnings.add('Struktur internal dan struktur utama berlawanan (trend=${s.trend}, trendMajor=${s.trendMajor}) (src: trend/trendMajor)');
  }

  // ---------- 3. Zone (dihitung dulu: menentukan sisi skenario) ----------
  AiZoneStatus zone = AiZoneStatus.noRelevantZone;
  AiZone? zp;
  var zRank = 99;
  var invalidated = 0;
  var skipped = 0;
  final inside = <AiZone>[];
  for (final z in s.zones) {
    if (!_fin(z.lo) || !_fin(z.hi) || z.lo > z.hi) {
      skipped++;
      continue;
    }
    if (const ['filled', 'invalidated', 'expired'].contains(z.status)) {
      invalidated++;
      continue;
    }
    final p = price;
    int rank;
    AiZoneStatus st;
    if (p >= z.lo && p <= z.hi) {
      rank = 0;
      st = AiZoneStatus.insideZone;
      inside.add(z);
    } else if (z.bull ? (last.l <= z.hi && last.c > z.hi) : (last.h >= z.lo && last.c < z.lo)) {
      // candle terakhir masuk zona lalu ditutup kembali di luar sisi asal (aturan geometris pada OHLC snapshot)
      rank = 1;
      st = AiZoneStatus.zoneRejected;
    } else if (atr != null) {
      final dist = p < z.lo ? z.lo - p : p - z.hi;
      if (dist / atr <= PoolParams.approachAtr) {
        rank = 2;
        st = AiZoneStatus.zoneApproaching;
      } else {
        continue;
      }
    } else {
      rank = 3; // jarak tidak dapat dinilai tanpa ATR
      st = AiZoneStatus.unknown;
    }
    if (rank < zRank) {
      zRank = rank;
      zone = st;
      zp = z;
    }
  }
  if (zp == null) {
    zone = invalidated > 0 && s.zones.length == invalidated + skipped ? AiZoneStatus.zoneInvalidated : AiZoneStatus.noRelevantZone;
  }
  if (skipped > 0) warnings.add('$skipped zona dilewati karena angka tidak valid (src: zones)');
  if (zone == AiZoneStatus.unknown) missing.add('atr (jarak zona tidak dapat dinilai)');
  String? zoneDetail;
  AiSide? side;
  if (zp != null && zone != AiZoneStatus.unknown) {
    side = zp.bull ? AiSide.bullish : AiSide.bearish;
    zoneDetail = '${zp.bull ? 'demand (bullish)' : 'supply (bearish)'} ${zp.kind} ${zp.lo}–${zp.hi}, status zona ${zp.status}, sentuhan ${zp.touches}';
    reasons.add('ZONE ${zone.label}: $zoneDetail; harga $price${atr == null ? '' : ', ATR $atr, batas approaching ${PoolParams.approachAtr}x ATR (konstanta Confluence existing)'}. Zona = area perhatian, BUKAN sinyal entry (src: zones/price/atr)');
    if (inside.length > 1) warnings.add('Harga berada di ${inside.length} zona sekaligus; yang terdekat dipakai sebagai zona utama (src: zones)');
  } else if (zone == AiZoneStatus.zoneInvalidated) {
    reasons.add('ZONE ZONE INVALIDATED: semua zona di snapshot sudah terisi/invalid/kedaluwarsa (src: zones)');
  } else if (zone == AiZoneStatus.noRelevantZone) {
    reasons.add('ZONE NO RELEVANT ZONE: ${s.zones.isEmpty ? 'tidak ada zona live di snapshot' : 'tidak ada zona di dalam/dekat harga'} (src: zones)');
  }
  final su = s.setup;
  if (su != null && zone == AiZoneStatus.noRelevantZone) {
    warnings.add('Setup existing ada, tetapi harga tidak berada di dalam/dekat zona di snapshot (src: setup/zones)');
  }
  if (su != null && side != null && (su.buy ? AiSide.bullish : AiSide.bearish) != side) {
    warnings.add('Zona utama berlawanan arah dengan setup existing (src: setup/zones)');
  }

  // ---------- 2. Struktur SMC ----------
  AiStructure structure;
  var structureAligned = false;
  if (s.trend == null) {
    structure = AiStructure.unavailable;
    reasons.add('STRUCTURE UNAVAILABLE: data struktur tidak ada (src: breaks)');
  } else if (s.breaks.isEmpty) {
    structure = AiStructure.undetermined;
    reasons.add('STRUCTURE UNDETERMINED: belum ada break struktur di snapshot (src: breaks)');
  } else {
    final b = s.breaks.last;
    structure = b.bull ? AiStructure.bullish : AiStructure.bearish;
    structureAligned = side != null && b.bull == (side == AiSide.bullish);
    final mss = b.type == 'MSS' || b.type == 'CHoCH';
    reasons.add('STRUCTURE ${structure.label}: break terakhir ${b.type} ${b.bull ? 'bullish' : 'bearish'} di level ${b.level}. '
        'Struktur ini TERDETEKSI pada TF analisis (${s.timeframe})${mss ? '; MSS/CHoCH TF analisis BUKAN konfirmasi entry LTF' : ''} (src: breaks)');
    if (s.trend != 0 && b.bull != (s.trend == 1)) {
      warnings.add('Break terakhir (${b.type}) berlawanan arah dengan tren existing (src: breaks/trend)');
    }
  }
  if (s.sweeps.isNotEmpty) {
    final w = s.sweeps.last;
    reasons.add('SWEEP: likuiditas ${w.highSwept ? 'atas (high)' : 'bawah (low)'} disapu di ${w.level} (${w.kind}), '
        '${w.confirmedAt == null ? 'BELUM terkonfirmasi' : 'terkonfirmasi'}; kejadian sweep saja bukan sinyal entry (src: sweeps)');
  }

  // ---------- 4. Momentum (aturan = yang sudah dipakai lib/theories.dart) ----------
  final ind = s.indicators;
  var bull = 0, bear = 0, avail = 0;
  final mReasons = <String>[];
  void vote(String name, int? v, String txt) {
    if (v == null) {
      missing.add(name);
      mReasons.add('$name tidak tersedia');
      return;
    }
    avail++;
    if (v > 0) bull++;
    if (v < 0) bear++;
    mReasons.add(txt);
  }
  if (ind == null) {
    missing.add('indikator');
  } else {
    final r = ind.rsi;
    vote('rsi', !_fin(r) ? null : (r! > 50 && r < 70 ? 1 : (r < 50 && r > 30 ? -1 : 0)),
        'RSI $r: ${r != null && r >= 70 ? 'overbought (≥70), tidak dihitung searah' : (r != null && r <= 30 ? 'oversold (≤30), tidak dihitung searah' : 'pita 50–70 bullish / 30–50 bearish')}');
    final m = ind.macd, sg = ind.macdSig;
    vote('macd', !_fin(m) || !_fin(sg) ? null : (m! > sg! ? 1 : (m < sg ? -1 : 0)), 'MACD $m ${_fin(m) && _fin(sg) ? (m! > sg! ? '>' : (m < sg ? '<' : '=')) : '?'} sinyal $sg${_fin(ind.macdHist) ? ' (histogram ${ind.macdHist})' : ''}');
    final ma = ind.ma20;
    vote('ma20', !_fin(ma) ? null : (price > ma! ? 1 : (price < ma ? -1 : 0)), 'harga $price ${_fin(ma) ? (price > ma! ? '>' : (price < ma ? '<' : '=')) : '?'} MA20 $ma');
    final bm = ind.bbMid;
    vote('bbMid', !_fin(bm) ? null : (price > bm! ? 1 : (price < bm ? -1 : 0)),
        'harga $price ${_fin(bm) ? (price > bm! ? '>' : (price < bm ? '<' : '=')) : '?'} tengah Bollinger $bm');
  }
  AiBias bias;
  var strong = false;
  if (avail < 2) {
    bias = AiBias.unavailable;
  } else if (bull > bear) {
    bias = AiBias.bullish;
    strong = bull >= 3 && bear == 0;
  } else if (bear > bull) {
    bias = AiBias.bearish;
    strong = bear >= 3 && bull == 0;
  } else {
    bias = AiBias.neutral;
  }
  AiMomentum momentum;
  if (bias == AiBias.unavailable) {
    momentum = AiMomentum.unavailable;
  } else if (side == null || bias == AiBias.neutral) {
    momentum = AiMomentum.neutral;
  } else {
    final same = (bias == AiBias.bullish) == (side == AiSide.bullish);
    momentum = same ? AiMomentum.supportive : AiMomentum.opposing;
  }
  reasons.add('MOMENTUM ${momentum.label}: bias ${bias.name}${strong ? ' (kuat: ≥3 indikator searah, tanpa yang berlawanan)' : ''}; ${mReasons.join('; ')}'
      '${side == null ? '; belum ada sisi skenario dari zona' : ''} (src: indicators)');
  final momOppStrong = momentum == AiMomentum.opposing && strong;
  if (momOppStrong) {
    warnings.add(side == AiSide.bearish
        ? 'Momentum bullish masih kuat: risiko SELL terlalu dini (src: indicators)'
        : 'Momentum bearish masih kuat: risiko BUY terlalu dini (src: indicators)');
  }

  // ---------- 5. MTF ----------
  final ev = s.eval;
  AiMtf mtf;
  AiLtf ltf = AiLtf.unknown;
  if (ev == null) {
    mtf = AiMtf.unavailable;
    missing.add('eval (MTF)');
    reasons.add('MTF UNAVAILABLE: SetupEval tidak ada di snapshot (src: eval)');
  } else {
    ltf = ev.ltfOk == true ? AiLtf.met : (ev.ltfOk == false ? AiLtf.notMet : AiLtf.unknown);
    final bulls = ev.htf.where((h) => h.trend == 1).length, bears = ev.htf.where((h) => h.trend == -1).length;
    final htfDir = bulls > 0 && bears > 0 ? 'mixed' : (bulls > 0 ? 'bullish' : (bears > 0 ? 'bearish' : 'neutral'));
    final ref = side?.name ?? (trend == AiTrend.bullish ? 'bullish' : (trend == AiTrend.bearish ? 'bearish' : null));
    if (ev.htf.isEmpty) {
      mtf = AiMtf.unavailable;
      missing.add('data HTF');
    } else if (htfDir == 'mixed' || ev.status == 'BENTROK HTF' ||
        (ref != null && htfDir != 'neutral' && htfDir != ref)) {
      mtf = AiMtf.conflict;
    } else if (htfDir == 'neutral' || ref == null) {
      mtf = AiMtf.neutral;
    } else {
      mtf = AiMtf.aligned;
    }
    reasons.add('MTF ${mtf.label}: HTF ${ev.htf.isEmpty ? 'tidak tersedia' : ev.htf.map((h) => '${h.iv}=${h.trend}${h.ranging ? '(ranging)' : ''}').join(', ')} → $htfDir'
        '${ref == null ? '' : ', acuan $ref'}; status SetupEval existing "${ev.status}"; ${ltf.label}${ev.ltfIv == null ? '' : ' (${ev.ltfIv})'} (src: eval)');
    if (ltf != AiLtf.met) warnings.add('Konfirmasi LTF belum terpenuhi/tidak diketahui; struktur TF analisis tidak menggantikannya (src: eval.ltfOk)');
  }

  // ---------- Setup readiness ----------
  AiReadiness ready;
  if (partial || zone == AiZoneStatus.unknown) {
    ready = AiReadiness.incomplete;
  } else if (zone == AiZoneStatus.noRelevantZone || zone == AiZoneStatus.zoneInvalidated) {
    ready = AiReadiness.noSetupContext;
  } else {
    final block = momOppStrong || mtf == AiMtf.conflict;
    if (zone == AiZoneStatus.zoneApproaching) {
      ready = AiReadiness.areaOfInterest;
    } else if (ltf == AiLtf.met && structureAligned && !block) {
      ready = AiReadiness.confirmationPresent;
    } else if (zone == AiZoneStatus.zoneRejected && !block) {
      ready = AiReadiness.potentialSetup;
    } else {
      ready = AiReadiness.waitForConfirmation;
    }
    if (mtf == AiMtf.conflict) warnings.add('Konflik antar-timeframe: setup tidak ditingkatkan (src: eval)');
    if ((ready == AiReadiness.potentialSetup || ready == AiReadiness.confirmationPresent) &&
        (momentum == AiMomentum.unavailable || mtf == AiMtf.unavailable)) {
      ready = AiReadiness.waitForConfirmation;
      warnings.add('Data momentum/MTF tidak lengkap: tidak dianggap konfirmasi positif (src: indicators/eval)');
    }
    missing.add('displacement dan rejection LTF (tidak ada di snapshot)');
  }
  reasons.add('READINESS ${ready.label}: zona ${zone.label}, struktur ${structureAligned ? 'searah' : 'tidak searah/tidak ada'} dengan sisi skenario, ${ltf.label}');

  final overall = partial || momentum == AiMomentum.unavailable || mtf == AiMtf.unavailable || trend == AiTrend.unknown
      ? AiOverall.incomplete
      : AiOverall.complete;

  AiLocalRefs? refs;
  if (su != null) refs = AiLocalRefs('Smc.setup existing (disalin)', su.buy, su.entry, su.sl, su.tp1, su.tp2, su.rr);
  return AiLocalResult(
    instrument: s.instrument, timeframe: s.timeframe, snapshotId: s.snapshotId, candleTimestamp: s.candleTimestamp,
    generatedAt: s.generatedAt, validity: s.validity, trend: trend, structure: structure, zone: zone, zoneDetail: zoneDetail,
    scenarioSide: side, momentum: momentum, momentumBias: bias, momentumStrong: strong, mtf: mtf, ltf: ltf, readiness: ready,
    overall: overall, existingScore: ev?.score, existingDecision: s.decision?.label, existingSetup: refs,
    reasons: List.unmodifiable(reasons), warnings: List.unmodifiable(warnings), missing: List.unmodifiable(missing),
  );
}
