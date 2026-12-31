/* THE GROUND, PIECE BY PIECE (3.41). Every finished tile is laid straight into a picture the size of the screen, at the
   place its crust has now: one instance a tile, on a grid of 16 x 16. aRect is its window on the map, aK the share of
   its four corners, aLay its page in the stack. Ground of another age goes where uMov and fwd (index__MVFRAG, pass 7) say. */
attribute vec4 aRect, aK; attribute float aLay;
uniform sampler2D fwd, elevA, elevB, dispA; uniform float uMov, mixf, uDisp, uWarp; uniform vec3 uCamP;
varying vec2 vQ; varying vec3 vP; varying vec4 vRect, vK; varying float vLay;
/*@motion*/
vec3 fwdAt(vec2 q){
  vec2 n=vec2(textureSize(fwd,0)), s=vec2(fract(q.x),clamp(q.y,0.0,1.0))*n-0.5, i=floor(s), f=s-i; i+=0.5;
  vec4 a=texture2D(fwd,i/n), b=texture2D(fwd,(i+vec2(1.0,0.0))/n), c=texture2D(fwd,(i+vec2(0.0,1.0))/n), d=texture2D(fwd,(i+vec2(1.0,1.0))/n);
  vec4 w=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y)*(vec4(a.w,b.w,c.w,d.w)+0.001);
  return normalize(a.xyz*w.x+b.xyz*w.y+c.xyz*w.z+d.xyz*w.w);
}
float vDec(float e){ float d=e*2.0-1.0; return sign(d)*d*d*8000.0; }
void main(){
  vec2 q=vec2(aRect.x+uv.x*aRect.z,clamp(aRect.y+uv.y*aRect.w,0.0,1.0));
  if(uMov>0.5){                                   // the whole tile is round the back
    vec4 m=texture2D(fwd,vec2(fract(aRect.x+0.5*aRect.z),clamp(aRect.y+0.5*aRect.w,0.0,1.0))); if(m.w>0.5&&dot(m.xyz,uCamP)<0.6){ gl_Position=vec4(2.0,2.0,2.0,1.0); return; }
  }
  vQ=uv; vRect=aRect; vK=aK; vLay=aLay; vP=uMov>0.5?fwdAt(q):mvDir(q);
  vec3 p=vP;
  if(uDisp>0.0){                                  // raised as the globe itself is (index__VERT)
    vec2 un=uMov>0.5?mvUv(vP):q, ua=un, ub=un; if(uWarp>0.5){ vec4 v=mvWay(dispA,un); ua+=mvOff(un,v.xy); ub+=mvOff(un,v.zw); }
    p*=1.0+uDisp*shoreMix(vDec(texture2D(elevA,ua).r),vDec(texture2D(elevB,ub).r),mixf);
  }
  vec4 e=modelViewMatrix*vec4(p,1.0), n=projectionMatrix*vec4(e.xyz*(1.0-0.004/length(e.xyz)),1.0);
  gl_Position=projectionMatrix*e; gl_Position.z=n.z/n.w*gl_Position.w;      // a little nearer than the globe, against whose heights it is tested when the view leans
}
