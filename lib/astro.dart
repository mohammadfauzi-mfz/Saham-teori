import 'dart:math' as math;
import 'data.dart';

/// Unsur metode "Astronacci": rasio Fibonacci + waktu (fase bulan). Hanya alat bantu baca grafik.
/// Fase bulan dihitung dengan rumus (siklus sinodis 29,53059 hari dari bulan baru 6 Jan 2000 18:14 UTC).

const _syn = 29.530588853;
final _ref = DateTime.utc(2000, 1, 6, 18, 14);

/// Posisi dalam siklus: 0 = bulan baru, 0.5 = purnama.
double moonCycle(DateTime t) {
  final days = t.toUtc().difference(_ref).inMinutes / 1440.0;
  final f = (days / _syn) % 1.0;
  return f < 0 ? f + 1 : f;
}

String moonName(DateTime t) {
  final f = moonCycle(t);
  if (f < 0.03 || f > 0.97) return 'Bulan baru';
  if (f < 0.22) return 'Sabit awal';
  if (f < 0.28) return 'Kuartal pertama';
  if (f < 0.47) return 'Cembung awal';
  if (f < 0.53) return 'Purnama';
  if (f < 0.72) return 'Cembung akhir';
  if (f < 0.78) return 'Kuartal akhir';
  return 'Sabit akhir';
}

class MoonEv {
  final DateTime t;
  final bool full;
  MoonEv(this.t, this.full);
}

/// Bulan baru & purnama pada rentang [a, b].
List<MoonEv> moonEvents(DateTime a, DateTime b) {
  final out = <MoonEv>[];
  final k0 = ((a.toUtc().difference(_ref).inMinutes / 1440.0) / _syn * 2).floor() - 1;
  final k1 = ((b.toUtc().difference(_ref).inMinutes / 1440.0) / _syn * 2).ceil() + 1;
  for (var k = k0; k <= k1; k++) {
    final t = _ref.add(Duration(minutes: (k * _syn / 2 * 1440).round()));
    if (!t.isBefore(a.toUtc()) && !t.isAfter(b.toUtc())) out.add(MoonEv(t, k.isOdd));
  }
  return out;
}

/// Hari menuju bulan baru / purnama berikutnya dari [t].
String nextMoon(DateTime t) {
  final ev = moonEvents(t, t.add(const Duration(days: 16)));
  if (ev.isEmpty) return '';
  final e = ev.first;
  final d = e.t.difference(t.toUtc()).inHours / 24.0;
  return '${e.full ? 'Purnama' : 'Bulan baru'} berikutnya ≈ ${d.toStringAsFixed(1)} hari lagi';
}

class FibSet {
  final double hi, lo;
  final bool up; // true = kaki naik (low lebih dulu, lalu high)
  final List<List<Object>> lv; // [rasio, harga]
  FibSet(this.hi, this.lo, this.up, this.lv);
}

/// Fibonacci dari kaki harga terakhir: high & low pada [win] candle terakhir sampai indeks [end].
FibSet? fibOf(List<Candle> d, int end, {int win = 100}) {
  final e = math.min(end, d.length);
  final s = math.max(0, e - win);
  if (e - s < 20) return null;
  var hi = d[s].h, lo = d[s].l, ih = s, il = s;
  for (var i = s; i < e; i++) {
    if (d[i].h >= hi) {
      hi = d[i].h;
      ih = i;
    }
    if (d[i].l <= lo) {
      lo = d[i].l;
      il = i;
    }
  }
  if (hi <= lo) return null;
  final up = il < ih;
  final r = hi - lo;
  final lv = <List<Object>>[];
  for (final x in const [0.236, 0.382, 0.5, 0.618, 0.786]) {
    lv.add([x, up ? hi - r * x : lo + r * x]);
  }
  for (final x in const [1.272, 1.618]) {
    lv.add([x, up ? lo + r * x : hi - r * x]);
  }
  return FibSet(hi, lo, up, lv);
}

/// Uji sederhana: apakah pivot (swing high/low) lebih sering jatuh dekat bulan baru/purnama dari kebetulan?
String moonTest(List<Candle> d) {
  if (d.length < 150) return 'Data terlalu sedikit untuk uji fase bulan.';
  final ev = moonEvents(d.first.t, d.last.t);
  if (ev.length < 8) return 'Rentang data terlalu pendek (butuh ≥ 4 siklus bulan).';
  bool near(DateTime t) => ev.any((e) => (e.t.difference(t.toUtc()).inHours).abs() <= 36);
  var piv = 0, nearP = 0, all = 0, nearAll = 0;
  for (var i = 5; i < d.length - 5; i++) {
    all++;
    final nr = near(d[i].t);
    if (nr) nearAll++;
    var isH = true, isL = true;
    for (var j = i - 5; j <= i + 5; j++) {
      if (j == i) continue;
      if (d[j].h >= d[i].h) isH = false;
      if (d[j].l <= d[i].l) isL = false;
    }
    if (isH || isL) {
      piv++;
      if (nr) nearP++;
    }
  }
  if (piv < 15 || all == 0) return 'Pivot terlalu sedikit untuk disimpulkan.';
  final p = nearAll / all, obs = nearP / piv;
  final sd = math.sqrt(p * (1 - p) / piv);
  final z = sd == 0 ? 0.0 : (obs - p) / sd;
  final sig = z.abs() >= 2 ? 'selisih ini cukup besar secara statistik (|z|≥2)' : 'selisih ini masih dalam batas kebetulan (|z|<2)';
  return 'Dari $piv pivot, ${(obs * 100).toStringAsFixed(0)}% jatuh ±1,5 hari dari bulan baru/purnama; '
      'bila acak, yang diharapkan ${(p * 100).toStringAsFixed(0)}%. Kesimpulan: $sig.';
}
