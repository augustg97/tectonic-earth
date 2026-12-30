precision highp float;
/* THE AMBIENT GLOBE (ambient.html, WP-10 plan C; moved here from the page on
   2026-09-08 so check_shader.py validates it). Two sheets carried toward each
   other on the displacement warp -- the same contract as the app's lite
   material, without the height field: a coastline that moves within an
   interval dissolves over that interval, which at ambient speeds is a few
   seconds and below notice -- under
   the light and the air every lit surface shares (_air.glsl). */
uniform sampler2D sheetA, sheetB, dispA; uniform float mixf, uWarp;
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
/*@air*/
const float V_DEG=12.0;
vec2 warpAt(vec2 uv){
  if(uWarp<0.5) return vec2(0.0);
  vec3 d=texture2D(dispA,uv).rgb;
  float dE=(d.r*2.0-1.0)*V_DEG, dN=(d.g*2.0-1.0)*V_DEG;
  float cl=max(cos(radians(uv.y*180.0-90.0)),0.15);
  return vec2(dE/(cl*360.0), dN/180.0);
}
void main(){
  vec2 w=warpAt(vUv);
  vec4 cA=texture2D(sheetA,vUv-mixf*w), cB=texture2D(sheetB,vUv+(1.0-mixf)*w);
  vec3 col=mix(cA.rgb,cB.rgb,mixf);
  float sea=(1.0-smoothstep(0.55,0.90,mix(cA.a,cB.a,mixf)))
           *(1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))));
  { float lo_=vUv.x*6.28318531-3.14159265, la_=1.57079633-vUv.y*3.14159265; gSeaP=vec3(cos(la_)*cos(lo_),sin(la_),cos(la_)*sin(lo_)); }
    col=sunAndAir(col,normalize(vVN),normalize(-vVP),sea);
  gl_FragColor=vec4(col,1.0);
}
