import 'rsidiv.dart';
import 'keylevel.dart';
import 'ob_panel.dart';
import 'ob_quality.dart';
import 'ob_quality_panel.dart';
import 'chart_mirror.dart';
import 'mirror_bg.dart';
import 'chart_viewport.dart';
import 'chart_toolbar.dart';
import 'htf_feed.dart';
import 'htf_insight.dart';
import 'htf_trend.dart';
import 'htf_trend_paint.dart';
import 'chart_snapshot.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'backtest.dart';
import 'boomcrash.dart';
import 'amd/amd_view.dart';
import 'price_axis.dart';
import 'atr_note.dart';
import 'charts.dart';
import 'astro.dart';
import 'zonealert.dart';
import 'zonectx.dart';
import 'fundauto.dart';
import 'help_page.dart';
import 'fxlive.dart';
import 'service.dart';
import 'smc.dart';
import 'confluence.dart' show shadowAnalyze, ShadowView;
import 'confviz.dart';
import 'session.dart';
import 'decision.dart';
import 'risk.dart';
import 'macro.dart';
import 'news.dart';
import 'data.dart';
import 'deriv.dart';
import 'journal.dart';
import 'bollinger.dart';
import 'harmonic.dart';
import 'mtf.dart';
import 'multi_ob_view.dart';
import 'chart_prefs.dart';
import 'hmtf/hmtf_engine.dart';
import 'hmtf/hmtf_feed.dart';
import 'hmtf/hmtf_overlay.dart';
import 'hmtf/hmtf_panel.dart';
import 'hmtf/hmtf_prefs.dart';
import 'hmtf/hmtf_types.dart';
import 'notifier.dart';
import 'position.dart';
import 'smcbt.dart';
import 'widget_sync.dart';
import 'indicators.dart';
import 'store.dart';
import 'theories.dart';
import 'ui.dart';

class AnalysisPage extends StatefulWidget {
  const AnalysisPage({super.key});
  @override
  State<AnalysisPage> createState() => AnalysisPageState();
}

class AnalysisPageState extends State<AnalysisPage> with WidgetsBindingObserver {
  final ctl = TextEditingController(text: 'XAUUSD');
  List<Candle> data = [];
  List<Signal> sigs = [];
  Indicators? ind;
  Reco? reco, recoS;
  bool short = false;
  String loadedCode = '';
  double loadedSwing = 0;
  Fund fund = Fund();
  List<double> sr = [];
  bool loading = false;
  String? err;
  String interval = '1d';
  int count = 120;
  double off = 0;
  int? cross;
  double? crossPrice; // harga crosshair bebas (null = harga close candle)
  String? crossTag; // level yang ditempel (mode Snap)
  bool crossSnap = false; // Snap ke level: opsional, default mati
  final PriceView _pv = PriceView(); // rentang y() + level dari PricePainter terakhir
  double chartW = 300;
  final Map<int, Offset> _ptrs = {};
  double _pinchDist = 0;
  bool pinching = false;
  // Navigasi grafik (hanya tampilan): viewport vertikal, mode Navigasi Bebas, dan keadaan awal gestur cubit.
  double vZoom = 1.0, vPan = 0.0;
  bool navFree = false;
  // HTF Trend Line (alat bantu visual; tidak masuk skor/sinyal). Default OFF = grafik identik dengan sebelumnya.
  bool tlH4 = true, tlH1 = true, tlM15 = false, tlDim = false; // default: mode H4 + H1
  late final HtfFeed _htf = HtfFeed((c, tf) async => closedOnly(await fetchCandles(c, range: rangeFor(tf), interval: tf), tf, c),
      structFetch: (c, tf) async => (await htfTrendFor(c, tf))?.trend); // struktur: fungsi yang sudah ada (cache 60 dtk), hanya dipanggil saat data HTF berubah

  List<String> _htfTfs() => [
        for (final tf in htfTfsFor(interval))
          if ((tf == '4h' && tlH4) || (tf == '60m' && tlH1) || (tf == '15m' && tlM15)) tf
      ];

  void _saveTl() => HtfPrefs.save(tlH4, tlH1, tlM15, dim: tlDim);

  void _tlMode(bool h4, bool h1, bool m15) {
    tlH4 = h4;
    tlH1 = h1;
    tlM15 = m15;
    _saveTl();
    _htfTick();
  }

  /// Selaraskan data HTF: tanpa timer sendiri; dipanggil dari jalur refresh yang sudah ada. Lewati saat aplikasi di background.
  void _htfTick() {
    final ls = WidgetsBinding.instance.lifecycleState;
    if (ls != null && ls != AppLifecycleState.resumed) return;
    final tfs = _htfTfs();
    if (tfs.isEmpty || loadedCode.isEmpty || data.isEmpty) return;
    final c = loadedCode;
    _htf.sync(c, tfs).then((ch) {
      if (ch && mounted && c == loadedCode) setState(() {});
    });
  }

  ({List<TrendLine> lines, HtfInsight insight, bool stale})? _htfMemo;
  String _htfKey = '';

  /// Garis yang digambar + ringkasan Tahap 4 (bias/tahapan/konfluensi), di-memo agar pan/zoom tidak menghitung ulang. Hanya tampilan.
  ({List<TrendLine> lines, HtfInsight insight, bool stale})? _htfView() {
    final tfs = _htfTfs();
    if (tfs.isEmpty || _htf.code != loadedCode) return null;
    final key = '${_htf.version}|${tfs.join(',')}|$tlDim|${data.length}|${data.isEmpty ? 0 : data.last.t.millisecondsSinceEpoch}|${identityHashCode(smc)}|${sr.length}';
    if (key == _htfKey && _htfMemo != null) return _htfMemo;
    final lines = _htf.display(tfs, showDim: tlDim);
    final ins = buildInsight(_htf, tfs, lines, smc: smc, sr: sr, refT: data.isEmpty ? null : data.last.t);
    _htfKey = key;
    return _htfMemo = (lines: lines, insight: ins, stale: _htf.anyStale(tfs));
  }

  PriceOverlay? _tlOverlayBase() {
    final v = _htfView();
    if (v == null || (v.lines.isEmpty && !v.stale)) return null;
    final d = data, iv = interval;
    final evs = [for (final e in v.insight.events) if (!v.insight.hidden.contains(e.line.id)) e];
    return (canvas, size, x, y, st, end) => paintTrendLines(canvas, size,
        lines: v.lines, d: d, iv: iv, st: st, end: end, x: x, y: y, stale: v.stale, occupied: placedLabelRects(), events: evs);
  }

  /// Lapisan grafik tambahan di slot overlay yang sama: Multi OB (bawah) + Trend Line HTF. Multi OB OFF => hanya Trend Line, APA ADANYA.
  PriceOverlay? _tlOverlay() => mobStack(mobStack(_mobOverlay(), _hmtfOverlay()), _tlOverlayBase());

  // Multi OB (visual saja; default OFF = overlay null, grafik identik). OB dari mesin existing pada candle TF sumber masing-masing.
  bool mobOn = false;
  String mobTf1 = '15m', mobTf2 = '5m';
  late final MobFeed _mob = MobFeed((c, tf) => fetchCandles(c, range: rangeFor(tf), interval: tf));
  ({List<MobOverlap> ov, String key})? _mobMemo;

  void _mobTick() {
    if (!mobOn || loadedCode.isEmpty || data.isEmpty) return;
    final ls = WidgetsBinding.instance.lifecycleState;
    if (ls != null && ls != AppLifecycleState.resumed) return;
    final c = loadedCode;
    _mob.sync(c, [mobTf1, mobTf2]).then((ch) {
      if (ch && mounted && c == loadedCode) setState(() {});
    });
  }

  List<MobOverlap> _mobOverlaps() {
    final s1 = _mob.source(mobTf1), s2 = _mob.source(mobTf2);
    final key = '${_mob.code}|${_mob.version}|$mobTf1|$mobTf2';
    if (_mobMemo != null && _mobMemo!.key == key) return _mobMemo!.ov;
    final ov = (s1 == null || s2 == null || mobTf1 == mobTf2) ? const <MobOverlap>[] : mobOverlaps(s1.zones, s2.zones);
    _mobMemo = (ov: ov, key: key);
    return ov;
  }

  PriceOverlay? _mobOverlay() {
    if (!mobOn || _mob.code != loadedCode || data.isEmpty) return null;
    return multiObOverlay(
        chart: data,
        z1: _mob.source(mobTf1)?.zones ?? const [],
        z2: _mob.source(mobTf2)?.zones ?? const [],
        overlaps: _mobOverlaps(),
        tf1: mobTf1,
        tf2: mobTf2);
  }

  // Hybrid MTF (observasi; default OFF = overlay null, grafik identik). Hanya MEMBACA analyzeSmc pada tiga TF preset; tidak memengaruhi analisis lain.
  // Urutan gambar: Multi OB (bawah) → Hybrid MTF → Trend Line HTF → AMD (atas).
  bool hmtfOn = false;
  HmtfPreset hmtfPreset = hmtfPreset1;
  HmtfParams hmtfParams = const HmtfParams();
  late final HmtfFeed _hm = HmtfFeed((c, tf) => fetchCandles(c, range: rangeFor(tf), interval: tf));
  ({HmtfResult r, String key})? _hmMemo;
  ({HmtfResult r, String id})? _hmLast; // hasil valid (tanpa stale) terakhir: sumber catatan historis saat data tertahan

  void _hmtfTick() {
    if (!hmtfOn || loadedCode.isEmpty || data.isEmpty) return;
    final ls = WidgetsBinding.instance.lifecycleState;
    if (ls != null && ls != AppLifecycleState.resumed) return;
    final c = loadedCode;
    final pr = hmtfPreset;
    _hm.sync(c, pr).then((ch) {
      if (!mounted || c != loadedCode || pr.id != hmtfPreset.id) return;
      if (ch) setState(() {});
      _hmtfSchedule(); // gagal (mis. batas laju penyedia data): coba lagi otomatis dengan jeda naik dan jumlah terbatas
    });
  }

  int _hmGen = 0; // token percobaan-ulang: menaikkan nilai membatalkan jadwal sebelumnya
  void _hmtfSchedule() {
    final gen = ++_hmGen;
    if (!hmtfOn || !mounted) return;
    final d = _hm.nextRetryIn(hmtfPreset);
    if (d == null) return;
    Future<void>.delayed(d + const Duration(seconds: 1), () {
      if (mounted && gen == _hmGen) _hmtfTick();
    });
    if (mounted) setState(() {}); // perbarui teks "percobaan ke-n"
  }

  /// Hasil engine untuk simbol/preset aktif; null bila data feed belum untuk simbol/preset ini.
  HmtfResult? _hmtfResult() {
    if (!hmtfOn || _hm.code != loadedCode || _hm.presetId != hmtfPreset.id) return null;
    final key = '${_hm.code}|${_hm.presetId}|${_hm.version}|${hmtfParams.sig}';
    if (_hmMemo != null && _hmMemo!.key == key) return _hmMemo!.r;
    final id = '${_hm.code}|${_hm.presetId}';
    var r = hmtfAnalyze(_hm.input(loadedCode, hmtfPreset, hmtfParams));
    if (r.dataStale) {
      r = r.withHistory(_hmLast?.id == id ? _hmLast!.r : null);
    } else if (r.state != HmtfState.waitingData) {
      _hmLast = (r: r, id: id);
    }
    _hmMemo = (r: r, key: key);
    return r;
  }

  PriceOverlay? _hmtfOverlay() {
    final r = _hmtfResult();
    if (r == null || r.active == null || data.isEmpty) return null;
    return hmtfOverlay(chart: data, setup: r.active!, preset: hmtfPreset);
  }

  Widget _hmtfPresetPick() => PopupMenuButton<String>(
      tooltip: 'Preset Hybrid MTF',
      initialValue: hmtfPreset.id,
      onSelected: (v) {
        setState(() {
          hmtfPreset = hmtfPresetById(v);
          _hmMemo = null;
        });
        HmtfPrefs.savePreset(hmtfPreset);
        _hmtfTick();
      },
      itemBuilder: (_) => [for (final p in hmtfPresets) PopupMenuItem(value: p.id, child: Text(p.name))],
      child: Chip(visualDensity: VisualDensity.compact, label: Text(hmtfPreset.name, style: const TextStyle(fontSize: 12, color: hmtfOrange))));

  Widget _mobPick(int n) {
    final cur = n == 1 ? mobTf1 : mobTf2;
    return PopupMenuButton<String>(
        tooltip: 'Timeframe OB $n',
        initialValue: cur,
        onSelected: (v) {
          setState(() => n == 1 ? mobTf1 = v : mobTf2 = v);
          _mobTick();
        },
        itemBuilder: (_) => [for (final e in tfList) PopupMenuItem(value: e[0], child: Text(e[1]))],
        child: Chip(
            visualDensity: VisualDensity.compact,
            label: Text('OB$n: ${tfLabel(cur)}', style: TextStyle(fontSize: 12, color: n == 1 ? mobTeal : mobBlue))));
  }

  void _mobHelp() => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
            title: const Text('Multi OB', style: TextStyle(fontSize: 16)),
            content: const SingleChildScrollView(
                child: Text('Hanya alat bantu visual, BUKAN sinyal dan tidak mengubah analisis, rekomendasi, entry, SL, atau TP.\n\n'
                    'Menampilkan Order Block dari dua timeframe pilihan (teal = OB1, biru = OB2) pada grafik aktif. Batas harga OB tidak diubah; kedua OB digambar terpisah.\n\n'
                    'Kuning = irisan harga dua OB SEARAH (bullish dengan bullish, bearish dengan bearish). OB berlawanan arah tidak dianggap confluence. Irisan tidak punya skor atau rating.')),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
          ));

  void _htfHelp() => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
            title: const Text('Trend Line HTF', style: TextStyle(fontSize: 16)),
            content: const SingleChildScrollView(
                child: Text(
                    'Hanya alat bantu baca grafik, BUKAN sinyal BUY/SELL dan tidak mengubah rekomendasi, entry, SL, atau TP.\n\n'
                    'BROKEN: candle HTF CLOSE menembus garis sesuai kriteria mesin.\n'
                    'WEAK: kualitas garis rendah.\n'
                    'Keduanya disembunyikan; aktifkan "BROKEN/WEAK" untuk menampilkannya redup (bila TF itu tidak punya garis sehat).\n\n'
                    'WICK PENETRATION: wick menembus garis tetapi close belum melewati garis (bukan breakout).\n'
                    'CLOSE BREAKOUT: close melewati garis. DISPLACEMENT: breakout dengan badan dan jarak besar terhadap ATR.\n'
                    'RETEST: harga kembali menguji garis setelah breakout. BERLANGSUNG = belum selesai, BERTAHAN = ditolak, GAGAL = close kembali ke sisi semula.\n'
                    'POTENTIAL FALSE BREAK: sempat close menembus lalu close kembali ke sisi semula dalam 3 candle HTF (observasi, bukan klaim sweep).\n\n'
                    'Penanda di grafik: lingkaran kosong = wick, belah ketupat = breakout, kotak = retest, cincin bersilang = potential false break.\n'
                    'Konfluensi = garis berada dekat (dalam 1 ATR grafik) zona/level yang sudah ada. Informasi saja.',
                    style: TextStyle(fontSize: 12.5))),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
          ));
  Offset _pinchP0 = Offset.zero, _pinchP1 = Offset.zero;
  int _pinchCount0 = 120;
  double _pinchOff0 = 0, _pinchZoom0 = 1.0, _pinchPan0 = 0.0;
  bool klasik = false; // mode Klasik: hanya MA5/MA20, Bollinger, ADX(+DI/−DI), RSI
  Set<int> maSel = {5, 10, 20, 50, 200}; // periode MA yang ditampilkan (disimpan di 'ui_ma')
  bool oConf = false; // Phase 1.7: lapisan observasi Confluence (default OFF)
  bool oAmd = false, amdHist = false; // AMD (Observasi) Tahap 4: murni tampilan, default OFF
  AmdView? _amdMemo;
  String _amdKey = '';
  final ShadowCache _shCache = ShadowCache();
  bool oMA = true, oBB = true, oSR = true, oSMC = true, oFib = false, oMoon = false;
  Smc? smc;
  Butterfly? bfly;
  BbResult? bbr;
  List<RsiDiv> rdv = [];
  SetupEval? evalSmc;
  Smc? smcAlt; // setup alternatif searah timeframe besar (bila setup utama BENTROK HTF)
  SetupEval? evalAlt;
  bool evalBusy = false;
  DateTime? lastEval;
  String? dayLimit;
  List<LockedPos> locked = [];
  MacroInfo? macro;
  List<LockedPos> otherPos = []; // posisi/rencana terkunci di instrumen lain
  final eqC = TextEditingController(text: '1000'), rkC = TextEditingController(text: '1');
  int flipN = 0;
  final hold = SmcHold();
  String? wgPin;
  String? loadedSrc; // sumber data pemuatan terakhir (untuk mencegah pencampuran Deriv/Yahoo)
  double chartH = 460; // tinggi grafik utama (dp), dipilih pengguna
  String? flipNote;
  bool pVol = true, pRSI = true, pMACD = true, pStoch = false, pADX = false, pAO = false;
  bool inWatch = false;
  Timer? _timer;
  bool autoOn = true, refreshing = false; // default: Auto-refresh LIVE aktif (forex)
  // Chart Mirror: grafik Analisis disalin ke jendela melayang (hanya data hasil Analisis yang dikirim; tanpa analisis ulang)
  String _cmSig = '';
  // Pemilik tunggal status jendela melayang (overlayOn), sesi Chart Mirror, listener, dan heartbeat.
  late final ChartMirrorController _cmc = ChartMirrorController(
    api: _PluginOverlayApi(),
    snapshot: _cmBuild,
    info: () => {
      // act = sumber data benar-benar masih memperbarui (bukan sekadar heartbeat berjalan)
      'act': mirrorSourceActive(
          autoOn: autoOn,
          fx: fx,
          resumed: _resumed,
          timerOn: _timer != null,
          luMs: lastUp?.millisecondsSinceEpoch,
          nowMs: DateTime.now().millisecondsSinceEpoch,
          sec: autoSec),
      'auto': autoOn && fx,
      'sec': autoSec,
      'lu': lastUp?.millisecondsSinceEpoch,
      'err': autoErr != null,
    },
    canMirror: () => fx,
    onChange: () {
      if (!mounted) return;
      _applyTimer(); // Chart Mirror dibuka/ditutup: timer ikut menyesuaikan (mis. ditutup saat di background -> berhenti)
      setState(() {});
    },
    say: (m) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    },
    afterShow: _syncOverlayRetries,
    beforeMirror: _cmPrepare,
  );
  bool get overlayOn => _cmc.overlayOn;
  set overlayOn(bool v) => _cmc.overlayOn = v;
  bool get chartMirror => _cmc.mirrorOn;
  int autoSec = 5; // default 5 detik
  DateTime? lastUp;
  String? autoErr;

  int get offset => off.round();
  /// Panel status Confluence di LUAR plot chart (tidak menimpa zona/candle). Hanya observasi.
  Widget _confPanel(ShadowView v) {
    final plan = confVizOf(v, data);
    Color cc(VizStage s) => s.bull ? const Color(0xFF80CBC4) : const Color(0xFFF48FB1);
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0x990B1220), borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.white12)),
      child: Wrap(spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (plan.stages.isEmpty)
          const Text('OBS: tidak ada skenario aktif', style: TextStyle(fontSize: 11, color: Colors.white60))
        else
          for (final s in plan.stages) Text('OBS ${s.text}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cc(s))),
        const Text('BUKAN SINYAL', style: TextStyle(fontSize: 9, color: Colors.white38, letterSpacing: 0.5)),
      ]),
    );
  }

  /// AMD (Observasi): hanya dihitung bila chip dinyalakan; memo per (kode, TF, candle selesai terakhir). Tidak memengaruhi apa pun selain gambar/panel.
  AmdView? _amdView() {
    if (!oAmd || data.length < 100) return null;
    final cl = closedOnly(data, interval, code);
    final key = '$code|$interval|${cl.length}|${cl.isEmpty ? 0 : cl.last.t.millisecondsSinceEpoch}';
    if (key != _amdKey) {
      _amdKey = key;
      _amdMemo = buildAmdView(cl, interval);
    }
    return _amdMemo;
  }

  /// Phase 1.7: ShadowView untuk overlay observasi. Nonaktif => null tanpa komputasi; di-cache per (kode, TF, candle terakhir, instans smc).
  ShadowView? _confShadow() {
    final sm = smc;
    if (!oConf || sm == null || data.length < 100) return null;
    final key = '$code|$interval|${data.length}|${data.last.t.millisecondsSinceEpoch}|${identityHashCode(sm)}';
    return _shCache.get(true, key, () => shadowAnalyze(closedOnly(data, interval, code), sm, iv: interval, now: DateTime.now()));
  }

  bool get fx => isForex(loadedCode);
  Reco? get cur => (fx && short) ? recoS : reco;

  @override
  void initState() {
    super.initState();
    overlayBus.prime(); // dengarkan stream plugin sekali di engine utama (single-subscription), dibagikan via broadcast
    WidgetSync.pinned().then((v) {
      if (mounted) setState(() => wgPin = v);
    });
    _loadChartToggles();
    HmtfPrefs.load().then((v) {
      if (mounted) setState(() {
        hmtfPreset = v.$1;
        hmtfParams = v.$2;
      });
    });
    SharedPreferences.getInstance().then((p) {
      final s = p.getString('ui_ma');
      if (s != null && mounted) {
        final m = s.split(',').map(int.tryParse).whereType<int>().where((e) => const [5, 10, 20, 50, 200].contains(e)).toSet();
        setState(() => maSel = m);
      }
    });
    HtfPrefs.load().then((v) {
      if (!mounted) return;
      setState(() {
        tlH4 = v.h4;
        tlH1 = v.h1;
        tlM15 = v.m15;
        tlDim = v.dim;
      });
      _htfTick();
    });
    SharedPreferences.getInstance().then((p) {
      final v = p.getDouble('ui_charth');
      if (v != null && mounted) setState(() => chartH = v.clamp(300, 760).toDouble());
    });
    SharedPreferences.getInstance().then((p) {
      final e = p.getString('rk_eq'), r = p.getString('rk_pct');
      if (e != null) eqC.text = e;
      if (r != null) rkC.text = r;
      if (mounted) setState(() {});
    });
    fetchMacro().then((m) {
      if (mounted && m != null) setState(() => macro = m);
    });
    Positions.all().then((l) {
      if (mounted) setState(() => otherPos = l.where((p) => !p.auto).toList());
    });
    OvOpts.load();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _hmGen++;
    _cmc.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _applyTimer(); // tidak membuat timer baru bila sudah ada (tanpa timer ganda)
      _cmc.sync?.announce(); // kembali aktif: kirim ulang FULL agar grafik melayang pulih ke LIVE
      _cmc.refresh(); // selaraskan status overlay bila ditutup selagi aplikasi di background
      if (autoOn && fx) refreshQuiet();
      _htfTick(); // kembali aktif: perbarui hanya bila candle HTF baru sudah close
      _mobTick();
      _hmtfTick();
    } else {
      _applyTimer(); // tetap hidup bila Chart Mirror terbuka; selain itu berhenti seperti semula
    }
  }

  bool get _resumed {
    final st = WidgetsBinding.instance.lifecycleState;
    // inactive = masih tampil tetapi tanpa fokus (mis. split layar saat MT5 dioperasikan): timer tetap jalan; berhenti hanya pada hidden/paused (background/layar mati)
    return st == null || st == AppLifecycleState.resumed || st == AppLifecycleState.inactive; // null = belum ada status platform (awal proses): anggap foreground
  }

  /// Peringatan tampilan: data tertinggal melebihi batas (max(30, 3×interval+10) detik) saat auto-update aktif.
  String _staleNote() {
    final lu = lastUp;
    if (!autoOn || !fx || lu == null) return '';
    final lim = math.max(30, 3 * autoSec + 10);
    return DateTime.now().difference(lu).inSeconds > lim ? ' • data tertinggal' : '';
  }

  bool get _wantTimer => keepRefreshTimer(autoOn: autoOn, fx: fx, resumed: _resumed, mirrorOn: _cmc.mirrorOn);

  /// Satu-satunya tempat timer dibuat/dihentikan secara otomatis: idempoten (tidak pernah menggandakan timer).
  void _applyTimer() {
    if (!_wantTimer) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(Duration(seconds: autoSec), (_) => refreshQuiet());
    }
  }

  void _setAuto(bool on) {
    setState(() => autoOn = on);
    _restartTimer();
    if (on) refreshQuiet();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    _applyTimer();
  }

  /// Refresh diam-diam (tanpa spinner), posisi geser/zoom grafik dipertahankan. Khusus forex.
  Future<void> refreshQuiet() async {
    if (refreshing || loading || data.isEmpty || !fx) return;
    refreshing = true;
    try {
      final c = loadedCode, iv = interval;
      final nd = await mergeRecent(data, c, iv, src: loadedSrc);
      if (nd == null) {
        // sumber data berganti (mis. Deriv gagal lalu Yahoo): jangan campur, pertahankan data lama
        if (loadedSrc == 'Yahoo' && dataSrc[c] == 'Deriv') {
          await load(); // Deriv pulih setelah data awal dari cadangan: muat ulang penuh
          return;
        }
        if (mounted) setState(() => autoErr = 'Deriv gagal sementara, data tertahan${derivLastErr.isEmpty ? '' : ' ($derivLastErr)'}');
        return;
      }
      if (!mounted || c != loadedCode || iv != interval || nd.length < 80) return;
      final i = Indicators(nd); // grafik: termasuk candle berjalan
      final ndc = closedOnly(nd, iv, c); // analisis: candle close saja
      final ic = Indicators(ndc);
      swingOverride = loadedSwing;
      final s = analyze(ndc, ic, Fund(), forex: true);
      final ns = hold.apply(analyzeSmc(ndc, live: nd.last.c)); // hanya forex (pembaruan langsung)
      flipNote = hold.note;
      final added = nd.length - data.length;
      setState(() {
        off = ChartViewport.afterData(off, added); // tetap di candle yang sama saat melihat riwayat
        data = nd;
        ind = i;
        sigs = s;
        reco = recommend(ndc, ic, s);
        recoS = recommendShort(ndc, ic, s);
        smc = ns;
        obBindN(ns, ndc.length);
        sr = srLevels(ic);
        lastUp = DateTime.now();
        autoErr = null;
      });
      _cmTick(); // kirim ke grafik melayang dari jalur refresh (build tidak berjalan di background)
      _zoneReco(c, iv, true, Fund());
      _ctx();
      _htfTick();
      _mobTick();
      _hmtfTick();
      runEval(); // murah: data timeframe lain di-cache 60 detik
      syncPos();
    } catch (_) {
      if (mounted) setState(() => autoErr = 'Gagal refresh (koneksi/limit data)');
    } finally {
      refreshing = false;
    }
  }

  // ---------------- Chart Mirror ----------------
  ChartView _cmView() => ChartView(
      count: count,
      off: off,
      cross: cross,
      oMA: oMA,
      oBB: oBB,
      oSR: oSR,
      oSMC: oSMC,
      oFib: oFib,
      oMoon: oMoon,
      klasik: klasik,
      maSel: Set<int>.of(maSel),
      zoneLabel: (fx && short) ? 'Zona jual' : 'Zona beli');

  ChartSnapshot? _cmBuild() {
    if (data.length < 30) return null;
    return ChartSnapshot(
        code: loadedCode,
        interval: interval,
        priceDec: priceDec,
        dataAt: DateTime.now().millisecondsSinceEpoch,
        candles: data,
        extras: ChartExtras(
            reco: cur,
            smc: smc,
            fib: (oFib && smc != null) ? fibPlanOf(closedOnly(data, interval, code), smc) : null,
            sr: sr),
        view: _cmView());
  }

  /// Dipanggil dari chartArea (setiap grafik digambar ulang): kirim DATA bila data/analisis berganti, selain itu VIEW bila tampilan berubah.
  void _cmTick() {
    final s = _cmc.sync;
    if (s == null || !_cmc.mirrorOn || data.length < 30) return;
    final l = data.last;
    final sig = '$loadedCode|$interval|${identityHashCode(data)}|${data.length}|${l.c}|${l.h}|${l.l}|${identityHashCode(smc)}|${identityHashCode(cur)}|$oFib|$oSMC';
    if (sig != _cmSig) {
      _cmSig = sig;
      final snap = _cmBuild();
      if (snap != null) s.pushData(snap);
    } else {
      s.pushView(_cmView());
    }
  }

  /// Ukuran jendela minimal untuk grafik (hanya bila pengguna memilih ukuran sangat kecil).
  Future<void> _cmPrepare() async {
    if (Settings.ovStep < 3) {
      if (mounted) setState(() => Settings.ovStep = 3);
      await Settings.save();
      try {
        await FlutterOverlayWindow.resizeOverlay(ovWidths[3], ovH(ovWidths[3]), true);
      } catch (_) {}
      _syncOverlay();
    }
  }

  Future<void> _syncOverlayRetries() async {
    for (final ms in [800, 1000, 1700]) {
      await Future.delayed(Duration(milliseconds: ms));
      if (!mounted || !overlayOn) return;
      await _syncOverlay();
    }
  }

  Future<void> toggleChartMirror() => _cmc.toggleMirror();

  Future<void> _syncOverlay() async {
    if (!overlayOn || !fx) return;
    try {
      await FlutterOverlayWindow.shareData('$loadedCode|$interval|$autoSec|${Settings.ovStep}|${OvOpts.cur.join(',')}');
    } catch (_) {}
  }

  Future<void> openOvOpts() async {
    await OvOpts.load();
    if (!mounted) return;
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(
            builder: (ctx, set) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const ListTile(
                        title: Text('Isi indikator melayang', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('Pilih informasi yang tampil. Makin banyak yang dipilih, jendela makin tinggi.')),
                    Flexible(
                      child: ListView(shrinkWrap: true, children: [
                        for (final e in OvOpts.names.entries)
                          CheckboxListTile(
                            dense: true,
                            title: Text(e.value),
                            value: OvOpts.cur.contains(e.key),
                            onChanged: (v) async {
                              if (v == true) {
                                OvOpts.cur.add(e.key);
                              } else {
                                OvOpts.cur.remove(e.key);
                              }
                              set(() {});
                              await OvOpts.save();
                              _syncOverlay();
                            },
                          ),
                      ]),
                    ),
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Row(children: [
                          Expanded(
                              child: OutlinedButton(
                                  onPressed: () async {
                                    OvOpts.cur
                                      ..clear()
                                      ..addAll(OvOpts.names.keys);
                                    set(() {});
                                    await OvOpts.save();
                                    _syncOverlay();
                                  },
                                  child: const Text('Pilih semua'))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: OutlinedButton(
                                  onPressed: () async {
                                    OvOpts.cur
                                      ..clear()
                                      ..addAll(OvOpts.defaults);
                                    set(() {});
                                    await OvOpts.save();
                                    _syncOverlay();
                                  },
                                  child: const Text('Bawaan'))),
                        ])),
                  ]),
                )));
  }

  Future<void> toggleOverlay() => _cmc.toggleOverlay();

  String get code => ctl.text.trim().toUpperCase().replaceAll('.JK', '');

  Future<void> loadCode(String c) async {
    ctl.text = c;
    await load();
  }

  /// Metode zona "TF zona gaya": kartu Rekomendasi & zona dihitung dari TF zona (mis. Intraday: H1), bukan TF analisis.
  ZoneCtx? zcB, zcS; // konteks zona beli/jual: searah TF besar, konfirmasi, bertumpuk SMC, segar

  Future<void> _ctx() async {
    try {
      final c = code, iv = interval;
      if (data.isEmpty) return;
      final ed = closedOnly(data, iv, c);
      final zd = await zoneCandles(c, iv);
      final zs = ZoneAlert.zones(c, zd ?? ed, zoneIvFor(iv) ?? iv, data);
      ZoneCtx? b, sl;
      for (final z in zs) {
        final x = await zoneContext(c, iv, z, zd ?? ed, ed);
        if (z.buy) {
          b = x;
        } else {
          sl = x;
        }
      }
      if (!mounted || c != code || iv != interval) return;
      setState(() {
        zcB = b;
        zcS = sl;
      });
    } catch (_) {}
  }

  bool zoneOk = false; // true bila rekomendasi di kartu benar-benar dihitung dari TF zona

  Future<void> _zoneReco(String c, String iv, bool isFx, Fund f) async {
    try {
      final zd = await zoneCandles(c, iv);
      if (!mounted || c != code || iv != interval) return;
      if (zd == null) {
        if (zoneIvFor(iv) != null) setState(() => zoneOk = false);
        return;
      }
      final zi = Indicators(zd);
      final keep = swingOverride;
      swingOverride = isFx ? autoSwing(zd) : 0;
      final zs = analyze(zd, zi, f, forex: isFx);
      final r1 = recommend(zd, zi, zs);
      final r2 = isFx ? recommendShort(zd, zi, zs) : null;
      swingOverride = keep;
      setState(() {
        reco = r1;
        recoS = r2;
        zoneOk = true;
      });
      _cmTick(); // rekomendasi zona berubah: dikirim juga saat di background
    } catch (_) {
      if (mounted && zoneIvFor(iv) != null) setState(() => zoneOk = false);
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      err = null;
    });
    try {
      final d = await fetchCandles(code, range: rangeFor(interval), interval: interval);
      loadedSrc = dataSrc[code];
      if (d.length < 80) throw Exception('Data terlalu sedikit');
      final isFx = isForex(code);
      final f = isFx ? Fund() : await Store.fund(code);
      final w = await Store.watch();
      final i = Indicators(d); // grafik: termasuk candle berjalan
      final dc = closedOnly(d, interval, code); // analisis: candle close saja
      final ic = Indicators(dc);
      final idxc = isFx ? null : await indexCandles(interval);
      loadedSwing = (isFx || isIntraday(interval)) ? autoSwing(dc) : 0;
      swingOverride = loadedSwing;
      final s = analyze(dc, ic, f, idx: idxc, forex: isFx);
      setState(() {
        data = d;
        ind = i;
        fund = f;
        sigs = s;
        reco = recommend(dc, ic, s);
        recoS = isFx ? recommendShort(dc, ic, s) : null;
        smc = analyzeSmc(dc, idx: !isFx, live: d.last.c);
        obBindN(smc, dc.length);
        smcAlt = null;
        evalAlt = null;
        hold
          ..reset()
          ..cur = smc;
        evalSmc = null;
        evalBusy = false;
        flipN = 0;
        flipNote = null;
        short = false;
        loadedCode = code;
        bfly = null;
        bbr = null;
        rdv = [];
        priceDec = decFor(code);
        sr = srLevels(ic);
        count = math.min(120, d.length);
        off = -(count * 0.15);
        cross = null;
        crossPrice = null;
        crossTag = null;
        vZoom = 1.0; // skala harga kembali otomatis untuk instrumen/timeframe baru
        vPan = 0.0;
        inWatch = w.contains(code);
        lastUp = DateTime.now();
        autoErr = null;
      });
      _zoneReco(code, interval, isFx, f);
      _ctx();
      _htfTick();
      _mobTick();
      _hmtfTick();
      _loadBfly(code, interval, dc, d);
    } catch (e) {
      setState(() => err = 'Gagal memuat: $e');
    }
    setState(() => loading = false);
    _restartTimer();
    _syncOverlay();
    runEval();
    syncPos();
    SharedPreferences.getInstance().then((p) {
      p.setString('last_code', loadedCode);
      p.setString('last_iv', interval);
    });
    if (data.isNotEmpty) {
      WidgetSync.push(loadedCode, interval, data, verdict: green0(), su: smc?.setup);
      Notifier.reschedule();
    }
  }

  /// Cek timeframe besar/kecil, skor, dan konteks pasar untuk setup SMC (butuh beberapa permintaan data).
  Future<void> pickWidget() async {
    final here = '$loadedCode|$interval';
    final pinnedHere = wgPin == here;
    final r = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  title: const Text('Instrumen di widget layar utama', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(wgPin == null ? 'Sekarang: mengikuti instrumen yang terakhir dibuka' : 'Sekarang: ${wgPin!.replaceAll('|', ' • ')}')),
              ListTile(
                  leading: const Icon(Icons.push_pin_outlined),
                  title: Text('Tetapkan $loadedCode • ${tfLabel(interval)} untuk widget'),
                  enabled: !pinnedHere,
                  onTap: () => Navigator.pop(ctx, 'pin')),
              ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Ikuti instrumen yang terakhir dibuka'),
                  enabled: wgPin != null,
                  onTap: () => Navigator.pop(ctx, 'follow')),
              ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Pilih isi widget'),
                  subtitle: const Text('Kode, harga, status, skor, rencana entry/SL/TP...'),
                  onTap: () => Navigator.pop(ctx, 'opts')),
            ])));
    if (r == 'opts') {
      final cur = await WidgetSync.opts();
      if (!mounted) return;
      final sel = {...cur};
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, setD) => AlertDialog(
                    title: const Text('Isi widget'),
                    content: SingleChildScrollView(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      for (final e in WidgetSync.optNames.entries)
                        CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: sel.contains(e.key),
                            title: Text(e.value),
                            onChanged: (v) => setD(() => v == true ? sel.add(e.key) : sel.remove(e.key))),
                      const Text('Widget menyesuaikan diri dalam ±1 menit.', style: TextStyle(fontSize: 11, color: Colors.white54)),
                    ])),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
                    ],
                  )));
      if (ok == true) {
        await WidgetSync.setOpts(WidgetSync.optNames.keys.where(sel.contains).toList());
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Isi widget disimpan. Tampil dalam ±1 menit.')));
      }
      return;
    }
    if (r == 'pin') {
      await WidgetSync.setPin(here);
      WidgetSync.push(loadedCode, interval, data, ev: isDeriv(loadedCode) ? null : evalSmc, verdict: green0(), su: smc?.setup);
      if (mounted) setState(() => wgPin = here);
    } else if (r == 'follow') {
      await WidgetSync.setPin(null);
      WidgetSync.push(loadedCode, interval, data, ev: isDeriv(loadedCode) ? null : evalSmc, verdict: green0(), su: smc?.setup);
      if (mounted) setState(() => wgPin = null);
    }
  }

  /// Vonis teori (BUY/SELL/NETRAL) untuk widget.
  String? green0() {
    if (sigs.isEmpty) return null;
    final t = sigs.where((s) => !s.fund).toList();
    if (t.isEmpty) return null;
    return verdictOf(t, fx);
  }

  Future<void> runEval() async {
    final sm = smc;
    if (sm == null || evalBusy || data.isEmpty) return;
    final c = loadedCode, iv = interval;
    evalBusy = true;
    if (mounted) setState(() {});
    try {
      dayLimit = await Journal.dailyLimit();
      final dcl = closedOnly(data, iv, c);
      final e = await evaluateSetup(c, iv, dcl, sm);
      if (e.status == 'SIAP' && sm.setup != null) await Positions.autoLog(c, iv, sm.setup!, e.score, e.feats);
      Smc? sa;
      SetupEval? ea;
      if (e.status == 'BENTROK HTF' && sm.trend != 0 && sm.setup != null) {
        sa = analyzeSmc(dcl, idx: !fx, force: -sm.trend, live: data.last.c);
        if (sa?.setup != null && sa!.setup!.buy != sm.setup!.buy) {
          ea = await evaluateSetup(c, iv, dcl, sa);
          if (ea.status == 'BENTROK HTF' || ea.status == 'TIDAK ADA SETUP') ea = null;
        }
        if (ea == null) sa = null;
      }
      if (mounted && c == loadedCode && iv == interval) {
        setState(() {
          evalSmc = e;
          smcAlt = sa;
          evalAlt = ea;
          lastEval = DateTime.now();
        });
        WidgetSync.push(c, iv, data, ev: isDeriv(c) ? null : e, verdict: green0(), su: smc?.setup);
      }
    } catch (_) {}
    evalBusy = false;
    if (mounted) setState(() {});
  }

  Future<void> toggleWatch() async {
    final w = await Store.watch();
    if (w.contains(code)) {
      w.remove(code);
    } else {
      w.add(code);
    }
    await Store.setWatch(w);
    setState(() => inWatch = w.contains(code));
  }

  Future<void> editFund() async {
    final keys = ['PER', 'PBV', 'ROE (%)', 'DER (x)', 'Dividend yield (%)', 'Pertumbuhan laba (%)'];
    final cs = [fund.per, fund.pbv, fund.roe, fund.der, fund.dy, fund.growth]
        .map((v) => TextEditingController(text: v == null ? '' : v.toString()))
        .toList();
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: Text('Fundamental $code'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (var k = 0; k < keys.length; k++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: cs[k],
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true, signed: true),
                        decoration: InputDecoration(
                            labelText: keys[k], isDense: true, border: const OutlineInputBorder()),
                      ),
                    ),
                  const Text('Isi dari laporan keuangan/situs data saham. Kosongkan jika tidak ada.',
                      style: TextStyle(fontSize: 11, color: Colors.white54)),
                ]),
              ),
              actions: [
                TextButton(
                    onPressed: () async {
                      final msg = ScaffoldMessenger.of(context);
                      try {
                        final af = await fetchFund(code);
                        String t(double? v) => v == null ? '' : v.toStringAsFixed(2);
                        cs[0].text = t(af.per);
                        cs[1].text = t(af.pbv);
                        cs[2].text = t(af.roe);
                        cs[3].text = t(af.der);
                        cs[4].text = t(af.dy);
                        cs[5].text = t(af.growth);
                        msg.showSnackBar(const SnackBar(
                            content: Text('Data diambil dari Yahoo Finance. Periksa lalu tekan Simpan.')));
                      } catch (e) {
                        msg.showSnackBar(SnackBar(content: Text('Gagal ambil otomatis: $e')));
                      }
                    },
                    child: const Text('Ambil otomatis')),
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
              ],
            ));
    if (ok != true) return;
    double? p(int k) => double.tryParse(cs[k].text.trim().replaceAll(',', '.'));
    final f = Fund(per: p(0), pbv: p(1), roe: p(2), der: p(3), dy: p(4), growth: p(5));
    await Store.setFund(code, f);
    await load();
  }

  void calc({SmcSetup? su}) {
    if (fx) {
      calcFx(su: su);
      return;
    }
    final r = reco;
    if (r == null) return;
    final eIdeal = su?.entry ?? r.ideal, eStop = su?.sl ?? r.stop, eT1 = su?.tp1 ?? r.t1;
    final cap = TextEditingController(text: Settings.capital.toStringAsFixed(0));
    final risk = TextEditingController(text: Settings.riskPct.toString());
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(builder: (ctx, set) {
              final c = double.tryParse(cap.text.trim()) ?? 0;
              final rk = double.tryParse(risk.text.trim().replaceAll(',', '.')) ?? 0;
              final ps = eIdeal - eStop;
              var lots = ps > 0 ? ((c * rk / 100) / ps / 100).floor() : 0;
              final maxLots = (c / (eIdeal * 100)).floor();
              if (lots > maxLots) lots = maxLots;
              final cost = lots * 100 * eIdeal;
              final loss = lots * 100 * ps;
              final gain = lots * 100 * (eT1 - eIdeal);
              return Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Kalkulator Posisi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(
                      controller: cap,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Modal (Rp)', border: OutlineInputBorder(), isDense: true),
                      onChanged: (_) => set(() {})),
                  const SizedBox(height: 8),
                  TextField(
                      controller: risk,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Risiko per transaksi (% modal)',
                          border: OutlineInputBorder(),
                          isDense: true),
                      onChanged: (_) => set(() {})),
                  const SizedBox(height: 12),
                  Text('Beli di ${f0(eIdeal)}, stop loss ${f0(eStop)}'),
                  Text('Jumlah: $lots lot (${lots * 100} lembar)',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Nilai beli: Rp ${rp(cost)}'),
                  Text('Rugi jika kena stop: Rp ${rp(loss)}'),
                  Text('Potensi untung di Target 1: Rp ${rp(gain)}'),
                  const SizedBox(height: 6),
                  const Text('1 lot = 100 lembar. Belum termasuk fee broker/pajak.',
                      style: TextStyle(fontSize: 11, color: Colors.white38)),
                ]),
              );
            }));
  }

  Future<void> calcFx({SmcSetup? su}) async {
    final r = cur;
    if (r == null) return;
    final entry = su?.entry ?? r.ideal, slP = su?.sl ?? r.stop, t1P = su?.tp1 ?? r.t1;
    final c = loadedCode;
    final usdQ = await usdPerQuote(c, r.price);
    if (!mounted) return;
    final pip = pipSize(c);
    final pipVal = pip * contractSize(c) * (usdQ ?? 0); // USD per pip per 1 lot
    final cap = TextEditingController(text: Settings.capitalUsd.toStringAsFixed(0));
    final risk = TextEditingController(text: Settings.riskPct.toString());
    final sh = su != null ? !su.buy : short;
    await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(builder: (ctx, set) {
              final cp = double.tryParse(cap.text.trim().replaceAll(',', '.')) ?? 0;
              final rk = double.tryParse(risk.text.trim().replaceAll(',', '.')) ?? 0;
              final stopPips = (entry - slP).abs() / pip;
              final t1Pips = (t1P - entry).abs() / pip;
              var lots = 0.0;
              if (pipVal > 0 && stopPips > 0) lots = ((cp * rk / 100) / (stopPips * pipVal) * 100).floor() / 100;
              return Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Kalkulator Lot Forex $c${su != null ? ' (setup SMC)' : ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(
                      controller: cap,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Modal (USD)', border: OutlineInputBorder(), isDense: true),
                      onChanged: (v) {
                        Settings.capitalUsd = double.tryParse(v.trim().replaceAll(',', '.')) ?? Settings.capitalUsd;
                        set(() {});
                      }),
                  const SizedBox(height: 8),
                  TextField(
                      controller: risk,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Risiko per transaksi (% modal)',
                          border: OutlineInputBorder(),
                          isDense: true),
                      onChanged: (_) => set(() {})),
                  const SizedBox(height: 12),
                  Text('${sh ? 'Jual (short)' : 'Beli (long)'} di ${f0(entry)}, stop ${f0(slP)} '
                      '(${stopPips.toStringAsFixed(1)} pip)'),
                  Text('Ukuran posisi: ${lots.toStringAsFixed(2)} lot',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (usdQ != null && pipVal > 0 && stopPips > 0 && cp > 0 && (cp * rk / 100) < 0.01 * stopPips * pipVal)
                    Text(
                        '⛔ Lot minimum 0,01 berisiko \$${(0.01 * stopPips * pipVal).toStringAsFixed(2)} '
                        '(${(0.01 * stopPips * pipVal / cp * 100).toStringAsFixed(1)}% modal), melebihi anggaran \$${(cp * rk / 100).toStringAsFixed(2)}. '
                        'Jangan ambil trade ini: pakai akun demo/cent atau modal lebih besar.',
                        style: const TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                  if (usdQ == null)
                    const Text('Kurs konversi ke USD tidak tersedia, nilai pip tidak bisa dihitung.',
                        style: TextStyle(color: Colors.redAccent, fontSize: 12))
                  else ...[
                    Text('Nilai 1 pip per 1 lot ≈ \$${pipVal.toStringAsFixed(2)}'),
                    Text('Rugi jika kena stop: \$${(lots * stopPips * pipVal).toStringAsFixed(2)}'),
                    Text('Potensi untung di Target 1: \$${(lots * t1Pips * pipVal).toStringAsFixed(2)}'),
                  ],
                  const SizedBox(height: 6),
                  const Text(
                      '1 lot = 100.000 unit (emas: 100 oz). Belum termasuk spread/komisi/swap. '
                      'Cek margin & leverage di broker; lot dibulatkan ke bawah 0,01.',
                      style: TextStyle(fontSize: 11, color: Colors.white38)),
                ]),
              );
            }));
    await Settings.save();
  }

  Future<void> openSettings() async {
    final cs = [
      (Settings.swing * 100).toStringAsFixed(1),
      Settings.stopAtr.toString(),
      Settings.zoneAtr.toString(),
      Settings.riskPct.toString(),
      Settings.capital.toStringAsFixed(0),
      Settings.spread.toString(),
    ].map((v) => TextEditingController(text: v)).toList();
    const labels = [
      'Ambang swing/zigzag (%)',
      'Pengali ATR untuk stop loss',
      'Lebar zona beli (± x ATR)',
      'Risiko per transaksi (% modal)',
      'Modal default (Rp)',
      'Spread broker (satuan harga, mis. emas 0.3)'
    ];
    var pick = Settings.fxSource;
    final tc = TextEditingController(text: Settings.tradeApp);
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: const Text('Pengaturan'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (var k = 0; k < labels.length; k++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: cs[k],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                            labelText: labels[k], isDense: true, border: const OutlineInputBorder()),
                      ),
                    ),
                  StatefulBuilder(
                      builder: (c, set) => DropdownButtonFormField<String>(
                          value: pick,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Sumber data forex & emas', isDense: true, border: OutlineInputBorder()),
                          items: const [
                            DropdownMenuItem(value: 'deriv', child: Text('Deriv (spot, hampir real-time) — disarankan')),
                            DropdownMenuItem(value: 'biquote', child: Text('Biquote (feed MT5, gratis; riwayat pendek)')),
                            DropdownMenuItem(value: 'yahoo', child: Text('Yahoo (futures, tertunda)')),
                          ],
                          onChanged: (v) => set(() => pick = v ?? pick))),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tc,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Aplikasi trading untuk pintasan (nama paket)',
                        helperText: 'Muncul sebagai ikon kecil di kiri atas indikator melayang. Kosongkan untuk menyembunyikan.',
                        helperMaxLines: 3,
                        isDense: true,
                        border: OutlineInputBorder()),
                  ),
                  Wrap(spacing: 6, children: [
                    for (final a in const [
                      ['MT5', 'net.metaquotes.metatrader5'],
                      ['MT4', 'net.metaquotes.metatrader4'],
                      ['Deriv', 'com.deriv.app'],
                      ['cTrader', 'com.spotware.ct'],
                    ])
                      ActionChip(label: Text(a[0], style: const TextStyle(fontSize: 12)), onPressed: () => tc.text = a[1]),
                  ]),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
              ],
            ));
    if (ok != true) return;
    Settings.fxSource = pick;
    Settings.tradeApp = tc.text.trim();
    double g(int k, double def) => double.tryParse(cs[k].text.trim().replaceAll(',', '.')) ?? def;
    Settings.swing = (g(0, 5) / 100).clamp(0.02, 0.2).toDouble();
    Settings.stopAtr = g(1, 1).clamp(0.5, 5.0).toDouble();
    Settings.zoneAtr = g(2, 0.5).clamp(0.1, 3.0).toDouble();
    Settings.riskPct = g(3, 1).clamp(0.1, 10.0).toDouble();
    Settings.capital = g(4, 10000000);
    Settings.spread = g(5, 0).clamp(0.0, 1000.0).toDouble();
    await Settings.save();
    await load();
  }

  Future<void> addPortfolio() async {
    final r = reco;
    if (r == null) return;
    final lot = TextEditingController(text: '1');
    final avg = TextEditingController(text: f0(r.price));
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: Text('Tambah $code ke portofolio'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: lot,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Jumlah lot', isDense: true, border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: avg,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Harga beli per lembar', isDense: true, border: OutlineInputBorder())),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tambah')),
              ],
            ));
    if (ok != true) return;
    final l = int.tryParse(lot.text.trim());
    final a = double.tryParse(avg.text.trim().replaceAll(',', '.'));
    if (l == null || l <= 0 || a == null || a <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Input tidak valid')));
      }
      return;
    }
    final hs = await Store.holdings();
    final k = hs.indexWhere((h) => h.code == code);
    if (k >= 0) {
      final h = hs[k];
      final tl = h.lots + l;
      hs[k] = Holding(code, tl, (h.avg * h.lots + a * l) / tl);
    } else {
      hs.add(Holding(code, l, a));
    }
    await Store.setHoldings(hs);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ditambahkan ke portofolio')));
    }
  }

  void runBacktest() {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => FutureBuilder<BtResult>(
              future: backtestAsync(data.length > 1200 ? data.sublist(data.length - 1200) : data, forex: fx),
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Menjalankan backtest...'),
                      ]));
                }
                final b = snap.data!;
                if (b.note.isNotEmpty) return Padding(padding: const EdgeInsets.all(24), child: Text(b.note));
                final win = b.trades == 0 ? 0 : b.wins / b.trades * 100;
                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Backtest $code', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      Text('Transaksi: ${b.trades}  •  Menang: ${win.toStringAsFixed(0)}%'),
                      Text('Total return strategi: ${b.total.toStringAsFixed(1)}%'),
                      Text('Buy & hold periode sama: ${b.bh.toStringAsFixed(1)}%'),
                      Text('Max drawdown: ${b.maxDd.toStringAsFixed(1)}%'),
                      const SizedBox(height: 8),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Text(b.log.reversed.take(15).join('\n'),
                              style: const TextStyle(fontSize: 11, color: Colors.white70)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                          'Aturan: beli saat ≥60% teori teknikal hijau, jual saat <35%, stop 2 ATR, target 3 ATR, maks 40 candle, fee ${fx ? '0,02' : '0,4'}%. '
                          'Hasil historis tidak menjamin masa depan.',
                          style: TextStyle(fontSize: 11, color: Colors.white38)),
                    ]),
                  ),
                );
              },
            ));
  }

  void copySummary() {
    final r = cur;
    if (r == null) return;
    final tf = tfLabel(interval);
    final b = StringBuffer();
    b.writeln('$code ($tf)${fx ? (short ? ' - SELL' : ' - BUY') : ''}');
    b.writeln('Harga: ${f0(r.price)}');
    b.writeln('Skor: ${r.score}/${r.total} hijau');
    b.writeln(r.verdict);
    b.writeln('${fx && short ? 'Zona jual' : 'Zona beli'}: ${f0(r.buyLow)} - ${f0(r.buyHigh)} (ideal ${f0(r.ideal)})');
    b.writeln('Stop: ${f0(r.stop)} | T1: ${f0(r.t1)} | T2: ${f0(r.t2)}');
    for (final s in sigs) {
      b.writeln('${s.ok ? '🟢' : '🔴'} ${s.name}');
    }
    Clipboard.setData(ClipboardData(text: b.toString()));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ringkasan disalin')));
  }

  Widget chip(Signal s) {
    final col = s.ok ? Colors.greenAccent : Colors.redAccent;
    return GestureDetector(
      onTap: () => showDialog(
          context: context,
          builder: (_) => AlertDialog(
                title: Text(s.name, style: TextStyle(color: col)),
                content: Text(s.note),
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
              )),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: col.withOpacity(0.15),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: col)),
        child: Text(s.name, style: TextStyle(color: col, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget fc(String t, bool v, void Function(bool) f) => FilterChip(
      label: Text(t, style: const TextStyle(fontSize: 12)),
      selected: v,
      visualDensity: VisualDensity.compact,
      onSelected: (x) => setState(() => f(x)));

  /// Pilihan indikator/overlay grafik yang diingat saat aplikasi dibuka kembali (lihat ChartPrefs).
  Map<String, bool> _chartToggles() => {
        'oMA': oMA, 'oBB': oBB, 'oSR': oSR, 'oSMC': oSMC, 'oFib': oFib, 'oMoon': oMoon,
        'pVol': pVol, 'pRSI': pRSI, 'pMACD': pMACD, 'pStoch': pStoch, 'pADX': pADX, 'pAO': pAO,
        'klasik': klasik, 'oConf': oConf, 'mobOn': mobOn, 'hmtfOn': hmtfOn, 'navFree': navFree, 'crossSnap': crossSnap,
      };
  bool _chartPrefsReady = false; // simpan baru boleh setelah pilihan lama dibaca (agar default tidak menimpa pilihan tersimpan)
  String _chartPrefsSig = '';
  /// Dipanggil dari setState: menyimpan hanya bila pilihan benar-benar berubah (murah: perbandingan teks).
  void _saveChartToggles() {
    if (!_chartPrefsReady) return;
    final s = ChartPrefs.encode(_chartToggles());
    if (s == _chartPrefsSig) return;
    _chartPrefsSig = s;
    ChartPrefs.save(_chartToggles());
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _saveChartToggles();
  }

  void _loadChartToggles() {
    ChartPrefs.load(_chartToggles().keys).then((m) {
      if (!mounted) return;
      if (m.isEmpty) {
        _chartPrefsReady = true;
        _chartPrefsSig = ChartPrefs.encode(_chartToggles());
        return;
      }
      setState(() {
        oMA = m['oMA'] ?? oMA;
        oBB = m['oBB'] ?? oBB;
        oSR = m['oSR'] ?? oSR;
        oSMC = m['oSMC'] ?? oSMC;
        oFib = m['oFib'] ?? oFib;
        oMoon = m['oMoon'] ?? oMoon;
        pVol = m['pVol'] ?? pVol;
        pRSI = m['pRSI'] ?? pRSI;
        pMACD = m['pMACD'] ?? pMACD;
        pStoch = m['pStoch'] ?? pStoch;
        pADX = m['pADX'] ?? pADX;
        pAO = m['pAO'] ?? pAO;
        klasik = m['klasik'] ?? klasik;
        oConf = m['oConf'] ?? oConf;
        mobOn = m['mobOn'] ?? mobOn;
        hmtfOn = m['hmtfOn'] ?? hmtfOn;
        navFree = m['navFree'] ?? navFree;
        crossSnap = m['crossSnap'] ?? crossSnap;
      });
      _chartPrefsReady = true;
      _chartPrefsSig = ChartPrefs.encode(_chartToggles());
      if (mobOn) _mobTick(); // data mungkin sudah termuat sebelum preferensi terbaca
      if (hmtfOn) _hmtfTick();
    });
  }

  Future<void> syncPos() async {
    if (data.isEmpty) return;
    final c = loadedCode, iv = interval;
    try {
      final ch = await Positions.sync(c, iv, data);
      final all = await Positions.all();
      if (!mounted || c != loadedCode) return;
      setState(() {
        locked = all.where((p) => p.code == c && !p.auto).toList();
        otherPos = all.where((p) => !p.auto).toList();
      });
      for (final p in ch) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            duration: const Duration(seconds: 6), content: Text('${p.code} ${p.buy ? 'BUY' : 'SELL'}: ${p.status}. ${Positions.msg(p)}')));
      }
    } catch (_) {}
  }

  Future<void> lockSetup(SmcSetup su) async {
    if (dayLimit != null) {
      final go = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
                title: const Text('Batas rugi harian tercapai'),
                content: Text('$dayLimit\nTetap kunci setup ini?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tetap kunci')),
                ],
              ));
      if (go != true) return;
    }
    await Positions.add(LockedPos.fromSetup(loadedCode, interval, su));
    await Notifier.requestPermission();
    await Notifier.reschedule();
    await syncPos();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Setup dikunci. Rencana entry/SL/TP tidak akan berubah mengikuti rekomendasi baru.')));
    }
  }

  Future<void> closeAndLog(LockedPos p) async {
    final canLog = p.status == 'AKTIF' || p.status == 'TP1' || p.status == 'SL';
    double? r = p.closeR;
    if (canLog && r == null && p.iv == interval && data.isNotEmpty) r = liveR(p, data.last.c);
    if (canLog && r != null) {
      final rr = r;
      final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
                title: const Text('Catat ke jurnal'),
                content: Text('${p.code} ${p.buy ? 'BUY' : 'SELL'} hasil ${rr >= 0 ? '+' : ''}${rr.toStringAsFixed(2)}R. Tutup rencana dan catat?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Catat')),
                ],
              ));
      if (ok != true) return;
      final all = await Journal.all();
      final now = DateTime.now().millisecondsSinceEpoch;
      all.add(JEntry(now, now, p.code, p.buy, p.entry, p.sl, p.tp1, 0, 0, rr, 'Setup SMC terkunci (${p.status})'));
      await Journal.save(all);
      dayLimit = await Journal.dailyLimit();
    }
    await Positions.remove(p.id);
    await syncPos();
  }

  List<Widget> lockedCards() {
    final out = <Widget>[];
    for (final p in locked) {
      if (p.code != loadedCode) continue;
      String f(double v) => v.toStringAsFixed(decFor(p.code));
      final same = p.iv == interval && data.isNotEmpty;
      final price = same ? data.last.c : p.entry;
      final live = liveR(p, price);
      final col = p.status == 'TP1'
          ? Colors.greenAccent
          : (p.status == 'SL' || p.status == 'BATAL' ? Colors.redAccent : Colors.cyanAccent);
      final ws = same ? posWarnings(p, smc, data) : <String>[];
      const small = TextStyle(fontSize: 12, color: Colors.white70);
      out.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.lock, size: 16),
                const SizedBox(width: 6),
                Expanded(
                    child: Text('Posisi terkunci: ${p.buy ? 'BUY' : 'SELL'} ${p.code} ${tfLabel(p.iv)}',
                        style: const TextStyle(fontWeight: FontWeight.bold))),
                Text(p.status, style: TextStyle(fontWeight: FontWeight.bold, color: col)),
              ]),
              const SizedBox(height: 4),
              Text('Entry ${f(p.entry)} • SL ${f(p.sl)} • TP1 ${f(p.tp1)} • TP2 ${f(p.tp2)}', style: const TextStyle(fontSize: 13)),
              if (p.status == 'MENUNGGU')
                const Text('Menunggu harga menyentuh entry (limit order). Batal otomatis bila TP1 tercapai tanpa menyentuh entry.', style: small),
              if (p.status == 'AKTIF' && same)
                Text(
                    'Berjalan: ${live >= 0 ? '+' : ''}${live.toStringAsFixed(2)}R (harga ${f(price)}) • ke SL ${f((price - p.sl).abs())} • ke TP1 ${f((p.tp1 - price).abs())}',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: live >= 0 ? Colors.greenAccent : Colors.redAccent)),
              if (p.closeR != null)
                Text('Hasil: ${p.closeR! >= 0 ? '+' : ''}${p.closeR!.toStringAsFixed(2)}R', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              if (!same) Text('Dikunci di timeframe ${tfLabel(p.iv)}. Buka timeframe itu untuk memantau live.', style: small),
              for (final w in ws) Text('⚠ $w', style: const TextStyle(fontSize: 12, color: Colors.amber)),
              const SizedBox(height: 4),
              const Text(
                  'Rekomendasi baru tidak mengubah rencana ini. Pantauan latar belakang ±15 menit; pasang SL/TP sungguhan di broker.',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: () async {
                  await Positions.remove(p.id);
                  await syncPos();
                }, child: const Text('Hapus')),
                if (p.status != 'MENUNGGU' && p.status != 'BATAL')
                  FilledButton.tonal(onPressed: () => closeAndLog(p), child: const Text('Tutup & catat ke jurnal')),
              ]),
            ]),
          ),
        ),
      ));
    }
    return out;
  }

  List<Widget> evalWidgets() {
    final e = evalSmc;
    final lim = dayLimit == null
        ? <Widget>[]
        : <Widget>[
            Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                child: Text('⛔ BATAS RUGI HARIAN: $dayLimit', style: const TextStyle(fontSize: 13, color: Colors.redAccent, fontWeight: FontWeight.bold)))
          ];
    final flip = flipNote == null
        ? <Widget>[]
        : <Widget>[Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('⚠ $flipNote', style: const TextStyle(fontSize: 12, color: Colors.amber)))];
    if (e == null) {
      return [
        ...lim,
        ...flip,
        if (evalBusy) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Memeriksa timeframe lain...', style: TextStyle(fontSize: 12, color: Colors.white54))),
      ];
    }
    final stCol = e.status == 'SIAP'
        ? Colors.greenAccent
        : (e.status == 'BENTROK HTF' || e.status == 'PASAR TUTUP' ? Colors.redAccent : Colors.amber);
    const small = TextStyle(fontSize: 12, color: Colors.white70);
    final adv = switch (e.status) {
      'SIAP' => 'Kondisi mendukung. Jika kamu mau entry: pakai SL, hitung lot dari risiko ≤ 1%, dan jangan geser SL.',
      'MENUNGGU ZONA' => 'JANGAN entry dulu. Tunggu harga menyentuh zona entry. Pasang alert atau biarkan indikator melayang yang memantau.',
      'TUNGGU KONFIRMASI' => 'Harga sudah di zona tapi belum ada konfirmasi di timeframe kecil. Tunggu dulu, jangan buru-buru.',
      'BENTROK HTF' => 'Arah timeframe besar berlawanan dengan setup. Peluang gagalnya lebih tinggi; lebih aman dilewati.',
      'TAHAN: BERITA' => 'Ada berita besar sebentar lagi/baru rilis. Harga bisa loncat liar; tunggu 15–30 menit setelah rilis.',
      'PASAR TUTUP' => 'Pasar tutup/sepi. Tidak ada yang perlu dilakukan.',
      _ => 'Belum ada setup yang jelas. Tidak entry juga keputusan yang sah.',
    };
    return [
      ...lim,
      ...flip,
      Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: stCol.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
          child: Text('Apa yang sebaiknya dilakukan? $adv', style: TextStyle(fontSize: 12.5, color: stCol, fontWeight: FontWeight.bold))),
      Row(children: [
        Text('Status: ', style: const TextStyle(fontSize: 13)),
        Text(e.status, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: stCol)),
        const Spacer(),
        IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Perbarui timeframe lain',
            onPressed: evalBusy ? null : runEval,
            icon: const Icon(Icons.refresh, size: 18)),
      ]),
      if (e.score != null) ...[
        LinearProgressIndicator(value: e.score! / 100, minHeight: 6, color: stCol),
        const SizedBox(height: 4),
        Text('Skor kualitas setup: ${e.score}/100 (${e.label})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        Text(e.parts.join(' • '), style: const TextStyle(fontSize: 11, color: Colors.white54)),
      ],
      if (e.htf.isNotEmpty) Text('Timeframe besar: ${e.htf.map((h) => h.name).join(' • ')}', style: small),
      if (e.ltfIv != null && e.ltfOk != null)
        Text('Konfirmasi ${tfLabel(e.ltfIv!)}: ${e.ltfOk! ? 'CHoCH/MSS searah sudah muncul ✓' : 'belum ada CHoCH/MSS searah'}', style: small),
      for (final n in e.notes) Text('⚠ $n', style: const TextStyle(fontSize: 12, color: Colors.amber)),
      if (e.checks.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          dense: true,
          title: Text('Checklist pra-transaksi (${e.checks.where((x) => x.ok == true).length}/${e.checks.length} terpenuhi)',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          children: [
            for (final x in e.checks)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${x.ok == null ? '❔' : (x.ok! ? '✅' : '❌')} ${x.name}: ${x.detail}',
                      style: const TextStyle(fontSize: 12, color: Colors.white70)),
                ),
              ),
            const Align(
                alignment: Alignment.centerLeft,
                child: Text('Jika ada ❌ penting, lewatkan trade. ❔ = cek manual di broker.',
                    style: TextStyle(fontSize: 11, color: Colors.white38))),
          ],
        ),
      const SizedBox(height: 8),
    ];
  }

  void runSmcBacktest() {
    final d = data.length > 1500 ? data.sublist(data.length - 1500) : data;
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => FutureBuilder<SmcBtResult>(
              future: backtestSmc(d, allowSell: fx, spread: Settings.spread),
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Menguji setup SMC pada data historis...'),
                      ]));
                }
                final b = snap.data!;
                if (b.note.isNotEmpty) return Padding(padding: const EdgeInsets.all(24), child: Text(b.note));
                String line(String t, BtStat x) => x.n == 0
                    ? '$t: belum ada transaksi'
                    : '$t: ${x.n} transaksi • menang ${x.winRate.toStringAsFixed(0)}% • rata-rata ${x.avgR.toStringAsFixed(2)}R • total ${x.sumR.toStringAsFixed(1)}R • drawdown ${x.dd.toStringAsFixed(1)}R';
                final a = b.all;
                // pembanding "harga acak": peluang TP1 tercapai lebih dulu dari SL = 1/(1+RR) tanpa keunggulan apa pun
                final rs = b.trades.where((t) => t.kind != 2).toList();
                var expW = 0.0, varS = 0.0, tpW = 0;
                for (final t in rs) {
                  final p = 1 / (1 + t.rr);
                  expW += p;
                  varS += p * (1 - p);
                  if (t.kind == 1) tpW++;
                }
                final z = varS > 0 ? (tpW - expW) / math.sqrt(varS) : 0.0;
                final kzOn = hasFxSessions(loadedCode) && isIntraday(interval);
                final sIn = BtStat(), sOut = BtStat();
                for (final t in b.trades) {
                  ((t.hour >= 7 && t.hour < 10) || (t.hour >= 12 && t.hour < 15) ? sIn : sOut).add(t.net);
                }
                final verdict = a.n < 30
                    ? 'Sampel masih sedikit (<30 transaksi), hasil belum bisa dipercaya.'
                    : (rs.length >= 30 && z >= 2 && a.avgR > 0.1
                        ? 'Ada indikasi keunggulan: menang lebih sering dari harga acak dan rata-rata positif. Tetap uji di akun demo.'
                        : (a.avgR > 0
                            ? 'Rata-rata positif tapi belum berbeda nyata dari harga acak: bisa jadi kebetulan, dan spread/komisi mudah menghapusnya.'
                            : 'Tidak ada bukti keunggulan: hasil sama atau lebih buruk dari harga acak. Jangan dipakai untuk uang nyata.'));
                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Backtest setup SMC $loadedCode (${tfLabel(interval)})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      Text('Setup muncul ${b.setups} kali: terisi ${b.filled}, tidak tersentuh ${b.unfilled}, habis waktu ${b.timeouts}'),
                      const SizedBox(height: 4),
                      Text(line('Semua setup', a)),
                      Text(line('Hanya searah struktur', b.aligned)),
                      const SizedBox(height: 6),
                      Text(
                          'Kena TP1: $tpW dari ${rs.length} transaksi selesai. Jika harga acak murni dengan RR yang sama, diharapkan ±${expW.toStringAsFixed(1)} '
                          '(selisih ${z >= 0 ? '+' : ''}${z.toStringAsFixed(1)}σ; di bawah 2σ dianggap belum berbeda dari acak).',
                          style: const TextStyle(fontSize: 13)),
                      for (final rf in const ['OB', 'FVG', 'IFVG'])
                        if (b.trades.any((t) => t.ref == rf))
                          Text(line('Zona $rf', () {
                            final bs = BtStat();
                            for (final t in b.trades.where((t) => t.ref == rf)) {
                              bs.add(t.net);
                            }
                            return bs;
                          }())),
                      if (kzOn) ...[
                        Text(line('Jam London/NY (07-10 & 12-15 GMT)', sIn)),
                        Text(line('Di luar jam tersebut', sOut)),
                      ],
                      const SizedBox(height: 8),
                      Text(verdict, style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                          '1R = jarak entry ke SL (rugi 1R, untung sesuai RR ke TP1). Candle yang menyentuh SL dan TP bersamaan dianggap kena SL. '
                          '${Settings.spread > 0 ? 'Hasil sudah dikurangi spread ${Settings.spread} per transaksi. ' : 'Spread belum diisi (Pengaturan), jadi hasil terlalu optimis. '}Setiap setup dihitung hanya dari data sebelum candle itu.',
                          style: TextStyle(fontSize: 11, color: Colors.white38)),
                    ]),
                  ),
                );
              },
            ));
  }

  /// Daftar instrumen dalam dropdown yang dikelompokkan.
  Widget instrumentPicker() {
    final names = {for (final e in derivSymbols) e[0]: e[1]};
    final groups = <List<Object>>[
      ['Forex mayor', ['EURUSD', 'GBPUSD', 'USDJPY', 'AUDUSD', 'USDCAD', 'USDCHF', 'NZDUSD']],
      ['Forex silang & lainnya', ['EURJPY', 'GBPJPY', 'EURGBP', 'AUDJPY', 'USDIDR']],
      ['Emas & perak', ['XAUUSD', 'XAGUSD']],
      ['Kripto (Deriv)', ['BTCUSD']],
      ['Deriv Volatility', [for (final e in derivSymbols) if (e[0].startsWith('R_') || e[0].startsWith('1HZ')) e[0]]],
      ['Deriv Boom', [for (final e in derivSymbols) if (e[0].startsWith('BOOM')) e[0]]],
      ['Deriv Crash', [for (final e in derivSymbols) if (e[0].startsWith('CRASH')) e[0]]],
      ['Saham IDX populer', popular],
    ];
    final items = <DropdownMenuItem<String>>[];
    final shortLbl = <String, String>{};
    for (final g in groups) {
      items.add(DropdownMenuItem<String>(
          enabled: false,
          value: '#${g[0]}',
          child: Text((g[0] as String).toUpperCase(),
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.tealAccent, letterSpacing: 0.6))));
      for (final c in g[1] as List) {
        final code = c as String;
        if (shortLbl.containsKey(code)) continue;
        shortLbl[code] = names[code] == null ? code : '$code · ${names[code]}';
        items.add(DropdownMenuItem<String>(value: code, child: Padding(padding: const EdgeInsets.only(left: 8), child: Text(shortLbl[code]!))));
      }
    }
    final cur = shortLbl.containsKey(loadedCode) ? loadedCode : null;
    return DropdownButtonFormField<String>(
        value: cur,
        isExpanded: true,
        isDense: true,
        menuMaxHeight: 440,
        hint: const Text('Pilih instrumen (atau ketik kode di atas)'),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.list_alt, size: 20), isDense: true),
        items: items,
        selectedItemBuilder: (_) => [for (final it in items) Text(shortLbl[it.value] ?? '', overflow: TextOverflow.ellipsis)],
        onChanged: (v) {
          if (v != null && !v.startsWith('#')) loadCode(v);
        });
  }

  Widget bcCard() {
    final boom = isBoom(loadedCode), nom = bcNominal(loadedCode);
    final b = analyzeBc(loadedCode, data);
    const st = TextStyle(fontSize: 13, color: Colors.white70);
    final tfMin = {'1m': 1, '5m': 5, '15m': 15, '30m': 30, '60m': 60, '4h': 240, '1d': 1440}[interval] ?? 1;
    final nomMin = nom * 2 / 60; // 1 tick ≈ 2 detik
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${boom ? 'Boom' : 'Crash'} $nom', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Text(
          boom
              ? 'Harga turun pelan-pelan, sesekali melonjak NAIK tajam (spike).'
              : 'Harga naik pelan-pelan, sesekali jatuh TURUN tajam (spike).',
          style: st),
      Text('Rata-rata 1 spike tiap $nom tick (≈ ${nomMin.toStringAsFixed(0)} menit, 1 tick ≈ 2 detik). Waktunya acak.', style: st),
      const SizedBox(height: 8),
      if (b == null)
        const Text('Data belum cukup.', style: st)
      else ...[
        Text(
            b.spikes == 0
                ? 'Tidak ada spike terdeteksi di ${data.length} candle ${tfLabel(interval)} ini. Coba timeframe lebih kecil atau data lebih panjang.'
                : 'Spike terdeteksi: ${b.spikes}x di ${data.length} candle. Terakhir ${b.sinceLast} candle (≈ ${b.sinceLast * tfMin} menit) lalu.',
            style: st),
        if (b.spikes > 1)
          Text('Jarak rata-rata antar spike ${b.avgGap.toStringAsFixed(0)} candle, terpanjang ${b.maxGap.toStringAsFixed(0)} candle.', style: st),
        if (b.spikes > 0)
          Text(
              'Spike terbesar ${b.biggest.toStringAsFixed(priceDec)} poin ≈ ${(b.biggest / (b.medRange <= 0 ? 1 : b.medRange)).toStringAsFixed(0)}x candle biasa. '
              'Arah melawan spike ini yang paling mudah terhapus.',
              style: st),
      ],
      const SizedBox(height: 8),
      Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.amber.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
          child: const Text(
              'Peringatan: spike BENAR-BENAR acak dan tidak punya ingatan. Spike yang "sudah lama tidak muncul" bukan berarti segera muncul '
              '(gambler\'s fallacy). Analisis SMC/teknikal tidak bisa memprediksinya, dan instrumen ini tidak dihitung di Uji maju. '
              'Risiko utama: spike melompati stop loss. Pakai lot sangat kecil (risiko ≤ 0,5% modal) dan jangan menambah posisi saat rugi.',
              style: TextStyle(fontSize: 12, color: Colors.amber))),
    ]);
  }

  void _loadBfly(String code, String iv, List<Candle> d, List<Candle> full) {
    try {
      final r = detectBb(full, gold: code.startsWith('XAU')); // Bollinger menilai sendiri candle berjalan vs close
      final rd = rsiDivergences(d);
      Future.microtask(() {
        if (mounted && loadedCode == code) {
          setState(() {
            bbr = r;
            rdv = rd;
          });
        }
      });
    } catch (_) {}
    Bfly.find(code, iv, d).then((b) {
      if (!mounted || loadedCode != code) return;
      setState(() => bfly = b);
    }).catchError((_) {});
  }

  Widget bbCard() {
    final r = bbr;
    String f(double x) => x.toStringAsFixed(priceDec);
    if (r == null) {
      return const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Data belum cukup untuk Bollinger Band (butuh minimal 150 candle).', style: TextStyle(fontSize: 12, color: Colors.white70)));
    }
    final rows = <Widget>[
      Text('BB ${r.state}${r.flatLen > 0 ? ' • sideways ${r.flatLen} candle' : ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
      Text('Top ${f(r.up)} • Mid ${f(r.mid)} • Low ${f(r.lo)} • ${r.widthText}',
          style: const TextStyle(fontSize: 12)),
      Text(r.sideText, style: const TextStyle(fontSize: 12)),
      if (r.sesText.isNotEmpty) Text('Sesi ${r.sesText}${r.asiaMid ? ' • ⚠ harga di tengah range Asia' : ''}', style: const TextStyle(fontSize: 12, color: Colors.amber)),
    ];
    if (r.setups.isEmpty) {
      rows.add(const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('Belum ada setup aktif. S1 pantulan (BB datar), S2 breakout (2 candle close di luar band, band mengembang), S3 pullback ke mid BB.',
              style: TextStyle(fontSize: 12, color: Colors.white70))));
    }
    for (final s in r.setups) {
      rows.add(Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${s.buy ? '🟢 BUY' : '🔴 SELL'} ${s.name}\nEntry ${f(s.entry)} • SL ${f(s.sl)} • TP ${f(s.tp)} • RR 1:1',
              style: TextStyle(fontSize: 12, color: s.buy ? kUp : Colors.redAccent))));
    }
    rows.add(const Padding(
        padding: EdgeInsets.only(top: 6),
        child: Text('Metode dari video, RR 1:1 butuh win rate > 50%. Definisi "datar/mengembang" memakai angka kami. Belum terbukti; lihat Uji maju.',
            style: TextStyle(fontSize: 11, color: Colors.white54))));
    return Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows));
  }

  Widget rsiDivCard() {
    String f(double x) => x.toStringAsFixed(priceDec);
    if (rdv.isEmpty) {
      return const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Belum ada RSI divergence aktif (RSI 14, dua swing berurutan dalam 25 candle terakhir).',
              style: TextStyle(fontSize: 12, color: Colors.white70)));
    }
    final rows = <Widget>[];
    for (final x in rdv) {
      rows.add(Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
              '${x.bull ? '🟢' : '🔴'} ${x.name}\nHarga ${f(x.p1)} → ${f(x.p2)} • RSI ${x.r1.toStringAsFixed(0)} → ${x.r2.toStringAsFixed(0)}\n${x.meaning}',
              style: TextStyle(fontSize: 12, color: x.bull ? kUp : Colors.redAccent))));
    }
    rows.add(const Text('Bukan sinyal entry tunggal: cocokkan dengan area S/R, struktur, dan konfirmasi candle. Ambang deteksi memakai angka kami; belum terbukti.',
        style: TextStyle(fontSize: 11, color: Colors.white54)));
    return Padding(padding: const EdgeInsets.all(8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows));
  }

  Widget bflyCard() {
    final b = bfly;
    String f(double x) => x.toStringAsFixed(priceDec);
    if (b == null) {
      return const Padding(
          padding: EdgeInsets.all(8),
          child: Text(
              'Belum ada pola Butterfly yang valid saat ini. Syarat: AB ≈ 78,6% dari XA, BC 38,2–88,6% dari AB, D di 127,2–161,8% XA. '
              'Pola ini heuristik, belum terbukti; hasilnya dicatat otomatis di Uji maju.',
              style: TextStyle(fontSize: 12, color: Colors.white70)));
    }
    final col = b.bull ? kUp : Colors.redAccent;
    return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${b.name} • ${b.state}${b.confirmed ? ' • konfirmasi ✔' : ' • belum ada konfirmasi'}',
              style: TextStyle(fontWeight: FontWeight.bold, color: col)),
          Text('X ${f(b.x)} → A ${f(b.a)} → B ${f(b.b)} → C ${f(b.c)}', style: const TextStyle(fontSize: 12)),
          Text('AB/XA ${(b.abR * 100).toStringAsFixed(1)}% • BC/AB ${(b.bcR * 100).toStringAsFixed(1)}%', style: const TextStyle(fontSize: 12)),
          Text('PRZ (area D): ${f(b.przLo)} – ${f(b.przHi)} • XD & CD bertemu', style: const TextStyle(fontSize: 12)),
          Text('${b.confirmed ? 'Entry' : 'Entry (perkiraan, tengah PRZ)'} ${f(b.entry)} • SL ${f(b.sl)} • TP1 ${f(b.tp1)} • TP2 ${f(b.tp2)} • RR 1:${b.rr.toStringAsFixed(1)}',
              style: const TextStyle(fontSize: 12)),
          if (!b.rrOk)
            Text('RR 1:${b.rr.toStringAsFixed(1)} di bawah batas ${Butterfly.minRr()} — tidak dinotifikasi/dicatat.', style: const TextStyle(fontSize: 11, color: Colors.amber)),
          const SizedBox(height: 4),
          const Text('Jangan masuk hanya karena harga menyentuh PRZ: tunggu candle pembalikan. Heuristik belum terbukti; lihat Uji maju.',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
        ]));
  }

  List<Widget> keyFibWidgets(Smc s, SmcSetup? su) {
    final cl = closedOnly(data, interval, code);
    final fp = fibPlanOf(cl, s);
    final kr = su == null ? null : keyLevelRead(cl, su.buy, su.lo, su.hi);
    final f = fp == null ? null : (fp.bull ? 'Beli' : 'Jual');
    return [
      if (fp != null)
        Text(
            'Fib ${fp.name} (${cl.length - 1 - fp.idx} candle lalu): Entry ${f0(fp.retr(0.236))}–${f0(fp.retr(0.5))}${fp.inEntry(s.price) ? ' (harga di zona)' : ''} • TP1 ${f0(fp.ext(1.618))} • TP2 ${f0(fp.ext(2.618))} • batal bila tembus ${f0(fp.bull ? fp.lo : fp.hi)} ($f)',
            style: const TextStyle(fontSize: 13, color: Colors.purpleAccent)),
      if (kr != null) Text(kr.text, style: TextStyle(fontSize: 12, color: kr.count >= 3 ? Colors.greenAccent : Colors.amber)),
    ];
  }

  Widget smcCard(Smc s) {
    final n = data.length;
    final price = s.price;
    const st = TextStyle(fontSize: 13);
    final b = s.breaks.isEmpty ? null : s.breaks.last;
    SmcZone? near(List<SmcZone> l, bool bull) {
      final x = l.where((z) => z.bull == bull).toList();
      if (x.isEmpty) return null;
      x.sort((a, c) => (((a.lo + a.hi) / 2) - price).abs().compareTo((((c.lo + c.hi) / 2) - price).abs()));
      return x.first;
    }

    String zl(SmcZone? z) => z == null ? '-' : '${f0(z.lo)} – ${f0(z.hi)}';
    final up = s.liq.where((q) => q.high && q.p > price).toList()..sort((a, c) => a.p.compareTo(c.p));
    final dn = s.liq.where((q) => !q.high && q.p < price).toList()..sort((a, c) => c.p.compareTo(a.p));
    final su = s.setup;
    final col = s.trend == 1 ? Colors.greenAccent : (s.trend == -1 ? Colors.redAccent : Colors.amber);
    return Card(
      color: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: col.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
            child: Text('Kesimpulan: ${smcConclusion(s)}', style: TextStyle(fontSize: 13, color: col)),
          ),
          decisionBanner(su),
          ...evalWidgets(),
          Text(
              'Struktur: ${s.trendName}'
              '${b == null ? '' : ' • ${b.label} ${b.bull ? 'bullish' : 'bearish'} di ${f0(b.p)} (${n - 1 - b.to} candle lalu)'}',
              style: TextStyle(fontSize: 13, color: col, fontWeight: FontWeight.bold)),
          Text('Struktur utama (swing 10 candle): ${s.trendMajor == 1 ? 'Bullish' : (s.trendMajor == -1 ? 'Bearish' : 'belum jelas')}${s.trendMajor != 0 && s.trendMajor != s.trend ? '  ⚠ berbeda dari struktur internal' : ''}', style: st),
          if (s.pd != null)
            Text('Zona harga: ${s.zoneName} (${s.pd!.toStringAsFixed(0)}% dari range 100 candle, EQ ${f0(s.eq!)})',
                style: st),
          Text('Order Block bullish: ${zl(near(s.obs, true))}', style: st),
          Text('Order Block bearish: ${zl(near(s.obs, false))}', style: st),
          ObPanel(code: code, iv: interval, smc: s, d: closedOnly(data, interval, code), quality: obQualityMap(s, closedOnly(data, interval, code).length)),
          ObQualityList(smc: s, n: closedOnly(data, interval, code).length),
          Text('BISI (FVG bullish): ${zl(near(s.fvgs.where((z) => z.kind == 'FVG').toList(), true))}', style: st),
          Text('SIBI (FVG bearish): ${zl(near(s.fvgs.where((z) => z.kind == 'FVG').toList(), false))}', style: st),
          if (s.fvgs.any((z) => z.kind == 'IFVG'))
            Text('IFVG bullish: ${zl(near(s.fvgs.where((z) => z.kind == 'IFVG').toList(), true))} • IFVG bearish: ${zl(near(s.fvgs.where((z) => z.kind == 'IFVG').toList(), false))}', style: st),
          Text(
              'Likuiditas: EQH ${up.isEmpty ? '-' : f0(up.first.p)} • EQL ${dn.isEmpty ? '-' : f0(dn.first.p)}',
              style: st),
          if (s.lvls.isNotEmpty)
            Text('Level: ${s.lvls.map((l) => '${l.tag} ${f0(l.p)}${l.swept ? ' (disapu)' : ''}').join(' • ')}', style: st),
          if (s.sweep != null) Text(s.sweep!, style: const TextStyle(fontSize: 13, color: Colors.amber)),
          ...keyFibWidgets(s, su),
          const Divider(height: 18),
          if (su != null) ...[
            Text('Setup ${su.buy ? 'BUY' : 'SELL'} (${zoneName(su.ref, su.buy)} ${su.buy ? 'bullish' : 'bearish'})',
                style: TextStyle(fontWeight: FontWeight.bold, color: su.buy ? Colors.greenAccent : Colors.redAccent)),
            Text('Zona: ${f0(su.lo)} – ${f0(su.hi)}${su.inZone ? '  (harga sedang di zona)' : ''}', style: st),
            Text(su.fresh ? 'Zona segar: belum pernah diuji ulang.' : 'Zona sudah diuji ${su.touches}x: makin sering diuji, makin lemah.',
                style: TextStyle(fontSize: 12, color: su.fresh ? Colors.greenAccent : Colors.amber)),
            Text(
                su.inZone
                    ? 'Entry ${f0(su.entry)} (harga sekarang, sudah di zona) • SL ${f0(su.sl)}'
                    : 'Entry ${f0(su.entry)} (limit order di area entry: tepi/tengah zona) • SL ${f0(su.sl)}',
                style: st),
            if (!su.inZone)
              Text(
                  'Belum di zona: harga harus ${su.buy ? 'turun' : 'naik'} ${(su.entry - s.price).abs().toStringAsFixed(priceDec)} poin '
                  '(${((su.entry - s.price).abs() / s.atr).toStringAsFixed(1)} ATR) dulu. Jangan entry sebelum tersentuh; bisa saja tidak pernah tersentuh.',
                  style: const TextStyle(fontSize: 12, color: Colors.amber)),
            Text('TP1 ${f0(su.tp1)} • TP2 ${f0(su.tp2)} • RR ke TP1 1:${su.rr.toStringAsFixed(1)}', style: st),
            Text(
                'Tanpa keunggulan (harga acak murni), peluang TP1 tercapai sebelum SL hanya ±${(100 / (1 + su.rr)).toStringAsFixed(0)}%. Setup layak dipercaya hanya bila terbukti menang lebih sering dari angka ini (lihat Backtest SMC).',
                style: const TextStyle(fontSize: 12, color: Colors.amber)),
            Text(
                'Referensi R: 1R ${f0(su.entry + (su.tp1 > su.entry ? 1 : -1) * (su.entry - su.sl).abs())} • 1,5R ${f0(su.entry + (su.tp1 > su.entry ? 1 : -1) * 1.5 * (su.entry - su.sl).abs())} • 2R ${f0(su.entry + (su.tp1 > su.entry ? 1 : -1) * 2 * (su.entry - su.sl).abs())}',
                style: const TextStyle(fontSize: 12, color: Colors.white70)),
            if (su.note.isNotEmpty) Text('Catatan: ${su.note}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                  onPressed: () => fx ? calcFx(su: su) : calc(su: su),
                  icon: const Icon(Icons.calculate, size: 18),
                  label: const Text('Hitung lot dari setup SMC')),
              FilledButton.tonalIcon(
                  onPressed: () => lockSetup(su),
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: const Text('Kunci setup')),
              OutlinedButton.icon(
                  onPressed: runSmcBacktest,
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text('Backtest SMC')),
            ]),
            if (smcAlt?.setup != null && evalAlt != null) altBlock(smcAlt!.setup!, evalAlt!),
          ] else
            Text(s.setupNote, style: st),
          const SizedBox(height: 6),
          if (su != null && (!isDeriv(loadedCode))) lotBlock(su),
          if (fx && !isDeriv(loadedCode)) newsBlock(),
          if (fx && !isDeriv(loadedCode)) macroBlock(),
          if (hasFxSessions(loadedCode)) sessionBlock(),
          if (fx && !isDeriv(loadedCode))
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: calibrate,
                    icon: const Icon(Icons.tune, size: 16),
                    label: Text(Settings.pxOff.containsKey(loadedCode) ? 'Selaras broker aktif (ubah)' : 'Selaraskan harga dengan broker'))),
          astroBlock(),
          const SizedBox(height: 6),
          const Text(
              'Deteksi SMC bersifat heuristik algoritmik (fractal swing 3 candle), bisa berbeda dari tafsir manual. '
              'Gunakan konfirmasi timeframe lebih tinggi. Bukan rekomendasi investasi.',
              style: TextStyle(fontSize: 11, color: Colors.white38)),
        ]),
      ),
    );
  }

  /// Setup alternatif yang searah timeframe besar, ditampilkan saat setup utama BENTROK HTF.
  Widget altBlock(SmcSetup a, SetupEval e) {
    final col = a.buy ? Colors.greenAccent : Colors.redAccent;
    const st = TextStyle(fontSize: 12.5, height: 1.45);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: col.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: col.withOpacity(0.5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Alternatif ${a.buy ? 'BUY' : 'SELL'} (${zoneName(a.ref, a.buy)}) — searah timeframe besar', style: TextStyle(fontWeight: FontWeight.bold, color: col, fontSize: 13.5)),
        Text('Status: ${e.status}${e.score == null ? '' : ' • Skor ${e.score}/100'}', style: st),
        Text('Zona: ${f0(a.lo)} – ${f0(a.hi)}${a.inZone ? '  (harga sedang di zona)' : ''}', style: st),
        Text('Entry ${f0(a.entry)} • SL ${f0(a.sl)} • TP1 ${f0(a.tp1)} • TP2 ${f0(a.tp2)} • RR ke TP1 1:${a.rr.toStringAsFixed(1)}', style: st),
        if (a.note.isNotEmpty) Text('Catatan: ${a.note}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        const Text(
            'Berlawanan dengan struktur internal (kecil), tetapi searah 1 jam/4 jam. Entry baru layak setelah harga di zona dan muncul CHoCH/MSS searah di timeframe kecil.',
            style: TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
              onPressed: () => fx ? calcFx(su: a) : calc(su: a),
              icon: const Icon(Icons.calculate, size: 18),
              label: const Text('Hitung lot')),
          FilledButton.tonalIcon(onPressed: () => lockSetup(a), icon: const Icon(Icons.lock_outline, size: 18), label: const Text('Kunci setup')),
        ]),
      ]),
    );
  }

  Widget decisionBanner(SmcSetup? su) {
    if (su == null || evalSmc == null) return const SizedBox.shrink();
    final fs = hasFxSessions(loadedCode) ? fxSession(loadedCode, DateTime.now()) : null;
    final th = su.buy ? reco?.ratio : recoS?.ratio;
    final d0 = decide(evalSmc, su, session: fs, dayLimit: dayLimit, theory: th);
    final cor = correlatedPos(loadedCode, su.buy, otherPos);
    final extra = <String>[
      if (cor.isNotEmpty) 'Paparan USD searah dengan ${cor.map((p) => '${p.code} ${p.buy ? 'BUY' : 'SELL'}').join(', ')}: risiko menumpuk, kecilkan lot.',
      if (macro != null && macro!.support(loadedCode, su.buy) < 0) 'Makro (DXY/imbal hasil) melawan arah ${su.buy ? 'BUY' : 'SELL'} ini.',
    ];
    final d = extra.isEmpty ? d0 : Decision(d0.label, d0.why, d0.level, [...d0.cautions, ...extra]);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: d.color.withOpacity(0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: d.color.withOpacity(0.7))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('KEPUTUSAN: ${d.label}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: d.color)),
        Text(d.why, style: const TextStyle(fontSize: 12.5, height: 1.4)),
        for (final c in d.cautions) Text('⚠ $c', style: const TextStyle(fontSize: 12, color: Colors.amber)),
        const Text('Ringkasan dari status setup, skor, sesi, dan batas rugi. Bukan jaminan hasil.', style: TextStyle(fontSize: 10.5, color: Colors.white38)),
      ]),
    );
  }

  Widget lotBlock(SmcSetup su) {
    const st = TextStyle(fontSize: 12.5, height: 1.45);
    final eq = double.tryParse(eqC.text.replaceAll(',', '.')) ?? 0;
    final pct = double.tryParse(rkC.text.replaceAll(',', '.')) ?? 0;
    final riskUsd = eq * pct / 100;
    final dist = (su.entry - su.sl).abs();
    final lot = lotFor(loadedCode, su.entry, dist, riskUsd);
    void save() => SharedPreferences.getInstance().then((p) {
          p.setString('rk_eq', eqC.text);
          p.setString('rk_pct', rkC.text);
        });
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: Text(lot == null ? 'Ukuran lot dari risiko' : 'Ukuran lot: ${lot.toStringAsFixed(2)} (risiko \$${riskUsd.toStringAsFixed(0)})',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        children: [
          Row(children: [
            Expanded(
                child: TextField(
                    controller: eqC,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Modal (USD)', isDense: true),
                    onChanged: (_) {
                      save();
                      setState(() {});
                    })),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: rkC,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Risiko per trade (%)', isDense: true),
                    onChanged: (_) {
                      save();
                      setState(() {});
                    })),
          ]),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Jarak entry ke SL: ${f0(dist)} • risiko \$${riskUsd.toStringAsFixed(2)}', style: st),
              Text(
                  lot == null
                      ? 'Lot belum bisa dihitung otomatis untuk instrumen ini (pasangan silang butuh kurs lain). Hitung manual: lot = risiko ÷ (jarak SL × nilai per poin).'
                      : 'Lot maksimal sesuai risiko: ${lot.toStringAsFixed(2)} (dibulatkan ke bawah, 1 lot = ${isCrypto(loadedCode) ? '1 BTC' : (loadedCode.startsWith('XAU') ? '100 oz' : (loadedCode.startsWith('XAG') ? '5000 oz' : '100.000 unit'))}).',
                  style: st),
              const Text(
                  'Perkiraan akun USD tanpa spread/komisi/slippage; cek nilai kontrak di broker Anda. Risiko umum yang dianjurkan 0,5–1% per trade.',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget newsBlock() {
    final now = DateTime.now().toUtc();
    return FutureBuilder<List<NewsEv>>(
      future: News.between(now.subtract(const Duration(hours: 2)), now.add(const Duration(hours: 36))),
      builder: (ctx, snap) {
        final l = snap.data;
        if (l == null) return const SizedBox.shrink();
        final cur = News.currencies(loadedCode);
        String hm(DateTime t) {
          final x = t.toLocal();
          return '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
        }

        String day(DateTime t) {
          final a = t.toLocal(), b = DateTime.now();
          if (a.day == b.day && a.month == b.month) return 'Hari ini';
          final c = b.add(const Duration(days: 1));
          return a.day == c.day && a.month == c.month ? 'Besok' : '${a.day}/${a.month}';
        }

        final mine = l.where((e) => cur.contains(e.cur) && e.t.isAfter(now.subtract(const Duration(minutes: 15)))).toList();
        final nx = mine.isEmpty ? null : mine.first;
        final mins = nx?.t.difference(now).inMinutes;
        final title = nx == null
            ? 'Berita besar: tidak ada untuk ${cur.join('/')} dalam 36 jam'
            : 'Berita besar: ${nx.cur} ${nx.title} ${mins! <= 0 ? 'baru rilis' : (mins >= 60 ? 'dalam ${mins ~/ 60} j ${mins % 60} mnt' : 'dalam $mins mnt')}';
        return Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: nx != null && mins! <= 45 ? Colors.amber : null)),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (l.isEmpty) const Text('Tidak ada data kalender (feed gagal diambil atau tidak ada berita berdampak tinggi).', style: TextStyle(fontSize: 12.5)),
                  for (final e in l)
                    Text('${cur.contains(e.cur) ? '★' : '•'} ${day(e.t)} ${hm(e.t)} — ${e.cur} ${e.title}',
                        style: TextStyle(fontSize: 12.5, height: 1.45, color: cur.contains(e.cur) ? Colors.amber : Colors.white70)),
                  const Text(
                      '★ = memengaruhi instrumen ini. Jam sesuai HP Anda. Hanya berita berdampak tinggi. Status SIAP & notifikasi zona ditahan 30 menit sebelum sampai 15 menit sesudah rilis. '
                      'Sumber: feed kalender publik (bisa tertunda atau gagal diambil).',
                      style: TextStyle(fontSize: 11, color: Colors.white38)),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget macroBlock() {
    final m = macro;
    if (m == null || usdSide(loadedCode, true) == 0) return const SizedBox.shrink();
    const st = TextStyle(fontSize: 12.5, height: 1.45);
    final sup = smc?.setup == null ? 0 : m.support(loadedCode, smc!.setup!.buy);
    final bias = m.usdBias > 0 ? 'dolar menguat' : (m.usdBias < 0 ? 'dolar melemah' : 'dolar netral');
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: Text('Makro: $bias${sup == 0 ? '' : (sup > 0 ? ' • searah setup' : ' • melawan setup')}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: sup > 0 ? Colors.greenAccent : (sup < 0 ? Colors.amber : null))),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.summary, style: st),
              Text(
                  loadedCode.startsWith('X')
                      ? 'Emas cenderung tertekan saat dolar dan imbal hasil naik, dan terbantu saat keduanya turun.'
                      : 'Pasangan berkuotasi USD (EURUSD dll.) cenderung turun saat dolar menguat; pasangan berbasis USD (USDJPY dll.) sebaliknya.',
                  style: st),
              const Text(
                  'Hubungan ini hanya kecenderungan umum dan sering putus saat ada berita atau perubahan sentimen. Dipakai sebagai peringatan, tidak mengubah skor.',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
            ]),
          ),
        ],
      ),
    );
  }

  Future<void> calibrate() async {
    if (data.isEmpty) return;
    final off0 = Settings.pxOff[loadedCode] ?? 0;
    final raw = data.last.c - off0;
    final c = TextEditingController();
    final v = await showDialog<double?>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Selaraskan dengan broker'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Harga di aplikasi: ${f0(data.last.c)}${off0 == 0 ? '' : ' (sudah digeser ${off0 >= 0 ? '+' : ''}${off0.toStringAsFixed(2)})'}', style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 8),
                TextField(
                    controller: c,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Harga sekarang di MT5/broker')),
                const SizedBox(height: 8),
                const Text('Seluruh candle digeser dengan selisih tetap. Hanya cocok bila selisihnya relatif konstan; ulangi bila mulai melenceng.',
                    style: TextStyle(fontSize: 11, color: Colors.white54)),
              ]),
              actions: [
                if (off0 != 0) TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: const Text('Hapus selaras')),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
                TextButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim().replaceAll(',', '.'))), child: const Text('Simpan')),
              ],
            ));
    if (v == null) return;
    await Settings.setOffset(loadedCode, v == 0.0 && off0 != 0 ? 0 : v - raw);
    await load();
  }

  Widget sessionBlock() {
    const st = TextStyle(fontSize: 12.5, height: 1.45);
    final fs = fxSession(loadedCode, DateTime.now());
    final c = fs.penalty > 0 ? Colors.amber : (fs.quality == 'Sangat ramai' ? Colors.greenAccent : Colors.lightGreenAccent);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: Row(children: [
          const Text('Sesi pasar: ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          Flexible(child: Text(fs.short, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: c))),
        ]),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fs.detail, style: st),
              const SizedBox(height: 4),
              Text('Saran: ${fs.tip}', style: st),
              const SizedBox(height: 4),
              Text('Berikutnya: ${fs.next}', style: st),
              if (fs.penalty > 0) Text('Skor setup dikurangi ${fs.penalty} karena sesi ini.', style: const TextStyle(fontSize: 12, color: Colors.amber)),
              const SizedBox(height: 6),
              Text('Jadwal hari ini (jam di HP Anda, ${fs.summer ? 'musim panas' : 'musim dingin'}):', style: const TextStyle(fontSize: 12, color: Colors.white70)),
              for (final r in fs.table) Text('• ${r[0]}: ${r[1]}', style: st),
              const SizedBox(height: 4),
              const Text(
                  'Pola sesi (sapuan high/low Asia saat London, killzone) adalah kebiasaan umum yang diajarkan ICT, bukan hukum pasti, '
                  'dan belum terbukti unggul secara statistik di aplikasi ini. Batas musim panas/dingin dihitung per bulan (±1 minggu di bulan Maret/Oktober bisa meleset).',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget astroBlock() {
    const st = TextStyle(fontSize: 12.5, height: 1.45);
    final fb = fibOf(data, data.length);
    final now = DateTime.now();
    String f(double v) => f0(v);
    double? lv(double r) {
      if (fb == null) return null;
      for (final e in fb.lv) {
        if ((e[0] as double) == r) return e[1] as double;
      }
      return null;
    }
    final g1 = lv(0.5), g2 = lv(0.618);
    final px = data.isEmpty ? 0.0 : data.last.c;
    final inGold = g1 != null && g2 != null && px >= math.min(g1, g2) && px <= math.max(g1, g2);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: const Text('Fibonacci & fase bulan (ala Astronacci)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (fb == null)
                const Text('Data belum cukup untuk Fibonacci.', style: st)
              else ...[
                Text('Kaki terakhir (100 candle): ${fb.up ? 'naik' : 'turun'} dari ${f(fb.up ? fb.lo : fb.hi)} ke ${f(fb.up ? fb.hi : fb.lo)}', style: st),
                Text('Golden zone (retracement 0,5–0,618): ${f(math.min(g1!, g2!))} – ${f(math.max(g1!, g2!))}${inGold ? '  ← harga sedang di zona' : ''}', style: st),
                Text('Retracement 0,382: ${f(lv(0.382)!)} • 0,786: ${f(lv(0.786)!)}', style: st),
                Text('Proyeksi ekstensi 1,272: ${f(lv(1.272)!)} • 1,618: ${f(lv(1.618)!)}', style: st),
              ],
              const SizedBox(height: 4),
              Text('Fase bulan sekarang: ${moonName(now)}. ${nextMoon(now)}.', style: st),
              const SizedBox(height: 4),
              Text('Uji pada data ini: ${moonTest(data)}', style: st),
              const SizedBox(height: 4),
              const Text(
                  'Nyalakan chip "Fib" dan "Bulan" di atas grafik untuk melihatnya. Fibonacci hanyalah level yang banyak dipantau trader; '
                  'fase bulan belum terbukti berpengaruh. Anggap keduanya konfirmasi tambahan, bukan sinyal.',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget recoCard(Reco r) {
    final sh = fx && short;
    final z = sh ? 'jual' : 'beli';
    final col = r.ratio >= 0.6 ? Colors.greenAccent : (r.ratio >= 0.35 ? Colors.amber : Colors.redAccent);
    final dist = (r.ideal - r.price) / r.price * 100;
    const st = TextStyle(fontSize: 13, height: 1.5);
    return Card(
      color: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(sh ? 'Rekomendasi Harga Jual (Short)' : 'Rekomendasi Harga Beli', style: const TextStyle(fontWeight: FontWeight.bold)),
          if (zoneIvFor(interval) != null)
            Text(zoneOk ? 'Zona dihitung dari TF ${tfLabel(zoneIvFor(interval)!)} (metode TF zona gaya)' : 'Zona TF ${tfLabel(zoneIvFor(interval)!)} belum terambil (batas data Deriv): sementara dari TF analisis',
                style: TextStyle(color: zoneOk ? kMuted : Colors.amber, fontSize: 11.5)),
          if ((sh ? zcS : zcB) != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Konteks zona: ${(sh ? zcS : zcB)!.text}',
                  style: TextStyle(
                      color: (sh ? zcS : zcB)!.dead || (sh ? zcS : zcB)!.htfOk == false ? Colors.amber : kMuted, fontSize: 11.5)),
            ),
          const SizedBox(height: 6),
          Text(r.verdict, style: TextStyle(color: col, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Harga sekarang: ${f0(r.price)}', style: st),
          Text('Zona $z ideal: ${f0(r.buyLow)} – ${f0(r.buyHigh)}', style: st),
          Text('Titik ideal: ${f0(r.ideal)} (${dist.toStringAsFixed(1)}% dari harga sekarang)', style: st),
          if (r.inZone)
            Text('Harga sekarang sudah berada di zona $z.',
                style: const TextStyle(fontSize: 13, color: Colors.greenAccent)),
          if (r.supports.isNotEmpty) Text('Konfluensi ${sh ? 'resistance' : 'support'}: ${r.supports.join(', ')}', style: st),
          Text('Stop loss: ${f0(r.stop)}', style: st),
          Text('Target 1: ${f0(r.t1)}  •  Target 2: ${f0(r.t2)}', style: st),
          Text('Risk:Reward ke Target 1 = 1 : ${r.rr.toStringAsFixed(1)}', style: st),
          Text('${sh ? 'Skor bearish' : 'Skor total'} ${r.score}/${r.total}  (Teknikal ${r.techScore}/${r.techTotal}'
              '${r.fundTotal > 0 ? ', Fundamental ${r.fundScore}/${r.fundTotal}' : (fx ? '' : ', Fundamental belum diisi')})',
              style: st),
          const SizedBox(height: 6),
          Text(
              sh
                  ? 'Dihitung dari konfluensi resistance (MA, Bollinger, Fibonacci, swing high, Ichimoku), '
                      'stop berbasis ATR di atas zona, target ke swing low. Bukan rekomendasi investasi.'
                  : 'Dihitung dari konfluensi support (MA, Bollinger, Fibonacci, swing low, Ichimoku), '
                      'stop berbasis ATR, target dari swing high. Bukan rekomendasi investasi.',
              style: TextStyle(fontSize: 11, color: Colors.white38)),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
              onPressed: () => lockSetup(recoSetup(!sh, sh ? 2 * r.ideal - r.buyHigh : r.buyLow, sh ? r.buyHigh : 2 * r.ideal - r.buyLow,
                  r.ideal, r.stop, r.t1, r.t2)),
              icon: const Icon(Icons.lock_outline, size: 18),
              label: Text('Kunci rencana $z (entry di titik ideal)')),
        ]),
      ),
    );
  }

  Widget panel(String title, double h, CustomPainter p) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Text(title, style: const TextStyle(fontSize: 11, color: Colors.white54))),
          SizedBox(height: h, child: CustomPaint(size: Size.infinite, painter: p)),
        ],
      );

  double _clampOff(double v) => ChartViewport.clampOff(v, count, data.length); // boleh melewati candle terakhir (ruang kosong kanan)

  void _setCount(int c) {
    count = c.clamp(20, data.length).toInt();
    off = _clampOff(off);
  }

  void zoom(double f) => setState(() => _setCount((count * f).round()));

  void _ptrDown(PointerDownEvent e) {
    _ptrs[e.pointer] = e.localPosition;
    if (_ptrs.length == 2) {
      final p = _ptrs.values.toList();
      _pinchDist = (p[0] - p[1]).distance;
      _pinchP0 = p[0];
      _pinchP1 = p[1];
      _pinchCount0 = count;
      _pinchOff0 = off;
      _pinchZoom0 = vZoom;
      _pinchPan0 = vPan;
      setState(() => pinching = true);
    }
  }

  void _ptrMove(PointerMoveEvent e) {
    if (!_ptrs.containsKey(e.pointer)) return;
    _ptrs[e.pointer] = e.localPosition;
    if (_ptrs.length == 2 && _pinchDist > 10) {
      final p = _ptrs.values.toList();
      final dist = (p[0] - p[1]).distance;
      if (dist > 10) {
        // cubit: horizontal = jumlah candle, vertikal = rentang harga; titik fokus = tengah kedua jari
        final dx0 = (_pinchP0.dx - _pinchP1.dx).abs(), dy0 = (_pinchP0.dy - _pinchP1.dy).abs();
        final dx = (p[0].dx - p[1].dx).abs(), dy = (p[0].dy - p[1].dy).abs();
        final mid0 = (_pinchP0 + _pinchP1) / 2, mid1 = (p[0] + p[1]) / 2;
        final h = ChartViewport.pinchH(
            count0: _pinchCount0,
            off0: _pinchOff0,
            n: data.length,
            width: chartW,
            fx0: mid0.dx,
            fx1: mid1.dx,
            factor: (dx0 >= 40 && dx >= 8) ? dx0 / dx : _pinchDist / dist);
        final v = (dy0 >= 40 && dy >= 8)
            ? ChartViewport.pinchV(zoom0: _pinchZoom0, pan0: _pinchPan0, height: chartH, fy0: mid0.dy, fy1: mid1.dy, factor: dy / dy0)
            : null;
        setState(() {
          count = h.count;
          off = h.off;
          if (v != null) {
            vZoom = v.zoom;
            vPan = v.pan;
          }
        });
      }
    }
  }

  void _crossAtX(double dx, [double? dy]) {
    final k = ChartViewport.crossIndex(dx, chartW, count, off, data.length);
    if (dy != null) return _crossAt(k, dy);
    if (k != cross) setState(() => cross = k);
  }

  /// Crosshair bebas: y layar -> harga lewat kebalikan persis y() (rentang dari PricePainter terakhir); Snap menempel ke level tergambar.
  void _crossAt(int k, double dy) {
    if (!_pv.ok) {
      setState(() => cross = k);
      return;
    }
    var p = priceAtY(dy.clamp(0.0, _pv.h).toDouble(), _pv.h, _pv.mn, _pv.mx);
    String? tag;
    if (crossSnap) {
      final h = snapToLevel(_pv.levels, dy, _pv.h, _pv.mn, _pv.mx);
      if (h != null) {
        p = h.price;
        tag = h.level.tag;
      }
    }
    setState(() {
      cross = k;
      crossPrice = p;
      crossTag = tag;
    });
  }

  void _goLatest() => setState(() => off = _clampOff(ChartViewport.defaultOff(count)));

  void _resetView() => setState(() {
        count = ChartViewport.defaultCount(data.length);
        off = ChartViewport.defaultOff(count);
        vZoom = 1.0;
        vPan = 0.0;
        cross = null;
        crossPrice = null;
        crossTag = null;
      });

  /// Status viewport pada toolbar: AUTO (mengikuti candle terbaru, skala otomatis) atau BEBAS; ketuk = ke candle terbaru.
  Widget _statusChip() {
    final auto = ChartViewport.isAuto(off, vZoom, vPan);
    final col = auto ? Colors.greenAccent : Colors.amberAccent;
    return GestureDetector(
        onTap: _goLatest,
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(border: Border.all(color: col), borderRadius: BorderRadius.circular(10)),
            child: Text(auto ? 'AUTO' : 'BEBAS', style: TextStyle(fontSize: 11, color: col, fontWeight: FontWeight.w700))));
  }

  void _ptrUp(PointerEvent e) {
    _ptrs.remove(e.pointer);
    if (_ptrs.length < 2 && pinching) setState(() => pinching = false);
  }

  Widget chartArea(Indicators i) {
    _cmTick();
    final n = data.length;
    final r = _range(n);
    final idx = (cross ?? (r[1] - 1)).clamp(0, n - 1).toInt();
    final c = data[idx];
    final cpv = (cross != null) ? crossPrice : null;
    final info = '${cpv != null ? 'Harga ${f0(cpv)}${crossTag != null ? ' ($crossTag)' : ''}  ' : ''}'
        '${fd(c.t)}  O ${f0(c.o)}  H ${f0(c.h)}  L ${f0(c.l)}  C ${f0(c.c)}${fx ? '' : '  Vol ${rp(c.v)}'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(info, style: const TextStyle(fontSize: 11, color: Colors.white70))),
        IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Tinggi grafik',
            onPressed: () async {
              final hs = [300.0, 400.0, 500.0, 620.0, 740.0];
              final nx = hs.firstWhere((h) => h > chartH + 1, orElse: () => hs.first);
              setState(() => chartH = nx);
              try {
                (await SharedPreferences.getInstance()).setDouble('ui_charth', nx);
              } catch (_) {}
            },
            icon: const Icon(Icons.height)),
        IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => zoom(1.4),
            icon: const Icon(Icons.zoom_out)),
        IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => zoom(0.7),
            icon: const Icon(Icons.zoom_in)),
      ]),
      Text('Geser kiri/kanan • cubit 2 jari untuk zoom • ketuk atau tahan grafik untuk crosshair (harga terbaca di skala kanan; Snap level opsional) • seret skala harga di kanan untuk zoom vertikal${oMA ? ' • ${[for (final e in const {5: 'MA5 cyan', 10: 'MA10 pink', 20: 'MA20 kuning', 50: 'MA50 biru', 200: 'MA200 oranye'}.entries) if (maSel.contains(e.key)) e.value].join(', ')}' : ''}',
          style: TextStyle(fontSize: 10, color: Colors.white38)),
      if (_confShadow() != null) _confPanel(_confShadow()!),
      if (_amdView() != null) AmdPanel(view: _amdView()!, history: amdHist, onHistory: (v) => setState(() => amdHist = v)),
      LayoutBuilder(builder: (ctx, cons) {
        chartW = math.max(50.0, cons.maxWidth - kPriceGutter);
        return Listener(
          onPointerDown: _ptrDown,
          onPointerMove: _ptrMove,
          onPointerUp: _ptrUp,
          onPointerCancel: _ptrUp,
          child: Stack(children: [
          GestureDetector(
          onHorizontalDragUpdate: navFree
              ? null
              : (d) {
                  if (pinching) return;
                  setState(() => off = ChartViewport.panH(off, d.delta.dx, chartW, count, data.length));
                },
          // Navigasi Bebas: satu jari menggeser dua arah (gulir halaman tidak ikut karena grafik memenangkan gestur di area ini)
          onPanUpdate: navFree
              ? (d) {
                  if (pinching) return;
                  setState(() {
                    off = ChartViewport.panH(off, d.delta.dx, chartW, count, data.length);
                    vPan = ChartViewport.panV(vPan, vZoom, d.delta.dy, chartH);
                  });
                }
              : null,
          onLongPressStart: (d) => _crossAtX(d.localPosition.dx, d.localPosition.dy),
          onLongPressMoveUpdate: (d) => _crossAtX(d.localPosition.dx, d.localPosition.dy),
          onTapUp: (d) {
            final rr = _range(n);
            final cw = chartW / count;
            final k = (rr[0] + (d.localPosition.dx / cw).floor()).clamp(0, n - 1).toInt();
            if (cross == k) {
              setState(() {
                cross = null;
                crossPrice = null;
                crossTag = null;
              });
            } else {
              _crossAt(k, d.localPosition.dy);
            }
          },
          child: Padding(
            padding: const EdgeInsets.only(right: kPriceGutter),
            child: SizedBox(
            height: chartH,
            child: CustomPaint(
              size: Size.infinite,
              painter: PricePainter(
                  view: _pv,
                  crossPrice: crossPrice,
                  d: data,
                  ind: i,
                  count: count,
                  offset: offset,
                  reco: cur,
                  zoneLabel: (fx && short) ? 'Zona jual' : 'Zona beli',
                  oMA: oMA,
                  maSel: maSel,
                  maFast: klasik,
                  oBB: oBB,
                  oSR: oSR,
                  smc: smc,
                  oSMC: oSMC,
                  oFib: oFib,
                  fibPlan: (oFib && smc != null) ? fibPlanOf(closedOnly(data, interval, code), smc) : null,
                  oMoon: oMoon,
                  sr: sr,
                  shadow: _confShadow(),
                  obRating: (smc != null && oSMC) ? obRatingLetters(smc!, closedOnly(data, interval, code).length) : null,
                  vZoom: vZoom,
                  vPan: vPan,
                  overlay: composeOverlays(_tlOverlay(), amdOverlayOf(_amdView(), data, interval, history: amdHist, cross: cross)),
                  cross: cross),
            ),
          ),
          ),
          ),
          Positioned(left: 0, right: kPriceGutter, top: 0, bottom: 0, child: IgnorePointer(child: CustomPaint(painter: CrossTagPainter(data, count, off, cross)))),
          // skala harga: seret naik/turun di sisi kanan untuk memperbesar/memperkecil; ketuk dua kali untuk otomatis
          Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: kPriceGutter,
              child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (d) {
                    if (pinching) return;
                    setState(() => vZoom = ChartViewport.scaleDrag(vZoom, d.delta.dy, chartH));
                  },
                  onDoubleTap: () => setState(() {
                        vZoom = 1.0;
                        vPan = 0.0;
                      }),
                  child: Stack(children: [
                    Positioned.fill(
                        child: IgnorePointer(
                            child: CustomPaint(
                                painter: _ScaleProxy(_pv, data.isEmpty ? null : data.last.c, data.isNotEmpty && data.last.c >= data.last.o,
                                    (cross != null && _pv.ok) ? (crossPrice ?? (cross! < data.length ? data[cross!].c : null)) : null))))
                  ]))),
        ]),
        );
      }),
      if (pVol && !fx) panel('Volume', 60, VolPainter(data, count, offset)),
      if (pRSI)
        panel('RSI (14)', 90,
            SubPainter([i.rsi], [Colors.purpleAccent], count, offset,
                guides: const [30, 70], fixMin: 0, fixMax: 100)),
      if (pMACD)
        panel('MACD (12,26,9)  MACD biru, sinyal kuning', 100,
            SubPainter([i.macd, i.macdSig], [Colors.lightBlueAccent, Colors.amber], count, offset,
                hist: i.macdHist)),
      if (pStoch)
        panel('Stochastic (14,3)  %K biru, %D kuning', 90,
            SubPainter([i.stochK, i.stochD], [Colors.lightBlueAccent, Colors.amber], count, offset,
                guides: const [20, 80], fixMin: 0, fixMax: 100)),
      if (pAO)
        panel('Awesome Oscillator (5,34)  hijau naik, merah turun', 90,
            SubPainter([i.ao], [Colors.transparent], count, offset, hist: i.ao, riseColor: true)),
      if (pADX)
        panel('ADX putih, +DI hijau, −DI merah', 90,
            SubPainter([i.adx, i.pdi, i.mdi], [Colors.white, Colors.greenAccent, Colors.redAccent],
                count, offset,
                guides: const [20])),
    ]);
  }

  List<int> _range(int n) {
    final end = n - offset;
    return [end - count, end];
  }

  void openLayout() {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(
            builder: (ctx, set) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const ListTile(
                        title: Text('Tampilan analisis', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('Nyalakan/matikan bagian dan seret ≡ untuk mengubah urutan. Ketuk judul bagian di halaman untuk melipat.')),
                    Flexible(
                      child: ReorderableListView(
                        shrinkWrap: true,
                        buildDefaultDragHandles: true,
                        onReorder: (a, b) {
                          if (b > a) b--;
                          final k = Ui.order.removeAt(a);
                          Ui.order.insert(b, k);
                          set(() {});
                          setState(() {});
                          Ui.save();
                        },
                        children: [
                          for (final k in Ui.order)
                            SwitchListTile(
                              key: ValueKey(k),
                              secondary: Icon(Ui.icons[k], color: kAccent),
                              title: Text(Ui.names[k]!),
                              value: Ui.on[k] ?? true,
                              onChanged: (v) {
                                Ui.on[k] = v;
                                set(() {});
                                setState(() {});
                                Ui.save();
                              },
                            ),
                        ],
                      ),
                    ),
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Row(children: [
                          Expanded(
                              child: OutlinedButton(
                                  onPressed: () {
                                    for (final k in Ui.names.keys) {
                                      Ui.open[k] = true;
                                    }
                                    setState(() {});
                                    Ui.save();
                                  },
                                  child: const Text('Buka semua'))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: OutlinedButton(
                                  onPressed: () {
                                    for (final k in Ui.names.keys) {
                                      Ui.open[k] = false;
                                    }
                                    setState(() {});
                                    Ui.save();
                                  },
                                  child: const Text('Lipat semua'))),
                        ])),
                  ]),
                )));
  }

  Widget priceHeader() {
    if (data.isEmpty) return const SizedBox.shrink();
    final last = data.last.c;
    final prev = data.length > 1 ? data[data.length - 2].c : last;
    final chg = last - prev;
    final pct = prev == 0 ? 0.0 : chg / prev * 100;
    final col = chg >= 0 ? kUp : kDown;
    final ratio = sigs.isEmpty ? null : sigs.where((s) => s.ok).length / sigs.length;
    final verdict = ratio == null ? null : verdictOf(sigs, fx);
    final vCol = verdict == 'BUY' ? kUp : (verdict == 'SELL' ? kDown : kMuted);
    const tab = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    final src = dataSrc[loadedCode];
    final market = isDeriv(loadedCode)
        ? 'Deriv'
        : (fx ? 'Forex${src == null ? '' : ' • $src'}${src == 'Yahoo' && loadedCode.startsWith('XA') ? ' (futures, ≠ spot)' : ''}' : 'IDX');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kS1, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(loadedCode, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text('${tfLabel(interval)} • $market', style: const TextStyle(fontSize: 12, color: kMuted)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(f0(last), style: tab.copyWith(fontSize: 24, fontWeight: FontWeight.w800)),
            Text('${chg >= 0 ? '+' : ''}${f0(chg)} (${pct.toStringAsFixed(2)}%)',
                style: tab.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: col)),
          ]),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (verdict != null) Pill('$verdict • ${(ratio! * 100).toStringAsFixed(0)}% teori hijau', vCol, icon: Icons.insights),
          if (evalSmc != null)
            Pill('SMC: ${evalSmc!.status}', evalSmc!.status == 'SIAP' ? kUp : (evalSmc!.status == 'BENTROK HTF' || evalSmc!.status == 'PASAR TUTUP' ? kDown : Colors.amber)),
          if (evalSmc?.score != null) Pill('Skor ${evalSmc!.score}/100', kAccent),
          if (autoOn) Pill('LIVE ${autoSec}s', kUp, icon: Icons.bolt),
          if (data.isNotEmpty)
            ActionChip(
                avatar: Icon(Icons.widgets_outlined, size: 16, color: wgPin == '$loadedCode|$interval' ? kUp : null),
                label: Text(wgPin == '$loadedCode|$interval' ? 'Di widget ✓' : (wgPin == null ? 'Widget: ikuti terakhir' : 'Jadikan widget'),
                    style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onPressed: pickWidget),
        ]),
        if (lastUp != null || autoErr != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(autoErr ?? 'Diperbarui ${hms(lastUp!)}',
                  style: TextStyle(fontSize: 11, color: autoErr != null ? kDown : kMuted))),
      ]),
    );
  }

  Widget liveControls() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
        Switch(value: autoOn, onChanged: _setAuto),
        const Text('Auto-refresh'),
        DropdownButton<int>(
            value: autoSec,
            isDense: true,
            items: [for (final s in const [5, 10, 15, 30, 60]) DropdownMenuItem(value: s, child: Text('$s dtk'))],
            onChanged: (v) {
              if (v == null) return;
              setState(() => autoSec = v);
              _restartTimer();
              _syncOverlay();
            }),
        DropdownButton<int>(
            value: Settings.ovStep,
            isDense: true,
            hint: const Text('Ukuran'),
            items: [
              for (var k = 0; k < ovWidths.length; k++) DropdownMenuItem(value: k, child: Text('Ukuran: ${ovNames[k]}'))
            ],
            onChanged: (v) async {
              if (v == null) return;
              setState(() => Settings.ovStep = v);
              await Settings.save();
              if (overlayOn) {
                try {
                  await FlutterOverlayWindow.resizeOverlay(ovWidths[v], ovH(ovWidths[v]), true);
                } catch (_) {}
                _syncOverlay();
              }
            }),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(
            onPressed: toggleOverlay,
            icon: Icon(overlayOn ? Icons.picture_in_picture : Icons.picture_in_picture_alt_outlined, size: 18),
            label: Text(overlayOn ? 'Tutup indikator melayang' : 'Indikator melayang')),
        OutlinedButton.icon(
            onPressed: toggleChartMirror,
            icon: Icon(chartMirror ? Icons.speed : Icons.show_chart, size: 18),
            label: Text(chartMirror ? 'Kembali ke tampilan indikator' : 'Tampilkan grafik di indikator melayang')),
        OutlinedButton.icon(
            onPressed: openOvOpts,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('Isi indikator')),
      ]),
      if (autoOn || lastUp != null)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                autoErr ?? 'Update terakhir ${lastUp == null ? '-' : hms(lastUp!)}${autoOn ? ' • otomatis tiap $autoSec dtk' : ''}${_staleNote()}',
                style: TextStyle(fontSize: 11, color: autoErr != null ? kDown : (_staleNote().isNotEmpty ? Colors.amberAccent : kMuted)))),
    ]);
  }

  Widget teoriBody(List<Signal> tech, List<Signal> fu, int green) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Hijau $green / ${sigs.length} teori terpenuhi (ketuk label untuk detail)', style: const TextStyle(fontSize: 12, color: kMuted)),
      const SizedBox(height: 8),
      const Text('Teknikal', style: TextStyle(fontSize: 11, color: kMuted)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: tech.map(chip).toList()),
      if (!fx) ...[
        const SizedBox(height: 10),
        const Text('Fundamental (input manual)', style: TextStyle(fontSize: 11, color: kMuted)),
        const SizedBox(height: 4),
        if (fu.isNotEmpty) Wrap(spacing: 6, runSpacing: 6, children: fu.map(chip).toList()),
      ],
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        if (!fx)
          OutlinedButton.icon(
              onPressed: editFund, icon: const Icon(Icons.edit, size: 16), label: Text(fu.isEmpty ? 'Isi fundamental' : 'Ubah fundamental')),
        OutlinedButton.icon(onPressed: calc, icon: const Icon(Icons.calculate, size: 16), label: const Text('Kalkulator posisi')),
        OutlinedButton.icon(onPressed: runBacktest, icon: const Icon(Icons.history, size: 16), label: const Text('Backtest')),
        if (!fx)
          OutlinedButton.icon(onPressed: addPortfolio, icon: const Icon(Icons.add_chart, size: 16), label: const Text('Ke portofolio')),
      ]),
    ]);
  }

  Widget? section(String k, Reco? r, List<Signal> tech, List<Signal> fu, int green) {
    Widget wrap(Widget child, {Widget? badge}) => SecCard(
        title: Ui.names[k]!,
        icon: Ui.icons[k]!,
        open: Ui.open[k] ?? true,
        badge: badge,
        onToggle: () {
          setState(() => Ui.open[k] = !(Ui.open[k] ?? true));
          Ui.save();
        },
        child: child);
    switch (k) {
      case 'smc':
        if (isBoomCrash(loadedCode)) return wrap(bcCard());
        if (smc == null) return null;
        return wrap(smcCard(smc!),
            badge: evalSmc == null ? null : Pill(evalSmc!.status, evalSmc!.status == 'SIAP' ? kUp : Colors.amber));
      case 'reco':
        if (r == null) return null;
        return wrap(recoCard(r));
      case 'bfly':
        return wrap(bflyCard(), badge: bfly == null ? null : Pill(bfly!.inPrz ? 'DI PRZ' : 'MENUJU', bfly!.bull ? kUp : Colors.redAccent));
      case 'bband':
        return wrap(bbCard(), badge: (bbr == null || bbr!.setups.isEmpty) ? null : Pill('${bbr!.setups.length} setup', kUp));
      case 'rsidiv':
        return wrap(rsiDivCard(), badge: rdv.isEmpty ? null : Pill(rdv.map((x) => x.name).first, rdv.first.bull ? kUp : Colors.redAccent));
      case 'teori':
        if (sigs.isEmpty) return null;
        return wrap(teoriBody(tech, fu, green), badge: Pill('$green/${sigs.length}', kAccent));
      case 'live':
        if (!fx) return null;
        return wrap(liveControls(), badge: autoOn ? const Pill('LIVE', kUp) : null);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    priceDec = decFor(loadedCode);
    intradayFmt = isIntraday(interval);
    swingOverride = loadedSwing;
    final i = ind;
    final r = cur;
    final tech = sigs.where((s) => !s.fund).toList();
    final fu = sigs.where((s) => s.fund).toList();
    final green = sigs.where((s) => s.ok).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saham Teori'),
        actions: [
          IconButton(
              tooltip: 'Atur tampilan',
              onPressed: openLayout,
              icon: const Icon(Icons.dashboard_customize_outlined)),
          IconButton(
              tooltip: 'Watchlist',
              onPressed: i == null ? null : toggleWatch,
              icon: Icon(inWatch ? Icons.star : Icons.star_border, color: inWatch ? Colors.amber : null)),
          IconButton(tooltip: 'Salin ringkasan', onPressed: r == null ? null : copySummary, icon: const Icon(Icons.copy_outlined)),
          IconButton(
              tooltip: 'Bantuan',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpPage())),
              icon: const Icon(Icons.help_outline)),
          IconButton(tooltip: 'Pengaturan', onPressed: openSettings, icon: const Icon(Icons.settings_outlined)),
        ],
      ),
      body: SafeArea(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            physics: pinching ? const NeverScrollableScrollPhysics() : null,
            children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: ctl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                    hintText: 'Kode: BBCA, EURUSD, XAUUSD, BTCUSD, R_10',
                    prefixIcon: Icon(Icons.search, size: 20)),
                onSubmitted: (_) => load(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: loading ? null : load, child: const Text('Muat')),
          ]),
          const SizedBox(height: 8),
          instrumentPicker(),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                      label: const Text('Bebas'),
                      selected: Settings.style.isEmpty,
                      onSelected: (_) async {
                        Settings.style = '';
                        await Settings.save();
                        load();
                      })),
              for (final e in tradeStyles.entries)
                Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Tooltip(
                      message: e.value[4] as String,
                      child: ChoiceChip(
                          label: Text(e.value[0] as String),
                          selected: Settings.style == e.key,
                          onSelected: (_) async {
                            Settings.style = e.key;
                            interval = e.value[1] as String;
                            await Settings.save();
                            load();
                          }),
                    )),
            ]),
          ),
          if (tradeStyles[Settings.style] != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Gaya ${tradeStyles[Settings.style]![4]} (TF besar dan konfirmasi mengikuti gaya ini)',
                  style: const TextStyle(color: kMuted, fontSize: 11.5)),
            ),
          if (tradeStyles[Settings.style] != null)
            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Metode zona:', style: TextStyle(color: kMuted, fontSize: 12)),
              ChoiceChip(
                  label: const Text('TF analisis'),
                  selected: Settings.zoneMode != 'htf',
                  onSelected: (_) async {
                    Settings.zoneMode = 'tf';
                    await Settings.save();
                    load();
                  }),
              ChoiceChip(
                  label: Text('TF zona gaya (${tfLabel((tradeStyles[Settings.style]![2] as List<String>).first)})'),
                  selected: Settings.zoneMode == 'htf',
                  onSelected: (_) async {
                    Settings.zoneMode = 'htf';
                    await Settings.save();
                    load();
                  }),
            ]),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final t in tfList)
                Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                        label: Text(t[1]),
                        selected: interval == t[0],
                        onSelected: (_) {
                          interval = t[0];
                          load();
                        })),
            ]),
          ),
          const SizedBox(height: 8),
          if (loading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
          if (err != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(err!, style: const TextStyle(color: kDown))),
          if (i == null && !loading && err == null && sigs.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(color: kS1, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
              child: const Column(children: [
                Icon(Icons.show_chart, size: 40, color: kAccent),
                SizedBox(height: 10),
                Text('Mulai analisis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                SizedBox(height: 4),
                Text('Ketik kode saham IDX, pair forex, atau indeks Deriv lalu tekan Muat, atau pilih chip di atas.',
                    textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 12.5)),
              ]),
            ),
          priceHeader(),
          if (i != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              decoration: BoxDecoration(color: kS1, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ChartToolbar(groups: [
                  ToolbarGroup('Chart', [
                    _statusChip(),
                  fc('Klasik', klasik, (v) {
                    klasik = v;
                    oMA = v;
                    oBB = v;
                    oSR = false;
                    oSMC = false;
                    oFib = false;
                    oMoon = false;
                    pVol = false;
                    pRSI = v;
                    pMACD = false;
                    pStoch = false;
                    pADX = v;
                    pAO = false;
                    if (!v) {
                      oMA = true;
                      oBB = true;
                      oSR = true;
                      oSMC = true;
                      pVol = true;
                      pRSI = true;
                      pMACD = true;
                    }
                  }),
                  fc('Bersih', !oMA && !oBB && !oSR, (v) {
                    oMA = !v;
                    oBB = !v;
                    oSR = !v;
                  }),
                    fc('Navigasi bebas', navFree, (v) => navFree = v),
                    fc('Crosshair', cross != null, (v) {
                      cross = (v && data.isNotEmpty) ? data.length - 1 : null;
                      crossPrice = null;
                      crossTag = null;
                    }),
                    fc('Snap level', crossSnap, (v) => crossSnap = v),
                    ActionChip(
                        label: const Text('Terbaru', style: TextStyle(fontSize: 12)),
                        tooltip: 'Ke candle terbaru',
                        visualDensity: VisualDensity.compact,
                        onPressed: _goLatest),
                    ActionChip(
                        label: const Text('Reset', style: TextStyle(fontSize: 12)),
                        tooltip: 'Reset tampilan',
                        visualDensity: VisualDensity.compact,
                        onPressed: _resetView),
                  ]),
                  ToolbarGroup('Indikator', [
                    fc('MA', oMA, (v) {
                      oMA = v;
                      if (!v) klasik = false;
                    }),
                    fc('Bollinger', oBB, (v) => oBB = v),
                    fc('RSI', pRSI, (v) => pRSI = v),
                    fc('MACD', pMACD, (v) => pMACD = v),
                    fc('Stoch', pStoch, (v) => pStoch = v),
                    fc('ADX/DMI', pADX, (v) => pADX = v),
                    fc('AO', pAO, (v) => pAO = v),
                    if (!fx) fc('Volume', pVol, (v) => pVol = v),
                  ]),
                  ToolbarGroup('SMC', [
                    fc('SMC', oSMC, (v) => oSMC = v),
                  ]),
                  if (htfTfsFor(interval).isNotEmpty)
                    ToolbarGroup('Trend Line HTF', [
                      fc('Mode: H4', tlH4 && !tlH1 && !tlM15, (v) => _tlMode(true, false, false)),
                      if (htfTfsFor(interval).contains('60m')) fc('Mode: H4+H1', tlH4 && tlH1 && !tlM15, (v) => _tlMode(true, true, false)),
                      if (htfTfsFor(interval).contains('15m')) fc('Mode: Semua', tlH4 && tlH1 && tlM15, (v) => _tlMode(true, true, true)),
                      if (htfTfsFor(interval).contains('4h'))
                        fc('H4', tlH4, (v) {
                          tlH4 = v;
                          _saveTl();
                          _htfTick();
                        }),
                      if (htfTfsFor(interval).contains('60m'))
                        fc('H1', tlH1, (v) {
                          tlH1 = v;
                          _saveTl();
                          _htfTick();
                        }),
                      if (htfTfsFor(interval).contains('15m'))
                        fc('M15', tlM15, (v) {
                          tlM15 = v;
                          _saveTl();
                          _htfTick();
                        }),
                      Tooltip(
                          message: 'BROKEN = candle close menembus garis sesuai kriteria mesin. WEAK = kualitas garis rendah. Ditampilkan redup.',
                          child: fc('BROKEN/WEAK', tlDim, (v) {
                            tlDim = v;
                            _saveTl();
                          })),
                      ActionChip(label: const Text('Info', style: TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact, onPressed: _htfHelp),
                    ]),
                  ToolbarGroup('Multi OB', [
                    fc('Multi OB', mobOn, (v) {
                      mobOn = v;
                      if (v) _mobTick();
                    }),
                    if (mobOn) ...[_mobPick(1), _mobPick(2), ActionChip(label: const Text('Info', style: TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact, onPressed: _mobHelp)],
                  ]),
                  ToolbarGroup('Hybrid MTF', [
                    fc('Hybrid MTF', hmtfOn, (v) {
                      hmtfOn = v;
                      if (v) _hmtfTick();
                    }),
                    if (hmtfOn) _hmtfPresetPick(),
                  ]),
                  ToolbarGroup('Tambahan', [
                    fc('S/R', oSR, (v) => oSR = v),
                    fc('Fib', oFib, (v) => oFib = v),
                    fc('Bulan', oMoon, (v) => oMoon = v),
                    fc('Confluence (obs.)', oConf, (v) => oConf = v),
                    fc('AMD (obs.)', oAmd, (v) => oAmd = v),
                  ]),
                ]),
                if (mobOn) MobStrip(tf1: mobTf1, tf2: mobTf2, s1: _mob.code == loadedCode ? _mob.source(mobTf1) : null, s2: _mob.code == loadedCode ? _mob.source(mobTf2) : null, overlaps: _mob.code == loadedCode ? _mobOverlaps().length : 0, failed: {for (final tf in [mobTf1, mobTf2]) if (_mob.code == loadedCode && _mob.error(tf) != null) tf}),
                if (hmtfOn)
                  HmtfStrip(
                      preset: hmtfPreset,
                      params: hmtfParams,
                      result: _hmtfResult(),
                      failed: {for (final tf in hmtfPreset.tfs) if (_hm.code == loadedCode && _hm.presetId == hmtfPreset.id && _hm.error(tf) != null) tf},
                      retryInfo: _hm.code == loadedCode && _hm.presetId == hmtfPreset.id ? _hm.retryText(hmtfPreset) : null,
                      exhausted: _hm.code == loadedCode && _hm.presetId == hmtfPreset.id && _hm.anyExhausted(hmtfPreset),
                      onRetry: () {
                        _hm.retryNow(hmtfPreset);
                        _hmtfTick();
                        setState(() {});
                      },
                      errors: {
                        for (final tf in hmtfPreset.tfs)
                          if (_hm.code == loadedCode && _hm.presetId == hmtfPreset.id && _hm.error(tf) != null) tf: _hm.error(tf)!
                      },
                      stale: _hm.code == loadedCode && _hm.anyStale,
                      onDetail: () => showHmtfDetail(context, hmtfPreset, hmtfParams, _hmtfResult()),
                      onParams: () => showHmtfParams(context, hmtfParams, (p) {
                            setState(() {
                              hmtfParams = p;
                              _hmMemo = null;
                            });
                            HmtfPrefs.saveParams(p);
                          })),
                if (_htfView() != null) HtfInfoStrip(insight: _htfView()!.insight, atrNote: atrNoteOf(i == null ? null : i.atr, interval)),
                if (oMA)
                  Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    const Text('MA:', style: TextStyle(fontSize: 12, color: kMuted)),
                    for (final m in const [5, 10, 20, 50, 200])
                      fc('$m', maSel.contains(m), (v) {
                        v ? maSel.add(m) : maSel.remove(m);
                        final s = (maSel.toList()..sort()).join(',');
                        SharedPreferences.getInstance().then((p) => p.setString('ui_ma', s));
                      }),
                  ]),
                const SizedBox(height: 6),
                chartArea(i),
              ]),
            ),
          ],
          if (fx && recoS != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              const Text('Arah analisis', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(width: 10),
              ChoiceChip(
                  label: const Text('Buy (Long)'), selected: !short, onSelected: (_) => setState(() => short = false)),
              const SizedBox(width: 8),
              ChoiceChip(
                  label: const Text('Sell (Short)'), selected: short, onSelected: (_) => setState(() => short = true)),
            ]),
          ],
          const SizedBox(height: 10),
          ...lockedCards(),
          for (final k in Ui.order)
            if (Ui.on[k] ?? true) ...[
              if (section(k, r, tech, fu, green) case final Widget w) w,
            ],
          if (i != null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                  'Hijau = sinyal bullish terpenuhi, merah = tidak terpenuhi/bearish. '
                  'Deteksi pola bersifat heuristik, bukan rekomendasi investasi.',
                  style: TextStyle(fontSize: 11, color: Colors.white38)),
            ),
        ]),
      ),
    );
  }
}

/// Penghubung ke plugin flutter_overlay_window (parameter jendela sama seperti sebelumnya).
class _PluginOverlayApi implements OverlayApi {
  @override
  Future<bool> isActive() async => await FlutterOverlayWindow.isActive();

  @override
  Future<bool> permitted() async {
    var ok = await FlutterOverlayWindow.isPermissionGranted();
    if (!ok) ok = (await FlutterOverlayWindow.requestPermission()) ?? false;
    return ok;
  }

  @override
  Future<void> show() => FlutterOverlayWindow.showOverlay(
      enableDrag: true,
      overlayTitle: 'Saham Teori',
      overlayContent: 'Indikator forex aktif',
      alignment: OverlayAlignment.topRight,
      height: ovH(ovWidths[Settings.ovStep]),
      width: ovWidths[Settings.ovStep]);

  @override
  Future<void> close() async {
    await FlutterOverlayWindow.closeOverlay();
  }

  @override
  Future<void> share(String message) async {
    await FlutterOverlayWindow.shareData(message);
  }

  @override
  Stream<dynamic> get messages => overlayBus.stream; // bukan overlayListener langsung: single-subscription
}

/// Pembungkus tipis: skala harga kanan membaca mn/mx dari PricePainter terakhir (sama persis dengan y()).
class _ScaleProxy extends CustomPainter {
  final PriceView v;
  final double? last;
  final bool up;
  final double? crossPrice;
  _ScaleProxy(this.v, this.last, this.up, this.crossPrice);
  @override
  void paint(Canvas canvas, Size size) {
    if (!v.ok) return;
    PriceScalePainter(mn: v.mn, mx: v.mx, last: last, lastUp: up, crossY: crossPrice == null ? null : yAtPrice(crossPrice!, v.h, v.mn, v.mx), crossPrice: crossPrice)
        .paint(canvas, Size(size.width, v.h));
  }

  @override
  bool shouldRepaint(covariant CustomPainter o) => true;
}
