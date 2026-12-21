import math
from dataclasses import dataclass, field

class P:
    minBars=20; widthAtrMin=1.5; widthAtrMax=6.0; touchTolAtr=0.15; minTouches=2; minTouchGap=3
    closeBufAtr=0.25; compression=1.0; baseBars=50; edgeStabilityAtr=0.5; sweepSlowMax=3
    driftMax=0.5; minMidCross=2; maxBars=200; developMaxBars=None

def atr(d,e):
    t=0;c=0
    for i in range(max(1,e-13),e+1):
        t+=max(d[i][2]-d[i][3],abs(d[i][2]-d[i-1][4]),abs(d[i][3]-d[i-1][4])); c+=1
    return 0 if c==0 else t/c
def tr(d,j): return max(d[j][2]-d[j][3],abs(d[j][2]-d[j-1][4]),abs(d[j][3]-d[j-1][4]))
# candle: (t_minutes,o,h,l,c)
DUR=5
def contiguous(d,a,b):
    return all(d[j][0]-d[j-1][0]==DUR for j in range(a+1,b+1))

@dataclass
class R:
    s:int; i0:int; hi:float; lo:float; atrRef:float; wAtr:float; comp:float; drift:float; mid:int
    status:str='developing'; tH:int=0; tL:int=0; lastH:int=-10**9; lastL:int=-10**9
    conf:int=None; end:int=None; reason:str=None; outS:int=0; outAt:int=None; probes:int=0; exp:int=0; breach:int=None

def count_touches(d,s,i,hi,lo,tol,gap):
    tH=tL=0;lH=lL=-10**9
    for j in range(s,i+1):
        if d[j][2]>=hi-tol and j-lH>=gap: tH+=1; lH=j
        if d[j][3]<=lo+tol and j-lL>=gap: tL+=1; lL=j
    return tH,tL,lH,lL

def replay(d,asOf=None,frm=0):
    n=len(d) if asOf is None else asOf+1
    active=None; ended=[]; cooldown=-1
    for i in range(n):
        if active is None:
            s=i-P.minBars+1
            b0=s-P.baseBars
            if s<frm or b0<1 or s<=cooldown: continue
            if not contiguous(d,b0-1,i): continue
            a=atr(d,s-1)
            if not a>0: continue
            hi=max(d[j][2] for j in range(s,i+1)); lo=min(d[j][3] for j in range(s,i+1))
            w=hi-lo; wa=w/a
            if wa<P.widthAtrMin or wa>P.widthAtrMax: continue
            if abs(d[i][4]-d[s][4])/w>P.driftMax: continue
            mid=(hi+lo)/2; cr=0; prev=None
            for j in range(s,i+1):
                up=d[j][4]>=mid
                if prev is not None and up!=prev: cr+=1
                prev=up
            if cr<P.minMidCross: continue
            mw=sum(tr(d,j) for j in range(s,i+1))/P.minBars
            mb=sum(tr(d,j) for j in range(b0,s))/P.baseBars
            if not mb>0: continue
            comp=mw/mb
            if comp>P.compression: continue
            r=R(s,i,hi,lo,a,wa,comp,abs(d[i][4]-d[s][4])/w,cr)
            r.tH,r.tL,r.lastH,r.lastL=count_touches(d,s,i,hi,lo,P.touchTolAtr*a,P.minTouchGap)
            if r.tH>=P.minTouches and r.tL>=P.minTouches: r.status='confirmed'; r.conf=i
            active=r
            continue
        r=active
        if d[i][0]-d[i-1][0]!=DUR:
            r.status='invalidated'; r.end=i; r.reason='gap'; ended.append(r); active=None; cooldown=i; continue
        a=r.atrRef; buf=P.closeBufAtr*a; tol=P.touchTolAtr*a; ex=P.edgeStabilityAtr*a
        c=d[i][4]
        out=1 if c>r.hi+buf else (-1 if c<r.lo-buf else 0)
        if out!=0:
            if r.outS!=out: r.outS=out; r.outAt=i
            if i-r.outAt>=P.sweepSlowMax:
                r.status='invalidated'; r.end=i; r.reason='breakout'; r.breach=r.outAt; ended.append(r); active=None; cooldown=r.outAt; continue
        else:
            if r.outS!=0: r.probes+=1
            r.outS=0; r.outAt=None
            # wick beyond edges
            if d[i][2]>r.hi:
                if r.status=='developing' and d[i][2]-r.hi<=ex: r.hi=d[i][2]; r.exp+=1
                else: r.probes+=1
            if d[i][3]<r.lo:
                if r.status=='developing' and r.lo-d[i][3]<=ex: r.lo=d[i][3]; r.exp+=1
                else: r.probes+=1
            if (r.hi-r.lo)>P.widthAtrMax*a:
                r.status='invalidated'; r.end=i; r.reason='width'; ended.append(r); active=None; cooldown=i; continue
        if d[i][2]>=r.hi-tol and d[i][4]<=r.hi and i-r.lastH>=P.minTouchGap: r.tH+=1; r.lastH=i
        if d[i][3]<=r.lo+tol and d[i][4]>=r.lo and i-r.lastL>=P.minTouchGap: r.tL+=1; r.lastL=i
        if r.status=='developing' and r.tH>=P.minTouches and r.tL>=P.minTouches: r.status='confirmed'; r.conf=i
        if P.developMaxBars is not None and r.status=='developing' and i-r.i0>=P.developMaxBars:
            r.status='invalidated'; r.end=i; r.reason='unconfirmed'; ended.append(r); active=None; cooldown=i; continue
        if i-r.s+1>P.maxBars:
            r.status='invalidated'; r.end=i; r.reason='stale'; ended.append(r); active=None; cooldown=i
    return active,ended

# ---------- fixtures
class Lcg:
    def __init__(s,x): s.x=x
    def r(s):
        s.x=(s.x*1103515245+12345)&0x7fffffff; return s.x/2147483648.0
def mk(tl,o,c,wu,wd): return (tl,o,max(o,c)+wu,min(o,c)-wd,c)
def pre(n,start=0,price=1000.0,vol=3.0,seed=7):
    g=Lcg(seed); out=[]; p=price
    for k in range(n):
        step=(g.r()-0.5)*2*vol; c=p+step
        out.append(mk((start+k)*DUR,p,c,g.r()*vol*0.5,g.r()*vol*0.5)); p=c
    return out
def ranging(prev,n,half=4.5,period=12,wick=0.3,seed=11):
    # sine oscillation around last close
    g=Lcg(seed); mid=prev[-1][4]; out=[]; t0=prev[-1][0]//DUR+1
    p=mid
    for k in range(n):
        c=mid+half*math.sin(2*math.pi*(k+1)/period)
        out.append(mk((t0+k)*DUR,p,c,g.r()*wick,g.r()*wick)); p=c
    return out
if __name__=='__main__':
    f=pre(80); print('atr pre',atr(f,79),sum(tr(f,j) for j in range(30,80))/50)
    f2=f+ranging(f,60)
    a,e=replay(f2)
    print('F1',a,[ (x.s,x.reason) for x in e])
