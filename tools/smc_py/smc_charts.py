import json, numpy as np
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
J = json.load(open('../smc_data/event_study_results.json')); res = J['res']
TY = ['SWEEP', 'BOS', 'CHOCH', 'FVG']; IN = ['XAUUSD', 'BTCUSD']; HP = 10; col = {1: '#1f77b4', -1: '#d62728'}; O = '../smc_data/'
def get(i, t, d, part='SEMUA', h=HP): return next((r for r in res if r['inst'] == i and r['ty'] == t and r['d'] == d and r['part'] == part and r['h'] == h), None)
# 1. distribusi return
fig, ax = plt.subplots(2, 4, figsize=(15, 6), sharex=True)
for a, i in enumerate(IN):
    for b, t in enumerate(TY):
        for d in (1, -1):
            r = get(i, t, d)
            if r and r['r_all']: ax[a, b].hist(np.clip(r['r_all'], -4, 4), bins=60, alpha=.5, color=col[d], label=('bull' if d > 0 else 'bear') + f" (rata2 {r['ev_mean']:+.2f})", density=True)
        ax[a, b].axvline(0, color='k', lw=.7); ax[a, b].set_title(f'{i[:3]} {t}'); ax[a, b].legend(fontsize=7)
fig.suptitle('Return searah event setelah 10 candle M5 (satuan ATR; sumbu di-clip ±4)'); fig.tight_layout(); fig.savefig(O + 'grafik_1_distribusi_return.png', dpi=100); plt.close(fig)
# 2. searah vs berlawanan
fig, ax = plt.subplots(1, 2, figsize=(14, 4.5))
for a, i in enumerate(IN):
    lab = []; x = 0
    for t in TY:
        for d in (1, -1):
            r = get(i, t, d)
            if not r: continue
            ax[a].bar(x - .2, 100 * r['p_ev'], .4, color=col[d]); ax[a].bar(x + .2, 100 * r['p_ctrl'], .4, color='#999'); lab.append(f"{t}\n{'bull' if d > 0 else 'bear'}"); x += 1
    ax[a].axhline(50, color='k', lw=.7); ax[a].set_xticks(range(len(lab))); ax[a].set_xticklabels(lab, fontsize=7); ax[a].set_ylim(40, 60); ax[a].set_title(f'{i}: P(searah event) — warna=event, abu=kontrol'); ax[a].set_ylabel('%')
fig.tight_layout(); fig.savefig(O + 'grafik_2_searah_vs_kontrol.png', dpi=100); plt.close(fig)
# 3. MFE/MAE
fig, ax = plt.subplots(1, 2, figsize=(14, 4.5))
for a, i in enumerate(IN):
    lab = []; x = 0
    for t in TY:
        for d in (1, -1):
            r = get(i, t, d)
            if not r: continue
            for off, v, c in [(-.3, r['mfe'], '#2ca02c'), (-.1, r['cmfe'], '#a1d99b'), (.1, r['mae'], '#d62728'), (.3, r['cmae'], '#fc9272')]: ax[a].bar(x + off, v, .2, color=c)
            lab.append(f"{t}\n{'bull' if d > 0 else 'bear'}"); x += 1
    ax[a].set_xticks(range(len(lab))); ax[a].set_xticklabels(lab, fontsize=7); ax[a].set_title(f'{i}: MFE (hijau) / MAE (merah) 10 candle, ATR; pekat=event, pucat=kontrol')
fig.tight_layout(); fig.savefig(O + 'grafik_3_mfe_mae.png', dpi=100); plt.close(fig)
# 4. forest excess
fig, ax = plt.subplots(1, 2, figsize=(14, 7), sharex=True)
for a, i in enumerate(IN):
    y = 0; yl = []
    for t in TY + ['MSS']:
        for d in (1, -1):
            for k, part in enumerate(['SEMUA', 'IS', 'OOS']):
                r = get(i, t, d, part)
                if r and r['ex']:
                    ax[a].errorbar(r['ex']['m'], y - .25 + k * .25, xerr=[[r['ex']['m'] - r['ex']['lo']], [r['ex']['hi'] - r['ex']['m']]], fmt='o', ms=3, color=['k', '#3182bd', '#e6550d'][k], lw=1, label=part if y == 0 else None)
            yl.append(f"{t} {'bull' if d > 0 else 'bear'}"); y += 1
    ax[a].axvline(0, color='k', lw=.8); ax[a].set_yticks(range(len(yl))); ax[a].set_yticklabels(yl, fontsize=8); ax[a].invert_yaxis(); ax[a].set_title(f'{i}: excess return event − kontrol (ATR), CI95 blok-minggu'); ax[a].legend(fontsize=8)
fig.tight_layout(); fig.savefig(O + 'grafik_4_excess_event_vs_kontrol.png', dpi=100); plt.close(fig)
print('ok')
