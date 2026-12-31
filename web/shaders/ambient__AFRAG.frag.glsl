precision highp float;
/* THE AMBIENT GLOBE (ambient.html, WP-10 plan C; moved here from the page on
   2026-09-08 so check_shader.py validates it). Two sheets carried toward each
   other on the displacement warp -- the same contract as the app's lite
   material, without the height field: a coastline that moves within an
   interval dissolves over that interval, which at ambient speeds is a few
   seconds and below notice -- under
   the light and the air every lit surface shares (_air.glsl). */
uniform sampler2D sheetA, sheetB, dispA; uniform float mixf, uWarp; uniform vec2 uPx;   // the sheets' size in texels
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
/*@air*/
/*@icefront*/
/*@iceshare*/
const float V_DEG=12.0;
vec2 warpAt(vec2 uv){
  if(uWarp<0.5) return vec2(0.0);
  vec3 d=texture2D(dispA,uv).rgb;
  float dE=(d.r*2.0-1.0)*V_DEG, dN=(d.g*2.0-1.0)*V_DEG;
  float cl=max(cos(radians(uv.y*180.0-90.0)),0.15);
  return vec2(dE/(cl*360.0), dN/180.0);
}
/* MAGNIFIED, NOT SMEARED (3.39). Near the middle of the globe a texel covers one
   and a half to two pixels. Catmull-Rom keeps the edges the bake drew, as the
   app's LFRAG does, and a light unsharp step gives back what the sheets' own
   averaging took. Both leave where the sheet is minified, toward the limb. */
float gRough=0.0;    // how much the picture changes from texel to texel here
vec4 crisp(sampler2D t, vec2 uv, float m){
  vec4 b=texture2D(t,uv); if(m<0.01) return b;
  vec2 sp=uv*uPx, p1=floor(sp-0.5)+0.5, f=sp-p1;
  vec2 w0=f*(-0.5+f*(1.0-0.5*f)), w1=1.0+f*f*(-2.5+1.5*f), w2=f*(0.5+f*(2.0-1.5*f)), w3=f*f*(-0.5+0.5*f), w12=w1+w2;
  vec2 p0=(p1-1.0)/uPx, p3=(p1+2.0)/uPx, p12=(p1+w2/w12)/uPx;
  vec4 r=texture2D(t,vec2(p0.x,p0.y))*w0.x*w0.y+texture2D(t,vec2(p12.x,p0.y))*w12.x*w0.y+texture2D(t,vec2(p3.x,p0.y))*w3.x*w0.y
        +texture2D(t,vec2(p0.x,p12.y))*w0.x*w12.y+texture2D(t,vec2(p12.x,p12.y))*w12.x*w12.y+texture2D(t,vec2(p3.x,p12.y))*w3.x*w12.y
        +texture2D(t,vec2(p0.x,p3.y))*w0.x*w3.y+texture2D(t,vec2(p12.x,p3.y))*w12.x*w3.y+texture2D(t,vec2(p3.x,p3.y))*w3.x*w3.y;
  vec2 o=1.25/uPx;
  vec3 soft=0.25*(texture2D(t,uv+vec2(o.x,o.y)).rgb+texture2D(t,uv+vec2(-o.x,o.y)).rgb+texture2D(t,uv+vec2(o.x,-o.y)).rgb+texture2D(t,uv-o).rgb);
  vec3 c=r.rgb+clamp((r.rgb-soft)*0.55,vec3(-0.08),vec3(0.08));
  gRough=dot(abs(r.rgb-soft),vec3(0.33));
  return vec4(mix(b.rgb,clamp(c,0.0,1.0),m),b.a);
}
void main(){
  vec2 w=warpAt(vUv);
  float tpp=uPx.x>0.5 ? max(length(dFdx(vUv)*uPx),length(dFdy(vUv)*uPx)) : 9.0, m=1.0-smoothstep(0.80,1.30,tpp);
  vec4 cA=crisp(sheetA,vUv-mixf*w,m), cB=mixf>0.001?crisp(sheetB,vUv+(1.0-mixf)*w,m):cA;
  float gm=iceShare(vUv,mixf);           // where ice comes or goes between the two, its edge travels (3.39)
  vec3 col=mix(cA.rgb,cB.rgb,gm);
  float sea=(1.0-smoothstep(0.55,0.90,mix(cA.a,cB.a,gm)))
           *(1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))));
  /* Between the texels: a grain a few km wide, bound to the ground, strong where the
     picture itself is rough (ranges, broken coasts) and faint on plains and ice. */
  if(m>0.01&&sea<0.9){ vec2 tq=(vUv-mixf*w)*uPx; col*=1.0+m*(1.0-sea)*(iceRag(vec3(tq*0.62,3.0))+0.8*iceRag(vec3(tq*1.21,9.0)))*min(0.30,0.035+3.2*gRough); }
  { float lo_=vUv.x*6.28318531-3.14159265, la_=1.57079633-vUv.y*3.14159265; gSeaP=vec3(cos(la_)*cos(lo_),sin(la_),cos(la_)*sin(lo_)); }
    col=sunAndAir(col,normalize(vVN),normalize(-vVP),sea);
  gl_FragColor=vec4(col,1.0);
}
