"""Salinan fungsi simulasi ORB 3 jam (identik dengan orb3h_wita.py; baseline tidak diubah) sebagai modul tanpa efek samping."""
import math, datetime as dt
import numpy as np
from orb_core import load_snapshot, clean, wilson, boot_ci, G
COST = [0.20, 0.50, 1.00]; CN = ['CL', 'CM', 'CH']
rows = load_snapshot('../orb_data/m5_XAUUSD_raw.csv.gz')
bars, Q = clean(rows)
ks = sorted(bars)

class D: pass

def build(or_bars, cutoff_utc_h):
    """Hari WITA Senin–Jumat. Buka 09:00 WITA = 01:00 UTC. Bar 0..n-1 sampai cutoff (UTC jam)."""
    d0 = dt.datetime.fromtimestamp(ks[0], dt.timezone.utc).date(); d1 = dt.datetime.fromtimestamp(ks[-1], dt.timezone.utc).date()
    out = []; d = d0
    while d <= d1:
        if d.weekday() < 5:
            op = int(dt.datetime(d.year, d.month, d.day, 1, 0, tzinfo=dt.timezone.utc).timestamp())
            n = (cutoff_utc_h - 1) * 12
            if op >= ks[0] and op + n * G <= ks[-1] + G:
                s = D(); s.date = d; s.open = op; s.n = n; s.why = ''; s.valid = False
                a = np.full((4, n), np.nan)
                for i in range(n):
                    v = bars.get(op + i * G)
                    if v: a[:, i] = v
                s.o, s.h, s.l, s.c = a
                pres = ~np.isnan(s.o)
                if not pres[:or_bars].all(): s.why = 'OR_tidak_lengkap'
                elif pres[or_bars:].sum() < 0.95 * (n - or_bars): s.why = 'jendela_dagang_kurang'
                else: s.valid = True; s.O = s.o[0]
                out.append(s)
        d += dt.timedelta(days=1)
    return out

def split(ss):
    v = [s for s in ss if s.valid]; cut = math.floor(len(v) * 0.6)
    for i, s in enumerate(v): s.oos = i >= cut
    return v

def sim(s, or_bars, ex='XCL', buf=0.0, k=None):
    """ex: XCL (SL batas range lawan, exit di cutoff) ; TP: k kali lebar range (kelipatan R). Satu transaksi per hari."""
    oh = np.nanmax(s.h[:or_bars]); ol = np.nanmin(s.l[:or_bars])
    buy, sell = oh + buf, ol - buf; width = oh - ol; R = buy - sell
    info = dict(oh=oh, ol=ol, width=width)
    # sentuhan kedua sisi dalam jendela dagang (info)
    w = slice(or_bars, s.n)
    info['both'] = bool(np.nanmax(s.h[w]) >= buy and np.nanmin(s.l[w]) <= sell)
    fi = None
    for i in range(or_bars, s.n):
        o, h, l = s.o[i], s.h[i], s.l[i]
        if math.isnan(o): continue
        tb = o >= buy or h >= buy; ts = o <= sell or l <= sell
        if not (tb or ts): continue
        if o >= buy: fi, d, entry, gap, amb = i, 1, o, True, False
        elif o <= sell: fi, d, entry, gap, amb = i, -1, o, True, False
        elif tb and ts: fi, d, entry, gap, amb = i, 1, buy, False, True
        else: fi, d, entry, gap, amb = (i, 1, buy, False, False) if tb else (i, -1, sell, False, False)
        break
    if fi is None: return None, info
    stop = sell if d == 1 else buy
    t = dict(date=s.date, dir=d, fi=fi, entry=entry, gap=gap, amb=amb, open=s.O, R=R, width=width, oos=s.oos, t_in=s.open + fi * G, back_in=False, stopped=False)
    if amb:  # kedua level di satu candle, Open di antaranya: apa pun urutannya, sisi lain = SL -> rugi satu R (AC=AM)
        t.update(exit=sell, gross=-R, stopped=True, tp=False, t_out=t['t_in'] + G); return t, info
    tp = None if k is None else entry + d * k * R
    exitp = None; last = None
    for j in range(fi, s.n):
        o, h, l, c = s.o[j], s.h[j], s.l[j], s.c[j]
        if math.isnan(o): continue
        last = j
        if j > fi:
            if (d == 1 and o <= stop) or (d == -1 and o >= stop): exitp, t['stopped'] = o, True; break
            if tp is not None and ((d == 1 and o >= tp) or (d == -1 and o <= tp)): exitp, t['tp'] = o, True; break
        if (d == 1 and l <= stop) or (d == -1 and h >= stop): exitp, t['stopped'] = stop, True; break  # AC: SL didahulukan bila SL dan TP di bar yang sama
        if tp is not None and ((d == 1 and h >= tp) or (d == -1 and l <= tp)): exitp, t['tp'] = tp, True; break
        if j > fi and ((d == 1 and ol < c < oh) or (d == -1 and ol < c < oh)): t['back_in'] = True
    if exitp is None: exitp = s.c[last]
    t['exit'] = exitp; t['gross'] = d * (exitp - entry); t['t_out'] = s.open + (last if last is not None else fi) * G
    t.setdefault('tp', False)
    return t, info

def stat(ts, cost):
    ts = sorted(ts, key=lambda t: t['t_in']);
    if not ts: return None
    p = np.array([t['gross'] - cost for t in ts]); cum = np.cumsum(p)
    pk = np.maximum.accumulate(np.concatenate([[0], cum]))[1:]
    w = p[p > 0]; l = p[p <= 0]
    return dict(n=len(p), wr=float((p > 0).mean()), exp=float(p.mean()), exp_pct=float(np.mean([(t['gross'] - cost) / t['open'] * 100 for t in ts])),
                expR=float(np.mean([(t['gross'] - cost) / t['R'] for t in ts])), pf=float(w.sum() / -l.sum()) if len(l) and l.sum() < 0 else float('inf'),
                mdd=float((pk - cum).max()), aw=float(w.mean()) if len(w) else float('nan'), al=float(l.mean()) if len(l) else float('nan'), cum=cum, p=p)

def run(or_bars, cutoff, ex_k=None, buf=0.0):
    ss = build(or_bars, cutoff); v = split(ss); trs = []; infos = []
    for s in v:
        t, inf = sim(s, or_bars, k=ex_k, buf=buf); inf['s'] = s; infos.append(inf)
        if t: trs.append(t)
    return ss, v, trs, infos

