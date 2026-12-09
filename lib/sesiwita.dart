import 'data.dart';

/// Peta sesi XAUUSD dalam WITA menurut "Panduan Sesi XAUUSD & Bollinger Bands": Asia 06.00-15.00, London 15.00-21.00, New York 21.00-06.00.
/// Batas bisa bergeser ±1 jam karena DST dan definisi sesi; ini konteks waktu, bukan aturan kaku. Angka di sini bukan hasil uji statistik.
class WitaSes {
  final int idx; // 0 Asia, 1 London, 2 New York
  final String name, range, hint;
  const WitaSes(this.idx, this.name, this.range, this.hint);
  String get label => '$name ($range WITA)';
  String get tag => const ['ses_asia', 'ses_london', 'ses_ny'][idx];
}

WitaSes witaSes(DateTime t) {
  final h = (t.toUtc().add(const Duration(hours: 8))).hour;
  if (h >= 6 && h < 15) return const WitaSes(0, 'Asia', '06.00–15.00', 'range/squeeze: tandai high-low, hindari entry di tengah range');
  if (h >= 15 && h < 21) return const WitaSes(1, 'London', '15.00–21.00', 'ekspansi: tunggu close M15 di luar Asian High/Low, atau sweep lalu close kembali + CHoCH');
  return const WitaSes(2, 'New York', '21.00–06.00', 'volatil & berita AS: tunggu pullback/retest, jangan kejar candle jauh dari Mid BB');
}

/// Range sesi Asia (06.00-15.00 WITA = 22.00-07.00 UTC) yang terbaru pada daftar candle [d] (waktu UTC).
class AsiaRange {
  final double hi, lo;
  final bool done; // sesi Asia sudah selesai pada candle terakhir
  final int lastIdx; // indeks candle Asia terakhir
  final int after; // indeks candle pertama setelah Asia (d.length bila belum ada)
  const AsiaRange(this.hi, this.lo, this.done, this.lastIdx, this.after);
  double get range => hi - lo;

  /// Harga di 50% tengah range (hindari entry di sini menurut modul).
  bool inMiddle(double p) => range > 0 && p > lo + 0.25 * range && p < hi - 0.25 * range;
}

AsiaRange? asiaRangeOf(List<Candle> d) {
  final n = d.length;
  if (n < 20) return null;
  final w = d.last.t.toUtc().add(const Duration(hours: 8)); // WITA
  var startW = DateTime.utc(w.year, w.month, w.day, 6);
  if (w.hour < 6) startW = startW.subtract(const Duration(days: 1));
  final start = startW.subtract(const Duration(hours: 8));
  final end = start.add(const Duration(hours: 9));
  var hi = -double.infinity, lo = double.infinity, cnt = 0, last = -1, after = n;
  for (var i = 0; i < n; i++) {
    final t = d[i].t.toUtc();
    if (t.isBefore(start)) continue;
    if (t.isBefore(end)) {
      if (d[i].h > hi) hi = d[i].h;
      if (d[i].l < lo) lo = d[i].l;
      cnt++;
      last = i;
    } else if (after == n) {
      after = i;
    }
  }
  if (cnt < 8) return null;
  return AsiaRange(hi, lo, after < n, last, after);
}
