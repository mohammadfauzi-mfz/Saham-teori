import 'package:flutter/material.dart';
import 'data.dart';
import 'ob_alert.dart';
import 'ob_fib.dart';
import 'ob_quality.dart';
import 'ob_strength.dart';
import 'smc.dart';

/// Panel informasi OB Strength (hanya tampilan). Membedakan OB KUAT, OB SETUP, OB CONFIRMED.
/// Bukan sinyal BUY/SELL dan tidak mengubah tampilan zona OB/IFVG yang sudah ada.
class ObPanel extends StatefulWidget {
  final String code, iv;
  final Smc smc;
  final List<Candle> d; // candle close
  final Map<SmcZone, ObQuality>? quality; // OB Quality Rating (0-7) per zona; metrik BERBEDA dari OB Strength (0-100)
  const ObPanel({super.key, required this.code, required this.iv, required this.smc, required this.d, this.quality});

  static String fpOf(ObPanel w) => '${w.code}|${w.iv}|${obFingerprint(w.d)}';

  /// Panel harus menghitung ulang bila kode/TF berubah atau isi candle berubah (walau jumlah dan waktu candle sama).
  static bool needsReload(ObPanel a, ObPanel b) => fpOf(a) != fpOf(b);
  @override
  State<ObPanel> createState() => _ObPanelState();
}

class _Row {
  final SmcZone z;
  final ObScore sc;
  final ObFibInfo fib;
  final String stage;
  _Row(this.z, this.sc, this.fib, this.stage);
}

class _ObPanelState extends State<ObPanel> {
  late Future<List<_Row>> f;
  late String _fp;

  @override
  void initState() {
    super.initState();
    _fp = ObPanel.fpOf(widget);
    f = _load();
  }


  @override
  void didUpdateWidget(covariant ObPanel old) {
    super.didUpdateWidget(old);
    final fp = ObPanel.fpOf(widget);
    if (fp != _fp) {
      _fp = fp;
      f = _load();
    }
  }

  Future<List<_Row>> _load() async {
    final out = <_Row>[];
    try {
      // candle yang masih berjalan (termasuk IDX harian/mingguan) tidak dipakai untuk momentum/skor
      final d = obClosedOnly(widget.d, widget.iv, widget.code, DateTime.now()), sm = widget.smc;
      if (d.length < 60) return out;
      final price = sm.price;
      final st = await ObAlert.stages();
      final plan = obPlanOf(d, sm);
      for (final bull in [true, false]) {
        final l = [
          for (final z in sm.obs)
            if (z.kind == 'OB' && z.bull == bull && (z.status == ZStatus.fresh || z.status == ZStatus.touched || z.status == ZStatus.partial)) z
        ]..sort((a, b) => (((a.lo + a.hi) / 2) - price).abs().compareTo((((b.lo + b.hi) / 2) - price).abs()));
        if (l.isEmpty) continue;
        final z = l.first;
        var htf = ObHtf.unavailable;
        try {
          htf = await ObAlert.htfRel(widget.code, widget.iv, bull);
        } catch (_) {}
        final fib = obFibGate(d, plan, z);
        final sc = scoreOb(d, z, obBreakOf(sm, z), htf: htf, fib: fib);
        final id = obId(widget.code, widget.iv, d, z);
        out.add(_Row(z, sc, fib, id == null ? '' : (st[id] ?? '')));
      }
    } catch (_) {}
    return out;
  }

  String _f(double v) => v.toStringAsFixed(v.abs() >= 100 ? 2 : 4);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_Row>>(
      future: f,
      builder: (c, s) {
        final rows = s.data ?? const <_Row>[];
        if (rows.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(top: 6, bottom: 4),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(border: Border.all(color: Colors.blueGrey), borderRadius: BorderRadius.circular(6)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('OB Strength (informasi, konfigurasi awal belum tervalidasi)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            const Text('Skor = karakteristik OB, bukan probabilitas dan bukan sinyal BUY/SELL.', style: TextStyle(fontSize: 11, color: Colors.grey)),
            for (final r in rows) ..._row(r),
          ]),
        );
      },
    );
  }

  List<Widget> _row(_Row r) {
    // OB CONFIRMED / OB SETUP berasal dari tahap notifikasi yang tercatat; OB KUAT dari kategori skor.
    String badge;
    Color col;
    if (r.stage == 'C') {
      badge = 'OB CONFIRMED';
      col = Colors.greenAccent;
    } else if (r.stage == 'B') {
      badge = 'OB SETUP (menunggu konfirmasi)';
      col = Colors.amber;
    } else if (r.sc.category == 'HIGH') {
      badge = 'OB KUAT (pantauan)';
      col = Colors.lightBlueAccent;
    } else if (r.sc.category == 'MEDIUM') {
      badge = 'OB sedang';
      col = Colors.white70;
    } else {
      badge = 'OB lemah';
      col = Colors.grey;
    }
    final fibLine = r.fib.noteText + (r.fib.result == ObFibResult.related && r.fib.plan != null
        ? ' • Entry 0,236–0,5: ${_f(r.fib.plan!.retr(0.236))}–${_f(r.fib.plan!.retr(0.5))} (informasi; konvensi belum diverifikasi)'
        : '');
    return [
      const SizedBox(height: 4),
      Text('${r.z.bull ? 'Bullish' : 'Bearish'} ${_f(r.z.lo)}–${_f(r.z.hi)} • $badge', style: TextStyle(fontSize: 13, color: col, fontWeight: FontWeight.bold)),
      Text(r.sc.label, style: const TextStyle(fontSize: 12)),
      if (widget.quality?[r.z] != null)
        Text('OB Quality ${widget.quality![r.z]!.label} • ${widget.quality![r.z]!.scoreRangeText} • ${widget.quality![r.z]!.freshness} (metrik berbeda dari Strength 0–100; rincian faktor di panel OB Quality)',
            style: const TextStyle(fontSize: 11, color: Colors.lightGreenAccent)),
      Text('Terpenuhi: ${r.sc.supporting.map((x) => x.name).join(', ')}${r.sc.unmet.isEmpty ? '' : ' • Belum/tidak tersedia: ${r.sc.unmet.map((x) => x.name).join(', ')}'}',
          style: const TextStyle(fontSize: 11, color: Colors.grey)),
      Text(fibLine, style: const TextStyle(fontSize: 11, color: Colors.purpleAccent)),
    ];
  }
}
