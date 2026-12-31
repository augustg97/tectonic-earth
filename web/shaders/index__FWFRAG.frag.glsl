precision highp float;
/* WHERE THE CRUST IS NOW (3.41). index__MVFRAG's trace says, for every point of the globe, where its crust was when the
   ground was drawn. This turns it round: for every point as it was then, where that crust is now, for the corners of the
   tiles (index__TVERT). It is looked for from where it was a frame ago (was, if uHave.y is 1) by Newton's method; w is 0
   where the crust is gone. uHave.x is how far the way back to the younger keyframe counts. There is one place in the
   code that looks back, in a loop: written out, the twelve of them took the card's compiler five seconds. */
varying vec2 vUv; uniform sampler2D was, trace, drift; uniform vec2 uHave; uniform float uM;
/*@motion*/
void main(){
  vec3 p=mvDir(vUv), T0=mvE(p), T1=mvN(p);
  vec4 g0=uHave.y>0.5?texture2D(was,vUv):vec4(p,1.0); vec3 xn=normalize(g0.xyz);
  if(g0.w<0.5){ vec4 nb=texture2D(was,vUv+vec2(cos(uM),sin(uM))*vec2(0.006,0.012)); if(nb.w>0.5) xn=normalize(nb.xyz); }     // lost: start from a neighbour, another one each time
  vec3 b0=vec3(0.0), be=vec3(0.0), xe=vec3(0.0), xo=vec3(0.0); float ok=0.0;
  for(int i=0;i<13;i++){
    int k=i-(i/3)*3; if(k==0){ xe=mvE(xn); xo=mvN(xn); }
    vec3 at3=k==0?xn:normalize(xn+(k==1?xe:xo)*0.012);
    vec2 u=mvUv(at3); if(uHave.x>0.004) u+=mvOff(u,mvWay(drift,u).xy*uHave.x);
    vec4 r=mvRead(trace,u);
    if(k==0){ b0=r.xyz; float miss=length(p-b0); ok=miss<0.012&&r.w>0.5?1.0:0.0; if(miss<2e-5||i==12) break; }
    else if(k==1) be=r.xyz-b0;
    else{
      vec3 dm=p-b0, bn=r.xyz-b0; vec2 c0=vec2(dot(be,T0),dot(be,T1)), c1=vec2(dot(bn,T0),dot(bn,T1)), rr=vec2(dot(dm,T0),dot(dm,T1)); float J=c0.x*c1.y-c0.y*c1.x;
      vec3 st=abs(J)<4e-5?dm*0.7:(xe*(rr.x*c1.y-rr.y*c1.x)+xo*(c0.x*rr.y-c0.y*rr.x))*0.012/J; xn=normalize(xn+st*min(1.0,0.12/max(length(st),1e-6)));
    }
  }
  gl_FragColor=vec4(xn,ok);
}
