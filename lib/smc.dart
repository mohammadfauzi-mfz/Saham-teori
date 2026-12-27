import 'dart:math' as math;
import 'data.dart';
import 'theories.dart';

/// Smart Money Concept (heuristik algoritmik): struktur pasar (BOS/CHoCH), Order Block,
/// Fair Value Gap, likuiditas (EQH/EQL + sweep), premium/discount, dan setup entry.
/// Semua indeks adalah indeks candle pada list yang dianalisis.

/// Nama zona ala ICT: FVG bullish = BISI, FVG bearish = SIBI (OB/IFVG tetap).
String zoneName(String ref, bool bull) => ref == 'FVG' ? (bull ? 'BISI' : 'SIBI') : ref;

/// Parameter eksperimen mesin zona. Angka awal, BUKAN standar final; versi dicatat di setiap zona (algo).
class SmcParams {
  static const algo = 'z1';
  static int obMaxAge = 300; // umur OB (candle sejak break) sebelum berstatus EXPIRED
  static double partialDepth = 0.5; // kedalaman harga di dalam zona untuk status PARTIAL
  static double fvgBodyRatio = 0.5; // FVG berkualitas: body/range candle tengah minimal
  static double fvgBodyAtr = 0.8; // FVG berkualitas: body candle tengah minimal x ATR(14)
  static double mssBodyAtr = 1.0; // displacement MSS: body break candle >= x ATR(14) dari candle SEBELUM break
  static double mssBodyRatio = 0.6; // displacement MSS: body/range break candle minimal
  static double mssFvgGap = 0.15; // displacement MSS: gap FVG minimal x rata-rata range 100 candle sebelum break
  static double eqTolAtr = 0.15; // EQH/EQL: selisih maksimum seluruh klaster x ATR(14) titik-waktu (candle sebelum pivot yang bergabung)
  static int eqMinGap = 5; // EQH/EQL: jarak minimum (candle) antar pivot anggota klaster
  static int eqMaxAge = 300; // EQH/EQL: hanya pivot dalam sekian candle terakhir
  static int sweepSlowMax = 3; // sweep lambat: close kembali harus terjadi paling lambat sekian candle setelah breach pertama
  static int sweepLookback = 60; // kejadian sweep/breakout dicatat bila breach pertamanya dalam sekian candle terakhir
  static int sweepConfirmN = 10; // sweep: jendela (candle) menunggu CHoCH/MSS searah reversal (dipakai Tahap 3C)
  static int ifvgMaxAge = 120; // umur IFVG (candle sejak inversi) sebelum EXPIRED
}

/// Siklus hidup zona. fresh: belum tersentuh; touched: harga masuk (wick/close) < partialDepth; partial: >= partialDepth;
/// filled: (FVG) seluruh gap ditembus wick tanpa close melewati sisi jauh; invalidated: close melewati sisi jauh;
/// expired: OB melewati umur maksimal.
enum ZStatus { fresh, touched, partial, filled, invalidated, expired }

class SmcZone {
  final int from; // candle pembentuk zona
  final int brk; // candle yang mengonfirmasi (break) / sama dengan from untuk FVG
  final double lo, hi;
  final bool bull;
  final String kind; // 'OB' | 'FVG' | 'IFVG'
  int touches = 0; // berapa kali harga masuk ke zona setelah terbentuk (0 = segar)
  SmcZone(this.from, this.brk, this.lo, this.hi, this.bull, this.kind);

  // ---- metadata asal (Tahap 1) ----
  int get originIdx => from;
  int get brkIdx => brk;
  double? swingP; // OB: swing yang ditembus
  String why = ''; // alasan pemilihan / pembentukan
  double? origLo, origHi; // FVG/IFVG: batas gap asli (lo/hi bisa menyusut oleh isian sebagian)
  int? parent, invIdx; // IFVG: indeks candle tengah FVG induk, candle inversi
  bool? quality; // FVG: lolos kriteria kualitas eksperimen (hanya metadata)
  double qRatio = 0, qBodyAtr = 0;
  ZStatus status = ZStatus.fresh;
  int? firstTouchIdx;
  double? firstTouchPrice;
  bool wickOnly = true; // true = harga hanya menyentuh dengan wick, belum ada close di dalam zona
  double depth = 0; // kedalaman penetrasi terdalam (0..1) dari sisi masuk
  String algo = SmcParams.algo;
}

/// Jenis break struktur. init: break pertama dari trend 0 (belum ada tren sebelumnya; BUKAN BOS/MSS terkonfirmasi);
/// bos: break searah tren sebelumnya (kelanjutan); choch: break pertama melawan tren sebelumnya.
enum BreakKind { init, bos, choch }

class SmcBreak {
  final int from, to; // indeks swing yang ditembus -> candle penembus
  final double p;
  final bool bull, choch;
  // ---- metadata (Tahap 2A) ----
  final int prevTrend; // trend sebelum break (1 / -1 / 0)
  final double closeP; // close candle penembus
  final int pivotConfirmedAt; // candle saat pivot yang ditembus sah (pivot + k candle kanan)
  SmcBreak(this.from, this.to, this.p, this.bull, this.choch, {this.prevTrend = 0, this.closeP = 0, this.pivotConfirmedAt = -1});
  // ---- displacement (Tahap 2B): HANYA metadata eksperimen; tidak memengaruhi skor/gerbang/keputusan ----
  double atrPrev = 0, bodyAtr = 0, bodyRatio = 0; // ATR(14) dari candle sebelum break, body/ATR, body/range
  bool dirOk = false; // body break candle searah break
  bool dispBodyAtr = false; // body >= mssBodyAtr x ATR(14)
  bool dispRatio = false; // body/range >= mssBodyRatio
  bool dispFvg = false; // break candle (sebagai candle tengah) meninggalkan FVG searah
  bool fvgPending = false; // candle sesudah break belum ada: kriteria FVG belum dapat dinilai
  String dispWhy = '';
  /// Indeks candle saat klasifikasi displacement benar-benar TERSEDIA (bukan candle break): jalur ATR+ratio = candle break;
  /// jalur FVG = candle sesudah break (butuh satu candle lagi). null = belum/ tidak terkonfirmasi. Dibedakan dari breakIdx.
  int? confirmedAt;
  /// Displacement = (body searah, >= ATR, dan body/range cukup) ATAU break candle menghasilkan FVG searah.
  bool get displacement => (dirOk && dispBodyAtr && dispRatio) || dispFvg;
  /// MSS = CHoCH yang memenuhi kriteria displacement. (Label UI tetap memakai bendera choch lama.)
  bool get isMss => kind == BreakKind.choch && displacement;
  /// 'INIT' | 'BOS' | 'CHoCH' | 'MSS'
  String get typeName => kind == BreakKind.init ? 'INIT' : (kind == BreakKind.bos ? 'BOS' : (isMss ? 'MSS' : 'CHoCH'));
  int get pivotIdx => from;
  int get breakIdx => to;
  BreakKind get kind => prevTrend == 0 ? BreakKind.init : (choch ? BreakKind.choch : BreakKind.bos);
  /// BOS terkonfirmasi: kelanjutan searah tren yang sudah ada (INIT tidak dihitung).
  bool get isBos => kind == BreakKind.bos;
  String get label => choch ? (displacement ? 'MSS' : 'CHoCH') : 'BOS'; // label UI: MSS = CHoCH + displacement (INIT tampil seperti BOS)
}

class SmcLiq {
  final int i;
  final double p;
  final bool high; // true = EQH (buy-side liquidity), false = EQL (sell-side)
  SmcLiq(this.i, this.p, this.high);
}

/// Status klaster EQH/EQL: active = belum ada wick melewati level; swept = wick pertama melewati level tetapi close kembali;
/// broken = candle pertama yang melewati level ditutup di luarnya.
enum EqStatus { active, swept, broken }

/// Klaster pivot equal high/low (Tahap 3A). Metadata saja: tidak dipakai skor, keputusan, SL/TP, notifikasi, maupun UI.
class EqLevel {
  final bool high; // true = EQH
  final double level; // representatif: tertinggi (EQH) / terendah (EQL) anggota
  final List<int> members; // indeks pivot anggota (berurutan)
  final double tol; // toleransi yang dipakai saat anggota terakhir bergabung (ATR titik-waktu)
  final int k; // lebar fraktal pivot
  EqStatus status = EqStatus.active;
  int? breachIdx; // candle pertama yang melewati level
  DateTime? anchorT; // waktu candle anggota PERTAMA: identitas klaster yang tidak berubah saat pivot baru bergabung
  String get id => '${high ? 'EQH' : 'EQL'}@${anchorT?.toUtc().millisecondsSinceEpoch}';
  int age = 0; // candle sejak anggota terakhir sampai candle terakhir
  bool expired = false; // age > eqMaxAge: tetap di riwayat, bukan level likuiditas aktif
  int touchesAfter = 0; // episode harga mendekati level (dalam tol) sesudah anggota terakhir, sebelum breach
  EqLevel(this.high, this.level, this.members, this.tol, this.k);
  int get count => members.length;
  int get firstIdx => members.first;
  int get lastIdx => members.last;
  int get confirmedAt => members.last + k; // pivot terakhir baru sah setelah k candle di kanannya
}

/// Klaster pivot equal (Tahap 3A). Pivot diproses berurutan; bergabung ke klaster bila: jarak >= eqMinGap dari anggota terakhir,
/// seluruh sebaran klaster <= eqTolAtr x ATR(14) dari candle SEBELUM pivot itu (titik-waktu, tidak bergantung ATR terbaru),
/// dan tidak ada candle di antara anggota pertama dan pivot yang melewati level + toleransi. Satu klaster = satu level.
List<EqLevel> buildEqLevels(List<Candle> d, List<int> pivs, bool high, int k) {
  final n = d.length;
  double hp(int i) => high ? d[i].h : d[i].l;
  final ms = <List<int>>[];
  final lv = <double>[], edge = <double>[], tl = <double>[];
  for (final p in pivs) {
    if (p < 2) continue;
    final tol = SmcParams.eqTolAtr * _atrAt(d, p - 1);
    var best = -1;
    var bd = double.infinity;
    for (var c = 0; c < ms.length; c++) {
      if (p - ms[c].last < SmcParams.eqMinGap) continue;
      final nl = high ? math.max(lv[c], hp(p)) : math.min(lv[c], hp(p));
      final ne = high ? math.min(edge[c], hp(p)) : math.max(edge[c], hp(p));
      if ((nl - ne).abs() > tol) continue;
      var ok = true;
      for (var j = ms[c].first + 1; j < p; j++) {
        if (high ? d[j].h > nl + tol : d[j].l < nl - tol) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;
      final dist = (hp(p) - lv[c]).abs();
      if (dist < bd) {
        bd = dist;
        best = c;
      }
    }
    if (best >= 0) {
      ms[best].add(p);
      lv[best] = high ? math.max(lv[best], hp(p)) : math.min(lv[best], hp(p));
      edge[best] = high ? math.min(edge[best], hp(p)) : math.max(edge[best], hp(p));
      tl[best] = tol;
    } else {
      ms.add([p]);
      lv.add(hp(p));
      edge.add(hp(p));
      tl.add(tol);
    }
  }
  final out = <EqLevel>[];
  for (var c = 0; c < ms.length; c++) {
    if (ms[c].length < 2) continue;
    final e = EqLevel(high, lv[c], ms[c], tl[c], k);
    e.anchorT = d[e.firstIdx].t;
    e.age = n - 1 - e.lastIdx;
    e.expired = e.age > SmcParams.eqMaxAge;
    var near = false;
    for (var j = e.lastIdx + 1; j < n; j++) {
      final past = high ? d[j].h > e.level : d[j].l < e.level;
      if (past) {
        e.breachIdx = j;
        e.status = (high ? d[j].c > e.level : d[j].c < e.level) ? EqStatus.broken : EqStatus.swept;
        break;
      }
      final close = high ? d[j].h >= e.level - e.tol : d[j].l <= e.level + e.tol;
      if (close && !near) e.touchesAfter++;
      near = close;
    }
    out.add(e);
  }
  return out;
}

/// Jenis kejadian di sekitar level likuiditas (Tahap 3B). fast: wick melewati level dan candle yang SAMA close kembali di dalam;
/// slow: candle breach close di luar, lalu salah satu dari sweepSlowMax candle berikutnya close kembali di dalam;
/// breakout: close tetap di luar (bukan sweep).
enum LiqKind { fast, slow, breakout }

/// Satu kejadian per level: identitas [id] = sumber:tag:indeks-level:arah. Hanya BREACH PERTAMA sebuah level yang dicatat;
/// candle berikutnya yang melewati level yang sama tidak membuat kejadian baru. Metadata saja (bukan skor/keputusan).
class LiqEvent {
  /// Identitas stabil berbasis WAKTU candle breach pertama (bukan indeks, bukan anggota klaster): 'LIQ:ms-epoch-UTC:arah'. Tidak bergantung pada
  /// jendela data, pada anggota pertama klaster yang terbuang, maupun pada sumber level; satu candle yang menyapu beberapa level di sisi yang sama
  /// = SATU kejadian (level terluar dipilih, sisanya di [merged]). Dipakai untuk menghapus duplikat sampel.
  final String id, source, tag; // source: 'eq' | 'swing' | 'lvl' (level terluar yang disapu)
  final List<String> merged = []; // 'sumber:tag' level lain yang disapu candle yang sama (tergabung ke kejadian ini)
  final DateTime anchorT; // waktu candle jangkar level (metadata; dapat berubah bila candle awal terbuang dari jendela data)
  final DateTime eventT, confirmedT; // waktu candle breach pertama dan candle konfirmasi (metadata; id tidak bergantung indeks)
  final bool high; // true = likuiditas atas (high) yang disapu -> reversal turun
  final double level;
  final int levelIdx; // metadata indeks: anggota terakhir klaster yang sudah terkonfirmasi saat kejadian / pivot / awal level harian (bukan identitas)
  final LiqKind kind;
  final int eventIdx; // candle breach pertama (wick pertama melewati level)
  final int confirmedAt; // fast: = eventIdx; slow: candle yang close kembali; breakout: = eventIdx
  final int extremeIdx;
  final double extreme; // ekstrem wick sampai confirmedAt (breakout: sampai akhir jendela pengamatan)
  final double wickDepth, wickDepthAtr; // kedalaman wick melewati level (harga, x ATR titik-waktu)
  final double closeDist, closeDistAtr; // jarak close (candle confirmedAt) dari level: + di dalam, - di luar (breakout)
  final double atrAt; // ATR(14) dari candle sebelum breach
  final bool slowOpen; // breakout yang jendela sweep lambatnya belum selesai (masih bisa menjadi slow)
  LiqEvent(this.id, this.anchorT, this.eventT, this.confirmedT, this.source, this.tag, this.high, this.level, this.levelIdx, this.kind, this.eventIdx, this.confirmedAt,
      this.extremeIdx, this.extreme, this.wickDepth, this.wickDepthAtr, this.closeDist, this.closeDistAtr, this.atrAt, this.slowOpen);
  bool get isSweep => kind != LiqKind.breakout;
  /// Arah reversal yang diharapkan bila sweep: true = naik (sweep low), false = turun (sweep high); null untuk breakout.
  bool? get reversalBull => isSweep ? !high : null;
}

LiqEvent? _liqEvent(List<Candle> d, String source, String tag, bool high, double level, int levelIdx, int anchorIdx,
    {required int scanFrom, required int validFrom}) {
  final n = d.length;
  bool past(int i) => high ? d[i].h > level : d[i].l < level;
  bool inside(int i) => high ? d[i].c < level : d[i].c > level;
  var j = -1;
  for (var i = math.max(0, scanFrom); i < n; i++) {
    if (past(i)) {
      j = i;
      break;
    }
  }
  if (j < 0 || j < validFrom || j < 2 || j < n - SmcParams.sweepLookback) return null;
  final atrB = _atrAt(d, j - 1);
  var kind = LiqKind.breakout;
  var conf = j;
  var end = math.min(j + SmcParams.sweepSlowMax, n - 1);
  if (inside(j)) {
    kind = LiqKind.fast;
    end = j;
  } else {
    for (var q = j + 1; q <= end; q++) {
      if (inside(q)) {
        kind = LiqKind.slow;
        conf = q;
        end = q;
        break;
      }
    }
  }
  var ex = j;
  for (var i = j; i <= end; i++) {
    if (high ? d[i].h > d[ex].h : d[i].l < d[ex].l) ex = i;
  }
  final exP = high ? d[ex].h : d[ex].l;
  final wd = high ? exP - level : level - exP;
  final cd = high ? level - d[conf].c : d[conf].c - level;
  final slowOpen = kind == LiqKind.breakout && j + SmcParams.sweepSlowMax > n - 1;
  return LiqEvent('LIQ:${d[j].t.toUtc().millisecondsSinceEpoch}:${high ? 'H' : 'L'}', d[anchorIdx].t, d[j].t, d[conf].t, source, tag, high, level, levelIdx, kind, j, conf, ex, exP, wd,
      atrB > 0 ? wd / atrB : 0, cd, atrB > 0 ? cd / atrB : 0, atrB, slowOpen);
}

/// Kejadian sweep/breakout dari tiga sumber: klaster EQH/EQL, pivot swing (selain anggota klaster, agar tidak ganda), dan level
/// harian/pekan/Asia. Satu candle bisa menyentuh beberapa level berbeda (beberapa kejadian dengan id berbeda).
List<LiqEvent> buildLiqEvents(List<Candle> d, int k, List<int> pivH, List<int> pivL, List<EqLevel> eqs, List<SmcLvl> lvls) {
  final n = d.length;
  final out = <LiqEvent>[];
  void add(LiqEvent? e) {
    if (e != null) out.add(e);
  }

  // Titik-waktu (aturan konservatif): pivot baru boleh dipakai mulai candle SESUDAH candle konfirmasinya (indeks pivot + k) selesai, yaitu
  // untuk kejadian pada candle j dengan pivot + k + 1 <= j. Pivot fraktal sejati tidak pernah bisa ditembus dalam k candle kanannya, jadi
  // aturan ini tidak kehilangan kejadian swing; ia hanya menghilangkan ambiguitas urutan wick vs konfirmasi pada candle konfirmasi.
  final cl = <String, EqLevel>{};
  for (final e in eqs) {
    for (final m in e.members) {
      cl['${e.high}$m'] = e;
    }
    if (e.expired) continue; // kedaluwarsa: riwayat saja
    // Level klaster pada candle j hanya dari anggota yang sudah terkonfirmasi sebelum j (m + k < j). Pivot yang bergabung SESUDAH kejadian tidak
    // mengubah level maupun identitas kejadian. Bila level sudah ditembus wick setelah anggota terakhir yang diketahui dan sebelum klaster
    // dikenal (mis. anggota pertama disapu sebelum anggota kedua terkonfirmasi), kejadiannya sudah dicatat sebagai swing: tidak dihitung lagi.
    var cnt = 0;
    var lv = 0.0;
    for (var j = e.members[1] + e.k + 1; j < n; j++) {
      while (cnt < e.members.length && e.members[cnt] + e.k < j) {
        final v = e.high ? d[e.members[cnt]].h : d[e.members[cnt]].l;
        lv = cnt == 0 ? v : (e.high ? math.max(lv, v) : math.min(lv, v));
        cnt++;
      }
      if (cnt < 2) continue;
      if (e.high ? d[j].h > lv : d[j].l < lv) {
        final last = e.members[cnt - 1];
        var swept = false;
        for (var q = last + 1; q < j; q++) {
          if (e.high ? d[q].h > lv : d[q].l < lv) {
            swept = true;
            break;
          }
        }
        if (!swept && j - last <= SmcParams.eqMaxAge) {
          add(_liqEvent(d, 'eq', e.high ? 'EQH' : 'EQL', e.high, lv, last, e.firstIdx, scanFrom: j, validFrom: j));
        }
        break; // breach pertama = satu-satunya kejadian klaster ini
      }
    }
  }
  // Pivot swing: hanya dipakai bila konfirmasinya sudah SELESAI sebelum candle breach (validFrom = p + k + 1). Pivot anggota klaster dihitung sebagai swing
  // bila breach pertamanya terjadi SEBELUM klaster dikenal (anggota kedua belum terkonfirmasi); sesudahnya klaster yang menanganinya.
  void swing(int p, bool high) {
    final ev = _liqEvent(d, 'swing', high ? 'SWH' : 'SWL', high, high ? d[p].h : d[p].l, p, p, scanFrom: p + 1, validFrom: p + k + 1);
    if (ev == null) return;
    final c = cl['$high$p'];
    if (c != null && !c.expired && ev.eventIdx >= c.members[1] + c.k + 1) return;
    add(ev);
  }

  for (final p in pivH) {
    swing(p, true);
  }
  for (final p in pivL) {
    swing(p, false);
  }
  for (final lv in lvls) {
    add(_liqEvent(d, 'lvl', lv.tag, lv.high, lv.p, lv.from, lv.from, scanFrom: lv.from, validFrom: lv.from));
  }
  // Satu candle + satu sisi = satu kejadian: pilih level terluar (EQH/swing high tertinggi, EQL/swing low terendah); seri -> eq, swing, lvl.
  int rank(LiqEvent e) => e.source == 'eq' ? 0 : (e.source == 'swing' ? 1 : 2);
  final byId = <String, LiqEvent>{};
  for (final e in out) {
    final o = byId[e.id];
    if (o == null) {
      byId[e.id] = e;
      continue;
    }
    final outer = e.high ? e.level > o.level : e.level < o.level;
    final tie = e.level == o.level && rank(e) < rank(o);
    final w = (outer || tie) ? e : o, l = (outer || tie) ? o : e;
    w.merged.addAll([...l.merged, '${l.source}:${l.tag}']);
    byId[e.id] = w;
  }
  final res = byId.values.toList()
    ..sort((a, b) {
      final c = a.eventIdx.compareTo(b.eventIdx);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  return res;
}

/// Level harian/pekan/sesi Asia sebagai likuiditas (PDH/PDL, PWH/PWL, AsH/AsL).
class SmcLvl {
  final String tag;
  final double p;
  final bool high, swept;
  final int from; // indeks candle pertama setelah level terbentuk
  SmcLvl(this.tag, this.p, this.high, this.from, this.swept);
}

class SmcSetup {
  final bool buy;
  final String ref; // 'OB' | 'FVG'
  final double lo, hi, entry, sl, tp1, tp2, rr;
  final bool inZone;
  final String note;
  final int touches;
  final SmcZone? zone; // zona asal setup (metadata)
  SmcSetup(this.buy, this.ref, this.lo, this.hi, this.entry, this.sl, this.tp1, this.tp2, this.rr,
      this.inZone, this.note,
      {this.touches = 0, this.zone});
  bool get fresh => touches == 0 || (inZone && touches <= 1);
}

class Smc {
  final int trend; // 1 bullish, -1 bearish, 0 belum jelas
  final double price, atr;
  final List<SmcBreak> breaks;
  /// Seluruh break (BOS/CHoCH/INIT) pada data analisis, berurutan. [breaks] di atas tetap 6 terakhir (tidak berubah); ini hanya untuk
  /// penelusuran/Uji maju (mis. CHoCH/MSS setelah sweep) agar tidak terpotong.
  final List<SmcBreak> allBreaks;
  final List<SmcZone> obs, fvgs;
  final List<SmcLiq> liq;
  /// Klaster EQH/EQL (Tahap 3A, metadata; `liq` lama tidak berubah).
  final List<EqLevel> eqLevels;
  /// Klaster EQ yang masih menjadi level likuiditas aktif: belum kedaluwarsa (eqMaxAge) dan belum ada wick melewatinya.
  List<EqLevel> get eqActive => [for (final e in eqLevels) if (!e.expired && e.status == EqStatus.active) e];
  /// Kejadian likuiditas (Tahap 3B): sweep cepat/lambat dan breakout, satu kejadian per level (metadata; tidak dipakai keputusan).
  final List<LiqEvent> liqEvents;
  List<LiqEvent> get sweepEvents => [for (final e in liqEvents) if (e.isSweep) e];
  List<LiqEvent> get breakouts => [for (final e in liqEvents) if (!e.isSweep) e];
  final String? sweep;
  final bool? sweepBull; // true = sweep low (bullish), false = sweep high (bearish)
  final double? eq, rangeHi, rangeLo, pd; // pd = posisi harga dalam range (0 = dasar, 100 = puncak)
  final SmcSetup? setup;
  final String setupNote;
  final int trendMajor; // struktur utama (swing 10 candle) sebagai pembanding struktur internal
  int get trendInternal => trend; // struktur internal (pivot k=3 pada TF analisis)
  /// TREND CONFLICT: internal dan major sama-sama jelas (bukan 0) tetapi berlawanan arah.
  /// TREND UNCLEAR ([trendUnclear]): salah satu atau keduanya belum jelas (0). Keduanya saling lepas.
  /// Catatan: peringatan UI "berbeda dari struktur internal" (analysis_page.dart) memakai aturan `major != 0 && major != internal`,
  /// jadi menyala untuk conflict DAN untuk kasus internal=0 dengan major jelas (unclear). UI sengaja tidak diubah.
  bool get conflict => trendState(trend, trendMajor) == 'conflict';
  bool get trendUnclear => trendState(trend, trendMajor) == 'unclear';
  final List<SmcLvl> lvls;
  /// Riwayat zona (OB/FVG/IFVG) beserta status akhirnya, termasuk yang INVALIDATED/FILLED/EXPIRED. Hanya untuk penelusuran: bukan kandidat entry.
  final List<SmcZone> hist;
  /// Zona yang boleh dipakai sebagai kandidat/konteks keputusan: bukan EXPIRED/FILLED/INVALIDATED (obs/fvgs masih memuat OB EXPIRED untuk tampilan).
  List<SmcZone> get live => [
        for (final z in [...obs, ...fvgs])
          if (z.status != ZStatus.expired && z.status != ZStatus.filled && z.status != ZStatus.invalidated) z
      ];
  Smc(this.trend, this.price, this.atr, this.breaks, this.obs, this.fvgs, this.liq, this.sweep,
      this.sweepBull, this.eq, this.rangeHi, this.rangeLo, this.pd, this.setup, this.setupNote,
      {this.trendMajor = 0, this.lvls = const [], this.hist = const [], this.eqLevels = const [], this.liqEvents = const [], this.allBreaks = const []});

  String get trendName => trend == 1 ? 'Bullish' : (trend == -1 ? 'Bearish' : 'Belum jelas');
  String get zoneName => pd == null ? '-' : (pd! < 45 ? 'Discount' : (pd! > 55 ? 'Premium' : 'Equilibrium'));
}

/// Menahan tampilan setup lama saat arah setup berbalik, sampai kondisi baru bertahan 3 pembaruan berturut-turut.
/// Dipakai bersama oleh halaman Analisis dan indikator melayang agar statusnya sama.
class SmcHold {
  Smc? cur;
  int n = 0;
  String? note;
  void reset() {
    cur = null;
    n = 0;
    note = null;
  }

  Smc? apply(Smc? ns) {
    final os = cur;
    if (os?.setup != null && ns?.setup != null && os!.setup!.buy != ns!.setup!.buy) {
      n++;
      note = 'Setup berbalik arah (${ns.setup!.buy ? 'BUY' : 'SELL'}) terdeteksi, menunggu konfirmasi $n/3. Tampilan setup lama dipertahankan.';
      if (n < 3) return os;
    }
    n = 0;
    note = null;
    cur = ns;
    return ns;
  }
}

/// [force]: paksa arah setup (1 = buy, -1 = sell) untuk setup alternatif yang berlawanan dengan struktur internal.
/// [live]: harga real-time; struktur tetap dari candle di [d] (close), tetapi posisi harga/zona/entry memakai [live].
Smc? analyzeSmc(List<Candle> d, {int k = 3, bool idx = false, int? force, double? live}) {
  final n = d.length;
  if (n < 60) return null;
  final s0 = math.max(0, n - 600);
  final price = live ?? d.last.c;

  // ATR(14) dan rata-rata rentang candle
  var tr = 0.0, trN = 0;
  for (var i = math.max(1, n - 14); i < n; i++) {
    tr += math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));
    trN++;
  }
  final atr = tr / trN;
  var rs = 0.0;
  final r0 = math.max(0, n - 100);
  for (var i = r0; i < n; i++) {
    rs += d[i].h - d[i].l;
  }
  final avgR = rs / (n - r0);
  final minGap = 0.15 * avgR;

  // fractal swing (k candle kiri & kanan)
  final isH = List<bool>.filled(n, false), isL = List<bool>.filled(n, false);
  for (var i = s0 + k; i < n - k; i++) {
    var hh = true, ll = true;
    for (var j = i - k; j <= i + k; j++) {
      if (j == i) continue;
      if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
      if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
    }
    isH[i] = hh;
    isL[i] = ll;
  }

  // struktur: BOS / CHoCH + Order Block
  var trend = 0;
  var hIdx = -1, lIdx = -1;
  var hP = 0.0, lP = 0.0;
  var hBroken = true, lBroken = true;
  final pivH = <int>[], pivL = <int>[];
  final breaks = <SmcBreak>[];
  final allObs = <SmcZone>[];
  for (var i = s0; i < n; i++) {
    final pi = i - k;
    if (pi >= s0 + k) {
      if (isH[pi]) {
        pivH.add(pi);
        hIdx = pi;
        hP = d[pi].h;
        hBroken = false;
      }
      if (isL[pi]) {
        pivL.add(pi);
        lIdx = pi;
        lP = d[pi].l;
        lBroken = false;
      }
    }
    if (!hBroken && d[i].c > hP) {
      breaks.add(SmcBreak(hIdx, i, hP, true, trend == -1, prevTrend: trend, closeP: d[i].c, pivotConfirmedAt: hIdx + k));
      trend = 1;
      hBroken = true;
      var a = (lIdx >= 0 && lIdx < i) ? lIdx : math.max(s0, i - 15);
      a = math.max(a, i - 60);
      // OB = candle bearish TERAKHIR sebelum candle penembus (displacement); tanpa fallback ke candle lain
      var best = -1;
      for (var j = i - 1; j >= a; j--) {
        if (d[j].c < d[j].o) {
          best = j;
          break;
        }
      }
      if (best != -1) {
        allObs.add(SmcZone(best, i, d[best].l, d[best].h, true, 'OB')
          ..swingP = hP
          ..why = 'candle bearish terakhir sebelum BOS bullish di $i');
      }
    } else if (!lBroken && d[i].c < lP) {
      breaks.add(SmcBreak(lIdx, i, lP, false, trend == 1, prevTrend: trend, closeP: d[i].c, pivotConfirmedAt: lIdx + k));
      trend = -1;
      lBroken = true;
      var a = (hIdx >= 0 && hIdx < i) ? hIdx : math.max(s0, i - 15);
      a = math.max(a, i - 60);
      var best = -1;
      for (var j = i - 1; j >= a; j--) {
        if (d[j].c > d[j].o) {
          best = j;
          break;
        }
      }
      if (best != -1) {
        allObs.add(SmcZone(best, i, d[best].l, d[best].h, false, 'OB')
          ..swingP = lP
          ..why = 'candle bullish terakhir sebelum BOS bearish di $i');
      }
    }
  }

  for (final b in breaks) {
    _evalDisp(d, b);
  }

  // Order Block yang belum INVALIDATED (close belum menembus sisi jauh); status dihitung satu pintu oleh applyZoneStatus
  for (final z in allObs) {
    applyZoneStatus(d, z);
  }
  final obs = allObs.where((z) => z.status != ZStatus.invalidated).toList();
  List<SmcZone> lastN(List<SmcZone> l, bool bull, int m) {
    final x = l.where((z) => z.bull == bull).toList()..sort((a, b) => b.from.compareTo(a.from));
    return x.take(m).toList();
  }

  final obsKeep = [...lastN(obs, true, 3), ...lastN(obs, false, 3)];

  // Fair Value Gap yang belum terisi penuh
  final hist = <SmcZone>[...allObs];
  final fv = <SmcZone>[];
  for (var i = math.max(s0 + 2, n - 400); i < n; i++) {
    // displacement: candle tengah harus cukup besar (bukan gap kecil di pasar sepi)
    if (d[i - 1].h - d[i - 1].l < 0.8 * avgR) continue;
    if (d[i].l - d[i - 2].h > minGap) {
      final lo = d[i - 2].h;
      var hi = d[i].l;
      final oHi = d[i].l;
      var filled = false;
      for (var j = i + 1; j < n; j++) {
        if (d[j].l <= lo) {
          filled = true;
          break;
        }
        if (d[j].l < hi) hi = d[j].l;
      }
      {
        final hz = SmcZone(i - 1, i, lo, oHi, true, 'FVG')
          ..origLo = lo
          ..origHi = oHi
          ..why = 'gap 3 candle bullish';
        _fvgQuality(d, i, true, hz);
        applyZoneStatus(d, hz);
        hist.add(hz);
      }
      if (!filled && hi - lo >= 0.5 * minGap) {
        final z = SmcZone(i - 1, i, lo, hi, true, 'FVG')
          ..origLo = lo
          ..origHi = oHi
          ..why = 'gap 3 candle bullish';
        _fvgQuality(d, i, true, z);
        fv.add(z);
      }
    } else if (d[i - 2].l - d[i].h > minGap) {
      var lo = d[i].h;
      final hi = d[i - 2].l;
      final oLo = d[i].h;
      var filled = false;
      for (var j = i + 1; j < n; j++) {
        if (d[j].h >= hi) {
          filled = true;
          break;
        }
        if (d[j].h > lo) lo = d[j].h;
      }
      {
        final hz = SmcZone(i - 1, i, oLo, hi, false, 'FVG')
          ..origLo = oLo
          ..origHi = hi
          ..why = 'gap 3 candle bearish';
        _fvgQuality(d, i, false, hz);
        applyZoneStatus(d, hz);
        hist.add(hz);
      }
      if (!filled && hi - lo >= 0.5 * minGap) {
        final z = SmcZone(i - 1, i, lo, hi, false, 'FVG')
          ..origLo = oLo
          ..origHi = hi
          ..why = 'gap 3 candle bearish';
        _fvgQuality(d, i, false, z);
        fv.add(z);
      }
    }
  }
  // Inverse FVG (IFVG): FVG yang ditembus PENUTUPAN candle, sehingga perannya terbalik
  // (FVG bullish yang ditembus ke bawah = resisten; FVG bearish yang ditembus ke atas = dukungan).
  final ifv = <SmcZone>[];
  for (var i = math.max(s0 + 2, n - 300); i < n; i++) {
    if (d[i - 1].h - d[i - 1].l < 0.8 * avgR) continue;
    final bullGap = d[i].l - d[i - 2].h > minGap;
    final bearGap = d[i - 2].l - d[i].h > minGap;
    if (!bullGap && !bearGap) continue;
    final lo = bullGap ? d[i - 2].h : d[i].h;
    final hi = bullGap ? d[i].l : d[i - 2].l;
    if (hi - lo < 0.5 * minGap) continue;
    int? inv;
    for (var j = i + 1; j < n; j++) {
      if (bullGap ? d[j].c < lo : d[j].c > hi) {
        inv = j;
        break;
      }
    }
    if (inv == null) continue;
    final zi = SmcZone(i - 1, inv, lo, hi, !bullGap, 'IFVG')
      ..origLo = lo
      ..origHi = hi
      ..parent = i - 1
      ..invIdx = inv
      ..why = 'FVG ${bullGap ? 'bullish' : 'bearish'} ditembus close di $inv (peran terbalik)';
    applyZoneStatus(d, zi); // INVALIDATED bila harga menutup kembali melewati sisi asal
    if (n - 1 - inv > SmcParams.ifvgMaxAge && zi.status != ZStatus.invalidated) zi.status = ZStatus.expired;
    hist.add(zi);
    if (zi.status != ZStatus.invalidated && zi.status != ZStatus.expired) ifv.add(zi);
  }
  final fvKeep = [...lastN(fv, true, 3), ...lastN(fv, false, 3), ...lastN(ifv, true, 2), ...lastN(ifv, false, 2)];
  for (final z in [...obsKeep, ...fvKeep]) {
    applyZoneStatus(d, z); // touches + status dari satu pemindaian (status = sumber kebenaran)
  }
  final lvls = _levels(d);
  final trendMajor = _majorTrend(d, s0, 10);

  // Likuiditas: equal highs/lows yang belum disapu
  final tol = 0.15 * atr;
  final liq = <SmcLiq>[];
  final pH = pivH.where((i) => i >= n - 300).toList();
  final pL = pivL.where((i) => i >= n - 300).toList();
  for (var x = 0; x < pH.length; x++) {
    for (var y = x + 1; y < pH.length; y++) {
      final a = pH[x], b = pH[y];
      if (b - a < 5 || (d[a].h - d[b].h).abs() > tol) continue;
      final lvl = math.max(d[a].h, d[b].h);
      var swept = false;
      for (var j = b + 1; j < n; j++) {
        if (d[j].h > lvl) {
          swept = true;
          break;
        }
      }
      if (!swept && !liq.any((q) => q.high && (q.p - lvl).abs() <= tol)) liq.add(SmcLiq(b, lvl, true));
    }
  }
  for (var x = 0; x < pL.length; x++) {
    for (var y = x + 1; y < pL.length; y++) {
      final a = pL[x], b = pL[y];
      if (b - a < 5 || (d[a].l - d[b].l).abs() > tol) continue;
      final lvl = math.min(d[a].l, d[b].l);
      var swept = false;
      for (var j = b + 1; j < n; j++) {
        if (d[j].l < lvl) {
          swept = true;
          break;
        }
      }
      if (!swept && !liq.any((q) => !q.high && (q.p - lvl).abs() <= tol)) liq.add(SmcLiq(b, lvl, false));
    }
  }

  // Sweep terbaru (6 candle terakhir): wick menembus swing tapi close kembali
  String? sweep;
  bool? sweepBull;
  for (var j = n - 1; j >= n - 6 && sweep == null; j--) {
    for (final p in pivH.reversed) {
      if (p >= j - 1) continue;
      final lvl = d[p].h;
      if (d[j].h > lvl && d[j].c < lvl) {
        var prior = false;
        for (var q = p + 1; q < j; q++) {
          if (d[q].h > lvl) {
            prior = true;
            break;
          }
        }
        if (!prior) {
          sweep = 'Sweep high ${f0(lvl)} (${n - 1 - j} candle lalu): likuiditas atas diambil, waspada reversal turun';
          sweepBull = false;
          break;
        }
      }
    }
    if (sweep != null) break;
    for (final p in pivL.reversed) {
      if (p >= j - 1) continue;
      final lvl = d[p].l;
      if (d[j].l < lvl && d[j].c > lvl) {
        var prior = false;
        for (var q = p + 1; q < j; q++) {
          if (d[q].l < lvl) {
            prior = true;
            break;
          }
        }
        if (!prior) {
          sweep = 'Sweep low ${f0(lvl)} (${n - 1 - j} candle lalu): likuiditas bawah diambil, waspada reversal naik';
          sweepBull = true;
          break;
        }
      }
    }
  }

  if (sweep == null) {
    for (var j = n - 1; j >= n - 6 && sweep == null; j--) {
      for (final lv in lvls) {
        if (j < lv.from) continue;
        var prior = false;
        for (var q = lv.from; q < j; q++) {
          if (lv.high ? d[q].h > lv.p : d[q].l < lv.p) {
            prior = true;
            break;
          }
        }
        if (prior) continue;
        if (lv.high ? (d[j].h > lv.p && d[j].c < lv.p) : (d[j].l < lv.p && d[j].c > lv.p)) {
          sweep = 'Sweep ${lv.tag} ${f0(lv.p)} (${n - 1 - j} candle lalu): likuiditas ${lv.high ? 'atas' : 'bawah'} diambil, waspada reversal ${lv.high ? 'turun' : 'naik'}';
          sweepBull = !lv.high;
          break;
        }
      }
    }
  }

  // Premium / Discount: range 100 candle terakhir
  var rHi = -double.infinity, rLo = double.infinity;
  for (var i = r0; i < n; i++) {
    rHi = math.max(rHi, d[i].h);
    rLo = math.min(rLo, d[i].l);
  }
  final eq = (rHi + rLo) / 2;
  final pd = rHi > rLo ? (price - rLo) / (rHi - rLo) * 100 : 50.0;

  // Setup entry: zona OB/FVG searah struktur yang belum termitigasi, terdekat dengan harga
  SmcSetup? setup;
  var note = '';
  final tSel = force ?? trend;
  if (tSel == 0) {
    note = 'Struktur belum jelas (belum ada BOS/MSS). Tunggu konfirmasi.';
  } else if (idx && tSel == -1) {
    note = 'Struktur bearish. Saham tidak bisa di-short oleh trader ritel: hindari beli, atau tunggu MSS bullish (balik naik).';
  } else {
    final buy = tSel == 1;
    final zones = [...obsKeep, ...fvKeep].where((z) => z.bull == buy && z.status != ZStatus.expired).toList();
    final cand = zones.where((z) => buy ? z.lo <= price : z.hi >= price).toList();
    if (cand.isEmpty) {
      note = 'Belum ada OB/FVG ${buy ? 'bullish' : 'bearish'} yang belum termitigasi ${buy ? 'di bawah' : 'di atas'} harga.';
    } else {
      cand.sort((a, b) {
        final da = buy ? (price - a.hi).abs() : (a.lo - price).abs();
        final db = buy ? (price - b.hi).abs() : (b.lo - price).abs();
        final c = da.compareTo(db);
        return c != 0 ? c : (a.kind == 'OB' ? -1 : 1);
      });
      // Utamakan zona berkonfluensi (bertumpuk dengan zona searah lain) di antara zona yang jaraknya
      // tak jauh lebih dari yang terdekat; bila sama, OB lebih dulu, lalu yang terdekat.
      double dz(SmcZone a) => buy ? (price - a.hi).abs() : (a.lo - price).abs();
      // zona sangat lebar (> 1,5 ATR) tidak dihitung sebagai konfluensi: terlalu mudah bertumpuk dengan apa saja
      int conf(SmcZone a) => zones.where((o) => !identical(o, a) && (o.hi - o.lo) <= 1.5 * atr && o.lo <= a.hi && a.lo <= o.hi).length;
      final near = cand.where((a) => dz(a) <= dz(cand.first) + 3 * atr).toList()
        ..sort((a, b) {
          // zona sempit (presisi) lebih dulu daripada zona lebar; lalu konfluensi terbanyak
          final wa = (a.hi - a.lo) > 1.5 * atr, wb = (b.hi - b.lo) > 1.5 * atr;
          if (wa != wb) return wa ? 1 : -1;
          final c = conf(b).compareTo(conf(a));
          if (c != 0) return c;
          if (a.kind != b.kind) return a.kind == 'OB' ? -1 : 1;
          return dz(a).compareTo(dz(b));
        });
      final z = near.first;
      final nConf = conf(z);
      final inZone0 = price >= z.lo && price <= z.hi;
      // Zona lebar (> 1,5 ATR): entry diperhalus ke 50% zona (consequent encroachment) agar SL tidak terlalu jauh
      // dan RR lebih baik; "di zona" baru berlaku bila harga sudah mencapai setengah zona yang searah.
      final wide = (z.hi - z.lo) > 1.5 * atr;
      final mid = (z.lo + z.hi) / 2;
      final inZone = wide ? (inZone0 && (buy ? price <= mid : price >= mid)) : inZone0;
      // Entry: harga sekarang jika sudah di area entry, jika belum di tepi zona terdekat (zona lebar: 50% zona).
      final entry = inZone ? price : (wide ? mid : (buy ? z.hi : z.lo));
      // SL 1 ATR di luar sisi jauh zona agar tidak mudah tersapu wick.
      final sl = buy ? z.lo - 1.0 * atr : z.hi + 1.0 * atr;
      final risk = (entry - sl).abs();
      if (risk <= 0) {
        note = 'Zona terlalu sempit untuk dihitung.';
      } else {
        // target = likuiditas / swing yang belum disapu searah arah
        final targets = <double>[];
        for (final q in liq) {
          if (buy ? (q.high && q.p > entry) : (!q.high && q.p < entry)) targets.add(q.p);
        }
        for (final lv in lvls) {
          if (!lv.swept && (buy ? (lv.high && lv.p > entry) : (!lv.high && lv.p < entry))) targets.add(lv.p);
        }
        for (final p in (buy ? pivH : pivL)) {
          final lvl = buy ? d[p].h : d[p].l;
          var swept = false;
          for (var j = p + 1; j < n; j++) {
            if (buy ? d[j].h > lvl : d[j].l < lvl) {
              swept = true;
              break;
            }
          }
          if (!swept && (buy ? lvl > entry : lvl < entry)) targets.add(lvl);
        }
        targets.sort((a, b) => buy ? a.compareTo(b) : b.compareTo(a));
        final far = targets.where((t) => (t - entry).abs() >= risk).toList();
        final tp1 = far.isNotEmpty ? far.first : (buy ? entry + 2 * risk : entry - 2 * risk);
        final gap2 = math.max(0.5 * atr, 0.5 * risk); // TP2 minimal 0,5R / 0,5 ATR di luar TP1 agar tidak berimpit
        final nxt = far.where((t) => buy ? t > tp1 + gap2 : t < tp1 - gap2).toList();
        final tp2 = nxt.isNotEmpty ? nxt.first : (buy ? tp1 + risk : tp1 - risk);
        final parts = <String>[];
        if (wide) parts.add('zona lebar (${((z.hi - z.lo) / atr).toStringAsFixed(1)} ATR): entry diperhalus ke 50% zona');
        if (nConf > 0) parts.add('konfluensi: bertumpuk dengan $nConf zona searah lain (lebih kuat)');
        final rr0 = (tp1 - entry).abs() / risk;
        if (rr0 < 1.5) parts.add('RR kecil (1:${rr0.toStringAsFixed(1)}): lebih baik tunggu entry yang lebih baik');
        if (buy && pd > 55) parts.add('harga masih premium (${pd.toStringAsFixed(0)}%), idealnya buy di discount');
        if (!buy && pd < 45) parts.add('harga masih discount (${pd.toStringAsFixed(0)}%), idealnya sell di premium');
        if (sweepBull != null && sweepBull == buy) parts.add('ada sweep likuiditas yang searah (konfirmasi)');
        final dist = buy ? price - z.hi : z.lo - price;
        if (!inZone && dist > 6 * atr) parts.add('zona masih jauh dari harga (${(dist / atr).toStringAsFixed(1)} ATR)');
        var e2 = entry, s2 = sl, t1 = tp1, t2 = tp2;
        if (idx) {
          // bulatkan ke fraksi harga IDX (entry ke atas = konservatif, SL ke bawah, TP ke bawah)
          e2 = inZone ? idxRound(entry) : idxRound(entry, dir: -1);
          s2 = idxRound(sl, dir: -1);
          t1 = idxRound(tp1, dir: -1);
          t2 = idxRound(tp2, dir: -1);
        }
        final rk2 = (e2 - s2).abs();
        if (rk2 <= 0 || (e2 - t1).abs() <= 0) {
          note = 'Zona terlalu sempit untuk dihitung.';
        } else {
          setup = SmcSetup(buy, z.kind, z.lo, z.hi, e2, s2, t1, t2, (t1 - e2).abs() / rk2, inZone,
              parts.join('; '),
              touches: z.touches,
              zone: z);
        }
      }
    }
  }

  final eqAll = [...buildEqLevels(d, pivH, true, k), ...buildEqLevels(d, pivL, false, k)]..sort((a, b) => a.lastIdx.compareTo(b.lastIdx));
  return Smc(trend, price, atr, breaks.length > 6 ? breaks.sublist(breaks.length - 6) : breaks, obsKeep, fvKeep,
      liq, sweep, sweepBull, eq, rHi, rLo, pd, setup, note,
      trendMajor: trendMajor, lvls: lvls, hist: hist,
      eqLevels: eqAll, liqEvents: buildLiqEvents(d, k, pivH, pivL, eqAll, lvls), allBreaks: breaks);
}

/// Menghitung status siklus hidup zona dari candle SESUDAH candle konfirmasi (z.brk), sekaligus touches/sentuhan pertama.
/// - Sentuhan (episode beruntun = 1) memakai batas aktif z.lo/z.hi (perilaku lama); kedalaman memakai batas ASLI (origLo/origHi).
/// - Kedalaman = seberapa dalam harga (wick) masuk dari sisi masuk: bull dari atas (hi), bear dari bawah (lo); 0..1.
/// - INVALIDATED: close melewati sisi jauh (bull: < lo, bear: > hi). Berlaku untuk OB, FVG, IFVG.
/// - FILLED: khusus FVG, seluruh gap ditembus wick (depth 1) TANPA close melewati sisi jauh. Tidak berlaku untuk OB/IFVG.
/// - EXPIRED: OB yang umurnya melewati SmcParams.obMaxAge dan belum berstatus akhir.
/// - Selain itu: FRESH (belum tersentuh), TOUCHED (depth < partialDepth), PARTIAL (depth >= partialDepth).
void applyZoneStatus(List<Candle> d, SmcZone z) {
  final n = d.length;
  final lo0 = z.origLo ?? z.lo, hi0 = z.origHi ?? z.hi;
  final w = hi0 - lo0;
  var touches = 0, inside = false, closeIn = false;
  var depth = 0.0;
  int? ft;
  double? fp;
  var st = ZStatus.fresh, term = false;
  for (var j = z.brk + 1; j < n; j++) {
    final c = d[j];
    final ov = c.l <= z.hi && c.h >= z.lo;
    if (ov && !inside) touches++;
    inside = ov;
    if (c.l <= hi0 && c.h >= lo0) {
      if (ft == null) {
        ft = j;
        fp = z.bull ? math.max(c.l, lo0) : math.min(c.h, hi0);
      }
      if (w > 0) depth = math.max(depth, ((z.bull ? hi0 - c.l : c.h - lo0) / w).clamp(0.0, 1.0).toDouble());
      if (c.c >= lo0 && c.c <= hi0) closeIn = true;
    }
    if (z.bull ? c.c < lo0 : c.c > hi0) {
      st = ZStatus.invalidated;
      term = true;
      break;
    }
    if (z.kind == 'FVG' && depth >= 1) {
      st = ZStatus.filled;
      term = true;
      break;
    }
  }
  if (!term) {
    st = touches == 0 ? ZStatus.fresh : (depth >= SmcParams.partialDepth ? ZStatus.partial : ZStatus.touched);
    if (z.kind == 'OB' && n - 1 - z.brk > SmcParams.obMaxAge) st = ZStatus.expired;
  }
  z.touches = touches;
  z.status = st;
  z.firstTouchIdx = ft;
  z.firstTouchPrice = fp;
  z.wickOnly = !closeIn;
  z.depth = depth;
}

/// Menilai kriteria displacement pada candle break [b] (metadata eksperimen). ATR(14) dihitung dari candle SEBELUM break.
void _evalDisp(List<Candle> d, SmcBreak b) {
  final i = b.to, n = d.length;
  final m = d[i];
  final rg = m.h - m.l, body = (m.c - m.o).abs();
  b.atrPrev = _atrAt(d, i - 1);
  b.bodyAtr = b.atrPrev > 0 ? body / b.atrPrev : 0;
  b.bodyRatio = rg > 0 ? body / rg : 0;
  b.dirOk = b.bull ? m.c > m.o : m.c < m.o;
  b.dispBodyAtr = b.atrPrev > 0 && b.bodyAtr >= SmcParams.mssBodyAtr;
  b.dispRatio = rg > 0 && b.bodyRatio >= SmcParams.mssBodyRatio;
  if (i + 1 < n && i >= 1) {
    final i0 = math.max(0, i - 100);
    var rs = 0.0;
    for (var j = i0; j < i; j++) {
      rs += d[j].h - d[j].l;
    }
    final minGap = SmcParams.mssFvgGap * rs / (i - i0);
    b.dispFvg = b.bull ? d[i + 1].l - d[i - 1].h > minGap : d[i - 1].l - d[i + 1].h > minGap;
  } else {
    b.fvgPending = true;
  }
  b.confirmedAt = (b.dirOk && b.dispBodyAtr && b.dispRatio) ? i : (b.dispFvg ? i + 1 : null);
  String yn(bool v) => v ? '✓' : '✗';
  b.dispWhy = 'body/ATR ${b.bodyAtr.toStringAsFixed(2)} ${yn(b.dispBodyAtr)}, body/range ${b.bodyRatio.toStringAsFixed(2)} ${yn(b.dispRatio)}, '
      'searah ${yn(b.dirOk)}, FVG ${b.fvgPending ? 'menunggu candle berikut' : yn(b.dispFvg)}';
}

/// ATR(14) titik-waktu pada indeks [e] (14 candle yang berakhir di [e], hanya data sampai [e]); untuk Uji maju.
double atrAtIndex(List<Candle> d, int e) => _atrAt(d, e);

/// ATR(14) titik-waktu (14 candle yang berakhir di [e]).
double _atrAt(List<Candle> d, int e) {
  var t = 0.0, c = 0;
  for (var i = math.max(1, e - 13); i <= e; i++) {
    t += math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));
    c++;
  }
  return c == 0 ? 0 : t / c;
}

/// Evaluasi kualitas displacement FVG (HANYA metadata eksperimen; tidak menyaring zona maupun memengaruhi keputusan):
/// body candle tengah searah gap, body/range >= SmcParams.fvgBodyRatio, body >= SmcParams.fvgBodyAtr x ATR(14).
void _fvgQuality(List<Candle> d, int i, bool bull, SmcZone z) {
  final m = d[i - 1];
  final rg = m.h - m.l, body = (m.c - m.o).abs();
  final atr = _atrAt(d, i - 1);
  z.qRatio = rg > 0 ? body / rg : 0;
  z.qBodyAtr = atr > 0 ? body / atr : 0;
  final dirOk = bull ? m.c > m.o : m.c < m.o;
  z.quality = dirOk && z.qRatio >= SmcParams.fvgBodyRatio && z.qBodyAtr >= SmcParams.fvgBodyAtr;
}

/// Arah struktur utama: BOS/CHoCH berdasarkan swing besar (k candle kiri-kanan), tanpa Order Block.
/// 'agree' (jelas dan searah) | 'conflict' (jelas dan berlawanan) | 'unclear' (salah satu/keduanya 0).
String trendState(int internal, int major) =>
    (internal == 0 || major == 0) ? 'unclear' : (internal == major ? 'agree' : 'conflict');

/// Hasil pembacaan struktur (pivot fraktal k) pada rentang [s0, n).
class StructRes {
  final int trend; // 1 / -1 / 0
  final List<SmcBreak> breaks;
  StructRes(this.trend, this.breaks);
}

/// Pembaca struktur ringkas (tanpa OB/zona): pivot fraktal k, break = close menembus pivot terakhir yang belum ditembus.
/// Dipakai untuk struktur utama (k=10). Algoritma sama dengan loop di analyzeSmc (diuji setara pada k=2 dan k=3).
StructRes structureOf(List<Candle> d, int s0, int k) {
  final n = d.length;
  var trend = 0, hIdx = -1, lIdx = -1;
  var hP = 0.0, lP = 0.0;
  var hBroken = true, lBroken = true;
  final brks = <SmcBreak>[];
  for (var i = s0; i < n; i++) {
    final pi = i - k;
    if (pi >= s0 + k) {
      var hh = true, ll = true;
      for (var j = pi - k; j <= pi + k; j++) {
        if (j == pi) continue;
        if (j < pi ? d[j].h >= d[pi].h : d[j].h > d[pi].h) hh = false;
        if (j < pi ? d[j].l <= d[pi].l : d[j].l < d[pi].l) ll = false;
      }
      if (hh) {
        hIdx = pi;
        hP = d[pi].h;
        hBroken = false;
      }
      if (ll) {
        lIdx = pi;
        lP = d[pi].l;
        lBroken = false;
      }
    }
    if (!hBroken && d[i].c > hP) {
      brks.add(SmcBreak(hIdx, i, hP, true, trend == -1, prevTrend: trend, closeP: d[i].c, pivotConfirmedAt: hIdx + k));
      trend = 1;
      hBroken = true;
    } else if (!lBroken && d[i].c < lP) {
      brks.add(SmcBreak(lIdx, i, lP, false, trend == 1, prevTrend: trend, closeP: d[i].c, pivotConfirmedAt: lIdx + k));
      trend = -1;
      lBroken = true;
    }
  }
  return StructRes(trend, brks);
}

/// Struktur utama (pivot besar). Hasil identik dengan implementasi lama (diuji terhadap salinan algoritma lama).
int _majorTrend(List<Candle> d, int s0, int k) {
  if (d.length < s0 + 2 * k + 10) return 0;
  return structureOf(d, s0, k).trend;
}

/// Fitur Uji maju untuk klasifikasi CHoCH terbaru searah setup (<= 40 candle). Hanya yang BENAR-BENAR terkonfirmasi pada
/// data [n] candle yang tersedia: 'mss_d' (CHoCH dengan displacement terkonfirmasi), 'choch_p' (jalur FVG masih menunggu
/// candle berikut), 'choch_nd' (CHoCH tanpa displacement). Tidak ada backdating: dihitung dari data yang ada saat itu.
String? structFeat(Smc sm, bool buy, int n) {
  for (final b in sm.breaks.reversed) {
    if (b.kind != BreakKind.choch || b.bull != buy || b.to < n - 40) continue;
    if (b.isMss && b.confirmedAt != null && b.confirmedAt! <= n - 1) return 'mss_d';
    if (b.fvgPending && !(b.dirOk && b.dispBodyAtr && b.dispRatio)) return 'choch_p';
    return 'choch_nd';
  }
  return null;
}

/// Level high/low hari sebelumnya, pekan sebelumnya, dan sesi Asia (00-07 UTC) untuk data intraday.
List<SmcLvl> _levels(List<Candle> d) {
  final n = d.length;
  if (n < 3 || d[n - 1].t.difference(d[n - 2].t).inHours >= 20) return const [];
  int dayOf(Candle c) => c.t.toUtc().millisecondsSinceEpoch ~/ 86400000;
  int wkOf(Candle c) => (dayOf(c) + 3) ~/ 7; // pekan mulai Senin
  final out = <SmcLvl>[];
  bool swept(int from, double p, bool high) {
    for (var i = from; i < n; i++) {
      if (high ? d[i].h > p : d[i].l < p) return true;
    }
    return false;
  }

  void group(String hTag, String lTag, int Function(Candle) key) {
    final cur = key(d[n - 1]);
    var f = n - 1;
    while (f > 0 && key(d[f - 1]) == cur) {
      f--;
    }
    if (f == 0) return;
    final pk = key(d[f - 1]);
    var hi = -double.infinity, lo = double.infinity;
    for (var i = f - 1; i >= 0 && key(d[i]) == pk; i--) {
      hi = math.max(hi, d[i].h);
      lo = math.min(lo, d[i].l);
    }
    out.add(SmcLvl(hTag, hi, true, f, swept(f, hi, true)));
    out.add(SmcLvl(lTag, lo, false, f, swept(f, lo, false)));
  }

  group('PDH', 'PDL', dayOf);
  group('PWH', 'PWL', wkOf);
  // Asia hari ini (hanya bila sesi Asia sudah selesai)
  final cur = dayOf(d[n - 1]);
  if (d[n - 1].t.toUtc().hour >= 7) {
    var hi = -double.infinity, lo = double.infinity, cnt = 0, after = n;
    for (var i = 0; i < n; i++) {
      if (dayOf(d[i]) != cur) continue;
      if (d[i].t.toUtc().hour < 7) {
        hi = math.max(hi, d[i].h);
        lo = math.min(lo, d[i].l);
        cnt++;
      } else if (after == n) {
        after = i;
      }
    }
    if (cnt > 0 && after < n) {
      out.add(SmcLvl('AsH', hi, true, after, swept(after, hi, true)));
      out.add(SmcLvl('AsL', lo, false, after, swept(after, lo, false)));
    }
  }
  return out;
}

/// Kesimpulan satu-dua kalimat dari hasil SMC.
String smcConclusion(Smc s) {
  final u = s.setup;
  final bias = s.trend == 1 ? 'BUY' : (s.trend == -1 ? 'SELL' : null);
  if (bias == null) return 'Struktur belum jelas, sebaiknya tunggu.';
  final good = (s.trend == 1 && s.zoneName == 'Discount') || (s.trend == -1 && s.zoneName == 'Premium');
  final zone = s.zoneName == 'Equilibrium' ? 'di tengah range' : 'di zona ${s.zoneName}';
  if (u == null) return 'Bias $bias (struktur ${s.trendName}), harga $zone. Belum ada setup, tunggu pullback ke zona.';
  final where = u.inZone ? 'harga sudah di zona setup, tunggu candle konfirmasi' : 'tunggu harga pullback ke zona ${u.lo.toStringAsFixed(priceDec)}–${u.hi.toStringAsFixed(priceDec)}';
  final align = u.buy == (s.trend == 1) ? (good ? 'searah struktur & zona ideal' : 'searah struktur') : 'melawan struktur (hati-hati)';
  return 'Bias $bias, $align, harga $zone. $where. RR 1:${u.rr.toStringAsFixed(1)}.';
}
