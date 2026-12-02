import 'package:flutter/material.dart';
import 'data.dart';
import 'lists_pages.dart';
import 'service.dart';
import 'theories.dart';
import 'session.dart';

/// Sub-tab Screener: instrumen forex/emas yang cocok untuk sesi pasar yang sedang berjalan.
class SessionTab extends StatefulWidget {
  final void Function(String) onOpen;
  const SessionTab({super.key, required this.onOpen});
  @override
  State<SessionTab> createState() => _SessionTabState();
}

String _desc(String n) {
  switch (n) {
    case 'London + New York':
      return 'Dua pusat pasar buka bersamaan: likuiditas dan volatilitas tertinggi hari ini.';
    case 'London':
      return 'Pusat pasar Eropa: arah hari biasanya terbentuk, terutama 3 jam pertama.';
    case 'New York':
      return 'Pasar AS: bereaksi pada data AS; melambat menjelang tutup.';
    case 'Rollover':
      return 'Pergantian hari broker: spread melebar dan harga bisa melompat.';
    default:
      return 'Asia-Pasifik: pasangan JPY/AUD/NZD aktif, yang lain cenderung sepi.';
  }
}

class _SessionTabState extends State<SessionTab> {
  final Map<String, Quick> q = {};
  bool running = false;
  int done = 0, total = 0;

  static const all = [...forexPairs, 'XAGUSD'];

  Future<void> scan(List<String> codes) async {
    setState(() {
      running = true;
      done = 0;
      total = codes.length;
    });
    for (var k = 0; k < codes.length; k += 4) {
      await Future.wait(codes.skip(k).take(4).map((c) async {
        try {
          q[c] = await quick(c);
        } catch (_) {}
        done++;
      }));
      if (!mounted) return;
      setState(() {});
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final s = fxSession('EURUSD', now);
    final fits = {for (final c in all) c: sessionFit(c, s)};
    final sorted = [...all]..sort((a, b) {
        final d = fits[b]!.level.compareTo(fits[a]!.level);
        if (d != 0) return d;
        return (q[b]?.ratio ?? 0).compareTo(q[a]?.ratio ?? 0);
      });
    final top = sorted.where((c) => fits[c]!.level >= 2).toList();
    const names = ['Hindari', 'Kurang aktif', 'Cocok', 'Sangat cocok'];
    const cols = [Colors.redAccent, Colors.white54, Colors.lightGreenAccent, Colors.greenAccent];
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Sesi sekarang: ${s.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          Text(_desc(s.name), style: const TextStyle(fontSize: 12.5, height: 1.4)),
          const SizedBox(height: 2),
          Text('Berikutnya: ${s.next}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton.icon(
                onPressed: running || top.isEmpty ? null : () => scan(top),
                icon: const Icon(Icons.radar, size: 18),
                label: const Text('Pindai skor yang cocok')),
            const SizedBox(width: 10),
            if (running || done > 0) Text('$done/$total'),
          ]),
          if (running) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator()),
        ]),
      ),
    ];
    for (var lv = 3; lv >= 0; lv--) {
      final g = sorted.where((c) => fits[c]!.level == lv).toList();
      if (g.isEmpty) continue;
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Text(names[lv], style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: cols[lv])),
      ));
      for (final c in g) {
        final x = q[c];
        priceDec = decFor(c);
        children.add(ListTile(
          dense: true,
          onTap: () => widget.onOpen(c),
          title: Text(c, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
              '${fits[c]!.why}${x == null ? '' : '\n${f0(x.price)}  ${x.chg >= 0 ? '+' : ''}${x.chg.toStringAsFixed(2)}%${x.reco.inZone ? '  • DI ZONA BELI' : ''}'}',
              style: const TextStyle(fontSize: 12)),
          trailing: x == null
              ? null
              : Text('${x.reco.score}/${x.reco.total}', style: TextStyle(color: scoreColor(x.ratio), fontWeight: FontWeight.bold)),
        ));
      }
    }
    children.add(const Padding(
      padding: EdgeInsets.all(12),
      child: Text(
          'Kecocokan dinilai dari likuiditas dan volatilitas umum tiap sesi (jam musim dingin/panas dihitung per bulan), bukan jaminan hasil. '
          'Di aplikasi ini belum terbukti secara statistik bahwa memilih instrumen menurut sesi menaikkan hasil. Skor teori hanya tampil setelah dipindai.',
          style: TextStyle(fontSize: 11, color: Colors.white38)),
    ));
    return ListView(children: children);
  }
}
