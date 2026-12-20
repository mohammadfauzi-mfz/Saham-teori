import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/amd/amd_accumulation.dart';
import 'package:saham_teori/amd/amd_params.dart';
import 'package:saham_teori/data.dart' show Candle;
import 'package:saham_teori/smc.dart' show SmcParams, EqLevel;

// Fixture sintetis deterministik (LCG). Ini UJI UNIT logika, bukan backtest: data backtest hanya Deriv nyata (tools/ riset).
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

/// Segmen volatil (acak) sebagai baseline kompresi.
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

/// Osilasi sinus di sekitar close terakhir [prev] (range sideways).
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

List<Candle> _noise(List<Candle> prev, int n, {double vol = 3.0, int seed = 9}) {
  final g = _Lcg(seed);
  final out = <Candle>[];
  var p = prev.last.c;
  for (var k = 0; k < n; k++) {
    final c = p + (g.r() - 0.5) * 2 * vol;
    final wu = g.r() * vol * 0.5, wd = g.r() * vol * 0.5;
    out.add(_mk(prev.length + k, p, c, wu, wd));
    p = c;
  }
  return out;
}

/// Breakout: close naik terus di atas [hi] dan bertahan.
List<Candle> _breakout(List<Candle> prev, double hi, {int n = 8}) {
  final out = <Candle>[];
  var p = prev.last.c;
  for (var k = 0; k < n; k++) {
    final c = hi + 0.5 + k * 0.8;
    out.add(_mk(prev.length + k, p, c, 0.2, 0.2));
    p = c;
  }
  return out;
}

/// Salinan dengan celah waktu [minutes] mulai indeks [fromIdx] (candle hilang).
List<Candle> _gap(List<Candle> d, int fromIdx, int minutes) => [
      for (var i = 0; i < d.length; i++)
        Candle(i >= fromIdx ? d[i].t.add(Duration(minutes: minutes)) : d[i].t, d[i].o, d[i].h, d[i].l, d[i].c, d[i].v)
    ];

AmdAccResult _run(List<Candle> d, {int? asOf, int from = 0, List<EqLevel> eq = const []}) =>
    amdAccumulation(d, tf: '5m', asOf: asOf, from: from, eq: eq);

void main() {
  final base = _pre(80);
  final f1 = [...base, ..._ranging(base, 60)]; // 140 candle: volatil lalu range
  final r1 = _run(f1).active!;

  group('AmdParams', () {
    test('nilai awal sesuai dokumen rancangan (bagian 3.2)', () {
      const p = AmdParams();
      expect(p.minBars, 20);
      expect(p.widthAtrMin, 1.5);
      expect(p.widthAtrMax, 6.0);
      expect(p.touchTolAtr, 0.15);
      expect(p.minTouches, 2);
      expect(p.minTouchGap, 3);
      expect(p.closeBufAtr, 0.25);
      expect(p.compression, 1.0);
      expect(p.baseBars, 50);
      expect(p.edgeStabilityAtr, 0.5);
      expect(p.eqBonusAtr, 0.5);
      // tambahan penelitian (diakui)
      expect(p.driftMax, 0.5);
      expect(p.minMidCross, 2);
      expect(p.maxBars, 200);
      expect(p.developMaxBars, 40);
      expect(p.developMaxBars, 2 * p.minBars); // a priori
      expect(p.validate(), isEmpty);
    });
    test('sweepSlowMax selaras SmcParams.sweepSlowMax', () {
      expect(const AmdParams().sweepSlowMax, SmcParams.sweepSlowMax);
    });
    test('sidik memuat SEMUA parameter (termasuk tambahan penelitian)', () {
      final f = const AmdParams().fingerprint;
      for (final k in ['driftMax', 'minMidCross', 'maxBars', 'developMaxBars', 'minBars', 'sweepSlowMax']) {
        expect(f, contains('$k='), reason: k);
      }
      expect(const AmdParams().toMap().length, 17); // version + 16 parameter
    });
    test('sidik konfigurasi stabil dan berubah bila parameter berubah', () {
      expect(const AmdParams().fingerprint, const AmdParams().fingerprint);
      expect(const AmdParams().fingerprint, contains('version=amd-p2'));
      expect(const AmdParams(minBars: 25).fingerprint, isNot(const AmdParams().fingerprint));
    });
    test('validate menangkap konfigurasi tidak valid', () {
      expect(const AmdParams(minBars: 2).validate(), isNotEmpty);
      expect(const AmdParams(widthAtrMin: 5, widthAtrMax: 2).validate(), isNotEmpty);
      expect(const AmdParams(maxBars: 5).validate(), isNotEmpty);
      expect(const AmdParams(developMaxBars: 0).validate(), isNotEmpty);
    });
  });

  group('Accumulation: deteksi dasar', () {
    test('range valid: DEVELOPING lalu CONFIRMED, id dan event terdefinisi', () {
      expect(r1.status, AmdAccStatus.confirmed);
      expect(r1.startIdx, inInclusiveRange(55, 100));
      expect(r1.detectedIdx, greaterThanOrEqualTo(r1.startIdx + 19));
      expect(r1.confirmedIdx!, greaterThanOrEqualTo(r1.detectedIdx));
      expect(r1.touchesHi, greaterThanOrEqualTo(2));
      expect(r1.touchesLo, greaterThanOrEqualTo(2));
      expect(r1.widthAtr, inInclusiveRange(1.5, 6.0));
      expect(r1.compression, lessThanOrEqualTo(1.0));
      expect([for (final e in r1.events) e.type], ['DEVELOPING', 'CONFIRMED']);
      expect(r1.id, startsWith('AMD:ACC:5m:'));
      expect(r1.events.first.id, '${r1.id}:DEVELOPING');
      expect(r1.eqSupport, isFalse);
    });

    test('event pengetahuan: knownIdx = candle bukti, knownT = waktu CLOSE candle itu', () {
      final e = r1.events.first;
      expect(e.knownIdx, r1.detectedIdx);
      expect(e.knownT, f1[e.knownIdx].t.add(const Duration(minutes: 5)));
    });

    test('tren tanpa sideways (false accumulation) tidak menjadi range', () {
      final g = _Lcg(3);
      final t = <Candle>[];
      var p = 1000.0;
      for (var k = 0; k < 220; k++) {
        final c = p + 1.2 + (g.r() - 0.5) * 1.0;
        final wu = g.r() * 0.4, wd = g.r() * 0.4;
        t.add(_mk(k, p, c, wu, wd));
        p = c;
      }
      final r = _run(t);
      expect(r.active, isNull);
      expect(r.ended, isEmpty);
    });

    test('terlalu lebar (> widthAtrMax) tidak terdeteksi', () {
      final r = _run([...base, ..._ranging(base, 60, half: 14)]);
      expect(r.active, isNull);
      expect(r.ended, isEmpty);
    });

    test('terlalu sempit: tidak pernah CONFIRMED', () {
      final r = _run([...base, ..._ranging(base, 60, half: 0.6)]);
      expect(r.active?.status, isNot(AmdAccStatus.confirmed));
    });

    test('data terlalu pendek: tidak ada range', () {
      expect(_run(f1.sublist(0, 60)).active, isNull);
      expect(amdAccumulation(<Candle>[], tf: '5m').asOf, -1);
    });

    test('bukti EQH/EQL hanya dihitung bila sudah terkonfirmasi pada asOf', () {
      final hi95 = _run(f1, asOf: 95).active!.hi;
      final known = EqLevel(true, hi95, [70, 80], 0.1, 3); // confirmedAt = 83 <= 95
      final late = EqLevel(true, hi95, [70, 100], 0.1, 3); // confirmedAt = 103 > 95
      expect(_run(f1, asOf: 95, eq: [known]).active!.eqHi, isTrue);
      expect(_run(f1, asOf: 95, eq: [late]).active!.eqHi, isFalse);
      expect(_run(f1, asOf: 95, eq: [known]).active!.status, _run(f1, asOf: 95).active!.status); // tidak memengaruhi status
    });
  });

  group('Accumulation: breakout, sweep, dan false reversal (persyaratan B)', () {
    test('BREAKOUT VALID: close tetap di luar sampai candle ke-3 sesudah breach -> range INVALIDATED (bukan sweep)', () {
      final f3 = [...f1, ..._breakout(f1, r1.hi)];
      final r = _run(f3);
      expect(r.active, isNull);
      expect(r.ended, hasLength(1));
      final e = r.ended.single;
      expect(e.status, AmdAccStatus.invalidated);
      expect(e.endReason, 'breakout');
      expect(e.endIdx! - e.breachIdx!, SmcParams.sweepSlowMax);
      expect(e.events.last.type, 'INVALIDATED');
    });

    test('SWEEP CEPAT (wick keluar, close di dalam): range tetap hidup, probe tercatat', () {
      final p0 = f1.last.c;
      final spike = Candle(_t0.add(Duration(minutes: 5 * f1.length)), p0, r1.hi + 2.0, p0 - 0.2, p0 + 0.1, 100);
      final f4 = [...f1, spike, ..._ranging([...f1, spike], 10, seed: 5)];
      final r = _run(f4).active!;
      expect(r.status, AmdAccStatus.confirmed);
      expect(r.id, r1.id);
      expect(r.probes, greaterThan(r1.probes));
    });

    test('SWEEP LAMBAT (2 close di luar lalu kembali ke dalam): bukan invalidasi', () {
      final ext = <Candle>[];
      var p = f1.last.c;
      for (final c in [r1.hi + 1.5, r1.hi + 1.6]) {
        ext.add(_mk(f1.length + ext.length, p, c, 0.1, 0.1));
        p = c;
      }
      ext.add(_mk(f1.length + ext.length, p, r1.hi - 1.0, 0.1, 0.1));
      final r = _run([...f1, ...ext]);
      expect(r.ended, isEmpty);
      expect(r.active!.status, AmdAccStatus.confirmed);
      expect(r.active!.probes, greaterThan(r1.probes));
    });

    test('FALSE REVERSAL: sweep lalu breakout searah momentum -> range INVALIDATED breakout, tidak dianggap reversal', () {
      final p0 = f1.last.c;
      final spike = Candle(_t0.add(Duration(minutes: 5 * f1.length)), p0, r1.hi + 2.0, p0 - 0.2, p0 + 0.1, 100);
      final s1 = [...f1, spike];
      final s2 = [...s1, ..._ranging(s1, 6, seed: 5)];
      final s3 = [...s2, ..._breakout(s2, r1.hi)];
      final r = _run(s3);
      expect(r.active, isNull);
      expect(r.ended.single.endReason, 'breakout');
      expect(r.ended.single.probes, greaterThanOrEqualTo(1)); // sweep sebelumnya tercatat sebagai probe
    });
  });

  group('Accumulation: gap dan data hilang', () {
    test('gap di tengah range aktif -> INVALIDATED alasan gap', () {
      final r = _run(_gap(f1, 100, 10));
      expect(r.ended.single.endReason, 'gap');
      expect(r.ended.single.endIdx, 100);
      expect(r.active, isNull);
    });

    test('gap di awal: jendela tidak boleh melintasi gap (butuh baseline kontigu baru)', () {
      final r = _run(_gap(f1, 60, 10));
      final all = [...r.ended, if (r.active != null) r.active!];
      for (final x in all) {
        expect(x.startIdx, greaterThanOrEqualTo(60 + 50 + 1)); // baseline 50 candle + candle pertama sesudah gap
      }
    });
  });

  group('Accumulation: kausalitas, determinisme, repainting', () {
    test('POISON: mengganti seluruh candle SESUDAH asOf tidak mengubah hasil (tanpa look-ahead)', () {
      for (var t = 60; t < f1.length; t++) {
        final poisoned = [
          ...f1.sublist(0, t + 1),
          for (var i = t + 1; i < f1.length; i++) Candle(f1[i].t, 5000, 9000, 1, 5000, 1),
        ];
        expect(_run(poisoned, asOf: t).toMap(), _run(f1, asOf: t).toMap(), reason: 'asOf=$t');
      }
    });

    test('PREFIX: hasil pada asOf=t dari data penuh == hasil dari data terpotong di t', () {
      for (var t = 55; t < f1.length; t++) {
        expect(_run(f1.sublist(0, t + 1)).toMap(), _run(f1, asOf: t).toMap(), reason: 't=$t');
      }
    });

    test('PREFIX pada rangkaian panjang (range, breakout, noise, range baru)', () {
      var s = [...base, ..._ranging(base, 60)];
      s = [...s, ..._breakout(s, r1.hi)];
      s = [...s, ..._noise(s, 70)];
      s = [...s, ..._ranging(s, 60, seed: 21)];
      for (var t = 60; t < s.length; t += 3) {
        expect(_run(s.sublist(0, t + 1)).toMap(), _run(s, asOf: t).toMap(), reason: 't=$t');
      }
    });

    test('DETERMINISME: dua panggilan identik; id event unik; tiap tipe paling banyak sekali per range', () {
      final a = _run(f1).toMap(), b = _run(f1).toMap();
      expect(a, b);
      var s = [...base, ..._ranging(base, 60)];
      s = [...s, ..._breakout(s, r1.hi)];
      final r = _run(s);
      final ids = <String>[];
      for (final x in [...r.ended, if (r.active != null) r.active!]) {
        final types = [for (final e in x.events) e.type];
        expect(types.toSet().length, types.length);
        ids.addAll([for (final e in x.events) e.id]);
      }
      expect(ids.toSet().length, ids.length);
    });

    test('id range tidak bergeser selama range hidup (awal dikunci)', () {
      final id0 = _run(f1, asOf: 95).active!.id;
      for (var t = 95; t < f1.length; t++) {
        expect(_run(f1, asOf: t).active!.id, id0, reason: 't=$t');
      }
    });

    test('KESTABILAN TITIK AWAL: range aktif akhir sama untuk from berbeda', () {
      var s = [...base, ..._ranging(base, 60)];
      s = [...s, ..._breakout(s, r1.hi)];
      s = [...s, ..._noise(s, 70)];
      s = [...s, ..._ranging(s, 60, seed: 21)];
      final ref = _run(s).active!.toMap();
      for (final f in [13, 37, 60]) {
        expect(_run(s, from: f).active!.toMap(), ref, reason: 'from=$f');
      }
    });

    test('asOf melebihi data dibatasi ke candle terakhir; hasil sama dengan asOf default', () {
      expect(_run(f1, asOf: 9999).toMap(), _run(f1).toMap());
    });

    test('hasil membawa sidik parameter', () {
      expect(_run(f1).paramsFingerprint, const AmdParams().fingerprint);
    });
  });

  group('Accumulation: DEVELOPING tidak boleh memblokir deteksi berikutnya', () {
    // sempit-palsu (40) -> noise volatil (70) -> range nyata lebar (70)
    final a = [...base, ..._ranging(base, 40, half: 0.6)];
    final b = [...a, ..._noise(a, 70)];
    final g2 = [...b, ..._ranging(b, 70, half: 4.5, seed: 17)];

    test('tanpa batas waktu (perilaku lama): range DEVELOPING palsu menahan sampai akhir data', () {
      final r = amdAccumulation(g2, tf: '5m', p: const AmdParams(developMaxBars: 100000));
      expect(r.active, isNotNull);
      expect(r.active!.status, AmdAccStatus.developing);
      expect(r.active!.confirmedIdx, isNull);
    });

    test('dengan developMaxBars: yang tak terkonfirmasi dilepas dan range nyata terdeteksi + CONFIRMED', () {
      final r = _run(g2);
      final unconf = [for (final x in r.ended) if (x.endReason == 'unconfirmed') x];
      expect(unconf, isNotEmpty);
      for (final x in unconf) {
        expect(x.endIdx! - x.detectedIdx, const AmdParams().developMaxBars);
        expect(x.confirmedIdx, isNull);
        expect(x.status, AmdAccStatus.invalidated);
        expect(x.events.last.type, 'INVALIDATED');
      }
      expect(r.active, isNotNull);
      expect(r.active!.status, AmdAccStatus.confirmed);
      expect(r.active!.startIdx, greaterThanOrEqualTo(200)); // range nyata ada di akhir rangkaian
    });

    test('INVARIAN: pada setiap asOf tidak ada range DEVELOPING yang lebih tua dari developMaxBars', () {
      for (var t = 60; t < g2.length; t++) {
        final x = _run(g2, asOf: t).active;
        if (x != null && x.status == AmdAccStatus.developing) {
          expect(t - x.detectedIdx, lessThan(const AmdParams().developMaxBars), reason: 't=$t');
        }
      }
    });

    test('tracker bebas penuh: range berikutnya mulai SESUDAH akhir/breach range sebelumnya (tanpa status tertinggal)', () {
      final r = _run(g2);
      final all = [...r.ended, if (r.active != null) r.active!]..sort((p, q) => p.startIdx.compareTo(q.startIdx));
      for (var k = 1; k < all.length; k++) {
        final prev = all[k - 1];
        expect(all[k].startIdx, greaterThan(prev.breachIdx ?? prev.endIdx!), reason: '${prev.id} -> ${all[k].id}');
      }
    });

    test('CONFIRMED tidak terpengaruh batas DEVELOPING (hasil F1 sama dengan developMaxBars sangat besar)', () {
      final x = amdAccumulation(f1, tf: '5m', p: const AmdParams(developMaxBars: 100000)).toMap();
      final y = _run(f1).toMap();
      expect((x['active'] as Map)['status'], (y['active'] as Map)['status']);
      expect((x['active'] as Map)['confirmedIdx'], (y['active'] as Map)['confirmedIdx']);
      expect((x['active'] as Map)['startIdx'], (y['active'] as Map)['startIdx']);
    });

    test('kausal: PREFIX dan POISON pada rangkaian dengan pelepasan unconfirmed', () {
      for (var t = 60; t < g2.length; t += 2) {
        expect(_run(g2.sublist(0, t + 1)).toMap(), _run(g2, asOf: t).toMap(), reason: 'prefix t=$t');
        final poisoned = [
          ...g2.sublist(0, t + 1),
          for (var i = t + 1; i < g2.length; i++) Candle(g2[i].t, 5000, 9000, 1, 5000, 1),
        ];
        expect(_run(poisoned, asOf: t).toMap(), _run(g2, asOf: t).toMap(), reason: 'poison t=$t');
      }
    });
  });
}
