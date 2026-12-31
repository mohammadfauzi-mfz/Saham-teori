// Hybrid MTF: strip informasi + dialog rincian/parameter. Hanya tampilan; membaca HmtfResult dari engine.
import 'package:flutter/material.dart';
import 'hmtf_types.dart';

const hmtfOrange = Color(0xFFFF9800); // OB
const hmtfPurple = Color(0xFFA855F7); // FVG
const hmtfCyan = Color(0xFF22D3EE); // sweep
const hmtfGreen = Color(0xFF22C55E);
const hmtfRed = Color(0xFFEF4444);

Color hmtfStateColor(HmtfState s) {
  switch (s) {
    case HmtfState.entryConfirmed:
      return hmtfGreen;
    case HmtfState.invalidated:
      return hmtfRed;
    case HmtfState.waitingRetest:
    case HmtfState.waitingChoch:
      return hmtfOrange;
    case HmtfState.waitingSetup:
    case HmtfState.waitingData:
    case HmtfState.expired:
      return Colors.white54;
  }
}

String hmtfFmt(double v) => v >= 1000 ? v.toStringAsFixed(2) : v.toStringAsFixed(v >= 10 ? 2 : 4);

String hmtfTime(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class HmtfStrip extends StatelessWidget {
  final HmtfPreset preset;
  final HmtfParams params;
  final HmtfResult? result; // null = data belum dimuat untuk simbol/preset ini
  final Set<String> failed;
  final Map<String, String> errors; // pesan galat per TF (ditampilkan agar penyebab data gagal terlihat)
  final bool stale;
  final String? retryInfo; // status percobaan ulang otomatis (mis. batas laju penyedia data)
  final bool exhausted; // percobaan otomatis habis: tampilkan "Coba lagi"
  final VoidCallback onDetail, onParams;
  final VoidCallback? onRetry;
  const HmtfStrip({super.key, required this.preset, required this.params, required this.result, required this.failed, this.errors = const {}, this.retryInfo, this.exhausted = false, this.onRetry, required this.stale, required this.onDetail, required this.onParams});

  Widget _tok(String t, bool? ok) => Text.rich(TextSpan(children: [
        TextSpan(text: ok == true ? '✓ ' : (ok == false ? '✗ ' : '… '), style: TextStyle(color: ok == true ? hmtfGreen : (ok == false ? hmtfRed : Colors.white38), fontWeight: FontWeight.w700)),
        TextSpan(text: t),
      ]), style: const TextStyle(fontSize: 11, color: Colors.white70));

  @override
  Widget build(BuildContext context) {
    final r = result;
    final s = r?.active;
    final st = r?.state ?? HmtfState.waitingData;
    final reason = r?.reason ??
        (failed.isEmpty ? 'Memuat data ${preset.tfs.map(tfLabelH).join(' / ')}…' : 'Data ${failed.map(tfLabelH).join(', ')} gagal dimuat.');
    final lv = s;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(8), border: Border.all(color: hmtfStateColor(st).withOpacity(0.6))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Hybrid MTF (observasi) • '),
                TextSpan(text: 'Preset ${preset.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
          const SizedBox(height: 2),
          Text.rich(
              TextSpan(children: [
                TextSpan(text: 'Bias aktif ${tfLabelH(preset.biasTf)} (struktur SMC): '),
                TextSpan(
                    text: r == null ? '…' : (!r.biasKnown ? r.biasName : (r.bias == 1 ? '▲ Bullish' : (r.bias == -1 ? '▼ Bearish' : 'Netral (dihitung dari data lengkap)'))),
                    style: TextStyle(fontWeight: FontWeight.w700, color: r == null || !r.biasKnown ? hmtfOrange : (r.bias == 0 ? Colors.white70 : (r.bias == 1 ? hmtfGreen : hmtfRed)))),
                if (r != null && r.biasKnown && r.biasEvent != null) TextSpan(text: ' — sejak ${r.biasEvent!.label} ${hmtfTime(r.biasEvent!.t)}'),
              ]),
              style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
          if (r != null && r.biasHist.length > 1)
            Text('Riwayat struktur ${tfLabelH(preset.biasTf)}: ${r.biasHist.map((e) => '${e.bull ? '▲' : '▼'} ${e.label.split(' ').first} ${hmtfTime(e.t)}').join(' → ')} (peristiwa lama, bukan bias aktif)',
                style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
          if (r != null)
            const Text('Breakout garis tren pada strip "Bias HTF" adalah peristiwa terpisah; tidak mengubah bias aktif Hybrid.', style: TextStyle(fontSize: 10, color: Colors.white38)),
          const SizedBox(height: 3),
          Text.rich(TextSpan(children: [
            TextSpan(text: hmtfStateName(st), style: TextStyle(fontWeight: FontWeight.w800, color: hmtfStateColor(st))),
            if (s?.invalidatedAfterEntry == true) const TextSpan(text: ' → SETUP INVALIDATED', style: TextStyle(fontWeight: FontWeight.w800, color: hmtfRed)),
            TextSpan(text: ' — $reason'),
          ]), style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
          const SizedBox(height: 3),
          Wrap(spacing: 10, runSpacing: 1, children: [
            _tok('Sweep ${tfLabelH(preset.setupTf)}', s == null ? null : true),
            _tok('BOS', s == null ? null : true),
            _tok('FVG', s == null ? null : true),
            _tok('OB', s == null ? null : true),
            _tok('Retest', s == null ? null : (s.retest != null ? true : (s.state == HmtfState.invalidated ? false : null))),
            _tok('CHoCH ${tfLabelH(preset.entryTf)}', s == null ? null : (s.choch != null ? true : (s.terminal ? false : null))),
            if (s?.strongMss == true) const Text('MSS ✓ (penanda kuat)', style: TextStyle(fontSize: 11, color: hmtfGreen)),
          ]),
          if (lv != null && lv.preview != null && lv.state != HmtfState.entryConfirmed) ...[
            const SizedBox(height: 3),
            Text(hmtfPreviewText(lv, preset), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: hmtfOrange)),
          ],
          if (lv != null && lv.state == HmtfState.entryConfirmed) ...[
            const SizedBox(height: 3),
            Text(
                '${lv.invalidatedAfterEntry ? 'Riwayat entry' : 'Entry'} ${hmtfFmt(lv.entry!.price)}${lv.confirmedT == null ? '' : ' (konfirmasi ${hmtfTime(lv.confirmedT!)})'}${lv.sl == null ? '' : ' • SL ${hmtfFmt(lv.sl!.price)}'}${lv.tp1 == null ? '' : ' • TP1 ${hmtfFmt(lv.tp1!.price)}'}${lv.tp2 == null ? '' : ' • TP2 ${hmtfFmt(lv.tp2!.price)}'}${lv.rr == null ? '' : ' • RR 1:${lv.rr!.toStringAsFixed(1)}'}'
                '${lv.levelNote.isEmpty ? '' : '\n${lv.levelNote}'}',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: lv.invalidatedAfterEntry ? Colors.white60 : Colors.white)),
            if (lv.invalidatedAfterEntry)
              Text('SETUP INVALIDATED ${hmtfTime(lv.invalidT!)}: ${lv.invalidReason!.replaceAll(RegExp(r'\.$'), '')}. Konfirmasi dan level di atas adalah catatan historis.', style: const TextStyle(fontSize: 11, color: hmtfRed)),
          ],
          if (retryInfo != null) Text(retryInfo!, style: const TextStyle(fontSize: 10.5, color: hmtfOrange)),
          if (errors.isNotEmpty)
            Text(errors.entries.map((e) => '${tfLabelH(e.key)}: ${e.value}').join(' • '), style: const TextStyle(fontSize: 10, color: hmtfOrange)),
          if (stale) const Text('Data tertahan (pembaruan terakhir gagal): analisis ditunda (MENUNGGU DATA) sampai semua TF valid.', style: TextStyle(fontSize: 10.5, color: hmtfOrange)),
          if (r != null && r.dataStale && r.history.isNotEmpty) ...[
            const Text('Catatan historis (dari data valid terakhir; BUKAN status saat ini):', style: TextStyle(fontSize: 10.5, color: Colors.white54)),
            for (final h in r.history.reversed.take(3))
              Text(
                  'Entry ${hmtfFmt(h.entry!.price)}${h.confirmedT == null ? '' : ' (konfirmasi ${hmtfTime(h.confirmedT!)})'}${h.sl == null ? '' : ' • SL ${hmtfFmt(h.sl!.price)}'}${h.tp1 == null ? '' : ' • TP1 ${hmtfFmt(h.tp1!.price)}'}${h.tp2 == null ? '' : ' • TP2 ${hmtfFmt(h.tp2!.price)}'}${h.invalidatedAfterEntry ? ' • SETUP INVALIDATED' : ''} • id ${h.id}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
          ],
          const SizedBox(height: 3),
          Text(params.text, style: const TextStyle(fontSize: 10, color: Colors.white38)),
          const Text('Bukan sinyal BUY/SELL dan tidak memengaruhi analisis, Entry/SL/TP, AutoScan, skor, atau notifikasi existing. Tidak ada order dikirim.',
              style: TextStyle(fontSize: 10, color: Colors.white38)),
          const SizedBox(height: 2),
          Row(children: [
            TextButton(onPressed: onDetail, style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)), child: const Text('Rincian', style: TextStyle(fontSize: 12))),
            if (exhausted && onRetry != null) TextButton(onPressed: onRetry, style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)), child: const Text('Coba lagi', style: TextStyle(fontSize: 12))),
            TextButton(onPressed: onParams, style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)), child: const Text('Parameter', style: TextStyle(fontSize: 12))),
          ]),
        ]),
      ),
    );
  }
}

void showHmtfDetail(BuildContext context, HmtfPreset preset, HmtfParams params, HmtfResult? r) {
  final s = r?.active;
  String ev(HmtfEvent e) => '${e.label} • ${hmtfTime(e.t)}${e.lo != null ? ' • ${hmtfFmt(e.lo!)}–${hmtfFmt(e.hi!)}' : (e.price != null ? ' • ${hmtfFmt(e.price!)}' : '')}\n   id ${e.id}${e.parentId == null ? '' : '  ← ${e.parentId}'}';
  final b = StringBuffer();
  b.writeln('Preset ${preset.name}: bias ${tfLabelH(preset.biasTf)}, setup ${tfLabelH(preset.setupTf)}, entry ${tfLabelH(preset.entryTf)}.');
  b.writeln('Status: ${r == null ? 'menunggu data' : (s?.statusText ?? hmtfStateName(r.state))}\n${r?.reason ?? ''}');
  if (r != null) b.writeln('Bias aktif ${tfLabelH(preset.biasTf)} (struktur SMC): ${r.biasKnown && r.bias == 0 ? 'Netral (dihitung dari data lengkap)' : r.biasName}. Riwayat struktur: ${r.biasHist.map((e) => '${e.label} ${e.bull ? 'bullish' : 'bearish'} ${hmtfTime(e.t)}').join(' → ')}.\n');
  if (s != null) {
    b.writeln('Rantai setup (${s.bull ? 'BUY' : 'SELL'}-side, observasi):');
    b.writeln('• ${ev(s.bias)}');
    for (final e in s.chain) {
      b.writeln('• ${ev(e)}');
    }
    if (s.preview != null && s.entry == null) {
      b.writeln('\n${hmtfPreviewText(s, preset)}');
      for (final l in [s.preview!.entry, s.preview!.sl, s.preview!.tp1, s.preview!.tp2]) {
        if (l != null) b.writeln('• ${l.name}* ${hmtfFmt(l.price)} — ${l.basis}');
      }
      if (s.preview!.rr != null) b.writeln('• RR ke TP1*: 1:${s.preview!.rr!.toStringAsFixed(2)}');
      if (s.preview!.note.isNotEmpty) b.writeln(s.preview!.note);
    }
    if (s.entry != null) {
      b.writeln('\nLevel ${s.invalidatedAfterEntry ? 'historis saat konfirmasi' : '(referensi, bukan order)'}${s.confirmedT == null ? '' : ' — dikonfirmasi ${hmtfTime(s.confirmedT!)}'}:');
      for (final l in [s.entry, s.sl, s.tp1, s.tp2]) {
        if (l != null) b.writeln('• ${l.name} ${hmtfFmt(l.price)} — ${l.basis}');
      }
      if (s.rr != null) b.writeln('• RR ke TP1: 1:${s.rr!.toStringAsFixed(2)}');
      if (s.levelNote.isNotEmpty) b.writeln(s.levelNote);
      if (s.invalidatedAfterEntry) b.writeln('• SETUP INVALIDATED ${hmtfTime(s.invalidT!)}: ${s.invalidReason}');
    }
    final others = r!.setups.where((x) => x.id != s.id).length;
    if (others > 0) b.writeln('\nSetup lain terdeteksi: $others (ID berbeda, tidak digabung).');
  }
  b.writeln('\nParameter awal (konfigurasi teknis, bukan aturan mutlak dari video):\n${params.text}');
  showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
            title: const Text('Hybrid MTF — rincian', style: TextStyle(fontSize: 16)),
            content: SingleChildScrollView(child: Text(b.toString(), style: const TextStyle(fontSize: 12))),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
          ));
}

void showHmtfParams(BuildContext context, HmtfParams cur, void Function(HmtfParams) onSave) {
  var p = cur;
  showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
          builder: (c, set) => AlertDialog(
                title: const Text('Hybrid MTF — parameter', style: TextStyle(fontSize: 16)),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Nilai awal = konfigurasi teknis, bukan aturan mutlak. Mengubahnya tidak memengaruhi mesin SMC maupun fitur lain.', style: TextStyle(fontSize: 11, color: Colors.white60)),
                  Text('Jendela sweep: ${p.sweepWin} candle TF setup', style: const TextStyle(fontSize: 12)),
                  Slider(value: p.sweepWin.toDouble(), min: 3, max: 60, divisions: 57, onChanged: (v) => set(() => p = p.copy(sweepWin: v.round()))),
                  Text('Buffer SL: ${p.slBufAtr.toStringAsFixed(2)} × ATR TF entry', style: const TextStyle(fontSize: 12)),
                  Slider(value: p.slBufAtr, min: 0.1, max: 2.0, divisions: 19, onChanged: (v) => set(() => p = p.copy(slBufAtr: double.parse(v.toStringAsFixed(2))))),
                  Text('Kedaluwarsa setelah retest: ${p.expire} candle TF entry', style: const TextStyle(fontSize: 12)),
                  Slider(value: p.expire.toDouble().clamp(6, 96), min: 6, max: 96, divisions: 90, onChanged: (v) => set(() => p = p.copy(expireCandles: v.round()))),
                  Text('TP minimal RR: ${p.minRr.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12)),
                  Slider(value: p.minRr, min: 0.5, max: 3.0, divisions: 25, onChanged: (v) => set(() => p = p.copy(minRr: double.parse(v.toStringAsFixed(1))))),
                ])),
                actions: [
                  TextButton(onPressed: () => set(() => p = const HmtfParams()), child: const Text('Awal')),
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
                  TextButton(
                      onPressed: () {
                        onSave(p);
                        Navigator.pop(c);
                      },
                      child: const Text('Simpan')),
                ],
              )));
}

/// Teks PRATINJAU rencana (belum terkonfirmasi). Entry/SL/TP resmi baru ada setelah ENTRY CONFIRMED.
String hmtfPreviewText(HmtfSetup s, HmtfPreset preset) {
  final v = s.preview!;
  final dead = s.terminal;
  final b = StringBuffer(dead ? 'RENCANA DIBATALKAN (${s.state == HmtfState.invalidated ? 'INVALID' : 'EXPIRED'}, BUKAN entry; hanya referensi)' : 'PRATINJAU rencana (belum terkonfirmasi, BUKAN entry)');
  b.write(': area entry OB ${hmtfFmt(v.zoneLo)}–${hmtfFmt(v.zoneHi)}');
  if (v.entry != null) b.write(' • ref ${hmtfFmt(v.entry!.price)}');
  if (v.sl != null) b.write(' • SL* ${hmtfFmt(v.sl!.price)}');
  if (v.tp1 != null) b.write(' • TP1* ${hmtfFmt(v.tp1!.price)}');
  if (v.tp2 != null) b.write(' • TP2* ${hmtfFmt(v.tp2!.price)}');
  if (v.rr != null) b.write(' • RR 1:${v.rr!.toStringAsFixed(2)}');
  if (v.note.isNotEmpty) b.write('\n${v.note}');
  b.write(dead ? '\n* level terakhir sebelum setup batal; tidak berlaku, jangan dipakai untuk entry.' : '\n* dihitung ulang tiap analisis; berlaku bila retest + CHoCH ${tfLabelH(preset.entryTf)} terkonfirmasi.');
  return b.toString();
}
