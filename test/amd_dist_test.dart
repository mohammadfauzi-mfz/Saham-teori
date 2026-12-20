import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_distribution.dart';
import 'package:saham_teori/amd/amd_manipulation.dart';
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/smc.dart' show LiqEvent, LiqKind, SmcBreak;

// Fixture sintetis deterministik; UJI UNIT adapter Distribution (bukan backtest). LiqEvent/SmcBreak dibuat tangan.
final _t0 = DateTime.utc(2026, 1, 5);

class _Lcg {
  int x;
  _Lcg(this.x);
  double r() {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    return x / 2147483648.0;
  }
}

Candle _mk(int m, double o, double c, double wu, double wd) =>
    Candle(_t0.add(Duration(minutes: 5 * m)), o, math.max(o, c) + wu, math.min(o, c) - wd, c, 100);

List<Candle> _pre(int n, {double price = 1000.0, double vol = 3.0, int seed = 7}) {
  final g = _Lcg(seed);
  final out = <Candle>[];
  var p = price;
  for (var k = 0; k < n; k++) {
    final step = (g.r() - 0.5) * 2 * vol;
    final c = p + step;
    final wu = g.r() * vol * 0.5, wd = g.r() * vol * 0.5;
    out.add(_mk(k, p, c, wu, wd));
    p = c;
  }
  return out;
}

List<Candle> _ranging(List<Candle> prev, int n, {double half = 4.5, int period = 12, double wick = 0.3, int seed = 11}) {
  final g = _Lcg(seed);
  final mid = prev.last.c;
  final out = <Candle>[];
  var p = mid;
  for (var k = 0; k < n; k++) {
    final c = mid + half * math.sin(2 * math.pi * (k + 1) / period);
    final wu = g.r() * wick, wd = g.r() * wick;
    out.add(_mk(prev.length + k, p, c, wu, wd));
    p = c;
  }
  return out;
}

Candle _c(int i, double o, double h, double l, double c) => Candle(_t0.add(Duration(minutes: 5 * i)), o, h, l, c, 100);

List<Candle> _fill(int from, int n, double prev) {
  final out = <Candle>[];
  var p = prev;
  for (var k = 0; k < n; k++) {
    final c = k % 2 == 0 ? 986.5 : 985.8;
    out.add(_c(from + k, p, math.max(p, c) + 0.2, math.min(p, c) - 0.2, c));
    p = c;
  }
  return out;
}

/// Close bergeser pelan [step] per candle (negatif = turun) dari [start].
List<Candle> _drift(int from, int n, double start, double step) {
  final out = <Candle>[];
  var p = start;
  for (var k = 0; k < n; k++) {
    final c = start + step * (k + 1);
    out.add(_c(from + k, p, math.max(p, c) + 0.2, math.min(p, c) - 0.2, c));
    p = c;
  }
  return out;
}

List<Candle> _brk(int from, List<double> closes, double prev) {
  final out = <Candle>[];
  var p = prev;
  for (var k = 0; k < closes.length; k++) {
    final c = closes[k];
    out.add(_c(from + k, p, math.max(p, c) + 0.2, math.min(p, c) - 0.2, c));
    p = c;
  }
  return out;
}

LiqEvent _ev(List<Candle> d, int idx, bool high, double level, double extreme) {
  final t = d[idx].t;
  return LiqEvent('LIQ:${t.toUtc().millisecondsSinceEpoch}:${high ? 'H' : 'L'}', t, t, t, 'swing', high ? 'SWH' : 'SWL', high, level, idx - 10,
      LiqKind.fast, idx, idx, idx, extreme, (extreme - level).abs(), (extreme - level).abs() / 2, 1.0, 0.5, 2.0, false);
}

SmcBreak _choch(int to, bool bull) =>
    SmcBreak(to - 20, to, 985.0, bull, true, prevTrend: bull ? -1 : 1, closeP: 985.0, pivotConfirmedAt: to - 15);

SmcBreak _bos(int to, bool bull, {bool disp = false}) {
  final b = SmcBreak(to - 20, to, 985.0, bull, false, prevTrend: bull ? 1 : -1, closeP: 985.0, pivotConfirmedAt: to - 15);
  if (disp) {
    b.dirOk = true;
    b.dispBodyAtr = true;
    b.dispRatio = true;
    b.confirmedAt = to;
  }
  return b;
}

class _Sc {
  final List<Candle> d;
  final List<LiqEvent> ev;
  final List<SmcBreak> br; // CHoCH/BOS gabungan (masuk ke Manipulation dan Distribution)
  _Sc(this.d, this.ev, this.br);
}

final _f1 = [..._pre(80), ..._ranging(_pre(80), 60)]; // range CONFIRMED aktif, hi ~991.18 lo ~981.52 mid ~986.35
AmdAccResult _acc(List<Candle> d, {int? asOf}) => amdAccumulation(d, tf: '5m', asOf: asOf);
AmdDistResult _dist(_Sc s, {int? asOf, List<Candle>? d, AmdDistParams dp = const AmdDistParams()}) {
  final dd = d ?? s.d;
  final acc = _acc(dd, asOf: asOf);
  final man = amdManipulation(dd, tf: '5m', acc: acc, events: s.ev, breaks: s.br);
  return amdDistribution(dd, tf: '5m', acc: acc, man: man, breaks: s.br, dp: dp);
}

final _hi = _acc(_f1).active!.hi, _lo = _acc(_f1).active!.lo;
Candle _up(int i) => _c(i, 989.0, 993.0, 988.5, 990.0); // sweep atas + rejection
Candle _dn(int i) => _c(i, 984.0, 984.5, 980.0, 983.0); // sweep bawah + rejection
Candle _dDn(int i) => _c(i, 990.0, 990.2, 984.0, 984.3); // displacement turun
Candle _dUp(int i) => _c(i, 983.0, 989.0, 982.9, 988.7); // displacement naik

/// Bearish: sweep atas (140) + CHoCH bearish (141) lalu turun pelan; [bos] = indeks BOS bearish (null = tanpa).
_Sc _bear({int? bos, bool bosDisp = false, int drift = 12, double step = -0.25, List<SmcBreak> extra = const []}) {
  final d = [..._f1, _up(140), _dDn(141), ..._drift(142, drift, 984.3, step)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_choch(141, false), if (bos != null) _bos(bos, false, disp: bosDisp), ...extra]);
}

/// Bullish (cermin): sweep bawah (140) + CHoCH bullish (141) lalu naik pelan.
_Sc _bull({int? bos, bool bosDisp = false, int drift = 11, double step = 0.25, List<SmcBreak> extra = const []}) {
  final d = [..._f1, _dn(140), _dUp(141), ..._drift(142, drift, 988.7, step)];
  return _Sc(d, [_ev(d, 140, false, _lo + 0.1, 980.0)], [_choch(141, true), if (bos != null) _bos(bos, true, disp: bosDisp), ...extra]);
}

List<String> _codes(AmdDistribution x) => [for (final e in x.events) '${e.status.code}@${e.knownIdx}'];

void _subset(AmdDistResult a, AmdDistResult b, String why) {
  final bm = {for (final x in b.distributions) x.id: x};
  for (final x in a.distributions) {
    final o = bm[x.id];
    expect(o, isNotNull, reason: '$why: ${x.id} hilang');
    final oe = {for (final e in o!.events) e.id: e.knownIdx};
    for (final e in x.events) {
      expect(oe[e.id], e.knownIdx, reason: '$why: ${e.id}');
    }
  }
}

void main() {
  test('prasyarat: range CONFIRMED tetap aktif pada skenario dasar', () {
    for (final s in [_bear(bos: 146), _bull(bos: 146)]) {
      final a = _acc(s.d).active!;
      expect(a.status, AmdAccStatus.confirmed);
      expect(a.hi, _hi);
    }
  });

  group('parameter dan fingerprint', () {
    test('nilai awal, validasi, fingerprint', () {
      const p = AmdDistParams();
      expect(p.developMaxBars, 20);
      expect(p.maxBars, 60);
      expect(p.validate(), isEmpty);
      expect(const AmdDistParams(developMaxBars: 0, maxBars: 0).validate().length, 2);
      expect(p.fingerprint, contains('version=amd-d1'));
      expect(p.fingerprint, contains('maxBars=60'));
      expect(const AmdDistParams(maxBars: 50).fingerprint == p.fingerprint, isFalse);
    });
  });

  group('Ekspansi bullish dan bearish (simetris) setelah Manipulation terkonfirmasi', () {
    test('bearish: DEVELOPING pada CHoCH, CONFIRMED pada BOS searah', () {
      final r = _dist(_bear(bos: 146));
      final x = r.distributions.single;
      expect(x.origin, 'manipulation');
      expect(x.bull, isFalse);
      expect(x.direction, 'bearish');
      expect(_codes(x), ['DEVELOPING@141', 'CONFIRMED@146']);
      expect(x.status, AmdDistStatus.confirmed);
      expect(x.confirmed, isTrue);
      expect(x.bosIdx, 146);
      expect(x.anchorGrade, 'choch');
      expect(x.weakReason, isNull);
      expect(x.invalidReason, isNull);
    });
    test('bullish (cermin) identik strukturnya', () {
      final x = _dist(_bull(bos: 146)).distributions.single;
      expect(x.bull, isTrue);
      expect(x.direction, 'bullish');
      expect(_codes(x), ['DEVELOPING@141', 'CONFIRMED@146']);
      expect(x.status, AmdDistStatus.confirmed);
    });
    test('tautan ke Accumulation dan Manipulation + ID deterministik', () {
      final s = _bear(bos: 146);
      final acc = _acc(s.d);
      final man = amdManipulation(s.d, tf: '5m', acc: acc, events: s.ev, breaks: s.br);
      final x = amdDistribution(s.d, tf: '5m', acc: acc, man: man, breaks: s.br).distributions.single;
      expect(x.accumulationId, acc.active!.id);
      expect(x.manipulationIds, [man.manips.single.id]);
      expect(x.confirmationId, man.confirmations.single.id);
      expect(x.id, 'AMD:DIS:MAN:${man.confirmations.single.id.substring('AMD:CNF:'.length)}');
      expect(x.bosId, 'AMD:BOS:5m:${s.d[146].t.toUtc().millisecondsSinceEpoch ~/ 1000}:D');
      expect(x.startIdx, 141);
      expect(x.displacementIdx, man.manips.single.dispIdx);
      for (final e in x.events) {
        expect(e.id, '${x.id}:${e.status.code}');
        expect(e.knownT, s.d[e.knownIdx].t.add(const Duration(minutes: 5)));
        expect(e.knownIdx <= 153, isTrue);
      }
      expect(jsonEncode(amdDistribution(s.d, tf: '5m', acc: acc, man: man, breaks: s.br).toMap()), jsonEncode(_dist(s).toMap()));
    });
    test('MSS: grade asal naik tanpa mengubah id/waktu', () {
      final d = _bear(bos: 146).d;
      final mss = _choch(141, false)
        ..dirOk = true
        ..dispBodyAtr = true
        ..dispRatio = true
        ..confirmedAt = 141;
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [mss, _bos(146, false)]);
      final x = _dist(s).distributions.single;
      expect(x.anchorGrade, 'mss');
      expect(_codes(x), ['DEVELOPING@141', 'CONFIRMED@146']);
    });
  });

  group('Status developing / weakening / invalidated', () {
    test('DEVELOPING selama belum ada BOS; belum dinyatakan confirmed', () {
      final x = _dist(_bear()).distributions.single;
      expect(_codes(x), ['DEVELOPING@141']);
      expect(x.status, AmdDistStatus.developing);
      expect(x.confirmed, isFalse);
    });
    test('tanpa BOS dalam developMaxBars = INVALIDATED(expired)', () {
      final s = _bear(drift: 24, step: -0.1);
      final x = _dist(s).distributions.single;
      expect(_codes(x), ['DEVELOPING@141', 'INVALIDATED@161']);
      expect(x.invalidReason, 'expired');
      expect(_dist(s, asOf: 160).distributions.single.status, AmdDistStatus.developing);
    });
    test('BOS terlambat (sesudah developMaxBars) tidak mengonfirmasi', () {
      final s = _bear(drift: 26, step: -0.1, bos: 165);
      final x = _dist(s).distributions.single;
      expect(x.confirmed, isFalse);
      expect(x.invalidReason, 'expired');
    });
    test('WEAKENING: CHoCH berlawanan sesudah asal (perubahan arah) - bearish dan bullish', () {
      final b = _dist(_bear(bos: 146, extra: [_choch(150, true)])).distributions.single;
      expect(_codes(b), ['DEVELOPING@141', 'CONFIRMED@146', 'WEAKENING@150']);
      expect(b.weakReason, 'oppositeChoch');
      expect(b.status, AmdDistStatus.weakening);
      final u = _dist(_bull(bos: 146, extra: [_choch(150, false)])).distributions.single;
      expect(_codes(u), ['DEVELOPING@141', 'CONFIRMED@146', 'WEAKENING@150']);
      expect(u.weakReason, 'oppositeChoch');
    });
    test('WEAKENING: close kembali melewati tengah range melawan arah (setelah melewatinya searah)', () {
      final s = _Sc(
          [..._f1, _up(140), _dDn(141), ..._fill(142, 9, 984.3)], [_ev(_f1 + [_up(140)], 140, true, _hi - 0.1, 993.0)], [_choch(141, false)]);
      final x = _dist(s).distributions.single;
      expect(_codes(x), ['DEVELOPING@141', 'WEAKENING@144']);
      expect(x.weakReason, 'midRange');
    });
    test('tidak ada pemulihan: BOS sesudah weakening tidak mengembalikan CONFIRMED', () {
      final x = _dist(_bear(bos: 152, extra: [_choch(147, true)])).distributions.single;
      expect(x.confirmed, isFalse);
      expect(x.status, AmdDistStatus.weakening);
    });
    test('INVALIDATED(extreme): close melewati ekstrem sweep melawan arah', () {
      final d = [..._f1, _up(140), _dDn(141), ..._drift(142, 3, 984.3, -0.25), _c(145, 983.0, 994.5, 982.9, 994.2), ..._drift(146, 5, 984.0, -0.1)];
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_choch(141, false), _bos(144, false)]);
      final x = _dist(s).distributions.single;
      expect(x.invalidReason, 'extreme');
      expect(_codes(x).last, 'INVALIDATED@145');
      expect(_codes(x), ['DEVELOPING@141', 'CONFIRMED@144', 'INVALIDATED@145']);
      expect(x.status, AmdDistStatus.invalidated);
    });
    test('INVALIDATED(extreme) bullish (cermin)', () {
      final d = [..._f1, _dn(140), _dUp(141), ..._drift(142, 3, 988.7, 0.25), _c(145, 989.0, 989.1, 978.0, 978.5), ..._drift(146, 5, 988.0, 0.1)];
      final s = _Sc(d, [_ev(d, 140, false, _lo + 0.1, 980.0)], [_choch(141, true)]);
      expect(_dist(s).distributions.single.invalidReason, 'extreme');
    });
    test('INVALIDATED(stale): jendela pengamatan habis', () {
      final s = _bear(bos: 146, drift: 25, step: -0.02);
      final d = [...s.d, ..._drift(167, 40, s.d.last.c, -0.01)];
      final x = _dist(_Sc(d, s.ev, s.br)).distributions.single;
      expect(x.invalidReason, 'stale');
      expect(_codes(x).last, 'INVALIDATED@201'); // 141 + 60
    });
    test('INVALIDATED(manipInvalidated): sweep terkait gugur karena range patah ke sisi sweep', () {
      // sweep atas lalu breakout ke atas: Manipulation memberi SWEEP_FAILED(invalidated) bila sudah terkonfirmasi
      final d = [..._f1, _up(140), _dDn(141), ..._fill(142, 2, 984.3), ..._brk(144, [995, 996, 997, 998], 985.8)];
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_choch(141, false)]);
      final x = _dist(s).distributions.firstWhere((x) => x.origin == 'manipulation');
      expect(x.invalidReason == 'manipInvalidated' || x.invalidReason == 'extreme', isTrue);
      expect(x.status, AmdDistStatus.invalidated);
    });
  });

  group('Breakout: tidak otomatis Distribution', () {
    _Sc brkUp({List<SmcBreak> br = const []}) {
      final d = [..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [995, 996, 997, 998], 985.8)];
      return _Sc(d, [], br);
    }

    test('breakout TANPA struktur (BOS) searah = tidak dicatat sebagai Distribution', () {
      final s = brkUp();
      final man = amdManipulation(s.d, tf: '5m', acc: _acc(s.d), events: s.ev, breaks: s.br);
      expect(man.breakouts.length, 1); // breakout valid ada
      expect(_dist(s).distributions, isEmpty);
    });
    test('breakout + BOS searah tanpa displacement = DEVELOPING (belum confirmed)', () {
      final x = _dist(brkUp(br: [_bos(145, true)])).distributions.single;
      expect(x.origin, 'breakout');
      expect(x.bull, isTrue);
      expect(x.anchorGrade, 'breakout');
      expect(x.manipulationIds, isEmpty);
      expect(x.confirmationId, isNull);
      expect(x.breakoutId, startsWith('AMD:BRK:5m:'));
      expect(x.id, 'AMD:DIS:BRK:${x.breakoutId!.substring('AMD:BRK:'.length)}');
      expect(_codes(x), ['DEVELOPING@147']);
      expect(x.bosDisplacement, isFalse);
    });
    test('breakout + BOS searah dengan displacement = CONFIRMED', () {
      final x = _dist(brkUp(br: [_bos(145, true, disp: true)])).distributions.single;
      expect(_codes(x), ['DEVELOPING@147', 'CONFIRMED@147']);
      expect(x.bosDisplacement, isTrue);
    });
    test('BOS berlawanan arah tidak dipakai (breakout atas + BOS bearish)', () {
      expect(_dist(brkUp(br: [_bos(145, false, disp: true)])).distributions, isEmpty);
    });
    test('breakout bawah (cermin) + BOS bearish displacement = bearish CONFIRMED', () {
      final d = [..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [977, 976, 975, 974], 985.8)];
      final x = _dist(_Sc(d, [], [_bos(145, false, disp: true)])).distributions.single;
      expect(x.bull, isFalse);
      expect(x.origin, 'breakout');
      expect(x.status, AmdDistStatus.confirmed);
    });
    test('INVALIDATED(failedBreakout): close kembali ke dalam range melewati batas yang ditembus', () {
      final d = [..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [995, 996, 997, 998], 985.8), _c(148, 998.0, 998.2, 987.8, 988.0)];
      final x = _dist(_Sc(d, [], [_bos(145, true, disp: true)])).distributions.single;
      expect(_codes(x), ['DEVELOPING@147', 'CONFIRMED@147', 'INVALIDATED@148']);
      expect(x.invalidReason, 'failedBreakout');
    });
    test('belum ada sebelum range dinyatakan patah (asOf < 147)', () {
      expect(_dist(brkUp(br: [_bos(145, true, disp: true)]), asOf: 146).distributions, isEmpty);
    });
  });

  group('Tanpa penghitungan ganda', () {
    test('breakout searah dengan Distribution manipulasi pada range yang sama digabung (bukan instance kedua)', () {
      final d = [..._f1, _dn(140), _dUp(141), ..._fill(142, 4, 988.7), ..._brk(146, [995, 996, 997, 998], 985.8)];
      final s = _Sc(d, [_ev(d, 140, false, _lo + 0.1, 980.0)], [_choch(141, true), _bos(147, true, disp: true)]);
      final man = amdManipulation(d, tf: '5m', acc: _acc(d), events: s.ev, breaks: s.br);
      expect(man.breakouts.length, 1);
      final r = _dist(s);
      expect(r.distributions.length, 1);
      expect(r.distributions.single.origin, 'manipulation');
      expect(r.distributions.single.linkedBreakoutId, man.breakouts.single.id);
    });
    test('satu BOS hanya mengonfirmasi SATU Distribution (yang asalnya paling awal)', () {
      // dua CHoCH bearish (142 dan 145) untuk dua sweep atas (140 dan 143); satu BOS bearish (147)
      final d = [
        ..._f1,
        _up(140),
        _dDn(141),
        _c(142, 984.3, 985.0, 984.0, 984.8),
        _up(143),
        _dDn(144),
        ..._drift(145, 10, 984.3, -0.2),
      ];
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0), _ev(d, 143, true, _hi - 0.05, 993.0)],
          [_choch(142, false), _choch(145, false), _bos(147, false)]);
      final man = amdManipulation(d, tf: '5m', acc: _acc(d), events: s.ev, breaks: s.br);
      expect(man.confirmations.length, 2);
      final r = _dist(s);
      expect(r.distributions.length, 2);
      final a = r.distributions[0], b = r.distributions[1];
      expect(a.anchorIdx < b.anchorIdx, isTrue);
      expect(a.confirmed, isTrue);
      expect(a.bosId, isNotNull);
      expect(b.confirmed, isFalse); // BOS yang sama tidak dihitung lagi
      expect(b.bosId, isNull);
      expect({for (final x in r.distributions) if (x.bosId != null) x.bosId}.length, r.distributions.where((x) => x.bosId != null).length);
    });
    test('ID unik dan satu Distribution per konfirmasi (dua sweep, satu CHoCH = satu Distribution)', () {
      final d = [..._f1, _up(140), _c(141, 990.0, 993.5, 989.0, 990.5), _dDn(142), ..._drift(143, 10, 984.3, -0.2)];
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0), _ev(d, 141, true, _hi - 0.05, 993.5)], [_choch(143, false), _bos(147, false)]);
      final man = amdManipulation(d, tf: '5m', acc: _acc(d), events: s.ev, breaks: s.br);
      expect(man.manips.length, 2);
      final r = _dist(s);
      expect(r.distributions.length, 1);
      expect(r.distributions.single.manipulationIds.length, 2);
      final ids = [for (final x in r.distributions) x.id, for (final x in r.distributions) ...[for (final e in x.events) e.id]];
      expect(ids.toSet().length, ids.length);
    });
  });

  group('Gap dan data tidak lengkap', () {
    test('gap sesudah asal = INVALIDATED(gap); bukti sesudah gap tidak dipakai', () {
      final b = _bear(bos: 148);
      final d = [for (var i = 0; i < b.d.length; i++) Candle(i >= 144 ? b.d[i].t.add(const Duration(minutes: 15)) : b.d[i].t, b.d[i].o, b.d[i].h, b.d[i].l, b.d[i].c, 100)];
      final x = _dist(_Sc(d, b.ev, b.br)).distributions.single;
      expect(_codes(x), ['DEVELOPING@141', 'INVALIDATED@144']);
      expect(x.invalidReason, 'gap');
    });
    test('data kosong / asOf=-1 / terpotong sebelum asal: aman', () {
      final e = amdDistribution(<Candle>[],
          tf: '5m',
          acc: amdAccumulation(<Candle>[], tf: '5m'),
          man: amdManipulation(<Candle>[], tf: '5m', acc: amdAccumulation(<Candle>[], tf: '5m'), events: const [], breaks: const []),
          breaks: const []);
      expect(e.asOf, -1);
      expect(e.distributions, isEmpty);
      expect(_dist(_bear(bos: 146), asOf: 140).distributions, isEmpty);
    });
  });

  group('Kausalitas: prefix (bukti hanya bertambah) dan poison', () {
    final scs = <String, _Sc>{
      'bearish-confirmed': _bear(bos: 146),
      'bullish-confirmed': _bull(bos: 146),
      'developing-expired': _bear(drift: 26, step: -0.1),
      'weakening': _bear(bos: 146, extra: [_choch(150, true)]),
      'extreme': _Sc(
          [..._f1, _up(140), _dDn(141), ..._drift(142, 3, 984.3, -0.25), _c(145, 983.0, 994.5, 982.9, 994.2), ..._drift(146, 5, 984.0, -0.1)],
          [_ev([..._f1, _up(140)], 140, true, _hi - 0.1, 993.0)],
          [_choch(141, false), _bos(144, false)]),
      'breakout-bos': _Sc([..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [995, 996, 997, 998], 985.8), _c(148, 998.0, 998.2, 987.8, 988.0)], [],
          [_bos(145, true, disp: true)]),
    };
    scs.forEach((name, s) {
      test('prefix: $name', () {
        AmdDistResult? prev;
        for (var a = 138; a < s.d.length; a++) {
          final cur = _dist(s, asOf: a);
          for (final x in cur.distributions) {
            for (final e in x.events) {
              expect(e.knownIdx <= a, isTrue, reason: '$name asOf=$a ${e.id}');
            }
          }
          if (prev != null) _subset(prev, cur, '$name ${a - 1}->$a');
          prev = cur;
        }
        for (final a in [141, 146, 150, 160]) {
          if (a >= s.d.length) continue;
          expect(jsonEncode(_dist(s, d: s.d.sublist(0, a + 1), asOf: a).toMap()), jsonEncode(_dist(s, asOf: a).toMap()), reason: '$name potong a=$a');
        }
      });
      test('poison: $name', () {
        for (var a = 139; a < s.d.length; a += 2) {
          final poisoned = [
            ...s.d.sublist(0, a + 1),
            for (final c in s.d.sublist(a + 1)) Candle(c.t, c.o * 3, c.h * 5, c.l * 0.1, c.c * 0.5, 0),
          ];
          expect(jsonEncode(_dist(s, d: poisoned, asOf: a).toMap()), jsonEncode(_dist(s, asOf: a).toMap()), reason: '$name asOf=$a');
        }
      });
    });
  });
}
