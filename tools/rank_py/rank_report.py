import sys, pickle, warnings; warnings.filterwarnings('ignore'); sys.path.insert(0, '.')
from rank_core import *
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
D = pickle.load(open('/tmp/rank_res.pkl', 'rb')); RES, BL, MT, META = D['RES'], D['BL'], D['MT'], D['meta']
O = '../rank_data/'; IN = INST
single = {(k[0], k[1], k[2]): v for k, v in RES.items() if len(k) == 3}
mtf = {k: v for k, v in RES.items() if len(k) == 6}
meths = sorted({k[1] for k in single}); isz = lambda m: m.startswith('ZONA:')
def g(i, m, p): return single.get((i, m, p))
# ---- BH: OOS WR excess, keluarga terpisah untuk metode non-zona dan zona ----
for fam in (False, True):
    keys = [(i, m) for i in IN for m in meths if isz(m) == fam and g(i, m, 'OOS') and g(i, m, 'OOS')['ex_wr'] and g(i, m, 'OOS')['win'] + g(i, m, 'OOS')['loss'] >= 30]
    q = bh([g(i, m, 'OOS')['ex_wr']['p'] for i, m in keys]) if keys else []
    for (i, m), qq in zip(keys, q): single[(i, m, 'OOS')]['pbh'] = float(qq)
def cat(i, m):
    o = g(i, m, 'OOS'); s = g(i, m, 'IS')
    if not o or not o['ex_wr'] or o['win'] + o['loss'] < 30: return 'Tidak dapat diuji (OOS < 30 trade)'
    eo = o['ex_wr']; ei = s['ex_wr'] if s and s['ex_wr'] else None; pb = o.get('pbh', 1)
    if ei and np.sign(ei['m']) != np.sign(eo['m']) and min(ei['p'], eo['p']) < 0.10: return 'Tidak stabil antara IS dan OOS'
    if eo['m'] > 0 and ei and ei['m'] > 0 and o['n'] >= 100 and pb < 0.10 and eo['lo'] > 0: return 'Kinerja terbaik dengan bukti memadai'
    if eo['m'] > 0 and (eo['p'] < 0.05) and (not ei or ei['m'] > 0): return 'Menarik tetapi masih eksploratori'
    if eo['m'] < 0 and pb < 0.10: return 'Tidak menunjukkan keunggulan (lebih buruk dari acak, signifikan)'
    return 'Tidak menunjukkan keunggulan'
CAT = {(i, m): cat(i, m) for i in IN for m in meths}
def f3(x): return 'n/a' if x is None or (isinstance(x, float) and np.isnan(x)) else f'{x:.3f}'
def rank_table(i, key, rev=True, zone=False, top=None):
    rows = [(m, g(i, m, 'OOS'), g(i, m, 'IS')) for m in meths if isz(m) == zone and g(i, m, 'OOS')]
    rows = [r for r in rows if r[1]['win'] + r[1]['loss'] >= 1]
    rows.sort(key=lambda r: (key(r[1]) if not np.isnan(key(r[1])) else -9), reverse=rev)
    L = ['| # | Metode | Trade OOS (B/S) | WR IS | WR OOS | Baseline WR | Excess OOS [CI95 blok-minggu] | p / p-BH | Exp R OOS | PF OOS | MaxDD (R) | Time-exit | Kategori |', '|---|---|---|---|---|---|---|---|---|---|---|---|---|']
    for n_, (m, o, s) in enumerate(rows[:top], 1):
        ex = o['ex_wr']; pb = o.get('pbh')
        L.append(f"| {n_} | {m.replace('ZONA:', '')} | {o['n']} ({o['buy']}/{o['sell']}) | {100*s['wr']:.1f}% | {100*o['wr']:.1f}% | {100*o['blwr']:.1f}% | " + (f"{100*ex['m']:+.1f} pp [{100*ex['lo']:+.1f}; {100*ex['hi']:+.1f}]" if ex else 'n/a') + f" | " + (f"{ex['p']:.3f} / {pb:.3f}" if ex and pb is not None else (f"{ex['p']:.3f} / -" if ex else '-')) + f" | {o['expR']:+.3f} | {o['pf']:.2f} | {o['maxdd']:.1f} | {100*o['time']/o['n']:.0f}% | {CAT[(i, m)]} |")
    return '\n'.join(L)
TAB = {}
for i in IN:
    TAB[('wr', i)] = rank_table(i, lambda o: o['wr']); TAB[('exp', i)] = rank_table(i, lambda o: o['expR']); TAB[('pf', i)] = rank_table(i, lambda o: o['pf'] if np.isfinite(o['pf']) else 9)
    TAB[('zone', i)] = rank_table(i, lambda o: o['wr'], zone=True)
# ---- ranking gabungan ternormalisasi ----
comb = []
for m in meths:
    if isz(m): continue
    ok = [g(i, m, 'OOS') for i in IN]
    if all(o and o['ex_wr'] and o['win'] + o['loss'] >= 30 for o in ok):
        comb.append((m, np.mean([o['ex_wr']['m'] for o in ok]), np.mean([o['expR'] - o['blexpR'] for o in ok]), [o['ex_wr']['m'] for o in ok], [CAT[(i, m)] for i in IN]))
comb.sort(key=lambda r: -r[1])
CT = ['| # | Metode | Excess WR rata-rata (pp) | Excess WR XAU / BTC (pp) | Excess ExpR rata-rata | Kategori XAU / BTC |', '|---|---|---|---|---|---|'] + [f"| {n_} | {m} | {100*a:+.2f} | {100*e[0]:+.1f} / {100*e[1]:+.1f} | {b:+.3f} | {c[0]} / {c[1]} |" for n_, (m, a, b, e, c) in enumerate(comb, 1)]
# ---- konsistensi IS/OOS ----
cons = []
for i in IN:
    for m in meths:
        if isz(m): continue
        o, s = g(i, m, 'OOS'), g(i, m, 'IS')
        if o and s and o['ex_wr'] and s['ex_wr'] and o['win'] + o['loss'] >= 30 and s['win'] + s['loss'] >= 30: cons.append((i, m, s['ex_wr']['m'], o['ex_wr']['m'], abs(s['wr'] - o['wr'])))
cons.sort(key=lambda r: (np.sign(r[2]) != np.sign(r[3]), r[4]))
CC = ['| Inst | Metode | Excess WR IS (pp) | Excess WR OOS (pp) | Arah sama? | |WR IS − WR OOS| (pp) |', '|---|---|---|---|---|---|'] + [f"| {i[:3]} | {m} | {100*a:+.1f} | {100*b:+.1f} | {'ya' if np.sign(a) == np.sign(b) else 'TIDAK'} | {100*d:.1f} |" for i, m, a, b, d in cons[:30]]
# ---- akurasi arah ----
def base_acc(inst, d, h, part):
    P = load(inst); split = META[inst]['split']; a = []
    for k in range(14, P['n'] - h):
        if part != 'SEMUA' and (P['ks'][k] >= split) != (part == 'OOS'): continue
        v = acc(P, d, k, h)
        if v is not None: a.append(v)
    return float(np.mean(a))
BA = {(i, d, h, p): base_acc(i, d, h, p) for i in IN for d in (1, -1) for h in (5, 10, 20) for p in ['OOS']}
ACC = {}
for i in IN:
    rows = ['| Metode | n | Akurasi h=5 | h=10 (utama) | h=20 | Baseline h=10 (campuran arah) | Selisih h=10 |', '|---|---|---|---|---|---|---|']; out = []
    for m in meths:
        o = g(i, m, 'OOS')
        if not o or isz(m): continue
        a = {h: (np.mean(o['accs'][h]) if o['accs'][h] else np.nan, len(o['accs'][h])) for h in (5, 10, 20)}
        bw = (o['buy'] * BA[(i, 1, 10, 'OOS')] + o['sell'] * BA[(i, -1, 10, 'OOS')]) / max(o['buy'] + o['sell'], 1)
        out.append((a[10][0] - bw if not np.isnan(a[10][0]) else -9, f"| {m} | {a[10][1]} | {100*a[5][0]:.1f}% | {100*a[10][0]:.1f}% | {100*a[20][0]:.1f}% | {100*bw:.1f}% | {100*(a[10][0]-bw):+.1f} pp |"))
    out.sort(key=lambda r: -r[0]); ACC[i] = '\n'.join(rows + [r[1] for r in out])
# ---- MTF pooled ----
MTL = ['| Inst | TF | Periode | Selaras: n / excess WR [CI] | Konflik: n / excess WR [CI] | Selaras − Konflik (pp) [CI95] | p |', '|---|---|---|---|---|---|---|']
mt_rows = {}
for i in IN:
    for tf in (15, 60, 240):
        for part in ['SEMUA', 'OOS']:
            pool = MT[i]['pool']; A_ = [x for x in pool.get((tf, 'selaras', part), []) if x[0] is not None]; K_ = [x for x in pool.get((tf, 'konflik', part), []) if x[0] is not None]
            if len(A_) < 30 or len(K_) < 30: continue
            ea = ci_p([x[0] for x in A_], [x[2] for x in A_]); ek = ci_p([x[0] for x in K_], [x[2] for x in K_])
            # selisih: bootstrap blok-minggu atas dua kelompok
            wks = np.array(sorted({x[2] for x in A_} | {x[2] for x in K_})); rng = np.random.default_rng(7); sa = {w: [0, 0] for w in wks}; sk = {w: [0, 0] for w in wks}
            for x in A_: sa[x[2]][0] += x[0]; sa[x[2]][1] += 1
            for x in K_: sk[x[2]][0] += x[0]; sk[x[2]][1] += 1
            def stat(ws): 
                a = sum(sa[w][0] for w in ws) / max(sum(sa[w][1] for w in ws), 1); k = sum(sk[w][0] for w in ws) / max(sum(sk[w][1] for w in ws), 1); return a - k
            bs = np.array([stat(rng.choice(wks, len(wks))) for _ in range(2000)]); d0 = stat(wks); p = min(1.0, 2 * (min((bs <= 0).sum(), (bs >= 0).sum()) + 1) / 2001)
            mt_rows[(i, tf, part)] = (len(A_), ea, len(K_), ek, d0, np.percentile(bs, [2.5, 97.5]), p)
            MTL.append(f"| {i[:3]} | {'M15' if tf == 15 else ('H1' if tf == 60 else 'H4')} | {part} | {len(A_)} / {100*ea['m']:+.2f} pp [{100*ea['lo']:+.1f}; {100*ea['hi']:+.1f}] | {len(K_)} / {100*ek['m']:+.2f} pp [{100*ek['lo']:+.1f}; {100*ek['hi']:+.1f}] | {100*d0:+.2f} [{100*np.percentile(bs,2.5):+.1f}; {100*np.percentile(bs,97.5):+.1f}] | {p:.3f} |")
# MTF per metode (OOS) — ringkas untuk metode kategori 1/2 atau n besar
MTM = ['| Inst | Metode | TF | WR semua (OOS) | WR selaras (n) | WR konflik (n) | Baseline selaras/konflik |', '|---|---|---|---|---|---|---|']
for i in IN:
    for m in meths:
        if isz(m): continue
        o = g(i, m, 'OOS')
        if not o or CAT[(i, m)].startswith('Tidak dapat'): continue
        if not (CAT[(i, m)].startswith('Menarik') or CAT[(i, m)].startswith('Kinerja') or m in ('VERDICT (>=60% teori)', 'SMC CHoCH', 'SMC BOS')): continue
        for tf in (15, 60, 240):
            a = mtf.get((i, m, 'OOS', 'MTF', tf, 'selaras')); k = mtf.get((i, m, 'OOS', 'MTF', tf, 'konflik'))
            if a and k: MTM.append(f"| {i[:3]} | {m} | {'M15' if tf == 15 else ('H1' if tf == 60 else 'H4')} | {100*o['wr']:.1f}% | {100*a['wr']:.1f}% ({a['n']}) | {100*k['wr']:.1f}% ({k['n']}) | {100*a['blwr']:.1f}% / {100*k['blwr']:.1f}% |")
# ---- regime pooled ----
RGL = ['| Inst | Rezim volatilitas | Periode | n trade (semua metode, pooled) | Excess WR [CI95] | Excess ExpR [CI95] |', '|---|---|---|---|---|---|']
for i in IN:
    for v, nm in ((0, 'Rendah'), (1, 'Normal'), (2, 'Tinggi')):
        for part in ['SEMUA', 'OOS']:
            L_ = MT[i]['regime'].get((v, part), [])
            a = [x for x in L_ if x[0] is not None]
            if len(a) < 50: continue
            e1 = ci_p([x[0] for x in a], [x[2] for x in a]); e2 = ci_p([x[1] for x in L_], [x[2] for x in L_])
            RGL.append(f"| {i[:3]} | {nm} | {part} | {len(L_)} | {100*e1['m']:+.2f} pp [{100*e1['lo']:+.1f}; {100*e1['hi']:+.1f}] | {e2['m']:+.3f} [{e2['lo']:+.3f}; {e2['hi']:+.3f}] |")
pickle.dump(dict(TAB=TAB, CT=CT, CC=CC, ACC=ACC, MTL=MTL, MTM=MTM, RGL=RGL, CAT=CAT, single=single), open('/tmp/rank_rep.pkl', 'wb'))
cnt = collections.Counter(CAT.values()); print(cnt)
for (i, m), c in CAT.items():
    if c.startswith(('Kinerja', 'Menarik', 'Tidak stabil')) : print(i[:3], m, '|', c)
print('\n'.join(CT[:12])); print('\n'.join(MTL)); print('\n'.join(RGL))
