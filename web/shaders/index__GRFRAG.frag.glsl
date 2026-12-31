/* THE REAL GROUND, LAID (3.32). uLib holds thirty-six pieces of the real world
   256 km wide, seen by Sentinel-2 (build/ground_atlas.py): rows from the top
   sand, hot rock, rugged dry land, cold dry land, red semi-arid land, plants.
   The crust is strewn with points about 90 km apart, each laying down a piece
   turned its own way, and where pieces meet the stronger one wins along a
   ragged line. Written as the ratio to groundMean, root-coded over 3, into the
   fourth plane of the carved view; FRAG multiplies it in. */
precision highp float; precision highp int;
varying vec2 vUv;
uniform sampler2D uIce;   // sixteen pieces of real ice (build/ice_atlas.py): closed pack, loose pack, the snow of a sheet, bare ice
uniform sampler2D uLib, uP0;   // the pieces; a sheet of cells holding, three a tile: T, cover, sand, ruggedness; our colour, land; the place on the crust, km
uniform vec2 uCell[3]; uniform float uCs;
uniform float uVegG, uLod;
float gRugG=0.0, gErg=0.0;
const float GEXP=0.60;
const vec3 GM[36]=vec3[36](vec3(0.703,0.595,0.483),vec3(0.719,0.571,0.440),vec3(0.553,0.357,0.265),vec3(0.575,0.519,0.441),vec3(0.544,0.471,0.392),vec3(0.651,0.522,0.428),vec3(0.546,0.465,0.392),vec3(0.520,0.451,0.384),vec3(0.582,0.501,0.423),vec3(0.707,0.615,0.509),vec3(0.486,0.431,0.381),vec3(0.603,0.524,0.452),vec3(0.567,0.510,0.447),vec3(0.515,0.476,0.419),vec3(0.469,0.425,0.379),vec3(0.519,0.461,0.405),vec3(0.511,0.457,0.409),vec3(0.557,0.492,0.429),vec3(0.495,0.440,0.376),vec3(0.581,0.531,0.464),vec3(0.523,0.464,0.392),vec3(0.491,0.425,0.365),vec3(0.385,0.332,0.274),vec3(0.426,0.374,0.320),vec3(0.556,0.437,0.348),vec3(0.399,0.308,0.236),vec3(0.530,0.441,0.366),vec3(0.442,0.369,0.300),vec3(0.534,0.420,0.340),vec3(0.473,0.402,0.341),vec3(0.208,0.264,0.217),vec3(0.220,0.276,0.237),vec3(0.262,0.284,0.235),vec3(0.274,0.265,0.235),vec3(0.400,0.358,0.308),vec3(0.306,0.282,0.234));
float hash3(vec3 p){ p=fract(p*0.1031); p+=dot(p,p.zyx+31.32); return fract((p.x+p.y)*p.z); }
float vnoise3(vec3 x){ vec3 i=floor(x), f=fract(x); f=f*f*(3.0-2.0*f);
  return mix(mix(mix(hash3(i),hash3(i+vec3(1,0,0)),f.x),mix(hash3(i+vec3(0,1,0)),hash3(i+vec3(1,1,0)),f.x),f.y),
             mix(mix(hash3(i+vec3(0,0,1)),hash3(i+vec3(1,0,1)),f.x),mix(hash3(i+vec3(0,1,1)),hash3(i+vec3(1,1,1)),f.x),f.y),f.z); }
/* How much of each kind of ground lies here: sand, hot rock, rugged, cold, red; plants. */
void groundKinds(vec3 c, float T, float h, out float w[6]){
  float cold=smoothstep(11.0,2.0,T), rug=smoothstep(0.05,0.22,gRugG), red=smoothstep(1.55,2.15,c.r/max(c.b,0.05))*(1.0-0.7*cold), bare=1.0-uVegG*smoothstep(0.10,0.55,h);
  float sand=smoothstep(0.15,0.55,gErg)*bare, q=bare-sand;
  w[0]=sand; w[3]=q*cold; q*=1.0-cold; w[4]=q*red*0.8; q-=w[4]; w[2]=q*rug*0.75; w[1]=q-w[2]; w[5]=1.0-bare;
}
vec3 sandMean(float cold, float redS){return mix(mix(vec3(0.801,0.708,0.619),vec3(0.701,0.539,0.451),redS*0.8), vec3(0.706,0.656,0.591), cold);}
/* The satellite's mean colour for this mixture, to the power GEXP. */
vec3 groundMean(vec3 c, float T, float h){
  float w[6]; groundKinds(c,T,h,w);
  float cold=smoothstep(11.0,2.0,T), redS=smoothstep(2.0,2.7,c.r/max(c.b,0.05));
  vec3 sd=sandMean(cold,redS);
  vec3 pl=mix(mix(vec3(0.577,0.540,0.493),vec3(0.448,0.470,0.419),smoothstep(0.24,0.82,h)), vec3(0.397,0.457,0.411), smoothstep(0.70,0.95,h));
  pl=mix(pl, mix(vec3(0.491,0.468,0.419),vec3(0.440,0.455,0.415),smoothstep(0.5,0.9,h)), smoothstep(12.0,3.0,T));
  return sd*w[0]+vec3(0.716,0.657,0.596)*w[1]+vec3(0.679,0.637,0.591)*w[2]+vec3(0.647,0.601,0.546)*w[3]+vec3(0.650,0.573,0.505)*w[4]+pl*w[5];
}
/* Which piece of a kind: the sand and the plants have their own by warmth, wetness and colour. */
float pieceCol(int row, float z, float a, vec3 c, float T, float h){
  if(row==0){ float cold=smoothstep(11.0,2.0,T); return a<cold ? (z<3.0?3.0:4.0) : (c.r/max(c.b,0.05)>2.0+0.7*fract(z*7.0) ? 2.0 : (z<2.0?0.0:z<4.0?1.0:5.0)); }
  if(row==5) return T<4.0 ? (h>0.55?3.0:5.0) : h<0.55 ? 4.0 : h<0.80 ? 2.0 : (z<3.0?0.0:1.0);
  return floor(z);
}
vec3 groundTiles(vec3 mk, vec3 c, float T, float h, float lod){
  float w[6]; groundKinds(c,T,h,w); vec3 sandC=sandMean(smoothstep(11.0,2.0,T),smoothstep(2.0,2.7,c.r/max(c.b,0.05)));
  vec3 wob=vec3(vnoise3(mk/21.0+3.0),vnoise3(mk/21.0+17.0),vnoise3(mk/21.0+31.0))-0.5;
  wob+=0.5*(vec3(vnoise3(mk/7.0+5.0),vnoise3(mk/7.0+23.0),vnoise3(mk/7.0+37.0))-0.5);
  /* WHERE ONE KIND GIVES WAY TO THE NEXT (3.34). The choice is made for every
     pixel from fields 10 km coarse, and a hard choice drew their stairs as
     flat patches with square corners. The line is now ragged at the scale of
     fields and gullies, and one ground thins into the other across it. */
  float rag=(vnoise3(mk/9.0+61.0)-0.5)*0.20+(vnoise3(mk/3.1+83.0)-0.5)*0.12; T+=rag*9.0;
  const float S=92.0; vec3 p=mk/S+200.0, pw=p+wob*0.34, b=floor(pw); vec3 up=normalize(mk), acc=vec3(0.0); float sum=1e-5;
  for(int i=0;i<27;i++){
    vec3 o=vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0, id=b+o;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr;
    float g=1.0-dot(dv,dv)/1.75; if(g<=0.0)continue; g*=g; g*=g*g;   // far enough that no place is left without a piece
    float k=hash3(id+71.7)+rag, a=hash3(id+93.1), z=hash3(id+113.5)*6.0;
    float sa=sin(a*6.2832), ca=cos(a*6.2832); vec3 e=normalize(cross(up,vec3(0.13,0.97,0.21))), n=cross(up,e), d=(p-ctr)*S/256.0;
    vec2 u=vec2(dot(d,e),dot(d,n)); u=vec2(ca*u.x-sa*u.y,sa*u.x+ca*u.y)+0.5+(r.xy-0.5)*0.10;
    u=clamp(u,0.012*exp2(lod),1.0-0.012*exp2(lod));
    float c0=0.0; const float E=0.09;
    for(int j=0;j<6;j++){
      float c1=c0+w[j], m=(j==0?1.0:smoothstep(c0-E,c0+E,k))-(j==5?0.0:smoothstep(c1-E,c1+E,k)); c0=c1; m*=smoothstep(0.0,0.03,w[j]); if(m<0.01)continue;
      float ca0=pieceCol(j,z,a,c,T,h-0.07), ca1=pieceCol(j,z,a,c,T,h+0.07), f=1.0;
      if(ca0!=ca1){ float H=h<0.675?0.55:0.80; f=smoothstep(H-0.07,H+0.07,h); }
      for(int v=0;v<2;v++){
        float col=v==0?ca1:ca0, mv=m*(v==0?f:1.0-f)*g; if(mv<0.002*g)continue;
        vec3 t=texture2DLodEXT(uLib,(vec2(col,5.0-float(j))+u)/6.0,lod).rgb;
        // a sand sea keeps the colour FRAG gave it and takes only the grain: a red piece beside a cream one showed as blots 90 km wide (3.36)
        acc+=(j==0 ? t/GM[int(col)]*sandC : t*pow(GM[j*6+int(col)],vec3(GEXP-1.0)))*mv; sum+=mv;
      }
    }
  }
  return acc/sum;
}
/* REAL ICE (3.39). The same way of laying: points about 60 km apart, each with a
   piece turned its own way. A piece carries its own cracks and floes at their true
   size, so where two meet one simply ends, along a ragged line. row counts from
   the top of the library; km is how wide its pieces are. */
vec3 iceLay(vec3 mk, float row, float S, float lod){
  vec3 wob=vec3(vnoise3(mk/19.0+3.0),vnoise3(mk/19.0+17.0),vnoise3(mk/19.0+31.0))-0.5;
  wob+=0.6*(vec3(vnoise3(mk/5.0+5.0),vnoise3(mk/5.0+23.0),vnoise3(mk/5.0+37.0))-0.5);
  vec3 p=mk/S+300.0, pw=p+wob*0.42, b=floor(pw), up=normalize(mk), acc=vec3(0.0); float sum=1e-25;
  for(int i=0;i<27;i++){
    vec3 id=b+vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr;
    float g=1.0-dot(dv,dv)/1.75; if(g<=0.0)continue; g*=g; g*=g; g*=g; g*=g; g=max(g,1e-20);
    float c=min(floor(hash3(id+71.7)*4.0),3.0), k=row<0.5?100.0:row<1.5?(c<0.5?55.0:c>2.5?44.0:46.0):row<2.5?(c<0.5||c>2.5?110.0:c<1.5?59.0:46.0):(c<0.5?33.0:c<1.5?42.0:c<2.5?31.0:27.0);
    float a=hash3(id+93.1)*6.2832, sa=sin(a), ca=cos(a); vec3 e=normalize(cross(up,vec3(0.13,0.97,0.21))), n=cross(up,e), d=(p-ctr)*S/k;
    float l=max(0.0,lod+log2(110.0/k));
    vec2 u=vec2(dot(d,e),dot(d,n)); u=vec2(ca*u.x-sa*u.y,sa*u.x+ca*u.y)+0.5+(r.xy-0.5)*0.2; u=1.0-abs(1.0-mod(u,2.0));     // past its edge a piece is mirrored
    float m=0.004*exp2(l); u=clamp(u,m,1.0-m);
    acc+=texture2DLodEXT(uIce,(vec2(c,3.0-row)+u)/4.0,l).rgb*g; sum+=g;
  }
  return acc/sum;
}
/* what the ice here is, from the second fact's fourth number: under 0 the sea's (its closeness, from -1 loose to -2
   closed; -3 to -4 a sea glacier, bare toward -4), over 1.5 the land's (2 snow to 3 bare). Pictures, where the
   ground below writes ratios: FRAG knows which it reads. */
vec3 iceTiles(vec3 mk, float k, float lod){
  if(k<-2.5||k>1.5){ float bare=k<0.0?-k-3.0:k-2.0; vec3 q=vec3(0.0);
    if(bare<0.98)q+=iceLay(mk,2.0,64.0,lod)*(1.0-bare); if(bare>0.02)q+=iceLay(mk+900.0,3.0,30.0,lod)*bare; return q; }
  float c=clamp(-k-1.0,0.0,1.0), f=smoothstep(0.50,0.75,c+(vnoise3(mk/26.0+7.0)-0.5)*0.5+(vnoise3(mk/8.0+2.0)-0.5)*0.25); vec3 q=vec3(0.0);
  if(f<0.99)q+=iceLay(mk,1.0,38.0,lod)*(1.0-f); if(f>0.01)q+=iceLay(mk+500.0,0.0,70.0,lod)*f; return q;
}
void main(){
  vec4 a=texture2D(uP0,uCell[0]+vUv*uCs), b=texture2D(uP0,uCell[1]+vUv*uCs), c=texture2D(uP0,uCell[2]+vUv*uCs);
  vec3 q=vec3(1.0);
  if(b.a>1.5||b.a<-0.5) q=iceTiles(c.xyz,b.a,max(0.0,uLod+1.22));
  else if(b.a>0.5){ gRugG=a.w; gErg=a.z; float hj=clamp(a.y+(vnoise3(c.xyz/55.0+9.0)-0.5)*0.34+(vnoise3(c.xyz/16.0+4.0)-0.5)*0.22,0.0,1.0); q=groundTiles(c.xyz,b.rgb,a.x,mix(a.y,hj,step(0.12,a.y)),uLod)/groundMean(b.rgb,a.x,a.y); }
  gl_FragColor=vec4(sqrt(clamp(q/3.0,0.0,1.0)),1.0);
}
