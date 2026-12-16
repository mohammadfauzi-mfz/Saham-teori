import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'htf_trend.dart';

/// Pengambil candle CLOSE untuk TF sumber [tf] ('4h' | '60m' | '15m'). Diinjeksi agar dapat diuji tanpa jaringan.
typedef HtfFetch = Future<List<Candle>> Function(String code, String tf);

/// Arah struktur TF [tf] (+1 bullish, -1 bearish, 0 belum jelas; null = gagal) dari fungsi struktur yang sudah ada (htfTrendFor). Diinjeksi.
typedef HtfStructFetch = Future<int?> Function(String code, String tf);

/// Seleksi tampilan (TIDAK mengubah mesin): maksimal 1 garis bullish dan 1 bearish per TF sumber.
/// Kandidat utama = ACTIVE/TESTED (INVALID tidak pernah). Skor = kualitas + bonus kebaruan (0..15, dari posisi pivot ke-2).
/// BROKEN/WEAK hanya sebagai cadangan redup bila [showDim] dan tidak ada kandidat utama. [prefer] = id pilihan sebelumnya:
/// dipertahankan selama skornya tidak tertinggal lebih dari [hysteresis] poin (mencegah garis berganti-ganti tiap candle).
double tlScore(TrendLine l) => l.quality + 15.0 * (l.i2 / math.max(1, l.atIndex));

List<TrendLine> selectTrendLines(List<TrendLine> all, {bool showDim = false, Set<String> prefer = const {}, double hysteresis = 6}) {
  final tfs = <String>[];
  for (final l in all) {
    if (!tfs.contains(l.tf)) tfs.add(l.tf);
  }
  final out = <TrendLine>[];
  for (final tf in tfs) {
    for (final bull in [true, false]) {
      final c = all.where((l) => l.tf == tf && l.bull == bull && l.status != TlStatus.invalid).toList();
      var pool = c.where((l) => l.status == TlStatus.active || l.status == TlStatus.tested).toList();
      if (pool.isEmpty && showDim) pool = c;
      if (pool.isEmpty) continue;
      pool.sort((a, b) {
        final d = tlScore(b).compareTo(tlScore(a));
        return d != 0 ? d : b.i2.compareTo(a.i2);
      });
      var pick = pool.first;
      for (final l in pool) {
        if (prefer.contains(l.id) && tlScore(l) >= tlScore(pick) - hysteresis) {
          pick = l;
          break;
        }
      }
      out.add(pick);
    }
  }
  return out;
}

/// Penyimpan data HTF untuk Trend Line (hanya tampilan). Tanpa timer sendiri: dipanggil dari jalur refresh yang sudah ada.
/// - Ambil sekali, lalu perbarui HANYA saat candle HTF baru selesai close (atau data belum ada).
/// - Gagal fetch: data & garis terakhir yang valid dipertahankan, [stale] = true ("HTF tertahan").
/// - Ganti instrumen: seluruh data dibuang. Ganti TF grafik: data TF sumber yang sama dipakai ulang tanpa fetch ulang.
class HtfFeed {
  final HtfFetch fetch;
  final DateTime Function() now;
  final Duration retryGap;
  final HtfStructFetch? structFetch;
  /// Jeda panjang bila fetch berhasil tetapi data tidak berubah (mis. pasar tutup): H4/H1 15 menit, M15 5 menit.
  /// Berlaku setelah [quietAfter] fetch beruntun tanpa perubahan (toleransi keterlambatan server saat pasar aktif).
  final Duration Function(String tf) quietGap;
  final int quietAfter;
  HtfFeed(this.fetch,
      {DateTime Function()? now,
      this.retryGap = const Duration(seconds: 60),
      this.structFetch,
      Duration Function(String tf)? quietGap,
      this.quietAfter = 2})
      : now = now ?? DateTime.now,
        quietGap = quietGap ?? defaultQuietGap;

  static Duration defaultQuietGap(String tf) => tf == '15m' ? const Duration(minutes: 5) : const Duration(minutes: 15);

  /// Naik setiap kali data/struktur/status tertahan berubah (kunci memo tampilan; bukan pemicu fetch).
  int version = 0;
  final Map<String, int> _struct = {};
  int? structure(String tf) => _struct[tf];
  Set<String> get preferred => _pref;

  String? code;
  final Map<String, List<Candle>> _c = {};
  final Map<String, List<TrendLine>> _lines = {};
  final Map<String, bool> _stale = {};
  final Map<String, DateTime> _tried = {};
  final Map<String, DateTime> _quiet = {}; // tidak fetch sebelum waktu ini (data tidak berubah)
  final Map<String, int> _same = {}; // fetch beruntun berhasil tanpa perubahan
  final Set<String> _busy = {};
  int fetchCount = 0;

  List<Candle> candles(String tf) => _c[tf] ?? const [];
  bool stale(String tf) => _stale[tf] ?? false;
  bool anyStale(Iterable<String> tfs) => tfs.any(stale);

  /// Garis untuk TF-TF yang diminta (urutan TF dipertahankan).
  List<TrendLine> linesFor(Iterable<String> tfs) => [for (final t in tfs) ...(_lines[t] ?? const <TrendLine>[])];

  Set<String> _pref = {};

  /// Garis yang DITAMPILKAN untuk [tfs] (hasil seleksi di atas, dengan histeresis terhadap pilihan sebelumnya).
  List<TrendLine> display(Iterable<String> tfs, {bool showDim = false}) {
    final sel = selectTrendLines(linesFor(tfs), showDim: showDim, prefer: _pref);
    _pref = {for (final l in sel) l.id};
    return sel;
  }

  void reset([String? newCode]) {
    _pref = {};
    code = newCode;
    _c.clear();
    _lines.clear();
    _stale.clear();
    _struct.clear();
    version++;
    _tried.clear();
    _quiet.clear();
    _same.clear();
    _busy.clear();
  }

  /// true bila data TF perlu diambil: belum ada, atau candle HTF berikutnya sudah close. Kegagalan dibatasi [retryGap].
  bool due(String tf) {
    final q = _quiet[tf];
    if (q != null && now().isBefore(q)) return false;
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
          _same[tf] = 0;
          _quiet.remove(tf); // data berubah: kembali ke jadwal normal
          final sf = structFetch;
          if (sf != null) {
            try {
              final v = await sf(forCode, tf);
              if (code == forCode && v != null) _struct[tf] = v;
            } catch (_) {} // struktur gagal: pertahankan nilai terakhir (atau tidak tersedia)
          }
        }
        else {
          final n = (_same[tf] ?? 0) + 1;
          _same[tf] = n;
          if (n >= quietAfter) _quiet[tf] = now().add(quietGap(tf));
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
    if (changed) version++;
    return changed;
  }
}

/// Preferensi Trend Line HTF (disimpan lokal). Default pertama kali: mode H4 + H1, garis patah/lemah disembunyikan.
class HtfPrefs {
  static Future<({bool h4, bool h1, bool m15, bool dim})> load() async {
    final p = await SharedPreferences.getInstance();
    return (h4: p.getBool('htf_h4') ?? true, h1: p.getBool('htf_h1') ?? true, m15: p.getBool('htf_m15') ?? false, dim: p.getBool('htf_dim') ?? false);
  }

  static Future<void> save(bool h4, bool h1, bool m15, {bool dim = false}) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('htf_h4', h4);
    await p.setBool('htf_h1', h1);
    await p.setBool('htf_m15', m15);
    await p.setBool('htf_dim', dim);
  }
}
