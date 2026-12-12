// H3.3.7 fixture sintetis: validasi boundary (status teknis), cakupan/terminasi pagination, laporan eligibility khusus freeze,
// artifact/resume/reproducibility, dan konsistensi prefiks. TANPA jaringan, TANPA data Deriv baru (rencana probe memakai dataset beku, hanya epoch).
import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/coverage.dart';
import 'research/eligibility_report.dart';
import 'research/gaps.dart';
import 'research/h3_count_report.dart';
import 'research/h3_events.dart';
import 'research/pagination.dart';
import 'research/probe_plan.dart';
import 'research/series_io.dart';
import 'h3_eligibility_test.dart' show master, findPick;
import 'h3_pagination_test.dart' show FakeServer, truthSeries, ep, key, rc;

const _s = 1800000000;

void main() {
  group('P1 validasi boundary: status teknis berbeda dan tidak ada galat yang ditelan', () {
    Future<BoundaryVerification> run(Future<List<int>?> Function(int) src, {int n = 1}) =>
        verifyBoundaries([for (var i = 0; i < n; i++) MapEntry(_s + i * 900, i.isEven ? 'before' : 'after')], src);

    test('diterima dalam toleransi: dapat digunakan, validasi lolos', () async {
      final v = await verifyBoundaries([MapEntry(_s, 'after')], (b) async => [b + 60, b + 300]);
      expect(v.findings.single.status, acceptedBoundary);
      expect(v.ok, isTrue);
      expect(partialEpochs(v.findings), isEmpty);
    });
    test('parsial (61 s): memblokir eligibility, validasi tidak gagal', () async {
      final v = await verifyBoundaries([MapEntry(_s, 'after')], (b) async => [b + 61, b + 300]);
      expect(v.findings.single.status, partialBoundary);
      expect(v.ok, isTrue);
      expect(partialEpochs(v.findings), {_s});
    });
    test('bukti kosong: BOUNDARY_UNVERIFIED menggagalkan validasi (bukan galat jaringan)', () async {
      final v = await run((b) async => <int>[]);
      expect(v.findings.single.status, unverifiedBoundary);
      expect(v.findings.single.probe, tickEmpty);
      expect(v.ok, isFalse);
      expect(v.failures.single, startsWith('candle_batas_tidak_terverifikasi'));
      expect(partialEpochs(v.findings), isEmpty);
    });
    test('tick di luar bucket saja = bukti kosong yang valid', () async {
      final v = await run((b) async => [b - 5, b + 900]);
      expect(v.findings.single.probe, tickEmpty);
      expect(v.ok, isFalse);
    });
    test('galat jaringan, timeout, batas API, respons tidak lengkap: status berbeda, validasi gagal dengan alasan teknis', () async {
      final cases = <String, Future<List<int>?> Function(int)>{
        tickNetworkError: (b) async => throw Exception('koneksi terputus'),
        tickTimeout: (b) async => throw TimeoutException('lambat', const Duration(seconds: 40)),
        tickApiLimit: (b) async => throw Exception('RateLimit: You have reached the rate limit'),
        tickIncomplete: (b) async => null,
      };
      final seen = <String>{};
      for (final e in cases.entries) {
        final v = await run(e.value);
        expect(v.findings.single.status, probeFailedBoundary, reason: e.key);
        expect(v.findings.single.probe, e.key);
        expect(v.ok, isFalse);
        expect(v.failures.single, contains('probe_tick_gagal'));
        expect(v.failures.single, contains(e.key));
        expect(v.findings.single.detail, isNotNull);
        seen.add(v.findings.single.probe!);
      }
      expect(seen.length, 4);
      expect(seen.contains(tickEmpty), isFalse);
    });
    test('respons mencapai batas 5000 tick = tidak lengkap, bukan sukses', () async {
      final v = await run((b) async => [for (var i = 0; i < 5000; i++) b + (i % 900)]);
      expect(v.findings.single.probe, tickIncomplete);
      expect(v.ok, isFalse);
    });
    test('semua target terlaporkan; satu kegagalan tidak menghentikan atau menghilangkan temuan lain', () async {
      var i = 0;
      final v = await run((b) async {
        i++;
        if (i == 2) throw Exception('putus');
        return [b + 10];
      }, n: 4);
      expect(v.findings.length, 4);
      expect(v.findings.where((f) => f.status == probeFailedBoundary).length, 1);
      expect(v.failures.length, 1);
    });
    test('toleransi tetap 60 detik; series_prep tidak menelan galat dan memakai verifyBoundaries', () {
      expect(boundaryToleranceSec, 60);
      final s = File('tools/research/series_prep.dart').readAsStringSync();
      expect(s.contains('catch (_) {}'), isFalse);
      expect(s.contains('verifyBoundaries'), isTrue);
      expect(s.contains('partialEpochs(findings)'), isTrue);
      expect(File('tools/research/gaps.dart').readAsStringSync().contains('catch (_) {}'), isFalse);
    });
  });

  group('P2 cakupan seri dan terminasi pagination', () {
    final t0 = (_s + 700 * 900) * 1000, e = (_s + 1600 * 900) * 1000;
    Candle c(int slot) => Candle(DateTime.fromMillisecondsSinceEpoch((_s + slot * 900) * 1000, isUtc: true), 1, 2, 0.5, 1.5, 1);
    List<Candle> span(int a, int b) => [for (var i = a; i <= b; i++) c(i)];
    CoverageReport cov(List<Candle> cs, String term, {int pages = 3}) => checkCoverage(cs, termination: term, t0Ms: t0, eMs: e, maxPages: 16, pagesFetched: pages);

    test('maxPages tercapai saat data masih dibutuhkan = NO-GO', () {
      final r = cov(span(300, 1650), 'batas_halaman', pages: 16);
      expect(r.ok, isFalse);
      expect(r.failures.join(), contains('maxPages_tercapai_data_masih_dibutuhkan'));
    });
    test('maxPages tercapai tetapi T0 + warm-up sudah tercakup = diterima dan dilaporkan', () {
      final r = cov(span(100, 1650), 'batas_halaman');
      expect(r.ok, isTrue);
      expect(r.reachedPageLimit, isTrue);
      expect(r.notes.join(), contains('maxPages_tercapai_tetapi_T0_warmup_tercakup'));
      expect(r.show(), contains('lebih_pendek_dari_riwayat_penuh=true'));
    });
    test('halaman kosong/pendek/berulang/tanpa kemajuan: ditafsirkan menurut bukti cakupan', () {
      for (final t in ['halaman_kosong', 'halaman_terlalu_pendek', 'halaman_berulang', 'tanpa_kemajuan']) {
        final bad = cov(span(300, 1650), t);
        expect(bad.ok, isFalse, reason: t);
        expect(bad.failures.join(), contains('riwayat_tidak_mencakup_T0_warmup'));
        final good = cov(span(50, 1650), t);
        expect(good.ok, isTrue, reason: t);
        expect(good.shorterThanFullHistory, isTrue);
        expect(good.notes.join(), contains(t)); // seri lebih pendek selalu dilaporkan
      }
    });
    test('terminasi tidak dikenal atau tidak pernah berjalan = NO-GO', () {
      expect(cov(span(50, 1650), 'tidak_ada').ok, isFalse);
      expect(cov(span(50, 1650), 'aneh').ok, isFalse);
    });
    test('batas tepat: paling awal = T0 - 600 candle diterima; satu candle lebih lambat gagal', () {
      expect(cov(span(100, 1650), 'halaman_kosong').ok, isTrue);
      expect(cov(span(101, 1650), 'halaman_kosong').ok, isFalse);
    });
    test('E: harus ada candle pada/setelah E; seri berakhir sebelum E = NO-GO', () {
      expect(cov(span(50, 1600), 'halaman_kosong').ok, isTrue);
      final r = cov(span(50, 1599), 'halaman_kosong');
      expect(r.ok, isFalse);
      expect(r.failures.join(), contains('seri_tidak_mencakup_E'));
      expect(cov(const [], 'halaman_kosong').ok, isFalse);
    });
    test('ujung ke ujung dengan server palsu: batas halaman kecil gagal, cukup halaman lolos', () async {
      final truth = truthSeries(1700);
      final small = await fetchValidated(FakeServer(truth).call, maxPages: 3);
      expect(small.report.termination, 'batas_halaman');
      final r1 = checkCoverage(small.candles, termination: small.report.termination, t0Ms: t0, eMs: e, maxPages: 3, pagesFetched: small.report.pages);
      expect(r1.ok, isFalse);
      final full = await fetchValidated(FakeServer(truth).call, maxPages: 16);
      final r2 = checkCoverage(full.candles, termination: full.report.termination, t0Ms: t0, eMs: e, maxPages: 16, pagesFetched: full.report.pages);
      expect(r2.ok, isTrue, reason: r2.show());
      expect(full.report.ok, isTrue);
    });
  });

  group('P3 laporan eligibility khusus freeze', () {
    final k = findPick()!;
    final partial = {k.a[k.brk].t.millisecondsSinceEpoch};
    List<InstrElig> build() {
      final inv = buildSample('XAUUSD', k.a, t0Ms: k.t0, partialMs: partial);
      final ref = buildSample('XAUUSD', k.a, t0Ms: k.t0);
      final fs = [
        BoundaryFinding(k.a[k.brk].t.millisecondsSinceEpoch ~/ 1000, 'before', partialBoundary, null, 1, 100, probe: tickOk),
        const BoundaryFinding(1, 'after', acceptedBoundary, 1, 1, 5, probe: tickOk),
        const BoundaryFinding(2, 'after', acceptedBoundary, 1, 1, 5, probe: tickOk),
      ];
      return [buildInstrElig('XAUUSD', k.a, inv, ref, fs), buildInstrElig('BTCUSD', k.a, inv, ref, fs)];
    }

    final xs = build();
    final txt = renderEligibilityReport(xs, eUtc: '2027-05-31T00:00:00.000Z', weekFromT0: 24);
    test('memuat seluruh butir laporan dan lolos daftar putih khusus freeze', () {
      expect(isEligibilityReportAllowed(txt), isTrue, reason: txt);
      for (final s in [
        'tahap1_raw total=', 'kuat=', 'weak=', 'tahap2_dikecualikan total=', 'partial_smc_window=', 'partial_touch_window=', 'tahap3_layak_boundary',
        'tahap4_layak_sebelum_thinning', 'tahap5_layak_setelah_thinning', 'pekan_unik=', 'mde_R=', 'PARTIAL_BOUNDARY_CANDLE=1', 'BOUNDARY_UNVERIFIED=0',
        'ref_tanpa_boundary_sebelum_thinning', 'ref_tanpa_boundary_setelah_thinning', 'GABUNGAN kriteria_minimum', 'definisi_raw', 'definisi_dikecualikan',
        'definisi_layak_sebelum_thinning', 'definisi_layak_setelah_thinning'
      ]) {
        expect(txt, contains(s));
      }
      expect(txt, contains('XAUUSD tahap1_raw'));
      expect(txt, contains('BTCUSD tahap1_raw'));
    });
    test('tahap tidak dicampur: raw = dikecualikan + layak_boundary; thinning <= pool <= layak_boundary <= raw', () {
      for (final x in xs) {
        expect(x.raw, x.excluded + x.boundaryEligible);
        expect(x.excluded, x.exclSmc + x.exclTouch);
        expect(x.excluded, greaterThan(0));
        expect(x.thinned, lessThanOrEqualTo(x.pool));
        expect(x.pool, lessThanOrEqualTo(x.boundaryEligible));
        expect(x.thinned, x.thinStrong + x.thinWeak);
        expect(x.pool, x.poolStrong + x.poolWeak);
        expect(x.refPool, greaterThanOrEqualTo(x.pool));
        expect(x.thinCounts.strong, x.thinStrong);
        expect(x.thinCounts.weak, x.thinWeak);
        expect(x.thinWeeks, lessThanOrEqualTo(x.poolWeeks));
      }
    });
    test('MDE dihitung dari sampel setelah thinning memakai rumus preregistrasi yang dikunci', () {
      // fixture dengan jumlah nyata: kuat 120, weak 80, 30 pekan unik
      InstrElig mk(String code, int s, int w, Set<int> wk) =>
          InstrElig(code, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, s + w, s, w, wk.length, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, InstrCounts(code, s, w, wk));
      final big = [mk('XAUUSD', 120, 80, {for (var i = 0; i < 30; i++) i}), mk('BTCUSD', 90, 60, {for (var i = 0; i < 30; i++) i})];
      final r = renderEligibilityReport(big, eUtc: '2027-05-31T00:00:00.000Z', weekFromT0: 24);
      expect(isEligibilityReportAllowed(r), isTrue, reason: r);
      final want = mdeOf(120, 80, 200 / 30);
      expect(r, contains('XAUUSD tahap5_layak_setelah_thinning total=200 kuat=120 weak=80 pekan_unik=30 mde_R=${want.toStringAsFixed(2)}'));
      expect(r, contains('GABUNGAN tahap5_layak_setelah_thinning total=350 kuat=210 weak=140 pekan_unik=30'));
      final cb = evaluateCriteria([for (final y in big) y.thinCounts]);
      expect(r, contains('GABUNGAN kriteria_minimum a=${cb.a ? 1 : 0} b=${cb.b ? 1 : 0} c=${cb.c ? 1 : 0} d=${cb.d ? 1 : 0} semua=${cb.all ? 1 : 0}'));
      expect([cb.a, cb.b, cb.c], [true, true, true]);
      final x = xs.first;
      if (x.thinStrong == 0 || x.thinWeak == 0 || x.thinWeeks == 0) {
        expect(x.thinCounts.mde.isNaN, isTrue);
        expect(txt, contains('mde_R=NA'));
      } else {
        expect(x.thinCounts.mde, closeTo(mdeOf(x.thinStrong, x.thinWeak, (x.thinStrong + x.thinWeak) / x.thinWeeks), 1e-12));
      }
      final c = evaluateCriteria([for (final y in xs) y.thinCounts]);
      expect(txt, contains('GABUNGAN tahap5_layak_setelah_thinning total=${c.pooledStrong + c.pooledWeak} kuat=${c.pooledStrong} weak=${c.pooledWeak}'));
      expect(txt, contains('mde_R=${c.pooledMde.isNaN ? 'NA' : c.pooledMde.toStringAsFixed(2)}'));
    });
    test('tanpa outcome; tidak masuk daftar putih monitoring; daftar putih monitoring tidak berubah', () {
      expect(RegExp(r'\bwin\b|win_rate|\bTP\b|\bSL\b|MFE|MAE|profit|pnl|rate=', caseSensitive: false).hasMatch(txt.replaceAll('definisi_', '')), isFalse);
      expect(isReportAllowed(txt), isFalse);
      expect(isEligibilityReportAllowed('XAUUSD tahap5_layak_setelah_thinning win_rate=1'), isFalse);
      expect(isEligibilityReportAllowed('XAUUSD tahap5_layak_setelah_thinning total=1 TP=2'), isFalse);
      expect(reportLinePatterns.length, 4);
      final cnt = renderCountReport([for (final x in xs) x.thinCounts], eUtc: '2027-05-31T00:00:00.000Z', weekFromT0: 24);
      expect(isReportAllowed(cnt), isTrue);
      expect(cnt.contains('tahap'), isFalse);
      for (final f in ['tools/h3_count_test.dart', 'tools/research/h3_count_report.dart']) {
        expect(File(f).readAsStringSync().contains('eligibility'), isFalse, reason: f);
      }
      expect(File('tools/h3_freeze_test.dart').readAsStringSync(), contains('renderEligibilityReport'));
    });
    test('deterministik', () {
      expect(renderEligibilityReport(build(), eUtc: '2027-05-31T00:00:00.000Z', weekFromT0: 24), txt);
    });
  });

  group('P4 artifact, resume, dan reproducibility', () {
    final wf = File('.github/workflows/h3_freeze.yml').readAsStringSync();
    test('freeze: artifact unik + SHA dicatat + tidak menimpa + kegagalan penyimpanan dilaporkan', () {
      expect(wf, contains('actions/upload-artifact@v4'));
      expect(wf, contains(r'github.run_id'));
      expect(wf, contains(r'github.run_attempt'));
      expect(wf, contains('if-no-files-found: error'));
      expect(wf, contains('sha256sum -c SHA256SUMS'));
      expect(wf, contains(r'$GITHUB_STEP_SUMMARY'));
      expect(wf, contains('test ! -e research_data_h3'));
      expect(wf.indexOf('upload-artifact') < wf.indexOf('git push origin HEAD:research/h2-inventory'), isTrue, reason: 'artifact disimpan sebelum push');
      expect('continue-on-error: true'.allMatches(wf).length, 2, reason: 'upload dan push tidak saling menghilangkan hasil');
      expect(wf, contains('PENYIMPANAN TIDAK LENGKAP'));
      expect(wf.contains('--force') || wf.contains('push -f') || wf.contains('--force-with-lease'), isFalse);
      expect(wf.contains('git push origin main') || wf.contains('ai-integration'), isFalse);
      expect(wf, contains('path: research_data_h3/'));
      expect(wf, contains("github.ref == 'refs/heads/research/h2-inventory'"));
    });
    test('writeFrozen tidak menimpa; SHA-256 tercatat dan sesuai isi', () {
      final d = Directory.systemTemp.createTempSync('h3frz');
      final p = '${d.path}/research_data_h3';
      try {
        final m = writeFrozen(p, {'a.csv': [1, 2, 3]}, {'x': 1});
        final sums = File('$p/SHA256SUMS').readAsStringSync();
        expect(sums, contains(sha256Hex([1, 2, 3])));
        expect(m['files'], isNotNull);
        expect(() => writeFrozen(p, {'a.csv': [9]}, {'x': 2}), throwsStateError);
        expect(File('$p/a.csv').readAsBytesSync(), [1, 2, 3]);
      } finally {
        d.deleteSync(recursive: true);
      }
    });
    test('pengulangan proses: hasil identik, tanpa duplikasi', () async {
      final truth = truthSeries(900);
      final a = await fetchValidated(FakeServer(truth).call);
      final b = await fetchValidated(FakeServer(truth).call);
      expect(key(a), key(b));
      expect(ep(a).toSet().length, ep(a).length);
    });
    test('halaman yang sama diberikan dua kali dan urutan diacak: seri kanonik sama', () async {
      final truth = truthSeries(900);
      final fs = FakeServer(truth);
      final pages = <RawPage>[];
      Object end = 'latest';
      for (var i = 0; i < 3; i++) {
        final p = await fs.call(end);
        pages.add(p);
        final g = [for (final x in p.candles) if (x.epoch % 900 == 0) x.epoch]..sort();
        end = g[2] + 900 - 1;
      }
      final once = mergePages(pages);
      final twice = mergePages([...pages.reversed, ...pages]);
      expect(ep(twice), ep(once));
      expect(twice.report.conflicts, isEmpty);
    });
    test('konflik OHLC tetap menggagalkan validasi', () {
      final a = RawPage(0, [for (var i = 0; i < 10; i++) rc(i, 10, 12, 9, 11)]);
      final b = RawPage(0, [for (var i = 5; i < 15; i++) rc(i, 10, 12, 9, i == 8 ? 10.5 : 11)]);
      final m = mergePages([a, b]);
      expect(m.report.ok, isFalse);
      expect(m.report.failures.join(), contains('konflik_ohlc_interior'));
    });
    test('rencana probe XAU deterministik dan dikunci: 10 harian, 5 akhir pekan, seluruh tidak teratur', () {
      final es = [for (final c in loadCandlesGz('research_data/XAUUSD_15m.csv.gz')) c.t.millisecondsSinceEpoch ~/ 1000];
      final rows = gapRows(es);
      expect(rows.length, 223);
      expect(rows.where((r) => gapCategory(r.slots) == 'harian').length, 175);
      expect(rows.where((r) => gapCategory(r.slots) == 'akhir_pekan').length, 43);
      expect(rows.where((r) => gapCategory(r.slots) == 'tidak_teratur').length, 5);
      final p1 = planXauProbe(es), p2 = planXauProbe(es);
      expect(p1.map((t) => '${t.category}${t.fromEpoch}').toList(), p2.map((t) => '${t.category}${t.fromEpoch}').toList());
      expect(p1.where((t) => t.category == 'harian').length, 10);
      expect(p1.where((t) => t.category == 'akhir_pekan').length, 5);
      expect(p1.where((t) => t.category == 'tidak_teratur').length, 5);
      final d = p1.where((t) => t.category == 'harian').map((t) => t.fromEpoch).toList();
      expect(d.first < es[es.length ~/ 5], isTrue); // tersebar: awal dan akhir periode terwakili
      expect(d.last > es[es.length * 4 ~/ 5], isTrue);
      final rem = planRemainingWeekend(es);
      expect(rem.length, 38);
      final used = p1.where((t) => t.category == 'akhir_pekan').map((t) => t.fromEpoch).toSet();
      expect(rem.any((t) => used.contains(t.fromEpoch)), isFalse);
      expect(rem.map((t) => t.fromEpoch).toSet().length, 38);
      expect(spreadIndices(175, 10), [8, 26, 43, 61, 78, 96, 113, 131, 148, 166]);
    });
  });

  group('P5 konsistensi prefiks', () {
    test('sampel pada titik pengecekan awal adalah prefiks sampel akhir (partialMs sama); event layak identik', () {
      final m = master(2000, seed: 3);
      final t0 = m[1300].t.millisecondsSinceEpoch;
      final pm = {for (final i in [1350, 1420, 1555, 1700, 1880]) m[i].t.millisecondsSinceEpoch};
      final full = {for (final e in buildSample('XAUUSD', m, t0Ms: t0, partialMs: pm)) e.id: e};
      for (final n1 in [1500, 1650, 1800, 1900]) {
        final cut = m.sublist(0, n1);
        final part = {for (final e in buildSample('XAUUSD', cut, t0Ms: t0, partialMs: pm)) e.id: e};
        final thin = [for (final e in part.values) if (e.thin80) e.id];
        for (final id in thin) {
          expect(full[id]?.thin80, isTrue, reason: 'n1=$n1 $id');
        }
        for (final e in part.values) {
          final f = full[e.id];
          if (f == null || !e.touched || e.touchIdx + 1 >= n1 - 1) continue;
          expect([e.partial, e.inPool, e.md.group], [f.partial, f.inPool, f.md.group], reason: 'n1=$n1 ${e.id}');
        }
        expect(part.keys.toSet().difference(full.keys.toSet()), isEmpty);
      }
    });
    test('identitas event berbasis timestamp; urutan penjarangan deterministik (touchIdx, brkIdx, fromIdx)', () {
      final m = master(2000, seed: 3);
      final t0 = m[1300].t.millisecondsSinceEpoch;
      final a = buildSample('XAUUSD', m, t0Ms: t0);
      final b = buildSample('XAUUSD', m, t0Ms: t0);
      expect([for (final e in a) '${e.id}|${e.thin80}'], [for (final e in b) '${e.id}|${e.thin80}']);
      expect(a.map((e) => e.id).toSet().length, a.length);
      for (final e in a.take(5)) {
        expect(e.id, '${e.code}|15m|${e.bull ? 'B' : 'S'}|${e.fromMs}|${e.brkMs}');
      }
    });
  });

  group('P6 amandemen v5 dan keputusan A5(a): toleransi 60 detik tanpa pengecualian', () {
    test('T1 candle Jumat 20:45 dengan tick terakhir 20:55:00 (300 s) = PARTIAL_BOUNDARY_CANDLE', () {
      final b = DateTime.utc(2026, 3, 6, 20, 45).millisecondsSinceEpoch ~/ 1000;
      final f = classifyBoundary(bucketStart: b, side: 'before', firstTick: b, lastTick: DateTime.utc(2026, 3, 6, 20, 55).millisecondsSinceEpoch ~/ 1000);
      expect(f.offsetSec, 300);
      expect(f.status, partialBoundary);
      expect(classifyBoundary(bucketStart: b, side: 'before', firstTick: b, lastTick: b + 840).status, acceptedBoundary); // tepat 60 s
    });
    test('T2 tidak ada pengecualian jam/hari/300 detik pada kode; toleransi 60; approvedGapRanges kosong', () {
      expect(boundaryToleranceSec, 60);
      for (final f in ['tools/research/gaps.dart', 'tools/research/series_prep.dart', 'tools/research/h3_events.dart', 'tools/research/probe_plan.dart']) {
        final src = File(f).readAsStringSync();
        expect(RegExp(r'\.weekday|Friday|jumat|isFriday', caseSensitive: false).hasMatch(src), isFalse, reason: f);
      }
      final g = File('tools/research/gaps.dart').readAsStringSync();
      expect(g, contains('int tol = boundaryToleranceSec'));
      expect(g, contains('const boundaryToleranceSec = 60;'));
      expect(File('tools/research/pagination.dart').readAsStringSync(), contains('const List<List<int>> approvedGapRanges = <List<int>>[];'));
    });
    test('T3 konsekuensi A5(a): candle parsial tiap ±460 candle (pola Jumat) memblokir seluruh posisi break', () {
      final m = master(3000, seed: 3);
      final t0 = m[1300].t.millisecondsSinceEpoch;
      final pm = {for (var i = 1200; i < 3000; i += 460) m[i].t.millisecondsSinceEpoch};
      final inv = buildSample('XAUUSD', m, t0Ms: t0, partialMs: pm);
      expect(inv, isNotEmpty);
      expect(inv.every((e) => e.partial != null), isTrue);
      expect(inv.any((e) => e.inPool || e.thin80), isFalse);
      final ref = buildSample('XAUUSD', m, t0Ms: t0);
      expect(ref.any((e) => e.inPool), isTrue, reason: 'tanpa parsial ada event layak; eksklusi murni akibat aturan boundary');
    });
    test('T4 preregistrasi v5: butir 4B baru ada, whitelist monitoring 4A tidak berubah', () {
      final p = File('research/H3_PREREG.md').readAsStringSync();
      for (final t in ['Amandemen v5', '5. **Cakupan data.**', '6. **Keputusan toleransi (H3.3.7 A5a).**', 'menggagalkan validasi dataset', 'TICK_NETWORK_ERROR', 'eligibility_report.md', 'Hasil monitoring bersifat sementara']) {
        expect(p, contains(t), reason: t);
      }
      expect(p, contains('- **Daftar putih keluaran monitoring** (hanya ini): jumlah event kuat dan weak per instrumen setelah penjarangan; jumlah pekan unik berisi entri (per instrumen dan gabungan); event/pekan; estimasi MDE dari jumlah (rumus bagian 9); status kriteria minimum (ya/tidak per butir). Tidak ada keluaran lain, termasuk hasil per kelompok.'));
      expect(p, contains('jendela SMC** (indeks break−599 sampai break+1)'));
      expect(p, contains('jendela touch** (indeks touch−14 sampai touch+1)'));
    });
    test('T5 metrik eligibility tidak ada di monitoring', () {
      for (final f in ['tools/h3_count_test.dart', 'tools/research/h3_count_report.dart']) {
        final src = File(f).readAsStringSync();
        expect(RegExp('eligibility|partial_smc|partial_touch|tahap[1-5]_', caseSensitive: false).hasMatch(src), isFalse, reason: f);
      }
      expect(File('.github/workflows/h3_count.yml').readAsStringSync().contains('eligibility'), isFalse);
    });
  });
}
