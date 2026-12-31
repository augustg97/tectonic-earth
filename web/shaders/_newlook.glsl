/* THE NEW COLOURS ON THE OLD PICTURES (3.42). The world sheets were baked before the ground and the sea took the satellite's
   colours, and a bake of all 251 is worth 260 MB, so it waits for the last of this series (3.45). Until then every sheet read is
   turned to what the terrain shader gives the same place now: a fit over 768,000 points of ten ages from 0 to 950 Ma, one for
   water and one for land (rms 11 and 17 of 255, most of it the light on slopes). Ice and snow stay as they are.
   After the next bake this file and uOld go. */
vec3 newLook(vec4 s){
  vec3 c=s.rgb, q=c*c, p=vec3(c.r*c.g,c.r*c.b,c.g*c.b);
  vec3 w=vec3(0.054,0.067,0.253)+c.r*vec3(0.198,0.224,1.066)+c.g*vec3(0.032,0.447,-1.886)+c.b*vec3(-0.015,-0.133,1.054)+q.r*vec3(1.729,1.135,1.315)+q.g*vec3(-1.208,-0.899,-0.719)+q.b*vec3(-0.232,-0.226,-1.072)+p.r*vec3(-0.491,-0.350,-0.163)+p.g*vec3(-0.596,-0.531,-1.778)+p.b*vec3(1.891,1.533,3.479);
  vec3 l=vec3(-0.038,0.002,0.008)+c.r*vec3(0.789,0.097,0.438)+c.g*vec3(1.455,2.043,1.108)+c.b*vec3(-1.149,-1.331,-1.000)+q.r*vec3(2.131,1.663,1.132)+q.g*vec3(-0.543,-0.891,-0.565)+q.b*vec3(-0.177,0.167,0.626)+p.r*vec3(-5.540,-4.587,-3.748)+p.g*vec3(2.796,3.405,2.907)+p.b*vec3(1.768,0.945,0.645);
  return mix(clamp(mix(w,l,smoothstep(0.62,0.88,s.a)),0.0,1.0),c,smoothstep(0.52,0.68,min(c.r,min(c.g,c.b))));
}
