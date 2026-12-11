// Fixture deterministik (tanpa candle acak). Tes membuktikan perilaku logika/validasi, BUKAN kemampuan prediksi pasar.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/ai/ai_local.dart';
import 'package:saham_teori/ai/ai_models.dart';

final _t = DateTime.utc(2026, 12, 1, 10, 0);
final _gen = DateTime.utc(2026, 12, 1, 10, 20);

const _bullInd = AiIndicators(ma5: 100, ma10: 100, ma20: 99, rsi: 60, macd: 1.0, macdSig: 0.5, macdHist: 0.5, bbUp: 105, bbMid: 99.5, bbLow: 94, atr: 2);
const _bearInd = AiIndicators(ma5: 100, ma10: 100, ma20: 101, rsi: 40, macd: -1.0, macdSig: -0.5, macdHist: -0.5, bbUp: 105, bbMid: 100.5, bbLow: 94, atr: 2);

AiEvalRef _ev({String status = 'MENUNGGU ZONA', int? score = 55, List<AiHtf>? htf, bool? ltfOk}) => AiEvalRef(
    status, score, 'Sedang', htf ?? const [AiHtf('1h', -1, -1, false), AiHtf('4h', -1, -1, false)], '5m', ltfOk, const [], const []);

const _dec = AiDecisionRef('TUNGGU', 'alasan', 1, []);
const _supply = AiZone('OB', false, 101.0, 102.0, 0, 'fresh', null);
const _demand = AiZone('OB', true, 98.0, 99.0, 0, 'fresh', null);

AiCandle _c(double o, double h, double l, double c) => AiCandle(_t, o, h, l, c);

AiSnapshot mk({
  AiValidity validity = AiValidity.valid,
  List<String> issues = const [],
  int? trend = -1,
  double? price = 100.0,
  double? atr = 2.0,
  AiCandle? last,
  bool noLast = false,
  AiIndicators? ind = _bearInd,
  bool noInd = false,
  List<AiZone> zones = const [],
  List<AiBreak> breaks = const [],
  List<AiSweep> sweeps = const [],
  AiEvalRef? ev,
  bool noEval = false,
  bool noDec = false,
  AiSetupRef? setup,
  String instrument = 'XAUUSD',
  String tf = '15m',
}) =>
    AiSnapshot(
      snapshotId: 'ID-1', instrument: instrument, timeframe: tf, dataSource: 'Deriv', calculationVersion: aiCalcVersion,
      candleTimestamp: _t, generatedAt: _gen, validity: validity, issues: issues, candleCount: 300,
      lastCandle: noLast ? null : (last ?? _c(100, 100.5, 99.5, 100)),
      indicators: noInd ? null : ind, trend: trend, trendMajor: trend, price: price, atr: atr,
      zones: zones, zonesTotal: zones.length, breaks: breaks, sweeps: sweeps,
      setup: setup, eval: noEval ? null : (ev ?? _ev()), decision: noDec ? null : _dec,
    );

const _bearBreak = AiBreak('CHoCH', false, 103.0, null);
const _bullBreak = AiBreak('BOS', true, 97.0, null);

void main() {
  group('Gate validitas', () {
    test('1. snapshot valid dievaluasi lengkap', () {
      final r = evaluateAiLocal(mk(zones: [_supply]));
      expect(r.overall, AiOverall.complete);
      expect(r.validity, AiValidity.valid);
      expect(r.snapshotId, 'ID-1');
      expect(r.candleTimestamp, _t);
      expect(r.generatedAt, _gen);
      expect(r.reasons, isNotEmpty);
    });
    test('2. snapshot invalid -> ANALYSIS UNAVAILABLE, tanpa rekomendasi', () {
      final r = evaluateAiLocal(mk(validity: AiValidity.invalid, issues: ['OHLC rusak'], zones: [_supply]));
      expect(r.overall, AiOverall.unavailable);
      expect(r.readiness, AiReadiness.unavailable);
      expect(r.zone, AiZoneStatus.unknown);
      expect(r.existingDecision, isNull);
      expect(r.missing, contains('OHLC rusak'));
    });
    test('3. snapshot stale -> tanpa kesimpulan market', () {
      final r = evaluateAiLocal(mk(validity: AiValidity.stale, issues: ['data lama'], zones: [_supply]));
      expect(r.overall, AiOverall.stale);
      expect(r.readiness, AiReadiness.unavailable);
      expect(r.trend, AiTrend.unknown);
      expect(r.structure, AiStructure.unavailable);
    });
    test('4. snapshot partial -> INCOMPLETE, bagian tersedia tetap dievaluasi', () {
      final r = evaluateAiLocal(mk(validity: AiValidity.partial, issues: ['evaluasi setup tidak tersedia'], noEval: true, zones: [_supply]));
      expect(r.overall, AiOverall.incomplete);
      expect(r.readiness, AiReadiness.incomplete);
      expect(r.trend, AiTrend.bearish);
      expect(r.zone, AiZoneStatus.outsideZones);
    });
    test('5. candle tidak tersedia -> unavailable (walau ditandai valid)', () {
      final r = evaluateAiLocal(mk(noLast: true));
      expect(r.overall, AiOverall.unavailable);
      expect(r.readiness, AiReadiness.unavailable);
    });
    test('5b. snapshot tidak konsisten (instrumen kosong / timestamp beda)', () {
      expect(evaluateAiLocal(mk(instrument: '')).overall, AiOverall.unavailable);
      expect(evaluateAiLocal(mk(last: AiCandle(_t.add(const Duration(minutes: 15)), 100, 101, 99, 100))).overall, AiOverall.unavailable);
    });
    test('6. indikator tidak tersedia -> momentum UNAVAILABLE, bukan supportive', () {
      final r = evaluateAiLocal(mk(noInd: true, validity: AiValidity.partial, zones: [_supply]));
      expect(r.momentum, AiMomentum.unavailable);
      expect(r.missing, contains('indikator'));
      expect(r.overall, AiOverall.incomplete);
    });
    test('7. data MTF tidak tersedia -> MTF UNAVAILABLE', () {
      final r1 = evaluateAiLocal(mk(noEval: true, validity: AiValidity.partial));
      expect(r1.mtf, AiMtf.unavailable);
      final r2 = evaluateAiLocal(mk(ev: _ev(htf: const [])));
      expect(r2.mtf, AiMtf.unavailable);
      expect(r2.missing, contains('data HTF'));
      expect(r2.overall, AiOverall.incomplete);
    });
  });

  group('Trend', () {
    test('8. bullish', () => expect(evaluateAiLocal(mk(trend: 1)).trend, AiTrend.bullish));
    test('9. bearish', () => expect(evaluateAiLocal(mk(trend: -1)).trend, AiTrend.bearish));
    test('10. neutral', () => expect(evaluateAiLocal(mk(trend: 0)).trend, AiTrend.neutral));
    test('trend null -> unknown + missing', () {
      final r = evaluateAiLocal(mk(trend: null));
      expect(r.trend, AiTrend.unknown);
      expect(r.missing, contains('trend'));
      expect(r.overall, AiOverall.incomplete);
    });
  });

  group('Zona & kesiapan', () {
    test('11. harga di supply = area perhatian sisi bearish, bukan entry', () {
      final r = evaluateAiLocal(mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply]));
      expect(r.zone, AiZoneStatus.insideZone);
      expect(r.scenarioSide, AiSide.bearish);
      expect(r.zoneDetail, contains('supply'));
      expect(r.readiness, AiReadiness.waitForConfirmation);
    });
    test('12. harga di demand = area perhatian sisi bullish', () {
      final r = evaluateAiLocal(mk(trend: 1, ind: _bullInd, price: 98.5, last: _c(99.5, 99.6, 98.4, 98.5), zones: [_demand]));
      expect(r.zone, AiZoneStatus.insideZone);
      expect(r.scenarioSide, AiSide.bullish);
      expect(r.zoneDetail, contains('demand'));
      expect(r.readiness, AiReadiness.waitForConfirmation);
    });
    test('13. zona saja (di dalam / menyentuh lalu keluar / di luar) tidak menghasilkan konfirmasi entry', () {
      final cases = {
        AiZoneStatus.insideZone: mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply]),
        AiZoneStatus.zoneExitAfterTouch: mk(price: 100.2, last: _c(100.4, 101.5, 100.0, 100.2), zones: [_supply]),
        AiZoneStatus.outsideZones: mk(zones: [_supply]),
      };
      cases.forEach((st, snap) {
        final r = evaluateAiLocal(snap);
        expect(r.zone, st);
        expect(r.readiness, isNot(AiReadiness.confirmationPresent));
        expect(r.readiness, isNot(AiReadiness.potentialSetup));
      });
    });
    test('tanpa zona -> NO RELEVANT ZONE; zona hanya di luar harga -> OUTSIDE ZONES, tanpa kesimpulan kedekatan', () {
      final r = evaluateAiLocal(mk());
      expect(r.zone, AiZoneStatus.noRelevantZone);
      expect(r.readiness, AiReadiness.noSetupContext);
      final far = evaluateAiLocal(mk(zones: [const AiZone('OB', false, 120, 121, 0, 'fresh', null)]));
      expect(far.zone, AiZoneStatus.outsideZones);
      expect(far.readiness, AiReadiness.noSetupContext);
      expect(far.scenarioSide, isNull);
    });
    test('zona invalid/terisi -> ZONE INVALIDATED', () {
      final r = evaluateAiLocal(mk(zones: [const AiZone('OB', false, 101, 102, 2, 'invalidated', null)]));
      expect(r.zone, AiZoneStatus.zoneInvalidated);
      expect(r.readiness, AiReadiness.noSetupContext);
    });
    test('ATR hilang: jarak dalam ATR tidak ditampilkan, tidak ada kesimpulan kedekatan', () {
      final r = evaluateAiLocal(mk(atr: null, zones: [_supply]));
      expect(r.zone, AiZoneStatus.outsideZones);
      expect(r.nearestZoneDistance, 1.0);
      expect(r.nearestZoneDistanceAtr, isNull);
      expect(r.readiness, AiReadiness.noSetupContext);
    });
    test('14. [REVISI] OHLC keluar-setelah-sentuh BUKAN rejection terkonfirmasi', () {
      // candle masuk supply (high 101.5) lalu ditutup di bawah zona; tanpa data displacement/LTF
      final r = evaluateAiLocal(mk(price: 100.2, last: _c(100.4, 101.5, 100.0, 100.2), zones: [_supply], ev: _ev(ltfOk: null)));
      expect(r.zone, AiZoneStatus.zoneExitAfterTouch);
      expect(r.zone.label, 'ZONE EXIT AFTER TOUCH');
      expect(r.readiness, AiReadiness.areaOfInterest);
      expect(r.readiness, isNot(AiReadiness.potentialSetup));
      expect(r.readiness, isNot(AiReadiness.confirmationPresent));
      expect(r.warnings.join(), contains('BUKAN bukti rejection atau displacement LTF yang terkonfirmasi'));
      expect(r.missing.join(), contains('displacement dan rejection LTF'));
      expect(r.existingDecision, 'TUNGGU');
      expect(r.toJsonString().toUpperCase().contains('REJECTED'), isFalse);
    });
    test('15. [REVISI] momentum berlawanan = peringatan diagnostik, bukan gate kesiapan', () {
      AiLocalResult cand(AiIndicators i) => evaluateAiLocal(mk(trend: -1, ind: i, price: 100.2, last: _c(100.4, 101.5, 100.0, 100.2), zones: [_supply]));
      final opp = cand(_bullInd), sup = cand(_bearInd);
      expect(opp.momentum, AiMomentum.opposing);
      expect(opp.momentumBull, 4);
      expect(opp.momentumAvail, 4);
      expect(opp.warnings.join(), contains('SELL terlalu dini'));
      expect(opp.warnings.join(), contains('tidak mengubah kesiapan'));
      expect(sup.momentum, AiMomentum.supportive);
      expect(opp.readiness, sup.readiness);
    });
    test('16. MSS/CHoCH TF analisis tidak otomatis konfirmasi LTF', () {
      final r = evaluateAiLocal(mk(
          price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply],
          breaks: const [AiBreak('MSS', false, 103.0, null)], ev: _ev(ltfOk: false)));
      expect(r.structure, AiStructure.bearish);
      expect(r.ltf, AiLtf.notMet);
      expect(r.readiness, isNot(AiReadiness.confirmationPresent));
      expect(r.reasons.join(), contains('BUKAN konfirmasi entry LTF'));
      // LTF unknown (null) juga bukan konfirmasi
      final u = evaluateAiLocal(mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], ev: _ev(ltfOk: null)));
      expect(u.ltf, AiLtf.unknown);
      expect(u.readiness, isNot(AiReadiness.confirmationPresent));
    });
    test('konfirmasi hanya jika zona + struktur searah + LTF existing terpenuhi + tak ada penghalang', () {
      final r = evaluateAiLocal(mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], ev: _ev(ltfOk: true)));
      expect(r.ltf, AiLtf.met);
      expect(r.readiness, AiReadiness.confirmationPresent);
      // prinsip seimbang untuk sisi bullish
      final b = evaluateAiLocal(mk(trend: 1, ind: _bullInd, price: 98.5, last: _c(99.5, 99.6, 98.4, 98.5), zones: [_demand],
          breaks: const [_bullBreak], ev: _ev(ltfOk: true, htf: const [AiHtf('1h', 1, 1, false)])));
      expect(b.readiness, AiReadiness.confirmationPresent);
    });
    test('18. data missing tidak dianggap konfirmasi positif', () {
      final r = evaluateAiLocal(mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak],
          ev: _ev(ltfOk: true, htf: const []))); // HTF hilang
      expect(r.mtf, AiMtf.unavailable);
      expect(r.readiness, AiReadiness.waitForConfirmation);
      expect(r.missing, contains('data HTF'));
      final m = evaluateAiLocal(mk(noInd: true, validity: AiValidity.partial, price: 101.5, zones: [_supply], breaks: const [_bearBreak]));
      expect(m.momentum, AiMomentum.unavailable);
      expect(m.readiness, isNot(AiReadiness.confirmationPresent));
    });
  });

  group('MTF', () {
    test('17. konflik antar-timeframe menghalangi peningkatan status', () {
      final r = evaluateAiLocal(mk(price: 100.2, last: _c(100.4, 101.5, 100.0, 100.2), zones: [_supply],
          ev: _ev(htf: const [AiHtf('1h', 1, 1, false), AiHtf('4h', -1, -1, false)])));
      expect(r.mtf, AiMtf.conflict);
      expect(r.readiness, AiReadiness.waitForConfirmation);
      final o = evaluateAiLocal(mk(price: 100.2, last: _c(100.4, 101.5, 100.0, 100.2), zones: [_supply],
          ev: _ev(htf: const [AiHtf('1h', 1, 1, false)]))); // HTF bullish vs sisi bearish
      expect(o.mtf, AiMtf.conflict);
      final b = evaluateAiLocal(mk(ev: _ev(status: 'BENTROK HTF')));
      expect(b.mtf, AiMtf.conflict);
    });
    test('HTF searah = ALIGNED; HTF netral = NEUTRAL', () {
      expect(evaluateAiLocal(mk(zones: [_supply])).mtf, AiMtf.aligned);
      expect(evaluateAiLocal(mk(zones: [_supply], ev: _ev(htf: const [AiHtf('1h', 0, 0, true)]))).mtf, AiMtf.neutral);
    });
  });

  group('Momentum', () {
    const bear2 = AiIndicators(ma20: 103, rsi: 40, macd: -1.0, macdSig: -0.5, bbMid: 103, atr: 2);
    AiSnapshot inSupply(AiIndicators i) => mk(ind: i, price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply]);
    test('supportive / opposing / neutral mengikuti sisi skenario', () {
      expect(evaluateAiLocal(inSupply(bear2)).momentum, AiMomentum.supportive);
      expect(evaluateAiLocal(inSupply(_bullInd)).momentum, AiMomentum.opposing);
      expect(evaluateAiLocal(inSupply(const AiIndicators(rsi: 50, macd: 0.0, macdSig: 0.0, ma20: 101.5, bbMid: 101.5, atr: 2))).momentum, AiMomentum.neutral);
    });
    test('kondisi tiap indikator ditampilkan; jumlah searah hanya diagnostik', () {
      final r = evaluateAiLocal(inSupply(_bullInd));
      final m = r.reasons.firstWhere((e) => e.startsWith('MOMENTUM'));
      for (final k in ['RSI', 'MACD', 'MA20', 'Bollinger']) { expect(m, contains(k)); }
      expect(m, contains('Diagnostik'));
      expect(m, contains('bukan gate kesiapan'));
    });
    test('2. ambang 3-dari-4 tidak dipakai: readiness sama untuk 0..4 indikator searah', () {
      const sets = [
        AiIndicators(ma20: 99, rsi: 60, macd: 1.0, macdSig: 0.5, bbMid: 99.5, atr: 2), // 4 bullish
        AiIndicators(ma20: 99, rsi: 60, macd: 1.0, macdSig: 0.5, bbMid: 103, atr: 2), // 3 bullish
        AiIndicators(ma20: 99, rsi: 40, macd: 1.0, macdSig: 0.5, bbMid: 103, atr: 2), // 2-2
        AiIndicators(ma20: 103, rsi: 40, macd: -1.0, macdSig: -0.5, bbMid: 103, atr: 2), // 4 bearish
      ];
      final out = [for (final i in sets) evaluateAiLocal(inSupply(i))];
      expect({for (final r in out) r.readiness}, {AiReadiness.waitForConfirmation});
      expect(out.map((r) => r.momentumBull).toList(), [4, 3, 2, 0]);
      final json = out.first.toJson().keys.join(',').toLowerCase();
      expect(json.contains('strong') || json.contains('kuat'), isFalse);
      final src = File('lib/ai/ai_local.dart').readAsStringSync().split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
      expect(src.contains('strong'), isFalse);
      expect(RegExp(r'>=\s*3').hasMatch(src), isFalse);
    });
    test('indikator sebagian: tidak ada nilai dikarang', () {
      final r = evaluateAiLocal(mk(zones: [_supply], validity: AiValidity.partial, ind: const AiIndicators(rsi: 40, atr: 2)));
      expect(r.momentum, AiMomentum.unavailable);
      expect(r.missing, containsAll(['macd', 'ma20', 'bbMid']));
    });
  });

  group('Pendekatan zona (tanpa ambang liquidity pool)', () {
    test('3. tidak memakai PoolParams/approachAtr dan tidak ada status approaching', () {
      final lines = File('lib/ai/ai_local.dart').readAsStringSync().split('\n').where((l) => !l.trimLeft().startsWith('//'));
      final code = lines.join('\n');
      expect(code.contains('PoolParams'), isFalse);
      expect(code.contains('approachAtr'), isFalse);
      expect(code.contains('confluence.dart'), isFalse);
      expect(AiZoneStatus.values.map((e) => e.label).join().toUpperCase().contains('APPROACHING'), isFalse);
    });
    test('zona dekat (0,5 ATR) dan jauh (50 ATR) sama-sama OUTSIDE ZONES; jarak aktual ditampilkan', () {
      final near = evaluateAiLocal(mk(zones: [_supply])); // zona 101, harga 100 -> jarak 1.0 = 0.5 ATR
      final far = evaluateAiLocal(mk(zones: [const AiZone('OB', false, 200, 201, 0, 'fresh', null)]));
      expect(near.zone, AiZoneStatus.outsideZones);
      expect(far.zone, AiZoneStatus.outsideZones);
      expect(near.readiness, far.readiness);
      expect(near.nearestZoneDistance, 1.0);
      expect(near.nearestZoneDistanceAtr, 0.5);
      expect(far.nearestZoneDistance, 100.0);
      expect(near.reasons.join(), contains('Kedekatan tidak disimpulkan'));
    });
  });

  group('Data tidak cukup', () {
    test('4. data tidak cukup tidak menghasilkan konfirmasi positif', () {
      final base = {
        'ltf null': mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], ev: _ev(ltfOk: null)),
        'ltf false': mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], ev: _ev(ltfOk: false)),
        'tanpa eval': mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], noEval: true, validity: AiValidity.partial),
        'tanpa indikator': mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], noInd: true, ev: _ev(ltfOk: true)),
        'tanpa HTF': mk(price: 101.5, last: _c(100.5, 101.6, 100.4, 101.5), zones: [_supply], breaks: const [_bearBreak], ev: _ev(ltfOk: true, htf: const [])),
      };
      base.forEach((k, snap) {
        final r = evaluateAiLocal(snap);
        expect(r.readiness, isNot(AiReadiness.confirmationPresent), reason: k);
        expect(r.readiness, isNot(AiReadiness.potentialSetup), reason: k);
      });
    });
  });

  group('Referensi existing & sifat umum', () {
    final snap = mk(zones: [_supply], setup: const AiSetupRef(false, 'OB', 101, 102, 101.5, 103, 98, 96, 2.5, false, true, 'n'));
    test('19-20. Decision dan skor existing disalin apa adanya', () {
      final r = evaluateAiLocal(snap);
      expect(r.existingDecision, snap.decision!.label);
      expect(r.existingScore, snap.eval!.score);
      expect(r.existingSetup!.entry, 101.5);
      expect(r.existingSetup!.sl, 103);
      expect(r.existingSetup!.tp1, 98);
      expect(r.existingSetup!.rr, 2.5);
      expect(r.existingSetup!.source, contains('existing'));
      final j = r.toJson().keys.join(',').toLowerCase();
      expect(j.contains('ai_score') || j.contains('aiscore'), isFalse);
    });
    test('21. snapshot sama -> output sama', () {
      expect(evaluateAiLocal(snap).toJsonString(), evaluateAiLocal(snap).toJsonString());
      expect(evaluateAiLocal(mk(zones: [_supply])).toJsonString(), evaluateAiLocal(mk(zones: [_supply])).toJsonString());
    });
    test('22. evaluasi tidak mengubah snapshot', () {
      final before = snap.toJsonString();
      for (var i = 0; i < 5; i++) { evaluateAiLocal(snap); }
      expect(snap.toJsonString(), before);
    });
    test('level harga hanya dari snapshot (tidak ada level baru di hasil)', () {
      final r = evaluateAiLocal(snap);
      final ref = r.existingSetup!;
      expect([ref.entry, ref.sl, ref.tp1, ref.tp2, ref.rr], [101.5, 103, 98, 96, 2.5]);
    });
    test('kode tidak memakai jaringan/fetch/mesin teknikal', () {
      final src = File('lib/ai/ai_local.dart').readAsStringSync();
      for (final f in ['analyzeSmc', 'Indicators', 'evaluateSetup', 'decide', 'recommend', 'recommendShort', 'fetchCandles']) {
        expect(RegExp('(?<![A-Za-z0-9_])${RegExp.escape(f)}\\(').hasMatch(src), isFalse, reason: f);
      }
      for (final w in ['dart:io', 'package:http', 'WebSocket', 'deriv.dart', 'SharedPreferences', 'DateTime.now', 'Random(']) {
        expect(src.contains(w), isFalse, reason: w);
      }
    });
  });
}
