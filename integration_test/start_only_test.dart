// SEMENTARA: apakah galat PlatformException (alarm manager) saat start juga terjadi pada aplikasi main tanpa Hybrid MTF.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saham_teori/analysis_page.dart';
import 'package:saham_teori/main.dart' as app;
import 'package:saham_teori/store.dart';
import 'package:saham_teori/ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('start aplikasi main (pembanding)', (t) async {
    try {
      await Settings.load();
    } catch (_) {}
    try {
      await Ui.load();
    } catch (_) {}
    runApp(const app.App());
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 250));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    // ignore: avoid_print
    print('STARTLOG AnalysisPage ada=${find.byType(AnalysisPage).evaluate().isNotEmpty}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
