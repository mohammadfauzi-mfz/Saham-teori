import 'dart:async';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'mtf.dart';
import 'near.dart';
import 'notiflog.dart';
import 'ob_config.dart';
import 'ob_confirm.dart';
import 'ob_fib.dart';
import 'ob_strength.dart';
import 'smc.dart';

/// Notifikasi OB Strength, tiga tahap (SEMUA BUKAN sinyal BUY/SELL otomatis):
///  A  OB KUAT TERDETEKSI  : OB pertama kali HIGH dari input final (daftar pantauan).
///  B  OB ENTRY SETUP      : harga masuk/dekat zona OB HIGH aktif; MENUNGGU KONFIRMASI.
///  C  OB ENTRY CONFIRMED  : struktur + displacement + candle tindak lanjut di TF entry (candle close).
/// Satu tahap per OB per pemindaian. Dedup: kunci stabil (waktu candle), hysteresis, ID deterministik, klaim sebelum kirim.
/// [check] TIDAK PERNAH melempar error ke pemanggil (AutoScan): semua error, timeout, data kosong ditangani di sini.
class ObAlert {
  // ---- titik sambung (default = nyata; tes menggantinya) ----
  static Future<SharedPreferences> Function() prefs = SharedPreferences.getInstance;
  static Future<void> Function(int id, String title, String body, bool high) sender = _send;
  static Future<List<Candle>?> Function(String code, String iv) entryFetch = _entryFetch;
  static List<SmcBreak> Function(String code, List<Candle> entry) entryBreaks = _entryBreaks;
  static Future<ObHtf> Function(String code, String iv, bool bull) htfRel = _htfRel;
  static Smc? Function(String code, String iv, List<Candle> d) analyze = _analyze;
  static Future<double> Function() nearLim = NearGate.lim;
  static int Function() nowMs = () => DateTime.now().millisecondsSinceEpoch;

  static const stateKey = 'ob_state';
  static Future<void> _tail = Future<void>.value();
  /// Kunci OB aktif pada pemeriksaan yang sedang berjalan: tidak boleh dihapus oleh pembersihan catatan.
  static Set<String> _keep = <String>{};

  /// Untuk tes: ukuran cache SMC dan pengosongan semua cache.
  static int get smcCacheSize => _cache.length;
  static void clearCaches() {
    _cache.clear();
    _entryCache.clear();
    _keep = <String>{};
  }

  /// Satu pemeriksaan untuk satu instrumen/TF. [d] = candle close; [recent] = termasuk candle berjalan (untuk harga kini).
  static Future<void> check(String code, String iv, List<Candle> d, {List<Candle>? recent}) async {
    final prev = _tail;
    final done = Completer<void>();
    _tail = done.future; // serialisasi dalam satu isolate: dua pemeriksaan tidak berjalan bersamaan
    final tok = _Tok();
    try {
      await (() async {
        try {
          await prev;
        } catch (_) {}
        await _run(code, iv, d, recent, tok);
      })()
          .timeout(Duration(milliseconds: ObConfig.timeoutMs));
    } catch (_) {
      tok.dead = true; // pekerjaan yang masih berjalan tidak boleh lagi menulis/mengirim
    } finally {
      if (!done.isCompleted) done.complete();
    }
  }

  static Future<void> _run(String code, String iv, List<Candle> d, List<Candle>? recent, _Tok tok) async {
    try {
      // hanya candle yang benar-benar sudah selesai (termasuk saham IDX harian/mingguan)
      d = obClosedOnly(d, iv, code, DateTime.fromMillisecondsSinceEpoch(nowMs()));
      if (d.length < 100) return;
      final sm = analyze(code, iv, d);
      if (sm == null) return;
      final obs = [
        for (final z in sm.obs)
          if (z.kind == 'OB' && (z.status == ZStatus.fresh || z.status == ZStatus.touched || z.status == ZStatus.partial)) z
      ];
      if (obs.isEmpty) return;
      _keep = {
        for (final z in obs)
          if (obId(code, iv, d, z) != null) obId(code, iv, d, z)!
      };
      final lp = (recent != null && recent.isNotEmpty) ? recent.last.c : d.last.c;
      final lim = await nearLim();
      final plan = obPlanOf(d, sm);
      final htfC = <bool, ObHtf>{};
      List<Candle>? ent;
      List<SmcBreak>? entBr;
      var entryTried = false;
      for (final z in obs) {
        if (tok.dead) return;
        final id = obId(code, iv, d, z);
        if (id == null) continue;
        final b = obBreakOf(sm, z);
        final fib = obFibGate(d, plan, z);
        ObHtf htf;
        if (htfC.containsKey(z.bull)) {
          htf = htfC[z.bull]!;
        } else {
          try {
            htf = await htfRel(code, iv, z.bull);
          } catch (_) {
            htf = ObHtf.unavailable;
          }
          htfC[z.bull] = htf;
        }
        final sc = scoreOb(d, z, b, htf: htf, fib: fib);
        final st = await _stageOf(id);
        // OB aktif yang masih terlihat: perbarui waktu terakhir terlihat agar catatan dedup tidak kedaluwarsa selama OB hidup
        if (st.stage.isNotEmpty && nowMs() - st.t > ObConfig.dedupTouchHours * 3600 * 1000) await _mark(id, st.stage, st.hi, tok);
        final wasHigh = st.hi;
        final isHigh = sc.category == 'HIGH' || (wasHigh && stillHigh(sc));
        if (!isHigh) {
          if (wasHigh) await _mark(id, st.stage, false, tok);
          continue;
        }
        if (st.stage == 'C') continue;
        // Urutan wajib A -> B -> C, satu tahap per pemindaian: A tidak pernah langsung menjadi C.
        if (st.stage.isEmpty) {
          await _fire(id, 'A', _title('A', code, iv), bodyA(code, z, sc), tok);
          continue;
        }
        if (st.stage == 'A') {
          if (NearGate.near(lp, z.lo, z.hi, sm.atr, lim)) await _fire(id, 'B', _title('B', code, iv), bodyB(code, z, sc), tok);
          continue;
        }
        // tahap sebelumnya sudah B: baru C yang boleh dievaluasi
        final lv = ltfFor(iv);
        if (lv == null) continue;
        if (!entryTried) {
          entryTried = true;
          try {
            final raw = await _entryCached(code, iv);
            if (raw != null && raw.isNotEmpty) {
              // maksimal N candle terakhir; analyzeSmc dan evalObConfirm memakai DAFTAR YANG SAMA (indeks konsisten)
              ent = raw.length > ObConfig.entryMaxCandles ? raw.sublist(raw.length - ObConfig.entryMaxCandles) : raw;
              entBr = entryBreaks(code, ent);
            }
          } catch (_) {
            ent = null;
            entBr = null;
          }
        }
        final e = ent, eb = entBr;
        if (e == null || eb == null) continue;
        if (!obWindowCoversTouch(d, z, iv, e)) continue; // sentuhan pertama di luar jendela: tidak dievaluasi
        ObConfirm cf;
        try {
          cf = evalObConfirm(e, eb,
              bull: z.bull,
              zLo: z.lo,
              zHi: z.hi,
              since: d[z.brk].t.add(ivDur(iv)),
              obValid: z.status != ZStatus.invalidated && z.status != ZStatus.expired,
              candleDur: ivDur(lv),
              now: DateTime.fromMillisecondsSinceEpoch(nowMs()),
              maxAge: Duration(minutes: ObConfig.confirmMaxAgeMinutes));
        } catch (_) {
          cf = const ObConfirm(ObConfirmState.noData, 'galat evaluasi');
        }
        if (cf.confirmed) await _fire(id, 'C', _title('C', code, iv), bodyC(code, iv, z, sc), tok);
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------- teks (tidak memuat BUY/SELL)
  static String _f(double v) => v.toStringAsFixed(v.abs() >= 100 ? 2 : 4);
  static String _dir(SmcZone z) => z.bull ? 'bullish' : 'bearish';

  static String _title(String stage, String code, String iv) {
    final tf = tfLabel(iv);
    switch (stage) {
      case 'A':
        return '🔎 OB KUAT TERDETEKSI • $code $tf';
      case 'B':
        return '⏳ OB ENTRY SETUP • $code $tf • MENUNGGU KONFIRMASI';
      default:
        return '✅ OB ENTRY CONFIRMED • $code $tf';
    }
  }

  static String _why(ObScore sc) =>
      'Terpenuhi: ${sc.supporting.map((f) => f.name).join(', ')}${sc.unmet.isEmpty ? '' : ' • Belum: ${sc.unmet.map((f) => f.name).join(', ')}'}';

  static String bodyA(String code, SmcZone z, ObScore sc) =>
      'OB ${_dir(z)} ${_f(z.lo)}–${_f(z.hi)} • ${sc.label}. ${_why(sc)}. '
      'Ini daftar pantauan, bukan sinyal entry otomatis. Skor = karakteristik OB (konfigurasi awal, belum tervalidasi), bukan probabilitas.';

  static String bodyB(String code, SmcZone z, ObScore sc) =>
      'Harga masuk/dekat OB ${_dir(z)} ${_f(z.lo)}–${_f(z.hi)} (${sc.label}). Belum ada konfirmasi struktur di TF entry; menyentuh OB bukan konfirmasi.';

  static String bodyC(String code, String iv, SmcZone z, ObScore sc) =>
      'OB ${_dir(z)} ${_f(z.lo)}–${_f(z.hi)} • TF entry ${tfLabel(ltfFor(iv) ?? iv)}: struktur berubah searah OB + displacement + candle tindak lanjut close. '
      'Ini konfirmasi struktur, bukan jaminan hasil; keputusan tetap di Anda.';

  // ---------------------------------------------------------------- status & dedup
  static int _fnv(String s) {
    var h = 0x811c9dc5;
    for (final u in s.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  /// ID notifikasi deterministik (kunci OB + tahap), dalam rentang int32 dan jauh dari ID lain aplikasi.
  static int notifId(String id, String stage) => 1000000000 + (_fnv('$id#$stage') % 900000000);

  static int _rank(String s) => s == 'A' ? 1 : (s == 'B' ? 2 : (s == 'C' ? 3 : 0));

  static Map<String, dynamic> _decode(SharedPreferences p) {
    Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(p.getString(stateKey) ?? '{}') as Map);
    } catch (_) {
      return <String, dynamic>{};
    }
    _prune(m);
    return m;
  }

  /// Pembersihan catatan dedup: (1) kedaluwarsa TTL, (2) bila melebihi batas jumlah, hapus yang paling lama tidak terlihat.
  /// Kunci OB aktif (_keep) tidak pernah dihapus.
  static void _prune(Map<String, dynamic> m) {
    final now = nowMs();
    final ttl = ObConfig.dedupTtlHours * 3600 * 1000;
    m.removeWhere((k, v) => v is! Map || (!_keep.contains(k) && now - ((v['t'] as num?) ?? 0) > ttl));
    if (m.length > ObConfig.maxRecords) {
      int ts(String k) => (((m[k] as Map)['t'] as num?) ?? 0).toInt();
      final grace = ObConfig.activeGraceHours * 3600 * 1000;
      final cand = [
        for (final k in m.keys)
          if (!_keep.contains(k) && now - ts(k) > grace) k // catatan yang masih segar = OB aktif: batas jumlah bersifat lunak
      ]..sort((a, b) => ts(a).compareTo(ts(b)));
      var over = m.length - ObConfig.maxRecords;
      for (final k in cand) {
        if (over <= 0) break;
        m.remove(k);
        over--;
      }
    }
  }

  static Future<_St> _stageOf(String id) async {
    try {
      final p = await prefs();
      await p.reload();
      final v = _decode(p)[id];
      if (v is Map) return _St((v['s'] as String?) ?? '', v['hi'] == true, ((v['t'] as num?) ?? 0).toInt());
    } catch (_) {}
    return _St('', false, 0);
  }

  /// Peta kunci OB -> tahap terakhir ('A' | 'B' | 'C') untuk tampilan. Galat = kosong.
  static Future<Map<String, String>> stages() async {
    try {
      final p = await prefs();
      await p.reload();
      return {
        for (final e in _decode(p).entries)
          if (e.value is Map) e.key: ((e.value as Map)['s'] as String?) ?? ''
      };
    } catch (_) {
      return <String, String>{};
    }
  }

  static Future<void> _mark(String id, String stage, bool hi, _Tok tok) async {
    if (tok.dead) return;
    try {
      final p = await prefs();
      await p.reload();
      final m = _decode(p);
      m[id] = {'s': stage, 't': nowMs(), 'hi': hi};
      await p.setString(stateKey, jsonEncode(m));
    } catch (_) {}
  }

  /// Klaim dulu (tulis status), baru kirim; kirim gagal = klaim dibatalkan agar dicoba lagi. Penyimpanan gagal = tidak mengirim
  /// (tanpa dedup, notifikasi akan berulang setiap pemindaian).
  static Future<void> _fire(String id, String stage, String title, String body, _Tok tok) async {
    if (tok.dead) return;
    Map<String, dynamic> m = <String, dynamic>{};
    SharedPreferences? p;
    Object? before;
    try {
      final pp = await prefs();
      p = pp;
      await pp.reload();
      m = _decode(pp);
      final cur = m[id];
      if (cur is Map && _rank((cur['s'] as String?) ?? '') >= _rank(stage)) return; // isolate lain sudah mengirim
      before = cur;
      m[id] = {'s': stage, 't': nowMs(), 'hi': true};
      if (tok.dead) return;
      await pp.setString(stateKey, jsonEncode(m));
    } catch (_) {
      return;
    }
    try {
      if (tok.dead) throw StateError('dibatalkan');
      await sender(notifId(id, stage), title, body, stage != 'A');
    } catch (_) {
      try {
        if (before == null) {
          m.remove(id);
        } else {
          m[id] = before;
        }
        await p!.setString(stateKey, jsonEncode(m));
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------- implementasi nyata
  static final _np = FlutterLocalNotificationsPlugin();
  static final _cache = <String, List<Object?>>{};

  static Future<void> _send(int id, String title, String body, bool high) async {
    await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await NotifLog.show(
        _np,
        id,
        title,
        body,
        NotificationDetails(
            android: AndroidNotificationDetails(high ? 'ob_setup' : 'ob_watch', high ? 'OB setup & konfirmasi' : 'OB kuat (pantauan)',
                channelDescription: 'Notifikasi OB Strength. Bukan sinyal entry otomatis.',
                importance: high ? Importance.high : Importance.defaultImportance,
                priority: high ? Priority.high : Priority.defaultPriority)));
  }

  static final _entryCache = <String, List<Object?>>{}; // kunci -> [waktu ms, candle]

  /// Cache hasil SMC maksimal ObConfig.cacheMaxEntries (yang paling lama tidak dipakai dihapus). Cache hanya mempercepat:
  /// entri yang terhapus dihitung ulang dari data yang sama dan menghasilkan hasil yang sama.
  static Smc? _analyze(String code, String iv, List<Candle> d) {
    final key = '$code|$iv';
    final stamp = obFingerprint(d); // seluruh OHLC + waktu, bukan hanya panjang/waktu terakhir
    final c = _cache.remove(key);
    if (c != null && c[0] == stamp) {
      _cache[key] = c; // pakai terakhir = paling baru
      return c[1] as Smc?;
    }
    final sm = analyzeSmc(d, idx: !isForex(code));
    _cache[key] = [stamp, sm];
    while (_cache.length > ObConfig.cacheMaxEntries) {
      _cache.remove(_cache.keys.first);
    }
    return sm;
  }

  /// Candle TF entry dengan cache ObConfig.entryCacheSec detik per instrumen+TF: beberapa OB/pemindaian berurutan tidak mengambil ulang.
  /// Kegagalan tidak disimpan di cache.
  static Future<List<Candle>?> _entryCached(String code, String iv) async {
    final key = '$code|${ltfFor(iv) ?? iv}';
    final now = nowMs();
    final h = _entryCache[key];
    if (h != null) {
      final age = now - (h[0] as int);
      if (age >= 0 && age < ObConfig.entryCacheSec * 1000) return h[1] as List<Candle>;
    }
    final e = await entryFetch(code, iv);
    if (e != null && e.isNotEmpty) {
      _entryCache.remove(key);
      _entryCache[key] = [now, e];
      while (_entryCache.length > ObConfig.cacheMaxEntries) {
        _entryCache.remove(_entryCache.keys.first);
      }
    }
    return e;
  }

  static Future<List<Candle>?> _entryFetch(String code, String iv) async {
    final lv = ltfFor(iv);
    if (lv == null) return null;
    final all = await fetchCandles(code, range: rangeFor(lv), interval: lv);
    return closedOnly(all, lv, code);
  }

  static List<SmcBreak> _entryBreaks(String code, List<Candle> entry) {
    final s = analyzeSmc(entry, k: 2, idx: !isForex(code));
    return s?.allBreaks ?? const <SmcBreak>[];
  }

  static Future<ObHtf> _htfRel(String code, String iv, bool bull) async {
    final b = biasIvFor(iv);
    if (b == null) return ObHtf.unavailable;
    final h = await htfTrendFor(code, b);
    if (h == null) return ObHtf.unavailable;
    if (h.trend == 0) return ObHtf.neutral;
    return h.trend == (bull ? 1 : -1) ? ObHtf.with_ : ObHtf.against;
  }
}

class _Tok {
  bool dead = false;
}

class _St {
  final String stage;
  final bool hi;
  final int t; // waktu terakhir catatan diperbarui (ms)
  _St(this.stage, this.hi, this.t);
}
