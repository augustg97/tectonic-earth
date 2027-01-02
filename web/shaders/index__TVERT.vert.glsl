/* THE GROUND, PIECE BY PIECE (3.41). Every finished tile is laid straight into a picture the size of the screen, at the
   place its crust has now: one instance a tile, on a grid of 16 x 16. aRect is its window on the map, aK the share of
   its four corners, aLay its page in the stack. Ground of another age goes where uMov and fwd (index__FWFRAG) say. */
attribute vec4 aRect, aK; attribute float aLay;
uniform sampler2D fwd, trc, trcO, elevA, elevB, dispA; uniform float uMov, mixf, uDisp, uWarp, uPair, uLoose, uOver; uniform vec3 uCamP; uniform vec2 uTop;      // the finest level's height on the map, and how much of it the zoom shows (3.50)
varying vec2 vQ; varying vec3 vP; varying vec4 vRect, vK; varying float vLay, vKp, vLo;
/* WHERE A PIECE CAME FROM, ASKED AT THE CORNERS (3.47). Each pixel used to follow the two motion maps back by itself, eight points of them
   and four turns of a sphere, in every layer of ground: on a large screen the dearest step of a frame in playback. Those maps have a point every
   20 to 40 km and the mesh of a tile one every 6, so between its corners the way back is straight. Only where two crusts meet (mvOne), near a
   pole or on a very coarse tile does a pixel still find it alone (vFine below 1). */
varying vec2 vQb, vUn; varying vec4 vOf; varying vec3 vAp; varying float vGm, vFine, vOz;
/*@motion*/
vec3 fwdAt(vec2 q){
  vec2 n=vec2(textureSize(fwd,0)), s=vec2(fract(q.x),clamp(q.y,0.0,1.0))*n-0.5, i=floor(s), f=s-i; i+=0.5;
  vec4 a=texture2D(fwd,i/n), b=texture2D(fwd,(i+vec2(1.0,0.0))/n), c=texture2D(fwd,(i+vec2(0.0,1.0))/n), d=texture2D(fwd,(i+vec2(1.0,1.0))/n);
  vec4 w=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y)*(vec4(a.w,b.w,c.w,d.w)+0.001);
  return normalize(a.xyz*w.x+b.xyz*w.y+c.xyz*w.z+d.xyz*w.w);
}
float vDec(float e){ float d=e*2.0-1.0; return sign(d)*d*d*8000.0; }
/* HOW FAR A PIECE HAS KEPT ITS SHAPE (3.43). Ground that was drawn out or sheared since its picture was taken shows as combed
   streaks and is taken away. Each pixel used to judge that from its two neighbours, and the map of where the crust was has a
   point every 40 km: where a plate was being crushed the verdict changed inside every cell of it, and the land came apart in a
   grid of dots while time ran. The corners of the tile's mesh judge it now, over 110 km, and it runs smoothly between them.
   The second verdict is the milder one (3.45.1): a range being squeezed keeps that ground at the very bottom of the pile, for the
   seconds in which nothing else has detail there. */
vec2 keptAt(sampler2D tr, vec3 x){
  vec3 E=mvE(x)*0.009, N=mvN(x)*0.009, a[4];
  /* each of the four goes its own way back to the keyframe: with the middle's way for all, the crushing of the whole interval counted from its first moment, and the land went soft in one frame as time crossed a keyframe (3.45.1) */
  for(int i=0;i<4;i++){ vec2 un=mvUv(normalize(x+(i<2?E:N)*((i&1)==0?1.0:-1.0))); if(uWarp>0.5&&uPair>0.004) un+=mvOff(un,mvWay(dispA,un).xy*uPair); vec4 r=mvRead(tr,un); a[i]=normalize(r.xyz+vec3(0.0,1e-9,0.0)); }
  vec3 e=(a[0]-a[1])/0.018, n=(a[2]-a[3])/0.018; float a1=dot(e,e), a2=dot(e,n), a3=dot(n,n), dt=sqrt(max(a1*a3-a2*a2,0.0));
  float sh=(a1+a3)/max(2.0*dt,1e-6), ar=max(dt,1.0/max(dt,1e-3));
  return vec2((1.0-smoothstep(1.10,1.55,sh))*(1.0-smoothstep(1.6,2.6,ar)),(1.0-smoothstep(1.35,1.95,sh))*(1.0-smoothstep(2.0,3.2,ar)));
}
void main(){
  vec2 q=vec2(aRect.x+uv.x*aRect.z,clamp(aRect.y+uv.y*aRect.w,0.0,1.0));
  vec2 mid=q; vQb=uv; vUn=q; vOf=vec4(0.0); vAp=vec3(0.0); vGm=mixf; vFine=0.0; vOz=0.0;
  if(uMov>0.5){                                   // the whole tile is round the back
    vec4 m=texture2D(fwd,vec2(fract(aRect.x+0.5*aRect.z),clamp(aRect.y+0.5*aRect.w,0.0,1.0))); if(m.w>0.5&&dot(m.xyz,uCamP)<0.6){ gl_Position=vec4(2.0,2.0,2.0,1.0); return; }
    if(m.w>0.5){                                  // or out of the picture, by more than twice its own size
      mid=mvUv(normalize(m.xyz)); vec4 c=projectionMatrix*modelViewMatrix*vec4(normalize(m.xyz),1.0); float r=2.0*3.1416*length(vec2(aRect.z*cos((aRect.y+0.5*aRect.w-0.5)*3.1416),0.5*aRect.w))+0.02;
      if(c.w>r&&(abs(c.x)>c.w+r*(1.0+projectionMatrix[0][0])||abs(c.y)>c.w+r*(1.0+projectionMatrix[1][1]))){ gl_Position=vec4(2.0,2.0,2.0,1.0); return; }
    }
  }
  vQ=uv; vRect=aRect; vK=aK*(aRect.w<uTop.x?uTop.y:1.0); vLay=aLay<0.0?-aLay-1.0:aLay; vP=uMov>0.5?fwdAt(q):mvDir(q); vec2 kp=uMov>0.5?keptAt(trc,vP):vec2(1.0); vKp=kp.x; vLo=kp.y;
  if(uLoose>1.5) vKp=uOver>0.5&&aLay<0.0?keptAt(trcO,vP).x:0.0;      // ground from below: does the older one, lying over it, still hold here?
  if(uMov>0.5){
    vec2 cell=max(vec2(textureSize(trc,0)),uWarp>0.5?vec2(textureSize(dispA,0)):vec2(1.0))*aRect.zw/16.0; vec2 un=mvUv(vP);
    if(max(cell.x,cell.y)<0.45&&max(abs(un.y-0.5),abs(q.y-0.5))<0.45){
      mvOne=1.0; un.x-=floor(un.x-mid.x+0.5); vUn=un;
      if(uWarp>0.5&&uPair>0.004){ vec4 mv=mvWay(dispA,un)*uPair; vOz=mvOrder; if(mvShare>=0.0) vGm=mix(vGm,mvShare,uPair); vOf=vec4(mvOff(un,mv.xy),mvOff(un,mv.zw)); }
      vec4 at=mvRead(trc,un+vOf.xy); vAp=normalize(at.xyz+vec3(0.0,1e-9,0.0)); vec2 ru=mvUv(vAp); float du=ru.x-aRect.x-0.5*aRect.z; du-=floor(du+0.5);
      vQb=vec2(du/aRect.z+0.5,(ru.y-aRect.y)/aRect.w); vFine=mvOne*step(0.999,at.w)*step(max(abs(vQb.x-0.5),abs(vQb.y-0.5)),4.0);
    }
  }
  vec3 p=vP;
  if(uDisp>0.0){                                  // raised as the globe itself is (index__VERT)
    vec2 un=uMov>0.5?mvUv(vP):q, ua=un, ub=un; if(uWarp>0.5){ vec4 v=mvWay(dispA,un); ua+=mvOff(un,v.xy); ub+=mvOff(un,v.zw); }
    p*=1.0+uDisp*shoreMix(vDec(texture2D(elevA,ua).r),vDec(texture2D(elevB,ub).r),mixf);
  }
  vec4 e=modelViewMatrix*vec4(p,1.0), n=projectionMatrix*vec4(e.xyz*(1.0-0.004/length(e.xyz)),1.0);
  gl_Position=projectionMatrix*e; gl_Position.z=n.z/n.w*gl_Position.w;      // a little nearer than the globe, against whose heights it is tested when the view leans
}
