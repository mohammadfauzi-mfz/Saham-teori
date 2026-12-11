// Phase 1.7 — visualisasi Confluence (HANYA tampilan). Modul murni: mengubah ShadowView yang sudah dihitung menjadi daftar
// gambar dalam ruang indeks-candle. Tidak menghitung ulang analisis, tidak menghasilkan sinyal BUY/SELL, tidak dibaca mesin keputusan.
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
