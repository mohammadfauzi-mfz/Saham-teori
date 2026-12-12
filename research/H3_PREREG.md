# Preregistrasi H3 — kualitas displacement pembentuk OB dan outcome OB (XAUUSD, BTCUSD; M15)

Status: DIKUNCI sebelum ada outcome H3 yang dihitung dan sebelum data konfirmatori dikumpulkan. Bukti waktu = SHA commit dokumen ini di branch `research/h2-inventory` (tanpa tag).
Dasar: H3.1 (run `48927681950`, commit `84ac56f`), hanya inventaris tanpa outcome. Dokumen ini tidak memuat hasil outcome apa pun.
Legenda: **[ASUMSI]** = asumsi, bukan fakta terukur. **[REFERENSI H3.1]** = jumlah sampel/komposisi dari inventaris, bukan hasil.

## 1. Pertanyaan dan hipotesis
Apakah kualitas displacement candle break yang membentuk OB memberi informasi tambahan tentang outcome OB pada sentuhan pertama?
- **Hipotesis primer (satu):** pada OB M15 sentuhan pertama, XAUUSD dan BTCUSD digabung (distratifikasi per instrumen), selisih rata-rata R bersih (displacement **kuat** − **weak**) ≠ 0. Dua sisi, α = 0,05.
  - Kuat = ATR-only, FVG-only, atau ATR+FVG. Weak = tidak memenuhi kriteria apa pun.
  - Metrik: selisih rata-rata R bersih, horizon 80, biaya sedang (bagian 7).
- **Sekunder (dibatasi, tidak menggantikan primer):**
  - S1: hubungan kontinu ln(bodyAtr) dengan R bersih.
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
- OB dari `analyzeSmc` jendela 600 candle, stride 1, warm-up 600; identitas `kode|15m|arah|fromMs|brkMs` (+ `fromIdx|brkIdx|arah`); duplikasi = pelanggaran.
- Sentuhan pertama: candle pertama setelah brk dengan `l ≤ hi && h ≥ lo`; invalid bila close lebih dulu melewati sisi jauh; expired > 300 candle sejak brk. OB hanya dievaluasi pada sentuhan pertama (tidak ada pengujian pada OB yang sudah pernah disentuh; di luar ruang lingkup).
- Urutan penyaringan: tersentuh → keluarkan A1 (candle sentuhan close melewati sisi jauh) → keluarkan tersensor (`touchIdx + 80 > n − 1`) → keluarkan S1 (open `touchIdx+1` sudah di luar sisi jauh) → penjarangan.
- Penjarangan utama: kronologis dari awal, jarak `touchIdx` ≥ 80 candle (tie-break `brkIdx`, lalu `fromIdx` lebih kecil), per instrumen. Jarak 81, kronologis-dari-akhir, dan 200 seed acak = sensitivitas.
- Jendela outcome tepat `touchIdx+1 … touchIdx+80`.

## 4. Data dan pemisahan
- **Data beku H2/H3.1** (2026-12-12T02:35:48Z; SHA-256 di `research_data/manifest.json`) dipakai **hanya** untuk inventaris dan perencanaan. Tidak ada outcome yang boleh dihitung dari data ini untuk H3, dan tidak diklaim sebagai OOS H3 independen (Opsi B). Hasil agregat H2 (termasuk OOS) sudah terlihat; ini dinyatakan.
- **Sampel konfirmatori** = data baru setelah pembekuan. Seri M15 terakhir beku: XAU 2026-12-11 20:45 UTC; BTC 2026-12-12 02:15 UTC.
  - **T0** = Senin 2026-12-14 00:00 UTC. Eligible hanya OB dengan candle break (brk) buka ≥ T0; sentuhan pertama dan jendela outcome seluruhnya setelah T0. Candle beku hanya dipakai sebagai konteks (warm-up 600, ATR, rata-rata range 100).
  - Embargo alami: antara akhir data beku dan T0 ≥ 2 hari (≥ 192 candle M15 untuk BTC).
  - Tidak ada pemisahan IS/OOS: tidak ada parameter yang disetel; seluruh sampel baru = satu uji konfirmatori, dianalisis **sekali**.
- **Pengumpulan:** setiap pengambilan data Deriv membutuhkan persetujuan terpisah dari pengguna. Pengambilan antara boleh hanya untuk hitungan sampel (skrip tanpa outcome, tanpa simulasi). Data final = satu pengambilan terakhir yang dibekukan (CSV.gz + manifest + SHA-256), sesuai pola `h2_freeze`.
- **Titik pengecekan jumlah:** Senin 00:00 UTC pada minggu ke-24, 28, 32, … sejak T0 (pertama 2027-05-31). Hanya hitungan; outcome tidak boleh dilihat.
- **Kriteria minimum (dihitung dari sampel hasil penjarangan, tanpa outcome):** (a) gabungan kuat ≥ 200 dan weak ≥ 120; (b) per instrumen kuat ≥ 60 dan weak ≥ 40; (c) ≥ 24 pekan UTC unik berisi entri; (d) MDE terhitung (bagian 9) ≤ 0,5R. Pengumpulan berhenti pada pengecekan pertama saat semua terpenuhi.
- **Batas atas:** Senin 2027-12-13 00:00 UTC (52 pekan). Bila kriteria belum terpenuhi saat itu, analisis tetap dilakukan sekali dan hasil otomatis berlabel "kurang daya", dengan klaim dibatasi ke deskriptif. Perpanjangan memerlukan amandemen preregistrasi baru.
- **Tidak ada janji** bahwa tujuh bulan (atau periode apa pun) cukup. Estimasi H3.1 [REFERENSI] ±30 pekan untuk MDE ≤ 0,5R mengandaikan laju event sama (± 11,5 event independen/pekan gabungan), padahal belum tentu.
- Sebelum data konfirmatori dibuka, skrip outcome boleh diuji hanya dengan candle mainan buatan (fixture kecil, berlabel buatan) untuk kebenaran logika simulasi, bukan pada data riil beku maupun baru. SHA commit skrip dicatat sebelum pengambilan data final.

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
- **Penyesuaian (satu spesifikasi, tanpa seleksi):** OLS R bersih ~ kuat + instrumen + arah + CHoCH + 3 dummi sesi + kovariat 5 dan 6 (distandardisasi dengan rata-rata/SD sampel akhir, hasil tanpa outcome). Koefisien `kuat` dilaporkan dengan CI bootstrap sama. Tidak ada interaksi, tidak ada pencarian model, tidak ada kovariat tambahan.
- Tabel keseimbangan kovariat kuat vs weak dilaporkan sebelum outcome (hanya deskriptif).
- **Keterbatasan:** [REFERENSI H3.1] pada data beku, kelompok kuat vs weak berbeda pada jenis break (XAU: BOS 62% vs 47%), sesi (XAU Asia 35% vs 16%), tinggi zona ÷ ATR (XAU 0,95 vs 0,72), dan umur sentuh (median 8 vs 2 candle). Penyesuaian linear hanya mengendalikan kovariat terukur; confounding residual (mis. rezim volatilitas pekan) tetap mungkin. Kontrol hanya mengurangi, tidak menghilangkan bias.
- **Overfitting:** jumlah parameter model penyesuaian tetap (≈ 9 koefisien) dibanding n ≥ 320; tidak ada penyetelan threshold, kovariat, horizon, TP/SL, atau biaya; semua keputusan dikunci di sini.

## 7. Biaya
**[ASUMSI]** skenario, bukan biaya aktual Deriv. Satuan harga, pulang-pergi, sekali per trade: XAU rendah/sedang/tinggi 0,20/0,50/1,00 USD per ons; BTC 5/15/40 USD per BTC; plus tanpa biaya. R bersih = R kotor − C ÷ risiko. Primer = biaya sedang.

## 8. Inferensi
- **Bootstrap blok pekan UTC:** blok = pekan (Senin 00:00 UTC) menurut waktu buka candle entri, **bersama untuk kedua instrumen** (sebuah pekan memuat semua trade pekan itu) agar korelasi lintas instrumen terjaga. 10.000 replikasi, seed 20270115; estimator dihitung ulang tiap replikasi (bobot w_s tetap dari sampel akhir). Replikasi tanpa kedua kelompok pada suatu stratum dilewati dan dihitung; > 1% dilewati = dilaporkan sebagai batasan. Minimum 12 blok.
- CI 95% persentil (2,5; 97,5); p dua sisi dari bootstrap. Satu uji primer (α = 0,05); sekunder dan sensitivitas dilaporkan dengan CI tanpa p sebagai konfirmasi, tanpa koreksi multiplisitas karena tidak ada klaim konfirmatori darinya.
- S1: koefisien ln(max(bodyAtr, 0,05)) pada model penyesuaian yang sama (menggantikan `kuat`), dengan Spearman deskriptif.
- Sensitivitas pra-ditentukan: biaya (tanpa/rendah/tinggi); jarak 81; kronologis dari akhir; 200 seed acak (seed 20270116 + s; sebaran selisih, tanpa bootstrap); gap menguntungkan dicap; tanpa event `gap>8j`; horizon 24; XAU saja dan BTC saja; dua dari tiga kuat (ATR+FVG saja vs weak, deskriptif).

## 9. Daya dan MDE
**[ASUMSI]** σ per trade = 1,3R, ρ antar-trade dalam pekan = 0,05, α = 0,05 dua sisi, daya 80%: MDE = 2,8 · σ · √(1/n_kuat + 1/n_weak) · √(1 + (m − 1) · ρ), m = N ÷ pekan unik. σ dan ρ belum terukur pada data H3; MDE hanya perkiraan.
[REFERENSI H3.1, data beku, bukan outcome] sampel utama: XAU kuat/weak 130/73, BTC 184/120, gabungan 314/193 pada 44 pekan; MDE perkiraan XAU 0,58R, BTC 0,49R, gabungan 0,41R.
MDE direalisasi dihitung ulang dari sampel akhir tanpa outcome sebelum outcome dibuka dan dimuat di laporan; label "kurang daya" bila MDE > 0,5R. Efek di bawah MDE tidak dapat dibedakan dari nol: hasil tak signifikan tidak berarti tidak ada efek.

## 10. Aturan keputusan
Satu pembukaan outcome setelah pengumpulan berakhir dan setelah persetujuan terpisah.
- **Terdukung:** CI 95% primer tidak memuat 0; koefisien `kuat` model penyesuaian bertanda sama dan CI 95%-nya tidak memuat 0; tanda sama pada XAU dan BTC secara terpisah; tanda sama pada biaya rendah dan tinggi, jarak 81, kronologis-dari-akhir, dan median 200 seed.
- **Efek besar tidak didukung:** CI 95% primer seluruhnya di dalam (−0,5R; +0,5R) dan bukan "kurang daya".
- **Tidak meyakinkan:** selain keduanya. Label tambahan "kurang daya" bila MDE terealisasi > 0,5R atau kriteria minimum (bagian 4) tak terpenuhi.
- Hasil sekunder tidak dapat mengubah label primer. Tidak ada pergantian hipotesis, kelompok, atau ambang setelah outcome terbuka.
- **Batas klaim:** satu periode, dua instrumen, sentuhan pertama saja, biaya asumsi. Tidak ada klaim kausal, profit, atau stabilitas lintas rezim. Tidak ada perubahan logika aplikasi berdasarkan hasil ini tanpa persetujuan terpisah. Status riset Confluence/Shadow tetap BELUM CUKUP DATA.

## 11. Pengamanan dan penyimpangan
Tidak mengubah `lib/`, `main`, atau `ai-integration`; tidak merge, release, atau tag; tidak ada outcome pada data beku. Penyimpangan dari dokumen ini dicatat sebagai "penyimpangan" dengan alasan di laporan akhir. Belum ada izin pengumpulan data baru maupun menjalankan outcome pada saat dokumen ini dikunci.
