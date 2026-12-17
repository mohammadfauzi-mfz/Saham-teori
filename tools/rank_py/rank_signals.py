# Menyusun sinyal dari keluaran Dart: status teori (T), event (EV), HTF; deduplikasi (rising edge + satu posisi per metode)
import sys; sys.path.insert(0, '.')
from rank_core import *
NAMES = ["Dow Theory", "Elliott Wave", "Fibonacci Retracement", "Candlestick Bullish", "Double Bottom", "Inverse Head & Shoulders", "Golden Cross", "Ichimoku Cloud", "RSI", "MACD", "Stochastic", "Bollinger Bands", "ADX / DI", "Breakout Resistance", "Parabolic SAR", "CCI", "Ascending Triangle"]
def theory_signals(P):
    """Mengembalikan {metode: [(k, d)]} dari status per candle; sinyal = transisi MASUK ke status (rising edge)."""
    ks = P['ks']; idx = P['idx']; rows = [l.split('|') for l in open(f"{RD}t_{P['inst']}.txt") if l.strip()]
    st = {}   # k -> (ok, bear, v)
    for e, ok, br, v in rows:
        i = idx.get(int(e)); 
        if i is not None: st[i] = (int(ok), int(br), v)
    out = collections.defaultdict(list)
    for i in sorted(st):
        prev = st.get(i - 1) if (i > 0 and ks[i] - ks[i - 1] == G) else None
        ok, br, v = st[i]; pok, pbr, pv = prev if prev else (0, 0, 'N')
        for j, nm in enumerate(NAMES):
            if (ok >> j) & 1 and not (pok >> j) & 1: out['T:' + nm].append((i, 1))
            if (br >> j) & 1 and not (pbr >> j) & 1: out['T:' + nm].append((i, -1))
        if v == 'B' and pv != 'B': out['VERDICT (>=60% teori)'].append((i, 1))
        if v == 'S' and pv != 'S': out['VERDICT (>=60% teori)'].append((i, -1))
    return out
def event_signals(P):
    out = collections.defaultdict(list); idx = P['idx']
    for l in open(f"{RD}ev_{P['inst']}.txt"):
        r = json.loads(l); k = idx.get(r['k'])
        if k is not None: out[r['ty']].append((k, r['d']))
    return out
def htf_state(P):
    """{tf: (array waktu-dikenal, trend, major)}; dicari dengan searchsorted: record terakhir dengan waktu <= waktu sinyal diketahui."""
    out = {}
    for tf in (15, 60, 240):
        rows = [l.split('|') for l in open(f"{RD}htf_{P['inst']}.txt") if l.startswith(f'{tf}|')]
        t = np.array([int(r[1]) for r in rows]); tr = np.array([int(r[2]) for r in rows]); mj = np.array([int(r[3]) for r in rows]); o = np.argsort(t, kind='stable'); out[tf] = (t[o], tr[o], mj[o])
    return out
def htf_at(H, tf, e_known):
    t, tr, mj = H[tf]; i = np.searchsorted(t, e_known, side='right') - 1
    return (int(tr[i]), int(mj[i])) if i >= 0 else (None, None)
def dedup(sigs, n_horizon=H_MAX):
    """Satu posisi per metode: sinyal yang muncul saat posisi sebelumnya masih terbuka (<= k+20) dilewati."""
    acc_, skip = [], 0; last = -10**9
    for k, d in sorted(sigs):
        if k <= last: skip += 1; continue
        acc_.append((k, d)); last = k + n_horizon
    return acc_, skip
