// H3.3.7: cakupan seri terhadap kebutuhan penelitian dan penafsiran terminasi pagination. Murni (tanpa jaringan).
// Kebutuhan: (1) candle paling awal <= T0 - warm-up (600 candle); (2) ada candle pada/setelah E, supaya status "sebelum/sesudah gap" setiap candle < E
// tidak bergantung pada ekor seri. Seri lebih pendek dari riwayat penuh diterima hanya bila kebutuhan di atas terpenuhi, dan SELALU dilaporkan.
import 'package:saham_teori/data.dart';

class CoverageReport {
  final int? oldestEpoch, newestEpoch; // detik
  final String termination;
  final int pagesFetched, maxPages;
  final int requiredStartEpoch; // T0 - warm-up (detik)
  final int requiredEndEpoch; // E (detik)
  final bool reachedPageLimit; // terminasi karena maxPages
  final bool shorterThanFullHistory; // berhenti sebelum sumber menyatakan riwayat habis (kosong/pendek/berulang/tanpa kemajuan/maxPages)
  final List<String> failures;
  final List<String> notes;
  const CoverageReport(this.oldestEpoch, this.newestEpoch, this.termination, this.pagesFetched, this.maxPages, this.requiredStartEpoch, this.requiredEndEpoch,
      this.reachedPageLimit, this.shorterThanFullHistory, this.failures, this.notes);
  bool get ok => failures.isEmpty;
  String show() => 'cakupan ok=$ok terminasi=$termination halaman=$pagesFetched/$maxPages paling_awal=$oldestEpoch dibutuhkan_awal=$requiredStartEpoch '
      'paling_akhir=$newestEpoch dibutuhkan_akhir=$requiredEndEpoch lebih_pendek_dari_riwayat_penuh=$shorterThanFullHistory gagal=${failures.join('|')} catatan=${notes.join('|')}';
}

const _knownTerminations = {'batas_halaman', 'halaman_kosong', 'halaman_berulang', 'halaman_terlalu_pendek', 'tanpa_kemajuan'};

CoverageReport checkCoverage(List<Candle> candles,
    {required String termination, required int t0Ms, required int eMs, int step = 900, int warm = 600, required int maxPages, required int pagesFetched}) {
  final fails = <String>[], notes = <String>[];
  final reqStart = (t0Ms - warm * step * 1000) ~/ 1000;
  final reqEnd = eMs ~/ 1000;
  final oldest = candles.isEmpty ? null : candles.first.t.millisecondsSinceEpoch ~/ 1000;
  final newest = candles.isEmpty ? null : candles.last.t.millisecondsSinceEpoch ~/ 1000;
  final limit = termination == 'batas_halaman';
  final startOk = oldest != null && oldest <= reqStart;
  if (candles.isEmpty) fails.add('cakupan_seri_kosong');
  if (!_knownTerminations.contains(termination)) fails.add('terminasi_pagination_tidak_dikenal terminasi=$termination');
  if (!startOk && candles.isNotEmpty) {
    fails.add(limit
        ? 'maxPages_tercapai_data_masih_dibutuhkan halaman=$pagesFetched/$maxPages paling_awal=$oldest dibutuhkan<=$reqStart'
        : 'riwayat_tidak_mencakup_T0_warmup terminasi=$termination paling_awal=$oldest dibutuhkan<=$reqStart');
  }
  if (newest == null || newest < reqEnd) fails.add('seri_tidak_mencakup_E paling_akhir=$newest dibutuhkan>=$reqEnd');
  final shorter = _knownTerminations.contains(termination);
  if (startOk && shorter) {
    notes.add(limit
        ? 'maxPages_tercapai_tetapi_T0_warmup_tercakup'
        : 'terminasi_${termination}_dengan_T0_warmup_tercakup_seri_lebih_pendek_dari_riwayat_sumber_dilaporkan');
  }
  return CoverageReport(oldest, newest, termination, pagesFetched, maxPages, reqStart, reqEnd, limit, shorter, fails, notes);
}
