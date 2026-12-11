// Pembantu bersama untuk backtest historis dan evaluasi live bayangan (hanya alat evaluasi; tidak masuk APK, tidak dipakai kode aplikasi).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:saham_teori/data.dart';

const wsUrl = 'wss://api.derivws.com/trading/v1/options/ws/public';
const horizon = 24; // candle ke depan untuk menilai reversal/kelanjutan
const fillWait = 20, tradeMax = 60; // simulasi trade: tunggu fill, lalu batas waktu

/// Skenario biaya (BUKAN pengukuran: spread/slippage Deriv tidak diketahui aplikasi; ini asumsi untuk uji sensitivitas), satuan harga, pulang-pergi.
const costScenarios = {
  'XAUUSD': [0.20, 0.50, 1.00], // USD per ons: rendah / sedang / tinggi
  'BTCUSD': [5.0, 15.0, 40.0], // USD per BTC
};

class Obs {
  final String type, code, iv, ses, vol, grade, res;
  final bool oos;
  final double mfe, mae, r, risk;
  final int ts, idx, dir; // ts ms UTC candle keputusan; idx indeks candle di seri; dir +1/-1 (arah yang dinilai)
  final int sameSt, oppSt; // tahap skenario bayangan searah/berlawanan dengan setup existing (-1 = tidak ada)
  final double lag; // gerak (ATR) searah reversal dari konfirmasi sweep sampai saat tahap ini diketahui
  final int lagBars;
  double p0 = 0.5; // pembanding tanpa kejadian untuk (seri, arah)
  bool indep = false; // lolos penjarangan (independen)
  Obs(this.type, this.code, this.iv, this.ses, this.vol, this.grade, this.oos, this.res, this.mfe, this.mae, this.r, this.risk, this.ts, this.idx, this.dir,
      {this.sameSt = -1, this.oppSt = -1, this.lag = 0, this.lagBars = 0});
  bool get decided => res == 'hit' || res == 'fail';
  bool get isTrade => res == 'win' || res == 'loss' || res == 'timeout' || res == 'nofill';
  bool get filled => isTrade && res != 'nofill';
  double netR(int scen) {
    final c = (costScenarios[code]?[scen] ?? 0) / (risk > 0 ? risk : 1);
    return r - c;
  }
}

class Fwd {
  final String res;
  final double mfe, mae;
  const Fwd(this.res, this.mfe, this.mae);
}

/// Hasil maju dari penutupan candle [t] ke arah [dir]: hit = 1 ATR searah sebelum 1 ATR berlawanan (satu candle menyentuh keduanya = gagal).
/// null bila data setelah t belum cukup (disensor).
Fwd? fwd(List<Candle> d, int t, int dir, double atr) {
  if (!(atr > 0) || t + horizon > d.length - 1) return null;
  final px = d[t].c;
  var mfe = 0.0, mae = 0.0;
  String? res;
  for (var i = t + 1; i <= t + horizon; i++) {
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
  return Fwd(res ?? 'open', mfe, mae);
}

/// Simulasi trade limit di [entry]; SL/TP pertama; satu candle menyentuh keduanya = SL; TP tidak dihitung di candle fill. null bila disensor.
({String res, double r, double mfe, double mae})? trade(List<Candle> d, int t, bool buy, double entry, double sl, double tp) {
  final risk = (entry - sl).abs();
  if (!(risk > 0)) return null;
  if (t + fillWait + tradeMax > d.length - 1) return null;
  var fill = -1;
  for (var i = t + 1; i <= t + fillWait; i++) {
    if (buy ? d[i].l <= entry : d[i].h >= entry) {
      fill = i;
      break;
    }
  }
  if (fill < 0) return (res: 'nofill', r: 0.0, mfe: 0.0, mae: 0.0);
  var mfe = 0.0, mae = 0.0;
  for (var i = fill; i <= fill + tradeMax; i++) {
    final hitSl = buy ? d[i].l <= sl : d[i].h >= sl;
    final hitTp = buy ? d[i].h >= tp : d[i].l <= tp;
    final fav = (buy ? d[i].h - entry : entry - d[i].l) / risk;
    final adv = (buy ? entry - d[i].l : d[i].h - entry) / risk;
    if (fav > mfe) mfe = fav;
    if (adv > mae) mae = adv;
    if (hitSl) return (res: 'loss', r: -1.0, mfe: mfe, mae: mae);
    if (hitTp && i > fill) return (res: 'win', r: (tp - entry).abs() / risk, mfe: mfe, mae: mae);
  }
  final last = d[fill + tradeMax].c;
  return (res: 'timeout', r: (buy ? last - entry : entry - last) / risk, mfe: mfe, mae: mae);
}

Future<List<Candle>> fetchPages(String sym, int gran, int pages) async {
  final ws = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 20));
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
          if (!'$e'.contains('rate limit') || attempt == 4) rethrow; // hanya batas laju yang diulang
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
      if (first >= prevFirst) break;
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

// ---------------------------------------------------------------- statistik

String pct(double x) => '${(x * 100).toStringAsFixed(1)}%';

/// Interval Wilson 95% untuk proporsi k/n (hanya sah untuk sampel independen).
(double, double) wilson(int k, int n) {
  if (n == 0) return (0, 1);
  const z = 1.96;
  final p = k / n;
  final den = 1 + z * z / n;
  final c = (p + z * z / (2 * n)) / den;
  final h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den;
  return (math.max(0, c - h), math.min(1, c + h));
}

/// Tandai observasi independen: per (kode, TF, jenis), urut waktu, ambil satu bila jaraknya >= [gap] candle dari yang terakhir diambil
/// (arah apa pun; konservatif: kejadian berlawanan arah dalam jendela yang sama juga dibuang).
void markIndependent(List<Obs> xs, int gap) {
  final groups = <String, List<Obs>>{};
  for (final o in xs) {
    groups.putIfAbsent('${o.code}|${o.iv}|${o.type}', () => []).add(o);
  }
  for (final g in groups.values) {
    g.sort((a, b) => a.idx.compareTo(b.idx));
    var last = -1 << 40;
    for (final o in g) {
      if (o.idx - last >= gap) {
        o.indep = true;
        last = o.idx;
      }
    }
  }
}

class Ci {
  final double pt, lo, hi;
  final int blocks;
  const Ci(this.pt, this.lo, this.hi, this.blocks);
  @override
  String toString() => '${pt.toStringAsFixed(3)} [${lo.toStringAsFixed(3)}; ${hi.toStringAsFixed(3)}]';
}

/// Block bootstrap (blok = pekan kalender UTC; ketergantungan dalam pekan tetap terjaga): rasio sum(num)/sum(den) dengan blok pekan diambil ulang
/// dengan pengembalian. Deterministik (seed tetap). null bila kurang dari 5 blok atau penyebut nol.
Ci? blockBoot(List<Obs> xs, double Function(Obs) num, double Function(Obs) den, {int reps = 1000, int seed = 42}) {
  final wk = <int, List<double>>{};
  for (final o in xs) {
    final d = den(o);
    if (d == 0) continue;
    final w = wk.putIfAbsent(o.ts ~/ 604800000, () => [0.0, 0.0]);
    w[0] += num(o);
    w[1] += d;
  }
  final b = wk.values.toList();
  if (b.length < 5) return null;
  var sn = 0.0, sd = 0.0;
  for (final w in b) {
    sn += w[0];
    sd += w[1];
  }
  if (sd == 0) return null;
  final rnd = math.Random(seed);
  final rs = <double>[];
  for (var r = 0; r < reps; r++) {
    var n = 0.0, d = 0.0;
    for (var i = 0; i < b.length; i++) {
      final w = b[rnd.nextInt(b.length)];
      n += w[0];
      d += w[1];
    }
    if (d > 0) rs.add(n / d);
  }
  if (rs.length < 50) return null;
  rs.sort();
  return Ci(sn / sd, rs[(rs.length * 0.025).floor()], rs[(rs.length * 0.975).floor().clamp(0, rs.length - 1)], b.length);
}

double hitNum(Obs o) => o.res == 'hit' ? 1 : 0;
double decDen(Obs o) => o.decided ? 1 : 0;
double excessNum(Obs o) => o.decided ? (o.res == 'hit' ? 1 : 0) - o.p0 : 0;
double filledDen(Obs o) => o.filled ? 1 : 0;
double rNum(Obs o) => o.filled ? o.r : 0;
double Function(Obs) netNum(int s) => (o) => o.filled ? o.netR(s) : 0;

// ---------------------------------------------------------------- baris laporan

String ci(Ci? c) => c == null ? 'n/a (<5 blok)' : '${pct(c.pt)} [${pct(c.lo)}; ${pct(c.hi)}]';
String evRow(String label, List<Obs> all) {
  final ind = all.where((o) => o.indep).toList();
  final dInd = ind.where((o) => o.decided).toList();
  final hit = dInd.where((o) => o.res == 'hit').length;
  final (wl, wh) = wilson(hit, dInd.length);
  final dAll = all.where((o) => o.decided).length;
  final mfe = ind.isEmpty ? 0.0 : ind.map((o) => o.mfe).reduce((a, c) => a + c) / ind.length;
  final mae = ind.isEmpty ? 0.0 : ind.map((o) => o.mae).reduce((a, c) => a + c) / ind.length;
  final base = all.isNotEmpty && all.first.type.startsWith('base_');
  final ex = base ? null : blockBoot(all, excessNum, decDen);
  return '| $label | $dAll | ${dInd.length} | ${dInd.isEmpty ? '-' : pct(hit / dInd.length)} | ${dInd.isEmpty ? '-' : '${pct(wl)}–${pct(wh)}'} | '
      '${ci(blockBoot(all, hitNum, decDen))} | ${base ? '-' : (ex == null ? 'n/a' : '${(ex.pt * 100).toStringAsFixed(1)}pp [${(ex.lo * 100).toStringAsFixed(1)}; ${(ex.hi * 100).toStringAsFixed(1)}]')} | '
      '${mfe.toStringAsFixed(2)} | ${mae.toStringAsFixed(2)} |';
}

const evHead = '| kelompok | n semua | n_ind | hit (ind) | Wilson CI (ind) | hit boot (semua) | excess vs tanpa-kejadian, boot | MFE (ATR) | MAE (ATR) |\n|---|---|---|---|---|---|---|---|---|';
String trRow(String label, List<Obs> all) {
  final ind = all.where((o) => o.indep && o.filled).toList();
  final win = ind.where((o) => o.res == 'win').length, loss = ind.where((o) => o.res == 'loss').length;
  double mean(double Function(Obs) f) => ind.isEmpty ? 0 : ind.map(f).reduce((a, c) => a + c) / ind.length;
  String bc(double Function(Obs) nf) {
    final c = blockBoot(all, nf, filledDen);
    return c == null ? 'n/a' : '${c.pt.toStringAsFixed(2)} [${c.lo.toStringAsFixed(2)}; ${c.hi.toStringAsFixed(2)}]';
  }

  final mfe = mean((o) => o.mfe), mae = mean((o) => o.mae);
  return '| $label | ${all.where((o) => o.indep).length} | ${ind.length} | ${win + loss == 0 ? '-' : pct(win / (win + loss))} | ${mean((o) => o.r).toStringAsFixed(2)} | ${bc(rNum)} | '
      '${mean((o) => o.netR(0)).toStringAsFixed(2)} / ${mean((o) => o.netR(1)).toStringAsFixed(2)} / ${mean((o) => o.netR(2)).toStringAsFixed(2)} | ${bc(netNum(1))} | ${mfe.toStringAsFixed(2)} | ${mae.toStringAsFixed(2)} |';
}

const trHead = '| kelompok | n_ind sinyal | n_ind terisi | menang/(m+k) | R bruto (ind) | R bruto boot (semua) | R neto rendah/sedang/tinggi (ind) | R neto-sedang boot (semua) | MFE (R) | MAE (R) |\n|---|---|---|---|---|---|---|---|---|---|';

/// p-value satu sisi (H0: rasio <= 0) dengan block bootstrap pekan UTC: (cacah ulangan dengan rasio <= 0 + 1) / (ulangan + 1). null bila < 8 blok.
double? blockBootP(List<Obs> xs, double Function(Obs) num, double Function(Obs) den, {int reps = 2000, int seed = 7}) {
  final wk = <int, List<double>>{};
  for (final o in xs) {
    final d = den(o);
    if (d == 0) continue;
    final w = wk.putIfAbsent(o.ts ~/ 604800000, () => [0.0, 0.0]);
    w[0] += num(o);
    w[1] += d;
  }
  final b = wk.values.toList();
  if (b.length < 8) return null;
  final rnd = math.Random(seed);
  var le = 0, tot = 0;
  for (var r = 0; r < reps; r++) {
    var n = 0.0, d = 0.0;
    for (var i = 0; i < b.length; i++) {
      final w = b[rnd.nextInt(b.length)];
      n += w[0];
      d += w[1];
    }
    if (d > 0) {
      tot++;
      if (n / d <= 0) le++;
    }
  }
  return tot == 0 ? null : (le + 1) / (tot + 1);
}

/// Koreksi Holm–Bonferroni: kembalikan p yang disesuaikan, urutan sama dengan masukan (null diperlakukan p=1).
List<double> holm(List<double?> ps) {
  final m = ps.length;
  final idx = List<int>.generate(m, (i) => i)..sort((a, b) => (ps[a] ?? 1).compareTo(ps[b] ?? 1));
  final out = List<double>.filled(m, 1);
  var run = 0.0;
  for (var k = 0; k < m; k++) {
    final p = ps[idx[k]] ?? 1.0;
    run = math.max(run, math.min(1.0, (m - k) * p));
    out[idx[k]] = run;
  }
  return out;
}
