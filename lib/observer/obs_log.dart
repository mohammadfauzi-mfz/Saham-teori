// Log observasi historis (satu berkas per instrumen) + statistik. Penyimpanan berbasis berkas JSON; direktori diberikan pemanggil (mudah diuji).
import 'dart:convert';
import 'dart:io';
import 'obs_types.dart';

bool obsSealed(ObsSetup s) => s.models.every((m) => m.entry == null || m.outcome != ObsOutcome.open);

class ObsLog {
  final String dir;
  final String prefix; // berkas terpisah per log (mis. log M5 FIRST dan log M15 FALLBACK)
  ObsLog(this.dir, {this.prefix = 'observer'});
  File _f(String code) => File('$dir/${prefix}_${code.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}.json');

  Future<List<ObsSetup>> load(String code) async {
    final f = _f(code);
    if (!await f.exists()) return [];
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (j['code'] != code) return []; // berkas milik instrumen lain: abaikan (tanpa kebocoran state antar-instrumen)
      return [for (final e in (j['items'] as List)) ObsSetup.fromJson(Map<String, dynamic>.from(e as Map))];
    } catch (_) {
      return [];
    }
  }

  /// Gabung tanpa duplikat: identitas = id. Catatan yang sudah final (semua model punya hasil/noFill) tidak ditimpa; yang belum final diperbarui.
  static List<ObsSetup> merge(List<ObsSetup> existing, List<ObsSetup> incoming, {int cap = 3000}) {
    final byId = <String, ObsSetup>{for (final e in existing) e.id: e};
    for (final n in incoming) {
      final old = byId[n.id];
      if (old == null || !obsSealed(old)) byId[n.id] = n;
    }
    final out = byId.values.toList()..sort((a, b) => a.readyT.compareTo(b.readyT));
    return out.length > cap ? out.sublist(out.length - cap) : out;
  }

  Future<List<ObsSetup>> record(String code, List<ObsSetup> incoming) async {
    final merged = merge(await load(code), [for (final s in incoming) if (s.code == code) s]);
    await Directory(dir).create(recursive: true);
    final f = _f(code);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'v': 1, 'code': code, 'items': [for (final s in merged) s.toJson()]}), flush: true);
    await tmp.rename(f.path);
    return merged;
  }
}

// ------------------------------------------------------------------ statistik
class ObsTrade {
  final ObsSetup s;
  final ObsModelSim m;
  const ObsTrade(this.s, this.m);
  double get r => m.r!;
}

/// Hanya trade yang benar-benar selesai (TP/SL/Expired) untuk [model] dan tanda tangan parameter [psig].
List<ObsTrade> obsTrades(List<ObsSetup> all, String model, String psig) {
  final out = <ObsTrade>[];
  for (final s in all) {
    if (s.psig != psig) continue;
    final m = s.model(model);
    if (m != null && m.resolved && m.r != null) out.add(ObsTrade(s, m));
  }
  out.sort((a, b) => (a.m.fillT ?? a.s.readyT).compareTo(b.m.fillT ?? b.s.readyT));
  return out;
}

class ObsStat {
  final int n, wins, losses, tp, sl, expired, maxConsecLoss;
  final double? winRate, profitFactor, expectancy, avgWin, avgLoss, avgMfe, avgMae;
  final double maxDrawdown;
  const ObsStat(this.n, this.wins, this.losses, this.tp, this.sl, this.expired, this.maxConsecLoss, this.winRate, this.profitFactor, this.expectancy, this.avgWin, this.avgLoss, this.avgMfe, this.avgMae,
      this.maxDrawdown);

  /// Kecukupan sampel (bukan klaim keunggulan).
  String get adequacy => n < 30 ? 'Belum memadai (n<30)' : (n < 100 ? 'Terbatas (n<100)' : 'Cukup untuk indikasi awal');
}

ObsStat obsStat(List<ObsTrade> t) {
  var wins = 0, losses = 0, tp = 0, sl = 0, ex = 0, cons = 0, maxCons = 0;
  var sw = 0.0, sl_ = 0.0, sum = 0.0, cum = 0.0, peak = 0.0, dd = 0.0, mfe = 0.0, mae = 0.0;
  var nm = 0;
  for (final x in t) {
    final r = x.r;
    sum += r;
    if (r > 0) {
      wins++;
      sw += r;
      cons = 0;
    } else if (r < 0) {
      losses++;
      sl_ += r;
      cons++;
      if (cons > maxCons) maxCons = cons;
    } else {
      cons = 0;
    }
    switch (x.m.outcome) {
      case ObsOutcome.tp:
        tp++;
        break;
      case ObsOutcome.sl:
        sl++;
        break;
      default:
        ex++;
    }
    cum += r;
    if (cum > peak) peak = cum;
    if (peak - cum > dd) dd = peak - cum;
    if (x.m.mfe != null && x.m.mae != null) {
      mfe += x.m.mfe!;
      mae += x.m.mae!;
      nm++;
    }
  }
  final n = t.length;
  return ObsStat(n, wins, losses, tp, sl, ex, maxCons, n == 0 ? null : wins / n * 100, (losses == 0 || sl_ == 0) ? null : sw / sl_.abs(), n == 0 ? null : sum / n, wins == 0 ? null : sw / wins,
      losses == 0 ? null : sl_ / losses, nm == 0 ? null : mfe / nm, nm == 0 ? null : mae / nm, dd);
}

/// Pemisahan kronologis: [ratio] pertama = in-sample, sisanya out-of-sample (tidak diacak).
({List<ObsTrade> inS, List<ObsTrade> outS}) obsSplit(List<ObsTrade> t, {double ratio = 0.7}) {
  final k = (t.length * ratio).floor();
  return (inS: t.sublist(0, k), outS: t.sublist(k));
}

/// Statistik per segmen. Kunci = nama segmen.
Map<String, ObsStat> obsSegments(List<ObsTrade> t) {
  List<ObsTrade> f(bool Function(ObsSetup) w) => [for (final x in t) if (w(x.s)) x];
  return {
    'Reversal': obsStat(f((s) => s.kind == 'REVERSAL')),
    'Continuation': obsStat(f((s) => s.kind == 'CONTINUATION')),
    'Fresh OB': obsStat(f((s) => s.obState == 'Fresh')),
    'Mitigated OB': obsStat(f((s) => s.obState == 'Mitigated')),
    'Dengan sweep': obsStat(f((s) => s.sweep)),
    'Tanpa sweep': obsStat(f((s) => !s.sweep)),
    'Sesi Asia': obsStat(f((s) => s.session == 'Asia')),
    'Sesi London': obsStat(f((s) => s.session == 'London')),
    'Sesi New York': obsStat(f((s) => s.session == 'New York')),
  };
}
