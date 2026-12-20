# Investigasi: XAUUSD H1/H4 menghasilkan 0 range (Accumulation, amd-p2)

Status: temuan, TANPA perubahan parameter atau logika. Skrip: `docs/amd/parity/funnel_investigasi.py` (jalankan dari akar repo).

## Penyebab (terbukti dari data beku)
Deteksi Accumulation mensyaratkan jendela range (`minBars`=20) + baseline kompresi (`baseBars`=50) + 1 candle = **71 candle berurutan tanpa celah**.
Data XAUUSD Deriv punya 262 segmen berurutan (jeda harian, akhir pekan, hari libur). Segmen terpanjang:

| TF | Segmen terpanjang | Perlu | Segmen >= 71 candle |
|---|---|---|---|
| XAU M15 | 92 candle (~23 jam) | 71 | 255 |
| XAU H1 | **23** candle | 71 | **0** |
| XAU H4 | **5** candle | 71 | **0** |
| BTC H1 (24/7) | 1.748 | 71 | 13 |
| BTC H4 (24/7) | 436 | 71 | 11 |

Corong penyaring: di XAU H1 5.760 dari 5.830 jendela gugur di syarat berurutan (`f1_gap`) dan sisanya di pemanasan (70); tidak ada jendela yang sampai ke syarat lebar/drift/kompresi. Di XAU H4: 1.220 gugur karena celah, 70 pemanasan. Pada BTC H1/H4 (tanpa jeda) syarat lebar/drift/kompresi bekerja normal (361-1.964 jendela lolos semua syarat).

## Kesimpulan
Bukan bug dan bukan soal ambang (lebar, drift, kompresi) -- XAU H1/H4 secara STRUKTURAL mustahil di bawah aturan "tanpa celah" karena jam bursa 23 jam/hari dan akhir pekan; 71 candle H1 = 71 jam, 71 candle H4 = 12+ hari tanpa jeda. Aturan celah sengaja ketat (Tahap 1: celah = sumber ketidakpastian).

## Opsi (TIDAK dikerjakan; butuh keputusan Anda)
1. Terima: XAU hanya dianalisis di M5/M15 (M15 normal: 174 range). Tidak ada perubahan.
2. Kalender-sadar: celah yang cocok dengan jeda sesi terjadwal (mis. 1 jam harian, akhir pekan) tidak dihitung sebagai celah. Perlu definisi sesi per instrumen + uji paritas ulang + versi parameter baru.
3. Kurangi baseline untuk TF tinggi (mis. `baseBars` lebih kecil di H1/H4). Mengubah parameter penelitian; hanya boleh lewat keputusan terpisah dan pra-registrasi, bukan dari hasil ini.
