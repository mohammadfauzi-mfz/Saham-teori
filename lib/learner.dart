import 'package:shared_preferences/shared_preferences.dart';
import 'deriv.dart';
import 'position.dart';

class LStat {
  int n1 = 0, n0 = 0, w1 = 0, w0 = 0;
  double r1 = 0, r0 = 0;
  double get m1 => n1 == 0 ? 0 : r1 / n1;
  double get m0 => n0 == 0 ? 0 : r0 / n0;
  double get wr1 => n1 == 0 ? 0 : w1 / n1 * 100;
  double get wr0 => n0 == 0 ? 0 : w0 / n0 * 100;

  /// Penyesuaian skor (poin). Hanya bila kedua sisi punya ≥20 sampel; makin banyak data makin besar pengaruhnya.
  double get adj {
    if (n1 < Learner.minPerFeature || n0 < Learner.minPerFeature) return 0;
    final n = (n1 < n0 ? n1 : n0).toDouble();
    final v = (m1 - m0) * 20 * n / (n + 40);
    return v.clamp(-8.0, 8.0).toDouble();
  }
}

/// Belajar dari hasil nyata (uji maju): faktor mana yang benar-benar membuat setup lebih sering untung.
/// Bukan AI/ML: hanya statistik sederhana yang diperhalus (shrinkage) dan dibatasi agar tidak overfit.
class Learner {
  static const labels = {
    'int': 'Struktur internal searah',
    'maj': 'Struktur utama searah',
    'fresh': 'Zona segar',
    'pd': 'Zona discount/premium ideal',
    'sweep': 'Ada sweep likuiditas searah',
    'htf': 'Timeframe besar searah',
    'ema': 'EMA 50/200 searah',
    'rr3': 'RR ≥ 1:3',
    'ltf': 'CHoCH/MSS timeframe kecil',
    'zone': 'Harga sudah di zona',
    'kz': 'Jam ramai (London/NY)',
    'ifvg': 'Zona setup adalah IFVG',
    'invnew': 'IFVG baru terbentuk searah (pemicu)',
    'last': 'Zona setup = zona terbaru searah',
    'algo': 'Algo sign: tolak di 25–50% zona',
    'hrlr': 'Jalur ke TP1 penuh zona lawan (HRLR)',
  };
  static const minTotal = 100; // total setup selesai sebelum penyesuaian skor aktif
  static const minPerFeature = 20; // sampel minimum di kedua sisi sebelum bobot sebuah faktor diubah
  static Map<String, LStat>? _c;
  static int total = 0;
  static DateTime? _at;
  static bool? _on;

  static Future<bool> isOn() async {
    if (_on != null) return _on!;
    try {
      _on = (await SharedPreferences.getInstance()).getBool('learn_on') ?? true;
    } catch (_) {
      _on = true;
    }
    return _on!;
  }

  static Future<void> setOn(bool v) async {
    _on = v;
    try {
      await (await SharedPreferences.getInstance()).setBool('learn_on', v);
    } catch (_) {}
  }

  static Future<Map<String, LStat>> stats({bool force = false}) async {
    if (!force && _c != null && _at != null && DateTime.now().difference(_at!).inMinutes < 5) return _c!;
    final m = {for (final k in labels.keys) k: LStat()};
    var t = 0;
    try {
      for (final p in await Positions.all()) {
        if (!p.auto || p.feats.contains('z_all') || p.feats.contains('bf_all') || p.feats.contains('bb_all') || isDeriv(p.code) || p.feats.isEmpty || (p.status != 'TP1' && p.status != 'SL')) continue;
        t++;
        final r = p.closeR ?? 0;
        for (final k in labels.keys) {
          final s = m[k]!;
          if (p.feats.contains(k)) {
            s.n1++;
            s.r1 += r;
            if (r > 0) s.w1++;
          } else {
            s.n0++;
            s.r0 += r;
            if (r > 0) s.w0++;
          }
        }
      }
    } catch (_) {}
    total = t;
    _c = m;
    _at = DateTime.now();
    return m;
  }

  /// Total penyesuaian skor untuk kombinasi faktor [feats] (maks ±15), 0 bila belajar mati/data kurang.
  static Future<double> adjust(List<String> feats) async {
    if (!await isOn()) return 0;
    final m = await stats();
    if (total < minTotal) return 0;
    var a = 0.0;
    for (final k in feats) {
      a += m[k]?.adj ?? 0;
    }
    return a.clamp(-15.0, 15.0).toDouble();
  }
}
