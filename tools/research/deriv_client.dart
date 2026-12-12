// Klien WebSocket publik Deriv (hanya ticks_history). Tanpa logika outcome.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const derivClientUrl = 'wss://api.derivws.com/trading/v1/options/ws/public';

class DerivClient {
  late WebSocket ws;
  final pend = <int, Completer<Map>>{};
  var rid = 0;
  final int pauseMs;
  final String url;
  DerivClient({this.pauseMs = 1000, this.url = derivClientUrl});

  Future<void> open() async {
    ws = await WebSocket.connect(url).timeout(const Duration(seconds: 20));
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
          c.completeError(Exception('${j['error']['code']}: ${j['error']['message']}'));
        } else {
          c.complete(j);
        }
      } catch (_) {}
    }, onError: failAll, onDone: () => failAll(Exception('koneksi terputus')));
  }

  Future<Map> req(Map<String, Object> body) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final id = ++rid;
      final c = Completer<Map>();
      pend[id] = c;
      ws.add(jsonEncode({...body, 'req_id': id}));
      try {
        final r = await c.future.timeout(const Duration(seconds: 40));
        await Future<void>.delayed(Duration(milliseconds: pauseMs));
        return r;
      } catch (e) {
        if (!'$e'.contains('rate limit') || attempt == 4) {
          await Future<void>.delayed(Duration(milliseconds: pauseMs));
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
      }
    }
    throw StateError('unreachable');
  }

  Future<void> close() async {
    try {
      await ws.close();
    } catch (_) {}
  }
}
