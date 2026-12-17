import sys, math, csv, datetime as dt
import numpy as np
from orb_core import *
D = '../orb_data/'
SYM = {'XAU': 'm5_XAUUSD_raw.csv.gz', 'BTC': 'm5_BTCUSD_raw.csv.gz'}
def parse_iso(s): return int(dt.datetime.strptime(s, '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=dt.timezone.utc).timestamp())

def load_all():
    S = {}; Q = {}
    for sym, f in SYM.items():
        bars, q = clean(load_snapshot(D + f)); Q[sym] = q
        for ds, d in DEFS.items():
            if d[0] != sym: continue
            ss = build_sessions(ds, bars); compute_stretch(ss); tr = mark_split(ss)
            S[ds] = (ss, tr)
    return S, Q

CFG = {'A': dict(fam='A', dist='ST', orb=3, ex='XPS'), 'B': dict(fam='B', dist='FP', orb=0, ex='XCL')}

def run_baseline(S):
    out = {}
    for name, c in CFG.items():
        for ds, (ss, tr) in S.items():
            sym = DEFS[ds][0]
            ts = []
            for s in tr:
                t = baseline_trade(s, c['fam'], c['dist'], c['orb'], c['ex'], sym=sym)
                if t: ts.append(t)
            out[(name, ds)] = ts
    return out

if __name__ == '__main__':
    S, Q = load_all()
    print('QUARANTINE', Q)
    for ds, (ss, tr) in S.items():
        print(ds, 'sesi', len(ss), 'valid', sum(s.valid for s in ss), 'tradable', len(tr), 'IS', sum(not s.oos for s in tr), 'OOS', sum(s.oos for s in tr))
    B = run_baseline(S)
    # --- baca CSV Dart
    rows = list(csv.DictReader(open('/tmp/dart_trades.csv')))
    by = {}
    for r in rows: by.setdefault((r['config'].split('.')[1], r['ds']), []).append(r)
    print('\n== 1. KONSISTENSI TRADE-BY-TRADE Python vs CSV Dart ==')
    for key, ts in B.items():
        dr = by[key]
        pm = {t.sess: t for t in ts}; dm = {r['session']: r for r in dr}
        miss_py = [k for k in dm if k not in pm]; miss_dart = [k for k in pm if k not in dm]
        bad = 0; maxd = 0
        for k in set(pm) & set(dm):
            t, r = pm[k], dm[k]
            ok = (t.dir == int(r['dir']) and abs(t.entry - float(r['entry'])) < 1e-6 and abs(t.exit - float(r['exit'])) < 1e-6 and t.t_in == parse_iso(r['entry_utc']))
            if not ok: bad += 1
            maxd = max(maxd, abs(t.gross - float(r['gross_pts'])))
        print(key, 'py', len(ts), 'dart', len(dr), 'hanya_py', miss_py[:3], len(miss_py), 'hanya_dart', len(miss_dart), 'beda_field', bad, 'maks|selisih gross|', f'{maxd:.2e}')
