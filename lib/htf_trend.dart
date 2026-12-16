import 'dart:math' as math;
import 'data.dart';

/// HTF Trend Line (Tahap 2): mesin perhitungan MURNI untuk garis tren otomatis pada H4/H1/M15.
/// Alat bantu visual saja: tidak memakai/mengubah SMC, skor, BUY/SELL, entry/SL/TP, maupun notifikasi.
///
/// Prinsip:
/// - Hanya candle yang sudah close dan pivot yang sudah terkonfirmasi (fraktal k kiri/kanan, aturan sama dengan mesin SMC: pivot sah
///   setelah k candle di kanannya). Tidak ada look-ahead: hasil untuk indeks T hanya bergantung pada candle <= T.
/// - Identitas garis stabil: ditentukan oleh dua titik pivot pembentuknya (waktu+harga) yang tidak pernah berubah; yang berevolusi
///   hanya status/kualitas. Pivot baru memunculkan garis baru, bukan menggeser garis lama (tidak repaint).
/// - Garis linear terhadap WAKTU (bukan indeks), sehingga konsisten saat dipetakan ke grafik TF lain (mis. H4 pada M5).
enum TlDir { bull, bear }

enum TlStatus { active, tested, broken, invalid, weak }

/// Parameter mesin (nilai awal; dapat divalidasi/dituning tanpa mengubah struktur).
class TlParams {
  final int k; // lebar fraktal pivot
  final int minGap, maxGap; // jarak (candle) antara dua pivot pembentuk
  final int recentPivots; // hanya pivot terbaru yang dipasangkan
  final double maxSlopeAtr; // kemiringan maksimum (ATR per candle)
  final double tolAtr; // toleransi sentuhan
  final double bufAtr; // penyangga close untuk menyatakan tembus
  final double wickAtr; // kedalaman minimum wick agar dihitung penetrasi
  final double dispBodyAtr, dispBeyondAtr; // kriteria displacement pada candle penembus
  final int falseBreakWin; // close kembali ke sisi semula dalam sekian candle = potential false break
  final int retestWin; // jendela retest setelah tembus
  final int weakBelow; // kualitas di bawah ini = WEAK
  final int maxPerDir; // jumlah garis maksimum per arah
  final int showBrokenWithin; // garis BROKEN hanya dikembalikan bila tembus dalam sekian candle terakhir
  final int maxAge; // umur maksimum (candle sejak pivot ke-2) dan jangkauan pencarian pivot
  const TlParams({
    this.k = 3,
    this.minGap = 6,
    this.maxGap = 120,
    this.recentPivots = 7,
    this.maxSlopeAtr = 0.35,
    this.tolAtr = 0.25,
    this.bufAtr = 0.1,
    this.wickAtr = 0.05,
    this.dispBodyAtr = 1.0,
    this.dispBeyondAtr = 0.5,
    this.falseBreakWin = 3,
    this.retestWin = 15,
    this.weakBelow = 45,
    this.maxPerDir = 2,
    this.showBrokenWithin = 30,
    this.maxAge = 500,
  });
}

const _tfShort = {'4h': 'H4', '60m': 'H1', '15m': 'M15', '30m': 'M30', '5m': 'M5', '1d': 'D1'};
String tfShort(String tf) => _tfShort[tf] ?? tf;

/// TF garis yang ditampilkan untuk TF grafik [chartIv]: hanya TF yang lebih tinggi dari grafik (H4, H1, M15).
List<String> htfTfsFor(String chartIv) {
  switch (chartIv) {
    case '1m':
    case '5m':
      return const ['4h', '60m', '15m'];
    case '15m':
    case '30m':
      return const ['4h', '60m'];
    case '60m':
      return const ['4h'];
    default:
      return const [];
  }
}

class TrendLine {
  final String tf; // TF sumber garis: '4h' | '60m' | '15m'
  final TlDir dir;
  final int i1, i2; // indeks dua pivot pada candle TF sumber
  final DateTime t1, t2;
  final double p1, p2;
  final double slope; // harga per milidetik
  final int confirmedAt; // indeks candle saat pivot ke-2 sah (i2 + k)
  final int atIndex; // indeks candle terakhir yang dipakai saat dievaluasi
  // evolusi (tidak mengubah identitas)
  final int touches; // sentuhan valid total (2 pivot + pivot di antara + sentuhan sesudahnya)
  final int postTouches; // sentuhan sesudah pivot ke-2
  final int wickPens; // wick menembus tetapi close bertahan (BUKAN breakout)
  final bool closeBreak; // candle CLOSE menembus (saat ini)
  final bool displacement; // penembusan dengan displacement
  final bool retested; // setelah tembus, harga kembali menguji lalu ditolak
  final bool falseBreak; // pernah tembus lalu close kembali ke sisi semula dalam jendela singkat (POTENTIAL FALSE BREAK)
  final int? brokenAt; // indeks candle close penembus
  final int quality; // 0..100 (tampilan saja)
  final TlStatus status;
  const TrendLine({
    required this.tf,
    required this.dir,
    required this.i1,
    required this.i2,
    required this.t1,
    required this.t2,
    required this.p1,
    required this.p2,
    required this.slope,
    required this.confirmedAt,
    required this.atIndex,
    required this.touches,
    required this.postTouches,
    required this.wickPens,
    required this.closeBreak,
    required this.displacement,
    required this.retested,
    required this.falseBreak,
    required this.brokenAt,
    required this.quality,
    required this.status,
  });

  /// Identitas stabil: hanya dari titik pembentuk.
  String get id => '$tf|${dir.name}|${t1.millisecondsSinceEpoch}|${t2.millisecondsSinceEpoch}|$p1|$p2';
  bool get bull => dir == TlDir.bull;
  String get label => 'TL ${tfShort(tf)} ${bull ? 'BULL' : 'BEAR'}';
  String get statusName {
    switch (status) {
      case TlStatus.active:
        return 'ACTIVE';
      case TlStatus.tested:
        return 'TESTED';
      case TlStatus.broken:
        return 'BROKEN';
      case TlStatus.invalid:
        return 'INVALID';
      case TlStatus.weak:
        return 'WEAK';
    }
  }

  /// Harga garis pada waktu [t] (interpolasi/ekstrapolasi linear terhadap waktu).
  double priceAt(DateTime t) => p1 + slope * (t.millisecondsSinceEpoch - t1.millisecondsSinceEpoch);
}

List<double> _atr(List<Candle> c, int n, [int per = 14]) {
  final tr = List<double>.filled(n, 0);
  for (var j = 0; j < n; j++) {
    if (j == 0) {
      tr[j] = c[j].h - c[j].l;
    } else {
      tr[j] = math.max(c[j].h - c[j].l, math.max((c[j].h - c[j - 1].c).abs(), (c[j].l - c[j - 1].c).abs()));
    }
  }
  final a = List<double>.filled(n, 0);
  var sum = 0.0;
  for (var j = 0; j < n; j++) {
    sum += tr[j];
    if (j >= per) sum -= tr[j - per];
    a[j] = sum / math.min(j + 1, per);
  }
  return a;
}

/// Pivot fraktal (k candle kiri & kanan) pada candle [0, n): aturan identik dengan mesin SMC. Pivot sah hanya bila i + k <= n - 1.
({List<bool> isH, List<bool> isL}) _pivots(List<Candle> d, int n, int k) {
  final isH = List<bool>.filled(n, false), isL = List<bool>.filled(n, false);
  for (var i = k; i < n - k; i++) {
    var hh = true, ll = true;
    for (var j = i - k; j <= i + k; j++) {
      if (j == i) continue;
      if (j < i ? d[j].h >= d[i].h : d[j].h > d[i].h) hh = false;
      if (j < i ? d[j].l <= d[i].l : d[j].l < d[i].l) ll = false;
    }
    isH[i] = hh;
    isL[i] = ll;
  }
  return (isH: isH, isL: isL);
}

/// Membangun dan mengevaluasi garis dari dua pivot [a] < [b] (indeks) bila strukturnya layak; null bila tidak.
/// Hanya memakai candle [0, upTo] (default seluruh data). Dipakai mesin dan juga untuk pengujian status satu garis.
TrendLine? evaluateLine(List<Candle> c, String tf, int a, int b, TlDir dir, {TlParams p = const TlParams(), int? upTo}) {
  final n = math.min(upTo == null ? c.length : upTo + 1, c.length);
  if (a < 0 || b <= a || b + p.k > n - 1) return null;
  final atr = _atr(c, n);
  final pv = _pivots(c, n, p.k);
  return _tryLine(c, tf, n, atr, pv.isH, pv.isL, a, b, dir == TlDir.bull, p);
}

TrendLine? _tryLine(List<Candle> c, String tf, int n, List<double> atr, List<bool> isH, List<bool> isL, int a, int b, bool bull, TlParams p) {
  final k = p.k;
  if (bull ? !isL[a] || !isL[b] : !isH[a] || !isH[b]) return null;
  final pa = bull ? c[a].l : c[a].h, pb = bull ? c[b].l : c[b].h;
  if (bull ? pb <= pa : pb >= pa) return null; // wajib Higher Low (bull) / Lower High (bear)
  final gap = b - a;
  if (gap < p.minGap || gap > p.maxGap) return null;
  final t1 = c[a].t, t2 = c[b].t;
  final dtMs = t2.millisecondsSinceEpoch - t1.millisecondsSinceEpoch;
  if (dtMs <= 0) return null;
  final slope = (pb - pa) / dtMs;
  double lv(int j) => pa + slope * (c[j].t.millisecondsSinceEpoch - t1.millisecondsSinceEpoch);
  // kemiringan wajar (ATR per candle)
  if ((pb - pa).abs() / gap > p.maxSlopeAtr * atr[b]) return null;
  // di antara dua pivot: garis tidak boleh dipotong close dan wick tidak boleh menembus dalam
  var touches = 2;
  for (var j = a + 1; j < b; j++) {
    final l = lv(j), buf = p.bufAtr * atr[j];
    if (bull) {
      if (c[j].c < l - buf || c[j].l < l - 0.5 * atr[j]) return null;
      if (isL[j] && (c[j].l - l).abs() <= p.tolAtr * atr[j]) touches++;
    } else {
      if (c[j].c > l + buf || c[j].h > l + 0.5 * atr[j]) return null;
      if (isH[j] && (c[j].h - l).abs() <= p.tolAtr * atr[j]) touches++;
    }
  }
  // sesudah pivot ke-2 sampai candle terakhir (hanya data close <= n-1)
  var post = 0, lastTouch = b, wick = 0;
  var broken = false, disp = false, retest = false, falseB = false;
  var brokenAt = -1;
  var maxPen = 0.0; // penetrasi wick terdalam (satuan ATR)
  var minBeyond = 0.0; // close terjauh melewati garis (invalid bila melewati pivot dasar)
  var invalid = false;
  for (var j = b + 1; j < n; j++) {
    final l = lv(j), at = atr[j], tol = p.tolAtr * at, buf = p.bufAtr * at;
    final through = bull ? c[j].c < l - buf : c[j].c > l + buf;
    if (!broken) {
      if (through) {
        broken = true;
        brokenAt = j;
        retest = false;
        final body = (c[j].c - c[j].o).abs();
        final beyond = bull ? l - c[j].c : c[j].c - l;
        final ref = atr[j > 0 ? j - 1 : 0]; // ATR sebelum candle penembus
        disp = body >= p.dispBodyAtr * ref && beyond >= p.dispBeyondAtr * ref;
      } else {
        final pen = bull ? l - c[j].l : c[j].h - l;
        if (pen > p.wickAtr * at) {
          wick++;
          if (at > 0) maxPen = math.max(maxPen, pen / at);
        }
        final near = bull ? c[j].l <= l + tol : c[j].h >= l - tol;
        if (near && j - lastTouch >= 3) {
          post++;
          lastTouch = j;
        }
      }
    } else {
      final back = bull ? c[j].c >= l : c[j].c <= l;
      if (j - brokenAt <= p.falseBreakWin && back) {
        falseB = true; // kembali ke sisi semula: POTENTIAL FALSE BREAK, garis belum dianggap patah
        broken = false;
        disp = false;
        retest = false;
        brokenAt = -1;
      } else {
        if (!retest && j - brokenAt <= p.retestWin) {
          final backTouch = bull ? c[j].h >= l - tol : c[j].l <= l + tol;
          final rejected = bull ? c[j].c < l : c[j].c > l;
          if (backTouch && rejected) retest = true;
        }
        final beyondBase = bull ? pa - c[j].c : c[j].c - pa;
        if (beyondBase > minBeyond) minBeyond = beyondBase;
      }
    }
  }
  final nowAtr = atr[n - 1];
  if (broken && minBeyond > 0.5 * nowAtr) invalid = true; // struktur dasar (pivot pertama) ikut jebol
  final age = (n - 1) - b;
  if (age > p.maxAge) invalid = true;

  // kualitas visual 0..100 (tidak dipakai untuk sinyal)
  final total = touches + post;
  final sTouch = math.min(total, 5) / 5 * 30;
  final sGap = (gap >= 10 && gap <= 60) ? 20.0 : (gap < 10 ? 10.0 : 12.0);
  var resp = 0, allPiv = 0;
  for (var i = a; i < n - k; i++) {
    if (bull ? !isL[i] : !isH[i]) continue;
    allPiv++;
    final l = lv(i), t = p.tolAtr * atr[i];
    if (bull ? c[i].l >= l - t : c[i].h <= l + t) resp++;
  }
  final sCons = allPiv == 0 ? 0.0 : 15.0 * resp / allPiv;
  final sDev = 15.0 * (1 - math.min(1.0, maxPen / 1.0));
  final sAge = age <= 100 ? 10.0 : 10.0 * math.max(0.0, 1 - (age - 100) / 300);
  final sBrk = broken ? 0.0 : 10.0;
  final q = (sTouch + sGap + sCons + sDev + sAge + sBrk).round().clamp(0, 100).toInt();

  TlStatus st;
  if (invalid) {
    st = TlStatus.invalid;
  } else if (broken) {
    st = TlStatus.broken;
  } else if (q < p.weakBelow) {
    st = TlStatus.weak;
  } else if (post > 0 || wick > 0) {
    st = TlStatus.tested;
  } else {
    st = TlStatus.active;
  }
  return TrendLine(
      tf: tf,
      dir: bull ? TlDir.bull : TlDir.bear,
      i1: a,
      i2: b,
      t1: t1,
      t2: t2,
      p1: pa,
      p2: pb,
      slope: slope,
      confirmedAt: b + k,
      atIndex: n - 1,
      touches: total,
      postTouches: post,
      wickPens: wick,
      closeBreak: broken,
      displacement: broken && disp,
      retested: broken && retest,
      falseBreak: falseB,
      brokenAt: broken ? brokenAt : null,
      quality: q,
      status: st);
}

/// Garis tren HTF untuk satu TF sumber: [c] = candle CLOSE TF tersebut (H4/H1/M15 dari data TF sumber, bukan skala candle TF lain).
/// [upTo] membatasi evaluasi pada candle [0, upTo] (untuk pengujian look-ahead); default seluruh data.
List<TrendLine> buildTrendLines(List<Candle> c, String tf, {TlParams p = const TlParams(), int? upTo}) {
  final n = math.min(upTo == null ? c.length : upTo + 1, c.length);
  final k = p.k;
  if (n < 40 + 2 * k) return const [];
  final atr = _atr(c, n);
  final pv = _pivots(c, n, k);
  final out = <TrendLine>[];
  for (final bull in [true, false]) {
    final piv = [
      for (var i = math.max(k, n - p.maxAge); i < n - k; i++)
        if (bull ? pv.isL[i] : pv.isH[i]) i
    ];
    final recent = piv.length > p.recentPivots ? piv.sublist(piv.length - p.recentPivots) : piv;
    final cands = <TrendLine>[];
    for (var x = 0; x < recent.length; x++) {
      for (var y = x + 1; y < recent.length; y++) {
        final l = _tryLine(c, tf, n, atr, pv.isH, pv.isL, recent[x], recent[y], bull, p);
        if (l == null || l.status == TlStatus.invalid) continue;
        if (l.status == TlStatus.broken && (n - 1) - (l.brokenAt ?? 0) > p.showBrokenWithin) continue;
        cands.add(l);
      }
    }
    cands.sort((u, v) => v.quality != u.quality ? v.quality.compareTo(u.quality) : v.i2.compareTo(u.i2));
    final chosen = <TrendLine>[];
    for (final l in cands) {
      if (chosen.length >= p.maxPerDir) break;
      if (chosen.any((o) => o.i1 == l.i1 || o.i2 == l.i2)) continue; // hindari garis hampir kembar (berbagi pivot)
      chosen.add(l);
    }
    out.addAll(chosen);
  }
  return out;
}
