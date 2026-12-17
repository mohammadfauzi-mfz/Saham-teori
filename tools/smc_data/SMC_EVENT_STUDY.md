# SMC_EVENT_STUDY — Tahap 1 (XAUUSD dan BTCUSD, M5)

Sumber: snapshot Deriv **API** (bukan MT5). Mesin: `lib/smc.dart` apa adanya, dijalankan secara kausal per candle (stride 1, jendela 700 candle), via tes riset Dart di CI. Perhitungan statistik: Python.

## Definisi (ditetapkan sebelum pengujian)

- **Waktu mulai pengukuran** = penutupan candle saat event **pertama kali diketahui** oleh snapshot kausal (≥ waktu konfirmasi mesin). Harga awal = close candle itu. Return tidak dihitung dari harga sebelum event diketahui.
- **Arah event d**: bull = +1, bear = −1. Untuk sweep, arah = arah reversal setelah sweep (sweep low → bull). Bull dan bear **tidak digabung**.
- **Return searah** = d × (close[k+h] − close[k]) / ATR14[k], ATR dihitung hanya dari candle sampai k. h = 5/10/20 candle M5; **primer h = 10**.
- **Searah event** (P(searah)) = return searah > 0. Untuk Sweep ini = **reversal** (sesuai hipotesis), untuk BOS = **continuation** arah break, untuk CHoCH/MSS = lanjutan ke arah struktur baru, untuk FVG = harga bergerak searah gap. Berlawanan = 1 − P(searah) (tie diabaikan).
- **MFE** = ekskursi searah maksimum (high/low candle k+1..k+h terhadap close k, dalam ATR); **MAE** = ekskursi berlawanan maksimum.
- Event dengan horizon yang melewati gap data (candle tidak berurutan) dikeluarkan.
- Event: **SWEEP** (`liqEvents.isSweep`, fast/slow, semua sumber), **BOS**, **CHOCH** (semua), **MSS** (subset CHoCH dengan displacement; waktu diketahui = `confirmedAt`; dilaporkan sebagai bagian CHoCH/MSS, **di luar** keluarga BH), **FVG** (3-candle gap pada `hist`). Break `init` dibuang.

## Kontrol dan statistik

- **Kontrol**: semua candle yang tidak mengalami event bertipe sama pada candle itu, dicocokkan **per sel**: sesi UTC (Asia 0–7, Eropa 7–13, AS 13–21, lainnya) × rezim volatilitas (ATR14/close, tercile **IS saja**, batas dibekukan: XAU IS-tercile pada ATR/close, dihitung otomatis dan dibekukan di skrip, BTC idem) × tren sebelumnya (tanda close[k] − close[k−48]; ukuran sederhana, bukan fitur SMC). Return kontrol diberi arah d yang sama seperti event.
- **Excess** per event = return event − rata-rata kontrol pada sel yang sama. Efek = rata-rata excess (satuan ATR). CI95 dan p-value: **bootstrap blok-minggu** (resample minggu ISO; p dua sisi dari distribusi bootstrap).
- **Independensi**: event tumpang-tindih pada horizon yang sama tidak independen. Dilaporkan jumlah event mentah, jumlah event non-tumpang-tindih (jarak ≥ h candle per tipe dan arah), dan minggu (blok). Sampel independen efektif ≈ jumlah minggu (53 total; ≈ 21 OOS), bukan jumlah event.
- **IS/OOS**: pembagian kronologis 60/40 per instrumen, dibekukan (lihat SMC_DATA_AUDIT). Tidak ada pemilihan parameter.
- **Koreksi BH**: keluarga primer = 16 hipotesis (Sweep, BOS, CHoCH, FVG × bull/bear × XAU/BTC) pada h=10, semua periode. MSS, h=5/20, dan IS/OOS **sekunder/deskriptif** (p mentah, tanpa koreksi).

## Hasil primer (h = 10 candle, semua periode)

| Inst | Event | Arah | n event | n non-tumpang-tindih | minggu | Ret event (ATR) | Ret kontrol | Excess [CI95 blok-minggu] | p mentah | p-BH (16) | P(searah) event/kontrol |
|---|---|---|---|---|---|---|---|---|---|---|---|
| BTC | Sweep (reversal searah) | bull | 5364 | 3555 | 53 | +0.022 | -0.026 | +0.047 [-0.057; +0.154] | 0.371 | 0.810 | 52.1% / 50.6% |
| BTC | Sweep (reversal searah) | bear | 5323 | 3540 | 53 | +0.058 | +0.031 | +0.027 [-0.079; +0.135] | 0.616 | 0.879 | 53.2% / 50.7% |
| BTC | BOS | bull | 1900 | 1606 | 53 | -0.136 | -0.030 | -0.106 [-0.263; +0.051] | 0.178 | 0.810 | 43.8% / 48.7% |
| BTC | BOS | bear | 1931 | 1658 | 53 | -0.040 | +0.022 | -0.063 [-0.194; +0.073] | 0.348 | 0.810 | 45.5% / 48.8% |
| BTC | CHoCH | bull | 1986 | 1959 | 53 | +0.040 | -0.028 | +0.068 [-0.041; +0.184] | 0.243 | 0.810 | 50.3% / 49.7% |
| BTC | CHoCH | bear | 1994 | 1962 | 53 | +0.004 | +0.034 | -0.030 [-0.184; +0.131] | 0.707 | 0.879 | 47.1% / 50.3% |
| BTC | FVG | bull | 9855 | 4910 | 53 | +0.003 | -0.034 | +0.037 [-0.050; +0.125] | 0.390 | 0.810 | 48.4% / 49.4% |
| BTC | FVG | bear | 9871 | 4912 | 53 | +0.046 | +0.029 | +0.017 [-0.080; +0.114] | 0.739 | 0.879 | 48.5% / 49.8% |
| BTC | MSS (subset CHoCH) | bull | 1325 | 1313 | 53 | +0.125 | -0.032 | +0.157 [-0.019; +0.330] | 0.083 | - | 49.7% / 49.5% |
| BTC | MSS (subset CHoCH) | bear | 1322 | 1308 | 53 | +0.036 | +0.031 | +0.005 [-0.196; +0.209] | 0.945 | - | 46.0% / 50.0% |
| XAU | Sweep (reversal searah) | bull | 3624 | 2405 | 53 | -0.066 | -0.058 | -0.007 [-0.117; +0.103] | 0.897 | 0.897 | 49.8% / 49.2% |
| XAU | Sweep (reversal searah) | bear | 3476 | 2322 | 53 | +0.092 | +0.042 | +0.050 [-0.060; +0.166] | 0.385 | 0.810 | 52.2% / 51.1% |
| XAU | BOS | bull | 1215 | 1033 | 53 | -0.028 | -0.046 | +0.017 [-0.127; +0.159] | 0.824 | 0.879 | 46.6% / 48.6% |
| XAU | BOS | bear | 1295 | 1111 | 53 | +0.011 | +0.067 | -0.056 [-0.216; +0.114] | 0.506 | 0.810 | 48.2% / 50.7% |
| XAU | CHoCH | bull | 1246 | 1230 | 53 | -0.200 | -0.046 | -0.154 [-0.326; +0.015] | 0.075 | 0.810 | 47.0% / 49.1% |
| XAU | CHoCH | bear | 1246 | 1233 | 53 | +0.074 | +0.056 | +0.018 [-0.140; +0.173] | 0.807 | 0.879 | 49.9% / 51.0% |
| XAU | FVG | bull | 6018 | 3068 | 53 | +0.005 | -0.038 | +0.043 [-0.064; +0.153] | 0.449 | 0.810 | 48.8% / 49.3% |
| XAU | FVG | bear | 5850 | 3013 | 53 | +0.015 | +0.052 | -0.037 [-0.132; +0.058] | 0.461 | 0.810 | 49.8% / 50.6% |
| XAU | MSS (subset CHoCH) | bull | 779 | 770 | 53 | -0.189 | -0.042 | -0.147 [-0.350; +0.070] | 0.185 | - | 46.9% / 49.1% |
| XAU | MSS (subset CHoCH) | bear | 738 | 733 | 53 | -0.097 | +0.050 | -0.146 [-0.337; +0.072] | 0.169 | - | 47.7% / 50.8% |


Excess dalam satuan ATR (return searah event dikurangi kontrol strata). P(searah) = proporsi return searah > 0.

**Hasil: tidak satu pun dari 16 hipotesis primer signifikan** (p-BH terkecil 0.81; semua CI95 mencakup 0). Efek terbesar: |excess| ≤ 0.16 ATR, jauh di bawah ketidakpastian.

## IS vs OOS (h = 10, sekunder, p mentah tanpa koreksi)

| Inst | Event | Arah | Periode | n | Excess (ATR) [CI95] | p mentah |
|---|---|---|---|---|---|---|
| BTC | Sweep (reversal searah) | bull | IS | 3188 | +0.062 [-0.079; +0.209] | 0.368 |
| BTC | Sweep (reversal searah) | bull | OOS | 2176 | +0.021 [-0.130; +0.182] | 0.780 |
| BTC | Sweep (reversal searah) | bear | IS | 3205 | -0.009 [-0.137; +0.114] | 0.928 |
| BTC | Sweep (reversal searah) | bear | OOS | 2118 | +0.089 [-0.099; +0.279] | 0.360 |
| BTC | BOS | bull | IS | 1129 | -0.096 [-0.267; +0.073] | 0.273 |
| BTC | BOS | bull | OOS | 771 | -0.128 [-0.437; +0.157] | 0.398 |
| BTC | BOS | bear | IS | 1157 | -0.122 [-0.305; +0.074] | 0.206 |
| BTC | BOS | bear | OOS | 774 | +0.020 [-0.165; +0.202] | 0.803 |
| BTC | CHoCH | bull | IS | 1186 | +0.088 [-0.054; +0.225] | 0.228 |
| BTC | CHoCH | bull | OOS | 800 | +0.035 [-0.149; +0.233] | 0.734 |
| BTC | CHoCH | bear | IS | 1185 | +0.006 [-0.172; +0.190] | 0.943 |
| BTC | CHoCH | bear | OOS | 809 | -0.086 [-0.377; +0.205] | 0.583 |
| BTC | FVG | bull | IS | 5796 | +0.045 [-0.051; +0.137] | 0.371 |
| BTC | FVG | bull | OOS | 4059 | +0.019 [-0.135; +0.186] | 0.830 |
| BTC | FVG | bear | IS | 5854 | +0.031 [-0.080; +0.140] | 0.616 |
| BTC | FVG | bear | OOS | 4017 | -0.001 [-0.175; +0.160] | 0.981 |
| BTC | MSS (subset CHoCH) | bull | IS | 777 | +0.146 [-0.076; +0.361] | 0.196 |
| BTC | MSS (subset CHoCH) | bull | OOS | 548 | +0.176 [-0.084; +0.461] | 0.200 |
| BTC | MSS (subset CHoCH) | bear | IS | 791 | +0.099 [-0.131; +0.322] | 0.388 |
| BTC | MSS (subset CHoCH) | bear | OOS | 531 | -0.138 [-0.532; +0.259] | 0.482 |
| XAU | Sweep (reversal searah) | bull | IS | 2193 | -0.033 [-0.180; +0.101] | 0.628 |
| XAU | Sweep (reversal searah) | bull | OOS | 1428 | +0.036 [-0.126; +0.214] | 0.699 |
| XAU | Sweep (reversal searah) | bear | IS | 2070 | +0.055 [-0.044; +0.160] | 0.273 |
| XAU | Sweep (reversal searah) | bear | OOS | 1404 | +0.041 [-0.192; +0.286] | 0.749 |
| XAU | BOS | bull | IS | 752 | -0.049 [-0.233; +0.129] | 0.600 |
| XAU | BOS | bull | OOS | 463 | +0.114 [-0.105; +0.342] | 0.322 |
| XAU | BOS | bear | IS | 736 | +0.029 [-0.205; +0.254] | 0.839 |
| XAU | BOS | bear | OOS | 558 | -0.172 [-0.415; +0.075] | 0.164 |
| XAU | CHoCH | bull | IS | 740 | -0.249 [-0.436; -0.076] | 0.004 |
| XAU | CHoCH | bull | OOS | 505 | -0.005 [-0.322; +0.305] | 1.000 |
| XAU | CHoCH | bear | IS | 747 | +0.026 [-0.172; +0.229] | 0.812 |
| XAU | CHoCH | bear | OOS | 498 | +0.007 [-0.254; +0.248] | 0.946 |
| XAU | FVG | bull | IS | 3592 | -0.013 [-0.116; +0.101] | 0.782 |
| XAU | FVG | bull | OOS | 2424 | +0.122 [-0.081; +0.325] | 0.249 |
| XAU | FVG | bear | IS | 3331 | -0.036 [-0.160; +0.086] | 0.555 |
| XAU | FVG | bear | OOS | 2514 | -0.042 [-0.190; +0.105] | 0.585 |
| XAU | MSS (subset CHoCH) | bull | IS | 469 | -0.296 [-0.499; -0.076] | 0.007 |
| XAU | MSS (subset CHoCH) | bull | OOS | 309 | +0.078 [-0.315; +0.490] | 0.722 |
| XAU | MSS (subset CHoCH) | bear | IS | 452 | -0.091 [-0.358; +0.205] | 0.521 |
| XAU | MSS (subset CHoCH) | bear | OOS | 286 | -0.241 [-0.512; +0.023] | 0.078 |


Satu-satunya hasil IS yang menonjol, **XAU CHoCH bull IS (−0.249, p=0.004; MSS bull IS −0.296)**, hilang di OOS (−0.005 dan +0.078). Hanya 2 dari 40 sel IS/OOS dengan p<0.05 (keduanya XAU bull IS, saling tumpang-tindih karena MSS ⊂ CHoCH), sama dengan jumlah yang diharapkan secara kebetulan (≈2); tidak ada pola konsisten antar IS/OOS atau antar instrumen.

## Horizon sekunder (5 dan 20 candle; semua periode, p mentah)

| Inst | Event | Arah | h=5 excess | h=10 excess | h=20 excess |
|---|---|---|---|---|---|
| XAU | Sweep (reversal searah) | bull | -0.026 [-0.092; +0.041] | -0.007 [-0.117; +0.103] | -0.031 [-0.229; +0.169] |
| XAU | Sweep (reversal searah) | bear | +0.046 [-0.026; +0.119] | +0.050 [-0.060; +0.166] | +0.050 [-0.127; +0.230] |
| XAU | BOS | bull | +0.035 [-0.068; +0.142] | +0.017 [-0.127; +0.159] | +0.074 [-0.187; +0.313] |
| XAU | BOS | bear | -0.049 [-0.150; +0.057] | -0.056 [-0.216; +0.114] | -0.071 [-0.333; +0.197] |
| XAU | CHoCH | bull | -0.139 [-0.256; -0.027] | -0.154 [-0.326; +0.015] | -0.090 [-0.350; +0.183] |
| XAU | CHoCH | bear | -0.012 [-0.100; +0.078] | +0.018 [-0.140; +0.173] | +0.033 [-0.221; +0.283] |
| XAU | FVG | bull | +0.024 [-0.038; +0.089] | +0.043 [-0.064; +0.153] | +0.105 [-0.080; +0.288] |
| XAU | FVG | bear | -0.037 [-0.103; +0.027] | -0.037 [-0.132; +0.058] | -0.050 [-0.242; +0.128] |
| XAU | MSS (subset CHoCH) | bull | -0.100 [-0.232; +0.040] | -0.147 [-0.350; +0.070] | +0.067 [-0.283; +0.416] |
| XAU | MSS (subset CHoCH) | bear | -0.074 [-0.198; +0.052] | -0.146 [-0.337; +0.072] | -0.044 [-0.326; +0.253] |
| BTC | Sweep (reversal searah) | bull | +0.026 [-0.031; +0.083] | +0.047 [-0.057; +0.154] | +0.076 [-0.099; +0.248] |
| BTC | Sweep (reversal searah) | bear | +0.002 [-0.048; +0.053] | +0.027 [-0.079; +0.135] | -0.004 [-0.193; +0.178] |
| BTC | BOS | bull | -0.117 [-0.200; -0.033] | -0.106 [-0.263; +0.051] | -0.113 [-0.378; +0.154] |
| BTC | BOS | bear | -0.048 [-0.130; +0.034] | -0.063 [-0.194; +0.073] | -0.157 [-0.374; +0.061] |
| BTC | CHoCH | bull | +0.088 [+0.002; +0.177] | +0.068 [-0.041; +0.184] | +0.115 [-0.068; +0.300] |
| BTC | CHoCH | bear | -0.038 [-0.117; +0.041] | -0.030 [-0.184; +0.131] | -0.038 [-0.261; +0.187] |
| BTC | FVG | bull | +0.025 [-0.026; +0.076] | +0.037 [-0.050; +0.125] | +0.026 [-0.129; +0.180] |
| BTC | FVG | bear | -0.012 [-0.068; +0.047] | +0.017 [-0.080; +0.114] | -0.052 [-0.227; +0.110] |
| BTC | MSS (subset CHoCH) | bull | +0.174 [+0.047; +0.306] | +0.157 [-0.019; +0.330] | +0.213 [-0.022; +0.455] |
| BTC | MSS (subset CHoCH) | bear | -0.043 [-0.145; +0.057] | +0.005 [-0.196; +0.209] | -0.031 [-0.313; +0.264] |


Pada h=5 ada 4 CI yang tidak mencakup 0 (XAU CHoCH bull −0.139; BTC BOS bull −0.117; BTC CHoCH bull +0.088, batas bawah +0.002; BTC MSS bull +0.174), tetapi dari 40 sel sekunder (h=5 dan h=20, 2×20) tanpa koreksi, ≈2 sel diharapkan karena kebetulan (4 teramati, tetapi sel-sel itu tidak independen: MSS ⊂ CHoCH); tanda efek tidak konsisten (CHoCH bull negatif di XAU, positif di BTC) dan hilang di h=10 dan h=20. Dianggap **tidak bermakna** (eksploratori).

## MFE dan MAE (h = 10, ATR)

| Inst | Event | Arah | MFE event | MFE kontrol | MAE event | MAE kontrol | selisih MFE [CI] | selisih MAE [CI] |
|---|---|---|---|---|---|---|---|---|
| BTC | Sweep (reversal searah) | bull | 1.950 | 1.844 | 2.066 | 1.921 | +0.105 [+0.027; +0.187] | +0.145 [+0.059; +0.237] |
| BTC | Sweep (reversal searah) | bear | 1.936 | 1.890 | 1.983 | 1.887 | +0.045 [-0.025; +0.122] | +0.096 [+0.013; +0.177] |
| BTC | BOS | bull | 2.065 | 1.906 | 2.046 | 1.875 | +0.158 [+0.034; +0.283] | +0.170 [+0.083; +0.260] |
| BTC | BOS | bear | 2.179 | 1.936 | 2.009 | 1.827 | +0.242 [+0.116; +0.374] | +0.182 [+0.115; +0.252] |
| BTC | CHoCH | bull | 2.050 | 1.880 | 1.830 | 1.915 | +0.170 [+0.056; +0.302] | -0.086 [-0.165; -0.010] |
| BTC | CHoCH | bear | 2.106 | 1.932 | 1.970 | 1.884 | +0.174 [+0.071; +0.280] | +0.086 [-0.016; +0.193] |
| BTC | FVG | bull | 1.975 | 1.890 | 1.845 | 1.910 | +0.085 [-0.004; +0.181] | -0.065 [-0.110; -0.019] |
| BTC | FVG | bear | 2.045 | 1.927 | 1.879 | 1.861 | +0.118 [+0.030; +0.205] | +0.018 [-0.039; +0.074] |
| BTC | MSS (subset CHoCH) | bull | 2.200 | 1.885 | 1.795 | 1.911 | +0.315 [+0.138; +0.519] | -0.116 [-0.215; -0.012] |
| BTC | MSS (subset CHoCH) | bear | 2.153 | 1.942 | 1.968 | 1.884 | +0.211 [+0.063; +0.357] | +0.084 [-0.031; +0.197] |
| XAU | Sweep (reversal searah) | bull | 1.778 | 1.713 | 2.029 | 1.866 | +0.065 [-0.002; +0.133] | +0.163 [+0.078; +0.255] |
| XAU | Sweep (reversal searah) | bear | 1.927 | 1.836 | 1.775 | 1.727 | +0.092 [+0.020; +0.167] | +0.048 [-0.035; +0.129] |
| XAU | BOS | bull | 1.885 | 1.729 | 1.877 | 1.832 | +0.156 [+0.049; +0.265] | +0.046 [-0.049; +0.144] |
| XAU | BOS | bear | 2.004 | 1.885 | 1.843 | 1.706 | +0.118 [-0.014; +0.265] | +0.138 [+0.068; +0.210] |
| XAU | CHoCH | bull | 1.742 | 1.727 | 2.005 | 1.854 | +0.015 [-0.126; +0.162] | +0.152 [+0.043; +0.265] |
| XAU | CHoCH | bear | 2.067 | 1.876 | 1.823 | 1.733 | +0.191 [+0.082; +0.311] | +0.090 [-0.010; +0.188] |
| XAU | FVG | bull | 1.793 | 1.723 | 1.802 | 1.837 | +0.070 [-0.008; +0.155] | -0.035 [-0.093; +0.024] |
| XAU | FVG | bear | 1.949 | 1.866 | 1.807 | 1.714 | +0.083 [-0.002; +0.173] | +0.093 [+0.030; +0.157] |
| XAU | MSS (subset CHoCH) | bull | 1.826 | 1.722 | 2.061 | 1.844 | +0.104 [-0.084; +0.312] | +0.218 [+0.106; +0.334] |
| XAU | MSS (subset CHoCH) | bear | 2.037 | 1.864 | 1.925 | 1.724 | +0.173 [+0.021; +0.345] | +0.201 [+0.075; +0.338] |


MFE dan MAE event berada dalam kisaran kontrol; tidak ada asimetri MFE/MAE yang konsisten.

## Grafik

`grafik_1_distribusi_return.png`, `grafik_2_searah_vs_kontrol.png`, `grafik_3_mfe_mae.png`, `grafik_4_excess_event_vs_kontrol.png`. Grafik 5–7 (rezim volatilitas, MTF, Monte Carlo) **tidak dibuat** karena Tahap 3–5 tidak dijalankan (lihat laporan utama).

## Keterbatasan kontrol

Kontrol dicocokkan pada 24 sel sederhana. Sel tidak menangkap struktur SMC yang menyertai event (mis. FVG hampir selalu menyertai break), jadi kontrol "tanpa event bertipe sama" tidak steril dari event SMC lain. Event dan kontrol berbagi periode yang sama sehingga drift pasar umum dibatalkan, tetapi dependensi serial tetap hanya diatasi oleh blok-minggu.
