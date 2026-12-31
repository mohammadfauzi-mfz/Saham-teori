// Hybrid MTF: tipe data. Lapisan tambahan yang HANYA MEMBACA hasil analyzeSmc pada tiga timeframe.
// Bukan sinyal BUY/SELL, tidak memengaruhi Entry/SL/TP existing, AutoScan, scoring, notifikasi, Observer, maupun AMD.
import '../ob_config.dart';

/// Satu preset = tiga timeframe (HTF bias, MTF setup, LTF entry). Alur dan aturan SAMA untuk semua preset; hanya TF yang berbeda.
class HmtfPreset {
  final String id, name, biasTf, setupTf, entryTf;
  const HmtfPreset(this.id, this.name, this.biasTf, this.setupTf, this.entryTf);
  List<String> get tfs => [biasTf, setupTf, entryTf];
}

const hmtfPreset1 = HmtfPreset('p1', 'H4 › H1 › M15', '4h', '60m', '15m');
const hmtfPreset2 = HmtfPreset('p2', 'H1 › M15 › M5', '60m', '15m', '5m');
const hmtfPresets = [hmtfPreset1, hmtfPreset2];

HmtfPreset hmtfPresetById(String? id) => hmtfPresets.firstWhere((p) => p.id == id, orElse: () => hmtfPreset1);

/// Konfigurasi teknis AWAL (bukan aturan mutlak dari video). Dapat disesuaikan tanpa menyentuh mesin SMC.
class HmtfParams {
  final int sweepWin; // sweep harus terjadi paling lama sekian candle TF setup sebelum candle BOS
  final double slBufAtr; // buffer SL = kelipatan ATR(14) TF entry di luar batas invalidasi struktur
  final int? expireCandles; // kedaluwarsa setelah retest (candle TF entry); null = ObConfig.confirmMaxCandles
  final double minRr; // TP hanya dari target struktur yang memberi RR minimal ini (tidak ada target = TP tidak ditampilkan)
  const HmtfParams({this.sweepWin = 20, this.slBufAtr = 0.5, this.expireCandles, this.minRr = 1.0});
  int get expire => expireCandles ?? ObConfig.confirmMaxCandles;
  String get sig => '$sweepWin|$slBufAtr|$expire|$minRr';
  String get text => 'sweepWin $sweepWin candle TF setup • buffer SL ${slBufAtr}×ATR TF entry • kedaluwarsa $expire candle setelah retest • TP minimal RR $minRr';
  HmtfParams copy({int? sweepWin, double? slBufAtr, int? expireCandles, double? minRr}) => HmtfParams(
      sweepWin: sweepWin ?? this.sweepWin, slBufAtr: slBufAtr ?? this.slBufAtr, expireCandles: expireCandles ?? this.expireCandles, minRr: minRr ?? this.minRr);
}

/// Status setup (urut metode). waitingData: data TF belum lengkap — tidak pernah menghasilkan entry.
enum HmtfState { waitingData, waitingSetup, waitingRetest, waitingChoch, entryConfirmed, invalidated, expired }

String hmtfStateName(HmtfState s) => const {
      HmtfState.waitingData: 'MENUNGGU DATA',
      HmtfState.waitingSetup: 'MENUNGGU SETUP',
      HmtfState.waitingRetest: 'MENUNGGU RETEST',
      HmtfState.waitingChoch: 'MENUNGGU CHoCH',
      HmtfState.entryConfirmed: 'ENTRY CONFIRMED',
      HmtfState.invalidated: 'INVALID',
      HmtfState.expired: 'KEDALUWARSA',
    }[s]!;

enum HmtfEventKind { bias, sweep, bos, fvg, ob, retest, choch }

/// Event ber-identitas. [parentId] menunjuk event penyebabnya (sweep → BOS → FVG/OB → retest → CHoCH). ID berbasis WAKTU candle (bukan indeks).
class HmtfEvent {
  final String id;
  final String? parentId;
  final HmtfEventKind kind;
  final String tf;
  final DateTime t; // waktu BUKA candle event
  final DateTime knownT; // waktu event diketahui (penutupan candle)
  final bool bull;
  final double? lo, hi, price; // zona (lo/hi) atau level (price)
  final DateTime? t0; // awal garis/zona bila berbeda dari t (mis. pivot yang ditembus BOS)
  final String label;
  const HmtfEvent(this.id, this.parentId, this.kind, this.tf, this.t, this.knownT, this.bull, this.label, {this.lo, this.hi, this.price, this.t0});
}

class HmtfLevel {
  final String name;
  final double price;
  final String basis; // dasar penentuan (jenis level, TF, waktu)
  const HmtfLevel(this.name, this.price, this.basis);
}

/// PRATINJAU rencana (hanya saat MENUNGGU RETEST / MENUNGGU CHoCH): area entry = zona OB, referensi entry = sisi dekat OB, SL/TP dari aturan
/// level yang sama dengan ENTRY CONFIRMED. BUKAN entry: tidak menggantikan Entry/SL/TP terkonfirmasi, dan dihitung ulang tiap analisis.
class HmtfPlan {
  final double zoneLo, zoneHi;
  final HmtfLevel? entry, sl, tp1, tp2;
  final double? rr;
  final String note;
  const HmtfPlan(this.zoneLo, this.zoneHi, this.entry, this.sl, this.tp1, this.tp2, this.rr, this.note);
}

class HmtfSetup {
  final String id;
  final bool bull;
  final HmtfEvent bias, sweep, bos, fvg, ob;
  final DateTime readyT; // saat seluruh bagian rantai setup diketahui (candle selesai)
  final HmtfState state;
  final String reason;
  final HmtfEvent? retest, choch;
  final bool strongMss; // CHoCH juga memenuhi displacement (MSS): penanda lebih kuat, BUKAN syarat
  final HmtfLevel? entry, sl, tp1, tp2;
  final double? rr;
  final String levelNote; // penjelasan bila level tidak tersedia
  /// Pratinjau rencana sebelum konfirmasi (null bila sudah terkonfirmasi; pada INVALID/EXPIRED tanpa konfirmasi tetap ada sebagai referensi dibatalkan). entry/sl/tp1/tp2 di atas tetap null sampai ENTRY CONFIRMED.
  final HmtfPlan? preview;
  /// Kondisi LANJUTAN sesudah ENTRY CONFIRMED: OB ditembus (atau bias berbalik) setelah konfirmasi. Konfirmasi, harga entry, waktu konfirmasi,
  /// SL dan TP historis TETAP tercatat (state tetap [HmtfState.entryConfirmed]); ini hanya menambah status SETUP INVALIDATED.
  final DateTime? invalidT; // waktu (penutupan candle) kondisi lanjutan diketahui
  final String? invalidReason;
  const HmtfSetup(this.id, this.bull, this.bias, this.sweep, this.bos, this.fvg, this.ob, this.readyT, this.state, this.reason,
      {this.retest, this.choch, this.strongMss = false, this.entry, this.sl, this.tp1, this.tp2, this.rr, this.levelNote = '', this.invalidT, this.invalidReason, this.preview});
  /// Entry sudah terkonfirmasi lalu setup gugur.
  bool get invalidatedAfterEntry => state == HmtfState.entryConfirmed && invalidReason != null;
  /// Waktu konfirmasi entry (penutupan candle CHoCH). Null bila belum terkonfirmasi.
  DateTime? get confirmedT => state == HmtfState.entryConfirmed ? choch?.knownT : null;
  bool get terminal => state == HmtfState.invalidated || state == HmtfState.expired || invalidatedAfterEntry;
  /// Teks status lengkap, mis. "ENTRY CONFIRMED → SETUP INVALIDATED".
  String get statusText => invalidatedAfterEntry ? '${hmtfStateName(state)} → SETUP INVALIDATED' : hmtfStateName(state);
  List<HmtfEvent> get chain => [sweep, bos, fvg, ob, if (retest != null) retest!, if (choch != null) choch!];
}

class HmtfResult {
  final HmtfPreset preset;
  final HmtfParams params;
  final HmtfState state;
  final String reason;
  final int bias; // 1 bullish, -1 bearish, 0 netral/belum jelas
  final HmtfEvent? biasEvent;
  final HmtfSetup? active; // setup yang ditampilkan (aktif, atau terakhir yang invalid/kedaluwarsa)
  final List<HmtfSetup> setups;
  /// Peristiwa struktur TF bias terbaru (lama → baru, maks. 3): riwayat, BUKAN bias aktif. Bias aktif = [bias] (arah struktur terakhir).
  final List<HmtfEvent> biasHist;
  /// TF yang sedang tertahan (pembaruan gagal). Tidak kosong => status MENUNGGU DATA; tidak ada setup/entry yang dihitung dari data itu.
  final List<String> staleTfs;
  /// Catatan historis entry yang SUDAH terkonfirmasi pada data valid terakhir; hanya diisi saat [staleTfs] tidak kosong. Bukan status saat ini.
  final List<HmtfSetup> history;
  /// Simbol hasil ini (bagian dari konteks bersama [preset]); dipakai [withHistory] untuk menolak riwayat dari konteks lain.
  final String code;
  const HmtfResult(this.preset, this.params, this.state, this.reason, this.bias, this.biasEvent, this.active, this.setups,
      {this.biasHist = const [], this.staleTfs = const [], this.history = const [], this.code = ''});
  /// true bila bias DIHITUNG dari data lengkap (termasuk hasil Netral). false pada MENUNGGU DATA: bias tidak dapat diketahui, bukan Netral.
  bool get biasKnown => state != HmtfState.waitingData;
  bool get dataStale => staleTfs.isNotEmpty;
  /// Salinan dengan catatan historis entry terkonfirmasi dari hasil valid sebelumnya (tanpa mengubah isinya).
  /// Riwayat DITOLAK (kosong) bila simbol atau preset hasil asal tidak sama dengan hasil ini, atau hasil asal sendiri tertahan/tanpa data.
  HmtfResult withHistory(HmtfResult? lastValid) {
    final ok = lastValid != null &&
        code.isNotEmpty &&
        lastValid.code == code &&
        lastValid.preset.id == preset.id &&
        lastValid.biasKnown &&
        !lastValid.dataStale;
    final h = ok ? lastValid.setups.where((s) => s.state == HmtfState.entryConfirmed && s.id.startsWith('HMTF:$code:${preset.id}:')).toList() : const <HmtfSetup>[];
    return HmtfResult(preset, params, state, reason, bias, biasEvent, active, setups, biasHist: biasHist, staleTfs: staleTfs, history: h, code: code);
  }
  String get biasName => !biasKnown ? 'Tidak diketahui (data tertahan)' : (bias == 1 ? 'Bullish' : (bias == -1 ? 'Bearish' : 'Netral'));
}

/// Label singkat TF: 60m → H1, 4h → H4, 15m → M15, 5m → M5.
String tfLabelH(String iv) {
  switch (iv) {
    case '60m':
      return 'H1';
    case '4h':
      return 'H4';
    case '1d':
      return 'D1';
    default:
      return iv.endsWith('m') ? 'M${iv.substring(0, iv.length - 1)}' : iv.toUpperCase();
  }
}
