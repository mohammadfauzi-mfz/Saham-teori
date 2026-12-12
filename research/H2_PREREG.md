# Preregistrasi H2 — Order Block searah vs berlawanan HTF (XAUUSD, BTCUSD; M15)

Status dokumen: DIKUNCI sebelum ada outcome yang dibaca atau dihitung. Bukti waktu = SHA commit dokumen ini di branch `research/h2-inventory` (tanpa tag).
Dasar: hasil H2.1, H2.1.1, H2.1.2 (hanya inventaris, tanpa outcome). Tidak ada kesimpulan tentang keunggulan strategi di dokumen ini.
Legenda: **[ASUMSI]** = asumsi yang ditandai, bukan fakta terukur. **[ESTIMASI]** = hitungan dari jumlah sampel, bukan hasil.

## 1. Pertanyaan dan hipotesis
Apakah OB yang searah bias HTF (aligned) memberi rata-rata R bersih lebih tinggi daripada OB berlawanan (opposed) pada sentuhan pertama?
H0: selisih rata-rata R bersih (searah − berlawanan) = 0. H1: ≠ 0 (dua sisi, α = 0,05).
Tidak ada skor probabilitas, tidak ada perubahan logika produksi. `lib/` tidak diubah.

## 2. Data beku
Sumber: Deriv (publik), diambil sekali pada 2026-12-12T02:35:48Z (run `48920046469`). Lokasi: `research_data/`; integritas `SHA256SUMS` dan `manifest.json`. Data tidak boleh diambil ulang untuk H2.2.

| Seri | Candle | SHA-256 (.gz) |
|---|---|---|
| XAUUSD_15m | 20.130 | e7323f449285514076f8fab671a87730f22bb333ab86916b393e1f289e7c9f7d |
| XAUUSD_60m | 5.837 | 12851b4497e7848a9fd885cf22dc31387970d5fbef568fb97ef5cde058de3629 |
| BTCUSD_15m | 29.994 | 5a97acf2968058f503e889231b22ecb4abbf5f493bfe740c6907809b74916ad3 |
| BTCUSD_60m | 8.760 | fe42c00714608c47bbb216676119d6ebb821b26e65e4c8dc5e2d73ee294fdcc4 |
| BTCUSD_4h | 2.190 | 8357a67677cc0e36371cf20e0b27f3ce7ceff312299411ac91ce506e582f30cb |

XAU H4 = `aggregate4h(XAU H1 beku)` (offset server +2 jam; 1.555 candle). Setiap run H2.2 wajib menjalankan `sha256sum -c` lebih dulu; gagal = berhenti.
Catatan kualitas: 5 candle bukan kelipatan langkah (candle pertama/ujung seri); tidak ada OHLC rusak atau urutan mundur.

## 3. Warm-up dan pemanggilan SMC
Warm-up 600 candle; evaluasi pertama di indeks 600; stride 1 candle M15. Tiap evaluasi t memakai `analyzeSmc(a.sublist(t−599, t+1))` (tepat 600 candle; pada app, s0 = n−600 identik). Diagnostik kesetaraan H2.1.2: 0 perbedaan antara prefix penuh dan jendela 600 pada sampel titik yang diuji; stabilitas tidak diklaim di luar sampel itu. Uji 1200 tidak independen (dipotong internal ke 600).

## 4. Definisi event
- Event = satu OB (zona `kind == 'OB'` di `hist`) pada candle break t (`ws + brk == t`). Identitas: `kode|15m|arah|fromMs|brkMs` dan pasangan (`arah`, `fromIdx`, `brkIdx`); duplikasi = pelanggaran (0 pada H2.1.2).
- Zona = rentang penuh [lo, hi] candle OB. Umur maksimum 300 candle sejak brk (`SmcParams.obMaxAge`).
- Sentuhan pertama: candle pertama j > brkIdx dengan `l ≤ hi && h ≥ lo`. Jika sebelumnya ada close melewati sisi jauh (beli: close < lo; jual: close > hi) → invalid; j − brkIdx > 300 → expired; keduanya bukan event.
- A1 = candle sentuhan itu sendiri close melewati sisi jauh → dikeluarkan.

## 5. Klasifikasi HTF
Bias HTF = `analyzeSmc(candle HTF yang sudah close, maks 600 terakhir).trend` (EMA tidak dipakai). HTF = H1 dan H4 (primer H1). Candle HTF dianggap close bila `start + durasi ≤ T`.
Dibaca pada jam BUKA candle sentuhan (primer) dan jam TUTUP (cek). Kelas: searah (bias = arah OB), berlawanan, netral/NA (tidak diklasifikasikan; NA bila < 60 candle HTF close). Kelas buka ≠ kelas tutup = ambigu waktu-HTF → dikeluarkan. Netral/NA dikeluarkan. (H2.1.2: netral/NA = 0.)

## 6. Urutan penyaringan (dikunci)
1 tersentuh → 2 keluarkan A1 → 3 keluarkan ambigu-HTF/netral/NA → 4 keluarkan tersensor (= **pool eligible**) → 5 keluarkan S1 → 6 dapat dieksekusi → 7 embargo → 8 penjarangan → 9 IS/OOS.
- **Sensor**: `touchIdx + 80 > n − 1`.
- **S1**: `open(touchIdx+1)` sudah di luar sisi jauh OB (beli: open < lo; jual: open > hi) → tidak dapat dieksekusi. Dikeluarkan dari metrik primer. **S1% = S1 / pool eligible** per instrumen × HTF × kelas × periode (H2.1.2: 0,0–0,9% per sel; 0,3% total). Simulasi 0R/−1R untuk S1 hanya hipotetis, berlabel, tidak dicampur ke primer.
- **Split**: n = jumlah candle M15 seri; S = 600 + floor((n − 600) × 0,6) pada indeks candle (XAU S = 12.318; BTC S = 18.236). IS: touchIdx < S; OOS: touchIdx ≥ S. Event dengan touchIdx sama tidak terpisah.
- **Embargo**: event dengan touchIdx ∈ [S−80, S−1] dikeluarkan sebelum penjarangan.
- **Independensi**: penjarangan kronologis dari awal, jarak touchIdx ≥ 80 (semua arah; tie-break: brkIdx lalu fromIdx lebih kecil). Jendela outcome tepat `touchIdx+1 … touchIdx+80`. Jarak 81 = hanya sensitivitas; kronologis-dari-akhir = hanya sensitivitas.
- Ukuran sampel utama (H2.1.2, jumlah sampel bukan outcome), searah/berlawanan: XAU H1 IS 73/49, OOS 53/27; XAU H4 69/53, 45/35; BTC H1 110/74, 74/45; BTC H4 94/90, 72/47. Daftar event: `events2.csv` run `48920570210`.
- Tidak ada penyaringan, pemilihan, atau penggantian event berdasarkan outcome. Sampel utama tidak diubah setelah outcome dilihat.

## 7. Entri, SL, TP, horizon
- Entri = open candle touchIdx+1. SL = tepi jauh OB ∓ 1,0 × ATR14 (di candle sentuhan, `atrAtIndex`). TP = 2R, R = |entri − SL|.
- Pemeriksaan gap di open: bila open sudah melewati SL → keluar di open aktual (tanpa cap −1R); open melewati TP → keluar di open aktual. Gap menguntungkan diperlakukan simetris. Sensitivitas: gap menguntungkan dicap di TP.
- Dalam satu candle bila SL dan TP sama-sama tersentuh → SL didahulukan.
- Horizon primer 80: timeout = close candle touchIdx+80. Horizon 24 = trade yang sama dipotong di close candle touchIdx+24 (bukan uji terpisah; deskriptif).
- Tanpa bobot lot; R dalam satuan harga (per ons / per BTC).

## 8. Penanganan gap dan jeda pasar
- Primer: seluruh event sampel utama disertakan, termasuk jendela yang melintasi jeda. Jeda pasar TIDAK diperlakukan sebagai candle return nol; candle apa adanya pada data beku, harga bergerak lewat gap di open candle berikutnya (bagian 7).
- Penanda: jendela [touchIdx, touchIdx+80] diberi penanda `gap>8j` bila ada selisih waktu antar candle berurutan > langkah + 8 jam; `gap≤8j` bila ada jeda lebih kecil. Penanda dihitung dari timestamp, bukan dari outcome (H2.1.2: XAU 202 event: 142 jeda ≤8 jam, 37 jeda >8 jam; BTC 303: 1 jeda ≤8 jam, 0 >8 jam).
- **Sensitivitas jeda**: ulangi perhitungan primer tanpa event bertanda `gap>8j`. Laporkan jumlah dan proporsi event dikecualikan per kelas (searah/berlawanan) dan periode (IS/OOS). Sampel utama tidak diubah oleh sensitivitas ini.

## 9. Biaya
**[ASUMSI]** Skenario, bukan biaya aktual Deriv (spesifikasi Deriv XAUUSD/BTCUSD tidak dapat diambil). Satuan harga, pulang-pergi, sekali per trade: XAU rendah/sedang/tinggi 0,20/0,50/1,00 USD per ons; BTC 5/15/40 USD per BTC; plus tanpa biaya. R bersih = R kotor − C / risiko (risiko = |entri − SL| dalam satuan harga yang sama). Primer = biaya sedang.

## 10. Metrik primer dan inferensi
- Metrik primer: selisih rata-rata R bersih (searah − berlawanan), horizon 80, biaya sedang.
- Uji primer tunggal: XAUUSD M15, HTF H1, OOS. BTCUSD H1 = validasi terpisah (tidak mengoreksi uji primer). H4 = pembanding deskriptif. Hasil lain tidak dilabeli konfirmasi.
- Block bootstrap: blok = pekan UTC (Senin 00:00; indeks `(ms + 3×86.400.000) ÷ 604.800.000` pada waktu buka candle entri). 10.000 replikasi, resampling blok dengan pengembalian, selisih dihitung ulang tiap replikasi; minimum 12 blok per periode. Seed 20261212 (IS), 20261213 (OOS). CI persentil 95%, p dua sisi dari bootstrap.
- Urutan pembukaan: IS dibuka dahulu; OOS dibuka SATU kali setelah persetujuan terpisah. Tidak ada parameter yang boleh dipilih atau diubah setelah OOS dibuka.
- Pekan: XAU IS 27 / OOS 18 (±4,5 event/pekan); BTC IS 26 / OOS 18 (±7,1/±6,6).

## 11. Estimasi daya uji
**[ESTIMASI] dari jumlah sampel dan distribusi pekan saja; tidak ada outcome.** **[ASUMSI]** σ per trade = 1,3R, ICC antar-trade dalam pekan ρ = 0,05, DEFF = 1 + (m−1)ρ (m = event/pekan), α = 0,05 dua sisi, daya 80% (MDE ≈ 2,8 × SE). SE = σ·√(1/n₁+1/n₂)·√DEFF.

| Uji | n searah/berlawanan | DEFF | MDE (R) |
|---|---|---|---|
| XAU H1 OOS (primer) | 53/27 | 1,17 | 0,93 |
| XAU H1 IS | 73/49 | 1,18 | 0,73 |
| XAU H4 OOS | 45/35 | 1,17 | 0,89 |
| BTC H1 OOS | 74/45 | 1,28 | 0,78 |
| BTC H1 IS | 110/74 | 1,31 | 0,63 |
| BTC H4 OOS | 72/47 | 1,28 | 0,77 |

Karena MDE OOS primer (≈0,93R) > 0,5R, uji primer **dinyatakan sejak awal "kurang daya"**: hasil tak signifikan tidak berarti tak ada efek. Angka ini bukan hasil.

## 12. Kriteria interpretasi dan batas klaim
- **Terdukung**: IS dan OOS primer sama tanda, CI OOS 95% tidak memuat 0, arah sama pada BTC H1 dan pada skenario biaya rendah/tinggi.
- **Gagal direplikasi**: IS tampak berbeda, OOS tidak (CI memuat 0 atau tanda berlawanan).
- **Tidak meyakinkan**: selain itu. Label tambahan "kurang daya" bila MDE OOS > 0,5R (berlaku untuk primer).
- Sensitivitas (jarak 81, penjarangan mundur, jeda >8 jam, gap dicap, biaya, horizon 24) dilaporkan lengkap; tidak dipakai untuk memilih hasil.
- Batas klaim: satu periode data (± Feb–Des 2026), dua instrumen, biaya asumsi, event sentuhan pertama saja. Tidak ada klaim kausal, tidak ada klaim profit, tidak ada klaim stabilitas lintas rezim. Status riset Confluence/Shadow tetap BELUM CUKUP DATA. Tidak ada perubahan produksi dari hasil ini tanpa persetujuan terpisah.

## 13. Larangan dan penyimpangan
Penyimpangan dari dokumen ini wajib dicatat sebagai "penyimpangan" di laporan H2.2 dengan alasan. Belum ada izin menjalankan H2.2 pada saat dokumen ini dikunci.
