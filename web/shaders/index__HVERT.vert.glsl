/* THE HALO: the air seen beyond the planet's edge. */
varying vec3 vVP; varying vec3 vVC;
void main(){
  vec4 p=modelViewMatrix*vec4(position,1.0);
  vVP=p.xyz;
  vVC=(modelViewMatrix*vec4(0.0,0.0,0.0,1.0)).xyz;
  gl_Position=projectionMatrix*p;
}
