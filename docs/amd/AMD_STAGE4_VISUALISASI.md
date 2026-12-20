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
- Uji diagnostik (data Deriv beku, 532 jendela): struktur (`allBreaks` + `liqEvents`) berbeda pada 4 jendela (0,75%). Penyebab belum diselidiki. Karena itu zona/struktur AMD dan SMC di chart bisa berbeda tipis; AMD bukan cerminan SMC halaman.
- Timestamp: 43.312 objek AMD (event Accumulation/Manipulation/Distribution, breakout, konfirmasi) diuji pada 4 seri; 0 ketidaksesuaian antara `knownT` dan candle yang digambar.
- Zona waktu: `Candle.t` aplikasi adalah waktu lokal perangkat dan sumbu chart menampilkan jam lokal, sedangkan panel Detail menulis waktu UTC (berlabel). Selisih = offset perangkat.
