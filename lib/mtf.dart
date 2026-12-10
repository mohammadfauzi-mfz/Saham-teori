import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'learner.dart';
import 'news.dart';
import 'deriv.dart';
import 'smc.dart';
import 'session.dart';
import 'store.dart';

final _htfC = <String, List<Object>>{}; // [waktu, HtfTrend]
final _ltfC = <String, List<Object?>>{}; // [waktu, Smc?]
bool _fresh(List<Object?>? c) => c != null && DateTime.now().difference(c[0] as DateTime).inSeconds < 60;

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

/// Gaya trading: [nama, TF analisis/entry, TF besar (bias, zona), TF kecil (konfirmasi), keterangan].
const tradeStyles = <String, List<Object>>{
  'swing': ['Swing', '60m', ['4h', '1d'], '15m', 'Bias D1 · zona H4 · entry H1'],
  'intraday': ['Intraday', '15m', ['60m', '4h'], '5m', 'Bias H4 · zona H1 · entry M15'],
  'scalp': ['Scalping', '5m', ['15m', '60m'], '1m', 'Bias H1 · zona M15 · entry M5'],
};

/// Pemetaan TF besar/kecil: mengikuti gaya terpilih bila TF analisis = TF entry gaya itu, selain itu bawaan.
List<String> _htfFor(String iv) {
  final st = tradeStyles[Settings.style];
  if (st != null && st[1] == iv) return st[2] as List<String>;
  return _htfOf[iv] ?? const <String>[];
}

String? ltfFor(String iv) => _ltfFor(iv); // TF kecil untuk konfirmasi (publik untuk teks notifikasi)

String? _ltfFor(String iv) {
  final st = tradeStyles[Settings.style];
  if (st != null && st[1] == iv) return st[3] as String;
  return _ltfOf[iv];
}

/// TF zona menurut metode terpilih (null = pakai TF analisis). Hanya berlaku bila gaya dipilih dan TF analisis = TF entry gaya itu.
String? zoneIvFor(String iv) {
  if (Settings.zoneMode != 'htf') return null;
  final st = tradeStyles[Settings.style];
  if (st == null || st[1] != iv) return null;
  return (st[2] as List<String>).first;
}

/// Konfirmasi arah TF kecil: DUA candle close berurutan searah, masing-masing close-nya melewati close sebelumnya. Null = lolos.
String? ltfDirReason(List<Candle> c, bool buy) {
  final n = c.length;
  if (n < 3) return 'data kurang';
  final s = buy ? 1.0 : -1.0;
  for (var i = n - 2; i < n; i++) {
    if (s * (c[i].c - c[i].o) <= 0) return i == n - 1 ? 'candle terakhir belum searah' : 'butuh 2 candle searah berurutan';
    if (s * (c[i].c - c[i - 1].c) <= 0) return 'close belum melewati close sebelumnya';
  }
  return null;
}

final _lgc = <String, List<Object>>{}; // cache candle close TF kecil untuk ltfGate

/// Konfirmasi dari candle TERBARU di TF yang lebih kecil dari TF [iv] (M15 → M5, dst.). Null = lolos; selain itu alasan penahanan.
/// Selalu: tidak ada candle impulsif (>= 1 ATR) melawan dalam 3 candle close kecil terakhir dan harga live belum lari melawan.
/// Bila [needDir]: candle close kecil terakhir harus searah dan close-nya melewati close sebelumnya.
/// Bila [needMss]: harus ada MSS searah di TF kecil (30 candle terakhir) dan struktur TF kecil kini searah.
/// Bila TF kecil gagal diambil, notifikasi ditahan (dicoba lagi di pindai berikutnya), bukan diloloskan.
Future<String?> ltfGate(String code, String iv, bool buy, double live, {bool needDir = true, bool needMss = false}) async {
  final lv = _ltfFor(iv);
  if (lv == null) return null; // tidak ada TF yang lebih kecil (mis. M1)
  final key = '$code|$lv';
  final h = _lgc[key];
  List<Candle>? c;
  if (h != null && DateTime.now().difference(h[0] as DateTime).inSeconds < 30) c = h[1] as List<Candle>;
  if (c == null) {
    try {
      c = closedOnly(await fetchCandles(code, range: rangeFor(lv), interval: lv), lv, code);
      _lgc[key] = [DateTime.now(), c];
    } catch (_) {
      return 'TF kecil ${tfLabel(lv)} belum terambil';
    }
  }
  final n = c.length;
  if (n < 20) return 'data TF kecil ${tfLabel(lv)} kurang';
  var atr = 0.0;
  for (var i = n - 14; i < n; i++) {
    atr += math.max(c[i].h - c[i].l, math.max((c[i].h - c[i - 1].c).abs(), (c[i].l - c[i - 1].c).abs()));
  }
  atr /= 14;
  if (atr <= 0) return null;
  final s = buy ? 1.0 : -1.0;
  final t = tfLabel(lv);
  for (final x in [c[n - 1], c[n - 2], c[n - 3]]) {
    if (s * (x.o - x.c) >= atr) return 'candle $t impulsif ${buy ? 'turun' : 'naik'} melawan ${buy ? 'BUY' : 'SELL'}';
  }
  if (s * (c[n - 1].c - live) >= 0.6 * atr) return 'harga live sudah lari melawan dari close $t';
  if (needDir) {
    final r = ltfDirReason(c, buy);
    if (r != null) return '$r ($t)';
  }
  var mssOn = true; // saklar di Notifikasi Sinyal ('ntf_mss'); bawaan aktif
  if (needMss) {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.reload();
      mssOn = sp.getBool('ntf_mss') ?? true;
    } catch (_) {}
  }
  if (needMss && mssOn) {
    // MSS (CHoCH) searah di TF kecil dalam 30 candle close terakhir, dan struktur TF kecil kini searah
    final sm = analyzeSmc(c, k: 2, idx: !isForex(code));
    final ok = sm != null && sm.trend == (buy ? 1 : -1) && sm.breaks.any((b) => b.choch && b.bull == buy && b.to >= n - 30);
    if (!ok) return 'belum ada MSS ${buy ? 'bullish' : 'bearish'} di $t';
  }
  return null;
}

final _zcd = <String, List<Object>>{};

/// Candle TF zona (cache 3 mnt: candle TF besar berubah pelan dan Deriv membatasi permintaan berat).
/// Bila pengambilan gagal, data lama dipakai agar zona tidak tiba-tiba berganti ke TF lain. null = metode TF analisis.
Future<List<Candle>?> zoneCandles(String code, String iv) async {
  final zv = zoneIvFor(iv);
  if (zv == null) return null;
  final k = '$code|$zv';
  final c = _zcd[k];
  if (c != null && DateTime.now().difference(c[0] as DateTime).inSeconds < 180) return c[1] as List<Candle>;
  try {
    final d = closedOnly(await fetchCandles(code, range: rangeFor(zv), interval: zv), zv, code);
    if (d.length < 80) return c == null ? null : c[1] as List<Candle>;
    _zcd[k] = [DateTime.now(), d];
    return d;
  } catch (_) {
    if (c != null) return c[1] as List<Candle>;
    rethrow;
  }
}

/// TF penentu arah (bias) untuk TF analisis [iv]: ikut gaya trading bila dipilih, selain itu TF besar paling atas pemetaan bawaan.
String? biasIvFor(String iv) {
  final l = _htfFor(iv);
  return l.isEmpty ? null : l.last;
}

/// Arah struktur + EMA50/200 pada TF [h] (cache 60 dtk, dipakai bersama evaluateSetup). null bila data gagal diambil.
Future<HtfTrend?> htfTrendFor(String code, String h) async {
  final hk = '$code|$h';
  if (_fresh(_htfC[hk])) return _htfC[hk]![1] as HtfTrend;
  try {
    final c = closedOnly(await fetchCandles(code, range: rangeFor(h), interval: h), h, code);
    var ema = 0;
    var rg = false;
    if (c.length >= 210) {
      final cl = [for (final x in c) x.c];
      final e50 = _ema(cl, 50), e200 = _ema(cl, 200);
      var a = 0.0;
      for (var i = c.length - 14; i < c.length; i++) {
        a += c[i].h - c[i].l;
      }
      a /= 14;
      ema = e50 > e200 ? 1 : -1;
      rg = (e50 - e200).abs() < 0.5 * a;
    }
    final ht = HtfTrend(h, analyzeSmc(c)?.trend ?? 0, ema, rg);
    _htfC[hk] = [DateTime.now(), ht];
    return ht;
  } catch (_) {
    return null;
  }
}

/// true = setup [buy] melawan arah TF besar (struktur), false = searah/netral, null = data TF besar gagal diambil.
Future<bool?> htfAgainst(String code, String iv, bool buy) async {
  final b = biasIvFor(iv);
  if (b == null) return false;
  final h = await htfTrendFor(code, b);
  if (h == null) return null;
  return h.trend != 0 && h.trend != (buy ? 1 : -1);
}

class HtfTrend {
  final String iv;
  final int trend, ema; // ema: 1 = EMA50 > EMA200, -1 = di bawah, 0 = data kurang
  final bool ranging;
  HtfTrend(this.iv, this.trend, [this.ema = 0, this.ranging = false]);
  String get name =>
      '${tfLabel(iv)} ${trend == 1 ? 'Bullish' : (trend == -1 ? 'Bearish' : 'netral')}'
      '${ema == 0 ? '' : (ema == 1 ? ' (EMA50>200)' : ' (EMA50<200)')}';
}

double _ema(List<double> v, int p) {
  if (v.length < p) return v.last;
  var e = 0.0;
  for (var i = 0; i < p; i++) {
    e += v[i];
  }
  e /= p;
  final k = 2 / (p + 1);
  for (var i = p; i < v.length; i++) {
    e = v[i] * k + e * (1 - k);
  }
  return e;
}

class CheckItem {
  final String name, detail;
  final bool? ok; // null = cek manual
  CheckItem(this.name, this.ok, this.detail);
}

class MarketCtx {
  final List<String> notes;
  final int penalty;
  final bool closed, news;
  MarketCtx(this.notes, this.penalty, this.closed, {this.news = false});
}

/// Peringatan sesi pasar, akhir pekan, perkiraan NFP, dan volatilitas.
MarketCtx marketContext(String code, List<Candle> d, String iv) {
  final notes = <String>[];
  var pen = 0;
  var closed = false, news = false;
  final now = DateTime.now().toUtc();
  if (hasFxSessions(code)) {
    final wd = now.weekday, h = now.hour;
    if (wd == 6 || (wd == 5 && h >= 22) || (wd == 7 && h < 22)) {
      closed = true;
      notes.add('Pasar forex/emas sedang tutup (akhir pekan): harga di chart = penutupan Jumat, setup belum bisa dieksekusi.');
    } else if (isIntraday(iv)) {
      final fs = fxSession(code, now);
      if (fs.penalty > 0) {
        pen += fs.penalty;
        notes.add('Sesi ${fs.name} (${fs.quality}): ${fs.detail} Sinyal kurang andal.');
      }
    }
    final usd = code.contains('USD') || code.startsWith('XAU');
    if (usd && wd == 5 && now.day <= 7 && h >= 11 && h <= 15) {
      pen += 10;
      news = true;
      notes.add('Perkiraan rilis NFP (Jumat pertama bulan, ±13:30 UTC / 20:30 WIB): volatilitas bisa ekstrem, hindari entry mendekati rilis.');
    }
  }
  if (!isForex(code)) {
    final wd = now.weekday;
    final wib = now.add(const Duration(hours: 7));
    final mins = wib.hour * 60 + wib.minute;
    if (wd >= 6) {
      closed = true;
      notes.add('Bursa IDX tutup (akhir pekan): harga di chart = penutupan terakhir, setup belum bisa dieksekusi.');
    } else if (isIntraday(iv) && (mins < 9 * 60 || mins > 15 * 60 + 50)) {
      closed = true;
      notes.add('Di luar jam bursa IDX (09:00–15:50 WIB): order baru baru dieksekusi saat bursa buka.');
    }
    if (iv == '1d' && d.length >= 20) {
      var tv = 0.0;
      for (final c in d.sublist(d.length - 20)) {
        tv += c.v * c.c;
      }
      tv /= 20;
      if (tv > 0 && tv < 5e9) {
        pen += 10;
        notes.add('Saham kurang likuid (rata-rata nilai transaksi harian < Rp5 miliar): pola SMC kurang andal dan sulit keluar.');
      }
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
  return MarketCtx(notes, pen, closed, news: news);
}

class SetupEval {
  final String status; // SIAP | TUNGGU KONFIRMASI | MENUNGGU ZONA | BENTROK HTF | PASAR TUTUP | TIDAK ADA SETUP
  final int? score;
  final List<String> parts, notes;
  final List<HtfTrend> htf;
  final String? ltfIv;
  final bool? ltfOk;
  final List<CheckItem> checks;
  final List<String> feats;
  SetupEval(this.status, this.score, this.parts, this.notes, this.htf, this.ltfIv, this.ltfOk,
      [this.checks = const [], this.feats = const []]);
  String get label => score == null ? '' : (score! >= 70 ? 'Kuat' : (score! >= 45 ? 'Sedang' : 'Lemah'));
}

/// Jumlah maksimum teoritis bobot komponen skor: 15+10+5+15+10+25+5+10+15.
const _scoreMaxRaw = 110.0;

/// Menilai setup SMC: arah timeframe besar, konfirmasi MSS di timeframe kecil, skor kualitas, konteks pasar.
Future<SetupEval> evaluateSetup(String code, String iv, List<Candle> d, Smc sm) async {
  final u = sm.setup;
  final mc = marketContext(code, d, iv);
  final htf = <HtfTrend>[];
  var htfFail = false; // pengambilan TF besar gagal: bukan "tanpa TF besar", jangan diberi bonus
  for (final h in _htfFor(iv)) {
    final hk = '$code|$h';
    if (_fresh(_htfC[hk])) {
      htf.add(_htfC[hk]![1] as HtfTrend);
      continue;
    }
    try {
      final c = closedOnly(await fetchCandles(code, range: rangeFor(h), interval: h), h, code);
      var ema = 0;
      var rg = false;
      if (c.length >= 210) {
        final cl = [for (final x in c) x.c];
        final e50 = _ema(cl, 50), e200 = _ema(cl, 200);
        var a = 0.0;
        for (var i = c.length - 14; i < c.length; i++) {
          a += c[i].h - c[i].l;
        }
        a /= 14;
        ema = e50 > e200 ? 1 : -1;
        rg = (e50 - e200).abs() < 0.5 * a;
      }
      final ht = HtfTrend(h, analyzeSmc(c)?.trend ?? 0, ema, rg);
      _htfC[hk] = [DateTime.now(), ht];
      htf.add(ht);
    } catch (_) {
      htfFail = true;
    }
  }
  if (u == null) {
    return SetupEval(mc.closed ? 'PASAR TUTUP' : 'TIDAK ADA SETUP', null, [], mc.notes, htf, null, null);
  }
  final dir = u.buy ? 1 : -1;
  String? ltfIv = _ltfFor(iv);
  bool? ltf;
  var ltfFail = false; // pengambilan TF kecil gagal: tahan SIAP, tanpa bonus
  if (ltfIv != null) {
    try {
      final lk = '$code|$ltfIv';
      Smc? s;
      var cl = 0;
      List<Candle> lc;
      if (_fresh(_ltfC[lk])) {
        s = _ltfC[lk]![1] as Smc?;
        cl = _ltfC[lk]![2] as int;
        lc = _ltfC[lk]![3] as List<Candle>;
      } else {
        lc = closedOnly(await fetchCandles(code, range: rangeFor(ltfIv), interval: ltfIv), ltfIv, code);
        s = analyzeSmc(lc, k: 2);
        cl = lc.length;
        _ltfC[lk] = [DateTime.now(), s, cl, lc];
      }
      // Konfirmasi hanya sah bila MSS searah terjadi SETELAH harga menyentuh zona setup (30 candle kecil terakhir).
      // Zona lebar (> 1,5 ATR): yang dihitung "menyentuh" adalah setengah zona searah entry (sama dengan entry yang diperhalus).
      final wideZ = (u.hi - u.lo) > 1.5 * sm.atr;
      final tLo = wideZ && !u.buy ? (u.lo + u.hi) / 2 : u.lo;
      final tHi = wideZ && u.buy ? (u.lo + u.hi) / 2 : u.hi;
      var j0 = -1;
      for (var j = math.max(0, cl - 30); j < cl; j++) {
        if (lc[j].l <= tHi && lc[j].h >= tLo) {
          j0 = j;
          break;
        }
      }
      ltf = s != null && j0 >= 0 && s.breaks.any((b) => b.choch && b.bull == u.buy && b.to >= j0);
    } catch (_) {
      ltfIv = null;
      ltfFail = true;
    }
  }
  // skor 0-100
  var sc = 0.0;
  final parts = <String>[];
  if (sm.trend == dir) {
    sc += 15;
    parts.add('Struktur internal searah +15');
  } else {
    parts.add('Struktur internal berlawanan +0');
  }
  if (sm.trendMajor == dir) {
    sc += 10;
    parts.add('Struktur utama searah +10');
  } else if (sm.trendMajor == 0) {
    sc += 4;
    parts.add('Struktur utama belum jelas +4');
  } else {
    parts.add('Melawan struktur utama +0');
  }
  if (u.fresh) {
    sc += 5;
    parts.add('Zona segar +5');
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
  if (htf.isEmpty && !htfFail) {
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
  final em = htf.where((h) => h.ema != 0).toList();
  if (em.isNotEmpty && em.first.ema == dir) {
    sc += 5;
    parts.add('EMA 50/200 searah +5');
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
    parts.add('MSS konfirmasi ${tfLabel(ltfIv!)} +15');
  } else if (ltf == null && u.inZone && !ltfFail) {
    sc += 8;
    parts.add('Di zona (tanpa timeframe kecil) +8');
  }
  // Normalisasi: bobot komponen bila semuanya terpenuhi berjumlah 110, jadi dipetakan ke skala 0..100.
  // Penalti pasar, berita, dan penyesuaian belajar dalam poin skala 0..100 dan dihitung SETELAH normalisasi.
  sc = sc * 100 / _scoreMaxRaw;
  parts.add('Skala 0–100 (jumlah komponen × ${(100 / _scoreMaxRaw).toStringAsFixed(2)})');
  if (mc.penalty > 0) {
    sc -= mc.penalty;
    parts.add('Kondisi pasar -${mc.penalty}');
  }
  final feats = <String>[];
  if (sm.trend == dir) feats.add('int');
  if (sm.trendMajor == dir) feats.add('maj');
  if (u.fresh) feats.add('fresh');
  if (pd != null && (u.buy ? pd < 45 : pd > 55)) feats.add('pd');
  if (sm.sweepBull != null && sm.sweepBull == u.buy) feats.add('sweep');
  if (htf.isNotEmpty && htf.where((h) => h.trend == dir).length > htf.where((h) => h.trend == -dir).length) feats.add('htf');
  if (em.isNotEmpty && em.first.ema == dir) feats.add('ema');
  if (u.rr >= 3) feats.add('rr3');
  if (ltf == true) feats.add('ltf');
  if (u.inZone) feats.add('zone');
  final hh = DateTime.now().toUtc().hour;
  if ((hh >= 7 && hh < 10) || (hh >= 12 && hh < 15)) feats.add('kz');
  if (u.ref == 'IFVG') feats.add('ifvg');
  // Tahap 2B: klasifikasi break CHoCH terbaru searah setup (<= 40 candle). Hanya dicatat untuk Uji maju: tidak masuk Learner/skor/keputusan.
  for (final b in sm.breaks.reversed) {
    if (b.kind == BreakKind.choch && b.bull == u.buy && b.to >= d.length - 40) {
      feats.add(b.isMss ? 'mss_d' : 'choch_nd');
      break;
    }
  }
  final qz = u.zone; // kualitas FVG (eksperimen): hanya dicatat untuk Uji maju, tidak memengaruhi skor/keputusan
  if (qz != null && qz.kind == 'FVG' && qz.quality != null) feats.add(qz.quality! ? 'fvg_q' : 'fvg_nq');
  // inversion baru: FVG searah setup baru saja ditembus penutupan candle (pemicu entry di video ICT: "SIBI ke-invers = buy")
  final invNew = sm.live.any((z) => z.kind == 'IFVG' && z.bull == u.buy && z.brk >= d.length - 4);
  if (invNew) feats.add('invnew');
  // "algo sign" ala video: harga masuk zona >=25% tetapi penutupan tidak melewati 50% (CE) -> penolakan
  var algo = false;
  final zh = u.hi - u.lo;
  if (zh > 0) {
    for (final c in d.sublist(math.max(0, d.length - 3))) {
      final depth = u.buy ? (u.hi - c.l) / zh : (c.h - u.lo) / zh; // seberapa dalam wick masuk zona
      final cl = u.buy ? (u.hi - c.c) / zh : (c.c - u.lo) / zh; // seberapa dalam penutupan
      // wick berhenti di sekitar 25-55% zona (tidak menembus CE) dan penutupan rapi di bawah/atas 50%
      if (depth >= 0.2 && depth <= 0.55 && cl < 0.5 && cl > 0) algo = true;
    }
  }
  if (algo) feats.add('algo');
  // HRLR ala ICT: jalur ke TP1 dipenuhi zona lawan (SIBI untuk buy / BISI untuk sell) -> jalur "berat".
  // Hanya buy/sell setelah inversion yang masuk akal di jalur seperti ini.
  final lo1 = math.min(u.entry, u.tp1), hi1 = math.max(u.entry, u.tp1);
  final blockers = sm.live.where((z) => z.kind != 'IFVG' && z.bull != u.buy && z.lo >= lo1 && z.hi <= hi1).length;
  final hrlr = blockers >= 2;
  if (hrlr && !invNew && u.ref != 'IFVG') feats.add('hrlr');
  final same = sm.live.where((z) => z.bull == u.buy).toList();
  if (same.isNotEmpty && same.reduce((a, b) => a.from >= b.from ? a : b).lo == u.lo) feats.add('last');
  final la = await Learner.adjust(feats);
  if (la.abs() >= 0.5) {
    sc += la;
    parts.add('Penyesuaian hasil belajar ${la > 0 ? '+' : ''}${la.round()}');
  }
  final nw = await News.near(code);
  final nx = nw == null ? await News.next(code) : null;
  if (nw != null) {
    sc -= 15;
    parts.add('Berita besar -15');
  }
  final score = sc.round().clamp(0, 100).toInt();

  // Struktur utama TF ini (swing 10 candle) ikut dihitung sebagai satu suara: melawannya = koreksi minor, bukan alasan melawan bias.
  final opp = htf.where((h) => h.trend == -dir).length + (sm.trendMajor == -dir ? 1 : 0);
  final ali = htf.where((h) => h.trend == dir).length + (sm.trendMajor == dir ? 1 : 0);
  String st;
  if (mc.closed) {
    st = 'PASAR TUTUP';
  } else if (nw != null) {
    st = 'TAHAN: BERITA';
  } else if (opp > ali) {
    st = 'BENTROK HTF';
  } else if (!u.inZone) {
    st = 'MENUNGGU ZONA';
  } else if (ltf == false || ltfFail || htfFail) {
    st = 'TUNGGU KONFIRMASI'; // data konfirmasi belum terambil = belum terkonfirmasi (bukan lolos)
  } else {
    st = 'SIAP';
  }
  final notes = [...mc.notes];
  if (ltfFail || htfFail) notes.insert(0, 'Data timeframe ${ltfFail ? 'kecil' : 'besar'} belum terambil: konfirmasi ditahan sampai data tersedia.');
  if (sm.trendMajor == -dir) notes.insert(0, 'Melawan struktur utama TF ini (swing 10 candle): gerakan ini dianggap koreksi minor sampai ada bukti bias berubah; ikut dihitung dalam BENTROK HTF.');
  if (invNew) notes.insert(0, 'IFVG baru terbentuk searah setup (inversion di ≤3 candle terakhir): pemicu entry ala ICT. Tetap pakai SL dan cek checklist.');
  if (hrlr && !invNew && u.ref != 'IFVG') notes.insert(0, 'HRLR: ada $blockers zona lawan di jalur menuju TP1. Menurut video ICT, setup searah jalur seperti ini sebaiknya menunggu inversion dulu (IFVG searah). Heuristik, dicatat di Uji maju sebagai faktor "hrlr".');
  if (algo) notes.insert(0, 'Algo sign (ala video ICT): dalam 3 candle terakhir harga berhenti di sekitar 25–50% zona setup dan penutupan rapi tidak melewati 50% (CE). Heuristik, belum terbukti; dicatat di Uji maju sebagai faktor "algo".');
  if (nw != null) {
    final m = nw.t.difference(DateTime.now().toUtc()).inMinutes;
    notes.insert(0, 'Berita besar ${nw.cur} "${nw.title}" ${m >= 0 ? 'rilis $m menit lagi' : 'baru rilis ${-m} menit lalu'}: harga bisa meloncat liar, sebaiknya jangan entry dulu.');
  } else if (nx != null) {
    final m = nx.t.difference(DateTime.now().toUtc()).inMinutes;
    notes.add('Berita besar berikutnya: ${nx.cur} "${nx.title}" ${m >= 60 ? '${m ~/ 60} jam ${m % 60} menit' : '$m menit'} lagi.');
  }
  for (final h in htf.where((h) => h.ranging)) {
    notes.add('EMA 50/200 di ${tfLabel(h.iv)} saling berdekatan: kemungkinan ranging, kurangi aktivitas atau tunggu.');
  }
  // checklist pra-transaksi (mengacu panduan hybrid scalping)
  final sp = Settings.spread;
  final reward = (u.tp1 - u.entry).abs(), risk = (u.entry - u.sl).abs();
  final net = risk + sp <= 0 ? 0.0 : (reward - sp) / (risk + sp);
  final checks = <CheckItem>[
    CheckItem(
        'Bias timeframe besar',
        htf.isEmpty ? sm.trend == dir : (ali > opp && ali > 0),
        htf.isEmpty ? 'Struktur ${sm.trendName}' : htf.map((h) => h.name).join(' • ')),
    CheckItem('Lokasi di zona', u.inZone, u.inZone ? 'Harga di zona ${zoneName(u.ref, u.buy)}' : 'Harga belum di zona'),
    CheckItem('Zona segar', u.fresh, u.fresh ? 'Belum/baru pertama kali diuji' : 'Sudah diuji ${u.touches}x (makin sering diuji makin lemah)'),
    CheckItem('Searah struktur utama', sm.trendMajor == dir ? true : (sm.trendMajor == 0 ? null : false),
        'Struktur utama (swing 10 candle): ${sm.trendMajor == 1 ? 'Bullish' : (sm.trendMajor == -1 ? 'Bearish' : 'belum jelas')}'),
    CheckItem('Liquidity sweep searah', sm.sweepBull == u.buy,
        sm.sweepBull == u.buy ? (sm.sweep ?? 'ada sweep') : 'Belum ada sweep searah (6 candle terakhir)'),
    CheckItem('Konfirmasi MSS ${ltfIv == null ? '' : tfLabel(ltfIv)}', ltf,
        ltf == null ? 'Tidak ada timeframe kecil: cek manual' : (ltf ? 'MSS searah muncul setelah harga menyentuh zona' : 'Belum ada MSS searah setelah harga menyentuh zona')),
    CheckItem('Trigger candle (rejection/engulfing)', null, 'Cek manual di timeframe kecil'),
    CheckItem('RR bersih ≥ 1:1,5', net >= 1.5,
        'RR 1:${net.toStringAsFixed(1)}${sp > 0 ? ' (setelah spread ${sp.toString()})' : ' (spread belum diisi di Pengaturan)'}'),
    CheckItem(
        'Eksekusi (spread/slippage)',
        sp > 0 ? sp <= 0.25 * risk : null,
        sp > 0
            ? (sp <= 0.25 * risk ? 'Spread ${(sp / risk * 100).toStringAsFixed(0)}% dari jarak SL' : 'Spread terlalu besar terhadap SL (${(sp / risk * 100).toStringAsFixed(0)}%)')
            : 'Cek spread di broker'),
    CheckItem('Jam & berita', !mc.closed && mc.penalty == 0 && !mc.news && nw == null,
        nw != null ? 'Berita besar ${nw.cur} ${nw.title}' : (mc.notes.isEmpty ? 'Tidak ada peringatan sesi/berita' : mc.notes.first)),
  ];
  return SetupEval(st, score, parts, notes, htf, ltfIv, ltf, checks, feats);
}
