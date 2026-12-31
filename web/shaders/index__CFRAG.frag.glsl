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

   Six samplers, separate from the terrain shader's sixteen: the pair's
   elevation and rainfall (the terrain's own uniform objects, so the clouds
   can only ever see the world the ground shows), the noise lattice (uNz,
   shared, injected at the marker below) and the cloud image. uRainReady is
   1 only while the rainfall bound matches the elevation bound; otherwise a
   neutral wetness stands in and no fallback ever reaches the terrain's
   uniforms. uTemp is the era's temperature PARAMETER (-1..1, present -0.55),
   not a temperature in degrees. uCloudDetailBlend fades the image in from
   the noise fallback as it arrives; uCloud is the final visibility (fade and
   close-view attenuation); uShadow selects the shadow pass; uCloudMap maps
   the Mollweide plane. Derivatives (dFdx/dFdy) shape the billows, so the
   material must enable them. */
uniform sampler2D rainA,rainB,elevA,elevB,uNz,uCloudDetail;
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
vec2 climateAt(vec2 q){
  q=vec2(fract(q.x),clamp(q.y,0.001,0.999));
  float a=texture2D(elevA,q).r*2.0-1.0;
  float h=sign(a)*a*a*8000.0,rain=texture2D(rainA,q).r;
  if(mixf>0.00001){
    float b=texture2D(elevB,q).r*2.0-1.0;
    h=mix(h,sign(b)*b*b*8000.0,mixf);
    rain=mix(rain,texture2D(rainB,q).r,mixf);
  }
  float land=smoothstep(-80.0,160.0,h);
  /* rain weighted by land, so the caller's division by the summed land is a
     true normalised average: the field fills the sea from the land around it
     (build/rain_fill.py), and read raw that fill would count a coast's rain
     twice. */
  return vec2(land,rain*land);
}
/* Land for the deck's coast test, on a ramp across the continental slope
   (-2,500 m to +300 m) instead of at the waterline: summed over offsets, a
   sharp land test copies the coastline's every step into the deck's edge. */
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
float cloudFine(vec2 q){
  if(gPx>4.5||uCloudFine<=0.0)return 0.0;
  vec3 p=sphere((q.x-0.5)*2.0*PI,(q.y-0.5)*PI)*6371.0+9000.0;
  p+=(vec3(fn3(p/41.0),fn3(p/41.0+17.0),fn3(p/41.0+31.0))-0.5)*26.0;
  float s=0.0,a=0.42,L=27.0;
  for(int i=0;i<5;i++){
    float k=smoothstep(0.55,0.22,gPx/L); if(k<=0.0)break;
    float n=fn3(p/L+float(i)*7.3); s+=a*k*(i==0?2.3*(n-0.5):mix(2.0*(n-0.5),3.4*abs(n-0.5)-0.46,0.6));   // heaps with creases between them
    L*=0.50; a*=0.72;
  }
  return s*uCloudFine*smoothstep(4.5,1.6,gPx);
}
/* The observed density with that wear on it: most at the edge, little in a solid sheet or a clear sky. */
float worn(float raw,vec2 q){ return clamp(raw+cloudFine(q)*0.62*smoothstep(0.02,0.30,raw)*(1.0-0.55*smoothstep(0.55,0.95,raw)),0.0,1.0); }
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
  u=mix(u,-0.22,smoothstep(58.0,72.0,d));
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
vec2 flowWeather(float lon,float lat,float t,float gain,float lo0,vec2 W){
  float T=max(uWind.y,5.0);
  float ph=renewalPhase(lon,lat);
  lat=bandLat(lat);
  float cl=max(cos(lat),0.2);
  float dU=0.0,hU=0.0;
  for(int i=0;i<2;i++){
    vec2 r=renewalAt(t,ph,i);
    float w=1.0-abs(2.0*r.x-1.0);
    float oLon=whash(r.y*1.13+3.7)*6.2831853+sin(uEra*0.003)*0.9;
    float oLat=(whash(r.y*2.71+9.1)-0.5)*0.10;
    float age=r.x*T;
    float sLon=lon-W.x*age/cl+oLon;
    float sLat=clamp(lat-W.y*age+oLat,-1.55,1.55);
    if(r.y<-1.5&&whash(r.y*3.3+5.1)>0.5)sLat=-sLat;
    vec2 q=vec2(sLon/(2.0*PI)+0.5,sLat/PI+0.5);
    float raw=worn(texture2D(uCloudDetail,q).r,q);
    float broad=texture2D(uCloudDetail,q,2.0).r;
    float lo=min(lo0+(1.0-w)*0.45,0.90);
    float d=smoothstep(lo,0.98,raw)*smoothstep(0.0,0.22,w);
    dU=1.0-(1.0-dU)*(1.0-d);
    hU+=w*pow(max(broad,0.0),1.4);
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
vec2 deckField(float lon,float lat,float t,vec2 W,float lo0){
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
      float raw=worn(texture2D(uCloudDetail,q).r,q);
      float broad=texture2D(uCloudDetail,q,2.0).r;
      // a deck persists, so its phases erode half as deep as the weather's;
      // the tile only gently, or two half-eroded copies of a thin deck would
      // leave next to nothing
      float lo=min(lo0+(1.0-w)*0.36+(1.0-tw)*0.30,0.92);
      float d=smoothstep(lo,0.98,raw)*smoothstep(0.0,0.22,w)*smoothstep(0.0,0.20,tw);
      dU=1.0-(1.0-dU)*(1.0-d);
      hU+=w*tw*pow(max(broad,0.0),1.4);
    }
  }
  return vec2(dU,hU);
}
float elevAtUv(vec2 q){
  q=vec2(fract(q.x),clamp(q.y,0.001,0.999));
  float a=texture2D(elevA,q).r*2.0-1.0;
  float h=sign(a)*a*a*8000.0;
  if(mixf>0.00001){float b=texture2D(elevB,q).r*2.0-1.0;h=mix(h,sign(b)*b*b*8000.0,mixf);}
  return h;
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
/* whash takes the sine of a number in the hundreds, whose last bits the
   graphics card rounds as it likes: two machines would hold different storms.
   This one is plain arithmetic on a small number and agrees everywhere. */
float shash(float n){float p=fract(n*0.1031);p*=p+33.33;p*=p+p;return fract(p);}
vec3 storms(vec3 p,float px,float t){
  vec3 o=vec3(0.0);
  float chance=mix(0.45,0.80,gHot)*(1.0-0.7*gIcy)*(1.0-uSnowball);
  if(uStormN.x<0.5||chance<0.02||abs(p.y)>mix(0.86,0.97,gHot))return o;
  float spin=sqrt(clamp(1.0-0.208*uEra/1000.0,0.78,1.06));
  for(int k=0;k<5;k++){
    float fk=float(k), s=t/130.0+fk*0.217+uEra*0.021, c=floor(s), life=s-c, id=c*5.0+fk;
    if(shash(id*1.37+2.1)>chance)continue;
    float hs=shash(id*2.9+5.3)<0.62?1.0:-1.0;
    float la=hs*radians(9.0+9.0*shash(id*4.1+1.7)+(5.0+11.0*shash(id*2.3+8.8)+26.0*gHot*shash(id*6.1+2.6)-4.0*gIcy)*life*life);
    float lo=6.2831853*shash(id*3.3+0.4)-0.42*life+(0.12+0.20*shash(id*7.7+2.9))*life*life;
    vec3 C=sphere(lo,la);
    float cd=dot(p,C);
    if(cd<0.925)continue;
    int cell=int(mod(id*5.0+0.5,uStormN.x));
    vec4 P=uStormP[cell];
    vec2 q=vec2(lo/(2.0*PI)+0.5,la/PI+0.5);
    /* the sea it has crossed and has yet to cross, out to 50 degrees either way */
    float room=0.25*(4.0-deckLand(q+vec2(0.07,0.0))-deckLand(q+vec2(0.14,0.0))-deckLand(q-vec2(0.07,0.0))-deckLand(q-vec2(0.14,0.0)));
    float bell=shash(id*5.7+3.0)+shash(id*7.9+1.1)+shash(id*3.7+9.4)-1.5;      // about normal, spread 0.5
    float big=exp(0.80*bell-0.12)*mix(0.80,1.22,smoothstep(0.30,1.0,room))*spin;
    big*=(1.0+0.75*smoothstep(0.24,0.80,abs(sin(la)))*mix(0.55,1.0,gHot))*mix(0.85,1.0,gHot);
    float E=clamp(P.x*big*mix(0.62,1.08,smoothstep(0.0,0.75,life)),0.030,mix(0.235,0.385,gHot));     // the widest on record, Tip in 1979, was 2,200 km across
    vec3 e=vec3(-sin(lo),0.0,cos(lo)), n=cross(e,C);
    if(n.y<0.0)n=-n;
    vec2 d=vec2(dot(p,e),dot(p,n))/E;
    float r=length(d);
    if(r>1.0)continue;
    float sea=(1.0-deckLand(q))*(1.0-deckLand(q+vec2(0.011,0.0)))*(1.0-deckLand(q-vec2(0.011,0.0)));
    float str=sea*smoothstep(0.0,0.28,life)*(1.0-smoothstep(0.72,1.0,life))*uStormN.y;
    if(str<0.02)continue;
    // its own outline: a slow bend of the whole storm, and a stretch along one axis
    vec4 nb=wnoise(vec3(d*1.6,id*3.7)), nf=wnoise(vec3(d*6.0,id*1.9+4.0));
    d+=0.055*(vec2(nb.w,nb.x*0.35)-vec2(0.5,0.0))*smoothstep(0.10,0.6,r);
    float ax=3.14159*shash(id*6.7+1.3), st=1.0+0.34*(shash(id*8.3+4.1)-0.5)+0.10*life;
    vec2 u=vec2(cos(ax),sin(ax)); d=u*dot(d,u)/st+vec2(-u.y,u.x)*dot(d,vec2(-u.y,u.x))*st;
    // north of the equator a storm turns against the clock; the heart leads the rim
    float an=6.2831853*shash(id*9.1+6.2)+hs*(2.2*life+0.9*(life-0.5)*exp(-3.5*r));
    d=vec2(cos(an)*d.x+sin(an)*d.y,-sin(an)*d.x+cos(an)*d.y);
    if(hs*P.y<0.0)d.x=-d.x;
    if(max(abs(d.x),abs(d.y))>0.985)continue;
    vec2 cxy=vec2(mod(float(cell),4.0),3.0-floor(float(cell)*0.25+0.001));
    vec4 tx=textureLod(uStorms,(cxy+0.5+0.5*d)*0.25,max(0.0,log2(px/E*256.0)));
    float fray=0.6*nb.w+0.4*nf.w;
    float edge=1.0-smoothstep(0.58,0.96,r+0.42*(fray-0.5));
    float gone=(1.0-str)*0.85;                         // a weak storm keeps only its thickest cloud
    float den=tx.r*smoothstep(gone-0.10,gone+0.22,tx.r+0.30*(fray-0.5)*step(0.01,gone))*edge;
    o.x=1.0-(1.0-o.x)*(1.0-den);
    o.y=max(o.y,tx.g*edge*mix(0.5,1.0,str));
    o.z=max(o.z,edge*smoothstep(0.05,0.55,str));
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
  // Land-only rainfall is averaged over a broad neighborhood. Climate
  // modulates optical depth gently; it never chops fronts into noise puffs.
  vec2 off=vec2((3.0/360.0)/max(0.35,cos(lat)),3.0/180.0);
  vec2 climate=climateAt(uv)*0.5+climateAt(uv+off)*0.25+climateAt(uv-off)*0.25;
  float land=smoothstep(0.08,0.92,climate.x);
  float rain=climate.y/max(climate.x,0.12);
  float wet=mix(0.30,smoothstep(0.025,0.52,rain),uRainReady);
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
    vec2 Wd=W/max(length(W),1e-6);
    float dx=(1.2/360.0)/max(0.35,cos(lat)),dy=1.2/180.0;
    vec2 gh=vec2(elevAtUv(uv+vec2(dx,0.0))-elevAtUv(uv-vec2(dx,0.0)),
                 elevAtUv(uv+vec2(0.0,dy))-elevAtUv(uv-vec2(0.0,dy)))/(2.0*1.2*111.0);
    up=dot(Wd,gh)*land;                             // metres of climb per km along the wind
    gain*=1.0+uWind.z*0.95*smoothstep(0.4,5.0,up);  // windward: lifted air thickens what is there
    lo0+=uWind.z*0.30*smoothstep(0.4,5.0,-up);      // lee: sinking air clears it
  }
  vec3 sp=sphere(lon,lat);
  gPx=6371.0*sqrt(max(dot(dFdx(sp),dFdx(sp)),dot(dFdy(sp),dFdy(sp))));
  vec3 cy=uWind.x>0.0 ? storms(sp,sqrt(max(dot(dFdx(sp),dFdx(sp)),dot(dFdy(sp),dFdy(sp)))),t) : vec3(0.0);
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
  // a storm owns its sky: the borrowed weather gives way to it, then the two join
  cloud.x=cloud.x*(1.0-0.92*cy.z)+4.6*pow(cy.x,1.2); cloud.y=max(cloud.y*(1.0-0.92*cy.z),cy.y);
  /* ...and the ranges hold cloud of their own: a cap over the windward crest
     and a belt along the slope, as thick as the air is wet -- the cloud
     forest on the Andes' Amazon flank, the caps on the Cascades and the
     Southern Alps in the westerlies. ANCHORED TO THE GROUND (3.19): it forms
     where the slope lifts the air, so it stays there while its cells form and
     dissolve (the noise volume drifts through the shell). It used to ride the
     wind for the whole weather clock, and a wind that varies from place to
     place, applied for minutes, sheared it into fine parallel threads. */
  if(uWind.x>0.0&&uWind.z>0.0&&up>0.3){
    vec3 po=sphere(lon,lat);
    vec3 ev=vec3(0.021,0.013,-0.017)*t;
    float cu=smoothstep(0.35,0.80,0.6*cn(po*60.0+vec3(4.0,1.0,6.0)+ev)+0.4*cn(po*160.0+vec3(2.0,8.0,3.0)+2.3*ev));
    float oc=smoothstep(0.3,4.0,up)*mix(0.25,1.0,wet)*(1.0-0.5*uSnowball);
    cloud.x+=uWind.z*oc*(0.05+2.6*cu)*gain;
    cloud.y=max(cloud.y,0.4*oc*cu);
  }
  /* The deck's latitudes, ragged: it breaks into trade cumulus along an
     irregular edge, never along a parallel (a clean band edge read as a ruled
     line from a hemisphere away). */
  float fl=(cn(sphere(lon,lat)*4.0+vec3(7.0,3.0,9.0))-0.5)*9.0+(cn(sphere(lon,lat)*11.0+vec3(2.0,6.0,1.0))-0.5)*4.0;
  float sub=smoothstep(5.0,17.0,ab+fl)*(1.0-smoothstep(27.0,42.0,ab+0.7*fl))*(1.0-0.60*smoothstep(0.55,1.0,gHot));   // the decks break up in a hothouse (Schneider et al. 2019)
  if(uWind.x>0.0&&uWind.w>0.0&&sub*(1.0-land)>0.001){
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
       keeps decks out of gulfs, bays and shelf seas, so 3.19 dropped it.) */
    float cs=1.0/max(0.35,cos(lat));
    float jit=(cn(sphere(lon,lat)*55.0+vec3(8.0,2.0,6.0))-0.5)*2.6+(cn(sphere(lon,lat)*140.0+vec3(1.0,9.0,4.0))-0.5)*1.2;
    float lW=0.0;
    for(int k=0;k<6;k++){
      float fk=float(k);
      lW+=deckLand(uv-vec2((8.0+6.0*fk+jit)/360.0*cs,(fract(fk*0.618)-0.5)*3.0/180.0));
    }
    float openW=1.0-smoothstep(0.06,0.30,lW/6.0);
    float lE=0.0;
    if(openW>0.001){
      for(int k=0;k<10;k++){
        float fk=float(k);
        lE+=deckLand(uv+vec2((1.5+2.0*fk+jit)/360.0*cs,(fract(fk*0.618)-0.5)*1.6/180.0));
      }
      lE*=0.1;
    }
    float shore=1.0-smoothstep(0.20,0.75,deckLand(uv+vec2(0.9/360.0*cs,0.0)));
    float fray=0.65*(cn(sphere(lon,lat)*3.0+vec3(5.0,9.0,2.0))-0.5)+0.35*(cn(sphere(lon,lat)*8.0+vec3(1.0,3.0,7.0))-0.5);
    float sc=(1.0-land)*sub*openW*smoothstep(0.03,0.45,lE+0.30*fray)*shore*(1.0-0.45*uSnowball);
    if(sc>0.001){
      /* THE DECK IS CLOUD LIKE THE REST: the observed deck (deckField),
         on the same renewal clock as everything around it (3.19) -- no mesh
         of cells, no edge of its own, nothing carried by the whole weather
         clock (the 3.18 sheet was, and sheared into radial threads), and no
         translucent veil. It takes over from the borrowed weather where it is
         thick, as a real deck owns its sky; a passing front still shows. Its
         threshold keeps the deck's own clear-sky rule only: the subtropical
         high that clears the sky around it is what holds the deck down. */
      float core=smoothstep(0.10,0.60,lE+0.20*fray);
      float body=sc*mix(0.55,1.0,core);
      vec2 D=deckField(lon,lat,t,W,0.025+(1.0-syn)*0.10);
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
