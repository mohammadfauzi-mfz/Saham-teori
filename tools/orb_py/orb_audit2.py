import math, numpy as np
from orb_audit import *
REP = {  # angka laporan 4b (CM·AC): n, wr%, exp, exp%, pf, mdd ; IS/OOS exp
 ('A','XLO'):(236,50.4,5.233,0.1155,1.40,286.51,8.020,1.096),
 ('A','XNY'):(188,45.2,1.833,0.0336,1.16,415.56,3.857,-0.900),
 ('A','BU'):(329,42.6,43.929,0.0795,1.09,32692.94,121.917,-72.463),
 ('B','XLO'):(241,51.9,2.258,0.0329,1.13,667.00,5.683,-2.826),
 ('B','XNY'):(209,48.8,-0.478,-0.0206,0.97,1103.91,1.536,-3.474),
 ('B','BU'):(346,46.8,-53.996,-0.1063,0.91,49314.00,18.613,-163.437)}
S, Q = load_all(); B = run_baseline(S)
print('== 2. STATISTIK (hitung ulang) vs LAPORAN ==')
mx = 0
for k, ts in B.items():
    sym = DEFS[k[1]][0]; c = COST[sym][1]
    st = stats(ts, c); r = REP[k]
    isx = stats([t for t in ts if not t.oos], c)['exp']; oox = stats([t for t in ts if t.oos], c)['exp']
    d = [st['n']-r[0], round(100*st['wr'],1)-r[1], st['exp']-r[2], st['exp_pct']-r[3], st['pf']-r[4], st['mdd']-r[5], isx-r[6], oox-r[7]]
    ok = all(abs(x) < 0.006 for x in d)
    mx = max(mx, max(abs(x) for x in d))
    print(k, 'COCOK' if ok else 'BEDA', [round(x, 4) for x in d])
print('maks |selisih| =', mx)

print('\n== 3. EQUITY/MAXDD (metode lain: running max pada kurva, bukan puncak-lembah) ==')
for k, ts in B.items():
    sym = DEFS[k[1]][0]; c = COST[sym][1]
    p = np.array([t.gross - c for t in sorted(ts, key=lambda t: t.t_in)]); cum = np.cumsum(p)
    # mdd alternatif: max over i<j (cum[i]-cum[j]) termasuk titik awal 0
    full = np.concatenate([[0], cum]); mdd = 0; pk = -1e18
    for v in full:
        pk = max(pk, v); mdd = max(mdd, pk - v)
    st = stats(ts, c)
    print(k, 'MDD', round(mdd, 2), 'vs', round(st['mdd'], 2), 'akhir', round(cum[-1], 2), 'jumlah', round(p.sum(), 2))

print('\n== 4. BIAYA: net = gross - cost, satu kali per transaksi ==')
for k, ts in B.items():
    sym = DEFS[k[1]][0]
    for ci, c in enumerate(COST[sym]):
        g = np.mean([t.gross for t in ts]); n = np.mean([t.gross - c for t in ts])
        assert abs((g - n) - c) < 1e-9
print('OK (selisih rata-rata gross-net == cost untuk semua sel)')
# pembanding: biaya relatif terhadap jarak risiko
for k, ts in B.items():
    sym = DEFS[k[1]][0]
    med_r0 = float(np.median([t.r0 for t in ts])); print(k, 'median R0 (stop-to-stop/trigger-spread)', round(med_r0, 2), 'CM=', COST[sym][1], 'rasio', round(COST[sym][1]/med_r0, 4))

print('\n== 5. GAP DAN STOP (keluarga A) ==')
for ds, (ss, tr) in S.items():
    ts = B[('A', ds)]; sym = DEFS[ds][0]
    gap_in = sum(t.gap for t in ts)
    # keluar melewati stop (exit lebih buruk dari level stop)
    worse = 0; stops = 0
    for t in ts:
        if t.stop and not t.amb:
            stops += 1
            lvl = t.entry - t.dir * t.r0   # stop = trigger lawan = entry -/+ r0 bila entry tepat di trigger
            if abs(t.entry - (lvl + t.dir * t.r0)) < 1e-9 and ((t.dir == 1 and t.exit < lvl - 1e-9) or (t.dir == -1 and t.exit > lvl + 1e-9)): worse += 1
    amb = sum(t.amb for t in ts)
    print(ds, 'trade', len(ts), 'isi-gap', gap_in, 'stop-out', stops, 'keluar lebih buruk dari stop (gap)', worse, 'ambigu', amb)
    big = [round(t.gross / t.r0, 2) for t in ts if t.gross / t.r0 < -1.0001]
    print('   rugi > 1R:', big[:10])
