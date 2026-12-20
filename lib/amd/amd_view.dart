// AMD (Observasi) — Tahap 4: VISUALISASI. Hanya MEMBACA keluaran modul AMD (amd_accumulation / amd_manipulation / amd_distribution) dan
// hasil analyzeSmc; tidak mengubah apa pun, tidak masuk skor/sinyal/entry/SL/TP/notifikasi. Dipasang sebagai (1) panel di luar plot
// dan (2) overlay yang digabung lewat parameter `overlay` PricePainter yang sudah ada (charts.dart tidak diubah).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../charts.dart' show PriceOverlay, placedLabelRects;
import '../data.dart';
import '../smc.dart' show analyzeSmc;
import 'amd_accumulation.dart';
import 'amd_distribution.dart';
import 'amd_manipulation.dart';

/// Warna per fase (konsisten di panel dan chart). Distribution sengaja BUKAN hijau/merah agar tidak terbaca sebagai BUY/SELL;
/// arah ditunjukkan oleh panah ▲/▼.
const Color kAmdAcc = Color(0xFF42A5F5); // biru
const Color kAmdMan = Color(0xFFFFA726); // oranye
const Color kAmdDis = Color(0xFFBA68C8); // ungu

/// Candle terbaru yang dipakai AMD (batas biaya hitung). SMC sendiri hanya memakai 600 candle terakhir.
const int kAmdMaxBars = 1500;

/// Ukuran font label chart (dp). Dipertahankan 9 setelah uji tampilan HP; lihat docs/amd/AMD_STAGE4_VISUALISASI.md.
const double kAmdLabelFont = 9;

/// Hasil AMD untuk satu (kode, TF, candle terakhir). Indeks di semua objek sudah DIGESER ke indeks data penuh (`off`).
class AmdView {
  final String tf;
  final int n; // jumlah candle selesai pada data penuh
  final DateTime lastT; // waktu candle selesai terakhir (kunci kesesuaian timestamp)
  final int off; // geseran indeks irisan -> data penuh
  final AmdAccResult acc;
  final AmdManipResult man;
  final AmdDistResult dist;
  const AmdView(this.tf, this.n, this.lastT, this.off, this.acc, this.man, this.dist);

  List<AmdRange> get ranges => [...acc.ended, if (acc.active != null) acc.active!];

  /// Distribution yang belum INVALIDATED.
  List<AmdDistribution> get liveDists => [for (final x in dist.distributions) if (x.status != AmdDistStatus.invalidated) x];

  /// Sweep yang masih "hidup": tidak gagal DAN (range-nya masih aktif ATAU dipakai Distribution yang belum INVALIDATED).
  List<AmdManip> get liveManips {
    final rid = {for (final r in ranges) if (r.active) r.id};
    final used = {for (final x in liveDists) ...x.manipulationIds};
    return [for (final m in man.manips) if (!m.failed && (rid.contains(m.rangeId) || used.contains(m.id))) m];
  }
}

/// Jalankan Accumulation -> Manipulation -> Distribution pada candle SELESAI. SMC dihitung terpisah (default) dan hanya dibaca.
/// null bila data kurang. Tidak menyentuh state SMC/rekomendasi halaman.
AmdView? buildAmdView(List<Candle> closed, String tf) {
  // ISOLASI: kegagalan apa pun di AMD tidak boleh merambat ke halaman/sinyal; hasilnya "tidak ada AMD" (null).
  try {
    return _buildAmdView(closed, tf);
  } catch (_) {
    return null;
  }
}

AmdView? _buildAmdView(List<Candle> closed, String tf) {
  if (closed.length < 80) return null;
  final off = math.max(0, closed.length - kAmdMaxBars);
  final dd = off == 0 ? closed : closed.sublist(off);
  final sm = analyzeSmc(dd);
  if (sm == null) return null;
  final acc = amdAccumulation(dd, tf: tf);
  final man = amdManipulationFromSmc(dd, sm, tf: tf, acc: acc);
  final dist = amdDistribution(dd, tf: tf, acc: acc, man: man, breaks: sm.allBreaks);
  return AmdView(tf, closed.length, closed.last.t, off, acc, man, dist);
}

/// Gabungkan dua overlay. Bila salah satu null, kembalikan yang lain APA ADANYA (toggle OFF => perilaku lama persis).
PriceOverlay? composeOverlays(PriceOverlay? a, PriceOverlay? b) {
  if (a == null) return b;
  if (b == null) return a;
  return (canvas, size, x, y, st, end) {
    a(canvas, size, x, y, st, end);
    b(canvas, size, x, y, st, end);
  };
}

// ───────────────────────────── ringkasan (panel) ─────────────────────────────

String _p(double v) => v.abs() >= 10 ? v.toStringAsFixed(2) : v.toStringAsFixed(5);

/// Waktu lokal perangkat (sama dengan sumbu chart). Hanya untuk tampilan: timestamp internal dan ID tidak berubah.
String _ts(DateTime t) {
  final u = t.toLocal();
  String z(int v) => v.toString().padLeft(2, '0');
  return '${u.year}-${z(u.month)}-${z(u.day)} ${z(u.hour)}:${z(u.minute)}';
}

/// Singkatan status (dijelaskan di legenda panel): DEV / CNF / WKN / INV.
String _abbr(String full) =>
    const {'DEVELOPING': 'DEV', 'CONFIRMED': 'CNF', 'WEAKENING': 'WKN', 'INVALIDATED': 'INV'}[full] ?? full;

const String kAmdLegend = 'DEV=Developing • CNF=Confirmed • WKN=Weakening • INV=Invalidated • M=asal manipulation • B=asal breakout\n'
    'SWP=sweep • REJ=rejection • REV=reversal potential • ✓=terkonfirmasi • ✕=gagal/invalid • label ringkas: S=sweep, R=rejection, V=reversal, A=accumulation';

String _accCode(AmdAccStatus s) => const {AmdAccStatus.developing: 'DEVELOPING', AmdAccStatus.confirmed: 'CONFIRMED', AmdAccStatus.invalidated: 'INVALIDATED'}[s]!;

/// Satu baris ringkasan fase. [detail] = ID + timestamp + alasan (untuk panel detail).
class AmdRow {
  final String phase; // ACC | MAN | DIS
  final Color color;
  final String text;
  final List<String> detail;
  final bool active;
  const AmdRow(this.phase, this.color, this.text, this.detail, this.active);
}

String _manLabel(AmdManip m) =>
    '${m.high ? 'sweep atas' : 'sweep bawah'} • ${m.status.code}${m.confirmed && m.sharedWith != null ? ' (bukti dipakai bersama)' : ''}';

String _disLabel(AmdDistribution x) =>
    '${x.bull ? '▲ bullish' : '▼ bearish'} • ${x.status.code} • dari ${x.origin == 'manipulation' ? 'manipulation' : 'breakout'}';

/// Ringkasan fase TERKINI. Default hanya item aktif; [history] menambahkan item selesai/gagal (INVALIDATED / SWEEP_FAILED) sebagai arsip.
List<AmdRow> amdRows(AmdView v, {bool history = false}) {
  final rows = <AmdRow>[];
  final a = v.acc.active;
  if (a != null) {
    rows.add(AmdRow('ACC', kAmdAcc, 'Accumulation ${_accCode(a.status)} • ${_p(a.lo)}–${_p(a.hi)}', [
      a.id,
      'terdeteksi ${_ts(a.events.first.knownT)}',
      if (a.confirmedIdx != null) 'dikonfirmasi ${_ts(a.events.firstWhere((e) => e.type == 'CONFIRMED').knownT)}',
    ], true));
  } else {
    rows.add(const AmdRow('ACC', kAmdAcc, 'Accumulation: tidak ada range aktif', [], false));
  }
  final lm = v.liveManips;
  if (lm.isEmpty) {
    rows.add(const AmdRow('MAN', kAmdMan, 'Manipulation: tidak ada sweep aktif', [], false));
  } else {
    for (final m in lm.reversed.take(2)) {
      rows.add(AmdRow('MAN', kAmdMan, 'Manipulation ${_manLabel(m)}', [
        m.id,
        'status ${m.status.code} sejak ${_ts(m.events.last.knownT)}',
        if (m.confirmId != null) 'bukti CHoCH/MSS: ${m.confirmId}',
      ], true));
    }
  }
  final ld = v.liveDists;
  if (ld.isEmpty) {
    rows.add(const AmdRow('DIS', kAmdDis, 'Distribution: tidak ada ekspansi aktif', [], false));
  } else {
    for (final x in ld.reversed.take(2)) {
      rows.add(AmdRow('DIS', kAmdDis, 'Distribution ${_disLabel(x)}', [
        x.id,
        'terkait: ${x.accumulationId}',
        for (final m in x.manipulationIds) m,
        'status ${x.status.code} sejak ${_ts(x.events.last.knownT)}',
        if (x.weakReason != null) 'melemah: ${x.weakReason}',
      ], true));
    }
  }
  if (history) {
    final endedR = v.acc.ended.reversed.take(3);
    for (final r in endedR) {
      rows.add(AmdRow('ACC', kAmdAcc, 'Arsip: Accumulation INVALIDATED (${r.endReason}) • ${_p(r.lo)}–${_p(r.hi)}', [r.id], false));
    }
    final live = {for (final m in lm) m.id};
    for (final m in v.man.manips.reversed.where((m) => !live.contains(m.id)).take(3)) {
      rows.add(AmdRow('MAN', kAmdMan, 'Arsip: ${_manLabel(m)}${m.failReason != null ? ' (${m.failReason})' : ''}', [m.id], false));
    }
    for (final x in v.dist.distributions.reversed.where((x) => x.status == AmdDistStatus.invalidated).take(3)) {
      rows.add(AmdRow('DIS', kAmdDis, 'Arsip: ${_disLabel(x)} (${x.invalidReason})', [x.id], false));
    }
  }
  return rows;
}

class AmdPanel extends StatelessWidget {
  final AmdView view;
  final bool history;
  final ValueChanged<bool> onHistory;
  const AmdPanel({super.key, required this.view, required this.history, required this.onHistory});

  @override
  Widget build(BuildContext context) {
    List<AmdRow> rows;
    try {
      rows = amdRows(view, history: history);
    } catch (_) {
      rows = const [AmdRow('AMD', Colors.white54, 'AMD: ringkasan tidak tersedia', [], false)]; // ISOLASI: panel tetap tampil
    }
    return Container(
      key: const ValueKey('amdPanel'),
      margin: const EdgeInsets.only(top: 4, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0x990B1220), borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('AMD (Observasi)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white70)),
          const SizedBox(width: 8),
          const Text('BUKAN SINYAL', style: TextStyle(fontSize: 9, color: Colors.white38, letterSpacing: 0.5)),
          const Spacer(),
          FilterChip(
              label: const Text('Arsip', style: TextStyle(fontSize: 11)),
              selected: history,
              visualDensity: VisualDensity.compact,
              onSelected: onHistory),
        ]),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 3, right: 6),
                  decoration: BoxDecoration(color: r.active ? r.color : r.color.withOpacity(0.35), shape: BoxShape.circle)),
              Expanded(child: Text(r.text, style: TextStyle(fontSize: 11, color: r.active ? r.color : Colors.white38, fontWeight: r.active ? FontWeight.w600 : FontWeight.w400))),
            ]),
          ),
        const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text(kAmdLegend, key: ValueKey('amdLegend'), style: TextStyle(fontSize: 9, color: Colors.white38, height: 1.25))),
        Material(
          type: MaterialType.transparency,
          child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey('amdDetail'),
            tilePadding: EdgeInsets.zero,
            dense: true,
            visualDensity: VisualDensity.compact,
            title: const Text('Detail (ID & waktu)', style: TextStyle(fontSize: 11, color: Colors.white54)),
            children: [
              Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(
                      'Waktu lokal perangkat (sama dengan sumbu chart)\n' +
                          [for (final r in rows) if (r.detail.isNotEmpty) '${r.phase}\n  ${r.detail.join('\n  ')}'].join('\n'),
                      style: const TextStyle(fontSize: 10, color: Colors.white54, fontFamily: 'monospace'))),
            ],
          ),
        )),
      ]),
    );
  }
}

// ───────────────────────────── overlay chart ─────────────────────────────

/// Overlay AMD, atau null bila [v] tidak cocok dengan data yang digambar (TF berbeda / candle terakhir berbeda) atau tidak ada.
/// Semua posisi memakai x()/y() PERSIS yang dipakai candle, jadi ikut pan/zoom dan selalu selaras dengan timestamp.
///
/// [cross]: indeks crosshair aktif (bila ada). Isi kotak Accumulation TIDAK menimpa garis crosshair (dipotong, bukan digambar ulang).
/// [fontSize]/[fontFamily]/[fontFallback]: untuk pengujian tampilan; nilai bawaan = tampilan produksi (9, font sistem).
PriceOverlay? amdOverlayOf(AmdView? v, List<Candle> d, String iv,
    {bool history = false, int? cross, double fontSize = kAmdLabelFont, String? fontFamily, List<String>? fontFallback}) {
  if (v == null || v.tf != iv || d.length < v.n || v.n == 0 || d[v.n - 1].t != v.lastT) return null;
  final ts = TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, fontFamily: fontFamily, fontFamilyFallback: fontFallback);
  return (canvas, size, x, y, st, end) {
    // ISOLASI: error saat menggambar AMD tidak boleh mengganggu chart/overlay lain.
    try {
      _paintAmd(canvas, size, v, d, history, x, y, st, end, cross, ts);
    } catch (_) {}
  };
}

void _dashed(Canvas c, Offset a, Offset b, Paint p, {double on = 4, double off = 4}) {
  final dx = b.dx - a.dx, dy = b.dy - a.dy;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 1) return;
  final ux = dx / len, uy = dy / len;
  for (var t = 0.0; t < len; t += on + off) {
    final e = math.min(t + on, len);
    c.drawLine(Offset(a.dx + ux * t, a.dy + uy * t), Offset(a.dx + ux * e, a.dy + uy * e), p);
  }
}

/// Label bertingkat: (1) label lengkap, 6 percobaan geser; (2) label ringkas/simbol, 6 percobaan; (3) label ringkas dipaksa di posisi awal
/// (boleh bertumpuk, tetapi status tidak hilang). Status lengkap selalu ada di panel Detail.
void _label(Canvas c, String full, String short, Offset o, Color col, List<Rect> taken, Size size, TextStyle st) {
  final fixed = placedLabelRects();
  bool tryDraw(String s, {bool force = false}) {
    final tp = TextPainter(text: TextSpan(text: s, style: st.copyWith(color: col)), textDirection: TextDirection.ltr)..layout();
    final dx = o.dx.clamp(0.0, math.max(0.0, size.width - tp.width - 2)).toDouble();
    var y = o.dy;
    for (var i = 0; i < 6; i++) {
      final r = Rect.fromLTWH(dx, y, tp.width, tp.height).inflate(0.5);
      final inside = y >= 0 && y + tp.height <= size.height;
      if (force ? inside : (inside && !taken.any((t) => t.overlaps(r)) && !fixed.any((t) => t.overlaps(r)))) {
        tp.paint(c, Offset(dx, y));
        taken.add(r);
        return true;
      }
      if (force) break;
      y += tp.height + 1;
    }
    if (force) {
      final yy = o.dy.clamp(0.0, math.max(0.0, size.height - tp.height)).toDouble();
      tp.paint(c, Offset(dx, yy));
      taken.add(Rect.fromLTWH(dx, yy, tp.width, tp.height));
      return true;
    }
    return false;
  }

  if (tryDraw(full)) return;
  if (short.isNotEmpty && tryDraw(short)) return;
  if (short.isNotEmpty) tryDraw(short, force: true);
}

/// Isi kotak tanpa menutupi garis crosshair (celah ±1 px di sekitar garis); tanpa crosshair = satu persegi biasa.
@visibleForTesting
void amdFillExcept(Canvas c, Rect r, Paint p, {double? cx, double? cy}) {
  List<List<double>> cut(double a, double b, double? m) {
    if (m == null || m <= a || m >= b) return [[a, b]];
    return [
      [a, math.max(a, m - 1.0)],
      [math.min(b, m + 1.0), b]
    ];
  }

  for (final xs in cut(r.left, r.right, cx)) {
    for (final ys in cut(r.top, r.bottom, cy)) {
      if (xs[1] > xs[0] && ys[1] > ys[0]) c.drawRect(Rect.fromLTRB(xs[0], ys[0], xs[1], ys[1]), p);
    }
  }
}

void _paintAmd(Canvas canvas, Size size, AmdView v, List<Candle> d, bool history, double Function(int) x, double Function(double) y, int st, int end, int? cross, TextStyle ts) {
  final cxi = (cross != null && cross >= st && cross < end && cross < d.length) ? cross : null;
  final double? cx = cxi == null ? null : x(cxi), cy = cxi == null ? null : y(d[cxi].c);
  final off = v.off, last = v.n - 1;
  final cw = x(st + 1) - x(st);
  final taken = <Rect>[];
  bool vis(int a, int b) => b >= st && a < end;

  // 1) Accumulation: kotak. DEVELOPING = putus-putus, CONFIRMED = garis tebal; INVALIDATED (hanya Arsip) = redup, berhenti di candle akhir.
  for (final r in v.ranges) {
    final inv = r.status == AmdAccStatus.invalidated;
    if (inv && !history) continue;
    final s = r.startIdx + off;
    final e = inv ? (r.endIdx ?? last) + off : last;
    if (!vis(s, e)) continue;
    final k = inv ? 0.35 : 1.0;
    final rect = Rect.fromLTRB(x(s) - cw / 2, y(r.hi), x(e) + cw / 2, y(r.lo));
    amdFillExcept(canvas, rect, Paint()..color = kAmdAcc.withOpacity((r.status == AmdAccStatus.confirmed ? 0.12 : 0.07) * k), cx: cx, cy: cy);
    final bp = Paint()
      ..color = kAmdAcc.withOpacity((r.status == AmdAccStatus.confirmed ? 0.85 : 0.6) * k)
      ..strokeWidth = r.status == AmdAccStatus.confirmed ? 1.4 : 1
      ..style = PaintingStyle.stroke;
    if (r.status == AmdAccStatus.confirmed) {
      canvas.drawRect(rect, bp);
    } else {
      _dashed(canvas, rect.topLeft, rect.topRight, bp);
      _dashed(canvas, rect.bottomLeft, rect.bottomRight, bp);
      _dashed(canvas, rect.topLeft, rect.bottomLeft, bp);
      _dashed(canvas, rect.topRight, rect.bottomRight, bp);
    }
    _label(
        canvas,
        inv ? 'ACC INV·${r.endReason}' : (r.status == AmdAccStatus.confirmed ? 'ACC CNF' : 'ACC DEV'),
        inv ? 'A✕' : (r.status == AmdAccStatus.confirmed ? 'A✓' : 'A…'),
        Offset(math.max(0, rect.left) + 2, rect.top + 1),
        kAmdAcc.withOpacity(inv ? 0.5 : 1),
        taken,
        size,
        ts);
  }

  // 2) Distribution: vektor net (close awal -> close terakhir/akhir) + panah ▲/▼ + label status & asal (M = manipulation, B = breakout).
  for (final xd in v.dist.distributions) {
    final inv = xd.status == AmdDistStatus.invalidated;
    if (inv && !history) continue;
    final s = xd.startIdx + off;
    final e = inv ? xd.events.last.knownIdx + off : last;
    if (!vis(s, e) || s < 0 || s >= d.length || e >= d.length) continue;
    final k = inv ? 0.35 : (xd.status == AmdDistStatus.weakening ? 0.6 : 1.0);
    final col = kAmdDis.withOpacity(k);
    final line = Paint()
      ..color = col
      ..strokeWidth = xd.status == AmdDistStatus.confirmed ? 1.6 : 1.1;
    final a = Offset(x(s), y(d[s].c)), b = Offset(x(e), y(d[e].c));
    if (!inv) {
      // vektor hanya untuk Distribution aktif; arsip (INVALIDATED) cukup panah + label agar tidak menyeberangi chart
      if (xd.status == AmdDistStatus.developing || xd.status == AmdDistStatus.weakening) {
        _dashed(canvas, a, b, line, on: 5, off: 3);
      } else {
        canvas.drawLine(a, b, line);
      }
    }
    final ty = xd.bull ? y(d[s].l) + 7 : y(d[s].h) - 7;
    final tri = Path()
      ..moveTo(x(s), xd.bull ? ty - 6 : ty + 6)
      ..lineTo(x(s) - 4.5, xd.bull ? ty + 3 : ty - 3)
      ..lineTo(x(s) + 4.5, xd.bull ? ty + 3 : ty - 3)
      ..close();
    canvas.drawPath(tri, Paint()..color = col);
    final org = xd.origin == 'manipulation' ? 'M' : 'B';
    final arrow = xd.bull ? '▲' : '▼';
    final tag = 'DIS$arrow ${_abbr(xd.status.code)}·$org';
    _label(canvas, tag, '$arrow$org', Offset(x(s) + 6, xd.bull ? ty + 4 : ty - 14), col, taken, size, ts);
  }

  // 3) Manipulation: penanda sweep di ujung wick + garis level sampai candle konfirmasi. Gagal (✕) berbeda dari terkonfirmasi (✓ terisi).
  final liveIds = {for (final m in v.liveManips) m.id};
  for (final m in v.man.manips) {
    final live = liveIds.contains(m.id);
    if (!live && !history) continue;
    final s = m.eventIdx + off;
    if (!vis(s, s) || s < 0 || s >= d.length) continue;
    final failed = m.failed;
    final conf = m.confirmed;
    final k = live ? 1.0 : 0.4;
    final col = kAmdMan.withOpacity(k);
    final yy = y(m.extreme);
    final c0 = (m.confirmedIdx + off).clamp(0, d.length - 1).toInt();
    canvas.drawLine(Offset(x(s), y(m.level)), Offset(x(math.max(s, c0)) + cw / 2, y(m.level)),
        Paint()
          ..color = col.withOpacity(0.7 * k)
          ..strokeWidth = 1);
    final dir = m.high ? -1.0 : 1.0; // sweep atas: marker di atas wick
    final cy = yy + dir * 7;
    if (failed) {
      final p = Paint()
        ..color = col
        ..strokeWidth = 1.4;
      canvas.drawLine(Offset(x(s) - 3.5, cy - 3.5), Offset(x(s) + 3.5, cy + 3.5), p);
      canvas.drawLine(Offset(x(s) - 3.5, cy + 3.5), Offset(x(s) + 3.5, cy - 3.5), p);
    } else {
      canvas.drawCircle(
          Offset(x(s), cy),
          4,
          Paint()
            ..color = col
            ..style = conf ? PaintingStyle.fill : PaintingStyle.stroke
            ..strokeWidth = 1.3);
    }
    final full = failed
        ? 'SWP ✕'
        : (conf ? 'MAN ✓' : (m.status == AmdManipStatus.reversalPotential ? 'SWP·REV' : (m.status == AmdManipStatus.rejectionObserved ? 'SWP·REJ' : 'SWP')));
    final sh = failed
        ? '✕'
        : (conf ? '✓' : (m.status == AmdManipStatus.reversalPotential ? 'V' : (m.status == AmdManipStatus.rejectionObserved ? 'R' : 'S')));
    _label(canvas, full, sh, Offset(x(s) + 6, m.high ? cy - 12 : cy + 3), col, taken, size, ts);
  }
}
