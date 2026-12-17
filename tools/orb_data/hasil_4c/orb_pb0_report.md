# PB0 e X23 — penelitian eksploratori terpisah (INDIKATIF; baseline 4b tidak diubah)
Data: snapshot M5 beku (XAU 71403 baris, BTC 107075 baris mentah). Zona waktu: Python zoneinfo (pembanding silang paket Dart).

## A. PB0 — kelanjutan arah setelah trigger pertama (tidak dipakai sebagai filter pre-entry)
Statistik = rata-rata d·r, d = arah sisi pertama tersentuh, r = P(tutup bar ke-i+h−1) − harga isi (poin). Nol: d tidak berhubungan dengan r (uji permutasi 20.000×, acak d antar-sesi; mengendalikan drift). "demean" = r dikurangi rata-rata r sampel.
- S XLO 2h: n=232 (ambigu dibuang 0, horizon tak lengkap dibuang 7); rata-rata d·r = -0.354 poin (-0.0051% Open); hit 48.7% (Wilson [42.3; 55.1]); boot-minggu 95% [-2.751; 1.818]; p-permutasi 0.8246; demean: -0.339, p=0.8368
    IS: n=137 rata2=-1.126 hit=50.4% p=0.655 | OOS: n=95 rata2=0.760 hit=46.3% p=0.622
- S XLO 3h: n=225 (ambigu dibuang 0, horizon tak lengkap dibuang 14); rata-rata d·r = -1.286 poin (-0.0237% Open); hit 48.0% (Wilson [41.6; 54.5]); boot-minggu 95% [-4.466; 1.608]; p-permutasi 0.4879; demean: -1.271, p=0.4915
    IS: n=135 rata2=-2.834 hit=45.9% p=0.300 | OOS: n=90 rata2=1.035 hit=51.1% p=0.628
- S XNY 2h: n=205 (ambigu dibuang 0, horizon tak lengkap dibuang 2); rata-rata d·r = 0.199 poin (0.0002% Open); hit 48.3% (Wilson [41.5; 55.1]); boot-minggu 95% [-3.370; 3.957]; p-permutasi 0.9330; demean: 0.161, p=0.9462
    IS: n=123 rata2=-0.083 hit=46.3% p=0.981 | OOS: n=82 rata2=0.622 hit=51.2% p=0.785
- S XNY 3h: n=205 (ambigu dibuang 0, horizon tak lengkap dibuang 2); rata-rata d·r = -0.775 poin (-0.0197% Open); hit 51.7% (Wilson [44.9; 58.5]); boot-minggu 95% [-5.147; 3.586]; p-permutasi 0.7469; demean: -0.823, p=0.7377
    IS: n=123 rata2=-0.384 hit=52.8% p=0.918 | OOS: n=82 rata2=-1.361 hit=50.0% p=0.653
- S BU 2h: n=335 (ambigu dibuang 0, horizon tak lengkap dibuang 1); rata-rata d·r = 3.659 poin (-0.0023% Open); hit 46.6% (Wilson [41.3; 51.9]); boot-minggu 95% [-57.935; 63.880]; p-permutasi 0.9033; demean: 4.284, p=0.8916
    IS: n=202 rata2=-9.752 hit=46.5% p=0.812 | OOS: n=133 rata2=24.028 hit=46.6% p=0.596
- S BU 3h: n=332 (ambigu dibuang 0, horizon tak lengkap dibuang 4); rata-rata d·r = -11.336 poin (-0.0228% Open); hit 47.0% (Wilson [41.7; 52.4]); boot-minggu 95% [-77.543; 52.689]; p-permutasi 0.7543; demean: -10.427, p=0.7676
    IS: n=201 rata2=-18.645 hit=47.3% p=0.665 | OOS: n=131 rata2=-0.121 hit=46.6% p=0.999
- A15 XLO 2h: n=221 (ambigu dibuang 0, horizon tak lengkap dibuang 15); rata-rata d·r = 2.326 poin (0.0551% Open); hit 51.1% (Wilson [44.6; 57.6]); boot-minggu 95% [-0.911; 5.871]; p-permutasi 0.1885; demean: 2.416, p=0.1632
    IS: n=130 rata2=3.737 hit=51.5% p=0.157 | OOS: n=91 rata2=0.311 hit=50.5% p=0.876
- A15 XLO 3h: n=202 (ambigu dibuang 0, horizon tak lengkap dibuang 34); rata-rata d·r = 2.773 poin (0.0651% Open); hit 49.5% (Wilson [42.7; 56.3]); boot-minggu 95% [-1.241; 7.118]; p-permutasi 0.2253; demean: 2.764, p=0.2264
    IS: n=119 rata2=3.339 hit=47.1% p=0.317 | OOS: n=83 rata2=1.961 hit=53.0% p=0.520
- A15 XNY 2h: n=176 (ambigu dibuang 0, horizon tak lengkap dibuang 12); rata-rata d·r = 0.156 poin (-0.0030% Open); hit 48.3% (Wilson [41.0; 55.6]); boot-minggu 95% [-3.832; 5.389]; p-permutasi 0.9480; demean: -0.213, p=0.9306
    IS: n=105 rata2=2.210 hit=49.5% p=0.535 | OOS: n=71 rata2=-2.883 hit=46.5% p=0.184
- A15 XNY 3h: n=172 (ambigu dibuang 0, horizon tak lengkap dibuang 16); rata-rata d·r = -0.961 poin (-0.0299% Open); hit 47.7% (Wilson [40.3; 55.1]); boot-minggu 95% [-5.750; 4.969]; p-permutasi 0.7228; demean: -1.488, p=0.5721
    IS: n=103 rata2=1.488 hit=48.5% p=0.715 | OOS: n=69 rata2=-4.616 hit=46.4% p=0.129
- A15 BU 2h: n=327 (ambigu dibuang 0, horizon tak lengkap dibuang 2); rata-rata d·r = 3.572 poin (0.0066% Open); hit 46.8% (Wilson [41.4; 52.2]); boot-minggu 95% [-49.279; 55.912]; p-permutasi 0.9054; demean: 2.429, p=0.9300
    IS: n=195 rata2=12.918 hit=48.2% p=0.734 | OOS: n=132 rata2=-10.235 hit=44.7% p=0.820
- A15 BU 3h: n=324 (ambigu dibuang 0, horizon tak lengkap dibuang 5); rata-rata d·r = -8.211 poin (-0.0040% Open); hit 47.2% (Wilson [41.9; 52.7]); boot-minggu 95% [-74.094; 58.909]; p-permutasi 0.8321; demean: -10.044, p=0.7986
    IS: n=194 rata2=-13.240 hit=48.5% p=0.784 | OOS: n=130 rata2=-0.707 hit=45.4% p=0.989
- F XLO 2h: n=239 (ambigu dibuang 1, horizon tak lengkap dibuang 1); rata-rata d·r = -0.985 poin (-0.0230% Open); hit 43.5% (Wilson [37.4; 49.9]); boot-minggu 95% [-3.302; 1.615]; p-permutasi 0.4452; demean: -1.117, p=0.3813
    IS: n=142 rata2=-1.273 hit=42.3% p=0.523 | OOS: n=97 rata2=-0.564 hit=45.4% p=0.687
- F XLO 3h: n=239 (ambigu dibuang 1, horizon tak lengkap dibuang 1); rata-rata d·r = -0.957 poin (-0.0219% Open); hit 45.2% (Wilson [39.0; 51.5]); boot-minggu 95% [-3.498; 1.856]; p-permutasi 0.4820; demean: -1.143, p=0.4059
    IS: n=142 rata2=-0.294 hit=45.1% p=0.883 | OOS: n=97 rata2=-1.928 hit=45.4% p=0.233
- F XNY 2h: n=207 (ambigu dibuang 2, horizon tak lengkap dibuang 0); rata-rata d·r = 1.267 poin (0.0247% Open); hit 49.3% (Wilson [42.5; 56.0]); boot-minggu 95% [-3.377; 6.118]; p-permutasi 0.5928; demean: 1.237, p=0.6099
    IS: n=124 rata2=1.346 hit=47.6% p=0.705 | OOS: n=83 rata2=1.149 hit=51.8% p=0.617
- F XNY 3h: n=206 (ambigu dibuang 2, horizon tak lengkap dibuang 1); rata-rata d·r = 0.121 poin (-0.0028% Open); hit 50.5% (Wilson [43.7; 57.2]); boot-minggu 95% [-4.443; 5.034]; p-permutasi 0.9581; demean: 0.065, p=0.9786
    IS: n=124 rata2=1.338 hit=51.6% p=0.698 | OOS: n=82 rata2=-1.718 hit=48.8% p=0.555
- F BU 2h: n=344 (ambigu dibuang 1, horizon tak lengkap dibuang 1); rata-rata d·r = 1.112 poin (-0.0078% Open); hit 49.4% (Wilson [44.2; 54.7]); boot-minggu 95% [-56.845; 57.920]; p-permutasi 0.9674; demean: 2.800, p=0.9114
    IS: n=207 rata2=-6.568 hit=45.9% p=0.868 | OOS: n=137 rata2=12.716 hit=54.7% p=0.761
- F BU 3h: n=342 (ambigu dibuang 1, horizon tak lengkap dibuang 3); rata-rata d·r = -20.161 poin (-0.0388% Open); hit 47.1% (Wilson [41.8; 52.4]); boot-minggu 95% [-82.888; 39.012]; p-permutasi 0.5112; demean: -18.672, p=0.5431
    IS: n=206 rata2=-12.158 hit=45.6% p=0.754 | OOS: n=136 rata2=-32.283 hit=49.3% p=0.534

Koreksi BH (6 uji primer: S × {XLO,XNY,BU} × {2h,3h}; q diambil 0,10):
- ('S', 'BU', '2h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)
- ('S', 'BU', '3h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)
- ('S', 'XLO', '2h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)
- ('S', 'XLO', '3h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)
- ('S', 'XNY', '2h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)
- ('S', 'XNY', '3h'): p_BH = 0.9330 -> tidak lolos (konsisten dengan kebetulan)

## B. X23 — exit waktu (2 jam / 3 jam) vs XPS dan XCL (HIPOTESIS baru; bukan exit asli Crabel)
Varian: X2/X3 = keluar di tutup bar ke-(i+h−1), tanpa stop; X2S/X3S = idem + protective stop di trigger lawan. Hanya sesi dengan horizon lengkap (set cocok); baseline dihitung ulang pada set yang SAMA. Biaya CM (CL/CH di ringkasan JSON).

### S  Open±Stretch (OR=Open; PB0 Crabel) · XLO  (sesi cocok & horizon lengkap: 225)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 225 | 42.2% | 4.041 | 0.0880% | 1.29 | 257.7 | 5.143 | 2.388 | [-1.693; 10.845] |
| XCL | 225 | 48.4% | 2.313 | 0.0449% | 1.13 | 374.7 | 2.697 | 1.737 | [-3.832; 8.890] |
| X2 | 225 | 46.7% | -1.251 | -0.0257% | 0.85 | 573.8 | -1.818 | -0.402 | [-3.726; 0.963] |
| X2S | 225 | 46.7% | -0.744 | -0.0150% | 0.91 | 422.8 | -0.851 | -0.582 | [-3.268; 1.732] |
| X3 | 225 | 47.6% | -1.786 | -0.0352% | 0.83 | 665.0 | -3.334 | 0.535 | [-4.966; 1.108] |
| X3S | 225 | 47.6% | -1.377 | -0.0282% | 0.86 | 507.7 | -2.079 | -0.323 | [-4.174; 1.491] |
  - X2 − XPS (berpasangan, poin/trade): -5.292 [boot 95% -11.868; -0.093] (CI tidak mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): -4.785 [boot 95% -10.397; 0.012] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -5.827 [boot 95% -11.825; -1.058] (CI tidak mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): -5.418 [boot 95% -10.903; -0.920] (CI tidak mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): -3.564 [boot 95% -9.700; 1.993] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): -3.056 [boot 95% -8.688; 2.217] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -4.099 [boot 95% -9.590; 0.733] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): -3.690 [boot 95% -8.850; 1.041] (CI mencakup 0)
  - transaksi per varian = 225 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### S  Open±Stretch (OR=Open; PB0 Crabel) · XNY  (sesi cocok & horizon lengkap: 205)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 205 | 42.0% | 0.135 | -0.0039% | 1.01 | 749.4 | 0.574 | -0.523 | [-4.237; 4.619] |
| XCL | 205 | 48.3% | -1.242 | -0.0384% | 0.92 | 925.0 | -0.283 | -2.679 | [-7.082; 4.820] |
| X2 | 205 | 48.3% | -0.301 | -0.0112% | 0.97 | 620.9 | -0.583 | 0.122 | [-3.870; 3.457] |
| X2S | 205 | 46.8% | 0.529 | 0.0083% | 1.05 | 511.0 | 0.490 | 0.587 | [-3.025; 4.627] |
| X3 | 205 | 51.2% | -1.275 | -0.0310% | 0.90 | 701.6 | -0.884 | -1.861 | [-5.647; 3.086] |
| X3S | 205 | 47.8% | 0.271 | 0.0035% | 1.03 | 504.2 | 0.524 | -0.110 | [-3.361; 4.015] |
  - X2 − XPS (berpasangan, poin/trade): -0.436 [boot 95% -2.919; 2.050] (CI mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): 0.394 [boot 95% -2.109; 2.947] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -1.410 [boot 95% -4.553; 1.734] (CI mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): 0.135 [boot 95% -2.052; 2.265] (CI mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): 0.940 [boot 95% -3.348; 5.352] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): 1.771 [boot 95% -3.661; 7.573] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -0.034 [boot 95% -3.424; 3.339] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): 1.512 [boot 95% -3.575; 6.661] (CI mencakup 0)
  - transaksi per varian = 205 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### S  Open±Stretch (OR=Open; PB0 Crabel) · BU  (sesi cocok & horizon lengkap: 332)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 332 | 40.4% | 6.213 | -0.0051% | 1.01 | 32945.4 | 52.860 | -65.359 | [-142.115; 160.529] |
| XCL | 332 | 52.7% | 108.143 | 0.1177% | 1.21 | 19223.9 | 173.225 | 8.285 | [-71.844; 275.457] |
| X2 | 332 | 45.2% | -12.011 | -0.0244% | 0.94 | 14075.8 | -25.346 | 8.448 | [-74.292; 48.151] |
| X2S | 332 | 45.2% | -3.587 | -0.0126% | 0.98 | 10407.1 | -10.153 | 6.488 | [-59.567; 51.510] |
| X3 | 332 | 46.4% | -26.336 | -0.0440% | 0.89 | 20311.7 | -33.645 | -15.121 | [-92.543; 37.689] |
| X3S | 332 | 46.1% | -17.937 | -0.0329% | 0.92 | 15259.8 | -14.174 | -23.710 | [-76.171; 38.511] |
  - X2 − XPS (berpasangan, poin/trade): -18.225 [boot 95% -154.954; 115.446] (CI mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): -9.800 [boot 95% -144.299; 123.086] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -32.549 [boot 95% -158.459; 93.939] (CI mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): -24.150 [boot 95% -151.209; 101.148] (CI mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): -120.155 [boot 95% -273.522; 43.505] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): -111.730 [boot 95% -264.448; 52.025] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -134.479 [boot 95% -281.745; 20.529] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): -126.080 [boot 95% -278.953; 35.288] (CI mencakup 0)
  - transaksi per varian = 332 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### A15 A.ST.O15 · XLO  (sesi cocok & horizon lengkap: 202)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 202 | 51.0% | 5.965 | 0.1337% | 1.44 | 242.5 | 8.475 | 2.366 | [0.193; 13.506] |
| XCL | 202 | 53.5% | 5.757 | 0.1270% | 1.41 | 283.6 | 8.645 | 1.616 | [-0.867; 13.625] |
| X2 | 202 | 49.5% | 2.030 | 0.0481% | 1.27 | 211.2 | 3.265 | 0.261 | [-1.252; 5.930] |
| X2S | 202 | 49.5% | 2.309 | 0.0541% | 1.32 | 148.8 | 3.805 | 0.166 | [-0.825; 6.059] |
| X3 | 202 | 48.0% | 2.273 | 0.0536% | 1.24 | 373.8 | 2.839 | 1.461 | [-1.741; 6.618] |
| X3S | 202 | 48.0% | 2.463 | 0.0592% | 1.26 | 281.2 | 3.059 | 1.608 | [-1.226; 6.798] |
  - X2 − XPS (berpasangan, poin/trade): -3.935 [boot 95% -9.443; 0.593] (CI mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): -3.656 [boot 95% -9.164; 0.779] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -3.693 [boot 95% -9.220; 0.543] (CI mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): -3.502 [boot 95% -8.866; 0.468] (CI mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): -3.726 [boot 95% -9.891; 1.567] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): -3.447 [boot 95% -9.655; 1.952] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -3.484 [boot 95% -9.327; 1.251] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): -3.294 [boot 95% -9.167; 1.728] (CI mencakup 0)
  - transaksi per varian = 202 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### A15 A.ST.O15 · XNY  (sesi cocok & horizon lengkap: 172)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 172 | 44.8% | 1.683 | 0.0299% | 1.14 | 429.4 | 3.594 | -1.170 | [-3.475; 7.658] |
| XCL | 172 | 45.3% | -0.412 | -0.0231% | 0.97 | 691.1 | 2.603 | -4.912 | [-6.397; 6.278] |
| X2 | 172 | 46.5% | -0.479 | -0.0173% | 0.95 | 544.2 | 1.417 | -3.310 | [-4.549; 4.851] |
| X2S | 172 | 45.9% | -0.113 | -0.0075% | 0.99 | 429.8 | 1.431 | -2.418 | [-4.092; 5.114] |
| X3 | 172 | 47.1% | -1.461 | -0.0413% | 0.87 | 639.3 | 0.988 | -5.116 | [-6.250; 4.469] |
| X3S | 172 | 46.5% | -0.269 | -0.0118% | 0.97 | 434.9 | 1.550 | -2.985 | [-4.707; 5.508] |
  - X2 − XPS (berpasangan, poin/trade): -2.162 [boot 95% -5.258; 1.110] (CI mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): -1.796 [boot 95% -4.872; 1.455] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -3.143 [boot 95% -6.365; 0.009] (CI mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): -1.952 [boot 95% -4.805; 0.802] (CI mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): -0.067 [boot 95% -4.011; 3.773] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): 0.299 [boot 95% -4.389; 4.528] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -1.049 [boot 95% -4.779; 2.428] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): 0.143 [boot 95% -4.308; 4.207] (CI mencakup 0)
  - transaksi per varian = 172 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### A15 A.ST.O15 · BU  (sesi cocok & horizon lengkap: 324)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XPS | 324 | 42.3% | 38.811 | 0.0735% | 1.07 | 33586.5 | 114.065 | -73.492 | [-141.382; 227.914] |
| XCL | 324 | 48.1% | 122.035 | 0.1798% | 1.24 | 28002.9 | 248.874 | -67.248 | [-93.879; 332.108] |
| X2 | 324 | 44.8% | -11.889 | -0.0152% | 0.94 | 11694.3 | -2.267 | -26.248 | [-64.180; 41.085] |
| X2S | 324 | 44.8% | -14.937 | -0.0202% | 0.92 | 12322.6 | -7.309 | -26.322 | [-67.984; 37.519] |
| X3 | 324 | 46.6% | -23.211 | -0.0253% | 0.90 | 16707.1 | -28.240 | -15.707 | [-89.094; 43.909] |
| X3S | 324 | 46.6% | -13.713 | -0.0140% | 0.94 | 13390.3 | -19.276 | -5.411 | [-78.381; 50.641] |
  - X2 − XPS (berpasangan, poin/trade): -50.700 [boot 95% -228.247; 118.177] (CI mencakup 0)
  - X2S − XPS (berpasangan, poin/trade): -53.748 [boot 95% -229.963; 114.502] (CI mencakup 0)
  - X3 − XPS (berpasangan, poin/trade): -62.022 [boot 95% -248.499; 112.911] (CI mencakup 0)
  - X3S − XPS (berpasangan, poin/trade): -52.523 [boot 95% -233.449; 119.167] (CI mencakup 0)
  - X2 − XCL (berpasangan, poin/trade): -133.924 [boot 95% -340.189; 72.676] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): -136.972 [boot 95% -345.283; 70.601] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -145.246 [boot 95% -357.619; 59.843] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): -135.748 [boot 95% -342.084; 66.818] (CI mencakup 0)
  - transaksi per varian = 324 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### F  B.FP (Open±persen) · XLO  (sesi cocok & horizon lengkap: 240)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XCL | 240 | 52.1% | 2.281 | 0.0334% | 1.13 | 667.0 | 5.745 | -2.826 | [-4.055; 9.170] |
| X2 | 240 | 41.7% | -2.072 | -0.0472% | 0.73 | 646.9 | -2.755 | -1.064 | [-3.954; -0.243] |
| X2S | 240 | 40.0% | -1.475 | -0.0344% | 0.79 | 474.6 | -1.848 | -0.925 | [-3.414; 0.735] |
| X3 | 240 | 43.8% | -1.985 | -0.0448% | 0.77 | 582.7 | -1.684 | -2.428 | [-4.232; 0.433] |
| X3S | 240 | 40.0% | -1.543 | -0.0353% | 0.80 | 469.5 | -1.698 | -1.315 | [-3.701; 0.841] |
  - X2 − XCL (berpasangan, poin/trade): -4.353 [boot 95% -10.361; 1.496] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): -3.756 [boot 95% -9.382; 1.942] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -4.266 [boot 95% -10.239; 1.568] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): -3.824 [boot 95% -9.498; 1.846] (CI mencakup 0)
  - transaksi per varian = 240 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### F  B.FP (Open±persen) · XNY  (sesi cocok & horizon lengkap: 208)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XCL | 208 | 49.0% | -0.478 | -0.0207% | 0.97 | 1103.9 | 1.536 | -3.509 | [-6.571; 6.094] |
| X2 | 208 | 49.0% | 0.140 | 0.0003% | 1.01 | 730.6 | 0.131 | 0.152 | [-4.226; 4.536] |
| X2S | 208 | 42.8% | 1.036 | 0.0207% | 1.11 | 526.4 | 0.718 | 1.515 | [-2.631; 5.128] |
| X3 | 208 | 49.5% | -1.289 | -0.0326% | 0.90 | 988.6 | -0.417 | -2.602 | [-5.433; 3.146] |
| X3S | 208 | 40.4% | 0.370 | 0.0056% | 1.04 | 622.6 | 0.594 | 0.031 | [-3.025; 4.013] |
  - X2 − XCL (berpasangan, poin/trade): 0.617 [boot 95% -3.696; 5.143] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): 1.513 [boot 95% -4.615; 8.118] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): -0.811 [boot 95% -4.552; 2.954] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): 0.847 [boot 95% -5.237; 7.188] (CI mencakup 0)
  - transaksi per varian = 208 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

### F  B.FP (Open±persen) · BU  (sesi cocok & horizon lengkap: 343)
| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |
|---|---|---|---|---|---|---|---|---|---|
| XCL | 343 | 46.4% | -59.352 | -0.1129% | 0.91 | 49985.5 | 13.662 | -169.138 | [-228.707; 109.029] |
| X2 | 343 | 46.4% | -22.452 | -0.0463% | 0.88 | 16220.3 | -22.373 | -22.571 | [-82.926; 36.360] |
| X2S | 343 | 45.8% | -5.699 | -0.0182% | 0.97 | 10516.6 | -7.885 | -2.412 | [-60.216; 47.175] |
| X3 | 343 | 45.8% | -39.994 | -0.0707% | 0.82 | 22488.0 | -27.158 | -59.295 | [-102.606; 19.447] |
| X3S | 343 | 44.0% | -32.652 | -0.0575% | 0.84 | 18986.0 | -30.886 | -35.308 | [-85.941; 18.906] |
  - X2 − XCL (berpasangan, poin/trade): 36.899 [boot 95% -106.174; 176.364] (CI mencakup 0)
  - X2S − XCL (berpasangan, poin/trade): 53.652 [boot 95% -89.755; 196.496] (CI mencakup 0)
  - X3 − XCL (berpasangan, poin/trade): 19.358 [boot 95% -117.592; 157.250] (CI mencakup 0)
  - X3S − XCL (berpasangan, poin/trade): 26.699 [boot 95% -118.334; 168.836] (CI mencakup 0)
  - transaksi per varian = 343 (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.

## C. Independensi sampel (jendela PB0/X23 menutup horizon penuh)
- S 2h: XAU total 437 → ketat {'XLO': 215, 'XNY': 188}; greedy tanpa tumpang-tindih 420 (OOS 171); BTC BU 335 (OOS 133)
- S 3h: XAU total 430 → ketat {'XLO': 197, 'XNY': 177}; greedy tanpa tumpang-tindih 402 (OOS 166); BTC BU 332 (OOS 131)
- A15 2h: XAU total 397 → ketat {'XLO': 205, 'XNY': 160}; greedy tanpa tumpang-tindih 381 (OOS 157); BTC BU 327 (OOS 132)
- A15 3h: XAU total 374 → ketat {'XLO': 179, 'XNY': 149}; greedy tanpa tumpang-tindih 351 (OOS 147); BTC BU 324 (OOS 130)
- F 2h: XAU total 446 → ketat {'XLO': 236, 'XNY': 204}; greedy tanpa tumpang-tindih 443 (OOS 180); BTC BU 344 (OOS 137)
- F 3h: XAU total 445 → ketat {'XLO': 234, 'XNY': 201}; greedy tanpa tumpang-tindih 440 (OOS 179); BTC BU 342 (OOS 136)