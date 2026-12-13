// Chart Mirror: protokol sinkronisasi (FULL/DELTA/VIEW/HB/MODE), penerima di overlay, dan tampilan grafik.
// TIDAK ada analisis di sini (tanpa analyze/analyzeSmc/recommend) dan TIDAK ada timer pengambilan candle.
// Pengirim (halaman Analisis) dan penerima (overlay) murni Dart agar bisa diuji tanpa perangkat.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'chart_snapshot.dart';
import 'charts.dart';
import 'data.dart';
import 'indicators.dart';
import 'theories.dart' show priceDec;

/// Awalan pesan main -> overlay. Pesan lama (pipa) tidak pernah berawalan ini, jadi mode indikator lama tidak terpengaruh.
const cmPrefix = 'CM1:';

/// Awalan pesan overlay -> main (HELLO / RESYNC / CLOSE).
const cmBackPrefix = 'CM1H:';

class CmStats {
  int sentMsgs = 0, sentBytes = 0, maxBytes = 0, fullN = 0, deltaN = 0, viewN = 0, hbN = 0;
  int recvMsgs = 0, recvBytes = 0, dropped = 0, resyncs = 0;
  int lastEncodeUs = 0, lastDecodeUs = 0, lastIndMs = 0, lastFullBytes = 0, lastDeltaBytes = 0, lastViewBytes = 0;
}

// =====================================================================
// PENGIRIM (halaman Analisis)
// =====================================================================
class ChartMirrorSync {
  ChartMirrorSync(this.send, {int? sid, this.viewMinGap = const Duration(milliseconds: 80), this.maxTailRewrite = 25}) : sid = sid ?? nextSid();

  static int _lastSid = 0;

  /// ID sesi: berbasis waktu (mikrodetik) tetapi dijamin unik dan naik STRIKT di dalam satu proses,
  /// walau jam sistem mundur atau dua sesi dibuat pada mikrodetik yang sama.
  static int nextSid({int? nowMicros}) {
    final n = nowMicros ?? DateTime.now().microsecondsSinceEpoch;
    _lastSid = n > _lastSid ? n : _lastSid + 1;
    return _lastSid;
  }

  @visibleForTesting
  static void resetSidForTest() => _lastSid = 0;

  final Future<void> Function(String) send;
  final int sid;
  final Duration viewMinGap;
  final int maxTailRewrite;
  final CmStats stats = CmStats();
  VoidCallback? onClose;

  bool active = false;
  int _seq = 0;
  int dataSeq = -1;
  int get seq => _seq;
  ChartSnapshot? _last;
  List<Candle> _lastCandles = const [];
  ChartView? _lastView, _pendingView;
  Timer? _viewTimer, _hb;
  int _miss = 0;
  VoidCallback? onGone; // overlay memberi tahu bahwa jendela ditutup dari tombolnya
  DateTime _lastViewAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _emit(int seq, Map<String, dynamic> m, void Function(int bytes) onBytes) async {
    m['sid'] = sid;
    m['seq'] = seq;
    final sw = Stopwatch()..start();
    final String s;
    try {
      s = cmPrefix + jsonEncode(m);
    } catch (_) {
      return; // tidak bisa diserialisasi: jangan kirim apa pun (overlay mempertahankan snapshot terakhir)
    }
    stats.lastEncodeUs = sw.elapsedMicroseconds;
    stats.sentMsgs++;
    stats.sentBytes += s.length;
    if (s.length > stats.maxBytes) stats.maxBytes = s.length;
    onBytes(s.length);
    try {
      await send(s);
    } catch (_) {}
  }

  Future<void> setMode(bool on) {
    active = on;
    if (!on) {
      _viewTimer?.cancel();
      _pendingView = null;
    }
    return _emit(++_seq, {'m': 'M', 'on': on}, (_) {});
  }

  /// Kirim data (candle + SMC/Reco/Fib/SR + tampilan). FULL bila perlu, selain itu DELTA yang aman.
  Future<void> pushData(ChartSnapshot s, {bool forceFull = false}) async {
    if (!active) return;
    final prev = _last;
    final a = _lastCandles, b = s.candles;
    var k = 0;
    final mn = math.min(a.length, b.length);
    while (k < mn && sameCandle(a[k], b[k])) {
      k++;
    }
    final needFull = forceFull ||
        prev == null ||
        s.code != prev.code ||
        s.interval != prev.interval ||
        s.priceDec != prev.priceDec ||
        b.length < a.length ||
        k < a.length - maxTailRewrite;
    final seq = ++_seq;
    if (needFull) {
      dataSeq = seq;
      _last = s;
      _lastCandles = List<Candle>.of(b);
      _lastView = s.view;
      await _emit(seq, {'m': 'F', 's': s.toJson()}, (n) {
        stats.fullN++;
        stats.lastFullBytes = n;
      });
    } else {
      final base = dataSeq;
      dataSeq = seq;
      _last = s;
      _lastCandles = List<Candle>.of(b);
      _lastView = s.view;
      await _emit(seq, {
        'm': 'D',
        'base': base,
        'k': k,
        'n': b.length,
        'c': [for (var i = k; i < b.length; i++) candleToJson(b[i])],
        'at': s.dataAt,
        'ex': s.extras.toJson(),
        'vw': s.view.toJson(),
      }, (n) {
        stats.deltaN++;
        stats.lastDeltaBytes = n;
      });
    }
  }

  /// Perubahan tampilan saja (zoom/scroll/crosshair/opsi). Dibatasi frekuensinya; nilai terakhir selalu terkirim.
  void pushView(ChartView v) {
    if (!active || _last == null) return;
    if (_pendingView == null && v == _lastView) return;
    _pendingView = v;
    final wait = viewMinGap - DateTime.now().difference(_lastViewAt);
    if (wait <= Duration.zero) {
      _flushView();
    } else {
      _viewTimer ??= Timer(wait, _flushView);
    }
  }

  void _flushView() {
    _viewTimer?.cancel();
    _viewTimer = null;
    final v = _pendingView;
    _pendingView = null;
    if (v == null || !active || _last == null) return;
    _lastView = v;
    _lastViewAt = DateTime.now();
    _emit(++_seq, {'m': 'V', 'ds': dataSeq, 'vw': v.toJson()}, (n) {
      stats.viewN++;
      stats.lastViewBytes = n;
    });
  }

  /// Kirim ulang snapshot penuh terbaru (HELLO / RESYNC dari overlay).
  Future<void> resendFull() async {
    final l = _last;
    if (!active || l == null) return;
    await pushData(l.copyWith(view: _lastView ?? l.view), forceFull: true);
  }

  /// Nyatakan mode aktif lagi lalu kirim snapshot penuh (overlay baru mungkin belum tahu mode / belum punya data).
  Future<void> announce() async {
    if (!active) return;
    await _emit(++_seq, {'m': 'M', 'on': true}, (_) {});
    await resendFull();
  }

  /// Pesan dari overlay (HELLO | RESYNC | CLOSE).
  void onBack(String raw) {
    if (!raw.startsWith(cmBackPrefix)) return;
    try {
      final m = jsonDecode(raw.substring(cmBackPrefix.length)) as Map<String, dynamic>;
      // GONE/CLOSE dari overlay milik sesi LAIN (sesi lama yang terlambat) tidak boleh mematikan sesi ini.
      final from = m['sid'];
      final foreign = from != null && from != sid;
      switch (m['m']) {
        case 'HELLO':
        case 'RESYNC':
          announce();
          break;
        case 'GONE':
          if (foreign) break;
          active = false;
          _viewTimer?.cancel();
          _pendingView = null;
          onGone?.call();
          break;
        case 'CLOSE':
          if (foreign) break;
          active = false;
          _viewTimer?.cancel();
          _pendingView = null;
          onClose?.call();
          break;
      }
    } catch (_) {}
  }

  /// Detak berkala (satu-satunya polling): status aplikasi, kesegaran data halaman Analisis, dan nomor data terakhir.
  /// [isAlive] (mis. FlutterOverlayWindow.isActive) diperiksa pada detak yang sama; dua kali berturut-turut false
  /// = jendela melayang sudah tertutup -> [onGone] dan detak berhenti (tanpa timer tambahan).
  void startHeartbeat(Map<String, dynamic> Function() info,
      {Duration every = const Duration(seconds: 5), Future<bool> Function()? isAlive, VoidCallback? onGone}) {
    _hb?.cancel();
    _miss = 0;
    _hb = Timer.periodic(every, (_) async {
      if (!active) return;
      if (isAlive != null) {
        var ok = true;
        try {
          ok = await isAlive();
        } catch (_) {
          ok = true; // gagal memeriksa bukan bukti overlay tertutup
        }
        if (!active) return;
        if (!ok) {
          if (++_miss >= 2) {
            _hb?.cancel();
            onGone?.call();
          }
          return;
        }
        _miss = 0;
      }
      final i = info();
      _emit(++_seq, {
        'm': 'H',
        'ds': dataSeq,
        'act': i['act'] == true,
        'auto': i['auto'] == true,
        'sec': i['sec'] ?? 10,
        if (i['lu'] != null) 'lu': i['lu'],
        'err': i['err'] == true,
      }, (_) => stats.hbN++);
    });
  }

  void dispose() {
    active = false;
    _hb?.cancel();
    _viewTimer?.cancel();
  }
}

// =====================================================================
// PENERIMA (overlay)
// =====================================================================
enum MirrorStatus { waiting, live, stale, lost }

class ChartMirrorReceiver extends ChangeNotifier {
  ChartMirrorReceiver({this.sendBack, DateTime Function()? clock, this.resyncGap = const Duration(seconds: 3)})
      : _clock = clock ?? DateTime.now;

  void Function(String)? sendBack;
  final DateTime Function() _clock;
  final Duration resyncGap;
  final CmStats stats = CmStats();

  static const staleAfter = Duration(seconds: 15);
  static const lostAfter = Duration(seconds: 45);

  final Set<int> _retired = {};
  int? sid;
  int lastSeq = -1;
  int dataSeq = -1;
  ChartSnapshot? snap;
  bool active = false;
  DateTime? lastMsgAt;
  bool hbActive = true, hbAuto = false, hbErr = false;
  int? hbLu; // epoch ms pembaruan data terakhir yang BERHASIL di halaman Analisis
  int hbSec = 10;
  DateTime _lastReq = DateTime.fromMillisecondsSinceEpoch(0);
  bool _userClosed = false; // pengguna menekan "kembali ke indikator": FULL yang terlambat tidak boleh membuka lagi

  /// True bila pesan diterapkan. Pesan lama / tidak sah dibuang (snapshot terbaru tidak pernah tertimpa).
  bool handle(String raw) {
    if (!raw.startsWith(cmPrefix)) return false;
    final sw = Stopwatch()..start();
    stats.recvMsgs++;
    stats.recvBytes += raw.length;
    try {
      final m = jsonDecode(raw.substring(cmPrefix.length)) as Map<String, dynamic>;
      final now = _clock();
      final prev = lastMsgAt;
      final ok = _apply(m);
      stats.lastDecodeUs = sw.elapsedMicroseconds;
      if (!ok) {
        stats.dropped++;
        return false;
      }
      lastMsgAt = now; // hanya pesan yang sah yang menandakan pengirim hidup
      // pulih setelah STALE/TERPUTUS: minta FULL baru agar tidak memakai data yang tertinggal
      if (prev != null && now.difference(prev) > staleAfter && m['m'] != 'F') _resync();
      return true;
    } catch (_) {
      stats.dropped++;
      _resync();
      return false;
    }
  }

  bool _apply(Map<String, dynamic> m) {
    final t = m['m'] as String;
    final s = m['sid'] as int;
    final seq = m['seq'] as int;
    if (_retired.contains(s)) return false; // sesi yang sudah digantikan lewat pengambilalihan tidak boleh hidup lagi
    var cs = sid;
    if (cs != null && s < cs) {
      // Sesi lama tidak boleh menimpa sesi aktif. Pengecualian: sesi aktif sudah membisu lebih dari staleAfter
      // (mis. aplikasi dimulai ulang dan jam sistem lebih mundur) -> sesi baru boleh mengambil alih.
      final lm = lastMsgAt;
      if (lm == null || _clock().difference(lm) <= staleAfter) return false;
      _retired.add(cs);
      sid = cs = null;
      lastSeq = -1;
      dataSeq = -1;
    }
    if (t == 'F') {
      if (s == cs && seq <= lastSeq) return false; // FULL lama tidak boleh menimpa yang baru
      var ns = ChartSnapshot.fromJson((m['s'] as Map).cast<String, dynamic>());
      final old = snap;
      // isi candle sama persis (mis. FULL ulang): pakai daftar lama agar Indicators tidak dihitung ulang
      if (old != null && old.candles.length == ns.candles.length) {
        var same = true;
        for (var i = 0; i < old.candles.length && same; i++) {
          same = sameCandle(old.candles[i], ns.candles[i]) && old.candles[i].t.isUtc == ns.candles[i].t.isUtc;
        }
        if (same) ns = ns.copyWith(candles: old.candles);
      }
      sid = s;
      lastSeq = seq;
      dataSeq = seq;
      snap = ns;
      if (!_userClosed) active = true;
      notifyListeners();
      return true;
    }
    if (s != cs) {
      if (t == 'M') {
        // pengirim baru (aplikasi dibuka ulang / mode dibuka ulang): mulai sesi baru, tunggu FULL-nya
        sid = s;
        lastSeq = seq;
        dataSeq = -1;
        active = m['on'] == true;
        if (active) _userClosed = false;
        notifyListeners();
        return true;
      }
      _resync(); // sesi pengirim lebih baru tetapi FULL-nya belum diterima
      return false;
    }
    if (seq <= lastSeq) return false;
    switch (t) {
      case 'D':
        final cur = snap;
        if (cur == null || m['base'] != dataSeq) {
          _resync();
          return false;
        }
        final k = m['k'] as int, n = m['n'] as int;
        final c = m['c'] as List;
        final old = cur.candles;
        if (k < 0 || k > old.length || n != k + c.length) {
          _resync();
          return false;
        }
        final nc = <Candle>[...old.sublist(0, k), for (final a in c) candleFromJson(a as List, cur.utc)];
        snap = cur.copyWith(
          candles: nc,
          extras: ChartExtras.fromJson((m['ex'] as Map).cast<String, dynamic>()),
          view: ChartView.fromJson((m['vw'] as Map).cast<String, dynamic>()),
          dataAt: m['at'] as int,
        );
        lastSeq = seq;
        dataSeq = seq;
        notifyListeners();
        return true;
      case 'V':
        final cur = snap;
        final ds = m['ds'] as int;
        if (cur == null || ds != dataSeq) {
          if (ds > dataSeq) _resync();
          return false;
        }
        snap = cur.copyWith(view: ChartView.fromJson((m['vw'] as Map).cast<String, dynamic>()));
        lastSeq = seq;
        notifyListeners();
        return true;
      case 'H':
        lastSeq = seq;
        final act = m['act'] == true;
        if (!hbActive && act) _resync(); // aplikasi aktif kembali
        hbActive = act;
        hbAuto = m['auto'] == true;
        hbSec = (m['sec'] as num?)?.toInt() ?? 10;
        hbLu = (m['lu'] as num?)?.toInt();
        hbErr = m['err'] == true;
        if (m['ds'] != dataSeq) _resync();
        notifyListeners();
        return true;
      case 'M':
        lastSeq = seq;
        active = m['on'] == true;
        if (active) _userClosed = false;
        notifyListeners();
        return true;
    }
    return false;
  }

  void _resync() {
    final now = _clock();
    if (now.difference(_lastReq) < resyncGap) return;
    _lastReq = now;
    stats.resyncs++;
    _back('RESYNC');
  }

  void _back(String t) {
    try {
      sendBack?.call(cmBackPrefix + jsonEncode({'m': t, 'sid': sid}));
    } catch (_) {}
  }

  /// Dipanggil saat overlay siap mendengarkan.
  void hello() => _back('HELLO');

  /// Overlay akan ditutup dari tombolnya: beri tahu main agar menghentikan Chart Mirror dan menandai overlay tidak aktif.
  void notifyGone() {
    _back('GONE');
    // jendela ditutup: buang seluruh status sesi supaya pembukaan berikutnya mulai bersih (tanpa data/sesi lama)
    active = false;
    _userClosed = false;
    snap = null;
    sid = null;
    lastSeq = -1;
    dataSeq = -1;
    lastMsgAt = null;
    hbLu = null;
    hbErr = false;
    hbActive = true;
    _retired.clear();
    notifyListeners();
  }

  /// Tombol "kembali ke tampilan indikator": overlay berhenti menampilkan grafik, main berhenti mengirim.
  void backToIndicator() {
    active = false;
    _userClosed = true;
    _back('CLOSE');
    notifyListeners();
  }

  MirrorStatus status([DateTime? now]) {
    final n = now ?? _clock();
    final lm = lastMsgAt;
    final s = snap;
    if (lm == null || s == null) return (lm != null && n.difference(lm) > lostAfter) ? MirrorStatus.lost : MirrorStatus.waiting;
    final quiet = n.difference(lm);
    if (quiet > lostAfter) return MirrorStatus.lost;
    if (quiet > staleAfter || !hbActive) return MirrorStatus.stale;
    // Status ini menyatakan sinkronisasi snapshot, BUKAN jaminan data pasar real-time.
    if (hbAuto && hbErr) return MirrorStatus.stale; // sumber data sedang gagal diperbarui
    final lu = hbLu;
    if (hbAuto && lu != null && n.millisecondsSinceEpoch - lu > math.max(30, 3 * hbSec + 10) * 1000) return MirrorStatus.stale;
    return MirrorStatus.live;
  }
}

// =====================================================================
// TAMPILAN (overlay) - hanya menggambar ulang dengan PricePainter yang sama dengan halaman Analisis
// =====================================================================
class ChartMirrorView extends StatefulWidget {
  const ChartMirrorView({super.key, required this.rx, required this.onResize, required this.onMinimize, required this.onClose});
  final ChartMirrorReceiver rx;
  final void Function(int delta) onResize;
  final VoidCallback onMinimize, onClose;
  @override
  State<ChartMirrorView> createState() => _ChartMirrorViewState();
}

class _ChartMirrorViewState extends State<ChartMirrorView> {
  Timer? _t;
  List<Candle>? _indFor;
  Indicators? _ind;
  bool _stats = false;

  @override
  void initState() {
    super.initState();
    widget.rx.addListener(_r);
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _r());
  }

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.rx.removeListener(_r);
    _t?.cancel();
    super.dispose();
  }

  /// Indicators dihitung ulang dari candle yang sama (matematika murni; bukan mesin analisis) hanya saat daftar candle berganti.
  Indicators? _indicators(List<Candle> d) {
    if (identical(d, _indFor)) return _ind;
    final sw = Stopwatch()..start();
    try {
      _ind = Indicators(d);
      _indFor = d;
    } catch (_) {
      _ind = null;
      _indFor = null;
    }
    widget.rx.stats.lastIndMs = sw.elapsedMilliseconds;
    return _ind;
  }

  /// Kesegaran DATA PASAR, terpisah dari status komunikasi: waktu candle terakhir, umur pembaruan, dan apakah Auto Refresh aktif.
  String _fresh(ChartMirrorReceiver rx, ChartSnapshot s, DateTime now) {
    String two(int x) => x.toString().padLeft(2, '0');
    final t = s.candles.last.t.toLocal();
    final ref = rx.hbLu ?? s.dataAt;
    final age = ((now.millisecondsSinceEpoch - ref) / 1000).round().clamp(0, 999999);
    final auto = rx.hbErr
        ? 'sumber data gagal diperbarui'
        : (rx.hbAuto ? 'Auto refresh ${rx.hbSec}s' : 'Auto refresh mati (data tidak diperbarui otomatis)');
    return 'Candle ${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)} • data ${age}s lalu • $auto';
  }

  @override
  Widget build(BuildContext context) {
    final rx = widget.rx;
    final s = rx.snap;
    final now = DateTime.now();
    final st = rx.status(now);
    final (label, col) = switch (st) {
      MirrorStatus.live => ('LIVE', Colors.greenAccent),
      MirrorStatus.stale => ('STALE', Colors.amber),
      MirrorStatus.lost => ('TERPUTUS', Colors.redAccent),
      MirrorStatus.waiting => ('MENUNGGU', Colors.white54),
    };
    Widget body;
    final ind = (s != null && s.candles.length >= 30) ? _indicators(s.candles) : null;
    if (s == null || ind == null) {
      body = const Center(child: Text('Menunggu data dari halaman Analisis…', style: TextStyle(color: Colors.white54, fontSize: 12)));
    } else {
      final v = s.view;
      body = ClipRect(
        child: CustomPaint(
          size: Size.infinite,
          painter: _MirrorPainter(s.priceDec, PricePainter(
              d: s.candles,
              ind: ind,
              count: math.min(v.count, s.candles.length),
              offset: v.offset,
              reco: s.extras.reco,
              zoneLabel: v.zoneLabel,
              oMA: v.oMA,
              maSel: v.maSel,
              maFast: v.klasik,
              oBB: v.oBB,
              oSR: v.oSR,
              sr: s.extras.sr,
              smc: s.extras.smc,
              oSMC: v.oSMC,
              oFib: v.oFib,
              fibPlan: v.oFib ? s.extras.fib : null,
              oMoon: v.oMoon,
              cross: v.cross)),
        ),
      );
    }
    final age = s == null ? '' : ' ${((now.millisecondsSinceEpoch - s.dataAt) / 1000).round()}s';
    Widget ib(IconData i, String tip, VoidCallback f) => SizedBox(
        width: 30,
        height: 30,
        child: IconButton(padding: EdgeInsets.zero, iconSize: 18, tooltip: tip, onPressed: f, icon: Icon(i, color: Colors.white70)));
    final stt = rx.stats;
    return Material(
      color: const Color(0xF2111418),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 2, 0),
          child: Row(children: [
            GestureDetector(
              onTap: () => setState(() => _stats = !_stats),
              child: Text(s == null ? 'Chart Mirror' : '${s.code} ${s.interval}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
            ),
            const SizedBox(width: 6),
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(border: Border.all(color: col), borderRadius: BorderRadius.circular(8)),
                child: Text(st == MirrorStatus.live ? label : '$label$age', style: TextStyle(fontSize: 10, color: col))),
            const Spacer(),
            ib(Icons.remove, 'Kecilkan', () => widget.onResize(-1)),
            ib(Icons.add, 'Besarkan', () => widget.onResize(1)),
            ib(Icons.minimize, 'Minimalkan', widget.onMinimize),
            ib(Icons.speed, 'Kembali ke indikator', rx.backToIndicator),
            ib(Icons.close, 'Tutup', () {
              rx.notifyGone();
              widget.onClose();
            }),
          ]),
        ),
        if (s != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(alignment: Alignment.centerLeft, child: Text(_fresh(rx, s, now), style: const TextStyle(fontSize: 9, color: Colors.white54))),
          ),
        if (_stats)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
                'in ${stt.recvMsgs} msg ${(stt.recvBytes / 1024).toStringAsFixed(0)}KB • buang ${stt.dropped} • resync ${stt.resyncs} • dec ${stt.lastDecodeUs}µs • ind ${stt.lastIndMs}ms',
                style: const TextStyle(fontSize: 9, color: Colors.white38)),
          ),
        Expanded(child: body),
      ]),
    );
  }
}

/// Membungkus PricePainter: `priceDec` (variabel global) hanya diubah selama menggambar lalu dikembalikan,
/// agar format harga di mesin indikator lama (notifikasi SIAP, dll.) tidak terpengaruh.
class _MirrorPainter extends CustomPainter {
  _MirrorPainter(this.dec, this.inner);
  final int dec;
  final PricePainter inner;
  @override
  void paint(Canvas canvas, Size size) {
    final old = priceDec;
    priceDec = dec;
    try {
      inner.paint(canvas, size);
    } finally {
      priceDec = old;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// =====================================================================
// SIKLUS HIDUP JENDELA MELAYANG + CHART MIRROR (halaman Analisis)
// Satu-satunya pemilik status overlayOn / mirrorOn, sesi pengirim, listener, dan heartbeat.
// Logika dipisah dari UI agar siklus buka -> tutup -> buka dapat diuji tanpa perangkat.
// =====================================================================

/// Pembagi pesan dari plugin. `FlutterOverlayWindow.overlayListener` adalah stream SINGLE-SUBSCRIPTION milik plugin
/// (satu StreamController bersama): `.listen()` kedua kalinya, walau yang pertama sudah di-cancel, melempar
/// "Bad state: Stream has already been listened to". Karena itu plugin hanya didengarkan SATU KALI selama proses hidup,
/// lalu diteruskan lewat stream broadcast yang boleh didengarkan dan dibatalkan berkali-kali oleh setiap sesi.
class OverlayBus {
  OverlayBus(this._open);
  final Stream<dynamic> Function() _open;
  StreamController<dynamic>? _c;
  StreamSubscription? _src;

  /// Berapa kali sumber (plugin) benar-benar didengarkan; harus tetap paling banyak 1.
  int sourceListens = 0;
  bool get hasListeners => _c?.hasListener ?? false;

  /// Pasang sumber lebih awal (mis. saat halaman dibuat). Pesan lama yang ditahan plugin sebelum ada pendengar
  /// (mis. GONE dari sesi yang sudah lewat) terkuras sekarang dan dibuang, bukan dikirim ke sesi yang baru dibuka.
  void prime() => stream;

  Stream<dynamic> get stream {
    var c = _c;
    if (c == null) {
      c = _c = StreamController<dynamic>.broadcast(sync: true);
      sourceListens++;
      _src = _open().listen(c.add, onError: c.addError);
    }
    return c.stream;
  }
}

/// Pembungkus plugin jendela melayang (diganti tiruan pada tes).
abstract class OverlayApi {
  Future<bool> isActive();

  /// Izin tampil di atas aplikasi lain (meminta bila belum ada). False = ditolak.
  Future<bool> permitted();
  Future<void> show();
  Future<void> close();
  Future<void> share(String message);

  /// Pesan dari overlay ke main.
  Stream<dynamic> get messages;
}

class ChartMirrorController {
  ChartMirrorController({
    required this.api,
    required this.snapshot,
    required this.info,
    required this.canMirror,
    this.onChange,
    this.say,
    this.afterShow,
    this.beforeMirror,
    this.checkGap = const Duration(milliseconds: 150),
    this.pollGap = const Duration(milliseconds: 100),
    this.heartbeatEvery = const Duration(seconds: 5),
    this.retryDelays = const [800, 1000, 1700],
    this.viewMinGap = const Duration(milliseconds: 80),
  });

  final OverlayApi api;
  final ChartSnapshot? Function() snapshot;
  final Map<String, dynamic> Function() info;
  final bool Function() canMirror;
  final VoidCallback? onChange;
  final void Function(String)? say;
  final Future<void> Function()? afterShow, beforeMirror;
  final Duration checkGap, pollGap, heartbeatEvery, viewMinGap;
  final List<int> retryDelays;

  bool overlayOn = false;
  bool mirrorOn = false;
  bool busy = false;
  String? lastError;
  ChartMirrorSync? sync;
  StreamSubscription? _sub;
  int sessionsStarted = 0;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) onChange?.call();
  }

  void _say(String m) {
    if (!_disposed) say?.call(m);
  }

  bool _unknown = false; // isActive() gagal: kondisi jendela tidak diketahui

  Future<bool> _activeNow() async {
    try {
      final a = await api.isActive();
      _unknown = false;
      return a;
    } catch (_) {
      _unknown = true;
      return true; // gagal memeriksa bukan bukti jendela tertutup
    }
  }

  /// Selaraskan overlayOn dengan kondisi sebenarnya. Dianggap tertutup hanya bila dua pemeriksaan berturut-turut menyatakan tidak aktif.
  Future<void> reconcile() async {
    if (!overlayOn || _disposed) return;
    if (await _activeNow()) return;
    await Future<void>.delayed(checkGap);
    if (!overlayOn || _disposed || await _activeNow()) return;
    overlayOn = false;
    await _stopMirror(tell: false);
    _changed();
  }

  /// Untuk pemicu dari luar (aplikasi aktif kembali): tidak mengganggu proses buka/tutup yang sedang berjalan.
  Future<void> refresh() async {
    if (busy) return;
    await reconcile();
  }

  // ---------------- tombol "Indikator melayang" ----------------
  Future<void> toggleOverlay() async {
    if (busy) {
      _say('Sedang memproses jendela melayang, coba lagi sebentar');
      return;
    }
    busy = true;
    try {
      final was = overlayOn;
      await reconcile();
      if (was && !overlayOn) {
        _say('Jendela melayang sudah tertutup. Tekan lagi untuk membukanya.');
        return;
      }
      if (overlayOn) {
        await _close();
      } else {
        await _open();
      }
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<void> _close() async {
    await _stopMirror(tell: true);
    try {
      await api.close();
    } catch (e) {
      lastError = '$e';
      _say('Gagal menutup jendela melayang: $e');
    }
    overlayOn = false;
    _changed();
  }

  Future<bool> _open() async {
    try {
      if (!await api.permitted()) {
        _say('Izin "Tampil di atas aplikasi lain" diperlukan');
        return false;
      }
      // Layanan lama yang masih berjalan: show() pada layanan yang berjalan bisa MENUTUP jendela (bukan membukanya).
      if (await _activeNow() || _unknown) {
        try {
          await api.close();
        } catch (_) {}
        for (var i = 0; i < 15 && await _activeNow() && !_unknown; i++) {
          await Future<void>.delayed(pollGap);
        }
      }
      await api.show();
      overlayOn = true;
      lastError = null;
      _changed();
      final a = afterShow;
      if (a != null) {
        // sinkron protokol lama (800/1000/1700 ms) berjalan di latar; tidak menahan tombol
        a().catchError((_) {});
      }
      return true;
    } catch (e, st) {
      lastError = '$e\n$st';
      debugPrint('Jendela melayang gagal: $e\n$st');
      overlayOn = false;
      _say('Jendela melayang gagal: $e');
      _changed();
      return false;
    }
  }

  // ---------------- tombol "Tampilkan grafik di indikator melayang" ----------------
  Future<void> toggleMirror() async {
    if (busy) {
      _say('Sedang memproses jendela melayang, coba lagi sebentar');
      return;
    }
    busy = true;
    try {
      final was = mirrorOn;
      await reconcile(); // status bisa usang bila jendela ditutup tanpa pesan (GONE hilang)
      if (was && !mirrorOn) {
        _say('Jendela melayang sudah tertutup. Tekan lagi untuk membukanya.');
        return;
      }
      if (mirrorOn) {
        await _stopMirror(tell: true);
        return;
      }
      if (!canMirror()) {
        _say('Grafik melayang hanya untuk instrumen forex/emas (seperti indikator melayang)');
        return;
      }
      // kondisi jendela tidak diketahui (isActive gagal): buka ulang dengan menutup dulu, agar tidak terkunci pada status usang
      if ((!overlayOn || _unknown) && !await _open()) return;
      if (_disposed) return;
      final b = beforeMirror;
      if (b != null) await b();
      final s = ChartMirrorSync(api.share, viewMinGap: viewMinGap); // sid baru, tidak pernah memakai ulang sid lama
      sessionsStarted++;
      sync = s;
      mirrorOn = true;
      // callback terikat pada sesi ini: kejadian dari sesi lama tidak boleh menutup sesi yang lebih baru
      s.onClose = () {
        if (sync == s) _stopMirror(tell: false);
      };
      s.onGone = () => _onGone(s);
      _sub = api.messages.listen((e) => s.onBack(e.toString()), onError: (_) {});
      s.startHeartbeat(info, every: heartbeatEvery, isAlive: api.isActive, onGone: () => _onGone(s));
      _changed();
      await s.setMode(true);
      final snap = snapshot();
      if (snap != null) await s.pushData(snap);
      _announceLater(s);
    } catch (e, st) {
      lastError = '$e\n$st';
      debugPrint('Chart Mirror gagal dibuka: $e\n$st'); // jejak tumpukan untuk debugging
      _say('Chart Mirror gagal dibuka: $e');
      await _stopMirror(tell: false);
    } finally {
      busy = false;
      _changed();
    }
  }

  void _announceLater(ChartMirrorSync s) {
    () async {
      for (final ms in retryDelays) {
        await Future<void>.delayed(Duration(milliseconds: ms));
        if (_disposed || sync != s) return;
        await s.announce();
      }
    }()
        .catchError((_) {});
  }

  /// Overlay ditutup dari tombolnya / sistem: hentikan Chart Mirror dan selaraskan status.
  void _onGone(ChartMirrorSync from) {
    if (sync != from) return; // sesi sudah diganti: abaikan
    overlayOn = false;
    _stopMirror(tell: false);
  }

  Future<void> _stopMirror({bool tell = true}) async {
    final s = sync;
    final sub = _sub;
    sync = null;
    _sub = null;
    final was = mirrorOn;
    mirrorOn = false;
    sub?.cancel();
    if (s != null) {
      if (tell) {
        try {
          await s.setMode(false).timeout(const Duration(seconds: 1));
        } catch (_) {}
      }
      s.dispose();
    }
    if (was || s != null) _changed();
  }

  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _sub = null;
    sync?.dispose();
    sync = null;
    mirrorOn = false;
  }
}
