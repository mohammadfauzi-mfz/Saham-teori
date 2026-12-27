import 'package:flutter/material.dart';
import 'updater.dart';

const _items = <List<String>>[
  ['Dow Theory', 'Tren dikonfirmasi oleh puncak dan lembah yang makin tinggi.', 'Hijau jika pivot terakhir membentuk higher high dan higher low (swing 5%).'],
  ['Elliott Wave', 'Tren naik bergerak dalam 5 gelombang dorongan dan 3 gelombang koreksi.', 'Hijau jika gelombang 1-4 memenuhi aturan: gel.2 tidak di bawah awal, gel.3 lebih panjang dari gel.1, gel.4 tidak overlap gel.1. Heuristik sederhana.'],
  ['Fibonacci Retracement', 'Koreksi sering berhenti di 38,2%, 50%, 61,8% dari swing sebelumnya.', 'Hijau jika harga berada di zona 38,2–61,8% dan candle terakhir naik.'],
  ['Wyckoff (Akumulasi)', 'Smart money mengakumulasi saat harga bergerak sempit sebelum naik.', 'Hijau jika rentang 40 candle <15% dan OBV naik.'],
  ['Candlestick Bullish', 'Pola candle tertentu menandakan pembalikan naik.', 'Hijau jika candle terakhir Bullish Engulfing atau Hammer.'],
  ['Double Bottom', 'Dua dasar sejajar lalu tembus neckline menandakan pembalikan naik.', 'Hijau jika dua dasar terakhir beda <3% dan harga di atas neckline.'],
  ['Inverse Head & Shoulders', 'Tiga dasar dengan tengah terendah, tembus neckline = pembalikan naik.', 'Hijau jika bahu kiri-kanan beda <6%, head terendah, harga di atas neckline.'],
  ['Golden Cross', 'MA50 memotong ke atas MA200 menandakan tren naik jangka panjang.', 'Hijau jika MA50 > MA200.'],
  ['Ichimoku Cloud', 'Harga di atas awan menandakan tren naik.', 'Hijau jika harga di atas batas atas awan (Senkou A/B).'],
  ['RSI', 'Mengukur momentum; >70 jenuh beli, <30 jenuh jual.', 'Hijau jika RSI 50–70 atau memantul dari bawah 30.'],
  ['MACD', 'Selisih EMA12 dan EMA26 terhadap garis sinyal.', 'Hijau jika MACD di atas sinyal dan histogram menguat.'],
  ['Stochastic', 'Posisi penutupan relatif terhadap rentang 14 candle.', 'Hijau jika %K di atas %D dan %K < 80.'],
  ['Bollinger Bands', 'Pita volatilitas di sekitar MA20.', 'Hijau jika harga di atas middle band tetapi belum menembus upper band.'],
  ['ADX / DI', 'Mengukur kekuatan tren (ADX) dan arahnya (+DI/−DI).', 'Hijau jika ADX>20 dan +DI > −DI.'],
  ['Konfirmasi Volume', 'Kenaikan harga lebih dipercaya bila disertai volume besar.', 'Hijau jika volume ≥1,2x rata-rata 20 candle dan harga naik.'],
  ['Breakout Resistance', 'Penutupan di atas high sebelumnya menandakan kelanjutan naik.', 'Hijau jika close di atas high tertinggi 20 candle sebelumnya.'],
  ['PER / PBV', 'Valuasi relatif terhadap laba dan nilai buku.', 'Input manual. Hijau jika PER 0–15 dan PBV <2 (bandingkan dengan sektor).'],
  ['ROE / DER / Dividen / Pertumbuhan Laba', 'Profitabilitas, leverage, imbal hasil dividen, dan pertumbuhan.', 'Input manual. Hijau jika ROE ≥10%, DER <1x, dividend yield ≥2%, pertumbuhan laba >0%.'],
  ['Morning Star / Three White Soldiers', 'Pola 3 candle pembalikan/penguatan naik.', 'Bagian dari label Candlestick Bullish.'],
  ['Parabolic SAR', 'Titik stop-and-reverse mengikuti tren.', 'Hijau jika harga di atas SAR.'],
  ['CCI', 'Mengukur penyimpangan harga dari rata-rata.', 'Hijau jika CCI 0–200 dan menguat, atau memantul dari bawah -100.'],
  ['MFI (Money Flow)', 'RSI berbobot volume; mengukur aliran dana.', 'Hijau jika MFI 50–80 atau memantul dari bawah 20.'],
  ['Ascending Triangle', 'Resistance datar dengan dasar makin tinggi, rawan breakout.', 'Hijau jika dua high selisih <1,5%, dasar naik, dan harga ≥97% resistance.'],
  ['Relative Strength vs IHSG', 'Saham yang lebih kuat dari indeks cenderung memimpin.', 'Hijau jika return 60 candle terakhir lebih besar dari IHSG.'],
  ['Backtest', 'Menguji aturan pada data historis saham yang sedang dibuka.', 'Beli saat ≥60% teori teknikal hijau, jual saat <35%, stop 2 ATR, target 3 ATR, maks 40 candle, fee 0,4%. Hasil lalu tidak menjamin masa depan.'],
  ['Portofolio & Alert', 'Catat posisi dan pantau harga.', 'Alert harga dicek saat Watchlist dibuka. Notifikasi target portofolio (ikon lonceng di Portofolio) dicek otomatis di latar belakang kira-kira tiap 15 menit.'],
  ['Forex: Pip, Lot, Leverage', 'Pair = nilai satu mata uang terhadap yang lain. 1 pip = 0,0001 (0,01 untuk pair JPY, 0,1 untuk emas). 1 lot standar = 100.000 unit. Leverage memperbesar untung sekaligus rugi.', 'Kalkulator posisi forex menghitung lot dari modal (USD), % risiko, dan jarak stop dalam pip. Nilai pip pair silang dikonversi otomatis ke USD.'],
  ['Forex: Buy & Sell', 'Di forex kamu bisa untung dari harga naik (buy) maupun turun (sell/short).', 'Mode Sell memakai cermin logika beli: zona jual = konfluensi resistance (MA, Bollinger atas, Fibonacci, swing high, bawah awan Ichimoku), stop di atas zona, target ke swing low. Skor Sell = jumlah teori yang merah. Heuristik, bukan rekomendasi.'],
  ['Forex: Sesi & Volume', 'Pasar buka 24 jam Senin-Jumat; sesi London dan New York paling aktif.', 'Data forex Yahoo Finance tidak punya volume asli, jadi Wyckoff, Konfirmasi Volume, MFI, Relative Strength IHSG, dan fundamental dinonaktifkan untuk forex. Harga bisa tertunda. Timeframe 1 menit s/d 4 jam tersedia (H4 disusun dari candle 1 jam, batas candle mengikuti server GMT+2 seperti MT5 musim dingin) (batas data Yahoo: 1m ±5 hari, 5-30m ±60 hari, 1j ±6 bulan). Untuk forex & timeframe kecil, ambang swing dihitung otomatis dari rata-rata rentang candle.'],
  ['Forex: Auto-refresh & Melayang', 'Auto-refresh memperbarui data tiap beberapa detik; indikator melayang tampil di atas aplikasi broker.', 'Kartu melayang: harga, BUY/SELL/NETRAL (BUY jika >=60% teori hijau, SELL jika <=40%), jumlah teori hijau/merah, zona buy & sell beserta stop. Data Yahoo tertunda; refresh terlalu rapat bisa terkena batas permintaan. Bukan rekomendasi.'],
  ['Forex: Smart Money Concept (SMC)', 'Membaca jejak pemain besar: struktur pasar, zona yang ditinggalkan, dan likuiditas.', 'BOS = candle close menembus swing searah tren (lanjutan); CHoCH = menembus swing berlawanan arah tren (tren mungkin berbalik); MSS = CHoCH yang disertai dorongan kuat (displacement). Order Block = candle berlawanan terakhir sebelum dorongan yang menembus struktur; FVG = celah 3 candle yang belum terisi; EQH/EQL = high/low sejajar tempat stop menumpuk (likuiditas); Sweep = wick menembus lalu close kembali. Discount (<45% range) lebih ideal untuk buy, Premium (>55%) untuk sell. Setup = OB/FVG searah struktur terdekat; entry di tepi zona terdekat (atau harga sekarang bila sudah di zona), SL 1 ATR di luar sisi jauh zona, TP ke likuiditas terdekat. Jika harga belum di zona, order bersifat limit dan baru valid setelah zona tersentuh. Heuristik, bukan rekomendasi.'],
  ['Deriv (Realtime)', 'Sumber data realtime untuk indeks sintetis Deriv (Volatility 10/25/50/75/100, termasuk versi 1 detik).', 'Chip R_10, R_25, R_50, R_75, R_100, 1HZ10V... di halaman Analisis memakai WebSocket publik Deriv (tanpa login), semua timeframe 1 mnt s/d Harian (H4 asli dari Deriv). Tanpa volume, jadi analisis sama seperti forex. Indeks sintetis dibangkitkan acak oleh generator broker: analisis teknikal tidak punya keunggulan statistik di sini, anggap hanya alat latihan.'],
  ['Notifikasi Sinyal Buy/Sell', 'Pemberitahuan saat sinyal suatu kode berubah, tanpa membuka aplikasi.', 'Buka Watchlist > ikon lonceng. Tambah kode (saham, forex, atau Deriv) + timeframe. BUY jika >=60% teori hijau, SELL jika >=60% teori bearish aktif (netral tidak dihitung). Notifikasi hanya muncul saat status berubah ke BUY/SELL (bukan berulang). Opsi +SMC: notifikasi juga saat harga masuk zona setup SMC. Dicek sekitar tiap 15 menit oleh Android, jadi tidak realtime. Bukan rekomendasi.'],
  ['SMC: Status, Skor & Backtest', 'Menilai seberapa layak setup SMC dieksekusi.', 'Status: SIAP = harga di zona + CHoCH/MSS searah di timeframe kecil + timeframe besar tidak berlawanan; MENUNGGU ZONA = harga belum sampai; TUNGGU KONFIRMASI = di zona tapi belum ada CHoCH/MSS; BENTROK HTF = timeframe besar berlawanan; PASAR TUTUP = akhir pekan. Skor 0-100: struktur 25, zona premium/discount 15, sweep 10, timeframe besar 25, RR 10, konfirmasi 15, dikurangi penalti jam sepi/volatilitas ekstrem/perkiraan NFP. Backtest SMC: menguji setup pada data historis dalam satuan R (1R = jarak entry ke SL), tanpa spread/komisi. Hasil lalu tidak menjamin masa depan.'],
  ['SMC untuk Saham IDX', 'Kartu SMC, status, skor, kunci setup, dan backtest kini juga untuk saham.', 'Versi saham hanya BUY (setup bearish dianggap peringatan menghindari beli), harga entry/SL/TP dibulatkan ke fraksi harga IDX, pasar dianggap tutup di akhir pekan dan di luar 09:00–15:50 WIB, dan saham dengan nilai transaksi harian rata-rata < Rp5 miliar diberi peringatan kurang likuid. Tombol "Hitung lot dari setup SMC" memakai kalkulator saham (1 lot = 100 lembar). Disarankan timeframe harian/1 jam dan saham likuid. Indikator melayang dan pembaruan langsung masih khusus forex.'],
  ['Uji Maju & Kalender Berita', 'Mengukur sinyal aplikasi dengan hasil nyata, bukan perasaan, plus menahan sinyal saat berita besar.', 'Setiap setup berstatus SIAP dicatat otomatis (tanpa notifikasi) lalu ditandai menang/kalah. Halaman Uji maju (Watchlist > ikon centang) membandingkan win rate dengan peluang acak dan memisahkan per skor, sehingga terlihat apakah skor tinggi benar lebih baik. Butuh 100+ setup sebelum bisa disimpulkan. Berita berdampak tinggi (mis. NFP, CPI, FOMC) diambil dari kalender ekonomi publik: 30 menit sebelum sampai 15 menit sesudah rilis status menjadi TAHAN: BERITA. Kartu SMC juga memberi kalimat "Apa yang sebaiknya dilakukan?" dalam bahasa sederhana.'],
  ['Panduan Hybrid Scalping: Checklist, Jurnal, Batas Harian', 'Diadaptasi dari panduan XAUUSD Hybrid Scalping: bias timeframe besar, lokasi zona, sweep likuiditas, konfirmasi CHoCH/MSS, RR bersih, dan disiplin risiko.', 'Kartu SMC punya Checklist pra-transaksi (✅ terpenuhi, ❌ tidak, ❔ cek manual): bias, lokasi, sweep, CHoCH/MSS, trigger candle, RR bersih (setelah spread yang diisi di Pengaturan), eksekusi, jam/berita. Filter EMA 50/200 pada timeframe besar menambah skor dan memberi peringatan ranging. Jurnal (Watchlist > ikon catatan) mencatat hasil dalam R, menghitung win rate/expectancy/drawdown, dan memunculkan peringatan BATAS RUGI HARIAN (rugi ≤ -2R atau 2 loss berturut-turut). Kalkulator lot memperingatkan bila lot minimum 0,01 sudah melebihi anggaran risiko. Backtest SMC mengurangi spread yang kamu isi.'],
  ['Kunci Setup & Posisi Aktif', 'Mengunci rencana entry/SL/TP supaya tidak berubah saat rekomendasi berganti arah.', 'Tekan Kunci setup di kartu SMC. Status: MENUNGGU (limit belum tersentuh), AKTIF, TP1, SL, BATAL (target tercapai tanpa menyentuh entry). Kartu menampilkan untung/rugi berjalan dalam R dan peringatan (harga di luar zona, CHoCH/MSS berlawanan, mendekati SL/TP1). Rekomendasi berlawanan hanya jadi peringatan, bukan perintah keluar. Notifikasi saat order terisi, TP1, atau SL dicek di latar belakang ±15 menit, jadi tetap pasang SL/TP sungguhan di broker. Tutup & catat ke jurnal menyimpan hasil dalam R. Perubahan arah setup baru ditampilkan setelah bertahan 3 refresh berturut-turut (penstabil).'],
  ['SMC: Perbaikan dari Referensi GitHub', 'Aturan deteksi SMC dibandingkan dengan library open source smart-money-concepts (joshyattridge, lisensi MIT), hanya logikanya, tanpa menyalin kode.', 'Ditambahkan: struktur utama (swing 10 candle) sebagai pembanding struktur internal; zona segar vs sudah diuji (makin sering disentuh makin lemah); filter displacement pada FVG; level PDH/PDL (hari sebelumnya), PWH/PWL (pekan sebelumnya), AsH/AsL (sesi Asia) sebagai likuiditas, target, dan deteksi sweep (tanda ✓ = sudah disapu). Hasil deteksi tetap heuristik dan bisa berbeda dari tafsir manual.'],
  ['Harga Beli Ideal', 'Area di mana beberapa support bertemu (konfluensi).', 'Dari MA20/50/200, Bollinger, Fibonacci, swing low, awan Ichimoku. Zona ±0,5 ATR, stop 1 ATR di bawah zona, target dari swing high.'],
];

class InfoPage extends StatelessWidget {
  const InfoPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Penjelasan Teori'), actions: [
        IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Tentang aplikasi',
            onPressed: () => showDialog(
                context: context,
                builder: (c) => AlertDialog(
                      title: const Text('Tentang aplikasi'),
                      content: const Text('Saham Teori\nDibuat oleh Mohammad Fauzi'),
                      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
                    ))),
      ]),
      body: SafeArea(
        child: ListView(children: [
          ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('Cek pembaruan aplikasi'),
            subtitle: const Text('Unduh & pasang versi terbaru langsung dari dalam aplikasi'),
            onTap: () => Updater.checkAndPrompt(context),
          ),
          const Divider(height: 1),
          for (final it in _items)
            ExpansionTile(
              title: Text(it[0]),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it[1]),
                const SizedBox(height: 6),
                Text('Aturan di aplikasi: ${it[2]}', style: const TextStyle(color: Colors.white70)),
              ],
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
                'Analisis teknikal bersifat probabilistik. Aplikasi ini alat bantu edukasi, bukan rekomendasi investasi. Data dari Yahoo Finance bisa tertunda.',
                style: TextStyle(fontSize: 12, color: Colors.white38)),
          ),
        ]),
      ),
    );
  }
}
