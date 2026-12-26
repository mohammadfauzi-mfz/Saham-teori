// Multi OB: lapisan VISUAL opsional yang menampilkan Order Block dari dua timeframe sekaligus dan menandai irisan harga.
// BUKAN faktor keputusan: tidak ada skor, rating, probabilitas, atau rekomendasi. Tidak mengubah mesin SMC/AMD/sinyal/SL/TP/AutoScan.
// OB berasal dari mesin existing (analyzeSmc) pada candle TF sumber masing-masing; modul ini hanya membaca hasilnya.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'charts.dart' show PriceOverlay;
import 'data.dart';
import 'smc.dart';

const mobTeal = Color(0xFF1ABC9C); // OB TF 1
const mobBlue = Color(0xFF3B82F6); // OB TF 2
const mobYellow = Color(0xFFFFD60A); // irisan

/// Salinan baca-saja sebuah OB dari mesin existing. Batas harga (lo/hi) TIDAK diubah; waktu = open time candle pembentuk OB di TF sumber.
class MobZone {
  final String tf;
  final DateTime t;
  final double lo, hi;
  final bool bull;
  final ZStatus status;
  const MobZone(this.tf, this.t, this.lo, this.hi, this.bull, this.status);
}

/// Irisan harga dua OB searah. Hanya penanda visual; tidak menggabungkan OB.
class MobOverlap {
  final double lo, hi;
  final bool bull;
  final MobZone a, b;
  const MobOverlap(this.lo, this.hi, this.bull, this.a, this.b);
  DateTime get t => a.t.isAfter(b.t) ? a.t : b.t; // irisan baru ada sejak kedua OB ada
}

/// OB (belum invalidated, seleksi existing) dari hasil mesin pada candle TF sumber [closed].
List<MobZone> mobZonesOf(Smc? s, List<Candle> closed, String tf) {
  if (s == null) return const [];
  return [
    for (final z in s.obs)
      if (z.from >= 0 && z.from < closed.length) MobZone(tf, closed[z.from].t, z.lo, z.hi, z.bull, z.status)
  ];
}

/// Irisan: hanya OB SEARAH. High = min(batas atas), Low = max(batas bawah); valid bila High > Low (strict).
List<MobOverlap> mobOverlaps(List<MobZone> a, List<MobZone> b) {
  final out = <MobOverlap>[];
  for (final x in a) {
    for (final y in b) {
      if (x.bull != y.bull) continue; // bullish vs bearish bukan confluence searah
      final hi = math.min(x.hi, y.hi), lo = math.max(x.lo, y.lo);
      if (hi > lo) out.add(MobOverlap(lo, hi, x.bull, x, y));
    }
  }
  return out;
}

/// Indeks candle chart yang memuat waktu [t] (candle terakhir dengan open <= t). -1 bila [t] sebelum candle pertama.
/// Pemetaan berdasarkan TIMESTAMP, bukan indeks candle TF sumber.
int mobIndexAt(List<Candle> d, DateTime t) {
  var lo = 0, hi = d.length - 1, r = -1;
  while (lo <= hi) {
    final m = (lo + hi) >> 1;
    if (d[m].t.isAfter(t)) {
      hi = m - 1;
    } else {
      r = m;
      lo = m + 1;
    }
  }
  return r;
}

/// Data TF sumber: candle mentah, hasil mesin existing (dari candle close saja), dan zona OB.
class MobSource {
  final String tf;
  final List<Candle> raw, closed;
  final Smc? smc;
  final List<MobZone> zones;
  final DateTime fetchedAt;
  bool stale = false;
  MobSource(this.tf, this.raw, this.closed, this.smc, this.zones, this.fetchedAt);
}

typedef MobFetch = Future<List<Candle>> Function(String code, String tf);

/// Feed ringan: satu fetch per (instrumen, TF) lalu perbarui HANYA saat candle TF itu baru selesai (atau data belum ada / gagal setelah jeda).
/// Ganti instrumen: seluruh data dibuang dan hasil fetch yang terlambat diabaikan. Ganti TF grafik tidak memengaruhi (data per TF sumber).
class MobFeed {
  final MobFetch fetch;
  final DateTime Function() now;
  final Duration retryGap;
  MobFeed(this.fetch, {DateTime Function()? now, this.retryGap = const Duration(seconds: 60)}) : now = now ?? DateTime.now;

  String? code;
  int version = 0; // naik tiap data berubah (kunci memo tampilan)
  int fetchCount = 0;
  final Map<String, MobSource> _src = {};
  final Map<String, DateTime> _tried = {};
  final Map<String, String> _err = {};
  final Set<String> _busy = {};

  MobSource? source(String tf) => _src[tf];

  /// Pesan gagal terakhir untuk TF yang belum punya data (null bila tidak ada kegagalan).
  String? error(String tf) => _src[tf] == null ? _err[tf] : null;

  void reset(String c) {
    code = c;
    _src.clear();
    _tried.clear();
    _err.clear();
    _busy.clear();
    version++;
  }

  bool due(String tf) {
    final n = now();
    final t = _tried[tf];
    final s = _src[tf];
    if (s == null) return t == null || n.difference(t) >= retryGap;
    if (t != null && n.difference(t) < retryGap) return false;
    // candle berjalan sudah selesai => ada candle baru yang perlu dianalisis ulang
    if (!s.raw.last.t.add(ivDur(s.tf)).isAfter(n)) return true;
    return s.stale;
  }

  /// Muat TF yang diminta bila perlu. true bila ada perubahan tampilan.
  Future<bool> sync(String forCode, Iterable<String> tfs) async {
    if (code != forCode) reset(forCode);
    var changed = false;
    for (final tf in tfs.toSet()) {
      final bk = '$forCode|$tf'; // penanda per (simbol, TF): fetch simbol lama yang terlambat tidak menghapus penanda fetch simbol baru
      if (_busy.contains(bk) || !due(tf)) continue;
      _busy.add(bk);
      _tried[tf] = now();
      try {
        final raw = await fetch(forCode, tf);
        if (code != forCode) return changed; // instrumen berganti saat menunggu: buang hasil
        if (raw.length < 80) throw StateError('data TF sumber kurang');
        final closed = closedOnly(raw, tf, forCode); // aturan candle close yang sama dengan analisis existing
        final s = analyzeSmc(closed, idx: !isForex(forCode), live: raw.last.c);
        final src = MobSource(tf, raw, closed, s, mobZonesOf(s, closed, tf), now());
        _src[tf] = src;
        _err.remove(tf);
        version++;
        changed = true;
      } catch (e) {
        if (code == forCode) _err[tf] = e.toString().split('\n').first;
        final old = _src[tf];
        if (old != null && !old.stale) {
          old.stale = true; // pertahankan data terakhir yang valid, tandai tertahan
          version++;
          changed = true;
        }
      } finally {
        _busy.remove(bk);
      }
      fetchCount++;
    }
    return changed;
  }
}

/// Posisi kiri label agar SELALU muat di dalam area gambar (mis. zona yang mulai dekat tepi kanan). Hanya penempatan label;
/// koordinat zona/harga/timestamp tidak terpengaruh.
double mobLabelX(double wanted, double textW, double width) => math.max(0.0, math.min(wanted, width - textW - 3));

/// Overlay visual: dua kelompok OB (teal/biru) + irisan (kuning). Memakai x()/y() persis milik chart sehingga ikut zoom/pan/skala harga.
/// Ujung kiri zona dipetakan dari TIMESTAMP candle sumber ke indeks chart; zona memanjang ke tepi kanan seperti OB existing.
/// Tidak menyentuh rentang harga chart, crosshair, atau gestur (hanya menggambar).
PriceOverlay multiObOverlay({
  required List<Candle> chart,
  required List<MobZone> z1,
  required List<MobZone> z2,
  required List<MobOverlap> overlaps,
  required String tf1,
  required String tf2,
}) {
  return (canvas, size, x, y, st, end) {
    if (chart.isEmpty) return;
    final cw = (x(1) - x(0)).abs();
    final placed = <Rect>[];
    double left(DateTime t) {
      final i = mobIndexAt(chart, t);
      if (i < 0) return 0; // OB lebih tua dari data chart: mulai dari tepi kiri
      return math.max(0, x(i) - cw / 2);
    }

    bool visible(DateTime t) => mobIndexAt(chart, t) < end; // OB yang mulai setelah area terlihat tidak digambar

    void label(String s, double lx, double ty, Color col) {
      final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(color: col, fontSize: 9.5, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
      lx = mobLabelX(lx, tp.width, size.width);
      var yy = math.max(0.0, math.min(ty, size.height - tp.height - 2));
      for (var k = 0; k < 6; k++) {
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

    void zone(MobZone z, Color col, String tag) {
      if (!visible(z.t)) return;
      final x0 = left(z.t);
      final yTop = y(z.hi), yBot = y(z.lo);
      final r = Rect.fromLTRB(x0, math.min(yTop, yBot), size.width, math.max(yTop, yBot));
      if (r.bottom < 0 || r.top > size.height) return; // zona di luar area harga yang terlihat
      canvas.drawRect(r, Paint()..color = col.withOpacity(0.16));
      canvas.drawRect(r, Paint()
        ..color = col.withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1);
      label('$tag ${z.bull ? '▲' : '▼'} OB', x0 + 3, r.top + 2, col);
    }

    for (final z in z1) {
      zone(z, mobTeal, tfLabelShort(tf1));
    }
    for (final z in z2) {
      zone(z, mobBlue, tfLabelShort(tf2));
    }
    for (final o in overlaps) {
      if (!visible(o.t)) continue;
      final x0 = left(o.t);
      final yTop = y(o.hi), yBot = y(o.lo);
      final r = Rect.fromLTRB(x0, math.min(yTop, yBot), size.width, math.max(yTop, yBot));
      if (r.bottom < 0 || r.top > size.height) continue;
      canvas.drawRect(r, Paint()..color = mobYellow.withOpacity(0.38));
      canvas.drawRect(r, Paint()
        ..color = mobYellow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2);
      label('OVERLAP ${tfLabelShort(tf1)}∩${tfLabelShort(tf2)}', x0 + 3, r.bottom - 12, mobYellow);
    }
  };
}

/// Gabungkan dua overlay (a digambar lebih dulu). Salah satu null => yang lain dikembalikan APA ADANYA (Multi OB OFF tidak membungkus apa pun).
PriceOverlay? mobStack(PriceOverlay? a, PriceOverlay? b) {
  if (a == null) return b;
  if (b == null) return a;
  return (canvas, size, x, y, st, end) {
    a(canvas, size, x, y, st, end);
    b(canvas, size, x, y, st, end);
  };
}

/// Label singkat TF: 5m → M5, 15m → M15, 60m → H1, 4h → H4, 1d → D1, 1wk → W1.
String tfLabelShort(String iv) {
  switch (iv) {
    case '60m':
      return 'H1';
    case '4h':
      return 'H4';
    case '1d':
      return 'D1';
    case '1wk':
      return 'W1';
    default:
      return iv.endsWith('m') ? 'M${iv.substring(0, iv.length - 1)}' : iv.toUpperCase();
  }
}

/// Strip keterangan di bawah toolbar saat Multi OB aktif.
class MobStrip extends StatelessWidget {
  final String tf1, tf2;
  final MobSource? s1, s2;
  final int overlaps;
  final Set<String> failed; // TF yang gagal dimuat (belum ada data); dicoba lagi pada pembaruan berikutnya
  const MobStrip({super.key, required this.tf1, required this.tf2, required this.s1, required this.s2, required this.overlaps, this.failed = const {}});

  String _st(String tf, MobSource? s) => s == null ? '${tfLabelShort(tf)}: ${failed.contains(tf) ? 'gagal dimuat, dicoba lagi pada pembaruan berikutnya' : 'memuat'}' : '${tfLabelShort(tf)}: ${s.zones.length} OB${s.stale ? ' (tertahan)' : ''}';

  @override
  Widget build(BuildContext context) {
    final same = tf1 == tf2;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Multi OB (visual) • '),
            TextSpan(text: '■ ', style: const TextStyle(color: mobTeal)),
            TextSpan(text: '${_st(tf1, s1)} • '),
            TextSpan(text: '■ ', style: const TextStyle(color: mobBlue)),
            TextSpan(text: '${_st(tf2, s2)} • '),
            TextSpan(text: '■ ', style: const TextStyle(color: mobYellow)),
            TextSpan(text: same ? 'TF sama: tidak ada irisan' : 'irisan searah: $overlaps'),
            const TextSpan(text: ' • bukan sinyal, tidak memengaruhi analisis'),
          ]),
          style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
    );
  }
}
