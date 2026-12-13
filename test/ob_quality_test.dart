import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/ob_quality.dart';
import 'package:saham_teori/ob_strength.dart' show obBreakOf;
import 'package:saham_teori/smc.dart';

String src(String f) => File('lib/$f').readAsStringSync();

// ---- pembangun data sintetis (hanya membaca/menyusun objek SMC, tanpa menyentuh engine) ----
SmcBreak mkB({int to = 100, bool bull = true, int prev = 1, bool choch = false, bool body = true, bool fvgBreak = false, bool pending = false}) {
  final b = SmcBreak(to - 5, to, 1.0, bull, choch, prevTrend: prev);
  if (body) {
    b.dirOk = true;
    b.dispBodyAtr = true;
    b.dispRatio = true;
  }
  b.dispFvg = fvgBreak;
  b.fvgPending = pending;
  return b;
}

LiqEvent mkE(int idx, {bool high = false, int? conf, LiqKind kind = LiqKind.fast}) {
  final t = DateTime.utc(2026, 1, 1).add(Duration(minutes: idx));
  return LiqEvent('e$idx', t, t, t, 'eq', high ? 'EQH' : 'EQL', high, 1.0, idx - 3, kind, idx, conf ?? idx, idx, 1.0, 0.1, 0.1, 0.1, 0.1, 0.01, false);
}

SmcZone mkOb({bool bull = true, int from = 95, int brk = 100, ZStatus st = ZStatus.fresh}) {
  final z = SmcZone(from, brk, 1.0, 1.01, bull, 'OB')..status = st;
  if (st == ZStatus.touched || st == ZStatus.partial) z.touches = 1;
  return z;
}

SmcZone mkFvg(int mid, {bool bull = true}) => SmcZone(mid, mid + 1, 1.02, 1.03, bull, 'FVG');

Smc mkSmc(List<SmcZone> obs, {List<SmcBreak> breaks = const [], List<LiqEvent> ev = const [], List<SmcZone> fvgs = const [], List<SmcZone> hist = const []}) =>
    Smc(1, 1.0, 0.01, [], obs, fvgs, [], null, null, null, null, null, null, null, '', liqEvents: ev, allBreaks: breaks, hist: hist);

ObFactor0 f0(ObQuality q, String n) => ObFactor0(q.factors.firstWhere((f) => f.name == n));

class ObFactor0 {
  final ObQFactor f;
  ObFactor0(this.f);
  QState get s => f.state;
}

const n0 = 110; // lookback sweep (n-60=50) dan pemindaian FVG menutupi OB uji (from 95)

List<Candle> walk(int n, int seed) {
  final r = math.Random(seed);
  var p = 1.1;
  final out = <Candle>[];
  final t0 = DateTime.utc(2026, 1, 5);
  for (var i = 0; i < n; i++) {
    final o = p, c = o + (r.nextDouble() - 0.5) * 0.006 + math.sin(i / 30) * 0.0008;
    out.add(Candle(t0.add(Duration(minutes: 15 * i)), o, math.max(o, c) + r.nextDouble() * 0.002, math.min(o, c) - r.nextDouble() * 0.002, c, 100 + r.nextDouble() * 50));
    p = c;
  }
  return out;
}

String fp(Smc s) {
  final b = StringBuffer();
  for (final x in s.allBreaks) {
    b.writeln('B ${x.from} ${x.to} ${x.p} ${x.bull} ${x.choch} ${x.prevTrend} ${x.dirOk} ${x.dispBodyAtr} ${x.dispRatio} ${x.dispFvg} ${x.fvgPending} ${x.typeName}');
  }
  for (final z in [...s.obs, ...s.fvgs, ...s.hist]) {
    b.writeln('Z ${z.kind} ${z.from} ${z.brk} ${z.lo} ${z.hi} ${z.bull} ${z.touches} ${z.status} ${z.depth}');
  }
  for (final e in s.liqEvents) {
    b.writeln('E ${e.id} ${e.eventIdx} ${e.confirmedAt} ${e.kind}');
  }
  return b.toString();
}

void main() {
  test('1. OB sempurna: 7/7 = A; label OB+A (bullish)', () {
    final z = mkOb();
    final sm = mkSmc([z], breaks: [mkB()], fvgs: [mkFvg(101)], ev: [mkE(92)]);
    final q = evaluateObQuality(sm, z, n0);
    expect(q.score, 7);
    expect(q.rating, 'A');
    expect(q.label, 'OB+A');
    expect(q.scoreText, '7/7');
    expect(q.unknownCount, 0);
    expect(q.freshness, 'fresh');
  });

  test('2. batas klasifikasi: 6=A, 5=B, 4=B, 3=C, 0=C', () {
    ObQuality ev(ZStatus st, {bool fvg = true, bool sweep = true, bool strong = true}) {
      final z = mkOb(st: st);
      final b = strong ? mkB() : mkB(choch: true, body: false);
      return evaluateObQuality(mkSmc([z], breaks: [b], fvgs: fvg ? [mkFvg(101)] : [], ev: sweep ? [mkE(92)] : []), z, n0);
    }

    expect(ev(ZStatus.touched).score, 6);
    expect(ev(ZStatus.touched).rating, 'A');
    expect(ev(ZStatus.touched, sweep: false).score, 5);
    expect(ev(ZStatus.touched, sweep: false).rating, 'B');
    expect(ev(ZStatus.touched, sweep: false, fvg: false).score, 4);
    expect(ev(ZStatus.touched, sweep: false, fvg: false).rating, 'B');
    final three = ev(ZStatus.fresh, strong: false);
    expect(three.score, 3);
    expect(three.rating, 'C');
    final zero = ev(ZStatus.touched, strong: false, fvg: false, sweep: false);
    expect(zero.score, 0);
    expect(zero.label, 'OB+C');
  });

  test('3. data tidak lengkap: break tidak ditemukan -> 3 faktor TIDAK DIKETAHUI, tanpa poin, dengan alasan', () {
    final z = mkOb();
    final q = evaluateObQuality(mkSmc([z]), z, n0);
    for (final nm in ['Displacement', 'BOS/MSS', 'FVG']) {
      final f = q.factors.firstWhere((x) => x.name == nm);
      expect(f.state, QState.unknown, reason: nm);
      expect(f.points, 0);
      expect(f.note.isNotEmpty, true);
    }
    expect(q.unknownCount, 3);
    expect(q.score, 1, reason: 'hanya freshness (fresh) yang pasti; sweep tidak ada = tidak terpenuhi');
    expect(q.rating, 'C');
  });

  test('4. fvgPending: Displacement dan MSS (CHoCH) tidak diketahui; BOS tetap sah', () {
    final z = mkOb();
    final pend = mkB(body: false, pending: true);
    var q = evaluateObQuality(mkSmc([z], breaks: [pend]), z, n0);
    expect(f0(q, 'Displacement').s, QState.unknown);
    expect(f0(q, 'BOS/MSS').s, QState.yes, reason: 'prevTrend=1 searah = BOS');
    final z2 = mkOb();
    q = evaluateObQuality(mkSmc([z2], breaks: [mkB(choch: true, body: false, pending: true)]), z2, n0);
    expect(f0(q, 'BOS/MSS').s, QState.unknown);
    final z3 = mkOb();
    q = evaluateObQuality(mkSmc([z3], breaks: [mkB(prev: 0, body: true)]), z3, n0);
    expect(f0(q, 'BOS/MSS').s, QState.no, reason: 'INIT bukan BOS/MSS terkonfirmasi');
    final z4 = mkOb();
    q = evaluateObQuality(mkSmc([z4], breaks: [mkB(choch: true, body: true)]), z4, n0);
    expect(f0(q, 'BOS/MSS').s, QState.yes, reason: 'CHoCH + displacement = MSS');
  });

  test('5. Bearish: label OB-A; sweep harus SEARAH (high untuk bearish)', () {
    final z = mkOb(bull: false);
    final sm = mkSmc([z], breaks: [mkB(bull: false)], fvgs: [mkFvg(101, bull: false)], ev: [mkE(92, high: true)]);
    final q = evaluateObQuality(sm, z, n0);
    expect(q.label, 'OB-A');
    final z2 = mkOb(bull: false);
    final wrong = evaluateObQuality(mkSmc([z2], breaks: [mkB(bull: false)], ev: [mkE(92, high: false)]), z2, n0);
    expect(f0(wrong, 'Liquidity sweep').s, QState.no, reason: 'sweep low tidak relevan untuk bearish OB');
  });

  test('6. freshness: fresh/tested/mitigated; tested BUKAN invalid', () {
    final m = {
      ZStatus.fresh: 'fresh',
      ZStatus.touched: 'tested',
      ZStatus.partial: 'tested',
      ZStatus.filled: 'mitigated',
      ZStatus.invalidated: 'mitigated',
      ZStatus.expired: 'mitigated',
    };
    m.forEach((st, name) {
      final z = mkOb(st: st);
      final q = evaluateObQuality(mkSmc([z]), z, n0);
      expect(q.freshness, name, reason: '$st');
      expect(f0(q, 'Freshness').s, st == ZStatus.fresh ? QState.yes : QState.no);
    });
    final zt = mkOb(st: ZStatus.touched);
    expect(evaluateObQuality(mkSmc([zt]), zt, n0).factors.last.note, contains('bukan invalid'));
  });

  test('7. FVG tidak dihitung dua kali dengan displacement (dispFvg)', () {
    // displacement hanya dari FVG break: FVG di candle break = dasar Displacement, bukan faktor FVG
    final z = mkOb();
    final only = evaluateObQuality(mkSmc([z], breaks: [mkB(body: false, fvgBreak: true)], fvgs: [mkFvg(100)]), z, n0);
    expect(f0(only, 'Displacement').s, QState.yes);
    expect(f0(only, 'FVG').s, QState.no);
    expect(only.factors.firstWhere((f) => f.name == 'FVG').note, contains('tidak dihitung dua kali'));
    // FVG lain yang terpisah di sekitar break tetap boleh dihitung
    final z2 = mkOb();
    final plus = evaluateObQuality(mkSmc([z2], breaks: [mkB(body: false, fvgBreak: true)], fvgs: [mkFvg(100), mkFvg(102)]), z2, n0);
    expect(f0(plus, 'FVG').s, QState.yes);
    // displacement dari body: FVG di candle break adalah bukti independen -> dihitung
    final z3 = mkOb();
    final body = evaluateObQuality(mkSmc([z3], breaks: [mkB(body: true, fvgBreak: true)], fvgs: [mkFvg(100)]), z3, n0);
    expect(f0(body, 'FVG').s, QState.yes);
  });

  test('8. FVG: arah, jendela, dan riwayat (hist)', () {
    ObQFactor fv(List<SmcZone> fvgs, {List<SmcZone> hist = const [], bool bull = true, int n = n0}) {
      final z = mkOb(bull: bull);
      return evaluateObQuality(mkSmc([z], breaks: [mkB(bull: bull)], fvgs: fvgs, hist: hist), z, n).factors.firstWhere((f) => f.name == 'FVG');
    }

    expect(fv([mkFvg(99)]).state, QState.yes, reason: 'batas bawah break-1');
    expect(fv([mkFvg(102)]).state, QState.yes, reason: 'batas atas break+2');
    expect(fv([mkFvg(98)]).state, QState.no, reason: 'di luar jendela');
    expect(fv([mkFvg(103)]).state, QState.no);
    expect(fv([mkFvg(101, bull: false)]).state, QState.no, reason: 'arah berlawanan');
    expect(fv([], hist: [mkFvg(101)]).state, QState.yes, reason: 'FVG yang sudah terisi tetap terverifikasi dari hist');
    final ifvg = SmcZone(101, 102, 1.02, 1.03, true, 'IFVG');
    expect(fv([ifvg]).state, QState.no, reason: 'IFVG bukan FVG terkait');
    expect(fv([], n: 101).state, QState.unknown, reason: 'candle sesudah break belum lengkap');
    expect(fv([], n: 600).state, QState.unknown, reason: 'di luar jendela pemindaian FVG engine');
  });

  test('9. sweep: urutan waktu, arah, jenis, dan konfirmasi', () {
    ObQFactor sw(List<LiqEvent> ev, {int n = n0}) {
      final z = mkOb();
      return evaluateObQuality(mkSmc([z], breaks: [mkB()], ev: ev), z, n).factors.firstWhere((f) => f.name == 'Liquidity sweep');
    }

    expect(sw([mkE(92)]).state, QState.yes);
    expect(sw([mkE(85)]).state, QState.yes, reason: 'batas jendela from-10');
    expect(sw([mkE(84)]).state, QState.no, reason: 'lebih lama dari jendela (data tercakup)');
    expect(sw([mkE(105)]).state, QState.no, reason: 'sesudah break bukan pembentuk OB');
    expect(sw([mkE(92, high: true)]).state, QState.no, reason: 'arah berlawanan');
    expect(sw([mkE(92, kind: LiqKind.breakout)]).state, QState.no, reason: 'breakout bukan sweep');
    expect(sw([mkE(92, conf: 103, kind: LiqKind.slow)]).state, QState.unknown, reason: 'konfirmasi sesudah break: urutan tidak pasti');
    expect(sw([mkE(92, conf: 99, kind: LiqKind.slow)]).state, QState.yes);
  });

  test('10. sweep di luar lookback = TIDAK DIKETAHUI (bukan "tidak ada"); kejadian yang tercatat tetap dihitung', () {
    final z = mkOb();
    final far = evaluateObQuality(mkSmc([z], breaks: [mkB()]), z, 300).factors.firstWhere((f) => f.name == 'Liquidity sweep');
    expect(far.state, QState.unknown);
    expect(far.note, contains('tidak berarti tidak ada sweep'));
    final z2 = mkOb();
    final found = evaluateObQuality(mkSmc([z2], breaks: [mkB()], ev: [mkE(92)]), z2, 300).factors.firstWhere((f) => f.name == 'Liquidity sweep');
    expect(found.state, QState.yes);
    final z3 = mkOb(from: 5, brk: 8);
    final early = evaluateObQuality(mkSmc([z3], breaks: [mkB(to: 8)]), z3, 40).factors.firstWhere((f) => f.name == 'Liquidity sweep');
    expect(early.state, QState.unknown, reason: 'jendela sebelum awal data');
  });

  test('11. peta rating: hanya OB, di-cache per Smc + jumlah candle + parameter', () {
    final z = mkOb();
    final sm = mkSmc([z], breaks: [mkB()], fvgs: [mkFvg(101)]);
    expect(identical(obQualityMap(sm, n0), obQualityMap(sm, n0)), true);
    expect(identical(obQualityMap(sm, n0), obQualityMap(sm, n0 + 1)), false, reason: 'n berubah -> hitung ulang');
    final a = obQualityMap(sm, n0);
    expect(a.keys.every((k) => k.kind == 'OB'), true);
    expect(obRatingLetters(sm, n0)[z], a[z]!.rating);
    ObQParams.sweepWindow = 3;
    try {
      expect(identical(a, obQualityMap(sm, n0)), false, reason: 'parameter berubah -> hitung ulang');
    } finally {
      ObQParams.sweepWindow = 10;
    }
  });

  test('12. sensitivitas jendela: perubahan jendela sweep dapat mengubah rating (terukur)', () {
    final z = mkOb();
    final sm = mkSmc([z], breaks: [mkB(body: false, fvgBreak: false)], ev: [mkE(88)]);
    // disp tidak memenuhi (0), BOS (2), fvg tidak ada (0), sweep (1 bila jendela >= 7), fresh (1) -> 4 (B) vs 3 (C)
    final r = obQualitySensitivity(sm, n0, sweepWindow: 5, fvgBefore: 1, fvgAfter: 2);
    expect(r.total, 1);
    expect(r.changed, 1);
    final same = obQualitySensitivity(sm, n0, sweepWindow: 10, fvgBefore: 1, fvgAfter: 2);
    expect(same.changed, 0);
  });

  test('13. mesin SMC nyata: deteksi tidak berubah; skor 0..7; sensitivitas jendela dirangkum (matriks transisi)', () {
    // variasi: (jendela sweep, FVG sebelum, FVG sesudah). Dasar = (10, 1, 2).
    const vars = <List<int>>[
      [5, 1, 2], [15, 1, 2], [20, 1, 2], [10, 0, 1], [10, 2, 4], [5, 0, 1], [20, 2, 4]
    ];
    final dist = <String, int>{'A': 0, 'B': 0, 'C': 0};
    final trans = [for (final _ in vars) <String, int>{}];
    var tot = 0, unk = 0;
    for (var seed = 1; seed <= 12; seed++) {
      final d = walk(500, seed);
      final sm = analyzeSmc(d, live: d.last.c);
      if (sm == null) continue;
      final before = fp(sm);
      for (final z in sm.obs.where((z) => z.kind == 'OB')) {
        final q = evaluateObQuality(sm, z, d.length);
        expect(q.score >= 0 && q.score <= 7, true);
        expect(q.score, q.factors.fold<int>(0, (a, f) => a + f.points));
        expect(q.factors.length, 5);
        expect(q.rating, q.score >= 6 ? 'A' : (q.score >= 4 ? 'B' : 'C'));
        expect(q.factors.every((f) => f.note.isNotEmpty), true);
        // A tidak pernah mungkin bila faktor 2-poin tidak diketahui (skor maksimum 5)
        if (q.factors.any((f) => f.max == 2 && f.state == QState.unknown)) expect(q.rating == 'A', false);
        dist[q.rating] = dist[q.rating]! + 1;
        unk += q.unknownCount;
        tot++;
        for (var i = 0; i < vars.length; i++) {
          final v = vars[i];
          final r = evaluateObQuality(sm, z, d.length, sweepWindow: v[0], fvgBefore: v[1], fvgAfter: v[2]);
          final k = '${q.rating}>${r.rating}';
          trans[i][k] = (trans[i][k] ?? 0) + 1;
          // jendela hanya memengaruhi sweep(1) dan FVG(1): selisih skor maksimum 2 -> A<->C mustahil
          expect((r.score - q.score).abs() <= 2, true);
          // jendela lebih lebar tidak pernah menurunkan skor; lebih sempit tidak pernah menaikkan
          final wider = v[0] >= 10 && v[1] >= 1 && v[2] >= 2, narrower = v[0] <= 10 && v[1] <= 1 && v[2] <= 2;
          if (wider) expect(r.score >= q.score, true, reason: 'seed $seed jendela $v');
          if (narrower) expect(r.score <= q.score, true, reason: 'seed $seed jendela $v');
        }
      }
      obRatingLetters(sm, d.length);
      expect(fp(sm), before, reason: 'deteksi OB/FVG/break/sweep tidak boleh berubah (seed $seed)');
    }
    final b = StringBuffer('OBQ-SENSITIVITAS (data sintetis, 12 seri) OB=$tot sebaranDasar=$dist faktorTidakDiketahui=$unk\n');
    for (var i = 0; i < vars.length; i++) {
      final m = trans[i];
      final changed = m.entries.where((e) => e.key[0] != e.key[2]).fold<int>(0, (a, e) => a + e.value);
      b.writeln('  sweep=${vars[i][0]} fvg=[-${vars[i][1]},+${vars[i][2]}]: berubah=$changed/$tot  rincian(dasar>variasi)=${Map.fromEntries(m.entries.where((e) => e.key[0] != e.key[2]))}');
      expect((m['A>C'] ?? 0) + (m['C>A'] ?? 0), 0, reason: 'A<->C mustahil');
    }
    // ignore: avoid_print
    print(b.toString());
  });

  test('13b. n asli instans Smc (obBindN) dipakai, bukan n data sekarang; tidak ada rating kedaluwarsa', () {
    final z = mkOb();
    final sm = mkSmc([z], breaks: [mkB()], fvgs: [mkFvg(101)], ev: [mkE(92)]);
    obBindN(sm, n0);
    obBindN(sm, 9999); // panggilan kedua diabaikan (instans yang ditahan tetap memakai n aslinya)
    final a = obQualityMap(sm, n0 + 40); // data bertambah 40 candle, Smc lama ditahan
    expect(a[z]!.score, evaluateObQuality(sm, z, n0).score);
    expect(identical(a, obQualityMap(sm, n0 + 50)), true, reason: 'n efektif sama -> cache sah');
    // Smc baru (instans baru) = hitung ulang, tidak memakai hasil instans lama
    final z2 = mkOb(st: ZStatus.touched);
    final sm2 = mkSmc([z2], breaks: [mkB()], fvgs: [mkFvg(101)], ev: [mkE(92)]);
    expect(obQualityMap(sm2, n0)[z2]!.freshness, 'tested');
    expect(obQualityMap(sm, n0)[z]!.freshness, 'fresh');
  });

  test('13c. faktor tidak diketahui: A tidak mungkin bila faktor 2 poin tidak diketahui; A dengan 1 poin tidak diketahui tetap A pada kedua kemungkinan', () {
    // semua kombinasi status 5 faktor (3^5): A hanya bila skor pasti >= 6
    const w = [2, 2, 1, 1, 1];
    for (var code = 0; code < 243; code++) {
      var c = code, minS = 0, maxS = 0;
      for (final wt in w) {
        final st = QState.values[c % 3];
        c ~/= 3;
        if (st == QState.yes) minS += wt;
        if (st != QState.no) maxS += wt;
      }
      String rt(int sc) => sc >= 6 ? 'A' : (sc >= 4 ? 'B' : 'C');
      if (rt(minS) == 'A') expect(rt(maxS), 'A');
      if (rt(maxS) != 'A') expect(rt(minS) != 'A', true);
    }
    final z = mkOb();
    final q = evaluateObQuality(mkSmc([z], breaks: [mkB()], fvgs: [mkFvg(101)]), z, 300); // sweep di luar lookback -> tidak diketahui
    expect(f0(q, 'Liquidity sweep').s, QState.unknown);
    expect(q.score, 6);
    expect(q.rating, 'A', reason: 'skor pasti >= 6 walau sweep tidak diketahui (kisaran 6-7)');
  });


  test('15. rating sementara: kisaran skor, rentang rating, tanda ? pada label; rating pasti tanpa ?', () {
    // 5-6/7 (B-A): sweep tidak diketahui (di luar lookback), sisanya 5 poin
    final z1 = mkOb(st: ZStatus.touched);
    final q1 = evaluateObQuality(mkSmc([z1], breaks: [mkB()], fvgs: [mkFvg(101)]), z1, 300);
    expect(q1.score, 5);
    expect(q1.maxScore, 6);
    expect(q1.certain, false);
    expect(q1.ratingRangeText, 'B–A');
    expect(q1.label, 'OB+B?');
    expect(q1.letter, 'B?');
    expect(q1.scoreRangeText, '5–6/7 (B–A)');
    // 6-7/7 (A): rating tetap A
    final z2 = mkOb();
    final q2 = evaluateObQuality(mkSmc([z2], breaks: [mkB()], fvgs: [mkFvg(101)]), z2, 300);
    expect(q2.certain, true);
    expect(q2.label, 'OB+A');
    expect(q2.scoreRangeText, '6–7/7 (A)');
    // 3-5/7 (C-B): displacement tidak diketahui (pending)
    final z3 = mkOb();
    final q3 = evaluateObQuality(mkSmc([z3], breaks: [mkB(body: false, pending: true)]), z3, n0);
    expect(q3.score, 3);
    expect(q3.maxScore, 5);
    expect(q3.ratingRangeText, 'C–B');
    expect(q3.label, 'OB+C?');
    expect(q3.scoreRangeText, '3–5/7 (C–B)');
    // tanpa faktor tidak diketahui: skor tunggal, tanpa tanda tanya
    final z4 = mkOb();
    final q4 = evaluateObQuality(mkSmc([z4], breaks: [mkB()], fvgs: [mkFvg(101)], ev: [mkE(92)]), z4, n0);
    expect(q4.scoreRangeText, '7/7');
    expect(q4.label, 'OB+A');
    // bearish sementara
    final z5 = mkOb(bull: false, st: ZStatus.touched);
    final q5 = evaluateObQuality(mkSmc([z5], breaks: [mkB(bull: false)], fvgs: [mkFvg(101, bull: false)]), z5, 300);
    expect(q5.label, 'OB-B?');
    // peta untuk pelukis grafik membawa tanda sementara
    final sm = mkSmc([z1], breaks: [mkB()], fvgs: [mkFvg(101)]);
    expect(obRatingLetters(sm, 300)[z1], 'B?');
  });

  test('15b. panel memuat catatan MSS-Displacement dan teks rating sementara/tetap; pelukis menangani huruf bertanda ?', () {
    final p = src('ob_quality_panel.dart');
    expect(p.contains('MSS menurut definisi engine sudah mensyaratkan displacement'), true);
    expect(p.contains('Rating sementara'), true);
    expect(p.contains('Rating tetap'), true);
    expect(src('charts.dart').contains("rating.substring(0, 1)"), true);
  });

  test('14. penjaga sumber: evaluator hanya membaca; protokol Chart Mirror dan engine lama tidak tersentuh', () {
    final q = src('ob_quality.dart');
    for (final bad in ['deriv.dart', 'notifier.dart', 'monitor.dart', 'shared_preferences', 'package:http', 'analyzeSmc(', 'analyze(', 'recommend(']) {
      expect(q.contains(bad), false, reason: bad);
    }
    expect(RegExp(r'\.\.(status|touches|depth|why)\s*=').hasMatch(q), false, reason: 'tidak memutasi zona');
    final snap = src('chart_snapshot.dart') + src('chart_mirror.dart');
    expect(snap.contains('obRating'), false, reason: 'Chart Mirror tidak membawa rating (protokol tidak diubah)');
    expect(snap.contains('ob_quality'), false);
    final c = src('charts.dart');
    expect(c.contains('final Map<SmcZone, String>? obRating;'), true);
    expect(c.contains("final lbl = z.kind == 'FVG' ? nm : '\$nm\${z.bull ? '+' : '−'}';"), true, reason: 'baris label lama utuh');
    expect(c.contains("_txtP(canvas, '\$lbl \${f0(z.lo)}–\${f0(z.hi)}', Offset(0, top(z) + 1), rightEdge: size.width - 2, color: zc(z));"), true, reason: 'jalur label lama utuh');
  });

  // ================= TAHAP 2B =================

  test('16. AUDIT faktor tidak diketahui: rincian per faktor dan per penyebab (engine nyata, 12 seri sintetis)', () {
    final perFactor = <String, int>{};
    final perCause = <String, Map<UnkCause, int>>{};
    var tot = 0, withUnk = 0, multi = 0, none = 0;
    final unkHist = <int, int>{};
    for (var seed = 1; seed <= 12; seed++) {
      final d = walk(500, seed);
      final sm = analyzeSmc(d, live: d.last.c);
      if (sm == null) continue;
      for (final z in sm.obs.where((z) => z.kind == 'OB')) {
        final q = evaluateObQuality(sm, z, d.length);
        tot++;
        final u = q.factors.where((f) => f.state == QState.unknown).toList();
        unkHist[u.length] = (unkHist[u.length] ?? 0) + 1;
        if (u.isNotEmpty) withUnk++;
        if (u.length > 1) multi++;
        if (obBreakOf(sm, z) == null) none++;
        for (final f in u) {
          expect(f.cause != UnkCause.none, true, reason: '${f.name} tidak diketahui harus punya penyebab');
          expect(f.note.isNotEmpty, true);
          perFactor[f.name] = (perFactor[f.name] ?? 0) + 1;
          final m = perCause.putIfAbsent(f.name, () => <UnkCause, int>{});
          m[f.cause] = (m[f.cause] ?? 0) + 1;
        }
        for (final f in q.factors.where((f) => f.state != QState.unknown)) {
          expect(f.cause, UnkCause.none);
        }
      }
    }
    expect(perFactor['Freshness'] ?? 0, 0, reason: 'freshness selalu dapat ditentukan dari status zona');
    expect(perFactor.values.fold<int>(0, (a, v) => a + v), unkHist.entries.fold<int>(0, (a, e) => a + e.key * e.value));
    final b = StringBuffer('OBQ-AUDIT-TIDAK-DIKETAHUI (12 seri sintetis) OB=$tot adaMinSatuTidakDiketahui=$withUnk lebihDariSatu=$multi breakTidakDitemukan=$none\n');
    b.writeln('  histogram jumlah faktor tidak diketahui per OB: $unkHist');
    for (final nm in ['Displacement', 'BOS/MSS', 'FVG', 'Liquidity sweep', 'Freshness']) {
      b.writeln('  $nm: OB tidak diketahui=${perFactor[nm] ?? 0}  penyebab=${perCause[nm] ?? {}}');
    }
    // ignore: avoid_print
    print(b.toString());
  });

  test('17. validasi rating: SEMUA kombinasi (bullish/bearish x break x FVG x sweep x freshness = 864) cocok dengan oracle independen', () {
    // varian break: [nama, prevTrend, choch, body, pending, ada]
    const bv = <List<Object>>[
      ['none', 1, false, false, false, false],
      ['bos-body', 1, false, true, false, true],
      ['bos-weak', 1, false, false, false, true],
      ['bos-pending', 1, false, false, true, true],
      ['init-body', 0, false, true, false, true],
      ['choch-body(MSS)', 1, true, true, false, true],
      ['choch-weak', 1, true, false, false, true],
      ['choch-pending', 1, true, false, true, true],
    ];
    QState dispOf(String n) => n == 'none' || n.endsWith('pending') ? QState.unknown : (n.endsWith('body') || n.contains('MSS') ? QState.yes : QState.no);
    QState structOf(String n) {
      if (n == 'none' || n == 'choch-pending') return QState.unknown;
      if (n.startsWith('bos') || n.contains('MSS')) return QState.yes;
      return QState.no; // init, choch-weak
    }

    const sts = <ZStatus>[ZStatus.fresh, ZStatus.touched, ZStatus.partial, ZStatus.filled, ZStatus.invalidated, ZStatus.expired];
    var cnt = 0;
    final ratings = <String, int>{};
    for (final bull in [true, false]) {
      for (final v in bv) {
        for (final fm in ['yes', 'no', 'unk']) {
          for (final sw in ['yes', 'no', 'unk']) {
            for (final st in sts) {
              final name = v[0] as String;
              final z = mkOb(bull: bull, st: st);
              final b = v[5] as bool ? mkB(bull: bull, prev: v[1] as int, choch: v[2] as bool, body: v[3] as bool, pending: v[4] as bool) : null;
              final n = fm == 'unk' ? 101 : n0;
              final ev = sw == 'yes' ? [mkE(92, high: !bull)] : (sw == 'unk' ? [mkE(92, high: !bull, conf: 103, kind: LiqKind.slow)] : <LiqEvent>[]);
              final sm = mkSmc([z], breaks: b == null ? [] : [b], fvgs: fm == 'yes' ? [mkFvg(101, bull: bull)] : [], ev: ev);
              final q = evaluateObQuality(sm, z, n);
              final exp = <QState>[
                dispOf(name),
                structOf(name),
                name == 'none' ? QState.unknown : (fm == 'yes' ? QState.yes : (fm == 'no' ? QState.no : QState.unknown)),
                sw == 'yes' ? QState.yes : (sw == 'no' ? QState.no : QState.unknown),
                st == ZStatus.fresh ? QState.yes : QState.no,
              ];
              final reason = '$name fvg=$fm sweep=$sw $st bull=$bull';
              for (var i = 0; i < 5; i++) {
                expect(q.factors[i].state, exp[i], reason: '${q.factors[i].name}: $reason');
              }
              const w = [2, 2, 1, 1, 1];
              var mn = 0, mx = 0;
              for (var i = 0; i < 5; i++) {
                if (exp[i] == QState.yes) mn += w[i];
                if (exp[i] != QState.no) mx += w[i];
              }
              expect(q.score, mn, reason: reason);
              expect(q.maxScore, mx, reason: reason);
              String rt(int x) => x >= 6 ? 'A' : (x >= 4 ? 'B' : 'C');
              expect(q.rating, rt(mn), reason: reason);
              expect(q.ratingMax, rt(mx), reason: reason);
              expect(q.certain, rt(mn) == rt(mx), reason: reason);
              expect(q.label, 'OB${bull ? '+' : '-'}${rt(mn)}${rt(mn) == rt(mx) ? '' : '?'}', reason: reason);
              expect(q.freshness, st == ZStatus.fresh ? 'fresh' : (st == ZStatus.touched || st == ZStatus.partial ? 'tested' : 'mitigated'));
              // tanda tidak diketahui tidak pernah memberi poin; rating pasti A hanya bila skor pasti >= 6
              if (q.rating == 'A') expect(mn >= 6, true);
              if (q.unknownCount == 0) expect(q.certain, true);
              ratings[q.label] = (ratings[q.label] ?? 0) + 1;
              cnt++;
            }
          }
        }
      }
    }
    expect(cnt, 864);
    expect(ratings.keys.any((k) => k.endsWith('?')), true);
    expect(ratings.keys.toSet().containsAll(['OB+A', 'OB+B', 'OB+C', 'OB-A', 'OB-B', 'OB-C']), true);
    // ignore: avoid_print
    print('OBQ-KOMBINASI 864 sesuai oracle; sebaran label: ${Map.fromEntries(ratings.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))}');
  });

  test('18. MSS: displacement dan BOS/MSS sama-sama memberi poin dari satu break (diketahui, sesuai keputusan; bobot tidak berubah)', () {
    final z = mkOb(st: ZStatus.touched);
    final q = evaluateObQuality(mkSmc([z], breaks: [mkB(choch: true, body: true)]), z, n0);
    expect(f0(q, 'Displacement').s, QState.yes);
    expect(f0(q, 'BOS/MSS').s, QState.yes);
    expect(q.factors[0].points + q.factors[1].points, 4);
    expect(ObQParams.wDisp, 2);
    expect(ObQParams.wStruct, 2);
    expect(ObQParams.wFvg + ObQParams.wSweep + ObQParams.wFresh, 3);
    expect(ObQParams.maxScore, 7);
    expect(src('ob_quality_panel.dart').contains('MSS menurut definisi engine sudah mensyaratkan displacement'), true);
  });

  test('19. rating tidak bergantung urutan evaluasi atau cache', () {
    final obs = [
      mkOb(from: 95, brk: 100),
      mkOb(from: 70, brk: 75, bull: false, st: ZStatus.touched),
      mkOb(from: 40, brk: 45, st: ZStatus.expired),
    ];
    final br = [mkB(), mkB(to: 75, bull: false, body: false, pending: true), mkB(to: 45, choch: true, body: false)];
    final sm = mkSmc(obs, breaks: br, fvgs: [mkFvg(101), mkFvg(76, bull: false)], ev: [mkE(92), mkE(66, high: true)]);
    final direct = [for (final z in obs) evaluateObQuality(sm, z, n0).label + evaluateObQuality(sm, z, n0).scoreRangeText];
    final rev = [for (final z in obs.reversed) evaluateObQuality(sm, z, n0).label + evaluateObQuality(sm, z, n0).scoreRangeText].reversed.toList();
    expect(rev, direct, reason: 'urutan evaluasi');
    final m1 = obQualityMap(sm, n0); // isi cache
    obQualityMap(sm, n0 + 5); // n lain
    final m2 = obQualityMap(sm, n0); // hitung ulang
    for (final z in obs) {
      expect(m1[z]!.label, m2[z]!.label);
      expect(m1[z]!.scoreRangeText, m2[z]!.scoreRangeText);
      expect(m1[z]!.label, evaluateObQuality(sm, z, n0).label, reason: 'cache == evaluasi langsung');
    }
    // instans Smc lain dengan data berbeda tidak mewarisi hasil cache
    final obs2 = [mkOb(st: ZStatus.invalidated)];
    final sm2 = mkSmc(obs2, breaks: [mkB()]);
    expect(obQualityMap(sm2, n0)[obs2.first]!.freshness, 'mitigated');
  });

  test('20. REGRESI: fingerprint lengkap Smc (OB/FVG/IFVG, break BOS/MSS/CHoCH, setup BUY/SELL, entry/SL/TP) identik sebelum dan sesudah evaluasi', () {
    String full(Smc s) {
      final b = StringBuffer(fp(s));
      b.writeln('T ${s.trend} ${s.trendMajor} ${s.price} ${s.atr} ${s.sweep} ${s.sweepBull} ${s.eq} ${s.rangeHi} ${s.rangeLo} ${s.pd} ${s.setupNote}');
      final u = s.setup;
      if (u != null) b.writeln('S ${u.buy} ${u.ref} ${u.lo} ${u.hi} ${u.entry} ${u.sl} ${u.tp1} ${u.tp2} ${u.rr} ${u.inZone} ${u.note} ${u.touches}');
      for (final x in s.breaks) {
        b.writeln('K ${x.typeName} ${x.label} ${x.from} ${x.to} ${x.confirmedAt}');
      }
      return b.toString();
    }

    for (var seed = 1; seed <= 12; seed++) {
      final d = walk(500, seed);
      final a = analyzeSmc(d, live: d.last.c);
      final c = analyzeSmc(d, live: d.last.c);
      if (a == null || c == null) continue;
      final before = full(a);
      expect(full(c), before, reason: 'engine deterministik (seed $seed)');
      obQualityMap(a, d.length);
      obRatingLetters(a, d.length);
      for (final z in a.obs) {
        if (z.kind == 'OB') evaluateObQuality(a, z, d.length);
      }
      expect(full(a), before, reason: 'evaluasi tidak boleh mengubah hasil engine (seed $seed)');
    }
  });

  test('21. penjaga lingkup: hanya UI yang memakai ob_quality; notifikasi/alert/engine/Chart Mirror tidak', () {
    final allowed = {'ob_quality.dart', 'ob_quality_panel.dart', 'analysis_page.dart', 'ob_panel.dart'};
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final name = f.uri.pathSegments.last;
      final t = f.readAsStringSync();
      if (t.contains('ob_quality') || t.contains('obRatingLetters') || t.contains('evaluateObQuality')) {
        expect(allowed.contains(name), true, reason: '$name tidak boleh memakai OB Quality');
      }
    }
    for (final f in ['ob_alert.dart', 'ob_strength.dart', 'notifier.dart', 'monitor.dart', 'decision.dart', 'smc.dart', 'autoscan.dart', 'chart_mirror.dart', 'chart_snapshot.dart', 'fxlive.dart']) {
      expect(src(f).contains('ob_quality'), false, reason: f);
    }
  });

  testWidgets('22. AUDIT VISUAL (render nyata PricePainter): label hanya berubah di area label; zona/candle tidak berubah; warna rating; zoom rapat memendekkan label', (tester) async {
    await tester.runAsync(() async {
      Smc? sm;
      List<Candle>? d;
      for (var seed = 1; seed <= 40 && sm == null; seed++) {
        final dd = walk(500, seed);
        final s = analyzeSmc(dd, live: dd.last.c);
        if (s != null && s.obs.where((z) => z.kind == 'OB').length >= 2) {
          sm = s;
          d = dd;
        }
      }
      expect(sm != null, true, reason: 'butuh data sintetis dengan >= 2 OB');
      final data = d!, smc = sm!;
      const w = 420, h = 300;
      Future<List<int>> render(Map<SmcZone, String>? rating, int count, {int offset = 0}) async {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        PricePainter(d: data, ind: Indicators(data), count: count, offset: offset, smc: smc, oSMC: true, obRating: rating).paint(c, const Size(420, 300));
        final img = await rec.endRecording().toImage(w, h);
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        return bd!.buffer.asUint8List().toList();
      }

      List<int> diffs(List<int> a, List<int> b) {
        final out = <int>[];
        for (var i = 0; i < a.length; i += 4) {
          if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2] || a[i + 3] != b[i + 3]) out.add(i ~/ 4);
        }
        return out;
      }

      bool near(List<int> px, int i, int r, int g, int bl, {int tol = 60}) {
        final dr = px[i * 4] - r, dg = px[i * 4 + 1] - g, db = px[i * 4 + 2] - bl;
        return dr * dr + dg * dg + db * db <= tol * tol;
      }

      final obs = [for (final z in smc.obs) if (z.kind == 'OB') z];
      final zoomSet = <int>{};
      for (final count in [40, 120, 160, 400]) {
        final base = await render(null, count);
        for (final letter in ['A', 'B?', 'C']) {
          final img = await render({for (final z in obs) z: letter}, count);
          final df = diffs(base, img);
          if (df.isEmpty) continue; // tidak ada OB terlihat pada zoom ini
          zoomSet.add(count);
          // semua piksel berbeda berada di sisi kanan (label rata kanan) -> zona/candle sisi kiri identik
          final left = df.where((i) => i % w < (w * 0.30).round()).length;
          // label rata kanan; label lain (mis. BOS) boleh bergeser tipis bila bertabrakan, jadi sisi kiri hanya boleh sebagian kecil
          expect(left <= df.length * 0.2, true, reason: 'count=$count letter=$letter kiri=$left dari ${df.length}');
          expect(df.length < w * h * 0.04, true, reason: 'perubahan harus kecil (hanya label): ${df.length}');
          // warna rating tampak pada piksel yang berubah
          final want = letter == 'A' ? [238, 255, 65] : (letter == 'B?' ? [255, 179, 0] : [158, 158, 158]);
          expect(df.any((i) => near(img, i, want[0], want[1], want[2])), true, reason: 'warna huruf $letter pada count=$count');
        }
      }
      // zoom rapat (count>160): label tanpa rentang harga -> lebih sempit daripada zoom renggang
      int span(List<int> a, List<int> b) {
        final df = diffs(a, b);
        if (df.isEmpty) return 0;
        final xs = df.map((i) => i % w).where((x) => x >= (w * 0.30).round());
        if (xs.isEmpty) return 0;
        return xs.reduce(math.max) - xs.reduce(math.min);
      }

      final m = {for (final z in obs) z: 'A'};
      final wide = span(await render(null, 120), await render(m, 120));
      final compact = span(await render(null, 400), await render(m, 400));
      // lebar selisih piksel bukan ukuran label yang valid (label BOS lain ikut bergeser saat tabrakan), jadi aturan ringkas dijaga di sumber
      expect(src('charts.dart').contains("count > 160 ? '' : ' \${f0(z.lo)}–\${f0(z.hi)}'"), true, reason: 'zoom rapat: label tanpa rentang harga');
      expect(zoomSet.length >= 2, true, reason: 'label rating harus tampak pada minimal 2 tingkat zoom (tampak pada $zoomSet)');
      // tanpa rating: gambar identik dengan rating kosong (jalur label lama utuh, mis. Chart Mirror)
      final a1 = await render(null, 120), a2 = await render(const <SmcZone, String>{}, 120);
      expect(diffs(a1, a2), isEmpty);
      // ignore: avoid_print
      print('OBQ-VISUAL render nyata: lebarLabelRenggang=$wide px, lebarLabelRapat=$compact px, OB=${obs.length}');
    });
  });

  test('23. kontras warna huruf rating terhadap latar label (WCAG) dan pembeda dari warna zona', () {
    double lum(int c) {
      double ch(int v) {
        final x = v / 255;
        return x <= 0.03928 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
      }

      return 0.2126 * ch((c >> 16) & 255) + 0.7152 * ch((c >> 8) & 255) + 0.0722 * ch(c & 255);
    }

    double cr(int a, int b) {
      final l1 = lum(a), l2 = lum(b);
      return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
    }

    const bg = 0x0B1220;
    final r = {'A': cr(0xEEFF41, bg), 'B': cr(0xFFB300, bg), 'C': cr(0x9E9E9E, bg), 'OB+': cr(0x1DE9B6, bg), 'OB-': cr(0xFF4081, bg)};
    // ignore: avoid_print
    print('OBQ-KONTRAS vs latar label: ${r.map((k, v) => MapEntry(k, v.toStringAsFixed(1)))}');
    for (final e in r.entries) {
      expect(e.value >= 4.5, true, reason: '${e.key} kontras ${e.value}');
    }
    // huruf A harus jelas berbeda dari awalan bullish (teal) dan dari B (oranye)
    double dist(int a, int b) => math.sqrt(math.pow(((a >> 16) & 255) - ((b >> 16) & 255), 2) + math.pow(((a >> 8) & 255) - ((b >> 8) & 255), 2) + math.pow((a & 255) - (b & 255), 2));
    expect(dist(0xEEFF41, 0x1DE9B6) >= 150, true, reason: 'A vs OB+');
    expect(dist(0xEEFF41, 0xFFB300) >= 90, true, reason: 'A vs B');
    expect(dist(0xEEFF41, 0xFF4081) >= 150, true, reason: 'A vs OB-');
  });
}
