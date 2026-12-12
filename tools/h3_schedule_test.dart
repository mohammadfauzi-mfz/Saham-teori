// H3.3.9 verifikasi jadwal dan identitas feed XAUUSD (frxXAUUSD): trading_times, active_symbols, ticks_history. Hanya baca; tanpa autentikasi; tanpa event/outcome.
// Hanya dipicu research/triggers/H3_XAUSCHEDULE.trigger. Tidak menyimpan data; hanya mencetak.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'research/deriv_client.dart';
import 'research/gaps.dart';

const _legacy = 'wss://ws.derivws.com/websockets/v3?app_id=1089';
String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');
int _e(int y, int mo, int d, int h, int mi, [int s = 0]) => DateTime.utc(y, mo, d, h, mi, s).millisecondsSinceEpoch ~/ 1000;

Future<Map?> _call(DerivClient c, String label, Map<String, Object> req, StringBuffer out) async {
  try {
    final j = await c.req(req);
    return j;
  } catch (e) {
    out.writeln('GALAT $label status=${classifyRequestError(e)} detail=$e');
    return null;
  }
}

void _findXau(dynamic node, List<Map> acc) {
  if (node is Map) {
    final sym = '${node['symbol'] ?? ''}', nm = '${node['name'] ?? ''}'.toLowerCase();
    if (sym.contains('XAU') || nm.contains('gold')) acc.add(node);
    for (final v in node.values) {
      _findXau(v, acc);
    }
  } else if (node is List) {
    for (final v in node) {
      _findXau(v, acc);
    }
  }
}

Future<void> _tradingTimes(DerivClient c, String label, StringBuffer out) async {
  out.writeln('\n### trading_times via $label');
  for (final d in ['today', '2026-02-06', '2026-03-06', '2026-06-19', '2026-07-03', '2026-11-27', '2026-12-11', '2026-12-13', '2025-12-24', '2027-01-04']) {
    final j = await _call(c, 'trading_times $d', {'trading_times': d}, out);
    if (j == null) continue;
    final tt = j['trading_times'];
    final acc = <Map>[];
    _findXau(tt, acc);
    final tops = tt is Map ? tt.keys.toList() : <Object>[];
    out.writeln('tanggal=$d kunci_atas=${j.keys.toList()} kunci_trading_times=$tops entri_xau_atau_gold=${acc.length}');
    for (final a in acc) {
      out.writeln('  ${jsonEncode(a)}');
    }
  }
}

Future<void> _identity(DerivClient c, String label, StringBuffer out) async {
  out.writeln('\n### identitas feed via $label');
  final a = await _call(c, 'active_symbols', {'active_symbols': 'brief'}, out);
  if (a != null) {
    final list = (a['active_symbols'] as List?) ?? const [];
    final xs = [for (final x in list) if ('${(x as Map)['symbol']}'.contains('XAU') || '${x['display_name']}'.toLowerCase().contains('gold')) x];
    out.writeln('active_symbols total=${list.length} xau_atau_gold=${xs.length}');
    for (final x in xs) {
      out.writeln('  ${jsonEncode(x)}');
    }
  }
  final t = await _call(c, 'ticks_history terbaru', {'ticks_history': 'frxXAUUSD', 'end': 'latest', 'count': 1, 'style': 'ticks'}, out);
  if (t != null) {
    final h = (t['history'] as Map?) ?? const {};
    out.writeln('ticks_history terbaru: echo_symbol=${(t['echo_req'] as Map?)?['ticks_history']} times=${h['times']} prices=${h['prices']}');
  }
  final k = await _call(c, 'candles M15 terbaru', {'ticks_history': 'frxXAUUSD', 'end': 'latest', 'count': 2, 'style': 'candles', 'granularity': 900}, out);
  if (k != null) out.writeln('candles M15 terbaru: ${jsonEncode(k['candles'])}');
}

Future<void> _tails(DerivClient c, StringBuffer out) async {
  out.writeln('\n### ekor Jumat dan pembukaan Senin (tick mentah; hanya cap waktu dan harga terakhir/pertama)');
  final fridays = [
    [2026, 2, 6], [2026, 3, 6], [2026, 6, 19], [2026, 7, 3], [2026, 11, 27], [2026, 12, 4], [2026, 12, 11]
  ];
  for (final f in fridays) {
    final s = _e(f[0], f[1], f[2], 20, 50), end = _e(f[0], f[1], f[2], 20, 50) + 3 * 86400 + 600; // sampai Senin 00:00 + 10 menit
    final j = await _call(c, 'tick Jumat ${f.join('-')}', {'ticks_history': 'frxXAUUSD', 'start': s, 'end': end, 'count': 5000, 'style': 'ticks'}, out);
    if (j == null) continue;
    final h = (j['history'] as Map?) ?? const {};
    final times = ((h['times'] as List?) ?? const []).map((e) => (e as num).toInt()).toList()..sort();
    final fr = times.where((x) => x < _e(f[0], f[1], f[2], 23, 59)).toList();
    final after = times.where((x) => x >= _e(f[0], f[1], f[2], 23, 59)).toList();
    out.writeln('Jumat ${f.join('-')}: tick_dalam_jendela=${times.length} jumat_pertama=${fr.isEmpty ? '-' : _ts(fr.first)} jumat_terakhir=${fr.isEmpty ? '-' : _ts(fr.last)} '
        'tick_setelah_Jumat_23:59=${after.length}${after.isEmpty ? '' : ' pertama=${_ts(after.first)}'}${times.length >= 5000 ? ' (BATAS 5000)' : ''}');
  }
  out.writeln('\n### jeda harian (Kamis musim dingin dan musim panas)');
  for (final f in [[2026, 7, 23], [2026, 12, 10]]) {
    final j = await _call(c, 'tick Kamis ${f.join('-')}', {'ticks_history': 'frxXAUUSD', 'start': _e(f[0], f[1], f[2], 20, 50), 'end': _e(f[0], f[1], f[2], 23, 20), 'count': 5000, 'style': 'ticks'}, out);
    if (j == null) continue;
    final times = (((j['history'] as Map?)?['times'] as List?) ?? const []).map((e) => (e as num).toInt()).toList()..sort();
    var gapFrom = 0, gapTo = 0, maxGap = 0;
    for (var i = 1; i < times.length; i++) {
      if (times[i] - times[i - 1] > maxGap) {
        maxGap = times[i] - times[i - 1];
        gapFrom = times[i - 1];
        gapTo = times[i];
      }
    }
    out.writeln('Kamis ${f.join('-')}: tick=${times.length} jeda_terbesar=${maxGap}s dari ${gapFrom == 0 ? '-' : _ts(gapFrom)} ke ${gapTo == 0 ? '-' : _ts(gapTo)}');
  }
}

void main() {
  test('H3.3.9 jadwal dan identitas frxXAUUSD', () async {
    final out = StringBuffer('# H3.3.9 verifikasi jadwal dan identitas feed frxXAUUSD\n');
    final pub = DerivClient(pauseMs: 1500);
    await pub.open();
    try {
      out.writeln('endpoint_dataset=$derivClientUrl');
      await _identity(pub, 'endpoint publik dataset', out);
      await _tradingTimes(pub, 'endpoint publik dataset', out);
      await _tails(pub, out);
    } finally {
      await pub.close();
    }
    // endpoint WebSocket v3 publik (app_id demo): hanya pembanding trading_times dan identitas; BUKAN sumber data dataset
    try {
      final leg = DerivClient(pauseMs: 1500, url: _legacy);
      await leg.open();
      try {
        out.writeln('\nendpoint_pembanding=$_legacy (bukan sumber dataset)');
        await _identity(leg, 'endpoint pembanding', out);
        await _tradingTimes(leg, 'endpoint pembanding', out);
      } finally {
        await leg.close();
      }
    } catch (e) {
      out.writeln('GALAT endpoint pembanding: status=${classifyRequestError(e)} detail=$e');
    }
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
