// Laporan monitoring H3: HANYA field yang diizinkan preregistrasi (jumlah kuat/weak per instrumen, pekan unik, event/pekan, MDE dari jumlah,
// status kriteria minimum). Fungsi ini hanya menerima hitungan (InstrCounts), bukan candle atau outcome.
import 'h3_events.dart';

class Criteria {
  final bool a, b, c, d;
  final int pooledStrong, pooledWeak, pooledWeeks;
  final double pooledPerWeek, pooledMde;
  const Criteria(this.a, this.b, this.c, this.d, this.pooledStrong, this.pooledWeak, this.pooledWeeks, this.pooledPerWeek, this.pooledMde);
  bool get all => a && b && c && d;
}

/// Kriteria minimum (preregistrasi bagian 4): (a) gabungan kuat>=200 & weak>=120; (b) per instrumen kuat>=60 & weak>=40;
/// (c) >=24 pekan unik gabungan; (d) MDE gabungan (sigma 1,4R) <= 0,5R.
Criteria evaluateCriteria(List<InstrCounts> xs) {
  final s = xs.fold<int>(0, (p, e) => p + e.strong), w = xs.fold<int>(0, (p, e) => p + e.weak);
  final weeks = <int>{for (final e in xs) ...e.weeks};
  final perWeek = weeks.isEmpty ? 0.0 : (s + w) / weeks.length;
  final mde = (s == 0 || w == 0 || weeks.isEmpty) ? double.nan : mdeOf(s, w, perWeek);
  final a = s >= 200 && w >= 120;
  final b = xs.isNotEmpty && xs.every((e) => e.strong >= 60 && e.weak >= 40);
  final c = weeks.length >= 24;
  final d = !mde.isNaN && mde <= 0.5;
  return Criteria(a, b, c, d, s, w, weeks.length, perWeek, mde);
}

String _f(double x, int d) => x.isNaN ? 'NA' : x.toStringAsFixed(d);
String _yn(bool v) => v ? 'ya' : 'tidak';

String renderCountReport(List<InstrCounts> xs, {required String eUtc, required int weekFromT0}) {
  final c = evaluateCriteria(xs);
  final sb = StringBuffer()
    ..writeln('# H3 monitoring (hanya hitungan)')
    ..writeln('titik_pengecekan: minggu $weekFromT0 E=$eUtc');
  for (final e in xs) {
    sb.writeln('${e.code} kuat=${e.strong} weak=${e.weak} pekan_unik=${e.weeks.length} event_per_pekan=${_f(e.perWeek, 1)} mde_R=${_f(e.mde, 2)}');
  }
  sb
    ..writeln('GABUNGAN kuat=${c.pooledStrong} weak=${c.pooledWeak} pekan_unik=${c.pooledWeeks} event_per_pekan=${_f(c.pooledPerWeek, 1)} mde_R=${_f(c.pooledMde, 2)}')
    ..writeln('kriteria_a_gabungan_kuat200_weak120: ${_yn(c.a)}')
    ..writeln('kriteria_b_per_instrumen_kuat60_weak40: ${_yn(c.b)}')
    ..writeln('kriteria_c_pekan_unik_24: ${_yn(c.c)}')
    ..writeln('kriteria_d_mde_0.5R: ${_yn(c.d)}')
    ..writeln('kriteria_minimum_terpenuhi: ${_yn(c.all)}');
  return sb.toString();
}

/// Daftar putih baris laporan. Baris apa pun di luar pola ini (mis. R, win rate, TP, SL, MFE, MAE) ditolak.
final List<RegExp> reportLinePatterns = [
  RegExp(r'^# H3 monitoring \(hanya hitungan\)$'),
  RegExp(r'^titik_pengecekan: minggu \d+ E=\d{4}-\d{2}-\d{2}T[\d:.]+Z$'),
  RegExp(r'^(XAUUSD|BTCUSD|GABUNGAN) kuat=\d+ weak=\d+ pekan_unik=\d+ event_per_pekan=[\d.]+ mde_R=([\d.]+|NA)$'),
  RegExp(r'^kriteria_(a_gabungan_kuat200_weak120|b_per_instrumen_kuat60_weak40|c_pekan_unik_24|d_mde_0\.5R|minimum_terpenuhi): (ya|tidak)$'),
];

bool isReportAllowed(String report) {
  for (final l in report.split('\n')) {
    if (l.trim().isEmpty) continue;
    if (!reportLinePatterns.any((p) => p.hasMatch(l))) return false;
  }
  return true;
}
