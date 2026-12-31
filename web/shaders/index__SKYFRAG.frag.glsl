precision highp float;
/* THE LAND AS THE SKY FEELS IT (3.40). The clouds used to ask the 10 km height
   map about the ground under them, so every rule that reads "over land" or "off
   this coast" switched along the coastline, or along copies of it a few degrees
   off: a bank that stopped along a line a hundred kilometres from Chile, a fog
   that ended at the beach. Air does not know a coast that well. This pass
   gathers, for the whole globe on a small grid, what the ground does to the air
   over some hundreds of kilometres, and the clouds read only that.
   uPass 0, from the pair's heights and rain: x land, y rain weighted by land,
   z the cold-water deck's place off a west-facing shore, w height (km).
   uPass 1, that spread out: x and y by about 300 km, z by 250, w by 90.
   uPass 2, the last sky a step on its way to the new one (3.42.1). */
uniform sampler2D elevA, elevB, rainA, rainB, sky, was;
uniform float mixf, uPass, uK;
varying vec2 vUv;
const float PI=3.14159265359;
float hAt(vec2 q){
  q=vec2(fract(q.x),clamp(q.y,0.001,0.999));
  float a=texture2D(elevA,q).r*2.0-1.0, h=sign(a)*a*a*8000.0;
  if(mixf>0.00001){ float b=texture2D(elevB,q).r*2.0-1.0; h=mix(h,sign(b)*b*b*8000.0,mixf); }
  return h;
}
float slope(vec2 q){ return smoothstep(-2500.0,300.0,hAt(q)); }
void main(){
  if(uPass>1.5){ gl_FragColor=mix(texture2D(was,vUv),texture2D(sky,vUv),uK); return; }
  float lat=(vUv.y-0.5)*PI, cs=1.0/max(0.10,cos(lat));
  if(uPass<0.5){
    float h=hAt(vUv), land=smoothstep(-80.0,160.0,h);
    vec2 q=vec2(vUv.x,clamp(vUv.y,0.001,0.999));
    float rain=texture2D(rainA,q).r; if(mixf>0.00001) rain=mix(rain,texture2D(rainB,q).r,mixf);
    /* A deck lies over the cold current at the eastern edge of an open ocean: a coast to the east, open water to the west. */
    float c2=1.0/max(0.35,cos(lat)), lW=0.0, lE=0.0;
    if(abs(lat)<0.95){
      for(int k=0;k<8;k++){ float f=float(k); lW+=slope(vUv-vec2((7.0+4.6*f)/360.0*c2,(fract(f*0.618)-0.5)*5.0/180.0)); }
      for(int k=0;k<10;k++){ float f=float(k); lE+=slope(vUv+vec2((1.0+2.0*f)/360.0*c2,(fract(f*0.618)-0.5)*3.0/180.0)); }
    }
    gl_FragColor=vec4(land,rain*land,(1.0-smoothstep(0.06,0.34,lW/8.0))*smoothstep(0.02,0.45,lE*0.1),max(h,0.0)*0.001);
    return;
  }
  vec4 s=vec4(0.0), w=vec4(0.0);
  for(int k=0;k<72;k++){                                   // an even scatter over a disc, in degrees of arc
    float f=(float(k)+0.5)/72.0, r=7.0*sqrt(f), a=float(k)*2.39996323;
    vec2 q=vUv+vec2(cos(a)*r/360.0*cs,sin(a)*r/180.0);
    if(q.y>1.0){ q.y=2.0-q.y; q.x+=0.5; } else if(q.y<0.0){ q.y=-q.y; q.x+=0.5; }
    vec4 g=exp(-0.5*r*r/vec4(7.3,7.3,5.0,0.7)), t=texture2D(sky,vec2(fract(q.x),q.y));
    s+=g*t; w+=g;
  }
  gl_FragColor=s/w;
}
