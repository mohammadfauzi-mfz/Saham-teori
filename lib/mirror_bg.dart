/// Keputusan murni (tanpa Flutter) untuk menjaga grafik melayang (Chart Mirror) tetap hidup saat aplikasi di background.
/// Dipisahkan dari analysis_page.dart agar bisa diuji tanpa UI. Tidak mengubah protokol Chart Mirror.

/// Timer auto-refresh halaman Analisis harus berjalan bila auto-refresh forex aktif DAN
/// (aplikasi di foreground ATAU Chart Mirror sedang terbuka). Selain itu perilaku lama: berhenti di background.
bool keepRefreshTimer({required bool autoOn, required bool fx, required bool resumed, required bool mirrorOn}) =>
    autoOn && fx && (resumed || mirrorOn);

/// Nilai bidang `act` pada heartbeat: apakah sumber data benar-benar masih memperbarui.
/// - auto-refresh mati: hanya "aktif" bila halaman di foreground (perilaku lama).
/// - auto-refresh hidup: timer harus ada DAN pembaruan terakhir [luMs] tidak lebih tua dari batas
///   (sama dengan batas receiver: max(30, 3*sec+10) detik). Belum ada pembaruan (null) = masih memulai.
bool mirrorSourceActive({required bool autoOn, required bool fx, required bool resumed, required bool timerOn, required int? luMs, required int nowMs, required int sec}) {
  if (!(autoOn && fx)) return resumed;
  if (!timerOn) return false;
  if (luMs == null) return true;
  final limit = (3 * sec + 10 > 30 ? 3 * sec + 10 : 30) * 1000;
  return nowMs - luMs <= limit;
}
