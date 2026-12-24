// Tab "SMC Observer": tampilan observasi numerik + log historis + statistik. Hanya tampilan; tidak mengirim order dan tidak menulis state trading.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import 'obs_calc.dart';
import 'obs_controller.dart';
import 'obs_fresh.dart';
import 'obs_hier.dart';
import 'obs_log.dart';
import 'obs_snapshot.dart';
import 'obs_summary.dart';
import 'obs_types.dart';

const _muted = Colors.white54;

class ObserverPage extends StatefulWidget {
  /// Pengendali opsional (dipakai uji); bila null, halaman membuat sendiri (log di folder aplikasi + pengaturan tersimpan).
  final ObsController? controller;
  const ObserverPage({super.key, this.controller});
  @override
  State<ObserverPage> createState() => _ObserverPageState();
}

class _ObserverPageState extends State<ObserverPage> {
  String _planModel = 'A'; // model yang dipakai kartu rencana (satu model, tidak dicampur)
  bool _live = false; // hasil terakhir kesegaran data (dipakai tag bagian A-F)
  String get _liveTag => _live ? 'LIVE' : 'DATA LAMA';
  Color get _liveCol => _live ? Colors.tealAccent : Colors.amberAccent;
  ObsController? _c;
  String? _initErr;
  Timer? _tick; // menyegarkan status FRESH/STALE seiring waktu tanpa memuat ulang data

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _init();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    final inj = widget.controller;
    if (inj != null) {
      inj.addListener(() {
        if (mounted) setState(() {});
      });
      _c = inj;
      if (inj.enabled && inj.status == ObsStatus.idle) inj.load();
      return;
    }
    try {
      final dir = (await getApplicationSupportDirectory()).path;
      final sp = await SharedPreferences.getInstance();
      final c = ObsController(
          fetch: (code, iv) => fetchCandles(code, range: rangeFor(iv), interval: iv), log: ObsLog(dir), logM5First: ObsLog(dir, prefix: 'obs_m5first'), logM15Fallback: ObsLog(dir, prefix: 'obs_m15fallback'));
      c.enabled = sp.getBool('obs_on') ?? true;
      c.useM1 = sp.getBool('obs_m1') ?? false;
      c.params = ObsParams(bufM5: sp.getDouble('obs_b5') ?? 0.5, bufM15: sp.getDouble('obs_b15') ?? 0.0, rr: sp.getDouble('obs_rr') ?? 2.0, lot: sp.getDouble('obs_lot') ?? 0.01);
      c.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) return;
      setState(() => _c = c);
      if (c.enabled) {
        c.load();
      } else {
        c.status = ObsStatus.disabled;
      }
    } catch (e) {
      if (mounted) setState(() => _initErr = '$e');
    }
  }

  Future<void> _savePrefs() async {
    final c = _c;
    if (c == null) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool('obs_on', c.enabled);
    await sp.setBool('obs_m1', c.useM1);
    await sp.setDouble('obs_b5', c.params.bufM5);
    await sp.setDouble('obs_b15', c.params.bufM15);
    await sp.setDouble('obs_rr', c.params.rr);
    await sp.setDouble('obs_lot', c.params.lot);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Scaffold(
      appBar: AppBar(title: const Text('SMC Observer'), actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: c == null || !c.enabled ? null : () => c.load(), icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(child: _body(c)),
    );
  }

  Widget _body(ObsController? c) {
    if (_initErr != null) return _msg(Icons.error_outline, 'Observer tidak dapat dimulai', _initErr!);
    if (c == null) return const Center(child: CircularProgressIndicator());
    final s = c.snap;
    return ListView(padding: const EdgeInsets.fromLTRB(10, 6, 10, 24), children: [
      _header(c),
      if (c.status == ObsStatus.disabled)
        _msg(Icons.visibility_off_outlined, 'Observer dinonaktifkan', 'Tidak ada pengambilan data, kalkulasi, atau pencatatan. Fitur trading lain tidak terpengaruh.')
      else if (c.status == ObsStatus.loading && s == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
      else if (c.status == ObsStatus.error && s == null)
        _msg(Icons.cloud_off, 'Gagal memuat data', '${c.error ?? 'Tidak diketahui'}\nTekan muat ulang untuk mencoba lagi.')
      else if (c.status == ObsStatus.empty || s == null)
        _msg(Icons.hourglass_empty, 'Data belum tersedia', 'Candle M5 ${c.code} belum cukup (minimal 60). Coba muat ulang beberapa saat lagi.')
      else ...[
        if (c.status == ObsStatus.loading) const LinearProgressIndicator(minHeight: 2),
        if (c.status == ObsStatus.error) _warn('Pembaruan terakhir gagal: ${c.error}. Menampilkan data sebelumnya.'),
        ..._sections(c, s),
      ],
    ]);
  }

  Widget _msg(IconData i, String t, String d) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
        child: Column(children: [
          Icon(i, size: 40, color: _muted),
          const SizedBox(height: 10),
          Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          Text(d, textAlign: TextAlign.center, style: const TextStyle(color: _muted, fontSize: 12.5)),
        ]),
      );

  Widget _warn(String t) => Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.amber.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
      child: Text(t, style: const TextStyle(fontSize: 12, color: Colors.amberAccent)));

  Widget _header(ObsController c) {
    final s = c.snap;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [for (final k in obsCodes) ButtonSegment(value: k, label: Text(k))],
          selected: {c.code},
          onSelectionChanged: (v) => c.setCode(v.first),
        ),
      ),
      Row(children: [
        Expanded(child: Text('Observer aktif', style: TextStyle(fontSize: 12.5, color: c.enabled ? Colors.white70 : Colors.white38))),
        Switch(
            value: c.enabled,
            onChanged: (v) async {
              await c.setEnabled(v);
              _savePrefs();
            }),
        const SizedBox(width: 6),
        const Text('M1', style: TextStyle(fontSize: 12.5, color: Colors.white70)),
        Switch(
            value: c.useM1,
            onChanged: !c.enabled
                ? null
                : (v) async {
                    c.useM1 = v;
                    _savePrefs();
                    await c.load();
                  }),
      ]),
      if (s != null)
        Text(
            '${dataSrc[c.code] == null ? '' : 'Sumber ${dataSrc[c.code]} • '}${s.counts.entries.map((e) => '${e.key} ${e.value}').join(' • ')} candle\n'
            'Hanya observasi: bukan sinyal BUY/SELL, tidak mengirim order. Semua angka berasal dari candle tertutup; "N/A" = data tidak tersedia.',
            style: const TextStyle(fontSize: 10.5, color: _muted, height: 1.3)),
      if (c.freshness != null) _freshCard(c.freshness!),
    ]);
  }

  // ---------------------------------------------------------------- kesegaran data
  String _ago(int m) => m < 1 ? 'baru saja' : (m < 120 ? '$m mnt lalu' : '${(m / 60).toStringAsFixed(1)} jam lalu');

  Widget _freshCard(ObsFreshness fr) {
    final col = fr.fresh ? Colors.tealAccent : Colors.amberAccent;
    return Container(
      key: const ValueKey('obsFresh'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: col.withOpacity(0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: col.withOpacity(0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(fr.fresh ? Icons.sensors : Icons.warning_amber_rounded, size: 16, color: col),
          const SizedBox(width: 6),
          Expanded(child: Text(fr.label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: col))),
        ]),
        if (fr.staleNote != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(fr.staleNote!, style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent))),
        const SizedBox(height: 3),
        Text('Data diperbarui ${_t(fr.fetchedAt)} (${_ago(fr.fetchAgeMin)}, waktu lokal). Bagian A–F = snapshot data ini; bagian G–H = HISTORIS (log tersimpan), bukan kondisi market saat ini.',
            style: const TextStyle(fontSize: 10.5, color: _muted, height: 1.3)),
        for (final e in fr.tfs)
          Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${e.tf}  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: 'candle terakhir buka ${_t(e.openT)} • tutup ${_t(e.closeT)} • ${_ago(e.lagMin)} • '),
                    TextSpan(text: e.fresh ? 'FRESH' : 'STALE', style: TextStyle(fontWeight: FontWeight.w800, color: e.fresh ? Colors.tealAccent : Colors.amberAccent)),
                  ]),
                  style: const TextStyle(fontSize: 11, color: Colors.white70, height: 1.25))),
      ]),
    );
  }

  // ---------------------------------------------------------------- format
  String _t(DateTime t) {
    final l = t.toLocal();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${p(l.day)}/${p(l.month)} ${p(l.hour)}:${p(l.minute)}';
  }

  String _n(double? v, {int? dec, int? fix}) => v == null || v.isNaN ? 'N/A' : v.toStringAsFixed(fix ?? dec ?? 2);

  Widget _card(String title, List<Widget> kids, {String? sub, bool open = false, String? tag, Color? tagColor}) => Card(
        margin: const EdgeInsets.only(top: 8),
        color: Colors.white.withOpacity(0.04),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: open,
            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            title: Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            subtitle: (sub == null && tag == null)
                ? null
                : Text.rich(TextSpan(children: [
                    if (tag != null) TextSpan(text: tag, style: TextStyle(color: tagColor ?? _muted, fontWeight: FontWeight.w800)),
                    if (tag != null && sub != null) const TextSpan(text: ' • '),
                    if (sub != null) TextSpan(text: sub),
                  ]), style: const TextStyle(fontSize: 11, color: _muted)),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: kids,
          ),
        ),
      );

  Widget _kv(String k, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: Text(k, style: const TextStyle(fontSize: 12, color: _muted))),
          Expanded(flex: 6, child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color))),
        ]),
      );

  Widget _sep(String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: Text(t, style: const TextStyle(fontSize: 11.5, color: Colors.tealAccent, fontWeight: FontWeight.w700)));

  Color _dir(bool? bull) => bull == null ? Colors.white70 : (bull ? const Color(0xFF1DB9A6) : const Color(0xFFFF7F6E));

  // ---------------------------------------------------------------- bagian
  List<Widget> _sections(ObsController c, ObsSnapshot s) {
    final dec = decFor(c.code);
    String f(double? v) => _n(v, dec: dec);
    _live = c.freshness?.fresh ?? false;
    return [
      _classCard(c, s, f),
      _h1Card(s, f),
      _poiCard(s, f),
      _liqCard(s, f),
      _dispCard(s, f),
      _obCard(s, f),
      _simCard(c, s, f),
      _histCard(c, f),
      _statCard(c),
      _hierStatCard(c),
    ];
  }

  Widget _classCard(ObsController c, ObsSnapshot s, String Function(double?) f) {
    final k = s.cls;
    final col = switch (k.cls) {
      ObsClass.reversal || ObsClass.continuation => Colors.tealAccent,
      ObsClass.waiting => Colors.amberAccent,
      ObsClass.invalidated => const Color(0xFFFF7F6E),
      ObsClass.noSetup => Colors.white54,
    };
    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: col.withOpacity(0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Klasifikasi: ${obsClassName(k.cls)}${k.setup != null ? (k.setup!.bull ? ' • OB bullish' : ' • OB bearish') : ''}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: col)),
          const SizedBox(height: 4),
          if (!_live) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('DATA LAMA: klasifikasi dihitung dari candle M5 terakhir ${_t(s.asOf)}; bukan kondisi market saat ini.', style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent, fontWeight: FontWeight.w700))),
          if (k.setup != null && k.setup!.kind == 'CONTINUATION' && s.h1?.alignment == 'CONFLICT')
            const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('Perhatian: struktur H1 internal dan utama berkonflik (lihat bagian A).', style: TextStyle(fontSize: 11.5, color: Colors.amberAccent))),
          Text(k.why, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text('Harga M5 ${_n(s.price, dec: decFor(s.code))} • ATR M5 ${_n(s.atr5, dec: decFor(s.code))} • ATR M15 ${_n(s.atr15, dec: decFor(s.code))}', style: const TextStyle(fontSize: 11, color: _muted)),
          const Text('Klasifikasi ini hanya untuk observasi, bukan sinyal trading.', style: TextStyle(fontSize: 10.5, color: _muted)),
          ..._planRows(c, s, f),
        ]),
      ),
    );
  }

  List<Widget> _planRows(ObsController c, ObsSnapshot s, String Function(double?) f) {
    final pl = obsPlan(s, c.params, _planModel, fresh: _live);
    final col = pl.dir == 'BUY' ? _dir(true) : (pl.dir == 'SELL' ? _dir(false) : Colors.amberAccent);
    String na(double? v) => pl.active ? f(v) : 'N/A';
    final up = pl.tf == 'M5' ? 'M15' : 'H1';
    return [
      ..._hierRows(s, f),
      const Divider(height: 18),
      Row(children: [
        const Expanded(child: Text('RENCANA SIMULASI (bukan sinyal)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.tealAccent))),
      ]),
      const SizedBox(height: 4),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          key: const ValueKey('planModel'),
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [ButtonSegment(value: 'A', label: Text('Model A')), ButtonSegment(value: 'B', label: Text('Model B')), ButtonSegment(value: 'C', label: Text('Model C'))],
          selected: {_planModel},
          onSelectionChanged: (v) => setState(() => _planModel = v.first),
        ),
      ),
      const SizedBox(height: 4),
      _kv('Arah simulasi', pl.dir, color: col),
      Text(pl.status, style: TextStyle(fontSize: 11.5, color: pl.active ? Colors.white70 : Colors.amberAccent)),
      for (final w in pl.warnings) Padding(padding: const EdgeInsets.only(top: 2), child: Text(w, style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent, fontWeight: FontWeight.w700))),
      _kv('Harga Entry', na(pl.entry)),
      _kv('Stop Loss', na(pl.sl)),
      _kv('Take Profit', na(pl.tp)),
      _kv('Jarak SL / TP', pl.active ? '${f(pl.slDist)} / ${f(pl.tpDist)}' : 'N/A'),
      _kv('Risk/Reward', pl.active ? '1 : ${_n(pl.rr, fix: 2)}' : 'N/A'),
      if (pl.active) _kv('OB terpilih', '${pl.tf} • ${pl.mode}'),
      _kv('Entry Model', pl.active ? 'Model ${pl.model}' : 'Model ${pl.model} (tidak aktif)'),
      _kv('Buffer SL (ATR)', pl.active ? '${pl.bufM5!.toStringAsFixed(2)}×ATR ${pl.tf} (${f(pl.atr5)}) + ${pl.bufM15!.toStringAsFixed(2)}×ATR $up (${f(pl.atr15)}) = ${f(pl.buf)}' : 'N/A'),
      Padding(padding: const EdgeInsets.only(top: 2), child: Text('Dasar: ${pl.basis(f)}', style: const TextStyle(fontSize: 10.5, color: _muted))),
      const Text('Simulasi gross (tanpa spread/slippage/komisi/swap) dengan parameter bagian F. Tidak ada order ke MT5/Deriv; tidak memengaruhi sinyal engine.', style: TextStyle(fontSize: 10.5, color: _muted)),
    ];
  }

  List<Widget> _hierRows(ObsSnapshot s, String Function(double?) f) {
    final h = s.hier;
    if (h == null) return const [];
    final head = <Widget>[
      const Divider(height: 18),
      const Text('HIERARCHICAL OB EVALUATION', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.tealAccent)),
      const Text('Prioritas 1: OB M5 terhadap M15 dan H1. Prioritas 2 (fallback): OB M15 terhadap H1. Selain itu WAITING.', style: TextStyle(fontSize: 10.5, color: _muted)),
    ];
    if (!_live) {
      return [
        ...head,
        _kv('Status', 'WAITING (data lama)', color: Colors.amberAccent),
        const Text('Data lama: evaluasi OB tidak ditampilkan sebagai kondisi market aktif.', style: TextStyle(fontSize: 11.5, color: Colors.amberAccent)),
      ];
    }
    final ch = h.chosen;
    return [
      ...head,
      _kv('Status', h.status, color: ch == null ? Colors.amberAccent : Colors.tealAccent),
      if (ch != null) ...[
        _kv('Timeframe OB terpilih', ch.tf),
        _kv('OB ${ch.setup.bull ? 'bullish' : 'bearish'} (zona bawah / atas)', '${f(ch.setup.obLo)} / ${f(ch.setup.obHi)}'),
        _kv('Proximal / Distal', '${f(ch.setup.proximal)} / ${f(ch.setup.distal)}'),
        _kv('Kualitas', 'Memenuhi ${ch.passed}/${ch.gates} kriteria • ${obsMitigationLabel(ch.state)} • ${ch.ageClass}'),
        _kv('Alignment HTF (H1)', ch.htfAlignment, color: ch.htfAlignment == 'CONFLICT' ? Colors.amberAccent : null),
        if (ch.counterTrend)
          Text('COUNTER-TREND: OB ${ch.setup.bull ? 'bullish' : 'bearish'} melawan ${ch.opposed.join(', ')}. Tetap dievaluasi, tidak otomatis invalid.', style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent, fontWeight: FontWeight.w700)),
      ],
      if (ch != null) _kv('Status simulasi (bukan kriteria kualitas)', ch.simNote),
      Padding(padding: const EdgeInsets.only(top: 2), child: Text('Alasan: ${h.reason}', style: const TextStyle(fontSize: 11, color: Colors.white70))),
      if (h.m5 != null) _candDetail('Rincian kriteria OB M5', h.m5!, f),
      if (h.m15 != null) _candDetail('Rincian kriteria OB M15', h.m15!, f),
    ];
  }

  Widget _candDetail(String title, ObsCand c, String Function(double?) f) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 6),
          dense: true,
          title: Text('$title • ${c.qualifies ? 'MEMENUHI' : 'DITOLAK'} (${c.passed}/${c.gates})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('OB ${c.setup.bull ? 'bullish' : 'bearish'} ${f(c.setup.obLo)}–${f(c.setup.obHi)} • ${_t(c.setup.obT)} • ${c.setup.kind}', style: const TextStyle(fontSize: 10.5, color: _muted)),
            for (final e in c.crit)
              Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: e.gate ? (e.pass ? 'LULUS ' : 'GAGAL ') : 'INFO ', style: TextStyle(fontWeight: FontWeight.w800, color: !e.gate ? Colors.white54 : (e.pass ? Colors.tealAccent : const Color(0xFFFF7F6E)))),
                    TextSpan(text: '${e.name}: ${e.detail}'),
                  ]), style: const TextStyle(fontSize: 11, height: 1.25))),
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(obsCandLevels(c, _planModel, f), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white70))),
            Padding(padding: const EdgeInsets.only(top: 2), child: Text('Status simulasi Model A: ${c.simNote} (terpisah dari kualitas OB; hanya menentukan ketersediaan rencana).', style: const TextStyle(fontSize: 10.5, color: _muted))),
            if (c.counterTrend) Text('Counter-trend: melawan ${c.opposed.join(', ')} (label, bukan penolakan).', style: const TextStyle(fontSize: 10.5, color: Colors.amberAccent)),
          ],
        ),
      );

  Widget _h1Card(ObsSnapshot s, String Function(double?) f) {
    final h = s.h1;
    if (h == null) return _card('A. H1 Market Context', [const Text('N/A: candle H1 belum cukup', style: TextStyle(color: _muted))]);
    return _card('A. H1 Market Context', [
      _sep('Struktur ditampilkan terpisah'),
      _kv('Bias H1 (struktur internal)', h.trend, color: h.trend == 'Bullish' ? _dir(true) : (h.trend == 'Bearish' ? _dir(false) : null)),
      _kv('Struktur utama (swing 10)', h.trendMajor, color: h.trendMajor == 'Bullish' ? _dir(true) : (h.trendMajor == 'Bearish' ? _dir(false) : null)),
      _kv('Swing terakhir (pembacaan)', h.swingRead),
      _kv('HTF Alignment', h.alignment, color: h.alignment == 'ALIGNED BULLISH' ? _dir(true) : (h.alignment == 'ALIGNED BEARISH' ? _dir(false) : Colors.amberAccent)),
      if (h.alignment == 'CONFLICT')
        Text('Internal ${h.trend} vs utama ${h.trendMajor}: struktur berkonflik dan tidak diringkas menjadi satu arah.', style: const TextStyle(fontSize: 11, color: Colors.amberAccent)),
      if (h.alignment == 'NEUTRAL') const Text('Salah satu struktur Netral: arah HTF belum jelas.', style: TextStyle(fontSize: 11, color: _muted)),
      _sep('Level dan swing'),
      _kv('Harga H1 / ATR H1 (14)', '${f(h.price)} / ${f(h.atr)}'),
      _kv('Swing High terakhir', h.lastHigh == null ? 'N/A' : '${f(h.lastHigh!.p)} (${h.lastHigh!.label}, ${_t(h.lastHigh!.t)})'),
      _kv('Swing Low terakhir', h.lastLow == null ? 'N/A' : '${f(h.lastLow!.p)} (${h.lastLow!.label}, ${_t(h.lastLow!.t)})'),
      _kv('Urutan swing terakhir', h.swings.isEmpty ? 'N/A' : h.swings.map((e) => e.label).join(' ')),
      _kv('BOS terakhir', h.lastBos == null ? 'N/A' : '${h.lastBos!.bull ? 'Bullish' : 'Bearish'} @ ${f(h.lastBos!.level)} • ${_t(h.lastBos!.t)}'),
      _kv('MSS terakhir', h.lastMss == null ? 'N/A' : '${h.lastMss!.bull ? 'Bullish' : 'Bearish'} @ ${f(h.lastMss!.level)} • ${_t(h.lastMss!.t)}'),
      _sep('Liquidity pool relevan (belum disapu)'),
      if (h.pools.isEmpty) const Text('N/A', style: TextStyle(color: _muted, fontSize: 12)),
      for (final p in h.pools) _kv('${p.side} ${p.tag}', f(p.level)),
    ], sub: '${h.alignment} • internal ${h.trend} / utama ${h.trendMajor}', open: true, tag: _liveTag, tagColor: _liveCol);
  }

  Widget _poiCard(ObsSnapshot s, String Function(double?) f) {
    return _card('B. M15 POI Analyzer', [
      if (s.poi.isEmpty) const Text('N/A: tidak ada POI M15 aktif', style: TextStyle(color: _muted, fontSize: 12)),
      for (var i = 0; i < s.poi.length; i++) ...[
        _sep('${i == 0 ? 'Terdekat dengan harga • ' : ''}${s.poi[i].kind} ${s.poi[i].bull ? 'bullish' : 'bearish'} • ${_t(s.poi[i].t)}'),
        _kv('Batas atas / bawah', '${f(s.poi[i].hi)} / ${f(s.poi[i].lo)}'),
        _kv('Midpoint', f(s.poi[i].mid)),
        _kv('Equilibrium 50% (range)', f(s.poi[i].eq)),
        _kv('Premium / Discount', s.poi[i].pd),
        _kv('Jarak harga ke zona', '${f(s.poi[i].dist)} (${s.poi[i].side})'),
        _kv('Freshness', '${s.poi[i].touches == 0 ? 'Unmitigated' : 'Mitigated (disentuh ${s.poi[i].touches}×)'} • ${s.poi[i].status}'),
        ..._ageRows(_m15Age(s, s.poi[i].t), '15m', s.poi[i].touches == 0 ? 'Fresh' : 'Mitigated', 'POI'),
      ],
    ], tag: _liveTag, tagColor: _liveCol, sub: s.poi.isEmpty ? 'N/A' : '${s.poi.first.kind} ${s.poi.first.bull ? 'bull' : 'bear'} ${f(s.poi.first.lo)}–${f(s.poi.first.hi)}');
  }

  int _m15Age(ObsSnapshot s, DateTime t) {
    final l = s.lastT['M15'];
    return l == null ? 0 : (l.difference(t).inMinutes ~/ 15).clamp(0, 1 << 30);
  }

  List<Widget> _ageRows(int age, String iv, String state, String what) {
    final cls = obsAgeClass(age, iv);
    return [
      _kv('$what Age', obsAgeText(age, iv)),
      _kv('Age Classification', cls, color: cls == 'Recent' ? _dir(true) : (cls == 'Old' ? Colors.amberAccent : null)),
      Text(obsPoiNote(state, cls), style: TextStyle(fontSize: 10.5, color: cls == 'Old' ? Colors.amberAccent : _muted)),
    ];
  }

  Widget _liqCard(ObsSnapshot s, String Function(double?) f) {
    return _card('C. M5 Liquidity Observer', tag: _liveTag, tagColor: _liveCol, [
      if (s.liq.isEmpty) const Text('N/A', style: TextStyle(color: _muted, fontSize: 12)),
      for (final l in s.liq) ...[
        _sep('${l.side} • ${l.tag} • ${l.swept ? 'Swept' : 'Not swept'}'),
        _kv('Level', f(l.level)),
        if (l.swept) ...[
          _kv('Harga sweep (ekstrem)', f(l.sweepPrice)),
          _kv('Sweep depth', f(l.depth)),
          _kv('Sweep depth / ATR', _n(l.depthAtr, fix: 2)),
          _kv('Waktu', l.t == null ? 'N/A' : _t(l.t!)),
        ],
      ],
    ]);
  }

  Widget _dispCard(ObsSnapshot s, String Function(double?) f) {
    return _card('D. M5 Displacement & Struktur', tag: _liveTag, tagColor: _liveCol, [
      if (s.disp.isEmpty) const Text('N/A', style: TextStyle(color: _muted, fontSize: 12)),
      for (final d in s.disp) ...[
        _sep('${d.bull ? 'Bullish' : 'Bearish'} ${d.type} • ${d.status}'),
        _kv('Break level', f(d.level)),
        _kv('Body / Range candle', '${f(d.body)} / ${f(d.range)}'),
        _kv('Body/ATR • Range/ATR', '${_n(d.bodyAtr, fix: 2)} • ${_n(d.rangeAtr, fix: 2)}'),
        _kv('Candle index • waktu', '${d.idx} • ${_t(d.t)}'),
      ],
    ]);
  }

  Widget _obCard(ObsSnapshot s, String Function(double?) f) {
    return _card('E. M5 Order Block Quality', tag: _liveTag, tagColor: _liveCol, [
      if (s.obs.isEmpty) const Text('N/A: tidak ada OB M5', style: TextStyle(color: _muted, fontSize: 12)),
      for (final o in s.obs) ...[
        _sep('OB ${o.bull ? 'bullish' : 'bearish'} • ${_t(o.t)} • ${obsMitigationLabel(o.q.state)} • ${obsAgeClass(o.q.age, '5m')}'),
        _kv('Proximal / Distal', '${f(o.q.proximal)} / ${f(o.q.distal)}'),
        _kv('Midpoint 50%', f(o.q.mid)),
        _kv('Freshness', obsMitigationLabel(o.q.state)),
        ..._ageRows(o.q.age, '5m', o.q.state, 'OB'),
        _kv('Mitigation count', '${o.q.mitigations}'),
        _kv('Penetration', '${_n(o.q.penetrationPct, fix: 0)}%'),
        _kv('Displacement origin', o.displacement ?? 'N/A'),
        _kv('Hubungan dgn POI M15', o.poiText ?? 'Tidak overlap'),
      ],
    ]);
  }

  Widget _simCard(ObsController c, ObsSnapshot s, String Function(double?) f) {
    final p = c.params;
    final st = s.cls.setup ?? (s.setups.isEmpty ? null : s.setups.last);
    return _card('F. Simulasi Entry / SL / TP (riset)', [
      _gross(),
      const Text('Hanya simulasi untuk penelitian. Tidak ada order ke MT5/Deriv. Isi = sentuh harga limit; candle isi hanya dievaluasi untuk SL; SL dan TP di candle yang sama dihitung SL (kecuali M1 menunjukkan urutan).', style: TextStyle(fontSize: 10.5, color: _muted)),
      _sl('Buffer SL ATR M5', p.bufM5, 0, 2, (v) => c.previewParams(p.copy(bufM5: v)), (v) => c.setParams(p.copy(bufM5: v)).then((_) => _savePrefs())),
      _sl('Buffer SL ATR M15', p.bufM15, 0, 2, (v) => c.previewParams(p.copy(bufM15: v)), (v) => c.setParams(p.copy(bufM15: v)).then((_) => _savePrefs())),
      _sl('TP referensi (R)', p.rr, 1, 5, (v) => c.previewParams(p.copy(rr: v)), (v) => c.setParams(p.copy(rr: v)).then((_) => _savePrefs())),
      Row(children: [
        const Expanded(child: Text('Lot (nilai risiko USD)', style: TextStyle(fontSize: 12, color: _muted))),
        DropdownButton<double>(
            value: p.lot,
            isDense: true,
            items: [for (final v in const [0.01, 0.02, 0.05, 0.1, 0.5, 1.0]) DropdownMenuItem(value: v, child: Text('$v', style: const TextStyle(fontSize: 12)))],
            onChanged: (v) {
              if (v != null) c.setParams(p.copy(lot: v)).then((_) => _savePrefs());
            }),
      ]),
      Text('Kontrak: 1 lot = ${contractSize(c.code).toStringAsFixed(0)} unit ${c.code}${c.code == 'BTCUSD' ? ' (cek spesifikasi broker)' : ''}; risiko USD = jarak SL × unit × lot.',
          style: const TextStyle(fontSize: 10.5, color: _muted)),
      if (st == null)
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('N/A: belum ada setup untuk disimulasikan.', style: TextStyle(fontSize: 12, color: _muted)))
      else ...[
        _sep('Setup ${st.kind} ${st.bull ? 'bullish' : 'bearish'} • OB ${_t(st.obT)} • siap ${_t(st.readyT)}'),
        for (final m in st.models) ...[
          _sep('Model ${m.model} — ${const {'A': 'Direct OB (proximal)', 'B': 'OB 50% (midpoint)', 'C': 'Sweep + Displacement + OB retest'}[m.model]}'),
          if (m.entry == null)
            Text(m.note, style: const TextStyle(fontSize: 12, color: _muted))
          else ...[
            _kv('Reference Entry', f(m.entry)),
            _kv('Reference SL / jarak', '${f(m.sl)} / ${f(m.slDist)}'),
            _kv('Reference TP / jarak', '${f(m.tp)} / ${f(m.tpDist)}'),
            _kv('Risk/Reward', '1 : ${_n(m.rr, fix: 2)}'),
            _kv('Risiko (USD, lot ${p.lot})', _n(m.riskUsd, fix: 2)),
            _kv('Hasil simulasi (gross)', '${m.outcome.name.toUpperCase()}${m.r == null ? '' : ' (${m.r!.toStringAsFixed(2)}R)'}'),
            if (m.note.isNotEmpty) Text(m.note, style: const TextStyle(fontSize: 10.5, color: _muted)),
          ],
        ],
      ],
    ], tag: 'GROSS', tagColor: Colors.amberAccent, sub: 'Buffer M5 ${p.bufM5}× • M15 ${p.bufM15}× • TP ${p.rr}R');
  }

  Widget _gross() => Container(
      key: const ValueKey('obsGross'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.amber.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
      child: const Text('GROSS SIMULATION: tanpa spread, slippage, komisi, dan swap. Hasil bersih biaya transaksi nyata akan lebih rendah.', style: TextStyle(fontSize: 11.5, color: Colors.amberAccent, fontWeight: FontWeight.w700)));

  Widget _sl(String label, double v, double lo, double hi, void Function(double) prev, void Function(double) on) => Row(children: [
        Expanded(flex: 4, child: Text(label, style: const TextStyle(fontSize: 12, color: _muted))),
        Expanded(
            flex: 6,
            child: Slider(
                value: v.clamp(lo, hi).toDouble(),
                min: lo,
                max: hi,
                divisions: ((hi - lo) / 0.25).round(),
                label: v.toStringAsFixed(2),
                onChanged: (x) => prev(x),
                onChangeEnd: (x) => on(double.parse(x.toStringAsFixed(2))))),
        SizedBox(width: 38, child: Text(v.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
      ]);

  Widget _histCard(ObsController c, String Function(double?) f) {
    final all = [for (final x in c.history) if (x.psig == c.params.sig) x].reversed.toList();
    return _card('G. Historical Observation Log', [
      _gross(),
      Text('HISTORIS, bukan kondisi saat ini. Tersimpan di perangkat per instrumen (${c.code}); identitas stabil berbasis waktu, tanpa duplikat. Total ${c.history.length} catatan, ${all.length} dengan parameter saat ini.', style: const TextStyle(fontSize: 10.5, color: _muted)),
      if (all.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('N/A: belum ada catatan', style: TextStyle(fontSize: 12, color: _muted))),
      for (final x in all.take(30)) ...[
        _sep('${_t(x.readyT)} • ${x.kind} ${x.bull ? 'bull' : 'bear'} • ${x.session}'),
        _kv('OB (proximal / distal)', '${f(x.proximal)} / ${f(x.distal)}'),
        _kv('Break • Displacement', '${x.breakType} @ ${f(x.breakLevel)} • body ${_n(x.bodyAtr, fix: 2)}× ATR'),
        _kv('Sweep', x.sweep ? '${f(x.liqLevel)} (depth ${_n(x.sweepDepthAtr, fix: 2)}× ATR)' : 'Tanpa sweep'),
        _kv('ID', x.id.split('|').first.replaceFirst('OBS:${x.code}:', ''), color: Colors.white38),
        for (final m in x.models)
          _kv('Model ${m.model}', m.entry == null ? m.note : 'E ${f(m.entry)} SL ${f(m.sl)} TP ${f(m.tp)} → ${m.outcome.name}${m.r == null ? '' : ' ${m.r!.toStringAsFixed(2)}R'}'),
      ],
    ], tag: 'HISTORIS', tagColor: Colors.white70, sub: '${all.length} catatan');
  }

  Widget _statCard(ObsController c) {
    final sig = c.params.sig;
    final kids = <Widget>[
      _gross(),
      const Text('HISTORIS. Hanya trade simulasi yang SELESAI (TP/SL/Expired); noFill tidak dihitung. In-sample = 70% pertama (kronologis), out-of-sample = 30% terakhir. Statistik tidak membuktikan keunggulan strategi sebelum sampel memadai.',
          style: TextStyle(fontSize: 10.5, color: _muted)),
    ];
    for (final m in const ['A', 'B', 'C']) {
      final t = obsTrades(c.history, m, sig);
      final all = obsStat(t);
      kids.add(_sep('Model $m — ${all.adequacy}'));
      kids.addAll(_statRows('Semua', all));
      if (all.n > 0) {
        final amb = t.where((x) => x.m.note.startsWith('SL dan TP pada candle yang sama')).length;
        final fillSl = t.where((x) => x.m.note.startsWith('SL tersentuh pada candle pengisian')).length;
        final viaM1 = t.where((x) => x.m.note.startsWith('urutan SL/TP ditentukan')).length;
        kids.add(_kv('  Ambigu SL+TP satu candle → SL • SL di candle isi • urut via M1', '$amb • $fillSl • $viaM1'));
      }
      final sp = obsSplit(t);
      kids.addAll(_statRows('In-sample', obsStat(sp.inS)));
      kids.addAll(_statRows('Out-of-sample', obsStat(sp.outS)));
    }
    final tA = obsTrades(c.history, 'A', sig);
    kids.add(_sep('Segmen (Model A)'));
    obsSegments(tA).forEach((k, v) => kids.addAll(_statRows(k, v, compact: true)));
    final n = obsStat(tA).n;
    return _card('H. Statistical Research Dashboard', kids, tag: 'HISTORIS • GROSS', tagColor: Colors.amberAccent, sub: '${c.code} • Model A n=$n');
  }

  Widget _hierStatCard(ObsController c) {
    final sig = c.params.sig;
    final kids = <Widget>[
      _gross(),
      const Text('HISTORIS. Hanya OB yang terpilih hierarki saat Observer dimuat yang dicatat. Log M5 FIRST dan log M15 FALLBACK adalah dua berkas terpisah dan statistiknya TIDAK digabung. Statistik tidak membuktikan keunggulan sebelum sampel memadai.',
          style: TextStyle(fontSize: 10.5, color: _muted)),
    ];
    for (final (mode, tf, hist) in [('M5 FIRST', 'M5', c.histM5First), ('M15 FALLBACK', 'M15', c.histM15Fallback)]) {
      final recs = [for (final x in hist) if (x.psig == sig) x];
      kids.add(_sep('$mode • ${recs.length} catatan (parameter saat ini; ${hist.length} total)'));
      for (final m in const ['A', 'B', 'C']) {
        final t = obsTrades(hist, m, sig);
        final all = obsStat(t);
        final lim = tf == 'M15' && m == 'C' ? ' — opsional, stabilitas terbatas (pemilihan sweep engine bergantung jendela analisis)' : '';
        kids.add(_kv('Model $m$lim', all.n == 0 ? 'N/A (n=0)' : all.adequacy, color: Colors.white70));
        if (all.n > 0) {
          kids.addAll(_statRows('  Semua', all, compact: true));
          final sp = obsSplit(t);
          kids.addAll(_statRows('  In-sample', obsStat(sp.inS), compact: true));
          kids.addAll(_statRows('  Out-of-sample', obsStat(sp.outS), compact: true));
        }
      }
    }
    return _card('I. Hierarchical OB: Log & Statistik', kids, tag: 'HISTORIS • GROSS', tagColor: Colors.amberAccent, sub: '${c.code} • M5 FIRST ${c.histM5First.length} • M15 FALLBACK ${c.histM15Fallback.length}');
  }

  List<Widget> _statRows(String name, ObsStat s, {bool compact = false}) {
    if (s.n == 0) return [_kv(name, 'N/A (n=0)')];
    if (compact) {
      return [_kv(name, 'n=${s.n} • WR ${_n(s.winRate, fix: 0)}% • E ${_n(s.expectancy, fix: 2)}R • PF ${_n(s.profitFactor, fix: 2)}')];
    }
    return [
      _kv(name, 'n=${s.n} • TP ${s.tp} / SL ${s.sl} / Exp ${s.expired}'),
      _kv('  Win rate • PF • Expectancy', '${_n(s.winRate, fix: 1)}% • ${_n(s.profitFactor, fix: 2)} • ${_n(s.expectancy, fix: 2)}R'),
      _kv('  Avg win • Avg loss', '${_n(s.avgWin, fix: 2)}R • ${_n(s.avgLoss, fix: 2)}R'),
      _kv('  Max DD • Loss beruntun', '${_n(s.maxDrawdown, fix: 2)}R • ${s.maxConsecLoss}'),
      _kv('  MFE • MAE rata-rata', '${_n(s.avgMfe, fix: 2)}R • ${_n(s.avgMae, fix: 2)}R'),
    ];
  }
}

/// Level simulasi (Entry/SL/TP/RR) sebuah kandidat OB, ditampilkan walau OB ditolak (informasi; bukan sinyal).
String obsCandLevels(ObsCand c, String model, String Function(double?) f) {
  final m = c.setup.model(model);
  final head = 'Level Model $model (OB ${c.tf})';
  if (m == null || m.entry == null) return '$head: N/A (simulasi, ditampilkan walau OB ditolak; bukan sinyal)';
  return '$head: Entry ${f(m.entry)} • SL ${f(m.sl)} • TP ${f(m.tp)} • RR ${m.rr?.toStringAsFixed(2) ?? 'N/A'} (simulasi, ditampilkan walau OB ditolak; bukan sinyal)';
}
