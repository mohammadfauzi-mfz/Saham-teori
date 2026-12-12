// H3.3.12 preflight API nyata (hanya baca): menjalankan fetchTicksComplete (tanpa mengubahnya) pada XAUUSD dan BTCUSD.
// Hanya dipicu research/triggers/H3_LIVEPREFLIGHT.trigger. Tidak menyimpan data; hanya mencetak ringkasan. Berhenti pada perbedaan/ketidaksesuaian pertama.
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/deriv_fetch.dart';
import 'research/gaps.dart';
import 'research/tick_fetch.dart';

String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');

/// Batas keras jumlah request (semua pemanggilan ticks_history, termasuk pagination, komplemen, pengambilan ulang, sub-jendela).
const _maxRequests = 220;
var _requests = 0;

class _Run {
  final TickFetchResult r;
  final int ms;
  final List<List<int>> q;
  const _Run(this.r, this.ms, this.q);
}

Future<_Run> _run(DerivClient c, String sym, int s, int e) async {
  final q = <List<int>>[];
  final sw = Stopwatch()..start();
  final r = await fetchTicksComplete((a, b, n) async {
    if (_requests >= _maxRequests) throw StateError('BATAS_REQUEST $_maxRequests tercapai');
    _requests++;
    q.add([a, b, n]);
    final j = await c.req({'ticks_history': sym, 'start': a, 'end': b, 'count': n, 'style': 'ticks'});
    final h = j['history'];
    if (h is! Map || h['times'] is! List || h['prices'] is! List) return null;
    return TickPage([for (final x in (h['times'] as List)) (x as num).toInt()], [for (final x in (h['prices'] as List)) (x as num).toDouble()]);
  }, start: s, end: e);
  return _Run(r, sw.elapsedMilliseconds, q);
}

bool _eq(List<Tick> a, List<Tick> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  test('H3.3.12 preflight API nyata', () async {
    final out = StringBuffer('# H3.3.12 preflight API nyata (hanya baca)\n');
    final problems = <String>[];
    final d10 = DateTime.utc(2026, 12, 10).millisecondsSinceEpoch ~/ 1000, d11 = DateTime.utc(2026, 12, 11).millisecondsSinceEpoch ~/ 1000, d12 = DateTime.utc(2026, 12, 12).millisecondsSinceEpoch ~/ 1000;
    // (nama, simbol, awal, akhir, status diharapkan, bandingkan dengan gabungan sub-jendela 15 menit)
    final cases = <List<Object>>[
      for (final code in ['XAUUSD', 'BTCUSD']) ...[
        ['$code 15m aktif Kamis 14:00', code, d10 + 14 * 3600, d10 + 14 * 3600 + 899, tickOk, false],
        ['$code 15m Jumat 20:45 (XAU tutup 20:55)', code, d11 + 20 * 3600 + 45 * 60, d11 + 20 * 3600 + 45 * 60 + 899, tickOk, false],
        ['$code 4 jam Kamis 12:00-15:59', code, d10 + 12 * 3600, d10 + 16 * 3600 - 1, tickOk, true],
        ['$code 4 jam Jumat 17:00-20:59', code, d11 + 17 * 3600, d11 + 21 * 3600 - 1, tickOk, true],
      ],
      ['XAUUSD jendela kosong Sabtu 10:00', 'XAUUSD', d12 + 10 * 3600, d12 + 10 * 3600 + 899, tickEmpty, false],
    ];
    final c = DerivClient(pauseMs: 1500);
    await c.open();
    try {
      for (final cs in cases) {
        if (problems.isNotEmpty) break;
        final name = cs[0] as String, code = cs[1] as String, s = cs[2] as int, e = cs[3] as int, want = cs[4] as String, sub = cs[5] as bool;
        final sym = derivSymbol(code);
        out.writeln('\n## $name  [${_ts(s)} .. ${_ts(e)}]');
        final a = await _run(c, sym, s, e);
        final b = await _run(c, sym, s, e);
        for (final x in [a, b]) {
          final r = x.r;
          out.writeln('${x == a ? 'pengambilan 1' : 'pengambilan 2'}: status=${r.status} tick=${r.ticks.length} halaman=${r.pages} request=${r.requests} waktu_ms=${x.ms} '
              'orderedByApi=${r.orderedByApi} multiTickEpochs=${r.multiTickEpochs} urutan_epoch_dibandingkan=${r.intraEpochOrderChecked} urutan_epoch_stabil=${r.intraEpochOrderStable} interiorVerified=${r.interiorVerified}'
              '${r.detail == null ? '' : ' detail=${r.detail}'}');
        }
        if (a.r.status != want) problems.add('$name: status ${a.r.status} != diharapkan $want (${a.r.detail})');
        if (a.r.status != b.r.status || !_eq(a.r.ticks, b.r.ticks)) problems.add('$name: pengambilan 1 dan 2 berbeda');
        out.writeln('perbandingan_ulang: identik=${a.r.status == b.r.status && _eq(a.r.ticks, b.r.ticks)}');
        if (a.r.ok) {
          final t = a.r.ticks;
          var mono = true, inWin = true;
          for (var i = 0; i < t.length; i++) {
            if (t[i].t < s || t[i].t > e) inWin = false;
            if (i > 0 && t[i].t < t[i - 1].t) mono = false;
          }
          out.writeln('tick_pertama=${_ts(t.first.t)} (+${t.first.t - s}s dari awal) tick_terakhir=${_ts(t.last.t)} (-${e - t.last.t}s dari akhir) semua_dalam_jendela=$inWin menaik=$mono rasio_tick_per_detik=${(t.length / (e - s + 1)).toStringAsFixed(4)}');
          if (!inWin || !mono) problems.add('$name: tick di luar jendela atau tidak menaik');
          if (a.r.pages > 1) {
            final ends = [for (final q in a.q) q[1]];
            out.writeln('pagination: end_per_halaman_pertama=${_ts(ends.first)} menurun=${[for (var i = 1; i < ends.length; i++) ends[i] < ends[i - 1]].every((v) => v)}');
          }
          if (sub && problems.isEmpty) {
            final u = <Tick>[];
            var okSub = true;
            for (var k = s; k < e && okSub; k += 900) {
              final x = await _run(c, sym, k, k + 899 > e ? e : k + 899);
              if (x.r.failed) {
                okSub = false;
                problems.add('$name: sub-jendela ${_ts(k)} gagal ${x.r.status} ${x.r.detail}');
              }
              u.addAll(x.r.ticks);
            }
            u.sort((p, q) => p.t != q.t ? p.t.compareTo(q.t) : p.p.compareTo(q.p));
            final same = okSub && _eq(u, t);
            out.writeln('bandingkan_gabungan_${(e - s + 1) ~/ 900}_sub_jendela_15m: n_gabungan=${u.length} n_4jam=${t.length} identik=$same');
            if (okSub && !same) problems.add('$name: hasil pagination berbeda dari gabungan sub-jendela');
          }
        }
      }
    } finally {
      await c.close();
    }
    out.writeln('\n## ringkasan\ntotal_request_ticks_history=$_requests batas=$_maxRequests\nmasalah=${problems.length}${problems.isEmpty ? '' : '\n${problems.join('\n')}'}');
    // ignore: avoid_print
    print(out);
    expect(problems, isEmpty, reason: 'HENTI: perbedaan atau ketidaksesuaian terdeteksi; lihat log');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
