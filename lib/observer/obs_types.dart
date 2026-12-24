// SMC Context Observer — tipe data. Modul OBSERVASI independen: tidak ada kode trading yang mengimpor folder ini.
import '../data.dart' show Candle;

/// Parameter eksperimen (bukan parameter engine). Tanda tangan [sig] ikut membentuk identitas catatan agar statistik tidak tercampur antar-parameter.
class ObsParams {
  final double bufM5; // buffer SL: kelipatan ATR(14) M5
  final double bufM15; // buffer SL: kelipatan ATR(14) M15
  final double rr; // TP referensi = entry ± rr × jarak SL (parameter eksperimen, bukan prediksi)
  final double lot; // lot hanya untuk menghitung nilai risiko USD referensi
  final int maxFill; // kedaluwarsa order limit (candle M5 sejak setup siap)
  final int maxHold; // batas waktu posisi simulasi (candle M5 sejak terisi)
  final int sweepWin; // sweep harus terjadi paling lama sekian candle M5 sebelum break
  final int cRetest; // Model C: retest harus terjadi dalam sekian candle M5
  final int activeWin; // jendela "aktif" untuk klasifikasi saat ini (candle M5)
  const ObsParams({this.bufM5 = 0.5, this.bufM15 = 0.0, this.rr = 2.0, this.lot = 0.01, this.maxFill = 48, this.maxHold = 144, this.sweepWin = 20, this.cRetest = 24, this.activeWin = 60});
  String get sig => 'b${bufM5}_${bufM15}_r${rr}_f${maxFill}_h${maxHold}_s${sweepWin}_c$cRetest';
  ObsParams copy({double? bufM5, double? bufM15, double? rr, double? lot}) =>
      ObsParams(bufM5: bufM5 ?? this.bufM5, bufM15: bufM15 ?? this.bufM15, rr: rr ?? this.rr, lot: lot ?? this.lot, maxFill: maxFill, maxHold: maxHold, sweepWin: sweepWin, cRetest: cRetest, activeWin: activeWin);
}

enum ObsClass { reversal, continuation, waiting, noSetup, invalidated }

String obsClassName(ObsClass c) => const {
      ObsClass.reversal: 'REVERSAL',
      ObsClass.continuation: 'CONTINUATION',
      ObsClass.waiting: 'WAITING',
      ObsClass.noSetup: 'NO SETUP',
      ObsClass.invalidated: 'INVALIDATED',
    }[c]!;

/// open = belum ada hasil (data belum cukup); noFill = order limit tidak terisi / zona gugur sebelum terisi (tidak dihitung statistik).
enum ObsOutcome { open, tp, sl, expired, noFill }

/// Data masukan: candle TERTUTUP per timeframe (M1 opsional).
class ObsData {
  final String code;
  final List<Candle> h1, m15, m5;
  final List<Candle>? m1;
  const ObsData(this.code, this.h1, this.m15, this.m5, {this.m1});
}

/// Hasil simulasi satu model (A/B/C) untuk satu setup. Murni penelitian: tidak ada order yang dikirim.
class ObsModelSim {
  final String model; // 'A' | 'B' | 'C'
  final double? entry, sl, tp, slDist, tpDist, rr, riskUsd;
  ObsOutcome outcome;
  double? r, mfe, mae; // R: hasil; MFE/MAE dalam kelipatan R
  DateTime? fillT, exitT;
  String note;
  ObsModelSim(this.model, {this.entry, this.sl, this.tp, this.slDist, this.tpDist, this.rr, this.riskUsd, this.outcome = ObsOutcome.open, this.r, this.mfe, this.mae, this.fillT, this.exitT, this.note = ''});
  bool get resolved => outcome == ObsOutcome.tp || outcome == ObsOutcome.sl || outcome == ObsOutcome.expired;
  Map<String, dynamic> toJson() => {
        'm': model,
        'en': entry,
        'sl': sl,
        'tp': tp,
        'sd': slDist,
        'td': tpDist,
        'rr': rr,
        'ru': riskUsd,
        'o': outcome.index,
        'r': r,
        'mfe': mfe,
        'mae': mae,
        'ft': fillT?.millisecondsSinceEpoch,
        'xt': exitT?.millisecondsSinceEpoch,
        'n': note,
      };
  static double? _d(dynamic v) => (v as num?)?.toDouble();
  static DateTime? _t(dynamic v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int, isUtc: true);
  factory ObsModelSim.fromJson(Map<String, dynamic> j) => ObsModelSim(j['m'] as String,
      entry: _d(j['en']), sl: _d(j['sl']), tp: _d(j['tp']), slDist: _d(j['sd']), tpDist: _d(j['td']), rr: _d(j['rr']), riskUsd: _d(j['ru']),
      outcome: ObsOutcome.values[j['o'] as int], r: _d(j['r']), mfe: _d(j['mfe']), mae: _d(j['mae']), fillT: _t(j['ft']), exitT: _t(j['xt']), note: (j['n'] as String?) ?? '');
}

/// Satu setup M5 yang teridentifikasi dari output engine (dibaca saja) + metrik kualitas yang dihitung Observer secara point-in-time.
class ObsSetup {
  final String id, code, psig;
  final String kind; // 'REVERSAL' | 'CONTINUATION'
  final bool bull;
  final DateTime obT, readyT; // waktu candle OB dan waktu setup SIAP (penutupan candle yang terakhir diperlukan)
  final int obIdx, brkIdx, readyIdx;
  final double obLo, obHi, proximal, distal, mid;
  final double atr5, atr15;
  final String session;
  final String h1Trend, m15Trend; // 'Bullish' | 'Bearish' | 'Netral'
  // sweep
  final bool sweep;
  final String? liqId;
  final double? liqLevel, sweepExtreme, sweepDepth, sweepDepthAtr;
  final DateTime? sweepT;
  // break + displacement
  final String breakType; // BOS | MSS | CHoCH
  final double breakLevel, body, range, bodyAtr, rangeAtr;
  final DateTime breakT;
  // kualitas OB point-in-time pada saat siap
  final String obState; // Fresh | Mitigated | Invalid
  final int obAge, mitigations;
  final double penetrationPct;
  final String? poiId, poiKind;
  final double? poiOverlapPct;
  final List<ObsModelSim> models;
  ObsSetup(this.id, this.code, this.psig, this.kind, this.bull, this.obT, this.readyT, this.obIdx, this.brkIdx, this.readyIdx, this.obLo, this.obHi, this.proximal, this.distal, this.mid,
      this.atr5, this.atr15, this.session, this.h1Trend, this.m15Trend, this.sweep, this.liqId, this.liqLevel, this.sweepExtreme, this.sweepDepth, this.sweepDepthAtr, this.sweepT,
      this.breakType, this.breakLevel, this.breakT, this.body, this.range, this.bodyAtr, this.rangeAtr, this.obState, this.obAge, this.mitigations, this.penetrationPct, this.poiId, this.poiKind,
      this.poiOverlapPct, this.models);

  ObsModelSim? model(String m) {
    for (final x in models) {
      if (x.model == m) return x;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'ps': psig,
        'k': kind,
        'bull': bull,
        'obT': obT.millisecondsSinceEpoch,
        'rT': readyT.millisecondsSinceEpoch,
        'oi': obIdx,
        'bi': brkIdx,
        'ri': readyIdx,
        'lo': obLo,
        'hi': obHi,
        'px': proximal,
        'ds': distal,
        'md': mid,
        'a5': atr5,
        'a15': atr15,
        'ses': session,
        'h1': h1Trend,
        'm15': m15Trend,
        'sw': sweep,
        'liq': liqId,
        'll': liqLevel,
        'sx': sweepExtreme,
        'sdp': sweepDepth,
        'sda': sweepDepthAtr,
        'st': sweepT?.millisecondsSinceEpoch,
        'bt': breakType,
        'bl': breakLevel,
        'bT': breakT.millisecondsSinceEpoch,
        'bd': body,
        'rg': range,
        'ba': bodyAtr,
        'ra': rangeAtr,
        'os': obState,
        'ag': obAge,
        'mt': mitigations,
        'pn': penetrationPct,
        'poi': poiId,
        'pk': poiKind,
        'po': poiOverlapPct,
        'models': [for (final m in models) m.toJson()],
      };
  static DateTime _t(int v) => DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
  static double? _d(dynamic v) => (v as num?)?.toDouble();
  factory ObsSetup.fromJson(Map<String, dynamic> j) => ObsSetup(
      j['id'] as String, j['code'] as String, j['ps'] as String, j['k'] as String, j['bull'] as bool, _t(j['obT'] as int), _t(j['rT'] as int), j['oi'] as int, j['bi'] as int, j['ri'] as int,
      _d(j['lo'])!, _d(j['hi'])!, _d(j['px'])!, _d(j['ds'])!, _d(j['md'])!, _d(j['a5'])!, _d(j['a15'])!, j['ses'] as String, j['h1'] as String, j['m15'] as String, j['sw'] as bool,
      j['liq'] as String?, _d(j['ll']), _d(j['sx']), _d(j['sdp']), _d(j['sda']), j['st'] == null ? null : _t(j['st'] as int), j['bt'] as String, _d(j['bl'])!, _t(j['bT'] as int),
      _d(j['bd'])!, _d(j['rg'])!, _d(j['ba'])!, _d(j['ra'])!, j['os'] as String, j['ag'] as int, j['mt'] as int, _d(j['pn'])!, j['poi'] as String?, j['pk'] as String?, _d(j['po']),
      [for (final m in (j['models'] as List)) ObsModelSim.fromJson(Map<String, dynamic>.from(m as Map))]);
}
