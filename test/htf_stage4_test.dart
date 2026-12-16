// Uji Tahap 4: bias per TF, tahapan breakout/retest/false break, konfluensi, tertahan, pergantian instrumen/TF. Informasi visual saja.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/htf_bias.dart';
import 'package:saham_teori/htf_confluence.dart';
import 'package:saham_teori/htf_feed.dart';
import 'package:saham_teori/htf_insight.dart';
import 'package:saham_teori/htf_trend.dart';
import 'package:saham_teori/htf_trend_paint.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/smc.dart';
import 'chart_mirror_test.dart' show walk, snapOf;

final t0 = DateTime.utc(2026, 1, 5);
const stepMin = 60;

List<Candle> zig(int n, {double drift = 0.2, double amp = 3, int period = 20, int seed = 1}) {
  final r = math.Random(seed);
  final out = <Candle>[];
  var prev = 100.0;
  for (var i = 0; i < n; i++) {
    final c = 100 + drift * i + amp * math.sin(2 * math.pi * i / period) + (r.nextDouble() - 0.5) * 0.1;
    final o = i == 0 ? c : prev;
    out.add(Candle(t0.add(Duration(minutes: stepMin * i)), o, math.max(o, c) + 0.4, math.min(o, c) - 0.4, c, 1000));
    prev = c;
  }
  return out;
}

Candle nxt(Candle prev, double o, double h, double l, double c) => Candle(prev.t.add(const Duration(minutes: stepMin)), o, h, l, c, 1000);

TrendLine mkLine(String tf, bool bull, {TlStatus st = TlStatus.active, int q = 80, double p = 100, DateTime? at, double slope = 0}) {
  final a = at ?? t0;
  return TrendLine(
      tf: tf,
      dir: bull ? TlDir.bull : TlDir.bear,
      i1: 10,
      i2: 30,
      t1: a,
      t2: a.add(const Duration(hours: 20)),
      p1: p,
      p2: p + (bull ? 1 : -1),
      slope: slope,
      confirmedAt: 33,
      atIndex: 200,
      touches: 3,
      postTouches: 0,
      wickPens: 0,
      closeBreak: st == TlStatus.broken,
      displacement: false,
      retested: false,
      falseBreak: false,
      brokenAt: null,
      quality: q,
      status: st);
}

TlEvent evOf(TrendLine l, List<TlStage> s, {bool broken = true}) => TlEvent(l, [for (var i = 0; i < s.length; i++) TlStageAt(s[i], 50 + i, t0)], broken);

TfBias bias(int? structure, List<({TrendLine line, TlEvent? ev})> lines, {int n = 200, bool stale = false}) =>
    computeTfBias(tf: '4h', structure: structure, candleCount: n, stale: stale, lines: lines);

void main() {
  final base = zig(300);
  final L0 = buildTrendLines(base, '60m').firstWhere((l) => l.bull);
  double v(int k) => L0.priceAt(base.last.t.add(Duration(minutes: stepMin * k)));
  List<Candle> ext(List<Candle> add) => [...base, ...add];
  TlEvent? ev(List<Candle> c) => analyzeLineEvents(L0, c);
  List<TlStage> stg(TlEvent? e) => [for (final s in e?.stages ?? <TlStageAt>[]) s.stage];
  Candle brk(double o) => nxt(base.last, o, v(1) + 0.5, v(1) - 2.7, v(1) - 2.5); // breakout displacement

  group('tahapan breakout (garis nyata dari mesin, candle buatan)', () {
    test('1. data dasar tanpa breakout: tidak ada close breakout/retest/false break (wick lama boleh ada)', () {
      final e = ev(base);
      expect(e == null || (!e.brokenNow && !e.falseBreak && stg(e).every((x) => x == TlStage.wick)), true);
    });

    test('2. WICK PENETRATION: wick menembus, close bertahan = bukan breakout', () {
      final e = ev(ext([nxt(base.last, v(1) + 1.0, v(1) + 1.2, v(1) - 1.5, v(1) + 0.8)]))!;
      expect(stg(e), [TlStage.wick]);
      expect(e.brokenNow, false);
      expect(e.confirmedBreak, false);
      expect(e.last!.idx, base.length);
    });

    test('3. CLOSE BREAKOUT tanpa displacement', () {
      final e = ev(ext([nxt(base.last, v(1) - 0.4, v(1) - 0.3, v(1) - 1.2, v(1) - 1.0)]))!;
      expect(stg(e), [TlStage.close]);
      expect(e.confirmedBreak, true);
    });

    test('4. BREAKOUT dengan DISPLACEMENT (kriteria ATR)', () {
      final e = ev(ext([brk(v(1) + 0.5)]))!;
      expect(stg(e), [TlStage.close, TlStage.displacement]);
      expect(e.last!.idx, base.length);
    });

    test('5. POTENTIAL FALSE BREAK: close menembus lalu close kembali dalam 3 candle (observasional)', () {
      final x1 = nxt(base.last, v(1) - 0.4, v(1) - 0.3, v(1) - 1.2, v(1) - 1.0);
      final x2 = nxt(x1, v(1) - 1.0, v(2) + 1.0, v(1) - 1.1, v(2) + 0.8);
      final e = ev(ext([x1, x2]))!;
      expect(stg(e), [TlStage.falseBreak]);
      expect(e.brokenNow, false);
      expect(e.confirmedBreak, false);
      expect(e.last!.idx, base.length, reason: 'ditandai pada candle breakout');
      expect(e.text.contains('POTENTIAL FALSE BREAK'), true);
      expect(e.text.toLowerCase().contains('sweep'), false, reason: 'tidak mengklaim liquidity sweep');
    });

    test('6. RETEST BERTAHAN: harga kembali menguji garis dari seberang lalu ditolak', () {
      final x1 = brk(v(1) + 0.5);
      final x2 = nxt(x1, x1.c, v(2) + 0.05, x1.c - 0.2, v(2) - 0.8);
      final e = ev(ext([x1, x2]))!;
      expect(stg(e), [TlStage.close, TlStage.displacement, TlStage.retestHeld]);
      expect(e.confirmedBreak, true);
    });

    test('7. RETEST GAGAL: setelah jendela false break, close kembali melewati garis ke sisi semula', () {
      final x1 = brk(v(1) + 0.5);
      final xs = <Candle>[x1];
      for (var k = 2; k <= 4; k++) {
        xs.add(nxt(xs.last, xs.last.c, xs.last.c + 0.3, xs.last.c - 0.4, v(k) - 2.6));
      }
      xs.add(nxt(xs.last, xs.last.c, v(5) + 1.6, xs.last.c - 0.2, v(5) + 1.3));
      final e = ev(ext(xs))!;
      expect(stg(e), [TlStage.close, TlStage.displacement, TlStage.retestFailed]);
      expect(e.confirmedBreak, false, reason: 'breakout dibantah oleh retest gagal');
    });

    test('8. RETEST BERLANGSUNG: menyentuh zona garis dan belum terselesaikan', () {
      final x1 = brk(v(1) + 0.5);
      final xs = <Candle>[x1];
      for (var k = 2; k <= 4; k++) {
        xs.add(nxt(xs.last, xs.last.c, xs.last.c + 0.3, xs.last.c - 0.4, v(k) - 2.6));
      }
      xs.add(nxt(xs.last, xs.last.c, v(5) + 0.3, xs.last.c - 0.2, v(5) + 0.03));
      final e = ev(ext(xs))!;
      expect(stg(e), [TlStage.close, TlStage.displacement, TlStage.retestOn]);
    });

    test('9. tanpa jarak menjauh, candle setelah breakout BUKAN retest (tidak sensitif terhadap selisih kecil)', () {
      final x1 = nxt(base.last, v(1) - 0.2, v(1) - 0.1, v(1) - 0.45, v(1) - 0.4); // breakout tipis
      final x2 = nxt(x1, x1.c, v(2) + 0.05, x1.c - 0.1, v(2) - 0.3);
      final e = ev(ext([x1, x2]))!;
      expect(stg(e), [TlStage.close], reason: 'belum menjauh >= 0,5 ATR: bukan retest');
    });

    test('10. tidak ada look-ahead & tidak repaint: tahapan candle ke-T tidak berubah oleh candle sesudahnya', () {
      final x1 = brk(v(1) + 0.5);
      final tail = <Candle>[x1];
      for (var k = 2; k <= 9; k++) {
        tail.add(nxt(tail.last, tail.last.c, tail.last.c + 0.3, tail.last.c - 0.5, v(k) - 3.0));
      }
      final full = ext(tail);
      for (var T = base.length; T < full.length; T++) {
        final e = analyzeLineEvents(L0, full.sublist(0, T + 1))!;
        expect(e.stages.first.idx, base.length, reason: 'indeks breakout tetap sejak terbentuk (T=$T)');
        for (final s in e.stages) {
          expect(s.idx, lessThanOrEqualTo(T));
          expect(s.t, full[s.idx].t);
        }
        // mengubah candle SESUDAH T tidak memengaruhi hasil di T
        final junk = [...full.sublist(0, T + 1), ...[for (var i = T + 1; i < full.length; i++) nxt(full[i - 1], 900, 999, 1, 5)]];
        expect(analyzeLineEvents(L0, junk.sublist(0, T + 1))!.stages.map((s) => '${s.stage}${s.idx}').toList(), e.stages.map((s) => '${s.stage}${s.idx}').toList());
      }
    });

    test('11. invarian pada random walk: indeks tahapan <= T, waktu cocok, tidak ada tahap ganda yang kontradiktif', () {
      final r = math.Random(5);
      for (var seed = 1; seed <= 5; seed++) {
        final c = walkH(420, seed, r);
        for (var T = 150; T < 420; T += 29) {
          final p = c.sublist(0, T + 1);
          for (final l in buildTrendLines(c, '4h', upTo: T)) {
            final e = analyzeLineEvents(l, p);
            if (e == null) continue;
            for (final s in e.stages) {
              expect(s.idx, lessThanOrEqualTo(T));
              expect(s.t, c[s.idx].t);
            }
            expect(e.has(TlStage.falseBreak) && e.brokenNow, false);
            expect(e.has(TlStage.retestHeld) && e.has(TlStage.retestFailed), false);
            if (e.has(TlStage.retestOn) || e.has(TlStage.retestHeld) || e.has(TlStage.retestFailed) || e.has(TlStage.displacement)) expect(e.has(TlStage.close), true);
          }
        }
      }
    });
  });

  group('bias per TF', () {
    final bl = mkLine('4h', true), br = mkLine('4h', false);
    test('12. BULLISH/BEARISH dari struktur + garis; NEUTRAL bila belum cukup bukti', () {
      expect(bias(1, [(line: bl, ev: null)]).state, BiasState.bullish);
      expect(bias(-1, [(line: br, ev: null)]).state, BiasState.bearish);
      expect(bias(0, [(line: bl, ev: null)]).state, BiasState.neutral, reason: 'garis saja tidak cukup');
      expect(bias(1, [(line: br, ev: null)]).state, BiasState.neutral, reason: 'struktur dan garis berlawanan');
      expect(bias(0, []).state, BiasState.neutral);
      expect(bias(1, []).state, BiasState.bullish);
    });

    test('13. kemiringan garis tidak dipakai', () {
      final a = mkLine('4h', true, slope: 1e-9), b = mkLine('4h', true, slope: 5e-5);
      expect(bias(0, [(line: a, ev: null)]).score, bias(0, [(line: b, ev: null)]).score);
      expect(bias(1, [(line: a, ev: null)]).state, bias(1, [(line: b, ev: null)]).state);
    });

    test('14. breakout terkonfirmasi mengubah bias; false break dan retest gagal tidak', () {
      final brkB = evOf(bl, [TlStage.close, TlStage.displacement]);
      expect(bias(0, [(line: bl, ev: brkB)]).state, BiasState.bearish);
      expect(bias(1, [(line: bl, ev: brkB)]).state, BiasState.neutral, reason: 'struktur masih bullish: hanya melemah');
      final brkS = evOf(br, [TlStage.close]);
      expect(bias(0, [(line: br, ev: brkS)]).state, BiasState.bullish);
      expect(bias(0, [(line: bl, ev: evOf(bl, [TlStage.falseBreak], broken: false))]).state, BiasState.neutral);
      expect(bias(1, [(line: bl, ev: evOf(bl, [TlStage.falseBreak], broken: false))]).state, BiasState.bullish);
      expect(bias(0, [(line: bl, ev: evOf(bl, [TlStage.close, TlStage.retestFailed]))]).score, 0);
      expect(bias(0, [(line: mkLine('4h', true, st: TlStatus.weak), ev: null)]).score, 0, reason: 'garis lemah tidak bersuara');
    });

    test('15. data kurang = UNKNOWN; gagal fetch dengan data lama = DATA TERTAHAN', () {
      expect(bias(1, [(line: bl, ev: null)], n: 40).state, BiasState.unknown);
      expect(bias(null, []).state, BiasState.unknown);
      expect(bias(null, [(line: bl, ev: null)]).state, BiasState.neutral, reason: 'tanpa struktur, garis aktif saja tidak memaksa bullish');
      expect(bias(1, [(line: bl, ev: null)], stale: true).state, BiasState.held);
      expect(bias(1, [(line: bl, ev: null)], stale: true).stateName, 'DATA TERTAHAN');
      expect(bias(null, [], n: 0, stale: true).state, BiasState.unknown);
      expect(bias(1, []).stateName, 'BULLISH');
    });
  });

  group('konfluensi (informasi saja)', () {
    Smc? smc;
    for (var seed = 1; seed <= 12 && smc == null; seed++) {
      final s = snapOf(walk(400, seed)).extras.smc;
      if (s != null && (s.obs.isNotEmpty || s.fvgs.isNotEmpty)) smc = s;
    }
    final refT = DateTime.utc(2026, 2, 1);
    TrendLine flat(String tf, bool bull, double p) => mkLine(tf, bull, p: p, at: refT.subtract(const Duration(days: 3)));

    test('16. garis di dalam/dekat zona OB/FVG/IFVG yang masih berlaku dilaporkan; jauh dari zona tidak', () {
      expect(smc, isNotNull);
      final s = smc!;
      final tol = s.atr * kConfTolAtr;
      expect(tol, greaterThan(0));
      var tested = 0;
      for (final z in [...s.obs, ...s.fvgs]) {
        if (z.status == ZStatus.invalidated || z.status == ZStatus.filled || z.status == ZStatus.expired) continue;
        final mid = (z.lo + z.hi) / 2;
        final got = computeConfluence(lines: [flat('4h', z.bull, mid)], smc: s, refT: refT, max: 50).where((e) => e.kind == z.kind && e.lo == z.lo && e.hi == z.hi);
        expect(got, isNotEmpty, reason: '${z.kind} $mid');
        expect(got.first.dist, 0);
        expect(got.first.aligned, true);
        expect(got.first.text.startsWith('H4 ${z.bull ? 'Bullish' : 'Bearish'} Trend'.replaceAll('Trend', 'TL')), true);
        final far = computeConfluence(lines: [flat('4h', z.bull, z.hi + 50 * tol)], smc: s, refT: refT, max: 50).where((e) => e.kind == z.kind && e.lo == z.lo && e.hi == z.hi);
        expect(far, isEmpty);
        final edge = computeConfluence(lines: [flat('4h', z.bull, z.hi + 0.9 * tol)], smc: s, refT: refT, max: 50).where((e) => e.kind == z.kind && e.lo == z.lo && e.hi == z.hi);
        expect(edge, isNotEmpty, reason: 'dalam toleransi 1 ATR');
        final opp = computeConfluence(lines: [flat('1h', !z.bull, mid)], smc: s, refT: refT, max: 50).where((e) => e.kind == z.kind && e.lo == z.lo);
        expect(opp.first.aligned, false);
        expect(opp.first.text.endsWith('(berlawanan)'), true);
        tested++;
      }
      expect(tested, greaterThan(0));
    });

    test('17. S/R, EQH/EQL dan area likuiditas yang tersedia dibaca saja', () {
      final s = smc!;
      final tol = s.atr * kConfTolAtr;
      final p = (s.price) + 3 * tol;
      expect(computeConfluence(lines: [flat('60m', true, p + 0.5 * tol)], smc: s, sr: [p], refT: refT, max: 50).where((e) => e.kind == 'S/R'), isNotEmpty);
      expect(computeConfluence(lines: [flat('60m', true, p + 5 * tol)], smc: s, sr: [p], refT: refT, max: 50).where((e) => e.kind == 'S/R'), isEmpty);
      var n = 0;
      for (final e in s.eqLevels.where((e) => e.breachIdx == null)) {
        final got = computeConfluence(lines: [flat('4h', true, e.level)], smc: s, refT: refT, max: 50).where((c) => c.kind == (e.high ? 'EQH' : 'EQL') && c.lo == e.level);
        expect(got, isNotEmpty);
        n++;
      }
      for (final l in s.lvls.where((l) => !l.swept)) {
        final got = computeConfluence(lines: [flat('4h', false, l.p)], smc: s, refT: refT, max: 50).where((c) => c.kind == 'LIKUIDITAS' && c.lo == l.p);
        expect(got, isNotEmpty);
        n++;
      }
      expect(n, greaterThanOrEqualTo(0));
    });

    test('18. tanpa SMC / ATR nol: kosong; hasil dibatasi dan terurut dari yang terdekat; tidak mengubah data SMC', () {
      final s = smc!;
      expect(computeConfluence(lines: [flat('4h', true, 100)], smc: null, refT: refT), isEmpty);
      final before = [s.obs.length, s.fvgs.length, s.eqLevels.length, s.lvls.length, s.setup?.entry, s.trend, s.price];
      final r = computeConfluence(lines: [flat('4h', true, s.price), flat('4h', false, s.price)], smc: s, sr: [s.price], refT: refT, max: 3);
      expect(r.length, lessThanOrEqualTo(3));
      for (var i = 1; i < r.length; i++) {
        expect(r[i].dist, greaterThanOrEqualTo(r[i - 1].dist));
      }
      expect([s.obs.length, s.fvgs.length, s.eqLevels.length, s.lvls.length, s.setup?.entry, s.trend, s.price], before, reason: 'SMC hanya dibaca');
    });

    test('19. catatan sweep hanya info tambahan dari liqEvents yang sudah ada (tidak menyatakan sweep sendiri)', () {
      final s = smc!;
      final l = flat('4h', true, s.price);
      final e = TlEvent(l, [TlStageAt(TlStage.falseBreak, 5, refT)], false);
      expect(sweepNote([], e, 1.0), isNull);
      final closeOnly = TlEvent(l, [TlStageAt(TlStage.close, 5, refT)], true);
      expect(sweepNote(s.liqEvents, closeOnly, s.atr), isNull, reason: 'hanya untuk potential false break');
    });
  });

  group('feed, tertahan, pergantian instrumen/TF', () {
    List<Candle> h(int n, DateTime end, Duration st, {int seed = 4}) {
      final r = math.Random(seed);
      final out = <Candle>[];
      final start = end.subtract(st * n);
      for (var i = 0; i < n; i++) {
        final c = 100 + 0.2 * i + 3 * math.sin(2 * math.pi * i / 20) + (r.nextDouble() - 0.5) * 0.1;
        final o = i == 0 ? c : out.last.c;
        out.add(Candle(start.add(st * i), o, math.max(o, c) + 0.4, math.min(o, c) - 0.4, c, 1));
      }
      return out;
    }

    final N = DateTime.utc(2026, 6, 1);
    Duration dur(String tf) => tf == '4h' ? const Duration(hours: 4) : (tf == '60m' ? const Duration(hours: 1) : const Duration(minutes: 15));

    test('20. struktur diambil dari fungsi yang sudah ada hanya saat data HTF berubah; gagal = nilai terakhir dipertahankan', () async {
      var clock = N;
      var sCalls = 0;
      var failStruct = false;
      var failData = false;
      final feed = HtfFeed((c, tf) async {
        if (failData) throw Exception('x');
        return h(200, clock, dur(tf));
      }, now: () => clock, structFetch: (c, tf) async {
        sCalls++;
        if (failStruct) return null;
        return tf == '4h' ? 1 : -1;
      });
      expect(feed.structure('4h'), isNull);
      await feed.sync('X', ['4h', '60m']);
      expect(sCalls, 2);
      expect(feed.structure('4h'), 1);
      expect(feed.structure('60m'), -1);
      final v1 = feed.version;
      clock = clock.add(const Duration(minutes: 20));
      await feed.sync('X', ['4h', '60m']); // belum ada candle HTF baru: tanpa fetch, tanpa struktur
      expect(sCalls, 2);
      expect(feed.version, v1);
      clock = clock.add(const Duration(hours: 9));
      failStruct = true;
      await feed.sync('X', ['4h']);
      expect(feed.structure('4h'), 1, reason: 'gagal ambil struktur: pertahankan');
      failData = true;
      clock = clock.add(const Duration(hours: 9));
      await feed.sync('X', ['4h']);
      expect(feed.stale('4h'), true);
      expect(feed.version, greaterThan(v1));
    });

    test('21. insight: UNKNOWN sebelum data; sesudah data ada bias per TF; gagal = DATA TERTAHAN; ganti instrumen = reset', () async {
      var clock = N;
      var fail = false;
      final feed = HtfFeed((c, tf) async {
        if (fail) throw Exception('x');
        return h(220, clock, dur(tf));
      }, now: () => clock, structFetch: (c, tf) async => 1);
      var ins = buildInsight(feed, ['4h', '60m'], const []);
      expect(ins.bias.map((b) => b.stateName), ['UNKNOWN', 'UNKNOWN']);
      expect(ins.events, isEmpty);
      await feed.sync('X', ['4h', '60m']);
      final shown = feed.display(['4h', '60m']);
      ins = buildInsight(feed, ['4h', '60m'], shown);
      expect(ins.bias.map((b) => b.tf), ['4h', '60m']);
      expect(ins.bias.every((b) => b.state == BiasState.bullish || b.state == BiasState.neutral), true);
      expect(ins.bias.first.state, BiasState.bullish, reason: 'struktur +1 dan garis bullish aktif');
      fail = true;
      clock = clock.add(const Duration(hours: 9));
      await feed.sync('X', ['4h', '60m']);
      ins = buildInsight(feed, ['4h', '60m'], feed.display(['4h', '60m']));
      expect(ins.bias.map((b) => b.stateName), ['DATA TERTAHAN', 'DATA TERTAHAN']);
      fail = false;
      clock = clock.add(const Duration(minutes: 2));
      await feed.sync('Y', ['4h']); // ganti instrumen
      expect(feed.code, 'Y');
      expect(feed.structure('60m'), isNull);
      ins = buildInsight(feed, ['4h', '60m'], feed.display(['4h', '60m']));
      expect(ins.bias[1].stateName, 'UNKNOWN', reason: 'data 60m instrumen lama tidak terbawa');
    });

    test('22. ganti TF grafik: TF sumber yang sama dipakai ulang; yang tidak relevan tidak ditampilkan', () async {
      var calls = 0;
      final feed = HtfFeed((c, tf) async {
        calls++;
        return h(200, N, dur(tf));
      }, now: () => N, structFetch: (c, tf) async => 1);
      await feed.sync('X', htfTfsFor('5m'));
      expect(calls, 3);
      final a = buildInsight(feed, htfTfsFor('15m'), feed.display(htfTfsFor('15m')));
      expect(a.bias.map((b) => b.tf), ['4h', '60m']);
      expect(buildInsight(feed, htfTfsFor('1d'), const []).bias, isEmpty);
      expect(calls, 3);
    });
  });

  group('tampilan', () {
    test('23. panel: format ringkas "H4 BULLISH | H1 BEARISH | M15 NEUTRAL", tahapan, konfluensi, penanda disembunyikan', (/* widget */) async {
      final bl = mkLine('4h', true), b1 = mkLine('60m', false);
      final e = evOf(bl, [TlStage.close, TlStage.displacement, TlStage.retestHeld]);
      final ins = HtfInsight([
        const TfBias('4h', BiasState.bullish, 3, ''),
        const TfBias('60m', BiasState.bearish, -3, ''),
        const TfBias('15m', BiasState.neutral, 0, ''),
      ], [e], {bl.id}, [TlConfluence(b1, 'OB', false, 100, 101, 0)], const ['H4: contoh']);
      expect(ins.bias.map((b) => b.text).join(' | '), 'H4 BULLISH | H1 BEARISH | M15 NEUTRAL');
      expect(e.text, 'H4 BULL: CLOSE BREAKOUT > DISPLACEMENT > RETEST BERTAHAN');
      expect(TlConfluence(bl, 'OB', true, 100, 101, 0).text, 'H4 Bullish TL + Bullish OB (demand)');
      expect(TlConfluence(b1, 'OB', false, 100, 101, 0).text, 'H1 Bearish TL + Bearish OB (supply)');
      expect(TlConfluence(bl, 'FVG', true, 100, 101, 0).text, 'H4 Bullish TL + Bullish FVG');
    });

    testWidgets('24. HtfInfoStrip menampilkan bias, tahapan, konfluensi', (t) async {
      final bl = mkLine('4h', true);
      final ins = HtfInsight([const TfBias('4h', BiasState.bullish, 3, ''), const TfBias('60m', BiasState.held, 0, '')],
          [evOf(bl, [TlStage.close])], {bl.id}, [TlConfluence(bl, 'OB', true, 100, 101, 0)], const []);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: HtfInfoStrip(insight: ins))));
      final bias = (t.widget(find.byKey(const ValueKey('htfBias'))) as Text).textSpan!.toPlainText();
      expect(bias.contains('H4 BULLISH  |  H1 DATA TERTAHAN'), true);
      expect(bias.contains('bukan sinyal'), true);
      expect((t.widget(find.byKey(const ValueKey('htfEvents'))) as Text).data!.contains('CLOSE BREAKOUT'), true);
      expect((t.widget(find.byKey(const ValueKey('htfEvents'))) as Text).data!.contains('(garis disembunyikan)'), true);
      expect((t.widget(find.byKey(const ValueKey('htfConf'))) as Text).data!.contains('H4 Bullish TL + Bullish OB (demand)'), true);
    });

    test('25. penanda kejadian digambar tepat pada (x(k), y(harga garis)) dan hanya bila terlihat; label tetap satu per garis', () {
      final d = [
        for (var i = 0; i < 300; i++) Candle(DateTime.utc(2026, 3, 2).add(Duration(minutes: 5 * i)), 100 + i * 0.01, 100.6 + i * 0.01, 99.6 + i * 0.01, 100.2 + i * 0.01, 5)
      ];
      final L = mkLine('4h', true, p: 100, at: d[50].t, slope: 0.0);
      final tHtf = d[200].t.subtract(const Duration(hours: 4)); // candle HTF yang ditutup pada d[200]
      final fb = TlEvent(L, [TlStageAt(TlStage.falseBreak, 5, tHtf)], false);
      final cap = <double Function(int)>[];
      final cap2 = <double Function(double)>[];
      final c = TestRecordingCanvas();
      PricePainter(
          d: d,
          ind: Indicators(d),
          count: 150,
          offset: 0,
          oBB: false,
          oMA: false,
          oSR: false,
          overlay: (cv, s, x, y, st, end) {
            cap.add(x);
            cap2.add(y);
            paintTrendLines(cv, s, lines: [L], d: d, iv: '5m', st: st, end: end, x: x, y: y, events: [fb]);
          }).paint(c, const Size(400, 460));
      final k = firstIdxAtOrAfter(d, tHtf.add(const Duration(hours: 4)));
      final circles = [for (final r in c.invocations) if (r.invocation.memberName == #drawCircle && ((r.invocation.positionalArguments[1] as double) - 5.5).abs() < 1e-6) r.invocation.positionalArguments[0] as Offset];
      expect(circles.length, 1);
      expect(circles.single.dx, closeTo(cap.single(k), 1e-9));
      expect(circles.single.dy, closeTo(cap2.single(L.priceAt(d[k].t)), 1e-9));
      // di luar jendela terlihat: tidak digambar
      final c2 = TestRecordingCanvas();
      PricePainter(
          d: d,
          ind: Indicators(d),
          count: 50,
          offset: 120,
          oBB: false,
          oMA: false,
          oSR: false,
          overlay: (cv, s, x, y, st, end) => paintTrendLines(cv, s, lines: [L], d: d, iv: '5m', st: st, end: end, x: x, y: y, events: [fb])).paint(c2, const Size(400, 460));
      expect([for (final r in c2.invocations) if (r.invocation.memberName == #drawCircle && ((r.invocation.positionalArguments[1] as double) - 5.5).abs() < 1e-6) 1], isEmpty);
    });

    test('26. garis BROKEN/WEAK lebih redup daripada garis aktif; warna arah dan gaya TF dipertahankan', () {
      double alphaOf(TlStatus st, bool bull) {
        final d = [for (var i = 0; i < 200; i++) Candle(DateTime.utc(2026, 3, 2).add(Duration(minutes: 5 * i)), 100, 100.5, 99.5, 100.1, 5)];
        final L = mkLine('4h', bull, st: st, p: 100, at: d[20].t);
        final c = TestRecordingCanvas();
        PricePainter(d: d, ind: Indicators(d), count: 120, offset: 0, oBB: false, oMA: false, oSR: false, overlay: (cv, s, x, y, a, b) => paintTrendLines(cv, s, lines: [L], d: d, iv: '5m', st: a, end: b, x: x, y: y))
            .paint(c, const Size(400, 460));
        final w = tlStyle('4h', bull).width;
        final seg = c.invocations.where((r) => r.invocation.memberName == #drawLine && ((r.invocation.positionalArguments[2] as Paint).strokeWidth - w).abs() < 1e-3);
        return (seg.first.invocation.positionalArguments[2] as Paint).color.alpha / 255.0;
      }

      final act = alphaOf(TlStatus.active, true);
      expect(alphaOf(TlStatus.broken, true), lessThan(act));
      expect(alphaOf(TlStatus.weak, false), lessThan(alphaOf(TlStatus.active, false)));
      expect(tlStyle('4h', true).color.value, kTlBull.value);
      expect(tlStyle('4h', false).color.value, kTlBear.value);
      expect(tlStyle('4h').width, greaterThan(tlStyle('60m').width));
      expect(tlStyle('4h').off, 0);
      expect(tlStyle('60m').off, greaterThan(0));
      expect(tlStyle('15m').on, lessThan(3));
    });
  });

  group('isolasi (mesin trading tidak tersentuh)', () {
    String src(String f) => File('lib/$f').readAsStringSync();
    List<String> imports(String f) => RegExp(r"^import '([^']+)'", multiLine: true).allMatches(src(f)).map((m) => m.group(1)!).toList();

    test('27. modul baru tidak mengimpor mesin keputusan/notifikasi/confluence engine; hanya smc.dart untuk TIPE (baca saja)', () {
      expect(imports('htf_bias.dart'), ['dart:math', 'data.dart', 'htf_trend.dart']);
      expect(imports('htf_confluence.dart'), ['dart:math', 'data.dart', 'htf_bias.dart', 'htf_trend.dart', 'smc.dart']);
      expect(imports('htf_insight.dart'), ['package:flutter/material.dart', 'data.dart', 'htf_bias.dart', 'htf_confluence.dart', 'htf_feed.dart', 'htf_trend.dart', 'smc.dart']);
      for (final f in ['htf_bias.dart', 'htf_confluence.dart', 'htf_insight.dart']) {
        final t = src(f);
        for (final bad in ['decision.dart', 'notifier.dart', 'monitor.dart', 'mtf.dart', 'confluence.dart', 'ob_strength', 'ob_quality', 'recommend', 'evaluateSetup', 'Positions']) {
          expect(t.replaceAll('htf_confluence.dart', '').contains(bad), false, reason: '$f memakai $bad');
        }
      }
    });

    test('28. halaman: bias/konfluensi hanya untuk panel + penanda; tidak masuk analisis/rekomendasi/skor', () {
      final page = src('analysis_page.dart');
      for (final m in RegExp(r'(analyze\w*|recommend\w*|evaluateSetup|runEval|obRatingLetters|fibPlanOf)\([^;]*(_htf|buildInsight|_htfView|HtfInsight)[^;]*;').allMatches(page)) {
        fail('HTF masuk analisis: ${m.group(0)}');
      }
      expect(page.contains('buildInsight(_htf, tfs, lines'), true);
      expect(page.contains("'Garis patah'"), false);
      expect(page.contains("fc('BROKEN/WEAK', tlDim"), true);
      expect(page.contains('BROKEN = candle close menembus garis sesuai kriteria mesin. WEAK = kualitas garis rendah.'), true);
      expect(page.contains('structFetch: (c, tf) async => (await htfTrendFor(c, tf))?.trend'), true);
      final helper = page.substring(page.indexOf('// HTF Trend Line (alat bantu visual'), page.indexOf('void _htfHelp()'));
      expect(helper.contains('Timer'), false, reason: 'tanpa timer baru');
    });

    test('29. kata sinyal: kode modul HTF Tahap 4 (di luar komentar) tidak memuat BUY/SELL', () {
      for (final f in ['htf_bias.dart', 'htf_confluence.dart', 'htf_insight.dart']) {
        for (final line in src(f).split('\n')) {
          if (line.trimLeft().startsWith('//')) continue;
          expect(RegExp(r'\b(BUY|SELL)\b').hasMatch(line), false, reason: '$f: $line');
        }
      }
    });
  });
}

List<Candle> walkH(int n, int seed, math.Random _) {
  final r = math.Random(seed * 31);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    p += (r.nextDouble() - 0.5) * 2.4 + math.sin(i / 9) * 0.5;
    out.add(Candle(t0.add(Duration(hours: 4 * i)), o, math.max(o, p) + r.nextDouble() * 0.8, math.min(o, p) - r.nextDouble() * 0.8, p, 1000));
  }
  return out;
}
