# Preregistrasi H3 — kualitas displacement pembentuk OB dan outcome OB (XAUUSD, BTCUSD; M15)

Status: DIKUNCI sebelum ada outcome H3 yang dihitung dan sebelum data konfirmatori dikumpulkan. Bukti waktu = SHA commit dokumen ini di branch `research/h2-inventory` (tanpa tag).
Versi: v1 (commit `bf71afb`) → v2 (commit `2121bfa`, amandemen H3.2.2) → v3 (commit `927f7d8`, amandemen H3.2.3) → **v4 (amandemen H3.3.5, disetujui pengguna; ditulis sebelum pengambilan data baru dan sebelum outcome)**. Amandemen v4: bagian 4B (pagination tervalidasi, klasifikasi gap sumber, kualitas candle batas dengan toleransi 60 detik, eligibility event berbasis jendela SMC 600 candle dan jendela touch). Tidak mengubah definisi OB/displacement/strong-weak, hipotesis, OLS, bootstrap, biaya, TP/SL, horizon, ambang statistik, atau kriteria keputusan. Amandemen v3: batas maksimum 40 pekan (2027-09-20); titik monitoring hanya minggu 24, 28, 32, 36, 40; filter open-di-luar-sisi-jauh dinamai `S1-filter`; rujukan H1 dihapus; ketentuan verifikasi riwayat Deriv pada pengambilan pertama (NO-GO bila overlap tak terpenuhi). Amandemen v2 (tetap berlaku): jumlah parameter OLS = 10; `fromIdx` dan `brkIdx` ≥ T0; data dipotong pada E/titik pengecekan; overlap ≥ 1.000 candle dengan verifikasi; daftar putih keluaran monitoring + skrip monitoring terpisah; pembekuan hash data, daftar event, dan skrip inventaris; σ = 1,4R dan MDE diperbarui; timestamp = kunci identitas lintas pengambilan; S2 deskriptif; aturan bootstrap singular dan batas kelayakan (bagian 8A). Hipotesis, definisi kuat/weak, OLS, outcome, biaya, bootstrap, ambang, dan kriteria keputusan TIDAK diubah.
Dasar: H3.1 (run `48927681950`, commit `84ac56f`), hanya inventaris tanpa outcome. Dokumen ini tidak memuat hasil outcome apa pun.
Legenda: **[ASUMSI]** = asumsi, bukan fakta terukur. **[REFERENSI H3.1]** = jumlah sampel/komposisi dari inventaris, bukan hasil.

## 1. Pertanyaan dan hipotesis
Apakah kualitas displacement candle break yang membentuk OB memberi informasi tambahan tentang outcome OB pada sentuhan pertama?
- **Hipotesis primer (satu):** pada OB M15 sentuhan pertama, XAUUSD dan BTCUSD digabung (distratifikasi per instrumen), selisih rata-rata R bersih (displacement **kuat** − **weak**) ≠ 0. Dua sisi, α = 0,05.
  - Kuat = ATR-only, FVG-only, atau ATR+FVG. Weak = tidak memenuhi kriteria apa pun.
  - Metrik: selisih rata-rata R bersih, horizon 80, biaya sedang (bagian 7).
- **Sekunder (dibatasi, tidak menggantikan primer):**
  - S1 (hipotesis sekunder): hubungan kontinu ln(bodyAtr) dengan R bersih.
  - S2: deskriptif per kelompok ATR-only, FVG-only, ATR+FVG masing-masing vs weak.
  - S3: XAUUSD dan BTCUSD secara terpisah.
- Tidak ada skor probabilitas, tidak ada perubahan logika produksi, `lib/` tidak diubah.

## 2. Klasifikasi displacement (dikunci; tanpa threshold baru)
Dihitung dari candle break i (= `brkIdx`) dan i+1, memakai nilai `SmcParams` pada HEAD saat preregistrasi: `mssBodyAtr` = 1,0; `mssBodyRatio` = 0,6; `mssFvgGap` = 0,15. Asal-usul nilai ini (apakah pernah disetel pada data) tidak terdokumentasi; ini keterbatasan. Nilai ini tidak boleh diubah untuk H3.
- ATR14 sebelum break = `atrAtIndex(a, i−1)`; bodyAtr = |close−open| ÷ ATR; bodyRatio = |close−open| ÷ (high−low) candle i.
- Jalur ATR: body searah break, bodyAtr ≥ 1,0, bodyRatio ≥ 0,6. Diketahui saat candle i selesai.
- Jalur FVG: celah antara candle i−1 dan i+1 searah break > 0,15 × rata-rata range 100 candle sebelum i. Diketahui saat candle i+1 selesai.
- Kelompok: ATR-only; FVG-only; ATR+FVG; Weak. Kelompok "tanpa metadata valid" tidak ada di H3.1 [REFERENSI H3.1: 0 OB]; bila muncul pada data baru (atrPrev ≤ 0 atau data brk+1 belum ada) → event dikeluarkan dan dilaporkan.
- Metadata WAJIB dibaca setelah candle brk+1 (tidak dari jendela yang berakhir di brk). H3.1: 50–53% OB berubah kelompok bila dibaca di jendela berakhir di brk. Implementasi harus lolos uji kesetaraan terhadap `_evalDisp` (0 perbedaan pada H3.1).
- Kategori tidak boleh ditentukan atau diubah oleh outcome.

## 3. Definisi event
Sama dengan H2/H3.1 kecuali tanpa klasifikasi HTF:
- OB dari `analyzeSmc` jendela 600 candle, stride 1, warm-up 600. **Kunci identitas lintas pengambilan = timestamp**: `kode|15m|arah|fromMs|brkMs`. Indeks absolut (`fromIdx|brkIdx|arah`) hanya valid di dalam satu file seri dan tidak boleh dipakai membandingkan antar-pengambilan. Duplikasi (timestamp atau indeks dalam satu file) = pelanggaran.
- Sentuhan pertama: candle pertama setelah brk dengan `l ≤ hi && h ≥ lo`; invalid bila close lebih dulu melewati sisi jauh; expired > 300 candle sejak brk. OB hanya dievaluasi pada sentuhan pertama (tidak ada pengujian pada OB yang sudah pernah disentuh; di luar ruang lingkup).
- Urutan penyaringan: tersentuh → keluarkan A1 (candle sentuhan close melewati sisi jauh) → keluarkan tersensor (`touchIdx + 80 > n − 1`) → keluarkan **S1-filter** (open `touchIdx+1` sudah di luar sisi jauh; bukan hipotesis sekunder S1) → penjarangan.
- Penjarangan utama: kronologis dari awal, jarak `touchIdx` ≥ 80 candle (tie-break `brkIdx`, lalu `fromIdx` lebih kecil), per instrumen. Jarak 81, kronologis-dari-akhir, dan 200 seed acak = sensitivitas.
- Jendela outcome tepat `touchIdx+1 … touchIdx+80`.

## 4. Data dan pemisahan
- **Data beku H2/H3.1** (2026-12-12T02:35:48Z; SHA-256 di `research_data/manifest.json`) dipakai **hanya** untuk inventaris dan perencanaan. Tidak ada outcome yang boleh dihitung dari data ini untuk H3, dan tidak diklaim sebagai OOS H3 independen (Opsi B). Hasil agregat H2 (termasuk OOS) sudah terlihat; ini dinyatakan.
- **Sampel konfirmatori** = data baru setelah pembekuan. Seri M15 terakhir beku: XAU 2026-12-11 20:45 UTC; BTC 2026-12-12 02:15 UTC.
  - **T0** = Senin 2026-12-14 00:00 UTC. Eligible hanya OB yang **candle OB (`fromIdx`) dan candle break (`brkIdx`) keduanya dibuka pada atau setelah T0** (`fromMs ≥ T0` dan `brkMs ≥ T0`); sentuhan pertama dan seluruh jendela outcome juga setelah T0. Candle sebelum T0 (data beku maupun data baru sebelum T0) hanya konteks perhitungan (warm-up 600, struktur swing, ATR, rata-rata range 100) dan tidak boleh menjadi bagian event. Pivot swing yang ditembus boleh berasal dari konteks; itu dinyatakan sebagai keterbatasan.
  - Embargo alami: antara akhir data beku dan T0 ≥ 2 hari (≥ 192 candle M15 untuk BTC).
  - Tidak ada pemisahan IS/OOS: tidak ada parameter yang disetel; seluruh sampel baru = satu uji konfirmatori, dianalisis **sekali**.
- **Pengumpulan:** setiap pengambilan data Deriv membutuhkan persetujuan terpisah dari pengguna. Pengambilan antara hanya untuk hitungan sampel (skrip monitoring, bagian 4A). Data final = satu pengambilan terakhir yang dibekukan (CSV.gz + manifest + SHA-256), sesuai pola `h2_freeze`.
- **Titik pengecekan jumlah:** Senin 00:00 UTC pada minggu ke-24, 28, 32, 36, dan 40 sejak T0 (2027-05-31, 2027-06-28, 2027-07-26, 2027-08-23, 2027-09-20). Tidak ada titik pengecekan lain. Hanya hitungan; outcome tidak boleh dilihat.
- **Pemotongan seri pada E:** E = titik pengecekan atau akhir periode (Senin 00:00 UTC). Sebelum analisis apa pun, seri dipotong sehingga hanya candle dengan waktu buka < E yang dipakai, dan candle yang belum selesai pada saat pengambilan dibuang. Sampel tidak boleh bergantung pada waktu pengambilan. Event dengan `touchIdx + 80` di luar seri terpotong adalah tersensor (dikeluarkan; boleh masuk lagi bila periode diperpanjang).
- **Prosedur pengambilan final:** (i) mencakup ≥ 1.000 candle M15 dari periode beku (sebelum 2026-12-12) per instrumen; (ii) candle yang tumpang tindih dengan `research_data/` dibandingkan dengan data beku (timestamp, OHLC identik); perbedaan dilaporkan sebagai penyimpangan dengan jumlah dan besar, dan event yang terpengaruh ditandai; (iii) hasil dibekukan dengan SHA-256 dan manifest di folder baru (bukan menimpa `research_data/`); (iv) pemeriksaan kualitas data (bagian 5).
- **Kriteria minimum (dihitung dari sampel hasil penjarangan, tanpa outcome):** (a) gabungan kuat ≥ 200 dan weak ≥ 120; (b) per instrumen kuat ≥ 60 dan weak ≥ 40; (c) ≥ 24 pekan UTC unik berisi entri; (d) MDE terhitung (bagian 9, σ = 1,4R) ≤ 0,5R. Pengumpulan berhenti pada pengecekan pertama saat semua terpenuhi.
- **Batas atas:** Senin **2027-09-20 00:00 UTC (40 pekan)**. Bila kriteria belum terpenuhi saat itu, analisis tetap dilakukan sekali dan hasil otomatis berlabel "kurang daya", dengan klaim dibatasi ke deskriptif. Perpanjangan memerlukan amandemen preregistrasi baru.
- **Kelayakan riwayat Deriv (verifikasi pada pengambilan pertama):** pengambilan pertama yang mendapat persetujuan terpisah wajib memverifikasi bahwa riwayat M15 yang tersedia mencakup T0 dan tumpang tindih ≥ 1.000 candle M15 dengan data beku (timestamp dan OHLC) untuk kedua instrumen. Bila tidak dapat dipenuhi, proses dihentikan dan dilaporkan **NO-GO**; ambang overlap tidak boleh diubah secara sepihak dan setiap perubahan memerlukan amandemen tertulis dengan persetujuan pengguna. (Dasar: pembekuan 2026-12-12 hanya memperoleh ± 312 hari riwayat M15, sehingga pada E yang terlalu jauh data awal bisa hilang.)
- **Tidak ada janji** bahwa tujuh bulan (atau periode apa pun) cukup. Estimasi yang diperbarui (σ = 1,4R, bagian 9) ± 35 pekan untuk MDE ≤ 0,5R mengandaikan laju event sama (± 11,5 event independen/pekan gabungan), padahal belum tentu.
### 4A. Pemantauan dan pembekuan (integritas)
- **Skrip monitoring** (mis. `tools/h3_count_test.dart`) terpisah dari skrip outcome: tidak mengimpor atau memanggil kode simulasi outcome, dan tidak memuat TP/SL/R/win/MFE/MAE. Skrip monitoring dikomit dan SHA-nya dicatat sebelum pengambilan pertama.
- **Daftar putih keluaran monitoring** (hanya ini): jumlah event kuat dan weak per instrumen setelah penjarangan; jumlah pekan unik berisi entri (per instrumen dan gabungan); event/pekan; estimasi MDE dari jumlah (rumus bagian 9); status kriteria minimum (ya/tidak per butir). Tidak ada keluaran lain, termasuk hasil per kelompok.
- Pengambilan antara dijalankan di CI tanpa menyimpan candle (hanya laporan hitungan di log/artifact). Data mentah hanya disimpan pada pengambilan final.
- **Pembekuan sebelum outcome dibuka:** (a) SHA-256 data final dan manifest; (b) daftar event final (CSV: identitas timestamp, indeks, kelompok displacement, kovariat, status penyaringan; tanpa outcome) beserta SHA-256; (c) SHA commit skrip inventaris/kelompok dan skrip outcome. Setelah (a)–(c) dicatat di dokumen/commit, outcome boleh dihitung; perubahan skrip sesudahnya = penyimpangan.
- Penjarangan maju bersifat konsisten-prefiks: event yang sudah terpilih pada titik pengecekan tidak berubah pada titik berikutnya (selain event yang sebelumnya tersensor).
- Proses dapat dilanjutkan: parameter ada di dokumen ini dan konstanta skrip; perubahan parameter = amandemen tertulis.

- Sebelum data konfirmatori dibuka, skrip outcome boleh diuji hanya dengan candle mainan buatan (fixture kecil, berlabel buatan) untuk kebenaran logika simulasi, bukan pada data riil beku maupun baru. SHA commit skrip dicatat sebelum pengambilan data final.

### 4B. Kualitas data pengambilan, gap sumber, candle batas, eligibility event (amandemen v4)
Ditetapkan setelah diagnostik data H3.3.1–H3.3.4 (tanpa event dan tanpa outcome). Berlaku untuk seluruh data konfirmatori.
1. **Pagination tervalidasi.** Halaman diambil mundur dengan overlap ≥ 3 candle; timestamp = identitas; hanya versi interior halaman yang dipilih; dua versi interior berbeda OHLC = konflik = validasi gagal; candle off-grid (bukan kelipatan 900 detik UTC) dikecualikan dan dicatat (timestamp dan OHLC) tanpa digeser; tidak ada candle sintetis/interpolasi; candle datar yang sah dipertahankan. Candle tertua dan terbaru seri (tepi seri) dikecualikan karena tidak punya versi interior.
2. **Gap sumber.** Setiap gap M15 diklasifikasikan lewat probe M15 → M1 → tick pada rentang gap: `SOURCE_UNAVAILABLE` (tidak ada data pada rentang yang diperiksa; BUKAN kesimpulan tentang libur, penutupan, atau gangguan feed), `UNRESOLVED_DATA_GAP` (ada data pada M1/tick tetapi M15 tidak terbentuk), `FETCH_ERROR` (indikasi kesalahan pengambilan/pagination), `UNRESOLVED` (bukti tidak cukup atau probe galat). Hanya `SOURCE_UNAVAILABLE` yang tidak menggagalkan validasi. Gap tidak diisi. Daftar gap yang disetujui eksplisit (`approvedGapRanges`) kosong kecuali atas persetujuan tertulis.
3. **Candle batas.** Untuk candle M15 yang langsung mendahului atau mengikuti gap, bukti tick bucket dipakai: sebelum gap — tick terakhir berada maksimal **60 detik** sebelum akhir bucket; sesudah gap — tick pertama berada maksimal **60 detik** setelah awal bucket. Status: `BOUNDARY_COVERAGE_ACCEPTED` (memenuhi), `PARTIAL_BOUNDARY_CANDLE` (melebihi toleransi), `BOUNDARY_UNVERIFIED` (bukti tick tidak tersedia). Toleransi adalah aturan operasional kelayakan data, bukan bukti bahwa setiap detik bucket bertransaksi; jumlah tick saja bukan ukuran kelengkapan; OHLC asli tidak diubah; candle parsial/tidak terverifikasi tidak dihapus diam-diam (tetap berada di seri dan di berkas data); candle datar yang valid tidak diubah hanya karena OHLC-nya datar.
4. **Eligibility event.** Event tidak layak bila ada candle `PARTIAL_BOUNDARY_CANDLE` atau `BOUNDARY_UNVERIFIED` pada **jendela SMC** (indeks break−599 sampai break+1) atau **jendela touch** (indeks touch−14 sampai touch+1). Event tetap dicatat dalam inventaris dengan alasan eksklusi eksplisit (`partial_smc_window` atau `partial_touch_window`), tidak masuk pool kuat/weak, dan tidak masuk sampel outcome. Definisi event dan klasifikasi kuat/weak tidak berubah. Jendela tidak boleh dipersempit tanpa persetujuan terpisah. Dampak pada jumlah sampel dan MDE dilaporkan pada pemantauan dan pembekuan.

## 5. Simulasi outcome (identik dengan H2.2 kecuali dicatat)
- Entri = open candle `touchIdx+1`. SL = tepi jauh OB ∓ 1,0 × ATR14 (di candle sentuhan, `atrAtIndex`). TP = 2R, R = |entri − SL|.
- SL didahulukan bila SL dan TP satu candle. Gap pada open candle berikutnya diisi di open aktual (tanpa cap −1R; gap menguntungkan simetris); sensitivitas: gap menguntungkan dicap di TP.
- Horizon primer 80: timeout = close candle `touchIdx+80`. Horizon 24 = trade yang sama dipotong (tambahan, bukan uji terpisah).
- MFE/MAE (satuan R, deskriptif) dihitung selama posisi berjalan sampai keluar.
- **Jeda dan candle hilang:** tidak ada interpolasi; jeda pasar tidak diperlakukan sebagai candle return nol. Jendela [touchIdx, touchIdx+80] diberi penanda `gap>8j` bila ada selisih waktu antar candle > langkah + 8 jam. Pemeriksaan kualitas data: urutan waktu naik, tidak ada OHLC rusak, jumlah candle bukan kelipatan langkah dilaporkan; pelanggaran urutan/OHLC = hentikan dan laporkan. Sensitivitas pra-ditentukan: analisis ulang tanpa event bertanda `gap>8j`, dilaporkan jumlah dan proporsi dikeluarkan per kelompok kuat/weak dan per instrumen.

## 6. Pengendalian confounding (ditetapkan sebelum outcome)
Kovariat (semua dihitung dari candle yang tersedia saat OB terbentuk atau saat sentuhan; tanpa outcome):
1. Instrumen (XAU/BTC).
2. Arah (bullish = 1).
3. Jenis break: CHoCH = 1 vs BOS (INIT = dikeluarkan dan dilaporkan; H3.1: 0).
4. Sesi pada candle sentuhan (UTC): Asia 00–07, Eropa 07–13, AS 13–21, Lain 21–24 (referensi: Lain).
5. Tinggi zona relatif ATR: ln((hi − lo) ÷ ATR14(brk−1)).
6. Volatilitas sebelum break: ln(ATR14(brk−1) ÷ rata-rata (high−low) 100 candle sebelum brk).
Metode:
- **Primer (stratifikasi per instrumen):** Δ = Σ_s w_s · (rata-rata R bersih kuat_s − rata-rata R bersih weak_s), s = instrumen, w_s = n_s / N tetap dari sampel akhir. Ini estimator hipotesis primer.
- **Penyesuaian (satu spesifikasi, tanpa seleksi):** OLS dengan **10 parameter** (intercept, kuat, instrumen, arah, CHoCH, 3 dummi sesi, 2 kovariat kontinu): R bersih ~ kuat + instrumen + arah + CHoCH + 3 dummi sesi + kovariat 5 dan 6 (distandardisasi dengan rata-rata/SD sampel akhir, hasil tanpa outcome). Koefisien `kuat` dilaporkan dengan CI bootstrap sama. Tidak ada interaksi, tidak ada pencarian model, tidak ada kovariat tambahan.
- Tabel keseimbangan kovariat kuat vs weak dilaporkan sebelum outcome (hanya deskriptif).
- **Keterbatasan:** [REFERENSI H3.1] pada data beku, kelompok kuat vs weak berbeda pada jenis break (XAU: BOS 62% vs 47%), sesi (XAU Asia 35% vs 16%), tinggi zona ÷ ATR (XAU 0,95 vs 0,72), dan umur sentuh (median 8 vs 2 candle). Penyesuaian linear hanya mengendalikan kovariat terukur; confounding residual (mis. rezim volatilitas pekan) tetap mungkin. Kontrol hanya mengurangi, tidak menghilangkan bias.
- **Overfitting:** jumlah parameter model penyesuaian tetap (10 parameter) dibanding n ≥ 320 (≥ 32 event per parameter); tidak ada penyetelan threshold, kovariat, horizon, TP/SL, atau biaya; semua keputusan dikunci di sini.

## 7. Biaya
**[ASUMSI]** skenario, bukan biaya aktual Deriv. Satuan harga, pulang-pergi, sekali per trade: XAU rendah/sedang/tinggi 0,20/0,50/1,00 USD per ons; BTC 5/15/40 USD per BTC; plus tanpa biaya. R bersih = R kotor − C ÷ risiko. Primer = biaya sedang.

## 8. Inferensi
- **Bootstrap blok pekan UTC:** blok = pekan (Senin 00:00 UTC) menurut waktu buka candle entri, **bersama untuk kedua instrumen** (sebuah pekan memuat semua trade pekan itu) agar korelasi lintas instrumen terjaga. Tepat 10.000 undian, seed 20270115; estimator dihitung ulang tiap replikasi (bobot w_s dan standardisasi kovariat tetap dari sampel akhir). Minimum 12 blok. Aturan replikasi tidak valid: bagian 8A.
- CI 95% persentil (2,5; 97,5) dari replikasi valid; p dua sisi = 2·min(P(d* ≤ 0), P(d* ≥ 0)).

### 8A. Replikasi bootstrap tidak valid (dikunci sebelum outcome)
Berlaku untuk estimator primer, model penyesuaian (kuat dan ln bodyAtr), dan semua sensitivitas yang memakai bootstrap. Spesifikasi model dan kovariat TIDAK boleh diubah, dikurangi, digabung, atau diregularisasi secara adaptif; tidak ada ridge, pseudo-inverse, atau penghapusan kovariat.
1. **Stratum kehilangan kelompok (primer):** replikasi tidak valid bila pada undian itu salah satu instrumen tidak memiliki ≥ 1 trade kuat dan ≥ 1 trade weak.
2. **Kategori kovariat tidak muncul (penyesuaian):** replikasi tidak valid bila salah satu indikator biner (kuat, instrumen, arah, CHoCH, tiap dummi sesi) konstan pada undian itu.
3. **Singular/rank-deficient (penyesuaian):** replikasi tidak valid bila matriks desain 10 kolom tidak berpangkat penuh (dekomposisi QR; toleransi relatif 1e-8) atau kondisi numerik gagal.
4. Replikasi tidak valid dibuang dan **tidak diganti**; jumlah undian tetap 10.000. Persentil dihitung hanya dari replikasi valid.
5. Pelaporan wajib untuk setiap CI: jumlah replikasi valid dan gagal, rinciannya menurut alasan (1, 2, atau 3), dan jumlah blok.
6. **Batas kelayakan (ditetapkan sekarang):** CI hanya dilaporkan bila replikasi valid ≥ 9.500 dari 10.000 (95%). Bila lebih rendah, CI terkait dinyatakan **"tidak dapat diestimasi"**, dan tidak ada angka CI atau p yang dipakai untuk keputusan. Bila CI primer atau CI model penyesuaian tidak dapat diestimasi, label tidak boleh "Terdukung" dan "Efek besar tidak didukung" (hasil = "Tidak meyakinkan" ditambah catatan).
7. **Estimasi titik penuh sampel:** bila matriks desain model penyesuaian pada sampel akhir tidak berpangkat penuh (tidak ada variasi pada suatu kovariat), model penyesuaian dinyatakan tidak dapat diestimasi sejak awal; spesifikasi tidak diubah. Satu uji primer (α = 0,05); sekunder dan sensitivitas dilaporkan dengan CI tanpa p sebagai konfirmasi, tanpa koreksi multiplisitas karena tidak ada klaim konfirmatori darinya.
- S1 (hipotesis sekunder): koefisien ln(max(bodyAtr, 0,05)) pada model penyesuaian yang sama (menggantikan `kuat`; tetap 10 parameter), dengan Spearman deskriptif.
- S2 (ATR-only, FVG-only, ATR+FVG masing-masing vs weak) **deskriptif saja**: tidak ada jaminan ukuran kelompok (kriteria minimum bagian 4 tidak memuat ukuran per kelompok tiga jenis); kelompok dengan < 20 event per instrumen dilaporkan dengan peringatan, tanpa interpretasi.
- Sensitivitas pra-ditentukan: biaya (tanpa/rendah/tinggi); jarak 81; kronologis dari akhir; 200 seed acak (seed 20270116 + s; sebaran selisih, tanpa bootstrap); gap menguntungkan dicap; tanpa event `gap>8j`; horizon 24; XAU saja dan BTC saja; dua dari tiga kuat (ATR+FVG saja vs weak, deskriptif).

## 9. Daya dan MDE
**[ASUMSI]** σ per trade = **1,4R** (diturunkan dari struktur payoff −1R/+2R di sekitar titik impas, bukan dari outcome; rentang struktural 1,2–1,47), ρ antar-trade dalam pekan = 0,05, α = 0,05 dua sisi, daya 80%: MDE = 2,8 · σ · √(1/n_kuat + 1/n_weak) · √(1 + (m − 1) · ρ), m = N ÷ pekan unik. Formula memuat ketidakseimbangan kelompok (suku 1/n) dan ukuran cluster pekan (DEFF); DEFF yang sama dipakai untuk selisih antar-kelompok dalam pekan yang sama sehingga cenderung konservatif. σ dan ρ belum terukur pada data H3; MDE hanya perkiraan. Bukan hasil.
[REFERENSI H3.1, data beku, bukan outcome] sampel utama: XAU kuat/weak 130/73, BTC 184/120, gabungan 314/193 pada 44 pekan. **MDE diperbarui (σ = 1,4R): XAU 0,62R, BTC 0,52R, gabungan 0,44R** (sebelumnya, σ = 1,3R: 0,58/0,49/0,41).
Dengan laju H3.1 (± 11,5 event independen/pekan gabungan; porsi kuat 0,62), MDE ≤ 0,5R membutuhkan ± 35 pekan (≈ 403 event: ± 250 kuat dan 154 weak), MDE ≤ 0,4R ± 54 pekan (≈ 622 event). Dengan pengecekan pada minggu ke-24, 28, 32, 36, dan 40, titik tercepat yang mungkin memenuhi kriteria (d) adalah minggu ke-36 (≈ 2027-08-23) bila laju sama. Ini estimasi, bukan jaminan.
Daya untuk efek sebenarnya yang kecil rendah: pada sampel setara 44 pekan, daya ≈ 24% untuk efek 0,2R dan ≈ 47% untuk 0,3R (σ = 1,4R; asumsi). MDE ≤ 0,5R hanya menjamin daya 80% untuk efek ≥ 0,5R.
MDE direalisasi dihitung ulang dari sampel akhir tanpa outcome sebelum outcome dibuka dan dimuat di laporan; label "kurang daya" bila MDE > 0,5R. Efek di bawah MDE tidak dapat dibedakan dari nol: hasil tak signifikan tidak berarti tidak ada efek.

## 10. Aturan keputusan
Satu pembukaan outcome setelah pengumpulan berakhir dan setelah persetujuan terpisah.
- **Terdukung:** CI 95% primer (dapat diestimasi menurut 8A) tidak memuat 0; koefisien `kuat` model penyesuaian bertanda sama, dapat diestimasi, dan CI 95%-nya tidak memuat 0; tanda sama pada XAU dan BTC secara terpisah; tanda sama pada biaya rendah dan tinggi, jarak 81, kronologis-dari-akhir, dan median 200 seed.
- **Efek besar tidak didukung:** CI 95% primer seluruhnya di dalam (−0,5R; +0,5R) dan bukan "kurang daya".
- **Tidak meyakinkan:** selain keduanya. Label tambahan "kurang daya" bila MDE terealisasi > 0,5R atau kriteria minimum (bagian 4) tak terpenuhi.
- Hasil sekunder tidak dapat mengubah label primer. Tidak ada pergantian hipotesis, kelompok, atau ambang setelah outcome terbuka.
- **Batas klaim:** satu periode, dua instrumen, sentuhan pertama saja, biaya asumsi. Tidak ada klaim kausal, profit, atau stabilitas lintas rezim. Tidak ada perubahan logika aplikasi berdasarkan hasil ini tanpa persetujuan terpisah. Status riset Confluence/Shadow tetap BELUM CUKUP DATA.

## 11. Pengamanan dan penyimpangan
Tidak mengubah `lib/`, `main`, atau `ai-integration`; tidak merge, release, atau tag; tidak ada outcome pada data beku. Penyimpangan dari dokumen ini dicatat sebagai "penyimpangan" dengan alasan di laporan akhir. Belum ada izin pengumpulan data baru maupun menjalankan outcome pada saat dokumen ini dikunci.
