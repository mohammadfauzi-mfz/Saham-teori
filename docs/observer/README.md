# SMC Context Observer

Modul observasi independen (tab "Observer", tepat di kanan "Analisis"). Hanya membaca; tidak memberi sinyal BUY/SELL dan tidak mengirim order.

## Sumber data (read-only adapter, `lib/observer/obs_calc.dart`)
- `analyzeSmc` + `Indicators` dipanggil sebagai fungsi murni pada candle TERTUTUP H1, M15, M5 (M1 opsional). Hasil dibaca: tren, break (BOS/MSS/CHoCH + displacement), OB/FVG/IFVG, EQH/EQL, kejadian sweep, level likuiditas, ATR.
- Dihitung di dalam Observer saja: label HH/HL/LH/LL (fraktal k=3), kualitas OB point-in-time (umur, mitigation, penetrasi, status), hubungan OB-POI M15, klasifikasi, simulasi, statistik.

## Definisi setup (M5)
- OB berasal dari break yang `displacement == true` menurut engine.
- REVERSAL: CHoCH/MSS berdisplacement + sweep searah reversal dalam 20 candle sebelum break.
- CONTINUATION: BOS berdisplacement searah tren H1 dan M15 pada waktu itu (sweep tidak wajib; bila ada, ditandai "dengan sweep").
- Setup SIAP pada candle terakhir yang dibutuhkan (break/displacement/sweep/OB). Simulasi mulai dari candle sesudahnya.

## Tanpa look-ahead
Kualitas OB dihitung hanya dari candle sampai saat siap; tren H1/M15 hanya dari break yang candle penembusnya sudah tertutup; POI M15 hanya yang sudah ada pada saat itu; hasil simulasi hanya dari candle sesudah siap.

## Simulasi (riset)
Model A = limit di proximal; B = di 50% OB; C = proximal, wajib ada sweep, retest dalam 24 candle, SL di luar ekstrem sweep. SL = distal + (buffer M5 × ATR M5 + buffer M15 × ATR M15); TP = entry ± RR × jarak SL. Tanpa spread/slippage; SL dan TP di candle yang sama dihitung SL (kecuali M1 menunjukkan urutan). Risiko USD = jarak SL × unit kontrak × lot (XAUUSD 100/lot, BTCUSD 1/lot).

## Log dan statistik
Satu berkas JSON per instrumen; identitas = waktu OB + arah + jenis + tanda tangan parameter (tanpa duplikat). Statistik hanya dari trade yang selesai; in-sample = 70% pertama (kronologis), out-of-sample = 30% terakhir. Statistik bukan bukti keunggulan strategi.
