import 'package:flutter/material.dart';
import 'ui.dart';

/// Satu kelompok opsi pada toolbar grafik (mis. Chart, Indikator, SMC, HTF, Tambahan).
class ToolbarGroup {
  final String label;
  final List<Widget> chips;
  const ToolbarGroup(this.label, this.chips);
}

/// Toolbar grafik satu baris yang dapat digulung horizontal (seperti TradingView). Hanya tampilan:
/// tidak mengubah fungsi chip, ukuran/skala grafik, maupun gestur Chart Navigation (berada di luar area grafik).
/// Gulir vertikal di atas toolbar tetap diteruskan ke halaman (hanya sumbu horizontal yang dipegang toolbar).
class ChartToolbar extends StatelessWidget {
  final List<ToolbarGroup> groups;
  const ChartToolbar({super.key, required this.groups});

  @override
  Widget build(BuildContext context) {
    final kids = <Widget>[];
    for (var g = 0; g < groups.length; g++) {
      final grp = groups[g];
      if (grp.chips.isEmpty) continue;
      if (kids.isNotEmpty) {
        kids.add(Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 8), color: kLine));
      }
      kids.add(Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(grp.label.toUpperCase(), style: const TextStyle(fontSize: 9, letterSpacing: 0.6, color: kMuted, fontWeight: FontWeight.w600))));
      for (final c in grp.chips) {
        kids.add(Padding(padding: const EdgeInsets.only(right: 6), child: c));
      }
    }
    return SizedBox(
        height: 40,
        child: SingleChildScrollView(
            key: const ValueKey('chartToolbarScroll'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: kids)));
  }
}
