import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Riwayat notifikasi yang dikirim aplikasi (maks. 300 terbaru). Semua pemanggilan `show` lewat sini agar tercatat.
class NotifLog {
  static const _k = 'nl_log';
  static const maxN = 300;

  static Future<void> show(FlutterLocalNotificationsPlugin p, int id, String? title, String? body, NotificationDetails? d) async {
    try {
      await add(title ?? '', body ?? '');
    } catch (_) {}
    await p.show(id, title, body, d);
  }

  static Future<void> add(String title, String body) async {
    final sp = await SharedPreferences.getInstance();
    await sp.reload();
    var l = <dynamic>[];
    try {
      l = jsonDecode(sp.getString(_k) ?? '[]') as List;
    } catch (_) {}
    l.insert(0, {'t': DateTime.now().millisecondsSinceEpoch, 'a': title, 'b': body});
    if (l.length > maxN) l = l.sublist(0, maxN);
    await sp.setString(_k, jsonEncode(l));
  }

  static Future<List<Map<String, dynamic>>> all() async {
    final sp = await SharedPreferences.getInstance();
    await sp.reload();
    try {
      return [for (final e in jsonDecode(sp.getString(_k) ?? '[]') as List) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> clear() async => (await SharedPreferences.getInstance()).remove(_k);
}

/// Isi sub tab "Riwayat": daftar notifikasi terbaru di atas, dikelompokkan per hari, dengan filter jenis.
class NotifLogView extends StatefulWidget {
  const NotifLogView({super.key});
  @override
  State<NotifLogView> createState() => _NotifLogViewState();
}

class _NotifLogViewState extends State<NotifLogView> {
  List<Map<String, dynamic>> items = [];
  String filter = 'Semua';
  static const filters = ['Semua', 'SMC', 'Zona', 'Butterfly', 'Bollinger', 'Sinyal', 'Lainnya'];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final l = await NotifLog.all();
    if (mounted) setState(() => items = l);
  }

  String kind(String t) {
    if (t.contains('SETUP BARU') || t.contains('SIAP')) return 'SMC';
    if (t.contains('ZONA')) return 'Zona';
    if (t.contains('BUTTERFLY')) return 'Butterfly';
    if (t.contains('BOLLINGER')) return 'Bollinger';
    if (t.contains('BUY') || t.contains('SELL')) return 'Sinyal';
    return 'Lainnya';
  }

  String two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final list = items.where((e) => filter == 'Semua' || kind(e['a'] as String) == filter).toList();
    final rows = <Widget>[];
    String? day;
    for (final e in list) {
      final t = DateTime.fromMillisecondsSinceEpoch(e['t'] as int);
      final dk = '${two(t.day)}/${two(t.month)}/${t.year}';
      if (dk != day) {
        day = dk;
        rows.add(Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(dk, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white70))));
      }
      rows.add(ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(e['a'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          subtitle: Text(e['b'] as String, style: const TextStyle(fontSize: 12)),
          trailing: Text('${two(t.hour)}:${two(t.minute)}', style: const TextStyle(fontSize: 12, color: Colors.white54))));
    }
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            Expanded(
                child: Wrap(spacing: 6, children: [
              for (final f in filters)
                ChoiceChip(
                    label: Text(f, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: filter == f,
                    onSelected: (_) => setState(() => filter = f)),
            ])),
            IconButton(onPressed: load, icon: const Icon(Icons.refresh), tooltip: 'Muat ulang'),
            IconButton(
                onPressed: items.isEmpty
                    ? null
                    : () async {
                        await NotifLog.clear();
                        await load();
                      },
                icon: const Icon(Icons.delete_sweep_outlined),
                tooltip: 'Hapus riwayat'),
          ])),
      Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Belum ada riwayat notifikasi.', style: TextStyle(color: Colors.white54)))
              : ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: rows)),
    ]);
  }
}
