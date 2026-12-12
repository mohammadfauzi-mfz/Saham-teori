// H3.3.4: klasifikasi gap sumber (probe M15 -> M1 -> tick) dan status candle batas (PARTIAL_BOUNDARY_CANDLE). Murni (tanpa jaringan).
// Tidak menyimpulkan penyebab (libur/penutupan/gangguan feed). Tidak mengisi gap, tidak mengubah OHLC, tidak menghapus candle diam-diam.
import 'dart:async';
import 'pagination.dart';

const srcUnavailable = 'SOURCE_UNAVAILABLE';
const unresolvedDataGap = 'UNRESOLVED_DATA_GAP';
const fetchErrorClass = 'FETCH_ERROR';
const unresolvedClass = 'UNRESOLVED';

const partialBoundary = 'PARTIAL_BOUNDARY_CANDLE';
const acceptedBoundary = 'BOUNDARY_COVERAGE_ACCEPTED';
const unverifiedBoundary = 'BOUNDARY_UNVERIFIED';

/// Toleransi cakupan tick pada tepi candle (detik). Disetujui pengguna (H3.3.5); aturan operasional kelayakan data, tidak diubah otomatis.
const boundaryToleranceSec = 60;

class ProbeResult {
  final String source; // M15 | M1 | TICK
  final int inRange, rawTotal;
  final int? firstEpoch, lastEpoch;
  final String? error;
  const ProbeResult(this.source, this.inRange, {this.firstEpoch, this.lastEpoch, this.error, this.rawTotal = 0});
  bool get failed => error != null;
  bool get hasData => !failed && inRange > 0;
  String show() => '$source: ${failed ? 'GALAT $error' : 'dalam_rentang=$inRange dari_mentah=$rawTotal${firstEpoch == null ? '' : ' pertama=$firstEpoch terakhir=$lastEpoch'}'}';
}

/// Hanya epoch di dalam [from, toIncl] yang dihitung (server dapat menggeser awal permintaan ke belakang).
ProbeResult probeFromEpochs(String source, List<int> epochs, int from, int toIncl) {
  final inr = [for (final e in epochs) if (e >= from && e <= toIncl) e]..sort();
  return ProbeResult(source, inr.length, firstEpoch: inr.isEmpty ? null : inr.first, lastEpoch: inr.isEmpty ? null : inr.last, rawTotal: epochs.length);
}

typedef ProbeRunner = Future<ProbeResult> Function(String source);

/// Urutan: M15, lalu M1 (hanya bila M15 kosong), lalu tick (hanya bila M1 kosong). Berhenti bila ada data atau galat.
Future<List<ProbeResult>> probeSequence(ProbeRunner run) async {
  final out = <ProbeResult>[];
  for (final s in const ['M15', 'M1', 'TICK']) {
    final r = await run(s);
    out.add(r);
    if (r.failed || r.hasData) break;
  }
  return out;
}

String classifyGap(List<ProbeResult> probes, {bool paginationIndication = false}) {
  if (paginationIndication) return fetchErrorClass;
  if (probes.isEmpty || probes.any((p) => p.failed)) return unresolvedClass;
  ProbeResult? by(String s) {
    for (final p in probes) {
      if (p.source == s) return p;
    }
    return null;
  }

  final m15 = by('M15'), m1 = by('M1'), tk = by('TICK');
  if (m15 != null && m15.hasData) return fetchErrorClass; // M15 ada di rentang tetapi tidak ada pada seri hasil pagination
  if ((m1 != null && m1.hasData) || (tk != null && tk.hasData)) return unresolvedDataGap;
  if (m15 != null && m1 != null && tk != null) return srcUnavailable;
  return unresolvedClass;
}

class GapVerdict {
  final GapInfo gap;
  final int firstSlot, lastSlot;
  final String cls;
  final List<ProbeResult> probes;
  const GapVerdict(this.gap, this.firstSlot, this.lastSlot, this.cls, this.probes);
  String show() => '$cls slot=${gap.slots} kosong=$firstSlot..$lastSlot probe=[${probes.map((p) => p.show()).join(' | ')}]';
}

class GapResolution {
  final List<GapVerdict> verdicts;
  final List<String> failures;
  const GapResolution(this.verdicts, this.failures);
  bool get ok => failures.isEmpty;
}

/// Mengklasifikasikan setiap gap yang belum terjelaskan oleh daftar disetujui. Hanya SOURCE_UNAVAILABLE yang tidak menggagalkan validasi.
Future<GapResolution> resolveGaps(MergeResult m, Future<List<ProbeResult>> Function(int firstSlot, int lastSlotEnd) probe, {int step = 900}) async {
  final vs = <GapVerdict>[];
  final fails = <String>[];
  for (final g in m.report.gaps.where((g) => g.reason == null)) {
    final first = g.fromEpoch + step, last = g.toEpoch - step;
    final ps = await probe(first, last + step - 1);
    final c = classifyGap(ps);
    vs.add(GapVerdict(g, first, last, c, ps));
    if (c != srcUnavailable) fails.add('gap_$c epoch=$first..$last');
  }
  return GapResolution(vs, fails);
}

/// Kegagalan efektif = kegagalan pagination TANPA 'gap_belum_terjelaskan' (digantikan klasifikasi) + kegagalan klasifikasi gap.
List<String> effectiveFailures(MergeResult m, GapResolution r) =>
    [...m.report.failures.where((f) => !f.startsWith('gap_belum_terjelaskan')), ...r.failures];

class BoundaryFinding {
  final int epoch; // awal bucket candle
  final String side; // before | after
  final String status;
  final int? firstTick, lastTick;
  final int? offsetSec; // before: akhir_bucket - tick_terakhir; after: tick_pertama - awal_bucket
  final String? probe; // status probe tick (TICK_OK | TICK_EMPTY | TICK_NETWORK_ERROR | ...)
  final String? detail;
  const BoundaryFinding(this.epoch, this.side, this.status, this.firstTick, this.lastTick, this.offsetSec, {this.probe, this.detail});
  String show() => 'epoch=$epoch sisi=$side status=$status probe=${probe ?? '-'} tick_pertama=$firstTick tick_terakhir=$lastTick selisih_detik=$offsetSec${detail == null ? '' : ' detail=$detail'}';
}

/// before: cakupan berakhir pada tick terakhir; after: cakupan dimulai pada tick pertama. Parsial bila selisih > [tol].
BoundaryFinding classifyBoundary({required int bucketStart, required String side, int? firstTick, int? lastTick, int step = 900, int tol = boundaryToleranceSec}) {
  final int? off = side == 'before' ? (lastTick == null ? null : bucketStart + step - lastTick) : (firstTick == null ? null : firstTick - bucketStart);
  if (off == null) return BoundaryFinding(bucketStart, side, unverifiedBoundary, firstTick, lastTick, null);
  return BoundaryFinding(bucketStart, side, off > tol ? partialBoundary : acceptedBoundary, firstTick, lastTick, off);
}

/// Candle yang langsung mendahului dan mengikuti setiap gap.
List<MapEntry<int, String>> boundaryTargets(List<GapInfo> gaps) {
  final seen = <String>{};
  final out = <MapEntry<int, String>>[];
  for (final g in gaps) {
    for (final t in [MapEntry(g.fromEpoch, 'before'), MapEntry(g.toEpoch, 'after')]) {
      if (seen.add('${t.key}|${t.value}')) out.add(t);
    }
  }
  return out;
}

/// Epoch candle parsial = candle yang memblokir eligibility event (satu candle dapat memiliki dua sisi). Tidak mengubah seri.
/// BOUNDARY_UNVERIFIED dan kegagalan probe TIDAK masuk himpunan ini: keduanya menggagalkan validasi dataset (lihat [verifyBoundaries]).
Set<int> partialEpochs(List<BoundaryFinding> fs) => {for (final f in fs) if (f.status == partialBoundary) f.epoch};

class TickOhlc {
  final double o, h, l, c;
  final int n;
  const TickOhlc(this.o, this.h, this.l, this.c, this.n);
}

TickOhlc? ohlcFromTicks(List<int> times, List<double> prices) {
  if (times.isEmpty || times.length != prices.length) return null;
  final idx = List<int>.generate(times.length, (i) => i)..sort((a, b) => times[a] != times[b] ? times[a].compareTo(times[b]) : a.compareTo(b));
  var hi = prices[idx.first], lo = prices[idx.first];
  for (final i in idx) {
    if (prices[i] > hi) hi = prices[i];
    if (prices[i] < lo) lo = prices[i];
  }
  return TickOhlc(prices[idx.first], hi, lo, prices[idx.last], times.length);
}


// ---- Probe tick candle batas: setiap keadaan punya status berbeda dan dapat diaudit (H3.3.7) ----
const tickOk = 'TICK_OK'; // bukti tick ada
const tickEmpty = 'TICK_EMPTY'; // respons valid, tidak ada tick dalam bucket (bukti kosong, BUKAN galat)
const tickNetworkError = 'TICK_NETWORK_ERROR';
const tickTimeout = 'TICK_TIMEOUT';
const tickApiLimit = 'TICK_API_LIMIT';
const tickIncomplete = 'TICK_INCOMPLETE'; // respons tidak lengkap: tanpa history.times atau jumlah tick mencapai batas permintaan
const probeFailedBoundary = 'BOUNDARY_PROBE_FAILED';

class TickProbeOutcome {
  final String status;
  final int? first, last;
  final int count;
  final String? detail;
  const TickProbeOutcome(this.status, {this.first, this.last, this.count = 0, this.detail});
  bool get technicalFailure => status == tickNetworkError || status == tickTimeout || status == tickApiLimit || status == tickIncomplete;
}

/// Dilempar oleh sumber tick yang sudah melakukan pagination/pemeriksaan cakupan (tick_fetch.dart) saat cakupan tidak terbukti atau permintaan gagal.
class TickFetchFailure implements Exception {
  final String status, detail;
  const TickFetchFailure(this.status, this.detail);
  @override
  String toString() => '$status: $detail';
}

/// Klasifikasi galat permintaan menjadi status teknis eksplisit.
String classifyRequestError(Object e) {
  final s = '$e'.toLowerCase();
  if (e is TimeoutException || s.contains('timeoutexception') || s.contains('timed out')) return tickTimeout;
  if (s.contains('ratelimit') || s.contains('rate limit') || s.contains('too many')) return tickApiLimit;
  return tickNetworkError;
}

/// [fetch] mengembalikan epoch tick mentah dari `history.times`; null bila respons tidak memuat `history.times` (tidak lengkap); melempar bila permintaan gagal.
/// [serverLimit]: batas tick per respons server (teramati 2000, H3.3.11); respons sebanyak itu tanpa pagination TIDAK dianggap lengkap.
/// [proven]=true hanya bila sumber sudah membuktikan cakupan (fetchTicksComplete); pemeriksaan batas jumlah dilewati.
Future<TickProbeOutcome> probeTicks(Future<List<int>?> Function() fetch, {required int bucket, int step = 900, int cap = 5000, int serverLimit = 2000, bool proven = false}) async {
  List<int>? raw;
  try {
    raw = await fetch();
  } on TickFetchFailure catch (f) {
    return TickProbeOutcome(f.status, detail: f.detail);
  } catch (e) {
    return TickProbeOutcome(classifyRequestError(e), detail: '$e');
  }
  if (raw == null) return const TickProbeOutcome(tickIncomplete, detail: 'respons tanpa history.times');
  final lim = cap < serverLimit ? cap : serverLimit;
  if (!proven && raw.length >= lim) return TickProbeOutcome(tickIncomplete, count: raw.length, detail: 'jumlah tick mencapai batas respons $lim tanpa pembuktian cakupan');
  final inB = [for (final t in raw) if (t >= bucket && t < bucket + step) t]..sort();
  if (inB.isEmpty) return TickProbeOutcome(tickEmpty, detail: 'tick_mentah=${raw.length} dalam_bucket=0');
  return TickProbeOutcome(tickOk, first: inB.first, last: inB.last, count: inB.length);
}

class BoundaryVerification {
  final List<BoundaryFinding> findings;
  final List<String> failures; // tidak kosong => validasi dataset gagal
  const BoundaryVerification(this.findings, this.failures);
  bool get ok => failures.isEmpty;
}

/// Memeriksa setiap candle batas. Aturan: ACCEPTED = dapat dipakai; PARTIAL = memblokir eligibility event; UNVERIFIED (bukti kosong) = gagal validasi;
/// galat/timeout/batas API/respons tidak lengkap = gagal validasi dengan alasan teknis eksplisit. Tidak ada galat yang ditelan.
Future<BoundaryVerification> verifyBoundaries(List<MapEntry<int, String>> targets, Future<List<int>?> Function(int bucket) tickSource, {int step = 900, bool proven = false}) async {
  final fs = <BoundaryFinding>[];
  final fails = <String>[];
  for (final t in targets) {
    final bucket = t.key;
    final o = await probeTicks(() => tickSource(bucket), bucket: bucket, step: step, proven: proven);
    if (o.status == tickOk) {
      final f = classifyBoundary(bucketStart: bucket, side: t.value, firstTick: o.first, lastTick: o.last, step: step);
      fs.add(BoundaryFinding(f.epoch, f.side, f.status, f.firstTick, f.lastTick, f.offsetSec, probe: o.status));
    } else if (o.status == tickEmpty) {
      fs.add(BoundaryFinding(bucket, t.value, unverifiedBoundary, null, null, null, probe: o.status, detail: o.detail));
      fails.add('candle_batas_tidak_terverifikasi epoch=$bucket sisi=${t.value} probe=${o.status}');
    } else {
      fs.add(BoundaryFinding(bucket, t.value, probeFailedBoundary, null, null, null, probe: o.status, detail: o.detail));
      fails.add('probe_tick_gagal epoch=$bucket sisi=${t.value} status=${o.status} detail=${o.detail}');
    }
  }
  return BoundaryVerification(fs, fails);
}
