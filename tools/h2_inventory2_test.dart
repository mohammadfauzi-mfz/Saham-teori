// H2.1.2 — INVENTARIS OB BERINDEKS dari data BEKU (research_data/). TANPA outcome, TANPA data baru, TANPA perubahan lib/.
// Parameter (disetujui): warm-up 600 (evaluasi pertama di indeks 600), jendela analyzeSmc = 600 candle (seperti aplikasi), stride 1,
// S = 600 + floor((n-600)*0.6), embargo 80 candle sebelum S, jarak independensi utama 80 (sensitivitas 81), S1 dikeluarkan sebelum penjarangan.
// Urutan tahap: 1 tersentuh -> 2 bukan A1 -> 3 klasifikasi HTF stabil (searah/berlawanan) -> 4 tidak tersensor (= pool eligible)
//   -> 5 S1 -> 6 dapat dieksekusi -> 7 setelah embargo -> 8 setelah penjarangan.
// S1 = open candle (touchIdx+1) sudah di luar sisi jauh OB (beli: open < lo; jual: open > hi). Hanya memakai open sebelum trade berjalan.
// Sensor = touchIdx + 80 > n-1. Entri = open touchIdx+1; jendela outcome = touchIdx+1 .. touchIdx+80 (80 candle) -- outcome TIDAK dihitung di sini.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:saham_teori/data.dart';
import 'package:saham_teori/smc.dart';

const _warm = 600, _win = 600, _embargo = 80, _hor = 80, _gapMain = 80, _gapSens = 81;
const _budget = Duration(minutes: 70);

int imax(int a, int b) => a > b ? a : b;
int imin(int a, int b) => a < b ? a : b;

class Ev {
  final String code;
  final bool bull;
  final int fromIdx, brkIdx, fromMs, brkMs;
  final double lo, hi;
  int touchIdx = -1;
  String state = 'open'; // touched | open | invalid | expired
  bool a1 = false;
  final Map<String, int> b0 = {}, b1 = {}; // bias HTF pada jam buka / jam tutup candle sentuhan (1,-1,0,9=NA)
  Ev(this.code, this.bull, this.fromIdx, this.brkIdx, this.fromMs, this.brkMs, this.lo, this.hi);
  bool get touched => touchIdx >= 0;
  int get dir => bull ? 1 : -1;
  String get id => '$code|15m|${bull ? 'B' : 'S'}|$fromMs|$brkMs';
}

String cls(Ev e, int b) => (b == 9 || b == 0) ? 'nx' : (b == e.dir ? 'al' : 'op');

List<Candle> loadSeries(String code, String iv) {
  final bytes = File('research_data/${code}_$iv.csv.gz').readAsBytesSync();
  final lines = const LineSplitter().convert(utf8.decode(GZipCodec().decode(bytes)));
  final out = <Candle>[];
  for (final l in lines.skip(1)) {
    final p = l.split(',');
    out.add(Candle(DateTime.fromMillisecondsSinceEpoch(int.parse(p[0]) * 1000, isUtc: true), double.parse(p[1]), double.parse(p[2]), double.parse(p[3]),
        double.parse(p[4]), 0));
  }
  return out;
}

void scan(List<Candle> a, Ev e) {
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
      e.a1 = far;
      return;
    }
    if (far) {
      e.state = 'invalid';
      return;
    }
  }
  e.state = 'open';
}

int closedCount(List<Candle> h, int durMs, int ms) {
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

int biasAt(List<Candle> h, String iv, int ms, Map<int, int> cache) {
  final c = closedCount(h, ivDur(iv).inMilliseconds, ms);
  if (c < 60) return 9;
  final hit = cache[c];
  if (hit != null) return hit;
  final r = analyzeSmc(h.sublist(c > 600 ? c - 600 : 0, c))?.trend ?? 9;
  cache[c] = r;
  return r;
}

int cmpEv(Ev x, Ev y) {
  var c = x.touchIdx.compareTo(y.touchIdx);
  if (c != 0) return c;
  c = x.brkIdx.compareTo(y.brkIdx);
  return c != 0 ? c : x.fromIdx.compareTo(y.fromIdx);
}

List<Ev> thinFwd(List<Ev> xs, int gap) {
  final s = [...xs]..sort(cmpEv);
  final out = <Ev>[];
  for (final e in s) {
    if (out.isEmpty || e.touchIdx - out.last.touchIdx >= gap) out.add(e);
  }
  return out;
}

List<Ev> thinBwd(List<Ev> xs, int gap) {
  final s = [...xs]..sort(cmpEv);
  final out = <Ev>[];
  for (final e in s.reversed) {
    if (out.isEmpty || out.last.touchIdx - e.touchIdx >= gap) out.add(e);
  }
  return out.reversed.toList();
}

int weekOf(int ms) => (ms + 3 * 86400000) ~/ 604800000; // pekan UTC mulai Senin 00:00

String _t(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

/// Kualitas deret: urutan, kelipatan langkah, OHLC, dan jeda (menurut durasi dan jenis).
String quality(String name, List<Candle> a, int stepS, [int off = 0]) {
  var nonMono = 0, notMult = 0, bad = 0;
  final gaps = <String, int>{'<=2 jam': 0, '2-8 jam': 0, '>8 jam akhir-pekan': 0, '>8 jam lain': 0};
  var maxGapH = 0.0;
  for (var i = 0; i < a.length; i++) {
    final c = a[i];
    final s = c.t.millisecondsSinceEpoch ~/ 1000;
    if ((s + off) % stepS != 0) notMult++;
    if (!(c.o.isFinite && c.h.isFinite && c.l.isFinite && c.c.isFinite) || c.h < c.l || c.h < c.o || c.h < c.c || c.l > c.o || c.l > c.c) bad++;
    if (i > 0) {
      final d = s - a[i - 1].t.millisecondsSinceEpoch ~/ 1000;
      if (d <= 0) nonMono++;
      if (d > stepS) {
        final gh = (d - stepS) / 3600;
        if (gh > maxGapH) maxGapH = gh;
        final st = a[i - 1].t;
        final wk = st.weekday == 5 || st.weekday == 6 || st.weekday == 7;
        final k = gh <= 2 ? '<=2 jam' : (gh <= 8 ? '2-8 jam' : (wk ? '>8 jam akhir-pekan' : '>8 jam lain'));
        gaps[k] = gaps[k]! + 1;
      }
    }
  }
  return '| $name | ${a.length} | ${_t(a.first.t.millisecondsSinceEpoch)} | ${_t(a.last.t.millisecondsSinceEpoch)} | $nonMono | $notMult | $bad | '
      '${gaps['<=2 jam']} | ${gaps['2-8 jam']} | ${gaps['>8 jam akhir-pekan']} | ${gaps['>8 jam lain']} | ${maxGapH.toStringAsFixed(1)} |';
}

/// Jenis jeda di dalam jendela [from, to] (indeks candle): 0 = tidak ada, 1 = ada jeda kecil/sedang (<=8 jam), 2 = jeda > 8 jam.
int windowGap(List<Candle> a, int from, int to, int stepS) {
  var r = 0;
  for (var i = from + 1; i <= to; i++) {
    final d = (a[i].t.millisecondsSinceEpoch - a[i - 1].t.millisecondsSinceEpoch) ~/ 1000;
    if (d > stepS) {
      final gh = (d - stepS) / 3600;
      if (gh > 8) return 2;
      r = 1;
    }
  }
  return r;
}

String zkey(SmcZone z, int off) => '${z.bull ? 'B' : 'S'}|${off + z.from}|${off + z.brk}|${z.lo}|${z.hi}|${z.status.name}';
Set<String> obSet(Smc sm, int off, int minBrkAbs) => {
      for (final z in sm.hist)
        if (z.kind == 'OB' && off + z.brk >= minBrkAbs) zkey(z, off)
    };

void main() {
  test('H2.1.2 inventaris OB berindeks dari data beku (tanpa outcome)', () async {
    final started = DateTime.now();
    final rep = StringBuffer();
    final fails = <String>[]; // pelanggaran validasi
    var truncated = false;

    final manifest = File('research_data/manifest.json').readAsStringSync();
    rep.writeln('# H2.1.2 — Inventaris OB berindeks (data beku; TANPA outcome)\n');
    rep.writeln('Dibuat: ${DateTime.now().toUtc().toIso8601String()} (UTC). Parameter: warm-up $_warm, jendela $_win, stride 1, embargo $_embargo, jarak utama $_gapMain (sensitivitas $_gapSens), '
        'S = 600 + floor((n-600)*0,6). Biaya (nanti, H2.2) hanyalah skenario asumsi, bukan biaya aktual Deriv.\n');
    rep.writeln('## Manifest data beku (SHA-256 diverifikasi oleh langkah workflow `sha256sum -c`)\n\n```json\n$manifest\n```\n');

    final data = <String, List<Candle>>{};
    for (final k in [
      ['XAUUSD', '15m'],
      ['XAUUSD', '60m'],
      ['BTCUSD', '15m'],
      ['BTCUSD', '60m'],
      ['BTCUSD', '4h'],
    ]) {
      data['${k[0]}|${k[1]}'] = loadSeries(k[0], k[1]);
    }
    data['XAUUSD|4h'] = aggregate4h(data['XAUUSD|60m']!); // sama dengan aplikasi (batas MT5, +2 jam)

    rep.writeln('## Kualitas data\n');
    rep.writeln('| seri | candle | awal (UTC) | akhir (UTC) | urutan tak naik | bukan kelipatan langkah | OHLC rusak | jeda <=2j | jeda 2-8j | jeda >8j akhir-pekan | jeda >8j lain | jeda maks (jam) |');
    rep.writeln('|---|---|---|---|---|---|---|---|---|---|---|---|');
    const steps = {'15m': 900, '60m': 3600, '4h': 14400};
    for (final e in data.entries) {
      final iv = e.key.split('|')[1];
      rep.writeln(quality(e.key + (e.key == 'XAUUSD|4h' ? ' (agregasi H1, offset +2j)' : ''), e.value, steps[iv]!, e.key == 'XAUUSD|4h' ? 7200 : 0));
    }

    final htfOf = <String, List<String>>{'XAUUSD': ['60m', '4h'], 'BTCUSD': ['60m', '4h']};
    final events = StringBuffer(
        'code,fromIdx,brkIdx,touchIdx,state,a1,dir,lo,hi,id,c0_60m,c1_60m,c0_4h,c1_4h,elig_60m,s1_60m,emb_60m,sel80_60m,sel81_60m,period_60m,elig_4h,s1_4h,emb_4h,sel80_4h,sel81_4h,period_4h\n');
    final tables = StringBuffer(), s1tab = StringBuffer(), cmpTab = StringBuffer(), valTab = StringBuffer(), eqTab = StringBuffer(), winTab = StringBuffer();
    cmpTab.writeln('| instr | HTF | jarak 80 maju | 80 mundur (sens.) | jarak 81 maju (sens.) | IS/OOS 80 maju (searah/berlawanan) | pekan IS/OOS | event per pekan IS/OOS |');
    cmpTab.writeln('|---|---|---|---|---|---|---|---|');
    s1tab.writeln('| instr | HTF | periode | kelas | pool eligible (penyebut) | S1 | S1% | dapat dieksekusi |');
    s1tab.writeln('|---|---|---|---|---|---|---|---|');
    winTab.writeln('| instr | HTF | sampel utama | jendela dengan jeda <=8 jam | jendela dengan jeda >8 jam |');
    winTab.writeln('|---|---|---|---|---|');
    eqTab.writeln('| instr | diagnostik | sampel t | tidak sama | catatan |');
    eqTab.writeln('|---|---|---|---|---|');

    for (final code in ['XAUUSD', 'BTCUSD']) {
      final a = data['$code|15m']!;
      final n = a.length;
      final S = 600 + ((n - 600) * 0.6).floor();
      rep.writeln('');
      // ---------- inventaris stride 1, jendela 600 ----------
      final evs = <String, Ev>{};
      var nullCalls = 0, calls = 0;
      for (var t = _warm; t < n; t++) {
        if (t % 500 == 0 && DateTime.now().difference(started) > _budget) {
          truncated = true;
          fails.add('$code: inventaris dipotong di t=$t/$n (batas waktu)');
          break;
        }
        final ws = t - (_win - 1);
        final w = a.sublist(ws, t + 1);
        if (w.length != _win) fails.add('$code t=$t: panjang jendela ${w.length} != $_win');
        final sm = analyzeSmc(w);
        calls++;
        if (sm == null) {
          nullCalls++;
          continue;
        }
        for (final z in sm.hist) {
          if (z.kind != 'OB' || ws + z.brk != t) continue;
          final e = Ev(code, z.bull, ws + z.from, t, a[ws + z.from].t.millisecondsSinceEpoch, a[t].t.millisecondsSinceEpoch, z.lo, z.hi);
          if (evs.containsKey(e.id)) fails.add('$code: identitas OB ganda ${e.id}');
          evs[e.id] = e;
        }
      }
      final list = evs.values.toList()..sort((x, y) => x.brkIdx != y.brkIdx ? x.brkIdx.compareTo(y.brkIdx) : x.fromIdx.compareTo(y.fromIdx));
      final fk = <String>{};
      for (final e in list) {
        if (!fk.add('${e.dir}|${e.fromIdx}|${e.brkIdx}')) fails.add('$code: pasangan (arah,fromIdx,brkIdx) ganda ${e.id}');
        scan(a, e);
      }
      final touched = list.where((e) => e.touched).toList();
      final bull = list.where((e) => e.bull).length;
      rep.writeln('## $code M15 — n=$n, S=$S (IS: touchIdx < $S; OOS: touchIdx >= $S; embargo: touchIdx ${S - _embargo}..${S - 1})\n');
      rep.writeln('- Evaluasi: $calls panggilan `analyzeSmc` (jendela $_win), null=$nullCalls. OB tercatat: ${list.length} (bull $bull, bear ${list.length - bull}); '
          'tersentuh ${touched.length}; belum tersentuh: terbuka ${list.where((e) => e.state == 'open').length}, invalid ${list.where((e) => e.state == 'invalid').length}, kedaluwarsa ${list.where((e) => e.state == 'expired').length}.');
      final isU = list.where((e) => !e.touched && e.brkIdx < S).length;
      rep.writeln('- OB belum tersentuh IS/OOS (menurut brkIdx): $isU / ${list.length - touched.length - isU}. OB bersama A1: ${touched.where((e) => e.a1).length}.');

      // ---------- diagnostik kesetaraan dengan pemanggilan aplikasi ----------
      {
        var diffP = 0, diffT = 0, diff300 = 0, diff1200 = 0, samples = 0, maxAge300 = 0, thrown = 0;
        final sampleT = <int>[];
        for (var t = _warm; t < n; t += 37) {
          sampleT.add(t);
        }
        for (final t in sampleT) {
          try {
            final ws = t - (_win - 1);
            final slice = analyzeSmc(a.sublist(ws, t + 1));
            final prefix = analyzeSmc(a.sublist(0, t + 1)); // cara aplikasi: seluruh riwayat, internal s0 = n-600
            final w300 = analyzeSmc(a.sublist(t - 299, t + 1));
            final w1200 = analyzeSmc(a.sublist(imax(0, t - 1199), t + 1)); // dipotong internal menjadi 600
            if (slice == null || prefix == null || w300 == null || w1200 == null) {
              thrown++;
              continue;
            }
            samples++;
            final sS = obSet(slice, ws, 0), sP = obSet(prefix, 0, 0);
            if (sS.length != sP.length || !sS.containsAll(sP)) diffP++;
            if (slice.trend != prefix.trend || slice.allBreaks.length != prefix.allBreaks.length) diffT++;
            final s600 = obSet(slice, ws, t - 299), s300 = obSet(w300, t - 299, t - 299);
            if (s600.length != s300.length || !s600.containsAll(s300)) {
              diff300++;
              for (final k in s600.difference(s300).union(s300.difference(s600))) {
                final brk = int.parse(k.split('|')[2]);
                maxAge300 = imax(maxAge300, t - brk);
              }
            }
            final s1200 = obSet(w1200, imax(0, t - 1199), 0);
            if (s1200.length != sS.length || !s1200.containsAll(sS)) diff1200++;
          } catch (e) {
            thrown++;
          }
        }
        eqTab.writeln('| $code | prefix penuh (cara aplikasi) vs jendela 600: himpunan OB (from,brk,lo,hi,status) | $samples | $diffP | s0 sama (n-600), sehingga identitas harus identik |');
        eqTab.writeln('| $code | prefix penuh vs jendela 600: trend dan jumlah break | $samples | $diffT | |');
        eqTab.writeln('| $code | jendela 300 vs 600 (OB dengan brk dalam 300 candle terakhir) | $samples | $diff300 | umur terjauh dari ujung jendela yang berbeda: $maxAge300 candle |');
        eqTab.writeln('| $code | input 1200 vs 600 | $samples | $diff1200 | **keterbatasan:** `analyzeSmc` memotong input menjadi 600 (s0=n-600), jadi ini bukan uji independen jendela 1200 |');
        if (thrown > 0) eqTab.writeln('| $code | pemanggilan gagal/null | $samples | $thrown | |');
        if (diffP > 0 || diffT > 0) fails.add('$code: pemanggilan prefix penuh dan jendela 600 tidak setara (OB $diffP, trend/break $diffT dari $samples sampel)');
      }

      // ---------- HTF ----------
      final hs = <String, List<Candle>>{for (final h in htfOf[code]!) h: data['$code|$h']!};
      final caches = <String, Map<int, int>>{for (final h in htfOf[code]!) h: <int, int>{}};
      final durMs = 900 * 1000;
      for (final e in touched) {
        final tOpen = a[e.touchIdx].t.millisecondsSinceEpoch;
        for (final h in htfOf[code]!) {
          e.b0[h] = biasAt(hs[h]!, h, tOpen, caches[h]!);
          e.b1[h] = biasAt(hs[h]!, h, tOpen + durMs, caches[h]!);
        }
      }
      // diagnostik HTF: prefix penuh vs 600 terakhir
      for (final h in htfOf[code]!) {
        final hh = hs[h]!;
        var diff = 0, s = 0;
        for (var c = 100; c <= hh.length; c += 53) {
          final x = analyzeSmc(hh.sublist(0, c))?.trend, y = analyzeSmc(hh.sublist(c > 600 ? c - 600 : 0, c))?.trend;
          s++;
          if (x != y) diff++;
        }
        eqTab.writeln('| $code | trend HTF $h: prefix penuh vs 600 terakhir | $s | $diff | |');
        if (diff > 0) fails.add('$code HTF $h: trend prefix penuh != jendela 600 pada $diff sampel');
      }

      // ---------- tahap penyaringan per HTF ----------
      final pm = <String, Map<String, Object>>{};
      for (final h in htfOf[code]!) {
        String per(Ev e) => e.touchIdx < S ? 'IS' : 'OOS';
        final tag = '$code M15 / HTF $h';
        String row(String name, List<Ev> xs) {
          int c(String k, String p) => xs.where((e) => cls(e, e.b0[h]!) == k && (p == '*' || per(e) == p)).length;
          final nx = xs.where((e) => cls(e, e.b0[h]!) == 'nx').length;
          return '| $name | ${xs.length} | ${c('al', '*')} | ${c('op', '*')} | $nx | ${c('al', 'IS')} | ${c('op', 'IS')} | ${c('al', 'OOS')} | ${c('op', 'OOS')} |';
        }

        final st1 = touched;
        final st2 = st1.where((e) => !e.a1).toList();
        final st3 = st2.where((e) {
          final c0 = cls(e, e.b0[h]!), c1 = cls(e, e.b1[h]!);
          return c0 != 'nx' && c0 == c1;
        }).toList();
        final st4 = st3.where((e) => e.touchIdx + _hor <= n - 1).toList(); // pool eligible
        final s1 = st4.where((e) => e.bull ? a[e.touchIdx + 1].o < e.lo : a[e.touchIdx + 1].o > e.hi).toList();
        final s1ids = {for (final e in s1) e.id};
        final st6 = st4.where((e) => !s1ids.contains(e.id)).toList();
        final st7 = st6.where((e) => !(e.touchIdx >= S - _embargo && e.touchIdx < S)).toList();
        final f80 = thinFwd(st7, _gapMain), b80 = thinBwd(st7, _gapMain), f81 = thinFwd(st7, _gapSens);

        tables.writeln('\n### $tag\n');
        tables.writeln('Rincian netral/NA pada tahap 1: netral ${st1.where((e) => e.b0[h] == 0).length}, NA ${st1.where((e) => e.b0[h] == 9).length}. '
            'Ambigu waktu-HTF yang dikeluarkan di tahap 3 (di luar A1): ${st2.length - st3.length}; tersensor dikeluarkan di tahap 4: ${st3.length - st4.length}.\n');
        tables.writeln('| tahap | total | searah | berlawanan | netral/NA | IS searah | IS berlawanan | OOS searah | OOS berlawanan |');
        tables.writeln('|---|---|---|---|---|---|---|---|---|');
        tables.writeln(row('1. seluruh OB tersentuh', st1));
        tables.writeln(row('2. setelah A1 dikeluarkan', st2));
        tables.writeln(row('3. setelah ambigu-HTF (dan netral/NA) dikeluarkan', st3));
        tables.writeln(row('4. setelah sensor dikeluarkan = **pool eligible**', st4));
        tables.writeln(row('5. S1 (tidak dapat dieksekusi)', s1));
        tables.writeln(row('6. dapat dieksekusi (4 − 5)', st6));
        tables.writeln(row('7. setelah embargo', st7));
        tables.writeln(row('8. setelah penjarangan (jarak $_gapMain, maju) = **sampel utama**', f80));

        for (final p in ['IS', 'OOS', 'semua']) {
          for (final k in ['al', 'op', 'total']) {
            bool inK(Ev e) => k == 'total' || cls(e, e.b0[h]!) == k;
            bool inP(Ev e) => p == 'semua' || per(e) == p;
            final pool = st4.where((e) => inK(e) && inP(e)).length;
            final s1n = s1.where((e) => inK(e) && inP(e)).length;
            s1tab.writeln('| $code | $h | $p | ${k == 'al' ? 'searah' : (k == 'op' ? 'berlawanan' : 'total')} | $pool | $s1n | ${pool == 0 ? '-' : (s1n * 100 / pool).toStringAsFixed(1)}% | ${pool - s1n} |');
          }
        }

        // sensitivitas jarak, pekan, jendela
        int wk(List<Ev> xs, String p) => xs.where((e) => per(e) == p).map((e) => weekOf(a[e.touchIdx + 1].t.millisecondsSinceEpoch)).toSet().length;
        String al_op(List<Ev> xs, String p) =>
            '${xs.where((e) => per(e) == p && cls(e, e.b0[h]!) == 'al').length}/${xs.where((e) => per(e) == p && cls(e, e.b0[h]!) == 'op').length}';
        String fmt(List<Ev> xs) => '${xs.length} (${xs.where((e) => cls(e, e.b0[h]!) == 'al').length}/${xs.where((e) => cls(e, e.b0[h]!) == 'op').length})';
        final wI = wk(f80, 'IS'), wO = wk(f80, 'OOS');
        final nI = f80.where((e) => per(e) == 'IS').length, nO = f80.where((e) => per(e) == 'OOS').length;
        cmpTab.writeln('| $code | $h | ${fmt(f80)} | ${fmt(b80)} | ${fmt(f81)} | IS ${al_op(f80, 'IS')}; OOS ${al_op(f80, 'OOS')} | $wI / $wO | '
            '${wI == 0 ? '-' : (nI / wI).toStringAsFixed(1)} / ${wO == 0 ? '-' : (nO / wO).toStringAsFixed(1)} |');
        var g1 = 0, g2 = 0;
        for (final e in f80) {
          final g = windowGap(a, e.touchIdx, e.touchIdx + _hor, 900);
          if (g == 1) g1++;
          if (g == 2) g2++;
        }
        winTab.writeln('| $code | $h | ${f80.length} | $g1 | $g2 |');

        // ---------- validasi ----------
        final ids = <String>{};
        for (final e in f80) {
          if (!ids.add(e.id)) fails.add('$tag: event ganda di sampel utama ${e.id}');
        }
        final srt = [...f80]..sort(cmpEv);
        for (var i = 1; i < srt.length; i++) {
          if (srt[i].touchIdx - srt[i - 1].touchIdx < _gapMain) fails.add('$tag: jarak < $_gapMain antara ${srt[i - 1].id} dan ${srt[i].id}');
        }
        for (final e in f80) {
          if (e.touchIdx + _hor > n - 1) fails.add('$tag: event tersensor di sampel ${e.id}');
          if (e.touchIdx >= S - _embargo && e.touchIdx < S) fails.add('$tag: event embargo di sampel ${e.id}');
          if (s1ids.contains(e.id)) fails.add('$tag: S1 di sampel ${e.id}');
          if (e.a1) fails.add('$tag: A1 di sampel ${e.id}');
        }
        final isMax = f80.where((e) => per(e) == 'IS').fold<int>(-1, (m, e) => imax(m, e.touchIdx));
        final oosMin = f80.where((e) => per(e) == 'OOS').fold<int>(1 << 60, (m, e) => imin(m, e.touchIdx));
        if (isMax >= S || oosMin < S || isMax + _hor >= oosMin) fails.add('$tag: IS/OOS tidak kronologis atau jendela IS menjangkau OOS (isMax=$isMax, oosMin=$oosMin, S=$S)');
        // monotonik antar-tahap
        if (!(st1.length >= st2.length && st2.length >= st3.length && st3.length >= st4.length && st4.length >= st6.length && st6.length >= st7.length && st7.length >= f80.length)) {
          fails.add('$tag: jumlah antar-tahap tidak monoton');
        }
        if (st4.length != s1.length + st6.length) fails.add('$tag: pool eligible != S1 + dapat dieksekusi');
        valTab.writeln('- $tag: event ganda 0 jika tidak ada baris pelanggaran; sampel utama ${f80.length}; jarak minimum aktual ${srt.length < 2 ? '-' : [for (var i = 1; i < srt.length; i++) srt[i].touchIdx - srt[i - 1].touchIdx].reduce(imin)} candle; '
            'IS maks touchIdx $isMax (batas ${S - _embargo - 1}), OOS min touchIdx $oosMin (batas $S).');

        // ---------- CSV ----------
        final sel80 = {for (final e in f80) e.id}, sel81 = {for (final e in f81) e.id};
        pm[h] = {
          'st4': {for (final e in st4) e.id},
          's1': s1ids,
          'st7': {for (final e in st7) e.id},
          'sel80': sel80,
          'sel81': sel81,
          'S': S,
        };
      }

      // tulis CSV event (semua OB tercatat)
      for (final e in list) {
        String col(String h) {
          final m = pm[h]!;
          final elig = (m['st4'] as Set<String>).contains(e.id) ? 1 : 0;
          final s1 = (m['s1'] as Set<String>).contains(e.id) ? 1 : 0;
          final emb = e.touched && e.touchIdx >= S - _embargo && e.touchIdx < S ? 1 : 0;
          final s80 = (m['sel80'] as Set<String>).contains(e.id) ? 1 : 0;
          final s81 = (m['sel81'] as Set<String>).contains(e.id) ? 1 : 0;
          return '$elig,$s1,$emb,$s80,$s81,${e.touched ? (e.touchIdx < S ? 'IS' : 'OOS') : (e.brkIdx < S ? 'IS_untouched' : 'OOS_untouched')}';
        }

        String bb(Map<String, int> m, String h) => e.touched ? (m[h]?.toString() ?? '') : '';
        events.writeln('$code,${e.fromIdx},${e.brkIdx},${e.touchIdx},${e.state},${e.a1 ? 1 : 0},${e.dir},${e.lo},${e.hi},${e.id},'
            '${bb(e.b0, '60m')},${bb(e.b1, '60m')},${bb(e.b0, '4h')},${bb(e.b1, '4h')},${col('60m')},${col('4h')}');
      }
    }

    rep.writeln('\n## Tabel tahap penyaringan (per instrumen dan HTF; IS/OOS menurut touchIdx vs S, sebelum embargo)\n');
    rep.write(tables);
    rep.writeln('\n## S1: pembilang dan penyebut\n');
    rep.writeln('S1% = S1 / pool eligible (tahap 4: setelah A1, ambigu-HTF, dan sensor dikeluarkan) × 100%. Penyebut dan pembilang pada kelas, HTF, dan periode yang sama. Periode sebelum embargo.\n');
    rep.write(s1tab);
    rep.writeln('\n## Perbandingan jarak 80 dan 81 (angka total (searah/berlawanan)) dan cakupan pekan\n');
    rep.write(cmpTab);
    rep.writeln('\n## Jeda pasar di dalam jendela 80 candle sampel utama (hanya penanda; tidak ada event dikeluarkan)\n');
    rep.write(winTab);
    rep.writeln('\n## Diagnostik kesetaraan implementasi H2 dengan pemanggilan aplikasi\n');
    rep.writeln('Uji dilakukan hanya pada sampel titik t (setiap 37 candle dari indeks $_warm) pada data beku ini; tidak ada klaim stabilitas di luar sampel itu.\n');
    rep.write(eqTab);
    rep.writeln('\n## Validasi\n');
    rep.write(valTab);
    rep.writeln('\n- Pelanggaran validasi: ${fails.length}${fails.isEmpty ? '' : '\n${fails.map((f) => '  - $f').join('\n')}'}');
    if (truncated) rep.writeln('\n**Inventaris dipotong oleh batas waktu.**');
    rep.writeln('\nTidak ada outcome (TP/SL/R/MFE/MAE/hit) yang dibaca atau dihitung. Tidak ada kesimpulan tentang keunggulan strategi.');

    Directory('h2_out3').createSync(recursive: true);
    File('h2_out3/report.md').writeAsStringSync(rep.toString());
    File('h2_out3/events2.csv').writeAsStringSync(events.toString());
    // ignore: avoid_print
    print('H2.1.2 inventaris selesai: pelanggaran=${fails.length} dipotong=$truncated');
    expect(fails, isEmpty, reason: fails.take(5).join('; '));
  }, timeout: const Timeout(Duration(minutes: 90)));
}

