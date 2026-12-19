import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/help_page.dart';

void main() {
  testWidgets('Bantuan: bagian baru tampil dan bisa dicari', (t) async {
    await t.pumpWidget(const MaterialApp(home: HelpPage()));
    expect(find.text('Bantuan & Panduan'), findsOneWidget);
    expect(find.text('11. Lapisan OBS (Confluence observasi)', skipOffstage: false), findsOneWidget);
    expect(find.text('15. Jenis-jenis notifikasi', skipOffstage: false), findsOneWidget);
    for (final q in ['OBS ENTRY SETUP', 'POTENTIAL FALSE BREAK', 'OB ENTRY CONFIRMED', 'Riwayat', 'S7']) {
      await t.enterText(find.byType(TextField), q);
      await t.pump();
      expect(find.text('Tidak ditemukan.'), findsNothing, reason: q);
    }
    await t.enterText(find.byType(TextField), 'zzzxyz');
    await t.pump();
    expect(find.text('Tidak ditemukan.'), findsOneWidget);
  });
}
