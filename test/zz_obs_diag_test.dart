// SEMENTARA (cabang validasi): diagnosis tes Observer "Freshness, OB Age" - salinan isi tes lama dengan jam disuntik per hari.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/observer_page.dart';
import 'observer_test.dart' show window;

void main() {
  for (final (name, now) in [
    ('Kamis 24 Des 12:00 UTC', DateTime.utc(2026, 12, 24, 12)),
    ('Jumat 25 Des 12:00 UTC', DateTime.utc(2026, 12, 25, 12)),
    ('Sabtu 26 Des 12:00 UTC', DateTime.utc(2026, 12, 26, 12)),
    ('Minggu 27 Des 12:00 UTC', DateTime.utc(2026, 12, 27, 12)),
    ('Senin 28 Des 12:00 UTC', DateTime.utc(2026, 12, 28, 12)),
  ]) {
    testWidgets('DIAG $name', (t) async {
      final c = ObsController(clock: () => now, fetch: (code, iv) async {
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await c.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(controller: c)));
      await t.pump();
      await t.scrollUntilVisible(find.textContaining('E. M5 Order Block Quality'), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.textContaining('E. M5 Order Block Quality'));
      await t.pumpAndSettle();
      var found = false;
      for (var i = 0; i < 60 && !found; i++) {
        found = find.text('OB Age').evaluate().isNotEmpty;
        if (!found) {
          await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
          await t.pump();
        }
      }
      // ignore: avoid_print
      print('DIAG_HASIL $name obs=${c.snap!.obs.length} OB_Age_ditemukan=$found');
    });
  }
}
