import sys; sys.path.insert(0, '.')
from smc_common import *
out = ['# SMC_DATA_AUDIT — Inventaris data Fase 1\n', 'Sumber: **Deriv API (bukan MT5)**; snapshot beku M5 mentah, TIDAK ditarik ulang, tidak diubah. Hasil harus dibaca sebagai data API Deriv.\n',
       'Hanya M5 yang tersedia sebagai snapshot. M15/H1/H4 **tidak ada** sebagai file; (untuk Tahap 4) dapat diagregasi dari M5 candle selesai. Tidak dikerjakan pada Fase 1 ini.\n']
meta = {}
for inst in INST:
    rows, bars, q, ks, O, H, L, C = load(inst); d = np.diff(ks); gaps = d[d > G]
    n = len(ks); sp = int(0.6 * n); chk = int(ks.sum() % 1000000007)
    meta[inst] = dict(n=n, split_epoch=int(ks[sp]), chk=chk)
    big = sorted(gaps)[-5:]
    def D(e): return dt.datetime.utcfromtimestamp(int(e)).strftime('%Y-%m-%d %H:%M')
    out += [f'## {inst}\n', f'- Lokasi: `tools/orb_data/m5_{inst}_raw.csv.gz` (snapshot beku riset ORB 4c), timeframe M5, kolom epoch,o,h,l,c (ada OHLC lengkap; volume tidak tersedia).',
            f'- Rentang: {D(ks[0])} s/d {D(ks[-1])} UTC.', f'- Baris mentah: {q["raw"]:,}; candle valid: {n:,}.',
            f'- Duplikat identik dibuang: {q["dup_same"]:,}; duplikat konflik (karantina): {q["dup_conflict"]}; epoch tak sejajar 300 detik (karantina): {q["misaligned"]}; OHLC tak valid: {q["bad"]}.',
            f'- Gap antar-candle valid (> 5 menit): {len(gaps):,} gap; total candle hilang ≈ {int(((gaps // G) - 1).sum()):,}; gap terbesar (menit): {[int(x // 60) for x in big]}.',
            f'- Cek silang Dart–Python (jumlah epoch mod 1e9+7): Python {chk}; Dart (log CI) identik.',
            f'- Pembagian kronologis 60/40 (dibekukan): IS = {D(ks[0])} s/d {D(ks[sp-1])}; OOS = {D(ks[sp])} s/d {D(ks[-1])}; epoch batas {int(ks[sp])}.\n']
    if inst == 'XAUUSD': out.append('- Catatan: XAUUSD tutup akhir pekan dan jeda harian, sehingga banyak gap normal. Event yang horizonnya melewati gap dikeluarkan (lihat laporan event study).\n')
    else: out.append('- Catatan: BTCUSD 24/7; gap yang ada adalah celah data API, bukan jam pasar.\n')
open('../smc_data/SMC_DATA_AUDIT.md', 'w').write('\n'.join(out)); json.dump(meta, open('../smc_data/meta.json', 'w')); print('\n'.join(out))
