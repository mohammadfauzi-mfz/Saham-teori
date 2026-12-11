// Phase 1B: backtest HISTORIS NYATA (Deriv) untuk Confluence Engine, mode bayangan. Dijalankan HANYA oleh workflow backtest.yml
// (`flutter test tool/backtest_real_test.dart`); tidak masuk APK dan tidak dijalankan oleh `flutter test` biasa (hanya folder test/).
// Tanpa data sintetis: bila unduhan Deriv gagal, seri itu dilaporkan GAGAL dan tidak ada angka yang dikarang.
// Tidak ada optimasi parameter (semua parameter = bawaan Phase 0, ditetapkan sebelum melihat data). Pembagian waktu 60%/40%
// (observasi/out-of-sample) hanya untuk memeriksa kestabilan, bukan untuk memilih parameter.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/confluence.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/liqsample.dart' show liqSession;
import 'package:saham_teori/smc.dart';

const _url = 'wss://api.derivws.com/trading/v1/options/ws/public';
const _horizon = 24; // candle ke depan untuk menilai reversal/kelanjutan
const _fillWait = 20, _tradeMax = 60; // simulasi trade: tunggu fill, lalu batas waktu
const _budget = Duration(minutes: 30); // batas waktu total analisis (tidak ada pekerjaan tak terbatas)

class _Ser {
  final String code, iv;
  final int gran, pages, stride;
  final bool agg4h; // H4 emas disusun dari H1 (sama dengan aplikasi)
  const _Ser(this.code, this.iv, this.gran, this.pages, this.stride, {this.agg4h = false});
}

const _series = [
  _Ser('XAUUSD', '5m', 300, 15, 3),
  _Ser('XAUUSD', '15m', 900, 15, 2),
  _Ser('XAUUSD', '60m', 3600, 10, 1),
  _Ser('XAUUSD', '4h', 3600, 12, 1, agg4h: true),
  _Ser('BTCUSD', '5m', 300, 15, 3),
  _Ser('BTCUSD', '15m', 900, 15, 2),
  _Ser('BTCUSD', '60m', 3600, 10, 1),
  _Ser('BTCUSD', '4h', 14400, 8, 1),
];

class _Obs {
  final String type, code, iv, ses, vol, grade;
  final bool oos, primary;
  final String res; // hit | fail | open (jenis kejadian) atau win | loss | timeout (jenis trade)
  final double mfe, mae, r;
  const _Obs(this.type, this.code, this.iv, this.ses, this.vol, this.grade, this.oos, this.primary, this.res, this.mfe, this.mae, this.r);
}

class _Fwd {
  final String res;
  final double mfe, mae;
  const _Fwd(this.res, this.mfe, this.mae);
}

/// Hasil maju dari penutupan candle [t] ke arah [dir] (+1/-1): hit = bergerak 1 ATR searah sebelum 1 ATR berlawanan. Satu candle yang
/// menyentuh keduanya dihitung gagal (konservatif). null bila data setelah t belum mencukupi (disensor, tidak dihitung).
_Fwd? _fwd(List<Candle> d, int t, int dir, double atr) {
  if (!(atr > 0) || t + _horizon > d.length - 1) return null;
  final px = d[t].c;
  var mfe = 0.0, mae = 0.0;
  String? res;
  for (var i = t + 1; i <= t + _horizon; i++) {
    final fav = dir > 0 ? (d[i].h - px) / atr : (px - d[i].l) / atr;
    final adv = dir > 0 ? (px - d[i].l) / atr : (d[i].h - px) / atr;
    if (res == null) {
      if (adv >= 1) {
        res = 'fail';
      } else if (fav >= 1) {
        res = 'hit';
      }
    }
    if (fav > mfe) mfe = fav;
    if (adv > mae) mae = adv;
  }
  return _Fwd(res ?? 'open', mfe, mae);
}

/// Simulasi trade limit di [entry]; SL/TP pertama yang tersentuh; satu candle menyentuh keduanya = SL. null bila disensor.
({String res, double r, double mfe, double mae})? _trade(List<Candle> d, int t, bool buy, double entry, double sl, double tp) {
  final risk = (entry - sl).abs();
  if (!(risk > 0)) return null;
  if (t + _fillWait + _tradeMax > d.length - 1) return null;
  var fill = -1;
  for (var i = t + 1; i <= t + _fillWait; i++) {
    if (buy ? d[i].l <= entry : d[i].h >= entry) {
      fill = i;
      break;
    }
  }
  if (fill < 0) return (res: 'nofill', r: 0, mfe: 0, mae: 0);
  var mfe = 0.0, mae = 0.0;
  for (var i = fill; i <= fill + _tradeMax; i++) {
    final hitSl = buy ? d[i].l <= sl : d[i].h >= sl;
    final hitTp = buy ? d[i].h >= tp : d[i].l <= tp;
    final fav = (buy ? d[i].h - entry : entry - d[i].l) / risk;
    final adv = (buy ? entry - d[i].l : d[i].h - entry) / risk;
    if (fav > mfe) mfe = fav;
    if (adv > mae) mae = adv;
    if (hitSl) return (res: 'loss', r: -1.0, mfe: mfe, mae: mae);
    if (hitTp && i > fill) return (res: 'win', r: (tp - entry).abs() / risk, mfe: mfe, mae: mae);
  }
  final last = d[fill + _tradeMax].c;
  return (res: 'timeout', r: (buy ? last - entry : entry - last) / risk, mfe: mfe, mae: mae);
}

Future<List<Candle>> _fetch(String sym, int gran, int pages) async {
  final ws = await WebSocket.connect(_url).timeout(const Duration(seconds: 20));
  final pend = <int, Completer<Map>>{};
  void failAll(Object e) {
    for (final c in pend.values) {
      if (!c.isCompleted) c.completeError(e);
    }
    pend.clear();
  }

  ws.listen((m) {
    try {
      final j = jsonDecode(m as String) as Map;
      final id = j['req_id'];
      final c = id is num ? pend.remove(id.toInt()) : null;
      if (c == null || c.isCompleted) return;
      if (j['error'] != null) {
        c.completeError(Exception('${j['error']['message']}'));
      } else {
        c.complete(j);
      }
    } catch (_) {}
  }, onError: failAll, onDone: () => failAll(Exception('koneksi terputus')));
  try {
    final byEpoch = <int, Candle>{};
    Object end = 'latest';
    var prevFirst = 1 << 40;
    for (var pg = 0; pg < pages; pg++) {
      Map? j;
      for (var attempt = 0; attempt < 5 && j == null; attempt++) {
        final rid = pg * 10 + attempt + 1;
        final c = Completer<Map>();
        pend[rid] = c;
        ws.add(jsonEncode({'ticks_history': sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': gran, 'req_id': rid}));
        try {
          j = await c.future.timeout(const Duration(seconds: 40));
        } catch (e) {
          if (!'$e'.contains('rate limit') || attempt == 4) rethrow; // hanya batas laju yang diulang; kesalahan lain = gagal apa adanya
          await Future<void>.delayed(Duration(seconds: 20 * (attempt + 1)));
        }
      }
      final cs = (j!['candles'] as List?) ?? const [];
      if (cs.isEmpty) break;
      for (final x in cs) {
        final e = (x['epoch'] as num).toInt();
        byEpoch[e] = Candle(DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true), (x['open'] as num).toDouble(), (x['high'] as num).toDouble(),
            (x['low'] as num).toDouble(), (x['close'] as num).toDouble(), 0);
      }
      final first = (cs.first['epoch'] as num).toInt();
      end = first - 1;
      if (first >= prevFirst) break; // tidak ada kemajuan ke masa lalu
      prevFirst = first;
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    }
    final keys = byEpoch.keys.toList()..sort();
    return [for (final k in keys) byEpoch[k]!];
  } finally {
    try {
      await ws.close();
    } catch (_) {}
  }
}

String _pct(double x) => '${(x * 100).toStringAsFixed(1)}%';

/// Interval Wilson 95% untuk proporsi k/n.
String _wilson(int k, int n) {
  if (n == 0) return '-';
  const z = 1.96;
  final p = k / n;
  final den = 1 + z * z / n;
  final c = (p + z * z / (2 * n)) / den;
  final h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den;
  return '${_pct(math.max(0, c - h))}–${_pct(math.min(1, c + h))}';
}

String _rowEvent(String label, List<_Obs> xs) {
  final hit = xs.where((o) => o.res == 'hit').length, fail = xs.where((o) => o.res == 'fail').length, open = xs.length - hit - fail;
  final dec = hit + fail;
  final mfe = xs.isEmpty ? 0.0 : xs.map((o) => o.mfe).reduce((a, b) => a + b) / xs.length;
  final mae = xs.isEmpty ? 0.0 : xs.map((o) => o.mae).reduce((a, b) => a + b) / xs.length;
  return '| $label | ${xs.length} | $hit | $fail | $open | ${dec == 0 ? '-' : _pct(hit / dec)} | ${_wilson(hit, dec)} | ${mfe.toStringAsFixed(2)} | ${mae.toStringAsFixed(2)} |';
}

String _rowTrade(String label, List<_Obs> xs) {
  final f = xs.where((o) => o.res != 'nofill').toList();
  final win = f.where((o) => o.res == 'win').length, loss = f.where((o) => o.res == 'loss').length, to = f.where((o) => o.res == 'timeout').length;
  final dec = win + loss;
  final avgR = f.isEmpty ? 0.0 : f.map((o) => o.r).reduce((a, b) => a + b) / f.length;
  final mfe = f.isEmpty ? 0.0 : f.map((o) => o.mfe).reduce((a, b) => a + b) / f.length;
  final mae = f.isEmpty ? 0.0 : f.map((o) => o.mae).reduce((a, b) => a + b) / f.length;
  return '| $label | ${xs.length} | ${f.length} | $win | $loss | $to | ${dec == 0 ? '-' : _pct(win / dec)} | ${_wilson(win, dec)} | ${avgR.toStringAsFixed(2)} | ${mfe.toStringAsFixed(2)} | ${mae.toStringAsFixed(2)} |';
}

const _evHead = '| kelompok | n | hit | gagal | belum putus | hit/(hit+gagal) | CI95 | rata MFE (ATR) | rata MAE (ATR) |\n|---|---|---|---|---|---|---|---|---|';
const _trHead = '| kelompok | n | terisi | menang | kalah | timeout | menang/(m+k) | CI95 | rata R | rata MFE (R) | rata MAE (R) |\n|---|---|---|---|---|---|---|---|---|---|---|';

void main() {
  test('backtest historis nyata Deriv (bayangan, tanpa data sintetis)', () async {
    final started = DateTime.now();
    final obs = <_Obs>[];
    final cover = <String>[];
    final fails = <String>[];
    var truncated = false;
    final nowUtc = DateTime.now().toUtc();

    for (final s in _series) {
      if (DateTime.now().difference(started) > _budget) {
        truncated = true;
        fails.add('${s.code} ${s.iv}: DILEWATI (batas waktu ${_budget.inMinutes} menit tercapai)');
        continue;
      }
      List<Candle> all;
      try {
        final sym = isCrypto(s.code) ? 'cry${s.code}' : 'frx${s.code}';
        var raw = await _fetch(sym, s.gran, s.pages);
        if (s.agg4h) raw = aggregate4h(raw);
        all = raw;
      } catch (e) {
        fails.add('${s.code} ${s.iv}: GAGAL unduh Deriv (${e.runtimeType}: $e)');
        continue;
      }
      // buang candle yang belum selesai
      if (all.isNotEmpty && all.last.t.add(ivDur(s.iv)).isAfter(nowUtc)) all = all.sublist(0, all.length - 1);
      if (all.length < 400) {
        fails.add('${s.code} ${s.iv}: data terlalu sedikit (${all.length} candle)');
        continue;
      }
      cover.add('| ${s.code} | ${s.iv} | ${all.length} | ${all.first.t.toIso8601String()} | ${all.last.t.toIso8601String()} | stride ${s.stride} |');

      final warm = 300;
      final split = warm + ((all.length - warm) * 0.6).floor(); // 60% pertama = observasi, 40% terakhir = out-of-sample
      final seen = <String>{};
      for (var t = warm; t < all.length - 1; t += s.stride) {
        if (DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('${s.code} ${s.iv}: dipotong di candle $t/${all.length} (batas waktu)');
          break;
        }
        final w = all.sublist(math.max(0, t - 599), t + 1); // hanya data sampai t: tanpa look-ahead
        final sm = analyzeSmc(w, idx: false);
        if (sm == null) continue;
        final v = shadowAnalyze(w, sm, iv: s.iv);
        final atr = v.vol.atr;
        final ses = liqSession(all[t].t);
        final vol = v.vol.regime.name;
        final oos = t >= split;

        void ev(String type, int dir, String grade, bool primary) {
          final f = _fwd(all, t, dir, atr);
          if (f == null) return;
          obs.add(_Obs(type, s.code, s.iv, ses, vol, grade, oos, primary, f.res, f.mfe, f.mae, 0));
        }

        // pembanding tak bersyarat (tanpa kejadian) pada tiap langkah, kedua arah
        ev('base_up', 1, '-', true);
        ev('base_dn', -1, '-', true);

        for (final sg in v.signals) {
          final dir = sg.bullReversal ? 1 : -1;
          final grades = <String>['sweep'];
          if (sg.grade == SweepGrade.displacementOnly) grades.add('displacementOnly');
          if (sg.grade == SweepGrade.choch) grades.add('choch');
          if (sg.grade == SweepGrade.mss) grades.addAll(['choch', 'mss']);
          for (final g in grades) {
            final key = '${sg.id}|$g';
            if (!seen.add(key)) continue;
            ev('sw_$g', dir, g, sg.primary);
          }
        }
        for (final b in v.map.breakouts) {
          if (!seen.add('bo|${b.id}')) continue;
          ev('breakout', b.high ? 1 : -1, '-', true);
        }
        for (final c in v.cases) {
          if (c.stage != LiqStage.entrySetup || c.invalidated || c.entry == null || c.sl == null || c.target == null) continue;
          if (!seen.add('en|${c.id}|${c.bull}')) continue;
          final r = _trade(all, t, c.bull, c.entry!, c.sl!, c.target!);
          if (r == null) continue;
          obs.add(_Obs('entry_setup', s.code, s.iv, ses, vol, c.grade?.name ?? '-', oos, true, r.res, r.mfe, r.mae, r.r));
        }
        final u = sm.setup;
        if (u != null) {
          final cmp = compareWithExisting(sm, v);
          if (seen.add('ex|${u.buy}|${u.entry}|${u.sl}')) {
            final r = _trade(all, t, u.buy, u.entry, u.sl, u.tp1);
            if (r != null) {
              obs.add(_Obs('ex_${cmp.agreement.name}', s.code, s.iv, ses, vol, '-', oos, true, r.res, r.mfe, r.mae, r.r));
            }
          }
        }
      }
    }

    // ---------- laporan ----------
    final b = StringBuffer();
    b.writeln('# Backtest bayangan Confluence Engine — data NYATA Deriv');
    b.writeln('\nDibuat: ${nowUtc.toIso8601String()} (UTC). Parameter = bawaan Phase 0, tidak dioptimasi. Horizon kejadian: $_horizon candle; hit = 1 ATR searah sebelum 1 ATR berlawanan (satu candle menyentuh keduanya = gagal). Trade: limit di entry, tunggu fill ≤$_fillWait candle, maksimum $_tradeMax candle, SL=-1R, SL dan TP di candle sama = SL. Tanpa spread/slippage/komisi.');
    b.writeln('\n## Cakupan data\n\n| instrumen | TF | candle | awal (UTC) | akhir (UTC) | langkah |\n|---|---|---|---|---|---|');
    for (final c in cover) {
      b.writeln(c);
    }
    if (fails.isNotEmpty) {
      b.writeln('\n## Kegagalan / keterbatasan\n');
      for (final f in fails) {
        b.writeln('- $f');
      }
    }
    if (truncated) b.writeln('\n**Analisis dipotong oleh batas waktu: hasil tidak mencakup seluruh data.**');
    b.writeln('\nCatatan statistik: observasi saling tumpang tindih (horizon sama, beberapa kejadian berdekatan) sehingga CI di bawah terlalu sempit; sampel kecil tidak boleh dibaca sebagai bukti.');

    final codes = obs.map((o) => o.code).toSet().toList()..sort();
    const evTypes = ['base_up', 'base_dn', 'sw_sweep', 'sw_displacementOnly', 'sw_choch', 'sw_mss', 'breakout'];
    for (final code in codes) {
      b.writeln('\n## $code — kejadian (primer)\n\nsweep: reversal ke arah berlawanan sweep; breakout: kelanjutan searah penembusan; base_*: pembanding tanpa kejadian (arah acak).');
      for (final dim in ['all', 'tf', 'ses', 'vol', 'half']) {
        b.writeln('\n### per ${dim == 'all' ? 'keseluruhan' : dim == 'tf' ? 'timeframe' : dim == 'ses' ? 'sesi (UTC)' : dim == 'vol' ? 'regime volatilitas' : 'periode (observasi/OOS)'}\n\n$_evHead');
        for (final ty in evTypes) {
          final xs = obs.where((o) => o.code == code && o.type == ty && o.primary).toList();
          final keyOf = (_Obs o) => dim == 'all' ? 'semua' : dim == 'tf' ? o.iv : dim == 'ses' ? o.ses : dim == 'vol' ? o.vol : (o.oos ? 'OOS' : 'observasi');
          final ks = xs.map(keyOf).toSet().toList()..sort();
          for (final k in ks) {
            b.writeln(_rowEvent('$ty • $k', xs.where((o) => keyOf(o) == k).toList()));
          }
        }
      }
      b.writeln('\n## $code — trade simulasi (ENTRY SETUP bayangan vs setup existing)\n');
      for (final dim in ['all', 'tf', 'half']) {
        b.writeln('\n### per ${dim == 'all' ? 'keseluruhan' : dim == 'tf' ? 'timeframe' : 'periode (observasi/OOS)'}\n\n$_trHead');
        for (final ty in ['entry_setup', 'ex_aligned', 'ex_weakShadow', 'ex_conflict']) {
          final xs = obs.where((o) => o.code == code && o.type == ty).toList();
          final keyOf = (_Obs o) => dim == 'all' ? 'semua' : dim == 'tf' ? o.iv : (o.oos ? 'OOS' : 'observasi');
          final ks = xs.map(keyOf).toSet().toList()..sort();
          for (final k in ks) {
            b.writeln(_rowTrade('$ty • $k', xs.where((o) => keyOf(o) == k).toList()));
          }
        }
      }
    }
    if (codes.isEmpty) b.writeln('\n**Tidak ada data nyata yang berhasil diunduh/dianalisis: tidak ada hasil.**');

    final dir = Directory('backtest_out')..createSync(recursive: true);
    File('backtest_out/report.md').writeAsStringSync(b.toString());
    File('backtest_out/obs.json').writeAsStringSync(jsonEncode([
      for (final o in obs) [o.type, o.code, o.iv, o.ses, o.vol, o.grade, o.oos, o.primary, o.res, o.mfe, o.mae, o.r]
    ]));
    // ignore: avoid_print
    print('BACKTEST selesai: obs=${obs.length} gagal=${fails.length} dipotong=$truncated dir=${dir.path}');
    expect(codes.isNotEmpty, true, reason: 'tidak ada data Deriv nyata yang berhasil diproses: ${fails.join('; ')}');
  }, timeout: const Timeout(Duration(minutes: 36)));
}
