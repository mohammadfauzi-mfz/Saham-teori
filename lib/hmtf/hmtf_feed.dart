// Hybrid MTF: pengambilan candle HANYA untuk tiga TF preset aktif, analisis lewat analyzeSmc existing (tanpa candle berjalan).
// Ganti simbol atau preset: seluruh data dibuang; hasil fetch yang terlambat diabaikan. Gagal fetch: data valid terakhir dipertahankan
// dan DITANDAI tertahan (stale); tanpa data = MENUNGGU DATA (engine tidak pernah menghasilkan entry).
import '../data.dart';
import '../smc.dart';
import 'hmtf_engine.dart';
import 'hmtf_types.dart';

class HmtfSource {
  final String tf;
  final List<Candle> raw, closed; // raw = hasil fetch; closed = tanpa candle berjalan (dasar SELURUH analisis)
  final Smc? smc;
  final DateTime fetchedAt;
  bool stale = false;
  HmtfSource(this.tf, this.raw, this.closed, this.smc, this.fetchedAt);
}

typedef HmtfFetch = Future<List<Candle>> Function(String code, String tf);

class HmtfFeed {
  final HmtfFetch fetch;
  final DateTime Function() now;
  final Duration retryGap;
  HmtfFeed(this.fetch, {DateTime Function()? now, this.retryGap = const Duration(seconds: 60)}) : now = now ?? DateTime.now;

  String? code;
  String? presetId;
  int version = 0; // naik setiap data berubah (kunci memo tampilan)
  int fetchCount = 0;
  final Map<String, HmtfSource> _src = {};
  final Map<String, DateTime> _tried = {};
  final Map<String, String> _err = {};
  final Set<String> _busy = {};

  HmtfSource? source(String tf) => _src[tf];
  String? error(String tf) => _src[tf] == null ? _err[tf] : null;
  bool get anyStale => _src.values.any((s) => s.stale);

  void reset(String c, String pid) {
    code = c;
    presetId = pid;
    _src.clear();
    _tried.clear();
    _err.clear();
    _busy.clear();
    version++;
  }

  bool due(String tf) {
    final n = now();
    final t = _tried[tf];
    final s = _src[tf];
    if (s == null) return t == null || n.difference(t) >= retryGap;
    if (t != null && n.difference(t) < retryGap) return false;
    if (!s.raw.last.t.add(ivDur(s.tf)).isAfter(n)) return true; // candle berjalan sudah selesai: ada candle baru
    return s.stale;
  }

  /// Muat TF milik [p] (dan HANYA itu) bila perlu. true bila ada perubahan.
  Future<bool> sync(String forCode, HmtfPreset p) async {
    if (code != forCode || presetId != p.id) reset(forCode, p.id);
    var changed = false;
    for (final tf in p.tfs.toSet()) {
      final bk = '$forCode|${p.id}|$tf';
      if (_busy.contains(bk) || !due(tf)) continue;
      _busy.add(bk);
      _tried[tf] = now();
      try {
        final raw = await fetch(forCode, tf);
        if (code != forCode || presetId != p.id) return changed; // simbol/preset berganti saat menunggu: buang hasil
        if (raw.length < 80) throw StateError('data TF ${tfLabelH(tf)} kurang');
        final closed = closedOnly(raw, tf, forCode); // candle berjalan tidak dipakai
        _src[tf] = HmtfSource(tf, raw, closed, analyzeSmc(closed, idx: !isForex(forCode)), now());
        _err.remove(tf);
        version++;
        changed = true;
      } catch (e) {
        if (code == forCode && presetId == p.id) _err[tf] = e.toString().split('\n').first;
        final old = _src[tf];
        if (old != null && !old.stale) {
          old.stale = true;
          version++;
          changed = true;
        }
      } finally {
        _busy.remove(bk);
      }
      fetchCount++;
    }
    return changed;
  }

  /// Masukan engine dari data feed saat ini. TF yang belum ada => daftar kosong/null => engine: MENUNGGU DATA.
  HmtfInput input(String forCode, HmtfPreset p, HmtfParams params) {
    if (code != forCode || presetId != p.id) return HmtfInput(forCode, p, params, const [], const [], const [], null, null, null);
    HmtfSource? s(String tf) => _src[tf];
    final b = s(p.biasTf), m = s(p.setupTf), e = s(p.entryTf);
    return HmtfInput(forCode, p, params, b?.closed ?? const [], m?.closed ?? const [], e?.closed ?? const [], b?.smc, m?.smc, e?.smc);
  }
}
