// Kemudahan ekspor Shadow Log (hanya penyajian berkas): bagikan lewat share sheet Android atau simpan lewat Storage Access Framework (SAF).
// Isi berkas = hasil ShadowExport.exportMerged() apa adanya (byte-identik); tidak mengubah format, pencatatan, atau data log.
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'shadowlog.dart';

/// Hasil ekspor siap dikirim: jalur berkas, jumlah rekaman, isi berkas (byte).
class ShadowFile {
  final String path;
  final int count;
  final Uint8List bytes;
  const ShadowFile(this.path, this.count, this.bytes);
}

/// Menulis ulang shadow_export.jsonl (ditimpa, bukan ditambah → tanpa duplikasi) lalu membaca byte-nya.
Future<ShadowFile> shadowPrepare(ShadowLog log, {String? toDir}) async {
  final (path, n) = await log.exportMerged(toDir: toDir);
  final bytes = n == 0 ? Uint8List(0) : await File(path).readAsBytes();
  return ShadowFile(path, n, bytes);
}

typedef ShareFn = Future<void> Function(String path);
typedef SaveFn = Future<String?> Function(String fileName, Uint8List bytes);

Future<void> _realShare(String path) async {
  await Share.shareXFiles([XFile(path, mimeType: 'application/json', name: 'shadow_export.jsonl')], subject: 'shadow_export.jsonl');
}

Future<String?> _realSave(String fileName, Uint8List bytes) =>
    FilePicker.platform.saveFile(dialogTitle: 'Simpan log bayangan', fileName: fileName, bytes: bytes, type: FileType.any);

/// Bagikan lewat share sheet. Mengembalikan pesan untuk pengguna; tidak pernah melempar.
Future<String> shadowShare({ShadowLog? log, String? toDir, ShareFn? share}) async {
  try {
    final f = await shadowPrepare(log ?? await ShadowLog.app(tag: 'export'), toDir: toDir);
    if (f.count == 0) return 'Log bayangan masih kosong';
    await (share ?? _realShare)(f.path);
    return '${f.count} rekaman dibagikan';
  } catch (e) {
    return 'Gagal membagikan: ${e.runtimeType}';
  }
}

/// Simpan lewat dialog "Simpan sebagai" Android (SAF; pilih mis. folder Download). Tidak pernah melempar.
Future<String> shadowSaveToDownload({ShadowLog? log, String? toDir, SaveFn? save}) async {
  try {
    final f = await shadowPrepare(log ?? await ShadowLog.app(tag: 'export'), toDir: toDir);
    if (f.count == 0) return 'Log bayangan masih kosong';
    final r = await (save ?? _realSave)('shadow_export.jsonl', f.bytes);
    if (r == null) return 'Penyimpanan dibatalkan';
    return '${f.count} rekaman disimpan';
  } catch (e) {
    return 'Gagal menyimpan: ${e.runtimeType}';
  }
}
