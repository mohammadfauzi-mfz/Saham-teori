// Hybrid AI – Tahap 4: tampilan Local Intelligence. HANYA menampilkan AiSnapshot/AiLocalResult yang sudah ada.
// Tombol "ANALISIS LOKAL" = satu-satunya pemicu (tanpa timer, tanpa tick, tanpa jaringan, tanpa notifikasi).
// Tidak menghitung analisis teknikal; snapshot dibuat oleh pemanggil dari objek yang sudah dihitung halaman.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'ai_local.dart';
import 'ai_models.dart';

String _utc(DateTime t) {
  final u = t.toUtc();
  String p(int n) => n.toString().padLeft(2, '0');
  return '${u.year}-${p(u.month)}-${p(u.day)} ${p(u.hour)}:${p(u.minute)}:${p(u.second)} UTC';
}

Color _readyColor(AiReadiness r) {
  switch (r) {
    case AiReadiness.confirmationPresent:
      return const Color(0xFF80CBC4);
    case AiReadiness.potentialSetup:
    case AiReadiness.areaOfInterest:
      return Colors.amber;
    case AiReadiness.waitForConfirmation:
      return const Color(0xFFFFB74D);
    case AiReadiness.noSetupContext:
      return Colors.white60;
    case AiReadiness.incomplete:
    case AiReadiness.unavailable:
      return const Color(0xFFB0BEC5);
  }
}

/// Pembungkus: tombol + hasil. [identity] = identitas data aktif (kode|TF|candle close terakhir); null = data belum siap/tidak sesuai.
/// Bila identity berubah, hasil lama DIBERSIHKAN (tidak pernah ditampilkan sebagai hasil terbaru).
class AiLocalSection extends StatefulWidget {
  final String? identity;
  final AiSnapshot Function() buildSnapshot;
  final AiLocalResult Function(AiSnapshot) evaluate;
  const AiLocalSection({super.key, required this.identity, required this.buildSnapshot, this.evaluate = evaluateAiLocal});
  @override
  State<AiLocalSection> createState() => _AiLocalSectionState();
}

class _AiLocalSectionState extends State<AiLocalSection> {
  AiLocalResult? _res;
  AiSnapshot? _snap;
  String? _resId;
  bool _busy = false, _cleared = false;
  String? _error;

  @override
  void didUpdateWidget(covariant AiLocalSection old) {
    super.didUpdateWidget(old);
    if (_res != null && widget.identity != _resId) {
      _res = null;
      _snap = null;
      _resId = null;
      _cleared = true;
    }
  }

  void _run() {
    final id = widget.identity;
    if (_busy || id == null) return; // cegah tekan berulang bersamaan
    setState(() {
      _busy = true;
      _error = null;
    });
    // jeda singkat: memberi umpan balik 'sedang menganalisis' dan menahan tekan beruntun
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      AiLocalResult? r;
      AiSnapshot? sn;
      String? err;
      try {
        sn = widget.buildSnapshot();
        r = widget.evaluate(sn);
      } catch (e) {
        err = 'Kesalahan internal: analisis tidak dapat ditampilkan ($e)';
      }
      setState(() {
        _busy = false;
        if (widget.identity != id) {
          _res = null; // data berubah selagi berjalan: hasil dibuang
          _snap = null;
          _resId = null;
          return;
        }
        _res = r;
        _snap = sn;
        _resId = r == null ? null : id;
        _error = err;
        _cleared = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _res, s = _snap;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: const Color(0x990B1220), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Local Intelligence', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
          FilledButton.tonal(
            onPressed: widget.identity == null || _busy ? null : _run,
            child: Text(_busy ? 'MENGANALISIS…' : 'ANALISIS LOKAL'),
          ),
        ]),
        const SizedBox(height: 4),
        const Text('Penjelasan kondisi dari data analisis yang sudah ada. Berjalan di perangkat, tanpa internet. Bukan sinyal dan bukan prediksi; keputusan tetap dari mesin existing.',
            style: TextStyle(fontSize: 10.5, color: Colors.white54, height: 1.3)),
        if (widget.identity == null)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Data belum siap atau tidak sesuai instrumen/timeframe aktif. Tunggu pemuatan selesai.', style: TextStyle(fontSize: 11.5, color: Colors.amber))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ANALYSIS UNAVAILABLE — $_error', style: const TextStyle(fontSize: 11.5, color: Colors.amber))),
        if (_cleared && r == null && _error == null)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Hasil sebelumnya dibersihkan karena instrumen/timeframe/candle berubah. Tekan ANALISIS LOKAL untuk analisis baru.', style: TextStyle(fontSize: 11.5, color: Colors.white54))),
        if (r != null && s != null) AiLocalPanel(result: r, snapshot: s),
      ]),
    );
  }
}

/// Tampilan murni hasil evaluasi (tanpa state, tanpa logika analisis).
class AiLocalPanel extends StatelessWidget {
  final AiLocalResult result;
  final AiSnapshot snapshot;
  const AiLocalPanel({super.key, required this.result, required this.snapshot});

  static const _h = TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70);
  static const _t = TextStyle(fontSize: 12, height: 1.35);
  static const _w = TextStyle(fontSize: 11.5, height: 1.35, color: Colors.amber);

  List<String> _rs(String prefix) => [for (final x in result.reasons) if (x.startsWith(prefix)) x];

  Widget _sec(String title, String status, List<Widget> body) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$title: $status', style: _h),
          ...body,
        ]),
      );

  List<Widget> _lines(List<String> l) => [for (final x in l) Text(x, style: _t)];

  @override
  Widget build(BuildContext context) {
    final r = result, s = snapshot;
    final gated = r.overall == AiOverall.unavailable || r.overall == AiOverall.stale;
    final price = s.price ?? s.lastCandle?.c;
    final exitWarn = r.zone == AiZoneStatus.zoneExitAfterTouch;
    final warnings = [for (final w in r.warnings) if (!w.startsWith('ZONE EXIT AFTER TOUCH')) w];
    final mom = _rs('MOMENTUM');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // 7. Setup readiness (status utama)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: _readyColor(r.readiness).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8), border: Border.all(color: _readyColor(r.readiness).withValues(alpha: 0.7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.readiness.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _readyColor(r.readiness))),
            Text('Status analisis: ${r.overall.label}', style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
            if (r.readiness == AiReadiness.confirmationPresent)
              const Text('Konteks konfirmasi ada. Ini BUKAN jaminan entry yang menguntungkan.', style: TextStyle(fontSize: 11, color: Colors.white60)),
          ]),
        ),
        // 1. Market overview
        _sec('Ringkasan', '${r.instrument} ${s.timeframe}', [
          Text('Harga: ${price ?? '-'} (saat analisis)', style: _t),
          Text('Candle close terakhir: ${_utc(r.candleTimestamp)}', style: _t),
          Text('Waktu analisis: ${_utc(r.generatedAt)}', style: _t),
          Text('Validitas data: ${r.validity.name.toUpperCase()}', style: _t),
          Text('Snapshot ID: ${r.snapshotId}', style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
          const Text('Hasil berlaku untuk data di atas; tekan ANALISIS LOKAL lagi untuk memperbarui.', style: TextStyle(fontSize: 10.5, color: Colors.white38)),
        ]),
        if (gated) ...[
          _sec('Kesimpulan market', r.overall == AiOverall.stale ? 'TIDAK ADA (data stale)' : 'ANALYSIS UNAVAILABLE', _lines(r.reasons)),
        ] else ...[
          _sec('Market Trend', r.trend.label, _lines(_rs('TREND'))),
          _sec('SMC Structure', r.structure.label, _lines([..._rs('STRUCTURE'), ..._rs('SWEEP')])),
          _sec('Zone Context', r.zone.label, [
            ..._lines(_rs('ZONE')),
            if (exitWarn)
              const Text('⚠ ZONE EXIT AFTER TOUCH hanya berdasarkan geometri OHLC candle terakhir. BUKAN bukti rejection atau displacement LTF yang terkonfirmasi.', style: _w),
          ]),
          _sec('Momentum', r.momentum.label, [
            for (final m in mom) ...[
              for (final seg in (m.contains('→') ? m.substring(m.indexOf('→') + 2) : m).split('; ')) Text('• $seg', style: _t),
            ],
          ]),
          _sec('Multi-Timeframe', r.mtf.label, [
            ..._lines(_rs('MTF')),
            Text(r.ltf.label, style: _t),
          ]),
          // 8. Referensi existing (terpisah)
          _sec('Referensi existing', '(bukan hasil Local Intelligence)', [
            Text('Decision: ${r.existingDecision ?? 'tidak tersedia'}', style: _t),
            Text('SetupEval.score: ${r.existingScore ?? 'tidak tersedia'}', style: _t),
            if (r.existingSetup != null)
              Text('Setup existing (${r.existingSetup!.source}): entry ${r.existingSetup!.entry}, SL ${r.existingSetup!.sl}, TP1 ${r.existingSetup!.tp1}, TP2 ${r.existingSetup!.tp2}, RR ${r.existingSetup!.rr}', style: _t),
          ]),
        ],
        // 9. Alasan, peringatan, missing
        if (!gated) _sec('Kesiapan', r.readiness.label, _lines(_rs('READINESS'))),
        if (warnings.isNotEmpty) _sec('Peringatan', '${warnings.length}', [for (final w in warnings) Text('⚠ $w', style: _w)]),
        if (r.missing.isNotEmpty) _sec('Data tidak tersedia', '${r.missing.length}', [for (final m in r.missing) Text('• $m', style: _t)]),
      ]),
    );
  }
}
