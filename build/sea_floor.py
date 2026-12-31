"""THE REAL SEA FLOOR (3.42), from the GEBCO 2024 grid (public domain). README 5.38.

    python sea_floor.py --fetch     # the one-minute overview of the grid into build/cache/gebco
    python sea_floor.py             # web/imagery/floor_e.webp, floor_n.webp: how the floor slopes to the east and to the north
    python sea_floor.py --fine      # web/floor/: the same at one minute, in 128 sheets that the page asks for as it comes near
    python sea_floor.py --lib       # web/imagery/floorlib.webp: pieces of real floor by kind, for crust that is gone

The two maps are 8192 x 4096 (4.9 km), row 0 the north pole, grey, the slope in
metres a kilometre as 128 + 127 * sign(s) * sqrt(|s| / 160), after everything
wider than about 60 km has been taken out: the globe's own height maps hold that.
Needs numpy, scipy, pillow; --fetch and --lib also rasterio.
"""
import os,sys,math,json,hashlib
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter1d as G1, gaussian_filter as G, zoom
Image.MAX_IMAGE_PIXELS=None
HERE=os.path.dirname(os.path.abspath(__file__)); RAW=os.path.join(HERE,'cache','gebco'); OUT=os.path.join(HERE,'..','web','imagery')
URL='/vsicurl/https://s3.us-west-2.amazonaws.com/us-west-2.opendata.source.coop/alexgleith/gebco-2024/GEBCO_2024.tif'
SMAX=160.0; W,H=8192,4096
def code(s): return np.clip(np.round(128+127*np.sign(s)*np.sqrt(np.abs(s)/SMAX)),1,255).astype('u1')
def fetch():
    import rasterio
    from rasterio.windows import Window
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(RAW,exist_ok=True); a=np.zeros((10800,21600),'i2')
    def one(q):
        i,j=q
        with rasterio.open(URL,overview_level=1) as d: a[j*2700:(j+1)*2700,i*2700:(i+1)*2700]=d.read(1,window=Window(i*2700,j*2700,2700,2700))
    with ThreadPoolExecutor(16) as ex: list(ex.map(one,[(i,j) for j in range(4) for i in range(8)]))
    np.save(os.path.join(RAW,'g1m.npy'),a)
def smooth_km(a,km,kmpx):      # a bell of km either way, widened toward the poles
    b=G1(a,km/kmpx,axis=0,mode='nearest'); n=a.shape[0]; o=np.empty_like(b); lat=(np.arange(n)+.5)/n*np.pi; c=np.sin(lat)
    e=np.round(np.log(np.maximum(c,0.02))/np.log(0.9)).astype(int)
    for k in np.unique(e):
        r=e==k; o[r]=G1(b[r],km/kmpx/0.9**k,axis=1,mode='wrap',truncate=3)
    return o
def maps():
    a=np.load(os.path.join(RAW,'g1m.npy')).astype('f4'); a=np.minimum(a,60.0)              # the coast's own hills do not count
    # to 8192 x 4096 by area
    def area(x,n,ax):
        m=x.shape[ax]; c=np.concatenate([np.zeros_like(np.take(x,[0],ax)),np.cumsum(x,ax,dtype='f8')],ax); p=np.linspace(0,m,n+1); i=np.minimum(p.astype(int),m-1); f=p-i
        sh=[1,1]; sh[ax]=-1; q=np.take(c,i,ax)*(1-f.reshape(sh))+np.take(c,i+1,ax)*f.reshape(sh); return (np.diff(q,axis=ax)/(m/n)).astype('f4')
    z=area(area(a,H,0),W,1); km=20015.09/H; z-=smooth_km(z,22.0,km)
    lat=np.pi/2-(np.arange(H)+.5)/H*np.pi; dx=np.maximum(np.cos(lat),0.03)[:,None]*40030.17/W
    se=(np.roll(z,-1,1)-np.roll(z,1,1))/(2*dx); sn=-np.gradient(z,axis=0)/km
    # land: nothing, fading in from the shore
    zz=area(area(np.load(os.path.join(RAW,'g1m.npy')).astype('f4'),H,0),W,1); k=np.clip(-zz/40.0,0,1); se*=k; sn*=k
    print('slope m/km pct',np.percentile(np.hypot(se,sn)[zz<-200],[50,90,99,99.9]).round(1))
    for n,s in (('floor_e',se),('floor_n',sn)):
        p=os.path.join(OUT,n+'.webp'); Image.fromarray(code(s)).save(p,quality=int(os.environ.get('Q','60')),method=4); print(n,os.path.getsize(p)//1024,'KB')
# pieces 307 km wide at 0.6 km: name:(lon,lat,azimuth of +x). The first four rows have x across the spreading ridge,
# the next two out to sea across a trench, the last out to sea across a shelf edge.
PIECES={'mar26w':(-46.5,25.5,285),'mar30e':(-40,30.5,105),'mar_s':(-11,-25,80),'swir':(58,-31,0),
'epr10':(-105.5,9,260),'epr20s':(-116,-19,280),'ccz':(-117,13.5,260),'ccz2':(-126,12,260),
'npac':(155,24,300),'wpac':(158,17,300),'magel':(153,18,300),'hawaii':(-160,24,300),
'plain_b':(88,6,180),'plain_a':(-68,28,120),'plain_ar':(-48,-42,120),'plain_i':(-15.5,47.5,90),
'nankai':(134.6,32.2,155),'casc':(-125.6,44.8,268),'makran':(61.5,24.3,180),'hiku':(178.6,-40.6,125),
'java':(107,-9.2,195),'sumat':(95.2,2.6,230),'chile':(-73.9,-35.5,280),'aleut':(-168,51.9,170),
'useast':(-72.8,38.4,150),'biscay':(-8.3,47.3,215),'eaus':(153.6,-32.5,105),'saus':(136.5,-37,190)}
# where the folds end against the deep floor, as a share of the width, at the top, the middle and the bottom
FRONT={'nankai':(.46,.50,.52),'casc':(.445,.445,.46),'makran':(.50,.50,.50),'hiku':(.25,.40,.35),'java':(.625,.60,.54),'sumat':(.40,.52,.75),'chile':(.54,.50,.42),'aleut':(.45,.50,.56)}
LN,LKM,LCOL=512,307.2,4
def piece(nm):
    import rasterio
    from rasterio.windows import Window
    from scipy.ndimage import map_coordinates
    p=os.path.join(RAW,'p_'+nm+'.npy')
    if os.path.exists(p): return np.load(p)
    lo,la,az=PIECES[nm]; a=math.radians(az); x=(np.arange(LN)+.5)/LN*LKM-LKM/2; X,Y=np.meshgrid(x,-x)
    e=X*math.sin(a)-Y*math.cos(a); n=X*math.cos(a)+Y*math.sin(a); l0=math.radians(la); r=np.hypot(e,n)/6371; th=np.arctan2(e,n)
    lat=np.arcsin(np.sin(l0)*np.cos(r)+np.cos(l0)*np.sin(r)*np.cos(th)); lon=math.radians(lo)+np.arctan2(np.sin(th)*np.sin(r)*np.cos(l0),np.cos(r)-np.sin(l0)*np.sin(lat))
    c=((np.degrees(lon)+180)%360)*240-.5; q=(90-np.degrees(lat))*240-.5
    if c.max()-c.min()>40000: c=np.where(c<43200,c+86400,c)
    c0,r0=int(c.min())-3,int(q.min())-3; w,h=int(c.max())+4-c0,int(q.max())+4-r0
    with rasterio.open(URL) as d:
        if c0+w<=86400: z=d.read(1,window=Window(c0,r0,w,h)).astype('f4')
        else: k=max(86400-c0,0); z=np.concatenate([d.read(1,window=Window(c0,r0,k,h)),d.read(1,window=Window(max(c0-86400,0),r0,w-k,h))],1).astype('f4')
    z=map_coordinates(z,[q-r0,c-c0],order=1); os.makedirs(RAW,exist_ok=True); np.save(p,z); return z
def lib():
    from concurrent.futures import ThreadPoolExecutor
    from scipy.ndimage import uniform_filter1d as U1
    with ThreadPoolExecutor(14) as ex: list(ex.map(piece,PIECES))
    names=list(PIECES); R=len(names)//LCOL; out=np.zeros((R*LN,2*LCOL*LN),'u1'); px=LKM/LN
    for i,nm in enumerate(names):
        r,c=divmod(i,LCOL); z=np.minimum(piece(nm),40.0); y=np.arange(LN)/(LN-1)
        if r>=4:              # rows slid sideways until the front, or the shelf edge, stands at one x: 60% of the width for a trench, 30% for a shelf edge
            if nm in FRONT: f=np.interp(y,(0,.5,1),FRONT[nm])*LN; at=.60*LN
            else: f=np.array([np.argmax(row<-260) for row in G(z,3)],'f4'); f=U1(f,61,mode='nearest'); at=.30*LN
            z=np.stack([np.interp(np.arange(LN)+f[j]-at,np.arange(LN),z[j]) for j in range(LN)]); z=z-G1(z.mean(0),12/px)[None]*1.0
        z=z-G(z,22/px,mode='nearest'); sx=np.gradient(z,axis=1)/px; sy=-np.gradient(z,axis=0)/px
        out[r*LN:(r+1)*LN,c*LN:(c+1)*LN]=code(sx); out[r*LN:(r+1)*LN,(LCOL+c)*LN:(LCOL+c+1)*LN]=code(sy)
        print(nm,'rms slope m/km',round(float(np.sqrt((sx**2+sy**2).mean())),1))
    p=os.path.join(OUT,'floorlib.webp'); Image.fromarray(out).save(p,quality=66,method=6); print(out.shape,os.path.getsize(p)//1024,'KB')

FC,FR,FT,FA=16,8,1350,5          # the one-minute floor in 16 x 8 sheets, five cells of the neighbours round each
def fine():
    """web/floor/<row>_<col>.webp, row 0 at the north: the same slopes at one minute (1.85 km), east half and north half side by side."""
    from concurrent.futures import ThreadPoolExecutor
    a=np.load(os.path.join(RAW,'g1m.npy')).astype('f4'); z=np.minimum(a,60.0); n=z.shape[0]; km=20015.09/n
    # the wide shapes are taken out on every fourth cell
    lo=smooth_km(z.reshape(n//4,4,-1,4).mean((1,3)),22.0,km*4); f=os.path.join(OUT,'..','floor'); os.makedirs(f,exist_ok=True); names=[]
    lat=np.pi/2-(np.arange(n)+.5)/n*np.pi; W1=z.shape[1]
    def one(q):
        r,c=q; y=np.clip(np.arange(r*FT-FA-1,(r+1)*FT+FA+1),0,n-1); x=np.arange(c*FT-FA-1,(c+1)*FT+FA+1)%W1; w=z[np.ix_(y,x)]
        if a[np.ix_(y,x)].min()>-20: return None
        yy=(y+.5)/4-.5; xx=(np.arange(c*FT-FA-1,(c+1)*FT+FA+1)+.5)/4-.5; y0=np.clip(np.floor(yy).astype(int),0,n//4-2); x0=np.floor(xx).astype(int); fy=np.clip(yy-y0,0,1)[:,None]; fx=(xx-x0)[None]
        L=lambda dy,dx:lo[np.ix_(y0+dy,(x0+dx)%(W1//4))]
        w=w-((L(0,0)*(1-fx)+L(0,1)*fx)*(1-fy)+(L(1,0)*(1-fx)+L(1,1)*fx)*fy)
        dx=np.maximum(np.cos(lat[y]),0.03)[:,None]*40030.17/W1; k=np.clip(-a[np.ix_(y,x)]/40.0,0,1)
        se=np.gradient(w,axis=1)/dx*k; sn=-np.gradient(w,axis=0)/km*k; e=code(se[1:-1,1:-1]); m=code(sn[1:-1,1:-1])
        p=os.path.join(f,f'{r}_{c}.webp'); Image.fromarray(np.concatenate([e,m],1)).save(p,quality=int(os.environ.get('Q','55')),method=4); return f'{r}_{c}',os.path.getsize(p)
    with ThreadPoolExecutor(4) as ex: got=[g for g in ex.map(one,[(r,c) for r in range(FR) for c in range(FC)]) if g]
    json.dump(dict(cols=FC,rows=FR,cell=FT,apron=FA,credit='GEBCO Compilation Group (2024) GEBCO 2024 Grid, public domain',have=sorted(g[0] for g in got)),open(os.path.join(f,'index.json'),'w'))
    print(len(got),'sheets',round(sum(g[1] for g in got)/1e6,1),'MB')
if __name__=='__main__':
    if '--fetch' in sys.argv: fetch()
    if '--lib' in sys.argv: lib()
    elif '--fine' in sys.argv: fine()
    else: maps()
