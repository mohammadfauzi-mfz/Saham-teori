// Uji fix "Chart Mirror tetap live saat aplikasi di background".
// Memakai fungsi murni asli (lib/mirror_bg.dart), pengirim/penerima Chart Mirror asli, dan penjaga sumber pada analysis_page.dart.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/chart_mirror.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/mirror_bg.dart';
import 'chart_mirror_test.dart' show walk, snapOf, rig, deliver;

/// Tiruan keputusan timer halaman Analisis (memakai fungsi asli keepRefreshTimer; sama dengan _applyTimer).
class PageSim {
  bool autoOn = true, fx = true, resumed = true, mirrorOn = false, timer = false;
  int created = 0, live = 0;
  int? lu;
  void apply() {
    final want = keepRefreshTimer(autoOn: autoOn, fx: fx, resumed: resumed, mirrorOn: mirrorOn);
    if (!want) {
      if (timer) live--;
      timer = false;
    } else if (!timer) {
      timer = true;
      created++;
      live++;
    }
  }

  void lifecycle(bool r) {
    resumed = r;
    apply();
  }
}

String fnBody(String s, String sig) {
  final i = s.indexOf(sig);
  expect(i, greaterThan(-1), reason: sig);
  var d = 0;
  for (var k = s.indexOf('{', i); k < s.length; k++) {
    if (s[k] == '{') d++;
    if (s[k] == '}' && --d == 0) return s.substring(i, k + 1);
  }
  fail('badan tidak ditemukan: $sig');
}

void main() {
  final page = File('lib/analysis_page.dart').readAsStringSync();

  test('1. keepRefreshTimer: tabel kebenaran', () {
    bool k(bool a, bool f, bool r, bool m) => keepRefreshTimer(autoOn: a, fx: f, resumed: r, mirrorOn: m);
    expect(k(true, true, true, false), true, reason: 'foreground');
    expect(k(true, true, false, false), false, reason: 'background tanpa mirror = perilaku lama');
    expect(k(true, true, false, true), true, reason: 'background + mirror terbuka');
    expect(k(true, true, true, true), true);
    expect(k(false, true, false, true), false, reason: 'auto-refresh mati: tidak ada timer');
    expect(k(true, false, false, true), false, reason: 'bukan forex');
  });

  test('2. foreground -> background -> foreground: satu timer saja, tanpa timer ganda', () {
    final s = PageSim()..apply();
    expect(s.live, 1);
    s.mirrorOn = true;
    s.apply(); // mirror dibuka di foreground
    for (var i = 0; i < 5; i++) {
      s.lifecycle(false); // inactive/hidden/paused berulang
      expect(s.live, 1, reason: 'tetap hidup selama mirror terbuka');
      s.lifecycle(false);
      s.lifecycle(true);
      s.lifecycle(true); // resumed berulang
      expect(s.live, 1);
    }
    expect(s.created, 1, reason: 'timer tidak pernah dibuat ulang');
  });

  test('3. tanpa mirror: perilaku lama (berhenti di background, hidup lagi di foreground)', () {
    final s = PageSim()..apply();
    s.lifecycle(false);
    expect(s.live, 0);
    s.lifecycle(true);
    expect(s.live, 1);
    expect(s.created, 2);
  });

  test('4. mirror ditutup saat di background: timer berhenti (hemat baterai)', () {
    final s = PageSim()
      ..mirrorOn = true
      ..apply();
    s.lifecycle(false);
    expect(s.live, 1);
    s.mirrorOn = false;
    s.apply(); // sama dengan onChange controller
    expect(s.live, 0);
    s.lifecycle(true);
    expect(s.live, 1);
    expect(s.created, 2);
  });

  test('5. mirrorSourceActive (bidang act): jujur terhadap kesegaran data', () {
    bool a({bool auto = true, bool fx = true, bool res = false, bool timer = true, int? lu, int now = 1000000, int sec = 10}) =>
        mirrorSourceActive(autoOn: auto, fx: fx, resumed: res, timerOn: timer, luMs: lu, nowMs: now, sec: sec);
    expect(a(lu: 1000000 - 5000), true, reason: 'background, timer hidup, data segar');
    expect(a(lu: 1000000 - 41000), false, reason: 'data > max(30,3*10+10)=40 dtk: sumber berhenti');
    expect(a(lu: 1000000 - 39000), true);
    expect(a(lu: 1000000 - 5000, timer: false), false, reason: 'timer mati = tidak memperbarui walau lu masih baru');
    expect(a(lu: null), true, reason: 'baru mulai');
    expect(a(auto: false, res: true), true, reason: 'auto mati + foreground: perilaku lama');
    expect(a(auto: false, res: false), false, reason: 'auto mati + background: perilaku lama');
    expect(a(sec: 60, lu: 1000000 - 150000), true, reason: 'batas ikut interval: 3*60+10=190 dtk');
    expect(a(sec: 60, lu: 1000000 - 191000), false);
  });

  test('6. ujung-ke-ujung (pengirim+penerima asli): LIVE di background, harga/candle terus berubah, STALE saat sumber berhenti, FULL+LIVE setelah resume', () async {
    final base = DateTime(2026, 1, 1, 10);
    var now = base;
    final sim = PageSim()
      ..mirrorOn = true
      ..apply();
    final r = rig(clock: () => now);
    final d0 = walk(400, 3);
    List<Candle> bump(int i) => [...d0.sublist(0, d0.length - 1), Candle(d0.last.t, d0.last.o, d0.last.h + 0.01, d0.last.l - 0.01, d0.last.c + 0.001 * i, d0.last.v)];
    await r.tx.setMode(true);
    sim.lu = now.millisecondsSinceEpoch;
    await r.tx.pushData(snapOf(d0, at: now.millisecondsSinceEpoch));
    r.tx.startHeartbeat(
        () => {
              'act': mirrorSourceActive(
                  autoOn: sim.autoOn, fx: sim.fx, resumed: sim.resumed, timerOn: sim.timer, luMs: sim.lu, nowMs: now.millisecondsSinceEpoch, sec: 10),
              'auto': true,
              'sec': 10,
              'lu': sim.lu,
              'err': false,
            },
        every: const Duration(milliseconds: 5));
    var from = 0;
    Future<void> flow() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      deliver(r.pipe, r.rx, from);
      from = r.pipe.msgs.length;
    }

    await flow();
    expect(r.rx.status(now), MirrorStatus.live, reason: 'foreground');

    // ---- background: timer hidup (mirror terbuka), tiap 10 dtk satu refresh -> snapshot dikirim dari jalur refresh
    sim.lifecycle(false);
    expect(sim.live, 1);
    for (var i = 1; i <= 6; i++) {
      now = now.add(const Duration(seconds: 10));
      sim.lu = now.millisecondsSinceEpoch; // refreshQuiet sukses
      final nd = bump(i);
      await r.tx.pushData(snapOf(nd, at: now.millisecondsSinceEpoch));
      await flow();
      expect(r.rx.status(now), MirrorStatus.live, reason: 'background, refresh ke-$i');
      expect(r.rx.snap!.candles.last.c, nd.last.c, reason: 'harga terakhir mengikuti sumber');
    }
    final kinds = [for (var i = 0; i < r.pipe.msgs.length; i++) r.pipe.j(i)['m']];
    expect(kinds.where((m) => m == 'D').length, greaterThanOrEqualTo(1), reason: 'pembaruan lewat DELTA (protokol tidak berubah)');
    expect(kinds.where((m) => m == 'F').length, 1, reason: 'FULL hanya sekali selama background');
    expect(sim.created, 1);

    // ---- sumber berhenti (refresh gagal terus): timer ada tapi tidak ada pembaruan > 40 dtk
    now = now.add(const Duration(seconds: 60));
    await flow();
    final lastH = [for (var i = r.pipe.msgs.length - 1; i >= 0; i--) if (r.pipe.j(i)['m'] == 'H') r.pipe.j(i)].first;
    expect(lastH['act'], false, reason: 'heartbeat tidak berbohong');
    expect(r.rx.status(now), MirrorStatus.stale);
    expect(r.rx.snap, isNotNull, reason: 'snapshot terakhir tetap tampil');

    // ---- resume: announce() -> FULL, lalu refreshQuiet mengirim data terbaru -> LIVE lagi
    final before = r.pipe.msgs.length;
    sim.lifecycle(true);
    expect(sim.live, 1);
    expect(sim.created, 1, reason: 'resume tidak membuat timer baru');
    await r.tx.announce();
    now = now.add(const Duration(seconds: 1));
    sim.lu = now.millisecondsSinceEpoch;
    final fresh = bump(9);
    await r.tx.pushData(snapOf(fresh, at: now.millisecondsSinceEpoch));
    await flow();
    final after = [for (var i = before; i < r.pipe.msgs.length; i++) r.pipe.j(i)['m']];
    expect(after, contains('F'), reason: 'FULL diterima setelah resume');
    expect(r.rx.snap!.candles.last.c, fresh.last.c);
    expect(r.rx.status(now), MirrorStatus.live);
    r.tx.dispose();
  });

  test('7. penjaga sumber analysis_page.dart: satu timer, idempoten, dikendalikan fungsi keepRefreshTimer', () {
    expect(RegExp(r'Timer\.periodic\(').allMatches(page).length, 1, reason: 'hanya satu pembuat timer di halaman Analisis');
    expect(page, contains('_timer ??= Timer.periodic('));
    final life = fnBody(page, 'void didChangeAppLifecycleState');
    expect(life, isNot(contains('cancel')), reason: 'lifecycle tidak lagi membatalkan timer tanpa memeriksa mirror');
    expect(life.split('_applyTimer()').length - 1, 2, reason: 'dipanggil di cabang resumed dan non-resumed');
    expect(life, contains('_cmc.sync?.announce()'), reason: 'resume: FULL dikirim ulang');
    expect(life, contains('refreshQuiet()'));
    expect(fnBody(page, 'bool get _wantTimer'), contains('keepRefreshTimer('));
    expect(fnBody(page, 'bool get _wantTimer'), contains('_cmc.mirrorOn'));
    expect(fnBody(page, 'void _restartTimer()'), isNot(contains('Timer.periodic')));
    expect(page, contains('_applyTimer(); // Chart Mirror dibuka/ditutup'));
  });

  test('8. penjaga sumber: snapshot dikirim dari refreshQuiet (bukan hanya build), tanpa duplikat', () {
    final rq = fnBody(page, 'Future<void> refreshQuiet()');
    expect(rq.indexOf('lastUp = DateTime.now()'), lessThan(rq.indexOf('_cmTick()')), reason: 'push sesudah data baru dipasang');
    expect(rq.split('_cmTick()').length - 1, 1);
    expect(fnBody(page, 'Future<void> _zoneReco'), contains('_cmTick()'), reason: 'perubahan rekomendasi zona ikut terkirim di background');
    final tick = fnBody(page, 'void _cmTick()');
    expect(tick, contains('sig != _cmSig'), reason: 'dedup: tidak mengirim ulang bila data tidak berubah');
    expect(tick, contains('s.pushData(snap)'));
    expect(tick, contains('s.pushView('));
    expect(page, contains('    _cmTick();'), reason: 'jalur build tetap ada untuk perubahan tampilan (zoom/scroll)');
  });

  test('9. penjaga sumber: heartbeat act memakai mirrorSourceActive, bukan sekadar status lifecycle', () {
    final info = page.substring(page.indexOf('info: () => {'), page.indexOf('canMirror: () => fx'));
    expect(info, contains("'act': mirrorSourceActive("));
    expect(info, isNot(contains('lifecycleState == AppLifecycleState.resumed')));
    expect(info, contains('timerOn: _timer != null'));
    expect(info, contains('lu'));
  });

  test('10. protokol dan mesin tidak disentuh: file ini tidak mengimpor/mengubah protokol, helper murni tanpa Flutter', () {
    final bg = File('lib/mirror_bg.dart').readAsStringSync();
    expect(bg, isNot(contains('import ')), reason: 'fungsi murni tanpa dependensi');
    final cm = File('lib/chart_mirror.dart').readAsStringSync();
    expect(cm, isNot(contains('mirror_bg')), reason: 'chart_mirror.dart tidak bergantung pada helper ini');
  });
}
