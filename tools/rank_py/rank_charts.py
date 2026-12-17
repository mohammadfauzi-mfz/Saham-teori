import sys, pickle, warnings; warnings.filterwarnings('ignore'); sys.path.insert(0, '.')
from rank_core import *
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
D = pickle.load(open('/tmp/rank_res.pkl', 'rb')); RES = D['RES']; REP = pickle.load(open('/tmp/rank_rep.pkl', 'rb')); single = REP['single']; CAT = REP['CAT']; O = '../rank_data/'
meths = sorted({k[1] for k in single if not k[1].startswith('ZONA:')})
col = lambda c: '#2ca02c' if c.startswith('Kinerja') else ('#ff7f0e' if c.startswith('Menarik') else ('#d62728' if 'lebih buruk' in c else ('#9467bd' if c.startswith('Tidak stabil') else ('#cccccc' if c.startswith('Tidak dapat') else '#7f7f7f'))))
def rows(i, keyf):
    r = [(m, single[(i, m, 'OOS')]) for m in meths if (i, m, 'OOS') in single and single[(i, m, 'OOS')]['ex_wr'] is not None]; r.sort(key=lambda x: keyf(x[1])); return r
# 1 WR ranking OOS dengan CI
fig, ax = plt.subplots(1, 2, figsize=(15, 11))
for a, i in zip(ax, INST):
    r = rows(i, lambda o: o['wr']); y = np.arange(len(r))
    ci = [o['ci_wr'] for m, o in r]; wr = [100 * o['wr'] for m, o in r]
    lo = [100 * (c['m'] - c['lo']) if c else 0 for c in ci]; hi = [100 * (c['hi'] - c['m']) if c else 0 for c in ci]
    a.barh(y, wr, color=[col(CAT[(i, m)]) for m, o in r], xerr=[lo, hi], error_kw=dict(lw=.7, ecolor='k')); a.axvline(100 * r[0][1]['blwr'], color='k', ls='--', lw=.8)
    a.set_yticks(y); a.set_yticklabels([m[:34] for m, o in r], fontsize=7); a.set_xlim(35, 80); a.set_title(f'{i}: win rate OOS (TP/(TP+SL)), CI95; garis=baseline'); a.set_xlabel('%')
fig.tight_layout(); fig.savefig(O + 'g1_ranking_winrate.png', dpi=100); plt.close(fig)
# 2 expectancy
fig, ax = plt.subplots(1, 2, figsize=(15, 11))
for a, i in zip(ax, INST):
    r = rows(i, lambda o: o['expR']); y = np.arange(len(r)); ci = [o['ci_r'] for m, o in r]
    a.barh(y, [o['expR'] for m, o in r], color=[col(CAT[(i, m)]) for m, o in r], xerr=[[c['m'] - c['lo'] if c else 0 for c in ci], [c['hi'] - c['m'] if c else 0 for c in ci]], error_kw=dict(lw=.7, ecolor='k')); a.axvline(0, color='k', lw=.8)
    a.set_yticks(y); a.set_yticklabels([m[:34] for m, o in r], fontsize=7); a.set_title(f'{i}: expectancy OOS (R), CI95'); 
fig.tight_layout(); fig.savefig(O + 'g2_ranking_expectancy.png', dpi=100); plt.close(fig)
# 3 PF
fig, ax = plt.subplots(1, 2, figsize=(15, 11))
for a, i in zip(ax, INST):
    r = rows(i, lambda o: o['pf'] if np.isfinite(o['pf']) else 9); y = np.arange(len(r))
    a.barh(y, [min(o['pf'], 3) for m, o in r], color=[col(CAT[(i, m)]) for m, o in r]); a.axvline(1, color='k', lw=.8)
    a.set_yticks(y); a.set_yticklabels([m[:34] for m, o in r], fontsize=7); a.set_title(f'{i}: Profit Factor OOS (clip 3)')
fig.tight_layout(); fig.savefig(O + 'g3_ranking_pf.png', dpi=100); plt.close(fig)
# 4 IS vs OOS
fig, ax = plt.subplots(1, 2, figsize=(13, 6))
for a, i in zip(ax, INST):
    for m in meths:
        o, s = single.get((i, m, 'OOS')), single.get((i, m, 'IS'))
        if o and s and o['win'] + o['loss'] >= 30 and s['win'] + s['loss'] >= 30: a.scatter(100 * s['wr'], 100 * o['wr'], s=14 + o['n'] ** .5, color=col(CAT[(i, m)]), alpha=.7)
    a.plot([40, 62], [40, 62], 'k--', lw=.7); a.axhline(50, color='gray', lw=.5); a.axvline(50, color='gray', lw=.5); a.set_xlabel('WR IS (%)'); a.set_ylabel('WR OOS (%)'); a.set_title(f'{i}: IS vs OOS (ukuran = akar jumlah trade)'); a.set_xlim(42, 62); a.set_ylim(42, 62)
fig.tight_layout(); fig.savefig(O + 'g4_is_vs_oos.png', dpi=100); plt.close(fig)
# 5 equity metode utama: 5 teratas expectancy OOS (n>=100) per inst + VERDICT
fig, ax = plt.subplots(1, 2, figsize=(15, 6))
for a, i in zip(ax, INST):
    cand = [(m, single[(i, m, 'OOS')]['expR']) for m in meths if (i, m, 'OOS') in single and single[(i, m, 'OOS')]['n'] >= 100]; cand.sort(key=lambda x: -x[1]); pick = [m for m, _ in cand[:5]] + ['VERDICT (>=60% teori)', 'SMC BOS', 'SMC CHoCH']
    for m in dict.fromkeys(pick):
        s = RES.get((i, m, 'SEMUA'))
        if s and s['cum']: a.plot(np.array(s['times']) , s['cum'], lw=1.1, label=m[:28])
    a.axvline(D['meta'][i]['split'], color='k', ls='--'); a.set_title(f'{i}: ekuitas kumulatif (R) metode utama (garis putus = batas OOS)'); a.legend(fontsize=7); a.set_xlabel('epoch UTC')
fig.tight_layout(); fig.savefig(O + 'g5_equity.png', dpi=100); plt.close(fig)
# 6 distribusi hasil: R per trade pooled dan komposisi exit
fig, ax = plt.subplots(1, 3, figsize=(15, 4.5))
for a, i in zip(ax[:2], INST):
    allr = np.concatenate([np.array(RES[(i, m, 'SEMUA')]['rs']) for m in meths if (i, m, 'SEMUA') in RES]); a.hist(np.clip(allr, -2.5, 2.5), bins=60, color='#3182bd'); a.set_title(f'{i}: distribusi R per trade (semua metode)'); a.set_yscale('log')
tp = [sum(RES[(i, m, 'SEMUA')]['win'] for m in meths if (i, m, 'SEMUA') in RES) for i in INST]; sl = [sum(RES[(i, m, 'SEMUA')]['loss'] for m in meths if (i, m, 'SEMUA') in RES) for i in INST]; te = [sum(RES[(i, m, 'SEMUA')]['time'] for m in meths if (i, m, 'SEMUA') in RES) for i in INST]
ax[2].bar(['XAU', 'BTC'], [a / (a + b + c) * 100 for a, b, c in zip(tp, sl, te)], label='TP'); ax[2].bar(['XAU', 'BTC'], [b / (a + b + c) * 100 for a, b, c in zip(tp, sl, te)], bottom=[a / (a + b + c) * 100 for a, b, c in zip(tp, sl, te)], label='SL'); ax[2].set_title('komposisi exit (%): TP, SL, (time exit ≈ sisa)'); ax[2].legend()
fig.tight_layout(); fig.savefig(O + 'g6_distribusi.png', dpi=100); plt.close(fig)
# CSV
import csv
with open(O + 'hasil_semua_metode.csv', 'w', newline='') as f:
    w = csv.writer(f); w.writerow(['inst', 'metode', 'periode', 'sinyal_total', 'trade', 'buy', 'sell', 'menang', 'kalah', 'time_exit', 'wr_TP_per_TPSL', 'wr_all', 'baseline_wr', 'expR', 'baseline_expR', 'exp_poin', 'pf', 'avg_win_R', 'avg_loss_R', 'maxdd_R', 'hold_menit', 'excess_wr', 'ci_lo', 'ci_hi', 'p', 'p_BH', 'minggu', 'ac1', 'akurasi_h5', 'akurasi_h10', 'akurasi_h20', 'kategori'])
    for (i, m, p), s in sorted(single.items()):
        e = s['ex_wr']; w.writerow([i, m, p, s['tot'], s['n'], s['buy'], s['sell'], s['win'], s['loss'], s['time'], round(s['wr'], 4), round(s['wr_all'], 4), round(s['blwr'], 4), round(s['expR'], 4), round(s['blexpR'], 4), round(s['exp_pts'], 4), round(s['pf'], 3), s['avg_win'], s['avg_loss'], round(s['maxdd'], 2), round(s['hold'], 1), e and round(e['m'], 4), e and round(e['lo'], 4), e and round(e['hi'], 4), e and round(e['p'], 4), s.get('pbh'), s['nw'], s['ac1'], *[ (np.mean(s['accs'][h]) if s['accs'][h] else '') for h in (5, 10, 20)], CAT.get((i, m), '') if p == 'OOS' else ''])
print('ok')
