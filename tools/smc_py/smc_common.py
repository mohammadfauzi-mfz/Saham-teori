import sys, json, numpy as np, datetime as dt
sys.path.insert(0, '../orb_py')
from orb_core import load_snapshot, clean, G
INST = ['XAUUSD', 'BTCUSD']
DATA = '../orb_data/'
def load(inst):
    rows = load_snapshot(f'{DATA}m5_{inst}_raw.csv.gz'); bars, q = clean(rows); ks = np.array(sorted(bars), dtype=np.int64)
    A = np.array([bars[e] for e in ks]); return rows, bars, q, ks, A[:, 0], A[:, 1], A[:, 2], A[:, 3]
def atr14(H, L, C):
    pc = np.concatenate([[C[0]], C[:-1]]); tr = np.maximum(H - L, np.maximum(abs(H - pc), abs(L - pc)))
    a = np.full(len(C), np.nan); cs = np.cumsum(tr); a[13:] = (cs[13:] - np.concatenate([[0], cs[:-14]])) / 14; return a
def iso_week(e): y, w, _ = dt.datetime.utcfromtimestamp(int(e)).isocalendar(); return y * 100 + w
