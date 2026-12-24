// Pengendali Observer: mengambil candle (fungsi fetch disuntikkan), membangun snapshot, mencatat log. Tanpa state global/statik: tiap instrumen punya
// peta sendiri (tidak ada kebocoran antar-instrumen). Bila dinonaktifkan: tidak ada fetch, tidak ada kalkulasi, tidak ada tulis log.
import 'package:flutter/foundation.dart';
import '../data.dart' show Candle, closedOnly;
import 'obs_fresh.dart';
import 'obs_log.dart';
import 'obs_snapshot.dart';
import 'obs_types.dart';

typedef ObsFetch = Future<List<Candle>> Function(String code, String iv);

enum ObsStatus { idle, loading, ready, empty, error, disabled }

const obsCodes = ['XAUUSD', 'BTCUSD'];

class ObsController extends ChangeNotifier {
  final ObsFetch fetch;
  final ObsLog? log;
  final ObsLog? logM5First, logM15Fallback; // pencatatan terpisah: OB terpilih berstatus M5 FIRST vs M15 FALLBACK (tidak dicampur)
  /// Jam disuntikkan agar kesegaran data dapat diuji.
  final DateTime Function() clock;
  ObsController({required this.fetch, this.log, this.logM5First, this.logM15Fallback, DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  bool enabled = true;
  bool useM1 = false;
  String code = 'XAUUSD';
  ObsParams params = const ObsParams();
  ObsStatus status = ObsStatus.idle;
  String? error;
  final Map<String, ObsData> _data = {};
  final Map<String, ObsSnapshot> _snap = {};
  final Map<String, List<ObsSetup>> _hist = {};
  final Map<String, DateTime> _fetchedAt = {};
  final Map<String, List<ObsSetup>> _hM5 = {}, _hM15 = {};

  ObsSnapshot? get snap => _snap[code];
  List<ObsSetup> get history => _hist[code] ?? const [];
  DateTime? get fetchedAt => _fetchedAt[code];
  List<ObsSetup> get histM5First => _hM5[code] ?? const [];
  List<ObsSetup> get histM15Fallback => _hM15[code] ?? const [];

  /// Kesegaran data instrumen aktif terhadap jam saat ini (null bila belum ada data).
  ObsFreshness? get freshness {
    final s = snap, f = fetchedAt;
    if (s == null || f == null) return null;
    return obsFreshness(code: code, lastT: s.lastT, fetchedAt: f, now: clock());
  }

  Future<List<Candle>> _tf(String c, String iv) async => closedOnly(await fetch(c, iv), iv, c);

  Future<void> load() async {
    if (!enabled) {
      status = ObsStatus.disabled;
      notifyListeners();
      return;
    }
    final c = code;
    status = ObsStatus.loading;
    error = null;
    notifyListeners();
    try {
      final r = await Future.wait([_tf(c, '60m'), _tf(c, '15m'), _tf(c, '5m')]);
      List<Candle>? m1;
      if (useM1) {
        try {
          m1 = await _tf(c, '1m');
        } catch (_) {
          m1 = null; // M1 opsional: kegagalan tidak menggagalkan observasi
        }
      }
      if (c != code || !enabled) return; // pengguna berpindah instrumen / menonaktifkan saat menunggu
      if (r[2].length < 60) {
        status = ObsStatus.empty;
        notifyListeners();
        return;
      }
      _data[c] = ObsData(c, r[0], r[1], r[2], m1: m1);
      _fetchedAt[c] = clock();
      await _recompute(c);
      status = ObsStatus.ready;
    } catch (e) {
      error = '$e'.replaceFirst('Exception: ', '');
      status = ObsStatus.error;
    }
    notifyListeners();
  }

  Future<void> _recompute(String c) async {
    final d = _data[c];
    if (d == null) return;
    final s = buildObsSnapshot(d, params);
    if (s == null) {
      _snap.remove(c);
      return;
    }
    _snap[c] = s;
    final l = log;
    _hist[c] = l == null ? ObsLog.merge(_hist[c] ?? const [], s.setups) : await l.record(c, s.setups);
    // OB yang dipilih hierarki dicatat di log TERPISAH menurut timeframe (M5 FIRST / M15 FALLBACK); hasilnya tidak pernah digabung.
    final ch = s.hier?.chosen;
    _hM5[c] = await _rec(logM5First, _hM5[c], c, ch != null && ch.tf == 'M5' ? [ch.setup] : const []);
    _hM15[c] = await _rec(logM15Fallback, _hM15[c], c, ch != null && ch.tf == 'M15' ? [ch.setup] : const []);
  }

  Future<List<ObsSetup>> _rec(ObsLog? l, List<ObsSetup>? cur, String c, List<ObsSetup> inc) async {
    if (l == null) return ObsLog.merge(cur ?? const [], inc);
    return inc.isEmpty ? await l.load(c) : await l.record(c, inc);
  }

  /// Pratinjau nilai slider (tanpa hitung ulang).
  void previewParams(ObsParams p) {
    params = p;
    notifyListeners();
  }

  /// Mengubah parameter eksperimen: hanya menghitung ulang dari candle yang sudah ada (tanpa fetch baru).
  Future<void> setParams(ObsParams p) async {
    params = p;
    if (!enabled || _data[code] == null) {
      notifyListeners();
      return;
    }
    try {
      await _recompute(code);
    } catch (e) {
      error = '$e';
      status = ObsStatus.error;
    }
    notifyListeners();
  }

  Future<void> setCode(String c) async {
    if (c == code) return;
    code = c;
    if (!enabled) {
      status = ObsStatus.disabled;
      notifyListeners();
      return;
    }
    if (_snap[c] != null) {
      status = ObsStatus.ready;
      notifyListeners();
    }
    await load();
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    if (!v) {
      status = ObsStatus.disabled;
      notifyListeners();
    } else {
      await load();
    }
  }
}
