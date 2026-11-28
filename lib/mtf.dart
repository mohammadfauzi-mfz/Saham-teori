import 'data.dart';
import 'deriv.dart';
import 'smc.dart';

/// Timeframe besar (penentu arah) dan kecil (konfirmasi entry) untuk tiap timeframe.
const _htfOf = <String, List<String>>{
  '1m': ['15m', '60m'],
  '5m': ['60m', '4h'],
  '15m': ['60m', '4h'],
  '30m': ['4h', '1d'],
  '60m': ['4h', '1d'],
  '4h': ['1d', '1wk'],
  '1d': ['1wk'],
  '1wk': <String>[],
};
const _ltfOf = <String, String>{'5m': '1m', '15m': '5m', '30m': '5m', '60m': '15m', '4h': '60m', '1d': '60m'};

class HtfTrend {
  final String iv;
  final int trend;
  HtfTrend(this.iv, this.trend);
  String get name => '${tfLabel(iv)} ${trend == 1 ? 'Bullish' : (trend == -1 ? 'Bearish' : 'netral')}';
}

class MarketCtx {
  final List<String> notes;
  final int penalty;
  final bool closed;
  MarketCtx(this.notes, this.penalty, this.closed);
}

/// Peringatan sesi pasar, akhir pekan, perkiraan NFP, dan volatilitas.
MarketCtx marketContext(String code, List<Candle> d, String iv) {
  final notes = <String>[];
  var pen = 0;
  var closed = false;
  final now = DateTime.now().toUtc();
  if (isForex(code) && !isDeriv(code)) {
    final wd = now.weekday, h = now.hour;
    if (wd == 6 || (wd == 5 && h >= 22) || (wd == 7 && h < 22)) {
      closed = true;
      notes.add('Pasar forex/emas sedang tutup (akhir pekan): harga di chart = penutupan Jumat, setup belum bisa dieksekusi.');
    } else if (isIntraday(iv)) {
      final asia = code.contains('JPY') || code.contains('AUD') || code.contains('NZD');
      if (h >= 21 || (h < 7 && !asia)) {
        pen += 10;
        notes.add('Di luar jam ramai London/New York (sepi, spread melebar): sinyal kurang andal.');
      }
    }
    final usd = code.contains('USD') || code.startsWith('XAU');
    if (usd && wd == 5 && now.day <= 7 && h >= 11 && h <= 15) {
      pen += 10;
      notes.add('Perkiraan rilis NFP (Jumat pertama bulan, ±13:30 UTC / 20:30 WIB): volatilitas bisa ekstrem, hindari entry mendekati rilis.');
    }
  }
  final n = d.length;
  if (n > 110) {
    double avg(int a, int b) {
      var s = 0.0;
      for (var i = a; i < b; i++) {
        s += d[i].h - d[i].l;
      }
      return s / (b - a);
    }

    final base = avg(n - 100, n), rec = avg(n - 5, n);
    if (base > 0) {
      final r = rec / base;
      if (r < 0.5) {
        notes.add('Volatilitas sedang sangat rendah (pergerakan kecil): setup bisa mandek.');
      } else if (r > 2.2) {
        pen += 10;
        notes.add('Volatilitas sedang ekstrem: SL lebih mudah tersapu, kecilkan lot.');
      }
    }
  }
  return MarketCtx(notes, pen, closed);
}

class SetupEval {
  final String status; // SIAP | TUNGGU KONFIRMASI | MENUNGGU ZONA | BENTROK HTF | PASAR TUTUP | TIDAK ADA SETUP
  final int? score;
  final List<String> parts, notes;
  final List<HtfTrend> htf;
  final String? ltfIv;
  final bool? ltfOk;
  SetupEval(this.status, this.score, this.parts, this.notes, this.htf, this.ltfIv, this.ltfOk);
  String get label => score == null ? '' : (score! >= 70 ? 'Kuat' : (score! >= 45 ? 'Sedang' : 'Lemah'));
}

/// Menilai setup SMC: arah timeframe besar, konfirmasi CHoCH di timeframe kecil, skor kualitas, konteks pasar.
Future<SetupEval> evaluateSetup(String code, String iv, List<Candle> d, Smc sm) async {
  final u = sm.setup;
  final mc = marketContext(code, d, iv);
  final htf = <HtfTrend>[];
  for (final h in _htfOf[iv] ?? const <String>[]) {
    try {
      final c = await fetchCandles(code, range: rangeFor(h), interval: h);
      htf.add(HtfTrend(h, analyzeSmc(c)?.trend ?? 0));
    } catch (_) {}
  }
  if (u == null) {
    return SetupEval(mc.closed ? 'PASAR TUTUP' : 'TIDAK ADA SETUP', null, [], mc.notes, htf, null, null);
  }
  final dir = u.buy ? 1 : -1;
  String? ltfIv = _ltfOf[iv];
  bool? ltf;
  if (ltfIv != null) {
    try {
      final c = await fetchCandles(code, range: rangeFor(ltfIv), interval: ltfIv);
      final s = analyzeSmc(c, k: 2);
      ltf = s != null && s.breaks.any((b) => b.choch && b.bull == u.buy && b.to >= c.length - 30);
    } catch (_) {
      ltfIv = null;
    }
  }
  // skor 0-100
  var sc = 0.0;
  final parts = <String>[];
  if (sm.trend == dir) {
    sc += 25;
    parts.add('Searah struktur +25');
  } else {
    parts.add('Melawan struktur +0');
  }
  final pd = sm.pd;
  if (pd != null) {
    if (u.buy ? pd < 45 : pd > 55) {
      sc += 15;
      parts.add('Zona ${u.buy ? 'discount' : 'premium'} ideal +15');
    } else if (pd >= 45 && pd <= 55) {
      sc += 6;
      parts.add('Zona tengah +6');
    } else {
      parts.add('Zona kurang ideal +0');
    }
  }
  if (sm.sweepBull != null && sm.sweepBull == u.buy) {
    sc += 10;
    parts.add('Ada sweep likuiditas searah +10');
  }
  if (htf.isEmpty) {
    sc += 12;
    parts.add('Tanpa timeframe besar +12');
  } else {
    final per = 25 / htf.length;
    var got = 0.0;
    for (final h in htf) {
      if (h.trend == dir) {
        got += per;
      } else if (h.trend == 0) {
        got += per / 2;
      }
    }
    sc += got;
    parts.add('Timeframe besar +${got.round()}');
  }
  if (u.rr >= 3) {
    sc += 10;
    parts.add('RR ≥ 1:3 +10');
  } else if (u.rr >= 2) {
    sc += 6;
    parts.add('RR ≥ 1:2 +6');
  } else if (u.rr >= 1.5) {
    sc += 3;
    parts.add('RR ≥ 1:1,5 +3');
  }
  if (ltf == true) {
    sc += 15;
    parts.add('CHoCH konfirmasi ${tfLabel(ltfIv!)} +15');
  } else if (ltf == null && u.inZone) {
    sc += 8;
    parts.add('Di zona (tanpa timeframe kecil) +8');
  }
  if (mc.penalty > 0) {
    sc -= mc.penalty;
    parts.add('Kondisi pasar -${mc.penalty}');
  }
  final score = sc.round().clamp(0, 100).toInt();

  final opp = htf.where((h) => h.trend == -dir).length;
  final ali = htf.where((h) => h.trend == dir).length;
  String st;
  if (mc.closed) {
    st = 'PASAR TUTUP';
  } else if (opp > ali) {
    st = 'BENTROK HTF';
  } else if (!u.inZone) {
    st = 'MENUNGGU ZONA';
  } else if (ltf == false) {
    st = 'TUNGGU KONFIRMASI';
  } else {
    st = 'SIAP';
  }
  return SetupEval(st, score, parts, mc.notes, htf, ltfIv, ltf);
}
