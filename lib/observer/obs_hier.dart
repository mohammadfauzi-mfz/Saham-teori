// Hierarchical OB Evaluation (read-only): Prioritas 1 = OB M5 terhadap struktur M15/H1; Prioritas 2 = OB M15 terhadap H1 (fallback); selain itu WAITING.
// Hanya MEMBACA output engine yang sudah ada (lewat adapter Observer) dan hasil simulasi Observer. Tidak ada harga yang dihitung ulang atau dicampur antar timeframe.
import 'dart:math' as math;
import '../data.dart' show ivDur;
import '../smc.dart';
import 'obs_calc.dart';
import 'obs_fresh.dart';
import 'obs_types.dart';

/// Ambang kriteria (heuristik observasi, bukan aturan trading).
const obsPoiMinOverlapPct = 50.0;

class ObsCrit {
  final String name;
  final bool gate; // true = menentukan lolos/gagal; false = hanya informasi
  final bool pass;
  final String detail;
  const ObsCrit(this.name, this.gate, this.pass, this.detail);
}

class ObsCand {
  final String tf; // 'M5' | 'M15'
  final ObsSetup setup;
  final List<ObsCrit> crit;
  final String state; // Fresh | Mitigated | Invalid (saat ini)
  final int age; // candle TF OB
  final String ageClass;
  final String htfAlignment; // H1: ALIGNED BULLISH/BEARISH, CONFLICT, NEUTRAL
  final List<String> opposed; // struktur yang dilawan, mis. 'H1 utama (Bearish)'
  final String simNote; // status simulasi Model A: TERPISAH dari kualitas OB, hanya menentukan ketersediaan rencana
  const ObsCand(this.tf, this.setup, this.crit, this.state, this.age, this.ageClass, this.htfAlignment, this.opposed, [this.simNote = '']);
  bool get qualifies => crit.where((e) => e.gate).every((e) => e.pass);
  List<ObsCrit> get failures => [for (final e in crit) if (e.gate && !e.pass) e];
  bool get counterTrend => opposed.isNotEmpty;
  int get passed => crit.where((e) => e.gate && e.pass).length;
  int get gates => crit.where((e) => e.gate).length;
}

class ObsHier {
  final String status; // 'M5 FIRST' | 'M15 FALLBACK' | 'WAITING'
  final ObsCand? chosen;
  final ObsCand? m5, m15; // kandidat yang dievaluasi (terpilih, atau yang terakhir ditolak); null = tidak ada setup aktif
  final String reason;
  const ObsHier(this.status, this.chosen, this.m5, this.m15, this.reason);
}

/// Status simulasi Model A (informasi ketersediaan rencana; BUKAN kriteria kualitas OB).
String obsSimNote(ObsSetup s) {
  final m = s.model('A');
  if (m == null || m.entry == null) return 'N/A';
  switch (m.outcome) {
    case ObsOutcome.open:
      return m.fillT == null ? 'order limit menunggu harga kembali ke entry' : 'sudah terisi, posisi simulasi berjalan';
    case ObsOutcome.noFill:
      return 'tidak terisi (${m.note})';
    default:
      return 'sudah selesai (${m.outcome.name.toUpperCase()})';
  }
}

/// Kriteria kualitas (murni; mudah diuji). [poiPct] = % tinggi OB yang berada di dalam POI tingkat atas (null = tidak overlap).
/// Status simulasi sengaja TIDAK termasuk: OB tidak ditolak karena simulasinya selesai/expired/belum terisi.
List<ObsCrit> obsCriteria({required String tf, required ObsSetup s, required String state, required int age, required String ageClass, required double? poiPct}) {
  final rev = s.kind == 'REVERSAL';
  return [
    ObsCrit('Displacement', true, true, 'body ${s.bodyAtr.toStringAsFixed(2)}× ATR, range ${s.rangeAtr.toStringAsFixed(2)}× ATR'),
    ObsCrit('MSS/BOS', true, true, '${s.breakType} @ ${s.breakLevel}'),
    ObsCrit(rev ? 'Liquidity sweep' : 'Searah struktur', true, rev ? s.sweep : true,
        rev ? (s.sweep ? 'sweep sebelum ${s.breakType} (depth ${s.sweepDepthAtr?.toStringAsFixed(2) ?? 'N/A'}× ATR)' : 'tidak ada sweep') : 'BOS searah tren tingkat atas saat setup siap'),
    ObsCrit('Freshness', true, state == 'Fresh', state == 'Fresh' ? 'Unmitigated' : (state == 'Invalid' ? 'gugur (close melewati sisi distal)' : 'sudah termitigasi')),
    ObsCrit('Usia OB', true, ageClass != 'Old', '$age candle $tf • $ageClass'),
    if (tf == 'M5')
      ObsCrit('POI M15', true, poiPct != null && poiPct >= obsPoiMinOverlapPct, poiPct == null ? 'tidak overlap dengan POI M15' : '${poiPct.toStringAsFixed(0)}% OB di dalam POI M15 (min ${obsPoiMinOverlapPct.toStringAsFixed(0)}%)')
    else
      ObsCrit('POI H1', false, true, poiPct == null ? 'tidak overlap dengan POI H1 (informasi)' : '${poiPct.toStringAsFixed(0)}% OB di dalam POI H1 (informasi)'),
  ];
}

String _tr(int t) => t == 1 ? 'Bullish' : (t == -1 ? 'Bearish' : 'Netral');

ObsCand? _cand(String tf, ObsSetup st, ObsFrame f, ObsFrame poiFrame, ObsFrame h1, ObsFrame? m15) {
  final sm = f.sm;
  if (!f.ok || sm == null) return null;
  SmcZone? z;
  for (final x in [...sm.obs, ...sm.hist]) {
    if (x.kind == 'OB' && x.from == st.obIdx && x.bull == st.bull) {
      z = x;
      break;
    }
  }
  if (z == null) return null;
  final n = f.d.length;
  final q = obsObQuality(f.d, z, n - 1);
  final cls = obsAgeClass(q.age, f.iv);
  final knownT = f.d.last.t.add(ivDur(f.iv));
  final poi = obsPoiRelation(poiFrame, st.obLo, st.obHi, st.bull, knownT);
  final crit = obsCriteria(tf: tf, s: st, state: q.state, age: q.age, ageClass: cls, poiPct: poi?.overlapPct);
  final dir = st.bull ? 1 : -1;
  final hs = h1.sm;
  final opp = <String>[];
  if (hs != null) {
    if (hs.trend != 0 && hs.trend != dir) opp.add('H1 internal (${_tr(hs.trend)})');
    if (hs.trendMajor != 0 && hs.trendMajor != dir) opp.add('H1 utama (${_tr(hs.trendMajor)})');
  }
  final ms = m15?.sm;
  if (ms != null && ms.trend != 0 && ms.trend != dir) opp.add('M15 (${_tr(ms.trend)})');
  final align = hs == null ? 'N/A' : obsHtfAlignment(_tr(hs.trend), _tr(hs.trendMajor));
  return ObsCand(tf, st, crit, q.state, q.age, cls, align, opp, obsSimNote(st));
}

String _fail(ObsCand? c, String none) => c == null ? none : (c.qualifies ? 'memenuhi' : 'ditolak (${c.failures.map((e) => '${e.name}: ${e.detail}').join('; ')})');

/// Pemilihan hierarkis (murni): M5 dahulu; M15 hanya bila TIDAK ada OB M5 yang memenuhi; selain itu WAITING.
ObsHier obsSelectHier(List<ObsCand> c5, List<ObsCand> Function() c15) {
  ObsCand? pick(List<ObsCand> l) {
    ObsCand? best;
    for (final c in l) {
      if (c.qualifies && (best == null || c.setup.readyIdx >= best.setup.readyIdx)) best = c;
    }
    return best;
  }

  ObsCand? last(List<ObsCand> l) => l.isEmpty ? null : l.reduce((a, b) => b.setup.readyIdx >= a.setup.readyIdx ? b : a);
  final p5 = pick(c5);
  if (p5 != null) {
    return ObsHier('M5 FIRST', p5, p5, null, 'OB M5 memenuhi ${p5.gates}/${p5.gates} kriteria; dipakai sebagai kandidat utama (Prioritas 1). OB M15 tidak dievaluasi.');
  }
  final l5 = last(c5);
  final l15s = c15();
  final p15 = pick(l15s);
  final why5 = 'OB M5: ${_fail(l5, 'tidak ada setup M5 aktif')}';
  if (p15 != null) {
    return ObsHier('M15 FALLBACK', p15, l5, p15, '$why5. OB M15 memenuhi ${p15.gates}/${p15.gates} kriteria terhadap H1; dipakai sebagai alternatif (Prioritas 2).');
  }
  final l15 = last(l15s);
  return ObsHier('WAITING', null, l5, l15, '$why5. OB M15: ${_fail(l15, 'tidak ada setup M15 aktif')}. Setup tidak dipaksakan.');
}

/// Evaluasi hierarkis dari data yang sudah ada. [m5Setups] = hasil obsDetectSetups M5 yang sama dengan bagian lain Observer.
ObsHier? obsHierarchy(ObsData data, ObsFrame h1, ObsFrame m15, ObsFrame m5, List<ObsSetup> m5Setups, ObsParams p) {
  if (!m5.ok || !m15.ok) return null;
  final n5 = m5.d.length;
  final c5 = <ObsCand>[];
  for (final s in m5Setups) {
    if (s.readyIdx < n5 - p.activeWin) continue;
    final c = _cand('M5', s, m5, m15, h1, m15);
    if (c != null) c5.add(c);
  }
  return obsSelectHier(c5, () {
    final n15 = m15.d.length;
    final win = math.max(1, (p.activeWin * 5 / 15).ceil()); // jendela waktu yang sama dengan M5 (activeWin × 5 menit)
    final out = <ObsCand>[];
    for (final s in obsDetectSetups(data, h1, h1, m15, p, tf: '15m')) {
      if (s.readyIdx < n15 - win) continue;
      final c = _cand('M15', s, m15, h1, h1, null);
      if (c != null) out.add(c);
    }
    return out;
  });
}
