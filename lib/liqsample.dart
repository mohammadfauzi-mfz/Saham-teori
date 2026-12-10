import 'dart:math' as math;
import 'data.dart';
import 'smc.dart';

/// Model dan fungsi murni Uji maju untuk kejadian likuiditas (Tahap 3C-1). TANPA penyimpanan, TANPA hook, TANPA UI.
/// Satuan sampel = SATU kejadian (kunci kode|TF|id), bukan setup trading. Semua nilai dihitung dari candle SELESAI dan hanya dari
/// data sampai waktu yang bersangkutan (tidak ada candle masa depan). Tidak memengaruhi skor, keputusan, SL/TP, atau notifikasi.

/// Parameter eksperimen Uji maju (angka awal, BUKAN standar final). Dicatat pada setiap sampel.
class LiqParams {
  static const algo = 'l1';
  static const horizons = [10, 20, 40]; // candle sesudah konfirmasi untuk ekskursi
  static const hitAtr = 1.0; // ambang hit pertama (x ATR dari close candle konfirmasi)
  static const backInsideMax = 6; // pengamatan sensitivitas sweepSlowMax: close kembali dalam sekian candle sesudah breach
}

enum LiqStatus { pending, confirmed, failed, expired, lost }

/// Sesi sederhana berdasarkan jam UTC (bukan sesi WITA aplikasi): asia 00-06, london 07-12, ny 13-20, off sisanya.
String liqSession(DateTime t) {
  final h = t.toUtc().hour;
  if (h < 7) return 'asia';
  if (h < 13) return 'london';
  if (h < 21) return 'ny';
  return 'off';
}

/// Konteks titik-waktu: dihitung dengan analisis pada data yang DIPOTONG tepat di indeks tersebut.
class LiqCtx {
  final bool ok; // false = data terlalu pendek untuk analisis (trend 0, pd null)
  final int trendInt, trendMaj; // 1 bullish, -1 bearish, 0 belum jelas
  final double? pd; // posisi dalam range 100 candle (0 dasar, 100 puncak)
  final String sess;
  const LiqCtx(this.ok, this.trendInt, this.trendMaj, this.pd, this.sess);
  String get zone => pd == null ? '-' : (pd! < 45 ? 'discount' : (pd! > 55 ? 'premium' : 'equilibrium'));
  Map<String, dynamic> toJson() => {'ok': ok, 'ti': trendInt, 'tm': trendMaj, 'pd': pd, 'ses': sess};
  factory LiqCtx.fromJson(Map<String, dynamic> j) => LiqCtx(
      (j['ok'] as bool?) ?? false, (j['ti'] as num?)?.toInt() ?? 0, (j['tm'] as num?)?.toInt() ?? 0, (j['pd'] as num?)?.toDouble(), (j['ses'] as String?) ?? 'off');
  @override
  bool operator ==(Object o) =>
      o is LiqCtx && o.ok == ok && o.trendInt == trendInt && o.trendMaj == trendMaj && o.pd == pd && o.sess == sess;
  @override
  int get hashCode => Object.hash(ok, trendInt, trendMaj, pd, sess);
}

/// Indeks candle dengan waktu persis [t] (pencarian biner; data harus berurutan naik). -1 bila tidak ada.
int indexOfTime(List<Candle> d, DateTime t) {
  final ms = t.toUtc().millisecondsSinceEpoch;
  var lo = 0, hi = d.length - 1;
  while (lo <= hi) {
    final m = (lo + hi) >> 1;
    final v = d[m].t.toUtc().millisecondsSinceEpoch;
    if (v == ms) return m;
    if (v < ms) {
      lo = m + 1;
    } else {
      hi = m - 1;
    }
  }
  return -1;
}

/// Konteks pada indeks [idx]: analisis SMC pada d[0..idx] SAJA (candle sesudah idx tidak dipakai sama sekali).
LiqCtx liqContextAt(List<Candle> d, int idx) {
  if (idx < 0 || idx >= d.length) return const LiqCtx(false, 0, 0, null, 'off');
  final sess = liqSession(d[idx].t);
  final sm = analyzeSmc(d.sublist(0, idx + 1));
  if (sm == null) return LiqCtx(false, 0, 0, null, sess);
  return LiqCtx(true, sm.trendInternal, sm.trendMajor, sm.pd, sess);
}

/// Tindak lanjut struktur sesudah kejadian.
/// Definisi status (konsisten, saling lepas):
/// - confirmed: struktur berbalik sesuai arah yang diharapkan (CHoCH/MSS berlawanan sisi yang disapu) dalam jendela konfirmasi.
/// - failed: close melanggar ekstrem wick sesuai aturan kegagalan sebelum ada konfirmasi.
/// - expired: jendela konfirmasi habis tanpa keduanya (data cukup).
/// - lost: data historis tidak cukup untuk menentukan (hanya diberikan oleh [evaluateSample]); BUKAN kegagalan dan tidak masuk statistik.
/// - pending: belum bisa ditentukan (jendela belum habis).
class LiqFollow {
  final LiqStatus status;
  final String? kind; // 'choch' | 'mss'; null selama klasifikasi belum final (kindFinal=false) atau status bukan confirmed
  final int? confirmIdx, failIdx, resolvedIdx;
  final bool chochOnConfirm; // ada CHoCH berlawanan pada candle konfirmasi itu sendiri (metadata; tidak dihitung sebagai konfirmasi)
  final bool kindFinal; // klasifikasi CHoCH vs MSS sudah final
  final int? classifiedIdx; // candle saat klasifikasi final
  const LiqFollow(this.status, this.kind, this.confirmIdx, this.failIdx, this.resolvedIdx, this.chochOnConfirm,
      {this.kindFinal = true, this.classifiedIdx});
}

/// Status tindak lanjut dari candle SESUDAH [confirmedIdx] sampai maksimal sweepConfirmN candle (hanya d[0..n-1]).
/// - confirmed: CHoCH/MSS berlawanan arah sisi yang disapu (sweep high -> bearish, sweep low -> bullish) yang SUDAH DIKETAHUI pada candle q > confirmedIdx
///   (CHoCH: candle break; MSS: candle displacement terkonfirmasi, [SmcBreak.confirmedAt]). Waktu konfirmasi = q.
/// - Klasifikasi CHoCH vs MSS dikunci terpisah: displacement jalur FVG baru diketahui satu candle sesudah candle break, jadi bila pada q belum ada
///   displacement, klasifikasi menunggu candle q+1. Selama menunggu: confirmed, kind null, kindFinal false. Candle q+1 hanya dipakai untuk
///   menggolongkan break yang SAMA (bukan konfirmasi baru) dan boleh jatuh satu candle di luar jendela. Tidak ada informasi di luar data yang ada.
/// - failed: close melewati ekstrem wick (high: close > extreme; low: close < extreme). Pada candle yang sama failed didahulukan (konservatif).
///   Setelah confirmed, close di luar ekstrem tidak membatalkan.
/// - expired: jendela habis tanpa keduanya. pending: jendela belum habis dan data belum cukup.
/// Untuk breakout (kontrol) aturan sama: arah "berlawanan" = berlawanan dengan sisi yang ditembus.
LiqFollow liqFollowUp(List<Candle> d, List<SmcBreak> breaks,
    {required bool high, required double extreme, required int confirmedIdx}) {
  final n = d.length;
  final end = confirmedIdx + SmcParams.sweepConfirmN;
  final last = math.min(n - 1, end);
  final ev = <List<Object>>[]; // [idx, 'choch'|'mss', break]
  var onConfirm = false;
  for (final b in breaks) {
    if (b.kind != BreakKind.choch || b.bull == high) continue; // butuh CHoCH berlawanan arah sisi yang disapu
    if (b.to == confirmedIdx) onConfirm = true;
    if (b.to > confirmedIdx) ev.add([b.to, 'choch', b]);
    if (b.isMss && b.confirmedAt != null && b.confirmedAt! > confirmedIdx) ev.add([b.confirmedAt!, 'mss', b]);
  }
  int? mssAt(SmcBreak b) => b.isMss ? b.confirmedAt : null;
  for (var q = confirmedIdx + 1; q <= last; q++) {
    if (high ? d[q].c > extreme : d[q].c < extreme) {
      return LiqFollow(LiqStatus.failed, null, null, q, q, onConfirm);
    }
    final at = ev.where((e) => e[0] == q).toList();
    if (at.isNotEmpty) {
      final bs = at.map((e) => e[2] as SmcBreak).toSet();
      if (bs.any((b) => mssAt(b) != null && mssAt(b)! <= q)) {
        return LiqFollow(LiqStatus.confirmed, 'mss', q, null, q, onConfirm, classifiedIdx: q);
      }
      if (n - 1 >= q + 1) {
        final k = bs.any((b) => mssAt(b) == q + 1) ? 'mss' : 'choch';
        return LiqFollow(LiqStatus.confirmed, k, q, null, q, onConfirm, classifiedIdx: q + 1);
      }
      return LiqFollow(LiqStatus.confirmed, null, q, null, q, onConfirm, kindFinal: false);
    }
  }
  if (n - 1 >= end) return LiqFollow(LiqStatus.expired, null, null, null, end, onConfirm);
  return LiqFollow(LiqStatus.pending, null, null, null, null, onConfirm);
}

/// Hasil klasifikasi CHoCH vs MSS untuk konfirmasi pada candle [confirmIdx] (q). Tidak bergantung pada candle sweep.
/// done=false & missing=false: data berakhir di q, menunggu candle q+1 (BUKAN lost). missing=true: tidak ada break berlawanan pada q di data/analisis
/// ini (tidak dapat ditentukan).
class LiqKindRes {
  final String? kind;
  final bool done, missing;
  final int? classifiedIdx;
  const LiqKindRes(this.kind, this.done, this.missing, this.classifiedIdx);
}

LiqKindRes liqClassify(List<Candle> d, List<SmcBreak> breaks, {required bool high, required int confirmIdx}) {
  final q = confirmIdx;
  final bs = <SmcBreak>[
    for (final b in breaks)
      if (b.kind == BreakKind.choch && b.bull != high && (b.to == q || (b.isMss && b.confirmedAt == q))) b
  ];
  if (bs.isEmpty) return const LiqKindRes(null, false, true, null);
  int? mssAt(SmcBreak b) => b.isMss ? b.confirmedAt : null;
  if (bs.any((b) => mssAt(b) != null && mssAt(b)! <= q)) return LiqKindRes('mss', true, false, q);
  if (d.length - 1 >= q + 1) return LiqKindRes(bs.any((b) => mssAt(b) == q + 1) ? 'mss' : 'choch', true, false, q + 1);
  return const LiqKindRes(null, false, false, null);
}

/// Ekskursi sesudah konfirmasi. Acuan = close candle konfirmasi; candle yang dihitung HANYA indeks > confirmedIdx.
/// up[i]/dn[i]: ekskursi maksimum ke atas/bawah (x ATR) pada horizon LiqParams.horizons[i]; null = horizon belum lengkap.
/// first1: 'rev' = +hitAtr ATR tercapai lebih dulu ke arah BERLAWANAN sisi yang ditembus (sweep high -> turun); 'adv' = ke arah sisi yang
/// ditembus lebih dulu; satu candle menyentuh keduanya -> 'adv' (konservatif); 'none' bila tak ada sampai horizon terakhir lengkap; null = belum diketahui.
class LiqOutcome {
  final List<double?> up, dn;
  final String? first1;
  final bool done; // horizon terakhir lengkap
  const LiqOutcome(this.up, this.dn, this.first1, this.done);
}

LiqOutcome liqOutcome(List<Candle> d, int confirmedIdx, {required bool high, required double atr}) {
  final hz = LiqParams.horizons;
  final up = List<double?>.filled(hz.length, null), dn = List<double?>.filled(hz.length, null);
  if (confirmedIdx < 0 || confirmedIdx >= d.length || atr <= 0) return LiqOutcome(up, dn, null, false);
  final ref = d[confirmedIdx].c;
  var mx = ref, mn = ref;
  String? f1;
  final hmax = hz.last;
  for (var i = 1; i <= hmax; i++) {
    final q = confirmedIdx + i;
    if (q >= d.length) break;
    mx = math.max(mx, d[q].h);
    mn = math.min(mn, d[q].l);
    if (f1 == null) {
      final upHit = d[q].h >= ref + LiqParams.hitAtr * atr, dnHit = d[q].l <= ref - LiqParams.hitAtr * atr;
      final revHit = high ? dnHit : upHit, advHit = high ? upHit : dnHit;
      if (advHit) {
        f1 = 'adv';
      } else if (revHit) {
        f1 = 'rev';
      }
    }
    for (var h = 0; h < hz.length; h++) {
      if (i == hz[h]) {
        up[h] = (mx - ref) / atr;
        dn[h] = (ref - mn) / atr;
      }
    }
  }
  final done = confirmedIdx + hmax <= d.length - 1;
  if (done && f1 == null) f1 = 'none';
  return LiqOutcome(up, dn, f1, done);
}

/// Sensitivitas sweepSlowMax: lag (1..backInsideMax) candle pertama sesudah breach yang close kembali di dalam level. done = jendela lengkap atau sudah ketemu.
class LiqBack {
  final int? lag;
  final bool done;
  const LiqBack(this.lag, this.done);
}

LiqBack liqBackInside(List<Candle> d, int eventIdx, {required bool high, required double level}) {
  for (var i = 1; i <= LiqParams.backInsideMax; i++) {
    final q = eventIdx + i;
    if (q >= d.length) return const LiqBack(null, false);
    if (high ? d[q].c < level : d[q].c > level) return LiqBack(i, true);
  }
  return const LiqBack(null, true);
}

/// Satu sampel kejadian likuiditas. Kolom kejadian dan konteks TIDAK PERNAH diubah setelah dibuat; tindak lanjut dan hasil hanya maju
/// (null -> nilai) dan sebuah bagian yang sudah final tidak berubah lagi.
class LiqSample {
  static const schema = 1;
  // ---- identitas ----
  final String code, iv, id;
  final int eventMs, confirmedMs, seenMs; // waktu candle breach, candle konfirmasi, candle terakhir saat pertama dilihat (UTC ms)
  final int seenLag; // candle dari konfirmasi sampai pertama dilihat (metadata cakupan)
  // ---- kejadian (immutable) ----
  final String kind; // 'fast' | 'slow' | 'breakout'
  final bool high; // sisi yang ditembus (true = likuiditas atas)
  final String source, tag;
  final List<String> merged;
  final double level, extreme, wickDepth, wickDepthAtr, closeDist, closeDistAtr, atrAt, atrConf;
  final int anchorMs, levelAge, lagToClose;
  final Map<String, dynamic> params;
  final LiqCtx eventCtx, confirmedCtx;
  // ---- tindak lanjut struktur ----
  LiqStatus status = LiqStatus.pending;
  String? confirmKind; // 'choch' | 'mss' | 'lost' (klasifikasi tak dapat ditentukan); null selama kindDone=false
  bool kindDone = true; // false hanya saat status confirmed tetapi CHoCH vs MSS belum final
  int? confirmMs, failMs, resolvedMs, classMs;
  bool chochOnConfirm = false;
  // ---- hasil ----
  List<double?> up, dn;
  String? first1;
  bool outcomeDone = false;
  bool outcomeLost = false; // data tidak lagi mencakup candle yang dibutuhkan (bukan 'failed')
  int? backLag;
  bool backDone = false;

  LiqSample(this.code, this.iv, this.id, this.eventMs, this.confirmedMs, this.seenMs, this.seenLag, this.kind, this.high, this.source, this.tag,
      this.merged, this.level, this.extreme, this.wickDepth, this.wickDepthAtr, this.closeDist, this.closeDistAtr, this.atrAt, this.atrConf,
      this.anchorMs, this.levelAge, this.lagToClose, this.params, this.eventCtx, this.confirmedCtx)
      : up = List<double?>.filled(LiqParams.horizons.length, null),
        dn = List<double?>.filled(LiqParams.horizons.length, null);

  String get key => '$code|$iv|$id';
  DateTime get eventT => DateTime.fromMillisecondsSinceEpoch(eventMs, isUtc: true);
  DateTime get confirmedT => DateTime.fromMillisecondsSinceEpoch(confirmedMs, isUtc: true);
  bool get statusFinal => status != LiqStatus.pending;
  bool get outcomeFinal => outcomeDone || outcomeLost;
  /// Sampel lengkap: tidak ada lagi yang perlu dihitung ulang (aman dibuang dari daftar pending).
  bool get isFinal => statusFinal && kindDone && outcomeFinal && backDone;
  /// Boleh masuk statistik tindak lanjut: confirmed/failed/expired. pending dan LOST tidak pernah dihitung (lost bukan kegagalan).
  bool get statusUsable => status == LiqStatus.confirmed || status == LiqStatus.failed || status == LiqStatus.expired;
  /// Boleh masuk statistik hasil (ekskursi): horizon terakhir lengkap dan tidak lost.
  bool get outcomeUsable => outcomeDone && !outcomeLost;
  /// Boleh masuk perbandingan kualitas CHoCH vs MSS: confirmed dengan klasifikasi final choch/mss (waiting dan lost dikecualikan).
  bool get kindUsable => status == LiqStatus.confirmed && kindDone && (confirmKind == 'choch' || confirmKind == 'mss');

  Map<String, dynamic> toJson() => {
        'v': schema, 'algo': LiqParams.algo, 'code': code, 'iv': iv, 'id': id, 'ev': eventMs, 'cf': confirmedMs, 'seen': seenMs, 'lag': seenLag,
        'kind': kind, 'high': high, 'src': source, 'tag': tag, 'mrg': merged, 'lvl': level, 'ext': extreme, 'wd': wickDepth, 'wda': wickDepthAtr,
        'cd': closeDist, 'cda': closeDistAtr, 'atr': atrAt, 'atrc': atrConf, 'anc': anchorMs, 'age': levelAge, 'l2c': lagToClose,
        'par': params, 'ctxE': eventCtx.toJson(), 'ctxC': confirmedCtx.toJson(),
        'st': status.name, 'ck': confirmKind, 'kd': kindDone, 'cls': classMs, 'cm': confirmMs, 'fm': failMs, 'rm': resolvedMs, 'coc': chochOnConfirm,
        'up': up, 'dn': dn, 'f1': first1, 'od': outcomeDone, 'ol': outcomeLost, 'bl': backLag, 'bd': backDone,
      };

  static List<double?> _dl(dynamic v, int n) {
    final r = List<double?>.filled(n, null);
    if (v is List) {
      for (var i = 0; i < math.min(n, v.length); i++) {
        r[i] = (v[i] as num?)?.toDouble();
      }
    }
    return r;
  }

  /// Toleran: kunci hilang diberi nilai bawaan; skema asing (v != 1) menghasilkan null agar pemanggil bisa melewatinya.
  static LiqSample? fromJson(Map<String, dynamic> j) {
    if ((j['v'] as num?)?.toInt() != schema) return null;
    double g(String k) => (j[k] as num?)?.toDouble() ?? 0;
    int gi(String k) => (j[k] as num?)?.toInt() ?? 0;
    LiqCtx ctx(String k) => j[k] is Map ? LiqCtx.fromJson(Map<String, dynamic>.from(j[k] as Map)) : const LiqCtx(false, 0, 0, null, 'off');
    final s = LiqSample(
        j['code'] as String, j['iv'] as String, j['id'] as String, gi('ev'), gi('cf'), gi('seen'), gi('lag'), (j['kind'] as String?) ?? 'fast',
        (j['high'] as bool?) ?? true, (j['src'] as String?) ?? '', (j['tag'] as String?) ?? '',
        ((j['mrg'] as List?) ?? const []).map((e) => e.toString()).toList(), g('lvl'), g('ext'), g('wd'), g('wda'), g('cd'), g('cda'), g('atr'), g('atrc'),
        gi('anc'), gi('age'), gi('l2c'), j['par'] is Map ? Map<String, dynamic>.from(j['par'] as Map) : <String, dynamic>{}, ctx('ctxE'), ctx('ctxC'));
    s.status = LiqStatus.values.firstWhere((e) => e.name == j['st'], orElse: () => LiqStatus.pending);
    s.confirmKind = j['ck'] as String?;
    s.kindDone = (j['kd'] as bool?) ?? true;
    s.classMs = (j['cls'] as num?)?.toInt();
    s.confirmMs = (j['cm'] as num?)?.toInt();
    s.failMs = (j['fm'] as num?)?.toInt();
    s.resolvedMs = (j['rm'] as num?)?.toInt();
    s.chochOnConfirm = (j['coc'] as bool?) ?? false;
    s.up = _dl(j['up'], LiqParams.horizons.length);
    s.dn = _dl(j['dn'], LiqParams.horizons.length);
    s.first1 = j['f1'] as String?;
    s.outcomeDone = (j['od'] as bool?) ?? false;
    s.outcomeLost = (j['ol'] as bool?) ?? false;
    s.backLag = (j['bl'] as num?)?.toInt();
    s.backDone = (j['bd'] as bool?) ?? false;
    return s;
  }
}

int _ms(DateTime t) => t.toUtc().millisecondsSinceEpoch;

/// Membentuk sampel dari kejadian [ev] pada data [d] (candle selesai). null bila kejadian belum "lahir":
/// - fast/slow: lahir pada candle konfirmasi (slow TIDAK dicatat saat breach pertama, hanya setelah candle close-back selesai).
/// - breakout (kontrol): lahir setelah jendela sweepSlowMax habis tanpa close-back (confirmedT = breach + sweepSlowMax, bukan breach).
/// Konteks event dan confirmed dihitung masing-masing dengan data yang dipotong di waktunya. Perhitungan hasil dimulai SESUDAH confirmedT.
LiqSample? liqSampleFromEvent(String code, String iv, LiqEvent ev, List<Candle> d, List<SmcBreak> breaks) {
  final n = d.length;
  if (n == 0) return null;
  final int ci;
  if (ev.kind == LiqKind.breakout) {
    if (ev.slowOpen) return null;
    ci = ev.eventIdx + SmcParams.sweepSlowMax;
  } else {
    ci = ev.confirmedAt;
  }
  if (ci > n - 1 || ev.eventIdx < 0) return null;
  final ectx = liqContextAt(d, ev.eventIdx);
  final cctx = ci == ev.eventIdx ? ectx : liqContextAt(d, ci);
  final atrC = atrAtIndex(d, ci); // ATR(14) sampai candle konfirmasi (data yang sudah ada saat itu)
  final s = LiqSample(
      code, iv, ev.id, _ms(ev.eventT), _ms(d[ci].t), _ms(d[n - 1].t), n - 1 - ci, ev.kind.name, ev.high, ev.source, ev.tag, List<String>.from(ev.merged),
      ev.level, ev.extreme, ev.wickDepth, ev.wickDepthAtr, ev.closeDist, ev.closeDistAtr, ev.atrAt, atrC, _ms(ev.anchorT), ev.eventIdx - ev.levelIdx,
      ci - ev.eventIdx, {
        'algo': LiqParams.algo, 'slowMax': SmcParams.sweepSlowMax, 'lookback': SmcParams.sweepLookback, 'eqTolAtr': SmcParams.eqTolAtr,
        'eqMinGap': SmcParams.eqMinGap, 'eqMaxAge': SmcParams.eqMaxAge, 'confirmN': SmcParams.sweepConfirmN, 'hitAtr': LiqParams.hitAtr,
        'hz': LiqParams.horizons, 'k': 3,
      }, ectx, cctx);
  if (ev.kind != LiqKind.breakout) s.backDone = true; // hanya relevan untuk breakout
  evaluateSample(s, d, breaks);
  return s;
}

/// Perbarui tindak lanjut/hasil/sensitivitas dari data [d] (candle selesai) dan [breaks] (Smc.allBreaks dari analisis data yang sama).
/// Bagian yang sudah final TIDAK diubah; nilai yang sudah terisi tidak ditimpa. Bila candle konfirmasi tidak lagi ada di [d], bagian yang belum
/// final ditandai LOST (bukan failed). Mengembalikan true jika ada perubahan.
bool evaluateSample(LiqSample s, List<Candle> d, List<SmcBreak> breaks) {
  if (s.isFinal || d.isEmpty) return false;
  final ci = indexOfTime(d, s.confirmedT);
  final ms0 = _ms(d.first.t), ms1 = _ms(d.last.t);
  var ch = false;
  // Klasifikasi CHoCH/MSS yang menunggu: bergantung pada candle konfirmasi q (confirmMs) dan q+1, BUKAN pada candle sweep.
  // - data berakhir di q (atau lebih tua): tetap menunggu (bukan lost); diulang pada pemindaian berikutnya.
  // - candle q sudah tidak ada padahal data mencapai waktunya, atau break-nya tidak lagi ditemukan: lost.
  if (s.status == LiqStatus.confirmed && !s.kindDone && s.confirmMs != null) {
    final qi = indexOfTime(d, DateTime.fromMillisecondsSinceEpoch(s.confirmMs!, isUtc: true));
    if (qi < 0) {
      if (ms1 >= s.confirmMs!) {
        s.confirmKind = 'lost';
        s.kindDone = true;
        ch = true;
      }
    } else {
      final r = liqClassify(d, breaks, high: s.high, confirmIdx: qi);
      if (r.missing) {
        s.confirmKind = 'lost';
        s.kindDone = true;
        ch = true;
      } else if (r.done) {
        s.confirmKind = r.kind;
        s.kindDone = true;
        s.classMs = _ms(d[r.classifiedIdx!].t);
        ch = true;
      }
    }
  }
  if (ci < 0) {
    // data lebih lama dari kejadian: tidak bisa menilai apa pun, tunggu; data yang sudah melewati kejadian tetapi tak mencakupnya: lost
    if (ms1 < s.confirmedMs) return ch;
    if (ms0 > s.confirmedMs || ms1 >= s.confirmedMs) {
      if (s.status == LiqStatus.pending) {
        s.status = LiqStatus.lost;
        ch = true;
      }
      if (!s.outcomeFinal) {
        s.outcomeLost = true;
        ch = true;
      }
      if (!s.backDone) {
        s.backDone = true;
        ch = true;
      }
    }
    return ch;
  }
  if (!s.statusFinal) {
    final f = liqFollowUp(d, breaks, high: s.high, extreme: s.extreme, confirmedIdx: ci);
    if (f.status != LiqStatus.pending) {
      s.status = f.status;
      s.confirmKind = f.kind;
      s.kindDone = f.status != LiqStatus.confirmed || f.kindFinal;
      s.classMs = f.classifiedIdx == null ? null : _ms(d[f.classifiedIdx!].t);
      s.confirmMs = f.confirmIdx == null ? null : _ms(d[f.confirmIdx!].t);
      s.failMs = f.failIdx == null ? null : _ms(d[f.failIdx!].t);
      s.resolvedMs = f.resolvedIdx == null ? null : _ms(d[f.resolvedIdx!].t);
      s.chochOnConfirm = f.chochOnConfirm;
      ch = true;
    }
  }
  if (!s.outcomeFinal) {
    final o = liqOutcome(d, ci, high: s.high, atr: s.atrConf);
    if (s.atrConf <= 0) {
      s.outcomeLost = true;
      ch = true;
    } else {
      for (var i = 0; i < o.up.length; i++) {
        if (s.up[i] == null && o.up[i] != null) {
          s.up[i] = o.up[i];
          s.dn[i] = o.dn[i];
          ch = true;
        }
      }
      if (s.first1 == null && o.first1 != null) {
        s.first1 = o.first1;
        ch = true;
      }
      if (o.done) {
        s.outcomeDone = true;
        ch = true;
      }
    }
  }
  if (!s.backDone) {
    final ei = indexOfTime(d, s.eventT);
    if (ei >= 0) {
      final b = liqBackInside(d, ei, high: s.high, level: s.level);
      if (b.done) {
        s.backLag = b.lag;
        s.backDone = true;
        ch = true;
      }
    }
  }
  return ch;
}

/// Hitungan status untuk statistik. 'lost' dan 'pending' dilaporkan terpisah dan TIDAK masuk penyebut tingkat konfirmasi.
Map<String, int> liqStatusCounts(Iterable<LiqSample> xs) {
  final m = {for (final k in LiqStatus.values) k.name: 0};
  for (final x in xs) {
    m[x.status.name] = m[x.status.name]! + 1;
  }
  return m;
}

/// Tingkat konfirmasi = confirmed / (confirmed + failed + expired). lost dan pending dikecualikan; null bila penyebut 0.
double? liqConfirmRate(Iterable<LiqSample> xs) {
  final c = liqStatusCounts(xs);
  final den = c['confirmed']! + c['failed']! + c['expired']!;
  return den == 0 ? null : c['confirmed']! / den;
}

/// Hitungan klasifikasi untuk sampel berstatus confirmed: choch, mss (final), waiting (menunggu candle berikutnya), lost.
Map<String, int> liqKindCounts(Iterable<LiqSample> xs) {
  final m = {'choch': 0, 'mss': 0, 'waiting': 0, 'lost': 0};
  for (final x in xs) {
    if (x.status != LiqStatus.confirmed) continue;
    if (!x.kindDone) {
      m['waiting'] = m['waiting']! + 1;
    } else if (x.confirmKind == 'choch' || x.confirmKind == 'mss') {
      m[x.confirmKind!] = m[x.confirmKind!]! + 1;
    } else {
      m['lost'] = m['lost']! + 1;
    }
  }
  return m;
}

/// Tingkat klasifikasi = (choch + mss final) / (seluruh sampel confirmed). Terpisah dari [liqConfirmRate]; waiting dan lost tetap di penyebut
/// agar terlihat berapa konfirmasi yang belum/tidak bisa digolongkan. null bila tidak ada sampel confirmed.
double? liqClassRate(Iterable<LiqSample> xs) {
  final c = liqKindCounts(xs);
  final tot = c['choch']! + c['mss']! + c['waiting']! + c['lost']!;
  return tot == 0 ? null : (c['choch']! + c['mss']!) / tot;
}
