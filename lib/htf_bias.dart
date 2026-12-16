import 'dart:math' as math;
import 'data.dart';
import 'htf_trend.dart';

/// Tahap 4 (murni, HANYA informasi visual): tahapan breakout/retest/false-break per garis dan bias per TF.
/// Tidak memakai/mengubah SMC, skor, BUY/SELL, entry/SL/TP, notifikasi. Hanya candle HTF yang SUDAH CLOSE (masukan = candle close).
/// Tidak ada look-ahead: hasil untuk candle ke-T hanya bergantung pada candle <= T.
enum TlStage { wick, close, displacement, retestOn, retestHeld, retestFailed, falseBreak }

String tlStageName(TlStage s) {
  switch (s) {
    case TlStage.wick:
      return 'WICK PENETRATION';
    case TlStage.close:
      return 'CLOSE BREAKOUT';
    case TlStage.displacement:
      return 'DISPLACEMENT';
    case TlStage.retestOn:
      return 'RETEST BERLANGSUNG';
    case TlStage.retestHeld:
      return 'RETEST BERTAHAN';
    case TlStage.retestFailed:
      return 'RETEST GAGAL';
    case TlStage.falseBreak:
      return 'POTENTIAL FALSE BREAK';
  }
}

class TlStageAt {
  final TlStage stage;
  final int idx; // indeks candle HTF
  final DateTime t; // waktu BUKA candle HTF tersebut
  const TlStageAt(this.stage, this.idx, this.t);
}

class TlEvent {
  final TrendLine line;
  final List<TlStageAt> stages; // kronologis
  final bool brokenNow; // close breakout masih berlaku (belum pulih)
  const TlEvent(this.line, this.stages, this.brokenNow);
  TlStageAt? get last => stages.isEmpty ? null : stages.last;
  bool has(TlStage s) => stages.any((e) => e.stage == s);
  bool get falseBreak => has(TlStage.falseBreak);
  /// Breakout terkonfirmasi (close) yang belum dibantah oleh retest gagal/pemulihan.
  bool get confirmedBreak => brokenNow && !has(TlStage.retestFailed);
  String get text => '${tfShort(line.tf)} ${line.bull ? 'BULL' : 'BEAR'}: ${stages.map((e) => tlStageName(e.stage)).join(' > ')}';
}

List<double> _atr14(List<Candle> c, int n) {
  final tr = List<double>.filled(n, 0);
  for (var j = 0; j < n; j++) {
    tr[j] = j == 0 ? c[j].h - c[j].l : math.max(c[j].h - c[j].l, math.max((c[j].h - c[j - 1].c).abs(), (c[j].l - c[j - 1].c).abs()));
  }
  final a = List<double>.filled(n, 0);
  var sum = 0.0;
  for (var j = 0; j < n; j++) {
    sum += tr[j];
    if (j >= 14) sum -= tr[j - 14];
    a[j] = sum / math.min(j + 1, 14);
  }
  return a;
}

/// Jarak minimum harga menjauh dari garis (x ATR) sebelum sentuhan balik dihitung sebagai RETEST (bukan sekadar candle breakout itu sendiri).
const double kRetestAwayAtr = 0.5;

/// Analisis tahapan untuk satu garis atas candle close [c] (indeks garis harus mengacu ke [c]). Kriteria (ATR terukur, parameter [p]):
/// - WICK PENETRATION: wick melewati garis > wickAtr x ATR, close TIDAK melewati garis (bukan breakout).
/// - CLOSE BREAKOUT: close melewati garis lebih dari bufAtr x ATR. DISPLACEMENT: badan >= dispBodyAtr x ATR dan close melewati >= dispBeyondAtr x ATR (ATR sebelum candle).
/// - POTENTIAL FALSE BREAK: close breakout lalu dalam falseBreakWin candle close kembali ke sisi semula (observasional, bukan klaim sweep).
/// - RETEST: setelah harga menjauh >= kRetestAwayAtr x ATR dari garis, wick kembali ke zona garis +/- tolAtr x ATR (<= retestWin candle sejak breakout).
///   BERLANGSUNG = belum terselesaikan; BERTAHAN = close kembali di sisi breakout; GAGAL = close kembali melewati garis ke sisi semula (> bufAtr x ATR).
TlEvent? analyzeLineEvents(TrendLine l, List<Candle> c, {TlParams p = const TlParams(), int wickRecent = 5, int falseRecent = 15}) {
  final n = c.length;
  if (n < 20 || l.i2 + 1 >= n) return null;
  final atr = _atr14(c, n);
  final bull = l.bull;
  var broken = false, disp = false;
  var j0 = -1, lastWick = -1, fbAt = -1, fbRec = -1;
  var rs = 0, rIdx = -1; // 0 belum, 1 berlangsung, 2 bertahan, 3 gagal
  var away = 0.0;
  for (var j = l.i2 + 1; j < n; j++) {
    final L = l.priceAt(c[j].t);
    final at = atr[j], buf = p.bufAtr * at, tol = p.tolAtr * at;
    if (!broken) {
      final through = bull ? c[j].c < L - buf : c[j].c > L + buf;
      if (through) {
        broken = true;
        j0 = j;
        rs = 0;
        rIdx = -1;
        final body = (c[j].c - c[j].o).abs();
        final beyond = bull ? L - c[j].c : c[j].c - L;
        final ref = atr[j > 0 ? j - 1 : 0];
        disp = body >= p.dispBodyAtr * ref && beyond >= p.dispBeyondAtr * ref;
        away = bull ? L - c[j].l : c[j].h - L;
      } else {
        final pen = bull ? L - c[j].l : c[j].h - L;
        if (pen > p.wickAtr * at) lastWick = j;
      }
    } else {
      final back = bull ? c[j].c >= L : c[j].c <= L;
      if (back && j - j0 <= p.falseBreakWin) {
        fbAt = j0;
        fbRec = j;
        broken = false;
        disp = false;
        rs = 0;
        rIdx = -1;
        j0 = -1;
        away = 0;
      } else {
        final beyondNow = bull ? L - c[j].c : c[j].c - L;
        if (rs == 0 && j - j0 <= p.retestWin && away >= kRetestAwayAtr * at) {
          final touch = bull ? c[j].h >= L - tol : c[j].l <= L + tol;
          if (touch) {
            rs = 1;
            rIdx = j;
          }
        }
        if (rs == 1) {
          if (beyondNow > 0) {
            rs = 2;
            rIdx = j;
          } else if (beyondNow < -buf) {
            rs = 3;
            rIdx = j;
          }
        }
        away = math.max(away, bull ? L - c[j].l : c[j].h - L);
      }
    }
  }
  final st = <TlStageAt>[];
  if (broken) {
    st.add(TlStageAt(TlStage.close, j0, c[j0].t));
    if (disp) st.add(TlStageAt(TlStage.displacement, j0, c[j0].t));
    if (rs > 0) st.add(TlStageAt(rs == 1 ? TlStage.retestOn : (rs == 2 ? TlStage.retestHeld : TlStage.retestFailed), rIdx, c[rIdx].t));
  } else if (fbAt >= 0 && (n - 1) - fbRec <= falseRecent) {
    st.add(TlStageAt(TlStage.falseBreak, fbAt, c[fbAt].t));
  } else if (lastWick >= 0 && lastWick >= n - 1 - wickRecent) {
    st.add(TlStageAt(TlStage.wick, lastWick, c[lastWick].t));
  }
  if (st.isEmpty) return null;
  return TlEvent(l, st, broken);
}

enum BiasState { bullish, bearish, neutral, unknown, held }

class TfBias {
  final String tf;
  final BiasState state;
  final int score; // struktur x2 + suara garis (info, bukan sinyal)
  final String why;
  const TfBias(this.tf, this.state, this.score, this.why);
  String get stateName {
    switch (state) {
      case BiasState.bullish:
        return 'BULLISH';
      case BiasState.bearish:
        return 'BEARISH';
      case BiasState.neutral:
        return 'NEUTRAL';
      case BiasState.unknown:
        return 'UNKNOWN';
      case BiasState.held:
        return 'DATA TERTAHAN';
    }
  }

  String get text => '${tfShort(tf)} $stateName';
}

int _vote(TrendLine l, TlEvent? ev) {
  if (l.status == TlStatus.weak || l.status == TlStatus.invalid) return 0;
  final sgn = l.bull ? 1 : -1; // garis bullish mendukung bullish
  if (ev != null) {
    if (ev.has(TlStage.retestFailed)) return 0; // breakout dibantah: tanpa suara
    if (ev.falseBreak) return sgn; // garis masih berlaku
    if (ev.confirmedBreak) return -sgn * (ev.has(TlStage.displacement) ? 3 : 2);
  }
  if (l.status == TlStatus.broken) return -sgn * 2; // cadangan bila analisis tahapan tidak tersedia
  return sgn;
}

/// Bias per TF dari: struktur (HH/HL atau LH/LL dari htfTrendFor: +1/-1/0; null = tidak tersedia) x2 + suara garis.
/// Kemiringan garis TIDAK dipakai. BULLISH >= +2, BEARISH <= -2, selain itu NEUTRAL. Data kurang -> UNKNOWN; fetch gagal tetapi ada data lama -> DATA TERTAHAN.
TfBias computeTfBias({
  required String tf,
  required int? structure,
  required int candleCount,
  required bool stale,
  required List<({TrendLine line, TlEvent? ev})> lines,
}) {
  if (candleCount < 80 || (structure == null && lines.isEmpty)) {
    return TfBias(tf, stale && candleCount > 0 ? BiasState.held : BiasState.unknown, 0, 'data belum cukup');
  }
  var score = 2 * (structure ?? 0);
  for (final e in lines) {
    score += _vote(e.line, e.ev);
  }
  final st = score >= 2 ? BiasState.bullish : (score <= -2 ? BiasState.bearish : BiasState.neutral);
  return TfBias(tf, stale ? BiasState.held : st, score, 'skor $score');
}
