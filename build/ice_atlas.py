"""REAL ICE (3.39): sixteen pieces of ice, 110 km wide or less, from Sentinel-2
(10 m, read at 140 m from the files' own overviews). README 5.34.

    python ice_atlas.py --fetch     # reads the scenes (a few MB) into build/cache/ice
    python ice_atlas.py             # web/imagery/ice.webp and ice.json from them

Contains modified Copernicus Sentinel data [2022-2023], read from the open
sentinel-cogs bucket. Needs numpy, scipy, pillow; --fetch also rasterio.
"""
import hashlib,json,os,sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as G, zoom
HERE=os.path.dirname(os.path.abspath(__file__)); RAW=os.path.join(HERE,'cache','ice'); OUT=os.path.join(HERE,'..','web','imagery')
B='https://sentinel-cogs.s3.us-west-2.amazonaws.com/sentinel-s2-l2a-cogs/'
# name: (scene, x, y, size) the square cut from it, in shares of the scene
ROWS=[ # closed pack; loose pack; the snow of a sheet; bare ice
 [('4/W/DE/2023/4/S2A_4WDE_20230421_0_L2A',0,0,1),('8/X/NK/2023/4/S2A_8XNK_20230403_0_L2A',0,0,1),('9/X/VA/2022/4/S2A_9XVA_20220410_0_L2A',.10,.02,.88),('20/D/PH/2023/12/S2B_20DPH_20231207_0_L2A',.12,.02,.86)],
 [('29/X/MK/2023/5/S2A_29XMK_20230501_2_L2A',.47,.02,.50),('28/X/EQ/2023/6/S2A_28XEQ_20230605_2_L2A',.56,.02,.42),('21/D/WF/2023/12/S2B_21DWF_20231210_0_L2A',.02,.55,.42),('28/X/EQ/2023/6/S2A_28XEQ_20230605_2_L2A',.59,.40,.40)],
 [('24/X/WM/2023/7/S2A_24XWM_20230702_4_L2A',0,0,1),('11/X/NF/2023/5/S2A_11XNF_20230509_1_L2A',.45,.0,.54),('42/D/WG/2023/1/S2B_42DWG_20230115_0_L2A',.42,.25,.42),('40/D/EH/2023/1/S2B_40DEH_20230123_0_L2A',0,0,1)],
 [('41/C/PV/2022/1/S2B_41CPV_20220116_0_L2A',.30,.42,.30),('42/D/VF/2022/1/S2B_42DVF_20220116_0_L2A',.60,.28,.38),('22/W/EB/2023/8/S2A_22WEB_20230807_0_L2A',.54,.02,.28),('41/C/PV/2022/1/S2B_41CPV_20220116_0_L2A',.27,.74,.25)]]
C=384
path=lambda s:os.path.join(RAW,s.split('/')[-1]+'.npy')
def one(s):
    import rasterio
    from rasterio.enums import Resampling as R
    if os.path.exists(path(s)): return s
    out=[]
    for k in('B04','B03','B02'):
        with rasterio.open('/vsicurl/'+B+s+'/'+k+'.tif') as d: out.append(d.read(1,out_shape=(d.height//14,d.width//14),resampling=R.average))
    np.save(path(s),np.stack(out,-1)); return s
def fetch():
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(RAW,exist_ok=True)
    with ThreadPoolExecutor(8) as ex:
        for s in ex.map(one,sorted({c[0] for r in ROWS for c in r})): print(s,flush=True)
def srgb(x): x=np.clip(x,0,1); return np.where(x<.0031308,12.92*x,1.055*x**(1/2.4)-.055)
def build():
    im=np.zeros((4*C,4*C,3),'u1'); info=[]
    for r,row in enumerate(ROWS):
        for c,(s,x,y,w) in enumerate(row):
            a=np.load(path(s)).astype('f4')/1e4; n=a.shape[0]; q=a[int(y*n):int((y+w)*n),int(x*n):int((x+w)*n)]; q=q[:min(q.shape[:2]),:min(q.shape[:2])]
            hole=(q[...,0]<=0).mean(); q=np.stack([zoom(q[...,k],(C+1.5)/q.shape[0],order=1)[:C,:C] for k in range(3)],-1); L=q.mean(-1)
            if r<2:                                   # pack: the open water stays dark, every scene's floes the same white
                top=np.maximum(G(np.where(L>np.percentile(L,60),L,np.percentile(L,85)),90,mode='reflect'),.3)
                v=srgb(np.clip(q/top[...,None],0,1.15)*0.80); v=np.clip(v,0,.97)
                # a lake of open water 10 km wide in a piece would come round again every 40 km: the slow tone goes out, the floes and cracks stay
                lo=G(v.mean(-1),(44,17)[r],mode='reflect'); v=np.clip(v*np.clip(1+(.6,.9)[r]*((.88,.86)[r]/np.maximum(lo,.05)-1),.7,2.3)[...,None],0,.95)
            else:                                     # a sheet: its faint relief drawn out, its slow tone and any tint of the hour taken away
                k=(2.6,1.35)[r-2]; v=srgb(q*0.9); lo=np.stack([G(v[...,j],60,mode='reflect') for j in range(3)],-1); d=v/np.maximum(lo,.05)-1; g=d.mean(-1,keepdims=True)
                sd=max(float(g.std()),1e-4); g=g*(min(k,(0.014,0.045)[r-2]/sd) if r==2 else min(1.6,0.045/sd)); d=g+(d-d.mean(-1,keepdims=True))*(0.5 if r==2 else 1.4)
                v=np.array([.90,.90,.90])*(1+np.where(d<0,-.13*np.tanh(-d/.13),np.minimum(d,.08)))      # a rock or a lake in the scene is no part of the ice
            im[r*C:(r+1)*C,c*C:(c+1)*C]=np.clip(v*255+.5,0,255); info.append(dict(scene=s.split('/')[-1],row=r,col=c,km=round(110*w),mean=[round(float(t),3) for t in v.mean((0,1))],std=round(float(v.mean(-1).std()),4),hole=round(float(hole),3))); print(info[-1])
    p=os.path.join(OUT,'ice.webp'); Image.fromarray(im).save(p,quality=86,method=6); b=open(p,'rb').read(); print(len(b))
    json.dump(dict(asset='ice.webp',bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),credit='Contains modified Copernicus Sentinel data [2022-2023]',license='Copernicus Sentinel data terms (free, full and open)',source=B,cell=C,pieces=info),open(os.path.join(OUT,'ice.json'),'w'),indent=1)
if __name__=='__main__':
    if '--fetch' in sys.argv: fetch()
    build()
