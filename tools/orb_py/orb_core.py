"""ORB riset 4c — implementasi INDEPENDEN (Python) untuk audit baseline 4b dan eksperimen PB0/X23.
Data: snapshot M5 mentah beku (tools/orb_data/). Zona waktu: zoneinfo (IANA), pembanding silang paket Dart `timezone`."""
import gzip, math, datetime as dt
from zoneinfo import ZoneInfo
import numpy as np

G = 300
COST = {'XAU': [0.20, 0.50, 1.00], 'BTC': [5.0, 15.0, 40.0]}
FP = {'XAU': 0.0020, 'BTC': 0.0050}

def load_snapshot(path):
    rows = []
    with gzip.open(path, 'rt') as f:
        for ln in f:
            p = ln.strip().split(',')
            if len(p) == 5:
                rows.append((int(p[0]), float(p[1]), float(p[2]), float(p[3]), float(p[4])))
    return rows

def clean(rows):
    """Karantina tanpa pembulatan: tak sejajar, OHLC tak valid, duplikat konflik. Duplikat identik dibuang."""
    q = dict(raw=len(rows), dup_same=0, dup_conflict=0, misaligned=0, bad=0)
    first, conflict = {}, set()
    for e, o, h, l, c in rows:
        if e % G:
            q['misaligned'] += 1; continue
        if not (l <= min(o, c) and max(o, c) <= h and l > 0):
            q['bad'] += 1; conflict.add(e); continue
        if e not in first:
            first[e] = (o, h, l, c)
        elif first[e] == (o, h, l, c):
            q['dup_same'] += 1
        else:
            q['dup_conflict'] += 1; conflict.add(e)
    bars = {e: v for e, v in first.items() if e not in conflict}
    return bars, q

class Sess:
    __slots__ = ('ds', 'key', 'open', 'close', 'o', 'h', 'l', 'c', 'valid', 'why', 'O', 'H', 'L', 'C', 'stretch', 'oos', 'n')

DEFS = {
    'XLO': ('XAU', 'Europe/London', (8, 0), (16, 30), True),
    'XNY': ('XAU', 'America/New_York', (9, 30), (16, 0), True),
    'BU': ('BTC', 'UTC', (0, 0), None, False),
}

def build_sessions(ds, bars):
    sym, zone, (oh, om), cl, wk = DEFS[ds]
    z = ZoneInfo(zone)
    ks = sorted(bars)
    d0 = dt.datetime.fromtimestamp(ks[0], dt.timezone.utc).date() - dt.timedelta(days=1)
    d1 = dt.datetime.fromtimestamp(ks[-1], dt.timezone.utc).date() + dt.timedelta(days=1)
    out = []
    d = d0
    while d <= d1:
        if not (wk and d.weekday() > 4):
            op = int(dt.datetime(d.year, d.month, d.day, oh, om, tzinfo=z).timestamp())
            ce = op + 86400 if cl is None else int(dt.datetime(d.year, d.month, d.day, cl[0], cl[1], tzinfo=z).timestamp())
            if op >= ks[0] and ce <= ks[-1] + G:
                n = (ce - op) // G
                s = Sess(); s.ds = ds; s.key = d.isoformat(); s.open = op; s.close = ce; s.n = n
                a = np.full((4, n), np.nan)
                for i in range(n):
                    v = bars.get(op + i * G)
                    if v: a[:, i] = v
                s.o, s.h, s.l, s.c = a
                s.valid = False; s.why = ''; s.stretch = float('nan'); s.oos = False
                out.append(s)
        d += dt.timedelta(days=1)
    for s in out:
        pres = ~np.isnan(s.o)
        if pres.sum() < math.ceil(s.n * 0.95): s.why = 'kurang_bar'; continue
        if not pres[:3].all(): s.why = 'OR'; continue
        s.O = s.o[0]; s.H = np.nanmax(s.h); s.L = np.nanmin(s.l)
        s.C = s.c[np.where(pres)[0][-1]]
        if not (s.L <= min(s.O, s.C) and max(s.O, s.C) <= s.H): s.why = 'ohlc'; continue
        s.valid = True
    return out

def compute_stretch(ss):
    prev = []
    for s in ss:
        if not s.valid: continue
        win = [p for p in prev if s.open - p.open <= 15 * 86400]
        if len(win) >= 10:
            s.stretch = float(np.mean([min(p.H - p.O, p.O - p.L) for p in win[-10:]]))
        prev.append(s)

def mark_split(ss):
    tr = [s for s in ss if s.valid and not math.isnan(s.stretch)]
    cut = math.floor(len(tr) * 0.6)
    for i, s in enumerate(tr): s.oos = i >= cut
    return tr

class Tr:
    __slots__ = ('ds', 'sess', 'i_in', 't_in', 't_out', 'i_out', 'dir', 'entry', 'exit', 'gross', 'open', 'r0', 'mae', 'mfe', 'amb', 'gap', 'stop', 'oos', 'sym')

def first_touch(s, buy, sell, start):
    """Kembalikan (idx, dir, entry, gap, ambiguous) untuk sentuhan trigger pertama, atau None."""
    for i in range(start, s.n):
        o, h, l = s.o[i], s.h[i], s.l[i]
        if math.isnan(o): continue
        tb = o >= buy or h >= buy; ts = o <= sell or l <= sell
        if not (tb or ts): continue
        if o >= buy: return i, 1, o, True, False
        if o <= sell: return i, -1, o, True, False
        if tb and ts: return i, 0, None, False, True
        return (i, 1, buy, False, False) if tb else (i, -1, sell, False, False)
    return None

def triggers(s, fam, dist, orb=3, sym='XAU'):
    O = s.O
    if fam == 'A':
        if orb == 3:
            oh = max(s.h[:3]); ol = min(s.l[:3]); st = 3
        else:
            oh = ol = O; st = 0
        d = s.stretch if dist == 'ST' else FP[sym] * O
    else:
        d = s.stretch if dist == 'ST' else FP[sym] * O
        oh = ol = O; st = 0
    return oh + d, ol - d, st

def exit_path(s, i_fill, d, entry, mode, stop=None, hbars=None):
    """mode: XPS (stop s/d akhir sesi), XCL (akhir sesi), T (waktu hbars, tanpa stop), TS (waktu + stop).
    Kembalikan (exit_price, idx_exit, stop_hit, mae, mfe)."""
    n = s.n
    end_idx = n - 1
    if mode in ('T', 'TS'):
        end_idx = i_fill + hbars - 1  # tutup bar ke-(i_fill+hbars-1) = tepat h jam setelah awal bar isi; tanpa potong sesi (cek kelengkapan di pemanggil)
    mae = mfe = 0.0
    exit_p = None; stop_hit = False; i_x = None
    last_present = None
    for j in range(i_fill, end_idx + 1):
        o, h, l, c = s.o[j], s.h[j], s.l[j], s.c[j]
        if math.isnan(o): continue
        last_present = j
        mfe = max(mfe, (h - entry) if d == 1 else (entry - l))
        mae = max(mae, (entry - l) if d == 1 else (h - entry))
        if mode in ('XPS', 'TS'):
            if j > i_fill and ((d == 1 and o <= stop) or (d == -1 and o >= stop)):
                return o, j, True, mae, mfe
            if (d == 1 and l <= stop) or (d == -1 and h >= stop):
                return stop, j, True, mae, mfe
    return s.c[last_present], last_present, False, mae, mfe

def baseline_trade(s, fam, dist, orb, ex, amb='AC', sym='XAU', hbars=None, m1=None):
    buy, sell, st = triggers(s, fam, dist, orb, sym)
    if math.isnan(buy): return None
    ft = first_touch(s, buy, sell, st)
    if ft is None: return None
    i, d, entry, gap, ambg = ft
    r0 = buy - sell
    t = Tr(); t.ds = s.ds; t.sess = s.key; t.sym = sym; t.open = s.O; t.r0 = r0; t.oos = s.oos
    t.amb = ambg; t.gap = gap
    if ex in ('T', 'TS') and (i + hbars - 1 > s.n - 1 or math.isnan(s.o[i + hbars - 1])):
        return 'INC'
    if ambg:
        if ex in ('XPS', 'TS'):
            t.i_in = i; t.t_in = s.open + i * G; t.t_out = t.t_in + G; t.dir = 1; t.entry = buy; t.exit = sell
            t.gross = -(buy - sell); t.mae = buy - sell; t.mfe = 0.0; t.stop = True; t.i_out = i
            return t
        # keluarga B/XCL atau jalur waktu: AC = arah terburuk pada exit yang berlaku
        outs = {}
        for dd, en in ((1, buy), (-1, sell)):
            xp, ix, sh, ma, mf = exit_path(s, i, dd, en, ex, stop=(sell if dd == 1 else buy), hbars=hbars)
            outs[dd] = (dd * (xp - en), dd, en, xp, ix, sh, ma, mf)
        w = outs[1] if outs[1][0] <= outs[-1][0] else outs[-1]
        _, d, entry, xp, ix, sh, ma, mf = w
    else:
        stop = sell if d == 1 else buy
        xp, ix, sh, ma, mf = exit_path(s, i, d, entry, ex, stop=stop, hbars=hbars)
    t.i_in = i; t.i_out = ix; t.t_in = s.open + i * G; t.t_out = s.open + ix * G + (0 if ex == 'XPS' and sh else G)
    t.dir = d; t.entry = entry; t.exit = xp; t.gross = d * (xp - entry); t.mae = ma; t.mfe = mf; t.stop = sh
    return t

# ------------------------------------------------------------ statistik
def stats(trs, cost):
    trs = sorted(trs, key=lambda t: t.t_in)
    if not trs: return None
    p = np.array([t.gross - cost for t in trs])
    cum = np.cumsum(p)
    peak = np.maximum.accumulate(np.concatenate([[0], cum]))[1:]
    mdd = float(np.max(peak - cum))
    gw = p[p > 0].sum(); gl = -p[p <= 0].sum()
    pct = np.array([(t.gross - cost) / t.open * 100 for t in trs])
    return dict(n=len(p), wr=float((p > 0).mean()), exp=float(p.mean()), exp_pct=float(pct.mean()),
                pf=float(gw / gl) if gl > 0 else float('inf'), mdd=mdd, curve=cum)

def boot_ci(vals, weeks, reps=4000, seed=20261217):
    vals = np.asarray(vals, float); weeks = np.asarray(weeks)
    u = np.unique(weeks)
    if len(u) < 5: return (float('nan'), float('nan'))
    idx = [np.where(weeks == w)[0] for w in u]
    rng = np.random.default_rng(seed)
    out = np.empty(reps)
    sums = np.array([vals[i].sum() for i in idx]); cnts = np.array([len(i) for i in idx])
    for r in range(reps):
        k = rng.integers(0, len(u), len(u))
        out[r] = sums[k].sum() / cnts[k].sum()
    return (float(np.percentile(out, 2.5)), float(np.percentile(out, 97.5)))

def wilson(k, n):
    if n == 0: return (float('nan'), float('nan'))
    z = 1.96; p = k / n; den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den; h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (c - h, c + h)

def week_of(t): return t // 604800
