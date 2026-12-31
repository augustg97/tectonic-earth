#!/usr/bin/env python3
"""THE COLOUR OF THE GROUND, MEASURED (3.42).

build/ground_color.npz holds 2,674 squares of 28 km in 179 places, one row each:
  T, cover, sand, ruggedness   what our own map says of the square (degrees C, 0..1)
  ourR, ourG, ourB             the colour the shader's own rules gave it
  satR, satG, satB             ESA WorldCover's Sentinel-2 mean of 2021, clear land only, through
                               the tone curve that takes that mean to Google Earth's picture
                               (a cubic for each channel, fitted at 17 places)
  ndvi, lat, lon
This fits one colour table over warmth and cover to the satellite and one to our own colours,
and writes GT and groundMean() into the two shaders that use them. The table explains about 70%
of the variance of real ground colour. What is left over is how a place differs from its kind,
and the shader keeps 40% of it (K).

  python3 build/ground_color.py          write the table into the shaders
  python3 build/ground_color.py --check  say whether the shaders hold the table
Then run build/check_shader.py.
"""
import re, sys, pathlib, numpy as np
ROOT=pathlib.Path(__file__).resolve().parent.parent
K=0.40                                                    # GEXP in the shader is 1-K
TN=np.array([-12.,-3,5,12,19,25]); HN=np.array([0,.12,.3,.5,.7,.87,1.0]); nt,nh=len(TN),len(HN)

def hat(x,N):
    x=np.clip(x,N[0],N[-1]); i=np.clip(np.searchsorted(N,x,side='right')-1,0,len(N)-2); f=(x-N[i])/(N[i+1]-N[i])
    w=np.zeros((len(x),len(N))); r=np.arange(len(x)); w[r,i]=1-f; w[r,i+1]=f; return w

def tables(R):
    T,h,sand,rug=R[:,:4].T; ours=np.log(np.clip(R[:,4:7],.02,1)); sat=np.log(np.clip(R[:,7:10],.03,.97))
    A=(hat(T,TN)[:,:,None]*hat(h,HN)[:,None,:]).reshape(len(R),-1); D=[]; idx=lambda i,j:i*nh+j
    for i in range(nt):                                   # neighbouring cells may bend, not break
        for j in range(nh):
            for ok,a,b in ((i+2<nt,(i+1,j),(i+2,j)),(j+2<nh,(i,j+1),(i,j+2))):
                if ok: v=np.zeros(nt*nh); v[idx(i,j)],v[idx(*a)],v[idx(*b)]=1,-2,1; D.append(v*2.5)
    D=np.array(D)
    S=lambda M,y:np.linalg.lstsq(np.r_[M,np.c_[D,np.zeros((len(D),M.shape[1]-D.shape[1]))]],np.r_[y,np.zeros(len(D))],rcond=None)[0]
    ref=np.stack([S(A,ours[:,c]) for c in range(3)],1); d=ours-A@ref
    x=np.clip((h-.10)/.45,0,1); bare=1-x*x*(3-2*x); lum,red=d.mean(1),d[:,0]-d[:,2]
    M=np.c_[A,sand*bare,rug*bare,rug*(1-bare),lum*bare,red*bare,lum*(1-bare),red*(1-bare)]
    X=np.stack([S(M,sat[:,c]) for c in range(3)],1); E=sat-M@X
    print('variance explained, R G B:',(1-E.var(0)/sat.var(0)).round(2))
    return np.exp(X[:nt*nh]).reshape(nt,nh,3),np.exp(ref).reshape(nt,nh,3)

def light_off(c,flat):
    """What to paint so that the light, the air and the display curve bring out c."""
    a=1-np.exp(-0.034); sky=np.array([.23,.42,.86])*.8*a; hi=np.asarray(c)**2.2
    return (np.maximum(hi-sky,hi*0.25)/(1-.7*a)/1.22)**(1/2.2)/flat

def main():
    tab,ref=tables(np.load(ROOT/'build/ground_color.npz')['blocks'].astype('f8'))
    # Hot bare ground came from a few white dune seas; Google's Sahara as a whole sets these three.
    tab[-1,0]=(.90,.825,.715); tab[-1,1]=(.75,.645,.55); tab[-2,0]=(.80,.72,.615)
    G=light_off(tab,1.04)/ref**K
    body='const vec3 GT[42]=vec3[42](\n  '+',\n  '.join(','.join('vec3(%.3f,%.3f,%.3f)'%tuple(v) for v in r) for r in G)+');'
    same=True
    for F in ('index__FRAG','index__GRFRAG'):
        p=ROOT/f'web/shaders/{F}.frag.glsl'; s=p.read_text(); t,n=re.subn(r'const vec3 GT\[42\]=vec3\[42\]\(.*?\);',lambda m:body,s,count=1,flags=re.S); assert n==1,F
        same&=t==s
        if '--check' not in sys.argv: p.write_text(t)
    print('the shaders hold this table' if same else 'the shaders held another table'); return 0 if same or '--check' not in sys.argv else 1
if __name__=='__main__': sys.exit(main())
