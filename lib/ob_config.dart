/// Konfigurasi OB Strength. SEMUA angka adalah KONFIGURASI AWAL, belum divalidasi, dan bukan angka optimal.
/// OB STRENGTH SCORE = skor karakteristik OB. Bukan probabilitas keberhasilan transaksi.
class ObConfig {
  // bobot faktor (jumlah 100)
  static double wStruct = 25, wDisp = 20, wFresh = 20, wMom = 10, wHtf = 15, wFib = 10;

  // kategori
  static double highMin = 70; // skor >= ini (dan syarat lain) = HIGH
  static double highExit = 60; // hysteresis: OB yang sudah HIGH tetap HIGH selama skor >= ini
  static double mediumMin = 45;
  static double minCoverage = 60; // cakupan data minimal (%) untuk HIGH
  /// Momentum minimum agar OB boleh HIGH: porsi candle sesudah break (maks. momentumCandles) yang searah DAN bertahan di luar zona.
  /// 0,6 = dari 3 candle minimal 2; dari 2 candle (data minimum) keduanya. Momentum belum tersedia = tidak boleh HIGH.
  static double momentumMinEarned = 0.6;

  // Fibonacci
  static bool fibConventionVerified = false; // tetap false sampai Anda memverifikasi konvensi terhadap video
  static bool fibAllowContinuation = false; // OB BOS dengan hubungan lanjutan: OFF
  static int anchorProvisionalCandles = 3; // ujung anchor lebih muda dari ini = PROVISIONAL
  static double gateTolAtr = 0.1; // toleransi G2 (DB) dan G3 dalam ATR

  // ENTRY CONFIRMED
  static int confirmMaxAgeMinutes = 45; // konfirmasi (dari close candle tindak lanjut) lebih tua dari ini tidak dikirim sebagai C
  static int confirmMaxCandles = 24; // kedaluwarsa: candle TF entry sejak sentuhan zona
  static int momentumCandles = 3; // jumlah candle sesudah break yang dinilai untuk faktor momentum

  // notifikasi
  static int timeoutMs = 8000; // batas waktu satu pemeriksaan ObAlert.check
  static int dedupTtlHours = 720; // 30 hari: lebih panjang dari umur OB (obMaxAge 300 candle) pada TF yang dipakai
  static int maxRecords = 300; // batas normal; bersifat lunak untuk OB aktif (lihat activeGraceHours)
  /// Catatan yang disegarkan dalam rentang ini dianggap OB aktif (pemindaian menyegarkan tiap dedupTouchHours): tidak dihapus oleh batas jumlah.
  static int activeGraceHours = 72;
  static int dedupTouchHours = 6; // catatan OB aktif diperbarui (waktu terakhir terlihat) bila lebih tua dari ini
  static int cacheMaxEntries = 16; // batas cache hasil SMC dan cache TF entry (hapus yang paling lama tidak dipakai)
  static int entryCacheSec = 30; // cache candle TF entry
  static int entryMaxCandles = 300; // evaluasi TF entry maksimal sekian candle terakhir
  static int idxCloseHour = 16, idxCloseMinute = 15; // candle harian/mingguan IDX dianggap selesai sesudah jam ini (WIB, UTC+7)
}
