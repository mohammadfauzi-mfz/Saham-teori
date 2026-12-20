# AMD — Gate 1: validasi di Android (APK uji)

APK uji **Saham Teori AMD Test** (ID `com.fauzi.saham_teori.amdtest`) terpasang BERDAMPINGAN dengan aplikasi produksi (`com.fauzi.saham_teori`). Tanda tangan debug otomatis (bukan kunci produksi). Data/pengaturan terpisah dari aplikasi produksi.

## Instalasi
1. Buka tautan artifact di halaman GitHub Actions (perlu login GitHub), unduh zip, ekstrak, ambil `saham-teori-amdtest-*.apk`.
2. Salin ke HP, buka, izinkan "Instal dari sumber ini" bila diminta.
3. Aplikasi baru muncul bernama **Saham Teori AMD Test**; aplikasi produksi tetap utuh.
4. Pembaruan dari build uji lain: **copot dulu** versi uji lama (tanda tangan debug berbeda tiap build). Mencopot versi uji tidak memengaruhi aplikasi produksi.
5. Aplikasi uji tidak akan menawarkan pembaruan ke rilis produksi (nomor build sengaja sangat besar). Jangan gunakan tombol update di aplikasi uji.

## Checklist
Tandai ✅/❌ dan catat (instrumen, TF, HP) bila ❌. Bila memungkinkan, ambil tangkapan layar.

### 1. Tampilan
- [ ] AMD OFF (bawaan saat aplikasi dibuka): chart sama seperti aplikasi produksi (bandingkan dua aplikasi berdampingan, instrumen/TF sama).
- [ ] Chip **AMD (obs.)** ada di grup "Tambahan", mati secara bawaan, dan kembali mati setelah aplikasi ditutup-buka.
- [ ] AMD ON: kotak Accumulation (biru) terlihat jelas tetapi candle tetap terbaca.
- [ ] Marker Manipulation (lingkaran oranye / ✕) mudah dibedakan dari Distribution (panah ungu ▲/▼).
- [ ] Distribution bullish (▲) dan bearish (▼) mudah dikenali.
- [ ] Label (DEV/CNF/WKN/INV, M/B) terbaca di ukuran layar HP; catat bila terlalu kecil/terpotong/bertabrakan.
- [ ] Legenda di panel terbaca dan menjelaskan semua singkatan.
- [ ] Panel Detail: ID, status, dan waktu; label "Waktu lokal"; waktu sama dengan sumbu chart.
- [ ] Chip **Arsip**: item INVALIDATED/gagal tampil redup dan tidak tampak aktif.
- [ ] Crosshair (sentuh-tahan) tetap terlihat jelas di dalam kotak Accumulation.

### 2. Interaksi chart
- [ ] Zoom in/out: overlay ikut dan tetap menempel pada candle yang benar.
- [ ] Geser kiri/kanan: tidak ada pergeseran overlay terhadap candle.
- [ ] Ganti timeframe (M5, M15, H1, H4): overlay berubah sesuai TF, tidak tersisa dari TF sebelumnya.
- [ ] Ganti instrumen XAUUSD ↔ BTCUSD: overlay sesuai instrumen. (XAUUSD H1/H4 memang jarang/tanpa range: keterbatasan yang sudah diterima.)
- [ ] Hidup-matikan AMD berulang (±20×): tidak ada error, tampilan kembali normal saat OFF.
- [ ] Candle berjalan (forming) tidak menggeser objek AMD yang sudah ada.

### 3. Performa
- [ ] Geser/zoom terasa sama lancar antara AMD OFF dan ON (catat bila ada lag; TF M5 paling berat).
- [ ] Tidak ada aplikasi menutup sendiri / ANR / layar membeku.
- [ ] Opsional: Pengaturan Android → Baterai/Memori aplikasi setelah pemakaian ±10 menit (OFF vs ON).
- [ ] Opsional (adb): `adb shell dumpsys gfxinfo com.fauzi.saham_teori.amdtest` (jank) dan `adb shell dumpsys meminfo com.fauzi.saham_teori.amdtest`.

### 4. Regresi trading (bandingkan dengan aplikasi produksi, instrumen/TF/waktu yang sama)
- [ ] Sinyal BUY/SELL sama persis (AMD OFF dan AMD ON).
- [ ] Entry, SL, TP sama (AMD OFF dan AMD ON).
- [ ] Konfluensi/skor tidak berubah saat AMD ON.
- [ ] AutoScan berjalan; notifikasi trading tetap muncul (perhatikan: pengaturan notifikasi dan izin aplikasi uji terpisah dari produksi; berikan izin notifikasi untuk uji).
- [ ] Fitur existing (HTF overlay/Trend Line, Chart Mirror, Bantuan, dsb.) tetap berfungsi.

## Catatan
- AMD hanya observasi: bukan sinyal dan tidak masuk skor/entry/SL/TP/notifikasi.
- Label tidak mengikuti skala font sistem (sama dengan label chart lain).
- Chart Mirror/jendela melayang tidak menampilkan AMD.
