// H3.3.5 fixture sintetis: batas toleransi boundary, batas tepat jendela eligibility, event tidak layak tetap tercatat, dan bukti
// (perturbasi) bahwa candle parsial tidak masuk ATR, displacement, FVG, struktur, dan SL pada event yang dinyatakan layak. TANPA jaringan.
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart' show atrAtIndex;
import 'research/gaps.dart';
import 'research/h3_events.dart';

Candle cd(int ms, double o, double h, double l, double c) => Candle(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), o, h, l, c, 100);

List<Candle> master(int n, {int seed = 7}) {
  final r = math.Random(seed);
  final base = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;
  final out = <Candle>[];
  var prev = 100.0;
  for (var i = 0; i < n; i++) {
    final target = 100 + 8 * math.sin(i / 23) + 4 * math.sin(i / 7 + 1) + (i % 17 == 0 ? 1.5 : 0);
    final o = prev;
    final cl = target + (r.nextDouble() - 0.5) * 0.8;
    final h = math.max(o, cl) + r.nextDouble() * 0.5, l = math.min(o, cl) - r.nextDouble() * 0.5;
    out.add(cd(base + i * 900000, o, h, l, cl));
    prev = cl;
  }
  return out;
}

class Pick {
  final List<Candle> a;
  final int t0;
  final String id;
  final int brk, touch;
  Pick(this.a, this.t0, this.id, this.brk, this.touch);
}

Pick? findPick() {
  for (var seed = 1; seed <= 40; seed++) {
    final m = master(2000, seed: seed);
    final t0 = m[1300].t.millisecondsSinceEpoch;
    for (final e in buildSample('XAUUSD', m, t0Ms: t0)) {
      if (e.touched && e.touchIdx >= e.brkIdx + 17 && e.touchIdx + 2 < m.length && e.brkIdx - 700 >= 0) return Pick(m, t0, e.id, e.brkIdx, e.touchIdx);
    }
  }
  return null;
}

String? reasonAt(Pick k, int p) {
  final inv = buildSample('XAUUSD', k.a, t0Ms: k.t0, partialMs: {k.a[p].t.millisecondsSinceEpoch});
  return inv.firstWhere((e) => e.id == k.id).partial;
}

void main() {
  final k = findPick();

  test('ada event uji (touch >= brk+17) pada seri sintetis', () {
    expect(k, isNotNull);
  });

  group('B1-B3 toleransi boundary 60 detik', () {
    const s = 1800000000;
    test('tepat 60 detik: BOUNDARY_COVERAGE_ACCEPTED (sebelum dan sesudah gap)', () {
      expect(classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 900 - 60).status, 'BOUNDARY_COVERAGE_ACCEPTED');
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 60).status, 'BOUNDARY_COVERAGE_ACCEPTED');
      expect(boundaryToleranceSec, 60);
    });
    test('61 detik: PARTIAL_BOUNDARY_CANDLE', () {
      expect(classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 900 - 61).status, 'PARTIAL_BOUNDARY_CANDLE');
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 61).status, 'PARTIAL_BOUNDARY_CANDLE');
    });
    test('tick tidak tersedia: BOUNDARY_UNVERIFIED (tidak dianggap diterima)', () {
      expect(classifyBoundary(bucketStart: s, side: 'before').status, 'BOUNDARY_UNVERIFIED');
      expect(classifyBoundary(bucketStart: s, side: 'after').status, 'BOUNDARY_UNVERIFIED');
    });
    test('jumlah tick bukan ukuran: satu tick tepat di awal bucket sesudah gap diterima; banyak tick tetapi terlambat ditolak', () {
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s).status, 'BOUNDARY_COVERAGE_ACCEPTED');
      expect(classifyBoundary(bucketStart: s, side: 'after', firstTick: s + 311).status, 'PARTIAL_BOUNDARY_CANDLE');
    });
    test('himpunan pemblokir = parsial + tak terverifikasi; diterima tidak memblokir', () {
      final fs = [
        classifyBoundary(bucketStart: s, side: 'before', lastTick: s + 100), // parsial
        classifyBoundary(bucketStart: s + 900, side: 'after'), // tak terverifikasi
        classifyBoundary(bucketStart: s + 1800, side: 'after', firstTick: s + 1800), // diterima
      ];
      expect(blockedEpochs(fs), {s, s + 900});
      expect(partialEpochs(fs), {s});
    });
  });

  group('B4-B8 batas tepat jendela eligibility', () {
    test('B4 break-599 tidak layak; break-600 layak', () {
      expect(reasonAt(k!, k.brk - 599), 'partial_smc_window');
      expect(reasonAt(k, k.brk - 600), isNull);
    });
    test('B5 break+1 tidak layak; break+2 layak', () {
      expect(reasonAt(k!, k.brk + 1), 'partial_smc_window');
      expect(reasonAt(k, k.brk + 2), isNull);
    });
    test('B6 touch-14 tidak layak (alasan touch); touch-15 layak', () {
      expect(reasonAt(k!, k.touch - 14), 'partial_touch_window');
      expect(reasonAt(k, k.touch - 15), isNull);
    });
    test('B7 touch+1 tidak layak (alasan touch); touch+2 layak', () {
      expect(reasonAt(k!, k.touch + 1), 'partial_touch_window');
      expect(reasonAt(k, k.touch + 2), isNull);
    });
    test('B8 candle parsial jauh di luar kedua jendela: layak', () {
      expect(reasonAt(k!, k.brk - 700), isNull);
    });
  });

  group('B9-B11 pencatatan, determinisme, dan bukti perturbasi', () {
    test('B9 event bersih tidak berubah klasifikasinya dan hasil deterministik', () {
      final m = k!.a;
      final b0 = buildSample('XAUUSD', m, t0Ms: k.t0);
      final b1 = buildSample('XAUUSD', m, t0Ms: k.t0, partialMs: {m[k.brk].t.millisecondsSinceEpoch});
      final b2 = buildSample('XAUUSD', m, t0Ms: k.t0, partialMs: {m[k.brk].t.millisecondsSinceEpoch});
      expect(b1.map((e) => '${e.id}:${e.partial}:${e.inPool}:${e.thin80}').toList(), b2.map((e) => '${e.id}:${e.partial}:${e.inPool}:${e.thin80}').toList());
      expect(b1.length, b0.length);
      for (var i = 0; i < b1.length; i++) {
        expect(b1[i].id, b0[i].id);
        if (b1[i].partial == null) {
          expect(b1[i].md.group, b0[i].md.group);
          expect(b1[i].inPool, b0[i].inPool);
        }
      }
    });
    test('B10 event tidak layak tetap tercatat dengan alasan eksplisit, tidak masuk pool/sampel, tampil di CSV inventaris', () {
      final m = k!.a;
      final inv = buildSample('XAUUSD', m, t0Ms: k.t0, partialMs: {m[k.brk].t.millisecondsSinceEpoch});
      final e = inv.firstWhere((x) => x.id == k.id);
      expect(e.partial, 'partial_smc_window');
      expect(e.inPool, isFalse);
      expect(e.thin80, isFalse);
      expect(inv.where((x) => x.partial != null), isNotEmpty);
      final csv = eventsCsv(m, inv);
      expect(csv.split('\n').firstWhere((l) => l.startsWith(k.id)), endsWith(',partial_smc_window'));
      expect(csv.split('\n').first, endsWith(',partial'));
    });
    test('B11 perturbasi: candle parsial yang diubah drastis tidak memengaruhi ATR, displacement, FVG, struktur, dan SL event yang layak', () {
      final m = k!.a;
      final base = {for (final e in buildSample('XAUUSD', m, t0Ms: k.t0)) e.id: e};
      expect(base, isNotEmpty);
      for (final p in [k.brk - 300, k.brk + 5, k.touch - 5, k.touch + 30, k.brk - 100]) {
        final mut = [...m];
        final c = mut[p];
        mut[p] = cd(c.t.millisecondsSinceEpoch, c.o, c.o + 500, c.o - 500, c.o + 300); // OHLC dirusak
        final inv = buildSample('XAUUSD', mut, t0Ms: k.t0, partialMs: {c.t.millisecondsSinceEpoch});
        var cleanChecked = 0;
        for (final e in inv.where((x) => x.partial == null)) {
          final b = base[e.id];
          expect(b, isNotNull, reason: 'event layak pada seri teracak harus ada pada seri asli: ${e.id} p=$p');
          expect([e.md.group, e.md.bodyAtr, e.md.bodyRatio, e.md.atrPrev, e.md.fvg], [b!.md.group, b.md.bodyAtr, b.md.bodyRatio, b.md.atrPrev, b.md.fvg]);
          expect([e.lo, e.hi, e.touchIdx, e.kind, e.bull], [b.lo, b.hi, b.touchIdx, b.kind, b.bull]);
          if (e.touched && e.touchIdx + 1 < m.length) {
            expect(atrAtIndex(mut, e.touchIdx), atrAtIndex(m, e.touchIdx)); // ATR untuk SL
            expect(mut[e.touchIdx + 1].o, m[e.touchIdx + 1].o); // open entri
          }
          cleanChecked++;
        }
        expect(cleanChecked, greaterThan(0));
        // setiap event yang inputnya memuat p ditandai tidak layak
        for (final e in inv) {
          final inSmc = p >= e.brkIdx - 599 && p <= e.brkIdx + 1;
          final inTouch = e.touched && p >= e.touchIdx - 14 && p <= e.touchIdx + 1;
          if (inSmc || inTouch) expect(e.partial, isNotNull, reason: '${e.id} p=$p');
        }
      }
    });
  });
}
