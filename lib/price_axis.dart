// Skala harga (sisi kanan) + pembacaan harga crosshair. Hanya TAMPILAN/INTERAKSI: tidak mengubah candle, indikator, zona, sinyal, atau harga.
// Semua konversi memakai rentang harga (mn..mx) yang SAMA dengan y() di PricePainter (PricePainter.priceRange()).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theories.dart' show f0, priceDec;

/// Lebar kolom skala harga di kanan plot (di luar area candle/objek analisis).
const double kPriceGutter = 58;

/// Jarak (px layar) maksimum agar crosshair menempel ke level saat Snap aktif.
const double kSnapPx = 12;

/// Level analisis yang BENAR-BENAR tergambar (dicatat PricePainter saat menggambar): garis tunggal (hi == null) atau tepi zona.
class PriceLevel {
  final String tag; // mis. EQH, PWH, OB+, FVG−, Entry SMC
  final double lo;
  final double? hi; // null = garis tunggal
  const PriceLevel(this.tag, this.lo, [this.hi]);

  /// Harga-harga yang dapat ditempeli (garis: 1, zona: 2 tepi).
  List<double> get prices => hi == null ? [lo] : [lo, hi!];

  /// Teks pembacaan: garis = "EQH 3657.80"; zona = "OB+ 3654.75–3657.34".
  String get readout => hi == null ? '$tag ${f0(lo)}' : '$tag ${f0(math.min(lo, hi!))}–${f0(math.max(lo, hi!))}';
}

/// Keadaan tampilan terakhir yang DIGAMBAR PricePainter (rentang harga y() + level tergambar). Hanya dibaca oleh lapisan skala/gestur.
class PriceView {
  double mn = 0, mx = 0, h = 0;
  final List<PriceLevel> levels = [];
  bool get ok => h > 0 && mx > mn;
}

/// Hasil snap: level + harga tepi yang ditempel.
class SnapHit {
  final PriceLevel level;
  final double price;
  const SnapHit(this.level, this.price);
}

/// y piksel (0 = atas) -> harga. Kebalikan persis dari y(v) = h * (1 - (v - mn) / (mx - mn)) di PricePainter.
double priceAtY(double y, double h, double mn, double mx) => mx - (y / h) * (mx - mn);

/// Harga -> y piksel (sama dengan y(v) di PricePainter).
double yAtPrice(double v, double h, double mn, double mx) => h * (1 - (v - mn) / (mx - mn));

/// Tempel ke level terdekat dalam [tolPx] piksel dari [y]; null bila tidak ada.
SnapHit? snapToLevel(List<PriceLevel> levels, double y, double h, double mn, double mx, {double tolPx = kSnapPx}) {
  SnapHit? best;
  var bd = tolPx;
  for (final l in levels) {
    for (final p in l.prices) {
      final d = (yAtPrice(p, h, mn, mx) - y).abs();
      if (d <= bd) {
        bd = d;
        best = SnapHit(l, p);
      }
    }
  }
  return best;
}

/// Tick skala "bulat" (1/2/2.5/5 × 10^k) untuk tinggi [h] px; jarak antar tick ≈ [minPx] px atau lebih.
List<double> niceTicks(double mn, double mx, double h, {double minPx = 40}) {
  if (!(mx > mn) || h <= 0 || mn.isNaN || mx.isNaN) return const [];
  final target = math.max(2, (h / minPx).floor());
  final raw = (mx - mn) / target;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  var step = mag;
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    step = mag * m;
    if (step >= raw) break;
  }
  final minStep = math.pow(10, -priceDec).toDouble(); // tidak lebih rapat dari presisi instrumen
  if (step < minStep) step = minStep;
  final out = <double>[];
  var k = (mn / step).ceil();
  for (var guard = 0; guard < 200; guard++, k++) {
    final v = k * step;
    if (v > mx) break;
    out.add(v);
  }
  return out;
}

/// Kolom skala harga (digambar di KANAN plot, tidak menimpa candle). Memakai mn/mx yang sama dengan plot.
class PriceScalePainter extends CustomPainter {
  final double mn, mx;
  final double? last; // harga terakhir (label khusus)
  final bool lastUp; // candle terakhir naik (warna label)
  final double? crossY; // y crosshair (px) atau null
  final double? crossPrice; // harga yang dibaca pada crossY (atau harga level bila snap)
  const PriceScalePainter({required this.mn, required this.mx, this.last, this.lastUp = true, this.crossY, this.crossPrice});

  static void _pill(Canvas c, Size s, String text, double y, Color bg, Color fg) {
    final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
    final h = tp.height + 4;
    final top = (y - h / 2).clamp(0.0, math.max(0.0, s.height - h)).toDouble();
    final r = Rect.fromLTWH(0, top, s.width, h);
    c.drawRect(r, Paint()..color = bg);
    tp.paint(c, Offset(math.max(2.0, (s.width - tp.width) / 2), top + 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B1220));
    canvas.drawLine(const Offset(0, 0), Offset(0, h), Paint()..color = Colors.white24);
    if (!(mx > mn) || h <= 0) return;
    final tick = Paint()..color = Colors.white38;
    for (final v in niceTicks(mn, mx, h)) {
      final yy = yAtPrice(v, h, mn, mx);
      if (yy < 6 || yy > h - 6) continue;
      canvas.drawLine(Offset(0, yy), Offset(4, yy), tick);
      final tp = TextPainter(text: TextSpan(text: f0(v), style: const TextStyle(color: Colors.white60, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(7, yy - tp.height / 2));
    }
    final l = last;
    if (l != null && l >= mn && l <= mx) {
      _pill(canvas, size, f0(l), yAtPrice(l, h, mn, mx), lastUp ? const Color(0xFF1B8A5A) : const Color(0xFFC0392B), Colors.white);
    }
    final cy = crossY, cp = crossPrice;
    if (cy != null && cp != null && cy >= 0 && cy <= h) {
      _pill(canvas, size, f0(cp), cy, const Color(0xFFECEFF1), const Color(0xFF0B1220));
    }
  }

  @override
  bool shouldRepaint(covariant PriceScalePainter o) =>
      o.mn != mn || o.mx != mx || o.last != last || o.lastUp != lastUp || o.crossY != crossY || o.crossPrice != crossPrice;
}
