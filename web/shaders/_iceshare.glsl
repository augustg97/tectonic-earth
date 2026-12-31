/* The share of the later picture here, m where neither age or both have ice (build/build_icefront.py):
   iceTex holds every age's map, 16 by 16 cells of 256 x 128, uIceN the pair's two places in it. */
uniform sampler2D iceTex; uniform vec2 uIceN; uniform float uIceM;
float iceMap(float n, vec2 q){
  float r=floor((n+0.5)/16.0), c=n-16.0*r;
  return (texture2D(iceTex,vec2((c*256.0+1.0+fract(q.x)*254.0)/4096.0,(15.0-r+clamp(q.y,0.004,0.996))/16.0)).r*255.0-128.0)*0.1;
}
float iceRag(vec3 x){ vec3 i=floor(x), f=fract(x); f=f*f*(3.0-2.0*f); float s=0.0;
  for(int k=0;k<8;k++){ vec3 o=vec3(mod(float(k),2.0),mod(floor(float(k)/2.0),2.0),floor(float(k)/4.0)), h=fract((i+o)*vec3(0.1031,0.1030,0.0973)); h+=dot(h,h.yzx+33.33); vec3 w=mix(1.0-f,f,o); s+=fract((h.x+h.y)*h.z)*w.x*w.y*w.z; }
  return s-0.5; }
float iceShare(vec2 q, float m){
  if(uIceN.x<0.0||m<0.002||m>0.998) return m;
  float a=iceMap(uIceN.x,q), b=iceMap(uIceN.y,q), lo=min(a,b), hi=max(a,b), e=smoothstep(-0.9,-0.3,hi)*(1.0-smoothstep(0.0,1.5,lo)); if(e<0.003) return m;
  float ln=q.x*6.28318531, la=(q.y-0.5)*3.14159265; vec3 p=vec3(cos(la)*cos(ln),sin(la),cos(la)*sin(ln));
  float F=iceMix(a,b,m,uIceM)+(iceRag(p*7.0)*1.3+iceRag(p*19.0+5.0)*1.2+iceRag(p*53.0+9.0)*0.9+iceRag(p*150.0)*0.5)*min(1.0,6.0*m*(1.0-m));
  float s=smoothstep(-0.22,0.22,b>a?F:-F); s=mix(b>a?0.0:1.0,s,b>a?smoothstep(0.0,0.06,m):smoothstep(0.0,0.06,1.0-m)); s=mix(b>a?1.0:0.0,s,b>a?smoothstep(0.0,0.06,1.0-m):smoothstep(0.0,0.06,m));
  return mix(m,s,e);
}
