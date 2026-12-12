import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/ob_config.dart';
import 'package:saham_teori/ob_confirm.dart';
import 'package:saham_teori/smc.dart';

final _t0 = DateTime.utc(2026, 1, 5, 10);
final _since = DateTime.utc(2026, 1, 5, 9);

List<Candle> mk(List<List<double>> r, {double m = 0}) => [
      for (var i = 0; i < r.length; i++)
        m == 0
            ? Candle(_t0.add(Duration(minutes: 5 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 0)
            : Candle(_t0.add(Duration(minutes: 5 * i)), m - r[i][0], m - r[i][2], m - r[i][1], m - r[i][3], 0)
    ];

// Simulasi BUY (lihat Simulasi_OB_Fibonacci.xlsx): zona OB 2661-2664, ATR entry 1,2.
const base = <List<double>>[
  [2665.8, 2666.2, 2664.9, 2665.0], // e0
  [2665.0, 2665.2, 2663.6, 2663.9], // e1 SENTUH zona
  [2663.9, 2664.4, 2662.6, 2663.0],
  [2663.0, 2664.6, 2662.8, 2664.4],
  [2664.4, 2665.1, 2663.9, 2664.9], // e4 swing high lebih rendah 2665,1
  [2664.9, 2665.0, 2664.1, 2664.3],
];
const brkC = <double>[2664.4, 2667.6, 2664.2, 2667.4]; // CHoCH: body 3,0 = 2,5 x ATR, rasio 0,88
const follow = <double>[2667.4, 2668.4, 2666.6, 2668.0]; // tindak lanjut bertahan

SmcBreak choch(int to, double p, {required bool bull, bool disp = true}) {
  final b = SmcBreak(to - 2, to, p, bull, true, prevTrend: bull ? -1 : 1, closeP: p);
  if (disp) {
    b
      ..dirOk = true
      ..dispBodyAtr = true
      ..dispRatio = true;
  }
  return b;
}

List<List<double>> seqOk() => [...base, brkC, follow];

ObConfirm run(List<Candle> e, List<SmcBreak> b, {bool bull = true, double lo = 2661, double hi = 2664, bool valid = true, DateTime? since}) =>
    evalObConfirm(e, b, bull: bull, zLo: lo, zHi: hi, since: since ?? _since, obValid: valid);

const _dur = Duration(minutes: 5);

/// Dengan pengaman candle close + batas kesegaran. Candle tindak lanjut idx 7 dibuka _t0+35m, close _t0+40m.
ObConfirm runAt(List<Candle> e, List<SmcBreak> b, DateTime now, {Duration? maxAge = const Duration(minutes: 45), bool bull = true}) =>
    evalObConfirm(e, b, bull: bull, zLo: 2661, zHi: 2664, since: _since, candleDur: _dur, now: now, maxAge: maxAge);

final _close7 = _t0.add(const Duration(minutes: 40));

void main() {
  tearDown(() {
    ObConfig.confirmMaxCandles = 24;
  });

  group('S1: OB tetap sah sampai candle entry close terakhir', () {
    test('OB gugur SETELAH candle tindak lanjut (close di bawah zona) = invalid, bukan confirmed', () {
      final e = mk([...seqOk(), [2668.0, 2668.1, 2659.0, 2660.0]]);
      final r = runAt(e, [choch(6, 2665.1, bull: true)], _close7.add(const Duration(minutes: 10)));
      expect(r.state, ObConfirmState.invalid);
      expect(r.confirmed, isFalse);
    });

    test('negatif: sumbu menembus sisi jauh tetapi close tetap di atas = masih confirmed', () {
      final e = mk([...seqOk(), [2668.0, 2668.1, 2660.0, 2662.0]]);
      expect(runAt(e, [choch(6, 2665.1, bull: true)], _close7.add(const Duration(minutes: 10))).state, ObConfirmState.confirmed);
    });

    test('candle penembus yang BELUM close tidak menggugurkan OB (tanpa look-ahead)', () {
      final e = mk([...seqOk(), [2668.0, 2668.1, 2659.0, 2660.0]]); // idx 8 dibuka _t0+40m, close _t0+45m
      final b = [choch(6, 2665.1, bull: true)];
      expect(runAt(e, b, _t0.add(const Duration(minutes: 42))).state, ObConfirmState.confirmed); // belum close: diabaikan
      expect(runAt(e, b, _t0.add(const Duration(minutes: 45))).state, ObConfirmState.invalid); // sesudah close: gugur
    });

    test('OB sah (mirror SELL): close menembus sisi jauh atas sesudah tindak lanjut = invalid', () {
      final e = mk([...seqOk(), [2668.0, 2668.1, 2659.0, 2660.0]], m: 5330);
      final r = evalObConfirm(e, [choch(6, 5330 - 2665.1, bull: false)],
          bull: false, zLo: 5330 - 2664, zHi: 5330 - 2661, since: _since, candleDur: _dur, now: _close7.add(const Duration(minutes: 10)), maxAge: const Duration(minutes: 45));
      expect(r.state, ObConfirmState.invalid);
    });
  });

  group('S1: batas kesegaran konfirmasi (dari WAKTU CLOSE candle tindak lanjut)', () {
    final e = mk(seqOk());
    final b = [choch(6, 2665.1, bull: true)];

    test('tepat 45 menit sejak close = confirmed; 45 menit + 1 menit = stale', () {
      expect(runAt(e, b, _close7.add(const Duration(minutes: 45))).state, ObConfirmState.confirmed);
      final s = runAt(e, b, _close7.add(const Duration(minutes: 46)));
      expect(s.state, ObConfirmState.stale);
      expect(s.confirmed, isFalse);
    });

    test('dihitung dari close, bukan dari waktu buka candle tindak lanjut', () {
      // buka idx 7 = _t0+35m; 49m59d sejak buka = 44m59d sejak close -> masih segar
      final now = _t0.add(const Duration(minutes: 35, seconds: 49 * 60 + 59));
      expect(runAt(e, b, now).state, ObConfirmState.confirmed);
    });

    test('jauh sesudahnya = stale; tanpa batas (maxAge null) perilaku lama', () {
      expect(runAt(e, b, _close7.add(const Duration(hours: 5))).state, ObConfirmState.stale);
      expect(runAt(e, b, _close7.add(const Duration(hours: 5)), maxAge: null).state, ObConfirmState.confirmed);
    });

    test('dapat dikonfigurasi lewat ObConfig.confirmMaxAgeMinutes', () {
      expect(ObConfig.confirmMaxAgeMinutes, 45);
      final m = Duration(minutes: ObConfig.confirmMaxAgeMinutes);
      expect(runAt(e, b, _close7.add(const Duration(minutes: 30)), maxAge: m).state, ObConfirmState.confirmed);
    });
  });

  group('S1: kandidat MSS paling baru', () {
    // idx 8-10: candle antara, break kedua di idx 9 (level 2668,5), tindak lanjut idx 10
    final rows = <List<double>>[
      ...seqOk(),
      [2668.0, 2668.3, 2667.0, 2667.8],
      [2667.8, 2671.0, 2667.6, 2670.5],
      [2670.5, 2671.5, 2669.9, 2671.0],
    ];
    final close10 = _t0.add(const Duration(minutes: 55));
    final both = [choch(6, 2665.1, bull: true), choch(9, 2668.5, bull: true)];

    test('dua kandidat segar: dipilih yang paling baru', () {
      final r = runAt(mk(rows), both, close10.add(const Duration(minutes: 5)));
      expect(r.state, ObConfirmState.confirmed);
      expect(r.breakIdx, 9);
      expect(r.confirmIdx, 10);
    });

    test('kandidat lama basi, kandidat baru valid dan segar = confirmed dari yang baru', () {
      final now = close10.add(const Duration(minutes: 40)); // lama: 55 menit (basi), baru: 40 menit
      final r = runAt(mk(rows), both, now);
      expect(r.state, ObConfirmState.confirmed);
      expect(r.confirmIdx, 10);
    });

    test('keduanya basi = stale', () {
      expect(runAt(mk(rows), both, close10.add(const Duration(minutes: 50))).state, ObConfirmState.stale);
    });

    test('kandidat baru tidak bertahan (sumbu masuk zona): kandidat lama yang segar dipakai', () {
      final bad = [...rows.sublist(0, 10), [2670.5, 2671.5, 2663.0, 2671.0]];
      final r = runAt(mk(bad), both, _close7.add(const Duration(minutes: 20)));
      expect(r.state, ObConfirmState.confirmed);
      expect(r.confirmIdx, 7);
    });

    test('kandidat terbaru tidak mengabaikan validitas OB: gugur sesudahnya = invalid untuk semua', () {
      final r = runAt(mk([...rows, [2671.0, 2671.1, 2659.0, 2660.0]]), both, close10.add(const Duration(minutes: 10)));
      expect(r.state, ObConfirmState.invalid);
    });

    test('kandidat terbaru tetap tunduk pada batas 24 candle (dikonfigurasi 8): kandidat lama dipakai', () {
      ObConfig.confirmMaxCandles = 8; // lama: 7-1=6 (ok); baru: 10-1=9 (lewat)
      final r = runAt(mk(rows), both, close10.add(const Duration(minutes: 5)), maxAge: null);
      expect(r.state, ObConfirmState.confirmed);
      expect(r.confirmIdx, 7);
    });

    test('semua kandidat melewati batas kandidat = expired', () {
      ObConfig.confirmMaxCandles = 5;
      expect(runAt(mk(rows), both, close10.add(const Duration(minutes: 5)), maxAge: null).state, ObConfirmState.expired);
    });

    test('syarat MSS tetap: CHoCH tanpa displacement pada kandidat baru tidak dihitung', () {
      final b2 = [choch(6, 2665.1, bull: true), choch(9, 2668.5, bull: true, disp: false)];
      expect(runAt(mk(rows), b2, close10.add(const Duration(minutes: 40))).state, ObConfirmState.stale); // hanya kandidat lama (basi)
    });
  });

  group('BUY dan SELL: urutan sentuh -> struktur -> displacement -> tindak lanjut', () {
    test('BUY: CONFIRMED di candle tindak lanjut', () {
      final r = run(mk(seqOk()), [choch(6, 2665.1, bull: true)]);
      expect(r.state, ObConfirmState.confirmed);
      expect(r.touchIdx, 1);
      expect(r.breakIdx, 6);
      expect(r.confirmIdx, 7);
    });

    test('SELL (cermin 5330, zona 2666-2669): CONFIRMED', () {
      final r = run(mk(seqOk(), m: 5330), [choch(6, 5330 - 2665.1, bull: false)], bull: false, lo: 5330 - 2664, hi: 5330 - 2661);
      expect(r.state, ObConfirmState.confirmed);
      expect(r.touchIdx, 1);
      expect(r.confirmIdx, 7);
    });
  });

  group('C tidak dikirim', () {
    test('hanya sentuhan + satu candle rejection', () {
      final e = mk([...base, [2663.9, 2664.7, 2662.5, 2664.5], [2664.5, 2664.9, 2663.9, 2664.6]]);
      final r = run(e, const []);
      expect(r.state, ObConfirmState.touched);
      expect(r.confirmed, isFalse);
    });

    test('break struktur tanpa displacement', () {
      final r = run(mk(seqOk()), [choch(6, 2665.1, bull: true, disp: false)]);
      expect(r.confirmed, isFalse);
      expect(r.state, ObConfirmState.touched);
    });

    test('displacement tetapi candle tindak lanjut kembali ke zona', () {
      final e = mk([...base, brkC, [2667.4, 2667.5, 2663.2, 2663.8]]);
      final r = run(e, [choch(6, 2665.1, bull: true)]);
      expect(r.state, ObConfirmState.failed);
    });

    test('candle tindak lanjut menutup di atas level tetapi sumbunya masuk zona: tidak bertahan', () {
      final e = mk([...base, brkC, [2667.4, 2668.4, 2663.5, 2668.0]]);
      expect(run(e, [choch(6, 2665.1, bull: true)]).state, ObConfirmState.failed);
    });

    test('OB gugur tanpa pernah disentuh (close di bawah zona lebih dulu) = invalid', () {
      final e = mk([[2660.5, 2660.8, 2659.5, 2659.9], ...seqOk()]);
      expect(run(e, [choch(7, 2665.1, bull: true)]).state, ObConfirmState.invalid);
    });

    test('candle entry yang dibuka tepat saat OB terbentuk ikut dihitung', () {
      final r = run(mk(seqOk()), [choch(6, 2665.1, bull: true)], since: _t0);
      expect(r.state, ObConfirmState.confirmed);
      expect(r.touchIdx, 1);
    });

    test('struktur + displacement di candle TERAKHIR: belum ada tindak lanjut close', () {
      final r = run(mk([...base, brkC]), [choch(6, 2665.1, bull: true)]);
      expect(r.state, ObConfirmState.structure);
      expect(r.confirmed, isFalse);
    });

    test('OB gugur (close di bawah zona) sebelum struktur', () {
      final e = mk([base[0], base[1], base[2], [2663.0, 2663.1, 2660.0, 2660.4], base[3], base[4], base[5], brkC, follow]);
      final r = run(e, [choch(7, 2665.1, bull: true)]);
      expect(r.state, ObConfirmState.invalid);
    });

    test('OB tidak sah di TF OB', () {
      expect(run(mk(seqOk()), [choch(6, 2665.1, bull: true)], valid: false).state, ObConfirmState.invalid);
    });

    test('struktur terjadi SEBELUM sentuhan tidak dihitung', () {
      final e = mk([
        [2670.0, 2672.0, 2669.5, 2671.5],
        [2671.5, 2674.0, 2671.0, 2673.8], // break di sini (indeks 1), di atas zona
        [2673.8, 2674.2, 2672.9, 2673.0],
        [2673.0, 2673.3, 2663.5, 2663.9], // sentuhan zona baru di indeks 3
        [2663.9, 2664.5, 2663.0, 2664.0],
      ]);
      final r = run(e, [choch(1, 2672.0, bull: true)]);
      expect(r.confirmed, isFalse);
    });

    test('sentuhan sebelum OB terbentuk tidak dihitung', () {
      final r = run(mk(seqOk()), [choch(6, 2665.1, bull: true)], since: DateTime.utc(2026, 1, 6));
      expect(r.state, ObConfirmState.waiting);
    });

    test('data TF entry kosong/pendek', () {
      expect(run(const [], const []).state, ObConfirmState.noData);
      expect(run(mk(base.sublist(0, 3)), const []).state, ObConfirmState.noData);
    });

    test('arah break berlawanan dengan OB tidak dihitung', () {
      final r = run(mk(seqOk()), [choch(6, 2665.1, bull: false)]);
      expect(r.confirmed, isFalse);
    });

    test('BOS (bukan CHoCH) tidak cukup', () {
      final b = SmcBreak(4, 6, 2665.1, true, false, prevTrend: 1, closeP: 2667.4)
        ..dirOk = true
        ..dispBodyAtr = true
        ..dispRatio = true;
      expect(run(mk(seqOk()), [b]).confirmed, isFalse);
    });
  });

  group('CHoCH dan MSS (definisi smc.dart: MSS = CHoCH + displacement)', () {
    test('MSS (CHoCH dengan displacement): typeName MSS, terkonfirmasi', () {
      final b = choch(6, 2665.1, bull: true);
      expect(b.typeName, 'MSS');
      expect(b.isMss, isTrue);
      expect(run(mk(seqOk()), [b]).confirmed, isTrue);
    });

    test('MSS lewat jalur FVG (displacement dari dispFvg) juga MSS', () {
      final b = SmcBreak(4, 6, 2665.1, true, true, prevTrend: -1, closeP: 2667.4)..dispFvg = true;
      expect(b.typeName, 'MSS');
      expect(run(mk(seqOk()), [b]).confirmed, isTrue);
    });

    test('CHoCH tanpa displacement: typeName CHoCH, TIDAK cukup', () {
      final b = choch(6, 2665.1, bull: true, disp: false);
      expect(b.typeName, 'CHoCH');
      expect(b.isMss, isFalse);
      expect(run(mk(seqOk()), [b]).confirmed, isFalse);
    });

    test('BOS dan INIT tidak dihitung walau ada displacement', () {
      final bos = SmcBreak(4, 6, 2665.1, true, false, prevTrend: 1, closeP: 2667.4)
        ..dirOk = true
        ..dispBodyAtr = true
        ..dispRatio = true;
      final init = SmcBreak(4, 6, 2665.1, true, true, prevTrend: 0, closeP: 2667.4)
        ..dirOk = true
        ..dispBodyAtr = true
        ..dispRatio = true;
      expect(bos.typeName, 'BOS');
      expect(init.typeName, 'INIT');
      expect(run(mk(seqOk()), [bos]).confirmed, isFalse);
      expect(run(mk(seqOk()), [init]).confirmed, isFalse);
    });
  });

  group('candle belum close tidak dipakai', () {
    test('candle tindak lanjut masih berjalan = belum confirmed; sesudah close = confirmed', () {
      final e = mk(seqOk());
      final b = [choch(6, 2665.1, bull: true)];
      const dur = Duration(minutes: 5);
      final open7 = e[7].t.add(const Duration(minutes: 2)); // candle 7 baru berjalan 2 menit
      final r1 = evalObConfirm(e, b, bull: true, zLo: 2661, zHi: 2664, since: _since, candleDur: dur, now: open7);
      expect(r1.confirmed, isFalse);
      expect(r1.state, ObConfirmState.structure);
      final r2 = evalObConfirm(e, b, bull: true, zLo: 2661, zHi: 2664, since: _since, candleDur: dur, now: e[7].t.add(dur));
      expect(r2.confirmed, isTrue);
    });
  });

  group('kedaluwarsa dapat dikonfigurasi', () {
    test('default 24 candle: terkonfirmasi', () {
      expect(ObConfig.confirmMaxCandles, 24);
      expect(run(mk(seqOk()), [choch(6, 2665.1, bull: true)]).confirmed, isTrue);
    });
    test('batas 5: tindak lanjut 6 candle sesudah sentuhan = EXPIRED', () {
      ObConfig.confirmMaxCandles = 5;
      expect(run(mk(seqOk()), [choch(6, 2665.1, bull: true)]).state, ObConfirmState.expired);
    });
    test('batas 6: masih terkonfirmasi (batas inklusif)', () {
      ObConfig.confirmMaxCandles = 6;
      expect(run(mk(seqOk()), [choch(6, 2665.1, bull: true)]).confirmed, isTrue);
    });
    test('tanpa struktur lebih dari batas = EXPIRED', () {
      ObConfig.confirmMaxCandles = 3;
      final e = mk([...base, [2664.3, 2664.9, 2664.0, 2664.5], [2664.5, 2664.9, 2664.1, 2664.4]]);
      expect(run(e, const []).state, ObConfirmState.expired);
    });
  });

  group('jendela entry mencakup sentuhan pertama (pemotongan 300 candle tidak mengubah hasil)', () {
    final d = [for (var i = 0; i < 120; i++) Candle(DateTime.utc(2026, 1, 5).add(Duration(minutes: 15 * i)), 1, 2, 0, 1, 0)];
    SmcZone zn(ZStatus st, {int? ft}) => SmcZone(100, 101, 1, 2, true, 'OB')
      ..status = st
      ..firstTouchIdx = ft;
    List<Candle> win(DateTime t) => [Candle(t, 1, 2, 0, 1, 0)];

    test('OB segar: jendela selalu mencakup (belum pernah disentuh)', () {
      expect(obWindowCoversTouch(d, zn(ZStatus.fresh), '15m', win(DateTime.utc(2026, 3, 1))), isTrue);
    });
    test('OB tersentuh: jendela harus mulai paling lambat pada akhir candle sentuhan pertama', () {
      final end = d[104].t.add(const Duration(minutes: 15));
      expect(obWindowCoversTouch(d, zn(ZStatus.touched, ft: 104), '15m', win(end)), isTrue);
      expect(obWindowCoversTouch(d, zn(ZStatus.touched, ft: 104), '15m', win(end.add(const Duration(minutes: 1)))), isFalse);
      expect(obWindowCoversTouch(d, zn(ZStatus.partial, ft: 104), '15m', win(end.subtract(const Duration(hours: 5)))), isTrue);
    });
    test('data tidak lengkap = tidak dievaluasi (konservatif)', () {
      expect(obWindowCoversTouch(d, zn(ZStatus.touched), '15m', win(DateTime.utc(2026, 1, 1))), isFalse);
      expect(obWindowCoversTouch(d, zn(ZStatus.touched, ft: 999), '15m', win(DateTime.utc(2026, 1, 1))), isFalse);
      expect(obWindowCoversTouch(d, zn(ZStatus.fresh), '15m', const <Candle>[]), isFalse);
    });
  });

  group('hanya candle close / tanpa look-ahead', () {
    test('konfirmasi tidak muncul sebelum candle tindak lanjut close, dan tidak berubah sesudahnya', () {
      final e = mk(seqOk());
      final b = [choch(6, 2665.1, bull: true)];
      final r = run(e, b);
      expect(r.confirmed, isTrue);
      expect(run(e.sublist(0, r.confirmIdx!), b).confirmed, isFalse); // satu candle sebelum close
      final more = [...seqOk(), [2668.0, 2669.0, 2667.5, 2668.8], [2668.8, 2669.2, 2668.0, 2668.1]];
      final r2 = run(mk(more), b);
      expect(r2.confirmed, isTrue);
      expect(r2.confirmIdx, r.confirmIdx);
      expect(r2.touchIdx, r.touchIdx);
    });
  });
}
