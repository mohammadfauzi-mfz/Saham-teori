import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'shadowlog.dart';
import 'shadowshare.dart';
import 'data.dart';
import 'deriv.dart';
import 'notifier.dart';
import 'autoscan.dart';
import 'zonealert.dart';
import 'monitor.dart';
import 'news.dart';
import 'near.dart';
import 'signals.dart';
import 'notiflog.dart';
import 'harmonic.dart';
import 'bollinger.dart';

class SignalsPage extends StatefulWidget {
  const SignalsPage({super.key});
  @override
  State<SignalsPage> createState() => _SignalsPageState();
}

class _SignalsPageState extends State<SignalsPage> {
  List<SigRule> rules = [];
  bool bfOn = true, bbOn = true, mssOn = true;
  bool on = false, smc = false, busy = false, nsOn = true, nsNew = true, znOn = false, monOn = false, nwOn = false, indOn = true;
  int znLv = 0;
  double nrLim = 1.0;
  int monIv = 30;
  List<String> monT = [];
  Map<String, int> monPer = {};
  int nsMin = 60;
  final code = TextEditingController();
  String iv = '15m';
  final res = <String, String>{};
  final shDiag = <String, String>{}; // status Shadow Logging per instrumen (diagnostik kecil)
  final liqDiag = <String, String>{}; // status pencatatan sampel likuiditas per instrumen (diagnostik kecil)
  final diag = <String, String>{}; // hasil pemindaian terakhir per instrumen (alasan ada/tidak ada notifikasi)

  Future<void> loadDiag() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final m = jsonDecode(p.getString('scan_diag') ?? '{}') as Map;
      diag
        ..clear()
        ..addAll({for (final e in m.entries) e.key as String: e.value.toString()});
      final lm = jsonDecode(p.getString('liq_diag') ?? '{}') as Map;
      liqDiag
        ..clear()
        ..addAll({for (final e in lm.entries) e.key as String: e.value.toString()});
      final sm2 = jsonDecode(p.getString('shadow_diag') ?? '{}') as Map;
      shDiag
        ..clear()
        ..addAll({for (final e in sm2.entries) e.key as String: e.value.toString()});
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    () async {
      rules = await Signals.rules();
      on = await Signals.on();
      nsOn = await AutoScan.newOn();
      nsNew = await AutoScan.setupOn();
      nsMin = await AutoScan.minScore();
      znOn = await ZoneAlert.on();
      bfOn = await Bfly.on();
      bbOn = await Bband.on();
      mssOn = (await SharedPreferences.getInstance()).getBool('ntf_mss') ?? true;
      monOn = await Monitor.on();
      nwOn = await News.remindOn();
      indOn = await Signals.indOn();
      znLv = await ZoneAlert.minLevel();
      nrLim = await NearGate.lim();
      monIv = await Monitor.interval();
      monT = (await AutoScan.targetMap()).keys.toList()..sort();
      monPer = await Monitor.perKey();
      await loadDiag();
      if (mounted) setState(() {});
    }();
  }

  Future<void> save() async {
    await Signals.setRules(rules);
    await Notifier.reschedule();
  }

  Future<void> toggle(bool v) async {
    setState(() => on = v);
    await Signals.setOn(v);
    if (v) await Notifier.requestPermission();
    await Notifier.reschedule();
  }

  Future<void> add() async {
    final c = code.text.trim().toUpperCase();
    if (c.isEmpty) return;
    if (rules.any((r) => r.key == '$c|$iv')) return;
    setState(() {
      rules.add(SigRule(c, iv, smc));
      code.clear();
    });
    await save();
  }

  Future<void> testAll() async {
    setState(() => busy = true);
    for (final r in rules) {
      try {
        final x = await evalSignal(r.code, r.iv, smc: r.smc);
        res[r.key] = '${x.verdict} (${x.bull}/${x.total} hijau)';
      } catch (e) {
        res[r.key] = 'gagal: ${e.toString().replaceAll('Exception: ', '')}';
      }
      if (mounted) setState(() {});
    }
    try {
      await AutoScan.run(only: {for (final r in rules) r.key}, via: 'manual');
    } catch (_) {}
    await loadDiag();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifikasi Sinyal'), actions: [
        IconButton(
          tooltip: 'Ekspor log bayangan (observasi)',
          icon: const Icon(Icons.ios_share, size: 20),
          onPressed: () async {
            String msg;
            try {
              final (path, n) = await (await ShadowLog.app(tag: 'export')).exportMerged();
              msg = n == 0 ? 'Log bayangan masih kosong' : '$n rekaman → $path';
            } catch (e) {
              msg = 'Ekspor gagal: ${e.runtimeType}';
            }
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 8)));
          },
        ),
        PopupMenuButton<String>(
          tooltip: 'Bagikan / simpan log bayangan',
          icon: const Icon(Icons.share, size: 20),
          onSelected: (v) async {
            final msg = v == 'share' ? await shadowShare() : await shadowSaveToDownload();
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'share', child: Text('Bagikan berkas log bayangan')),
            PopupMenuItem(value: 'save', child: Text('Simpan ke Download (pilih folder)')),
          ],
        ),
      ]),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aktifkan notifikasi sinyal'),
              subtitle: const Text('Dicek di latar belakang tiap ±15 menit. Notifikasi hanya saat sinyal BERUBAH ke BUY atau SELL.'),
              value: on,
              onChanged: toggle),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi SETUP BARU (pra-peringatan)'),
              subtitle: Text(
                  'Memberi tahu saat setup baru terbentuk dengan skor ≥ $nsMin (lengkap dengan entry/SL/TP) agar sempat memasang Buy/Sell Limit di broker. '
                  'Tanpa syarat momentum; harga harus dekat zona.'),
              value: nsNew,
              onChanged: (v) async {
                setState(() => nsNew = v);
                await AutoScan.setSetupOn(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi SIAP (setup SMC siap eksekusi)'),
              subtitle: const Text(
                  'Memberi tahu saat setup SMC SIAP dan lolos konfirmasi searah (TF kecil). Memeriksa watchlist dan daftar di bawah tiap ±15 menit.'),
              value: nsOn,
              onChanged: (v) async {
                setState(() => nsOn = v);
                await AutoScan.setNewOn(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi zona beli/jual tersentuh'),
              subtitle: const Text(
                  'Memberi tahu saat harga menyentuh zona beli (forex juga zona jual) dari kartu "Rekomendasi & zona". '
                  'Sekali per 3 jam per zona. Dengan indikator melayang aktif, cek tiap beberapa detik dan disertai getar. Ini zona teori, bukan sinyal.'),
              value: znOn,
              onChanged: (v) async {
                setState(() => znOn = v);
                await ZoneAlert.setOn(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi pola Butterfly'),
              subtitle: const Text('Saat harga di PRZ Butterfly dan ada candle konfirmasi (RR minimal 1,5). Heuristik belum terbukti.'),
              value: bfOn,
              onChanged: (v) async {
                setState(() => bfOn = v);
                await Bfly.setOn(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi setup Bollinger Band'),
              subtitle: const Text('Pantulan sideways, breakout, dan pullback ke mid BB (RR 1:1). Heuristik belum terbukti.'),
              value: bbOn,
              onChanged: (v) async {
                setState(() => bbOn = v);
                await Bband.setOn(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Syarat CHoCH/MSS di timeframe kecil'),
              subtitle: const Text(
                  'Sinyal indikator, Bollinger, Butterfly, dan zona tersentuh baru dikirim bila ada CHoCH/MSS searah di TF di bawahnya (M15 → M5). '
                  'Matikan agar lebih cepat/banyak notifikasi, dengan risiko lebih sering salah arah. Gerbang candle searah tetap berlaku.'),
              value: mssOn,
              onChanged: (v) async {
                setState(() => mssOn = v);
                await (await SharedPreferences.getInstance()).setBool('ntf_mss', v);
              }),
          if (znOn)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Text('Level minimal zona', style: TextStyle(fontSize: 12)),
                for (final e in const ['Semua', 'Netral', 'Netral+', 'Netral++', 'Kuat'].asMap().entries)
                  ChoiceChip(
                      label: Text(e.value, style: const TextStyle(fontSize: 12)),
                      selected: znLv == e.key,
                      onSelected: (_) async {
                        setState(() => znLv = e.key);
                        await ZoneAlert.setMinLevel(e.key);
                      }),
                const SizedBox(
                    width: double.infinity,
                    child: Text('Dukungan teori: Netral ≥35% • Netral+ ≥43% • Netral++ ≥52% • Kuat ≥60%', style: TextStyle(fontSize: 10.5, color: Colors.white54))),
              ]),
            ),
          if (znOn)
            Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await ZoneAlert.test();
                      if (mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(ok ? 'Notifikasi uji dikirim.' : 'Gagal mengirim. Cek izin notifikasi aplikasi.')));
                      }
                    },
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('Tes notifikasi zona'))),
          const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Jarak notifikasi ke entry/zona', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
          const Text('Berlaku untuk setup baru, SIAP, sinyal indikator, dan zona. Notifikasi baru dikirim bila harga menyentuh atau sudah dekat.',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          Wrap(spacing: 8, children: [
            for (var i = 0; i < NearGate.options.length; i++)
              ChoiceChip(
                  label: Text(NearGate.names[i], style: const TextStyle(fontSize: 12)),
                  selected: nrLim == NearGate.options[i],
                  onSelected: (_) async {
                    setState(() => nrLim = NearGate.options[i]);
                    await NearGate.setLim(NearGate.options[i]);
                  }),
          ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notifikasi sinyal indikator (BUY/SELL berubah)'),
              subtitle: const Text('Hanya kesimpulan teori, bukan setup entry. Matikan bila hanya ingin notifikasi setup dan zona.'),
              value: indOn,
              onChanged: (v) async {
                setState(() => indOn = v);
                await Signals.setIndOn(v);
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Pengingat berita besar (30 menit sebelumnya)'),
              subtitle: const Text('Untuk instrumen di daftar sinyal dan watchlist. Notifikasi zona juga ditahan di sekitar berita besar.'),
              value: nwOn,
              onChanged: (v) async {
                setState(() => nwOn = v);
                await News.setRemind(v);
                if (v) await Notifier.requestPermission();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Pemantau cepat (layanan latar depan)'),
              subtitle: const Text(
                  'Memeriksa setup, sinyal dan zona lebih sering daripada 15 menit, tanpa indikator melayang. '
                  'Menampilkan satu notifikasi tetap dan memakai baterai lebih banyak. Agar tidak dimatikan sistem, '
                  'atur Info aplikasi > Baterai > Tanpa batasan.'),
              value: monOn,
              onChanged: (v) async {
                setState(() => monOn = v);
                if (v) await Notifier.requestPermission();
                await Monitor.setOn(v);
              }),
          if (monOn)
            Row(children: [
              const Text('Jeda pemeriksaan', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 12),
              DropdownButton<int>(
                  value: Monitor.intervals.contains(monIv) ? monIv : 30,
                  items: [
                    for (final s in Monitor.intervals)
                      DropdownMenuItem(value: s, child: Text(s >= 60 ? '${s ~/ 60} menit' : '$s detik'))
                  ],
                  onChanged: (v) async {
                    if (v == null) return;
                    setState(() => monIv = v);
                    await Monitor.setInterval(v);
                  }),
            ]),
          if (monOn && monT.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: const Text('Jeda per instrumen', style: TextStyle(fontSize: 13)),
              subtitle: const Text('Instrumen penting bisa dicek lebih sering, sisanya lebih jarang untuk hemat baterai.', style: TextStyle(fontSize: 11)),
              children: [
                for (final k in monT)
                  Row(children: [
                    Expanded(child: Text(k.replaceAll('|', ' • '), style: const TextStyle(fontSize: 13))),
                    DropdownButton<int>(
                        value: Monitor.intervals.contains(monPer[k]) ? monPer[k] : 0,
                        items: [
                          DropdownMenuItem(value: 0, child: Text('Umum (${monIv >= 60 ? '${monIv ~/ 60} mnt' : '$monIv dtk'})')),
                          for (final s in Monitor.intervals) DropdownMenuItem(value: s, child: Text(s >= 60 ? '${s ~/ 60} menit' : '$s detik'))
                        ],
                        onChanged: (v) async {
                          if (v == null) return;
                          setState(() {
                            if (v == 0) {
                              monPer.remove(k);
                            } else {
                              monPer[k] = v;
                            }
                          });
                          await Monitor.setPerKey(k, v == 0 ? null : v);
                        }),
                  ]),
              ],
            ),
          if (nsOn || nsNew)
            Row(children: [
              const Text('Skor minimal', style: TextStyle(fontSize: 12)),
              Expanded(
                  child: Slider(
                      value: nsMin.toDouble(),
                      min: 30,
                      max: 90,
                      divisions: 12,
                      label: '$nsMin',
                      onChanged: (v) => setState(() => nsMin = v.round()),
                      onChangeEnd: (v) => AutoScan.setMinScore(v.round()))),
              Text('$nsMin', style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
          const Divider(),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        labelText: 'Kode (BBCA, XAUUSD, EURUSD, R_10...)', border: OutlineInputBorder(), isDense: true))),
            const SizedBox(width: 8),
            DropdownButton<String>(
                value: iv,
                items: [for (final t in tfList) DropdownMenuItem(value: t[0], child: Text(t[1]))],
                onChanged: (v) => setState(() => iv = v ?? iv)),
          ]),
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Juga beri tahu saat setup SMC SIAP (di zona + konfirmasi + searah timeframe besar)'),
              value: smc,
              onChanged: (v) => setState(() => smc = v ?? false)),
          Row(children: [
            FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('Tambah')),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: busy || rules.isEmpty ? null : testAll, child: Text(busy ? 'Memeriksa...' : 'Cek sekarang')),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 6, children: [
            for (final p in [...forexPairs.take(4), 'XAUUSD', 'BTCUSD', ...derivSymbols.take(2).map((e) => e[0])])
              ActionChip(visualDensity: VisualDensity.compact, label: Text(p, style: const TextStyle(fontSize: 12)), onPressed: () => code.text = p),
          ]),
          const Divider(height: 24),
          if (rules.isEmpty) const Text('Belum ada aturan. Tambahkan kode dan timeframe di atas.', style: TextStyle(color: Colors.white54)),
          for (final r in rules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${r.code} • ${tfLabel(r.iv)}${r.smc ? ' • +SMC' : ''}'),
              subtitle: (res[r.key] == null && diag[r.key] == null)
                  ? null
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text([if (res[r.key] != null) res[r.key]!, if (diag[r.key] != null) 'Pindai ${diag[r.key]}'].join('\n'),
                          style: const TextStyle(fontSize: 12)),
                      if (liqDiag[r.key] != null)
                        Text(liqDiag[r.key]!, style: TextStyle(fontSize: 10, color: liqDiag[r.key]!.contains('✗') ? Colors.orangeAccent : Colors.white38)),
                      if (shDiag[r.key] != null)
                        Text(shDiag[r.key]!, style: TextStyle(fontSize: 10, color: shDiag[r.key]!.contains('✗') ? Colors.orangeAccent : Colors.white38)),
                    ]),
              trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    setState(() => rules.remove(r));
                    await save();
                  }),
            ),
          const SizedBox(height: 8),
          const Text(
              'BUY = ≥60% teori hijau, SELL = ≥60% teori bearish aktif (teori netral tidak dihitung bearish). Pengecekan latar belakang Android minimal ±15 menit sehingga tidak realtime; '
              'timeframe 1–5 menit bisa terlewat. Aplikasi perlu diizinkan berjalan di latar belakang (nonaktifkan penghemat baterai untuk aplikasi ini). '
              'Bukan rekomendasi investasi.',
              style: TextStyle(fontSize: 11, color: Colors.white38)),
        ]),
      ),
    );
  }
}
