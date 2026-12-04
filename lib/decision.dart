import 'dart:ui' show Color;
import 'mtf.dart';
import 'session.dart';
import 'smc.dart';
import 'store.dart';

/// Keputusan akhir tunggal yang menggabungkan status setup, skor, sesi, batas rugi, dan dukungan indikator.
class Decision {
  final String label; // MASUK BUY | MASUK SELL | TUNGGU | JANGAN ENTRY
  final String why;
  final int level; // 2 = masuk, 1 = tunggu, 0 = jangan
  final List<String> cautions;
  Decision(this.label, this.why, this.level, [this.cautions = const []]);
  Color get color => level == 2 ? const Color(0xFF69F0AE) : (level == 1 ? const Color(0xFFFFC107) : const Color(0xFFFF5252));
}

/// [theory] = rasio dukungan indikator (0..1) untuk arah setup; null bila tidak diketahui.
Decision decide(SetupEval? e, SmcSetup? su, {FxSession? session, String? dayLimit, double? theory}) {
  if (dayLimit != null) return Decision('JANGAN ENTRY', 'Batas rugi harian tercapai: $dayLimit', 0);
  if (e == null || su == null) return Decision('JANGAN ENTRY', 'Belum ada setup SMC yang valid.', 0);
  final side = su.buy ? 'BUY' : 'SELL';
  final c = <String>[];
  if (theory != null && theory < 0.35) c.add('Indikator teori lemah untuk arah $side (${(theory * 100).round()}%).');
  final minRr = Settings.style == 'scalp' ? 1.2 : 1.5;
  if (su.rr < minRr) c.add('RR ke TP1 kecil (1:${su.rr.toStringAsFixed(1)}).');
  switch (e.status) {
    case 'PASAR TUTUP':
      return Decision('JANGAN ENTRY', 'Pasar sedang tutup; setup belum bisa dieksekusi.', 0);
    case 'TAHAN: BERITA':
      return Decision('JANGAN ENTRY', 'Ada berita besar dekat: tahan entry sampai volatilitas mereda.', 0);
    case 'BENTROK HTF':
      return Decision('JANGAN ENTRY', 'Setup $side melawan arah timeframe besar.', 0, c);
    case 'SIAP':
      if (session != null && session.penalty > 0) {
        return Decision('TUNGGU', 'Setup $side siap, tetapi sesi ${session.name} (${session.quality}) kurang andal. Tunggu sesi lebih ramai.', 1, c);
      }
      if (su.rr < minRr) {
        return Decision('TUNGGU', 'Setup $side siap tetapi RR ke TP1 hanya 1:${su.rr.toStringAsFixed(1)} (target terlalu dekat dibanding batas rugi; minimal 1:${minRr.toStringAsFixed(1)}).', 1, c);
      }
      if ((e.score ?? 0) < 55) {
        return Decision('TUNGGU', 'Setup $side siap tetapi skor ${e.score}/100 rendah.', 1, c);
      }
      return Decision('MASUK $side', 'Setup siap, skor ${e.score}/100. Entry ${su.entry.toStringAsFixed(2)} • SL ${su.sl.toStringAsFixed(2)} • TP1 ${su.tp1.toStringAsFixed(2)}. Pastikan ukuran lot sesuai risiko.', 2, c);
    case 'TUNGGU KONFIRMASI':
      return Decision('TUNGGU', 'Harga sudah di zona $side; tunggu MSS searah di timeframe kecil sebelum entry.', 1, c);
    case 'MENUNGGU ZONA':
      return Decision('TUNGGU', 'Belum di zona $side; tunggu harga ke zona (boleh pasang limit di entry) lalu tunggu konfirmasi.', 1, c);
    default:
      return Decision('JANGAN ENTRY', 'Tidak ada setup yang layak.', 0, c);
  }
}
