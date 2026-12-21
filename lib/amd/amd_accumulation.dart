import '../data.dart' show Candle, ivDur;
import '../smc.dart' show atrAtIndex, EqLevel;
import 'amd_params.dart';

/// AMD Tahap 1 - deteksi ACCUMULATION (range). OBSERVASIONAL: fungsi murni, tanpa jaringan, tanpa jam perangkat, tidak mengubah
/// data/analisis SMC, tidak menghasilkan sinyal BUY/SELL.
///
/// Definisi status (bukan status trading):
/// - DEVELOPING : jendela [minBars] candle memenuhi lebar (relatif ATR), anti-tren (drift), sideways (penyeberangan garis tengah),
///                dan kompresi volatilitas. Batas belum cukup diuji. Bukti struktural saja; BUKAN konfirmasi. Batas waktu
///                [AmdParams.developMaxBars] candle sejak terdeteksi; lewat itu dilepas (INVALIDATED 'unconfirmed').
/// - CONFIRMED  : DEVELOPING + batas atas DAN bawah masing-masing diuji >= [AmdParams.minTouches] kali. Batas dibekukan.
/// - INVALIDATED: range berakhir. Alasan: 'breakout' (close tetap di luar batas+buffer sampai candle ke-sweepSlowMax sesudah breach),
///                'gap' (candle tidak berurutan), 'width' (melebar melewati batas), 'unconfirmed' (DEVELOPING melewati developMaxBars),
///                'stale' (melewati maxBars). Setelah berakhir, tracker bebas penuh: range baru hanya perlu jendela yang seluruhnya sesudah
///                candle akhir/breach (tidak ada status yang tertinggal).
///
/// Kausalitas: hasil pada [asOf] hanya bergantung pada d[0..asOf]. Awal range dikunci saat DEVELOPING pertama (id tidak bergeser).
/// Close kembali ke dalam sebelum batas waktu BUKAN invalidasi (kandidat sweep); hanya dicatat sebagai [AmdRange.probes].
enum AmdAccStatus { developing, confirmed, invalidated }

class AmdAccEvent {
  final String id, type; // type: DEVELOPING | CONFIRMED | INVALIDATED
  final int knownIdx; // candle saat bukti benar-benar tersedia
  final DateTime knownT; // waktu CLOSE candle itu
  const AmdAccEvent(this.id, this.type, this.knownIdx, this.knownT);
  Map<String, Object?> toMap() => {'id': id, 'type': type, 'knownIdx': knownIdx, 'knownT': knownT.toUtc().millisecondsSinceEpoch};
}

class AmdRange {
  final String id, tf;
  final int startIdx, detectedIdx; // awal jendela (dikunci), candle saat pertama terdeteksi
  final DateTime startT;
  double hi, lo;
  final double atrRef; // ATR(14) titik-waktu sebelum jendela (dibekukan)
  final double widthAtr, compression, drift; // saat terdeteksi
  final int midCross;
  AmdAccStatus status = AmdAccStatus.developing;
  int touchesHi = 0, touchesLo = 0;
  int probes = 0; // wick melewati batas / close di luar lalu kembali (kandidat sweep; bukan keputusan)
  int expansions = 0; // perluasan batas selama DEVELOPING
  int? confirmedIdx, endIdx, breachIdx;
  String? endReason;
  bool eqHi = false, eqLo = false; // bukti tambahan EQH/EQL terkonfirmasi dekat batas (bukan syarat)
  final List<AmdAccEvent> events = [];

  AmdRange(this.id, this.tf, this.startIdx, this.detectedIdx, this.startT, this.hi, this.lo, this.atrRef, this.widthAtr, this.compression,
      this.drift, this.midCross);

  bool get eqSupport => eqHi || eqLo;
  double get width => hi - lo;
  bool get active => status != AmdAccStatus.invalidated;

  Map<String, Object?> toMap() => {
        'id': id,
        'tf': tf,
        'startIdx': startIdx,
        'detectedIdx': detectedIdx,
        'hi': hi,
        'lo': lo,
        'atrRef': atrRef,
        'widthAtr': widthAtr,
        'compression': compression,
        'drift': drift,
        'midCross': midCross,
        'status': status.name,
        'touchesHi': touchesHi,
        'touchesLo': touchesLo,
        'probes': probes,
        'expansions': expansions,
        'confirmedIdx': confirmedIdx,
        'endIdx': endIdx,
        'breachIdx': breachIdx,
        'endReason': endReason,
        'eqHi': eqHi,
        'eqLo': eqLo,
        'events': [for (final e in events) e.toMap()],
      };
}

class AmdAccResult {
  final int asOf; // indeks candle selesai terakhir yang dipakai (-1 = tidak ada data)
  final DateTime? asOfT;
  final AmdRange? active; // range DEVELOPING/CONFIRMED pada asOf (maksimal satu)
  final List<AmdRange> ended; // range yang sudah INVALIDATED dalam rentang replay
  final String paramsFingerprint;
  const AmdAccResult(this.asOf, this.asOfT, this.active, this.ended, this.paramsFingerprint);
  Map<String, Object?> toMap() => {
        'asOf': asOf,
        'asOfT': asOfT?.toUtc().millisecondsSinceEpoch,
        'active': active?.toMap(),
        'ended': [for (final r in ended) r.toMap()],
        'params': paramsFingerprint,
      };
}

class _Live {
  final AmdRange r;
  int lastHi = -1000000000, lastLo = -1000000000;
  int outSide = 0; // 1 = close di atas batas+buffer, -1 = di bawah, 0 = di dalam
  int outAt = -1; // candle breach pertama pada rangkaian di luar
  _Live(this.r);
}

double _tr(List<Candle> d, int j) {
  final a = d[j].h - d[j].l, b = (d[j].h - d[j - 1].c).abs(), c = (d[j].l - d[j - 1].c).abs();
  return a > b ? (a > c ? a : c) : (b > c ? b : c);
}

bool _contiguous(List<Candle> d, int a, int b, Duration dur) {
  for (var j = a + 1; j <= b; j++) {
    if (d[j].t.difference(d[j - 1].t) != dur) return false;
  }
  return true;
}

String _idOf(String tf, DateTime startT) => 'AMD:ACC:$tf:${startT.toUtc().millisecondsSinceEpoch ~/ 1000}';

/// Replay Accumulation atas d[from..asOf]. [d] harus candle SELESAI (urut waktu). [asOf] default = candle terakhir (dibatasi ke akhir data).
/// [from]: indeks awal pencarian jendela (untuk uji kestabilan titik awal; default 0). [eq]: klaster EQH/EQL dari analisis SMC (opsional,
/// hanya bukti tambahan dan hanya yang sudah terkonfirmasi pada asOf).
AmdAccResult amdAccumulation(List<Candle> d,
    {required String tf, int? asOf, int from = 0, AmdParams p = const AmdParams(), List<EqLevel> eq = const []}) {
  if (d.isEmpty) return AmdAccResult(-1, null, null, const [], p.fingerprint);
  final dur = ivDur(tf);
  var last = asOf ?? d.length - 1;
  if (last > d.length - 1) last = d.length - 1;
  if (last < 0) return AmdAccResult(-1, null, null, const [], p.fingerprint);

  _Live? cur;
  final ended = <AmdRange>[];
  var cooldown = -1; // jendela baru harus dimulai SESUDAH indeks ini (tidak memakai ulang candle range yang berakhir)

  AmdAccEvent ev(AmdRange r, String type, int idx) =>
      AmdAccEvent('${r.id}:$type', type, idx, d[idx].t.add(dur));

  void end(int i, String reason, int newCooldown, {int? breach}) {
    final r = cur!.r;
    r.status = AmdAccStatus.invalidated;
    r.endIdx = i;
    r.endReason = reason;
    r.breachIdx = breach;
    r.events.add(ev(r, 'INVALIDATED', i));
    ended.add(r);
    cur = null;
    cooldown = newCooldown;
  }

  for (var i = 0; i <= last; i++) {
    if (cur == null) {
      // ---- pencarian range baru: jendela [s..i] ----
      final s = i - p.minBars + 1;
      final b0 = s - p.baseBars;
      if (s < from || b0 < 1 || s <= cooldown) continue;
      if (!_contiguous(d, b0 - 1, i, dur)) continue; // gap memutus jendela dan baseline (tidak diisi)
      final a = atrAtIndex(d, s - 1);
      if (!(a > 0)) continue;
      var hi = d[s].h, lo = d[s].l;
      for (var j = s + 1; j <= i; j++) {
        if (d[j].h > hi) hi = d[j].h;
        if (d[j].l < lo) lo = d[j].l;
      }
      final w = hi - lo;
      if (!(w > 0)) continue;
      final wa = w / a;
      if (wa < p.widthAtrMin || wa > p.widthAtrMax) continue;
      final drift = (d[i].c - d[s].c).abs() / w;
      if (drift > p.driftMax) continue;
      final mid = (hi + lo) / 2;
      var cross = 0;
      bool? prev;
      for (var j = s; j <= i; j++) {
        final up = d[j].c >= mid;
        if (prev != null && up != prev) cross++;
        prev = up;
      }
      if (cross < p.minMidCross) continue;
      var sw = 0.0, sb = 0.0;
      for (var j = s; j <= i; j++) {
        sw += _tr(d, j);
      }
      for (var j = b0; j < s; j++) {
        sb += _tr(d, j);
      }
      final mw = sw / p.minBars, mb = sb / p.baseBars;
      if (!(mb > 0)) continue;
      final comp = mw / mb;
      if (comp > p.compression) continue;

      final startT = d[s].t;
      final r = AmdRange(_idOf(tf, startT), tf, s, i, startT, hi, lo, a, wa, comp, drift, cross);
      final live = _Live(r);
      final tol = p.touchTolAtr * a;
      for (var j = s; j <= i; j++) {
        if (d[j].h >= hi - tol && j - live.lastHi >= p.minTouchGap) {
          r.touchesHi++;
          live.lastHi = j;
        }
        if (d[j].l <= lo + tol && j - live.lastLo >= p.minTouchGap) {
          r.touchesLo++;
          live.lastLo = j;
        }
      }
      r.events.add(ev(r, 'DEVELOPING', i));
      if (r.touchesHi >= p.minTouches && r.touchesLo >= p.minTouches) {
        r.status = AmdAccStatus.confirmed;
        r.confirmedIdx = i;
        r.events.add(ev(r, 'CONFIRMED', i));
      }
      cur = live;
      continue;
    }

    // ---- pelacakan range aktif pada candle i ----
    final live = cur!;
    final r = live.r;
    if (d[i].t.difference(d[i - 1].t) != dur) {
      end(i, 'gap', i);
      continue;
    }
    final a = r.atrRef, buf = p.closeBufAtr * a, tol = p.touchTolAtr * a, ex = p.edgeStabilityAtr * a;
    final c = d[i].c;
    final out = c > r.hi + buf ? 1 : (c < r.lo - buf ? -1 : 0);
    if (out != 0) {
      if (live.outSide != out) {
        live.outSide = out;
        live.outAt = i;
      }
      if (i - live.outAt >= p.sweepSlowMax) {
        end(i, 'breakout', live.outAt, breach: live.outAt);
        continue;
      }
    } else {
      if (live.outSide != 0) r.probes++; // close kembali ke dalam sebelum batas waktu: kandidat sweep
      live.outSide = 0;
      live.outAt = -1;
      if (d[i].h > r.hi) {
        if (r.status == AmdAccStatus.developing && d[i].h - r.hi <= ex) {
          r.hi = d[i].h;
          r.expansions++;
        } else {
          r.probes++;
        }
      }
      if (d[i].l < r.lo) {
        if (r.status == AmdAccStatus.developing && r.lo - d[i].l <= ex) {
          r.lo = d[i].l;
          r.expansions++;
        } else {
          r.probes++;
        }
      }
      if (r.hi - r.lo > p.widthAtrMax * a) {
        end(i, 'width', i);
        continue;
      }
    }
    if (d[i].h >= r.hi - tol && d[i].c <= r.hi && i - live.lastHi >= p.minTouchGap) {
      r.touchesHi++;
      live.lastHi = i;
    }
    if (d[i].l <= r.lo + tol && d[i].c >= r.lo && i - live.lastLo >= p.minTouchGap) {
      r.touchesLo++;
      live.lastLo = i;
    }
    if (r.status == AmdAccStatus.developing && r.touchesHi >= p.minTouches && r.touchesLo >= p.minTouches) {
      r.status = AmdAccStatus.confirmed;
      r.confirmedIdx = i;
      r.events.add(ev(r, 'CONFIRMED', i));
    }
    if (r.status == AmdAccStatus.developing && i - r.detectedIdx >= p.developMaxBars) {
      end(i, 'unconfirmed', i);
      continue;
    }
    if (i - r.startIdx + 1 > p.maxBars) {
      end(i, 'stale', i);
    }
  }

  final active = cur?.r;

  // bukti tambahan EQH/EQL: hanya yang sudah terkonfirmasi pada waktu evaluasi range (tidak memengaruhi status)
  if (eq.isNotEmpty) {
    for (final r in [...ended, if (active != null) active]) {
      final lim = r.endIdx ?? last;
      for (final e in eq) {
        if (e.confirmedAt > lim) continue;
        final tolE = p.eqBonusAtr * r.atrRef;
        if (e.high && (e.level - r.hi).abs() <= tolE) r.eqHi = true;
        if (!e.high && (e.level - r.lo).abs() <= tolE) r.eqLo = true;
      }
    }
  }
  return AmdAccResult(last, d[last].t.add(dur), active, ended, p.fingerprint);
}
