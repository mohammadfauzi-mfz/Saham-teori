import 'dart:math' as math;
import 'data.dart';
import 'htf_bias.dart';
import 'htf_trend.dart';
import 'smc.dart';

/// Tahap 4 (murni, HANYA informasi): konfluensi garis HTF dengan zona/level yang SUDAH ADA di hasil SMC (dibaca saja) dan S/R.
/// Tidak menambah skor, tidak mengubah rekomendasi/entry/SL/TP. Toleransi = [tolAtr] x ATR TF grafik (Smc.atr).
const double kConfTolAtr = 1.0;

class TlConfluence {
  final TrendLine line;
  final String kind; // 'OB' | 'FVG' | 'IFVG' | 'S/R' | 'EQH' | 'EQL' | 'LIKUIDITAS'
  final bool? zoneBull; // arah zona (OB/FVG/IFVG); null untuk level
  final double lo, hi;
  final double dist; // 0 = garis di dalam zona
  const TlConfluence(this.line, this.kind, this.zoneBull, this.lo, this.hi, this.dist);
  /// Zona searah garis (bullish-bullish / bearish-bearish)?
  bool get aligned => zoneBull == null || zoneBull == line.bull;
  String get what {
    final z = zoneBull;
    switch (kind) {
      case 'OB':
        return z == true ? 'Bullish OB (demand)' : 'Bearish OB (supply)';
      case 'FVG':
      case 'IFVG':
        return '${z == true ? 'Bullish' : 'Bearish'} $kind';
      case 'S/R':
        return 'S/R ${_fmt(lo)}';
      case 'EQH':
        return 'EQH ${_fmt(lo)}';
      case 'EQL':
        return 'EQL ${_fmt(lo)}';
      default:
        return 'Area likuiditas ${_fmt(lo)}';
    }
  }

  String get text => '${tfShort(line.tf)} ${line.bull ? 'Bullish' : 'Bearish'} TL + $what${aligned ? '' : ' (berlawanan)'}';
}

String _fmt(double v) => v.abs() >= 1000 ? v.toStringAsFixed(0) : v.toStringAsFixed(v.abs() >= 10 ? 2 : 4);

/// Konfluensi untuk [lines] pada waktu acuan [refT] (candle terakhir grafik). Kosong bila ATR TF grafik tidak tersedia.
List<TlConfluence> computeConfluence({required List<TrendLine> lines, required Smc? smc, List<double> sr = const [], required DateTime refT, int max = 6}) {
  final tol = (smc?.atr ?? 0) * kConfTolAtr;
  if (smc == null || tol <= 0) return const [];
  final out = <TlConfluence>[];
  for (final l in lines) {
    final p = l.priceAt(refT);
    void zone(SmcZone z) {
      if (z.status == ZStatus.invalidated || z.status == ZStatus.filled || z.status == ZStatus.expired) return; // hanya zona yang masih berlaku
      final d = p < z.lo ? z.lo - p : (p > z.hi ? p - z.hi : 0.0);
      if (d <= tol) out.add(TlConfluence(l, z.kind, z.bull, z.lo, z.hi, d));
    }

    void level(String kind, double v) {
      final d = (p - v).abs();
      if (d <= tol) out.add(TlConfluence(l, kind, null, v, v, d));
    }

    smc.obs.forEach(zone);
    smc.fvgs.forEach(zone);
    for (final v in sr) {
      level('S/R', v);
    }
    for (final e in smc.eqLevels) {
      if (e.breachIdx != null) continue; // level yang sudah ditembus tidak dihitung
      level(e.high ? 'EQH' : 'EQL', e.level);
    }
    for (final v in smc.lvls) {
      if (!v.swept) level('LIKUIDITAS', v.p);
    }
  }
  out.sort((a, b) {
    final d = a.dist.compareTo(b.dist);
    return d != 0 ? d : a.line.id.compareTo(b.line.id);
  });
  return out.length > max ? out.sublist(0, max) : out;
}

/// Info tambahan (read-only) bila SMC mencatat kejadian sweep di sekitar candle false break dan harga garis. Tidak mendefinisikan sweep.
String? sweepNote(List<LiqEvent> events, TlEvent e, double tol) {
  final a = e.stages.where((s) => s.stage == TlStage.falseBreak).toList();
  if (a.isEmpty || tol <= 0) return null;
  final t0 = a.first.t, dur = ivDur(e.line.tf);
  final lp = e.line.priceAt(t0);
  for (final v in events) {
    if (v.eventT.isBefore(t0.subtract(dur)) || v.eventT.isAfter(t0.add(dur * 4))) continue;
    if ((v.level - lp).abs() <= 2 * tol) return 'SMC mencatat sweep ${v.high ? 'high' : 'low'} di sekitar area ini (info tambahan)';
  }
  return null;
}
