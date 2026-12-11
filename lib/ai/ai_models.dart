// Hybrid AI – Tahap 2: model snapshot (hanya struktur data). Tidak ada logika analisis, skor, maupun status BUY/SELL.
// Seluruh nilai disalin dari objek mesin teknikal yang sudah dihitung; data yang tidak tersedia = null (bukan nilai bawaan yang terbaca positif).
import 'dart:convert';

/// Versi skema snapshot; naikkan bila bentuk/definisi field berubah.
const aiCalcVersion = 'ai-snapshot-1';

/// Ringkasan kualitas data. Urutan prioritas: invalid > stale > partial > valid.
enum AiValidity { valid, partial, stale, invalid }

class AiCandle {
  final DateTime t; // UTC
  final double o, h, l, c;
  const AiCandle(this.t, this.o, this.h, this.l, this.c);
  Map<String, Object?> toJson() => {'t': t.millisecondsSinceEpoch, 'o': o, 'h': h, 'l': l, 'c': c};
}

class AiIndicators {
  final double? ma5, ma10, ma20, rsi, macd, macdSig, macdHist, bbUp, bbMid, bbLow, atr;
  const AiIndicators({this.ma5, this.ma10, this.ma20, this.rsi, this.macd, this.macdSig, this.macdHist, this.bbUp, this.bbMid, this.bbLow, this.atr});
  Map<String, Object?> toJson() => {
        'ma5': ma5, 'ma10': ma10, 'ma20': ma20, 'rsi': rsi, 'macd': macd, 'macdSig': macdSig, 'macdHist': macdHist,
        'bbUp': bbUp, 'bbMid': bbMid, 'bbLow': bbLow, 'atr': atr,
      };
}

class AiZone {
  final String kind; // OB | FVG | IFVG
  final bool bull;
  final double lo, hi;
  final int touches;
  final String status; // nama ZStatus
  final DateTime? formedAt;
  const AiZone(this.kind, this.bull, this.lo, this.hi, this.touches, this.status, this.formedAt);
  Map<String, Object?> toJson() => {'kind': kind, 'bull': bull, 'lo': lo, 'hi': hi, 'touches': touches, 'status': status, 'formedAt': formedAt?.millisecondsSinceEpoch};
}

class AiBreak {
  final String type; // INIT | BOS | CHoCH | MSS (typeName dari mesin SMC)
  final bool bull;
  final double level;
  final DateTime? at;
  const AiBreak(this.type, this.bull, this.level, this.at);
  Map<String, Object?> toJson() => {'type': type, 'bull': bull, 'level': level, 'at': at?.millisecondsSinceEpoch};
}

class AiSweep {
  final String id;
  final bool highSwept; // true = likuiditas atas disapu
  final double level;
  final String kind; // nama LiqKind (fast | slow)
  final DateTime? eventAt, confirmedAt;
  const AiSweep(this.id, this.highSwept, this.level, this.kind, this.eventAt, this.confirmedAt);
  Map<String, Object?> toJson() => {'id': id, 'highSwept': highSwept, 'level': level, 'kind': kind, 'eventAt': eventAt?.millisecondsSinceEpoch, 'confirmedAt': confirmedAt?.millisecondsSinceEpoch};
}

class AiEq {
  final String id;
  final bool high;
  final double level;
  const AiEq(this.id, this.high, this.level);
  Map<String, Object?> toJson() => {'id': id, 'high': high, 'level': level};
}

/// Salinan setup SMC existing (entry/SL/TP dari mesin; bukan perhitungan AI).
class AiSetupRef {
  final bool buy;
  final String ref;
  final double lo, hi, entry, sl, tp1, tp2, rr;
  final bool inZone, fresh;
  final String note;
  const AiSetupRef(this.buy, this.ref, this.lo, this.hi, this.entry, this.sl, this.tp1, this.tp2, this.rr, this.inZone, this.fresh, this.note);
  Map<String, Object?> toJson() => {
        'buy': buy, 'ref': ref, 'lo': lo, 'hi': hi, 'entry': entry, 'sl': sl, 'tp1': tp1, 'tp2': tp2, 'rr': rr,
        'inZone': inZone, 'fresh': fresh, 'note': note,
      };
}

class AiHtf {
  final String iv;
  final int trend, ema;
  final bool ranging;
  const AiHtf(this.iv, this.trend, this.ema, this.ranging);
  Map<String, Object?> toJson() => {'iv': iv, 'trend': trend, 'ema': ema, 'ranging': ranging};
}

class AiCheck {
  final String name, detail;
  final bool? ok; // null = cek manual
  const AiCheck(this.name, this.ok, this.detail);
  Map<String, Object?> toJson() => {'name': name, 'ok': ok, 'detail': detail};
}

/// Salinan SetupEval existing (status, skor yang sudah ada, HTF/LTF, checklist). Tidak ada skor AI baru.
class AiEvalRef {
  final String status;
  final int? score;
  final String label;
  final List<AiHtf> htf;
  final String? ltfIv;
  final bool? ltfOk;
  final List<AiCheck> checks;
  final List<String> notes;
  const AiEvalRef(this.status, this.score, this.label, this.htf, this.ltfIv, this.ltfOk, this.checks, this.notes);
  Map<String, Object?> toJson() => {
        'status': status, 'score': score, 'label': label, 'htf': [for (final h in htf) h.toJson()], 'ltfIv': ltfIv, 'ltfOk': ltfOk,
        'checks': [for (final c in checks) c.toJson()], 'notes': notes,
      };
}

/// Salinan Decision existing apa adanya (bukan keputusan AI).
class AiDecisionRef {
  final String label, why;
  final int level;
  final List<String> cautions;
  const AiDecisionRef(this.label, this.why, this.level, this.cautions);
  Map<String, Object?> toJson() => {'label': label, 'why': why, 'level': level, 'cautions': cautions};
}

/// Salinan rekomendasi klasik (Reco) existing.
class AiRecoRef {
  final double price, buyLow, buyHigh, ideal, stop, t1, t2, rr;
  final int score, total;
  final String verdict;
  const AiRecoRef(this.price, this.buyLow, this.buyHigh, this.ideal, this.stop, this.t1, this.t2, this.rr, this.score, this.total, this.verdict);
  Map<String, Object?> toJson() => {
        'price': price, 'buyLow': buyLow, 'buyHigh': buyHigh, 'ideal': ideal, 'stop': stop, 't1': t1, 't2': t2, 'rr': rr,
        'score': score, 'total': total, 'verdict': verdict,
      };
}

class AiSnapshot {
  final String snapshotId; // deterministik terhadap ISI data (bukan waktu pembuatan): dasar cache/dedup
  final String instrument, timeframe, dataSource, calculationVersion;
  final DateTime candleTimestamp; // waktu buka candle terakhir yang dipakai (UTC)
  final DateTime generatedAt; // waktu snapshot dibuat (UTC) – BERBEDA dari candleTimestamp
  final AiValidity validity;
  final List<String> issues; // alasan validity bukan valid
  final int candleCount;
  final AiCandle? lastCandle;
  final AiIndicators? indicators;
  final int? trend, trendMajor; // 1 bullish, -1 bearish, 0 belum jelas (dari Smc)
  final double? price, atr, pd, eq, rangeHi, rangeLo;
  final List<AiZone> zones; // zona live terdekat harga (dibatasi); jumlah penuh di zonesTotal
  final int zonesTotal;
  final List<AiBreak> breaks;
  final List<AiSweep> sweeps;
  final List<AiEq> eqActive;
  final AiSetupRef? setup;
  final AiEvalRef? eval;
  final AiDecisionRef? decision;
  final AiRecoRef? reco;

  const AiSnapshot({
    required this.snapshotId,
    required this.instrument,
    required this.timeframe,
    required this.dataSource,
    required this.calculationVersion,
    required this.candleTimestamp,
    required this.generatedAt,
    required this.validity,
    required this.issues,
    required this.candleCount,
    this.lastCandle,
    this.indicators,
    this.trend,
    this.trendMajor,
    this.price,
    this.atr,
    this.pd,
    this.eq,
    this.rangeHi,
    this.rangeLo,
    this.zones = const [],
    this.zonesTotal = 0,
    this.breaks = const [],
    this.sweeps = const [],
    this.eqActive = const [],
    this.setup,
    this.eval,
    this.decision,
    this.reco,
  });

  /// Bagian yang menentukan identitas isi (tanpa generated_at dan snapshot_id).
  Map<String, Object?> contentJson() => {
        'instrument': instrument,
        'timeframe': timeframe,
        'data_source': dataSource,
        'calculation_version': calculationVersion,
        'candle_timestamp': candleTimestamp.millisecondsSinceEpoch,
        'data_validity': validity.name,
        'issues': issues,
        'candleCount': candleCount,
        'lastCandle': lastCandle?.toJson(),
        'indicators': indicators?.toJson(),
        'trend': trend,
        'trendMajor': trendMajor,
        'price': price,
        'atr': atr,
        'pd': pd,
        'eq': eq,
        'rangeHi': rangeHi,
        'rangeLo': rangeLo,
        'zonesTotal': zonesTotal,
        'zones': [for (final z in zones) z.toJson()],
        'breaks': [for (final b in breaks) b.toJson()],
        'sweeps': [for (final s in sweeps) s.toJson()],
        'eqActive': [for (final e in eqActive) e.toJson()],
        'setup': setup?.toJson(),
        'eval': eval?.toJson(),
        'decision': decision?.toJson(),
        'reco': reco?.toJson(),
      };

  Map<String, Object?> toJson() => {
        'snapshot_id': snapshotId,
        'generated_at': generatedAt.millisecondsSinceEpoch,
        ...contentJson(),
      };

  String toJsonString() => jsonEncode(_finite(toJson()));

  /// JSON isi saja (tanpa snapshot_id/generated_at), dasar hash snapshot_id.
  String toJsonStringContentOnly() => jsonEncode(_finite(contentJson()));
}

/// NaN/Infinity tidak dapat di-encode JSON; ganti dengan null (data rusak tetap dapat dicatat sebagai snapshot invalid).
Object? _finite(Object? v) {
  if (v is double) return v.isNaN || v.isInfinite ? null : v;
  if (v is Map) return {for (final e in v.entries) e.key: _finite(e.value)};
  if (v is List) return [for (final e in v) _finite(e)];
  return v;
}
