// Uji Hybrid MTF Engine + level SL/TP: rantai Sweep → BOS → FVG → OB → Retest → CHoCH, invalidasi, kedaluwarsa, anti look-ahead,
// preset, isolasi (impor), dan bukti mesin SMC existing tidak berubah. Engine membaca Smc; di sini Smc dirakit agar skenario terkontrol.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/hmtf/hmtf_engine.dart';
import 'package:saham_teori/hmtf/hmtf_types.dart';
import 'package:saham_teori/ob_config.dart';
import 'package:saham_teori/smc.dart';

final t0 = DateTime.utc(2026, 1, 5);
const shortLen = 175; // entry berhenti ±10 candle setelah retest (candle 165) agar belum kedaluwarsa

Candle cd(DateTime t, double o, double h, double l, double c) => Candle(t, o, h, l, c, 0);

/// Candle datar di sekitar [px] (range 0,4).
List<Candle> flat(DateTime start, Duration dur, int n, double px) =>
    [for (var i = 0; i < n; i++) cd(start.add(dur * i), px, px + 0.2, px - 0.2, px)];

Smc fakeSmc({List<SmcBreak> breaks = const [], List<SmcZone> obs = const [], List<SmcZone> hist = const [], List<LiqEvent> liq = const [], double? rangeHi, double? rangeLo, List<SmcLvl> lvls = const []}) =>
    Smc(breaks.isEmpty ? 0 : (breaks.last.bull ? 1 : -1), 100, 1, breaks, obs, const [], const [], null, null, null, rangeHi, rangeLo, null, null, '',
        lvls: lvls, hist: hist, liqEvents: liq, allBreaks: breaks);

LiqEvent sweepLow(String tf, List<Candle> d, int idx, {double extreme = 99.5, double level = 99.8}) => LiqEvent('LIQ:${d[idx].t.millisecondsSinceEpoch}:L', d[0].t, d[idx].t, d[idx].t, 'swing', 'S', false, level, 0,
    LiqKind.fast, idx, idx, idx, extreme, 0.3, 1, 0.5, 1, 0.4, false);

/// Skenario Preset 2 (H1 › M15 › M5), BUY. Setup M15: sweep low @18, OB @20 (BOS @24), FVG tengah @22. Entry M5: retest @[touch], CHoCH @[choch].
class Sc {
  final HmtfPreset preset;
  final int biasTo, entryLen;
  final int? touch, choch, deadAt;
  final bool bull, withSweep, withFvg, fvgInLeg, chochBullFlag, biasFlipAfter;
  final int biasFlipTo;
  final double obLo, obHi;
  Sc(
      {this.preset = hmtfPreset2,
      this.biasTo = 10,
      this.entryLen = 400,
      this.touch = 90,
      this.choch = 95,
      this.deadAt,
      this.bull = true,
      this.withSweep = true,
      this.withFvg = true,
      this.fvgInLeg = true,
      this.chochBullFlag = true,
      this.biasFlipAfter = false,
      this.biasFlipTo = 40,
      this.obLo = 100,
      this.obHi = 101});
}

HmtfInput build(Sc s, {HmtfParams params = const HmtfParams(), double rangeHi = 110, double? biasRangeHi = 115, List<SmcLvl>? lvls}) {
  final p = s.preset;
  final bdur = ivDur(p.biasTf), sdur = ivDur(p.setupTf), edur = ivDur(p.entryTf);
  final bias = flat(t0, bdur, 100, 102);
  final bStart = t0.add(bdur * 12);
  final setup = flat(bStart, sdur, 200, 102);
  final readyT = setup[24].t.add(sdur);
  final eStart = bStart; // entry mulai bersamaan; indeks pertama >= readyT dihitung dari selisih waktu
  var entry = flat(eStart, edur, s.entryLen, 102);
  final firstEntry = readyT.difference(eStart).inMinutes ~/ edur.inMinutes;
  Candle mod(int idx, double o, double h, double l, double c) => cd(entry[idx].t, o, h, l, c);
  final tchIdx = s.touch == null ? null : firstEntry + s.touch!;
  if (tchIdx != null && tchIdx < entry.length) entry[tchIdx] = mod(tchIdx, 101.5, 101.8, s.obLo + 0.5, 101.4);
  final chIdx = s.choch == null ? null : firstEntry + s.choch!;
  if (chIdx != null && chIdx < entry.length) entry[chIdx] = mod(chIdx, 102, 102.8, 101.9, 102.6);
  if (s.deadAt != null) {
    final k = firstEntry + s.deadAt!;
    if (k < entry.length) entry[k] = mod(k, 101, 101.1, 98.5, 98.8);
  }
  entry = entry.sublist(0, s.entryLen);

  final up = s.bull;
  final biasBreaks = [SmcBreak(5, s.biasTo, 100.5, up, false, prevTrend: up ? 1 : -1), if (s.biasFlipAfter) SmcBreak(s.biasFlipTo - 10, s.biasFlipTo, 100.5, !up, true, prevTrend: up ? 1 : -1)];
  final bs = fakeSmc(breaks: biasBreaks, rangeHi: biasRangeHi);
  final brk = SmcBreak(15, 24, 101.2, up, false, prevTrend: up ? 1 : -1);
  final ob = SmcZone(20, 24, s.obLo, s.obHi, up, 'OB')..swingP = 101.2;
  final fv = SmcZone(s.fvgInLeg ? 22 : 40, s.fvgInLeg ? 23 : 41, 101.2, 101.8, up, 'FVG')
    ..origLo = 101.2
    ..origHi = 101.8;
  final ss = fakeSmc(
      breaks: [brk],
      obs: [ob],
      hist: [ob, if (s.withFvg) fv],
      liq: [if (s.withSweep) sweepLow(p.setupTf, setup, 18)],
      rangeHi: rangeHi,
      rangeLo: 90,
      lvls: lvls ?? [SmcLvl('PDH', 107, true, 0, false)]);
  final chBreak = s.choch == null ? <SmcBreak>[] : [SmcBreak(firstEntry + s.choch! - 5, firstEntry + s.choch!, 101.8, s.chochBullFlag, true, prevTrend: s.chochBullFlag ? -1 : 1)];
  final es = fakeSmc(breaks: chBreak);
  return HmtfInput('XAUUSD', p, params, bias, setup, entry, bs, ss, es);
}

String stateOf(HmtfInput i) => hmtfStateName(hmtfAnalyze(i).state);

void main() {
  biasHistTests();
  group('Rantai setup', () {
    test('rantai lengkap + retest + CHoCH => ENTRY CONFIRMED, event ber-ID dan berparent', () {
      final r = hmtfAnalyze(build(Sc()));
      expect(r.state, HmtfState.entryConfirmed, reason: r.reason);
      final s = r.active!;
      expect(s.bull, isTrue);
      expect(s.sweep.parentId, isNull);
      expect(s.bos.parentId, s.sweep.id);
      expect(s.fvg.parentId, s.bos.id);
      expect(s.ob.parentId, s.bos.id);
      expect(s.retest!.parentId, s.ob.id);
      expect(s.choch!.parentId, s.retest!.id);
      expect(s.id, startsWith('HMTF:XAUUSD:p2:'));
      expect(r.bias, 1);
      // urutan waktu diketahui: tidak ada event "dari masa depan" relatif terhadap induknya
      expect(s.bos.knownT.isBefore(s.sweep.knownT), isFalse);
      expect(s.retest!.knownT.isBefore(s.readyT), isFalse);
      expect(s.choch!.knownT.isAfter(s.retest!.knownT), isTrue);
      expect(s.strongMss, isFalse); // MSS bukan syarat
    });

    test('tanpa sweep => bukan setup (tidak jadi entry)', () {
      final r = hmtfAnalyze(build(Sc(withSweep: false)));
      expect(r.state, HmtfState.waitingSetup);
      expect(r.active, isNull);
      expect(r.reason, contains('tanpa sweep'));
    });

    test('tanpa FVG => bukan setup (FVG wajib)', () {
      final r = hmtfAnalyze(build(Sc(withFvg: false)));
      expect(r.state, HmtfState.waitingSetup);
      expect(r.reason, contains('tanpa FVG'));
    });

    test('FVG di luar leg impuls (kebetulan dekat) tidak ditautkan', () {
      final r = hmtfAnalyze(build(Sc(fvgInLeg: false)));
      expect(r.state, HmtfState.waitingSetup);
      expect(r.active, isNull);
    });

    test('sweep lebih tua dari sweepWin tidak dihitung; sweepWin dapat disesuaikan', () {
      final i = build(Sc());
      expect(hmtfAnalyze(i).state, HmtfState.entryConfirmed);
      final tight = HmtfInput(i.code, i.preset, const HmtfParams(sweepWin: 3), i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, i.entryS); // sweep @18, BOS @24
      expect(hmtfAnalyze(tight).state, HmtfState.waitingSetup);
    });

    test('bias netral/belum jelas => MENUNGGU SETUP, tanpa entry', () {
      final i = build(Sc());
      final nb = HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, i.entryD, fakeSmc(), i.setupS, i.entryS);
      final r = hmtfAnalyze(nb);
      expect(r.state, HmtfState.waitingSetup);
      expect(r.bias, 0);
      expect(r.active, isNull);
    });

    test('bias HTF melawan arah setup => tidak ada setup', () {
      final r = hmtfAnalyze(build(Sc(bull: false, chochBullFlag: false)));
      // skenario bearish konsisten: bias bearish, sweep low tidak searah (reversal naik) => tanpa sweep searah
      expect(r.state, HmtfState.waitingSetup);
    });

    test('bias belum terbentuk saat setup siap (point-in-time) => setup ditolak', () {
      final r = hmtfAnalyze(build(Sc(biasTo: 90))); // break bias di H1 idx 90 >> setelah setup siap
      expect(r.state, HmtfState.waitingSetup);
      expect(r.reason, contains('bias HTF belum searah'));
    });
  });

  group('Retest & CHoCH', () {
    test('belum ada retest => MENUNGGU RETEST', () {
      final r = hmtfAnalyze(build(Sc(touch: null, choch: null)));
      expect(r.state, HmtfState.waitingRetest);
      expect(r.active!.entry, isNull);
    });

    test('retest ada, CHoCH belum => MENUNGGU CHoCH, tanpa entry/SL/TP', () {
      final r = hmtfAnalyze(build(Sc(choch: null, entryLen: shortLen)));
      expect(r.state, HmtfState.waitingChoch);
      expect(r.active!.entry, isNull);
      expect(r.active!.sl, isNull);
    });

    test('CHoCH SEBELUM retest tidak dihitung', () {
      final r = hmtfAnalyze(build(Sc(touch: 90, choch: 80, entryLen: shortLen)));
      expect(r.state, HmtfState.waitingChoch);
    });

    test('CHoCH berlawanan arah tidak mengonfirmasi', () {
      final r = hmtfAnalyze(build(Sc(chochBullFlag: false, entryLen: shortLen)));
      expect(r.state, HmtfState.waitingChoch);
    });

    test('CHoCH di candle yang SAMA dengan retest tidak dihitung (harus sesudah)', () {
      final i = build(Sc(touch: 90, choch: null, entryLen: shortLen));
      const fe = 75;
      final es = fakeSmc(breaks: [SmcBreak(fe + 85, fe + 90, 101.8, true, true, prevTrend: -1)]);
      final r = hmtfAnalyze(HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, i.entryD, i.biasS, i.setupS, es));
      expect(r.state, HmtfState.waitingChoch);
    });

    test('candle berjalan/belum ada: data entry berhenti sebelum CHoCH => belum konfirmasi', () {
      // entry berhenti tepat sebelum candle CHoCH (candle itu belum selesai/ada)
      final full = build(Sc());
      final firstEntry = full.setupD[24].t.add(ivDur('15m')).difference(full.setupD[0].t).inMinutes ~/ 5; // indeks relatif sama dgn bStart
      final cut = Sc(entryLen: firstEntry + 95); // CHoCH @ firstEntry+95 tidak ada
      final r = hmtfAnalyze(build(cut));
      expect(r.state, HmtfState.waitingChoch);
      expect(r.active!.choch, isNull);
    });

    test('MSS (displacement) hanya penanda: CHoCH tanpa displacement tetap konfirmasi, flag strong false', () {
      final r = hmtfAnalyze(build(Sc()));
      expect(r.state, HmtfState.entryConfirmed);
      expect(r.active!.strongMss, isFalse);
    });
  });

  group('Invalidasi & kedaluwarsa', () {
    test('close menembus sisi jauh OB sebelum retest => INVALID', () {
      final r = hmtfAnalyze(build(Sc(touch: null, choch: null, deadAt: 50)));
      expect(r.state, HmtfState.invalidated);
      expect(r.reason, contains('sebelum retest'));
    });

    test('OB gugur sesudah retest sebelum CHoCH => INVALID', () {
      final r = hmtfAnalyze(build(Sc(choch: null, deadAt: 92)));
      expect(r.state, HmtfState.invalidated);
    });

    test('OB gugur sesudah konfirmasi => riwayat ENTRY CONFIRMED dipertahankan + SETUP INVALIDATED', () {
      final base = hmtfAnalyze(build(Sc())).active!;
      final r = hmtfAnalyze(build(Sc(deadAt: 110)));
      final s = r.active!;
      expect(r.state, HmtfState.entryConfirmed, reason: r.reason);
      expect(s.invalidatedAfterEntry, isTrue);
      expect(s.terminal, isTrue);
      expect(s.statusText, 'ENTRY CONFIRMED → SETUP INVALIDATED');
      expect(s.invalidReason, contains('ditembus'));
      // konfirmasi + level historis identik dengan skenario tanpa penembusan
      expect(s.confirmedT, base.confirmedT);
      expect(s.confirmedT, s.choch!.knownT);
      expect(s.entry!.price, base.entry!.price);
      expect(s.sl!.price, base.sl!.price);
      expect(s.tp1?.price, base.tp1?.price);
      expect(s.tp2?.price, base.tp2?.price);
      expect(s.invalidT!.isAfter(s.confirmedT!), isTrue);
      expect(s.id, base.id, reason: 'ID setup sama: riwayat tidak diganti setup lain');
      expect(base.invalidatedAfterEntry, isFalse);
      expect(base.statusText, 'ENTRY CONFIRMED');
    });

    test('OB ditembus SEBELUM CHoCH tetap INVALID (tanpa konfirmasi)', () {
      final r = hmtfAnalyze(build(Sc(choch: 100, deadAt: 96)));
      expect(r.state, HmtfState.invalidated);
      expect(r.active!.entry, isNull);
    });

    test('bias HTF berbalik SESUDAH konfirmasi => riwayat dipertahankan + SETUP INVALIDATED', () {
      final base = hmtfAnalyze(build(Sc())).active!;
      final r = hmtfAnalyze(build(Sc(biasFlipAfter: true)));
      final s = r.active!;
      expect(r.state, HmtfState.entryConfirmed);
      expect(s.invalidatedAfterEntry, isTrue);
      expect(s.invalidReason, contains('berbalik'));
      expect(s.entry!.price, base.entry!.price);
      expect(s.invalidT!.isAfter(s.confirmedT!), isTrue);
    });

    test('bias HTF berbalik SEBELUM konfirmasi => INVALID, tanpa entry (aturan semula)', () {
      final r = hmtfAnalyze(build(Sc(biasFlipAfter: true, biasFlipTo: 20)));
      expect(r.state, HmtfState.invalidated);
      expect(r.active!.entry, isNull);
      expect(r.reason, contains('berbalik'));
    });

    test('bias HTF berbalik saat menunggu retest/CHoCH => INVALID', () {
      final r = hmtfAnalyze(build(Sc(touch: null, choch: null, biasFlipAfter: true)));
      expect(r.state, HmtfState.invalidated);
      expect(r.reason, contains('berbalik'));
    });

    test('aturan entry utama tidak berubah: tanpa penembusan/pembalikan => ENTRY CONFIRMED tanpa kondisi lanjutan', () {
      final s = hmtfAnalyze(build(Sc())).active!;
      expect(s.invalidT, isNull);
      expect(s.invalidReason, isNull);
      expect(s.terminal, isFalse);
    });

    test('retest tanpa CHoCH melewati batas => KEDALUWARSA (batas dari ObConfig, dapat disesuaikan)', () {
      final base = build(Sc(choch: null, touch: 90, entryLen: 400));
      expect(hmtfAnalyze(base).state, HmtfState.expired); // 400 candle jauh melewati confirmMaxCandles
      final long = HmtfInput(base.code, base.preset, const HmtfParams(expireCandles: 10000), base.biasD, base.setupD, base.entryD, base.biasS, base.setupS, base.entryS);
      expect(hmtfAnalyze(long).state, HmtfState.waitingChoch);
      expect(const HmtfParams().expire, ObConfig.confirmMaxCandles);
    });

    test('CHoCH terlalu lama setelah retest => KEDALUWARSA', () {
      final r = hmtfAnalyze(build(Sc(touch: 90, choch: 90 + ObConfig.confirmMaxCandles + 5)));
      expect(r.state, HmtfState.expired);
    });

    test('OB kedaluwarsa umur (status engine) => KEDALUWARSA', () {
      final i = build(Sc(touch: null, choch: null));
      for (final z in i.setupS!.hist) {
        z.status = ZStatus.expired;
      }
      expect(hmtfAnalyze(i).state, HmtfState.expired);
    });
  });

  group('Data tidak lengkap', () {
    test('Smc null atau candle kosong => MENUNGGU DATA, tidak pernah entry', () {
      final i = build(Sc());
      for (final bad in [
        HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, i.entryD, null, i.setupS, i.entryS),
        HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, const [], i.biasS, i.setupS, i.entryS),
        HmtfInput(i.code, i.preset, i.params, const [], i.setupD, i.entryD, i.biasS, i.setupS, i.entryS),
      ]) {
        final r = hmtfAnalyze(bad);
        expect(r.state, HmtfState.waitingData);
        expect(r.active, isNull);
        expect(r.reason, contains('Data belum lengkap'));
      }
    });
  });

  group('Preset', () {
    test('definisi preset: P1 H4›H1›M15, P2 H1›M15›M5; alur identik di keduanya', () {
      expect(hmtfPreset1.tfs, ['4h', '60m', '15m']);
      expect(hmtfPreset2.tfs, ['60m', '15m', '5m']);
      expect(hmtfPresetById('p2').id, 'p2');
      expect(hmtfPresetById('zzz').id, 'p1');
      for (final p in hmtfPresets) {
        final r = hmtfAnalyze(build(Sc(preset: p)));
        expect(r.state, HmtfState.entryConfirmed, reason: '${p.id}: ${r.reason}');
        expect(r.active!.sweep.tf, p.setupTf);
        expect(r.active!.choch!.tf, p.entryTf);
        expect(r.active!.bias.tf, p.biasTf);
        expect(r.active!.id, contains(':${p.id}:'));
      }
    });
  });

  group('Level Entry/SL/TP', () {
    test('SL di luar invalidasi struktur (di bawah ekstrem sweep dan sisi jauh OB) + buffer; dasar tampil', () {
      final s = hmtfAnalyze(build(Sc())).active!;
      expect(s.sl, isNotNull);
      expect(s.sl!.price, lessThan(99.5)); // di bawah ekstrem sweep 99,5 (lebih jauh dari OB low 100)
      expect(s.sl!.price, lessThan(100));
      expect(s.sl!.basis, contains('ekstrem sweep'));
      expect(s.sl!.basis, contains('0.5×ATR'));
      expect(s.entry!.price, closeTo(102.6, 1e-9));
      expect(s.entry!.basis, contains('CHoCH'));
      expect(s.entry!.price, greaterThan(s.sl!.price));
    });

    test('SL tetap di luar batas invalidasi walau buffer 0', () {
      final i = build(Sc(), params: const HmtfParams(slBufAtr: 0));
      final s = hmtfAnalyze(i).active!;
      expect(s.sl!.price, lessThan(99.5));
    });

    test('SELL: SL di atas batas invalidasi', () {
      // OB bearish 103–104, sweep high ekstrem 104,6
      final base = build(Sc(bull: false, chochBullFlag: false, obLo: 103, obHi: 104));
      // rakit ulang sweep high searah reversal turun
      final sd = base.setupD;
      final sw = LiqEvent('LIQ:${sd[18].t.millisecondsSinceEpoch}:H', sd[0].t, sd[18].t, sd[18].t, 'swing', 'S', true, 104.2, 0, LiqKind.fast, 18, 18, 18, 104.6, 0.3, 1, 0.5, 1, 0.4, false);
      final ss = fakeSmc(
          breaks: base.setupS!.allBreaks,
          obs: base.setupS!.obs,
          hist: base.setupS!.hist,
          liq: [sw],
          rangeHi: 115,
          rangeLo: 95,
          lvls: [SmcLvl('PDL', 97, false, 0, false)]);
      // candle entry bearish: retest naik ke OB, CHoCH bearish turun
      final i = base;
      final ed = [...i.entryD];
      final firstEntry = i.setupD[24].t.add(ivDur('15m')).difference(i.entryD.first.t).inMinutes ~/ 5;
      ed[firstEntry + 90] = cd(ed[firstEntry + 90].t, 102.5, 103.5, 102.4, 102.6);
      ed[firstEntry + 95] = cd(ed[firstEntry + 95].t, 102, 102.1, 101.2, 101.4);
      final r = hmtfAnalyze(HmtfInput(i.code, i.preset, i.params, i.biasD, i.setupD, ed, i.biasS, ss, i.entryS));
      expect(r.state, HmtfState.entryConfirmed, reason: r.reason);
      final s = r.active!;
      expect(s.bull, isFalse);
      expect(s.sl!.price, greaterThan(104.6));
      expect(s.sl!.price, greaterThan(s.entry!.price));
      expect(s.tp1!.price, lessThan(s.entry!.price));
    });

    test('TP dari target struktur terdekat dengan RR >= minimum; TP2 berikutnya; RR konsisten', () {
      final s = hmtfAnalyze(build(Sc())).active!;
      expect(s.tp1!.price, 107); // PDH belum tersapu (lebih dekat dari high range 110)
      expect(s.tp1!.basis, contains('PDH'));
      expect(s.tp2!.price, 110);
      expect(s.tp2!.basis, contains('range'));
      final risk = (s.entry!.price - s.sl!.price).abs();
      expect(s.rr, closeTo((107 - s.entry!.price) / risk, 1e-9));
      expect(s.rr!, greaterThanOrEqualTo(1.0));
    });

    test('target yang sudah tersapu atau di belakang entry tidak dipakai; tanpa target => TP tidak ditampilkan (bukan angka bebas)', () {
      final i = build(Sc(), rangeHi: 100, biasRangeHi: null, lvls: [SmcLvl('PDH', 107, true, 0, true), SmcLvl('PDL', 90, false, 0, false)]);
      final s = hmtfAnalyze(i).active!;
      expect(s.state, HmtfState.entryConfirmed);
      expect(s.sl, isNotNull);
      expect(s.tp1, isNull);
      expect(s.levelNote, contains('TP tidak ditampilkan'));
    });

    test('target lebih dekat dari minRr x risiko dilewati', () {
      final i = build(Sc(), lvls: [SmcLvl('PDH', 103.0, true, 0, false)]);
      final s = hmtfAnalyze(i).active!;
      expect(s.tp1!.price, 110); // 103 terlalu dekat (RR < 1); jatuh ke high range
    });

    test('level tidak dihitung sebelum ENTRY CONFIRMED', () {
      for (final sc in [Sc(touch: null, choch: null), Sc(choch: null, entryLen: shortLen)]) {
        final s = hmtfAnalyze(build(sc)).active!;
        expect(s.entry, isNull);
        expect(s.tp1, isNull);
      }
    });
  });

  group('Parameter', () {
    test('nilai awal sesuai persetujuan dan teks menampilkannya', () {
      const p = HmtfParams();
      expect(p.sweepWin, 20);
      expect(p.slBufAtr, 0.5);
      expect(p.expire, ObConfig.confirmMaxCandles);
      expect(p.text, contains('sweepWin 20'));
      expect(p.text, contains('0.5×ATR'));
      expect(p.text, contains('${ObConfig.confirmMaxCandles} candle'));
    });
  });

  group('Isolasi', () {
    test('modul hmtf tidak mengimpor sinyal/AutoScan/notifikasi/keputusan/Observer/AMD/UI', () {
      final bad = RegExp(r"import\s+'[^']*(signals|autoscan|notifier|notiflog|decision|monitor|service|observer/|amd/|ob_alert|zonealert|confluence|learner|risk|position|mtf\.dart|analysis_page|multi_ob_view)[^']*'");
      final files = Directory('lib/hmtf').listSync().whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
      expect(files.length, greaterThanOrEqualTo(7));
      for (final f in files) {
        final src = f.readAsStringSync();
        final name = f.path.split('/').last;
        expect(bad.hasMatch(src), isFalse, reason: f.path);
        expect(src.contains('Settings.'), isFalse, reason: '$name tidak boleh membaca Settings.style/dll');
        if (name != 'hmtf_prefs.dart') expect(src.contains('SharedPreferences'), isFalse, reason: name);
        if (name != 'hmtf_overlay.dart') expect(src.contains("charts.dart"), isFalse, reason: name);
      }
    });

    test('hanya analysis_page.dart di antara file lib existing yang mengimpor hmtf', () {
      final users = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !f.path.contains('/hmtf/'))) {
        if (f.readAsStringSync().contains('hmtf/')) users.add(f.path.split('/').last);
      }
      users.sort();
      expect(users.where((u) => u != 'analysis_page.dart'), isEmpty);
    });
  });
}

// ---- riwayat struktur bias
void biasHistTests() {
  group('Bias aktif vs riwayat struktur', () {
    test('biasHist memuat peristiwa struktur TF bias (lama→baru) dan bias aktif = arah terakhir', () {
      final r = hmtfAnalyze(build(Sc(biasFlipAfter: true)));
      expect(r.biasHist.length, 2);
      expect(r.biasHist.first.bull, isTrue);
      expect(r.biasHist.last.bull, isFalse);
      expect(r.bias, -1);
      expect(r.biasHist.last.t.isAfter(r.biasHist.first.t), isTrue);
    });
  });
}
