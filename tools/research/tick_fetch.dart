// H3.3.11: pengambilan tick lengkap untuk satu interval [start, end] (inklusif) dengan bukti cakupan. Murni (tanpa jaringan; sumber disuntikkan).
// Semantik API (audit H3.3.11, run CI 48954037423 dan 48954707410): start dan end inklusif; count mengembalikan tick TERAKHIR (<= end) dalam jendela; batas server 2000 tick;
// start > end = galat InvalidStartEnd; jendela kosong mengembalikan hingga 2000 tick SEBELUM start (bukan daftar kosong); urutan menaik ketat; tidak teramati >1 tick per epoch
// (tidak dapat dikesampingkan, sehingga seluruh tick pada epoch yang sama dipertahankan). Tidak ada identitas unik per tick dari API.
import 'gaps.dart';

/// Batas tick per respons yang teramati pada server (dapat dikonfigurasi).
const defaultTickLimit = 2000;

class Tick {
  final int t;
  final double p;
  const Tick(this.t, this.p);
  @override
  bool operator ==(Object o) => o is Tick && o.t == t && o.p == p;
  @override
  int get hashCode => Object.hash(t, p);
  @override
  String toString() => '$t:$p';
}

class TickPage {
  final List<int> times;
  final List<double> prices;
  const TickPage(this.times, this.prices);
}

/// Satu permintaan ke API: null = respons tanpa history.times/prices. Melempar bila permintaan gagal.
typedef TickPageFetch = Future<TickPage?> Function(int start, int end, int count);

class TickFetchResult {
  final String status; // TICK_OK | TICK_EMPTY | TICK_INCOMPLETE | TICK_NETWORK_ERROR | TICK_TIMEOUT | TICK_API_LIMIT
  final List<Tick> ticks; // menaik menurut epoch; urutan dalam epoch sama dipertahankan seperti diterima (atau kanonik bila API tidak berurutan)
  final int pages, requests;
  final bool orderedByApi; // hasil pemeriksaan nyata: false bila SETIDAKNYA satu respons tidak menaik menurut epoch (urutan dalam epoch tidak diperiksa di sini)
  final int intraEpochOrderChecked; // jumlah kelompok epoch multi-tick yang urutannya dibandingkan antara dua respons (kelompok overlap)
  final bool intraEpochOrderStable; // false bila ada kelompok overlap yang urutannya berbeda antarrespons (urutan dalam epoch dari API tidak dapat dipercaya)
  final int multiTickEpochs; // jumlah epoch dengan >1 tick pada hasil akhir
  final String? detail;
  const TickFetchResult(this.status, this.ticks, this.pages, this.requests,
      {this.orderedByApi = true, this.intraEpochOrderChecked = 0, this.intraEpochOrderStable = true, this.multiTickEpochs = 0, this.detail});
  /// Selalu false: bagian dalam interval (di antara tick pertama dan terakhir, di luar kelompok epoch overlap) tidak dapat dibuktikan lengkap oleh API.
  bool get interiorVerified => false;
  /// Yang benar-benar dibuktikan bila status OK.
  String get proof => 'ujung awal/akhir interval (komplemen kosong) dan kelompok epoch pada sambungan halaman; bagian dalam tidak dapat dibuktikan; urutan dalam epoch kanonik (epoch, harga)';
  bool get ok => status == tickOk;
  bool get empty => status == tickEmpty;
  bool get failed => !ok && !empty;
}

class _Fail implements Exception {
  final String status, detail;
  const _Fail(this.status, this.detail);
}

class _Q {
  final List<Tick> inWin; // kanonik: epoch lalu harga
  final List<Tick> rawIn; // urutan asli respons (hanya dalam jendela)
  final int raw, outside;
  final bool ordered;
  const _Q(this.inWin, this.rawIn, this.raw, this.outside, this.ordered);
}

/// Mengambil seluruh tick pada [start, end]. Tidak pernah menganggap respons < [limit] lengkap tanpa pemeriksaan komplemen, dan tidak pernah menganggap
/// respons >= [limit] lengkap. Kegagalan teknis/ketidaklengkapan menghasilkan status eksplisit; tidak ada galat yang ditelan.
Future<TickFetchResult> fetchTicksComplete(TickPageFetch fetch, {required int start, required int end, int limit = defaultTickLimit, int maxPages = 64, bool checkComplement = true}) async {
  if (start > end) throw ArgumentError('start > end');
  if (limit < 2) throw ArgumentError('limit harus >= 2');
  var requests = 0, pages = 0;
  var orderedAll = true;

  Future<_Q> query(int s, int e, int c) async {
    requests++;
    TickPage? pg;
    try {
      pg = await fetch(s, e, c);
    } catch (err) {
      throw _Fail(classifyRequestError(err), '$err');
    }
    if (pg == null) throw const _Fail(tickIncomplete, 'respons tanpa history.times/prices');
    if (pg.times.length != pg.prices.length) throw _Fail(tickIncomplete, 'panjang times=${pg.times.length} != prices=${pg.prices.length}');
    final all = [for (var i = 0; i < pg.times.length; i++) Tick(pg.times[i], pg.prices[i])];
    var ordered = true;
    for (var i = 1; i < all.length; i++) {
      if (all[i].t < all[i - 1].t) ordered = false;
    }
    if (!ordered) orderedAll = false;
    final rawIn = [for (final k in all) if (k.t >= s && k.t <= e) k];
    final inw = [...rawIn]..sort((a, b) => a.t != b.t ? a.t.compareTo(b.t) : a.p.compareTo(b.p)); // selalu kanonik: hasil tidak bergantung pada urutan respons
    return _Q(inw, rawIn, all.length, all.length - inw.length, ordered);
  }

  var orderChecked = 0;
  var orderStable = true;
  TickFetchResult out(String status, List<Tick> ticks, {String? detail}) {
    var multi = 0;
    for (var i = 1; i < ticks.length; i++) {
      if (ticks[i].t == ticks[i - 1].t && (i == 1 || ticks[i - 2].t != ticks[i].t)) multi++;
    }
    return TickFetchResult(status, ticks, pages, requests,
        orderedByApi: orderedAll, intraEpochOrderChecked: orderChecked, intraEpochOrderStable: orderStable, multiTickEpochs: multi, detail: detail);
  }

  try {
    var acc = <Tick>[];
    var e = end;
    int? prevMin;
    var prevRawGroup = <Tick>[]; // urutan asli kelompok epoch tepi dari halaman sebelumnya
    while (true) {
      if (pages >= maxPages) throw _Fail(tickIncomplete, 'batas halaman $maxPages tercapai sebelum cakupan terbukti');
      final r = await query(start, e, limit);
      pages++;
      final full = r.raw >= limit;
      if (r.inWin.isEmpty) {
        if (prevMin != null) throw _Fail(tickIncomplete, 'halaman overlap kosong padahal tick epoch $prevMin ada (respons tidak konsisten)');
        break; // jendela kosong yang valid (respons mungkin berisi tick sebelum start; diabaikan)
      }
      if (full && r.outside > 0) throw _Fail(tickIncomplete, 'respons penuh ($limit) bercampur ${r.outside} tick di luar jendela; cakupan tidak dapat dibuktikan');
      final mn = r.inWin.first.t;
      if (prevMin != null) {
        // kelompok epoch tepi dari halaman sebelumnya (parsial) harus merupakan bagian dari kelompok penuh pada halaman ini; lalu diganti.
        final oldG = [for (final k in acc) if (k.t == prevMin) k];
        final newG = [for (final k in r.inWin) if (k.t == prevMin) k];
        final pool = <Tick, int>{};
        for (final k in newG) {
          pool[k] = (pool[k] ?? 0) + 1;
        }
        for (final k in oldG) {
          final n = pool[k] ?? 0;
          if (n == 0) throw _Fail(tickIncomplete, 'tick ${k.t}:${k.p} pada epoch overlap hilang/berubah di halaman berikutnya');
          pool[k] = n - 1;
        }
        // urutan dalam epoch: kelompok lama (parsial = tick terakhir epoch) harus berupa sufiks urutan kelompok baru; bila tidak, urutan dari API tidak stabil
        final newRaw = [for (final k in r.rawIn) if (k.t == prevMin) k];
        if (newRaw.length > 1 || prevRawGroup.length > 1) {
          orderChecked++;
          final off = newRaw.length - prevRawGroup.length;
          var same = off >= 0;
          for (var i = 0; same && i < prevRawGroup.length; i++) {
            if (newRaw[off + i] != prevRawGroup[i]) same = false;
          }
          if (!same) orderStable = false;
        }
        acc = [...r.inWin, ...acc.where((k) => k.t != prevMin)];
      } else {
        acc = [...r.inWin];
      }
      if (!full) break; // < limit tick pada [start, e]: seluruh jendela ini sudah dikembalikan
      if (prevMin != null && mn >= prevMin) throw _Fail(tickIncomplete, 'pagination tanpa kemajuan (epoch tertua $mn >= $prevMin); kelompok epoch mungkin >= $limit tick');
      prevMin = mn;
      prevRawGroup = [for (final k in r.rawIn) if (k.t == mn) k];
      e = mn; // inklusif: kelompok epoch tepi diambil ulang secara utuh
    }
    if (acc.isEmpty) return out(tickEmpty, const [], detail: 'respons valid: tidak ada tick dalam [$start,$end]');
    for (var i = 1; i < acc.length; i++) {
      if (acc[i].t < acc[i - 1].t) throw const _Fail(tickIncomplete, 'hasil gabungan tidak menaik');
    }
    if (checkComplement) {
      final first = acc.first.t, last = acc.last.t;
      if (first > start) {
        final q = await query(start, first - 1, 1);
        if (q.inWin.isNotEmpty) throw _Fail(tickIncomplete, 'komplemen awal [$start,${first - 1}] tidak kosong: ada tick epoch ${q.inWin.last.t}');
      }
      if (last < end) {
        final q = await query(last + 1, end, 1);
        if (q.inWin.isNotEmpty) throw _Fail(tickIncomplete, 'komplemen akhir [${last + 1},$end] tidak kosong: ada tick epoch ${q.inWin.last.t}');
      }
    }
    return out(tickOk, acc);
  } on _Fail catch (f) {
    return out(f.status, const [], detail: f.detail);
  }
}
