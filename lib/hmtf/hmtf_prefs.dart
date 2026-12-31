// Hybrid MTF: preferensi sendiri (kunci 'hmtf_*'). Toggle ON/OFF diingat bersama pilihan indikator grafik lain (lib/chart_prefs.dart, atas permintaan pengguna); default pertama kali tetap OFF.
import 'package:shared_preferences/shared_preferences.dart';
import 'hmtf_types.dart';

class HmtfPrefs {
  static Future<(HmtfPreset, HmtfParams)> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      const d = HmtfParams();
      final params = HmtfParams(
          sweepWin: (p.getInt('hmtf_sweep_win') ?? d.sweepWin).clamp(3, 80),
          slBufAtr: (p.getDouble('hmtf_sl_buf') ?? d.slBufAtr).clamp(0.0, 3.0).toDouble(),
          expireCandles: p.getInt('hmtf_expire')?.clamp(3, 200),
          minRr: (p.getDouble('hmtf_min_rr') ?? d.minRr).clamp(0.5, 5.0).toDouble());
      return (hmtfPresetById(p.getString('hmtf_preset')), params);
    } catch (_) {
      return (hmtfPreset1, const HmtfParams());
    }
  }

  static Future<void> savePreset(HmtfPreset pr) async {
    try {
      (await SharedPreferences.getInstance()).setString('hmtf_preset', pr.id);
    } catch (_) {}
  }

  static Future<void> saveParams(HmtfParams pa) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('hmtf_sweep_win', pa.sweepWin);
      await p.setDouble('hmtf_sl_buf', pa.slBufAtr);
      await p.setInt('hmtf_expire', pa.expire);
      await p.setDouble('hmtf_min_rr', pa.minRr);
    } catch (_) {}
  }
}
