import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'data.dart';
import 'theories.dart' show f0;

/// Matematika viewport grafik utama (murni: tanpa data analisis). Hanya mengatur POSISI/SKALA TAMPILAN.
/// Tidak pernah mengubah candle, indikator, zona, atau harga; semua elemen grafik memakai satu transformasi y() di PricePainter.
///
/// Viewport horizontal: [count] candle terlihat dan [off] (geser dalam satuan candle; >0 = melihat riwayat, <=0 = ruang kosong kanan).
/// Viewport vertikal: [vZoom] (>1 memperbesar) dan [vPan] (geser, dalam satuan rentang harga otomatis; >0 = jendela naik).
/// Default (vZoom=1, vPan=0) = skala otomatis seperti sebelumnya.
class ChartViewport {
  static const int minCount = 20;
  static const double vZoomMin = 0.2, vZoomMax = 8.0, vPanLimit = 1.5;
  static const int defaultCountMax = 120;

  // ---------------- horizontal ----------------
  static int clampCount(int c, int n) => c.clamp(minCount, math.max(minCount, n)).toInt();

  static double clampOff(double v, int count, int n) {
    final lo = -count * 0.5; // boleh digeser melewati candle terakhir (ruang kosong kanan)
    final hi = math.max(lo, (n - count).toDouble());
    return v.clamp(lo, hi).toDouble();
  }

  static int defaultCount(int n) => math.min(defaultCountMax, n);
  static double defaultOff(int count) => -(count * 0.15);

  /// Geser horizontal: jari ke kanan (dx>0) = melihat candle lebih lama.
  static double panH(double off, double dx, double width, int count, int n) {
    final cw = width / count;
    return clampOff(off + dx / cw, count, n);
  }

  /// Rentang candle terlihat [awal, akhir) untuk count/off tertentu.
  static List<int> range(int n, int count, double off) {
    final end = n - off.round();
    return [end - count, end];
  }

  /// Cubit horizontal dari keadaan awal gestur: candle di bawah titik fokus awal ([fx0]) berpindah mengikuti titik fokus kini ([fx1]).
  /// [factor] > 1 = memperkecil (lebih banyak candle terlihat).
  static ({int count, double off}) pinchH(
      {required int count0, required double off0, required int n, required double width, required double fx0, required double fx1, required double factor}) {
    final c2 = clampCount((count0 * factor).round(), n);
    if (width <= 0) return (count: c2, off: clampOff(off0, c2, n));
    final f0_ = (fx0 / width).clamp(0.0, 1.0).toDouble();
    final f1 = (fx1 / width).clamp(0.0, 1.0).toDouble();
    final st0 = n - off0 - count0;
    final idx = st0 + f0_ * count0; // posisi (pecahan) candle di bawah jari
    final st2 = idx - f1 * c2;
    return (count: c2, off: clampOff(n - c2 - st2, c2, n));
  }

  /// Setelah candle baru masuk: bila sedang melihat riwayat (off>0) tetap di candle yang sama (BEBAS), selain itu tidak berubah (AUTO).
  static double afterData(double off, int added) => (off > 0 && added > 0) ? off + added : off;

  // ---------------- vertikal ----------------
  static double clampZoom(double z) => z.clamp(vZoomMin, vZoomMax).toDouble();
  static double clampPan(double p) => p.clamp(-vPanLimit, vPanLimit).toDouble();

  /// Jendela harga [mn,mx] setelah vZoom/vPan. Default (1,0) mengembalikan nilai ASLI persis (bit-identik).
  static ({double mn, double mx}) window(double mn, double mx, double vZoom, double vPan) {
    if (vZoom == 1.0 && vPan == 0.0) return (mn: mn, mx: mx);
    final r = mx - mn;
    final c = (mn + mx) / 2 + vPan * r;
    final h = r / 2 / vZoom;
    return (mn: c - h, mx: c + h);
  }

  /// Harga pada pecahan tinggi [a] (0 = atas, 1 = bawah) untuk jendela tertentu.
  static double priceAt(double mn, double mx, double a) => mx - a * (mx - mn);

  /// Geser vertikal: jari ke bawah (dy>0) = grafik ikut turun (jendela harga naik).
  static double panV(double pan, double zoom, double dy, double height) {
    if (height <= 0) return pan;
    return clampPan(pan + dy / height / zoom);
  }

  /// Seret skala harga (sisi kanan): ke atas = memperbesar, ke bawah = memperkecil; pusat jendela tetap.
  static double scaleDrag(double zoom, double dy, double height) {
    if (height <= 0) return zoom;
    return clampZoom(zoom * math.exp(-dy / height * 2.5));
  }

  /// Cubit vertikal: harga di bawah titik fokus awal ([fy0]) berpindah mengikuti titik fokus kini ([fy1]).
  static ({double zoom, double pan}) pinchV(
      {required double zoom0, required double pan0, required double height, required double fy0, required double fy1, required double factor}) {
    final z2 = clampZoom(zoom0 * factor);
    if (height <= 0) return (zoom: z2, pan: pan0);
    final a0 = (fy0 / height).clamp(0.0, 1.0).toDouble();
    final a1 = (fy1 / height).clamp(0.0, 1.0).toDouble();
    final w0 = 1 / zoom0, w2 = 1 / z2; // tinggi jendela dalam satuan rentang otomatis
    final p = pan0 + w0 / 2 - a0 * w0; // harga relatif di bawah jari
    final c2 = p - w2 / 2 + a1 * w2;
    return (zoom: z2, pan: clampPan(c2));
  }

  // ---------------- status ----------------
  /// AUTO: mengikuti candle terbaru dengan skala otomatis. BEBAS: melihat riwayat atau skala harga manual.
  static bool isAuto(double off, double vZoom, double vPan) => off <= 0 && vZoom == 1.0 && vPan == 0.0;

  // ---------------- crosshair ----------------
  /// Indeks candle di bawah posisi x (sama dengan rumus ketuk lama).
  static int crossIndex(double dx, double width, int count, double off, int n) {
    final cw = width / count;
    final st = range(n, count, off)[0];
    return (st + (dx / cw).floor()).clamp(0, n - 1).toInt();
  }

  /// Posisi x tengah candle [i] (sama dengan x(i) di PricePainter).
  static double candleX(int i, double width, int count, double off, int n) {
    final st = range(n, count, off)[0];
    return (i - st + 0.5) * (width / count);
  }

  /// Label crosshair: waktu dan harga (close) candle yang ditunjuk.
  static String crossLabel(Candle c) => '${fd(c.t)}   ${f0(c.c)}';
}

/// Label waktu+harga crosshair, digambar di atas grafik (di luar PricePainter) pada x candle terpilih.
class CrossTagPainter extends CustomPainter {
  final List<Candle> d;
  final int count;
  final double off;
  final int? cross;
  CrossTagPainter(this.d, this.count, this.off, this.cross);

  @override
  void paint(Canvas canvas, Size size) {
    final cr = cross;
    final n = d.length;
    if (cr == null || cr < 0 || cr >= n || size.width <= 0) return;
    final r = ChartViewport.range(n, count, off);
    if (cr < r[0] || cr >= r[1]) return;
    final x = ChartViewport.candleX(cr, size.width, count, off, n);
    final tp = TextPainter(
        text: TextSpan(text: ChartViewport.crossLabel(d[cr]), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr)
      ..layout();
    final w = tp.width + 10, h = tp.height + 4;
    final left = (x - w / 2).clamp(0.0, math.max(0.0, size.width - w)).toDouble();
    final rect = Rect.fromLTWH(left, 2, w, h);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), Paint()..color = const Color(0xE6263040));
    tp.paint(canvas, Offset(left + 5, 4));
  }

  @override
  bool shouldRepaint(covariant CrossTagPainter o) => o.cross != cross || o.count != count || o.off != off || !identical(o.d, d) || o.d.length != d.length;
}
