// ORB Tahap 4a: INVENTARIS DATA Deriv (XAUUSD, BTCUSD). Murni riset: tidak mengimpor/mengubah kode aplikasi, tanpa strategi/backtest.
// Mengukur: jumlah candle M1/M5, rentang historis, arti timestamp (open/close), gap & duplikasi, jadwal trading_times, ketersediaan tick historis,
// snapshot spread live (ask/bid), serta perbandingan dengan ekspor MT5 bila ada di tools/orb_data/. Setiap temuan diberi label status.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'bt_common.dart' show wsUrl;

const kV = '[TERVERIFIKASI]';
const kT = '[TERUKUR-TERBATAS]';
const kN = '[BELUM TERSEDIA]';
const kA = '[ASUMSI]';

const xau = 'frxXAUUSD';
const btc = 'cryBTCUSD';
const wdName = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

String utc(int e) => DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).toIso8601String().replaceFirst('.000Z', 'Z');
String wd(int e) => wdName[DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true).weekday - 1];

class Ws {
  final WebSocket ws;
  int _id = 0;
  final Map<int, Completer<Map>> _p = {};
  final List<Map> ticks = [];
  Ws._(this.ws) {
    ws.listen((m) {
      try {
        final j = jsonDecode(m as String) as Map;
        if (j['msg_type'] == 'tick' && j['tick'] is Map) ticks.add(Map.from(j['tick'] as Map));
        final id = j['req_id'];
        final c = id is num ? _p.remove(id.toInt()) : null;
        if (c == null || c.isCompleted) return;
        if (j['error'] != null) {
          c.completeError(Exception('${j['error']['message']}'));
        } else {
          c.complete(j);
        }
      } catch (_) {}
    }, onError: (Object e) => _failAll(e), onDone: () => _failAll(Exception('koneksi terputus')));
  }
  void _failAll(Object e) {
    for (final c in _p.values) {
      if (!c.isCompleted) c.completeError(e);
    }
    _p.clear();
  }

  static Future<Ws> open() async => Ws._(await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 20)));

  Future<Map> req(Map<String, dynamic> m, {int timeoutS = 40}) async {
    for (var a = 0;; a++) {
      final id = ++_id;
      final c = Completer<Map>();
      _p[id] = c;
      ws.add(jsonEncode({...m, 'req_id': id}));
      try {
        return await c.future.timeout(Duration(seconds: timeoutS));
      } catch (e) {
        _p.remove(id);
        if (!'$e'.toLowerCase().contains('rate limit') || a >= 4) rethrow;
        await Future<void>.delayed(Duration(seconds: 20 * (a + 1)));
      }
    }
  }

  Future<void> close() async {
    try {
      await ws.close();
    } catch (_) {}
  }
}

class Inv {
  final String sym;
  final int gran;
  final Map<int, List<double>> seen = {};
  int raw = 0, dup = 0, pages = 0;
  bool reachedStart = false, capped = false;
  String endNote = '';
  Inv(this.sym, this.gran);
}

Future<Inv> pageAll(Ws w, String sym, int gran, int maxPages) async {
  final inv = Inv(sym, gran);
  Object end = 'latest';
  var prevFirst = 1 << 40;
  for (var pg = 0; pg < maxPages; pg++) {
    Map j;
    try {
      j = await w.req({'ticks_history': sym, 'adjust_start_time': 1, 'count': 5000, 'end': end, 'start': 1, 'style': 'candles', 'granularity': gran});
    } catch (e) {
      if (pg == 0) rethrow;
      inv.reachedStart = true;
      inv.endNote = '$e';
      break;
    }
    final cs = (j['candles'] as List?) ?? const [];
    inv.pages++;
    if (cs.isEmpty) {
      inv.reachedStart = true;
      inv.endNote = 'respons kosong';
      break;
    }
    for (final x in cs) {
      inv.raw++;
      final e = (x['epoch'] as num).toInt();
      if (inv.seen.containsKey(e)) {
        inv.dup++;
      } else {
        inv.seen[e] = [(x['open'] as num).toDouble(), (x['high'] as num).toDouble(), (x['low'] as num).toDouble(), (x['close'] as num).toDouble()];
      }
    }
    final first = (cs.first['epoch'] as num).toInt();
    if (first >= prevFirst) {
      inv.reachedStart = true;
      inv.endNote = 'tidak ada kemajuan halaman';
      break;
    }
    prevFirst = first;
    end = first - 1;
    if (pg == maxPages - 1) inv.capped = true;
    await Future<void>.delayed(const Duration(milliseconds: 900));
  }
  return inv;
}

String digit(double cov) => math.min(9, (cov * 10).floor()).toString();

void analyse(Inv inv, StringBuffer sb, Map<String, dynamic> js) {
  final es = inv.seen.keys.toList()..sort();
  final n = es.length;
  final tag = '${inv.sym} ${inv.gran == 60 ? 'M1' : 'M5'}';
  sb.writeln('\n### $tag');
  if (n == 0) {
    sb.writeln('- $kN tidak ada candle.');
    return;
  }
  var misaligned = 0, bad = 0, flat = 0;
  for (final e in es) {
    if (e % inv.gran != 0) misaligned++;
    final r = inv.seen[e]!;
    final o = r[0], h = r[1], l = r[2], c = r[3];
    if (h < l || h < o || h < c || l > o || l > c || o <= 0 || h <= 0 || l <= 0 || c <= 0) bad++;
    if (h == l) flat++;
  }
  final span = es.last - es.first;
  sb.writeln('- Jumlah candle unik: **$n** (baris mentah ${inv.raw}, duplikat epoch ${inv.dup}) $kV');
  sb.writeln('- Candle paling awal: ${utc(es.first)} (${wd(es.first)}); terakhir: ${utc(es.last)}; rentang ${(span / 86400).toStringAsFixed(1)} hari. Halaman diambil: ${inv.pages}.');
  if (inv.reachedStart) {
    sb.writeln('- Awal riwayat tercapai: ya (${inv.endNote}) $kV');
  } else {
    sb.writeln('- Awal riwayat TIDAK tercapai: dibatasi jumlah halaman (cap). Angka di atas adalah batas bawah, bukan total $kT');
  }
  sb.writeln('- Epoch tidak sejajar granularitas: $misaligned; OHLC tidak konsisten: $bad; candle datar (H=L): $flat; rata-rata candle per halaman: ${inv.pages == 0 ? 0 : (inv.raw / inv.pages).round()} $kV');
  final mis = [for (final e in es) if (e % inv.gran != 0) e];
  if (mis.isNotEmpty) sb.writeln('  - contoh epoch tak sejajar: ${mis.take(6).map(utc).join(', ')}');
  // gap
  final gb = {'<=60m': [0, 0], '<=6j': [0, 0], '<=30j': [0, 0], '>30j': [0, 0]};
  final gaps = <List<int>>[];
  var suspicious = 0;
  for (var i = 1; i < n; i++) {
    final d = es[i] - es[i - 1];
    if (d <= inv.gran) continue;
    final miss = d ~/ inv.gran - 1;
    final k = d <= 3600 ? '<=60m' : (d <= 6 * 3600 ? '<=6j' : (d <= 30 * 3600 ? '<=30j' : '>30j'));
    gb[k]![0]++;
    gb[k]![1] += miss;
    gaps.add([es[i - 1], es[i], miss]);
    final dt = DateTime.fromMillisecondsSinceEpoch(es[i - 1] * 1000, isUtc: true);
    if (d <= 3600 && dt.weekday <= 4 && dt.hour >= 2 && dt.hour < 20) suspicious++;
  }
  sb.writeln('- Gap (selisih epoch > granularitas): jumlah / candle hilang per kelas $kV');
  for (final k in gb.keys) {
    sb.writeln('  - $k: ${gb[k]![0]} gap, ${gb[k]![1]} candle hilang');
  }
  sb.writeln('- Gap kecil (<=60m) pada Sen–Kam 02–20 UTC (kandidat candle hilang di jam aktif): $suspicious');
  gaps.sort((a, b) => b[2].compareTo(a[2]));
  sb.writeln('- 8 gap terbesar:');
  for (final g in gaps.take(8)) {
    sb.writeln('  - ${utc(g[0])} (${wd(g[0])}) → ${utc(g[1])} (${wd(g[1])}), ${g[2]} candle hilang');
  }
  // kepadatan per bulan
  final mon = <String, int>{};
  for (final e in es) {
    final dt = DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true);
    final k = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
    mon[k] = (mon[k] ?? 0) + 1;
  }
  final mk = mon.keys.toList()..sort();
  final yearly = mk.length > 48;
  final agg = <String, int>{};
  for (final k in mk) {
    final kk = yearly ? k.substring(0, 4) : k;
    agg[kk] = (agg[kk] ?? 0) + mon[k]!;
  }
  sb.writeln('- Candle per ${yearly ? 'tahun' : 'bulan'}: ${agg.entries.map((e) => '${e.key}=${e.value}').join(', ')}');
  // hari dengan data (UTC), hari kerja vs akhir pekan
  final days = <String>{}, wkDays = <String>{};
  for (final e in es) {
    final dt = DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true);
    final k = '${dt.year}-${dt.month}-${dt.day}';
    days.add(k);
    if (dt.weekday <= 5) wkDays.add(k);
  }
  sb.writeln('- Hari UTC berisi data: ${days.length} (hari kerja ${wkDays.length}) $kV');
  // cakupan jam (per musim, per hari-minggu)
  final present = <String, int>{};
  final nd = <String, int>{};
  String season(int m) => (m == 12 || m <= 2) ? 'DINGIN(Des-Feb)' : ((m >= 6 && m <= 8) ? 'PANAS(Jun-Agu)' : '');
  for (final e in es) {
    final dt = DateTime.fromMillisecondsSinceEpoch(e * 1000, isUtc: true);
    final s = season(dt.month);
    if (s.isEmpty) continue;
    final k = '$s|${dt.weekday - 1}|${dt.hour}';
    present[k] = (present[k] ?? 0) + 1;
  }
  var d0 = DateTime.fromMillisecondsSinceEpoch(es.first * 1000, isUtc: true);
  d0 = DateTime.utc(d0.year, d0.month, d0.day);
  final dEnd = DateTime.fromMillisecondsSinceEpoch(es.last * 1000, isUtc: true);
  for (var d = d0; !d.isAfter(dEnd); d = d.add(const Duration(days: 1))) {
    final s = season(d.month);
    if (s.isEmpty) continue;
    final k = '$s|${d.weekday - 1}';
    nd[k] = (nd[k] ?? 0) + 1;
  }
  final per = 3600 ~/ inv.gran;
  for (final s in ['DINGIN(Des-Feb)', 'PANAS(Jun-Agu)']) {
    final rows = <String>[];
    for (var w2 = 0; w2 < 7; w2++) {
      final nn = nd['$s|$w2'] ?? 0;
      if (nn < 3) continue;
      final sbr = StringBuffer();
      for (var h = 0; h < 24; h++) {
        sbr.write(digit((present['$s|$w2|$h'] ?? 0) / (nn * per)));
      }
      rows.add('  ${wdName[w2]} ${sbr.toString()} (n=$nn hari)');
    }
    if (rows.isNotEmpty) {
      sb.writeln('- Cakupan candle per jam UTC, musim $s (digit = persen/10, 9 = ≥90%; kolom 00..23) $kT');
      for (final r in rows) {
        sb.writeln(r);
      }
    }
  }
  // jadwal turunan dari data (UTC)
  String sea(int m) => (m == 12 || m <= 2) ? 'DINGIN' : ((m >= 6 && m <= 8) ? 'PANAS' : 'LAIN');
  String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  final wOpen = <String, int>{}, wClose = <String, int>{}, dRe = <String, int>{};
  for (var i = 0; i < n; i++) {
    final dt = DateTime.fromMillisecondsSinceEpoch(es[i] * 1000, isUtc: true);
    final pg = i == 0 ? 0 : es[i] - es[i - 1];
    final ng = i == n - 1 ? 0 : es[i + 1] - es[i];
    if (i > 0 && pg >= 24 * 3600) {
      final k = '${sea(dt.month)} ${wdName[dt.weekday - 1]} ${hm(dt)}';
      wOpen[k] = (wOpen[k] ?? 0) + 1;
    }
    if (i < n - 1 && ng >= 24 * 3600) {
      final k = '${sea(dt.month)} ${wdName[dt.weekday - 1]} ${hm(dt)}';
      wClose[k] = (wClose[k] ?? 0) + 1;
    }
    if (i > 0 && pg >= 1800 && pg < 24 * 3600) {
      final k = '${sea(dt.month)} ${hm(dt)}';
      dRe[k] = (dRe[k] ?? 0) + 1;
    }
  }
  String top(Map<String, int> m) {
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return l.take(10).map((e) => '${e.key}×${e.value}').join('; ');
  }

  sb.writeln('- Jadwal turunan dari data (UTC; candle = waktu OPEN). Buka pekan (candle pertama setelah jeda ≥24j): ${top(wOpen)} $kT');
  sb.writeln('- Candle terakhir pekan (open time) sebelum jeda ≥24j: ${top(wClose)} $kT');
  sb.writeln('- Buka-ulang harian (candle pertama setelah jeda 30m–24j): ${top(dRe)} $kT');
  js[tag] = {
    'n': n,
    'raw': inv.raw,
    'dup': inv.dup,
    'first': utc(es.first),
    'last': utc(es.last),
    'reachedStart': inv.reachedStart,
    'capped': inv.capped,
    'weekdayDays': wkDays.length,
    'days': days.length,
    'bad': bad,
    'misaligned': misaligned,
  };
}

int lb(List<int> a, int x) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final m = (lo + hi) >> 1;
    if (a[m] < x) {
      lo = m + 1;
    } else {
      hi = m;
    }
  }
  return lo;
}

Future<void> tsTest(Ws w, String sym, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n### Arti timestamp candle: $sym');
  final pagesT = <List<int>>[];
  final pagesP = <List<double>>[];
  Object end = 'latest';
  for (var pg = 0; pg < 6; pg++) {
    final j = await w.req({'ticks_history': sym, 'count': 5000, 'end': end, 'style': 'ticks'});
    final h = j['history'] as Map?;
    final ts = (h?['times'] as List?) ?? const [];
    final ps = (h?['prices'] as List?) ?? const [];
    if (ts.isEmpty) break;
    pagesT.add([for (final x in ts) (x as num).toInt()]);
    pagesP.add([for (final x in ps) (x as num).toDouble()]);
    end = (ts.first as num).toInt() - 1;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }
  final T = <int>[];
  final P = <double>[];
  for (var i = pagesT.length - 1; i >= 0; i--) {
    T.addAll(pagesT[i]);
    P.addAll(pagesP[i]);
  }
  if (T.length < 100) {
    sb.writeln('- $kN tick terlalu sedikit (${T.length}) untuk uji timestamp (pasar tutup?).');
    return;
  }
  sb.writeln('- Tick dipakai: ${T.length}, ${utc(T.first)} → ${utc(T.last)} (rata-rata ${((T.last - T.first) / T.length).toStringAsFixed(2)} dtk/tick) $kT');
  for (final g in [60, 300]) {
    final j = await w.req({'ticks_history': sym, 'adjust_start_time': 1, 'count': 1500, 'end': 'latest', 'start': 1, 'style': 'candles', 'granularity': g});
    final cs = (j['candles'] as List?) ?? const [];
    var n = 0, fullO = 0, fullC = 0, oO = 0, cO = 0, oC = 0, cC = 0;
    double dO = 0, dC = 0;
    for (final x in cs) {
      final e = (x['epoch'] as num).toInt();
      if (e - g < T.first || e + g > T.last) continue;
      final o = (x['open'] as num).toDouble(), h = (x['high'] as num).toDouble(), l = (x['low'] as num).toDouble(), c = (x['close'] as num).toDouble();
      bool eq(double a, double b) => (a - b).abs() <= 1e-7 + 1e-9 * b.abs();
      // returns [first, last, max, min, count]
      List<double>? win(int a, int b) {
        final i0 = lb(T, a), i1 = lb(T, b);
        if (i1 <= i0) return null;
        var mx = -1e300, mn = 1e300;
        for (var i = i0; i < i1; i++) {
          if (P[i] > mx) mx = P[i];
          if (P[i] < mn) mn = P[i];
        }
        return [P[i0], P[i1 - 1], mx, mn, (i1 - i0).toDouble()];
      }

      final a = win(e, e + g), b = win(e - g, e);
      if (a == null || b == null) continue;
      n++;
      final mo = eq(o, a[0]), mc = eq(c, a[1]), mh = eq(h, a[2]), ml = eq(l, a[3]);
      if (mo) oO++;
      if (mc) cO++;
      if (mo && mc && mh && ml) fullO++;
      dO += (c - a[1]).abs() + (o - a[0]).abs();
      final mo2 = eq(o, b[0]), mc2 = eq(c, b[1]), mh2 = eq(h, b[2]), ml2 = eq(l, b[3]);
      if (mo2) oC++;
      if (mc2) cC++;
      if (mo2 && mc2 && mh2 && ml2) fullC++;
      dC += (c - b[1]).abs() + (o - b[0]).abs();
    }
    final nm = g == 60 ? 'M1' : 'M5';
    if (n < 5) {
      sb.writeln('- $nm: $kN hanya $n candle berada di dalam jendela tick; tidak konklusif.');
      continue;
    }
    String verdict;
    if (n >= 20 && fullO >= 0.8 * n && fullC <= 0.2 * n) {
      verdict = 'epoch = WAKTU OPEN candle $kV';
    } else if (n >= 20 && fullC >= 0.8 * n && fullO <= 0.2 * n) {
      verdict = 'epoch = WAKTU CLOSE candle $kV';
    } else if (dO < 0.5 * dC) {
      verdict = 'cenderung WAKTU OPEN (OHLC tidak cocok penuh dengan tick) $kT';
    } else if (dC < 0.5 * dO) {
      verdict = 'cenderung WAKTU CLOSE (OHLC tidak cocok penuh dengan tick) $kT';
    } else {
      verdict = 'TIDAK KONKLUSIF $kT';
    }
    sb.writeln('- $nm (N=$n): hipotesis OPEN → cocok penuh $fullO, open $oO, close $cO, selisih rata-rata ${(dO / n / 2).toStringAsFixed(4)}; hipotesis CLOSE → cocok penuh $fullC, open $oC, close $cC, selisih rata-rata ${(dC / n / 2).toStringAsFixed(4)}. **Kesimpulan: $verdict**');
    js['ts_${sym}_$nm'] = {'n': n, 'fullOpenHyp': fullO, 'fullCloseHyp': fullC, 'verdict': verdict};
  }
}

Future<void> tickDepth(Ws w, String sym, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n### Ketersediaan tick historis: $sym (permintaan dengan start+end; tick dianggap ADA hanya bila waktunya berada di dalam jendela yang diminta)');
  final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  for (final d in [1, 3, 7, 14, 30, 90, 180, 365, 366, 400, 730]) {
    final want = now - d * 86400;
    try {
      final j = await w.req({'ticks_history': sym, 'start': want - 3600, 'end': want, 'count': 10, 'style': 'ticks'});
      final ts = ((j['history'] as Map?)?['times'] as List?) ?? const [];
      if (ts.isEmpty) {
        sb.writeln('- $d hari lalu: kosong $kV');
      } else {
        final inWin = [for (final x in ts) if ((x as num).toInt() >= want - 3600 && x.toInt() <= want) x.toInt()];
        if (inWin.isNotEmpty) {
          sb.writeln('- $d hari lalu: ADA ${inWin.length} tick di jendela ${utc(want - 3600)}…${utc(want)} $kV');
        } else {
          sb.writeln('- $d hari lalu: respons berisi ${ts.length} tick tetapi di LUAR jendela (${utc((ts.first as num).toInt())}…${utc((ts.last as num).toInt())}) ⇒ dianggap TIDAK tersedia $kV');
        }
      }
    } catch (e) {
      sb.writeln('- $d hari lalu: ERROR "$e" $kV');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }
}

Future<void> tradingTimes(Ws w, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n## Jadwal trading_times Deriv (waktu = UTC menurut API) $kV');
  final today = DateTime.now().toUtc();
  String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final dates = <String>[
    'today',
    '2026-01-14',
    '2026-03-11',
    '2026-04-01',
    '2026-07-15',
    '2026-10-28',
    '2026-11-04',
    ymd(today.add(const Duration(days: 1))),
  ];
  // akhir pekan terdekat: Sabtu dan Minggu
  var s = today;
  while (s.weekday != DateTime.saturday) {
    s = s.add(const Duration(days: 1));
  }
  dates.add(ymd(s));
  dates.add(ymd(s.add(const Duration(days: 1))));
  for (final d in dates) {
    try {
      final j = await w.req({'trading_times': d});
      final mk = ((j['trading_times'] as Map?)?['markets'] as List?) ?? const [];
      for (final m in mk) {
        for (final sm in (m['submarkets'] as List? ?? const [])) {
          for (final sy in (sm['symbols'] as List? ?? const [])) {
            final id = '${sy['symbol'] ?? sy['underlying_symbol']}';
            if (id != xau && id != btc) continue;
            final t = sy['times'] as Map?;
            sb.writeln('- $d $id: buka ${t?['open']}, tutup ${t?['close']}, settlement ${t?['settlement']}, hari ${sy['trading_days']}');
            final ev = sy['events'];
            if (d == 'today' && ev != null) sb.writeln('  - events: ${jsonEncode(ev)}');
            js['tt_${d}_$id'] = {'open': t?['open'], 'close': t?['close']};
          }
        }
      }
    } catch (e) {
      sb.writeln('- $d: ERROR "$e"');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1000));
  }
  sb.writeln('- Catatan: trading_times menggambarkan jadwal kontrak Deriv (opsi/API), BUKAN jadwal server MT5. Kesamaannya dengan MT5 $kA.');
}

Future<void> spreadSnapshot(Ws w, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n## Snapshot spread live (ask−bid) dari stream tick API $kT');
  try {
    final a = await w.req({'active_symbols': 'brief'});
    for (final x in (a['active_symbols'] as List? ?? const [])) {
      final id = '${x['symbol']}';
      if (id == xau || id == btc) {
        sb.writeln('- active_symbols $id: pip=${x['pip']}, exchange_is_open=${x['exchange_is_open']}, is_trading_suspended=${x['is_trading_suspended']}, spot=${x['spot']}');
      }
    }
  } catch (e) {
    sb.writeln('- active_symbols: ERROR "$e"');
  }
  w.ticks.clear();
  for (final s in [xau, btc]) {
    try {
      await w.req({'ticks': s, 'subscribe': 1});
    } catch (e) {
      sb.writeln('- subscribe $s: ERROR "$e"');
    }
  }
  await Future<void>.delayed(const Duration(seconds: 75));
  try {
    await w.req({'forget_all': 'ticks'});
  } catch (_) {}
  for (final s in [xau, btc]) {
    final tk = [for (final t in w.ticks) if ('${t['symbol']}' == s) t];
    if (tk.isEmpty) {
      sb.writeln('- $s: $kN tidak ada tick selama 75 dtk (pasar tutup atau stream tidak tersedia).');
      continue;
    }
    final sp = <double>[];
    for (final t in tk) {
      final a = t['ask'], b = t['bid'];
      if (a is num && b is num) sp.add((a - b).toDouble());
    }
    if (sp.isEmpty) {
      sb.writeln('- $s: ${tk.length} tick, tetapi TANPA field ask/bid; spread tidak dapat diukur dari API ini $kN. Contoh tick: ${jsonEncode(tk.first)}');
      continue;
    }
    sp.sort();
    double q(double p) => sp[math.min(sp.length - 1, (p * (sp.length - 1)).round())];
    final mean = sp.reduce((x, y) => x + y) / sp.length;
    sb.writeln('- $s: ${tk.length} tick; spread (ask−bid) min ${sp.first.toStringAsFixed(4)}, median ${q(0.5).toStringAsFixed(4)}, rata-rata ${mean.toStringAsFixed(4)}, p95 ${q(0.95).toStringAsFixed(4)}, maks ${sp.last.toStringAsFixed(4)} $kT');
    js['spread_$s'] = {'n': sp.length, 'median': q(0.5), 'p95': q(0.95), 'max': sp.last};
  }
  sb.writeln('- Keterbatasan: satu cuplikan ~75 dtk pada jam CI; tidak mewakili jam sesi (London/NY/rollover/berita) dan bukan spread MT5. Spread historis $kN; biaya backtest tetap $kA sampai ekspor MT5 tersedia.');
}

double? _num(String s) => double.tryParse(s.replaceAll(',', '.').trim());

Future<void> mt5Compare(Map<String, Inv> m5, StringBuffer sb, Map<String, dynamic> js) async {
  sb.writeln('\n## Perbandingan API vs MT5 (M5)');
  for (final name in ['XAUUSD', 'BTCUSD']) {
    final f = File('tools/orb_data/mt5_${name}_M5.csv');
    if (!f.existsSync()) {
      sb.writeln('- $name: $kN (letakkan ekspor MT5 di tools/orb_data/mt5_${name}_M5.csv). Perbandingan feed tetap INDIKATIF.');
      continue;
    }
    final inv = m5[name == 'XAUUSD' ? xau : btc];
    if (inv == null) {
      sb.writeln('- $name: data API M5 tidak tersedia untuk dibandingkan $kN');
      continue;
    }
    try {
      final rows = <List<double>>[]; // [naive epoch, o,h,l,c]
      for (final raw in f.readAsLinesSync()) {
        final line = raw.trim();
        if (line.isEmpty) continue;
        final parts = line.split(RegExp(r'[\t;,]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        if (parts.length < 5) continue;
        final dm = RegExp(r'(\d{4})[.\-/](\d{2})[.\-/](\d{2})').firstMatch(parts[0]);
        if (dm == null) continue;
        var tm = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(parts[0].contains(' ') ? parts[0] : parts[1]);
        tm ??= RegExp(r'(\d{1,2}):(\d{2})').firstMatch(parts[1]);
        if (tm == null) continue;
        final ep = DateTime.utc(int.parse(dm.group(1)!), int.parse(dm.group(2)!), int.parse(dm.group(3)!), int.parse(tm.group(1)!), int.parse(tm.group(2)!)).millisecondsSinceEpoch ~/ 1000;
        final nums = [for (final p in parts) _num(p)].whereType<double>().toList();
        if (nums.length < 4) continue;
        final o4 = nums.take(4).toList();
        if (o4.length < 4) continue;
        rows.add([ep.toDouble(), ...o4]);
      }
      if (rows.length < 20) {
        sb.writeln('- $name: file terbaca tetapi hanya ${rows.length} baris valid; format tidak dikenali $kN');
        continue;
      }
      double bestScore = -1;
      var bestOff = 0;
      var bestN = 0;
      List<double> bestDiffs = [];
      for (var off = -14 * 2; off <= 14 * 2; off++) {
        final shift = off * 1800;
        var cnt = 0;
        final diffs = <double>[];
        for (final r in rows) {
          final e = r[0].toInt() - shift;
          final a = inv.seen[e];
          if (a == null) continue;
          cnt++;
          diffs.add((a[3] - r[4]).abs());
        }
        if (cnt < 10) continue;
        diffs.sort();
        final med = diffs[diffs.length ~/ 2];
        final score = cnt / (1 + med);
        if (score > bestScore) {
          bestScore = score;
          bestOff = off;
          bestN = cnt;
          bestDiffs = diffs;
        }
      }
      if (bestN == 0) {
        sb.writeln('- $name: tidak ada candle yang cocok pada offset −14…+14 jam $kT');
        continue;
      }
      double q(double p) => bestDiffs[math.min(bestDiffs.length - 1, (p * (bestDiffs.length - 1)).round())];
      sb.writeln('- $name: offset waktu server MT5 terhadap UTC terbaik = ${(bestOff / 2).toStringAsFixed(1)} jam; candle cocok $bestN dari ${rows.length}; |selisih close| median ${q(0.5).toStringAsFixed(4)}, p95 ${q(0.95).toStringAsFixed(4)}, maks ${bestDiffs.last.toStringAsFixed(4)} $kT');
      js['mt5_$name'] = {'offsetHours': bestOff / 2, 'matched': bestN, 'median': q(0.5), 'p95': q(0.95)};
    } catch (e) {
      sb.writeln('- $name: ERROR membaca/membandingkan "$e" $kN');
    }
  }
}

void main() {
  test('ORB Tahap 4a: inventaris data Deriv', () async {
    final sb = StringBuffer();
    final js = <String, dynamic>{};
    sb.writeln('# ORB Tahap 4a — Laporan Inventaris Data Deriv');
    sb.writeln('Dibuat: ${DateTime.now().toUtc().toIso8601String()} (UTC). Endpoint: $wsUrl');
    sb.writeln('Label: $kV = pengukuran langsung deterministik; $kT = terukur tetapi sampel/waktu/cakupan terbatas; $kN = tidak ada/ tidak dapat diambil; $kA = asumsi, belum diuji.\n');
    final m5 = <String, Inv>{};
    final m1 = <String, Inv>{};
    Ws? w;
    try {
      w = await Ws.open();
      sb.writeln('## 1. Inventaris candle (jumlah, rentang, gap, duplikasi)');
      for (final s in [xau, btc]) {
        try {
          final i5 = await pageAll(w, s, 300, 120);
          m5[s] = i5;
          analyse(i5, sb, js);
        } catch (e) {
          sb.writeln('\n### $s M5\n- ERROR "$e" $kN');
        }
        try {
          final i1 = await pageAll(w, s, 60, 420);
          m1[s] = i1;
          analyse(i1, sb, js);
        } catch (e) {
          sb.writeln('\n### $s M1\n- ERROR "$e" $kN');
        }
      }
      sb.writeln('\n## 2. Arti timestamp candle (dibandingkan dengan tick)');
      for (final s in [xau, btc]) {
        try {
          await tsTest(w, s, sb, js);
        } catch (e) {
          sb.writeln('- $s: ERROR "$e" $kN');
        }
      }
      sb.writeln('\n## 3. Tick historis');
      for (final s in [xau, btc]) {
        try {
          await tickDepth(w, s, sb, js);
        } catch (e) {
          sb.writeln('- $s: ERROR "$e" $kN');
        }
      }
      try {
        await tradingTimes(w, sb, js);
      } catch (e) {
        sb.writeln('\n## trading_times: ERROR "$e" $kN');
      }
      try {
        await spreadSnapshot(w, sb, js);
      } catch (e) {
        sb.writeln('\n## spread: ERROR "$e" $kN');
      }
    } catch (e) {
      sb.writeln('\nKONEKSI GAGAL: "$e" $kN');
    } finally {
      await w?.close();
    }
    try {
      await mt5Compare(m5, sb, js);
    } catch (e) {
      sb.writeln('\n## MT5: ERROR "$e"');
    }
    // kelayakan untuk Tahap 4b (diturunkan dari angka di atas; bukan klaim performa)
    sb.writeln('\n## Kelayakan dataset untuk Tahap 4b (turunan otomatis, bukan hasil backtest)');
    for (final s in [xau, btc]) {
      final k = '$s M5';
      final a = js[k];
      if (a == null) {
        sb.writeln('- $s M5: $kN');
        continue;
      }
      final wk = a['weekdayDays'] as int;
      final days = a['days'] as int;
      final ses = s == btc ? days : wk;
      sb.writeln('- $s M5: ~$ses hari berdagang berisi data; satu sampel independen per sesi per hari ⇒ ≈ $ses sampel per dataset sesi/harian. IS 60% ≈ ${(ses * 0.6).floor()}, OOS 40% ≈ ${(ses * 0.4).floor()}. '
          'Syarat spesifikasi ≥100 sampel independen per sel: ${ses >= 100 ? 'terpenuhi untuk hipotesis tunggal; sel yang dipecah (hari berita, akhir pekan, filter pola) sering di bawah 100' : 'TIDAK terpenuhi'}. ${a['reachedStart'] == true ? '' : '(riwayat tidak sepenuhnya diambil karena cap halaman; jumlah sebenarnya ≥ angka ini)'} $kT');
      final b = js['$s M1'];
      if (b != null) {
        sb.writeln('- $s M1: ${b['n']} candle, ${b['first']} → ${b['last']}${b['reachedStart'] == true ? '' : ' (dibatasi cap)'}; kegunaan: resolusi urutan sentuh High/Low di dalam candle M5 hanya pada rentang ini $kT');
      }
    }
    sb.writeln('- Spread/komisi/swap historis: $kN; biaya Tahap 4b tetap $kA (skenario CL/CM/CH) dan hasil wajib berlabel INDIKATIF.');
    sb.writeln('- Feed API vs MT5: sampai ekspor MT5 tersedia hasil perbandingan $kN; tindakan: unggah ke tools/orb_data/ dan jalankan ulang workflow.');
    Directory('backtest_out').createSync(recursive: true);
    File('backtest_out/orb_4a_report.md').writeAsStringSync(sb.toString());
    File('backtest_out/orb_4a_summary.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(js));
    // ignore: avoid_print
    print(sb.toString());
    expect(File('backtest_out/orb_4a_report.md').existsSync(), true);
  }, timeout: const Timeout(Duration(minutes: 55)));
}
