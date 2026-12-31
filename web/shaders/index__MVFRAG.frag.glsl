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
   east and north, as the sine of the arc (_motion.glsl reads it).

   uPass 3 to 6 keep the trace of a piece of carried ground: for every point of
   a keyframe, where its crust was at the age the ground was drawn. 3 starts one
   from the present moment (uM below 0: at the keyframe itself), 4 takes it to
   the next older keyframe, 5 to the next younger, along the same paths the
   picture moves on; 6 makes one from the plates' own rotations, for a drag
   that passes ages whose drift has not come. w is 0 where there is none.

   uPass 7 (3.41) turns the trace round: for every point of the globe as it was when the ground was drawn, where that
   crust is now. It is looked for from where it was a frame ago (wC, where uHave.y is 1), by Newton's method on the
   trace; w is 0 where the crust is gone. uHave.x is how far the way back to the younger keyframe counts. */
uniform sampler2D trace; uniform vec4 uTurn[48];
uniform sampler2D drift, elevA, wP, wC, wN, stepT;
uniform float uPass, uM, uHalf; uniform vec2 uHave;     // the drift before and after this interval is here (0 to 1)
varying vec2 vUv;
const float PI=3.14159265359;
/*@motion*/
vec3 vAt(vec2 q){                               // the baked drift, in space
  vec3 d=texture2D(drift,q).rgb, p=mvDir(q);
  vec2 v=(d.rg*255.0/127.5-1.0)*radians(12.0);
  return mvE(p)*v.x+mvN(p)*v.y;
}
float hAt(vec2 q){ float a=texture2D(elevA,q).r*2.0-1.0; return sign(a)*a*a*8000.0; }
vec4 back(vec3 x){ vec2 q=mvUv(x); if(uHave.x>0.004) q+=mvOff(q,mvWay(drift,q).xy*uHave.x); return mvRead(trace,q); }      // where the crust now at x was when the ground was drawn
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
  } else if(uPass<2.5){
    vec3 E=mvE(p), N=mvN(p), best=p; float top=-1e9, far=radians(1.5)+radians(9.0)*uM;
    for(int k=0;k<13;k++){
      float a=float(k)*1.04719755+(k>6?0.5236:0.0), r=k==0?0.0:(k>6?far:far*0.45); vec3 cr=p; vec4 d;
      cr=normalize(p-go(stepT,normalize(p+(E*cos(a)+N*sin(a))*r)));
      for(int i=0;i<4;i++) cr=normalize(p-go(stepT,cr));
      d=texture2D(stepT,mvUv(cr)); float miss=length(normalize(cr+d.xyz)-p);
      float mark=d.w-miss*900.0-(k==0?0.0:0.02); if(mark>top){ top=mark; best=cr; }
    }
    vec3 xb=normalize(p+go(wC,best)-go(stepT,best)), xa=normalize(p-go(stepT,best));
    /* how much the ground here is stretched since the younger keyframe, and since the older (looked at backwards) */
    vec3 e=mvE(best)*0.021, n=mvN(best)*0.021, de=go(stepT,normalize(best+e))-go(stepT,normalize(best-e)), dn=go(stepT,normalize(best+n))-go(stepT,normalize(best-n)),
      we=go(wC,normalize(best+e))-go(wC,normalize(best-e)), wn=go(wC,normalize(best+n))-go(wC,normalize(best-n));
    float q=1.0/(2.0*0.021*0.021), ja=(1.0+dot(de,e)*q)*(1.0+dot(dn,n)*q)-dot(de,n)*dot(dn,e)*q*q, jw=(1.0+dot(we,e)*q)*(1.0+dot(wn,n)*q)-dot(we,n)*dot(wn,e)*q*q;
    ja=max(ja,0.05); float sa=max(1.0,ja), sb=max(1.0,ja/max(jw,0.05)), wa=(1.0-uM)/(sa*sa), wb=uM/(sb*sb), share=wb/max(wa+wb,1e-6);
    gl_FragColor=vec4(dot(xa,E)+(uHalf>0.5?0.0:2.0*(1.0+floor(share*200.0+0.5))),dot(xa,N),dot(xb,E),dot(xb,N));
  } else if(uPass<3.5) gl_FragColor=vec4(uM<0.0?p:normalize(p+go(stepT,p)),1.0);
  else if(uPass<4.5){ vec4 v=mvWay(drift,vUv); gl_FragColor=mvRead(trace,vUv+mvOff(vUv,v.xy)); }
  else if(uPass<5.5) gl_FragColor=mvRead(trace,mvUv(normalize(p+go(wC,p))));
  else if(uPass>6.5){
    vec4 gs=uHave.y>0.5?texture2D(wC,vUv):vec4(p,1.0); vec3 xn=normalize(gs.xyz), T0=mvE(p), T1=mvN(p); float miss=9.0;
    if(gs.w<0.5){ vec4 nb=texture2D(wC,vUv+vec2(cos(uM),sin(uM))*vec2(0.006,0.012)); if(nb.w>0.5) xn=normalize(nb.xyz); }     // lost: start from a neighbour, another one each time
    for(int i=0;i<4;i++){
      vec4 bk=back(xn); vec3 dm=p-bk.xyz; miss=length(dm); if(miss<2e-5) break;
      vec3 xe=mvE(xn), xo=mvN(xn), be=back(normalize(xn+xe*0.012)).xyz-bk.xyz, bn=back(normalize(xn+xo*0.012)).xyz-bk.xyz;
      vec2 c0=vec2(dot(be,T0),dot(be,T1)), c1=vec2(dot(bn,T0),dot(bn,T1)), rr=vec2(dot(dm,T0),dot(dm,T1)); float J=c0.x*c1.y-c0.y*c1.x;
      vec3 st=abs(J)<4e-5?dm*0.7:(xe*(rr.x*c1.y-rr.y*c1.x)+xo*(c0.x*rr.y-c0.y*rr.x))*0.012/J; xn=normalize(xn+st*min(1.0,0.12/max(length(st),1e-6)));
    }
    vec4 be4=back(xn); gl_FragColor=vec4(xn,length(p-be4.xyz)<0.012&&be4.w>0.5?1.0:0.0);
  }
  else { vec4 t=uTurn[int(texture2D(drift,vUv).r*255.0+0.5)]; gl_FragColor=t.w<1.5?vec4(p+2.0*cross(t.xyz,cross(t.xyz,p)+t.w*p),1.0):vec4(p,0.0); }
}
