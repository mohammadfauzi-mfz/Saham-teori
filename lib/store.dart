import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class Fund {
  double? per, pbv, roe, der, dy, growth;
  Fund({this.per, this.pbv, this.roe, this.der, this.dy, this.growth});
  Map<String, dynamic> toJson() =>
      {'per': per, 'pbv': pbv, 'roe': roe, 'der': der, 'dy': dy, 'growth': growth};
  factory Fund.fromJson(Map<String, dynamic> j) {
    double? g(String k) => (j[k] as num?)?.toDouble();
    return Fund(
        per: g('per'), pbv: g('pbv'), roe: g('roe'), der: g('der'), dy: g('dy'), growth: g('growth'));
  }
}

class Holding {
  final String code;
  final int lots;
  final double avg;
  Holding(this.code, this.lots, this.avg);
  Map<String, dynamic> toJson() => {'code': code, 'lots': lots, 'avg': avg};
  factory Holding.fromJson(Map<String, dynamic> j) =>
      Holding(j['code'] as String, (j['lots'] as num).toInt(), (j['avg'] as num).toDouble());
}

class Alert {
  final String code;
  final double price;
  final bool above;
  Alert(this.code, this.price, this.above);
  Map<String, dynamic> toJson() => {'code': code, 'price': price, 'above': above};
  factory Alert.fromJson(Map<String, dynamic> j) =>
      Alert(j['code'] as String, (j['price'] as num).toDouble(), j['above'] as bool);
}

class Settings {
  static String zoneMode = 'tf'; // metode zona: 'tf' = TF analisis, 'htf' = TF zona sesuai gaya trading
  static String style = ''; // gaya trading: '' bebas, 'swing', 'intraday', 'scalp'
  static String tradeApp = ''; // nama paket aplikasi trading untuk pintasan di indikator melayang
  static int ovStep = 3; // ukuran jendela melayang (indeks ovWidths)
  static String fxSource = 'deriv'; // 'deriv' (spot, mirip MT5) | 'biquote' (feed MT5, riwayat pendek) | 'yahoo' (futures, tertunda)
  static double swing = 0.05, stopAtr = 1.0, zoneAtr = 0.5, riskPct = 1.0, capital = 10000000, capitalUsd = 1000, spread = 0;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    try {
      await p.reload(); // isolate latar belakang menyimpan salinan lama; pastikan pengaturan terbaru terbaca
    } catch (_) {}
    swing = p.getDouble('s_swing') ?? swing;
    stopAtr = p.getDouble('s_stop') ?? stopAtr;
    zoneAtr = p.getDouble('s_zone') ?? zoneAtr;
    riskPct = p.getDouble('s_risk') ?? riskPct;
    capital = p.getDouble('s_cap') ?? capital;
    capitalUsd = p.getDouble('s_capusd') ?? capitalUsd;
    final ov2 = p.getInt('s_ovstep2');
    final ov1 = p.getInt('s_ovstep'); // versi lama (tanpa "Titik"): geser +1
    ovStep = ov2 ?? (ov1 != null ? ov1 + 1 : ovStep);
    spread = p.getDouble('s_spread') ?? spread;
    fxSource = p.getString('s_fxsrc') ?? fxSource;
    tradeApp = p.getString('s_tapp') ?? tradeApp;
    style = p.getString('s_style') ?? style;
    zoneMode = p.getString('s_zmode') ?? zoneMode;
    try {
      pxOff = {for (final e in (jsonDecode(p.getString('px_off') ?? '{}') as Map).entries) e.key as String: (e.value as num).toDouble()};
    } catch (_) {}
  }

  /// Selisih harga broker − sumber data per instrumen (diisi lewat "Selaraskan dengan broker").
  static Map<String, double> pxOff = {};

  static Future<void> setOffset(String code, double v) async {
    if (v == 0) {
      pxOff.remove(code);
    } else {
      pxOff[code] = v;
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('px_off', jsonEncode(pxOff));
  }

  static Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('s_swing', swing);
    await p.setDouble('s_stop', stopAtr);
    await p.setDouble('s_zone', zoneAtr);
    await p.setDouble('s_risk', riskPct);
    await p.setDouble('s_cap', capital);
    await p.setDouble('s_capusd', capitalUsd);
    await p.setInt('s_ovstep2', ovStep);
    await p.setDouble('s_spread', spread);
    await p.setString('s_fxsrc', fxSource);
    await p.setString('s_tapp', tradeApp);
    await p.setString('s_style', style);
    await p.setString('s_zmode', zoneMode);
  }
}

class Store {
  static Future<List<String>> watch() async {
    final p = await SharedPreferences.getInstance();
    return List<String>.from(p.getStringList('watch') ?? <String>[]);
  }

  static Future<void> setWatch(List<String> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('watch', l);
  }

  static Future<Fund> fund(String code) async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('fund_$code');
    if (s == null) return Fund();
    return Fund.fromJson(jsonDecode(s) as Map<String, dynamic>);
  }

  static Future<void> setFund(String code, Fund f) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('fund_$code', jsonEncode(f.toJson()));
  }

  static Future<List<Holding>> holdings() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('holdings');
    if (s == null) return <Holding>[];
    return (jsonDecode(s) as List)
        .map((e) => Holding.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> setHoldings(List<Holding> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('holdings', jsonEncode(l.map((e) => e.toJson()).toList()));
  }

  static Future<List<Alert>> alerts() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('alerts');
    if (s == null) return <Alert>[];
    return (jsonDecode(s) as List)
        .map((e) => Alert.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> setAlerts(List<Alert> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('alerts', jsonEncode(l.map((e) => e.toJson()).toList()));
  }

  // ---- Notifikasi target portofolio ----
  static Future<bool> notifOn() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('n_on') ?? false;
  }

  static Future<double> notifTarget() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getDouble('n_target') ?? 10.0;
  }

  static Future<bool> notifFired() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool('n_fired') ?? false;
  }

  static Future<void> setNotif({bool? on, double? target, bool? fired}) async {
    final p = await SharedPreferences.getInstance();
    if (on != null) await p.setBool('n_on', on);
    if (target != null) await p.setDouble('n_target', target);
    if (fired != null) await p.setBool('n_fired', fired);
  }
}
