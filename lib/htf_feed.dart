import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'htf_trend.dart';

/// Pengambil candle CLOSE untuk TF sumber [tf] ('4h' | '60m' | '15m'). Diinjeksi agar dapat diuji tanpa jaringan.
typedef HtfFetch = Future<List<Candle>> Function(String code, String tf);

/// Penyimpan data HTF untuk Trend Line (hanya tampilan). Tanpa timer sendiri: dipanggil dari jalur refresh yang sudah ada.
/// - Ambil sekali, lalu perbarui HANYA saat candle HTF baru selesai close (atau data belum ada).
/// - Gagal fetch: data & garis terakhir yang valid dipertahankan, [stale] = true ("HTF tertahan").
/// - Ganti instrumen: seluruh data dibuang. Ganti TF grafik: data TF sumber yang sama dipakai ulang tanpa fetch ulang.
class HtfFeed {
  final HtfFetch fetch;
  final DateTime Function() now;
  final Duration retryGap;
  HtfFeed(this.fetch, {DateTime Function()? now, this.retryGap = const Duration(seconds: 60)}) : now = now ?? DateTime.now;

  String? code;
  final Map<String, List<Candle>> _c = {};
  final Map<String, List<TrendLine>> _lines = {};
  final Map<String, bool> _stale = {};
  final Map<String, DateTime> _tried = {};
  final Set<String> _busy = {};
  int fetchCount = 0;

  List<Candle> candles(String tf) => _c[tf] ?? const [];
  bool stale(String tf) => _stale[tf] ?? false;
  bool anyStale(Iterable<String> tfs) => tfs.any(stale);

  /// Garis untuk TF-TF yang diminta (urutan TF dipertahankan).
  List<TrendLine> linesFor(Iterable<String> tfs) => [for (final t in tfs) ...(_lines[t] ?? const <TrendLine>[])];

  void reset([String? newCode]) {
    code = newCode;
    _c.clear();
    _lines.clear();
    _stale.clear();
    _tried.clear();
    _busy.clear();
  }

  /// true bila data TF perlu diambil: belum ada, atau candle HTF berikutnya sudah close. Kegagalan dibatasi [retryGap].
  bool due(String tf) {
    final t = _tried[tf];
    if (t != null && now().difference(t) < retryGap) return false;
    final c = _c[tf];
    if (c == null || c.isEmpty) return true;
    return !c.last.t.add(ivDur(tf) * 2).isAfter(now());
  }

  /// Menyelaraskan data untuk [tfs]. Mengembalikan true bila ada garis yang berubah. Tidak pernah melempar.
  Future<bool> sync(String forCode, Iterable<String> tfs) async {
    if (code != forCode) reset(forCode);
    var changed = false;
    for (final tf in tfs) {
      if (_busy.contains(tf) || !due(tf)) continue;
      _busy.add(tf);
      _tried[tf] = now();
      try {
        final d = await fetch(forCode, tf);
        if (code != forCode) return changed; // instrumen berganti saat menunggu: buang hasil
        if (d.length < 40) throw StateError('data HTF kurang');
        final had = _c[tf];
        if (had == null || had.length != d.length || had.last.t != d.last.t || had.last.c != d.last.c) {
          _c[tf] = d;
          _lines[tf] = buildTrendLines(d, tf);
          changed = true;
        }
        if (_stale[tf] == true) changed = true;
        _stale[tf] = false;
      } catch (_) {
        if (code == forCode && (_c[tf]?.isNotEmpty ?? false)) {
          if (_stale[tf] != true) changed = true;
          _stale[tf] = true; // pertahankan garis terakhir yang valid
        }
      } finally {
        _busy.remove(tf);
      }
    }
    return changed;
  }
}

/// Preferensi toggle Trend Line HTF (disimpan lokal; default semua OFF).
class HtfPrefs {
  static Future<({bool h4, bool h1, bool m15})> load() async {
    final p = await SharedPreferences.getInstance();
    return (h4: p.getBool('htf_h4') ?? false, h1: p.getBool('htf_h1') ?? false, m15: p.getBool('htf_m15') ?? false);
  }

  static Future<void> save(bool h4, bool h1, bool m15) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('htf_h4', h4);
    await p.setBool('htf_h1', h1);
    await p.setBool('htf_m15', m15);
  }
}
