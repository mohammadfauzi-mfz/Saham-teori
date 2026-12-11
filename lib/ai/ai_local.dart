// Hybrid AI – Tahap 3: Local Intelligence. HANYA MEMBACA AiSnapshot dan MENJELASKAN kondisi setup.
// Deterministik, tanpa jaringan/API, tanpa fetch, tanpa menghitung ulang indikator/SMC/evaluasi/keputusan.
// Bukan model prediksi. Tidak ada skor baru, tidak ada status BUY/SELL baru, tidak ada level harga baru:
// entry/SL/TP/RR/skor/Decision yang ditampilkan adalah SALINAN data existing (sumber ditandai).
import 'dart:convert';
import 'ai_models.dart';

enum AiTrend { bullish('BULLISH'), bearish('BEARISH'), neutral('NEUTRAL'), unknown('UNKNOWN');
  final String label; const AiTrend(this.label); }
enum AiStructure { bullish('BULLISH STRUCTURE'), bearish('BEARISH STRUCTURE'), undetermined('UNDETERMINED'), unavailable('UNAVAILABLE');
  final String label; const AiStructure(this.label); }
// Tidak ada status "approaching": snapshot/kode existing tidak punya ambang kedekatan zona OB/FVG yang dapat dipertanggungjawabkan
// (PoolParams.approachAtr hanya untuk liquidity pool). Jarak aktual ditampilkan sebagai informasi, kedekatan tidak disimpulkan.
// zoneExitAfterTouch = HANYA kondisi geometris OHLC candle terakhir (masuk zona lalu ditutup di luar sisi asal); BUKAN rejection/displacement terkonfirmasi.
enum AiZoneStatus { noRelevantZone('NO RELEVANT ZONE'), outsideZones('OUTSIDE ZONES (DISTANCE ONLY)'), insideZone('INSIDE ZONE'),
  zoneExitAfterTouch('ZONE EXIT AFTER TOUCH'), zoneInvalidated('ZONE INVALIDATED'), unknown('UNKNOWN');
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
  final int momentumBull, momentumBear, momentumAvail; // diagnostik: jumlah indikator existing searah; BUKAN ambang/gate
  final double? nearestZoneDistance, nearestZoneDistanceAtr; // jarak ke zona terdekat di luar harga (informasi saja)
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
    this.zoneDetail, this.scenarioSide, required this.momentum, required this.momentumBias, this.momentumBull = 0, this.momentumBear = 0, this.momentumAvail = 0,
    this.nearestZoneDistance, this.nearestZoneDistanceAtr,
    required this.mtf, required this.ltf, required this.readiness, required this.overall,
    this.existingScore, this.existingDecision, this.existingSetup,
    required this.reasons, required this.warnings, required this.missing,
  });

  Map<String, Object?> toJson() => {
        'instrument': instrument, 'timeframe': timeframe, 'snapshot_id': snapshotId,
        'candle_timestamp': candleTimestamp.millisecondsSinceEpoch, 'generated_at': generatedAt.millisecondsSinceEpoch,
        'data_validity': validity.name, 'trend': trend.label, 'structure': structure.label, 'zone': zone.label,
        'zoneDetail': zoneDetail, 'scenarioSide': scenarioSide?.name, 'momentum': momentum.label, 'momentumBias': momentumBias.name,
        'momentumBull': momentumBull, 'momentumBear': momentumBear, 'momentumAvail': momentumAvail,
        'nearestZoneDistance': nearestZoneDistance, 'nearestZoneDistanceAtr': nearestZoneDistanceAtr, 'mtf': mtf.label, 'ltf': ltf.label, 'readiness': readiness.label, 'overall': overall.label,
        'existingScore': existingScore, 'existingDecision': existingDecision, 'existingSetup': existingSetup?.toJson(),
        'reasons': reasons, 'warnings': warnings, 'missing': missing,
      };
  String toJsonString() => jsonEncode(toJson());
}

bool _fin(double? v) => v != null && !v.isNaN && !v.isInfinite;

AiLocalResult _gated(AiSnapshot s, AiOverall overall, List<String> reasons, List<String> missing) => AiLocalResult(
      instrument: s.instrument, timeframe: s.timeframe, snapshotId: s.snapshotId, candleTimestamp: s.candleTimestamp,
      generatedAt: s.generatedAt, validity: s.validity, trend: AiTrend.unknown, structure: AiStructure.unavailable,
      zone: AiZoneStatus.unknown, momentum: AiMomentum.unavailable, momentumBias: AiBias.unavailable,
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
  // Hanya fakta geometris pada snapshot: harga di dalam zona, atau candle terakhir menyentuh zona lalu ditutup di luar.
  // Kedekatan ("approaching") TIDAK disimpulkan; jarak aktual hanya ditampilkan.
  AiZoneStatus zone = AiZoneStatus.noRelevantZone;
  AiZone? zp;
  var zRank = 99;
  var invalidated = 0;
  var skipped = 0;
  var usable = 0;
  double? nearest;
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
    usable++;
    final p = price;
    if (p >= z.lo && p <= z.hi) {
      inside.add(z);
      if (0 < zRank) {
        zRank = 0;
        zone = AiZoneStatus.insideZone;
        zp = z;
      }
    } else if (z.bull ? (last.l <= z.hi && last.c > z.hi) : (last.h >= z.lo && last.c < z.lo)) {
      // candle terakhir masuk zona lalu ditutup di luar sisi asal: kondisi geometris OHLC saja
      if (1 < zRank) {
        zRank = 1;
        zone = AiZoneStatus.zoneExitAfterTouch;
        zp = z;
      }
    } else {
      final dist = p < z.lo ? z.lo - p : p - z.hi;
      if (nearest == null || dist < nearest) nearest = dist;
    }
  }
  if (zp == null) {
    if (usable > 0) {
      zone = AiZoneStatus.outsideZones;
    } else {
      zone = invalidated > 0 && s.zones.length == invalidated + skipped ? AiZoneStatus.zoneInvalidated : AiZoneStatus.noRelevantZone;
    }
  }
  if (skipped > 0) warnings.add('$skipped zona dilewati karena angka tidak valid (src: zones)');
  final nearestAtr = nearest != null && atr != null ? nearest / atr : null;
  String? zoneDetail;
  AiSide? side;
  if (zp != null) {
    side = zp.bull ? AiSide.bullish : AiSide.bearish;
    zoneDetail = '${zp.bull ? 'demand (bullish)' : 'supply (bearish)'} ${zp.kind} ${zp.lo}–${zp.hi}, status zona ${zp.status}, sentuhan ${zp.touches}';
    reasons.add('ZONE ${zone.label}: $zoneDetail; harga $price. Zona = area perhatian, BUKAN sinyal entry (src: zones/price)');
    if (zone == AiZoneStatus.zoneExitAfterTouch) {
      warnings.add('ZONE EXIT AFTER TOUCH hanya kondisi geometris OHLC candle terakhir (masuk zona lalu ditutup di luar zona). '
          'BUKAN bukti rejection atau displacement LTF yang terkonfirmasi (src: lastCandle/zones)');
    }
    if (inside.length > 1) warnings.add('Harga berada di ${inside.length} zona sekaligus; yang pertama di daftar snapshot dipakai sebagai zona utama (src: zones)');
  } else if (zone == AiZoneStatus.outsideZones) {
    reasons.add('ZONE ${zone.label}: harga $price berada di luar semua zona aktif di snapshot; jarak ke zona terdekat ${nearest == null ? '-' : nearest.toStringAsFixed(4)} (harga)'
        '${nearestAtr == null ? '' : ' = ${nearestAtr.toStringAsFixed(2)} ATR'}. Kedekatan tidak disimpulkan: tidak ada ambang zona existing yang dapat dipertanggungjawabkan (src: zones/price/atr)');
  } else if (zone == AiZoneStatus.zoneInvalidated) {
    reasons.add('ZONE ZONE INVALIDATED: semua zona di snapshot sudah terisi/invalid/kedaluwarsa (src: zones)');
  } else {
    reasons.add('ZONE NO RELEVANT ZONE: tidak ada zona live di snapshot (src: zones)');
  }
  final su = s.setup;
  if (su != null && side == null) {
    warnings.add('Setup existing ada, tetapi harga tidak berada di dalam/menyentuh zona di snapshot (src: setup/zones)');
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
  // Bias hanya perbandingan jumlah indikator existing yang searah (diagnostik tampilan). Tanpa ambang "kuat", tidak jadi gate kesiapan.
  if (avail < 2) {
    bias = AiBias.unavailable;
  } else if (bull > bear) {
    bias = AiBias.bullish;
  } else if (bear > bull) {
    bias = AiBias.bearish;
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
  reasons.add('MOMENTUM ${momentum.label}: per indikator existing → ${mReasons.join('; ')}. Diagnostik: $bull bullish, $bear bearish dari $avail indikator tersedia '
      '(hanya informasi, bukan penilaian momentum kuat dan bukan gate kesiapan)${side == null ? '; belum ada sisi skenario dari zona' : ''} (src: indicators)');
  if (momentum == AiMomentum.opposing) {
    warnings.add(side == AiSide.bearish
        ? 'Indikator existing lebih banyak bullish ($bull dari $avail): waspadai SELL terlalu dini (diagnostik, tidak mengubah kesiapan) (src: indicators)'
        : 'Indikator existing lebih banyak bearish ($bear dari $avail): waspadai BUY terlalu dini (diagnostik, tidak mengubah kesiapan) (src: indicators)');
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
  // Momentum TIDAK menjadi gate. Status naik hanya dari fakta existing: zona (geometris), struktur searah, LTF existing, MTF.
  AiReadiness ready;
  if (partial) {
    ready = AiReadiness.incomplete;
  } else if (side == null) {
    ready = AiReadiness.noSetupContext; // tidak ada zona, zona invalid, atau harga di luar semua zona
  } else {
    final block = mtf == AiMtf.conflict;
    if (ltf == AiLtf.met && structureAligned && !block) {
      ready = AiReadiness.confirmationPresent;
    } else if (zone == AiZoneStatus.zoneExitAfterTouch && !block) {
      ready = AiReadiness.areaOfInterest; // bukan POTENTIAL SETUP: rejection/displacement belum terbukti dari snapshot
    } else {
      ready = AiReadiness.waitForConfirmation;
    }
    if (mtf == AiMtf.conflict) warnings.add('Konflik antar-timeframe: setup tidak ditingkatkan (src: eval)');
    if (ready == AiReadiness.confirmationPresent && (momentum == AiMomentum.unavailable || mtf == AiMtf.unavailable)) {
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
    scenarioSide: side, momentum: momentum, momentumBias: bias, momentumBull: bull, momentumBear: bear, momentumAvail: avail,
    nearestZoneDistance: nearest, nearestZoneDistanceAtr: nearestAtr, mtf: mtf, ltf: ltf, readiness: ready,
    overall: overall, existingScore: ev?.score, existingDecision: s.decision?.label, existingSetup: refs,
    reasons: List.unmodifiable(reasons), warnings: List.unmodifiable(warnings), missing: List.unmodifiable(missing),
  );
}
