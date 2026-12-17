// ORB Tahap 4b — PILOT BASELINE (riset; tanpa SMC, tanpa kode aplikasi, tanpa sinyal/notifikasi).
// Konfigurasi konfirmatori terdaftar: A.ST.O15 (XPS) dan B.FP nilai tengah (XCL) pada XLO, XNY (XAUUSD) dan BU (BTCUSD).
// Semua hasil: EKSEKUSI=ESTIMASI (bar-based), data Deriv API belum divalidasi terhadap MT5 => INDIKATIF.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'bt_common.dart' show wsUrl, costScenarios;
import 'orb_inventory_test.dart' show Ws, utc, kV, kT, kN, kA;

const xauS = 'frxXAUUSD', btcS = 'cryBTCUSD';
const g5 = 300;

class Bar {
  final int t;
  final double o, h, l, c;
  Bar(this.t, this.o, this.h, this.l, this.c);
}

// ------------------------------------------------------------------ data
class Quarantine {
  int raw = 0, dupSame = 0, dupConflict = 0, misaligned = 0, badOhlc = 0;
  final List<String> notes = [];
}

class Dataset5 {
  final String sym;
  final Map<int, Bar> bars = {};
  final q = Quarantine();
  int pages = 0;
  bool startReached = false;
  String? fetchNote;
  Dataset5(this.sym);
}

Future<Dataset5> fetchM5(String sym, {bool explicitEnd = false}) async {
  final d = Dataset5(sym);
  final rows = <List<num>>[]; // epoch,o,h,l,c (mentah, urutan diterima)
  Ws? w;
  Object end = explicitEnd ? DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 : 'latest';
  var prevFirst = 1 << 40;
  var reconnects = 0;
  var cnt = 5000;
  try {
    w = await Ws.open();
    for (var pg = 0; pg < 80; pg++) {
      Map j;
      try {
        j = await w!.req({'ticks_history': sym, 'adjust_start_time': 1, 'count': cnt, 'end': end, 'start': 1, 'style': 'candles', 'granularity': g5}, timeoutS: 60);
      } catch (e) {
        if (reconnects >= 8) {
          d.fetchNote = 'berhenti di halaman $pg: $e';
          break;
        }
        reconnects++;
        if ('$e'.toLowerCase().contains('timed out') && cnt > 1000) cnt = cnt ~/ 2;
        await w!.close();
        await Future<void>.delayed(Duration(seconds: 15 * reconnects));
        w = await Ws.open();
        pg--;
        continue;
      }
      final cs = (j['candles'] as List?) ?? const [];
      if (cs.isEmpty) {
        d.startReached = true;
        break;
      }
      d.pages++;
      for (final x in cs) {
        rows.add([(x['epoch'] as num), (x['open'] as num), (x['high'] as num), (x['low'] as num), (x['close'] as num)]);
      }
      final first = (cs.first['epoch'] as num).toInt();
      if (first >= prevFirst) {
        d.startReached = true;
        break;
      }
      prevFirst = first;
      end = first - 1;
      if (cnt < 5000) cnt = math.min(5000, cnt * 2);
      await Future<void>.delayed(const Duration(milliseconds: 2200));
    }
  } catch (e) {
    d.fetchNote = 'koneksi: $e';
  } finally {
    await w?.close();
  }
  // validasi + karantina (TIDAK membulatkan timestamp)
  final first = <int, List<num>>{};
  final conflict = <int>{};
  for (final r in rows) {
    d.q.raw++;
    final e = r[0].toInt();
    if (e % g5 != 0) {
      d.q.misaligned++;
      if (d.q.notes.length < 40) d.q.notes.add('${utc(e)} (e%300=${e % g5}) o=${r[1]} h=${r[2]} l=${r[3]} c=${r[4]}');
      continue;
    }
    final o = r[1].toDouble(), h = r[2].toDouble(), l = r[3].toDouble(), c = r[4].toDouble();
    if (!(l <= math.min(o, c) && math.max(o, c) <= h && l > 0)) {
      d.q.badOhlc++;
      conflict.add(e);
      continue;
    }
    final p = first[e];
    if (p == null) {
      first[e] = r;
    } else if (p[1] == r[1] && p[2] == r[2] && p[3] == r[3] && p[4] == r[4]) {
      d.q.dupSame++;
    } else {
      d.q.dupConflict++;
      conflict.add(e);
    }
  }
  for (final e in first.keys) {
    if (conflict.contains(e)) continue;
    final r = first[e]!;
    d.bars[e] = Bar(e, r[1].toDouble(), r[2].toDouble(), r[3].toDouble(), r[4].toDouble());
  }
  return d;
}

// ------------------------------------------------------------------ sesi
class Sess {
  final String ds, key;
  final int open, close; // epoch UTC
  final List<Bar?> bars;
  bool valid = false;
  String why = '';
  double O = 0, H = 0, L = 0, C = 0;
  double stretch = double.nan;
  bool oos = false;
  Sess(this.ds, this.key, this.open, this.close, this.bars);
}

class DsDef {
  final String name, sym, zone;
  final int h, m, ch, cm; // jam buka/tutup lokal
  final bool weekdaysOnly, fullDayUtc;
  DsDef(this.name, this.sym, this.zone, this.h, this.m, this.ch, this.cm, this.weekdaysOnly, {this.fullDayUtc = false});
}

List<Sess> buildSessions(DsDef def, Dataset5 data) {
  final keys = data.bars.keys.toList()..sort();
  final out = <Sess>[];
  if (keys.isEmpty) return out;
  final firstD = DateTime.fromMillisecondsSinceEpoch(keys.first * 1000, isUtc: true);
  final lastD = DateTime.fromMillisecondsSinceEpoch(keys.last * 1000, isUtc: true);
  var day = DateTime.utc(firstD.year, firstD.month, firstD.day).subtract(const Duration(days: 1));
  final end = DateTime.utc(lastD.year, lastD.month, lastD.day).add(const Duration(days: 1));
  final loc = tz.getLocation(def.zone);
  while (!day.isAfter(end)) {
    final y = day.year, mo = day.month, dd = day.day;
    final lw = tz.TZDateTime(loc, y, mo, dd).weekday;
    if (!(def.weekdaysOnly && lw > 5)) {
      final op = tz.TZDateTime(loc, y, mo, dd, def.h, def.m).toUtc().millisecondsSinceEpoch ~/ 1000;
      final cl = def.fullDayUtc ? op + 86400 : tz.TZDateTime(loc, y, mo, dd, def.ch, def.cm).toUtc().millisecondsSinceEpoch ~/ 1000;
      if (op >= keys.first && cl <= keys.last + g5) {
        final n = (cl - op) ~/ g5;
        final bs = List<Bar?>.generate(n, (i) => data.bars[op + i * g5]);
        out.add(Sess(def.name, '$y-${mo.toString().padLeft(2, '0')}-${dd.toString().padLeft(2, '0')}', op, cl, bs));
      }
    }
    day = day.add(const Duration(days: 1));
  }
  // validasi
  for (final s in out) {
    final n = s.bars.length;
    final present = s.bars.where((b) => b != null).length;
    if (present < (n * 0.95).ceil()) {
      s.why = 'kurang_bar($present/$n)';
      continue;
    }
    if (s.bars[0] == null || s.bars[1] == null || s.bars[2] == null) {
      s.why = 'OR_tidak_lengkap';
      continue;
    }
    var h = -1e18, l = 1e18;
    for (final b in s.bars) {
      if (b == null) continue;
      h = math.max(h, b.h);
      l = math.min(l, b.l);
    }
    s.O = s.bars[0]!.o;
    s.H = h;
    s.L = l;
    s.C = s.bars.lastWhere((b) => b != null)!.c;
    if (!(s.L <= math.min(s.O, s.C) && math.max(s.O, s.C) <= s.H)) {
      s.why = 'OHLC_tidak_valid';
      continue;
    }
    s.valid = true;
  }
  return out;
}

/// Stretch (rata-rata 10 sesi valid sebelumnya yang sama dari min(H-O, O-L)); TS untuk sesi, TD untuk BU (hari UTC) — mekanisnya sama.
void computeStretch(List<Sess> ss) {
  final prev = <Sess>[];
  for (final s in ss) {
    if (!s.valid) continue;
    final win = prev.where((p) => s.open - p.open <= 15 * 86400).toList();
    if (win.length >= 10) {
      final last = win.sublist(win.length - 10);
      s.stretch = last.map((p) => math.min(p.H - p.O, p.O - p.L)).reduce((a, b) => a + b) / 10;
    }
    prev.add(s);
  }
}

// ------------------------------------------------------------------ simulasi
class Cfg {
  final String fam; // A | B
  final int orBars; // A: 3 (O15) atau 0 (O0); B: 0
  final String dist; // ST | FP
  final double fp; // fraksi Open untuk FP
  final String exit; // XPS | XCL
  Cfg(this.fam, this.orBars, this.dist, this.fp, this.exit);
  String id(String ds) => 'ORB1.$fam.$ds.${orBars == 3 ? 'O15' : 'O0'}.${dist == 'ST' ? 'ST' : 'FP${(fp * 10000).round()}bp'}.${exit}';
}

class Trade {
  final String ds, sess;
  final int tIn, tOut;
  final int dir; // +1/-1
  final double entry, exitP, gross, open, r0;
  final double mae, mfe;
  final bool amb, gap, stopHit, backOrigin, oos;
  Trade(this.ds, this.sess, this.tIn, this.tOut, this.dir, this.entry, this.exitP, this.gross, this.open, this.r0, this.mae, this.mfe, this.amb, this.gap, this.stopHit, this.backOrigin, this.oos);
  double net(double cost) => gross - cost;
}

class SimOut {
  Trade? trade;
  bool ambiguous = false;
  int? ambBar; // epoch candle M5 ambigu (untuk pencarian M1)
}

/// m1: peta epochBarM5 -> daftar 5 candle M1 lengkap (null bila tidak tersedia/tidak lengkap). amb: 'AC' | 'AM'.
SimOut simulate(Sess s, Cfg cf, String amb, Map<int, List<Bar>?> m1) {
  final out = SimOut();
  final bars = s.bars;
  final n = bars.length;
  final O = s.O;
  double buy, sell;
  int start;
  if (cf.fam == 'A') {
    double oh, ol;
    if (cf.orBars == 3) {
      oh = math.max(bars[0]!.h, math.max(bars[1]!.h, bars[2]!.h));
      ol = math.min(bars[0]!.l, math.min(bars[1]!.l, bars[2]!.l));
      start = 3;
    } else {
      oh = O;
      ol = O;
      start = 0;
    }
    final d = cf.dist == 'ST' ? s.stretch : cf.fp * O;
    if (d.isNaN) return out;
    buy = oh + d;
    sell = ol - d;
  } else {
    final d = cf.dist == 'ST' ? s.stretch : cf.fp * O;
    if (d.isNaN) return out;
    buy = O + d;
    sell = O - d;
    start = 0;
  }
  final r0 = buy - sell;
  final lastClose = s.C;
  int fillIdx = -1, dir = 0;
  double entry = 0;
  var gap = false, ambHit = false;
  for (var i = start; i < n; i++) {
    final b = bars[i];
    if (b == null) continue;
    final tb = b.o >= buy || b.h >= buy, ts = b.o <= sell || b.l <= sell;
    if (!tb && !ts) continue;
    fillIdx = i;
    if (b.o >= buy) {
      dir = 1;
      entry = b.o;
      gap = true;
    } else if (b.o <= sell) {
      dir = -1;
      entry = b.o;
      gap = true;
    } else if (tb && ts) {
      // AMBIGUOUS: kedua level tersentuh di candle yang sama dengan Open di antaranya
      ambHit = true;
      out.ambiguous = true;
      out.ambBar = b.t;
      if (cf.exit == 'XPS') {
        // setiap urutan: sisi pertama terisi, sisi lain = protective stop => rugi tepat satu rentang trigger (sama untuk AC dan AM)
        out.trade = Trade(s.ds, s.key, b.t, b.t + g5, 1, buy, sell, -(buy - sell), O, r0, buy - sell, 0, true, false, true, true, s.oos);
        return out;
      }
      int? d2;
      if (amb == 'AM') {
        final ms = m1[b.t];
        if (ms != null && ms.length == 5) {
          for (final m in ms) {
            final mb = m.o >= buy || m.h >= buy, mss = m.o <= sell || m.l <= sell;
            if (mb && mss) break; // masih ambigu pada M1 -> AC
            if (mb) {
              d2 = 1;
              break;
            }
            if (mss) {
              d2 = -1;
              break;
            }
          }
        }
      }
      if (d2 == null) {
        final gl = lastClose - buy, gs = sell - lastClose;
        d2 = gl <= gs ? 1 : -1; // AC: arah yang menghasilkan hasil terburuk
      }
      dir = d2;
      entry = dir == 1 ? buy : sell;
    } else if (tb) {
      dir = 1;
      entry = buy;
    } else {
      dir = -1;
      entry = sell;
    }
    break;
  }
  if (fillIdx < 0) return out;
  final stop = dir == 1 ? sell : buy;
  var exitP = lastClose;
  var tOut = s.close;
  var stopHit = false;
  var back = false;
  var mae = 0.0, mfe = 0.0;
  void track(Bar b) {
    final fav = dir == 1 ? b.h - entry : entry - b.l;
    final adv = dir == 1 ? entry - b.l : b.h - entry;
    if (fav > mfe) mfe = fav;
    if (adv > mae) mae = adv;
  }

  for (var j = fillIdx; j < n; j++) {
    final b = bars[j];
    if (b == null) continue;
    track(b);
    final touchOrigin = dir == 1 ? b.l <= O : b.h >= O;
    if (cf.fam == 'B' && touchOrigin) back = true;
    if (cf.exit == 'XPS') {
      if (j > fillIdx) {
        final gapThru = dir == 1 ? b.o <= stop : b.o >= stop;
        if (gapThru) {
          exitP = b.o;
          tOut = b.t;
          stopHit = true;
          break;
        }
      }
      final hit = dir == 1 ? b.l <= stop : b.h >= stop;
      if (hit) {
        exitP = stop;
        tOut = b.t;
        stopHit = true;
        break;
      }
    }
  }
  if (cf.exit == 'XPS' && stopHit) back = true;
  final gross = dir * (exitP - entry);
  out.trade = Trade(s.ds, s.key, bars[fillIdx]!.t, tOut, dir, entry, exitP, gross, O, r0, mae, mfe, ambHit, gap, stopHit, back, s.oos);
  return out;
}

// ------------------------------------------------------------------ statistik
class Stats {
  int n = 0, wins = 0;
  double sum = 0, gw = 0, gl = 0, mdd = 0, pctSum = 0;
  List<double> curve = [];
}

Stats statsOf(List<Trade> ts, double cost) {
  final st = Stats();
  final sorted = [...ts]..sort((a, b) => a.tIn.compareTo(b.tIn));
  var cum = 0.0, peak = 0.0;
  for (final t in sorted) {
    final p = t.net(cost);
    st.n++;
    st.sum += p;
    st.pctSum += p / t.open * 100;
    if (p > 0) {
      st.wins++;
      st.gw += p;
    } else {
      st.gl += -p;
    }
    cum += p;
    st.curve.add(cum);
    if (cum > peak) peak = cum;
    if (peak - cum > st.mdd) st.mdd = peak - cum;
  }
  return st;
}

String f(double x, [int d = 2]) => x.isNaN || x.isInfinite ? 'n/a' : x.toStringAsFixed(d);
List<double> wilson(int k, int n) {
  if (n == 0) return [double.nan, double.nan];
  const z = 1.96;
  final p = k / n, den = 1 + z * z / n;
  final c = (p + z * z / (2 * n)) / den, h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den;
  return [c - h, c + h];
}

List<double> bootExp(List<Trade> ts, double cost, {int reps = 2000}) {
  if (ts.length < 5) return [double.nan, double.nan];
  final wk = <int, List<double>>{};
  for (final t in ts) {
    wk.putIfAbsent(t.tIn ~/ 604800, () => []).add(t.net(cost));
  }
  final blocks = wk.values.toList();
  if (blocks.length < 5) return [double.nan, double.nan];
  final rnd = math.Random(20261217);
  final res = <double>[];
  for (var r = 0; r < reps; r++) {
    var s = 0.0;
    var c = 0;
    for (var k = 0; k < blocks.length; k++) {
      final b = blocks[rnd.nextInt(blocks.length)];
      for (final x in b) {
        s += x;
        c++;
      }
    }
    res.add(s / c);
  }
  res.sort();
  return [res[(0.025 * reps).floor()], res[(0.975 * reps).floor()]];
}

double median(List<double> a) {
  if (a.isEmpty) return double.nan;
  final s = [...a]..sort();
  return s.length.isOdd ? s[s.length ~/ 2] : (s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2;
}

String pf(Stats s) => s.gl == 0 ? (s.gw > 0 ? '∞' : 'n/a') : f(s.gw / s.gl);
String row(String lab, List<Trade> ts, double cost) {
  final s = statsOf(ts, cost);
  if (s.n == 0) return '| $lab | 0 | - | - | - | - | - |';
  return '| $lab | ${s.n} | ${f(100 * s.wins / s.n, 1)}% | ${f(s.sum / s.n, 3)} | ${f(s.pctSum / s.n, 4)}% | ${pf(s)} | ${f(s.mdd, 2)} |';
}

const rowHead = '| kelompok | n | win rate | expectancy (poin harga/trade) | expectancy (% Open) | PF | MaxDD (poin) |\n|---|---|---|---|---|---|---|';

// ------------------------------------------------------------------ M1 untuk AM
Future<Map<int, List<Bar>?>> fetchM1For(String sym, Set<int> bars, StringBuffer sb) async {
  final res = <int, List<Bar>?>{};
  if (bars.isEmpty) return res;
  Ws? w;
  var fails = 0;
  try {
    w = await Ws.open();
    final list = bars.toList()..sort();
    for (final e in list) {
      if (fails >= 3) {
        res[e] = null;
        continue;
      }
      try {
        final j = await w.req({'ticks_history': sym, 'start': e, 'end': e + 299, 'count': 10, 'style': 'candles', 'granularity': 60, 'adjust_start_time': 0}, timeoutS: 25);
        final cs = (j['candles'] as List?) ?? const [];
        final m = <int, Bar>{};
        for (final x in cs) {
          final t = (x['epoch'] as num).toInt();
          if (t % 60 == 0 && t >= e && t < e + g5) m[t] = Bar(t, (x['open'] as num).toDouble(), (x['high'] as num).toDouble(), (x['low'] as num).toDouble(), (x['close'] as num).toDouble());
        }
        // lengkap hanya bila kelima candle M1 ada
        res[e] = m.length == 5 ? ([for (var k = 0; k < 5; k++) m[e + k * 60]!]) : null;
        fails = 0;
      } catch (_) {
        fails++;
        res[e] = null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
  } catch (e) {
    sb.writeln('- M1 $sym: koneksi gagal ($e); semua kasus ambigu memakai AC.');
  } finally {
    await w?.close();
  }
  return res;
}

String svgCurve(String title, List<double> c) {
  if (c.length < 2) return '';
  final mn = c.reduce(math.min), mx = c.reduce(math.max);
  final span = (mx - mn).abs() < 1e-9 ? 1.0 : mx - mn;
  final pts = StringBuffer();
  for (var i = 0; i < c.length; i++) {
    pts.write('${(40 + 720 * i / (c.length - 1)).toStringAsFixed(1)},${(220 - 190 * (c[i] - mn) / span).toStringAsFixed(1)} ');
  }
  final zero = 220 - 190 * (0 - mn) / span;
  return '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="260" font-family="Arial" font-size="12"><rect width="800" height="260" fill="white"/>'
      '<text x="40" y="18">$title</text><line x1="40" y1="${zero.clamp(10, 230).toStringAsFixed(1)}" x2="760" y2="${zero.clamp(10, 230).toStringAsFixed(1)}" stroke="#999" stroke-dasharray="4"/>'
      '<polyline fill="none" stroke="#1f77b4" stroke-width="1.5" points="$pts"/>'
      '<text x="40" y="250">min ${mn.toStringAsFixed(2)} | max ${mx.toStringAsFixed(2)} | akhir ${c.last.toStringAsFixed(2)} (poin harga kumulatif, neto CM, urut waktu entry)</text></svg>';
}

// ------------------------------------------------------------------ utama
void main() {
  test('ORB 4b pilot baseline', () async {
    tzdata.initializeTimeZones();
    final sb = StringBuffer();
    final js = <String, dynamic>{};
    final outDir = Directory('backtest_out')..createSync(recursive: true);
    sb.writeln('# ORB Tahap 4b — Pilot baseline (konfirmatori terdaftar)');
    sb.writeln('Dibuat: ${DateTime.now().toUtc().toIso8601String()} UTC. Endpoint: $wsUrl');
    sb.writeln('Eksekusi bar-based (ESTIMASI). Data Deriv API belum divalidasi terhadap MT5 ⇒ semua hasil **INDIKATIF** $kA. Biaya = skenario ASUMSI (round-trip, satuan harga): XAU ${costScenarios['XAUUSD']}, BTC ${costScenarios['BTCUSD']}.');
    sb.writeln('Tidak ada parameter yang dipilih/diubah berdasarkan hasil; split IS/OOS = 60%/40% kronologis atas sesi tradable, ditetapkan sebelum hasil. Hasil negatif ditampilkan apa adanya.\n');

    final defs = <DsDef>[
      DsDef('XLO', xauS, 'Europe/London', 8, 0, 16, 30, true),
      DsDef('XNY', xauS, 'America/New_York', 9, 30, 16, 0, true),
      DsDef('BU', btcS, 'UTC', 0, 0, 0, 0, false, fullDayUtc: true),
    ];
    final data = <String, Dataset5>{};
    for (final sym in [xauS, btcS]) {
      for (var at = 0; at < 4; at++) {
        data[sym] = await fetchM5(sym, explicitEnd: at.isOdd);
        if (data[sym]!.bars.length > 20000) break;
        stdout.writeln('fetch $sym percobaan ${at + 1} gagal: ${data[sym]!.fetchNote}');
        await Future<void>.delayed(const Duration(seconds: 90));
      }
    }
    sb.writeln('## 1. Data M5 dan karantina (timestamp tidak dibulatkan)');
    for (final sym in [xauS, btcS]) {
      final d = data[sym]!;
      final ks = d.bars.keys.toList()..sort();
      sb.writeln('- $sym: baris mentah ${d.q.raw}; candle valid ${d.bars.length} (${ks.isEmpty ? '-' : '${utc(ks.first)} → ${utc(ks.last)}'}); halaman ${d.pages}; awal riwayat ${d.startReached ? 'tercapai' : 'TIDAK tercapai'} ${d.fetchNote ?? ''}');
      sb.writeln('  - duplikat identik dibuang: ${d.q.dupSame}; duplikat KONFLIK (epoch dikarantina): ${d.q.dupConflict}; OHLC tidak valid (karantina): ${d.q.badOhlc}; epoch tak sejajar 300 dtk (karantina, tidak dibulatkan): ${d.q.misaligned} $kV');
      // analisis penyebab epoch tak sejajar
      var withAligned = 0, minuteOfHour = <int, int>{}, secs = <int, int>{};
      for (final line in d.q.notes) {
        final m = RegExp(r'^(\S+) ').firstMatch(line);
        if (m == null) continue;
        final dt = DateTime.parse(m.group(1)!);
        final e = dt.millisecondsSinceEpoch ~/ 1000;
        final fl = e - e % g5;
        if (d.bars.containsKey(fl)) withAligned++;
        minuteOfHour[dt.minute % 5] = (minuteOfHour[dt.minute % 5] ?? 0) + 1;
        secs[dt.second] = (secs[dt.second] ?? 0) + 1;
      }
      sb.writeln('  - dari ${d.q.notes.length} contoh tak-sejajar: ${withAligned} punya candle sejajar pada batas bar yang sama (floor); distribusi detik: ${secs.entries.take(8).map((e) => '${e.key}s×${e.value}').join(', ')}');
      for (final n in d.q.notes.take(8)) {
        sb.writeln('    - $n');
      }
    }

    // ----- sesi
    final sessAll = <String, List<Sess>>{};
    sb.writeln('\n## 2. Sesi (zona IANA via paket `timezone`; DST diuji di orb_tz_test.dart)');
    for (final def in defs) {
      final ss = buildSessions(def, data[def.sym]!);
      computeStretch(ss);
      final valid = ss.where((s) => s.valid).toList();
      final tradable = valid.where((s) => !s.stretch.isNaN).toList();
      final cut = (tradable.length * 0.6).floor();
      for (var i = 0; i < tradable.length; i++) {
        tradable[i].oos = i >= cut;
      }
      sessAll[def.name] = ss;
      final reasons = <String, int>{};
      for (final s in ss.where((s) => !s.valid)) {
        final k = s.why.replaceAll(RegExp(r'\(.*\)'), '');
        reasons[k] = (reasons[k] ?? 0) + 1;
      }
      sb.writeln('- ${def.name} (${def.sym}): sesi kalender ${ss.length}; valid ${valid.length}; warm-up Stretch dibuang ${valid.length - tradable.length}; tradable ${tradable.length} (IS ${cut}, OOS ${tradable.length - cut}); tidak valid: ${reasons.isEmpty ? '-' : reasons.entries.map((e) => '${e.key}×${e.value}').join(', ')} $kV');
    }

    // ----- konfigurasi terdaftar
    final cfgs = <String, Cfg>{
      'A.ST.O15': Cfg('A', 3, 'ST', 0, 'XPS'),
      'B.FP': Cfg('B', 0, 'FP', 0, 'XCL'), // fp diisi per simbol
    };
    double fpFor(String sym) => sym == xauS ? 0.0020 : 0.0050;
    final trCostKey = {xauS: 'XAUUSD', btcS: 'BTCUSD'};

    // pass 1: AC, kumpulkan bar ambigu B untuk M1
    final ambBars = <String, Set<int>>{xauS: {}, btcS: {}};
    Cfg cfgFor(String name, DsDef d) {
      final c = cfgs[name]!;
      return name == 'B.FP' ? Cfg('B', 0, 'FP', fpFor(d.sym), 'XCL') : c;
    }

    for (final d in defs) {
      for (final s in sessAll[d.name]!.where((s) => s.valid && !s.stretch.isNaN)) {
        final o = simulate(s, cfgFor('B.FP', d), 'AC', {});
        if (o.ambiguous && o.ambBar != null) ambBars[d.sym]!.add(o.ambBar!);
      }
    }
    final m1 = <String, Map<int, List<Bar>?>>{};
    sb.writeln('\n## 3. Resolusi ambiguitas dengan M1 (hanya untuk kasus B ambigu; M1 dipakai bila kelima candle M1 lengkap, selain itu tetap AMBIGUOUS ⇒ AC)');
    for (final sym in [xauS, btcS]) {
      m1[sym] = await fetchM1For(sym, ambBars[sym]!, sb);
      final ok = m1[sym]!.values.where((v) => v != null).length;
      sb.writeln('- $sym: bar M5 ambigu (B.FP) ${ambBars[sym]!.length}; M1 lengkap tersedia $ok $kT');
    }

    // ----- backtest
    sb.writeln('\n## 4. Hasil per konfigurasi (setiap sel dilaporkan terpisah)');
    final allCsv = StringBuffer('config,ds,session,dir,entry_utc,exit_utc,entry,exit,gross_pts,open,r0,mae,mfe,amb,gap,stop_hit,back_origin,oos\n');
    final summary = <String, dynamic>{};
    final tradesByCfgSym = <String, List<Trade>>{};
    final cellTrades = <String, List<Trade>>{};
    for (final name in cfgs.keys) {
      for (final d in defs) {
        final cf = cfgFor(name, d);
        final id = cf.id(d.name);
        final ss = sessAll[d.name]!.where((s) => s.valid && !s.stretch.isNaN).toList();
        final ac = <Trade>[], am = <Trade>[];
        var ambN = 0, gapN = 0, setups = ss.length;
        for (final s in ss) {
          final a = simulate(s, cf, 'AC', {});
          if (a.trade != null) ac.add(a.trade!);
          if (a.ambiguous) ambN++;
          final b = simulate(s, cf, 'AM', m1[d.sym]!);
          if (b.trade != null) am.add(b.trade!);
        }
        for (final t in ac) {
          if (t.gap) gapN++;
        }
        cellTrades['$id|AC'] = ac;
        cellTrades['$id|AM'] = am;
        tradesByCfgSym.putIfAbsent('$name|${d.sym}', () => []).addAll(ac);
        for (final t in ac) {
          allCsv.writeln('$id,${t.ds},${t.sess},${t.dir},${utc(t.tIn)},${utc(t.tOut)},${t.entry},${t.exitP},${t.gross},${t.open},${t.r0},${t.mae},${t.mfe},${t.amb},${t.gap},${t.stopHit},${t.backOrigin},${t.oos}');
        }
      }
    }
    // ketergantungan lintas sesi (sama simbol, konfigurasi sama, dataset berbeda)
    int overlapCount(String name, DsDef d, List<Trade> mine) {
      final others = tradesByCfgSym['$name|${d.sym}']!.where((t) => t.ds != d.name).toList();
      var c = 0;
      for (final t in mine) {
        if (others.any((o) => o.tIn < t.tOut && t.tIn < o.tOut)) c++;
      }
      return c;
    }

    for (final name in cfgs.keys) {
      for (final d in defs) {
        final cf = cfgFor(name, d);
        final id = cf.id(d.name);
        final ac = cellTrades['$id|AC']!, am = cellTrades['$id|AM']!;
        final costs = costScenarios[trCostKey[d.sym]]!;
        final tradable = sessAll[d.name]!.where((s) => s.valid && !s.stretch.isNaN).length;
        final ovl = overlapCount(name, d, ac);
        final indepAll = ac.length - ovl;
        final oosT = ac.where((t) => t.oos).toList(), isT = ac.where((t) => !t.oos).toList();
        final oosOvl = oosT.where((t) => tradesByCfgSym['$name|${d.sym}']!.any((o) => o.ds != d.name && o.tIn < t.tOut && t.tIn < o.tOut)).length;
        final oosIndep = oosT.length - oosOvl;
        final ambN = ac.where((t) => t.amb).length;
        sb.writeln('\n### $id  (${d.sym})');
        sb.writeln('- Sesi tradable (setup): $tradable; trigger/transaksi: ${ac.length} (satu per sesi); transaksi isi-gap (open melewati trigger): ${ac.where((t) => t.gap).length}; ambigu: $ambN (${tradable == 0 ? 0 : f(100 * ambN / math.max(1, ac.length), 1)}% dari transaksi)${ambN > 0 && ambN / math.max(1, ac.length) > 0.05 ? ' ⇒ SENSITIF TERHADAP ASUMSI' : ''}');
        sb.writeln('- IS ${isT.length}; OOS ${oosT.length}; tumpang-tindih waktu dengan transaksi dataset lain (simbol & konfigurasi sama) ${ovl} ⇒ independen (konservatif) ${indepAll}; OOS independen $oosIndep ⇒ ${oosIndep >= 100 ? 'memenuhi ambang ≥100' : '**TIDAK CUKUP DATA** (OOS independen < 100): eksploratori, bukan validasi statistik'}');
        if (ac.isEmpty) {
          sb.writeln('- Tidak ada transaksi.');
          continue;
        }
        // sensitivitas biaya x ambiguitas
        sb.writeln('\nSensitivitas biaya × ambiguitas (semua sampel):\n\n$rowHead');
        final labs = ['CL', 'CM', 'CH'];
        for (var ci = 0; ci < 3; ci++) {
          sb.writeln(row('${labs[ci]} (${costs[ci]}) · AC', ac, costs[ci]));
          sb.writeln(row('${labs[ci]} (${costs[ci]}) · AM', am, costs[ci]));
        }
        sb.writeln(row('bruto (tanpa biaya) · AC', ac, 0));
        sb.writeln('\nIS vs OOS (CM; tanpa pemilihan parameter dari OOS):\n\n$rowHead');
        sb.writeln(row('IS · AC', isT, costs[1]));
        sb.writeln(row('OOS · AC', oosT, costs[1]));
        sb.writeln(row('IS · AM', am.where((t) => !t.oos).toList(), costs[1]));
        sb.writeln(row('OOS · AM', am.where((t) => t.oos).toList(), costs[1]));
        final st = statsOf(ac, costs[1]);
        final w = wilson(st.wins, st.n);
        final bt = bootExp(ac, costs[1]);
        sb.writeln('\n- Win rate CM·AC ${f(100 * st.wins / st.n, 1)}% (Wilson 95% [${f(100 * w[0], 1)}; ${f(100 * w[1], 1)}]); expectancy CM·AC ${f(st.sum / st.n, 3)} poin, bootstrap blok-minggu 95% [${f(bt[0], 3)}; ${f(bt[1], 3)}] ${bt[0].isNaN ? '(n/a: <5 blok minggu)' : ''}');
        final maes = ac.map((t) => t.mae).toList(), mfes = ac.map((t) => t.mfe).toList();
        sb.writeln('- MAE poin: rata-rata ${f(maes.reduce((a, b) => a + b) / ac.length)}, median ${f(median(maes))}; MFE poin: rata-rata ${f(mfes.reduce((a, b) => a + b) / ac.length)}, median ${f(median(mfes))} (bar-based; pada bar isi, ekstrem bar sebelum isi tidak bisa dibedakan ⇒ INDIKATIF)');
        if (cf.fam == 'A') {
          final rs = ac.map((t) => t.net(costs[1]) / t.r0).toList();
          sb.writeln('- Dalam R (stop-to-stop, CM): rata-rata ${f(rs.reduce((a, b) => a + b) / rs.length, 3)}R; MAE median ${f(median(ac.map((t) => t.mae / t.r0).toList()), 3)}R; MFE median ${f(median(ac.map((t) => t.mfe / t.r0).toList()), 3)}R');
        } else {
          sb.writeln('- Keluarga B tanpa stop: tidak dinyatakan dalam R; satuan poin harga dan % Open (sesuai spesifikasi).');
        }
        final bfr = ac.where((t) => t.backOrigin).length;
        sb.writeln('- Breakout failure rate (harga kembali ke level asal setelah isi; A = protective stop terkena, B = menyentuh Open lagi): ${f(100 * bfr / ac.length, 1)}% (${bfr}/${ac.length}); loss rate neto CM: ${f(100 * (st.n - st.wins) / st.n, 1)}%');
        final svg = svgCurve('$id · equity neto CM · AC', st.curve);
        File('${outDir.path}/equity_${id.replaceAll('.', '_')}.svg').writeAsStringSync(svg);
        summary[id] = {
          'n': st.n,
          'is': isT.length,
          'oos': oosT.length,
          'oosIndep': oosIndep,
          'wr': st.wins / st.n,
          'exp_cm_ac': st.sum / st.n,
          'pf': st.gl == 0 ? null : st.gw / st.gl,
          'mdd': st.mdd,
          'bootLo': bt[0],
          'bootHi': bt[1],
        };
        // ekuitas ringkas (20 titik)
        final pts = <String>[];
        for (var k = 1; k <= 10; k++) {
          pts.add(f(st.curve[(st.curve.length * k / 10).ceil() - 1], 1));
        }
        sb.writeln('- Equity kumulatif neto CM·AC pada desil 1..10: ${pts.join(' → ')} (SVG lengkap di artefak)');
      }
    }

    // ----- ekuivalensi A.O0.ST vs B.ST
    sb.writeln('\n## 5. Pemeriksaan duplikasi konfigurasi: A.O0.ST vs B.ST');
    for (final d in defs) {
      final ss = sessAll[d.name]!.where((s) => s.valid && !s.stretch.isNaN).toList();
      final aX = Cfg('A', 0, 'ST', 0, 'XPS'), bX = Cfg('B', 0, 'ST', 0, 'XPS'), bC = Cfg('B', 0, 'ST', 0, 'XCL');
      var same = 0, diffC = 0, tot = 0;
      for (final s in ss) {
        final a = simulate(s, aX, 'AC', {}).trade, b = simulate(s, bX, 'AC', {}).trade, c = simulate(s, bC, 'AC', {}).trade;
        if (a == null && b == null) continue;
        tot++;
        if (a != null && b != null && a.dir == b.dir && a.entry == b.entry && a.exitP == b.exitP && a.tIn == b.tIn) same++;
        if (a != null && c != null && (a.exitP != c.exitP)) diffC++;
      }
      sb.writeln('- ${d.name}: transaksi bertrigger $tot; A.O0.ST.XPS ≡ B.ST.XPS identik pada $same/$tot ${same == tot && tot > 0 ? '⇒ **EKUIVALEN** (trigger, data, eksekusi identik; dihitung SATU bukti, bukan dua)' : '⇒ tidak identik'}; B.ST.XCL (tanpa stop) berbeda eksit dari A pada $diffC transaksi ⇒ BUKAN duplikat bila exit berbeda $kV');
    }
    sb.writeln('- Catatan: konfigurasi A.ST.O15 dan B.FP yang dijalankan di pilot ini TIDAK ekuivalen (OR 15 menit + Stretch vs Open ± persen), sehingga dihitung sebagai dua uji terpisah.');

    sb.writeln('\n## 6. Catatan metodologis');
    sb.writeln('- A/XPS: bila kedua trigger tersentuh dalam satu candle M5 dengan Open di antaranya, hasil selalu rugi satu rentang trigger pada urutan apa pun (sisi pertama = posisi, sisi lain = protective stop) ⇒ AM ≡ AC untuk keluarga A; ambiguitas hanya mengubah hasil keluarga B (tanpa stop).');
    sb.writeln('- Gap: Open candle melewati trigger ⇒ isi di Open; Open melewati protective stop ⇒ keluar di Open (bukan di level stop).');
    sb.writeln('- Biaya diterapkan sekali per transaksi (round-trip) sebagai pengurang poin harga; komisi/swap = 0 (belum diketahui). Spread API ≠ spread MT5.');
    sb.writeln('- X23, PB0, NR/ID/Hook, Early Entry, SMC: TIDAK dijalankan (belum disetujui).');
    File('${outDir.path}/orb_4b_report.md').writeAsStringSync(sb.toString());
    File('${outDir.path}/orb_4b_trades.csv').writeAsStringSync(allCsv.toString());
    stdout.writeln(sb.toString());
    expect(true, true);
  }, timeout: const Timeout(Duration(minutes: 55)));
}
