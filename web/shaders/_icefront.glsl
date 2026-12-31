/* THE ICE EDGE TRAVELS (3.39). a and b are the ice maps of two ages, over 0 where
   there is ice. Where one age has ice and the other none, the place freezes at the
   moment its own cold calls for it, so the edge runs from the poles toward the
   equator and back; the maps keep how cold each place is, far past the edge
   (ice_field.py, tile()). An ice-free place counts for less than an icy one, and
   mi is the share m of the interval bent so that the edge covers ground evenly
   (icefront.json, build_icefront.py). FRAG, LFRAG and the ambient globe share this. */
float iceMix(float a, float b, float m, float mi){
  float lo=min(a,b), hi=max(a,b), e=smoothstep(0.1,0.8,hi)*(1.0-smoothstep(0.0,1.5,lo));
  float k=mix(1.0,0.45,smoothstep(0.0,2.0,hi)); a*=a<0.0?k:1.0; b*=b<0.0?k:1.0;
  return mix(a,b,mix(m,mi,e));
}
