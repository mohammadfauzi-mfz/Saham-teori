# ORB 3 jam (09:00–12:00 WITA) — laporan backtest eksploratori (XAUUSD M5, Deriv; INDIKATIF)
Dibuat: 2026-12-17T13:29:58+00:00 UTC. **Bukan data MT5.** Biaya CL/CM/CH = ASUMSI ([0.2, 0.5, 1.0] USD/ons round-trip), bukan spread terukur.

> Peringatan: penelitian eksploratori. Bukan data MT5, bukan persetujuan implementasi. Video sumber tidak tersedia di sesi ini; semua aturan di luar instruksi tertulis adalah asumsi. Equity curve: lihat `ORB_3H_WITA_equity.png` (kiri: ORB 3 jam vs kontrol 15 menit; kanan: alternatif exit).

## 1. Data
- Snapshot beku `tools/orb_data/m5_XAUUSD_raw.csv.gz` (tidak ditarik ulang, tidak diubah): baris mentah 71403; candle valid unik 70037; duplikat identik dibuang 1338; duplikat konflik dikarantina 1; epoch tak sejajar 300 dtk dikarantina (tidak dibulatkan) 26; OHLC tidak valid 0.
- Rentang candle: 2025-12-15 06:55 → 2026-12-17 09:55 UTC (±367 hari).
- Hari kerja WITA (Sen–Jum) dalam rentang: 262; sesi valid: 259 (2025-12-16 → 2026-12-16); tidak valid: {'OR_tidak_lengkap': 3}. Candle yang dipakai langsung: 36 bar range + jendela dagang 04:00–16:00 UTC per sesi valid (46620 bar maksimum).
- Kecukupan: tersedia data ±1 tahun; **OOS independen < 100 transaksi diperkirakan** (lihat §4) ⇒ eksploratori, bukan validasi statistik. Video sumber **tidak dilampirkan/ tidak dapat diakses** pada sesi ini ⇒ aturan di luar instruksi tertulis Anda tidak dapat diverifikasi.

## 2. Definisi yang diuji (primer) dan pemisahan asumsi
| Elemen | Nilai | Status |
|---|---|---|
| Range | High/Low 36 candle M5, 09:00–11:55 WITA (01:00–03:55 UTC); dikunci pukul 12:00 WITA | Instruksi Anda |
| Hari | Senin–Jumat menurut tanggal WITA (UTC+8 tetap, tanpa DST) | Instruksi + ASUMSI hari |
| Entry | Buy stop di High range, Sell stop di Low range; hanya sejak candle 12:00 WITA; satu transaksi per hari | Instruksi; "satu per hari" = ASUMSI |
| Buffer di luar High/Low | 0 (entry tepat di batas) | ASUMSI (video tidak tersedia) |
| Stop loss | batas range lawan (BUY: Low; SELL: High) | Instruksi |
| Take profit | Tidak ada pada hasil primer. Alternatif TP 1R/2R (R = lebar range) di §5 sebagai analisis terpisah | ASUMSI / tidak diketahui |
| Batas waktu & exit | Pending order dibatalkan dan posisi ditutup di close candle terakhir 15:55 UTC (23:55 WITA). Alternatif: 20:00 UTC (§5) | ASUMSI |
| Pembatalan order tak terisi | Pada batas waktu; sisi lawan setelah terisi menjadi SL (tidak ada order balik) | ASUMSI |
| Kedua level tersentuh satu candle M5 | Open di antara level dan keduanya tersentuh ⇒ rugi tepat 1R (apa pun urutannya, sisi lain = SL). Open di luar level ⇒ isi di Open (gap) | ASUMSI konservatif (AC=AM untuk desain ini) |
| Gap | Isi di Open bila Open melewati level; keluar di Open bila Open melewati SL | ASUMSI eksekusi |
| Biaya | CL/CM/CH = 0,20/0,50/1,00 USD per ons per round-trip; komisi/swap = 0 | ASUMSI (bukan spread MT5) |
| Split | 60% sesi valid awal = IS, 40% = OOS; tidak ada parameter dipilih dari OOS | Instruksi |

## 3. Statistik range dan frekuensi (semua sesi valid)
- Lebar range: rata-rata 42.12 poin (0.951% Open); median 35.42 poin (0.808% Open); P10–P90 22.0–65.7 poin.
- Frekuensi breakout (trigger tersentuh 12:00–23:55 WITA): 255/259 sesi = 98.5%. BUY 124, SELL 131, ambigu (kedua sisi satu candle) 0; isi-gap 2.
- Kedua sisi range tersentuh dalam jendela dagang: 84/259 sesi = 32.4% (pada 33% dari hari yang bertransaksi).
- Setelah breakout, close kembali ke dalam range (≥1 bar): 240/255 = 94.1%; kena SL (menembus range penuh): 84/255 = 32.9%.

## 4. Hasil primer (SL batas range, exit 15:55 UTC, tanpa TP, buffer 0)
- Sesi valid 259 (IS 155, OOS 104); transaksi 255 (IS 152, OOS 103); satu transaksi per hari tanpa tumpang-tindih waktu antar hari ⇒ transaksi independen secara waktu = 255; **OOS 103 ≥ 100 ⇒ memenuhi ambang jumlah**.

Sensitivitas biaya (semua sampel):

| kelompok | n | win rate | expectancy (poin) | expectancy (% Open) | expectancy (R) | PF | MaxDD (poin) | boot 95% (poin) |
|---|---|---|---|---|---|---|---|---|
| CL (0.2) semua | 255 | 49.8% | 7.103 | 0.1663% | 0.245R | 1.49 | 274.0 | [2.47; 11.58] |
| CM (0.5) semua | 255 | 49.8% | 6.803 | 0.1594% | 0.236R | 1.47 | 279.7 | [2.17; 11.28] |
| CH (1.0) semua | 255 | 49.0% | 6.303 | 0.1480% | 0.221R | 1.43 | 289.2 | [1.67; 10.78] |
| bruto (tanpa biaya) | 255 | 50.2% | 7.303 | 0.1709% | 0.251R | 1.51 | 270.2 | [2.67; 11.78] |

IS vs OOS:

| kelompok | n | win rate | expectancy (poin) | expectancy (% Open) | expectancy (R) | PF | MaxDD (poin) | boot 95% (poin) |
|---|---|---|---|---|---|---|---|---|
| CL IS | 152 | 47.4% | 5.954 | 0.1316% | 0.234R | 1.36 | 274.0 | [-0.90; 12.58] |
| CL OOS | 103 | 53.4% | 8.800 | 0.2175% | 0.260R | 1.77 | 156.9 | [2.98; 14.95] |
| CM IS | 152 | 47.4% | 5.654 | 0.1250% | 0.226R | 1.34 | 279.7 | [-1.20; 12.28] |
| CM OOS | 103 | 53.4% | 8.500 | 0.2102% | 0.251R | 1.73 | 158.7 | [2.68; 14.65] |
| CH IS | 152 | 46.7% | 5.154 | 0.1141% | 0.211R | 1.31 | 289.2 | [-1.70; 11.78] |
| CH OOS | 103 | 52.4% | 8.000 | 0.1980% | 0.235R | 1.67 | 161.7 | [2.18; 14.15] |

- CM: rata-rata profit 42.90 poin, rata-rata loss -29.02 poin ⇒ R/R realisasi 1.48; PF 1.47; MaxDD 279.7 poin (satuan harga XAUUSD; jangan dibandingkan dengan BTC).
- Win rate CM 49.8% (Wilson 95% [43.7; 55.9]).

Distribusi per hari (WITA) dan bulan (CM, poin/trade; sampel kecil ⇒ deskriptif):

| kelompok | n | win rate | expectancy poin | jumlah poin |
|---|---|---|---|---|
| Senin | 52 | 42.3% | -2.296 | -119.4 |
| Selasa | 53 | 54.7% | 9.893 | 524.3 |
| Rabu | 53 | 56.6% | 9.826 | 520.8 |
| Kamis | 47 | 55.3% | 13.147 | 617.9 |
| Jumat | 50 | 40.0% | 3.824 | 191.2 |
| 2025-12 | 11 | 54.5% | 17.070 | 187.8 |
| 2026-01 | 21 | 47.6% | 2.342 | 49.2 |
| 2026-02 | 19 | 47.4% | -3.115 | -59.2 |
| 2026-03 | 22 | 50.0% | 19.440 | 427.7 |
| 2026-04 | 21 | 23.8% | -8.005 | -168.1 |
| 2026-05 | 21 | 57.1% | 9.448 | 198.4 |
| 2026-06 | 21 | 47.6% | 4.313 | 90.6 |
| 2026-07 | 22 | 50.0% | 2.784 | 61.2 |
| 2026-08 | 21 | 57.1% | 15.515 | 325.8 |
| 2026-09 | 22 | 59.1% | 11.620 | 255.7 |
| 2026-10 | 22 | 50.0% | 1.596 | 35.1 |
| 2026-11 | 20 | 60.0% | 15.920 | 318.4 |
| 2026-12 | 12 | 41.7% | 1.023 | 12.3 |

BUY: n=124 exp=6.631; SELL: n=131 exp=6.966 (CM; ambigu dihitung BUY sebagai label, rugi 1R).

## 5. Alternatif exit — analisis TERPISAH (bukan pilihan; tidak ada pemilihan dari OOS). CM.
| kelompok | n | win rate | expectancy (poin) | expectancy (% Open) | expectancy (R) | PF | MaxDD (poin) | boot 95% (poin) |
|---|---|---|---|---|---|---|---|---|
| SL range + exit 15:55 UTC (PRIMER) · semua | 255 | 49.8% | 6.803 | 0.1594% | 0.236R | 1.47 | 279.7 | [2.17; 11.28] |
| SL range + exit 15:55 UTC (PRIMER) · IS | 152 | 47.4% | 5.654 | 0.1250% | 0.226R | 1.34 | 279.7 | [-1.20; 12.28] |
| SL range + exit 15:55 UTC (PRIMER) · OOS | 103 | 53.4% | 8.500 | 0.2102% | 0.251R | 1.73 | 158.7 | [2.68; 14.65] |
| alt batas waktu 20:00 UTC · semua | 250 | 48.0% | 7.127 | 0.1619% | 0.231R | 1.43 | 269.7 | [2.13; 12.20] |
| alt batas waktu 20:00 UTC · IS | 149 | 48.3% | 6.683 | 0.1437% | 0.228R | 1.37 | 269.7 | [-0.20; 13.60] |
| alt batas waktu 20:00 UTC · OOS | 101 | 47.5% | 7.781 | 0.1888% | 0.237R | 1.57 | 253.9 | [0.69; 15.04] |
| TP 1R (R=lebar range) + SL + exit 15:55 · semua | 255 | 53.7% | 2.385 | 0.0613% | 0.066R | 1.18 | 408.3 | [-1.77; 6.71] |
| TP 1R (R=lebar range) + SL + exit 15:55 · IS | 152 | 51.3% | 1.230 | 0.0360% | 0.037R | 1.08 | 408.3 | [-5.17; 7.82] |
| TP 1R (R=lebar range) + SL + exit 15:55 · OOS | 103 | 57.3% | 4.088 | 0.0986% | 0.108R | 1.38 | 158.7 | [-0.48; 9.12] |
| TP 2R + SL + exit 15:55 · semua | 255 | 50.2% | 4.605 | 0.1128% | 0.165R | 1.32 | 284.1 | [0.58; 8.59] |
| TP 2R + SL + exit 15:55 · IS | 152 | 48.0% | 2.837 | 0.0684% | 0.141R | 1.17 | 284.1 | [-3.26; 8.31] |
| TP 2R + SL + exit 15:55 · OOS | 103 | 53.4% | 7.214 | 0.1783% | 0.200R | 1.62 | 158.7 | [1.98; 12.59] |

(Catatan: untuk TP, SL didahulukan bila SL dan TP tersentuh dalam candle yang sama (konservatif).)

## 6. Perbandingan dengan ORB 15 menit
Tiga pembanding, dengan keterbatasan masing-masing:

**(a) Kontrol aturan identik (baru; bukan mengubah baseline lama):** ORB 15 menit pada sesi 09:00 WITA yang sama (range 09:00–09:15 WITA = 3 candle), aturan eksekusi persis sama dengan ORB 3 jam (stop di batas range, SL di batas lawan, exit 15:55 UTC, biaya sama). Periode data sama.

| kelompok | n | win rate | expectancy (poin) | expectancy (% Open) | expectancy (R) | PF | MaxDD (poin) | boot 95% (poin) |
|---|---|---|---|---|---|---|---|---|
| ORB 3 jam CL | 255 | 49.8% | 7.103 | 0.1663% | 0.245R | 1.49 | 274.0 | [2.47; 11.58] |
| ORB 3 jam CM | 255 | 49.8% | 6.803 | 0.1594% | 0.236R | 1.47 | 279.7 | [2.17; 11.28] |
| ORB 3 jam CH | 255 | 49.0% | 6.303 | 0.1480% | 0.221R | 1.43 | 289.2 | [1.67; 10.78] |
| ORB 15 menit (kontrol, aturan identik) CL | 259 | 34.7% | 6.053 | 0.1404% | 0.503R | 1.48 | 344.3 | [1.28; 10.90] |
| ORB 15 menit (kontrol, aturan identik) CM | 259 | 34.4% | 5.753 | 0.1335% | 0.482R | 1.45 | 349.7 | [0.98; 10.60] |
| ORB 15 menit (kontrol, aturan identik) CH | 259 | 34.4% | 5.253 | 0.1221% | 0.448R | 1.40 | 358.7 | [0.48; 10.10] |

- Lebar range 15 menit: rata-rata 19.87 poin (0.446% Open), median 16.19; sesi valid 259; transaksi 259 (100%); IS 155/OOS 104. Rasio biaya CM terhadap lebar (median): 3 jam 1.41% vs 15 menit 3.09%.
- Selisih berpasangan (3 jam − 15 menit), hari yang bertransaksi di keduanya (n=255), CM, % Open per transaksi: 0.0312% [boot 95% -0.0895; 0.1637] (CI mencakup 0 ⇒ tidak ada selisih terukur). Catatan: hari bertransaksi berbeda antar-metode, sehingga sampel berpasangan bias ke hari breakout cepat.

**(b) Baseline 4b ORB 15 menit (A.ST.O15, XPS) — TIDAK sebanding penuh**, hanya rujukan (CM, semua sampel; dari laporan 4b/4c):
| baseline 4b | sesi | n | win rate | expectancy poin | expectancy %Open | PF |
|---|---|---|---|---|---|---|
| A.XLO.O15.ST.XPS | London 08:00–16:30 | 236 | 50,4% | +5,233 | +0,1155% | 1,40 |
| A.XNY.O15.ST.XPS | NY 09:30–16:00 | 188 | 45,2% | +1,83 | +0,0336% | 1,16 |
- Ketidaksebandingan: sesi berbeda (Asia 09:00 WITA vs London/NY), trigger = High/Low OR + Stretch (jarak 10-sesi) vs tepat di batas range, SL = trigger lawan (jarak Stretch) vs batas range, sehingga skala risiko dan frekuensi berbeda. Perbandingan yang adil hanya (a).

**(c) Per risiko (R):** expectancy dalam R (lebar range): ORB 3 jam 0.236R vs ORB 15 menit kontrol 0.482R (CM).

## 6b. Diagnostik: apakah arah breakout memprediksi pergerakan harga sampai cutoff? (tanpa SL; uji permutasi 20.000×)
- ORB 3 jam: n=255; rata-rata d·(close cutoff − harga isi) = 8.61 poin; hit 54.9%; p-permutasi = 0.0131; IS: rata2 7.08 (p=0.166); OOS: rata2 10.86 (p=0.010)
- ORB 15 menit (kontrol): n=259; rata-rata d·(close cutoff − harga isi) = 4.74 poin; hit 56.8%; p-permutasi = 0.2450; IS: rata2 -1.15 (p=0.851); OOS: rata2 13.53 (p=0.008)
- Interpretasi: p kecil berarti arah breakout pertama berkaitan dengan kelanjutan sampai cutoff (momentum intrahari) — ini diagnostik terpisah dari PnL SL/exit dan tidak dikoreksi multiplisitas.

## 7. Keterbatasan dan risiko bias
- Video sumber tidak tersedia ⇒ buffer, TP, batas waktu, pembatalan tidak dapat diverifikasi; semua = asumsi.
- Data Deriv API (bukan MT5), eksekusi bar-based (urutan intrabar tidak diketahui), biaya asumsi, komisi/swap/slippage nyata tidak dimodelkan.
- Satu tahun data, satu rezim; sesi Asia/WITA; OOS kecil ⇒ daya statistik rendah; bootstrap blok-minggu.
- Libur/hari tipis dan penutupan awal XAU menyebabkan sesi tidak valid (dibuang, dilaporkan).
- Perbandingan dengan baseline 4b tidak apple-to-apple; hanya kontrol (a) yang sebanding. Total profit lebih besar tidak dipakai sebagai alasan memilih.
- Jumlah analisis tambahan (exit alternatif, per hari/bulan) bersifat deskriptif; tidak dikoreksi multiplisitas dan tidak boleh dipakai untuk memilih parameter.

## 8. Kesimpulan (eksploratori; bukan persetujuan implementasi)
**Ada indikasi yang layak diteliti lebih lanjut, tetapi belum ada bukti edge, dan "range 3 jam" bukan terbukti sebagai sumbernya.**

Mendukung:
- Primer (SL batas range, exit 23:55 WITA, CM): +6,80 poin/trade (+0,159% Open; +0,236R), PF 1,47, bootstrap 95% [+2,2; +11,3] poin; hasil positif juga di CL dan CH.
- OOS (n=103, tepat di atas ambang 100): +8,50 poin, PF 1,73, CI [+2,7; +14,7]; IS +5,65 (CI [−1,2; +12,3] mencakup 0). Tanda sama di IS dan OOS.
- Uji permutasi arah breakout vs pergerakan sampai cutoff: p=0,013 (OOS p=0,010; IS p=0,17). 11 dari 13 bulan berekspektasi positif.

Melemahkan:
- **Tidak lebih baik dari ORB 15 menit dengan aturan identik** pada sesi yang sama: kontrol 15 menit juga positif (+5,75 poin; CI [+1,0; +10,6]) dan per R lebih tinggi (0,48R vs 0,24R). Selisih berpasangan 3 jam − 15 menit = +0,031% Open, CI [−0,090; +0,164] mencakup 0. Dugaan: efek lebih terkait momentum sesi (breakout dari range Asia ke jam London/New York) daripada panjang range; ini belum diuji.
- Hasil sensitif terhadap exit: TP 1R menurunkan expectancy ke +2,39 poin (CI [−1,8; +6,7] mencakup 0); TP 2R +4,61; batas waktu 20:00 UTC +7,13.
- Breakout terjadi di 98,5% sesi dan 94% di antaranya sempat close kembali ke dalam range; 33% terkena SL. Win rate hanya 49,8%; keuntungan datang dari rata-rata profit (42,9) > rata-rata loss (29,0).
- Senin negatif (−2,3 poin), April 2026 buruk (win rate 24%); ini deskriptif, tidak dikoreksi multiplisitas.
- Entry di level tepat tanpa slippage, biaya asumsi, data Deriv (bukan MT5), satu tahun/satu rezim, aturan video tidak dapat diverifikasi (semua asumsi).

Langkah yang masuk akal bila Anda setuju (belum dikerjakan): validasi dengan ekspor MT5 dan periode lebih panjang, serta pengujian apakah efeknya melekat pada jam sesi (bukan pada panjang range). Saya berhenti di sini sesuai instruksi.
