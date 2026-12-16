import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'data.dart';
import 'htf_trend.dart';

/// Gaya garis per TF sumber: dibedakan oleh warna, ketebalan DAN pola garis (bukan warna saja).
class TlStyle {
  final Color color;
  final double width;
  final double on, off; // pola putus; off == 0 = solid
  const TlStyle(this.color, this.width, this.on, this.off);
}

TlStyle tlStyle(String tf) {
  switch (tf) {
    case '4h':
      return const TlStyle(Color(0xFFE0B04A), 2.6, 1, 0); // emas redam, solid, paling tebal
    case '60m':
      return const TlStyle(Color(0xFF9E86E6), 1.7, 9, 5); // ungu redam, putus-putus (dashed), sedang
    default:
      return const TlStyle(Color(0xFFE59A80), 1.2, 1.5, 4); // salmon redam, titik-titik (dotted), tipis
  }
}

/// Label ringkas: "H4 BULL", "H1 BEAR", "M15 BULL".
String tlShortLabel(TrendLine l) => '${tfShort(l.tf)} ${l.bull ? 'BULL' : 'BEAR'}';

/// Indeks candle pertama yang waktunya >= [t]; d.length bila tidak ada.
int firstIdxAtOrAfter(List<Candle> d, DateTime t) {
  var lo = 0, hi = d.length;
  while (lo < hi) {
    final m = (lo + hi) >> 1;
    if (d[m].t.isBefore(t)) {
      lo = m + 1;
    } else {
      hi = m;
    }
  }
  return lo;
}

/// Waktu candle grafik pada indeks [j] (indeks >= d.length diproyeksikan per durasi TF grafik).
DateTime tlTimeAt(List<Candle> d, int j, Duration dur) => j < d.length ? d[j].t : d.last.t.add(dur * (j - d.length + 1));

/// Titik garis pada indeks grafik: harga garis di WAKTU masing-masing candle (jeda akhir pekan/sesi otomatis benar karena
/// harga dihitung dari waktu, bukan dari jumlah candle). Dimulai dari pivot pertama, diproyeksikan ke kanan sampai [end].
/// Titik pembentuk garis tidak pernah berubah oleh proyeksi.
List<({int i, double p})> tlSamples(TrendLine l, List<Candle> d, Duration dur, int st, int end) {
  if (d.isEmpty) return const [];
  final from = math.max(math.max(st, 0), firstIdxAtOrAfter(d, l.t1));
  return [
    for (var j = from; j < end; j++) (i: j, p: l.priceAt(tlTimeAt(d, j, dur)))
  ];
}

double _alpha(TrendLine l) {
  switch (l.status) {
    case TlStatus.broken:
      return 0.4;
    case TlStatus.weak:
      return 0.5;
    default:
      return 0.9; // tidak menyilaukan, candle tetap dominan
  }
}

void _dashPoly(Canvas c, List<Offset> pts, Paint paint, double on, double off) {
  if (pts.length < 2) return;
  if (off <= 0) {
    for (var k = 0; k + 1 < pts.length; k++) {
      c.drawLine(pts[k], pts[k + 1], paint);
    }
    return;
  }
  var drawing = true, left = on;
  for (var k = 0; k + 1 < pts.length; k++) {
    var a = pts[k];
    final b = pts[k + 1];
    var len = (b - a).distance;
    while (len > 0) {
      final step = math.min(left, len);
      final e = a + (b - a) * (step / len);
      if (drawing) c.drawLine(a, e, paint);
      len -= step;
      left -= step;
      a = e;
      if (left <= 1e-9) {
        drawing = !drawing;
        left = drawing ? on : off;
      }
    }
  }
}

/// Label ditempatkan di ujung kanan garis. Dicoba posisi asli, lalu naik/turun bergantian; dipilih posisi pertama yang
/// tidak menimpa label lain DAN tidak menutupi candle ([hits]). Bila semua penuh: posisi pertama yang tidak menimpa label lain. Selalu di dalam kanvas.
void _label(Canvas c, Size size, String s, Color col, Offset anchorRight, List<Rect> placed, bool Function(Rect) hits) {
  final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: col, fontSize: 9, fontWeight: FontWeight.w600)), textDirection: TextDirection.ltr)
    ..layout();
  final maxY = math.max(2.0, size.height - tp.height - 16);
  final x = (anchorRight.dx - tp.width - 4).clamp(2.0, math.max(2.0, size.width - tp.width - 2)).toDouble();
  final y0 = (anchorRight.dy - tp.height - 2).clamp(2.0, maxY).toDouble();
  Rect at(double yy) => Rect.fromLTWH(x - 2, yy - 1, tp.width + 4, tp.height + 2);
  double? free, noLabelClash;
  for (var k = 0; k <= 24; k++) {
    final step = (tp.height + 3) * ((k + 1) ~/ 2) * (k.isOdd ? -1 : 1);
    final yy = (y0 + step).clamp(2.0, maxY).toDouble();
    final r = at(yy);
    if (placed.any((q) => q.overlaps(r))) continue;
    noLabelClash ??= yy;
    if (!hits(r)) {
      free = yy;
      break;
    }
  }
  final y = free ?? noLabelClash ?? y0;
  final r = at(y);
  placed.add(r);
  c.drawRect(r, Paint()..color = const Color(0xFF0B0F14).withOpacity(0.55));
  tp.paint(c, Offset(x, y));
}

/// Menggambar garis tren HTF memakai x()/y() milik PricePainter (sama dengan candle). Visual saja.
/// [iv] = TF grafik (untuk proyeksi ke kanan). [stale] = tampilkan penanda "HTF tertahan".
void paintTrendLines(Canvas canvas, Size size,
    {required List<TrendLine> lines,
    required List<Candle> d,
    required String iv,
    required int st,
    required int end,
    required double Function(int) x,
    required double Function(double) y,
    bool stale = false}) {
  if (d.isEmpty) return;
  final dur = ivDur(iv);
  final placed = <Rect>[];
  // true bila kotak [r] menutupi badan/sumbu salah satu candle yang terlihat (dicari dari kanan, x menaik)
  bool hits(Rect r) {
    for (var j = math.min(end, d.length) - 1; j >= math.max(st, 0); j--) {
      final xx = x(j);
      if (xx < r.left - 1) break;
      if (xx > r.right + 1) continue;
      if (y(d[j].h) <= r.bottom && y(d[j].l) >= r.top) return true;
    }
    return false;
  }

  for (final l in lines) {
    final s = tlSamples(l, d, dur, st, end);
    if (s.isEmpty) continue;
    final sty = tlStyle(l.tf);
    final col = sty.color.withOpacity(_alpha(l));
    final paint = Paint()
      ..color = col
      ..strokeWidth = sty.width
      ..strokeCap = StrokeCap.butt;
    _dashPoly(canvas, [for (final q in s) Offset(x(q.i), y(q.p))], paint, sty.on, sty.off);
    // titik pembentuk (hanya bila terlihat)
    for (final pv in [(l.t1, l.p1), (l.t2, l.p2)]) {
      final k = firstIdxAtOrAfter(d, pv.$1);
      if (k >= st && k < end && k < d.length) {
        canvas.drawCircle(Offset(x(k), y(pv.$2)), 3, Paint()..color = col);
      }
    }
    ({int i, double p})? last;
    for (var k = s.length - 1; k >= 0; k--) {
      final yy = y(s[k].p);
      if (yy >= 4 && yy <= size.height - 18) {
        last = s[k];
        break;
      }
    }
    if (last == null) continue; // garis sepenuhnya di luar layar secara vertikal: tanpa label
    final tag = (l.status == TlStatus.broken || l.status == TlStatus.weak) ? '${tlShortLabel(l)} · ${l.statusName}' : tlShortLabel(l);
    _label(canvas, size, tag, col, Offset(x(last.i), y(last.p)), placed, hits);
  }
  if (stale) {
    final tp = TextPainter(
        text: const TextSpan(text: 'HTF tertahan', style: TextStyle(color: Color(0xFFFFB74D), fontSize: 9)), textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 4, 3));
  }
}
