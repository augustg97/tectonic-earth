"""REAL GROUND (3.32): thirty-six pieces of bare and planted land, 256 km wide,
from ESA WorldCover's Sentinel-2 composite of 2021 (10 m, read at 160 m from the
files' own overviews and averaged down). README 5.27.

    python ground_atlas.py --fetch     # reads the pieces (about 0.4 GB over the network) into build/cache/ground
    python ground_atlas.py             # web/imagery/ground.webp and ground.json from them

Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover
consortium, CC BY 4.0. Needs numpy, scipy, pillow; --fetch also rasterio.
"""
import os,sys,math,time,json,hashlib
os.environ.update(GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR',CPL_VSIL_CURL_ALLOWED_EXTENSIONS='.tif',GDAL_HTTP_TIMEOUT='40',GDAL_HTTP_MAX_RETRY='3',GDAL_HTTP_RETRY_DELAY='1')
import numpy as np
HERE=os.path.dirname(os.path.abspath(__file__)); RAW=os.path.join(HERE,'cache','ground'); OUT=os.path.join(HERE,'..','web','imagery')
PL={ # name:(lon,lat)
'sand_rub':(51,20),'sand_erg':(7.5,31),'sand_takla':(83,39),'sand_namib':(15.3,-24.6),'sand_simpson':(137.5,-24.5),'sand_badain':(102.3,40),
'rock_tassili':(8,25.5),'rock_tibesti':(17.5,20.7),'rock_hoggar':(6,23),'lime_egypt':(29.8,26.5),'rock_redsea':(33.6,25.3),'ham_hamra':(12,29.5),'bas_harrat':(39.8,25),'pla_hadra':(49,16.3),'rock_oman':(57,22),'lut':(58.5,30.5),'kavir':(54.5,34.7),'fold_zagros':(53,28.5),'fold_makran':(64,27),
'cold_gobi':(103,43.5),'cold_qaidam':(93.5,37.5),'cold_tibet':(87,33),'cold_alti':(-67.5,-20.5),'cold_atacama':(-69,-24.5),'cold_patag':(-69.5,-47),'cold_pamir':(73,38),
'us_plateau':(-110.5,37.8),'us_basin':(-116.5,39),'us_sonora':(-114.3,33.4),
'aus_pilbara':(118.5,-22.5),'aus_victoria':(129,-28.5),'aus_channel':(141,-26),'aus_nullarbor':(128.5,-30.7),'aus_kimber':(127,-17),
'semi_sahel':(5,15),'semi_kala':(22,-24),'semi_karoo':(22.5,-31.5),'semi_damara':(14.8,-20.5),'semi_somali':(47.2,8),'semi_kazakh':(68,48),
'pol_arctic':(-110,75.6),'pol_iceland':(-18,64.8),'pol_taymyr':(100,75),
'veg_amazon':(-62,-6),'veg_miombo':(18,-10.5),'veg_taiga':(100,61),'veg_tundra':(70,68.5),'veg_plains':(-101,41),'veg_borneo':(114,0.5)}
S,KM=512,256.0
B='/vsicurl/https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/rgbnir/2021/'
def one(nm):
    import rasterio
    from rasterio.warp import reproject,Resampling
    p=os.path.join(RAW,nm+'.npz')
    if os.path.exists(p): return nm,'have'
    lon,lat=PL[nm]; dst=np.zeros((4,S,S),'f4'); crs=f'+proj=laea +lat_0={lat} +lon_0={lon} +units=m'
    tr=rasterio.transform.from_origin(-KM*500,KM*500,KM*1000/S,KM*1000/S)
    dlat=KM/2/111.2+0.05; dlon=dlat/max(math.cos(math.radians(abs(lat)+dlat)),0.1); miss=0; t=time.time()
    for la in range(math.floor(lat-dlat),math.floor(lat+dlat)+1):
        for lo in range(math.floor(lon-dlon),math.floor(lon+dlon)+1):
            la3=la; q=f"{'N' if la>=0 else 'S'}{abs(la):02d}"; n=f"{'E' if lo>=0 else 'W'}{abs(lo):03d}"
            u=f'{B}{q}/ESA_WorldCover_10m_2021_v200_{q}{n}_S2RGBNIR.tif'
            try:
                with rasterio.open(u) as d:
                    k=32; a=d.read(out_shape=(4,d.height//k,d.width//k),resampling=Resampling.average).astype('f4')
                    t2=d.transform*rasterio.Affine.scale(d.width/a.shape[2],d.height/a.shape[1]); tmp=np.zeros_like(dst)
                    reproject(a,tmp,src_transform=t2,src_crs=d.crs,dst_transform=tr,dst_crs=crs,src_nodata=0,dst_nodata=0,resampling=Resampling.bilinear)
                    m=(dst[0]==0)&(tmp[0]>0); dst[:,m]=tmp[:,m]
            except Exception as e: miss+=1
    np.savez_compressed(p,a=np.clip(dst,0,65535).astype('u2')); return nm,f'{time.time()-t:.0f}s miss {miss} hole {(dst[0]==0).mean():.3f}'

def fetch():
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(RAW,exist_ok=True)
    with ThreadPoolExecutor(14) as ex:
        for r in ex.map(one,sorted({n for row in ROWS for n in row})): print(*r,flush=True)
ROWS=[['sand_rub','sand_erg','sand_simpson','sand_takla','sand_badain','ham_hamra'],
['rock_tassili','rock_tibesti','rock_hoggar','lime_egypt','bas_harrat','pla_hadra'],
['fold_zagros','fold_makran','us_basin','us_sonora','lut','kavir'],
['cold_gobi','cold_qaidam','cold_tibet','cold_alti','cold_patag','semi_kazakh'],
['aus_channel','aus_pilbara','us_plateau','semi_karoo','semi_somali','semi_damara'],
['veg_amazon','veg_borneo','veg_miombo','veg_taiga','veg_plains','veg_tundra']]
C=384
from PIL import Image
from scipy.ndimage import gaussian_filter as G, binary_dilation as BD, zoom
def srgb(x): x=np.clip(x,0,1); return np.where(x<.0031308,12.92*x,1.055*x**(1/2.4)-.055)
def nb(a,m,s):
    w=G(m.astype('f4'),s,mode='reflect')+1e-6; return np.stack([G(a[k]*m,s,mode='reflect')/w for k in range(3)])

def build():
    out=np.zeros((6*C,6*C,3),'u1'); info={}
    for r,row in enumerate(ROWS):
        for c,n in enumerate(row):
            q=np.load(os.path.join(RAW,n+'.npz'))['a']/1e4; v=srgb(q[:3]+0.004); nir=q[3]; red=q[0]
            nd=(nir-red)/(nir+red+1e-6); wet=nir<0.6*np.minimum(red,q[2])+0.02
            bad=(q[0]<=0)|(nir<0.035)|(v.min(0)>(0.80 if r<2 else 0.56))|(v.max(0)<(0.24 if r<5 else 0.14))   # sea, lakes, holes; salt and snow lie on flats, and a piece can land on a slope
            if r<5: bad|=(nd>0.33)|((q[2]>red*0.98)&(nir<0.16)&(nir>0))
            else: bad|=nir<0.10
            bad=BD(bad,iterations=3); m=~bad
            mean=np.array([np.median(v[k][m]) for k in range(3)])
            f=nb(v,m,2.0); v=np.where(m,v,np.where(G(m.astype('f4'),2)>.02,f,mean[:,None,None])); f2=nb(np.where(m,v,0),m,14); f3=nb(np.where(m,v,0),m,60); H=lambda s,a:np.clip((G((~m).astype('f4'),s)-a)/(1-a)*1.6,0,1); w1=H(2,.5); w2=H(14,.6); v=v*(1-w1)+(f2*(1-w2)+f3*w2)*w1
            lo=np.stack([G(v[k],150,mode='reflect') for k in range(3)]); D=v/(0.75*lo+0.25*mean[:,None,None])
            D/=np.array([np.median(D[k]) for k in range(3)])[:,None,None]
            D=np.stack([zoom(D[k],C/512,order=1) for k in range(3)])
            out[r*C:(r+1)*C,c*C:(c+1)*C]=np.clip(D.transpose(1,2,0)*mean*255,0,255).round().astype('u1')
            l=D.mean(0); info[n]=dict(row=r,col=c,mean=[round(float(x),3) for x in mean],sat=round(float((mean.max()-mean.min())/mean.max()),3),std=round(float(l.std()),3),bad=round(float(bad.mean()),3))
            print(n,info[n])

    p=os.path.join(OUT,'ground.webp'); Image.fromarray(out).save(p,quality=84,method=6)
    b=open(p,'rb').read()
    json.dump(dict(asset='ground.webp',bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),
      credit='Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium',license='CC BY 4.0',
      source='https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/',km=256,cell=C,pieces=info),open(os.path.join(OUT,'ground.json'),'w'),indent=1)
    M=[info[n]['mean'] for row in ROWS for n in row]
    print('GM in index__FRAG:',','.join('vec3(%.3f,%.3f,%.3f)'%tuple(m) for m in M))
if __name__=='__main__':
    if '--fetch' in sys.argv: fetch()
    build()
