// H2.1 — INVENTARIS DATA DAN EVENT OB (hanya inventaris; TANPA backtest outcome, TANPA optimasi parameter).
// Dijalankan HANYA oleh workflow h2_inventory.yml (`flutter test tools/h2_inventory_test.dart`); tidak masuk APK dan tidak mengubah lib/.
// Data nyata Deriv; gagal unduh = seri dilaporkan GAGAL, tidak ada angka yang dikarang.
//
// Definisi (disetujui pengguna):
// - Event = satu Order Block (OB) dari analyzeSmc (candle bearish/bullish terakhir sebelum break close), identitas =
//   instrumen|TF|arah|waktu absolut candle asal|waktu absolut candle break. Satu OB = satu event; sentuhan berikutnya tidak dihitung.
// - Evaluasi = SENTUHAN PERTAMA: candle pertama sesudah break yang rentang [low, high]-nya beririsan dengan zona OB (aturan sama dengan
//   applyZoneStatus). OB hanya sah disentuh selama belum ditembus close di sisi jauh dan umurnya <= SmcParams.obMaxAge candle sejak break.
// - Bias HTF = analyzeSmc(candle HTF yang SUDAH CLOSE).trend pada waktu T = jam BUKA candle sentuhan (konservatif: tanpa asumsi intrabar).
//   Sensitivitas: bias pada jam TUTUP candle sentuhan; bila klasifikasi berbeda, event ditandai ambigu-waktu-HTF.
// - Ambigu A1: candle sentuhan pertama juga close melewati sisi jauh zona (sentuh + invalidasi dalam satu candle).
// - HTF +1 = bullish, -1 = bearish, 0 = netral (tidak diklasifikasikan), NA = histori HTF < 60 candle close.
// - Independen: penjarangan per (instrumen, TF): satu event per >= N candle (N = 24 horizon MFE/MAE; 80 = fill+trade) pada indeks sentuhan.
// - Pembagian 60/40 kronologis per seri: split = 300 + floor((n-300)*0.6); event tersentuh dibagi menurut indeks sentuhan,
//   OB belum tersentuh menurut indeks break.
// - Penelusuran OB: analyzeSmc pada jendela 600 candle yang berakhir di t (seperti yang dilihat aplikasi), hanya data <= t. OB masuk bila
//   candle break-nya berada di (t_sebelumnya, t]; zona memakai SmcZone dari sm.hist (termasuk yang sudah INVALIDATED).
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';
import 'bt_common.dart';

const _budget = Duration(minutes: 50);
const _warm = 300;
const _gapA = horizon; // 24 candle (horizon MFE/MAE)
const _gapB = fillWait + tradeMax; // 80 candle (simulasi trade)

class _Ser {
  final String code, iv;
  final int gran, stride;
  final List<String> htf;
  const _Ser(this.code, this.iv, this.gran, this.stride, this.htf);
}

const _series = <_Ser>[
  _Ser('XAUUSD', '5m', 300, 6, ['60m', '4h']),
  _Ser('XAUUSD', '15m', 900, 4, ['60m', '4h']),
  _Ser('XAUUSD', '60m', 3600, 2, ['4h']),
  _Ser('BTCUSD', '5m', 300, 6, ['60m', '4h']),
  _Ser('BTCUSD', '15m', 900, 4, ['60m', '4h']),
  _Ser('BTCUSD', '60m', 3600, 2, ['4h']),
];

String _sym(String code) => isCrypto(code) ? 'cry$code' : 'frx$code';

List<Candle> _dropRunning(List<Candle> d, String iv) {
  if (d.isNotEmpty && d.last.t.add(ivDur(iv)).isAfter(DateTime.now())) return d.sublist(0, d.length - 1);
  return d;
}

String _ts(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

class _Ev {
  final String code, iv;
  final bool bull;
  final int fromMs, brkMs, brkIdx;
  final double lo, hi;
  int touchIdx = -1;
  String state = 'open'; // touched | open | invalid | expired
  bool ambA1 = false;
  final Map<String, int> biasOpen = {}, biasClose = {};
  _Ev(this.code, this.iv, this.bull, this.fromMs, this.brkMs, this.brkIdx, this.lo, this.hi);
  bool get touched => touchIdx >= 0;
  String get key => '$code|$iv|${bull ? 'B' : 'S'}|$fromMs|$brkMs';
  int get dir => bull ? 1 : -1;
}

void _scan(List<Candle> a, _Ev e) {
  final n = a.length;
  for (var j = e.brkIdx + 1; j < n; j++) {
    if (j - e.brkIdx > SmcParams.obMaxAge) {
      e.state = 'expired';
      return;
    }
    final c = a[j];
    final ov = c.l <= e.hi && c.h >= e.lo;
    final far = e.bull ? c.c < e.lo : c.c > e.hi;
    if (ov) {
      e.touchIdx = j;
      e.state = 'touched';
      e.ambA1 = far;
      return;
    }
    if (far) {
      e.state = 'invalid';
      return;
    }
  }
  e.state = 'open';
}

int _closedCount(List<Candle> h, int durMs, int ms) {
  var lo = 0, hi = h.length;
  while (lo < hi) {
    final m = (lo + hi) >> 1;
    if (h[m].t.millisecondsSinceEpoch + durMs <= ms) {
      lo = m + 1;
    } else {
      hi = m;
    }
  }
  return lo;
}

int _bias(List<Candle> h, String iv, int ms, Map<int, int> cache) {
  final c = _closedCount(h, ivDur(iv).inMilliseconds, ms);
  if (c < 60) return 9; // NA
  final hit = cache[c];
  if (hit != null) return hit;
  final r = analyzeSmc(h.sublist(c > 600 ? c - 600 : 0, c))?.trend ?? 9;
  cache[c] = r;
  return r;
}

String _cls(_Ev e, int b) => b == 9 ? 'na' : (b == 0 ? 'neutral' : (b == e.dir ? 'aligned' : 'opposed'));

Set<_Ev> _thin(List<_Ev> xs, int gap) {
  final s = [...xs]..sort((a, b) => a.touchIdx.compareTo(b.touchIdx));
  final out = <_Ev>{};
  var last = -1 << 40;
  for (final e in s) {
    if (e.touchIdx - last >= gap) {
      out.add(e);
      last = e.touchIdx;
    }
  }
  return out;
}

void main() {
  test('H2.1 inventaris data dan event OB (tanpa backtest outcome)', () async {
    final started = DateTime.now();
    final fails = <String>[];
    var truncated = false;
    final data = <String, List<Candle>>{};

    // ---------- unduh (data nyata) ----------
    for (final code in ['XAUUSD', 'BTCUSD']) {
      Future<void> get(String iv, int gran, int pages, {bool agg4h = false}) async {
        try {
          var raw = await fetchPages(_sym(code), gran, pages);
          if (agg4h) raw = aggregate4h(raw);
          data['$code|$iv'] = _dropRunning(raw, iv);
        } catch (e) {
          fails.add('$code $iv: GAGAL unduh Deriv (${e.runtimeType}: $e)');
        }
      }

      await get('60m', 3600, 12);
      await get('5m', 300, 15);
      await get('15m', 900, 15);
      if (isCrypto(code)) {
        await get('4h', 14400, 8);
      } else {
        final h1 = data['$code|60m'];
        if (h1 != null) data['$code|4h'] = _dropRunning(aggregate4h(h1), '4h');
      }
    }

    final b = StringBuffer();
    final csv = StringBuffer('code,iv,dir,fromMs,brkMs,lo,hi,state,touchMs,ambA1,b60_open,b60_close,b4h_open,b4h_close,oos\n');
    final t1 = StringBuffer(), t2 = StringBuffer();
    t1.writeln('| instrumen | TF OB | candle | awal (UTC) | akhir (UTC) | OB bull | OB bear | tersentuh | belum (terbuka/invalid/kedaluwarsa) | ambigu A1 | indep(24) | indep(80) | IS tersentuh | OOS tersentuh | IS belum | OOS belum | horizon24 cukup | horizon80 cukup | dicakup s/d |');
    t1.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|');
    t2.writeln('| instrumen | TF OB | HTF | searah | berlawanan | netral | NA | ambigu waktu-HTF | bersih searah | bersih berlawanan | indep(24) searah | indep(24) berlawanan | IS indep | OOS indep |');
    t2.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|');
    final touchedBySeries = <String, List<_Ev>>{};

    for (final s in _series) {
      final key = '${s.code}|${s.iv}';
      final a = data[key];
      if (a == null) continue;
      if (DateTime.now().difference(started) > _budget) {
        truncated = true;
        fails.add('$key: DILEWATI (batas waktu ${_budget.inMinutes} menit)');
        continue;
      }
      if (a.length < 400) {
        fails.add('$key: data terlalu sedikit (${a.length} candle)');
        continue;
      }
      final n = a.length;
      final split = _warm + ((n - _warm) * 0.6).floor();
      final evs = <String, _Ev>{};
      var covered = _warm - 1;
      final ts = <int>[for (var t = _warm; t < n; t += s.stride) t];
      if (ts.last != n - 1) ts.add(n - 1);
      var coveredTo = _warm - 1;
      for (var k = 0; k < ts.length; k++) {
        if (k % 200 == 0 && DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('$key: dipotong di candle ${ts[k]}/$n (batas waktu)');
          break;
        }
        final t = ts[k];
        final ws = t >= 599 ? t - 599 : 0;
        final sm = analyzeSmc(a.sublist(ws, t + 1)); // hanya data <= t
        if (sm == null) continue;
        for (final z in sm.hist) {
          if (z.kind != 'OB') continue;
          final babs = ws + z.brk;
          if (babs <= covered || babs > t) continue;
          final e = _Ev(s.code, s.iv, z.bull, a[ws + z.from].t.millisecondsSinceEpoch, a[babs].t.millisecondsSinceEpoch, babs, z.lo, z.hi);
          evs.putIfAbsent(e.key, () => e);
        }
        covered = t;
        coveredTo = t;
      }
      final list = evs.values.toList()..sort((x, y) => x.brkIdx.compareTo(y.brkIdx));
      for (final e in list) {
        _scan(a, e);
      }
      final touched = list.where((e) => e.touched).toList();
      touchedBySeries[key] = touched;

      // ---------- klasifikasi HTF (hanya candle HTF yang sudah close) ----------
      final durMs = ivDur(s.iv).inMilliseconds;
      for (final h in s.htf) {
        final hs = data['${s.code}|$h'];
        if (hs == null) {
          fails.add('$key: HTF $h tidak tersedia (data gagal)');
          continue;
        }
        final cache = <int, int>{};
        for (final e in touched) {
          final tOpen = a[e.touchIdx].t.millisecondsSinceEpoch;
          e.biasOpen[h] = _bias(hs, h, tOpen, cache);
          e.biasClose[h] = _bias(hs, h, tOpen + durMs, cache);
        }
      }

      // ---------- tabel 1 ----------
      final bull = list.where((e) => e.bull).length, bear = list.length - bull;
      final unOpen = list.where((e) => e.state == 'open').length;
      final unInv = list.where((e) => e.state == 'invalid').length;
      final unExp = list.where((e) => e.state == 'expired').length;
      final isT = touched.where((e) => e.touchIdx < split).length;
      final unt = list.where((e) => !e.touched).toList();
      final isU = unt.where((e) => e.brkIdx < split).length;
      final h24 = touched.where((e) => e.touchIdx + _gapA <= n - 1).length;
      final h80 = touched.where((e) => e.touchIdx + _gapB <= n - 1).length;
      t1.writeln('| ${s.code} | ${s.iv} | $n | ${_ts(a.first.t.millisecondsSinceEpoch)} | ${_ts(a.last.t.millisecondsSinceEpoch)} | $bull | $bear | ${touched.length} | '
          '${unt.length} ($unOpen/$unInv/$unExp) | ${touched.where((e) => e.ambA1).length} | ${_thin(touched, _gapA).length} | ${_thin(touched, _gapB).length} | '
          '$isT | ${touched.length - isT} | $isU | ${unt.length - isU} | $h24 | $h80 | ${_ts(a[coveredTo].t.millisecondsSinceEpoch)} |');

      // ---------- tabel 2 ----------
      for (final h in s.htf) {
        if (touched.isEmpty || touched.first.biasOpen[h] == null) continue;
        var al = 0, op = 0, ne = 0, na = 0, amb = 0;
        final clean = <_Ev>[];
        for (final e in touched) {
          final c0 = _cls(e, e.biasOpen[h]!), c1 = _cls(e, e.biasClose[h]!);
          switch (c0) {
            case 'aligned':
              al++;
            case 'opposed':
              op++;
            case 'neutral':
              ne++;
            default:
              na++;
          }
          final ambT = c0 != c1;
          if (ambT) amb++;
          if ((c0 == 'aligned' || c0 == 'opposed') && !ambT && !e.ambA1) clean.add(e);
        }
        final thin = _thin(clean, _gapA);
        final cA = clean.where((e) => _cls(e, e.biasOpen[h]!) == 'aligned').length;
        final cO = clean.length - cA;
        final tA = thin.where((e) => _cls(e, e.biasOpen[h]!) == 'aligned').length;
        final tO = thin.length - tA;
        final tIs = thin.where((e) => e.touchIdx < split).length;
        t2.writeln('| ${s.code} | ${s.iv} | $h | $al | $op | $ne | $na | $amb | $cA | $cO | $tA | $tO | $tIs | ${thin.length - tIs} |');
      }

      // ---------- CSV inventaris ----------
      for (final e in list) {
        final oos = e.touched ? e.touchIdx >= split : e.brkIdx >= split;
        String f(Map<String, int> m, String h) => m[h]?.toString() ?? '';
        csv.writeln('${e.code},${e.iv},${e.dir},${e.fromMs},${e.brkMs},${e.lo},${e.hi},${e.state},${e.touched ? a[e.touchIdx].t.millisecondsSinceEpoch : ''},'
            '${e.ambA1 ? 1 : 0},${f(e.biasOpen, '60m')},${f(e.biasClose, '60m')},${f(e.biasOpen, '4h')},${f(e.biasClose, '4h')},${oos ? 1 : 0}');
      }
    }

    // ---------- tumpang tindih antar-TF (M5/M15 dan M15/H1 bukan sampel independen) ----------
    final ov = StringBuffer();
    for (final code in ['XAUUSD', 'BTCUSD']) {
      void pair(String fine, String coarse, int windowMs) {
        final f = touchedBySeries['$code|$fine'], c = touchedBySeries['$code|$coarse'];
        if (f == null || c == null || f.isEmpty) return;
        final fa = data['$code|$fine']!, ca = data['$code|$coarse']!;
        final ct = [for (final e in c) (e.dir, ca[e.touchIdx].t.millisecondsSinceEpoch)];
        var hit = 0;
        for (final e in f) {
          final tm = fa[e.touchIdx].t.millisecondsSinceEpoch;
          if (ct.any((x) => x.$1 == e.dir && (x.$2 - tm).abs() <= windowMs)) hit++;
        }
        ov.writeln('- $code: $hit dari ${f.length} event $fine (${(hit * 100 / f.length).toStringAsFixed(1)}%) punya event $coarse searah dengan sentuhan dalam ±${windowMs ~/ 3600000} jam.');
      }

      pair('5m', '15m', 6 * 3600000);
      pair('15m', '60m', 24 * 3600000);
    }

    b.writeln('# H2.1 — Inventaris data dan event OB (Deriv, data nyata; TANPA backtest outcome)');
    b.writeln('\nDibuat: ${DateTime.now().toUtc().toIso8601String()} (UTC). Waktu evaluasi = sentuhan pertama OB; HTF dibaca pada jam BUKA candle sentuhan dari candle HTF yang sudah close '
        '(sensitivitas: jam TUTUP candle sentuhan). Horizon MFE/MAE = $_gapA candle; trade = $_gapB candle. Pemisahan 60/40 kronologis per seri setelah $_warm candle pemanasan.');
    b.writeln('\nKeterangan kolom: A1 = candle sentuhan pertama juga close melewati sisi jauh zona. indep(N) = event setelah penjarangan >= N candle (semua arah). '
        '"bersih" = bukan A1 dan klasifikasi HTF sama pada jam buka dan jam tutup. Kolom "belum" = OB yang tidak pernah (sah) tersentuh: terbuka (data habis) / invalid (close menembus sisi jauh tanpa menyentuh) / kedaluwarsa (> ${SmcParams.obMaxAge} candle).');
    b.writeln('\n## Tabel 1 — Per seri OB\n');
    b.write(t1);
    b.writeln('\n## Tabel 2 — Klasifikasi HTF (hanya OB tersentuh)\n');
    b.write(t2);
    b.writeln('\n## Tumpang tindih antar-TF (bukan sampel independen untuk klaim gabungan)\n');
    b.write(ov.isEmpty ? '- (tidak ada data)\n' : ov);
    if (fails.isNotEmpty) {
      b.writeln('\n## Kegagalan / keterbatasan\n');
      for (final f in fails) {
        b.writeln('- $f');
      }
    }
    if (truncated) b.writeln('\n**Inventaris dipotong oleh batas waktu: tidak mencakup seluruh data.**');
    b.writeln('\nKetentuan penelusuran: stride evaluasi per seri = ${_series.map((s) => '${s.code} ${s.iv}:${s.stride}').join(', ')}; OB dicatat bila candle break berada di antara dua titik evaluasi.');

    Directory('h2_out').createSync(recursive: true);
    File('h2_out/report.md').writeAsStringSync(b.toString());
    File('h2_out/events.csv').writeAsStringSync(csv.toString());
    // ignore: avoid_print
    print('H2.1 selesai: seri=${touchedBySeries.length} gagal=${fails.length} dipotong=$truncated');
    expect(touchedBySeries.isNotEmpty, true, reason: 'tidak ada data Deriv nyata yang berhasil diproses: ${fails.join('; ')}');
  }, timeout: const Timeout(Duration(minutes: 85)));
}
