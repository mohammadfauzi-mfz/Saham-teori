import 'deriv.dart';
import 'data.dart';
import 'ob_config.dart';
import 'ob_fib.dart';
import 'smc.dart';

/// OB STRENGTH SCORE: penilaian KARAKTERISTIK sebuah Order Block (0-100). BUKAN probabilitas keberhasilan transaksi
/// dan BUKAN sinyal BUY/SELL. Modul ini hanya MEMBACA data SMC yang sudah ada (tidak mengubah/menghitung ulang deteksi).
/// Bobot dan ambang = konfigurasi awal yang belum divalidasi (lihat ObConfig).

/// Hubungan OB dengan TF besar. unavailable = data gagal/tidak ada (belum terkonfirmasi, BUKAN kegagalan).
enum ObHtf { with_, neutral, against, unavailable }

/// Satu faktor. [earned] 0..1 hanya bermakna bila [counted]. Faktor tak tersedia tidak pernah otomatis positif.
class ObFactor {
  final String name;
  final double weight;
  final bool counted; // ikut dihitung dalam skor
  final double earned; // 0..1
  final String note;
  const ObFactor(this.name, this.weight, this.counted, this.earned, this.note);
  bool get met => counted && earned >= 0.5;
}

class ObScore {
  final double score; // 0..100 dari faktor yang tersedia
  final double coverage; // % bobot yang tersedia
  final String category; // 'HIGH' | 'MEDIUM' | 'LOW'
  final bool active; // OB masih bisa dipakai (bukan invalidated/filled/expired)
  final bool htfAgainst;
  /// Momentum tersedia DAN memenuhi minimum (ObConfig.momentumMinEarned). Syarat wajib HIGH.
  final bool momentumOk;
  /// Status zona boleh mempertahankan/melanjutkan HIGH: hanya fresh atau touched (partial tidak).
  final bool statusOk;
  final List<ObFactor> factors;
  const ObScore(this.score, this.coverage, this.category, this.active, this.htfAgainst, this.momentumOk, this.statusOk, this.factors);
  List<ObFactor> get supporting => [for (final f in factors) if (f.met) f];
  List<ObFactor> get unmet => [for (final f in factors) if (!f.met) f];
  String get label => 'OB STRENGTH SCORE ${score.round()}/100 ($category, data ${coverage.round()}%)';
}

/// Break yang membentuk OB: entri allBreaks dengan to == z.brk dan arah sama. Null bila tidak ditemukan.
SmcBreak? obBreakOf(Smc sm, SmcZone z) {
  for (final b in sm.allBreaks) {
    if (b.to == z.brk && b.bull == z.bull) return b;
  }
  return null;
}

/// Identitas stabil OB: indeks bergeser, jadi pakai waktu candle (UTC ms). Null bila indeks di luar data.
String? obId(String code, String iv, List<Candle> d, SmcZone z) {
  if (z.from < 0 || z.from >= d.length || z.brk < 0 || z.brk >= d.length) return null;
  return '$code|$iv|${z.bull ? 'B' : 'S'}|${d[z.from].t.toUtc().millisecondsSinceEpoch}|${d[z.brk].t.toUtc().millisecondsSinceEpoch}';
}

/// Buang candle terakhir HANYA bila benar-benar belum selesai (dipakai modul OB; closedOnly lama tidak diubah).
/// Forex/kripto/emas/intraday: selesai bila waktu buka + durasi <= sekarang.
/// Saham IDX harian/mingguan: closedOnly lama menganggap candle harian final, padahal bisa masih berjalan. Di sini candle selesai
/// bila sekarang (WIB) sudah lewat jam tutup (ObConfig.idxCloseHour:Minute) pada hari perdagangan terakhir candle itu
/// (harian = tanggalnya sendiri, mingguan = Jumat pekan itu). Candle bertanggal lebih awal otomatis selesai. Kalender libur tidak dikenal:
/// pekan dengan Jumat libur baru dianggap selesai pada Jumat jam tutup (konservatif, hanya menunda).
/// Saham IDX menurut konvensi aplikasi: kode polos (mis. BBCA) yang dipetakan ke Yahoo `<kode>.JK` oleh yahooSym; sufiks `.JK`
/// juga diterima. Forex, emas/perak, BTCUSD, Deriv, indeks (^...) dan simbol berisi '=' bukan IDX.
bool obIsIdx(String code) {
  if (code.isEmpty || isForex(code) || isDeriv(code) || isCrypto(code)) return false;
  if (code.startsWith('^') || code.contains('=') || code == 'DX-Y.NYB') return false;
  if (!RegExp(r'^[A-Z0-9]{2,6}(\.JK)?$').hasMatch(code)) return false;
  return code.endsWith('.JK') || yahooSym(code) == '$code.JK';
}

List<Candle> obClosedOnly(List<Candle> d, String iv, String code, DateTime now) {
  if (d.isEmpty) return d;
  final last = d.last;
  bool complete;
  if ((iv == '1d' || iv == '1wk') && obIsIdx(code)) {
    final wib = now.toUtc().add(const Duration(hours: 7));
    final c = last.t.toUtc().add(const Duration(hours: 7)); // tanggal WIB candle (Yahoo: timestamp = buka sesi IDX)
    var end = DateTime.utc(c.year, c.month, c.day);
    if (iv == '1wk') end = end.subtract(Duration(days: c.weekday - 1)).add(const Duration(days: 4)); // Jumat pekan itu
    final close = DateTime.utc(end.year, end.month, end.day, ObConfig.idxCloseHour, ObConfig.idxCloseMinute);
    complete = !wib.isBefore(close);
  } else {
    complete = !last.t.add(ivDur(iv)).isAfter(now);
  }
  return complete ? d : d.sublist(0, d.length - 1);
}

/// Skor satu OB. [d] = candle close (jangan sertakan candle berjalan). [htf] dari TF besar. [fib] hasil gerbang Fibonacci (opsional).
ObScore scoreOb(List<Candle> d, SmcZone z, SmcBreak? b, {ObHtf htf = ObHtf.unavailable, ObFibInfo? fib}) {
  final fs = <ObFactor>[];

  // A. Struktur: jenis break pembentuk OB (metadata yang sudah ada)
  if (b == null) {
    fs.add(ObFactor('Struktur', ObConfig.wStruct, false, 0, 'break pembentuk OB tidak ditemukan'));
  } else {
    final e = b.kind == BreakKind.choch ? 1.0 : (b.kind == BreakKind.bos ? 0.8 : 0.4);
    fs.add(ObFactor('Struktur', ObConfig.wStruct, true, e, 'dibentuk oleh ${b.typeName}'));
  }

  // B. Displacement: pakai metadata break (tidak dihitung ulang)
  if (b == null) {
    fs.add(ObFactor('Displacement', ObConfig.wDisp, false, 0, 'tanpa data break'));
  } else if (b.displacement) {
    fs.add(ObFactor('Displacement', ObConfig.wDisp, true, 1.0, 'break dengan displacement'));
  } else if (b.fvgPending) {
    fs.add(ObFactor('Displacement', ObConfig.wDisp, false, 0, 'belum dapat dinilai (menunggu candle berikutnya)'));
  } else {
    final e = b.dirOk ? ((b.dispBodyAtr ? 0.25 : 0.0) + (b.dispRatio ? 0.25 : 0.0)) : 0.0;
    fs.add(ObFactor('Displacement', ObConfig.wDisp, true, e, 'tanpa displacement penuh'));
  }

  // C. Freshness (status zona dari mesin SMC)
  switch (z.status) {
    case ZStatus.fresh:
      fs.add(ObFactor('Freshness', ObConfig.wFresh, true, 1.0, 'belum tersentuh'));
    case ZStatus.touched:
      fs.add(ObFactor('Freshness', ObConfig.wFresh, true, 0.6, 'sudah disentuh'));
    case ZStatus.partial:
      fs.add(ObFactor('Freshness', ObConfig.wFresh, true, 0.3, 'tertembus sebagian'));
    default:
      fs.add(ObFactor('Freshness', ObConfig.wFresh, true, 0, 'tidak aktif (${z.status.name})'));
  }

  // D. Momentum: tindak lanjut candle SETELAH break (satu candle besar saja tidak dianggap konfirmasi)
  fs.add(_momentum(d, z, b));

  // E. TF besar: tidak tersedia = belum terkonfirmasi (tidak dihitung, bukan kegagalan)
  switch (htf) {
    case ObHtf.with_:
      fs.add(ObFactor('TF besar', ObConfig.wHtf, true, 1.0, 'searah TF besar'));
    case ObHtf.neutral:
      fs.add(ObFactor('TF besar', ObConfig.wHtf, true, 0.5, 'TF besar netral'));
    case ObHtf.against:
      fs.add(ObFactor('TF besar', ObConfig.wHtf, true, 0, 'melawan TF besar'));
    case ObHtf.unavailable:
      fs.add(ObFactor('TF besar', ObConfig.wHtf, false, 0, 'belum terkonfirmasi (data tidak tersedia)'));
  }

  // F. Fibonacci: hanya dihitung bila konvensi terverifikasi, OB terkait, anchor FINAL
  if (fib == null) {
    fs.add(ObFactor('Fibonacci', ObConfig.wFib, false, 0, 'tidak tersedia'));
  } else if (!ObConfig.fibConventionVerified) {
    fs.add(ObFactor('Fibonacci', ObConfig.wFib, false, 0, 'konvensi belum diverifikasi (hanya informasi)'));
  } else if (!fib.usable) {
    fs.add(ObFactor('Fibonacci', ObConfig.wFib, false, 0, fib.noteText));
  } else if (!fib.finalAnchor) {
    fs.add(ObFactor('Fibonacci', ObConfig.wFib, false, 0, 'anchor PROVISIONAL (tidak dihitung)'));
  } else {
    fs.add(ObFactor('Fibonacci', ObConfig.wFib, true, fib.overlap.clamp(0.0, 1.0).toDouble(), 'overlap ${(fib.overlap * 100).round()}% dengan zona Entry'));
  }

  var avail = 0.0, total = 0.0, got = 0.0;
  for (final f in fs) {
    total += f.weight;
    if (f.counted) {
      avail += f.weight;
      got += f.weight * f.earned;
    }
  }
  final score = avail <= 0 ? 0.0 : 100.0 * got / avail;
  final cov = total <= 0 ? 0.0 : 100.0 * avail / total;
  final active = z.status == ZStatus.fresh || z.status == ZStatus.touched || z.status == ZStatus.partial;
  final against = htf == ObHtf.against;
  final mom = fs.firstWhere((f) => f.name == 'Momentum');
  final momOk = mom.counted && mom.earned >= ObConfig.momentumMinEarned;
  final statusOk = z.status == ZStatus.fresh || z.status == ZStatus.touched;
  var cat = 'LOW';
  if (active) {
    // HIGH butuh momentum tersedia dan memadai; selain itu diturunkan ke MEDIUM (bila skor cukup)
    if (score >= ObConfig.highMin && cov >= ObConfig.minCoverage && !against && momOk && statusOk) {
      cat = 'HIGH';
    } else if (score >= ObConfig.mediumMin) {
      cat = 'MEDIUM';
    }
  }
  return ObScore(score, cov, cat, active, against, momOk, statusOk, fs);
}

/// Hysteresis: OB yang sebelumnya HIGH tetap dianggap HIGH selama skor >= highExit dan syarat lain tetap terpenuhi.
bool stillHigh(ObScore s) =>
    s.active && s.statusOk && !s.htfAgainst && s.momentumOk && s.coverage >= ObConfig.minCoverage && s.score >= ObConfig.highExit;

ObFactor _momentum(List<Candle> d, SmcZone z, SmcBreak? b) {
  const nm = 'Momentum';
  if (b == null) return ObFactor(nm, ObConfig.wMom, false, 0, 'tanpa data break');
  final m = ObConfig.momentumCandles;
  final last = d.length - 1;
  final avail = last - b.to;
  if (avail < 2) return ObFactor(nm, ObConfig.wMom, false, 0, 'belum ada cukup candle sesudah break');
  final cnt = avail < m ? avail : m;
  var ok = 0;
  for (var i = b.to + 1; i <= b.to + cnt; i++) {
    final c = d[i];
    final aligned = z.bull ? c.c > c.o : c.c < c.o;
    final holds = z.bull ? c.c > z.hi : c.c < z.lo; // close tidak kembali ke dalam/bawah zona
    if (aligned && holds) ok++;
  }
  return ObFactor(nm, ObConfig.wMom, true, ok / cnt, '$ok dari $cnt candle sesudah break searah dan bertahan');
}

/// Sidik jari seluruh data candle (waktu, OHLC, panjang): berubah bila satu nilai saja berubah. Dipakai untuk cache SMC dan panel.
String obFingerprint(List<Candle> d) {
  var h = 2166136261;
  void mix(int v) {
    for (var i = 0; i < 4; i++) {
      h = ((h ^ ((v >> (8 * i)) & 0xFF)) * 16777619) & 0xFFFFFFFF;
    }
  }
  for (final c in d) {
    mix(c.t.millisecondsSinceEpoch & 0xFFFFFFFF);
    mix((c.t.millisecondsSinceEpoch >> 32) & 0xFFFFFFFF);
    mix((c.o * 1e6).round() & 0xFFFFFFFF);
    mix((c.h * 1e6).round() & 0xFFFFFFFF);
    mix((c.l * 1e6).round() & 0xFFFFFFFF);
    mix((c.c * 1e6).round() & 0xFFFFFFFF);
  }
  return '${d.length}|$h';
}
