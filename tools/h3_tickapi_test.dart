// H3.3.11 audit semantik ticks_history (resolusi, urutan, duplikasi epoch, start/end inklusif, count, batas halaman, pagination dengan overlap).
// Hanya dipicu research/triggers/H3_TICKAPI.trigger. Hanya baca; tanpa event/outcome; tidak menyimpan data; mencetak ringkasan, bukan seluruh tick.
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/deriv_fetch.dart';

String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');

class _T {
  final int t;
  final double p;
  const _T(this.t, this.p);
  String get key => '$t|$p';
}

class _H {
  final List<_T> ticks;
  final bool intTimes;
  final bool lenMatch;
  const _H(this.ticks, this.intTimes, this.lenMatch);
}

Future<_H?> _hist(DerivClient c, String sym, Map<String, Object> extra, StringBuffer out, String label) async {
  try {
    final j = await c.req({'ticks_history': sym, 'style': 'ticks', ...extra});
    final h = j['history'];
    if (h is! Map || h['times'] is! List || h['prices'] is! List) {
      out.writeln('$label: TANPA history.times/prices');
      return null;
    }
    final tl = h['times'] as List, pl = h['prices'] as List;
    final n = tl.length < pl.length ? tl.length : pl.length;
    return _H([for (var i = 0; i < n; i++) _T((tl[i] as num).toInt(), (pl[i] as num).toDouble())], tl.every((e) => e is int), tl.length == pl.length);
  } catch (e) {
    out.writeln('$label: GALAT $e');
    return null;
  }
}

String _sum(List<_T> x) {
  if (x.isEmpty) return 'n=0';
  var nonDec = true, strict = true;
  for (var i = 1; i < x.length; i++) {
    if (x[i].t < x[i - 1].t) nonDec = false;
    if (x[i].t <= x[i - 1].t) strict = false;
  }
  final by = <int, List<double>>{};
  for (final k in x) {
    (by[k.t] ??= []).add(k.p);
  }
  var maxMult = 0, multEpochs = 0, multDiffPrice = 0;
  for (final v in by.values) {
    if (v.length > maxMult) maxMult = v.length;
    if (v.length > 1) {
      multEpochs++;
      if (v.toSet().length > 1) multDiffPrice++;
    }
  }
  return 'n=${x.length} pertama=${_ts(x.first.t)} terakhir=${_ts(x.last.t)} urut_tak_menurun=$nonDec urut_ketat=$strict epoch_unik=${by.length} mult_maks=$maxMult epoch_multi=$multEpochs epoch_multi_harga_beda=$multDiffPrice';
}

List<String> _keys(List<_T> x) => [for (final k in x) k.key];
bool _same(List<_T> a, List<_T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].t != b[i].t || a[i].p != b[i].p) return false;
  }
  return true;
}

bool _sameMultiset(List<_T> a, List<_T> b) {
  final x = _keys(a)..sort(), y = _keys(b)..sort();
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// Pagination mundur dari [end]. overlap=true: end berikutnya = epoch tertua halaman (kelompok epoch tepi diganti isi halaman baru);
/// overlap=false: end berikutnya = epoch tertua - 1 (tanpa overlap).
Future<List<_T>?> _paged(DerivClient c, String sym, int start, int end, int k, bool overlap, StringBuffer out, String label) async {
  var acc = <_T>[];
  var e = end;
  int? prevMin;
  for (var i = 0; i < 80; i++) {
    final h = await _hist(c, sym, {'start': start, 'end': e, 'count': k}, out, '$label p$i');
    if (h == null) return null;
    final p = h.ticks;
    if (p.isEmpty) break;
    final mn = p.first.t;
    if (overlap && prevMin != null) {
      acc = [...p, ...acc.where((x) => x.t != prevMin)];
    } else {
      acc = [...p, ...acc];
    }
    if (p.length < k) break;
    if (prevMin != null && mn >= prevMin) {
      out.writeln('$label: TANPA KEMAJUAN mn=$mn prevMin=$prevMin');
      return acc;
    }
    prevMin = mn;
    e = overlap ? mn : mn - 1;
  }
  return acc;
}

Future<void> _symbol(DerivClient c, String code, int dayEpoch, StringBuffer out) async {
  final sym = derivSymbol(code);
  final b = dayEpoch + 14 * 3600; // 14:00 UTC
  out.writeln('\n## $code ($sym) jendela ${_ts(b)} .. ${_ts(b + 899)}');
  final ref = await _hist(c, sym, {'start': b, 'end': b + 899, 'count': 5000}, out, 'E1');
  if (ref == null) return;
  out.writeln('E1 referensi (count=5000): ${_sum(ref.ticks)} times_int=${ref.intTimes} panjang_sama=${ref.lenMatch}');
  final again = await _hist(c, sym, {'start': b, 'end': b + 899, 'count': 5000}, out, 'E6');
  out.writeln('E6 ulang identik urutan+harga: ${again != null && _same(ref.ticks, again.ticks)}');

  // E2 count: n terakhir dalam jendela?
  final c100 = await _hist(c, sym, {'start': b, 'end': b + 899, 'count': 100}, out, 'E2');
  if (c100 != null) {
    final tail = ref.ticks.length >= 100 ? ref.ticks.sublist(ref.ticks.length - 100) : ref.ticks;
    out.writeln('E2 count=100: n=${c100.ticks.length} sama_dengan_100_terakhir_referensi=${_same(c100.ticks, tail)}');
  }
  // E2b batas jumlah per respons pada jendela 4 jam
  final big = b - 3600;
  for (final cnt in [1999, 2000, 2001, 5000]) {
    final h = await _hist(c, sym, {'start': big, 'end': big + 4 * 3600, 'count': cnt}, out, 'E2b$cnt');
    if (h != null) out.writeln('E2b jendela 4 jam count=$cnt: ${_sum(h.ticks)}');
  }

  // E3 inklusivitas start/end terhadap epoch dengan multiplisitas
  final by = <int, int>{};
  for (final k in ref.ticks) {
    by[k.t] = (by[k.t] ?? 0) + 1;
  }
  final epochs = by.keys.toList()..sort();
  var tk = epochs[epochs.length ~/ 2];
  for (final ep in epochs) {
    if (by[ep]! > by[tk]!) tk = ep;
  }
  final m = by[tk]!;
  out.writeln('E3 epoch uji ${_ts(tk)} multiplisitas_di_referensi=$m');
  for (final q in <String, Map<String, Object>>{
    '[tk,tk]': {'start': tk, 'end': tk, 'count': 5000},
    '[tk+1,tk+5]': {'start': tk + 1, 'end': tk + 5, 'count': 5000},
    '[tk-5,tk-1]': {'start': tk - 5, 'end': tk - 1, 'count': 5000},
    'end=tk count=1': {'start': b, 'end': tk, 'count': 1},
    'end=tk count=m': {'start': b, 'end': tk, 'count': m},
    'start=tk end=b+899 count=1': {'start': tk, 'end': b + 899, 'count': 1},
  }.entries) {
    final h = await _hist(c, sym, q.value, out, 'E3 ${q.key}');
    if (h != null) out.writeln('E3 ${q.key}: n=${h.ticks.length} epoch=${h.ticks.map((x) => x.t - tk).toList()} harga_cocok_referensi=${h.ticks.every((x) => ref.ticks.any((r) => r.t == x.t && r.p == x.p))}');
  }
  // E3b start > end
  final inv = await _hist(c, sym, {'start': b + 100, 'end': b, 'count': 10}, out, 'E3b start>end');
  if (inv != null) out.writeln('E3b start>end: n=${inv.ticks.length}');

  // E4 pagination
  for (final k in [100, 37]) {
    for (final ov in [true, false]) {
      final label = 'E4 k=$k ${ov ? 'overlap' : 'tanpa_overlap'}';
      final r = await _paged(c, sym, b, b + 899, k, ov, out, label);
      if (r == null) continue;
      out.writeln('$label: n=${r.length} referensi=${ref.ticks.length} urutan_identik=${_same(r, ref.ticks)} multiset_sama=${_sameMultiset(r, ref.ticks)}');
    }
  }
}

void main() {
  test('H3.3.11 audit semantik ticks_history', () async {
    final out = StringBuffer('# H3.3.11 audit semantik ticks_history (hanya baca)\n');
    final day = DateTime.utc(2026, 12, 10).millisecondsSinceEpoch ~/ 1000;
    final c = DerivClient(pauseMs: 1500);
    await c.open();
    try {
      await _symbol(c, 'XAUUSD', day, out);
      await _symbol(c, 'BTCUSD', day, out);
      // E5 jendela kosong yang valid (XAUUSD Sabtu)
      final sat = DateTime.utc(2026, 12, 12, 10).millisecondsSinceEpoch ~/ 1000;
      final h = await _hist(c, derivSymbol('XAUUSD'), {'start': sat, 'end': sat + 899, 'count': 5000}, out, 'E5');
      if (h != null) {
        final inside = h.ticks.where((x) => x.t >= sat && x.t <= sat + 899).length, before = h.ticks.where((x) => x.t < sat).length, after = h.ticks.where((x) => x.t > sat + 899).length;
        out.writeln('\nE5 jendela kosong XAUUSD Sabtu: ${_sum(h.ticks)} di_dalam=$inside sebelum_start=$before sesudah_end=$after');
      }
      // E5b: jendela kosong dengan count kecil, dan jendela kosong tanpa count
      final h2 = await _hist(c, derivSymbol('XAUUSD'), {'start': sat, 'end': sat + 899, 'count': 5}, out, 'E5b');
      if (h2 != null) out.writeln('E5b count=5: ${_sum(h2.ticks)}');
      // E7: pagination pada batas server nyata (jendela 4 jam, k=2000, overlap) dibanding gabungan 16 jendela 900 detik
      final w0 = day + 13 * 3600;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        final sym = derivSymbol(code);
        final refAll = <_T>[];
        var ok = true;
        for (var i = 0; i < 16 && ok; i++) {
          final r = await _hist(c, sym, {'start': w0 + i * 900, 'end': w0 + i * 900 + 899, 'count': 5000}, out, 'E7ref$i');
          if (r == null) ok = false;
          else refAll.addAll(r.ticks);
        }
        final pg = await _paged(c, sym, w0, w0 + 4 * 3600 - 1, 2000, true, out, 'E7 $code');
        if (ok && pg != null) out.writeln('E7 $code 4 jam k=2000 overlap: n=${pg.length} referensi=${refAll.length} urutan_identik=${_same(pg, refAll)} multiset_sama=${_sameMultiset(pg, refAll)}');
      }
    } finally {
      await c.close();
    }
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
