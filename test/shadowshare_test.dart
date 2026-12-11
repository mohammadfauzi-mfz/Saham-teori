import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/shadowlog.dart';
import 'package:saham_teori/shadowshare.dart';

Map<String, dynamic> _rec(String code, int t) => {'v': 1, 't': t, 'at': t + 1, 'code': code, 'iv': '15m', 'sig': 's$t'};

void main() {
  late Directory tmp;
  late ShadowLog log;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('shsh');
    log = ShadowLog(tmp.path, tag: 'export');
    for (var i = 1; i <= 5; i++) {
      await log.record(_rec('XAUUSD', 900000 * i));
    }
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('Ekspor Shadow Log: bagikan & simpan (SAF)', () {
    test('isi byte-identik dengan hasil exportMerged()', () async {
      final (path, n) = await log.exportMerged(toDir: tmp.path);
      final ref = File(path).readAsBytesSync();
      final f = await shadowPrepare(log, toDir: tmp.path);
      expect(f.count, n);
      expect(f.bytes, Uint8List.fromList(ref));
      expect(const LineSplitter().convert(utf8.decode(f.bytes)).length, 5);
    });

    test('ekspor berulang tidak menggandakan data', () async {
      final a = await shadowPrepare(log, toDir: tmp.path);
      final b = await shadowPrepare(log, toDir: tmp.path);
      final c = await shadowPrepare(log, toDir: tmp.path);
      expect(b.bytes, a.bytes);
      expect(c.count, 5);
    });

    test('berbagi memanggil share dengan berkas ekspor; log asli tidak berubah', () async {
      final before = (await log.readAll()).length;
      String? got;
      final msg = await shadowShare(log: log, toDir: tmp.path, share: (p) async => got = p);
      expect(got, endsWith('shadow_export.jsonl'));
      expect(msg, contains('5 rekaman'));
      expect((await log.readAll()).length, before);
    });

    test('simpan SAF menerima nama berkas dan byte yang sama', () async {
      String? name;
      Uint8List? data;
      final msg = await shadowSaveToDownload(log: log, toDir: tmp.path, save: (n, b) async {
        name = n;
        data = b;
        return '/storage/emulated/0/Download/$n';
      });
      expect(name, 'shadow_export.jsonl');
      expect(data, (await shadowPrepare(log, toDir: tmp.path)).bytes);
      expect(msg, contains('disimpan'));
    });

    test('pembatalan dialog dan kegagalan ditangani tanpa melempar', () async {
      expect(await shadowSaveToDownload(log: log, toDir: tmp.path, save: (n, b) async => null), contains('dibatalkan'));
      expect(await shadowSaveToDownload(log: log, toDir: tmp.path, save: (n, b) async => throw StateError('x')), contains('Gagal'));
      expect(await shadowShare(log: log, toDir: tmp.path, share: (p) async => throw StateError('x')), contains('Gagal'));
    });

    test('log kosong: tidak memanggil share/simpan', () async {
      final e = ShadowLog(Directory.systemTemp.createTempSync('shempty').path, tag: 'export');
      var called = false;
      expect(await shadowShare(log: e, toDir: tmp.path, share: (p) async => called = true), contains('kosong'));
      expect(await shadowSaveToDownload(log: e, toDir: tmp.path, save: (n, b) async { called = true; return 'x'; }), contains('kosong'));
      expect(called, isFalse);
    });
  });
}
