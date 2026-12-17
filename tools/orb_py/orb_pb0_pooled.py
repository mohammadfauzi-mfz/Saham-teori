import numpy as np, math
from orb_pb0 import predictive, perm_p, S, H, boot_ci, wilson
import orb_pb0
out = []
def P(s): out.append(s); print(s)
P('\n## D. PB0 pada sampel independen gabungan (XAU: XLO+XNY tanpa tumpang-tindih waktu, greedy kronologis) dan daya uji')
for fk in ('S', 'A15', 'F'):
    for hn, hb in H.items():
        rows = []
        for ds in ('XLO', 'XNY'):
            r, _, _ = predictive(fk, ds, hb); rows += [x + (ds,) for x in r]
        rows.sort(key=lambda x: x[3]); keep = []; last = -1
        for x in rows:
            if x[3] >= last: keep.append(x); last = x[5]
        for lab, sel in (('semua', keep), ('OOS', [x for x in keep if x[4]])):
            d = np.array([x[0] for x in sel]); r = np.array([x[1] for x in sel]); rp = np.array([x[2] for x in sel])
            n = len(d); x = d * r
            se = x.std(ddof=1) / math.sqrt(n); mde = 2.8 * se / np.mean([abs(v) for v in r]) if False else 2.8 * se
            pv = perm_p(d, r, 20000); w = wilson(int((x > 0).sum()), n)
            P(f'- XAU {fk} {hn} {lab}: n_independen={n}; rata-rata d·r={x.mean():.3f} poin ({(d*rp).mean():.4f}% Open); hit {100*(x>0).mean():.1f}% (Wilson [{100*w[0]:.1f}; {100*w[1]:.1f}]); p-permutasi={pv:.4f}; efek minimum terdeteksi (daya 80%, α=0,05) ≈ {mde:.2f} poin')
        # BTC
    for hn, hb in H.items():
        r, _, _ = predictive(fk, 'BU', hb)
        for lab, sel in (('semua', r), ('OOS', [x for x in r if x[4]])):
            d = np.array([x[0] for x in sel]); rr = np.array([x[1] for x in sel]); rp = np.array([x[2] for x in sel]); x = d * rr; n = len(d)
            se = x.std(ddof=1) / math.sqrt(n)
            P(f'- BTC {fk} {hn} {lab}: n={n}; rata-rata d·r={x.mean():.2f} poin ({(d*rp).mean():.4f}% Open); hit {100*(x>0).mean():.1f}%; p-permutasi={perm_p(d, rr, 20000):.4f}; efek minimum terdeteksi ≈ {2.8*se:.0f} poin ({2.8*(d*rp).std(ddof=1)/math.sqrt(n):.3f}% Open)')
open('/tmp/orb_pb0_pooled.md', 'w').write('\n'.join(out))
