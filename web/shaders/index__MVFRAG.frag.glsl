precision highp float;
/* THE CRUST IN MOTION (3.40). Until now a point on the globe asked the drift
   map how far the crust UNDER IT AT THE KEYFRAME would go, and looked that far
   back and that far on. That is right only where a whole neighbourhood moves
   alike. Ahead of a moving continent the sea did not know what was coming; at
   a plate's edge the picture was cut along a line that stood still; and each
   five million years began at a new, constant speed. These passes find, for
   every point of the moving globe, which crust is there now.

   uPass 0, once a keyframe: the drift as a vector in space (radians), evened
   out over about 200 km with land counting far more than sea. The sea beside a
   continent goes with it, two lands that meet share the shortening between
   them, and a rift opens over a belt. Its fourth number is the height of the
   ground thereabouts, which decides who overrides whom.
   uPass 1, every frame: how far that crust has come by now. The path runs
   through the keyframes with the mean of the speeds before and after each, so
   nothing starts or stops at one.
   uPass 2, every frame: for each point the crust x with x + d(x) = here, looked
   for from thirteen sides. Where two plates both claim the point, the higher
   ground rides over the lower and the sea goes under. Written as the way back
   to that crust at the younger keyframe (xy) and on to it at the older (zw),
   east and north, as the sine of the arc (_motion.glsl reads it). */
uniform sampler2D drift, elevA, wP, wC, wN, stepT;
uniform float uPass, uM; uniform vec2 uHave;     // the drift before and after this interval is here (0 to 1)
varying vec2 vUv;
const float PI=3.14159265359;
/*@motion*/
vec3 vAt(vec2 q){                               // the baked drift, in space
  vec3 d=texture2D(drift,q).rgb, p=mvDir(q);
  vec2 v=(d.rg*255.0/127.5-1.0)*radians(12.0);
  return mvE(p)*v.x+mvN(p)*v.y;
}
float hAt(vec2 q){ float a=texture2D(elevA,q).r*2.0-1.0; return sign(a)*a*a*8000.0; }
vec3 go(sampler2D t, vec3 p){ return texture2D(t,mvUv(p)).xyz; }
void main(){
  vec3 p=mvDir(vUv);
  if(uPass<0.5){
    vec3 E=mvE(p), N=mvN(p), sum=vec3(0.0); float ws=0.0, h=0.0, hw=0.0;
    for(int k=0;k<49;k++){
      float r=radians(4.6)*sqrt((float(k)+0.2)/49.0), a=float(k)*2.39996323;
      vec2 q=mvUv(normalize(p+(E*cos(a)+N*sin(a))*r)); float z=hAt(q), g=exp(-0.5*r*r/(0.030*0.030));
      float l=g*(0.03+smoothstep(-1800.0,-100.0,z)); sum+=vAt(q)*l; ws+=l;
      g*=g; h+=g*clamp(z,-6000.0,5000.0); hw+=g;
    }
    sum/=ws; gl_FragColor=vec4(sum-p*dot(sum,p),h/hw*0.001);
  } else if(uPass<1.5){
    vec4 c=texture2D(wC,vUv); vec3 w=c.xyz, b=go(wP,normalize(p-go(wP,normalize(p-w)))), n=go(wN,normalize(p+w));
    vec3 a0=0.5*(w+mix(w,b,uHave.x)), a1=0.5*(w+mix(w,n,uHave.y));
    float m=uM, m2=m*m, m3=m2*m;
    gl_FragColor=vec4(w*(3.0*m2-2.0*m3)+a0*(m3-2.0*m2+m)+a1*(m3-m2),c.w);
  } else {
    vec3 E=mvE(p), N=mvN(p), best=p; float top=-1e9, far=radians(1.5)+radians(9.0)*uM;
    for(int k=0;k<13;k++){
      float a=float(k)*1.04719755+(k>6?0.5236:0.0), r=k==0?0.0:(k>6?far:far*0.45); vec3 cr=p; vec4 d;
      cr=normalize(p-go(stepT,normalize(p+(E*cos(a)+N*sin(a))*r)));
      for(int i=0;i<4;i++) cr=normalize(p-go(stepT,cr));
      d=texture2D(stepT,mvUv(cr)); float miss=length(normalize(cr+d.xyz)-p);
      float mark=d.w-miss*900.0-(k==0?0.0:0.02); if(mark>top){ top=mark; best=cr; }
    }
    vec3 xb=normalize(p+go(wC,best)-go(stepT,best)), xa=normalize(p-go(stepT,best));
    gl_FragColor=vec4(dot(xa,E),dot(xa,N),dot(xb,E),dot(xb,N));
  }
}
