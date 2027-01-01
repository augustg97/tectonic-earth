"""WHOLE DESERTS (3.45): twelve pieces of real desert, 600 km wide, from ESA WorldCover's Sentinel-2
composite of 2021 (10 m, read at 320 m from the files' own overviews). README 5.41.

    python desert_atlas.py --fetch [name ...]   # reads the pieces (about 30 MB each over the network) into build/cache/desert
    python desert_atlas.py                      # web/imagery/desert.webp and desert.json from them

The fourth channel says how much of a place is sand, read off its colour: GRFRAG lays the pieces so that their sand
falls where the sand of that age lies, and their rock where it ends. ANG is the line the dunes of a piece run along.
Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium, CC BY 4.0.
"""
import os,sys,json,hashlib
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as G, zoom, binary_dilation as BD
import ground_atlas as ga
HERE=os.path.dirname(os.path.abspath(__file__)); RAW=os.path.join(HERE,'cache','desert'); OUT=os.path.join(HERE,'..','web','imagery')
KM,S,C=600.0,1200,1024
PL={'erg':(7.5,31),'chech':(-2.5,26),'maur':(-10.5,20.3),'nafud':(42,28),'gss':(26.5,26.5),'rubw':(46.5,18.5),
    'rub':(49.5,19.5),'issa':(7.5,27.5),'murzuq':(12.5,25.5),'tenere':(13,19.5),'oman':(54.5,20.5),'taneb':(2,23.5)}
ROWS=[['erg','chech','maur','nafud'],['gss','rubw','rub','issa'],['murzuq','tenere','oman','taneb']]
SAND=np.array([0.690,0.560,0.430])
def fetch(ns):
    from concurrent.futures import ThreadPoolExecutor
    os.makedirs(RAW,exist_ok=True); ga.S,ga.KM,ga.RAW,ga.PL=S,KM,RAW,PL
    with ThreadPoolExecutor(6) as ex:
        for r in ex.map(ga.one,ns or PL): print(*r,flush=True)
def st(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def sandy(v):
    """how much of each place is sand: sand is warm and light, desert rock is grey and dark"""
    mx,mn=v.max(0),v.min(0); sat=(mx-mn)/(mx+1e-6); lum=v.mean(0); r=(v[0]-v[2])/(v[0]+1e-6)
    f=r+0.55*(lum-0.55); f=0.6*G(f,1.5)+0.4*G(f,7); lo,hi=np.percentile(f,[6,92]); return st(0.18,0.80,(f-lo)/(hi-lo))
def grain(v,s):
    """the line the dunes run along, as an angle from east toward north"""
    l=v.mean(0); d=G(l,1.2)-G(l,5); gy,gx=np.gradient(d); w=(s>0.6).astype(float)
    w*=G(w,10)>0.9; a=((gx*gx-gy*gy)*w).sum(); b=(2*gx*gy*w).sum(); c=((gx*gx+gy*gy)*w).sum()
    t=0.5*np.arctan2(b,a)+np.pi/2; return float(-t%np.pi),float(np.hypot(a,b)/c)
def build():
    out=np.zeros((3*C,4*C,4),'u1'); info={}; ang=[]
    for r,row in enumerate(ROWS):
        for c,n in enumerate(row):
            q=np.load(os.path.join(RAW,n+'.npz'))['a'].astype('f4')/1e4; v=ga.srgb(q[:3]+0.004); nir,red=q[3],q[0]
            bad=(red<=0)|((nir-red)/(nir+red+1e-6)>0.22)|(nir<0.10)|(v.min(0)>0.80); bad=BD(bad,iterations=2)      # fields, water, salt and holes
            m=~bad; f=ga.nb(v,m,3.0); f2=ga.nb(v,m,40.0); near=G(m.astype('f4'),3)>0.05; v=np.where(m,v,np.where(near,f,f2))
            s=sandy(v); k=s>0.75; med=np.array([np.median(v[i][k]) for i in range(3)]); v=v*((SAND/med)**0.6)[:,None,None]      # most of the way to one sand, the rest is the place's own
            v=np.stack([x+0.55*(x-G(x,9))+0.45*(x-G(x,1.3)) for x in v]); a,coh=grain(v,s);      # the haze of a year's composite, taken off
            ang.append(a); z=C/S; v=np.stack([zoom(v[i],z,order=1) for i in range(3)]); s=zoom(s,z,order=1)
            out[r*C:(r+1)*C,c*C:(c+1)*C]=np.clip(np.concatenate([v,s[None]]).transpose(1,2,0)*255,0,255).round().astype('u1')
            info[n]=dict(row=r,col=c,lonlat=PL[n],sand=round(float(s.mean()),2),line=round(a*57.3),sure=round(coh,2),filled=round(float(bad.mean()),3)); print(n,info[n])
    p=os.path.join(OUT,'desert.webp'); Image.fromarray(out,'RGBA').save(p,quality=82,method=6,alpha_quality=70,exact=True); b=open(p,'rb').read()
    json.dump(dict(asset='desert.webp',bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),credit='Contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium',
      license='CC BY 4.0',source='https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/',km=KM,cell=C,pieces=info),open(os.path.join(OUT,'desert.json'),'w'),indent=1)
    print(len(b)//1024,'KB; DA in index__GRFRAG:',','.join('%.2f'%a for a in ang)); Image.fromarray(np.concatenate([out[...,:3][::3,::3],np.repeat(out[...,3:][::3,::3],3,2)],1)).save('/tmp/r/des/atlas.jpg',quality=88) if os.path.isdir('/tmp/r/des') else 0
if __name__=='__main__':
    if '--fetch' in sys.argv: fetch([a for a in sys.argv[1:] if not a.startswith('-')])
    build()
