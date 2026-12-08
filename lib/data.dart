import 'dart:convert';
import 'package:http/http.dart' as http;
import 'biquote.dart';
import 'deriv.dart';
import 'store.dart';

class Candle {
  final DateTime t;
  final double o, h, l, c, v;
  Candle(this.t, this.o, this.h, this.l, this.c, this.v);
}

/// Durasi satu candle untuk interval [iv].
Duration ivDur(String iv) {
  switch (iv) {
    case '1m':
      return const Duration(minutes: 1);
    case '5m':
      return const Duration(minutes: 5);
    case '15m':
      return const Duration(minutes: 15);
    case '30m':
      return const Duration(minutes: 30);
    case '60m':
    case '1h':
      return const Duration(hours: 1);
    case '4h':
      return const Duration(hours: 4);
    case '1wk':
      return const Duration(days: 7);
    default:
      return const Duration(days: 1);
  }
}

/// Buang candle terakhir bila MASIH BERJALAN (belum close). Fondasi analisis (indikator, swing, struktur, zona, skor)
/// memakai candle close saja; harga live hanya untuk kedekatan/zona/SL-TP. Saham IDX 1d/1wk: dibiarkan (data harian dianggap final).
List<Candle> closedOnly(List<Candle> d, String iv, String code) {
  if (d.length < 2) return d;
  if ((iv == '1d' || iv == '1wk') && !isForex(code)) return d;
  final last = d.last;
  if (last.t.add(ivDur(iv)).isAfter(DateTime.now())) return d.sublist(0, d.length - 1);
  return d;
}

/// true saat timeframe intraday aktif: tanggal ditampilkan beserta jam (diatur oleh halaman Analisis).
bool intradayFmt = false;

String fd(DateTime t) {
  final dd =
      '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${(t.year % 100).toString().padLeft(2, '0')}';
  if (!intradayFmt) return dd;
  return '${dd.substring(0, 5)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// [kode Yahoo, label, range data]. Batas Yahoo: 1m maks 7 hari, 5-30m maks 60 hari, 60m maks 730 hari.
const tfList = [
  ['1m', '1 mnt', '5d'],
  ['5m', '5 mnt', '30d'],
  ['15m', '15 mnt', '60d'],
  ['30m', '30 mnt', '60d'],
  ['60m', '1 jam', '6mo'],
  ['4h', '4 jam', '1y'],
  ['1d', 'Harian', '2y'],
  ['1wk', 'Mingguan', '5y'],
];
String rangeFor(String iv) => tfList.firstWhere((e) => e[0] == iv, orElse: () => tfList[5])[2];
String tfLabel(String iv) => tfList.firstWhere((e) => e[0] == iv, orElse: () => tfList[5])[1];
bool isIntraday(String iv) => iv.endsWith('m') || iv == '4h';

const popular = [
  'BBCA', 'BBRI', 'BMRI', 'BBNI', 'TLKM', 'ASII', 'UNVR', 'ICBP', 'INDF', 'KLBF',
  'ADRO', 'ANTM', 'MDKA', 'GOTO', 'BRIS', 'CPIN', 'EXCL', 'INKP', 'ITMG', 'PGAS',
  'PTBA', 'SMGR', 'TOWR', 'UNTR', 'AMRT', 'ACES', 'ARTO', 'BUKA', 'EMTK', 'HRUM',
  'INCO', 'JSMR', 'MAPI', 'MEDC', 'MIKA', 'SIDO', 'TPIA', 'TBIG', 'AKRA', 'BRPT',
  'ESSA', 'MBMA', 'NCKL', 'AMMN', 'CTRA', 'PGEO',
];

const forexPairs = [
  'EURUSD', 'GBPUSD', 'USDJPY', 'AUDUSD', 'USDCAD', 'USDCHF', 'NZDUSD',
  'EURJPY', 'GBPJPY', 'EURGBP', 'AUDJPY', 'XAUUSD', 'USDIDR',
];
const _ccy = {'USD', 'EUR', 'GBP', 'JPY', 'AUD', 'NZD', 'CAD', 'CHF', 'IDR', 'SGD', 'CNY', 'HKD', 'MYR'};
bool _isPair(String c) => c.length == 6 && _ccy.contains(c.substring(0, 3)) && _ccy.contains(c.substring(3));

/// Pair mata uang atau emas/perak (bukan saham IDX).
bool isForex(String c) => isDeriv(c) || isCrypto(c) || c == 'XAUUSD' || c == 'XAGUSD' || c.endsWith('=X') || _isPair(c);

/// Kripto dari Deriv (BTCUSD = simbol Deriv cryBTCUSD). Dianalisis seperti forex tetapi pasar buka 24/7.
bool isCrypto(String c) => c == 'BTCUSD';

/// Forex/emas yang punya sesi (London/NY/Tokyo), akhir pekan tutup, rollover. Bukan Deriv sintetis dan bukan kripto.
bool hasFxSessions(String c) => isForex(c) && !isDeriv(c) && !isCrypto(c);

String yahooSym(String code) {
  if (code.startsWith('^') || code.contains('=') || code == 'DX-Y.NYB') return code;
  if (code == 'XAUUSD') return 'GC=F';
  if (code == 'XAGUSD') return 'SI=F';
  if (_isPair(code)) return '$code=X';
  return '$code.JK';
}

/// Jumlah desimal harga untuk tampilan.
int decFor(String code) {
  if (!isForex(code)) return 0;
  if (isDeriv(code)) return derivDec[code] ?? 3;
  if (code.contains('JPY')) return 3;
  if (code.startsWith('XAU') || code.startsWith('XAG') || code.contains('IDR') || isCrypto(code)) return 2;
  return 5;
}

double pipSize(String code) => isDeriv(code) || isCrypto(code)
    ? 1.0
    : code.contains('JPY') ? 0.01 : (code.startsWith('XAU') ? 0.1 : (code.contains('IDR') ? 1.0 : 0.0001));

double contractSize(String code) => isCrypto(code) ? 1 : (code.startsWith('XAU') ? 100 : 100000); // BTC: 1 lot = 1 BTC (cek di broker)

/// Nilai 1 unit mata uang kuotasi dalam USD (untuk konversi nilai pip). null jika gagal.
Future<double?> usdPerQuote(String code, double price) async {
  if (isDeriv(code) || isCrypto(code) || code.startsWith('XAU') || code.startsWith('XAG')) return 1;
  final s = code.replaceAll('=X', '');
  if (s.length < 6) return null;
  final base = s.substring(0, 3), quote = s.substring(3, 6);
  if (quote == 'USD') return 1;
  if (base == 'USD') return price > 0 ? 1 / price : null;
  try {
    final c = await fetchCandles('USD$quote', range: '5d');
    if (c.isNotEmpty && c.last.c > 0) return 1 / c.last.c;
  } catch (_) {}
  try {
    final c = await fetchCandles('${quote}USD', range: '5d');
    if (c.isNotEmpty) return c.last.c;
  } catch (_) {}
  return null;
}

/// Offset zona waktu server broker (jam dari UTC) untuk batas candle H4. GMT+2 = musim dingin
/// (kebanyakan broker MT5); ganti 3 saat musim panas/DST AS.
const h4ServerOffsetHours = 2;

/// Yahoo tidak punya interval 4 jam: susun dari candle 1 jam.
List<Candle> aggregate4h(List<Candle> h) {
  final out = <Candle>[];
  int? cur;
  for (final c in h) {
    final b = (c.t.millisecondsSinceEpoch ~/ 1000 + h4ServerOffsetHours * 3600) ~/ 14400;
    if (cur == b && out.isNotEmpty) {
      final p = out.last;
      out[out.length - 1] = Candle(p.t, p.o, c.h > p.h ? c.h : p.h, c.l < p.l ? c.l : p.l, c.c, p.v + c.v);
    } else {
      cur = b;
      out.add(Candle(
          DateTime.fromMillisecondsSinceEpoch((b * 14400 - h4ServerOffsetHours * 3600) * 1000), c.o, c.h, c.l, c.c, c.v));
    }
  }
  return out;
}

/// Sumber data terakhir yang dipakai per instrumen ('Deriv' atau 'Yahoo'), untuk ditampilkan di layar.
final dataSrc = <String, String>{};

const _frxOk = {
  'EURUSD', 'GBPUSD', 'USDJPY', 'AUDUSD', 'USDCAD', 'USDCHF', 'NZDUSD', 'EURJPY', 'GBPJPY', 'EURGBP', 'AUDJPY',
  'EURAUD', 'EURCAD', 'EURCHF', 'GBPAUD', 'GBPCAD', 'GBPCHF', 'AUDCAD', 'AUDCHF', 'AUDNZD', 'CADJPY', 'CHFJPY',
  'NZDJPY', 'XAUUSD', 'XAGUSD', 'BTCUSD',
};

/// Simbol Deriv: forex/emas = frx<KODE>, kripto = cry<KODE>.
String derivSymFor(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';
DateTime? _frxDownUntil;

/// True di isolate latar belakang (notifikasi): forex/emas TIDAK boleh jatuh ke Yahoo (futures ±30 poin dari spot), lebih baik tidak ada notifikasi daripada angka salah.
bool bgStrict = false;
/// Pesan kegagalan Deriv terakhir (untuk ditampilkan saat data tertahan).
String derivLastErr = '';

/// Forex & emas: sumber utama Deriv (harga spot hampir real-time, mirip MT5). Yahoo hanya cadangan:
/// untuk emas Yahoo memakai futures GC=F yang harganya berbeda ±30 poin dari spot dan tertunda.
final _fcCache = <String, List<Object>>{}; // kunci -> [waktu, candle]
final _fcInflight = <String, Future<List<Candle>>>{};
Duration _fcTtl(String iv) => (iv == '1m' || iv == '5m') ? const Duration(seconds: 4) : (iv == '15m' || iv == '30m' ? const Duration(seconds: 8) : const Duration(seconds: 30));

/// Pengambilan candle dengan cache pendek per proses (menghemat permintaan berulang dari tab/layanan yang sama),
/// permintaan identik yang bersamaan digabung, dan bila gagal memakai data terakhir yang masih < 3 menit.
Future<List<Candle>> fetchCandles(String code, {String range = '2y', String interval = '1d', bool strict = false}) async {
  final key = '$code|$range|$interval|$strict|$bgStrict|${Settings.fxSource}|${Settings.pxOff[code]}';
  final h = _fcCache[key];
  final now = DateTime.now();
  if (h != null && now.difference(h[0] as DateTime) < _fcTtl(interval)) return List<Candle>.of(h[1] as List<Candle>);
  final fl = _fcInflight[key];
  if (fl != null) return List<Candle>.of(await fl);
  final f = _fetchCandlesRaw(code, range: range, interval: interval, strict: strict);
  _fcInflight[key] = f;
  try {
    final r = await f;
    _fcCache[key] = [DateTime.now(), r];
    if (_fcCache.length > 60) _fcCache.remove(_fcCache.keys.first);
    return List<Candle>.of(r);
  } catch (e) {
    // jalur latar belakang (notifikasi): data lama dianggap stale -> gagal, dicoba lagi di pindai berikutnya
    if (!bgStrict && h != null && now.difference(h[0] as DateTime) < const Duration(minutes: 3)) return List<Candle>.of(h[1] as List<Candle>);
    rethrow;
  } finally {
    _fcInflight.remove(key);
  }
}

Future<List<Candle>> _fetchCandlesRaw(String code, {String range = '2y', String interval = '1d', bool strict = false}) async {
  final r = await _fetchCandles0(code, range: range, interval: interval, strict: strict);
  final off = Settings.pxOff[code];
  if (off == null || off == 0 || isDeriv(code) || !isForex(code)) return r;
  // selaraskan dengan harga broker (selisih tetap): geser seluruh candle
  return [for (final c in r) Candle(c.t, c.o + off, c.h + off, c.l + off, c.c + off, c.v)];
}

Future<List<Candle>> _fetchCandles0(String code, {String range = '2y', String interval = '1d', bool strict = false}) async {
  if (isDeriv(code)) {
    dataSrc[code] = 'Deriv';
    return fetchDeriv(code, range: range, interval: interval);
  }
  // Forex/emas yang tersedia di Deriv: tidak pernah jatuh ke Yahoo (data Yahoo telat/berbeda -> analisis salah). Lebih baik gagal.
  // Kripto: hanya dari Deriv (tidak ada cadangan Yahoo), apa pun pilihan sumber data.
  // Biquote (pilihan pengguna): forex/emas/BTCUSD dari biquote.io tanpa cadangan ke sumber lain (agar data tidak tercampur)
  if (Settings.fxSource == 'biquote' && _frxOk.contains(code) && biquoteSupports(interval)) {
    dataSrc[code] = 'Biquote';
    return fetchBiquote(code, interval: interval, big: range == rangeFor(interval));
  }
  final st = strict || bgStrict || isCrypto(code) || (Settings.fxSource != 'yahoo' && _frxOk.contains(code));
  if ((Settings.fxSource != 'yahoo' || isCrypto(code)) &&
      _frxOk.contains(code) &&
      (st || _frxDownUntil == null || DateTime.now().isAfter(_frxDownUntil!))) {
    try {
      final sym = derivSymFor(code);
      // muat penuh bila ini pemuatan utama (range = bawaan timeframe), ringkas bila hanya menyegarkan candle terbaru
      final big = range == rangeFor(interval);
      final cnt = interval == '1wk' ? 1500 : (big ? (interval == '1d' ? 1000 : 1500) : 120);
      // H4 forex disusun dari H1 (batas MT5, +2 jam); kripto memakai H4 asli Deriv (batas UTC)
      final r = interval == '4h' && !isCrypto(code)
          ? aggregate4h(await fetchDeriv(sym, range: range, interval: '60m', count: cnt))
          : await fetchDeriv(sym, range: range, interval: interval, count: cnt);
      if (r.length >= 2) {
        dataSrc[code] = 'Deriv';
        return r;
      }
      if (st) throw Exception('Data Deriv terlalu sedikit');
    } catch (e) {
      derivLastErr = '$e'.replaceFirst('Exception: ', '');
      _frxDownUntil = DateTime.now().add(const Duration(seconds: 45)); // jangan menunggu timeout terus-menerus; coba lagi sebentar lagi
      if (st) rethrow; // pemanggil ingin tetap di Deriv: jangan jatuh ke Yahoo
    }
  }
  dataSrc[code] = 'Yahoo';
  if (interval == '4h') return aggregate4h(await _fetchRaw(code, range: range, interval: '60m'));
  return _fetchRaw(code, range: range, interval: interval);
}

Future<List<Candle>> _fetchRaw(String code,
    {String range = '2y', String interval = '1d'}) async {
  final sym = yahooSym(code);
  final url = Uri.parse(
      'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(sym)}?range=$range&interval=$interval');
  final r = await http.get(url, headers: {'User-Agent': 'Mozilla/5.0'});
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode} (cek kode saham)');
  final j = jsonDecode(r.body);
  final res = j['chart']['result'];
  if (res == null || res.isEmpty) throw Exception('Data tidak ditemukan');
  final ts = res[0]['timestamp'] as List;
  final q = res[0]['indicators']['quote'][0];
  final o = q['open'] as List, h = q['high'] as List, l = q['low'] as List;
  final c = q['close'] as List, v = q['volume'] as List;
  final out = <Candle>[];
  for (var i = 0; i < ts.length; i++) {
    if (o[i] == null || h[i] == null || l[i] == null || c[i] == null) continue;
    out.add(Candle(
        DateTime.fromMillisecondsSinceEpoch((ts[i] as int) * 1000),
        (o[i] as num).toDouble(),
        (h[i] as num).toDouble(),
        (l[i] as num).toDouble(),
        (c[i] as num).toDouble(),
        ((v[i] ?? 0) as num).toDouble()));
  }
  return out;
}

/// Fraksi harga bursa IDX.
double idxTick(double p) => p < 200 ? 1 : (p < 500 ? 2 : (p < 2000 ? 5 : (p < 5000 ? 10 : 25)));
double idxRound(double p, {int dir = 0}) {
  final t = idxTick(p), q = p / t;
  return (dir < 0 ? q.floor() : (dir > 0 ? q.ceil() : q.round())) * t;
}
