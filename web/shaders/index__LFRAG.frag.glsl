precision highp float;
uniform sampler2D sheetA, sheetB, elevA, elevB, dispA;
uniform float mixf; float gMx=0.0; float mixU(){ return mixf; }
#define mixf gMx      // as in FRAG
uniform float uWarp, uMapProj, uMapLon, uSchem;
uniform vec2 uSheetPx;     // the sheets' size in texels (0: plain bilinear)
/* THE CLOSE GROUND (3.41, index__TFRAG): a picture the size of the screen. tile is each finished tile's colour less the
   broad tone of its own age, and how far it covers; tileL its land flag, times that. uWinDraw 1: this pass draws the
   broad tone itself, as a map, to be kept with the tiles. */
uniform sampler2D tile, tileL; uniform float uTileOn, uWinDraw, uGone;
/* The timeline in motion (3.33). miniA and miniB are the same two pictures at a quarter the size, held for every
   age, and stand in until the full ones are here: uFull is how far each has taken over. uPair is how far the
   height and drift maps bound are this pair's own. */
uniform sampler2D miniA, miniB; uniform vec2 uFull; uniform float uPair;
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
/*@air*/
/*@icefront*/
/*@iceshare*/
/*@seablue*/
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
void main(){
  gMx=mixU();
  vec2 uv=vUv;
  if(uWinDraw<0.5&&uMapProj>0.5){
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
  if(uFull.x<0.996){ vec4 s=sheetTap(miniA,ua,1.0,vec2(1024.0,512.0)); cA=mix(s,cA,uFull.x); }
  if(uFull.y<0.996){ vec4 s=sheetTap(miniB,ub,1.0,vec2(1024.0,512.0)); cB=mix(s,cB,uFull.y); }
  cA=seaBlue(cA); cB=seaBlue(cB);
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
  /* The shallows of a shore that has gone stood beside it in turquoise, cut off where the old land had been (88 Ma, the young
     Atlantic): at sea a picture that holds more land hereabouts than the other leaves the place to the other one. (On
     land the same would bare strips of beach.) Near its own age it is the one that is right, so this waits an eighth of the way (3.53). */
  bool tone=uTileOn>0.5||uWinDraw>0.5; vec4 loA=vec4(0.0), loB=vec4(0.0);
  if(tone||(gm>0.002&&gm<0.998)){ loA=seaBlue(textureLod(sheetA,ua,3.0)); loB=seaBlue(textureLod(sheetB,ub,3.0)); }
  float rA=1.0, rB=1.0;
  if(uGone>0.5&&land<0.5&&mA*mB>0.5){ float d=(loA.a-loB.a)*smoothstep(0.9,0.996,min(uFull.x,uFull.y)); rA=1.0-smoothstep(0.005,0.10,d)*smoothstep(0.02,0.20,gm); rB=1.0-smoothstep(0.005,0.10,-d)*smoothstep(0.02,0.20,1.0-gm); }
  float wA=(1.0-gm)*mA*rA, wB=gm*mB*rB, ws=wA+wB;
  vec3 col = ws>1e-4 ? (cA.rgb*wA+cB.rgb*wB)/ws : mix(cA.rgb,cB.rgb,gm);
  /* THE GROUND RENEWS ITSELF PIECE BY PIECE (3.40). Two finished pictures of the same crust differ in their fine
     grain, and mixed half and half both go soft: the whole globe blurred and sharpened again every five million
     years. Their broad tones still blend; the grain on them passes from one to the other place by place, at a time
     of each place's own, and is sharp before and after. */
  if(tone){                                    // the broad tone of the moment
    if(uFull.x<0.996){ vec4 s=seaBlue(texture2D(miniA,ua)); loA=mix(s,loA,uFull.x); }
    if(uFull.y<0.996){ vec4 s=seaBlue(texture2D(miniB,ub)); loB=mix(s,loB,uFull.y); }
    if(uWinDraw>0.5){ gl_FragColor=mix(loA,loB,gm); return; }       // and how much of it is land
  }
  vec3 lA=loA.rgb, lB=loB.rgb, lowNow=mix(lA,lB,gm);
  if(gm>0.002&&gm<0.998&&ws>1e-4&&uFull.x>0.996&&uFull.y>0.996){
    vec3 cp=mvDir(ua);
    float tn=clamp(0.5+1.5*(0.62*iceRag(cp*14.0+3.0)+0.38*iceRag(cp*41.0+11.0)),0.0,1.0)*0.70, gd=smoothstep(tn,tn+0.30,gm);
    float vA=(1.0-gd)*mA*rA, vB=gd*mB*rB, vs=vA+vB;
    if(vs>1e-4){ vec3 low=(lA*wA+lB*wB)/ws, sharp=low+((cA.rgb-lA)*vA+(cB.rgb-lB)*vB)/vs; col=mix(col,clamp(sharp,0.0,1.0),mA*mB); }
  }
  float alp=ws>1e-4?(cA.a*wA+cB.a*wB)/ws:mix(cA.a,cB.a,gm);
  if(uTileOn>0.5){
    ivec2 px=ivec2(gl_FragCoord.xy); vec4 tc=texelFetch(tile,px,0);
    if(tc.a>0.0){ col=clamp(col*(1.0-tc.a)+(lowNow-0.5)*tc.a+tc.rgb,0.0,1.0); alp=alp*(1.0-tc.a)+texelFetch(tileL,px,0).r; }
  }
  if(uSchem>0.001){
    float lum=dot(col,vec3(0.299,0.587,0.114));
    vec3 sc=(land<0.5)?vec3(0.16,0.28,0.40):vec3(0.86,0.83,0.74);
    sc*=(0.82+0.36*lum);
    col=mix(col,sc,uSchem);
  }
  if(uSchem<0.5 && uMapProj<0.5){
    // the sheet's own alpha says water; a frozen sea is water that shows white
    float sea=(1.0-smoothstep(0.55,0.90,alp))
             *(1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))));
    { float lo_=uv.x*2.0*PI-PI, la_=0.5*PI-uv.y*PI; gSeaP=vec3(cos(la_)*cos(lo_),sin(la_),cos(la_)*sin(lo_)); }
    col=sunAndAir(col,normalize(vVN),normalize(-vVP),sea);
  }
  gl_FragColor=vec4(col,1.0);
}
