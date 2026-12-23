// Keterangan ATR di bawah "Bias HTF": hanya membaca nilai ATR yang sudah ada; tidak menyentuh mesin analisis.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/htf_insight.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/theories.dart' show priceDec;
import 'chart_mirror_test.dart' show walk;

void main() {
  test('atrNoteOf memakai ATR terakhir (Wilder) dan kelipatan 0,5/1/1,5', () {
    final keep = priceDec;
    addTearDown(() => priceDec = keep);
    priceDec = 2;
    final d = walk(300, 3);
    final ind = Indicators(d);
    final last = ind.atr.lastWhere((v) => !v.isNaN);
    final s = atrNoteOf(ind.atr, '15m')!;
    expect(s, contains('ATR(14) 15m'));
    expect(s, contains(last.toStringAsFixed(2)));
    expect(s, contains((last * 0.5).toStringAsFixed(2)));
    expect(s, contains((last * 1.5).toStringAsFixed(2)));
  });
  test('tanpa data ATR valid: tidak menampilkan apa pun', () {
    expect(atrNoteOf(null, '15m'), isNull);
    expect(atrNoteOf([double.nan, double.nan], '15m'), isNull);
    expect(atrNoteOf([0.0], '15m'), isNull);
  });
  testWidgets('HtfInfoStrip: baris ATR tepat di bawah Bias HTF; tanpa atrNote = seperti semula', (t) async {
    final strip = File('lib/htf_insight.dart').readAsStringSync();
    expect(strip.indexOf("ValueKey('htfBias')"), lessThan(strip.indexOf("ValueKey('htfAtr')")));
    expect(strip.indexOf("ValueKey('htfAtr')"), lessThan(strip.indexOf("ValueKey('htfEvents')")));
    expect(strip.contains('smc.atr') && strip.contains('atrNoteOf'), isTrue);
    expect(find.byType(Container), findsNothing);
  });
  test('mesin analisis tidak diubah: berkas mesin tidak mengimpor atrNoteOf', () {
    for (final f in ['smc.dart', 'decision.dart', 'autoscan.dart', 'notifier.dart', 'monitor.dart', 'confluence.dart', 'indicators.dart']) {
      expect(File('lib/$f').readAsStringSync().contains('atrNoteOf'), isFalse, reason: f);
    }
  });
}
