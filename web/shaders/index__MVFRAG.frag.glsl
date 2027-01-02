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

   uPass 7 to 10, once a keyframe: how far every place is from that age's shore, land above 0, in thousands of km. 7 is the
   share of land in a cell, 8 marks the cells the shore runs through, 9 hands the nearest of them on from cell to cell in
   ever shorter leaps (uM cells), 10 measures. Pass 2 finds from two of these when the shore goes by (3.56). */
uniform sampler2D trace; uniform vec4 uTurn[48];
uniform sampler2D drift, elevA, wP, wC, wN, stepT, shA, shB; uniform float uShore;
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
    /* the shore goes from where it was to where it will be: a place close to the first is passed early, one close to the other late. The far inland counts less and less, or a sea that opens there would wait. */
    float oz=0.0; if(uShore>0.5&&uHalf<0.5){ float a=abs(texture2D(shA,mvUv(xa)).r), b=abs(texture2D(shB,mvUv(xb)).r); a=a/(1.0+2.5*a)+0.004; b=b/(1.0+2.5*b)+0.004; oz=2.0*floor(a/(a+b)*198.0+1.5); }
    gl_FragColor=vec4(dot(xa,E)+(uHalf>0.5?0.0:2.0*(1.0+floor(share*200.0+0.5))),dot(xa,N),dot(xb,E)+oz,dot(xb,N));
  } else if(uPass<3.5) gl_FragColor=vec4(uM<0.0?p:normalize(p+go(stepT,p)),1.0);
  else if(uPass<4.5){ vec4 v=mvWay(drift,vUv); gl_FragColor=mvRead(trace,vUv+mvOff(vUv,v.xy)); }
  else if(uPass<5.5) gl_FragColor=mvRead(trace,mvUv(normalize(p+go(wC,p))));
  else if(uPass>6.5){
    vec2 c=1.0/vec2(512.0,256.0);
    if(uPass<7.5){ float s=0.0; for(int i=0;i<16;i++) s+=step(0.0,hAt(vUv+(vec2(mod(float(i),4.0),floor(float(i)*0.25))-1.5)*0.25*c)); gl_FragColor=vec4(s/16.0); }
    else if(uPass<8.5){
      float s=texture2D(trace,vUv).r-0.5; vec3 q=vec3(0.0); float n=0.0;
      for(int i=0;i<4;i++){ vec2 o=i<2?vec2(c.x,0.0):vec2(0.0,c.y); vec2 u=vUv+(mod(float(i),2.0)<0.5?o:-o); float t=texture2D(trace,vec2(u.x,clamp(u.y,0.5*c.y,1.0-0.5*c.y))).r-0.5; if((s>=0.0)!=(t>=0.0)){ float f=abs(s)/max(abs(s)+abs(t),1e-3); q+=mix(p,mvDir(u),f); n+=1.0; } }
      gl_FragColor=n>0.5?vec4(normalize(q),1.0):vec4(0.0);
    } else {
      vec4 near=vec4(0.0); float top=-2.0;
      for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){ vec2 u=vUv+vec2(float(x),float(y))*(uPass<9.5?uM:0.0)*c; if(u.y<0.0||u.y>1.0) continue; vec4 t=texture2D(trace,vec2(fract(u.x),u.y)); if(t.w>0.5){ float e=dot(t.xyz,p); if(e>top){ top=e; near=t; } } }
      gl_FragColor=uPass<9.5?near:vec4((texture2D(shA,vUv).r>=0.5?1.0:-1.0)*(near.w>0.5?6.371*acos(clamp(top,-1.0,1.0)):9.0));
    }
  }
  else { vec4 t=uTurn[int(texture2D(drift,vUv).r*255.0+0.5)]; gl_FragColor=t.w<1.5?vec4(p+2.0*cross(t.xyz,cross(t.xyz,p)+t.w*p),1.0):vec4(p,0.0); }
}
