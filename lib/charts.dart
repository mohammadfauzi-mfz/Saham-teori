import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'data.dart';
import 'indicators.dart';
import 'smc.dart';
import 'astro.dart';
import 'theories.dart';
import 'keylevel.dart';
import 'confluence.dart' show ShadowView;
import 'confviz.dart';
import 'price_axis.dart';

void _txt(Canvas c, String s, Offset o) {
  final tp = TextPainter(
      text: TextSpan(text: s, style: const TextStyle(color: Colors.white54, fontSize: 10)),
      textDirection: TextDirection.ltr)
    ..layout();
  tp.paint(c, o);
}

final List<Rect> _placed = [];
/// Salinan (baca-saja) persegi label yang sudah digambar pada paint ini, untuk overlay opsional agar tidak menimpa label lain.
List<Rect> placedLabelRects() => List<Rect>.of(_placed);
/// Persegi zona SMC yang digambar (diisi hanya saat overlay Confluence aktif; dipakai sebagai rintangan lunak penempatan label).
final List<Rect> _zoneRects = [];

/// Label yang bergeser ke bawah bila menabrak label lain; dilewati jika tetap tidak muat.
void _txtP(Canvas c, String s, Offset o, {double? rightEdge, Color color = Colors.white70}) {
  final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: 10)),
      textDirection: TextDirection.ltr)
    ..layout();
  var y = o.dy;
  final dx = rightEdge != null ? rightEdge - tp.width : o.dx;
  for (var i = 0; i < 6; i++) {
    final r = Rect.fromLTWH(dx, y, tp.width, tp.height).inflate(0.5);
    if (!_placed.any((p) => p.overlaps(r))) {
      _placed.add(r);
      // latar gelap tipis agar label terbaca di atas zona/candle
      c.drawRRect(RRect.fromRectAndRadius(r.inflate(1.5), const Radius.circular(3)), Paint()..color = const Color(0xCC0B1220));
      tp.paint(c, Offset(dx, y));
      return;
    }
    y += tp.height + 1;
  }
}

/// Label OB berating: awalan arah (warna zona) + huruf rating (A lime-emas, B oranye, C abu-abu) + rentang harga (dihilangkan saat zoom rapat).
/// Penempatan/penghindaran tabrakan sama dengan _txtP; hanya teks label yang berbeda.
void _txtRated(Canvas c, String pre, String rating, String tail, Offset o, double rightEdge, Color zone) {
  final rl = rating.substring(0, 1); // 'B?' = rating sementara (belum pasti)
  final rc = rl == 'A' ? const Color(0xFFEEFF41) : (rl == 'B' ? const Color(0xFFFFB300) : const Color(0xFF9E9E9E));
  final tp = TextPainter(
      text: TextSpan(style: TextStyle(color: zone, fontSize: 10), children: [
        TextSpan(text: pre),
        TextSpan(text: rating, style: TextStyle(color: rc, fontWeight: FontWeight.bold)),
        TextSpan(text: tail),
      ]),
      textDirection: TextDirection.ltr)
    ..layout();
  var y = o.dy;
  final dx = rightEdge - tp.width;
  for (var i = 0; i < 6; i++) {
    final r = Rect.fromLTWH(dx, y, tp.width, tp.height).inflate(0.5);
    if (!_placed.any((p) => p.overlaps(r))) {
      _placed.add(r);
      c.drawRRect(RRect.fromRectAndRadius(r.inflate(1.5), const Radius.circular(3)), Paint()..color = const Color(0xCC0B1220));
      tp.paint(c, Offset(dx, y));
      return;
    }
    y += tp.height + 1;
  }
}

void _line(Canvas canvas, List<double> s, int st, int end, double Function(int) x,
    double Function(double) y, Color color) {
  final path = Path();
  var started = false;
  for (var i = st; i < end; i++) {
    if (s[i].isNaN) {
      started = false;
      continue;
    }
    if (!started) {
      path.moveTo(x(i), y(s[i]));
      started = true;
    } else {
      path.lineTo(x(i), y(s[i]));
    }
  }
  canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2);
}

/// Rentang virtual [st, end). Jika offset negatif, end > n sehingga ada ruang kosong di kanan.
List<int> _rng(int n, int count, int offset) {
  final end = n - offset;
  return [end - count, end];
}

void _dash(Canvas c, Offset a, Offset b, Color col) {
  if (b.dx <= a.dx) return;
  final p = Paint()
    ..color = col.withOpacity(0.85)
    ..strokeWidth = 1;
  var x0 = a.dx;
  while (x0 < b.dx) {
    c.drawLine(Offset(x0, a.dy), Offset(math.min(x0 + 5, b.dx), a.dy), p);
    x0 += 9;
  }
}

/// Lapisan overlay opsional (HTF Trend Line). Memakai x()/y() PERSIS yang dipakai candle, sehingga ikut pan/zoom horizontal & vertikal.
typedef PriceOverlay = void Function(Canvas canvas, Size size, double Function(int) x, double Function(double) y, int st, int end);

class PricePainter extends CustomPainter {
  final List<Candle> d;
  final Indicators ind;
  final int count, offset;
  final Reco? reco;
  final bool oMA, oBB, oSR;
  final Set<int> maSel; // periode MA yang digambar (5/10/20/50/200)
  final bool maFast; // true: hanya MA5 & MA20 (mode Klasik)
  final List<double> sr;
  final int? cross;
  /// Harga crosshair bebas (garis horizontal pada y(crossPrice)); null = perilaku lama (harga close candle).
  final double? crossPrice;
  /// Bila diisi, painter mencatat rentang y() dan level yang tergambar (untuk skala harga/snap).
  final PriceView? view;
  final String zoneLabel;
  final Smc? smc;
  final bool oSMC, oFib, oMoon;
  final FibPlan? fibPlan;
  final ShadowView? shadow; // Phase 1.7: lapisan observasi Confluence (null = nonaktif, tanpa biaya)
  /// OB Quality Rating (A/B/C) per zona OB, hanya untuk TEKS label. null = label lama tanpa huruf (mis. Chart Mirror).
  final Map<SmcZone, String>? obRating;
  /// Navigasi grafik (hanya tampilan): zoom/geser skala harga vertikal. Default (1, 0) = skala otomatis persis seperti sebelumnya.
  final double vZoom, vPan;
  /// Overlay visual opsional. null (default) = perilaku persis seperti sebelumnya.
  final PriceOverlay? overlay;
  PricePainter(
      {required this.d,
      required this.ind,
      required this.count,
      required this.offset,
      this.reco,
      this.oMA = true,
      this.maSel = const {5, 10, 20, 50, 200},
      this.maFast = false,
      this.oBB = true,
      this.oSR = true,
      this.sr = const [],
      this.zoneLabel = 'Zona beli',
      this.smc,
      this.oSMC = true,
      this.oFib = false,
      this.oMoon = false,
      this.fibPlan,
      this.obRating,
      this.shadow,
      this.vZoom = 1.0,
      this.vPan = 0.0,
      this.overlay,
      this.crossPrice,
      this.view,
      this.cross});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final n = d.length;
    final r = _rng(n, count, offset);
    final st = r[0], end = r[1], cnt = end - st;
    final lo = math.max(0, st), hi = math.min(n, end);
    var mn = double.infinity, mx = -double.infinity;
    for (var i = lo; i < hi; i++) {
      mn = math.min(mn, d[i].l);
      mx = math.max(mx, d[i].h);
      if (oBB) {
        for (final v in [ind.bbUp[i], ind.bbLow[i]]) {
          if (!v.isNaN) {
            mn = math.min(mn, v);
            mx = math.max(mx, v);
          }
        }
      }
    }
    if (reco != null && offset <= 0 && reco!.stop > mn * 0.88 && reco!.stop < mx * 1.12) {
      mn = math.min(mn, reco!.stop);
      mx = math.max(mx, reco!.stop);
    }
    final pad = (mx - mn) * 0.03;
    mn -= pad;
    mx += pad;
    if (vZoom != 1.0 || vPan != 0.0) {
      final rr = mx - mn;
      final cc = (mn + mx) / 2 + vPan * rr;
      final hh = rr / 2 / vZoom;
      mn = cc - hh;
      mx = cc + hh;
    }
    final pv = view;
    if (pv != null) {
      pv.mn = mn;
      pv.mx = mx;
      pv.h = size.height;
      pv.levels.clear();
    }
    _placed.clear();
    _zoneRects.clear();
    final cw = size.width / cnt;
    double x(int i) => (i - st + 0.5) * cw;
    double y(double v) => size.height * (1 - (v - mn) / (mx - mn));
    final grid = Paint()..color = Colors.white12;
    for (var k = 0; k <= 4; k++) {
      final v = mn + (mx - mn) * k / 4;
      final yy = y(v);
      canvas.drawLine(Offset(0, yy), Offset(size.width, yy), grid);
      if (pv == null) _txtP(canvas, f0(v), Offset(2, yy - 12)); // dengan skala kanan (view != null) label kiri tidak dipakai
    }
    if (reco != null) {
      pv?.levels.add(PriceLevel('Zona', reco!.buyLow, reco!.buyHigh));
      pv?.levels.add(PriceLevel('Stop', reco!.stop));
      canvas.drawRect(Rect.fromLTRB(0, y(reco!.buyHigh), size.width, y(reco!.buyLow)),
          Paint()..color = Colors.greenAccent.withOpacity(0.15));
      canvas.drawLine(
          Offset(0, y(reco!.stop)),
          Offset(size.width, y(reco!.stop)),
          Paint()
            ..color = Colors.redAccent
            ..strokeWidth = 1);
      _txtP(canvas, zoneLabel, Offset(size.width - 50, y(reco!.buyHigh) + 1));
      _txtP(canvas, zoneLabel == 'Zona jual' ? 'Stop jual' : 'Stop beli', Offset(size.width - 52, y(reco!.stop) - 12));
    }
    if (oSR) {
      final last = d.last.c;
      for (final v in sr) {
        final col = v > last ? Colors.redAccent : Colors.greenAccent;
        canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)),
            Paint()
              ..color = col.withOpacity(0.35)
              ..strokeWidth = 1);
        pv?.levels.add(PriceLevel(v > last ? 'R' : 'S', v));
        _txtP(canvas, v > last ? 'R ${f0(v)}' : 'S ${f0(v)}', Offset(size.width - 62, y(v) - 11));
      }
    }
    if (oFib && fibPlan != null) {
      final fp = fibPlan!;
      for (final e in fp.levels) {
        if (e.price < mn || e.price > mx) continue;
        final yy = y(e.price);
        final col = e.role == 'Entry' ? Colors.amberAccent : (e.role == 'Base' ? Colors.white70 : Colors.purpleAccent.withOpacity(0.8));
        _dash(canvas, Offset(0, yy), Offset(size.width, yy), col);
        _txtP(canvas, '${fp.kind} ${e.role} ${e.ratio}', Offset(size.width * 0.35, yy - 12));
      }
    } else if (oFib) {
      final fb = fibOf(d, hi);
      if (fb != null) {
        for (final e in fb.lv) {
          final v = e[1] as double;
          if (v < mn || v > mx) continue;
          final yy = y(v);
          final gold = (e[0] as double) == 0.618 || (e[0] as double) == 0.5;
          _dash(canvas, Offset(0, yy), Offset(size.width, yy), gold ? Colors.amberAccent : Colors.purpleAccent.withOpacity(0.7));
          _txtP(canvas, 'Fib ${e[0]}', Offset(size.width * 0.35, yy - 12));
        }
      }
    }
    if (oMoon && hi > lo) {
      for (final ev in moonEvents(d[lo].t, d[hi - 1].t)) {
        var k = lo;
        while (k < hi - 1 && d[k].t.isBefore(ev.t)) {
          k++;
        }
        final xx = x(k);
        _dash(canvas, Offset(xx, 0), Offset(xx, size.height), ev.full ? Colors.white54 : Colors.blueGrey);
        _txtP(canvas, ev.full ? 'Purnama' : 'B.baru', Offset(xx + 2, 2));
      }
    }
    final sm = smc;
    if (sm != null && oSMC) {
      // hanya zona terdekat dengan harga (maks 6) agar grafik tidak penuh
      final lastP = d.isEmpty ? 0.0 : d.last.c;
      final zs = [...sm.obs, ...sm.fvgs].where((z) => z.hi >= mn && z.lo <= mx).toList()
        ..sort((a, b) => ((a.lo + a.hi) / 2 - lastP).abs().compareTo(((b.lo + b.hi) / 2 - lastP).abs()));
      final su0 = sm.setup;
      if (su0 != null) {
        // zona setup selalu ikut digambar (di urutan pertama), lalu zona terdekat lainnya
        final i0 = zs.indexWhere((z) => (z.lo - su0.lo).abs() < 1e-9 && (z.hi - su0.hi).abs() < 1e-9);
        if (i0 > 0) zs.insert(0, zs.removeAt(i0));
      }
      // Tampilan zona (hanya visual): OB hijau-teal/merah-muda, FVG biru/oranye, IFVG ungu (garis tepi putus-putus).
      // Bullish = warna dingin, bearish = hangat/magenta; label diberi tanda +/− agar arah terbaca tanpa warna.
      Color zc(SmcZone z) => z.kind == 'OB'
          ? (z.bull ? const Color(0xFF1DE9B6) : const Color(0xFFFF4081))
          : z.kind == 'IFVG'
              ? (z.bull ? const Color(0xFFB388FF) : const Color(0xFFE040FB))
              : (z.bull ? const Color(0xFF40C4FF) : const Color(0xFFFFAB40));
      final shown = zs.take(6).toList(); // pilihan zona tidak berubah
      for (final z in shown) {
        pv?.levels.add(PriceLevel('${zoneName(z.kind, z.bull)}${z.kind == 'FVG' ? '' : (z.bull ? '+' : '−')}', z.lo, z.hi));
      }
      double top(SmcZone z) => y(z.hi);
      double bot(SmcZone z) {
        final h = y(z.lo) - y(z.hi);
        return h < 2 ? y(z.hi) + 2 : y(z.lo); // zona tipis tetap terlihat (min. 2 px)
      }

      // isi: gambar yang luas lebih dulu, yang sempit di atasnya, agar zona bertumpuk tidak saling menutupi
      final byArea = [...shown]..sort((p, q) => (q.hi - q.lo).compareTo(p.hi - p.lo));
      for (final z in byArea) {
        final x0 = z.from < st ? 0.0 : x(z.from);
        final al = z.kind == 'OB' ? 0.20 : (z.kind == 'IFVG' ? 0.15 : 0.12);
        canvas.drawRect(Rect.fromLTRB(x0, top(z), size.width, bot(z)), Paint()..color = zc(z).withOpacity(al));
        if (shadow != null) _zoneRects.add(Rect.fromLTRB(x0, top(z), size.width, bot(z)));
      }
      // garis tepi di atas semua isi: tetap tegas walau zona menumpuk (OB tebal, FVG tipis, IFVG putus-putus)
      for (final z in byArea) {
        final x0 = z.from < st ? 0.0 : x(z.from);
        final c = zc(z);
        if (z.kind == 'IFVG') {
          _dash(canvas, Offset(x0, top(z)), Offset(size.width, top(z)), c);
          _dash(canvas, Offset(x0, bot(z)), Offset(size.width, bot(z)), c);
        } else {
          final pe = Paint()
            ..color = c.withOpacity(0.9)
            ..strokeWidth = z.kind == 'OB' ? 1.6 : 1.0;
          canvas.drawLine(Offset(x0, top(z)), Offset(size.width, top(z)), pe);
          canvas.drawLine(Offset(x0, bot(z)), Offset(size.width, bot(z)), pe);
        }
        canvas.drawLine(Offset(x0, top(z)), Offset(x0, bot(z)), Paint()
          ..color = c.withOpacity(0.9)
          ..strokeWidth = 2.0); // penanda sisi kiri = awal zona
      }
      // label sesuai prioritas semula (zona setup lebih dulu); _txtP sudah menggeser label yang bertabrakan dan memberi latar gelap
      for (final z in shown) {
        final nm = zoneName(z.kind, z.bull);
        final lbl = z.kind == 'FVG' ? nm : '$nm${z.bull ? '+' : '−'}';
        final rm = obRating;
        final rq = (z.kind == 'OB' && rm != null) ? rm[z] : null;
        if (rq != null) {
          _txtRated(canvas, z.bull ? 'OB+' : 'OB-', rq, count > 160 ? '' : ' ${f0(z.lo)}–${f0(z.hi)}', Offset(0, top(z) + 1), size.width - 2, zc(z));
          continue;
        }
        _txtP(canvas, '$lbl ${f0(z.lo)}–${f0(z.hi)}', Offset(0, top(z) + 1), rightEdge: size.width - 2, color: zc(z));
      }
      for (final b in sm.breaks) {
        if (b.to < st || b.from >= end) continue;
        final yy = y(b.p);
        if (yy < 0 || yy > size.height) continue;
        pv?.levels.add(PriceLevel(b.label, b.p));
        final x0 = b.from < st ? 0.0 : x(b.from);
        final x1 = b.to >= end ? size.width : x(b.to);
        _dash(canvas, Offset(x0, yy), Offset(x1, yy), b.bull ? Colors.greenAccent : Colors.redAccent);
        _txtP(canvas, b.label, Offset((x0 + x1) / 2 - 14, yy - 12));
      }
      for (final q in sm.liq) {
        final yy = y(q.p);
        if (yy < 0 || yy > size.height) continue;
        final x0 = q.i < st ? 0.0 : x(q.i);
        pv?.levels.add(PriceLevel(q.high ? 'EQH' : 'EQL', q.p));
        _dash(canvas, Offset(x0, yy), Offset(size.width, yy), Colors.amber);
        _txtP(canvas, q.high ? 'EQH' : 'EQL', Offset(size.width - 28, yy - 12));
      }
      for (final lv in sm.lvls) {
        if (lv.p < mn || lv.p > mx) continue;
        final yy = y(lv.p);
        pv?.levels.add(PriceLevel(lv.tag, lv.p));
        final x0 = lv.from < st ? 0.0 : x(lv.from);
        _dash(canvas, Offset(x0, yy), Offset(size.width, yy), lv.tag.startsWith('As') ? Colors.lightBlueAccent : Colors.orangeAccent);
        _txtP(canvas, '${lv.tag}${lv.swept ? '✓' : ''}', Offset(size.width - 34, yy - 12));
      }
      if (sm.eq != null) {
        final yy = y(sm.eq!);
        if (yy >= 0 && yy <= size.height) {
          pv?.levels.add(PriceLevel('EQ', sm.eq!));
          _dash(canvas, Offset(0, yy), Offset(size.width, yy), Colors.white54);
          _txtP(canvas, 'EQ', Offset(size.width - 16, yy - 12));
        }
      }
      final su = sm.setup;
      if (su != null) {
        for (final e in [
          [su.entry, 'Entry SMC', Colors.cyanAccent],
          [su.sl, 'SL SMC', Colors.redAccent],
          [su.tp1, 'TP1 SMC', Colors.greenAccent],
        ]) {
          final yy = y(e[0] as double);
          if (yy < 0 || yy > size.height) continue;
          pv?.levels.add(PriceLevel((e[1] as String).replaceAll(' SMC', ''), e[0] as double));
          _dash(canvas, Offset(size.width * 0.55, yy), Offset(size.width, yy), e[2] as Color);
          _txtP(canvas, e[1] as String, Offset(size.width * 0.55, yy - 12));
        }
      }
    }
    if (shadow != null) _paintConf(canvas, size, shadow!, st, end, x, y);
    if (oBB) {
      _line(canvas, ind.bbUp, lo, hi, x, y, Colors.grey);
      _line(canvas, ind.bbLow, lo, hi, x, y, Colors.grey);
    }
    for (var i = lo; i < hi; i++) {
      final up = d[i].c >= d[i].o;
      final col = up ? Colors.greenAccent : Colors.redAccent;
      final p = Paint()..color = col;
      canvas.drawLine(Offset(x(i), y(d[i].h)), Offset(x(i), y(d[i].l)), p);
      canvas.drawRect(
          Rect.fromLTRB(x(i) - cw * 0.35, y(math.max(d[i].o, d[i].c)), x(i) + cw * 0.35,
              y(math.min(d[i].o, d[i].c)) + 0.5),
          p);
    }
    if (oMA) {
      bool want(int p) => maSel.contains(p) && (!maFast || p == 5 || p == 20); // mode Klasik: hanya MA5/MA20
      if (want(5)) _line(canvas, ind.ma5, lo, hi, x, y, Colors.cyanAccent);
      if (want(10)) _line(canvas, ind.ma10, lo, hi, x, y, Colors.pinkAccent);
      if (want(20)) _line(canvas, ind.ma20, lo, hi, x, y, Colors.amber);
      if (want(50)) _line(canvas, ind.ma50, lo, hi, x, y, Colors.lightBlueAccent);
      if (want(200)) _line(canvas, ind.ma200, lo, hi, x, y, Colors.orangeAccent);
    }
    for (final idx in {lo, (lo + hi) ~/ 2, hi - 1}) {
      _txt(canvas, fd(d[idx].t), Offset(math.max(0, x(idx) - 20), size.height - 12));
    }
    final cr = cross;
    final cpr = crossPrice;
    if (cr != null && cr >= lo && cr < hi && cpr == null) {
      final p = Paint()..color = Colors.white54..strokeWidth = 1;
      canvas.drawLine(Offset(x(cr), 0), Offset(x(cr), size.height), p);
      canvas.drawLine(Offset(0, y(d[cr].c)), Offset(size.width, y(d[cr].c)), p);
    }
    if (overlay != null) overlay!(canvas, size, x, y, st, end);
    // crosshair bebas: digambar SETELAH overlay agar tetap terlihat; garis horizontal tepat di y(crossPrice) (y() yang sama dengan semua objek)
    if (cr != null && cr >= lo && cr < hi && cpr != null) {
      final p = Paint()..color = Colors.white54..strokeWidth = 1;
      final yy = y(cpr);
      canvas.drawLine(Offset(x(cr), 0), Offset(x(cr), size.height), p);
      canvas.drawLine(Offset(0, yy), Offset(size.width, yy), p);
      final tp = TextPainter(text: TextSpan(text: f0(cpr), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
      final tx = (x(cr) + 6 + tp.width > size.width) ? x(cr) - 6 - tp.width : x(cr) + 6;
      final ty = (yy - tp.height - 3 < 0) ? yy + 3 : yy - tp.height - 3;
      canvas.drawRect(Rect.fromLTWH(tx - 2, ty - 1, tp.width + 4, tp.height + 2), Paint()..color = const Color(0xCC0B1220));
      tp.paint(canvas, Offset(tx, ty));
    }
  }

  /// Lapisan observasi Confluence (BUKAN sinyal). Hanya menggambar rencana ter-cache; label di sisi kiri agar tidak menabrak label SMC di kanan.
  void _paintConf(Canvas canvas, Size size, ShadowView sv, int st, int end, double Function(int) x, double Function(double) y) {
    final plan = confVizOf(sv, d);
    const bslC = Color(0xFFE0E0E0), sslC = Color(0xFF90A4AE), mkC = Color(0xFFC6FF00);
    final szc = size;
    // Label Confluence mengikuti prioritas: candle/zona/indikator > penanda > panel. Semua diletakkan dengan ConfPlace (di dalam area, bebas tabrakan).
    final taken = List<Rect>.of(_placed);
    // rintangan lunak: zona SMC yang tergambar + candle yang terlihat (badan+wick)
    final soft = List<Rect>.of(_zoneRects);
    final cw = size.width / math.max(1, end - st);
    for (var i = math.max(0, st); i < math.min(d.length, end); i++) {
      final hw = math.max(1.0, cw * 0.4);
      soft.add(Rect.fromLTRB(x(i) - hw, y(d[i].h), x(i) + hw, y(d[i].l)));
    }
    Rect put(String text, Offset anchor, bool up, Color col, {bool left = false, double? gap, double fs = 10, bool useSoft = false}) {
      final tp = TextPainter(
          text: TextSpan(text: text, style: TextStyle(color: col, fontSize: fs)), textDirection: TextDirection.ltr)
        ..layout();
      final r = ConfPlace.label(szc, Size(tp.width, tp.height), anchor, up, taken, leftAlign: left, gapOverride: gap, soft: useSoft ? soft : const []);
      taken.add(r);
      _placed.add(r);
      canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(1.5), const Radius.circular(3)), Paint()..color = const Color(0xFF0B1220).withOpacity(0.6));
      tp.paint(canvas, r.topLeft);
      return r;
    }
    // 1) label likuiditas BSL/SSL lebih dulu: paling diprioritaskan agar tetap terbaca
    for (final l in plan.lines) {
      final yy = y(l.level);
      if (yy < 0 || yy > size.height) continue;
      final c = l.bsl ? bslC : sslC;
      final p = Paint()
        ..color = c.withOpacity(0.7)
        ..strokeWidth = 1;
      var x0 = math.max(0.0, x(l.fromIdx));
      while (x0 < size.width) {
        canvas.drawLine(Offset(x0, yy), Offset(math.min(x0 + 2, size.width), yy), p);
        x0 += 5;
      }
      put('◇ ${l.label}', Offset(0, yy), l.bsl, c, left: true, gap: 2);
    }
    // 2) penanda: titik dijauhkan dari wick, label menghindari candle/zona/label lain dan disusun vertikal bila berdekatan
    final marks = [...plan.marks]..sort((a, b) => a.idx.compareTo(b.idx));
    for (final m in marks) {
      if (m.idx < st || m.idx >= end) continue;
      final xx = x(m.idx), yy = y(m.price);
      if (yy < 0 || yy > size.height) continue;
      final dy = (m.above ? -1 : 1) * ConfPlace.gap(size) * 0.8;
      final dot = Offset(xx, (yy + dy).clamp(ConfPlace.margin(size), size.height - ConfPlace.margin(size)).toDouble());
      canvas.drawLine(Offset(xx, yy), dot, Paint()..color = mkC.withOpacity(0.5)..strokeWidth = 1);
      canvas.drawCircle(dot, 2.5, Paint()..color = mkC);
      taken.add(Rect.fromCircle(center: dot, radius: 3));
      final r = put(m.label, dot, m.above, mkC, gap: 4, fs: 9, useSoft: true);
      // garis penghubung bila label bergeser dari titiknya
      final near = Offset(r.center.dx.clamp(r.left, r.right).toDouble(), m.above ? r.bottom : r.top);
      if ((near - dot).distance > 8) canvas.drawLine(dot, near, Paint()..color = mkC.withOpacity(0.4)..strokeWidth = 0.8);
    }
    // Panel status TIDAK digambar di plot (menghindari zona/candle): ditampilkan di luar plot oleh halaman analisis.
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class VolPainter extends CustomPainter {
  final List<Candle> d;
  final int count, offset;
  VolPainter(this.d, this.count, this.offset);

  @override
  void paint(Canvas canvas, Size size) {
    final r = _rng(d.length, count, offset);
    final st = r[0], end = r[1], cnt = end - st;
    final lo = math.max(0, st), hi = math.min(d.length, end);
    var mx = 1.0;
    for (var i = lo; i < hi; i++) {
      mx = math.max(mx, d[i].v);
    }
    final cw = size.width / cnt;
    for (var i = lo; i < hi; i++) {
      final up = d[i].c >= d[i].o;
      final hgt = size.height * d[i].v / mx;
      canvas.drawRect(
          Rect.fromLTRB((i - st) * cw + cw * 0.15, size.height - hgt, (i - st + 1) * cw - cw * 0.15, size.height),
          Paint()..color = (up ? Colors.greenAccent : Colors.redAccent).withOpacity(0.55));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class SubPainter extends CustomPainter {
  final List<List<double>> series;
  final List<Color> colors;
  final int count, offset;
  final List<double>? hist;
  final List<double> guides;
  final double? fixMin, fixMax;
  final bool riseColor; // histogram: hijau bila naik dari batang sebelumnya, merah bila turun (gaya Awesome Oscillator)
  SubPainter(this.series, this.colors, this.count, this.offset,
      {this.hist, this.guides = const [], this.fixMin, this.fixMax, this.riseColor = false});

  @override
  void paint(Canvas canvas, Size size) {
    final n = series.first.length;
    final r = _rng(n, count, offset);
    final st = r[0], end = r[1], cnt = end - st;
    final lo = math.max(0, st), hi = math.min(n, end);
    var mn = fixMin ?? double.infinity, mx = fixMax ?? -double.infinity;
    if (fixMin == null) {
      for (final s in [...series, if (hist != null) hist!]) {
        for (var i = lo; i < hi; i++) {
          if (!s[i].isNaN) {
            mn = math.min(mn, s[i]);
            mx = math.max(mx, s[i]);
          }
        }
      }
      mn = math.min(mn, 0);
      mx = math.max(mx, 0);
    }
    if (mx - mn == 0) mx = mn + 1;
    final cw = size.width / cnt;
    double x(int i) => (i - st + 0.5) * cw;
    double y(double v) => size.height * (1 - (v - mn) / (mx - mn));
    final grid = Paint()..color = Colors.white24;
    for (final g in guides) {
      canvas.drawLine(Offset(0, y(g)), Offset(size.width, y(g)), grid);
      _txt(canvas, g.toStringAsFixed(0), Offset(2, y(g) - 12));
    }
    if (hist != null) {
      canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), grid);
      for (var i = lo; i < hi; i++) {
        final v = hist![i];
        if (v.isNaN) continue;
        canvas.drawRect(
            Rect.fromLTRB(x(i) - cw * 0.35, math.min(y(0), y(v)), x(i) + cw * 0.35, math.max(y(0), y(v))),
            Paint()
              ..color = ((riseColor ? (i > 0 && !hist![i - 1].isNaN ? v >= hist![i - 1] : v >= 0) : v >= 0) ? Colors.greenAccent : Colors.redAccent)
                  .withOpacity(0.5));
      }
    }
    for (var k = 0; k < series.length; k++) {
      _line(canvas, series[k], lo, hi, x, y, colors[k]);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
