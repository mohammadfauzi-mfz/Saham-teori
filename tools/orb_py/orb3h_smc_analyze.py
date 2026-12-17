# Analisis ORB 3h + fitur SMC pre-entry (fitur dari tools/orb_smc_features_test.dart via CI; log di argv[1])
import sys, json, datetime as dt, numpy as np
sys.path.insert(0, '.')
from orb3h_lib import *
from orb_core import boot_ci
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
RNG = np.random.default_rng(20261217)
ss, v, trs, infos = run(36, 16)
feats = {}
for l in open(sys.argv[1]):
    i = l.find('FEAT|')
    if i >= 0:
        r = json.loads(l[i+5:]); feats[r['date']] = r
def wk(d): y, w, _ = dt.date.fromisoformat(str(d)).isocalendar(); return y*100+w
for t in trs: t['wk'] = wk(t['date'])
trs = sorted(trs, key=lambda t: t['t_in'])
assert all(str(t['date']) in feats for t in trs), 'fitur hilang'
# ---- definisi fitur (pre-entry; semua ditandai terbentuk <= candle tertutup terakhir sebelum trigger) ----
def F(t):
    r = feats[str(t['date'])]; f = r['f']; bull = t['dir'] > 0; last = r['last']; T = r['trig']
    br = f['breaks']; fv = f['fvgs']; sw = f['sweeps']
    disp = [b for b in br if b['disp'] and b['bull'] == bull]
    choch = [b for b in br if b['kind'] == 'choch' and b['bull'] == bull]
    mss = [b for b in br if b['mss'] and b['bull'] == bull]
    swa = [s for s in sw if s['revBull'] == bull]       # sweep sisi berlawanan arah breakout lalu reversal searah breakout
    swo = [s for s in sw if s['revBull'] != bull]       # sweep searah (descriptive)
    fva = [x for x in fv if x['bull'] == bull]
    lastbar = lambda L, key='t': (T - max(x[key] for x in L)) // 300 if L else None
    return dict(B=bool(disp), C=bool(choch), M=bool(mss), D=bool(swa), Do=bool(swo), E=bool(fva),
                nB=len(disp), nC=len(choch), nD=len(swa), nE=len(fva), aB=lastbar(disp), aC=lastbar(choch), aD=lastbar(swa), aE=lastbar(fva))
for t in trs:
    t['F'] = F(t)
    for k, a in [('B', 'aB'), ('C', 'aC'), ('D', 'aD'), ('E', 'aE')]: t['F'][k + '6'] = t['F'][a] is not None and t['F'][a] <= 6
CM = 0.50
def net(ts, c=CM): return np.array([t['gross'] - c for t in ts])
def S(ts, c=CM):
    s = stat(ts, c)
    if not s: return None
    w = np.array([t['wk'] for t in sorted(ts, key=lambda t: t['t_in'])]); lo, hi = boot_ci(s['p'], w)
    s['ci'] = (lo, hi); s['nw'] = len(set(w)); s['buy'] = sum(1 for t in ts if t['dir'] > 0); s['sell'] = len(ts) - s['buy']
    s['stop'] = float(np.mean([bool(t['stopped']) for t in ts])); s['back'] = float(np.mean([bool(t['back_in']) for t in ts]))
    p = s['p']; s['ac1'] = float(np.corrcoef(p[:-1], p[1:])[0, 1]) if len(p) > 3 else float('nan')
    return s
grp = {'A': lambda t: True, 'B': lambda t: t['F']['B'], 'C': lambda t: t['F']['C'], 'D': lambda t: t['F']['D'], 'E': lambda t: t['F']['E']}
names = {'A': 'A baseline ORB 3h', 'B': 'B +Displacement', 'C': 'C +CHoCH', 'D': 'D +Sweep', 'E': 'E +FVG'}
# kontras fitur vs tanpa fitur (dalam trade baseline yang sama)
def contrast(key, sub, reps=20000):
    x = np.array([t['gross'] - CM for t in sub]); f = np.array([t['F'][key] for t in sub]); w = np.array([t['wk'] for t in sub])
    if f.sum() < 5 or (~f).sum() < 5: return None
    d0 = x[f].mean() - x[~f].mean()
    perm = np.empty(reps)
    for i in range(reps):
        g = RNG.permutation(f); perm[i] = x[g].mean() - x[~g].mean()
    p = (np.sum(np.abs(perm) >= abs(d0)) + 1) / (reps + 1)
    u = np.unique(w); idx = [np.where(w == a)[0] for a in u]; bs = []
    for _ in range(4000):
        k = RNG.integers(0, len(u), len(u)); ii = np.concatenate([idx[j] for j in k]); ff = f[ii]; xx = x[ii]
        if ff.sum() and (~ff).sum(): bs.append(xx[ff].mean() - xx[~ff].mean())
    return dict(d=d0, p=p, ci=(np.percentile(bs, 2.5), np.percentile(bs, 97.5)), nf=int(f.sum()), nn=int((~f).sum()), mf=x[f].mean(), mn=x[~f].mean())
def bh(ps):
    m = len(ps); o = np.argsort(ps); q = np.empty(m); prev = 1
    for r, i in enumerate(o[::-1]):
        rank = m - r; prev = min(prev, ps[i] * m / rank); q[i] = prev
    return q
IS = [t for t in trs if not t['oos']]; OS = [t for t in trs if t['oos']]
out = []; P = out.append
res = {}
for part, ts in [('SEMUA', trs), ('IS', IS), ('OOS', OS)]:
    for g, fn in grp.items(): res[(part, g)] = S([t for t in ts if fn(t)])
# prevalensi dan waktu
P('## Prevalensi fitur pre-entry (dalam 255 trade baseline)\n')
P('| Fitur | n trade dgn fitur | % | median jarak ke trigger (bar M5) |\n|---|---|---|---|')
for g, k, a in [('B', 'B', 'aB'), ('C', 'C', 'aC'), ('D', 'D', 'aD'), ('E', 'E', 'aE')]:
    n = sum(t['F'][k] for t in trs); med = np.median([t['F'][a] for t in trs if t['F'][k]]) if n else float('nan')
    P(f'| {names[g]} | {n} | {100*n/len(trs):.1f}% | {med:.0f} |')
n = sum(t['F']['M'] for t in trs); P(f'| (deskriptif) MSS searah | {n} | {100*n/len(trs):.1f}% | - |')
n = sum(t['F']['Do'] for t in trs); P(f'| (deskriptif) Sweep dengan reversal berlawanan arah breakout | {n} | {100*n/len(trs):.1f}% | - |')
# tabel utama
def row(g, s):
    if not s: return f'| {g} | 0 |'
    return f"| {g} | {s['n']} | {s['buy']}/{s['sell']} | {100*s['wr']:.1f}% | {s['exp']:+.2f} | {s['exp_pct']:+.3f}% | {s['expR']:+.3f} | {s['pf']:.2f} | {s['mdd']:.1f} | {s['aw']:.1f} / {s['al']:.1f} | {100*s['stop']:.0f}% | {100*s['back']:.0f}% | [{s['ci'][0]:+.1f}; {s['ci'][1]:+.1f}] | {s['nw']} |"
H = '| Grup | Trade | BUY/SELL | WR | Exp (pts) | Exp (%Open) | Exp (R) | PF | MaxDD | Rata2 menang / kalah | SL | Kembali ke range | CI95 blok-minggu (pts) | Minggu |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|---|'
for part in ['SEMUA', 'IS', 'OOS']:
    P(f'\n## Hasil per grup — {part} (biaya CM, {len(trs) if part=="SEMUA" else (len(IS) if part=="IS" else len(OS))} trade baseline)\n'); P(H)
    for g in grp: P(row(names[g] + f" (disaring {len(trs if part=='SEMUA' else (IS if part=='IS' else OS))-(res[(part,g)]['n'] if res[(part,g)] else 0)})", res[(part, g)]))
# kontrol ORB 15 menit
ss15, v15, trs15, _ = run(3, 16)
s15 = stat(trs15, CM); P(f"\nReferensi ORB 15 menit (aturan sama, tak diubah): n={s15['n']}, exp={s15['exp']:+.2f} pts, expR={s15['expR']:+.3f}, PF={s15['pf']:.2f}, MaxDD={s15['mdd']:.1f}")
# sensitivitas biaya
P('\n## Sensitivitas biaya (Exp pts / PF), semua periode\n\n| Grup | CL | CM | CH |\n|---|---|---|---|')
for g, fn in grp.items():
    sub = [t for t in trs if fn(t)]; c = [stat(sub, cc) for cc in COST]; P(f'| {names[g]} | ' + ' | '.join(f"{x['exp']:+.2f} / {x['pf']:.2f}" for x in c) + ' |')
# kontras
P('\n## Kontras fitur vs tanpa-fitur (di dalam trade baseline yang sama; Exp pts CM)\n')
P('| Fitur | Periode | n ada | n tidak | Exp ada | Exp tidak | Selisih | CI95 blok-minggu selisih | p permutasi | p-BH (4 hipotesis, SEMUA) |\n|---|---|---|---|---|---|---|---|---|---|')
C = {}
for part, ts in [('SEMUA', trs), ('IS', IS), ('OOS', OS)]:
    for k in 'BCDE': C[(part, k)] = contrast(k, ts)
print({k:(sum(t['F'][k] for t in trs)) for k in ['B','C','M','D','Do','E']}, len(trs))
q = bh(np.array([C[('SEMUA', k)]['p'] if C[('SEMUA', k)] else 1.0 for k in 'BCDE']))
for part in ['SEMUA', 'IS', 'OOS']:
    for j, k in enumerate('BCDE'):
        c = C[(part, k)]
        if not c: P(f'| {names[k]} | {part} | sampel terlalu kecil |'); continue
        P(f"| {names[k]} | {part} | {c['nf']} | {c['nn']} | {c['mf']:+.2f} | {c['mn']:+.2f} | {c['d']:+.2f} | [{c['ci'][0]:+.1f}; {c['ci'][1]:+.1f}] | {c['p']:.3f} | " + (f'{q[j]:.3f}' if part == 'SEMUA' else '-') + ' |')
# sensitivitas eksploratori: fitur terbentuk <=6 bar M5 sebelum trigger (BUKAN hipotesis primer; tidak dipakai memilih parameter)
P('\n### Sensitivitas eksploratori: fitur terbentuk ≤6 bar M5 (30 menit) sebelum trigger — SEMUA / OOS (p mentah, tanpa koreksi)\n')
P('| Fitur | n ada | % | Exp ada | Exp tidak | Selisih | CI95 | p (SEMUA) | selisih OOS (n ada OOS) |\n|---|---|---|---|---|---|---|---|---|')
for k in ['B6', 'C6', 'D6', 'E6']:
    c = contrast(k, trs); co = contrast(k, OS)
    if c: P(f"| {names[k[0]]} ≤6 bar | {c['nf']} | {100*c['nf']/len(trs):.0f}% | {c['mf']:+.2f} | {c['mn']:+.2f} | {c['d']:+.2f} | [{c['ci'][0]:+.1f}; {c['ci'][1]:+.1f}] | {c['p']:.3f} | " + (f"{co['d']:+.2f} ({co['nf']})" if co else '-') + ' |')
# deskriptif tambahan: MSS searah dan sweep searah
P('\n### Deskriptif (bukan hipotesis primer, tanpa koreksi): MSS searah; sweep berlawanan arah\n')
for k, nm in [('M', 'MSS searah'), ('Do', 'Sweep dengan reversal berlawanan arah breakout')]:
    c = contrast(k, trs)
    if c: P(f"- {nm}: n ada {c['nf']}, tidak {c['nn']}, Exp {c['mf']:+.2f} vs {c['mn']:+.2f}, selisih {c['d']:+.2f} (CI [{c['ci'][0]:+.1f}; {c['ci'][1]:+.1f}], p={c['p']:.3f})")
# independensi
P('\n## Independensi\n')
a = res[('SEMUA', 'A')]; o = res[('OOS', 'A')]
P(f"- Trade maksimal 1 per hari; minggu berbeda pada baseline: {a['nw']} (SEMUA), {o['nw']} (OOS). Autokorelasi lag-1 P&L harian baseline: {a['ac1']:+.3f}. Sampel independen efektif ≈ jumlah minggu (blok bootstrap), jauh < 100 pada OOS → semua hasil OOS **eksploratori**.")
# ekuitas
fig, ax = plt.subplots(figsize=(10, 5)); col = {'A': 'black', 'B': '#1f77b4', 'C': '#d62728', 'D': '#2ca02c', 'E': '#ff7f0e'}
sp = sorted(trs, key=lambda t: t['t_in'])
xs = {t['date']: i for i, t in enumerate(sp)}
for g, fn in grp.items():
    sub = [t for t in sp if fn(t)]; ax.step([xs[t['date']] for t in sub], np.cumsum(net(sub)), where='post', color=col[g], label=f"{names[g]} (n={len(sub)})", lw=2 if g == 'A' else 1.3)
ib = len([t for t in sp if not t['oos']]); ax.axvline(ib, color='gray', ls='--'); ax.text(ib + 1, ax.get_ylim()[0], 'OOS →', color='gray')
ax.set_title('Ekuitas kumulatif (pts, biaya CM) — semua grup, urut waktu trade baseline'); ax.set_xlabel('indeks trade baseline'); ax.set_ylabel('poin'); ax.legend(); ax.grid(alpha=.3)
fig.tight_layout(); fig.savefig('/tmp/orb3h_smc_equity.png', dpi=110); plt.close(fig)
fig, axs = plt.subplots(1, 4, figsize=(15, 3.8)); gl = list(grp)
for ax, (ttl, fn_) in zip(axs, [('Expectancy (pts)', lambda s: s['exp']), ('PF', lambda s: s['pf']), ('MaxDD (pts)', lambda s: s['mdd']), ('Trade tersisa', lambda s: s['n'])]):
    wd = .27
    for j, part in enumerate(['SEMUA', 'IS', 'OOS']):
        ax.bar(np.arange(5) + (j - 1) * wd, [fn_(res[(part, g)]) if res[(part, g)] else 0 for g in gl], wd, label=part, color=['#555', '#9ecae1', '#3182bd'][j])
    ax.set_xticks(range(5)); ax.set_xticklabels(gl); ax.set_title(ttl); ax.grid(axis='y', alpha=.3)
    if ttl == 'PF': ax.axhline(1, color='r', lw=.8)
axs[0].legend(); fig.tight_layout(); fig.savefig('/tmp/orb3h_smc_bars.png', dpi=110); plt.close(fig)
# robustness hanya jika menarik
inter = [k for j, k in enumerate('BCDE') if q[j] < 0.10 and C[('OOS', k)] and C[('OOS', k)]['d'] > 0 and res[('OOS', k)]['exp'] > res[('OOS', 'A')]['exp']]
P(f'\n## Keputusan lanjutan\n\nFitur "menarik" (p-BH<0.10, selisih OOS>0, Exp OOS subset > baseline): {inter if inter else "TIDAK ADA"} → ' + ('uji robustness & grup F dijalankan.' if inter else 'robustness bulan/BUY-SELL dan grup F tidak dijalankan (sesuai instruksi: hanya bila menarik).'))
if inter:
    P('\n### Robustness (BUY/SELL dan bulan)\n')
    for k in inter:
        sub = [t for t in trs if t['F'][k]]
        for d_, nm in [(1, 'BUY'), (-1, 'SELL')]:
            ssub = [t for t in sub if t['dir'] == d_]; bsub = [t for t in trs if t['dir'] == d_]
            if ssub: P(f"- {names[k]} {nm}: n={len(ssub)}, exp={np.mean(net(ssub)):+.2f} vs baseline {nm} {np.mean(net(bsub)):+.2f}")
        mo = {}
        for t in sub: mo.setdefault(str(t['date'])[:7], []).append(t['gross'] - CM)
        P(f"- {names[k]} bulan positif: {sum(np.mean(x) > 0 for x in mo.values())}/{len(mo)}")
# look-ahead
P('\n## Cek look-ahead (sampel 85 trade)\n')
chk = [feats[d]['chk'] for d in feats if feats[d]['chk']]; P(f'- Prefix diperpanjang +36 candle: breaks (displacement/CHoCH/MSS) identik pada {sum(1 for c in chk if "breaks" not in c["dif"])}/{len(chk)}; selisih terdapat pada fvgs/sweeps (kedua arah).')
json.dump({f'{p}|{g}': {k: (v_ if not isinstance(v_, np.ndarray) else None) for k, v_ in s.items() if k not in ('cum', 'p')} for (p, g), s in res.items() if s}, open('/tmp/orb3h_smc_res.json', 'w'), default=float)
open('/tmp/orb3h_smc_body.md', 'w').write('\n'.join(out)); print('\n'.join(out))
