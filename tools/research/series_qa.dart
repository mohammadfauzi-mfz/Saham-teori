// Kualitas data, pemotongan seri pada E, dan perbandingan overlap dengan data beku. Tanpa dependency ke simulasi outcome.
import 'package:saham_teori/data.dart';

class SeriesQuality {
  final int n, nonMono, notMultiple, badOhlc;
  const SeriesQuality(this.n, this.nonMono, this.notMultiple, this.badOhlc);
  /// Urutan waktu tidak naik atau OHLC rusak = hentikan (preregistrasi bagian 5).
  bool get ok => nonMono == 0 && badOhlc == 0;
}

SeriesQuality seriesQuality(List<Candle> d, int stepS) {
  var nm = 0, mult = 0, bad = 0;
  for (var i = 0; i < d.length; i++) {
    final c = d[i];
    if (!(c.o.isFinite && c.h.isFinite && c.l.isFinite && c.c.isFinite) || c.h < c.l || c.h < c.o || c.h < c.c || c.l > c.o || c.l > c.c) bad++;
    if ((c.t.millisecondsSinceEpoch ~/ 1000) % stepS != 0) mult++;
    if (i > 0 && c.t.millisecondsSinceEpoch <= d[i - 1].t.millisecondsSinceEpoch) nm++;
  }
  return SeriesQuality(d.length, nm, mult, bad);
}

/// Memotong seri: hanya candle yang dibuka < [eMs], dan membuang candle yang belum selesai pada [nowMs] (open + step > now).
List<Candle> cutSeries(List<Candle> d, {required int eMs, required int nowMs, required int stepMs}) {
  return [
    for (final c in d)
      if (c.t.millisecondsSinceEpoch < eMs && c.t.millisecondsSinceEpoch + stepMs <= nowMs) c
  ];
}

class OverlapResult {
  final int overlap, mismatches, onlyFrozenInRange;
  final int? firstFreshMs;
  const OverlapResult(this.overlap, this.mismatches, this.onlyFrozenInRange, this.firstFreshMs);
  /// Layak bila overlap >= [minOverlap] (ambang preregistrasi: 1.000 candle M15). Perbedaan OHLC dilaporkan terpisah.
  bool feasible(int minOverlap) => overlap >= minOverlap;
}

/// Membandingkan timestamp dan OHLC pada candle yang ada di kedua seri. `onlyFrozenInRange` = candle beku yang berada dalam rentang seri baru tetapi hilang di seri baru.
OverlapResult compareOverlap(List<Candle> frozen, List<Candle> fresh) {
  if (fresh.isEmpty) return const OverlapResult(0, 0, 0, null);
  final fm = {for (final c in fresh) c.t.millisecondsSinceEpoch: c};
  final firstFresh = fresh.first.t.millisecondsSinceEpoch, lastFresh = fresh.last.t.millisecondsSinceEpoch;
  var ov = 0, mis = 0, missing = 0;
  for (final c in frozen) {
    final ms = c.t.millisecondsSinceEpoch;
    final x = fm[ms];
    if (x != null) {
      ov++;
      if (x.o != c.o || x.h != c.h || x.l != c.l || x.c != c.c) mis++;
    } else if (ms >= firstFresh && ms <= lastFresh) {
      missing++;
    }
  }
  return OverlapResult(ov, mis, missing, firstFresh);
}

/// Riwayat baru harus mencakup T0 beserta warm-up [warmCandles] candle sebelum T0.
bool coversT0(List<Candle> fresh, int t0Ms, int stepMs, {int warmCandles = 600}) =>
    fresh.isNotEmpty && fresh.first.t.millisecondsSinceEpoch <= t0Ms - warmCandles * stepMs;

/// H3.3.2: perbandingan overlap hanya pada candle valid dan sebanding. Tanpa toleransi OHLC. Setiap pengecualian punya timestamp dan alasan.
/// Pengecualian pada seri beku: (1) candle off-grid (stub batas jendela, tidak digeser); (2) candle grid yang langsung mendahului stub off-grid
/// (candle akhir halaman yang terpotong pada pengambilan beku; terverifikasi dari data: selisih epoch < step).
class ValidatedOverlap {
  final int matched; // timestamp dan OHLC identik, bukan pengecualian
  final List<int> mismatched; // timestamp ada di kedua seri, OHLC beda, bukan pengecualian
  final Map<int, String> excluded; // epoch -> alasan
  final List<int> missingInFresh; // candle beku valid dalam rentang seri baru yang tidak ada di seri baru
  const ValidatedOverlap(this.matched, this.mismatched, this.excluded, this.missingInFresh);
  int get validUsed => matched;
  bool feasible(int minOverlap) => matched >= minOverlap;
  String summary() => 'cocok=$matched tidak_cocok=${mismatched.length} dikecualikan=${excluded.length} hilang_di_baru=${missingInFresh.length} valid_dipakai=$validUsed';
}

ValidatedOverlap compareOverlapValidated(List<Candle> frozen, List<Candle> fresh, {int step = 900}) {
  final excl = <int, String>{};
  int ep(Candle c) => c.t.millisecondsSinceEpoch ~/ 1000;
  for (var i = 0; i < frozen.length; i++) {
    final e = ep(frozen[i]);
    if (e % step != 0) {
      excl[e] = 'stub_beku_off_grid (epoch bukan kelipatan $step)';
      if (i > 0) {
        final p = ep(frozen[i - 1]);
        if (p % step == 0 && e - p < step) excl[p] = 'candle_akhir_halaman_beku_terpotong (langsung sebelum stub off-grid $e)';
      }
    }
  }
  final fm = {for (final c in fresh) ep(c): c};
  if (fresh.isEmpty) return ValidatedOverlap(0, const [], excl, const []);
  final first = ep(fresh.first), last = ep(fresh.last);
  var matched = 0;
  final mis = <int>[], miss = <int>[];
  for (final c in frozen) {
    final e = ep(c);
    if (excl.containsKey(e)) continue;
    final x = fm[e];
    if (x == null) {
      if (e >= first && e <= last) miss.add(e);
      continue;
    }
    if (x.o == c.o && x.h == c.h && x.l == c.l && x.c == c.c) {
      matched++;
    } else {
      mis.add(e);
    }
  }
  return ValidatedOverlap(matched, mis, excl, miss);
}
