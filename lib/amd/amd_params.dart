/// Parameter AMD (Tahap 1: Accumulation). Observasional saja: tidak dipakai skor, sinyal, keputusan, maupun notifikasi existing.
///
/// Nilai awal ini adalah KONFIGURASI AWAL yang disetujui (D4): dibekukan sebelum backtest, TIDAK dioptimasi, dan tidak boleh dituning
/// dari data out-of-sample. Setiap perubahan nilai mengubah [fingerprint] sehingga hasil riset dapat dilacak ke konfigurasi yang dipakai.
class AmdParams {
  const AmdParams({
    this.minBars = 20,
    this.widthAtrMin = 1.5,
    this.widthAtrMax = 6.0,
    this.touchTolAtr = 0.15,
    this.minTouches = 2,
    this.minTouchGap = 3,
    this.closeBufAtr = 0.25,
    this.compression = 1.0,
    this.baseBars = 50,
    this.edgeStabilityAtr = 0.5,
    this.eqBonusAtr = 0.5,
    this.sweepSlowMax = 3,
    this.driftMax = 0.5,
    this.minMidCross = 2,
    this.maxBars = 200,
    this.developMaxBars = 40,
  });

  /// Versi skema parameter (naik bila arti parameter berubah).
  static const version = 'amd-p2';

  // ---- parameter pada dokumen rancangan (bagian 3.2) ----
  /// Durasi minimum (candle TF analisis) jendela range.
  final int minBars;

  /// Lebar range (hi - lo) relatif ATR(14) titik-waktu sebelum jendela: batas bawah dan atas.
  final double widthAtrMin, widthAtrMax;

  /// Toleransi "menguji batas" (x ATR acuan): high/low yang berada dalam jarak ini dari batas dihitung satu pengujian.
  final double touchTolAtr;

  /// Pengujian minimum di SETIAP sisi (atas dan bawah) agar CONFIRMED, dan jarak minimum antar pengujian (candle).
  final int minTouches, minTouchGap;

  /// Close di luar batas + buffer ini (x ATR acuan) dianggap di luar range.
  final double closeBufAtr;

  /// Kompresi volatilitas: rata-rata True Range jendela <= compression x rata-rata True Range [baseBars] candle sebelum jendela.
  final double compression;
  final int baseBars;

  /// Selama DEVELOPING, wick di luar batas sebesar <= ini (x ATR acuan) dengan close di dalam memperluas batas; lebih dari itu = probe.
  final double edgeStabilityAtr;

  /// Bukti tambahan (bukan syarat): EQH/EQL terkonfirmasi dalam jarak ini (x ATR acuan) dari batas.
  final double eqBonusAtr;

  /// Range patah bila close tetap di luar sampai candle ke-[sweepSlowMax] sesudah candle breach pertama (selaras SmcParams.sweepSlowMax).
  /// Close kembali ke dalam lebih cepat = bukan invalidasi (kandidat sweep).
  final int sweepSlowMax;

  // ---- TAMBAHAN Tahap 1 (di luar tabel dokumen; diakui sebagai parameter awal penelitian, dibekukan bersama D4) ----
  /// Penyaring tren: |close akhir - close awal| / lebar <= driftMax.
  final double driftMax;

  /// Penyaring sideways: jumlah penyeberangan garis tengah oleh close minimal ini.
  final int minMidCross;

  /// Umur maksimum range (candle) sebelum dinyatakan basi (INVALIDATED, alasan 'stale').
  final int maxBars;

  /// Batas waktu DEVELOPING: range yang belum CONFIRMED dalam [developMaxBars] candle sejak terdeteksi dilepas (INVALIDATED, alasan
  /// 'unconfirmed') agar tidak memblokir deteksi range berikutnya. Dipilih a priori = 2 x minBars; tidak dituning dari hasil uji.
  final int developMaxBars;

  Map<String, Object> toMap() => {
        'version': version,
        'minBars': minBars,
        'widthAtrMin': widthAtrMin,
        'widthAtrMax': widthAtrMax,
        'touchTolAtr': touchTolAtr,
        'minTouches': minTouches,
        'minTouchGap': minTouchGap,
        'closeBufAtr': closeBufAtr,
        'compression': compression,
        'baseBars': baseBars,
        'edgeStabilityAtr': edgeStabilityAtr,
        'eqBonusAtr': eqBonusAtr,
        'sweepSlowMax': sweepSlowMax,
        'driftMax': driftMax,
        'minMidCross': minMidCross,
        'maxBars': maxBars,
        'developMaxBars': developMaxBars,
      };

  /// Sidik konfigurasi deterministik (untuk dicatat bersama hasil riset/log).
  String get fingerprint => toMap().entries.map((e) => '${e.key}=${e.value}').join(';');

  /// Daftar pelanggaran batas wajar (kosong = valid).
  List<String> validate() {
    final e = <String>[];
    if (minBars < 5) e.add('minBars < 5');
    if (baseBars < 10) e.add('baseBars < 10');
    if (!(widthAtrMin > 0 && widthAtrMax > widthAtrMin)) e.add('widthAtrMin/Max tidak valid');
    if (minTouches < 1) e.add('minTouches < 1');
    if (minTouchGap < 1) e.add('minTouchGap < 1');
    if (sweepSlowMax < 1) e.add('sweepSlowMax < 1');
    if (maxBars < minBars) e.add('maxBars < minBars');
    if (developMaxBars < 1) e.add('developMaxBars < 1');
    if (!(compression > 0)) e.add('compression <= 0');
    if (!(driftMax > 0)) e.add('driftMax <= 0');
    return e;
  }
}
