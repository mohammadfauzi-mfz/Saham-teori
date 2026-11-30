import 'package:flutter/material.dart';
import 'analysis_page.dart';
import 'fxlive.dart';
import 'info_page.dart';
import 'lists_pages.dart';
import 'monitor.dart';
import 'notifier.dart';
import 'portfolio_page.dart';
import 'store.dart';
import 'ui.dart';
import 'updater.dart';

/// Entry point jendela melayang (indikator forex di atas aplikasi lain).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(
      debugShowCheckedModeBanner: false, theme: appTheme(), home: const FxOverlay()));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bila ada error saat menggambar layar, tampilkan pesannya (bisa di-screenshot) alih-alih layar abu-abu/tertutup.
  ErrorWidget.builder = (d) => Material(
      color: const Color(0xFF1A0F12),
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Text('Error tampilan:\n${d.exceptionAsString()}\n\n${d.stack.toString().split('\n').take(8).join('\n')}',
              style: const TextStyle(fontSize: 11, color: Colors.redAccent))));
  try {
    await Settings.load();
  } catch (_) {}
  try {
    await Ui.load();
  } catch (_) {}
  try {
    await Notifier.init();
  } catch (_) {}
  runApp(const App());
  try {
    Monitor.init();
  } catch (_) {}
  try {
    Notifier.reschedule();
  } catch (_) {}
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Saham Teori',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int idx = 0;
  final ak = GlobalKey<AnalysisPageState>();
  final wk = GlobalKey<WatchlistPageState>();
  final pk = GlobalKey<PortfolioPageState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Updater.checkAndPrompt(context, silent: true);
    });
  }

  void open(String code) {
    setState(() => idx = 0);
    ak.currentState?.loadCode(code);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: idx, children: [
        AnalysisPage(key: ak),
        WatchlistPage(key: wk, onOpen: open),
        PortfolioPage(key: pk, onOpen: open),
        ScreenerPage(onOpen: open),
        const InfoPage(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: idx,
        onDestinationSelected: (i) {
          setState(() => idx = i);
          if (i == 1) wk.currentState?.refresh();
          if (i == 2) pk.currentState?.refresh();
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Analisis'),
          NavigationDestination(icon: Icon(Icons.star), label: 'Watchlist'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: 'Portofolio'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Screener'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Teori'),
        ],
      ),
    );
  }
}
