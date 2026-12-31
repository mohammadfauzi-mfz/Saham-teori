// Hybrid MTF: Entry / SL / TP berbasis STRUKTUR dengan dasar yang ditampilkan. Fungsi murni; tidak memakai Smc.setup,
// ObsParams, decision.dart, maupun angka RR bebas. Hanya dihitung setelah ENTRY CONFIRMED (CHoCH close-confirmed pasca-retest).
import '../data.dart';
import '../smc.dart';
import 'hmtf_types.dart';

class HmtfLevelInput {
  final bool bull;
  final HmtfPreset preset;
  final HmtfParams params;
  final double obLo, obHi;
  final double? sweepExtreme;
  final DateTime sweepT;
  final List<Candle> entryD;
  final int chochIdx;
  final Smc biasS, setupS, entryS;
  /// Hanya untuk PRATINJAU sebelum konfirmasi: harga referensi entry pengganti close CHoCH (null = perilaku ENTRY CONFIRMED).
  final double? entryOverride;
  const HmtfLevelInput(
      {required this.bull,
      required this.preset,
      required this.params,
      required this.obLo,
      required this.obHi,
      required this.sweepExtreme,
      required this.sweepT,
      required this.entryD,
      required this.chochIdx,
      required this.biasS,
      required this.setupS,
      required this.entryS,
      this.entryOverride});
}

class HmtfLevels {
  final HmtfLevel? entry, sl, tp1, tp2;
  final double? rr;
  final String note;
  const HmtfLevels(this.entry, this.sl, this.tp1, this.tp2, this.rr, this.note);
}

class _Tg {
  final double price;
  final String name, basis;
  const _Tg(this.price, this.name, this.basis);
}

String _f(double v) => v >= 1000 ? v.toStringAsFixed(2) : v.toStringAsFixed(v >= 10 ? 2 : 4);
String _hm(DateTime t) => '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

HmtfLevels hmtfLevels(HmtfLevelInput x) {
  final p = x.preset, bull = x.bull;
  final ent = x.entryD[x.chochIdx];
  final entry = x.entryOverride ?? ent.c;
  final atr = atrAtIndex(x.entryD, x.chochIdx);
  if (!(atr > 0)) return const HmtfLevels(null, null, null, null, null, 'ATR TF entry belum tersedia: level tidak dihitung.');
  // SL: di luar batas invalidasi struktur = sisi jauh OB, dan ekstrem sweep bila lebih jauh; ditambah buffer ATR TF entry (selalu > 0)
  final ex = x.sweepExtreme;
  final base = bull ? (ex != null && ex < x.obLo ? ex : x.obLo) : (ex != null && ex > x.obHi ? ex : x.obHi);
  final buf = (x.params.slBufAtr * atr) < 0.01 * atr ? 0.01 * atr : x.params.slBufAtr * atr;
  final slP = bull ? base - buf : base + buf;
  final basisSl = '${bull ? 'di bawah' : 'di atas'} ${ex != null && base == ex ? 'ekstrem sweep ${_f(ex)}' : 'sisi jauh OB ${_f(base)}'} (invalidasi struktur) '
      '${bull ? '−' : '+'} buffer ${x.params.slBufAtr}×ATR ${tfLabelH(p.entryTf)} (${_f(buf)})';
  final entryL = HmtfLevel('Entry', entry,
      x.entryOverride != null ? 'PRATINJAU: sisi dekat OB (${_f(entry)}); belum terkonfirmasi, bukan order' : 'close candle CHoCH ${tfLabelH(p.entryTf)} ${_hm(ent.t)} (referensi, bukan order)');
  final risk = (entry - slP).abs();
  if (bull ? entry <= slP : entry >= slP) {
    return HmtfLevels(entryL, null, null, null, null, 'Close CHoCH sudah melewati batas SL: SL/TP tidak ditampilkan.');
  }
  final slL = HmtfLevel('SL', slP, basisSl);
  // TP: target struktur/likuiditas belum tersapu searah (TF setup dan TF bias); terdekat yang memberi RR >= minRr
  final tgs = <_Tg>[];
  void add(Smc s, String tf) {
    final tl = tfLabelH(tf);
    for (final e in s.eqActive) {
      if (e.high == bull && (bull ? e.level > entry : e.level < entry)) {
        tgs.add(_Tg(e.level, bull ? 'EQH' : 'EQL', '${bull ? 'EQH' : 'EQL'} $tl (${e.count} titik, belum tersapu)'));
      }
    }
    for (final lv in s.lvls) {
      if (!lv.swept && lv.high == bull && (bull ? lv.p > entry : lv.p < entry)) {
        tgs.add(_Tg(lv.p, lv.tag, 'level ${lv.tag} $tl belum tersapu'));
      }
    }
    final r = bull ? s.rangeHi : s.rangeLo;
    if (r != null && (bull ? r > entry : r < entry)) tgs.add(_Tg(r, bull ? 'High range' : 'Low range', '${bull ? 'high' : 'low'} range struktur 100 candle $tl'));
  }

  add(x.setupS, p.setupTf);
  add(x.biasS, p.biasTf);
  tgs.sort((a, b) => (a.price - entry).abs().compareTo((b.price - entry).abs()));
  final far = [for (final g in tgs) if ((g.price - entry).abs() >= x.params.minRr * risk) g];
  if (far.isEmpty) {
    return HmtfLevels(entryL, slL, null, null, null, 'Belum ada target struktur/likuiditas searah dengan RR ≥ ${x.params.minRr}: TP tidak ditampilkan.');
  }
  final t1 = far.first;
  _Tg? t2;
  for (final g in far) {
    if ((g.price - entry).abs() > (t1.price - entry).abs() + 0.25 * atr) {
      t2 = g;
      break;
    }
  }
  final rr = (t1.price - entry).abs() / risk;
  return HmtfLevels(entryL, slL, HmtfLevel('TP1', t1.price, t1.basis), t2 == null ? null : HmtfLevel('TP2', t2.price, t2.basis), rr, '');
}
