import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_manipulation.dart';
import 'package:saham_teori/amd/amd_params.dart';
import 'package:saham_teori/confluence.dart' show SweepParams;
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/smc.dart' show LiqEvent, LiqKind, SmcBreak, SmcParams;

// Fixture sintetis deterministik (LCG). UJI UNIT logika adapter Manipulation, bukan backtest.
// LiqEvent/SmcBreak dibuat tangan (adapter menerimanya sebagai masukan); integrasi SMC nyata diuji di amd_manip_real_test.dart.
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

/// Candle kecil di dalam range (close bergantian 986.5 / 985.8).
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

LiqEvent _ev(List<Candle> d, int idx, bool high, double level, double extreme, {LiqKind kind = LiqKind.fast, int? conf}) {
  final cf = conf ?? idx;
  final t = d[idx].t, tc = d[cf].t;
  return LiqEvent('LIQ:${t.toUtc().millisecondsSinceEpoch}:${high ? 'H' : 'L'}', t, t, tc, 'swing', high ? 'SWH' : 'SWL', high, level, idx - 10, kind,
      idx, cf, idx, extreme, (extreme - level).abs(), (extreme - level).abs() / 2, 1.0, 0.5, 2.0, false);
}

SmcBreak _bk(int to, bool bull, {bool mss = false, int? confAt}) {
  final b = SmcBreak(to - 20, to, bull ? 985.0 : 985.0, bull, true, prevTrend: bull ? -1 : 1, closeP: 985.0, pivotConfirmedAt: to - 15);
  if (mss) {
    b.dirOk = true;
    b.dispBodyAtr = true;
    b.dispRatio = true;
    b.confirmedAt = confAt ?? to;
  }
  return b;
}

class _Sc {
  final List<Candle> d;
  final List<LiqEvent> ev;
  final List<SmcBreak> br;
  _Sc(this.d, this.ev, this.br);
}

final _f1 = [..._pre(80), ..._ranging(_pre(80), 60)]; // 140 candle; range CONFIRMED (hi ~991.18, lo ~981.52), aktif
AmdAccResult _acc(List<Candle> d, {int? asOf}) => amdAccumulation(d, tf: '5m', asOf: asOf);
AmdManipResult _man(_Sc s, {int? asOf, List<Candle>? d}) {
  final dd = d ?? s.d;
  return amdManipulation(dd, tf: '5m', acc: _acc(dd, asOf: asOf), events: s.ev, breaks: s.br);
}

final _hi = _acc(_f1).active!.hi, _lo = _acc(_f1).active!.lo;

// candle sweep / displacement (angka tetap; lihat prototipe)
Candle _up(int i) => _c(i, 989.0, 993.0, 988.5, 990.0); // sweep atas + rejection (wick 67%)
Candle _upN(int i) => _c(i, 988.5, 992.0, 988.4, 991.1); // sweep atas tanpa rejection
Candle _dn(int i) => _c(i, 984.0, 984.5, 980.0, 983.0); // sweep bawah + rejection
Candle _dDn(int i) => _c(i, 990.0, 990.2, 984.0, 984.3); // displacement turun
Candle _dUp(int i) => _c(i, 983.0, 989.0, 982.9, 988.7); // displacement naik

_Sc _a({int breakTo = 141, bool mss = false, int? confAt}) {
  final d = [..._f1, _up(140), _dDn(141), ..._fill(142, 9, 984.3)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_bk(breakTo, false, mss: mss, confAt: confAt)]);
}

_Sc _d1() {
  // sweep atas tanpa rejection; langsung turun (displacement turun) tetapi tanpa CHoCH
  final d = [..._f1, _upN(140), ..._fill(141, 12, 991.1)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 992.0)], []);
}

_Sc _d2() {
  // sweep atas tanpa rejection, tanpa displacement, tanpa CHoCH
  final d = [..._f1, _upN(140), ..._fill(141, 12, 986.5)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 992.0)], []);
}

_Sc _shared() {
  // dua sweep atas (candle 140 dan 141) memakai SATU CHoCH bearish (candle 143)
  final d = [..._f1, _up(140), _c(141, 990.0, 993.5, 989.0, 990.5), _dDn(142), ..._fill(143, 8, 984.3)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0), _ev(d, 141, true, _hi - 0.05, 993.5)], [_bk(143, false)]);
}

_Sc _e() {
  final d = [..._f1, _dn(140), _dUp(141), ..._fill(142, 9, 988.7)];
  return _Sc(d, [_ev(d, 140, false, _lo + 0.1, 980.0)], [_bk(141, true)]);
}

_Sc _f() {
  // sweep atas lalu breakout ke atas (sweep gagal berlanjut jadi breakout)
  final d = [..._f1, _up(140), ..._fill(141, 3, 990.0), ..._brk(144, [995, 996, 997, 998], 986.5)];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], []);
}

_Sc _g() {
  final d = [..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [995, 996, 997, 998], 985.8)];
  return _Sc(d, [], []);
}

_Sc _h() {
  final d = [..._f1, ..._fill(140, 4, 986.08), ..._brk(144, [977, 976, 975, 974], 985.8)];
  return _Sc(d, [], []);
}

_Sc _gap() {
  final base = [..._f1, _up(140), _dDn(141), ..._fill(142, 9, 984.3)];
  final d = [
    for (var i = 0; i < base.length; i++)
      Candle(i >= 142 ? base[i].t.add(const Duration(minutes: 15)) : base[i].t, base[i].o, base[i].h, base[i].l, base[i].c, base[i].v)
  ];
  return _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_bk(144, false)]);
}

List<String> _codes(AmdManip m) => [for (final e in m.events) '${e.status.code}@${e.knownIdx}'];

void _subset(AmdManipResult a, AmdManipResult b, String why) {
  final bm = {for (final m in b.manips) m.id: m};
  for (final m in a.manips) {
    final o = bm[m.id];
    expect(o, isNotNull, reason: '$why: ${m.id} hilang');
    final oe = {for (final e in o!.events) e.id: e.knownIdx};
    for (final e in m.events) {
      expect(oe[e.id], e.knownIdx, reason: '$why: ${e.id}');
    }
  }
  final bc = {for (final c in b.confirmations) c.id: c};
  for (final c in a.confirmations) {
    final o = bc[c.id];
    expect(o, isNotNull, reason: '$why: konfirmasi ${c.id} hilang');
    expect(o!.breakIdx, c.breakIdx, reason: why);
    expect(o.primarySweepId, c.primarySweepId, reason: '$why: primer berubah');
    expect(o.sweepIds.toSet().containsAll(c.sweepIds), isTrue, reason: '$why: sweep terkait berkurang');
  }
  final bb = {for (final x in b.breakouts) x.id: x};
  for (final x in a.breakouts) {
    expect(bb[x.id]?.knownIdx, x.knownIdx, reason: '$why: ${x.id}');
  }
}

void main() {
  test('fixture dasar: range CONFIRMED aktif (prasyarat)', () {
    final r = _acc(_f1).active!;
    expect(r.status, AmdAccStatus.confirmed);
    expect(r.confirmedIdx, 100);
    expect(r.startIdx, 72);
    for (final s in [_a(), _d1(), _d2(), _e()]) {
      final ac = _acc(s.d).active!;
      expect(ac.id, r.id, reason: 'range tetap aktif setelah sweep');
      expect(ac.hi, r.hi);
      expect(ac.lo, r.lo);
    }
  });

  group('parameter, fingerprint, ID', () {
    test('nilai awal selaras SMC/AMD dan fingerprint memuat parameter yang dibaca', () {
      const mp = AmdManipParams();
      expect(mp.confirmWindow, SmcParams.sweepConfirmN);
      expect(mp.edgeTolAtr, const AmdParams().eqBonusAtr);
      expect(mp.validate(), isEmpty);
      expect(const AmdManipParams(edgeTolAtr: 0, confirmWindow: 0).validate().length, 2);
      final f = mp.fingerprint;
      for (final k in ['version=amd-m2', 'edgeTolAtr=', 'confirmWindow=', 'smc.sweepSlowMax=', 'smc.sweepLookback=', 'smc.mssBodyAtr=', 'sweep.rejWick=']) {
        expect(f, contains(k));
      }
      expect(SweepParams.rejWick, 0.5);
      expect(const AmdManipParams(edgeTolAtr: 0.4).fingerprint == f, isFalse);
    });

    test('ID deterministik, unik, berformat; pemanggilan berulang identik', () {
      final s = _a(breakTo: 144);
      final r1 = _man(s), r2 = _man(s);
      expect(jsonEncode(r1.toMap()), jsonEncode(r2.toMap()));
      final m = r1.manips.single;
      final rid = _acc(s.d).active!.id; // AMD:ACC:5m:<detik>
      expect(m.id, 'AMD:MAN:${rid.substring(8)}:${s.ev.first.id}');
      expect(m.rangeId, rid);
      final ids = [for (final e in m.events) e.id];
      expect(ids.toSet().length, ids.length);
      for (final e in m.events) {
        expect(e.id, '${m.id}:${e.status.code}');
        expect(e.knownT, s.d[e.knownIdx].t.add(const Duration(minutes: 5)));
        expect(e.knownIdx <= r1.asOf, isTrue);
      }
      expect(r1.paramsFingerprint, '${const AmdManipParams().fingerprint}|${_acc(s.d).paramsFingerprint}');
    });
  });

  group('Sweep + rejection + konfirmasi', () {
    test('sweep ATAS + rejection + displacement + CHoCH searah = MANIPULATION_CONFIRMED', () {
      final m = _man(_a()).manips.single;
      expect(m.high, isTrue);
      expect(m.bullReversal, isFalse);
      expect(m.kind, 'fast');
      expect(m.rejection, isTrue);
      expect(m.grade, 'choch');
      expect(m.primary, isTrue);
      expect(_codes(m), ['SWEEP_DETECTED@140', 'REJECTION_OBSERVED@140', 'MANIPULATION_CONFIRMED@141']);
      expect(m.status, AmdManipStatus.manipulationConfirmed);
      expect(m.confirmed, isTrue);
      expect(m.failed, isFalse);
      expect(m.edge, _hi);
    });

    test('sweep BAWAH + rejection + CHoCH naik', () {
      final m = _man(_e()).manips.single;
      expect(m.high, isFalse);
      expect(m.bullReversal, isTrue);
      expect(m.edge, _lo);
      expect(_codes(m), ['SWEEP_DETECTED@140', 'REJECTION_OBSERVED@140', 'MANIPULATION_CONFIRMED@141']);
    });

    test('bukti bertahap: displacement dulu (REVERSAL_POTENTIAL) baru CHoCH; belum CHoCH = BUKAN terkonfirmasi', () {
      final s = _a(breakTo: 144);
      final r = _man(s);
      expect(_codes(r.manips.single), ['SWEEP_DETECTED@140', 'REJECTION_OBSERVED@140', 'REVERSAL_POTENTIAL@142', 'MANIPULATION_CONFIRMED@144']);
      // sebelum CHoCH diketahui
      for (final a in [140, 141, 142, 143]) {
        final p = _man(s, asOf: a).manips.single;
        expect(p.confirmed, isFalse, reason: 'asOf=$a');
        expect(p.failed, isFalse);
      }
      expect(_man(s, asOf: 140).manips.single.status, AmdManipStatus.rejectionObserved);
      expect(_man(s, asOf: 141).manips.single.status, AmdManipStatus.rejectionObserved); // displacement 141 baru dicatat di 142 (konservatif)
      expect(_man(s, asOf: 142).manips.single.status, AmdManipStatus.reversalPotential);
      expect(_man(s, asOf: 144).manips.single.status, AmdManipStatus.manipulationConfirmed);
    });

    test('MSS vs CHoCH: grade naik ke mss hanya bila kriteria displacement sudah diketahui; waktu bukti tidak bergeser', () {
      final c = _man(_a(mss: true, confAt: 141)).manips.single;
      expect(c.grade, 'mss');
      final s = _a(mss: true, confAt: 146);
      final early = _man(s, asOf: 143).manips.single, late = _man(s, asOf: 150).manips.single;
      expect(early.grade, 'choch'); // mss belum diketahui pada 143
      expect(late.grade, 'mss');
      expect(_codes(early), _codes(late));
    });

    test('sweep bawah dan atas pada waktu berbeda tidak bercampur (arah reversal benar)', () {
      // CHoCH berlawanan arah (bull) tidak mengonfirmasi sweep atas
      final d = _a().d;
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_bk(141, true)]);
      final m = _man(s).manips.single;
      expect(m.confirmed, isFalse);
    });
  });

  group('Hubungan sweep <-> CHoCH/MSS (tanpa penghitungan ganda)', () {
    test('dua sweep memakai satu CHoCH: ID sweep berbeda, SATU konfirmasi, satu primer', () {
      final s = _shared();
      expect(_acc(s.d).active!.status, AmdAccStatus.confirmed); // range tetap sah
      final r = _man(s);
      expect(r.manips.length, 2);
      final m1 = r.manips[0], m2 = r.manips[1];
      expect(m1.id == m2.id, isFalse);
      expect(m1.liqId == m2.liqId, isFalse);
      expect(m1.confirmed && m2.confirmed, isTrue);
      expect(m1.confirmId, isNotNull);
      expect(m1.confirmId, m2.confirmId);
      expect(m1.primary, isTrue);
      expect(m1.sharedWith, isNull);
      expect(m2.primary, isFalse);
      expect(m2.sharedWith, m1.id);
      expect(r.confirmations.length, 1);
      expect(r.independentConfirmations, 1);
      final c = r.confirmations.single;
      expect(c.id, m1.confirmId);
      expect(c.sweepIds, [m1.id, m2.id]);
      expect(c.primarySweepId, m1.id);
      expect(c.independentCount, 1);
      expect(c.bull, isFalse);
      expect(c.breakIdx, 143);
      expect(c.id, 'AMD:CNF:5m:${s.d[143].t.toUtc().millisecondsSinceEpoch ~/ 1000}:D');
      expect(c.knownT, s.d[143].t.add(const Duration(minutes: 5)));
      // sweep terkonfirmasi = 2, tetapi bukti independen = 1
      expect(r.manips.where((m) => m.confirmed).length, 2);
      expect(r.manips.where((m) => m.confirmed && m.primary).length, r.independentConfirmations);
    });

    test('CHoCH berbeda (arah/waktu) = konfirmasi berbeda, masing-masing independen', () {
      final a = _a();
      final d = a.d;
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0), _ev(d, 140, false, _lo + 0.1, _lo - 1.0)], [_bk(141, false), _bk(142, true)]);
      final r = _man(s);
      expect(r.manips.length, 2);
      expect(r.confirmations.length, 2);
      expect(r.confirmations.map((c) => c.id).toSet().length, 2);
      expect(r.manips.every((m) => m.primary && m.sharedWith == null), isTrue);
      for (final c in r.confirmations) {
        expect(c.sweepIds.length, 1);
      }
    });

    test('sweep tanpa konfirmasi tidak membuat konfirmasi; sweep yang kemudian gagal tetap tercatat satu konfirmasi', () {
      expect(_man(_d2()).confirmations, isEmpty);
      final d = _f().d;
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_bk(141, false)]);
      final r = _man(s);
      expect(r.manips.single.failReason, 'invalidated');
      expect(r.confirmations.length, 1);
    });

    test('mss vs choch: grade konfirmasi naik tanpa mengubah id', () {
      final s = _a(mss: true, confAt: 146);
      final early = _man(s, asOf: 143).confirmations.single, late = _man(s, asOf: 150).confirmations.single;
      expect(early.id, late.id);
      expect(early.grade, 'choch');
      expect(late.grade, 'mss');
    });

    test('primer ditentukan di tingkat AMD (tidak bergantung bendera Confluence)', () {
      // sweep di candle 139 tidak relevan (level jauh) tetapi memakai CHoCH yang sama dan lebih awal; sweep AMD pertama tetap primer
      final base = _shared();
      final d = base.d;
      final s = _Sc(d, [_ev(d, 139, true, _hi - 3.0, _hi + 2.0), ...base.ev], base.br);
      final r = _man(s);
      expect(r.manips.length, 2);
      expect(r.manips.first.primary, isTrue);
      expect(r.confirmations.single.primarySweepId, r.manips.first.id);
    });
  });

  group('Sweep tanpa konfirmasi / gagal', () {
    test('sweep + displacement tetapi tanpa CHoCH sampai jendela habis = SWEEP_FAILED(window)', () {
      final s = _d1();
      final m = _man(s).manips.single;
      expect(_codes(m), ['SWEEP_DETECTED@140', 'REVERSAL_POTENTIAL@142', 'SWEEP_FAILED@150']);
      expect(m.failReason, 'window');
      expect(m.grade, 'displacementOnly');
      expect(_man(s, asOf: 149).manips.single.failed, isFalse);
    });

    test('sweep tanpa rejection/displacement/CHoCH: hanya terdeteksi, lalu gagal pada akhir jendela', () {
      final s = _d2();
      final m = _man(s).manips.single;
      expect(m.rejection, isFalse);
      expect(_codes(m), ['SWEEP_DETECTED@140', 'SWEEP_FAILED@150']);
      expect(m.failReason, 'window');
      expect(m.grade, 'none');
      final early = _man(s, asOf: 145).manips.single;
      expect(_codes(early), ['SWEEP_DETECTED@140']); // belum "gagal": jendela belum habis
    });

    test('sweep lalu breakout SEARAH (sweep gagal -> breakout): SWEEP_FAILED(breakout) + AmdBreakout bertaut', () {
      final s = _f();
      final r = _man(s);
      final m = r.manips.single;
      expect(m.failReason, 'breakout');
      expect(_codes(m), ['SWEEP_DETECTED@140', 'REJECTION_OBSERVED@140', 'REVERSAL_POTENTIAL@142', 'SWEEP_FAILED@147']);
      final b = r.breakouts.single;
      expect(b.up, isTrue);
      expect(b.breachIdx, 144);
      expect(b.knownIdx, 147);
      expect(b.afterSweepId, m.id);
      expect(b.withPriorMomentum, isFalse); // baseline sebelum range turun; breakout naik = berlawanan
      expect(b.id, 'AMD:BRK:${_acc(_f1).active!.id.substring(8)}');
    });

    test('sweep sudah terkonfirmasi lalu range patah ke sisi yang disapu = SWEEP_FAILED(invalidated)', () {
      final d = _f().d;
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], [_bk(141, false)]);
      final m = _man(s).manips.single;
      expect(m.failReason, 'invalidated');
      expect(m.confirmed, isTrue); // riwayat konfirmasi tetap tercatat
      expect(_codes(m).last, 'SWEEP_FAILED@147');
    });

    test('breakout ke arah BERLAWANAN dengan sweep tidak menggagalkan sweep itu', () {
      final d = [..._f1, _up(140), ..._fill(141, 3, 990.0), ..._brk(144, [977, 976, 975, 974], 986.5)];
      final s = _Sc(d, [_ev(d, 140, true, _hi - 0.1, 993.0)], []);
      final r = _man(s);
      expect(r.manips.single.failReason, isNull);
      expect(r.breakouts.single.up, isFalse);
      expect(r.breakouts.single.afterSweepId, isNull);
    });
  });

  group('Breakout valid tanpa sweep', () {
    test('breakout atas: BREAKOUT_VALID, bukan manipulasi', () {
      final r = _man(_g());
      expect(r.manips, isEmpty);
      final b = r.breakouts.single;
      expect(b.up, isTrue);
      expect(b.breachIdx, 144);
      expect(b.knownIdx, 147);
      expect(b.afterSweepId, isNull);
      expect(b.toMap()['status'], 'BREAKOUT_VALID');
    });
    test('breakout bawah searah momentum sebelumnya (baseline turun)', () {
      final b = _man(_h()).breakouts.single;
      expect(b.up, isFalse);
      expect(b.withPriorMomentum, isTrue);
    });
    test('belum dinyatakan breakout sebelum range patah (asOf < 147)', () {
      expect(_man(_g(), asOf: 146).breakouts, isEmpty);
      expect(_man(_g(), asOf: 147).breakouts.length, 1);
    });
  });

  group('Relevansi (filter AMD)', () {
    _Sc withEv(LiqEvent Function(List<Candle>) mk) {
      final d = _a().d;
      return _Sc(d, [mk(d)], []);
    }

    test('level jauh dari batas range => bukan sweep range', () {
      expect(_man(withEv((d) => _ev(d, 140, true, _hi - 2.0, 993.0))).manips, isEmpty);
    });
    test('toleransi batas = edgeTolAtr x atrRef (batas tepat)', () {
      final atr = _acc(_f1).active!.atrRef;
      final tol = const AmdManipParams().edgeTolAtr * atr;
      expect(_man(withEv((d) => _ev(d, 140, true, _hi - tol * 0.97, 993.0))).manips.length, 1);
      expect(_man(withEv((d) => _ev(d, 140, true, _hi - tol * 1.03, 993.0))).manips, isEmpty);
    });
    test('ekstrem tidak melewati batas range => bukan sweep range', () {
      expect(_man(withEv((d) => _ev(d, 140, true, _hi - 0.1, _hi - 0.05))).manips, isEmpty);
    });
    test('kejadian breakout (bukan sweep) diabaikan; breakout hanya dari hasil Accumulation', () {
      expect(_man(withEv((d) => _ev(d, 140, true, _hi - 0.1, 993.0, kind: LiqKind.breakout))).manips, isEmpty);
    });
    test('sweep sebelum range CONFIRMED (indeks <= confirmedIdx) diabaikan', () {
      expect(_man(withEv((d) => _ev(d, 95, true, _hi - 0.1, _hi + 1))).manips, isEmpty);
    });
    test('range masih DEVELOPING pada asOf => tidak ada manipulasi', () {
      final s = withEv((d) => _ev(d, 96, true, _hi - 0.1, _hi + 1));
      final r = _man(s, asOf: 99);
      expect(_acc(s.d, asOf: 99).active!.status, AmdAccStatus.developing);
      expect(r.manips, isEmpty);
    });
    test('sweep di luar masa hidup range (sesudah range berakhir) diabaikan', () {
      // range _g berakhir 147; kejadian pada 148+ tidak ada; gunakan data yang diperpanjang
      final d = [..._g().d, ..._brk(148, [999, 1000], 998)];
      final s = _Sc(d, [_ev(d, 149, true, _hi - 0.1, 1001)], []);
      expect(_man(s).manips, isEmpty);
    });
  });

  group('Gap dan data tidak lengkap', () {
    test('gap sebelum konfirmasi => SWEEP_FAILED(gap); bukti sesudah gap tidak dipercaya', () {
      final s = _gap();
      expect(_acc(s.d).ended.single.endReason, 'gap');
      final m = _man(s).manips.single;
      expect(_codes(m), ['SWEEP_DETECTED@140', 'REJECTION_OBSERVED@140', 'SWEEP_FAILED@142']);
      expect(m.failReason, 'gap');
      expect(m.confirmed, isFalse);
    });
    test('data kosong / asOf=-1 / satu candle: aman', () {
      final r0 = amdManipulation(<Candle>[], tf: '5m', acc: amdAccumulation(<Candle>[], tf: '5m'), events: const [], breaks: const []);
      expect(r0.asOf, -1);
      expect(r0.manips, isEmpty);
      final one = [_f1.first];
      final r1 = amdManipulation(one, tf: '5m', acc: amdAccumulation(one, tf: '5m'), events: const [], breaks: const []);
      expect(r1.manips, isEmpty);
      expect(r1.breakouts, isEmpty);
    });
    test('kejadian dengan confirmedAt > asOf tidak dipakai (data terpotong)', () {
      final s = _a(breakTo: 144);
      final r = _man(s, asOf: 139);
      expect(r.manips, isEmpty);
      expect(r.asOf, 139);
    });
  });

  group('Kausalitas: prefix (bukti hanya bertambah) dan poison (candle sesudah asOf tidak berpengaruh)', () {
    final scs = <String, _Sc>{
      'konfirmasi-bertahap': _a(breakTo: 144),
      'mss-tertunda': _a(mss: true, confAt: 146),
      'displacement-lalu-gagal': _d1(),
      'tanpa-bukti': _d2(),
      'sweep-lalu-breakout': _f(),
      'breakout-tanpa-sweep': _g(),
      'gap': _gap(),
      'sweep-bawah': _e(),
      'dua-sweep-satu-choch': _shared(),
    };
    scs.forEach((name, s) {
      test('prefix: $name', () {
        final n = s.d.length;
        AmdManipResult? prev;
        for (var a = 136; a < n; a++) {
          final cur = _man(s, asOf: a);
          for (final m in cur.manips) {
            for (final e in m.events) {
              expect(e.knownIdx <= a, isTrue, reason: '$name asOf=$a ${e.id}');
            }
          }
          // titik asOf sebelumnya: semua bukti lama tetap ada dengan waktu yang sama
          if (prev != null) _subset(prev, cur, '$name ${a - 1}->$a');
          prev = cur;
        }
        // memotong data (d[0..a]) = memakai asOf=a pada data penuh
        for (final a in [141, 144, 147, 150]) {
          if (a >= n) continue;
          final cut = s.d.sublist(0, a + 1);
          final r1 = _man(s, d: cut, asOf: a), r2 = _man(s, asOf: a);
          expect(jsonEncode(r1.toMap()), jsonEncode(r2.toMap()), reason: '$name potong a=$a');
        }
      });
      test('poison: $name', () {
        final n = s.d.length;
        for (var a = 138; a < n; a += 2) {
          final poisoned = [
            ...s.d.sublist(0, a + 1),
            for (final c in s.d.sublist(a + 1)) Candle(c.t, c.o * 3, c.h * 5, c.l * 0.1, c.c * 0.5, 0),
          ];
          final clean = _man(s, asOf: a), dirty = _man(s, d: poisoned, asOf: a);
          expect(jsonEncode(dirty.toMap()), jsonEncode(clean.toMap()), reason: '$name asOf=$a');
        }
      });
    });
  });
}
