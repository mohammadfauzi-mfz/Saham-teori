// Hybrid MTF: overlay chart. HANYA menggambar hasil engine (HmtfSetup); posisi dipetakan dari TIMESTAMP ke indeks candle chart
// sehingga ikut zoom/pan/skala harga dan benar untuk TF chart berapa pun. Tidak memengaruhi rentang harga, crosshair, atau gestur.
// Urutan gambar (bawah → atas): Multi OB → Hybrid MTF → Trend Line HTF → AMD (lihat _tlOverlay dan overlay AMD di analysis_page).
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../charts.dart' show PriceOverlay;
import '../data.dart';
import 'hmtf_panel.dart';
import 'hmtf_types.dart';

/// Indeks candle chart yang memuat waktu [t] (candle terakhir dengan open <= t). -1 bila sebelum candle pertama.
int hmtfIndexAt(List<Candle> d, DateTime t) {
  var lo = 0, hi = d.length - 1, r = -1;
  while (lo <= hi) {
    final m = (lo + hi) >> 1;
    if (!d[m].t.isAfter(t)) {
      r = m;
      lo = m + 1;
    } else {
      hi = m - 1;
    }
  }
  return r;
}

/// Posisi kiri label agar selalu muat di dalam area gambar.
double hmtfLabelX(double wanted, double textW, double width) => math.max(0.0, math.min(wanted, width - textW - 3));

PriceOverlay hmtfOverlay({required List<Candle> chart, required HmtfSetup setup, required HmtfPreset preset}) {
  return (canvas, size, x, y, st, end) {
    if (chart.isEmpty) return;
    final s = setup;
    final fade = s.terminal ? 0.4 : 1.0;
    final cw = (x(1) - x(0)).abs();
    final placed = <Rect>[];
    double left(DateTime t) {
      final i = hmtfIndexAt(chart, t);
      return i < 0 ? 0 : math.max(0, x(i) - cw / 2);
    }

    double cx(DateTime t) {
      final i = hmtfIndexAt(chart, t);
      return i < 0 ? 0 : x(i);
    }

    bool visibleFrom(DateTime t) => hmtfIndexAt(chart, t) < end;

    void label(String txt, double lx, double ty, Color col) {
      final tp = TextPainter(text: TextSpan(text: txt, style: TextStyle(color: col.withOpacity(fade), fontSize: 9.5, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
      lx = hmtfLabelX(lx, tp.width, size.width);
      var yy = math.max(0.0, math.min(ty, size.height - tp.height - 2));
      for (var k = 0; k < 8; k++) {
        final r = Rect.fromLTWH(lx, yy, tp.width, tp.height).inflate(0.5);
        if (!placed.any((p) => p.overlaps(r))) {
          placed.add(r);
          canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(1.5), const Radius.circular(3)), Paint()..color = const Color(0xCC0B1220));
          tp.paint(canvas, Offset(lx, yy));
          return;
        }
        yy = math.min(yy + tp.height + 2, size.height - tp.height - 2);
      }
    }

    void hline(double price, double x0, double x1, Color col, {bool dashed = false, double w = 1.2}) {
      final yy = y(price);
      if (yy < 0 || yy > size.height) return;
      final p = Paint()
        ..color = col.withOpacity(fade)
        ..strokeWidth = w;
      if (!dashed) {
        canvas.drawLine(Offset(x0, yy), Offset(x1, yy), p);
        return;
      }
      for (var xx = x0; xx < x1; xx += 8) {
        canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + 4, x1), yy), p);
      }
    }

    void box(HmtfEvent e, Color col, String tag) {
      if (e.lo == null || e.hi == null || !visibleFrom(e.t)) return;
      final x0 = left(e.t);
      final yt = y(e.hi!), yb = y(e.lo!);
      final r = Rect.fromLTRB(x0, math.min(yt, yb), size.width, math.max(yt, yb));
      if (r.bottom < 0 || r.top > size.height) return;
      canvas.drawRect(r, Paint()..color = col.withOpacity(0.15 * fade));
      canvas.drawRect(
          r,
          Paint()
            ..color = col.withOpacity(0.9 * fade)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
      label(tag, x0 + 3, r.top + 2, col);
    }

    final tfS = tfLabelH(preset.setupTf), tfE = tfLabelH(preset.entryTf);
    final dirMark = s.bull ? '▲' : '▼';
    // zona dulu (bawah), lalu garis/penanda
    box(s.fvg, hmtfPurple, 'FVG $tfS');
    box(s.ob, hmtfOrange, 'OB $tfS $dirMark${s.invalidatedAfterEntry ? ' • SETUP INVALIDATED' : (s.terminal ? ' • ${s.state == HmtfState.expired ? 'KEDALUWARSA' : 'INVALID'}' : '')}');
    // Sweep: garis putus-putus di level likuiditas dari candle sweep sampai BOS
    if (s.sweep.price != null && visibleFrom(s.sweep.t)) {
      final x0 = cx(s.sweep.t), x1 = math.max(x0 + cw * 3, cx(s.bos.t));
      hline(s.sweep.price!, x0, x1, hmtfCyan, dashed: true);
      label('Sweep $tfS', x0, y(s.sweep.price!) + (s.bull ? 3 : -13), hmtfCyan);
    }
    // BOS: garis dari pivot yang ditembus sampai candle penembus
    if (s.bos.price != null && visibleFrom(s.bos.t)) {
      final x0 = s.bos.t0 == null ? cx(s.bos.t) - cw * 6 : cx(s.bos.t0!);
      final x1 = cx(s.bos.t);
      hline(s.bos.price!, x0, x1, Colors.white, w: 1.3);
      label(s.bos.label, x1 - 30, y(s.bos.price!) + (s.bull ? -13 : 3), Colors.white);
    }
    // Retest: penanda pada candle retest
    final rt = s.retest;
    if (rt != null && visibleFrom(rt.t)) {
      final i = hmtfIndexAt(chart, rt.t);
      if (i >= 0) {
        final px = x(i), py = y(s.bull ? chart[i].l : chart[i].h);
        final path = Path()
          ..moveTo(px, py + (s.bull ? 4 : -4))
          ..lineTo(px - 4, py + (s.bull ? 11 : -11))
          ..lineTo(px + 4, py + (s.bull ? 11 : -11))
          ..close();
        if (py > 0 && py < size.height) canvas.drawPath(path, Paint()..color = hmtfOrange.withOpacity(fade));
        label('Retest $tfE', px - 14, py + (s.bull ? 12 : -22), hmtfOrange);
      }
    }
    // CHoCH TF entry
    final ch = s.choch;
    if (ch != null && ch.price != null && visibleFrom(ch.t)) {
      final x0 = ch.t0 == null ? cx(ch.t) - cw * 6 : cx(ch.t0!), x1 = cx(ch.t);
      hline(ch.price!, x0, x1, hmtfGreen, w: 1.4);
      label('CHoCH $tfE${s.strongMss ? ' • MSS' : ''}', x1 - 30, y(ch.price!) + (s.bull ? -13 : 3), hmtfGreen);
    }
    // PRATINJAU rencana (MENUNGGU RETEST/CHoCH): garis putus-putus redup berlabel "*" = belum terkonfirmasi, bukan entry
    final pv = s.preview;
    if (pv != null && s.state != HmtfState.entryConfirmed && visibleFrom(s.ob.t)) {
      final dead = s.terminal; // INVALID/EXPIRED: abu-abu redup + "batal"
      final x0 = cx(s.ob.t);
      void pl(HmtfLevel? l, Color c, {bool solid = false}) {
        if (l == null) return;
        final yy = y(l.price);
        if (yy < 0 || yy > size.height) return;
        final pnt = Paint()
          ..color = (dead ? Colors.grey : c).withOpacity(dead ? 0.55 : 0.75)
          ..strokeWidth = 1.2;
        for (var xx = x0; xx < size.width; xx += solid ? 5 : 9) {
          canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + (solid ? 4 : 3), size.width), yy), pnt);
        }
        label('${l.name}* ${hmtfFmt(l.price)}${dead ? ' batal' : ''}', size.width - (dead ? 128 : 96), yy - 12, dead ? Colors.grey : c);
      }

      pl(pv.entry, Colors.white, solid: true);
      pl(pv.sl, hmtfRed);
      pl(pv.tp1, hmtfGreen);
      pl(pv.tp2, hmtfGreen);
    }
    // Entry / SL / TP: hanya bila ENTRY CONFIRMED
    if (s.state == HmtfState.entryConfirmed && ch != null && visibleFrom(ch.t)) {
      final x0 = cx(ch.t);
      void lvl(HmtfLevel? l, Color c, {bool dashed = true}) {
        if (l == null) return;
        hline(l.price, x0, size.width, c, dashed: dashed);
        label('${l.name} ${hmtfFmt(l.price)}', size.width - 90, y(l.price) - 12, c);
      }

      lvl(s.entry, Colors.white, dashed: false);
      lvl(s.sl, hmtfRed);
      lvl(s.tp1, hmtfGreen);
      lvl(s.tp2, hmtfGreen);
    }
  };
}
