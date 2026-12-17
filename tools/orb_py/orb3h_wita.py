"""ORB 3 jam (09:00–12:00 WITA = 01:00–04:00 UTC) pada XAUUSD M5 — penelitian eksploratori. Data: snapshot beku tools/orb_data/. Tanpa video (tidak tersedia): semua aturan non-spesifikasi adalah ASUMSI."""
import math, sys, datetime as dt, collections
import numpy as np
from orb_core import load_snapshot, clean, wilson, boot_ci, G
import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt

COST = [0.20, 0.50, 1.00]; CN = ['CL', 'CM', 'CH']
OUT = []
def P(s=''): OUT.append(s); print(s)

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

def row(lab, ts, c):
    s = stat(ts, c)
    if not s: return f'| {lab} | 0 | - | - | - | - | - | - |'
    ci = boot_ci([t['gross'] - c for t in ts], [t['t_in'] // 604800 for t in ts], reps=3000)
    return f"| {lab} | {s['n']} | {100*s['wr']:.1f}% | {s['exp']:.3f} | {s['exp_pct']:.4f}% | {s['expR']:.3f}R | {s['pf']:.2f} | {s['mdd']:.1f} | [{ci[0]:.2f}; {ci[1]:.2f}] |"
HEAD = '| kelompok | n | win rate | expectancy (poin) | expectancy (% Open) | expectancy (R) | PF | MaxDD (poin) | boot 95% (poin) |\n|---|---|---|---|---|---|---|---|---|'

P('# ORB 3 jam (09:00–12:00 WITA) — laporan backtest eksploratori (XAUUSD M5, Deriv; INDIKATIF)')
P(f'Dibuat: {dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")} UTC. **Bukan data MT5.** Biaya CL/CM/CH = ASUMSI ({COST} USD/ons round-trip), bukan spread terukur.\n')
P('## 1. Data')
P(f'- Snapshot beku `tools/orb_data/m5_XAUUSD_raw.csv.gz` (tidak ditarik ulang, tidak diubah): baris mentah {Q["raw"]}; candle valid unik {len(bars)}; duplikat identik dibuang {Q["dup_same"]}; duplikat konflik dikarantina {Q["dup_conflict"]}; epoch tak sejajar 300 dtk dikarantina (tidak dibulatkan) {Q["misaligned"]}; OHLC tidak valid {Q["bad"]}.')
P(f'- Rentang candle: {dt.datetime.fromtimestamp(ks[0], dt.timezone.utc):%Y-%m-%d %H:%M} → {dt.datetime.fromtimestamp(ks[-1], dt.timezone.utc):%Y-%m-%d %H:%M} UTC (±{(ks[-1]-ks[0])/86400:.0f} hari).')
ss, v, trs, infos = run(36, 16)
rs = collections.Counter(s.why for s in ss if not s.valid)
P(f'- Hari kerja WITA (Sen–Jum) dalam rentang: {len(ss)}; sesi valid: {len(v)} ({v[0].date} → {v[-1].date}); tidak valid: {dict(rs)}. Candle yang dipakai langsung: 36 bar range + jendela dagang 04:00–16:00 UTC per sesi valid ({len(v)*180} bar maksimum).')
P('- Kecukupan: tersedia data ±1 tahun; **OOS independen < 100 transaksi diperkirakan** (lihat §4) ⇒ eksploratori, bukan validasi statistik. Video sumber **tidak dilampirkan/ tidak dapat diakses** pada sesi ini ⇒ aturan di luar instruksi tertulis Anda tidak dapat diverifikasi.\n')
P('## 2. Definisi yang diuji (primer) dan pemisahan asumsi')
P('| Elemen | Nilai | Status |\n|---|---|---|')
for a, b, c in [
 ('Range', 'High/Low 36 candle M5, 09:00–11:55 WITA (01:00–03:55 UTC); dikunci pukul 12:00 WITA', 'Instruksi Anda'),
 ('Hari', 'Senin–Jumat menurut tanggal WITA (UTC+8 tetap, tanpa DST)', 'Instruksi + ASUMSI hari'),
 ('Entry', 'Buy stop di High range, Sell stop di Low range; hanya sejak candle 12:00 WITA; satu transaksi per hari', 'Instruksi; "satu per hari" = ASUMSI'),
 ('Buffer di luar High/Low', '0 (entry tepat di batas)', 'ASUMSI (video tidak tersedia)'),
 ('Stop loss', 'batas range lawan (BUY: Low; SELL: High)', 'Instruksi'),
 ('Take profit', 'Tidak ada pada hasil primer. Alternatif TP 1R/2R (R = lebar range) di §6 sebagai analisis terpisah', 'ASUMSI / tidak diketahui'),
 ('Batas waktu & exit', 'Pending order dibatalkan dan posisi ditutup di close candle terakhir 15:55 UTC (23:55 WITA). Alternatif: 20:00 UTC (§6)', 'ASUMSI'),
 ('Pembatalan order tak terisi', 'Pada batas waktu; sisi lawan setelah terisi menjadi SL (tidak ada order balik)', 'ASUMSI'),
 ('Kedua level tersentuh satu candle M5', 'Open di antara level dan keduanya tersentuh ⇒ rugi tepat 1R (apa pun urutannya, sisi lain = SL). Open di luar level ⇒ isi di Open (gap)', 'ASUMSI konservatif (AC=AM untuk desain ini)'),
 ('Gap', 'Isi di Open bila Open melewati level; keluar di Open bila Open melewati SL', 'ASUMSI eksekusi'),
 ('Biaya', 'CL/CM/CH = 0,20/0,50/1,00 USD per ons per round-trip; komisi/swap = 0', 'ASUMSI (bukan spread MT5)'),
 ('Split', '60% sesi valid awal = IS, 40% = OOS; tidak ada parameter dipilih dari OOS', 'Instruksi')]:
    P(f'| {a} | {b} | {c} |')

# ---- statistik primer
P('\n## 3. Statistik range dan frekuensi (semua sesi valid)')
w = np.array([i['width'] for i in infos]); op = np.array([i['s'].O for i in infos]); wp = w / op * 100
P(f'- Lebar range: rata-rata {w.mean():.2f} poin ({wp.mean():.3f}% Open); median {np.median(w):.2f} poin ({np.median(wp):.3f}% Open); P10–P90 {np.percentile(w,10):.1f}–{np.percentile(w,90):.1f} poin.')
nb = len(trs)
P(f'- Frekuensi breakout (trigger tersentuh 12:00–23:55 WITA): {nb}/{len(v)} sesi = {100*nb/len(v):.1f}%. BUY {sum(1 for t in trs if t["dir"]==1 and not t["amb"])}, SELL {sum(1 for t in trs if t["dir"]==-1)}, ambigu (kedua sisi satu candle) {sum(t["amb"] for t in trs)}; isi-gap {sum(t["gap"] for t in trs)}.')
P(f'- Kedua sisi range tersentuh dalam jendela dagang: {sum(i["both"] for i in infos)}/{len(v)} sesi = {100*sum(i["both"] for i in infos)/len(v):.1f}% (pada {sum(i["both"] for i in infos)/max(1,nb)*100:.0f}% dari hari yang bertransaksi).')
st = [t for t in trs if not t['amb']]
P(f'- Setelah breakout, close kembali ke dalam range (≥1 bar): {sum(t["back_in"] for t in st)}/{len(st)} = {100*sum(t["back_in"] for t in st)/len(st):.1f}%; kena SL (menembus range penuh): {sum(t["stopped"] for t in trs)}/{nb} = {100*sum(t["stopped"] for t in trs)/nb:.1f}%.')

P('\n## 4. Hasil primer (SL batas range, exit 15:55 UTC, tanpa TP, buffer 0)')
isT = [t for t in trs if not t['oos']]; ooT = [t for t in trs if t['oos']]
P(f'- Sesi valid {len(v)} (IS {sum(not s.oos for s in v)}, OOS {sum(s.oos for s in v)}); transaksi {nb} (IS {len(isT)}, OOS {len(ooT)}); satu transaksi per hari tanpa tumpang-tindih waktu antar hari ⇒ transaksi independen secara waktu = {nb}; **OOS {len(ooT)} {"≥" if len(ooT)>=100 else "<"} 100 ⇒ {"memenuhi ambang jumlah" if len(ooT)>=100 else "TIDAK CUKUP DATA: eksploratori"}**.')
P('\nSensitivitas biaya (semua sampel):\n\n' + HEAD)
for c, n in zip(COST, CN): P(row(f'{n} ({c}) semua', trs, c))
P(row('bruto (tanpa biaya)', trs, 0))
P('\nIS vs OOS:\n\n' + HEAD)
for c, n in zip(COST, CN):
    P(row(f'{n} IS', isT, c)); P(row(f'{n} OOS', ooT, c))
cm = stat(trs, 0.5)
P(f"\n- CM: rata-rata profit {cm['aw']:.2f} poin, rata-rata loss {cm['al']:.2f} poin ⇒ R/R realisasi {abs(cm['aw']/cm['al']):.2f}; PF {cm['pf']:.2f}; MaxDD {cm['mdd']:.1f} poin (satuan harga XAUUSD; jangan dibandingkan dengan BTC).")
wl = wilson(int((cm['p'] > 0).sum()), cm['n'])
P(f"- Win rate CM {100*cm['wr']:.1f}% (Wilson 95% [{100*wl[0]:.1f}; {100*wl[1]:.1f}]).")
# distribusi hari / bulan
P('\nDistribusi per hari (WITA) dan bulan (CM, poin/trade; sampel kecil ⇒ deskriptif):\n\n| kelompok | n | win rate | expectancy poin | jumlah poin |\n|---|---|---|---|---|')
nm = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat']
for wd in range(5):
    g = [t['gross'] - 0.5 for t in trs if t['date'].weekday() == wd]
    if g: P(f'| {nm[wd]} | {len(g)} | {100*np.mean(np.array(g)>0):.1f}% | {np.mean(g):.3f} | {sum(g):.1f} |')
mo = collections.defaultdict(list)
for t in trs: mo[t['date'].strftime('%Y-%m')].append(t['gross'] - 0.5)
for k in sorted(mo):
    g = mo[k]; P(f'| {k} | {len(g)} | {100*np.mean(np.array(g)>0):.1f}% | {np.mean(g):.3f} | {sum(g):.1f} |')
bs = [t['gross'] - 0.5 for t in trs if t['dir'] == 1]; ssl = [t['gross'] - 0.5 for t in trs if t['dir'] == -1]
P(f'\nBUY: n={len(bs)} exp={np.mean(bs):.3f}; SELL: n={len(ssl)} exp={np.mean(ssl):.3f} (CM; ambigu dihitung BUY sebagai label, rugi 1R).')

# ---- alternatif exit (terpisah)
P('\n## 5. Alternatif exit — analisis TERPISAH (bukan pilihan; tidak ada pemilihan dari OOS). CM.')
P(HEAD)
alts = [('SL range + exit 15:55 UTC (PRIMER)', 36, 16, None), ('alt batas waktu 20:00 UTC', 36, 20, None), ('TP 1R (R=lebar range) + SL + exit 15:55', 36, 16, 1.0), ('TP 2R + SL + exit 15:55', 36, 16, 2.0)]
altres = {}
for lab, ob, co, k in alts:
    _, _, tr2, _ = run(ob, co, ex_k=k)
    altres[lab] = tr2
    P(row(lab + ' · semua', tr2, 0.5)); P(row(lab + ' · IS', [t for t in tr2 if not t['oos']], 0.5)); P(row(lab + ' · OOS', [t for t in tr2 if t['oos']], 0.5))
P('\n(Catatan: untuk TP, SL didahulukan bila SL dan TP tersentuh dalam candle yang sama (konservatif).)')

# ---- ORB 15 menit
P('\n## 6. Perbandingan dengan ORB 15 menit')
P('Tiga pembanding, dengan keterbatasan masing-masing:')
_, v15, tr15, inf15 = run(3, 16)
P('\n**(a) Kontrol aturan identik (baru; bukan mengubah baseline lama):** ORB 15 menit pada sesi 09:00 WITA yang sama (range 09:00–09:15 WITA = 3 candle), aturan eksekusi persis sama dengan ORB 3 jam (stop di batas range, SL di batas lawan, exit 15:55 UTC, biaya sama). Periode data sama.\n\n' + HEAD)
w15 = np.array([i['width'] for i in inf15]); op15 = np.array([i['s'].O for i in inf15])
for lab, T in (('ORB 3 jam', trs), ('ORB 15 menit (kontrol, aturan identik)', tr15)):
    for c, n in zip(COST, CN): P(row(f'{lab} {n}', T, c))
P(f'\n- Lebar range 15 menit: rata-rata {w15.mean():.2f} poin ({(w15/op15*100).mean():.3f}% Open), median {np.median(w15):.2f}; sesi valid {len(v15)}; transaksi {len(tr15)} ({100*len(tr15)/len(v15):.0f}%); IS {sum(not t["oos"] for t in tr15)}/OOS {sum(t["oos"] for t in tr15)}. Rasio biaya CM terhadap lebar (median): 3 jam {0.5/np.median(w)*100:.2f}% vs 15 menit {0.5/np.median(w15)*100:.2f}%.')
# berpasangan per hari (hari dengan transaksi di keduanya), % Open
m3 = {t['date']: t for t in trs}; m15 = {t['date']: t for t in tr15}
common = sorted(set(m3) & set(m15))
d = np.array([(m3[x]['gross'] - 0.5) / m3[x]['open'] * 100 - (m15[x]['gross'] - 0.5) / m15[x]['open'] * 100 for x in common])
wk = [m3[x]['t_in'] // 604800 for x in common]; ci = boot_ci(d, wk, reps=4000)
P(f'- Selisih berpasangan (3 jam − 15 menit), hari yang bertransaksi di keduanya (n={len(common)}), CM, % Open per transaksi: {d.mean():.4f}% [boot 95% {ci[0]:.4f}; {ci[1]:.4f}] {"(CI mencakup 0 ⇒ tidak ada selisih terukur)" if ci[0] <= 0 <= ci[1] else "(CI tidak mencakup 0)"}. Catatan: hari bertransaksi berbeda antar-metode, sehingga sampel berpasangan bias ke hari breakout cepat.')
P('\n**(b) Baseline 4b ORB 15 menit (A.ST.O15, XPS) — TIDAK sebanding penuh**, hanya rujukan (CM, semua sampel; dari laporan 4b/4c):')
P('| baseline 4b | sesi | n | win rate | expectancy poin | expectancy %Open | PF |\n|---|---|---|---|---|---|---|\n| A.XLO.O15.ST.XPS | London 08:00–16:30 | 236 | 50,4% | +5,233 | +0,1155% | 1,40 |\n| A.XNY.O15.ST.XPS | NY 09:30–16:00 | 188 | 45,2% | +1,83 | +0,0336% | 1,16 |')
P('- Ketidaksebandingan: sesi berbeda (Asia 09:00 WITA vs London/NY), trigger = High/Low OR + Stretch (jarak 10-sesi) vs tepat di batas range, SL = trigger lawan (jarak Stretch) vs batas range, sehingga skala risiko dan frekuensi berbeda. Perbandingan yang adil hanya (a).')
P('\n**(c) Per risiko (R):** expectancy dalam R (lebar range): ORB 3 jam {:.3f}R vs ORB 15 menit kontrol {:.3f}R (CM).'.format(stat(trs, 0.5)['expR'], stat(tr15, 0.5)['expR']))


# ---- diagnostik prediktif (permutasi), tanpa SL: apakah arah breakout memprediksi pergerakan sampai cutoff?
P('\n## 6b. Diagnostik: apakah arah breakout memprediksi pergerakan harga sampai cutoff? (tanpa SL; uji permutasi 20.000×)')
rng = np.random.default_rng(20261219)
smap = {x.date: x for x in v}
def pred(T, lab):
    d = []; r = []; oo = []
    for t in T:
        if t['amb']: continue
        x = smap[t['date']]; j = np.where(~np.isnan(x.c))[0][-1]
        d.append(t['dir']); r.append(x.c[j] - t['entry']); oo.append(t['oos'])
    d = np.array(d, float); r = np.array(r); oo = np.array(oo)
    def pp(dd, rr):
        obs = (dd * rr).mean(); c = 0
        for _ in range(20000):
            if abs((rng.permutation(dd) * rr).mean()) >= abs(obs) - 1e-12: c += 1
        return (c + 1) / 20001
    P(f'- {lab}: n={len(d)}; rata-rata d·(close cutoff − harga isi) = {(d*r).mean():.2f} poin; hit {100*((d*r)>0).mean():.1f}%; p-permutasi = {pp(d, r):.4f}; IS: rata2 {(d*r)[~oo].mean():.2f} (p={pp(d[~oo], r[~oo]):.3f}); OOS: rata2 {(d*r)[oo].mean():.2f} (p={pp(d[oo], r[oo]):.3f})')
pred(trs, 'ORB 3 jam'); pred(tr15, 'ORB 15 menit (kontrol)')
P('- Interpretasi: p kecil berarti arah breakout pertama berkaitan dengan kelanjutan sampai cutoff (momentum intrahari) — ini diagnostik terpisah dari PnL SL/exit dan tidak dikoreksi multiplisitas.')

# ---- grafik
fig, ax = plt.subplots(1, 2, figsize=(15, 5.5))
s3 = stat(trs, 0.5); s15 = stat(tr15, 0.5)
ni = len(isT)
ax[0].plot(s3['cum'], label='ORB 3 jam (CM)'); ax[0].plot(s15['cum'], label='ORB 15 menit kontrol (CM)', alpha=.8)
ax[0].axhline(0, color='#999', lw=.7); ax[0].axvline(ni, color='r', ls=':', label='batas IS/OOS (3 jam)'); ax[0].set_title('Equity kumulatif (poin XAUUSD, neto)'); ax[0].legend(); ax[0].set_xlabel('transaksi urut waktu')
for k, T in altres.items(): ax[1].plot(stat(T, 0.5)['cum'], label=k[:34])
ax[1].axhline(0, color='#999', lw=.7); ax[1].set_title('Alternatif exit (terpisah; CM)'); ax[1].legend(fontsize=7)
plt.tight_layout(); plt.savefig('/tmp/orb3h_equity.png', dpi=90)

P('\n## 7. Keterbatasan dan risiko bias')
for x in ['Video sumber tidak tersedia ⇒ buffer, TP, batas waktu, pembatalan tidak dapat diverifikasi; semua = asumsi.',
 'Data Deriv API (bukan MT5), eksekusi bar-based (urutan intrabar tidak diketahui), biaya asumsi, komisi/swap/slippage nyata tidak dimodelkan.',
 'Satu tahun data, satu rezim; sesi Asia/WITA; OOS kecil ⇒ daya statistik rendah; bootstrap blok-minggu.',
 'Libur/hari tipis dan penutupan awal XAU menyebabkan sesi tidak valid (dibuang, dilaporkan).',
 'Perbandingan dengan baseline 4b tidak apple-to-apple; hanya kontrol (a) yang sebanding. Total profit lebih besar tidak dipakai sebagai alasan memilih.',
 'Jumlah analisis tambahan (exit alternatif, per hari/bulan) bersifat deskriptif; tidak dikoreksi multiplisitas dan tidak boleh dipakai untuk memilih parameter.']:
    P('- ' + x)
open('/tmp/orb3h_body.md', 'w').write('\n'.join(OUT))
