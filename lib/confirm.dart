import 'dart:math' as math;
import 'data.dart';

/// Gerbang konfirmasi searah untuk notifikasi: sebuah peringatan BUY/SELL hanya dikirim bila harga belum
/// bergerak kuat MELAWAN arahnya, dan (bila [needDir]) candle close terakhir sudah searah.
/// Ini filter pengaman, bukan jaminan: arah harga berikutnya tetap tidak bisa dipastikan.
class Confirm {
  static const impulseAtr = 1.0; // badan candle berlawanan >= 1 ATR dianggap impulsif
  static const liveAtr = 0.6; // harga live sudah bergerak >= 0,6 ATR melawan arah dari close terakhir

  /// [d] = candle close (tanpa yang berjalan), [live] = harga real-time. Null = lolos; selain itu alasan penahanan.
  static String? gate(bool buy, List<Candle> d, double live, {bool needDir = true}) {
    final n = d.length;
    if (n < 25) return 'data kurang untuk konfirmasi'; // tidak bisa dinilai = belum terkonfirmasi (bukan lolos)
    final s = buy ? 1.0 : -1.0; // s * (naik) > 0 = searah
    var atr = 0.0;
    for (var i = n - 14; i < n; i++) {
      atr += math.max(d[i].h - d[i].l, math.max((d[i].h - d[i - 1].c).abs(), (d[i].l - d[i - 1].c).abs()));
    }
    atr /= 14;
    if (atr <= 0) return 'tanpa pergerakan (ATR nol)';
    final last = d[n - 1], prev = d[n - 2];
    // 1) candle impulsif melawan dalam 2 candle close terakhir
    for (final c in [last, prev]) {
      if (s * (c.o - c.c) >= impulseAtr * atr) return 'candle impulsif ${buy ? 'turun' : 'naik'} (melawan ${buy ? 'BUY' : 'SELL'})';
    }
    // 2) close terakhir di luar Bollinger (20,2) pada sisi yang melawan = momentum kuat melawan
    var m = 0.0;
    for (var i = n - 20; i < n; i++) {
      m += d[i].c;
    }
    m /= 20;
    var v = 0.0;
    for (var i = n - 20; i < n; i++) {
      v += (d[i].c - m) * (d[i].c - m);
    }
    final sd = math.sqrt(v / 20);
    if (buy ? last.c < m - 2 * sd : last.c > m + 2 * sd) return 'close di luar Bollinger ${buy ? 'bawah' : 'atas'} (momentum melawan ${buy ? 'BUY' : 'SELL'})';
    // 3) harga live sudah lari melawan arah dari close terakhir
    if (s * (last.c - live) >= liveAtr * atr) return 'harga live sudah ${buy ? 'turun' : 'naik'} ${((last.c - live).abs() / atr).toStringAsFixed(1)} ATR melawan arah';
    // 4) konfirmasi: candle close terakhir searah dan harga live tidak berbalik
    if (needDir) {
      if (s * (last.c - last.o) <= 0) return 'candle close terakhir belum searah ${buy ? 'BUY' : 'SELL'}';
      if (s * (live - last.c) < -0.2 * atr) return 'harga live berbalik dari close terakhir';
    }
    return null;
  }
}
