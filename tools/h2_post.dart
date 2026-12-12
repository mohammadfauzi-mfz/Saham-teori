// H2.1.1 — PASCAPROSES inventaris H2.1 (read-only; TANPA outcome, TANPA data baru). Murni Dart; dijalankan `dart tools/h2_post.dart <events.csv> <outdir> <sha>`.
// Sumber: events.csv dari artifact "h2-inventory-out" run 48905798394. Tidak memakai harga, hasil trade, atau outcome apa pun.
//
// Sampel utama: OB tersentuh, bukan ambigu A1, klasifikasi HTF sama pada jam buka dan jam tutup candle sentuhan, bias != netral/NA,
// bukan tersensor (punya >= 80 candle ke depan), lalu dijarangkan dengan jarak >= 80 candle (satu sampel untuk horizon 24 dan 80).
// Metode utama (ditetapkan di awal, bukan dari outcome): kronologis dari awal. Metode lain hanya sensitivitas.
//
// Keterbatasan CSV: tidak memuat indeks candle. Jarak 80 candle M15 didekati dengan 20 jam jam-dinding; untuk XAUUSD jam penutupan akhir pekan
// (Jumat 21:00 - Minggu 22:00 UTC, aproksimasi) dikurangkan agar jarak tidak melebihi jumlah candle sebenarnya. Pendekatan ini divalidasi dengan
// mereproduksi indep(80) H2.1 (semua tersentuh, semua arah): XAUUSD 209, BTCUSD 317.
import 'dart:io';
import 'dart:math' as math;

const gapCandles = 80;
const candleMs = 15 * 60 * 1000;
const gapMs = gapCandles * candleMs;
const seedMain = 20261212;
const nSeeds = 200;

// Dari laporan H2.1 (run 48905798394) untuk validasi silang dan sensor.
const h21Touched = {'XAUUSD': 1193, 'BTCUSD': 1803};
const h21A1 = {'XAUUSD': 137, 'BTCUSD': 214};
const h21Indep80 = {'XAUUSD': 209, 'BTCUSD': 317};
const h21Censor80 = {'XAUUSD': 6, 'BTCUSD': 4}; // tersentuh - "horizon80 cukup"
const h21Clean = {
  'XAUUSD|60m': [584, 465],
  'XAUUSD|4h': [567, 488],
  'BTCUSD|60m': [911, 657],
  'BTCUSD|4h': [839, 747],
};
const h21AmbHtf = {'XAUUSD|60m': 9, 'XAUUSD|4h': 1, 'BTCUSD|60m': 27, 'BTCUSD|4h': 4};
const h21End = {'XAUUSD': '2026-12-11T20:45:00Z', 'BTCUSD': '2026-12-12T00:15:00Z'};

class Ev {
  final String code, id;
  final int dir, touchMs, b60o, b60c, b4o, b4c, oos;
  final bool a1;
  Ev(this.code, this.id, this.dir, this.touchMs, this.a1, this.b60o, this.b60c, this.b4o, this.b4c, this.oos);
  int bo(String h) => h == '60m' ? b60o : b4o;
  int bc(String h) => h == '60m' ? b60c : b4c;
}

int _i(String s) => s.isEmpty ? 9 : int.parse(s);

/// Selisih waktu efektif (ms) dikurangi jam penutupan akhir pekan untuk XAUUSD.
int eff(String code, int t1, int t2) {
  var d = t2 - t1;
  if (code != 'XAUUSD') return d;
  final a = DateTime.fromMillisecondsSinceEpoch(t1, isUtc: true);
  var wk = DateTime.utc(a.year, a.month, a.day).subtract(Duration(days: a.weekday - 1));
  while (wk.millisecondsSinceEpoch <= t2) {
    final fri = wk.add(const Duration(days: 4, hours: 21)).millisecondsSinceEpoch;
    final sun = wk.add(const Duration(days: 6, hours: 22)).millisecondsSinceEpoch;
    final int ov = (math.min(t2, sun) - math.max(t1, fri)).toInt();
    if (ov > 0) d -= ov;
    wk = wk.add(const Duration(days: 7));
  }
  return d;
}

List<Ev> thinFwd(String code, List<Ev> s) {
  final out = <Ev>[];
  for (final e in s) {
    if (out.isEmpty || eff(code, out.last.touchMs, e.touchMs) >= gapMs) out.add(e);
  }
  return out;
}

List<Ev> thinBwd(String code, List<Ev> s) {
  final out = <Ev>[];
  for (final e in s.reversed) {
    if (out.isEmpty || eff(code, e.touchMs, out.last.touchMs) >= gapMs) out.add(e);
  }
  return out.reversed.toList();
}

List<Ev> thinRnd(String code, List<Ev> s, int seed) {
  final idx = [for (var i = 0; i < s.length; i++) i]..shuffle(math.Random(seed));
  final acc = <Ev>[];
  for (final i in idx) {
    final e = s[i];
    var ok = true;
    for (final a in acc) {
      final lo = a.touchMs < e.touchMs ? a : e, hi = a.touchMs < e.touchMs ? e : a;
      if (eff(code, lo.touchMs, hi.touchMs) < gapMs) {
        ok = false;
        break;
      }
    }
    if (ok) acc.add(e);
  }
  acc.sort((a, b) => a.touchMs.compareTo(b.touchMs));
  return acc;
}

String pc(num x) => '${(x * 100).toStringAsFixed(1)}%';

void main(List<String> args) {
  final lines = File(args[0]).readAsLinesSync();
  final outDir = Directory(args[1])..createSync(recursive: true);
  final sha = args.length > 2 ? args[2] : '?';
  final all = <Ev>[];
  final ids = <String>{};
  var dup = 0;
  for (final l in lines.skip(1)) {
    if (l.trim().isEmpty) continue;
    final c = l.split(',');
    if (c[1] != '15m') continue; // fokus: M15
    final id = '${c[0]}|${c[1]}|${c[2]}|${c[3]}|${c[4]}';
    if (!ids.add(id)) dup++;
    if (c[7] != 'touched') continue;
    all.add(Ev(c[0], id, int.parse(c[2]), int.parse(c[8]), c[9] == '1', _i(c[10]), _i(c[11]), _i(c[12]), _i(c[13]), int.parse(c[14])));
  }
  final b = StringBuffer();
  b.writeln('# H2.1.1 — Pascaproses inventaris (tanpa outcome, tanpa data baru)\n');
  b.writeln('Sumber: artifact `h2-inventory-out` run 48905798394, commit H2.1 `$sha`. Hanya baris M15. Duplikasi identitas OB di CSV (semua OB, bukan hanya tersentuh): **$dup**.\n');

  final checks = <String>[];
  for (final code in ['XAUUSD', 'BTCUSD']) {
    final ev = all.where((e) => e.code == code).toList()..sort((a, b) => a.touchMs.compareTo(b.touchMs));
    final okT = ev.length == h21Touched[code];
    final a1 = ev.where((e) => e.a1).length;
    checks.add('- $code: tersentuh ${ev.length} (H2.1: ${h21Touched[code]}) ${okT ? 'OK' : '**BEDA**'}; A1 $a1 (H2.1: ${h21A1[code]}) ${a1 == h21A1[code] ? 'OK' : '**BEDA**'}.');
    // reproduksi indep(80) H2.1: semua tersentuh, semua arah, kronologis dari awal
    final rep = thinFwd(code, ev).length;
    checks.add('- $code: reproduksi indep(80) H2.1 (semua tersentuh, kronologis, jarak ${gapCandles} candle ≈ ${gapCandles * 15 / 60} jam): $rep (H2.1: ${h21Indep80[code]}) ${rep == h21Indep80[code] ? 'COCOK' : '**selisih ${rep - h21Indep80[code]!}** (aproksimasi jarak berbasis waktu)'}.');
    // IS sebelum OOS (kronologis)
    final isMax = ev.where((e) => e.oos == 0).map((e) => e.touchMs).fold<int>(0, (a, b) => a > b ? a : b);
    final oosMin = ev.where((e) => e.oos == 1).map((e) => e.touchMs).fold<int>(1 << 60, (a, b) => a < b ? a : b);
    checks.add('- $code: IS maksimum ${DateTime.fromMillisecondsSinceEpoch(isMax, isUtc: true).toIso8601String()} < OOS minimum ${DateTime.fromMillisecondsSinceEpoch(oosMin, isUtc: true).toIso8601String()}: ${isMax < oosMin ? 'KRONOLOGIS' : '**TUMPANG TINDIH**'}.');
  }
  b.writeln('## Validasi silang terhadap H2.1 dan integritas\n');
  for (final c in checks) {
    b.writeln(c);
  }

  final rows = StringBuffer();
  rows.writeln('| instr | HTF | bersih searah | bersih berlawanan | tersensor (dikeluarkan) | sampel pra-penjarangan (searah/berlawanan, % searah) | metode | n | searah | berlawanan | % searah | Δ% searah vs pra | IS searah | IS berlawanan | OOS searah | OOS berlawanan |');
  rows.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|');
  final rnd = StringBuffer();
  rnd.writeln('| instr | HTF | n acak (min/median/maks) | % searah acak (min / P2,5 / median / P97,5 / maks) | % searah kronologis-awal | di luar P2,5–P97,5? | rentang % searah antar 3 metode (poin) |');
  rnd.writeln('|---|---|---|---|---|---|---|');
  final val = StringBuffer();

  for (final code in ['XAUUSD', 'BTCUSD']) {
    final evAll = all.where((e) => e.code == code).toList()..sort((a, b) => a.touchMs.compareTo(b.touchMs));
    final k = h21Censor80[code]!;
    final cens = evAll.sublist(evAll.length - k);
    final keep = evAll.sublist(0, evAll.length - k);
    final tie = cens.isNotEmpty && keep.isNotEmpty && keep.last.touchMs == cens.first.touchMs;
    val.writeln('- $code: tersensor (<80 candle ke depan) = $k event terakhir menurut waktu sentuhan (${DateTime.fromMillisecondsSinceEpoch(cens.first.touchMs, isUtc: true).toIso8601String()} .. ${DateTime.fromMillisecondsSinceEpoch(cens.last.touchMs, isUtc: true).toIso8601String()}); akhir data H2.1 ${h21End[code]}; '
        'batas gugus-sama-waktu terpotong: ${tie ? '**YA (periksa)**' : 'tidak'}. Event tersensor DIKELUARKAN dari sampel outcome (bukan dihitung gagal).');
    for (final h in ['60m', '4h']) {
      final key = '$code|$h';
      // bersih = bukan A1 dan klasifikasi (searah/berlawanan/netral/NA) sama pada jam buka dan tutup
      String cls(Ev e, int bb) => bb == 9 ? 'na' : (bb == 0 ? 'neutral' : (bb == e.dir ? 'aligned' : 'opposed'));
      final clean = evAll.where((e) {
        final c0 = cls(e, e.bo(h)), c1 = cls(e, e.bc(h));
        return (c0 == 'aligned' || c0 == 'opposed') && c0 == c1 && !e.a1;
      }).toList();
      final cA = clean.where((e) => cls(e, e.bo(h)) == 'aligned').length, cO = clean.length - cA;
      final expect = h21Clean[key]!;
      val.writeln('- $key: bersih searah/berlawanan $cA/$cO (H2.1: ${expect[0]}/${expect[1]}) ${cA == expect[0] && cO == expect[1] ? 'COCOK' : '**BEDA**'}; ambigu waktu-HTF dihitung ulang: '
          '${evAll.where((e) => cls(e, e.bo(h)) != cls(e, e.bc(h))).length} (H2.1: ${h21AmbHtf[key]}).');
      final pre = clean.where((e) => e.touchMs <= keep.last.touchMs).toList(); // buang tersensor
      final censHere = clean.length - pre.length;
      final pa = pre.where((e) => cls(e, e.bo(h)) == 'aligned').length;
      final preShare = pre.isEmpty ? 0.0 : pa / pre.length;

      void row(String name, List<Ev> s) {
        final a = s.where((e) => cls(e, e.bo(h)) == 'aligned').toList(), o = s.where((e) => cls(e, e.bo(h)) == 'opposed').toList();
        final share = s.isEmpty ? 0.0 : a.length / s.length;
        // validasi: tidak ada identitas ganda, jarak >= gap
        final u = s.map((e) => e.id).toSet().length;
        if (u != s.length) val.writeln('  - **$key $name: ID ganda dalam sampel!**');
        rows.writeln('| $code | $h | $cA | $cO | $censHere | ${pa}/${pre.length - pa} (${pc(preShare)}) | $name | ${s.length} | ${a.length} | ${o.length} | ${pc(share)} | ${((share - preShare) * 100).toStringAsFixed(1)} | '
            '${a.where((e) => e.oos == 0).length} | ${o.where((e) => e.oos == 0).length} | ${a.where((e) => e.oos == 1).length} | ${o.where((e) => e.oos == 1).length} |');
      }

      final f = thinFwd(code, pre), bw = thinBwd(code, pre), r1 = thinRnd(code, pre, seedMain);
      row('kronologis-awal (UTAMA)', f);
      row('kronologis-akhir', bw);
      row('acak seed $seedMain', r1);

      final shares = <double>[], ns = <int>[];
      for (var sd = 1; sd <= nSeeds; sd++) {
        final r = thinRnd(code, pre, seedMain + sd);
        ns.add(r.length);
        shares.add(r.where((e) => cls(e, e.bo(h)) == 'aligned').length / r.length);
      }
      shares.sort();
      ns.sort();
      double q(double p) => shares[((shares.length - 1) * p).round()];
      final sf = f.where((e) => cls(e, e.bo(h)) == 'aligned').length / f.length;
      final sb = bw.where((e) => cls(e, e.bo(h)) == 'aligned').length / bw.length;
      final sr = r1.where((e) => cls(e, e.bo(h)) == 'aligned').length / r1.length;
      final range = ([sf, sb, sr]..sort());
      rnd.writeln('| $code | $h | ${ns.first}/${ns[ns.length ~/ 2]}/${ns.last} | ${pc(shares.first)} / ${pc(q(0.025))} / ${pc(q(0.5))} / ${pc(q(0.975))} / ${pc(shares.last)} | ${pc(sf)} | '
          '${(sf < q(0.025) || sf > q(0.975)) ? 'YA' : 'tidak'} | ${((range.last - range.first) * 100).toStringAsFixed(1)} |');
      // validasi jarak dan keunikan sampel utama
      for (var i = 1; i < f.length; i++) {
        if (eff(code, f[i - 1].touchMs, f[i].touchMs) < gapMs) val.writeln('  - **$key: jarak < $gapCandles candle di sampel utama!**');
      }
      // CSV sampel utama (hanya identitas dan kelas; tanpa outcome)
      final sink = File('${outDir.path}/sample_${code}_$h.csv').openWrite();
      sink.writeln('id,touchMs,class,oos');
      for (final e in f) {
        sink.writeln('${e.id},${e.touchMs},${cls(e, e.bo(h))},${e.oos}');
      }
      sink.close();
    }
  }

  b.writeln('\n## Validasi sampel dan sensor\n');
  b.write(val);
  b.writeln('\n## Sampel utama dan tiga metode penjarangan (jarak >= $gapCandles candle, satu sampel untuk horizon 24 dan 80)\n');
  b.write(rows);
  b.writeln('\n## Sensitivitas terhadap metode penjarangan (acak berulang, $nSeeds seed tetap: $seedMain+1..$nSeeds)\n');
  b.write(rnd);
  b.writeln('\nCatatan: sampel utama adalah SATU himpunan event untuk horizon 24 dan 80 (tidak ada sampel terpisah per horizon). '
      '"Δ% searah vs pra" = porsi searah sesudah penjarangan dikurangi sebelum (pra = bersih, tidak tersensor). Tidak ada outcome yang dibaca atau dihitung.');
  File('${outDir.path}/report.md').writeAsStringSync(b.toString());
  stdout.writeln(b.toString());
}
