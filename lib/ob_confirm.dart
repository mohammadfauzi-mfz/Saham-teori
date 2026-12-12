import 'data.dart';
import 'ob_config.dart';
import 'smc.dart';

/// OB ENTRY CONFIRMED pada timeframe entry. Hanya candle yang sudah CLOSE. Urutan wajib:
/// 1. zona OB tersentuh (sesudah OB terbentuk);
/// 2. SESUDAH sentuhan: struktur berubah searah OB = MSS. Definisi SMC yang sudah ada (smc.dart): MSS = CHoCH yang memenuhi
///    displacement (SmcBreak.isMss). CHoCH tanpa displacement hanya "CHoCH" dan TIDAK cukup. BOS/INIT tidak dihitung;
/// 3. satu candle tindak lanjut (close) yang seluruh badan+sumbunya bertahan di luar zona dan close-nya melewati level break.
/// OB gugur (close menembus sisi jauh) membatalkan. Kedaluwarsa = ObConfig.confirmMaxCandles candle entry sejak sentuhan.
/// Fungsi murni: tanpa jaringan, tidak mengubah data SMC.
enum ObConfirmState { noData, waiting, touched, structure, failed, invalid, expired, stale, confirmed }

class ObConfirm {
  final ObConfirmState state;
  final int? touchIdx, breakIdx, confirmIdx; // indeks pada list [entry]
  final String why;
  const ObConfirm(this.state, this.why, {this.touchIdx, this.breakIdx, this.confirmIdx});
  bool get confirmed => state == ObConfirmState.confirmed;
}

/// [entry] candle TF entry (urut waktu). [breaks] = allBreaks hasil analisis SMC pada [entry] (indeks pada [entry]).
/// [since] = saat OB terbentuk (candle entry yang dibuka sebelum ini tidak dihitung). [obValid] = OB belum invalidated/expired di TF OB.
/// Bila [candleDur] dan [now] diberikan, candle yang belum close (waktu buka + durasi > now) dibuang sebagai pengaman tambahan.
/// [maxAge] (butuh [candleDur] dan [now]): konfirmasi lebih tua dari ini (dihitung dari WAKTU CLOSE candle tindak lanjut = buka + durasi)
/// tidak dikirim (stale). Null = tanpa batas kesegaran. Dari semua kandidat MSS yang memenuhi syarat dipilih yang PALING BARU.
/// OB harus tetap sah sampai candle entry close terakhir: close menembus sisi jauh di mana pun (juga sesudah tindak lanjut) = invalid.
ObConfirm evalObConfirm(List<Candle> entry, List<SmcBreak> breaks,
    {required bool bull,
    required double zLo,
    required double zHi,
    required DateTime since,
    bool obValid = true,
    Duration? candleDur,
    DateTime? now,
    Duration? maxAge}) {
  if (!obValid) return const ObConfirm(ObConfirmState.invalid, 'OB tidak sah');
  var n = entry.length;
  if (candleDur != null && now != null) {
    while (n > 0 && entry[n - 1].t.add(candleDur).isAfter(now)) {
      n--; // candle belum close tidak dipakai
    }
  }
  if (n < 5) return const ObConfirm(ObConfirmState.noData, 'data TF entry tidak tersedia');

  // candle pertama yang dibuka pada/sesudah OB terbentuk
  var first = -1;
  for (var i = 0; i < n; i++) {
    if (!entry[i].t.isBefore(since)) {
      first = i;
      break;
    }
  }
  if (first < 0) return const ObConfirm(ObConfirmState.waiting, 'belum ada candle sesudah OB terbentuk');

  // OB gugur: close menembus sisi jauh (juga bila terjadi tanpa menyentuh zona, mis. gap)
  var dead = n; // indeks pertama OB gugur (n = belum)
  for (var i = first; i < n; i++) {
    if (bull ? entry[i].c < zLo : entry[i].c > zHi) {
      dead = i;
      break;
    }
  }

  // sentuhan zona pertama
  var touch = -1;
  for (var i = first; i < n; i++) {
    if (entry[i].l <= zHi && entry[i].h >= zLo) {
      touch = i;
      break;
    }
  }
  if (dead < n && (touch < 0 || dead < touch)) return const ObConfirm(ObConfirmState.invalid, 'OB gugur sebelum disentuh');
  if (touch < 0) return const ObConfirm(ObConfirmState.waiting, 'zona belum disentuh');

  // kandidat: MSS (CHoCH + displacement) searah OB, SESUDAH sentuhan, sebelum OB gugur
  final cand = <SmcBreak>[
    for (final b in breaks)
      if (b.bull == bull && b.isMss && b.to > touch && b.to < dead && b.to < n) b
  ]..sort((a, b) => a.to.compareTo(b.to));

  if (cand.isEmpty) {
    if (dead < n) return ObConfirm(ObConfirmState.invalid, 'OB gugur sebelum ada struktur', touchIdx: touch);
    if (n - 1 - touch > ObConfig.confirmMaxCandles) return ObConfirm(ObConfirmState.expired, 'kedaluwarsa tanpa struktur', touchIdx: touch);
    return ObConfirm(ObConfirmState.touched, 'zona tersentuh, menunggu MSS (CHoCH + displacement)', touchIdx: touch);
  }

  var res = ObConfirm(ObConfirmState.touched, 'zona tersentuh', touchIdx: touch);
  SmcBreak? best; // kandidat valid paling baru (tindak lanjut bertahan, dalam batas kedaluwarsa)
  var expiredSeen = false;
  for (final b in cand) {
    final f = b.to + 1; // candle tindak lanjut
    if (f >= n) {
      res = ObConfirm(ObConfirmState.structure, 'MSS terjadi, menunggu candle tindak lanjut close', touchIdx: touch, breakIdx: b.to);
      continue;
    }
    final c = entry[f];
    // bertahan: close melewati level break DAN seluruh candle di luar zona (low di atas zona untuk bullish, high di bawah zona untuk bearish)
    final holds = bull ? (c.c > b.p && c.l > zHi) : (c.c < b.p && c.h < zLo);
    if (!holds) {
      res = ObConfirm(ObConfirmState.failed, 'candle tindak lanjut tidak bertahan di luar zona', touchIdx: touch, breakIdx: b.to);
      continue;
    }
    if (f - touch > ObConfig.confirmMaxCandles) {
      expiredSeen = true;
      continue;
    }
    if (best == null || b.to > best.to) best = b;
  }
  if (best == null) {
    if (expiredSeen) {
      return ObConfirm(ObConfirmState.expired, 'konfirmasi melewati batas ${ObConfig.confirmMaxCandles} candle sejak sentuhan', touchIdx: touch);
    }
    return res;
  }
  final f = best.to + 1;
  // OB harus sah sampai candle close terakhir (juga sesudah tindak lanjut)
  if (dead < n) return ObConfirm(ObConfirmState.invalid, 'OB gugur setelah konfirmasi', touchIdx: touch, breakIdx: best.to);
  // kesegaran: umur dihitung dari WAKTU CLOSE candle tindak lanjut (buka + durasi), bukan waktu bukanya
  if (maxAge != null && candleDur != null && now != null) {
    final closeAt = entry[f].t.add(candleDur);
    if (now.difference(closeAt) > maxAge) {
      return ObConfirm(ObConfirmState.stale, 'konfirmasi lebih tua dari batas kesegaran', touchIdx: touch, breakIdx: best.to, confirmIdx: f);
    }
  }
  return ObConfirm(ObConfirmState.confirmed, 'MSS + tindak lanjut', touchIdx: touch, breakIdx: best.to, confirmIdx: f);
}

/// Apakah jendela entry [e] (hasil pemotongan ke N candle terakhir) pasti memuat sentuhan pertama zona? Dengan begitu hasil
/// evaluasi sama dengan evaluasi pada data penuh. OB yang belum pernah disentuh (status fresh di TF OB) pasti belum punya sentuhan
/// sebelum jendela. Bila sudah disentuh, jendela harus dimulai paling lambat pada akhir candle TF OB tempat sentuhan pertama
/// terjadi; kalau tidak, OB tidak dievaluasi (konservatif: tidak pernah menghasilkan konfirmasi palsu).
bool obWindowCoversTouch(List<Candle> d, SmcZone z, String iv, List<Candle> e) {
  if (e.isEmpty) return false;
  if (z.status == ZStatus.fresh) return true;
  final ft = z.firstTouchIdx;
  if (ft == null || ft < 0 || ft >= d.length) return false;
  return !e.first.t.isAfter(d[ft].t.add(ivDur(iv)));
}
