"""PB0 (sisi Stretch pertama yang tersentuh = bias arah pasca-trigger) dan X23 (exit waktu 2/3 jam, hipotesis baru, BUKAN exit Crabel).
Eksploratori. Tidak ada pemilihan parameter dari OOS; semua nilai ditetapkan di spesifikasi sebelum hasil."""
import math, sys, numpy as np
from orb_audit import *
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

S, Q = load_all()
FAM = {'S': dict(name='S  Open±Stretch (OR=Open; PB0 Crabel)', fam='B', dist='ST', orb=0, base=['XPS', 'XCL']),
       'A15': dict(name='A15 A.ST.O15', fam='A', dist='ST', orb=3, base=['XPS', 'XCL']),
       'F': dict(name='F  B.FP (Open±persen)', fam='B', dist='FP', orb=0, base=['XCL'])}
H = {'2h': 24, '3h': 36}
rng = np.random.default_rng(20261218)
out = []
def P(*a):
    s = ' '.join(str(x) for x in a); out.append(s); print(s)

def predictive(fk, ds, hb):
    c = FAM[fk]; sym = DEFS[ds][0]; rows = []
    amb = inc = 0
    for s in S[ds][1]:
        buy, sell, st = triggers(s, c['fam'], c['dist'], c['orb'], sym)
        if math.isnan(buy): continue
        ft = first_touch(s, buy, sell, st)
        if ft is None: continue
        i, d, entry, gap, ambg = ft
        if ambg: amb += 1; continue
        j = i + hb - 1
        if j > s.n - 1 or math.isnan(s.c[j]): inc += 1; continue
        t = s.open + i * G
        rows.append((d, s.c[j] - entry, (s.c[j] - entry) / s.O * 100, t, s.oos, t + hb * G))
    return rows, amb, inc

def perm_p(d, r, reps=20000):
    d = np.asarray(d, float); r = np.asarray(r, float)
    obs = (d * r).mean()
    cnt = 0
    for _ in range(reps):
        if abs((rng.permutation(d) * r).mean()) >= abs(obs) - 1e-12: cnt += 1
    return (cnt + 1) / (reps + 1)

P('# PB0 e X23 — penelitian eksploratori terpisah (INDIKATIF; baseline 4b tidak diubah)')
P('Data: snapshot M5 beku (XAU %d baris, BTC %d baris mentah). Zona waktu: Python zoneinfo (pembanding silang paket Dart).' % (Q['XAU']['raw'], Q['BTC']['raw']))
P('\n## A. PB0 — kelanjutan arah setelah trigger pertama (tidak dipakai sebagai filter pre-entry)')
P('Statistik = rata-rata d·r, d = arah sisi pertama tersentuh, r = P(tutup bar ke-i+h−1) − harga isi (poin). Nol: d tidak berhubungan dengan r (uji permutasi 20.000×, acak d antar-sesi; mengendalikan drift). "demean" = r dikurangi rata-rata r sampel.')
primary = []
for fk in FAM:
    for ds in ('XLO', 'XNY', 'BU'):
        for hn, hb in H.items():
            rows, amb, inc = predictive(fk, ds, hb)
            if len(rows) < 10: P(fk, ds, hn, 'n<10'); continue
            d = np.array([x[0] for x in rows]); r = np.array([x[1] for x in rows]); rp = np.array([x[2] for x in rows])
            t = np.array([x[3] for x in rows]); oos = np.array([x[4] for x in rows]); wk = t // 604800
            m = (d * r).mean(); hit = int(((d * r) > 0).sum()); n = len(d)
            w = wilson(hit, n); ci = boot_ci(d * r, wk, reps=3000)
            pv = perm_p(d, r)
            rd = r - r.mean(); md = (d * rd).mean(); pvd = perm_p(d, rd, 5000)
            ii = ~oos
            def sub(msk):
                if msk.sum() < 10: return 'n<10'
                x = d[msk] * r[msk]; return f'n={msk.sum()} rata2={x.mean():.3f} hit={100*(x>0).mean():.1f}% p={perm_p(d[msk], r[msk], 5000):.3f}'
            # independensi: strict (XAU: XLO vs XNY jendela tumpang tindih) dihitung terpisah di bawah
            primary.append((fk, ds, hn, pv, n))
            P(f'- {fk} {ds} {hn}: n={n} (ambigu dibuang {amb}, horizon tak lengkap dibuang {inc}); rata-rata d·r = {m:.3f} poin ({d.__mul__(rp).mean():.4f}% Open); hit {100*hit/n:.1f}% (Wilson [{100*w[0]:.1f}; {100*w[1]:.1f}]); boot-minggu 95% [{ci[0]:.3f}; {ci[1]:.3f}]; p-permutasi {pv:.4f}; demean: {md:.3f}, p={pvd:.4f}')
            P(f'    IS: {sub(ii)} | OOS: {sub(oos)}')
# BH untuk 6 uji primer (S)
pr = [x for x in primary if x[0] == 'S']
pr_sorted = sorted(pr, key=lambda x: x[3]); mm = len(pr_sorted); bh = {}
prev = 1.0
for rank in range(mm, 0, -1):
    x = pr_sorted[rank - 1]; val = min(prev, x[3] * mm / rank); bh[(x[0], x[1], x[2])] = val; prev = val
P('\nKoreksi BH (6 uji primer: S × {XLO,XNY,BU} × {2h,3h}; q diambil 0,10):')
for k, v in sorted(bh.items()): P(f'- {k}: p_BH = {v:.4f} -> {"LOLOS q=0,10" if v < 0.10 else "tidak lolos (konsisten dengan kebetulan)"}')

# ---------- X23
P('\n## B. X23 — exit waktu (2 jam / 3 jam) vs XPS dan XCL (HIPOTESIS baru; bukan exit asli Crabel)')
P('Varian: X2/X3 = keluar di tutup bar ke-(i+h−1), tanpa stop; X2S/X3S = idem + protective stop di trigger lawan. Hanya sesi dengan horizon lengkap (set cocok); baseline dihitung ulang pada set yang SAMA. Biaya CM (CL/CH di ringkasan JSON).')
curves = {}
res_json = {}
for fk, c in FAM.items():
    for ds in ('XLO', 'XNY', 'BU'):
        sym = DEFS[ds][0]; cm = COST[sym][1]
        sessions = S[ds][1]
        variants = {}
        for ex in c['base']: variants[ex] = {}
        for nm, hb in H.items():
            variants['X' + nm[0]] = {}; variants['X' + nm[0] + 'S'] = {}
        for s in sessions:
            got = {}
            ok = True
            for ex in c['base']:
                t = baseline_trade(s, c['fam'], c['dist'], c['orb'], ex, sym=sym); got[ex] = t
            for nm, hb in H.items():
                for suff, mode in (('', 'T'), ('S', 'TS')):
                    t = baseline_trade(s, c['fam'], c['dist'], c['orb'], mode, sym=sym, hbars=hb); got['X' + nm[0] + suff] = t
            if all(v is None for v in got.values()): continue
            if any(v == 'INC' for v in got.values()) or any(v is None for v in got.values()): continue
            for k, v in got.items(): variants[k][s.key] = v
        keys = sorted(set.intersection(*[set(v) for v in variants.values()])) if variants else []
        P(f'\n### {c["name"]} · {ds}  (sesi cocok & horizon lengkap: {len(keys)})')
        P('| exit | n | win rate | expectancy poin | expectancy %Open | PF | MaxDD | IS exp | OOS exp | boot 95% exp (CM) |')
        P('|---|---|---|---|---|---|---|---|---|---|')
        base_ref = {}
        for ex, dct in variants.items():
            ts = [dct[k] for k in keys]
            if not ts: continue
            st = stats(ts, cm)
            isx = stats([t for t in ts if not t.oos], cm); oox = stats([t for t in ts if t.oos], cm)
            ci = boot_ci([t.gross - cm for t in ts], [t.t_in // 604800 for t in ts], reps=3000)
            P(f'| {ex} | {st["n"]} | {100*st["wr"]:.1f}% | {st["exp"]:.3f} | {st["exp_pct"]:.4f}% | {st["pf"]:.2f} | {st["mdd"]:.1f} | {isx["exp"] if isx else float("nan"):.3f} | {oox["exp"] if oox else float("nan"):.3f} | [{ci[0]:.3f}; {ci[1]:.3f}] |')
            curves[(fk, ds, ex)] = st['curve']
            res_json[f'{fk}.{ds}.{ex}'] = dict(n=st['n'], exp=st['exp'], pf=st['pf'], mdd=st['mdd'])
            base_ref[ex] = ts
        # beda berpasangan terhadap baseline
        for bx in c['base']:
            for xv in [k for k in variants if k.startswith('X') and k not in ('XPS', 'XCL')]:
                a = np.array([variants[xv][k].gross for k in keys]); b = np.array([variants[bx][k].gross for k in keys])
                wk = [variants[xv][k].t_in // 604800 for k in keys]
                diff = a - b; ci = boot_ci(diff, wk, reps=3000)
                # biaya sama (satu round-trip) sehingga selisih = selisih bruto
                P(f'  - {xv} − {bx} (berpasangan, poin/trade): {diff.mean():.3f} [boot 95% {ci[0]:.3f}; {ci[1]:.3f}] {"(CI mencakup 0)" if ci[0] <= 0 <= ci[1] else "(CI tidak mencakup 0)"}')
        # independensi
        allts = base_ref.get('XCL', [])
        P(f'  - transaksi per varian = {len(keys)} (satu per sesi); independensi lintas-dataset ditunjukkan di bagian C.')

# ---------- C independensi X23
P('\n## C. Independensi sampel (jendela PB0/X23 menutup horizon penuh)')
for fk in FAM:
    for hn, hb in H.items():
        allr = []
        for ds in ('XLO', 'XNY'):
            rows, _, _ = predictive(fk, ds, hb)
            allr += [(r[3], r[5], r[4], ds) for r in rows]
        allr.sort(); last = -1; g = 0; goos = 0
        for t0, t1, o, ds in allr:
            if t0 >= last: g += 1; goos += (1 if o else 0); last = t1
        strict = {ds: sum(1 for a in allr if a[3] == ds and not any(b[3] != ds and b[0] < a[1] and a[0] < b[1] for b in allr)) for ds in ('XLO', 'XNY')}
        rb, _, _ = predictive(fk, 'BU', hb)
        # BU: jendela 2/3 jam tidak tumpang tindih antar hari (satu per hari, pasca OR) -> independen kecuali serial
        P(f'- {fk} {hn}: XAU total {len(allr)} → ketat {strict}; greedy tanpa tumpang-tindih {g} (OOS {goos}); BTC BU {len(rb)} (OOS {sum(1 for r in rb if r[4])})')

# ---------- grafik ekuitas
fig, ax = plt.subplots(3, 3, figsize=(16, 11))
for a, fk in zip(ax, FAM):
    for b, ds in zip(a, ('XLO', 'XNY', 'BU')):
        for ex in ('XPS', 'XCL', 'X2', 'X3', 'X2S', 'X3S'):
            cv = curves.get((fk, ds, ex))
            if cv is not None: b.plot(cv, label=ex, lw=1.2, ls='--' if ex in ('XPS', 'XCL') else '-')
        b.set_title(f'{fk} · {ds} (neto CM, poin kumulatif)'); b.axhline(0, color='#999', lw=0.7); b.legend(fontsize=7)
plt.tight_layout(); plt.savefig('/tmp/orb_x23_equity.png', dpi=90)
open('/tmp/orb_pb0_report.md', 'w').write('\n'.join(out))
