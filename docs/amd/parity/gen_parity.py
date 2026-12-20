"""Hasilkan data uji paritas AMD: candle beku (M5/M15/H1/H4) + hasil acuan Python (amd_proto.py, developMaxBars=40).
Pakai: python3 gen_parity.py <dir snapshot m5_*_raw.csv.gz> <dir keluaran>
Tidak ada tuning: parameter = default AmdParams 'amd-p2'. Agregasi: hanya bucket UTC penuh dan berurutan."""
import sys, os, gzip, json, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import orb_core as oc
import amd_proto as q
from amd_proto import replay, P

P.developMaxBars = 40
snap, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
FP = ('version=amd-p2;minBars=20;widthAtrMin=1.5;widthAtrMax=6.0;touchTolAtr=0.15;minTouches=2;minTouchGap=3;closeBufAtr=0.25;'
      'compression=1.0;baseBars=50;edgeStabilityAtr=0.5;eqBonusAtr=0.5;sweepSlowMax=3;driftMax=0.5;minMidCross=2;maxBars=200;developMaxBars=40')

def load(sym):
    rows = oc.load_snapshot(os.path.join(snap, f'm5_{sym}_raw.csv.gz'))
    bars = oc.clean(rows)[0]
    return [((e // 300) * 5, *bars[e]) for e in sorted(bars)]  # t dalam menit (kelipatan 5)

def agg(d, k):
    res = []; cur = []; bid = None
    for x in d:
        b = (x[0] // 5) // k
        if b != bid:
            if len(cur) == k and all(cur[j][0] - cur[j - 1][0] == 5 for j in range(1, k)):
                res.append((bid * 5 * k, cur[0][1], max(y[2] for y in cur), min(y[3] for y in cur), cur[-1][4]))
            cur = []; bid = b
        cur.append(x)
    if len(cur) == k and all(cur[j][0] - cur[j - 1][0] == 5 for j in range(1, k)):
        res.append((bid * 5 * k, cur[0][1], max(y[2] for y in cur), min(y[3] for y in cur), cur[-1][4]))
    return res

def fnv(b):
    h = 0xcbf29ce484222325
    for x in b: h = ((h ^ x) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return h

TF = {'M5': ('5m', 1, 5), 'M15': ('15m', 3, 15), 'H1': ('1h', 12, 60), 'H4': ('4h', 48, 240)}
manifest = {'params': FP, 'series': {}}
for sym in ('XAUUSD', 'BTCUSD'):
    m5 = load(sym)
    for name, (tfs, k, dur) in TF.items():
        d = m5 if k == 1 else agg(m5, k)
        q.DUR = dur
        text = ''.join(f'{t * 60},{o!r},{h!r},{l!r},{c!r}\n' for t, o, h, l, c in d).encode()
        key = f'{sym}_{name}'
        with gzip.GzipFile(os.path.join(out, key + '.csv.gz'), 'wb', mtime=0) as f: f.write(text)
        act, ended = replay(d)
        rs = ended + ([act] if act else [])
        recs = []
        for r in rs:
            recs.append({'id': f'AMD:ACC:{tfs}:{d[r.s][0] * 60}', 'startIdx': r.s, 'detectedIdx': r.i0, 'hi': r.hi, 'lo': r.lo,
                         'status': r.status, 'touchesHi': r.tH, 'touchesLo': r.tL, 'confirmedIdx': r.conf, 'endIdx': r.end,
                         'breachIdx': r.breach, 'endReason': r.reason, 'probes': r.probes, 'expansions': r.exp,
                         'atrRef': r.atrRef, 'widthAtr': r.wAtr, 'compression': r.comp, 'drift': r.drift, 'midCross': r.mid,
                         'bars': ((r.end if r.end is not None else len(d) - 1) - r.s + 1)})
        with gzip.GzipFile(os.path.join(out, 'exp_' + key + '.json.gz'), 'wb', mtime=0) as f:
            f.write(json.dumps(recs, separators=(',', ':')).encode())
        manifest['series'][key] = {'tf': tfs, 'n': len(d), 'firstT': d[0][0] * 60, 'lastT': d[-1][0] * 60, 'fnv1a64': format(fnv(text), '016x'),
                                   'sha256': hashlib.sha256(text).hexdigest(), 'ranges': len(recs)}
        print(key, len(d), len(recs), manifest['series'][key]['sha256'][:12])
with open(os.path.join(out, 'manifest.json'), 'w') as f: json.dump(manifest, f, indent=1)
