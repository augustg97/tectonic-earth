/* THE CRUST UNDER A POINT OF THE MOVING GLOBE (3.40), as index__MVFRAG found it. A direction in the sheets' own frame,
   its east and north, and back to the map. */
vec3 mvDir(vec2 q){ float lo=q.x*6.28318530718, la=(q.y-0.5)*3.14159265359, c=cos(la); return vec3(-c*cos(lo),sin(la),c*sin(lo)); }
vec2 mvUv(vec3 p){ return vec2(atan(p.z,-p.x)/6.28318530718,asin(clamp(p.y,-1.0,1.0))/3.14159265359+0.5); }
vec3 mvE(vec3 p){ float r=length(p.xz); return r<1e-6?vec3(0.0,0.0,1.0):vec3(p.z,0.0,-p.x)/r; }
vec3 mvN(vec3 p){ return cross(mvE(p),p)*-1.0; }
/* Two plates meet along a line, and the map has a point every 20 to 40 km: read smoothly across that line it would give
   crust that is on neither. So the four points round the place are told apart into the two crusts they may belong to,
   and the side with more weight is read by itself: the line stays a line, and smooth. */
vec4 mvRead(sampler2D t, vec2 q){
  vec2 n=vec2(textureSize(t,0)), s=vec2(fract(q.x),clamp(q.y,0.0,1.0))*n-0.5, i=floor(s), f=s-i; i+=0.5;
  vec4 a=texture2D(t,i/n), b=texture2D(t,(i+vec2(1.0,0.0))/n), c=texture2D(t,(i+vec2(0.0,1.0))/n), d=texture2D(t,(i+vec2(1.0,1.0))/n);
  vec4 w=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y);
  vec4 k=vec4(1.0,step(length(b-a),0.012),step(length(c-a),0.012),step(length(d-a),0.012)), g=w*k, o=w-g;
  if(g.x+g.y+g.z+g.w<0.5) g=o;
  return (a*g.x+b*g.y+c*g.z+d*g.w)/max(g.x+g.y+g.z+g.w,1e-5);
}
/* From the way (sines east and north) to an offset on the map, taken the short way round. */
vec2 mvOff(vec2 q, vec2 v){
  vec3 p=mvDir(q), t=mvE(p)*v.x+mvN(p)*v.y; vec2 o=mvUv(normalize(p*sqrt(max(0.0,1.0-dot(v,v)))+t))-q;
  o.x-=floor(o.x+0.5); return o;
}
