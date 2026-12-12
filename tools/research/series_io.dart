// I/O seri candle + SHA-256 murni Dart + pembekuan tanpa overwrite. Tanpa dependency ke simulasi outcome.
import 'dart:convert';
import 'dart:io';
import 'package:saham_teori/data.dart';

const _k = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74,
  0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d,
  0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e,
  0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
  0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF;

/// SHA-256 (heksadesimal huruf kecil) murni Dart.
String sha256Hex(List<int> data) {
  final h = <int>[0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
  final len = data.length;
  final padLen = ((len + 9 + 63) ~/ 64) * 64;
  final m = List<int>.filled(padLen, 0);
  for (var i = 0; i < len; i++) {
    m[i] = data[i] & 0xFF;
  }
  m[len] = 0x80;
  final bits = len * 8;
  for (var i = 0; i < 8; i++) {
    m[padLen - 1 - i] = (bits >> (8 * i)) & 0xFF;
  }
  final w = List<int>.filled(64, 0);
  for (var off = 0; off < padLen; off += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = (m[off + 4 * i] << 24) | (m[off + 4 * i + 1] << 16) | (m[off + 4 * i + 2] << 8) | m[off + 4 * i + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xFFFFFFFF;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xFFFFFFFF;
    }
    h[0] = (h[0] + a) & 0xFFFFFFFF;
    h[1] = (h[1] + b) & 0xFFFFFFFF;
    h[2] = (h[2] + c) & 0xFFFFFFFF;
    h[3] = (h[3] + d) & 0xFFFFFFFF;
    h[4] = (h[4] + e) & 0xFFFFFFFF;
    h[5] = (h[5] + f) & 0xFFFFFFFF;
    h[6] = (h[6] + g) & 0xFFFFFFFF;
    h[7] = (h[7] + hh) & 0xFFFFFFFF;
  }
  return h.map((x) => x.toRadixString(16).padLeft(8, '0')).join();
}

/// CSV `epoch,open,high,low,close` (epoch detik; double penuh).
String candlesToCsv(List<Candle> d) {
  final sb = StringBuffer('epoch,open,high,low,close\n');
  for (final c in d) {
    sb.writeln('${c.t.millisecondsSinceEpoch ~/ 1000},${c.o},${c.h},${c.l},${c.c}');
  }
  return sb.toString();
}

List<Candle> parseCandlesCsv(String text) {
  final out = <Candle>[];
  final lines = const LineSplitter().convert(text);
  for (final l in lines.skip(1)) {
    if (l.trim().isEmpty) continue;
    final p = l.split(',');
    out.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]), double.parse(p[4]), 0));
  }
  return out;
}

List<int> gzipText(String s) => GZipCodec(level: 9).encode(utf8.encode(s));
String gunzipText(List<int> b) => utf8.decode(GZipCodec().decode(b));
List<Candle> loadCandlesGz(String path) => parseCandlesCsv(gunzipText(File(path).readAsBytesSync()));

/// Menulis berkas beku ke folder BARU. Menolak bila folder sudah ada dan tidak kosong, atau berkas sudah ada (tanpa overwrite).
/// Menulis SHA256SUMS dan manifest.json (sha256 + ukuran tiap berkas + [meta]). Mengembalikan manifest.
Map<String, Object> writeFrozen(String dirPath, Map<String, List<int>> files, Map<String, Object> meta) {
  final dir = Directory(dirPath);
  if (dir.existsSync() && dir.listSync().isNotEmpty) {
    throw StateError('folder beku sudah ada dan tidak kosong: $dirPath (tidak boleh menimpa)');
  }
  dir.createSync(recursive: true);
  final entries = <Map<String, Object>>[];
  final sums = StringBuffer();
  for (final e in files.entries) {
    final f = File('$dirPath/${e.key}');
    if (f.existsSync()) throw StateError('berkas sudah ada: ${f.path}');
    f.writeAsBytesSync(e.value);
    final hx = sha256Hex(e.value);
    entries.add({'file': e.key, 'sha256': hx, 'bytes': e.value.length});
    sums.writeln('$hx  ${e.key}');
  }
  File('$dirPath/SHA256SUMS').writeAsStringSync(sums.toString());
  final manifest = <String, Object>{...meta, 'files': entries};
  File('$dirPath/manifest.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));
  return manifest;
}
