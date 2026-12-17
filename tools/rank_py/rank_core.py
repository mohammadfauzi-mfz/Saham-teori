import sys, json, numpy as np, datetime as dt, collections
sys.path.insert(0, '../orb_py'); sys.path.insert(0, '../smc_py')
from orb_core import load_snapshot, clean, G
INST = ['XAUUSD', 'BTCUSD']; DATA = '../orb_data/'; RD = '../rank_data/'
H_MAX = 20
def week(e): y, w, _ = dt.datetime.fromtimestamp(int(e), dt.UTC).isocalendar(); return y * 100 + w
def load(inst):
    rows = load_snapshot(f'{DATA}m5_{inst}_raw.csv.gz'); bars, q = clean(rows); ks = np.array(sorted(bars), dtype=np.int64)
    A = np.array([bars[e] for e in ks]); O, H, L, C = A[:, 0], A[:, 1], A[:, 2], A[:, 3]
    pc = np.concatenate([[C[0]], C[:-1]]); tr = np.maximum(H - L, np.maximum(abs(H - pc), abs(L - pc)))
    atr = np.full(len(C), np.nan); cs = np.cumsum(tr); atr[13:] = (cs[13:] - np.concatenate([[0], cs[:-14]])) / 14
    return dict(inst=inst, ks=ks, O=O, H=H, L=L, C=C, ATR=atr, n=len(ks), idx={int(e): i for i, e in enumerate(ks)})
def simall(P):
    """Protokol standar untuk SETIAP candle sinyal k dan arah d: entry Open k+1, 1R=ATR14[k], TP +1R, SL -1R, maks 20 candle, SL dulu jika keduanya."""
    ks, O, H, L, C, A, n = P['ks'], P['O'], P['H'], P['L'], P['C'], P['ATR'], P['n']
    out = {}
    for d in (1, -1):
        code = np.full(n, -1, np.int8)   # 0 SL, 1 TP, 2 time/gap exit, -1 tidak valid
        r = np.full(n, np.nan); bars = np.zeros(n, np.int8); pnl = np.full(n, np.nan)
        for k in range(14, n - 1):
            R = A[k]
            if not (R > 0) or ks[k + 1] - ks[k] != G: continue
            e = O[k + 1]; tp = e + d * R; sl = e - d * R; res = None
            for j in range(k + 1, min(k + H_MAX, n - 1) + 1):
                if j > k + 1 and ks[j] - ks[j - 1] != G:   # gap data: keluar di close candle terakhir sebelum gap
                    res = (2, C[j - 1], j - 1 - k); break
                if d > 0:
                    if O[j] <= sl: res = (0, O[j], j - k); break
                    if O[j] >= tp: res = (1, O[j], j - k); break
                    if L[j] <= sl: res = (0, sl, j - k); break
                    if H[j] >= tp: res = (1, tp, j - k); break
                else:
                    if O[j] >= sl: res = (0, O[j], j - k); break
                    if O[j] <= tp: res = (1, O[j], j - k); break
                    if H[j] >= sl: res = (0, sl, j - k); break
                    if L[j] <= tp: res = (1, tp, j - k); break
                if j == k + H_MAX: res = (2, C[j], j - k)
            if res is None: res = (2, C[min(k + H_MAX, n - 1)], min(k + H_MAX, n - 1) - k)
            code[k] = res[0]; pnl[k] = d * (res[1] - e); r[k] = pnl[k] / R; bars[k] = res[2]
        out[d] = dict(code=code, r=r, bars=bars, pnl=pnl)
    return out
def acc(P, d, k, h):
    """Akurasi arah: d*(C[k+h]-O[k+1])>0; None bila tidak kontigu."""
    if k + h >= P['n'] or P['ks'][k + h] - P['ks'][k] != h * G or P['ks'][k + 1] - P['ks'][k] != G: return None
    v = d * (P['C'][k + h] - P['O'][k + 1]); return None if v == 0 else int(v > 0)
def boot_mean(x, wk, reps=3000, rng=None):
    rng = rng or np.random.default_rng(20261218); u, inv = np.unique(wk, return_inverse=True); s = np.bincount(inv, weights=x); c = np.bincount(inv).astype(float); m = len(u)
    out = np.empty(reps)
    for i in range(reps): j = rng.integers(0, m, m); out[i] = s[j].sum() / max(c[j].sum(), 1)
    return out
def ci_p(x, wk, null=0.0):
    """CI95 dan p dua-sisi (terhadap null) dari bootstrap blok-minggu atas rata-rata x."""
    if len(x) < 10 or len(set(wk)) < 4: return None
    b = boot_mean(np.asarray(x, float), np.asarray(wk)); lo, hi = np.percentile(b, [2.5, 97.5]); m = float(np.mean(x))
    p = min(1.0, 2 * (min((b <= null).sum(), (b >= null).sum()) + 1) / (len(b) + 1)); return dict(m=m, lo=float(lo), hi=float(hi), p=float(p), n=len(x), nw=len(set(wk)))
def bh(ps):
    ps = np.asarray(ps, float); m = len(ps); o = np.argsort(ps); q = np.empty(m); prev = 1.0
    for rank in range(m, 0, -1): i = o[rank - 1]; prev = min(prev, ps[i] * m / rank); q[i] = prev
    return q
