// Modul pengambilan data Deriv (mandiri). TIDAK mengimpor bt_common.dart maupun kode simulasi outcome.
// Hanya mengunduh candle OHLC publik; tidak ada perhitungan hasil transaksi.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:saham_teori/data.dart';
import 'pagination.dart';

const derivWsUrl = 'wss://api.derivws.com/trading/v1/options/ws/public';

String derivSymbol(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';

/// Mengunduh hingga [pages] halaman (5.000 candle) mundur dari 'latest'; dedup per epoch; urut naik.
/// Berhenti bila halaman kosong atau tidak ada kemajuan (batas riwayat server).
Future<List<Candle>> fetchCandlePages(String sym, int gran, int pages) async {
  final ws = await WebSocket.connect(derivWsUrl).timeout(const Duration(seconds: 20));
  final pend = <int, Completer<Map>>{};
  void failAll(Object e) {
    for (final c in pend.values) {
      if (!c.isCompleted) c.completeError(e);
    }
    pend.clear();
  }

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
  }, onError: failAll, onDone: () => failAll(Exception('koneksi terputus')));
  try {
    final byEpoch = <int, Candle>{};
    Object end = 'latest';
    var prevFirst = 1 << 40;
    for (var pg = 0; pg < pages; pg++) {
      Map? j;
      for (var attempt = 0; attempt < 5 && j == null; attempt++) {
        final rid = pg * 10 + attempt + 1;
        final c = Completer<Map>();
        pend[rid] = c;
        ws.add(jsonEncode({'ticks_history': sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': gran, 'req_id': rid}));
        try {
          j = await c.future.timeout(const Duration(seconds: 40));
        } catch (e) {
          if (!'$e'.contains('rate limit') || attempt == 4) rethrow;
          await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
        }
      }
      final cs = (j!['candles'] as List?) ?? const [];
      if (cs.isEmpty) break;
      for (final x in cs) {
        final e = (x['epoch'] as num).toInt();
        byEpoch[e] = Candle(DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true), (x['open'] as num).toDouble(), (x['high'] as num).toDouble(),
            (x['low'] as num).toDouble(), (x['close'] as num).toDouble(), 0);
      }
      final first = (cs.first['epoch'] as num).toInt();
      end = first - 1;
      if (first >= prevFirst) break;
      prevFirst = first;
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    }
    final keys = byEpoch.keys.toList()..sort();
    return [for (final k in keys) byEpoch[k]!];
  } finally {
    try {
      await ws.close();
    } catch (_) {}
  }
}

/// H3.3.2: pengambilan dengan pagination overlap >= 3 candle, pemilihan candle interior, validasi grid dan gap (lihat pagination.dart).
Future<MergeResult> fetchCandlesValidated(String sym, int gran, {int maxPages = 16, GapPolicy gapPolicy = noKnownGaps}) async {
  final ws = await WebSocket.connect(derivWsUrl).timeout(const Duration(seconds: 20));
  final pend = <int, Completer<Map>>{};
  void failAll(Object e) {
    for (final c in pend.values) {
      if (!c.isCompleted) c.completeError(e);
    }
    pend.clear();
  }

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
  }, onError: failAll, onDone: () => failAll(Exception('koneksi terputus')));
  var rid = 0;
  Future<RawPage> src(Object end) async {
    Map? j;
    for (var attempt = 0; attempt < 5 && j == null; attempt++) {
      final id = ++rid;
      final c = Completer<Map>();
      pend[id] = c;
      ws.add(jsonEncode({'ticks_history': sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': gran, 'req_id': id}));
      try {
        j = await c.future.timeout(const Duration(seconds: 40));
      } catch (e) {
        if (!'$e'.contains('rate limit') || attempt == 4) rethrow;
        await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
      }
    }
    final cs = (j!['candles'] as List?) ?? const [];
    return RawPage(end, [
      for (final x in cs)
        RawCandle((x['epoch'] as num).toInt(), (x['open'] as num).toDouble(), (x['high'] as num).toDouble(), (x['low'] as num).toDouble(), (x['close'] as num).toDouble())
    ]);
  }

  try {
    return await fetchValidated(src, step: gran, maxPages: maxPages, gapPolicy: gapPolicy, pause: () => Future<void>.delayed(const Duration(milliseconds: 2500)));
  } finally {
    try {
      await ws.close();
    } catch (_) {}
  }
}
