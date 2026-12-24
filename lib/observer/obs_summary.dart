// Rencana simulasi pada kartu Kesimpulan Observasi: murni presentasi/ringkasan dari hasil Observer (setup + simulasi Model A/B/C yang sudah dihitung dengan
// parameter bagian F). Tidak menghitung harga baru, tidak mencampur model, tidak memengaruhi engine trading. Hanya simulasi: tidak ada order.
import 'obs_hier.dart';
import 'obs_snapshot.dart';
import 'obs_types.dart';

class ObsPlan {
  final String dir; // BUY | SELL | WAITING
  final String status; // keterangan status (mis. limit menunggu / posisi simulasi berjalan / alasan WAITING)
  final String model; // A | B | C (satu model, tidak dicampur)
  final double? entry, sl, tp, slDist, tpDist, rr;
  final double? buf, atr5, atr15, bufM5, bufM15;
  final List<String> warnings;
  final ObsSetup? setup;
  final String tf; // timeframe OB terpilih: M5 | M15
  final String mode; // M5 FIRST | M15 FALLBACK | '' (tanpa evaluasi hierarkis)
  const ObsPlan(this.dir, this.status, this.model,
      {this.tf = 'M5', this.mode = '', this.entry, this.sl, this.tp, this.slDist, this.tpDist, this.rr, this.buf, this.atr5, this.atr15, this.bufM5, this.bufM15, this.warnings = const [], this.setup});
  bool get active => dir != 'WAITING';

  /// Dasar pemilihan Entry/SL/TP (angka diformat oleh pemanggil).
  String basis(String Function(double?) f) {
    final s = setup;
    if (s == null || !active) return 'N/A: belum ada setup valid.';
    final tail = 'TP = entry ${s.bull ? '+' : '−'} ${_n(rr)}R × jarak SL.';
    switch (model) {
      case 'B':
        return 'Model B (OB $tf): entry di midpoint OB (${f(s.mid)}); SL di sisi distal OB (${f(s.distal)}) ${s.bull ? '−' : '+'} buffer ATR; $tail';
      case 'C':
        return 'Model C (OB $tf): entry di sisi proximal OB (${f(s.proximal)}); SL di luar ekstrem sweep (${f(s.sweepExtreme)}) atau distal OB bila lebih jauh, ${s.bull ? '−' : '+'} buffer ATR; $tail';
      default:
        return 'Model A (OB $tf): entry di sisi proximal OB (${f(s.proximal)}); SL di sisi distal OB (${f(s.distal)}) ${s.bull ? '−' : '+'} buffer ATR; $tail';
    }
  }
}

String _n(double? v) => v == null ? 'N/A' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

ObsPlan _wait(String why, String model, {List<String> w = const []}) => ObsPlan('WAITING', why, model, warnings: w);

/// [fresh] = hasil status FRESH data saat ini. [model] = 'A' | 'B' | 'C' (dipilih pengguna; default A).
ObsPlan obsPlan(ObsSnapshot s, ObsParams p, String model, {required bool fresh}) {
  if (!fresh) return _wait('Data lama (STALE): rencana tidak ditampilkan sebagai kondisi market aktif. Muat ulang data.', model);
  final ObsSetup st;
  var tf = 'M5', mode = '';
  final hr = s.hier;
  if (hr != null) {
    final ch = hr.chosen;
    if (ch == null) return _wait('Belum memenuhi kriteria observasi: ${hr.reason}', model);
    st = ch.setup;
    tf = ch.tf;
    mode = hr.status;
  } else {
    final cl = s.cls;
    final x = cl.setup;
    if (x == null || (cl.cls != ObsClass.reversal && cl.cls != ObsClass.continuation)) {
      return _wait('Belum memenuhi kriteria observasi: ${cl.why}', model);
    }
    st = x;
  }
  final keep = mode.isEmpty ? '' : ' Kualitas OB tidak berubah; hanya rencana yang tidak tersedia.';
  final m = st.model(model);
  if (m == null || m.entry == null || m.sl == null || m.tp == null) {
    return _wait('Model $model tidak tersedia untuk setup ini: ${m?.note.isNotEmpty == true ? m!.note : 'N/A'}', model);
  }
  final String status;
  switch (m.outcome) {
    case ObsOutcome.open:
      status = m.fillT == null ? 'Order limit simulasi menunggu harga kembali ke entry' : 'Posisi simulasi sudah terisi dan masih berjalan';
    case ObsOutcome.noFill:
      return _wait('Setup terakhir tidak terisi (${m.note}); tidak ada rencana aktif.$keep', model);
    default:
      return _wait('Setup terakhir sudah selesai di simulasi (${m.outcome.name.toUpperCase()}); tidak ada rencana aktif.$keep', model);
  }
  final w = <String>[];
  final h = s.h1;
  if (h != null) {
    for (final (lab, v) in [('internal', h.trend), ('utama', h.trendMajor)]) {
      if (v != 'Netral' && (v == 'Bullish') != st.bull) {
        w.add('COUNTER-TREND: simulasi ${st.bull ? 'BUY' : 'SELL'} melawan struktur H1 $lab ($v).');
      }
    }
    if (h.alignment == 'CONFLICT') w.add('Struktur H1 internal dan utama berkonflik; arah HTF tidak jelas.');
  }
  if (tf == 'M15' && model == 'C') w.add('Model C (OB M15) opsional dengan stabilitas terbatas: pemilihan sweep oleh engine bergantung pada jendela analisis 600 candle sehingga SL dan hasilnya dapat berubah saat data diperpanjang. Tidak memengaruhi pemilihan OB.');
  if (st.kind == 'REVERSAL') w.add('Setup REVERSAL: berbalik dari arah sebelumnya, bukan mengikuti tren.');
  if (st.obState == 'Mitigated') w.add('OB sudah termitigasi saat setup siap.');
  return ObsPlan(st.bull ? 'BUY' : 'SELL', status, model,
      tf: tf, mode: mode, entry: m.entry, sl: m.sl, tp: m.tp, slDist: m.slDist, tpDist: m.tpDist, rr: m.rr, buf: p.bufM5 * st.atr5 + p.bufM15 * st.atr15, atr5: st.atr5, atr15: st.atr15, bufM5: p.bufM5, bufM15: p.bufM15, warnings: w, setup: st);
}
