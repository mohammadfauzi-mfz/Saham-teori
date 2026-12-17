import math, numpy as np
from orb_audit import *
S, Q = load_all(); B = run_baseline(S)
sess = {(ds, s.key): s for ds, (ss, tr) in S.items() for s in tr}

print('== 6. INDEPENDENSI ==')
for sym in ('XAU', 'BTC'):
    for name in ('A', 'B'):
        allt = sorted([t for (n, ds), ts in B.items() if n == name and DEFS[ds][0] == sym for t in ts], key=lambda t: t.t_in)
        if sym == 'BTC':
            print(sym, name, 'hanya dataset BU -> tidak ada tumpang-tindih lintas dataset; n =', len(allt)); continue
        strict = {}; greedy = {}; last_end = -1
        for t in allt:
            ov = any(o.ds != t.ds and o.t_in < t.t_out and t.t_in < o.t_out for o in allt)
            strict[t.ds] = strict.get(t.ds, 0) + (0 if ov else 1)
        for t in allt:
            if t.t_in >= last_end:
                greedy[t.ds] = greedy.get(t.ds, 0) + (1 if t.oos else 0) * 0 + 1; last_end = t.t_out
        oos_g = {}; last_end = -1
        for t in allt:
            if t.t_in >= last_end:
                if t.oos: oos_g[t.ds] = oos_g.get(t.ds, 0) + 1
                last_end = t.t_out
        tot = {ds: len(B[(name, ds)]) for ds in ('XLO', 'XNY')}
        print(sym, name, 'total', tot, 'ketat(independen)', strict, 'greedy-waktu (tanpa tumpang-tindih sama sekali)', greedy, 'OOS greedy', oos_g)
        # ketergantungan hari yang sama: hari kalender UTC dengan transaksi di XLO & XNY
        d1 = {dt.datetime.fromtimestamp(t.t_in, dt.timezone.utc).date() for t in allt if t.ds == 'XLO'}
        d2 = {dt.datetime.fromtimestamp(t.t_in, dt.timezone.utc).date() for t in allt if t.ds == 'XNY'}
        same = [d for d in d1 & d2]
        agree = 0
        for d in same:
            a = [t for t in allt if t.ds == 'XLO' and dt.datetime.fromtimestamp(t.t_in, dt.timezone.utc).date() == d][0]
            b = [t for t in allt if t.ds == 'XNY' and dt.datetime.fromtimestamp(t.t_in, dt.timezone.utc).date() == d][0]
            agree += (a.dir == b.dir)
        print('   hari UTC dengan transaksi di XLO dan XNY:', len(same), 'arah sama:', agree, f'({100*agree/max(1,len(same)):.0f}%)')

print('\n== 7. DEFINISI FAILURE YANG SERAGAM (A dan B) + MAE/MFE batas ==')
def after_fill_metrics(t, s):
    i = t.i_in
    O = t.open
    buy, sell, st = triggers(s, 'A' if t in B[('A', t.ds)] else 'B', 'ST' if t in B[('A', t.ds)] else 'FP', 3 if t in B[('A', t.ds)] else 0, DEFS[t.ds][0])
    opp = sell if t.dir == 1 else buy
    touch_open = touch_opp = False
    for j in range(i + 1, s.n):
        if math.isnan(s.o[j]): continue
        if (t.dir == 1 and s.l[j] <= O) or (t.dir == -1 and s.h[j] >= O): touch_open = True
        if (t.dir == 1 and s.l[j] <= opp) or (t.dir == -1 and s.h[j] >= opp): touch_opp = True
        if touch_open and touch_opp: break
    # fill-bar close-only MAE/MFE (batas bawah)
    c = s.c[i]; mfe_lo = max(0, t.dir * (c - t.entry)); mae_lo = max(0, -t.dir * (c - t.entry))
    return touch_open, touch_opp, mfe_lo, mae_lo
for key, ts in B.items():
    n = len(ts); res = [after_fill_metrics(t, sess[(t.ds, t.sess)]) for t in ts]
    to = sum(r[0] for r in res); tp = sum(r[1] for r in res)
    adverse_close = sum(1 for t in ts if t.gross < 0)
    old = sum(1 for t in ts if (t.stop if key[0] == 'A' else False))
    mae_up = np.median([t.mae for t in ts]); mae_lo = np.median([r[3] for r in res])
    mfe_up = np.median([t.mfe for t in ts]); mfe_lo = np.median([r[2] for r in res])
    print(key, f'n={n} | sentuh Open lagi (setelah bar isi) {100*to/n:.1f}% | sentuh trigger lawan {100*tp/n:.1f}% | tutup rugi (bruto) {100*adverse_close/n:.1f}% | MAE median atas/bawah {mae_up:.2f}/{mae_lo:.2f} | MFE median atas/bawah {mfe_up:.2f}/{mfe_lo:.2f}')

print('\n== 8. DEKOMPOSISI A vs B: masuk vs keluar (CM, semua sampel, poin; INDIKATIF) ==')
def sim_alt(ds, fam, dist, orb, ex, fp_only=False):
    sym = DEFS[ds][0]; out = []
    for s in S[ds][1]:
        t = baseline_trade(s, fam, dist, orb, ex, sym=sym)
        if t: out.append(t)
    return out
for ds in ('XLO', 'XNY', 'BU'):
    sym = DEFS[ds][0]; c = COST[sym][1]
    rows = {
     'A.ST.O15 + XPS (baseline A)': sim_alt(ds, 'A', 'ST', 3, 'XPS'),
     'A.ST.O15 + XCL (masuk A, keluar tanpa stop)': sim_alt(ds, 'A', 'ST', 3, 'XCL'),
     'B.FP + XCL (baseline B)': sim_alt(ds, 'B', 'FP', 0, 'XCL'),
     'B.FP + XPS (masuk B, stop di trigger lawan)': sim_alt(ds, 'B', 'FP', 0, 'XPS'),
    }
    for k, ts in rows.items():
        st = stats(ts, c); print(ds, k, f"n={st['n']} exp={st['exp']:.3f} exp%={st['exp_pct']:.4f} PF={st['pf']:.2f} WR={100*st['wr']:.1f}%")
