// H3.3.1 diagnostik anomali dua candle BTCUSD. Hanya BTCUSD; tanpa event/outcome; tidak menyimpan data; tidak mengubah data beku.
// Hanya dipicu research/triggers/H3_DIAG.trigger. Mengimpor hanya dart:*, data.dart, series_io (baca data beku), series_qa.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'research/series_io.dart';

const _url = 'wss://api.derivws.com/trading/v1/options/ws/public';
const _sym = 'cryBTCUSD';
String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String();

class _Ws {
  late WebSocket ws;
  final pend = <int, Completer<Map>>{};
  var rid = 0;
  Future<void> open() async {
    ws = await WebSocket.connect(_url).timeout(const Duration(seconds: 20));
    ws.listen((m) {
      try {
        final j = jsonDecode(m as String) as Map;
        final id = j['req_id'];
        final c = id is num ? pend.remove(id.toInt()) : null;
        if (c == null || c.isCompleted) return;
        if (j['error'] != null) {
          c.completeError(Exception('${j['error']['message']}'));
        } else {
          c.complete(j);
        }
      } catch (_) {}
    });
  }

  Future<Map> req(Map<String, Object> body) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final id = ++rid;
      final c = Completer<Map>();
      pend[id] = c;
      ws.add(jsonEncode({...body, 'req_id': id}));
      try {
        return await c.future.timeout(const Duration(seconds: 40));
      } catch (e) {
        if (!'$e'.contains('rate limit') || attempt == 4) rethrow;
        await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
      }
    }
    throw StateError('unreachable');
  }
}

String _raw(Map x) => 'epoch=${x['epoch']} (${_ts((x['epoch'] as num).toInt())}) o=${x['open']} h=${x['high']} l=${x['low']} c=${x['close']} kunci=${x.keys.toList()}';

void main() {
  test('H3.3.1 diagnostik BTCUSD', () async {
    final out = StringBuffer('# H3.3.1 diagnostik BTCUSD\n');
    final frozen = loadCandlesGz('research_data/BTCUSD_15m.csv.gz');
    final fr = {for (final c in frozen) c.t.millisecondsSinceEpoch ~/ 1000: c};
    final frozenAt = DateTime.utc(2026, 12, 12, 2, 35, 48).millisecondsSinceEpoch ~/ 1000;
    out.writeln('frozen: n=${frozen.length} pertama=${_ts(frozen.first.t.millisecondsSinceEpoch ~/ 1000)} terakhir=${_ts(frozen.last.t.millisecondsSinceEpoch ~/ 1000)} dibekukan=${_ts(frozenAt)}');
    final frOff = [for (var i = 0; i < frozen.length; i++) if ((frozen[i].t.millisecondsSinceEpoch ~/ 1000) % 900 != 0) i];
    for (final i in frOff) {
      String f(int k) => k < 0 || k >= frozen.length ? 'NA' : '${frozen[k].t.millisecondsSinceEpoch ~/ 1000} ${_ts(frozen[k].t.millisecondsSinceEpoch ~/ 1000)} o=${frozen[k].o} h=${frozen[k].h} l=${frozen[k].l} c=${frozen[k].c}';
      out
        ..writeln('FROZEN off-grid idx=$i (dari awal; dari akhir=${frozen.length - 1 - i}) sisa_epoch_mod900=${(frozen[i].t.millisecondsSinceEpoch ~/ 1000) % 900}')
        ..writeln('  sebelum : ${f(i - 1)}')
        ..writeln('  anomali : ${f(i)}')
        ..writeln('  sesudah : ${f(i + 1)}')
        ..writeln('  sesudah2: ${f(i + 2)}');
    }
    final w = _Ws();
    await w.open();
    // 1) ulangi pagination persis seperti fetchCandlePages, dengan log per halaman
    final byEpoch = <int, Map>{};
    Object end = 'latest';
    var prevFirst = 1 << 40;
    final pageInfo = <String>[];
    var totalRaw = 0;
    for (var pg = 0; pg < 15; pg++) {
      final j = await w.req({'ticks_history': _sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': 900});
      final cs = ((j['candles'] as List?) ?? const []).cast<Map>();
      if (cs.isEmpty) {
        pageInfo.add('hal ${pg + 1}: end=$end KOSONG');
        break;
      }
      totalRaw += cs.length;
      final off = [for (final x in cs) if ((x['epoch'] as num).toInt() % 900 != 0) (x['epoch'] as num).toInt()];
      var dupAcross = 0;
      for (final x in cs) {
        final e = (x['epoch'] as num).toInt();
        if (byEpoch.containsKey(e)) dupAcross++;
        byEpoch[e] = x;
      }
      final first = (cs.first['epoch'] as num).toInt(), last = (cs.last['epoch'] as num).toInt();
      pageInfo.add('hal ${pg + 1}: end=$end n=${cs.length} pertama=$first (${_ts(first)}) terakhir=$last (${_ts(last)}) off_grid=$off duplikat_antar_halaman=$dupAcross');
      end = first - 1;
      if (first >= prevFirst) break;
      prevFirst = first;
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    }
    out
      ..writeln('--- pagination (replika fetchCandlePages) ---')
      ..writeAll(pageInfo.map((e) => '$e\n'))
      ..writeln('total_mentah=$totalRaw unik=${byEpoch.length}');
    final keys = byEpoch.keys.toList()..sort();
    final freshOff = [for (final k in keys) if (k % 900 != 0) k];
    out.writeln('FRESH: n=${keys.length} pertama=${_ts(keys.first)} terakhir=${_ts(keys.last)} off_grid=$freshOff');
    for (final k in freshOff) {
      final i = keys.indexOf(k);
      out.writeln('  FRESH off-grid ${_raw(byEpoch[k]!)}');
      if (i > 0) out.writeln('    sebelum ${_raw(byEpoch[keys[i - 1]]!)}');
      if (i + 1 < keys.length) out.writeln('    sesudah ${_raw(byEpoch[keys[i + 1]]!)}');
    }
    // 2) frozen vs fresh
    final missing = [for (final k in fr.keys) if (!byEpoch.containsKey(k) && k >= keys.first && k <= keys.last) k]..sort();
    final mism = <int>[];
    for (final e in fr.entries) {
      final x = byEpoch[e.key];
      if (x == null) continue;
      final c = e.value;
      if ((x['open'] as num).toDouble() != c.o || (x['high'] as num).toDouble() != c.h || (x['low'] as num).toDouble() != c.l || (x['close'] as num).toDouble() != c.c) mism.add(e.key);
    }
    mism.sort();
    out.writeln('--- frozen vs fresh ---\nfrozen_hilang_di_fresh=$missing\nbeda_ohlc=$mism');
    for (final k in {...missing, ...mism}) {
      final c = fr[k]!;
      out.writeln('  epoch=$k (${_ts(k)}) idx_frozen=${frozen.indexOf(c)} FROZEN o=${c.o} h=${c.h} l=${c.l} c=${c.c}');
      final x = byEpoch[k];
      out.writeln('    FRESH ${x == null ? 'tidak ada' : _raw(x)}');
    }
    // 3) probe langsung di sekitar tiap epoch anomali (frozen off-grid dan beda OHLC)
    final probes = <int>{for (final i in frOff) frozen[i].t.millisecondsSinceEpoch ~/ 1000, ...mism, ...missing};
    out.writeln('--- probe langsung ---');
    for (final e in probes) {
      for (final spec in [
        {'label': 'rentang_eksplisit', 'start': e - 2700, 'end': e + 2700},
        {'label': 'end=epoch_anomali(replika_pagination)', 'start': 1, 'end': e, 'count': 4},
        {'label': 'end=epoch_anomali-1', 'start': 1, 'end': e - 1, 'count': 4},
      ]) {
        final body = <String, Object>{'ticks_history': _sym, 'style': 'candles', 'granularity': 900, 'adjust_start_time': 1, 'start': spec['start']!, 'end': spec['end']!};
        if (spec['count'] != null) body['count'] = spec['count']!;
        try {
          final j = await w.req(body);
          final cs = ((j['candles'] as List?) ?? const []).cast<Map>();
          out.writeln('probe e=$e ${spec['label']} (start=${spec['start']} end=${spec['end']}): n=${cs.length}');
          for (final x in cs) {
            out.writeln('   ${_raw(x)}');
          }
        } catch (err) {
          out.writeln('probe e=$e ${spec['label']}: galat $err');
        }
        await Future<void>.delayed(const Duration(milliseconds: 2500));
      }
    }
    try {
      await w.ws.close();
    } catch (_) {}
    // ignore: avoid_print
    print('=====REPORT-BEGIN=====\n$out=====REPORT-END=====');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
