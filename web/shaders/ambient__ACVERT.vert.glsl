/* THE AMBIENT CLOUD SHELL (ambient.html): the app's cloud vertex contract. */
varying vec2 vUv; varying vec3 vN; varying vec3 vVP;
void main(){ vUv=uv; vN=normalize(normalMatrix*normal); vec4 vp=modelViewMatrix*vec4(position,1.0); vVP=vp.xyz; gl_Position=projectionMatrix*vp; }
