precision highp float;
/* THE AMBIENT PAGE'S CLOUDS (2026-09-08): the app's cloud layer (index__CFRAG)
   for a page that ships no fields. The same NASA Blue Marble cloud field
   (NASA/Goddard Space Flight Center, image by Reto Stoeckli) in the same
   coherent transport, the same zonal climatology, synoptic gate and snowball
   damping, lit by the same view-space sun as the ambient globe. But the land
   and wetness that arrange the deck come from the SHEETS' OWN COLOURS -- blue
   is water, green is wet land, tan is dry land, white is ice -- read through a
   coarse mip level, because the page has no elevation or rainfall to read.
   An illustrative arrangement, not the modelled climate the app's clouds
   follow; the register (MODEL-GAPS.md) says so. No shadow pass and no map:
   the page has neither. Derivatives shape the billows, so the material
   enables them. uNz is the noise lattice, spliced at the marker below. */
uniform sampler2D sheetA,sheetB,uNz,uCloudDetail;
uniform float mixf,uWeatherTime,uCloud,uEra,uSnowball;
varying vec2 vUv;varying vec3 vN;varying vec3 vVP;
/*@air*/
const float PI=3.14159265359;
/*@cnoise*/
vec3 sphere(float lon,float lat){return vec3(cos(lat)*cos(lon),sin(lat),cos(lat)*sin(lon));}
vec2 climateAt(vec2 q){
  q=vec2(fract(q.x),clamp(q.y,0.001,0.999));
  vec3 c=texture2D(sheetA,q,4.6).rgb;
  if(mixf>0.00001)c=mix(c,texture2D(sheetB,q,4.6).rgb,mixf);
  float lum=dot(c,vec3(0.30,0.50,0.20));
  float land=max(smoothstep(-0.02,0.10,c.r-c.b),smoothstep(0.62,0.85,lum));
  float wet=0.12+0.88*smoothstep(0.00,0.16,c.g-c.r);
  return vec2(land,wet*land);
}
/* THE SKY OVER A POLE (3.40), as in the app's CFRAG: the picture's own rows there are a few clouds drawn out round the
   whole circle, a star of spokes on the globe. Poleward of about 66 degrees the sky is a piece of the same picture from
   the middle latitudes, turned to lie over the pole. */
vec2 capSky(vec3 p,float s,float lod){
  float lo=1.7+s*1.1, la=s*0.80, an=2.3+s; vec3 C=sphere(lo,la), U=vec3(-sin(lo),0.0,cos(lo)); U=U*cos(an)+cross(C,U)*sin(an); vec3 V=cross(U,C);
  vec3 o=normalize(C*(s*p.y)+U*p.x+V*(s*p.z)); vec2 q=vec2(atan(o.z,o.x)/(2.0*PI)+0.5,asin(clamp(o.y,-1.0,1.0))/PI+0.5);
  return vec2(textureLod(uCloudDetail,q,lod).r,textureLod(uCloudDetail,q,lod+2.0).r);
}
vec2 satelliteWeather(float lon,float lat,float gain,float dry){
  // One unbroken observed cloud field preserves real fronts, spirals and
  // clear slots. Only bounded residual flow deforms it; strain cannot grow.
  float t=uWeatherTime;
  float sourceLon=lon-mod(t*0.0040,2.0*PI)+uEra*0.0060;   // the era turns the field once per billion years, so no two ages share a sky
  vec3 p=sphere(sourceLon,lat);
  vec3 seed=vec3(7.0,19.0,11.0)+uEra*0.001;
  float n0=cn(p*2.0+seed)-0.5;
  float n1=cn(p*2.0+seed+vec3(11.0,7.0,19.0))-0.5;
  float belt=smoothstep(0.384,0.785,abs(lat));
  float shear=mix(-1.0,1.0,belt)*0.060*sin(t*0.017);
  float bend=0.045*n0*sin(t*0.023+1.4);
  float lift=0.045*cos(lat)*n1*sin(t*0.019+0.7);
  vec2 q=vec2((sourceLon+shear+bend)/(2.0*PI)+0.5,(lat+lift)/PI+0.5);
  float raw=texture2D(uCloudDetail,q).r;
  float broad=texture2D(uCloudDetail,q,2.0).r;
  float lo=0.025+dry*0.045, cap=smoothstep(1.08,1.24,abs(lat)+0.10*n1);
  float d=smoothstep(min(lo+0.55*cap,0.95),0.98,raw)*smoothstep(0.0,0.2,1.0-cap);
  broad*=1.0-cap;
  if(cap>0.001){
    vec2 c=capSky(p,lat<0.0?-1.0:1.0,max(0.0,log2(max(length(fwidth(p)),1e-5)*4096.0/6.2832*0.7)));
    float dc=smoothstep(min(lo+0.55*(1.0-cap),0.95),0.98,c.x)*smoothstep(0.0,0.2,cap);
    d=1.0-(1.0-d)*(1.0-dc); broad+=cap*c.y;
  }
  float tau=2.8*pow(d,1.25)*gain;
  float height=pow(max(broad,0.0),1.4)*gain;
  return vec2(tau,height);
}
void main(){
  vec2 uv=vUv;
  float t=uWeatherTime,lat=(uv.y-0.5)*PI,al=abs(degrees(lat));
  float lon=(uv.x-0.5)*2.0*PI;
  vec2 off=vec2((3.0/360.0)/max(0.35,cos(lat)),3.0/180.0);
  /* land is felt over some 300 km and along a line of its own, or the clouds draw every coast (3.40) */
  { vec3 g=sphere(lon,lat)*5.0; uv+=off*1.1*(vec2(cn(g+vec3(3.0,1.0,7.0)),cn(g+vec3(11.0,5.0,2.0)))-0.5)*2.0; }
  vec2 climate=0.28*climateAt(uv)+0.18*(climateAt(uv+off*vec2(1.0,0.0))+climateAt(uv-off*vec2(1.0,0.0))+climateAt(uv+off*vec2(0.0,1.0))+climateAt(uv-off*vec2(0.0,1.0)));
  float land=smoothstep(0.08,0.92,climate.x);
  float wet=climate.y/max(climate.x,0.12);
  float dry=land*(1.0-wet);
  float gain=mix(0.94,mix(0.50,1.12,wet),land);
  float zonal=0.80+0.30*exp(-pow(lat/0.16,2.0))+0.25*exp(-pow((al-52.0)/13.0,2.0))-0.30*exp(-pow((al-24.0)/9.0,2.0));
  gain*=zonal*(1.0-0.45*uSnowball);
  vec2 cloud=satelliteWeather(lon,lat,gain,dry);
  vec3 ps=sphere(lon,lat)*1.35+vec3(t*0.011,t*0.007,t*0.013)+vec3(31.0,17.0,5.0)+uEra*0.0007;
  float syn=0.65*cn(ps)+0.35*cn(ps*2.1+vec3(9.0,3.0,21.0));
  cloud*=mix(0.30,1.35,smoothstep(0.30,0.72,syn));
  float mu=max(normalize(vN).z,0.0);
  float path=mix(1.0,1.35,1.0-mu);
  float alpha=1.0-exp(-cloud.x*path);
  vec3 nn=normalize(vN);
  float sd=dot(nn,SUN_V);
  float lit=airTerm(sd);
  float face=smoothstep(-0.05,0.18,vN.z);
  vec3 geo=sphere(lon,lat);
  float footprint=max(length(dFdx(geo))+length(dFdy(geo)),0.0001);
  float relief=min(18.0,0.025/footprint);
  vec3 bumpN=normalize(vec3(-dFdx(cloud.y)*relief,-dFdy(cloud.y)*relief,1.0));
  float shade=0.70+0.30*max(dot(bumpN,SUN_V),0.0);
  float rim=0.08*pow(1.0-max(bumpN.z,0.0),3.0);
  vec3 daylight=vec3(0.95,0.975,1.0)*(shade+rim);
  // the same sun and the same air as the ground beneath (_air.glsl)
  vec3 linear=daylight*airDay(sd)*airWarm(sd)+vec3(0.0010,0.0018,0.0040)*(1.0-lit);
  linear=airOver(linear,sd,clamp(dot(nn,normalize(-vVP)),0.0,1.0));
  vec3 color=airOut(linear);
  gl_FragColor=vec4(color,alpha*uCloud*face);
}
