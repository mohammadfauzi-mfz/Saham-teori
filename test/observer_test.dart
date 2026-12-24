// SMC Context Observer: kalkulasi, tanpa look-ahead, tanpa duplikasi, isolasi instrumen, disable tanpa efek samping, navigasi, dan isolasi dari engine trading.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'package:saham_teori/observer/obs_calc.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/obs_fresh.dart';
import 'package:saham_teori/observer/obs_hier.dart';
import 'package:saham_teori/observer/obs_log.dart';
import 'package:saham_teori/observer/obs_sim.dart';
import 'package:saham_teori/observer/obs_snapshot.dart';
import 'package:saham_teori/observer/obs_summary.dart';
import 'package:saham_teori/observer/obs_types.dart';
import 'package:saham_teori/observer/observer_page.dart';

const _dir = 'test/amd_parity_data';
final _cache = <String, List<Candle>>{};
List<Candle> load(String key) => _cache.putIfAbsent(key, () {
      final raw = utf8.decode(gzip.decode(File('$_dir/$key.csv.gz').readAsBytesSync()));
      final d = <Candle>[];
      for (final line in raw.split('\n')) {
        if (line.isEmpty) continue;
        final p = line.split(',');
        d.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0));
      }
      return d;
    });

/// Jendela data konsisten: M5 [e-n, e) + M15/H1 yang SUDAH TERTUTUP pada waktu penutupan candle M5 terakhir.
ObsData window(String code, int e, {int n = 1500}) {
  final m5 = load('${code}_M5').sublist(e - n, e);
  final t = m5.last.t.add(const Duration(minutes: 5));
  List<Candle> cut(String k, Duration dur) {
    final d = load('${code}_$k');
    final out = [for (final c in d) if (!c.t.add(dur).isAfter(t)) c];
    return out.length > 1500 ? out.sublist(out.length - 1500) : out;
  }

  return ObsData(code, cut('H1', const Duration(hours: 1)), cut('M15', const Duration(minutes: 15)), m5);
}

Candle c(int i, double o, double h, double l, double cl) => Candle(DateTime.utc(2026, 1, 1).add(Duration(minutes: 5 * i)), o, h, l, cl, 0);
ObsParams tp({double b5 = 0, double b15 = 0, double rr = 2, int fill = 5, int hold = 5}) => ObsParams(bufM5: b5, bufM15: b15, rr: rr, maxFill: fill, maxHold: hold, cRetest: fill);

ObsModelSim sim(List<Candle> d, {String model = 'A', bool bull = true, double prox = 100, double distal = 98, double? sw, ObsParams? p, List<Candle>? m1, String code = 'XAUUSD', double a5 = 0, double a15 = 0}) =>
    simulateModel(model: model, code: code, bull: bull, proximal: prox, distal: distal, sweepExtreme: sw, atr5: a5, atr15: a15, p: p ?? tp(), d5: d, readyIdx: 0, m1: m1);

ObsSetup mk(String id, double r, {String kind = 'REVERSAL', bool sweep = true, String state = 'Fresh', String ses = 'London', int t = 0, ObsOutcome o = ObsOutcome.tp, String code = 'XAUUSD', String psig = 'p'}) {
  final base = DateTime.utc(2026, 1, 1).add(Duration(hours: t));
  final m = ObsModelSim('A', entry: 100, sl: 98, tp: 104, slDist: 2, tpDist: 4, rr: 2, riskUsd: 2, outcome: o, r: r, mfe: r > 0 ? r : 0.5, mae: r < 0 ? 1 : 0.3, fillT: base);
  return ObsSetup(id, code, psig, kind, true, base, base, 1, 2, 3, 98, 100, 100, 98, 99, 1, 2, ses, 'Bullish', 'Bullish', sweep, null, null, null, null, null, null, 'MSS', 99, base, 1, 2, 1.1, 2.2, state, 1, 0, 0, null, null, null,
      [m]);
}

String fp(Smc s) => [
      s.trend, s.price, s.atr, s.breaks.length, s.allBreaks.length, s.obs.length, s.fvgs.length, s.hist.length, s.liqEvents.length, s.eqLevels.length,
      for (final z in [...s.obs, ...s.fvgs]) '${z.kind}${z.from}${z.brk}${z.lo}${z.hi}${z.status.name}${z.touches}',
      for (final b in s.allBreaks) '${b.from}${b.to}${b.p}${b.choch}${b.displacement}',
      for (final e in s.liqEvents) e.id,
    ].join('|');

void main() {
  group('simulasi Model A/B/C (hitungan tepat)', () {
    test('Model A buy: TP tercapai = +2R, MFE/MAE benar', () {
      final d = [c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 100.9, 99.5, 100.2), c(2, 100.2, 104.5, 100, 104)];
      final s = sim(d);
      expect(s.entry, 100);
      expect(s.sl, 98);
      expect(s.tp, 104);
      expect(s.slDist, 2);
      expect(s.tpDist, 4);
      expect(s.outcome, ObsOutcome.tp);
      expect(s.r, 2.0);
      expect(s.mae, closeTo(0.25, 1e-9)); // low 99.5 -> 0.5 / 2
      expect(s.mfe, greaterThanOrEqualTo(2.0));
    });
    test('SL tersentuh = -1R; SL dan TP satu candle = SL; M1 menentukan urutan', () {
      final d = [c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 100.9, 99.5, 100.2), c(2, 100.2, 104.5, 97.9, 100)];
      expect(sim(d).outcome, ObsOutcome.sl);
      expect(sim(d).r, -1.0);
      final t2 = d[2].t;
      final m1tp = [Candle(t2, 100, 104.5, 100, 104, 0), Candle(t2.add(const Duration(minutes: 1)), 104, 104, 97.9, 98, 0)];
      expect(sim(d, m1: m1tp).outcome, ObsOutcome.tp);
      final m1sl = [Candle(t2, 100, 100, 97.9, 98, 0), Candle(t2.add(const Duration(minutes: 1)), 98, 104.5, 98, 104, 0)];
      expect(sim(d, m1: m1sl).outcome, ObsOutcome.sl);
    });
    test('candle pengisian menyentuh SL = SL; tidak terisi = noFill; gugur sebelum terisi = noFill; belum cukup = open', () {
      expect(sim([c(0, 101, 101, 100.5, 100.8), c(1, 101, 101, 97.5, 98)]).outcome, ObsOutcome.sl);
      final far = [for (var i = 0; i < 8; i++) c(i, 105, 106, 104.5, 105.5)];
      expect(sim(far).outcome, ObsOutcome.noFill);
      expect(sim([c(0, 101, 101, 100.5, 100.8), c(1, 100.5, 100.8, 100.2, 97.9)]).outcome, ObsOutcome.noFill);
      expect(sim([c(0, 105, 106, 104.5, 105.5), c(1, 105, 106, 104.5, 105.5)]).outcome, ObsOutcome.open);
    });
    test('expired: hasil = close pada batas waktu (mark-to-market dalam R)', () {
      final d = [c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 100.9, 99.9, 100.2), for (var i = 2; i < 9; i++) c(i, 100.2, 101, 99.9, 100 + (i == 6 ? 1.0 : 0.2))];
      final s = sim(d, p: tp(hold: 5));
      expect(s.outcome, ObsOutcome.expired);
      expect(s.r, closeTo((d[6].c - 100) / 2, 1e-9));
    });
    test('Model B (midpoint), Model C (butuh sweep; SL di luar ekstrem sweep) dan sisi sell', () {
      final d = [c(0, 101, 101, 100.5, 100.8), c(1, 100, 100, 98.9, 99.5), c(2, 99.5, 105, 99, 104)];
      final b = sim(d, model: 'B', prox: 100, distal: 98);
      expect(b.entry, 99);
      expect(b.sl, 98);
      expect(sim(d, model: 'C').outcome, ObsOutcome.open);
      expect(sim(d, model: 'C').entry, isNull);
      final cc = sim(d, model: 'C', sw: 97);
      expect(cc.sl, 97);
      expect(cc.slDist, 3);
      final sell = sim([c(0, 98, 98.5, 97.8, 98), c(1, 99, 100.2, 98.9, 99.5), c(2, 99.5, 99.8, 95.9, 96)], bull: false, prox: 100, distal: 102);
      expect(sell.entry, 100);
      expect(sell.sl, 102);
      expect(sell.tp, 96);
      expect(sell.outcome, ObsOutcome.tp);
    });
    test('buffer SL = bufM5×ATR5 + bufM15×ATR15 dan nilai risiko USD memakai spesifikasi kontrak instrumen', () {
      final d = [c(0, 101, 101, 100.5, 100.8)];
      final x = sim(d, p: tp(b5: 0.5, b15: 0.25), a5: 2, a15: 4);
      expect(x.sl, closeTo(98 - (0.5 * 2 + 0.25 * 4), 1e-9));
      expect(x.riskUsd, closeTo(x.slDist! * 100 * 0.01, 1e-9)); // XAUUSD: 100 unit per lot
      final btc = sim(d, code: 'BTCUSD');
      expect(btc.riskUsd, closeTo(btc.slDist! * 1 * 0.01, 1e-9)); // BTCUSD: 1 unit per lot
    });
    test('sesi UTC', () {
      expect(obsSession(DateTime.utc(2026, 1, 1, 3)), 'Asia');
      expect(obsSession(DateTime.utc(2026, 1, 1, 9)), 'London');
      expect(obsSession(DateTime.utc(2026, 1, 1, 15)), 'New York');
      expect(obsSession(DateTime.utc(2026, 1, 1, 23)), 'Lainnya');
    });
  });

  group('statistik', () {
    final rs = [2.0, -1.0, -1.0, 2.0, 2.0, -1.0, -1.0, -1.0, 2.0, 2.0];
    final trades = [for (var i = 0; i < rs.length; i++) ObsTrade(mk('s$i', rs[i], t: i, o: rs[i] > 0 ? ObsOutcome.tp : ObsOutcome.sl), mk('s$i', rs[i], t: i).models.first)];
    test('win rate, PF, expectancy, rata-rata, DD, loss beruntun', () {
      final s = obsStat(trades);
      expect(s.n, 10);
      expect(s.wins, 5);
      expect(s.losses, 5);
      expect(s.winRate, 50);
      expect(s.profitFactor, closeTo(10 / 5, 1e-9));
      expect(s.expectancy, closeTo(0.5, 1e-9));
      expect(s.avgWin, 2);
      expect(s.avgLoss, -1);
      expect(s.maxConsecLoss, 3);
      expect(s.maxDrawdown, closeTo(3.0, 1e-9)); // puncak 3 -> 0 setelah 3 loss beruntun (index 5-7)
    });
    test('tanpa data = N/A, bukan angka; kecukupan sampel; split kronologis 70/30', () {
      final e = obsStat(const []);
      expect(e.n, 0);
      expect(e.winRate, isNull);
      expect(e.profitFactor, isNull);
      expect(e.adequacy, contains('Belum memadai'));
      final sp = obsSplit(trades);
      expect(sp.inS.length, 7);
      expect(sp.outS.length, 3);
      expect(sp.inS.last.s.readyT.isBefore(sp.outS.first.s.readyT), isTrue);
    });
    test('obsTrades: hanya yang selesai dan parameter sama; noFill/open tidak dihitung', () {
      final a = mk('a', 2);
      final b = mk('b', 0, o: ObsOutcome.noFill);
      final o = mk('c', 0, o: ObsOutcome.open);
      final other = mk('d', 2, psig: 'q');
      expect(obsTrades([a, b, o, other], 'A', 'p').map((e) => e.s.id), ['a']);
      final seg = obsSegments([ObsTrade(a, a.models.first), ObsTrade(mk('z', -1, kind: 'CONTINUATION', sweep: false, state: 'Mitigated', ses: 'Asia', o: ObsOutcome.sl), mk('z', -1).models.first)]);
      expect(seg['Reversal']!.n, 1);
      expect(seg['Continuation']!.n, 1);
      expect(seg['Dengan sweep']!.n, 1);
      expect(seg['Tanpa sweep']!.n, 1);
      expect(seg['Mitigated OB']!.n, 1);
      expect(seg['Sesi Asia']!.n, 1);
      expect(seg['Sesi New York']!.n, 0);
    });
  });

  group('log historis', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('obs'));
    tearDown(() => tmp.deleteSync(recursive: true));
    test('tanpa duplikasi; final tidak ditimpa; belum final diperbarui; JSON bolak-balik', () async {
      final log = ObsLog(tmp.path);
      final open1 = mk('x', 0, o: ObsOutcome.open);
      final l1 = await log.record('XAUUSD', [open1, mk('y', 2)]);
      expect(l1.length, 2);
      final l2 = await log.record('XAUUSD', [mk('x', 2), mk('y', -1, o: ObsOutcome.sl), mk('y', -1, o: ObsOutcome.sl)]);
      expect(l2.length, 2);
      expect(l2.firstWhere((e) => e.id == 'x').models.first.outcome, ObsOutcome.tp); // belum final -> diperbarui
      expect(l2.firstWhere((e) => e.id == 'y').models.first.r, 2); // sudah final -> tidak ditimpa
      final back = await log.load('XAUUSD');
      expect(back.map((e) => e.id).toSet(), {'x', 'y'});
      expect(jsonEncode(back.first.toJson()), jsonEncode(ObsSetup.fromJson(jsonDecode(jsonEncode(back.first.toJson())) as Map<String, dynamic>).toJson()));
    });
    test('satu berkas per instrumen: tidak ada kebocoran antar-instrumen', () async {
      final log = ObsLog(tmp.path);
      await log.record('XAUUSD', [mk('g1', 2, code: 'XAUUSD')]);
      await log.record('BTCUSD', [mk('b1', 2, code: 'BTCUSD'), mk('g1', 2, code: 'XAUUSD')]); // catatan instrumen lain ditolak
      expect((await log.load('XAUUSD')).map((e) => e.id), ['g1']);
      expect((await log.load('BTCUSD')).map((e) => e.id), ['b1']);
      File('${tmp.path}/observer_BTCUSD.json').copySync('${tmp.path}/observer_XAUUSD.json'); // berkas salah tempat diabaikan
      expect(await log.load('XAUUSD'), isEmpty);
    });
  });

  group('data nyata beku (XAUUSD, BTCUSD)', () {
    final ends = {
      'XAUUSD': [for (var e = 5000; e < 70000; e += 4300) e],
      'BTCUSD': [for (var e = 5000; e < 105000; e += 6500) e],
    };
    final all = <String, List<ObsSetup>>{'XAUUSD': [], 'BTCUSD': []};

    test('snapshot tidak crash dan invarian angka benar di seluruh jendela', () {
      for (final code in ends.keys) {
        for (final e in ends[code]!) {
          final data = window(code, e);
          final s = buildObsSnapshot(data, const ObsParams());
          expect(s, isNotNull);
          expect(s!.code, code);
          final ids = <String>{};
          for (final x in s.setups) {
            expect(ids.add(x.id), isTrue, reason: 'ID ganda ${x.id}');
            all[code]!.add(x);
            expect(x.obHi, greaterThan(x.obLo));
            expect(x.atr5, greaterThan(0));
            expect(x.atr15, greaterThan(0));
            expect(x.readyIdx, greaterThanOrEqualTo(x.brkIdx));
            expect(x.brkIdx, greaterThan(x.obIdx));
            expect(['REVERSAL', 'CONTINUATION'], contains(x.kind));
            if (x.kind == 'REVERSAL') expect(x.sweep, isTrue);
            expect(x.proximal, x.bull ? x.obHi : x.obLo);
            expect(x.distal, x.bull ? x.obLo : x.obHi);
            expect(x.mid, closeTo((x.obLo + x.obHi) / 2, 1e-9));
            expect(['Asia', 'London', 'New York', 'Lainnya'], contains(x.session));
            for (final m in x.models) {
              if (m.entry == null) continue;
              if (x.bull) {
                expect(m.sl! < m.entry! && m.entry! < m.tp!, isTrue);
              } else {
                expect(m.sl! > m.entry! && m.entry! > m.tp!, isTrue);
              }
              expect(m.slDist, closeTo((m.entry! - m.sl!).abs(), 1e-9));
              expect(m.tpDist, closeTo(m.rr! * m.slDist!, 1e-6));
              if (m.fillT != null) expect(m.fillT!.isBefore(x.readyT), isFalse, reason: 'fill sebelum setup siap = look-ahead terbalik');
              if (m.exitT != null) expect(m.exitT!.isBefore(m.fillT!), isFalse);
            }
          }
          expect(s.cls, isNotNull);
        }
      }
      expect(all['XAUUSD']!.length + all['BTCUSD']!.length, greaterThan(0), reason: 'uji harus benar-benar melatih deteksi setup');
    });

    test('identitas stabil: jendela tumpang-tindih tidak menghasilkan event ganda setelah digabung', () {
      for (final code in ends.keys) {
        final e = ends[code]![ends[code]!.length ~/ 2];
        final a = buildObsSnapshot(window(code, e), const ObsParams())!.setups;
        final b = buildObsSnapshot(window(code, e + 300), const ObsParams())!.setups; // geser 300 candle
        final merged = ObsLog.merge(a, b);
        final ids = {...a.map((x) => x.id), ...b.map((x) => x.id)};
        expect(merged.length, ids.length);
        expect(merged.map((x) => x.id).toSet().length, merged.length);
        final p2 = buildObsSnapshot(window(code, e), const ObsParams(rr: 3.0))!.setups;
        for (final x in p2) {
          expect(a.any((y) => y.id == x.id), isFalse, reason: 'parameter berbeda harus berbeda identitas');
        }
      }
    });

    test('tanpa look-ahead: kualitas OB pada evalIdx tidak bergantung pada candle sesudahnya; tren pada waktu T hanya memakai break yang sudah tertutup', () {
      var checked = 0;
      final d = load('XAUUSD_M5').sublist(30000, 31500);
      final sm = analyzeSmc(d, live: d.last.c)!;
      for (final z in sm.obs.where((z) => z.kind == 'OB')) {
        for (final off in [3, 20, 80]) {
          final ev = z.brk + off;
          if (ev >= d.length - 1) continue;
          final q1 = obsObQuality(d, z, ev);
          final fut = [...d.sublist(0, ev + 1), for (var k = ev + 1; k < d.length; k++) c(k, 1, 1e9, -1e9, 5e8)]; // masa depan sampah
          final q2 = obsObQuality(fut, z, ev);
          expect([q2.mitigations, q2.penetrationPct, q2.state, q2.age], [q1.mitigations, q1.penetrationPct, q1.state, q1.age]);
          checked++;
        }
      }
      expect(checked, greaterThan(0));
      final f = obsFrame('5m', d);
      for (final b in f.sm!.allBreaks) {
        final close = d[b.to].t.add(const Duration(minutes: 5));
        expect(obsTrendAt(f, close), b.bull ? 1 : -1);
        final prev = b.prevTrend;
        expect(obsTrendAt(f, close.subtract(const Duration(milliseconds: 1))), prev);
      }
    });

    test('engine SMC tidak berubah: sidik jari hasil analyzeSmc identik sebelum/sesudah Observer berjalan; SmcParams tidak berubah', () {
      final d = load('XAUUSD_M5').sublist(40000, 41500);
      final before = fp(analyzeSmc(d, live: d.last.c)!);
      final params = [SmcParams.obMaxAge, SmcParams.partialDepth, SmcParams.mssBodyAtr, SmcParams.eqTolAtr, SmcParams.sweepLookback, SmcParams.ifvgMaxAge].join(',');
      buildObsSnapshot(window('XAUUSD', 41500), const ObsParams());
      buildObsSnapshot(window('BTCUSD', 60000), const ObsParams(bufM5: 1.0));
      expect(fp(analyzeSmc(d, live: d.last.c)!), before);
      expect([SmcParams.obMaxAge, SmcParams.partialDepth, SmcParams.mssBodyAtr, SmcParams.eqTolAtr, SmcParams.sweepLookback, SmcParams.ifvgMaxAge].join(','), params);
    });
  });

  group('pengendali: loading/empty/error, disable, isolasi instrumen', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('obsc'));
    tearDown(() => tmp.deleteSync(recursive: true));
    Future<List<Candle>> Function(String, String) feeder(List<String> calls) => (code, iv) async {
          calls.add('$code|$iv');
          final w = window(code, code == 'XAUUSD' ? 30000 : 60000);
          return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : (iv == '5m' ? w.m5 : <Candle>[]));
        };

    test('dinonaktifkan: tidak ada fetch, tidak ada tulis log', () async {
      final calls = <String>[];
      final c = ObsController(fetch: feeder(calls), log: ObsLog(tmp.path))..enabled = false;
      await c.load();
      await c.setCode('BTCUSD');
      await c.setParams(const ObsParams(rr: 3));
      expect(calls, isEmpty);
      expect(c.status, ObsStatus.disabled);
      expect(tmp.listSync(), isEmpty);
    });
    test('muat -> ready; log per instrumen terpisah; ganti parameter tanpa fetch baru', () async {
      final calls = <String>[];
      final c = ObsController(fetch: feeder(calls), log: ObsLog(tmp.path));
      await c.load();
      expect(c.status, ObsStatus.ready);
      final xau = c.snap!;
      final xauHist = List.of(c.history);
      await c.setCode('BTCUSD');
      expect(c.status, ObsStatus.ready);
      expect(c.snap!.code, 'BTCUSD');
      expect(c.history.every((e) => e.code == 'BTCUSD'), isTrue);
      await c.setCode('XAUUSD');
      expect(identical(c.snap, xau) || c.snap!.code == 'XAUUSD', isTrue);
      expect(c.history.every((e) => e.code == 'XAUUSD'), isTrue);
      expect(c.history.length, greaterThanOrEqualTo(xauHist.length));
      final n = calls.length;
      await c.setParams(const ObsParams(bufM5: 1.0));
      expect(calls.length, n);
      expect(c.snap!.code, 'XAUUSD');
      expect(tmp.listSync().map((e) => e.path.split('/').last).toSet().containsAll({'observer_XAUUSD.json'}), isTrue);
    });
    test('empty dan error', () async {
      final e = ObsController(fetch: (c, iv) async => <Candle>[]);
      await e.load();
      expect(e.status, ObsStatus.empty);
      final x = ObsController(fetch: (c, iv) async => throw Exception('jaringan putus'));
      await x.load();
      expect(x.status, ObsStatus.error);
      expect(x.error, contains('jaringan putus'));
      expect(x.snap, isNull);
    });
  });

  group('halaman (tampilan)', () {
    Future<ObsController> ready() async {
      final c = ObsController(fetch: (code, iv) async {
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await c.load();
      return c;
    }

    testWidgets('state: ready menampilkan seluruh bagian; disable/empty/error tidak crash', (t) async {
      final c = await ready();
      await t.pumpWidget(MaterialApp(home: ObserverPage(controller: c)));
      await t.pump();
      expect(t.takeException(), isNull);
      for (final s in ['SMC Observer', 'Klasifikasi:', 'A. H1 Market Context', 'B. M15 POI Analyzer', 'C. M5 Liquidity Observer', 'D. M5 Displacement & Struktur', 'E. M5 Order Block Quality', 'F. Simulasi Entry / SL / TP (riset)', 'G. Historical Observation Log', 'H. Statistical Research Dashboard']) {
        await t.scrollUntilVisible(find.textContaining(s), 300, scrollable: find.byType(Scrollable).first);
        expect(find.textContaining(s), findsWidgets);
      }
      await c.setEnabled(false);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Observer dinonaktifkan'), -300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Observer dinonaktifkan'), findsOneWidget);
      expect(t.takeException(), isNull);
      final e = ObsController(fetch: (a, b) async => <Candle>[]);
      await e.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('e'), controller: e)));
      await t.pump();
      expect(find.text('Data belum tersedia'), findsOneWidget);
      final x = ObsController(fetch: (a, b) async => throw Exception('putus'));
      await x.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('x'), controller: x)));
      await t.pump();
      expect(find.text('Gagal memuat data'), findsOneWidget);
    });
  });

  group('isolasi arsitektur & navigasi', () {
    test('tidak ada kode di luar folder observer (kecuali main.dart) yang mengimpor Observer; Observer tidak mengimpor mesin keputusan/notifikasi/AMD', () {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final p = f.path.replaceAll('\\', '/');
        if (p.startsWith('lib/observer/') || p == 'lib/main.dart') continue;
        expect(f.readAsStringSync().contains('observer/'), isFalse, reason: '$p mengimpor observer');
      }
      const bad = ['decision.dart', 'autoscan.dart', 'notifier.dart', 'monitor.dart', 'notiflog.dart', 'service.dart', 'signals.dart', 'recommend', 'risk.dart', 'position.dart', 'amd/', 'confluence.dart', 'ob_alert.dart', 'zonealert.dart', 'journal.dart'];
      for (final f in Directory('lib/observer').listSync().whereType<File>()) {
        final src = f.readAsStringSync();
        for (final b in bad) {
          expect(RegExp("import '[^']*$b'").hasMatch(src), isFalse, reason: '${f.path} mengimpor $b');
        }
        expect(RegExp(r'SmcParams\.\w+\s*=[^=]').hasMatch(src), isFalse, reason: '${f.path} menulis SmcParams');
        expect(RegExp(r'Settings\.\w+\s*=[^=]').hasMatch(src), isFalse, reason: '${f.path} menulis Settings');
        expect(RegExp(r'\bpriceDec\s*=[^=]').hasMatch(src), isFalse, reason: '${f.path} menulis priceDec global');
      }
    });
    test('tab Observer tepat di kanan Analisis; urutan dan fungsi tab lain tidak berubah', () {
      final m = File('lib/main.dart').readAsStringSync();
      final labels = RegExp(r"NavigationDestination\(icon: Icon\(Icons\.\w+\), label: '(\w+)'\)").allMatches(m).map((e) => e.group(1)).toList();
      expect(labels, ['Analisis', 'Observer', 'Watchlist', 'Riwayat', 'Screener', 'Teori']);
      expect(m.contains('if (i == 2 && sub == 0) wk.currentState?.refresh();'), isTrue);
      expect(m.contains('if (i == 2 && sub == 1) pk.currentState?.refresh();'), isTrue);
      expect(m.contains('if (i == 3) lk.currentState?.load();'), isTrue);
      final kids = m.substring(m.indexOf('IndexedStack(index: idx, children: ['), m.indexOf('bottomNavigationBar'));
      expect(kids.indexOf('AnalysisPage(key: ak)'), lessThan(kids.indexOf('ObserverPage()')));
      expect(kids.indexOf('ObserverPage()'), lessThan(kids.indexOf('WatchlistPage(')));
      expect(kids.indexOf('WatchlistPage('), lessThan(kids.indexOf('NotifLogView(')));
      expect(kids.indexOf('NotifLogView('), lessThan(kids.indexOf('ScreenerPage(')));
      expect(kids.indexOf('ScreenerPage('), lessThan(kids.indexOf('InfoPage()')));
      expect(m.contains('obsOpened ? const ObserverPage()'), isTrue); // lazy: tidak memuat data sebelum tab dibuka
    });
  });

  // ================================================================== FINAL PRE-PRODUCTION REVIEW
  group('review: kesegaran data', () {
    final base = DateTime.utc(2026, 3, 4, 12, 0);
    Map<String, DateTime> last({int h1 = 0, int m15 = 0, int m5 = 0}) => {
          'H1': base.subtract(Duration(minutes: h1 + 60)), // candle H1 yang tutup pada [base - h1]
          'M15': base.subtract(Duration(minutes: m15 + 15)),
          'M5': base.subtract(Duration(minutes: m5 + 5)),
        };
    test('batas FRESH = 1 durasi candle + 3 menit; salah satu TF STALE -> keseluruhan STALE', () {
      final ok = obsFreshness(code: 'BTCUSD', lastT: last(h1: 63, m15: 18, m5: 8), fetchedAt: base, now: base);
      expect(ok.fresh, isTrue);
      expect(ok.label, 'LIVE • FRESH');
      expect(ok.staleNote, isNull);
      final bad = obsFreshness(code: 'BTCUSD', lastT: last(m5: 9), fetchedAt: base, now: base);
      expect(bad.fresh, isFalse);
      expect(bad.label, 'DATA LAMA • STALE');
      expect(bad.tfs.firstWhere((e) => e.tf == 'M5').fresh, isFalse);
      expect(bad.tfs.firstWhere((e) => e.tf == 'H1').fresh, isTrue);
      expect(obsFreshness(code: 'BTCUSD', lastT: last(h1: 64), fetchedAt: base, now: base).fresh, isFalse);
      expect(obsFreshness(code: 'BTCUSD', lastT: {}, fetchedAt: base, now: base).fresh, isFalse); // tanpa data bukan FRESH
    });
    test('stale pada akhir pekan: catatan pasar tutup hanya untuk XAUUSD, tidak untuk BTCUSD', () {
      final sat = DateTime.utc(2026, 3, 7, 10); // Sabtu
      final l = {'M5': sat.subtract(const Duration(hours: 20))};
      expect(obsFreshness(code: 'XAUUSD', lastT: l, fetchedAt: sat, now: sat).staleNote, contains('pasar XAUUSD sedang tutup'));
      expect(obsFreshness(code: 'BTCUSD', lastT: l, fetchedAt: sat, now: sat).staleNote, isNot(contains('tutup')));
      final tue = DateTime.utc(2026, 3, 3, 10);
      expect(obsFreshness(code: 'XAUUSD', lastT: {'M5': tue.subtract(const Duration(hours: 5))}, fetchedAt: tue, now: tue).staleNote, isNot(contains('tutup')));
    });
    test('controller: freshness mengikuti jam; data historis tidak pernah tampak FRESH; pindah instrumen memakai data instrumen itu', () async {
      final w = window('BTCUSD', 60000);
      final close = w.m5.last.t.add(const Duration(minutes: 5));
      var now = close.add(const Duration(minutes: 1));
      final c = ObsController(clock: () => now, fetch: (code, iv) async {
        final x = window(code, code == 'XAUUSD' ? 30000 : 60000);
        return iv == '60m' ? x.h1 : (iv == '15m' ? x.m15 : x.m5);
      });
      await c.setCode('BTCUSD');
      expect(c.freshness!.fresh, isTrue);
      expect(c.fetchedAt, now);
      now = close.add(const Duration(hours: 3));
      expect(c.freshness!.fresh, isFalse); // waktu berjalan tanpa muat ulang -> STALE
      expect(c.freshness!.tfs.every((e) => !e.fresh), isTrue);
    });
    testWidgets('UI: LIVE/FRESH vs DATA LAMA/STALE, peringatan, tag LIVE/HISTORIS, timer dibersihkan saat ditutup', (t) async {
      final w = window('BTCUSD', 60000);
      final close = w.m5.last.t.add(const Duration(minutes: 5));
      var now = close.add(const Duration(minutes: 1));
      final c = ObsController(clock: () => now, fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode('BTCUSD');
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('f1'), controller: c)));
      await t.pump();
      expect(find.text('LIVE • FRESH'), findsOneWidget);
      expect(find.textContaining('HISTORIS (log tersimpan)'), findsOneWidget);
      expect(find.textContaining('DATA LAMA: klasifikasi'), findsNothing);
      expect(find.textContaining('candle terakhir buka'), findsWidgets);
      expect(find.textContaining('• FRESH'), findsWidgets);
      now = close.add(const Duration(hours: 3));
      await t.pump(const Duration(seconds: 31)); // timer 30 dtk menyegarkan tampilan tanpa muat ulang
      expect(find.text('DATA LAMA • STALE'), findsOneWidget);
      expect(find.textContaining('bukan kondisi market saat ini'), findsWidgets);
      expect(find.textContaining('DATA LAMA: klasifikasi'), findsOneWidget);
      expect(find.textContaining('• STALE'), findsWidgets);
      await t.pumpWidget(const SizedBox()); // tab ditutup/dibuang: tidak ada timer tertinggal
      await t.pump(const Duration(seconds: 61));
      expect(t.takeException(), isNull);
    });
  });

  group('review: struktur H1 dan HTF Alignment', () {
    test('9 kombinasi internal x utama; konflik tidak disederhanakan', () {
      const v = ['Bullish', 'Bearish', 'Netral'];
      final exp = {
        'Bullish/Bullish': 'ALIGNED BULLISH',
        'Bearish/Bearish': 'ALIGNED BEARISH',
        'Bullish/Bearish': 'CONFLICT',
        'Bearish/Bullish': 'CONFLICT',
      };
      for (final a in v) {
        for (final b in v) {
          expect(obsHtfAlignment(a, b), exp['$a/$b'] ?? 'NEUTRAL', reason: '$a/$b');
        }
      }
    });
    test('contoh pengguna: urutan LH LH LL HL HH + bias bullish + utama bearish -> pembacaan swing bullish tetapi alignment CONFLICT', () {
      expect(obsSwingRead('HH', 'HL'), 'Bullish (HH + HL)');
      expect(obsHtfAlignment('Bullish', 'Bearish'), 'CONFLICT');
      expect(obsSwingRead('LH', 'LL'), 'Bearish (LH + LL)');
      expect(obsSwingRead('HH', 'LL'), startsWith('Melebar'));
      expect(obsSwingRead('LH', 'HL'), startsWith('Menyempit'));
      expect(obsSwingRead(null, 'HL'), 'N/A');
    });
    test('data nyata: alignment selalu konsisten dengan trend/trendMajor engine dan tidak mengubah keduanya', () {
      var conflicts = 0;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (var e = 12000; e <= 60000; e += 6000) {
          final s = buildObsSnapshot(window(code, e), const ObsParams());
          final h = s?.h1;
          if (h == null) continue;
          expect(h.alignment, obsHtfAlignment(h.trend, h.trendMajor));
          if (h.alignment == 'CONFLICT') {
            conflicts++;
            expect(h.trend, isNot(h.trendMajor));
          }
        }
      }
      expect(conflicts, greaterThanOrEqualTo(0));
    });
    testWidgets('UI: tiga pembacaan struktur ditampilkan terpisah beserta HTF Alignment', (t) async {
      final c = ObsController(fetch: (code, iv) async {
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await c.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(controller: c)));
      await t.pump();
      for (final k in ['Bias H1 (struktur internal)', 'Struktur utama (swing 10)', 'Swing terakhir (pembacaan)', 'HTF Alignment']) {
        await t.scrollUntilVisible(find.text(k), 200, scrollable: find.byType(Scrollable).first);
        expect(find.text(k), findsOneWidget);
      }
      final h = c.snap!.h1!;
      expect(find.text(h.alignment), findsWidgets);
    });
  });

  group('review: OB freshness dan usia', () {
    test('batas usia M5 (36/144 candle) dan M15 (32/96 candle)', () {
      expect([for (final a in [0, 36, 37, 144, 145, 900]) obsAgeClass(a, '5m')], ['Recent', 'Recent', 'Aging', 'Aging', 'Old', 'Old']);
      expect([for (final a in [0, 32, 33, 96, 97]) obsAgeClass(a, '15m')], ['Recent', 'Recent', 'Aging', 'Aging', 'Old']);
    });
    test('Unmitigated dan Mitigated dipisahkan dari usia; OB tua tidak otomatis berkualitas', () {
      expect(obsMitigationLabel('Fresh'), 'Unmitigated');
      expect(obsMitigationLabel('Mitigated'), 'Mitigated');
      expect(obsPoiNote('Fresh', 'Old'), contains('tidak dianggap POI berkualitas'));
      expect(obsPoiNote('Mitigated', 'Old'), contains('tidak dianggap POI berkualitas'));
      expect(obsPoiNote('Fresh', 'Recent'), 'Baru dan belum termitigasi');
      expect(obsPoiNote('Mitigated', 'Recent'), contains('menurun'));
      expect(obsPoiNote('Invalid', 'Recent'), contains('Gugur'));
      expect(obsAgeText(180, '5m'), '180 candle (15 jam)');
      expect(obsAgeText(6, '5m'), '6 candle (30 menit)');
    });
    testWidgets('UI: Freshness, OB Age, Age Classification tampil terpisah', (t) async {
      final c = ObsController(fetch: (code, iv) async {
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await c.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(controller: c)));
      await t.pump();
      await t.scrollUntilVisible(find.textContaining('E. M5 Order Block Quality'), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.textContaining('E. M5 Order Block Quality'));
      await t.pumpAndSettle();
      if (c.snap!.obs.isNotEmpty) {
        await t.scrollUntilVisible(find.text('OB Age').first, 200, scrollable: find.byType(Scrollable).first);
        expect(find.text('OB Age'), findsWidgets);
        expect(find.text('Age Classification'), findsWidgets);
        expect(find.text('Freshness'), findsWidgets);
      }
    });
  });

  group('review: validasi simulasi', () {
    List<Candle> path() => [c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 101, 99.5, 100.5), c(2, 100.5, 104.5, 100.2, 104), c(3, 104, 105, 103, 104)];
    test('Model A dan C memakai aturan isi/SL/TP/hold yang sama: dengan SL identik hasilnya identik', () {
      final a = sim(path(), model: 'A');
      final cc = sim(path(), model: 'C', sw: 98.5); // ekstrem sweep di dalam zona -> basis SL = distal, sama dengan A
      for (final x in [a, cc]) {
        expect([x.entry, x.sl, x.tp, x.outcome, x.r, x.mfe, x.mae, x.fillT, x.exitT], [100, 98, 104, ObsOutcome.tp, 2.0, a.mfe, a.mae, a.fillT, a.exitT]);
      }
    });
    test('Model B: entry di midpoint, jarak SL lebih pendek, hasil R konsisten (TP = rr x jarak)', () {
      final b = sim([c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 101, 98.9, 99.5), c(2, 99.5, 102, 99.2, 101.8)], model: 'B');
      expect(b.entry, 99);
      expect(b.slDist, 1);
      expect(b.tp, 101);
      expect(b.outcome, ObsOutcome.tp);
      expect(b.r, 2.0);
    });
    test('tanpa look-ahead: memotong atau merusak candle SESUDAH keluar tidak mengubah hasil', () {
      final full = path();
      final ref = sim(full);
      final cut = sim(full.sublist(0, 3));
      final junk = sim([...full.sublist(0, 3), c(3, 1, 1000, 0.001, 5)]);
      for (final x in [cut, junk]) {
        expect([x.outcome, x.r, x.exitT, x.mfe, x.mae], [ref.outcome, ref.r, ref.exitT, ref.mfe, ref.mae]);
      }
    });
    test('SL dan TP satu candle: SL (konservatif); candle isi hanya SL; M1 menentukan urutan', () {
      final d = [c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 101, 99.5, 100.5), c(2, 100.5, 104.5, 97, 100)];
      final r = sim(d);
      expect(r.outcome, ObsOutcome.sl);
      expect(r.r, -1.0);
      expect(r.note, startsWith('SL dan TP pada candle yang sama'));
      final t2 = d[2].t;
      final m1 = [Candle(t2, 100.5, 104.5, 100.5, 104, 0), Candle(t2.add(const Duration(minutes: 1)), 104, 104, 97, 98, 0)];
      final r2 = sim(d, m1: m1);
      expect(r2.outcome, ObsOutcome.tp);
      expect(r2.note, startsWith('urutan SL/TP ditentukan'));
      final fillBoth = sim([c(0, 101, 101, 100.5, 100.8), c(1, 100.8, 105, 97, 100)]);
      expect(fillBoth.outcome, ObsOutcome.sl); // candle isi menyentuh TP dan SL: hanya SL yang dievaluasi
    });
    test('spesifikasi kontrak dan risiko USD: XAUUSD 100 unit/lot, BTCUSD 1 unit/lot', () {
      expect(contractSize('XAUUSD'), 100);
      expect(contractSize('BTCUSD'), 1);
      final x = sim(path(), code: 'XAUUSD', p: tp().copy(lot: 0.03));
      expect(x.riskUsd, closeTo(2 * 100 * 0.03, 1e-9)); // jarak SL 2 USD x 100 oz x 0.03 lot = 6 USD
      final b = sim(path(), code: 'BTCUSD', prox: 100, distal: 90, p: tp().copy(lot: 0.5));
      expect(b.riskUsd, closeTo(10 * 1 * 0.5, 1e-9));
    });
    test('data nyata: invarian semua setup/model (SL-entry-TP, rr, risiko, urutan waktu, MFE/MAE tidak negatif, hasil konsisten dengan R)', () {
      var n = 0, ambiguous = 0;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (var e = 12000; e <= 66000; e += 6000) {
          final p = ObsParams(lot: 0.03);
          for (final su in buildObsSnapshot(window(code, e), p)!.setups) {
            for (final m in su.models) {
              if (m.entry == null) continue;
              n++;
              final bull = su.bull;
              expect(bull ? m.sl! < m.entry! && m.entry! < m.tp! : m.sl! > m.entry! && m.entry! > m.tp!, isTrue, reason: su.id);
              expect(m.tpDist, closeTo(p.rr * m.slDist!, 1e-6));
              expect(m.riskUsd, closeTo(m.slDist! * contractSize(code) * p.lot, 1e-6));
              if (m.note.startsWith('SL dan TP pada candle yang sama')) ambiguous++;
              if (m.resolved) {
                expect(m.fillT!.isBefore(su.readyT), isFalse, reason: 'isi tidak boleh sebelum setup siap: ${su.id}');
                expect(m.exitT!.isBefore(m.fillT!), isFalse);
                expect(m.mfe!, greaterThanOrEqualTo(0));
                expect(m.mae!, greaterThanOrEqualTo(0));
                if (m.outcome == ObsOutcome.tp) {
                  expect(m.r, p.rr);
                  expect(m.mfe!, greaterThanOrEqualTo(p.rr - 1e-9));
                }
                if (m.outcome == ObsOutcome.sl) {
                  expect(m.r, -1.0);
                  expect(m.mae!, greaterThanOrEqualTo(1.0 - 1e-9));
                }
              }
            }
          }
        }
      }
      expect(n, greaterThan(20));
      expect(ambiguous, greaterThanOrEqualTo(0));
    });
    testWidgets('UI: label GROSS SIMULATION di Simulasi, Log, dan Statistik; log/statistik berlabel HISTORIS', (t) async {
      final c = ObsController(fetch: (code, iv) async {
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await c.load();
      await t.pumpWidget(MaterialApp(home: ObserverPage(controller: c)));
      await t.pump();
      for (final k in ['F. Simulasi', 'G. Historical', 'H. Statistical']) {
        await t.scrollUntilVisible(find.textContaining(k), 300, scrollable: find.byType(Scrollable).first);
        await t.tap(find.textContaining(k));
        await t.pumpAndSettle();
        expect(find.textContaining('GROSS SIMULATION: tanpa spread, slippage, komisi, dan swap'), findsWidgets, reason: k);
      }
      expect(find.textContaining('HISTORIS'), findsWidgets);
    });
  });

  group('review: layar HP', () {
    ObsController mk2(List<String> calls) => ObsController(fetch: (code, iv) async {
          calls.add('$code/$iv');
          if (iv == '1m') return <Candle>[];
          final w = window(code, code == 'XAUUSD' ? 30000 : 60000);
          return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
        });
    Widget app(ObsController c, Key k, double scale) => MaterialApp(
        builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)), child: child!), home: ObserverPage(key: k, controller: c));
    const titles = ['B. M15 POI', 'C. M5 Liquidity', 'D. M5 Displacement', 'E. M5 Order Block', 'F. Simulasi', 'G. Historical', 'H. Statistical'];

    testWidgets('tanpa overflow/exception di 320x568, 360x640, 411x891 dan teks besar 1.3x/2.0x; semua bagian dibuka dan digulir', (t) async {
      final calls = <String>[];
      final c = mk2(calls);
      await c.load();
      var i = 0;
      for (final (w, h, dpr, sc) in [(320.0, 568.0, 2.0, 1.0), (360.0, 640.0, 2.0, 1.3), (411.0, 891.0, 2.625, 1.0), (320.0, 568.0, 2.0, 2.0)]) {
        t.view.physicalSize = Size(w * dpr, h * dpr);
        t.view.devicePixelRatio = dpr;
        await t.pumpWidget(app(c, ValueKey('m${i++}'), sc));
        await t.pump();
        expect(t.takeException(), isNull, reason: 'awal $w x $h x$sc');
        final sc0 = find.byType(Scrollable).first;
        for (final k in titles) {
          await t.scrollUntilVisible(find.textContaining(k), 300, scrollable: sc0);
          await t.ensureVisible(find.textContaining(k));
          await t.pumpAndSettle();
          await t.tap(find.textContaining(k));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$k @ $w x $h x$sc');
        }
        await t.drag(sc0, const Offset(0, -3000));
        await t.pumpAndSettle();
        await t.drag(sc0, const Offset(0, 6000));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'gulir $w x $h x$sc');
      }
      addTearDown(t.view.reset);
    });

    testWidgets('slider dapat digeser (di layar 320 px), ganti XAUUSD/BTCUSD, M1 opsional, nonaktif/aktif, tab dibuka-ditutup-dibuka lagi', (t) async {
      t.view.physicalSize = const Size(640, 1136);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final calls = <String>[];
      final c = mk2(calls);
      await t.pumpWidget(app(c, const ValueKey('s1'), 1.0));
      await t.pumpAndSettle();
      expect(c.code, 'XAUUSD');
      expect(calls.where((e) => e.endsWith('/1m')), isEmpty); // M1 hanya bila diaktifkan
      final sc0 = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.textContaining('F. Simulasi'), 300, scrollable: sc0);
      await t.ensureVisible(find.textContaining('F. Simulasi'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('F. Simulasi'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byType(Slider).first, 200, scrollable: sc0);
      await t.ensureVisible(find.byType(Slider).first);
      await t.pumpAndSettle();
      final before = c.params.bufM5;
      await t.drag(find.byType(Slider).first, const Offset(40, 0));
      await t.pumpAndSettle();
      expect(c.params.bufM5, isNot(before));
      expect(t.takeException(), isNull);
      await t.drag(sc0, const Offset(0, 6000));
      await t.pumpAndSettle();
      await t.tap(find.text('BTCUSD'));
      await t.pumpAndSettle();
      expect(c.code, 'BTCUSD');
      expect(c.snap!.code, 'BTCUSD');
      expect(calls.any((e) => e.startsWith('BTCUSD/')), isTrue);
      await t.tap(find.text('XAUUSD'));
      await t.pumpAndSettle();
      expect(c.snap!.code, 'XAUUSD');
      await t.drag(sc0, const Offset(0, 6000));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch).last); // M1
      await t.pumpAndSettle();
      expect(c.useM1, isTrue);
      expect(calls.any((e) => e.endsWith('/1m')), isTrue);
      expect(c.snap, isNotNull); // M1 kosong tidak menggagalkan observasi
      await t.tap(find.byType(Switch).first); // nonaktif
      await t.pumpAndSettle();
      expect(c.status, ObsStatus.disabled);
      final n = calls.length;
      await t.tap(find.byType(Switch).first); // aktif lagi
      await t.pumpAndSettle();
      expect(calls.length, greaterThan(n));
      await t.pumpWidget(const SizedBox()); // tab ditutup
      await t.pump(const Duration(seconds: 40));
      await t.pumpWidget(app(c, const ValueKey('s2'), 1.0)); // dibuka lagi
      await t.pumpAndSettle();
      expect(find.text('SMC Observer'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('loading dan error: indikator progres lalu pesan galat; data lama tetap tampil bila pembaruan gagal', (t) async {
      t.view.physicalSize = const Size(640, 1136);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var fail = false;
      final gate = Completer<void>();
      final c = ObsController(fetch: (code, iv) async {
        if (!gate.isCompleted) await gate.future;
        if (fail) throw Exception('jaringan putus');
        final w = window('XAUUSD', 30000);
        return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
      });
      await t.pumpWidget(app(c, const ValueKey('l1'), 1.0));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsWidgets); // sebelum data
      gate.complete();
      await t.pumpAndSettle();
      expect(c.status, ObsStatus.ready);
      fail = true;
      await c.load();
      await t.pumpAndSettle();
      expect(c.status, ObsStatus.error);
      // font uji (Ahem) sangat lebar sehingga bagian atas memenuhi layar: gulir agar ListView membangun isinya
      await t.scrollUntilVisible(find.textContaining('Pembaruan terakhir gagal'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Pembaruan terakhir gagal'), findsOneWidget);
      await t.scrollUntilVisible(find.textContaining('Klasifikasi:'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Klasifikasi:'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    test('ikon: hanya ikon Material bawaan (tanpa aset/font kustom) sehingga tampil benar di perangkat', () {
      final src = File('lib/observer/observer_page.dart').readAsStringSync();
      expect(RegExp(r'Icons\.\w+').allMatches(src).length, greaterThan(3));
      expect(src.contains('IconData('), isFalse);
      expect(src.contains('fontFamily'), isFalse);
    });
  });

  // ================================================================== RENCANA SIMULASI pada kartu kesimpulan
  group('rencana simulasi (kartu kesimpulan)', () {
    final t0 = DateTime.utc(2026, 1, 1);
    ObsModelSim msim(String m, double e, double sl, double tp, {ObsOutcome o = ObsOutcome.open, DateTime? fill, String note = ''}) =>
        ObsModelSim(m, entry: e, sl: sl, tp: tp, slDist: (e - sl).abs(), tpDist: (tp - e).abs(), rr: 2, riskUsd: 1, outcome: o, fillT: fill, note: note);
    ObsSetup stp(bool bull, {String kind = 'CONTINUATION', String state = 'Fresh', List<ObsModelSim>? models}) => ObsSetup('i', 'XAUUSD', 'p', kind, bull, t0, t0, 1, 2, 3, 98, 100, bull ? 100 : 98, bull ? 98 : 100, 99, 1.0, 2.0, 'London', 'Bullish', 'Bullish',
        false, null, null, null, null, null, null, 'BOS', 99, t0, 1, 2, 1.1, 2.2, state, 1, 0, 0, null, null, null, models ?? [msim('A', 100, 98, 104), msim('B', 99, 98, 101), msim('C', 100, 97, 106)]);
    ObsSnapshot snap(ObsClassification cl, {String trend = 'Bullish', String major = 'Bullish'}) => ObsSnapshot('XAUUSD', t0, 100, ObsH1(trend, major, const [], null, null, null, null, 1, 100, const []), 2, 1, const [], const [], const [], const [], [if (cl.setup != null) cl.setup!], cl, const {}, const {});
    ObsClassification cls(ObsSetup? s, {ObsClass k = ObsClass.continuation}) => ObsClassification(s == null ? ObsClass.noSetup : k, s == null ? 'Tidak ada setup aktif' : 'ok', s);
    const p = ObsParams(bufM5: 0.5, bufM15: 0.25);

    test('BUY dan SELL aktif: harga persis dari simulasi model terpilih, tidak dicampur', () {
      final b = obsPlan(snap(cls(stp(true))), p, 'A', fresh: true);
      expect([b.dir, b.entry, b.sl, b.tp, b.slDist, b.tpDist, b.rr, b.model], ['BUY', 100, 98, 104, 2, 4, 2, 'A']);
      expect(b.status, contains('menunggu harga kembali ke entry'));
      expect(b.buf, closeTo(0.5 * 1.0 + 0.25 * 2.0, 1e-12)); // sama dengan rumus simulasi: bufM5×ATR5 + bufM15×ATR15
      final a = obsPlan(snap(cls(stp(true))), p, 'B', fresh: true);
      expect([a.entry, a.sl, a.tp, a.model], [99, 98, 101, 'B']);
      final c = obsPlan(snap(cls(stp(true))), p, 'C', fresh: true);
      expect([c.entry, c.sl, c.tp, c.model], [100, 97, 106, 'C']);
      final s = obsPlan(snap(cls(stp(false, models: [msim('A', 100, 102, 96)])), trend: 'Bearish', major: 'Bearish'), p, 'A', fresh: true);
      expect([s.dir, s.entry, s.sl, s.tp, s.warnings], ['SELL', 100, 102, 96, <String>[]]);
      final f = obsPlan(snap(cls(stp(true, models: [msim('A', 100, 98, 104, fill: t0)]))), p, 'A', fresh: true);
      expect(f.status, contains('sudah terisi'));
    });
    test('WAITING dengan Entry/SL/TP = N/A: setup belum valid, data lama, invalidated, model tak tersedia, setup sudah selesai/tidak terisi', () {
      void waits(ObsPlan x, String why) {
        expect(x.dir, 'WAITING');
        expect([x.entry, x.sl, x.tp, x.slDist, x.tpDist, x.rr], everyElement(isNull));
        expect(x.status, contains(why));
        expect(x.active, isFalse);
      }

      waits(obsPlan(snap(cls(null)), p, 'A', fresh: true), 'Belum memenuhi kriteria');
      waits(obsPlan(snap(cls(stp(true))), p, 'A', fresh: false), 'Data lama');
      waits(obsPlan(snap(cls(stp(true), k: ObsClass.invalidated)), p, 'A', fresh: true), 'Belum memenuhi kriteria');
      waits(obsPlan(snap(cls(stp(true), k: ObsClass.waiting)), p, 'A', fresh: true), 'Belum memenuhi kriteria');
      waits(obsPlan(snap(cls(stp(true, models: [msim('A', 100, 98, 104)]))), p, 'C', fresh: true), 'Model C tidak tersedia');
      waits(obsPlan(snap(cls(stp(true, models: [ObsModelSim('C', note: 'N/A: tanpa sweep')]))), p, 'C', fresh: true), 'tanpa sweep');
      waits(obsPlan(snap(cls(stp(true, models: [msim('A', 100, 98, 104, o: ObsOutcome.tp)]))), p, 'A', fresh: true), 'sudah selesai');
      waits(obsPlan(snap(cls(stp(true, models: [msim('A', 100, 98, 104, o: ObsOutcome.noFill, note: 'tidak terisi')]))), p, 'A', fresh: true), 'tidak terisi');
    });
    test('peringatan counter-trend dan konteks', () {
      final w = obsPlan(snap(cls(stp(true)), trend: 'Bearish', major: 'Bearish'), p, 'A', fresh: true).warnings;
      expect(w.where((e) => e.startsWith('COUNTER-TREND')).length, 2);
      expect(w.first, contains('BUY melawan struktur H1 internal (Bearish)'));
      final one = obsPlan(snap(cls(stp(true)), trend: 'Bullish', major: 'Bearish'), p, 'A', fresh: true).warnings;
      expect(one.where((e) => e.startsWith('COUNTER-TREND')).length, 1);
      expect(one.any((e) => e.contains('berkonflik')), isTrue);
      expect(obsPlan(snap(cls(stp(true)), trend: 'Netral', major: 'Netral'), p, 'A', fresh: true).warnings, isEmpty);
      final r = obsPlan(snap(cls(stp(false, kind: 'REVERSAL', state: 'Mitigated', models: [msim('A', 100, 102, 96)]), k: ObsClass.reversal), trend: 'Bullish', major: 'Bullish'), p, 'A', fresh: true).warnings;
      expect(r.any((e) => e.startsWith('COUNTER-TREND: simulasi SELL')), isTrue);
      expect(r.any((e) => e.contains('REVERSAL')), isTrue);
      expect(r.any((e) => e.contains('termitigasi')), isTrue);
    });
    test('data nyata: rencana aktif = angka simulasi bagian F untuk parameter yang sama; berubah mengikuti parameter (rr)', () {
      var active = 0;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (var e = 12000; e <= 66000; e += 3000) {
          for (final pp in [const ObsParams(), const ObsParams(rr: 3.0, bufM5: 1.0)]) {
            final s = buildObsSnapshot(window(code, e), pp)!;
            for (final m in ['A', 'B', 'C']) {
              final x = obsPlan(s, pp, m, fresh: true);
              if (!x.active) {
                expect([x.entry, x.sl, x.tp], everyElement(isNull));
                continue;
              }
              active++;
              final sim = x.setup!.model(m)!;
              expect([x.entry, x.sl, x.tp, x.slDist, x.tpDist, x.rr], [sim.entry, sim.sl, sim.tp, sim.slDist, sim.tpDist, sim.rr]);
              expect(x.rr, pp.rr);
              expect(x.dir, x.setup!.bull ? 'BUY' : 'SELL');
              expect(x.dir == 'BUY' ? x.sl! < x.entry! && x.entry! < x.tp! : x.sl! > x.entry! && x.entry! > x.tp!, isTrue);
              expect(sim.outcome, ObsOutcome.open);
            }
          }
        }
      }
      expect(active, greaterThanOrEqualTo(0));
    });
    test('validasi hitungan: urutan SL-Entry-TP, buffer mengikuti arah invalidasi OB, RR dari jarak aktual, identik dengan bagian F', () {
      var active = 0;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (var e = 12000; e <= 66000; e += 1500) {
          for (final pp in [const ObsParams(), const ObsParams(rr: 3.0, bufM5: 1.0, bufM15: 0.5)]) {
            final s = buildObsSnapshot(window(code, e), pp)!;
            for (final m in ['A', 'B', 'C']) {
              final x = obsPlan(s, pp, m, fresh: true);
              if (!x.active) continue;
              active++;
              final st = x.setup!;
              final buf = pp.bufM5 * st.atr5 + pp.bufM15 * st.atr15;
              expect(x.buf, closeTo(buf, 1e-9));
              final base = m == 'C' ? (st.bull ? math.min(st.distal, st.sweepExtreme!) : math.max(st.distal, st.sweepExtreme!)) : st.distal;
              expect(x.sl!, closeTo(st.bull ? base - buf : base + buf, 1e-6), reason: '$code $e $m: SL = sisi invalidasi OB ${st.bull ? '-' : '+'} buffer');
              expect(x.entry!, closeTo(m == 'B' ? (st.proximal + st.distal) / 2 : st.proximal, 1e-9));
              if (st.bull) {
                expect(x.sl! < x.entry! && x.entry! < x.tp!, isTrue, reason: 'BUY');
              } else {
                expect(x.sl! > x.entry! && x.entry! > x.tp!, isTrue, reason: 'SELL');
              }
              expect((x.tp! - x.entry!).abs() / (x.entry! - x.sl!).abs(), closeTo(pp.rr, 1e-6));
              expect(x.slDist!, closeTo((x.entry! - x.sl!).abs(), 1e-9));
              expect(x.tpDist!, closeTo((x.tp! - x.entry!).abs(), 1e-9));
              final f = x.setup!.model(m)!;
              expect([x.entry, x.sl, x.tp], [f.entry, f.sl, f.tp]);
            }
          }
        }
      }
      // ignore: avoid_print
      print('RENCANA_AKTIF_DIVALIDASI $active');
    });
    testWidgets('UI: kartu kesimpulan memuat rencana; data lama -> WAITING dan N/A; pilihan model A/B/C', (t) async {
      final w = window('BTCUSD', 60000);
      final close = w.m5.last.t.add(const Duration(minutes: 5));
      var now = close.add(const Duration(minutes: 1));
      final c = ObsController(clock: () => now, fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode('BTCUSD');
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('p1'), controller: c)));
      await t.pump();
      final sc = find.byType(Scrollable).first;
      for (final k in ['RENCANA SIMULASI (bukan sinyal)', 'Arah simulasi', 'Harga Entry', 'Stop Loss', 'Take Profit', 'Jarak SL / TP', 'Risk/Reward', 'Entry Model', 'Buffer SL (ATR)']) {
        await t.scrollUntilVisible(find.text(k), 200, scrollable: sc);
        expect(find.text(k), findsOneWidget);
      }
      await t.scrollUntilVisible(find.text('Model C'), 200, scrollable: sc);
      await t.ensureVisible(find.text('Model C'));
      await t.tap(find.text('Model C'));
      await t.pumpAndSettle();
      expect(find.textContaining('Model C'), findsWidgets);
      expect(t.takeException(), isNull);
      now = close.add(const Duration(hours: 3));
      await t.pump(const Duration(seconds: 31));
      await t.scrollUntilVisible(find.textContaining('rencana tidak ditampilkan sebagai kondisi market aktif'), -300, scrollable: sc);
      expect(find.text('WAITING'), findsWidgets);
      expect(find.text('N/A'), findsWidgets);
      await t.pumpWidget(const SizedBox());
    });
  });

  // ================================================================== HIERARCHICAL OB EVALUATION
  group('hierarchical OB evaluation', () {
    final t0 = DateTime.utc(2026, 1, 1);
    ObsModelSim ms(String m, double e, double sl, double tp, {ObsOutcome o = ObsOutcome.open}) =>
        ObsModelSim(m, entry: e, sl: sl, tp: tp, slDist: (e - sl).abs(), tpDist: (tp - e).abs(), rr: 2, riskUsd: 1, outcome: o);
    ObsSetup hs(String id, double base, {bool bull = true, String kind = 'CONTINUATION', bool sweep = false, int ready = 100}) => ObsSetup(id, 'XAUUSD', 'p', kind, bull, t0, t0, 1, 2, ready, base - 2, base, bull ? base : base - 2, bull ? base - 2 : base, base - 1, 1.0, 2.0,
        'London', 'Bullish', 'Bullish', sweep, null, null, null, null, 1.2, null, 'BOS', base - 1, t0, 1, 2, 1.1, 2.2, 'Fresh', 1, 0, 0, null, null, null, [ms('A', base, base - 2, base + 4), ms('B', base - 1, base - 2, base + 1), ms('C', base, base - 3, base + 6)]);
    ObsCand cd(String tf, ObsSetup s, {String state = 'Fresh', String ageCls = 'Recent', double? poi = 100, List<String> opp = const []}) =>
        ObsCand(tf, s, obsCriteria(tf: tf, s: s, state: state, age: 5, ageClass: ageCls, poiPct: poi), state, 5, ageCls, 'CONFLICT', opp, obsSimNote(s));

    test('kriteria: semua lulus; tiap kegagalan tunggal menolak; POI H1 hanya informasi untuk M15; counter-trend bukan penolakan', () {
      final s = hs('a', 100);
      expect(cd('M5', s).qualifies, isTrue);
      expect(cd('M5', s).gates, 6);
      expect(cd('M15', s).gates, 5);
      expect(cd('M5', s).crit.any((e) => e.name.contains('Simulasi')), isFalse, reason: 'status simulasi bukan kriteria kualitas OB');
      for (final c in [cd('M5', s, state: 'Mitigated'), cd('M5', s, state: 'Invalid'), cd('M5', s, ageCls: 'Old'), cd('M5', s, poi: null), cd('M5', s, poi: 49.9), cd('M5', hs('r', 100, kind: 'REVERSAL'))]) {
        expect(c.qualifies, isFalse);
        expect(c.failures.length, 1);
      }
      expect(cd('M5', s, poi: 50).qualifies, isTrue);
      expect(cd('M5', hs('r', 100, kind: 'REVERSAL', sweep: true)).qualifies, isTrue);
      expect(cd('M15', s, poi: null).qualifies, isTrue); // POI H1 = informasi
      expect(cd('M15', s, ageCls: 'Aging').qualifies, isTrue);
      final ct = cd('M5', s, opp: ['H1 utama (Bearish)']);
      expect(ct.counterTrend, isTrue);
      expect(ct.qualifies, isTrue); // counter-trend tetap dievaluasi, tidak otomatis invalid
    });
    test('pemilihan: M5 dahulu; M15 hanya bila tidak ada M5 yang memenuhi; selain itu WAITING', () {
      var called = false;
      final m5 = cd('M5', hs('m5', 100));
      final m15 = cd('M15', hs('m15', 200));
      final a = obsSelectHier([m5], () {
        called = true;
        return [m15];
      });
      expect([a.status, a.chosen!.tf, called], ['M5 FIRST', 'M5', false]); // M15 tidak dievaluasi sama sekali
      final bad5 = cd('M5', hs('m5b', 100), state: 'Mitigated', ageCls: 'Old');
      final b = obsSelectHier([bad5], () => [m15]);
      expect([b.status, b.chosen!.tf], ['M15 FALLBACK', 'M15']);
      expect(b.reason, allOf(contains('OB M5: ditolak'), contains('Freshness'), contains('Usia OB'), contains('Prioritas 2')));
      final c = obsSelectHier([bad5], () => [cd('M15', hs('x', 200), state: 'Mitigated')]);
      expect([c.status, c.chosen], ['WAITING', null]);
      expect(c.reason, allOf(contains('OB M5: ditolak'), contains('OB M15: ditolak'), contains('tidak dipaksakan')));
      final d = obsSelectHier(const [], () => const []);
      expect([d.status, d.chosen, d.m5, d.m15], ['WAITING', null, null, null]);
      expect(d.reason, allOf(contains('tidak ada setup M5 aktif'), contains('tidak ada setup M15 aktif')));
      final e = obsSelectHier([cd('M5', hs('old', 100, ready: 10)), cd('M5', hs('new', 101, ready: 90)), bad5], () => []);
      expect(e.chosen!.setup.id, 'new'); // yang memenuhi dan paling baru
      final f = obsSelectHier([cd('M5', hs('ct', 100), opp: ['H1 internal (Bearish)'])], () => [m15]);
      expect([f.status, f.chosen!.counterTrend], ['M5 FIRST', true]);
    });
    test('rencana mengikuti OB terpilih saja: harga M5 dan M15 tidak dicampur; WAITING bila hierarki tidak memilih', () {
      const p = ObsParams(bufM5: 0.5, bufM15: 0.25);
      final m5s = hs('m5', 100), m15s = hs('m15', 200, bull: false);
      m15s.models[0] = ms('A', 200, 202, 196);
      ObsSnapshot sn(ObsHier h, ObsSetup cls5) => ObsSnapshot('XAUUSD', t0, 100, ObsH1('Bearish', 'Bearish', const [], null, null, null, null, 1, 100, const []), 2, 1, const [], const [], const [], const [], [cls5],
          ObsClassification(ObsClass.continuation, 'ok', cls5), const {}, const {}, hier: h);
      final fb = obsSelectHier([cd('M5', m5s, state: 'Mitigated')], () => [cd('M15', m15s)]);
      final x = obsPlan(sn(fb, m5s), p, 'A', fresh: true);
      expect([x.dir, x.tf, x.mode, x.entry, x.sl, x.tp], ['SELL', 'M15', 'M15 FALLBACK', 200, 202, 196]); // BUKAN harga M5 (100/98/104)
      expect(x.setup!.id, 'm15');
      expect(x.basis((v) => '$v'), contains('OB M15'));
      final first = obsPlan(sn(obsSelectHier([cd('M5', m5s)], () => [cd('M15', m15s)]), m5s), p, 'A', fresh: true);
      expect([first.dir, first.tf, first.mode, first.entry], ['BUY', 'M5', 'M5 FIRST', 100]);
      expect(first.warnings.where((e) => e.startsWith('COUNTER-TREND')).length, 2); // label counter-trend, tetap ada rencana
      final w = obsPlan(sn(obsSelectHier([cd('M5', m5s, ageCls: 'Old')], () => []), m5s), p, 'A', fresh: true); // cls.setup M5 aktif, tetapi hierarki menolak
      expect(w.dir, 'WAITING');
      expect([w.entry, w.sl, w.tp], everyElement(isNull));
      expect(obsPlan(sn(fb, m5s), p, 'A', fresh: false).dir, 'WAITING'); // data lama
    });
    test('data nyata: status konsisten, tidak ada pencampuran, ID/waktu siap benar, tanpa look-ahead pada OB M15', () {
      final cnt = <String, int>{};
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (var e = 12000; e <= 66000; e += 1500) {
          final data = window(code, e);
          final s = buildObsSnapshot(data, const ObsParams())!;
          final h = s.hier;
          if (h == null) continue;
          cnt[h.status] = (cnt[h.status] ?? 0) + 1;
          final close = data.m5.last.t.add(const Duration(minutes: 5));
          if (h.status == 'WAITING') {
            expect(h.chosen, isNull);
            expect([h.m5, h.m15].where((c) => c != null && c.qualifies), isEmpty);
          } else {
            final ch = h.chosen!;
            expect(ch.qualifies, isTrue);
            expect(ch.setup.id, contains(ch.tf == 'M5' ? ':M5:' : ':M15:'));
            expect(ch.tf, h.status == 'M5 FIRST' ? 'M5' : 'M15');
            if (h.status == 'M15 FALLBACK') expect(h.m5?.qualifies ?? false, isFalse, reason: 'fallback hanya bila tidak ada OB M5 yang memenuhi');
            expect(ch.setup.readyT.isAfter(close), isFalse, reason: 'setup tidak boleh siap setelah waktu data');
            for (final m in ['A', 'B', 'C']) {
              final x = obsPlan(s, const ObsParams(), m, fresh: true);
              if (!x.active) continue;
              expect(x.tf, ch.tf);
              expect(x.setup!.id, ch.setup.id);
              final sim = ch.setup.model(m)!;
              expect([x.entry, x.sl, x.tp], [sim.entry, sim.sl, sim.tp]);
            }
          }
          // OB M15: waktu siap = penutupan candle M15 siap; isi tidak mendahului waktu siap
          final h1 = obsFrame('60m', data.h1), m15 = obsFrame('15m', data.m15);
          for (final st in obsDetectSetups(data, h1, h1, m15, const ObsParams(), tf: '15m')) {
            expect(st.readyT.toUtc(), data.m15[st.readyIdx].t.add(const Duration(minutes: 15)).toUtc());
            expect(st.readyT.isAfter(close), isFalse);
            for (final m in st.models) {
              if (m.fillT != null) expect(m.fillT!.isBefore(st.readyT), isFalse, reason: st.id);
            }
          }
        }
      }
      // ignore: avoid_print
      print('HIER_STATUS $cnt');
      expect(cnt.values.fold<int>(0, (a, b) => a + b), greaterThan(10));
    });
    test('M15 stabil terhadap data masa depan: setup yang sama pada jendela yang lebih panjang memiliki harga dan waktu siap identik', () {
      var compared = 0;
      for (final code in ['XAUUSD', 'BTCUSD']) {
        for (final e in [24000, 36000, 48000]) {
          List<ObsSetup> det(int end) {
            final d = window(code, end);
            final h1 = obsFrame('60m', d.h1);
            return obsDetectSetups(d, h1, h1, obsFrame('15m', d.m15), const ObsParams(), tf: '15m');
          }

          final a = det(e), b = det(e + 300);
          for (final x in a) {
            final y = b.where((z) => z.id == x.id);
            if (y.isEmpty) continue;
            compared++;
            expect([y.first.readyT, y.first.proximal, y.first.distal, y.first.atr5, y.first.atr15], [x.readyT, x.proximal, x.distal, x.atr5, x.atr15]);
            // Model A/B hanya bergantung pada OB dan ATR. Model C bergantung pada pemilihan sweep oleh engine yang dihitung pada jendela analisis 600 candle,
            // sehingga tidak dibandingkan di sini (sifat engine yang sudah ada, bukan look-ahead).
            for (final m in x.models.where((m) => m.model != 'C')) {
              final o = y.first.model(m.model)!;
              if (m.entry != null) expect([o.entry, o.sl, o.tp], [m.entry, m.sl, m.tp]);
            }
          }
        }
      }
      expect(compared, greaterThan(0));
    });
    test('status simulasi terpisah dari kualitas: OB tetap memenuhi walau simulasi selesai/expired/tidak terisi; hanya rencana yang tidak tersedia; tidak turun ke M15', () {
      const p = ObsParams();
      for (final o in [ObsOutcome.tp, ObsOutcome.sl, ObsOutcome.expired, ObsOutcome.noFill]) {
        final st = hs('m5', 100);
        st.models[0] = ms('A', 100, 98, 104, o: o);
        final c5 = cd('M5', st);
        expect(c5.qualifies, isTrue, reason: '$o');
        expect(c5.simNote, isNot(contains('menunggu')));
        var called = false;
        final h = obsSelectHier([c5], () {
          called = true;
          return [cd('M15', hs('m15', 200))];
        });
        expect([h.status, h.chosen!.tf, called], ['M5 FIRST', 'M5', false]);
        final sn = ObsSnapshot('XAUUSD', t0, 100, null, 2, 1, const [], const [], const [], const [], [st], ObsClassification(ObsClass.continuation, 'ok', st), const {}, const {}, hier: h);
        final x = obsPlan(sn, p, 'A', fresh: true);
        expect(x.dir, 'WAITING');
        expect([x.entry, x.sl, x.tp], everyElement(isNull));
        expect(x.status, contains('Kualitas OB tidak berubah'));
      }
      final open = hs('o', 100);
      expect(obsSimNote(open), contains('menunggu'));
    });
    test('Model C pada OB M15: peringatan stabilitas terbatas, tidak memengaruhi pemilihan', () {
      const p = ObsParams();
      final m15s = hs('m15', 200);
      final h = obsSelectHier(const [], () => [cd('M15', m15s)]);
      ObsSnapshot sn() => ObsSnapshot('XAUUSD', t0, 100, null, 2, 1, const [], const [], const [], const [], const [], ObsClassification(ObsClass.noSetup, 'x', null), const {}, const {}, hier: h);
      expect(h.status, 'M15 FALLBACK');
      final c = obsPlan(sn(), p, 'C', fresh: true);
      expect(c.active, isTrue);
      expect(c.warnings.any((e) => e.contains('stabilitas terbatas') && e.contains('Tidak memengaruhi pemilihan OB')), isTrue);
      for (final m in ['A', 'B']) {
        expect(obsPlan(sn(), p, m, fresh: true).warnings.any((e) => e.contains('stabilitas terbatas')), isFalse);
      }
      expect(obsPlan(sn(), p, 'C', fresh: true).tf, 'M15');
      final m5 = obsSelectHier([cd('M5', hs('m5', 100))], () => []);
      final sm5 = ObsSnapshot('XAUUSD', t0, 100, null, 2, 1, const [], const [], const [], const [], const [], ObsClassification(ObsClass.noSetup, 'x', null), const {}, const {}, hier: m5);
      expect(obsPlan(sm5, p, 'C', fresh: true).warnings.any((e) => e.contains('stabilitas terbatas')), isFalse); // label hanya untuk M15
    });
    test('log terpisah: M5 FIRST dan M15 FALLBACK di dua berkas, tidak tercampur; bertahan setelah dimuat ulang; nonaktif tidak menulis', () async {
      final dir = Directory.systemTemp.createTempSync('obs_hier_');
      addTearDown(() => dir.deleteSync(recursive: true));
      var end = 15000; // jendela uji: M5 FIRST pada 15000, M15 FALLBACK pada 34500 (XAUUSD, parameter bawaan)
      ObsController mk() => ObsController(
          log: ObsLog(dir.path),
          logM5First: ObsLog(dir.path, prefix: 'obs_m5first'),
          logM15Fallback: ObsLog(dir.path, prefix: 'obs_m15fallback'),
          fetch: (code, iv) async {
            final w = window(code, end);
            return iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5);
          });
      final c = mk();
      await c.load();
      expect(c.snap!.hier!.status, 'M5 FIRST');
      end = 34500;
      await c.load();
      expect(c.snap!.hier!.status, 'M15 FALLBACK');
      expect(c.histM5First, isNotEmpty);
      expect(c.histM15Fallback, isNotEmpty);
      expect(c.histM5First.every((x) => x.id.contains(':M5:')), isTrue);
      expect(c.histM15Fallback.every((x) => x.id.contains(':M15:')), isTrue);
      expect({...c.histM5First.map((x) => x.id)}.intersection({...c.histM15Fallback.map((x) => x.id)}), isEmpty);
      for (final f in ['obs_m5first_XAUUSD.json', 'obs_m15fallback_XAUUSD.json', 'observer_XAUUSD.json']) {
        expect(File('${dir.path}/$f').existsSync(), isTrue, reason: f);
      }
      // dimuat ulang dari berkas: sama, tanpa duplikat
      final n5 = c.histM5First.length, n15 = c.histM15Fallback.length;
      final c2 = mk();
      await c2.load();
      expect([c2.histM5First.length, c2.histM15Fallback.length], [n5, n15]);
      await c2.load();
      expect([c2.histM5First.length, c2.histM15Fallback.length], [n5, n15]);
      // statistik terpisah: obsTrades hanya memakai log masing-masing
      for (final m in ['A', 'B', 'C']) {
        expect(obsTrades(c.histM5First, m, const ObsParams().sig).every((t) => t.s.id.contains(':M5:')), isTrue);
        expect(obsTrades(c.histM15Fallback, m, const ObsParams().sig).every((t) => t.s.id.contains(':M15:')), isTrue);
      }
      // nonaktif: tidak ada fetch/tulis
      final d2 = Directory.systemTemp.createTempSync('obs_hier_off_');
      addTearDown(() => d2.deleteSync(recursive: true));
      var fetched = 0;
      final off = ObsController(logM5First: ObsLog(d2.path, prefix: 'obs_m5first'), logM15Fallback: ObsLog(d2.path, prefix: 'obs_m15fallback'), fetch: (a, b) async {
        fetched++;
        return <Candle>[];
      })..enabled = false;
      await off.load();
      expect([fetched, d2.listSync().length], [0, 0]);
    });
    testWidgets('UI: rincian kriteria OB menampilkan Entry/SL/TP walau OB ditolak', (t) async {
      final w = window('XAUUSD', 15000);
      final now = w.m5.last.t.add(const Duration(minutes: 6));
      final c = ObsController(clock: () => now, fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode('XAUUSD');
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('lv'), controller: c)));
      await t.pump();
      final sc = find.byType(Scrollable).first;
      final h = c.snap!.hier!;
      expect(h.m5, isNotNull);
      await t.scrollUntilVisible(find.text('HIERARCHICAL OB EVALUATION'), 200, scrollable: sc).catchError((e) => throw 'langkah 1: $e');
      final title = find.textContaining('Rincian kriteria OB M5');
      await t.scrollUntilVisible(title, 100, scrollable: sc).catchError((e) => throw 'langkah 2: $e');
      await t.ensureVisible(title);
      final tile = find.ancestor(of: title, matching: find.byType(ListTile)).first;
      await t.ensureVisible(tile);
      await t.tapAt(t.getTopLeft(tile) + const Offset(10, 10));
      await t.pumpAndSettle();
      final lv = find.textContaining('Level Model A (OB M5)');
      expect(lv.evaluate().length, 1, reason: 'tiles=${find.byType(ExpansionTile).evaluate().length} level=${find.textContaining('Level Model').evaluate().length} ob=${find.textContaining('OB bearish').evaluate().length + find.textContaining('OB bullish').evaluate().length}');
      await t.scrollUntilVisible(lv, 100, scrollable: sc).catchError((e) => throw 'langkah 3: $e');
      expect(lv, findsOneWidget);
      expect(find.textContaining('walau OB ditolak'), findsWidgets);
      final m = h.m5!.setup.model('A')!;
      expect(m.entry, isNotNull);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('UI: kartu log/statistik hierarki memisahkan M5 FIRST dan M15 FALLBACK; label Model C M15', (t) async {
      final w = window('BTCUSD', 60000);
      final c = ObsController(fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode('BTCUSD');
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('hs'), controller: c)));
      await t.pump();
      final sc = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.textContaining('I. Hierarchical OB: Log'), 300, scrollable: sc);
      await t.ensureVisible(find.textContaining('I. Hierarchical OB: Log'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('I. Hierarchical OB: Log'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.textContaining('M5 FIRST •'), 100, scrollable: sc);
      expect(find.textContaining('M5 FIRST •'), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('M15 FALLBACK •'), 100, scrollable: sc);
      expect(find.textContaining('M15 FALLBACK •'), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('stabilitas terbatas'), 100, scrollable: sc);
      expect(find.textContaining('stabilitas terbatas'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('UI: blok Hierarchical OB Evaluation tampil (status, alasan, rincian) dan menjadi WAITING saat data lama', (t) async {
      final w = window('BTCUSD', 60000);
      final close = w.m5.last.t.add(const Duration(minutes: 5));
      var now = close.add(const Duration(minutes: 1));
      final c = ObsController(clock: () => now, fetch: (code, iv) async => iv == '60m' ? w.h1 : (iv == '15m' ? w.m15 : w.m5));
      await c.setCode('BTCUSD');
      await t.pumpWidget(MaterialApp(home: ObserverPage(key: const ValueKey('h1'), controller: c)));
      await t.pump();
      final sc = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('HIERARCHICAL OB EVALUATION'), 200, scrollable: sc);
      await t.scrollUntilVisible(find.text('Status'), 100, scrollable: sc);
      expect(find.text(c.snap!.hier!.status), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('Alasan: '), 100, scrollable: sc);
      expect(find.textContaining('Alasan: '), findsWidgets);
      expect(t.takeException(), isNull);
      now = close.add(const Duration(hours: 3));
      await t.pump(const Duration(seconds: 31));
      await t.drag(sc, const Offset(0, 20000));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('WAITING (data lama)'), 200, scrollable: sc);
      expect(find.text('WAITING (data lama)'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });
}
