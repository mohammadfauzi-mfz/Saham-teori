// H3.3.2: penggabungan halaman candle Deriv (murni, tanpa jaringan) + pagination dengan overlap >= 3 candle + validasi grid/gap.
// Tidak mengimpor simulator outcome. Tidak menggeser timestamp, tidak membuat candle sintetis, tidak memilih versi konflik secara diam-diam.
import 'package:saham_teori/data.dart';

class RawCandle {
  final int epoch;
  final double o, h, l, c;
  const RawCandle(this.epoch, this.o, this.h, this.l, this.c);
  bool get flat => o == h && h == l && l == c;
  bool sameOhlc(RawCandle x) => o == x.o && h == x.h && l == x.l && c == x.c;
  bool get valid => o.isFinite && h.isFinite && l.isFinite && c.isFinite && h >= l && h >= o && h >= c && l <= o && l <= c;
  String show() => 'epoch=$epoch o=$o h=$h l=$l c=$c';
}

class RawPage {
  final Object reqEnd; // 'latest' atau epoch detik
  final List<RawCandle> candles;
  const RawPage(this.reqEnd, this.candles);
}

class Excluded {
  final int epoch;
  final RawCandle? candle;
  final String reason;
  const Excluded(this.epoch, this.candle, this.reason);
  @override
  String toString() => '$epoch ${candle?.show() ?? ''} alasan=$reason';
}

class Conflict {
  final int epoch;
  final List<RawCandle> versions;
  const Conflict(this.epoch, this.versions);
}

class EdgeDiff {
  final int epoch;
  final RawCandle edge, chosen;
  const EdgeDiff(this.epoch, this.edge, this.chosen);
}

class GapInfo {
  final int fromEpoch, toEpoch, slots;
  final String? reason; // null = belum terjelaskan
  const GapInfo(this.fromEpoch, this.toEpoch, this.slots, this.reason);
}

/// Menerima epoch slot yang kosong; mengembalikan alasan bila gap terjelaskan, null bila belum.
typedef GapPolicy = String? Function(List<int> missingSlots);

String? noKnownGaps(List<int> m) => null;

/// Gap yang diizinkan secara eksplisit (daftar disetujui pengguna): [fromEpoch, toEpoch] inklusif untuk slot kosong.
GapPolicy approvedGaps(List<List<int>> ranges, String reason) => (m) {
      for (final r in ranges) {
        if (m.every((e) => e >= r[0] && e <= r[1])) return reason;
      }
      return null;
    };

/// Jadwal pasar FX/emas yang bersifat umum: akhir pekan (Jumat >= 16:00 UTC s.d. Minggu) dan jeda harian <= 5 slot pada jam 21-22 UTC.
/// Libur khusus TIDAK dianggap terjelaskan (harus disetujui eksplisit lewat approvedGaps).
String? fxClosureGaps(List<int> m) {
  DateTime d(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true);
  bool wk(int e) {
    final t = d(e);
    return t.weekday == DateTime.saturday || t.weekday == DateTime.sunday || (t.weekday == DateTime.friday && t.hour >= 16);
  }

  if (m.every(wk)) return 'akhir_pekan';
  if (m.length <= 5 && m.every((e) => d(e).hour == 21 || d(e).hour == 22)) return 'jeda_harian';
  return null;
}

GapPolicy composeGapPolicies(List<GapPolicy> ps) => (m) {
      for (final p in ps) {
        final r = p(m);
        if (r != null) return r;
      }
      return null;
    };

class PaginationReport {
  int pages = 0, emptyPages = 0, repeatedPages = 0, rawCandles = 0, duplicateVersions = 0, finalCount = 0, flatInterior = 0, flatEdgeOnly = 0;
  String termination = 'tidak_ada';
  final conflicts = <Conflict>[];
  final excluded = <Excluded>[];
  final edgeDiffs = <EdgeDiff>[];
  final gaps = <GapInfo>[];
  final failures = <String>[];
  bool get ok => failures.isEmpty;
  int get unexplainedGaps => gaps.where((g) => g.reason == null).length;
  String summary() => 'halaman=$pages kosong=$emptyPages berulang=$repeatedPages mentah=$rawCandles versi_duplikat=$duplicateVersions konflik=${conflicts.length} '
      'dikecualikan=${excluded.length} beda_tepi=${edgeDiffs.length} gap_terjelaskan=${gaps.where((g) => g.reason != null).length} gap_belum_terjelaskan=$unexplainedGaps '
      'flat_interior=$flatInterior flat_hanya_tepi=$flatEdgeOnly akhir=$finalCount terminasi=$termination ok=$ok';
}

class MergeResult {
  final List<Candle> candles;
  final PaginationReport report;
  const MergeResult(this.candles, this.report);
}

class _Ver {
  final RawCandle c;
  final bool interior;
  _Ver(this.c, this.interior);
}

String _sig(List<RawCandle> cs) => cs.map((c) => '${c.epoch}:${c.o}:${c.h}:${c.l}:${c.c}').join('|');

List<RawCandle> _sorted(List<RawCandle> cs) {
  final idx = List<int>.generate(cs.length, (i) => i);
  idx.sort((a, b) => cs[a].epoch != cs[b].epoch ? cs[a].epoch.compareTo(cs[b].epoch) : a.compareTo(b));
  return [for (final i in idx) cs[i]];
}

/// Menggabungkan halaman. Hasil tidak bergantung urutan halaman input.
/// Pilihan versi: hanya versi INTERIOR (bukan candle pertama/terakhir mentah halaman). Dua versi interior berbeda = konflik (gagal).
/// Candle yang hanya ada sebagai tepi halaman dikecualikan (dilaporkan). Candle off-grid dikecualikan (dilaporkan, tidak digeser).
MergeResult mergePages(List<RawPage> pagesIn, {int step = 900, int minOverlap = 3, GapPolicy gapPolicy = noKnownGaps}) {
  final rep = PaginationReport();
  final seenSig = <String>{};
  final pages = <List<RawCandle>>[];
  for (final p in pagesIn) {
    if (p.candles.isEmpty) {
      rep.emptyPages++;
      continue;
    }
    final s = _sorted(p.candles);
    if (!seenSig.add(_sig(s))) {
      rep.repeatedPages++;
      continue;
    }
    pages.add(s);
  }
  pages.sort((a, b) {
    final c = a.first.epoch.compareTo(b.first.epoch);
    if (c != 0) return c;
    final d = a.last.epoch.compareTo(b.last.epoch);
    return d != 0 ? d : _sig(a).compareTo(_sig(b));
  });
  rep.pages = pages.length;
  final vers = <int, List<_Ver>>{};
  final offSeen = <String>{};
  final badSeen = <String>{};
  for (final pg in pages) {
    rep.rawCandles += pg.length;
    for (var i = 0; i < pg.length; i++) {
      final c = pg[i];
      final edge = i == 0 || i == pg.length - 1;
      if (c.epoch % step != 0) {
        if (offSeen.add('${c.epoch}:${c.o}:${c.h}:${c.l}:${c.c}')) rep.excluded.add(Excluded(c.epoch, c, 'off_grid'));
        continue;
      }
      if (!c.valid) {
        if (badSeen.add(c.show())) {
          rep.excluded.add(Excluded(c.epoch, c, 'ohlc_tidak_valid'));
          rep.failures.add('ohlc_tidak_valid epoch=${c.epoch}');
        }
        continue;
      }
      vers.putIfAbsent(c.epoch, () => []).add(_Ver(c, !edge));
    }
  }
  // pemeriksaan overlap berantai antar halaman berurutan
  List<int> gridOf(List<RawCandle> pg) => [for (final c in pg) if (c.epoch % step == 0) c.epoch];
  for (var k = 1; k < pages.length; k++) {
    final later = gridOf(pages[k]);
    final earlier = gridOf(pages[k - 1]).toSet();
    final need = later.length < minOverlap ? later.length : minOverlap;
    var shared = 0;
    for (var i = 0; i < need; i++) {
      if (earlier.contains(later[i])) shared++;
    }
    if (need == 0 || shared < need) {
      rep.failures.add('overlap_halaman_kurang halaman=$k bersama=$shared dibutuhkan=$need');
    }
  }
  final canon = <RawCandle>[];
  final epochs = vers.keys.toList()..sort();
  for (final e in epochs) {
    final vs = vers[e]!;
    rep.duplicateVersions += vs.length - 1;
    final interior = vs.where((v) => v.interior).toList();
    if (interior.isEmpty) {
      rep.excluded.add(Excluded(e, vs.first.c, 'tepi_halaman_tanpa_versi_interior'));
      if (vs.first.c.flat) rep.flatEdgeOnly++;
      continue;
    }
    final chosen = interior.first.c;
    if (interior.any((v) => !v.c.sameOhlc(chosen))) {
      rep.conflicts.add(Conflict(e, [for (final v in vs) v.c]));
      rep.failures.add('konflik_ohlc_interior epoch=$e');
      continue;
    }
    for (final v in vs) {
      if (!v.interior && !v.c.sameOhlc(chosen)) rep.edgeDiffs.add(EdgeDiff(e, v.c, chosen));
    }
    if (chosen.flat) rep.flatInterior++;
    canon.add(chosen);
  }
  // gap pada seri kanonik
  for (var i = 1; i < canon.length; i++) {
    final a = canon[i - 1].epoch, b = canon[i].epoch;
    if (b - a > step) {
      final miss = <int>[for (var t = a + step; t < b; t += step) t];
      rep.gaps.add(GapInfo(a, b, miss.length, gapPolicy(miss)));
    }
  }
  if (rep.unexplainedGaps > 0) rep.failures.add('gap_belum_terjelaskan jumlah=${rep.unexplainedGaps}');
  if (canon.isEmpty) rep.failures.add('seri_kosong');
  rep.finalCount = canon.length;
  return MergeResult([for (final c in canon) Candle(DateTime.fromMillisecondsSinceEpoch(c.epoch * 1000, isUtc: true), c.o, c.h, c.l, c.c, 0)], rep);
}

typedef PageSource = Future<RawPage> Function(Object end);

/// Mengambil halaman mundur dengan overlap [minOverlap] candle: `end` halaman berikut = epoch candle grid ke-[minOverlap] halaman ini + step - 1,
/// sehingga tiga candle pertama halaman ini muncul kembali pada halaman berikut (dua di antaranya interior). Tidak mengasumsikan ukuran halaman.
/// Perlindungan: halaman kosong, halaman berulang, tanpa kemajuan, halaman terlalu pendek, batas [maxPages].
Future<MergeResult> fetchValidated(PageSource src,
    {int step = 900, int maxPages = 16, int minOverlap = 3, GapPolicy gapPolicy = noKnownGaps, Future<void> Function()? pause}) async {
  final pages = <RawPage>[];
  final seen = <String>{};
  Object end = 'latest';
  var term = 'batas_halaman';
  var repeated = 0, empty = 0;
  int? prevFirst;
  for (var pg = 0; pg < maxPages; pg++) {
    final p = await src(end);
    if (p.candles.isEmpty) {
      empty++;
      term = 'halaman_kosong';
      break;
    }
    final sorted = _sorted(p.candles);
    if (!seen.add(_sig(sorted))) {
      repeated++;
      term = 'halaman_berulang';
      break;
    }
    pages.add(RawPage(p.reqEnd, sorted));
    final grid = [for (final c in sorted) if (c.epoch % step == 0) c.epoch];
    if (grid.length < minOverlap) {
      term = 'halaman_terlalu_pendek';
      break;
    }
    if (prevFirst != null && grid.first >= prevFirst) {
      term = 'tanpa_kemajuan';
      break;
    }
    prevFirst = grid.first;
    end = grid[minOverlap - 1] + step - 1;
    if (pause != null) await pause();
  }
  final m = mergePages(pages, step: step, minOverlap: minOverlap, gapPolicy: gapPolicy);
  m.report.termination = term;
  m.report.repeatedPages += repeated;
  m.report.emptyPages += empty;
  return m;
}

/// Kebijakan gap per instrumen. `approvedGapRanges` kosong sampai pengguna menyetujui daftar gap tertentu secara eksplisit.
const List<List<int>> approvedGapRanges = <List<int>>[];
GapPolicy gapPolicyFor(String code) =>
    composeGapPolicies([approvedGaps(approvedGapRanges, 'disetujui_pengguna'), if (code != 'BTCUSD') fxClosureGaps]);
