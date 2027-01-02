precision highp float; precision highp sampler2DArray;
/* A tile on the screen (3.41, index__TVERT). Out go two pictures: its colour less the broad tone the world picture had
   there at the tile's own age (0.5 is no difference), with how far the tile covers; and its land flag. The globe puts
   the broad tone of the moment back (index__LFRAG), so ground carried through time keeps every ridge and takes the
   colour of its new climate. At rest the two tones are the same and the tile is shown as it was drawn. */
layout(location=0) out vec4 oC; layout(location=1) out vec4 oL;
uniform sampler2DArray tiles;
uniform sampler2D low, lowN, trc, elevA, elevB, dispA;
uniform float mixf, uWarp, uPair, uMov, uStrict, uW, uMag, uLoose; uniform vec3 uCamP;
varying vec2 vQ; varying vec3 vP; varying vec4 vRect, vK; varying float vLay, vKp, vLo;
varying vec2 vQb, vUn; varying vec4 vOf; varying vec3 vAp; varying float vGm, vFine, vOz;      // the way back, from the mesh's corners (index__TVERT)
/*@motion*/
float decElev(float e){ float d=e*2.0-1.0; return sign(d)*d*d*8000.0; }
/* Ground that has been drawn out or sheared since its picture was taken would show it as combed streaks: how far the
   piece is from its own shape (1 = kept), from the two surfaces' own metrics, and how much of it still counts. The mesh's
   corners judge it first (keptAt() in index__TVERT); this catches what is far gone between them. */
float kept(vec3 a, vec3 p){
  vec3 ax=dFdx(a), ay=dFdy(a), px=dFdx(p), py=dFdy(p);
  float a1=dot(ax,ax), a2=dot(ax,ay), a3=dot(ay,ay), p1=dot(px,px), p2=dot(px,py), p3=dot(py,py), da=max(a1*a3-a2*a2,0.0), dp=max(p1*p3-p2*p2,1e-30);
  float dt=sqrt(da/dp), tr=(a1*p3-2.0*a2*p2+a3*p1)/dp;                  // the two stretches multiplied, and their squares added
  return (1.0-smoothstep(1.6,3.0,tr/max(2.0*dt,1e-6)))*(1.0-smoothstep(3.0,6.0,max(dt,1.0/max(dt,1e-3))));
}
float wat(vec3 c){ return smoothstep(-0.055,-0.01,c.b-max(c.r,c.g))*smoothstep(0.02,0.06,c.b-c.r)*(1.0-smoothstep(0.45,0.60,min(c.r,min(c.g,c.b)))); }      // how much a broad tone is water: blue or turquoise, not dark rock and not ice
void main(){
  if(uLoose>0.5&&vKp>0.999) discard;                // other ground lies over this place at full strength: this one, or the older
  vec2 q=vQ, ru=vRect.xy+q*vRect.zw; float w=uW, here=-1.0, ok=1.0;
  if(uMov>0.5){
    w*=uLoose>0.5?vLo:vKp; if(w<0.002) discard;
    vec3 x=normalize(vP), ap; vec2 un, ua, ub; float gm=mixf;
    if(vFine>0.9999){ mvOrder=vOz; un=vUn; ua=un+vOf.xy; ub=un+vOf.zw; gm=vGm; ap=normalize(vAp); q=vQb; ru=vRect.xy+q*vRect.zw; }
    else{
      un=mvUv(x); ua=un; ub=un;
      if(uWarp>0.5&&uPair>0.004){ vec4 mv=mvWay(dispA,un)*uPair; if(mvShare>=0.0) gm=mix(gm,mvShare,uPair); ua+=mvOff(un,mv.xy); ub+=mvOff(un,mv.zw); }
      vec4 at=mvRead(trc,ua); ap=normalize(at.xyz+vec3(0.0,1e-9,0.0)); ok=step(0.5,at.w);
      ru=mvUv(ap); float du=ru.x-vRect.x-0.5*vRect.z; du-=floor(du+0.5); q=vec2(du/vRect.z+0.5,(ru.y-vRect.y)/vRect.w);
    }
    w*=kept(ap,x); ok*=step(0.0,min(q.x,q.y))*step(max(q.x,q.y),1.0);
    if(uStrict>0.0){ float ea=decElev(texture2D(elevA,ua).r), eb=decElev(texture2D(elevB,ub).r), h=ea*eb>=0.0?mix(ea,eb,gm):shoreMix(ea,eb,gm), a=2.0+fwidth(h); here=smoothstep(-a,a,h); }
  }
  vec4 c=texture(tiles,vec3(q,floor(vLay+0.5))); vec4 lo=texture2D(low,vec2(fract(ru.x),ru.y));
  float own=0.0; vec3 was=lo.rgb;             // what is taken off the tile's colour; the globe puts the broad tone of now back
  if(here>=0.0){                              // shore that has moved since takes nothing; and beside it the broad tone held sea that is gone, or land, and would leave a rim of its colour
    vec4 ln=texture2D(lowN,mvUv(normalize(vP))); float dA=abs(ln.a-lo.a), sea=0.0;
    sea=here*smoothstep(0.03,0.10,lo.a-ln.a);
    w*=(1.0-max(uStrict,sea)*abs(smoothstep(0.55,0.95,c.a)-here))*(1.0-(1.0-sea)*smoothstep(0.05,0.16,dA));
    /* ON LAND THE PIECE KEEPS ITS OWN COLOUR THERE (3.56). It was left out beside a shore that had moved, 50 to 100 km wide, and the coasts
       of a playing globe went soft. And where snow had gone since, the valleys between white peaks, far darker than the broad tone of their
       own age, were taken off a tone without snow and came out black. So beside a moved shore the piece is shown as it was drawn; on darker
       ground its light and shade shrink with the tone; and no place gets much darker than both it and the ground now are. */
    vec3 to=ln.rgb+(c.rgb-lo.rgb)*clamp((dot(ln.rgb,vec3(0.3,0.6,0.1))+0.02)/(dot(lo.rgb,vec3(0.3,0.6,0.1))+0.02),0.35,1.0);
    to=max(to,0.80*min(c.rgb,ln.rgb)); own=here*smoothstep(0.03,0.20,lo.a-ln.a); was=mix(lo.rgb,c.rgb-to+ln.rgb,here);
    /* A rim of shallows that lies over deep water now was a second coast, drawn in turquoise 100 km out at sea, and a lake
       that has come or gone since left its shape on the land (3.53): the broad tones of then and now tell. The change itself
       is the measure, so it sets in as the shore moves and not at a given age. */
    w*=(1.0-(1.0-here)*smoothstep(0.03,0.10,length(ln.rgb-lo.rgb)))*(1.0-here*(1.0-sea)*abs(wat(ln.rgb)-wat(lo.rgb)));
  }
  vec2 e=min(q,1.0-q)*320.0, h2=smoothstep(0.0,1.0,(q*320.0-32.0)/256.0);
  float k=mix(mix(vK.x,vK.y,h2.x),mix(vK.z,vK.w,h2.x),h2.y)*smoothstep(3.0,31.0,min(e.x,e.y))*w*ok;
  /* A coarse tile seen from close by, there until the fine ones come: its ridges are lit for a cell of 5 km, and drawn
     ten pixels wide they were a field of soft lumps. The more it is magnified the less it says over the broad tone. */
  float mag=1.0/max(320.0*max(length(dFdx(vQ)),length(dFdy(vQ))),1e-4);
  k*=1.0-0.72*smoothstep(2.6*uMag,8.0*uMag,mag);
  if(k<0.002||dot(vP,uCamP)<1.0) discard;
  oC=vec4(mix(0.5+c.rgb-was,c.rgb,own),k); oL=vec4(c.a,own,0.0,k);      // own: shown as it was drawn, the globe adds no tone
}
