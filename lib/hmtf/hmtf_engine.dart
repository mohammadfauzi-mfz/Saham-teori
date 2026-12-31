// Hybrid MTF Engine: fungsi MURNI (tanpa jaringan/penyimpanan). Membaca hasil analyzeSmc pada tiga timeframe preset dan
// menghubungkan: Bias HTF → Sweep → BOS → FVG → OB (TF setup) → Retest → CHoCH (TF entry) → Entry Confirmed.
// TIDAK menduplikasi algoritma SMC, tidak memanggil Smc.setup/decide/skor, tidak mengubah apa pun pada mesin existing.
// Aturan anti look-ahead: semua candle masukan adalah candle SELESAI (closedOnly); setiap event membawa knownT = penutupan candle-nya;
// bias dinilai pada knownT setup (point-in-time), bukan pada keadaan terbaru.
import '../data.dart';
import '../ob_strength.dart' show obBreakOf;
import '../smc.dart';
import 'hmtf_levels.dart';
import 'hmtf_types.dart';

class HmtfInput {
  final String code;
  final HmtfPreset preset;
  final HmtfParams params;
  final List<Candle> biasD, setupD, entryD; // candle SELESAI; indeks Smc merujuk ke daftar yang sama
  final Smc? biasS, setupS, entryS;
  /// TF milik preset yang pembaruan terakhirnya GAGAL (data lama tertahan). Bukan "belum ada candle baru": itu kondisi normal.
  final List<String> staleTfs;
  const HmtfInput(this.code, this.preset, this.params, this.biasD, this.setupD, this.entryD, this.biasS, this.setupS, this.entryS, {this.staleTfs = const []});
}

final _far = DateTime.utc(9999);

int _ms(DateTime t) => t.toUtc().millisecondsSinceEpoch;
String _bs(bool bull) => bull ? 'B' : 'S';

/// Arah struktur TF [tf] pada waktu [knownT]: hanya break yang candle-nya SUDAH close pada [knownT]. Mengembalikan (arah, break terakhir).
(int, SmcBreak?) hmtfTrendAt(Smc s, List<Candle> d, String tf, DateTime knownT) {
  var tr = 0;
  SmcBreak? last;
  final dur = ivDur(tf);
  for (final b in s.allBreaks) {
    if (b.to >= d.length) continue;
    if (d[b.to].t.add(dur).isAfter(knownT)) break;
    tr = b.bull ? 1 : -1;
    last = b;
  }
  return (tr, last);
}

HmtfEvent _brkEvent(String tf, List<Candle> d, SmcBreak b, String? parent, HmtfEventKind kind, String label) {
  final c = d[b.to];
  return HmtfEvent('BRK:$tf:${_ms(c.t)}:${_bs(b.bull)}', parent, kind, tf, c.t, c.t.add(ivDur(tf)), b.bull, label,
      price: b.p, t0: b.from >= 0 && b.from < d.length ? d[b.from].t : null);
}

HmtfResult _wait(HmtfInput i, HmtfState s, String why, {int bias = 0, HmtfEvent? be, List<String> stale = const []}) =>
    HmtfResult(i.preset, i.params, s, why, bias, be, null, const [], staleTfs: stale, code: i.code);

HmtfResult hmtfAnalyze(HmtfInput i) {
  final p = i.preset;
  final miss = <String>[
    if (i.biasS == null || i.biasD.isEmpty) 'bias ${tfLabelH(p.biasTf)}',
    if (i.setupS == null || i.setupD.isEmpty) 'setup ${tfLabelH(p.setupTf)}',
    if (i.entryS == null || i.entryD.isEmpty) 'entry ${tfLabelH(p.entryTf)}',
  ];
  if (miss.isNotEmpty) return _wait(i, HmtfState.waitingData, 'Data belum lengkap: ${miss.join(', ')}. Tidak ada entry tanpa data.', stale: i.staleTfs);
  // Stale = kondisi yang dikenali engine: satu TF tertahan membuat SELURUH rantai menunggu. Data lama tidak boleh dikombinasikan dengan
  // data baru TF lain (tidak ada setup baru, retest, CHoCH, maupun ENTRY CONFIRMED) sampai semua TF valid dan sinkron kembali.
  if (i.staleTfs.isNotEmpty) {
    return _wait(i, HmtfState.waitingData,
        'Data ${i.staleTfs.map(tfLabelH).join(', ')} tertahan (pembaruan gagal). Analisis ditunda sampai semua TF valid dan sinkron; tidak ada setup, retest, atau entry baru.',
        stale: i.staleTfs);
  }

  final bs = i.biasS!, ss = i.setupS!;
  // ---- 1. Bias HTF (struktur terkonfirmasi, candle selesai)
  final (bias, bBrk) = hmtfTrendAt(bs, i.biasD, p.biasTf, _far);
  HmtfEvent? biasEv;
  if (bBrk != null) {
    final c = i.biasD[bBrk.to];
    biasEv = HmtfEvent('BIAS:${p.biasTf}:${_ms(c.t)}:${_bs(bBrk.bull)}', null, HmtfEventKind.bias, p.biasTf, c.t, c.t.add(ivDur(p.biasTf)), bBrk.bull,
        '${bBrk.typeName} ${tfLabelH(p.biasTf)}', price: bBrk.p);
  }
  if (bias == 0) return _wait(i, HmtfState.waitingSetup, 'Bias ${tfLabelH(p.biasTf)} belum jelas (belum ada BOS/CHoCH terkonfirmasi).');

  // ---- 2. Setup MTF: Sweep → BOS → FVG → OB
  final sd = i.setupD;
  final sdur = ivDur(p.setupTf);
  final seen = <int>{};
  final zones = <SmcZone>[
    for (final z in [...ss.obs, ...ss.hist])
      if (z.kind == 'OB' && z.from >= 0 && z.brk < sd.length && seen.add(z.from * 2 + (z.bull ? 1 : 0))) z
  ];
  var nSide = 0, nNoBrk = 0, nNoSweep = 0, nNoFvg = 0, nBias = 0;
  final built = <_Cand>[];
  for (final z in zones) {
    final b = obBreakOf(ss, z);
    if (z.bull == (bias == 1)) nSide++;
    if (b == null || b.kind == BreakKind.init) {
      if (z.bull == (bias == 1)) nNoBrk++;
      continue;
    }
    // Sweep searah reversal, terkonfirmasi sebelum/saat BOS, dalam sweepWin candle sebelum BOS
    LiqEvent? sw;
    for (final e in ss.liqEvents) {
      if (!e.isSweep || e.reversalBull != z.bull) continue;
      if (e.confirmedAt > b.to || e.eventIdx < b.to - i.params.sweepWin) continue;
      if (sw == null || e.confirmedAt > sw.confirmedAt) sw = e;
    }
    // FVG searah yang candle tengahnya berada di dalam LEG IMPULS (OB → candle BOS) = FVG milik impuls yang sama
    SmcZone? fv;
    for (final g in ss.hist) {
      if (g.kind != 'FVG' || g.bull != z.bull || g.brk >= sd.length) continue;
      if (g.from < z.from + 1 || g.from > b.to || g.brk > b.to + 1) continue;
      if (fv == null || g.from < fv.from) fv = g;
    }
    if (sw == null) {
      if (z.bull == (bias == 1)) nNoSweep++;
      continue;
    }
    if (fv == null) {
      if (z.bull == (bias == 1)) nNoFvg++;
      continue;
    }
    final readyIdx = [sw.confirmedAt, b.to, fv.brk, z.brk].reduce((a, c) => a > c ? a : c);
    if (readyIdx >= sd.length) continue;
    final readyT = sd[readyIdx].t.add(sdur);
    final (btr, _) = hmtfTrendAt(bs, i.biasD, p.biasTf, readyT);
    if (btr != (z.bull ? 1 : -1)) {
      if (z.bull == (bias == 1)) nBias++;
      continue; // bias HTF PADA WAKTU setup siap tidak searah
    }
    built.add(_Cand(z, b, sw, fv, readyIdx, readyT, btr));
  }
  built.sort((a, c) => c.readyIdx.compareTo(a.readyIdx));

  // ---- 3-4. Retest + CHoCH TF entry per setup
  final setups = <HmtfSetup>[];
  for (final c in built.take(12)) {
    setups.add(_life(i, c, bias));
  }
  final hist = <HmtfEvent>[
    for (final b in bs.allBreaks.where((b) => b.to < i.biasD.length).toList().reversed.take(3).toList().reversed)
      _brkEvent(p.biasTf, i.biasD, b, null, HmtfEventKind.bias, '${b.typeName} ${tfLabelH(p.biasTf)}')
  ];
  HmtfSetup? active;
  for (final s in setups) {
    if (!s.terminal) {
      active = s;
      break;
    }
  }
  active ??= setups.isEmpty ? null : setups.first;
  if (active == null) {
    final why = StringBuffer('Bias ${tfLabelH(p.biasTf)} ${bias == 1 ? 'Bullish' : 'Bearish'}; belum ada rantai Sweep → BOS → FVG → OB yang lengkap.');
    if (nSide > 0) {
      why.write(' Dari $nSide OB searah:');
      if (nNoBrk > 0) why.write(' $nNoBrk tanpa BOS/CHoCH pembentuk,');
      if (nNoSweep > 0) why.write(' $nNoSweep tanpa sweep searah (≤${i.params.sweepWin} candle sebelum BOS),');
      if (nNoFvg > 0) why.write(' $nNoFvg tanpa FVG dari impuls yang sama,');
      if (nBias > 0) why.write(' $nBias bias HTF belum searah saat setup siap,');
    } else {
      why.write(' Belum ada OB searah bias di ${tfLabelH(p.setupTf)}.');
    }
    return HmtfResult(p, i.params, HmtfState.waitingSetup, why.toString().replaceAll(RegExp(r',$'), '.'), bias, biasEv, null, const [], biasHist: hist, code: i.code);
  }
  return HmtfResult(p, i.params, active.state, active.reason, bias, biasEv, active, setups, biasHist: hist, code: i.code);
}

class _Cand {
  final SmcZone z;
  final SmcBreak b;
  final LiqEvent sw;
  final SmcZone fv;
  final int readyIdx;
  final DateTime readyT;
  final int biasAtReady;
  _Cand(this.z, this.b, this.sw, this.fv, this.readyIdx, this.readyT, this.biasAtReady);
}

/// Siklus hidup satu setup pada candle TF entry SESUDAH setup siap. Hanya candle selesai.
HmtfSetup _life(HmtfInput i, _Cand c, int curBias) {
  final p = i.preset, sd = i.setupD, ed = i.entryD, es = i.entryS!;
  final z = c.z, bull = z.bull, dir = bull ? 1 : -1;
  final sdur = ivDur(p.setupTf), edur = ivDur(p.entryTf);
  final biasDur = ivDur(p.biasTf);
  final dirS = _bs(bull);

  // ---- event rantai (ID berbasis waktu, parent eksplisit)
  final sweepEv = HmtfEvent(c.sw.id, null, HmtfEventKind.sweep, p.setupTf, c.sw.eventT, sd[c.sw.confirmedAt].t.add(sdur), bull, 'Sweep ${c.sw.high ? 'high' : 'low'} ${tfLabelH(p.setupTf)}',
      price: c.sw.level);
  final bosEv = _brkEvent(p.setupTf, sd, c.b, sweepEv.id, HmtfEventKind.bos, '${c.b.kind == BreakKind.choch ? 'CHoCH' : 'BOS'} ${tfLabelH(p.setupTf)}');
  final fvgEv = HmtfEvent('FVG:${p.setupTf}:${_ms(sd[c.fv.from].t)}:$dirS', bosEv.id, HmtfEventKind.fvg, p.setupTf, sd[c.fv.from].t, sd[c.fv.brk].t.add(sdur), bull,
      'FVG ${tfLabelH(p.setupTf)}', lo: c.fv.origLo ?? c.fv.lo, hi: c.fv.origHi ?? c.fv.hi);
  final obEv = HmtfEvent('OB:${p.setupTf}:${_ms(sd[z.from].t)}:$dirS', bosEv.id, HmtfEventKind.ob, p.setupTf, sd[z.from].t, sd[z.brk].t.add(sdur), bull, 'OB ${tfLabelH(p.setupTf)}',
      lo: z.lo, hi: z.hi);
  final bt = hmtfTrendAt(i.biasS!, i.biasD, p.biasTf, c.readyT).$2;
  final biasEv = bt == null
      ? HmtfEvent('BIAS:${p.biasTf}:0:$dirS', null, HmtfEventKind.bias, p.biasTf, c.readyT, c.readyT, bull, 'Bias ${tfLabelH(p.biasTf)}')
      : HmtfEvent('BIAS:${p.biasTf}:${_ms(i.biasD[bt.to].t)}:$dirS', null, HmtfEventKind.bias, p.biasTf, i.biasD[bt.to].t, i.biasD[bt.to].t.add(biasDur), bull,
          '${bt.typeName} ${tfLabelH(p.biasTf)}', price: bt.p);
  final id = 'HMTF:${i.code}:${p.id}:${_ms(sd[z.from].t)}:$dirS';

  HmtfSetup mk(HmtfState s, String why, {HmtfEvent? retest, HmtfEvent? choch, bool strong = false, int? chochIdx, DateTime? invT, String? invWhy}) {
    HmtfLevel? en, sl, t1, t2;
    double? rr;
    var note = '';
    if (s == HmtfState.entryConfirmed && chochIdx != null) {
      final lv = hmtfLevels(HmtfLevelInput(bull: bull, preset: p, params: i.params, obLo: z.lo, obHi: z.hi, sweepExtreme: c.sw.extreme, sweepT: sweepEv.t,
          entryD: ed, chochIdx: chochIdx, biasS: i.biasS!, setupS: i.setupS!, entryS: es));
      en = lv.entry;
      sl = lv.sl;
      t1 = lv.tp1;
      t2 = lv.tp2;
      rr = lv.rr;
      note = lv.note;
    }
    HmtfPlan? plan;
    if ((s == HmtfState.waitingRetest || s == HmtfState.waitingChoch || s == HmtfState.invalidated || s == HmtfState.expired) && chochIdx == null && ed.isNotEmpty) {
      // INVALID/EXPIRED: rencana tetap ditampilkan sebagai referensi, ditandai DIBATALKAN (lihat overlay/panel)
      // pratinjau: referensi entry = sisi dekat OB; SL/TP dengan aturan level yang sama (tidak mengubah aturan entry terkonfirmasi)
      final lv = hmtfLevels(HmtfLevelInput(bull: bull, preset: p, params: i.params, obLo: z.lo, obHi: z.hi, sweepExtreme: c.sw.extreme, sweepT: sweepEv.t,
          entryD: ed, chochIdx: ed.length - 1, biasS: i.biasS!, setupS: i.setupS!, entryS: es, entryOverride: bull ? z.hi : z.lo));
      plan = HmtfPlan(z.lo, z.hi, lv.entry, lv.sl, lv.tp1, lv.tp2, lv.rr, lv.note);
    }
    return HmtfSetup(id, bull, biasEv, sweepEv, bosEv, fvgEv, obEv, c.readyT, s, why,
        retest: retest, choch: choch, strongMss: strong, entry: en, sl: sl, tp1: t1, tp2: t2, rr: rr, levelNote: note, invalidT: invT, invalidReason: invWhy, preview: plan);
  }

  // Bias HTF berbalik / OB melewati umur SEBELUM entry terkonfirmasi = invalid/kedaluwarsa. Sesudah ENTRY CONFIRMED riwayat konfirmasi
  // dipertahankan; kondisi tsb hanya menambah status lanjutan SETUP INVALIDATED (lihat bagian akhir).
  HmtfSetup? pre() {
    if (curBias != dir) return mk(HmtfState.invalidated, 'Bias ${tfLabelH(p.biasTf)} berbalik ke arah lawan setelah setup terbentuk.');
    if (z.status == ZStatus.expired) return mk(HmtfState.expired, 'OB melewati umur maksimum (${SmcParams.obMaxAge} candle ${tfLabelH(p.setupTf)}).');
    return null;
  }

  // waktu pertama bias TF berbalik melawan arah setup SESUDAH setup siap (null bila tidak berbalik)
  DateTime? biasFlipT() {
    for (final b in i.biasS!.allBreaks) {
      if (b.to >= i.biasD.length || b.bull == bull) continue;
      final kt = i.biasD[b.to].t.add(biasDur);
      if (kt.isAfter(c.readyT)) return kt;
    }
    return null;
  }

  // candle TF entry pertama yang DIBUKA pada/sesudah setup siap
  var first = -1;
  for (var k = 0; k < ed.length; k++) {
    if (!ed[k].t.isBefore(c.readyT)) {
      first = k;
      break;
    }
  }
  final n = ed.length;
  final range = '${_f(z.lo)}–${_f(z.hi)}';
  if (first < 0) return pre() ?? mk(HmtfState.waitingRetest, 'Setup siap; belum ada candle ${tfLabelH(p.entryTf)} selesai setelahnya. Menunggu retest OB $range.');

  var dead = n, touch = -1;
  for (var k = first; k < n; k++) {
    if (bull ? ed[k].c < z.lo : ed[k].c > z.hi) {
      dead = k;
      break;
    }
  }
  for (var k = first; k < n; k++) {
    if (ed[k].l <= z.hi && ed[k].h >= z.lo) {
      touch = k;
      break;
    }
  }
  if (dead < n && (touch < 0 || dead <= touch)) {
    return mk(HmtfState.invalidated, 'Harga close menembus sisi jauh OB ($range) sebelum retest: struktur setup batal.');
  }
  if (touch < 0) return pre() ?? mk(HmtfState.waitingRetest, 'Setup lengkap (Sweep → BOS → FVG → OB). Menunggu harga kembali ke OB $range (retest).');

  final retestEv = HmtfEvent('RTS:${p.entryTf}:${_ms(ed[touch].t)}:$dirS', obEv.id, HmtfEventKind.retest, p.entryTf, ed[touch].t, ed[touch].t.add(edur), bull, 'Retest ${tfLabelH(p.entryTf)}',
      lo: z.lo, hi: z.hi);

  // CHoCH searah SESUDAH retest (CHoCH sebelum retest tidak dihitung), close-confirmed, OB belum gugur
  SmcBreak? ch;
  for (final b in es.allBreaks) {
    if (b.kind != BreakKind.choch || b.bull != bull || b.to <= touch || b.to >= n) continue;
    if (dead < n && b.to >= dead) continue;
    if (ch == null || b.to < ch.to) ch = b;
  }
  if (ch == null) {
    if (dead < n) return mk(HmtfState.invalidated, 'OB ($range) gugur setelah retest sebelum ada CHoCH ${tfLabelH(p.entryTf)}.', retest: retestEv);
    if (n - 1 - touch > i.params.expire) {
      return mk(HmtfState.expired, 'Retest terjadi, tetapi CHoCH ${tfLabelH(p.entryTf)} tidak muncul dalam ${i.params.expire} candle.', retest: retestEv);
    }
    return pre() ?? mk(HmtfState.waitingChoch, 'Retest OB terjadi. Menunggu CHoCH ${bull ? 'bullish' : 'bearish'} ${tfLabelH(p.entryTf)} (close) setelah retest.', retest: retestEv);
  }
  final chEv = _brkEvent(p.entryTf, ed, ch, retestEv.id, HmtfEventKind.choch, 'CHoCH ${tfLabelH(p.entryTf)}');
  if (ch.to - touch > i.params.expire) {
    return mk(HmtfState.expired, 'CHoCH ${tfLabelH(p.entryTf)} muncul terlalu lama setelah retest (>${i.params.expire} candle).', retest: retestEv);
  }
  // ---- CHoCH terkonfirmasi. Bias berbalik SEBELUM/saat konfirmasi = bukan konfirmasi valid (aturan semula).
  final flipT = curBias != dir ? biasFlipT() : null;
  if (curBias != dir && (flipT == null || !flipT.isAfter(chEv.knownT))) {
    return mk(HmtfState.invalidated, 'Bias ${tfLabelH(p.biasTf)} berbalik ke arah lawan setelah setup terbentuk.', retest: retestEv);
  }
  // Konfirmasi sah. Kondisi lanjutan: OB ditembus (close) atau bias berbalik SESUDAH konfirmasi; yang lebih dulu dicatat.
  DateTime? invT;
  String? invWhy;
  if (dead < n) {
    invT = ed[dead].t.add(edur);
    invWhy = 'OB ($range) ditembus close ${tfLabelH(p.entryTf)} setelah konfirmasi.';
  }
  if (flipT != null && (invT == null || flipT.isBefore(invT))) {
    invT = flipT;
    invWhy = 'Bias ${tfLabelH(p.biasTf)} berbalik ke arah lawan setelah konfirmasi.';
  }
  final why = 'Seluruh syarat terpenuhi: Sweep → BOS → FVG → OB → Retest → CHoCH ${tfLabelH(p.entryTf)}${ch.isMss ? ' (MSS: displacement, konfirmasi lebih kuat)' : ''}.';
  return mk(HmtfState.entryConfirmed, invWhy == null ? why : '$why Kondisi lanjutan: SETUP INVALIDATED — $invWhy',
      retest: retestEv, choch: chEv, strong: ch.isMss, chochIdx: ch.to, invT: invT, invWhy: invWhy);
}

String _f(double v) => v >= 1000 ? v.toStringAsFixed(2) : v.toStringAsFixed(v >= 10 ? 2 : 4);
