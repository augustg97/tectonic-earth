/* THE SUN AND THE AIR (3.23). One source for every surface that is lit: the
   terrain shader, the sheet material, the time preview, both cloud shells, the
   ambient globe and the halo all carry the marker this file replaces, so the
   light can no longer differ between two paths. check_shader.py splices it.

   What it replaced was a flat disc: a smoothstep across the terminator and
   nothing else, so ground under the noon sun and ground at 70 degrees from it
   were equally bright, and a pale veil mixed in by the view angle alone.

   uAir: x how much haze the era's air carries (1 is today), y how far the
   day side falls off from noon to dusk (1 on the globe, less on a leaned-over
   close view, where the fixed sun would put the whole ground in evening),
   z the strength of the sun's reflection on the sea, w the haze's tint
   (0 blue-white, 1 dun). All arithmetic is linear light; the colours that
   come in and go out are display values. */
uniform vec4 uAir;
const vec3 SUN_V=vec3(0.519700,0.211730,0.827670);   // the sun, fixed in view space
vec3 airLin(vec3 c){ return pow(max(c,vec3(0.0)),vec3(2.2)); }
/* Out to the display, with a shoulder: above 0.62 the scale bends so that snow
   and cloud under the noon sun keep their modelling where a clip gave one white. */
vec3 airOut(vec3 c){
  c=max(c,vec3(0.0));
  vec3 hi=0.62+0.38*(1.0-exp(-(c-0.62)/0.38));
  return pow(mix(c,hi,step(vec3(0.62),c)),vec3(1.0/2.2));
}
/* THE SEA IS NOT ONE MIRROR (3.28). gSeaP is the globe-fixed direction of the
   pixel, set by whoever calls sunAndAir. The wind roughens the water in lanes
   a few hundred km wide with cat's-paws inside them: a rough patch throws the
   sun back wide and dim, a slick keeps it narrow and bright and goes dark a
   little way off the mirror point. The patches ride the globe, the mirror
   point rides the view, so the reflection breaks up and shifts as it turns.
   Arithmetic noise: it needs no texture, and is only run under the glint. */
vec3 gSeaP=vec3(0.0);
float swH(vec3 p){ p=fract(p*vec3(0.1031,0.1030,0.0973)); p+=dot(p,p.yxz+33.33); return fract((p.x+p.y)*p.z); }
float swN(vec3 p){ vec3 i=floor(p),f=fract(p); f=f*f*(3.0-2.0*f);
  return mix(mix(mix(swH(i),swH(i+vec3(1.0,0.0,0.0)),f.x),mix(swH(i+vec3(0.0,1.0,0.0)),swH(i+vec3(1.0,1.0,0.0)),f.x),f.y),
             mix(mix(swH(i+vec3(0.0,0.0,1.0)),swH(i+vec3(1.0,0.0,1.0)),f.x),mix(swH(i+vec3(0.0,1.0,1.0)),swH(i+vec3(1.0,1.0,1.0)),f.x),f.y),f.z); }
float seaRough(vec3 p){
  vec3 q=p*vec3(6.0,13.0,6.0)+40.0;
  q+=1.6*vec3(swN(p*5.0+60.0),swN(p*5.0+75.0),swN(p*5.0+90.0));
  float a=0.50*swN(q)+0.27*swN(q*2.3+9.0)+0.14*swN(q*5.6+21.0)+0.09*swN(q*14.0+33.0);
  return smoothstep(0.32,0.68,a);
}
float airTerm(float sd){ return smoothstep(-0.12,0.18,sd); }
/* Brightness across the day side: a shade flatter than Lambert, as a rough,
   hazy planet is, and set so the middle of the disc keeps the brightness the
   colours were tuned at. */
float airDay(float sd){ return mix(1.0,1.22*pow(clamp(sd,0.0,1.0),0.75),uAir.y)*airTerm(sd); }
// low sun is a warm sun: the long path takes the blue out first
vec3 airWarm(float sd){ float e=exp(-max(sd,0.0)/0.16); return vec3(1.0,1.0-0.14*e,1.0-0.34*e); }
/* The air between the eye and the ground. Optical path grows as 1/mu toward
   the horizon; what it scatters in is blue where the path is short, whitens as
   it lengthens (multiple scattering), and turns amber along the dusk line. */
vec3 airOver(vec3 lin,float sd,float mu){
  float path=1.0/max(mu,0.085);
  float a=1.0-exp(-0.034*uAir.x*path);
  vec3 sky=mix(vec3(0.23,0.42,0.86),vec3(0.50,0.66,0.92),smoothstep(0.16,0.58,a));
  sky=mix(sky,vec3(0.62,0.58,0.50),0.45*uAir.w);
  float amber=exp(-pow((sd-0.02)/0.13,2.0));
  sky*=mix(vec3(1.0),vec3(1.55,0.86,0.42),0.62*amber);
  return lin*(1.0-0.70*a)+sky*(0.80*a*pow(clamp(sd+0.12,0.0,1.0),0.6));
}
/* Ground or sea, lit. col is the display colour with its own relief shading,
   n the surface normal, v the direction to the eye, water 0..1 how much of the
   pixel is open sea. The reflection is broad because the sea is rough: a small
   bright core inside a wide sheen, broken by the wind (seaRough), at the point where the sun's mirror image
   would stand, so it stays put as the globe turns under it. */
vec3 sunAndAir(vec3 col,vec3 n,vec3 v,float water){
  float sd=dot(n,SUN_V), mu=clamp(dot(n,v),0.0,1.0);
  float day=airDay(sd), t=airTerm(sd);
  vec3 lin=airLin(col)*day*airWarm(sd);
  lin+=airLin(col*0.09+vec3(0.014,0.021,0.042))*(1.0-t);   // night: starlight, no city lights
  float nh=clamp(dot(n,normalize(SUN_V+v)),0.0,1.0);
  float gw=water*uAir.z*t;
  if(gw>0.001 && nh>0.70){
    float s=seaRough(gSeaP);
    lin+=gw*mix(0.045*pow(nh,240.0)+0.007*pow(nh,70.0), 0.014*pow(nh,52.0), s)*vec3(1.0,0.96,0.88);
    lin+=gw*(0.001+0.004*s)*pow(nh,15.0)*vec3(0.62,0.82,1.0);     // the sheen's skirt is mostly sky
  }
  return airOut(airOver(lin,sd,mu));
}
