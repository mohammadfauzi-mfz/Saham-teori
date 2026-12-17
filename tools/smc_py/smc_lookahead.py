import sys, json, collections, numpy as np; sys.path.insert(0, '.')
from smc_common import *
LIM = {'SWEEP': 60, 'FVG': 400, 'BOS': 600, 'CHOCH': 600, 'MSS': 600}
MAR = {'SWEEP': 5, 'FVG': 20, 'BOS': 30, 'CHOCH': 30, 'MSS': 30}   # margin dekat batas jendela (pivot k=3, tepi jendela)
out = ['# SMC_LOOKAHEAD_AUDIT — Stabilitas fitur SMC terhadap perpanjangan data\n',
       'Metode: mesin `lib/smc.dart` (tidak diubah) dijalankan pada snapshot kausal (700 candle terakhir, stride 1). Pada titik sampel T (setiap 300 snapshot) event yang sudah dikenal di T dibandingkan dengan snapshot prefix lebih panjang (T+12 dan T+60 candle). Event dibandingkan menurut ID/kunci (tipe, arah, waktu terbentuk).\n',
       'Klasifikasi selisih: **(1) look-ahead leakage** = event di T yang memakai info setelah T (tidak dapat dideteksi langsung; indikasinya event di T yang atributnya/keberadaannya berubah tanpa sebab 2–4); **(2) rolling normalization** = ambang bergantung rata-rata/ATR jendela (FVG: kualitas/ambang; break: bodyAtr); **(3) retensi/lookback** = event hilang karena umurnya melewati batas mesin (sweep 60, FVG 400, break 600 candle); **(4) konfirmasi pivot/displacement** = event baru ≤T baru dikenali setelah candle berikut, atau status MSS berubah.\n']
meta = {}
for inst in INST:
    rows, bars, q, ks, O, H, L, C = load(inst)
    ev = [json.loads(l) for l in open(f'../smc_data/ev_{inst}.jsonl')]
    aud = [json.loads(l) for l in open(f'../smc_data/aud_{inst}.jsonl')]
    Ts = sorted({a['T'] for a in aud}); n = len(ks)
    # T audit sebenarnya: i = 698 + 300m (m>=1), i+60<n
    Tall = [int(ks[698 + 300 * m]) for m in range(1, n) if 698 + 300 * m + 60 < n]
    base = collections.Counter()
    for T in Tall:
        for e in ev:
            pass
    # hitung denominator efisien: event per tipe dengan k<=T dan f dalam batas retensi
    byty = collections.defaultdict(list)
    for e in ev: byty[e['ty']].append((e['k'], e['f'], e['c']))
    arrs = {t: (np.array([x[0] for x in v]), np.array([x[1] for x in v]), np.array([x[2] for x in v])) for t, v in byty.items()}
    for T in Tall:
        for t, (k, f, c) in arrs.items(): base[t] += int(((k <= T) & (c <= T) & (f >= T - LIM[t] * G)).sum())
    out.append(f'## {inst}\n\n- Titik audit: {len(Tall)}; perbandingan prefix +12 dan +60 candle.\n')
    out.append('| Tipe | event dikenal di T (denominator) | selisih total | hilang (retensi) | hilang (bukan retensi) | atribut berubah | baru ≤T (late discovery) | % event terdampak (di luar retensi) |\n|---|---|---|---|---|---|---|---|')
    ex = collections.defaultdict(list)
    for t in ['SWEEP', 'BOS', 'CHOCH', 'MSS', 'FVG']:
        A = [a for a in aud if a['ty'] == t]
        ids = set()
        mr = [a for a in A if a['chg'] == 'missing' and (a['ageLong'] >= LIM[t] - MAR[t] or not a['inWin'])]
        mo = [a for a in A if a['chg'] == 'missing' and not (a['ageLong'] >= LIM[t] - MAR[t] or not a['inWin'])]
        at = [a for a in A if a['chg'] == 'attr']; nw = [a for a in A if a['chg'] == 'new']
        aff = len({(a['T'], a['id']) for a in mo + at + nw})
        out.append(f"| {t} | {base[t]} | {len(A)} | {len(mr)} | {len(mo)} | {len(at)} | {len(nw)} | {100*aff/max(base[t],1):.1f}% |")
        ex[t] = (mr[:2], mo[:3], at[:3], nw[:3])
    out.append('')
    out.append('Contoh (timestamp UTC, ID event):\n')
    import datetime as dt
    D = lambda e: dt.datetime.fromtimestamp(int(e), dt.UTC).strftime('%Y-%m-%d %H:%M')
    for t, (mr, mo, at, nw) in ex.items():
        for lab, L_ in [('hilang-retensi', mr), ('hilang-lain', mo), ('atribut-berubah', at), ('baru-late', nw)]:
            for a in L_[:2]:
                extra = f" a0={a.get('a0')} → a1={a.get('a1')}" if lab == 'atribut-berubah' else (f" umur={a.get('ageLong')} candle" if 'ageLong' in a else '')
                out.append(f"- {t} {lab}: T={D(a['T'])}, +{a['dl']} candle, terbentuk {D(a['f'])}, ID `{a['id']}`{extra}")
    out.append('')
    # late discovery event study
    lt = collections.Counter(); tot = collections.Counter()
    for e in ev: tot[e['ty']] += 1; lt[e['ty']] += (e['late'] > 0)
    out.append('Event dengan **penemuan terlambat** pada ekstraksi stride-1 (waktu pertama diketahui > waktu konfirmasi mesin): ' + ', '.join(f"{t} {lt[t]}/{tot[t]} ({100*lt[t]/tot[t]:.1f}%)" for t in tot) + '. Titik awal pengukuran event study memakai waktu pertama diketahui (bukan waktu konfirmasi), sehingga keterlambatan ini tidak menimbulkan look-ahead.\n')
out.append('## Kesimpulan audit\n\n- Pengukuran event study memakai hanya snapshot kausal: tidak ada data setelah waktu event yang dimuat ke mesin. Namun, **kestabilan** fitur tidak sempurna (lihat tabel): sebagian event berubah atau hilang saat data diperpanjang. Itu adalah sifat mesin (normalisasi jendela, retensi, konfirmasi), bukan kebocoran pada pengukuran, tetapi berarti fitur yang tampak di app saat ini dapat berbeda dari yang tercatat saat itu.\n- Tidak diklaim bebas look-ahead semata karena tidak ada data masa depan yang diberikan; stabilitas diuji sebagaimana di atas. Penyebab setiap selisih diklasifikasi heuristik (tanpa ablasi), jadi pemisahan kategori 2 vs 4 bersifat indikatif.\n')
open('../smc_data/SMC_LOOKAHEAD_AUDIT.md', 'w').write('\n'.join(out)); print('\n'.join(out))
