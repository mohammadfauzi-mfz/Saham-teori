// H3.3.7: laporan kelayakan sampel KHUSUS FREEZE (statistik kelayakan, bukan outcome). Tidak ditambahkan ke daftar putih monitoring.
// Definisi tahap (tidak dicampur):
//  tahap1_raw            : semua event terdeteksi (inventaris OB, break pada/setelah T0), sebelum filter apa pun.
//  tahap2_dikecualikan   : event dengan candle PARTIAL_BOUNDARY_CANDLE pada jendela SMC (break-599..break+1) atau jendela touch (touch-14..touch+1).
//  tahap3_layak_boundary : raw - dikecualikan (belum dikenai filter standar sentuhan/A1/sensor/S1 dan belum penjarangan).
//  tahap4_layak_sebelum_thinning : event pool = layak_boundary yang tersentuh, bukan A1, tidak tersensor, bukan S1-filter, metadata valid.
//  tahap5_layak_setelah_thinning : sampel sebenarnya (penjarangan 80). MDE dan kriteria minimum dihitung HANYA dari tahap 5.
//  ref_*                 : referensi tahap 4/5 tanpa aturan boundary (inventaris baru, partialMs kosong) untuk mengukur kehilangan sampel.
import 'h3_events.dart';
import 'h3_count_report.dart';
import 'gaps.dart';

class InstrElig {
  final String code;
  final int raw, rawStrong, rawWeak, rawInvalid;
  final int excluded, exclSmc, exclTouch;
  final int boundaryEligible, bStrong, bWeak;
  final int pool, poolStrong, poolWeak, poolWeeks;
  final int thinned, thinStrong, thinWeak, thinWeeks;
  final int refPool, refPoolStrong, refPoolWeak, refThinned, refThinStrong, refThinWeak;
  final int candAccepted, candPartial, candUnverified, candProbeFailed;
  final InstrCounts thinCounts;
  const InstrElig(this.code, this.raw, this.rawStrong, this.rawWeak, this.rawInvalid, this.excluded, this.exclSmc, this.exclTouch, this.boundaryEligible, this.bStrong,
      this.bWeak, this.pool, this.poolStrong, this.poolWeak, this.poolWeeks, this.thinned, this.thinStrong, this.thinWeak, this.thinWeeks, this.refPool, this.refPoolStrong,
      this.refPoolWeak, this.refThinned, this.refThinStrong, this.refThinWeak, this.candAccepted, this.candPartial, this.candUnverified, this.candProbeFailed, this.thinCounts);
}

/// [inv] hasil buildSample dengan partialMs; [ref] hasil buildSample pada INVENTARIS BARU tanpa partialMs (kontrafaktual); [findings] temuan candle batas.
InstrElig buildInstrElig(String code, List<dynamic> a, List<H3Event> inv, List<H3Event> ref, List<BoundaryFinding> findings) {
  int c(Iterable<H3Event> xs) => xs.length;
  bool st(H3Event e) => e.md.strong;
  final rawValid = inv.where((e) => e.md.valid);
  final excl = inv.where((e) => e.partial != null);
  final elig = inv.where((e) => e.partial == null);
  final pool = inv.where((e) => e.inPool);
  final thin = inv.where((e) => e.thin80);
  final refPool = ref.where((e) => e.inPool);
  final refThin = ref.where((e) => e.thin80);
  Set<int> weeks(Iterable<H3Event> xs) => {for (final e in xs) weekOf(a[e.touchIdx + 1].t.millisecondsSinceEpoch)};
  return InstrElig(
    code, inv.length, c(rawValid.where(st)), c(rawValid.where((e) => !st(e))), inv.where((e) => !e.md.valid).length,
    excl.length, c(excl.where((e) => e.partial == 'partial_smc_window')), c(excl.where((e) => e.partial == 'partial_touch_window')),
    elig.length, c(elig.where((e) => e.md.valid && st(e))), c(elig.where((e) => e.md.valid && !st(e))),
    pool.length, c(pool.where(st)), c(pool.where((e) => !st(e))), weeks(pool).length,
    thin.length, c(thin.where(st)), c(thin.where((e) => !st(e))), weeks(thin).length,
    refPool.length, c(refPool.where(st)), c(refPool.where((e) => !st(e))), refThin.length, c(refThin.where(st)), c(refThin.where((e) => !st(e))),
    findings.where((f) => f.status == acceptedBoundary).length, findings.where((f) => f.status == partialBoundary).length,
    findings.where((f) => f.status == unverifiedBoundary).length, findings.where((f) => f.status == probeFailedBoundary).length,
    countSample(code, a.cast(), inv),
  );
}

String _f(double x, int d) => x.isNaN ? 'NA' : x.toStringAsFixed(d);

const _defs = [
  'definisi_raw: semua event terdeteksi pada inventaris OB dengan break pada atau setelah T0 sebelum filter apa pun',
  'definisi_dikecualikan: event dengan candle PARTIAL_BOUNDARY_CANDLE pada jendela SMC (break-599..break+1) atau jendela touch (touch-14..touch+1)',
  'definisi_layak_sebelum_thinning: raw dikurangi dikecualikan lalu filter standar tersentuh bukan A1 tidak tersensor bukan S1 metadata valid',
  'definisi_layak_setelah_thinning: sampel setelah penjarangan 80 yang menjadi dasar MDE dan kriteria minimum, tahap 4 dan 5 tidak dicampur',
];

String renderEligibilityReport(List<InstrElig> xs, {required String eUtc, required int weekFromT0}) {
  final sb = StringBuffer()
    ..writeln('# H3 eligibility report (khusus freeze; statistik kelayakan sampel)')
    ..writeln('titik_freeze: minggu $weekFromT0 E=$eUtc');
  for (final d in _defs) {
    sb.writeln(d);
  }
  for (final x in xs) {
    final k = x.code;
    sb
      ..writeln('$k tahap1_raw total=${x.raw} kuat=${x.rawStrong} weak=${x.rawWeak} md_tidak_valid=${x.rawInvalid}')
      ..writeln('$k tahap2_dikecualikan total=${x.excluded} partial_smc_window=${x.exclSmc} partial_touch_window=${x.exclTouch}')
      ..writeln('$k tahap3_layak_boundary total=${x.boundaryEligible} kuat=${x.bStrong} weak=${x.bWeak}')
      ..writeln('$k tahap4_layak_sebelum_thinning total=${x.pool} kuat=${x.poolStrong} weak=${x.poolWeak} pekan_unik=${x.poolWeeks}')
      ..writeln('$k tahap5_layak_setelah_thinning total=${x.thinned} kuat=${x.thinStrong} weak=${x.thinWeak} pekan_unik=${x.thinWeeks} mde_R=${_f(x.thinCounts.mde, 2)}')
      ..writeln('$k ref_tanpa_boundary_sebelum_thinning total=${x.refPool} kuat=${x.refPoolStrong} weak=${x.refPoolWeak}')
      ..writeln('$k ref_tanpa_boundary_setelah_thinning total=${x.refThinned} kuat=${x.refThinStrong} weak=${x.refThinWeak}')
      ..writeln('$k candle_batas diterima=${x.candAccepted} PARTIAL_BOUNDARY_CANDLE=${x.candPartial} BOUNDARY_UNVERIFIED=${x.candUnverified} probe_gagal=${x.candProbeFailed}');
  }
  final c = evaluateCriteria([for (final x in xs) x.thinCounts]);
  final raw = xs.fold<int>(0, (p, e) => p + e.raw), ex = xs.fold<int>(0, (p, e) => p + e.excluded);
  final weeks = <int>{for (final x in xs) ...x.thinCounts.weeks};
  sb
    ..writeln('GABUNGAN tahap1_raw total=$raw')
    ..writeln('GABUNGAN tahap2_dikecualikan total=$ex partial_smc_window=${xs.fold<int>(0, (p, e) => p + e.exclSmc)} partial_touch_window=${xs.fold<int>(0, (p, e) => p + e.exclTouch)}')
    ..writeln('GABUNGAN tahap4_layak_sebelum_thinning total=${xs.fold<int>(0, (p, e) => p + e.pool)} kuat=${xs.fold<int>(0, (p, e) => p + e.poolStrong)} weak=${xs.fold<int>(0, (p, e) => p + e.poolWeak)}')
    ..writeln('GABUNGAN tahap5_layak_setelah_thinning total=${c.pooledStrong + c.pooledWeak} kuat=${c.pooledStrong} weak=${c.pooledWeak} pekan_unik=${weeks.length} event_per_pekan=${_f(c.pooledPerWeek, 1)} mde_R=${_f(c.pooledMde, 2)}')
    ..writeln('GABUNGAN kriteria_minimum a=${c.a ? 1 : 0} b=${c.b ? 1 : 0} c=${c.c ? 1 : 0} d=${c.d ? 1 : 0} semua=${c.all ? 1 : 0}');
  return sb.toString();
}

final List<RegExp> eligibilityLinePatterns = [
  RegExp(r'^# H3 eligibility report \(khusus freeze; statistik kelayakan sampel\)$'),
  RegExp(r'^titik_freeze: minggu \d+ E=\d{4}-\d{2}-\d{2}T[\d:.]+Z$'),
  RegExp(r'^definisi_(raw|dikecualikan|layak_sebelum_thinning|layak_setelah_thinning): [A-Za-z0-9_ ().,+-]+$'),
  RegExp(r'^(XAUUSD|BTCUSD|GABUNGAN) (tahap[1-5]_[a-z_]+|ref_tanpa_boundary_(sebelum|setelah)_thinning|candle_batas|kriteria_minimum)( (total|kuat|weak|md_tidak_valid|partial_smc_window|partial_touch_window|pekan_unik|event_per_pekan|mde_R|diterima|PARTIAL_BOUNDARY_CANDLE|BOUNDARY_UNVERIFIED|probe_gagal|a|b|c|d|semua)=(\d+(\.\d+)?|NA))+$'),
];

/// Hanya baris yang cocok pola di atas yang diizinkan; kata kunci outcome (win, TP, SL, MFE, MAE, rate, profit) tidak mungkin lolos.
bool isEligibilityReportAllowed(String report) {
  for (final l in report.split('\n')) {
    if (l.trim().isEmpty) continue;
    if (!eligibilityLinePatterns.any((p) => p.hasMatch(l))) return false;
  }
  return true;
}
