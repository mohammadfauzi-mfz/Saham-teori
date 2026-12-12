import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/ob_alert.dart';
import 'package:saham_teori/ob_config.dart';
import 'package:saham_teori/ob_panel.dart';
import 'package:saham_teori/ob_strength.dart';
import 'package:saham_teori/smc.dart';

final _t0 = DateTime.utc(2026, 1, 5);
// candle terakhir TF OB (idx 119) dibuka 05:45 UTC 6 Jan, close 06:00; entry mulai 06:00, candle tindak lanjut (idx 7) close 06:40
final _entryClose = _t0.add(const Duration(minutes: 15 * 120 + 40));
const _code = 'XAUUSD', _iv = '15m';

Candle cd(int i, double o, double h, double l, double c) => Candle(_t0.add(Duration(minutes: 15 * i)), o, h, l, c, 0);

/// 120 candle M15 di sekitar 2670; OB bullish 2661-2664 (candle 100), break CHoCH di 101, tiga candle sesudahnya searah di atas zona;
/// candle terakhir ditutup di dalam zona (harga kini dekat zona).
List<Candle> fixture() {
  final d = <Candle>[for (var i = 0; i < 120; i++) cd(i, 2670, 2671, 2669, 2670)];
  d[100] = cd(100, 2663.5, 2664.0, 2661.0, 2661.5);
  d[101] = cd(101, 2662.0, 2673.0, 2661.8, 2672.0);
  for (var i = 102; i <= 104; i++) {
    d[i] = cd(i, 2672.0, 2674.0, 2671.5, 2673.0);
  }
  d[119] = cd(119, 2664.5, 2665.0, 2662.5, 2663.0);
  return d;
}

SmcBreak mainBreak() => SmcBreak(95, 101, 2668.0, true, true, prevTrend: -1, closeP: 2672)
  ..dirOk = true
  ..dispBodyAtr = true
  ..dispRatio = true;

SmcZone zone() => SmcZone(100, 101, 2661.0, 2664.0, true, 'OB');

Smc smcOf(SmcZone z, SmcBreak b) => Smc(1, 2663.0, 2.0, [b], [z], [], [], null, null, null, null, null, null, null, '', allBreaks: [b]);

/// candle TF entry sesudah OB terbentuk (simulasi BUY): sentuh -> CHoCH + displacement -> tindak lanjut.
List<Candle> entryConfirmed() {
  const r = [
    [2665.8, 2666.2, 2664.9, 2665.0],
    [2665.0, 2665.2, 2663.6, 2663.9],
    [2663.9, 2664.4, 2662.6, 2663.0],
    [2663.0, 2664.6, 2662.8, 2664.4],
    [2664.4, 2665.1, 2663.9, 2664.9],
    [2664.9, 2665.0, 2664.1, 2664.3],
    [2664.4, 2667.6, 2664.2, 2667.4],
    [2667.4, 2668.4, 2666.6, 2668.0],
  ];
  final t = fixture()[119].t.add(const Duration(minutes: 15)); // sesudah candle terakhir TF OB close; 8 candle 5m, close terakhir +40 menit
  return [for (var i = 0; i < r.length; i++) Candle(t.add(Duration(minutes: 5 * i)), r[i][0], r[i][1], r[i][2], r[i][3], 0)];
}

SmcBreak entryBreak() => SmcBreak(4, 6, 2665.1, true, true, prevTrend: -1, closeP: 2667.4)
  ..dirOk = true
  ..dispBodyAtr = true
  ..dispRatio = true;

class Sent {
  final int id;
  final String title, body;
  final bool high;
  Sent(this.id, this.title, this.body, this.high);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final defPrefs = ObAlert.prefs, defSender = ObAlert.sender, defFetch = ObAlert.entryFetch, defBreaks = ObAlert.entryBreaks;
  final defHtf = ObAlert.htfRel, defAnalyze = ObAlert.analyze, defLim = ObAlert.nearLim, defNow = ObAlert.nowMs;
  late List<Sent> sent;
  late List<Candle> d;
  late SmcZone z;
  var entry = <Candle>[];
  var entryBr = <SmcBreak>[];
  int now = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sent = [];
    d = fixture();
    z = zone();
    entry = [];
    entryBr = [];
    now = _entryClose.add(const Duration(minutes: 10)).millisecondsSinceEpoch; // 10 menit sesudah candle tindak lanjut close (06:50)
    ObAlert.prefs = defPrefs;
    ObAlert.sender = (id, t, b, h) async => sent.add(Sent(id, t, b, h));
    ObAlert.analyze = (c, i, dd) => smcOf(z, mainBreak());
    ObAlert.htfRel = (c, i, b) async => ObHtf.with_;
    ObAlert.nearLim = () async => 1.0;
    ObAlert.entryFetch = (c, i) async => entry.isEmpty ? null : entry;
    ObAlert.entryBreaks = (c, e) => entryBr;
    ObAlert.nowMs = () => now;
    ObConfig.timeoutMs = 8000;
    ObAlert.clearCaches();
  });

  tearDown(() {
    ObAlert.prefs = defPrefs;
    ObAlert.sender = defSender;
    ObAlert.entryFetch = defFetch;
    ObAlert.entryBreaks = defBreaks;
    ObAlert.htfRel = defHtf;
    ObAlert.analyze = defAnalyze;
    ObAlert.nearLim = defLim;
    ObAlert.nowMs = defNow;
    ObConfig.timeoutMs = 8000;
    ObConfig.fibConventionVerified = false;
  });

  group('tiga tahap dan dedup', () {
    test('A -> B -> C berurutan, satu tahap per pemindaian, tanpa duplikat', () async {
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.last.title.contains('OB KUAT TERDETEKSI'), isTrue);
      expect(sent.last.high, isFalse);

      await ObAlert.check(_code, _iv, d); // OB dekat harga, belum ada konfirmasi
      expect(sent.length, 2);
      expect(sent.last.title.contains('OB ENTRY SETUP'), isTrue);
      expect(sent.last.title.contains('MENUNGGU KONFIRMASI'), isTrue);

      await ObAlert.check(_code, _iv, d); // ulang: tidak ada tambahan
      expect(sent.length, 2);

      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 3);
      expect(sent.last.title.contains('OB ENTRY CONFIRMED'), isTrue);
      expect(sent.last.high, isTrue);

      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 3);
      expect(sent.map((s) => s.id).toSet().length, 3); // ID berbeda per tahap
    });

    test('A tidak dapat langsung menjadi C, walau harga sudah di zona dan struktur terkonfirmasi', () async {
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent.map((s) => s.title.contains('OB KUAT') ? 'A' : (s.title.contains('SETUP') ? 'B' : 'C')).toList(), ['A']);
      await ObAlert.check(_code, _iv, d);
      expect(sent.map((s) => s.title.contains('OB KUAT') ? 'A' : (s.title.contains('SETUP') ? 'B' : 'C')).toList(), ['A', 'B']);
      await ObAlert.check(_code, _iv, d);
      expect(sent.map((s) => s.title.contains('OB KUAT') ? 'A' : (s.title.contains('SETUP') ? 'B' : 'C')).toList(), ['A', 'B', 'C']);
    });

    test('status tersimpan A dan harga jauh dari zona: tidak ada B maupun C', () async {
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      ObAlert.nearLim = () async => 0.5;
      await ObAlert.check(_code, _iv, d); // A (harga di zona saat ini)
      final far = [...d, cd(120, 2690, 2691, 2689, 2690)];
      await ObAlert.check(_code, _iv, d, recent: far);
      await ObAlert.check(_code, _iv, d, recent: far);
      expect(sent.length, 1);
    });

    test('tahap tersimpan A dengan konfirmasi sudah ada: berikutnya B, bukan C', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'A', 't': now, 'hi': true}})
      });
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('OB ENTRY SETUP'), isTrue);
    });

    test('tahap B tersimpan + konfirmasi valid: C terkirim sekali (dedup)', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('CONFIRMED'), isTrue);
    });

    test('momentum lemah atau belum tersedia: tidak ada notifikasi A', () async {
      final weak = fixture();
      for (var i = 102; i <= 104; i++) {
        weak[i] = cd(i, 2672, 2672.5, 2660, 2661.5); // bearish, kembali ke zona
      }
      await ObAlert.check(_code, _iv, weak);
      expect(sent, isEmpty);
      final shortAfter = fixture().sublist(0, 103); // hanya 1 candle sesudah break
      await ObAlert.check(_code, _iv, shortAfter);
      expect(sent, isEmpty);
    });

    test('tanpa konfirmasi struktur, C tidak pernah dikirim (menyentuh OB bukan konfirmasi)', () async {
      entry = entryConfirmed();
      entryBr = []; // tidak ada CHoCH
      for (var i = 0; i < 4; i++) {
        await ObAlert.check(_code, _iv, d);
      }
      expect(sent.length, 2); // hanya A dan B
      expect(sent.any((s) => s.title.contains('CONFIRMED')), isFalse);
    });

    test('data TF entry tidak tersedia: C tidak dikirim', () async {
      for (var i = 0; i < 3; i++) {
        await ObAlert.check(_code, _iv, d);
      }
      expect(sent.any((s) => s.title.contains('CONFIRMED')), isFalse);
    });

    test('pemeriksaan bersamaan (race): tiap tahap terkirim tepat sekali, tanpa duplikat', () async {
      await Future.wait([for (var i = 0; i < 6; i++) ObAlert.check(_code, _iv, d)]);
      expect(sent.where((s) => s.title.contains('OB KUAT')).length, 1);
      expect(sent.where((s) => s.title.contains('OB ENTRY SETUP')).length, 1);
      expect(sent.length, 2);
      expect(sent.map((s) => s.id).toSet().length, sent.length);
    });

    test('isolate lain sudah mengirim tahap lebih lanjut: tidak mengirim ulang', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
      await ObAlert.check(_code, _iv, d);
      expect(sent.any((s) => s.title.contains('OB KUAT')), isFalse);
    });

    test('catatan OB yang tidak aktif dan melewati TTL 30 hari dibersihkan; OB aktif tetap A->B', () async {
      final hour = 3600 * 1000;
      expect(ObConfig.dedupTtlHours, 720);
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({
          'junk-lama': {'s': 'C', 't': now - (ObConfig.dedupTtlHours + 1) * hour, 'hi': true},
          'junk-baru': {'s': 'A', 't': now - 10 * hour, 'hi': true},
        })
      });
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('OB KUAT'), isTrue);
      final st = await ObAlert.stages();
      expect(st.containsKey('junk-lama'), isFalse);
      expect(st.containsKey('junk-baru'), isTrue);
    });

    test('OB yang bertahan lebih dari 72 jam tidak mengirim A berulang', () async {
      final hour = 3600 * 1000;
      await ObAlert.check(_code, _iv, d); // A
      await ObAlert.check(_code, _iv, d); // B
      expect(sent.length, 2);
      for (var i = 0; i < 30; i++) {
        now += 5 * hour; // 150 jam, pemindaian tiap 5 jam
        await ObAlert.check(_code, _iv, d);
      }
      expect(sent.length, 2);
      expect(sent.where((s) => s.title.contains('OB KUAT')).length, 1);
    });

    test('lompatan 80 jam tanpa pemindaian: catatan tetap, A tidak dikirim ulang', () async {
      await ObAlert.check(_code, _iv, d); // A
      now += 80 * 3600 * 1000;
      await ObAlert.check(_code, _iv, d); // B, bukan A lagi
      expect(sent.map((s) => s.title.contains('OB KUAT') ? 'A' : 'B').toList(), ['A', 'B']);
    });

    test('OB aktif dengan catatan sangat tua (melewati TTL) tidak dihapus', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'A', 't': now - (ObConfig.dedupTtlHours + 100) * 3600 * 1000, 'hi': true}})
      });
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('OB ENTRY SETUP'), isTrue); // lanjut ke B, bukan A ulang
    });

    test('batas 300 catatan: yang tidak aktif dan paling lama dihapus, OB aktif tidak', () async {
      final hour = 3600 * 1000;
      final id = obId(_code, _iv, d, z)!;
      final m = <String, dynamic>{
        for (var i = 0; i < 305; i++) 'junk$i': {'s': 'A', 't': now - (100 + i) * hour, 'hi': true}, // lebih tua dari activeGraceHours
        id: {'s': 'A', 't': now - 400 * hour, 'hi': true}, // paling lama dari semua, tetapi aktif
      };
      SharedPreferences.setMockInitialValues({ObAlert.stateKey: jsonEncode(m)});
      await ObAlert.check(_code, _iv, d);
      final st = await ObAlert.stages();
      expect(st.length, lessThanOrEqualTo(ObConfig.maxRecords));
      expect(st.containsKey(id), isTrue);
      expect(st.containsKey('junk0'), isTrue); // terbaru dipertahankan
      expect(st.containsKey('junk304'), isFalse); // terlama dihapus
      expect(sent.length, 1);
      expect(sent.first.title.contains('OB ENTRY SETUP'), isTrue);
    });

    test('lebih dari 300 OB aktif: batas bersifat lunak, tidak ada catatan aktif yang dihapus', () async {
      final hour = 3600 * 1000;
      final m = <String, dynamic>{
        for (var i = 0; i < 320; i++) 'aktif$i': {'s': 'B', 't': now - (1 + i % 60) * hour, 'hi': true}, // disegarkan dalam 72 jam
      };
      SharedPreferences.setMockInitialValues({ObAlert.stateKey: jsonEncode(m)});
      await ObAlert.check(_code, _iv, d);
      final st = await ObAlert.stages();
      for (var i = 0; i < 320; i++) {
        expect(st.containsKey('aktif$i'), isTrue, reason: 'aktif$i');
      }
      expect(st.length, greaterThan(ObConfig.maxRecords));
    });

    test('catatan tidak aktif dihapus lebih dulu; OB aktif tetap walau melebihi batas', () async {
      final hour = 3600 * 1000;
      final m = <String, dynamic>{
        for (var i = 0; i < 310; i++) 'aktif$i': {'s': 'B', 't': now - (1 + i % 60) * hour, 'hi': true},
        for (var i = 0; i < 20; i++) 'lama$i': {'s': 'A', 't': now - (200 + i) * hour, 'hi': true},
      };
      SharedPreferences.setMockInitialValues({ObAlert.stateKey: jsonEncode(m)});
      await ObAlert.check(_code, _iv, d);
      final st = await ObAlert.stages();
      for (var i = 0; i < 310; i++) {
        expect(st.containsKey('aktif$i'), isTrue);
      }
      for (var i = 0; i < 20; i++) {
        expect(st.containsKey('lama$i'), isFalse);
      }
    });

    test('OB non-HIGH (melawan TF besar) tidak diberi notifikasi', () async {
      ObAlert.htfRel = (c, i, b) async => ObHtf.against;
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('OB invalidated tidak diberi notifikasi', () async {
      z.status = ZStatus.invalidated;
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('ID notifikasi deterministik, di dalam int32, berbeda per tahap', () {
      final a = ObAlert.notifId('k', 'A'), b = ObAlert.notifId('k', 'B');
      expect(ObAlert.notifId('k', 'A'), a);
      expect(a, isNot(b));
      for (final v in [a, b]) {
        expect(v, greaterThanOrEqualTo(1000000000));
        expect(v, lessThan(1900000000));
      }
    });
  });

  group('S1: kesegaran dan validitas C (alur)', () {
    Future<String> seedB() async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
      return id;
    }

    int cCount() => sent.where((x) => x.title.contains('CONFIRMED')).length;

    test('konfirmasi lebih dari 45 menit: C tidak dikirim, stage tetap B; tepat 45 menit: terkirim sekali, tanpa duplikat', () async {
      final id = await seedB();
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      now = _entryClose.add(const Duration(minutes: 46)).millisecondsSinceEpoch;
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
      expect((await ObAlert.stages())[id], 'B');
      now = _entryClose.add(const Duration(minutes: 45)).millisecondsSinceEpoch;
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(cCount(), 1);
      expect(sent.length, 1);
      expect((await ObAlert.stages())[id], 'C');
    });

    test('OB gugur setelah follow-through (sebelum notifikasi): C dibatalkan', () async {
      final id = await seedB();
      entry = [...entryConfirmed(), Candle(entryConfirmed().last.t.add(const Duration(minutes: 5)), 2668.0, 2668.1, 2659.0, 2660.0, 0)];
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
      expect((await ObAlert.stages())[id], 'B');
    });

    test('candle penembus yang belum close tidak membatalkan C', () async {
      await seedB();
      entry = [...entryConfirmed(), Candle(entryConfirmed().last.t.add(const Duration(minutes: 5)), 2668.0, 2668.1, 2659.0, 2660.0, 0)];
      entryBr = [entryBreak()];
      now = _entryClose.add(const Duration(minutes: 2)).millisecondsSinceEpoch; // candle idx 8 baru close +5 menit
      await ObAlert.check(_code, _iv, d);
      expect(cCount(), 1);
    });

    test('urutan A -> B -> C tetap, konfirmasi basi tidak melompati tahap', () async {
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect([for (final x in sent) x.title.contains('KUAT') ? 'A' : (x.title.contains('SETUP') ? 'B' : 'C')], ['A', 'B', 'C']);
    });
  });

  group('S2: OB partial tidak melanjutkan B/C (alur)', () {
    test('stage A + OB partial: tidak ada B', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'A', 't': now, 'hi': true}})
      });
      z.status = ZStatus.partial;
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
      expect((await ObAlert.stages())[id], 'A');
    });

    test('stage B + OB partial + konfirmasi valid dan segar: tidak ada C', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
      z.status = ZStatus.partial;
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
      expect((await ObAlert.stages())[id], 'B');
    });

    test('OB touched pada stage B tetap bisa C; OB fresh tetap A -> B -> C', () async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
      z.status = ZStatus.touched;
      z.firstTouchIdx = 119;
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('CONFIRMED'), isTrue);
      expect((await ObAlert.stages())[id], 'C');
    });
  });

  group('candle IDX harian/mingguan yang belum selesai tidak dipakai', () {
    // timestamp Yahoo IDX = buka sesi 09:00 WIB = 02:00 UTC
    List<Candle> daily(DateTime lastOpenUtc, int n) =>
        [for (var i = 0; i < n; i++) Candle(lastOpenUtc.subtract(Duration(days: n - 1 - i)), 100, 101, 99, 100, 0)];
    final mon = DateTime.utc(2026, 3, 2, 2); // Senin 09:00 WIB

    test('harian: berjalan (14:00 WIB) dibuang; selesai (16:30 WIB) dan hari berikutnya dipertahankan', () {
      final d2 = daily(mon, 5);
      expect(obClosedOnly(d2, '1d', 'BBCA.JK', DateTime.utc(2026, 3, 2, 7)).length, 4);
      expect(obClosedOnly(d2, '1d', 'BBCA.JK', DateTime.utc(2026, 3, 2, 9, 14)).length, 4); // 16:14 WIB
      expect(obClosedOnly(d2, '1d', 'BBCA.JK', DateTime.utc(2026, 3, 2, 9, 30)).length, 5); // 16:30 WIB
      expect(obClosedOnly(d2, '1d', 'BBCA.JK', DateTime.utc(2026, 3, 3, 3)).length, 5); // keesokan hari
    });

    test('mingguan: dibuang sampai Jumat jam tutup, lalu dipertahankan', () {
      final w = daily(mon, 5);
      expect(obClosedOnly(w, '1wk', 'BBCA.JK', DateTime.utc(2026, 3, 4, 8)).length, 4); // Rabu
      expect(obClosedOnly(w, '1wk', 'BBCA.JK', DateTime.utc(2026, 3, 6, 8)).length, 4); // Jumat 15:00 WIB
      expect(obClosedOnly(w, '1wk', 'BBCA.JK', DateTime.utc(2026, 3, 6, 9, 30)).length, 5); // Jumat 16:30 WIB
      expect(obClosedOnly(w, '1wk', 'BBCA.JK', DateTime.utc(2026, 3, 9, 3)).length, 5); // Senin berikutnya
    });

    test('candle terakhir yang sudah lama selesai tidak dibuang', () {
      final old = daily(DateTime.utc(2026, 2, 2, 2), 5);
      expect(obClosedOnly(old, '1d', 'BBCA.JK', DateTime.utc(2026, 3, 2, 7)).length, 5);
      expect(obClosedOnly(old, '1wk', 'BBCA.JK', DateTime.utc(2026, 3, 2, 7)).length, 5);
    });

    test('forex/intraday: dibuang hanya bila belum close; jalur IDX tidak berlaku', () {
      final m15 = [for (var i = 0; i < 5; i++) Candle(DateTime.utc(2026, 3, 2, 10).add(Duration(minutes: 15 * i)), 1, 2, 0, 1, 0)];
      expect(obClosedOnly(m15, '15m', 'XAUUSD', DateTime.utc(2026, 3, 2, 11, 5)).length, 4); // candle 11:00 baru berjalan 5 menit
      expect(obClosedOnly(m15, '15m', 'XAUUSD', DateTime.utc(2026, 3, 2, 11, 15)).length, 5);
      expect(obClosedOnly(<Candle>[], '1d', 'BBCA.JK', DateTime.utc(2026, 3, 2)).length, 0);
    });

    test('obIsIdx: hanya saham IDX; forex, emas, BTCUSD, indeks, dan simbol Yahoo bukan', () {
      for (final c in ['BBCA', 'BBRI', 'TLKM', 'BBCA.JK', 'GOTO']) {
        expect(obIsIdx(c), isTrue, reason: c);
      }
      for (final c in ['XAUUSD', 'XAGUSD', 'BTCUSD', 'EURUSD', 'USDJPY', 'USDIDR', 'EURUSD=X', 'GC=F', '^JKSE', 'DX-Y.NYB', '']) {
        expect(obIsIdx(c), isFalse, reason: c);
      }
    });

    // candle harian/mingguan 24/7 dibuka 00:00 UTC; pada 09:30 UTC (16:30 WIB) aturan IDX akan menganggapnya selesai, pasar 24/7 belum
    List<Candle> dly(DateTime lastOpenUtc, String iv, int n) {
      final step = iv == '1wk' ? const Duration(days: 7) : const Duration(days: 1);
      return [for (var i = 0; i < n; i++) Candle(lastOpenUtc.subtract(step * (n - 1 - i)), 100, 101, 99, 100, 0)];
    }

    test('BTCUSD 1d: mengikuti candle 24/7, bukan jam tutup IDX', () {
      final x = dly(DateTime.utc(2026, 3, 2), '1d', 5);
      expect(obClosedOnly(x, '1d', 'BTCUSD', DateTime.utc(2026, 3, 2, 9, 30)).length, 4); // lewat 16:15 WIB, tapi hari UTC belum usai
      expect(obClosedOnly(x, '1d', 'BTCUSD', DateTime.utc(2026, 3, 2, 23, 59)).length, 4);
      expect(obClosedOnly(x, '1d', 'BTCUSD', DateTime.utc(2026, 3, 3)).length, 5);
    });

    test('BTCUSD 1wk: selesai setelah 7 hari penuh, bukan Jumat 16:15 WIB', () {
      final x = dly(DateTime.utc(2026, 3, 2), '1wk', 5);
      expect(obClosedOnly(x, '1wk', 'BTCUSD', DateTime.utc(2026, 3, 6, 9, 30)).length, 4);
      expect(obClosedOnly(x, '1wk', 'BTCUSD', DateTime.utc(2026, 3, 8, 23, 59)).length, 4);
      expect(obClosedOnly(x, '1wk', 'BTCUSD', DateTime.utc(2026, 3, 9)).length, 5);
    });

    test('XAUUSD (dan XAGUSD): tidak memakai aturan penutupan IDX pada 1d/1wk/intraday', () {
      final x = dly(DateTime.utc(2026, 3, 2), '1d', 5);
      expect(obClosedOnly(x, '1d', 'XAUUSD', DateTime.utc(2026, 3, 2, 9, 30)).length, 4);
      expect(obClosedOnly(x, '1d', 'XAUUSD', DateTime.utc(2026, 3, 3)).length, 5);
      final w = dly(DateTime.utc(2026, 3, 2), '1wk', 5);
      expect(obClosedOnly(w, '1wk', 'XAUUSD', DateTime.utc(2026, 3, 6, 9, 30)).length, 4);
      expect(obClosedOnly(w, '1wk', 'XAGUSD', DateTime.utc(2026, 3, 9)).length, 5);
      final h = [for (var i = 0; i < 5; i++) Candle(DateTime.utc(2026, 3, 2, 8).add(Duration(hours: i)), 1, 2, 0, 1, 0)];
      expect(obClosedOnly(h, '1h', 'XAUUSD', DateTime.utc(2026, 3, 2, 12, 30)).length, 4);
      expect(obClosedOnly(h, '1h', 'XAUUSD', DateTime.utc(2026, 3, 2, 13)).length, 5);
    });

    test('forex mengikuti durasi candle; candle historis yang selesai tidak dibuang (BTCUSD/XAUUSD/EURUSD)', () {
      final h = [for (var i = 0; i < 5; i++) Candle(DateTime.utc(2026, 3, 2, 8).add(Duration(hours: i)), 1, 2, 0, 1, 0)];
      expect(obClosedOnly(h, '1h', 'EURUSD', DateTime.utc(2026, 3, 2, 12, 59)).length, 4);
      expect(obClosedOnly(h, '1h', 'EURUSD', DateTime.utc(2026, 3, 2, 13)).length, 5);
      final old = dly(DateTime.utc(2026, 2, 2), '1d', 5);
      for (final c in ['BTCUSD', 'XAUUSD', 'EURUSD']) {
        expect(obClosedOnly(old, '1d', c, DateTime.utc(2026, 3, 2, 7)).length, 5, reason: c);
      }
      final oldW = dly(DateTime.utc(2026, 2, 2), '1wk', 5);
      expect(obClosedOnly(oldW, '1wk', 'BTCUSD', DateTime.utc(2026, 3, 2, 7)).length, 5);
    });

    test('ObAlert: analisis hanya menerima candle IDX yang sudah selesai', () async {
      final dd = [for (var i = 0; i < 120; i++) Candle(mon.subtract(Duration(days: 119 - i)), 100, 101, 99, 100, 0)];
      final seen = <int>[];
      ObAlert.analyze = (c, i, x) {
        seen.add(x.length);
        return null;
      };
      now = DateTime.utc(2026, 3, 2, 7).millisecondsSinceEpoch; // 14:00 WIB: candle hari ini masih berjalan
      await ObAlert.check('BBCA.JK', '1d', dd);
      now = DateTime.utc(2026, 3, 2, 9, 30).millisecondsSinceEpoch; // 16:30 WIB: sudah selesai
      await ObAlert.check('BBCA.JK', '1d', dd);
      expect(seen, [119, 120]);
      expect(sent, isEmpty);
    });
  });

  group('cache SMC maksimal 16 entri', () {
    List<Candle> walkC(int seed) {
      var p = 100.0;
      final out = <Candle>[];
      var x = seed * 7919 + 13;
      double rnd() {
        x = (x * 1103515245 + 12345) & 0x7fffffff;
        return x / 0x7fffffff;
      }
      for (var i = 0; i < 150; i++) {
        final o = p, c = o + (rnd() - 0.5) * 1.2;
        out.add(Candle(_t0.add(Duration(minutes: 15 * i)), o, (o > c ? o : c) + rnd() * 0.4, (o < c ? o : c) - rnd() * 0.4, c, 0));
        p = c;
      }
      return out;
    }

    String sig(Smc? s) => s == null
        ? 'null'
        : '${s.trend}|${s.price}|${s.atr}|${[for (final z in s.obs) '${z.from}/${z.brk}/${z.lo}/${z.hi}/${z.bull}/${z.status.name}'].join(',')}|${[for (final b in s.allBreaks) '${b.from}/${b.to}/${b.choch}'].join(',')}';

    test('ukuran tidak melebihi 16, entri terlama dihapus, hasil analisis tidak berubah', () {
      final series = [for (var i = 0; i < 20; i++) walkC(i)];
      final before = [for (var i = 0; i < 20; i++) sig(analyzeSmc(series[i], idx: true))]; // acuan tanpa cache
      for (var i = 0; i < 20; i++) {
        final r = defAnalyze('K$i', '15m', series[i]);
        expect(sig(r), before[i]);
        expect(ObAlert.smcCacheSize, lessThanOrEqualTo(ObConfig.cacheMaxEntries));
      }
      expect(ObAlert.smcCacheSize, ObConfig.cacheMaxEntries);
      // yang terbaru masih di cache (objek sama), yang terlama sudah terhapus dan dihitung ulang dengan hasil sama
      expect(identical(defAnalyze('K19', '15m', series[19]), defAnalyze('K19', '15m', series[19])), isTrue);
      expect(sig(defAnalyze('K0', '15m', series[0])), before[0]);
      expect(ObAlert.smcCacheSize, lessThanOrEqualTo(ObConfig.cacheMaxEntries));
    });

    test('OHLC berubah pada panjang dan waktu candle terakhir yang sama: hasil lama tidak dipakai', () {
      final base = walkC(5);
      final r1 = defAnalyze('Q', '15m', base);
      // ubah satu candle di tengah: high/low/close berbeda, jumlah dan waktu candle (termasuk yang terakhir) sama
      final alt = [...base];
      final c = alt[70];
      alt[70] = Candle(c.t, c.o, c.h + 5, c.l - 5, c.c + 3, c.v);
      expect(alt.length, base.length);
      expect(alt.last.t, base.last.t);
      final r2 = defAnalyze('Q', '15m', alt);
      expect(sig(r2), sig(analyzeSmc(alt, idx: true)));
      expect(sig(r1), sig(analyzeSmc(base, idx: true)));
      // perubahan pada candle terakhir (close revisi) juga tidak boleh memakai cache lama
      final alt2 = [...base];
      final l = alt2.last;
      alt2[alt2.length - 1] = Candle(l.t, l.o, l.h + 2, l.l, l.c + 1.5, l.v);
      expect(sig(defAnalyze('Q', '15m', alt2)), sig(analyzeSmc(alt2, idx: true)));
    });

    test('obFingerprint: berubah bila satu nilai OHLC/waktu berubah, sama bila data sama', () {
      final a = walkC(2), b = walkC(2);
      expect(obFingerprint(a), obFingerprint(b));
      for (final k in [0, 1, 2, 3]) {
        final x = [...a];
        final c = x[50];
        x[50] = Candle(c.t, c.o + (k == 0 ? 0.01 : 0), c.h + (k == 1 ? 0.01 : 0), c.l - (k == 2 ? 0.01 : 0), c.c + (k == 3 ? 0.01 : 0), c.v);
        expect(obFingerprint(x), isNot(obFingerprint(a)), reason: 'k=$k');
      }
      final t = [...a];
      t[50] = Candle(a[50].t.add(const Duration(minutes: 1)), a[50].o, a[50].h, a[50].l, a[50].c, a[50].v);
      expect(obFingerprint(t), isNot(obFingerprint(a)));
      expect(obFingerprint(a.sublist(1)), isNot(obFingerprint(a)));
    });

    test('data berubah (candle baru) tidak memakai hasil lama', () {
      final s1 = walkC(1);
      final a = defAnalyze('Z', '15m', s1.sublist(0, 140));
      final b = defAnalyze('Z', '15m', s1);
      expect(sig(b), sig(analyzeSmc(s1, idx: true)));
      expect(sig(a), sig(analyzeSmc(s1.sublist(0, 140), idx: true)));
    });
  });

  group('ObPanel memperbarui perhitungan saat isi candle berubah', () {
    ObPanel mk(List<Candle> dd, {String code = _code, String iv = _iv}) =>
        ObPanel(code: code, iv: iv, smc: smcOf(zone(), mainBreak()), d: dd);

    test('jumlah dan waktu candle sama, OHLC berbeda -> hitung ulang; data identik -> tidak', () {
      final a = fixture(), b = fixture();
      expect(ObPanel.needsReload(mk(a), mk(b)), isFalse);
      final c = [...b];
      final x = c[80];
      c[80] = Candle(x.t, x.o, x.h + 1, x.l, x.c + 0.5, x.v);
      expect(c.length, a.length);
      expect(c.last.t, a.last.t);
      expect(ObPanel.needsReload(mk(a), mk(c)), isTrue);
      final e = [...b];
      final l = e.last;
      e[e.length - 1] = Candle(l.t, l.o, l.h, l.l, l.c + 0.25, l.v);
      expect(ObPanel.needsReload(mk(a), mk(e)), isTrue);
    });

    test('kode atau TF berubah, atau candle bertambah -> hitung ulang', () {
      final a = fixture();
      expect(ObPanel.needsReload(mk(a), mk(a, code: 'BTCUSD')), isTrue);
      expect(ObPanel.needsReload(mk(a), mk(a, iv: '1h')), isTrue);
      expect(ObPanel.needsReload(mk(a), mk(a.sublist(0, 119))), isTrue);
    });
  });

  group('cache dan pemotongan TF entry', () {
    Future<void> seedB() async {
      final id = obId(_code, _iv, d, z)!;
      SharedPreferences.setMockInitialValues({
        ObAlert.stateKey: jsonEncode({id: {'s': 'B', 't': now, 'hi': true}})
      });
    }

    test('beberapa pemindaian dalam 30 detik hanya mengambil data TF entry sekali; sesudahnya mengambil lagi', () async {
      await seedB();
      var n = 0;
      final e = entryConfirmed();
      ObAlert.entryFetch = (c, i) async {
        n++;
        return e;
      };
      for (var i = 0; i < 4; i++) {
        await ObAlert.check(_code, _iv, d); // entryBr kosong: tidak terkonfirmasi, status tetap B
      }
      expect(n, 1);
      now += 31 * 1000;
      await ObAlert.check(_code, _iv, d);
      expect(n, 2);
      expect(sent, isEmpty);
    });

    test('kegagalan ambil data tidak disimpan di cache', () async {
      await seedB();
      var n = 0;
      ObAlert.entryFetch = (c, i) async {
        n++;
        return null;
      };
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(n, 2);
    });

    test('data lebih dari 300 candle dipotong; analisis dan evaluasi memakai daftar yang sama dan hasil tetap terkonfirmasi', () async {
      await seedB();
      final seq = entryConfirmed();
      final t0 = seq.first.t;
      final junk = [
        for (var k = 392; k >= 1; k--) Candle(t0.subtract(Duration(minutes: 5 * k)), 2700, 2701, 2699, 2700, 0) // jauh dari zona
      ];
      final big = [...junk, ...seq];
      expect(big.length, 400);
      final lens = <int>[];
      ObAlert.entryFetch = (c, i) async => big;
      ObAlert.entryBreaks = (c, e) {
        lens.add(e.length);
        // indeks dihitung dari daftar yang DITERIMA: candle break = kedua dari belakang, sentuhan di dalamnya
        return [SmcBreak(e.length - 4, e.length - 2, 2665.1, true, true, prevTrend: -1, closeP: 2667.4)
          ..dirOk = true
          ..dispBodyAtr = true
          ..dispRatio = true];
      };
      await ObAlert.check(_code, _iv, d);
      expect(lens, [ObConfig.entryMaxCandles]);
      expect(sent.length, 1);
      expect(sent.first.title.contains('CONFIRMED'), isTrue);
    });

    test('hasil sama dengan dan tanpa awalan candle yang terpotong (tanpa look-ahead)', () async {
      final seq = entryConfirmed();
      final t0 = seq.first.t;
      final junk = [for (var k = 392; k >= 1; k--) Candle(t0.subtract(Duration(minutes: 5 * k)), 2700, 2701, 2699, 2700, 0)];
      Future<int> run(List<Candle> entryList) async {
        sent.clear();
        ObAlert.clearCaches();
        await seedB();
        ObAlert.entryFetch = (c, i) async => entryList;
        ObAlert.entryBreaks = (c, e) => [
              SmcBreak(e.length - 4, e.length - 2, 2665.1, true, true, prevTrend: -1, closeP: 2667.4)
                ..dirOk = true
                ..dispBodyAtr = true
                ..dispRatio = true
            ];
        await ObAlert.check(_code, _iv, d);
        return sent.length;
      }
      expect(await run(seq), await run([...junk, ...seq]));
      // tanpa candle tindak lanjut (belum close): tidak terkonfirmasi, dengan maupun tanpa awalan
      final cut = seq.sublist(0, seq.length - 1);
      ObAlert.entryBreaks = (c, e) => [
            SmcBreak(e.length - 3, e.length - 1, 2665.1, true, true, prevTrend: -1, closeP: 2667.4)
              ..dirOk = true
              ..dispBodyAtr = true
              ..dispRatio = true
          ];
      sent.clear();
      ObAlert.clearCaches();
      await seedB();
      ObAlert.entryFetch = (c, i) async => [...junk, ...cut];
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('OB yang sudah disentuh sebelum jendela dimulai tidak dievaluasi (tidak ada konfirmasi palsu)', () async {
      await seedB();
      z.status = ZStatus.touched;
      z.firstTouchIdx = 50; // sentuhan pertama jauh sebelum jendela entry
      ObAlert.entryFetch = (c, i) async => entryConfirmed();
      ObAlert.entryBreaks = (c, e) => [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('OB yang sudah disentuh tetapi sentuhan pertamanya di dalam jendela tetap dievaluasi', () async {
      await seedB();
      z.status = ZStatus.touched;
      z.firstTouchIdx = 119; // akhir candle ini = awal jendela entry
      ObAlert.entryFetch = (c, i) async => entryConfirmed();
      ObAlert.entryBreaks = (c, e) => [entryBreak()];
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
      expect(sent.first.title.contains('CONFIRMED'), isTrue);
    });
  });

  group('notifikasi A dan B tidak pernah menjadi sinyal BUY/SELL', () {
    test('teks A, B, C tidak memuat BUY/SELL; A dan B bukan jalur sinyal lama', () async {
      await ObAlert.check(_code, _iv, d); // A
      await ObAlert.check(_code, _iv, d); // B
      entry = entryConfirmed();
      entryBr = [entryBreak()];
      await ObAlert.check(_code, _iv, d); // C
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 3);
      final re = RegExp(r'\b(buy|sell|beli|jual)\b', caseSensitive: false);
      for (final s in sent) {
        expect(re.hasMatch(s.title), isFalse, reason: s.title);
        expect(re.hasMatch(s.body), isFalse, reason: s.body);
        final t = s.title.toUpperCase();
        // kata kunci yang dipakai NotifLog.kind untuk jalur sinyal/zona lama
        for (final k in ['SETUP BARU', 'SIAP', 'ZONA', 'BUTTERFLY', 'BOLLINGER']) {
          expect(t.contains(k), isFalse, reason: '${s.title} memuat $k');
        }
      }
      expect(sent[0].body.contains('bukan sinyal'), isTrue);
      expect(sent[0].body.toLowerCase().contains('probabilitas'), isTrue); // skor dijelaskan bukan probabilitas
    });
  });

  group('ObAlert.check tidak pernah melempar exception ke AutoScan', () {
    test('data kosong / terlalu pendek', () async {
      await ObAlert.check(_code, _iv, <Candle>[]);
      await ObAlert.check(_code, _iv, d.sublist(0, 10));
      expect(sent, isEmpty);
    });

    test('data tidak valid (NaN) dengan analisis nyata', () async {
      ObAlert.analyze = defAnalyze;
      final bad = <Candle>[for (var i = 0; i < 150; i++) cd(i, double.nan, double.nan, double.nan, double.nan)];
      await ObAlert.check(_code, _iv, bad);
    });

    test('analisis melempar error', () async {
      ObAlert.analyze = (c, i, dd) => throw StateError('rusak');
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('analisis mengembalikan null', () async {
      ObAlert.analyze = (c, i, dd) => null;
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('jaringan gagal: TF besar dan TF entry melempar error', () async {
      ObAlert.htfRel = (c, i, b) async => throw Exception('jaringan mati');
      ObAlert.entryFetch = (c, i) async => throw Exception('jaringan mati');
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      // TF besar gagal = belum terkonfirmasi (bukan gagal total): A tetap boleh; C tidak mungkin
      expect(sent.any((s) => s.title.contains('CONFIRMED')), isFalse);
    });

    test('timeout: pekerjaan macet dihentikan, tidak ada exception, tidak ada kiriman terlambat', () async {
      final never = Completer<ObHtf>();
      ObAlert.htfRel = (c, i, b) => never.future;
      ObConfig.timeoutMs = 100;
      final sw = Stopwatch()..start();
      await ObAlert.check(_code, _iv, d);
      expect(sw.elapsedMilliseconds, lessThan(3000));
      never.complete(ObHtf.with_); // selesai terlambat
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, isEmpty);
      // pemeriksaan berikutnya tidak terblokir
      ObAlert.htfRel = (c, i, b) async => ObHtf.with_;
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
    });

    test('plugin notifikasi gagal: tidak ada exception dan dicoba lagi pada pemindaian berikutnya', () async {
      ObAlert.sender = (id, t, b, h) async => throw StateError('plugin gagal');
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
      ObAlert.sender = (id, t, b, h) async => sent.add(Sent(id, t, b, h));
      await ObAlert.check(_code, _iv, d); // klaim dibatalkan saat gagal, jadi A terkirim
      expect(sent.length, 1);
      expect(sent.first.title.contains('OB KUAT'), isTrue);
    });

    test('plugin melempar error sinkron', () async {
      ObAlert.sender = (id, t, b, h) => throw StateError('sinkron');
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty);
    });

    test('penyimpanan dedup gagal: tidak ada exception dan tidak mengirim tanpa dedup', () async {
      ObAlert.prefs = () async => throw StateError('penyimpanan gagal');
      await ObAlert.check(_code, _iv, d);
      await ObAlert.check(_code, _iv, d);
      expect(sent, isEmpty); // tanpa dedup, notifikasi akan berulang tiap pemindaian
      expect(await ObAlert.stages(), isEmpty);
    });

    test('isi penyimpanan rusak: diabaikan', () async {
      SharedPreferences.setMockInitialValues({ObAlert.stateKey: '{bukan json'});
      await ObAlert.check(_code, _iv, d);
      expect(sent.length, 1);
    });
  });
}
