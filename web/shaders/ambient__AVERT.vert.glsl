/* THE AMBIENT GLOBE (ambient.html): a sphere carrying the world sheets. */
varying vec2 vUv; varying vec3 vVN; varying vec3 vVP;
void main(){ vUv=uv; vVN=normalize(normalMatrix*normal); vec4 vp=modelViewMatrix*vec4(position,1.0); vVP=vp.xyz; gl_Position=projectionMatrix*vp; }
