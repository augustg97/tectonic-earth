/* THE CRUST UNDER A POINT OF THE MOVING GLOBE (3.40), as index__MVFRAG found it. A direction in the sheets' own frame,
   its east and north, and back to the map. */
vec3 mvDir(vec2 q){ float lo=q.x*6.28318530718, la=(q.y-0.5)*3.14159265359, c=cos(la); return vec3(-c*cos(lo),sin(la),c*sin(lo)); }
vec2 mvUv(vec3 p){ return vec2(atan(p.z,-p.x)/6.28318530718,asin(clamp(p.y,-1.0,1.0))/3.14159265359+0.5); }
vec3 mvE(vec3 p){ float r=length(p.xz); return r<1e-6?vec3(0.0,0.0,1.0):vec3(p.z,0.0,-p.x)/r; }
vec3 mvN(vec3 p){ return cross(mvE(p),p)*-1.0; }
/* Two plates meet along a line, and the map has a point every 20 to 40 km: read smoothly across that line it would give
   crust that is on neither. So the four points round the place are told apart into the two crusts they may belong to,
   and the side with more weight is read by itself: the line stays a line, and smooth. Apart means nearly three times
   as far from each other as the points of the map are (3.43). It was 76 km on any map, which the far corner of a cell
   reaches as soon as the ground is drawn out by 1.4: whole regions fell into cells with an edge round each. */
float mvOne=1.0;      // stays 1 as long as every point read round a place belongs to one crust (index__TVERT asks)
vec4 mvRead(sampler2D t, vec2 q){
  vec2 n=vec2(textureSize(t,0)), s=vec2(fract(q.x),clamp(q.y,0.0,1.0))*n-0.5, i=floor(s), f=s-i; i+=0.5;
  vec4 a=texture2D(t,i/n), b=texture2D(t,(i+vec2(1.0,0.0))/n), c=texture2D(t,(i+vec2(0.0,1.0))/n), d=texture2D(t,(i+vec2(1.0,1.0))/n);
  vec4 w=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y);
  float m=9.1/n.y; vec4 k=vec4(1.0,step(length(b-a),m),step(length(c-a),m),step(length(d-a),1.41*m)), g=w*k, o=w-g;
  mvOne*=k.y*k.z*k.w; if(g.x+g.y+g.z+g.w<0.5) g=o;
  return (a*g.x+b*g.y+c*g.z+d*g.w)/max(g.x+g.y+g.z+g.w,1e-5);
}
/* The map itself: xy back to the younger keyframe, zw on to the older, and in whole twos of x the share of the older
   picture here (mvShare, 0 to 1; below 0 it is just the moment). It is the moment nearly everywhere. Where a rift opens
   the younger picture has only its two shores, drawn out over the gap, and the older one has the sea floor; where a plate
   goes under it is the other way about. Each point takes the picture that knows the place. */
float mvShare=-1.0;
/* When the shore passes a place between the two ages, 0 to 1 (0: not known): packed in whole twos of z (3.56, index__MVFRAG). */
float mvOrder=0.0;
vec4 mvWay(sampler2D t, vec2 q){
  vec2 n=vec2(textureSize(t,0)), s=vec2(fract(q.x),clamp(q.y,0.0,1.0))*n-0.5, i=floor(s), f=s-i; i+=0.5;
  vec4 v[4]; vec4 k, kz, w=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y), same, g, o; vec4 r=vec4(0.0);
  for(int j=0;j<4;j++){ vec4 c=texture2D(t,(i+vec2(mod(float(j),2.0),floor(float(j)*0.5)))/n); float m=floor(c.x*0.5+0.5), mz=floor(c.z*0.5+0.5); c.x-=2.0*m; c.z-=2.0*mz; v[j]=c; k[j]=m; kz[j]=mz; same[j]=step(length(c-v[0]),0.012); }
  g=w*same; o=w-g; if(g.x+g.y+g.z+g.w<0.5) g=o; g/=max(g.x+g.y+g.z+g.w,1e-5);
  vec4 z=step(0.5,k); mvOne*=same.y*same.z*same.w*(1.0-abs(z.x+z.y+z.z+z.w-4.0*z.x)*0.25);
  mvShare=k.x<0.5?-1.0:(dot(k,g)-1.0)/200.0; mvOrder=dot(kz,g)/200.0;
  for(int j=0;j<4;j++) r+=v[j]*g[j]; return r;
}
/* From the way (sines east and north) to an offset on the map, taken the short way round. */
vec2 mvOff(vec2 q, vec2 v){
  vec3 p=mvDir(q), t=mvE(p)*v.x+mvN(p)*v.y; vec2 o=mvUv(normalize(p*sqrt(max(0.0,1.0-dot(v,v)))+t))-q;
  o.x-=floor(o.x+0.5); return o;
}
/* The height at the moment, where one age has land and the other sea. Mixed evenly, 300 m of plain over 40 m of sea stays
   dry until the last eighth of the interval, and then a whole inland sea stood there at once. The shore is crossed in the
   order of the heights' small powers, so a sea comes in over most of the interval, low ground first.
   A wide plain is all of one height, though, and went under in one step: 300,000 km2 at 546 Ma. So the sea now also
   travels, from the shore of the one age to that of the other (mvOrder, 3.56). */
float shoreMix(float a, float b, float m){
  if(a*b>=0.0) return mix(a,b,m);
  float c=a/(a-b), s=pow(abs(a),0.35), t=pow(abs(b),0.35); if(mvOrder>0.002){ s=clamp(s/t,0.4,2.5)*mvOrder; t=1.0-mvOrder; } float k=clamp(s/(s+t),0.02,0.98);
  return mix(a,b,m<k?m*c/k:c+(m-k)*(1.0-c)/(1.0-k));
}
