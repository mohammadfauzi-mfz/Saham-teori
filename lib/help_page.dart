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
    ['Analisis', 'Halaman utama: chart, ringkasan teori teknikal, kartu SMC, rekomendasi, backtest. Bagian-bagiannya bisa dibuka/ditutup dan diurutkan lewat tombol tata letak. Tinggi grafik diubah dengan ikon panah atas-bawah di sebelah tombol zoom (5 pilihan, diingat). Chip "Bersih" menyembunyikan MA, Bollinger, dan S/R sekaligus agar zona SMC terlihat jelas; grafik hanya menampilkan maksimal 6 zona terdekat dengan harga, beserta rentang harganya.'],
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
    ['BISI / SIBI (istilah ICT)', 'BISI = FVG bullish (celah naik, area dukungan), SIBI = FVG bearish (celah turun, area resisten). Di chart aplikasi tampil sebagai BISI dan SIBI.'],
    ['Alur ICT ala video (bias → entry → kejar → stop)', 'Bias: tentukan arah dulu (mis. ke atas). Entry: setelah MSS yang membentuk ITL (intermediate-term low), beli saat SIBI ke-invers (IFVG) ditutup candle. Kejar: bila EQH diambil dan harga turun tanpa membentuk SIBI baru, boleh beli lagi di BISI terakhir selama RR masih positif. Stop: SL di bawah low terakhir; bila tertembus, itu tanda level tadi bukan dukungan. Aplikasi mencatat "IFVG baru terbentuk" sebagai catatan dan sebagai faktor yang diuji di Uji maju; alur lengkapnya tidak otomatis.'],
    ['IFVG (Inverse FVG)', 'FVG yang ditembus oleh PENUTUPAN candle sehingga perannya terbalik: BISI yang ditembus ke bawah menjadi resisten, SIBI yang ditembus ke atas menjadi dukungan. Di chart tampil sebagai IFVG+ / IFVG−. Gugur bila harga menutup kembali melewatinya. Belum ada bukti statistik: lihat hasilnya di Backtest SMC (baris "Zona IFVG") dan di Uji maju.'],
    ['Zona segar / sudah diuji', 'Zona yang belum pernah disentuh ulang lebih kuat. Makin sering diuji, makin lemah.'],
    ['EQH / EQL (Equal High/Low)', 'Dua puncak/lembah hampir sama tinggi. Banyak stop loss menumpuk di sana, jadi sering "disapu" harga.'],
    ['Liquidity sweep', 'Harga menyapu level (EQH/EQL, PDH/PDL, dll.) lalu berbalik. Sering jadi tanda awal pembalikan.'],
    ['Premium / Discount / EQ', 'Range 100 candle dibagi dua. Atas = premium (mahal, ideal untuk sell), bawah = discount (murah, ideal untuk buy), tengah = EQ.'],
    ['PDH/PDL, PWH/PWL, AsH/AsL', 'High/Low hari sebelumnya, minggu sebelumnya, dan sesi Asia. Tanda ✓ = sudah disapu.'],
    ['Struktur utama vs internal', 'Internal = swing kecil (3 candle), utama = swing besar (10 candle). Idealnya searah.'],
    ['Entry limit di tepi zona', 'Order pending di tepi zona terdekat, bukan di harga sekarang. Hanya entry bila harga benar-benar menyentuhnya. Untuk zona lebar (>1,5 ATR) entry diperhalus ke 50% zona agar SL lebih dekat dan RR lebih baik; zona yang bertumpuk dengan zona searah lain dipilih lebih dulu (konfluensi).'],
  ]),
  _Sec('4. Status, skor, dan checklist', [
    ['Status SIAP', 'Harga di zona, timeframe besar tidak bentrok, konfirmasi ada, tidak ada berita/penutupan pasar.'],
    ['MENUNGGU ZONA', 'Setup ada tapi harga belum menyentuh zona. Jangan entry dulu.'],
    ['TUNGGU KONFIRMASI', 'Harga sudah di zona tapi belum ada CHoCH di timeframe kecil.'],
    ['BENTROK HTF', 'Arah timeframe besar berlawanan dengan setup: peluang gagal lebih tinggi. Bila ada setup lawan arah yang searah 1 jam/4 jam, kartu SMC menampilkan kotak "Alternatif BUY/SELL" lengkap dengan status, entry, SL, TP, dan tombol Kunci setup; entry baru layak setelah harga di zona dan ada MSS searah.'],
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
    ['Kunci setup', 'Menyimpan rencana entry/SL/TP agar tidak berubah mengikuti rekomendasi baru. Status (menunggu, aktif, TP1, SL) dipantau dan dinotifikasi. Rencana dari kartu Rekomendasi & zona juga bisa dikunci: tombol "Kunci rencana beli/jual" di kartu itu, atau ikon 🔒 di sebelah "Beli:/Jual:" pada indikator melayang. Entry = titik ideal, status MENUNGGU sampai harga mencapainya.'],
    ['Jurnal', 'Catat hasil transaksi dalam R. Menampilkan win rate, expectancy, drawdown. Fungsinya: belajar dari kebiasaanmu sendiri.'],
    ['Notifikasi zona beli/jual tersentuh', 'Di Notifikasi Sinyal, nyalakan "Notifikasi zona beli/jual tersentuh". Aplikasi memberi tahu saat harga menyentuh zona beli (forex juga zona jual) dari kartu Rekomendasi & zona, sekali per 3 jam per zona. Dengan indikator melayang aktif dicek tiap beberapa detik dan disertai getar; bila tertutup, tiap ±15 menit. Zona ini teori (konfluensi MA, Bollinger, Fibonacci, swing), bukan sinyal: cek status SMC dan tunggu konfirmasi MSS. Di widget, centang "Zona beli/jual" pada Pilih isi widget untuk menampilkan zona terdekat. Baris "Kondisi rekomendasi" (di widget dan indikator melayang) menunjukkan kekuatan teori: Kuat (≥60% teori mendukung), Netral (≥35%), atau Lemah, misalnya "Beli: Lemah 6/17 • Jual: Kuat 14/17".'],
['Notifikasi sinyal', 'Aturan alarm per instrumen dan timeframe (BUY/SELL berubah, SMC SIAP). Dicek tiap ±15 menit di latar belakang (batasan Android); setup baru juga bisa dinotifikasi lewat pemindaian otomatis.'],
    ['Widget layar utama (4x1)', 'Tekan lama layar utama > Widget > Saham Teori. Menampilkan instrumen yang terakhir kamu buka: kode, harga, perubahan, dan status SMC + skor (atau BUY/SELL/NETRAL). Secara bawaan mengikuti instrumen yang terakhir kamu buka. Isi widget bisa dipilih: chip "Widget" di Analisis → "Pilih isi widget" (kode, timeframe & jam, harga, perubahan %, status, skor, rencana entry/SL/TP1). Untuk mengunci ke satu instrumen, buka instrumen itu lalu tekan chip "Widget" di kartu harga > Tetapkan. Diperbarui saat aplikasi dibuka dan ±tiap 5–15 menit. Ketuk widget untuk membuka aplikasi.'],
    ['Indikator melayang', 'Jendela kecil di atas aplikasi lain. Pilih isinya lewat "Isi indikator"; ukuran bisa diubah (+/−); tombol Kunci setup ada di kanan bawah. Khusus forex. Ukuran terkecil "Titik" hanya berupa bulatan 52 dp berwarna status (hijau = SIAP, kuning = tunggu konfirmasi, biru = menunggu zona, merah = bentrok HTF/berita, abu = tutup/tidak ada setup); ketuk bulatan untuk membuka kembali, tekan tombol − di ukuran Kecil untuk menciutkannya.'],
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

const _ex = <String, String>{
  'Langkah singkat': 'Contoh: ketik XAUUSD, pilih 15 mnt, tekan Muat. Kartu SMC bilang "tunggu harga pullback ke zona 3677–3680". Maksudnya: jangan entry sekarang; pasang rencana di zona itu dan tunggu harga datang.',
  'Aturan emas': 'Contoh: modal \$1.000, risiko 1% = \$10 per transaksi. Jika SL berjarak 20 poin, ukuran lot dipilih agar rugi di SL sekitar \$10. Maksudnya: 10 kali kalah beruntun hanya menghabiskan ±10% modal, bukan semuanya.',
  'Penting dipahami': 'Contoh: 5 sinyal SIAP berturut-turut menang belum membuktikan apa pun. Maksudnya: nilai dari ratusan transaksi (lihat Uji maju), bukan beberapa kali kebetulan.',
  'Analisis': 'Contoh: tombol tata letak dipakai untuk menaruh kartu SMC di paling atas dan menutup kartu yang jarang dipakai. Maksudnya: layar bisa disesuaikan dengan cara kerja Anda.',
  'Watchlist': 'Contoh: bintangi XAUUSD dan EURUSD; keduanya ikut dipindai latar belakang untuk "setup baru". Maksudnya: daftar ini juga menentukan instrumen yang dipantau saat aplikasi tertutup.',
  'Ikon di bar atas Analisis': 'Contoh: roda gigi → isi modal 1000, risiko 1%, spread 0,3. Maksudnya: lot dan RR bersih dihitung sesuai kondisi Anda.',
  'Struktur / Trend': 'Contoh: puncak 3650 → 3660 → 3672 dan lembah 3630 → 3640 → 3652. Maksudnya: keduanya naik, jadi struktur Bullish; cari BUY, bukan SELL.',
  'BOS (Break of Structure)': 'Contoh: tren naik, puncak lama 3660 lalu harga menutup di 3664. Maksudnya: BOS bullish, tren berlanjut. Garis putus-putus berlabel "BOS" muncul di grafik.',
  'Fibonacci & fase bulan (ala Astronacci)': 'Contoh: harga naik dari 3600 ke 3700 (kaki = 100 poin). Retracement 0,618 = 3700 − 61,8 = 3638,2; 0,5 = 3650. Maksudnya: koreksi ke 3638–3650 (golden zone) sering dijadikan area beli. Jika area itu berimpit dengan OB/BISI, kekuatannya bertambah.',
  'MSS / CHoCH (Market Structure Shift)': 'Contoh: tren turun, lembah-lembah makin rendah, lalu harga menutup di atas puncak kecil terakhir. Maksudnya: MSS bullish, tren turun mungkin berhenti. Di timeframe 5 mnt, MSS searah dipakai sebagai konfirmasi entry (+15 skor).',
  'OB (Order Block)': 'Contoh: sebelum naik kuat dari 3650 ke 3690, candle turun terakhir berada di 3639–3648. Maksudnya: OB bullish. Saat harga kembali turun ke 3639–3648, area itu diharapkan menahan dan mendorong harga naik lagi.',
  'FVG (Fair Value Gap)': 'Contoh: high candle 1 = 3654, low candle 3 = 3658; candle 2 melesat sehingga ada celah 3654–3658. Maksudnya: harga sering kembali mengisi celah itu sebelum lanjut naik. Celah naik disebut BISI, celah turun SIBI.',
  'BISI / SIBI (istilah ICT)': 'Contoh: kartu menulis "BISI (FVG bullish): 3654–3658". Maksudnya: ada celah naik di sana yang bisa menjadi area dukungan saat harga turun. "SIBI: 3677–3680" berarti celah turun yang bisa menjadi resisten saat harga naik. Di grafik tampil sebagai BISI / SIBI.',
  'Alur ICT ala video (bias → entry → kejar → stop)': 'Contoh: bias naik → terjadi MSS lalu SIBI di bawah ditembus penutupan candle (jadi IFVG) → beli, SL di bawah low terakhir. Jika harga turun sedikit tanpa SIBI baru, boleh tambah beli di BISI terakhir selama RR masih positif. Maksudnya: masuk saat bukti sudah ada, bukan menebak.',
  'IFVG (Inverse FVG)': 'Contoh: SIBI di 3677–3680 lalu ditembus ke atas oleh candle yang menutup di 3684. Maksudnya: zona itu berbalik peran menjadi IFVG bullish (dukungan); saat harga turun kembali ke sana, itu area beli. Jika kemudian harga menutup lagi di bawahnya, IFVG gugur.',
  'Zona segar / sudah diuji': 'Contoh: kartu menulis "Zona sudah diuji 1x: makin sering diuji, makin lemah". Maksudnya: zona yang baru disentuh sekali masih lumayan; yang sudah 3 kali disentuh biasanya sudah "habis" dan skornya turun.',
  'EQH / EQL (Equal High/Low)': 'Contoh: dua puncak di 3685,2 dan 3685,6. Maksudnya: banyak stop loss trader SELL menumpuk di atasnya; harga sering naik sebentar menyapu stop itu lalu berbalik turun. Jangan taruh SL tepat di situ.',
  'Liquidity sweep': 'Contoh: PDH 3685 disapu (harga menyentuh 3688) lalu ditutup kembali di bawah 3685. Maksudnya: sweep high, sinyal awal bearish. Kartu menandai level yang sudah disapu dengan "(disapu)".',
  'Premium / Discount / EQ': 'Contoh: range 100 candle 3427–3689, EQ 3558. Harga 3660 berada di 77% = Premium. Maksudnya: harga tergolong mahal, jadi lebih baik SELL daripada BUY; BUY idealnya saat harga di bawah 45% (Discount).',
  'PDH/PDL, PWH/PWL, AsH/AsL': 'Contoh: "PDH 3685.26 (disapu) • PDL 3557.97". Maksudnya: high kemarin sudah diambil harga, low kemarin belum; PDL menjadi target likuiditas yang masuk akal untuk SELL.',
  'Struktur utama vs internal': 'Contoh: "Struktur: Bearish (internal) tapi struktur utama Bullish ⚠". Maksudnya: pergerakan kecil sedang turun, tren besar masih naik, jadi SELL berisiko melawan tren besar.',
  'Entry limit di tepi zona': 'Contoh: zona SELL 3677,66–3680,76, entry 3677,66. Harga sekarang 3670. Maksudnya: pasang SELL LIMIT di 3677,66, dan baru terisi bila harga naik ke sana. Tidak perlu mengejar di 3670.',
  'Status SIAP': 'Contoh: badge hijau "SIAP", skor 78, checklist 9/10. Maksudnya: kondisi entry sudah terpenuhi; periksa SL/TP dan ukuran lot, lalu eksekusi sesuai rencana atau kunci setup.',
  'MENUNGGU ZONA': 'Contoh: "Belum di zona: harga harus naik 7,37 poin (0,5 ATR) dulu". Maksudnya: setup valid tapi belum waktunya. Tunggu, atau pasang limit order di tepi zona.',
  'TUNGGU KONFIRMASI': 'Contoh: harga sudah di zona OB tetapi di 5 mnt belum ada MSS searah. Maksudnya: jangan entry dulu; tunggu MSS agar tidak masuk saat harga masih menembus zona. MSS hanya dihitung bila terjadi SETELAH harga menyentuh zona setup (30 candle kecil terakhir); MSS yang terjadi sebelum harga sampai di zona tidak dianggap konfirmasi.',
  'BENTROK HTF': 'Contoh: setup SELL tapi 1 jam dan 4 jam Bullish. Maksudnya: Anda melawan tren besar; peluang gagal lebih tinggi. Lebih aman dilewati.',
  'TAHAN: BERITA': 'Contoh: NFP rilis 19:30 WIB. Dari 19:00 sampai 19:45 status tertahan. Maksudnya: spread melebar dan harga loncat; tunggu reda lalu cek ulang.',
  'PASAR TUTUP': 'Contoh: Sabtu pagi atau saham IDX pukul 16:30 WIB. Maksudnya: tidak ada pergerakan nyata, jadi tidak ada sinyal. Setup dihitung lagi saat pasar buka.',
  'Skor 0–100': 'Contoh: "Skor 40/100 (Lemah): struktur internal +15, zona premium ideal +15, EMA +5, MSS +15, kondisi pasar −10 ..." Maksudnya: penjumlahan faktor kerapian setup. ≥70 kuat. Skor tinggi bukan jaminan menang.',
  'Checklist': 'Contoh: "1/10 terpenuhi". Maksudnya: baru satu syarat beres; semakin banyak ✅, semakin layak entry. ❔ berarti harus Anda cek sendiri di grafik.',
  'Timeframe besar (HTF)': 'Contoh: trading di 15 mnt, HTF-nya 1 jam dan 4 jam. Maksudnya: arah 1 jam/4 jam menjadi "arus sungai"; entry searah arus lebih mudah.',
  'SL (Stop Loss)': 'Contoh: BUY di 3650, SL 3640. Maksudnya: bila harga menyentuh 3640, posisi ditutup dan rugi terbatas 10 poin (1R). Jangan digeser menjauh agar tidak rugi lebih besar.',
  'TP1 / TP2': 'Contoh: entry 3650, TP1 3670, TP2 3690. Maksudnya: TP1 untuk mengamankan sebagian untung; TP2 untuk sisanya jika momentum berlanjut. Sebagian trader menggeser SL ke entry setelah TP1.',
  'R dan RR': 'Contoh: entry 3650, SL 3640 (1R = 10 poin), TP1 3680 (30 poin). Maksudnya: RR 1:3; menang = +3R, kalah = −1R. Dengan RR 1:3, win rate 25% sudah impas (25%×3 = 75% = 75%×1); di atas itu mulai untung.',
  'Peluang acak': 'Contoh: RR 1:1 → peluang acak 50%; RR 1:3 → 25%. Maksudnya: setup baru layak dipercaya hanya bila win rate-nya terbukti jauh di atas angka ini pada banyak sampel.',
  'Lot & ukuran posisi': 'Contoh: modal \$1.000, risiko 1% = \$10, SL 20 poin. Lot dipilih agar 20 poin ≈ \$10. Maksudnya: ukuran posisi mengikuti jarak SL, bukan perasaan. Jika lot minimum sudah berisiko \$30, lewati setup itu.',
  'Spread': 'Contoh: spread emas 0,3 poin, SL 10 poin. Maksudnya: Anda "rugi" 0,3 di awal; RR bersih sedikit lebih kecil dari RR kotor. Semakin pendek SL, semakin besar dampak spread.',
  'Batas rugi harian': 'Contoh: rugi −1R lalu −1R lagi (2 loss beruntun). Maksudnya: aplikasi menyarankan berhenti hari itu agar tidak terjebak revenge trading.',
  'ATR': 'Contoh: ATR 15 menit emas = 14,7 poin. Maksudnya: rata-rata candle bergerak ±15 poin; SL 5 poin terlalu sempit dan mudah kena noise. "0,5 ATR" artinya setengah dari itu.',
  'Kunci setup': 'Contoh: status SIAP, tekan Kunci setup. Maksudnya: entry/SL/TP disimpan dan dipantau (menunggu → aktif → TP1/SL), dan Anda dinotifikasi meski rekomendasi di layar sudah berubah.',
  'Jurnal': 'Contoh: catat hasil +3R, −1R, −1R, +2R. Maksudnya: total +3R dari 4 transaksi; expectancy +0,75R per transaksi. Dari sini Anda tahu apakah cara trading Anda benar-benar menguntungkan.',
  'Notifikasi zona beli/jual tersentuh': 'Contoh: notifikasi "XAUUSD 15 mnt: harga menyentuh ZONA BELI — zona 3643.98 – 3652.65 (ideal 3648.32), Stop 3635.31". Maksudnya: harga turun ke area tempat beberapa penyangga bertemu; ini saat memeriksa grafik. Jika status SMC searah dan muncul MSS bullish di 5 mnt, baru pertimbangkan entry. Jangan beli otomatis hanya karena notifikasi ini.',
  'Notifikasi sinyal': 'Contoh: aturan XAUUSD 15 mnt "SMC SIAP". Maksudnya: tiap ±15 menit aplikasi memeriksa di latar belakang dan memberi notifikasi. Karena jeda ini, momentum cepat bisa terlewat; untuk itu gunakan limit order di broker.',
  'Widget layar utama (4x1)': 'Contoh: widget menampilkan "XAUUSD 3668 SMC SIAP 78". Maksudnya: Anda bisa melihat status tanpa membuka aplikasi. Chip "Widget" di Analisis mengunci instrumen yang ditampilkan.',
  'Indikator melayang': 'Contoh: buka MT5, indikator melayang di atasnya menunjukkan "SIAP" dan zona. Maksudnya: Anda memantau setup sambil trading tanpa pindah aplikasi. Saat status berubah ke SIAP, ponsel bergetar. Pilih ukuran "Titik" agar hanya bulatan hijau kecil yang terlihat selama jam ramai; saat bulatan jadi hijau, ketuk untuk melihat detailnya.',
  'Backtest': 'Contoh: "40 transaksi, win rate 38%, RR 1:2, pembanding acak 33%". Maksudnya: hasilnya sedikit di atas kebetulan, tapi 40 transaksi masih terlalu sedikit. Pakai sebagai gambaran, bukan kepastian.',
  'Kalender berita': 'Contoh: FOMC rilis 02:00 WIB. Maksudnya: status SIAP ditahan dari 30 menit sebelum hingga 15 menit sesudahnya; skor dikurangi 15 bila berita dekat.',
  'Uji maju': 'Contoh: Uji maju menunjukkan 120 setup, 52 menang (43%), pembanding acak 33% (RR 1:2). Maksudnya: setelah 100+ setup hasilnya melampaui kebetulan; baru pantas dipertimbangkan sebelum menaikkan ukuran lot.',
  'Belajar mandiri': 'Contoh: setup dengan faktor "sweep" rata-rata +0,4R, tanpa sweep −0,1R (masing-masing ≥15 sampel). Maksudnya: skor setup bersweep dinaikkan sedikit. Pengaruhnya diperhalus dan dibatasi ±15.',
  'Batasan': 'Contoh: 3 setup beruntun menang membuat faktor tertentu tampak hebat. Maksudnya: itu sering kebetulan, karena itu belajar baru aktif setelah ≥40 setup dan dibatasi.',
  'Forex & emas': 'Contoh: setup SIAP pukul 23:00 WIB (Asia sepi). Maksudnya: kurang andal; London (14:00–17:00 WIB) dan New York (19:00–22:00 WIB) lebih ramai dan spread lebih sempit.',
  'Saham IDX': 'Contoh: BBCA harian, entry 9.150, SL 9.000, TP1 9.450. Maksudnya: hanya BUY, harga dibulatkan ke fraksi harga bursa, dan saham kurang likuid diberi peringatan.',
  'Boom & Crash': 'Contoh: Boom 1000, lama tanpa spike. Maksudnya: spike acak; "sudah lama" bukan tanda akan terjadi. Satu spike besar bisa menghapus banyak untung kecil, jadi SL dan ukuran posisi wajib.',
  'Indeks sintetis Deriv': 'Contoh: Volatility 75 menunjukkan setup SMC skor 85. Maksudnya: harga dibuat generator acak, jadi pola itu hanya kebetulan; anggap setara tebakan.',
  'MA / EMA': 'Contoh: harga 3668, EMA50 3655, EMA200 3620. Maksudnya: harga dan EMA50 di atas EMA200, tren naik jangka menengah.',
  'RSI': 'Contoh: RSI 78. Maksudnya: jenuh beli; waspada koreksi, tapi di tren kuat RSI bisa bertahan >70 lama, jadi bukan sinyal jual otomatis.',
  'MACD': 'Contoh: garis MACD memotong garis sinyal dari bawah ke atas. Maksudnya: momentum berubah naik.',
  'Bollinger Bands': 'Contoh: harga menyentuh pita atas. Maksudnya: harga sudah jauh dari rata-rata; bisa balik atau justru lanjut naik (band walk). Pita menyempit biasanya mendahului gerakan besar.',
  'Stochastic': 'Contoh: Stochastic 15. Maksudnya: harga dekat dasar range terakhir (jenuh jual); lebih cepat berubah daripada RSI sehingga lebih banyak sinyal palsu.',
  'ADX': 'Contoh: ADX 32. Maksudnya: tren cukup kuat (arah dilihat dari indikator lain). ADX 15 = ranging; hindari strategi ikut tren.',
  'Support / Resistance': 'Contoh: harga berkali-kali berbalik naik dari 3550 dan turun dari 3690. Maksudnya: 3550 support, 3690 resistance. Jika tertembus, perannya sering berbalik.',
  'Ranging': 'Contoh: harga bolak-balik 3640–3660 selama berjam-jam. Maksudnya: tidak ada arah; entry saat breakout sering palsu, jadi tunggu arah jelas.',
  'Kenapa entry jauh dari harga sekarang?': 'Contoh: harga 3670, entry 3677,66. Maksudnya: aplikasi tidak menyuruh membeli di harga berjalan, tapi menunggu harga mencapai area bagus. Bila tak tersentuh, Anda hanya tidak entry; itu bukan kerugian.',
  'Kenapa rekomendasi berubah arah?': 'Contoh: tadi SELL, 5 menit kemudian BUY. Maksudnya: kondisi baru muncul. Agar tidak plin-plan, arah baru baru ditampilkan setelah bertahan 3 pembaruan; rencana yang sudah dikunci tidak berubah.',
  'Kenapa status MENUNGGU ZONA terus?': 'Contoh: setup SELL di 3677, harga berputar di 3640 sepanjang hari. Maksudnya: harga belum kembali ke zona; itu normal, dan sering lebih baik daripada memaksa entry.',
  'Skor tinggi tapi kalah?': 'Contoh: skor 80 lalu kena SL. Maksudnya: skor menilai kerapian, bukan kepastian. Dengan RR 1:3, kalah 7 dari 10 masih bisa impas.',
  'Seberapa sering data diperbarui?': 'Contoh: indikator melayang aktif: harga tiap beberapa detik, status dievaluasi tiap ≥3 detik. Aplikasi tertutup: pemeriksaan latar belakang tiap ±15 menit (batasan Android). Maksudnya: untuk momentum cepat, buka indikator melayang atau pakai limit order.',
  'Aman dipakai uang sungguhan?': 'Contoh: 2 minggu demo dengan Uji maju 100+ setup di atas acak, lalu mulai dengan risiko 0,25% per transaksi. Maksudnya: naikkan ukuran bertahap sesuai bukti, bukan keyakinan.',
};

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
      final its = s.items.where((e) => ql.isEmpty || e[0].toLowerCase().contains(ql) || e[1].toLowerCase().contains(ql) || (_ex[e[0]] ?? '').toLowerCase().contains(ql)).toList();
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
                children: [
                  Text(e[1], style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.white70)),
                  if (_ex[e[0]] != null) ...[
                    const SizedBox(height: 8),
                    Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.tealAccent.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
                        child: Text(_ex[e[0]]!, style: const TextStyle(fontSize: 12.5, height: 1.4, color: Colors.tealAccent))),
                  ],
                ])));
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
