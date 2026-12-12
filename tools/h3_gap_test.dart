// H3.3.3 verifikasi sumber untuk 7 gap yang sudah teridentifikasi. Hanya rentang gap (+ jendela kecil). Tanpa event/outcome. Tidak menyimpan data.
// Hanya dipicu research/triggers/H3_GAP.trigger. Memakai pagination tervalidasi (pagination.dart) tanpa mengubahnya.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'research/pagination.dart';
import 'research/series_io.dart';

const _url = 'wss://api.derivws.com/trading/v1/options/ws/public';
String _ts(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');
int _e(int y, int mo, int d, int h, int mi) => DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch ~/ 1000;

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
          c.completeError(Exception('${j['error']['code']}: ${j['error']['message']}'));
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
        final r = await c.future.timeout(const Duration(seconds: 40));
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        return r;
      } catch (e) {
        if (!'$e'.contains('rate limit') || attempt == 4) {
          await Future<void>.delayed(const Duration(milliseconds: 2500));
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
      }
    }
    throw StateError('unreachable');
  }
}

class _Gap {
  final String code, sym;
  final int first, last; // slot kosong pertama dan terakhir (epoch)
  const _Gap(this.code, this.sym, this.first, this.last);
}

String _c(Map x) => '${x['epoch']} ${_ts((x['epoch'] as num).toInt())} o=${x['open']} h=${x['high']} l=${x['low']} c=${x['close']}';

void main() {
  test('H3.3.3 verifikasi gap sumber', () async {
    final gaps = [
      _Gap('BTCUSD', 'cryBTCUSD', _e(2026, 2, 28, 6, 15), _e(2026, 2, 28, 7, 30)),
      _Gap('BTCUSD', 'cryBTCUSD', _e(2026, 8, 7, 21, 30), _e(2026, 8, 7, 21, 30)),
      _Gap('XAUUSD', 'frxXAUUSD', _e(2026, 2, 16, 16, 45), _e(2026, 2, 16, 23, 45)),
      _Gap('XAUUSD', 'frxXAUUSD', _e(2026, 4, 2, 21, 0), _e(2026, 4, 5, 23, 45)),
      _Gap('XAUUSD', 'frxXAUUSD', _e(2026, 5, 25, 18, 45), _e(2026, 5, 25, 23, 45)),
      _Gap('XAUUSD', 'frxXAUUSD', _e(2026, 9, 7, 18, 45), _e(2026, 9, 7, 23, 45)),
      _Gap('XAUUSD', 'frxXAUUSD', _e(2026, 11, 26, 16, 45), _e(2026, 11, 26, 23, 45)),
    ];
    final out = StringBuffer('# H3.3.3 verifikasi gap sumber\n');
    final w = _Ws();
    await w.open();
    var n = 0;
    for (final g in gaps) {
      n++;
      final slots = (g.last - g.first) ~/ 900 + 1;
      out.writeln('\n## GAP $n ${g.code} slot_kosong=${_ts(g.first)} .. ${_ts(g.last)} jumlah_slot=$slots');
      // a) pagination tervalidasi dua kali (konsistensi)
      final targetEnd = g.last + 900 + 5 * 900 + 899; // 6 candle setelah gap
      final keys = <String>[];
      MergeResult? first;
      for (var run = 1; run <= 2; run++) {
        Future<RawPage> src(Object end) async {
          final e = end == 'latest' ? targetEnd : end;
          final j = await w.req({'ticks_history': g.sym, 'adjust_start_time': 1, 'count': 48, 'end': e, 'start': 1, 'style': 'candles', 'granularity': 900});
          final cs = ((j['candles'] as List?) ?? const []).cast<Map>();
          return RawPage(end, [
            for (final x in cs) RawCandle((x['epoch'] as num).toInt(), (x['open'] as num).toDouble(), (x['high'] as num).toDouble(), (x['low'] as num).toDouble(), (x['close'] as num).toDouble())
          ]);
        }

        final m = await fetchValidated(src, maxPages: 2);
        keys.add('${m.report.summary()}|${m.candles.map((c) => '${c.t.millisecondsSinceEpoch}:${c.o}:${c.h}:${c.l}:${c.c}').join(',')}');
        if (run == 1) first = m;
      }
      final m = first!;
      out.writeln('pagination_tervalidasi: ${m.report.summary()}');
      out.writeln('konsistensi_pengambilan_ulang: ${keys[0] == keys[1] ? 'IDENTIK' : 'BERBEDA'}');
      final ge = m.report.gaps.where((x) => x.fromEpoch + 900 <= g.last && x.toEpoch - 900 >= g.first).toList();
      for (final x in ge) {
        out.writeln('gap_terdeteksi_pada_seri: ${_ts(x.fromEpoch)} -> ${_ts(x.toEpoch)} slot=${x.slots}');
      }
      if (ge.isEmpty) out.writeln('gap_terdeteksi_pada_seri: TIDAK (candle ada pada pengambilan ini)');
      final cs = m.candles;
      final bi = cs.lastIndexWhere((c) => c.t.millisecondsSinceEpoch ~/ 1000 < g.first);
      final ai = cs.indexWhere((c) => c.t.millisecondsSinceEpoch ~/ 1000 > g.last);
      String cc(int i) => i < 0 || i >= cs.length ? 'NA' : '${_ts(cs[i].t.millisecondsSinceEpoch ~/ 1000)} o=${cs[i].o} h=${cs[i].h} l=${cs[i].l} c=${cs[i].c}';
      out
        ..writeln('sebelum[-1]: ${cc(bi - 1)}')
        ..writeln('sebelum    : ${cc(bi)}${bi >= 0 && cs[bi].o == cs[bi].h && cs[bi].h == cs[bi].l && cs[bi].l == cs[bi].c ? '   (FLAT)' : ''}')
        ..writeln('sesudah    : ${cc(ai)}')
        ..writeln('sesudah[+1]: ${cc(ai + 1)}');
      if (m.report.conflicts.isNotEmpty) out.writeln('KONFLIK: ${m.report.conflicts.map((c) => c.epoch).toList()}');
      // b) respons mentah eksplisit pada slot kosong
      final s0 = g.first, e0 = g.last + 899;
      Future<void> candlesReq(String label, int gran) async {
        try {
          final j = await w.req({'ticks_history': g.sym, 'adjust_start_time': 1, 'start': s0, 'end': e0, 'style': 'candles', 'granularity': gran});
          final xs = ((j['candles'] as List?) ?? const []).cast<Map>();
          out.writeln('raw $label [${_ts(s0)}..${_ts(e0)}]: n=${xs.length}${xs.isEmpty ? '' : ' pertama=${_c(xs.first)} terakhir=${_c(xs.last)}'}');
        } catch (e) {
          out.writeln('raw $label: galat $e');
        }
      }

      await candlesReq('M15', 900);
      await candlesReq('M1', 60);
      await candlesReq('H1', 3600);
      try {
        final j = await w.req({'ticks_history': g.sym, 'start': s0, 'end': e0, 'count': 5000, 'style': 'ticks'});
        final t = ((j['history'] as Map?)?['times'] as List?) ?? const [];
        out.writeln('raw ticks [${_ts(s0)}..${_ts(e0)}]: n=${t.length}${t.isEmpty ? '' : ' pertama=${_ts((t.first as num).toInt())} terakhir=${_ts((t.last as num).toInt())}'}');
      } catch (e) {
        out.writeln('raw ticks: galat $e');
      }
      // c) tick terakhir sebelum gap dan pertama sesudah gap
      try {
        final j = await w.req({'ticks_history': g.sym, 'start': 1, 'end': s0 - 1, 'count': 3, 'style': 'ticks'});
        final h = (j['history'] as Map?) ?? const {};
        final t = (h['times'] as List?) ?? const [], p = (h['prices'] as List?) ?? const [];
        out.writeln('tick_terakhir_sebelum_gap: ${[for (var i = 0; i < t.length; i++) '${_ts((t[i] as num).toInt())}@${p[i]}']}');
      } catch (e) {
        out.writeln('tick_sebelum: galat $e');
      }
      try {
        final j = await w.req({'ticks_history': g.sym, 'start': g.last + 1, 'end': g.last + 6 * 3600, 'count': 3, 'style': 'ticks'});
        final h = (j['history'] as Map?) ?? const {};
        final t = (h['times'] as List?) ?? const [], p = (h['prices'] as List?) ?? const [];
        out.writeln('tick_sesudah_gap(<=${_ts(g.last + 6 * 3600)}): n=${t.length} ${[for (var i = 0; i < t.length; i++) '${_ts((t[i] as num).toInt())}@${p[i]}']}');
      } catch (e) {
        out.writeln('tick_sesudah: galat $e');
      }
    }
    try {
      await w.ws.close();
    } catch (_) {}
    final text = out.toString();
    out.writeln('\nsha256_laporan=${sha256Hex(utf8.encode(text))}');
    // ignore: avoid_print
    print('=====REPORT-BEGIN=====\n$out=====REPORT-END=====');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
