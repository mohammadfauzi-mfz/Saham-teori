// H2.1.2 — PEMBEKUAN DATA (sekali). Mengunduh candle nyata Deriv (WebSocket publik), membuang candle yang masih berjalan, menulis
// research_data/<KODE>_<TF>.csv.gz (epoch,open,high,low,close; presisi penuh). SHA-256 dan manifest dibuat oleh workflow h2_freeze.yml.
// Tidak ada data sintetis: bila satu seri gagal, tes gagal dan TIDAK ada yang dikomit. Tidak ada outcome yang dihitung.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'bt_common.dart';

class _Job {
  final String code, iv;
  final int gran, pages;
  const _Job(this.code, this.iv, this.gran, this.pages);
}

// M15 = seri OB; H1 = HTF utama (juga sumber H4 XAU via aggregate4h aplikasi); H4 BTC = H4 asli Deriv (batas UTC).
const _jobs = <_Job>[
  _Job('XAUUSD', '15m', 900, 15),
  _Job('XAUUSD', '60m', 3600, 12),
  _Job('BTCUSD', '15m', 900, 15),
  _Job('BTCUSD', '60m', 3600, 12),
  _Job('BTCUSD', '4h', 14400, 8),
];

String _sym(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';

void main() {
  test('H2.1.2 bekukan data Deriv', () async {
    final dir = Directory('research_data')..createSync(recursive: true);
    final meta = <String, Object>{'frozen_at_utc': DateTime.now().toUtc().toIso8601String(), 'series': <Object>[]};
    final fails = <String>[];
    for (final j in _jobs) {
      try {
        var d = await fetchPages(_sym(j.code), j.gran, j.pages);
        // buang candle yang masih berjalan (sama dengan aplikasi/backtest)
        if (d.isNotEmpty && d.last.t.add(ivDur(j.iv)).isAfter(DateTime.now())) d = d.sublist(0, d.length - 1);
        if (d.length < 1500) {
          fails.add('${j.code} ${j.iv}: data terlalu sedikit (${d.length} candle)');
          continue;
        }
        var bad = 0, nonMono = 0;
        for (var i = 0; i < d.length; i++) {
          final c = d[i];
          if (!(c.o.isFinite && c.h.isFinite && c.l.isFinite && c.c.isFinite)) bad++;
          if (c.h < c.l || c.h < c.o || c.h < c.c || c.l > c.o || c.l > c.c) bad++;
          if (i > 0 && d[i].t.millisecondsSinceEpoch <= d[i - 1].t.millisecondsSinceEpoch) nonMono++;
        }
        if (bad > 0 || nonMono > 0) {
          fails.add('${j.code} ${j.iv}: validasi gagal (OHLC rusak $bad, urutan waktu tidak naik $nonMono)');
          continue;
        }
        final sb = StringBuffer('epoch,open,high,low,close\n');
        for (final c in d) {
          sb.writeln('${c.t.millisecondsSinceEpoch ~/ 1000},${c.o},${c.h},${c.l},${c.c}');
        }
        File('${dir.path}/${j.code}_${j.iv}.csv.gz').writeAsBytesSync(GZipCodec(level: 9).encode(utf8.encode(sb.toString())));
        (meta['series'] as List<Object>).add({
          'file': '${j.code}_${j.iv}.csv.gz',
          'code': j.code,
          'iv': j.iv,
          'gran_s': j.gran,
          'pages_requested': j.pages,
          'candles': d.length,
          'first_epoch': d.first.t.millisecondsSinceEpoch ~/ 1000,
          'last_epoch': d.last.t.millisecondsSinceEpoch ~/ 1000,
        });
        // ignore: avoid_print
        print('beku ${j.code} ${j.iv}: ${d.length} candle ${d.first.t.toUtc().toIso8601String()} .. ${d.last.t.toUtc().toIso8601String()}');
      } catch (e) {
        fails.add('${j.code} ${j.iv}: GAGAL unduh Deriv (${e.runtimeType}: $e)');
      }
    }
    meta['failures'] = fails;
    File('${dir.path}/freeze_meta.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(meta));
    expect(fails, isEmpty, reason: fails.join('; '));
  }, timeout: const Timeout(Duration(minutes: 40)));
}
