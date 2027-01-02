precision highp float;
uniform sampler2D elevA, elevB, rainA, rainB;
uniform sampler2D waterA, waterB;   // baked lake-depth field (sqrt-encoded metres), per keyframe
uniform float uDry;                 // 1 in the frames a sea is desiccated; 2 or 3: keyframe A or B is today, whose dry depressions stay dry (build/dry_basins.py)
/* Surface-process field, derived per keyframe by build_surface.py.
   R drainage  log flow accumulation -- where the water of this age goes
   G substrate 0 soft sediment basin .. 1 hard shield or resistant orogen
   B fetch     how far the prevailing wind has run over land to get here */
uniform sampler2D surfA, surfB;
/* Ocean-structure field, baked per keyframe by seafloor.py.
   R crustal age  0 young at the ridge .. 1 old (>180 Myr)
   G,B spreading  the frozen-in spreading direction as a unit vector (east,
                  north), 0.5-centred. The abyssal-hill fabric is grown from
                  this in the shader -- it runs PERPENDICULAR to this direction
                  (parallel to the ridge) -- rather than baked as fixed lines. */
uniform sampler2D oceanA, oceanB;
/* Displacement field, baked per keyframe by build_displacement.py. How far the
   crust under this pixel moves between THIS keyframe and the next older one.
   R east, G north, degrees of great circle over +/-V_DEG. B is the divergence
   of that field -- above 0.5 the crust is separating, below it is converging --
   which nothing reads yet; it is the shortening signal H4 will draw a fold
   fabric from. Absent on the future keyframes and on the oldest one, hence
   uWarp, which falls back to the old cross-fade rather than to garbage. */
uniform sampler2D dispA;
uniform float uWarp;
/* Plate-slot raster + the rotation each slot carries, baked by
   build_platefield.py. R is a slot index 0..47; uPlateQ[slot] is the axis and
   angle that take this crust back to where it sat at 0 Ma. Together they give
   a MATERIAL COORDINATE, so the procedural texture is welded to the rock
   instead of to the globe. NEAREST filtering -- a slot index is a label, and
   interpolating between slot 3 and slot 17 would give slot 10. */
uniform sampler2D plateA;
uniform vec4 uPlateQ[48];
uniform float uMat;
/* Tectonic state, baked per keyframe by build_tectonic.py from the strain of
   the displacement field. R shortening (companded by SHORT_REF 0.5), G,B the
   fold axis as cos(2t), sin(2t). A fold axis is a LINE, so the double angle is
   what makes it interpolate: 179 and 1 degree are the same fabric, and a raw
   angle would average them to 90 -- exactly perpendicular to the truth. */
uniform float uTect;
/* Foreland flexure, baked per keyframe by build_foreland.py. R is the moat's
   depth (0..620 m), G the forebulge beyond it (0..90 m). An orogen loads the
   lithosphere and the plate bends: the range plus its parallel trough is the
   diagnostic signature of a collision, and a 20 km grid authored at 1 degree
   cannot carry a trough 100-300 km wide and a few hundred metres deep. */
uniform float uFore;
/* Fold coordinates, baked per keyframe by build_foldphase.py from the strike
   field: R,G = phi (across strike), B,A = psi (along strike), 16-bit each over
   +-64 units of one atlas patch (256 km). The belt patches are sampled at
   (phi, psi), which is what makes their ridges follow a bending belt with no
   rotation, no cells and no seams -- the land equivalent of keying the abyssal
   fabric to the companded crustal age. Byte pairs read at texel centres;
   decoded then interpolated by hand in foldAt(). */
uniform float uFoldOn;
uniform float uDrainOn;   // drainage coordinates (chi across, omega along; B5 second form)
/* THE SMALL-FIELD STACK. A fragment shader has 16 texture units on real GPUs
   (MAX_TEXTURE_IMAGE_UNITS on Apple/ANGLE Metal and most desktop GL) and 32
   on the software GL rounds 2-3 were reviewed on, so the five samplers those
   rounds added linked there and failed on the M1: "texture image units count
   exceeds MAX_TEXTURE_IMAGE_UNITS(16)", a black globe (README 7.17). The four
   small per-keyframe fields now share ONE 1024x2048 RGBA texture per keyframe,
   packed on the GPU by app.js (stackFill) as the bitmaps land:
       rows   0..511   _f  1024x512, full width                 v in [0, 1/4)
       rows 512..767   _b at columns 0..511, _t at 512..1023    v in [1/4, 3/8)
       rows 768..1023  _q  at columns 0..511, _x at 512..1023   v in [3/8, 1/2)
       rows 1024..2047 _i  1024x1024, full width: the sea's ice map
                       below, the land's above (3.28, 3.38)     v in [1/2, 1)
   _f keeps the texture's own REPEAT wrap; _t is read in its right-hand copy,
   whose dateline neighbours are the left copy and the wrap; _q and _x are
   16-bit byte pairs read at exact texel centres (foldTaps), which the linear
   filter returns unblended. Every read clamps v inside its own band, as
   CLAMP_TO_EDGE did for the separate textures. stkA is keyframe i of the
   pair, stkB is j; the selectors send a band to the other keyframe when one
   file is missing, which is the per-field fallback the samplers had. */
uniform sampler2D stkA, stkB;
uniform vec4 uStkSel;    // source of the _t, _f, _q A-taps, _x A-taps: 0 stkA, 1 stkB
uniform vec2 uStkSelB;   // source of the _q B-taps, _x B-taps
/* Since 3.44 the texture is 2816 rows: rows 2048..2815 hold _g, what the ground is made of (rock_map.py). The bands above keep
   their old addresses, in parts of 2048; stkV turns one into the texture's own. */
vec2 stkV(vec2 st){ return vec2(st.x, st.y*(2048.0/2816.0)); }
vec4 stkTap(float sel, vec2 st){ st=stkV(st); return sel>0.5 ? texture2D(stkB,st) : texture2D(stkA,st); }
vec4 stkFore(vec2 uv){ return stkTap(uStkSel.y, vec2(uv.x, clamp(uv.y, 0.5/512.0, 1.0-0.5/512.0)*0.25)); }
/* _t at columns 512..1023, and since 3.43 _b (belt_memory.py) at 0..511 where _t's second copy was: each mixes its own two ends at the date line. */
uniform float uStkMem;   // source of the _b taps: 0 stkA, 1 stkB, under 0 none
vec4 stkHalf(float sel, vec2 uv, float x0){
  float x=fract(uv.x)*512.0, y=0.25+clamp(uv.y, 0.5/256.0, 1.0-0.5/256.0)*0.125;
  if(x>0.5&&x<511.5) return stkTap(sel, vec2((x0+x)/1024.0,y));
  float k=x<1.0 ? x+0.5 : x-511.5;
  return mix(stkTap(sel, vec2((x0+511.5)/1024.0,y)), stkTap(sel, vec2((x0+0.5)/1024.0,y)), k);
}
vec4 stkTect(vec2 uv){ return stkHalf(uStkSel.x,uv,512.0); }
vec4 stkMem(vec2 uv){ return stkHalf(uStkMem,uv,0.0); }
uniform vec2 uStkRock;  // which keyframes have _g
vec4 rockTap(sampler2D t, vec2 uv){ vec4 c=texture2D(t, vec2(uv.x, (2304.0+clamp(uv.y,0.5/512.0,1.0-0.5/512.0)*512.0)/2816.0)); c.a=(c.a*255.0-24.0)/231.0; return c; }      // lava, limestone, red beds, sand
vec4 landTap(sampler2D t, vec2 uv){                                                                       // salt, live volcanoes, the wind's turn, how near a rift is
  float x=fract(uv.x)*512.0, y=(2048.0+clamp(uv.y,0.5/256.0,1.0-0.5/256.0)*256.0)/2816.0; vec4 c;
  if(x>0.5&&x<511.5) c=texture2D(t,vec2(x/1024.0,y)); else{ float k=x<1.0 ? x+0.5 : x-511.5; c=mix(texture2D(t,vec2(511.5/1024.0,y)),texture2D(t,vec2(0.5/1024.0,y)),k); }
  c.a=(c.a*255.0-24.0)/231.0; c.b=(c.b*255.0-128.0)/120.0; return c;
}
/* THE ICE MAP (3.28, build/ice_field.py). Two signed fields that read like
   degrees past the freezing line -- ice where positive, the margin at zero --
   one for the land (k 1) and one for the sea (k 0). Lossy grey WebP, so the
   lowest code is about 0.1 degree of noise, well under the edge octaves. */
uniform vec2 uIceMap;    // 1 where keyframe i / j has its ice band; with neither, the latitude rule stands in
float iceTap(sampler2D t, vec2 uv, float k){
  return (texture2D(t, stkV(vec2(uv.x, 0.5+0.25*(k+clamp(uv.y,0.5/512.0,1.0-0.5/512.0))))).r*255.0-128.0)*0.1;
}
uniform float uIceM;
/*@icefront*/
float iceAt(vec2 ua, vec2 ub, float k, float m){
  float a=uIceMap.x>0.5 ? iceTap(stkA,ua,k) : iceTap(stkB,ub,k);
  return (uIceMap.x>0.5 && uIceMap.y>0.5 && m>0.0) ? iceMix(a, iceTap(stkB,ub,k), m, uIceM) : a;
}
uniform float mixf; float gMx=0.0; float mixU(){ return mixf; }
#define mixf gMx      // the moment between the keyframes, but where crust is born or lost the share of the picture that knows it (3.40, _motion.glsl)
uniform float uTemp, uVeg, uIceT, uSeaT, uSchem, uDetail;
/* TODAY'S MOUNTAIN GLACIERS ARE SURVEYED (3.38). In today's ice map blue less red
   says how far to move the glacier line, 20 m a step, so that the model has its
   glaciers where Natural Earth has them. Every other map is grey: no move. */
uniform float uIceNow;     // how much of the picture is today's keyframe
float iceShift(vec2 uv){
  vec2 st=vec2(uv.x, 0.75+0.25*clamp(uv.y,0.5/512.0,1.0-0.5/512.0));
  st=stkV(st); vec2 a=texture2D(stkA,st).rb, b=texture2D(stkB,st).rb;
  return mix((a.y-a.x)*uIceMap.x, (b.y-b.x)*uIceMap.y, mixf)*5100.0;
}
/* 0..1: do GRASSES exist and form a sward here yet. Vegetation as a whole is
   already gated by uVeg, which the climate table drives correctly -- 0.00 before
   500 Ma, 0.05 in the Silurian, so a Silurian continent is already rock and thin
   crust rather than green. Grass is a separate and much later thing: present
   from the Late Cretaceous but ecologically trivial, open grassland only from
   about 40 Ma, and C4 savanna expanding from 8. Without this the Cretaceous
   drew the same gold grass steppe and stippled savanna the Serengeti gets, tens
   of millions of years before either existed. */
uniform float uGrass;
uniform float uMapProj, uBounds, uMapLon;
uniform float uSeaTint;   // 0 ancient green sea .. 1 modern blue (a scalar, not a Color)
/* Term-isolation switches for the sea floor: x the noise fabric, y the
   near-axis fault sets, z the fracture-zone corrugation, w the dequantisation
   shrinkage. Set them from the console (APP.gl.mat.uniforms.uDbg.value.set)
   and re-render to attribute a defect to one term.

   Kept, not scaffolding. Every real cause found in this work -- the terrace
   maze, the sun glint keyed to the sea-floor normal, the canyon system ringing
   the seamounts -- was identified by switching one of these off and looking,
   and none of them was where inspection said it would be. Four multiplies by
   1.0 is a fair price for the next one. */
uniform vec4 uDbg;
/* OROGEN ATLAS (WP-10, plan B3): a 4x4 sheet of eroded relief patches from
   build_orogen_atlas.py -- R height over the patch's relief, G,B the patch's
   own slope across and along strike, 1 km per texel, lossless WebP. uAtlasOn is 0 until atlas.png has loaded, and the
   picture is then exactly what it was before this existed. */
uniform sampler2D uAtlas;
/* LIVE KNOBS FOR THE ATLAS TERMS (WP-10 item 2). x = normal, y = tone,
   z = height, w = plains; all 1.0 by default, set from the address bar as
   ?atlasN= ?atlasT= ?atlasH= ?plainsK= so the amplitudes can be judged on a
   real display without a shader edit and a sheet re-bake between each try.
   uBasin switches the plateau-interior envelope (basinEnv) off with ?basin=0. */
uniform vec4 uAtlasK;
/* uPlatK the
   DEM-driven plateau envelope on the atlas terms (?plat=, 0 off). */
uniform float uPlatK;
uniform float uArcK;   // scales the belt-type suppression of the fold relief (?arc=, 0 off)
/* uFoldK scales the WHOLE fold-belt relief -- the ridges in the normal, the
   tone and the height, and the fades of the noise under them -- through
   atlasGate(). It ships at 0 (?fold=1 to see it, ?fold=0.5 for half): on the
   M1 display (review of 2026-09-03) the belt patches read as symmetrical
   ribs laid over the ranges, in the Zagros, the Himalaya, Tibet's basins and
   faintly on the Andes' Pacific side even with the arc suppression, so they
   wait for an atlas with varied, asymmetric ridges. The plains dissection,
   the drainage steering and the erg are separate gates and stay on. */
uniform float uFoldK;
/* MASK VIEW (?show=N): draw one gate as grey over land, so a gate can be
   looked at instead of inferred from a render pair. 1 the erg mask, 2 the
   atlas belt gate, 3 the belt type (arc), 4 the DEM plateau envelope, 5 the
   dissection gate, 6 rug, 7 shortening, 10 the relief deficit, 11 the erosion
   relief's gate. Sea keeps its colour for the coast. */
uniform float uShow;
/* CARVED GROUND (3.31). uCarveIn 1 or 2: this pass writes the INPUTS of the
   carving (carve.js) instead of a picture, read from the very functions that
   draw the ground, so the valleys are cut into the surface that is on screen.
   uCarveKm is the cell size, which sets the finest noise the cells can hold. */
uniform float uCarveIn, uCarveKm;
/* The carved ground over the view, in place of the orogen atlas on the same
   texture unit (there are sixteen): four planes stacked, plane 0 lowest; the fourth is the real ground (3.32).
   uCarveWin is its window in sheet coordinates. gCv is how far it covers this pixel. */
uniform float uCarveOn;
uniform vec4 uCarveWin;
uniform vec4 uCarveK;     // light, height, floodplain, side valleys (?cvN= ?cvH= ?cvF= ?cvS=)
float gPl=0.0;        // the fourth plane is here, on land and at sea
float gIceK=0.0;      // what ice lies here, for GRFRAG's iceTiles (3.39)
float gCvS=1.0;      // arms of the sea (3.54): web/carve.js, arms()
float gCv=0.0; vec3 gCv0=vec3(0.5), gCv1=vec3(1.0,0.0,1.0), gCv2=vec3(0.0,0.5,0.0), gCvG=vec3(0.5); float gCvA=1.0;
/* THE EROSION RELIEF (the mountain round, 2026-09; see eroRelief): x the
   amplitude (?ero=, 0 switches the whole term off), y the gain its slope
   enters the shading normal at (?eroN=), z the share of the sub-grid octaves
   (?eroF=), w how far the gullies are steered by the field's own +-10 km
   gradient rather than its +-31 km one (?eroS=). */
uniform vec4 uEroK;
uniform float uMatOffK;   // 1: crust-bound texture at the warped position (?matoff=0 for the old grid-keyed A/B)
uniform vec4 uHsK;        // the land hillshade by scale: x regional compression constant, y fine-band gain
uniform vec4 uNearK2;     // close-zoom land grain: x fade of its 44 and 16 km normal-noise octaves, y of the 6 km one
uniform vec4 uShadeK;     // x: the sky's share of the sun's cosine on land faces turned away (0 = the old flat floor)
uniform vec4 uEroK2;     // the erosion relief's sub-grid octaves: x amplitude of the 12 km octave (x the old), y amplitude ratio per finer octave
uniform vec4 uEroK3;     // ...and their LIGHT: x shading ratio per sub-grid octave below 12 km (?eroG=), y how hard their walls steer the next (?eroW=), z their pivots' spacing and heading jitter (?eroJ=), w wavelengths per pivot cell (?eroC=)
uniform float uFloorK;    // pale arid basin floors (?floor=0 off)
uniform float uPeakK;     // sub-grid peaks in the snow and glacier ramps (?peak=0 off)
uniform float uMeeK;      // the mass-elevation effect (?mee=0 off)
uniform vec4 uNearK;      // close-zoom detail slope: x on, y share of the base exaggeration, z/w footprint ramp (km)
uniform float uBasin;
uniform float uAtlasOn;
float gFineFade;   // per-fragment footprint fade, set in main before elevDetail runs
vec4 gDbgV=vec4(0.0); // ?show=17..20: snow, sub-grid peak spread/1 km, mass-elevation warming/6 C, aridity; 21: the vegetation axes, red moisture index, green warmth, blue cover
vec3 gDbgE=vec3(0.0);
vec3 gBareC=vec3(0.0);
float gNearW=0.0;  // close-zoom weight (1 where a pixel is ~1 km), set in main with the land gradient
float gZSm=-9999.0;
/* THE SHELF BREAK, CRISP (3.17): 0..1 across the -180 m isobath of a denoised
   bathymetry, antialiased to about a pixel at any zoom, from the signed
   distance baked into _w.b (build/shelf_edge.py); -1 where a keyframe's file
   carries no such field. Set in main, read by oceanColour. */
float gShelfE=-1.0;
float gShelfS=0.0;   // 1 where the shelf ends in a real slope, 0 where the floor only sinks
float gShelfK=99.0;   // the same distance in km, + on the shelf side
/* THE TRENCH (3.17). Signed distance to a subduction trench's axis, km,
   positive seaward, from the alpha of each keyframe's _f (build/trench_field.py),
   and its gradient per uv -- read once per pixel in main, UNWARPED, because a
   trench belongs to the plate boundary and not to the crust either side of it
   (the ocean side is the subducting plate, travelling 250-500 km a keyframe).
   The two keyframes' DISTANCES are blended, so one trench slides between its
   keyframe positions instead of two fading into each other. baseElev draws
   the trough, outer rise and (where the overriding side is ocean) the arc
   from it at every tap, so the colour and the hillshade both see them. */
float gTrS=0.0, gTrW=0.0, gTrAK=1.0, gTrArcK=1.0;
float gTrMe=0.0, gTrFW=6.0, gTrBen=22.0;   // along-strike: axis meander, floor half-width, terrace (km)
vec3 gTrKS=vec3(0.0);                      // the along-strike key (main)
float gTrRel=0.0;                          // how far the shipped distance can be trusted here (main)
/* The bow moves the axis, and it must fade out landward: the band of distance
   the field ships ends 70 km behind a margin trench (240 behind an arc), and a
   wall pushed past it is cut off there in a straight seam. Wide enough that
   the distance stays monotonic. */
float trBow(float sr){ return gTrMe*smoothstep(-110.0,-20.0,sr); }
vec2 gTrG=vec2(0.0), gTrUv=vec2(0.0);
uniform vec2 uCoast;    // natural waterline: x strength (?coast=, 0 off), y lateral scale in km (?coastkm=)
uniform vec4 uShore;    // the shore (3.20): x nearshore water (?shore=), y beach and coastal fringe (?beach=), z lakes (?lake=), w the waterline's antialiasing (?shaa=); 0 = the 3.19 drawing
uniform vec4 uDrown;    // drowned valleys (3.22): x fjords (?fjord=), y rias (?ria=), z how glacial the age is (app.js, from the ice line); w draws the working as colour (?drdbg=1 distance/reach/axis, 2 the gates, 3 the water); 0 = the 3.21 drawing
uniform vec4 uShoreB;   // x the waterline from the baked coast distance (?wline=, 0 = 3.17's first-order warp); z draws the decision as colour (?shdbg=1: R the distance, G the trust, B land)
/* What the nearshore water and the strand need to know about where they are,
   set once in main() before either is drawn: the sea-level temperature, how
   much river mud the coast supplies, the pixel's footprint in km, and the
   distance to the waterline in km (from the final height and its own
   screen-space gradient, so it is the drawn waterline's distance at any zoom). */
float gSeaT=15.0, gSeaRiv=0.0, gSeaWet=0.0, gSeaRing=0.0, gPxKm=10.0, gShoreKm=1000.0, gShoreG=0.0;
/* The share of the ~31 km ring of taps that is truly sea (below the water
   surface, not merely low): whether there is a shore within reach at all. */
float gSeaTaps=0.0;
uniform vec3 uTrench;   // x: keyframe A has the field, y: B has it, z: strength (?trench=, 0 off)
/* How much of the wide submarine stencil is actually sea (iteration 30).
   Set where that stencil is taken; 1.0 means open ocean. Consumers that
   describe CONTINENTAL-MARGIN processes must fade with it, because in an
   enclosed sea the stencil measures the coastline instead of the floor. */
float gScov=1.0;
/* Magnitude of the REGIONAL (160 km) submarine gradient, set with it.
   A continental slope sustains one downslope direction across that whole
   window; a basin floor does not, whatever its local relief. */
vec2 gOff=vec2(0.0);   // which way the floor falls over 31 km, west and south
float gWide=0.0;   // 5-tap smoothed depth, set in main; -9999 = not computed
uniform vec4 uEpoch;      // x age (Myr), y carbonate banks, z reefs (0..1 by age), w how far the surface is reconstruction (0 surveyed present)
uniform float uSnowball;  // 0 ordinary world .. 1 ice line at the equator (Cryogenian)
uniform float uTime;      // seconds, drives the sea-surface sheen only
uniform vec2 uTexel;
varying vec2 vUv;
varying vec3 vVN;         // view-space surface normal
varying vec3 vVP;         // view-space position: the light needs the direction to the eye
/*@air*/

const float Z_RANGE=8000.0, RF_MAX=1.3, TEMP_REF=-0.55;
const float LAKE_DMAX=2600.0;   // must match bake_lakes.DMAX
/* THE LOCAL WATER SURFACE, and the reason it is not just the number zero.
   Every land/sea test in this shader used to read z-less-than-zero: sea level as a
   global constant -- which quietly asserts that anywhere below sea level is
   underwater. That is false on the real Earth (Death Valley at -86 m, the Dead
   Sea shore at -430, the Danakil at -125, the Qattara at -133) and it was
   spectacularly false for the Messinian Mediterranean, a desert two kilometres
   down. It is also the wrong PHYSICS: submerged does not mean "below sea
   level, it means below the water surface HERE, and an endorheic basin cut
   off from the ocean has its own surface, far lower, or none at all.
   So wl is that surface. It is 0 nearly everywhere -- the ocean is connected
   and level -- and deeply negative inside a basin the model marks as dry, which
   makes every existing test come out as land without any of them having to know
   why. Baked into the G channel of the lake field, which was a grayscale image
   carrying only depth in R. */
float wl=0.0;
const float PI=3.14159265359;

/* ADVECTED KEYFRAME INTERPOLATION.

   Every field below used to be read as mix(A at uv, B at uv, mixf) -- a
   cross-fade between two stationary images. That is a motion only if the crust
   barely moves between the two frames, and it does not: measured on the app's
   own rotations, crust travels a median of 14-42 texels of the 4096 grid per
   5 Myr step and up to 65. So a mountain front, a coastline or a trench split
   into two half-amplitude copies at mid-interval and snapped back at the
   keyframe. Continents dissolved from one place to the next instead of sliding.

   gWarpA and gWarpB are the uv offsets to this crust's place at keyframes A and B, set once
   per pixel in main() and read by every keyframe sample. Each frame is then
   carried toward the other so the SAME PIECE OF CRUST lines up in both taps
   before they are blended. At mixf 0 and 1 the offsets vanish, so the keyframes
   themselves are untouched -- which is the gate on this whole change.

   ONE GLOBAL, NOT A PARAMETER, for two reasons. baseElev has twenty-odd call
   sites and threading an argument through all of them is a lot of surface for a
   sign error to hide in. More importantly the hillshade differentiates elevAt
   over a small stencil, and if each tap computed its OWN warp the gradient
   would pick up d(gWarp)/dx and report the warp's variation as terrain slope.
   One value across the stencil differentiates the terrain, which is what the
   shading wants. */
vec2 gWarpA=vec2(0.0), gWarpB=vec2(0.0);
/*@motion*/
/* Since 3.40 the offsets are found, not assumed: dispA holds, for the moment
   shown, the way back to this crust's place at the younger keyframe and on to
   its place at the older one (index__MVFRAG, motionStep in app.js). */
void warpAt(vec2 uv){
  if(uWarp<0.5) return;
  vec4 v=mvWay(dispA,uv); if(mvShare>=0.0) gMx=mvShare; gWarpA=mvOff(uv,v.xy); gWarpB=mvOff(uv,v.zw);
}
/* Where to sample each keyframe so the same crust lines up in both. Every
   crust-bound field goes through these two; RAINFALL DOES NOT, because rain
   belongs to a position under the sky rather than to the rock, and warping it
   would drag the ITCZ across the globe with the continents. */
vec2 wA(vec2 uv){ return uv+gWarpA; }
/* RIVERS AS LINES (3.29). The alpha of _d is 63*size + distance to the nearest
   river's centreline (build/river_field.py), 0.45 km a step, on the ~20 km
   lattice. An unsigned distance cannot be interpolated across the line itself:
   its minimum falls between texel centres and the river would come out as beads.
   So the cell is solved. Each corner lies on one side of the line or the other;
   of the eight ways to choose, the right one makes the four signed distances a
   plane of unit slope. That plane is interpolated, and the river is where it
   crosses zero: a smooth line at any zoom from one byte per 20 km.
   Returns the distance in km (99: none near) and the size, 0..3. */
float rivC(float v, out float sz){ v=floor(v*255.0+0.5); sz=floor(min(v,251.0)/63.0); float d=(v-63.0*sz)*0.45; if(v>251.5){ sz=0.0; d=28.5; } return d; }
vec2 gRivG=vec2(0.0);   // which way the distance grows, east and north
vec2 rivAt(sampler2D S, vec2 u){
  vec2 P=vec2(fract(u.x)*2048.0,u.y*1024.0)-0.5, k=floor(P)+0.5, f=P-floor(P);
  vec4 sz;
  float a=rivC(texture2D(S,(k)/vec2(2048.0,1024.0)).a,sz.x), b=rivC(texture2D(S,(k+vec2(1.0,0.0))/vec2(2048.0,1024.0)).a,sz.y),
        c=rivC(texture2D(S,(k+vec2(0.0,1.0))/vec2(2048.0,1024.0)).a,sz.z), d=rivC(texture2D(S,(k+1.0)/vec2(2048.0,1024.0)).a,sz.w);
  if(min(min(a,b),min(c,d))>27.9) return vec2(99.0,0.0);
  vec2 L=19.55*vec2(max(cos((u.y-0.5)*PI),0.03),1.0);
  float best=1e9, o=99.0;
  for(int i=0;i<8;i++){
    float q=float(i), B=mod(q,2.0)<0.5?b:-b, C=mod(floor(q*0.5),2.0)<0.5?c:-c, D=q<3.5?d:-d;
    vec2 g=vec2(B-a+D-C, C-a+D-B)/(2.0*L);
    float t=(a+D-B-C)/20.0, h=dot(g,g)-1.0, e=t*t+h*h;
    if(e<best){ best=e; o=mix(mix(a,B,f.x),mix(C,D,f.x),f.y); gRivG=g*(o<0.0?-1.0:1.0); }
  }
  vec4 w=vec4((1.0-f.x)*(1.0-f.y)/(a+2.0), f.x*(1.0-f.y)/(b+2.0), (1.0-f.x)*f.y/(c+2.0), f.x*f.y/(d+2.0))+1e-6;
  return vec2(abs(o), dot(w,sz)/dot(w,vec4(1.0)));
}
vec2 wB(vec2 uv){ return uv+gWarpB; }

/* MATERIAL COORDINATES. detail3 and the finer mottles used to be evaluated at
   dirFromUv(uv), a pure function of position with no age term in it, so a
   continent drifted out from under its own ridges and valleys and only the
   AMPLITUDE travelled with the plate. These carry the crust's own frame: the
   rotation is read once per pixel and then applied to whatever direction a
   caller hands over.

   ONE FETCH, APPLIED MANY TIMES, and it has to be that way round. The hillshade
   differentiates elevAt over a small stencil, so the noise MUST vary across
   that stencil -- caching a single material direction would flatten the
   detail's contribution to the gradient to zero. But the rotation is rigid and
   constant inside a plate, so rotating each tap's own direction by one shared
   rotation preserves the spatial variation exactly while costing a single
   texture read. Across a plate boundary the stencil borrows the centre's
   rotation, which is wrong by a few cells and invisible.

   Read at wA(uv), not uv: asking which plate owns the crust that is ACTUALLY
   HERE is what keeps the coordinate continuous across a keyframe boundary. */
vec3 gMatAxis=vec3(0.0,0.0,1.0); float gMatAng=0.0;
/* WHERE THIS CRUST SAT AT KEYFRAME A, as an offset on the sphere: the rotation
   above takes keyframe A's positions to 0 Ma, and mid-interval the rock under
   this pixel was at wA(uv) at A, not at uv. Applying the rotation to the
   pixel's own direction (as this did until the mountain round, 2026-09) keyed
   every crust-bound texture to the GRID for the length of an interval and
   then jumped it by the whole displacement at the keyframe -- up to ~470 km
   at 400 Ma: measured on the relief alone, 14.2 levels of change between
   404.9 and 405.0 Ma against 3.7 between 405.0 and 405.1. That was the pop-in.
   Set once per pixel in main(); the stencil taps share it, as they share the
   rotation. */
vec3 gMatOff=vec3(0.0);
/* Tectonic fabric and substrate for this pixel, read once in main(). gFold is
   the fold axis as a 3-D tangent vector; gShort is 0..1 how hard this crust is
   being shortened; gHard is the substrate, 0 soft sediment basin .. 1 hard
   shield or orogen. Globals for the same reason gWarp is: elevAt runs five
   times per pixel for the hillshade stencil and these must not vary across it,
   or the shading would report the fabric's own variation as terrain slope. */
vec3 gFold=vec3(0.0); float gShort=0.0; float gHard=0.5;
float gFore=0.0;   // metres of flexural deflection, positive = down
float gAlp=0.0;    // bare-rock fraction above the treeline, set in the land colour block
/* Sand sea, set in the desert colour block and read by the normal block below
   it: gErg is the erg mask. */
float gErg=0.0, gErgP=0.0, gErgD=0.0;      // gErgP: how likely sand is here, before any edge is drawn; gErgD: flat dry country, sand or not
/* Belt type, from the alpha of _t (build_arc.py): 1 where this belt is a
   magmatic arc -- the overriding plate 150-300 km behind a trench with ocean
   crust going down -- 0 for a fold-and-thrust belt. A _t written without
   the channel decodes as 0. */
float gArc=0.0;
/* The erosion relief's gate (how much this pixel is a place valleys are cut)
   and the baked relief deficit, set once in main(): the isotropic grain in the
   normal fades under the first (one system per band, README 7.4), and ?show=
   draws both. */
float gEroOwn=0.0, gEroD=0.0, gEroH=0.0;
/* The albedo and the shade multiplier just before they are combined, for
   ?show=14 (the colour alone) and ?show=15 (the lighting alone). */
vec3 gAlb=vec3(0.0); float gShd=1.0;
float gEroA=0.0;   // the erosion relief's first-octave amplitude here, to normalise its tone
float gIceDeep=0.0; // how far inside a land ice sheet this pixel is (0 margin, 1 deep), set in the ice block
float gIceA=0.0;    // the land-ice opacity the ice block painted (0 bare ground .. 1 a solid sheet)
vec4 gIceCol=vec4(0.0);   // the sheet's own colour, and how surely it hides the ground (3.38)
float gIceOv=0.0;    // metres above the glacier line here (3.38)
float gWall=0.0;     // how much of a steep wall the carved ground is here (3.38)
float gSnowC=0.0;   // the snow and glacier cover the land block painted (for the steep-rock term)
/* matRot turns a VECTOR (a gradient, a direction along the ground) into the
   material frame: rotation only. matDir turns a POSITION: moved first to where
   this crust sat at keyframe A, then rotated. Adding that offset to a gradient
   would be meaningless, which is why the two are separate. */
vec3 matRot(vec3 v){
  if(gMatAng==0.0) return v;
  float c=cos(gMatAng), sn=sin(gMatAng);
  return v*c + cross(gMatAxis,v)*sn + gMatAxis*(dot(gMatAxis,v)*(1.0-c));
}
vec3 matDir(vec3 d){
  if(gMatAng==0.0) return d;
  return matRot(normalize(d+gMatOff));
}
/* THE OROGEN ATLAS, SAMPLED ON THE FOLD COORDINATES (WP-10, plan B3).

   What the per-pixel noise never had is ORGANISATION -- connected valleys,
   divides that run, ridges spaced like real ones -- and iterations 51-77
   measured that no orientation of noise produces it. Erosion does. So the
   relief a range is made of comes from a small library of patches that a
   stream-power erosion model produced offline under fold-belt uplift
   (build_orogen_atlas.py), and this samples them the way the abyssal fabric is
   keyed to the companded crustal age: not by position and a rotation, which
   cannot follow a belt that bends and meets itself as a quilt of cells (the
   first cut, measured in a numpy emulation), but by two baked POTENTIALS --
   phi across strike and psi along it, one unit per patch width -- so that
   (phi, psi) is a curvilinear parameterisation of the belt and the patch's
   ridges run along it everywhere, bending where it bends, with no seams.

   The potentials ship as 16-bit byte pairs, which bilinear filtering cannot
   interpolate, so foldAt() reads the four NEAREST texels of each keyframe,
   decodes, and interpolates by hand; the same four values give the potential's
   gradient, which is the signed across/along frame the patch slopes are
   rotated into -- no reliance on gFold's sign at all. Computed ONCE per pixel
   into gFoldP/gFoldE/gFoldN in main(), before the hillshade taps, so the
   stencil sees one coordinate and cannot report its variation as slope. */
const float ATLAS_KM=256.0;          // one patch across, matches DX*PATCH in the baker
const float FOLD_Q=64.0;             // build_foldphase.Q_RANGE
vec2 gFoldP=vec2(0.0); vec2 gFoldE=vec2(1.0,0.0); vec2 gFoldN=vec2(0.0,1.0); float gFoldW=0.0;
vec2 gDrnP=vec2(0.0); vec2 gDrnE=vec2(1.0,0.0); vec2 gDrnN=vec2(0.0,1.0); float gDrnW=0.0;
vec2 decFold(vec4 t){ return (vec2(t.r*255.0*256.0+t.g*255.0, t.b*255.0*256.0+t.a*255.0)/65535.0)*(2.0*FOLD_Q)-FOLD_Q; }
/* Bilinear on decoded values. Returns phi, psi and their gradients in uv.
   sel picks the stack (0 stkA, 1 stkB) and col0 the band's left column in it
   (0 for _q, 512 for _x); the 512x256 field wraps in u and clamps in v by
   hand, and every tap lands on a texel centre of the 1024x2048 stack. */
void foldTaps(float sel, float col0, vec2 uv, out vec2 v, out vec2 dpu, out vec2 dpv){
  vec2 st=vec2(uv.x*512.0, uv.y*256.0)-0.5;
  vec2 f=fract(st), k=floor(st);
  float kx0=mod(k.x,512.0), kx1=mod(k.x+1.0,512.0);
  float ky0=clamp(k.y,0.0,255.0), ky1=clamp(k.y+1.0,0.0,255.0);
  vec2 o=vec2(col0+0.5, 768.5);
  vec2 p00=decFold(stkTap(sel,(o+vec2(kx0,ky0))/vec2(1024.0,2048.0))), p10=decFold(stkTap(sel,(o+vec2(kx1,ky0))/vec2(1024.0,2048.0)));
  vec2 p01=decFold(stkTap(sel,(o+vec2(kx0,ky1))/vec2(1024.0,2048.0))), p11=decFold(stkTap(sel,(o+vec2(kx1,ky1))/vec2(1024.0,2048.0)));
  v=mix(mix(p00,p10,f.x),mix(p01,p11,f.x),f.y);
  dpu=mix(p10-p00,p11-p01,f.y);   // change per texel in u
  dpv=mix(p01-p00,p11-p10,f.x);   // change per texel in v
}
void foldAt(vec2 uv){
  vec2 va,dua,dva, vb,dub,dvb;
  foldTaps(uStkSel.z,0.0,wA(uv),va,dua,dva);
  foldTaps(uStkSelB.x,0.0,wB(uv),vb,dub,dvb);
  gFoldP=mix(va,vb,mixf);
  vec2 du=mix(dua,dub,mixf), dv=mix(dva,dvb,mixf);
  /* Gradient of phi in the east/north frame: u runs east, v runs NORTH (uv.y
     is 1 at the pole), a texel is 1/512 by 1/256 of the map. The across-strike
     unit vector is grad(phi) normalised, the along-strike one grad(psi). */
  float cl=max(cos(radians(uv.y*180.0-90.0)),0.15);
  vec2 gphi=vec2(du.x/cl, dv.x), gpsi=vec2(du.y/cl, dv.y);
  float lp=length(gphi), ls=length(gpsi);
  gFoldE = lp>1e-6 ? gphi/lp : vec2(1.0,0.0);   // across strike
  gFoldN = ls>1e-6 ? gpsi/ls : vec2(-gFoldE.y,gFoldE.x);
  gFoldW = uFoldOn;
}
/* DRAINAGE COORDINATES (B5, second form): chi across the regional flow, omega
   along it and increasing upstream, baked by build_drainphase.py from the
   PaleoDEM smoothed to ~120 km. Same decode and the same frame construction
   as the fold coordinates. Where the bake had no confidence (a belt, or a
   basin flatter than 0.2 m/km) the potentials are only the harmonic
   extension of their neighbours and their gradient decays, so the gradient
   IS the confidence: full weight at 80% of a unit per patch, none below 35%.
   gDrnN is the DOWNSTREAM unit vector, which is the tilted patches' +v. */
void drainAt(vec2 uv){
  vec2 va,dua,dva, vb,dub,dvb;
  foldTaps(uStkSel.w,512.0,wA(uv),va,dua,dva);
  foldTaps(uStkSelB.y,512.0,wB(uv),vb,dub,dvb);
  gDrnP=mix(va,vb,mixf);
  vec2 du=mix(dua,dub,mixf), dv=mix(dva,dvb,mixf);
  float cl=max(cos(radians(uv.y*180.0-90.0)),0.15);
  vec2 gchi=vec2(du.x/cl, dv.x), gom=vec2(du.y/cl, dv.y);
  float lc=length(gchi), lo=length(gom);
  gDrnE = lc>1e-6 ? gchi/lc : vec2(1.0,0.0);
  gDrnN = lo>1e-6 ? -gom/lo : vec2(-gDrnE.y,gDrnE.x);
  /* a texel of the 512-wide map is 78 km at the equator, 0.305 of a patch */
  gDrnW = uDrainOn*smoothstep(0.107,0.244,lo);
}
vec4 atlasTex(vec2 p, float which){
  /* The sheet is uploaded flipped (every bitmap here is), so v = 0 is the
     BOTTOM row of the image: cell row r of the file sits at v = (3 - r)/4. */
  vec2 c=vec2(mod(which,4.0), 3.0-floor(which*0.25));
  return texture2D(uAtlas,(c+fract(p))*0.25);
}
/* Returns (height - 0.5, slope east, slope north) of the belt relief at this
   pixel. Along strike a different belt patch takes over every patch length,
   cross-faded over the middle third of each: both share (phi, psi), so their
   ridges align and the fade only trades one patch's detail for another's. */
vec3 atlasRelief(){
  vec2 p=gFoldP;
  float seg=floor(p.y), fs=fract(p.y);
  float w1=smoothstep(0.35,0.65,fs);
  float k0=mod(seg*7.0+3.0,6.0), k1=mod(seg*7.0+10.0,6.0);
  vec4 t0=atlasTex(p+vec2(k0*0.37,0.0),k0), t1=atlasTex(p+vec2(k1*0.37,0.0),k1);
  vec4 t=mix(t0,t1,w1);
  float h=t.r;
  vec2 n=vec2(t.g*2.0-1.0, -(t.b*2.0-1.0));        // slope across, along strike; the flip mirrors y
  return vec3(h-0.5, n.x*gFoldE.x+n.y*gFoldN.x, n.x*gFoldE.y+n.y*gFoldN.y);
}
/* DISSECTION FOR THE PLAINS (WP-10, plan B5, first form). Outside the belts
   the reference's organisation is dendritic: dissected plateaus and rolling
   uplands cut by connected valley networks, which the plateau and lowland
   patches of the atlas carry and value noise never did (iterations 75-77:
   60% of Blue Marble's organisation, and no per-pixel construction raised it).
   These patches are isotropic, so they need no strike and no potential: they
   are laid on the crust from two offset lattices of ~360 km cells, each cell
   with its own patch and phase, blended by radial weights that cover the
   plane. No rotation means no lever arm, and cross-fading two dendritic
   textures only trades one valley network for another. */
const float DIS_NCELL=111.0;
const float DIS_CELL_RAD=6.28318530718/DIS_NCELL;
vec3 dissectRelief(vec3 msd, float hard){
  float lat=asin(clamp(msd.y,-1.0,1.0)), lon=atan(msd.z,msd.x);
  vec2 ll=vec2(lon+3.14159265359,lat)/DIS_CELL_RAD;
  vec3 tot=vec3(0.0); float wsum=0.0;
  for(int L=0;L<2;L++){
    float off=float(L)*0.5;
    vec2 cell=floor(ll+off);
    vec2 q=ll+off-(cell+0.5);
    float w=1.0-smoothstep(0.0,0.62,length(q));
    if(w<=0.0) continue;
    vec2 cc=(cell+0.5-off)*DIS_CELL_RAD-vec2(3.14159265359,0.0);
    vec3 c=vec3(cos(cc.y)*cos(cc.x), sin(cc.y), cos(cc.y)*sin(cc.x));
    vec3 Ec=vec3(-sin(cc.x),0.0,cos(cc.x));
    vec3 Nc=cross(Ec,c);
    vec2 p=vec2(dot(msd-c,Ec), dot(msd-c,Nc))*(6371.0/ATLAS_KM);
    vec2 cellw=vec2(mod(cell.x,DIS_NCELL),cell.y);
    float pick=fract(sin(dot(cellw+vec2(7.0*float(L),3.0*float(L)),vec2(12.9898,78.233)))*43758.5453);
    // hard ground takes a dissected plateau (cells 6-8), soft a lowland (9-11)
    float which=(hard>0.5?6.0:9.0)+floor(pick*2.999);
    vec4 t=atlasTex(p+vec2(pick*3.7,pick*1.3), which);
    vec2 n=vec2(t.g*2.0-1.0, -(t.b*2.0-1.0));
    tot+=w*vec3(t.r-0.5, n.x, n.y);
    wsum+=w;
  }
  vec3 iso=tot/max(wsum,1e-4);
  /* SECOND FORM (B5): where the drainage coordinates are trusted, the plain
     takes a TILTED patch instead -- one eroded on a regional slope, so its
     tributaries join their trunks pointing downstream -- sampled at (chi,
     -omega) so the patch's +v, which runs toward its own trunk row, points
     downstream; along omega a different patch takes over every patch length,
     cross-faded as the belts are. Cells 12-13 are tilted lowlands, 14-15
     tilted plateaus. The isotropic lattice form remains the fallback where
     the flow is not known: belts, and basins flatter than the confidence. */
  if(gDrnW>0.005){
    vec2 p=vec2(gDrnP.x, -gDrnP.y);
    float seg=floor(p.y), fs=fract(p.y);
    float w1=smoothstep(0.35,0.65,fs);
    float base=hard>0.5?14.0:12.0;
    float k0=base+mod(seg,2.0), k1=base+mod(seg+1.0,2.0);
    vec4 t0=atlasTex(p+vec2(k0*0.37,0.0),k0), t1=atlasTex(p+vec2(k1*0.37,0.0),k1);
    vec4 t=mix(t0,t1,w1);
    vec2 n=vec2(t.g*2.0-1.0, -(t.b*2.0-1.0));
    vec3 st=vec3(t.r-0.5, n.x*gDrnE.x+n.y*gDrnN.x, n.x*gDrnE.y+n.y*gDrnN.y);
    return mix(iso, st, gDrnW);
  }
  return iso;
}
/* Where the plains take dissection: flat ground that is not a belt, with
   some height and a hard or middling substrate -- a shield or an old
   plateau, not a filling basin, which the reference shows smooth. */
/* An ARC is not a fold belt (WP-10 item 2, the belt-type channel): where
   gArc says the belt stands over a subducting slab, the fold ridges are
   taken down by 0.9*gArc and the dissection patches -- an upland cut by
   valleys, which is what an ignimbrite plateau looks like between its
   cones -- are let in by treating the shortening as that much smaller. The
   volcanoes themselves want a cone patch, which the atlas does not have yet. */
float dissectGate(float z, float rug){
  return (1.0-smoothstep(0.08,0.30,gShort*(1.0-gArc)))*(1.0-smoothstep(0.10,0.35,rug))
        *smoothstep(120.0,500.0,z)*smoothstep(0.25,0.55,gHard);
}
/* The gate every atlas term shares: the age-relative shortening field from
   build_tectonic.topo_fabric, which is what says "this is a belt" at every
   age, times a floor on absolute height so a lowland never grows ridges. */
float atlasGate(float z){
  return uFoldK*gFoldW*smoothstep(0.12,0.40,gShort)*smoothstep(100.0,400.0,z)*(1.0-0.9*gArc);
}

/* Mollweide inverse. The flat map used a plain equirectangular grid, which
   stretches the poles so violently that Antarctica reads as a continent-wide
   smear. Mollweide is equal-area, so polar regions keep something close to
   their true proportion relative to the globe view, and its inverse is closed
   form — no iteration needed in the fragment shader. */
bool mollweideInv(vec2 p, out vec2 lonlat){
  float X=(p.x*2.0-1.0)*2.0;      // -2..2
  float Y=(p.y*2.0-1.0);          // -1..1, +1 = north
  if(X*X*0.25 + Y*Y > 1.0) return false;
  float th=asin(clamp(Y,-1.0,1.0));
  float lat=asin(clamp((2.0*th+sin(2.0*th))/PI,-1.0,1.0));
  float c=cos(th);
  if(abs(c)<1e-5) return false;
  float lon=PI*X/(2.0*c);
  if(abs(lon)>PI) return false;
  lonlat=vec2(lon, lat);
  return true;
}

void carveAt(vec2 uv){
  gCv=0.0; gPl=0.0; gCvS=1.0; if(uCarveOn<0.5) return;
  vec2 t=vec2(fract(uv.x-uCarveWin.x+0.25)-0.25, uv.y-uCarveWin.y)/uCarveWin.zw;
  if(t.x<0.0||t.x>1.0||t.y<0.0||t.y>1.0) return;
  vec2 rim=min(t,1.0-t);
  t.y=clamp(t.y,0.002,0.998)/4.0;
  vec4 a=texture2D(uAtlas,t);
  gPl=smoothstep(0.0,0.03,min(rim.x,rim.y)); vec4 g4=texture2D(uAtlas,t+vec2(0.0,3.0/4.0)); gCvG=g4.rgb;
  gCvA=g4.a;      // this plane holds colours on land and ice and slopes on the sea floor (alpha 0): read between the two it is neither, and painted coast cells blue, purple or olive (3.51)
  gCv=a.a*gPl; if(gCv<0.004) return;
  gCv0=a.rgb; gCv1=texture2D(uAtlas,t+vec2(0.0,1.0/4.0)).rgb; vec4 g2=texture2D(uAtlas,t+vec2(0.0,2.0/4.0)); gCv2=g2.rgb; gCvS=g2.a;
}
/* The river of the carved ground at uv, bent a little so it wanders inside its cells. */
vec3 carveRiv(vec2 uv){
  vec2 t=vec2(fract(uv.x-uCarveWin.x+0.25)-0.25, uv.y-uCarveWin.y)/uCarveWin.zw; t.y=(clamp(t.y,0.002,0.998)+1.0)/4.0;
  vec4 c=texture2D(uAtlas,t); return c.a>0.0?c.rga:vec3(gCv1.rg,1.0);   // plane 1 alpha carries the outlet bank (3.57)
}
/* Allow for the carved river wandering off its mapped line. Carry
   the size back a little way, fading out over five cells (3.55). */
float rivReach(sampler2D S,vec2 uv,float size){
  if(size>=2.0) return 1.0;
  vec2 grid=vec2(2048.0,1024.0), p=uv*grid, c=2.0*floor(0.5*p+0.25)+0.5;
  float reach=smoothstep(0.0,2.0,size);
  for(int j=-2;j<=2;j++) for(int i=-2;i<=2;i++){
    vec2 k=c+2.0*vec2(i,j);
    float w=1.0-smoothstep(1.6,5.0,length(k-p));
    if(w<=reach) continue;
    float sz; rivC(texture2D(S,k/grid).a,sz);
    reach=max(reach,w*min(1.0,0.75*sz));
  }
  return reach;
}
float cvS(float c, float m);
/* How far the carving lowered or raised the ground at uv, metres. */
float carveH(vec2 uv){
  vec2 t=vec2(fract(uv.x-uCarveWin.x+0.25)-0.25, uv.y-uCarveWin.y)/uCarveWin.zw;
  if(t.x<0.0||t.x>1.0||t.y<0.002||t.y>0.998) return 0.0;
  vec4 c=texture2D(uAtlas,vec2(t.x,t.y/4.0)); return cvS(c.b,1500.0)*c.a;
}
float cvS(float c, float m){ float q=(c*255.0-127.5)/127.5; q=abs(q)<0.006?0.0:q; return sign(q)*q*q*m; }
float decElev(float e){ float d=e*2.0-1.0; return sign(d)*d*d*Z_RANGE; }

vec3 dirFromUv(vec2 uv){
  float lon=radians(uv.x*360.0-180.0);
  float lat=radians(90.0-uv.y*180.0);
  return vec3(cos(lat)*cos(lon), sin(lat), cos(lat)*sin(lon));
}
// Inverse of dirFromUv: a point on the unit sphere back to equirectangular uv.
// Lets the relief normal step in a true tangent frame on the sphere and read
// the field at the RESULT, so nothing is divided by cos(lat) near the poles.
vec2 uvFromDir(vec3 d){
  float lat=asin(clamp(d.y,-1.0,1.0));
  float lon=atan(d.z, d.x);
  return vec2(lon/(2.0*PI)+0.5, 0.5 - lat/PI);
}
/* Nearest cell on a jittered lattice: x distance to its centre, y how much
   farther the second centre is (0 on the border between two), z its own number. */
vec3 iceCell(vec3 p){
  vec3 i=floor(p), f=p-i; float a=9.0,b=9.0,id=0.0;
  for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++)for(int z=-1;z<=1;z++){
    vec3 g=vec3(float(x),float(y),float(z)), c=i+g;
    vec3 h=fract(c*vec3(0.1031,0.1030,0.0973)); h+=dot(h,h.yxz+33.33); h=fract((h.xxy+h.yxx)*h.zyx);
    float d=length(g+h-f);
    if(d<a){ b=a; a=d; id=fract(h.x*7.13+h.y*3.7); } else if(d<b) b=d;
  }
  return vec3(a,b-a,id);
}
float hash3(vec3 p){ return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453); }
float vnoise3(vec3 p);
/* One step of iteratively-reweighted least squares: how much a sample counts,
   given how far it sits from the plain mean. Smooth in its argument -- which is
   the whole point, see the ring below -- and it falls away as the square, so a
   seamount 3.5 km above the plain around it ends up weighted about 1/16. */
float rwt(float t, float m){ float d=(t-m)*(1.0/900.0); return 1.0/(1.0+d*d); }
uniform sampler2D uNz;
/*@vnoise*/
/* REAL GROUND (3.32), the part of it that every pixel needs: what kinds of
   ground lie here, and the mean colour Sentinel-2 sees on that mixture. The
   pieces themselves are laid by GRFRAG, once per view. README 5.27. */
uniform vec4 uFloor;       // the real sea floor (3.42): x its relief, y its colours, z how steeply it is lit, w whether its maps are here
uniform vec4 uGround;      // x on, y how far bare ground takes the satellite's colour, z the same for plants, w detail
float gFl=0.0; vec2 gFlS=vec2(0.0);
float gDbgT=15.0, gLavaK=0.0; float gRkS=0.0;           // how far the ground here wears its own rock's colour (3.44): the satellite's mean for such country stands back
uniform vec4 uCrat[8];     // impact craters that still show at this age: where on the crust (today's address), radius in km; 0 none
uniform float uCratF[8];   // how fresh each is
/* One volcano to a cell at most, on the crust itself. rk where, cs the cell in km, seed; out: x how far from the middle in
   radii, y the bearing, z its radius in km, w a die. x over 2 none. */
vec4 coneIn(vec3 m, vec3 mE, vec3 mN, float cellK, float seed, float act){
  vec3 q=m*(6371.0/cellK)+seed*7.31, c=floor(q); float h1=hash3(c+seed), h2=hash3(c+seed+31.7), h3=hash3(c+seed+77.1), h4=hash3(c+seed+11.9);
  if(h1>act) return vec4(9.0);
  vec3 dv=(q-c-0.5-(vec3(h2,h3,h4)-0.5)*0.22)*cellK; float rd=dot(dv,m); dv-=m*rd; float rc=cellK*mix(0.10,0.20,h2*h2)*smoothstep(0.0,0.12,act-h1);
  if(abs(rd)>cellK*0.24||rc<0.6) return vec4(9.0);
  return vec4(length(dv)/rc, atan(dot(dv,mN),dot(dv,mE)), rc, h4);
}
vec4 gLand=vec4(0.0);     // salt, live volcanoes, the wind's turn, how near a rift is
float gRugG=0.0;           // how rugged the country is, from main()
const float GEXP=0.60;     // the piece's share of the colour; the age's own keeps the rest
/* How much of each kind of ground lies here: sand, hot rock, rugged, cold, red; plants. */
void groundKinds(vec3 c, float T, float h, out float w[6]){
  float cold=smoothstep(11.0,2.0,T), rug=smoothstep(0.05,0.22,gRugG), red=smoothstep(1.55,2.15,c.r/max(c.b,0.05))*(1.0-0.7*cold), bare=1.0-uVeg*smoothstep(0.10,0.55,h);
  float sand=smoothstep(0.15,0.55,gErg)*bare, q=bare-sand;
  w[0]=sand; w[3]=q*cold; q*=1.0-cold; w[4]=q*red*0.8; q-=w[4]; w[2]=q*rug*0.75; w[1]=q-w[2]; w[5]=1.0-bare;
}
vec3 sandMean(float cold, float redS){return mix(mix(vec3(0.801,0.708,0.619),vec3(0.701,0.539,0.451),redS*0.8), vec3(0.706,0.656,0.591), cold);}
const vec3 GT[42]=vec3[42](
  vec3(0.889,0.780,0.632),vec3(0.725,0.626,0.506),vec3(0.603,0.517,0.418),vec3(0.517,0.447,0.363),vec3(0.479,0.433,0.375),vec3(0.413,0.389,0.327),vec3(0.373,0.374,0.298),
  vec3(0.799,0.734,0.628),vec3(0.696,0.637,0.559),vec3(0.604,0.544,0.480),vec3(0.514,0.460,0.402),vec3(0.465,0.419,0.360),vec3(0.457,0.410,0.340),vec3(0.453,0.417,0.333),
  vec3(0.697,0.660,0.586),vec3(0.624,0.589,0.535),vec3(0.532,0.488,0.442),vec3(0.463,0.424,0.376),vec3(0.456,0.409,0.346),vec3(0.500,0.437,0.364),vec3(0.522,0.450,0.354),
  vec3(0.695,0.668,0.620),vec3(0.653,0.620,0.576),vec3(0.533,0.510,0.476),vec3(0.449,0.437,0.403),vec3(0.452,0.426,0.377),vec3(0.500,0.449,0.383),vec3(0.477,0.424,0.297),
  vec3(0.823,0.811,0.782),vec3(0.613,0.549,0.475),vec3(0.529,0.500,0.459),vec3(0.446,0.454,0.430),vec3(0.434,0.442,0.411),vec3(0.451,0.447,0.385),vec3(0.545,0.488,0.388),
  vec3(0.883,0.891,0.901),vec3(0.741,0.702,0.697),vec3(0.638,0.581,0.561),vec3(0.596,0.554,0.554),vec3(0.569,0.530,0.527),vec3(0.537,0.521,0.489),vec3(0.561,0.539,0.484));
/* The satellite's colour for ground of this warmth and cover, read off 2,674 squares of 28 km in 179 places (3.42,
   build/ground_color.py; the rows are -12, -3, 5, 12, 19 and 25 degrees, the columns a cover of 0, .12, .3, .5, .7, .87 and 1),
   with our own colour's mean for such ground taken out to the power 1-GEXP, so what is left of it is how this place differs. */
vec3 groundMean(vec3 c, float T, float h){
  float x=T<-3.0?(T+12.0)/9.0:T<5.0?1.0+(T+3.0)/8.0:T<12.0?2.0+(T-5.0)/7.0:T<19.0?3.0+(T-12.0)/7.0:4.0+(T-19.0)/6.0;
  float y=h<0.12?h/0.12:h<0.3?1.0+(h-0.12)/0.18:h<0.5?2.0+(h-0.3)/0.2:h<0.7?3.0+(h-0.5)/0.2:h<0.87?4.0+(h-0.7)/0.17:5.0+(h-0.87)/0.13;
  x=clamp(x,0.0,4.999); y=clamp(y,0.0,5.999); int i=int(x)*7+int(y); vec2 f=vec2(fract(x),fract(y));
  return mix(mix(GT[i],GT[i+1],f.y),mix(GT[i+7],GT[i+8],f.y),f.x);
}
float fbm3(vec3 p){ float s=0.0,a=0.5; for(int i=0;i<5;i++){ s+=a*vnoise3(p); p*=2.07; a*=0.5; } return s; }
/* Band-limited fractal for the abyssal fabric. Marine geophysics describes sea
   floor roughness with a von Karman model -- a power-law spectrum, i.e. a
   fractal over a finite band -- so the surface needs octaves spanning the whole
   visible range of scales. Three was too few and read as bland; five, falling
   ~0.55 per octave, gives the fine detail that survives zooming in. Sampled in
   an already-stretched domain, so the result is anisotropic. */
/* Three octaves, not five. The 9.3x and 19.7x terms are 15 km and 7 km in this
   domain, and they now carry weights of 0.07 and 0.02 because licGrad owns that
   band anisotropically -- so they were costing six noise evaluations per
   fragment (this is called three times, for the centre and two probes) to
   contribute a couple of per cent of an amplitude. Measured, dropping them
   returns about 7 ms a frame at 1400x900, which pays for the coarse grain order
   that replaced them. */
float abyssFbm(vec3 q, vec2 w){
  return vnoise3(q)
       + w.x*vnoise3(q*2.13+11.0)
       + w.y*vnoise3(q*4.47+31.0);
}
/* WHERE TWO PLATES MEET (3.23). The rotation is one per plate, so every tone
   keyed to it jumped at a plate boundary, and the boundary is a line on a
   0.35 degree raster: a forest ended ruler-straight at 58 E at 20 Ma, a sand
   sea on a staircase at 300 Ma. The plate raster now carries, beside the
   slot, the slot across the nearest seam and the distance to it
   (build_seams.py), and a noise coarse enough for the jump to show is read in
   both frames and mixed, half and half on the seam and the plate's own beyond
   gMatW's reach. Finer grain than ~100 km never showed the seam and keeps the
   single read. gM2 is this pixel in the other plate's frame. */
float gMatW=0.0; vec3 gM2=vec3(0.0);
float seamFbm(vec3 m, float f, float o){
  float a=fbm3(m*f+o);
  if(gMatW>0.004) a=mix(a,fbm3(gM2*f+o),gMatW);
  return a;
}
/* DRAWN OUT BY THE WATER (3.47). A cut through noise is a crowd of rounded blocks, all one size and square to the lattice it
   was made on, and pale ones in a dark lake looked like nothing in nature. Bent at three sizes before it is read, the
   same noise comes out as tongues, bars and hooks. Each bend, times its frequency, stays near a third:
   at 0.8 the coordinate folded over itself, and open shallow seas were marbled like smoke. */
vec3 drawn(vec3 m){
  vec3 q=m+0.050*(vec3(vnoise3(m*7.0),vnoise3(m*7.0+9.0),vnoise3(m*7.0+21.0))-0.5);
  q+=0.016*(vec3(vnoise3(q*23.0+5.0),vnoise3(q*23.0+15.0),vnoise3(q*23.0+35.0))-0.5);
  return q+0.0045*(vec3(vnoise3(q*71.0+3.0),vnoise3(q*71.0+13.0),vnoise3(q*71.0+43.0))-0.5);
}
float seamNoise(vec3 m, float f, float o){
  float a=vnoise3(m*f+o);
  if(gMatW>0.004) a=mix(a,vnoise3(gM2*f+o),gMatW);
  return a;
}
/* Today's sand seas (3.57). Centre, two radii in map degrees and tilt north of east.
   Long narrow belts follow several bends. */
struct Erg { vec4 body; float tilt; };
const Erg ERGS[41]=Erg[41](
  Erg(vec4(8.0,30.9,2.6,1.75),18.0),       // Grand Erg Oriental
  Erg(vec4(0.7,30.3,2.35,0.98),-17.0),     // Grand Erg Occidental
  Erg(vec4(-3.5,25.6,3.65,1.35),28.0),     // Chech
  Erg(vec4(-6.6,26.9,2.45,0.56),35.0),     // Iguidi
  Erg(vec4(-11.6,21.0,2.7,0.9),30.0),      // Ouarane
  Erg(vec4(-7.5,19.0,3.1,0.86),13.0),      // Aoukar
  Erg(vec4(-14.8,20.3,1.75,0.84),68.0),    // Akchar
  Erg(vec4(8.1,27.15,1.35,0.68),22.0),     // Issaouane
  Erg(vec4(9.13,24.54,0.95,0.27),-62.0),   // Admer
  Erg(vec4(13.35,24.8,1.85,1.15),10.0),    // Murzuq
  Erg(vec4(12.25,27.2,1.75,0.72),7.0),     // Ubari
  Erg(vec4(21.3,26.6,2.3,1.65),-26.0),     // Calanshio
  Erg(vec4(25.7,26.4,3.15,1.5),-76.0),     // Great Sand Sea
  Erg(vec4(27.9,21.5,2.18,1.34),-9.0),     // Selima
  Erg(vec4(11.45,18.95,2.73,1.45),53.0),   // Tenere
  Erg(vec4(13.05,16.65,2.1,1.05),-12.0),   // Bilma
  Erg(vec4(17.0,17.1,1.55,0.76),30.0),     // Djourab
  Erg(vec4(51.45,20.35,5.35,2.42),13.0),   // Rub al Khali
  Erg(vec4(48.1,18.7,2.5,1.24),-7.0),      // western Rub
  Erg(vec4(41.45,28.6,2.0,0.99),-6.0),     // Nafud
  Erg(vec4(58.77,21.81,0.92,0.48),-79.0),  // Wahiba
  Erg(vec4(71.2,26.6,2.82,1.64),58.0),     // Thar
  Erg(vec4(64.9,30.35,1.43,0.68),6.0),     // Registan
  Erg(vec4(59.35,39.5,4.03,1.79),2.0),     // Karakum
  Erg(vec4(63.43,42.35,3.04,1.55),-22.0),  // Kyzylkum
  Erg(vec4(83.45,38.93,5.71,1.85),9.0),    // Taklamakan
  Erg(vec4(87.95,45.25,2.25,0.83),-6.0),   // Gurbantunggut
  Erg(vec4(102.1,40.15,1.41,0.93),-15.0),  // Badain Jaran
  Erg(vec4(104.55,38.4,1.08,0.88),48.0),   // Tengger
  Erg(vec4(108.8,38.45,1.64,0.87),17.0),   // Mu Us
  Erg(vec4(109.2,40.25,1.98,0.34),5.0),    // Kubuqi
  Erg(vec4(15.14,-24.72,1.88,0.70),-83.0), // Namib
  Erg(vec4(20.95,-25.35,3.23,2.23),-58.0), // Kalahari
  Erg(vec4(137.1,-25.0,2.52,1.79),-64.0),  // Simpson
  Erg(vec4(124.75,-20.7,4.7,1.96),-7.0),   // Great Sandy
  Erg(vec4(129.15,-28.65,5.65,1.53),3.0),  // Great Victoria
  Erg(vec4(121.85,-23.9,1.78,0.91),-31.0), // Little Sandy
  Erg(vec4(130.0,-20.1,2.67,1.45),-22.0),  // Tanami
  Erg(vec4(-80.55,-5.94,0.64,0.35),-68.0), // Sechura
  Erg(vec4(-67.85,-38.16,0.61,0.21),-19.0),// Patagonia (Anelo)
  Erg(vec4(-63.1,-40.55,0.53,0.16),-22.0));// Patagonia (Rio Negro)
vec2 ergToday(vec2 q, vec3 m, float coast){
  /* Bend by a fraction of the short radius (3.57). A fixed bend could
     move the whole Namib inland, beyond the foot of the escarpment. */
  vec2 bend=0.34*(vec2(vnoise3(m*38.0+3.0),vnoise3(m*38.0+31.0))-0.5)
           +0.19*(vec2(vnoise3(m*116.0+7.0),vnoise3(m*116.0+41.0))-0.5)
           +0.09*(vec2(vnoise3(m*365.0+11.0),vnoise3(m*365.0+53.0))-0.5)*(1.0-smoothstep(4.0,8.0,gPxKm));
  /* Short tongues run inland from the coastal strip (3.57). */
  float apron=coast*smoothstep(15.1,15.6,q.x)*(1.0-smoothstep(2.0,4.0,gPxKm));
  if(apron>0.0) bend.x+=0.56*apron*(vnoise3(m*175.0+vec3(0.0,q.y*8.0,0.0))-0.5);
  float b=4.0;
  for(int i=0;i<ERGS.length();i++){
    vec4 e=ERGS[i].body;
    vec2 d=q-e.xy;
    if(dot(d,d)>4.5*e.z*e.z) continue;
    float a=radians(ERGS[i].tilt);
    d+=min(1.3,e.w)*bend;
    d=mat2(cos(a),-sin(a),sin(a),cos(a))*d/e.zw;
    b=min(b,dot(d,d));
  }
  b=sqrt(b);
  /* The Dahna curves all the way from the Nafud to the Empty Quarter (3.57). */
  vec2 arc=q-vec2(43.0,23.0)+0.58*bend;
  if(arc.x>-1.0 && arc.y>-2.5){
    arc.x+=0.50*(1.0-smoothstep(-1.6,1.2,arc.y))-0.26*(1.0-smoothstep(1.6,3.6,arc.y));
    float strip=0.67+abs(length(arc)-5.23)/(0.58+0.83*bend.y);
    b=min(b,max(strip,max(-arc.x, -arc.y-1.5)*2.0));
  }
  if(b>0.45 && b<1.65){
    float edge=(vnoise3(m*82.0+7.0)-0.5)*0.33+(vnoise3(m*231.0+17.0)-0.5)*0.26;
    edge+=(vnoise3(m*740.0+2.0)-0.5)*0.14*(1.0-smoothstep(2.0,4.0,gPxKm));
    b+=edge*smoothstep(0.45,0.82,b);
  }
  return vec2(1.0-smoothstep(0.69,1.27,b),1.0-smoothstep(0.35,1.05,b));
}
float gRust=0.0;
/* Per-octave level of detail. In the stretched domain the octaves span roughly
   23 km down to 1.2 km, which brackets the 2-5 km of real abyssal hills -- but
   an octave finer than a screen pixel cannot be drawn, it can only alias, and
   zoomed out that turned the whole floor into crumpled foil. Weight each octave
   down as it approaches the Nyquist limit for the current view, so the fine
   fabric genuinely appears as you zoom in rather than boiling at every scale. */
/* Trimmed at the fine end. The base rate is 46 per radian -- a 136 km cell --
   so the 9.3x and 19.7x octaves are 15 km and 7 km, and those two were most of
   the sub-12 km energy the reference does not have (2-6% there against our
   12-24%). licGrad owns that band now, anisotropically, which is the whole
   difference between engraving and speckle: the same energy laid down as
   isotropic fractal reads as grit. */
vec2 abyssLod(float pxq){
  vec2 f=vec2(2.13,4.47);
  vec2 w=vec2(0.55,0.26);
  return w*(1.0-smoothstep(vec2(0.16),vec2(0.42),pxq*f));   // same Nyquist rule as gw0..gw2
}
/* Smear noise ALONG a direction -- a short line-integral convolution. Used to
   make a field that varies down the ridge axis faster than across it, which is
   how the fault fabric below gets broken into finite en-echelon hills instead
   of ruled lines running forever.

   Why a convolution and not a stretched domain, which would be far cheaper: on
   a SPHERE the stretch cancels itself out. Compressing the noise coordinate
   along a tangent direction t means subtracting t*dot(P*F,t), and dot(P,t) is
   identically zero because a tangent is perpendicular to the radius. Worse, its
   derivative is zero too -- moving along t tilts t inward at exactly the rate
   that restores the term -- so the domain is not stretched at all, at any
   amplitude. That curvature identity is the real reason an earlier attempt at
   domain-stretched lineation came out as isotropic crumple. Elongation on a
   sphere has to come either from a scalar field that genuinely varies across
   the axis (which is what the shipped coordinate is) or from smearing. Both are
   used here, each where it is the better tool.

   Five taps buy about 2.5:1, which is all this needs: the anisotropy proper
   comes from the companded coordinate, and this only has to bias the breakup
   the right way. Every tap sits a fraction of a degree from the fragment, so a
   wobble in the shipped direction field moves them by almost nothing. */
float licN(vec3 p, vec3 t, float F, float S){
  return ( vnoise3((p - t*(2.4*S))*F)*0.6
         + vnoise3((p - t*(1.2*S))*F)*1.4
         + vnoise3( p             *F)*1.8
         + vnoise3((p + t*(1.2*S))*F)*1.4
         + vnoise3((p + t*(2.4*S))*F)*0.6 ) * 0.169492;
}
/* The corrugation itself: the ACROSS-axis difference of an ALONG-axis smear,
   taken from one set of taps rather than by convolving twice and subtracting.

   This is the far field's fabric, and it exists because the shipped coordinate
   provably cannot carry one. Every periodic term keyed to the companded age
   has a wavelength proportional to (D0 + d): 21 km at the axis, but 278 km at
   30 degrees out and 450 km at 50 -- so the "abyssal hills" grew twenty times
   coarser with age, while real ones stay a few kilometres apart from the axis
   to the trench because they are cut at a roughly constant spreading rate.
   Keying to true distance instead is not available either: one 8-bit level is
   0.66 degrees out there, nearly four wavelengths, so it terraces.

   A field built from POSITION has neither problem -- its scale is whatever we
   choose, uniformly, everywhere. All the shipped field has to supply is the
   DIRECTION, which is smooth, well-resolved and exactly what it is good at.
   Smearing is the only way to elongate on a sphere (see licN above), so the
   grain is a smear along the isochron and the relief is its gradient across.

   Four taps at +-0.5S and +-1.5S. With S = 0.85/F the kernel spans about
   +-1.3 noise cells, so the grain comes out near 3.5:1 -- measured off the
   reference, whose hills run roughly three to five times longer than they are
   wide. A longer smear reads as ruled corduroy however varied the amplitude:
   it is the ASPECT that decides whether a lineated field looks like hills or
   like cloth. Weights sum to 3.2; the 0.3125 restores unit scale. */
float licGrad(vec3 p, vec3 t, vec3 a, float F, float S, float h){
  vec3 pa=p+a*h, pb=p-a*h;
  return ( (vnoise3((pa-t*(1.5*S))*F)-vnoise3((pb-t*(1.5*S))*F))*0.6
         + (vnoise3((pa-t*(0.5*S))*F)-vnoise3((pb-t*(0.5*S))*F))*1.0
         + (vnoise3((pa+t*(0.5*S))*F)-vnoise3((pb+t*(0.5*S))*F))*1.0
         + (vnoise3((pa+t*(1.5*S))*F)-vnoise3((pb+t*(1.5*S))*F))*0.6 ) * 0.3125;
}

/* The trench profile at a tap, from the pixel's distance extended linearly (a
   distance field is linear at this scale). A trench is 60-100 km wide and
   1-3 km below the floor it cuts -- deeper where that floor is old and deep;
   its landward wall is steeper than its seaward one; the plate bulges a few
   hundred metres 60-120 km out before it bends down (the outer rise); and an
   intra-oceanic zone carries its volcanic arc 120-200 km behind the trench,
   which the PaleoDEMs do not draw -- so the arc is added only where the ground
   behind the trench is deep ocean (on a continental margin the arc is the
   land already there). Nothing is added to shallow water or land. */
/* One keyframe's trench distance at uv from the four _f texels around it,
   bilinear by hand: alpha 1 is "no trench here", and letting the texture
   filter blend it with a real distance would invent a trench along the edge
   of every band. Invalid texels drop out of the weights and take the mean so
   they add no false gradient; cov says how much of the footprint is real. */
void trTap(sampler2D stk, vec2 uv, out float s, out float cov, out vec2 g){
  vec2 f=vec2(uv.x*1024.0-0.5, clamp(uv.y,0.0,1.0)*512.0-0.5);
  vec2 i0=floor(f), t=f-i0;
  float x0=mod(i0.x,1024.0), x1=mod(i0.x+1.0,1024.0);
  float y0=clamp(i0.y,0.0,511.0), y1=clamp(i0.y+1.0,0.0,511.0);
  vec4 a=255.0*vec4(texture2D(stk,vec2((x0+0.5)/1024.0,(y0+0.5)/2816.0)).a,
                    texture2D(stk,vec2((x1+0.5)/1024.0,(y0+0.5)/2816.0)).a,
                    texture2D(stk,vec2((x0+0.5)/1024.0,(y1+0.5)/2816.0)).a,
                    texture2D(stk,vec2((x1+0.5)/1024.0,(y1+0.5)/2816.0)).a);
  vec4 v=step(1.5,a);
  vec4 sv=((a-2.0)/253.0*2.0-1.0)*250.0;                 // trench_field.S_KM
  vec4 w=vec4((1.0-t.x)*(1.0-t.y), t.x*(1.0-t.y), (1.0-t.x)*t.y, t.x*t.y)*v;
  cov=w.x+w.y+w.z+w.w;
  float sm=dot(w,sv)/max(cov,1e-4);
  sv=mix(vec4(sm),sv,v);
  s=mix(mix(sv.x,sv.y,t.x), mix(sv.z,sv.w,t.x), t.y);
  g=vec2(mix(sv.y-sv.x, sv.w-sv.z, t.y)*1024.0, mix(sv.z-sv.x, sv.w-sv.y, t.x)*512.0);
}
/* The same distance with a slope that never breaks (3.34): a quadratic spline
   over the nine texels round uv. Four texels give a flat facet per 39 km cell,
   and up close every fold along a trench turned a corner at the cell's edge. */
void trTapS(sampler2D stk, vec2 uv, out float s, out float cov, out vec2 g){
  vec2 f=vec2(uv.x*1024.0, clamp(uv.y,0.0,1.0)*512.0), i=floor(f), t=f-i-0.5;
  vec3 wx=vec3(0.5*(0.5-t.x)*(0.5-t.x),0.75-t.x*t.x,0.5*(0.5+t.x)*(0.5+t.x)), wy=vec3(0.5*(0.5-t.y)*(0.5-t.y),0.75-t.y*t.y,0.5*(0.5+t.y)*(0.5+t.y));
  vec3 dx=vec3(t.x-0.5,-2.0*t.x,t.x+0.5), dy=vec3(t.y-0.5,-2.0*t.y,t.y+0.5);
  float sw=0.0, ss=0.0; vec2 sg=vec2(0.0), vg=vec2(0.0);
  for(int j=0;j<3;j++)for(int k=0;k<3;k++){
    float a=255.0*texture2D(stk,vec2((mod(i.x+float(k)-1.0,1024.0)+0.5)/1024.0,(clamp(i.y+float(j)-1.0,0.0,511.0)+0.5)/2816.0)).a;
    if(a<1.5)continue;
    float v=((a-2.0)/253.0*2.0-1.0)*250.0, w=wx[k]*wy[j]; vec2 d=vec2(dx[k]*wy[j],wx[k]*dy[j]);
    sw+=w; ss+=w*v; sg+=d*v; vg+=d;
  }
  cov=sw; s=ss/max(sw,1e-4); g=(sg-vg*s)*vec2(1024.0,512.0);     // the texels that are not there count as the mean
}
/* THE SECTION IS NOT A GAUSSIAN (3.19). 3.17 drew every trench as the same
   two-sided bell along a smooth distance field, and the user saw it at once:
   "unnaturally straight and symmetrical". A real trench is neither. Its axis
   wanders and steps along strike; its floor is a flat of ponded turbidites,
   wide where sediment arrives and nearly absent where it does not; its
   landward wall is steep and broken by a mid-slope terrace where the
   accretionary wedge benches; its seaward wall is a long gentle ramp up to the
   outer rise. The meander, floor width and terrace come from main, once per
   pixel, keyed to the overriding plate's material coordinate like the
   along-strike depth (so they ride the margin that shapes them). */
float trenchDz(vec2 uv, float z){
  vec2 d=uv-gTrUv; d.x-=floor(d.x+0.5);
  float sr=gTrS+dot(gTrG,d);                // the shipped distance
  float s=sr+trBow(sr);
  float amp=clamp(1100.0+0.5*(-z-4000.0), 700.0, 2600.0);
  float x=abs(s)-gTrFW;                     // km beyond the flat floor
  float trough = s<0.0
    ? 1.0-0.58*smoothstep(0.0,13.0,x)-0.42*smoothstep(gTrBen,gTrBen+12.0,x)
    : exp(-max(x,0.0)*max(x,0.0)/(34.0*34.0));
  float rise=0.16*exp(-(s-85.0)*(s-85.0)/1800.0)*step(0.0,s)*(1.0-smoothstep(88.0,110.0,sr));
  // the arc stands on the overriding plate and does not bow with the axis (the
  // arc-trench gap varies, as it does), and it fades before the band's edge
  // (its forearc flank is the steeper: its tail must be gone by the 70 km edge
  // of a margin's band, where 3.17's reached 40 m and drew a faint seam)
  float arc=1700.0*exp(-(sr+165.0)*(sr+165.0)/(sr>-165.0 ? 1200.0 : 2400.0))
           *smoothstep(-2700.0,-3600.0,z)*(1.0-smoothstep(200.0,238.0,-sr));
  amp*=gTrAK; arc*=gTrArcK;   // along-strike variation, once per pixel (main)
  return gTrW*(smoothstep(-2000.0,-3400.0,z)*amp*(rise-trough)*(1.0-smoothstep(215.0,245.0,sr)) + arc);
}
float baseElev(vec2 uv){
  float z=shoreMix(decElev(texture2D(elevA,wA(uv)).r), decElev(texture2D(elevB,wB(uv)).r), mixf);
  if(gTrW>0.001) z+=trenchDz(uv, z);
  return z;
}
/* One octave walk, two accumulations. Plain fbm gives rounded lumps, which is
   right for a floodplain and wrong for a mountain belt — real ranges are
   ridge-and-valley, with sharp crests and incised drainages between them.
   Ridged noise (1-|2n-1|, squared, with each octave gated by the one above)
   produces exactly that. Blend the two by how steep the shipped field already
   is, so the Himalaya grow crests while the Amazon basin stays flat. */
/* One ridged octave, as a scalar field. Ridge crests need the GRADIENT of a
   field, not two independent noises used as the two perturbation components --
   that second construction is isotropic however much the sampling domain is
   compressed, which is why the first attempt at combed mountains measured a
   21% DROP in structure-tensor coherence. */
float ridgeK(vec3 p){ float n=vnoise3(p); float r=1.0-abs(n*2.0-1.0); return r*r; }
/* SCALE CONVENTION, because two were in use here a factor of 2*pi apart.
   vnoise3(p*K) sampled on the unit sphere has a lattice cell of 6371/K km --
   K=260 is the "24 km octave", K=145 is 44 km -- and its dominant wavelength
   is about two cells. A SINE, sin(K*s) along a great-circle coordinate, has a
   period of 2*pi*6371/K = 40030/K km. Comments in the retired mountain blocks
   applied each formula to the other kind of term, which is how a "26 km"
   grating came to be 163 km and a "26 km" tone band 4 km (WP-10 section 2.2).
   Name a scale here only after checking which of the two it is. */
/* RIDGED TRANSFORM RETIRED (WP-10, B1). detail3 used to blend the plain fBm
   toward a ridged variant, (1-|2n-1|)^2 with octave gating, by the slope-driven
   rug, so steep ground grew crests. Measured on the Himalaya frame against
   its own difference image, that term's energy sat at 10-16 km and it was the
   wormy crest-line texture the user read as squiggly: switching it off raised
   structure-tensor coherence 0.390 -> 0.416 while the fold compression alone
   left it unchanged. The variable rug stays in the signature so the callers
   and the compression above it are untouched; a mountain model with real
   crests -- eroded, strike-oriented, baked -- is WP-10 plan B. */
/* RANGES AND BASINS ON A PLATEAU (WP-10 item 2). The belt gate opens on 94%
   of the Tibetan interior and 98% of the Altiplano at more than half strength,
   so a whole plateau read as corduroy, where the real interior is range groups
   with broad basins between them, 100-200 km across and aligned with strike.
   The PaleoDEM cannot resolve them, so they are synthesised where the ground
   is high and smooth: a low value noise in the fold coordinates, ~150 km
   across strike by ~500 km along it, takes the atlas amplitude down to a
   quarter in its troughs. Steep fronts (rug high) are untouched, and so is
   every belt below 2.5 km, where the gate was never the problem. */
float basinEnv(float z, float rug){
  float plateau=smoothstep(2500.0,3500.0,z)*(1.0-smoothstep(0.35,0.70,rug))*uBasin;
  if(plateau<0.005) return 1.0;
  float n=vnoise3(vec3(gFoldP.x/0.6, gFoldP.y/2.0, 7.3));
  return mix(1.0, 0.25+0.75*smoothstep(0.35,0.65,n), plateau);
}
/* THE DEM ALREADY KNOWS WHERE A PLATEAU'S RANGES ARE (WP-10 item 3). The
   envelope above synthesises basins because the belt gate opens on the whole
   interior; but rug -- the shipped field's own slope over a 62 km baseline --
   is not uniform there. Measured at the present day: over the Tibetan interior
   its p10 / median / p90 are 0.22 / 0.57 / 1.00, over the Altiplano box 0.23 /
   0.80 / 1.00, against 1.00 / 1.00 / 1.00 on the Himalayan front and the
   Zagros. The low tail IS the basins (the Qiangtang lake plains, the salars),
   the high end the range groups between them. So on high ground the atlas
   amplitude follows the DEM's relief: full where the field is rough, a sixth
   where it is flat. Below 2.5 km nothing changes, and a steep front (rug 1)
   is untouched by construction. ?plat=0 removes it for an A/B.
   THE RAMP SITS HIGH because a 62 km baseline crosses a basin into the
   ranges around it: on the shipped field the Qiangtang reads a median rug
   of 0.57, the Altiplano floor 0.65, the Tanggula 0.77, and every front
   1.00. A ramp of 0.15-0.60 left the interiors at 0.77-0.86 of full
   amplitude and changed nothing (measured, round 3); 0.35-0.85 takes the
   Qiangtang to 0.55, the Altiplano floor to 0.60 and the Tanggula to 0.70,
   with the Himalayan front at 0.96 and the Zagros at 1.00.
   OFF BY DEFAULT (round 3, measured). Those are box statistics; drawn as a
   mask (?show=4) rug on a plateau is texel-scale SPECKLE, flipping between
   1 and 0.15 every few pixels, because a 62 km difference of a 10 km field
   varies with every undulation of the field. Multiplying the ridges by that
   re-textures them instead of quieting the basins: Tibet's interior kept
   its combed area (57%) and its band energy under every ramp, while the
   Altiplano's drop came from the belt type. The same lesson iteration 76
   recorded for slope-derived DIRECTIONS holds for slope-derived amplitudes.
   A regional envelope needs a smoothed field, which is a bake; the synthetic
   basinEnv above stays the plateau model until then. ?plat=1 turns this on. */
float reliefEnv(float z, float rug){
  float plateau=smoothstep(2500.0,3500.0,z)*uPlatK;
  return mix(1.0, 0.15+0.85*smoothstep(0.35,0.85,rug), plateau);
}
/* Each octave is turned against the last (3.36). They had stood on one lattice,
   and where the globe cuts it at a slant all five lined up in rows: plains and
   deserts were corrugated for a thousand kilometres. */
float detail3(vec3 p, float rug){
  const mat3 TR=mat3(0.0,-0.8,-0.6, 0.8,0.36,-0.48, 0.6,-0.48,0.64);
  float sm=0.0, a=0.5; p=TR*p;
  for(int i=0;i<5;i++){
    sm+=a*vnoise3(p);
    p=TR*p*2.07; a*=0.5;
  }
  return sm-0.5;
}
// The procedural micro-relief added on top of the shipped field, split out so
// the pole-filtered path below can add exactly the same detail to its own base.
float elevDetail(float z, vec3 d, float rug){
  /* RIDGED NOISE IS A LAND MODEL. detail3 blends smooth fbm toward a ridged
     variant by rug, which is driven by the local slope -- right for a mountain
     belt, where erosion really does cut sharp crests and incised valleys, and
     wrong underwater, where there are no rivers to do the cutting. On a ridge
     flank or a shelf edge rug goes to 1 and the ridged octaves put creases into
     the bathymetry; a crease is a gradient discontinuity, so it aliases into
     the granular black speckle that covered every submarine slope at globe
     zoom. Submarine slopes are smooth-swelled, and the reference shows them
     that way. Keep a quarter of it so the character does not step at the
     shoreline, and let the anisotropic fabric own the sea-floor texture. */
  /* FORELAND FLEXURE (H5), applied before anything reads z.

     THE GATE IS THE POINT. The brief was to build this WITHOUT altering the
     final elevations of mountain ranges, so nothing at or above 1500 m moves --
     enforced here as well as at bake time, belt and braces, because it is the
     one promise this feature makes and it should not depend on a single place
     getting it right. audit_foreland.py measures that the >1 km, >2 km and
     >3 km hypsometry is unchanged.

     Applied to the BASE elevation rather than after the detail, because a
     foreland is a property of the crust's flexure, not a texture on top of it:
     the basin has to be able to change what biome grows there and where the
     coast runs, which is exactly what the Western Interior Seaway was. */
  /* A FILLED FORELAND IS A PLAIN, NOT A HOLE (WP-10, D1). The moat used to be
     subtracted from the base elevation outright, and the water test then ran on
     the result: measured on the shipped fields at 0 Ma, Patna (73 m, moat 126)
     came out at -54 m, Guwahati at -24 and Dhaka at -21, so the whole Gangetic
     plain -- 0.76% of present-day land -- drew as a shallow sea along the range
     front. The deflection is real; the basin fills as fast as it subsides, so
     dry ground keeps its foreland as a LOW PLAIN: the moat may lower it but never
     below 30 m above the local water surface, and ground already lower than
     that is left alone. Ground that is water in the field still deepens, which
     is what a flooded foreland (the Western Interior Seaway) needs, and the
     forebulge (gFore < 0) lifts as before. The substrate softening in main()
     is untouched: that is where most of the basin's look comes from. */
  if(uFore>0.5 && gFore!=0.0){
    float zf=z-gFore*smoothstep(1500.0,700.0,z);
    if(z>=wl && gFore>0.0) zf=max(zf, min(z, wl+30.0));
    z=zf;
  }
  // On the steepest submarine slopes the ridged creases alias into the dark
  // margin stipple; real slopes are smooth-swelled. Quench there, keep the
  // quarter-strength character on mid-slopes and shelves.
  float rugw = z<wl ? rug*0.25*(1.0-smoothstep(0.22,0.58,rug))*gFineFade : rug;
  /* ANISOTROPIC FOLD FABRIC (H4). detail3 makes rough ground at every
     orientation at once, and real orogens are stripes -- the Valley-and-Ridge
     Appalachians, the Zagros, the Jura. Parallel ridges running along strike
     are the strongest single cue that crust has been SHORTENED rather than
     merely lifted, and their absence is why a range here read as bumpy ground
     however tall it was.

     Compress the noise domain along the fold axis so features stretch out
     along it: the component of d parallel to gFold is divided by S, so the
     noise varies S times more slowly in that direction. LAND ONLY -- below the
     shelf break the ocean-structure system already owns this band with its own
     anisotropy, and two systems texturing one surface is the mistake recorded
     at length in the sea branch below. */
  /* GATED HIGH, and it was measured on screen rather than chosen. gShort is
     the sqrt-companded byte, so a threshold of 0.06 admits a strain of 0.002 --
     essentially any trace of deformation -- and with 30% of the globe carrying
     some, the first attempt combed the interior of every plateau and read as
     wood grain. A belt is a narrow thing; 0.30 admits a strain of 0.045, which
     is an orogen, and leaves cratons isotropic where they belong. */
  vec3 dF=d;
  /* RETIRED UNDER THE EROSION RELIEF (the mountain round, 2026-09). The
     compression below rescales the ABSOLUTE material position along a
     direction that varies from pixel to pixel, so wherever the strike field
     curves -- contours round a dome, a crest's end -- a rotation of a hundredth
     of a radian moves the noise nearly a cell, and the noise wraps into
     concentric fingerprint whorls round the high ground (found on the 300 Ma
     close framing, present in the renders before this round, and surviving
     ?plainsK=0, ?nodrain=1 and ?erg=0). Its purpose -- ranges that read as
     shortened, not bumpy -- is what the erosion relief now does with
     landforms, in the same band; two systems there is README 7.4. ?ero=0
     brings it back with everything else. */
  if(z>=wl && uTect>0.5 && gShort>0.30 && uEroK.x<=0.0){
    /* GATE RECALIBRATED TO THE FIELD'S ACTUAL RANGE (2026-08-03). This demanded
       gShort above 0.30 before it compressed anything, and the field never went
       there: measured, the HIMALAYA read 0.365 and the ANDES 0.055, so the
       smoothstep returned ~0 and the anisotropy that makes a range read as
       combed had never once run in a real orogen. That is why our mountains
       looked like extruded prisms. The field now carries a topographic fabric
       as well as a strain one (build_tectonic.topo_fabric), so orogens read
       0.33 to 0.54 while open ocean stays at 0.08 and the Amazon plain at 0.02
       -- and the gate is set to separate exactly those. */
    /* STRENGTH 1.45, NOT 2.2, and the number could only be chosen once the
       fabric actually arrived. Every constant here was set while gFold was the
       zero vector, so none of them had ever been seen: at 2.2 the Himalaya came
       back combed like brushed metal, which is too much anisotropy for rock. */
    /* ...AND NOT UNDER THE ATLAS (WP-10 round 3). Where the belt gate is open
       the along-strike band belongs to the eroded ridges; the compressed
       noise under them is a second system texturing the same surface (README
       7.4), and the review measured it as streaks that add no organisation.
       det is already scaled by 1 - 0.6 gate for the atlas, but the 40% that
       remained was still combed along strike, which is why halving the atlas
       amplitude on a plateau interior left its corduroy measurably unchanged
       (Tibet, band 3-8 px sigma 8.12 -> 8.32). The compression fades with the
       gate; with the atlas off (?noatlas=1, or no _q) it is exactly as it was. */
    float ga=uAtlasOn>0.5?atlasGate(z):0.0;
    float S=1.0+1.45*smoothstep(0.15,0.45,gShort)*(1.0-ga);
    dF=d-gFold*(dot(d,gFold)*(1.0-1.0/S));
  }
  float n=detail3(dF*260.0,rugw), n2=detail3(dF*70.0+13.7,rugw);
  if(z<wl){
    // The seafloor is not a flat sheet: give it its own gentle relief so
    // shelves, ridge flanks and the abyssal plain read as different terrain.
    // Muted on the shelf, a little bolder out on the plain. Deliberately
    // small in amplitude so it never approaches sea level and flips to land.
    float shelf=smoothstep(-500.0,-40.0,z);       // ->1 on the shelf
    /* ...but NOT out on the abyssal plain, where the ocean-structure system
       already supplies the relief and what it supplies is ANISOTROPIC:
       ridge-parallel fault fabric carried outward on the plate. Isotropic
       blobs added underneath that do not add detail, they cancel the grain.
       The 24 km octave was the worst of it -- laying a mottle straight across
       the combing, in the ELEVATION, where it drives the primary normal and so
       beats a fabric that only perturbs the normal afterwards. That is why
       round after round of fabric tuning kept coming back "a bit mottled": two
       systems were texturing the same surface and the wrong one was winning.
       Fade the fine octave out with depth and keep the long one, which reads as
       basin-scale swell rather than as texture. */
    /* ...and the fade was keyed to the WRONG VARIABLE. It ran on depth, coming
       in over 1800-3400 m, so on ridge flanks, rises and upper slopes -- 15% of
       the sea floor, and the most conspicuous 15% -- the 24 km octave stood at
       nearly full strength. At +-72 m over a 24 km cell, differenced across the
       35 km sampling baseline and rendered at the 59x vertical exaggeration
       this normal implies, that is +-26 degree facets on a 4-pixel checker: the
       granular black stipple that covered every rise at globe zoom, and which
       survived removing the seamounts, raising the WebP quality and widening
       the dequantisation window, because none of those was what made it.

       The reason to fade was never depth. It is that below the shelf break the
       ocean-structure system OWNS the 5-30 km band, anisotropically, and two
       systems in one band is the same mistake at a different depth. So fade on
       the shelf break itself. What remains is the 91 km octave, which is
       basin-scale swell and does not compete with anything. */
    float owned=smoothstep(-300.0,-1200.0,z);      // 1 below the shelf break
    /* ...and the SLOPE is nobody's texture band (fidelity round iter 5). The
       n2 generator's fine octaves, standing at ~75 m on the upper slope and
       differenced at this normal's 59x vertical exaggeration, drew a bright
       ridged lace over every continental margin -- the crackle band the
       Google references show as smooth-swelled slope. Fade n2 by the local
       slope itself: plains keep their basin-scale swell, slopes go quiet. */
    float slopeq=1.0-smoothstep(0.16,0.52,rug)*0.88;
    float sdet=(n*150.0*(1.0-0.94*owned) + n2*95.0*(1.0-0.35*owned)*slopeq)
               *(1.0-shelf*0.7)*uDetail;
    /* AND IT MAY NOT LIFT THE SEA FLOOR INTO LAND. On a shelf at -20 m this
       term is worth tens of metres, so it was flipping scattered cells to land
       and speckling every shallow margin with dark specks -- the stipple
       visible around the coasts. The land branch already refuses to carve new
       water; this is the same guarantee in the other direction, and between
       them no coastline anywhere can move because of procedural detail. */
    return z + min(sdet, -z*0.85);
  }
  /* AMPLITUDE BY SUBSTRATE, NOT BY ELEVATION (H7). This used to end in
     clamp(z/900, 0.15, 1) -- and with rug near zero on a plain, both
     multipliers collapsed together and gave a 150 m coastal plain +/-32 m of
     relief against a mountain's +/-447. A factor of fourteen, and a 0.13%
     gradient across a 24.5 km cell, which is why every lowland in the app read
     as smooth wash however far you zoomed in.

     Elevation was standing in for terrain TYPE, and the app already ships the
     real thing: the substrate channel of the surface-process field, 0 for a
     soft sediment basin and 1 for hard shield or orogen. A floodplain and a
     shield at the same height are now different, which is the distinction that
     was actually wanted.

     The old clamp was also doing a second job -- keeping relief away from the
     waterline so the coastline does not churn -- and that job is real, so it
     is kept explicitly and honestly, as a taper over the first 120 m rather
     than a ramp that runs all the way to 900. The max() below then guarantees
     the detail can never carve new water: no coastline can move because of
     this term, at any amplitude. */
  /* The taper runs to 260 m, not 120. At 120 the amplitude was already most of
     the way up while the ground was still only a hundred metres above the sea,
     and detail of +/-100 m on ground that low speckles the shoreline into
     scattered specks and tide-pools -- trading the blur complaint for a
     grubbier one. 260 m keeps the coastal fringe calm and still gives an
     interior lowland far more relief than the old clamp ever did: at 500 m
     this reaches 0.73 where the old z/900 ramp gave 0.55, and at 1.5 km it is
     unrestricted where the old one was still climbing. */
  float shore=smoothstep(0.0,260.0,z);
  float amp=mix(0.55,1.15,gHard)*shore*(0.75+0.55*clamp(z/2500.0,0.0,1.0));
  float det=(n*250.0+n2*130.0)*(1.0+rug*1.5)*uDetail*amp;
  /* RIDGE AND VALLEY FROM THE ATLAS, IN THE HEIGHT (B3). Zero-mean relief in
     proportion to the belt gate, so snow lines, bare rock, treelines and the
     coast all see the ridges; the fine octaves above fade out where the atlas
     takes over, so two systems never texture one surface (README 7.4). */
  if(uAtlasOn>0.5){
    float g=atlasGate(z);
    if(g>0.005){
      vec3 ar=atlasRelief();
      float eH=basinEnv(z,rug)*reliefEnv(z,rug)*uAtlasK.z;
      det=det*(1.0-0.6*g) + ar.x*520.0*g*(0.55+0.45*clamp(z/3000.0,0.0,1.0))*eH;
    }
  }
  return z + max(det, -z*0.85);
}
// interpolate the two keyframes, then add procedural micro-relief so the
// upsampled field doesn't read as soft
float elevAt(vec2 uv, float rug){
  return elevDetail(baseElev(uv), matDir(dirFromUv(uv)), rug);
}
/* ================== THE WATERLINE (3.20) ==================

   WHAT WAS WRONG. Land or sea was the sign of the elevation field, and on
   every low coast of the Phanerozoic that field's zero contour is a staircase.
   Measured on the shipped fields: the source draws its coastal lowlands at
   exactly 0 m, so the keyframes carry a TERRACE of code 128 (+0.12 m) tens of
   km wide (80,895 texels at 0 Ma, 25,189 at 100 Ma, 19,231 at 300 Ma; the
   Carolinas' is 40-100 km), and between a texel at +0.12 m and a neighbour at
   -10 m the bilinear field crosses zero a hundredth of the way along: the
   waterline ran through the CENTRES of the outermost terrace texels, a
   polyline with the land mask's own one- and two-texel steps. 3.17 hid them
   under a noise times the REGIONAL slope added to the height, which flooded
   the terrace wherever the noise was negative -- 12 cm of freeboard under
   metres of shift: the torn fringe of pools and islets every low coast wore
   (the slope is of a 62 km stencil; the shore itself is flat, 7.63).

   WHAT WAS TRIED IN THE SHADER, AND WHY IT IS NOT HERE. Averaging heights over
   a texel (+0.12 against -10 is a minimum filter: it eroded the terrace by the
   tap pattern's own square, and deleted the Cyclades). A B-spline of the land
   indicator over nine texels (symmetric, smooth -- and a kernel one texel
   wide cannot round a two-texel stair; one wide enough is fifty reads a
   pixel). Each left the stairs; the decision field drawn as colour
   (?shdbg=1) showed the indicator deciding and the stairs in the mask itself.

   WHAT THIS IS. The coast as a baked signed distance (build/coast_edge.py,
   the green of the lake field): km to a coastline smoothed over ~15 km on
   the ground, with islands, straits, inlets and necks protected. Near that
   coast the distance decides the side -- a smooth curve at any zoom, the two
   keyframes' distances blended so the shore slides between them; further
   than ~10 km from it, and wherever the bake protected a feature (its
   distance is multiplied up there, so the trust band closes), the elevation
   field decides, as it always did. Both are read at a point moved sideways by
   a coherent few km: a warp of a smooth function cannot open a pool or raise
   an islet -- it bends the coast the field has -- and its size no longer
   leans on a slope estimate. Hard, steep ground gets the larger displacement
   and the finer octaves (a rocky coast is crenulate), soft flat ground the
   smaller (waves straighten a sandy shore into long arcs). Keyed to the
   material coordinate, so the headlands ride the rock.

   The pixel only: the shading keeps the base field's slope. gmC is the
   regional slope in m per km, z0 the base height the detail in z rides on. */
float gShoreSd=1000.0, gShoreTr=0.0;   // the coast distance here (km, + on land; 1000 outside the coastal zone, 0 with no field) and how far it is trusted
/* A COAST IS ROUGH AT EVERY LENGTH (3.36). The baked line is smooth over ~15 km
   and all that bent it finer was a warp of a few hundred metres, so from 1.2 to
   2 a shore of any age was one pen stroke. This is the classical coastline: the
   level set of the distance plus a noise with as much slope at 25 km as at 1.
   Three things make it a coast and not a cloud's edge.
     THE ROCK. Hard steep ground is crenulate at all lengths. Soft flat ground is
     drawn straight by the waves below 20 km, and keeps the long bends.
     THE SHAPE. Water comes in by valleys, so a rocky shore's inlets are narrow
     and branch and its headlands are broad (the noise folded downward); a sandy
     one is the other way round, long hollow bays strung between points (folded
     upward).
     THE BARS. Off a low soft shore the swell builds a barrier island a few km
     out, broken by inlets, with a lagoon behind.
   It rides the crust, so it holds still while the sea and the clock move, and
   an octave goes before the pixel would turn it to dust. km, + is land. */
float gPxC=10.0, gCape=0.0, gBar=0.0, gKind=0.5;
float shoreRough(vec3 m, float sd, float rk, float gm, float crO){
  gCape=0.0; gBar=0.0;
  if(abs(sd)>30.0) return 0.0;
  const mat3 TR=mat3(0.0,-0.8,-0.6, 0.8,0.36,-0.48, 0.6,-0.48,0.64);
  float kind=smoothstep(0.15,0.75,rk*0.9+(seamNoise(m,19.0,63.0)-0.5)*1.6);      // 0 sand, 1 rock
  gKind=kind;
  float lush=mix(0.70,1.0,smoothstep(0.35,0.65,seamNoise(m,41.0,29.0)));        // some stretches are plainer than others
  float f=0.0, L=54.0; vec3 p=TR*m*(12742.0/54.0)+7.7;
  for(int i=0;i<6;i++){
    float on=1.0-smoothstep(0.22,0.45,gPxC/L);
    if(on<=0.0) break;
    float n=vnoise3(p)-0.5, fold=(0.17-abs(n))*1.9;
    float amp=L*lush*(i<1 ? mix(0.55,0.95,kind)*crO : i<2 ? mix(0.45,1.10,kind)*crO : mix(0.30,0.95,kind)*mix(0.45,1.0,crO));
    f+=amp*on*mix(mix(n,fold,0.75), mix(n,-fold,0.55), smoothstep(0.25,0.6,kind));
    p=TR*p*2.13+3.1; L/=2.13;
  }
  gCape=f;
  float s=sd+f;
  /* the bars: only where a pixel can hold one */
  float bw=1.0-smoothstep(0.45,1.5,gPxC);
  if(bw>0.0 && crO>0.0 && kind<0.60 && s<-0.3 && sd>-16.0){
    float off=4.0+5.0*seamNoise(m,88.0,51.0), here=smoothstep(0.40,0.54,seamNoise(m,33.0,91.0))*smoothstep(0.60,0.30,kind)*smoothstep(5.0,2.0,gm);
    float gap=smoothstep(0.34,0.44,vnoise3(m*560.0+19.0)), w=(0.35+1.1*vnoise3(m*300.0+5.0))*here*gap*bw;
    float b=w-abs(sd+0.35*f+off+1.2*(vnoise3(m*900.0+3.0)-0.5));
    if(w>0.05 && b>s){ gBar=smoothstep(0.0,0.3,b); s=max(s,b); }
  }
  /* ISLETS (3.45). A hard coast that the sea has drowned stands as a crowd of islands off the mainland, large ones near it and
     rocks farther out (western Japan, Dalmatia, the coast of Maine). In stretches, where the rock allows. */
  if(crO>0.0 && kind>0.42 && s<-0.25 && sd>-25.0){
    float arch=smoothstep(0.50,0.63,seamNoise(m,31.0,7.0))*smoothstep(0.42,0.72,kind)*crO, far=clamp(-sd/25.0,0.0,1.0), Li=17.0, e=-9.0; vec3 pi=TR*m*(6371.0/17.0)+41.3;
    if(arch>0.01) for(int i=0;i<3;i++){
      if(gPxC>Li*0.22) break;
      vec3 pj=pi+0.9*vec3(vnoise3(pi*1.9+3.0),vnoise3(pi*1.9+23.0),vnoise3(pi*1.9+43.0));          // bent, or each would be an egg
      e=max(e,(vnoise3(pj)-mix(0.64,0.83,far)-0.22*(1.0-arch))*Li*1.25); pi=TR*pi*2.2+5.1; Li/=2.2;
    }
    e=mix(-6.0,e,smoothstep(-25.0,-15.0,sd));      // the tallest islets sink before the search ends, or they stood cut off along one line (3.54)
    s=max(s,mix(s,e,smoothstep(-6.0,-1.5,e)));      // only where there is an islet: the distance to the coast stays what it was between them
  }
  return s-sd;
}
/* THE MOUTHS (3.36). Where a river comes out, the shore is its work: a rocky
   coast is flooded up the valley as an estuary, a funnel from the sea; a soft
   one is built out as a delta, a fan with the channel through it. km added. */
float mouthKm(vec3 m, float s, float sd, vec2 rv, float soft){
  if(rv.x>27.0 || rv.y<0.25 || sd>24.0 || sd<-22.0) return 0.0;
  float inl=max(sd,0.0), out_=max(-sd,0.0), big=rv.y, n1=vnoise3(m*1500.0+2.0), n2=vnoise3(m*640.0+8.0);
  float fun=(0.5+1.7*big)*(0.55+0.9*n2)*exp(-inl/(4.0+5.0*big))*(1.0-smoothstep(1.0,3.0,gPxC/max(big,0.3)));
  float e=min(s, rv.x-fun)-s;
  float R=(3.0+6.5*big)*(0.45+0.70*n2+0.55*n1), d=length(vec2(rv.x,out_*0.85));
  float t=max(s, R-d); t=min(t, max(rv.x-0.35*fun, s-3.0));
  return mix(e, t-s, soft);
}
float shoreZ(vec3 sd3, float z, float z0, float gmC){
  float rkC=mix(0.35,1.0,gHard)*mix(0.55,1.0,smoothstep(1.5,12.0,gmC));
  vec3 mcC=matDir(sd3);
  /* THE LONG BENDS, a warp: capes and gulfs of 100 and 50 km on the old coasts
     (3.33), which the baked line, smooth over 15 km, cannot have. Today's is
     surveyed and takes only what is finer than the survey. */
  float crO=clamp((uCoast.y-1.5)/4.5,0.0,1.0);
  vec3 wvC=(vec3(vnoise3(mcC*150.0), vnoise3(mcC*150.0+vec3(31.7,5.2,11.3)), vnoise3(mcC*150.0+vec3(7.9,23.1,3.3)))-0.5)*mix(1.5,26.0,crO)*rkC;
  if(crO>0.0) wvC+=(vec3(seamNoise(mcC,60.0,3.0), seamNoise(mcC,60.0,33.0), seamNoise(mcC,60.0,73.0))-0.5)*118.0*crO*mix(0.60,1.0,rkC);
  wvC*=uCoast.x*(1.0/6371.0);
  vec2 uvp=uvFromDir(normalize(sd3+wvC-sd3*dot(wvC,sd3)));
  vec4 ca=texture2D(waterA,wA(uvp)), cb=texture2D(waterB,wB(uvp));
  /* 0 is "no field" and 255 the dry-basin flag; a keyframe without the field
     hands the whole weight to the other, and with neither the heights decide. */
  float okA=step(0.002,ca.g)*step(ca.g,0.984), okB=step(0.002,cb.g)*step(cb.g,0.984);
  float wa=okA*(1.0-mixf)+okA*(1.0-okB)*mixf, wb=okB*mixf+okB*(1.0-okA)*(1.0-mixf);
  float sdk=0.0, trC=0.0;
  if(wa+wb>1e-4){
    sdk=((wa*ca.g+wb*cb.g)/(wa+wb)*255.0-126.0)*(32.0/124.0);
    float sd0=sdk; sdk+=shoreRough(mcC,sd0,rkC,gmC,crO)*uCoast.x;
    if(crO>0.0 && abs(sd0)<24.0){
      float so=smoothstep(0.62,0.40,gKind)*smoothstep(0.35,0.55,seamNoise(mcC,37.0,17.0)), e=0.0;
      if(mixf<0.995) e+=(1.0-mixf)*mouthKm(mcC,sdk,sd0,rivAt(surfA,wA(uvFromDir(sd3))),so);
      if(mixf>0.005) e+=mixf*mouthKm(mcC,sdk,sd0,rivAt(surfB,wB(uvFromDir(sd3))),so);
      sdk+=e*crO*uCoast.x;
    }
    trC=1.0-smoothstep(8.0,14.0,min(abs(sd0),abs(sdk)+4.0));
  }
  /* Where the bake kept a small island or a strait as the map has it, the map's
     own 20 km cells are its corners: those are bent at the cells' own size. */
  float tC0=baseElev(uvp);
  if(trC<0.98 || (sdk<0.0 && tC0>wl-90.0)){
    vec3 wc=((vec3(vnoise3(mcC*560.0+3.0), vnoise3(mcC*560.0+43.0), vnoise3(mcC*560.0+83.0))-0.5)*21.0
            +(vec3(vnoise3(mcC*1370.0+7.0), vnoise3(mcC*1370.0+47.0), vnoise3(mcC*1370.0+87.0))-0.5)*11.0*(1.0-smoothstep(2.0,5.0,gPxC))
            +(vec3(vnoise3(mcC*3300.0+7.0), vnoise3(mcC*3300.0+47.0), vnoise3(mcC*3300.0+87.0))-0.5)*5.0*(1.0-smoothstep(0.8,2.0,gPxC)))*mix(0.45,1.0,crO)*uCoast.x/6371.0+wvC;
    vec2 uw=uvFromDir(normalize(sd3+wc-sd3*dot(wc,sd3)));
    tC0=mix(0.25*(baseElev(uw+uTexel*vec2(0.8,0.3))+baseElev(uw-uTexel*vec2(0.8,0.3))+baseElev(uw+uTexel*vec2(-0.3,0.8))+baseElev(uw-uTexel*vec2(-0.3,0.8))), tC0, sdk<0.0 ? 0.0 : smoothstep(0.80,0.98,trC));
  }
  /* STRIPS INTO ISLANDS (3.36). Where the heights keep land that the coast line
     puts at sea, the map's cells left it as an unbroken ribbon at one distance
     from the shore, or as a row of beads. Narrow land out there is broken the way
     tides and sills break it: gaps every 40-120 km, each island widest where the
     ground stands highest, and scraps a metre or two high go under. */
  if(crO>0.0 && sdk<0.0 && tC0>wl-6.0){
    vec2 r1=uTexel*vec2(1.45,0.55), r2=uTexel*vec2(-0.55,1.45);
    float wide=0.25*(step(wl,baseElev(uvp+r1))+step(wl,baseElev(uvp-r1))+step(wl,baseElev(uvp+r2))+step(wl,baseElev(uvp-r2)));
    float slim=(1.0-smoothstep(0.55,0.95,wide))*smoothstep(-2.0,-7.0,sdk)*crO;
    float gp=smoothstep(0.50,0.66,seamNoise(mcC,105.0,71.0)*0.55+seamNoise(mcC,210.0,17.0)*0.45), nw=vnoise3(mcC*430.0+27.0)*0.6+vnoise3(mcC*1150.0+9.0)*0.4;
    tC0-=slim*uCoast.x*(1.6+3.5*nw+(6.0+1.6*max(tC0-wl,0.0))*max(gp,smoothstep(0.52,0.74,nw)*0.75));
  }
  /* A pool of a few cells just under zero, cut off from the sea, is not in
     the field (coast_edge.py, 3.33): there the distance is right, however far. */
  if(sdk>0.0 && tC0<wl) trC=max(trC, smoothstep(-170.0,-90.0,tC0-wl));
  /* Blended as SIDES, both in -1..1: blended as metres, a neighbour at -10 m
     outvotes a distance of a few km at any weight under 0.9. Then in metres,
     so everything downstream reads it as ground: six metres of rise or of
     water over the first 8 km, the field's own height beyond. */
  float Dc=6.0*mix(clamp((tC0-wl)/40.0,-1.0,1.0), clamp(sdk/8.0,-1.0,1.0), trC);
  float zsm=wl+(Dc>=0.0 ? max(Dc, tC0-wl) : min(Dc, tC0-wl));
  gShoreSd=sdk; gShoreTr=trC;
  /* The detail the pixel already carries rides on it, held to the same
     promise as everywhere else: it may not change which side this is. */
  float dtlC=z-z0;
  float znC=zsm>=wl ? zsm+max(dtlC,-0.85*(zsm-wl)) : zsm+min(dtlC,0.85*(wl-zsm));
  float kwC=1.0-smoothstep(90.0,220.0,min(abs(z-wl),abs(znC-wl)));
  return mix(z,znC,kwC);
}
/* ============== THE EROSION RELIEF (the mountain round, 2026-09) ==============

   WHAT WAS WRONG. The Palaeozoic and Precambrian ranges read as symmetric
   triangular prisms and the future's collision belts as smooth clumps, and the
   fields say why: inside mountain belts the relief finer than ~60-90 km -- the
   band a range is made of: transverse valleys, spurs, peaks and saddles --
   measures a local rms of ~84 m at 1 km and ~176 m at 2.2 km of regional
   elevation in the present-day PaleoDEM, 16-44 m at 300-400 Ma, 11 m in the
   generated Precambrian and ~23 m everywhere on the +250 Myr belts. Scotese
   drew the older belts as smooth envelopes and the future's are gaussians of a
   contact indicator, so both carry the belt and none of its dissection; the
   hillshade then lit each smooth envelope as two faces and a crest.

   WHY PER PIXEL, AND WHY THIS AND NOT ITERATIONS 51-77. That band cannot come
   from the field (the stencil differencing it is blind at 47 km, iteration
   62) and must reach the normal directly -- and orienting NOISE along a slope,
   by stretching, line-integral convolution, ribs or a baked atlas, was
   measured five ways and closed (iterations 76-77, WP-10 review): streaks, not
   landforms. What erosion makes is a BRANCHING network, and the construction
   that produces one per pixel is the erosion filter (Clay John 2018, Felix
   Westin 2023, Rune Skovbo Johansen 2026, written here from the published
   description): each octave is a field of stripes running DOWNHILL, and the
   next octave is steered by the slope of the terrain SO FAR -- base plus the
   gullies already cut -- so the finer gullies run down the walls of the
   coarser ones and join them at an angle, which is what a tributary is.
   Branching is not added; it falls out of the steering.

   WHAT STEERS IT. The first octave follows the belt's own downhill direction,
   from the base field over +/-31 km (the prisms are exactly where that is
   smooth and trustworthy -- iteration 76's objection was to the present-day
   DEM's noisy local gradient), falling back to across-strike from the baked
   fold axis on a crest line, where the slope vanishes but the strike does
   not. Transverse valleys across a linear belt are also what the record says:
   outlets from linear ranges are regularly spaced (Hovius 1996).

   WHERE AND HOW MUCH. Everything is welded to the crust through the material
   direction, so a valley rides its plate through playback instead of the
   continent sliding out from under it. The four coarse octaves (96, 48, 24,
   12 km) are scaled by the baked RELIEF DEFICIT (the blue of _f,
   relief_deficit.py): only the relief the source never drew is grown, so the
   present day and the modern-topography Cenozoic frames keep their own
   valleys. The finer octaves exist in no field at any age and are grown at
   the amplitude real mountains of this height carry in the present-day DEM,
   continued down the spectrum at half an octave's amplitude per octave (a
   k^-2 spectrum, i.e. constant slope per octave). All of it scales with how
   much relief the place has to be cut from: a tableland is barely dissected,
   a belt's flank deeply. */
/* A sin-free 2-D hash (Hoskins' hash22): cell indices reach several thousand
   at the finest octave, where fract(sin(large)) goes periodic on some GPUs. */
vec2 eroHash(vec2 p){
  vec3 p3=fract(vec3(p.xyx)*vec3(0.1031,0.1030,0.0973));
  p3+=dot(p3,p3.yzx+33.33);
  return fract((p3.xx+p3.yz)*p3.zy);
}
/* ONE PLANE OF ONE OCTAVE. p in cells, n the unit ACROSS-gully direction in
   this plane (the stripes run along the other one). Every pivot contributes a
   stripe through itself, and the stripes are summed as a PHASE VECTOR (cos,
   sin): two stripes of one direction and any two phases add to a stripe of
   that direction, so after normalising the gullies keep their depth and drift
   in phase from cell to cell -- which is what lets two of them fork or join.
   Pivots sit in the middle half of their cell and the kernel reaches 1.2
   cells, so the 3x3 neighbourhood holds every pivot that can reach this point
   (a cell two away is at least 1.25 cells off) and every point has one within
   1.06.
   EACH PIVOT HAS ITS OWN SPACING AND ITS OWN SAY. With one cycle per cell for
   all of them and equal weights, the first render drew a near-regular grating
   -- zebra stripes across every belt when lit alone (?show=13). A pivot now
   draws 0.78-1.30 cycles per cell, votes with 0.20-1.0 of a full weight and
   heads +-25 degrees off the local downhill, so neighbouring valleys differ in
   spacing, depth and course and beat against each other the way real
   transverse drainages do. */
vec3 eroPlane(vec2 p, vec2 n, float jit, float cpc){
  vec2 ip=floor(p), fp=p-ip;
  vec3 acc=vec3(0.0);
  for(int j=-1;j<=1;j++){
    for(int i=-1;i<=1;i++){
      vec2 o=vec2(float(i),float(j));
      vec2 hv=eroHash(ip+o);
      vec2 d=fp-o-(0.25+0.5*hv);
      float w=max(1.0-dot(d,d)*0.69444,0.0); w*=w*w;   // C2, zero at 1.2 cells
      vec2 hq=eroHash(ip+o+vec2(37.1,11.7));
      w*=0.20+0.80*hq.x;
      /* ...and its own heading, +-25 degrees off the local downhill: real
         transverse valleys bend and converge rather than run as the parallel
         rungs of a ladder, and the blend of slightly crossing stripes is what
         makes two of them meet. */
      float ja=(eroHash(ip+o+vec2(5.3,71.9)).x-0.5)*0.87*jit;
      vec2 nj=n*cos(ja)+vec2(-n.y,n.x)*sin(ja);
      /* (below the grid, where the pivots barely jitter, the SPACING varies
         by region instead: blocks of 4x4 cells share one, 0.8-1.25x, so a
         uniform slope is not combed at one pitch from end to end -- dissection
         density follows the rock, and the rock changes every hundred km) */
      float fr=mix(0.8+0.45*eroHash(floor((ip+o)*0.25)+vec2(91.7,13.3)).x, 1.0, jit);
      float ph=6.2831853*cpc*fr*mix(1.04, 0.78+0.52*hq.y, jit)*dot(d,nj);
      acc+=vec3(cos(ph),sin(ph),1.0)*w;
    }
  }
  return acc;
}
/* One octave on the sphere, in the three axis planes of the material
   direction, blended by a steep power of it so nearly every pixel reads one
   plane (the band where two meet is a smooth phase drift, not a seam). m is
   the material direction in cells, n3 the across-gully tangent, aw the plane
   weights. Returns the blended (cos, sin) and a confidence that fades the rare
   points where the pivots cancel -- the fork of a stripe -- flat instead of
   letting them flicker. */
vec3 eroOct(vec3 m, vec3 n3, vec3 aw, float jit, float cpc){
  vec3 a=vec3(0.0);
  if(aw.x>0.02) a+=aw.x*eroPlane(m.yz, normalize(n3.yz+vec2(1e-7,0.0)), jit, cpc);
  if(aw.y>0.02) a+=aw.y*eroPlane(m.zx, normalize(n3.zx+vec2(1e-7,0.0)), jit, cpc);
  if(aw.z>0.02) a+=aw.z*eroPlane(m.xy, normalize(n3.xy+vec2(1e-7,0.0)), jit, cpc);
  float l=length(a.xy);
  return vec3(a.xy/max(l,1e-6), smoothstep(0.04,0.22,l/max(a.z,1e-6)));
}
/* The rotation matDir applies, undone: the relief is grown in the crust's
   frame and its slope has to come back to the globe's to be lit. */
vec3 matDirInv(vec3 d){
  if(gMatAng==0.0) return d;
  float c=cos(gMatAng), sn=-sin(gMatAng);
  return d*c + cross(gMatAxis,d)*sn + gMatAxis*(dot(gMatAxis,d)*(1.0-c));
}
/* The relief itself: height in metres (x) and its SHADING slope as a world
   tangent vector (yzw; true slope in metres per metre times a gain that falls
   with scale, see below). Gw is the base field's gradient (world, m/m), Aw the
   across-strike direction (world, unit; zero where there is no fold axis), aC
   the coarse octaves' amplitude and aF the fine ones' (metres at the first,
   96 km, octave), pxKm the pixel footprint. */
vec4 eroRelief(vec3 msd, vec3 Gw, vec3 Aw, float aC, float aF, float pxKm){
  vec3 Gm=matRot(Gw), Am=matRot(Aw);
  vec3 aw=pow(abs(msd), vec3(12.0)); aw/=(aw.x+aw.y+aw.z);
  /* 96 km FIRST, THEN 48. At the zoom a globe is looked at (a pixel is ~7 km
     at zoom 2.5, measured off the camera) only the first two octaves survive
     the anti-alias fade, and one octave of parallel valleys is a zebra
     however it is shaped. What makes a real range read at that scale is not
     its valleys but its MASSIFS AND PASSES -- the crest rising and falling
     every hundred kilometres -- and the spurs off them; a 96 km octave of
     stripes running down the flanks, continuous across the crest where the
     slope flips, is exactly that: a transverse ridge is a massif where it
     crosses the divide and a transverse valley a pass. The 48 km octave,
     steered by those walls, is the transverse drainage itself -- across a
     belt 150-300 km wide the spacing of its outlets (Hovius 1996: about half
     the half-width) -- and it branches off the massifs as the first visible
     level of the tree. */
  /* THE SUB-GRID OCTAVES (12 km and finer) HAVE THEIR OWN SPECTRUM (the
     crispness round). Halving per octave is constant slope, right for the
     coarse ones the grid can hold; below the grid it left the 6 km octave at
     +-60 m in the Alps, where real relief inside a 10 km cell is +-400 -- so
     the snowline, the bare rock and the treeline followed smooth contours and
     close zoom drew colour as soft blobs. The 12 km octave now starts at 1.5x
     and each finer one keeps 0.78 of the one above (?eroB= ?eroR=; 1 and 0.5
     restore the old spectrum): 12 km 180 m, 6 km 140, 3 km 110 at full
     amplitude. The shading gain still falls as sqrt(L), so a finer octave's
     steeper walls are lit about as strongly as a coarser one's. */
  float h=0.0, L=96.0, amp=1.0, mask=1.0, ampF=0.125*uEroK2.x;
  vec3 gr=vec3(0.0), gi=vec3(0.0);
  for(int k=0;k<8;k++){
    /* A gully narrower than about three pixels is not drawn: it would alias,
       and the sheets (a texel is 9.8 km) carry the 96, 48 and 24 km octaves. */
    /* (?eroFa= ?eroFb= move the ramp. pxKm is fwidth-based, 1.4-2x a pixel,
       so 2.2-4.5 wants 6-9 real pixels a wavelength and the 3 km octave never
       draws even at the closest zoom. 1.8-3.6 draws it, and was measured: a
       finer grain on each valley wall, and +3.5 ms a frame at zoom 1.35 at
       2560x1440 on the M5 Ultra (14.7 -> 18.3, median of three) -- not bought.) */
    float fade=smoothstep(uEroK2.z,uEroK2.w,L/pxKm);
    if(fade<0.01) break;
    /* THE COARSE OCTAVES ARE 96, 48 AND 24 km, AND 12 km IS ALWAYS DRAWN (the
       second pass). The baked relief (relief.py) now carries the belt's form
       down to the 10 km grid, so where the deficit is zero -- every baked belt,
       and every real one -- only octaves the grid cannot hold are grown: the
       12 km octave is below its Nyquist (two texels are 20 km) and gives the
       baked valleys their crisp walls instead of a bilinear smear. */
    float a=k<3 ? aC*amp : aF*ampF;
    /* THE STRUCTURE IS NOT THE DEPTH. How deep a coarse valley is DRAWN is the
       deficit's decision; how strongly it ORGANISES the gullies below it is
       not -- a tributary runs down its valley's wall whether or not the source
       also drew that valley. Steering by the drawn depth alone left the fine
       octaves steered by the flank everywhere the deficit was partial, and
       the whole belt came out combed in one direction (?show=13). So the
       coarse octaves steer at no less than 0.6 of the fine octaves' scale. */
    /* ...and where the baked or real field carries the valleys, it is their
       walls that steer (Gw is the field's own gradient), so a coarse octave
       steers only as much as it is drawn: a synthetic 48 km valley network
       steering the gullies across a baked one would draw two drainages at once. */
    float aS=k<3 ? aC*amp : aF*ampF;
    if(max(a,aS)*fade>0.5){
      /* Steer by the slope of the terrain cut so far (the branching), plus a
         whisper across strike that only matters where that slope vanishes --
         a crest line -- and whose sign follows the slope's, because a stripe
         read against -n is the same stripe. */
      vec3 S=Gm+gi;
      S+=Am*(dot(Am,S)>=0.0 ? 0.004 : -0.004);
      vec3 t=S-msd*dot(S,msd);
      t=t/max(length(t),1e-9);
      vec3 n=cross(msd,t);
      /* BELOW THE GRID A GULLY RUNS THE LENGTH OF ITS WALL. The spacing and
         heading jitter that keeps the 96 and 48 km octaves from reading as a
         grating at globe zoom broke a 12 km gully after about one wavelength
         at close zoom -- the dashes of the herringbone. Real first-order
         valleys run crest to floor, many wavelengths, and bend with the
         slope that steers them; so below 12 km the jitter is uEroK3.z of it.
         The jitter was not what broke them, though (measured: ?eroJ=0.35 left
         the dashes as they were). Each pivot draws its stripe through itself
         and the strongest pivot changes every cell, so at one cycle a cell
         the phase jumps once a wavelength along any gully. Below 12 km the
         cells are uEroK3.w wavelengths across, at as many cycles each: the
         same nine pivots a pixel, and gullies that many wavelengths long. */
      float jit=k>=3 ? uEroK3.z : 1.0;
      float cpc=k>=3 ? uEroK3.w : 1.0;
      vec3 e=eroOct(msd*(6371.0/(L*cpc))+vec3(float(k)*7.31,float(k)*3.17,float(k)*5.53), n, aw, jit, cpc);
      /* PLANAR WALLS, NOT A SINE. A valley cut into rock is a V with straight
         sides and a sharp crest between two of them; a sine has neither, and
         lit alone it reads as corrugated sheet. asin(k cos) is a triangle wave
         with its corners rounded by k: the crests sharp (0.985), the floors a
         little rounder (0.93) where the debris sits. Its slope is flat along
         the wall, so each wall takes one tone under the sun, which is how a
         dissected flank looks in shaded relief. */
      float kr=e.x>0.0 ? 0.985 : 0.93;
      float q=clamp(kr*e.x,-0.9999,0.9999);
      float tri=0.63662*asin(q);                       // 2/pi: +-1 at crest and floor
      float dtri=-0.63662*kr*e.y/sqrt(1.0-q*q);        // d tri / d phase
      float ae=a*fade*mask*e.z;
      float kk=6.2831853/(L*1000.0);                   // phase per metre across the gullies
      h+=ae*tri;
      /* THE SLOPE IS SHADED AT A GAIN THAT FALLS WITH SCALE, not at one
         exaggeration. The base field lights its 50-150 km forms at ~156x, and
         a valley 48 km across has to be lit near that or the flank it is cut
         into out-votes it (measured: at a flat gain of 20 the 300 Ma frame
         moved by 0.72/255). But every octave here carries the same slope, so
         one high gain would stack seven saturated octaves into black-and-white
         static: a shaded relief map exaggerates less the finer it looks. The
         gain goes as the square root of the wavelength, 1 at 96 km. */
      /* THE SUB-GRID OCTAVES ARE LIT ON A FALLING SPECTRUM (the herringbone
         round, 3.16). Their HEIGHT keeps 0.78 per octave -- the snowline, the
         bare rock and the treeline need the relief -- but lit at the same
         ratio each finer octave's walls are 1.56x steeper, and with the gain
         falling only as sqrt(L) the finest octave drawn out-shaded all the
         rest: short hard dashes, each run straight down the wall of the one
         above -- a herringbone on every Himalayan flank at close zoom
         (?show=13). Real shaded relief is led by its main valleys, the finer
         dissection a texture on their walls: below 12 km each octave is lit
         at uEroK3.x of the one above. */
      float shK=k>3 ? pow(uEroK3.x, float(k-3)) : 1.0;
      gr+=(ae*dtri*kk*sqrt(L*(1.0/96.0))*shK)*n;
      /* The STEERING slope is this wall's own, which the triangle already makes
         flat across the wall (Johansen's straight gullies): a wall steers the
         next octave straight down it all the way across, instead of fading to
         nothing mid-wall and letting the finer gullies curl along the coarse
         one. Weighted 1.8: a wall is steeper than the flank it is cut into,
         and it is the wall a tributary follows, so the coarse valleys must
         out-vote the flank in the steering or nothing branches. */
      /* (Below 12 km the walls steer at uEroK3.y instead: at 1.8 a tributary
         ran straight down its valley's wall and met it square -- the other
         half of the herringbone. With the flank's own fall counting for more,
         it slants downstream and joins at the acute angle real drainage does.) */
      gi+=((k>=3 ? uEroK3.y : 1.8)*aS*mask*kk*dtri)*n;
      /* The next octave lives mostly on this one's walls: a ridge crest and a
         valley floor are where tributaries end, not where they run. Weighted
         by how much this octave actually cut here, so an octave the deficit
         switched off does not confine the ones below it. */
      float rel=clamp(aS/max(aF*(k<3 ? amp : ampF),1.0),0.0,1.0);
      mask*=mix(1.0, smoothstep(0.0,0.55,abs(e.y)), 0.60*rel);
    }
    L*=0.5; amp*=0.5;
    if(k>=3) ampF*=uEroK2.y;
  }
  return vec4(h, matDirInv(gr));
}
/* ============== DROWNED VALLEYS: FJORDS AND RIAS (3.22) ==============

   WHAT WAS MISSING. A rugged coast was the smoothed coast bent by a few km:
   Norway, Patagonia and British Columbia drew as clean curves at every zoom,
   because a fjord is 2-6 km wide on a ~10 km grid and the relief grown per
   pixel is barred from going below sea level (eroRelief, elevDetail). That bar
   stays -- lakes, marsh and the biomes lean on it, and it is what keeps noise
   from opening pools. This is not noise crossing zero: it is a valley NETWORK
   with a sea level in it, so its water always reaches the sea.

   THE FORM. Trunk valleys run down the coast's own regional slope, one stripe
   octave of the erosion filter (eroOct: spacing, course and depth vary from
   valley to valley, welded to the crust). Each is water from the coast inland
   to its own REACH, tapering to a head. Arms leave a trunk at an acute angle,
   on both sides, and die within a few km of it. On a glaciated coast a second
   family runs ALONG the shore behind the outermost land -- the sounds that
   make an inside passage and cut the headlands into islands. Every arm and
   every sound crosses a trunk, and every trunk crosses the coast.

   WHERE. Where the baked guide says relief stands behind the shore. Fjords: in
   an age with ice sheets, where the
   sea-level climate is cold enough for its glaciers to have reached the sea
   at the last maximum (today: Norway, Greenland, Labrador, British Columbia,
   Patagonia, Fiordland -- and nowhere in the Cretaceous). Rias: a river
   valley on a hilly coast flooded by the rise that follows a glacial, so
   strongest in the same ages and faint in a greenhouse; wide at the mouth,
   short, winding.

   WHAT IT DOES NOT TOUCH. Drawn as water over finished ground, like a lake:
   the elevation, the coast distance, the climate and the biomes are as they
   were. It fades out before a pixel reaches ~7 km, so the baked world sheets
   (9.8 km a texel) do not carry it and do not need a re-bake. */
/* The guide (build/drown_guide.py, the alpha of the lake field): F = G(1-d/90km),
   d the km to the sea and G how much relief stands behind this coast. How much
   further a drowned valley may run here; 0 where the last of them ends, and
   everywhere in a file without the channel (which decodes as alpha 1). */
const float DROWN_KM=90.0, DROWN_MAX=1.27778;   // drown_guide.REACH_KM, F_MAX
float drownF(vec3 p){
  vec2 q=uvFromDir(p);
  return (1.0-mix(texture2D(waterA,wA(q)).a, texture2D(waterB,wB(q)).a, mixf))*(255.0/195.0)*DROWN_MAX;
}
/* The moisture solve advects along rows of constant latitude, which leaves
   faint row-to-row streaks in the rainfall field — and those streaks were
   showing up as straight horizontal bands of vegetation. Blur across latitude
   when sampling (the atmosphere mixes meridionally anyway) and warp the lookup
   slightly so biome edges wander. */
float rainTap(sampler2D t, vec2 uv, float dvs){
  /* THE BLUR IS AN UNMASKED AVERAGE, and rainfall is zero over the sea, so on
     land smaller than the kernel it averages the island with the ocean around
     it. dv is 2 texels of a 768-row field, so this reaches +-0.94 degrees of
     latitude; Maui is 0.4 degrees tall, which leaves it the centre weight of
     0.36 and nothing else. Its field says 0.471 and the shader read 0.17, so it
     drew desert -- the identical fault this round fixed in the solve's own
     anti-banding smooth, one stage further downstream.
     The caller scales dv by how much land is actually nearby: at zero the five
     taps collapse to one point and the weights already sum to 1. */
  float dv=(1.0/384.0)*dvs;
  return texture2D(t,uv).r*0.36
       + (texture2D(t,uv+vec2(0.0,dv)).r + texture2D(t,uv-vec2(0.0,dv)).r)*0.21
       + (texture2D(t,uv+vec2(0.0,2.0*dv)).r + texture2D(t,uv-vec2(0.0,2.0*dv)).r)*0.11;
}
/* The damp parameter scales the warp by how continental the pixel is, and it exists because
   the warp was moving the sample off small islands entirely. At full strength
   the displacement reaches 0.0355 in uv -- 12.8 degrees of longitude, 6.4 of
   latitude -- which is a perturbation on Siberia and a teleport on Cuba, which
   is 1.4 degrees tall. Measured before this: the shader read h = 0.000 at Cuba
   and 0.008 at Florida where the field stores 0.383 and 0.477, so both drew as
   desert on wet ground.
   The caller passes fetch (share of the air's path over land: 0.42-0.44 on
   maritime margins, 0.99-1.00 in continental interiors), which is exactly the
   quantity that separates the two cases. A floor keeps a tenth of the wander
   everywhere so no edge goes ruler-straight -- iteration 43's fix stands. */
float rainAt(vec2 uv, float damp, float blur){
  vec3 wd=dirFromUv(uv);
  vec2 warp=(vec2(fbm3(wd*1.7+7.7)-0.5, fbm3(wd*1.9+19.1)-0.5)*0.055
             + vec2(fbm3(wd*5.1+3.3)-0.5, fbm3(wd*5.7+27.7)-0.5)*0.016
             // and finer (3.33): the edge of a forest is bays and tongues, a hundred km and thirty
             + vec2(fbm3(wd*17.0+13.3)-0.5, fbm3(wd*18.0+37.7)-0.5)*0.0110
             + vec2(fbm3(wd*52.0+23.3)-0.5, fbm3(wd*55.0+47.7)-0.5)*0.0042)*damp;
  vec2 q=uv+warp;
  return mix(rainTap(rainA,q,blur), rainTap(rainB,q,blur), mixf)*RF_MAX;
}

/* Water colour is mostly what the body of water does to light: clear ocean
   absorbs red within metres and returns blue from depth, so deep water is dark
   and saturated while shallow water over a bright shelf scatters back pale and
   green. Productivity pushes it greener — chlorophyll reflects green — and
   concentrates on shelves and in cold, well-mixed high latitudes, not in the
   warm subtropical gyres. uSeaTint slides the palette from an ancient, iron-
   and algae-tinted green sea (0) to the modern coccolith-clear blue (1).
   (The productivity noise is named "mott" because "patch" is a GLSL reserved
   word that silently kills the whole shader.) */
vec3 oceanColour(float z, vec3 sd, float latd){
  /* ONE HUE, BRIGHTNESS BY DEPTH. This used to interpolate between three
     different colours -- a dark teal abyss, a mid blue, a turquoise shallow --
     so the chromaticity swung with depth. Measured on the Google Earth frames,
     the reference does not do that at all: binning its ocean by luminance, from
     the 1st to the 75th percentile R/B holds at 0.37-0.41 and G/B at 0.46-0.52
     while the brightness rises by 40%. It is one colour, shaded. Only above the
     95th percentile -- genuinely shallow water, where the bottom starts showing
     through -- does the hue move, and then it moves WARMER, not greener.

     That is also the physics. Below the photic zone nothing reflects off the
     floor; all you see is the water column's own attenuation, whose spectrum
     does not depend on how far past it the bottom is. A hue ramp with depth is
     a cartographic convention, not an appearance, and adopting it is what made
     ours read cyan (R/B 0.27, G/B 0.70) against the reference's blue-violet.

     Chromaticity below is (0.372, 0.468, 1.0) -- the measured mean -- and the
     ancient-sea variant keeps the same construction with the iron-and-algae
     green mixed into the hue rather than into one end of a ramp. */
  vec3 hue = mix(vec3(0.128,0.300,0.300), vec3(0.084,0.184,0.336), uSeaTint);
  /* Brightness across the range the sea floor actually occupies. Gentle: the
     reference's whole abyss, trench floor to ridge crest, spans about 1.4x in
     luminance, and we were spending three times that. Widened once, though:
     flattened to a 1.65x span the darkest ocean came out at L=43 against the
     reference's 30, and losing the dark end costs as much legibility as the
     old banding did. 1.97x lands the extremes right while keeping the middle,
     where most of the sea floor is, nearly flat. Broad tonal variation is
     the single biggest reason ours read as patchwork -- measured, our >250 km
     spectral band carried 20-47% of the energy against the reference's 13-16%,
     and this ramp was most of it. The contrast belongs in the relief. */
  /* Zero at -5,500 m, not -6,300 (iteration 138), and the offset is taken from
     the reference rather than swept. Blue Marble's ocean luminance per 500 m of
     depth steps +0.2 from -6,000 to -5,500 and then +3.7, +7.8, +7.1, +6.7,
     +6.5, +6.1, +6.0 above it: FLAT in the deepest water, linear from -5,500 up.
     Our ramp was spending 800 m of its range on the flat part, which is both
     wasted contrast and, because the deepest water covers whole basin floors,
     the most expensive place to spend it in broad variance.

     Moving the offset is nearly free where narrowing the range is not:

         domain              depth span   broad share
         (z+6300)/4600 old         1.78          0.49
         (z+5500)/4500 this        2.23          0.50
         (z+5600)/3300             2.19          0.55
         reference                 3.22          0.48

     Same span for a sixth of the cost, because the shape now matches where the
     reference actually puts its contrast. */
  /* THE SLOPE, NARROWED (3.17). The ~10 km depth field spreads a continental
     slope a few km wide over 30-50 km, and since the ramp below saturates
     above -1000 m the whole smear drew at the brightest abyss tone: a pale
     halo round every shelf. Seaward of the break, and only where the regional
     gradient says SLOPE (a marginal plateau like the Blake, -800 m for 300
     km, is left alone), the depth the palette reads steepens toward the
     abyss with distance from the break -- most of the way by ~25 km. */
  float zc=z;
  if(gShelfE>=0.0 && gShelfK<0.0){
    float away=smoothstep(2.0,26.0,-gShelfK)*mix(smoothstep(40.0,110.0,gWide),1.0,0.75*uEpoch.w);
    zc=mix(z, min(z,-3200.0), 0.85*away*smoothstep(-150.0,-900.0,z));
  }
  float t=clamp((zc + 5500.0)/4500.0, 0.0, 1.0);
  /* The slope outside a modelled shelf took the ramp's bright top and ringed
     every flooded continent with light (3.28). */
  t*=1.0-0.64*uEpoch.z*smoothstep(-3200.0,-700.0,zc);
  /* 0.220 + 1.200, a 6.45x linear span, up from 2.29x (iteration 136).
     Widening this alone was a bad trade -- it bought depth contrast by pushing
     the >250 km variance share off the reference. Paired with dropping the age
     band above it is not a trade at all: both numbers move toward Blue Marble
     together, measured over the equatorial Atlantic at matched resolution.

         variant                     depth span    broad share
         shipped before                    1.35           0.52
         age band off                      1.38           0.40
         age off + this ramp               1.78           0.49
         reference (Blue Marble)           3.22           0.48

     Still 45% short on span, and that remainder is the sRGB curve: a 6.45x
     LINEAR ramp is only about 1.6x once encoded, so reaching 3.22 needs a
     deep end far darker than a colour this saturated can carry. Recorded, not
     chased. */
  /* CONVEX IN t, exponent 1.25 (iteration 139), and the curvature is the point.
     Band-by-band against the reference our shape error was concentrated entirely
     in the deep: at -5,250 m we drew 19.4 against its 9.3, at -4,750 26.4
     against 15.5, and from -4,500 upward we tracked it to within 20%. A linear
     ramp cannot fix that -- lowering its floor drags the whole curve down.

     Raising t to a power above 1 darkens small t and leaves large t alone, which
     is exactly the correction the bands asked for. It also LOWERS the >250 km
     variance share rather than raising it, because it moves contrast off the
     basin floors, which are vast and flat, and onto the margins and flanks,
     which are narrow. That is why the reference gets more depth span than us at
     less broad variance: its contrast is where the bathymetry changes fastest.

         curve                 depth span   broad share
         linear (before)             2.23          0.50
         t^1.25, lo 0.150            2.83          0.44
         t^2.00, lo 0.150            3.24          0.25
         reference                   3.22          0.48

     t^2 hits the span exactly and empties the broad-variance budget doing it.
     1.25 is the joint fit: combined error against the two reference numbers
     falls from 0.349 to 0.204. Exponents below 1 were tried first and made both
     numbers worse -- t^0.5 lifts the deep end rather than dropping it. */
  /* FITTED TO BLUE MARBLE'S ABSOLUTE LUMINANCE, not to a ratio (user feedback:
     "our ocean floor is far too dark"). Measured at matched 7.4 km/px, the old
     ramp was not uniformly dark -- it was too FLAT, so the whole sea read as
     abyss:

       depth      -5500  -4500  -3500  -2500  -1500   -600
       Blue Marble   9.3   18.8   33.1   38.4   46.9   54.0
       was          14.2   20.9   28.7   32.8   34.7   39.4

     BUT BLUE MARBLE IS THE WRONG REFERENCE FOR THE LEVEL, and fitting it was
     this round's first mistake. It is a PHOTOGRAPH of a surface that returns
     almost no light from 5 km down, so matching it exactly (achieved: RMS 2.21)
     left the mid-Pacific still reading black -- the user's complaint unchanged.
     The brief is Google-Earth-equivalent, and Google Earth draws a BATHYMETRIC
     ramp that stays legibly blue at every depth, because its job is to show the
     sea floor rather than to reproduce a satellite's exposure.

     So Blue Marble governs the SHAPE (span, broad-variance share) and the
     visualisation governs the LEVEL. Measured on the Hawaii and Bahamas
     framings:

       ramp                 abyss   shelf median   shelf clipped
       original 0.150/1.270    10             32           0.14%
       Blue Marble fit          9             --              --
                0.400/2.300    26             61           4.93%
                0.550/2.000    34             65           1.90%
       chosen   0.700/1.600    --             --           0.29%

     RAISED AGAIN, AND FLATTENED, on the second round of user feedback: still
     too dark on the globe, and the present-day map "looks oddly contrasted".
     Those are one fault, not two -- the whole-globe ocean ran p10 33, p50 43,
     p90 88, p98 152, which is a dark bulk under a long bright tail. Raising A
     and cutting B lifts the bulk and pulls the tail in together:

       ramp            p10  p50  p90  p98   p90/p10   shelf clip
       0.550/2.000      33   43   88  152      2.67        1.85%
       0.700/1.600      41   50   87  144      2.13        0.29%
       0.850/1.300      46   57   88  141      1.90        0.26%
       1.000/1.050      50   65   91  139      1.80        0.23%

     0.700/1.600 lifts the globe median from 43 to 50 and takes the contrast
     ratio from 2.67 to 2.13.

     AND THE TRADE IS STRUCTURAL, which is worth stating rather than tuning
     around. The measured depth span falls from 2.81 (at 0.400/2.300) to 1.38
     here, and going further to 0.850/1.300 only reaches 1.29 -- in this range
     the span is set by A, not B. A power ramp cannot deliver both a bright
     abyss and a strong depth contrast: the span is (A+B)/A in linear, so a 2.8x
     sRGB span on a floor of A=0.85 needs A+B near 8, and the shallow end runs
     out of headroom far below that (23% of shelf water already clips at
     A+B=3.8). The fix is a shoulder -- a tone curve that compresses the top
     while holding the bottom lifted -- rather than a larger exponent. Named
     here as the next step so the next round does not rediscover the wall.

     A raised to 0.550 on the user's call after seeing 0.400 on screen. B came
     DOWN with it, and that is the A/B separation paying off rather than a
     compromise: holding A at 0.550 and sweeping B gave an abyss of 34 at every
     value, while shelf clipping ran 8.76% / 1.90% / 0.33% for B of 2.300 /
     2.000 / 1.800. The floor the user asked for, at a fifth of the clipping.

     A sets the floor and B the top, which a control established: two ramps with
     the same A and different B came back with the same abyss (26) and shelf
     clipping of 4.9% against 23.4%. The clipping that remains is the sunlit
     carbonate banks, which really are near-white, and the 99.5th percentile
     barely moved (208 -> 211) -- it is the bulk of the shelf that brightened,
     not the top of it.

     The deepest water was BRIGHTER than the reference and everything above it
     darker. audit_ocean_tone never saw it because it measures a depth SPAN and
     a variance SHARE -- both ratios, and a ratio is improved by darkening the
     deep end, which is exactly what iteration 131-134 did taking the span from
     1.35 to 2.83. It now checks the absolute level too.

     A IS NOT THE ABYSS OFFSET, which cost a sweep to learn: hue*(A+B*t^P)
     means A shifts the ENTIRE ramp, and a control that cut A alone from 0.150
     to 0.050 moved every band down about six levels. The deepest band is set by
     A, the shallowest by A+B, so the span is A/(A+B) -- and matching the
     reference's 5.8x in sRGB needs about 51x in linear, against the 9.5x that
     was here. Hence B near fifty times A. */
  vec3 c=hue*(0.700+1.600*pow(t,1.35));
  /* Shallow water is where hue genuinely changes, and the reason is BOTTOM
     RETURN -- light that reaches the floor and comes back up. That is not a
     linear ramp in depth, it is an exponential: the path is travelled twice and
     attenuated both ways, so with a clear-ocean diffuse coefficient the return
     is already down to a few per cent by 200 m and unmeasurable by 400.

     Using smoothstep from 850 m instead put pale shelf colour on anything that
     rose within half a kilometre of the surface -- which, in the open ocean,
     means every seamount summit. Measured on the shipped 0 Ma field there are
     228 separate open-ocean features above 500 m, and the render was drawing
     each one as a bright dot: 892 bright blobs across one South Atlantic frame,
     at (112,144,187), squarely the shelf colour. The reference has no such
     thing anywhere. Its bright pixels are contiguous shelves, and its seamounts
     -- Discovery, Meteor, the Walvis chain -- are the same blue as the abyss
     around them, legible purely as shaded bumps.

     Which is what the physics says: a basalt seamount summit under 200 m of
     clear oligotrophic water returns almost nothing. Bright shallow water needs
     a bright floor as well as a shallow one, and that means a carbonate bank or
     a sand flat, tens of metres down -- not a volcanic peak. */
  vec3 shallow = mix(vec3(0.300,0.612,0.545), vec3(0.165,0.447,0.590), uSeaTint);
  /* The bottom-return exponential swings seventeenfold per 70 m -- over the
     shelf band's +/-150 m of texel noise that is a per-pixel coin flip
     between bright bottom and dark water, and it is the margin lace that
     survived every gradient-side fix (fidelity round iter 7: the canary
     proved the lace lives in the PALETTE). Same H8 remedy as the gate:
     threshold the smoothed depth, with a 15% share of the raw value so a
     genuinely sharp reef edge keeps a crisp rim. */
  /* G2, re-scoped (2026-08-01): the reference's shallow hue is already
     matched (the measurements above stand); the remaining defect was the
     HALOS' BLOBBY EDGES -- the 60 km smoothing window's lobed plateaus
     printed through the palette. The raw share is now graded by depth:
     genuinely shallow water (banks, lagoons, reef flats above ~40 m, where
     the field is the best description available) trusts the raw value
     almost half, so rims go crisp; the shelf band keeps the 0.85 smoothing
     the palette-lace fix requires. Graded by the SMOOTHED depth, so the
     grader itself cannot flicker. */
  float zsb = (gZSm>-9000.0) ? mix(z, gZSm, mix(0.55, 0.85, smoothstep(-40.0,-160.0,gZSm))) : z;
  /* CARBONATE BANKS: REVERTED (iteration 49). The G9 tint shipped in iteration
     48 put saturated magenta blobs -- (250,128,254), 181 pixels on one frame --
     into shallow water in valleys and rift lakes, and a user reported them.
     Bisected to this exact line: with the mix disabled the count goes to 0.
     Every operation involved looks bounded, and rewriting the two gates as
     clamped linear ramps (in case a decreasing smoothstep was the culprit) did
     NOT fix it, so the mechanism is still unexplained. The feature bought G/B
     0.78 -> 0.81 on the Bahamas against a 0.98 target -- a marginal gain that is
     not worth a visible artefact, so it comes out until the cause is understood.
     See MODEL-GAPS iteration 49 for what was ruled out. */
  /* THE BREAK FROM A DISTANCE FIELD (3.17). The 60 km window above keeps the
     lace off the margin but drags the abyss into every shelf and the shelf
     out over the slope: a halo ~100 km wide where the real break is a line.
     Where the baked shelf-break distance exists, the shelf side may not read
     deeper than the break, and every shelf term is cut at the break's own
     antialiased edge -- the palette's grading stays smooth, its boundary does
     not. */
  float sE=1.0;
  if(gShelfE>=0.0){ zsb=mix(zsb, max(zsb,-170.0), gShelfE); sE=gShelfE; }
  float botRet = exp(zsb/70.0);                      // two-way attenuation
  float shelfLift = smoothstep(-260.0,-60.0,zsb);   // the shelf break itself
  c=mix(c, shallow, clamp(botRet*0.80 + shelfLift*0.22, 0.0, 0.92)*sE);
  // Biology: shelf + cold high-latitude bands, away from the gyres, mottled.
  float shelf=smoothstep(-700.0,-40.0,zsb)*sE;
  float band=smoothstep(0.30,0.62,abs(sin(radians(latd))));
  /* Toned right down against the reference. This mottle runs at a ~60 degree
     scale, so it was painting broad green-blue patches across whole basins --
     and broad tonal patches are the single most conspicuous difference between
     our ocean and Google Earth's, which below the shelf break is very nearly
     one colour. Productivity does vary, but not by enough to see from orbit,
     and it must not compete with the relief. */
  /* ...and now confined to the shelf, because that is the only place it is
     visible from orbit. The cold-latitude band reached the whole polar ABYSS,
     so a 60-degree mottle was tinting entire deep basins green at about a tenth
     -- broad, slow, and squarely in the >250 km band the reference keeps empty.
     Open-ocean chlorophyll is a fraction of a milligram per cubic metre; it
     changes the water's colour by far less than this was claiming. */
  float mott=fbm3(sd*6.0+3.1);
  float bio=shelf*clamp(0.55+0.65*band,0.0,1.0)*(0.62+0.45*mott);
  c=mix(c, vec3(0.106,0.404,0.353), clamp(bio*0.24,0.0,1.0));
  /* Shelf grading. One turquoise step at the beach was doing all the work, so
     everything from the shelf break to the surf zone read as a single blue.
     Real shallow water is a sequence: the shelf break, the bank, the lagoon,
     the sand flat -- each shallower band lighter and greener than the last,
     because less water absorbs less red and more bottom shows through. */
  // ...and this one reached from 1800 m up, i.e. across the whole slope, which
  // is a lot of ocean to lighten. The reference keeps the slope close to the
  // abyss in tone and separates it by SHADING.
  /* Retargeted to what the reference's shallow water measures, which is not
     turquoise. Its brightest 1% is (135,166,210) and even the brightest 0.1%
     is (149,209,220) -- pale, and still blue-dominant at R/B 0.64-0.73. Ours
     climbed to (135,216,205), G/B above 1, i.e. a saturated cyan that no part
     of the reference contains; against a violet abyss that read as a different
     ocean stuck onto the same coast. The sequence is kept -- shelf break, bank,
     flat, surf, each lighter and warmer than the last -- but it now runs
     through pale blues, and the whole shelf gains its brightness rather than
     its saturation, which is what less water actually does. */
  /* Each step now gated by bottom return as well as by depth, for the same
     reason: these are floor colours, and you only see the floor where light
     gets back off it. Without that gate the sequence fires on any peak that
     happens to reach the right depth, wherever it is. */
  c=mix(c, vec3(0.125,0.305,0.455), smoothstep(-1500.0,-260.0,zc)*0.26*(1.0-uEpoch.z));
  c=mix(c, vec3(0.285,0.550,0.690), smoothstep(-320.0,-90.0,zsb)*0.60*sqrt(botRet)*sE);
  if(uShore.x<=0.0){
    c=mix(c, vec3(0.545,0.665,0.810), smoothstep(-90.0,-28.0,z)*0.65);
    c=mix(c, vec3(0.640,0.790,0.860), smoothstep(-28.0,-4.0,z)*0.70);
  } else {
    /* THE LAST FIFTY METRES AS WATER, NOT AS TWO MAP TINTS (3.20). The two
       bands above took everything shallower than 90 m to a pale blue and
       everything shallower than 28 m most of the way to white, keyed to the
       pixel's own depth. Three things were wrong with that on screen. The
       field's codes are 6-12 m apart at 30-90 m, so a flat shelf sea (the
       North Sea, the Baltic, the Adriatic) drew as terraces of flat tint with
       texel-shaped edges. The inner band is tens of km wide on a flat coast
       and it is nearly white, so every low shore wore a pale torn fringe and
       every pool the waterline warp opened read as a snow patch. And it was
       the same white off Norway, the Sahara, the Amazon and the Bahamas.

       What shallow water looks like is the bottom seen through the water, and
       that depends on what the water and the bottom are. Warm water starved of
       river mud grows carbonate sand and stays clear: a pale floor seen
       through a clear column is the turquoise of the Bahama Banks, the Gulf
       and the Red Sea's fringes, going to pale aqua on the flats. Cold or
       river-fed water is green with plankton and silt: the bottom shows only
       in the last few metres, as a dull green going sandy. The return is
       exponential in depth, so the ramp is two exponentials (a ~9 m and a
       ~2.5 m scale) instead of two steps, read half from the smoothed depth so
       one code of the field is not one band of the picture. */
    float warmw=smoothstep(12.0,22.5,gSeaT);
    float clearw=warmw*(1.0-0.80*gSeaRiv);
    float zn=min(mix(z, zsb, 0.5), -0.3);
    float w40=smoothstep(-95.0,-18.0,zsb);
    float w10=exp(zn/9.0);
    float w3=exp(zn/2.5);
    vec3 cOut =mix(vec3(0.420,0.560,0.640), vec3(0.400,0.695,0.775), clearw);
    vec3 cMid =mix(vec3(0.270,0.430,0.430), vec3(0.150,0.560,0.540), clearw);
    vec3 cFlat=mix(vec3(0.360,0.430,0.350), vec3(0.380,0.680,0.620), clearw);
    /* An ancient sea keeps its own hue in the shallows too (uSeaTint 0 is the
       iron-and-algae green of the Precambrian palette above). */
    cMid=mix(mix(cMid, vec3(0.220,0.470,0.360), 0.6), cMid, uSeaTint);
    /* THE BOTTOM IS NOT ONE THING. A bank seen from orbit is mottled: seagrass
       and hardground dark, sand shoals pale, in patches a few km across. Tone
       only, welded to the crust, faded out before a patch is under ~2 pixels. */
    if(gPxKm<3.0){
      vec3 mb=matDir(sd);
      float pt=vnoise3(mb*1400.0+vec3(4.2,9.1,2.7))*0.6+vnoise3(mb*3100.0+vec3(7.7,1.3,5.9))*0.4;
      float pf=1.0-smoothstep(1.2,3.0,gPxKm);
      cMid*=1.0-0.30*smoothstep(0.50,0.68,pt)*pf*mix(0.5,1.0,clearw);
      cFlat*=1.0+0.10*(pt-0.5)*pf;
    }
    /* Enclosed water is darker as well as greener: a lagoon's floor is mud. */
    float encl=smoothstep(0.62,0.90,gSeaRing);
    cMid=mix(cMid, vec3(0.110,0.210,0.230), 0.75*encl);
    cFlat=mix(cFlat, vec3(0.150,0.230,0.205), 0.80*encl);
    cOut=mix(cOut, vec3(0.200,0.330,0.400), 0.60*encl);
    c=mix(c, cOut,  w40*mix(0.42,0.58,clearw)*uShore.x);
    c=mix(c, cMid,  clamp(w10*0.88,0.0,1.0)*uShore.x);
    c=mix(c, cFlat, clamp(w3*0.72,0.0,1.0)*uShore.x);
  }

  /* THE OPEN SEA'S OWN CLIMATE (3.23): clear blue under the subtropical highs,
     a shade greener and greyer toward the cold, mixed, plankton-rich latitudes.
     A smooth zonal grade with no mottle, a few per cent at most: the mottled
     version painted whole basins and came out (above). */
  { float al=abs(sin(radians(latd)));
    c*=mix(vec3(1.0),vec3(0.98,1.035,0.93),smoothstep(0.55,0.92,al)); }
  /* A SHALLOW SEA IS A FLOOR SEEN THROUGH WATER (3.28). The bands above give a
     flooded continent one pale blue from shore to shelf edge, with an outline
     like a map's. What the eye gets from orbit is the depth: sand and weed a
     few metres down, then green-blue, then the open sea's own blue well before
     the shelf ends -- so the edge is a gradient, not a line. The model's old
     shelves are smooth, so the depth is roughened with swells and channels a
     few hundred km to a few tens of km across, fixed to the crust, and the
     floor is given sand, weed and streaks of silt. Warm clear water shows a
     pale floor; cold or muddy water shows green. Today's shelves are surveyed
     and take a third of it. Illustrative below the resolution of the depths. */
  {
    float dq=max(-zsb,0.5);
    float inW=(gShelfE>=0.0 ? mix(1.0,gShelfE,0.55) : 1.0)*(1.0-smoothstep(230.0,420.0,dq));
    if(inW>0.003){
      vec3 mw=matDir(sd);
      vec3 mv=drawn(mw);
      float n1=seamFbm(mw,9.0,3.0), n2=fbm3(mv*34.0+7.0), n3=fbm3(mv*105.0+17.0);
      float era=mix(0.34,1.0,uEpoch.z);
      float warmq=smoothstep(13.0,23.0,gSeaT)*(1.0-0.75*gSeaRiv);
      float rough=mix(0.25,1.0,uEpoch.z);
      float dd=dq*mix(1.0,mix(0.40,1.95,smoothstep(0.25,0.75,n1)),rough)+((n2-0.5)*95.0+(n3-0.5)*40.0)*rough*smoothstep(3.0,45.0,dq);
      vec3 qDeep=mix(vec3(0.075,0.200,0.215), vec3(0.068,0.165,0.300), uSeaTint);
      vec3 qMid =mix(vec3(0.095,0.240,0.290), vec3(0.075,0.285,0.370), warmq);
      vec3 qNear=mix(vec3(0.205,0.315,0.300), vec3(0.235,0.490,0.490), warmq);
      vec3 anc=vec3(1.06,1.04,0.80);
      qMid*=mix(anc,vec3(1.0),uSeaTint); qNear*=mix(0.84*anc,vec3(1.0),uSeaTint);
      vec3 q=mix(qNear,qMid,smoothstep(3.0,58.0,dd));
      q=mix(q,qDeep,smoothstep(55.0,205.0,dd));
      float sand=smoothstep(0.50,0.78,fbm3(mv*21.0+31.0))*(1.0-smoothstep(18.0,105.0,dd));
      q=mix(q, mix(vec3(0.330,0.385,0.330),vec3(0.420,0.610,0.560),warmq), 0.50*sand);
      float weed=smoothstep(0.56,0.70,fbm3(mv*57.0+77.0))*(1.0-smoothstep(12.0,60.0,dd));
      q=mix(q, q*vec3(0.52,0.66,0.66), 0.55*weed);
      float silt=smoothstep(0.50,0.80,fbm3(mv*vec3(17.0,26.0,17.0)+51.0))*(1.0-smoothstep(8.0,85.0,dq))*(0.35+0.65*gSeaRiv);
      q=mix(q, vec3(0.400,0.410,0.310), 0.50*silt);
      q*=0.90+0.20*n2;
      /* Below 60 m or so the floor is lost to the eye, and the outer shelf is
         the blue of the slope beside it (3.34, seen from close up, where its
         own tone was a strip of slate along the coast). */
      inW*=1.0-0.85*smoothstep(45.0,150.0,dd);       // at every zoom (3.36): faded in between two tile sizes it drew the tiles' own squares on every inland sea
      c=mix(c,q,inW*0.94*era);
    }
  }
  /* CARBONATE PLATFORMS AND REEFS (3.23). For most of the last billion years
     the flooded continents were warm, shallow and starved of mud, and built
     limestone up to the waterline: the Ordovician seas over Laurentia were a
     Bahama Bank the size of a continent. The model carries one smooth depth
     over them, so they drew as a flat pool of one blue. Banks are given to the
     water that would have grown them -- warm, on the shelf, away from river
     mouths -- as platforms and channels welded to the crust; the reef line is
     drawn just inside the shelf break, broken by passes, in the ages that had
     reef builders. uEpoch y and z carry the era's appetite for each: none for
     the surveyed present, where the real depths already say where the banks
     are, and no reefs for ten million years after each great extinction. Where
     a bank sits within its shelf is illustrative (MODEL-GAPS). */
  if(uEpoch.y+uEpoch.z>0.001){
    /* Mud by nearness, as the plume's: the rain field fills the sea from the
       land around it, so read raw it called every inland sea a river mouth. */
    float clr=1.0-0.90*max(gSeaRiv*smoothstep(0.02,0.45,gSeaRing), 0.85*smoothstep(0.62,0.90,gSeaRing));
    float inSh=gShelfE>=0.0 ? gShelfE : smoothstep(-260.0,-120.0,zsb);
    vec3 mq=matDir(sd), mk=drawn(mq);
    float carb=smoothstep(16.0,23.0,gSeaT)*clr*inSh*smoothstep(-340.0,-120.0,zsb)*uEpoch.y;
    if(carb>0.003){
      float bk=0.70*seamFbm(mq,15.0,17.0)+0.30*fbm3(mk*52.0+5.0);
      float bank=smoothstep(0.42,0.60,bk), sand=smoothstep(0.52,0.72,bk);
      c=mix(c, mix(vec3(0.115,0.420,0.560),vec3(0.300,0.560,0.470),0.75*(1.0-uSeaTint)), carb*(1.0-bank)*0.12);
      c=mix(c, mix(vec3(0.190,0.590,0.610),vec3(0.300,0.640,0.520),0.75*(1.0-uSeaTint)), carb*bank*0.46);
      c=mix(c, vec3(0.560,0.770,0.700), carb*sand*0.46*(0.5+fbm3(mq*170.0+3.0)));   // sand in ripples and tails, not one flat tone (3.28)
    }
    if(gShelfE>=0.0 && uEpoch.z>0.001){
      float rw=max(4.0,1.2*gPxKm);
      /* The line wavers in width and in place, and breaks into patch reefs: at
         one width and one strength it was a pale outline (3.28). */
      float pass=smoothstep(0.40,0.62,vnoise3(mq*150.0+3.0))*smoothstep(0.38,0.60,vnoise3(mq*41.0+13.0));
      rw*=mix(0.6,1.7,vnoise3(mq*95.0+27.0));
      float rl=exp(-pow((gShelfK-1.1*rw)/(0.75*rw),2.0))*pass*clr*gShelfS*smoothstep(19.0,24.0,gSeaT)*min(1.0,9.0/rw);
      c=mix(c, vec3(0.640,0.850,0.810), clamp(rl*uEpoch.z*0.44,0.0,0.6));
    }
  }

  /* Sea-floor colour follows the ELEVATION field now, not a procedural texture.
     seafloor.py bakes real relief -- age-graded abyss, ridges, fracture zones,
     plateaus -- into the shipped bathymetry, so the ordinary depth ramp and the
     hillshade below render it as terrain that evolves with the plates. The old
     tone-only fabric that used to sit here was static and read as an artificial
     overlay; it is gone. */
  /* THE SEA'S OWN COLOUR (3.42), read off Google Earth at known depths: one blue
     that darkens evenly with depth, pale over the shelves, almost black in the
     trenches. The turquoise is left to clear warm shallows, and closed bays are
     the dark green of river water. An old sea keeps its green. */
  if(uFloor.y>0.0){
    float zr=mix(zc,zsb,gShelfE>=0.0?gShelfE:0.0);
    vec3 g=mix(vec3(0.172,0.332,0.478), vec3(0.122,0.264,0.428), smoothstep(-150.0,-1500.0,zr));
    g=mix(g, vec3(0.083,0.204,0.374), smoothstep(-1300.0,-3000.0,zr)); g=mix(g, vec3(0.053,0.148,0.313), smoothstep(-2900.0,-4500.0,zr));
    g=mix(g, vec3(0.023,0.074,0.212), smoothstep(-4400.0,-6200.0,zr)); g=mix(g, vec3(0.007,0.020,0.060), smoothstep(-6000.0,-8800.0,zr));
    g*=mix(vec3(1.0), mix(vec3(0.66,0.80,0.80),vec3(1.0),smoothstep(1.0,14.0,gSeaT)), smoothstep(-1500.0,-150.0,zr));       // a cold shelf is greyer and darker: Hudson Bay is no lavender lagoon. Over the same depths as it lightens, or a pale hem runs along every shelf edge (3.54)
    if(sE>0.01 && uEpoch.z>0.001){          // an old shelf is one smooth depth: give it deeps, banks and channels to be seen through the water (3.45)
      vec3 ms=matDir(sd), md=drawn(ms); float ps=0.50*seamFbm(ms,13.0,41.0)+0.32*fbm3(md*47.0+9.0)+0.18*fbm3(md*170.0+3.0)+0.10*exp(min(zsb,0.0)/35.0)-0.10*smoothstep(-60.0,-170.0,zsb);
      g*=mix(vec3(1.0), mix(vec3(0.58,0.68,0.80),vec3(1.07,1.08,1.05),smoothstep(0.34,0.62,ps)), 0.85*sE*uEpoch.z*smoothstep(-1400.0,-250.0,zr)); }
    float lg=dot(g,vec3(0.30,0.59,0.11)); g=mix(lg*vec3(0.62,1.28,1.10), g, uSeaTint);
    float clr=uShore.x>0.0?smoothstep(12.0,22.5,gSeaT)*(1.0-0.80*gSeaRiv):0.5, nr=exp(min(z,0.0)/16.0), bay=smoothstep(0.58,0.88,gSeaRing);
    g=mix(g, c*0.80, clamp(nr*mix(0.30,0.85,clr)+0.55*clr*uEpoch.y*sE*exp(min(zsb,0.0)/60.0),0.0,0.9));
    g=mix(g, mix(vec3(0.088,0.163,0.126),vec3(0.058,0.135,0.133),uSeaTint), 0.84*bay*(1.0-0.62*smoothstep(12.0,22.5,gSeaT)*(1.0-gSeaWet))*smoothstep(-120.0,-15.0,zsb));        // dark with what rivers bring: a bay of a dry warm coast stays clear (3.45)
    c=mix(c, g, uFloor.y);         // what gives those colours once the light (1.25), the noon sun and the air have been laid over it
  }
  return c;
}

float ramp01(float a,float x0,float x1){ return clamp((a-x0)/(x1-x0),0.0,1.0); }
vec3 band3(float w,vec3 cold,vec3 mid,vec3 hot){
  return w<0.5 ? mix(cold,mid,clamp(w*2.0,0.0,1.0)) : mix(mid,hot,clamp((w-0.5)*2.0,0.0,1.0));
}
/* HOW MUCH OF THE GROUND PLANTS COVER, from the moisture index and the warmth
   (3.23). The old curve, one smoothstep from 0.03 to 0.61 at every warmth, was
   chosen so that no reference desert drew as forest and no forest as desert;
   it met that by closing the canopy over everything between, and northern
   Ghana, the miombo and Arnhem Land (index 0.6, savanna woodland all three)
   came out as rainforest. Read off the shader at sixty present-day sites, the
   index orders the tropics correctly from the Sahara (0.00) through the Sahel
   (0.11 to 0.17), Kano (0.20), the Deccan and Miombo (0.61) to the Congo (over
   1.2), so the curve can simply follow it. Cool ground closes its canopy on
   half the water: the evaporation term under-corrects there (taiga 0.41,
   prairie 0.29). */
float coverAt(float a,float w){
  float hot =0.15*ramp01(a,0.03,0.10)+0.13*ramp01(a,0.10,0.17)+0.12*ramp01(a,0.17,0.25)+0.12*ramp01(a,0.25,0.45)
            +0.14*ramp01(a,0.45,0.65)+0.14*ramp01(a,0.65,0.90)+0.20*ramp01(a,0.90,1.25);
  float cool=0.18*ramp01(a,0.04,0.11)+0.12*ramp01(a,0.11,0.20)+0.13*ramp01(a,0.20,0.28)+0.20*ramp01(a,0.28,0.38)
            +0.24*ramp01(a,0.38,0.52)+0.13*ramp01(a,0.52,0.70);
  return mix(cool,hot,smoothstep(0.52,0.80,w));
}
/* THE SMALL LAKES (3.42). The lake maps hold nothing under 20 km. Real country is full of them where ice has scoured it
   flat, has a few tarns in its high hollows, pans in its dry flats, and here and there a round one in a crater. One place in
   each 30 km of crust may hold a lake; whether it does comes from the climate and the ground. The answer is a depth on the
   lake maps' own scale (7 m is the shore), so one piece of code draws every lake. gSmL: that this is one, and its two numbers. */
/* THE LAKE MAP, READ ONE WAY (3.46). The ground is cut round a lake by the same shore the lake is drawn with: read straight off the
   10 km cells, the cutting stopped short of it, and a flat apron with ruled edges lay round every lake. */
vec2 lakeWarp(vec3 sdir){
    float lro=mix(0.22,1.0,smoothstep(0.36,0.66,vnoise3(sdir*34.0+5.0))), lrs=mix(0.35,1.0,clamp(uCoast.y/6.0,0.0,1.0));
    vec2 lw = (vec2(fbm3(sdir*90.0)-0.5,      fbm3(sdir*90.0+37.0)-0.5)*4.0
             + vec2(fbm3(sdir*220.0+7.0)-0.5, fbm3(sdir*220.0+61.0)-0.5)*2.1*lro
             + vec2(fbm3(sdir*540.0+13.0)-0.5,fbm3(sdir*540.0+83.0)-0.5)*0.95*lro) * uTexel*lrs;
    /* bays and points of 1 to 4 km: from close to, a small lake was a smooth egg (3.46) */
    lw+=(vec2(vnoise3(sdir*1500.0+21.0),vnoise3(sdir*1500.0+55.0))-0.5)*uTexel*0.50 + (vec2(vnoise3(sdir*4100.0+9.0),vnoise3(sdir*4100.0+71.0))-0.5)*uTexel*0.22;
    return lw;
}
float lakeField(vec2 uv, vec2 lw, float laN, out vec4 wtA, out vec4 wtB){
    wtA=texture2D(waterA,wA(uv+lw)); wtB=texture2D(waterB,wB(uv+lw));
    float wenc=mix(wtA.r,wtB.r,mixf);
    /* Today's cells are full to their corners, and the shore stepped round them:
       it is read as the mean of four half-turned taps, which cuts the corners off. */
    if(laN>0.0 && mixf<0.5){
      vec2 lt=uTexel; float w4=0.25*(texture2D(waterA,wA(uv+lw+lt*vec2(0.85,0.35))).r+texture2D(waterA,wA(uv+lw-lt*vec2(0.85,0.35))).r
                                     +texture2D(waterA,wA(uv+lw+lt*vec2(-0.35,0.85))).r+texture2D(waterA,wA(uv+lw-lt*vec2(-0.35,0.85))).r);
      wenc=mix(wenc,0.35*wenc+0.65*w4,laN);
    }
    float lakeDepth=wenc*wenc*LAKE_DMAX;
    /* TO SCALE (3.36). Today's lakes were drawn on 10 km cells, and a cell that a
       lake touches is all lake: 3 km too much on every side. Superior hid it,
       Baikal was a fifth too big and Lough Derg three times its width. */
    return max(lakeDepth-5.0*laN,0.0);
}
vec3 gSmL=vec3(0.0);
const vec3 LAUR=vec3(0.0507,-0.8746,-0.4822), FENN=vec3(0.3861,-0.9063,0.1719);
float smallLakes(vec3 m, float T, float Rf, float zp){
  float hum=Rf/(0.46*clamp((T+12.0)/34.0,0.16,1.35)), cold=smoothstep(9.0,-1.0,T)*smoothstep(-16.0,-9.0,T), dry=1.0-smoothstep(0.20,0.50,hum), flat_=1.0-smoothstep(0.05,0.16,gRugG);
  float shield=smoothstep(0.42,0.60,vnoise3(m*9.0+31.0)), nowS=1.0-clamp((uCoast.y-1.5)/4.5,0.0,1.0);      // today's warm plains have the lakes they have on the map, and no craters that are not there (3.46)
  // Wet shield and dry pan never overlap. Reuse the pan sample for a
  // roughly 50 km water colour field where the dry term is zero.
  float tint=vnoise3(dry>0.0?m*24.0+7.0:m*126.0+61.0);
  float dens=flat_*(cold*smoothstep(0.35,0.8,hum)*mix(0.30,1.0,shield)+0.16*dry*smoothstep(0.02,0.20,hum)*smoothstep(0.38,0.62,tint)*(1.0-cold)+0.07*(1.0-dry)*(1.0-cold)*(1.0-0.85*nowS))+(1.0-flat_)*cold*0.30;
  if(dens<0.02||gErgP>0.04)return 0.0;
  float best=0.0;
  // On reconstructed ground require a cold, wet shield. Today's ice also
  // scoured the milder country at its southern limit. Spare high tarns.
  float low=1.0-smoothstep(850.0,1550.0,zp);
  float ice=mix(shield*smoothstep(0.72,0.96,cold),smoothstep(0.01,0.19,cold),nowS)
           *smoothstep(0.50,0.62,hum)*low;
  float scour=ice*smoothstep(0.01,0.38,flat_);
  float scoured=scour;
  // Today the ice left bare rock and lakes on two shields only, round Hudson Bay and the Gulf of Bothnia.
  if(nowS>0.0){ float a=max(1.0-smoothstep(0.235,0.285,acos(clamp(dot(m,LAUR),-1.0,1.0))),1.0-smoothstep(0.135,0.175,acos(clamp(dot(m,FENN),-1.0,1.0)))); scour*=mix(1.0,a,nowS); }
  vec3 wv=(vec3(vnoise3(m*1300.0+3.0),vnoise3(m*1300.0+33.0),vnoise3(m*1300.0+63.0))-0.5)*3.4+(vec3(vnoise3(m*4100.0+3.0),vnoise3(m*4100.0+33.0),vnoise3(m*4100.0+63.0))-0.5)*1.1;
  vec3 wv2=(vec3(vnoise3(m*620.0+11.0),vnoise3(m*620.0+41.0),vnoise3(m*620.0+71.0))-0.5)*8.5;      // arms and bays, for the larger ones: with the fine bends alone they were smooth eggs (3.46)
  float angle=ice>0.0?2.3*(vnoise3(m*19.0+81.0)-0.5):0.0;
  vec3 east=normalize(cross(vec3(0.0,1.0,0.0),m)+1e-6);
  vec3 axis=cos(angle)*cross(m,east)+sin(angle)*east;
  vec3 side=cross(m,axis);
  // Leave the reconstructed grids and colours alone wherever the
  // crater threshold below can still be reached.
  float modern=smoothstep(0.61,1.0,nowS);
  bool nowG=modern>0.5;      // the grid changes where no pond stands: they dry up before it and fill after it
  float recent=scoured*modern;
  float bank=ice>0.0 ? 0.29*wv.y+1.05*(vnoise3(m*9200.0+41.0)-0.5)
                       +0.72*(vnoise3(m*23100.0+61.0)-0.5) : 0.0;
  if(scour>0.0){
    // Bend the whole sheet before cell lookup. Many little pools and a
    // sparser set of longer troughs share the same ridges between them.
    float belt=0.5+0.19*wv2.x+0.24*wv.x;
    float chance=scour*mix(0.72,1.0,shield)*mix(0.04,1.0,smoothstep(0.12,0.72,belt));
    // The larger basins follow broader wet patches so a local ridge
    // can form an island without cutting every neighbouring arm short.
    float basin=scour*mix(0.72,1.0,shield)*smoothstep(-0.25,0.96,0.5+0.18*wv2.x);
    vec2 water=vec2(0.0);
    for(int layer=0;layer<2;layer++){
      float C=nowG?(layer==0?2.45:9.6):(layer==0?1.62:5.6);
      float seen=1.0-smoothstep(0.11,0.30,gPxKm/C);      // a pond narrower than a pixel is a speck that comes and goes
      if(seen<=0.0)continue;
      float cover=chance*(layer==0?1.0:0.54);
      if(nowG)cover=layer==0?0.78*chance:0.46*chance+0.72*basin;
      cover*=abs(2.0*modern-1.0)*seen;
      vec3 p=(m*6371.0+wv.z*side*(layer==0?0.62:1.05))/C;
      vec3 b=floor(p-0.5);
      for(int i=0;i<8;i++){
        vec3 id=b+vec3(i%2,(i/2)%2,i/4);
        vec2 key=id.xy+id.z*vec2(31.37,-17.71);
        vec2 pick=eroHash(key);
        float wet=cover-pick.x;
        if(wet<=0.0)continue;
        vec2 xy=eroHash(key+12.1);
        vec3 centre=id+0.2+0.6*vec3(xy,pick.y);
        vec3 d=p-centre;
        // An unsearched centre is at least 0.7 cells away in one coordinate.
        float reach=length(d);
        if(reach>=0.69 || abs(length(centre)-6371.0/C)>0.43)continue;
        d=C*(d-m*dot(d,m));
        float h=fract(17.3*pick.y);
        float along=dot(d,axis), across=dot(d,side);
        float cut;
        if(nowG){
          // Fork a trough off the main valley. Vary the junction, bearing
          // and width together along the same displaced drainage.
          float tilt=fract(7.3*xy.y)-0.5;
          float y=across+tilt*along;
          float width=C*(0.022+0.096*h*h);
          float mainD=length(vec2(along/(2.5+5.6*xy.x),y));
          float arm=along-C*0.32*tilt;
          float forkD=length(vec2(arm*0.175,y+arm*(pick.y-0.5)*1.8));
          cut=max(width-mainD,0.74*width-forkD);
          if(layer==1){
            float channel=length(vec2(along*0.14,y+1.3*(2.0*xy.x-1.0)+0.72*wv.x));
            cut=max(cut,0.56*width-channel);
          }
          cut+=(0.72*bank+0.10*wv.y)*(layer==0?0.44:1.20);
        }else{
          float rad=C*(0.041+0.13*h*h*h*h);
          float dist=length(vec2(along/(2.6+4.0*fract(9.7*xy.x)),across));
          cut=rad-dist+bank*(layer==0?0.37:1.12);
        }
        float q=7.0+(layer==0?24.0:11.0)*cut;
        // Keep ponds shallow where they meet a mapped lake.
        q=min(q,12.0)*smoothstep(0.0,0.045,wet)*(1.0-smoothstep(0.54,0.69,reach));
        if(q>best){ best=q; water=fract(xy*13.7); }
      }
    }
    if(best>0.0)gSmL=vec3(1.0,water);
  }
  {
    const float C=26.0; vec3 p=m*6371.0/C, b=floor(p-0.5);
    vec3 winner=vec3(0.0);
    float ponds=best;
    for(int i=0;i<8;i++){
      vec3 id=b+vec3(i%2,(i/2)%2,i/4);
      if(hash3(id+77.7)>dens)continue;
      vec3 r=vec3(hash3(id+3.3),hash3(id+23.1),hash3(id+51.7));
      vec3 c=(id+0.25+0.5*r)*C;
      float rc=length(c);
      if(abs(rc-6371.0)>0.62*C)continue;
      // Use the unprojected distance for the bound. A centre outside the
      // eight cells is at least 0.75 C away, even before the shore bends.
      float reach=length(m*6371.0-c)/C;
      if(reach>=0.74)continue;
      c*=6371.0/rc;
      float h=hash3(id+101.3), crater=step(0.94+0.1*nowS,hash3(id+131.9))*step(cold,0.5);
      float rad=mix(mix(0.7,5.2,h*h*h),1.2+1.4*h,max(crater,1.0-flat_));
      if(rad<0.45*gPxKm)continue;
      vec3 ax=normalize(cross(m,r-0.5)+1e-5), delta=m*6371.0-c;
      vec3 d=delta+(wv*min(1.35,rad/2.2)+wv2*smoothstep(1.8,4.5,rad))*(1.0-crater);
      d-=m*dot(d,m);
      float st=mix(1.0+1.8*hash3(id+151.1),1.0,crater);
      d-=ax*dot(d,ax)*(1.0-1.0/st);
      float q=(rad-length(d))*mix(5.0,14.0,max(crater,h))+7.0;
      if(crater<0.5 && ice>0.0){
        float x=dot(delta,axis), y=dot(delta,side)+wv.z;
        float cut=rad*0.32-length(vec2(x/5.0,y))+1.7*bank;
        if(recent>0.0){
          y+=0.42*wv2.z+x*(r.x-0.5);
          float branch=x+6.0*(r.y-0.5);
          float arms=max(rad*0.50-length(vec2(x*0.15,y)),
                  rad*0.34-length(vec2(branch*0.24,y+branch*(r.z-0.5)*1.9)))+2.1*bank;
          cut=mix(cut,arms,recent);
        }
        q=mix(q,7.0+8.0*cut,ice);
      }
      q*=1.0-smoothstep(0.68,0.74,reach);
      if(q>best){best=q; winner=id;}
    }
    if(best>ponds)gSmL=vec3(1.0,hash3(winner+171.0),hash3(winner+191.0));
  }
  if(recent>0.0 && best>0.0){
    // Most water is dark. Opposite tails give peat and blue-green
    // districts. Keep a small contribution from the winning basin.
    vec2 district=vec2(0.17,0.28)+vec2(0.58*max(0.0,1.0-2.0*tint),0.64*max(0.0,2.0*tint-1.0));
    gSmL.yz=mix(gSmL.yz,district,0.94*modern);
  }
  if(gCv>0.05) best-=clamp(cvS(gCv2.g,500.0)*0.10,-2.0,9.0)*step(0.1,best);       // it lies in the hollows
  if(best<=0.0 || (ice<=0.0 && best<4.0))gSmL=vec3(0.0);
  return max(best,0.0);
}
/* At sea it is the spread of water we want, not the narrow line (3.55).
   Average the unsigned distances over one cell each way. A quadratic
   weight lets both the colour and its slope cross the cell edge. */
vec2 riverSpread(sampler2D S, vec2 u){
  vec2 P=vec2(fract(u.x)*2048.0,u.y*1024.0), k=floor(P)+0.5, f=P-k;
  vec2 lo=0.5*(0.5-f)*(0.5-f), hi=0.5*(0.5+f)*(0.5+f);
  vec3 wx=vec3(lo.x,1.0-lo.x-hi.x,hi.x), wy=vec3(lo.y,1.0-lo.y-hi.y,hi.y);
  vec2 r=vec2(0.0);
  for(int j=0;j<3;j++) for(int i=0;i<3;i++){
    float sz, d=rivC(texture2D(S,(k+vec2(i,j)-1.0)/vec2(2048.0,1024.0)).a,sz);
    r+=wx[i]*wy[j]*vec2(28.5-d,sz);
  }
  return r;
}
float coastByte(float g){ return g<0.002||g>0.984 ? 2.0 : g*255.0; }      // 0 and 255 are flags (no field, a dry basin), not distances
/* One colour on both sides of the shore (3.55). */
vec3 riverWater(float size, float dry, float temp){
  float silt=clamp((0.30+0.22*size)*(1.0-0.65*dry)*(0.20+0.80*smoothstep(-3.0,9.0,temp))+0.45*(1.0-uVeg),0.0,1.0);
  vec3 water=mix(vec3(0.085,0.215,0.300), vec3(0.455,0.405,0.290), silt);
  return mix(water,vec3(0.036,0.070,0.080),uVeg*(1.0-smoothstep(-3.0,6.0,temp)));
}
void main(){
  gMx=mixU();
  vec2 uv=vUv;
  if(uMapProj>1.5){
    /* SHEET BAKE (WP-10, plan A). The fragment IS one texel of an equirect
       world sheet: uv is the equirect coordinate straight off the quad, no
       projection and no central-meridian shift. Everything below runs exactly
       as it does for the globe, at mixf 0 on one keyframe, so the sheet is
       that keyframe's whole shaded world; the lite material then draws the
       globe and the map from two sheets per frame instead of from this shader.
       fwidth() still works: a texel's footprint on the sphere is what every
       scale-aware term should see, and it is what the sheet can carry. */
    uv=vUv;
  } else if(uMapProj>0.5){
    vec2 ll;
    if(!mollweideInv(vUv, ll)){ discard; }   // outside the map ellipse
    // The sphere samples with uv.y = 1 at the north pole (flipY puts image row
    // 0 there), so the flat map has to match that convention or it renders
    // upside down relative to the globe.
    // Central-meridian shift. Rotating the SAMPLE rather than the geometry
    // means the ellipse stays put and the world slides through it, which is
    // what "look at a different face" means on a whole-globe projection --
    // and it keeps the map's silhouette stable as you pan.
    float mlon=mod(ll.x+uMapLon+PI, 2.0*PI)-PI;
    uv=vec2(mlon/(2.0*PI)+0.5, 0.5+ll.y/PI);
  }
  /* Set the advection offset BEFORE anything samples a keyframe -- the very
     next line already reads the lake field. Once per pixel, from the unwarped
     uv, and every crust-bound sample below goes through wA()/wB(). */
  warpAt(uv);
  if(uTrench.z>0.0 && uTrench.x+uTrench.y>0.5){
    float sA=0.0, cA=0.0, sB=0.0, cB=0.0; vec2 gA=vec2(0.0), gB=vec2(0.0);
    if(uTrench.x>0.5) trTapS(stkA, uv, sA, cA, gA);
    if(uTrench.y>0.5) trTapS(stkB, uv, sB, cB, gB);
    float wa=cA*(1.0-mixf), wb=cB*mixf, ws=wa+wb;
    if(ws>1e-3){ gTrS=(wa*sA+wb*sB)/ws; gTrG=(wa*gA+wb*gB)/ws; gTrW=min(ws,1.0)*uTrench.z; gTrUv=uv; }
  }
  if(uMat>0.5){
    int slot=int(texture2D(plateA,wA(uv)).r*255.0+0.5);
    vec4 q=uPlateQ[clamp(slot,0,47)];
    gMatAxis=normalize(q.xyz+vec3(0.0,0.0,1e-9)); gMatAng=q.w;
    gMatOff=(dirFromUv(wA(uv))-dirFromUv(uv))*uMatOffK;
    // the seam: distance read smoothly from four nearest cells, the far slot from this one
    vec2 sp=vec2(fract(wA(uv).x)*1024.0,wA(uv).y*512.0)-0.5, sf=fract(sp), sk=floor(sp)+0.5;
    vec2 pz=vec2(1024.0,512.0); vec4 p0=texture2D(plateA,sk/pz), p1=texture2D(plateA,(sk+vec2(1.0,0.0))/pz), p2=texture2D(plateA,(sk+vec2(0.0,1.0))/pz), p3=texture2D(plateA,(sk+vec2(1.0,1.0))/pz);
    float sDst=mix(mix(p0.b,p1.b,sf.x),mix(p2.b,p3.b,sf.x),sf.y); gMatW=0.5*(1.0-smoothstep(0.02,0.80,sDst));
    /* THE EDGE OF THE PLATES (3.46). Crust that belongs to no plate any more (slot 47) has no seam in the map, and its border ran as a
       staircase of 39 km steps. How far each place is over to the other side is read from the four nearest cells. */
    int sE=-1; { vec4 pr=floor(vec4(p0.r,p1.r,p2.r,p3.r)*255.0+0.5), pwt=vec4((1.0-sf.x)*(1.0-sf.y),sf.x*(1.0-sf.y),(1.0-sf.x)*sf.y,sf.x*sf.y), pd=step(0.5,abs(pr-float(slot)))*pwt; float over=dot(pd,vec4(1.0));
      if(over>0.01&&(slot==47||max(max(pr.x*step(1e-4,pd.x),pr.y*step(1e-4,pd.y)),max(pr.z*step(1e-4,pd.z),pr.w*step(1e-4,pd.w)))>46.5)){ float wE=smoothstep(0.05,0.95,over); if(wE>gMatW){ gMatW=wE;
        float best=max(max(pd.x,pd.y),max(pd.z,pd.w)); sE=int((pd.x>=best?pr.x:pd.y>=best?pr.y:pd.z>=best?pr.z:pr.w)+0.5); } } }
    if(gMatW>0.004){
      /* which plate lies across the seam changes along a raster line where three meet: that choice is read a little way off, a different way at each place (3.45) */
      vec3 sj=dirFromUv(uv); vec4 pj=texture2D(plateA,wA(uv)+(vec2(vnoise3(sj*120.0+2.0),vnoise3(sj*120.0+32.0))-0.5)*vec2(0.011,0.022)+(vec2(vnoise3(sj*420.0+2.0),vnoise3(sj*420.0+32.0))-0.5)*vec2(0.004,0.008));
      int s2=int(pj.r*255.0+0.5)==slot ? int(pj.g*255.0+0.5) : int(texture2D(plateA,wA(uv)).g*255.0+0.5);
      if(sE>=0)s2=sE;
      vec4 q2=uPlateQ[clamp(s2,0,47)];
      vec3 a2=normalize(q2.xyz+vec3(0.0,0.0,1e-9)), d2=normalize(dirFromUv(uv)+gMatOff);
      gM2=d2*cos(q2.w)+cross(a2,d2)*sin(q2.w)+a2*(dot(a2,d2)*(1.0-cos(q2.w)));
      /* A RAGGED EDGE (3.36). What rides on the plate's own frame alone (the
         finer tones, the pieces of real ground) changed hands along the cells
         of a 39 km raster, a staircase across any plain. The line now wanders
         some 60 km either way: past it a pixel takes the neighbour's frame for
         its own, and the blend above stays as it was with the two exchanged. */
      float sg=slot<s2?1.0:-1.0; vec3 sd0=dirFromUv(uv);
      float wan=(vnoise3(sd0*70.0+5.0)-0.5)*0.36+(vnoise3(sd0*190.0+9.0)-0.5)*0.18+(vnoise3(sd0*600.0+3.0)-0.5)*0.07;
      if(sg*(0.5-gMatW)*sg+sg*wan<0.0){
        vec3 own=matRot(d2); gMatAxis=a2; gMatAng=q2.w; gM2=own; gMatW=1.0-gMatW;
      }
    }
  }
  if(gTrW>0.001){
    /* WHERE THE BAND ENDS (3.19). The shipped distance stops at arbitrary
       edges -- 70 km behind a margin, 240 behind an arc, 110 past a line's
       end, wherever another line takes over -- and in the texel that straddles
       an edge the distance is only filled in: its gradient is not a distance's.
       A true distance has unit gradient, so measure it and trust the terms that
       lean on the gradient (the foot point, the key, the arc probe) only where
       it is one. And the arc lives 100-240 km landward, so it may exist only
       where the band really reaches past it: probe the band 215 km landward on
       this pixel's normal (the same point for the whole normal, so the test
       cannot draw a seam across it) -- the arc was being cut off mid-flank
       wherever the band ended short, a straight seam 3.17 already had faintly. */
    vec3 d0=dirFromUv(uv);
    float gs=length(vec2(gTrG.x/(2.0*PI*6371.0*max(sqrt(1.0-d0.y*d0.y),0.05)), gTrG.y/(PI*6371.0)));
    gTrRel=smoothstep(0.55,0.80,gs)*(1.0-smoothstep(1.45,1.90,gs));
    vec2 uvP=uv-gTrG*((gTrS+215.0)/max(dot(gTrG,gTrG),1e-6));
    uvP=vec2(fract(uvP.x),clamp(uvP.y,0.0,1.0));
    float sP=0.0, cPA=0.0, cPB=0.0; vec2 gP=vec2(0.0);
    if(uTrench.x>0.5) trTap(stkA, uvP, sP, cPA, gP);
    if(uTrench.y>0.5) trTap(stkB, uvP, sP, cPB, gP);
    float arcOK=smoothstep(0.5,0.95,(cPA*(1.0-mixf)+cPB*mixf)*uTrench.z/max(gTrW,1e-3))*gTrRel;
    /* THE ALONG-STRIKE KEY (3.19). Everything that varies along a trench is
       read at one FOOT POINT, 80 km up the landward wall on the line normal
       to the axis, and rotated by the plate found there -- the overriding
       plate, which carries the margin, the wedge and the arc. The pixel's own
       material coordinate was used before, and a pixel seaward of the axis
       sits on the SUBDUCTING plate, so every along-strike term jumped at the
       plate boundary. From the foot point the key is the same for every pixel
       on a normal: a true along-strike coordinate, fixed to the crust that
       shapes it, continuous across the axis. */
    vec2 uvF=uv-gTrG*((gTrS+80.0)/max(dot(gTrG,gTrG),1e-6));
    uvF=vec2(fract(uvF.x),clamp(uvF.y,0.0,1.0));
    vec3 kS=dirFromUv(uvF);
    if(uMat>0.5){
      vec4 qF=uPlateQ[clamp(int(texture2D(plateA,wA(uvF)).r*255.0+0.5),0,47)];
      vec3 aF=normalize(qF.xyz+vec3(0.0,0.0,1e-9));
      vec3 dk=normalize(kS+(dirFromUv(wA(uvF))-kS)*uMatOffK);
      kS=dk*cos(qF.w)+cross(aF,dk)*sin(qF.w)+aF*(dot(aF,dk)*(1.0-cos(qF.w)));
    }
    /* Neither a trench nor an arc is uniform along strike: a trench deepens and
       shoals by a kilometre over a few hundred km, and an arc is a chain of
       volcanoes, not a wall. Computed once here: it varies over 70-800 km, far
       wider than any stencil, and per tap it cost 3.5 ms on a coastal close-up.
       NOR IS A TRENCH STRAIGHT (3.19). The axes come from a plate model's
       polylines, straight for hundreds of km between vertices. Real trenches
       are festoons -- arcs convex toward the ocean, meeting at cusps (the
       Aleutians, the Kurils, Izu-Bonin and the Marianas): a creased noise
       (1 at a crease, -1 between) bows the axis +-30 km with sharp landward
       cusps, a finer term wanders +-12 km over ~200 km, and the axis steps
       sideways ~20 km where the trench is segmented. The floor is 4-24 km
       wide, the terrace sits 16-28 km up the landward wall, the trench is
       deepest mid-arc and shallower at the cusps, and here and there it
       shoals by nearly half where a ridge or seamount chain is carried in. */
    float n1=vnoise3(kS*7.0+vec3(2.3,7.1,4.4));
    float cusp=clamp(1.0-abs(n1-0.5)/0.15,-1.0,1.0);
    gTrMe=30.0*cusp+24.0*(vnoise3(kS*30.0+vec3(5.5,1.2,8.8))-0.5)
         +22.0*(smoothstep(0.42,0.58,vnoise3(kS*13.0+vec3(8.2,6.4,0.9)))-0.5);
    gTrFW=2.0+10.0*smoothstep(0.30,0.80,vnoise3(kS*9.0+vec3(9.1,3.3,6.6)));
    gTrBen=16.0+12.0*vnoise3(kS*30.0+vec3(1.7,4.9,2.2));
    gTrKS=kS;
    gTrAK=(0.78+0.44*vnoise3(kS*22.0))*mix(1.08,0.80,smoothstep(0.2,1.0,cusp))
         *(1.0-0.45*smoothstep(0.62,0.90,vnoise3(kS*28.0+vec3(6.3,2.9,5.1))));
    gTrArcK=0.22+0.78*smoothstep(0.40,0.78,vnoise3(kS*95.0+vec3(3.7,1.3,-2.1)));
    // where the distance is not trusted, every along-strike term goes neutral
    gTrMe*=gTrRel; gTrAK=mix(1.0,gTrAK,gTrRel);
    gTrFW=mix(6.0,gTrFW,gTrRel); gTrBen=mix(22.0,gTrBen,gTrRel);
    gTrArcK*=arcOK;
  }
  /* Substrate, read early because elevDetail needs it to decide how much relief
     this ground carries -- see the amplitude note there. */
  gHard=mix(texture2D(surfA,wA(uv)).g, texture2D(surfB,wB(uv)).g, mixf);
  /* Fold fabric. The stored double angle is halved back into an axis and then
     lifted into 3-D on the local east/north frame, because the noise it steers
     is evaluated on the sphere and a 2-D angle cannot rotate a 3-D domain. */
  if(uFore>0.5){
    vec3 F=stkFore(wA(uv)).rgb;
    gFore=F.r*620.0 - F.g*90.0;      // moat down, forebulge up
    /* A FORELAND IS A SEDIMENT BASIN, and saying so is most of what makes it
       visible. The flexural deflection alone is honest but slight -- a few
       hundred metres, because a real foreland is filled as fast as it subsides,
       so its topographic expression is a low PLAIN and not a hole. What the eye
       actually reads at this scale is the fill: the Ganges, the Po and the
       Chaco are flat alluvium, not shield. So push the substrate toward soft
       sediment in proportion to the moat, which flattens the procedural relief
       through elevDetail's amplitude term and moves the lithology colour off
       hard rock at the same time. Physically it is the same statement as the
       subsidence, and it costs nothing -- gFore is already in hand. */
    gHard=mix(gHard, 0.05, clamp(F.r*620.0/260.0, 0.0, 0.85));
  }
  if(uTect>0.5){
    /* The belts' mask is drawn in 40 km cells and ends in stairs: the lookup
       wanders with the crust, so its edge does too (3.33). */
    vec3 dtk=dirFromUv(uv), mtk=matDir(dtk);
    vec3 wtk=((vec3(vnoise3(mtk*60.0),vnoise3(mtk*60.0+17.0),vnoise3(mtk*60.0+37.0))-0.5)*70.0
             +(vec3(vnoise3(mtk*190.0),vnoise3(mtk*190.0+17.0),vnoise3(mtk*190.0+37.0))-0.5)*30.0)/6371.0;
    vec4 T=stkTect(wA(uvFromDir(normalize(dtk+wtk-dtk*dot(wtk,dtk)))));
    gShort=T.r;
    gArc=(1.0-T.a)*uArcK;
    float fc2=T.g*2.0-1.0, fs2=T.b*2.0-1.0;   // NOT c2/s2 -- s2 is the climate sin^2(lat)
    float th=0.5*atan(fs2,fc2);
    float lo=radians(uv.x*360.0-180.0), la=radians(uv.y*180.0-90.0);
    vec3 Eh=vec3(-sin(lo), cos(lo), 0.0);
    vec3 Nh=vec3(-sin(la)*cos(lo), -sin(la)*sin(lo), cos(la));
    gFold=normalize(Eh*cos(th)+Nh*sin(th)+vec3(1e-9));
  }
  if(uAtlasOn>0.5 && uFoldOn>0.5 && uFoldK>0.0 && gShort>0.08) foldAt(uv);   // eight taps nobody reads at uFoldK 0
  if(uAtlasOn>0.5 && uDrainOn>0.5 && gShort<0.30) drainAt(uv);
  // Set the water surface BEFORE anything reads z, because elevDetail() tests
  // it while it is still shaping the terrain. Plain sample, no shoreline
  // jitter: this decides land-or-sea, and a wobbling decision would crawl.
  /* MAX, not mix, and gated by uDry. Two separate reasons.

     MAX: the mask is baked on the 5 Ma keyframe only, so a linear blend against
     its neighbours leaks a partial drawdown across the entire 0-10 Ma span --
     which is why the Mediterranean was found half-drained at 3 Ma, an age where
     the crisis was already 2.4 Myr over.

     uDry: even with max, one keyframe covers 5 Myr of a 640 kyr event. The JS
     side gates on the actual age so the basin is drained for about two frames
     around 5 Ma and is simply the sea everywhere else.

     And wl is the BRINE SURFACE, not minus infinity. That is what makes the
     water pool by itself: the shader already draws sea wherever the ground is
     below the water surface, so setting that surface to -2800 m leaves the
     deep depocentres flooded and everything above them a salt flat, following
     the real bathymetry with no separate lake mask at all. */
  vec4 wqa=texture2D(waterA,wA(uv)), wqb=texture2D(waterB,wB(uv));
  /* G is the coast distance now (coast_edge.py, 3.20: 1..250), and the dry
     flag is its top code alone. */
  float dryb=max(smoothstep(0.985,0.998,wqa.g), smoothstep(0.985,0.998,wqb.g))*uDry;
  if(uDry>1.5) dryb=smoothstep(0.985,0.998, uDry<2.5 ? wqa.g : wqb.g);
  /* The shelf break as a distance: warped with the crust like the lake depth,
     interpolated between the two keyframes as a distance (so the edge moves
     smoothly instead of cross-fading), thresholded at one pixel. 0 in either
     file means "no field", and the palette keeps its smoothed-depth edge. */
  if(wqa.b>0.002 && wqb.b>0.002){
    /* 3.33: the lookup wanders a few km with the crust, so the edge has the
       spurs and gullies of a real one between texels 20 km apart. The baked
       number is a distance on a real slope and rises slowly on a gentle floor
       (shelf_edge.py), so an edge a few units wide is crisp on the one and tens of
       km soft on the other; gShelfS says which this is.
       3.34: never narrower than 9 km, or from close up a shelf is a strip of flat paint. */
    vec3 dsh=dirFromUv(uv), msh=matDir(dsh);
    vec3 wsh=(vec3(vnoise3(msh*70.0),vnoise3(msh*70.0+19.3),vnoise3(msh*70.0+41.7))-0.5)*11.0
            +(vec3(vnoise3(msh*210.0+7.0),vnoise3(msh*210.0+27.1),vnoise3(msh*210.0+53.9))-0.5)*5.0
            +(vec3(vnoise3(msh*620.0+3.0),vnoise3(msh*620.0+31.1),vnoise3(msh*620.0+61.9))-0.5)*2.0;
    /* 3.45: the surveyed shelves of today vary in width by half within a few hundred km. The old ones ran beside their coasts
       like a hem, so their edge is bent at 250 and 90 km. */
    wsh+=((vec3(seamNoise(msh,26.0,5.0),seamNoise(msh,26.0,35.0),seamNoise(msh,26.0,65.0))-0.5)*150.0+(vec3(vnoise3(msh*68.0+2.0),vnoise3(msh*68.0+22.0),vnoise3(msh*68.0+52.0))-0.5)*48.0)*clamp((uCoast.y-1.5)/4.5,0.0,1.0);
    wsh*=1.0/6371.0;
    vec2 ush=uvFromDir(normalize(dsh+wsh-dsh*dot(wsh,dsh)));
    vec4 sha=texture2D(waterA,wA(ush)), shb=texture2D(waterB,wB(ush));
    float sdk=(mix(sha.b,shb.b,mixf)*255.0-128.0)*(40.0/127.0);   // km, + on the shelf side
    gShelfE=smoothstep(0.0,1.0,clamp(0.5+sdk/max(1.6*fwidth(sdk),9.0),0.0,1.0));
    gShelfK=sdk; gShelfS=smoothstep(0.25,0.70,fwidth(sdk)/max(gPxKm,1e-3));
  }
  wl = dryb>0.5 ? -2350.0 : 0.0;   // brine surface; deeper ground floods itself
  float lat=90.0-uv.y*180.0;
  // Distance from the pole, 1 in the open, 0 at the singularity. Used to fade
  // out every per-pixel computation that depends on the longitude direction --
  // relief gradient, fine mottle, snow grain -- because at the pole all the
  // texture columns converge to a point and any of them, sampled at a fixed uv
  // step, reads across the pole and throws a radial starburst.
  float lonD=uv.x*360.0-180.0;
  float s2=sin(radians(lat)); s2*=s2;
  vec3 sdir=dirFromUv(uv);   // 3D position on the unit sphere (hoisted: the pole de-streak needs it)
  gPxC=3185.5*(length(dFdx(sdir))+length(dFdy(sdir)));     // km a pixel, for the shoreline, before anything branches

  /* ================== POLE-CORRECT FIELD SAMPLING ==================
     Everything that made the poles warp follows from ONE fact: an
     equirectangular field packs the same 2048 longitude columns into every
     latitude row, so near a pole those columns are metres apart on the ground
     while the rows stay ~20 km apart. That has TWO distinct consequences, and
     they need different cures.

     (1) ALIASING. Sampling a wildly oversampled signal per pixel reads
     sub-texel noise, which fans out of the pole as radial spokes. Cure: a
     low-pass matched to REAL DISTANCE -- average the field over a small circle
     ON THE SPHERE (constant arc radius, so the footprint is a true disc on the
     ground, about two field cells across). Away from the pole that is a
     sub-texel blur and changes nothing. At the pole it spans the converging
     columns and averages away exactly the aliasing -- while real geography
     SURVIVES, because the disc is centred on this pixel: a coastline running
     past the pole keeps ocean on one side and land on the other.

     Note what NOT to do: average around the LATITUDE RING. That is radially
     symmetric by construction, so it replaces the cap with a uniform disc, and
     wherever the ring crosses land it paints the entire polar ocean as land.
     Both failures showed up as a hard-edged circle centred on the pole.

     (2) A ROTATING LIGHT. The hillshade lights terrain from a fixed direction
     in the LOCAL east/north frame -- the cartographic convention -- but "east"
     swings through a full turn around the pole, so the apparent sun azimuth
     spins with it and the relief reads as a pinwheel that no amount of field
     filtering can remove. Cure: blend the sun into a frame fixed in WORLD space
     (t1/t2, built off the X axis) over the same band, so it stops spinning.

     Elevation, gradient and ruggedness all come from the SAME six taps, so the
     polar cap costs one ring rather than four separate probes. */
  vec3 Eax=cross(vec3(0.0,1.0,0.0), sdir); float _el=length(Eax);
  Eax = _el>1e-4 ? Eax/_el : vec3(1.0,0.0,0.0);   // local east
  vec3 Nax=cross(sdir, Eax);                       // local north
  /* Two polar weights, because the two cures have different natural ranges.
     pwL (wide, ~70-84 deg) rotates the SUN into a world-fixed frame -- the light
     starts visibly spinning well before the cap. pw (tight, ~80-88 deg) drives
     the on-sphere sampling disc, which is now only a final polish: the bulk of
     the aliasing is removed in the PIPELINE by build_fields.polar_lowpass, which
     band-limits each row to the resolution its latitude can actually carry. Two
     mild filters beat one heavy one -- over-blurring here is what stripped the
     caps of detail before. */
  /* WIDE bands, and that is the whole fix. Both of these were narrow -- pw ran
     from 0.985 to 0.9995, which is 80.1 to 88.4 degrees -- and a narrow ramp
     does not hide a transition, it DRAWS one: the visible circle stamped around
     Antarctica is this smoothstep's own leading edge, not anything in the data.
     Meanwhile the starburst it was meant to suppress is plainly visible from
     about 55 degrees out, long before either weight had begun.

     Longitude crowding is not a polar phenomenon with an edge; it is continuous
     and goes as 1/cos(lat) everywhere. So the correction has to begin where the
     crowding begins and arrive gradually. 0.78 is 51 degrees and 0.89 is 63 --
     by which point columns are already 1.6x and 2.2x over-sampled. Spread over
     30-plus degrees there is no edge left to see. */
  /* ...EXCEPT THE LIGHT (3.16). pwL turns the sun from the north-west of the
     local frame into the world-fixed ring frame, and it began at 51 degrees
     with the sampling correction: across 51-80 the light's direction swung
     with longitude, so whole coasts were lit from behind -- east Baffin, lit
     from the east-south-east, drew as a flat dark band 300 km long (?show=15),
     the "dark bare-rock areas on present-day polar land". The light needs the
     ring frame only where north-west stops meaning anything, at the pole
     itself, so it turns over 72-88 degrees; the sampling keeps its wide ramp. */
  float pwL=smoothstep(0.9511,0.9994,abs(sdir.y));
  float pw=smoothstep(0.890,0.9990,abs(sdir.y));
  /* PIXEL FOOTPRINT on the sphere (fidelity round iter 5). Fine sea-floor
     texture -- 2-5 km abyssal hills, ridged creases -- undersamples into
     blotch when a pixel spans more ground than the feature: the "speckle"
     bands at wide zoom were exactly that. fwidth of the DIRECTION is seam-
     safe (uv wraps at the antimeridian; sdir does not). ~1 at close zoom,
     grows as the camera pulls out; each fine system fades by it, which is a
     mip in spirit for texture that never had mips. */
  float sfoot=length(fwidth(sdir))*2048.0;
  gFineFade=1.0-smoothstep(3.2,8.5,sfoot)*0.85;
  /* Close zoom, as a weight: 1 where a pixel is under ~2.5 km, 0 past ~6 (the
     crispness round). Both latitude branches read it -- the land gradient
     below, the grain in the colour block -- so it is set before they split;
     set inside one branch, everything above 63 degrees kept the old clouds. */
  gNearW=uNearK.x>0.0 ? 1.0-smoothstep(uNearK.z,uNearK.w,sfoot*3.11) : 0.0;
  /* World-fixed tangent frame for the cap. Built from the X axis, NOT from east:
     a frame that spins around the pole would make neighbouring pixels sample
     different points and re-introduce the very jitter this removes. */
  vec3 t1=vec3(1.0,0.0,0.0)-sdir*sdir.x; float _tl=length(t1);
  t1 = _tl>1e-4 ? t1/_tl : vec3(0.0,0.0,1.0);
  vec3 t2=cross(sdir,t1);
  float rug, gE, gN, z;
  /* rugC: THE SAME RELIEF, LESS THE FIELD'S WHOLE ERROR, for decisions (the
     colour round). rug allows half a code, the quantisation step, because the
     hillshade needs every metre of a high plateau's real relief. But the
     elevation ships as lossy AVIF, and its transform blocks add about a code
     more at their edges: on the Alberta prairie the x-step across a 16-texel
     block boundary averages 0.96 codes against 0.31 inside a block (3.1x;
     2.0x at 8 texels), and a code there is 36 m. Where real relief is a code
     or two, those edges ARE rug -- blocks and stripes along the texel grid --
     and every threshold keyed to it drew them: bare rock above an aridity-
     lowered treeline, alluvium, erg and hamada, the dissection gate. A
     threshold turns a one-code step into a hard edge, so anything that
     DECIDES by relief reads rugC, which allows a code and a half; anything
     that merely scales with it (the hillshade, the detail's amplitude) keeps
     rug. Lossless elevation would remove the cause at 5.2x the bytes. */
  float rugC;
  vec3 gAx1, gAx2; float g1, g2, gMacroW;
  /* The base field's own gradient over +/-31 km as a world tangent vector in
     metres per metre, and the mean of the four macro taps (+/-137 km): what
     the erosion relief is steered and sized by. Both come from taps the
     branches below already take, so nothing is read twice. */
  vec3 gEnv3=vec3(0.0); float gMac=0.0; float gMacMin=0.0;
  /* The macro (+/-137 km) difference on land, in the branch frame, kept apart
     so an ice sheet can keep the regional slope and drop the bed's relief. */
  vec2 gMacD=vec2(0.0);
  /* How far this point stands above its own surroundings. Free: the four wide
     taps the dequantisation already needs are exactly the ring to measure it
     against. Used to keep ridge-parallel fabric off volcanoes -- see the note
     where it is consumed. */
  float prom=0.0;
  /* The shallowest of those same four taps. A continental slope has a SHELF
     above it; a seamount and a ridge flank do not. Free, and it is the only
     honest way to tell them apart per pixel. */
  float shelfHi=-12000.0;
  /* How much of that ring of taps is land, soft across the waterline: the
     shore's nearness for what is drawn on the water and must hug it (the
     sediment plumes). Free, from the same taps. */
  float landRing=0.0;
  if(pw>0.004){
    float r=3.6/2048.0*PI;                  // blur radius AND gradient baseline (same angle at 2048 rows)
    /* Near a pole a ring of one size copied a mountain front onto the plain before it, and the sand ended on that line (450 Ma):
       inland, where the sand is laid, its size varies from place to place (3.54). */
    float z0p=baseElev(uv);
    if(uCarveIn>4.5 && z0p>220.0){ vec3 mR=matDir(sdir); r*=1.0+smoothstep(220.0,400.0,z0p)*(0.95*(vnoise3(mR*265.0+13.0)-0.5)+0.55*(vnoise3(mR*780.0+5.0)-0.5)); }
    float sum=0.0; vec2 gv=vec2(0.0); float seaP=0.0;
    for(int k=0;k<6;k++){
      float a=(float(k)+0.5)/6.0*2.0*PI;
      vec2 dk=vec2(cos(a),sin(a));
      float v=baseElev(uvFromDir(normalize(sdir+(t1*dk.x+t2*dk.y)*r)));
      sum+=v; gv+=v*dk; landRing+=smoothstep(wl-40.0,wl+40.0,v)/6.0; seaP+=step(v,wl);
    }
    gv*=2.0/6.0;                            // ring moment -> gradient, in t1/t2
    // 1.78 puts rug on the same slope scale as the non-polar probe below, so
    // the detail character does not step at the branch. The ring mean less
    // the centre is its second difference (x4 to the sum of the two axes'),
    // for the same reason as there: relief, not slope, or crests read flat.
    float qP=0.5*0.0156863*sqrt(Z_RANGE*max(z0p,1.0));
    float lapR=4.0*(sum/6.0-z0p);
    vec3 dP=vec3(gv*1.78, lapR);
    vec3 dPc=sign(dP)*max(abs(dP)-3.0*qP,0.0);   // a code and a half: rugC, above
    rugC=clamp(length(dPc)/460.0,0.0,1.0);
    dP=sign(dP)*max(abs(dP)-qP,0.0);             // less half a code, as below
    rug=clamp(length(dP)/460.0,0.0,1.0);
    gEnv3=(t1*gv.x+t2*gv.y)/(r*6.371e6);    // metres over the ring radius -> m/m
    float zb=mix(baseElev(uv), sum/6.0, pw);
    z=elevDetail(zb, matDir(sdir), rug);
    gSeaTaps=seaP/6.0;
    if(uCoast.x>0.0 && uShoreB.x>0.5 && seaP>0.5 && seaP<5.5 && wl>-1.0 && abs(z-wl)<220.0)
      z=shoreZ(sdir, z, zb, min(length(gv)/(r*6371.0), 30.0));
    // The gradient stays in ring-frame COMPONENTS here; the shared
    // submarine machinery below runs in whatever frame the branch hands
    // it (gAx1/gAx2), and east/north conversion happens once at the end,
    // so nothing steps as pw crosses its threshold.
    /* Macro at full weight above 63 -- that is the point of the shared
       block -- EXCEPT the last degree around the grid singularity, where all
       4096 columns of the equirect bake converge and a 14-texel second
       difference reads the data's own azimuthal smear as radial spokes. */
    gAx1=t1; gAx2=t2; gMacroW=1.0-smoothstep(0.99985,0.99999,abs(sdir.y));
    g1=gv.x; g2=gv.y;
    /* DETAIL REACHES THE POLAR GRADIENT TOO (fidelity round, 2026-07-31).
       The ring average above is the anti-starburst cure for the BASE field --
       but it also silently deleted the procedural detail from the hillshade
       everywhere poleward of ~63 deg, and the gradient is what makes detail
       VISIBLE (H7): shields and tundra rendered as blank card, which is the
       flat polar land the user flagged. The detail term is isotropic 3D noise
       evaluated on the sphere; it has no polar pathology, so its own central
       difference, taken in the same world-fixed frame as the ring and with
       the base height held constant (so the base cancels and only detail
       remains), is safe at 90 degrees exactly. Land only, mirroring the
       submarine base-only gradient decision. */
    if(zb>=wl){
      if(gNearW<0.999){
        float ddc=2.4/2048.0*PI;
        float dT1=elevDetail(zb, matDir(normalize(sdir+t1*ddc)), rug)
                 -elevDetail(zb, matDir(normalize(sdir-t1*ddc)), rug);
        float dT2=elevDetail(zb, matDir(normalize(sdir+t2*ddc)), rug)
                 -elevDetail(zb, matDir(normalize(sdir-t2*ddc)), rug);
        g1+=dT1*0.5*(1.0-gNearW); g2+=dT2*0.5*(1.0-gNearW);
      }
      /* ...and at close zoom its own slope over ~a pixel, as in the branch
         below, in this branch's units (a difference over the ring radius r). */
      if(gNearW>0.001){
        float dl=max(0.7*sfoot*3.11, 0.35)*(1.0/6371.0);
        float kN=(r/dl)*uNearK.y*gNearW;
        g1+=(elevDetail(zb, matDir(normalize(sdir+t1*dl)), rug)-z)*kN;
        g2+=(elevDetail(zb, matDir(normalize(sdir+t2*dl)), rug)-z)*kN;
      }
    }
  } else {
    float rda=3.2/2048.0*PI;
    float zEp=baseElev(uvFromDir(normalize(sdir+Eax*rda))), zEm=baseElev(uvFromDir(normalize(sdir-Eax*rda)));
    float zNp=baseElev(uvFromDir(normalize(sdir+Nax*rda))), zNm=baseElev(uvFromDir(normalize(sdir-Nax*rda)));
    float rE=zEp-zEm, rN=zNp-zNm;
    landRing=0.25*(smoothstep(wl-40.0,wl+40.0,zEp)+smoothstep(wl-40.0,wl+40.0,zEm)
                  +smoothstep(wl-40.0,wl+40.0,zNp)+smoothstep(wl-40.0,wl+40.0,zNm));
    /* LOCAL RELIEF, NOT LOCAL SLOPE. rug was the first difference alone, and
       a first difference is ZERO on every crest and every valley axis: through
       a rugged range it read saturated on the flanks and fell to nothing
       along each ridge and thalweg (?show=6: white with black squiggles).
       Everything keyed to it followed -- the bare-rock gate put the lowland
       colour back along the lines (the orange and pale-green squiggles on the
       belts), and the detail amplitude pulsed with the phase of the ranges.
       The second difference over the same taps is largest exactly where the
       first vanishes; for a ridge spacing of four baselines (~125 km) the sum
       of their squares is the same at crest, flank and floor. */
    /* And every difference less ONE CODE of the shipped elevation first,
       (4/255) sqrt(8000 z): on a plain the 8-bit field is a stair of flat
       terraces a code apart (40 m at 800 m), and a difference straddling a
       step read a code of relief along every code contour -- the prairie
       squiggles, and blocks along the texel grid once the second difference
       joined in. HALF a code: a whole one (77 m at 3 km) also erased the real
       relief of high plateaus and put the lowland colour on a belt's crest. */
    float z0r=baseElev(uv);
    float qR=0.5*0.0156863*sqrt(Z_RANGE*max(z0r,1.0));   // half a code: a whole one flattened real high plateaus
    vec4 dR=vec4(rE, rN, zEp+zEm-2.0*z0r, zNp+zNm-2.0*z0r);
    vec4 dRc=sign(dR)*max(abs(dR)-3.0*qR,0.0);  // a code and a half: rugC, above
    rugC=clamp(length(dRc)/460.0,0.0,1.0);
    dR=sign(dR)*max(abs(dR)-qR,0.0);
    rug=clamp(length(dR)/460.0,0.0,1.0);
    gEnv3=(Eax*rE+Nax*rN)/(2.0*rda*6.371e6);
    z=elevAt(uv,rug);
    /* THE WATERLINE, NATURAL (3.17). Every coast was the zero contour of a
       ~10 km field -- smooth at every scale under ~20 km, Norway with no
       fjords, every palaeo-coast a generalised curve -- because the procedural
       relief is barred from moving it: noise at the waterline speckled every
       shore with specks and tide-pools. This moves the waterline SIDEWAYS
       instead, by a first-order domain warp: the regional slope times a
       lateral displacement of a few km, from three octaves of 40, 20 and 10 km
       only -- headlands and bays, never specks. Rugged ground (hard substrate)
       gets the larger displacement, soft sediment coasts the smaller. Keyed to
       the material coordinate, so the pattern rides the rock and the shore
       wanders across it as the sea rises and falls. The pixel only: the
       shading keeps the base field's slope, and nothing far from the
       waterline changes. */
    /* Only in the coastal zone: the four taps 31 km out must include both land
       and sea, or a mountain front's regional slope floods pools on the flat
       plain at its foot and raises islets far out on a shelf. The slope is
       capped for the same reason: 62 km of baseline that reaches a range
       overstates how steep the shore itself is. */
    float nWt=step(zEp,wl)+step(zEm,wl)+step(zNp,wl)+step(zNm,wl);
    bool coastal = z<wl ? nWt<3.5 : nWt>0.5;
    gSeaTaps=nWt*0.25;
    if(uCoast.x>0.0 && uShoreB.x>0.5 && coastal && wl>-1.0 && abs(z-wl)<220.0){
      // the waterline from the baked coast distance, moved by a true warp: see shoreZ
      z=shoreZ(sdir, z, z0r, min(length(vec2(rE,rN))/(2.0*rda*6371.0), 30.0));
    } else if(uCoast.x>0.0 && uShoreB.x<=0.5 && coastal && abs(z-wl)<160.0){
      float gm=min(length(vec2(rE,rN))/(2.0*rda*6371.0), 30.0);   // m per km
      float wk=uCoast.y*mix(0.45,1.35,gHard);                 // km
      float band=clamp(gm*wk*2.6, 4.0, 160.0);
      float kw=1.0-smoothstep(0.55*band, band, abs(z-wl));
      if(kw>0.0){
        vec3 mc=matDir(sdir);
        float cn3=(vnoise3(mc*160.0)-0.5)*1.0+(vnoise3(mc*320.0+vec3(5.1,2.3,7.7))-0.5)*0.55
                 +(vnoise3(mc*640.0+vec3(1.9,8.3,3.1))-0.5)*0.30;
        z+=clamp(gm*wk*cn3*2.2, -0.8*band, 0.8*band)*kw*uCoast.x;
      }
    }
    /* AND THIS ONE KEEPS ITS ANGLE TOO, which is not the obvious choice and is
       worth the note. The tempting move when the grid doubles is to halve the
       gradient baseline and "use" the new resolution. Measured, that makes the
       sea floor WORSE, and the reason is the shrinkage below: quantisation
       error is bounded per SAMPLE, so it does not shrink when the baseline
       does, while the true relief across the baseline does. Abyssal slopes run
       2-5 m/km, so over 35 km a real difference is 75-180 m against an 89 m
       quantum -- workable -- and over 23 km it is 50-120 m, which the shrinkage
       then discards as indistinguishable from encoding noise. The rendered
       abyss went flat, and the field was not at fault: it carries MORE at every
       band than before (10-30 km: 61 m against 41; 30-80 km: 154 against 87).

       So the finer grid pays out as better-resolved margins, seamounts and
       fracture zones and as the absence of the aliasing staircase -- not as a
       shorter probe. 2.4 texels of 2048 rows is the same 35 km it always was. */
    float da=2.4/2048.0*PI;
    /* UNDERWATER, the gradient reads the BASE field only. The four elevAt
       taps re-run the full two-fractal detail stack each, and on submarine
       ground the detail's contribution to a 23.5 km central difference is
       high-frequency jitter the abyssal fabric already owns -- the 2026-07-30
       A/B was judged on screen: on land the jitter is load-bearing texture
       and stays; on ocean crust the base-only gradient reads as well or
       better. Ocean covers most pixels in most framings, so this sheds four
       ten-octave walks from the majority of fragments while land shading
       stays bit-identical. */
    gAx1=Eax; gAx2=Nax; gMacroW=1.0-pw;
    if(z<wl){
      g1=baseElev(uvFromDir(normalize(sdir+Eax*da)))-baseElev(uvFromDir(normalize(sdir-Eax*da)));
      g2=baseElev(uvFromDir(normalize(sdir+Nax*da)))-baseElev(uvFromDir(normalize(sdir-Nax*da)));
    }else{
      /* THE DETAIL'S OWN SLOPE AT CLOSE ZOOM (the crispness round). These four
         taps difference base AND detail 47 km apart, and for the base that is
         a gradient; for the detail's octaves finer than the baseline it is
         two unrelated samples of noise. At globe zoom that is the grain the
         land is meant to have, a pixel wide. At close zoom a pixel is ~1 km
         and it draws as 5-20 km clouds of light and shade that belong to no
         hill -- no lit side, no shadowed side, and a third of the ground
         clamped flat at hs=0 (?show=15 at zoom 1.35, the Po plain as mottled
         as the Alps). So as the footprint shrinks the far taps read the base
         only, and the detail joins through its gradient over ~a pixel, which
         the difference itself low-passes at the pixel (a forward difference
         of half-width dl passes nothing finer than ~2 px). The base holds
         constant across the near taps, so only the detail is differenced. */
      float wNr=gNearW;
      if(wNr<0.999){
        g1=elevAt(uvFromDir(normalize(sdir+Eax*da)),rug)-elevAt(uvFromDir(normalize(sdir-Eax*da)),rug);
        g2=elevAt(uvFromDir(normalize(sdir+Nax*da)),rug)-elevAt(uvFromDir(normalize(sdir-Nax*da)),rug);
      }
      if(wNr>0.001){
        float b1=baseElev(uvFromDir(normalize(sdir+Eax*da)))-baseElev(uvFromDir(normalize(sdir-Eax*da)));
        float b2=baseElev(uvFromDir(normalize(sdir+Nax*da)))-baseElev(uvFromDir(normalize(sdir-Nax*da)));
        float dl=max(0.7*sfoot*3.11, 0.35)*(1.0/6371.0);
        float nE=elevDetail(z0r, matDir(normalize(sdir+Eax*dl)), rug)-z;
        float nN=elevDetail(z0r, matDir(normalize(sdir+Nax*dl)), rug)-z;
        float kN=(2.0*da/dl)*uNearK.y;
        g1=mix(g1, b1+nE*kN, wNr); g2=mix(g2, b2+nN*kN, wNr);
      }
    }

  }

  /* SHARED SUBMARINE/LAND MACHINERY -- BOTH LATITUDE BRANCHES (user
     round, 2026-07-31). Everything from the macro relief through the
     shrinkage below used to live only in the sub-63-degree branch: the
     polar ocean rendered as a flat disc with a faint ring where the
     systems cut out, and every low-latitude improvement made the disc
     MORE conspicuous, which is exactly what the user reported. All taps
     step in the branch's tangent frame (gAx1/gAx2 -- east/north below
     63 degrees, the world-fixed ring frame above) and read the field at
     the result, so every sample is pole-safe by construction; the
     east/north conversion happens once at the end. gMacroW replaces the
     old (1.0-pw) macro fade, which lived in a branch where pw<=0.004 --
     a fade that never faded; the polar side runs macro at full weight,
     which is the point. */
  float da=2.4/2048.0*PI;
  if(z<wl){
    /* Submarine MACRO relief (iter 4): a continental slope, trench wall
       or ridge flank is a 100-300 km form -- what a bathymetric framing
       is made of. ~137 km second difference at lower weight because
       submarine forms are steeper than anything on land. */
    float daMo=14.0/2048.0*PI;
    g1+=(baseElev(uvFromDir(normalize(sdir+gAx1*daMo)))-baseElev(uvFromDir(normalize(sdir-gAx1*daMo))))*0.22*gMacroW;
    g2+=(baseElev(uvFromDir(normalize(sdir+gAx2*daMo)))-baseElev(uvFromDir(normalize(sdir-gAx2*daMo))))*0.22*gMacroW;
  }else{
    /* MACRO RELIEF (iter 3): the basin-and-swell band the 23.5 km
       gradient is too short to feel, folded into the same normal. */
    float daM=14.0/2048.0*PI;
    float mE1=baseElev(uvFromDir(normalize(sdir+gAx1*daM))), mE2=baseElev(uvFromDir(normalize(sdir-gAx1*daM)));
    float mN1=baseElev(uvFromDir(normalize(sdir+gAx2*daM))), mN2=baseElev(uvFromDir(normalize(sdir-gAx2*daM)));
    g1+=(mE1-mE2)*0.50*gMacroW;
    g2+=(mN1-mN2)*0.50*gMacroW;
    gMac=0.25*(mE1+mE2+mN1+mN2);
    gMacMin=min(min(mE1,mE2),min(mN1,mN2));   // the massif's interior (the mass-elevation effect)
    gMacD=vec2(mE1-mE2, mN1-mN2)*gMacroW;
  }
    /* DEEP WATER: take the same gradient over a wider baseline too, and blend
       to it with depth. The elevation field is 8-bit over a signed-square
       range, so at abyssal depth ONE quantisation level is 105 m -- and this
       gradient feeds a normal of (-gE, gN, 300), where 105 is a nineteen-degree
       tilt. On a plain that is genuinely flat, the field hops between two
       adjacent levels in an irregular texel-scale pattern and every hop threw
       the surface normal nineteen degrees, which is a speckle no fabric can be
       tuned out from underneath. Measured on the shipped field: half of all
       adjacent abyssal cells differ by exactly zero and the 95th percentile is
       two levels, i.e. the signal down there IS the staircase.

       Widening the baseline to three texels averages the staircase away. It
       costs nothing real, because the baked field holds nothing finer than
       that in the abyss by design -- ridges, trenches, fracture zones and
       plateaus are all half a degree and wider, and everything below that is
       procedural and added after this point. Rescaled by da/db so a true slope
       reads the same on either baseline and nothing steps as the blend
       crosses. */
    /* Blending a fraction of the wide baseline in was the wrong shape of fix,
       and measurement says so: it leaves 40% of every terrace wall standing,
       and 40% of a nineteen-degree tilt is still eight degrees of hillshade on
       ground that is genuinely flat. On the shipped field 75% of adjacent
       abyssal cells are IDENTICAL and only 27 of the 256 levels are used below
       3.5 km, so what the hillshade was drawing out there was not terrain at
       all -- it was the CONTOURS of the terraces, closed loops following the
       level sets of a smooth field. That is the maze, and it is why the abyss
       read as marbled no matter what the procedural fabric did underneath it.

       The right fix is available because the artefact is exactly characterised.
       Quantisation error is bounded: each sample is within half a level of the
       truth, so a DIFFERENCE of two samples is within one level, and one level
       here is a known function of depth --

           z = -d*d*Z_RANGE  =>  dz/dlevel = 2*|d|*Z_RANGE*(2/255)

       -- about 89 m at 4 km depth and 109 m at 6 km. So any residual smaller
       than that is fully explained by the encoding and carries no information,
       while anything larger is real relief the encoder could not have invented.
       Soft-threshold the residual at one level (the standard shrinkage rule,
       and here the noise bound is exact rather than estimated) and the staircase
       goes completely, with no cap needed.

       This PROTECTS the features the old cap existed to save, rather than
       trading against them: a fracture zone is ~430 m over two texels, so it
       passes at 430-105 = 325 m, against 40% = 172 m before. Thresholding the
       residual's MAGNITUDE rather than each component keeps it isotropic --
       per-component shrinkage would bite along the axes and print a grid. */
    /* The baseline is now EIGHT texels, not 2.9, and that is only affordable
       because of the shrinkage below. Terraces average about four texels wide,
       so a 2.9-texel window still straddles one or two edges and its gradient
       swings by a third depending on which -- a weaker maze, but a maze, and it
       was still plainly visible at globe zoom. A window several terrace widths
       across reads the true regional slope instead.

       Widening used to be the thing that could not be done, because it erases
       fracture zones. Under a plain blend that is true. Under shrinkage it is
       the opposite: what the residual has to clear is one quantisation level,
       and widening the window makes the terrace's contribution to the WIDE
       gradient smaller, so the residual at a terrace edge grows closer to
       exactly one level and is removed more completely -- while a fracture zone,
       a symmetric trough that the wide window sees as no slope at all, keeps
       nearly its whole sharp gradient. The fix and the feature stopped being in
       competition the moment the test became amplitude rather than scale. */
    /* Engaged from 900 m, not 2200. The quantum is a function of depth and it
       is already 55 m at 1.5 km and 70 m at 2.5 km -- on a ridge flank or an
       upper slope that is still several times the real relief between two
       texels, and those are precisely the places the granular speckle sat.
       Waiting for the abyss meant the correction switched on only after the
       artefact had stopped mattering. */
    /* Applied to ALL submarine ground, shelves included. The shelf edges and
       upper slopes were the worst of the stipple -- 303 m rms of texel-scale
       content there against 108 on the abyss -- and they were outside the band
       this ever touched. Fades in below 80 m, which leaves the surf zone and
       the lagoons alone; everything deeper than that is being described by a
       grid too coarse to describe it. */
    /* THE GATE IS COMPUTED FROM A SMOOTHED DEPTH (fidelity round iter 6 --
       and this one was proven, not guessed: an early-return probe of qw
       showed the margin lace IS the gate. z on the shelf band carries the
       field's own +/-150 m texel noise, and a 110 m ramp over that noise is
       a per-pixel coin flip between the RAW narrow gradient and the SHRUNK
       one -- the bright ridged lace outlining every margin was the flicker
       between two shading regimes, invisible to every per-system kill
       switch because it was never a system. H8's standing rule: smooth the
       input of a steep threshold. Five base taps at ~60 km give a depth the
       ramp can threshold cleanly; the ramp itself stays semantic (surf zone
       above -30 m untouched, fully engaged by -140 m). */
    float qw=0.0;
    if(z<wl+300.0){
      float daQ=6.0/2048.0*PI;
      gZSm=(baseElev(uv)
                +baseElev(uvFromDir(normalize(sdir+gAx1*daQ)))
                +baseElev(uvFromDir(normalize(sdir-gAx1*daQ)))
                +baseElev(uvFromDir(normalize(sdir+gAx2*daQ)))
                +baseElev(uvFromDir(normalize(sdir-gAx2*daQ))))*0.2;
      qw=smoothstep(-30.0,-140.0,gZSm);
    }
    /* THE GATE OPENS ON THE PIXEL'S OWN DEPTH TOO (iteration 10, third
       leak): gZSm is land-contaminated near every coast and island -- a
       pixel truly at -800 m beside a +500 m shoreline averages above -30
       and skipped this block entirely, keeping the fully raw staircase.
       The hs viz showed those exact pixels as the surviving pepper: the
       coast-hugging strips off Chile and Brazil and the island-adjacent
       Falkland field. Any pixel genuinely deeper than 60 m now enters;
       qw keeps its H8 job of choosing the raw/shrunk CHARACTER blend. */
    if((qw>0.01 || z<wl-60.0) && uDbg.w>0.5){
      float db=16.0/2048.0*PI, ds=da/db;

      /* baseElev, not elevAt: the wide taps are here to measure the REGIONAL
         slope of the shipped field, and elevAt would run elevDetail's two
         five-octave fractals at each of them -- forty extra noise evaluations
         per fragment, measured at 11.5 ms a frame at 1400x900, for a
         contribution that is procedural micro-relief and has no business in a
         160 km baseline anyway. */
      /* EIGHT TAPS ON A RING, COMBINED SMOOTHLY -- NOT FOUR ON A CROSS,
         RANKED.

         shelfHi and prom used to be RANK statistics (2nd highest, 2nd
         lowest) over four taps due N/S/E/W. A rank statistic is not a smooth
         function of position -- it switches which sample it is reading -- and
         its contours therefore take the shape of the stencil. With the taps on
         a cross that shape is a cross, so a margin running diagonally came out
         as a flight of stairs with square corners a tap-radius on a side, and
         the same steps appeared in the abyssal shading through prom.

         It is the stencil, not the data: the same field thresholded directly
         gives a smooth curved coastline, and dropping the tap radius from 16
         texels to 4 turns the right angles back into curves.

         Two fixes were tried and are recorded because both look reasonable and
         neither works. SPINNING the cross by a noise field replaces the
         staircase with a RAGGED edge -- randomising a stencil does not smooth
         it, and it made the shelf break visibly jagged. A rank statistic over
         EIGHT taps just trades square steps for octagonal ones.

         What works is to stop ranking. One IRLS step -- take the plain mean,
         then re-weight every tap by rwt and take the weighted mean -- is
         smooth in all eight inputs, so the contours are smooth, while still
         throwing away a lone outlier: a seamount under one tap is 3.5 km from
         the mean and keeps about a sixteenth of a vote. Verified on synthetics:
         an isolated seamount leaves the shelf gate at 0.0% and a broad margin
         fires it over 50.0%, both identical to the old cross, so the four-dot
         fix this replaced is fully preserved.

         shelfHi is the robust mean plus 900 m. A mean sits lower than a 2nd
         highest, and the offset is not a fudge -- it is calibrated so the gate
         fires over the same 7% of sea floor it did before, measured on the
         shipped field, which is what keeps the shelf and canyon detail exactly
         as broad as it was.

         Eight taps rather than four is four more texture reads, and only on
         submarine fragments, which is what this whole block is gated on. */
      /* THE DIAGONALS SIT AT db*sqrt(2), NOT db. Putting all eight taps at the
         same radius makes this a RING, and a ring is not a neighbourhood: its
         transfer function is a Bessel J0, which has negative lobes, so it does
         not merely fail to smooth some spatial frequencies -- it INVERTS them.
         Against the shader periodic fault fabric that beats into a visible
         lattice (seen over Ontong Java). Offsetting the diagonals by root two
         makes the stencil a true 3x3 square neighbourhood, which is separable
         and monotonic and cannot ring. This is what "eight neighbours" always
         meant; the equal radius was the bug. */
      vec3 dNE=(gAx2+gAx1)*0.70710678, dNW=(gAx2-gAx1)*0.70710678;
      float dd=db*1.41421356;
      /* EVERY WIDE TAP IS CLAMPED TO SEA LEVEL (iteration 10, the carrier
         at last). The surviving pepper clusters all sat within the wide
         stencil's reach of a coastline -- Chile and Brazil strips, the
         island-adjacent Falkland field -- and were immune to every cap on
         the RESIDUAL, because they ride the WIDE gradient itself: a tap
         on land reads +500..+2000 m, rwt sees only a far outlier, and the
         max(q,0.30) floor keeps 30% of a ~2500 m departure, whose SIGN
         flips as the bilinear tap positions slide along a jagged coast.
         Direction flips at constant magnitude are also why the iter-8
         magnitude soft-cap missed. A regional gradient that means
         "submarine slope" must not read subaerial heights: min(t, wl)
         makes a land tap say "depth zero at the coast", which is what
         real bathymetry shading does, and it is smooth in the tap value. */
      float r1=baseElev(uvFromDir(normalize(sdir+gAx2*db)));
      float r2=baseElev(uvFromDir(normalize(sdir-gAx2*db)));
      float r3=baseElev(uvFromDir(normalize(sdir+gAx1*db)));
      float r4=baseElev(uvFromDir(normalize(sdir-gAx1*db)));
      float r5=baseElev(uvFromDir(normalize(sdir+dNE*dd)));
      float r6=baseElev(uvFromDir(normalize(sdir-dNE*dd)));
      float r7=baseElev(uvFromDir(normalize(sdir+dNW*dd)));
      float r8=baseElev(uvFromDir(normalize(sdir-dNW*dd)));
      float t1=min(r1,wl), t2=min(r2,wl), t3=min(r3,wl), t4=min(r4,wl);
      float t5=min(r5,wl), t6=min(r6,wl), t7=min(r7,wl), t8=min(r8,wl);
      /* HOW MUCH OF THIS NEIGHBOURHOOD IS EVEN SEA (iteration 30 -- a defect
         iteration 10's own fix created). The stencil is 160 km across, so in
         an enclosed sea -- the Mediterranean, the Red Sea, the Japan Sea --
         most taps land ashore, are clamped to sea level, and the "regional"
         slope becomes a measurement of the COASTLINE rather than of the sea
         floor. The shrinkage then trusts that invention completely: the
         steep-slope guard sees a huge wide gradient and discards the honest
         narrow one, and the contours of the invention drew the fingerprint
         whorls that covered the whole Mediterranean at close zoom (proven by
         kill-switch: the block off, the whorls go). Where the neighbourhood
         is mostly land there IS no regional submarine slope to measure, so
         the correction stands down. */
      float scov=(step(r1,wl)+step(r2,wl)+step(r3,wl)+step(r4,wl)
                 +step(r5,wl)+step(r6,wl)+step(r7,wl)+step(r8,wl))*0.125;
      qw*=smoothstep(0.30,0.70,scov);
      gScov=scov;
      /* LAND TAPS ARE EXCLUDED, NOT CLAMPED (iteration 30). Clamping them to
         sea level made the regional mean of an enclosed sea read far shallower
         than its floor -- shelfHi is regional + 900 m, so the Mediterranean
         reported a shelf directly above every basin cell and the canyon comb
         ran across the open floor. A weight of zero says the honest thing:
         that tap carries no information about the submarine surface. Where
         nothing submarine is in reach the smoothed depth stands in, so the
         estimate degrades to "this pixel's own neighbourhood" rather than to
         "sea level". */
      /* On a reconstructed floor a tap fades out over its last 420 m (3.46): dropped at the waterline, each of the eight printed the
         coast once more 30 to 60 km out to sea, as the straight edge of a pale patch. */
      float bwd=mix(0.5,420.0,uEpoch.w);
      float m1=1.0-smoothstep(wl-bwd,wl,r1), m2=1.0-smoothstep(wl-bwd,wl,r2), m3=1.0-smoothstep(wl-bwd,wl,r3), m4=1.0-smoothstep(wl-bwd,wl,r4);
      float m5=1.0-smoothstep(wl-bwd,wl,r5), m6=1.0-smoothstep(wl-bwd,wl,r6), m7=1.0-smoothstep(wl-bwd,wl,r7), m8=1.0-smoothstep(wl-bwd,wl,r8);
      float msum=m1+m2+m3+m4+m5+m6+m7+m8;
      float zref=(gZSm>-9000.0)?gZSm:z;
      float mAll=(t1*m1+t2*m2+t3*m3+t4*m4+t5*m5+t6*m6+t7*m7+t8*m8+zref*0.02)/(msum+0.02);
      float q1=rwt(t1,mAll)*m1,q2=rwt(t2,mAll)*m2,q3=rwt(t3,mAll)*m3,q4=rwt(t4,mAll)*m4;
      float q5=rwt(t5,mAll)*m5,q6=rwt(t6,mAll)*m6,q7=rwt(t7,mAll)*m7,q8=rwt(t8,mAll)*m8;
      float qsum=q1+q2+q3+q4+q5+q6+q7+q8;
      float regional=(t1*q1+t2*q2+t3*q3+t4*q4+t5*q5+t6*q6+t7*q7+t8*q8+zref*0.01)/(qsum+0.01);
      prom = z - regional;
      shelfHi = regional + 900.0;
      /* The wide gradient stays on the two CARDINAL pairs: a central difference
         is already a smooth linear operator, so it never had this problem. */
      /* THE WIDE GRADIENT GETS THE SAME ROBUSTNESS AS THE MEAN (fidelity
         round iter 5, and the mechanism was measured, not guessed: rendering
         |wide| directly showed the margin lace INSIDE it). The shelf band
         carries ~300 m rms of texel-scale content, and a raw two-tap
         difference inherits every spike -- the residual shrinkage cannot
         help, because it trusts the wide side. The IRLS weights computed
         above already say which taps are outliers; pull those toward the
         robust regional before differencing. A clean slope (all taps
         consistent, q near 1) is untouched; a noise spike keeps a sixteenth
         of its vote, and the bright ridged lace that outlined every
         continental margin goes out with it. */
      float ct1=mix(regional,t1,max(q1,0.30)), ct2=mix(regional,t2,max(q2,0.30));
      float ct3=mix(regional,t3,max(q3,0.30)), ct4=mix(regional,t4,max(q4,0.30));
      float wN=(ct1-ct2)*ds;
      float wE=(ct3-ct4)*ds;
      gWide=length(vec2(wE,wN)); gOff=vec2(wE,wN);
      /* 1.25 levels, not 1.0: the samples are bilinear taps rather than raw
         texels, so two of them can be up to about 1.4 levels apart on ground
         that is genuinely flat. Under-shrinking leaves a visible residue and
         costs more than the little extra relief this gives up. */
      float QE=1.25*0.0156863*sqrt(Z_RANGE*abs(z));   // one 8-bit level, in metres
      /* AND THEN HALVE WHAT IS LEFT OF IT, because of the exaggeration this
         gradient is about to be rendered at. The normal is (-g1, g2, 300) with
         g1 in metres over a 1.8-texel baseline -- roughly 17.6 km at the equator
         -- so the vertical scale is exaggerated about 59 times. On land that is
         a deliberate and good choice: it is what gives a mountain belt its
         relief at global zoom. Under water it is far too much. Measured on the
         shipped field, sub-60 km content is 108 m rms on the abyssal plains and
         281 m on ridge flanks, and at 59x those render as 36 and 62 degree
         facets on ground whose true slopes are a fraction of a degree. That is
         the granular black stipple over every rise and shelf edge, and it is
         also why the abyss reads hard and crunchy where the reference reads
         soft: the reference is not shading its ocean at sixty times.

         The split is the fix rather than a global flattening. The WIDE gradient
         -- eight texels, 160 km -- is coherent regional relief: basins, ridge
         flanks, trench walls, everything the shipped field can legitimately
         resolve, and it keeps full strength so those stay as legible as they
         are now. Only the RESIDUAL, which is texel-scale and therefore
         under-resolved by construction, is brought down; and the band it
         vacates is the same one the anisotropic fabric fills, which is the
         whole point. A fracture zone still comes through hard: 430 m over two
         texels arrives as roughly 160 m of residual, a 47 degree feature. */
      vec2 res=vec2(g1-wE, g2-wN);
      float rl=length(res);
      /* ...and trust the residual LESS the steeper the regional slope is. On a
         continental slope the ground drops two or three kilometres across one
         or two texels, so a 20 km grid cannot describe it as a slope at all --
         it delivers a staircase, and every step of that staircase becomes a
         near-vertical facet. That is the dark hatch that outlined every margin
         and shelf break on the globe, and it is not quantisation and not
         compression: it is a real slope sampled far too coarsely.

         Where the WIDE gradient is already large, the regional slope is the
         trustworthy description and the texel-scale departure from it is
         sampling noise. Where the wide gradient is small -- open abyssal floor
         -- a large residual means a genuine narrow feature, a fracture zone or a
         trench edge, and those keep full strength. So scale by the wide
         gradient rather than clamping globally, and the two cases separate
         themselves. */
      /* 0.55, up from 0.30. That blanket factor was set when the grid was half
         this fine and most of the residual out here really was artefact -- an
         aliased continental slope, a terrace wall. On a grid that matches the
         source DEM the residual is far more often a real feature, and sweeping
         the gain showed the cost plainly: at 0.30 the bare field renders at
         rms 3.8 against 6.5 with the shrinkage off, and what goes missing is
         the 80-250 km band, i.e. seamount groups and fracture-zone scarps --
         precisely the structure the reference has and we lacked. The quantum
         threshold is the part that is exactly justified; this factor never was,
         and the steep-slope guard below is the targeted version of it. */
      /* Guard tuned against the measured band (fidelity round iter 5): the
         upper continental slope carries ~300 m rms of texel content but its
         WIDE gradient at this scaling is only ~300-450 -- under the old
         200-900 ramp it kept ~45% of the residual and rendered as the bright
         ridged lace outlining every margin (the crackle survives a FLAT
         palette: it is lighting, not colour). Engage earlier and floor
         deeper; open flat floor (wide < 120) is untouched, so fracture zones
         and trench edges keep full strength exactly as documented. */
      /* Guard thresholds from the MEASURED probe, not the assumed one: the
         early-return |wide| viz reads ~100-200 on the margin band (white
         saturation only at the steepest core), so the old 120-520 onset left
         keep at ~0.44 exactly where the lace lives. Onset 60, saturated by
         220; fracture zones on open floor sit under 40 and keep everything. */
      float keep=max(rl-QE,0.0)/max(rl,1e-4)*0.55
               * mix(1.0, 0.0, smoothstep(60.0,220.0,length(vec2(wE,wN))));
      /* THE LACE, MEASURED AT LAST (iteration 10). An early-return hs viz
         shows per-pixel black/white pepper on every margin band -- normals
         flipping past the sun -- and the staged |g| vizzes bracket the
         entry: the narrow gradient is a SOLID saturated cliff there (the
         field drops 3-5 km across 2-4 texels), and what survives the
         shrinkage is not the coherent slope but the staircase's per-pixel
         spikes -- the old 0.10 guard floor kept 5.5% of the residual, and
         5.5% of 3000-5000 m is still a 300-500 m facet at this vertical
         exaggeration, randomly aimed. Both changes come from that
         measurement, not taste: the steep-band guard now floors at ZERO
         (its dribble was for fracture zones, which live on open floor
         where the guard never engages; on the band it only leaked spikes),
         and what the guard's TRANSITION still passes is CAPPED in
         magnitude -- atan(240/vex) is a ~17 degree facet, so genuine
         texel-scale character keeps its full shading while no spike can
         flip a normal past grazing. A fracture zone's documented ~160 m
         surviving residual is under the cap and untouched; open flat
         floor keeps guard 1.0 exactly as before. */
      vec2 resK=res*keep;
      float rkl=length(resK);
      if(rkl>240.0) resK*=240.0/rkl;
      /* THE qw RAMP WAS THE SECOND LEAK, and the second hs viz showed it:
         after the cap above, the surviving pepper sat in clusters -- thin
         strips at sharp shelf breaks and a broad field across the interior
         of the Falkland plateau -- exactly where gZSm sits mid-ramp, because
         mix(raw, shrunk, qw) passes (1-qw) of the RAW staircase there. The
         mix is algebraically wide + mix(res, resK, qw), so the SHALLOW
         endpoint gets a cap of its own: 520 m is a ~34 degree facet at this
         exaggeration, which leaves a reef front or a fjord wall all of its
         drama while a 3000 m staircase spike still cannot flip the normal
         past the sun. */
      /* The shallow cap grades by the pixel's OWN depth, not gZSm: what the
         surf-zone exemption was ever protecting is fine relief that is
         genuinely shallow. THE BOUND IS AN ANGLE, and the arithmetic was
         measured off the screen (iteration 10): the surviving speck
         clusters on the shallow banks were pixels alternating between the
         shade clamp's two ends -- the darks are EXACTLY 0.70/1.34 of their
         neighbours -- and a first cap of 695 m at -150 m depth still
         allows atan(695/795) = 41 degrees of facet against a 39-degree
         sun, which flips hs to zero. 240 m at the deep vex is a 15-degree
         facet and that band came clean; 420 m at the shallow vex is 28
         degrees, still generous for a genuine reef front, while the WIDE
         gradient (which a 16-texel window resolves fine) keeps carrying
         every real steep form at full strength. */
      float capS=mix(420.0, 240.0, smoothstep(-40.0,-400.0,z));
      float rrl=length(res);
      vec2 resS = rrl>capS ? res*(capS/rrl) : res;
      g1=wE + mix(resS.x, resK.x, qw);
      g2=wN + mix(resS.y, resK.y, qw);
    }
  /* Back to the shared east/north basis. The non-polar frame IS
     east/north, and assigning directly keeps that branch float-identical
     to before this refactor (pixel-diff verified); the polar ring frame
     rotates, exactly as its gradient always did. */
  if(pw>0.004){ vec3 gF3=gAx1*g1+gAx2*g2; gE=dot(gF3,Eax); gN=dot(gF3,Nax);
                vec3 gM3=gAx1*gMacD.x+gAx2*gMacD.y; gMacD=vec2(dot(gM3,Eax),dot(gM3,Nax)); }
  else { gE=g1; gN=g2; }
  /* THE LAND HILLSHADE BY SCALE (the mountain round, third pass). Rendered
     through this shader, today's REAL ranges looked nothing like the satellite
     imagery they were compared against: lit as 50-150 km patches of saturated
     light and dark, whole flanks clamped black, and nothing between 20 and 50
     km -- the scale a range's ridges and valleys are made of. Two reasons,
     both in the stencil: the gradient differences the field over +-23.5 km,
     whose response is zero at 47 km and inverted below it, and it exaggerates
     every scale ~59 times, where a satellite image shows relief at 1x and reads
     mountains by their valley-scale texture. So on land:
       1. the regional tilt is soft-compressed (saturating near atan(C/300)),
          so a steep smooth flank reads as a darker slope, not a black slab;
       2. the field's own fine band -- the part of a +-1-texel (9.8 km)
          difference the coarse stencil cannot see -- is added at a lower gain,
          soft-thresholded by 1.4 quantisation levels so the 8-bit steps on a
          plain are not lit as terrain. It is what shows the baked relief's
          thrust sheets and valleys, and the real field's own.
     ?hsC= the compression constant (0 off), ?hsF= the fine gain (0 off). */
  /* The field's own gradient over +-1 texel, world tangent vector in m/m: the
     fine band below, and the direction the erosion relief's gullies are
     steered by (the valley walls of the field, baked or real). */
  vec3 gFine3=gEnv3;
  float fE=0.0, fN=0.0;
  float daF=1.0/2048.0*PI;
  if(z>=wl && pw<=0.004){
    fE=baseElev(uvFromDir(normalize(sdir+Eax*daF)))-baseElev(uvFromDir(normalize(sdir-Eax*daF)));
    fN=baseElev(uvFromDir(normalize(sdir+Nax*daF)))-baseElev(uvFromDir(normalize(sdir-Nax*daF)));
    gFine3=(Eax*fE+Nax*fN)/(2.0*daF*6.371e6);
  }
  /* THE COMPRESSION RUNS IN BOTH LATITUDE BRANCHES (3.16). It sat inside the
     sub-63 condition with the fine band, which needs the +-1-texel taps that
     branch has; the compression needs nothing but the gradient. Above 63
     degrees a broad flank facing away from the polar frame's light was lit at
     the full regional tilt and drew as a dark slab -- east Baffin, the
     "dark bare-rock areas on present-day polar land". */
  if(z>=wl && uHsK.x>0.0){
    vec2 gb=vec2(gE,gN);
    gb*=1.0/(1.0+length(gb)/uHsK.x);
    gE=gb.x; gN=gb.y;
  }
  if(z>=wl && pw<=0.004){
    if(uHsK.y>0.0){
      float cE=baseElev(uvFromDir(normalize(sdir+Eax*da)))-baseElev(uvFromDir(normalize(sdir-Eax*da)));
      float cN=baseElev(uvFromDir(normalize(sdir+Nax*da)))-baseElev(uvFromDir(normalize(sdir-Nax*da)));
      vec2 res=vec2(fE,fN)*(da/daF)-vec2(cE,cN);
      float zq=max(baseElev(uv),1.0);
      float QL=1.4*0.0156863*sqrt(Z_RANGE*zq)*(da/daF);   // 1.4 levels, in coarse units
      float rl=length(res);
      res*=max(rl-QL,0.0)/max(rl,1e-4);
      res*=1.0/(1.0+length(res)/max(uHsK.x*1.4,1.0));
      gE+=res.x*uHsK.y*(1.0-pwL); gN+=res.y*uHsK.y*(1.0-pwL);
    }
  }
  /* THE EROSION RELIEF (see eroRelief above). Once per pixel, after the
     hillshade gradient is final: its HEIGHT goes into z, so the snowline, the
     bare rock and the treeline follow the spurs and valleys; its SLOPE is kept
     apart and joins the normal where the normal is built, because the ice
     sheet decided further down has to be able to take it back off. */
  float gEroE=0.0, gEroN=0.0, gCvB=0.0, gPxKm0=3185.5*(length(dFdx(sdir))+length(dFdy(sdir)));
  gEroOwn=0.0; gEroD=0.0;
  carveAt(uv);
  if(gCv>0.0 && z>=wl){
    /* CARVED GROUND (3.31) stands where the drawn-in gullies stood. */
    float hc=cvS(gCv0.b,1500.0)*gCv*uCarveK.y;
    hc=max(hc,-(z-wl)*0.85); z+=hc; gEroH=hc; gEroA=600.0;
    /* ONE SCALE OF LIGHT (3.35). The slope is the whole slope of the ground, a
       range's flank and its smallest ridge alike, and close in it alone is lit:
       gCvB hands over from the broad hillshade above, which tilts a 47 km slope
       some 150 times and so drew every range as a few huge folds. Real ground is
       steepest at its smallest ridges, so the finer the picture the less the
       light has to help: 14 times the true slope at 5 km a pixel, 5 at half a
       kilometre. Eax and Nax point west and south on the map, hence the signs:
       the two lights had stood on opposite sides of every ridge. */
    float fk=clamp(log2(4.9/max(gPxKm0,0.3))/3.0,0.0,1.0);
    vec2 gc=vec2(cvS(gCv0.r,1.0),cvS(gCv0.g,1.0))*gCv*mix(14.0,5.0,fk)*uCarveK.x;
    gc/=sqrt(1.0+0.35*dot(gc,gc));
    /* PLAINS HAVE VALLEYS TOO (3.41). True to scale, a plain's slopes are too small to
       light, and from far out every lowland was a smooth wash. Small slopes are lifted,
       large ones left alone, and by stretches, since dissected country and level
       country lie side by side. */
    { vec3 rq=matDir(sdir); gc*=1.0+1.1*smoothstep(0.45,0.72,0.62*seamNoise(rq,17.0,21.0)+0.38*seamNoise(rq,52.0,5.0))/(1.0+dot(gc,gc)/0.022); }
    gEroE=-gc.x*300.0; gEroN=-gc.y*300.0; gEroOwn=gCv; gCvB=gCv*mix(0.35,1.0,smoothstep(0.0,0.67,fk));
  }
  if(z>=wl && uEroK.x>0.0 && gCv<0.98){
    float zb=baseElev(uv);
    /* How much relief there is to cut the valleys from: the envelope's slope
       over a drainage length (a flank), or the height above the regional mean
       (a crest line, where the slope vanishes). A tableland is neither. */
    float lr=max(length(gEnv3)*60000.0, zb-gMac);
    float eG=smoothstep(80.0,350.0,lr)*smoothstep(150.0,600.0,zb)*mix(0.35,1.0,gHard);
    if(eG>0.003){
      /* HOW DEEP THE 96 km OCTAVE CUTS: a share of the relief it is cut
         from, not a function of height. A dissected flank is not a smooth
         slope with ripples on it -- its valley walls are two to three times
         steeper than the flank they cut (the reason it reads as spurs and
         valleys and not as one face), and that is also what a hillshade needs:
         the flank is lit at ~156x, so a valley shallower than that rise is
         out-voted by it (measured: sized by elevation, as the relief the
         present-day DEM carries per km of height, the 300 Ma belts moved
         0.72/255). lr is the flank's rise over 60 km, and a triangle octave
         of wavelength L and amplitude a has walls of slope 4a/L, so 0.8 of the
         relief gives the 96 km octave walls twice the flank -- and a crest
         that rises and falls about a kilometre between massif and pass on a
         2 km belt, which is the Alps' own spread (passes near 2 km, peaks near
         4). Capped where a plateau rim would ask for more. The deficit (in
         eroRelief's coarse octaves) still decides WHETHER. */
      float a0=min(0.80*lr, 1400.0)*uEroK.x*eG*(1.0-gCv);
      /* ...and not uniformly along the belt. A range the same ruggedness end to
         end is a tell; real belts run through rugged sections and smoother
         saddles and gaps, a few hundred kilometres each. A ~450 km noise welded
         to the crust takes the depth between 0.55 and 1.45 of itself. */
      a0*=0.55+0.90*seamNoise(matDir(sdir),14.0,3.1);
      /* The deficit, interpolated across the interval like the elevation it was
         measured on. Missing stack band (still loading): no coarse octaves. */
      float dA=stkFore(wA(uv)).b;
      float dB=uTrench.y>0.5 ? texture2D(stkB, stkV(vec2(wB(uv).x, clamp(wB(uv).y,0.5/512.0,1.0-0.5/512.0)*0.25))).b : dA;      // *0.25 like stkFore's: at 0.5 it read two other maps (3.44)
      gEroD=uFore>0.5 ? mix(dA,dB,mixf) : 0.0;
      vec3 Aw=vec3(0.0);
      if(uTect>0.5 && dot(gFold,gFold)>0.25) Aw=normalize(cross(sdir,gFold));
      /* STEERED BY THE FIELD'S OWN VALLEY WALLS (third pass). With the relief
         now in the field (baked, or real), the coarse octaves stand down and
         the fine ones were steered by the +-31 km smooth slope alone: every
         gully on a flank ran parallel, a zebra the old blotchy shading had
         hidden. The erosion filter's design is that each octave follows the
         relief it cuts into -- that is now the field -- so the gullies run down
         its +-10 km valley walls and branch off its valleys. The smooth slope
         keeps a share, for where the fine gradient is noise. */
      vec3 Gst=mix(gEnv3, gFine3, uEroK.w);
      /* A PLATEAU'S SLOPE HAS NO SAY (3.29). Where the ground is all but level
         its gradient is a few metres in a texel and turns at random, and gullies
         laid along it drew Tibet in short parallel strokes. They stand down
         there; the drainage and the ranges' own fabric carry the relief. */
      float lvl=smoothstep(0.0035,0.0120,length(Gst));
      vec4 er=eroRelief(matDir(sdir), Gst, Aw, a0*gEroD*mix(0.40,1.0,lvl), a0*uEroK.z*mix(0.30,1.0,lvl), sfoot*3.11);
      /* The same promise elevDetail makes: procedural relief may never carve
         new water, so no coastline moves because of it and no valley floor in
         a coastal range fills with sea. */
      er.x=max(er.x, -(z-wl)*0.85);
      z+=er.x; gEroH+=er.x; gEroA=max(a0,gEroA);
      /* Into the normal at 300 per unit slope times the gain: the base normal
         is (-gE, gN, 300) with gE a difference over 46.9 km, so a slope s here
         tilts it by atan(s * gain). The base lights a flank at ~156x; the
         valleys are cut at the gain, which keeps a gully wall from saturating
         to black while still out-voting the flank it is cut into. */
      gEroE+=dot(er.yzw,Eax)*300.0*uEroK.y;
      gEroN+=dot(er.yzw,Nax)*300.0*uEroK.y;
      gEroOwn=max(eG,gCv);
      /* THE ENVELOPE'S FACE IS HANDED TO THE FACETS. Found with ?show=15 (the
         lighting alone): the prism's dark face is not a colour, it is shade
         clamped at zero. The base lights its 47 km stencil at ~156x, so any
         smooth flank steeper than about half a per cent that faces away from
         the sun is tilted past the sun's 39 degrees and goes uniformly black
         -- and no valley of real proportions can turn a facet back into the
         light from there. On real terrain the stencil measures spurs and
         valleys and its normals vary; on a schematic envelope it measures one
         plane. So where the synthetic dissection now carries the flank (the
         gate times the square root of the deficit -- the present day, whose
         deficit is zero, is untouched), the envelope's single tilt is
         soft-compressed, saturating at ~32 degrees, and the facets swing the
         light around it: the away side still reads darker on average, which is
         the belt, and is no longer a slab. (A weight linear in the deficit left
         the half-deficit north-south ridges of 300 Ma at 48 degrees -- still
         past the sun, still slabs.) */
      /* (Superseded by the land hillshade's own compression above; kept
         for ?hsC=0, which restores the old unlimited tilt.) */
      if(uHsK.x<=0.0){
        float wD=eG*sqrt(gEroD);
        vec2 gb=vec2(gE,gN);
        gb*=1.0/(1.0+wD*length(gb)*(1.0/187.0));
        gE=gb.x; gN=gb.y;
      }
    }
  }
  /* Sun direction, in the east/north basis the gradient now always uses. c is
     t1 written in east/north coordinates, so blending toward (-0.55,0.55)
     expressed through c rotates the sun out of the spinning local frame into
     the world-fixed one as the pole is approached. Continuous everywhere, with
     no antimeridian seam, because both frames vary continuously with longitude. */
  vec2 c=vec2(dot(t1,Eax), dot(t1,Nax));
  float _cl=length(c); c = _cl>1e-4 ? c/_cl : vec2(1.0,0.0);
  vec2 Lh=mix(vec2(-0.55,0.55), -0.55*c + 0.55*vec2(-c.y,c.x), pwL);
  float zp=max(z,0.0);
  /* THE MASS-ELEVATION EFFECT (3.16). The lapse rate above is the free air's;
     a high plateau heats its own air, so its surface stands several degrees
     warmer than the free atmosphere at the same height -- measured ~4-6 C over
     interior Tibet, ~1-2 C in the Alps -- which is why the Tibetan treeline and
     snowline are the highest on Earth. Without it the plateau was too cold,
     snow lay across its interior while the Himalayan crest stood bare, and the
     Alps glaciated from ~2,700 m against a real ~2,900. Keyed to the mean of the
     four +-137 km taps (the massif, not the peak) and, weighted three to one,
     their minimum (how far inside it this point is): a plateau interior, high
     on every side, takes ~4.5 C; a crest with a plain on one side, under 1 C
     -- measured by the mean alone, the Himalayan crest took 3.8 C and lost all
     its snow, and the south-side ELA there is ~5,600 m, which the lapse rate
     alone already gives.
     1.1 C per km above 500 m, capped at 5.5; faded out in polar climates,
     where an ice sheet cools its air rather than heating it. It moves the
     snowline, the glacier line and the treeline with the temperature.
     ?mee=0 removes it. */
  float T0sl=(26.0-24.0*s2-26.0*s2*s2*s2)+(uTemp-TEMP_REF)*(4.0+15.0*s2);
  float mee = z>=wl ? uMeeK*min((0.25*max(gMac-500.0,0.0)+0.75*max(gMacMin-500.0,0.0))*0.0011, 5.5)
                      *clamp((T0sl+5.0)/15.0,0.0,1.0) : 0.0;
  float T=T0sl+mee-zp*0.0058;
  /* Surface process: drainage, substrate, fetch. Interpolated between
     keyframes like everything else, so a river migrates with its valley
     instead of cross-fading between two of them. */
  /* Meander the drainage sample. D8 flow routing can only send water in eight
     compass directions, so on low-relief ground the channels come out straight
     and angular -- the "unnaturally straight rivers" a reader noticed. Warping
     the sample point with fractal noise at two scales bends those segments into
     natural meanders and frays the tributary tips, the same trick that
     de-blocks the lake shorelines. It costs one extra texture read on land. */
  /* Weighted toward the HIGH frequencies: a low-frequency warp just slides a
     whole river sideways, it is the mid/high octaves that vary ALONG the channel
     and so bend a straight D8 segment into a meander. Four octaves to ~820 (the
     top two single-octave, to stay inside the fragment budget) fold the blocky
     flow-accumulation into curving rivers and frayed tributary tips. */
  vec2 rwarp=(vec2(fbm3(sdir*85.0)-0.5,      fbm3(sdir*85.0+41.0)-0.5)*2.3
            + vec2(fbm3(sdir*190.0+7.0)-0.5, fbm3(sdir*190.0+63.0)-0.5)*2.3
            + vec2(vnoise3(sdir*400.0+19.0)-0.5, vnoise3(sdir*400.0+81.0)-0.5)*1.8
            + vec2(vnoise3(sdir*820.0+5.0)-0.5,  vnoise3(sdir*820.0+37.0)-0.5)*1.05)*uTexel;
  vec3 SP=mix(texture2D(surfA,wA(uv+rwarp)).rgb, texture2D(surfB,wB(uv+rwarp)).rgb, mixf);
  float drain=SP.r, hardness=SP.g, fetchv=SP.b;
  // Rainfall AFTER the surface sample, so the warp can be damped by fetch.
  /* THE FLOOR HAS TO FADE TOO. The damp above kept a tenth of the wander
     everywhere so no biome edge runs ruler-straight, and on Cuba -- 1.4 degrees
     tall -- a tenth is a perturbation. On Kauai, half a degree across, 12% of
     the warp is still 2.4 degrees of longitude, which is the whole island and
     then some. It did not show until the subtropical fix made mid-ocean islands
     wet enough for audit_island_biomes to care: Maui's field went to 0.471 and
     the render still drew desert, so the gate failed the build. The field was
     right and the lookup was wrong.

     Fade the floor itself on the same quantity, so a continental interior and a
     large island keep their full wander and genuinely tiny land keeps none. */
  /* HOW BIG IS THE LAND UNDER THIS PIXEL? Ask directly, because fetch cannot
     answer it. The damp began as a fetch ramp with a 0.12 floor, so no biome
     edge would run ruler-straight; on Cuba, 1.4 degrees tall, a tenth of the
     warp is a perturbation, and on Kauai, half a degree across, it is 2.4
     degrees of longitude -- the whole island and then some.

     Fading the floor on fetch fixed Hawaii and broke Crete, which is the same
     size but sits between two continents and so reads a HIGH fetch. Fetch
     measures how maritime the air is; the warp cares how large the land is,
     and in the Mediterranean those two disagree completely.

     Four taps of the elevation field at about 1.5 degrees say it outright: an
     island whose neighbours are all sea gets no wander, a continental interior
     gets all of it, and a coast gets the part that is over land. */
  float dLon=1.5/360.0, dLat=1.5/180.0;
  float landNear=0.25*(step(wl, baseElev(uv+vec2( dLon,0.0)))
                     + step(wl, baseElev(uv+vec2(-dLon,0.0)))
                     + step(wl, baseElev(uv+vec2(0.0, dLat)))
                     + step(wl, baseElev(uv+vec2(0.0,-dLat))));
  float sizeq=smoothstep(0.10,0.65,landNear);
  float Rf=rainAt(uv, (0.12+0.88*smoothstep(0.42,0.88,fetchv))*sizeq, sizeq);
  /* TRUNK DRAINAGE (fidelity round iter 2). The per-texel channel network is
     invisible at continental zoom -- one texel wide however large the river.
     What reads from orbit is the CORRIDOR: the Ob, Lena and Amazon are broad
     dark-green ribbons tens of kilometres wide. Average the drainage over a
     wider ring to get "how much river is near here", which drives a corridor
     tint and a broader valley dip that survive any zoom. Two extra taps. */
  float trunk=(texture2D(surfA,wA(uv+rwarp+vec2(uTexel.x*3.0,uTexel.y*1.5))).r
              +texture2D(surfA,wA(uv+rwarp-vec2(uTexel.x*3.0,uTexel.y*1.5))).r
              +texture2D(surfA,wA(uv+rwarp+vec2(-uTexel.x*1.5,uTexel.y*3.0))).r
              +texture2D(surfA,wA(uv+rwarp-vec2(-uTexel.x*1.5,uTexel.y*3.0))).r)*0.25;
  trunk=max(trunk,drain)*smoothstep(0.26,0.75,max(trunk,drain));
  // main-scope moisture for the passes below: the humidity variable proper
  // lives inside the biome block and is out of scope past its brace
  float moistw=clamp(Rf*1.15,0.0,1.0);

  /* WHERE THE WATERLINE IS FROM HERE (3.20). The height is final, so its
     screen-space gradient is the drawn surface's, warp and all: |z - wl| over
     it is the distance to the drawn waterline, in km, at any zoom, and it is
     what a strand, a surf line and the waterline's own antialiasing need --
     things a few hundred metres wide that follow the shore, which no depth or
     height band can draw (a band 0-3 m is 300 m wide on a steep coast and
     30 km on a flat one). */
  {
    vec3 dsx=dFdx(sdir), dsy=dFdy(sdir);
    float kx=max(length(dsx)*6371.0,1e-5), ky=max(length(dsy)*6371.0,1e-5);
    gPxKm=0.5*(kx+ky);
    gShoreG=length(vec2(dFdx(z)/kx, dFdy(z)/ky));        // m per km
    /* No floor worth the name on the gradient: on the sea-level terrace the
       height is 12 cm and flat, and a floored slope would report a waterline
       3 km away across all 60 km of it. Flat means far. */
    gShoreKm=abs(z-wl)/max(gShoreG,1e-4);
    /* ...and where the baked coast distance is trusted, it IS the distance.
       Where it is not (a protected feature: its magnitude is raised, never
       lowered), it still says when the sea is nowhere near -- the terrace's
       INLAND edge is also ground a few cm above sea level on a slope, 60 km
       from any water, and drew a second strand along the texel stairs. */
    float gsd=abs(gShoreSd)<500.0 ? length(vec2(dFdx(gShoreSd)/kx,dFdy(gShoreSd)/ky)) : 1.0;       // the rough line's field is steeper than a distance
    gShoreKm=mix(gShoreKm, abs(gShoreSd)/clamp(gsd,0.5,8.0), gShoreTr);
    gShoreKm=max(gShoreKm, 40.0*smoothstep(14.0,26.0,abs(gShoreSd)));
    gSeaT=T0sl;
    /* River mud, and enclosure: a lagoon or a sound ringed by land does not
       flush, and is green-brown whatever the climate. */
    gSeaWet=smoothstep(0.16,0.50,Rf);
    gSeaRiv=max(clamp((Rf-0.16)/0.55,0.0,1.0), z<wl ? 0.85*smoothstep(0.62,0.90,landRing) : 0.0);
    gSeaRing=landRing;
  }
  if(uCarveIn>0.5 && uCarveIn<2.5){
    /* Read a few km to one side, by a noise fixed to the crust: the maps' own
       grid runs north and east, and valleys cut into it as it stands follow it. */
    /* The noises ride on the crust, so they jump where two plates meet, and any
       jump is cut into a ruled cliff. The seam channel marks only the seams a
       broad tone shows; here every one counts, so the noise is read in the frame
       of each plate among the four nearest cells and mixed by nearness (3.35). */
    vec3 cm[4]; float cs[4]; vec4 cw=vec4(1.0,0.0,0.0,0.0); cs[0]=47.0; cs[1]=cs[0]; cs[2]=cs[0]; cs[3]=cs[0]; cm[0]=matDir(sdir); cm[1]=cm[0]; cm[2]=cm[0]; cm[3]=cm[0];
    if(uMat>0.5){
      vec2 sp=vec2(fract(wA(uv).x)*1024.0,wA(uv).y*512.0)-0.5, sf=smoothstep(0.0,1.0,fract(sp)), sk=floor(sp)+0.5;
      vec3 dcv=normalize(sdir+gMatOff); float sl[4]; cw=vec4(0.0);
      for(int c=0;c<4;c++){
        vec2 o=vec2(c==1||c==3?1.0:0.0, c>1?1.0:0.0); float w=(o.x>0.5?sf.x:1.0-sf.x)*(o.y>0.5?sf.y:1.0-sf.y);
        float s=floor(texture2D(plateA,vec2(fract((sk.x+o.x)/1024.0),(sk.y+o.y)/512.0)).r*255.0+0.5); sl[c]=s; cs[c]=s; int at=c;
        for(int b=0;b<c;b++) if(sl[b]==s){at=b;break;}
        cw[at]+=w; if(at!=c)continue;
        vec4 q=uPlateQ[clamp(int(s),0,47)]; vec3 ax=normalize(q.xyz+vec3(0.0,0.0,1e-9));
        cm[c]=dcv*cos(q.w)+cross(ax,dcv)*sin(q.w)+ax*(dot(ax,dcv)*(1.0-cos(q.w)));
      }
    }
    vec2 wv=vec2(0.0);
    for(int c=0;c<4;c++) if(cw[c]>0.0){ vec3 mw=cm[c];
      wv+=cw[c]*(vec2(vnoise3(mw*170.0+2.0)-0.5, vnoise3(mw*170.0+41.0)-0.5)*9.0+vec2(vnoise3(mw*430.0+7.0)-0.5, vnoise3(mw*430.0+61.0)-0.5)*4.5); }
    float z00=baseElev(uv), zc=baseElev(uv+wv*smoothstep(20.0,160.0,z00-wl)/vec2(40030.0*max(cos((uv.y-0.5)*PI),0.05),20015.0));
    if(uCarveIn<1.5||uCarveIn>2.2){
      float wc=0.0; { vec2 tLk=3.0*uTexel; if(max(max(texture2D(waterA,wA(uv)).r,texture2D(waterB,wB(uv)).r),max(max(max(texture2D(waterA,wA(uv+tLk)).r,texture2D(waterA,wA(uv-tLk)).r),max(texture2D(waterA,wA(uv+vec2(tLk.x,-tLk.y))).r,texture2D(waterA,wA(uv-vec2(tLk.x,-tLk.y))).r)),max(max(texture2D(waterB,wB(uv+tLk)).r,texture2D(waterB,wB(uv-tLk)).r),max(texture2D(waterB,wB(uv+vec2(tLk.x,-tLk.y))).r,texture2D(waterB,wB(uv-vec2(tLk.x,-tLk.y))).r))))>0.02){
        vec4 kLa,kLb; wc=sqrt(lakeField(uv,lakeWarp(sdir),1.0-clamp((uCoast.y-1.5)/4.5,0.0,1.0),kLa,kLb)/LAKE_DMAX); } }
      float hz=zc-wl;                                          // sea where the picture has sea
      if(wl<-100.0) hz=max(zc,0.0)+clamp((zc-wl)/-wl,0.0,1.0);     // a dry basin below the sea's level: heights stay the map's own, and its floor drains to its deepest place
      hz=z<wl?min(hz,-1.0):max(hz,0.5);
      gl_FragColor=vec4(hz, gHard, Rf, wc*wc*LAKE_DMAX); if(uCarveIn<1.5)return;
      gl_FragColor.a=wc;
    }
    vec2 rc=mixf<0.5 ? rivAt(surfA,wA(uv)) : rivAt(surfB,wB(uv));
    /* THE GRAIN OF A RANGE (3.43). Squeezed rock lies in folds, hard and soft beds
       side by side, and its ridges and valleys run along them for a hundred km:
       the Zagros, the Appalachians, the Atlas. g is a noise drawn out along the
       folds, +1 on hard beds and -1 on soft; carve.js lifts the one and wears
       down the other. The folds are those of now (_t) and those the crust
       remembers (_b); kd is flat-lying layered rock, dry how little water
       carries the waste away. Every length is on the ground, so the same bed
       is found again at every zoom. */
    float grn=0.0;
    float kdF=0.0;
    float dryF=1.0-smoothstep(0.12,0.40, Rf/(0.46*clamp((T0sl-0.0055*max(z00-wl,0.0)+12.0)/34.0,0.16,1.35)));
    /* A high plateau has no way out for its waste either: Tibet, the Altiplano. */
    dryF=max(dryF, 0.85*smoothstep(3300.0,4300.0,gMac)*(1.0-smoothstep(500.0,1100.0,abs(z00-gMac))));
    if(uTect>0.5){
      vec3 dg=dirFromUv(uv), wg=vec3(0.0); float vrF=0.0;      // each plate's own noise, mixed by nearness, as above (3.55)
      for(int c=0;c<4;c++) if(cw[c]>0.0){ vec3 mg=cm[c]; wg+=cw[c]*(vec3(vnoise3(mg*60.0+3.0),vnoise3(mg*60.0+23.0),vnoise3(mg*60.0+43.0))-0.5)*(50.0/6371.0);
        vrF+=cw[c]*(vnoise3(mg*48.0+71.0)*0.65+vnoise3(mg*120.0+17.0)*0.35); }
      vec2 ug=wA(uvFromDir(normalize(dg+wg-dg*dot(wg,dg))));
      vec4 T=stkTect(ug), M=uStkMem<-0.5 ? vec4(0.0,0.5,0.5,24.0/255.0) : stkMem(ug);
      vec2 tv=T.gb*2.0-1.0, mv=M.gb*2.0-1.0; float wt=0.5*T.r*length(tv), wb=M.r*1.2, wm=max(max(wt,wb),1e-3);
      vec2 ax2=tv*wt*wt+mv*wb*wb; float an=0.5*atan(ax2.y,ax2.x+1e-9), pat=clamp((M.a*255.0-24.0)/7.0*8.0/255.0,0.0,1.0);
      /* WHERE THE FOLDS ARE LONG AND EVEN (3.55). Only bedded rock that was never much heated folds into ridges that run side by
         side for a hundred km: the outer flank of a range, over the basin its weight has pressed down (the Zagros, the
         Subandes), and old belts worn low (the Valley and Ridge, the Jura). A high crest, an arc and a batholith break up
         every way and branch. Every belt of every age had the full grain, and the Andes looked combed. So it is faint by
         default, full on a flank and in an old belt, and elsewhere a stretch here and there. */
      float slw=0.0; for(int c=0;c<4;c++) if(cw[c]>0.0) slw+=cw[c]*(vnoise3(cm[c]*14.0+37.0)*0.75+vnoise3(cm[c]*33.0+9.0)*0.25);
      float moat=gFore; if(uFore>0.5&&wm>0.09&&z00-wl>40.0&&slw<0.74&&wt<0.36&&gMac>100.0&&gMac<2400.0) for(int k=0;k<12;k++){      // the basin lies to one side, up to 200 km off; only where it can count
        if(moat>=30.0)break;
        float q=float(k)*0.5236; vec2 o=vec2(cos(q),sin(q))*(mod(float(k),2.0)<0.5?110.0:200.0)/vec2(40030.0*max(cos((uv.y-0.5)*PI),0.05),20015.0);
        moat=max(moat,stkFore(wA(uv+o)).r*620.0); }
      float bed=max(smoothstep(8.0,30.0,moat)*smoothstep(100.0,350.0,gMac)*(1.0-smoothstep(1700.0,2400.0,gMac))*(1.0-smoothstep(0.24,0.36,wt))
                     *(1.0-0.85*smoothstep(0.45,0.70,wb)*smoothstep(0.08,0.18,wt)),      // squeezed in age after age: heated and recrystallised
                    smoothstep(0.24,0.36,wb)*(1.0-smoothstep(0.05,0.15,wt))*(1.0-smoothstep(600.0,1100.0,gMac)));
      bed=max(bed,smoothstep(0.66,0.74,slw));
      float F=(1.0-0.9*pat*(1.0-0.5*smoothstep(0.15,0.40,wt)))
             *mix(mix(0.35,0.95,bed),1.15,smoothstep(0.34,0.60,vrF))
             *smoothstep(mix(0.12,0.09,bed),mix(0.34,0.24,bed),wm)*(1.0-0.6*(1.0-T.a)*wt/wm)*min(1.0,length(ax2)/(wm*wm)*1.6)
             *smoothstep(40.0,200.0,z00-wl)*(1.0-0.8*smoothstep(60.0,300.0,gFore))
             *(1.0-0.55*smoothstep(3300.0,4100.0,gMac)*(1.0-smoothstep(300.0,800.0,abs(z00-gMac))));      // a high plateau's folds are half buried in their own waste
      kdF=pat*(1.0-min(F,1.0));
      F*=mix(0.14,1.0,bed);      // after the flat beds have had their share: what is no longer striped is not flat for that
      if(F>0.01){
        float lo=radians(uv.x*360.0-180.0), la=radians(uv.y*180.0-90.0);
        vec3 dSt=(vec3(-sin(lo),0.0,cos(lo))*cos(an)+vec3(-sin(la)*cos(lo),-cos(la),-sin(la)*sin(lo))*sin(an))/6371.0;
        for(int c=0;c<4;c++) if(cw[c]>0.0){
          vec3 D=dSt; if(uMat>0.5){ vec4 q=uPlateQ[clamp(int(cs[c]),0,47)]; vec3 ax=normalize(q.xyz+vec3(0.0,0.0,1e-9)); D=dSt*cos(q.w)+cross(ax,dSt)*sin(q.w)+ax*(dot(ax,dSt)*(1.0-cos(q.w))); }
          vec3 m0=cm[c]; m0+=((vec3(vnoise3(m0*60.0),vnoise3(m0*60.0+17.0),vnoise3(m0*60.0+34.0))-0.5)*24.0+(vec3(vnoise3(m0*190.0),vnoise3(m0*190.0+17.0),vnoise3(m0*190.0+34.0))-0.5)*10.0)/6371.0;
          float e=0.0;
          for(int k=0;k<3;k++){ float cell=k==0?13.0:k==1?6.5:3.2; float amG=k==0?0.75:k==1?1.0:0.6; float stG=k==0?10.0:k==1?5.5:3.0;
            if(cell<1.3*uCarveKm) continue; float t=0.0; vec3 o=vec3(cell,50.0,90.0);
            for(int j=-6;j<=6;j++) t+=(vnoise3((m0+D*float(j)*stG)*(6371.0/cell)+o)-0.5)*(0.5+0.5*cos(float(j)*0.4488));      // tapered, or its two ends draw rungs across the stripes
            e+=t/7.0*amG; }
          grn+=cw[c]*clamp(e*6.8/1.4,-1.0,1.0);
        }
        grn*=min(F,1.0);
      }
      /* MASSIFS (3.55). Without the long stripes a high young range was one even
         roughness from edge to edge. Real ones stand in blocks 20 to 40 km across
         with deep valleys between: granite, gneiss and old thrust sheets hold
         where the rest gives way. So lift some blocks and wear the others down,
         drawn out a little along the range, each with its own bend.
         Foothills have smaller, broken ones (3.58): down there a long block became one smooth wall, and a wall can only
         drain in even, parallel ribs. Short blocks with rough sides leave spurs of every length and trunk valleys between. */
      float hiB=smoothstep(1100.0,2700.0,gMac), mas=(1.0-bed)*smoothstep(0.10,0.30,wm)*(0.6*smoothstep(500.0,1400.0,gMac)+0.4*hiB)*smoothstep(40.0,200.0,z00-wl)*(1.0-0.9*pat)
               *(1.0-0.85*smoothstep(3300.0,4100.0,gMac)*(1.0-smoothstep(300.0,800.0,abs(z00-gMac))))*(1.0-smoothstep(60.0,300.0,gFore))
               *smoothstep(0.35,1.3,uCarveKm);      // the fine tiles have the blocks from their parents: lifted again, a block stood off from the tile's rim, which cannot rise
      if(mas>0.01){
        float lo=radians(uv.x*360.0-180.0), la=radians(uv.y*180.0-90.0), e=0.0;
        vec3 dSt=(vec3(-sin(lo),0.0,cos(lo))*cos(an)+vec3(-sin(la)*cos(lo),-cos(la),-sin(la)*sin(lo))*sin(an))/6371.0;
        for(int c=0;c<4;c++) if(cw[c]>0.0){
          vec3 D=dSt; if(uMat>0.5){ vec4 q=uPlateQ[clamp(int(cs[c]),0,47)]; vec3 ax=normalize(q.xyz+vec3(0.0,0.0,1e-9)); D=dSt*cos(q.w)+cross(ax,dSt)*sin(q.w)+ax*(dot(ax,dSt)*(1.0-cos(q.w))); }
          vec3 m0=cm[c]; m0+=(vec3(vnoise3(m0*150.0+5.0),vnoise3(m0*150.0+22.0),vnoise3(m0*150.0+39.0))-0.5)*(26.0/6371.0);
          if(hiB>0.0) e+=cw[c]*hiB*(vnoise3((m0+D*10.0)*(6371.0/30.0)+7.0)+vnoise3((m0-D*10.0)*(6371.0/30.0)+7.0)-1.0+(vnoise3((m0+D*5.0)*(6371.0/15.0)+29.0)+vnoise3((m0-D*5.0)*(6371.0/15.0)+29.0)-1.0)*0.7);
          if(hiB<1.0) e+=cw[c]*(1.0-hiB)*((vnoise3(m0*(6371.0/15.0)+29.0)-0.5)*2.0+(vnoise3(m0*(6371.0/7.5)+53.0)-0.5)*0.8*smoothstep(3.0,2.0,uCarveKm));
        }
        grn+=clamp(e*2.0,-1.0,1.0)*mas*0.52;
      }
    }
    float n=0.0, a=1.0, f=1.0/48.0;
    for(int k=0;k<5;k++){
      for(int c=0;c<4;c++) if(cw[c]>0.0) n+=cw[c]*(vnoise3(cm[c]*(6371.0/uCarveKm*f)+float(k)*vec3(7.3,3.1,5.5))-0.5)*a;
      f*=2.0; a*=0.56; }
    /* Both sets in one draw (3.37), two values to a float of 24 bits:
       TectonicCarve.unpack() takes them apart. The card spent a third of a
       tile's time on running all of the above twice. */
    #define PK(a,m) floor(clamp(a,0.0,1.0)*m+0.5)
    if(uCarveIn>2.2){ vec4 o=gl_FragColor;
      gl_FragColor=vec4(floor(clamp(o.x,-12000.0,12000.0)*32.0+0.5)*32.0+PK(o.y,31.0), (PK(grn*0.5+0.5,63.0)*256.0+PK(kdF,15.0)*16.0+PK(dryF,15.0))*1024.0+PK((n+1.1)/2.2,1023.0),
                        PK((rc.x+128.0)/256.0,16383.0)*1024.0+PK(rc.y/3.0,1023.0), PK(o.a,4095.0)*4096.0+PK(o.z/2.0,4095.0)); return; }
    gl_FragColor=vec4(rc.x, rc.y, PK(grn*0.5+0.5,63.0)*256.0+PK(kdF,15.0)*16.0+PK(dryF,15.0), n); return;
  }
  vec3 col;
  if(z<wl){
    /* COLOUR FOLLOWS THE REGIONAL DEPTH, not the texel's own. Bottom return is
       exponential -- exp(z/70) changes seventeenfold between 100 and 300 m --
       and the shipped field carries 206 to 303 m rms of texel-scale content in
       exactly that band, because a 20 km cell cannot resolve a shelf. So
       neighbouring pixels landed on wildly different parts of the ramp and the
       shelves came out as a dark speckle inside pale blue: the crunchy hatch
       that outlined every margin, the Mediterranean and the North Sea.

       prom is this pixel against the mean of the four taps eight texels away,
       and it is already computed for the dequantisation, so subtracting it
       costs nothing and gives the colour a depth the grid can actually support.
       Faded in below 40 m so the surf zone, lagoons and reef flats -- where the
       shipped field IS the best description available and the ramp is meant to
       be sharp -- keep their own value. Relief still comes from the hillshade,
       which is where it belongs: this only stops the PALETTE from reporting
       detail the data does not have. */
    /* CLAMPED, because prom is not only noise. Subtracting the whole local
       prominence made the palette treat a seamount as if it were as deep as the
       plain around it -- so every rise came out DARKER than its surroundings, a
       shaded smudge with no lit side, which is the opposite of what a rise
       looks like. Only the first couple of hundred metres of prominence is the
       unresolved texel-scale content this is meant to discount; past that it is
       a real feature and the palette should say so. 250 m covers the 206-303 m
       rms measured in the shelf band and leaves a 2 km cone essentially
       untouched. */
    float zcol = z - clamp(prom,-250.0,250.0)*clamp(smoothstep(-40.0,-260.0,z)*0.78, 0.0, 0.78);
    col=oceanColour(zcol,sdir,lat);
    /* Sediment plumes: big rivers dump suspended silt where they meet the sea,
       staining the shallows a turbid green-brown for tens of km offshore. We
       carry no rivers, but a wet coast IS a big-river coast, so drive the plume
       from local rainfall (the river supply) confined to shallow, near-shore
       water. It rides the shipped fields, so plumes follow the coasts and the
       climate across the whole timeline -- strong off wet tropical margins,
       absent along desert and polar coasts. */
    float shallow=smoothstep(-500.0,-6.0,z);
    /* THE PLUME HUGS THE SHORE BY ITS OWN RULE (3.19). It used to fade
       offshore only because rainfall was zero over the sea, so every read of
       it near a coast was diluted. The rain skirt removed that dilution --
       rightly, for the land it was drying out -- and the plume then ran at
       full strength to the skirt's edge 100 km out: the whole Sunda Shelf and
       the Gulf of Thailand went murky grey. Nearness is explicit now: the
       share of the ~31 km ring that is land, which reaches about 30 km off a
       straight coast and further into bays and gulfs, where plumes pool. */
    float river=clamp((Rf-0.16)/0.55,0.0,1.0)*smoothstep(0.0,0.45,landRing);
    float pn=fbm3(sdir*10.0+21.0);
    /* A plume leaves a MOUTH (3.23). At an even strength along every wet coast
       the mud drew as a ribbon of one width round the whole continent. Two
       crust-fixed scales gather it: whole reaches of coast that carry the big
       rivers, and lobes a few tens of km across that curl off them. */
    float reach=smoothstep(0.44,0.66,seamNoise(matDir(sdir),21.0,33.0));
    float curl=smoothstep(0.34,0.72,fbm3(sdir*74.0+vec3(pn*5.0)));
    float plume=shallow*river*(0.45+0.55*pn)*mix(0.12,1.0,reach)*mix(0.45,1.15,curl);
    col=mix(col, mix(vec3(0.27,0.44,0.34),vec3(0.47,0.42,0.28),smoothstep(0.16,0.46,plume)), clamp(plume*1.25,0.0,0.66));   // green at its edge, brown at its heart (3.23)
  }else{
    float w=clamp((T+6.0)/30.0,0.0,1.0);
    float pet=clamp((T+12.0)/34.0,0.16,1.35);
    /* G1 round 2 (2026-08-01): the aridity INDEX was right and its linear
       RESPONSE was wrong at both ends -- the desert core kept ~16% humidity
       (the green tinge over the erg) while a wet-tropics index of 0.6 never
       reached canopy (the southern Amazon rendered as woodland). The
       response is now an S-curve: nothing grows below index 0.10, and the
       canopy saturates by 0.72 -- which also dries Pangaea's interior
       harder, exactly as a megamonsoon interior should be. */
    /* THE JITTER BELONGS TO THE INDEX, NOT TO THE ANSWER (iteration 26,
       user-reported regression). The perturbation below used to be added
       AFTER this curve: once the S-curve saturates, noise on a value that
       is already 0 or 1 changes nothing, so all the wander collapsed onto
       a thin transition band and the biomes came back as straight
       latitude stripes. Perturbing the aridity index INSTEAD lets terrain
       decide where the boundary runs, everywhere, at every strength.
       Crust-fixed (matDir) so a forest edge travels with its continent
       rather than with the compass. */
    float ari=Rf/(0.46*pet);
    vec3 bd=matDir(sdir);
    float nA=seamFbm(bd,2.0,11.3)-0.5;                  // large, wandering
    float nB=seamFbm(bd,6.4,41.9)-0.5;                  // patchy detail
    float nC=seamNoise(bd,17.0,5.0)-0.5;               // fine fraying
    /* JITTER THE BOUNDARY, NOT THE FIELD. Perturbing the index everywhere
       pushed the Congo and Amazon cores below the canopy threshold and the
       rainforest broke into patches -- the opposite defect from the straight
       bands. A boundary needs wander only where it IS a boundary, so the
       perturbation is weighted by 4h(1-h), which peaks exactly at the
       transition and vanishes wherever the biome is already committed. Cores
       stay solid BY CONSTRUCTION, edges wander hard. */
    /* CANOPY CURVE 0.03 -> 0.61, RE-DERIVED AGAINST THE REPAIRED RAIN FIELD
       (iteration 39). The upper end barely moved from the 0.62 of iteration 27,
       and that is the finding: the curve was never what was wrong. The FIELD
       was. Measured on the old fields, the Rub al Khali indexed 0.404 while the
       Congo indexed 0.321 -- the driest sand on Earth reading wetter than
       rainforest -- so no threshold placed anywhere could separate forest from
       desert, and every attempt to tune this line traded one continent for
       another. With the climate solve fixed (meridional transport, the
       subsidence shadow cast west instead of east, recycling that thins
       inland), the same eighteen reference biomes now sort: rainforest 0.41-0.56,
       temperate forest 0.33-0.40, steppe 0.08-0.32, true desert 0.01-0.02.
       The lower end moves 0.10 -> 0.03 because the deserts are finally dry
       enough to need it. Chosen by minimising misclassification SEVERITY, not
       count: nothing is off by more than one class, so no desert draws as
       forest. See MODEL-GAPS section Q iteration 39. */
    float h0=coverAt(ari,w);
    float edge=4.0*h0*(1.0-h0);
    ari*=1.0+(nA*0.62+nB*0.32+nC*0.16)*edge;
    /* ...and real terms, not only noise: uplands wring rain out of the air
       they lift, basins and valley floors hold what falls on them, and a
       river corridor is green through a desert (the Nile is the argument). */
    ari*=1.0+clamp(zp/2400.0,0.0,1.0)*0.30;
    /* CONTINENTALITY -- the structural fix for the straight bands (user round,
       2026-08-02). Everything driving the biome lookup so far was ultimately a
       function of LATITUDE: rainfall is zonal, and warmth is latitude minus a
       lapse rate. Jittering such a field only wobbles a line that is still a
       line. The surface field already carries the one variable with real
       continental SHAPE in it -- fetch, how far the prevailing wind has run
       over land to reach this pixel (measured: 0.42-0.44 on the maritime
       margins of Europe and western North America, 0.99-1.00 in central
       Siberia and the American interior). A coast at 55 N and a continental
       interior at 55 N are not the same climate, and now they are not the same
       biome: the interior dries, and its winters bite, so the boreal band bends
       south into the heart of a continent exactly as it does on Earth. */
    float contl=clamp(fetchv,0.0,1.0);
    /* ...BUT A WET INTERIOR RECYCLES ITS OWN WATER. The Amazon and the Congo
       are the two most continental wet places on Earth, and both were being
       docked 12% for being continental: measured in the render, contl 1.01 and
       0.95, penalty x0.88 on each. That is backwards for them -- what waters
       the far side of the Amazon is the near side's evapotranspiration, which
       is why the basin stays rainforest three thousand kilometres from the
       Atlantic. The penalty is real where the upwind land is DRY (it is what
       keeps central Asia steppe), so it is faded out by local rainfall, which
       is the best available proxy for whether there is anything to recycle. */
    float recyc=smoothstep(0.10,0.24,Rf);
    ari*=mix(mix(1.10,0.88,contl), 1.06, recyc);
    ari+=clamp((420.0-zp)/900.0,0.0,1.0)*0.06
        +(smoothstep(0.25,0.62,drain)*0.20+clamp(trunk,0.0,0.5)*0.34)*(1.0-gCv);   // carved ground greens its own rivers
    /* THE ECOTONE JITTER IS GATED ON A STALE PROXY, AND FIXING THAT COSTS MORE
       THAN IT BUYS. The jitter above is weighted by edge, a parabola computed
       from h0 -- the humidity BEFORE the relief, continentality, drainage and
       trunk terms shift ari by as much as 0.43 on a 0.58-wide window. Where
       those terms carry a committed core across the threshold, the boundary is
       drawn with no jitter at all. Re-gating on the final value was built and
       measured: 280 Ma banding 90.0 to 87.7 at full strength 79.6, but the
       North American prairie fell from 2.98 land-greenness to 1.41 and the
       Congo lost 12%. The reason is the palette, not the gate -- a symmetric
       jitter at a grassland margin trades dark green for bright tan, and tan is
       far brighter, so half-and-half reads as tan. Additive-in-h (84.8), a
       continental-scale wander (72.0, prairie to -0.58) and a dry-side gate
       (73.1) were each measured and each cost more green than they bought.
       Left as-is deliberately: the win this round is upstream, in the corridor
       widths, which cost 0.24 greenness for 43 banding points. */
    /* Warmth is a smooth function of latitude, so biome edges derived from it
       alone run dead straight across the map. Real vegetation boundaries
       wander: they follow terrain, drainage and local exposure. Perturb both
       axes of the biome lookup with noise at two scales, and let low ground
       hold water, so forest and grassland interlock instead of striping. */
    // ...and the warmth axis too: a continental interior runs colder than a
    // maritime margin at the same latitude, which is the other half of why the
    // taiga reaches so much further south in Siberia than in Norway.
    w=clamp(w+(nA*0.15+nB*0.07+nC*0.04)-contl*0.05,0.0,1.0);
    float h=coverAt(ari,w);          // 0 bare desert .. 0.25 dry grass or scrub .. 0.5 savanna, steppe .. 0.75 open woodland .. 1 closed forest
    gDbgE=vec3(clamp(ari,0.0,1.0),w,h); gDbgT=T;
    /* Named biomes, not a two-stop green ramp.

       This used to interpolate three colours -- one dry, one middling, one wet
       -- across warmth and humidity, which meant every wet place on Earth was
       the same green and every dry place the same tan. A continental interior
       came out as one flat brown field the size of North America. Real
       vegetation at this scale is a mosaic of distinguishable things, so name
       them and let the lookup pick between them.

       DRY axis, cold to hot: cold steppe, gold grass steppe, stony reg, sand.
       MID axis: taiga, temperate woodland, dry woodland, savanna.
       WET axis: taiga, temperate broadleaf, monsoon forest, equatorial rain
       forest. The wet end is deliberately darkest and least yellow -- closed
       canopy absorbs almost everything. */
    /* FIVE STOPS ALONG THE COVER, THREE CLIMATES (3.23). There were three --
       dry, middling, wet -- and the moisture curve ran from bare to closed
       canopy so steeply that the Sahara met the Congo's green in two hundred
       kilometres. The cover is now calibrated on sixty present-day sites (see
       coverAt), and each stop is a thing that exists: bare ground, dry grass or
       scrub, savanna or steppe, open woodland, closed forest.

       Before grasses the second and third stops are not steppe and savanna. A
       seasonally dry interior in the Mesozoic is fern, cycad and conifer scrub
       over open ground, and in the Palaeozoic less than that: browner and
       darker than a grassland and never gold, because the gold is the grass. */
    float g0=1.0-uGrass;
    vec3 c0=band3(w, mix(vec3(0.545,0.533,0.443),vec3(0.501,0.478,0.420),g0),
                     mix(vec3(0.862,0.600,0.350),vec3(0.774,0.575,0.376),g0), vec3(0.985,0.660,0.372));
    vec3 c1=band3(w, mix(vec3(0.520,0.500,0.360),vec3(0.450,0.430,0.345),g0),
                     mix(vec3(0.735,0.610,0.375),vec3(0.600,0.500,0.345),g0),
                     mix(vec3(0.815,0.625,0.365),vec3(0.690,0.520,0.335),g0));
    vec3 c2=band3(w, mix(vec3(0.405,0.435,0.280),vec3(0.350,0.375,0.270),g0),
                     mix(vec3(0.530,0.525,0.300),vec3(0.415,0.425,0.270),g0),
                     mix(vec3(0.590,0.530,0.285),vec3(0.455,0.440,0.260),g0));
    vec3 c3=band3(w, vec3(0.245,0.320,0.205),
                     mix(vec3(0.325,0.405,0.215),vec3(0.285,0.360,0.210),g0),
                     mix(vec3(0.330,0.385,0.185),vec3(0.285,0.350,0.185),g0));
    /* The wet end is closed canopy, darkest and least yellow of all: the Amazon
       from orbit is nearly as dark as the ocean beside it. Its chroma was
       measured against the reference (iteration 84 and after) and stays. */
    vec3 c4=(w<0.5) ? mix(vec3(0.128,0.209,0.151), vec3(0.145,0.281,0.151), clamp(w*2.0,0.0,1.0))
                    : mix(vec3(0.150,0.285,0.150), vec3(0.059,0.165,0.077), clamp((w-0.5)*2.0,0.0,1.0));
    float hs=h*4.0;
    col=mix(mix(mix(mix(c0,c1,clamp(hs,0.0,1.0)),c2,clamp(hs-1.0,0.0,1.0)),c3,clamp(hs-2.0,0.0,1.0)),c4,clamp(hs-3.0,0.0,1.0));
    /* Savanna is not just "half-way to forest". It is grass with trees standing
       in it, and from orbit that is a coarse two-tone stipple rather than a
       blend -- which is what makes the Sahel and the cerrado read as themselves
       and not as pale jungle. Only in the warm, seasonally-dry band. */
    /* ...and the savanna stipple is grass with trees standing in it, so it needs
       grass. Before ~40 Ma the same climate band is closed or open woodland with
       no sward under it, which reads as a blend rather than a two-tone stipple. */
    float savb=clamp((h-0.22)/0.30,0.0,1.0)*clamp(1.0-(h-0.42)/0.26,0.0,1.0)*clamp((w-0.55)/0.25,0.0,1.0)*uGrass;
    /* Bent, in three sizes, and carried by the crust (3.47): one smooth noise with a cut through it drew round green spots 100 km
       across, and the country slid under them. */
    float stip=0.0; if(savb>0.01){ vec3 sq=matDir(sdir); sq+=0.016*(vec3(vnoise3(sq*52.0+5.0),vnoise3(sq*52.0+25.0),vnoise3(sq*52.0+45.0))-0.5); stip=0.50*vnoise3(sq*46.0+17.0)+0.30*vnoise3(sq*140.0+7.0)+0.20*vnoise3(sq*430.0+27.0); }
    col=mix(col, vec3(0.263,0.384,0.208), savb*smoothstep(0.44,0.70,stip)*0.50);

    /* Lithology. Under thin cover the ground takes its colour from the rock,
       and rock is not one brown. Two scales of noise pick between a red-bed
       sandstone, a pale carbonate platform, a grey shield and a dark mafic
       province; the choice is stable in world space, so a basin keeps its
       colour as the continent drifts. Strongest where vegetation is thin --
       which is exactly where the flat brown patches were.

       Single-octave vnoise3, not fbm3. These fields are broad enough that
       five octaves buy nothing visible, and adding six fbm3 calls to this
       shader took it past what software GL would link at all -- a black
       globe, with no compile error, just "program not valid". Every noise
       tap here is on the per-pixel path for the whole planet. */
    /* Substrate drives the rock colour now, not noise alone. A soft sediment
       basin, an old planed-down shield and a freshly exposed orogen are three
       different-looking grounds, and the surface field can tell them apart
       from the terrain -- so the noise only decides WHICH red bed or which
       shield, while hardness decides the family. */
    float lith=vnoise3(sdir*3.7+61.0);
    float lith2=mix(seamNoise(matDir(sdir),11.0,29.0), hardness, 0.55);
    vec3 redbed = vec3(0.671,0.416,0.267);
    /* Arid HARD ground on old shields is lateritic -- iron-stained regolith.
       This is what makes central Australia read RED from orbit (G1). */
    vec3 laterite = vec3(0.694,0.400,0.243);
    vec3 carb   = vec3(0.769,0.741,0.639);
    vec3 shield = vec3(0.494,0.482,0.427);
    vec3 mafic  = vec3(0.404,0.388,0.365);
    vec3 rockCol = mix(mix(redbed, carb, smoothstep(0.34,0.62,lith)),
                       mix(shield, mafic, smoothstep(0.40,0.70,lith2)),
                       smoothstep(0.42,0.66,lith2));
    float bare=clamp(1.0-h*1.55,0.0,1.0)*clamp(0.45+0.55*(1.0-uVeg),0.0,1.0);
    col=mix(col, rockCol, bare*(0.30+0.35*lith2));
    /* ...and on LOW ground: laterite is what hundreds of thousands of years
       of tropical wet-dry weathering leave on an old, stable lowland surface,
       not a crest -- where
       an orogen's crest read as flat it came out laterite-orange (the orange
       patches on the belts). Faded out between 1.2 and 2.2 km. */
    float latw=bare*smoothstep(0.45,0.75,hardness)*smoothstep(0.62,0.30,h)*(0.55+0.45*vnoise3(sdir*7.3+91.0))
              *(1.0-smoothstep(1200.0,2200.0,zp));
    col=mix(col, laterite, clamp(latw,0.0,1.0)*0.44);

    /* Drainage. Flat low ground that gets any rain at all collects it, and
       alluvium is darker and greener than the slopes above it -- floodplains,
       deltas, playas and the braided valleys between ranges. rug is already the
       local relief, so flatness is free. This is what breaks a continental
       interior into basins and uplands instead of one field. */
    // NOT named "flat": that is a GLSL interpolation qualifier and using it as
    // an identifier is a syntax error, which shows up only as a black globe.
    float flatn=clamp(1.0-rugC*2.6,0.0,1.0);
    float lowl=clamp((900.0-zp)/1100.0,0.0,1.0);
    float allu=flatn*lowl*clamp(h*1.8,0.0,1.0);
    col=mix(col, mix(vec3(0.373,0.404,0.267), vec3(0.267,0.361,0.220), h), allu*0.30);

    /* Continentality. Air that has crossed two thousand kilometres of land
       arrives with nothing left in it, and the ground shows it: dust, loess and
       salt rather than soil. This is why a supercontinent has a dead heart and
       a wet rim, and the fetch field is the only thing in the shader that knows
       how far inland a pixel really is -- latitude cannot tell you. */
    float inland=clamp((fetchv-0.35)/0.5,0.0,1.0);
    col=mix(col, mix(vec3(0.741,0.678,0.541), vec3(0.667,0.612,0.502), lith),
            inland*0.30*clamp(1.0-h*1.1,0.0,1.0));

    /* Rivers. Not drawn as lines over the terrain but as what a river actually
       is on the ground: a corridor of wetter, greener land with a channel in
       it. The corridor comes first and is much wider, which is what makes a
       floodplain read; the channel is anti-aliased in SCREEN space so it stays
       a clean thread at any zoom instead of a staircase.

       Rivers do not run over an ice sheet, and they do not show under closed
       canopy from orbit, so both suppress it. */
    /* Rivers, drawn so they read at every zoom.

       The lesson from the last try: a thin blue channel is SUB-PIXEL at
       continental scale, so from a whole-continent view the interior still
       looked riverless even though the network was there. What you actually
       see of a river system from orbit is not the water -- it is the corridor
       of greener, denser vegetation along it, a dendritic tracery that is
       visible precisely because it is WIDE. So lead with that.

       Three nested bands, widest and palest first: a broad valley greening,
       then a darker riparian core, then the water channel itself -- the last
       still anti-aliased in screen space so it sharpens to a clean thread when
       you zoom in. drain is normalised per age so the network is a fixed thin
       fraction of land at any time, which keeps this from swamping a wet age. */
    float rvalley=smoothstep(0.36,0.60,drain);
    col=mix(col, mix(vec3(0.298,0.420,0.259), vec3(0.220,0.392,0.224), h), rvalley*0.12*(1.0-gCv));
    float ripcore=smoothstep(0.56,0.74,drain);
    col=mix(col, mix(vec3(0.231,0.388,0.263), vec3(0.157,0.337,0.212), h), ripcore*0.12*(1.0-gCv));
    /* A THIN meandering thread, not a solid slab. The flow-accumulation field is
       valley-scale (~20 km), so thresholding it into solid blue fills a wide,
       low-relief basin (the Amazon, the Pangaean interiors) as rectangular
       blocks -- the "blocky rivers" a reader saw. Draw the water as the AA'd
       CHANNEL CORE (a screen-space-sharp line that stays one thread wide at any
       zoom) plus only a faint solid at the very trunk, so it reads as a river
       following its green corridor rather than a flooded rectangle. */
    float chan=drain-0.60;
    float aac=max(fwidth(drain),0.0016);
    float sharp=clamp(chan/aac*0.8+0.5,0.0,1.0);          // thin AA channel line
    float trunk2=smoothstep(0.72,0.86,drain)*0.6;         // faint fill only on the biggest trunks
    float river=max(trunk2, sharp)*(1.0-clamp(uSchem,0.0,1.0));
    /* NOT WATER IN EVERY VALLEY (3.23). The drainage field runs along each valley
       of a range at much the same strength, and painted as open water that made
       a wet belt a net of blue troughs. A mountain river is a few hundred metres
       of water at most: on broken ground only the trunk shows, and elsewhere a
       channel takes the share of the pixel it could fill. */
    river*=mix(1.0,0.12,smoothstep(0.10,0.28,rugC))*mix(clamp(3.0/gPxKm,0.30,1.0),1.0,trunk2);
    // the water itself is drawn from the river lines, below (3.29)
    /* The tree line. Cold and wet used to come out dark forest green, because
       the lookup only ever asked how WET the ground was -- so the Arctic coast,
       Patagonia and every high plateau were painted as rainforest. No tree
       grows where the mean annual temperature is much below freezing however
       much it rains: what grows is tundra, a mosaic of moss, sedge, lichen and
       bare frost-shattered rock, and it is one of the largest biomes on Earth.

       Blend toward it through the band where forest actually fails, and give
       it its OWN mottle -- tundra is patchier at close range than anything
       else on land, because the pattern comes from frozen ground rather than
       from a canopy. */
    float treeline=clamp((-1.5-T)/6.5,0.0,1.0);
    float peat=clamp(h*1.15,0.0,1.0);
    vec3 tund=mix(vec3(0.494,0.463,0.396), vec3(0.400,0.447,0.361), peat);
    float polar=fbm3(sdir*38.0+63.0)-0.5;
    tund*=1.0+polar*0.20;
    tund=mix(tund, vec3(0.545,0.529,0.494), clamp(zp/2600.0,0.0,1.0)*0.45);
    col=mix(col, tund, treeline*0.92);
    /* Fine within-biome mottle: real vegetation is never one flat colour -- it
       is canopy, clearing and slope mixed at every scale. Two high-frequency
       noises vary the tone, strongest on well-watered ground, so forest and
       plain read as textured rather than painted. This is the "higher detail"
       vegetation, and it is per-pixel so it holds up at any zoom. */
    float fine=fbm3(sdir*23.0+7.0)-0.5;
    float fine2=fbm3(sdir*58.0+29.0)-0.5;
    float veget=clamp(h*1.3,0.06,1.0);
    // No polar fade on these: they are isotropic 3D noise sampled on the sphere,
    // so they never had a pole problem -- fading them was pure loss of detail,
    // and it is why the caps read blank next to the rest of the map.
    col*=1.0+(fine*0.14+fine2*0.07)*veget;
    col.g+=fine*0.045*h;                         // patchy darker/lighter stands
    /* DESERT AND BARREN LAND GET THEIR OWN GEOLOGY (fidelity round,
       2026-07-31). Both used to be ONE flat ramp -- which is why the
       Precambrian, the deep future and every hot-desert interior rendered as
       blank card while vegetated land was textured: all the existing mottles
       are vegetation-gated. A real desert is the most legible geology on
       Earth -- iron-red shield centres, pale sandstone platforms, dark
       duricrust rises -- so the barren palette now rides the same lithology
       noise the rock colours do, with the within-biome mottle applied
       UNGATED and an outcrop-scale grain of its own. */
    vec3 mdc=matDir(sdir);
    float duri=vnoise3(mdc*230.0+41.0)-0.5;
    /* MESOSCALE GEOLOGY TONE (fidelity round iter 2) -- the missing energy at
       continental zoom. Google-scale imagery varies in TONE at 50-500 km:
       erosion provinces, sediment basins, old flood plains. All our texture
       so far lives finer than that (and most of it was vegetation-gated), so
       wide framings read as airbrush. Two crust-locked octaves, shaped by the
       substrate-hardness field so the pattern follows geology rather than
       floating over it, darkening slightly with hardness -- applied to ALL
       land, vegetated or barren. */
    float meso=(seamFbm(mdc,6.5,83.0)-0.5)+(seamFbm(mdc,16.0,29.0)-0.5)*0.55;
    float mesoAmp=0.15+0.08*(1.0-moistw);
    col*=1.0+meso*mesoAmp;
    /* ...and HUE, not just brightness. Real provinces differ in colour family
       -- iron-warm rises against cool pale basins -- and a grey modulation of
       one tan can never read as geology. A second low-frequency field swings
       the colour between a warm-red and a cool-pale cast, strongest where
       vegetation is thin so forests stay forests. */
    float prov=seamFbm(mdc,4.2,7.0)-0.5;
    vec3 warmT=vec3(1.075,0.985,0.90);
    vec3 coolT=vec3(0.935,1.000,1.065);
    col*=mix(coolT, warmT, clamp(0.5+prov*1.6,0.0,1.0))*(1.0-moistw*0.55)
        +vec3(1.0)*(moistw*0.55);
    col*=1.0-smoothstep(0.55,0.95,hardness)*0.06;
    /* BARE CONTINENTS HAVE GEOLOGY (3.23). For the first six tenths of this
       timeline nothing grew on land, and the ground wore its rocks in the open:
       this was one mottled brown ramp, painted over everything the blocks above
       had worked out. A bare craton from orbit is the Pilbara, Labrador and the
       Tibesti: pale granite domes with dark greenstone wrapped between them, red
       sandstone basins with their beds showing as rings, black plateaus of flood
       basalt. Each is a body with a size and an edge, welded to the crust so it
       rides its continent, and each is placed by what the fields know -- basins
       where the ground sits low, old belts where the substrate is hard. Which
       craton held which belt is not in the model: illustrative (MODEL-GAPS).
       Moved ABOVE the desert block, so sand seas, pans and hamada lie on top of
       it as they lie on bedrock; they used to be painted out. */
    float bareG=pow(1.0-uVeg,0.5)*clamp(0.92+0.08*(1.0-h)+zp/9000.0,0.0,1.0);
    /* AFTER TODAY THE PLANTS ARE STILL THERE (3.29). uVeg falls in the future as
       heat and drought thin the cover, and read as one number for the world it
       laid three fifths of bare rock over the wettest forest too: every continent
       of +100 Myr was one drab brown-green. The cover fails where it is dry. So
       with grass on the planet the rock shows by moisture: the wet lands stay
       green, and the drying interiors show their beds, basalts and red basins. */
    float lateV=uGrass*smoothstep(0.0,0.10,1.0-uVeg);
    bareG=mix(bareG, (0.08+0.72*(1.0-smoothstep(0.14,0.44,h)))*clamp(0.35+2.2*(1.0-uVeg),0.0,1.0), lateV);
    /* WHAT THE GROUND IS MADE OF (3.44, _g, build/rock_map.py): laid down and worn away
       as the model tells it, and carried by the crust. The map is in 40 km cells, so
       its lines wander with the crust and each kind ends at an edge: where two
       meet, a noise of its own decides for each, in patches down to a few km. */
    vec4 rkA=vec4(0.0); vec3 rkM=vec3(0.0); float rkOn=max(uStkRock.x,uStkRock.y);
    if(rkOn>0.5){
      vec2 rw2=(vec2(vnoise3(mdc*70.0+3.0),vnoise3(mdc*70.0+23.0))-0.5)*100.0+(vec2(vnoise3(mdc*260.0+3.0),vnoise3(mdc*260.0+23.0))-0.5)*32.0;
      if(gPxKm<2.5) rw2+=(vec2(vnoise3(mdc*1100.0+3.0),vnoise3(mdc*1100.0+23.0))-0.5)*8.5;
      vec3 rw=(Eax*rw2.x+Nax*rw2.y)/6371.0;
      vec2 ru=uvFromDir(normalize(sdir+rw-sdir*dot(rw,sdir)));
      vec4 a=uStkRock.x>0.5?rockTap(stkA,wA(ru)):rockTap(stkB,wB(ru)), l=uStkRock.x>0.5?landTap(stkA,wA(ru)):landTap(stkB,wB(ru));
      if(uStkRock.x>0.5&&uStkRock.y>0.5&&mixf>0.003){ a=mix(a,rockTap(stkB,wB(ru)),mixf); l=mix(l,landTap(stkB,wB(ru)),mixf); }
      rkA=a; gLand=l; gLavaK=smoothstep(0.45,0.85,a.r);
      if(max(a.r,max(a.g,a.b))>0.004){ float n0=0.55*vnoise3(mdc*52.0+61.0)+0.30*vnoise3(mdc*170.0+19.0)+0.15*(gPxKm<10.0?vnoise3(mdc*620.0+7.0):0.5), n1=0.55*vnoise3(mdc*44.0+11.0)+0.30*vnoise3(mdc*150.0+83.0)+0.15*(gPxKm<10.0?vnoise3(mdc*540.0+37.0):0.5), aaR=0.03+0.012*gPxKm;
      rkM.x=smoothstep(-aaR,aaR,a.r-0.10-0.75*(1.0-n0)*step(0.001,a.r))*smoothstep(0.0,0.06,a.r);                                 // lava: a sheet with a front
      rkM.y=smoothstep(-aaR,aaR,a.g-0.05-0.95*(1.0-n1)*step(0.001,a.g))*smoothstep(0.0,0.06,a.g)*(1.0-rkM.x);
      rkM.z=smoothstep(-aaR*2.0,aaR*2.0,a.b-0.04-0.95*n1*step(0.001,a.b))*smoothstep(0.0,0.06,a.b)*(1.0-rkM.x); }
    }
    if(uVeg<0.999){
      vec3 wq3=vec3(seamNoise(mdc,9.0,3.0),seamNoise(mdc,9.0,13.0),seamNoise(mdc,9.0,23.0))-0.5;
      vec3 gq=mdc+wq3*0.055;
      // the shield: grey-pink gneiss, paler and pinker on granite domes
      float dome=vnoise3(gq*34.0+71.0)*0.6+vnoise3(gq*88.0+9.0)*0.4;
      vec3 rock=mix(vec3(0.505,0.462,0.415), vec3(0.668,0.590,0.512), smoothstep(0.34,0.66,dome));
      rock=mix(rock, vec3(0.640,0.520,0.420), 0.45*smoothstep(0.40,0.66,lith));
      // greenstone belts: dark ribbons a few tens of km wide, wrapped round the domes
      float crat=smoothstep(0.40,0.60,seamNoise(mdc,3.3,37.0)*0.75+hardness*0.25);
      float gsN=abs(vnoise3(gq*17.0+51.0)*0.68+vnoise3(gq*41.0+15.0)*0.32-0.5);
      float gs=(1.0-smoothstep(0.018,0.060,gsN))*crat*smoothstep(0.30,0.52,seamNoise(mdc,26.0,81.0));
      rock=mix(rock, vec3(0.262,0.258,0.240), gs*0.78);
      // dykes, thin and straight, only when a pixel can hold them
      if(gPxKm<4.0){
        /* In swarms (3.33): one even set right across a craton was a ruler's
           work. A swarm is a few hundred km across, fans a little, its dykes
           unevenly spaced, each running out along its length. */
        vec3 dax=normalize(vec3(0.61,0.23,-0.76)+(vec3(vnoise3(mdc*2.6+3.0),vnoise3(mdc*2.6+23.0),vnoise3(mdc*2.6+43.0))-0.5)*0.5);
        float dx=dot(mdc,dax)*46.0+2.6*vnoise3(mdc*4.7+71.0)+0.10*wq3.x, di=floor(dx);
        float dh=fract(sin(di*12.9898+4.1)*43758.5453), dk=abs(fract(dx)-0.25-0.5*dh);
        float swm=smoothstep(0.56,0.72,vnoise3(mdc*7.5+29.0))*smoothstep(0.40,0.58,vnoise3(mdc*21.0+vec3(di*3.7)));
        rock=mix(rock, vec3(0.300,0.285,0.262), (1.0-smoothstep(0.006,0.024,dk))*step(0.35,dh)*swm*crat*0.30*(1.0-smoothstep(2.0,4.0,gPxKm)));
      }
      // sedimentary basins: rusty sandstone, its beds outcropping as rings
      float bs=seamFbm(mdc,4.6,19.0);
      float basin=smoothstep(0.50,0.60,bs+0.10*smoothstep(150.0,-350.0,zp-gMac))*(1.0-smoothstep(0.30,0.60,rugC))*(1.0-0.65*rkOn);     // what lies under the map's own beds is anyone's guess
      // faint, uneven and only here and there: a full set of even rings read as a fingerprint
      float beds=0.5+0.5*sin((bs+0.10*vnoise3(gq*13.0+5.0)+0.05*vnoise3(gq*46.0+5.0))*96.0)*0.55*smoothstep(0.45,0.70,vnoise3(mdc*15.0+63.0));
      vec3 sst=mix(vec3(0.640,0.372,0.262), vec3(0.742,0.520,0.372), beds);
      sst=mix(sst, vec3(0.725,0.655,0.545), 0.55*smoothstep(0.56,0.74,seamNoise(mdc,12.0,44.0)));
      rock=mix(rock, sst, basin*0.80);
      // flood basalt: rare, black, stepped at the edge where the flows end
      float fbz=seamFbm(mdc,3.7,97.0)+0.03*vnoise3(gq*60.0+2.0);
      float lip=smoothstep(0.640,0.652,fbz)*0.55+smoothstep(0.664,0.674,fbz)*0.25+smoothstep(0.690,0.700,fbz)*0.20; lip*=1.0-rkOn;
      rock=mix(rock, vec3(0.235,0.216,0.205), lip*0.80);
      /* Wet ground without roots: darker, greyer regolith and a skin of
         microbial crust in the hollows; dry ground keeps its iron. */
      rock=mix(rock, rock*vec3(0.70,0.68,0.65), smoothstep(0.35,1.0,h)*0.75);
      rock=mix(rock, vec3(0.470,0.440,0.400), 0.35*smoothstep(1400.0,3200.0,zp));
      rock*=1.0+(fine*0.15+fine2*0.10+duri*0.12);
      rock*=(1.0+meso*0.30)*mix(coolT, warmT, clamp(0.5+prov*1.6,0.0,1.0));
      /* HALF-GROWN LAND (3.42.1). Where a forest stands thin over wet ground, as after the end of the Permian, what shows
         between the trees is soil, one brown, in ragged openings from 100 km down to 10 and more of them on high ground. The
         bare world's domes and basins showed through it evenly, and read as round pale blotches 200 km wide. */
      float soil=smoothstep(0.02,0.40,uVeg)*smoothstep(0.12,0.50,h);
      if(soil>0.004){
        rock=mix(rock, vec3(0.452,0.378,0.300)*(1.0+meso*0.30+fine*0.12+fine2*0.10), 0.86*soil);
        vec3 rw=mdc+wq3*0.03+(vec3(vnoise3(mdc*120.0+5.0),vnoise3(mdc*120.0+23.0),vnoise3(mdc*120.0+47.0))-0.5)*0.014;
        float rg=0.55*seamFbm(rw,55.0,13.0)+0.45*seamFbm(rw,210.0,31.0)-0.5+clamp((zp-gMac)/500.0,-0.10,0.10);
        bareG=clamp(bareG+soil*bareG*(1.0-bareG)*1.7*clamp(rg*4.5,-1.0,1.0),0.0,1.0);
      }
      col=mix(col, rock, clamp(bareG,0.0,1.0));
      /* Rivers with no roots to hold their banks did not meander: they spread
         into braidplains tens of km wide, pale gravel laced with shifting water. */
      float bp=smoothstep(0.46,0.70,max(drain,trunk))*bareG;
      float br=abs(vnoise3(mdc*420.0+wq3*9.0)-0.5);
      vec3 braid=mix(vec3(0.660,0.602,0.515), vec3(0.330,0.385,0.380), (1.0-smoothstep(0.05,0.16,br))*0.75*smoothstep(0.02,0.14,Rf));
      col=mix(col, braid, bp*0.62);
      col=mix(col, vec3(0.180,0.290,0.320), river*bareG*0.70);
    }
    /* ...and its colours, wherever the ground shows: all of it before plants, in dry
       country since. Read off Sentinel-2 over the Harrat Khaybar, the Hadhramaut, the
       Kimberley and the Painted Desert. Under grass a rock still tints the soil. */
    if(rkOn>0.5 && max(rkM.x,max(rkM.y,rkM.z))>0.004){
      float rkB=clamp(max(bareG,1.0-uVeg*smoothstep(0.08,0.55,h)),0.0,1.0), rkF=rkM.x*smoothstep(0.22,0.44,gLand.g)*smoothstep(0.75,0.95,rkA.r),     // new flood lava buries its forest
        rkS=1.0-0.55*smoothstep(0.55,1.0,h), rkV=max(mix(0.40*rkS,1.0,rkB),0.93*rkF), rkR=mix(0.26*rkS,1.0,rkB), rkC=mix(0.14*rkS,1.0,rkB), g1=vnoise3(mdc*330.0+27.0), g2=vnoise3(mdc*1300.0+5.0), g3=0.6*g1+0.4*g2, wetR=smoothstep(0.35,1.0,h);
      /* limestone: cream and grey-cream country, whiter where it is freshly cut */
      vec3 cL=mix(vec3(0.660,0.600,0.495), vec3(0.805,0.755,0.655), smoothstep(0.30,0.70,g3+0.25*(hardness-0.5)));
      /* red beds: brick to rose, a paler bed among them following the ground's own height */
      float bedH=(zp+90.0*((rkM.z>0.01?vnoise3(mdc*85.0+9.0):0.5)-0.5)+30.0*(g1-0.5))/95.0, rkBd=smoothstep(0.55,0.80,fract(sin(floor(bedH)*12.9898)*437.585)+0.35*(smoothstep(0.35,0.65,fract(bedH))-0.5));
      vec3 cR=mix(mix(vec3(0.520,0.270,0.175),vec3(0.660,0.400,0.270),smoothstep(0.30,0.70,g3)), vec3(0.715,0.575,0.435), 0.55*rkBd);
      /* lava: near black where it is fresh, brown where it has rotted; the flows overlap in lobes, each a shade of its own */
      float lb=rkM.x>0.01?vnoise3(mdc*190.0+vec3(5.0,1.0,8.0))+0.35*vnoise3(mdc*640.0+31.0):0.6, lf=fract(lb*4.0), fr=1.0-smoothstep(0.0,0.10,min(lf,1.0-lf));
      vec3 cV=mix(vec3(0.185,0.170,0.165), vec3(0.330,0.262,0.215), smoothstep(0.85,0.25,rkA.r)*0.7+0.35*(fract(sin(floor(lb*4.0)*71.3)*913.7)-0.5));
      cV*=1.0+0.30*fr*smoothstep(4.0,1.5,gPxKm)*(lf<0.5?1.0:-0.6)+0.16*(g2-0.5);
      cL*=mix(1.0,0.72,wetR); cR*=mix(1.0,0.80,wetR); cV*=mix(1.0,0.92,wetR);
      vec3 gr=vec3(1.0+fine*0.12+duri*0.10);
      col=mix(col, cR*gr, rkM.z*rkR*0.74); col=mix(col, cL*gr, rkM.y*rkC*0.66); col=mix(col, cV*gr, rkM.x*rkV*0.90);
      gRkS=max(rkM.x*rkV*0.95,max(rkM.y*rkC,rkM.z*rkR)*0.62);
    }
    /* DESERT IS NOT ONE TAN (G6). Measured on the frame, the Sahara's interior
       carries a HUE standard deviation of 3.2 -- its brightness varies, its
       colour does not, which is exactly what makes it read as an airbrushed
       sheet. The reference shows four materials at continental scale: pale
       cream sand sheets, ORANGE dune fields, dark stony hamada, and white pans.
       Three of them fall out of fields already shipped, because what sorts them
       is where sand can collect -- soft substrate to supply it, no drainage to
       carry it away, and low relief to trap it. Hamada is the complement: hard
       rock that keeps its relief and never buries. */
    /* The relief measure steps with the 10 km map's cells and with the codec's
       blocks, and tones keyed straight to it had square shoulders (3.33). For
       tones its threshold wanders by crust noise, so rock and floor meet in
       bays and spurs. */
    float rugT=max(rugC+0.52*(seamFbm(mdc,34.0,67.0)-0.5)+0.44*(fbm3(mdc*150.0+41.0)-0.5)+0.10*(vnoise3(mdc*2600.0)-0.5),0.0);
    float desert=clamp(1.0-h/0.24,0.0,1.0);
    if(desert>0.002){
      /* GATED ON RELIEF, NOT ON SUBSTRATE. The first attempt sorted these by
         the hardness channel, which turns out to be nearly uniform: measured on
         the shipped field, its median is 0.55 in the Sahara, 0.53 in the Rub al
         Khali, 0.57 in the Taklamakan and 0.48 in the Amazon, with the whole
         Saharan p10-p90 spanning 0.53 to 0.59. A field that constant cannot
         discriminate anything, and the erg term evaluated to 0.10 everywhere.
         Relief does vary, and it is also the honest discriminator: sand
         collects where the ground is flat and cannot rest where it is broken,
         which is why the Grand Erg and the Tanezrouft are smooth sheets while
         the Hoggar and Tibesti stand out of them as dark massifs. */
      /* Flow accumulation includes dry catchments (3.57). It cut a scalloped
         trench across the Tarim. Actual channels and their cover are drawn separately. */
      /* SAND LIES ON FLAT GROUND (3.36). The gate had wandered by half its range
         so as not to show the map's cells, and let dunes climb whole ranges. It
         wanders a little, and where the ground is carved the slope itself
         decides: sand fills the floor and stops at the foot of the hill. */
      float rugS=max(rugC+0.12*(seamFbm(mdc,34.0,67.0)-0.5)+0.10*(fbm3(mdc*150.0+41.0)-0.5),0.0);
      float lowrel=1.0-smoothstep(0.07,0.24,rugS);
      /* AN ERG IS A BODY, NOT A SPECKLE. Real sand seas are a few named things
         the size of countries -- the Grand Erg Oriental, the Tenere, the Rub al
         Khali -- because sand needs a basin to collect in over millions of
         years. A low-frequency crust-locked mask decides WHERE one is, while
         relief and altitude decide how far it reaches; and in the last few
         million years they are where they are today (ergToday). */
      /* Where three plates meet only two frames are at hand, and a sand sea ended there on the plate map's own squares (3.43): none lies on a seam. */
      float ergRaw=rkOn>0.5 ? 0.42 : mix(seamFbm(mdc,3.4,53.0)+0.10*(seamNoise(mdc,26.0,13.0)-0.5), 0.42, smoothstep(0.22,0.48,gMatW)), ergBody=smoothstep(0.40,0.60,ergRaw), deep=smoothstep(0.52,0.70,ergRaw);
      /* WHERE THE WIND LEFT IT (3.44): rock_map.py takes loose sand from dry low floors, carries it down the wind
         round the high ground, and drops it. How it ends, and what it looks like, is the business of whole pieces
         of real desert since 3.45 (GRFRAG, desert()): what goes there is only how likely sand is at each place. */
      float ergNow=1.0-smoothstep(3.0,8.0,abs(uEpoch.x));
      if(rkOn>0.5 && ergNow<1.0){ float sd=rkA.a+(0.62*(fbm3(mdc*38.0+3.0)-0.5)+0.34*(fbm3(mdc*150.0+9.0)-0.5))*smoothstep(0.0,0.16,rkA.a)*(1.0-0.55*smoothstep(0.45,0.9,rkA.a));
        ergBody=smoothstep(0.03,0.62,sd); deep=smoothstep(0.38,0.82,sd);
        /* Fade the relief test with its map too (3.57). */
        float relief=rugS+0.60*(fbm3(mdc*150.0+63.0)-0.5)+0.45*(fbm3(mdc*620.0+3.0)-0.5);
        lowrel=mix(lowrel,1.0-0.72*smoothstep(0.26,0.82,relief),1.0-ergNow);
      }
      vec2 ll=uv*vec2(360.0,180.0)-vec2(180.0,90.0);
      float coast=0.0;
      if(ergNow>0.0){
        coast=1.0-smoothstep(1.05,1.65,length((ll-vec2(15.2,-24.6))/vec2(1.3,2.2)));
        vec2 et=ergToday(ll,mdc,coast);
        ergBody=mix(ergBody,et.x,ergNow); deep=mix(deep,et.y,ergNow);
        /* Let dunes climb a low coastal apron (3.57). Deep sand buries the gullies. */
        lowrel=mix(lowrel,1.0-(1.0-coast)*smoothstep(0.22,0.54,rugS),ergNow*et.x);
      }
      if(gCv>0.0){
        float sc=length(vec2(cvS(gCv0.r,1.0),cvS(gCv0.g,1.0)));
        vec2 se=mix(vec2(0.030,0.095),vec2(0.12,0.26),ergBody*lowrel);
        float buried=coast*smoothstep(0.0,0.68,ergNow)*smoothstep(0.26,0.64,ergBody);
        lowrel*=1.0-gCv*(1.0-buried)*smoothstep(se.x,se.y,sc);
      }
      /* AND A BASIN TO COLLECT IN: sand is swept off ground that stands above its
         surroundings and gathers below them, so it fades out where this point
         stands 100-400 m above the mean of the four +-137 km taps, and with
         height: every large sand sea on Earth lies below ~1.5 km. */
      /* (3.44: the four taps stand square to the map, and one hill cut a square hole at each of them. The rock map has
         already asked which ground is low, so past ages only keep sand off the hill itself.) */
      float sink=(1.0-smoothstep(100.0,400.0,zp-gMac))*(1.0-smoothstep(1500.0,2600.0,zp)); sink=mix(sink,1.0-smoothstep(1700.0,2600.0,zp),rkOn*(1.0-ergNow));
      float erg=smoothstep(0.02,0.30,desert)*lowrel*ergBody*sink;
      gErgD=desert*(1.0-smoothstep(0.22,0.50,rugS))*(1.0-0.9*smoothstep(0.55,0.72,rkM.x+0.55*(fbm3(mdc*260.0+5.0)-0.5)+0.30*(vnoise3(mdc*1100.0)-0.5)))*smoothstep(0.30,0.55,seamFbm(mdc,11.0,83.0)+1.2*erg)*(1.0-smoothstep(1500.0,2600.0,zp)); if(gCv>0.0)gErgD*=1.0-gCv*smoothstep(0.10,0.30,length(vec2(cvS(gCv0.r,1.0),cvS(gCv0.g,1.0))));
      gErgP=erg; erg=smoothstep(0.09,0.72,erg);
      float ham=desert*smoothstep(0.08,0.62,rugT)*(1.0-0.85*uSnowball)*(1.0-0.75*max(rkM.y,rkM.z));   // under a snowball's thin ice it showed as dark worms
      /* The dunes (3.45). Until here they were lines drawn by formula along the wind, and close in a sand sea was brushed
         fur over smooth brown blots. They are in the pieces now, turned along the same wind: a surface wind is turned by the
         Coriolis force, so the line is NE-SW north of the equator and NW-SE south of it, and sand is reworked in thousands
         of years, so a drifting plate's dunes turn with its latitude. */
      ham*=1.0-0.92*erg;
      gErg=erg;
      /* Long exposure on quiet dry lowlands (3.57). Red beds record earlier dry
         spells. Hard basement can weather too, away from belts and their foredeeps. */
      float young=max(max(gShort,gArc),max(gLand.a,gFore/400.0));
      float stable=(1.0-smoothstep(0.04,0.42,young))*(1.0-smoothstep(600.0,1600.0,gMac));
      float old=max(smoothstep(0.14,0.72,rkA.b),0.68*smoothstep(0.48,0.64,hardness));
      float iron=0.40*stable*old*(1.0-smoothstep(0.15,0.75,rkA.r+rkA.g))*smoothstep(4.0,22.0,T);
      if(ergNow>0.0){
        float inland=1.0-smoothstep(0.66,1.07,length((ll-vec2(129.0,-24.0))/vec2(14.0,10.0)));
        inland*=1.0-0.72*smoothstep(133.0,138.0,ll.x)*(1.0-smoothstep(-28.0,-25.2,ll.y));
        float redSand=0.23*coast+0.12*(1.0-smoothstep(3.5,7.0,length(ll-vec2(45.5,27.0))));
        redSand+=0.17*(1.0-smoothstep(0.32,1.0,length((ll-vec2(54.4,20.9))/vec2(4.5,3.8))));
        iron=mix(iron,max(inland,redSand*erg),ergNow);
      }
      float rim=clamp(1.5*(seamFbm(mdc,5.2,71.0)-0.42)+0.75*(1.0-deep)*smoothstep(0.34,0.58,seamFbm(mdc,7.0,3.0)),0.0,1.0);
      vec3 ergCol=mix(vec3(0.690,0.603,0.475),vec3(0.755,0.529,0.346),smoothstep(0.0,0.62,rim)*smoothstep(6.0,21.0,T));
      ergCol*=0.97+0.06*fbm3(mdc*46.0+19.0);
      if(gCv>0.0){ float sm=1.0-0.95*smoothstep(0.0,0.7,erg); gEroE*=sm; gEroN*=sm; }     // the sand buries what the water had cut
      vec3 hamCol=vec3(0.404,0.369,0.318)*(1.0+(fine*0.22+duri*0.15));
      /* PALE BASIN FLOORS (the colour round). A desert from orbit is bright
         floors between dark ranges -- the Great Basin's bajadas and playas,
         the Lut, the Tarim's rim, the Chad basin -- because a floor is fresh
         alluvium, gravel and salt, while a range is weathered, varnished rock.
         Here a floor that was not a sand sea kept the base desert tan, the
         same tone as the slopes above it, and the eye lost the basin. So flat
         arid ground standing below the mean of the four +-137 km taps takes a
         pale alluvium, paler toward a playa the lower it sits; ergs and
         hamada are laid over it below. rugC keeps it off broken ground and
         the codec's blocks (see rugC); the height fade keeps it off Tibet and
         the Altiplano, whose tones are tuned apart. */
      float bfloor=desert*smoothstep(40.0,-260.0,zp-gMac)*(1.0-smoothstep(0.08,0.32,rugT))
                  *(1.0-smoothstep(2200.0,3400.0,zp))*uFloorK;
      vec3 alluv=mix(vec3(0.745,0.690,0.576), vec3(0.851,0.824,0.757), smoothstep(-150.0,-520.0,zp-gMac));
      alluv*=1.0+(fine*0.10+duri*0.08);
      col=mix(col, alluv, clamp(bfloor*0.55,0.0,0.55)*(1.0-0.85*rkM.x)*(1.0-0.45*rkM.z));
      /* WHAT THE LOST WATER LEFT (3.44). Rain that falls in a closed dry basin leaves by the air alone, and its salt stays: a white
         pan on the lowest floor, ringed by tan and grey silt, with white threads up the last channels that fed it. */
      if(gLand.r>0.02){
        float pn0=0.6*vnoise3(mdc*210.0+17.0)+0.4*vnoise3(mdc*720.0+59.0), sPan=smoothstep(0.50,0.58,gLand.r*0.95+(pn0-0.5)*0.9), sRing=smoothstep(0.30,0.50,gLand.r*0.95+(pn0-0.5)*0.9);
        float flatP=(1.0-smoothstep(0.05,0.18,rugT))*(1.0-0.6*rkM.x), sThr=abs(vnoise3(mdc*430.0+vnoise3(mdc*60.0+9.0)*1.3)-0.5), th2=(1.0-smoothstep(0.012,0.030+0.010*gPxKm,sThr))*smoothstep(0.10,0.45,gLand.r)*smoothstep(4.0,1.5,gPxKm);
        col=mix(col, vec3(0.610,0.560,0.470), sRing*desert*flatP*0.60); col=mix(col, vec3(0.905,0.895,0.870)*(0.94+0.10*vnoise3(mdc*900.0)), max(sPan,th2*0.75)*desert*flatP*0.88);
        gRkS=max(gRkS,max(sPan,th2*0.7)*desert*flatP*0.95);
      }
      /* GRAVEL AT THE MOUNTAIN'S FOOT (3.44). A flood that leaves a dry range spreads its load in a fan, fan runs into fan, and a pale
         apron lies between the dark rock and the basin floor, with the last floods' beds paler still, parting and meeting down it. */
      float fanA=gMac-zp<-30.0?0.0:desert*(1.0-0.85*erg)*smoothstep(0.020,0.065,rugT)*(1.0-smoothstep(0.13,0.26,rugT))*(1.0-smoothstep(0.10,0.22,rugC))*(1.0-smoothstep(2600.0,3800.0,zp));
      if(fanA>0.01) fanA*=smoothstep(25.0,170.0,gMac-zp+(vnoise3(mdc*150.0+41.0)-0.5)*110.0);
      if(fanA>0.01){
        float fb0=vnoise3(mdc*85.0+3.0), fb1=abs(vnoise3(mdc*340.0+vec3(fb0*2.6))-0.5), fb2=abs(vnoise3(mdc*920.0+vec3(fb0*4.0,7.0,1.0))-0.5), fbA=0.03*gPxKm;
        float fbW=max((1.0-smoothstep(0.03,0.09+fbA,fb1))*smoothstep(7.0,2.5,gPxKm), 0.7*(1.0-smoothstep(0.03,0.10+2.0*fbA,fb2))*smoothstep(2.6,0.9,gPxKm));
        col=mix(col, mix(col,vec3(0.665,0.590,0.475),0.75)*(0.95+0.10*vnoise3(mdc*2400.0)), fanA*0.50);
        col=mix(col, vec3(0.760,0.700,0.590), fanA*fbW*0.42);
      }
      gRust=iron*smoothstep(0.0,0.32,desert)*(1.0-(1.0-0.86*ergNow)*smoothstep(0.14,0.65,rugT))*(1.0-smoothstep(900.0,2000.0,zp))
           *(1.0-0.92*smoothstep(0.25,0.76,gLand.r));
      if(gRust>0.0) gRust*=0.71+0.29*smoothstep(0.28,0.70,seamFbm(mdc,26.0,29.0));
      col=mix(col, ergCol, erg*0.90);
      col=mix(col, hamCol, clamp(ham*0.58,0.0,0.58));
    }
    /* Trunk-river corridors: the broad valley ribbon, darker and greener where
       the land is at all wet, dark drainage tracery (wadis) where it is arid.
       This is what makes the Ob or a Cretaceous trunk river read from orbit. */
    float wetp=moistw;
    vec3 corridorWet=mix(col, mix(vec3(0.560,0.520,0.450),vec3(0.318,0.416,0.282),uVeg), 0.5);   // no green before there was any (3.23)
    vec3 corridorDry=col*0.90;
    col=mix(col, mix(corridorDry,corridorWet,wetp), clamp(trunk*0.72,0.0,0.62));
    float core=clamp((0.30-h)/0.30,0.0,1.0)*clamp((w-0.45)*2.2,0.0,1.0);
    vec3 coreCol=mix(vec3(0.722,0.608,0.400), vec3(0.706,0.502,0.353),
                     smoothstep(0.38,0.68,lith));
    coreCol*=1.0+(fine*0.13+fine2*0.08+duri*0.09);
    col=mix(col, coreCol, core*0.5*(1.0-0.75*bareG));
    /* (The bare-rock band used to live here, as clamp((zp-1700)/1500) -- one
       absolute altitude for the whole planet, ramped over 1.5 km. It moved
       below the ELA solve and became a TREELINE, because 1,700 m means alpine
       desert in Norway and cloud forest in Ecuador. See ALPINE ZONATION. */
    /* Mountain glaciers from an equilibrium-line altitude, not a bare snowline.
       Temperature alone does not glaciate a range: a glacier needs snow to
       accumulate, so a cold DRY massif can stand ice-free while a warmer wet
       one is buried — which is why the dry Andes and Tibet carry an ELA above
       5 km while wet maritime ranges at higher latitude carry one near 1.5 km.
       Solve for the height at which the lapse-corrected temperature hits the
       melting threshold, and let that threshold slide with how wet it is.
       (The aridity term is named "arid" not "dry": "dry" is the tan land
       colour three lines up, and reusing that name silently breaks the
       whole shader.) */
    float T0=T0sl+mee;                     // the mass-elevation effect raises every line keyed to T0
    /* THE MOISTURE THAT REACHES A CREST (3.16). Orographic rain peaks on the
       windward slope below a crest, and a 26 km rain grid books it there; the
       crest itself still takes much of it as snow -- the monsoon feeds the
       Himalayan crest's glaciers and the rain shadow begins BEHIND it. Read at
       its own texel the crest sat on the dry side of that step (0.05 against
       0.4 on the slope below) and the continuous snow line the Himalaya shows
       from orbit was a scatter of specks. On high ground the glacier line and
       the snowfall take the wettest rain within ~50 km at 0.8 weight; the
       treeline and the vegetation keep their own texel's. */
    float RfE=Rf;
    if(zp>1800.0){
      float cl=sqrt(max(1.0-s2,0.04));
      vec2 oE=vec2(0.45/360.0/cl, 0.0), oN=vec2(0.0, 0.45/180.0);
      float r1=mix(texture2D(rainA,wA(uv+oE)).r, texture2D(rainB,wB(uv+oE)).r, mixf);
      float r2=mix(texture2D(rainA,wA(uv-oE)).r, texture2D(rainB,wB(uv-oE)).r, mixf);
      float r3=mix(texture2D(rainA,wA(uv+oN)).r, texture2D(rainB,wB(uv+oN)).r, mixf);
      float r4=mix(texture2D(rainA,wA(uv-oN)).r, texture2D(rainB,wB(uv-oN)).r, mixf);
      RfE=max(Rf, 0.8*RF_MAX*max(max(r1,r2),max(r3,r4))*smoothstep(1800.0,2600.0,zp));
    }
    float arid=1.0-clamp(RfE/0.85,0.0,1.0);
    /* The -5.0 is calibrated, not chosen. At +1.0 this put the wet mid-latitude
       ELA near 1,700 m -- the Alps glaciate from 1,700 m in this model and from
       about 2,900 in the world -- and the app carried seven times the mountain
       ice that exists. At -5.0 the same line lands at 2,720 m, mountain glacier
       covers 0.6% of land against a real 0.5%, and perennial snow covers 2.4%.
       Three independent checks off one constant. See build/ice_audit.py. */
    float Tela=-5.0-7.0*arid;
    /* Era gate, applied as a FLOOR ON THE ELA rather than as a polar override.
       The old code kept ice-free eras ice-free by swapping in a temperature-only
       cover inside the polar cap -- which is precisely the hard-edged white disc
       this round removed. But the gate itself was doing real work: the lapse
       model puts a hothouse pole several degrees below freezing, so without it a
       declared ice-free world grows a polar snowfield anyway.

       Encode it physically instead. A polar CAP forms because it is cold at sea
       level; a MOUNTAIN glacier forms because of altitude. So in an era that
       carried no continental ice, hold the equilibrium line up off the lowlands
       and let only genuine high ground glaciate. Smooth, global, latitude-blind
       -- no ring, no disc, and Antarctic-style caps still form in an icehouse. */
    float eraIce=smoothstep(-29.0,-14.0,uIceT);
    /* SUB-GRID ELA VARIABILITY, and it is a fix for a visible artefact rather
       than decoration. arid comes off the rainfall field, which is 1536x768 --
       26 km a texel, 2.7x coarser than elevation -- and it swings Tela by 7 C,
       which is 1,207 m of equilibrium line, against a snow ramp only 400 m
       wide. So one rainfall texel can move the snowline three times the width
       of the band that draws it. Magnified bilinearly and then thresholded,
       that traces the texel quads: the hard polygonal edges on ice margins and
       shallow water that the screenshots show.

       The honest correction is that an ELA genuinely varies below 26 km --
       aspect, shading, wind loading and avalanche feed all move it by a couple
       of hundred metres, and none of them is in a rainfall grid. So give it
       that variability at the scale the grid is missing. The tongue term below
       cannot do this job: at sdir*22 its cell is ~290 km, an order of magnitude too
       coarse to break up a 26 km quad, which is why the polygons survived it.
       One vnoise3 tap, not fbm3 -- five octaves buy nothing at this scale and
       the per-pixel budget is real. */
    float elaSub=(vnoise3(sdir*160.0+41.0)-0.5)*230.0;
    float shI=uIceNow>0.0?iceShift(uv):0.0;
    float ela=clamp((T0-Tela)/0.0058+elaSub, mix(1500.0,300.0,eraIce), 6200.0)+shI;
    // Ice flows below the ELA down valleys, so the margin is ragged, not a
    // clean contour; nudge it with noise and let it reach a little lower.
    /* The glacier line is driven by the ELA everywhere, poles included. It used
       to be REPLACED inside the polar cap by a smooth temperature-only cover,
       because the smeared polar elevation painted (zp-ela) as a white starburst.
       That substitution was itself a hard-edged white disc with a halo at the
       blend ring -- exactly the artefact the user was seeing under polar ice.
       The elevation is filtered properly now, so the ordinary ELA solve behaves
       at the pole and the special case is gone: polar ice is real ice, on real
       ground, shading like the rest of the map. */
    /* PEAKS THE GRID CANNOT SEE (3.16). A 10 km cell of the Himalayan crest
       reads 5,000-5,800 m while its peaks stand at 7,000-8,800: the cell is
       partly above the glacier line even when its mean is not. So on rugged
       high ground the ramp widens by the unresolved relief (sigS, a standard
       deviation, from rug), about the same centre -- rugged ranges carry ice
       and snow on their peaks, a smooth plateau at the same mean height does
       not, which is the pattern from orbit. The spread is sized by how far the
       point stands above its massif (zp - gMac) and by its ruggedness: ~1 km on
       the Himalayan crest, where 10 km cells run from 4.5 km valleys to 7.5 km
       peaks, ~0.8 in the Karakoram, under 0.2 on the plateau interior.
       ?peak=0 restores the plain ramp. */
    float sigS=uPeakK*min(0.55*max(zp-gMac,0.0)+300.0*rug, 1000.0)*smoothstep(1500.0,3200.0,zp)*(1.0-0.75*gCv);   // carved ground has its peaks (3.38)
    /* NO PLATEAU STANDS ABOVE 5 KM ON AVERAGE (3.23): crust that thick flows.
       The source grid puts the young Tibet's whole surface at 6-7.8 km from 35
       to 10 Ma, above any snow line, and the plateau froze over solid. The
       massif's excess over 5 km is taken off before the snow is asked about; a
       peak still stands above its own massif and keeps its ice. */
    float zg=zp-max(gMac-5000.0,0.0);
    /* ICE LIES WHERE THE GROUND LETS IT (3.38). Snow and ice were drawn by height
       alone, so every ridge was white and every valley dark: a fern over the whole
       range. In a real one the ice fills the hollows and the valley floors, runs
       down them below its own line as tongues one to three km wide, and steep
       walls stand bare between. cvT is the height over the ground around (m), cvS2
       the slope, cvH the height over the nearest valley floor; far off, where no
       carving is drawn, the pixel takes the share of it that is ice. */
    float cvT=cvS(gCv2.g,500.0), cvS2=gCv2.b*gCv2.b, cvH=gCv1.b*gCv1.b*600.0;
    float zA=zg-0.75*gCv*cvT;                                   // the ground around here
    float over=(zA-ela+0.8*sigS)/(380.0+1.6*sigS);              // above 0 it gathers ice, below it loses it
    gIceOv=zA-ela+shI; gWall=gCv*smoothstep(0.16,0.42,cvS2);
    float cirq=clamp((zg+gCv*150.0-ela)/420.0,0.0,1.0)*smoothstep(30.0,-60.0,cvT)*(1.0-smoothstep(0.10,0.30,cvS2));
    float wall=smoothstep(0.16,0.42,cvS2+0.05*smoothstep(0.0,160.0,cvT));
    float glacC=clamp(max(smoothstep(-0.05,0.75,over)*(1.0-0.80*wall*(1.0-0.5*smoothstep(1.0,2.6,over))), 0.85*cirq),0.0,1.0);
    float fall=clamp((ela-zA)/900.0,0.0,1.0);                   // how far below its line a tongue has come
    float tng=smoothstep(mix(150.0,25.0,fall),mix(60.0,8.0,fall),cvH)*smoothstep(1.4,2.2,gCv2.r*6.5)
             *smoothstep(0.75,0.35,fall)*smoothstep(-0.2,0.5,(gMac+1.3*max(zp-gMac,0.0)+420.0-ela)/600.0);
    glacC=max(glacC,tng);
    /* A broad accumulation basin can feed a tongue far below its own line.
       Test the basin before incision, then fill back only the trough (3.57). */
    float feed=max(smoothstep(350.0,550.0,-shI),smoothstep(2950.0,4300.0,gMac)*(1.0-uIceNow));
    feed*=gCv*(1.0-uSnowball)*(1.0-smoothstep(0.38,0.9,gPxKm));
    float stream=0.0, glTrunk=0.0, glCore=0.0;
    float head=zg-gEroH-ela;
    feed*=smoothstep(-1350.0,-650.0,head);
    if(feed>0.0){
      float basin=smoothstep(-70.0,390.0,head);
      float cut=smoothstep(260.0,620.0,-gEroH-1.3*cvT);
      glTrunk=(1.0-smoothstep(0.90,2.65,gCv1.r*16.0))*(1.0-smoothstep(160.0,420.0,cvH));
      /* Smaller tributaries occupy a single cell. Let them spread over
         the adjacent floor, stopping at the walls (3.57). */
      if(gPxKm<0.35){
        vec2 p=vec2(fract(uv.x-uCarveWin.x+0.25)-0.25,uv.y-uCarveWin.y)/uCarveWin.zw;
        p.y=(clamp(p.y,0.002,0.998)+2.0)*0.25;
        vec2 stepUV=vec2(0.36/(40030.0*max(0.1,cos(radians(lat)))),0.09/20015.0)/uCarveWin.zw;
        float q=gCv2.r*6.5;
        for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
          if(x!=0 || y!=0) q=max(q,texture2D(uAtlas,p+vec2(x,y)*stepUV).r*6.5-0.12);
        }
        float branch=smoothstep(0.32,1.28,q)*(1.0-smoothstep(50.0,230.0,cvT));
        glCore=smoothstep(0.50,1.33,gCv2.r*6.5)*(1.0-smoothstep(0.085,0.17,gPxKm));
        glTrunk=max(glTrunk,branch*(1.0-smoothstep(0.16,0.35,gPxKm)));
      }
      float bed=max(glTrunk,cut*(1.0-smoothstep(0.20,0.52,cvS2)));
      stream=bed*smoothstep(-2100.0,-1350.0,zg-ela);
      glacC=max(glacC,feed*max(stream,basin*(1.0-0.78*smoothstep(0.40,0.72,cvS2))));
    }
    float glac=mix(clamp(over+0.08,0.0,1.0), glacC, gCv);
    /* Perennial snow sits BELOW the glacier line. A glacier needs enough snow
       to survive the summer and then keep piling until it flows; snow only
       needs to survive the summer, which it manages a few hundred metres
       lower on a shaded slope or in a hollow. Drawing only the glacier left
       ranges bare to their summits -- the Himalaya read as rock with a white
       cap the size of the cap alone. This is the band that makes a mountain
       range look like a mountain range from orbit.

       It still has to answer to snowfall: an arid massif can stand above its
       own freezing level and stay brown, which is why the Atacama's 6 km
       volcanoes are bare while wetter peaks a thousand metres lower are white
       all year.

       The drop below the ELA is kept modest -- a few hundred metres, not the
       kilometre it would take to make every range dramatic. This ELA already
       runs low in the wet tropics (it puts the line near 4.3 km at the equator
       where the real one is closer to 5), and widening the snow band on top of
       that would hang snow on Andean peaks that are bare all year. */
    float snowline=ela-260.0;
    /* THE RAMP IN MILLIMETRES (3.16). On the model's scale -- which the rain
       anchor's quantile mapping pins to observation -- 0.04 is ~300 mm and
       0.42 ~1,500, so a range needed 1.5 m of precipitation before its snow
       showed in full; the ELA above already charges dryness. 0.015-0.22 is
       ~130 mm to ~1,000: the Atacama's volcanoes (<50 mm) stay at the floor,
       a 500 mm crest shows most of its snow. */
    float snowfall=clamp(0.30+0.70*smoothstep(0.015,0.22,RfE),0.0,1.0);
    /* ...BUT ABOVE THE LINE THAT GATE HAS ALREADY BEEN PASSED. The ELA is where
       accumulation balances ablation, and it already carries the climate --
       scaling snow by CURRENT rainfall on top of it counts the same aridity
       twice. Where Rf is 0 the floor pins snowfall at 0.30, so no crest
       anywhere can be more than thirty per cent snow however far above its
       snowline it stands. Probed at the Everest framing: the crest reaches
       zp 5834 against a snowline of 5140, clears it by 694 m, scores a full
       1.0 on the height term -- and is then multiplied down to 0.30. That is
       why our Himalaya rendered DARKER than the Tibetan plateau below it.
       Faded in over a kilometre of excess height, so an arid massif sitting
       near its own line still comes out brown; the Atacama's six-kilometre
       volcanoes are the control and they stay bare. */
    snowfall=mix(snowfall,1.0,clamp((zg+sigS-snowline)/1100.0,0.0,1.0)*0.80);   // the peaks' excess, sigS below
    // Same story as the glacier above: the polar temperature-only substitution
    // that used to sit here was a disc, so it is gone. Snow is the ELA band
    // everywhere, and the filtered elevation keeps it clean at the pole.
    float snow=clamp((zg-snowline+sigS)/(400.0+2.0*sigS),0.0,1.0)*snowfall;
    snow*=mix(1.0, (1.0-0.75*wall)*(1.0-0.45*smoothstep(0.0,120.0,cvT)), gCv);
    gDbgV=vec4(snow, sigS/1000.0, mee/6.0, arid);
    snow=max(snow,glac);
    /* The snowfield edge takes the same multi-scale fraying as the ice-sheet
       margin: a snowline is a fractal boundary of aspect, wind and shade, not
       a smooth contour -- the smooth version is the soft white wash that
       smothered the arctic in the wide views. Zero-mean, edge-confined. */
    float snEdge=snow*(1.0-snow)*4.0;
    snow=clamp(snow+((fbm3(sdir*90.0+7.0)-0.5)*0.55+(vnoise3(sdir*260.0+3.0)-0.5)*0.35)*snEdge*(1.0-0.6*gCv),0.0,1.0);
    /* ALPINE ZONATION (G7). The references show every major range as three
       narrow bands that follow the ridge: white, then bare grey rock, then dark
       conifer, then ordinary forest. Ours had a single grey ramp keyed to an
       ABSOLUTE altitude, so the same 1,700 m line ran through the Andes and
       through Scandinavia and every range read as one broad brown smear.

       A treeline is not an altitude, it is an ISOTHERM -- trees stop where the
       growing season stops warming -- which is the same physics the ELA above
       already solves, with a different threshold. So it is derived the same
       way, off T0 and the same 5.8 C/km lapse.

       The threshold itself moves with latitude, and it has to: treeline sits at
       roughly +3.5 C mean-annual at the equator but BELOW freezing in the Alps,
       because a seasonal climate can grow a tree through a warm summer that a
       cold annual mean hides. s2 (sin^2 lat) is the seasonality proxy already
       in T0 above. Calibrated against real treelines: ~3,900 m in the equatorial
       Andes, ~2,000 m in the Alps, a few hundred metres in Lapland. */
    float Ttree=3.5-7.0*s2;
    float tline=(T0-Ttree)/0.0058;
    /* Dry ranges push it DOWN (no moisture to grow trees at altitude), and
       aspect, wind and avalanche move it a couple of hundred metres at a scale
       no field here resolves -- the same argument, and the same remedy, as the
       ELA's elaSub above. Without this the band is a drawn contour line. */
    /* ARIDITY DOMINATES THE DRY RANGES, and 300 m of depression was nowhere
       near enough. A treeline is only an isotherm where there is water to grow
       a tree; in a hyperarid cordillera there is no forest at ANY altitude, and
       the range reads as bare rock and salt from orbit however warm its lower
       slopes are. Measured at 32 S: the temperature treeline lands at ~2,960 m
       against an Andean median of 2,731, so the model drew most of the visible
       cordillera as arid scrub -- 11.9% of the strip's pixels changed and its
       contrast did not move at all (34.0 -> 34.1), i.e. still the brown smear
       this whole gap is about. Against the Himalaya's 43.5 -> 46.0, that is the
       tell: the band never reached the ground there. */
    float tlNoise=(vnoise3(sdir*150.0+19.0)-0.5)*260.0+(fbm3(sdir*34.0+61.0)-0.5)*220.0;
    float tlineT=clamp(tline+tlNoise, 350.0, 5200.0);   // the cold treeline alone (see alp below)
    tline-=(1.0-clamp(Rf*2.4,0.0,1.0))*1350.0;
    tline+=tlNoise;
    /* Clamp AFTER the aridity term, not before. Clamping first and subtracting
       second drives the line NEGATIVE wherever the ground is both cold and dry,
       and central Siberia is both: the treeline floored at 600 m, lost 1,190 m
       to aridity, and every pixel from the Yenisei to the Pacific came out
       above its own treeline. The render showed the taiga replaced by bare tan.
       Order of operations, caught only because the frame was shot. */
    tline=clamp(tline, 350.0, 5200.0);
    /* SUBALPINE CONIFER: a dark, blue-green belt in the few hundred metres
       below the treeline, and the reason a range reads as forested rather than
       as a green wash running into grey. Gated on moisture so an arid massif
       does not grow a forest it has no water for. */
    float sub=clamp((zp-(tline-1100.0))/700.0,0.0,1.0)
             *(1.0-clamp((zp-tline)/240.0,0.0,1.0));
    col=mix(col, vec3(0.161,0.231,0.169)*(1.0+(fine*0.22+fine2*0.13)),
            sub*0.72*clamp(moistw*2.2,0.0,1.0));
    /* BARE ROCK from the treeline to the snow. Narrow ramp (300 m, against the
       old 1,500) so the band has an edge to read. */
    float zpA=zp-0.65*gCv*cvT;                    // by the height of the country, or every ridge turns pale (3.38)
    float alp=clamp((zpA-tline)/300.0,0.0,1.0);
    /* Bare rock needs BROKEN GROUND, not merely height. Above a treeline a flat
       surface is tundra, steppe or till plain, and it is vegetated -- what
       strips ground to stone is relief. The exception is genuinely high ground,
       where a plateau is bare however smooth it is, which is why Tibet has to
       survive this gate and the Siberian plateau must not. */
    /* ...AND ABOVE A TREELINE THAT DROUGHT LOWERED, IT NEEDS A RANGE (the
       colour round). The aridity term above was calibrated on a cordillera --
       the dry Andes at 32 S, bare rock and salt from 1.6 km -- but it lowers
       the line wherever the rain is thin, and on a dry plain it reaches the
       350 m floor: the Alberta prairie at 600 m stood "above the treeline",
       and every escarpment, coulee and codec block on it drew as alpine scree
       in pale rectangles. Past a cold treeline a hill is alpine; past a dry
       one only a mountain range is -- a dry plain with a scarp on it is
       steppe, and the biome colour already says so. So the band between the
       two lines asks for a range's relief, and the cold line keeps its own. */
    float alpT=clamp((zpA-tlineT)/300.0,0.0,1.0);
    alp=max(alpT*max(smoothstep(0.08,0.40,rugT), smoothstep(3200.0,4200.0,zp)),
            alp*max(smoothstep(0.22,0.66,rugT), smoothstep(3200.0,4200.0,zp)));
    /* Bare rock is not one grey. The reference shows pale scree and snow-dusted
       benches against near-black shadowed cliffs, and it is that SPREAD, not the
       average tone, that makes a range read from orbit. The old band was a flat
       wash whose colour happened to sit almost exactly where this one's mean
       does -- which is why moving the treeline changed the picture by 3% of
       pixels and nothing else. Ruggedness picks between the two: broken ground
       is cliff and shadow, smooth high ground is scree, till and bench. */
    vec3 scree=vec3(0.596,0.567,0.532);
    vec3 cliff=vec3(0.427,0.400,0.376);
    vec3 alpRock=mix(scree, cliff, smoothstep(0.14,0.66,rugT));
    alpRock*=1.0-smoothstep(0.0,2200.0,zp-tline)*0.10;
    alpRock*=1.0+(fine*0.22+fine2*0.15+duri*0.12);
    /* KEEP THE GEOLOGY'S HUE. A neutral grey turned the Tibetan Plateau grey,
       and Tibet is not grey -- it is warm tan, because the rock under it is.
       The bands above give bare ground its BRIGHTNESS structure (scree pale,
       cliff dark); the colour still has to come from the lithology and province
       fields that already coloured this pixel, or every range on the planet
       ends up the same stone. Divide out the local luminance to get its hue,
       then tint the rock with it. */
    vec3 hue=col/max(dot(col, vec3(0.299,0.587,0.114)),0.04);
    alpRock*=mix(vec3(1.0), hue, 0.55);
    col=mix(col, alpRock, alp*0.82);
    gAlp=alp;
    /* BIOME CHROMA: TWO QUANTITIES, ONE KNOB, AND THE KNOB WAS THE WRONG TOOL.
       Iteration 81 measured band-passed chroma VARIATION at 1.9x Blue Marble's
       and compressed toward each pixel's luminance to close it. Measuring the
       other half showed why that was a trade and not a fix: the biome-to-biome
       chroma SPREAD -- Sahara -31.1 against Congo +3.7 in the reference, a range
       of 34.8 -- is only 23.4 in ours, already 0.67x the real Earth's. Our
       deserts are not warm enough and our forests not green enough RELATIVE TO
       EACH OTHER, while colour wanders too much within each. A global scalar
       moves both together: keep 0.80 took the variation from 1.90x to 1.57x of
       reference and the separation from 0.67x to 0.54x. Roughly a wash by the
       numbers and a loss on the thing anyone actually sees, which is whether a
       desert reads as a desert.
       Reverted. The real fix is two-part and belongs in the palette itself:
       widen the spread BETWEEN biome stops, narrow the drift WITHIN each. */
    col=mix(col, vec3(0.785,0.812,0.838), snow*0.72);
    /* A tongue below its line has lost its snow: grey-blue ice with dark stripes of
       rubble along it, buried in rubble at the snout. */
    float old=gCv*smoothstep(0.05,-0.55,over)*(1.0-cirq);
    vec3 glC=mix(vec3(0.812,0.838,0.862), vec3(0.600,0.655,0.690), old);
    glC=mix(glC, vec3(0.430,0.415,0.395), old*(0.60*smoothstep(0.52,0.70,vnoise3(sdir*2600.0))+0.55*smoothstep(0.55,1.0,fall/0.6)));
    /* The bed's shadow dies under thick firn. Keep old ice in the trough (3.57). */
    if(feed>0.0){
      float run=stream*max(glTrunk,1.0-smoothstep(-250.0,240.0,zg-ela));
      float line=0.0;
      if(run>0.0 && gPxKm<0.25) line=sin(150.0*gCv1.r)*(1.0-smoothstep(0.11,0.25,gPxKm))*(1.0-smoothstep(1.0,2.6,gCv1.r*16.0));
      vec3 oldC=vec3(0.45,0.47,0.49)+0.085*line+0.25*glCore;
      glC=mix(glC,oldC,feed*run);
      gIceCol=vec4(mix(vec3(0.94,0.95,0.97),oldC,run),feed*glac);
    }
    col=mix(col, glC, glac);
    gSnowC=max(snow*0.82, glac);
  }

  // ice: a continuous ramp so sheets advance and retreat instead of popping
  float lobe=(fbm3(sdir*9.0)-0.5)*3.4;
  float packn=fbm3(sdir*16.0+31.7);
  /* Ice, in one place, for land and sea.

     Two things were wrong here and both showed up as the same symptom -- ice
     that looked splotchy, with bare low ground next to white mountains.

     First, an accumulation term swung the threshold with local rainfall. The
     reasoning was sound (a polar desert glaciates reluctantly) but polar
     rainfall in these fields is tiny AND noisy, so instead of separating dry
     interiors from wet margins it jittered the threshold a couple of degrees
     between neighbouring cells and shattered the sheet. Removed.

     Second, the lobe noise was added to the temperature EVERYWHERE. At +-1.7 C
     against a 4.5 C ramp it was wide enough to punch holes clean through
     ground that should be solid, and it bit hardest exactly where the margin
     was thinnest -- low ground near the pole, which sits just inside the
     threshold, while the mountains beside it sit far inside and stayed white.
     Now the noise is scaled by how CLOSE a cell is to its own threshold, so it
     frays the edge and leaves the interior alone. */
  float dT=uIceT-T;
  float iceM=max(uIceMap.x,uIceMap.y);
  float iceL=iceM>0.5 ? iceAt(wA(uv),wB(uv),1.0,mixf) : dT;
  /* High ground just past a margin holds ice longer than the valley beside it. */
  if(iceM>0.5) dT=iceL+clamp((zp-gMac)*0.0030,-1.4,1.4)*(1.0-smoothstep(2.0,5.0,abs(iceL)))*smoothstep(-4.0,-1.0,iceL)*(1.0-gCv)*(1.0-uIceNow);
  float nearL=exp(-(dT*dT)/(2.0*3.2*3.2));
  float landIce=0.0;
  gBareC=col;                  // the ground before any ice, for the snowball's dry valleys
  /* How much FLOATING ice covers this pixel. Needed further down, where the
     sea-floor relief is shaded: pack ice is a raft, and what you see from
     above is its own surface, not the bathymetry five kilometres beneath it. */
  float floatIce=0.0;
  float sa_g=0.0;              // how much of the sea here is under ice of either kind
  if(z>=wl){
    /* CONTINENTAL ICE, REDRAWN (fidelity round, 2026-07-31). The old margin
       was one 7-degree lobe noise on a SIX-DEGREE-C linear ramp painted flat
       white: an amorphous blob with a smeared edge and a featureless
       interior -- the "diffuse white sheet" in the user's screenshots.

       What changes is PRESENTATION ONLY. The mask's zero crossing is the same
       dT + lobe*nearL iso-line the audit calibrated, the added edge octaves
       are zero-mean and confined to the margin band by nearL, and the outlet
       term follows the real drainage field (an ice sheet's margin is not a
       level set of temperature -- outlet glaciers drain it down the valleys,
       which is why real margins finger). ice_audit.py verifies the area
       budget still holds.

       - three edge scales instead of one: great lobes (the old *9), margin
         fingering at ~34, fjord-scale fraying at ~110;
       - outlet tongues: the drainage channels pull the margin outward and the
         inter-channel divides hold it back, roughly zero-mean by subtracting
         the field's working mean;
       - a CRISP margin: smoothstep over ~0.9 C instead of a 6 C linear ramp
         -- same iso-line, one-seventh the smear;
       - an ablation zone: the outer band of a real sheet is old grey-blue
         ice, darker and wetter than the dry interior, with melt speckle;
       - bed relief ghosts through where the sheet is THIN (near the margin),
         and the interior keeps a whisper of the hillshade instead of erasing
         it -- a sheet is a surface, not a sticker. */
    /* OUTLET GLACIERS (3.38). Within some 50 km of its edge a sheet is thinner than
       its own valleys are deep: ice runs on down their floors toward the sea and
       the ridges between stand clear of it. So near the margin the carved ground
       decides. Today's outline is surveyed and takes little noise besides. */
    float rFr=1.0-0.80*uIceNow;
    float outlet=0.0, flowKm=0.0;
    float iceIm = dT + (lobe*nearL
                + (fbm3(sdir*34.0+11.0)-0.5)*2.6*nearL
                + (fbm3(sdir*110.0+47.0)-0.5)*1.5*nearL)*rFr;
    float front=mix(iceIm,dT,uIceNow);    // account for the wandering ancient margin (3.57)
    if(iceM>0.5){
      float nr=exp(-(dT*dT)/(2.0*1.5*1.5)), rel=smoothstep(8.0,70.0,abs(cvS(gCv2.g,500.0)));
      float hd=gCv1.b*gCv1.b*600.0;
      iceIm+=(fbm3(sdir*420.0+3.0)-0.5)*0.9*nr*(1.0-0.7*gCv*rel)
            +gCv*rel*nr*mix(1.0,0.35,uIceNow)*(1.5*smoothstep(150.0,20.0,hd)-1.5*smoothstep(-20.0,170.0,cvS(gCv2.g,500.0)));
      /* Let the trough carry ice even where its floor flattens. The small
         coastal valleys share the distance field used by fjords (3.57). */
      float detail=gCv*(1.0-uSnowball)*(1.0-smoothstep(0.45,1.1,gPxKm));
      if(detail>0.0 && abs(front)<1.60){
        float tp=cvS(gCv2.g,500.0), dist=gCv1.r*16.0;
        float mainBed=(1.0-smoothstep(1.2,3.1,dist))*(1.0-smoothstep(120.0,330.0,hd));
        float arm=(0.5-gCvS)*8.0;
        float lowBed=1.0-smoothstep(400.0,580.0,zp);
        float side=smoothstep(-0.88,1.32,arm)*lowBed;
        float trough=max(mainBed,side)*(1.0-smoothstep(12.0,105.0,tp));
        float cut=smoothstep(70.0,350.0,-gEroH-tp)*(1.0-smoothstep(0.13,0.38,gCv2.b*gCv2.b));
        float rim=detail*(1.0-smoothstep(0.18,1.60,abs(front)));
        float incised=smoothstep(4.0,85.0,-gEroH-0.7*tp);
        trough*=mix(incised,1.0,uIceNow*max(mainBed,side*smoothstep(0.5,1.7,arm))*0.68);
        outlet=rim*max(trough,0.68*cut);
        /* Cold low caps leave more of the divides exposed (3.57). */
        float lowCap=uIceNow*(1.0-smoothstep(-2.0,5.0,T0sl))*(1.0-smoothstep(460.0,1000.0,zp-gEroH));
        float divide=smoothstep(15.0,mix(190.0,100.0,lowCap),gEroH+tp);
        divide*=(0.51+0.20*lowCap)*(1.0-(0.72-0.50*lowCap)*smoothstep(0.15,0.65,front));
        iceIm+=mix(0.56,1.04,uIceNow)*outlet-rim*divide;
        flowKm=min(2.6-arm,dist);
      }
    }
    /* A SHEET NEEDS A COLD WORLD UNDER IT, not only a high floor (3.23). The
       thermal test alone froze the whole Tibetan plateau solid at 20 Ma, on
       altitude, at 33 N under a warm sea-level climate; the oldest evidence of
       extensive ice there is under a million years old. Where the air at sea
       level is mild the high ground carries valley glaciers and snow, which the
       alpine block already draws, and no sheet. */
    iceIm-=9.0*smoothstep(5.0,11.0,T0sl)*(1.0-uSnowball)*(1.0-iceM);
    float edW=mix(0.45, max(0.10,0.012*gPxKm), iceM);       // a sheet ends within a few km (3.38)
    landIce=smoothstep(-edW,edW,iceIm);
    vec4 alpine=gIceCol;
    if(landIce>0.001){
      vec3 mdi=matDir(sdir);
      // how deep into the sheet this pixel sits: 0 at the margin, 1 well inside
      float iceDeep=smoothstep(0.35,2.6,iceIm);
      gIceDeep=iceDeep;
      /* WHAT A SHEET LOOKS LIKE (3.28). It was one white. The outer band has lost
         its snow: old blue-grey ice, streaked with the dirt it carries and
         pocked with melt ponds where the summer is mild. Above the snow line
         the surface is fresh snow over firn, brightest on the domes, with broad
         swells of tone where the wind packs or strips it and patches of bare
         blue ice down-wind of rock. Kept under full white, so the relief and
         the light still have room above it. */
      /* REDRAWN AT ITS OWN SCALE (3.38). From orbit the inside of a sheet is one
         smooth white with the faintest swells; all that happens is at its rim. A
         belt that has lost its snow follows the edge, narrow where the air is cold
         and a hundred km wide where the summer is mild: bare grey ice, a darker
         band of old dust, blue ponds, and stripes that run with the flow, out to
         the edge. The stripes are a noise smeared along the slope of the map. */
      float Ts=T0sl-0.0058*max(zp,900.0*iceDeep);
      float abW=mix(0.15, 1.35, smoothstep(-24.0,-6.0,Ts))*(0.35+1.3*vnoise3(mdi*17.0+41.0));
      float ab=1.0-smoothstep(0.45*abW, 1.25*abW, iceIm+(1.1*(fbm3(mdi*70.0+17.0)-0.5)+0.7*(fbm3(mdi*260.0+27.0)-0.5))*abW)*(1.0-smoothstep(-150.0,350.0,gIceOv)*(1.0-smoothstep(2.0,5.0,iceIm)));
      float strp=0.0, sN=1.0-smoothstep(3.0,8.0,gPxKm);
      if(iceM>0.5 && iceIm<7.0 && sN>0.01){
        float cE=max(cos((uv.y-0.5)*PI),0.05), h=0.0016;
        vec2 fg=vec2(iceAt(wA(uv+vec2(h/cE,0.0)),wB(uv+vec2(h/cE,0.0)),1.0,mixf)-iceAt(wA(uv-vec2(h/cE,0.0)),wB(uv-vec2(h/cE,0.0)),1.0,mixf),
                     iceAt(wA(uv+vec2(0.0,2.0*h)),wB(uv+vec2(0.0,2.0*h)),1.0,mixf)-iceAt(wA(uv-vec2(0.0,2.0*h)),wB(uv-vec2(0.0,2.0*h)),1.0,mixf));
        float gl=length(fg); fg/=max(gl,1e-3);
        fg=normalize(fg+0.9*(vec2(vnoise3(sdir*60.0+5.0),vnoise3(sdir*60.0+15.0))-0.5));
        for(int i=-3;i<=3;i++){
          vec2 q=uv+fg*vec2(1.0/cE,2.0)*float(i)*0.00022;
          vec3 qd=dirFromUv(q); strp+=vnoise3(qd*1150.0)*0.65+vnoise3(qd*2700.0+9.0)*0.35;
        }
        strp=clamp((strp/7.0-0.5)*5.0,-1.0,1.0)*sN*smoothstep(0.05,0.4,gl)*(1.0-smoothstep(3.0,7.0,iceIm));
      }
      vec3 ablC=mix(vec3(0.715,0.752,0.778), vec3(0.810,0.836,0.854), clamp(0.5+0.9*(fbm3(mdi*210.0+77.0)-0.5)+0.45*strp,0.0,1.0));
      ablC*=mix(vec3(1.0),vec3(0.94,0.93,0.91), smoothstep(0.35,0.75,iceIm/max(abW,0.1))*smoothstep(0.42,0.62,fbm3(mdi*38.0+23.0)));   // the dark band
      float pondL=smoothstep(0.76,0.84,vnoise3(mdi*1700.0+7.0))*smoothstep(0.42,0.60,vnoise3(mdi*90.0+3.0))*smoothstep(0.25,0.6,iceIm/max(abW,0.1))*smoothstep(-17.0,-9.0,Ts)*(1.0-smoothstep(1.5,3.5,gPxKm));
      /* On high caps the snow persists above the pond belt (3.57). */
      float highCap=uIceNow*smoothstep(450.0,1100.0,zp-gEroH)*smoothstep(0.0,0.60,iceIm);
      ab*=1.0-0.85*highCap;
      ablC=mix(ablC, vec3(0.200,0.440,0.590), 0.55*pondL);
      float swell=seamFbm(mdi,13.0,53.0), pack=fbm3(mdi*46.0+17.0);
      vec3 dryC=mix(vec3(0.838,0.858,0.876), vec3(0.872,0.886,0.898), clamp(0.5+1.2*(swell-0.5)+0.8*(pack-0.5),0.0,1.0));
      dryC*=1.0+0.018*strp;
      // wind scours a little blue ice bare in the lee of rock
      dryC=mix(dryC, vec3(0.600,0.700,0.775), 0.55*smoothstep(0.55,0.70,pack)*smoothstep(0.15,0.5,rugC)*(1.0-smoothstep(3.0,9.0,iceIm)));
      vec3 iceCol=mix(dryC, ablC, ab);
      /* Bare ice near the snout. Distance across the valley follows its
         bends and keeps the fine streaks on the tongue (3.57). */
      float snout=min(1.0,1.18*outlet)*(1.0-smoothstep(-0.15,0.87,front));
      if(snout>0.0){
        float silk=0.0;
        if(gPxKm<0.24) silk=(1.0-smoothstep(0.10,0.24,gPxKm))*(1.0-smoothstep(2.6,3.4,flowKm))*sin(10.0*flowKm+3.0*strp);
        iceCol=mix(iceCol,vec3(0.455,0.500,0.550)+0.041*silk+0.04*strp,snout);
      }
      if(landIce>0.3) gIceK=2.0+clamp(ab*0.9,0.0,1.0);
      { vec3 q=gCvG*gCvG*3.0/0.90; iceCol*=mix(vec3(1.0),clamp(q,0.6,1.12),(1.0-snout)*gPl*smoothstep(0.97,0.995,gCvA)); }      // close in, the grain of real ice (3.39)
      float crev=smoothstep(0.25,0.75,rugC)*(1.0-iceDeep);
      iceCol*=1.0-crev*(0.5-vnoise3(mdi*1900.0+29.0))*0.12*sN;
      /* A close margin ends sharply. Keep the mapped coverage for the ice budget (3.57). */
      float cap=1.0-smoothstep(1.2,3.5,gPxKm);
      float lip=mix(landIce,smoothstep(0.18,0.82,landIce),cap*(1.0-uSnowball));
      float iceAlpha=lip*mix(0.30+0.70*smoothstep(0.15,2.4,iceIm), 1.0-mix(0.75,0.60*smoothstep(0.35,0.9,gWall),uIceNow)*gWall*(1.0-smoothstep(1.2,3.5,iceIm)), iceM);
      col=mix(col, iceCol, iceAlpha);
      gIceCol=vec4(iceCol, iceAlpha*smoothstep(0.8,3.0,iceIm)*(1.0-uSnowball));
      /* Snow covers the bed a little way inside the wet rim (3.57). */
      gIceCol.a=mix(gIceCol.a,landIce*smoothstep(0.0,0.36,iceIm)*(1.0-uSnowball),cap);
      gIceCol.rgb*=1.0+cap*mix(0.095,0.023,ab);
      /* A narrow surveyed cap still buries its ridges. Use its local
         thickness for the exposed peaks test below (3.57). */
      iceL=mix(iceL,max(iceL,9.0),highCap*landIce);
      /* Retain alpine ice under a fading margin (3.57). */
      float under=alpine.a*(1.0-smoothstep(0.001,1.0,landIce));
      if(under>0.0){
        gIceCol.a+=under*(1.0-gIceCol.a);
        gIceCol.rgb=mix(gIceCol.rgb,alpine.rgb,under/gIceCol.a);
      }
      gIceA=iceAlpha;
    }
    /* A glacier on a high massif need not be an exposed peak (3.57). */
    iceL=mix(iceL,max(iceL,9.0),alpine.a*(1.0-landIce));
    /* THE GROUND IN FRONT OF THE ICE (3.28): outwash and moraine, grey-brown and
       bare, for a hundred km or so past the margin, thinning into tundra. The
       ice used to end against whatever forest or desert stood there. */
    float fore=iceM*(1.0-uSnowball)*(1.0-landIce)*smoothstep(-3.6,-0.4,iceIm)*(1.0-smoothstep(4.0,9.0,T0sl))*(1.0-0.75*uIceNow);
    if(fore>0.002){
      vec3 mdf=matDir(sdir);
      vec3 till=mix(vec3(0.300,0.285,0.250), vec3(0.440,0.415,0.370), fbm3(mdf*60.0+5.0));
      col=mix(col, till, fore*(0.35+0.40*fbm3(mdf*140.0+9.0))*(1.0-gSnowC));
    }
  }else{
    /* Sea ice is PACK ice, and it forms MORE readily than an ice sheet, not
       less. An earlier version had this backwards -- sea ice colder than land
       ice -- which left a bare ring of open water between every ice sheet and
       the nearest sea ice. Today the Southern Ocean freezes out past 60S every
       winter while the sheet stops at the coast.

       The real land/ocean asymmetry is about thickness and what the ice rests
       on. A sheet is kilometres thick and grounds on rock, so where the water
       is shallow enough to ground on, the LAND threshold applies. That reaches
       DEEP here, not just to the shelf edge, because the paleo-DEM gives
       Antarctica as bedrock with the ice stripped off and a third of that
       bedrock is below sea level -- judged as ocean it came out as teal
       lagoons scattered through the ice sheet. */
    /* "Shallow enough to ground an ice sheet on" is a real depth, and it is a
       few hundred metres -- modern grounding lines sit between about 300 and
       1000 m. Reaching to 2400 m swept in the crests of MID-OCEAN RIDGES, which
       then took the (colder, harder) land-ice threshold and came out as
       ice-free lanes tracing every ridge. Over the Arctic those lanes converge
       on the pole and read as a starburst; the cause is the threshold, not the
       projection. Held to a real grounding depth, ridges keep their pack ice
       and Antarctica's below-sea-level bedrock still grounds as intended. */
    /* Grounding depth from the SMOOTHED field (fidelity round iter 7, third
       application of the H8 remedy this round). This raw-z threshold picked
       the ICE REGIME per pixel over the shelf band's texel noise: pale
       grounded-ice cells against dark floating-water gaps, per pixel -- the
       margin lace that survived every gradient, palette and exaggeration fix
       because it was never any of them. */
    float shelf=smoothstep(-1000.0,-120.0,(gZSm>-9000.0)?gZSm:z);
    float dS;
    if(iceM>0.5){
      float iceS=iceAt(wA(uv),wB(uv),0.0,mixf);
      dS=mix(iceS, max(iceL, iceS-3.0), shelf);
    } else dS=mix(uSeaT, uIceT, shelf)-T;
    float nearS=exp(-(dS*dS)/(2.0*3.2*3.2));
    /* THE PACK IS MADE OF PIECES (3.28). It was a soft grey ramp along a
       parallel. The map gives the edge its shape; this gives the ice its make.
       At the margin the swell has broken it and the wind draws it out in
       tongues and streamers of small floes; inside, the pack closes up and is
       crossed by long bending leads, dark where they are new and grey where
       they have skinned over, between plates that differ in age and so in
       tone. Every pattern finer than two pixels gives way to its mean, so the
       pack does not sparkle from far off. */
    /* AT ITS OWN SCALE (3.38). The pieces had been 50 and 15 km across with one
       width of dark line round each: a tiled floor. Most floes are smaller than a
       pixel. What shows from orbit is the tone of the pack; the few cracks between
       plates a hundred km wide, nearly straight, open here and shut there; and at
       the edge, brash combed by the eddies into threads and curls one can see the
       water through. */
    float glacS=smoothstep(0.12,0.28,uSnowball);
    float fringe=((fbm3(sdir*19.0+31.7)-0.5)*6.0+(fbm3(sdir*64.0+5.0)-0.5)*3.0)*(1.0-glacS);
    float dSn=dS+fringe*nearS;
    float sa=0.0;
    vec3 shelfCol=vec3(0.80,0.84,0.88);
    if(dSn>-2.6){
      vec3 w1=vec3(vnoise3(sdir*44.0),vnoise3(sdir*44.0+9.0),vnoise3(sdir*44.0+19.0))-0.5;
      vec3 w2=vec3(vnoise3(sdir*150.0+40.0*0.022*w1),vnoise3(sdir*150.0+9.0+0.9*w1),vnoise3(sdir*150.0+19.0+0.9*w1))-0.5;
      vec3 ql=sdir+0.034*w1+0.011*w2;
      float conc=smoothstep(-1.9,3.6,dSn);                  // share of the sea under ice
      vec3 qe=sdir+0.018*w1+0.004*w2;       // eddies tens of km across; the hair-thin threads of 3.38 were no ice
      float thr=0.5+1.7*(0.62*fbm3(qe*46.0+2.0)+0.38*fbm3(qe*170.0+3.0)-0.5);
      float loose=smoothstep(0.0,0.34, 1.35*conc-0.12-0.80*thr);
      float solid=smoothstep(2.0,5.5,dSn);
      float nearF=1.0-smoothstep(1.2,3.5,gPxKm);
      vec3 qp=sdir+0.0035*w1+0.0012*w2;
      /* CRACKS AT THEIR TRUE WIDTH (3.39). A lead is a few hundred metres to two km
         wide: from far off the pack is one white, and the drawn network of 3.38 stood
         three to five times too wide. Close in the cracks and floes are the
         satellite's own (GRFRAG, iceTiles). */
      vec3 pic=gCvG*gCvG*3.0; float picL=dot(pic,vec3(0.30,0.59,0.11));
      gIceK=-1.0-solid;
      float floes=0.0;
      if(nearF>0.01 && solid<0.99) floes=smoothstep(0.42,0.62,0.55*vnoise3(ql*1250.0)+0.45*vnoise3(ql*3100.0+7.0))*(1.0-solid)*nearF;   // brash a few km across, only in the loose belt
      sa=mix(loose*(1.0-0.45*floes*(1.0-gPl)), 0.985, solid);
      { // the pieces' floes: all of them in the closed pack, only the whitest at the edge of the open sea, and shut fields among the loose
        float shut=smoothstep(0.46,0.62,0.6*fbm3(sdir*30.0+71.0)+0.4*fbm3(sdir*95.0+17.0))*smoothstep(0.35,0.8,conc)*(1.0-solid);
        float low=mix(mix(0.90,0.30,smoothstep(0.05,0.75,loose)),0.30,solid), pI=smoothstep(low,low+0.16,picL+0.03);
        sa=mix(sa, mix(max(sa,smoothstep(0.02,0.25,loose)*0.98)*pI, sa, 0.80*shut), gPl); pic=max(pic,vec3(0.80*shut)); }
      { // a sea glacier, not a pack: it ends in a cliff, bitten into bays and tongues down to a km (3.39; it had faded out like fog)
        float ge=dSn+(fbm3(sdir*27.0+11.0)-0.5)*1.5+(fbm3(sdir*120.0+3.0)-0.5)*0.8+(fbm3(sdir*620.0+7.0)-0.5)*0.35, gw=0.03+0.012*min(gPxKm,20.0);
        sa=mix(sa, smoothstep(-gw,gw,ge), glacS); }
      sa*=mix(smoothstep(-2.3,-1.0,dSn),1.0,glacS);
      float gnd=mix(shelf*smoothstep(0.0,2.0,iceL), smoothstep(0.45,0.95,iceL), uIceNow);
      vec3 mdg=matDir(sdir);
      float gT=clamp(0.5+1.2*(seamFbm(mdg,13.0,53.0)-0.5)+0.8*(fbm3(mdg*46.0+17.0)-0.5),0.0,1.0);   // the same snow as the land block's
      // grounded ice and an ice shelf are a sheet, not a raft: they end in a cliff
      sa=mix(sa, smoothstep(-0.12,0.12,iceL-0.35*uIceNow+(fbm3(sdir*300.0+3.0)-0.5)*0.5), gnd);
      float tone=0.62+0.75*(fbm3(qp*9.0+31.7)-0.5)+0.55*(fbm3(qp*70.0+9.0)-0.5)-0.45*(1.0-solid);
      shelfCol=mix(vec3(0.735,0.778,0.812), vec3(0.846,0.866,0.880), smoothstep(0.05,0.85,tone));
      shelfCol=mix(shelfCol, clamp(pic/0.89,0.0,1.06)*mix(shelfCol,vec3(0.850,0.868,0.882),0.5), gPl*(1.0-glacS)*(1.0-gnd));
      shelfCol=mix(shelfCol, mix(vec3(0.838,0.858,0.876),vec3(0.872,0.886,0.898),gT)*mix(vec3(1.0),clamp(pic/0.90,0.6,1.12),gPl), gnd);
      shelfCol*=1.0+0.095*gnd*(1.0-smoothstep(1.2,3.5,gPxKm))*(1.0-glacS);     // same snow where the bed dips below sea level (3.57)
      if(gnd>0.5) gIceK=2.0;
      // new ice skins over the leads
      col=mix(col, vec3(0.200,0.300,0.385), 0.45*solid*(1.0-shelf));
    }
    col=mix(col, shelfCol, clamp(sa,0.0,1.0)*0.97);
    // ...and it FLOATS only where the water is too deep to ground on. Antarctica's
    // below-sea-level bedrock is ice ON ground and keeps its relief.
    floatIce=sa*(1.0-shelf);
    sa_g=sa;
  }

  /* SNOWBALL REFUGIA (Cryogenian only, gated by uSnowball).

     At the Sturtian and Marinoan peaks the ice line reached the equator -- the
     glacial deposits sit at equatorial paleolatitudes -- so the world above is
     drawn frozen from pole to pole. But photosynthetic life demonstrably came
     through both events, and the mechanisms the literature offers are narrow
     and TROPICAL: leads of thin ice and open water kept open in the ablation
     belt, and cryoconite meltwater ponds melted into the ice surface by dark
     wind-blown dust, which on modern glaciers host cyanobacteria and algae.

     So the refugia are drawn as what they were -- rare, thin and confined to
     within about ten degrees of the equator -- rather than as a comfortable
     open ocean. Everything poleward stays solid ice. */
  if(uSnowball>0.01){
    float glacSn=smoothstep(0.2,0.7,uSnowball);
    /* AN ICE WORLD IS NOT A WHITE BALL (3.23). With the sea frozen over, what
       air there is still lifts vapour off the tropics and drops it as snow
       toward the poles, so the equatorial belt loses its snow and shows the ice
       itself: old, compressed, grey-blue glacier ice, kilometres thick, flowing
       off the thicker ice of high latitude toward the equator and streaked
       along its flow. Volcanic ash and dust from the bare tropical continents
       have nowhere to wash to, so they darken it in bands year on year. Snow
       takes over poleward of about twenty degrees. On land the same belt is
       the Dry Valleys: ground too starved of snow to keep a sheet. */
    vec3 md=matDir(sdir);
    float al=abs(lat);
    float wob=(vnoise3(sdir*2.3+3.0)-0.5)*24.0+(fbm3(sdir*6.0+1.0)-0.5)*20.0+(fbm3(sdir*19.0+8.0)-0.5)*9.0;
    float bareI=(1.0-smoothstep(9.0,29.0,al+wob))*uSnowball;
    float iced=z<wl ? clamp(max(sa_g,landIce),0.0,1.0) : landIce;
    /* Flow: a noise drawn out along the meridians, equatorward as the ice creeps.
       Longitude enters as a direction and latitude at a sixth of its rate; the
       line integral used first beat against its own step into even ripples. */
    vec3 wq0=(vec3(vnoise3(sdir*4.0+5.0),vnoise3(sdir*4.0+15.0),vnoise3(sdir*4.0+25.0))-0.5)*0.16;   // the flow lines bend
    vec2 mrd=(sdir.xz+wq0.xz)/max(length(sdir.xz+wq0.xz),0.05);
    float flow=clamp((fbm3(vec3(mrd*26.0,sdir.y*4.5)+7.0)-0.5)*2.6
                    +(fbm3(vec3(mrd*92.0,sdir.y*13.0)+31.0)-0.5)*1.9*(1.0-smoothstep(6.0,16.0,gPxKm)),-1.0,1.0);
    /* A SEA GLACIER (3.38). Hundreds of metres to a km thick, it creeps and does
       not break: no floes, no wide lanes of water. Bare of snow it is a pale
       grey-blue, combed by its flow so faintly that the eye finds it only over
       hundreds of km, with thin healed cracks across. */
    float mt=fbm3(sdir*11.0+6.0)-0.5, fineI=(fbm3(sdir*120.0+16.0)-0.5)*(1.0-smoothstep(8.0,20.0,gPxKm));
    vec3 blueI=mix(vec3(0.585,0.665,0.715), vec3(0.730,0.784,0.812), clamp(0.5+0.30*flow+1.0*mt+0.45*fineI,0.0,1.0));
    /* SNOW ON THE BLUE ICE (3.39). What falls there the trades sweep into long
       drifts, sharp on one side, with the ice bare between: a white and blue
       streaking from hundreds of km down to a few, as on Antarctica's blue ice. */
    vec3 wd=vec3(sdir.x,sdir.y*3.6,sdir.z)+0.10*wq0*vec3(4.0,9.0,4.0);
    float dr=0.50*fbm3(wd*9.0+13.0)+0.32*fbm3(wd*34.0+5.0)+0.18*fbm3(wd*120.0+27.0);
    float drift=smoothstep(0.0,0.055+0.004*gPxKm,dr-mix(0.545,0.40,smoothstep(3.0,24.0,al+0.6*wob)));
    // dust and ash, thickest nearest the equator
    float ash=smoothstep(0.46,0.74,fbm3(vec3(sdir.x,sdir.y*2.6,sdir.z)*3.9+21.0+2.0*wq0)+0.08*flow)*(1.0-smoothstep(4.0,24.0,al+0.5*wob));
    blueI=mix(blueI, vec3(0.560,0.540,0.500), ash*0.42);
    vec3 snowC=(z<wl ? vec3(0.832,0.856,0.876) : vec3(0.858,0.876,0.890))*(1.0+0.030*(fbm3(sdir*60.0+4.0)-0.5)+0.012*flow+0.07*(fbm3(sdir*7.0+30.0)-0.5));
    blueI=mix(blueI, snowC*0.985, drift*(1.0-0.35*ash));
    vec3 iceW=mix(snowC, blueI, bareI);
    float bed=dot(col,vec3(0.36,0.40,0.24));
    { float k=bareI*(1.0-drift); if(z<wl) gIceK=mix(gIceK,-3.0-k,step(0.5,glacSn)); else if(landIce>0.02) gIceK=2.0+k; vec3 q=gCvG*gCvG*3.0/0.90; iceW*=mix(vec3(1.0),clamp(q,0.6,1.12),gPl*smoothstep(0.97,0.995,gCvA)*step(gIceK<0.0?2.5:1.5,abs(gIceK))); }
    col=mix(col, iceW, iced*smoothstep(0.0,0.40,uSnowball));     // thick: nothing shows through it
    // dry valleys: bedrock bare in the tropics where the ground is broken or the air driest
    if(z>=wl){
      /* The edge of the ice on land is an edge (3.39): it had been a brown cloud. Ice
         lies in the low ground and runs down the valleys; the high and broken
         ground between stands bare. */
      float dvN=seamFbm(md,8.0,61.0)+0.30*(fbm3(md*30.0+19.0)-0.5)+0.22*(fbm3(md*110.0+9.0)-0.5)+0.05*(fbm3(md*420.0+3.0)-0.5)+0.12*(smoothstep(0.05,0.35,rugC)-0.4)+gCv*0.07*clamp(cvS(gCv2.g,500.0)/110.0,-1.0,1.0)-0.20*smoothstep(7.0,19.0,al+0.6*wob);
      float dv=smoothstep(-0.006-0.0008*gPxKm,0.006+0.0008*gPxKm,dvN-0.555)*(1.0-smoothstep(16.0,22.0,al+0.6*wob))*smoothstep(0.2,0.7,uSnowball);
      // its own rock (3.33): the ground colour is keyed to rain and relief this world does not have, and drew grey worms
      float rk=clamp(0.5+1.5*(seamFbm(md,11.0,23.0)-0.5)+0.9*(fbm3(md*70.0+3.0)-0.5),0.0,1.0);
      vec3 dvC=mix(vec3(0.330,0.262,0.205),vec3(0.520,0.415,0.318),rk);
      col=mix(col, mix(mix(gBareC,dvC,0.80)*mix(0.92,1.05,seamFbm(md,40.0,0.0)), snowC, 0.55*smoothstep(0.52,0.62,fbm3(md*190.0+33.0))*smoothstep(0.60,0.555,dvN)), dv*0.97);     // drifts of old snow near the edge
      if(dv>0.5) gIceK=1.0;
      gIceA*=1.0-dv; landIce*=1.0-dv;       // bare ground is lit and shaped as ground
    }
    /* The drawn leads of the refugia are gone (3.39): at any width they were straight
       sticks on the ice. The satellite's pieces carry their own cracks. */
    float trop=1.0-smoothstep(5.0,16.0,al);
    // cryoconite ponds: small dark meltwater pools ON the surviving ice
    vec3 pdq=sdir+(vec3(vnoise3(sdir*700.0+3.0),vnoise3(sdir*700.0+13.0),vnoise3(sdir*700.0+23.0))-0.5)*0.0022;
    float pond=smoothstep(0.715,0.755,0.58*vnoise3(pdq*1900.0+7.0)+0.30*vnoise3(pdq*5300.0+17.0)+0.12*vnoise3(pdq*13000.0+37.0))*smoothstep(0.54,0.68,fbm3(sdir*26.0+7.0))*trop*uSnowball*(1.0-smoothstep(0.5,1.3,gPxKm))*0.45;
    col=mix(col, vec3(0.175,0.420,0.510), clamp(pond,0.0,1.0)*0.80);
  }

  /* Relief normal. The gradient was already taken above, in a single pole-aware
     pass -- filtered through the on-sphere disc inside the cap, plain
     tangent-frame differences outside it, both in the east/north basis. No
     component has to be faded out any more: the aliasing that used to force
     that is gone at the source, so the poles keep their relief like anywhere
     else, and the sun (Lh) rotates with the frame instead of spinning. */
  /* VERTICAL EXAGGERATION, and it is not the same number on land and at sea.
     gE is metres over a 1.8-texel baseline -- about 17.6 km at the equator --
     against a vertical scale of 300, so the relief is exaggerated some 59
     times. On land that is the right call and always has been: it is what gives
     a mountain belt its bite at global zoom, and the eye reads it as relief
     rather than as distortion because mountains really are steep.

     Under water it is far too much, and measurably so. Simulating this exact
     gradient on the shipped field over the West Pacific: the median submarine
     tilt comes out at 27.6 degrees and the 90th percentile at 53.5, on ground
     whose true slopes are a fraction of a degree -- and 60% of it survives the
     dequantisation shrinkage because it is not quantisation, it is genuine
     structure that a 20 km grid can only deliver as one-texel steps. Every one
     of those steps became a hard facet, and together they are the granular
     black hatch that covered every rise, arc and shelf edge. It is why the
     abyss read hard where the reference reads soft: the reference is not
     shading its ocean at sixty times.

     780 puts the sea floor at about 23x. Trenches and arcs stay as legible as
     they were -- a four-kilometre trench wall is still a 78 degree face -- while
     texel-scale noise drops from 27 degrees to 11. And because the abyssal-hill
     fabric is added AFTER this as an explicit slope, it is untouched: the same
     change that quiets the under-resolved band lets the one system that can
     legitimately fill it come forward.

     The shallow end is 520, not the land's 300, and that is the point of
     having a separate number at all: the near-shore band is where the shipped
     field is ROUGHEST -- an archipelago at 9.8 km is a scatter of one- and
     two-texel islets and banks -- so taking the land exaggeration there applied
     the strongest shading to the least resolved ground, and stippled every
     shelf sea between Australia and Indonesia. Land is genuinely steep and
     wants 300; shallow water is not land.

     The ramp starts at 20 m, not 120, because the SHELVES needed it most and
     were the last place still excluded. A 20 km cell cannot describe a drowned
     river valley or a reef platform either; what arrives is the source DEM's
     shelf detail aliased, and at 59x it drew the same granular hatch round every
     coast that it drew on the rises. Only the surf zone keeps the land scale,
     where the shipped field genuinely is the best description available. */
  /* gE is a DIFFERENCE IN METRES across 2*da, not a slope, so the effective
     exaggeration is (2*da in metres)/vex: these two constants are only
     meaningful together with da, and they are unchanged because da is. See the
     note there for why the gradient baseline keeps its ANGLE through the
     resolution change instead of following the grid. */
  /* Continued down its own author's road (fidelity round iter 7). The note
     above already proved the margin hatch is mostly GENUINE one-texel shelf
     structure that the shrinkage rightly preserves -- the knob that governs
     how loudly the grid's confession is shaded is this one. 520 left the
     shelf-slope band at ~30-degree facets for a +/-300 m real step; the
     references shade those same shelves soft. 760-920 takes the band to
     11-21 degrees: the lace recedes into slope texture, trench walls at four
     kilometres are still ~77 degrees, and the abyssal fabric is untouched
     because it is added after this as an explicit slope. */
  float vex = z<wl ? mix(760.0, 920.0, smoothstep(-20.0,-600.0,z)) : 300.0;
  /* The erosion relief's slope joins here. Under an ice sheet the surface is
     the ice, not the valleys cut into the rock beneath it: a whisper stays,
     as the bed does in the sheet's own colour above. */
  /* A range that breaks through the sheet (the bed 0.8-1.6 km above the four
     +-137 km taps: the Transantarctic Mountains, not the buried Gamburtsevs)
     keeps its relief under every ice term below and its rock above (3.16). */
  float nunIce=smoothstep(800.0,1600.0,zp-gMac)*(1.0-mix(1.0,0.8,uIceNow)*smoothstep(1.5,5.0+4.0*uIceNow,iceL)*step(0.5,iceM));   // deep inside, a buried range stays buried (3.38)
  float eroIce=1.0-landIce*mix(0.85,1.0,gIceDeep)*(1.0-nunIce);
  /* AN ICE SHEET IS A LOW-PASS FILTER ON ITS BED. Ice a kilometre or more thick
     carries only the bed's longest wavelengths to its surface, so inside a sheet
     the shading keeps the REGIONAL slope (the +/-137 km macro difference, put in
     the local gradient's units: it spans 14/2.4 times the baseline, and half of
     it is already added) and drops the bed's relief, which since the baked
     relief is a full dissected range under every past glaciation -- the
     Cryogenian snowball drew as dark rocky ridges through its ice. The margin
     (gIceDeep near 0) keeps the bed, as thin ice and nunataks do. Today's sheets
     are drawn by their surface in the DEM, which is already smooth. */
  /* ...AND AN ICE DOME IS NEARLY FLAT (3.16). Keeping the regional slope at
     the terrain's exaggeration lit a sheet's gentle dome like a mountain
     flank: Greenland's surface -- the DEM carries it, 0.3-1 degree slopes --
     drew with a grey half 1,000 km across, and Antarctica's bed (the DEM
     carries the bed there) with grey swathes where no ice surface slopes that
     way. The macro term carries the regional slope at ~3x the local one's
     weight, so Greenland's 0.33-degree dome became a 36-degree tilt even at a
     fifth (?show=15: its west half black). Deep inside a sheet the shading
     keeps 5% of the regional slope -- a dome reads as a gentle gradient of
     light, ~10 degrees at most -- and nothing finer; nunataks keep theirs. */
  if(z>=wl && landIce>0.001){
    float fIce=landIce*gIceDeep*(1.0-nunIce);
    vec2 gSm=gMacD*(2.4/14.0+0.5)*mix(1.0,0.05,gIceDeep);
    gE=mix(gE, gSm.x, fIce); gN=mix(gN, gSm.y, fIce);
  }
  gE*=1.0-gCvB*eroIce; gN*=1.0-gCvB*eroIce;
  vec3 nrm=normalize(vec3(-(gE+gEroE*eroIce), gN+gEroN*eroIce, vex));
  vec3 nrmS=normalize(vec3(-gE, gN, vex));   // without the erosion relief: the flank its gullies are cut into (the shadow term, below)

  if(z>=wl){
    /* Slope-aware bare rock. Steep faces shed soil and vegetation and show
       rock, so mountains gain rocky flanks with vegetation in the valleys --
       one of the strongest photoreal cues on a global view. Slope comes from
       the TRUE relief normal (before the grain below perturbs it). */
    /* Crests are still not drawn here. FIVE constructions have been tried and
       measured against high-pass structure-tensor coherence; every one added
       texture and none added lineation. See MODEL-GAPS iterations 51-53 for the
       full list so none of them is repeated. What IS established: the fabric
       field now carries a real strike in every orogen (iteration 52), and the
       domain compression provably elongates features -- verified numerically
       outside the shader, gradient ratio across:along 0.52 -> 2.13 at S=4.4.
       So the fault is in how this shader consumes the axis, not in the data or
       the maths. Next probe must read gFold through a channel-safe path: the
       obvious one is corrupted by the per-channel province tint, which is why
       its magnitude came back at 0.27 for a vector the field stores at 0.997. */
    /* RIDGES AS TONE: RETIRED (WP-10, B1). Two sin^2(fBm) bands multiplied
       into the albedo, documented as 26 km and 83 km ridge spacing, were
       measured from their own difference image: the first band's noise cell is
       6371/1520 = 4.2 km (see the SCALE CONVENTION note above detail3), so at
       continental zoom it drew pixel-scale contour loops -- the brushed-metal
       sheen on Tibet -- and 78% of the term's energy was a flat brightening of
       the belt, because sin^2 of a noise centred on 0.5 averages 0.85, not
       0.5. Switching it off changed the frame by 2.9/255 and raised measured
       coherence. The mountain model that replaces this is plan B of WP-10. */
    float slope=1.0-clamp(nrm.z,0.0,1.0);
    float bare=smoothstep(0.12,0.42,slope)*clamp(zp/380.0,0.12,1.0);
    /* ...BUT NOT THROUGH AN ICE SHEET (3.16). This runs after the ice, and the
       present-day DEM gives Antarctica as BEDROCK: every steep face of the
       buried subglacial ranges was painted rock over the sheet -- grey patches
       across the whole interior, the "dark bare-rock areas on present-day
       polar land", which July's renders did not have. What breaks through a
       real sheet is a range that stands well above its surroundings (the
       Transantarctic Mountains; the Gamburtsevs, 1 km above theirs, are
       buried), so under ice the bed must stand 0.8-1.6 km above the four
       +-137 km taps. The valley and atlas tones below take the same gate. */
    float thruIce=1.0-gIceA*(1.0-nunIce);
    bare*=thruIce;
    /* ...and not over a snowfield or a glacier (3.16). This runs after the
       snow, so every steep face above the snowline was repainted rock at up
       to 60% -- the Himalayan crest, snow-covered in the model, drew grey.
       Only the steepest faces shed their snow; on a glaciated crest most of
       the surface is white. */
    bare*=1.0-0.75*gSnowC;
    /* A nunatak is rock by its STANDING, not its lit slope: the regional-tilt
       compression that keeps a flank from clamping black also takes a
       2 km range front to ~34 degrees, under this slope ramp, and the
       Transantarctic Mountains -- dark rock ridges with white outlet glaciers
       across them, from orbit -- went white. Where the bed breaks through a
       sheet, broken or steep ground is rock. */
    bare=max(bare, nunIce*gIceA*max(smoothstep(0.30,0.70,rugC), smoothstep(0.05,0.18,slope))*mix(1.0,smoothstep(-20.0,70.0,cvS(gCv2.g,500.0)),gCv));
    // a snowball's ice runs out over the coast: the drop to the sea bed under it is no cliff
    bare*=1.0-0.97*uSnowball*landIce*exp(-max(gShoreKm-30.0,0.0)/25.0);
    vec3 rockc=mix(vec3(0.404,0.365,0.318), vec3(0.525,0.475,0.404), seamNoise(matDir(sdir),33.0,0.0));
    col=mix(col, rockc, bare*0.6);
    /* THE VALLEYS AS TONE (the erosion relief). Shading alone cannot show a
       valley on the side of a range facing away from the sun -- there every
       wall is some shade of dark -- but a valley floor is also a different
       SURFACE: soil, water and whatever grows gather in it, and bare rock is
       what the crests are left with. So the relief's own height, normalised
       by the depth it was cut at, darkens the floors and lifts the crests a
       little, which is the cue the eye follows on the shadowed flank, and
       which the retired atlas carried for the same reason. */
    if(gEroOwn>0.003){
      float et=clamp(gEroH/max(gEroA,60.0),-1.0,1.0);
      col*=1.0+et*0.13*gEroOwn*thruIce;
    }
    /* Hydrology: drainage, marshes and delta plains. We cannot know the courses
       of ancient rivers, but water obeys the terrain and climate we DO
       reconstruct: it gathers in the lows of the paleo-DEM and pools where wet
       ground lies flat. Sampling the shipped field over a small ring gives the
       local base level; ground sitting below it is a topographic low, and
       rainfall says how much water runs through it. A narrow, incised low reads
       as a river channel along the valley floor; a broad flat wet low as marsh;
       the same at the shore as a delta plain -- the land side of the sediment
       plume already drawn offshore. All derived from the fields, so it migrates
       with plates and climate across the timeline: modelled drainage, not mapped
       rivers. ("flatf" not "flat": flat is a reserved GLSL keyword.) */
    // Drainage base level over a small ring -- tangent-frame stepped (Eax/Nax
    // from the normal above) so it does NOT read across the pole. The old fixed
    // uv step did, which turned every polar basin into a pinwheel of radial
    // rivers (the dark spokes over Gondwana's south-pole terrain).
    float rvA=4.8/2048.0*PI;
    float zc=baseElev(uv);
    float ring=(baseElev(uvFromDir(normalize(sdir+Eax*rvA)))+baseElev(uvFromDir(normalize(sdir-Eax*rvA)))
               +baseElev(uvFromDir(normalize(sdir+Nax*rvA)))+baseElev(uvFromDir(normalize(sdir-Nax*rvA))))*0.25;
    /* LESS THE FIELD'S OWN QUANTUM (the colour round). On a high plain the
       8-bit field is a stair of flat terraces a code apart -- 36 m at 650 m --
       and a pixel on the lower tread near a riser sees the ring one code above
       it: 0.42 here, a full marsh. The prairie drew as dark rectangles with
       pale river rims laid out along the texel rows (Alberta and Saskatchewan
       at zoom 1.35). The same allowance rug and the hillshade make, at 1.25
       codes: a single riser can put the four-tap ring at most one code above
       its centre, and a real incised low is tens of codes deep. */
    float qBl=1.25*0.0156863*sqrt(Z_RANGE*max(zc,1.0));
    float below=clamp((ring-zc-qBl)/85.0,0.0,1.0);   // how far into a local low
    float supply=clamp((Rf-0.10)/0.60,0.0,1.0);      // rainfall available to run off
    // Where the ground is carved, wet ground lies beside its rivers; the 10 km field's lows are broad straight troughs.
    supply*=mix(1.0, smoothstep(9.0,2.5,gCv1.r*16.0)*smoothstep(22.0,4.0,gCv1.b*gCv1.b*600.0), gCv);
    float warm=clamp((T+2.0)/6.0,0.0,1.0);           // liquid water, not frozen
    float flatf=1.0-smoothstep(0.05,0.24,slope);     // valley floors and plains
    float hn=fbm3(sdir*118.0+3.0);
    // River: an incised low on a flat floor, carrying water. Sharpened so it
    // traces the thalweg as a line rather than flooding the whole basin.
    float chan=smoothstep(0.42,0.82,below)*flatf;
    float trunk=smoothstep(0.66,0.92,below)*flatf;   // the deepest, biggest channels
    float river=chan*supply*warm*(0.62+0.38*hn);
    /* A MOUNTAIN VALLEY IS NOT FULL OF WATER (3.23). "Below" is measured on the
       10 km field, so in a belt the whole floor of every valley passed as a
       channel, and wet ranges were laced with broad blue troughs. On broken
       ground, and where the relief itself is modelled (uEpoch.w), a hint is
       left; lakes and the drawn rivers carry the water. */
    float dryV=max(0.92*smoothstep(0.05,0.18,rugC), 0.80*uEpoch.w);
    river*=1.0-dryV;
    vec3 rivc=mix(vec3(0.243,0.310,0.286), vec3(0.157,0.271,0.353), supply);  // silty -> clear water-blue
    col=mix(col, rivc, clamp(river*0.35,0.0,0.30));
    col=mix(col, vec3(0.176,0.306,0.376), clamp(trunk*(1.0-dryV)*supply*warm*0.15,0.0,0.12));  // water on the trunks
    // Marsh: broad flat wet lowland that is not an incised channel -- reedy,
    // dark green-brown, water-mottled.
    float marsh=smoothstep(0.14,0.5,below)*(1.0-chan)*flatf*supply*warm;
    col=mix(col, mix(vec3(0.286,0.345,0.231), vec3(0.227,0.302,0.239), hn), clamp(marsh*(0.35+0.45*hn),0.0,0.5));
    // Delta plain: wet flat lowland right at the shore, fed by a coastal low.
    float delta=(1.0-smoothstep(8.0,140.0,zp))*flatf*supply*warm*smoothstep(0.10,0.5,below);
    col=mix(col, vec3(0.263,0.357,0.235), clamp(delta*0.55,0.0,0.45));
    /* THE SHORE AS A PLACE (3.20). The land colour ran unchanged to the
       waterline: the biome of the hinterland, cut off by the sea. A shore is
       its own ground, and from orbit it is three things, each set by what the
       coast is made of and what the climate does to it.

       THE STRAND: a pale line of sand a few hundred metres wide wherever
       waves work loose sediment -- wide on a soft low coast, thin or absent
       under a hard steep one, near white where the sand is carbonate (warm
       water starved of river mud, the same test the shallows use), grey
       shingle on a cold rocky shore. Drawn by distance from the waterline with
       the pixel's coverage of it, like the surf: a thread at close zoom, a
       faint lightening of the coast from further out, nothing from orbit.

       THE TIDAL FRINGE: ground within a few metres of the sea on a low wet
       coast is salt marsh, and in the tropics mangrove -- the darkest green on
       a satellite image -- threaded by tidal creeks; on a low DRY coast in the
       heat it is sabkha, pale salt and algal flat. Only where the sea is near
       (the 31 km ring), so an inland lowland keeps its own cover.

       None of it moves the waterline or the height: tone only. */
    if(uShore.y>0.0 && z-wl<24.0 && uSchem<0.5){
      float hsh=z-wl;
      // (not under an ice sheet, and not where the sea itself is frozen: a snowball's shore is ice on ice)
      float liveS=(1.0-landIce)*smoothstep(-5.0,2.0,T)*smoothstep(uSeaT-0.5,uSeaT+2.5,T);
      /* The tide's reach is a distance, and on the sea-level terrace no height
         says it (60 km of ground at +0.12 m): the distance to the waterline
         does, and the tide reaches a few km -- further up a sheltered shore
         (land most of the way round) than on an open one, where waves build a
         beach instead, and in patches, not as a hem. */
      vec3 mcS=matDir(sdir);
      float tcA=vnoise3(mcS*2300.0+vec3(3.3,8.1,5.4));
      float tcB=vnoise3(mcS*420.0+vec3(6.1,2.2,9.7));
      float shelt=smoothstep(0.45,0.80,landRing);
      float reach=mix(2.5,11.0,shelt)*(0.45+1.1*tcB);
      float seaNearS=(1.0-smoothstep(0.35*reach,reach,gShoreKm))*step(0.2,gSeaTaps);
      float wetS=clamp((Rf-0.10)/0.36,0.0,1.0);
      float warmS=smoothstep(14.0,22.5,gSeaT);
      float lowS=1.0-smoothstep(2.0,9.0,hsh);
      // 1. marsh and mangrove
      float tmarsh=lowS*seaNearS*wetS*liveS*flatf*mix(0.45,1.0,shelt);
      vec3 marshc=mix(vec3(0.165,0.180,0.095), vec3(0.060,0.120,0.062), warmS);
      marshc*=0.88+0.24*tcA;
      col=mix(col, marshc, clamp(tmarsh*(0.42+0.30*tcA),0.0,0.62)*uShore.y);
      // 2. sabkha
      float sabk=lowS*seaNearS*(1.0-wetS)*smoothstep(15.0,23.0,gSeaT)*flatf*liveS;
      col=mix(col, vec3(0.640,0.610,0.540), sabk*(0.20+0.40*smoothstep(0.40,0.70,tcA))*uShore.y);
      // 3. the strand
      float bwS=mix(0.80,0.28,gHard)*(0.65+0.70*tcA)*mix(1.0,0.55,shelt);         // km
      bwS*=mix(1.55,0.35,smoothstep(-1.2,1.0,gCape)*smoothstep(0.2,0.6,gKind));      // the sand lies in the bays, the points are bare (3.36)
      /* ...and only where there IS water within reach: the terrace's inland
         edge is also ground a few cm above sea level on a slope, and drew a
         second strand 60 km from the sea along the texel stairs. */
      float atSea=step(0.2,gSeaTaps);
      float bcovS=clamp((bwS-gShoreKm)/max(gPxKm,0.02)+0.5,0.0,1.0)*min(1.0,bwS/max(gPxKm,0.02)*1.6)*atSea;
      float cliffS=smoothstep(9.0,26.0,gShoreG)*smoothstep(0.35,0.80,gHard);
      float carbS=warmS*(1.0-0.80*gSeaRiv);
      vec3 sandc=mix(vec3(0.520,0.460,0.350), vec3(0.780,0.745,0.650), carbS);
      sandc=mix(sandc, vec3(0.310,0.295,0.270), gHard*0.55*(1.0-warmS));
      col=mix(col, sandc, bcovS*(1.0-cliffS)*(1.0-0.80*clamp(tmarsh*1.4,0.0,1.0))*liveS*0.88*uShore.y);
      if(gBar>0.0) col=mix(col, sandc, gBar*liveS*(0.45+0.45*smoothstep(0.62,0.40,tcA)));     // a barrier is a beach with some dune grass on it
      /* THE WATERLINE, ANTIALIASED. Land or sea is a branch, so the shore was
         a hard stair of pixels at every zoom. A land pixel within one pixel of
         the drawn waterline takes a share of the water it borders -- the
         shallow tone of that water, which is what is on the other side. */
      if(uShore.w>0.0){
        float aaS=clamp(gShoreKm/max(gPxKm,1e-3),0.0,1.0);
        vec3 wcolS=mix(vec3(0.340,0.430,0.380), vec3(0.420,0.700,0.640), carbS);
        col=mix(col, wcolS, 0.55*(1.0-aaS)*atSea*liveS*uShore.w);
      }
    }
    /* Fine surface grain: perturb the SHADING normal with high-frequency noise
       so the relief carries micro-texture at close zoom instead of stopping at
       the shipped field's resolution. Two cheap single-octave taps; stronger on
       already-rough ground. Never touches elevation, so coastlines stay exact. */
    vec3 msd=matDir(sdir);
    /* THE MISSING BAND (H7). elevAt is differenced over da = 2.4/2048*PI, which
       is +/-23.5 km, while the two detail generators run down to 1.3 km: of
       their ten octaves only THREE are coarser than that half-step. The other
       seven are computed, added to the height field, and then aliased away by
       the very gradient meant to reveal them -- which is most of why land reads
       blurry at zoom, and why simply raising the elevation texture would not
       have helped (it is already 1.14x finer than the PaleoDEM behind it).

       Rather than shrink da -- which costs four more elevAt calls, each of them
       five octaves of noise, and would only sharpen the coarse field's own
       interpolation -- hand the missing band straight to the NORMAL. Three
       scales at ~44, ~16 and ~6 km bracket the gap. Single-octave vnoise3, not
       fbm3: five octaves buy nothing at these sizes and the per-pixel budget is
       real -- six fbm3 taps once failed to LINK on software GL. */
    /* ...A GRAIN, NOT A LANDSCAPE, and only while it is a grain (the
       crispness round). These are random TILTS, not the slope of any height:
       at globe zoom the 44 and 16 km octaves are a pixel or two across and
       read as texture, but at zoom 1.35 a pixel is ~1 km and they are 20-50 px
       clouds of light and shade with no lit side and no shadowed one -- the
       mottle ?show=15 drew over the Po plain as thickly as over the Alps. As
       the footprint shrinks (gNearW, the ramp the land gradient uses) the two
       coarse octaves stand down and the 6 km one halves; the relief at those
       scales is now the field's, the detail's own gradient and the erosion
       relief's, all of which are slopes of a surface. ?ngC= ?ngF= scale it. */
    float gq=1.0-gNearW*uNearK2.x, gq2=1.0-gNearW*uNearK2.y;
    float nx=(vnoise3(msd*145.0+1.0)-0.5)*gq;
    float ny=(vnoise3(msd*145.0+9.0)-0.5)*gq;
    nx+=(vnoise3(msd*400.0+3.0)-0.5)*0.62*gq + (vnoise3(msd*1100.0+5.0)-0.5)*0.48*gq2;
    ny+=(vnoise3(msd*400.0+17.0)-0.5)*0.62*gq + (vnoise3(msd*1100.0+23.0)-0.5)*0.48*gq2;
    /* One more octave that exists only near the ground (fidelity round iter
       9): ~2.4 km grain, faded in by the same pixel-footprint measure the
       ocean fades out by -- so a close pass over Laurentia reads rock, not
       wash, and a whole-globe view never pays for or aliases on it. */
    float closeG=clamp((gFineFade-0.55)*2.2,0.0,1.0);
    if(closeG>0.01){
      nx+=(vnoise3(msd*2400.0+41.0)-0.5)*0.52*closeG;
      ny+=(vnoise3(msd*2400.0+57.0)-0.5)*0.52*closeG;
      /* AND A BAND BELOW THAT ONE (iteration 31). Close zoom was the
         reference's strongest ground and ours read as a smear: the hillshade
         differences the field over a FIXED 35 km baseline however far in the
         camera comes, so the shape you see up close is a 35 km slope, and
         the only relief finer than that is what these octaves add. One more
         at ~1.1 km, gated harder than the 2.4 km band so it exists only when
         a pixel is genuinely small, restores the scale a valley wall reads
         at. Two taps, on land, at the closest zooms only. */
      float closeH=clamp((gFineFade-0.80)*5.0,0.0,1.0);
      if(closeH>0.01){
        nx+=(vnoise3(msd*5200.0+11.0)-0.5)*0.40*closeH;
        ny+=(vnoise3(msd*5200.0+29.0)-0.5)*0.40*closeH;
      }
    }
    /* ONE SYSTEM PER BAND (README 7.4). Where valleys are being cut, the
       erosion relief owns the 1-60 km band these isotropic octaves also fill;
       left at full strength they lay a mottle across the gullies that reads as
       noise on a landform. A little stays, as the grain of the rock. */
    float ownQ=1.0-0.70*gEroOwn;
    nx*=ownQ; ny*=ownQ;
    /* FOLD-PARALLEL GRATING IN THE NORMAL: RETIRED (WP-10, B1). Two sines
       across strike, documented as 26 km and 13.6 km, added to the shading
       normal. A sine's period on the unit sphere is 2*pi/K radians, so K=246
       is 163 km and K=470 is 85 km, not 26 and 13.6: the term never drew
       ridge-and-valley, it drew a handful of broad parallel stripes across
       each belt (the difference image's energy rose toward 150-300 km and had
       no peak near 26 km), which is why iteration 62 found its gain only at
       wide zoom. It also built the across-strike axis in the unrotated local
       frame and dotted it with the plate-rotated position, so outside the
       present day the stripes mixed two frames. Removed rather than
       recalibrated: WP-10 plan B replaces per-pixel gratings with baked,
       eroded relief steered by the same gFold. */
    /* RIDGE AND VALLEY FROM THE ATLAS, IN THE NORMAL (B3). The hillshade
       stencil is blind at 47 km, so the atlas relief added to the height above
       lights only its broadest forms; its own slopes, rotated into east/north,
       carry the 5-30 km band straight to the shading normal -- H7's remedy,
       with eroded structure instead of a grating. */
    if(uAtlasOn>0.5){
      float ga=atlasGate(zp);
      if(ga>0.005){
        vec3 ar=atlasRelief();
        float eB=basinEnv(zp,rug)*reliefEnv(zp,rug);
        /* 8.0 (WP-10 item 2): a sweep of 1.0/1.6/2.4 times the first 4.0 at
           960x600, 1.35, against the no-atlas render: no shading saturates
           at any of them (0.1% of pixels), the 5-20 km band rises 13% from
           the lowest to the highest and stays below the noise it replaced,
           coherence rises monotonically. Energy-neutral replacement of the
           retired noise sits at 1.6 (Zagros) to 2.7 (Himalaya, where the
           basin envelope quiets the interior); 2.0 is the middle of that,
           and ?atlasN= scales it live on a real display. Physical consistency
           with the DEM's own 59x exaggeration would be 17 times higher and
           saturates every flank; it is the ceiling, not the answer. */
        float ampA=ga*8.0*(0.6+0.4*rug)*uAtlasK.x*eB;
        nx+=ar.y*ampA; ny+=ar.z*ampA;
        /* And as TONE, because a lit ridge narrower than a pixel averages away
           (iteration 56 measured it) while a dark valley floor does not: the
           patch's own height, valleys darker and crests lighter, is the same
           albedo cue the reference carries at continental zoom -- derived
           from an eroded surface, not from the contour loops of a noise. */
        col*=1.0+ar.x*0.55*ga*uAtlasK.y*eB*thruIce;
      }
      float gd=dissectGate(zp,rugC);
      if(gd>0.005){
        vec3 dr=dissectRelief(msd, gHard);
        float ampD=gd*3.2*uAtlasK.w;        // 3.2 and 0.32: twice the first cut, the display review of 2026-09-03 (?plainsK=2 then)
        nx+=dr.y*ampD; ny+=dr.z*ampD;
        col*=1.0+dr.x*0.32*gd*uAtlasK.w*thruIce;
      }
    }
    /* CARVE THE DRAINAGE (fidelity round, 2026-07-31). The valley network has
       been in the surface field all along and was used only to tint -- "the
       app knows where the valleys on a plain are and declines to carve them"
       (H7). Take the drainage field's own gradient with two extra taps and
       dip the shading normal toward the channel: rivers incise, banks catch
       light, and a plain reads as dissected terrain instead of a wash. The
       gradient is of the MEANDERED sample, so carved valleys curve like the
       drawn rivers do. Elevation is untouched -- coastlines exact. */
    float dstep=1.6;
    float dE=mix(texture2D(surfA,wA(uv+rwarp+vec2(uTexel.x*dstep,0.0))).r,
                 texture2D(surfB,wB(uv+rwarp+vec2(uTexel.x*dstep,0.0))).r,mixf)-drain;
    float dN=mix(texture2D(surfA,wA(uv+rwarp+vec2(0.0,-uTexel.y*dstep))).r,
                 texture2D(surfB,wB(uv+rwarp+vec2(0.0,-uTexel.y*dstep))).r,mixf)-drain;
    float aridg=1.0-clamp(moistw*1.4,0.0,1.0);
    /* THE HEIGHT CUTOFF IS A PROXY FOR A PLATEAU, and on its own it fails on
       every range. Killing the carve above 3400 m keeps valleys off the flat
       top of Tibet, which is right -- but the Himalaya, Karakoram, Andes and
       Alps all stand above that line and are the most dissected ground there
       is. Branch on what was meant: a plateau is FLAT high ground.
       This only bites now that _d actually carries headwaters. Tried alone it
       moved the Everest frame by 0.17/255, because the drainage field was
       empty there; the field fix tried alone moved it by 0.18, because this
       gate was still zeroing the result. Each was masking the other. */
    float plateauw=1.0-smoothstep(0.12,0.32,rug);
    float carve=smoothstep(mix(0.18,0.10,aridg),mix(0.62,0.46,aridg),drain)
               *(1.0-smoothstep(2400.0,3400.0,zp)*plateauw);
    nx+=dE*(carve*2.6+trunk*1.4)*(1.0-gCv); ny+=dN*(carve*2.6+trunk*1.4)*(1.0-gCv);
    /* THE RIVERS CUT THE RANGES THEY CROSS (3.29). The gullies the erosion
       relief grows know the slope and nothing of the drainage, so on a high
       plateau, whose slope is slight and wanders, they drew as short parallel
       strokes that led nowhere. The routed rivers are a real tree: every line
       runs to the sea, and joins at the angle water joins. So ground near one
       falls toward it, more steeply the rougher the country, and the gullies'
       own light gives way to it there. */
    {
      vec2 rv=mixf<0.5 ? rivAt(surfA,wA(uv+rwarp*0.35)) : rivAt(surfB,wB(uv+rwarp*0.35));
      if(rv.x<22.0 && gPxKm<9.0 && gCv<0.5){
        float hill=smoothstep(0.08,0.34,rug), wv=5.5+2.2*rv.y, x=max(rv.x-0.5-0.5*rv.y,0.0)/wv;
        float wall=x*exp(0.5-0.5*x*x)*hill*(1.0-smoothstep(5.0,9.0,gPxKm));
        nx=nx*(1.0-0.45*wall)-gRivG.x*0.85*wall; ny=ny*(1.0-0.45*wall)+gRivG.y*0.85*wall;
        col*=1.0-0.07*hill*exp(-x*x*3.0)*(1.0-smoothstep(5.0,9.0,gPxKm))*thruIce;     // the floor lies in shade and holds what soil there is
      }
    }
    /* ...and the perturbation itself grows as the camera closes. The amplitude
       was tuned at continental zoom, where it is a texture; up close it is
       the TERRAIN, competing with a 35 km base slope that has none of its own
       detail. Scaling by the pixel footprint keeps every wide framing exactly
       as verified while letting a close pass read as dissected ground. */
    /* FLAT GROUND CARRIES HALF THE TEXTURE IT WAS GIVEN. Measured against
       Blue Marble over a 30-degree Sahara box: the real thing has a high-pass
       sigma of 8.74, and we drew 17.72 -- twice the texture, at half the
       organisation (coherence 0.125 against 0.240). An erg is smooth and
       lineated; what we put there was isotropic grain at full amplitude
       because the existing rug gate bottoms out at 0.36 and never goes lower.
       Fade it further on genuinely flat ground, which is where the reference
       is quietest and where isotropic noise reads most obviously as noise. */
    float flatq=1.0-smoothstep(0.14,0.46,rugC);
    /* Under an ice sheet none of this is the surface (3.16): the grain, the
       drainage carved into the bed, the atlas, dissection and dune relief all
       belong to ground the ice covers; nunataks keep theirs. */
    nrm=normalize(nrm+vec3(nx,ny,0.0)*(0.36+0.50*rug)*(1.0-0.70*flatq)*(1.0+0.55*closeG)*thruIce);
  } else {
    vec3 nB=nrm, cB=col;
    /* ABYSSAL-HILL FABRIC -- the sea floor's answer to the land's relief grain.
       Real ocean floor is corrugated: long, low hills 2-5 km across, elongated
       ~4:1, running PARALLEL to the spreading ridge (perpendicular to the plate
       motion that made them). At 20 km per pixel they sit far below the shipped
       bathymetry, so they cannot be baked -- and baking them as fixed sine
       lines is exactly what turned the old floor into a grid of straight
       ridges. Here they are grown procedurally from the baked ocean-structure
       field: gb is the frozen-in spreading direction, r the crustal age. We
       tilt the SHADING normal across the ridge and suppress the along-ridge
       slope, so noise reads as ridge-parallel lineations -- wavy and broken,
       not a repeating wave. Young crust near the ridge is sharp; old crust is
       smoothed as sediment buries it. Nothing here touches the height field, so
       the coastline and the baked large structure (ridges, fracture zones,
       plateaus, seamounts) are untouched. */
    vec3 ocn = mix(texture2D(oceanA,wA(uv)).rgb, texture2D(oceanB,wB(uv)).rgb, mixf);
    /* THE ACROSS-RIDGE COORDINATE, COMPANDED. It has to be smooth, because the
       fault fabric below is a periodic function of it and will faithfully draw
       whatever structure it contains. Shipped LINEARLY over 75 degrees it was
       not: one 8-bit level was 0.29 deg against a 0.176 deg texel, so the field
       arrived as a staircase of flat terraces and the fault set drew the terrace
       CONTOURS -- a right-angled circuit-board maze. Five taps of blur hid it at
       the cost of the detail it was there to carry.

       seafloor.py now ships log(1 + d/2.5) instead, so the levels are spent near
       the axis: the step is 0.034 deg there, five times FINER than a texel, and
       widens to a degree only out in the far field where pelagic sediment has
       buried the fine fabric anyway. The staircase is gone at its source and one
       tap is enough. R is the companded coordinate, uniformly quantised, and so
       it -- not the decoded distance -- is what every periodic term below is
       keyed to; that way the fault spacing widens with age exactly as the
       resolvable fabric does. */
    /* CO_K must match seafloor.CO_K exactly -- it is the constant that decodes
       the shipped coordinate, and a mismatch silently rescales the whole sea
       floor. It changed when the coordinate became AGE rather than distance:
       ocean crust does not survive past ~190 Myr, which at 30 km/Myr is 51.3
       degrees of spreading, so full scale dropped from 75 to 52 and the step at
       the axis with it, to 0.030 deg -- 3.4 km, which is abyssal-hill spacing. */
    float CO_D0=2.5, CO_K=3.0819;
    float crustCo = mix(texture2D(oceanA,wA(uv)).r, texture2D(oceanB,wB(uv)).r, mixf);
    float distDeg = CO_D0*(exp(crustCo*CO_K)-1.0);    // true degrees from the axis
    float crustAge = clamp(distDeg/52.0, 0.0, 1.0);   // 0 at the axis, 1 on the oldest surviving crust
    vec2 spr = ocn.gb*2.0-1.0;                        // spreading dir (east,north)
    float aniso = clamp(length(spr)*1.5, 0.0, 1.0);
    /* FADE THE FABRIC BY PIXEL FOOTPRINT (user: the sea floor looks great up
       close, and at wide zoom has "an unnatural accordion-like effect").

       The fabric is combed along the spreading direction at a fixed WORLD
       wavelength of a few kilometres. Once a pixel is wider than half that, it
       aliases, and an aliased directional comb is not noise -- it is a moire,
       which reads as regular nested corrugations. Band-passing the wide render
       showed exactly that, and forcing aniso to zero removed it completely
       while leaving the real seamount chains untouched. That pair is what
       calibrated everything below.

       gFineFade could not do this job: it floors at 0.15, feeds a dozen other
       systems, and at these framings it is already saturated -- three different
       fade windows through it returned byte-identical numbers, which is a stuck
       knob, not a null. So the fabric gets its own term.

       Measured as rms against the fabric-off render, same geography, two zooms:

         fade window     close 1.4   wide 2.2   kept close   left wide
         none                8.026      3.823        100%        100%
         0.75..1.40          4.977      0.164         62%          4%
         0.90..1.50          6.609      0.125         82%          3%
         1.10..1.70          7.897      0.127         98%          3%

       1.10..1.70 keeps the close-zoom look intact and takes the accordion out
       of the wide view. Below 0.90 it starts eating the thing the user likes. */
    aniso *= 1.0-smoothstep(1.10,1.70,sfoot);  // 0 where undefined / plateau
    float deepw = smoothstep(-750.0,-2400.0,z);       // fade off the shelf into abyss
    /* BENDING FAULTS (3.19). A plate bending into a trench cracks along its
       outer wall and rise into horsts and grabens parallel to the axis, with
       throws of hundreds of metres -- the strongest lineation on a trench chart
       -- and the wedge on the landward wall is ridged the same way by its
       thrusts. They CUT ACROSS the abyssal fabric rather than bending it: a
       first version rotated the fabric toward the trench, and two line fields
       90 degrees apart cannot be blended -- the grain flipped along a contour
       parallel to the trench, a ruled seam. So the fault set is its own term
       (below), the abyssal grain quietens under it, and where both are
       present they cross, as they do on a chart. */
    float trF=0.0, trSd=0.0;
    if(gTrW>0.001){
      trSd=gTrS+trBow(gTrS);
      // the window on the SHIPPED distance, clear of the band's 70 km landward
      // edge (on the bowed one it reached that edge and was cut off there)
      trF=gTrW*gTrRel*smoothstep(-60.0,-25.0,gTrS)*(1.0-smoothstep(60.0,100.0,gTrS))
         *smoothstep(-2000.0,-3400.0,z)*(1.0-smoothstep(1.10,1.70,sfoot));
    }
    /* CRUSTAL AGE as tone -- OUTSIDE the fabric branch below. The depth ramp is
       compressed between 3 and 5 km, so without this the whole spreading system
       reads as one flat blue; lightening the youngest crust makes the age bands
       legible. It lives out here because it must not depend on the fabric gate:
       anything inside that branch which does not scale with aniso switches on
       and off at the threshold, which is what made features pop in and out. */
    /* Gentler than it was. The reference for this is Google Earth's ocean,
       and below the shelf break that carries almost NO colour variation -- the
       whole abyss is one blue-violet and every bit of the detail you see is
       hillshade. We had it the other way round: broad tonal bands by crustal
       age, and fine texture too faint to read against them. Tone down the
       banding so it stops competing, and put the contrast into the relief. */
    /* Down again, to 0.06. The depth ramp above already lifts young crust,
       because young crust IS shallower -- this term was adding a second,
       independent age band on top of it, and two broad tonal fields over the
       same basin is exactly the >250 km excess the spectrum showed. */
    /* REMOVED (iteration 136). The comment above already argued this term is a
       second broad tonal field over the same basin as the depth ramp, and the
       measurement agrees: switching it off drops the >250 km variance share
       from 0.52 to 0.40 and changes the depth span by 0.03. It was spending
       0.12 of the ocean's broad-tone budget and buying no depth contrast, on a
       quantity the reference sets at 0.48. That freed budget is spent on the
       ramp below instead, where it does encode depth. */
    col *= 1.0;
    // Gate only to skip work where there is provably nothing to draw. Every
    // term inside now scales with aniso, so crossing it changes nothing visible.
    if(aniso*deepw > 0.003 || trF > 0.003){
      vec2 sN = spr/max(length(spr),1e-3);            // across-ridge unit (E,N)
      // local tangent frame on the sphere, to step the noise along real bearings.
      // dirFromUv puts the pole axis on +Y (y = sin lat), so east and north are
      // taken about THAT axis -- getting this wrong rotates the whole grain off
      // the true spreading direction. Near the poles cross()->0, but amp*polecap
      // is ~0 there anyway; the epsilon fallback just avoids a normalize(0).
      vec3 pax = vec3(0.0,1.0,0.0);
      vec3 e3 = cross(pax, sdir); float el = length(e3);
      e3 = el>1e-4 ? e3/el : vec3(1.0,0.0,0.0);        // east-ish (sign is immaterial here)
      vec3 n3 = cross(sdir, e3);                        // toward the pole (north-ish)
      /* The trench's axis distance as a gradient in THIS frame (e3 points
         west): differences along e3 and n3, so no sign convention can mirror
         it. km of axis distance per radian of arc. */
      vec2 trN=vec2(0.0);
      if(trF>0.003){
        float dq=0.2/180.0*PI;
        vec2 u1=uvFromDir(normalize(sdir+e3*dq))-uvFromDir(normalize(sdir-e3*dq));
        vec2 u2=uvFromDir(normalize(sdir+n3*dq))-uvFromDir(normalize(sdir-n3*dq));
        u1.x-=floor(u1.x+0.5); u2.x-=floor(u2.x+0.5);
        trN=vec2(dot(gTrG,u1),dot(gTrG,u2))/(2.0*dq);
      }
      vec3 across3 = normalize(sN.x*e3 + sN.y*n3);     // along spreading = across ridge
      vec3 along3  = normalize(-sN.y*e3 + sN.x*n3);    // along the ridge

      /* FRACTURE ZONES, READ OFF THE SHIPPED AGE FIELD RATHER THAN SHIPPED.
         The obvious way to get these into the shader is a fourth channel on
         _o, and it is the wrong way: the signal is already in the R channel we
         send, because a fracture zone IS an age offset. Two pieces of crust of
         quite different age sit side by side along a line, so stepping ALONG
         the isochron and differencing the age spikes on a scar and is near zero
         everywhere else. That is exactly what oceanage._derive computes in the
         pipeline; doing it here costs four texture reads and no bytes at all.

         It has to be a finite step, not a derivative. The tangential component
         of a gradient is identically zero, so projecting the age gradient onto
         the isochron direction returns nothing -- a step is only visible across
         a baseline wide enough to straddle it. 0.9 degrees, the same as the
         pipeline uses.

         Scaled against how fast age changes ACROSS the isochron over the SAME
         baseline, and measured rather than assumed. The analytic rate --
         2L/(K*(D0+d)) for the companded coordinate -- looks equivalent and is
         not: it presumes the nominal 30 km/Myr everywhere, so anywhere the real
         spreading was slower the ordinary across-isochron change exceeds it and
         the ratio reports a scar. Checked against the equatorial Atlantic, that
         version lit up every continental margin and almost none of the actual
         fracture zones. Four more texture reads buy the real denominator, and
         then the ratio means what it says: on ordinary crust the two changes
         are comparable, on a scar the along-isochron one is far larger. */
      float FZL = 0.9/180.0*PI;
      vec2 uvA = uvFromDir(normalize(sdir+along3*FZL));
      vec2 uvB = uvFromDir(normalize(sdir-along3*FZL));
      vec2 uvC = uvFromDir(normalize(sdir+across3*FZL));
      vec2 uvD = uvFromDir(normalize(sdir-across3*FZL));
      float cA = mix(texture2D(oceanA,wA(uvA)).r, texture2D(oceanB,wB(uvA)).r, mixf);
      float cB = mix(texture2D(oceanA,wA(uvB)).r, texture2D(oceanB,wB(uvB)).r, mixf);
      float cC = mix(texture2D(oceanA,wA(uvC)).r, texture2D(oceanB,wB(uvC)).r, mixf);
      float cD = mix(texture2D(oceanA,wA(uvD)).r, texture2D(oceanB,wB(uvD)).r, mixf);
      /* Two guards, both for the same singularity. The denominator is a
         SYMMETRIC difference across the isochron, and at the spreading axis age
         is a minimum -- the two samples come back nearly equal, the ratio blows
         up, and the detector paints the ridge crest as one continuous scar
         thousands of km long. Floor it at a third of the nominal rate so it
         cannot vanish, and fade the whole thing in past a couple of degrees
         from the axis, where a fracture zone stops being an active transform
         between two ridge segments and becomes the frozen trace this is for. */
      float fzFloor = 0.33*1.8/(CO_K*(CO_D0+distDeg));
      float fzone = clamp(abs(cA-cB)/(2.5*max(abs(cC-cD),fzFloor)) - 0.35, 0.0, 1.0)
                  * smoothstep(1.5,5.0,distDeg) * aniso * deepw;
      // two octaves, slope taken mostly ACROSS the ridge (cheap forward diffs)
      // Three octaves of slope, measured mostly ACROSS the ridge (cheap forward
      // diffs). The finer octaves keep the fabric crisp as you zoom in -- the
      // hills are synthesised per pixel, so there is no resolution limit.
      /* ANISOTROPIC SAMPLING DOMAIN -- what actually makes the grain lineate.
         Taking directional derivatives of ISOTROPIC noise emphasises one
         direction's slope but leaves the features themselves round, so the
         floor came out as dapple rather than the fine combed corrugation a real
         abyssal plain shows. Stretch the DOMAIN instead: crustAge is a monotone
         across-ridge coordinate, so advancing the noise coordinate with it makes
         the field vary fast ACROSS the axis and slowly ALONG it, drawing every
         hill out into an axis-parallel ridge. The step is far finer than the
         shipped field, which is the point -- hills are 2-5 km and the field
         cell is 20 km, so this detail can only exist per-pixel. */
      /* crustAge is really NORMALISED DISTANCE FROM THE RIDGE (0 at the axis,
         1 at 75 degrees out) -- see seafloor.py. One radian across the ridge
         therefore advances it by 57.2958/52 = 1.1018, which is the constant the
         two domain stretches below are built on. */
      /* The marine-geophysics description of this surface is a VON KARMAN /
         band-limited FRACTAL: mean squared elevation rising with scale, a
         power-law spectrum, and about 5:1 anisotropy above a few hundred
         metres, produced by normal faults whose throw and spacing follow
         scaling laws. So the right model is many octaves across the whole
         visible band, not a couple -- too few octaves is exactly why the floor
         read as bland. Five here, amplitude falling ~0.55 per octave.

         Anisotropy comes from the DOMAIN, not from scaling one gradient down:
         a base rate of 46 per radian plus 300*ACR = 229 from the age stretch
         gives 275 across against 46 along, i.e. 6:1 -- in the observed range.
         Because the field itself is elongated, its along-axis gradient is
         already ~1/6 of the across one and must NOT be scaled again. */
      float ACR=1.1018;
      /* Keyed to the COMPANDED coordinate, not the decoded distance. The two
         differ in exactly the way that matters: one 8-bit level advances the
         companded coordinate by 1/255 everywhere, so the domain advances by a
         fixed fraction of a noise period per level and can never terrace --
         whereas keying to distance would advance it fifty times faster in the
         far field than at the axis, and the far field is where the old maze
         was worst. The rate below is set so a level moves the domain about a
         quarter of a period, comfortably inside what interpolation smooths. */
      float ac=crustCo*70.0;
      float fstep=0.24/2048.0*PI;                     // ~2.3 km, the hill scale
      float acS=degrees(fstep)/((CO_D0+distDeg)*CO_K)*70.0;   // ac advance over that step
      /* The stretch is carried along a FIXED world axis, not along across3.
         Displacing the sample by across3*ac moves it tens of domain units along
         a direction that itself wobbles with the shipped direction field, so a
         fraction of a degree of wobble threw the sample a whole noise period
         and scrambled the elongation into isotropic crumple. Only the SCALAR ac
         has to encode "how far across the ridge" -- and it does, being a
         monotone function of distance to the ridge. Anisotropy still comes out
         right: moving across the ridge advances ac fast, moving along it does
         not. It does fall off with range, because the companded coordinate
         does; the pelagic band-limit below is the answer to that. */
      vec3 SAX=vec3(0.0,0.0,1.0);
      vec3 q0=sdir*46.0 + SAX*ac;
      vec3 qa=(sdir+across3*fstep)*46.0 + SAX*(ac+acS);
      vec3 ql=(sdir+along3 *fstep)*46.0 + SAX*ac;
      /* PELAGIC MANTLING, as a band-limit rather than as a fade. Far from the
         axis the domain stretch necessarily weakens -- the coordinate advances
         ever more slowly with distance -- so out there the fractal stops being
         a ridge-parallel grain and becomes isotropic dapple laid over the whole
         basin. Rather than fight that, model what actually happens: pelagic
         ooze accumulates with age and buries the SHORT wavelengths first, so
         old floor keeps its long swells and loses its fine texture. Killing the
         fine octaves with distance is therefore both the right physics and the
         cure for the dapple, and it leaves the true abyssal plain looking like
         one -- broad, calm and nearly featureless, which is what a real plain
         a thousand kilometres from a ridge looks like on a chart. */
      float sedq = 1.0-0.50*smoothstep(6.0,34.0,distDeg);
      vec2 ow=abyssLod(length(fwidth(q0)))*sedq;      // domain units per screen pixel
      float n0=abyssFbm(q0,ow), na=abyssFbm(qa,ow), nl=abyssFbm(ql,ow);
      float sAcross=(na-n0);
      float sAlong =(nl-n0);
      vec2 sUV = vec2(sN.x, -sN.y);                     // across-ridge, in uv basis
      vec2 rUV = vec2(sN.y,  sN.x);                     // along-ridge,  in uv basis
      /* Halved. This fractal is ISOTROPIC in character -- it is a stretched
         domain, and the stretch decays with range -- so out in the far field it
         contributes grit rather than grain, which is where our excess below
         12 km was coming from. licGrad carries that band now, so the fractal is
         demoted to a roughening of it. */
      vec2 gUV = (sUV*sAcross + rUV*sAlong)*0.30*uDbg.x*gFineFade;

      /* FAULT-CONTROLLED FABRIC -- the mechanism, not an imitation of it.
         Abyssal hills are not noise. They are TILTED FAULT BLOCKS: parallel
         normal faults cut at the ridge axis, then carried outward on the plate
         unchanged. That is why a real chart shows long continuous parallel
         combing, and why a noise gradient -- however well tuned -- can only ever
         give disconnected wavy blobs. So model the fault set directly: a
         quasi-periodic profile in the ACROSS-RIDGE coordinate, which crustAge
         already is, wandering slowly ALONG the axis so the whole set bends
         together the way real fabric does instead of ruling straight lines.

         The profile is skewed rather than sinusoidal because a fault block has
         a long back-slope and a short steep scarp, and it is built from two
         cosines so it stays band-limited and anti-aliases with everything else.
         Three self-similar sets: a coarse one that carries the look at globe
         zoom and two finer ones that fade in as you approach it. */
      vec3 wq = sdir*22.0 - SAX*(crustAge*(22.0/ACR)*0.92);
      // Gentle: a fault set bends along its length, it does not meander. Above
      // about half a cycle the wander scrambles the parallelism it is meant
      // to soften and the fabric goes back to looking marbled.
      float wander = (vnoise3(wq)-0.5)*0.42 + (vnoise3(wq*2.7+9.0)-0.5)*0.18;
      /* EN-ECHELON BREAKUP. Real abyssal hills are 10-20 km long, not ruled
         lines: each fault dies out and is taken up by another offset a little
         along strike. Jittering the phase with a field that varies mainly DOWN
         the axis is what produces that -- each hill segment sits a fraction of
         a wavelength off its neighbour, so the set stays parallel but stops
         being a comb. Position-derived and therefore exact, which matters
         because it is the one part of the fabric that must stay sharp after
         the shipped coordinate has run out of levels. */
      float jit = licN(sdir, along3, 318.0, 0.00118) - 0.5;
      /* BOUND THE MODULATION INDEX. A phase-modulated band pattern stays a band
         pattern only while the perturbation's gradient stays BELOW the
         carrier's. Past that the iso-phase lines close on themselves and the
         fabric stops being combing and becomes marbling -- concentric loops,
         like contours on a topographic map.

         That is not a tuning problem, it is arithmetic, and the far field was
         well over the line: the carrier here is the companded coordinate, whose
         gradient falls off as 1/(2.5+d) by construction, while the wander's does
         not fall off at all. They cross at about 13 degrees from the axis, and
         a basin the size of Panthalassa is almost entirely beyond that -- so
         essentially the whole open ocean was marbled.

         Capping the perturbation by the ratio is the correct local fix and it
         is what is done here. But note what it exposes: a coordinate whose
         gradient decays with range cannot carry uniform fabric to the far
         field, and real sea floor DOES carry uniform fabric to the far field --
         abyssal hills stay about 5 km apart from the axis to the trench,
         because they are cut at a roughly constant spreading rate. Only their
         AMPLITUDE decays, as sediment buries them. Distance-to-the-present-
         ridge conflates the two; crustal age does not, and that is the real
         reason the coordinate has to change. See the note in seafloor.py. */
      float carrier = 40.0/((CO_D0+distDeg)*CO_K);    // cycles per degree in phA
      float mcap = clamp(carrier/0.70, 0.0, 1.0);
      wander *= mcap;
      jit *= mcap;
      /* FRACTAL THROW. Fault populations follow a power law -- a few large
         scarps and very many small ones -- so a set of uniform amplitude reads
         as corduroy however well it is shaped. Modulating the throw along
         strike with the same slow field that bends the set gives the range its
         variety: a rugged panel here, a subdued one there, which is what makes
         a real chart look like terrain rather than texture. */
      float thrw = 0.45 + 0.95*vnoise3(wq*0.55+21.0);
      /* THREE SELF-SIMILAR ORDERS, keyed to the companded coordinate so a
         quantisation level advances each phase by a fixed fraction of a cycle
         no matter how far out the fragment is. At the axis they come out at
         about 24, 7.6 and 3.6 km -- observed abyssal-hill spacing is 2-5 km --
         and they widen with distance exactly as the shipped precision and the
         real, sediment-mantled fabric both do. The two finer sets also fade
         out past the range where one level is still finer than a texel, since
         beyond that the field genuinely cannot hold them. */
      /* TWO ORDERS, not three, and both kept ABOVE the band the reference
         actually shows. Measured on the Google Earth frames at 1.6 km/px, the
         engraving's energy sits at 12-30 km (31-41% of the spectrum) with only
         2-6% below 12 km; ours had 12-24% below 12 km, which is what made it
         read as hard speckle rather than as terrain. The 268-cycle set was 3.6
         km at the axis -- entirely under the reference band, and past a few
         degrees out it aliased and then had to be faded away again. It is gone;
         the grain that band needs comes from licGrad below, at a wavelength
         that does not drift with age. */
      /* CONFINED TO FRESH CRUST, and the reason is the wavelength rather than
         the precision. Keyed to the companded coordinate, phA's spacing is
         40/((D0+d)*K) cycles per degree: 21 km at the axis, 90 km by ten
         degrees out, 190 km by twenty. Abyssal hills are 2-8 km. So beyond a
         few degrees this stopped being a fault set and became a system of
         enormous wandering ridges -- and that, isolated by switching it off at
         globe zoom, is exactly the squiggle maze that has been read as
         "marbling" through several rounds. It is not a modulation-index problem
         out there; the carrier itself is wrong by an order of magnitude.

         Where it IS right is on young crust, within a few degrees of the axis,
         which is also the only place the shipped coordinate resolves it and the
         only place real scarps are unmantled and sharp. Keep it there and let
         licGrad, whose spacing does not drift, carry the rest of the ocean. */
      float pxa = max(fwidth(crustCo), 1e-6);
      float nearw = 1.0-smoothstep(2.5,8.0,distDeg);
      float phA = crustCo*40.0  + wander;
      float phB = crustCo*126.0 + wander*2.6 + jit*0.55;
      float wA = 1.0-smoothstep(0.20,0.55, pxa*40.0);
      float wB = (1.0-smoothstep(0.20,0.55, pxa*126.0))*nearw;
      // Skewed, not sinusoidal: a fault block has a long back-slope and a short
      // steep scarp. Built from two cosines so it stays band-limited.
      float faultSlope = wA*(cos(6.2831*phA)+0.45*cos(12.566*phA+1.1))
                       + wB*0.55*(cos(6.2831*phB)+0.45*cos(12.566*phB+1.1));
      /* Only where the shipped coordinate genuinely resolves the set. Beyond
         that these ARE the marbling: a carrier whose wavelength has grown to
         hundreds of kilometres, phase-modulated by a wander that has not, which
         is the arithmetic that closes iso-phase lines into loops. Retire them
         with range instead of capping the modulation and keeping the loops. */
      gUV += sUV*(faultSlope*0.13*thrw*nearw)*uDbg.y;

      /* R now carries BOTH causes of burial -- pelagic ooze accumulating with
         age, and the turbidite wedge off a nearby continent -- so this one term
         takes the fabric from sharp on young mid-ocean crust down to nearly
         featureless on an abyssal plain against a margin, which is what those
         plains actually look like. Floor it low, not at a third.
         (Declared HERE, above the fracture zones, because they need it too --
         using it earlier than this is what left the globe black.) */
      /* Old crust is smoother, but nowhere near featureless: pelagic ooze
         accumulates only a few hundred metres over 100 Myr, which mantles
         abyssal hills without burying them -- the old Pacific still shows its
         whole fabric on a real chart. A floor of 0.16 wiped it out and left the
         deep basins glassy. The genuinely flat places are the turbidite plains
         against a margin, and those are handled by aniso, which seafloor.py
         fades to nothing under the sediment wedge. */
      /* Floored at 0.68, not 0.45. Pelagic clay accumulates a few metres per
         million years, so 100 Myr of it is a couple of hundred metres against
         abyssal hills of 100-300 -- mantling, not burial, and the reference
         shows full fabric on crust that old (its western South Atlantic tile is
         ~120 Myr and combs as hard as the ridge flank). The genuinely smooth
         places are turbidite plains against a margin, which is a SEDIMENT
         SUPPLY effect rather than an age one, and that arrives separately
         through aniso -- seafloor.py fades the direction field to nothing under
         the wedge. Fading by age as well was counting the same burial twice and
         wiping the fabric off half the open ocean. */
      float rough = mix(1.0, 0.68, smoothstep(0.05,0.70,crustAge));

      /* THE ABYSSAL GRAIN, at a wavelength that does not drift with age.
         F=500 per radian is a 12.6 km cell and F=950 a 6.6 km one, which puts
         both orders inside the 12-30 km band the reference carries and leaves
         the sub-12 km band -- where ours had three to five times too much
         energy -- almost empty. The smear is 1.5/F of a radian each way, so the
         hills come out about 4:1 and 60-80 km long, which is what an abyssal
         hill province looks like on a chart.

         The probe h is half a wavelength: a centred difference at that spacing
         is the corrugation's own slope rather than a sample of a finer field,
         so this stays band-limited instead of aliasing when zoomed out. */
      /* Bend the smear. Taken along a direction that is constant over the ~20 km
         the shipped field resolves, the grain came out as ruled corduroy --
         parallel ribs of even spacing running unbroken across a whole basin.
         A real isochron is not straight: the ridge that cut it was segmented,
         and the fabric bends with it. One noise, varying over ~210 km, rotates
         the smear by up to about twelve degrees, which is enough to break the
         ribs into finite, gently curving hills without loosening the
         parallelism that makes them read as fault blocks at all. */
      float bend=(vnoise3(sdir*30.0+3.7)-0.5)*0.42;
      vec3 sm3=normalize(along3 + across3*bend);
      /* THREE ORDERS, power-law, because the surface is a von Karman fractal
         and not a single wavelength. Two orders gave a spectrum narrow enough
         to read as ribbing -- evenly-spaced ribs of one size, which no chart
         shows. Real abyssal-hill terrain has hills of every size over about a
         decade, and it is the LARGE ones that give a basin its provinces and
         its sense of being terrain rather than texture.

         25 km, 12.6 km and 6.6 km, with amplitude going as roughly the square
         root of wavelength -- the von Karman exponent for this surface -- so the
         coarse order leads. Each order carries its own smear length in
         proportion, which is what keeps the aspect ratio constant across them
         instead of making the fine orders rounder than the coarse. */
      /* Shorter hills, and the reference asked for it twice over. With the
         finer elevation grid carrying the large scales, our local coherence had
         climbed to 0.63-0.67 against the reference's 0.40-0.50 -- our grain is
         now MORE lineated than the real sea floor -- while the spectrum showed
         32-36% at 30-80 km against 25-39% and only 15-22% at 12-30 against
         32-41%. Both readings say the same thing: the hills are too long.
         S = 0.55/F puts the kernel inside +-0.8 of a noise cell, about 2.3:1,
         which moves energy down into the band the reference carries most of and
         brings the coherence back to what a real abyssal-hill province shows. */
      /* 950 per radian: a 6.7 km cell, so the three orders come out at 13.4,
         6.7 and 3.5 km. Set by measuring the reference's texture elements
         against ours at the SAME pixel scale rather than by the radial band
         split, which mixes an anisotropic feature's length into its width and
         had been reading our grain as finer than it looked. Side by side at
         1.6 km/px the reference's elements are 4-8 px and ours were 12-20:
         two and a half times too coarse, which no amount of amplitude tuning
         would have shown up as anything but "too strong". */
      float HF=950.0, HS=0.40/950.0;
      /* Probe at 0.35 of a cell rather than 0.5. A centred difference is a
         low-pass as well as a derivative, and at half a cell it was rounding
         the hills into soft blobs where the reference's read as crisp
         engraving. */
      float gr0=licGrad(sdir, sm3, across3, HF*0.5, HS/0.5, 0.35/(HF*0.5));
      float gr1=licGrad(sdir, sm3, across3, HF,     HS,     0.35/HF);
      float gr2=licGrad(sdir, sm3, across3, HF*1.9, HS/1.9, 0.35/(HF*1.9));
      /* Anti-alias by the same rule as the fbm octaves: an order finer than the
         screen pixel can only shimmer. fwidth on the sphere direction gives
         radians per pixel directly. */
      float radpx=length(fwidth(sdir));
      /* Faded out by radpx*F = 0.45, not 0.75. A noise cell is 1/F radians, so
         it needs radpx*F <= 0.5 just to span two pixels -- and an order drawn at
         one pixel a cell does not add detail, it aliases. At the old threshold
         the middle order survived to 1.3 px at globe zoom, and because the
         fabric can tilt the normal past thirty degrees the hillshade then swung
         between its floor and its ceiling on neighbouring pixels: measured, a
         0.55 brightness ratio in two-pixel blobs, which is exactly the dark
         speckle that stippled the deep basins from orbit. */
      float gw0=1.0-smoothstep(0.18,0.45, radpx*HF*0.5);
      float gw1=1.0-smoothstep(0.18,0.45, radpx*HF);
      float gw2=1.0-smoothstep(0.18,0.45, radpx*HF*1.9);
      /* Amplitude, NOT spacing, is what age takes away: pelagic ooze mantles
         the hills, it does not stretch them. rough carries the age term and
         sedq the turbidite wedge, so a young flank combs hard and an abyssal
         plain against a margin goes quiet -- with the SAME wavelength on both,
         which is the whole point of keying spacing to position. */
      /* TWO THINGS SEPARATE FABRIC FROM CORDUROY, and both are physical.

         First, a fault population is not uniform in throw. Rugged panels sit
         beside subdued ones at province scale, and an even amplitude across a
         whole basin is what makes ruled lineation read as cloth. thrw is
         already that field -- slow, position-derived, about a 500 km cell -- but
         mapped linearly it only spanned 1.9:1. Raised to a power it spans about
         7:1, which is nearer a power-law throw distribution and gives the quiet
         panels somewhere to be quiet.

         Second, a fault block is ASYMMETRIC: a long gentle back-slope against a
         short steep scarp, because that is what a rotated block bounded by a
         normal fault looks like in section. Weighting the two signs of the
         across-axis slope differently reproduces it for nothing, and it is what
         turns a sine-like ripple into something with a recognisable summit and
         a shadowed face -- the difference between the reference's discrete
         hills and a uniform ribbing. (rough is applied once, in amp.) */
      /* SPREADING RATE SETS THE ROUGHNESS, and we already ship the field that
         measures it. This is the largest single control on abyssal-hill relief
         in the real ocean: a slow ridge (the Atlantic, ~20 mm/yr) builds a deep
         axial valley and throws fault scarps of several hundred metres, while a
         fast one (the East Pacific Rise, 100+) has no valley at all and leaves
         a floor so smooth that charts of it look almost blank. Half the reason
         our fabric read as a uniform brushed texture is that it had no such
         variable -- every basin was equally rough, whereas the reference's
         quiet ground and rough ground are laid out by geology.

         The measurement is free. distDeg = D0*(exp(co*K)-1), so
         d(distDeg)/d(co) = K*(D0+distDeg); and fwidth(co)/radpx is d(co) per
         radian of position, both already computed for the anti-aliasing. Their
         product is how fast the crust ages away from the axis, in degrees of
         age-distance per degree of ground -- which is 1 at the nominal 30 km/Myr,
         above 1 where spreading is slower, below where it is faster. */
      float coGrad = fwidth(crustCo)/max(radpx,1e-7)*0.0174533;   // d(co) per degree
      float spreadRel = clamp(CO_K*(CO_D0+distDeg)*coGrad, 0.35, 2.6);
      float rate = clamp(0.55+0.62*spreadRel, 0.45, 1.75);
      /* Two scales of throw variation, not one. thrw runs at about 500 km and
         sets which PROVINCE is rugged; within a province the individual hills
         still have to differ, and a single slow field left them all the same
         height -- which is most of what made the grain read as brushwork rather
         than as terrain. An 85 km term does that, and it is the scale on which
         a real fault population varies along strike. */
      float panel = pow(clamp(thrw/1.40,0.0,1.0), 1.8)*rate
                  * (0.45+1.10*vnoise3(wq*3.4+7.3));
      /* AND THE SAME VARIABLE SETS THE SPACING, not just the amplitude. A slow
         ridge builds large, widely-spaced blocks -- the Mid-Atlantic's fabric
         is coarse and high-standing -- while a fast one leaves small, closely
         set hills, which is why East Pacific Rise flanks look finer as well as
         flatter. Tilting the balance between the three orders with spreadRel
         gives the ocean provinces of different GRAIN SIZE, and that is most of
         what still separated a synthesised fabric from a surveyed one: ours had
         one hill size everywhere, varying only in how hard it was pressed.

         Free, because spreadRel is already derived above from the age field's
         own gradient -- the same measurement, used for the second thing it
         actually controls. */
      float sr = clamp((spreadRel-0.6)/1.6, 0.0, 1.0);      // 0 fast, 1 slow
      float gsum = gr0*(0.42+0.72*sr)*gw0
                 + gr1*gw1
                 + gr2*(0.30-0.20*sr)*gw2;      // finer now, so weighted down
      gsum = gsum<0.0 ? gsum*1.45 : gsum*0.70;
      /* 3.33: PRESSED FAR LESS, AND NOT ALONE. Close in, this one grain at this
         strength drew every basin as woven cloth, two tones and one size. A
         sea floor seen from above is mostly smooth ooze: long low swells along
         the isochrons lead, 60 and 28 km apart, and the hills are a fine tooth
         on them, strong only in the rough provinces. */
      float gb0=licGrad(sdir, sm3, across3, 105.0, 0.55/105.0, 0.35/105.0);
      float gb1=licGrad(sdir, sm3, across3, 230.0, 0.55/230.0, 0.35/230.0);
      float calm=mix(0.16,1.0,smoothstep(0.42,0.70,vnoise3(wq*1.1+21.0)));
      gUV += sUV*(gsum*mix(2.1,3.6,smoothstep(3.0,9.0,gPxKm))*calm + gb0*1.5 + gb1*1.7*(0.4+0.6*calm))*(0.18+0.95*panel)*uDbg.x;

      /* FLOWLINE CORRUGATION -- the fracture-zone scale, with the anisotropy
         REVERSED so these features run down the plate's path rather than along
         the ridge. Together with the fabric above it gives the sea floor the
         cross-grain a real chart shows.

         Note what this deliberately does NOT do: pick out CONTOURS of that
         field. Contouring a value-noise field draws closed loops that follow
         the noise lattice, so it produced a maze of angular squiggles all over
         the ocean (and through the sea ice above it) -- and because its tone
         term did not scale with aniso, it popped on and off at the fabric
         gate. Taking the field's GRADIENT instead yields smooth elongated
         swells and troughs, which is what the sea floor actually has.

         Cancellation is deliberately partial (0.86): exact cancellation makes
         unnaturally perfect parallel lines, while leaving a little residual
         lets each corridor wander, as real fracture zones do. */
      float FZF=150.0;
      /* The cancellation has to be keyed to true DISTANCE, not to the companded
         coordinate, because it only works if it advances at the same rate as
         the domain does -- and true distance is the one quantity whose shipped
         steps grow with range. So retire it beyond about 30 degrees, where a
         level is several noise periods wide and holding on to it would put back
         exactly the terracing this round removed. Nothing is lost: real
         fracture zones out there are baked into the elevation field by
         seafloor.py, and this term is the extra corrugation between them. */
      float fzk=0.86*(1.0-smoothstep(8.0,30.0,distDeg));
      float fzc=crustAge*(FZF/ACR)*fzk;
      vec3 g0=sdir*FZF - SAX*fzc;
      vec3 gl=(sdir+along3*(fstep*5.0))*FZF - SAX*fzc;
      float m0=vnoise3(g0)+0.5*vnoise3(g0*2.2+7.0);
      float ml=vnoise3(gl)+0.5*vnoise3(gl*2.2+7.0);
      gUV += rUV*((ml-m0)*0.55)*uDbg.z;
      // Rescaled for the anisotropic domain above, whose slopes are far larger
      // than the old isotropic finite differences.
      // The fault set above now carries the structure, so the fractal is
      // demoted to the fine texture riding on top of it.
      // Raised, because the tone it replaces has been taken out. On a real
      // chart the abyssal-hill fabric is the dominant texture at every scale
      // from basin to pixel, and ours was reading as a whisper under the
      // colour banding.
      /* NOT ON A VOLCANO FLANK. The shipped spreading direction is the regional
         depth gradient, which is the isochron normal out on open floor -- but on
         a seamount or a plateau edge the depth gradient points radially down the
         feature's own flanks instead. The fabric therefore wrapped every cone in
         radial spokes and a dark rosette, which is not a thing the sea floor
         does and is conspicuous against the reference, where a seamount is a
         plain shaded bump.

         Steep ground is the tell: abyssal-hill fabric is a property of
         flat-lying floor, laid down at an axis and carried outward, and by the
         time the local slope is a few degrees the feature underneath is a
         volcano, a scarp or a margin -- something with its own structure that
         this fabric has no business combing. Fade out over that. */
      /* NOT ON A VOLCANO, measured by PROMINENCE rather than by slope. Gating
         on the local gradient caught the cone itself but not the two or three
         texels around it, and that annulus is where the artefact lived: the
         shipped direction field is the regional depth gradient, so around a
         seamount it points radially outward and the smear that should run along
         an isochron runs around a circle instead. The result was a set of
         concentric ripples and a dark rosette on every cone -- a shape the sea
         floor does not make, and one of the last things still separating our
         seamounts from the reference's plain shaded bumps.

         Prominence -- this point against the mean of the four taps eight texels
         away -- covers the whole feature including its skirt, and it is free,
         because those four taps are already being fetched for the
         dequantisation above. It also says the right thing everywhere else: a
         ridge flank has no prominence (it is a slope, not a rise), so the
         fabric there is untouched, while a plateau or a guyot is excluded along
         with its edge. */
      float flatw = (1.0-smoothstep(90.0,320.0,length(vec2(gE,gN))))
                  * (1.0-smoothstep(120.0,520.0,prom));
      /* FOLLOW THE BAKED ROUGHNESS. rough and sedq are both smooth functions of
         distance from the axis, so between them the fabric came out at nearly
         one strength across a whole basin -- and a uniform amplitude everywhere
         is the last thing separating this from the reference, whose fabric is
         dense in some provinces, faint in others and genuinely absent on the
         turbidite plains.

         The baked field already knows which is which, because seafloor.py
         damped its relief by the same sediment thickness: a plain it buried is
         smooth, a bare ridge flank is not. rug is that measure and is already
         computed for the land detail, so reading it here costs nothing and ties
         the synthesised fabric to the same burial that shaped the field under
         it -- one cause, two consequences, instead of two systems guessing. */
      float bakedRough = smoothstep(0.015, 0.11, rug);
      /* AND THE FABRIC BREAKS AT A FRACTURE ZONE. This is what gave a real
         chart its provinces and ours had none of: abyssal hills are cut at one
         segment of a ridge axis, and the crust on the other side of a transform
         was cut at a different one at a different time, so the combing stops
         dead at the scar and resumes out of step. Ours ran continuously across
         every one of them, which is most of why the ocean read as a single
         uniform field rather than as a set of terrains.

         A quiet lineament is the whole of it -- the trough itself is already
         baked into the elevation by seafloor.py, and drawing it twice would
         just make a dark line. What the fabric has to do is stop. */
      /* EVENER (3.23). At 1.55 with a floor of 0.50 on both burial terms, young
         flanks came out as zebra stripes and the oldest floors as blank card in
         one frame. The contrast between provinces stays; the range halves. */
      float amp = 0.62 * gFineFade * rough * aniso * deepw * flatw * mix(0.72,1.0,sedq)
                * mix(0.72, 1.18, bakedRough)
                * (1.0 - 0.80*fzone)
                * (1.0 - 0.65*trF);                // quieter under the bending faults
      /* BOUND IT AS A SLOPE -- but with a knee, not a wall. gUV is added into a
         unit normal, so a value of 1 is a forty-five degree face, and the tail
         of the distribution ran well past that.

         A hard min() was the first attempt and it was measurably wrong: sweeping
         the fabric gain from 1.0 to 2.6 moved the rendered texture by under 2%
         at every scale, because the magnitude was already over the cap almost
         everywhere. What survives a saturated clamp is the grain's DIRECTION and
         nothing of its amplitude, which is precisely the variation that makes a
         fault population read as terrain rather than as embossing.

         gm/sqrt(1+(gm/K)^2) has the same asymptote and no such flat: below K it
         is linear to within a few per cent, at K it is 0.71K, and it approaches
         K from below without ever clipping. Small slopes -- the great majority,
         a real abyssal hill being 100-300 m over 2-5 km, i.e. 2-6 degrees --
         pass through untouched, while the rare steep scarp is compressed instead
         of flattened. Applied to the vector, so the knee cannot square the grain
         off along the uv axes. */
      vec2 gT=gUV*amp;
      /* The bending-fault set: three spacings (13, 7.5 and 4.2 km), each
         segmented along strike (its phase and throw drift over ~100 km, so no
         scarp runs unbroken for hundreds of km), scarps facing the trench
         steeper than their back-slopes, strongest on the outer wall and rise.
         A slope, in the same units as the fabric's, along the trench normal. */
      if(trF>0.003){
        float fk=sfoot*3.11;                                   // km per pixel
        /* Keyed along strike by the trench's own key (continuous across the
           axis, where a plate's material coordinate would jump) and across it
           by the distance itself, so the pattern is a map of (along, across).
           The spacing is warped (real fault spacing is irregular, 2-10 km, not
           a comb) and each scarp is broken into ~50 km segments. */
        vec3 kA=gTrKS*140.0;
        float sw=trSd+6.0*(vnoise3(kA+vec3(trSd/9.0,1.3,2.7))-0.5);
        float ph1=6.2832*vnoise3(gTrKS*55.0+vec3(3.1,8.2,5.5));
        float ph2=6.2832*vnoise3(gTrKS*90.0+vec3(7.7,2.4,9.3));
        float thr=0.35+0.9*vnoise3(gTrKS*70.0+vec3(4.4,6.6,1.1));
        float seg=0.30+0.70*smoothstep(0.30,0.70,vnoise3(kA*1.6+vec3(trSd/25.0,6.1,0.4)));
        float fs=0.48*cos(6.2832*sw/13.0+ph1)*(1.0-smoothstep(0.30,0.45,fk/13.0))
                +0.38*cos(6.2832*sw/7.5+ph2)*(1.0-smoothstep(0.30,0.45,fk/7.5))
                +0.26*cos(6.2832*sw/4.2+ph1*1.7)*(1.0-smoothstep(0.30,0.45,fk/4.2));
        fs=(fs<0.0 ? fs*1.5 : fs*0.75)*seg;
        float outer=mix(0.45,1.0,smoothstep(-10.0,20.0,trSd));  // the outer wall breaks hardest
        vec2 tnU=vec2(trN.x,-trN.y)/max(length(trN),1e-6);    // the fabric's uv basis (sUV's convention)
        gT+=tnU*fs*thr*outer*trF*0.55*gFineFade;
      }
      float gm=length(gT), K=0.62;
      gT *= inversesqrt(1.0 + (gm*gm)/(K*K));
      nrm = normalize(nrm + vec3(gT, 0.0));
      // the same grain in tone, so it reads face-on and not only where it is lit
      col *= 1.0 + sAcross*0.16*gFineFade*rough*aniso*deepw;
      /* KNOLL PEPPER (iteration 20). The reference Pacific floor is dusted
         with small shaded seamounts -- dense dot fields around the Hawaiian
         chain and across old crust -- and ours had none below the baked
         census. A sparse crust-fixed spot field, sun-embossed by a shifted
         second tap (lit side bright, far side dark), clustered into
         provinces so it reads as knoll fields rather than uniform noise.
         Deep floor only, and it fades with the same footprint the fabric
         does. */
      vec3 kd=matDir(sdir);
      vec3 Lh3=normalize(Eax*Lh.x+Nax*Lh.y);
      /* Round ones, of many sizes (3.33): cut out of a value noise they were
         little lozenges lined up with its lattice. One knoll to a cell, off its
         middle, most of them small. */
      float knT=0.0;
      for(int k=0;k<2;k++){
        vec3 kp=kd*(k==0?230.0:520.0)+vec3(7.0,3.0,11.0)*float(k+1), kc=floor(kp), kh=vec3(vnoise3(kc),vnoise3(kc+vec3(31.0,7.0,13.0)),vnoise3(kc+vec3(5.0,41.0,23.0)));
        vec3 kf=fract(kp)-0.5-(kh-0.5)*0.44; float kr=0.07+0.21*kh.x*kh.y, kq=length(kf)/kr;
        if(kq<1.0)knT+=clamp(dot(matRot(Lh3),kf)/kr,-1.0,1.0)*(1.0-kq*kq)*1.6*step(0.45,kh.z);
      }
      float knm=smoothstep(0.34,0.66,seamNoise(kd,23.0,29.0));
      float spotm=knm*deepw*gFineFade
                 *step(0.003,aniso*deepw);   // this block's own gate, now that trenches also open it
      col *= 1.0 + clamp(knT,-1.0,1.0)*spotm*0.17;
    }

    /* VOLCANIC APRON -- the texture that was MISSING where the fabric is
       switched off. The abyssal-hill machinery above is deliberately gated out
       wherever the ground has prominence (flatw), so spreading fabric does not
       get combed across a guyot or a plateau, and that gate is right. What was
       wrong is that nothing replaced it: around the Hawaiian swell, which has
       prominence over an area far larger than the islands, the sea floor
       rendered as a smooth blue blank several hundred kilometres across, while
       the fabric resumed in the corners of the frame. That blank is what reads
       as "generic and flat".

       A real volcanic apron is not smooth. It is hummocky: the Hawaiian flanks
       are buried in giant landslide debris -- the Nuuanu and Wailau fields are
       hundreds of blocks, some of them kilometres across -- over rubble and
       flow lobes. So the region the fabric vacates gets a hummocky grain rather
       than nothing, gated on exactly the term that suppressed the fabric, so
       the two hand over instead of leaving a hole between them. Isotropic, not
       lineated: debris fields have no grain direction, which is precisely what
       distinguishes them from the combed crust around them. */
    /* KEYED TO EXACTLY WHAT THE FABRIC GIVES UP, and NOT to deepw. The first
       version used prominence and deepw, and barely touched the blank: deepw
       fades everything out above about 2,400 m, and the Hawaiian swell -- the
       broad rise the islands sit on -- is shallower than that, so the same gate
       that silences the fabric there silenced its replacement too. The blank is
       precisely the complement of flatw, so that is what fills it, and the
       hand-over is exact by construction. Held off the coastal shelf by depth
       alone, so beaches and banks keep their own treatment. */
    float apFlat = (1.0-smoothstep(90.0,320.0,length(vec2(gE,gN))))
                 * (1.0-smoothstep(120.0,520.0,prom));
    float apr = (1.0-apFlat) * gFineFade * smoothstep(-60.0,-300.0,z);
    if(apr > 0.004){
      vec3 apd = matDir(sdir);
      vec2 aT = vec2(vnoise3(apd*470.0+11.0)-0.5, vnoise3(apd*470.0+77.0)-0.5)*1.45
              + vec2(vnoise3(apd*1150.0+31.0)-0.5, vnoise3(apd*1150.0+91.0)-0.5)*0.80
              + vec2(fbm3(apd*230.0+53.0)-0.5, fbm3(apd*230.0+137.0)-0.5)*0.55;
      nrm = normalize(nrm + vec3(aT*apr*0.72*0.45, 0.0));   // under half since 3.23: speckle at globe zoom
      /* The TONE term carries most of the work here, and deliberately. The swell
         around a big edifice is shallow, and shallow water is drawn pale and
         nearly face-on, so a perturbed normal barely changes its shade -- the
         probe showed both gates fully open across the pale zone while it still
         read flat. A grain that does not depend on the lighting angle is what
         makes that surface legible. */
      col *= 1.0 + ((vnoise3(apd*470.0+11.0)-0.5)*0.72
                   +(vnoise3(apd*1150.0+31.0)-0.5)*0.38)*0.13*apr;
    }

    /* SUBMARINE CANYONS on the continental slope. The slope is the steepest,
       most dissected surface on Earth -- every margin on a real chart is combed
       with gullies cut by turbidity currents running downhill -- and ours was a
       smooth ramp. These run DOWNSLOPE, i.e. across the depth contours, which is
       the opposite anisotropy to the abyssal fabric, so the domain is built to
       cancel in the downslope direction instead: depth is the potential, and
       subtracting it at the right rate leaves a field that varies mainly along
       the contours, whose features are therefore drawn out downhill.

       Confined to the slope itself -- roughly 200 m to 3.5 km, and only where
       the floor is actually tilted -- so the shelf and the abyssal plain both
       stay smooth, as they should. */
    /* ...and CONTINENTAL is the operative word, which this had no way to test.
       The gate was "tilted ground between 200 m and 3.5 km", and a seamount
       flank is exactly that: every cone whose summit reaches into the band got
       combed by a canyon system. Worse, the canyon domain subtracts DEPTH as
       its potential, so on a cone -- where iso-depth lines are circles -- it
       drew the depth contours, and every seamount came out ringed like a
       fingerprint. That is the concentric ripple, and it was never
       quantisation: the rings are finer than a texel, which no 8-bit terrace
       can be.

       A submarine canyon is cut by turbidity currents carrying sediment off a
       continental shelf. No shelf, no supply, no canyons -- a mid-ocean volcano
       has volcanic flank structure instead (rift zones and collapse scars,
       which seamounts.py already models). The test is therefore whether there
       is a shelf above this slope, and the four wide taps answer it directly.
       prom guards the rest: an isolated rise is not a margin however tilted. */
    /* gZSm, not z (iteration 15): band membership is a DEPTH-BAND question,
       and the raw field's +/-300 m texel noise made it a per-pixel coin flip
       on every shallow bank. Ineffective while the shear hash below existed
       (measured, iteration 13); with the hash redesigned away it closes the
       remaining gate flicker. */
    float slopeBand = smoothstep(-200.0,-700.0,gZSm) * (1.0-smoothstep(-3000.0,-4200.0,gZSm));
    float tilt = clamp(length(vec2(gE,gN))/60.0, 0.0, 1.0);
    /* -1800/-700, tightened from -2600/-900 once shelfHi became robust (see the
       wide-tap block). The old range was set against max-of-four, which needed
       slack because one tap on anything shallow had to be tolerated. Measured on
       the shipped field with the second-highest tap, the two populations
       separate cleanly and the old range straddled them:

         eight real continental slopes   shelfHi -10 to -1064 m
         eight submarine ridge flanks    shelfHi -1684 m and deeper

       And -2600 m was never a shelf in the first place: the shelf break sits at
       130-200 m worldwide, so a "shelf above this slope" two and a half
       kilometres down was always a ridge crest or a seamount. */
    /* ...and NOT in an enclosed sea. shelfHi asks "is there a shelf above
       this slope", and in the Mediterranean the wide stencil's land taps
       answer yes for the whole basin -- so the canyon comb ran across open
       basin floor and drew the fingerprint whorls the close zoom showed
       (measured: turning canyons off halves that basin's texture energy).
       A submarine canyon is cut by turbidity currents running off a real
       continental shelf into open water; where the neighbourhood is mostly
       land there is no such system. */
    float cany = slopeBand*tilt
               * smoothstep(-1800.0,-700.0,shelfHi)
               * (1.0-smoothstep(200.0,800.0,prom))
               * smoothstep(0.25,0.65,gScov)
    /* THE DISCRIMINATOR IS THE REGIONAL SLOPE, not the local one. Measured
       over the Mediterranean basin: cany averaged 0.56 with tilt 0.81,
       because depth and local relief cannot tell a basin floor from a
       continental slope -- both are deep and both are bumpy. What separates
       them is that a slope sustains ONE downslope direction across 160 km
       (measured earlier at 100-200 on margins, under 40 on open floor) and a
       basin floor does not. Turbidity currents need exactly that sustained
       descent, so this is the physics as well as the fix. */
               * smoothstep(40.0,110.0,gWide);
    if(cany > 0.004){
      /* TWO ORDERS, because a real slope is DENDRITIC. The reference diagram
         for a continental margin shows the slope combed from the shelf break
         to the rise by a dense comb of canyons that branch as they climb --
         dozens of them along any stretch of margin, not the handful a single
         octave gives. Turbidity currents capture one another exactly as rivers
         do, so the pattern is a drainage network and needs the same treatment:
         a coarse set that carries the main canyons and a finer set riding on
         it for the tributaries. */
      /* THE PROBE HAS TO BE A DERIVATIVE. This stepped a fixed ANGLE, 2.2 texels,
         which at CF=260 per radian is 0.88 of a noise cell and at the tributary
         frequency 2.5 cells -- so k1 and k0 were decorrelated samples, not two
         points on a slope, and their difference was full-amplitude noise rather
         than a gully. Two consequences, both visible: the pattern was pixel
         hash instead of a drainage network, and abs(gully)*1.15 exceeded 1, so
         the shadow term drove the colour NEGATIVE. That is the hard black band
         along every continental margin and shelf break -- not the elevation
         staircase it was blamed on, and not the resolution.

         Step a fixed fraction of a CELL instead, so each order is probed at its
         own scale, and bound the shadow so it can darken but never black out. */
      /* THE CANYON'S REAL DEFECT WAS VISIBILITY, NOT THE DOMAIN (iteration
         15). A gradient-aligned redesign was implemented and measured a
         no-op -- a per-fragment tangent transform cannot anchor a world
         coherent stretch (dot(sdir,dh)=0), and with it gone the speck count
         did not move, which re-frames the whole dossier: even a HEALTHY
         gully field at x9 normal gain and 0.42 shadow prints near-black
         blotches at the noise's own 2-5 px cell scale, and a cany viz reads
         0.95 on the bank edges -- in-band by the system's own rules. The
         references show those banks smooth. So the depth-potential domain
         (whose deep-margin combing has been accepted for many rounds)
         RETURNS, sheared by the smoothed depth, and the system's PUNCH is
         graded by depth instead: full drama only below the shelf-edge zone,
         a bounded gully, and a gentler shadow. */
      float CF=260.0, cstep=0.32;
      vec3 CAX=vec3(0.0,0.0,1.0);            // fixed axis, same reason as SAX
      vec3 c0=sdir*CF - CAX*(gZSm*(CF/78000.0));
      vec3 c1=(sdir+Eax*(cstep/CF))*CF - CAX*(gZSm*(CF/78000.0));
      float k0=vnoise3(c0)+0.10*vnoise3(c0*2.6+17.0);
      float k1=vnoise3(c1)+0.10*vnoise3(c1*2.6+17.0);
      float gully=(k1-k0);
      float TF=CF*2.9;                       // tributaries
      vec3 d0=sdir*TF - CAX*(gZSm*(TF/78000.0));
      vec3 d1=(sdir+Eax*(cstep/TF))*TF - CAX*(gZSm*(TF/78000.0));
      float t0=vnoise3(d0)+0.10*vnoise3(d0*2.6+41.0);
      float t1=vnoise3(d1)+0.10*vnoise3(d1*2.6+41.0);
      // the fine set is throttled where the coarse one already has a canyon,
      // which is what makes them read as tributaries joining a trunk rather
      // than as a second independent comb laid over the first
      float trib=(t1-t0)*0.55*(1.0-clamp(abs(gully)*2.2,0.0,1.0));
      gully += trib;
      gully = clamp(gully, -0.5, 0.5);
      /* Depth-graded punch: the shelf-edge zone keeps a whisper of incision,
         the true slope below ~1.1 km keeps everything it had. */
      /* ...and canyons live BELOW the regional surface, on the descending
         wall (iteration 15's closing lever). A bank-edge pixel sits ABOVE
         its own robust regional (prom > 0) however steep its neighbourhood
         reads -- the reference shows those banks smooth -- while a true
         slope wall runs hundreds of metres below it. prom is the IRLS
         regional's own residual, global and robust, and it separates the
         two populations cleanly. */
      /* GATES OPENED UPWARD (user feedback: the shelf-to-slope transition has
         lost its definition; the reference shows canyons cutting right up to
         the shelf break). These started at -350..-1100 m depth and needed prom
         below -150 m, so the canyon system only reached full strength on the
         DEEP slope and the upper slope -- the part a viewer sees first -- got
         nothing.

         Measured on the Taiwan margin at 1.84 km/px, binning by the shipped
         field rather than by brightness:

           zone                         shipped   gates opened   canyG forced 1
           shelf   (0..-200 m)           0.0736         0.0742           0.0806
           slope   (-200..-2500 m)       0.0562         0.0639           0.0806
           basin   (below -3500 m)       0.0688         0.0695           0.0717

         The slope was the FLATTEST zone on the map, below even the abyssal
         plain, which is backwards: a continental slope is the most incised part
         of a real sea floor. Forcing the gate fully open shows the system is
         capable of 0.0806 there and costs the basin only 4%, so what remains
         between 0.0639 and 0.0806 is cany's own geological gates -- slopeBand,
         shelfHi, gScov -- which exist to keep canyons off open basin floor and
         are not worth dismantling blind.

         A control also ruled out the other suspect: relaxing slopeq, which
         fades the n2 generator by 88% on slopes, moved the slope number by
         0.0001. That lever is dead here and was left alone. */
      float canyG = cany * smoothstep(-120.0, -600.0, gZSm)
                         * smoothstep(-60.0, -400.0, prom);
      /* AMPLITUDE BACK DOWN, GATES LEFT OPEN (user: the sea floor reads fuzzy;
         make the cliffs and ledges smoother and more defined). Iteration 149
         opened the canyon depth gates AND raised the amplitude 9 -> 14 with the
         shadow 2.4 -> 3.2. The gates were the part that mattered; the amplitude
         was the part that made stipple.

         gully is a finite DIFFERENCE of value noise, so it is pixel-scale by
         construction, and the shading-contrast expansion added the same round
         multiplies it. Measured over Mediterranean water as the share of pixels
         more than 22 levels below their own 15 px neighbourhood, in blobs whose
         median size is 2 px:

           cany / shadow / fine octave   stipple   definition   slope zone
           14 / 3.2 / 0.50 (was)          12.70%       12.716       0.0910
            7 / 1.8 / 0.15                 9.94%       11.686       0.0888
            5 / 1.3 / 0.10                 8.97%       11.292       0.0876

         Stipple falls 29% for 4% of the slope definition iteration 149 bought,
         which is the trade the user asked for. The gates stay where they are --
         canyons still reach the upper slope, which is what gave the definition. */
      /* A quarter of the shadow since 3.29. Cut off by the prominence gate, the
         comb's darkest strokes stood alone in the open Mediterranean and round
         every bank of the Cretaceous as black dashes: noise, read as objects. */
      nrm=normalize(nrm+vec3(gully*2.6*canyG, 0.0, 0.0));
      col *= 1.0 - clamp(abs(gully)*0.35*canyG, 0.0, 0.07);
    }
    /* THE REAL FLOOR (3.42). Where a tile's fourth plane is here it holds how the
       floor slopes, laid by GRFRAG: today's own relief wherever the crust still
       exists, pieces of real floor of the same kind where it is gone. It takes the
       place of every ridge and canyon drawn by formula above. README 5.38. */
    if(gPl>0.0 && uFloor.x>0.0 && uFloor.w>0.5 && uSchem<0.5 && abs(gIceK)<=0.5){     // beside pack ice the tile's fourth plane holds the ice's picture (3.44)
      gFl=gPl*min(uFloor.x,1.0)*smoothstep(-8.0,-70.0,z);
      vec2 q=(gCvG.rg*255.0-128.0)/127.0; q*=smoothstep(0.004,0.02,abs(q)); q*=abs(q)*160.0*(1.0-smoothstep(0.005,0.03,gCvA));
      nrm=mix(nrm, nB, gFl); col=mix(col, cB, gFl); gFlS=vec2(q.x,-q.y)*0.001*uFloor.z*gFl;
    }
  }
  /* (The polar ocean used to be flooded with a single deep tone here, to hide
     the concentric bullseye that the latitude-ring average produced. With the
     depth field filtered properly instead, the ordinary shelf/depth ramp is
     correct at the pole too, so the sea keeps its real colour.) */
  /* PACK ICE IS A RAFT. The sea-floor normal -- base relief and abyssal-hill
     fabric alike -- was being used to shade whatever sits on the water above
     it, so at the Cryogenian peaks the whole snowball was embossed with the
     abyssal fabric of the ocean underneath: a dashed ripple across ground that
     is, physically, a flat sheet of ice floating on five kilometres of water.
     It is the same mistake as the sun glint (see the sea-surface block below)
     and the same fix: the visible surface owns its own normal.

     Flattened by how much floating ice there is, and only where the ice is
     genuinely afloat -- grounded ice over shallow bedrock, which is most of
     Antarctica, still takes the relief beneath it because there the relief IS
     the surface. A little is left so the sheet does not go dead flat; pack
     texture proper comes from the pack noise in the ice block. */
  nrm = normalize(mix(nrm, vec3(0.0,0.0,1.0), max(floatIce*0.88, sa_g*0.94)));
  // the drop from an iced land to its sea bed is under the ice too, and drew a lit or a dark band along the coast (3.38)
  if(z>=wl) nrm=normalize(mix(nrm, vec3(0.0,0.0,1.0), 0.94*landIce*(1.0-smoothstep(35.0,130.0,gShoreKm))*max(uSnowball,gIceDeep*iceM)*(1.0-nunIce)));     // grounded or afloat, the surface is the ice's (3.38)
  float hs=clamp(dot(nrm, normalize(vec3(Lh, 0.63))),0.0,1.0);
  // The base gradient is faded out into the cap and the pole is carried by the
  // isotropic grain, so the hillshade no longer has to be flattened to hide a
  // starburst -- leaving it intact is what keeps the pole's texture visible.
  /* THE CEILING WAS CLIPPING THE HILLS' LIT FACES. On flat ground hs comes out
     at 0.63, so shade sits at 1.09 -- 0.09 below the 1.18 ceiling and 0.39
     above the floor. A hill tilted toward the sun therefore had almost no room
     to brighten while one tilted away had plenty to darken, and the whole
     abyssal fabric rendered as dark marks on a lighter ground rather than as
     relief with a lit side and a shadowed side. That asymmetry, not the
     amplitude, is why our hills read soft against the reference's crisp ones.

     Only at sea. The ceiling is a blow-out guard and it is still needed on
     land, where base colours run to 0.85 and 1.34 would clip them; the ocean's
     are dark enough that the extra headroom costs nothing. */
  /* LAND CARVES HARDER (iteration 21). At regional zoom the reference cuts
     deep valley shadow where ours washed soft -- composition and colour are
     near-reference, the shade span was not. Land floor drops and gain rises
     (~25% more contrast); the SEA keeps the 0.70 floor the lace forensics
     were built on -- that constant is load-bearing evidence. */
  /* A SHADOWED FACE IS NOT ONE TONE (the crispness round). hs clamps at zero,
     so every facet turned more than ~51 degrees from the sun shaded exactly
     the floor: a whole flank facing away drew as one flat grey slab, and the
     gullies cut into it -- which turn part of it toward the sun and part
     further away -- vanished inside it (BC at zoom 1.35, ?show=15). A face in
     shadow is still lit by the sky, and the sky is brightest round the sun, so
     it keeps a fraction of the same cosine below zero. Land only; the sea's
     shade is its own evidence (see below).
     MEASURED AGAINST THE FLANK, NOT ZERO. Taken against zero, a whole flank
     turned away (east Baffin, under the polar frame's light) just went darker
     as a slab: 4% of that framing fell below luminance 90, against 0.1%, and
     capping the term 15 degrees past the terminator still left 3%. What was
     wanted is the gullies' variation INSIDE the shadow, so the term is the
     difference between this pixel's cosine and that of the smooth normal the
     erosion relief is cut into (nrmS): a smooth shadowed flank keeps exactly
     its old floor and the walls cut into it read either side of it. The
     function stays continuous where a wall turns back into the sun. */
  vec3 Ld=normalize(vec3(Lh, 0.63));
  float hsL = hs + uShadeK.x*(min(dot(nrm, Ld), 0.0) - min(dot(nrmS, Ld), 0.0));
  /* THE SEA'S SHADOWS HAVE A SOFT FLOOR (3.28). A facet turned past the sun
     clipped at hs = 0 and then went through the 2x expansion below: a hard
     dark dash at half the tone of the floor round it, in swarms off Ireland,
     Norway and Cyprus. Small slopes keep their response, steep ones level off. */
  float hsQ = (hs-0.63)/0.42; hsQ*=hsQ<0.0 ? 0.62 : 1.0;      // the lee side of a mound is never as dark as its lit side is bright: water scatters light into it
  float hsSea = 0.63+0.42*hsQ/sqrt(1.0+hsQ*hsQ);
  float shade = z<wl ? clamp(0.70+0.62*hsSea, 0.0, 1.34)
                     : clamp(0.63+0.74*hsL, 0.0, 1.24);
  /* Bare rock has no canopy to scatter light between the faces, so an alpine
     slope is lit hard and shadowed hard where a forested one is not. Widening
     the response ONLY inside the band is what turns a grey wash into ridges. */
  /* Tuned DOWN from 0.40+1.22 at gAlp*0.80, which was measured and looked it:
     Tibet rendered as a black-and-white photocopy, image contrast 43.5 -> 51.2.
     Bare rock takes light harder than forest, but it is still rock, not enamel. */
  shade = mix(shade, clamp(0.56+0.96*hsL, 0.0, 1.44), gAlp*0.55);
  shade = mix(shade, 0.56+0.68*clamp(hsL,-0.2,0.90), z<wl?0.0:max(gSnowC,gIceA));   // snow is near white already: leave the lit side room (3.38)
  // Shelves keep their relief, but damp shading toward the abyss: there is no
  // real detail down there and it would only amplify compression blocking.
  // Keep relief on the seafloor all the way down (gentler than land), instead
  // of flattening it to almost nothing below ~2 km — that flattening is what
  // made every ocean read as one blue sheet.
  // The sea floor now carries real relief (seafloor.py), so shade it almost as
  // strongly as land -- the abyssal hills, seamounts and ridge flanks should
  // read as terrain, not a faint wash. Kept a touch softer than land so the
  // deepest plains still calm down.
  /* The sea floor now takes essentially the full hillshade. This used to fall
     to 0.72 in the deepest water -- diluting the relief by nearly a third
     exactly where there is most of it -- because the deep field was carrying
     artefacts that shading would have amplified: the 105 m quantisation
     staircase, and a specular highlight keyed to the sea-floor normal. Both are
     dealt with at source now, so there is nothing left to hide.

     THE CLAIM THAT USED TO END THIS COMMENT IS FALSE, and it was the
     justification for the narrow ramp above. It read: "the reference is
     emphatic on this point: below the shelf break its ocean is one colour and
     EVERY feature you can see is hillshade." Measured directly on the same
     image (iteration 132), Blue Marble's ocean luminance inside the ABYSS
     ALONE -- -6,000 to -3,500 m, no shelf, no slope -- correlates +0.893 with
     depth and runs 8.9 at -5,750 to 27.7 at -3,750. That is a 3.1x span within
     the abyss and a tighter correlation than the ocean as a whole. Its abyss is
     not one colour; it is steeply graded by depth, and hillshade rides on top.

     Ours, over the same bands, spans 1.12x and sits at luminance 51 where the
     reference sits at 9. Whatever compresses it is NOT the depth ramp (widening
     it 4.5x buys 14%), the specular, the glint, the abyssal fabric, sRGB
     encoding, or the atmosphere shell -- all measured and eliminated. Open, with
     audit_ocean_tone.py as the instrument. */
  float hw=(z<wl)? mix(0.94,0.90,clamp(-z/5200.0,0.0,1.0)) : 1.0;
  /* Where ice covers land and sea alike there is no shore to see: the sheet
     flows over the coast and floats. The drop from land to sea bed was still
     shaded there, a dark broken outline round every snowball continent (3.23). */
  if(uSnowball>0.01) hw*=1.0-uSnowball*(z<wl ? sa_g*max(0.86,0.96*exp(-max(gShoreKm-20.0,0.0)/20.0)) : landIce*0.94*exp(-max(gShoreKm-20.0,0.0)/20.0));
  /* SUBMARINE RELIEF CONTRAST, expanded about the mean rather than about 0.5.
     The comment above records that widening the depth ramp 4.5x bought 14% of
     contrast and that specular, glint, fabric, sRGB and the atmosphere shell
     were all measured and eliminated. This round closed that off arithmetically:
     the rendered span is (A+B)/A, so a bright abyss (A~0.70, luminance 50) with
     a Blue-Marble span (5.8x sRGB = 51x linear) needs A+B near 36, against a
     shelf that already clips 23% of its water at A+B=3.8. THE DISPLAY RANGE IS
     THE WALL. A shoulder caps the top but cannot widen what fits beneath it,
     and Blue Marble only reaches 5.8x by putting its floor at luminance 9.

     So the depth cue comes from SHADING, which is what the Google Earth
     reference actually shows -- strong hillshaded relief over a fairly uniform
     blue. Expanding shade contrast does that directly.

     THE PIVOT IS THE WHOLE TRICK. Expanding about 0.5 brightened the water 27%
     and then LOST contrast above gain 1.6, because mean shade sits near 0.9 and
     the expansion drove most of the distribution into its own clamp. About 0.90
     it adds contrast instead of exposure:

       gain / pivot     slope    basin   water mean
       1.0 (shipped)   0.0635   0.0690         86.5
       1.6 / 0.50      0.0665   0.0758        110.0
       2.2 / 0.50      0.0572   0.0502        120.1   <- saturating, not helping
       1.5 / 0.90      0.0782   0.0946         92.3
       2.0 / 0.90      0.0897   0.1080         97.2 */
  float shd=shade;
  if(z<wl) shd=mix(clamp(0.90+(shade-0.90)*2.00,0.05,1.5), 0.56+0.68*min(hs,0.90), sa_g);   // ice at sea is lit as ice on land is (3.38)
  if(z<wl && gFl>0.0){       // lit straight, as a slope of rock: flat ground is 1, and the shade is not pressed together
    vec3 nf=normalize(vec3(nrm.xy*0.75/max(nrm.z,0.2)+gFlS,1.0)); float q=dot(nf,normalize(vec3(Lh,0.63)))/0.6295;
    q=q<1.0 ? 0.24+0.76*exp(-max(1.0-q,0.0)*1.55)*mix(1.0,max(q,0.0),0.35) : 1.0+0.30*(1.0-exp(-(q-1.0)*2.4));
    shd=mix(shd, 1.27*q, gFl*(1.0-sa_g));
  }
  if(z<wl) hw=mix(hw,1.0,sa_g*(1.0-uSnowball)); else hw*=1.0-0.62*landIce*iceM*(1.0-uSnowball)*(1.0-nunIce);      // the slope of an ice sheet is a degree: lit as the mountains are, one side of Greenland was grey (3.39)
  if(z>=wl && landIce>0.0) hw*=1.0-0.58*gIceCol.a*(1.0-nunIce)*(1.0-smoothstep(1.2,3.5,gPxKm));     // light the cap above the buried slopes (3.57)
  /* THE SATELLITE'S COLOUR (3.32). Our own colour for this ground, in this age,
     drawn toward what Sentinel-2 sees on ground of the same kind: always its
     mean, and close up the pieces themselves (groundTiles, laid down once per
     view in the carving's fourth plane). */
  if(z>=wl) col=mix(col, gIceCol.rgb, gIceCol.a*(1.0-nunIce));     // whatever the ground was given since, it lies under the ice (3.38)
  gRugG=rugC;
  if(uCarveIn>2.5){
    float hG=z<wl?0.0:gDbgE.z; vec3 cG=clamp(col,0.02,1.0);
    // what GRFRAG needs to choose and lay the pieces: the kind of place, its own colour, and where it is on its crust
    if(z<wl && abs(gIceK)<=0.5){          // open sea: what lies on its floor
      vec3 oc=mixf<0.5 ? texture2D(oceanA,wA(uv)).rgb : texture2D(oceanB,wB(uv)).rgb; vec2 sp=oc.gb*2.0-1.0;
      if(uCarveIn>4.5){ gl_FragColor=vec4(matDir(sdir)*6371.0,length(sp)); return; }      // at sea the sand's slot carries how surely the spreading has a direction (3.54)
      /* ridges run straight for hundreds of km, and the age map's own grain would comb them into curls: the way of spreading is the mean of 150 km around */
      if(length(sp)>0.25){ vec2 s0=sp, k0=vec2(1.0/max(cos((uv.y-0.5)*PI),0.08),2.0)/360.0; for(int i=0;i<12;i++){ float an=float(i)*2.39996, rr=0.6+0.40*float(i); vec2 qv=uv+vec2(cos(an),sin(an))*rr*k0;
          vec2 s1=(mixf<0.5 ? texture2D(oceanA,wA(qv)).gb : texture2D(oceanB,wB(qv)).gb)*2.0-1.0; if(length(s1)>0.25)sp+=dot(s1,s0)<0.0?-s1:s1; } sp=length(sp)>0.25?sp:s0; }
      float shk=gShelfE>=0.0?gShelfK:999.0;
      if(uCarveIn<3.5){ vec2 of=vec2(gOff.x,gOff.y); gl_FragColor=vec4(length(sp)>0.25 ? 2.5*(exp(oc.r*3.0819)-1.0)*3.7065 : -1.0, shk>-24.0&&shk<12.0&&length(of)>1.0 ? atan(of.y,of.x) : atan(sp.y,sp.x), z, shk); }
      else{ vec2 tn=vec2(gTrG.x/max(cos((uv.y-0.5)*PI),0.05),gTrG.y*2.0); gl_FragColor=vec4(gTrS, gTrW*gTrRel, length(tn)>0.0?atan(tn.y,tn.x):0.0, 0.4*gShelfS); }     // the last: whether the shelf edge is a real slope here, or a floor so gentle that its distance means nothing
      return;
    }
    // the last number: how likely sand is and how much this is desert, in whole steps, and the line of the dunes as the crust sees it, in the fraction
    vec3 mQ=matDir(sdir); float wLt=-asin(clamp(sdir.y,-1.0,1.0)), wa=radians(45.0)*clamp(wLt/radians(9.0),-1.0,1.0)+(vnoise3(mQ*5.0+31.0)-0.5)*0.7, sandK=0.0;
    { vec3 wT=matRot(normalize(Eax*cos(wa)+Nax*sin(wa))), eQ=normalize(cross(mQ,vec3(0.13,0.97,0.21))), nQ=cross(mQ,eQ); float bQ=1.0-smoothstep(0.14,0.40,hG*uVeg); sandK=floor(clamp(gErgP*bQ,0.0,1.0)*100.0)+128.0*floor(clamp(gErgD*bQ,0.0,1.0)*15.0)+min(fract(atan(dot(wT,nQ),dot(wT,eQ))/(2.0*PI)+2.0),0.999); }
    gl_FragColor=uCarveIn<3.5 ? vec4(T,hG,gErg,rugC) : uCarveIn<4.5 ? vec4(cG,abs(gIceK)>0.5?gIceK:z<wl?0.0:1.0) : vec4(mQ*6371.0,sandK); return;
  }
  if(z>=wl && uSchem<0.5 && uGround.x>0.5){
    float hG=gDbgE.z, bG=1.0-uVeg*smoothstep(0.10,0.55,hG); vec3 cG=clamp(col,0.02,1.0);
    vec3 q=gCvG*gCvG*3.0; q=mix(vec3(1.0),q,(uCarveOn>1.5?gPl:gCv)*uGround.w*smoothstep(0.97,0.995,gCvA));       // 2: a tile without its cut valleys (3.42.1), whose ground is laid all the same
    float kG=mix(uGround.z,uGround.y,bG)*(1.0-gSnowC)*(1.0-landIce)*(1.0-0.80*gRkS*(1.0-gErg));
    /* A patch can bring a whole dark plateau into a sand sea (3.57).
       Keep its grain, but give long stretches of sand a common local colour. */
    if(gErgP>0.0) q=mix(q,vec3(1.0),smoothstep(0.0,0.46,gErgP)*mix(0.67,0.36,smoothstep(8.0,22.0,T))*(1.0-0.52*gRust));
    col=mix(col, groundMean(cG,T,hG*uVeg)*pow(cG,vec3(1.0-GEXP))*q, kG);
  }
  /* The stain belongs to this crust, even under a pale piece (3.57). */
  if((gRust>0.0 || gErg>0.0) && z>=wl && uSchem<0.5){
    float bare=(1.0-gSnowC)*(1.0-landIce)*(1.0-uSnowball);
    float rust=gRust*bare;
    col*=mix(vec3(1.0),mix(vec3(1.07),vec3(1.015,0.97,0.92),smoothstep(10.0,23.0,T)),bare*gErg*(1.0-gRust));
    vec3 ochre=mix(vec3(0.79,0.445,0.21),vec3(0.89,0.45,0.17),gErg);
    float lumR=dot(col,vec3(0.30,0.59,0.11)); col=mix(col,ochre*(0.045+lumR*(1.16-0.30*lumR)),rust);     // the dark rock of the west was near black under it
  }
  /* Short slip faces, broken into groups by changes in the wind (3.57).
     Sample along the crests and take the slope across them. */
  if(gErgP>0.08 && landIce<1.0 && gSnowC<1.0 && gRkS<1.0 && gMatW<0.48 && gPxKm<0.30 && uSchem<0.5){
    float bed=smoothstep(0.08,0.72,gErgP)*(1.0-landIce)*(1.0-gSnowC)*(1.0-gRkS)*(1.0-smoothstep(0.22,0.48,gMatW));
    vec3 m=matDir(sdir);
    float field=vnoise3(m*176.0+23.0), wind=vnoise3(m*60.0+13.0);
    float wa=0.785*clamp(-sdir.y/0.16,-1.0,1.0)+1.6*(wind-0.5)+0.8*(field-0.5);
    vec3 t=matRot(Eax*cos(wa)+Nax*sin(wa)), a=cross(m,t);
    float drift=vnoise3(m*830.0+5.0)-0.5;
    vec3 p=m+(t+a)*drift*0.00028+a*(vnoise3(m*6100.0+7.0)-0.5)*0.000061;
    float face=licGrad(p,t,a,9500.0,0.000033+0.000052*wind,0.000046);
    face+=0.25*smoothstep(0.14,0.38,face)-0.025;
    col*=1.0+bed*(0.068+0.141*smoothstep(0.27,0.80,field+0.66*drift))*face*(1.0-smoothstep(0.155,0.30,gPxKm));
  }
  /* Pale gravel throws light back into the shadows of bare desert rock (3.57). */
  if(z>=wl && gDbgE.z<0.24 && gPxKm<3.5 && uSchem<0.5){
    float reg=(1.0-smoothstep(0.05,0.24,gDbgE.z))*(1.0-gSnowC)*(1.0-landIce)*(1.0-uSnowball);
    hw*=1.0-(0.62+0.32*gErg)*reg*(1.0-smoothstep(1.2,3.5,gPxKm));
  }
  gAlb=col; gShd=(1.0-hw)+hw*shd;
  col*=((1.0-hw)+hw*shd);

  if(z<wl && uSchem<0.5){
    // A moving sea surface, without ever touching the height field: fine
    // ripples perturb only the SHADING normal, so the coastline derived from
    // elevation stays exact. Kept subtle — a low sheen, not chrome.
    /* Two scales of wave, not one. A single high-frequency noise gives an even
       shimmer that vanishes into grey the moment you zoom in, because every
       pixel averages the same amount of it. Adding a slower, longer swell
       underneath gives the surface something that HOLDS at close range -- broad
       bright and dark bands with glitter riding on them, which is what open
       water actually looks like from height. Both move with uTime and neither
       touches the height field, so the coastline stays exact. */
    vec3 Ls=normalize(vec3(-0.55,0.55,0.63));
    vec3 swell=sdir*90.0+vec3(uTime*0.012);
    float s1=vnoise3(swell), s2=vnoise3(swell*1.9+5.0);
    vec3 rd=sdir*560.0+vec3(uTime*0.05);
    float r1=fbm3(rd), r2=fbm3(rd*2.6+11.0);
    /* THE SURFACE NORMAL IS NOT THE SEA-FLOOR NORMAL. This built wn from nrm,
       which by this point carries the whole abyssal-hill fabric -- so every
       ridge four kilometres down that happened to tilt toward the sun lit a
       specular highlight on the water above it. That is the origin of the pale
       blue-white speckle scattered across the open ocean: measured, 892 blobs
       above L=115 in one South Atlantic frame at (115,135,190), which is
       exactly base + spec*0.26 + glint*0.35. The reference has none, because a
       sea surface is flat no matter what the bathymetry does under it.

       Start from the flat surface (this basis has z up) and let only the waves
       tilt it. The glitter is then a property of the water, as it should be. */
    vec3 wn=normalize(vec3(0.0,0.0,1.0)
      + vec3((s1-s2)*0.30,(s2-s1)*0.30,0.0)
      + vec3((r1-r2)*0.50,(r2-r1)*0.50,0.0));
    float spec=pow(clamp(dot(wn,Ls),0.0,1.0),42.0);
    float glint=pow(clamp(dot(wn,Ls),0.0,1.0),160.0);   // hard sun glitter
    float openw=(1.0-smoothstep(-120.0,-8.0,z))*(1.0-sa_g);   // ice does not glitter (3.28)
    col+=vec3(0.55,0.68,0.78)*spec*mix(0.26,0.05,uFloor.y)*openw;
    col+=vec3(0.90,0.95,1.00)*glint*mix(0.35,0.05,uFloor.y)*openw;
    /* And damp the surface's own brightness texture over the abyss. r1 runs at
       a 11 km cell -- the same band as the sea-floor grain -- so at 5% it was
       a second system writing into the band the fabric owns, and the deep ocean
       is precisely where there is most sea floor to see and least reason to
       look at the water. Full strength over the shelf, a quarter of it out
       over the deep. */
    float surfw=mix(0.12,1.0,smoothstep(-2600.0,-400.0,z));
    col*=1.0+(-0.025+0.05*r1+0.03*(s1-0.5))*surfw;
    // Surf. Where the swell runs into water shallow enough to feel the bottom
    // it breaks, so the last few metres before land carry a bright, broken band.
    if(uShore.x<=0.0){
      float surf=smoothstep(-26.0,-2.0,z)*smoothstep(0.45,0.85,r1*0.6+s1*0.4);
      col=mix(col, vec3(0.847,0.918,0.933), surf*0.42);
    } else {
      /* SURF IS A LINE (3.20). A surf zone is a few hundred metres wide, and
         the band above (-26 to -2 m) is tens of km wide on a flat shelf: it
         was most of the pale fringe. Drawn by distance from the waterline
         instead, with the pixel's coverage of it, so it is a broken white
         thread at close zoom and fades to nothing as a pixel outgrows it;
         stronger on an open coast than up a bay, and broken along shore by the
         swell, which is what sets where waves are breaking. */
      float sw=mix(0.09,0.26,smoothstep(0.35,0.75,s1));
      float cov=clamp((sw-gShoreKm)/max(gPxKm,0.02)+0.5,0.0,1.0)*min(1.0,sw/max(gPxKm,0.02)*1.6);
      float open=1.0-smoothstep(0.52,0.86,gSeaRing);
      /* THE FLOOR JUST OFF THE SHORE (3.36), a few km of it and close in only: bars
         of sand along a soft coast, one behind another; ledges of rock and weed
         off a hard one, broken white where they reach the top. */
      float nrS=(1.0-smoothstep(0.7,1.8,gPxKm))*smoothstep(uSeaT,uSeaT+2.0,T)*uShore.x*step(0.2,gSeaTaps);
      if(nrS>0.01 && gShoreKm<9.0){
        vec3 ms=matDir(sdir); float nb=vnoise3(ms*1700.0+4.0), nc=vnoise3(ms*5200.0+9.0);
        float fall=1.0-smoothstep(1.0,8.0,gShoreKm), bars=smoothstep(0.55,0.95,0.5+0.5*sin(6.2832*(sqrt(gShoreKm*1.3)*1.35+nb*0.9)))*smoothstep(0.30,0.55,nb+0.2*nc);
        float reef=smoothstep(0.54,0.70,nb*0.55+nc*0.45)*(1.0-smoothstep(0.8,4.5,gShoreKm));
        col*=1.0+nrS*fall*(1.0-smoothstep(0.35,0.65,gKind))*bars*0.20;
        col=mix(col, col*vec3(0.62,0.72,0.70), nrS*smoothstep(0.35,0.70,gKind)*reef*0.75);
        col=mix(col, vec3(0.880,0.930,0.940), nrS*smoothstep(0.45,0.80,gKind)*open*smoothstep(0.66,0.78,nb*0.5+nc*0.5)*(1.0-smoothstep(0.4,2.2,gShoreKm))*0.55);
      }
      float brk=smoothstep(0.30,0.62,r1*0.55+s2*0.45);
      col=mix(col, vec3(0.880,0.930,0.940), cov*brk*mix(0.0,0.62,open)*smoothstep(uSeaT,uSeaT+2.0,T)*uShore.x);
    }
  }

  /* SILT AT SEA (3.55). Lay it over the light of the bottom and the surf,
     as on land. The lines go on far out to sea, so measure from shore too;
     the coast's own distance ends at 32 km, and so does the silt. */
  float offS=(z<wl && uSchem<0.5) ? max(0.0,(126.0-mix(coastByte(wqa.g),coastByte(wqb.g),mixf))*(32.0/124.0)) : 99.0;
  if(offS<31.5 || (landRing>0.30 && offS<90.0)){
    /* Wind and current carry it to one side: west under the trades, east
       under the westerlies. Read upwind, so a mouth has no ring round it,
       and along a bent path: the map's cells are 20 km wide. */
    vec3 mp=matDir(sdir);
    float kmE=40030.0*max(cos((uv.y-0.5)*PI),0.05), latP=abs(uv.y-0.5)*180.0, curl=vnoise3(mp*245.0+11.0)-0.5;
    float drift=mix(1.0,-1.0,smoothstep(29.0,41.0,latP))*(1.0-smoothstep(60.0,72.0,latP));
    vec2 wP=uv+(vec2(vnoise3(mp*150.0+3.0)-0.5,vnoise3(mp*150.0+61.0)-0.5)*26.0+vec2(curl,-curl)*9.0)/vec2(kmE,20015.0), upw=vec2(drift/kmE,0.0);
    vec2 rn=vec2(0.0), rf=vec2(0.0);
    if(mixf<1.0){ rn+=(1.0-mixf)*riverSpread(surfA,wA(wP+2.0*upw)); rf+=(1.0-mixf)*riverSpread(surfA,wA(wP+21.0*upw)); }
    if(mixf>0.0){ rn+=mixf*riverSpread(surfB,wB(wP+2.0*upw)); rf+=mixf*riverSpread(surfB,wB(wP+21.0*upw)); }
    vec2 rp=0.5*(rn+rf);
    /* Water shut in between the islands of a great river's mouth is the river's own, also where no line runs (3.57):
       the Amazon's lay open-sea blue beside its brown channel. The greatest river within some 70 km answers for it. */
    float shut=0.0;
    if(landRing>0.30){
      vec2 best=vec2(0.0); float all=0.0;
      for(int i=0;i<8;i++){ float an=0.785*float(i)+0.4, r=i%2==0?34.0:66.0; vec2 q=wP+vec2(cos(an)*r/kmE,sin(an)*r/20015.0), v=vec2(0.0); if(mixf<1.0)v+=(1.0-mixf)*riverSpread(surfA,wA(q)); if(mixf>0.0)v+=mixf*riverSpread(surfB,wB(q)); if(v.y>best.y)best=v; all+=0.125*smoothstep(1.2,2.4,v.y); }
      shut=smoothstep(0.44,0.74,landRing+0.75*max(all-0.2,0.0)+0.30*curl+0.22*(vnoise3(mp*90.0+7.0)-0.5))*smoothstep(1.9,2.7,best.y)*smoothstep(0.30,0.44,landRing); rn=mix(rn,max(rn,vec2(15.0,best.y)),shut); rp=mix(rp,max(rp,vec2(20.0,best.y)),shut);
    }
    if(rp.y>0.0){
      float dryP=1.0-smoothstep(0.10,0.42,Rf/(0.46*clamp((T+12.0)/34.0,0.16,1.35)));
      float bay=smoothstep(0.50,0.74,landRing)*smoothstep(1.3,2.7,rn.y);      // only a great river fills its bay
      float size=min(3.0,rp.y+0.40+bay);
      bay*=1.0-smoothstep(5.0,23.0,offS);
      bay=max(bay,shut);
      /* A sound holds the river's water right up to either bank. */
      float side=smoothstep(0.0,25.0,rp.x)*smoothstep(0.0,2.2,rp.y);
      side=mix(side,(1.0-exp(-4.0*rn.y))*smoothstep(3.0,15.0,rn.x),bay); side=mix(side,0.92,shut);
      float far=offS*(1.0+0.5*curl)*(1.0-0.70*bay)*(1.0-0.85*shut)/(11.0+9.0*size);
      float load=side*mix(1.0,0.50,dryP)*mix(exp(-2.6*far),exp(-4.2*far*far),bay)*(1.0-smoothstep(19.0,31.0,offS)*(1.0-shut));
      /* It leaves in lobes and soft streaks, thins out fast and ends blue-green. */
      float lobe=smoothstep(0.24,0.68,0.62*vnoise3(mp*210.0+vec3(5.0,17.0,2.0))+0.38*vnoise3(mp*610.0+vec3(0.0,23.0,9.0)));
      load*=mix(mix(0.25,1.0,lobe),0.62+0.38*lobe,bay);
      float st=vnoise3(mp*510.0+vec3(31.0,offS*0.55*(1.0-shut)+4.0*curl,7.0))-0.5;
      load+=load*(1.0-load)*st*1.10*(1.0-smoothstep(0.5,2.0,gPxKm));
      vec3 wat=riverWater(size,dryP,T)*(1.0+0.06*st);
      vec3 edge=mix(vec3(0.075,0.290,0.300),vec3(0.190,0.335,0.265),load*(1.0-dryP));
      col=mix(col,mix(edge,wat,load*load*mix(load,1.0,bay)),load*mix(1.25-0.35*load,1.75-0.75*load,bay)*(1.0-sa_g));
    }
  }

  /* THE GROUND BETWEEN THE RIVERS (3.31), from the carving. Valley floors hold
     the water and the soil, so they are darker and greener where it rains and
     run as pale sandy washes where it does not; crests are thin-soiled and
     lighter; steep faces show their rock. */
  if(gCv>0.004 && z>=wl && uSchem<0.5 && uCarveK.w>0.0){
    float qa=gCv2.r*6.5, tp=cvS(gCv2.g,500.0), sl=gCv2.b*gCv2.b, k=gCv*uCarveK.w*(1.0-landIce)*(1.0-0.94*smoothstep(0.0,0.7,gErg));     // sand hides it all
    float dry=1.0-smoothstep(0.10,0.42,Rf/(0.46*clamp((T+12.0)/34.0,0.16,1.35)));
    float bare=max(dry,1.0-uVeg), low=smoothstep(0.0,-90.0,tp), high=smoothstep(0.0,120.0,tp);
    vec3 rqC=matDir(sdir);
    /* CAST SHADOWS (3.32). A ridge between this place and the sun puts it in the
       shade: the steepest line of sight to the light over the next 8 km. The
       heights are true and the sun stands 7 to 17 degrees up, as for an early
       pass; it stood lower until 3.35, and whole ranges threw one shadow. */
    if(uGround.x>0.5){
      vec2 su=normalize(vec2(-Lh.x,Lh.y))/vec2(40030.0*max(cos((uv.y-0.5)*PI),0.05),20015.0); float h0=baseElev(uv)+carveH(uv), m=0.0, dk=0.8;
      for(int i=0;i<6;i++){ vec2 q=uv+su*dk; m=max(m,(baseElev(q)+carveH(q)-h0)/(dk*1000.0)); dk*=1.58; }
      col*=mix(vec3(1.0), vec3(0.60,0.64,0.72), k*0.80*smoothstep(0.12,0.30,m));
    }
    /* THE SAME IN TONE (3.41). How far a place stands above or below its surroundings,
       against ITS country's relief, ten metres on a plain counting as a hundred in the
       hills: green threads up every hollow where it rains, pale washes between darker
       flats where it does not. Under the wettest sky the canopy hides most of it, and
       it comes by stretches: laid everywhere it read as cracked glaze. Then
       the desert's own patchwork, dark stone against pale gravel with an edge between. */
    { float qn=(gCv2.g*255.0-127.5)/127.5, tn=qn/(0.13+abs(qn)), wf=(1.0-dry)*uVeg; vec3 rq=matDir(sdir);
      float pn=0.62*seamNoise(rq,17.0,21.0)+0.38*seamNoise(rq,52.0,5.0);
      float am=mix(0.06,1.0,smoothstep(mix(0.42,0.44,wf),0.70,pn))*mix(1.0,0.55,smoothstep(0.45,0.80,Rf));
      col*=1.0+k*tn*am*mix(-0.11,0.095,wf);
      col=mix(col, col*mix(vec3(1.10,1.02,0.88),vec3(0.86,1.02,0.84),step(tn,0.0)), k*abs(tn)*am*wf*0.42);
      col=mix(col, col*mix(vec3(0.95,0.93,0.92),vec3(1.05,1.02,0.96),step(tn,0.0)), k*abs(tn)*am*(1.0-wf)*0.8);
      float pr=0.55*seamNoise(rq,30.0,61.0)+0.30*seamNoise(rq,88.0,9.0)+0.15*seamNoise(rq,260.0,2.0)+0.05*tn;
      col*=mix(vec3(1.0), mix(vec3(0.80,0.78,0.78),vec3(1.0),smoothstep(0.36,0.42,pr))*mix(vec3(1.0),vec3(1.09,1.08,1.04),smoothstep(0.585,0.635,pr)), k*(1.0-wf)*0.85*(1.0-(1.0-dry)*smoothstep(0.02,0.40,uVeg))); }
    /* WOODS WITH AN EDGE (3.45). Plant cover comes from rain maps in 20 km cells and faded from forest to grass like
       an airbrush. Where it is neither one nor the other, the ground decides place by place: trees take the hollows,
       the sides turned from the sun and the better soil, grass the crests and the sides that bake, and each ends at
       a line. The shares are the cover's own, so the country's mean tone stays. */
    { float hF=gDbgE.z*uVeg, F=smoothstep(0.30,0.90,hF), bd=sqrt(4.0*F*(1.0-F));
      if(bd>0.15){
        float eA=max(1.2,1.5*gPxKm)/20015.0, tnF=(gCv2.g*255.0-127.5)/127.5; tnF=sign(tnF)*smoothstep(0.08,0.34,abs(tnF));      // from some 3 m to 60: each tile carves its own flats, and a metre's difference at their border drew a ruled line
        float asp=clamp((carveH(uv+vec2(0.0,eA))-carveH(uv-vec2(0.0,eA)))/(eA*20015.0*2.0)/90.0,-1.0,1.0)*clamp((0.5-uv.y)*9.0,-1.0,1.0);      // + where the ground falls toward the pole
        /* Seen from far out the patches were lichen on a stone: one size, hard at the edge, all over a belt 800 km wide (3.47). They are
           drawn out now as the sea's bars are, keep closer to where the cover itself changes, and the finest step back. */
        vec3 rqD=rqC+0.0130*(vec3(vnoise3(rqC*62.0+5.0),vnoise3(rqC*62.0+25.0),vnoise3(rqC*62.0+45.0))-0.5); rqD+=0.0042*(vec3(vnoise3(rqD*240.0+5.0),vnoise3(rqD*240.0+25.0),vnoise3(rqD*240.0+45.0))-0.5);
        float pF=0.5+1.10*(0.20*(seamNoise(rqC,31.0,3.0)-0.5)+0.34*(seamNoise(rqC,88.0,13.0)-0.5)+0.32*(vnoise3(rqD*290.0+15.0)-0.5)+0.20*(vnoise3(rqD*1050.0+35.0)-0.5)+0.20*(vnoise3(rqC*3600.0+5.0)-0.5)*smoothstep(1.6,0.6,gPxKm)+0.17*(vnoise3(rqC*9700.0+9.0)-0.5)*smoothstep(0.7,0.3,gPxKm)+0.13*(vnoise3(rqC*25000.0+3.0)-0.5)*smoothstep(0.3,0.12,gPxKm))+(0.16*asp*smoothstep(0.03,0.12,sl)-0.15*tnF)*mix(0.28,1.0,smoothstep(3.2,0.9,gPxKm));      // where a valley is a pixel or three wide, trees in the hollows are rows of dots (3.47)
        float eF=0.012+0.010*min(gPxKm,6.0), dF=pF-0.5-(0.5-F)*0.66, wood=0.42*smoothstep(-eF,eF,dF)+0.58*smoothstep(-0.15,0.17,dF), mF=mix(1.13,0.76,F);      // half of it is the line, half the trees thinning out on either side
        vec3 cW=mix(col*vec3(1.20,1.10,0.98), col*vec3(0.63,0.80,0.67), wood)/mF;
        col=mix(col, cW, k*bd*0.85*smoothstep(0.05,0.30,uVeg)*(1.0-gSnowC)*smoothstep(-6.0,1.0,T)); }
      /* before there were plants, films of algae and bacteria darkened the damp hollows */
      float cr=(1.0-smoothstep(0.02,0.25,uVeg))*(1.0-dry)*smoothstep(3.0,12.0,T);
      if(cr>0.02) col=mix(col, col*vec3(0.70,0.80,0.62), k*cr*0.75*smoothstep(0.50,0.60,0.5*seamNoise(rqC,70.0,23.0)+0.3*vnoise3(rqC*420.0+6.0)+0.2*vnoise3(rqC*1500.0)+0.10*clamp(-(gCv2.g*255.0-127.5)/30.0,-1.0,1.0))); }
    float fkT=smoothstep(3.0,1.0,gPxKm);     // close in the light carries the ridges, and the tone steps back
    float ch=smoothstep(1.5,3.0,qa)*(1.0-smoothstep(0.10,0.30,sl)*0.6);
    float lum=dot(col,vec3(0.30,0.59,0.11));
    col*=1.0+k*(mix(0.16,0.07,fkT)*high*(1.0-0.7*bare)-mix(0.20,0.14,fkT)*low*(1.0-0.6*bare));
    col=mix(col, vec3(0.640,0.560,0.440)*clamp(shade,0.70,1.20)*mix(0.80,1.05,lum), k*ch*bare*0.55);
    col=mix(col, col*vec3(0.70,0.84,0.66), k*ch*(1.0-bare)*0.60);
    float rock=smoothstep(mix(0.30,0.12,bare),mix(0.75,0.45,bare),sl)*smoothstep(-20.0,60.0,tp);   // forest holds on up to 35 degrees
    col=mix(col, mix(vec3(0.400,0.365,0.320),vec3(0.470,0.400,0.320),dry)*clamp(shade,0.60,1.15), k*rock*mix(0.38,0.22,bare)*(1.0-0.5*step(0.0,-T)));
    /* LAYERED ROCK (3.43). Where the crust keeps flat-lying beds (_b's fourth value)
       a bare slope is cut through a stack of them, and each bed keeps its height
       for hundreds of km: red, cream, grey, the bands of the Grand Canyon. */
    float lyP=uStkMem<-0.5 ? 0.0 : clamp((stkMem(wA(uv)).a*255.0-24.0)/7.0*8.0/255.0,0.0,1.0);
    if(lyP>0.05 && bare>0.10){
      float lyH=(z+70.0*(vnoise3(rqC*70.0+5.0)-0.5)+22.0*(vnoise3(rqC*900.0+3.0)-0.5))/38.0, lyI=floor(lyH), lyF=lyH-lyI;
      float lyA=fract(sin(lyI*12.9898)*437.585), lyB=fract(sin((lyI+1.0)*12.9898)*437.585), lyT=mix(lyA,lyB,smoothstep(0.35,0.65,lyF));
      vec3 lyC=mix(mix(vec3(0.560,0.330,0.215),vec3(0.690,0.560,0.400),smoothstep(0.25,0.50,lyT)), vec3(0.430,0.400,0.350), smoothstep(0.62,0.85,lyT));
      float lyS=smoothstep(0.05,0.22,sl)*smoothstep(0.05,0.45,lyP)*bare*(1.0-gSnowC);
      col=mix(col, lyC*clamp(shade,0.60,1.20), k*lyS*0.52);
      col=mix(col, col*vec3(0.90,0.93,0.86), k*smoothstep(0.05,0.45,lyP)*bare*(1.0-smoothstep(0.03,0.08,sl))*high*0.6);   // the cap keeps its scrub
    }
    /* A HIGH DRY PLATEAU is pale (3.43): its basins have no way out, so silt, gravel
       and salt stay where they settle (Tibet, the Altiplano). */
    float hpK=smoothstep(3000.0,4100.0,gMac)*(1.0-smoothstep(500.0,1100.0,abs(zp-gMac)))*(1.0-smoothstep(0.05,0.16,sl))*(1.0-gSnowC)*(1.0-0.6*smoothstep(0.35,0.75,Rf));
    if(hpK>0.02) col=mix(col, vec3(0.640,0.585,0.490)*clamp(shade,0.70,1.20)*mix(0.86,1.12,vnoise3(rqC*300.0+77.0)), k*hpK*mix(0.12,0.40,low));
    /* BARE DOMES (3.43). An old shield is worn nearly flat, and what stands on it are
       lone domes of whole rock a km or so wide: the kopjes and inselbergs of Africa,
       Brazil, southern India. One to a cell at most, in patches of country. */
    float dmK=smoothstep(0.35,0.60,gHard)*(1.0-smoothstep(0.14,0.34,rugC))*(1.0-smoothstep(0.20,0.60,lyP))*smoothstep(0.42,0.55,vnoise3(rqC*36.0+91.0))*smoothstep(1.4,0.5,gPxKm)*(1.0-gSnowC)*smoothstep(-8.0,4.0,T);
    if(dmK>0.02){
      vec3 dq=rqC*(6371.0/11.0), dc=floor(dq), dh=fract(sin(vec3(dot(dc,vec3(12.9,78.2,37.7)),dot(dc,vec3(39.3,11.1,83.2)),dot(dc,vec3(73.1,52.2,9.2))))*43758.5);
      vec3 dv=(dq-dc-0.5-(dh-0.5)*0.40)*11.0; float drd=dot(dv,rqC); dv-=rqC*drd;
      float dr=mix(0.35,1.25,dh.x*dh.y), dd1=length(dv)*(1.0+0.35*(vnoise3(rqC*5200.0)-0.5))/dr;
      if(abs(drd)<1.8 && dh.z>0.45 && dd1<1.6){
        vec3 dE=matDir(normalize(sdir+vec3(-sin(radians(uv.x*360.0-180.0)),0.0,cos(radians(uv.x*360.0-180.0)))*0.001))-rqC, dN=normalize(cross(dE,rqC));
        float dl2=dot(dv,normalize(dE))/dr, dn2=dot(dv,dN)/dr; if(dot(dN,matDir(vec3(0.0,-1.0,0.0)))<0.0) dn2=-dn2;
        float lit=(dl2+dn2)*0.7071, on=1.0-smoothstep(0.82,1.0,dd1);
        col=mix(col, mix(vec3(0.350,0.325,0.300),vec3(0.430,0.375,0.320),dry)*(1.0+0.45*lit)*clamp(shade,0.8,1.15), k*dmK*on*0.75);
        col*=1.0-0.30*k*dmK*(1.0-on)*(1.0-smoothstep(0.95,1.6,dd1))*smoothstep(0.1,0.8,-lit/max(dd1,0.3));                    // its shadow on the plain
      }
    }
  }

  /* VOLCANOES, RIFTS AND CRATERS (3.44). The height maps are in 10 km cells and hold none of the small round
     and long straight things that say what made a country. They are drawn here as light and rock on the
     crust itself, at every age but today's, whose own are in its survey. */
  if(z>=wl && uSchem<0.5 && landIce<0.9 && gPxKm<14.0){
    float gone=smoothstep(1.5,6.0,abs(uEpoch.x))*(1.0-landIce), va=gLand.g*gone*(1.0-0.75*gLavaK)*mix(0.45,1.25,smoothstep(0.36,0.62,vnoise3(matDir(sdir)*34.0+77.0))),      // in fields; a flood basalt pours from cracks and builds few
      riA=gLand.a*gone; vec3 vm=matDir(sdir), vE=normalize(matDir(normalize(sdir-Eax*0.001))-vm), vN=normalize(cross(vm,vE)); if(dot(vN,matDir(normalize(sdir-Nax*0.001))-vm)<0.0) vN=-vN;     // Eax and Nax point west and south in this frame, whose y runs down from the north pole
    vec2 sun=vec2(-Lh.x,Lh.y); sun/=max(length(sun),1e-4); float bareV=1.0-uVeg*smoothstep(0.10,0.55,gDbgE.z);
    if(va>0.06){
      for(int k=0;k<3;k++){
        float cellK=k==0?88.0:k==1?61.0:35.0; if(cellK*0.2<1.1*gPxKm) continue;
        vec4 v=coneIn(vm,vE,vN,cellK,float(k)*13.0+3.0,va*(k==2?0.42:0.80)); if(v.x>2.6) continue;
        /* no two alike (3.45): a die each for age, for the way it is stretched, for a side that fell away, and for a broad low shield */
        float d1=fract(v.w*57.3), d2=fract(v.w*131.7), d3=fract(v.w*311.1), worn=smoothstep(0.35,0.95,d1), shld=step(0.68,d2)*step(0.5,float(k)<1.5?1.0:0.0), b=v.y;
        { float ca=cos(b-d2*6.2832), sa=sin(b-d2*6.2832), el=1.0+0.55*d3*d3; v.x*=sqrt(ca*ca/el+sa*sa*el); }
        float w=0.5*vnoise3(vec3(cos(b),sin(b),v.w*9.0)*2.6+5.0)+0.5*vnoise3(vec3(cos(b)*v.x,sin(b)*v.x,v.w*17.0)*3.4), x=v.x*mix(1.25+0.45*worn,0.78-0.26*worn,w), aa=clamp(gPxKm/v.z,0.02,0.6), lit=dot(vec2(cos(b),sin(b)),sun);
        float cald=step(0.80,v.w)*step(4.0,v.z), rim=mix(mix(0.05,0.15,d3)*(1.0-0.7*worn),mix(0.36,0.52,d1),cald), show=1.0-smoothstep(0.22,0.55,1.1*gPxKm/v.z);
        /* lava that ran past the foot, in tongues */
        float wT=0.65*vnoise3(vec3(cos(b),sin(b),v.w*31.0)*1.3+9.0)+0.35*vnoise3(vm*(6371.0/v.z)*2.6+4.0), tong=1.0-smoothstep(-aa,aa,v.x-min(mix(0.7,2.2,smoothstep(0.46,0.66,wT)*(0.4+0.6*fract(v.w*7.3))),0.38*cellK/v.z));      // no farther than its own cell, whose neighbours do not draw it
        float fresh=smoothstep(0.25,0.75,fract(v.w*13.7)); col=mix(col, vec3(0.190,0.172,0.165)*clamp(shade,0.8,1.15), tong*show*(0.20+0.45*fresh)*mix(0.25,1.0,bareV));
        /* the cone: steepest near the top, gullied, its sunward side light */
        vec3 vq=vm*(6371.0/v.z); float bg=b+((vnoise3(vq*2.3+21.0)-0.5)*1.5+(vnoise3(vq*6.5+2.0)-0.5)*0.55)*smoothstep(0.05,0.9,x);      // gullies wander and fork on the way down
        float on=1.0-smoothstep(min(0.66,1.0-aa),1.0+aa,x), steep=mix(0.25,1.0,smoothstep(1.0,0.22,x)), gul=((vnoise3(vec3(cos(bg)*6.0,sin(bg)*6.0,v.w*40.0+x*1.6))-0.5)*0.75+(vnoise3(vec3(cos(bg)*17.0,sin(bg)*17.0,v.w*40.0+x*3.0))-0.5)*0.6*smoothstep(0.25,0.7,x))*smoothstep(0.12,0.35,x);
        float fl=(x<rim ? -lit*0.75*smoothstep(0.0,rim,x) : lit*steep)*mix(1.0,0.50,worn)*mix(1.0,0.42,shld);                                  // inside the crater the far wall catches the sun
        float scar=step(0.62,d3)*smoothstep(0.62,0.93,cos(b-d1*6.2832))*smoothstep(0.95,0.55,x)*(1.0-shld); fl=mix(fl,-0.55*lit-0.25,0.75*scar);      // the side that slid off leaves a hollow open to the plain
        vec3 rk=mix(col, mix(vec3(0.330,0.290,0.255),vec3(0.420,0.335,0.275),fract(v.w*5.1)), on*(1.0-0.65*worn)*mix(1.0,0.6,shld)*mix(0.25,0.75,bareV)*mix(0.5,1.0,smoothstep(0.8,0.3,x)));
        rk*=1.0+(0.62*fl+0.30*gul)*on;
        float topKm=v.z*0.21, tS=gDbgT-topKm*(1.0-x)*6.0, sn=smoothstep(-1.5,-9.0,tS+gul*4.5+(w-0.5)*7.0+(vnoise3(vm*2400.0+11.0)-0.5)*6.0)*step(rim*0.7,x)*on;     // it stands a fifth as high as it is wide, and the air cools with it
        rk=mix(rk, vec3(0.860,0.880,0.910)*(0.74+0.30*clamp(fl+gul*1.3,-1.0,1.0)), sn*0.88);
        if(cald>0.5&&x<rim*0.80&&fract(v.w*23.0)>0.4) rk=mix(rk, vec3(0.085,0.200,0.265), (1.0-smoothstep(rim*0.55-aa,rim*0.62+aa,x))*0.9);      // a lake in the caldera
        rk*=1.0-0.42*(1.0-0.6*max(worn,shld))*(1.0-smoothstep(1.0,1.55,v.x))*smoothstep(0.92,1.02,x)*smoothstep(0.2,0.9,-lit);                                          // its shadow
        col=mix(col, rk, show);
      }
    }
    /* A continent that parts drops in long blocks: cliff behind cliff, each running with the rift and facing it. */
    if(riA>0.14 && gPxKm<8.0){
      vec2 e=vec2(0.0016/max(cos((uv.y-0.5)*PI),0.08),0.0032); vec2 ga=uStkRock.x>0.5 ? vec2(landTap(stkA,wA(uv+vec2(e.x,0.0))).a-landTap(stkA,wA(uv-vec2(e.x,0.0))).a, landTap(stkA,wA(uv+vec2(0.0,e.y))).a-landTap(stkA,wA(uv-vec2(0.0,e.y))).a)
                                                                                         : vec2(landTap(stkB,wB(uv+vec2(e.x,0.0))).a-landTap(stkB,wB(uv-vec2(e.x,0.0))).a, landTap(stkB,wB(uv+vec2(0.0,e.y))).a-landTap(stkB,wB(uv-vec2(0.0,e.y))).a);
      if(uStkRock.x>0.5&&uStkRock.y>0.5&&mixf>0.003) ga=mix(ga,vec2(landTap(stkB,wB(uv+vec2(e.x,0.0))).a-landTap(stkB,wB(uv-vec2(e.x,0.0))).a, landTap(stkB,wB(uv+vec2(0.0,e.y))).a-landTap(stkB,wB(uv-vec2(0.0,e.y))).a),mixf);
      float gl=length(ga), coh=smoothstep(0.19,0.265,gl); if(coh>0.01){      // at a rift's end and between two the lines would close into rings: there the distance stops growing at its full rate
        
        ga/=gl; float dk=(1.0-gLand.a)*450.0+(vnoise3(vm*60.0+7.0)-0.5)*17.0+(vnoise3(vm*330.0+3.0)-0.5)*5.0+(vnoise3(vm*1300.0+29.0)-0.5)*1.8;
        float sp=26.0, ci=floor(dk/sp), cd=(fract(dk/sp)-0.5)*sp, kp=coh*smoothstep(0.44,0.66,vnoise3(vm*48.0+ci*5.7)*0.7+0.3*vnoise3(vm*170.0+ci*3.1)), wC=max(1.1,0.9*gPxKm), clf=1.0-smoothstep(wC*0.6,wC*1.3,abs(cd));
        float am=clf*kp*smoothstep(0.14,0.50,riA)*smoothstep(12.0,30.0,dk)*smoothstep(8.0,3.0,gPxKm)*min(1.0,2.2/wC)*mix(0.55,1.0,bareV)*(0.45+0.55*fract(sin(ci*12.9898)*437.5));      // some stand high, some hardly show
       
        col*=1.0+am*0.50*dot(ga,sun); col=mix(col, col*vec3(1.08,0.96,0.88), am*bareV*0.6);
        col*=1.0-0.10*(1.0-smoothstep(0.0,sp*0.5,cd+wC))*step(-sp*0.5,cd)*kp*smoothstep(0.14,0.50,riA)*(0.5+0.5*fract(ci*0.37));                      // each block tilts back, a tone darker behind its edge
      }
    }
    for(int k=0;k<8;k++){
      float rc=uCrat[k].w; if(rc<=0.0) break; vec3 dv=(vm-uCrat[k].xyz)*6371.0; float dl=length(dv); if(dl>rc*1.7||rc<1.6*gPxKm) continue;
      vec2 p=vec2(dot(dv,vE),dot(dv,vN)); float b=atan(p.y,p.x), f=uCratF[k], x=dl/rc+(vnoise3(vm*(6371.0/rc)*1.7+3.0)-0.5)*0.22+(vnoise3(vm*(6371.0/rc)*5.0)-0.5)*0.13+(vnoise3(vm*(6371.0/rc)*17.0)-0.5)*0.07, lit=dot(p/max(dl,1e-3),sun), aa=gPxKm/rc;
      float w1=max(0.055,aa), rimO=(1.0-smoothstep(0.0,2.4*w1,x-1.0))*step(1.0,x), rimI=(1.0-smoothstep(0.0,1.8*w1,1.0-x))*step(x,1.0), pq=(x-(rc>32.0?0.50:0.0))/max(rc>32.0?0.07:0.15,aa), pk=exp(-pq*pq);
      float sh=f*(1.0-smoothstep(0.25,0.62,1.6*aa))*mix(mix(0.15,0.7,f),1.0,smoothstep(0.35,0.62,vnoise3(vm*(6371.0/rc)*2.4+17.0)));      // the rim is worn through in places
      col*=1.0+sh*(0.55*lit*rimO-0.60*lit*rimI+0.30*lit*pk*(rc>32.0?sign(x-0.50):1.0));
      col=mix(col, mix(vec3(0.470,0.425,0.360),col,0.35), sh*(1.0-smoothstep(0.86,0.98,x))*0.45*bareV);                                          // a floor filled with its own rubble, then with silt
      float ej=smoothstep(1.7,1.0,x)*step(1.0,x)*smoothstep(0.45,0.75,vnoise3(vec3(cos(b),sin(b),1.0)*7.0)); col=mix(col, vec3(0.640,0.590,0.510)*clamp(shade,0.8,1.15), ej*sh*f*0.35);
    }
  }

  /* RIVERS WITH A WIDTH (3.29). Three things, from the outside in.
     THE VALLEY FLOOR: a belt a few km to 15 km either side, by the river's size.
     In a dry land it is the only green there is (the Nile); in a wet one it is
     damp woods and back swamps, darker than the forest round them; before
     there were roots it is a pale belt of sand and braided threads.
     THE BANK: a thin bright line of bars, close up only.
     THE WATER: silty in a big or bare catchment, dark and clear in the north,
     as wide as the river is: half a km to six. From far off a river is thinner
     than a pixel; it then takes the share of the pixel it fills, times about
     two, because the eye finds lines and a true share would hide the Nile. */
  if(z>=wl && uSchem<0.5 && landIce<0.97){
    vec3 rm=matDir(sdir);
    float clK=max(cos((uv.y-0.5)*PI),0.05);
    vec2 largeB=vec2(vnoise3(rm*320.0+3.0),vnoise3(rm*320.0+47.0))-0.5,
         midB=vec2(vnoise3(rm*900.0+11.0),vnoise3(rm*900.0+71.0))-0.5,
         smallB=vec2(vnoise3(rm*2600.0+5.0),vnoise3(rm*2600.0+31.0))-0.5;
    vec2 bend=(largeB*7.0+midB*3.4+smallB*1.3)
              *(1.0-0.75*smoothstep(0.08,0.30,rugC))/vec2(40030.0*clK,20015.0);
    vec2 ra=mixf<1.0 ? rivAt(surfA,wA(uv+bend)) : vec2(99.0,0.0), rb=mixf>0.0 ? rivAt(surfB,wB(uv+bend)) : vec2(99.0,0.0);
    /* A river of the coming map fades in: with the nearer of the two taken whole, a whole flood plain came at one step (3.55). */
    vec2 fab=smoothstep(0.0,0.10,vec2(1.0-mixf,mixf));
    float mapD=min(mix(99.0,ra.x,fab.x),mix(99.0,rb.x,fab.y)), mapS=max(ra.y*fab.x,rb.y*fab.y), hRv=99.0;   // the mapped river's own distance and size, before the carved one takes over
    /* Keep the little streams and dry washes as they were (3.55). */
    float great=mix(smoothstep(0.45,1.55,ra.y)*(1.0-smoothstep(18.0,27.5,ra.x)),smoothstep(0.45,1.55,rb.y)*(1.0-smoothstep(18.0,27.5,rb.x)),mixf);
    float outlet=1.0, outletWeight=0.0, trunkCover=1.0, covered=0.0, taper=1.0, reachC=0.0, plainC=1.0, live=1.0, rise=1.0, dryR=1.0-smoothstep(0.10,0.42,Rf/(0.46*clamp((T+12.0)/34.0,0.16,1.35)));
    if(gCv>0.5){
      /* The river of the carved ground: where the water really runs, its size
         by how much it carries, its plain by how low the ground lies beside it. */
      float mp=1.0-smoothstep(15.0,27.0,mapD), mz=mapS;
      /* A bend smaller than the channel tore the two banks apart (3.55). */
      float wide=great*smoothstep(4.35,5.45,6.5*gCv1.g);
      vec2 bedUV=uv+bend*mix(0.55,0.20,wide); vec3 cr=carveRiv(bedUV);
      /* The outlet atlas is in keyframe space. Follow the same plate as
         the input pass, fading within the narrowest channel width and
         before a local change of map at a plate boundary (3.57). */
      if(cr.z<1.0){
        bool first=mixU()<0.5;
        vec2 shift=first?gWarpA:gWarpB;
        float km=length(shift*vec2(40030.0*clK,20015.0));
        float age=first?max(mixU(),mixf):max(1.0-mixU(),1.0-mixf);
        float keep=(1.0-smoothstep(0.05,0.48,age))*(1.0-smoothstep(0.12,0.55,km));
        if(keep>0.0){
          outlet=uWarp>0.5?carveRiv(bedUV+shift).z:cr.z;
          outletWeight=keep*(1.0-smoothstep(0.95,1.0,cr.z));
          trunkCover=smoothstep(3.9,5.1,cr.g*6.5);   // a crossing brook runs into the wider arm (3.57)
        }
      }
      float qC=cr.g*6.5, szC=clamp((qC-3.2)*0.95,0.0,3.0), dC=cr.r*16.0;
      float mq=mp*smoothstep(3.30,3.48,qC);
      szC=mix(szC, max(szC,mz), mp*smoothstep(3.15,3.40,qC-0.845*mz));   // only the thread that carries it, not the brook beside it     // the mapped river keeps its mapped size
      /* A tile can inherit a full river at its first cell. Limit that
         jump by the fall in mapped size, down to a tributary (3.55). */
      float head=smoothstep(5.02,5.62,qC)*(1.0-smoothstep(4.0,6.0,dC))*(1.0-smoothstep(1.0,3.0,gPxKm));
      if(head>0.0){
        float sa=mixf<1.0 ? rivReach(surfA,wA(uv),ra.y) : 0.0;
        float sb=mixf>0.0 ? rivReach(surfB,wB(uv),rb.y) : 0.0;
        /* Interpolate width here, since size is logarithmic (3.55). */
        float cap=log2(mix(exp2(1.5*0.68),exp2(1.5*3.0),mix(sa,sb,mixf)))/1.5;
        szC=mix(szC,min(szC,cap),head);
      }
      /* On a low plain a spur can start at the full class-2 flow
         (log10 of 3200*7*7). Taper only a one-sided bed (3.55). */
      float tip=(1.0-smoothstep(0.045,0.12,abs(qC-5.20)))*(1.0-smoothstep(1.6,2.6,dC))
               *(1.0-smoothstep(3.0,12.0,z-wl))*(1.0-smoothstep(0.003,0.012,rugC))
               *smoothstep(4.0,10.0,gShoreSd)*(1.0-smoothstep(0.6,1.5,gPxKm));
      if(tip>0.0){
        vec2 sum=vec2(0.0), dir=vec2(1.0,0.0);
        float total=0.0;
        for(int i=0;i<8;i++){
          vec3 r=carveRiv(bedUV+dir*4.0/vec2(40030.0*clK,20015.0));
          float w=1.0-smoothstep(0.0,4.0,r.x*16.0);
          total+=w; sum+=w*dir;
          dir=0.70710678*vec2(dir.x-dir.y,dir.x+dir.y);
        }
        /* Opposite directions cancel along a through channel (3.55). */
        taper=mix(1.0,smoothstep(0.46,2.45,total-length(sum)),tip);
      }
      /* Under a dry sky only a river that comes from somewhere wetter runs all
         year. The rest are dry beds, drawn with the washes. */
      live=mix(1.0, mq, dryR);
      ra=rb=vec2(dC>15.6?99.0:dC, szC*mix(0.6,1.0,live));
      rise=mix(0.20,1.0,smoothstep(3.3,4.7,qC))*mix(0.75,1.0,uVeg); rise=max(rise,0.80*mq); rise*=1.0-0.95*gErg*(1.0-live);          // it comes out of the side valleys, it does not start
      float hC=gCv1.b*gCv1.b*600.0; hRv=hC;
      reachC=vnoise3(rm*230.0+19.0)-0.5;
      plainC=(1.0-smoothstep(4.0+3.0*szC,14.0+12.0*szC,hC))*mix(0.35,1.9,reachC+0.5)*uCarveK.z;
    }
    /* RIVER COUNTRY (3.55). The low woods flood first. Keep their own
       grain as they darken, and let the plain run out gently uphill. */
    if(gCv>0.5 && mapD<28.0 && mapS>0.6 && uCarveK.z>0.0){
      float rcW=mix(4.0,27.0,smoothstep(0.9,2.7,mapS));
      float rcP=(1.0-smoothstep(0.0,rcW,mapD))*(1.0-smoothstep(2.0,26.0,hRv))*(1.0-smoothstep(0.05,0.16,rugC))*(1.0-smoothstep(180.0,420.0,z-wl))
               *(1.0-landIce)*smoothstep(0.2,3.0,gShoreSd)*smoothstep(-12.0,-2.0,T)*gCv*smoothstep(0.6,1.5,mapS);
      if(rcP>0.01){
        float rcL=clamp(shade,0.70,1.20);
        vec3 woods=col*vec3(0.80,0.90,0.96);
        col=mix(col,mix(vec3(0.555,0.480,0.365)*rcL,woods,uVeg),rcP*mix(0.36,0.80,uVeg)*(1.0-0.70*dryR));
        /* Threads. Each stands off the main channel by its own wandering distance, so
           they part and meet again. */
        float rcB=max(1.0-smoothstep(0.10,0.45,uVeg), smoothstep(60.0,300.0,gFore)*(1.0-0.5*smoothstep(0.5,0.9,uVeg)))*smoothstep(0.7,1.5,mapS);
        if(rcB>0.02 && min(ra.x,rb.x)<9.0){
          float rcD=min(ra.x,rb.x), rcT=0.0, rcG=vnoise3(rm*2700.0+7.0), rcH=0.10+0.05*mapS, rcU=mix(1.6,6.5,smoothstep(0.8,2.7,mapS));
          for(int i=0;i<3;i++){ float fi=float(i), o=(fi+0.6)*rcU*0.30+(vnoise3(rm*(1000.0+260.0*fi)+vec3(fi*31.0))-0.5)*rcU*0.95; rcT=max(rcT,1.0-smoothstep(rcH,rcH+max(0.12,gPxKm),abs(rcD-abs(o)))); }
          float rcR=(1.0-smoothstep(rcU*0.75,rcU*1.15,rcD+(rcG-0.5)*1.6))*rcB*(1.0-landIce)*smoothstep(0.3,4.5,gShoreSd)*live*gCv;
        rcR*=smoothstep(0.01,0.15,rcP);      // the threads thin out with their plain (3.55)
          col=mix(col, mix(vec3(0.655,0.590,0.470),vec3(0.560,0.500,0.390),rcG)*rcL, rcR*0.72);
          col=mix(col, vec3(0.330,0.345,0.300), rcR*rcT*0.80*min(1.0,(2.0*rcH+0.1)/max(gPxKm,0.05)*1.5));
        }
      }
      /* Tidal creeks. */
      float rcZ=(1.0-smoothstep(7.0,24.0,z-wl))*smoothstep(1.2,2.2,mapS)*(1.0-smoothstep(14.0,31.0,gShoreSd))*smoothstep(0.0,0.6,gShoreSd)*smoothstep(6.0,16.0,T)*(1.0-landIce)*(1.0-smoothstep(17.0,27.5,mapD));
      if(rcZ>0.02 && gShoreSd<900.0){
        float rcK=mix(0.026,0.005,smoothstep(1.0,20.0,gShoreSd)), c1=abs(vnoise3(rm*760.0+vec3(3.0,41.0,9.0))-0.5), c2=abs(vnoise3(rm*1650.0+vec3(13.0,2.0,57.0))-0.5), aa=0.16*gPxKm;
        float rcI=max(1.0-smoothstep(rcK,rcK+0.02+aa,c1), 0.8*(1.0-smoothstep(rcK*0.8,rcK*0.8+0.03+2.0*aa,c2)))*(1.0-0.6*smoothstep(0.8,3.0,gPxKm));
        col=mix(col, mix(vec3(0.470,0.430,0.340),vec3(0.115,0.190,0.095),uVeg)*clamp(shade,0.70,1.20), rcZ*0.55);
        col=mix(col, vec3(0.230,0.290,0.265), rcZ*rcI*0.60);      // half as wide and fainter (3.55): as broad grey bands they read as rings
      }
    }
    /* A river under a dry sky (3.55). The low terraces get water too,
       but on their margins only scattered fields and salt grass live. */
    float gallery=smoothstep(0.0,0.48,great)*dryR*uVeg*(1.0-landIce)*smoothstep(0.0,12.0,T)*live*(1.0-smoothstep(2.5,7.0,gPxKm));
    vec2 sides=vec2(1.0-mixf,mixf)*smoothstep(vec2(0.30),vec2(1.10),vec2(ra.y,rb.y))*(1.0-smoothstep(vec2(13.0),vec2(15.5),vec2(ra.x,rb.x)));
    float valley=gallery*(sides.x+sides.y);
    /* Between the two arms of the Nile the shared plain is wider
       than the reach of either channel's distance field (3.55). */
    vec2 nd=((uDry>2.5?wB(uv):wA(uv))-0.5)*vec2(360.0,180.0)-vec2(31.00,31.38);
    float fan=1.06-0.39*smoothstep(0.21,1.25,-nd.y);
    nd.x+=0.18*nd.y+0.33*largeB.y+0.17*midB.y;
    nd.y*=mix(0.675,2.8,smoothstep(0.0,0.22,nd.y));
    float modern=1.0-smoothstep(1.5,4.5,uCoast.y), basin=1.0-smoothstep(0.72,1.07,length(nd/vec2(fan,0.91)));
    if(valley+modern*basin>0.0){
      float detail=1.0-smoothstep(0.9,3.0,gPxKm), field=(vnoise3(rm*4500.0+19.0)-0.5)*detail;
      float grain=(vnoise3(rm*15700.0+33.0)-0.5)*(1.0-smoothstep(0.15,0.65,gPxKm));
      float mottleD=0.52*field+0.90*grain+0.46*smallB.y*detail+0.39*midB.y;
      float floorK=1.0-smoothstep(5.0,45.0,hRv);
      float breadth=mix(6.2,12.0,1.0-smoothstep(6.0,42.0,z-wl))*(1.0+0.48*largeB.y+0.35*midB.x);
      float wet=0.88*dot(sides,1.0-smoothstep(vec2(0.1),vec2(1.25),vec2(ra.x,rb.x)/breadth))*mix(1.0,0.35+0.65*floorK,gCv);
      /* Fade the watered ground in place as its supply changes (3.55). */
      vec2 supplyD=vec2(wet,basin*(0.69+0.33*largeB.x+0.32*midB.x))*(1.0+0.72*mottleD);
      vec2 cover=smoothstep(vec2(0.13),vec2(0.48),supplyD)*vec2(gallery,modern);
      float lush=max(supplyD.x*gallery,supplyD.y*modern);
      vec3 crop=mix(vec3(0.47,0.410,0.290),vec3(0.118,0.166,0.080),smoothstep(0.22,0.96,lush));
      crop+=vec3(0.12,0.108,0.083)*smoothstep(0.18,0.40,field+grain);
      col=mix(col,crop*clamp(shade,0.70,1.20),0.93*max(cover.x,cover.y));
    }
    if(min(ra.x,rb.x)<28.0){
      /* Half widths to scale (3.36): 130 m across for the least drawn, 350 m for a
         Rhine, a kilometre for a Mississippi, 3 for an Amazon. They had stood at
         four times that. From far off the share of the pixel still finds them. */
      vec2 hw=0.065*exp2(1.50*vec2(ra.y,rb.y))*(1.0+0.9*smoothstep(1.6,3.0,vec2(ra.y,rb.y))*(1.0-smoothstep(3.0,25.0,z-wl)));   // a great river opens toward its mouth
      float px=max(gPxKm,0.02), thin=(1.0-landIce)*smoothstep(0.3,4.5,gShoreSd);
      float mouth=smoothstep(1.0,2.0,mix(ra.y,rb.y,mixf))*smoothstep(0.8,1.8,mapS);
      float flow=mix(thin,1.0-landIce,mouth*great);   // take the main channel to the sea (3.55)
      vec2 dd=vec2(ra.x,rb.x), kf=vec2(1.0-mixf,mixf);
      /* The banks move together for tens of km. An island tapers at
         either end and leaves a channel on each side (3.55). */
      float rvC=1.0-smoothstep(0.35,1.1,px), rvI=0.0;
      /* On the cold plains a broad bed holds pale bars between the channels (3.55). */
      float coldBar=(1.0-smoothstep(-3.0,6.0,T))*great*uVeg*(1.0-gSnowC);
      hw*=1.0+0.88*coldBar*smoothstep(vec2(0.9),vec2(1.9),vec2(ra.y,rb.y));
      hw*=taper;
      float bar=vnoise3(rm*1500.0);
      if(rvC>0.0){
        if(great<1.0){
          float r1=vnoise3(rm*640.0+91.0)-0.5, r2=vnoise3(rm*2300.0+67.0)-0.5, r3=vnoise3(rm*7100.0+29.0)-0.5;
          dd=max(vec2(0.0),dd+rvC*hw*(1.0-great)*(1.15*r1+0.75*r2+0.40*r3));
        }
        float reach=gCv>0.5 ? reachC : vnoise3(rm*230.0+19.0)-0.5;
        hw*=1.0+rvC*great*0.48*reach;
        float isle=smoothstep(0.55-0.22*coldBar,0.85-0.14*coldBar,vnoise3(rm*960.0+13.0));
        isle*=mix(1.0,smoothstep(0.24,0.65,bar)*(1.0-smoothstep(0.16,0.65,px)),coldBar);
        vec2 edge=dd-0.51*isle*hw;
        rvI=rvC*dot(smoothstep(vec2(1.5-0.6*coldBar),vec2(2.5-0.7*coldBar),vec2(ra.y,rb.y))*clamp(0.5-edge/px,0.0,1.0)*min(vec2(1.0),isle*hw/px),kf);
      }
      vec2 fill=min(vec2(1.0), hw/px*mix(2.4,9.0,smoothstep(0.4,6.0,px)));
      /* From far off the eye needs more of a great river than its share of the pixel (3.55). */
      vec2 afar=smoothstep(0.12,0.80,px)*smoothstep(vec2(1.1),vec2(2.5),vec2(ra.y,rb.y));
      /* The whole globe at rest shows several of these pixels in one of the
         screen's: a wider line there, none where the world's map is baked. */
      vec2 mid=afar*smoothstep(0.40,1.20,px)*(1.0-smoothstep(2.3,3.3,px));
      fill=mix(fill,vec2(1.0),0.70*mid);
      float water=dot(clamp((max(hw,0.5*px*(1.0+0.50*afar+1.10*mid))+0.5*px-dd)/px,0.0,1.0)*fill, kf);
      float frag=vnoise3(rm*420.0+9.0);
      float plain=(1.0-smoothstep(6.0,45.0,z-wl))*(1.0-smoothstep(0.06,0.20,rugC));                     // the delta plain: the river's own ground, watered from side to side
      vec2 fw=(1.1+3.4*vec2(ra.y,rb.y))*(0.60+0.8*frag)*mix(1.0,0.25,smoothstep(0.10,0.30,rugC))*(1.0+1.7*plain*step(0.5,vec2(ra.y,rb.y)))*plainC*mix(0.55,1.0,uVeg);
      float belt=dot((1.0-smoothstep(hw+0.45*fw,hw+fw+0.8*px,dd))*min(vec2(1.0),(hw+fw)/px*1.15), kf)*thin*rise;   // from far off, the share of the pixel it fills
      float lit=clamp(shade,0.70,1.20);
      vec3 gal=mix(vec3(0.255,0.350,0.135), vec3(0.175,0.275,0.100), frag);            // the oasis and the gallery forest
      /* A wet floor keeps the colour of its own country (3.55). */
      vec3 mead=mix(vec3(0.255,0.330,0.150), vec3(0.330,0.345,0.215), (1.0-smoothstep(0.0,12.0,T)));
      mead=mix(mead,col*mix(vec3(0.70,0.83,0.90),vec3(1.0),dot(mid,kf))/lit,great);
      /* The green of a desert river is patchy: fields and groves near the water,
         thinning to salt grass and bare silt at the plain's edge. */
      float near1=exp(-min(dd.x,dd.y)/max(0.45*max(fw.x,fw.y),0.4));
      gal=mix(vec3(0.440,0.400,0.250), gal, clamp(near1*1.25+(vnoise3(rm*1250.0+15.0)-0.5)*0.9,0.0,1.0));
      belt*=1.0-0.92*valley;
      belt*=mix(1.0,near1,great*uVeg*(1.0-dryR));
      vec3 vf=mix(mead, gal, dryR);
      vec3 sandb=vec3(0.560,0.480,0.375);
      vf=mix(mix(vec3(0.640,0.560,0.430),vec3(0.470,0.440,0.300),0.55*smoothstep(0.45,0.70,frag)), vf, live);   // a dry bed: pale sand, a little scrub
      sandb=mix(sandb, col/max(lit,0.5)*1.25, 0.35);     // the sand is this country's own
      col=mix(col, mix(sandb,vf,uVeg)*lit, belt*mix(0.46, mix(0.34,mix(0.50,0.80,live),dryR), uVeg)*mix(1.0,0.55,(1.0-smoothstep(-8.0,1.0,T))));
      vec2 bw_=0.05*taper+0.45*hw; float bankK=dot(clamp((hw+bw_-dd)/max(0.1,px)+0.5,vec2(0.0),vec2(1.0))*min(vec2(1.0),2.0*bw_/px),kf)*(1.0-smoothstep(0.8,2.4,px));
      col=mix(col, vec3(0.590,0.540,0.430)*lit, bankK*thin*live*smoothstep(0.35,0.95,rise)*(0.25+0.55*smoothstep(0.42,0.62,bar))*mix(1.0,mix(0.9,0.38,uVeg*(1.0-dryR)),rvC));      // under a forest the bars are few
      float szm=dot(vec2(ra.y,rb.y),kf);
      /* What the water carries: the colour of its catchment's soil from a big wet
         river (the Amazon, the Mississippi, the Yellow), clear blue-green where a
         desert river has dropped its load in a lake or two, black-blue in the
         north where moss and frozen ground hold the soil. */
      vec3 wat=riverWater(szm,dryR,T);
      wat=mix(wat,vec3(0.520,0.435,0.275),dot(0.45*afar+0.30*mid,kf)*(1.0-dryR)*smoothstep(0.0,10.0,T));
      float brd=mix(1.0, 0.45+0.55*smoothstep(0.35,0.60,vnoise3(rm*1900.0+4.0)), (1.0-uVeg)*(1.0-smoothstep(1.0,3.0,px)));
      /* A cold year still has a summer. Show ice with the ground's own snow (3.55). */
      float frzR=smoothstep(0.16,0.80,max(gSnowC,landIce));
      float rim=bankK*rvC*smoothstep(0.54,0.82,bar);
      col=mix(col,vec3(0.720,0.650,0.510)*lit,coldBar*max(rim,rvI)*flow*live);
      wat=mix(wat, vec3(0.640,0.700,0.740), frzR);
      wat*=1.0+rvC*0.16*(vnoise3(rm*3100.0+53.0)-0.5);
      covered=clamp(water,0.0,1.0)*(1.0-0.92*rvI)*flow*brd*live*mix(0.18,1.0,smoothstep(0.35,0.95,rise));
      col=mix(col,wat,covered);
    }
    /* Distributaries share the bed's bend but never feed its flow (3.57).
       Fade the old outlets away before changing the drainage map. */
    if(outlet<0.9){
      float edge=(outlet*255.0-128.0)/80.0, px=max(0.04,gPxKm);
      float arm=gCv*(1.0-covered*trunkCover)*(1.0-landIce)*outletWeight*(1.0-smoothstep(0.25,0.46,px));
      edge+=0.23*reachC+0.16*smallB.x;
      vec3 mud=mix(col,vec3(0.59,0.54,0.43)*clamp(shade,0.7,1.2),0.45);
      col=mix(col,mud,arm*(0.26+0.35*midB.y)*(1.0-smoothstep(0.05,0.42+px,edge)));
      col=mix(col,riverWater(2.1,dryR,T)*(1.0+0.14*smallB.y),arm*clamp(0.5-edge/px,0.0,1.0));
    }
  }

  /* Freshwater lakes, DERIVED from the terrain, not authored. bake_lakes.py
     depression-fills the reconstructed elevation each keyframe, so water pools in
     every closed basin up to the lip it would spill over; that DEPTH ships as the
     sqrt-encoded _w field and is interpolated between keyframes here. So lakes sit
     IN the real basins (Baikal in its rift, the endorheic lows of Tibet, the
     Great Basin, Lake Eyre) with shorelines that follow the ground, and they grow,
     shrink and migrate WITH the terrain instead of being stamped discs. Rendered
     with the ocean's own water cues so they read as part of the landscape. */
  /* (3.33: also over ground below sea level. A lake whose floor dips under zero
     showed pale scraps of "sea" in its middle.) */
  if((z>=wl || (wl>-1.0 && mix(wqa.r,wqb.r,mixf)>0.055)) && uSchem<0.5){
    // Break the lake field's coarse grid into a natural, geography-scale
    // coastline: warp the sample point with fractal noise at three scales --
    // broad inlets, bays, and fine crenellation -- so the waterline meanders
    // instead of tracing the pixel lattice. (The present frame's field is baked
    // from real outlines, so this mostly just dresses its edge.)
    /* Rough by stretches (3.33): a shore is ragged where rock meets it and
       runs smooth where sand does; one roughness all round read as torn
       paper. Today's outlines are surveyed and need little of any of it. */
    vec2 lw=lakeWarp(sdir); vec4 wtA, wtB; float laN=1.0-clamp((uCoast.y-1.5)/4.5,0.0,1.0), lakeDepth=lakeField(uv,lw,laN,wtA,wtB);
    /* AND NO LAKE STANDS IN THE SURF (3.36). The lake maps of old ages, solved on
       10 km cells, hold hollows that lie across the shore, and those drew as a
       string of dark beads along it. Within ~20 km of the sea a hollow is the
       sea's or it has drained to it. Today's coast is surveyed, lagoons and all. */
    /* The distance is the baked one, read with the lakes: gShoreSd is worked out only
       within 220 m of sea level, and a steep coast kept its beads. */
    float dcA=wtA.g>0.002&&wtA.g<0.984 ? (wtA.g*255.0-126.0)*(32.0/124.0) : 99.0, dcB=wtB.g>0.002&&wtB.g<0.984 ? (wtB.g*255.0-126.0)*(32.0/124.0) : 99.0;
    lakeDepth*=1.0-clamp((uCoast.y-1.5)/4.5,0.0,1.0)*max(1.0-smoothstep(12.0,29.0,min(mix(dcA,dcB,mixf),gShoreSd)), gShoreSd<900.0 ? 1.0-smoothstep(0.60,0.97,gSeaRing) : 0.0);
    /* A lake fills the valleys that run into it (3.32): its shore follows the
       carved ground, up the hollows and round the spurs. */
    if(gCv>0.02) lakeDepth+=gCv*smoothstep(0.3,2.5,lakeDepth)*(1.0-smoothstep(14.0,30.0,lakeDepth))
      *(clamp(-cvS(gCv2.g,500.0)*0.09,-3.5,5.0)+4.0*smoothstep(3.0,0.6,gCv1.r*16.0)*smoothstep(3.0,4.2,gCv1.g*6.5));
    if(gPxKm<3.2 && landIce<0.5 && z>=wl && uShore.z>0.0) { float smD=smallLakes(matDir(sdir),T,Rf,zp); if(smD>lakeDepth) lakeDepth=smD; else gSmL=vec3(0.0); }     // a tarn's own colour stays out of the great lakes (3.44)
    // Anti-alias the shoreline in SCREEN space: fwidth gives the depth change per
    // pixel, so the waterline resolves to a clean ~1px edge at any zoom instead
    // of a stair-stepped block.
    float aaw=max(fwidth(lakeDepth), 0.001);
    float shore=clamp((lakeDepth-7.0)/aaw*0.85 + 0.5, 0.0, 1.0);
    shore*=1.0-landIce;                 // a frozen basin is ice, not open water
    if(uShore.z<=0.0){
    if(shore>0.002){
      float dp=clamp(lakeDepth/230.0,0.0,1.0);
      // freshwater: a touch greener/darker than the open sea, shaded shallow->deep
      vec3 lsh=vec3(0.216,0.478,0.487), lmd=vec3(0.094,0.298,0.369), ldp=vec3(0.043,0.145,0.212);
      vec3 lakeCol=mix(lsh, lmd, smoothstep(0.03,0.32,dp));
      lakeCol=mix(lakeCol, ldp, smoothstep(0.32,0.9,dp));
      // flat water surface: drop the land hillshade, add a low sun sheen
      vec3 Lsl=normalize(vec3(-0.55,0.55,0.63));
      vec3 rd=sdir*540.0+vec3(uTime*0.045);
      float q1=fbm3(rd), q2=fbm3(rd*2.6+9.0);
      vec3 wnl=normalize(vec3((q1-q2)*0.5,(q2-q1)*0.5,1.0));
      float spc=pow(clamp(dot(wnl,Lsl),0.0,1.0),44.0);
      lakeCol=lakeCol*(0.96+0.06*q1)+vec3(0.55,0.66,0.76)*spc*0.20*smoothstep(0.02,0.2,dp);
      col=mix(col, lakeCol, shore);
    }
    } else {
    /* A LAKE IS A KIND OF WATER, NOT A TINT (3.20). Every lake on the planet
       was one teal ramp -- pale at the rim, mid at 70 m, dark by 200 -- so
       Superior, Chad, the Dead Sea and a tarn in Tibet were the same paint,
       brighter than the sea beside them, with the depth drawn as contour
       rings. From orbit a lake's colour is what is in it, and the climate and
       the setting the app already carries say what that is:

       - deep, cold or clear water returns almost nothing: near black, blue;
         it is the darkest natural surface on a continent (Baikal, Superior,
         Tanganyika), which is most of why a real lake reads as water;
       - warm, rain-fed, shallow water is green with algae and silt, and the
         bottom is lost in a few metres (Victoria's gulfs, Chad, Tonle Sap);
       - where evaporation outruns inflow the water is brine over a pale
         floor -- milky turquoise -- and the shore is a white rim of salt (the
         Great Salt Lake, Urmia, the salars), wider than the lake;
       - under a glacier's snout it carries rock flour: opaque turquoise
         (Tibet's and Patagonia's lakes);
       - and in the cold it is under ice for most of the year.

       The depth is drawn by attenuation -- an exponential with the water's
       own clarity as its scale -- so there is a pale margin where the floor
       shows and no rings. */
    /* Aridity as the app measures it everywhere else: rain against what the
       air could evaporate. And a lake a big river runs THROUGH is flushed
       however dry the sky (Nasser is not the Dead Sea): the drainage says so. */
    float humL=Rf/(0.46*clamp((T+12.0)/34.0,0.16,1.35));
    float aridL=(1.0-clamp((humL-0.22)/0.42,0.0,1.0))*(1.0-smoothstep(0.45,0.72,max(drain,trunk)));
    float warmL=smoothstep(6.0,21.0,T);
    float trophL=warmL*clamp((Rf-0.16)/0.36,0.0,1.0);
    float glacL=(1.0-smoothstep(-3.0,5.0,T))*smoothstep(1400.0,3000.0,zp)*(1.0-aridL*0.5);
    if(shore>0.002){
      /* THE LAKE IS THE ERA'S WATER (3.21). 3.20 drew deep lakes at their
         true-colour value, near black -- beside a sea this app draws as a
         bright bathymetric blue, and one that changes hue with the era (the
         iron-and-algae green of the Proterozoic, the blue since the
         Jurassic). A black lake on Rodinia next to a teal ocean was a hole
         in the map, and the user said so: "too dark ... consistent with
         other bodies of water as they change color over time, accounting for
         size/reflection differences". So the lake starts from the SEA'S OWN
         hue and shallow colour for this age (the same two mixes oceanColour
         makes from uSeaTint), and departs from it only by what makes a lake
         a lake:
           - fresh water carries more dissolved organics and algae per
             metre than the open sea: a little greener, a little less blue;
           - SIZE. A small lake is darker than a large one -- less fetch, so
             a smoother surface returning less skylight, and a shorter path
             of clear water over a dark floor. Measured here as how much of
             two rings (~45 and ~90 km) is lake: a pond reads about 0.7 of
             an inland sea's tone (0.6 was tried and small lakes were still
             holes at globe zoom);
           - and the kinds 3.20 introduced (green and productive, brine,
             rock flour, ice), now as departures from that base. */
      /* READ OFF THE SATELLITE (3.42). Seen in Google Earth no two lakes near each other match: a clear deep one is
         slate to navy, a peaty one black, a shallow one jade or the tan of its own silt, a glacier's or a salt lake's
         turquoise, and the last pool of a dry one stands in a white pan. What the climate and the basin say sets
         which of these can be; the rest is the lake's own, so it is drawn by where the lake is, over 90 km. */
      float lfr=0.0;
      for(int k=0;k<8;k++){
        float ang=float(k)*0.7853982;
        vec2 lo=vec2(cos(ang),sin(ang))*(k-2*(k/2)==0 ? 2.2 : 4.5)*uTexel;
        lfr+=smoothstep(0.036,0.068, mix(texture2D(waterA,wA(uv+lw+lo)).r, texture2D(waterB,wB(uv+lw+lo)).r, mixf));
      }
      float sizeL=smoothstep(0.20,0.85,lfr*0.125);
      vec3 mlk=matDir(sdir);
      float own=gSmL.x>0.0?gSmL.y:clamp((vnoise3(mlk*71.0+13.0)-0.5)*1.7+0.5,0.0,1.0), own2=gSmL.x>0.0?gSmL.z:clamp((vnoise3(mlk*71.0+57.0)-0.5)*1.7+0.5,0.0,1.0);
      /* A GREAT LAKE IS ONE WATER (3.47). Which kind a lake is was drawn by where it lies, over 90 km: right for a pond, and in a
         lake 900 km across it changed every 90, in pale blocks. The larger the lake, the more it keeps to one middling kind, and
         what varies in it is its floor: shoals and hollows, drawn out as the water draws them, seen through its depth. */
      vec3 mlb=sizeL>0.01?drawn(mlk):mlk; float floL=sizeL>0.01?0.50*fbm3(mlb*27.0+19.0)+0.33*fbm3(mlb*83.0+5.0)+0.17*fbm3(mlb*260.0+11.0):0.5;
      float oneL=smoothstep(0.0,0.45,sizeL); own=mix(own, 0.34+0.30*vnoise3(mlk*6.0+13.0), oneL); own2=mix(own2, 0.36+0.34*vnoise3(mlk*6.0+57.0), oneL);
      /* The maps hold a great lake's floor as a few flat steps with a soft straight edge between them: the step is read at a bent
         place, and a flat floor is given its hollows. */
      float dMap=lakeDepth;
      if(sizeL>0.01){ vec3 bd=vec3(vnoise3(mlb*31.0+2.0),vnoise3(mlb*31.0+22.0),0.0)*9.0+vec3(vnoise3(mlb*97.0+2.0),vnoise3(mlb*97.0+22.0),0.0)*4.0-6.5; vec2 lb=uv+lw+bd.xy*uTexel; float we=mix(texture2D(waterA,wA(lb)).r,texture2D(waterB,wB(lb)).r,mixf); dMap=mix(lakeDepth,min(max(we*we*LAKE_DMAX,0.55*lakeDepth),7.0+(lakeDepth-7.0)*3.5),sizeL*0.85); }
      float dEff=max(dMap-7.0,0.0)*mix(1.0,0.25,aridL)*mix(1.0,mix(0.40,1.70,smoothstep(0.30,0.66,floL)),sizeL)+sizeL*min(lakeDepth-7.0,6.0)*5.0*smoothstep(0.36,0.62,floL)*lfr*0.125, shal=1.0-smoothstep(12.0,60.0,dEff*mix(0.7,1.5,sizeL));
      vec3 clearD=mix(vec3(0.075,0.108,0.128), mix(vec3(0.066,0.098,0.150),vec3(0.082,0.128,0.255),smoothstep(60.0,320.0,dEff)), smoothstep(0.15,0.8,sizeL));     // slate to navy
      clearD=mix(clearD, vec3(0.045,0.052,0.055), (1.0-warmL)*smoothstep(0.25,0.5,Rf)*smoothstep(0.55,0.8,own)*(1.0-sizeL));      // peat
      clearD=mix(clearD*vec3(0.9,1.0,0.9)+vec3(0.030,0.095,0.085)*(0.35+0.65*sizeL), clearD+vec3(0.022,0.036,0.052)*sizeL, uSeaTint);     // a great lake is a sea, and an old one is of the sea's green: dark ones on Rodinia were holes in the map
      vec3 jade=vec3(0.225,0.345,0.285), tan_=vec3(0.440,0.405,0.300), turq=vec3(0.215,0.450,0.475), alga=vec3(0.130,0.185,0.090);
      vec3 lakeCol=clearD;
      lakeCol=mix(lakeCol, alga, trophL*shal*smoothstep(0.35,0.75,own)*0.75);
      lakeCol=mix(lakeCol, jade, shal*warmL*smoothstep(0.42,0.72,own2)*(1.0-0.5*trophL)*0.85);
      lakeCol=mix(lakeCol, tan_, shal*(0.35+0.65*warmL)*smoothstep(0.62,0.86,own2*0.55+own*0.45+0.12*aridL)*0.85);
      lakeCol=mix(lakeCol, mix(turq,jade,own*0.7), max(glacL*0.85, aridL*mix(0.45,0.85,own)*mix(1.0,0.45,sizeL)));
      /* the shallows show their floor */
      float kd=mix(mix(16.0,5.0,trophL), 7.0, max(aridL,glacL));
      lakeCol=mix(lakeCol, lakeCol*1.35+vec3(0.055,0.070,0.045), 0.65*exp(-dEff/kd));
      lakeCol*=mix(vec3(0.95,1.10,0.90), vec3(1.0), uSeaTint);
      /* Where a river comes in it brings its load: a brown-green stain at the
         mouth, which is the one feature most lakes show from orbit. */
      float inflow=smoothstep(0.50,0.80,drain)*exp(-dEff/mix(60.0,11.0,sizeL))*mix(1.0,0.30+0.9*floL,sizeL);
      lakeCol=mix(lakeCol, vec3(0.330,0.310,0.215), inflow*0.55*(1.0-aridL));
      /* AND IT IS NEVER ONE COLOUR (3.33). Waves lift silt off the shallows and
         the wind draws it out in curling tongues; the open water is mottled by
         what grows in it. Both are strong in a shallow or a green lake and
         faint in a deep cold one. */
      vec3 swl=vec3(vnoise3(mlk*55.0+3.0),vnoise3(mlk*55.0+23.0),vnoise3(mlk*55.0+43.0))*0.055;
      float silt=smoothstep(0.46,0.74,fbm3((mlk+swl)*95.0+2.0))*exp(-dEff/(kd*2.6))*(1.0-0.6*glacL);
      lakeCol=mix(lakeCol, mix(jade,tan_,max(aridL,own)), silt*0.40);
      lakeCol*=1.0+(fbm3((mlk+swl*0.6)*38.0+17.0)-0.5)*mix(0.14,0.40,trophL);
      /* the pan a dry lake leaves: salt and pale mud from the shore in, as far as this lake has shrunk */
      float panL=(1.0-sizeL*(0.4+0.6*laN))*smoothstep(4.0,11.0,T)*aridL*smoothstep(0.55,1.0,aridL)*smoothstep(0.38,0.75,own2+0.25*(1.0-sizeL))*(1.0-smoothstep(1.5,9.0*own2+2.0,dEff+3.0*(fbm3(mlk*620.0+4.0)-0.5)));
      lakeCol=mix(lakeCol, mix(vec3(0.760,0.735,0.680),vec3(0.640,0.590,0.500),fbm3(mlk*240.0+8.0)), panL*0.92);
      // flat water surface: drop the land hillshade, add a low sun sheen
      vec3 Lsl=normalize(vec3(-0.55,0.55,0.63));
      vec3 rd=sdir*540.0+vec3(uTime*0.045);
      float q1=fbm3(rd), q2=fbm3(rd*2.6+9.0);
      vec3 wnl=normalize(vec3((q1-q2)*0.5,(q2-q1)*0.5,1.0));
      float spc=pow(clamp(dot(wnl,Lsl),0.0,1.0),44.0);
      lakeCol=lakeCol*(0.95+0.08*q1)+vec3(0.55,0.66,0.76)*spc*0.05;
      if(gSmL.x>0.0){
        vec3 pool=mix(vec3(0.018,0.022,0.030),vec3(0.191,0.132,0.068),smoothstep(0.38,0.88,gSmL.y));
        pool=mix(pool,vec3(0.060,0.195,0.194),smoothstep(0.56,0.98,gSmL.z));
        lakeCol=mix(lakeCol,pool*(0.90+0.18*shal),0.80*(1.0-max(aridL,glacL))*(1.0-oneL)*laN*(1.0-smoothstep(850.0,1550.0,zp)));
      }
      /* Winter. The app has one season, the year's mean: a lake whose mean
         is well below freezing is under ice most of it, in floes and leads. */
      float frz=(1.0-smoothstep(-16.0,-8.0,T))*(0.62+0.38*smoothstep(0.30,0.70,fbm3(matDir(sdir)*260.0+vec3(2.2,5.5,8.8))));
      lakeCol=mix(lakeCol, vec3(0.700,0.760,0.800)*(0.92+0.10*q1), clamp(frz,0.0,0.85));
      col=mix(col, lakeCol, shore);
    }
    /* THE LAKE'S SHORE. The field's first seven metres are drawn as land, so
       they are a ready margin: reed and wet meadow where it rains, a rim of
       salt where the lake is shrinking under the sun -- and that rim reaches
       further, over the floor the lake has already left. */
    {
      /* AND A BEACH (3.29): km to the waterline from the depth's own slope, so
         the strand has a width on the ground: sand and shingle for a km, reeds
         behind it where it rains, the old floor's pale mud where it does not. */
      float gKm=max(aaw/max(gPxKm,0.02),0.05), offK=(7.0-lakeDepth)/gKm;
      float real=smoothstep(2.5,5.5,lakeDepth);   // the field's own grain is under 2 m, and grew rings of its own
      if(real>0.0 && offK<9.0){
        float fr=vnoise3(matDir(sdir)*1100.0+6.0), px=max(gPxKm,0.05);
        float strand=clamp((1.1*fr+0.35-offK)/px+0.5,0.0,1.0)*(1.0-shore)*min(1.0,1.4/px);
        if(gSmL.x>0.0)strand*=1.0-laN*(1.0-smoothstep(850.0,1550.0,zp));
        strand*=mix(smoothstep(4.0,14.0,T)*smoothstep(0.50,0.70,vnoise3(matDir(sdir)*310.0+27.0)), 1.0, aridL);      // ice left few beaches, and rain country has them here and there: an even pale rim made every lake a drop of ink (3.54)
        float reeds=(1.0-smoothstep(0.8,3.0+4.0*fr,offK))*(1.0-shore)*(1.0-aridL)*uVeg*(1.0-landIce);
        float pan=(1.0-smoothstep(1.0,3.0+6.0*fr,offK))*(1.0-shore)*aridL*(1.0-landIce);
        col=mix(col, vec3(0.170,0.225,0.105), reeds*real*0.45*uShore.z);
        col=mix(col, mix(vec3(0.600,0.545,0.440),vec3(0.690,0.660,0.600),smoothstep(8.0,20.0,T)), pan*real*0.50*uShore.z);
        col=mix(col, vec3(0.610,0.560,0.450), strand*real*0.70*(1.0-landIce)*uShore.z);
      }
    }
    if(lakeDepth>0.08 && shore<0.998){
      float rimW=smoothstep(mix(0.4,0.08,aridL),mix(6.0,3.0,aridL),lakeDepth)*(1.0-shore)*(1.0-landIce);
      float saltL=aridL*smoothstep(8.0,20.0,T);
      vec3 rimc=mix(vec3(0.150,0.200,0.105), vec3(0.700,0.680,0.630), saltL);
      /* From close up (3.34) the wet ground round a lake is meadow, reed bed and
         bare mud in patches, thickest by the water: one dark tone to the very
         end of the field read as a hole in the ground. */
      float cl=smoothstep(2.4,1.0,gPxKm); vec3 mr=matDir(sdir);
      rimW*=mix(1.0, smoothstep(0.34,0.72,0.55*fbm3(mr*430.0+13.0)+0.45*fbm3(mr*1500.0+29.0)+0.30*smoothstep(1.0,6.5,lakeDepth)-0.10)*0.85, cl);
      col=mix(col, rimc, rimW*mix(0.38,0.62,saltL)*uShore.z);
    }
    }
  }

  /* DROWNED VALLEYS (3.22): see drownedKm. After the lakes, before the night. */
  if(z>=wl && wl>-1.0 && uSchem<0.5 && uDrown.x+uDrown.y>0.0 && gPxKm<7.0 && landIce<0.85){
    float FD=drownF(sdir);
    if(FD>0.02){
      /* The kind of coast comes from the climate: cold enough for glaciers at
         the shore, in an age that has them. Uncut by the height of this one
         pixel -- the guide already knows the coast -- except where the ground
         is far too high for a valley floor under the sea. */
      float zbD=baseElev(uv);
      float nowD=1.0-clamp((uCoast.y-1.5)/4.5,0.0,1.0);     // today only where the ice truly cut them: Norway, the west Highlands, Patagonia; the survey has the rest
      float fjD=uDrown.x*uDrown.z*(1.0-smoothstep(mix(7.0,4.5,nowD),mix(12.5,9.0,nowD),T0sl))*(1.0-smoothstep(1700.0,2600.0,zbD))*smoothstep(0.10,0.26,Rf);
      if(nowD>0.0){ vec2 gb=abs(vec2(uv.x*360.0-180.0,uv.y*180.0-90.0)-vec2(-4.0,55.2)); fjD*=1.0-nowD*(1.0-smoothstep(6.3,7.3,gb.x))*(1.0-smoothstep(5.3,6.0,gb.y)); gb=abs(vec2(uv.x*360.0-180.0,uv.y*180.0-90.0)-vec2(157.5,55.5)); fjD*=1.0-nowD*(1.0-smoothstep(6.5,7.5,gb.x))*(1.0-smoothstep(5.6,6.4,gb.y)); }     // the firths of Britain and Ireland are on the survey, and Kamchatka has plains by the sea and no fjords (3.54)
      float riD=(1.0-nowD)*uDrown.y*mix(0.50,1.0,uDrown.z)*mix(0.08,1.0,smoothstep(0.08,0.26,Rf));   // a desert's wadis hold no water between floods (3.29)
      /* THE WATER STANDS IN THE CARVED VALLEYS (3.54). Up to 3.53 it was drawn as courses of its own, smooth hooks that crossed
         ridges and ended in nothing. The ground has been cut by running water close in, and each place knows its nearest river, how
         much water that carries and its own height: a valley is flooded up to a level, as the sea flooded what the ice had deepened,
         so the shore is a contour of that ground, with its side arms, and always runs down to the sea. */
      float sD=-99.0, inD=(1.0-FD)*DROWN_KM, pxD=max(gPxKm,0.02); fjD=clamp(fjD,0.0,1.0); riD=clamp(riD,0.0,1.0);
      if(gCv>0.5){
        vec3 mD=matDir(sdir); float rvD=smoothstep(0.20,0.78,vnoise3(mD*105.0+vec3(8.8,1.1,6.6))), qD=gCv1.g*6.5;
        /* beds fall towards the sea, so an arm reaches it wherever the level does not: it may change only over hundreds of km */
        float rlD=smoothstep(0.25,0.75,vnoise3(mD*19.0+vec3(2.7,5.3,0.4)));
        float lvF=fjD*mix(240.0,560.0,rlD)*smoothstep(0.03,0.50,FD)*smoothstep(3.05,3.60,qD), lvR=riD*mix(4.0,26.0,rvD)*smoothstep(0.35,0.95,FD)*smoothstep(4.0,5.0,qD);
        float wdD=max(fjD*mix(1.8,3.6,rvD)*smoothstep(3.05,3.60,qD),riD*1.1*smoothstep(0.35,0.95,FD)*smoothstep(4.0,5.4,qD))-gCv1.r*16.0, slD=1000.0*max(gCv2.b*gCv2.b,0.03);
        if(max(lvF,lvR)>0.5)sD=min((max(lvF,lvR)-(z-wl))/slD,wdD);
        /* side arms: the lesser streams of a glaciated shore, as far up as their beds lie low */
        float lvS=fjD*smoothstep(0.06,0.45,FD)*mix(130.0,360.0,rlD);
        if(lvS>1.0)sD=max(sD,min((lvS-(z-wl))/slD,((1.0-gCvS)*8.0-4.0)-1.5*(1.0-smoothstep(0.0,0.4,fjD))));
      }
      float farD=(1.0-smoothstep(0.35,0.85,landIce));   // under an ice sheet the trough is full of ice
      float covD=clamp(sD/pxD+0.5,0.0,1.0)*farD;
      float fjS=smoothstep(0.10,0.45,fjD);
      if(covD>0.002){
        /* The sea's own hue for the age, as the lakes take it: a fjord is
           hundreds of metres deep to its walls, so it is the deep tone with a
           thin margin; a ria is a shallow estuary, greener, with a wide one. */
        vec3 hueD=mix(vec3(0.128,0.300,0.300), vec3(0.084,0.184,0.336), uSeaTint);
        vec3 shD=mix(vec3(0.300,0.612,0.545), vec3(0.165,0.447,0.590), uSeaTint);
        vec3 deepD=mix(mix(hueD*1.15,shD,0.42), hueD*1.18, fjS);
        deepD=mix(deepD, mix(shD,vec3(0.200,0.490,0.650),0.5*uSeaTint), 0.85*(1.0-smoothstep(2.0,22.0,inD)));
        vec3 edgD=mix(vec3(0.240,0.370,0.350), vec3(0.200,0.330,0.420), fjS);
        vec3 wD=mix(edgD, deepD, smoothstep(0.0,mix(1.6,0.7,fjS),sD));
        vec3 rdD=sdir*540.0+vec3(uTime*0.045);
        wD*=0.95+0.10*fbm3(rdD);
        float frD=(1.0-smoothstep(-16.0,-9.0,T0sl))*(0.55+0.45*smoothstep(0.35,0.65,fbm3(matDir(sdir)*260.0)));
        wD=mix(wD, vec3(0.700,0.760,0.800), clamp(frD,0.0,0.85));
        col=mix(col, wD, covD);
      }
      if(uDrown.w>0.5) col=uDrown.w<1.5 ? vec3(clamp(FD,0.0,1.0),clamp(inD/90.0,0.0,1.0),0.0) : uDrown.w<2.5 ? vec3(fjD,riD,covD) : vec3(sD>0.0?1.0:0.0, clamp(-sD/20.0,0.0,1.0), 0.0);
    }
  }

  /* THE AIR BETWEEN (3.32): a thin blue veil over the land, thicker where it is
     low and damp. It is most of why ground seen from orbit is never as strong
     in colour as the same ground from a plane. */

  if(uSchem>0.001){
    float lum=dot(col,vec3(0.299,0.587,0.114));
    vec3 s=(z<wl)?vec3(0.16,0.28,0.40):vec3(0.86,0.83,0.74);
    s*=(0.82+0.36*lum);
    col=mix(col,s,uSchem);
  }

  /* EVAPORITE. A drained basin left to the ordinary land palette is coloured
     by elevation and rainfall like anywhere else, which at -2 km reads as dark
     lowland -- not the blinding white salt pan the card describes. Salt is what
     was actually on that floor: up to 2 km of it. Bright, desaturated, almost
     flat-lit because a pan has no relief to shade, and faintly mottled so it
     reads as crust rather than paint. Brighter still on the lowest ground,
     where the brine evaporated last and the crust is thickest. */
  if(wl<-50.0 && z>=wl){
    /* KEEP THE HILLSHADE. The first version blended a flat colour over col at
       0.90 -- and col already carries all the shading, so the basin came out as
       a featureless white sheet with no relief, no escarpments and no sense of
       being a hole at all. Carrying the existing luminance across instead means
       the salt is an ALBEDO, which is what it physically is: the crust is pale,
       the topography underneath it still catches the light. */
    float pan=clamp((z-wl)/700.0,0.0,1.0);          // 0 at the brine edge
    float crust=0.93+0.09*fbm3(sdir*130.0)+0.06*fbm3(sdir*430.0)
                    +0.04*fbm3(sdir*1100.0);
    // Off-white, not paper. A salt pan is grey-buff with dust on it; pure white
    // reads as cloud or ice, and at this size it blew out to a silhouette.
    vec3 salt=vec3(0.700,0.684,0.640)*crust;
    salt=mix(vec3(0.545,0.508,0.430)*crust, salt, pan);   // damp sabkha at the rim
    /* The shade multiplier has to CENTRE ON ONE, or it stops carrying the
       hillshade and starts amplifying it: at 1.48 on already-bright ground the
       result clipped past white and the pan went back to being a flat sheet,
       which is the bug this line was added to fix. Divide by a mid-tone, clamp
       tightly either side, and cap the result below pure white so the crust can
       never saturate. */
    float lum=dot(col, vec3(0.299,0.587,0.114));
    salt*=clamp(lum/0.55, 0.38, 1.06);
    salt=min(salt, vec3(0.855,0.845,0.815));
    /* THE PAN IS THE FLOOR, NOT THE WHOLE BASIN. Two things were wrong. The
       depth term was inverted -- it darkened the ground nearest the old
       shoreline and left the deep floor bright, the opposite of a hole. And the
       salt ran right to the edge of the mask, so the boundary was the mask's own
       2048-wide staircase rather than a shore, which is the hard jagged rim.

       Evaporite settles where the brine stood longest: on the floor. The walls
       are bare slope. Fading the salt out over the last few hundred metres of
       depth gives the basin sloping sides instead of a cliff of paint, and
       hides the mask edge behind a gradient at the same time. */
    float saltAmt = smoothstep(0.30, 0.70, dryb)
                  * (1.0 - smoothstep(-1100.0, -250.0, z));
    col=mix(col, salt, 0.80*saltAmt);
  }
  /* THE SUN AND THE AIR -- GLOBE ONLY (_air.glsl). The flat map is a data plate
     meant to be read whole, so it stays fully lit; only the sphere, which reads
     as a body in space, gets a day side. The sun is fixed in VIEW space, so the
     dusk line holds a steady place on screen while the spinning Earth carries
     continents through it. Last of all, after the salt: until 3.23 a drained
     basin was painted over the light, and shone on the night side. */
  if(uSchem<0.5 && uMapProj<0.5)
    { gSeaP=sdir; col=sunAndAir(col,normalize(vVN),normalize(-vVP),
                  z<wl ? (1.0-smoothstep(0.42,0.62,min(col.r,min(col.g,col.b))))*(1.0-0.9*sa_g) : 0.0); }
  /* The sheet's alpha is the OCEAN MASK of this keyframe -- 0.5 water, 1 land
     -- which is what lets the lite material keep the coastline sharp between
     two sheets: it takes the interpolated height's own verdict and blends only
     the sheet(s) that agree with it. HALF, NOT ZERO: a sheet that ships goes
     through a 2-D canvas on its way to a PNG, and a canvas stores premultiplied
     colour, so anything under alpha 0 comes back black -- the first shipped
     sheets had black oceans. Under 0.5 the colour halves and is restored to
     within a level. On screen alpha is always 1. */
  /* ?show=N draws one gate as grey: 1 gErg, 2 atlasGate, 3 gArc, 4 reliefEnv,
     5 dissectGate, 6 rug, 7 gShort, 8 fract(phi) and 9 fract(chi) -- the fold
     and drainage coordinates as sawtooth ramps, which read as clean bands when
     the 16-bit decode is exact and as speckle when a tap has blended bytes --
     10 the relief deficit, 11 the erosion relief's gate, 12 its height
     (grey 0.5 is zero, +-400 m to white and black) and 13 its hillshade alone
     on a flat base; 14 the albedo before any lighting and 15 the lighting
     alone -- which is how a two-toned prism was found to be COLOUR; 16 the
     material coordinate itself (a ~200 km noise on it), which must not jump
     at a keyframe. */
  if(uShow>0.5 && z>=wl){
    float v = uShow<1.5 ? gErg : uShow<2.5 ? atlasGate(z) : uShow<3.5 ? gArc
            : uShow<4.5 ? reliefEnv(z,rug) : uShow<5.5 ? dissectGate(z,rug) : uShow<6.5 ? rug
            : uShow<7.5 ? gShort : uShow<8.5 ? fract(gFoldP.x)*gFoldW
            : uShow<9.5 ? fract(gDrnP.x)*step(0.001,gDrnW)
            : uShow<10.5 ? gEroD : uShow<11.5 ? gEroOwn
            : uShow<12.5 ? 0.5+gEroH/800.0
            : clamp(dot(normalize(vec3(-gEroE, gEroN, 300.0)), normalize(vec3(Lh,0.63))),0.0,1.0);
    col=vec3(clamp(v,0.0,1.0));
    if(uShow>13.5) col = uShow<14.5 ? gAlb : uShow<15.5 ? vec3(clamp(gShd*0.62,0.0,1.0))
                     : uShow<16.5 ? vec3(seamNoise(matDir(sdir),30.0,0.0), seamNoise(matDir(sdir),30.0,7.0), 0.5)
                     : vec3(clamp(uShow<17.5 ? gDbgV.x : uShow<18.5 ? gDbgV.y : uShow<19.5 ? gDbgV.z : gDbgV.w, 0.0, 1.0));
    if(uShow>20.5) col=gDbgE;
  }
  /* ?shdbg=1: the waterline's decision as colour (red the coast distance
     about mid-grey, green how far it is trusted, blue land). It is how the
     round found that three in-shader smoothings were all deciding correctly
     and the stairs were in the mask. */
  if(uShoreB.z>0.5) col=vec3(clamp(0.5+gShoreSd/28.0,0.0,1.0), gShoreTr, z>=wl?1.0:0.0);
  gl_FragColor=vec4(col, uMapProj>1.5 ? (z<wl?0.5:1.0) : 1.0);
}
