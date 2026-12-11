import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'confluence.dart';
import 'data.dart';
import 'liqsample.dart' show liqSession;
import 'smc.dart';

/// Shadow Logging (Phase 1A): mencatat hasil Confluence Engine untuk OBSERVASI. Hanya membaca keluaran mesin existing; tidak mengubah sinyal,
/// skor, notifikasi, Learner, maupun AutoScan. Kegagalan pencatatan tidak boleh menghentikan analisis (pemanggil membungkus try/catch).
///
/// Konkurensi: `File.open(append)` di Dart TIDAK menjamin penulisan atomik antar-penulis (terbukti di tes: dua penulis serentak ke satu berkas menghilangkan
/// satu rekaman). Karena itu tiap jalur pemanggil (alarm / manual / monitor) menulis ke berkasnya SENDIRI (`shadow_log.<tag>.jsonl`; satu penulis per berkas),
/// cek duplikasi membaca ujung semua berkas, dan pembacaan menggabung serta membuang kembaran (code+iv+t). Tidak perlu kunci.
///
/// Format: JSON Lines (`shadow_log.<tag>.jsonl`), satu rekaman per baris, hanya ditambah di akhir (append). Satu rekaman ditulis HANYA bila
/// (a) candle analisis (kunci `t`) belum tercatat untuk instrumen+TF tersebut dan (b) tanda-tangan keadaan (`sig`) berbeda dari rekaman
/// terakhir instrumen+TF itu. Itu mencegah duplikasi antar-jalur (alarm/manual/monitor) dan membatasi ukuran berkas.
const shadowPrefix = 'shadow_log.';
const shadowSuffix = '.jsonl';
const shadowMaxBytes = 1500000; // di atas ini berkas diputar ke `.1` (total maksimum ±3 MB)
const shadowTailBytes = 98304; // bagian akhir berkas yang dibaca untuk cek duplikasi

Map<String, dynamic> shadowRecord(String code, String iv, List<Candle> d, Smc sm, ShadowView v, ShadowCompare c, {double? live, DateTime? now}) {
  final at = v.asOf;
  final t = d[at].t.toUtc();
  Map<String, dynamic>? pool(LiqPool? p) => p == null
      ? null
      : {'id': p.id, 'k': p.kind, 'iv': p.iv, 'lv': p.level, if (p.lo != null) 'lo': p.lo, if (p.hi != null) 'hi': p.hi, 'sc': p.scope.name, 'da': _r(p.distAtr, 2)};
  final sigs = [...v.signals]..sort((a, b) => b.confirmedIdx.compareTo(a.confirmedIdx));
  final cs = [...v.cases]
    ..sort((a, b) {
      final x = b.stage.index.compareTo(a.stage.index);
      return x != 0 ? x : a.id.compareTo(b.id);
    });
  final u = sm.setup;
  final rec = <String, dynamic>{
    'v': 1,
    't': t.millisecondsSinceEpoch, // candle terakhir yang selesai (kunci dedup bersama code+iv)
    'at': (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
    'code': code,
    'iv': iv,
    'px': d[at].c,
    if (live != null) 'live': live,
    'ses': '${liqSession(t)}',
    'vol': {'r': v.vol.regime.name, 'a': v.vol.atr, if (v.vol.pct != null) 'p': _r(v.vol.pct!, 3)},
    'pd': {'z': v.pd.zoneStruct.name, if (v.pd.pdStruct != null) 'v': _r(v.pd.pdStruct!, 1)},
    'bsl': pool(v.map.nearestAbove),
    'ssl': pool(v.map.nearestBelow),
    'nb': v.map.above.length,
    'ns': v.map.below.length,
    'appr': [for (final p in v.map.approaching) p.id],
    'sw': [
      for (final s in sigs.take(3))
        {'id': s.id, 'bull': s.bullReversal, 'g': s.grade.name, 'disp': s.dispIdx != null, 'brk': s.breakIdx != null, 'pri': s.primary, 'age': at - s.confirmedIdx}
    ],
    'cases': [
      for (final k in cs.take(3))
        {
          'id': k.id,
          'bull': k.bull,
          'st': k.stage.name,
          if (k.grade != null) 'g': k.grade!.name,
          'rej': k.rejection,
          'con': k.contested,
          'inv': k.invalidated,
          if (k.zone != null) 'z': [k.zone!.kind, k.zone!.lo, k.zone!.hi],
          if (k.rr != null) 'rr': _r(k.rr!, 2),
          if (k.entry != null) 'en': k.entry,
          if (k.sl != null) 'sl': k.sl,
          if (k.target != null) 'tg': k.target,
        }
    ],
    'ex': u == null ? null : {'buy': u.buy, 'ref': u.ref, 'entry': u.entry, 'sl': u.sl, 'tp1': u.tp1},
    'cmp': c.agreement.name,
    'trend': '${sm.trend}',
  };
  rec['sig'] = shadowSig(rec);
  return rec;
}

double _r(double x, int n) {
  var m = 1.0;
  for (var i = 0; i < n; i++) {
    m *= 10;
  }
  return (x * m).round() / m;
}

/// Tanda-tangan keadaan: berubah hanya bila ada perubahan yang bermakna (tahap skenario, setup existing, pool terdekat, regime, kesepakatan).
String shadowSig(Map<String, dynamic> r) {
  int best(bool bull) {
    var b = -1;
    for (final k in (r['cases'] as List)) {
      if (k['bull'] == bull && k['inv'] != true) {
        final i = LiqStage.values.indexWhere((s) => s.name == k['st']);
        if (i > b) b = i;
      }
    }
    return b;
  }

  final ex = r['ex'] as Map?;
  return '${best(true)}|${best(false)}|${ex == null ? '-' : '${ex['buy']}${ex['entry']}'}|${(r['bsl'] as Map?)?['id']}|${(r['ssl'] as Map?)?['id']}|${(r['vol'] as Map)['r']}|${r['cmp']}';
}

class ShadowWrite {
  final String status; // 'written' | 'same' (keadaan tak berubah) | 'dup' (candle sudah tercatat) | 'err'
  final String? error;
  final int size; // ukuran berkas sesudah operasi (byte), -1 bila tidak diketahui
  const ShadowWrite(this.status, {this.error, this.size = -1});
  bool get ok => status != 'err';
}

class ShadowLog {
  final String dir;
  final String tag; // jalur penulis: 'alarm' | 'manual' | 'monitor' (hanya huruf/angka)
  ShadowLog(this.dir, {String tag = 'x'}) : tag = tag.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  static Future<ShadowLog> app({String tag = 'x'}) async => ShadowLog((await getApplicationSupportDirectory()).path, tag: tag);
  String get path => '$dir${Platform.pathSeparator}$shadowPrefix$tag$shadowSuffix';

  /// Semua berkas log (utama dan hasil rotasi `.1`) dari semua jalur.
  List<File> _files() {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    final out = <File>[];
    for (final e in d.listSync()) {
      if (e is! File) continue;
      final n = e.uri.pathSegments.last;
      if (n.startsWith(shadowPrefix) && (n.endsWith(shadowSuffix) || n.endsWith('$shadowSuffix.1'))) out.add(e);
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  /// Rekaman terakhir (di bagian akhir berkas) untuk code+iv, atau null.
  Future<Map<String, dynamic>?> _last(String code, String iv) async {
    Map<String, dynamic>? best;
    for (final f in _files()) {
      if (f.path.endsWith('.1')) continue;
      final r = await _lastIn(f, code, iv);
      if (r != null && (best == null || ((r['t'] as num?) ?? 0) > ((best['t'] as num?) ?? 0))) best = r;
    }
    return best;
  }

  Future<Map<String, dynamic>?> _lastIn(File f, String code, String iv) async {
    final len = await f.length();
    if (len == 0) return null;
    final raf = await f.open();
    try {
      final from = len > shadowTailBytes ? len - shadowTailBytes : 0;
      await raf.setPosition(from);
      final bytes = await raf.read(len - from);
      final text = utf8.decode(bytes, allowMalformed: true);
      final lines = text.split('\n');
      for (var i = lines.length - 1; i >= (from > 0 ? 1 : 0); i--) {
        final s = lines[i].trim();
        if (s.isEmpty) continue;
        try {
          final j = jsonDecode(s);
          if (j is Map && j['code'] == code && j['iv'] == iv) return Map<String, dynamic>.from(j);
        } catch (_) {} // baris rusak/terpotong diabaikan
      }
      return null;
    } finally {
      await raf.close();
    }
  }

  Future<ShadowWrite> record(Map<String, dynamic> rec) async {
    try {
      await Directory(dir).create(recursive: true);
      final f = File(path);
      if (!await f.exists()) await f.create();
      final last = await _last('${rec['code']}', '${rec['iv']}');
      if (last != null) {
        final lt = last['t'], rt = rec['t'];
        if (lt is num && rt is num && rt <= lt) return ShadowWrite('dup', size: await f.length());
        if (last['sig'] == rec['sig']) return ShadowWrite('same', size: await f.length());
      }
      var size = await f.length();
      if (size > shadowMaxBytes) {
        final old = File('$path.1');
        if (await old.exists()) await old.delete();
        await f.rename('$path.1');
        await File(path).create();
        size = 0;
      }
      final cur = File(path);
      var prefix = '';
      if (size > 0) {
        final raf = await cur.open();
        try {
          await raf.setPosition(size - 1);
          final b = await raf.read(1);
          if (b.isNotEmpty && b[0] != 10) prefix = '\n'; // sisa tulis terpotong: mulai baris baru
        } finally {
          await raf.close();
        }
      }
      final line = '$prefix${jsonEncode(rec)}\n';
      await cur.writeAsString(line, mode: FileMode.append, flush: true);
      return ShadowWrite('written', size: size + utf8.encode(line).length);
    } catch (e) {
      return ShadowWrite('err', error: '${e.runtimeType}: ${'$e'.length > 80 ? '$e'.substring(0, 80) : e}');
    }
  }

  /// Semua rekaman dari semua jalur, baris rusak dilewati, kembaran (code+iv+t) dibuang, urut waktu. Untuk ekspor/analisis.
  Future<List<Map<String, dynamic>>> readAll() async {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final f in _files()) {
      for (final s in const LineSplitter().convert(await f.readAsString())) {
        try {
          final j = jsonDecode(s);
          if (j is Map && seen.add('${j['code']}|${j['iv']}|${j['t']}')) out.add(Map<String, dynamic>.from(j));
        } catch (_) {}
      }
    }
    out.sort((a, b) => ((a['t'] as num?) ?? 0).compareTo((b['t'] as num?) ?? 0));
    return out;
  }
}

/// Ekspor semua rekaman (digabung, tanpa kembaran, urut waktu) ke satu berkas JSONL untuk analisis lanjutan. Mengembalikan (path, jumlah).
/// Ditulis ke penyimpanan eksternal khusus aplikasi bila ada (dapat diambil lewat pengelola berkas), jika tidak ke folder aplikasi.
extension ShadowExport on ShadowLog {
  Future<(String, int)> exportMerged({String? toDir}) async {
    final all = await readAll();
    var out = toDir;
    if (out == null) {
      try {
        out = (await getExternalStorageDirectory())?.path;
      } catch (_) {}
    }
    out ??= dir;
    await Directory(out).create(recursive: true);
    final f = File('$out${Platform.pathSeparator}shadow_export.jsonl');
    final sink = f.openWrite();
    for (final r in all) {
      sink.writeln(jsonEncode(r));
    }
    await sink.close();
    return (f.path, all.length);
  }
}

String shadowDiagText(String via, String hhmm, {ShadowWrite? w, String? skip, String? err}) {
  final h = '$hhmm SHADOW[$via]';
  if (skip != null) return '$h – $skip';
  if (err != null) return '$h ✗ ERR $err';
  final r = w!;
  switch (r.status) {
    case 'written':
      return '$h ✓ tercatat • ${(r.size / 1024).round()} KB';
    case 'same':
      return '$h = keadaan tak berubah';
    case 'dup':
      return '$h = candle sudah tercatat';
    default:
      return '$h ✗ GAGAL ${r.error ?? ''}';
  }
}
