// H3.3.11 fixture sintetis integritas tick: pagination berbasis waktu dengan overlap, epoch sama, batas 2000, bukti cakupan, status teknis eksplisit.
// TANPA jaringan. Server palsu meniru semantik teramati (audit H3.3.11): start/end inklusif, count = tick terakhir dalam jendela, batas server,
// start > end = galat, jendela kosong mengembalikan tick sebelum start.
import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'research/gaps.dart';
import 'research/tick_fetch.dart';

class FakeTicks {
  final List<Tick> truth; // menaik; urutan dalam epoch sama dipertahankan
  final int cap;
  final int? fixedEnd; // server mengabaikan end (tidak dapat dipaginasi)
  final int dropHead, dropTail; // pemotongan diam-diam pada hasil (meniru respons tidak lengkap)
  final List<Tick> Function(List<Tick>, int callNo)? permute; // callNo mulai dari 1
  final List<int> dropMid; // indeks hasil yang dihilangkan diam-diam (tick pertama dan terakhir tetap ada)
  final int? throwAt;
  final Object? throwWith;
  final bool nullAt2;
  final List<List<int>> log = [];
  FakeTicks(this.truth, {this.cap = defaultTickLimit, this.fixedEnd, this.dropHead = 0, this.dropTail = 0, this.dropMid = const [], this.permute, this.throwAt, this.throwWith, this.nullAt2 = false});

  Future<TickPage?> call(int s, int e, int n) async {
    log.add([s, e, n]);
    if (s > e) throw Exception('InvalidStartEnd: Start time $s must be before end time $e');
    if (throwAt == log.length) throw throwWith!;
    if (nullAt2 && log.length == 2) return null;
    final ee = fixedEnd ?? e;
    final lim = n < cap ? n : cap;
    final win = [for (final k in truth) if (k.t >= s && k.t <= ee) k];
    var res = win.isEmpty ? [for (final k in truth) if (k.t < s) k] : win;
    if (res.length > lim) res = res.sublist(res.length - lim);
    if (dropHead > 0 && res.length > dropHead) res = res.sublist(dropHead);
    if (dropTail > 0 && res.length > dropTail) res = res.sublist(0, res.length - dropTail);
    if (dropMid.isNotEmpty && res.length > dropMid.last + 1) res = [for (var i = 0; i < res.length; i++) if (!dropMid.contains(i)) res[i]];
    if (permute != null) res = permute!(res, log.length);
    return TickPage([for (final k in res) k.t], [for (final k in res) k.p]);
  }
}

List<Tick> seq(int start, int count, {int per = 1}) {
  final out = <Tick>[];
  for (var i = 0; i < count; i++) {
    for (var j = 0; j < per; j++) {
      out.add(Tick(start + i, 1000.0 + (start + i) % 97 + j * 0.25));
    }
  }
  return out;
}

const s0 = 1800000000;
List<Tick> canon(List<Tick> x) => [...x]..sort((a, b) => a.t != b.t ? a.t.compareTo(b.t) : a.p.compareTo(b.p));
List<Tick> flipWithinEpoch(List<Tick> x) {
  final out = <Tick>[];
  var i = 0;
  while (i < x.length) {
    var j = i;
    while (j < x.length && x[j].t == x[i].t) {
      j++;
    }
    out.addAll(x.sublist(i, j).reversed);
    i = j;
  }
  return out;
}

bool same(List<Tick> a, List<Tick> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  group('Q1 pagination dan batas 2000', () {
    test('1. respons tepat 2000 tick tidak dianggap lengkap tanpa halaman lanjutan', () async {
      final truth = seq(s0, 2000);
      final srv = FakeTicks(truth);
      final r = await fetchTicksComplete(srv.call, start: s0, end: s0 + 1999);
      expect(r.status, tickOk);
      expect(same(r.ticks, truth), isTrue);
      expect(r.pages, 2); // halaman 1 penuh (2000), halaman 2 mengonfirmasi kelompok tepi dan akhir
    });
    test('2. lebih dari 2000 (4500): seluruh tick ada tanpa duplikasi', () async {
      final truth = seq(s0, 4500);
      final r = await fetchTicksComplete(FakeTicks(truth).call, start: s0, end: s0 + 4499);
      expect(r.status, tickOk);
      expect(same(r.ticks, truth), isTrue);
      expect(r.pages, 3);
      expect(r.ticks.toSet().length, 4500);
    });
    test('3. respons terpotong yang tidak dapat dipaginasi (server mengabaikan end) = TICK_INCOMPLETE', () async {
      final r = await fetchTicksComplete(FakeTicks(seq(s0, 5000), fixedEnd: s0 + 2999).call, start: s0, end: s0 + 2999);
      expect(r.status, tickIncomplete);
      expect(RegExp('tanpa kemajuan|bercampur').hasMatch(r.detail ?? ''), isTrue); // tick di luar [start,e] terdeteksi, atau halaman tidak maju
      expect(r.ticks, isEmpty);
    });
    test('4. overlap identik tidak menduplikasi dan tidak menghilangkan tick (batas kecil dapat dikonfigurasi)', () async {
      for (final lim in [2, 3, 7, 10, 24, 25, 26, 100]) {
        final truth = seq(s0, 25);
        final r = await fetchTicksComplete(FakeTicks(truth, cap: lim).call, start: s0, end: s0 + 24, limit: lim);
        expect(r.status, tickOk, reason: 'limit=$lim');
        expect(same(r.ticks, truth), isTrue, reason: 'limit=$lim');
      }
    });
    test('5. overlap tidak konsisten (tick pada epoch overlap hilang/berubah) = TICK_INCOMPLETE', () async {
      var call = 0;
      Future<TickPage?> src(int s, int e, int n) async {
        call++;
        if (call == 1) return const TickPage([6, 6, 7], [10.0, 10.5, 11.0]);
        return const TickPage([5, 6, 6], [9.0, 10.0, 10.9]); // 10.5 hilang, 10.9 baru
      }

      final r = await fetchTicksComplete(src, start: 5, end: 7, limit: 3);
      expect(r.status, tickIncomplete);
      expect(r.detail, contains('overlap'));
    });
    test('6. komplemen tidak kosong (respons kurang dari batas tetapi terpotong) = TICK_INCOMPLETE', () async {
      final a = await fetchTicksComplete(FakeTicks(seq(s0, 100), dropHead: 5).call, start: s0, end: s0 + 99);
      expect(a.status, tickIncomplete);
      expect(a.detail, contains('komplemen awal'));
      final b = await fetchTicksComplete(FakeTicks(seq(s0, 100), dropTail: 3).call, start: s0, end: s0 + 99);
      expect(b.status, tickIncomplete);
      expect(b.detail, contains('komplemen akhir'));
    });
    test('7. jendela kosong yang valid = TICK_EMPTY (bukan galat); server mengembalikan tick sebelum start', () async {
      final truth = seq(s0 - 5000, 3000); // seluruhnya sebelum jendela
      final srv = FakeTicks(truth);
      final r = await fetchTicksComplete(srv.call, start: s0, end: s0 + 899);
      expect(r.status, tickEmpty);
      expect(r.empty, isTrue);
      expect(r.failed, isFalse);
      expect(srv.log.length, 1);
      final r2 = await fetchTicksComplete(FakeTicks(const []).call, start: s0, end: s0 + 899);
      expect(r2.status, tickEmpty);
    });
    test('8. galat jaringan, timeout, batas API di tengah pagination dan pada komplemen = status berbeda dan gagal', () async {
      final cases = <String, Object>{
        tickTimeout: TimeoutException('lambat'),
        tickApiLimit: Exception('RateLimit: too many requests'),
        tickNetworkError: Exception('koneksi terputus'),
      };
      for (final e in cases.entries) {
        final mid = await fetchTicksComplete(FakeTicks(seq(s0, 4500), throwAt: 2, throwWith: e.value).call, start: s0, end: s0 + 4499);
        expect(mid.status, e.key);
        expect(mid.failed, isTrue);
        expect(mid.ticks, isEmpty);
        final comp = await fetchTicksComplete(FakeTicks(seq(s0 + 10, 50), throwAt: 2, throwWith: e.value).call, start: s0, end: s0 + 99);
        expect(comp.status, e.key);
      }
    });
    test('9. determinisme: masukan sama menghasilkan hasil, halaman, dan jumlah permintaan yang sama', () async {
      final truth = seq(s0, 4500, per: 2);
      final a = await fetchTicksComplete(FakeTicks(truth).call, start: s0, end: s0 + 4499);
      final b = await fetchTicksComplete(FakeTicks(truth).call, start: s0, end: s0 + 4499);
      expect(a.status, tickOk);
      expect(same(a.ticks, b.ticks), isTrue);
      expect(same(a.ticks, truth), isTrue);
      expect([a.pages, a.requests], [b.pages, b.requests]);
    });
  });

  group('Q2 epoch yang sama dan urutan', () {
    test('10. beberapa tick dengan epoch sama dan harga berbeda: seluruhnya dipertahankan (termasuk tick identik)', () async {
      final truth = [const Tick(s0, 1.0), const Tick(s0 + 1, 2.0), const Tick(s0 + 1, 3.0), const Tick(s0 + 1, 2.0), const Tick(s0 + 1, 2.0), const Tick(s0 + 2, 4.0)];
      final r = await fetchTicksComplete(FakeTicks(truth).call, start: s0, end: s0 + 2);
      expect(r.status, tickOk);
      expect(same(r.ticks, canon(truth)), isTrue); // urutan dalam epoch kanonik (epoch, harga); isi multiset identik
      expect(r.ticks.length, 6);
      expect(r.ticks.where((k) => k == const Tick(s0 + 1, 2.0)).length, 3); // tick identik pada epoch sama tidak di-dedup
      expect(r.multiTickEpochs, 1);
    });
    test('11. halaman berakhir di epoch dengan beberapa tick: tidak ada tick hilang pada halaman berikutnya', () async {
      for (final lim in [4, 5, 6, 7, 9, 10]) {
        final truth = seq(s0, 30, per: 3); // 90 tick, 3 per epoch, harga berbeda
        final r = await fetchTicksComplete(FakeTicks(truth, cap: lim).call, start: s0, end: s0 + 29, limit: lim);
        expect(r.status, tickOk, reason: 'limit=$lim');
        expect(same(r.ticks, truth), isTrue, reason: 'limit=$lim');
        expect(r.pages, greaterThan(1));
      }
    });
    test('11b. satu epoch berisi >= limit tick tidak dapat dibuktikan lengkap = TICK_INCOMPLETE (tanpa kemajuan)', () async {
      final truth = [for (var j = 0; j < 12; j++) Tick(s0 + 5, 100.0 + j)];
      final r = await fetchTicksComplete(FakeTicks(truth, cap: 10).call, start: s0, end: s0 + 10, limit: 10);
      expect(r.status, tickIncomplete);
    });
    test('12. respons tepat 2000 dan seluruh interval hanya berisi 2000 tick: lengkap setelah pemeriksaan lanjutan', () async {
      final truth = seq(s0 + 100, 2000); // interval lebih lebar daripada isinya
      final r = await fetchTicksComplete(FakeTicks(truth).call, start: s0, end: s0 + 2999);
      expect(r.status, tickOk);
      expect(r.ticks.length, 2000);
      expect(r.requests, greaterThanOrEqualTo(3)); // halaman 1 + halaman kelompok tepi + komplemen
    });
    test('13. respons tepat 2000 tetapi masih ada tick lebih awal: halaman berikutnya mengambil sisanya', () async {
      final truth = seq(s0, 3000);
      final srv = FakeTicks(truth);
      final r = await fetchTicksComplete(srv.call, start: s0, end: s0 + 2999);
      expect(r.status, tickOk);
      expect(same(r.ticks, truth), isTrue);
      expect(srv.log.first[2], defaultTickLimit);
    });
    test('14. urutan respons berbeda dengan isi sama: hasil akhir deterministik dan ditandai tidak berurutan', () async {
      final truth = seq(s0, 40, per: 2);
      List<Tick> rev(List<Tick> x, int n) => x.reversed.toList();
      List<Tick> rot(List<Tick> x, int n) => x.length < 3 ? x : [...x.sublist(3), ...x.sublist(0, 3)];
      final a = await fetchTicksComplete(FakeTicks(truth, cap: 16, permute: rev).call, start: s0, end: s0 + 39, limit: 16);
      final b = await fetchTicksComplete(FakeTicks(truth, cap: 16, permute: rot).call, start: s0, end: s0 + 39, limit: 16);
      final base = await fetchTicksComplete(FakeTicks(truth, cap: 16).call, start: s0, end: s0 + 39, limit: 16);
      expect(a.status, tickOk);
      expect(b.status, tickOk);
      expect(same(a.ticks, b.ticks), isTrue);
      expect(a.orderedByApi, isFalse);
      expect(base.orderedByApi, isTrue);
      expect(a.ticks.length, 80);
      expect(a.ticks.toSet(), base.ticks.toSet()); // isi sama; urutan dalam epoch sama kanonik (epoch, harga)
    });
    test('15. respons yang tidak cukup untuk membuktikan cakupan harus gagal, bukan diterima secara optimistis', () async {
      // a) tanpa history.times/prices
      final a = await fetchTicksComplete(FakeTicks(seq(s0, 4500), nullAt2: true).call, start: s0, end: s0 + 4499);
      expect(a.status, tickIncomplete);
      // b) panjang times != prices
      final b = await fetchTicksComplete((s, e, n) async => const TickPage([s0, s0 + 1], [1.0]), start: s0, end: s0 + 1);
      expect(b.status, tickIncomplete);
      // c) respons penuh bercampur tick di luar jendela
      final c = await fetchTicksComplete((s, e, n) async => const TickPage([s0 - 3, s0 + 1, s0 + 2], [1.0, 2.0, 3.0]), start: s0, end: s0 + 5, limit: 3);
      expect(c.status, tickIncomplete);
      expect(c.detail, contains('bercampur'));
      // d) batas halaman
      final d = await fetchTicksComplete(FakeTicks(seq(s0, 100), cap: 2).call, start: s0, end: s0 + 99, limit: 2, maxPages: 5);
      expect(d.status, tickIncomplete);
      expect(d.detail, contains('batas halaman'));
      // e) halaman overlap kosong padahal halaman sebelumnya memuat tick
      var n = 0;
      final e = await fetchTicksComplete((s, en, c2) async => ++n == 1 ? const TickPage([s0 + 5, s0 + 6], [1.0, 2.0]) : const TickPage([], []), start: s0, end: s0 + 6, limit: 2);
      expect(e.status, tickIncomplete);
      // f) urutan/isi tidak cukup: start > end ditolak sebelum permintaan
      await expectLater(() => fetchTicksComplete(FakeTicks(const []).call, start: s0 + 1, end: s0), throwsArgumentError);
    });
  });

  group('Q4 kehilangan tick di tengah interval (keterbatasan API: tidak dapat dideteksi)', () {
    test('A. hilang beberapa tick di tengah, tick pertama dan terakhir ada: TIDAK terdeteksi; hasil tidak mengklaim kelengkapan bagian dalam', () async {
      final truth = seq(s0, 500);
      final r = await fetchTicksComplete(FakeTicks(truth, dropMid: [100, 101, 250]).call, start: s0, end: s0 + 499);
      expect(r.status, tickOk); // API tidak menyediakan cara membuktikan sebaliknya
      expect(r.ticks.length, 497);
      expect(r.interiorVerified, isFalse);
      expect(r.proof, contains('bagian dalam tidak dapat dibuktikan'));
      expect(r.ticks.first, truth.first);
      expect(r.ticks.last, truth.last);
    });
    test('B. hilang di tengah halaman pada pagination: juga tidak terdeteksi; kehilangan pada sambungan halaman TERDETEKSI', () async {
      // kehilangan di penyimpanan server (tick epoch s0+700 dan s0+701 tidak pernah dikembalikan, halaman tetap penuh)
      final stored = [for (final k in seq(s0, 4500)) if (k.t != s0 + 700 && k.t != s0 + 701) k];
      final r = await fetchTicksComplete(FakeTicks(stored).call, start: s0, end: s0 + 4499);
      expect(r.status, tickOk);
      expect(r.ticks.length, 4498);
      expect(r.interiorVerified, isFalse);
      // pemotongan diam-diam pada respons penuh membuat respons < batas: terdeteksi lewat komplemen awal
      final shortened = await fetchTicksComplete(FakeTicks(seq(s0, 4500), dropMid: [700, 701]).call, start: s0, end: s0 + 4499);
      expect(shortened.status, tickIncomplete);
      // sambungan halaman: tick lama pada epoch overlap hilang di halaman berikutnya = terdeteksi (lihat juga test 5)
      var call = 0;
      Future<TickPage?> seam(int s, int e, int n) async {
        call++;
        if (call == 1) return const TickPage([6, 7, 8], [1.0, 2.0, 3.0]);
        return const TickPage([4, 5, 6], [0.5, 0.7, 1.5]); // epoch 6 berubah harga: tick lama 1.0 tidak ada
      }

      final d = await fetchTicksComplete(seam, start: 4, end: 8, limit: 3);
      expect(d.status, tickIncomplete);
    });
    test('C. kehilangan di tengah tidak mengubah klasifikasi boundary (hanya epoch pertama/terakhir yang dipakai)', () async {
      final b = s0 - s0 % 900;
      Future<BoundaryVerification> run(List<int> drop) => verifyBoundaries([MapEntry(b, 'before')], (bk) async {
            final r = await fetchTicksComplete(FakeTicks(seq(bk, 900), dropMid: drop).call, start: bk, end: bk + 899);
            return r.ok ? [for (final k in r.ticks) k.t] : throw TickFetchFailure(r.status, r.detail ?? '');
          }, proven: true);
      final full = await run(const []);
      final lossy = await run(const [300, 301, 302]);
      expect(full.findings.single.status, lossy.findings.single.status);
      expect(full.findings.single.offsetSec, lossy.findings.single.offsetSec);
    });
  });

  group('Q5 urutan tick pada epoch yang sama antarrespons', () {
    test('urutan harga dalam epoch berubah antarrespons: hasil gabungan identik, ketidakstabilan dilaporkan, orderedByApi menurut epoch', () async {
      final truth = seq(s0, 40, per: 3);
      List<Tick> odd(List<Tick> x, int n) => n.isOdd ? flipWithinEpoch(x) : x;
      List<Tick> even(List<Tick> x, int n) => n.isEven ? flipWithinEpoch(x) : x;
      final a = await fetchTicksComplete(FakeTicks(truth, cap: 12, permute: odd).call, start: s0, end: s0 + 39, limit: 12);
      final b = await fetchTicksComplete(FakeTicks(truth, cap: 12, permute: even).call, start: s0, end: s0 + 39, limit: 12);
      final base = await fetchTicksComplete(FakeTicks(truth, cap: 12).call, start: s0, end: s0 + 39, limit: 12);
      expect(a.status, tickOk);
      expect(b.status, tickOk);
      expect(same(a.ticks, b.ticks), isTrue);
      expect(same(a.ticks, canon(truth)), isTrue);
      expect(same(a.ticks, base.ticks), isTrue);
      expect(a.orderedByApi, isTrue); // epoch tetap menaik; hanya urutan dalam epoch yang dibalik (itu tidak diperiksa oleh orderedByApi)
      expect(a.intraEpochOrderChecked, greaterThan(0));
      expect(a.intraEpochOrderStable, isFalse);
      expect(base.intraEpochOrderChecked, greaterThan(0));
      expect(base.intraEpochOrderStable, isTrue);
      expect(a.multiTickEpochs, 40);
    });
    test('respons tidak menaik menurut epoch: orderedByApi=false dan hasil tetap sama dengan respons berurutan', () async {
      final truth = seq(s0, 40, per: 3);
      final a = await fetchTicksComplete(FakeTicks(truth, cap: 12, permute: (x, n) => x.reversed.toList()).call, start: s0, end: s0 + 39, limit: 12);
      final base = await fetchTicksComplete(FakeTicks(truth, cap: 12).call, start: s0, end: s0 + 39, limit: 12);
      expect(a.orderedByApi, isFalse);
      expect(base.orderedByApi, isTrue);
      expect(same(a.ticks, base.ticks), isTrue);
    });
  });

  group('Q3 integrasi dengan validasi boundary', () {
    test('sumber lengkap diteruskan; TICK_INCOMPLETE/galat teknis menggagalkan validasi dan tidak menjadi parsial', () async {
      final b = s0 - s0 % 900;
      final ok = await verifyBoundaries([MapEntry(b, 'before')], (bk) async {
        final r = await fetchTicksComplete(FakeTicks(seq(bk, 900)).call, start: bk, end: bk + 899);
        return r.ok ? [for (final k in r.ticks) k.t] : (r.empty ? <int>[] : throw TickFetchFailure(r.status, r.detail ?? ''));
      }, proven: true);
      expect(ok.ok, isTrue);
      expect(ok.findings.single.status, acceptedBoundary);
      final bad = await verifyBoundaries([MapEntry(b, 'before')], (bk) async {
        final r = await fetchTicksComplete(FakeTicks(seq(bk, 900), dropTail: 3).call, start: bk, end: bk + 899);
        return r.ok ? [for (final k in r.ticks) k.t] : (r.empty ? <int>[] : throw TickFetchFailure(r.status, r.detail ?? ''));
      }, proven: true);
      expect(bad.ok, isFalse);
      expect(bad.findings.single.status, probeFailedBoundary);
      expect(bad.findings.single.probe, tickIncomplete);
      expect(partialEpochs(bad.findings), isEmpty);
      final empty = await verifyBoundaries([MapEntry(b, 'before')], (bk) async => <int>[], proven: true);
      expect(empty.findings.single.status, unverifiedBoundary);
      expect(empty.ok, isFalse);
    });
    test('jalur lama tanpa pembuktian: tepat 2000 tick = TICK_INCOMPLETE; 1999 lolos; terbukti lengkap tidak dibatasi', () async {
      final b = s0 - s0 % 900;
      Future<BoundaryVerification> run(int n, {bool proven = false}) => verifyBoundaries([MapEntry(b, 'before')], (bk) async => [for (var i = 0; i < n; i++) bk + (i % 900)], proven: proven);
      expect((await run(2000)).findings.single.probe, tickIncomplete);
      expect((await run(1999)).findings.single.probe, tickOk);
      expect((await run(2500, proven: true)).findings.single.probe, tickOk);
    });
    test('series_prep memakai fetchTicksComplete; tidak ada count 5000 untuk tick batas; toleransi 60 dan approvedGapRanges tidak berubah', () {
      final s = File('tools/research/series_prep.dart').readAsStringSync();
      expect(s, contains('fetchTicksComplete'));
      expect(s, contains('proven: true'));
      expect(s.contains('catch (_) {}'), isFalse);
      expect(s.contains("'start': bucket, 'end': bucket + step - 1"), isFalse);
      expect(boundaryToleranceSec, 60);
      final t = File('tools/research/tick_fetch.dart').readAsStringSync();
      expect(t.contains('catch (_) {}'), isFalse);
      expect(RegExp(r'^\s*import ', multiLine: true).allMatches(t).length, 1); // hanya gaps.dart
      expect(File('tools/research/pagination.dart').readAsStringSync(), contains('const List<List<int>> approvedGapRanges = <List<int>>[];'));
    });
  });
}
