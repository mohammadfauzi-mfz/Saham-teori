// Ringkasan observasi untuk UI: gabungan semua modul A-F. Tidak ada I/O di sini.
import '../smc.dart';
import 'obs_calc.dart';
import 'obs_hier.dart';
import 'obs_types.dart';

class ObsObRow {
  final bool bull;
  final DateTime t;
  final ObsObQ q;
  final double lo, hi;
  final String? displacement; // 'MSS 1.2× ATR' dst
  final String? poiText;
  const ObsObRow(this.bull, this.t, this.q, this.lo, this.hi, this.displacement, this.poiText);
}

class ObsSnapshot {
  final String code;
  final DateTime asOf; // waktu candle M5 terakhir (tertutup)
  final double price;
  final ObsH1? h1;
  final double? atr15, atr5;
  final List<ObsPoi> poi;
  final List<ObsLiqRow> liq;
  final List<ObsDispRow> disp;
  final List<ObsObRow> obs;
  final List<ObsSetup> setups;
  final ObsClassification cls;
  final Map<String, int> counts; // jumlah candle per TF
  final Map<String, DateTime> lastT;
  final ObsHier? hier; // evaluasi OB hierarkis (M5 dahulu, fallback M15)
  const ObsSnapshot(this.code, this.asOf, this.price, this.h1, this.atr15, this.atr5, this.poi, this.liq, this.disp, this.obs, this.setups, this.cls, this.counts, this.lastT, {this.hier});
}

/// Membangun snapshot dari candle TERTUTUP. Engine hanya dibaca (analyzeSmc/Indicators dipanggil sebagai fungsi murni).
ObsSnapshot? buildObsSnapshot(ObsData data, ObsParams p) {
  if (data.m5.length < 60) return null;
  final h1 = obsFrame('60m', data.h1), m15 = obsFrame('15m', data.m15), m5 = obsFrame('5m', data.m5);
  final price = data.m5.last.c;
  final setups = obsDetectSetups(data, h1, m15, m5, p);
  final cls = obsClassify(m5, setups, p);
  final sm = m5.sm;
  final obRows = <ObsObRow>[];
  if (sm != null) {
    final list = <SmcZone>[for (final z in sm.obs) if (z.kind == 'OB' && z.brk < data.m5.length) z];
    list.sort((a, b) => b.brk.compareTo(a.brk));
    for (final z in list.take(4)) {
      final q = obsObQuality(data.m5, z, data.m5.length - 1);
      String? disp;
      for (final b in sm.allBreaks) {
        if (b.to == z.brk && b.bull == z.bull) {
          disp = '${b.typeName} body ${b.atrPrev > 0 ? '${b.bodyAtr.toStringAsFixed(2)}× ATR' : 'N/A'}${b.displacement ? '' : ' (displacement tidak terpenuhi)'}';
          break;
        }
      }
      final rel = obsPoiRelation(m15, z.lo, z.hi, z.bull, data.m5.last.t.add(const Duration(minutes: 5)));
      obRows.add(ObsObRow(z.bull, data.m5[z.from].t, q, z.lo, z.hi, disp, rel == null ? null : '${rel.kind} M15 • ${rel.overlapPct.toStringAsFixed(0)}% OB di dalam POI'));
    }
  }
  ObsHier? hier;
  try {
    hier = obsHierarchy(data, h1, m15, m5, setups, p);
  } catch (_) {
    hier = null; // evaluasi tambahan tidak boleh menggagalkan observasi lain
  }
  final i15 = data.m15.isEmpty ? -1 : data.m15.length - 1;
  return ObsSnapshot(data.code, data.m5.last.t, price, obsH1(h1), i15 < 0 ? null : m15.atrAt(i15), m5.atrAt(data.m5.length - 1), obsPoi(m15, price).take(4).toList(),
      obsLiquidity(m5), obsDisplacements(m5), obRows, setups, cls, {'H1': data.h1.length, 'M15': data.m15.length, 'M5': data.m5.length, if (data.m1 != null) 'M1': data.m1!.length},
      {if (data.h1.isNotEmpty) 'H1': data.h1.last.t, if (data.m15.isNotEmpty) 'M15': data.m15.last.t, 'M5': data.m5.last.t, if (data.m1 != null && data.m1!.isNotEmpty) 'M1': data.m1!.last.t}, hier: hier);
}
