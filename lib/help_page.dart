import 'package:flutter/material.dart';

class _Sec {
  final String title;
  final List<List<String>> items; // [judul, isi]
  const _Sec(this.title, this.items);
}

const _secs = <_Sec>[
  _Sec('1. Mulai cepat (untuk pemula)', [
    ['Langkah singkat',
        '1) Ketik kode instrumen (mis. XAUUSD, EURUSD, BBCA) lalu tekan Muat.\n2) Pilih timeframe (15 mnt untuk trading harian cepat, 1 jam/harian untuk lebih tenang).\n3) Baca kalimat "Apa yang sebaiknya dilakukan?" di kartu SMC.\n4) Jika status SIAP: lihat Entry, SL, TP, hitung lot dengan tombol "Hitung lot dari setup SMC", lalu kunci setup.\n5) Jika belum SIAP: tunggu. Tidak entry juga keputusan yang benar.'],
    ['Aturan emas',
        'Risiko maksimal 1% modal per transaksi. Selalu pakai Stop Loss. Jangan menambah posisi saat rugi. Berhenti bila batas rugi harian tercapai. Gunakan akun demo dulu sampai hasil uji maju meyakinkan.'],
    ['Penting dipahami',
        'Aplikasi ini alat bantu analisis, bukan jaminan untung. Sebagian besar trader ritel merugi. Tidak ada sinyal yang selalu benar; yang menentukan adalah disiplin dan manajemen risiko.'],
  ]),
  _Sec('2. Menu & layar', [
    ['Analisis', 'Halaman utama: chart, ringkasan teori teknikal, kartu SMC, rekomendasi, backtest. Bagian-bagiannya bisa dibuka/ditutup dan diurutkan lewat tombol tata letak.'],
    ['Watchlist', 'Daftar instrumen favorit. Di bar atas ada ikon Jurnal, Uji maju (centang), dan Notifikasi sinyal.'],
    ['Portofolio', 'Catatan kepemilikan saham dan untung/rugi.'],
    ['Screener', 'Menyaring saham berdasarkan kondisi teknikal.'],
    ['Teori', 'Penjelasan teori dan riwayat pembaruan fitur.'],
    ['Ikon di bar atas Analisis', 'Bintang = tambah ke watchlist, tanda tanya = bantuan ini, roda gigi = pengaturan (modal, risiko, spread, sensitivitas swing, ukuran indikator melayang).'],
  ]),
  _Sec('3. Istilah SMC (Smart Money Concept)', [
    ['Struktur / Trend', 'Arah harga dilihat dari rangkaian puncak dan lembah. Bullish = naik (puncak & lembah makin tinggi), Bearish = turun.'],
    ['BOS (Break of Structure)', 'Harga menembus puncak/lembah sebelumnya SEARAH tren: tanda tren berlanjut.'],
    ['Fibonacci & fase bulan (ala Astronacci)', 'Fibonacci retracement (0,236 / 0,382 / 0,5 / 0,618 / 0,786) menandai area koreksi dari kaki harga terakhir; 0,5–0,618 disebut golden zone. Ekstensi 1,272 dan 1,618 dipakai sebagai proyeksi target. Metode Astronacci menambahkan "time trading" memakai siklus bulan. Di aplikasi: chip "Fib" dan "Bulan" di grafik, serta kartu SMC bagian "Fibonacci & fase bulan" yang juga menguji apakah pivot harga benar-benar sering jatuh dekat bulan baru/purnama pada data yang sedang dibuka. Itu uji sederhana, bukan bukti.'],
    ['MSS / CHoCH (Market Structure Shift)', 'Di aplikasi disebut MSS (sama dengan CHoCH). Penembusan berlawanan arah tren: tanda awal tren mungkin berbalik. Dipakai sebagai konfirmasi entry di timeframe kecil.'],
    ['OB (Order Block)', 'Candle terakhir berlawanan arah sebelum harga bergerak kuat. Dianggap zona tempat pelaku besar menaruh order; harga sering kembali menguji zona ini.'],
    ['FVG (Fair Value Gap)', 'Celah antar candle akibat gerakan cepat. Harga sering kembali menutup sebagian celah ini.'],
    ['BISI / SIBI (istilah ICT)', 'BISI = FVG bullish (celah naik, area dukungan), SIBI = FVG bearish (celah turun, area resisten). Di chart aplikasi tampil sebagai FVG+ dan FVG−.'],
    ['Alur ICT ala video (bias → entry → kejar → stop)', 'Bias: tentukan arah dulu (mis. ke atas). Entry: setelah MSS yang membentuk ITL (intermediate-term low), beli saat SIBI ke-invers (IFVG) ditutup candle. Kejar: bila EQH diambil dan harga turun tanpa membentuk SIBI baru, boleh beli lagi di BISI terakhir selama RR masih positif. Stop: SL di bawah low terakhir; bila tertembus, itu tanda level tadi bukan dukungan. Aplikasi mencatat "IFVG baru terbentuk" sebagai catatan dan sebagai faktor yang diuji di Uji maju; alur lengkapnya tidak otomatis.'],
    ['IFVG (Inverse FVG)', 'FVG yang ditembus oleh PENUTUPAN candle sehingga perannya terbalik: BISI yang ditembus ke bawah menjadi resisten, SIBI yang ditembus ke atas menjadi dukungan. Di chart tampil sebagai IFVG+ / IFVG−. Gugur bila harga menutup kembali melewatinya. Belum ada bukti statistik: lihat hasilnya di Backtest SMC (baris "Zona IFVG") dan di Uji maju.'],
    ['Zona segar / sudah diuji', 'Zona yang belum pernah disentuh ulang lebih kuat. Makin sering diuji, makin lemah.'],
    ['EQH / EQL (Equal High/Low)', 'Dua puncak/lembah hampir sama tinggi. Banyak stop loss menumpuk di sana, jadi sering "disapu" harga.'],
    ['Liquidity sweep', 'Harga menyapu level (EQH/EQL, PDH/PDL, dll.) lalu berbalik. Sering jadi tanda awal pembalikan.'],
    ['Premium / Discount / EQ', 'Range 100 candle dibagi dua. Atas = premium (mahal, ideal untuk sell), bawah = discount (murah, ideal untuk buy), tengah = EQ.'],
    ['PDH/PDL, PWH/PWL, AsH/AsL', 'High/Low hari sebelumnya, minggu sebelumnya, dan sesi Asia. Tanda ✓ = sudah disapu.'],
    ['Struktur utama vs internal', 'Internal = swing kecil (3 candle), utama = swing besar (10 candle). Idealnya searah.'],
    ['Entry limit di tepi zona', 'Order pending di tepi zona terdekat, bukan di harga sekarang. Hanya entry bila harga benar-benar menyentuhnya.'],
  ]),
  _Sec('4. Status, skor, dan checklist', [
    ['Status SIAP', 'Harga di zona, timeframe besar tidak bentrok, konfirmasi ada, tidak ada berita/penutupan pasar.'],
    ['MENUNGGU ZONA', 'Setup ada tapi harga belum menyentuh zona. Jangan entry dulu.'],
    ['TUNGGU KONFIRMASI', 'Harga sudah di zona tapi belum ada CHoCH di timeframe kecil.'],
    ['BENTROK HTF', 'Arah timeframe besar berlawanan dengan setup: peluang gagal lebih tinggi.'],
    ['TAHAN: BERITA', 'Berita besar sebentar lagi/baru rilis. Harga bisa loncat liar.'],
    ['PASAR TUTUP', 'Akhir pekan/di luar jam bursa. Setup belum bisa dieksekusi.'],
    ['Skor 0–100', 'Menjumlahkan kualitas faktor: struktur, zona segar, discount/premium, sweep, timeframe besar, EMA, RR, konfirmasi, dikurangi kondisi pasar jelek. ≥70 kuat, 45–69 sedang, <45 lemah. Skor bukan peluang menang; ia hanya kerapian setup. Bukti nyata ada di Uji maju.'],
    ['Checklist', '✅ terpenuhi, ❌ tidak, ❔ cek manual (mis. candle rejection/engulfing). Idealnya hampir semua ✅ sebelum entry.'],
    ['Timeframe besar (HTF)', 'Timeframe di atas yang dilihat untuk arah utama. Prinsip: trading searah timeframe besar.'],
  ]),
  _Sec('5. Risiko & angka', [
    ['SL (Stop Loss)', 'Harga yang membatalkan setup; rugi dibatasi di situ. Jangan digeser menjauh.'],
    ['TP1 / TP2', 'Target untung pertama dan kedua, diarahkan ke likuiditas/level terdekat.'],
    ['R dan RR', '1R = jarak entry ke SL (rugi yang kamu terima). RR 1:3 artinya target untung 3x risiko. Hasil dicatat dalam R agar adil di semua instrumen.'],
    ['Peluang acak', 'Bila harga bergerak acak, peluang TP tercapai sebelum SL = 1/(1+RR). Pada RR 1:3 hanya ±25%. Strategi baru layak bila konsisten di atas angka itu.'],
    ['Lot & ukuran posisi', 'Forex: lot dihitung dari modal, % risiko, dan jarak SL. Saham: 1 lot = 100 lembar. Jika lot minimum sudah melebihi anggaran risiko, jangan dipaksakan.'],
    ['Spread', 'Selisih harga beli-jual (biaya broker). Isi di Pengaturan agar RR bersih akurat.'],
    ['Batas rugi harian', 'Muncul bila rugi ≤ -2R hari ini atau 2 loss beruntun. Saran: berhenti trading hari itu.'],
    ['ATR', 'Rata-rata pergerakan candle (ukuran volatilitas). Dipakai untuk jarak SL dan jarak ke zona.'],
  ]),
  _Sec('6. Fitur kerja', [
    ['Kunci setup', 'Menyimpan rencana entry/SL/TP agar tidak berubah mengikuti rekomendasi baru. Status (menunggu, aktif, TP1, SL) dipantau dan dinotifikasi.'],
    ['Jurnal', 'Catat hasil transaksi dalam R. Menampilkan win rate, expectancy, drawdown. Fungsinya: belajar dari kebiasaanmu sendiri.'],
    ['Notifikasi sinyal', 'Aturan alarm per instrumen dan timeframe (BUY/SELL berubah, SMC SIAP). Dicek tiap ±15 menit di latar belakang.'],
    ['Widget layar utama (4x1)', 'Tekan lama layar utama > Widget > Saham Teori. Menampilkan instrumen yang terakhir kamu buka: kode, harga, perubahan, dan status SMC + skor (atau BUY/SELL/NETRAL). Secara bawaan mengikuti instrumen yang terakhir kamu buka. Untuk mengunci ke satu instrumen, buka instrumen itu lalu tekan chip "Widget" di kartu harga > Tetapkan. Diperbarui saat aplikasi dibuka dan ±tiap 5–15 menit. Ketuk widget untuk membuka aplikasi.'],
    ['Indikator melayang', 'Jendela kecil di atas aplikasi lain. Pilih isinya lewat "Isi indikator"; ukuran bisa diubah (+/−); tombol Kunci setup ada di kanan bawah. Khusus forex.'],
    ['Backtest', 'Menguji aturan pada data lama. Perhatikan pembandingnya (acak) dan jumlah transaksi; hasil masa lalu tidak menjamin masa depan.'],
    ['Kalender berita', 'Berita berdampak tinggi (NFP, CPI, FOMC) menahan status SIAP 30 menit sebelum sampai 15 menit sesudah rilis.'],
  ]),
  _Sec('7. Uji maju & belajar mandiri', [
    ['Uji maju', 'Setiap setup SIAP dicatat otomatis lalu ditandai menang/kalah dari data harga berikutnya. Lihat di Watchlist > ikon centang. Butuh 100+ setup agar kesimpulan berarti.'],
    ['Belajar mandiri', 'Setelah ≥40 setup selesai, aplikasi membandingkan hasil setup yang punya faktor tertentu (mis. sweep, zona segar) dengan yang tidak. Faktor yang terbukti lebih menguntungkan menaikkan skor, yang merugikan menurunkannya (maks ±15). Bisa dimatikan di halaman Uji maju.'],
    ['Batasan', 'Ini statistik sederhana, bukan AI yang memprediksi masa depan. Data sedikit bisa menipu karena kebetulan; karena itu pengaruhnya diperhalus dan dibatasi.'],
  ]),
  _Sec('8. Forex, saham, dan Deriv', [
    ['Forex & emas', 'Jam ramai: London 07–10 GMT, New York 12–15 GMT. Akhir pekan tutup. Berita USD sangat berpengaruh.'],
    ['Saham IDX', 'Hanya BUY. Entry/SL/TP dibulatkan ke fraksi harga. Bursa buka 09:00–15:50 WIB. Pilih saham likuid; timeframe harian atau 1 jam. Hari libur bursa belum terdeteksi.'],
    ['Boom & Crash', 'Boom: harga turun pelan, sesekali spike naik tajam. Crash: kebalikannya. Angka (300/500/1000) = rata-rata tick antar spike (1 tick ≈ 2 detik). Spike acak dan tanpa ingatan; "sudah lama tidak spike" bukan tanda akan spike. Kartunya menampilkan statistik spike, bukan prediksi. Risiko utama: spike melompati stop loss.'],
    ['Indeks sintetis Deriv', 'Dibuat generator acak 24 jam tanpa berita. Pola SMC tidak punya dasar nyata di sana; anggap hasilnya setara tebakan.'],
  ]),
  _Sec('9. Teori teknikal umum', [
    ['MA / EMA', 'Rata-rata harga. Harga di atas MA = cenderung naik. EMA 50 di atas EMA 200 = tren naik jangka menengah.'],
    ['RSI', 'Momentum 0–100. >70 jenuh beli, <30 jenuh jual. Di tren kuat bisa bertahan lama di zona itu.'],
    ['MACD', 'Selisih dua EMA. Persilangan garis sinyal = perubahan momentum.'],
    ['Bollinger Bands', 'Pita volatilitas. Harga menyentuh pita luar bukan otomatis balik arah.'],
    ['Stochastic', 'Posisi harga dalam range terakhir; mirip RSI, lebih sensitif.'],
    ['ADX', 'Kekuatan tren (bukan arah). >25 tren cukup kuat, <20 cenderung ranging.'],
    ['Support / Resistance', 'Area harga yang sering menahan (support) atau menolak (resistance) pergerakan.'],
    ['Ranging', 'Harga bergerak menyamping tanpa tren jelas; sinyal tren sering gagal.'],
  ]),
  _Sec('10. Tanya jawab singkat', [
    ['Kenapa entry jauh dari harga sekarang?', 'Entry berupa limit order di tepi zona. Tunggu harga turun/naik ke sana; bisa saja tidak pernah tersentuh.'],
    ['Kenapa rekomendasi berubah arah?', 'Pasar berubah. Karena itu ada Kunci setup: rencana tetap, dan arah baru hanya muncul bila bertahan beberapa kali pembaruan.'],
    ['Kenapa status MENUNGGU ZONA terus?', 'Harga belum kembali ke zona. Itu normal; jangan memaksa entry.'],
    ['Skor tinggi tapi kalah?', 'Wajar. Skor ≠ jaminan. Dengan RR 1:3, kalah 7 dari 10 pun masih bisa impas. Nilai dari ratusan transaksi, bukan 10.'],
    ['Seberapa sering data diperbarui?', 'Mode LIVE tiap beberapa detik untuk forex; latar belakang ±15 menit untuk notifikasi dan pemantauan.'],
    ['Aman dipakai uang sungguhan?', 'Mulailah dari demo dan risiko sangat kecil. Gunakan Uji maju sebagai rapor sebelum menaikkan ukuran.'],
  ]),
];

class HelpPage extends StatefulWidget {
  const HelpPage({super.key});
  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final ql = q.trim().toLowerCase();
    final out = <Widget>[];
    for (final s in _secs) {
      final its = s.items.where((e) => ql.isEmpty || e[0].toLowerCase().contains(ql) || e[1].toLowerCase().contains(ql)).toList();
      if (its.isEmpty) continue;
      out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
          child: Text(s.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.tealAccent))));
      for (final e in its) {
        out.add(Card(
            margin: const EdgeInsets.symmetric(vertical: 3),
            child: ExpansionTile(
                key: PageStorageKey('${s.title}${e[0]}$ql'),
                initiallyExpanded: ql.isNotEmpty,
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(e[0], style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(e[1], style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.white70))])));
      }
    }
    if (out.isEmpty) out.add(const Padding(padding: EdgeInsets.all(24), child: Text('Tidak ditemukan.')));
    return Scaffold(
      appBar: AppBar(title: const Text('Bantuan & Panduan')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
            onChanged: (v) => setState(() => q = v),
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Cari istilah (mis. CHoCH, lot, skor)', isDense: true, border: OutlineInputBorder())),
        ...out,
        const SizedBox(height: 20),
        const Text('Aplikasi ini bukan nasihat keuangan. Trading berisiko tinggi; gunakan hanya uang yang siap hilang.',
            style: TextStyle(fontSize: 11, color: Colors.white38)),
      ]),
    );
  }
}
