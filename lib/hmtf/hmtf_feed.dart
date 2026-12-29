// Hybrid MTF: pengambilan candle HANYA untuk tiga TF preset aktif, analisis lewat analyzeSmc existing (tanpa candle berjalan).
// Ganti simbol atau preset: seluruh data dibuang; hasil fetch yang terlambat diabaikan. Gagal fetch: data valid terakhir dipertahankan
// dan DITANDAI tertahan (stale). Stale dikenali ENGINE (HmtfInput.staleTfs): satu TF stale atau tanpa data = MENUNGGU DATA, tidak ada entry.
// Stale HANYA berarti pembaruan gagal; candle baru yang belum terbentuk pada TF tinggi bukan stale.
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
  /// Percobaan ulang otomatis TERBATAS: jeda naik dua kali lipat tiap kegagalan (retryGap, 2×, 4×, 8× ...) dan berhenti setelah [maxTries]
  /// kegagalan beruntun pada satu TF (mis. batas laju penyedia data). Sesudah itu hanya jalan lagi lewat [retryNow], ganti simbol/preset, atau toggle ulang.
  final int maxTries;
  HmtfFeed(this.fetch, {DateTime Function()? now, this.retryGap = const Duration(seconds: 60), this.maxTries = 5}) : now = now ?? DateTime.now;

  String? code;
  String? presetId;
  int version = 0; // naik setiap data berubah (kunci memo tampilan)
  int fetchCount = 0;
  final Map<String, HmtfSource> _src = {};
  final Map<String, DateTime> _tried = {};
  final Map<String, String> _err = {};
  final Set<String> _busy = {};
  final Map<String, int> _fails = {}; // kegagalan beruntun per TF

  HmtfSource? source(String tf) => _src[tf];
  String? error(String tf) => _src[tf] == null ? _err[tf] : null;
  bool get anyStale => _src.values.any((s) => s.stale);

  void reset(String c, String pid) {
    code = c;
    presetId = pid;
    _src.clear();
    _tried.clear();
    _err.clear();
    _fails.clear();
    _busy.clear();
    version++;
  }

  int fails(String tf) => _fails[tf] ?? 0;
  bool exhausted(String tf) => fails(tf) >= maxTries;
  /// Ada TF yang percobaan otomatisnya sudah habis dan masih tanpa data atau tertahan.
  bool anyExhausted(HmtfPreset p) => p.tfs.any((tf) => exhausted(tf) && (_src[tf] == null || _src[tf]!.stale));

  Duration gapFor(String tf) {
    final f = fails(tf);
    return f <= 1 ? retryGap : retryGap * (1 << (f - 1).clamp(0, 6));
  }

  bool due(String tf) {
    if (exhausted(tf)) return false;
    final n = now();
    final t = _tried[tf];
    final s = _src[tf];
    if (s == null) return t == null || n.difference(t) >= gapFor(tf);
    if (t != null && n.difference(t) < gapFor(tf)) return false;
    if (!s.raw.last.t.add(ivDur(s.tf)).isAfter(n)) return true; // candle berjalan sudah selesai: ada candle baru
    return s.stale;
  }

  /// Sisa waktu sampai percobaan otomatis berikutnya (null bila tidak ada yang menunggu percobaan ulang).
  Duration? nextRetryIn(HmtfPreset p) {
    Duration? best;
    final n = now();
    for (final tf in p.tfs.toSet()) {
      final s = _src[tf];
      if (_busy.contains('$code|$presetId|$tf') || exhausted(tf) || fails(tf) == 0 || (s != null && !s.stale)) continue;
      final t = _tried[tf];
      var left = t == null ? Duration.zero : gapFor(tf) - n.difference(t);
      if (left.isNegative) left = Duration.zero;
      if (best == null || left < best) best = left;
    }
    return best;
  }

  /// Teks status percobaan ulang untuk panel (null bila tidak ada kegagalan).
  String? retryText(HmtfPreset p) {
    final parts = <String>[];
    final n = now();
    for (final tf in p.tfs.toSet()) {
      final f = fails(tf);
      if (f == 0 || (_src[tf] != null && !_src[tf]!.stale)) continue;
      if (exhausted(tf)) {
        parts.add('${tfLabelH(tf)}: berhenti setelah $maxTries percobaan');
      } else {
        final t = _tried[tf];
        var left = t == null ? 0 : gapFor(tf).inSeconds - n.difference(t).inSeconds;
        if (left < 0) left = 0;
        parts.add('${tfLabelH(tf)}: percobaan $f/$maxTries gagal, otomatis ulang ±${left < 90 ? '$left dtk' : '${(left / 60).round()} mnt'}');
      }
    }
    return parts.isEmpty ? null : parts.join(' • ');
  }

  /// Reset hitungan gagal TF yang belum berhasil agar bisa dicoba lagi (tombol "Coba lagi").
  void retryNow(HmtfPreset p) {
    for (final tf in p.tfs.toSet()) {
      if (_src[tf] == null || _src[tf]!.stale) {
        _fails.remove(tf);
        _tried.remove(tf);
      }
    }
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
        _fails.remove(tf);
        version++;
        changed = true;
      } catch (e) {
        if (code == forCode && presetId == p.id) {
          _err[tf] = e.toString().split('\n').first;
          _fails[tf] = fails(tf) + 1;
        }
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
    final stale = p.tfs.toSet().where((tf) => _src[tf]?.stale == true).toList();
    return HmtfInput(forCode, p, params, b?.closed ?? const [], m?.closed ?? const [], e?.closed ?? const [], b?.smc, m?.smc, e?.smc, staleTfs: stale);
  }
}
