varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
uniform sampler2D elevA, elevB, dispA;
uniform float mixf, uDisp, uMapProj, uWarp;
/*@motion*/
float vDec(float e){ float d=e*2.0-1.0; return sign(d)*d*d*8000.0; }
void main(){
  vUv=uv; vVN=normalize(normalMatrix*normal);
  vec3 p=position;
  if(uDisp>0.0 && uMapProj<0.5){
    vec2 ua=uv, ub=uv;
    if(uWarp>0.5){ vec4 v=mvWay(dispA,uv); ua+=mvOff(uv,v.xy); ub+=mvOff(uv,v.zw); }
    float z=shoreMix(vDec(texture2D(elevA,ua).r), vDec(texture2D(elevB,ub).r), mixf);
    p+=normal*z*uDisp;
  }
  vec4 vp=modelViewMatrix*vec4(p,1.0); vVP=vp.xyz; gl_Position=projectionMatrix*vp;
} 
