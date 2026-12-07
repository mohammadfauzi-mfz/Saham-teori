import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kBg = Color(0xFF0A0E14);
const kS1 = Color(0xFF111722);
const kS2 = Color(0xFF171F2E);
const kS3 = Color(0xFF1D2738);
const kLine = Color(0xFF222C3D);
const kAccent = Color(0xFF2DD4BF);
const kUp = Color(0xFF26D9A0);
const kDown = Color(0xFFF2575F);
const kMuted = Color(0xFF8A97AB);

/// Tema gelap profesional (navy-charcoal, aksen teal).
ThemeData appTheme() {
  final base = ColorScheme.fromSeed(seedColor: kAccent, brightness: Brightness.dark);
  final cs = base.copyWith(
    primary: kAccent,
    onPrimary: const Color(0xFF00201C),
    primaryContainer: const Color(0xFF0F3B37),
    onPrimaryContainer: const Color(0xFFB2F5EA),
    secondary: const Color(0xFF60A5FA),
    secondaryContainer: const Color(0xFF1B2A44),
    onSecondaryContainer: const Color(0xFFD6E4FF),
    surface: kBg,
    onSurface: const Color(0xFFE6EBF2),
    onSurfaceVariant: kMuted,
    surfaceContainerLowest: kBg,
    surfaceContainerLow: kS1,
    surfaceContainer: kS1,
    surfaceContainerHigh: kS2,
    surfaceContainerHighest: kS3,
    outline: const Color(0xFF3A4660),
    outlineVariant: kLine,
    error: kDown,
  );
  final shape12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: cs,
    scaffoldBackgroundColor: kBg,
    appBarTheme: const AppBarTheme(
        backgroundColor: kBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: 0.2, color: Color(0xFFE6EBF2))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kS1,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kLine)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kLine)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kAccent))),
    chipTheme: ChipThemeData(
        backgroundColor: kS1,
        selectedColor: const Color(0xFF0F3B37),
        side: const BorderSide(color: kLine),
        shape: const StadiumBorder(),
        labelStyle: const TextStyle(fontSize: 12.5),
        checkmarkColor: kAccent),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape12, minimumSize: const Size(0, 44))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: shape12, side: const BorderSide(color: Color(0xFF3A4660)))),
    navigationBarTheme: NavigationBarThemeData(
        backgroundColor: kS1,
        surfaceTintColor: Colors.transparent,
        indicatorColor: const Color(0xFF0F3B37),
        height: 66,
        labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600))),
    dividerTheme: const DividerThemeData(color: kLine, space: 1, thickness: 1),
    bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: kS1,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22)))),
    snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating, backgroundColor: kS3, shape: shape12),
  );
}

/// Pengaturan tampilan halaman Analisis: bagian mana yang tampil, terbuka, dan urutannya.
class Ui {
  static final order = <String>['smc', 'reco', 'bfly', 'bband', 'rsidiv', 'teori', 'live'];
  static final on = <String, bool>{'smc': true, 'reco': true, 'bfly': true, 'bband': true, 'rsidiv': true, 'teori': true, 'live': true};
  static final open = <String, bool>{'smc': true, 'reco': true, 'bfly': false, 'bband': false, 'rsidiv': false, 'teori': false, 'live': false};
  static const names = {
    'smc': 'Smart Money (SMC)',
    'reco': 'Rekomendasi & zona',
    'bfly': 'Pola Butterfly (harmonic)',
    'bband': 'Setup Bollinger Band',
    'rsidiv': 'RSI divergence',
    'teori': 'Teori & sinyal',
    'live': 'Kontrol live & indikator melayang',
  };
  static const icons = {
    'smc': Icons.account_balance_outlined,
    'reco': Icons.flag_outlined,
    'bfly': Icons.flutter_dash,
    'bband': Icons.show_chart,
    'rsidiv': Icons.compare_arrows,
    'teori': Icons.fact_check_outlined,
    'live': Icons.bolt_outlined,
  };

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('ui_v1');
      if (s == null) return;
      final j = jsonDecode(s) as Map<String, dynamic>;
      final o = (j['order'] as List).cast<String>().where(names.containsKey).toList();
      for (final k in names.keys) {
        if (!o.contains(k)) o.add(k);
      }
      order
        ..clear()
        ..addAll(o);
      (j['on'] as Map).forEach((k, v) => on[k as String] = v as bool);
      (j['open'] as Map).forEach((k, v) => open[k as String] = v as bool);
    } catch (_) {}
  }

  static Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('ui_v1', jsonEncode({'order': order, 'on': on, 'open': open}));
    } catch (_) {}
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, this.color, {super.key, this.icon});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
            color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withOpacity(0.4))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
        ]),
      );
}

/// Kartu bagian yang bisa dilipat.
class SecCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool open;
  final VoidCallback onToggle;
  final Widget child;
  final Widget? badge;
  const SecCard({super.key, required this.title, required this.icon, required this.open, required this.onToggle, required this.child, this.badge});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: kS1, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(children: [
                Icon(icon, size: 18, color: kAccent),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5))),
                if (badge != null) ...[badge!, const SizedBox(width: 4)],
                AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 180), child: const Icon(Icons.expand_more, color: kMuted)),
              ]),
            ),
          ),
          if (open) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: child),
        ]),
      );
}
