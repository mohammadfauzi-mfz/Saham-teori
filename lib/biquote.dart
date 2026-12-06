import 'dart:convert';
import 'package:http/http.dart' as http;
import 'data.dart';

/// Sumber data forex/emas/BTCUSD dari biquote.io (REST publik gratis, tanpa kunci; feed MT5, harga mid).
/// Riwayat per TF hanya jendela bergulir (M1 300, M5 288, M15 192, H1 168, H4 180, D1 500 candle).
const _bqIv = {'1m': '1m', '5m': '5m', '15m': '15m', '30m': '30m', '60m': '1h', '1h': '1h', '4h': '4h', '1d': '1d'};

bool biquoteSupports(String interval) => _bqIv.containsKey(interval);

/// Candle urut lama → baru, termasuk candle yang masih berjalan (sama seperti sumber lain).
Future<List<Candle>> fetchBiquote(String code, {required String interval, bool big = true}) async {
  final iv = _bqIv[interval];
  if (iv == null) throw Exception('Biquote tidak mendukung interval $interval');
  final url = Uri.parse('https://biquote.io/api/${Uri.encodeComponent(code)}/ohlc?interval=$iv&limit=${big ? 1000 : 150}');
  final r = await http.get(url, headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 10));
  if (r.statusCode != 200) {
    derivLastErr = 'Biquote HTTP ${r.statusCode}';
    throw Exception('Data Biquote gagal (HTTP ${r.statusCode})');
  }
  final j = jsonDecode(r.body);
  final bars = (j is Map ? j['bars'] : null) as List?;
  if (bars == null || bars.length < 2) {
    derivLastErr = 'Biquote: data kosong';
    throw Exception('Data Biquote kosong (cek kode simbol)');
  }
  final out = <Candle>[];
  for (final b in bars) {
    if (b is! Map) continue;
    final t = DateTime.tryParse('${b['openTime']}');
    final o = b['open'], h = b['high'], l = b['low'], c = b['close'];
    if (t == null || o is! num || h is! num || l is! num || c is! num) continue;
    final v = b['tickVolume'] ?? b['volume'] ?? 0;
    out.add(Candle(t.toLocal(), o.toDouble(), h.toDouble(), l.toDouble(), c.toDouble(), v is num ? v.toDouble() : 0));
  }
  out.sort((a, b) => a.t.compareTo(b.t)); // API menaruh candle berjalan di depan
  if (out.length < 2) throw Exception('Data Biquote tidak terbaca');
  return out;
}
