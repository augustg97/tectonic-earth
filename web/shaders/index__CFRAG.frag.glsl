precision highp float;
/* THE CLOUD LAYER (the Atlas port, 2026-09-07): NASA's Blue Marble cloud
   field, moving. The old shell composed clouds from the rainfall field and
   noise; this one samples a 4096x2048 scalar derivative of NASA's cloud-only
   composite (NASA/Goddard Space Flight Center, image by Reto Stoeckli;
   web/imagery/nasa-clouds.json carries the provenance) as ONE continuous
   field in coherent transport -- 0.004 radians per weather second, a
   bounded latitude shear and gently varying deformation, never accumulated
   strain and never a crossfade between phases, which is what keeps fronts
   connected and storms single. The selected era adapts it: the shared
   elevation and rainfall pair gives a land mask and a broad land-normalised
   wetness that modulates optical depth gently, and uEra shifts the
   arrangement. Rainfall is land-only, so an ocean zero is never read as
   dryness. This is satellite-derived visual structure with illustrative
   climate adaptation, not reconstructed weather for any date.

   Its own samplers, separate from the terrain shader's sixteen: the pair's
   elevation (the terrain's own uniform objects, so the clouds can only ever
   see the world the ground shows), what the ground does to the air over some
   hundreds of kilometres (uSky, index__SKYFRAG, 3.40), the noise lattice (uNz,
   shared, injected at the marker below) and the cloud image. uRainReady is
   1 only while the rainfall bound matches the elevation bound; otherwise a
   neutral wetness stands in and no fallback ever reaches the terrain's
   uniforms. uTemp is the era's temperature PARAMETER (-1..1, present -0.55),
   not a temperature in degrees. uCloudDetailBlend fades the image in from
   the noise fallback as it arrives; uCloud is the final visibility (fade and
   close-view attenuation); uShadow selects the shadow pass; uCloudMap maps
   the Mollweide plane. Derivatives (dFdx/dFdy) shape the billows, so the
   material must enable them. */
uniform sampler2D uSky,elevA,elevB,uNz,uCloudDetail;
uniform float mixf,uWeatherTime,uCloud,uShadow,uCloudMap,uMapLon,uRainReady,uEra,uTemp;
uniform float uSnowball;   // the era's ice line at the equator (1) damps the whole deck: a frozen ocean feeds little cloud
uniform float uCloudDetailBlend;
/* THE WEATHER (3.17): x the wind's speed (0 restores the 3.16 rigid drift,
   ?wind=), y the renewal cycle in weather seconds (?wcyc=), z orographic
   cloud (?orog=), w marine stratocumulus (?scu=). */
uniform vec4 uWind;
varying vec2 vUv;varying vec3 vN;varying vec3 vVP;
/*@air*/
const float PI=3.14159265359;
/*@cnoise*/
vec3 sphere(float lon,float lat){return vec3(cos(lat)*cos(lon),sin(lat),cos(lat)*sin(lon));}
/* Land on a ramp across the continental slope (-2,500 m to +300 m): where a storm finds deep water. */
float deckLand(vec2 q){
  q=vec2(fract(q.x),clamp(q.y,0.001,0.999));
  float a=texture2D(elevA,q).r*2.0-1.0;
  float h=sign(a)*a*a*8000.0;
  if(mixf>0.00001){ float b=texture2D(elevB,q).r*2.0-1.0; h=mix(h,sign(b)*b*b*8000.0,mixf); }
  return smoothstep(-2500.0,300.0,h);
}
/* CLOUD UP CLOSE (3.34). The observed sky holds a point every 10 km, and from
   1,000 km up that is a smear. Between the points the edge of a cloud is worn
   into the lobes and streets clouds have, 30 km down to 2, each size only once
   the screen can hold it. It rides the piece of sky it belongs to, so it moves
   as the cloud moves. gPx is the pixel in km. */
uniform float uCloudFine;
float gPx=99.0;
float fh(vec3 p){p=fract(p*0.1031);p+=dot(p,p.zyx+31.32);return fract((p.x+p.y)*p.z);}
float fn3(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.0-2.0*f);
  return mix(mix(mix(fh(i),fh(i+vec3(1,0,0)),f.x),mix(fh(i+vec3(0,1,0)),fh(i+vec3(1,1,0)),f.x),f.y),
             mix(mix(fh(i+vec3(0,0,1)),fh(i+vec3(1,0,1)),f.x),mix(fh(i+vec3(0,1,1)),fh(i+vec3(1,1,1)),f.x),f.y),f.z);}
float cloudFineP(vec3 p){
  if(gPx>4.5||uCloudFine<=0.0)return 0.0;
  p+=(vec3(fn3(p/41.0),fn3(p/41.0+17.0),fn3(p/41.0+31.0))-0.5)*26.0;
  float s=0.0,a=0.42,L=27.0;
  for(int i=0;i<5;i++){
    float k=smoothstep(0.55,0.22,gPx/L); if(k<=0.0)break;
    float n=fn3(p/L+float(i)*7.3); s+=a*k*(i==0?2.3*(n-0.5):mix(2.0*(n-0.5),3.4*abs(n-0.5)-0.46,0.6));   // heaps with creases between them
    L*=0.50; a*=0.72;
  }
  return s*uCloudFine*smoothstep(4.5,1.6,gPx);
}
float cloudFine(vec2 q){ return cloudFineP(sphere((q.x-0.5)*2.0*PI,(q.y-0.5)*PI)*6371.0+9000.0); }
float gFine=0.0;                       // the sky's own, once a pixel: fineSky() below
/* The observed density with that wear on it: most at the edge, little in a solid sheet or a clear sky. */
float wearOn(float raw,float fine){ return clamp(raw+fine*0.62*smoothstep(0.02,0.30,raw)*(1.0-0.55*smoothstep(0.55,0.95,raw)),0.0,1.0); }
float worn(float raw,vec2 q){ return wearOn(raw,cloudFine(q)); }
vec2 satelliteWeather(float lon,float lat,float gain,float lo0){
  // One unbroken observed cloud field preserves real fronts, spirals and
  // clear slots. Only bounded residual flow deforms it; strain cannot grow.
  float t=uWeatherTime;
  float sourceLon=lon-mod(t*0.0040,2.0*PI)+sin(uEra*0.003)*0.9;
  vec3 p=sphere(sourceLon,lat);
  vec3 seed=vec3(7.0,19.0,11.0)+uEra*0.001;
  float n0=cn(p*2.0+seed)-0.5;
  float n1=cn(p*2.0+seed+vec3(11.0,7.0,19.0))-0.5;
  float belt=smoothstep(0.384,0.785,abs(lat));
  float shear=mix(-1.0,1.0,belt)*0.060*sin(t*0.017);
  float bend=0.045*n0*sin(t*0.023+1.4);
  float lift=0.045*cos(lat)*n1*sin(t*0.019+0.7);
  // Keep longitude unwrapped for continuous mip derivatives at the dateline.
  vec2 q=vec2((sourceLon+shear+bend)/(2.0*PI)+0.5,(lat+lift)/PI+0.5);
  float raw=worn(texture2D(uCloudDetail,q).r,q);
  float broad=texture2D(uCloudDetail,q,2.0).r;
  float d=smoothstep(lo0,0.98,raw);
  float tau=2.8*pow(d,1.25)*gain;
  float height=pow(max(broad,0.0),1.4)*gain;
  return vec2(tau,height);
}
/* THE WIND THE DECK RIDES (3.17), east and north in radians of arc per
   weather second. Until 3.16 the whole field turned east as one rigid shell,
   so tropical cloud ran with the westerlies and nothing ever sheared, swirled
   or converged. The surface circulation of a rotating planet has three
   bands -- the trades blowing west and converging on the equatorial trough,
   the westerlies peaking near 45 degrees, weak polar easterlies -- and the
   storms of the westerly belt turn inside them. The eddies are the curl of a
   drifting stream function, so they swirl without piling cloud up. */
float whash(float n){return fract(sin(n*12.9898+78.233)*43758.5453);}
/* THE STREAM FUNCTION IS ANALYTIC (3.19). It was the lattice noise cn()
   differenced over 0.03 rad -- and cn interpolates inside the texture unit,
   whose bilinear weights carry 8 bits of sub-texel position, so the noise is
   a fine staircase and a short difference of it is a spike train. Scaled by
   a whole renewal cycle of travel, neighbouring pixels read winds that moved
   their cloud tens of kilometres apart: the brickwork of short dashes over
   the eastern United States. Value noise evaluated in arithmetic, with its
   exact gradient (xyz) beside its value (w), has no staircase to amplify. */
float wh(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}
vec4 wnoise(vec3 x){
  vec3 i=floor(x),f=fract(x),u=f*f*(3.0-2.0*f),du=6.0*f*(1.0-f);
  float a=wh(i),b=wh(i+vec3(1.0,0.0,0.0)),c=wh(i+vec3(0.0,1.0,0.0)),d=wh(i+vec3(1.0,1.0,0.0));
  float e=wh(i+vec3(0.0,0.0,1.0)),g=wh(i+vec3(1.0,0.0,1.0)),h=wh(i+vec3(0.0,1.0,1.0)),m=wh(i+vec3(1.0,1.0,1.0));
  float k1=b-a,k2=c-a,k3=e-a,k4=a-b-c+d,k5=a-c-e+h,k6=a-b-e+g,k7=-a+b+c-d+e-g-h+m;
  float v=a+k1*u.x+k2*u.y+k3*u.z+k4*u.x*u.y+k5*u.y*u.z+k6*u.z*u.x+k7*u.x*u.y*u.z;
  vec3 dv=du*vec3(k1+k4*u.y+k6*u.z+k7*u.y*u.z,k2+k5*u.z+k4*u.x+k7*u.z*u.x,k3+k6*u.x+k5*u.y+k7*u.x*u.y);
  return vec4(dv,v);
}
/* THE SKY FOLLOWS THE CLIMATE (3.29). Until now a hothouse, today and an ice
   age wore the same three bands. In a warm world the tropical overturning
   reaches further from the equator, so the dry highs and the storm tracks
   stand closer to the poles; in a cold one everything draws in. bandLat turns
   a latitude into the present-day latitude with the same weather, and the
   winds, the bands and the borrowed cloud field are all read there, so the
   storms themselves move and nothing is masked. gHot: 0 today to 1 in the
   hothouse of 90 or 50 Ma; gIcy: 0 today to 1 at the depth of an ice age. */
float gHot=0.0,gIcy=0.0;
float bandLat(float lat){
  float d=abs(degrees(lat));
  d-=(6.0*gHot-4.0*gIcy)*smoothstep(6.0,42.0,d)*(1.0-smoothstep(58.0,88.0,d));
  return radians(d)*sign(lat);
}
vec2 windAt(float lon,float lat,float t){
  float d=abs(degrees(bandLat(lat)));
  float u=mix(-0.42,1.0,smoothstep(16.0,30.0,d));
  u=mix(u,-0.22,smoothstep(58.0,72.0,d))*min(1.0,cos(lat)/0.30);     // the wind goes round the pole and is still at it
  float v=-sign(lat)*0.16*smoothstep(1.0,7.0,d)*(1.0-smoothstep(14.0,28.0,d));
  float storm=0.35+0.65*exp(-pow((d-48.0)/16.0,2.0));
  float lp=lon-t*0.0035;
  vec4 n=wnoise(sphere(lp,lat)*2.4+vec3(5.3,11.7,2.9));
  // the stream function's gradient per radian of arc, east and north
  vec2 g=2.4*vec2(dot(n.xyz,vec3(-sin(lp),0.0,cos(lp))),
                  dot(n.xyz,vec3(-sin(lat)*cos(lp),cos(lat),-sin(lat)*sin(lp))));
  vec2 eddy=vec2(-g.y,g.x)*0.30*storm;
  return (vec2(u,v)+eddy)*0.0042*uWind.x;
}
/* THE POLES HAVE A SKY OF THEIR OWN (3.40). The observed field is a map in
   longitude and latitude, and moved by the wind and by a random few degrees of
   latitude its rows no longer end in the pole: one that still held clouds from
   end to end was gathered into a point there, a star of spokes. Poleward of
   about 66 degrees the sky is therefore a piece of the observed one from the
   stormy middle latitudes, turned as a whole to sit over the pole, where it has
   no seam and no centre. s is +1 in the north and -1 in the south. */
float gLift=0.0;         // how much rising air thickens the cloud here
vec2 capSky(vec3 p,float s,float key){
  float lo=6.2831853*whash(key*1.93+4.1), la=s*(0.80+0.16*(whash(key*3.17+1.9)-0.5)), an=6.2831853*whash(key*2.39+7.7);
  vec3 C=sphere(lo,la), U=vec3(-sin(lo),0.0,cos(lo)); U=U*cos(an)+cross(C,U)*sin(an); vec3 V=cross(U,C);
  vec3 o=normalize(C*(s*p.y)+U*p.x+V*(s*p.z));
  vec2 q=vec2(atan(o.z,o.x)/(2.0*PI)+0.5,asin(clamp(o.y,-1.0,1.0))/PI+0.5);
  float lod=max(0.0,log2(max(gPx,0.01)*0.75/9.8));
  return vec2(wearOn(textureLod(uCloudDetail,q,lod).r,gFine),textureLod(uCloudDetail,q,lod+2.0).r);
}
/* CLOUD CARRIED BY THAT WIND, RENEWED AS IT GOES (3.17). A field advected
   without end stretches into threads, so the satellite structure is carried
   for one renewal cycle and then replaced: two phases half a cycle apart,
   each forming, drifting with the local wind and dissipating. Each new cycle
   draws its cloud from a different stretch of the observed field (the same
   latitude band, so storm tracks stay storm tracks), and the cycle's phase
   varies slowly across the globe, so systems form and dissipate region by
   region instead of the sky pulsing at once.

   FORM AND DISSIPATE, NEVER FADE (3.19). The phases used to be cross-faded:
   optical depth times a triangular weight, summed. Half of every cycle the
   sky was two unrelated cloud fields at half strength each -- a translucent
   double exposure, the grey haze over the Canaries. A cloud does not fade
   as a whole; it grows from its thickest core and evaporates from its thin
   edges. So a phase's life raises and lowers its density THRESHOLD: young,
   only the cores of its field show; mature, the whole field; dying, the cores
   again, then nothing. The two phases combine as a union, so what is visible
   is always cloud at a cloud's own opacity. Calibrated on the observed field
   itself (a numpy replica over random pairs of its longitudes): the sky's
   mean opacity within 7% of the cross-fade's over open ocean, with the
   translucent share (alpha 0.1-0.5) down from 37% of the sky to 18%, and over
   the subtropical deserts from 34% to 7%. */
/* EVERY AGE HAS ITS OWN SKY (3.23). The renewal clock used to know only the
   weather's seconds, so a visitor who opened the page and walked a billion
   years saw one real day's fronts over every world. The era winds the same
   clock: forty million years is one renewal, so ages far apart draw on
   unrelated stretches of the observed field, a running timeline watches its
   weather form and dissolve, and no age ever cuts to another's. Half of the
   deep-time stretches are read mirrored across the equator, storms and all --
   today's stormy Southern Ocean belongs to today's continents. The present
   keeps today's hemispheres. */
vec2 renewalAt(float t,float ph,int i){
  float s=t/max(uWind.y,5.0)+0.5*float(i)+ph-uEra*0.025;
  float cyc=floor(s);
  return vec2(s-cyc,cyc*2.0+float(i));        // life fraction, cycle key
}
float renewalPhase(float lon,float lat){
  return 0.45*wnoise(sphere(lon,lat)*1.3+vec3(19.0,2.0,7.0)).w;
}
/* The storms now alive: see storms() below. */
const int NST=6;
uniform vec4 uStA[NST],uStB[NST],uStC[NST];
void stormAxes(vec3 C,out vec3 e,out vec3 n){ e=normalize(vec3(-C.z,0.0,C.x)); n=cross(e,C); if(n.y<0.0)n=-n; }
/* The sky round a storm turns with it: a point of the cloud field that has drifted for so many seconds came from here. */
bool gStorm=true;                      // is any storm near enough to this pixel to carry its sky? asked once, in main() (3.47)
vec2 stormWind(float lon,float lat,float age){
  if(!gStorm)return vec2(lon,lat);
  vec3 p=sphere(lon,lat); bool hit=false;
  for(int k=0;k<NST;k++){
    vec4 A=uStA[k],B=uStB[k]; float cd=dot(p,A.xyz); if(B.y<0.01||cd<0.5)continue;
    float r=acos(min(cd,1.0))/A.w; if(r>2.6)continue;
    float f=1.0-smoothstep(1.2,2.6,r), a=B.w*0.030*smoothstep(0.0,0.5,B.y)*f/(1.0+1.9*r*r)*age, c=cos(a), s=sin(a);
    vec3 e,n; stormAxes(A.xyz,e,n); float x=dot(p,e), y=dot(p,n);
    p=normalize(A.xyz*cd+e*(c*x+s*y)+n*(c*y-s*x)); hit=true;
  }
  if(!hit)return vec2(lon,lat);
  float dl=atan(p.z,p.x)-lon; dl-=2.0*PI*floor(dl/(2.0*PI)+0.5); return vec2(lon+dl,asin(clamp(p.y,-1.0,1.0)));      // kept unwrapped, for the mip level
}
/* THE WEAR HAS A SHORTER LIFE THAN THE CLOUD (3.46). It was laid on the piece of sky it belonged to for as long as that
   lasted, a minute of the weather clock, and the winds drew it out the whole time: up close every sheet of cloud was brushed
   hair. It rides the wind for twelve seconds now, before the wind has pulled it out of shape, and two of them change over. */
void fineSky(float lon,float lat,float t,vec2 W){
  if(gPx>4.5||uCloudFine<=0.0){gFine=0.0;return;}
  float s=0.0,n=0.0,cl=max(cos(lat),0.2);
  for(int j=0;j<2;j++){
    float u=t/12.0+0.5*float(j),c=floor(u),a=(u-c)*12.0,w=1.0-abs(2.0*(u-c)-1.0);
    vec2 sw=stormWind(lon,lat,a);
    s+=w*cloudFineP(sphere(sw.x-W.x*a/cl,sw.y-W.y*a)*6371.0+9000.0+vec3(whash(c*2.0+float(j)),whash(c*3.1+float(j)+4.0),whash(c*1.7+float(j)+8.0))*900.0); n+=w*w;
  }
  gFine=s/sqrt(max(n,0.25));
}
vec2 flowWeather(float lon,float lat,float t,float gain,float lo0,vec2 W){
  float T=max(uWind.y,5.0);
  float ph=renewalPhase(lon,lat);
  float cap=abs(lat)<1.055?0.0:abs(lat)>1.265?1.0:smoothstep(1.08,1.24,abs(lat)+0.05*(wnoise(sphere(lon,lat)*3.0+vec3(2.0,8.0,5.0)).w-0.5)), pole=lat<0.0?-1.0:1.0;
  vec3 P=sphere(lon,lat), blow=vec3(-sin(lon),0.0,cos(lon))*W.x+vec3(-sin(lat)*cos(lon),cos(lat),-sin(lat)*sin(lon))*W.y;
  float lon0=lon,lat0=lat;
  float dU=0.0,hU=0.0;
  for(int i=0;i<2;i++){
    vec2 r=renewalAt(t,ph,i);
    vec2 sw=stormWind(lon0,lat0,r.x*T); lon=sw.x; lat=bandLat(sw.y); float cl=max(cos(lat),0.2);
    float w=1.0-abs(2.0*r.x-1.0);
    float oLon=whash(r.y*1.13+3.7)*6.2831853+sin(uEra*0.003)*0.9;
    float oLat=(whash(r.y*2.71+9.1)-0.5)*0.10;
    float age=r.x*T;
    float sLon=lon-W.x*age/cl+oLon;
    float sLat=clamp(lat-W.y*age+oLat,-1.55,1.55);
    if(r.y<-1.5&&whash(r.y*3.3+5.1)>0.5)sLat=-sLat;
    vec2 q=vec2(sLon/(2.0*PI)+0.5,sLat/PI+0.5);
    float lo=min(lo0+(1.0-w)*0.45,0.90), grow=smoothstep(0.0,0.22,w);
    if(cap<0.999){
      float raw=wearOn(texture2D(uCloudDetail,q).r,gFine);
      float broad=texture2D(uCloudDetail,q,2.0).r;
      raw*=1.0+gLift*(0.4+broad);
      float d=smoothstep(min(lo+0.55*cap,0.95),0.98,raw)*grow*smoothstep(0.0,0.2,1.0-cap);
      dU=1.0-(1.0-dU)*(1.0-d);
      hU+=w*(1.0-cap)*pow(max(broad,0.0),1.4);
    }
    if(cap>0.001){           // the two skies meet as clouds do, each worn back toward the other
      vec2 c=capSky(normalize(P-blow*age),pole,r.y); c.x*=1.0+gLift*(0.4+c.y);
      float d=smoothstep(min(lo+0.55*(1.0-cap),0.95),0.98,c.x)*grow*smoothstep(0.0,0.2,cap);
      dU=1.0-(1.0-dU)*(1.0-d);
      hU+=w*cap*pow(max(c.y,0.0),1.4);
    }
  }
  return vec2(3.4*pow(dU,1.25),hU)*gain;
}
/* THE DECKS ARE THE OBSERVED DECKS (3.19). Wherever the era puts the eastern
   edge of an open subtropical ocean, its deck is drawn with the stratocumulus
   the satellite field actually recorded off Peru and Chile (south of the
   equator) or California and Baja (north of it): the same closed cells,
   rifts and pockets of open cells, at the same latitude. Two noise sheets
   tried before this read as a crackle glaze (3.17) and as soft blotches
   (3.19's first attempt); a deck's texture is its own, so borrow it.

   The source is a fixed band of longitude off each coast, tiled along
   longitude by two copies half a tile apart, each dissolving toward its own
   seam by the same union the renewal phases use -- so no seam and no mirror
   line is ever drawn; latitude folds back at the band's ends (6 and 34
   degrees), where the deck is thin anyway. The band is FIXED, not traced
   along the coast: the Peruvian coast swings 7 degrees east between 11 and
   18 S, and a band that followed it sheared the borrowed texture into
   diagonal streaks. 92-78 W south of the equator (clear of the Andes at 5 S,
   inside the deck at 30 S), 137-123 W north of it. */
vec2 deckField(float lon,float lat,float t,vec2 W,float lo0,float thin){
  float T=max(uWind.y,5.0);
  float ph=renewalPhase(lon,lat);
  float cl=max(cos(lat),0.2);
  float dlon=degrees(lon),dlat=degrees(lat),south=step(dlat,0.0);
  float dU=0.0,hU=0.0;
  for(int i=0;i<2;i++){
    vec2 r=renewalAt(t,ph,i);
    float w=1.0-abs(2.0*r.x-1.0);
    float age=r.x*T;
    float x=dlon-degrees(W.x*age/cl)+whash(r.y*4.3+1.0)*97.0;
    float y=abs(dlat-degrees(W.y*age))+(whash(r.y*6.1+2.0)-0.5)*4.0;
    float sy=y<6.0 ? 12.0-y : (y>34.0 ? 68.0-y : y);
    float sLat=mix(sy,-sy,south);
    float c=mix(-121.0,-76.0,south);          // the band's east edge, degrees
    for(int j=0;j<2;j++){
      float f=fract(x/14.0+0.5*float(j));
      float tw=1.0-abs(2.0*f-1.0);            // this copy's share of its tile
      vec2 q=vec2((c-16.0+14.0*f)/360.0+0.5,sLat/180.0+0.5);
      float raw=wearOn(texture2D(uCloudDetail,q).r,gFine);
      float broad=texture2D(uCloudDetail,q,2.0).r;
      // a deck persists, so its phases erode half as deep as the weather's;
      // the tile only gently, or two half-eroded copies of a thin deck would
      // leave next to nothing
      float lo=min(lo0+(1.0-w)*0.36+(1.0-tw)*0.30+thin,0.95);
      float d=smoothstep(lo,0.98,raw)*smoothstep(0.0,0.22,w)*smoothstep(0.0,0.20,tw);
      dU=1.0-(1.0-dU)*(1.0-d);
      hU+=w*tw*pow(max(broad,0.0),1.4);
    }
  }
  return vec2(dU,hU);
}
/* STORMS (3.30). The first cyclones (3.29) were one formula: two smooth arms
   and a round eye, only scaled, so every storm was the same stamp. Each is now
   one of the storms in the atlas (build/storm_atlas.py, web/imagery/
   storms.json): R its cloud density, G the height of its tops, one storm a
   cell. uStormP holds, per cell, the half width in radians, the sense of turn
   it was recorded with (1 north of the equator, -1 south) and its strength.
   A storm gets its own cell, heading, size and tilt, forms ragged, turns
   faster near its heart than at its rim, spreads as it ages and comes apart
   from the edges in. It lives only over the era's deep water. Neighbouring
   storms never share a cell: ids alive together lie within a few of each
   other, and the stride visits every cell before it repeats.
   HOW BIG (3.35). Sizes were one satellite frame give or take a quarter. Real
   ones spread about ten to one, roughly log-normal (Chavas et al. 2016), and
   four things set the middle of the spread. They grow as they move poleward
   (Lu & Chavas 2022, the Rhines limit); a warmer world alone hardly changes the
   tropical ones but lets storms live nearer the poles, and those are the giants
   (Stansfield & Reed 2021, +15 km a degree over the globe, none inside 40);
   they widen day by day, so the ones that cross an ocean end up largest (Wang
   et al. 2025, 50 to 80 km a day), and Panthalassa gave them more room than any
   sea today; and a planet that spins faster holds them tighter, as the root of
   the day's length (19 hours at 1000 Ma, Mitchell & Kirscher 2023).
   Returns density, tops, and the share of the ordinary sky it replaces. */
uniform sampler2D uStorms;
uniform vec4 uStormP[16];
uniform vec2 uStormN;    // x storms in the atlas (0 until it has loaded), y fade in
/* A LIFE OF ITS OWN (3.46). Until now a storm was worked out afresh in every pixel from the clock and the age: a step of the
   timeline put another storm in its place, a turn of the climate or a piece of land under it took it away between two
   frames, and it stood on the sky as a disc that hid the clouds behind it. The page now keeps the storms (stormStep in
   app.js): each is born over warm deep water, drifts with the wind of its latitude, grows and weakens by degrees and is
   let go only when nothing of it is left. Here it is drawn into the sky it came from: it begins as a thickening of the
   clouds that are there, winds them about itself out to two and a half times its width, and as it dies its bands thin
   out and leave the ordinary clouds behind.
   uStA: where, as a unit vector, and the half width in radians. uStB: its cell, strength 0 to 1, the angle it has turned
   through, the sense of turn. uStC: its number, age in weather seconds, the lie and the amount of its stretch. */
/* Returns density, tops, the share of the ordinary sky it takes over, and how far it thickens the clouds around it. */
vec4 storms(vec3 p,float px,float t){
  vec4 o=vec4(0.0); if(uStormN.x<0.5)return o;
  for(int k=0;k<NST;k++){
    vec4 A=uStA[k],B=uStB[k],Z=uStC[k]; float str=B.y*uStormN.y, cd=dot(p,A.xyz); if(str<0.004||cd<0.80)continue;
    float E=A.w, hs=B.w, id=Z.x; vec3 e,n; stormAxes(A.xyz,e,n); vec2 d=vec2(dot(p,e),dot(p,n))/E; float r0=length(d); if(r0>1.9)continue;
    // its own outline: a slow bend of the whole storm that shifts as it lives, and a stretch along one axis
    vec4 nb=wnoise(vec3(d*1.6,id*3.7+Z.y*0.02)), nf=wnoise(vec3(d*6.0,id*1.9+Z.y*0.05)); float fray=0.6*nb.w+0.4*nf.w;
    /* the cloud it is made of and leaves behind: thickest while it is weak, a ragged mass about its heart */
    float young=smoothstep(0.0,0.22,str)*(1.0-0.55*smoothstep(0.45,0.95,str));
    o.w=max(o.w,young*(1.0-smoothstep(0.35,1.45,r0+0.9*(fray-0.5))));
    if(r0>1.15)continue;
    d+=0.055*(vec2(nb.w,nb.x*0.35)-vec2(0.5,0.0))*smoothstep(0.10,0.6,r0);
    vec2 u=vec2(cos(Z.z),sin(Z.z)); d=u*dot(d,u)/Z.w+vec2(-u.y,u.x)*dot(d,vec2(-u.y,u.x))*Z.w;
    float r=length(d), cell=B.x; vec2 cxy=vec2(mod(cell,4.0),3.0-floor(cell*0.25+0.001)), tx=vec2(0.0); float tw=0.0;
    /* the heart leads the rim, so the bands wind in toward it; each winding lasts 26 seconds and the next takes over from it */
    for(int i=0;i<2;i++){
      float f=fract(Z.y/26.0+0.5*float(i)), w=1.0-abs(2.0*f-1.0); if(w<0.01)continue; w=w*w*(3.0-2.0*w);
      float an=B.z+hs*(f-0.5)*1.05*exp(-2.6*r), c=cos(an), s=sin(an); vec2 g=vec2(c*d.x+s*d.y,-s*d.x+c*d.y);
      if(hs*uStormP[int(cell+0.5)].y<0.0)g.x=-g.x;
      float in1=1.0-smoothstep(0.90,0.985,max(abs(g.x),abs(g.y)));
      tx+=w*in1*textureLod(uStorms,(cxy+0.5+0.5*clamp(g,-0.985,0.985))*0.25,max(0.0,log2(px/E*256.0))).rg; tw+=w;
    }
    tx/=max(tw,0.001);
    vec2 q=vec2(0.5+(d.x*E+id*0.37)/(2.0*PI),0.5+d.y*E/PI);
    float raw=worn(tx.x,q);
    /* FORM AND DISSOLVE. Toward the rim, and while it is weak, only its thicker cloud is left: nothing of it ends in a line. */
    float rim=0.66*smoothstep(0.46,1.10,r+0.45*(fray-0.5)), gone=1.25*(1.0-smoothstep(0.15,0.85,str))+rim;
    float den=raw*smoothstep(gone-0.16,gone+0.20,raw+0.34*(fray-0.5)*smoothstep(0.02,0.3,gone));
    /* A weak one has no eye and no clean spiral. It is one of the three loose storms of the atlas: heaps of cloud about a
       middle that is hardly there. The spiral grows through them, and they are what is left when it goes. */
    float loose=smoothstep(0.0,0.34,str)*(1.0-smoothstep(0.50,0.90,str));
    if(loose>0.01){
      float lc=mod(id,3.0), cl=lc<0.5?1.0:lc<1.5?9.0:12.0, an=id*2.1+0.6*B.z, c=cos(an), s=sin(an); vec2 g=vec2(c*d.x+s*d.y,-s*d.x+c*d.y)*0.92; if(hs*uStormP[int(cl+0.5)].y<0.0)g.x=-g.x;
      float h=worn(textureLod(uStorms,(vec2(mod(cl,4.0),3.0-floor(cl*0.25+0.001))+0.5+0.5*clamp(g,-0.985,0.985))*0.25,max(0.0,log2(px/E*256.0))).r,q+0.13), g0=0.16+(1.0-loose)*0.80+0.9*smoothstep(0.22,0.90,r+0.9*(fray-0.5));
      h*=smoothstep(g0-0.24,g0+0.32,h+0.40*(fray-0.5)); den=1.0-(1.0-den)*(1.0-h);
    }
    o.x=1.0-(1.0-o.x)*(1.0-den); o.y=max(o.y,tx.y*smoothstep(0.0,0.25,den)*mix(0.5,1.0,str));
    o.z=max(o.z,smoothstep(0.30,0.80,str)*(1.0-smoothstep(0.30,0.88,r+0.5*(fray-0.5))));
  }
  return o;
}
vec2 fallbackWeather(float lon,float lat,float gain){
  vec3 p=sphere(lon-uWeatherTime*0.004,lat);
  float n=cn(p*3.5+vec3(17.0,5.0,29.0)+uEra*0.01);
  float f=cn(p*17.0+vec3(3.0,23.0,11.0));
  float density=smoothstep(0.54,0.78,n)*(0.4+0.6*f);
  return vec2(density*2.0*gain,density);
}
void main(){
  vec2 uv=vUv;
  if(uCloudMap>0.5){
    float X=(uv.x*2.0-1.0)*2.0,Y=uv.y*2.0-1.0;
    if(X*X*0.25+Y*Y>1.0)discard;
    float th=asin(clamp(Y,-1.0,1.0)),c=cos(th);
    if(abs(c)<0.00001)discard;
    float lon=PI*X/(2.0*c);
    if(abs(lon)>PI)discard;
    float lat=asin(clamp((2.0*th+sin(2.0*th))/PI,-1.0,1.0));
    uv=vec2((lon+uMapLon)/(2.0*PI)+0.5,0.5+lat/PI);
  }
  float t=uWeatherTime,lat=(uv.y-0.5)*PI,al=abs(degrees(lat));
  float lon=(uv.x-0.5)*2.0*PI;
  gHot=clamp((uTemp+0.55)/1.40,0.0,1.0); gIcy=clamp((-0.55-uTemp)/0.40,0.0,1.0);
  float ab=abs(degrees(bandLat(lat)));   // the latitude's place in today's circulation
  /* What the ground does to the air here, over hundreds of kilometres (uSky),
     read a little to one side by a slow noise so no edge of it runs true. */
  vec3 at=sphere(lon,lat);
  vec4 wob=wnoise(at*9.0+vec3(3.0,14.0,6.0)), wob2=wnoise(at*27.0+vec3(8.0,1.0,17.0));
  vec2 ju=(vec2(wob.w,wob.x*0.4)-vec2(0.5,0.0))*5.0+(vec2(wob2.w,wob2.x*0.4)-vec2(0.5,0.0))*2.2;
  vec4 sky=texture2D(uSky,uv+ju/vec2(360.0*max(0.20,cos(lat)),180.0));
  float land=smoothstep(0.10,0.90,sky.x);
  float wet=mix(0.30,smoothstep(0.025,0.52,sky.y/max(sky.x,0.06)),uRainReady);
  float dry=land*(1.0-wet);
  /* COVER, NOT HAZE (3.19). Everything below that makes a sky clearer -- dry
     land, the subtropical highs, a quiet synoptic spell, the lee of a range,
     a cold or frozen world -- used to multiply optical depth, and a cloud at a
     third of its depth is a grey veil, not a smaller cloud: the haze over the
     Sahara and the Canaries. Most of each now raises the density threshold
     (lo0) instead, so a clearer sky has fewer clouds, each still a cloud; a
     gentle share stays on optical depth so thin weather still reads thinner. */
  float cold=smoothstep(-5.0,-1.5,uTemp);
  float gain=mix(0.96,mix(0.72,1.10,wet),land)*mix(0.75,1.0,cold);
  float lo0=0.025+dry*mix(0.18,0.30,smoothstep(0.55,0.95,dry))+(1.0-cold)*0.08;   // the heart of a great desert is nearly cloudless
  /* THE ERA'S LIKELY WEATHER (round 2, 2026-09-07). A soft zonal
     climatology under the satellite structure: the tropical convergence
     band, the mid-latitude storm tracks, the clear subtropical highs --
     the same three bands the original procedural clouds were built from --
     as gentle gains, never as masks that would cut a front in two. The
     era's land and rainfall above already move the deck with the
     continents; a snowball world loses most of it. */
  float zonal=0.80+0.30*exp(-pow(lat/0.16,2.0))+0.25*exp(-pow((ab-52.0)/13.0,2.0))-0.30*exp(-pow((ab-24.0)/9.0,2.0));
  zonal=mix(zonal,0.86,0.7*uSnowball)+0.16*gHot*smoothstep(58.0,74.0,al);   // no storm tracks over a frozen sea; low cloud over warm polar ones
  gain*=mix(1.0,zonal,0.5)*(1.0-0.30*uSnowball);
  lo0+=max(0.0,1.0-zonal)*0.30+0.15*uSnowball;
  /* SLOW SYNOPTIC EVOLUTION (round 2). The satellite field is one frozen
     day in transport; on its own nothing ever forms or dies. A smooth
     three-dimensional lattice noise drifting through the weather clock
     (about a minute from clear to overcast at a point) gates the optical
     depth, so masses thicken, merge across a clearing and dissolve while
     the fine structure inside them keeps its fronts and spirals. The era
     moves the pattern too, gently, so a running timeline sees the weather
     reorganise rather than jump. A gate, broad -- not a second cloud field,
     and not a crossfade between two; since 3.19 it gates cover more than
     depth (above). */
  vec3 ps=sphere(lon,lat)*1.35+vec3(t*0.011,t*0.007,t*0.013)+vec3(31.0,17.0,5.0)+uEra*0.0007;
  float syn=smoothstep(0.30,0.72,0.65*cn(ps)+0.35*cn(ps*2.1+vec3(9.0,3.0,21.0)));
  gain*=mix(0.80,1.30,syn);
  lo0+=(1.0-syn)*0.10;
  /* THE AIR MEETS THE GROUND (3.17). Wind driven up a range lifts and
     cools and clouds over the windward slopes; the same air sinks down the
     lee and clears -- the rain shadow's cloud. And off the subtropical west
     coasts of whatever continents the era has, cold upwelled water under
     the subsiding air of the highs holds a bright low deck of stratocumulus:
     California, Peru, Namibia today. */
  vec2 W=windAt(lon,lat,t);
  float up=0.0;
  if(uWind.x>0.0&&uWind.z>0.0){
    /* In 3.17 each range also had clouds of its own, blobs of noise pinned to
       the slope and cut off where the land ended. The lift now thickens the
       cloud that is passing, over the range and some way before it (3.40). */
    vec2 Wd=W/max(length(W),1e-6);
    float dx=(1.0/360.0)/max(0.20,cos(lat)),dy=1.0/180.0;
    vec2 gh=vec2(texture2D(uSky,uv+vec2(dx,0.0)).w-texture2D(uSky,uv-vec2(dx,0.0)).w,
                 texture2D(uSky,uv+vec2(0.0,dy)).w-texture2D(uSky,uv-vec2(0.0,dy)).w)*1000.0/(2.0*111.0);
    up=dot(Wd,gh)+0.8*(wob2.w-0.5);                      // metres of climb per km along the wind
    float rise=smoothstep(0.5,5.0,up);
    gLift=uWind.z*0.85*rise*mix(0.35,1.0,wet)*(1.0-0.5*uSnowball);
    gain*=1.0+uWind.z*0.35*rise;
    lo0+=uWind.z*0.26*smoothstep(0.5,5.0,-up);      // lee: sinking air clears it
  }
  vec3 sp=sphere(lon,lat);
  gPx=6371.0*sqrt(max(dot(dFdx(sp),dFdx(sp)),dot(dFdy(sp),dFdy(sp))));
  gStorm=false; for(int k=0;k<NST;k++)if(uStB[k].y>=0.01&&dot(sp,uStA[k].xyz)>cos(min(2.62*uStA[k].w,PI)))gStorm=true;
  fineSky(lon,lat,t,W);
  vec4 cy=uWind.x>0.0 ? storms(sp,sqrt(max(dot(dFdx(sp),dFdx(sp)),dot(dFdy(sp),dFdy(sp)))),t) : vec4(0.0);
  lo0-=0.16*cy.w; gain*=1.0+0.45*cy.w; gLift+=0.55*cy.w;
  vec2 cloud;
  if(uWind.x<=0.0){
    if(uCloudDetailBlend>=1.0)cloud=satelliteWeather(lon,lat,gain,lo0);
    else{
      cloud=fallbackWeather(lon,lat,gain);
      if(uCloudDetailBlend>0.001)cloud=mix(cloud,satelliteWeather(lon,lat,gain,lo0),uCloudDetailBlend);
    }
  } else {
    if(uCloudDetailBlend>=1.0)cloud=flowWeather(lon,lat,t,gain,lo0,W);
    else{
      cloud=fallbackWeather(lon,lat,gain);
      if(uCloudDetailBlend>0.001)cloud=mix(cloud,flowWeather(lon,lat,t,gain,lo0,W),uCloudDetailBlend);
    }
  }
  // the heart of a grown storm owns its sky; farther out its bands and the clouds it has wound about itself lie together
  cloud.x=cloud.x*(1.0-0.92*cy.z)+4.6*pow(cy.x,1.2); cloud.y=max(cloud.y*(1.0-0.92*cy.z),cy.y);
  /* The deck's latitudes, ragged: it breaks into trade cumulus along an
     irregular edge, never along a parallel (a clean band edge read as a ruled
     line from a hemisphere away). */
  float fl=(cn(sphere(lon,lat)*4.0+vec3(7.0,3.0,9.0))-0.5)*9.0+(cn(sphere(lon,lat)*11.0+vec3(2.0,6.0,1.0))-0.5)*4.0;
  float sub=smoothstep(5.0,17.0,ab+fl)*(1.0-smoothstep(27.0,42.0,ab+0.7*fl))*(1.0-0.60*smoothstep(0.55,1.0,gHot));   // the decks break up in a hothouse (Schneider et al. 2019)
  if(uWind.x>0.0&&uWind.w>0.0&&sub*sky.z>0.004){
    /* WHERE A DECK REALLY FORMS (3.17, revised). Marine stratocumulus sits
       over the cold current along the EASTERN edge of an OPEN ocean -- Peru,
       Namibia, California -- under the subsiding air of the subtropical high.
       The first version asked only for land to the east, so it laid decks in
       every gulf, bay, seaway and shelf sea of every age, drawn with a mesh of
       cells along a hard coastal edge: a white shape that rode the continents
       and read as part of the land. Now it needs open ocean to the WEST (the
       fetch the trades cross) and a coast upwind. (3.18 also asked for deep
       water beneath; read at the pixel, that punched a hole in the deck over
       every seamount and island shelf, and open water to the west already
       keeps decks out of gulfs, bays and shelf seas, so 3.19 dropped it.)
       WHERE IT ENDS (3.40): nowhere in particular. The place is gathered over
       250 km (uSky.z), so it reaches the shore and a little way inland, up to
       the first high ground, as the coastal fogs do, and it thins toward every
       side by losing cells, never along a line. */
    float fray=0.65*(cn(sphere(lon,lat)*3.0+vec3(5.0,9.0,2.0))-0.5)+0.35*(cn(sphere(lon,lat)*8.0+vec3(1.0,3.0,7.0))-0.5);
    float wall=smoothstep(1.0,2.6,sky.w+0.9*(wob2.w-0.5));       // a range begins inland of the shore: asked lower down, the spread of its height kept the deck off the coast in front of it
    float sc=sub*smoothstep(0.08,0.62,sky.z+0.35*fray+0.16*(wob2.w-0.5))*(1.0-0.92*wall)*(1.0-0.60*smoothstep(0.45,0.95,land))*(1.0-0.45*uSnowball);
    if(sc>0.001){
      /* THE DECK IS CLOUD LIKE THE REST: the observed deck (deckField),
         on the same renewal clock as everything around it (3.19) -- no mesh
         of cells, no edge of its own, nothing carried by the whole weather
         clock (the 3.18 sheet was, and sheared into radial threads), and no
         translucent veil. It takes over from the borrowed weather where it is
         thick, as a real deck owns its sky; a passing front still shows. Its
         threshold keeps the deck's own clear-sky rule only: the subtropical
         high that clears the sky around it is what holds the deck down. */
      float body=smoothstep(0.0,0.45,sc)*(1.0-cy.z);
      vec2 D=deckField(lon,lat,t,W,0.025+(1.0-syn)*0.10,(1.0-smoothstep(0.05,0.75,sc))*0.55);
      cloud.x=cloud.x*(1.0-0.5*body)+uWind.w*body*2.8*pow(D.x,1.25)*mix(0.85,1.15,syn);
      cloud.y=mix(cloud.y,max(cloud.y,D.y),body);
    }
  }
  float mu=uCloudMap>0.5?1.0:max(normalize(vN).z,0.0);
  float path=mix(1.0,1.35,1.0-mu);
  float alpha=1.0-exp(-cloud.x*path);
  vec3 nn=normalize(vN);
  float sd=dot(nn,SUN_V);
  float lit=uCloudMap>0.5?1.0:airTerm(sd);
  float face=uCloudMap>0.5?1.0:smoothstep(-0.05,0.18,vN.z);
  if(uShadow>0.5){gl_FragColor=vec4(0.012,0.025,0.045,(1.0-exp(-cloud.x*0.60))*0.50*uCloud*lit*(uCloudMap>0.5?1.0:smoothstep(0.12,0.40,vN.z)));return;}
  // A smooth height proxy gives billows relief; use the geographic footprint
  // to keep it stable between the globe, Map and different pixel densities.
  vec3 geo=sphere(lon,lat);
  float footprint=max(length(dFdx(geo))+length(dFdy(geo)),0.0001);
  float relief=min(18.0,0.025/footprint);
  /* THE TOPS HAVE A SUNLIT SIDE (3.28). The height proxy alone is a blurred
     field, so a storm drew as one flat white. The cloud's own optical depth
     carries its towers and rifts: a slope toward the sun is bright, the far
     side falls into grey, and a thin edge is greyer than a thick core. */
  float cq=1.0-exp(-0.55*cloud.x);
  vec3 bumpN=normalize(vec3(-(dFdx(cq)*0.9+dFdx(cloud.y))*relief,-(dFdy(cq)*0.9+dFdy(cloud.y))*relief,1.0));
  float shade=mix(0.72,0.86,cq)+0.46*(max(dot(bumpN,normalize(SUN_V+vec3(0.35,0.45,-0.35))),0.0)-0.45);
  float rim=0.08*pow(1.0-max(bumpN.z,0.0),3.0);
  vec3 daylight=vec3(0.95,0.975,1.0)*(shade+rim);
  vec3 linear=daylight;
  if(uCloudMap<0.5){   // the same sun and the same air as the ground beneath (_air.glsl)
    linear=daylight*airDay(sd)*airWarm(sd)+vec3(0.0010,0.0018,0.0040)*(1.0-lit);
    linear=airOver(linear,sd,clamp(dot(nn,normalize(-vVP)),0.0,1.0));
  }
  vec3 color=airOut(linear);
  gl_FragColor=vec4(color,alpha*uCloud*face);
}
