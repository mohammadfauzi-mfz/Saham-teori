import sys, pickle, warnings; warnings.filterwarnings('ignore'); sys.path.insert(0, '.')
from rank_core import *
from rank_signals import *
meta = json.load(open('../smc_data/meta.json'))
ZONE = {'FVG', 'OB', 'IFVG'}   # zona: dilaporkan terpisah (event/reaksi), tidak masuk ranking
LBL = {'SWEEP': 'SMC Liquidity Sweep (arah reversal)', 'BOS': 'SMC BOS', 'CHOCH': 'SMC CHoCH', 'MSS': 'SMC MSS', 'SETUP': 'SMC Setup OB/FVG (muncul)', 'SETUPZ': 'SMC Setup OB/FVG (harga di zona)', 'OBCONF': 'OB Entry Confirmed',
       'BB1': 'BB S1 pantulan sideways', 'BB2': 'BB S2 breakout', 'BB3': 'BB S3 pullback mid', 'BB4': 'BB S4 div AO3+mid', 'BB5': 'BB S5 div AO2+breakout', 'BB6': 'BB S6 breakout Asia', 'BB7': 'BB S7 sweep Asia',
       'BFLY': 'Harmonic Butterfly (terkonfirmasi)', 'AODIV2': 'Divergence AO 2 titik', 'AODIV3': 'Divergence AO 3 titik', 'RSIDIV_REG': 'Divergence RSI regular', 'RSIDIV_HID': 'Divergence RSI hidden'}
R = {}
for inst in INST:
    P = load(inst); P['sim'] = simall(P); split = meta[inst]['split_epoch']; P['oos'] = P['ks'] >= split
    vol = P['ATR'] / P['C']; lo, hi = np.nanpercentile(vol[~P['oos'] & ~np.isnan(vol)], [100 / 3, 200 / 3]); P['vb'] = np.where(vol <= lo, 0, np.where(vol <= hi, 1, 2)); P['volb'] = (float(lo), float(hi))
    P['wk'] = np.array([week(e) for e in P['ks']]); P['H'] = htf_state(P)
    sig = {}
    for m, s in theory_signals(P).items(): sig[m] = s
    for m, s in event_signals(P).items(): sig[LBL.get(m, m) if m not in ZONE else 'ZONA:' + m] = s
    P['sig'] = sig; R[inst] = P; print(inst, len(sig), 'metode', flush=True)
def part_mask(P, ks_, part): return np.array([True if part == 'SEMUA' else (bool(P['oos'][k]) == (part == 'OOS')) for k in ks_], bool)
def baseline(P, part, d, sel=None):
    s = P['sim'][d]; ok = s['code'] >= 0
    m = ok & (np.ones(P['n'], bool) if part == 'SEMUA' else (P['oos'] == (part == 'OOS')))
    if sel is not None: m &= sel
    c = s['code'][m]; r = s['r'][m]; w = (c == 1).sum(); l = (c == 0).sum(); return dict(wr=w / max(w + l, 1), expR=float(np.nanmean(r)) if m.sum() else np.nan, n=int(m.sum()))
BL = {(i, p, d): baseline(R[i], p, d) for i in INST for p in ['SEMUA', 'IS', 'OOS'] for d in (1, -1)}
def trades_of(P, sigs, flt=None):
    """Deduplikasi dengan posisi aktual: sinyal baru hanya bila k >= bar keluar posisi sebelumnya."""
    s = P['sim']; acc_ = []; skip = 0; last = -1; tot = 0
    for k, d in sorted(sigs):
        if flt is not None and not flt(k, d): continue
        tot += 1
        if s[d]['code'][k] < 0: skip += 1; continue
        if k < last: skip += 1; continue
        acc_.append((k, d)); last = k + int(s[d]['bars'][k])
    return acc_, tot, skip
def mstats(P, tr, part, tot=None):
    inst = P['inst']; s = P['sim']; ks_ = [k for k, d in tr]; msk = part_mask(P, ks_, part)
    T = [(k, d) for (k, d), mk in zip(tr, msk) if mk]
    if not T: return None
    code = np.array([s[d]['code'][k] for k, d in T]); r = np.array([s[d]['r'][k] for k, d in T]); pnl = np.array([s[d]['pnl'][k] for k, d in T]); bars = np.array([s[d]['bars'][k] for k, d in T]); dirs = np.array([d for k, d in T])
    wk = np.array([P['wk'][k] for k, d in T]); w = int((code == 1).sum()); l = int((code == 0).sum()); te = int((code == 2).sum())
    wr = w / max(w + l, 1); blw = np.array([BL[(inst, part, d)]['wr'] for k, d in T]); blr = np.array([BL[(inst, part, d)]['expR'] for k, d in T])
    dec = code != 2; ind = (code == 1).astype(float)
    ex_wr = ci_p(ind[dec] - blw[dec], wk[dec]) if dec.sum() >= 10 else None; ex_r = ci_p(r - blr, wk)
    ci_wr = ci_p(ind[dec], wk[dec], null=float(blw[dec].mean())) if dec.sum() >= 10 else None; ci_r = ci_p(r, wk)
    cum = np.cumsum(r); pk = np.maximum.accumulate(np.concatenate([[0], cum]))[1:]
    gp = r[r > 0].sum(); gl = -r[r < 0].sum(); ac1 = float(np.corrcoef(r[:-1], r[1:])[0, 1]) if len(r) > 5 else np.nan
    return dict(n=len(T), buy=int((dirs > 0).sum()), sell=int((dirs < 0).sum()), win=w, loss=l, time=te, wr=wr, wr_all=w / len(T), blwr=float(blw[dec].mean()) if dec.sum() else np.nan, expR=float(r.mean()), blexpR=float(blr.mean()),
                exp_pts=float(pnl.mean()), pf=float(gp / gl) if gl > 0 else float('inf'), avg_win=float(r[r > 0].mean()) if (r > 0).any() else np.nan, avg_loss=float(r[r < 0].mean()) if (r < 0).any() else np.nan,
                maxdd=float((pk - cum).max()), hold=float(bars.mean() * 5), ex_wr=ex_wr, ex_r=ex_r, ci_wr=ci_wr, ci_r=ci_r, nw=len(set(wk)), ac1=ac1, tot=tot, skip=(tot - len(T)) if tot is not None and part == 'SEMUA' else None, cum=cum.tolist() if part == 'SEMUA' else None,
                times=[int(P['ks'][k]) for k, d in T] if part == 'SEMUA' else None, rs=r.tolist() if part == 'SEMUA' else None, accs={h: [a for a in (acc(P, d, k, h) for k, d in T) if a is not None] for h in (5, 10, 20)})
RES = {}
for inst in INST:
    P = R[inst]
    for m, sg in P['sig'].items():
        tr, tot, skip = trades_of(P, sg)
        for part in ['SEMUA', 'IS', 'OOS']:
            s = mstats(P, tr, part, tot)
            if s: RES[(inst, m, part)] = s
    # baseline directional accuracy untuk referensi
print('hasil tunggal', len(RES), flush=True)
# directional accuracy ringkas per metode
def acc_row(s, h): a = s['accs'][h]; return (np.mean(a), len(a)) if a else (np.nan, 0)
pickle.dump(dict(RES=RES, BL=BL, meta={i: dict(n=R[i]['n'], volb=R[i]['volb']) for i in INST}), open('/tmp/rank_res.pkl', 'wb'))
# ---- MTF dan regime, pooled atas semua metode (non-zona) ----
def align_state(P, tf, k, d):
    tr, mj = htf_at(P['H'], tf, int(P['ks'][k]) + G)
    return None if tr is None else (1 if tr == d else (-1 if tr == -d else 0))
MT = {}
for inst in INST:
    P = R[inst]
    # baseline per (part, d, tf, align)
    blm = {}
    for tf in (15, 60, 240):
        al = np.full(P['n'], 9, np.int8)
        t, trd, mj = P['H'][tf]; ii = np.searchsorted(t, P['ks'] + G, side='right') - 1
        tr_arr = np.where(ii >= 0, trd[np.clip(ii, 0, len(trd) - 1)], 99)
        for d in (1, -1):
            a = np.where(tr_arr == 99, 9, np.where(tr_arr == d, 1, np.where(tr_arr == -d, -1, 0)))
            for part in ['SEMUA', 'IS', 'OOS']:
                for st in (1, 0, -1): blm[(tf, d, part, st)] = baseline(P, part, d, a == st)
    MT[inst] = dict(bl=blm)
    pool = collections.defaultdict(list)   # (tf, state, part) -> list of (exc_wr or None, exc_r, wk, method)
    for m, sg in P['sig'].items():
        if m.startswith('ZONA:'): continue
        for tf in (15, 60, 240):
            for st_name, st in (('selaras', 1), ('netral', 0), ('konflik', -1)):
                tr, tot, skip = trades_of(P, sg, flt=lambda k, d, tf=tf, st=st: align_state(P, tf, k, d) == st)
                for part in ['SEMUA', 'IS', 'OOS']:
                    sm_ = mstats(P, tr, part, tot)
                    if sm_ and sm_['n'] >= 1:
                        RES[(inst, m, part, 'MTF', tf, st_name)] = {k: sm_[k] for k in ('n', 'wr', 'expR', 'win', 'loss', 'time', 'blwr', 'blexpR')}
                    # pooled per trade excess
                    s = P['sim']; 
                    for (k, d) in tr:
                        if part != 'SEMUA' and bool(P['oos'][k]) != (part == 'OOS'): continue
                        c = s[d]['code'][k]; b = blm[(tf, d, part, st)]
                        pool[(tf, st_name, part)].append((None if c == 2 else float(c == 1) - b['wr'], float(s[d]['r'][k]) - b['expR'], int(P['wk'][k]), m))
    MT[inst]['pool'] = {k: v for k, v in pool.items()}
    # regime: pooled
    rg = collections.defaultdict(list); rgm = collections.defaultdict(lambda: collections.defaultdict(list))
    blr = {(part, d, v): baseline(P, part, d, P['vb'] == v) for part in ['SEMUA', 'IS', 'OOS'] for d in (1, -1) for v in (0, 1, 2)}
    for m, sg in P['sig'].items():
        if m.startswith('ZONA:'): continue
        tr, tot, skip = trades_of(P, sg); s = P['sim']
        for (k, d) in tr:
            v = int(P['vb'][k]); c = s[d]['code'][k]
            for part in ['SEMUA', 'IS', 'OOS']:
                if part != 'SEMUA' and bool(P['oos'][k]) != (part == 'OOS'): continue
                b = blr[(part, d, v)]; rg[(v, part)].append((None if c == 2 else float(c == 1) - b['wr'], float(s[d]['r'][k]) - b['expR'], int(P['wk'][k]), m))
            if True: rgm[m][v].append((float(c == 1) if c != 2 else None, float(s[d]['r'][k])))
    MT[inst]['regime'] = dict(rg); MT[inst]['regime_m'] = {m: dict(v) for m, v in rgm.items()}; MT[inst]['blr'] = blr
pickle.dump(dict(RES=RES, BL=BL, MT=MT, meta={i: dict(n=R[i]['n'], volb=R[i]['volb'], split=meta[i]['split_epoch']) for i in INST}), open('/tmp/rank_res.pkl', 'wb'))
print('selesai')
