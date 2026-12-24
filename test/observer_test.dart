// SMC Context Observer: kalkulasi, tanpa look-ahead, tanpa duplikasi, isolasi instrumen, disable tanpa efek samping, navigasi, dan isolasi dari engine trading.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'package:saham_teori/observer/obs_calc.dart';
import 'package:saham_teori/observer/obs_controller.dart';
import 'package:saham_teori/observer/obs_log.dart';
import 'package:saham_teori/observer/obs_sim.dart';
import 'package:saham_teori/observer/obs_snapshot.dart';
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
}
