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
const vec3 GT[42]=vec3[42](
  vec3(0.889,0.780,0.632),vec3(0.725,0.626,0.506),vec3(0.603,0.517,0.418),vec3(0.517,0.447,0.363),vec3(0.479,0.433,0.375),vec3(0.413,0.389,0.327),vec3(0.373,0.374,0.298),
  vec3(0.799,0.734,0.628),vec3(0.696,0.637,0.559),vec3(0.604,0.544,0.480),vec3(0.514,0.460,0.402),vec3(0.465,0.419,0.360),vec3(0.457,0.410,0.340),vec3(0.453,0.417,0.333),
  vec3(0.697,0.660,0.586),vec3(0.624,0.589,0.535),vec3(0.532,0.488,0.442),vec3(0.463,0.424,0.376),vec3(0.456,0.409,0.346),vec3(0.500,0.437,0.364),vec3(0.522,0.450,0.354),
  vec3(0.695,0.668,0.620),vec3(0.653,0.620,0.576),vec3(0.533,0.510,0.476),vec3(0.449,0.437,0.403),vec3(0.452,0.426,0.377),vec3(0.500,0.449,0.383),vec3(0.477,0.424,0.297),
  vec3(0.823,0.811,0.782),vec3(0.613,0.549,0.475),vec3(0.529,0.500,0.459),vec3(0.446,0.454,0.430),vec3(0.434,0.442,0.411),vec3(0.451,0.447,0.385),vec3(0.545,0.488,0.388),
  vec3(0.883,0.891,0.901),vec3(0.741,0.702,0.697),vec3(0.638,0.581,0.561),vec3(0.596,0.554,0.554),vec3(0.569,0.530,0.527),vec3(0.537,0.521,0.489),vec3(0.561,0.539,0.484));
/* The satellite's colour for ground of this warmth and cover, read off 2,674 squares of 28 km in 179 places (3.42,
   build/ground_color.py; the rows are -12, -3, 5, 12, 19 and 25 degrees, the columns a cover of 0, .12, .3, .5, .7, .87 and 1),
   with our own colour's mean for such ground taken out to the power 1-GEXP, so what is left of it is how this place differs. */
vec3 groundMean(vec3 c, float T, float h){
  float x=T<-3.0?(T+12.0)/9.0:T<5.0?1.0+(T+3.0)/8.0:T<12.0?2.0+(T-5.0)/7.0:T<19.0?3.0+(T-12.0)/7.0:4.0+(T-19.0)/6.0;
  float y=h<0.12?h/0.12:h<0.3?1.0+(h-0.12)/0.18:h<0.5?2.0+(h-0.3)/0.2:h<0.7?3.0+(h-0.5)/0.2:h<0.87?4.0+(h-0.7)/0.17:5.0+(h-0.87)/0.13;
  x=clamp(x,0.0,4.999); y=clamp(y,0.0,5.999); int i=int(x)*7+int(y); vec2 f=vec2(fract(x),fract(y));
  return mix(mix(GT[i],GT[i+1],f.y),mix(GT[i+7],GT[i+8],f.y),f.x);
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
  /* PLANTS OR BARE GROUND IS THE PIXEL'S CHOICE (3.42.1). It was the piece's: where the cover is half, half of the pieces were
     forest and half stone, and as a piece is round and 90 km wide, dry margins and the thin forests after a mass extinction
     were dotted with brown discs. Now each pixel takes its share of both, more of the forest's the greener its own colour is,
     and a little raggedness; only the kind of stone is still chosen a piece at a time. */
  float mid=4.0*w[5]*(1.0-w[5]), mp=clamp(w[5]+mid*(clamp(0.95*(c.g/max(c.r,0.05)-1.12),-0.5,0.5)+0.55*(vnoise3(mk/38.0+9.0)-0.5)+0.40*(vnoise3(mk/13.0+27.0)-0.5)+0.8*rag),0.0,1.0);
  for(int j=0;j<5;j++)w[j]/=max(1.0-w[5],0.001);
  /* The stones differ in their mean, and a brown one among pale ones was a brown disc on the Sahara: each is brought most of
     the way to the mean of what lies here, and keeps its own grain. */
  vec3 bm=vec3(0.0); float bw=1e-4; for(int j=1;j<5;j++)if(w[j]>0.01){ vec3 r=vec3(0.0); for(int v=0;v<6;v++)r+=GM[j*6+v]; bm+=r/6.0*w[j]; bw+=w[j]; } bm=max(bm/bw,vec3(0.05));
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
      float c1=c0+w[j], m=(j==0?1.0:smoothstep(c0-E,c0+E,k))-(j==4?0.0:smoothstep(c1-E,c1+E,k)); c0=c1; m=j==5?mp:m*smoothstep(0.0,0.03,w[j])*(1.0-mp); if(m<0.01)continue;
      float ca0=pieceCol(j,z,a,c,T,h-0.07), ca1=pieceCol(j,z,a,c,T,h+0.07), f=1.0;
      if(ca0!=ca1){ float H=h<0.675?0.55:0.80; f=smoothstep(H-0.07,H+0.07,h); }
      for(int v=0;v<2;v++){
        float col=v==0?ca1:ca0, mv=m*(v==0?f:1.0-f)*g; if(mv<0.002*g)continue;
        vec3 t=texture2DLodEXT(uLib,(vec2(col,5.0-float(j))+u)/6.0,lod).rgb;
        // a sand sea keeps the colour FRAG gave it and takes only the grain: a red piece beside a cream one showed as blots 90 km wide (3.36)
        vec3 gm=GM[j*6+int(col)]; acc+=(j==0 ? t/GM[int(col)]*sandC : t/gm*pow(j==5?gm:mix(gm,bm,0.7),vec3(GEXP)))*mv; sum+=mv;
      }
    }
  }
  return acc/sum;
}
/* WHOLE DESERTS (3.45). uSand holds twelve pieces of real desert, each 600 km wide (build/desert_atlas.py): dunes with the
   bare corridors round the rocks, sand feathering out down the wind, plateaus cut by sandy valleys, orange country grading to
   cream over a hundred km. They are strewn about 240 km apart, each turned until its dunes run along the wind of this place.
   Several overlie every point, and the one whose sand agrees best with how likely sand is here (P) shows: so the pieces meet
   along their own shores, and the rocks of one do not end in the open sand of the next. a: how much of it is sand. */
uniform sampler2D uSand;
const float DA[12]=float[12](1.05,1.00,0.47,3.06,1.84,0.75,0.68,0.77,0.52,0.42,3.09,2.56);
vec4 desertTiles(vec3 mk, float P, float wa, float lod){
  const float S=240.0; vec3 wob=vec3(vnoise3(mk/60.0+3.0),vnoise3(mk/60.0+17.0),vnoise3(mk/60.0+31.0))-0.5; wob+=0.5*(vec3(vnoise3(mk/17.0+5.0),vnoise3(mk/17.0+23.0),vnoise3(mk/17.0+37.0))-0.5);
  vec3 p=mk/S+500.0, pw=p+wob*0.30, b=floor(pw), up=normalize(mk), e=normalize(cross(up,vec3(0.13,0.97,0.21))), n=cross(up,e); vec4 acc=vec4(0.0); float sum=1e-28, want=mix(0.05,1.08,P);
  for(int i=0;i<27;i++){
    vec3 id=b+vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr; float g=1.0-dot(dv,dv)/1.40; if(g<=0.0)continue;
    float k=min(floor(hash3(id+71.7)*12.0),11.0), a=DA[int(k)]-wa+(hash3(id+93.1)-0.5)*0.5+(hash3(id+101.9)<0.5?0.0:3.14159265), sa=sin(a), ca=cos(a); vec3 d=(p-ctr)*S/600.0;
    vec2 u=vec2(dot(d,e),dot(d,n)); u=vec2(ca*u.x-sa*u.y,sa*u.x+ca*u.y)+0.5; u=1.0-abs(1.0-mod(u,2.0)); float m=0.002*exp2(lod); u=clamp(u,m,1.0-m);
    vec4 t=texture2DLodEXT(uSand,vec2(mod(k,4.0)+u.x,2.0-floor(k/4.0)+u.y)/vec2(4.0,3.0),lod); float o=t.a-want; g*=g*exp(-2.5*o*o); g*=g; g*=g; g*=g; g=max(g,1e-27); acc+=t*g; sum+=g;
  }
  return acc/sum;
}
/* THE GROUND CLOSE TO (3.46). uClose holds thirty-six pieces of wild land 31 km wide at 60 m (build/close_atlas.py), in the
   rows and columns of uLib: gullies, gravel fans, beds of rock standing on edge, single dunes, the crowns and clearings of a
   forest. Each is written as how it differs from its own surroundings over 2 km, so it adds to the ground of 3.32 what that
   cannot hold and changes no colour; CA is how strong each is. Laid as the rest is, points 13 km apart. Levels 5 and 6 only. */
uniform sampler2D uClose; uniform float uCl, uClod;
const float CA[36]=float[36](0.037,0.052,0.063,0.061,0.124,0.037,0.168,0.202,0.191,0.094,0.292,0.168,0.215,0.182,0.262,0.210,0.122,0.178,0.214,0.204,0.212,0.203,0.404,0.373,0.283,0.186,0.302,0.255,0.192,0.209,0.215,0.138,0.303,0.384,0.188,0.540);
vec3 closeTiles(vec3 mk, vec3 c, float T, float h, float dune, float lod){
  float w[6]; groundKinds(c,T,h,w); float bare=max(1.0-w[5],0.001); for(int j=0;j<5;j++)w[j]/=bare; w[0]=max(w[0],dune); float rest=0.001; for(int j=1;j<5;j++)rest+=w[j]; for(int j=1;j<5;j++)w[j]*=(1.0-w[0])/rest;
  float rag=(vnoise3(mk/5.3+61.0)-0.5)*0.5+(vnoise3(mk/1.7+83.0)-0.5)*0.35, mp=smoothstep(0.30,0.70,w[5]*(1.0-dune)+0.55*rag*step(0.02,w[5]));
  vec3 wob=vec3(vnoise3(mk/3.1+3.0),vnoise3(mk/3.1+17.0),vnoise3(mk/3.1+31.0))-0.5; wob+=0.5*(vec3(vnoise3(mk/1.1+5.0),vnoise3(mk/1.1+23.0),vnoise3(mk/1.1+37.0))-0.5);
  const float S=13.0; vec3 p=mk/S+700.0, pw=p+wob*0.36, b=floor(pw), up=normalize(mk), e=normalize(cross(up,vec3(0.13,0.97,0.21))), n=cross(up,e), acc=vec3(0.0); float sum=1e-12;
  for(int i=0;i<27;i++){
    vec3 id=b+vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr; float g=1.0-dot(dv,dv)/1.75; if(g<=0.0)continue; g*=g; g*=g; g*=g; g=max(g*g,1e-11);
    float k=hash3(id+71.7), a=hash3(id+93.1), z=hash3(id+113.5)*6.0, sa=sin(a*6.2832), ca=cos(a*6.2832); vec3 d=(p-ctr)*S/30.72;
    vec2 u=vec2(dot(d,e),dot(d,n)); u=vec2(ca*u.x-sa*u.y,sa*u.x+ca*u.y)+0.5; u=1.0-abs(1.0-mod(u,2.0)); float m=0.003*exp2(lod); u=clamp(u,m,1.0-m);
    int row=4; float at=0.0; for(int j=0;j<5;j++){ at+=w[j]; if(k<at){row=j;break;} }
    for(int v=0;v<2;v++){ float mv=g*(v==0?1.0-mp:mp); if(mv<0.004*g)continue; int j=v==0?row:5; float col=pieceCol(j,z,a,c,T,h);
      /* NO WORMS (3.49). Open woodland had one piece to itself, and it is the plainest of all: pale wet valleys that fork, 31 km of them. Laid every 13 km, each turned its
         own way, they covered a plain of 145 Ma with pale worms. Its crowns and clearings come from the two forests and the grassland now; the valleys are the carving's. */
      if(j==5&&col>1.5&&col<2.5)col=z<2.3?0.0:z<4.6?1.0:4.0;
      acc+=(texture2DLodEXT(uClose,(vec2(col,5.0-float(j))+u)/6.0,lod).rgb-0.5)*2.0*CA[j*6+int(col)]*mv; sum+=mv; }
  }
  return max(vec3(0.15),1.0+acc/sum);
}
/* REAL ICE (3.39). The same way of laying: points about 60 km apart, each with a
   piece turned its own way. A piece carries its own cracks and floes at their true
   size, so where two meet one simply ends, along a ragged line. row counts from
   the top of the library; km is how wide its pieces are. */
vec3 iceLay(vec3 mk, float row, float S, float lod, vec3 D){
  vec3 wob=vec3(vnoise3(mk/19.0+3.0),vnoise3(mk/19.0+17.0),vnoise3(mk/19.0+31.0))-0.5;
  wob+=0.6*(vec3(vnoise3(mk/5.0+5.0),vnoise3(mk/5.0+23.0),vnoise3(mk/5.0+37.0))-0.5);
  vec3 p=mk/S+300.0, pw=p+wob*0.42, b=floor(pw), up=normalize(mk), acc=vec3(0.0); float sum=1e-25;
  for(int i=0;i<27;i++){
    vec3 id=b+vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr;
    float g=1.0-dot(dv,dv)/1.75; if(g<=0.0)continue; g*=g; g*=g; g*=g; g*=g; g=max(g,1e-20);
    float c=min(floor(hash3(id+71.7)*4.0),3.0), k=row<0.5?100.0:row<1.5?(c<0.5?55.0:c>2.5?44.0:46.0):row<2.5?(c<0.5||c>2.5?110.0:c<1.5?59.0:46.0):(c<0.5?54.0:c<1.5?62.0:c<2.5?50.0:46.0);
    /* ICE FLOWS ONE WAY (3.46). Flow lines and drifts turned at random read as a scribble once one could stand close: a piece that has
       them lies along D, give or take ten degrees. */
    float a=hash3(id+93.1); bool al=row>1.5&&!(row>2.5&&c>1.5&&c<2.5); a=al?(a<0.5?a*0.7-0.175:3.1416+(a-0.5)*0.7-0.175)+(row>2.5&&c>0.5&&c<1.5?-0.35:0.0):a*6.2832; float sa=sin(a), ca=cos(a);
    vec3 e=al?normalize(cross(D,up)):normalize(cross(up,vec3(0.13,0.97,0.21))), n=cross(up,e), d=(p-ctr)*S/k;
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
vec3 iceTiles(vec3 mk, float k, float lod, vec3 Nc){
  /* the way the ice creeps: the sea's toward the equator, the land's along lines that bend over hundreds of km */
  vec3 up=normalize(mk), D=k<0.0&&dot(Nc,Nc)>0.5?Nc:normalize(cross(up,vec3(vnoise3(mk/900.0+3.0),vnoise3(mk/900.0+29.0),vnoise3(mk/900.0+53.0))-0.5+vec3(0.02,0.11,0.05)));
  float tw=(vnoise3(mk/310.0+61.0)-0.5)*1.3+(vnoise3(mk/95.0+19.0)-0.5)*0.45; D=normalize(D-up*dot(D,up)); D=D*cos(tw)+cross(up,D)*sin(tw);
  if(k<-2.5||k>1.5){ float bare=k<0.0?-k-3.0:k-2.0; vec3 q=vec3(0.0);
    if(bare<0.98)q+=iceLay(mk,2.0,64.0,lod,D)*(1.0-bare); if(bare>0.02){
      /* and the lines of its flow run on for tens of km, past every piece: noise drawn out along the way it creeps */
      float px=0.286*exp2(lod), s1=0.0, s2=0.0, s3=0.0; for(int i=-6;i<=6;i++){ float j=float(i), w6=0.5+0.5*cos(j*0.4488); s1+=w6*(vnoise3((mk+D*j*0.62)/0.9+11.0)-0.5); s2+=w6*(vnoise3((mk+D*j*1.8)/2.6+37.0)-0.5); s3+=w6*(vnoise3((mk+D*j*5.2)/7.5+71.0)-0.5); }
      float fl=clamp((s1*(1.0-smoothstep(0.25,0.6,px))+s2*(1.0-smoothstep(0.7,1.8,px))+0.9*s3*(1.0-smoothstep(2.0,5.0,px)))*0.15,-1.0,1.0)*mix(0.35,1.0,smoothstep(0.35,0.65,vnoise3(mk/60.0+5.0)));
      vec3 pc=mix(vec3(0.895),iceLay(mk+900.0,3.0,30.0,lod+0.7,D),0.42); q+=pc*(1.0+fl*vec3(0.115,0.085,0.062))*bare; }
    return q; }
  float c=clamp(-k-1.0,0.0,1.0), f=smoothstep(0.50,0.75,c+(vnoise3(mk/26.0+7.0)-0.5)*0.5+(vnoise3(mk/8.0+2.0)-0.5)*0.25); vec3 q=vec3(0.0);
  if(f<0.99)q+=iceLay(mk,1.0,38.0,lod,D)*(1.0-f); if(f>0.01)q+=iceLay(mk+500.0,0.0,70.0,lod,D)*f; return q;
}
/* THE SEA'S FLOOR (3.42, README 5.38). uFlE and uFlN hold how today's floor
   slopes to the east and to the north (build/sea_floor.py, from GEBCO), read at
   the place each piece of crust has today; uOc0 is how old that crust is today.
   Where the crust of an older age is gone, uFlib's pieces of real floor are laid
   as the ground is: ridge flanks turned with their crust, folds run along the
   trench at their true distance from it, canyons run down from the shelf edge.
   The answer is a slope, east and north, root-coded about the middle. */
uniform sampler2D uFlE, uFlN, uFlib, uOc0;
uniform float uAgeMa, uKm, uHave, uFlod;
uniform sampler2DArray uFine; uniform vec3 uFs[8];     // the same floor at 1.85 km in sheets of 22.5 degrees: which of them are on the card, and on which page
vec2 floorDec(vec2 c){ vec2 q=(c*255.0-128.0)/127.0; q*=smoothstep(0.004,0.02,abs(q)); return q*abs(q)*160.0; }
vec2 sphUv(vec3 d){ return vec2(atan(d.z,d.x)/6.2831853+0.5, 0.5-asin(clamp(d.y,-1.0,1.0))/3.14159265); }
/* one piece: row from the top, column, place in it, and how sharp */
vec2 libS(float row, float col, vec2 u, float lod){
  u=1.0-abs(1.0-mod(u,2.0)); float m=0.0015*exp2(lod); u=clamp(u,m,1.0-m); vec2 p=vec2(col+u.x,6.0-row+u.y)/vec2(8.0,7.0);
  return floorDec(vec2(texture2DLodEXT(uFlib,p,lod).r, texture2DLodEXT(uFlib,p+vec2(0.5,0.0),lod).r));
}
vec2 libFloor(vec3 mk, vec3 Ec, vec3 Nc, vec4 a, vec4 b, float lod, float fine, float sure){
  float age=a.x, z=a.z, K=a.w, S=b.x;
  float wT=b.y*smoothstep(-135.0,-95.0,S)*(1.0-smoothstep(30.0,58.0,S)), wS=K<900.0?(1.0-wT)*smoothstep(0.12,0.32,b.w)*smoothstep(-24.0,-14.0,K)*(1.0-smoothstep(2.0,9.0,K)):0.0;
  float deep=smoothstep(-900.0,-2600.0,z), q=(1.0-wT-wS)*deep, n1=vnoise3(mk/2300.0+11.0), n2=vnoise3(mk/1500.0+37.0);
  float known=step(0.0,age), old=smoothstep(35.0,95.0,age), slow=smoothstep(0.46,0.62,n1);
  float w[6]; w[0]=wT; w[1]=wS; float fab=q*known*(1.0-0.80*old); w[2]=fab*slow; w[3]=fab-w[2];
  float sm=(q-fab)*smoothstep(0.40,0.62,n2)*known; w[4]=sm; w[5]=q-fab-sm; float tot=wT+wS+q; if(tot<0.01)return vec2(0.0);
  vec3 wob=vec3(vnoise3(mk/21.0+3.0),vnoise3(mk/21.0+17.0),vnoise3(mk/21.0+31.0))-0.5; wob+=0.5*(vec3(vnoise3(mk/7.0+5.0),vnoise3(mk/7.0+23.0),vnoise3(mk/7.0+37.0))-0.5);
  const float P=118.0; vec3 p=mk/P+400.0, pw=p+wob*0.34, c0=floor(pw), up=normalize(mk); vec2 acc=vec2(0.0); float sum=1e-6;
  vec3 e0=normalize(cross(up,vec3(0.13,0.97,0.21))), n0=cross(up,e0);
  for(int i=0;i<27;i++){
    vec3 id=c0+vec3(mod(float(i),3.0),mod(floor(float(i)/3.0),3.0),floor(float(i)/9.0))-1.0;
    vec3 r=vec3(hash3(id+0.5),hash3(id+19.3),hash3(id+47.9)), ctr=id+0.5+(r-0.5)*0.8, dv=pw-ctr;
    float g=1.0-dot(dv,dv)/1.75; if(g<=0.0)continue; g*=g; g*=g*g*g;
    float k=hash3(id+71.7)*tot, h=hash3(id+93.1), col=floor(hash3(id+113.5)*3.999), fl=h<0.5?-1.0:1.0; vec3 d=(p-ctr)*P/307.2; float at=0.0; vec2 de=vec2(dot(d,Ec),dot(d,Nc));
    float plain=0.0;      // ridge pieces give way to the plain floor before their direction is lost (3.54)
  for(int j=0;j<6;j++){
      float a1=at+w[j], m=(j==0?1.0:smoothstep(at-0.05,at+0.05,k))-(j==5?0.0:smoothstep(a1-0.05,a1+0.05,k)); at=a1; m*=smoothstep(0.0,0.03,w[j])*g; if(j>=2&&j<5){ plain+=m*(1.0-sure); m*=sure; } if(j==5)m+=plain; if(m<1e-4)continue;
      float ang=j==0?b.z:a.y, amp=1.0, row; vec2 u; if(j>3)ang=h*6.2832;
      float ca=cos(ang), sa=sin(ang); u=j>3 ? vec2(dot(d,e0)*ca+dot(d,n0)*sa, dot(d,n0)*ca-dot(d,e0)*sa) : vec2(de.x*ca+de.y*sa, de.y*ca-de.x*sa); u.y*=fl;
      if(j==0){ row=hash3(id+7.7)<0.5?4.0:5.0; u=vec2(0.60+S/307.2, 0.5+u.y+(r.y-0.5)*0.3); }
      else if(j==1){ row=6.0; u=vec2(0.30-K/307.2, 0.5+u.y+(r.y-0.5)*0.4); }
      else{ row=float(j)-2.0; u+=0.5+(r.xy-0.5)*0.25; if(j<4)amp=mix(1.0,0.45,smoothstep(5.0,75.0,age)); if(j==2)amp*=0.9; }
      vec2 s=libS(row,col,u,lod); if(fine>0.5)s-=libS(row,col,u,fine); s.y*=fl;
      if(j>3){ vec3 t=e0*(s.x*ca-s.y*sa)+n0*(s.x*sa+s.y*ca); s=vec2(dot(t,Ec),dot(t,Nc)); } else s=vec2(s.x*ca-s.y*sa, s.x*sa+s.y*ca);
      acc+=s*m*amp; sum+=m;
    }
  }
  acc*=min(tot,1.0)/sum;
  /* FRACTURE ZONES. The scars that offsets of the ridge leave run along the way of spreading for a thousand km and more, and from orbit
     they are the plainest lines on the floor: noise drawn out along that way, and a trough beside a crest wherever it passes through nothing. */
  if(fine<0.5&&fab>0.02){ fab*=sure;
    vec3 A=Ec*cos(a.y)+Nc*sin(a.y), B=Nc*cos(a.y)-Ec*sin(a.y); float v0=0.0, v1=0.0; const float H=14.0;
    for(int i=-5;i<=5;i++){ vec3 m=(mk+A*float(i)*85.0)/92.0+71.0; float w5=1.0-abs(float(i))/6.5; v0+=w5*(vnoise3(m-B*H/184.0)-0.5); v1+=w5*(vnoise3(m+B*H/184.0)-0.5); }
    float gr=(v1-v0)/H, dk=0.5*(v0+v1)/(abs(gr)>1e-4?gr:1e-4), wk=max(5.0,1.3*4.886*exp2(lod-3.03)), x=dk/wk, keep=smoothstep(0.007,0.020,abs(gr))*smoothstep(0.30,0.55,vnoise3(mk/420.0+91.0));
    float sl=fab*keep*mix(70.0,30.0,smoothstep(10.0,90.0,age))*sqrt(5.0/wk)*(x*1.65*exp(-0.5*x*x)-(x-2.4)*0.8*exp(-0.5*(x-2.4)*(x-2.4)));
    acc+=sl*vec2(-sin(a.y),cos(a.y));
  }
  return acc;
}
vec3 crustAt(vec2 v){ return texture2D(uP0,uCell[2]+clamp(v,0.004,0.996)*uCs).xyz; }
/* the place on the crust, evened between the cells it was read at */
vec3 crustFine(vec2 v, float n){ vec2 q=v*n-0.5, f=fract(q); q=(floor(q)+0.5)/n; float s=1.0/n; vec3 a=crustAt(q), b=crustAt(q+vec2(s,0.0)), c=crustAt(q+vec2(0.0,s)), d=crustAt(q+s);
  float far=6.0*uKm; if(distance(a,b)>far||distance(a,c)>far||distance(a,d)>far)return f.y<0.5?(f.x<0.5?a:b):(f.x<0.5?c:d); return mix(mix(a,b,f.x),mix(c,d,f.x),f.y); }
vec3 seaFloor(vec4 a, vec4 b, vec2 v, float spread){
  float s=1.5/uHave; vec3 c=crustFine(v,uHave), x1=crustAt(v+vec2(s,0.0)), x0=crustAt(v-vec2(s,0.0)), y1=crustAt(v+vec2(0.0,s)), y0=crustAt(v-vec2(0.0,s)), c1=crustAt(v);
  vec3 N=distance(y1,y0)<8.0*uKm?y1-y0:distance(y1,c1)<5.0*uKm?y1-c1:c1-y0, up=normalize(c); N=normalize(N-up*dot(N,up)+vec3(1e-6)); vec3 E=distance(x1,x0)<8.0*uKm?x1-x0:distance(x1,c1)<5.0*uKm?x1-c1:c1-x0; E=dot(cross(N,up),E)<0.0?-cross(N,up):cross(N,up);
  /* today's floor, turned with its crust; only where that crust is as old today as it should be */
  vec2 uv=sphUv(up); vec3 oc=texture2DLodEXT(uOc0,uv,0.0).rgb; float have=length(oc.gb*2.0-1.0)>0.25?2.5*(exp(oc.r*3.0819)-1.0)*3.7065:-1.0, A=uAgeMa;
  float wr=a.x>=0.0&&have>=0.0 ? 1.0-smoothstep(10.0,26.0,abs(have-(a.x+A))) : 1.0-smoothstep(4.0,25.0,abs(A)); if(abs(A)<1.0)wr=1.0;
  vec3 e0=normalize(vec3(-up.z,0.0,up.x)), n0=normalize(vec3(0.0,-1.0,0.0)+up*up.y); float lod=max(0.0,uFlod);
  vec2 f=floorDec(vec2(texture2DLodEXT(uFlE,uv,lod).r,texture2DLodEXT(uFlN,uv,lod).r)), g=vec2(uv.x*16.0,(1.0-uv.y)*8.0), gi=floor(g), gt=(5.0+fract(g)*1350.0)/1360.0; float full=3.03;
  for(int i=0;i<8;i++)if(uFs[i].z>=0.0&&abs(uFs[i].x-gi.x)+abs(uFs[i].y-gi.y)<0.1){ gt.y=1.0-gt.y; f=floorDec(vec2(textureLod(uFine,vec3(gt,uFs[i].z),0.0).r,textureLod(uFine,vec3(gt,uFs[i].z+1.0),0.0).r)); full=1.63; }
  vec3 t=e0*f.x+n0*f.y; f=vec2(dot(t,E),dot(t,N));
  float l2=max(0.0,uFlod+3.03);
  float sure=smoothstep(0.25,0.70,spread);
  vec2 o=f*wr; if(wr<0.99)o+=libFloor(c,E,N,a,b,l2,0.0,sure)*(1.0-wr); if(wr>0.01&&l2<full-0.45)o+=libFloor(c,E,N,a,b,l2,full,sure)*wr*0.6;
  o*=1.0+0.30*clamp(l2-0.8,0.0,3.2);       // seen from farther out the slopes average away, and the light has to be steeper to say as much
  o=clamp(o,-158.0,158.0); return vec3(0.50196+0.49804*sign(o)*sqrt(abs(o)/160.0),wr);
}
void main(){
  vec2 vc=clamp(vUv,0.0016,0.9984); vec4 a=texture2D(uP0,uCell[0]+vc*uCs), b=texture2D(uP0,uCell[1]+vc*uCs), c=texture2D(uP0,uCell[2]+vc*uCs);
  vec3 q=vec3(1.0), ml=b.a>0.5&&b.a<1.5&&uHave>0.0?crustFine(vUv,uHave):c.xyz;      // the facts are half as fine as the tile: read as they stood, the real ground was laid in blocks of two by two (3.49)
  if(b.a>1.5||b.a<-0.5){ vec3 mi=uHave>0.0?crustFine(vUv,uHave):c.xyz, Nc=vec3(0.0);
    if(b.a<-2.5){ vec3 y1=crustAt(vUv+vec2(0.0,0.12)), y0=crustAt(vUv-vec2(0.0,0.12)); Nc=y1-y0; Nc=dot(Nc,Nc)>1e-6&&length(Nc)<uKm*60.0?normalize(Nc):vec3(0.0); }
    q=iceTiles(mi,b.a,max(0.0,uLod+1.22),Nc); }
  else if(b.a>0.5){ float dune=0.0; gRugG=a.w; gErg=a.z; float hj=clamp(a.y+(vnoise3(ml/55.0+9.0)-0.5)*0.34+(vnoise3(ml/16.0+4.0)-0.5)*0.22,0.0,1.0); q=groundTiles(ml,b.rgb,a.x,mix(a.y,hj,step(0.12,a.y)),uLod)/groundMean(b.rgb,a.x,a.y*uVegG);
    float P=mod(floor(c.a),128.0)/100.0, D=floor(c.a/128.0)/15.0; if(P>0.004||D>0.01){ vec4 d=desertTiles(ml,P,fract(c.a)*6.2831853,max(0.0,uLod+0.19)); float cold=smoothstep(11.0,2.0,a.x), w=max(smoothstep(0.10,0.45,P+(d.a-0.5)*0.55)*smoothstep(0.0,0.05,P), 0.9*D);
      vec3 x=clamp((d.rgb-vec3(0.640,0.545,0.440))*1.22+vec3(0.645,0.545,0.436),0.05,1.0)*mix(vec3(1.0),vec3(0.98,1.06,1.16),cold)*mix(vec3(1.0),vec3(1.0,0.80,0.66),smoothstep(1.75,2.5,b.r/max(b.b,0.05)));      // the plains of Central Asia are greyer, and the sand of an old craton is brick red
      q=mix(q, x/pow(clamp(b.rgb,0.02,1.0),vec3(1.0-GEXP))/groundMean(b.rgb,a.x,a.y*uVegG), w); dune=w; }
    if(uCl>0.0)q*=mix(vec3(1.0),closeTiles(ml,b.rgb,a.x,a.y,dune,uClod),uCl); }
  else if(uHave>0.0){ gl_FragColor=vec4(seaFloor(a,b,vUv,c.a),0.0); return; }
  gl_FragColor=vec4(sqrt(clamp(q/3.0,0.0,1.0)),1.0);
}
