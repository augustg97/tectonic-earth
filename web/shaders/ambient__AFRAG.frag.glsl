precision highp float;
/* THE AMBIENT GLOBE (ambient.html, WP-10 plan C; moved here from the page on
   2026-09-08 so check_shader.py validates it). Two sheets carried toward each
   other by the crust in motion, as the app's lite material does (3.40), under
   the light and the air every lit surface shares (_air.glsl). */
uniform sampler2D sheetA, sheetB, dispA; uniform float mixf, uWarp; uniform vec2 uPx;   // the sheets' size in texels
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
/*@air*/
/*@icefront*/
/*@iceshare*/
/*@motion*/
/*@seablue*/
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
  vec2 ua=vUv, ub=vUv; float mm=mixf;
  if(uWarp>0.5){ vec4 mv=mvWay(dispA,vUv); if(mvShare>=0.0) mm=mvShare; ua+=mvOff(vUv,mv.xy); ub+=mvOff(vUv,mv.zw); }
  float tpp=uPx.x>0.5 ? max(length(dFdx(vUv)*uPx),length(dFdy(vUv)*uPx)) : 9.0, m=1.0-smoothstep(0.80,1.30,tpp);
  vec4 cA=seaBlue(crisp(sheetA,ua,m)); float rgA=gRough; vec4 cB=mixf>0.001?seaBlue(crisp(sheetB,ub,m)):cA;
  float gm=iceShare(vUv,mm);           // where ice comes or goes between the two, its edge travels (3.39)
  gRough=mix(rgA,gRough,gm);
  vec3 col=mix(cA.rgb,cB.rgb,gm); float al=mix(cA.a,cB.a,gm);
  if(gm>0.002&&gm<0.998&&mixf>0.001){      // the app's hand-over (3.40): broad tones blend, grain and shores pass from one picture to the other place by place
    vec3 lA=seaBlue(textureLod(sheetA,ua,3.0)).rgb, lB=seaBlue(textureLod(sheetB,ub,3.0)).rgb, cp=mvDir(ua);
    float tn=clamp(0.5+1.5*(0.62*iceRag(cp*14.0+3.0)+0.38*iceRag(cp*41.0+11.0)),0.0,1.0)*0.70, gd=smoothstep(tn,tn+0.30,gm), same=1.0-smoothstep(0.1,0.4,abs(cA.a-cB.a));
    vec3 sharp=clamp(mix(lA,lB,gm)+mix(cA.rgb-lA,cB.rgb-lB,gd),0.0,1.0);
    col=mix(mix(cA.rgb,cB.rgb,gd),sharp,same); al=mix(mix(cA.a,cB.a,gd),al,same);
  }
  float sea=(1.0-smoothstep(0.55,0.90,al))
           *(1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))));
  /* Between the texels: a grain a few km wide, bound to the ground, strong where the
     picture itself is rough (ranges, broken coasts) and faint on plains and ice. */
  if(m>0.01&&sea<0.9){ vec2 tq=ua*uPx; col*=1.0+m*(1.0-sea)*(iceRag(vec3(tq*0.62,3.0))+0.8*iceRag(vec3(tq*1.21,9.0)))*min(0.30,0.035+3.2*gRough); }
  { float lo_=vUv.x*6.28318531-3.14159265, la_=1.57079633-vUv.y*3.14159265; gSeaP=vec3(cos(la_)*cos(lo_),sin(la_),cos(la_)*sin(lo_)); }
    col=sunAndAir(col,normalize(vVN),normalize(-vVP),sea);
  gl_FragColor=vec4(col,1.0);
}
