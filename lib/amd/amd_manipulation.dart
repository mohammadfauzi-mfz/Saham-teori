import 'dart:math' as math;

import '../confluence.dart' show SweepGrade, SweepParams, SweepSignal, classifySweeps;
import '../data.dart' show Candle, ivDur;
import '../smc.dart' show LiqEvent, Smc, SmcBreak, SmcParams;
import 'amd_accumulation.dart';
import 'amd_params.dart';

/// AMD Tahap 2 - deteksi MANIPULATION (sweep batas range Accumulation). OBSERVASIONAL: fungsi murni; tidak mengubah SMC/Confluence,
/// tidak ada BUY/SELL, entry/SL/TP, notifikasi, skor, atau prediksi.
///
/// ADAPTER READ-ONLY. Tidak ada logika sweep baru: kejadian sweep = [LiqEvent] (SMC), klasifikasi displacement/CHoCH/MSS = [classifySweeps]
/// (Confluence). Yang ditambahkan AMD hanya (1) filter RELEVANSI terhadap batas range, (2) pemetaan ke status AMD, (3) kegagalan
/// berdasarkan hasil Accumulation (breakout), jendela, dan gap. Hanya satu duplikasi kecil: [_rejected] (di Confluence bersifat private).
///
/// Status (bukti terpisah; observasi BUKAN konfirmasi trading):
/// - SWEEP_DETECTED        : wick melewati level di batas range yang SUDAH CONFIRMED, close kembali ke dalam (fast/slow). Belum berarti reversal.
/// - REJECTION_OBSERVED    : candle penutup-kembali menolak level (wick/body, kriteria Confluence). Observasi saja.
/// - REVERSAL_POTENTIAL    : ada candle displacement searah reversal sesudah sweep, BELUM ada CHoCH/MSS. Dicatat bila belum terkonfirmasi.
/// - MANIPULATION_CONFIRMED: CHoCH/MSS searah reversal dalam jendela [AmdManipParams.confirmWindow]. Satu-satunya status "terkonfirmasi".
/// - SWEEP_FAILED          : alasan 'window' (jendela habis tanpa CHoCH/MSS), 'breakout' (range patah ke sisi yang disapu), 'invalidated'
///                           (sama, tetapi sebelumnya sudah terkonfirmasi), 'gap' (data tidak berurutan sebelum terkonfirmasi).
/// Bukti ditandai [AmdManipEvent.knownIdx] (candle saat bukti benar-benar tersedia). Status instance = event terakhir.
/// Status BUKAN tangga wajib: konfirmasi bisa datang tanpa REVERSAL_POTENTIAL (CHoCH tanpa displacement) dan SWEEP_DETECTED/
/// REJECTION_OBSERVED bisa pada candle yang sama (satu bukti candle, dua tingkat bukti).
///
/// Breakout (dari Accumulation Tahap 1, tanpa logika baru): range CONFIRMED berakhir 'breakout' = BREAKOUT_VALID (close bertahan di luar
/// batas+buffer sampai candle ke-sweepSlowMax). Bila sebelumnya ada sweep ke sisi yang sama, sweep itu SWEEP_FAILED('breakout')
/// = "sweep gagal berlanjut menjadi breakout"; [AmdBreakout.afterSweepId] menautkannya.
///
/// Kausalitas: hanya [LiqEvent] dengan confirmedAt <= asOf, break yang sudah diketahui pada asOf, dan candle <= asOf. [events]/[breaks] harus
/// berasal dari analisis SMC atas data yang sama dengan [d] (idealnya d[0..asOf]); fungsi ini tidak membaca candle sesudah asOf.
class AmdManipParams {
  /// Versi skema (naik bila arti parameter berubah).
  static const version = 'amd-m2';

  /// Level sweep dianggap "di batas range" bila jaraknya ke batas <= edgeTolAtr x ATR acuan range (a priori = AmdParams.eqBonusAtr).
  final double edgeTolAtr;

  /// Jendela (candle) menunggu CHoCH/MSS sejak sweep terkonfirmasi (a priori = SmcParams.sweepConfirmN).
  final int confirmWindow;

  const AmdManipParams({this.edgeTolAtr = 0.5, this.confirmWindow = 10});

  /// Sidik konfigurasi deterministik; memuat juga parameter SMC/Confluence yang dibaca (nilai statik yang dapat berubah).
  String get fingerprint => 'version=$version;edgeTolAtr=$edgeTolAtr;confirmWindow=$confirmWindow;'
      'smc.sweepSlowMax=${SmcParams.sweepSlowMax};smc.sweepLookback=${SmcParams.sweepLookback};smc.sweepConfirmN=${SmcParams.sweepConfirmN};'
      'smc.mssBodyAtr=${SmcParams.mssBodyAtr};smc.mssBodyRatio=${SmcParams.mssBodyRatio};'
      'sweep.rejWick=${SweepParams.rejWick};sweep.gapAtr=${SweepParams.gapAtr}';

  List<String> validate() {
    final e = <String>[];
    if (!(edgeTolAtr > 0)) e.add('edgeTolAtr <= 0');
    if (confirmWindow < 1) e.add('confirmWindow < 1');
    return e;
  }
}

enum AmdManipStatus { sweepDetected, rejectionObserved, reversalPotential, manipulationConfirmed, sweepFailed }

extension AmdManipStatusCode on AmdManipStatus {
  String get code => const {
        AmdManipStatus.sweepDetected: 'SWEEP_DETECTED',
        AmdManipStatus.rejectionObserved: 'REJECTION_OBSERVED',
        AmdManipStatus.reversalPotential: 'REVERSAL_POTENTIAL',
        AmdManipStatus.manipulationConfirmed: 'MANIPULATION_CONFIRMED',
        AmdManipStatus.sweepFailed: 'SWEEP_FAILED',
      }[this]!;
}

class AmdManipEvent {
  final String id; // '{manipId}:{STATUS}'
  final AmdManipStatus status;
  final int knownIdx; // candle saat bukti benar-benar tersedia
  final DateTime knownT; // waktu CLOSE candle itu
  const AmdManipEvent(this.id, this.status, this.knownIdx, this.knownT);
  Map<String, Object?> toMap() => {'id': id, 'status': status.code, 'knownIdx': knownIdx, 'knownT': knownT.toUtc().millisecondsSinceEpoch};
}

class AmdManip {
  final String id, rangeId, tf, liqId;
  final bool high; // true = sweep di atas range (reversal yang diamati: turun)
  final double level, edge, extreme, wickDepthAtr;
  final int eventIdx, confirmedIdx; // breach pertama; candle sweep terkonfirmasi (close kembali ke dalam)
  final String kind; // fast | slow
  final bool rejection;
  final int? dispIdx, breakIdx;
  final String grade; // SweepGrade pada asOf (choch dapat naik menjadi mss bila kriteria displacement baru diketahui)
  /// Tingkat AMD: false = CHoCH/MSS yang sama ([confirmId]) sudah dipakai sweep AMD sebelumnya (bukan bukti independen); [sharedWith] = id
  /// AmdManip primernya. Sweep tanpa konfirmasi: primary=true, sharedWith=null.
  bool primary;
  String? sharedWith;
  final String? failReason;
  /// ID event CHoCH/MSS yang mengonfirmasi (lihat [AmdConfirmation]); null bila belum terkonfirmasi.
  final String? confirmId;
  final List<AmdManipEvent> events;
  AmdManip(this.id, this.rangeId, this.tf, this.liqId, this.high, this.level, this.edge, this.extreme, this.wickDepthAtr, this.eventIdx,
      this.confirmedIdx, this.kind, this.rejection, this.dispIdx, this.breakIdx, this.grade, this.primary, this.sharedWith, this.failReason,
      this.confirmId, this.events);

  AmdManipStatus get status => events.last.status;
  bool get bullReversal => !high;
  bool get confirmed => events.any((e) => e.status == AmdManipStatus.manipulationConfirmed);
  bool get failed => status == AmdManipStatus.sweepFailed;

  Map<String, Object?> toMap() => {
        'id': id,
        'rangeId': rangeId,
        'tf': tf,
        'liqId': liqId,
        'high': high,
        'level': level,
        'edge': edge,
        'extreme': extreme,
        'wickDepthAtr': wickDepthAtr,
        'eventIdx': eventIdx,
        'confirmedIdx': confirmedIdx,
        'kind': kind,
        'rejection': rejection,
        'dispIdx': dispIdx,
        'breakIdx': breakIdx,
        'grade': grade,
        'primary': primary,
        'sharedWith': sharedWith,
        'failReason': failReason,
        'confirmId': confirmId,
        'status': status.code,
        'events': [for (final e in events) e.toMap()],
      };
}

/// SATU event CHoCH/MSS = SATU bukti, berapa pun sweep yang memakainya. ID = waktu candle break + arah (bukan indeks), jadi stabil.
/// Evaluasi statistik/backtest harus menghitung KONFIRMASI ini (bukan jumlah sweep terkonfirmasi) agar tidak terjadi penghitungan ganda.
class AmdConfirmation {
  final String id, tf;
  final bool bull; // arah reversal yang dikonfirmasi (true = naik)
  final int breakIdx; // candle penembus = saat bukti diketahui
  final DateTime knownT;
  final String grade; // 'choch' | 'mss' pada asOf (naik ke mss tidak mengubah id/waktu bukti)
  final List<String> sweepIds; // semua AmdManip yang memakai konfirmasi ini (urut eventIdx)
  final String primarySweepId; // sweep pertama = satu-satunya yang dihitung sebagai bukti independen
  const AmdConfirmation(this.id, this.tf, this.bull, this.breakIdx, this.knownT, this.grade, this.sweepIds, this.primarySweepId);
  int get independentCount => 1;
  Map<String, Object?> toMap() => {
        'id': id,
        'tf': tf,
        'bull': bull,
        'breakIdx': breakIdx,
        'knownT': knownT.toUtc().millisecondsSinceEpoch,
        'grade': grade,
        'sweepIds': sweepIds,
        'primarySweepId': primarySweepId,
      };
}

class AmdBreakout {
  final String id, rangeId, tf;
  final bool up; // true = keluar ke atas
  final int breachIdx, knownIdx; // close pertama di luar batas+buffer; candle saat range dinyatakan patah
  final DateTime knownT;
  final bool? withPriorMomentum; // searah gerak [baseBars] candle sebelum range (null = tidak ada gerak); deskriptif, bukan syarat
  final String? afterSweepId; // sweep di sisi yang sama yang gagal lalu menjadi breakout
  const AmdBreakout(this.id, this.rangeId, this.tf, this.up, this.breachIdx, this.knownIdx, this.knownT, this.withPriorMomentum, this.afterSweepId);
  Map<String, Object?> toMap() => {
        'id': id,
        'rangeId': rangeId,
        'tf': tf,
        'status': 'BREAKOUT_VALID',
        'up': up,
        'breachIdx': breachIdx,
        'knownIdx': knownIdx,
        'knownT': knownT.toUtc().millisecondsSinceEpoch,
        'withPriorMomentum': withPriorMomentum,
        'afterSweepId': afterSweepId,
      };
}

class AmdManipResult {
  final int asOf;
  final DateTime? asOfT;
  final List<AmdManip> manips; // urut eventIdx
  final List<AmdBreakout> breakouts; // urut breachIdx
  final List<AmdConfirmation> confirmations; // satu per event CHoCH/MSS yang memakai sweep AMD
  final String paramsFingerprint;
  const AmdManipResult(this.asOf, this.asOfT, this.manips, this.breakouts, this.confirmations, this.paramsFingerprint);
  /// Jumlah bukti konfirmasi INDEPENDEN (bukan jumlah sweep terkonfirmasi).
  int get independentConfirmations => confirmations.length;
  Map<String, Object?> toMap() => {
        'asOf': asOf,
        'asOfT': asOfT?.toUtc().millisecondsSinceEpoch,
        'manips': [for (final m in manips) m.toMap()],
        'breakouts': [for (final b in breakouts) b.toMap()],
        'confirmations': [for (final c in confirmations) c.toMap()],
        'params': paramsFingerprint,
      };
}

/// Salinan kriteria penolakan Confluence (`_rejected`, private): wick sisi yang disapu >= rejWick dari range candle penutup-kembali,
/// atau candle berlawanan dengan body >= 50% range.
bool _rejected(List<Candle> d, LiqEvent e) {
  final c = d[e.confirmedAt];
  final rg = c.h - c.l;
  if (!(rg > 0)) return false;
  final wick = e.high ? c.h - math.max(c.o, c.c) : math.min(c.o, c.c) - c.l;
  final opp = e.high ? c.c < c.o : c.c > c.o;
  return wick / rg >= SweepParams.rejWick || (opp && (c.c - c.o).abs() / rg >= 0.5);
}

class _Fail {
  final int idx;
  final String reason;
  const _Fail(this.idx, this.reason);
}

/// Deteksi Manipulation + Breakout atas hasil Accumulation [acc] (hasil `amdAccumulation` pada asOf yang sama).
/// [events] = Smc.liqEvents dan [breaks] = Smc.allBreaks dari analisis atas d (lihat [amdManipulationFromSmc]).
AmdManipResult amdManipulation(List<Candle> d,
    {required String tf,
    required AmdAccResult acc,
    required List<LiqEvent> events,
    required List<SmcBreak> breaks,
    AmdManipParams mp = const AmdManipParams(),
    AmdParams ap = const AmdParams()}) {
  final fp = '${mp.fingerprint}|${acc.paramsFingerprint}';
  if (d.isEmpty || acc.asOf < 0) return AmdManipResult(-1, null, const [], const [], const [], fp);
  final at = math.min(acc.asOf, d.length - 1);
  final dur = ivDur(tf);
  final w = mp.confirmWindow;
  DateTime kt(int i) => d[i].t.add(dur);

  final sweeps = [
    for (final e in events)
      if (e.isSweep && e.confirmedAt <= at && e.eventIdx >= 0) e
  ]..sort((a, b) {
      final c = a.eventIdx.compareTo(b.eventIdx);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final sigs = classifySweeps(d, sweeps, breaks, asOf: at, window: w);
  final sigById = <String, SweepSignal>{for (final s in sigs) s.id: s};
  final ranges = [...acc.ended, if (acc.active != null) acc.active!];

  bool? upOf(AmdRange r) {
    final b = r.breachIdx;
    if (b == null || b < 0 || b > at) return null;
    return d[b].c > r.hi;
  }

  final manips = <AmdManip>[];
  for (final e in sweeps) {
    final sg = sigById[e.id];
    if (sg == null) continue;
    // relevansi: range CONFIRMED (batas dibekukan) sudah ada SEBELUM breach; level di batas range; ekstrem benar-benar melewati batas
    AmdRange? r;
    for (final x in ranges) {
      final cf = x.confirmedIdx;
      if (cf == null || e.eventIdx <= cf || e.eventIdx > (x.endIdx ?? at)) continue;
      final edge = e.high ? x.hi : x.lo;
      if ((e.level - edge).abs() > mp.edgeTolAtr * x.atrRef) continue;
      if (!(e.high ? e.extreme > x.hi : e.extreme < x.lo)) continue;
      r = x;
      break;
    }
    if (r == null) continue;

    // gap pada jendela bukti: bukti sesudah gap tidak dipercaya
    final wEnd = math.min(at, e.confirmedAt + w);
    int? gapIdx;
    for (var j = e.eventIdx + 1; j <= wEnd; j++) {
      if (d[j].t.difference(d[j - 1].t) != dur) {
        gapIdx = j;
        break;
      }
    }
    if (gapIdx != null && gapIdx <= e.confirmedAt) continue; // sweep tak dapat diverifikasi
    final limit = gapIdx == null ? at : gapIdx - 1;

    final id = 'AMD:MAN:${r.id.substring('AMD:ACC:'.length)}:${e.id}';
    final ev = <AmdManipEvent>[];
    String? cid;
    void add(AmdManipStatus s, int idx) => ev.add(AmdManipEvent('$id:${s.code}', s, idx, kt(idx)));

    add(AmdManipStatus.sweepDetected, e.confirmedAt);
    final rej = _rejected(d, e);
    if (rej) add(AmdManipStatus.rejectionObserved, e.confirmedAt);

    int? confKnown;
    final conf = sg.grade == SweepGrade.choch || sg.grade == SweepGrade.mss;
    if (conf && sg.breakIdx != null && sg.breakIdx! <= limit) {
      cid = 'AMD:CNF:$tf:${d[sg.breakIdx!].t.toUtc().millisecondsSinceEpoch ~/ 1000}:${sg.bullReversal ? 'U' : 'D'}';
      confKnown = sg.breakIdx; // CHoCH = bukti; upgrade ke MSS hanya mengubah [grade], bukan waktu bukti
      add(AmdManipStatus.manipulationConfirmed, confKnown!);
    }
    // displacement: waktu tersedia konservatif = dispIdx + 1 (jalur FVG butuh candle sesudahnya); tidak dicatat bila sudah terkonfirmasi
    final di = sg.dispIdx;
    if (di != null && di + 1 <= limit && (confKnown == null || confKnown > di + 1)) {
      add(AmdManipStatus.reversalPotential, di + 1);
    }

    // kegagalan: ambil yang paling awal diketahui (seri: breakout/invalidated > gap > window)
    final fails = <_Fail>[];
    if (confKnown == null && sg.windowDone && (sg.grade == SweepGrade.none || sg.grade == SweepGrade.displacementOnly)) {
      fails.add(_Fail(e.confirmedAt + w, 'window'));
    }
    if (gapIdx != null && confKnown == null) fails.add(_Fail(gapIdx, 'gap'));
    final ei = r.endIdx;
    if (r.endReason == 'breakout' && ei != null && r.breachIdx != null && r.breachIdx! > e.confirmedAt && upOf(r) == e.high) {
      fails.add(_Fail(ei, confKnown != null && confKnown <= ei ? 'invalidated' : 'breakout'));
    }
    String? failReason;
    if (fails.isNotEmpty) {
      fails.sort((a, b) {
        final c = a.idx.compareTo(b.idx);
        if (c != 0) return c;
        int pr(String s) => s == 'gap' ? 1 : (s == 'window' ? 2 : 0);
        return pr(a.reason).compareTo(pr(b.reason));
      });
      final f = fails.first;
      if (f.idx <= at) {
        ev.removeWhere((x) => x.knownIdx > f.idx);
        add(AmdManipStatus.sweepFailed, f.idx);
        failReason = f.reason;
      }
    }
    ev.sort((a, b) {
      final c = a.knownIdx.compareTo(b.knownIdx);
      return c != 0 ? c : a.status.index.compareTo(b.status.index);
    });
    manips.add(AmdManip(id, r.id, tf, e.id, e.high, e.level, e.high ? r.hi : r.lo, e.extreme, e.wickDepthAtr, e.eventIdx, e.confirmedAt,
        e.kind.name, rej, sg.dispIdx, sg.breakIdx, sg.grade.name, true, null, failReason, cid, ev));
  }

  final breakouts = <AmdBreakout>[];
  for (final r in ranges) {
    final ei = r.endIdx, bi = r.breachIdx;
    if (r.endReason != 'breakout' || r.confirmedIdx == null || ei == null || bi == null || ei > at) continue;
    final up = d[bi].c > r.hi;
    final b0 = math.max(0, r.startIdx - ap.baseBars);
    final dv = d[r.startIdx].c - d[b0].c;
    final bool? prior = dv == 0 ? null : ((dv > 0) == up);
    String? after;
    for (final m in manips) {
      if (m.rangeId == r.id && m.high == up && m.failReason == 'breakout') after = m.id;
    }
    breakouts.add(AmdBreakout('AMD:BRK:${r.id.substring('AMD:ACC:'.length)}', r.id, tf, up, bi, ei, kt(ei), prior, after));
  }

  // Hubungan sweep <-> CHoCH/MSS: satu konfirmasi = satu bukti. Primer = sweep AMD pertama (urut eventIdx, id) yang memakainya; sisanya
  // berbagi (primary=false). Dihitung di tingkat AMD, bukan memakai bendera Confluence (sweep primer Confluence bisa bukan sweep range).
  final groups = <String, List<AmdManip>>{};
  for (final m in manips) {
    final c = m.confirmId;
    if (c != null) (groups[c] ??= []).add(m);
  }
  final confs = <AmdConfirmation>[];
  groups.forEach((cid, ms) {
    for (var i = 1; i < ms.length; i++) {
      ms[i].primary = false;
      ms[i].sharedWith = ms.first.id;
    }
    final f = ms.first;
    confs.add(AmdConfirmation(cid, tf, f.bullReversal, f.breakIdx!, kt(f.breakIdx!), ms.any((m) => m.grade == 'mss') ? 'mss' : 'choch',
        [for (final m in ms) m.id], f.id));
  });
  confs.sort((a, b) => a.breakIdx != b.breakIdx ? a.breakIdx.compareTo(b.breakIdx) : a.id.compareTo(b.id));
  return AmdManipResult(at, kt(at), manips, breakouts, confs, fp);
}

/// Pembungkus: memakai hasil analisis SMC yang sudah ada (hanya dibaca). [sm] harus dihitung atas data yang sama dengan [d].
AmdManipResult amdManipulationFromSmc(List<Candle> d, Smc sm,
        {required String tf,
        required AmdAccResult acc,
        AmdManipParams mp = const AmdManipParams(),
        AmdParams ap = const AmdParams()}) =>
    amdManipulation(d, tf: tf, acc: acc, events: sm.liqEvents, breaks: sm.allBreaks, mp: mp, ap: ap);
