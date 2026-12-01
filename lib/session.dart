// data.dart tidak dibutuhkan di sini

/// Hasil analisis sesi pasar forex/emas untuk satu instrumen pada satu waktu.
class FxSession {
  final String name; // sesi aktif
  final String quality; // Sangat ramai | Ramai | Sedang | Sepi | Rollover
  final int penalty; // pengurang skor setup
  final String detail; // penjelasan untuk instrumen ini
  final String next; // sesi / jendela berikutnya
  final String tip;
  final bool summer;
  final List<List<String>> table; // [nama, jam mulai-selesai (waktu lokal HP)]
  FxSession(this.name, this.quality, this.penalty, this.detail, this.next, this.tip, this.summer, this.table);
  String get short => '$name • $quality';
}

String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Waktu sesi mengikuti jam musim dingin (Nov–Mar) atau musim panas (Apr–Okt, pendekatan per bulan).
/// Sydney 22–07, Tokyo 00–09, London 08–17, New York 13–22 (UTC, musim dingin); musim panas London/NY maju 1 jam.
FxSession fxSession(String code, DateTime nowUtc) {
  final u = nowUtc.toUtc();
  final summer = u.month >= 4 && u.month <= 10;
  final s = summer ? 1 : 0;
  final h = u.hour + u.minute / 60.0;
  final lo = 8.0 - s, lc = 17.0 - s, no = 13.0 - s, nc = 22.0 - s;
  final roll = 22.0 - s; // rollover broker ≈ penutupan NY (±1 jam spread melebar)

  final asiaPair = code.contains('JPY') || code.contains('AUD') || code.contains('NZD');
  final euPair = code.contains('EUR') || code.contains('GBP') || code.contains('CHF');
  final gold = code.startsWith('XAU') || code.startsWith('XAG');

  String name, q, detail, tip;
  var pen = 0;
  if (h >= roll && h < roll + 1) {
    name = 'Rollover';
    q = 'Rollover';
    pen = 10;
    detail = 'Pergantian hari broker: spread melebar dan harga bisa melompat tanpa makna teknikal.';
    tip = 'Hindari entry dan jangan menaruh SL ketat; tunggu spread normal.';
  } else if (h >= no && h < lc) {
    name = 'London + New York';
    q = 'Sangat ramai';
    detail = 'Dua pusat pasar buka bersamaan: likuiditas dan volatilitas tertinggi hari ini'
        '${gold ? ', emas biasanya paling aktif di sini' : ''}.';
    tip = 'Jendela terbaik untuk setup SMC. Pergerakan sering besar dan cepat: patuhi SL.';
  } else if (h >= lo && h < no) {
    name = 'London';
    final kz = h < lo + 3;
    q = kz ? 'Sangat ramai' : 'Ramai';
    detail = kz
        ? 'Awal London (killzone): sering menyapu high/low sesi Asia (AsH/AsL) lalu berbalik atau melanjutkan tren.'
        : 'London berjalan: arah hari biasanya sudah terbentuk${euPair || gold ? ' dan ${code.substring(0, 3)} aktif' : ''}.';
    tip = kz
        ? 'Perhatikan sapuan AsH/AsL; setup yang searah bias timeframe besar setelah sapuan lebih layak.'
        : 'Cari pullback ke zona searah tren London; hindari mengejar harga.';
    if (asiaPair && !code.startsWith('USD')) {
      pen = 0;
    }
  } else if (h >= lc && h < nc) {
    name = 'New York';
    final late = h >= nc - 3;
    q = late ? 'Sedang' : 'Ramai';
    pen = late ? 5 : 0;
    detail = late
        ? 'New York menjelang tutup: volume menurun, harga cenderung melambat atau konsolidasi.'
        : 'London sudah tutup, New York masih aktif${code.contains('USD') || gold ? ' (USD & emas bereaksi pada data AS)' : ''}.';
    tip = late ? 'Hindari setup baru yang butuh waktu lama; ambil profit lebih cepat.' : 'Reaksi terhadap berita AS bisa tajam: cek kalender.';
  } else {
    // Asia (Sydney/Tokyo): 22:00-08:00 UTC, di luar jendela London/NY
    final tokyo = h >= 0 && h < 9;
    name = tokyo ? 'Tokyo (Asia)' : 'Sydney';
    if (asiaPair) {
      q = 'Ramai';
      pen = 0;
      detail = 'Pasangan ${code.replaceAll('/', '')} berbasis JPY/AUD/NZD aktif di sesi Asia.';
      tip = 'Gerakan lebih tenang daripada London; setup berbasis range Asia lebih sering bekerja.';
    } else {
      q = 'Sepi';
      pen = 10;
      detail = 'Sesi Asia: ${gold ? 'emas' : 'pasangan ini'} cenderung sempit dan spread lebih lebar.';
      tip = 'Anggap high/low Asia sebagai likuiditas yang akan disapu saat London; jangan memaksa entry di tengah range.';
    }
  }

  // Jendela berikutnya (waktu lokal HP).
  DateTime at(double hh) {
    var t = DateTime.utc(u.year, u.month, u.day).add(Duration(minutes: (hh * 60).round()));
    if (!t.isAfter(u)) t = t.add(const Duration(days: 1));
    return t;
  }

  final cands = <String, DateTime>{
    'Killzone London': at(lo),
    'London + New York': at(no),
    'New York': at(lc),
    'Rollover': at(roll),
  };
  final nx = cands.entries.reduce((a, b) => a.value.isBefore(b.value) ? a : b);
  final mins = nx.value.difference(u).inMinutes;
  final nextTxt = '${nx.key} mulai ${_hm(nx.value.toLocal())} (${mins >= 60 ? '${mins ~/ 60} j ${mins % 60} mnt' : '$mins mnt'} lagi)';

  String rng(double a, double b) {
    DateTime d(double x) => DateTime.utc(u.year, u.month, u.day).add(Duration(minutes: (x * 60).round())).toLocal();
    return '${_hm(d(a))}–${_hm(d(b >= 24 ? b - 24 : b))}';
  }

  final table = [
    ['Tokyo (Asia)', rng(0, 9)],
    ['London', rng(lo, lc)],
    ['New York', rng(no, nc)],
    ['London + New York (terbaik)', rng(no, lc)],
    ['Killzone London', rng(lo, lo + 3)],
    ['Killzone New York', rng(no - 1, no + 2)],
  ];
  return FxSession(name, q, pen, detail, nextTxt, tip, summer, table);
}
