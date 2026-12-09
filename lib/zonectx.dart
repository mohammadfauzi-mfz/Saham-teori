import 'data.dart';
import 'mtf.dart';
import 'smc.dart';
import 'zonealert.dart';

/// Konteks sebuah zona Rekomendasi: apakah searah TF besar, sudah ada konfirmasi di TF kecil,
/// bertumpuk dengan zona SMC, masih segar, atau sudah gugur. Menutup kelemahan "zona tanpa syarat tambahan".
class ZoneCtx {
  final String? biasIv;
  final bool? htfOk; // true searah, false melawan, null netral/data kurang
  final bool? conf; // true = MSS searah sesudah menyentuh zona, false = belum, null = belum menyentuh zona
  final String confIv;
  final bool smc; // bertumpuk dengan zona SMC (FVG/OB/IFVG) searah
  final int visits; // berapa kali harga masuk zona (60 candle terakhir di TF zona)
  final bool dead; // harga sudah melewati SL zona
  ZoneCtx(this.biasIv, this.htfOk, this.conf, this.confIv, this.smc, this.visits, this.dead);

  bool get fresh => visits <= 1;

  /// Kalimat singkat untuk kartu dan notifikasi.
  String get text {
    if (dead) return 'Zona gugur: harga sudah melewati SL zona, jangan menunggu zona ini.';
    final p = <String>[];
    if (biasIv != null) {
      p.add(htfOk == null ? 'TF ${tfLabel(biasIv!)} netral' : (htfOk! ? 'Searah TF ${tfLabel(biasIv!)} ✓' : 'Melawan TF ${tfLabel(biasIv!)} ✗'));
    }
    p.add(conf == null ? 'Konfirmasi ${tfLabel(confIv)}: harga belum di zona' : (conf! ? 'Konfirmasi ${tfLabel(confIv)} ✓' : 'Konfirmasi ${tfLabel(confIv)}: belum'));
    p.add(smc ? 'Bertumpuk zona SMC ✓' : 'Tanpa zona SMC');
    p.add(fresh ? 'Zona segar ✓' : 'Sudah diuji $visits× (melemah)');
    return p.join(' • ');
  }

  /// Ringkas untuk indikator melayang: ✓/✗ searah TF besar, konfirmasi, bertumpuk SMC, berapa kali diuji.
  String get short {
    if (dead) return '⚠ zona gugur (lewat SL)';
    final p = <String>[];
    if (biasIv != null) p.add(htfOk == null ? '–TF ${tfLabel(biasIv!)}' : '${htfOk! ? '✓' : '✗'}TF ${tfLabel(biasIv!)}');
    p.add('konf ${conf == null ? '–' : (conf! ? '✓' : '✗')}');
    p.add('${smc ? '✓' : '✗'}SMC');
    p.add('diuji $visits×');
    return p.join(' · ');
  }

  /// Penanda singkat untuk isi notifikasi.
  String get tags {
    final p = <String>[];
    if (htfOk == true) p.add('searah TF besar');
    if (htfOk == false) p.add('⚠ melawan TF besar');
    if (conf == true) p.add('✔ konfirmasi ${tfLabel(confIv)}');
    if (smc) p.add('= zona SMC');
    return p.join(' • ');
  }

  /// Faktor untuk catatan Uji maju.
  List<String> feats(ZoneInfo z, bool htfMode) => [
        'z_all',
        htfMode ? 'z_htf' : 'z_tf',
        if (z.label == 'Kuat') 'z_kuat',
        if (htfOk == true) 'z_trend',
        if (htfOk == false) 'z_anti',
        if (conf == true) 'z_conf',
        if (smc) 'z_smc',
        if (fresh) 'z_fresh',
      ];
}

/// Awal kunjungan TERAKHIR harga ke zona dalam [look] candle terakhir (-1 bila tak ada kunjungan).
/// Konfirmasi (CHoCH searah) hanya dihitung sesudah kunjungan terakhir ini, bukan sesudah kunjungan lama yang sudah berlalu.
int zoneLastVisitStart(List<Candle> ed, ZoneInfo z, {int look = 30}) {
  final n = ed.length;
  bool inZ(int i) => ed[i].l <= z.hi && ed[i].h >= z.lo;
  var last = -1;
  for (var j = n - 1; j >= (n > look ? n - look : 0); j--) {
    if (inZ(j)) {
      last = j;
      break;
    }
  }
  if (last < 0) return -1;
  var s = last;
  while (s > 0 && inZ(s - 1) && s > (n > look ? n - look : 0)) {
    s--;
  }
  return s;
}

/// [zd] = candle TF zona (zona dihitung dari sini), [ed] = candle TF entry/analisis (konfirmasi dan SMC dari sini). Boleh sama.
Future<ZoneCtx> zoneContext(String code, String iv0, ZoneInfo z, List<Candle> zd, List<Candle> ed) async {
  final bias = biasIvFor(iv0);
  bool? htfOk;
  if (bias != null) {
    final h = await htfTrendFor(code, bias);
    final dir = z.buy ? 1 : -1;
    if (h != null && h.trend != 0) htfOk = h.trend == dir;
  }
  bool? conf;
  var smcOv = false;
  try {
    final j0 = zoneLastVisitStart(ed, z);
    if (j0 >= 0) {
      final s = analyzeSmc(ed, k: 2);
      conf = s != null && s.breaks.any((b) => b.choch && b.bull == z.buy && b.to >= j0);
    }
    final sm = analyzeSmc(ed, idx: !isForex(code));
    if (sm != null) {
      smcOv = [...sm.obs, ...sm.fvgs].any((q) => q.bull == z.buy && q.lo <= z.hi && q.hi >= z.lo);
    }
  } catch (_) {}
  var visits = 0;
  bool inZ(int i) => zd[i].l <= z.hi && zd[i].h >= z.lo;
  for (var i = zd.length > 60 ? zd.length - 60 : 1; i < zd.length; i++) {
    if (inZ(i) && !inZ(i - 1)) visits++;
  }
  final dead = z.buy ? z.price < z.stop : z.price > z.stop;
  return ZoneCtx(bias, htfOk, conf, iv0, smcOv, visits, dead);
}
