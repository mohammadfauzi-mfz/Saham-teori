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
