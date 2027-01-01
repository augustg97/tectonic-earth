"""THE GROUND CLOSE TO (3.46): thirty-six pieces of wild land, 31 km wide at 60 m,
from ESA WorldCover's Sentinel-2 composite of 2021 (10 m, read at 40 m from the
files' own overviews). The library of 3.32 shows nothing finer than 670 m, and
below 300 m a cell the ground went blank; these carry it on. README 5.43.

    python close_atlas.py --fetch [name ...]   # reads 62 km squares into build/cache/close
    python close_atlas.py                      # web/imagery/close.webp and close.json from them

Same rows and columns as ground_atlas.py, so GRFRAG picks a piece by the same rule.
Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium, CC BY 4.0.
"""
import os,sys,math,time,json,hashlib
import numpy as np
import ground_atlas as ga
HERE=os.path.dirname(os.path.abspath(__file__)); RAW=os.path.join(HERE,'cache','close'); OUT=os.path.join(HERE,'..','web','imagery')
S,KM=1040,62.4
PL={'sand_rub':(51,20),'sand_erg':(7.5,31),'sand_simpson':(137.5,-24.5),'sand_takla':(83,39),'sand_badain':(102.3,40),'ham_hamra':(12,29.5),
'rock_tassili':(8,25.5),'rock_tibesti':(17.5,20.7),'rock_hoggar':(6,23),'lime_egypt':(29.8,26.5),'bas_harrat':(39.8,25),'pla_hadra':(49,16.3),
'fold_zagros':(53.2,28.2),'fold_makran':(61.5,26.3),'us_basin':(-116.5,39),'us_sonora':(-114.3,33.4),'lut':(58.5,30.5),'kavir':(56.5,33.2),
'cold_gobi':(103,43.5),'cold_qaidam':(95.2,42.3),'cold_tibet':(87,33),'cold_alti':(-67.9,-24.3),'cold_patag':(-69.5,-47),'semi_kazakh':(68,47),
'aus_channel':(141,-26),'aus_pilbara':(118.5,-22.5),'us_plateau':(-110.9,38.75),'semi_karoo':(21.5,-31.5),'semi_somali':(47.2,8),'semi_damara':(14.8,-20.5),
'veg_amazon':(-65,-5),'veg_borneo':(21.5,-1.2),'veg_miombo':(21,-14),'veg_taiga':(100,61),'veg_plains':(-101.5,42.2),'veg_tundra':(70,68.5)}
def one(nm):
    import rasterio
    from rasterio.warp import reproject,Resampling,transform_bounds
    from rasterio.windows import from_bounds
    p=os.path.join(RAW,nm+'.npz')
    if os.path.exists(p): return nm,'have'
    lon,lat=PL[nm]; dst=np.zeros((4,S,S),'f4'); crs=f'+proj=laea +lat_0={lat} +lon_0={lon} +units=m'; h=KM*500
    tr=rasterio.transform.from_origin(-h,h,2*h/S,2*h/S); w,s,e,n=transform_bounds(crs,'EPSG:4326',-h,-h,h,h); t=time.time(); miss=0
    for la in range(math.floor(s),math.floor(n)+1):
        for lo in range(math.floor(w),math.floor(e)+1):
            q=f"{'N' if la>=0 else 'S'}{abs(la):02d}"; c=f"{'E' if lo>=0 else 'W'}{abs(lo):03d}"
            try:
                with rasterio.open(f'{ga.B}{q}/ESA_WorldCover_10m_2021_v200_{q}{c}_S2RGBNIR.tif') as d:
                    b=(max(w,lo),max(s,la),min(e,lo+1),min(n,la+1)); wi=from_bounds(*b,d.transform).round_offsets().round_lengths(); k=4
                    o=(4,max(1,int(wi.height)//k),max(1,int(wi.width)//k)); a=d.read(window=wi,out_shape=o,resampling=Resampling.average).astype('f4')
                    t2=d.window_transform(wi)*rasterio.Affine.scale(wi.width/o[2],wi.height/o[1]); tmp=np.zeros_like(dst)
                    reproject(a,tmp,src_transform=t2,src_crs=d.crs,dst_transform=tr,dst_crs=crs,src_nodata=0,dst_nodata=0,resampling=Resampling.cubic)
                    m=(dst[0]==0)&(tmp[0]>0); dst[:,m]=tmp[:,m]
            except Exception as x: miss+=1
    np.savez_compressed(p,a=np.clip(dst,0,65535).astype('u2')); return nm,f'{time.time()-t:.0f}s miss {miss} hole {(dst[0]==0).mean():.3f}'
def fetch(ns):
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(RAW,exist_ok=True)
    with ThreadPoolExecutor(12) as ex:
        for r in ex.map(one,ns or PL): print(*r,flush=True)
C=512
def build():
    from PIL import Image
    from scipy.ndimage import gaussian_filter as G, binary_dilation as BD
    out=np.zeros((6*C,6*C,3),'u1'); info={}; amp=[]; a0=(S-C)//2; H=16.0       # what is wider than about 2 km the library of 3.32 already shows
    for r,row in enumerate(ga.ROWS):
        for c,n in enumerate(row):
            q=np.load(os.path.join(RAW,n+'.npz'))['a'].astype('f4')/1e4; v=ga.srgb(q[:3]+0.004); nir,red=q[3],q[0]
            nd=(nir-red)/(nir+red+1e-6); bad=(red<=0)|(nir<(0.10 if r==5 else 0.06))|(v.min(0)>0.80); bad|=(q[2]>red*0.98)&(nir<0.17) if r<5 else nir<0.8*red
            bad=BD(bad,iterations=2); m=~bad; w=G(m.astype('f4'),6)+1e-4; v=np.where(m,v,np.stack([G(v[i]*m,6)/w for i in range(3)])); w=G(m.astype('f4'),H)+1e-3
            D=np.stack([v[i]/np.maximum(G(v[i]*m,H)/w,0.02) for i in range(3)]); D=np.where(m,D,1+(D-1)*0.2)[:,a0:a0+C,a0:a0+C]
            D=np.stack([x+0.5*(x-G(x,1.2)) for x in D])-1; l=D.mean(0); D=l+(D-l)*1.15                                   # the haze of a year's composite, taken off
            sd=float(np.clip(l,*np.percentile(l,[1,99])).std()); A=3.2*sd; D=np.tanh(D/A*1.1)/1.1*1.0
            out[r*C:(r+1)*C,c*C:(c+1)*C]=np.clip(127.5+127.5*D.transpose(1,2,0),0,255).round().astype('u1'); amp.append(A)
            info[n]=dict(row=r,col=c,lonlat=PL[n],std=round(sd,4),filled=round(float(bad[a0:a0+C,a0:a0+C].mean()),3)); print(n,info[n])
    p=os.path.join(OUT,'close.webp'); Image.fromarray(out).save(p,quality=74,method=6); b=open(p,'rb').read()
    json.dump(dict(asset='close.webp',bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),credit='Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium',
      license='CC BY 4.0',source='https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/',km=C*KM/S,cell=C,pieces=info),open(os.path.join(OUT,'close.json'),'w'),indent=1)
    print(len(b)//1024,'KB; CA in index__GRFRAG:',','.join('%.3f'%a for a in amp)); Image.fromarray(out).resize((1536,1536),Image.BOX).save('/tmp/r/close/atlas.jpg',quality=88)
if __name__=='__main__':
    if '--fetch' in sys.argv: fetch([a for a in sys.argv[1:] if not a.startswith('-')])
    else: build()
