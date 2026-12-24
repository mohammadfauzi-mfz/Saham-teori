// Kesegaran data + klasifikasi usia OB (murni, tanpa I/O). Hanya untuk tampilan Observer.
import '../data.dart' show ivDur;

/// Toleransi keterlambatan pengiriman data di atas satu durasi candle.
const obsFreshGrace = Duration(minutes: 3);

const _ivOf = {'H1': '60m', 'M15': '15m', 'M5': '5m', 'M1': '1m'};

class ObsTfFresh {
  final String tf;
  final DateTime openT, closeT; // buka & tutup candle tertutup terakhir
  final int lagMin, limitMin;
  final bool fresh;
  const ObsTfFresh(this.tf, this.openT, this.closeT, this.lagMin, this.limitMin, this.fresh);
}

class ObsFreshness {
  final DateTime fetchedAt, now;
  final List<ObsTfFresh> tfs;
  final String code;
  const ObsFreshness(this.code, this.fetchedAt, this.now, this.tfs);
  bool get fresh => tfs.isNotEmpty && tfs.every((e) => e.fresh);
  int get fetchAgeMin => now.difference(fetchedAt).inMinutes;
  String get label => fresh ? 'LIVE • FRESH' : 'DATA LAMA • STALE';

  /// Penjelasan penyebab yang mungkin (pasar tutup) saat STALE; null bila FRESH.
  String? get staleNote {
    if (fresh) return null;
    final u = now.toUtc();
    final wd = u.weekday; // 1=Sen..7=Min
    final closed = !code.startsWith('BTC') && (wd == 6 || (wd == 5 && u.hour >= 21) || (wd == 7 && u.hour < 22));
    return closed
        ? 'Kemungkinan pasar $code sedang tutup (akhir pekan); candle terakhir memang lama. Jangan dibaca sebagai kondisi market saat ini.'
        : 'Candle terakhir lebih lama dari batas wajar. Data ini bukan kondisi market saat ini; tekan muat ulang.';
  }
}

/// [lastT] = waktu BUKA candle tertutup terakhir per timeframe. FRESH bila candle tertutup terakhir sudah tutup tidak lebih dari
/// 1 durasi candle + [obsFreshGrace] yang lalu (mis. M5: <= 8 menit, H1: <= 63 menit).
ObsFreshness obsFreshness({required String code, required Map<String, DateTime> lastT, required DateTime fetchedAt, required DateTime now}) {
  final out = <ObsTfFresh>[];
  for (final k in const ['H1', 'M15', 'M5', 'M1']) {
    final o = lastT[k];
    if (o == null) continue;
    final dur = ivDur(_ivOf[k]!);
    final close = o.add(dur);
    final lag = now.difference(close).inMinutes;
    final lim = (dur + obsFreshGrace).inMinutes;
    out.add(ObsTfFresh(k, o, close, lag, lim, lag <= lim));
  }
  return ObsFreshness(code, fetchedAt, now, out);
}

// ---------------------------------------------------------------- usia OB
/// Batas usia (jumlah candle) per timeframe: Recent <= recent, Aging <= aging, selain itu Old. Heuristik observasi, BUKAN aturan trading.
const obsAgeLimits = {
  '5m': [36, 144], // 3 jam / 12 jam
  '15m': [32, 96], // 8 jam / 24 jam
};

String obsAgeClass(int ageCandles, String iv) {
  final l = obsAgeLimits[iv] ?? obsAgeLimits['5m']!;
  return ageCandles <= l[0] ? 'Recent' : (ageCandles <= l[1] ? 'Aging' : 'Old');
}

/// Nama tampilan status mitigasi (nilai internal 'Fresh' dipertahankan agar log lama tetap kompatibel).
String obsMitigationLabel(String state) => state == 'Fresh' ? 'Unmitigated' : state;

/// Durasi usia: "180 candle (15 jam)".
String obsAgeText(int ageCandles, String iv) {
  final m = ageCandles * ivDur(iv).inMinutes;
  final t = m >= 120 ? '${(m / 60).toStringAsFixed(m % 60 == 0 ? 0 : 1)} jam' : '$m menit';
  return '$ageCandles candle (${m >= 2880 ? '${(m / 1440).toStringAsFixed(1)} hari' : t})';
}

/// Catatan kualitas dari mitigasi + usia. Unmitigated saja TIDAK cukup: OB tua tidak dianggap POI berkualitas.
String obsPoiNote(String state, String ageClass) {
  if (state == 'Invalid') return 'Gugur (close melewati sisi distal)';
  if (ageClass == 'Old') return 'Usia tua: tidak dianggap POI berkualitas meski ${state == 'Fresh' ? 'belum termitigasi' : 'sudah termitigasi'}';
  if (state == 'Mitigated') return ageClass == 'Aging' ? 'Sudah termitigasi dan menua: kualitas menurun' : 'Sudah termitigasi: kualitas menurun';
  return ageClass == 'Aging' ? 'Belum termitigasi tetapi mulai menua' : 'Baru dan belum termitigasi';
}
