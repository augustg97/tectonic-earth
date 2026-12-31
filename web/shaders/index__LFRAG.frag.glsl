precision highp float;
uniform sampler2D sheetA, sheetB, elevA, elevB, dispA;
uniform float mixf; float gMx=0.0; float mixU(){ return mixf; }
#define mixf gMx      // as in FRAG
uniform float uWarp, uMapProj, uMapLon, uSchem;
uniform vec2 uSheetPx;     // the sheets' size in texels (0: plain bilinear)
/* The ground pyramid's window (3.32): the ground in view, seen from straight above uWinC, with uWinE and uWinN across
   it; uWin is its corner and size in radii of the Earth. uWinDraw 1: this pass lays the sheets into it. */
uniform sampler2D tile; uniform float uTileOn, uWinDraw; uniform vec4 uWin; uniform vec3 uWinC, uWinE, uWinN;
/* The timeline in motion (3.33). miniA and miniB are the same two pictures at a quarter the size, held for every
   age, and stand in until the full ones are here: uFull is how far each has taken over. uPair is how far the
   height and drift maps bound are this pair's own. */
uniform sampler2D miniA, miniB; uniform vec2 uFull; uniform float uPair;
/* THE CARRIED GROUND (3.33). What the finished close ground of another age had over its world picture, kept as a
   difference, and laid over this age's picture where its crust has gone: car0 and car1 are two such ages,
   each seen from straight above C with E and N across it, W its corner and size, K its weight. trc0 and trc1 say, for
   the crust of the pair's younger keyframe, where it was then (3.40: along the same paths as the picture; it used to be
   turned plate by plate, and slid over the picture wherever a plate bends). */
uniform sampler2D trc0, trc1, car0, car1;
uniform vec4 uCarW0, uCarW1, uCarK;
uniform vec3 uCarC0, uCarE0, uCarN0, uCarC1, uCarE1, uCarN1;
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
/*@air*/
/*@icefront*/
/*@iceshare*/
const float PI=3.14159265359, Z_RANGE=8000.0;
float decElev(float e){ float d=e*2.0-1.0; return sign(d)*d*d*Z_RANGE; }
bool mollweideInv(vec2 p, out vec2 lonlat){
  float X=(p.x*2.0-1.0)*2.0;
  float Y=(p.y*2.0-1.0);
  if(X*X*0.25 + Y*Y > 1.0) return false;
  float th=asin(clamp(Y,-1.0,1.0));
  float lat=asin(clamp((2.0*th+sin(2.0*th))/PI,-1.0,1.0));
  float c=cos(th);
  if(abs(c)<1e-5) return false;
  float lon=PI*X/(2.0*c);
  if(abs(lon)>PI) return false;
  lonlat=vec2(lon, lat);
  return true;
}
/*@motion*/
/* MAGNIFIED SHEETS ARE RESAMPLED BICUBICALLY (3.16). A stepped-down GPU
   draws the 4096 sheets from a quarter texel per pixel, so mid zoom showed a
   9.8 km-texel image magnified up to 4x through bilinear filtering: every
   range a soft blob. Catmull-Rom (nine bilinear taps) keeps the edges the bake
   drew; it fades in as the magnification passes ~1.1x, so a minified sheet
   still takes its mip chain. */
vec4 catmullRom(sampler2D t, vec2 uv, vec2 px){
  vec2 sp=uv*px;
  vec2 p1=floor(sp-0.5)+0.5;
  vec2 f=sp-p1;
  vec2 w0=f*(-0.5+f*(1.0-0.5*f));
  vec2 w1=1.0+f*f*(-2.5+1.5*f);
  vec2 w2=f*(0.5+f*(2.0-1.5*f));
  vec2 w3=f*f*(-0.5+0.5*f);
  vec2 w12=w1+w2;
  vec2 p0=(p1-1.0)/px, p3=(p1+2.0)/px, p12=(p1+w2/w12)/px;
  vec4 r=texture2D(t,vec2(p0.x,p0.y))*w0.x*w0.y + texture2D(t,vec2(p12.x,p0.y))*w12.x*w0.y
        + texture2D(t,vec2(p3.x,p0.y))*w3.x*w0.y
        + texture2D(t,vec2(p0.x,p12.y))*w0.x*w12.y + texture2D(t,vec2(p12.x,p12.y))*w12.x*w12.y
        + texture2D(t,vec2(p3.x,p12.y))*w3.x*w12.y
        + texture2D(t,vec2(p0.x,p3.y))*w0.x*w3.y + texture2D(t,vec2(p12.x,p3.y))*w12.x*w3.y
        + texture2D(t,vec2(p3.x,p3.y))*w3.x*w3.y;
  return r;
}
vec4 sheetTap(sampler2D t, vec2 uv, float mag, vec2 px){
  vec4 b=texture2D(t,uv);
  if(mag<0.01) return b;
  vec4 c=clamp(catmullRom(t,uv,px),0.0,1.0);
  c.a=b.a;                        // the land/water flag stays the bilinear one
  return mix(b,c,mag);
}
/* the difference the carried ground makes at p, for land (1) or sea (0) here */
vec3 carried(sampler2D t, vec4 W, vec3 C, vec3 E, vec3 N, vec3 p, float here, float strict, float k){
  float up=dot(p,C); if(up<0.02) return vec3(0.0);
  vec2 q=(vec2(dot(p,E),dot(p,N))-W.xy)/W.zw;
  float in_=smoothstep(0.0,0.05,min(min(q.x,1.0-q.x),min(q.y,1.0-q.y)))*smoothstep(0.03,0.12,up)*k;
  if(in_<=0.0) return vec3(0.0);
  vec4 c=texture2D(t,q);
  in_*=1.0-strict*abs(smoothstep(0.55,0.95,c.a)-here);          // shore that has moved since takes nothing
  vec3 dd=(c.rgb-0.50196)*0.8;
  dd=mix(dd,min(dd,vec3(0.035)),strict*(1.0-here));             // surf stays at the shore it broke on
  return dd*in_;
}
/* Ground that has been drawn out or sheared since its picture was taken would show it as combed streaks: how far the
   piece is from its own shape (1 = kept), from the two surfaces' own metrics, and how much of it still counts. */
float kept(vec3 a, vec3 p){
  vec3 ax=dFdx(a), ay=dFdy(a), px=dFdx(p), py=dFdy(p);
  float a1=dot(ax,ax), a2=dot(ax,ay), a3=dot(ay,ay), p1=dot(px,px), p2=dot(px,py), p3=dot(py,py), da=max(a1*a3-a2*a2,0.0), dp=max(p1*p3-p2*p2,1e-30);
  float dt=sqrt(da/dp), tr=(a1*p3-2.0*a2*p2+a3*p1)/dp;                  // the two stretches multiplied, and their squares added
  return (1.0-smoothstep(1.10,1.55,tr/max(2.0*dt,1e-6)))*(1.0-smoothstep(1.6,2.8,max(dt,1.0/max(dt,1e-3))));
}
void main(){
  gMx=mixU();
  vec2 uv=vUv;
  if(uWinDraw>0.5){
    vec2 q=uWin.xy+vUv*uWin.zw; float r2=min(dot(q,q),0.9999);
    vec3 p=uWinC*sqrt(1.0-r2)+uWinE*q.x+uWinN*q.y;
    float l0=length(uWinC.xz)<1e-4?0.0:atan(uWinC.z,-uWinC.x), c0=cos(l0), s0=sin(l0);     // turned from the middle's own meridian, so the date line is never crossed
    uv=vec2((l0+atan(p.z*c0+p.x*s0,-p.x*c0+p.z*s0))/(2.0*PI),asin(clamp(p.y,-1.0,1.0))/PI+0.5);
  } else if(uMapProj>0.5){
    vec2 ll;
    if(!mollweideInv(vUv, ll)){ discard; }
    float mlon=mod(ll.x+uMapLon+PI, 2.0*PI)-PI;
    uv=vec2(mlon/(2.0*PI)+0.5, 0.5+ll.y/PI);
  }
  vec2 ua=uv, ub=uv;
  if(uWarp>0.5&&uPair>0.004){ vec4 mv=mvWay(dispA,uv)*uPair; if(mvShare>=0.0) gMx=mix(gMx,mvShare,uPair); ua+=mvOff(uv,mv.xy); ub+=mvOff(uv,mv.zw); }
  float h=shoreMix(decElev(texture2D(elevA,ua).r), decElev(texture2D(elevB,ub).r), mixf);
  float tpp = uSheetPx.x>0.5 ? max(length(dFdx(uv)*uSheetPx), length(dFdy(uv)*uSheetPx)) : 2.0;
  float mag = 1.0-smoothstep(0.55,0.9,tpp);          // sheet texels per screen pixel
  vec4 cA=vec4(0.0), cB=vec4(0.0);
  if(uFull.x>0.004) cA=sheetTap(sheetA,ua,mag,uSheetPx);
  if(uFull.y>0.004) cB=sheetTap(sheetB,ub,mag,uSheetPx);
  if(uFull.x<0.996) cA=mix(sheetTap(miniA,ua,1.0,vec2(1024.0,512.0)),cA,uFull.x);
  if(uFull.y<0.996) cB=mix(sheetTap(miniB,ub,1.0,vec2(1024.0,512.0)),cB,uFull.y);
  /* THE COASTLINE STAYS SHARP. Where the two sheets disagree about a pixel
     (land in one keyframe, sea in the other) a plain blend would dissolve the
     shoreline across the whole interval. The interpolated height says which
     state the pixel is in NOW; blend only the sheet(s) that agree with it, and
     fall back to the plain blend where neither does (lakes, dry basins). */
  float land = h<0.0 ? 0.0 : 1.0;
  if(uPair<0.5) land=mix(cA.a,cB.a,mixf)>0.75?1.0:0.0;        // the heights bound are another age's
  float mA = abs((cA.a>0.75?1.0:0.0)-land)<0.5 ? 1.0 : 0.0;   // sheet alpha: 0.5 water, 1 land
  float mB = abs((cB.a>0.75?1.0:0.0)-land)<0.5 ? 1.0 : 0.0;
  float gm=iceShare(uv,mixf);              // where ice comes or goes between the two, its edge travels (3.39)
  float wA=(1.0-gm)*mA, wB=gm*mB, ws=wA+wB;
  vec3 col = ws>1e-4 ? (cA.rgb*wA+cB.rgb*wB)/ws : mix(cA.rgb,cB.rgb,gm);
  /* THE GROUND RENEWS ITSELF PIECE BY PIECE (3.40). Two finished pictures of the same crust differ in their fine
     grain, and mixed half and half both go soft: the whole globe blurred and sharpened again every five million
     years. Their broad tones still blend; the grain on them passes from one to the other place by place, at a time
     of each place's own, and is sharp before and after. */
  if(gm>0.002&&gm<0.998&&ws>1e-4&&uFull.x>0.996&&uFull.y>0.996){
    vec3 lA=textureLod(sheetA,ua,3.0).rgb, lB=textureLod(sheetB,ub,3.0).rgb, cp=mvDir(ua);
    float tn=clamp(0.5+1.5*(0.62*iceRag(cp*14.0+3.0)+0.38*iceRag(cp*41.0+11.0)),0.0,1.0)*0.70, gd=smoothstep(tn,tn+0.30,gm);
    float vA=(1.0-gd)*mA, vB=gd*mB, vs=vA+vB;
    if(vs>1e-4){ vec3 low=mix(lA,lB,gm), sharp=low+((cA.rgb-lA)*vA+(cB.rgb-lB)*vB)/vs; col=mix(col,clamp(sharp,0.0,1.0),mA*mB); }
  }
  float alp=ws>1e-4?(cA.a*wA+cB.a*wB)/ws:mix(cA.a,cB.a,gm);
  if(uCarK.x+uCarK.y>0.004 && uWinDraw<1.5){
    vec3 d=vec3(0.0), gp=mvDir(uv); float here=smoothstep(0.55,0.95,alp);
    if(uCarK.x>0.004){ vec4 at=mvRead(trc0,ua); vec3 ap=normalize(at.xyz+vec3(0.0,1e-9,0.0)); float kp=kept(ap,gp); if(at.w>0.5) d+=kp*carried(car0,uCarW0,uCarC0,uCarE0,uCarN0,ap,here,uCarK.z,uCarK.x); }
    if(uCarK.y>0.004){ vec4 at=mvRead(trc1,ua); vec3 aq=normalize(at.xyz+vec3(0.0,1e-9,0.0)); float kq=kept(aq,gp); if(at.w>0.5) d+=kq*carried(car1,uCarW1,uCarC1,uCarE1,uCarN1,aq,here,uCarK.w,uCarK.y); }
    col=clamp(col+d,0.0,1.0);
  }
  if(uTileOn>0.5){
    float lo=uv.x*2.0*PI, la=(uv.y-0.5)*PI; vec3 p=vec3(-cos(la)*cos(lo),sin(la),cos(la)*sin(lo));
    vec2 tq=(vec2(dot(p,uWinE),dot(p,uWinN))-uWin.xy)/uWin.zw;
    float in_=uWinDraw>1.5?1.0:smoothstep(0.0,0.03,min(min(tq.x,1.0-tq.x),min(tq.y,1.0-tq.y)))*smoothstep(0.02,0.08,dot(p,uWinC));
    if(uWinDraw>1.5){        // the finished ground less the world picture: what is carried
      vec4 tc=texture2D(tile,tq); float same=1.0-smoothstep(0.15,0.60,abs(smoothstep(0.55,0.95,tc.a)-smoothstep(0.55,0.95,alp)));      // land over a pictured sea is no detail (3.36): carried on, it was an orange fringe on every dry shore
      gl_FragColor=vec4(clamp(0.50196+(tc.rgb-col)*1.25*same,0.0,1.0),tc.a); return; }
    if(in_>0.0){ vec4 tc=texture2D(tile,tq); col=mix(col,tc.rgb,in_); alp=mix(alp,tc.a,in_); }
  }
  if(uSchem>0.001){
    float lum=dot(col,vec3(0.299,0.587,0.114));
    vec3 sc=(land<0.5)?vec3(0.16,0.28,0.40):vec3(0.86,0.83,0.74);
    sc*=(0.82+0.36*lum);
    col=mix(col,sc,uSchem);
  }
  if(uWinDraw>0.5){ gl_FragColor=vec4(col,alp); return; }
  if(uSchem<0.5 && uMapProj<0.5){
    // the sheet's own alpha says water; a frozen sea is water that shows white
    float sea=(1.0-smoothstep(0.55,0.90,alp))
             *(1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))));
    { float lo_=uv.x*2.0*PI-PI, la_=0.5*PI-uv.y*PI; gSeaP=vec3(cos(la_)*cos(lo_),sin(la_),cos(la_)*sin(lo_)); }
    col=sunAndAir(col,normalize(vVN),normalize(-vVP),sea);
  }
  gl_FragColor=vec4(col,1.0);
}
