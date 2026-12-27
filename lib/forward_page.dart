import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'deriv.dart';
import 'learner.dart';
import 'position.dart';

/// Uji maju: hasil nyata setiap setup "SIAP" yang dicatat otomatis oleh aplikasi.
class ForwardPage extends StatefulWidget {
  const ForwardPage({super.key});
  @override
  State<ForwardPage> createState() => _ForwardPageState();
}

class _Band {
  final String name;
  int n = 0, w = 0;
  double sumR = 0, sumP = 0, sumV = 0;
  _Band(this.name);

  /// Selisih jumlah menang vs harapan acak, dalam simpangan baku (z). ≥2 = cukup beda dari kebetulan.
  double get z => n == 0 || sumV <= 0 ? 0 : (w - sumP) / math.sqrt(sumV);
  void add(LockedPos p) {
    n++;
    final r = p.closeR ?? 0;
    if (r > 0) w++;
    sumR += r;
    final q = 1 / (1 + p.rr);
    sumP += q; // peluang menang bila harga acak
    sumV += q * (1 - q);
  }
}

class _ForwardPageState extends State<ForwardPage> {
  List<LockedPos> all = [];
  Map<String, LStat> ls = {};
  bool loading = true, learnOn = true;
  String filter = 'all'; // all | real | deriv

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final l = await Positions.all();
    final st = await Learner.stats(force: true);
    final on = await Learner.isOn();
    if (mounted) {
      setState(() {
        ls = st;
        learnOn = on;
        all = l.where((p) => p.auto).toList();
        loading = false;
      });
    }
  }

  Widget band(_Band b) {
    if (b.n == 0) return ListTile(dense: true, title: Text(b.name), trailing: const Text('-'));
    final wr = b.w / b.n * 100, rnd = b.sumP / b.n * 100, avg = b.sumR / b.n;
    return ListTile(
        dense: true,
        title: Text('${b.name}  •  ${b.n} setup'),
        subtitle: Text('Menang ${wr.toStringAsFixed(0)}% (acak ≈ ${rnd.toStringAsFixed(0)}%)'),
        trailing: Text('${avg >= 0 ? '+' : ''}${avg.toStringAsFixed(2)}R',
            style: TextStyle(fontWeight: FontWeight.bold, color: avg > 0 ? Colors.greenAccent : Colors.redAccent)));
  }

  List<Widget> _evidence(List<LockedPos> done) {
    final out = <Widget>[];
    final rows = <List<dynamic>>[];
    for (final e in Learner.labels.entries) {
      final b = _Band(e.value);
      for (final p in done) {
        if (!isDeriv(p.code) && p.feats.contains(e.key)) b.add(p);
      }
      if (b.n == 0) continue;
      rows.add([b, b.z]);
    }
    rows.sort((a, c) => (c[1] as double).compareTo(a[1] as double));
    for (final r in rows) {
      final b = r[0] as _Band, z = r[1] as double;
      String ic;
      Color col;
      if (b.n < 30) {
        ic = '⏳';
        col = Colors.white54;
      } else if (z >= 2) {
        ic = '✅';
        col = Colors.greenAccent;
      } else if (z <= -2) {
        ic = '❌';
        col = Colors.redAccent;
      } else {
        ic = '➖';
        col = Colors.white70;
      }
      out.add(ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('$ic ${b.name}', style: TextStyle(fontSize: 13, color: col)),
          subtitle: Text('${b.n} setup • menang ${(b.w / b.n * 100).toStringAsFixed(0)}% (acak ${(b.sumP / b.n * 100).toStringAsFixed(0)}%) • ${(b.sumR / b.n).toStringAsFixed(2)}R rata-rata',
              style: const TextStyle(fontSize: 11)),
          trailing: Text('z ${z.toStringAsFixed(1)}', style: TextStyle(fontSize: 12, color: col))));
    }
    if (out.isEmpty) {
      out.add(const Text('Belum ada setup selesai dengan data faktor (hanya forex & saham, bukan Deriv).', style: TextStyle(fontSize: 12, color: Colors.white54)));
    }
    return out;
  }

  Widget _evRow(_Band b) {
    if (b.n == 0) return ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(b.name, style: const TextStyle(fontSize: 13)), trailing: const Text('-'));
    final z = b.z;
    String ic;
    Color col;
    if (b.n < 30) {
      ic = '⏳';
      col = Colors.white54;
    } else if (z >= 2) {
      ic = '✅';
      col = Colors.greenAccent;
    } else if (z <= -2) {
      ic = '❌';
      col = Colors.redAccent;
    } else {
      ic = '➖';
      col = Colors.white70;
    }
    return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text('$ic ${b.name}', style: TextStyle(fontSize: 13, color: col)),
        subtitle: Text(
            '${b.n} kasus • TP1 lebih dulu ${(b.w / b.n * 100).toStringAsFixed(0)}% (acak ${(b.sumP / b.n * 100).toStringAsFixed(0)}%) • ${(b.sumR / b.n).toStringAsFixed(2)}R rata-rata',
            style: const TextStyle(fontSize: 11)),
        trailing: Text('z ${z.toStringAsFixed(1)}', style: TextStyle(fontSize: 12, color: col)));
  }

  List<Widget> _bbSection(List<LockedPos> bb) {
    final done = bb.where((p) => p.status == 'TP1' || p.status == 'SL').toList();
    final out = <Widget>[
      const Text('Setup Bollinger Band', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('RR tetap 1:1 (sesuai video), jadi baru untung bila TP tercapai > 50% kasus setelah biaya. Belum terbukti; nilai setelah 100+ kasus.',
          style: TextStyle(fontSize: 11, color: Colors.white54)),
      Text('Selesai: ${done.length} • Masih berjalan: ${bb.where((p) => p.active).length}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
    ];
    const defs = [
      ['bb_all', 'Semua setup Bollinger'],
      ['bb_s1', 'S1 Pantulan sideways'],
      ['bb_s2', 'S2 Breakout'],
      ['bb_s3', 'S3 Pullback ke mid BB'],
      ['bb_s4', 'S4 Div AO 3T + Mid BB'],
      ['bb_s5', 'S5 Div AO 2T + breakout'],
      ['bb_s6', 'S6 Breakout Asia (XAUUSD)'],
      ['bb_s7', 'S7 Sweep Asia + CHoCH (XAUUSD)'],
      ['ses_asia', 'Sesi Asia (XAUUSD)'],
      ['ses_london', 'Sesi London (XAUUSD)'],
      ['ses_ny', 'Sesi New York (XAUUSD)'],
      ['bb_buy', 'BUY'],
      ['bb_sell', 'SELL'],
    ];
    for (final e in defs) {
      final b = _Band(e[1]);
      for (final p in done) {
        if (p.feats.contains(e[0])) b.add(p);
      }
      out.add(_evRow(b));
    }
    return out;
  }

  List<Widget> _bflySection(List<LockedPos> bf) {
    final done = bf.where((p) => p.status == 'TP1' || p.status == 'SL').toList();
    final out = <Widget>[
      const Text('Pola Butterfly (harmonic)', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text('Dicatat otomatis saat harga di PRZ dan ada candle konfirmasi. Heuristik belum terbukti; anggap petunjuk sampai 100+ kasus.',
          style: TextStyle(fontSize: 11, color: Colors.white54)),
      Text('Selesai: ${done.length} • Masih berjalan: ${bf.where((p) => p.active).length}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
    ];
    const defs = [
      ['bf_all', 'Semua Butterfly terkonfirmasi'],
      ['bf_bull', 'Bullish (BUY)'],
      ['bf_bear', 'Bearish (SELL)'],
      ['bf_htf', 'Dari TF zona gaya'],
    ];
    for (final e in defs) {
      final b = _Band(e[1]);
      for (final p in done) {
        if (p.feats.contains(e[0])) b.add(p);
      }
      out.add(_evRow(b));
    }
    return out;
  }

  /// Perbandingan SMC vs zona Rekomendasi, dan faktor-faktor zona.
  List<Widget> _zoneSection(List<LockedPos> zf, _Band smcAll) {
    final zdone = zf.where((p) => p.status == 'TP1' || p.status == 'SL').toList();
    final zopen = zf.where((p) => p.active).length;
    const defs = [
      ['z_all', 'Semua zona tersentuh (Netral ke atas)'],
      ['z_kuat', 'Zona level Kuat'],
      ['z_tf', 'Zona dari TF analisis'],
      ['z_htf', 'Zona dari TF zona gaya'],
      ['z_trend', 'Searah TF besar'],
      ['z_anti', 'Melawan TF besar'],
      ['z_conf', 'Ada konfirmasi CHoCH/MSS TF kecil'],
      ['z_smc', 'Bertumpuk zona SMC'],
      ['z_fresh', 'Zona segar (diuji ≤1×)'],
    ];
    final out = <Widget>[
      const Text('Zona Rekomendasi vs SMC', style: TextStyle(fontWeight: FontWeight.bold)),
      const Text(
          'Setiap zona kuat/netral yang benar-benar tersentuh dicatat otomatis (entry di titik ideal), lalu dinilai TP1 atau SL lebih dulu. '
          'Pembandingan ini yang menjawab mana yang lebih baik di instrumen kamu. Anggap petunjuk sampai 100+ kasus.',
          style: TextStyle(fontSize: 11, color: Colors.white54)),
      Text('Selesai: ${zdone.length} • Masih berjalan: $zopen', style: const TextStyle(fontSize: 12, color: Colors.white70)),
      _evRow(smcAll),
    ];
    for (final e in defs) {
      final b = _Band(e[1]);
      for (final p in zdone) {
        if (p.feats.contains(e[0])) b.add(p);
      }
      out.add(_evRow(b));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final fl0 = all.where((p) => filter == 'all' || (filter == 'deriv') == isDeriv(p.code)).toList();
    final fl = fl0.where((p) => !p.feats.contains('z_all') && !p.feats.contains('bf_all') && !p.feats.contains('bb_all')).toList(); // setup SMC
    final bf = fl0.where((p) => p.feats.contains('bf_all')).toList(); // pola Butterfly
    final bb = fl0.where((p) => p.feats.contains('bb_all')).toList(); // setup Bollinger
    final zf = fl0.where((p) => p.feats.contains('z_all')).toList(); // zona Rekomendasi
    final done = fl.where((p) => p.status == 'TP1' || p.status == 'SL').toList();
    final open = fl.where((p) => p.active).length;
    final expired = fl.where((p) => p.status == 'BATAL').length;
    final tot = _Band('Semua'), hi = _Band('Skor ≥ 70'), mid = _Band('Skor 45–69'), lo = _Band('Skor < 45');
    for (final p in done) {
      tot.add(p);
      final s = p.score;
      if (s == null) continue;
      (s >= 70 ? hi : (s >= 45 ? mid : lo)).add(p);
    }
    String verdict;
    Color vc = Colors.amber;
    if (tot.n < 30) {
      verdict = 'Data belum cukup (${tot.n} dari minimal 100 setup). Jangan menyimpulkan apa pun dulu: hasil 10 transaksi sangat dipengaruhi keberuntungan.';
    } else {
      final avg = tot.sumR / tot.n;
      final wr = tot.w / tot.n * 100, rnd = tot.sumP / tot.n * 100;
      if (avg > 0.1 && wr > rnd + 3 && tot.z >= 2) {
        verdict = 'Sejauh ini sinyal aplikasi lebih baik dari tebakan acak (menang ${wr.toStringAsFixed(0)}% vs acak ${rnd.toStringAsFixed(0)}%, rata-rata ${avg.toStringAsFixed(2)}R). Teruskan uji sampai 100+ setup sebelum memakai uang besar.';
        vc = Colors.greenAccent;
      } else if (avg < 0) {
        verdict = 'Sejauh ini sinyal ini merugi (rata-rata ${avg.toStringAsFixed(2)}R). Jangan pakai uang sungguhan untuk instrumen/timeframe ini; coba timeframe lain atau pilih hanya skor tinggi.';
        vc = Colors.redAccent;
      } else {
        verdict = 'Hasilnya mirip tebakan acak (menang ${wr.toStringAsFixed(0)}% vs acak ${rnd.toStringAsFixed(0)}%). Belum terbukti punya keunggulan.';
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Uji maju sinyal')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: vc.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
                  child: Text(verdict, style: TextStyle(color: vc, fontWeight: FontWeight.bold))),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                for (final f in const [['all', 'Semua'], ['real', 'Forex & saham'], ['deriv', 'Deriv (acak)']])
                  ChoiceChip(label: Text(f[1]), selected: filter == f[0], onSelected: (_) => setState(() => filter = f[0])),
              ]),
              if (filter != 'real')
                const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Deriv bersifat acak: hasilnya dipakai sebagai pembanding "tanpa keunggulan" dan tidak ikut belajar mandiri.',
                        style: TextStyle(fontSize: 11, color: Colors.white54))),
              const SizedBox(height: 6),
              Text('Selesai: ${tot.n} • Masih berjalan: $open • Kedaluwarsa: $expired',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
              const SizedBox(height: 6),
              band(tot),
              const Divider(),
              ..._bflySection(bf),
              const Divider(),
              ..._bbSection(bb),
              const Divider(),
              ..._zoneSection(zf, _Band('Setup SMC (semua)')..n = tot.n..w = tot.w..sumR = tot.sumR..sumP = tot.sumP..sumV = tot.sumV),
              const Divider(),
              const Text('Menurut skor (apakah skor tinggi benar lebih sering menang?)',
                  style: TextStyle(fontSize: 12, color: Colors.white70)),
              band(hi),
              band(mid),
              band(lo),
              const Divider(),
              const Text('Laporan bukti: faktor mana yang terbukti?', style: TextStyle(fontWeight: FontWeight.bold)),
              const Text(
                  'Tiap faktor diuji: jumlah menang setup yang memilikinya dibanding harapan jika harga acak (z). '
                  '✅ z ≥ 2 dan ≥30 data = terbukti lebih baik dari kebetulan; ❌ z ≤ -2 = merugikan; ➖ belum beda dari acak; ⏳ data kurang. '
                  'Dengan banyak faktor diuji sekaligus, beberapa ✅ bisa muncul karena kebetulan: anggap petunjuk, bukan bukti.',
                  style: TextStyle(fontSize: 11, color: Colors.white54)),
              ..._evidence(done),
              const Divider(),
              const Text('Belajar mandiri', style: TextStyle(fontWeight: FontWeight.bold)),
              SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sesuaikan skor dari hasil nyata'),
                  subtitle: Text(Learner.total < Learner.minTotal
                      ? 'Belum aktif: butuh ${Learner.minTotal} setup selesai (sekarang ${Learner.total}).'
                      : 'Aktif: faktor yang terbukti untung menaikkan skor, yang terbukti rugi menurunkannya (maks ±15 poin).'),
                  value: learnOn,
                  onChanged: (v) async {
                    await Learner.setOn(v);
                    await load();
                  }),
              for (final e in Learner.labels.entries)
                if ((ls[e.key]?.n1 ?? 0) > 0)
                  ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.value, style: const TextStyle(fontSize: 13)),
                      subtitle: Text(
                          'Ada: ${ls[e.key]!.n1}x, menang ${ls[e.key]!.wr1.toStringAsFixed(0)}%, ${ls[e.key]!.m1.toStringAsFixed(2)}R  •  Tidak: ${ls[e.key]!.n0}x, ${ls[e.key]!.wr0.toStringAsFixed(0)}%, ${ls[e.key]!.m0.toStringAsFixed(2)}R',
                          style: const TextStyle(fontSize: 11)),
                      trailing: Text(
                          ls[e.key]!.adj == 0 ? '-' : '${ls[e.key]!.adj > 0 ? '+' : ''}${ls[e.key]!.adj.toStringAsFixed(1)}',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: ls[e.key]!.adj > 0 ? Colors.greenAccent : (ls[e.key]!.adj < 0 ? Colors.redAccent : Colors.white54)))),
              const Text(
                  'Ini bukan AI rahasia, hanya statistik: aplikasi membandingkan hasil setup yang punya faktor itu dengan yang tidak. '
                  'Penyesuaian hanya berlaku bila kedua kelompok punya ≥20 data, diperhalus dan dibatasi agar tidak ikut-ikutan kebetulan. '
                  'Masa depan tidak dijamin sama dengan masa lalu.',
                  style: TextStyle(fontSize: 11, color: Colors.white54)),
              const Divider(),
              const Text(
                  'Cara kerja: setiap kali status setup menjadi SIAP (saat halaman Analisis atau indikator melayang terbuka, atau '
                  'dipantau di latar belakang), aplikasi mencatat rencana entry/SL/TP1 secara otomatis lalu menandai hasilnya: '
                  'menang (TP1 lebih dulu, + RR) atau kalah (SL lebih dulu, -1R). "Acak" adalah peluang menang bila arah harga ditebak '
                  'sembarang, yaitu 1/(1+RR). Sinyal baru layak dipercaya bila konsisten di atas angka acak setelah 100+ setup. '
                  'Catatan otomatis yang >3 hari tak selesai dibatalkan dan tidak dihitung. Hasil memakai data candle, bukan eksekusi broker.',
                  style: TextStyle(fontSize: 12, color: Colors.white54)),
              const SizedBox(height: 10),
              OutlinedButton(
                  onPressed: all.isEmpty
                      ? null
                      : () async {
                          final l = await Positions.all();
                          await Positions.save(l.where((p) => !p.auto).toList());
                          await load();
                        },
                  child: const Text('Hapus semua catatan uji maju')),
            ]),
    );
  }
}
