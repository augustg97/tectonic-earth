precision highp float;
/* THE HALO (3.23), drawn on the inside of a shell 3% above the surface. The
   shell used to be coloured by its own normal, a rim that was right from one
   distance only and had to be dimmed and sharpened by hand as the camera came
   closer. Now each pixel asks where its line of sight passes closest to the
   planet, and how high: the air there thins away exponentially, white against
   the horizon, blue above it, nothing on the night side, amber where the sun
   is setting. Distance, lean and zoom need no special case. The thickness is
   about seven times the real one, or it would be a third of a pixel wide. */
varying vec3 vVP; varying vec3 vVC;
/*@air*/
void main(){
  vec3 d=normalize(vVP);
  float t=dot(vVC,d);
  vec3 q=d*t-vVC;                          // closest approach, from the centre
  float r=length(q);                       // the planet is the unit sphere; the shell may be lifted
  float alt=max(r-1.0,0.0);
  vec3 n=q/max(length(q),1e-5);
  float sd=dot(n,SUN_V);
  float H=0.0110*sqrt(uAir.x);
  float dens=exp(-alt/H)*(1.0-smoothstep(0.020,0.030,alt));
  float day=smoothstep(-0.14,0.42,sd);
  vec3 c=mix(vec3(0.12,0.30,0.90),vec3(0.46,0.68,0.98),pow(dens,1.6));
  c=mix(c,vec3(0.62,0.58,0.50),0.35*uAir.w*dens);
  c*=mix(vec3(1.0),vec3(1.7,0.82,0.36),0.75*exp(-pow((sd+0.02)/0.13,2.0)));
  float a=clamp(dens*day*1.05,0.0,1.0);
  gl_FragColor=vec4(airOut(c*(0.35+0.65*dens)),a);
}
