import 'notiflog.dart';
import 'chart_mirror.dart';
import 'dart:async';
import 'package:app_launcher/app_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'data.dart';
import 'deriv.dart';
import 'bollinger.dart';
import 'harmonic.dart';
import 'session.dart';
import 'decision.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'indicators.dart';
import 'journal.dart';
import 'mtf.dart';
import 'confirm.dart';
import 'rsidiv.dart';
import 'near.dart';
import 'notifier.dart';
import 'position.dart';
import 'smc.dart';
import 'store.dart';
import 'widget_sync.dart';
import 'zonealert.dart';
import 'zonectx.dart';
import 'theories.dart';

/// Ambil candle terbaru saja lalu gabungkan ke data lama (hemat data untuk auto-refresh).
/// Gabungkan candle terbaru ke data yang ada. [src] = sumber data saat pemuatan awal ('Deriv'/'Yahoo'): bila sumber
/// berganti di tengah jalan (mis. Deriv gagal setelah HP terkunci lalu jatuh ke Yahoo futures yang selisih ±30 poin),
/// hasilnya null supaya dua sumber tidak dicampur dalam satu deret.
Future<List<Candle>?> mergeRecent(List<Candle> d, String code, String iv, {String? src}) async {
  final rc = isIntraday(iv) ? '1d' : (iv == '1wk' ? '3mo' : '5d');
  List<Candle> r;
  try {
    // data awal dari Deriv: tetap Deriv (tanpa jatuh ke Yahoo); gagal = data lama ditahan (hasil null)
    r = await fetchCandles(code, range: iv == '4h' ? '5d' : rc, interval: iv, strict: src == 'Deriv' || src == 'Biquote');
  } catch (_) {
    if (src == 'Deriv' || src == 'Biquote') return null;
    rethrow;
  }
  if (iv == '4h' && r.length > 2) r = r.sublist(1); // bucket pertama dari jendela 5 hari bisa tidak lengkap
  if (src != null && dataSrc[code] != src) return null;
  if (r.isEmpty) return d;
  final t0 = r.first.t;
  return [...d.where((c) => c.t.isBefore(t0)), ...r];
}

/// Pilihan lebar jendela melayang (dp); tinggi = 70% lebar.
/// Indeks 0 = "Titik": hanya bulatan warna status (52 dp), tidak menutupi layar.
const ovWidths = [52, 250, 300, 360, 430, 500];
const ovNames = ['Titik (bulatan status)', 'Kecil', 'Sedang', 'Besar', 'Lebih besar', 'Maksimal'];
int ovH(int w) => w <= 60 ? w : (w * 0.85).round();

/// Warna bulatan menurut status setup.
Color ovDotColor(String? st, Color fallback) {
  switch (st) {
    case 'SIAP':
      return Colors.greenAccent;
    case 'TUNGGU KONFIRMASI':
      return Colors.amber;
    case 'MENUNGGU ZONA':
      return Colors.lightBlueAccent;
    case 'BENTROK HTF':
    case 'TAHAN: BERITA':
      return Colors.redAccent;
    case 'PASAR TUTUP':
    case 'TIDAK ADA SETUP':
      return Colors.white38;
  }
  return fallback;
}

/// Pilihan isi indikator melayang (disimpan, dibaca ulang oleh jendela melayang).
class OvOpts {
  static const names = {
    'verdict': 'Sinyal BUY/SELL & jumlah teori',
    'zones': 'Zona Buy/Sell + stop',
    'smc': 'Struktur SMC',
    'setup': 'Setup SMC (entry/SL/TP)',
    'status': 'Status setup (SIAP/MENUNGGU/...)',
    'score': 'Skor kualitas setup',
    'htf': 'Timeframe besar & konfirmasi',
    'checks': 'Ringkasan checklist',
    'notes': 'Peringatan pasar (sesi/berita/volatilitas)',
    'reco': 'Kondisi rekomendasi (Kuat/Netral/Lemah)',
    'levels': 'Level PDH/PDL/Asia',
    'bb': 'Ringkasan Bollinger Band (status & setup)',
    'rsidiv': 'RSI divergence (regular/hidden)',
    'harmonic': 'Pola Harmonic (Butterfly): PRZ & entry',
    'sesi': 'Sesi pasar (London/NY) & kualitasnya',
    'pos': 'Posisi terkunci (R berjalan)',
    'limit': 'Batas rugi harian',
  };
  static const defaults = {'verdict', 'zones', 'reco', 'smc', 'setup', 'status', 'score', 'notes', 'pos', 'limit'};
  static final Set<String> cur = {...defaults};

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final l = p.getStringList('ov_opts');
      if (l != null) {
        cur
          ..clear()
          ..addAll(l.where(names.containsKey));
        if (!(p.getBool('ov_bb_init') ?? false)) {
          cur.add('bb'); // pilihan baru: aktifkan sekali, bisa dimatikan lewat Isi indikator
          await p.setBool('ov_bb_init', true);
          await p.setStringList('ov_opts', cur.toList());
        }
        if (!(p.getBool('ov_hm_init') ?? false)) {
          cur.add('harmonic');
          await p.setBool('ov_hm_init', true);
          await p.setStringList('ov_opts', cur.toList());
        }
      }
    } catch (_) {}
  }

  static Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('ov_opts', cur.toList());
    } catch (_) {}
  }
}

/// Tinggi jendela (dp) menurut lebar dan perkiraan jumlah baris isi.
int ovHeightFor(int w, double lines) => ((46 + lines * 15.5) * (w / 232) + 26).round().clamp(110, 1100).toInt();

class FxSnap {
  final double price, chg, buyIdeal, buyStop, sellIdeal, sellStop, buyT1, sellT1;
  final int bull, bear, total;
  final DateTime at;
  final String smcLine, smcSetup;
  final Smc? sm;
  final BbResult? bb; // ringkasan Bollinger Band (null = data kurang)
  final List<RsiDiv> rdv; // RSI divergence aktif (kosong = tidak ada)
  FxSnap(this.price, this.chg, this.buyIdeal, this.buyStop, this.sellIdeal, this.sellStop, this.bull,
      this.bear, this.total, this.at,
      {this.smcLine = '', this.smcSetup = '', this.sm, this.buyT1 = 0, this.sellT1 = 0, this.bb, this.rdv = const []});
  double get ratio => total == 0 ? 0 : bull / total;
  double get bearRatio => total == 0 ? 0 : bear / total;
  String get verdict => ratio >= 0.6 ? 'BUY' : (bearRatio >= 0.6 ? 'SELL' : 'NETRAL');
  Color get color => verdict == 'BUY' ? Colors.greenAccent : (verdict == 'SELL' ? Colors.redAccent : Colors.amber);
}

FxSnap fxSnapshot(List<Candle> all, {SmcHold? hold, List<Candle>? zd, String? iv, String? code}) {
  // analisis dari candle close; harga live (candle berjalan) hanya untuk harga & posisi terhadap zona
  final d = (iv != null && code != null) ? closedOnly(all, iv, code) : all;
  final x = Indicators(d);
  swingOverride = autoSwing(d);
  final s = analyze(d, x, Fund(), forex: true);
  // zona (rekomendasi) dari TF zona bila metode itu dipilih; indikator tetap dari TF analisis
  final zx = zd == null ? x : Indicators(zd);
  final zdd = zd ?? d;
  final zs = zd == null ? s : (() { swingOverride = autoSwing(zdd); return analyze(zdd, zx, Fund(), forex: true); })();
  final lr = recommend(zdd, zx, zs);
  final sr = recommendShort(zdd, zx, zs);
  final bull = s.where((e) => e.ok).length;
  final n = all.length;
  final prev = all[n - 2].c;
  final sm0 = analyzeSmc(d, live: all.last.c);
  final sm = hold == null ? sm0 : hold.apply(sm0);
  var line = '', setup = '';
  if (sm != null) {
    final b = sm.breaks.isEmpty ? '' : ' • ${sm.breaks.last.label}';
    line = 'SMC ${sm.trendName}$b • ${sm.zoneName}';
    final u = sm.setup;
    if (u != null) {
      setup = 'SMC ${u.buy ? 'Buy' : 'Sell'} ${f0(u.entry)}  SL ${f0(u.sl)}  TP ${f0(u.tp1)}${u.inZone ? '  (di zona)' : ''}';
    }
  }
  BbResult? bbr;
  try {
    bbr = detectBb(all, gold: (code ?? '').startsWith('XAU')); // Bollinger menilai sendiri candle berjalan vs close, jadi memakai daftar lengkap
  } catch (_) {}
  var rdv = <RsiDiv>[];
  try {
    rdv = rsiDivergences(d);
  } catch (_) {}
  return FxSnap(all.last.c, prev == 0 ? 0 : (all.last.c - prev) / prev * 100, lr.ideal, lr.stop, sr.ideal, sr.stop,
      bull, s.where((e) => e.bear).length, s.length, DateTime.now(),
      smcLine: line, smcSetup: setup, sm: sm, buyT1: lr.t1, sellT1: sr.t1, bb: bbr, rdv: rdv);
}

String hms(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

/// Tampilan jendela melayang. Berjalan di isolate terpisah: mengambil & menganalisis data sendiri,
/// jadi tetap hidup saat aplikasi utama di latar belakang. Konfigurasi dikirim aplikasi: "KODE|interval|detik".
/// Satu-satunya pintu ke `FlutterOverlayWindow.overlayListener` (stream single-subscription) di engine ini.
final overlayBus = OverlayBus(() => FlutterOverlayWindow.overlayListener);

class FxOverlay extends StatefulWidget {
  const FxOverlay({super.key});
  @override
  State<FxOverlay> createState() => _FxOverlayState();
}

class _FxOverlayState extends State<FxOverlay> {
  String code = 'EURUSD', iv = '15m';
  String? dSrc; // sumber data deret candle saat ini
  int sec = 10;
  List<Candle> d = [];
  List<Candle>? zd; // candle TF zona (metode zona), null = pakai d
  FxSnap? snap;
  Map<bool, ZoneCtx> zctx = {}; // konteks zona beli (true) / jual (false)
  Butterfly? bfly; // pola harmonic aktif (null = belum ada)
  String? err;
  Timer? timer;
  bool busy = false;
  int step = Settings.ovStep;
  int prevStep = 3; // ukuran sebelum diubah ke Titik (dipakai saat bulatan diketuk)
  String lastMainStep = '';
  StreamSubscription? sub;
  // Chart Mirror (hanya penerima/penggambar; tidak menjalankan analisis dan tidak mengambil data)
  final cm = ChartMirrorReceiver();
  bool _cmWas = false;
  SetupEval? ev;
  DateTime? evAt;
  bool evBusy = false;
  List<LockedPos> posList = [];
  String? limit;
  int lastW = 0, lastH = 0;
  final colKey = GlobalKey();
  final hold = SmcHold();
  String? lockMsg;
  String? gateNote; // alasan notifikasi SIAP ditahan / terkirim (ditampilkan di baris bawah overlay)
  String? lastStatus;
  final _np = FlutterLocalNotificationsPlugin();

  /// Alarm saat status berubah menjadi SIAP: getar + suara + notifikasi (jendela melayang aktif = real-time).
  final Map<String, int> _siapAt = {}; // pendinginan SIAP per instrumen|TF|arah (dalam isolate ini)

  /// SIAP dari jendela melayang memakai gerbang yang sama dengan notifikasi latar belakang:
  /// saklar SIAP, skor minimal, keputusan akhir, jarak ke zona, konfirmasi searah (TF ini dan TF kecil),
  /// serta pendinginan 3 candle per arah agar tidak beruntun saat harga menembus zona demi zona.
  bool _siapBusy = false; // cegah dua pemeriksaan SIAP berjalan bersamaan (bisa kembar)

  Future<void> _maybeAlertSiap(String c, String i0, SetupEval e, List<Candle> nd, Smc sm) async {
    if (_siapBusy) return;
    _siapBusy = true;
    try {
      final u = sm.setup;
      if (u == null || e.status != 'SIAP') return;
      String? hold;
      final p = await SharedPreferences.getInstance();
      await p.reload();
      if (!(p.getBool('ns_on') ?? true)) {
        gateNote = 'notif: saklar SIAP mati';
        return;
      }
      if ((e.score ?? 0) < (p.getInt('ns_min') ?? 60)) {
        gateNote = 'notif ditahan: skor < minimal';
        return;
      }
      if (decide(e, u, session: hasFxSessions(c) ? fxSession(c, DateTime.now()) : null, dayLimit: await Journal.dailyLimit()).level != 2) {
        gateNote = 'notif ditahan: keputusan akhir bukan MASUK';
        return;
      }
      final live = snap?.price ?? nd.last.c;
      if (!NearGate.near(live, u.lo, u.hi, sm.atr, await NearGate.lim())) {
        gateNote = 'notif ditahan: harga jauh dari zona';
        return;
      }
      hold = Confirm.gate(u.buy, nd, live);
      if (hold != null) {
        gateNote = 'notif ditahan: $hold';
        return;
      }
      hold = await ltfGate(c, i0, u.buy, live);
      if (hold != null) {
        gateNote = 'notif ditahan: $hold';
        return;
      }
      final key = '$c|$i0|${u.buy ? 'B' : 'S'}';
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = _siapAt[key];
      if (last != null && now - last < ivDur(i0).inMilliseconds * 3) {
        gateNote = 'notif: pendinginan 3 candle';
        return;
      }
      _siapAt[key] = now;
      gateNote = 'notif SIAP terkirim ${hms(DateTime.now())}';
      await _alertSiap(c, i0, e, u, live, sm.atr);
    } catch (_) {
    } finally {
      _siapBusy = false;
    }
  }

  Future<void> _alertSiap(String c, String i0, SetupEval e, SmcSetup u, double live, double atr) async {
    try {
      for (var k = 0; k < 3; k++) {
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
        await Future.delayed(const Duration(milliseconds: 350));
      }
    } catch (_) {}
    try {
      await _np.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
 await NotifLog.show(_np, 
          6001,
          '$c ${tfLabel(i0)}: SIAP${e.score == null ? '' : ' (skor ${e.score})'}',
          '${u.buy ? 'BUY' : 'SELL'} • ${entryPlanText(u, live, atr, (x) => x.toStringAsFixed(decFor(c)))}',
          const NotificationDetails(
              android: AndroidNotificationDetails('overlay_alert', 'Alarm indikator melayang',
                  channelDescription: 'Status setup berubah menjadi SIAP saat indikator melayang aktif',
                  importance: Importance.max,
                  priority: Priority.high)));
    } catch (_) {}
  }

  Future<void> _lock(SmcSetup u) async {
    try {
      await Positions.add(LockedPos.fromSetup(code, iv, u));
      posList = (await Positions.all()).where((p) => p.code == code && !p.auto).toList();
      lockMsg = 'Setup dikunci ✓';
      try {
        await Notifier.reschedule();
      } catch (_) {}
    } catch (_) {
      lockMsg = 'Gagal mengunci';
    }
    if (mounted) setState(() {});
    Timer(const Duration(seconds: 3), () {
      lockMsg = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    OvOpts.load();
    sub = overlayBus.stream.listen(_onData); // sumber plugin hanya didengarkan sekali (lihat OverlayBus)
    cm.sendBack = (m) {
      Future.sync(() => FlutterOverlayWindow.shareData(m)).catchError((_) {});
    };
    cm.addListener(() {
      if (cm.active != _cmWas && mounted) {
        _cmWas = cm.active;
        lastW = 0;
        lastH = 0;
        setState(() {});
      }
    });
    for (final ms in [300, 1500, 3500]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (mounted && cm.snap == null) cm.hello();
      });
    }
    // muat pengaturan (termasuk selaras harga broker) sebelum pengambilan data pertama
    Settings.load().catchError((_) {}).whenComplete(() {
      if (mounted) _restart();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    cm.dispose();
    super.dispose();
  }

  void _onData(dynamic e) {
    final raw = e.toString();
    if (raw.startsWith(cmPrefix)) {
      cm.handle(raw);
      return;
    }
    final p = raw.split('|');
    if (p.length < 3) return;
    if (p.length > 4) {
      OvOpts.cur
        ..clear()
        ..addAll(p[4].split(',').where(OvOpts.names.containsKey));
      if (mounted) setState(() {});
    }
    if (p.length > 3 && p[3] != lastMainStep) {
      lastMainStep = p[3];
      step = (int.tryParse(p[3]) ?? step).clamp(0, ovWidths.length - 1).toInt();
    }
    final s = (int.tryParse(p[2]) ?? 10).clamp(3, 120).toInt();
    if (p[0] == code && p[1] == iv && s == sec && snap != null) return;
    if (p[0] != code || p[1] != iv) {
      d = [];
      snap = null;
      ev = null;
      evAt = null;
      lastStatus = null;
      hold.reset();
    }
    code = p[0];
    iv = p[1];
    sec = s;
    _restart();
  }

  void _resize(int delta) {
    final n = (step + delta).clamp(0, ovWidths.length - 1).toInt();
    if (n == step) return;
    if (n == 0) prevStep = step;
    lastW = 0;
    lastH = 0;
    setState(() => step = n);
    try {
      FlutterOverlayWindow.resizeOverlay(ovWidths[n], ovH(ovWidths[n]), true);
    } catch (_) {}
  }

  void _restart() {
    timer?.cancel();
    _tick();
    timer = Timer.periodic(Duration(seconds: sec), (_) => _tick());
  }

  Future<void> _tick() async {
    if (busy) return;
    busy = true;
    final c0 = code, i0 = iv;
    try {
      // ikuti perubahan aplikasi trading pintasan yang diatur di aplikasi utama
      final sp = await SharedPreferences.getInstance();
      await sp.reload();
      final ta = sp.getString('s_tapp') ?? '';
      if (ta != Settings.tradeApp) {
        Settings.tradeApp = ta;
        if (mounted) setState(() {});
      }
      // ikuti gaya trading dan metode zona dari aplikasi utama
      Settings.style = sp.getString('s_style') ?? Settings.style;
      Settings.zoneMode = sp.getString('s_zmode') ?? Settings.zoneMode;
    } catch (_) {}
    try {
      List<Candle> nd;
      String? warn;
      if (d.isEmpty) {
        nd = await fetchCandles(c0, range: rangeFor(i0), interval: i0);
        dSrc = dataSrc[c0];
      } else {
        final m = await mergeRecent(d, c0, i0, src: dSrc);
        if (m != null) {
          nd = m;
        } else if (dSrc == 'Yahoo' && dataSrc[c0] == 'Deriv') {
          // sebelumnya data cadangan (Yahoo), sekarang Deriv pulih: muat ulang penuh dari Deriv
          nd = await fetchCandles(c0, range: rangeFor(i0), interval: i0);
          dSrc = dataSrc[c0];
        } else {
          nd = d; // Deriv gagal sementara: pertahankan data lama, jangan campur dengan Yahoo
          warn = 'Deriv gagal, data tertahan${derivLastErr.isEmpty ? '' : ' (${derivLastErr.length > 40 ? derivLastErr.substring(0, 40) : derivLastErr})'}';
        }
      }
      if (c0 != code || i0 != iv) {
        busy = false;
        return;
      }
      if (nd.length > 1500) nd = nd.sublist(nd.length - 1500);
      if (nd.length < 80) throw Exception('data kurang');
      d = nd;
      List<Candle>? zc;
      try {
        zc = await zoneCandles(c0, i0);
      } catch (_) {}
      if (zc == null && zoneIvFor(i0) != null) {
        // TF zona gagal diambil: tetap pakai zona TF besar yang terakhir, jangan berganti diam-diam ke TF analisis
        zc = zd;
        if (zc == null) warn = 'Zona TF ${tfLabel(zoneIvFor(i0)!)} belum terambil (batas data Deriv), zona sementara dari TF analisis';
      }
      zd = zc;
      final sn = fxSnapshot(nd, hold: hold, zd: zc, iv: i0, code: c0);
      snap = sn;
      try {
        final ndc = closedOnly(nd, i0, c0);
        final zz = ZoneAlert.zones(c0, zc ?? ndc, zc == null ? i0 : (zoneIvFor(i0) ?? i0), nd);
        final m = <bool, ZoneCtx>{};
        for (final z in zz) {
          m[z.buy] = await zoneContext(c0, i0, z, zc ?? ndc, ndc);
        }
        zctx = m;
      } catch (_) {}
      try {
        bfly = await Bfly.find(c0, i0, closedOnly(nd, i0, c0));
      } catch (_) {
        bfly = null;
      }
      err = warn;
      WidgetSync.push(c0, i0, nd, ev: ev, verdict: sn.verdict, su: sn.sm?.setup); // widget layar utama ikut segar selama indikator aktif
      final o = OvOpts.cur;
      if (o.contains('pos') || o.contains('limit')) {
        try {
          await OvOpts.load();
          await Positions.sync(c0, i0, nd);
          posList = (await Positions.all()).where((p) => p.code == c0 && !p.auto).toList();
          limit = await Journal.dailyLimit();
        } catch (_) {}
      }
      final needEval = ['status', 'score', 'htf', 'checks', 'notes'].any(o.contains);
      if (needEval && sn.sm != null && !evBusy && (evAt == null || DateTime.now().difference(evAt!).inSeconds >= 3)) {
        evBusy = true;
        _runEval(c0, i0, closedOnly(nd, i0, c0), sn.sm!);
      }
    } catch (_) {
      err = 'Gagal ambil data';
    }
    busy = false;
    if (mounted) setState(() {});
  }

  Future<void> _runEval(String c0, String i0, List<Candle> nd, Smc sm) async {
    try {
      final e = await evaluateSetup(c0, i0, nd, sm);
      if (e.status == 'SIAP' && sm.setup != null) await Positions.autoLog(c0, i0, sm.setup!, e.score, e.feats);
      if (c0 == code && i0 == iv) {
        final was = lastStatus;
        ev = e;
        evAt = DateTime.now();
        lastStatus = e.status;
        if (d.isNotEmpty && snap != null) WidgetSync.push(c0, i0, d, ev: e, verdict: snap!.verdict, su: snap!.sm?.setup);
        if (e.status == 'SIAP') _maybeAlertSiap(c0, i0, e, nd, sm);
        if (d.isNotEmpty) {
          ZoneAlert.check(c0, i0, closedOnly(d, i0, c0), live: true, recent: d);
          Bfly.check(c0, i0, closedOnly(d, i0, c0), live: true);
          Bband.check(c0, i0, d, live: true);
        }
      }
    } catch (_) {}
    evBusy = false;
    if (mounted) setState(() {});
  }

  /// Buka aplikasi lain dari jendela melayang (butuh izin tampil di atas aplikasi lain, sudah dipakai jendela ini).
  Future<void> _openApp(String pkg) async {
    await AppLauncher.open(pkg);
  }

  @override
  Widget build(BuildContext context) {
    priceDec = decFor(code);
    final s = snap;
    final col = s?.color ?? Colors.white38;
    const small = TextStyle(fontSize: 12, color: Colors.white);
    final rows = <Widget>[];
    var lines = 3.0; // judul + harga + footer
    void add(Widget w, [double l = 1]) {
      rows.add(w);
      lines += l;
    }

    Widget t(String x, Color c, {bool bold = false, double size = 11}) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(x, style: TextStyle(fontSize: size, color: c, fontWeight: bold ? FontWeight.bold : FontWeight.normal)));
    if (step == 0) {
      lastW = 0;
      lastH = 0;
      final dc = ovDotColor(ev?.status, col);
      return Material(
        color: Colors.transparent,
        child: Center(
          child: GestureDetector(
            onTap: () => _resize(prevStep - step),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  color: dc,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black54, width: 2),
                  boxShadow: [BoxShadow(color: dc.withOpacity(0.6), blurRadius: ev?.status == 'SIAP' ? 10 : 3)]),
            ),
          ),
        ),
      );
    }
    // Chart Mirror aktif: tampilkan grafik hasil sinkron (mesin indikator lama di atas tetap berjalan di belakang layar).
    if (cm.active) {
      return ChartMirrorView(rx: cm, onResize: _resize, onMinimize: () => _resize(-step), onClose: () async {
        await Future.delayed(const Duration(milliseconds: 150)); // beri waktu pesan GONE terkirim ke halaman Analisis
        FlutterOverlayWindow.closeOverlay();
      });
    }
    final o = OvOpts.cur;
    if (s != null) {
      final e = ev;
      if (o.contains('verdict')) {
        add(Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(8)),
                  child: Text(s.verdict, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black))),
              const SizedBox(width: 8),
              Text('▲${s.bull}  ▼${s.bear}  /${s.total}', style: small),
            ])), 1.6);
      }
      if (o.contains('zones')) {
        add(t('Buy ${f0(s.buyIdeal)}  SL ${f0(s.buyStop)}  TP ${f0(s.buyT1)}', Colors.greenAccent));
        add(t('Sell ${f0(s.sellIdeal)}  SL ${f0(s.sellStop)}  TP ${f0(s.sellT1)}', Colors.redAccent));
      }
      if (o.contains('reco') && d.isNotEmpty) {
        Color rc(bool buy, String lb) => lb == 'Kuat' ? (buy ? Colors.greenAccent : Colors.redAccent) : (lb == 'Netral' ? Colors.amber : Colors.white54);
        final zs = ZoneAlert.zones(code, zd ?? closedOnly(d, iv, code), zd == null ? iv : (zoneIvFor(iv) ?? iv), d);
        if (zs.isNotEmpty) {
          add(
              Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Wrap(spacing: 8, children: [
                    for (final z in zs)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('${z.buy ? 'Beli' : 'Jual'}: ${z.label} ${z.score}/${z.total}',
                            style: TextStyle(fontSize: 11, color: rc(z.buy, z.label), fontWeight: FontWeight.bold)),
                        const SizedBox(width: 4),
                        Builder(builder: (_) {
                          final zu = zoneSetup(z);
                          final locked = posList.any((p) =>
                              p.active && p.iv == iv && p.buy == zu.buy && (p.entry - zu.entry).abs() < 0.5 * ((zu.entry - zu.sl).abs() + 1e-9));
                          return GestureDetector(
                              onTap: locked ? null : () => _lock(zu),
                              child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: locked ? Colors.white24 : Colors.cyanAccent)),
                                  child: Text(locked ? '🔒✓' : '🔒',
                                      style: TextStyle(fontSize: 10, color: locked ? Colors.white54 : Colors.cyanAccent))));
                        }),
                      ]),
                  ])),
              1.2);
          for (final z in zs) {
            final cx = zctx[z.buy];
            if (cx == null) continue;
            add(t('${z.buy ? 'Beli' : 'Jual'}: ${cx.short}', cx.dead || cx.htfOk == false ? Colors.amber : Colors.white54), 1.0);
          }
        }
      }
      if (o.contains('smc') && s.smcLine.isNotEmpty) add(t(s.smcLine, Colors.lightBlueAccent, bold: true), 1.5);
      if (o.contains('setup') && s.smcSetup.isNotEmpty) add(t(s.smcSetup, Colors.lightBlueAccent), 1.5);
      if (o.contains('status')) {
        if (e == null) {
          add(t('Status: memeriksa timeframe lain...', Colors.white54));
        } else {
          final c = e.status == 'SIAP' ? Colors.greenAccent : (e.status == 'BENTROK HTF' || e.status == 'PASAR TUTUP' ? Colors.redAccent : Colors.amber);
          add(t('Status: ${e.status}', c, bold: true, size: 12));
          final dd = decide(e, s.sm?.setup,
              session: hasFxSessions(code) ? fxSession(code, DateTime.now()) : null, dayLimit: limit);
          add(t('➜ KEPUTUSAN: ${dd.label}', dd.color, bold: true, size: 12));
        }
      }
      if (o.contains('score') && e?.score != null) {
        final sc = e!.score!;
        final c = sc >= 70 ? Colors.greenAccent : (sc >= 45 ? Colors.amber : Colors.redAccent);
        add(
            Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Skor $sc/100 (${e.label})', style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(value: sc / 100, minHeight: 4, color: c, backgroundColor: Colors.white12)),
                ])),
            1.6);
      }
      if (o.contains('htf') && e != null) {
        if (e.htf.isNotEmpty) add(t('TF besar: ${e.htf.map((h) => h.name).join(' • ')}', Colors.white70), 2);
        if (e.ltfIv != null && e.ltfOk != null) {
          add(t('CHoCH/MSS ${tfLabel(e.ltfIv!)}: ${e.ltfOk! ? 'sudah ✓' : 'belum'}', e.ltfOk! ? Colors.greenAccent : Colors.white54));
        }
      }
      if (o.contains('checks') && e != null && e.checks.isNotEmpty) {
        final okN = e.checks.where((x) => x.ok == true).length;
        final bad = e.checks.where((x) => x.ok == false).map((x) => x.name).toList();
        add(t('Checklist $okN/${e.checks.length}${bad.isEmpty ? ' ✓' : ''}', okN >= e.checks.length - 2 ? Colors.greenAccent : Colors.amber, bold: true));
        if (bad.isNotEmpty) add(t('❌ ${bad.take(4).join(' • ')}', Colors.redAccent), 2);
      }
      if (o.contains('notes') && e != null) {
        for (final n in e.notes.take(2)) {
          add(t('⚠ $n', Colors.amber, size: 10), 2.5);
        }
      }
      if (o.contains('sesi') && hasFxSessions(code)) {
        final fs = fxSession(code, DateTime.now());
        add(t('🕒 ${fs.short}', fs.penalty > 0 ? Colors.amber : Colors.lightGreenAccent, size: 10), 2.5);
        add(t(fs.next, Colors.white54, size: 9), 1);
      }
      if (o.contains('levels') && s.sm != null && s.sm!.lvls.isNotEmpty) {
        add(t(s.sm!.lvls.map((l) => '${l.tag} ${f0(l.p)}${l.swept ? '✓' : ''}').join(' • '), Colors.orangeAccent, size: 10), 2.5);
      }
      if (o.contains('bb') && s.bb != null) {
        final r = s.bb!;
        add(t('BB ${r.state.toLowerCase()}${r.flatLen > 0 ? ' (${r.flatLen} candle)' : ''} • ${r.widthText}', Colors.cyanAccent, bold: true, size: 11), 1.3);
        add(t('Top ${f0(r.up)} • Mid ${f0(r.mid)} • Low ${f0(r.lo)} • ${r.above ? 'di atas' : 'di bawah'} Mid', Colors.white54, size: 10), 1.2);
        if (r.setups.isEmpty) {
          add(t('Setup BB: belum ada', Colors.white38, size: 10));
        } else {
          for (final b in r.setups) {
            add(t('${b.buy ? '🟢 BUY' : '🔴 SELL'} ${b.name}\nEntry ${f0(b.entry)} • SL ${f0(b.sl)} • TP ${f0(b.tp)}', b.buy ? Colors.greenAccent : Colors.redAccent, size: 11), 2.6);
          }
        }
      }
      if (o.contains('rsidiv')) {
        if (s.rdv.isEmpty) {
          add(t('RSI divergence: belum ada', Colors.white38, size: 10));
        } else {
          for (final x in s.rdv) {
            add(t('${x.bull ? '🟢' : '🔴'} RSI ${x.name} • RSI ${x.r1.toStringAsFixed(0)}→${x.r2.toStringAsFixed(0)}', x.bull ? Colors.greenAccent : Colors.redAccent, size: 11), 1.5);
          }
        }
      }
      if (o.contains('harmonic')) {
        final h = bfly;
        if (h == null) {
          add(t('🦋 Harmonic: belum ada Butterfly valid', Colors.white38, size: 10));
        } else {
          final hc = h.bull ? Colors.greenAccent : Colors.redAccent;
          add(t('🦋 ${h.name} • ${h.state}${h.confirmed ? ' ✓ terkonfirmasi' : ' (belum konfirmasi)'}', hc, bold: true, size: 11), 1.5);
          add(t('PRZ ${f0(h.przLo)}–${f0(h.przHi)} • Entry ${f0(h.entry)} • SL ${f0(h.sl)} • TP1 ${f0(h.tp1)} • RR 1:${h.rr.toStringAsFixed(1)}${h.rrOk ? '' : ' (di bawah batas)'}', hc, size: 10), 2.4);
        }
      }
      if (o.contains('pos')) {
        for (final p in posList.where((p) => p.iv == iv || p.active)) {
          final live = liveR(p, s.price);
          final c = p.status == 'TP1' ? Colors.greenAccent : (p.status == 'SL' || p.status == 'BATAL' ? Colors.redAccent : Colors.cyanAccent);
          final r = p.status == 'AKTIF' ? ' ${live >= 0 ? '+' : ''}${live.toStringAsFixed(2)}R' : (p.closeR != null ? ' ${p.closeR! >= 0 ? '+' : ''}${p.closeR!.toStringAsFixed(1)}R' : '');
          add(t('🔒 ${p.buy ? 'BUY' : 'SELL'} ${p.status}$r', c, bold: true, size: 12));
          add(t('SL ${f0(p.sl)} • TP ${f0(p.tp1)}', Colors.white70, size: 10));
          if (p.iv == iv) {
            final w = posWarnings(p, s.sm, d);
            if (w.isNotEmpty) add(t('⚠ ${w.first}', Colors.amber, size: 10), 3);
          }
        }
      }
      if (o.contains('limit') && limit != null) add(t('⛔ $limit', Colors.redAccent, bold: true, size: 10), 2.5);
    }
    if (s != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final rb = colKey.currentContext?.findRenderObject();
        if (rb is! RenderBox || !rb.hasSize) return;
        final w = ovWidths[step];
        final h = (rb.size.height * (w / 232) + 22).round().clamp(90, 1100).toInt();
        if ((w - lastW).abs() > 0 || (h - lastH).abs() > 3) {
          lastW = w;
          lastH = h;
          try {
            FlutterOverlayWindow.resizeOverlay(w, h, true);
          } catch (_) {}
        }
      });
    }
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            color: const Color(0xEB0F1A1A),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: col, width: 1.5)),
        child: s == null
            ? Center(
                child: Text(err ?? 'Memuat $code...',
                    style: const TextStyle(color: Colors.white70, fontSize: 13)))
            : FittedBox(
                fit: BoxFit.contain,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 232,
                  child: Column(key: colKey, crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      InkWell(
                          onTap: () => _openApp(''),
                          child: const Padding(
                              padding: EdgeInsets.only(right: 5),
                              child: Icon(Icons.candlestick_chart, size: 16, color: Colors.tealAccent))),
                      if (Settings.tradeApp.isNotEmpty)
                        InkWell(
                            onTap: () => _openApp(Settings.tradeApp),
                            child: const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.open_in_new, size: 16, color: Colors.lightBlueAccent))),
                      Expanded(
                          child: Text('$code · ${tfLabel(iv)}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white))),
                      InkWell(
                          onTap: () => _resize(-1),
                          child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.remove_circle_outline, size: 20, color: Colors.white70))),
                      InkWell(
                          onTap: () => _resize(1),
                          child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(Icons.add_circle_outline, size: 20, color: Colors.white70))),
                      InkWell(
                          onTap: () async {
                            cm.notifyGone(); // beri tahu halaman Analisis (Chart Mirror) bahwa jendela ditutup
                            await Future.delayed(const Duration(milliseconds: 150));
                            FlutterOverlayWindow.closeOverlay();
                          },
                          child: const Icon(Icons.close, size: 20, color: Colors.white70)),
                    ]),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(f0(s.price),
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white)),
                      const SizedBox(width: 8),
                      Text('${s.chg >= 0 ? '+' : ''}${s.chg.toStringAsFixed(3)}%',
                          style: TextStyle(fontSize: 13, color: s.chg >= 0 ? Colors.greenAccent : Colors.redAccent)),
                    ]),
                    ...rows,
                    Row(children: [
                      Expanded(
                          child: Text(lockMsg ?? '${hms(s.at)} • tiap $sec dtk${dSrc != null ? ' • $dSrc' : ''}${err != null ? ' • ⚠ $err' : ''}${gateNote != null ? ' • $gateNote' : ''}',
                              style: TextStyle(fontSize: 10, color: lockMsg != null ? Colors.greenAccent : Colors.white54))),
                      if (s.sm?.setup != null)
                        Builder(builder: (_) {
                          final u = s.sm!.setup!;
                          final locked = posList.any((p) => p.active && p.iv == iv && p.buy == u.buy && (p.entry - u.entry).abs() < 0.5 * ((u.entry - u.sl).abs() + 1e-9));
                          return InkWell(
                              onTap: locked ? null : () => _lock(u),
                              child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                      color: locked ? Colors.white12 : Colors.cyanAccent.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: locked ? Colors.white24 : Colors.cyanAccent)),
                                  child: Text(locked ? '🔒 Terkunci' : '🔒 Kunci setup',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: locked ? Colors.white54 : Colors.cyanAccent))));
                        }),
                    ]),
                  ]),
                ),
              ),
      ),
    );
  }
}
