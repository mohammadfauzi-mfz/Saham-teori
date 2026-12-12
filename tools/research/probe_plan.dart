// H3.3.7 rencana probe tick XAUUSD terbatas. Pemilihan DETERMINISTIK dari dataset beku (tanpa jaringan), ditetapkan sebelum ada hasil probe:
//  - gap dihitung dari candle grid (epoch % 900 == 0) berurutan; slot_hilang = (epoch_sesudah - epoch_sebelum) / 900 - 1.
//  - kategori: harian = 4 slot hilang; akhir_pekan = 200..250 slot hilang; tidak_teratur = semua gap lain (bukan 4 dan bukan 200..250).
//  - harian: 10 gap dengan indeks floor((k + 0.5) * N / 10), k = 0..9 (urut kronologis); akhir_pekan: 5 gap dengan floor((k + 0.5) * N / 5);
//    tidak_teratur: semuanya.
//  - setiap gap diperiksa pada candle sebelum (bucket = epoch candle terakhir sebelum gap) dan sesudah (epoch candle pertama sesudah gap).
class ProbeTarget {
  final String category; // harian | akhir_pekan | tidak_teratur
  final int gapIndex; // urutan kronologis pada kategorinya (0-based)
  final int fromEpoch, toEpoch, missingSlots;
  const ProbeTarget(this.category, this.gapIndex, this.fromEpoch, this.toEpoch, this.missingSlots);
  List<MapEntry<int, String>> get buckets => [MapEntry(fromEpoch, 'before'), MapEntry(toEpoch, 'after')];
}

class GapRow {
  final int from, to, slots;
  const GapRow(this.from, this.to, this.slots);
}

List<GapRow> gapRows(List<int> epochs, {int step = 900}) {
  final g = [for (final e in epochs) if (e % step == 0) e]..sort();
  return [for (var i = 1; i < g.length; i++) if (g[i] - g[i - 1] > step) GapRow(g[i - 1], g[i], (g[i] - g[i - 1]) ~/ step - 1)];
}

String gapCategory(int slots) => slots == 4 ? 'harian' : (slots >= 200 && slots <= 250 ? 'akhir_pekan' : 'tidak_teratur');

List<int> spreadIndices(int n, int m) => [for (var k = 0; k < m; k++) ((k + 0.5) * n / m).floor()];

List<ProbeTarget> planXauProbe(List<int> epochs, {int daily = 10, int weekend = 5, int step = 900}) {
  final rows = gapRows(epochs, step: step);
  List<GapRow> of(String c) => rows.where((r) => gapCategory(r.slots) == c).toList();
  final out = <ProbeTarget>[];
  final d = of('harian'), w = of('akhir_pekan'), x = of('tidak_teratur');
  for (final i in spreadIndices(d.length, daily)) {
    out.add(ProbeTarget('harian', i, d[i].from, d[i].to, d[i].slots));
  }
  for (final i in spreadIndices(w.length, weekend)) {
    out.add(ProbeTarget('akhir_pekan', i, w[i].from, w[i].to, w[i].slots));
  }
  for (var i = 0; i < x.length; i++) {
    out.add(ProbeTarget('tidak_teratur', i, x[i].from, x[i].to, x[i].slots));
  }
  return out;
}

/// H3.3.8: seluruh gap akhir pekan (200..250 slot) KECUALI lima yang sudah diprobe pada H3.3.7 (indeks spreadIndices(N, 5)). Urut kronologis.
List<ProbeTarget> planRemainingWeekend(List<int> epochs, {int step = 900}) {
  final w = gapRows(epochs, step: step).where((r) => gapCategory(r.slots) == 'akhir_pekan').toList();
  final done = spreadIndices(w.length, 5).toSet();
  return [for (var i = 0; i < w.length; i++) if (!done.contains(i)) ProbeTarget('akhir_pekan', i, w[i].from, w[i].to, w[i].slots)];
}
