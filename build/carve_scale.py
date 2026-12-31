"""HOW STEEP REAL GROUND IS, AT EVERY SIZE, AND HOW STEEP OURS IS (3.35). README 5.30.

    python carve_scale.py --fetch                   # Copernicus GLO-90 heights of six ranges into build/cache/dem (220 MB)
    python carve_scale.py [honshu smsur ...]        # our carving of the same places beside them

Prints, for each range, the slope held in each octave of ridge spacing (1.2 to
78 km) as ours over the real one: 1.0 is to scale. carve.js's table P was fitted
until these stood near 1. Needs numpy, scipy, pillow, rasterio and node.
Contains modified Copernicus data: (c) DLR e.V. 2010-2014 and (c) Airbus Defence
and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA.
"""
import os,sys,json,math,glob,subprocess
HERE=os.path.dirname(os.path.abspath(__file__)); C=os.path.join(HERE,'cache'); DEM=os.path.join(C,'dem'); F=os.path.join(HERE,'..','docs','fields')
os.environ.update(GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR')
import numpy as np
N=320
PL={'honshu':(138.5,36.3),'smsur':(-101.5,18.3),'luzon':(121.3,17.2),'baja':(-114.5,30.3),'andes':(-74.8,-12.5),'appal':(-80.5,38.0)}
def fetch():
    import urllib.request
    os.makedirs(DEM,exist_ok=True)
    for lon,lat in PL.values():
        for la in range(math.floor(lat)-1,math.floor(lat)+2):
            for lo in range(math.floor(lon)-1,math.floor(lon)+2):
                n=f"Copernicus_DSM_COG_30_{'N' if la>=0 else 'S'}{abs(la):02d}_00_{'E' if lo>=0 else 'W'}{abs(lo):03d}_00_DEM"; p=os.path.join(DEM,n+'.tif')
                if os.path.exists(p): continue
                try: urllib.request.urlretrieve(f'https://copernicus-dem-90m.s3.eu-central-1.amazonaws.com/{n}/{n}.tif',p)
                except Exception as e: print(n,e)       # open sea has no tile
def field():
    from PIL import Image
    from scipy.ndimage import gaussian_filter
    try: import pillow_avif  # noqa: F401
    except ImportError: pass
    e=np.asarray(Image.open(os.path.join(F,'phan_0000_e.avif')).convert('RGB'))[...,0]/255.; d=e*2-1; z=(np.sign(d)*d*d*8000).astype('f4')
    g=gaussian_filter(z,0.8,mode=('nearest','wrap')); q=2*np.abs(d)*16000/255; z2=np.where(np.abs(g-z)<q,g,z); z2=np.where((z>0)!=(z2>0),z,z2)
    r=np.asarray(Image.open(os.path.join(F,'phan_0000_r.webp')).convert('RGB').resize((4096,2048),Image.BILINEAR))[...,0]/255.
    os.makedirs(os.path.join(C,'scale'),exist_ok=True); p=os.path.join(C,'scale','f'); z2[::-1].astype('f4').tofile(p+'.z'); np.clip(r[::-1]*1.3,0,1.3).astype('f4').tofile(p+'.r'); return p
JS=r"""
const fs=require('fs'); const [,,f,lon,lat,out,cf]=process.argv; const C=require(cf);
const Z=new Float32Array(fs.readFileSync(f+'.z').buffer.slice(0)), R=new Float32Array(fs.readFileSync(f+'.r').buffer.slice(0)), W=4096,H=2048;
const smp=(A,u,v)=>{ let x=((u%1+1)%1)*W-0.5,y=Math.min(H-1.01,Math.max(0,v*H-0.5)); const i=Math.floor(x),j=Math.floor(y),f=x-i,g=y-j,a=(i+W)%W,b=(i+1)%W; return (A[j*W+a]*(1-f)+A[j*W+b]*f)*(1-g)+(A[(j+1)*W+a]*(1-f)+A[(j+1)*W+b]*f)*g; };
const h3=(x,y,z)=>{ let h=Math.imul(x,374761393)+Math.imul(y,668265263)+Math.imul(z,1274126177)|0; h=Math.imul(h^(h>>>13),1103515245); h^=h>>>16; return (h>>>0)/4294967296; };
const vn=(x,y,z)=>{ const i=Math.floor(x),j=Math.floor(y),k=Math.floor(z); let a=x-i,b=y-j,c=z-k; a=a*a*(3-2*a);b=b*b*(3-2*b);c=c*c*(3-2*c); let s=0; for(let q=0;q<8;q++){const p=q&1,r=(q>>1)&1,t=q>>2; s+=h3(i+p,j+r,k+t)*(p?a:1-a)*(r?b:1-b)*(t?c:1-c);} return s; };
const ss=(a,b,x)=>{x=Math.min(1,Math.max(0,(x-a)/(b-a)));return x*x*(3-2*x);};
function inputs(L,r,c){ const N=C.N,NN=N*N,w=C.tileWin(L,r,c),km=C.cellKm(L),a=new Float32Array(NN*8);
  for(let y=0;y<N;y++)for(let x=0;x<N;x++){ const i=(y*N+x)*4,u=w.u+(x+0.5)/N*w.du,v=w.v+(y+0.5)/N*w.dv,la=(v-0.5)*Math.PI,lo=u*2*Math.PI,cl=Math.cos(la),ku=1/(40030*Math.max(cl,.05)),kv=1/20015;
    const d=[-cl*Math.cos(lo),Math.sin(la),cl*Math.sin(lo)], n3=(f,o)=>vn(d[0]*f+o,d[1]*f+o,d[2]*f+o)-0.5;
    const z0=smp(Z,u,v), k=ss(20,160,z0), wx=(n3(170,2)*9+n3(430,7)*4.5)*k*ku, wy=(n3(170,41)*9+n3(430,61)*4.5)*k*kv, z=smp(Z,u+wx,v+wy);
    const e=smp(Z,u+31*ku,v)-smp(Z,u-31*ku,v), nn=smp(Z,u,v+31*kv)-smp(Z,u,v-31*kv);
    let mac=0; for(const [p,q] of [[1,0],[-1,0],[0,1],[0,-1]])mac+=Math.max(smp(Z,u+p*150*ku,v+q*150*kv),0)/4;
    let n=0,am=1,f=1/48; const m=6371/km; for(let q=0;q<5;q++){ n+=(vn(d[0]*m*f+q*7.3+200,d[1]*m*f+q*3.1+200,d[2]*m*f+q*5.5+200)-0.5)*am; f*=2; am*=0.56; }
    a[i]=z0<0?Math.min(z,-1):Math.max(z,0.5); a[i+1]=0.5; a[i+2]=smp(R,u,v); a[i+3]=0; const b=NN*4+i; a[b]=99;a[b+1]=0;a[b+2]=Math.max(Math.hypot(e,nn)/62000*60000,z-mac);a[b+3]=n; }
  return a; }
const u=((+lon+180)/360), v=(+lat+90)/180; let par=null,o; for(let L=1;L<=4;L++){ const r=Math.floor(v*C.rows(L)), c=Math.floor(u*C.cols(L,r)); o=C.carve(L,r,c,inputs(L,r,c),par); par={d:o.d,A:o.A,rec:o.rec,z:o.z,lr:o.lr,x:o.x};
  if(L===4){ fs.writeFileSync(out+'.bin',Buffer.from(o.z.buffer)); fs.writeFileSync(out+'.json',JSON.stringify({w:C.tileWin(L,r,c),km:C.cellKm(L),wx:o.wx[C.N>>1]})); } }
"""
def real(w):
    import rasterio
    from rasterio.warp import reproject,Resampling
    lon0,lat0=w['u']*360-180,w['v']*180-90; tr=rasterio.transform.from_origin(lon0,lat0+w['dv']*180,w['du']*360/N,w['dv']*180/N); out=np.full((N,N),np.nan,'f4')
    for f in glob.glob(os.path.join(DEM,'*.tif')):
        with rasterio.open(f) as d:
            b=d.bounds
            if b.right<lon0 or b.left>lon0+w['du']*360 or b.top<lat0 or b.bottom>lat0+w['dv']*180: continue
            t=np.full((N,N),np.nan,'f4'); reproject(rasterio.band(d,1),t,dst_transform=tr,dst_crs='EPSG:4326',resampling=Resampling.average,dst_nodata=np.nan); k=~np.isnan(t); out[k]=t[k]
    return np.nan_to_num(out[::-1])
def slopes(z,km,wx,n=6):
    z=np.maximum(z[32:288,32:288],0); w=np.outer(np.hanning(256),np.hanning(256)); land=z>1; f=land*w; z=(z-(z*f).sum()/f.sum())*w
    k=np.hypot(np.fft.fftfreq(256,km*wx)[None],np.fft.fftfreq(256,km)[:,None]); P=np.abs(np.fft.fft2(z))**2/256**2/(w*w*land).sum()
    return np.array([np.sqrt((P[s]*(2*np.pi*k[s]/1000)**2).sum()) for i in range(n) for s in [(k>1/(2*km*2**(i+1)))&(k<=1/(2*km*2**i))]])
def main():
    p=field(); js=os.path.join(C,'scale','run.js'); open(js,'w').write(JS); tags=[a for a in sys.argv[1:] if a in PL] or list(PL)
    run=[subprocess.Popen(['node',js,p,str(PL[t][0]),str(PL[t][1]),os.path.join(C,'scale',t),os.path.join(HERE,'..','web','carve.js')]) for t in tags]
    if any(r.wait() for r in run): sys.exit('carving failed')
    for t in tags:
        m=json.load(open(os.path.join(C,'scale',t+'.json'))); Z=np.fromfile(os.path.join(C,'scale',t+'.bin'),'f4').reshape(N,N); R=real(m['w'])
        print(f'{t:8s} ours/real by ridge spacing, from {2*m["km"]:.1f} km doubling:',(slopes(Z,m['km'],m['wx'])/slopes(R,m['km'],m['wx'])).round(2))
if __name__=='__main__': fetch() if '--fetch' in sys.argv else main()
