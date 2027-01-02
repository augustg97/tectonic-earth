/* THE BLUE OF THE SEA (3.54). The world pictures shipped up to 3.53 hold a sea with a violet tint. What is drawn close in has the
   cleaner blue already, so those pictures are turned to it as they are read: less red wherever the red stands high beside the
   green, which is the tint and never the turquoise, a bay's green or a river's mud. To go when the pictures are baked again. */
vec4 seaBlue(vec4 c){
  float b=c.b, w=clamp(2.0-2.0*c.a,0.0,1.0)*smoothstep(0.52,0.68,c.r/max(c.g,0.004))*smoothstep(1.10,1.32,b/max(c.g,0.004));
  return vec4(c.rgb*mix(vec3(1.0),vec3(mix(0.49,0.68,smoothstep(0.30,0.55,b)),mix(1.045,1.07,smoothstep(0.42,0.55,b)),0.99),w),c.a);
}
