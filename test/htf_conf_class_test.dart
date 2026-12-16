// Klasifikasi konfluensi: "(berlawanan)" hanya bila arah zona (OB/FVG/IFVG) berbeda dari arah garis. Murni teks/tanda, tanpa ubah hitungan.
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/htf_confluence.dart';
import 'package:saham_teori/htf_trend.dart';

TrendLine ln(String tf, bool bull) => TrendLine(
    tf: tf, dir: bull ? TlDir.bull : TlDir.bear, i1: 0, i2: 10, t1: DateTime.utc(2026), t2: DateTime.utc(2026, 1, 2), p1: 100, p2: 101,
    slope: 0, confirmedAt: 13, atIndex: 20, touches: 3, postTouches: 0, wickPens: 0, closeBreak: false, displacement: false,
    retested: false, falseBreak: false, brokenAt: null, quality: 80, status: TlStatus.active);

void main() {
  test('H1 Bullish TL + Bearish OB = berlawanan; H4 Bearish TL + Bearish OB/IFVG = searah', () {
    final a = TlConfluence(ln('60m', true), 'OB', false, 1, 2, 0);
    expect(a.aligned, false);
    expect(a.text.endsWith('(berlawanan)'), true);
    final b = TlConfluence(ln('4h', false), 'OB', false, 1, 2, 0);
    expect(b.aligned, true);
    expect(b.text.contains('berlawanan'), false);
    final c = TlConfluence(ln('4h', false), 'IFVG', false, 1, 2, 0);
    expect(c.aligned, true);
    expect(c.text, contains('Bearish IFVG'));
    expect(c.text.contains('berlawanan'), false);
  });
  test('semua kombinasi arah untuk OB/FVG/IFVG; level (S/R, EQH, EQL, likuiditas) netral', () {
    for (final k in ['OB', 'FVG', 'IFVG']) {
      for (final lb in [true, false]) {
        for (final zb in [true, false]) {
          expect(TlConfluence(ln('60m', lb), k, zb, 1, 2, 0).aligned, lb == zb, reason: '$k $lb $zb');
        }
      }
    }
    for (final k in ['S/R', 'EQH', 'EQL', 'LIKUIDITAS']) {
      for (final lb in [true, false]) {
        final t = TlConfluence(ln('4h', lb), k, null, 5, 5, 0);
        expect(t.aligned, true);
        expect(t.text.contains('berlawanan'), false);
      }
    }
  });
}
