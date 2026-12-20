import sys,gzip,collections
sys.path.insert(0,'docs/amd/parity')  # jalankan dari akar repo
import amd_proto as q
P=q.P
def load(k):
    return [(int(l.split(',')[0])//60,)+tuple(float(x) for x in l.split(',')[1:]) for l in gzip.open(f'test/amd_parity_data/{k}.csv.gz','rt')]
def funnel(d,dur):
    q.DUR=dur; n=len(d); c=collections.Counter()
    ok_contig_idx=0
    widths=[]
    for i in range(n):
        s=i-P.minBars+1; b0=s-P.baseBars
        c['total']+=1
        if s<0 or b0<1: c['f0_warmup']+=1; continue
        if not q.contiguous(d,b0-1,i): c['f1_gap']+=1; continue
        c['pass_contig']+=1
        a=q.atr(d,s-1)
        if not a>0: c['f2_atr0']+=1; continue
        hi=max(d[j][2] for j in range(s,i+1)); lo=min(d[j][3] for j in range(s,i+1)); w=hi-lo; wa=w/a
        widths.append(wa)
        if wa<P.widthAtrMin: c['f3_width_lt_min']+=1; continue
        if wa>P.widthAtrMax: c['f3_width_gt_max']+=1; continue
        c['pass_width']+=1
        if abs(d[i][4]-d[s][4])/w>P.driftMax: c['f4_drift']+=1; continue
        mid=(hi+lo)/2;cr=0;prev=None
        for j in range(s,i+1):
            up=d[j][4]>=mid
            if prev is not None and up!=prev: cr+=1
            prev=up
        if cr<P.minMidCross: c['f5_midcross']+=1; continue
        mw=sum(q.tr(d,j) for j in range(s,i+1))/P.minBars; mb=sum(q.tr(d,j) for j in range(b0,s))/P.baseBars
        if mb>0 and mw/mb>P.compression: c['f6_compression']+=1; continue
        c['pass_all']+=1
    import statistics
    return c,(statistics.median(widths) if widths else None, min(widths) if widths else None)
for k,dur in [('XAUUSD_M15',15),('XAUUSD_H1',60),('XAUUSD_H4',240),('BTCUSD_H1',60),('BTCUSD_H4',240)]:
    d=load(k); c,w=funnel(d,dur)
    # contiguous run lengths
    runs=[];r=1
    for i in range(1,len(d)):
        if d[i][0]-d[i-1][0]==dur: r+=1
        else: runs.append(r); r=1
    runs.append(r)
    need=P.minBars+P.baseBars+1
    print(k,len(d),dict(c),'widthATR median/min',w,'runs',len(runs),'longest',max(runs),'runs>=need(%d):'%need,sum(1 for x in runs if x>=need),'candles in those:',sum(x for x in runs if x>=need))
