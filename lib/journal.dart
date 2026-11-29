import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class JEntry {
  final int id, ts;
  final String code, note;
  final bool buy;
  final double entry, sl, tp, lot, riskUsd, r;
  JEntry(this.id, this.ts, this.code, this.buy, this.entry, this.sl, this.tp, this.lot, this.riskUsd, this.r, this.note);
  Map<String, dynamic> toJson() => {
        'id': id, 'ts': ts, 'code': code, 'buy': buy, 'entry': entry, 'sl': sl, 'tp': tp,
        'lot': lot, 'risk': riskUsd, 'r': r, 'note': note,
      };
  factory JEntry.fromJson(Map<String, dynamic> j) {
    double g(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return JEntry((j['id'] as num).toInt(), (j['ts'] as num).toInt(), j['code'] as String, (j['buy'] as bool?) ?? true,
        g('entry'), g('sl'), g('tp'), g('lot'), g('risk'), g('r'), (j['note'] as String?) ?? '');
  }
}

class Journal {
  static Future<List<JEntry>> all() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final s = p.getString('journal');
    if (s == null) return [];
    return (jsonDecode(s) as List).map((e) => JEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> save(List<JEntry> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('journal', jsonEncode(l.map((e) => e.toJson()).toList()));
  }

  static bool _today(JEntry e) {
    final t = DateTime.fromMillisecondsSinceEpoch(e.ts), n = DateTime.now();
    return t.year == n.year && t.month == n.month && t.day == n.day;
  }

  /// Batas rugi harian (panduan: berhenti setelah rugi ±1% ekuitas = -2R pada risiko 0,5%, atau 2 loss berturut-turut).
  static Future<String?> dailyLimit() async {
    final td = (await all()).where(_today).toList()..sort((a, b) => a.ts.compareTo(b.ts));
    final sum = td.fold<double>(0, (a, e) => a + e.r);
    if (sum <= -2) return 'Rugi hari ini ${sum.toStringAsFixed(1)}R (batas -2R). Berhenti trading hari ini.';
    if (td.length >= 2 && td[td.length - 1].r < 0 && td[td.length - 2].r < 0) {
      return '2 loss berturut-turut hari ini. Berhenti trading hari ini.';
    }
    return null;
  }
}

class JournalPage extends StatefulWidget {
  const JournalPage({super.key});
  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  List<JEntry> l = [];
  String? limit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    l = (await Journal.all())..sort((a, b) => b.ts.compareTo(a.ts));
    limit = await Journal.dailyLimit();
    if (mounted) setState(() {});
  }

  Future<void> _add() async {
    final code = TextEditingController(text: 'XAUUSD');
    final r = TextEditingController();
    final en = TextEditingController(), sl = TextEditingController(), tp = TextEditingController();
    final lot = TextEditingController(), risk = TextEditingController(), note = TextEditingController();
    var buy = true;
    double n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;
    Widget f(String t, TextEditingController c, {bool num = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
            controller: c,
            keyboardType: num ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
            decoration: InputDecoration(labelText: t, isDense: true, border: const OutlineInputBorder())));
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
                  title: const Text('Catat transaksi'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    f('Kode', code, num: false),
                    Row(children: [
                      ChoiceChip(label: const Text('BUY'), selected: buy, onSelected: (_) => set(() => buy = true)),
                      const SizedBox(width: 8),
                      ChoiceChip(label: const Text('SELL'), selected: !buy, onSelected: (_) => set(() => buy = false)),
                    ]),
                    const SizedBox(height: 8),
                    f('Hasil dalam R (mis. 1.5 atau -1)', r),
                    f('Entry (opsional)', en),
                    f('SL (opsional)', sl),
                    f('TP (opsional)', tp),
                    f('Lot (opsional)', lot),
                    f('Risiko uang \$ (opsional)', risk),
                    f('Catatan disiplin (opsional)', note, num: false),
                  ])),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
                  ],
                )));
    if (ok != true || r.text.trim().isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final all = await Journal.all();
    all.add(JEntry(now, now, code.text.trim().toUpperCase(), buy, n(en), n(sl), n(tp), n(lot), n(risk), n(r), note.text.trim()));
    await Journal.save(all);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = l.length;
    final wins = l.where((e) => e.r > 0).toList(), loss = l.where((e) => e.r <= 0).toList();
    final total = l.fold<double>(0, (a, e) => a + e.r);
    final avgW = wins.isEmpty ? 0.0 : wins.fold<double>(0, (a, e) => a + e.r) / wins.length;
    final avgL = loss.isEmpty ? 0.0 : loss.fold<double>(0, (a, e) => a + e.r) / loss.length;
    var eq = 0.0, peak = 0.0, dd = 0.0;
    for (final e in l.reversed) {
      eq += e.r;
      if (eq > peak) peak = eq;
      if (peak - eq > dd) dd = peak - eq;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Jurnal Transaksi'), actions: [
        IconButton(
            tooltip: 'Salin CSV',
            onPressed: l.isEmpty
                ? null
                : () {
                    final b = StringBuffer('waktu,kode,arah,entry,sl,tp,lot,risiko,R,catatan\n');
                    for (final e in l.reversed) {
                      b.writeln('${DateTime.fromMillisecondsSinceEpoch(e.ts)},${e.code},${e.buy ? 'BUY' : 'SELL'},${e.entry},${e.sl},${e.tp},${e.lot},${e.riskUsd},${e.r},"${e.note.replaceAll('"', "'")}"');
                    }
                    Clipboard.setData(ClipboardData(text: b.toString()));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV disalin')));
                  },
            icon: const Icon(Icons.copy)),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Catat')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
          if (limit != null)
            Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                child: Text('⛔ $limit', style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold))),
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Statistik (dalam R)', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    if (n == 0) const Text('Belum ada transaksi.'),
                    if (n > 0) ...[
                      Text('Transaksi: $n • Menang ${(wins.length / n * 100).toStringAsFixed(0)}%'),
                      Text('Rata-rata menang ${avgW.toStringAsFixed(2)}R • rata-rata rugi ${avgL.toStringAsFixed(2)}R'),
                      Text('Expectancy: ${(total / n).toStringAsFixed(2)}R per transaksi • Total ${total.toStringAsFixed(1)}R'),
                      Text('Drawdown maksimum: ${dd.toStringAsFixed(1)}R'),
                      if (n < 30) Text('Baru $n transaksi: butuh ≥30 agar angka cukup berarti.', style: TextStyle(fontSize: 12, color: Colors.amber)),
                    ],
                  ]))),
          for (final e in l)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${e.code} ${e.buy ? 'BUY' : 'SELL'}  ${e.r >= 0 ? '+' : ''}${e.r.toStringAsFixed(2)}R',
                  style: TextStyle(color: e.r > 0 ? Colors.greenAccent : Colors.redAccent, fontWeight: FontWeight.bold)),
              subtitle: Text(
                  '${DateTime.fromMillisecondsSinceEpoch(e.ts).toString().substring(0, 16)}'
                  '${e.lot > 0 ? '  •  ${e.lot} lot' : ''}${e.riskUsd > 0 ? '  •  risiko \$${e.riskUsd}' : ''}'
                  '${e.note.isEmpty ? '' : '\n${e.note}'}'),
              isThreeLine: e.note.isNotEmpty,
              trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final all = await Journal.all();
                    all.removeWhere((x) => x.id == e.id);
                    await Journal.save(all);
                    await _load();
                  }),
            ),
          const Text(
              'Batas harian: berhenti trading bila rugi hari ini ≤ -2R (≈1% modal pada risiko 0,5%) atau 2 loss berturut-turut. '
              'Jangan martingale atau menggeser SL menjauh.',
              style: TextStyle(fontSize: 11, color: Colors.white38)),
        ]),
      ),
    );
  }
}
