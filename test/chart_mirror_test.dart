import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/chart_mirror.dart';
import 'package:saham_teori/chart_snapshot.dart';
import 'package:saham_teori/charts.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/indicators.dart';
import 'package:saham_teori/keylevel.dart';
import 'package:saham_teori/smc.dart';
import 'package:saham_teori/theories.dart';

String src(String f) => File('lib/$f').readAsStringSync();

List<Candle> walk(int n, int seed, {bool utc = true, int stepMin = 15}) {
  final r = math.Random(seed);
  final t0 = utc ? DateTime.utc(2026, 1, 5) : DateTime(2026, 1, 5);
  var p = 1.1;
  final out = <Candle>[];
  for (var i = 0; i < n; i++) {
    final o = p, c = o + (r.nextDouble() - 0.5) * 0.006 + math.sin(i / 30) * 0.0008;
    out.add(Candle(t0.add(Duration(minutes: stepMin * i)), o, math.max(o, c) + r.nextDouble() * 0.002, math.min(o, c) - r.nextDouble() * 0.002, c,
        100 + r.nextDouble() * 50));
    p = c;
  }
  return out;
}

String fpSmc(Smc s) {
  final b = StringBuffer('${s.trend}|${s.trendMajor}|${s.price}|${s.atr}|${s.sweep}|${s.sweepBull}|${s.eq}|${s.rangeHi}|${s.rangeLo}|${s.pd}|${s.setupNote}\n');
  for (final x in s.breaks) {
    b.writeln('B ${x.from} ${x.to} ${x.p} ${x.bull} ${x.choch} ${x.prevTrend} ${x.closeP} ${x.pivotConfirmedAt} ${x.dirOk} ${x.dispBodyAtr} '
        '${x.dispRatio} ${x.dispFvg} ${x.fvgPending} ${x.atrPrev} ${x.bodyAtr} ${x.bodyRatio} ${x.confirmedAt} ${x.typeName} ${x.label}');
  }
  for (final z in [...s.obs, ...s.fvgs]) {
    b.writeln('Z ${z.kind} ${z.from} ${z.brk} ${z.lo} ${z.hi} ${z.bull} ${z.touches} ${z.status} ${z.wickOnly} ${z.depth} ${z.swingP} ${z.origLo} '
        '${z.origHi} ${z.parent} ${z.invIdx} ${z.firstTouchIdx} ${z.firstTouchPrice}');
  }
  for (final q in s.liq) {
    b.writeln('Q ${q.i} ${q.p} ${q.high}');
  }
  for (final l in s.lvls) {
    b.writeln('L ${l.tag} ${l.p} ${l.high} ${l.swept} ${l.from}');
  }
  final u = s.setup;
  if (u != null) b.writeln('S ${u.buy} ${u.ref} ${u.lo} ${u.hi} ${u.entry} ${u.sl} ${u.tp1} ${u.tp2} ${u.rr} ${u.inZone} ${u.note} ${u.touches}');
  return b.toString();
}

/// Smc buatan tangan yang memuat semua jenis zona (OB, FVG, IFVG), break BOS/CHoCH/MSS, EQ, level, setup.
Smc handSmc(List<Candle> d) {
  final last = d.last.c;
  final ob = SmcZone(40, 44, last - 0.010, last - 0.006, true, 'OB')
    ..touches = 1
    ..status = ZStatus.touched
    ..wickOnly = false
    ..depth = 0.4
    ..swingP = last - 0.004
    ..firstTouchIdx = 60
    ..firstTouchPrice = last - 0.007;
  final fv = SmcZone(100, 100, last + 0.004, last + 0.009, false, 'FVG')
    ..origLo = last + 0.003
    ..origHi = last + 0.010
    ..status = ZStatus.partial;
  final ifv = SmcZone(150, 152, last - 0.003, last - 0.001, true, 'IFVG')
    ..parent = 149
    ..invIdx = 155;
  final bk = SmcBreak(80, 90, last - 0.002, true, true, prevTrend: -1, closeP: last - 0.001, pivotConfirmedAt: 83)
    ..dirOk = true
    ..dispBodyAtr = true
    ..dispRatio = true
    ..atrPrev = 0.002
    ..bodyAtr = 1.4
    ..bodyRatio = 0.7
    ..confirmedAt = 90;
  final bos = SmcBreak(120, 130, last + 0.001, false, false, prevTrend: -1, closeP: last, pivotConfirmedAt: 123);
  return Smc(
    1,
    last,
    0.003,
    [bk, bos],
    [ob],
    [fv, ifv],
    [SmcLiq(70, last + 0.012, true), SmcLiq(75, last - 0.012, false)],
    'sweep low',
    true,
    last - 0.001,
    last + 0.02,
    last - 0.02,
    48.5,
    SmcSetup(true, 'OB', ob.lo, ob.hi, ob.hi, ob.lo - 0.001, last + 0.004, last + 0.008, 2.2, false, 'catatan', touches: 1),
    'setup ok',
    trendMajor: -1,
    lvls: [SmcLvl('PDH', last + 0.015, true, 10, false), SmcLvl('AsH', last + 0.011, true, 20, true)],
  );
}

Reco reco(double p) => Reco(
    price: p,
    buyLow: p - 0.004,
    buyHigh: p - 0.002,
    ideal: p - 0.003,
    stop: p - 0.009,
    t1: p + 0.004,
    t2: p + 0.008,
    rr: 2.1,
    score: 7,
    total: 12,
    techScore: 5,
    techTotal: 8,
    fundScore: 2,
    fundTotal: 4,
    verdict: 'Beli',
    supports: ['MA20 naik', 'RSI > 50']);

ChartView view({int count = 120, double off = -18, int? cross, bool oFib = false}) =>
    ChartView(count: count, off: off, cross: cross, oFib: oFib, oMoon: false, maSel: const {5, 20, 50});

ChartSnapshot snapOf(List<Candle> d, {String code = 'EURUSD', String iv = '15m', ChartView? v, bool withSmc = true, int at = 1000}) {
  final s = withSmc ? handSmc(d) : null;
  return ChartSnapshot(
      code: code,
      interval: iv,
      priceDec: 5,
      dataAt: at,
      candles: d,
      extras: ChartExtras(reco: reco(d.last.c), smc: s, fib: s == null ? null : FibPlan(true, 'CB', 90, d.last.c - 0.01, d.last.c + 0.005), sr: [d.last.c - 0.01, d.last.c + 0.02]),
      view: v ?? view());
}

class Pipe {
  final msgs = <String>[];
  Future<void> send(String m) async => msgs.add(m);
  Map<String, dynamic> j(int i) => jsonDecode(msgs[i].substring(cmPrefix.length)) as Map<String, dynamic>;
}

({ChartMirrorSync tx, ChartMirrorReceiver rx, Pipe pipe, List<String> back}) rig({DateTime Function()? clock}) {
  final pipe = Pipe();
  final back = <String>[];
  final tx = ChartMirrorSync(pipe.send, viewMinGap: Duration.zero, sid: 1);
  final rx = ChartMirrorReceiver(sendBack: back.add, clock: clock, resyncGap: Duration.zero);
  return (tx: tx, rx: rx, pipe: pipe, back: back);
}


/// Tiruan plugin jendela melayang. Meniru perilaku penting plugin: show() pada layanan yang SUDAH berjalan menutup jendela (bukan membukanya).
class FakeOverlay implements OverlayApi {
  bool running = false, permit = true, failActive = false;
  Object? failShow, failShare;
  int showCalls = 0, closeCalls = 0, showWhileRunning = 0;
  Completer<void>? closeGate;
  /// Meniru stream plugin: SINGLE-subscription (listen kedua kali melempar walau yang pertama sudah dibatalkan).
  final inbound = StreamController<dynamic>(sync: true);
  late final bus = OverlayBus(() => inbound.stream);
  final sent = <String>[];
  @override
  Future<bool> isActive() async {
    if (failActive) throw StateError('isActive gagal');
    return running;
  }

  @override
  Future<bool> permitted() async => permit;
  @override
  Future<void> show() async {
    if (failShow != null) throw failShow!;
    showCalls++;
    if (running) {
      showWhileRunning++;
      running = false;
    } else {
      running = true;
    }
  }

  @override
  Future<void> close() async {
    closeCalls++;
    if (closeGate != null) await closeGate!.future;
    running = false;
  }

  @override
  Future<void> share(String m) async {
    if (failShare != null) throw failShare!;
    sent.add(m);
  }

  @override
  Stream<dynamic> get messages => bus.stream;

  /// Pengguna menekan X di jendela melayang.
  void overlayX({bool deliverGone = true}) {
    running = false;
    if (deliverGone) inbound.add('${cmBackPrefix}{"m":"GONE"}');
  }
}

ChartMirrorController mkCtl(FakeOverlay api, List<String> says, {bool fx = true}) => ChartMirrorController(
    api: api,
    snapshot: () => snapOf(walk(400, 3)),
    info: () => {'act': true, 'auto': false, 'sec': 10},
    canMirror: () => fx,
    say: says.add,
    checkGap: const Duration(milliseconds: 1),
    pollGap: const Duration(milliseconds: 1),
    heartbeatEvery: const Duration(milliseconds: 20),
    retryDelays: const [1, 1, 1],
    viewMinGap: Duration.zero);

Future<void> settle([int ms = 15]) => Future<void>.delayed(Duration(milliseconds: ms));
int hbCount(FakeOverlay a) => a.sent.where((m) => m.contains('"m":"H"')).length;

/// Meniru kode lama: stream plugin (single-subscription) didengarkan langsung oleh setiap sesi.
class _NaiveOverlay extends FakeOverlay {
  @override
  Stream<dynamic> get messages => inbound.stream;
}

void deliver(Pipe p, ChartMirrorReceiver rx, [int from = 0]) {
  for (var i = from; i < p.msgs.length; i++) {
    rx.handle(p.msgs[i]);
  }
}

bool sameD(List<Candle> a, List<Candle> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!sameCandle(a[i], b[i]) || a[i].t.isUtc != b[i].t.isUtc) return false;
  }
  return true;
}

void main() {
  final d0 = walk(1500, 7);

  test('1. snapshot awal diterima overlay (FULL)', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    deliver(r.pipe, r.rx);
    expect(r.rx.active, true);
    expect(r.rx.snap, isNotNull);
    expect(r.rx.snap!.code, 'EURUSD');
    expect(r.rx.snap!.interval, '15m');
    expect(sameD(r.rx.snap!.candles, d0), true);
    expect(r.pipe.j(1)['m'], 'F');
  });

  test('2. perubahan candle (candle berjalan + candle baru) disinkronkan lewat DELTA kecil', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    // candle terakhir berubah (harga berjalan)
    final d1 = [...d0.sublist(0, d0.length - 1), Candle(d0.last.t, d0.last.o, d0.last.h + 0.001, d0.last.l, d0.last.c + 0.0005, d0.last.v + 3)];
    await r.tx.pushData(snapOf(d1, at: 2000));
    // candle baru
    final d2 = [...d1, Candle(d1.last.t.add(const Duration(minutes: 15)), d1.last.c, d1.last.c + 0.002, d1.last.c - 0.001, d1.last.c + 0.001, 90)];
    await r.tx.pushData(snapOf(d2, at: 3000));
    deliver(r.pipe, r.rx);
    expect(r.pipe.j(2)['m'], 'D');
    expect(r.pipe.j(3)['m'], 'D');
    expect((r.pipe.j(2)['c'] as List).length, 1);
    expect((r.pipe.j(3)['c'] as List).length, 1);
    expect(sameD(r.rx.snap!.candles, d2), true);
    expect(r.rx.snap!.dataAt, 3000);
    expect(r.rx.stats.resyncs, 0);
  });

  test('3. ganti timeframe -> FULL, 4. ganti instrumen -> FULL', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    final h1 = walk(900, 9, stepMin: 60);
    await r.tx.pushData(snapOf(h1, iv: '1h'));
    final g = walk(700, 11);
    await r.tx.pushData(snapOf(g, code: 'XAUUSD', iv: '1h'));
    deliver(r.pipe, r.rx);
    expect(r.pipe.j(2)['m'], 'F');
    expect(r.pipe.j(3)['m'], 'F');
    expect(r.rx.snap!.code, 'XAUUSD');
    expect(r.rx.snap!.interval, '1h');
    expect(sameD(r.rx.snap!.candles, g), true);
  });

  test('5. zoom dan scroll disinkronkan lewat VIEW (nilai terakhir selalu sampai)', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    for (var k = 0; k < 20; k++) {
      r.tx.pushView(view(count: 120 - k, off: -18 + k * 1.5, cross: k.isEven ? 1400 : null));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    deliver(r.pipe, r.rx);
    final v = r.rx.snap!.view;
    expect(v.count, 101);
    expect(v.off, -18 + 19 * 1.5);
    expect(v.cross, null);
    expect(r.rx.snap!.candles.length, d0.length);
  });

  test('6. round-trip JSON: candle, OB/FVG/IFVG, break, EQ, level, setup, Reco, Fib identik', () async {
    final s = snapOf(d0);
    final back = ChartSnapshot.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    expect(sameD(back.candles, d0), true);
    expect(fpSmc(back.extras.smc!), fpSmc(s.extras.smc!));
    expect(back.extras.smc!.obs.single.kind, 'OB');
    expect(back.extras.smc!.fvgs.map((z) => z.kind).toList(), ['FVG', 'IFVG']);
    expect(back.extras.smc!.breaks.first.typeName, s.extras.smc!.breaks.first.typeName);
    expect(back.extras.smc!.breaks.first.isMss, true);
    expect(back.extras.reco!.stop, s.extras.reco!.stop);
    expect(back.extras.reco!.supports, s.extras.reco!.supports);
    expect(back.extras.fib!.lo, s.extras.fib!.lo);
    expect(back.extras.sr, s.extras.sr);
    expect(back.view == s.view, true);
    expect(back.priceDec, 5);
    // zona di candle & harga yang sama
    for (var i = 0; i < s.extras.smc!.obs.length; i++) {
      expect(back.extras.smc!.obs[i].from, s.extras.smc!.obs[i].from);
      expect(back.extras.smc!.obs[i].lo, s.extras.smc!.obs[i].lo);
      expect(back.extras.smc!.obs[i].hi, s.extras.smc!.obs[i].hi);
    }
  });

  test('6b. waktu candle: UTC dan lokal tidak berubah', () {
    for (final utc in [true, false]) {
      final d = walk(200, 3, utc: utc);
      final back = ChartSnapshot.fromJson(jsonDecode(jsonEncode(snapOf(d).toJson())) as Map<String, dynamic>);
      expect(sameD(back.candles, d), true);
      expect(back.candles.first.t.isUtc, utc);
    }
  });

  test('7. struktur SMC tidak berubah: hasil analyzeSmc pada candle hasil round-trip identik dengan aslinya (hasil nyata)', () {
    final s = snapOf(d0, withSmc: false);
    final back = ChartSnapshot.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    final a = analyzeSmc(d0, live: d0.last.c);
    final b = analyzeSmc(back.candles, live: back.candles.last.c);
    if (a == null) {
      // ignore: avoid_print
      print('analyzeSmc null pada fixture; bagian hasil-nyata dilewati');
      expect(b, isNull);
      return;
    }
    expect(fpSmc(b!), fpSmc(a));
    // dan Smc hasil nyata ikut lolos round-trip
    final ex = ChartExtras(smc: a, sr: const []);
    final ex2 = ChartExtras.fromJson(jsonDecode(jsonEncode(ex.toJson())) as Map<String, dynamic>);
    expect(fpSmc(ex2.smc!), fpSmc(a));
    // ignore: avoid_print
    print('SMC nyata: ${a.obs.length} OB, ${a.fvgs.length} FVG, ${a.breaks.length} break, ${jsonEncode(ex.toJson()).length} byte');
  });

  test('7b. Indicators dihitung ulang dari candle hasil round-trip sama persis dengan di halaman Analisis', () {
    final back = ChartSnapshot.fromJson(jsonDecode(jsonEncode(snapOf(d0).toJson())) as Map<String, dynamic>);
    final a = Indicators(d0), b = Indicators(back.candles);
    bool eq(List<double> x, List<double> y) {
      if (x.length != y.length) return false;
      for (var i = 0; i < x.length; i++) {
        if (!(x[i] == y[i] || (x[i].isNaN && y[i].isNaN))) return false;
      }
      return true;
    }

    expect(eq(a.ma5, b.ma5) && eq(a.ma10, b.ma10) && eq(a.ma20, b.ma20) && eq(a.ma50, b.ma50) && eq(a.ma200, b.ma200), true);
    expect(eq(a.bbUp, b.bbUp) && eq(a.bbLow, b.bbLow) && eq(a.bbMid, b.bbMid), true);
    expect(eq(a.rsi, b.rsi) && eq(a.macd, b.macd) && eq(a.atr, b.atr), true);
    expect(a.ma5.length, d0.length);
  });

  test('8. snapshot lama tidak menimpa snapshot terbaru', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0)); // seq 2 (FULL)
    final d1 = [...d0, Candle(d0.last.t.add(const Duration(minutes: 15)), d0.last.c, d0.last.c + 0.001, d0.last.c - 0.001, d0.last.c + 0.0002, 80)];
    await r.tx.pushData(snapOf(d1, at: 2000)); // DELTA
    final d2 = [...d1, Candle(d1.last.t.add(const Duration(minutes: 15)), d1.last.c, d1.last.c + 0.001, d1.last.c - 0.001, d1.last.c - 0.0002, 70)];
    await r.tx.pushData(snapOf(d2, at: 3000)); // DELTA
    final m = r.pipe.msgs; // [M, F, D1, D2]
    // urutan kacau: M, F, D2 (base salah), D1
    r.rx.handle(m[0]);
    r.rx.handle(m[1]);
    r.rx.handle(m[3]);
    expect(r.rx.snap!.candles.length, d0.length, reason: 'DELTA dengan base salah tidak boleh diterapkan');
    expect(r.back.isNotEmpty, true, reason: 'harus minta resync');
    r.rx.handle(m[2]);
    expect(r.rx.snap!.candles.length, d1.length);
    // pesan lama datang terlambat
    expect(r.rx.handle(m[1]), false, reason: 'FULL lama (seq lebih kecil) ditolak');
    expect(r.rx.handle(m[2]), false, reason: 'DELTA lama ditolak');
    expect(r.rx.snap!.candles.length, d1.length);
    expect(r.rx.snap!.dataAt, 2000);
    // VIEW lama / VIEW milik data lain tidak berlaku
    r.tx.pushView(view(count: 60));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final vmsg = r.pipe.msgs.last; // ds = seq D2 (belum diterima overlay)
    r.rx.handle(vmsg);
    expect(r.rx.snap!.view.count, isNot(60));
    // FULL baru (resync) menggantikan dengan benar
    await r.tx.resendFull();
    r.rx.handle(r.pipe.msgs.last);
    expect(sameD(r.rx.snap!.candles, d2), true);
    expect(r.rx.snap!.dataAt, 3000);
  });

  test('9. putus: snapshot terakhir dipertahankan, status STALE lalu TERPUTUS, tidak pernah kosong', () async {
    var now = DateTime(2026, 1, 1, 10);
    final r = rig(clock: () => now);
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0, at: now.millisecondsSinceEpoch));
    deliver(r.pipe, r.rx);
    expect(r.rx.status(now), MirrorStatus.live);
    expect(r.rx.status(now.add(const Duration(seconds: 20))), MirrorStatus.stale);
    expect(r.rx.status(now.add(const Duration(seconds: 60))), MirrorStatus.lost);
    expect(r.rx.snap, isNotNull);
    expect(r.rx.snap!.candles.length, d0.length);
    // detak: aplikasi di background -> STALE walau komunikasi hidup
    r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': 99, 'ds': r.tx.dataSeq, 'act': false, 'auto': true, 'sec': 10})}');
    expect(r.rx.status(now), MirrorStatus.stale);
    r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': 100, 'ds': r.tx.dataSeq, 'act': true, 'auto': true, 'sec': 10})}');
    expect(r.rx.status(now), MirrorStatus.live);
    // data terlalu tua padahal LIVE otomatis -> STALE
    expect(r.rx.status(now.add(const Duration(seconds: 14))), MirrorStatus.live);
    // detak dengan nomor data berbeda -> minta resync
    r.back.clear();
    r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': 101, 'ds': 12345, 'act': true, 'auto': false, 'sec': 10})}');
    expect(r.back.length, 1);
    // pesan rusak: snapshot tetap
    expect(r.rx.handle('${cmPrefix}{rusak'), false);
    expect(r.rx.snap!.candles.length, d0.length);
    // pulih: FULL baru diterima
    while (r.tx.seq < 120) {
      await r.tx.setMode(true);
    }
    await r.tx.resendFull();
    expect(r.rx.handle(r.pipe.msgs.last), true);
  });

  test('9b. status MENUNGGU sebelum data pertama', () {
    final rx = ChartMirrorReceiver();
    expect(rx.status(), MirrorStatus.waiting);
    expect(rx.snap, isNull);
  });

  test('10. mode indikator lama utuh: pesan pipa lama diabaikan penerima Chart Mirror, protokol lama tidak berubah', () {
    final rx = ChartMirrorReceiver();
    expect(rx.handle('EURUSD|15m|10|3|verdict,price'), false);
    expect(rx.snap, isNull);
    expect(rx.active, false);
    final a = src('analysis_page.dart');
    expect(a.contains(r"'$loadedCode|$interval|$autoSec|${Settings.ovStep}|${OvOpts.cur.join(',')}'"), true);
    final f = src('fxlive.dart');
    expect(f.contains("final p = raw.split('|');"), true);
    expect(f.contains('timer = Timer.periodic(Duration(seconds: sec), (_) => _tick());'), true);
    expect(f.contains('_maybeAlertSiap'), true);
    expect(cmPrefix.contains('|'), false);
  });

  test('11. buka/tutup/buka ulang', () async {
    // buka
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    deliver(r.pipe, r.rx);
    expect(r.rx.active, true);
    // overlay menekan "kembali ke indikator": CLOSE ke main, pengirim berhenti
    var closed = false;
    r.tx.onClose = () => closed = true;
    r.rx.backToIndicator();
    expect(r.rx.active, false);
    r.tx.onBack(r.back.last);
    expect(closed, true);
    expect(r.tx.active, false);
    final n = r.pipe.msgs.length;
    await r.tx.pushData(snapOf(d0));
    r.tx.pushView(view(count: 50));
    expect(r.pipe.msgs.length, n, reason: 'tidak ada pengiriman setelah ditutup');
    // FULL terlambat (seq lebih baru, sesi sama) diterima sebagai data tetapi tidak membuka lagi tampilan grafik
    final late = r.pipe.j(1);
    late['seq'] = 999;
    expect(r.rx.handle(cmPrefix + jsonEncode(late)), true);
    expect(r.rx.active, false);
    // buka ulang: sesi pengirim baru (seq mulai dari awal) harus diterima
    final p2 = Pipe();
    final tx2 = ChartMirrorSync(p2.send, viewMinGap: Duration.zero, sid: 2);
    await tx2.setMode(true);
    await tx2.pushData(snapOf(walk(600, 21)));
    deliver(p2, r.rx);
    expect(r.rx.active, true);
    expect(r.rx.snap!.candles.length, 600);
    // HELLO overlay baru -> main menyatakan mode + kirim FULL
    final before = p2.msgs.length;
    tx2.onBack('${cmBackPrefix}{"m":"HELLO"}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(p2.msgs.length, before + 2);
    expect(p2.j(before)['m'], 'M');
    expect(p2.j(before + 1)['m'], 'F');
  });

  test('12. kode Chart Mirror tidak menjalankan analisis / pengambilan data', () {
    for (final f in ['chart_mirror.dart', 'chart_snapshot.dart']) {
      final s = src(f);
      for (final bad in ['analyzeSmc(', 'analyze(', 'recommend(', 'shadowAnalyze(', 'fetchCandles', 'mergeRecent', 'package:http', 'Positions.', 'ZoneAlert', 'notifier.dart']) {
        expect(s.contains(bad), false, reason: '$f memuat $bad');
      }
    }
    // satu-satunya timer di chart_mirror: detak (pengirim), debounce VIEW (pengirim), refresh status 1 dtk (tampilan)
    expect(RegExp('Timer\\.periodic').allMatches(src('chart_mirror.dart')).length, 2);
  });

  test('14. sesi lama tidak menimpa sesi baru (sid naik); sesi baru menggantikan sesi lama', () async {
    final rx = ChartMirrorReceiver(resyncGap: Duration.zero);
    final p1 = Pipe(), p2 = Pipe();
    final tx1 = ChartMirrorSync(p1.send, viewMinGap: Duration.zero, sid: 1);
    final tx2 = ChartMirrorSync(p2.send, viewMinGap: Duration.zero, sid: 2);
    await tx1.setMode(true);
    await tx1.pushData(snapOf(d0));
    final old = walk(300, 5);
    await tx2.setMode(true);
    await tx2.pushData(snapOf(old, code: 'XAUUSD'));
    deliver(p2, rx); // sesi baru lebih dulu
    expect(rx.snap!.code, 'XAUUSD');
    // pesan sesi lama datang terlambat, walau seq-nya lebih besar
    final lateF = p1.j(1);
    lateF['seq'] = 9999;
    expect(rx.handle(cmPrefix + jsonEncode(lateF)), false);
    expect(rx.handle(p1.msgs[0]), false);
    expect(rx.snap!.code, 'XAUUSD');
    expect(rx.snap!.candles.length, 300);
    // sesi yang lebih baru lagi menggantikan: M lebih dulu membuka sesi, FULL mengisi
    final p3 = Pipe();
    final tx3 = ChartMirrorSync(p3.send, viewMinGap: Duration.zero, sid: 3);
    await tx3.setMode(true);
    await tx3.pushData(snapOf(d0));
    deliver(p3, rx);
    expect(rx.snap!.code, 'EURUSD');
    expect(rx.sid, 3);
  });

  test('15. FULL wajib bila jumlah candle menyusut, riwayat tengah berubah, atau instrumen sama tetapi data lain', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    await r.tx.pushData(snapOf(d0.sublist(0, 1400))); // menyusut
    final mid = [...d0.sublist(0, 1400)];
    mid[100] = Candle(mid[100].t, mid[100].o, mid[100].h + 0.01, mid[100].l, mid[100].c, mid[100].v); // riwayat tengah berubah
    await r.tx.pushData(snapOf(mid));
    final shifted = [...mid.sublist(30), ...walk(30, 77).map((c) => Candle(c.t.add(const Duration(days: 400)), c.o, c.h, c.l, c.c, c.v))]; // geser 30 (> batas ekor)
    await r.tx.pushData(snapOf(shifted));
    final kinds = [for (var i = 1; i < r.pipe.msgs.length; i++) r.pipe.j(i)['m']];
    expect(kinds, ['F', 'F', 'F', 'F']);
    deliver(r.pipe, r.rx);
    expect(sameD(r.rx.snap!.candles, shifted), true);
    // perubahan ringan di ekor (<= 25 candle) tetap DELTA
    final tail = [...shifted];
    tail[tail.length - 5] = Candle(tail[tail.length - 5].t, 1, 2, 0.5, 1.5, 1);
    await r.tx.pushData(snapOf(tail));
    expect(r.pipe.j(r.pipe.msgs.length - 1)['m'], 'D');
    r.rx.handle(r.pipe.msgs.last);
    expect(sameD(r.rx.snap!.candles, tail), true);
  });

  test('16. DELTA sebelum FULL / VIEW sebelum DELTA / pesan terbalik tidak membuat grafik mundur atau salah', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    final d1 = [...d0, Candle(d0.last.t.add(const Duration(minutes: 15)), d0.last.c, d0.last.c + 0.001, d0.last.c - 0.001, d0.last.c, 80)];
    await r.tx.pushData(snapOf(d1, at: 2000));
    r.tx.pushView(view(count: 55));
    final m = r.pipe.msgs; // M, F, D, V
    expect(r.rx.handle(m[2]), false); // DELTA tanpa FULL
    expect(r.rx.snap, isNull);
    expect(r.back.length, 1);
    expect(r.rx.handle(m[3]), false); // VIEW tanpa data
    r.rx.handle(m[1]);
    expect(r.rx.snap!.candles.length, d0.length);
    expect(r.rx.handle(m[3]), false, reason: 'VIEW milik DELTA yang belum diterima tidak boleh berlaku');
    expect(r.rx.snap!.view.count, 120);
    expect(r.rx.handle(m[2]), true);
    expect(r.rx.handle(m[3]), true);
    expect(r.rx.snap!.candles.length, d1.length);
    expect(r.rx.snap!.view.count, 55);
    // pesan terbalik setelah itu tidak mengubah apa pun
    expect(r.rx.handle(m[1]), false);
    expect(r.rx.handle(m[2]), false);
    expect(r.rx.snap!.candles.length, d1.length);
    expect(r.rx.snap!.view.count, 55);
  });

  test('17. RESYNC dan HELLO dari overlay: main menyatakan MODE lalu FULL terbaru; CLOSE menghentikan pengiriman', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    final n = r.pipe.msgs.length;
    r.rx.hello();
    r.tx.onBack(r.back.last);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect([r.pipe.j(n)['m'], r.pipe.j(n + 1)['m']], ['M', 'F']);
    expect(r.pipe.j(n)['on'], true);
    deliver(r.pipe, r.rx);
    expect(r.rx.active, true);
    expect(sameD(r.rx.snap!.candles, d0), true);
    // dua RESYNC beruntun dari overlay dibatasi lajunya
    final slow = ChartMirrorReceiver(sendBack: r.back.add);
    r.back.clear();
    slow.handle('${cmPrefix}${jsonEncode({'m': 'D', 'sid': 1, 'seq': 5, 'base': 0, 'k': 0, 'n': 0, 'c': [], 'at': 1, 'ex': {}, 'vw': {}})}');
    slow.handle('${cmPrefix}${jsonEncode({'m': 'D', 'sid': 1, 'seq': 6, 'base': 0, 'k': 0, 'n': 0, 'c': [], 'at': 1, 'ex': {}, 'vw': {}})}');
    expect(r.back.length, 1);
    // CLOSE
    r.tx.onBack('${cmBackPrefix}{"m":"CLOSE"}');
    final k = r.pipe.msgs.length;
    await r.tx.pushData(snapOf(d0));
    await r.tx.resendFull();
    r.tx.onBack('${cmBackPrefix}{"m":"HELLO"}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(r.pipe.msgs.length, k);
  });

  test('18. data SMC selalu cocok dengan candle sumber setelah FULL dan DELTA', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    final d1 = [...d0, Candle(d0.last.t.add(const Duration(minutes: 15)), d0.last.c, d0.last.c + 0.001, d0.last.c - 0.001, d0.last.c + 0.0003, 80)];
    final s1 = snapOf(d1, at: 2000);
    await r.tx.pushData(s1);
    deliver(r.pipe, r.rx);
    final got = r.rx.snap!;
    expect(fpSmc(got.extras.smc!), fpSmc(s1.extras.smc!));
    for (final z in [...got.extras.smc!.obs, ...got.extras.smc!.fvgs]) {
      expect(z.from, lessThan(got.candles.length));
      expect(z.brk, lessThan(got.candles.length));
      expect(got.candles[z.from].t, d1[z.from].t, reason: 'indeks zona harus menunjuk candle yang sama dengan sumber');
    }
    for (final b in got.extras.smc!.breaks) {
      expect(got.candles[b.to].t, d1[b.to].t);
      expect(got.candles[b.from].t, d1[b.from].t);
    }
    expect(got.extras.reco!.price, s1.extras.reco!.price);
    expect(got.extras.fib!.idx, s1.extras.fib!.idx);
  });

  test('19. pulih setelah STALE/TERPUTUS: detak berikutnya meminta FULL, FULL baru mengembalikan LIVE', () async {
    var now = DateTime(2026, 1, 1, 10);
    final r = rig(clock: () => now);
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0, at: now.millisecondsSinceEpoch));
    r.tx.startHeartbeat(() => {'act': true, 'auto': false, 'sec': 10}, every: const Duration(milliseconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final hbIdx = [for (var i = 0; i < r.pipe.msgs.length; i++) if (r.pipe.j(i)['m'] == 'H') i];
    expect(hbIdx.length, greaterThan(2));
    for (var i = 0; i <= hbIdx.first; i++) {
      r.rx.handle(r.pipe.msgs[i]);
    }
    expect(r.rx.status(now), MirrorStatus.live);
    now = now.add(const Duration(seconds: 60)); // komunikasi mati lama
    expect(r.rx.status(now), MirrorStatus.lost);
    expect(r.rx.snap, isNotNull, reason: 'snapshot terakhir tetap ada');
    r.back.clear();
    r.rx.handle(r.pipe.msgs[hbIdx[1]]); // detak pertama setelah pulih
    expect(r.back.length, 1, reason: 'harus minta FULL');
    r.tx.onBack(r.back.last);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    r.tx.dispose();
    final from = hbIdx[1] + 1;
    for (var i = from; i < r.pipe.msgs.length; i++) {
      r.rx.handle(r.pipe.msgs[i]);
    }
    expect(r.rx.status(now), MirrorStatus.live);
  });

  test('20. FULL ulang berisi candle sama memakai daftar candle lama (Indicators tidak dihitung ulang)', () async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    r.rx.handle(r.pipe.msgs[1]);
    final first = r.rx.snap!.candles;
    await r.tx.resendFull();
    r.rx.handle(r.pipe.msgs.last);
    expect(identical(r.rx.snap!.candles, first), true);
  });

  test('21. status data pasar terpisah dari status komunikasi: LIVE komunikasi tidak berarti data real-time', () async {
    var now = DateTime(2026, 1, 1, 10);
    final r = rig(clock: () => now);
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0, at: now.millisecondsSinceEpoch));
    deliver(r.pipe, r.rx);
    int seq = 500;
    void hb({required bool auto, int? lu, bool err = false, bool act = true}) {
      r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': seq++, 'ds': r.tx.dataSeq, 'act': act, 'auto': auto, 'sec': 10, if (lu != null) 'lu': lu, 'err': err})}');
    }

    // Auto aktif, pembaruan data terakhir baru saja -> LIVE
    hb(auto: true, lu: now.millisecondsSinceEpoch);
    expect(r.rx.status(now), MirrorStatus.live);
    // komunikasi tetap hidup (detak datang) tetapi halaman Analisis berhenti memperbarui data -> STALE
    now = now.add(const Duration(seconds: 10));
    hb(auto: true, lu: now.millisecondsSinceEpoch - 120000);
    expect(r.rx.status(now), MirrorStatus.stale);
    // sumber data gagal diperbarui -> STALE
    hb(auto: true, lu: now.millisecondsSinceEpoch, err: true);
    expect(r.rx.status(now), MirrorStatus.stale);
    // Auto refresh mati: tidak ada klaim kesegaran; komunikasi LIVE saja
    hb(auto: false, lu: now.millisecondsSinceEpoch - 600000);
    expect(r.rx.status(now), MirrorStatus.live);
    expect(r.rx.hbAuto, false);
  });

  testWidgets('21b. tampilan menunjukkan waktu candle terakhir, umur data, dan status Auto Refresh; tidak menyebut real-time', (tester) async {
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0, at: DateTime.now().millisecondsSinceEpoch));
    deliver(r.pipe, r.rx);
    Widget host() => MaterialApp(home: Scaffold(body: SizedBox(width: 420, height: 360, child: ChartMirrorView(rx: r.rx, onResize: (_) {}, onMinimize: () {}, onClose: () {}))));
    await tester.pumpWidget(host());
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('Candle '), findsOneWidget);
    expect(find.textContaining('Auto refresh'), findsOneWidget);
    expect(find.textContaining('real-time', findRichText: true), findsNothing);
    expect(find.textContaining('realtime', findRichText: true), findsNothing);
    // Auto refresh aktif + pembaruan terakhir
    r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': 700, 'ds': r.tx.dataSeq, 'act': true, 'auto': true, 'sec': 10, 'lu': DateTime.now().millisecondsSinceEpoch - 4000, 'err': false})}');
    await tester.pump();
    expect(find.textContaining('Auto refresh 10s'), findsOneWidget);
    expect(find.textContaining('data 4s lalu'), findsOneWidget);
    // sumber gagal
    r.rx.handle('${cmPrefix}${jsonEncode({'m': 'H', 'sid': 1, 'seq': 701, 'ds': r.tx.dataSeq, 'act': true, 'auto': true, 'sec': 10, 'err': true})}');
    await tester.pump();
    expect(find.textContaining('sumber data gagal diperbarui'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing, reason: 'komunikasi hidup tetapi data gagal diperbarui -> STALE');
    await tester.pumpWidget(const SizedBox());
  });

  test('22. ID sesi: unik dan naik walau jam mundur / dibuat bersamaan; sesi lama tidak menggantikan sesi aktif', () async {
    ChartMirrorSync.resetSidForTest();
    final ids = [for (var i = 0; i < 2000; i++) ChartMirrorSync.nextSid()];
    expect(ids.toSet().length, ids.length, reason: 'tidak ada ID kembar');
    for (var i = 1; i < ids.length; i++) {
      expect(ids[i], greaterThan(ids[i - 1]));
    }
    ChartMirrorSync.resetSidForTest();
    final a = ChartMirrorSync.nextSid(nowMicros: 1000);
    final b = ChartMirrorSync.nextSid(nowMicros: 1000); // mikrodetik sama
    final c = ChartMirrorSync.nextSid(nowMicros: 400); // jam mundur
    expect([a, b, c], [1000, 1001, 1002]);
    ChartMirrorSync.resetSidForTest();

    // ID sama: pesan duplikat / seq tidak naik dibuang, tidak merusak data
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    deliver(r.pipe, r.rx);
    final other = Pipe();
    final twin = ChartMirrorSync(other.send, viewMinGap: Duration.zero, sid: 1); // sid sama dengan r.tx
    await twin.setMode(true);
    await twin.pushData(snapOf(walk(100, 4), code: 'GBPUSD')); // seq 2 <= lastSeq -> ditolak
    expect(r.rx.handle(other.msgs[1]), false);
    expect(r.rx.snap!.code, 'EURUSD');

    // sesi lama (sid lebih kecil) saat sesi aktif masih hidup: ditolak
    final old = Pipe();
    final txOld = ChartMirrorSync(old.send, viewMinGap: Duration.zero, sid: 0);
    await txOld.setMode(true);
    await txOld.pushData(snapOf(walk(100, 4), code: 'GBPUSD'));
    for (final m in old.msgs) {
      expect(r.rx.handle(m), false);
    }
    expect(r.rx.snap!.code, 'EURUSD');
    expect(r.rx.sid, 1);

    // sesi baru (sid lebih besar) menggantikan
    final nw = Pipe();
    final txNew = ChartMirrorSync(nw.send, viewMinGap: Duration.zero, sid: 5);
    await txNew.setMode(true);
    await txNew.pushData(snapOf(walk(100, 4), code: 'GBPUSD'));
    deliver(nw, r.rx);
    expect(r.rx.snap!.code, 'GBPUSD');
    expect(r.rx.sid, 5);
  });

  test('22b. aplikasi dimulai ulang dengan jam lebih mundur: sesi aktif membisu > 15 dtk -> sesi dengan sid lebih kecil diterima', () async {
    var now = DateTime(2026, 1, 1, 10);
    final rx = ChartMirrorReceiver(clock: () => now, resyncGap: Duration.zero);
    final p9 = Pipe(), p3 = Pipe();
    final tx9 = ChartMirrorSync(p9.send, viewMinGap: Duration.zero, sid: 900);
    await tx9.setMode(true);
    await tx9.pushData(snapOf(d0));
    deliver(p9, rx);
    expect(rx.sid, 900);
    final tx3 = ChartMirrorSync(p3.send, viewMinGap: Duration.zero, sid: 300); // proses baru, jam mundur
    await tx3.setMode(true);
    await tx3.pushData(snapOf(walk(200, 8), code: 'GBPUSD'));
    deliver(p3, rx); // sesi 900 masih hidup: ditolak
    expect(rx.sid, 900);
    expect(rx.snap!.code, 'EURUSD');
    now = now.add(const Duration(seconds: 30)); // sesi 900 membisu
    deliver(p3, rx);
    expect(rx.sid, 300);
    expect(rx.snap!.code, 'GBPUSD');
    expect(rx.snap!.candles.length, 200);
    // pesan sesi lama (900) yang tertahan > 15 dtk dan baru tiba setelah pengambilalihan tidak boleh merusak sesi baru
    now = now.add(const Duration(seconds: 20));
    final lateM = {'m': 'M', 'sid': 900, 'seq': 5000, 'on': true};
    final lateF = p9.j(1)..['seq'] = 5001;
    final lateD = {'m': 'D', 'sid': 900, 'seq': 5002, 'base': 5001, 'k': 0, 'n': 0, 'c': [], 'at': 1, 'ex': {}, 'vw': {}};
    for (final m in [lateM, lateF, lateD]) {
      expect(rx.handle(cmPrefix + jsonEncode(m)), false);
    }
    for (final m in p9.msgs) {
      expect(rx.handle(m), false);
    }
    expect(rx.sid, 300);
    expect(rx.snap!.code, 'GBPUSD');
    expect(rx.snap!.candles.length, 200);
  });

  test('23. lifecycle overlay: heartbeat mendeteksi overlay tertutup (2x berturut-turut) lalu berhenti; GONE dari overlay ditangani', () async {
    // a) satu kali gagal (transien) tidak dianggap tertutup
    final r = rig();
    await r.tx.setMode(true);
    await r.tx.pushData(snapOf(d0));
    var gone = 0;
    final answers = [false, true, false, false];
    var i = 0;
    r.tx.startHeartbeat(() => {'act': true, 'auto': false, 'sec': 10},
        every: const Duration(milliseconds: 5), isAlive: () async => i < answers.length ? answers[i++] : false, onGone: () => gone++);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(gone, 1, reason: 'false-true-false-false: hanya dua false berturut-turut yang dihitung');
    final hbAfter = r.pipe.msgs.where((m) => m.contains('"m":"H"')).length;
    expect(hbAfter, 1, reason: 'detak hanya terkirim saat overlay dinyatakan hidup (satu kali: setelah jawaban true)');
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(r.pipe.msgs.where((m) => m.contains('"m":"H"')).length, hbAfter, reason: 'detak berhenti setelah overlay tertutup');
    expect(gone, 1);
    r.tx.dispose();

    // b) isAlive melempar error: dianggap hidup (bukan bukti tertutup)
    final r2 = rig();
    await r2.tx.setMode(true);
    var gone2 = 0;
    r2.tx.startHeartbeat(() => {'act': true}, every: const Duration(milliseconds: 5), isAlive: () async => throw StateError('x'), onGone: () => gone2++);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(gone2, 0);
    r2.tx.dispose();

    // c) overlay menutup dirinya: GONE -> main menghentikan pengiriman
    final r3 = rig();
    await r3.tx.setMode(true);
    await r3.tx.pushData(snapOf(d0));
    var gone3 = 0;
    r3.tx.onGone = () => gone3++;
    r3.rx.notifyGone();
    expect(r3.rx.active, false);
    r3.tx.onBack(r3.back.last);
    expect(gone3, 1);
    expect(r3.tx.active, false);
    final n = r3.pipe.msgs.length;
    await r3.tx.pushData(snapOf(d0));
    r3.tx.pushView(view(count: 50));
    expect(r3.pipe.msgs.length, n);
  });

  test('24. siklus buka-tutup-buka 10x (tombol utama / X terkirim / X pesan hilang): status selalu benar, sesi baru, tanpa sisa', () async {
    final api = FakeOverlay();
    final says = <String>[];
    final c = mkCtl(api, says);
    final rx = ChartMirrorReceiver(); // overlay yang mesinnya bisa tetap hidup antar siklus
    var idx = 0;
    final sids = <int>[];
    for (var i = 0; i < 10; i++) {
      await c.toggleMirror();
      expect(c.busy, false, reason: 'siklus $i: flag proses harus kembali false');
      expect(c.mirrorOn, true, reason: 'siklus $i');
      expect(c.overlayOn, true);
      expect(api.running, true, reason: 'jendela benar-benar terbuka (overlayOn == kondisi sebenarnya)');
      expect(api.bus.hasListeners, true);
      expect(api.showWhileRunning, 0, reason: 'tidak pernah show() pada layanan yang berjalan');
      sids.add(c.sync!.sid);
      await settle();
      for (var k = idx; k < api.sent.length; k++) {
        rx.handle(api.sent[k]);
      }
      idx = api.sent.length;
      expect(rx.active, true, reason: 'overlay menampilkan grafik pada siklus $i');
      expect(rx.sid, c.sync!.sid, reason: 'overlay memakai sesi baru, bukan sesi lama');
      expect(rx.snap, isNotNull);
      switch (i % 3) {
        case 0: // tombol "Tutup indikator melayang" di halaman utama
          await c.toggleOverlay();
          break;
        case 1: // tombol X di jendela, pesan GONE sampai
          api.overlayX();
          rx.notifyGone();
          await settle(1);
          break;
        case 2: // tombol X di jendela, pesan GONE hilang
          api.overlayX(deliverGone: false);
          rx.notifyGone();
          await settle(1);
          break;
      }
      for (var k = idx; k < api.sent.length; k++) {
        rx.handle(api.sent[k]);
      }
      idx = api.sent.length;
      if (i % 3 == 2) {
        expect(c.overlayOn, true, reason: 'GONE hilang: status usang sampai diperiksa');
        // tombol ditekan: status disegarkan dari kondisi sebenarnya, tanpa membuka jendela hantu
        await c.toggleMirror();
        expect(says.last, contains('sudah tertutup'));
      }
      expect(c.mirrorOn, false, reason: 'siklus $i setelah tutup');
      expect(c.overlayOn, false);
      expect(c.overlayOn, api.running);
      expect(c.sync, isNull);
      expect(api.bus.hasListeners, false, reason: 'listener dibersihkan');
      final hb = hbCount(api);
      await settle(70); // > 3 interval heartbeat
      expect(hbCount(api), hb, reason: 'heartbeat berhenti setelah tutup');
      expect(c.busy, false);
    }
    expect(api.showCalls, 10);
    expect(c.sessionsStarted, 10);
    for (var i = 1; i < sids.length; i++) {
      expect(sids[i], greaterThan(sids[i - 1]), reason: 'ID sesi tidak pernah dipakai ulang');
    }
    c.dispose();
  });

  test('25. galat saat membuka: pesan alasan ditampilkan, flag proses kembali, tombol tidak macet, bisa dicoba lagi', () async {
    final api = FakeOverlay()..failShow = StateError('boom');
    final says = <String>[];
    final c = mkCtl(api, says);
    await c.toggleMirror();
    expect(says.single, contains('boom'));
    expect(c.lastError, contains('boom'));
    expect(c.busy, false);
    expect(c.overlayOn, false);
    expect(c.mirrorOn, false);
    expect(api.bus.hasListeners, false);
    expect(api.sent, isEmpty);
    api.failShow = null; // coba lagi tanpa restart aplikasi
    await c.toggleMirror();
    expect(c.mirrorOn, true);
    expect(c.overlayOn, true);
    expect(api.running, true);
    // izin ditolak
    await c.toggleOverlay();
    api.permit = false;
    final n = api.showCalls;
    await c.toggleMirror();
    expect(says.last, contains('Izin'));
    expect(api.showCalls, n);
    expect(c.busy, false);
    // galat saat mengirim tidak menjatuhkan tombol
    api.permit = true;
    api.failShare = StateError('kanal putus');
    await c.toggleMirror();
    expect(c.busy, false);
    await settle(50);
    expect(c.busy, false);
    c.dispose();
  });

  test('26. buka ulang saat proses tutup belum selesai: diminta menunggu, lalu berhasil setelah selesai', () async {
    final api = FakeOverlay();
    final says = <String>[];
    final c = mkCtl(api, says);
    await c.toggleMirror();
    api.closeGate = Completer<void>();
    final closing = c.toggleOverlay(); // tutup tertahan
    await settle(5);
    expect(c.mirrorOn, false, reason: 'mirror sudah dihentikan lebih dulu');
    await c.toggleMirror(); // ditolak, tidak membuat overlay ganda
    expect(says.last, contains('Sedang memproses'));
    expect(api.showCalls, 1);
    api.closeGate!.complete();
    await closing;
    expect(c.overlayOn, false);
    expect(api.running, false);
    expect(c.busy, false);
    api.closeGate = null;
    await c.toggleMirror();
    expect(c.mirrorOn, true);
    expect(api.running, true);
    expect(api.showCalls, 2);
    expect(api.showWhileRunning, 0);
    c.dispose();
  });

  test('27. layanan lama masih berjalan padahal status tertutup: ditutup dulu, bukan show() yang justru menutup jendela', () async {
    final api = FakeOverlay()..running = true;
    final c = mkCtl(api, []);
    await c.toggleMirror();
    expect(api.closeCalls, greaterThanOrEqualTo(1));
    expect(api.showWhileRunning, 0);
    expect(api.running, true);
    expect(c.mirrorOn, true);
    c.dispose();
  });

  test('28. tidak ada listener/timer ganda: dua sesi berurutan, hanya satu listener dan heartbeat berjalan; dispose menghentikan semua', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    await c.toggleMirror(); // tutup mirror (overlay tetap terbuka)
    expect(c.mirrorOn, false);
    expect(c.overlayOn, true);
    expect(api.bus.hasListeners, false);
    final hb0 = hbCount(api);
    await settle(70);
    expect(hbCount(api), hb0);
    await c.toggleMirror(); // buka lagi tanpa show() ulang
    expect(api.showCalls, 1);
    expect(c.sessionsStarted, 2);
    final a = hbCount(api);
    await settle(110);
    final b = hbCount(api);
    expect(b - a, lessThanOrEqualTo(7), reason: 'satu heartbeat 20 ms: sekitar 5 dalam 110 ms (dua timer akan ~10)');
    expect(b - a, greaterThanOrEqualTo(2));
    c.dispose();
    final total = api.sent.length;
    await settle(70);
    expect(api.sent.length, total, reason: 'setelah dispose tidak ada pengiriman');
    expect(api.bus.hasListeners, false);
  });

  test('29. isActive() melempar error: dianggap hidup, status tidak dibalik; X lalu buka ulang tetap berjalan', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    api.failActive = true;
    await settle(70);
    expect(c.mirrorOn, true);
    expect(c.overlayOn, true);
    api.failActive = false;
    api.overlayX();
    await settle(2);
    expect(c.overlayOn, false);
    expect(c.mirrorOn, false);
    await c.toggleMirror();
    expect(c.mirrorOn, true);
    c.dispose();
  });

  test('30. instrumen non-forex: ditolak dengan pesan, tidak membuka jendela', () async {
    final api = FakeOverlay();
    final says = <String>[];
    final c = mkCtl(api, says, fx: false);
    await c.toggleMirror();
    expect(says.single, contains('forex'));
    expect(api.showCalls, 0);
    expect(c.busy, false);
  });

  test('31. GONE/CLOSE dari sesi lama tidak mematikan sesi baru; callback sesi lama tidak berefek', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    final s1 = c.sync!;
    final sid1 = s1.sid;
    await c.toggleMirror(); // tutup mirror, jendela tetap terbuka
    await c.toggleMirror(); // sesi baru
    final s2 = c.sync!;
    expect(s2.sid, greaterThan(sid1));
    // pesan terlambat milik sesi lama
    api.inbound.add('${cmBackPrefix}{"m":"GONE","sid":$sid1}');
    api.inbound.add('${cmBackPrefix}{"m":"CLOSE","sid":$sid1}');
    expect(c.mirrorOn, true);
    expect(c.overlayOn, true);
    expect(identical(c.sync, s2), true);
    expect(api.bus.hasListeners, true);
    // callback yang dipegang sesi lama tidak boleh menutup sesi baru
    s1.onGone?.call();
    s1.onClose?.call();
    expect(c.mirrorOn, true);
    expect(c.overlayOn, true);
    expect(identical(c.sync, s2), true);
    // GONE milik sesi aktif tetap bekerja
    api.inbound.add('${cmBackPrefix}{"m":"GONE","sid":${s2.sid}}');
    expect(c.mirrorOn, false);
    expect(c.overlayOn, false);
    c.dispose();
  });

  test('32. pembersihan sesi lama tidak menghapus listener sesi baru', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    api.overlayX(); // GONE -> bersihkan
    await c.toggleMirror(); // sesi baru langsung
    expect(c.mirrorOn, true);
    expect(api.bus.hasListeners, true);
    final s2 = c.sync!;
    await settle(60);
    expect(identical(c.sync, s2), true, reason: 'retry/heartbeat sesi lama tidak mengganggu');
    expect(api.showCalls, 2);
    expect(api.showWhileRunning, 0);
    // pesan balik untuk sesi baru masih diproses
    api.inbound.add('${cmBackPrefix}{"m":"RESYNC","sid":${s2.sid}}');
    final before = api.sent.length;
    await settle(5);
    expect(api.sent.length, greaterThan(before), reason: 'RESYNC dijawab FULL oleh sesi baru');
    c.dispose();
  });

  test('33. isActive() selalu gagal: status tidak terkunci, tombol tetap membuka ulang jendela', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    api.failActive = true;
    api.overlayX(deliverGone: false); // jendela tertutup, tidak ada pesan, isActive tidak bisa dipercaya
    await c.toggleMirror(); // menghentikan mirror (status usang)
    expect(c.mirrorOn, false);
    await c.toggleMirror(); // harus membuka lagi walau isActive gagal
    expect(c.mirrorOn, true);
    expect(api.running, true, reason: 'jendela benar-benar terbuka lagi');
    expect(api.showWhileRunning, 0);
    expect(c.busy, false);
    c.dispose();
  });

  test('34. refresh dari luar (aplikasi aktif kembali) tidak mengganggu proses buka/tutup yang sedang berjalan', () async {
    final api = FakeOverlay();
    final c = mkCtl(api, []);
    await c.toggleMirror();
    api.closeGate = Completer<void>();
    final closing = c.toggleOverlay();
    await settle(5);
    api.running = false;
    await c.refresh();
    expect(c.overlayOn, true, reason: 'refresh diabaikan saat proses berjalan');
    api.closeGate!.complete();
    await closing;
    expect(c.overlayOn, false);
    expect(c.busy, false);
    // saat idle, refresh menyegarkan status usang
    api.closeGate = null;
    await c.toggleMirror();
    api.overlayX(deliverGone: false);
    expect(c.overlayOn, true);
    await c.refresh();
    expect(c.overlayOn, false);
    expect(c.mirrorOn, false);
    c.dispose();
  });

  test('35. REPRODUKSI bug: memakai stream single-subscription plugin langsung per sesi -> sesi kedua gagal "Stream has already been listened to"', () async {
    final api = _NaiveOverlay(); // messages = inbound.stream langsung, seperti kode lama
    final says = <String>[];
    final c = mkCtl(api, says);
    await c.toggleMirror(); // sesi pertama baik
    expect(c.mirrorOn, true);
    await c.toggleMirror(); // tutup mirror (listener dibatalkan)
    await c.toggleMirror(); // sesi kedua: listen() kedua pada stream yang sama
    expect(c.mirrorOn, false);
    expect(says.last, contains('Stream has already been listened to'));
    expect(c.lastError, contains('#0'), reason: 'jejak tumpukan dicatat untuk debugging');
    expect(c.busy, false);
    c.dispose();
  });

  test('36. perbaikan: plugin didengarkan SEKALI, sesi berulang 10x tanpa "already been listened", FULL diterima setelah setiap buka ulang', () async {
    final api = FakeOverlay();
    final says = <String>[];
    final c = mkCtl(api, says);
    final rx = ChartMirrorReceiver();
    var idx = 0;
    for (var i = 0; i < 10; i++) {
      await c.toggleMirror();
      expect(c.mirrorOn, true, reason: 'siklus $i; pesan: $says');
      await settle();
      for (var k = idx; k < api.sent.length; k++) {
        rx.handle(api.sent[k]);
      }
      idx = api.sent.length;
      expect(rx.sid, c.sync!.sid);
      expect(rx.snap, isNotNull, reason: 'FULL diterima setelah buka ulang (siklus $i)');
      expect(rx.snap!.candles.length, 400);
      if (i.isEven) {
        await c.toggleOverlay(); // tombol halaman utama
      } else {
        api.overlayX(); // tombol X
        rx.notifyGone();
        await settle(30);
      }
      for (var k = idx; k < api.sent.length; k++) {
        rx.handle(api.sent[k]);
      }
      idx = api.sent.length;
      expect(c.mirrorOn, false);
      expect(c.overlayOn, false);
      expect(api.bus.hasListeners, false, reason: 'tidak ada pendengar tersisa');
    }
    expect(api.bus.sourceListens, 1, reason: 'sumber single-subscription hanya didengarkan sekali');
    expect(says.where((m) => m.contains('already been listened')), isEmpty);
    expect(says, isEmpty);
    c.dispose();
  });

  test('37. OverlayBus: banyak pendengar bergantian dan bersamaan, sumber hanya sekali, galat diteruskan', () async {
    final src = StreamController<dynamic>(sync: true); // single-subscription
    final bus = OverlayBus(() => src.stream);
    final a = <dynamic>[], b = <dynamic>[], errs = <Object>[];
    final s1 = bus.stream.listen(a.add);
    final s2 = bus.stream.listen(b.add, onError: errs.add);
    src.add(1);
    await s1.cancel();
    src.add(2);
    await s2.cancel();
    final errs3 = <Object>[];
    final s3 = bus.stream.listen(a.add, onError: errs3.add); // pendengar baru setelah semua dibatalkan
    src.add(3);
    src.addError(StateError('x'));
    await Future<void>.delayed(Duration.zero);
    await s3.cancel();
    expect(a, [1, 3]);
    expect(b, [1, 2]);
    expect(errs3.length, 1, reason: 'galat sumber diteruskan ke pendengar');
    expect(bus.sourceListens, 1);
    expect(() => src.stream.listen((_) {}), throwsStateError, reason: 'sumber asli memang single-subscription');
    expect(bus.hasListeners, false);
  });

  test('38. pesan lama yang ditahan plugin sebelum ada pendengar (GONE basi) dibuang oleh prime(), tidak mematikan sesi baru', () async {
    final api = FakeOverlay();
    api.inbound.add('${cmBackPrefix}{"m":"GONE"}'); // ditahan plugin (belum ada pendengar)
    api.bus.prime(); // halaman Analisis dibuat
    await settle(2);
    final c = mkCtl(api, []);
    await c.toggleMirror();
    await settle(10);
    expect(c.mirrorOn, true);
    expect(c.overlayOn, true);
    c.dispose();
  });

  test('39. jalur plugin: overlayListener hanya disentuh satu kali di seluruh kode (OverlayBus); engine floating lama tetap memakai handler lamanya', () {
    var n = 0;
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final line in f.readAsLinesSync()) {
        final t = line.trimLeft();
        if (t.startsWith('//')) continue;
        n += 'FlutterOverlayWindow.overlayListener'.allMatches(line.split('//').first).length;
      }
    }
    expect(n, 1, reason: 'semua pendengar lewat overlayBus');
    final f = src('fxlive.dart');
    expect(f.contains('sub = overlayBus.stream.listen(_onData);'), true);
    expect(f.contains('void _onData(dynamic e)'), true);
    expect(f.contains('sub?.cancel();'), true);
    expect(src('analysis_page.dart').contains('overlayBus.stream'), true);
  });

  test('payload: ukuran FULL/DELTA/VIEW dan kompatibilitas codec platform (shareData)', () async {
    final r = rig();
    final real = analyzeSmc(d0, live: d0.last.c);
    final snap = snapOf(d0).copyWith(extras: ChartExtras(reco: reco(d0.last.c), smc: real, fib: null, sr: [1.1, 1.2, 1.3]));
    await r.tx.setMode(true);
    final sw = Stopwatch()..start();
    await r.tx.pushData(snap);
    final enc = sw.elapsedMilliseconds;
    final d1 = [...d0, Candle(d0.last.t.add(const Duration(minutes: 15)), d0.last.c, d0.last.c + 0.001, d0.last.c - 0.001, d0.last.c, 80)];
    await r.tx.pushData(snap.copyWith(candles: d1, dataAt: 2000));
    r.tx.pushView(view(count: 80));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final st = r.tx.stats;
    final sw2 = Stopwatch()..start();
    deliver(r.pipe, r.rx);
    final dec = sw2.elapsedMilliseconds;
    // ignore: avoid_print
    print('PAYLOAD FULL=${st.lastFullBytes}B (1500 candle, SMC nyata) DELTA=${st.lastDeltaBytes}B VIEW=${st.lastViewBytes}B '
        'encodeFULL=${enc}ms decodeSemua=${dec}ms maks=${st.maxBytes}B');
    expect(st.lastFullBytes, lessThan(400 * 1024));
    expect(st.lastDeltaBytes, lessThan(40 * 1024));
    expect(st.lastViewBytes, lessThan(600));
    // String JSON lolos kedua codec yang mungkin dipakai paket (JSON & Standard) tanpa berubah
    for (final m in r.pipe.msgs) {
      final j = const JSONMessageCodec().decodeMessage(const JSONMessageCodec().encodeMessage(m));
      expect(j, m);
      final s = const StandardMessageCodec().decodeMessage(const StandardMessageCodec().encodeMessage(m));
      expect(s, m);
    }
  });

  testWidgets('13. PricePainter menggambar piksel identik dari objek asli dan dari hasil round-trip (Analisis = floating)', (tester) async {
    await tester.runAsync(() async {
      final real = analyzeSmc(d0, live: d0.last.c);
      final s0 = snapOf(d0).copyWith(extras: ChartExtras(reco: reco(d0.last.c), smc: real, fib: FibPlan(true, 'CB', 1300, d0.last.c - 0.02, d0.last.c), sr: [1.09, 1.12]));
      final s1 = ChartSnapshot.fromJson(jsonDecode(jsonEncode(s0.toJson())) as Map<String, dynamic>);
      Future<List<int>> render(ChartSnapshot s) async {
        priceDec = s.priceDec;
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        final v = ChartView(count: 120, off: 12, cross: 1450, oFib: true, oMoon: false, maSel: const {5, 20});
        PricePainter(
                d: s.candles,
                ind: Indicators(s.candles),
                count: v.count,
                offset: v.offset,
                reco: s.extras.reco,
                zoneLabel: v.zoneLabel,
                oMA: v.oMA,
                maSel: v.maSel,
                oBB: v.oBB,
                oSR: v.oSR,
                sr: s.extras.sr,
                smc: s.extras.smc,
                oSMC: v.oSMC,
                oFib: v.oFib,
                fibPlan: s.extras.fib,
                cross: v.cross)
            .paint(c, const Size(420, 300));
        final img = await rec.endRecording().toImage(420, 300);
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        return bd!.buffer.asUint8List().toList();
      }

      final a = await render(s0), b = await render(s1);
      expect(a.length, b.length);
      var diff = 0;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) diff++;
      }
      expect(diff, 0);
      expect(a.any((x) => x != 0), true, reason: 'gambar tidak boleh kosong');
    });
  });
}
