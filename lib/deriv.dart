import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'data.dart';

/// Indeks sintetis Deriv (data realtime, WebSocket publik tanpa login).
const derivSymbols = [
  ['R_10', 'Vol 10'], ['R_25', 'Vol 25'], ['R_50', 'Vol 50'], ['R_75', 'Vol 75'], ['R_100', 'Vol 100'],
  ['1HZ10V', 'Vol 10 (1s)'], ['1HZ25V', 'Vol 25 (1s)'], ['1HZ50V', 'Vol 50 (1s)'],
  ['1HZ75V', 'Vol 75 (1s)'], ['1HZ100V', 'Vol 100 (1s)'],
  ['BOOM300N', 'Boom 300'], ['BOOM500', 'Boom 500'], ['BOOM1000', 'Boom 1000'],
  ['CRASH300N', 'Crash 300'], ['CRASH500', 'Crash 500'], ['CRASH1000', 'Crash 1000'],
];
final _derivRe = RegExp(r'^(R_\d+|1HZ\d+V|BOOM\d+N?|CRASH\d+N?)$');
bool isDeriv(String c) => _derivRe.hasMatch(c);

/// Jumlah desimal dari pip_size yang dilaporkan Deriv (diisi saat data dimuat).
final derivDec = <String, int>{};

const _ws = 'wss://api.derivws.com/trading/v1/options/ws/public';
const _gran = {'1m': 60, '5m': 300, '15m': 900, '30m': 1800, '60m': 3600, '4h': 14400, '1d': 86400, '1wk': 86400};

Future<List<Candle>> fetchDeriv(String sym, {String range = '2y', String interval = '1d', int? count}) async {
  final g = _gran[interval] ?? 86400;
  final small = range == '1d' || range == '5d' || range == '3mo';
  final cnt = count ?? (interval == '1wk' ? 1500 : (small ? 120 : 1000));
  final j = await _conn.req({
    'ticks_history': sym,
    'adjust_start_time': 1,
    'count': cnt,
    'end': 'latest',
    'start': 1,
    'style': 'candles',
    'granularity': g,
  });
  try {
    final ps = j['pip_size'];
    if (ps is num && ps > 0) {
      derivDec[sym] = ps >= 1 ? ps.toInt() : (-(math.log(ps) / math.ln10)).round(); // jumlah desimal, atau ukuran pip 0.001
    }
    var out = <Candle>[
      for (final c in (j['candles'] as List))
        Candle(DateTime.fromMillisecondsSinceEpoch((c['epoch'] as num).toInt() * 1000),
            (c['open'] as num).toDouble(), (c['high'] as num).toDouble(), (c['low'] as num).toDouble(),
            (c['close'] as num).toDouble(), 0)
    ];
    if (out.isEmpty) throw Exception('Data Deriv kosong (cek kode simbol)');
    if (interval == '1wk') out = _weekly(out);
    return out;
  } catch (e) {
    rethrow;
  }
}

class _DerivApiError implements Exception {
  final String msg;
  _DerivApiError(this.msg);
  @override
  String toString() => 'Exception: $msg';
}

/// Satu koneksi WebSocket Deriv yang dipakai ulang (lebih cepat, tidak membuka koneksi baru tiap permintaan).
/// Setiap isolate (aplikasi, indikator melayang, layanan pemantau) punya satu koneksi sendiri.
class _DerivConn {
  WebSocket? _sock;
  Timer? _ping;
  int _id = 0;
  final _pend = <int, Completer<Map>>{};

  Future<void> _open() async {
    if (_sock != null && _sock!.readyState == WebSocket.open) return;
    final ws = await WebSocket.connect(_ws).timeout(const Duration(seconds: 8));
    _sock = ws;
    ws.listen((m) {
      try {
        final j = jsonDecode(m as String) as Map;
        final id = j['req_id'];
        final c = id is num ? _pend.remove(id.toInt()) : null;
        if (c == null || c.isCompleted) return;
        if (j['error'] != null) {
          c.completeError(_DerivApiError('${j['error']['message'] ?? 'Deriv error'}'));
        } else {
          c.complete(j);
        }
      } catch (_) {}
    }, onError: (e) => _drop(ws, e), onDone: () => _drop(ws, Exception('Koneksi Deriv terputus')), cancelOnError: true);
    _ping?.cancel();
    _ping = Timer.periodic(const Duration(seconds: 30), (_) {
      try {
        ws.add('{"ping":1}');
      } catch (_) {}
    });
  }

  void _drop(WebSocket ws, Object e) {
    if (identical(_sock, ws)) {
      _sock = null;
      _ping?.cancel();
    }
    try {
      ws.close();
    } catch (_) {}
    final all = _pend.values.toList();
    _pend.clear();
    for (final c in all) {
      if (!c.isCompleted) c.completeError(e);
    }
  }

  Future<Map> req(Map<String, dynamic> m) async {
    Object? last;
    for (var attempt = 0; attempt < 2; attempt++) {
      int? id;
      try {
        await _open();
        id = ++_id;
        final c = Completer<Map>();
        _pend[id] = c;
        _sock!.add(jsonEncode({...m, 'req_id': id}));
        return await c.future.timeout(const Duration(seconds: 15));
      } on _DerivApiError {
        rethrow;
      } catch (e) {
        last = e;
        if (id != null) _pend.remove(id);
        final s = _sock;
        if (s != null) _drop(s, e);
      }
    }
    throw last ?? Exception('Koneksi Deriv gagal');
  }
}

final _conn = _DerivConn();

List<Candle> _weekly(List<Candle> d) {
  final out = <Candle>[];
  int? cur;
  for (final c in d) {
    final w = (c.t.millisecondsSinceEpoch ~/ 86400000 + 3) ~/ 7; // Senin sebagai awal pekan
    if (cur == w && out.isNotEmpty) {
      final p = out.last;
      out[out.length - 1] = Candle(p.t, p.o, c.h > p.h ? c.h : p.h, c.l < p.l ? c.l : p.l, c.c, 0);
    } else {
      cur = w;
      out.add(c);
    }
  }
  return out;
}
