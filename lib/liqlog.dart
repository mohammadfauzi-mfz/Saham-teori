import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';
import 'data.dart';
import 'liqsample.dart';
import 'smc.dart';

/// Penyimpanan JSON sampel Uji maju kejadian likuiditas (Tahap 3C-2). Belum dipasang ke autoscan/overlay/UI.
///
/// Format berkas `liq_log.json` (satu dokumen JSON yang sah; satu sampel per baris agar bisa diselamatkan baris-per-baris bila terpotong):
///   {"liqlog":1,"saved":<ms>,"n":<jumlah>,"samples":[
///   {...sampel...},
///   ...
///   ]}
/// Versi berkas `liqlog` (saat ini 1). Berkas dengan versi LEBIH BARU tidak pernah ditulis ulang (hanya dibaca/ditolak). Daftar polos tanpa header
/// (versi 0) dibaca dan dimigrasikan. Sampel dengan skema tidak dikenal disimpan apa adanya (tidak dibuang, tidak dihitung kapasitas final).
///
/// Penulisan: kunci berkas eksklusif (`liq_log.lock`, dibuat atomik O_EXCL; berlaku lintas isolate maupun proses) -> baca (dengan pemulihan) ->
/// gabung monoton -> tulis berkas sementara -> salin berkas lama ke `.bak` -> rename atomik -> verifikasi baca ulang (ulang bila ada sampel hilang).
/// Semua pembaruan idempoten dan monoton, sehingga pengulangan atau tabrakan tidak merusak data.
class LiqWrite {
  final bool ok;
  final int added, updated, trimmed, rejected;
  final String? error; // 'lock' | 'lost' (kepemilikan kunci hilang / ada penulis lain, penulisan dibatalkan) | 'unsupported' | 'io' | 'verify'
  final String loadStatus;
  const LiqWrite(this.ok, this.added, this.updated, this.trimmed, this.rejected, this.error, this.loadStatus);
}

class LiqLoad {
  final List<LiqSample> samples;
  final List<Map<String, dynamic>> unknown; // sampel dengan skema tidak dikenal (disimpan verbatim)
  /// ok | empty | legacy | recovered-bak | salvaged | unrecoverable | unsupported
  final String status;
  final int fileVersion;
  const LiqLoad(this.samples, this.unknown, this.status, this.fileVersion);
}

class _Parsed {
  final List<LiqSample> samples = [];
  final List<Map<String, dynamic>> unknown = [];
  int version = 0;
  bool ok = false; // dokumen utuh
  bool unsupported = false;
}

/// Gabung monoton: kolom kejadian dan konteks TIDAK diubah; bagian yang sudah final tidak diubah; hanya bagian yang belum final
/// diisi dari [inc]. Mengembalikan true bila [base] berubah.
bool mergeLiqSample(LiqSample base, LiqSample inc) {
  var ch = false;
  if (!base.statusFinal && inc.statusFinal) {
    base.status = inc.status;
    base.confirmKind = inc.confirmKind;
    base.kindDone = inc.kindDone;
    base.confirmMs = inc.confirmMs;
    base.failMs = inc.failMs;
    base.resolvedMs = inc.resolvedMs;
    base.classMs = inc.classMs;
    base.chochOnConfirm = inc.chochOnConfirm;
    ch = true;
  } else if (base.status == LiqStatus.confirmed && !base.kindDone && inc.status == LiqStatus.confirmed && inc.kindDone && inc.confirmMs == base.confirmMs) {
    base.confirmKind = inc.confirmKind;
    base.kindDone = true;
    base.classMs = inc.classMs;
    ch = true;
  }
  if (!base.outcomeFinal) {
    for (var i = 0; i < base.up.length; i++) {
      if (base.up[i] == null && inc.up[i] != null) {
        base.up[i] = inc.up[i];
        base.dn[i] = inc.dn[i];
        ch = true;
      }
    }
    if (base.first1 == null && inc.first1 != null) {
      base.first1 = inc.first1;
      ch = true;
    }
    if (inc.outcomeDone) {
      base.outcomeDone = true;
      ch = true;
    } else if (inc.outcomeLost) {
      base.outcomeLost = true;
      ch = true;
    }
  }
  if (!base.backDone && inc.backDone) {
    base.backLag = inc.backLag;
    base.backDone = true;
    ch = true;
  }
  return ch;
}

_Parsed _parse(String text) {
  final r = _Parsed();
  dynamic j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    j = null;
  }
  List? list;
  if (j is Map && j['liqlog'] is num) {
    r.version = (j['liqlog'] as num).toInt();
    if (r.version > _LiqConst.fileVersion) {
      r.unsupported = true;
      r.ok = true;
      return r;
    }
    list = j['samples'] as List?;
  } else if (j is List) {
    r.version = 0; // daftar polos (versi 0)
    list = j;
  }
  if (list != null) {
    for (final e in list) {
      if (e is Map) _addParsed(r, Map<String, dynamic>.from(e));
    }
    r.ok = true;
    return r;
  }
  // tidak utuh: selamatkan baris demi baris
  for (var line in const LineSplitter().convert(text)) {
    line = line.trim();
    if (line.endsWith(',')) line = line.substring(0, line.length - 1);
    if (!line.startsWith('{') || !line.endsWith('}')) continue;
    try {
      final m = jsonDecode(line);
      if (m is Map && m.containsKey('v') && m.containsKey('id')) _addParsed(r, Map<String, dynamic>.from(m));
    } catch (_) {}
  }
  return r;
}

void _addParsed(_Parsed r, Map<String, dynamic> m) {
  LiqSample? s;
  try {
    s = LiqSample.fromJson(m);
  } catch (_) {
    s = null;
  }
  if (s == null) {
    r.unknown.add(m);
  } else {
    r.samples.add(s);
  }
}

class _LiqConst {
  static const fileVersion = 1;
}

class _State {
  final Map<String, LiqSample> map = {};
  final List<Map<String, dynamic>> unknown = [];
  String loadStatus = 'ok';
  bool unsupported = false;
  String? mainText; // isi berkas utama saat dibaca (null = tidak ada); dipakai untuk mendeteksi penulis lain sebelum commit
  bool mainOk = false; // berkas utama utuh (layak disalin menjadi cadangan)
  int added = 0, updated = 0, trimmed = 0, rejected = 0;
}

class LiqLog {
  final Directory dir;
  final int maxFinal; // sampel FINAL yang disimpan; yang tertua (eventMs) dibuang lebih dulu. Sampel belum final tidak pernah dibuang.
  final int maxTotal; // batas keras total; sampel BARU ditolak (dihitung rejected) bila terlampaui. Yang sudah ada tidak dihapus.
  final Duration lockWait; // lama menunggu kunci
  final Duration staleLock; // kunci yang tak disentuh (tanpa heartbeat) selama ini dianggap peninggalan proses yang mati/beku (bukan umur sampel)
  final Duration heartbeat; // pemilik kunci menyentuh berkas kunci tiap interval ini selama bekerja (Duration.zero = mati, hanya untuk tes proses beku)
  final Future<void> Function()? beforeRename; // hanya untuk pengujian (simulasi terputus)
  final Future<void> Function(String stage)? onStage; // hanya pengujian: 'tmp' | 'bak' | 'check' | 'renamed' | 'bak2'; melempar = proses mati di tahap itu

  /// Sampel yang GAGAL ditulis ke disk dan kini hanya ada di MEMORI (hilang bila proses mati). Diikutkan otomatis pada penulisan berikutnya.
  final Map<String, LiqSample> _unsaved = {};
  int get unsavedCount => _unsaved.length;
  /// Detail kegagalan I/O terakhir (hanya diagnostik; null bila percobaan terakhir tidak melempar). Tidak memengaruhi penyimpanan.
  String? lastError;

  LiqLog(String dirPath,
      {this.maxFinal = 1000,
      this.maxTotal = 5000,
      this.lockWait = const Duration(seconds: 5),
      this.staleLock = const Duration(seconds: 30),
      this.heartbeat = const Duration(seconds: 5),
      this.beforeRename,
      this.onStage})
      : dir = Directory(dirPath);

  /// Lokasi aplikasi (path_provider). Tidak dipakai di tes unit.
  static Future<LiqLog> app({Duration lockWait = const Duration(seconds: 5)}) async => LiqLog((await getApplicationSupportDirectory()).path, lockWait: lockWait);

  String get mainPath => '${dir.path}/liq_log.json';
  String get bakPath => '${dir.path}/liq_log.json.bak';
  String get lockPath => '${dir.path}/liq_log.lock';

  // ---------------- baca ----------------

  /// Baca tanpa kunci dan tanpa mengubah berkas apa pun (rename atomik: pembaca melihat versi lama atau baru yang utuh).
  Future<LiqLoad> load() async {
    final st = await _readState(quarantine: false);
    return LiqLoad(st.map.values.toList(), st.unknown, st.loadStatus, st.unsupported ? _LiqConst.fileVersion + 1 : _LiqConst.fileVersion);
  }

  Future<String?> _read(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  void _put(_State st, _Parsed p) {
    for (final s in p.samples) {
      final b = st.map[s.key];
      if (b == null) {
        st.map[s.key] = s;
      } else {
        mergeLiqSample(b, s);
      }
    }
    for (final u in p.unknown) {
      if (!st.unknown.any((x) => jsonEncode(x) == jsonEncode(u))) st.unknown.add(u);
    }
  }

  /// Muat dengan pemulihan. Berkas rusak TIDAK dihapus: bila [quarantine], disalin ke `*.corrupt-<ms>` (dipertahankan).
  Future<_State> _readState({required bool quarantine}) async {
    final st = _State();
    final mainText = await _read(mainPath);
    if (mainText == null) {
      final bakText = await _read(bakPath);
      if (bakText == null) {
        st.loadStatus = 'empty';
        return st;
      }
      final b = _parse(bakText);
      if (b.ok && !b.unsupported) {
        _put(st, b);
        st.loadStatus = 'recovered-bak'; // berkas utama hilang, cadangan utuh
        return st;
      }
      st.loadStatus = 'unrecoverable';
      return st;
    }
    st.mainText = mainText;
    final m = _parse(mainText);
    if (m.unsupported) {
      st.unsupported = true;
      st.loadStatus = 'unsupported';
      return st;
    }
    if (m.ok) {
      st.mainOk = true;
      _put(st, m);
      st.loadStatus = m.version == 0 ? 'legacy' : (st.map.isEmpty && st.unknown.isEmpty ? 'empty' : 'ok');
      return st;
    }
    // berkas utama rusak/terpotong
    if (quarantine) await _quarantine(mainText);
    final bakText = await _read(bakPath);
    var recovered = false;
    if (bakText != null) {
      final b = _parse(bakText);
      if (b.ok && !b.unsupported) {
        _put(st, b);
        recovered = true;
      }
    }
    final salv = m.samples.length + m.unknown.length;
    if (salv > 0) _put(st, m); // gabungkan baris yang masih bisa dibaca dari berkas rusak (bisa lebih baru dari cadangan)
    st.loadStatus = recovered ? 'recovered-bak' : (salv > 0 ? 'salvaged' : 'unrecoverable');
    return st;
  }

  Future<void> _quarantine(String text) async {
    try {
      final f = File('${dir.path}/liq_log.json.corrupt-${DateTime.now().millisecondsSinceEpoch}');
      await f.writeAsString(text, flush: true);
      final all = dir.listSync().whereType<File>().where((e) => e.path.contains('liq_log.json.corrupt-')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (var i = 0; i < all.length - 5; i++) {
        all[i].deleteSync(); // simpan maksimal 5 salinan rusak terbaru
      }
    } catch (_) {}
  }

  // ---------------- tulis ----------------

  Future<LiqWrite> upsert(Iterable<LiqSample> incoming) => _mutate((st) {}, add: incoming.toList());

  /// Evaluasi ulang sampel yang belum final untuk [code]/[iv] dengan data candle selesai [d] dan [breaks] (Smc.allBreaks).
  Future<LiqWrite> refresh(String code, String iv, List<Candle> d, List<SmcBreak> breaks) => _mutate((st) => _refresh(st, code, iv, d, breaks));

  /// Catat kejadian likuiditas dari [sm] (sampel yang sudah ada digabung, bukan diduplikasi) lalu evaluasi ulang yang belum final, dalam SATU kunci.
  /// Pemanggil bertanggung jawab memberi candle SELESAI TF utama. Tidak dipasang ke mana pun pada tahap ini.
  Future<LiqWrite> observe(String code, String iv, List<Candle> d, Smc sm, {int maxNew = 10}) async {
    // Biaya dibatasi: sampel hanya dibentuk untuk kejadian yang BELUM ada di berkas/antrean (pembentukan sampel menjalankan analisis
    // ulang pada data terpotong), paling banyak [maxNew] kejadian terbaru per panggilan. Kejadian lama yang terlewat tidak dicatat
    // (bias cakupan sudah tercermin di seenLag). Sampel yang sudah ada tetap dievaluasi ulang oleh _refresh di dalam kunci.
    final known = <String>{..._unsaved.keys, for (final s in (await load()).samples) s.key};
    final fresh = <LiqSample>[];
    for (final ev in sm.liqEvents.reversed) {
      if (fresh.length >= maxNew) break;
      if (known.contains('$code|$iv|${ev.id}')) continue;
      final s = liqSampleFromEvent(code, iv, ev, d, sm.allBreaks);
      if (s != null) fresh.add(s);
    }
    return _mutate((st) => _refresh(st, code, iv, d, sm.allBreaks), add: fresh);
  }

  void _refresh(_State st, String code, String iv, List<Candle> d, List<SmcBreak> breaks) {
    for (final s in st.map.values) {
      if (s.code == code && s.iv == iv && !s.isFinal && evaluateSample(s, d, breaks)) st.updated++;
    }
  }

  LiqSample _clone(LiqSample s) => LiqSample.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>)!;

  void _apply(_State st, Iterable<LiqSample> xs) {
    for (final s in xs) {
      final b = st.map[s.key];
      if (b == null) {
        if (st.map.length + st.unknown.length >= maxTotal) {
          st.rejected++;
        } else {
          st.map[s.key] = _clone(s);
          st.added++;
        }
      } else if (mergeLiqSample(b, s)) {
        st.updated++;
      }
    }
  }

  /// Bungkus: sampel yang gagal ditulis disimpan di antrean MEMORI ([unsavedCount]) dan diikutkan lagi pada penulisan berikutnya.
  /// LiqWrite.ok == false berarti BELUM tersimpan di disk, apa pun alasannya.
  Future<LiqWrite> _mutate(void Function(_State) fn, {List<LiqSample> add = const []}) async {
    final r = await _mutate1(fn, [..._unsaved.values, ...add]);
    if (r.ok) {
      _unsaved.clear();
    } else {
      for (final s in add) {
        final b = _unsaved[s.key];
        if (b != null) {
          mergeLiqSample(b, s);
        } else if (_unsaved.length < maxTotal) {
          _unsaved[s.key] = _clone(s);
        }
      }
    }
    return r;
  }

  Future<LiqWrite> _mutate1(void Function(_State) fn, List<LiqSample> add) async {
    lastError = null;
    var last = const LiqWrite(false, 0, 0, 0, 0, 'io', 'empty');
    var reconcile = false; // A menimpa hasil penulis lain setelah kehilangan kunci: gabungkan cadangan terbaru pada percobaan berikut
    for (var attempt = 0; attempt < 3; attempt++) {
      final lk = await _acquire();
      if (lk == null) return LiqWrite(false, 0, 0, 0, 0, 'lock', last.loadStatus);
      final hb = _startHeartbeat(lk);
      try {
        await dir.create(recursive: true);
        _cleanTmp();
        final st = await _readState(quarantine: true);
        if (st.unsupported) return LiqWrite(false, 0, 0, 0, 0, 'unsupported', st.loadStatus);
        if (reconcile) {
          final bt = await _read(bakPath);
          if (bt != null) {
            final bp = _parse(bt);
            if (bp.ok && !bp.unsupported) _put(st, bp);
          }
        }
        final before = st.map.keys.toSet();
        _apply(st, add);
        fn(st);
        _trim(st);
        final wr = await _write(st, lk);
        if (wr == 2) {
          reconcile = true;
          last = LiqWrite(false, 0, 0, 0, 0, 'lost', st.loadStatus);
          continue;
        }
        if (wr == 0) {
          // kepemilikan kunci hilang atau berkas utama berubah oleh penulis lain: tulis dibatalkan, ulangi dari data terbaru
          last = LiqWrite(false, 0, 0, 0, 0, 'lost', st.loadStatus);
          continue;
        }
        // verifikasi: semua kunci yang seharusnya ada memang ada di berkas
        final chk = await _readState(quarantine: false);
        final want = st.map.keys.toSet();
        final have = chk.map.keys.toSet();
        if (have.containsAll(want) && !chk.unsupported && (chk.loadStatus == 'ok' || chk.loadStatus == 'empty')) {
          return LiqWrite(true, st.added, st.updated, st.trimmed, st.rejected, null, st.loadStatus);
        }
        last = LiqWrite(false, st.added, st.updated, st.trimmed, st.rejected, 'verify', st.loadStatus);
        if (before.isEmpty && want.isEmpty) return last;
      } catch (e) {
        lastError = '${e.runtimeType}: ${liqErrShort(e)}';
        last = LiqWrite(false, 0, 0, 0, 0, 'io', last.loadStatus);
        return last; // berkas lama tetap utuh (rename belum/tidak terjadi); pemanggil boleh mengulang (idempoten)
      } finally {
        hb?.cancel();
        await _release(lk);
      }
    }
    return last;
  }

  void _trim(_State st) {
    final fin = st.map.values.where((s) => s.isFinal).toList()
      ..sort((a, b) {
        final c = a.eventMs.compareTo(b.eventMs);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    final over = fin.length - maxFinal;
    for (var i = 0; i < over; i++) {
      st.map.remove(fin[i].key);
      st.trimmed++;
    }
  }

  String _serialize(_State st) {
    final ss = st.map.values.toList()
      ..sort((a, b) {
        final c = a.eventMs.compareTo(b.eventMs);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    final lines = <String>[for (final s in ss) jsonEncode(s.toJson()), for (final u in st.unknown) jsonEncode(u)];
    return '{"liqlog":${_LiqConst.fileVersion},"saved":${DateTime.now().millisecondsSinceEpoch},"n":${lines.length},"samples":[\n${lines.join(',\n')}\n]}';
  }

  /// 0 = dibatalkan (kepemilikan kunci hilang atau berkas utama sudah diubah pihak lain; berkas utama tidak disentuh).
  /// 1 = tertulis dan masih memegang kunci. 2 = tertulis tetapi kunci sudah hilang SESUDAH cek terakhir (mungkin menimpa hasil penulis lain;
  /// hasil mereka ada di cadangan dan digabung ulang oleh pemanggil).
  Future<int> _write(_State st, String token) async {
    final text = _serialize(st);
    final tmp = File('$mainPath.tmp.${_rnd()}');
    await tmp.writeAsString(text, flush: true);
    if (beforeRename != null) await beforeRename!(); // pengujian: berhenti di sini = berkas utama belum disentuh
    if (onStage != null) await onStage!('tmp');
    Future<bool> still() async => await _owns(token) && (await _read(mainPath)) == st.mainText;
    Future<int> abort() async {
      try {
        await tmp.delete();
      } catch (_) {}
      return 0;
    }

    if (!await still()) return abort();
    if (st.mainOk && st.mainText != null) await _putBak(st.mainText!); // cadangan = versi utuh sebelumnya (berkas rusak tidak pernah jadi cadangan)
    if (onStage != null) await onStage!('bak');
    // pemeriksaan terakhir tepat sebelum rename
    if (!await still()) return abort();
    if (onStage != null) await onStage!('check');
    await tmp.rename(mainPath);
    if (onStage != null) await onStage!('renamed');
    if (!await _owns(token)) return 2; // jangan menyentuh cadangan: di dalamnya mungkin hasil penulis yang mengambil alih
    await _putBak(text); // cadangan = versi yang baru saja di-commit (utuh, atomik)
    if (onStage != null) await onStage!('bak2');
    return 1;
  }

  /// Tulis cadangan secara atomik (temp + rename); cadangan lama utuh sampai rename.
  Future<void> _putBak(String text) async {
    try {
      final f = File('$mainPath.tmp.bak.${_rnd()}');
      await f.writeAsString(text, flush: true);
      await f.rename(bakPath);
    } catch (_) {}
  }

  Future<bool> _owns(String token) async => (await _read(lockPath)) == token;

  Timer? _startHeartbeat(String token) {
    if (heartbeat == Duration.zero) return null;
    return Timer.periodic(heartbeat, (_) {
      try {
        final f = File(lockPath);
        if (f.existsSync() && f.readAsStringSync() == token) f.setLastModifiedSync(DateTime.now()); // hanya menyentuh kunci miliknya sendiri
      } catch (_) {}
    });
  }

  void _cleanTmp() {
    // di dalam kunci: hanya pemegang kunci yang membuat berkas sementara, jadi sisa lama = peninggalan penulisan terputus
    try {
      for (final f in dir.listSync().whereType<File>()) {
        if (f.path.contains('liq_log.json.tmp.') || f.path.contains('liq_log.lock.stale.')) f.deleteSync();
      }
    } catch (_) {}
  }

  // ---------------- kunci ----------------

  String _rnd() => '$pid-${math.Random().nextInt(1 << 30).toRadixString(16)}-${DateTime.now().microsecondsSinceEpoch}';

  Future<String?> _acquire() async {
    try {
      await dir.create(recursive: true);
    } catch (_) {}
    final token = _rnd();
    final f = File(lockPath);
    final deadline = DateTime.now().add(lockWait);
    final rng = math.Random();
    while (true) {
      try {
        await f.create(exclusive: true); // atomik O_EXCL: hanya satu pembuat yang berhasil (lintas isolate/proses)
        await f.writeAsString(token, flush: true);
        return token;
      } on FileSystemException {
        try {
          final age = DateTime.now().difference(f.lastModifiedSync());
          if (age > staleLock) {
            // pengambilalihan atomik: rename memindahkan berkas kunci ke nama unik; hanya SATU pengambil yang berhasil (yang lain gagal "tidak ada")
            final moved = File('$lockPath.stale.${_rnd()}');
            final seen = f.readAsStringSync();
            f.renameSync(moved.path);
            String got = '';
            try {
              got = moved.readAsStringSync();
            } catch (_) {}
            if (got != seen) {
              // yang terambil ternyata kunci baru milik pihak lain: kembalikan bila tempatnya masih kosong
              // (bila gagal, pemilik asli akan mendeteksi kehilangan kepemilikan sebelum rename dan membatalkan tulisannya)
              try {
                if (!File(lockPath).existsSync()) {
                  await File(lockPath).create(exclusive: true);
                  await File(lockPath).writeAsString(got, flush: true);
                }
              } catch (_) {}
            }
            try {
              moved.deleteSync();
            } catch (_) {}
          }
        } catch (_) {}
      }
      if (DateTime.now().isAfter(deadline)) return null;
      await Future.delayed(Duration(milliseconds: 10 + rng.nextInt(25)));
    }
  }

  Future<void> _release(String token) async {
    try {
      final f = File(lockPath);
      if (await f.exists() && (await f.readAsString()) == token) await f.delete();
    } catch (_) {}
  }
}

String liqErrShort(Object e) {
  final s = e.toString().replaceAll('\n', ' ');
  return s.length > 90 ? s.substring(0, 90) : s;
}

/// Teks diagnostik ringkas status pencatatan (ditampilkan kecil di halaman Sinyal). ✓ hanya bila [w].ok: data BENAR-BENAR sudah di disk
/// (ditulis dan diverifikasi baca ulang). "disk N" = jumlah sampel yang terbaca dari berkas; "antre K" = sampel yang hanya di memori.
/// [via]: manual | alarm | monitor (pembeda jalur pemanggil). Tidak dipakai oleh logika apa pun selain tampilan.
String liqDiagText(String via, String hhmm, {LiqWrite? w, int? disk, int queue = 0, String? skip, String? err, String? detail}) {
  final h = '$hhmm LOG[$via]';
  if (skip != null) return '$h – $skip';
  if (err != null) return '$h ✗ ERR $err • antre $queue (belum di disk)';
  final r = w!;
  final d = disk == null ? '?' : '$disk';
  if (r.ok) {
    return r.added + r.updated > 0 ? '$h ✓ tersimpan +${r.added} ~${r.updated} • disk $d • antre $queue' : '$h = tak ada sampel baru • disk $d • antre $queue';
  }
  final why = r.error == 'lock'
      ? 'GAGAL LOCK'
      : r.error == 'io'
          ? 'GAGAL AKSES PENYIMPANAN${detail == null ? '' : ' [$detail]'}'
          : r.error == 'lost'
              ? 'GAGAL (berkas diubah pihak lain)'
              : r.error == 'verify'
                  ? 'GAGAL VERIFIKASI'
                  : r.error == 'unsupported'
                      ? 'GAGAL (berkas versi lebih baru)'
                      : 'GAGAL ${r.error}';
  return '$h ✗ $why • disk $d • antre $queue (belum di disk)';
}
