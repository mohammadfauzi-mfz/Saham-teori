import 'package:flutter/material.dart';
import 'ob_quality.dart';
import 'smc.dart';

/// Panel detail OB Quality Rating (OB+A/B/C) — hanya tampilan, tanpa deteksi ketukan di grafik.
/// OB Quality (0-7, struktur) dan OB Strength (0-100) adalah DUA METRIK BERBEDA dan tidak setara. Bukan sinyal BUY/SELL.
class ObQualityList extends StatelessWidget {
  final Smc smc;
  final int n; // jumlah candle yang dianalisis SMC (candle close)
  const ObQualityList({super.key, required this.smc, required this.n});

  static Color colorOf(String r) => r == 'A' ? const Color(0xFFEEFF41) : (r == 'B' ? const Color(0xFFFFB300) : const Color(0xFF9E9E9E));

  static String _f(double v) => v.toStringAsFixed(v.abs() >= 100 ? 2 : 4);

  /// OB yang dirating, urut dari terdekat ke harga, maks. [max].
  static List<SmcZone> pick(Smc sm, {int max = 6}) {
    final l = [for (final z in sm.obs) if (z.kind == 'OB') z]
      ..sort((a, b) => (((a.lo + a.hi) / 2) - sm.price).abs().compareTo((((b.lo + b.hi) / 2) - sm.price).abs()));
    return l.take(max).toList();
  }

  @override
  Widget build(BuildContext context) {
    final qm = obQualityMap(smc, n);
    final zs = pick(smc);
    if (zs.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(border: Border.all(color: Colors.blueGrey), borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('OB Quality Rating (deskriptif, parameter awal belum divalidasi)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        const Text(
            'Skor 0–7 dari faktor struktur (A: 6–7, B: 4–5, C: 0–3). Bukan sinyal BUY/SELL, bukan probabilitas menang, dan BUKAN OB Strength 0–100 (metrik lain). Faktor tidak diketahui tidak diberi poin; bila ada, ditampilkan kisaran skor dan rating sementara (label grafik diberi tanda ?).',
            style: TextStyle(fontSize: 11, color: Colors.grey)),
        const Text(
            'Catatan: MSS menurut definisi engine sudah mensyaratkan displacement, sehingga faktor Displacement dan BOS/MSS dapat memberi poin dari kejadian break yang sama.',
            style: TextStyle(fontSize: 11, color: Colors.amber)),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: Column(children: [for (final z in zs) if (qm[z] != null) _tile(z, qm[z]!)]),
        ),
      ]),
    );
  }

  Widget _tile(SmcZone z, ObQuality q) {
    final c = colorOf(q.rating);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(left: 4, bottom: 4),
      title: Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
        TextSpan(text: '${z.bull ? 'Bullish' : 'Bearish'} ${_f(z.lo)}–${_f(z.hi)} • '),
        TextSpan(text: q.label, style: TextStyle(color: c, fontWeight: FontWeight.bold)),
        TextSpan(text: ' • ${q.scoreRangeText} • ${q.freshness}${q.unknownCount > 0 ? ' • ${q.unknownCount} tidak diketahui' : ''}'),
      ])),
      children: [
        if (q.unknownCount > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
                q.certain
                    ? 'Rating tetap ${q.rating}: ${q.unknownCount} faktor tidak diketahui tidak akan mengubah kategori (skor ${q.score}–${q.maxScore}).'
                    : 'Rating sementara ${q.ratingRangeText}: faktor tidak diketahui dapat mengubah kategori (skor ${q.score}–${q.maxScore}).',
                style: TextStyle(fontSize: 11, color: q.certain ? Colors.white70 : Colors.amber)),
          ),
        for (final f in q.factors) _factor(f),
      ],
    );
  }

  Widget _factor(ObQFactor f) {
    final mark = f.state == QState.yes ? '✓' : (f.state == QState.no ? '✗' : '?');
    final col = f.state == QState.yes ? Colors.greenAccent : (f.state == QState.no ? Colors.white54 : Colors.amber);
    return Align(
      alignment: Alignment.centerLeft,
      child: Text('$mark ${f.name} (${f.points}/${f.max}) — ${f.stateText}: ${f.note}', style: TextStyle(fontSize: 11, color: col)),
    );
  }
}
