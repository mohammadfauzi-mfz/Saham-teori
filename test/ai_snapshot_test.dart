import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/ai/ai_data_adapter.dart';
import 'package:saham_teori/ai/ai_models.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/decision.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/mtf.dart';
import 'package:saham_teori/smc.dart';

List<Candle> _walk(int n, int seed, {Duration step = const Duration(minutes: 15)}) {
  final r = math.Random(seed);
  final t0 = DateTime.utc(2026, 1, 5);
  var p = 100.0;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o + (r.nextDouble() - 0.5) * 1.2;
    out.add(Candle(t0.add(step * i), o, math.max(o, c) + r.nextDouble() * 0.4, math.min(o, c) - r.nextDouble() * 0.4, c, 0));
    p = c;
  }
  return out;
}

String _fpCandles(List<Candle> d) => d.map((c) => '${c.t.millisecondsSinceEpoch},${c.o},${c.h},${c.l},${c.c},${c.v}').join(';');
String _fpInd(Indicators x) => [x.ma5, x.ma20, x.rsi, x.macd, x.macdSig, x.bbUp, x.bbLow, x.atr].map((l) => l.join(',')).join('|');
String _fpSmc(Smc s) => [
      s.trend, s.trendMajor, s.price, s.atr, s.pd, s.eq, s.rangeHi, s.rangeLo,
      s.live.map((z) => '${z.kind}${z.bull}${z.lo}${z.hi}${z.touches}${z.status.name}${z.from}').join(','),
      s.breaks.map((b) => '${b.typeName}${b.bull}${b.p}${b.to}').join(','),
      s.sweepEvents.map((e) => '${e.id}${e.level}${e.eventIdx}${e.confirmedAt}').join(','),
      s.eqActive.map((e) => '${e.id}${e.level}').join(','),
      s.setup == null ? 'null' : '${s.setup!.buy}${s.setup!.entry}${s.setup!.sl}${s.setup!.tp1}${s.setup!.tp2}${s.setup!.rr}${s.setup!.touches}${s.setup!.inZone}',
    ].join('#');
String _fpEval(SetupEval e) => '${e.status}|${e.score}|${e.notes}|${e.htf.map((h) => '${h.iv}${h.trend}${h.ema}${h.ranging}').join(',')}|${e.ltfIv}|${e.ltfOk}|${e.checks.map((c) => '${c.name}${c.ok}${c.detail}').join(',')}|${e.parts}';
String _fpDec(Decision x) => '${x.label}|${x.why}|${x.level}|${x.cautions}';

void main() {
  final d = _walk(400, 7);
  final ind = Indicators(d);
  final sm = analyzeSmc(d, idx: false, live: d.last.c)!;
  final ev = SetupEval('MENUNGGU ZONA', 55, ['a'], ['n1'], [HtfTrend('1h', 1, 1, false), HtfTrend('4h', -1, 0, true)], '5m', null,
      [CheckItem('c1', true, 'ok'), CheckItem('c2', null, 'manual')]);
  final dc = Decision('TUNGGU', 'alasan', 1, ['hati-hati']);
  final end = d.last.t.add(const Duration(minutes: 15));
  final now = end.add(const Duration(minutes: 5)); // candle sudah tutup, segar

  AiSnapshot snap({List<Candle>? dd, Indicators? ii, Smc? ss, SetupEval? e, Decision? x, DateTime? at, bool noEval = false, bool noDec = false}) =>
      buildAiSnapshot(
        code: 'BTCUSD', iv: '15m', d: dd ?? d, ind: ii ?? ind, sm: ss ?? sm,
        eval: noEval ? null : (e ?? ev), decision: noDec ? null : (x ?? dc), now: at ?? now,
      );

  group('Tahap 2 – snapshot AI sesuai sumber', () {
    final s = snap();
    test('metadata wajib & valid', () {
      expect(s.instrument, 'BTCUSD');
      expect(s.timeframe, '15m');
      expect(s.dataSource, 'Deriv');
      expect(s.calculationVersion, aiCalcVersion);
      expect(s.validity, AiValidity.valid, reason: s.issues.join(';'));
      expect(s.snapshotId, startsWith('BTCUSD|15m|${d.last.t.millisecondsSinceEpoch}|'));
    });
    test('candle_timestamp = candle terakhir, berbeda dari generated_at', () {
      expect(s.candleTimestamp, d.last.t.toUtc());
      expect(s.generatedAt, now.toUtc());
      expect(s.candleTimestamp == s.generatedAt, isFalse);
      expect(s.toJson()['candle_timestamp'], d.last.t.millisecondsSinceEpoch);
      expect(s.toJson()['generated_at'], now.millisecondsSinceEpoch);
    });
    test('nilai candle & indikator identik dengan sumber', () {
      final n = d.length;
      final lc = s.lastCandle!;
      expect([lc.o, lc.h, lc.l, lc.c], [d.last.o, d.last.h, d.last.l, d.last.c]);
      expect(s.candleCount, n);
      expect(s.indicators!.rsi, ind.rsi[n - 1]);
      expect(s.indicators!.macd, ind.macd[n - 1]);
      expect(s.indicators!.ma20, ind.ma20[n - 1]);
      expect(s.indicators!.atr, ind.atr[n - 1]);
      expect(s.indicators!.bbUp, ind.bbUp[n - 1]);
    });
    test('struktur SMC identik dengan sumber', () {
      expect(s.trend, sm.trend);
      expect(s.trendMajor, sm.trendMajor);
      expect(s.price, sm.price);
      expect(s.atr, sm.atr);
      expect(s.pd, sm.pd);
      expect(s.eq, sm.eq);
      expect(s.rangeHi, sm.rangeHi);
      expect(s.rangeLo, sm.rangeLo);
      expect(s.zonesTotal, sm.live.length);
      expect(s.zones.length, math.min(8, sm.live.length));
      for (final z in s.zones) {
        expect(sm.live.any((o) => o.kind == z.kind && o.lo == z.lo && o.hi == z.hi && o.bull == z.bull && o.touches == z.touches && o.status.name == z.status), isTrue);
      }
      final last5 = sm.breaks.length > 5 ? sm.breaks.sublist(sm.breaks.length - 5) : sm.breaks;
      expect(s.breaks.map((b) => '${b.type}${b.level}').toList(), last5.map((b) => '${b.typeName}${b.p}').toList());
      expect(s.eqActive.map((e) => e.id).toList(), sm.eqActive.map((e) => e.id).toList());
      final su = sm.setup;
      if (su == null) {
        expect(s.setup, isNull);
      } else {
        expect([s.setup!.entry, s.setup!.sl, s.setup!.tp1, s.setup!.tp2, s.setup!.rr], [su.entry, su.sl, su.tp1, su.tp2, su.rr]);
        expect(s.setup!.buy, su.buy);
      }
    });
    test('eval & decision disalin apa adanya, tanpa skor/status AI baru', () {
      expect(s.eval!.status, ev.status);
      expect(s.eval!.score, ev.score);
      expect(s.eval!.label, ev.label);
      expect(s.eval!.htf.map((h) => h.iv).toList(), ['1h', '4h']);
      expect(s.eval!.ltfOk, isNull);
      expect(s.eval!.checks[1].ok, isNull);
      expect(s.decision!.label, dc.label);
      expect(s.decision!.level, dc.level);
      final keys = s.toJson().keys.join(',').toLowerCase();
      expect(keys.contains('ai_score') || keys.contains('aiscore') || keys.contains('ai_signal'), isFalse);
    });
  });

  group('Tahap 2 – adapter tidak mengubah objek sumber', () {
    test('sebelum == sesudah (candle, indikator, Smc, SetupEval, Decision)', () {
      final a = [_fpCandles(d), _fpInd(ind), _fpSmc(sm), _fpEval(ev), _fpDec(dc)];
      for (var i = 0; i < 5; i++) { snap(); }
      final b = [_fpCandles(d), _fpInd(ind), _fpSmc(sm), _fpEval(ev), _fpDec(dc)];
      expect(b, a);
    });
    test('mengubah snapshot tidak mungkin mengubah sumber (daftar tak dapat diubah)', () {
      final s = snap(at: now);
      expect(() => s.issues.add('x'), throwsUnsupportedError);
    });
    test('adapter tidak memanggil mesin lain (pemindaian kode sumber)', () {
      final src = File('lib/ai/ai_data_adapter.dart').readAsStringSync();
      for (final f in ['analyzeSmc', 'Indicators', 'evaluateSetup', 'decide', 'recommend', 'recommendShort', 'fetchCandles', 'http.', 'SharedPreferences']) {
        // nama dipanggil sebagai fungsi/konstruktor mandiri (bukan bagian nama lain, mis. AiIndicators)
        final re = RegExp('(?<![A-Za-z0-9_])${RegExp.escape(f)}\\(');
        expect(re.hasMatch(src) || (f == 'http.' && src.contains(f)) || (f == 'SharedPreferences' && src.contains(f)), isFalse, reason: 'adapter tidak boleh memakai $f');
      }
      final mod = File('lib/ai/ai_models.dart').readAsStringSync();
      expect(mod.contains('analyzeSmc('), isFalse);
    });
  });

  group('Tahap 2 – validasi', () {
    test('stale: candle terakhir terlalu lama', () {
      final s = snap(at: end.add(const Duration(hours: 3)));
      expect(s.validity, AiValidity.stale);
      expect(s.issues.join(), contains('data lama'));
    });
    test('candle terakhir belum selesai -> partial', () {
      final s = snap(at: d.last.t.add(const Duration(minutes: 5)));
      expect(s.validity, AiValidity.partial);
      expect(s.issues.join(), contains('belum selesai'));
    });
    test('candle di masa depan -> invalid', () {
      final s = snap(at: d.last.t.subtract(const Duration(minutes: 1)));
      expect(s.validity, AiValidity.invalid);
    });
    test('OHLC rusak (NaN, h<l, non-positif) -> invalid', () {
      for (final bad in [
        Candle(d.last.t, 1, double.nan, 1, 1, 0),
        Candle(d.last.t, 100, 99, 101, 100, 0),
        Candle(d.last.t, 0, 1, 0, 1, 0),
      ]) {
        final dd = [...d.sublist(0, d.length - 1), bad];
        expect(snap(dd: dd).validity, AiValidity.invalid);
      }
    });
    test('timestamp tidak naik / duplikat -> invalid', () {
      final dd = [...d];
      dd[200] = Candle(dd[199].t, dd[200].o, dd[200].h, dd[200].l, dd[200].c, 0);
      final s = snap(dd: dd);
      expect(s.validity, AiValidity.invalid);
      expect(s.issues.join(), contains('timestamp'));
    });
    test('tanpa candle / tanpa Smc -> invalid', () {
      expect(buildAiSnapshot(code: 'X', iv: '15m', d: const [], ind: null, sm: null, now: now).validity, AiValidity.invalid);
      expect(buildAiSnapshot(code: 'X', iv: '15m', d: d, ind: ind, sm: null, now: now).validity, AiValidity.invalid);
    });
    test('data hilang -> null + issue (bukan konfirmasi positif), validity partial', () {
      final s = snap(noEval: true, noDec: true);
      expect(s.validity, AiValidity.partial);
      expect(s.eval, isNull);
      expect(s.decision, isNull);
      expect(s.issues.join(), contains('SetupEval'));
      final p = buildAiSnapshot(code: 'X', iv: '15m', d: d, ind: null, sm: sm, eval: ev, decision: dc, now: now);
      expect(p.indicators, isNull);
      expect(p.validity, AiValidity.partial);
    });
    test('indikator tidak selaras panjang candle -> partial, tidak disalin', () {
      final s = snap(ii: Indicators(d.sublist(0, 300)));
      expect(s.indicators, isNull);
      expect(s.validity, AiValidity.partial);
    });
    test('NaN indikator -> null, bukan 0', () {
      final dd = d.sublist(0, 70);
      final x = Indicators(dd);
      final s = buildAiSnapshot(code: 'X', iv: '15m', d: dd, ind: x, sm: analyzeSmc(dd, idx: false, live: dd.last.c), eval: ev, decision: dc, now: dd.last.t.add(const Duration(minutes: 20)));
      final v = x.ma200.last;
      if (v.isNaN) { expect(s.indicators!.toJson().containsValue(0.0), isFalse); }
    });
  });

  group('Tahap 2 – snapshot_id', () {
    test('deterministik terhadap isi, tidak bergantung generated_at', () {
      final a = snap(at: now), b = snap(at: now.add(const Duration(minutes: 3)));
      expect(a.generatedAt == b.generatedAt, isFalse);
      expect(a.snapshotId, b.snapshotId);
      expect(a.toJsonString() == b.toJsonString(), isFalse);
    });
    test('berubah bila isi berubah', () {
      final a = snap();
      final b = snap(x: Decision('MASUK BUY', 'x', 2));
      final c = snap(e: SetupEval('SIAP', 80, [], [], [], null, null));
      expect(a.snapshotId == b.snapshotId, isFalse);
      expect(a.snapshotId == c.snapshotId, isFalse);
    });
    test('JSON dapat di-encode dan stabil', () {
      expect(snap().toJsonString(), snap().toJsonString());
    });
  });
}
