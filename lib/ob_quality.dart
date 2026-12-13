import 'ob_strength.dart' show obBreakOf;
import 'smc.dart';

/// OB QUALITY RATING (OB+A / OB+B / OB+C): penilaian DESKRIPTIF struktur sebuah Order Block (0-7 poin).
/// Lapisan tambahan yang HANYA MEMBACA hasil engine SMC (zona, break, FVG, kejadian sweep). Tidak mengubah deteksi apa pun.
///
/// BUKAN sinyal BUY/SELL dan BUKAN probabilitas menang. OB Quality Rating (0-7, huruf A/B/C) dan OB Strength (0-100, ob_strength.dart)
/// adalah DUA METRIK BERBEDA dengan faktor, bobot, dan tujuan sendiri; keduanya tidak setara dan tidak boleh saling menggantikan.
///
/// Aturan data: faktor yang tidak dapat dipastikan = TIDAK DIKETAHUI dan TIDAK diberi poin (tidak pernah otomatis terpenuhi).

enum QState { yes, no, unknown }

/// Penyebab status TIDAK DIKETAHUI (metadata diagnostik; tidak memengaruhi skor/rating).
/// noData = data tidak tersedia; outsideLookback = di luar jendela/lookback engine; pending = belum terkonfirmasi (candle berikutnya belum ada);
/// noBreak = break pembentuk OB tidak ditemukan; relation = hubungan antarobjek tidak dapat dipastikan.
enum UnkCause { none, noData, outsideLookback, pending, noBreak, relation }

/// Parameter awal (UNTUK PENGUJIAN, bukan aturan final). Dasar pemilihan:
/// - sweepWindow = 10: sama dengan SmcParams.sweepConfirmN (jendela 10 candle yang sudah dipakai engine untuk hubungan sweep -> CHoCH/MSS);
///   dipakai simetris: sweep yang terjadi paling jauh 10 candle sebelum candle OB.
/// - fvgBefore/After = 1/2: FVG didefinisikan engine dengan candle tengah = indeks FVG (SmcZone.from); displacement break memakai FVG
///   dengan candle tengah = candle break (dispFvg). Jendela [break-1, break+2] menampung FVG yang terbentuk tepat di sekitar break.
/// Dampak perubahan jendela diukur oleh obQualitySensitivity().
class ObQParams {
  static int sweepWindow = 10;
  static int fvgBefore = 1, fvgAfter = 2;
  static const int wDisp = 2, wStruct = 2, wFvg = 1, wSweep = 1, wFresh = 1;
  static const int maxScore = wDisp + wStruct + wFvg + wSweep + wFresh; // 7
  static const int fvgScan = 400; // smc.dart memindai FVG hanya pada 400 candle terakhir

  static String get sig => '$sweepWindow|$fvgBefore|$fvgAfter';
}

class ObQFactor {
  final String name;
  final int max;
  final QState state;
  final String note; // alasan (wajib terisi, terutama untuk TIDAK DIKETAHUI)
  final UnkCause cause; // hanya bermakna bila state == unknown
  const ObQFactor(this.name, this.max, this.state, this.note, [this.cause = UnkCause.none]);
  int get points => state == QState.yes ? max : 0;
  String get stateText => state == QState.yes ? 'terpenuhi' : (state == QState.no ? 'tidak terpenuhi' : 'tidak diketahui');
}

class ObQuality {
  final bool bull;
  final List<ObQFactor> factors;
  final String freshness; // 'fresh' | 'tested' | 'mitigated'
  final ZStatus status;
  const ObQuality(this.bull, this.factors, this.freshness, this.status);
  /// Skor PASTI (poin dari faktor terpenuhi). Faktor tidak diketahui tidak diberi poin.
  int get score => factors.fold(0, (a, f) => a + f.points);
  int get unknownCount => factors.where((f) => f.state == QState.unknown).length;
  /// Skor tertinggi yang mungkin bila semua faktor tidak diketahui ternyata terpenuhi.
  int get maxScore => score + factors.where((f) => f.state == QState.unknown).fold(0, (a, f) => a + f.max);
  static String ratingOf(int sc) => sc >= 6 ? 'A' : (sc >= 4 ? 'B' : 'C');
  /// Rating dari skor pasti (batas bawah).
  String get rating => ratingOf(score);
  /// Rating tertinggi yang mungkin (batas atas).
  String get ratingMax => ratingOf(maxScore);
  /// Rating pasti hanya bila seluruh kisaran skor [score, maxScore] berada dalam satu kategori.
  bool get certain => rating == ratingMax;
  /// Rentang rating: 'A' bila pasti, selain itu 'B–A' (rendah–tinggi).
  String get ratingRangeText => certain ? rating : '$rating–$ratingMax';
  /// Label ringkas pada grafik: OB+A / OB-C; rating belum pasti diberi tanda tanya: OB+B?
  String get label => 'OB${bull ? '+' : '-'}$rating${certain ? '' : '?'}';
  /// Huruf untuk pelukis grafik (dengan '?' bila sementara).
  String get letter => '$rating${certain ? '' : '?'}';
  String get scoreText => '$score/${ObQParams.maxScore}';
  /// Teks skor untuk panel: '7/7' bila semua faktor diketahui; selain itu kisaran, mis. '5–6/7 (B–A)' atau '6–7/7 (A)'.
  String get scoreRangeText => unknownCount == 0 ? scoreText : '$score–$maxScore/${ObQParams.maxScore} ($ratingRangeText)';
}

ObQFactor _f(String n, int max, QState s, String note, [UnkCause c = UnkCause.none]) => ObQFactor(n, max, s, note, c);

/// Evaluasi satu OB. [n] = jumlah candle yang dianalisis SMC (candle close); indeks zona/break/kejadian merujuk ke daftar itu.
ObQuality evaluateObQuality(Smc sm, SmcZone z, int n, {int? sweepWindow, int? fvgBefore, int? fvgAfter}) {
  final sw = sweepWindow ?? ObQParams.sweepWindow, fb = fvgBefore ?? ObQParams.fvgBefore, fa = fvgAfter ?? ObQParams.fvgAfter;
  final b = obBreakOf(sm, z);
  final fs = <ObQFactor>[];

  // 1) Displacement (2): kekuatan break yang membentuk OB (metadata displacement engine).
  if (b == null) {
    fs.add(_f('Displacement', ObQParams.wDisp, QState.unknown, 'break pembentuk OB tidak ditemukan di riwayat break', UnkCause.noBreak));
  } else if (b.displacement) {
    final body = b.dirOk && b.dispBodyAtr && b.dispRatio;
    fs.add(_f('Displacement', ObQParams.wDisp, QState.yes, body ? 'body break besar dan searah' : 'break candle meninggalkan FVG searah'));
  } else if (b.fvgPending) {
    fs.add(_f('Displacement', ObQParams.wDisp, QState.unknown, 'menunggu candle sesudah break (kriteria FVG belum dapat dinilai)', UnkCause.pending));
  } else {
    fs.add(_f('Displacement', ObQParams.wDisp, QState.no, 'body/ATR atau rasio body tidak memenuhi dan tidak ada FVG searah'));
  }

  // 2) BOS/MSS valid (2): jenis break pembentuk OB.
  if (b == null) {
    fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.unknown, 'break pembentuk OB tidak ditemukan', UnkCause.noBreak));
  } else if (b.kind == BreakKind.bos) {
    fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.yes, 'dibentuk oleh BOS'));
  } else if (b.kind == BreakKind.choch) {
    if (b.displacement) {
      fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.yes, 'dibentuk oleh MSS (CHoCH dengan displacement)'));
    } else if (b.fvgPending) {
      fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.unknown, 'CHoCH: belum dapat dipastikan MSS, menunggu candle sesudah break', UnkCause.pending));
    } else {
      fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.no, 'CHoCH tanpa displacement (bukan MSS)'));
    }
  } else {
    fs.add(_f('BOS/MSS', ObQParams.wStruct, QState.no, 'break pertama tanpa tren sebelumnya (INIT), belum BOS/MSS terkonfirmasi'));
  }

  // 3) FVG terkait (1): objek FVG searah di sekitar candle break. FVG milik displacement TIDAK dihitung dua kali.
  //    Objek yang DITEMUKAN selalu terverifikasi; cakupan data hanya menentukan apakah KETIADAAN boleh disimpulkan "tidak ada".
  if (b == null) {
    fs.add(_f('FVG', ObQParams.wFvg, QState.unknown, 'break pembentuk OB tidak ditemukan, hubungan FVG tidak dapat diverifikasi', UnkCause.noBreak));
  } else {
    final viaFvgOnly = b.dispFvg && !(b.dirOk && b.dispBodyAtr && b.dispRatio);
    final seen = <SmcZone>{};
    final cands = <SmcZone>[];
    var sharedExists = false;
    for (final g in [...sm.fvgs, ...sm.hist]) {
      if (g.kind != 'FVG' || g.bull != z.bull || !seen.add(g)) continue;
      if (g.from < b.to - fb || g.from > b.to + fa) continue;
      if (viaFvgOnly && g.from == b.to) {
        sharedExists = true; // FVG ini sudah menjadi dasar poin Displacement
        continue;
      }
      cands.add(g);
    }
    if (cands.isNotEmpty) {
      final g = cands.first;
      fs.add(_f('FVG', ObQParams.wFvg, QState.yes, 'FVG ${z.bull ? 'bullish' : 'bearish'} terkait di sekitar break (candle tengah #${g.from})'));
    } else if (b.to - fb < n - ObQParams.fvgScan) {
      fs.add(_f('FVG', ObQParams.wFvg, QState.unknown, 'di luar jendela pemindaian FVG engine (${ObQParams.fvgScan} candle terakhir)', UnkCause.outsideLookback));
    } else if (b.to + fa > n - 1) {
      fs.add(_f('FVG', ObQParams.wFvg, QState.unknown, 'candle sesudah break belum lengkap untuk menilai FVG', UnkCause.pending));
    } else if (sharedExists) {
      fs.add(_f('FVG', ObQParams.wFvg, QState.no, 'satu-satunya FVG adalah FVG displacement yang sudah dihitung di Displacement (tidak dihitung dua kali)'));
    } else {
      fs.add(_f('FVG', ObQParams.wFvg, QState.no, 'tidak ada FVG searah di sekitar break'));
    }
  }

  // 4) Liquidity sweep (1): sweep SEARAH reversal OB, terjadi sebelum/saat pembentukan dan sudah terkonfirmasi sebelum break.
  //    Bullish OB <- sweep low (reversalBull true); bearish OB <- sweep high. Hanya kejadian engine (liqEvents) yang dipakai.
  {
    final lo = z.from - sw, hi = z.brk;
    final match = [
      for (final e in sm.liqEvents)
        if (e.isSweep && e.reversalBull == z.bull && e.eventIdx >= lo && e.eventIdx <= hi) e
    ];
    final ok = match.where((e) => e.confirmedAt <= z.brk).toList();
    if (ok.isNotEmpty) {
      final e = ok.first;
      fs.add(_f('Liquidity sweep', ObQParams.wSweep, QState.yes, 'sweep ${e.high ? 'high' : 'low'} (${e.tag}) pada candle #${e.eventIdx}, terkonfirmasi sebelum break'));
    } else if (match.isNotEmpty) {
      fs.add(_f('Liquidity sweep', ObQParams.wSweep, QState.unknown, 'sweep searah ada tetapi dikonfirmasi sesudah break OB; urutan tidak dapat dipastikan', UnkCause.relation));
    } else if (lo < 0) {
      fs.add(_f('Liquidity sweep', ObQParams.wSweep, QState.unknown, 'data awal tidak cukup untuk jendela sweep', UnkCause.noData));
    } else if (lo < n - SmcParams.sweepLookback) {
      fs.add(_f('Liquidity sweep', ObQParams.wSweep, QState.unknown, 'OB di luar lookback kejadian sweep engine (${SmcParams.sweepLookback} candle terakhir); tidak berarti tidak ada sweep', UnkCause.outsideLookback));
    } else {
      fs.add(_f('Liquidity sweep', ObQParams.wSweep, QState.no, 'tidak ada sweep searah dalam $sw candle sebelum OB hingga break'));
    }
  }

  // 5) Freshness (1): ikut definisi status engine. Tested (disentuh) BUKAN invalid; mitigated = tidak aktif lagi.
  var fr = 'fresh';
  var fst = QState.yes;
  var fnote = 'belum tersentuh';
  switch (z.status) {
    case ZStatus.fresh:
      fr = 'fresh';
      fst = QState.yes;
      fnote = 'belum tersentuh';
      break;
    case ZStatus.touched:
    case ZStatus.partial:
      fr = 'tested';
      fst = QState.no;
      fnote = 'sudah diuji harga (${z.status.name}); zona masih aktif, bukan invalid';
      break;
    case ZStatus.filled:
    case ZStatus.invalidated:
    case ZStatus.expired:
      fr = 'mitigated';
      fst = QState.no;
      fnote = 'zona tidak aktif lagi (${z.status.name})';
      break;
  }
  fs.add(_f('Freshness', ObQParams.wFresh, fst, fnote));
  return ObQuality(z.bull, fs, fr, z.status);
}

class _QCache {
  final int n;
  final String sig;
  final Map<SmcZone, ObQuality> m;
  _QCache(this.n, this.sig, this.m);
}

final Expando<_QCache> _qc = Expando<_QCache>();

final Expando<int> _nOf = Expando<int>();

/// Catat jumlah candle yang dianalisis untuk [sm] (hanya SEKALI per instans). Penting: SmcHold dapat menahan instans Smc LAMA
/// (indeksnya merujuk ke candle lama) sementara data sudah bertambah; n asli instans itulah yang dipakai evaluator, bukan n data sekarang.
void obBindN(Smc? sm, int n) {
  if (sm != null && _nOf[sm] == null) _nOf[sm] = n;
}

/// Rating semua OB pada [sm] (cache per instans Smc + jumlah candle + parameter): repaint grafik tidak menghitung ulang.
Map<SmcZone, ObQuality> obQualityMap(Smc sm, int nNow) {
  final n = _nOf[sm] ?? nNow;
  final c = _qc[sm];
  if (c != null && c.n == n && c.sig == ObQParams.sig) return c.m;
  final m = <SmcZone, ObQuality>{
    for (final z in sm.obs)
      if (z.kind == 'OB') z: evaluateObQuality(sm, z, n)
  };
  _qc[sm] = _QCache(n, ObQParams.sig, m);
  return m;
}

/// Peta zona -> huruf rating untuk pelukis grafik.
Map<SmcZone, String> obRatingLetters(Smc sm, int n) => {for (final e in obQualityMap(sm, n).entries) e.key: e.value.letter};

/// Berapa OB yang ratingnya berubah bila jendela diganti (uji sensitivitas parameter awal). Hanya informasi.
class ObQSensitivity {
  final int total, changed;
  const ObQSensitivity(this.total, this.changed);
}

ObQSensitivity obQualitySensitivity(Smc sm, int n, {required int sweepWindow, required int fvgBefore, required int fvgAfter}) {
  var tot = 0, ch = 0;
  for (final z in sm.obs) {
    if (z.kind != 'OB') continue;
    tot++;
    final a = evaluateObQuality(sm, z, n).rating;
    final b = evaluateObQuality(sm, z, n, sweepWindow: sweepWindow, fvgBefore: fvgBefore, fvgAfter: fvgAfter).rating;
    if (a != b) ch++;
  }
  return ObQSensitivity(tot, ch);
}
