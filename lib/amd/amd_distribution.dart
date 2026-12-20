import 'dart:math' as math;

import '../data.dart' show Candle, ivDur;
import '../smc.dart' show BreakKind, SmcBreak, SmcParams;
import 'amd_accumulation.dart';
import 'amd_manipulation.dart';
import 'amd_params.dart';

/// AMD Tahap 3 - deteksi DISTRIBUTION (ekspansi sesudah Accumulation/Manipulation). OBSERVASIONAL: fungsi murni; tidak mengubah
/// Accumulation/Manipulation/SMC/Confluence, tidak ada BUY/SELL, entry/SL/TP, notifikasi, skor, atau prediksi harga.
///
/// Tidak ada logika struktur baru: BOS/CHoCH/MSS/displacement = [SmcBreak] (SMC, hanya dibaca). AMD hanya menautkan, memberi status, dan
/// mencatat bukti berstempel [AmdDistEvent.knownIdx]. Bullish dan bearish diperlakukan simetris (satu kode, bendera [AmdDistribution.bull]).
///
/// ASAL (anchor), tanpa memaksakan urutan AMD:
/// - 'manipulation': satu [AmdConfirmation] (CHoCH/MSS yang mengonfirmasi sweep range) = satu Distribution. Arah = arah reversal.
/// - 'breakout'    : satu [AmdBreakout] (range CONFIRMED patah). Breakout SAJA bukan Distribution: instance baru dicatat bila ada BOS
///                   searah (struktur) sesudah breach. Breakout searah dengan Distribution manipulasi pada range yang sama TIDAK menjadi
///                   instance kedua (ditautkan lewat [AmdDistribution.linkedBreakoutId]) agar satu gerakan tidak dihitung dua kali.
///
/// STATUS (bukti terpisah; bukan sinyal trading, bukan prediksi):
/// - DEVELOPING : bukti asal ada. manipulation = CHoCH/MSS terkonfirmasi; breakout = breakout + BOS searah (struktur, belum displacement).
/// - CONFIRMED  : manipulation = ada BOS searah sesudah CHoCH/MSS (ekspansi berlanjut) dalam [AmdDistParams.developMaxBars];
///                breakout = BOS searah yang memenuhi displacement (kriteria engine SMC).
/// - WEAKENING  : bukti berlawanan: CHoCH/MSS berlawanan sesudah asal, atau close kembali melewati tengah range melawan arah (hanya
///                bila sebelumnya sudah melewati tengah range searah). Tidak ada pemulihan: sekali weakening, status tetap sampai INVALIDATED.
/// - INVALIDATED: alasan 'extreme' (close melewati ekstrem sweep melawan arah), 'failedBreakout' (close kembali ke dalam range melewati
///                batas yang ditembus), 'manipInvalidated' (sweep terkait gugur karena range patah ke sisi sweep), 'expired' (DEVELOPING
///                tanpa lanjutan dalam developMaxBars), 'stale' (melewati maxBars; jendela pengamatan berakhir), 'gap' (data tidak berurutan).
///
/// Satu event SMC = satu bukti: sebuah BOS hanya dipakai mengonfirmasi SATU Distribution (yang asalnya paling awal); Distribution lain
/// mencari BOS berikutnya. Kausalitas: hanya [breaks] dengan `to <= asOf` dan candle <= asOf; asOf = man.asOf.
class AmdDistParams {
  static const version = 'amd-d1';

  /// DEVELOPING harus menjadi CONFIRMED dalam sekian candle sejak bukti asal; lewat itu INVALIDATED('expired'). A priori = 2 x confirmWindow.
  final int developMaxBars;

  /// Jendela pengamatan Distribution sejak bukti asal (A priori = setupMaxBars pada dokumen rancangan).
  final int maxBars;

  const AmdDistParams({this.developMaxBars = 20, this.maxBars = 60});

  String get fingerprint => 'version=$version;developMaxBars=$developMaxBars;maxBars=$maxBars;'
      'smc.mssBodyAtr=${SmcParams.mssBodyAtr};smc.mssBodyRatio=${SmcParams.mssBodyRatio}';

  List<String> validate() {
    final e = <String>[];
    if (developMaxBars < 1) e.add('developMaxBars < 1');
    if (maxBars <= developMaxBars) e.add('maxBars <= developMaxBars');
    return e;
  }
}

enum AmdDistStatus { developing, confirmed, weakening, invalidated }

extension AmdDistStatusCode on AmdDistStatus {
  String get code => const {
        AmdDistStatus.developing: 'DEVELOPING',
        AmdDistStatus.confirmed: 'CONFIRMED',
        AmdDistStatus.weakening: 'WEAKENING',
        AmdDistStatus.invalidated: 'INVALIDATED',
      }[this]!;
}

class AmdDistEvent {
  final String id; // '{distId}:{STATUS}'
  final AmdDistStatus status;
  final int knownIdx; // candle saat bukti benar-benar tersedia
  final DateTime knownT; // waktu CLOSE candle itu
  const AmdDistEvent(this.id, this.status, this.knownIdx, this.knownT);
  Map<String, Object?> toMap() => {'id': id, 'status': status.code, 'knownIdx': knownIdx, 'knownT': knownT.toUtc().millisecondsSinceEpoch};
}

class AmdDistribution {
  final String id, tf, origin; // origin: 'manipulation' | 'breakout'
  final bool bull; // arah ekspansi
  final String accumulationId; // AmdRange.id
  final List<String> manipulationIds; // AmdManip.id terkait (kosong untuk asal breakout)
  final String? confirmationId; // AmdConfirmation.id (asal manipulation)
  final String? breakoutId; // AmdBreakout.id (asal breakout)
  final String? linkedBreakoutId; // breakout searah pada range yang sama yang digabung ke instance ini
  final int anchorIdx; // candle saat bukti asal diketahui
  final int startIdx; // awal ekspansi (candle CHoCH/MSS atau candle breach)
  final String anchorGrade; // 'choch' | 'mss' | 'breakout'
  final int? displacementIdx; // displacement sweep (asal manipulation), bila ada
  final String? bosId; // AMD:BOS:... event BOS yang dipakai (struktur lanjutan)
  final int? bosIdx;
  final bool bosDisplacement; // BOS memenuhi displacement (kriteria SMC)
  final String? weakReason, invalidReason;
  final List<AmdDistEvent> events;
  const AmdDistribution(this.id, this.tf, this.origin, this.bull, this.accumulationId, this.manipulationIds, this.confirmationId,
      this.breakoutId, this.linkedBreakoutId, this.anchorIdx, this.startIdx, this.anchorGrade, this.displacementIdx, this.bosId, this.bosIdx,
      this.bosDisplacement, this.weakReason, this.invalidReason, this.events);

  AmdDistStatus get status => events.last.status;
  String get direction => bull ? 'bullish' : 'bearish';
  bool get confirmed => events.any((e) => e.status == AmdDistStatus.confirmed);

  Map<String, Object?> toMap() => {
        'id': id,
        'tf': tf,
        'origin': origin,
        'bull': bull,
        'accumulationId': accumulationId,
        'manipulationIds': manipulationIds,
        'confirmationId': confirmationId,
        'breakoutId': breakoutId,
        'linkedBreakoutId': linkedBreakoutId,
        'anchorIdx': anchorIdx,
        'startIdx': startIdx,
        'anchorGrade': anchorGrade,
        'displacementIdx': displacementIdx,
        'bosId': bosId,
        'bosIdx': bosIdx,
        'bosDisplacement': bosDisplacement,
        'weakReason': weakReason,
        'invalidReason': invalidReason,
        'status': status.code,
        'events': [for (final e in events) e.toMap()],
      };
}

class AmdDistResult {
  final int asOf;
  final DateTime? asOfT;
  final List<AmdDistribution> distributions; // urut anchorIdx
  final String paramsFingerprint;
  const AmdDistResult(this.asOf, this.asOfT, this.distributions, this.paramsFingerprint);
  Map<String, Object?> toMap() => {
        'asOf': asOf,
        'asOfT': asOfT?.toUtc().millisecondsSinceEpoch,
        'distributions': [for (final x in distributions) x.toMap()],
        'params': paramsFingerprint,
      };
}

class _Anchor {
  final String id, origin, accId;
  final bool bull;
  final int a0, start;
  final String grade;
  final List<String> manipIds;
  final String? confId, brkId;
  final double? extreme, edge; // extreme: ekstrem sweep (manipulation); edge: batas yang ditembus (breakout)
  final double mid, buf;
  final int? failIdx; // sweep terkait gugur karena range patah ke sisi sweep
  final int? dispIdx;
  String? linkedBrk;
  _Anchor(this.id, this.origin, this.accId, this.bull, this.a0, this.start, this.grade, this.manipIds, this.confId, this.brkId, this.extreme,
      this.edge, this.mid, this.buf, this.failIdx, this.dispIdx);
}

String _bosId(List<Candle> d, SmcBreak b, String tf) =>
    'AMD:BOS:$tf:${d[b.to].t.toUtc().millisecondsSinceEpoch ~/ 1000}:${b.bull ? 'U' : 'D'}';

bool _dispKnown(SmcBreak b, int at) => b.displacement && b.confirmedAt != null && b.confirmedAt! <= at;

/// Deteksi Distribution atas hasil [acc] (Accumulation) dan [man] (Manipulation) pada asOf yang sama; [breaks] = Smc.allBreaks atas data yang sama.
AmdDistResult amdDistribution(List<Candle> d,
    {required String tf,
    required AmdAccResult acc,
    required AmdManipResult man,
    required List<SmcBreak> breaks,
    AmdDistParams dp = const AmdDistParams(),
    AmdParams ap = const AmdParams()}) {
  final fp = '${dp.fingerprint}|${man.paramsFingerprint}';
  if (d.isEmpty || man.asOf < 0) return AmdDistResult(-1, null, const [], fp);
  final at = math.min(man.asOf, d.length - 1);
  final dur = ivDur(tf);
  DateTime kt(int i) => d[i].t.add(dur);
  final ranges = <String, AmdRange>{for (final r in [...acc.ended, if (acc.active != null) acc.active!]) r.id: r};
  final manipById = <String, AmdManip>{for (final m in man.manips) m.id: m};
  final bks = [...breaks.where((b) => b.to <= at && b.to >= 0)]..sort((a, b) {
      final c = a.to.compareTo(b.to);
      return c != 0 ? c : (a.bull == b.bull ? 0 : (a.bull ? 1 : -1));
    });

  final anchors = <_Anchor>[];
  for (final c in man.confirmations) {
    final ms = [for (final id in c.sweepIds) if (manipById[id] != null) manipById[id]!];
    if (ms.isEmpty) continue;
    final r = ranges[ms.first.rangeId];
    if (r == null) continue;
    var ex = ms.first.extreme;
    int? fail;
    for (final m in ms) {
      ex = c.bull ? math.min(ex, m.extreme) : math.max(ex, m.extreme);
      if (m.failReason == 'invalidated') {
        final fi = m.events.last.knownIdx;
        fail = fail == null ? fi : math.min(fail, fi);
      }
    }
    anchors.add(_Anchor('AMD:DIS:MAN:${c.id.substring('AMD:CNF:'.length)}', 'manipulation', r.id, c.bull, c.breakIdx, c.breakIdx, c.grade,
        [for (final m in ms) m.id], c.id, null, ex, null, (r.hi + r.lo) / 2, ap.closeBufAtr * r.atrRef, fail, ms.first.dispIdx));
  }
  for (final b in man.breakouts) {
    final r = ranges[b.rangeId];
    if (r == null) continue;
    // breakout searah dengan Distribution manipulasi pada range yang sama = gerakan yang sama (tautkan, jangan hitung dua kali)
    _Anchor? same;
    for (final a in anchors) {
      if (a.origin == 'manipulation' && a.accId == b.rangeId && a.bull == b.up && a.a0 <= b.knownIdx) same = a;
    }
    if (same != null) {
      same.linkedBrk = b.id;
      continue;
    }
    anchors.add(_Anchor('AMD:DIS:BRK:${b.id.substring('AMD:BRK:'.length)}', 'breakout', r.id, b.up, b.knownIdx, b.breachIdx, 'breakout', const [], null,
        b.id, null, b.up ? r.hi : r.lo, (r.hi + r.lo) / 2, ap.closeBufAtr * r.atrRef, null, null));
  }
  anchors.sort((a, b) {
    final c = a.a0.compareTo(b.a0);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

  final usedBos = <String>{};
  final out = <AmdDistribution>[];
  for (final a in anchors) {
    final bull = a.bull;
    final end = math.min(at, a.a0 + dp.maxBars);
    final isMan = a.origin == 'manipulation';

    // struktur lanjutan: BOS searah (satu event hanya untuk satu Distribution)
    SmcBreak? bos; // BOS yang memberi bukti struktur (DEVELOPING untuk breakout; CONFIRMED untuk manipulation)
    SmcBreak? conf; // BOS yang mengonfirmasi
    final from = isMan ? a.a0 + 1 : a.start;
    for (final b in bks) {
      if (b.kind != BreakKind.bos || b.bull != bull || b.to < from || b.to > a.a0 + dp.developMaxBars) continue;
      if (b.to > at || usedBos.contains(_bosId(d, b, tf))) continue;
      bos ??= b;
      if (isMan || _dispKnown(b, at)) {
        conf = b;
        break;
      }
    }
    // opposite CHoCH/MSS sesudah asal
    int? oppIdx;
    for (final b in bks) {
      if (b.kind == BreakKind.choch && b.bull != bull && b.to > a.a0 && b.to <= end) {
        oppIdx = b.to;
        break;
      }
    }

    int? midIdx, loopTerm;
    String? loopWhy;
    var crossed = !isMan; // breakout: ekspansi sudah melewati tengah range
    for (var j = a.a0 + 1; j <= end; j++) {
      if (d[j].t.difference(d[j - 1].t) != dur) {
        loopTerm = j;
        loopWhy = 'gap';
        break;
      }
      final c = d[j].c;
      if (isMan && (bull ? c < a.extreme! : c > a.extreme!)) {
        loopTerm = j;
        loopWhy = 'extreme';
      } else if (!isMan && (bull ? c < a.edge! - a.buf : c > a.edge! + a.buf)) {
        loopTerm = j;
        loopWhy = 'failedBreakout';
      } else if (a.failIdx != null && j >= a.failIdx!) {
        loopTerm = j;
        loopWhy = 'manipInvalidated';
      }
      if (loopTerm != null) break;
      if (midIdx == null && crossed && (bull ? c < a.mid : c > a.mid)) midIdx = j;
      if (bull ? c > a.mid : c < a.mid) crossed = true;
    }

    // awal instance: manipulation = a0; breakout = candle bukti struktur pertama (breakout SAJA tidak dicatat)
    int? devIdx = isMan ? a.a0 : (bos == null ? null : math.max(bos.to, a.a0));
    if (devIdx == null || devIdx > end) continue;
    var confIdx = conf == null ? null : math.max(conf.to, a.a0);
    if (confIdx != null && isMan == false) confIdx = math.max(confIdx, _dispKnownIdx(conf!, devIdx));

    // penutup: kandidat paling awal
    final terms = <MapEntry<int, String>>[];
    if (loopTerm != null) terms.add(MapEntry(loopTerm, loopWhy!));
    if (a.a0 + dp.developMaxBars <= end && (confIdx == null || confIdx > a.a0 + dp.developMaxBars)) {
      terms.add(MapEntry(a.a0 + dp.developMaxBars, 'expired'));
    }
    if (a.a0 + dp.maxBars <= at) terms.add(MapEntry(a.a0 + dp.maxBars, 'stale'));
    int pr(String w) => w == 'expired' ? 1 : (w == 'stale' ? 2 : 0); // seri pada candle yang sama: gap/extreme/failedBreakout/manipInvalidated lebih dulu
    terms.sort((x, y) {
      final c = x.key.compareTo(y.key);
      return c != 0 ? c : pr(x.value).compareTo(pr(y.value));
    });
    final term = terms.isEmpty ? null : terms.first;
    if (term != null && devIdx > term.key) continue; // bukti struktur datang sesudah asal gugur: bukan Distribution

    int? weakIdx;
    String? weakWhy;
    if (oppIdx != null && (midIdx == null || oppIdx <= midIdx)) {
      weakIdx = oppIdx;
      weakWhy = 'oppositeChoch';
    } else if (midIdx != null) {
      weakIdx = midIdx;
      weakWhy = 'midRange';
    }
    if (weakIdx != null && weakIdx < devIdx) {
      if (!isMan) continue; // breakout: struktur baru muncul SESUDAH bukti berlawanan = bukan Distribution
      weakIdx = null;
      weakWhy = null;
    }
    if (term != null && weakIdx != null && weakIdx > term.key) {
      weakIdx = null;
      weakWhy = null;
    }
    if (confIdx != null) {
      if ((term != null && confIdx > term.key) || (weakIdx != null && confIdx > weakIdx) || confIdx > end) {
        confIdx = null;
        conf = null;
      }
    }
    if (conf != null) usedBos.add(_bosId(d, conf, tf));

    final ev = <AmdDistEvent>[];
    void add(AmdDistStatus s, int i) => ev.add(AmdDistEvent('${a.id}:${s.code}', s, i, kt(i)));
    add(AmdDistStatus.developing, devIdx);
    if (confIdx != null) add(AmdDistStatus.confirmed, confIdx);
    if (weakIdx != null) add(AmdDistStatus.weakening, weakIdx);
    if (term != null) add(AmdDistStatus.invalidated, term.key);
    ev.sort((x, y) {
      final c = x.knownIdx.compareTo(y.knownIdx);
      return c != 0 ? c : x.status.index.compareTo(y.status.index);
    });
    out.add(AmdDistribution(a.id, tf, a.origin, bull, a.accId, a.manipIds, a.confId, a.brkId, a.linkedBrk, a.a0, a.start, a.grade, a.dispIdx,
        conf == null ? (isMan ? null : (bos == null ? null : _bosId(d, bos, tf))) : _bosId(d, conf, tf),
        conf?.to ?? (isMan ? null : bos?.to), conf != null && _dispKnown(conf, at), weakWhy, term?.value, ev));
  }
  return AmdDistResult(at, kt(at), out, fp);
}

int _dispKnownIdx(SmcBreak b, int fallback) => b.confirmedAt ?? fallback;
