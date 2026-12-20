# AMD Tahap 4 — Visualisasi (observasi)

Hanya membaca keluaran Accumulation/Manipulation/Distribution; bukan sinyal, tidak masuk skor, entry/SL/TP, notifikasi.

- Chip **AMD (obs.)** (grup Tambahan), default OFF, tidak disimpan. OFF = tidak ada komputasi dan `overlay` PricePainter persis seperti sebelumnya (`composeOverlays(a, null)` mengembalikan `a`).
- **Panel** (di atas chart, di luar plot): ringkasan ACC / MAN / DIS aktif, chip *Arsip* (item INVALIDATED / SWEEP_FAILED, redup), *Detail (ID & waktu)*.
- **Overlay**: Accumulation = kotak biru (putus-putus DEVELOPING, tebal CONFIRMED); Manipulation = lingkaran oranye di ujung wick + garis level (✓ terisi = terkonfirmasi, ✕ = gagal); Distribution = panah ungu ▲/▼ + vektor close awal→terakhir (putus-putus DEVELOPING/WEAKENING, penuh CONFIRMED), kode asal M/B.
- Item selesai (INVALIDATED / SWEEP_FAILED) disembunyikan secara bawaan; di Arsip digambar redup, berhenti di candle akhir.
- Overlay hanya digambar bila TF dan timestamp candle terakhir cocok dengan data yang digambar.
- Perhitungan memakai `analyzeSmc` terpisah (default) pada candle selesai (maks. 1.500 terakhir), di-memo per candle selesai.
- File: `lib/amd/amd_view.dart` (baru), `lib/analysis_page.dart` (+19 baris, 1 baris lama diubah: parameter `overlay`), `charts.dart` tidak diubah, `test/amd_view_test.dart`, `test/htf_overlay_test.dart` (satu asersi mengikuti baris overlay baru).
- Keterbatasan: label teks pada PNG CI memakai font uji (blok); tampilan di perangkat belum diverifikasi visual; Chart Mirror/jendela melayang tidak menampilkan AMD.

## Sumber data AMD vs SMC halaman (jangan dianggap identik)
- AMD memanggil `analyzeSmc(candle_selesai)` SENDIRI (opsi default) pada maksimal **1.500** candle selesai terakhir (`kAmdMaxBars`), lalu hanya membaca `allBreaks` dan `liqEvents`. Objek `smc` milik halaman TIDAK dipakai.
- SMC halaman dihitung pada seluruh candle selesai dengan opsi halaman (`idx` untuk non-forex, `force`, `live`, `SmcHold`). Dari pembacaan kode, `live`/`idx` memengaruhi posisi harga/entry, bukan struktur; tetapi keduanya TIDAK dijamin identik.
- Uji diagnostik (data Deriv beku, 532 jendela): lihat bagian "Temuan: 4 jendela struktur berbeda" di bawah. AMD bukan cerminan SMC halaman.
- Timestamp: 43.312 objek AMD (event Accumulation/Manipulation/Distribution, breakout, konfirmasi) diuji pada 4 seri; 0 ketidaksesuaian antara `knownT` dan candle yang digambar.

## Temuan: 4 dari 532 jendela struktur AMD ≠ SMC halaman
Dibandingkan empat varian pada candle yang sama: (a) irisan ≤1.500 + opsi default (= AMD), (b) seluruh candle + default, (c) seluruh candle + `idx` + `live` (= halaman), (d) irisan + `idx` + `live`.
- Keempat jendela (BTC M5 ×3, XAU M5 ×1) berbeda **hanya** pada pasangan "irisan vs seluruh candle". Pada array yang sama, menambahkan `idx`/`live` tidak mengubah hasil ((b)=(c) dan (a)=(d) pada keempat kasus).
- `allBreaks` (BOS/CHoCH/MSS) **identik** pada keempat kasus (40/40, 44/44, 41/41, 40/40). `trend` juga sama.
- Perbedaannya hanya di `liqEvents` (peristiwa likuiditas): selisih 1 event per kasus (11 vs 10, 8 vs 9, 5 vs 6, 4 vs 5). Semua event yang berbeda berada di ≤ ~55 candle terakhir data: BTC n=74.900 → AMD punya event ekstra di candle 74.898; BTC n=84.900 → AMD [84.866/84.867] vs halaman [84.853]; BTC n=86.900 → AMD [86.858] vs halaman [86.847]; XAU n=31.300 → hanya halaman punya event di 31.290. Jadi selisih terkonsentrasi di tepi kanan (candle terbaru), bukan di awal jendela.
- Dugaan penyebab (belum dibuktikan, kode SMC tidak diubah): sebagian nilai yang dipakai deteksi likuiditas diturunkan dari seluruh array (mis. ATR/EMA dengan pemanasan di luar 600 candle), sehingga sedikit bergeser bila array dipotong dan ambang sweep di candle terbaru bisa jatuh di sisi berbeda. Konsekuensi praktis: sweep di tepi jendela bisa muncul/hilang antara AMD dan halaman, sedangkan struktur BOS/CHoCH tetap sama.
- Tidak ada upaya menyamakan hasil. Bila diperlukan, opsi di tahap lain: memanggil AMD dengan seluruh candle (biaya hitung lebih besar) atau memakai `smc` halaman sebagai masukan (tanpa mengubah SMC).

## Perbaikan visual terbatas (setelah pemeriksaan)
- V1: label bertingkat — lengkap (6 percobaan geser) → ringkas/simbol (6 percobaan) → ringkas dipaksa di posisi awal. Status tidak hilang; status lengkap selalu ada di panel dan Detail.
- V2: DEV/CNF/WKN/INV pada label chart; legenda tampil tetap di panel.
- B3: waktu Detail memakai waktu lokal perangkat, berlabel "Waktu lokal". Hanya presentasi; timestamp internal dan ID tidak berubah.
- V4: item arsip (INVALIDATED) tidak menggambar vektor; panah + label tetap. Vektor item aktif tidak berubah.
- V5: isi kotak Accumulation dipotong di sekitar garis crosshair (±1 px) sehingga crosshair tidak tertint; `charts.dart` dan urutan gambar crosshair/MA tidak diubah. Pada jendela uji, piksel garis crosshair yang berubah: 100% (sebelum) → 2,1% (sesudah, hanya piksel tepi/label).
- V3: ukuran font 9 dipertahankan setelah uji dengan Roboto asli pada skala 2,75× (lihat laporan). Label tidak ikut skala font sistem (sama dengan label chart lain).
