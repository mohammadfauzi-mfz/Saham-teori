# Tahap 1 — Event study SMC. Event dari tools/smc_events_test.dart (mesin lib/smc.dart apa adanya, snapshot kausal per candle).
import sys, warnings; warnings.filterwarnings('ignore'); sys.path.insert(0, '.')
from smc_common import *
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
RNG = np.random.default_rng(20261217)
HS = [5, 10, 20]; HP = 10; TYPES = ['SWEEP', 'BOS', 'CHOCH', 'FVG']; ALLT = TYPES + ['MSS']
meta = json.load(open('../smc_data/meta.json'))
def sess(e): h = (e // 3600) % 24; return 0 if h < 7 else (1 if h < 13 else (2 if h < 21 else 3))
def prep(inst):
    rows, bars, q, ks, O, H, L, C = load(inst); n = len(ks); A = atr14(H, L, C); idx = {int(e): i for i, e in enumerate(ks)}
    split = meta[inst]['split_epoch']; oos = ks >= split
    vol = A / C; lo, hi = np.nanpercentile(vol[~oos & ~np.isnan(vol)], [100/3, 200/3])   # batas dibekukan dari IS
    vb = np.where(vol <= lo, 0, np.where(vol <= hi, 1, 2))
    tr = np.zeros(n, int); tr[48:] = np.sign(C[48:] - C[:-48]).astype(int); tr[tr == 0] = 1
    se = np.array([sess(e) for e in ks]); wk = np.array([iso_week(e) for e in ks])
    cell = se * 6 + vb * 2 + (tr > 0).astype(int)
    R = {}; MF = {}; MA = {}
    for h in HS:
        r = np.full(n, np.nan); mf = np.full(n, np.nan); ma = np.full(n, np.nan)   # mf = naik maks (ATR), ma = turun maks (ATR)
        okc = np.zeros(n, bool); okc[:n - h] = (ks[h:] - ks[:n - h]) == h * G      # horizon kontigu (tanpa gap data)
        for i in np.where(okc)[0]:
            if np.isnan(A[i]): continue
            r[i] = (C[i + h] - C[i]) / A[i]; mf[i] = (H[i + 1:i + h + 1].max() - C[i]) / A[i]; ma[i] = (C[i] - L[i + 1:i + h + 1].min()) / A[i]
        R[h], MF[h], MA[h] = r, mf, ma
    return dict(inst=inst, ks=ks, n=n, A=A, idx=idx, oos=oos, cell=cell, wk=wk, R=R, MF=MF, MA=MA, C=C, vol=vol, vb=vb, split=split, bounds=(float(lo), float(hi)))
def events(inst, P):
    ev = []
    for l in open(f'../smc_data/ev_{inst}.jsonl'):
        r = json.loads(l); k = P['idx'].get(r['k'])
        if k is None or k < 760: continue
        ev.append((r['ty'], r['d'], k, r['late'], r['f'], r['c']))
    return ev
def boot_mean(x, wk, reps=4000):
    u, inv = np.unique(wk, return_inverse=True); s = np.bincount(inv, weights=x); c = np.bincount(inv).astype(float); m = len(u)
    out = np.empty(reps)
    for i in range(reps): j = RNG.integers(0, m, m); out[i] = s[j].sum() / c[j].sum()
    return out
def summ(x, wk):
    if len(x) < 30 or len(set(wk)) < 5: return None
    b = boot_mean(x, wk); lo, hi = np.percentile(b, [2.5, 97.5]); p = min(1.0, 2 * (min((b <= 0).sum(), (b >= 0).sum()) + 1) / (len(b) + 1))
    return dict(m=float(x.mean()), lo=float(lo), hi=float(hi), p=float(p), n=len(x), nw=len(set(wk)))
def thin(ks_idx, h):
    keep = []; last = -10**9
    for k in sorted(ks_idx):
        if k - last >= h: keep.append(k); last = k
    return keep
res = []; rep = {}
for inst in INST:
    P = prep(inst); EV = events(inst, P); rep[inst] = dict(P=P, EV=EV)
    isev = {}
    for ty in ALLT: isev[ty] = np.zeros(P['n'], bool)
    for ty, d, k, late, f, c in EV: isev[ty][k] = True
    for ty in ALLT:
        for d in (1, -1):
            sel = [(k, late, f, c) for t, dd, k, late, f, c in EV if t == ty and dd == d]
            for part in ['SEMUA', 'IS', 'OOS']:
                ks_ = [k for k, *_ in sel if part == 'SEMUA' or (part == 'OOS') == bool(P['oos'][k])]
                for h in HS:
                    ks_h = np.array([k for k in ks_ if not np.isnan(P['R'][h][k])], int)
                    if len(ks_h) < 30: continue
                    ctrl = (~isev[ty if ty != 'MSS' else 'CHOCH']) & ~np.isnan(P['R'][h])
                    if part != 'SEMUA': ctrl &= (P['oos'] == (part == 'OOS'))
                    # kontrol strata: rata-rata per sel (sesi x vol x tren-sebelum)
                    cm = {}; cmf = {}; cma = {}; cp = {}
                    for c_ in range(24):
                        m = ctrl & (P['cell'] == c_)
                        if m.sum() < 50: continue
                        r = P['R'][h][m]; cm[c_] = r.mean(); cp[c_] = (r > 0).mean() if d > 0 else (r < 0).mean()
                        cmf[c_] = (P['MF'][h][m] if d > 0 else P['MA'][h][m]).mean(); cma[c_] = (P['MA'][h][m] if d > 0 else P['MF'][h][m]).mean()
                    keep = np.array([P['cell'][k] in cm for k in ks_h]); ks_h = ks_h[keep]
                    if len(ks_h) < 30: continue
                    ev_r = d * P['R'][h][ks_h]; ev_mf = (P['MF'][h][ks_h] if d > 0 else P['MA'][h][ks_h]); ev_ma = (P['MA'][h][ks_h] if d > 0 else P['MF'][h][ks_h])
                    cr = np.array([d * cm[P['cell'][k]] for k in ks_h]); cpp = np.array([cp[P['cell'][k]] for k in ks_h])
                    cf = np.array([cmf[P['cell'][k]] for k in ks_h]); ca = np.array([cma[P['cell'][k]] for k in ks_h])
                    wk = P['wk'][ks_h]; ex = ev_r - cr
                    S = summ(ex, wk); Sp = summ((ev_r > 0).astype(float) - cpp, wk); Sf = summ(ev_mf - cf, wk); Sa = summ(ev_ma - ca, wk)
                    th = thin(ks_h.tolist(), h); thx = np.array([ev_r[list(ks_h).index(k)] - cr[list(ks_h).index(k)] for k in th]) if len(th) <= 3000 else None
                    res.append(dict(inst=inst, ty=ty, d=d, part=part, h=h, n=len(ks_h), nthin=len(th), nw=len(set(wk)), ev_mean=float(ev_r.mean()), ctrl_mean=float(cr.mean()), ex=S, pdiff=Sp, p_ev=float((ev_r > 0).mean()), p_ctrl=float(cpp.mean()),
                                    mfe=float(ev_mf.mean()), mae=float(ev_ma.mean()), cmfe=float(cf.mean()), cmae=float(ca.mean()), exf=Sf, exa=Sa, thin_ex=(float(thx.mean()) if thx is not None and len(thx) else None), sd=float(ev_r.std()),
                                    late=float(np.mean([late for k, late, *_ in sel if k in set(ks_h.tolist())] or [0])), r_all=ev_r.tolist() if (part == 'SEMUA' and h == HP) else None))
json.dump(res, open('../smc_data/event_study_results.json', 'w'), default=float)
# jumlah event mentah dan yang dikeluarkan
cnt = {}
for inst in INST:
    EV = rep[inst]['EV']; P = rep[inst]['P']
    for ty in ALLT:
        for d in (1, -1):
            s = [k for t, dd, k, *_ in EV if t == ty and dd == d]; ok = [k for k in s if not np.isnan(P['R'][HP][k])]
            cnt[(inst, ty, d)] = (len(s), len(ok), int(np.sum([P['oos'][k] for k in ok])), int(np.mean([x[3] for x in EV if x[0] == ty and x[1] == d] or [0]) * 0) )
# BH untuk 16 hipotesis primer (SEMUA, h=10, 4 tipe x 2 arah x 2 instrumen)
prim = [r for r in res if r['part'] == 'SEMUA' and r['h'] == HP and r['ty'] in TYPES and r['ex']]
ps = np.array([r['ex']['p'] for r in prim]); o = np.argsort(ps); m = len(ps); q = np.empty(m); prev = 1.0
for rank in range(m, 0, -1):
    i = o[rank - 1]; prev = min(prev, ps[i] * m / rank); q[i] = prev
for r, qq in zip(prim, q): r['pbh'] = float(qq)
json.dump(dict(res=res, cnt={f'{a}|{b}|{c}': v for (a, b, c), v in cnt.items()}), open('../smc_data/event_study_results.json', 'w'), default=float)
NM = {1: 'bull', -1: 'bear'}; TN = {'SWEEP': 'Sweep (reversal searah)', 'BOS': 'BOS', 'CHOCH': 'CHoCH', 'FVG': 'FVG', 'MSS': 'MSS (subset CHoCH)'}
def fmt(S): return f"{S['m']:+.3f} [{S['lo']:+.3f}; {S['hi']:+.3f}]" if S else 'n/a'
L = []
L.append('| Inst | Event | Arah | n event | n non-tumpang-tindih | minggu | Ret event (ATR) | Ret kontrol | Excess [CI95 blok-minggu] | p mentah | p-BH (16) | P(searah) event/kontrol |\n|---|---|---|---|---|---|---|---|---|---|---|---|')
for r in sorted([r for r in res if r['part'] == 'SEMUA' and r['h'] == HP], key=lambda r: (r['inst'], ALLT.index(r['ty']), -r['d'])):
    pb = next((x['pbh'] for x in prim if x is r), None)
    L.append(f"| {r['inst'][:3]} | {TN[r['ty']]} | {NM[r['d']]} | {r['n']} | {r['nthin']} | {r['nw']} | {r['ev_mean']:+.3f} | {r['ctrl_mean']:+.3f} | {fmt(r['ex'])} | {r['ex']['p'] if r['ex'] else float('nan'):.3f} | " + (f'{pb:.3f}' if pb is not None else '-') + f" | {100*r['p_ev']:.1f}% / {100*r['p_ctrl']:.1f}% |")
open('/tmp/es_main.md', 'w').write('\n'.join(L))
L2 = ['| Inst | Event | Arah | Periode | n | Excess (ATR) [CI95] | p mentah |\n|---|---|---|---|---|---|---|']
for r in sorted([r for r in res if r['h'] == HP and r['part'] != 'SEMUA' and r['ty'] in ALLT], key=lambda r: (r['inst'], ALLT.index(r['ty']), -r['d'], r['part'])):
    L2.append(f"| {r['inst'][:3]} | {TN[r['ty']]} | {NM[r['d']]} | {r['part']} | {r['n']} | {fmt(r['ex'])} | {r['ex']['p'] if r['ex'] else float('nan'):.3f} |")
open('/tmp/es_isoos.md', 'w').write('\n'.join(L2))
L3 = ['| Inst | Event | Arah | h=5 excess | h=10 excess | h=20 excess |\n|---|---|---|---|---|---|']
for inst in INST:
    for ty in ALLT:
        for d in (1, -1):
            c = {h: next((r for r in res if r['inst'] == inst and r['ty'] == ty and r['d'] == d and r['part'] == 'SEMUA' and r['h'] == h), None) for h in HS}
            L3.append(f"| {inst[:3]} | {TN[ty]} | {NM[d]} | " + ' | '.join((fmt(c[h]['ex']) if c[h] else 'n/a') for h in HS) + ' |')
open('/tmp/es_h.md', 'w').write('\n'.join(L3))
L4 = ['| Inst | Event | Arah | MFE event | MFE kontrol | MAE event | MAE kontrol | selisih MFE [CI] | selisih MAE [CI] |\n|---|---|---|---|---|---|---|---|---|']
for r in sorted([r for r in res if r['part'] == 'SEMUA' and r['h'] == HP], key=lambda r: (r['inst'], ALLT.index(r['ty']), -r['d'])):
    L4.append(f"| {r['inst'][:3]} | {TN[r['ty']]} | {NM[r['d']]} | {r['mfe']:.3f} | {r['cmfe']:.3f} | {r['mae']:.3f} | {r['cmae']:.3f} | {fmt(r['exf'])} | {fmt(r['exa'])} |")
open('/tmp/es_mfemae.md', 'w').write('\n'.join(L4))
print(open('/tmp/es_main.md').read()); print(); print(open('/tmp/es_isoos.md').read()[:6000])
