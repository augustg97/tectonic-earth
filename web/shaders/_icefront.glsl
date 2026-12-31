/* THE ICE EDGE TRAVELS (3.39). a and b are the ice maps of two ages, over 0 where
   there is ice. Where one age has ice and the other none, the place freezes at the
   moment its own cold calls for it, so the edge runs from the poles toward the
   equator and back; the maps keep how cold each place is, far past the edge
   (ice_field.py, tile()). An ice-free place counts for less, or the edge would wait
   for the last part of the interval. FRAG, LFRAG and the ambient globe share this. */
float iceMix(float a, float b, float m){
  a*=mix(1.0,0.45,smoothstep(0.0,2.0,b)*step(a,0.0)); b*=mix(1.0,0.45,smoothstep(0.0,2.0,a)*step(b,0.0));
  return mix(a,b,m);
}
