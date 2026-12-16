import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'data.dart';
import 'htf_bias.dart';
import 'htf_trend.dart';

/// Gaya garis. ARAH dibedakan warna (bullish teal, bearish coral); TF dibedakan ketebalan DAN pola (H4 solid, H1 dashed, M15 dotted).
class TlStyle {
  final Color color;
  final double width;
  final double on, off; // pola putus; off == 0 = solid
  const TlStyle(this.color, this.width, this.on, this.off);
}

const Color kTlBull = Color(0xFF1DB9A6); // teal
const Color kTlBear = Color(0xFFFF7F6E); // coral

TlStyle tlStyle(String tf, [bool bull = true]) {
  final c = bull ? kTlBull : kTlBear;
  switch (tf) {
    case '4h':
      return TlStyle(c, 2.0, 1, 0); // solid, paling tebal
    case '60m':
      return TlStyle(c, 1.4, 9, 5); // dashed, sedang
    default:
      return TlStyle(c, 1.0, 1.5, 4); // dotted, tipis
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

/// Penempatan label (urutan prioritas):
/// 1) area kosong dekat garis: dari ujung kanan lalu bergeser ke kiri sepanjang garis, naik/turun bergantian; tidak boleh menimpa label lain
///    (OB/IFVG/SMC/harga/label HTF lain) dan tidak boleh menutupi candle;
/// 2) bila tidak ada ruang: label KECIL di tepi kanan grafik (tanpa menimpa label lain, menghindari candle bila bisa);
/// 3) terakhir: tepi kanan tanpa memeriksa candle. Selalu di dalam kanvas.
void _label(Canvas c, Size size, String s, Color col, List<Offset> anchors, List<Rect> placed, bool Function(Rect) hits) {
  TextPainter mk(double fs) => TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: col, fontSize: fs, fontWeight: FontWeight.w600)), textDirection: TextDirection.ltr)
    ..layout();
  bool clash(Rect r) => placed.any((q) => q.overlaps(r));
  Rect? chosen;
  TextPainter? tp;
  var tpN = mk(9);
  for (final a in anchors) {
    final maxY = math.max(2.0, size.height - tpN.height - 16);
    final x = (a.dx - tpN.width - 4).clamp(2.0, math.max(2.0, size.width - tpN.width - 2)).toDouble();
    final y0 = (a.dy - tpN.height - 2).clamp(2.0, maxY).toDouble();
    for (var k = 0; k <= 24 && chosen == null; k++) {
      final step = (tpN.height + 3) * ((k + 1) ~/ 2) * (k.isOdd ? -1 : 1);
      final yy = (y0 + step).clamp(2.0, maxY).toDouble();
      final r = Rect.fromLTWH(x - 2, yy - 1, tpN.width + 4, tpN.height + 2);
      if (!clash(r) && !hits(r)) {
        chosen = r;
        tp = tpN;
      }
    }
    if (chosen != null) break;
  }
  if (chosen == null) {
    final tpS = mk(7.5);
    final a0 = anchors.first;
    final x = size.width - tpS.width - 3;
    final maxY = math.max(2.0, size.height - tpS.height - 16);
    for (final avoidCandles in [true, false]) {
      for (var k = 0; k <= 60 && chosen == null; k++) {
        final step = (tpS.height + 2) * ((k + 1) ~/ 2) * (k.isOdd ? -1 : 1);
        final yy = (a0.dy - tpS.height - 2 + step).clamp(2.0, maxY).toDouble();
        final r = Rect.fromLTWH(x - 1.5, yy - 1, tpS.width + 3, tpS.height + 2);
        if (!clash(r) && (!avoidCandles || !hits(r))) {
          chosen = r;
          tp = tpS;
        }
      }
      if (chosen != null) break;
    }
  }
  if (chosen == null) return; // tidak ada tempat tanpa menimpa label lain: lebih baik tanpa label daripada menutupi informasi
  placed.add(chosen);
  c.drawRect(chosen, Paint()..color = const Color(0xFF0B0F14).withOpacity(0.55));
  tp!.paint(c, Offset(chosen.left + (chosen.width - tp.width) / 2, chosen.top + 1));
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
    bool stale = false,
    List<Rect> occupied = const [],
    List<TlEvent> events = const []}) {
  if (d.isEmpty) return;
  final dur = ivDur(iv);
  final placed = <Rect>[...occupied]; // label lain (OB/IFVG/SMC/harga) sebagai rintangan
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
    final sty = tlStyle(l.tf, l.bull);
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
    var kLast = -1;
    for (var k = s.length - 1; k >= 0; k--) {
      final yy = y(s[k].p);
      if (yy >= 4 && yy <= size.height - 18) {
        kLast = k;
        break;
      }
    }
    if (kLast < 0) continue; // garis sepenuhnya di luar layar secara vertikal: tanpa label
    // titik jangkar kandidat: ujung kanan, lalu bergeser ke kiri sepanjang garis (hanya yang terlihat vertikal)
    final anchors = <Offset>[];
    for (final sh in const [0, 8, 16, 28, 40]) {
      final k = kLast - sh;
      if (k < 0) break;
      final yy = y(s[k].p);
      if (yy >= 4 && yy <= size.height - 18) anchors.add(Offset(x(s[k].i), yy));
    }
    final tag = (l.status == TlStatus.broken || l.status == TlStatus.weak) ? '${tlShortLabel(l)} · ${l.statusName}' : tlShortLabel(l);
    _label(canvas, size, tag, col, anchors, placed, hits);
  }
  // penanda kejadian terbaru per garis (tanpa teks; legenda ada di panel info): wick=lingkaran kosong, breakout=belah ketupat,
  // retest=kotak (berlangsung kosong, bertahan penuh, gagal diberi silang), potential false break=cincin + silang
  for (final e in events) {
    final a = e.last;
    if (a == null) continue;
    final l = e.line;
    final tClose = a.t.add(ivDur(l.tf));
    var k = firstIdxAtOrAfter(d, tClose);
    if (k >= d.length) k = d.length - 1;
    if (k < st || k >= end) continue;
    final pos = Offset(x(k), y(l.priceAt(d[k].t)));
    final col = tlStyle(l.tf, l.bull).color;
    final line = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final fill = Paint()..color = col;
    switch (a.stage) {
      case TlStage.wick:
        canvas.drawCircle(pos, 3, line);
        break;
      case TlStage.close:
      case TlStage.displacement:
        canvas.drawPath(Path()..moveTo(pos.dx, pos.dy - 5)..lineTo(pos.dx + 5, pos.dy)..lineTo(pos.dx, pos.dy + 5)..lineTo(pos.dx - 5, pos.dy)..close(), fill);
        break;
      case TlStage.retestOn:
        canvas.drawRect(Rect.fromCenter(center: pos, width: 7, height: 7), line);
        break;
      case TlStage.retestHeld:
        canvas.drawRect(Rect.fromCenter(center: pos, width: 7, height: 7), fill);
        break;
      case TlStage.retestFailed:
        canvas.drawRect(Rect.fromCenter(center: pos, width: 8, height: 8), line);
        canvas.drawLine(pos + const Offset(-3, -3), pos + const Offset(3, 3), line);
        canvas.drawLine(pos + const Offset(-3, 3), pos + const Offset(3, -3), line);
        break;
      case TlStage.falseBreak:
        canvas.drawCircle(pos, 5.5, line);
        canvas.drawLine(pos + const Offset(-2.5, -2.5), pos + const Offset(2.5, 2.5), line);
        canvas.drawLine(pos + const Offset(-2.5, 2.5), pos + const Offset(2.5, -2.5), line);
        break;
    }
  }
  if (stale) {
    final tp = TextPainter(
        text: const TextSpan(text: 'HTF tertahan', style: TextStyle(color: Color(0xFFFFB74D), fontSize: 9)), textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 4, 3));
  }
}
