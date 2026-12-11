// Phase 1.7 — visualisasi Confluence (HANYA tampilan). Modul murni: mengubah ShadowView yang sudah dihitung menjadi daftar
// gambar dalam ruang indeks-candle. Tidak menghitung ulang analisis, tidak menghasilkan sinyal BUY/SELL, tidak dibaca mesin keputusan.
import 'dart:math' as math;
import 'dart:ui' show Rect, Size, Offset;
import 'confluence.dart';
import 'data.dart';

class VizLine {
  final double level;
  final int fromIdx; // candle awal garis (knownIdx pool)
  final bool bsl;
  final String label;
  const VizLine(this.level, this.fromIdx, this.bsl, this.label);
}

class VizMark {
  final int idx;
  final double price;
  final bool above; // label di atas titik (true) atau di bawah
  final String label;
  const VizMark(this.idx, this.price, this.above, this.label);
}

class VizStage {
  final bool bull;
  final String text;
  const VizStage(this.bull, this.text);
}

class ConfViz {
  final int asOf;
  final List<VizLine> lines;
  final List<VizMark> marks;
  final List<VizStage> stages;
  const ConfViz(this.asOf, this.lines, this.marks, this.stages);
  bool get isEmpty => lines.isEmpty && marks.isEmpty && stages.isEmpty;
}

/// Batas tampilan agar chart tidak penuh (hanya data terdekat/terbaru).
class VizParams {
  static const int linesPerSide = 3; // pool BSL & SSL aktif terdekat per sisi
  static const int maxSignals = 3; // sinyal sweep terbaru yang ditandai
}

String stageLabel(LiqStage s) {
  switch (s) {
    case LiqStage.identified:
      return 'IDENTIFIED';
    case LiqStage.approaching:
      return 'APPROACHING';
    case LiqStage.swept:
      return 'SWEPT';
    case LiqStage.rejected:
      return 'REJECTED';
    case LiqStage.displacement:
      return 'DISPLACEMENT';
    case LiqStage.confirmed:
      return 'CONFIRMED';
    case LiqStage.entrySetup:
      return 'ENTRY SETUP';
  }
}

String poolLabel(LiqPool p) => '${p.side == PoolSide.bsl ? 'BSL' : 'SSL'} ${p.kind}';

ConfViz buildConfViz(ShadowView v, List<Candle> d) {
  final lines = <VizLine>[];
  for (final p in v.map.above.take(VizParams.linesPerSide)) {
    lines.add(VizLine(p.level, p.knownIdx, true, poolLabel(p)));
  }
  for (final p in v.map.below.take(VizParams.linesPerSide)) {
    lines.add(VizLine(p.level, p.knownIdx, false, poolLabel(p)));
  }
  final marks = <VizMark>[];
  final sigs = [...v.signals]..sort((a, b) => b.eventIdx.compareTo(a.eventIdx));
  for (final s in sigs.where((s) => s.primary).take(VizParams.maxSignals)) {
    // sweep: bullReversal = sweep low (penanda di bawah), selain itu di atas
    final bull = s.bullReversal;
    if (s.eventIdx >= 0 && s.eventIdx < d.length) marks.add(VizMark(s.eventIdx, bull ? d[s.eventIdx].l : d[s.eventIdx].h, !bull, 'Sweep'));
    final di = s.dispIdx;
    if (di != null && di < d.length) marks.add(VizMark(di, bull ? d[di].h : d[di].l, bull, 'Disp'));
    final bi = s.breakIdx;
    if (bi != null && bi < d.length && (s.grade == SweepGrade.choch || s.grade == SweepGrade.mss)) {
      marks.add(VizMark(bi, bull ? d[bi].h : d[bi].l, bull, s.grade == SweepGrade.mss ? 'MSS' : 'CHoCH'));
    }
  }
  final stages = <VizStage>[];
  for (final bull in [true, false]) {
    final b = v.best(bull);
    if (b != null) stages.add(VizStage(bull, '${bull ? 'naik' : 'turun'}: ${stageLabel(b)}'));
  }
  return ConfViz(v.asOf, lines, marks, stages);
}

final Expando<ConfViz> _cache = Expando<ConfViz>();

/// Satu rencana gambar per instans ShadowView (cache): repaint chart tidak menghitung ulang.
int confVizBuilds = 0;
ConfViz confVizOf(ShadowView v, List<Candle> d) {
  final c = _cache[v];
  if (c != null) return c;
  confVizBuilds++;
  return _cache[v] = buildConfViz(v, d);
}

/// Cache ShadowView untuk halaman analisis: tidak menghitung bila nonaktif; hitung ulang hanya bila kunci berubah.
class ShadowCache {
  String? _key;
  ShadowView? _v;
  int computes = 0;
  ShadowView? get(bool on, String key, ShadowView Function() build) {
    if (!on) return null;
    if (_key == key && _v != null) return _v;
    _key = key;
    computes++;
    try {
      _v = build();
    } catch (_) {
      _v = null; // kegagalan visualisasi tidak boleh memengaruhi chart
    }
    return _v;
  }
}

/// Penempatan label Confluence (murni, bisa diuji). Seluruh jarak relatif terhadap tinggi chart sehingga ikut skala (M5/M15/H1/H4, zoom, pan).
/// Label diletakkan menjauhi candle ([up] = di atas titik), dijaga di dalam area chart, dan menghindari label lain di [taken].
class ConfPlace {
  static double margin(Size chart) => math.max(4.0, chart.height * 0.015);
  static double gap(Size chart) => math.max(8.0, chart.height * 0.03);

  static Rect label(Size chart, Size text, Offset anchor, bool up, List<Rect> taken, {bool leftAlign = false, double? gapOverride}) {
    final m = margin(chart), g = gapOverride ?? gap(chart);
    final w = text.width, h = text.height;
    final x = leftAlign ? m : (anchor.dx - w / 2).clamp(m, math.max(m, chart.width - m - w)).toDouble();
    final minY = m, maxY = math.max(m, chart.height - m - h);
    Rect? first;
    for (final dir in [up, !up]) {
      for (var k = 0; k < 5; k++) {
        final off = g + k * (h + 2);
        final y0 = dir ? anchor.dy - off - h : anchor.dy + off;
        if (y0 < minY || y0 > maxY) continue;
        final r = Rect.fromLTWH(x, y0, w, h);
        first ??= r;
        if (!taken.any((t) => t.overlaps(r.inflate(1)))) return r;
      }
    }
    final y = (up ? anchor.dy - g - h : anchor.dy + g).clamp(minY, maxY).toDouble();
    return first ?? Rect.fromLTWH(x, y, w, h);
  }

  /// Panel status: coba kiri-atas, kiri-bawah, kanan-atas, kanan-bawah; pakai yang pertama tidak menimpa label/penanda lain.
  static Rect panel(Size chart, Size panel, List<Rect> taken) {
    final m = margin(chart);
    final xs = [m, math.max(m, chart.width - m - panel.width)];
    final ys = [m, math.max(m, chart.height - m - panel.height - chart.height * 0.06)];
    Rect? first;
    for (final y in ys) {
      for (final x in xs) {
        final r = Rect.fromLTWH(x, y, panel.width, panel.height);
        first ??= r;
        if (!taken.any((t) => t.overlaps(r.inflate(2)))) return r;
      }
    }
    return first!;
  }

  /// Ringkasan status satu baris: "naik: SWEPT · turun: IDENTIFIED". Kosong bila tidak ada skenario.
  static String stageLine(ConfViz v) => v.stages.isEmpty ? '' : v.stages.map((s) => s.text).join(' · ');
}
