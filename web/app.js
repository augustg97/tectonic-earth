/* Tectonic Earth -- the application. index.html loads this after three.min.js
   and shaders.js (generated from web/shaders/*.glsl by build/check_shader.py);
   build_site.py inlines all three into the single deployed docs/index.html.
   Edit the shaders in web/shaders/, never here. */
const DEG=Math.PI/180;
const $=s=>document.querySelector(s);
/* Opening state is "press play and watch Earth's history run": start at the
   deep end, travel forward. `dir` is added to the AGE, so dir=-1 makes the age
   count down, which is time moving forwards — and on the timeline, forwards is
   left-to-right, 1000 Ma toward +250 Myr. Plate boundaries start off; they are
   a specialist overlay and they crowd the first look at the globe. */
const state={
  age:1000, view:'globe', shade:'sat', playing:false, dir:-1, speed:3,
  /* Render quality. 'auto' keeps native resolution until the measured frame
     interval says the GPU cannot -- an M1 driving a 5K display runs this
     terrain shader at 3 fps, and a slideshow is also not the model at its
     best. Auto steps the RENDER scale (terrain only -- labels, panels and
     lines are DOM/overlay and stay native-sharp) and steps back up when
     there is headroom. 'full' pins native; 'balanced'/'perf' pin lower. */
  quality:(function(){try{return localStorage.getItem('te_quality')||'auto';}catch(e){return 'auto';}})(),
  /* clouds: the satellite cloud layer (paused time only); weather: whether it
     moves. Reduced motion starts with the weather still (the Atlas port). */
  layers:{boundaries:false,vectors:false,hotspots:false,labels:true,rotate:false,
          clouds:true,weather:!matchMedia('(prefers-reduced-motion: reduce)').matches},
  rot:0, tilt:0, zoom:3.05, selPlate:null,
  // rot/tilt are the LONGITUDE and LATITUDE of the point the camera looks at.
  // gtilt and head are the Google Earth pair layered on top: how far the camera
  // leans off that point's vertical, and which way it faces once it has. Both
  // zero reproduces the old straight-down-the-normal view exactly, which is what
  // keeps this from being a regression on every framing verified so far.
  gtilt:0, head:0, spin:1, mapLon:0
};
let DATA={};   // timeline, boundaries, plates, hotspots, labels
let ELI=[], RNI=[], MOI=[], WLI=[], SFI=[], OCI=[], VLI=[], PLI=[], ICI=[], TCI=[], BMI=[], GMI=[], FRI=[], FQI=[], FXI=[];   // elevation / rainfall / motion / lake-depth / surface-process / ocean-structure / displacement fields
let WOLD=null, WOLD_TEX=null;         // present-day lakes minus the Holocene ones
const MOTDATA=new Map();      // keyframe -> decoded motion pixels (CPU side)
/* UNIFIED IMAGE+TEXTURE RESIDENCY (crash fix, 2026-07-30 evening).

   The first ImageBitmap loader decoded every field at fetch time and kept the
   bitmap in the per-kind arrays forever. A decoded bitmap holds its full
   uncompressed raster -- on macOS usually an IOSurface, invisible to RSS --
   and the prefetch pump fetches all ~2,510 files: measured 3,150 MB pinned
   within seconds of boot, ~19 GB by completion. The GPU process dies within
   minutes ("Aw, Snap!", error 5), fastest while dragging the globe, and the
   thrash on the way down is itself jank.

   So decoded pixels are now a WINDOW, not an archive. One cache entry per
   kind+keyframe owns BOTH the decoded bitmap and the GPU texture built from
   it; they are accounted and evicted together (never dispose one and keep the
   other -- a context restore would try to re-upload from a closed bitmap).
   The prefetch pump only warms the browser's HTTP cache, which stores the
   COMPRESSED bytes (~127 MB for the whole timeline) and is exactly the store
   the old <img> pipeline leaned on; re-decoding a frame that left the window
   is a ~1 ms disk-cache hit plus an off-thread decode.

   Budget counts w*h*8 per entry -- decoded copy plus GPU copy -- so ~4-5
   keyframes stay warm around the viewer on a desktop, fewer on low-memory
   devices. */
const TEXCACHE=new Map(); let texClock=0, _texBytes=0;
/* WHAT THE MACHINE IS (3.41.1). How much to hold and how fine to draw was read
   off the core count and the memory the browser reports, and a browser that
   guards its user's privacy reports two cores and little memory on any Mac. The
   graphics card's name is the better witness: every Apple M chip has eight cores
   and eight gigabytes or more. A report may be raised by it, never lowered.
   Where the name says nothing, pyrWarm() times the card itself, and the number
   of workers grows for as long as more of them get more done (_poolGrow). */
const MACHINE=(()=>{
  const cores=navigator.hardwareConcurrency||0, mem=navigator.deviceMemory||0; let gpu='';
  try{ const c=document.createElement('canvas'); c.width=c.height=1; const g=c.getContext('webgl2'), x=g&&g.getExtension('WEBGL_debug_renderer_info');
    if(g){ gpu=String(g.getParameter(x?x.UNMASKED_RENDERER_WEBGL:g.RENDERER)||''); const l=g.getExtension('WEBGL_lose_context'); if(l)l.loseContext(); } }catch(e){}
  const chip=/Apple M\d+( (Pro|Max|Ultra))?/.exec(gpu);
  return {said:{cores,mem},gpu:chip?chip[0]:gpu.slice(0,60),cores:Math.max(cores||4,chip?8:0),mem:Math.max(mem||8,chip?8:0),top:cores>=12||!!chip&&/Max|Ultra/.test(chip[0])};
})();
/* The floor matters: a bound PAIR accounts ~300 MB at 8 bytes/px, and a
   budget below that would evict the very textures being drawn -- permanent
   thrash. 360 keeps one pair plus a little headroom on small devices. */
const TEX_BUDGET=(MACHINE.mem<8?360:800)*1048576;      // 800 holds eight ages since each is held once (3.48); 950 held six
/* Decode-ahead order is by VISUAL IMPORTANCE, not array order: elevation and
   rainfall define the frame, displacement and material coordinates define
   how time LOOKS between frames (uWarp/uMat), and the rest refine. The
   FIELD_KINDS order put m/w/d/o ahead of v/p, so at playback speed the
   decode budget was spent before the motion model ever got a slot --
   measured 33-48% of playback frames with uWarp or uMat dark. */
const KIND_PRIORITY=['e','r','v','p','i','w','d','o','m','t','b','g','f','q','x'];
const _bmPending=new Map();   // kind+i -> in-flight decode promise
/* Textures bound to the material in the last couple of frames are PINNED
   against eviction. Without this, a fast slider scrub floods the cache with
   new decodes, the budget evicts the least-recently-TOUCHED entries -- which
   are exactly the pair still on screen, because the scrub stopped touching
   them -- and three.js is left holding a disposed texture whose source
   bitmap is closed: the globe renders BLANK until the target pair lands. */
let _frameNo=0; const _boundAt=new Map();
/* Scrubbing = the age moved more than a keyframe for 2+ consecutive frames
   (one big frame is a JUMP and decodes immediately; a run of them is a drag).
   While scrubbing, no new decodes start at all: createImageBitmap cannot be
   cancelled, so every age the slider sweeps past would otherwise queue ahead
   of the age the user finally stops on -- measured 1.37 s from release to
   render, almost all of it stale decodes draining. The stale pair stays on
   screen (pinned above), resident spans still bind live, and the target
   decodes the moment the drag settles. */
let _scrubN=0,_scrubbing=false;
/* The view glides (3.32): a wheel step eases to its new height, and a globe let
   go while turning runs on a moment. Anything else that moves the camera ends it. */
const _glide={zoom:null,z:0,on:false,vx:0,vy:0,at:0,r:0,t:0}, _calm=matchMedia('(prefers-reduced-motion: reduce)').matches;
function glide(dt){
  if(_glide.zoom!==null){
    if(state.zoom!==_glide.z)_glide.zoom=null;
    else{ const d=_glide.zoom-state.zoom; state.zoom=_calm||Math.abs(d)<0.0004?_glide.zoom:state.zoom+d*(1-Math.exp(-dt*13)); _glide.z=state.zoom; if(state.zoom===_glide.zoom)_glide.zoom=null; }
  }
  if(_glide.on){
    if(dragging||state.rot!==_glide.r||state.tilt!==_glide.t||Math.hypot(_glide.vx,_glide.vy)<0.004){_glide.on=false;return;}
    state.rot+=_glide.vx*dt; state.tilt=Math.max(-1.3,Math.min(1.3,state.tilt+_glide.vy*dt)); const k=Math.exp(-dt*4.2); _glide.vx*=k; _glide.vy*=k; _glide.r=state.rot; _glide.t=state.tilt;
  }
}
let _lastBoundE=-1;   // which elevation keyframe is on screen (diagnostics + scrub stepping)
function nearestResidentE(target){
  let bi=-1,bd=1e9;
  for(const[k,v]of TEXCACHE){
    if(k.charCodeAt(0)!==101||!v.bm)continue;   // 'e' entries only
    const i=+k.slice(1), d=Math.abs(i-target);
    if(d<bd){bd=d;bi=i;}
  }
  return bi;
}
const _bmMissing=new Set();   // kind+i whose file genuinely 404s (legit: not every keyframe has every kind)
/* THE REQUEST BROKER (the Atlas port, 2026-09-07; web/loader.js). Every
   field, sheet and imagery fetch goes through one bounded queue: the same URL
   is one request however many callers want it, the keyframes the viewer is
   at go first, and a seek cancels the queued and in-flight requests for
   keyframes it left behind -- retargetLoads() in loop() -- so a fast series
   of jumps does not drain a backlog of ages nobody is looking at ahead of the
   one they stopped on. Six concurrent fetches and an 8 MiB compressed LRU
   are Atlas's starting settings; the browser's HTTP cache is still the
   compressed archive, and decoded pixels stay the residency WINDOW above.

   MISSING IS NOT UNAVAILABLE. Only a 404/410 marks a field absent at a
   keyframe (legitimate: not every keyframe has every kind). A timeout, an
   abort, a 5xx or a network failure is retried after three seconds, and a
   request a seek superseded is no outcome at all -- the old loader recorded
   every settled fetch as tried, so one dropped packet made a field
   permanently missing until reload. */
const LOADER=new TectonicLoader({concurrency:6,maxBytes:8*1048576});
/* The pictures that are fetched once and used for the whole visit (ground, ice, desert, sea floor, storms, the ice's edge).
   One dropped connection left the planet without them until a reload: now they are asked for again after 3, 12 and 48 s,
   unless the server says there is no such file (3.48). `as` is how the answer is read: a download can break off halfway. */
function grab(url,as,tries=4){
  return fetch(url).then(r=>{if(r.ok)return r[as](); const e=new Error(url+' '+r.status); e.status=r.status; throw e;})
    .catch(e=>{ if(tries<2||e.status===404||e.status===410)throw e; return new Promise(go=>setTimeout(go,3000*4**(4-tries))).then(()=>grab(url,as,tries-1)); });
}
const _fieldRetryAt=new Map();   // kind+i -> performance.now() before which a transient failure is left alone
let _decodeEMA=0;                // ms an elevation-sized createImageBitmap takes here (sizes the playback look-ahead)
function fieldBlob(i,kind,priority){return LOADER.get(fieldSrc(fieldFile(i,kind)),priority,i);}
function _fieldFailed(key,error){
  if(error&&error.superseded)return;                              // a seek moved on: not an outcome
  if(!TectonicLoader.retryable(error)){_bmMissing.add(key);_fieldTried.add(key);return;}   // absent at this keyframe
  _fieldRetryAt.set(key,performance.now()+3000);                  // transient: ask again in a while
}
function _cacheTouch(e){e.u=++texClock;}
/* Eviction never takes the pair the age asks for, even before it is bound:
   during the overlap between an old on-screen pair and an incoming one, the
   LRU sees the incoming elevations as cold (nothing has drawn them yet) and
   the old ones as pinned, and with a full window it would evict the very
   textures the seek is waiting for -- a stall that looked like a slow
   network. Guard the requested pair's essential kinds and stacks. */
function _cacheEvict(keepKey){
  const guard=new Set(keepKey?[keepKey]:[]);
  if(DATA.timeline){const f=frameAt(state.age);
    for(const k of ['e','r','v','p','i']){guard.add(k+f.i);guard.add(k+f.j);}
    guard.add('s'+f.i);guard.add('s'+f.j);}
  while(_texBytes>TEX_BUDGET&&TEXCACHE.size>1){
    let victim=null,best=Infinity;
    for(const[k,v]of TEXCACHE){
      if(guard.has(k))continue;
      const ba=_boundAt.get(k);
      if(ba!==undefined&&_frameNo-ba<3)continue;   // on screen -- never evict
      if(v.u<best){best=v.u;victim=k;}}
    if(victim===null)break;
    const v=TEXCACHE.get(victim);
    _texBytes-=v.b;
    if(v.t)v.t.dispose();
    if(v.bm&&v.bm.close)v.bm.close();
    TEXCACHE.delete(victim);
  }
}
/* Decode one field into the residency window (idempotent, off-thread). The
   fetch is a cache hit whenever the prefetch pump has been past this file. */
/* How many keyframes off a map is still worth keeping. Four; but playback makes ground for an age five or six ahead
   (pumpRoll), and its maps were decoded, thrown away as too far off and decoded again, frame after frame, until the clock
   came nearer: 287 of 493 at 10 Myr/s, and the ground late for want of them (3.48). */
function _mapReach(cur){ return state.playing&&_mo.next>=0?Math.max(4,Math.abs(_mo.next-cur)):4; }
function ensureBitmap(kind,i,force){
  if(!_BITMAPS)return Promise.resolve();
  /* During a scrub only ELEVATION decodes: crust shape is what "change over
     time" means on screen, the climate colouring rides uniforms that already
     track the slider, and every non-elevation decode would queue ahead of the
     next crust step. */
  if(_scrubbing&&!force&&kind!=='e')return Promise.resolve();
  const key=kind+i;
  const e0=TEXCACHE.get(key);
  if(e0&&e0.bm||_inStack(kind,i))return Promise.resolve();
  if(_bmMissing.has(key)||fieldAbsent(i,kind))return Promise.resolve();
  if((_fieldRetryAt.get(key)||0)>performance.now())return Promise.resolve();
  const p0=_bmPending.get(key); if(p0)return p0;
  // Elevation defines the world, then the kinds that define how time LOOKS
  // between keyframes (KIND_PRIORITY), then the rest.
  const pri=kind==='e'?20:(kind==='r'||kind==='v'||kind==='p')?15:10;
  let t0=0, arms;
  const p=fieldBlob(i,kind,pri)
    .then(async b=>{if(kind==='d')arms=await riverArms(b,i).catch(()=>undefined); t0=performance.now();return createImageBitmap(b,{imageOrientation:'flipY',
      premultiplyAlpha:'none',colorSpaceConversion:'none'});})
    .then(bm=>{
      _bmPending.delete(key);
      if(kind==='e'){const ms=performance.now()-t0;_decodeEMA=_decodeEMA?_decodeEMA*0.8+ms*0.2:ms;}
      /* A scrub kicked decodes for every age the slider swept past; by the
         time one completes the viewer may be hundreds of Myr away. Inserting
         it would evict something wanted; close it instead -- the HTTP cache
         still holds the compressed bytes if that age comes back. */
      const cur=DATA.timeline?frameAt(state.age).i:i;
      let lim=4;
      if(_scrubbing&&kind==='e'){
        const nb=nearestResidentE(cur);
        lim=Math.max(4,nb<0?1e9:Math.abs(nb-cur));   // closer than what's shown
      }
      if(Math.abs(i-cur)>Math.max(lim,_mapReach(cur))){bm.close&&bm.close();return;}
      const e={bm,arms,t:null,u:0,b:bm.width*bm.height*8};
      TEXCACHE.set(key,e);_texBytes+=e.b;_cacheTouch(e);
      _cacheEvict(key);
    })
    .catch(err=>{_bmPending.delete(key);_fieldFailed(key,err);});
  _bmPending.set(key,p);
  return p;
}
function fieldImage(kind,i){
  if(_BITMAPS){const e=TEXCACHE.get(kind+i);return(e&&e.bm)||null;}
  return (kind==='e'?ELI:kind==='r'?RNI:kind==='w'?WLI:kind==='d'?SFI:kind==='o'?OCI:kind==='v'?VLI:kind==='p'?PLI:kind==='i'?ICI:kind==='t'?TCI:kind==='b'?BMI:kind==='g'?GMI:kind==='f'?FRI:kind==='q'?FQI:kind==='x'?FXI:MOI)[i]||null;
}
/* Once a map is on the card its unpacked picture is dead weight, 33 MB for the heights alone, and every age was held twice
   (3.48). What stays in its place says how large it was. Two kinds are read by the page itself (_m, _p) and keep theirs.
   A lost context has nothing to fill such a texture from again: stacksLost() lets them go and they are decoded anew. */
function _bmShed(e){
  const b=e.bm; if(!b||b.gone||!b.close)return; const w=b.width, h=b.height; b.close(); e.bm={width:w,height:h,gone:true,close(){}};
  const less=e.b-w*h*(e.one?1:4); if(less>0){e.b-=less;_texBytes-=less;}
}
function getTex(kind,i){
  const key=kind+i;
  let e=TEXCACHE.get(key);
  let src=null;
  if(_BITMAPS){
    if(!e||!e.bm)return null;             // not decoded into the window yet
    src=e.bm;
  }else{
    src=(kind==='e'?ELI:kind==='r'?RNI:kind==='w'?WLI:kind==='d'?SFI:kind==='o'?OCI:kind==='v'?VLI:kind==='p'?PLI:kind==='i'?ICI:kind==='t'?TCI:kind==='b'?BMI:kind==='g'?GMI:kind==='f'?FRI:kind==='q'?FQI:kind==='x'?FXI:MOI)[i];
    if(!src)return null;
    if(!e){e={bm:null,t:null,u:0,b:(src.width*src.height*8)||2097152};
      TEXCACHE.set(key,e);_texBytes+=e.b;}
  }
  if(!e.t){
    const t=new THREE.Texture(src);
    // Field data, not colour: keep it linear and unfiltered by mipmaps so
    // elevation isn't averaged across scales before the shader reads it.
    t.colorSpace=THREE.NoColorSpace;
    // Bitmaps are baked pre-flipped: UNPACK_FLIP_Y_WEBGL is ignored for
    // ImageBitmap uploads by spec, so flipY must not be left on.
    if(_BITMAPS)t.flipY=false;
    /* NEAREST for the plate-slot raster only. Every other field is a
       quantity and wants smoothing; a slot is a LABEL, and interpolating
       between slot 3 and slot 17 gives slot 10 -- a plate that is not there,
       whose rotation would carry that crust's texture somewhere arbitrary. */
    const nearest=(kind==='p'||kind==='q'||kind==='x');   // q: 16-bit byte pairs cannot be filtered as bytes; the shader interpolates the decoded values
    t.minFilter=nearest?THREE.NearestFilter:THREE.LinearFilter;
    t.magFilter=nearest?THREE.NearestFilter:THREE.LinearFilter;
    t.generateMipmaps=false; t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping;
    /* Heights and rain are grey, and every shader reads their red alone: one byte a point on the card where four lay (3.48). */
    if((kind==='e'||kind==='r')&&_sq.get('red')!=='0'){t.format=THREE.RedFormat;t.unpackAlignment=1;e.one=true;}
    t.needsUpdate=true;
    if(_BITMAPS&&kind!=='m'&&kind!=='p')t.onUpdate=()=>_bmShed(e);
    if(e.arms)t.arms=e.arms;
    e.t=t;
  }
  _cacheTouch(e);
  _cacheEvict(key);
  return e.t;
}
/* THE SMALL-FIELD STACK (2026-09-03). A fragment shader has 16 texture units
   on real GPUs (MAX_TEXTURE_IMAGE_UNITS: Apple/ANGLE Metal, most desktop GL)
   and 32 on the software GL the WP-10 rounds were reviewed on, so the samplers
   rounds 2-3 added linked there and failed here -- "texture image units count
   exceeds MAX_TEXTURE_IMAGE_UNITS(16)" and a black globe (README 7.17). The
   four small per-keyframe fields (_t, _f, _q, _x) now share one 1024x1024 RGBA
   texture per keyframe, composed ON THE GPU from the decoded bitmaps as they
   land: texSubImage2D through copyTextureToTexture, no canvas, so nothing is
   premultiplied and the 16-bit byte pairs of _q and _x survive. The layout is
   documented at the FRAG uniforms (stkFore, stkTect, foldTaps): _f rows 0-511
   full width; _t rows 512-767 twice side by side, so the right-hand copy wraps
   at the dateline; _q at (0,768), _x at (512,768). A stack is a TEXCACHE entry
   ('s'+i, 11 MB, no bitmap), so the budget and eviction treat it like a field;
   `have` records the bands filled so far, and bindStacks() sends a band that
   one keyframe of the pair lacks to the other, which is the per-field fallback
   the separate samplers had. Terrain shader: 20 units -> 16; check_shader.py
   counts them. */
const STK_W=1024, STK_H=2816, STK_BYTES=STK_W*STK_H*4;
const STK_BANDS={f:[[0,0]], b:[[0,512]], t:[[512,512]], q:[[0,768]], x:[[512,768]], i:[[0,1024]], g:[[0,2048]]};   // _g, what the ground is made of (3.44): 1024x768; _i, the ice map (3.28): 1024x1024, sea below land, full width (3.38)
let _stkZero=null; const _stkPos=new THREE.Vector2();
function stackEntry(i){
  const key='s'+i; let e=TEXCACHE.get(key);
  if(!e){
    if(!_stkZero)_stkZero=new Uint8Array(STK_BYTES);
    const t=new THREE.DataTexture(_stkZero,STK_W,STK_H,THREE.RGBAFormat,THREE.UnsignedByteType);
    t.colorSpace=THREE.NoColorSpace; t.premultiplyAlpha=false;
    t.flipY=!_BITMAPS;   // bitmaps are pre-flipped; an <img> fallback is not
    t.minFilter=THREE.LinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=false;
    t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping; t.needsUpdate=true;
    e={bm:null,t:t,u:0,b:STK_BYTES,have:new Set()};
    TEXCACHE.set(key,e); _texBytes+=e.b;
  }
  return e;
}
/* Fill whichever bands of keyframe i's stack have landed. get(kind) is the
   caller's own binder (bindTex / gT / T): it may kick a decode and return
   null, in which case the band waits for a later frame, exactly as a late
   texture did. Returns the stack entry. */
function stackFill(i,get){
  const e=stackEntry(i); _cacheTouch(e); _boundAt.set('s'+i,_frameNo);      // in use from the first moment: with the store full it was let go while it was being filled (3.48)
  let gl=null;
  for(const k in STK_BANDS){
    if(e.have.has(k))continue;
    const src=get(k); if(!src)continue;
    const img=src.image||src;                        // a THREE.Texture, or a bare bitmap
    if(!gl){gl=renderer.getContext(); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE);}
    for(const xy of STK_BANDS[k])renderer.copyTextureToTexture(_stkPos.set(xy[0],xy[1]),{image:img},e.t);
    e.have.add(k);
    /* It lives in the stack from here on, and was kept twice, 13 MB an age. A stack that is let go has its parts decoded anew (3.48). */
    const m=_BITMAPS&&TEXCACHE.get(k+i); if(m){ if(m.t)m.t.dispose(); if(m.bm&&m.bm.close)m.bm.close(); _texBytes-=m.b; TEXCACHE.delete(k+i); }
  }
  _cacheTouch(e); _boundAt.set('s'+i,_frameNo);
  return e;
}
/* Bind the pair's stacks and the flags and selectors that go with them. SA is
   keyframe i's entry, SB keyframe j's (the same entry for a still). A band
   missing from one keyframe reads from the other: _t and _f from i, else j;
   the _q/_x A-taps from i, else j; their B-taps from j, else i -- "one
   missing: a still", as the separate samplers had it. */
/* The craters that show at an age (3.44): the eight widest on land then, each at today's address of its crust, which is what matDir()
   gives. `sl` in hotspots.json is how long, in Myr, one stayed to be seen. */
function cratersAt(u,age){
  if(!u.uCrat||!DATA.hotspots||u.uCrat.at===age)return; u.uCrat.at=age; const o=[];      // each material keeps its own list
  for(const h of DATA.hotspots){ if(h.k!=='impact'||!(age<=h.age)||age<h.age-(h.sl||0)*1.02||age<2||(h.tr&&h.tr[0][0]!==0)||(!h.tr&&h.age>5))continue;
    const lo=(h.tr?h.tr[0][1]:h.lon)*DEG, la=(h.tr?h.tr[0][2]:h.lat)*DEG; o.push([h.d/2,lo,la,Math.pow(Math.max(0,1-(h.age-age)/Math.max(h.sl*1.02,1)),0.6)*Math.min(1,(h.age-age)/0.3+0.2)]); }
  o.sort((a,b)=>b[0]-a[0]); for(let i=0;i<8;i++){ const c=o[i], v=u.uCrat.value[i]; if(c)v.set(Math.cos(c[2])*Math.cos(c[1]),-Math.sin(c[2]),Math.cos(c[2])*Math.sin(c[1]),c[0]); else v.set(0,0,0,0); u.uCratF.value[i]=c?c[3]:0; }
}
function bindStacks(u,SA,SB,age){
  cratersAt(u,age===undefined?state.age:age);
  u.stkA.value=SA.t; u.stkB.value=SB.t;
  const hA=SA.have, hB=SB.have, has=(k)=>hA.has(k)||hB.has(k);
  u.uTect.value=has('t')?1.0:0.0;
  if(u.uStkRock)u.uStkRock.value.set(hA.has('g')?1:0, hB.has('g')?1:0);
  if(u.uStkMem)u.uStkMem.value=hA.has('b')?0:hB.has('b')?1:-1;   // what the crust remembers (3.43)
  u.uFore.value=has('f')?1.0:0.0;
  u.uFoldOn.value=has('q')?1.0:0.0;
  u.uDrainOn.value=(has('x')&&!_sq.has('nodrain'))?1.0:0.0;
  u.uStkSel.value.set(hA.has('t')?0:1, hA.has('f')?0:1, hA.has('q')?0:1, hA.has('x')?0:1);
  u.uIceMap.value.set(hA.has('i')?1:0, hB.has('i')?1:0);
  if(u.uTrench)u.uTrench.value.set(hA.has('f')?1:0, hB.has('f')?1:0, u.uTrench.value.z);
  u.uStkSelB.value.set(hB.has('q')?1:0, hB.has('x')?1:0);
}
/* The present frame's lake field holds the REAL lakes, traced from Natural
   Earth. Most of the big ones are Holocene: the Great Lakes date from about
   14 ka, when the Laurentide ice sheet withdrew, and Ladoga and Great Slave are
   the same story. The keyframes are 5 Myr apart, so interpolating those lakes
   out of the present frame left them visible ~4 Myr either side of today —
   the Great Lakes sitting there in the Pliocene, which is simply false.

   So they are baked separately (phan_0000_wold.webp is the present WITHOUT
   them) and the present frame's texture is swapped for that one outside the
   window they actually occupy. Forward, glacial isostatic rebound is expected
   to tilt the basins and reorganise the drainage over 10^4–10^5 years, so the
   projection stops well before the first future keyframe rather than pretending
   to 5 Myr. */
function youngLakeWeight(age){
  if(age>0.02)return 0;      // before ~20 ka they did not exist
  if(age<-0.4)return 0;      // beyond any defensible projection forward
  return 1;
}
function presentIndex(){
  if(presentIndex._i===undefined)
    presentIndex._i=DATA.timeline.findIndex(f=>Math.abs(f.age)<1e-9);
  return presentIndex._i;
}
function oldLakeTex(){
  if(!WOLD)return null;
  if(!WOLD_TEX){
    WOLD_TEX=new THREE.Texture(WOLD);
    WOLD_TEX.colorSpace=THREE.NoColorSpace;
    if(_BITMAPS&&WOLD instanceof ImageBitmap)WOLD_TEX.flipY=false;
    WOLD_TEX.minFilter=THREE.LinearFilter; WOLD_TEX.magFilter=THREE.LinearFilter;
    WOLD_TEX.generateMipmaps=false;
    WOLD_TEX.wrapS=THREE.RepeatWrapping; WOLD_TEX.wrapT=THREE.ClampToEdgeWrapping;
    WOLD_TEX.needsUpdate=true;
  }
  return WOLD_TEX;
}

/* ================= data load =================

   DATA_V busts the browser cache on the JSON data files. Pages serves them with
   max-age=600 and an ETag, but a returning viewer can sit on a stale copy well
   past that — bfcache, a background tab that never revalidates, a heuristic
   freshness window — and the symptom is silent: the app runs fine and simply
   shows yesterday's content. That has now bitten labels.json, plates_time.json
   and life.json in turn. Stamped by build/stamp_data_version.py, which
   build_site.py runs, so a deploy always changes the URL.
   Deliberately NOT applied to fields/ — those are 1,500 textures that rarely
   change and busting them on every data edit would re-download the lot.

   FIELD_V exists for the times they DO change, and is bumped BY HAND rather
   than stamped, precisely so an ordinary data edit does not trigger it. The
   elevation field was rebuilt at 2048x4096 in July 2026: same filenames, new
   contents, ~145 MB of them. Without a bust a returning viewer would keep the
   old coarse textures and see a sea floor built to constants that no longer
   match them — the same silent failure DATA_V exists to prevent, at fifty times
   the size. Bump this whenever build_fields, reskin_seafloor or anything they
   call changes what lands in web/fields. */
const DATA_V='20270102-0831';
const FIELD_V='20270101-351';   // bumped: natural coasts (3.51); ice maps that keep how cold a place is (3.39); rivers, warm poles, the old sea floor, the future (3.29); ice maps, Tibet and today's dry basins (3.28); ground where the source has none, 150-1000 Ma (3.27); Cimmeria's own ground, 245-180 Ma (3.26); six inland seas flooded, and the rain, rivers, lakes and coasts round them (3.25); rain softened, plate seams in _p's green and blue (3.23); the drowned valleys' guide in _w's alpha (3.22); the coast as a signed distance in _w's green (3.20); the sea's rainfall filled from the land (3.19); trenches in _f's alpha and arcs in _t's (3.17), the shelf break in _w's blue, the Precambrian's own motion (_v _p and everything derived), the Caspian
/* The imagery under web/imagery/ (the Atlas port, 2026-09-07): the NASA cloud
   field and the timeline preview atlas. Bumped by hand when their bytes
   change; the preview must be regenerated whenever the shipped sheets are
   (build/build_timeline_preview.py checks their hashes). */
const IMAGERY_V='20270101-345';
/* ASSET BASES (WP-10, D4). The per-keyframe fields and the world sheets are
   the repository's weight; when they are hosted elsewhere -- a GitHub
   release, an object store, a second Pages site -- build_site.py stamps
   window.FIELD_BASE / window.SHEET_BASE into the deployed page and the
   fetches below go there instead of alongside the page. Each is the
   DIRECTORY the files sit in (a release's assets are flat, so no 'fields/'
   is appended). Empty, the default, means fields/ and sheets/ next to the
   page, as always. The manifests stay in git and are always read locally.
   ?fieldbase= and ?sheetbase= override either for a test. */
const _base=(q,w)=>{const v=new URLSearchParams(location.search).get(q);const b=v!=null?v:(window[w]||'');return b&&!b.endsWith('/')?b+'/':b;};
const FIELD_BASE=_base('fieldbase','FIELD_BASE'), SHEET_BASE=_base('sheetbase','SHEET_BASE'), SHEET_BIG_BASE=_base('sheetbigbase','SHEET_BIG_BASE');
const SLOT_URL=_base('slotbase','SLOT_BASE')+'slots.bin';
/* Since 3.55 the folders of every set (sheets/, sheets2048/, sheets1024/) sit in the map repository too, under SHEET_ROOT; the page keeps their manifests. */
const SHEET_ROOT=_base('sheetroot','SHEET_ROOT');
const MINI_BASE=_base('minibase','MINI_BASE')||SHEET_ROOT+'sheets1024/';
async function loadAll(){
  const files=['timeline','boundaries','plates','hotspots','labels','plates_time','eras','life','art','photos','platerot','platetrack'];
  if(window.INLINE_JSON){files.forEach(f=>DATA[f]=window.INLINE_JSON[f]);}
  else{const res=await Promise.all(files.map(f=>fetch(f+'.json?v='+DATA_V).then(r=>r.json()).catch(()=>null)));files.forEach((f,i)=>DATA[f]=res[i]);}
  DATA.eras=DATA.eras||{intervals:[],supercontinents:[]};
  DATA.life=DATA.life||{biomes:[],life:[],regional:{}};
  DATA.art=DATA.art||{art:{},byType:{}};
  DATA.photos=DATA.photos||{};
  DATA.platerot=DATA.platerot||{slots:48,rot:{}}; DATA.platetrack=DATA.platetrack||{older:{},younger:{}};
  /* Shipped world sheets, if the bake script has run (WP-10 plan A3). Optional,
     and nothing waits on it: the app bakes its own sheets until it arrives.
     Two sets since the port's second round (2026-09-07): sheets/ is 4096 wide
     -- what the wide view draws from on a desktop, at most 1.8x magnified
     where it engages -- and sheets2048/ is the lean set the ambient page
     runs on, which a constrained device takes instead (a 4096 sheet is
     76 MB of bitmap and mipmapped texture). */
  (async()=>{
    /* A third set since 3.51: 8192 wide, from a map repository of its own (SHEET_BIG_BASE), for cards that can hold it packed. */
    const dirs=(MACHINE.mem<8)?['sheets2048/','sheets/']:(SHEET_BIG_BASE||_sq.has('big'))&&_sq.get('big')!=='0'&&!MACHINE.small?['sheets8192/','sheets/']:['sheets/'];
    const small=dirs[0]==='sheets8192/'?fetch('sheets/manifest.json?v='+SHEET_V).then(r=>r.json()).then(q=>{if(q&&q.files)SHEET_SMALL=q;}).catch(()=>{}):null;
    for(const dir of dirs){
      try{const r=await fetch(dir+'manifest.json?v='+SHEET_V); if(!r.ok)continue;
        const m=await r.json(); if(!(m&&m.files))continue;
        if(m.w>4096&&!_packer())continue;
        if(small)await small;          // known before the first picture is asked for: a slow line starts with the smaller one
        SHEET_MANIFEST=m; SHEET_DIR=dir; SHEET_KEEP=(m.w>=4096)?6:8; break;
      }catch(e){}
    }
    loadMinis(); loadSlots(); loadIceFront();
  })();
  // Present-day lakes MINUS the Holocene glacial ones. See youngLakeWeight().
  // Seven kilobytes, and the lake swap can be asked for at any age, so it is the
  // one field that is always resident.
  const wold=(_BITMAPS
    ? grab(fieldSrc('phan_0000_wold.webp'),'blob')
        .then(b=>createImageBitmap(b,{imageOrientation:'flipY',
          premultiplyAlpha:'none',colorSpaceConversion:'none'}))
        .then(bm=>{WOLD=bm;}).catch(()=>{})
    : new Promise(res=>{const im=new Image();im.onload=()=>{WOLD=im;res();};
        im.onerror=()=>res();im.src=fieldSrc('phan_0000_wold.webp');}));
  if(Math.abs(state.age)<30)await Promise.race([wold,new Promise(go=>setTimeout(go,4000))]);                      // 1.4 MB now, and an opening far from today has no use for it (3.41.1)
  // ...and the two keyframes the opening age actually sits between. Everything
  // else arrives in the background; see the note on loadFrame below.
  await ensureFrames(state.age, true);
}

/* ================= fields, fetched when they are needed =================

   This used to await all 1,506 of them -- every one of the six fields at every
   one of the 251 keyframes -- before the globe appeared. Measured: 148.8 MB and
   17.9 seconds on localhost with a warm cache, which is fetch and decode alone,
   before a single byte crosses a network. What the opening frame actually needs
   is the two keyframes it interpolates between: twelve files, about a megabyte.
   The other 274-fold was being paid up front for footage the viewer might never
   scrub to.

   Nothing about the data changes. The same files are fetched, in full, at the
   same fidelity -- just when they are wanted. Three things already in the
   architecture make that safe, and it is worth naming them because they are why
   this is a loader change and not a rewrite:

     * bindTextures() is written `if(ea) ... if(eb||ea)`, so a keyframe that has
       not arrived keeps the previously bound texture rather than binding null.
     * getTex() creates GPU textures lazily behind an LRU cap, so residency was
       never tied to how many images were in memory.
     * every CPU-side reader of the elevation raster goes through elevField(),
       which returns null for a frame it does not have, and every caller of that
       already handles null -- because a _w or _o file has always been allowed to
       be missing.

   So the only genuinely new requirement is that the frames around the CURRENT
   age be there, which is what ensureFrames and the prefetch pump below do. */
const FIELD_KINDS=[['e',()=>ELI],['r',()=>RNI],['m',()=>MOI],
                   ['w',()=>WLI],['d',()=>SFI],['o',()=>OCI],['v',()=>VLI],['p',()=>PLI],['i',()=>ICI],['t',()=>TCI],['b',()=>BMI],['g',()=>GMI],['f',()=>FRI],
                   ['q',()=>FQI],    // fold coordinates (build_foldphase.py), lossless WebP
                   ['x',()=>FXI]];   // drainage coordinates (build_drainphase.py), lossless WebP
const fieldSrc=n=>(FIELD_BASE||'fields/')+n+'?v='+FIELD_V+(n.endsWith('_d.webp')||n==='phan_0000_i.webp'?'-357':'');   // outlet lines, today's glaciers (3.57)
const _fieldTried=new Set();     // kind+i once a fetch has SETTLED, success or not
const _fieldPending=new Map();   // kind+i -> in-flight promise, so nothing is asked for twice

function fieldFile(i,kind){
  const fr=DATA.timeline[i];
  if(kind==='e')return fr.e;
  if(kind==='r')return fr.r;
  if(kind==='m')return fr.m;
  // The lake, surface-process and ocean-structure fields are baked alongside the
  // elevation field and named by the same convention, so derive rather than
  // threading three more names through the timeline JSON.
  /* Elevation ships as AVIF and the other five as WebP, so the sibling name
     cannot be a blind replace of '_e.webp' -- that returns the string
     UNCHANGED the moment elevation is not a .webp, and the app would ask for
     the elevation six times over with nothing to say so. Split on '_e'. */
  const cut=fr.e.lastIndexOf('_e');
  // The fold coordinates are two 16-bit potentials split across byte pairs; a
  // lossy codec would terrace them and a sawtooth would seam, so they are PNG.
  return fr.e.slice(0,cut)+'_'+kind+'.webp';
}

/* The opening frame needs twelve files, so the splash counts those and nothing
   else. It used to count all 1,506 -- which is why it sat at low percentages for
   most of a minute and then jumped. */
let _bootWant=0,_bootGot=0;
/* DECODE OFF THE RENDER PATH (perf audit P1, WP-09 F4). The old loader stored a
   raw HTMLImageElement, and nothing ever decoded it until the first render()
   that bound it -- where Chrome paid AVIF/WebP decode plus GPU upload inside
   ONE frame. Measured on the M1: a keyframe crossing stalled ~153 ms, of which
   ~122 ms was exactly this (the two 4096x2048 elevation AVIFs alone are
   ~112 ms). createImageBitmap decodes on the browser's worker pool instead, so
   what reaches texSubImage2D is finished pixels.

   THE FLIP LIVES AT DECODE TIME NOW. UNPACK_FLIP_Y_WEBGL is IGNORED for
   ImageBitmap uploads by spec, so the usual Texture.flipY=true silently does
   nothing for these -- the bitmap is therefore baked flipped
   (imageOrientation:'flipY') and getTex sets flipY=false for bitmap sources.
   The two CPU readers (elevField, the motion decoder) un-flip at drawImage
   through drawFieldImage below, so every consumer sees the orientation it
   always did. colorSpaceConversion:'none' because these are DATA rasters, not
   colour -- a profile-aware decode would silently rewrite elevation bytes. */
const _BITMAPS=typeof createImageBitmap==='function';
function drawFieldImage(cx,img,w,h){
  if(_BITMAPS&&img instanceof ImageBitmap){
    cx.save();cx.translate(0,h);cx.scale(1,-1);cx.drawImage(img,0,0,w,h);cx.restore();
  } else cx.drawImage(img,0,0,w,h);
}
/* A keyframe declares the sibling fields it does NOT have (timeline[i].no,
   written by build_webdata from the disk): the oldest frame has no displacement
   to a next-older frame. Asking anyway was five 404s on every load. */
function fieldAbsent(i,kind){const no=DATA.timeline[i]&&DATA.timeline[i].no;return !!no&&no.includes(kind);}
function loadField(i,kind,boot){
  const key=kind+i;
  if(_fieldTried.has(key)||fieldAbsent(i,kind))return Promise.resolve();
  if((_fieldRetryAt.get(key)||0)>performance.now())return Promise.resolve();
  const p0=_fieldPending.get(key); if(p0)return p0;
  const arr=FIELD_KINDS.find(k=>k[0]===kind)[1]();
  if(boot)_bootWant++;
  /* Tried means an OUTCOME: the bytes arrived, or the server said the file
     does not exist (a 404 is legitimate here -- a keyframe may have no lake
     field -- and retrying it forever would make the prefetch pump spin). A
     transient failure or a superseded request is neither, and the pump asks
     again; see _fieldFailed. */
  const fin=()=>{
    _fieldPending.delete(key);
    if(boot){_bootGot++;const el=$('#loadPct');
      if(el)el.textContent=Math.round(_bootGot/Math.max(_bootWant,1)*100)+'%';}};
  let p;
  if(_BITMAPS){
    /* Fetch and DISCARD: this populates the browser's HTTP cache (compressed
       bytes, disk-backed, browser-managed) and the broker's small compressed
       LRU, nothing else. Decoding into memory is ensureBitmap's job, and only
       for the residency window -- decoding everything here is the exact
       mistake that pinned gigabytes of IOSurfaces and crashed the tab. The
       opening pair outranks everything; speculative warming runs below the
       kinds a seek is waiting on. */
    p=fieldBlob(i,kind,boot?30:5)
      .then(()=>{_fieldTried.add(key);})
      .catch(err=>_fieldFailed(key,err))
      .finally(fin);
  } else p=new Promise(res=>{
    const img=new Image();
    img.onload=()=>{arr[i]=img;fin();res();};
    img.onerror=()=>{fin();res();};
    img.src=fieldSrc(fieldFile(i,kind));
  });
  _fieldPending.set(key,p);
  return p;
}
/* Two waves (perf audit P6): elevation+rainfall first -- the per-kind uniform
   gates in bindTextures make a partial bind safe, so on a jump the first
   CORRECT frame needs only these two, and the other eight kinds land behind
   them without holding it up. At boot the frames must also be DECODED, not
   just cached, or the splash would lift onto a globe with nothing to bind. */
const loadFrame=(i,boot)=>
  Promise.all([loadField(i,'e',boot),loadField(i,'r',boot)])
    .then(()=>boot?Promise.all([ensureBitmap('e',i,true),ensureBitmap('r',i,true)]):null)
    .then(()=>Promise.all(FIELD_KINDS.map(([k])=>loadField(i,k,boot))))
    .then(()=>boot?Promise.all(FIELD_KINDS.map(([k])=>ensureBitmap(k,i,true))):null);
const frameSettled=i=>FIELD_KINDS.every(([k])=>_fieldTried.has(k+i));
/* Diagnostic: what image memory is this page actually PINNING? A decoded
   ImageBitmap holds its full uncompressed raster (often an IOSurface on
   macOS, invisible to RSS) for as long as a reference lives. */
window.__MEM=()=>{
  let n=0,bytes=0,legacy=0;
  for(const[k,v]of TEXCACHE){if(v.bm&&!v.bm.gone){n++;bytes+=v.bm.width*v.bm.height*4;}}
  for(const[,get]of FIELD_KINDS){for(const im of get()){if(im&&im.width)legacy++;}}
  let sheetBytes=0; for(const s of SHEETS.values())if(s.tex&&s.w)sheetBytes+=s.w*s.w/2*(s.packed?(s.src?5.33:1.33):4*(s.rt?1:(s.src?2.33:1.33)));   // a shipped sheet: its mipmapped texture, plus the bitmap while its strips are still copying; a baked one: the target
  return {tried:_fieldTried.size,bitmaps:n,pinnedMB:Math.round(bytes/1048576),
          legacyImgs:legacy,cacheMB:Math.round(_texBytes/1048576),extraMB:Math.round(_extraBytes/1048576),sheetsMB:Math.round(sheetBytes/1048576),
          entries:TEXCACHE.size,pendingDecodes:_bmPending.size,
          boundE:_lastBoundE,scrubbing:_scrubbing};
};

/* The frames an age sits between. `block` is true only at boot: everywhere else
   this is fire-and-forget, because bindTextures already has something to draw. */
function ensureFrames(age,block){
  const f=frameAt(age);
  const p=Promise.all([loadFrame(f.i,block),loadFrame(f.j,block)]);
  return block?p:undefined;
}

/* PREFETCH, re-centred on every completion. Rather than a fixed queue, ask each
   time for the nearest wanted keyframe to wherever the viewer is NOW -- so
   scrubbing across the timeline re-aims the fill instead of waiting out a
   plan made before they moved. Four at a time: enough to saturate a
   connection, few enough that a frame the viewer is actually waiting for is
   not stuck behind a queue of speculative ones -- and the broker ranks the
   pair above them regardless. */
const PREFETCH_CONCURRENCY=4;
let _prefetchBusy=0, _prefetchOn=false; const _prefetchFrames=new Set();
/* WHAT THE PUMP MAY FETCH (WP-10 A5.5, narrowed by the Atlas port). It used
   to warm the entire 138 MB timeline into the browser cache on every visit,
   four files at a time, then only on mains power over an unmetered link. Now
   the neighbourhood is bounded everywhere: paused, three keyframes each way
   (a scrub either way lands warm); playing, as many keyframes AHEAD as the
   speed covers in a fetch, a decode and two seconds of slack -- measured
   here, not assumed (TectonicPolicy.lookahead: 3 at 3 Myr/s, 5 at 10 on a
   fast link, never more than 8) -- and one behind. A hidden tab fetches
   nothing until it is shown; a metered link or a battery keeps two. What
   the pump wants is also the window the broker keeps: retargetLoads()
   cancels queued and in-flight requests for everything outside it. */
const LEAN_RADIUS=2;
let _lean=!!(navigator.connection&&navigator.connection.saveData), _charging=true;
if(navigator.getBattery){navigator.getBattery().then(b=>{
  const upd=()=>{_charging=b.charging;pumpPrefetch();};
  b.addEventListener('chargingchange',upd);upd();}).catch(()=>{});}
function wantedFrames(f){
  f=f||frameAt(state.age);
  const n=DATA.timeline.length, out=[f.i]; if(f.j!==f.i)out.push(f.j);
  const lean=_lean||!_charging||TEX_BUDGET<500*1048576;
  let ahead,behind;
  if(state.playing){ahead=TectonicPolicy.lookahead(state.speed,LOADER.stats.msEMA,_decodeEMA,lean);behind=1;}
  else{ahead=behind=lean?LEAN_RADIUS:3;}
  // dir<0 counts the age DOWN, which is forward in time and downward in index
  const dir=state.playing?(state.dir<0?-1:+1):0;
  if(dir){for(let a=1;a<=ahead;a++)out.push(dir<0?f.i-a:f.j+a);
          for(let a=1;a<=behind;a++)out.push(dir<0?f.j+a:f.i-a);}
  else for(let a=1;a<=ahead;a++){out.push(f.i-a);out.push(f.j+a);}
  return [...new Set(out.filter(i=>i>=0&&i<n))];
}
/* Are the files of the age on screen all here? Until they are, nothing else shares the line with them (3.41.1). */
function _pairIn(){const f=curFrame(); return frameSettled(f.i)&&frameSettled(f.j);}
function nextWantedFrame(){
  if(!state.playing&&!_pairIn())return -1;
  for(const i of wantedFrames())if(!frameSettled(i)&&!_prefetchFrames.has(i))return i;
  return -1;
}
function pumpPrefetch(){
  if(!_prefetchOn||document.hidden)return;
  const cap=(_lean||!_charging)?2:PREFETCH_CONCURRENCY;
  while(_prefetchBusy<cap){
    const i=nextWantedFrame(); if(i<0)return;
    _prefetchBusy++;_prefetchFrames.add(i);
    loadFrame(i).catch(()=>{}).finally(()=>{_prefetchBusy--;_prefetchFrames.delete(i);
      // a frame that did not settle had a transient failure: back after its retry window
      if(frameSettled(i))pumpPrefetch();else setTimeout(pumpPrefetch,3100);});
  }
}
document.addEventListener('visibilitychange',()=>{
  last=performance.now();   // a hidden tab's clock must not leap on return (dtT is capped anyway)
  if(!document.hidden){pumpPrefetch();pumpMinis();}});
function startPrefetch(){_prefetchOn=true;pumpPrefetch();}
/* THE BROKER FOLLOWS THE VIEWER. Whenever the pair, the playback direction
   or the speed changes, the window of keyframes the broker may still work
   on becomes the pump's neighbourhood plus the sheets playback looks ahead
   for plus whatever keyframe is on screen; queued and in-flight requests
   for any other keyframe are cancelled. A far jump therefore starts on the
   new pair at once instead of behind the tail of the old one. */
let _loadTarget='';
function retargetLoads(f){
  if(!DATA.timeline)return;
  const key=f.i+':'+f.j+':'+(state.playing?state.dir*state.speed+':'+_mo.next:0);
  if(key===_loadTarget)return;
  _loadTarget=key;
  const keep=new Set(wantedFrames(f));
  for(const i of _sheetWanted(f))keep.add(i);
  if(_lastBoundE>=0)keep.add(_lastBoundE);
  LOADER.retargetFrames([...keep],[f.i,f.j]);
}

/* PREDICTIVE GPU RESIDENCY (perf audit P3, WP-09 F4-F6). Fetch-and-decode
   (loadField) gets pixels into memory; this gets them onto the GPU BEFORE the
   crossing that needs them, so bindTextures binds already-resident textures
   and the per-crossing upload storm never lands in a visible frame. One
   texture per frame: the largest (elevation) uploads in ~5-15 ms from a
   decoded bitmap, which one frame can absorb, while a crossing used to demand
   eighteen at once. Direction-aware -- playback warms the keyframe ahead;
   paused warms both neighbours, which is what scrubbing wants. */
const _upQ=[], UP_BIG=new Set(['e','w','d','o']);
function queueUploads(f){
  if(!DATA.timeline||!renderer.initTexture)return;
  if(_scrubbing)return;   // the queue was flushed; bindTex owns the decode slots
  const n=DATA.timeline.length;
  const dir=state.playing?(state.dir<0?-1:+1):0;
  /* The pair itself comes first: bindTextures touches only the kinds it binds,
     and the interval kinds (v/p/t/f/m) of the B-frame are NOT among them --
     yet they are exactly what the next crossing binds. Warming "the pair" is
     really warming those. */
  const deep=TEX_BUDGET>500*1048576;   // small windows cannot hold a deep lookahead
  const want=[f.i,f.j];
  if(dir<=0){want.push(f.i-1);if(dir<0&&deep){want.push(f.i-2);want.push(f.i-3);}}
  if(dir>=0){want.push(f.j+1);if(dir>0&&deep){want.push(f.j+2);want.push(f.j+3);}}
  let decodesKicked=0;
  /* The sheet path warms every kind too, one upload a frame. Round 2 tried
     warming only the two kinds its own material reads (an upload or two of
     8-32 MB sat in most playback frames): bindTextures binds the terrain
     material every frame whatever the path, so the skipped uploads merely
     moved to the crossing frame -- eight at once, 355 ms, the storm the
     perf audit's gate exists to catch. Spread beats the storm. */
  const liteNow=globe.material===liteMat;
  for(const w of want){
    if(w<0||w>=n)continue;
    for(const k of KIND_PRIORITY){
      const key=k+w;
      if(_bmMissing.has(key))continue;
      if(!_fieldTried.has(key))continue;            // not even fetched yet
      const e=TEXCACHE.get(key);
      /* Resident means: on the GPU where the shader will read it. For the
         four stack kinds that is a band in the keyframe's stack (the member
         texture is never bound), and the crossing-storm gate counts every
         upload the crossing frame pays -- a stack composed at bind time
         paid seven (2026-09-03), so its bands are warmed here like a field. */
      if(k in STK_BANDS){const S=TEXCACHE.get('s'+w); if(S&&S.have.has(k))continue;}
      else if(e&&e.t)continue;                      // fully resident
      if(_BITMAPS&&(!e||!e.bm)){
        // Stage 1, DECODE: off-thread, so a few can run concurrently without
        // touching the frame. ensureBitmap is idempotent. Playback burns
        // through keyframes, so it gets a deeper decode pipeline.
        const kick=state.playing?5:3, inflight=state.playing?7:4;
        if(decodesKicked<kick&&_bmPending.size<inflight){ensureBitmap(k,w);decodesKicked++;}
        continue;
      }
      // Stage 2, UPLOAD: decoded and waiting for its GPU copy.
      if(_upQ.some(q=>q.k===k&&q.i===w))continue;
      _upQ.push({k,i:w});
    }
  }
  // The current pair's own arrivals go through bindTextures; while those are
  // still outstanding they own the frame budget, so hold the speculative work.
  if(!frameSettled(f.i)||!frameSettled(f.j))return;
  // And a crossing frame already carries the new frame's label work -- don't
  // stack a speculative upload on the one frame that can least afford it.
  // Instead, spend this one on the OTHER thing the next crossing will need:
  // the 256x128 CPU elevation raster the cards and click handler read.
  if(f.i!==queueUploads._lf){
    queueUploads._lf=f.i;
    if(typeof elevField==='function'){elevField(Math.max(0,f.i-1));elevField(Math.min(DATA.timeline.length-1,f.j+1));}
    return;
  }
  /* Playback burns keyframes faster, so a frame may take more than one; but never two of the large ones (8 MB each: heights, water,
     sea floor, its age), which made every tenth frame twice as long. Two small ones, or a large one alone (3.49). */
  let drains=(state.playing&&!liteNow)?2:1; const top=drains;
  while(_upQ.length&&drains>0){
    if(drains<top&&UP_BIG.has(_upQ[0].k))break;
    const q=_upQ.shift();
    if(Math.abs(q.i-f.i)>_mapReach(f.i))continue;   // stale after a far jump
    const e=TEXCACHE.get(q.k+q.i);
    if(q.k in STK_BANDS){
      const S=TEXCACHE.get('s'+q.i);
      if(!(S&&S.have.has(q.k))){
        const t=getTex(q.k,q.i);                    // null until decoded
        if(t){stackFill(q.i,k=>k===q.k?t:null);drains--;}   // one band into the stack, ahead of the crossing
      }
    } else if(!e||!e.t){
      const t=getTex(q.k,q.i);                      // null until decoded
      if(t){renderer.initTexture(t);if(UP_BIG.has(q.k))drains=0;else drains--;}
    }
  }
}

/* map timeline (sorted asc by age) to helpers */
/* The timeline never changes after load, but this used to rebuild a fresh
   251-element array on EVERY call -- and frameAt calls it several times a
   frame. Pure allocation churn; cache it once. */
let _AGES=null;
function ages(){return _AGES||(_AGES=DATA.timeline.map(f=>f.age));}
/* {i,j,t}: the keyframes an age sits between and where between them it is.
   An EXACT keyframe is itself alone ({i,j:i,t:0}) -- the old linear scan
   answered (the next younger keyframe, this one, t=1), so every marker jump
   and every 1-Myr step onto a keyframe bound the neighbour's interval fields
   (README 7.16). Binary search, from web/loader.js, tested in
   build/test_loader.mjs against the shipped timeline. Every consumer that
   reads f.i for a per-keyframe field (labels, rivers, motion, the plate
   slots, the small-field stack) now gets the keyframe the age names. */
function frameAt(age){return TectonicPolicy.frameAt(ages(),age);}

/* ================= three.js globe ================= */
let renderer,scene,cam,orthoCam,globe,mapMesh,mat,starfield,atmo,clouds,cloudShadow,mapClouds;
const overlay={boundaries:new THREE.Group(),derived:new THREE.Group(),vectors:new THREE.Group(),hotspots:new THREE.Group()};
let dragging=false,lastX=0,lastY=0;
let lastOverlayFrame=-1,lastVecOn=null,lastHotOn=null,lastBndOn=null;

function ll2v(lon,lat,r){
  const phi=(90-lat)*DEG, theta=(lon+180)*DEG;
  return new THREE.Vector3(-r*Math.sin(phi)*Math.cos(theta), r*Math.cos(phi), r*Math.sin(phi)*Math.sin(theta));
}

/* The globe used to be a perfectly smooth ball whose relief existed only in the
   fragment shader's shading. That reads correctly looking straight down and
   falls apart the moment you tilt: a shaded sphere seen edge-on is still a
   sphere, with a smooth silhouette and no mountains standing against the sky.
   Tilt is only worth having if the terrain has real height, so the terrain now
   has real height -- the elevation field displaces the vertices themselves.

   texture2D, NOT texture2DLod. The reasoning for the LOD variant is sound in
   GLSL ES 1.00 -- a vertex shader has no implicit derivatives -- but three.js
   compiles ShaderMaterial to GLSL ES 3.00 under WebGL2, where the compatibility
   layer #defines texture2D to texture() and provides no texture2DLod at all.
   The result was "no matching overloaded function", a vertex shader that never
   compiled, and a globe that drew as a featureless blue ball because the whole
   program was dead. texture() in the vertex stage samples the base level, which
   is what was wanted. The decode duplicates decElev from the fragment shader
   (one line, signed-sqrt, Z_RANGE 8000) rather than sharing it, because the two
   stages are compiled from separate strings.

   Gated on uMapProj because this same material draws the flat map, where
   "displace along the normal" would push the plane bodily at the camera.

   DECODE BOTH KEYFRAMES, THEN MIX -- in that order, and it matters. This stage
   used to mix the two encoded BYTES and decode the result, while baseElev in
   the fragment shader decodes each keyframe and mixes the metres. The encoding
   is signed-sqrt, so decoding is quadratic and mix(dec(a),dec(b)) is not
   dec(mix(a,b)): the two stages disagreed everywhere except at a keyframe. The
   gap is widest where the two frames straddle sea level, which is exactly a
   migrating coastline, so displaced geometry and shaded elevation parted
   company at the one place a viewer is watching. Same arithmetic as decElev
   below; duplicated rather than shared because the two stages compile from
   separate strings.

   AND IT MUST ADVECT TOO. The fragment stage now carries each keyframe toward
   the other so crust slides instead of cross-fading; if this stage kept
   sampling at a fixed uv the displaced geometry would sit where the terrain
   used to be while the shading drew it where it has moved to -- reintroducing
   the same divorce between height and colour that decode-then-mix just closed,
   at up to 65 texels instead of a few hundred metres. Same offsets, duplicated
   for the same reason the decode is. */
/* THE NOISE LATTICE, BAKED (perf audit P4, WP-09 F1). Measured on the M1:
   ~80% of the whole GPU frame was vnoise3 -- eight sin()-hash lattice corners
   and a trilinear mix, per octave, per tap, per fragment, with fbm3 running
   five octaves and detail3 ten. The values at integer lattice points are just
   fixed random numbers, so they are baked once into a 64^3 lattice stored as
   an 8x8 atlas of 66x66 tiles (one-texel gutters carry the wrap so bilinear
   never bleeds a neighbouring slice). The shader then reads a corner-mixed
   value with TWO texture fetches: sampling at (corner + smoothstepped
   fraction) makes the hardware bilinear compute exactly the mix() tree the
   old code computed -- same interpolation weights, same lattice periodicity
   trick fbm's 2.07 octave growth already relies on to stay incommensurate.
   Seeded PRNG, so every visitor and every deploy sees the same Earth.
   ?oldnoise switches the sin()-hash implementation back on for A/B.

   The one real difference: the lattice VALUES are a different random draw
   than sin-hash produced (sin-hash is aperiodic and cannot be tabulated), so
   the specific instance of each mottle moves while its amplitude, frequency,
   anisotropy and character are bit-identical -- the statistics are the model;
   the instance never was. Verified by side-by-side screenshot pairs. */
const NZOLD=new URLSearchParams(location.search).has('oldnoise');
/* The two implementations, chosen once at boot. Plain top-level literals --
   NEVER nest a backtick string inside the FRAG/CFRAG literals; that is the
   template-literal trap check_shader.py exists to catch. */
const VN_OLD=`float vnoise3(vec3 p){
  vec3 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  float a=mix(mix(hash3(i),hash3(i+vec3(1,0,0)),f.x),mix(hash3(i+vec3(0,1,0)),hash3(i+vec3(1,1,0)),f.x),f.y);
  float b=mix(mix(hash3(i+vec3(0,0,1)),hash3(i+vec3(1,0,1)),f.x),mix(hash3(i+vec3(0,1,1)),hash3(i+vec3(1,1,1)),f.x),f.y);
  return mix(a,b,f.z);
}`;
const VN_NEW=`float vnoise3(vec3 p){
  vec3 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
  vec3 w=mod(i,64.0);
  vec2 xy=w.xy+f.xy+0.5;
  float z1=mod(w.z+1.0,64.0);
  vec2 t0=vec2(mod(w.z,8.0),floor(w.z*0.125))*66.0+1.0;
  vec2 t1=vec2(mod(z1,8.0),floor(z1*0.125))*66.0+1.0;
  float a=texture2D(uNz,(t0+xy)*(1.0/528.0)).r;
  float b=texture2D(uNz,(t1+xy)*(1.0/528.0)).r;
  return mix(a,b,f.z);
}`;
const CN_OLD=`float ch(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}
    float cn(vec3 p){vec3 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);
      float a=mix(mix(ch(i),ch(i+vec3(1,0,0)),f.x),mix(ch(i+vec3(0,1,0)),ch(i+vec3(1,1,0)),f.x),f.y);
      float b=mix(mix(ch(i+vec3(0,0,1)),ch(i+vec3(1,0,1)),f.x),mix(ch(i+vec3(0,1,1)),ch(i+vec3(1,1,1)),f.x),f.y);
      return mix(a,b,f.z);}`;
const CN_NEW=`float cn(vec3 p){
      vec3 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);
      vec3 w=mod(i,64.0);
      vec2 xy=w.xy+f.xy+0.5;
      float z1=mod(w.z+1.0,64.0);
      vec2 t0=vec2(mod(w.z,8.0),floor(w.z*0.125))*66.0+1.0;
      vec2 t1=vec2(mod(z1,8.0),floor(z1*0.125))*66.0+1.0;
      float a=texture2D(uNz,(t0+xy)*(1.0/528.0)).r;
      float b=texture2D(uNz,(t1+xy)*(1.0/528.0)).r;
      return mix(a,b,f.z);}`;
function bakeNoiseLUT(){
  const mulberry32=a=>()=>{a|=0;a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);
    t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296;};
  const rnd=mulberry32(0x9E3779B9);
  const P=64,A=528;
  const V=new Float32Array(P*P*P);
  // Floor at the smallest NORMAL half float: the encoder below has no
  // subnormal path, and an unlucky tiny value would decode as ~2.0 -- a
  // bright pinprick somewhere on the planet. 6e-5 on a noise value is
  // beneath any visible threshold; a mangled lattice point is not.
  for(let i=0;i<V.length;i++)V[i]=Math.max(6.104e-5,rnd());
  /* Half-float, not bytes. An R8 lattice quantises the values to 1/255, and
     detail3's ridged transform -- (1-|2n-1|)^2 -- turns each tiny flat step
     near n=0.5 into a flat facet exactly at the crease tip. Measured: the
     ridge crop lost ~11% of its Laplacian energy, i.e. visibly softer crests.
     Half floats carry ~2,000 levels through the same trick at 2 bytes/texel
     (557 KB), and the crispness comes back to parity. */
  // One conversion buffer for all 262,144 values (the per-value pair of typed
  // arrays was a quarter-million allocations at boot). Same bits out.
  const f32=new Float32Array(1),u32=new Uint32Array(f32.buffer);
  const f2h=v=>{
    f32[0]=v;const x=u32[0];
    return((x>>16)&0x8000)|((((x>>23)&0xff)-112)<<10)&0x7c00|((x>>13)&0x03ff);};
  const data=new Uint16Array(A*A);
  for(let z=0;z<P;z++){
    const col=z%8,row=(z/8)|0;
    for(let y=0;y<66;y++){const ly=(y+63)%64;
      for(let x=0;x<66;x++){const lx=(x+63)%64;
        data[(row*66+y)*A+col*66+x]=f2h(V[(z*P+ly)*P+lx]);}}}
  const t=new THREE.DataTexture(data,A,A,THREE.RedFormat,THREE.HalfFloatType);
  t.minFilter=THREE.LinearFilter;t.magFilter=THREE.LinearFilter;
  t.generateMipmaps=false;t.colorSpace=THREE.NoColorSpace;
  t.wrapS=THREE.ClampToEdgeWrapping;t.wrapT=THREE.ClampToEdgeWrapping;
  t.needsUpdate=true;
  return t;
}
const VERT=SHADERS.VERT;

/* ---------------------------------------------------------------------------
   Terrain shader.

   The page ships ELEVATION and RAINFALL fields per keyframe rather than
   finished pictures. Interpolating elevation between two keyframes makes a
   coastline migrate across the grid — real motion — where cross-fading two
   colour images could only dissolve one coastline into another. Temperature is
   recomputed here from latitude, elevation and the era anomaly, and relief is
   shaded per pixel, so detail stays crisp no matter how far you zoom in.
--------------------------------------------------------------------------- */
const FRAG=SHADERS.FRAG.replace('/*@vnoise*/', NZOLD?VN_OLD:VN_NEW);

/* ================= THE LITE MATERIAL (WP-10, plan A2) =================
   Draws the globe and the map from two baked WORLD SHEETS instead of running
   the terrain shader per pixel. A sheet is one keyframe's whole shaded world
   (the FRAG above rendered once into an equirect render target, uMapProj 2),
   so per frame this only has to: carry each sheet toward the other on the
   displacement warp exactly as the keyframe fields are carried, blend by mixf,
   and add back the three things a sheet cannot hold -- the coastline's exact
   position (from the interpolated height, so it still migrates rather than
   dissolving), the schematic shading, and the globe's terminator and limb.
   No noise, no field decoding: two sheet reads, two height reads, one warp.
   Never put a backtick in here: it is a JS template literal like FRAG. */
const LFRAG=SHADERS.LFRAG;
let liteMat=null;
/* ================= THE TIME PREVIEW (the Atlas port, 2026-09-07) =========
   A seek to an age whose fields are not resident used to leave the previous
   world on screen under the new age until the pair arrived -- 0.8 s from a
   warm server, several seconds cold -- and nothing said the picture was
   stale. Now the globe and the map draw the REQUESTED age at once from a
   4096x2048 atlas of 256x128 thumbnails of all 251 shipped sheets
   (web/imagery/timeline-preview.webp, built from the same sheets by
   build/build_timeline_preview.py and hash-checked against them), through a
   material with no height, no warp and no detail, and switch back to the
   terrain shader the moment the requested pair is decoded. It is loading
   feedback, never the settled picture; #surfStatus says so while it shows.
   Optional: it loads after the opening pair at the lowest priority, and a
   missing or slow preview changes nothing but the seek experience. */
let previewMat=null,_previewReady=false,_previewTex=null,_previewJob=null;
let _extraBytes=0;   // the preview and cloud bitmaps and textures, outside the field budget
function loadPreview(){
  if(_previewJob||_sq.has('nopreview')||!_BITMAPS)return;
  const maxW=Math.min(renderer.capabilities.maxTextureSize,MACHINE.mem<8?2048:4096);
  _previewJob=grab('imagery/timeline-preview.webp?v='+IMAGERY_V,'blob')
    .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none',
      resizeWidth:maxW,resizeHeight:maxW/2,resizeQuality:'high'}))
    .then(bm=>{
      const t=new THREE.Texture(bm); t.flipY=false; t.colorSpace=THREE.NoColorSpace;
      t.generateMipmaps=false; t.minFilter=t.magFilter=THREE.LinearFilter;   // no mip chain across cells: each cell is another date
      t.wrapS=t.wrapT=THREE.ClampToEdgeWrapping; t.needsUpdate=true;
      previewMat.uniforms.uPreview.value=t;
      previewMat.uniforms.uPreviewTexel.value.set(1/bm.width,1/bm.height);
      _previewTex=t; _previewReady=true; _extraBytes+=bm.width*bm.height*8;
    })
    .catch(()=>{_previewJob=null;});   // optional imagery: nothing waits on it
}
/* THE CLOUD IMAGE (the Atlas port, 2026-09-07): NASA's Blue Marble cloud
   field as a 4096x2048 scalar JPEG (web/imagery/nasa-clouds-4096.jpg,
   provenance in nasa-clouds.json; 2048 wide on a constrained device, and
   never wider than the GPU allows). One shared texture for the globe shell,
   its shadow and the map plane. Asked for only once the requested pair is
   at full detail -- never an opening blocker -- at the lowest priority the
   broker has, decoded pre-flipped ONCE with no colour conversion (it is a
   density scalar, not a colour), repeating in longitude, clamped in
   latitude, mipmapped. Until it lands the shader draws its noise fallback
   and fades the image in as it arrives; a 404 leaves the fallback for good,
   a transient failure is tried again in fifteen seconds. About 32 MiB of
   bitmap and 43 MiB of mipmapped RGBA on the GPU at 4K, 8 + 11 at 2K,
   counted in _extraBytes outside the field budget. */
const SHADOW_RATIO=1.0085/1.014;   // the shadow shell sits between the highest displaced peak (1.0208 at full exaggeration, before the lift) and the cloud shell
let _cloudTex=null,_cloudPending=false,_cloudRetryAt=0,_cloudUnavailable=false,_cloudNeutral=null;
function loadCloudImage(){
  if(_cloudTex||_cloudPending||_cloudUnavailable||!_BITMAPS||_sq.has('noclouds'))return;
  if(performance.now()<_cloudRetryAt)return;
  _cloudPending=true;
  const maxW=Math.min(renderer.capabilities.maxTextureSize,MACHINE.mem<8?2048:4096);
  LOADER.get('imagery/nasa-clouds-4096.jpg?v='+IMAGERY_V+'-357',1,null)
    .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none',
      resizeWidth:maxW,resizeQuality:'high'}))      // width only: the 2:1 aspect is kept
    .then(bm=>{
      const t=new THREE.Texture(bm); t.flipY=false; t.colorSpace=THREE.NoColorSpace;
      t.minFilter=THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=true;
      t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping;
      t.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy()); t.needsUpdate=true;
      _cloudTex=t; clouds.material.uniforms.uCloudDetail.value=t;
      _extraBytes+=bm.width*bm.height*4*(1+4/3);
    })
    .catch(err=>{
      if(err&&err.superseded)return;
      if(!TectonicLoader.retryable(err))_cloudUnavailable=true;
      else _cloudRetryAt=performance.now()+15000;
    })
    .finally(()=>{_cloudPending=false;});
}
/* THE STORMS (3.30): the atlas the cloud shader draws its hurricanes from
   (build/storm_atlas.py; web/imagery/storms.json says what each cell is).
   Asked for once the cloud image is in, at the same lowest priority; until it
   lands there are no storms, and then they fade in. A failure leaves them out. */
/* THE LIVES OF THE STORMS (3.46). Six places, each empty or holding one storm. A storm is born where the sea is deep and
   open, goes west in the trades and, as it drifts poleward, back east with the westerlies, as the clouds about it do; it
   widens as it lives, and weakens over land, where the climate no longer allows it, or when its time is up. Its strength
   follows what the world gives it no faster than a real one would show, so a step of the timeline never makes one appear
   or vanish. HOW BIG is the reckoning of 3.35, in the shader till now (README 5.19). */
const STORMS=[], D2R=Math.PI/180; let _stormSeed=20270101;
const _srand=()=>{ _stormSeed=(_stormSeed+0x6D2B79F5)|0; let t=Math.imul(_stormSeed^(_stormSeed>>>15),1|_stormSeed); t=(t+Math.imul(t^(t>>>7),61|t))^t; return ((t^(t>>>14))>>>0)/4294967296; };
function _stormSea(la,lo){      // how much of the ground under it is deep water, 0 to 1; null while the heights are on their way
  const f=curFrame(), a=elevField(f.i), b=f.t>0.001?elevField(f.j):a; if(!a||!b)return null; let s=0;
  for(const [x,y] of [[0,0],[2.2,0],[-2.2,0],[0,2.2],[0,-2.2]]){ const X=lo/D2R+x/Math.max(0.3,Math.cos(la)), Y=la/D2R+y, h=elevAtLL(a,X,Y)*(1-f.t)+elevAtLL(b,X,Y)*f.t; s+=1-Math.min(1,Math.max(0,(h+2500)/2800)); }
  return s/5;
}
function stormStep(cu){
  /* by the weather's own clock: at rest the globe draws every few frames only, and storms timed by the frame ran at a third of the clouds' pace */
  const wt=cu.uWeatherTime.value, ms=1000*Math.max(stormStep.on?0:0.016,wt-(stormStep.wt??wt)); stormStep.wt=wt;
  if(!_stormTex)return; const lerp=(a,b,x)=>a+(b-a)*x, st=(a,b,x)=>{x=Math.min(1,Math.max(0,(x-a)/(b-a)));return x*x*(3-2*x);}, n=cu.uStormN.value.x;
  const T=cu.uTemp.value, hot=Math.min(1,Math.max(0,(T+0.55)/1.4)), icy=Math.min(1,Math.max(0,(-0.55-T)/0.4)), snow=cu.uSnowball.value, age=state.age;
  const moved=Math.abs(age-(stormStep.age??age)); stormStep.age=age; const dt=Math.min(0.25,ms/1000), life=dt+Math.min(moved*0.8,dt*0.6);      // a running timeline hurries them along, a leap does not
  if(!(dt>0))return; const may=lerp(0.50,0.85,hot)*(1-0.7*icy)*(1-st(0.15,0.75,snow)), spin=Math.sqrt(Math.min(1.06,Math.max(0.78,1-0.208*age/1000)));
  const first=!stormStep.on, hurry=(stormStep.rush=Math.max(0,Math.min(4,(stormStep.rush||0)+(moved>1.5?1.2:0))-dt))>0?2.4:1;
  /* a birth: one try a place every second or two, all of them at the start, part of the way through their lives */
  for(let k=0;k<6;k++){ let s=STORMS[k]; if(s&&!s.dead)continue; if(!first&&s&&(s.wait-=life)>0)continue;
    const miss=()=>{ STORMS[k]={dead:true,wait:3+9*_srand()}; }; if(_srand()>may||k>=6*may+0.5){miss();continue;}
    let best=null; for(let q=0;q<8;q++){ const hs=_srand()<0.62?1:-1, la=hs*D2R*(8+10*_srand()+9*hot*_srand()), lo=(_srand()*2-1)*Math.PI, sea=_stormSea(la,lo); if(sea===null)return;
      const clear=STORMS.every(o=>!o||o.dead||Math.cos(la)*Math.cos(o.la)*Math.cos(lo-o.lo)+Math.sin(la)*Math.sin(o.la)<0.80), on=clear&&sea>0.75?sea+0.5*(_stormSea(la+hs*0.10,lo-0.16)||0):0; if(on>1.05&&(!best||on>best.on))best={la,lo,hs,on}; }
    if(!best){miss();continue;} const id=(stormStep.id=(stormStep.id||0)+1), used=STORMS.filter(o=>o&&!o.dead).map(o=>o.cell); let cell=Math.floor(_srand()*n); for(let q=0;q<n&&used.includes(cell);q++)cell=(cell+5)%n;
    s=STORMS[k]={...best,id:id%61,cell,str:0,t:0,span:90+110*_srand(),an:_srand()*6.283,ax:_srand()*3.1416,st:1+0.34*(_srand()-0.5),bell:_srand()+_srand()+_srand()-1.5,pole:0.0006+0.0011*_srand(),push:0.85+0.5*_srand(),peak:0.72+0.28*_srand()};
    if(first){ s.t=s.span*(0.1+0.65*_srand()); s.new=true; }
  }
  for(let k=0;k<6;k++){ const s=STORMS[k], A=cu.uStA.value[k], B=cu.uStB.value[k], C=cu.uStC.value[k]; if(!s||s.dead){B.y=0;continue;}
    s.t+=life; const f=s.t/s.span, sea=_stormSea(s.la,s.lo), d=Math.abs(s.la)/D2R, warm=1-st(lerp(38,52,hot)-4*icy,lerp(56,72,hot)-4*icy,d), hold=may>0.12?1:may/0.12;
    const want=s.peak*st(0,0.30,f)*(1-st(0.68,1,f))*(sea===null?1:st(0.15,0.75,sea))*warm*hold;
    if(s.new){s.str=want;s.new=false;} else s.str+=Math.max(-life/11*hurry,Math.min(life/13,want-s.str));
    /* the wind of its latitude, as the clouds have it (windAt), and a slow pull toward the pole */
    const wet=(d-(6*hot-4*icy)*st(6,42,d)), u=lerp(-0.42,0.95,st(16,34,wet))*0.0042*s.push; s.lo+=life*u/Math.max(0.3,Math.cos(s.la)); s.la+=life*s.hs*s.pole*(0.5+st(12,30,d));
    s.an+=life*s.hs*(0.010+0.026*s.str); const room=sea===null?0.7:sea;
    let big=Math.exp(0.80*s.bell-0.12)*lerp(0.80,1.22,room*0.8)*spin*(1+0.75*st(0.24,0.80,Math.abs(Math.sin(s.la)))*lerp(0.55,1,hot))*lerp(0.85,1,hot);
    const E=Math.min(lerp(0.235,0.385,hot),Math.max(0.030,cu.uStormP.value[s.cell].x*big*lerp(0.62,1.08,st(0,0.75,f)))); s.E=s.E?s.E+(E-s.E)*Math.min(1,life/10):E;
    if(f>0.3&&s.str<0.004&&want<0.01||f>1.3){ STORMS[k]={dead:true,wait:2+10*_srand()}; B.y=0; continue; }
    A.set(Math.cos(s.la)*Math.cos(s.lo),Math.sin(s.la),Math.cos(s.la)*Math.sin(s.lo),s.E); B.set(s.cell,Math.max(0,s.str),s.an,s.hs); C.set(s.id,s.t+s.id*3.1,s.ax,s.st+0.10*Math.min(1,f));
  }
  stormStep.on=true;
}
let _stormTex=null,_stormJob=null;
function loadStorms(){
  if(_stormTex||_stormJob||!_cloudTex||!_BITMAPS)return;
  _stormJob=Promise.all([
      grab('imagery/storms.json?v='+IMAGERY_V,'json'),
      grab('imagery/storms.webp?v='+IMAGERY_V,'blob')
        .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none'}))])
    .then(([meta,bm])=>{
      const t=new THREE.Texture(bm); t.flipY=false; t.colorSpace=THREE.NoColorSpace;
      t.minFilter=THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=true; t.needsUpdate=true;
      const u=clouds.material.uniforms;
      meta.storms.slice(0,16).forEach((s,i)=>u.uStormP.value[i].set(s.half_width_deg*Math.PI/180,s.turn,0,0));
      _stormTex=t; u.uStorms.value=t; u.uStormN.value.set(Math.min(16,meta.storms.length),0);
      _extraBytes+=bm.width*bm.height*4*(1+4/3);
    })
    .catch(()=>{});   // optional imagery: the sky is whole without it
}
function initGL(){
  const cv=$('#gl');
  /* preserveDrawingBuffer costs a copy of the whole frame at this resolution
     (perf audit P5) and exists only so pixels can be read back later. Every
     reader in this project -- APP.snap, the screenshot recipes -- renders and
     then reads in the SAME task, which the spec guarantees without preserve.
     MSAA stays: the globe interior is shaded per-pixel either way, but the
     silhouette against the stars and the overlay LINES visibly need it. */
  try{ renderer=new THREE.WebGLRenderer({canvas:cv,antialias:true,preserveDrawingBuffer:false}); }
  catch(e){ cardGone('The browser gave this page no graphics card. Quit the browser and open it again.'); throw e; }
  renderer.setPixelRatio(renderScale());
  scene=new THREE.Scene();
  cam=new THREE.PerspectiveCamera(38,innerWidth/innerHeight,.01,100);
  orthoCam=new THREE.OrthographicCamera(-1,1,1,-1,-10,10);
  mat=new THREE.ShaderMaterial({uniforms:{
    elevA:{value:null},elevB:{value:null},rainA:{value:null},rainB:{value:null},
    uIceMap:{value:new THREE.Vector2(0,0)},uIceNow:{value:0},uIceM:{value:0},waterA:{value:null},waterB:{value:null},
    surfA:{value:null},surfB:{value:null},
    oceanA:{value:null},oceanB:{value:null},
    dispA:{value:null},uWarp:{value:0},
    plateA:{value:null},uMat:{value:0},
    uTect:{value:0},uFore:{value:0},uFoldOn:{value:0},uDrainOn:{value:0},
    // the small-field stack: _t, _f, _q, _x of a keyframe in ONE texture (stackFill)
    stkA:{value:null},stkB:{value:null},uStkSel:{value:new THREE.Vector4(0,0,0,0)},uStkSelB:{value:new THREE.Vector2(0,0)},uStkMem:{value:-1},uStkRock:{value:new THREE.Vector2(0,0)},uCrat:{value:Array.from({length:8},()=>new THREE.Vector4(0,0,0,0))},uCratF:{value:[0,0,0,0,0,0,0,0]},
    uPlateQ:{value:Array.from({length:48},()=>new THREE.Vector4(0,0,1,0))},
    mixf:{value:0},uTemp:{value:-0.55},uVeg:{value:1},uGrass:{value:1},uIceT:{value:-30},
    uSeaT:{value:-14},uSchem:{value:0},uDetail:{value:1},
    uMapProj:{value:0},uBounds:{value:0},uMapLon:{value:0},uDisp:{value:0},uDry:{value:0},uSeaTint:{value:1},uTime:{value:0},
    uSnowball:{value:0},
    uEpoch:{value:new THREE.Vector4(0,0,0,0)},   // age, carbonate banks, reefs, how reconstructed the surface is (3.23, epochOf)
    uAir:{value:new THREE.Vector4(1,1,1,0)},   // the sun and the air (3.23, _air.glsl): haze, day falloff, sea glint, haze tint; set in airFor()
    uDbg:{value:new THREE.Vector4(1,1,1,1)},
    uAtlas:{value:null},uAtlasOn:{value:0},
    uAtlasK:{value:new THREE.Vector4(+(_sq.get('atlasN')||1),+(_sq.get('atlasT')||1),+(_sq.get('atlasH')||1),+(_sq.get('plainsK')||1))},
    uBasin:{value:_sq.get('basin')==='0'?0:1},
    uFoldK:{value:+(_sq.get('fold')||0)},      // fold-belt atlas relief: ships OFF (review 2026-09-03), ?fold=1 to see it
    uPlatK:{value:+(_sq.get('plat')||0)},      // DEM-driven plateau envelope on the atlas: OFF by default (see FRAG reliefEnv), ?plat=1 to try
    uArcK:{value:+(_sq.get('arc')||1)},        // belt type: arcs lose the fold ridges (0 off)
    uTrench:{value:new THREE.Vector3(0,0,+(_sq.get('trench')??1))},
    uCoast:{value:new THREE.Vector2(+(_sq.get('coast')??1),COAST_KM)},   // natural waterline: strength, lateral scale (km)   // subduction trenches from the _f alpha (x,y: keyframe has it; z strength, 0 off)
    uFloor:{value:new THREE.Vector4(+(_sq.get('floor')??1),+(_sq.get('floorC')??1),+(_sq.get('floorL')??6),0)},   // the real sea floor (3.42): relief, colours, light
    uGround:{value:new THREE.Vector4(+(_sq.get('ground')??1)>0?1:0,+(_sq.get('grB')??0.94),+(_sq.get('grP')??0.94),+(_sq.get('grD')??1))},   // the satellite's ground (3.32): on, bare, plants, detail
    uCarveIn:{value:0},uCarveKm:{value:4.886},uCarveOn:{value:0},uCarveWin:{value:new THREE.Vector4(0,0,1,1)},   // carved ground (3.31, carve.js)
    uCarveK:{value:new THREE.Vector4(+(_sq.get('cvN')??1),+(_sq.get('cvH')??1),+(_sq.get('cvF')??1),+(_sq.get('cvS')??1))},   // its light, height, floodplains, side valleys
    uShow:{value:+(_sq.get('show')||0)},       // mask view: draw one gate as grey (see FRAG)
    uShore:{value:new THREE.Vector4(+(_sq.get('shore')??1),+(_sq.get('beach')??1),+(_sq.get('lake')??1),+(_sq.get('shaa')??1))},   // the shore (3.20): nearshore water, beach and fringe, lakes, the waterline's antialiasing; 0 = the 3.19 drawing
    uDrown:{value:new THREE.Vector4(+(_sq.get('fjord')??1),+(_sq.get('ria')??1),0,+(_sq.get('drdbg')??0))},   // drowned valleys (3.22): fjords, rias (0 off); z how glacial the age is, set with the climate
    uShoreB:{value:new THREE.Vector4(+(_sq.get('wline')??1),0,+(_sq.get('shdbg')??0),0)},   // ...the waterline from the baked coast distance (0 = 3.17's warp); ?shdbg=1 draws its decision
    uMatOffK:{value:_sq.get('matoff')==='0'?0:1},   // texture rides the crust through an interval (FRAG gMatOff)
    uEroK2:{value:new THREE.Vector4(+(_sq.get('eroB')??1.5),+(_sq.get('eroR')??0.78),+(_sq.get('eroFa')??2.2),+(_sq.get('eroFb')??4.5))},   // erosion relief below the grid (FRAG): 12 km amplitude x old, ratio per finer octave
    uEroK3:{value:new THREE.Vector4(+(_sq.get('eroG')??0.55),+(_sq.get('eroW')??1.0),+(_sq.get('eroJ')??0.35),+(_sq.get('eroC')??2.0))},   // ...their shading ratio per octave below 12 km, their walls' steering weight, their pivots' jitter (the herringbone round)
    uShadeK:{value:new THREE.Vector4(+(_sq.get('shF')??0.3),0,0,0)},   // land faces turned from the sun keep this share of the cosine (FRAG)
    uNearK2:{value:new THREE.Vector4(+(_sq.get('ngC')??1),+(_sq.get('ngF')??0.5),0,0)},   // close-zoom fade of the land grain's coarse normal-noise octaves (FRAG)
    uFloorK:{value:+(_sq.get('floor')??1)},   // pale arid basin floors (FRAG)
    uPeakK:{value:+(_sq.get('peak')??1)},   // sub-grid peaks in the snow/glacier ramps (FRAG)
    uMeeK:{value:+(_sq.get('mee')??1)},   // the mass-elevation effect on temperature (FRAG)
    uNearK:{value:new THREE.Vector4(+(_sq.get('near')??1),+(_sq.get('nearK')??0.35),+(_sq.get('nearA')??2.5),+(_sq.get('nearB')??6))},   // close-zoom detail slope (FRAG): on, share of the base exaggeration, footprint ramp km
    uHsK:{value:new THREE.Vector4(+(_sq.get('hsC')??220),+(_sq.get('hsF')??0.8),0,0)},   // the land hillshade by scale (FRAG): regional compression, fine-band gain
    uEroK:{value:new THREE.Vector4(+(_sq.get('ero')||1),+(_sq.get('eroN')||60),+(_sq.get('eroF')||0.7),+(_sq.get('eroS')??0.8))},   // the erosion relief (FRAG eroRelief): amplitude (0 off), normal gain, sub-grid share
    uNz:{value:bakeNoiseLUT()},
    // One texel of the SURFACE-PROCESS and lake fields (2048x1024), which is what
    // it is used to warp -- not the elevation, which is now twice that.
    uTexel:{value:new THREE.Vector2(1/2048,1/1024)}
  },vertexShader:VERT,fragmentShader:FRAG,
    extensions:{derivatives:true}});   // fwidth() for screen-space shoreline AA
  // 1024x512 is 525k vertices -- 0.35 deg, ~39 km a quad -- which is what it
  // takes for a displaced range to read as a range rather than as a bulge.
  // Phones keep the old mesh: they cannot afford half a million vertices and
  // are not the device anyone tilts to admire the Himalaya on.
  const SEG=matchMedia('(max-width:720px),(max-height:560px)').matches?[256,128]:[1024,512];
  globe=new THREE.Mesh(new THREE.SphereGeometry(1,SEG[0],SEG[1]),mat);
  scene.add(globe);
  /* The lite material shares the terrain material's uniform OBJECTS for
     everything it reads from the keyframe pair, so bindTextures() keeps both
     materials in step without knowing the second one exists. */
  const U=mat.uniforms;
  liteMat=new THREE.ShaderMaterial({uniforms:{
    sheetA:{value:null},sheetB:{value:null},
    elevA:U.elevA,elevB:U.elevB,dispA:U.dispA,mixf:U.mixf,uWarp:U.uWarp,
    uMapProj:U.uMapProj,uMapLon:U.uMapLon,uSchem:U.uSchem,uDisp:U.uDisp,uAir:U.uAir,
    uSheetPx:{value:new THREE.Vector2(0,0)},
    miniA:{value:null},miniB:{value:null},uFull:{value:new THREE.Vector2(1,1)},uPair:{value:1},iceTex:{value:null},uIceN:{value:new THREE.Vector2(-1,-1)},uIceM:{value:0},       // the timeline in motion (3.33)
    tile:{value:null},tileL:{value:null},uTileOn:{value:0},uWinDraw:{value:0},uGone:{value:_sq.get('gone')==='0'?0:1}},   // the close ground (3.41)
    vertexShader:VERT,fragmentShader:LFRAG,extensions:{derivatives:true}});
  previewMat=new THREE.ShaderMaterial({uniforms:{
    uPreview:{value:null},uFrames:{value:new THREE.Vector2(0,0)},mixf:{value:0},
    uMapProj:U.uMapProj,uMapLon:U.uMapLon,uSchem:U.uSchem,uAir:U.uAir,
    uPreviewTexel:{value:new THREE.Vector2(1/4096,1/2048)}},
    vertexShader:SHADERS.PVERT,fragmentShader:SHADERS.PFRAG});
  // the flat map is the same shader on a plane, so both views agree exactly
  mapMesh=new THREE.Mesh(new THREE.PlaneGeometry(1,1),mat);
  mapMesh.visible=false; scene.add(mapMesh);
  /* The orogen atlas (WP-10, plan B3), optional: the shader draws exactly the
     old picture until it has loaded. 2048x2048 RGBA, mipmapped, repeat. */
  mat.uniforms.uAtlas.value=new THREE.DataTexture(new Uint8Array([128,128,128,255]),1,1,THREE.RGBAFormat);
  mat.uniforms.uAtlas.value.needsUpdate=true;
  grab('atlas.webp?v='+FIELD_V,'blob')
    .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none'}))
    .then(bm=>{const t=new THREE.Texture(bm);t.flipY=false;t.colorSpace=THREE.NoColorSpace;
      t.minFilter=THREE.LinearMipmapLinearFilter;t.magFilter=THREE.LinearFilter;t.generateMipmaps=true;
      t.wrapS=THREE.RepeatWrapping;t.wrapT=THREE.RepeatWrapping;t.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy());
      t.needsUpdate=true;mat.uniforms.uAtlas.value=t;mat.uniforms.uAtlasOn.value=_sq.has('noatlas')?0:1;
      if(_bakeJob)_bakeJob.row=0; for(const s of SHEETS.values())if(s.rt)s.ready=false;   // sheets baked here without it are stale; the shipped ones were made with it
    }).catch(()=>{});
  // Neutral fallback for the ocean-structure field: mid-grey is "no data" (age
  // 0.5, spreading vector 0 -> aniso 0), so a keyframe whose _o failed to load
  // draws NO abyssal fabric rather than reading a black texture as a fixed
  // diagonal grain. Real _o textures overwrite this per frame in bindTextures.
  const _oceanGray=new THREE.DataTexture(new Uint8Array([128,128,128,255]),1,1,THREE.RGBAFormat);
  _oceanGray.needsUpdate=true;
  mat.uniforms.oceanA.value=_oceanGray; mat.uniforms.oceanB.value=_oceanGray;
  // atmosphere
  const ageo=new THREE.SphereGeometry(1.03,64,32);
  const amat=new THREE.ShaderMaterial({transparent:true,depthWrite:false,side:THREE.BackSide,
    uniforms:{uAir:mat.uniforms.uAir},vertexShader:SHADERS.HVERT,fragmentShader:SHADERS.HFRAG});
  atmo=new THREE.Mesh(ageo,amat); scene.add(atmo);

  /* Cloud layer -- the single biggest "seen from space" cue. Since the Atlas
     port (2026-09-07) it is NASA's Blue Marble cloud field in coherent
     motion (see the CFRAG source and loadCloudImage), adapted to the era by
     the SAME shipped elevation and rainfall pair the terrain is drawn from:
     the material shares the terrain's uniform OBJECTS for the pair, the
     fraction, the era temperature parameter and the noise lattice, so the
     clouds can only ever see the world the ground shows. Three meshes, one
     texture, one clock: the shell over the globe, a darker shadow shell just
     beneath it, and a plane over the flat map. The shadow and map materials
     are shallow copies of the cloud uniforms -- shared objects, so one write
     reaches all three -- overriding only uShadow, and uCloudMap with its own
     uCloud (the map plane takes the fade without the globe's close-view
     attenuation). A paused-time layer: loop() hides it the moment Play
     starts and fades it back once the requested pair is bound -- until the
     second round, when the deck stayed through playback too (see loop). */
  const CVERT=SHADERS.CVERT;
  const CFRAG=SHADERS.CFRAG.replace('/*@cnoise*/', NZOLD?CN_OLD:CN_NEW);
  _cloudNeutral=new THREE.DataTexture(new Uint8Array([0,0,0,255]),1,1,THREE.RGBAFormat);
  _cloudNeutral.needsUpdate=true;
  const six=()=>Array.from({length:6},()=>new THREE.Vector4(0,1,0,0.1));
  const cmat=new THREE.ShaderMaterial({transparent:true,depthWrite:false,
    side:THREE.FrontSide, extensions:{derivatives:true},   // dFdx/dFdy shape the billows
    uniforms:{
      uSky:{value:_cloudNeutral},                           // the land as the air feels it (3.40, skyStep)
      elevA:mat.uniforms.elevA, elevB:mat.uniforms.elevB,
      mixf:mat.uniforms.mixf, uTemp:mat.uniforms.uTemp, uMapLon:mat.uniforms.uMapLon,
      uSnowball:mat.uniforms.uSnowball,   // the era's ice line, shared: a snowball world loses most of its deck
      uNz:mat.uniforms.uNz,   // the baked noise lattice, shared with the terrain
      uWeatherTime:{value:0}, uEra:{value:state.age}, uRainReady:{value:0},
      uAir:mat.uniforms.uAir,   // one light for ground and cloud
      uCloudDetail:{value:_cloudNeutral}, uCloudDetailBlend:{value:0}, uCloudFine:{value:+(_sq.get('cfine')??1)},
      uStorms:{value:_cloudNeutral}, uStormN:{value:new THREE.Vector2(0,0)},
      uStormP:{value:Array.from({length:16},()=>new THREE.Vector4(0.12,1,0,0))},
      uStA:{value:six()}, uStB:{value:Array.from({length:6},()=>new THREE.Vector4())}, uStC:{value:six()},      // the storms now alive (stormStep)
      uCloud:{value:0}, uShadow:{value:0}, uCloudMap:{value:0},
      // the weather (3.17): wind speed (0 = the 3.16 rigid drift), renewal cycle s, orographic cloud, stratocumulus
      uWind:{value:new THREE.Vector4(+(_sq.get('wind')??1),+(_sq.get('wcyc')??60),+(_sq.get('orog')??1),+(_sq.get('scu')??1))}},
    vertexShader:CVERT, fragmentShader:CFRAG});
  clouds=new THREE.Mesh(new THREE.SphereGeometry(1.014,128,64),cmat);
  clouds.renderOrder=2; clouds.layers.set(CLOUD_LAYER);
  globe.add(clouds);   // co-rotates with the terrain; motion comes from uWeatherTime
  const smat=new THREE.ShaderMaterial({transparent:true,depthWrite:false,side:THREE.FrontSide,extensions:{derivatives:true},
    uniforms:{...cmat.uniforms, uShadow:{value:1}},vertexShader:CVERT,fragmentShader:CFRAG});
  cloudShadow=new THREE.Mesh(clouds.geometry,smat);
  cloudShadow.renderOrder=1; cloudShadow.rotation.y=-0.007;   /* 45 km down-sun of the cloud, so a storm stands off the sea (3.28) */ cloudShadow.scale.setScalar(SHADOW_RATIO);
  cloudShadow.layers.set(CLOUD_LAYER);
  globe.add(cloudShadow);
  const mmat=new THREE.ShaderMaterial({transparent:true,depthWrite:false,side:THREE.FrontSide,extensions:{derivatives:true},
    uniforms:{...cmat.uniforms, uCloudMap:{value:1}, uCloud:{value:0}},vertexShader:CVERT,fragmentShader:CFRAG});
  mapClouds=new THREE.Mesh(mapMesh.geometry,mmat);
  mapClouds.renderOrder=2; mapClouds.visible=false; mapClouds.layers.set(CLOUD_LAYER); scene.add(mapClouds);
  cam.layers.enableAll(); orthoCam.layers.enableAll();
  /* Mostly the card comes back in a second or two. After a few losses the browser keeps it, and the page was white without a word (3.47). */
  let _gone=0; cv.addEventListener('webglcontextlost',()=>{ clearTimeout(_gone); _gone=setTimeout(()=>cardGone('The graphics card was taken away and did not come back. Reload the page; if that fails, quit the browser and open it again.'),6000); });
  cv.addEventListener('webglcontextrestored',()=>{ clearTimeout(_gone); if(_goneShown)$('#load').classList.add('done'); });
  // a lost context takes the cache with it; it is rebuilt on demand
  cv.addEventListener('webglcontextlost',()=>{pyrLost(); _mv.W.clear(); _sh.W.clear(); _sh.a=null; _mv.key=''; if(_sky)_sky.key=''; if(_ground){_ground.rt.dispose();_ground=null;}
    _sheetInDrop(); for(const [i,s] of [...SHEETS])if(!s.rt)_sheetDrop(i);   // a strip-filled texture has no bitmap to re-upload from
    /* nor have these: uploaded once and let go. Left in place they came back as nothing, which reads as the steepest slope there is (3.42). */
    _floorTex=null; _fine=null; if(_grMat){_grMat.dispose();_grMat=null;} for(const m of MINIS.values())if(m.tex){m.tex.dispose();m.tex=null;}
  });
  /* A stack is put together on the card and has nothing to be filled from again but its parts (3.44). */
  const stacksLost=()=>{ for(const [k,e] of [...TEXCACHE]){ if(e.t)e.t.dispose(); if(e.bm&&e.bm.close)e.bm.close(); _texBytes-=e.b; TEXCACHE.delete(k); }      // all of them: one left from before was deleted later, in a context it did not belong to (3.48)
    /* and what the shaders still hold: a picture closed after its first trip to the card cannot make a second */
    const M=new Set([mat,liteMat,previewMat,_mv.m]); scene.traverse(o=>{if(o.material&&o.material.uniforms)M.add(o.material);});
    for(const m of M)if(m)for(const k in m.uniforms){const v=m.uniforms[k].value; if(v&&v.isTexture&&v.image&&v.image.width===0)m.uniforms[k].value=null;}
    for(const k in _bound)_bound[k]=-1; _lastBoundE=-1; };
  cv.addEventListener('webglcontextlost',stacksLost);
  cv.addEventListener('webglcontextrestored',()=>{ stacksLost(); _mv.W.clear(); _sh.W.clear(); _sh.a=null; _mv.key=''; _sheetInDrop(); for(const i of [...SHEETS.keys()])_sheetDrop(i); _bakeJob=null; if(_pyr.noRoom)_pyr.failed=_pyr.noRoom=false; if(floorLoad.on){floorLoad.on=false; floorLoad();} });
  // stars
  const sg=new THREE.BufferGeometry();const N=1800;const pos=new Float32Array(N*3);
  for(let i=0;i<N;i++){const r=40+Math.random()*30;const th=Math.random()*6.283;const ph=Math.acos(2*Math.random()-1);
    pos[i*3]=r*Math.sin(ph)*Math.cos(th);pos[i*3+1]=r*Math.cos(ph);pos[i*3+2]=r*Math.sin(ph)*Math.sin(th);}
  sg.setAttribute('position',new THREE.BufferAttribute(pos,3));
  starfield=new THREE.Points(sg,new THREE.PointsMaterial({color:0x9fb0c8,size:.09,sizeAttenuation:true,transparent:true,opacity:.55}));
  scene.add(starfield);
  globe.add(overlay.boundaries);globe.add(overlay.derived);globe.add(overlay.vectors);globe.add(overlay.hotspots);
  resize();
  /* PINCH. The old code tracked one pointer, so a second finger was invisible
     to the app and the browser handled the gesture instead. Every active
     pointer is now kept, and two of them mean pinch rather than drag: the zoom
     follows the RATIO of the finger separation, which is what makes it track
     the fingers instead of drifting, and dragging is suspended so the globe
     does not lurch as the midpoint wanders. */
  const ptrs=new Map(); let pinchD=0;
  cv.addEventListener('pointerdown',e=>{
    ptrs.set(e.pointerId,{x:e.clientX,y:e.clientY});
    if(ptrs.size>=2){dragging=false;pinchD=0;state.dragMoved=true;return;}
    dragging=true;lastX=e.clientX;lastY=e.clientY; _glide.vx=_glide.vy=0; _glide.at=performance.now(); _glide.on=false;
    try{cv.setPointerCapture(e.pointerId);}catch(_){}
    state.dragMoved=false;});
  const endPtr=e=>{ptrs.delete(e.pointerId);
    if(ptrs.size<2){pinchD=0;
      // hand the remaining finger back to drag, from where it is NOW, or the
      // globe jumps by however far the pinch travelled
      if(ptrs.size===1){const q=[...ptrs.values()][0];
        lastX=q.x;lastY=q.y;dragging=true;}else dragging=false;}};
  cv.addEventListener('pointercancel',endPtr);
  cv.addEventListener('pointermove',e=>{
    if(ptrs.has(e.pointerId))ptrs.set(e.pointerId,{x:e.clientX,y:e.clientY});
    if(ptrs.size>=2){
      const[a,b]=[...ptrs.values()];
      const d=Math.hypot(a.x-b.x,a.y-b.y);
      if(pinchD>0&&d>0)
        state.zoom=Math.max(ZOOM_IN,Math.min(5,state.zoom*(pinchD/d)));
      pinchD=d; return;
    }
    if(!dragging)return;
    const dx=e.clientX-lastX,dy=e.clientY-lastY;
    if(Math.abs(dx)+Math.abs(dy)>3)state.dragMoved=true;
    /* DRAG IS IN SCREEN SPACE, so it has to be rotated INTO world space by the
       heading. rot and tilt are longitude and latitude; screen-right equals
       "east" only while heading is zero. At heading 90 the compass has been
       turned a quarter turn under the user, so dragging right used to walk the
       globe along a line running up the screen -- the control still worked, it
       just no longer pointed where the hand was going. Rotating the delta by
       -heading restores the only property that actually matters here: dragging
       left and right always moves the globe left and right on screen, at every
       heading, which is what makes the axis feel like an axis.

       Latitude is clamped, so the drag is scaled by cos(heading) on the tilt
       term rather than allowed to fight the clamp near the poles. */
    const h=(state.head||0)*Math.PI/180, ch=Math.cos(h), sh=Math.sin(h);
    /* Sign check, because it is easy to rotate the delta the wrong way and the
       result still looks plausible until you try it. At heading 90 you face
       east, so north is on your LEFT and south on your right; dragging right
       therefore has to push the view centre NORTH. That means +dx must raise
       the latitude term, not lower it. Verified at 0 (identity) and 90. */
    const wx= dx*ch - dy*sh;      // screen -> world longitude component
    const wy= dx*sh + dy*ch;      // screen -> world latitude component
    /* ZOOM-PROPORTIONAL DRAG (user round, 2026-07-31). The rad-per-pixel
       factor was constant while the visible ground span shrinks like
       (zoom - surface): camera distance is LINEAR in state.zoom (see the
       aim block) and the surface sits just under the 1.35 clamp, so at the
       closest zoom the span is ~5x smaller than at boot and the same wrist
       motion crossed most of the screen -- "difficult to navigate
       precisely", as reported. Scale by height above the surface,
       normalised at the boot zoom (3.05) so the default view feels exactly
       as before; at the 1.35 clamp the drag is ~5x finer. */
    const zs=.006*Math.max(.02,Math.min((state.zoom-.95)/2.10,(state.zoom-1)*.625));      // nearer than 1.16 by the height alone (3.45.1)
    state.rot+=wx*zs;
    state.tilt=Math.max(-1.3,Math.min(1.3,state.tilt+wy*zs));
    { const t=performance.now(), d=Math.max(4,t-_glide.at)/1000, k=Math.min(1,d/0.05); _glide.vx+=(wx*zs/d-_glide.vx)*k; _glide.vy+=(wy*zs/d-_glide.vy)*k; _glide.at=t; }
    lastX=e.clientX;lastY=e.clientY;});
  cv.addEventListener('pointerup',e=>{const solo=ptrs.size<=1;endPtr(e);
    if(solo){dragging=false;if(!state.dragMoved)pickGlobe(e); else if(!_calm&&performance.now()-_glide.at<70&&Math.hypot(_glide.vx,_glide.vy)>0.02){_glide.on=true;_glide.r=state.rot;_glide.t=state.tilt;}}});
  // Safari's own gesture events fire even with touch-action set, and they are
  // what scale the page on iOS. Refuse them explicitly.
  for(const g of ['gesturestart','gesturechange','gestureend'])
    cv.addEventListener(g,e=>e.preventDefault(),{passive:false});
  // The wheel step scales the same way: a fixed step near the surface used
  // to leap past whole zoom levels of visible span.
  cv.addEventListener('wheel',e=>{e.preventDefault();
    const ws=.0016*Math.max(.03,Math.min(Math.max(.12,((_glide.zoom??state.zoom)-.95)/2.10),((_glide.zoom??state.zoom)-1)*.75));
    _glide.zoom=Math.max(ZOOM_IN,Math.min(5,(_glide.zoom??state.zoom)+e.deltaY*ws)); _glide.z=state.zoom; _glide.vx=_glide.vy=0;},{passive:false});
}

function lineSeg(list,color,width,rBase){
  const g=new THREE.BufferGeometry();const arr=[];
  for(const s of list){const a=ll2v(s[0],s[1],rBase),b=ll2v(s[2],s[3],rBase);arr.push(a.x,a.y,a.z,b.x,b.y,b.z);}
  g.setAttribute('position',new THREE.Float32BufferAttribute(arr,3));
  const m=new THREE.LineBasicMaterial({color,transparent:true,opacity:.9});
  return new THREE.LineSegments(g,m);
}
/* Derived boundaries are drawn as real line geometry, exactly like the
   surveyed present-day set, so they read as boundaries rather than as a
   coloured field. Rebuilt whenever the keyframe changes. */
function nearestKeyAge(){
  const A=DATA.timeline; let b=A[0].age,bd=1e9;
  for(const r of A){const d=Math.abs(r.age-state.age); if(d<bd){bd=d;b=r.age;}}
  return b;
}
const BND_COL={ridge:0xe8534e,trench:0x59b0d6,transform:0xe0b23a};
function eraPlates(){return DATA.plates_time[String(nearestKeyAge())]||{b:[],p:[]};}
/* Boundaries arrive as traced polylines, so they are drawn as continuous
   curves rather than loose segments. A run is cut only where it crosses the
   antimeridian, which would otherwise streak across the whole map. */
/* The boundaries are traced from a rasterised plate-label field, so raw they
   are a staircase of grid-aligned steps — which is the "rough" look. Two
   rounds of Chaikin corner-cutting round that off into a smooth curve without
   moving it off the boundary, and it is cheap enough to run every rebuild. A
   run is only smoothed if it is long enough that the trace, not the geometry,
   is what makes it jagged. */
function chaikin(pts,iter){
  for(let k=0;k<iter;k++){
    if(pts.length<3)break;
    const out=[pts[0]];
    for(let i=0;i<pts.length-1;i++){
      const a=pts[i],b=pts[i+1];
      // guard the antimeridian: never interpolate across a 180 wrap
      if(Math.abs(a[0]-b[0])>180){out.push(a,b);continue;}
      out.push([a[0]*0.75+b[0]*0.25, a[1]*0.75+b[1]*0.25],
               [a[0]*0.25+b[0]*0.75, a[1]*0.25+b[1]*0.75]);
    }
    out.push(pts[pts.length-1]);
    pts=out;
  }
  return pts;
}
/* Group.clear() detaches children but never frees their GPU buffers, and the
   overlay groups rebuild on every keyframe crossing -- measured: +93 orphaned
   geometries per crossing with the layers on, 2,400 within a minute of
   playback (perf audit P7). Dispose what the group owns, then clear it.
   Geometries and materials are often shared across children of one build, so
   collect unique ones first. */
function clearGroup(grp){
  const gs=new Set(), ms=new Set();
  grp.traverse(c=>{
    if(c.geometry)gs.add(c.geometry);
    if(c.material){Array.isArray(c.material)?c.material.forEach(m=>ms.add(m)):ms.add(c.material);}
  });
  gs.forEach(g=>g.dispose()); ms.forEach(m=>m.dispose());
  grp.clear();
}
function buildDerivedBounds(){
  clearGroup(overlay.derived);
  const R=1.006;
  for(const b of eraPlates().b){
    let run=[];
    const flush=()=>{
      if(run.length>1){
        const sm=run.length>=4?chaikin(run,2):run;
        const g=new THREE.BufferGeometry().setFromPoints(sm.map(q=>ll2v(q[0],q[1],R)));
        const ln=new THREE.Line(g,new THREE.LineBasicMaterial({
          color:BND_COL[b.c]||0xffffff,transparent:true,opacity:.9}));
        ln.userData.baseOp=.9; overlay.derived.add(ln);
      }
      run=[];
    };
    for(const q of b.p){
      if(run.length&&Math.abs(q[0]-run[run.length-1][0])>180)flush();
      run.push(q);
    }
    flush();
  }
}
/* Rivers were thin lines laid over the globe until 3.28. The ground draws them
   now, with a width and banks, from the lines build/river_field.py puts in the
   alpha of `_d` (index__FRAG, rivAt), so nothing here traces them. */
function buildBoundaries(){
  clearGroup(overlay.boundaries);
  const R=1.006;
  overlay.boundaries.add(lineSeg(DATA.boundaries.ridge,0xe8534e,1,R));
  overlay.boundaries.add(lineSeg(DATA.boundaries.trench,0x59b0d6,1,R));
  overlay.boundaries.add(lineSeg(DATA.boundaries.transform,0xe0b23a,1,R));
}
/* Decode a motion field once so the arrow layer can read it. R/G hold the
   east/north components, B the confidence: abyssal plain has no structure to
   match against, so those cells are deliberately reported as unreliable and
   simply go undrawn rather than showing invented motion. */
const MOT_W=128, MOT_H=64, MOT_RANGE=160;
function motionField(i){
  if(MOTDATA.has(i))return MOTDATA.get(i);
  const img=fieldImage('m',i); if(!img){ensureBitmap('m',i);return null;}
  const c=document.createElement('canvas');c.width=MOT_W;c.height=MOT_H;
  const cx=c.getContext('2d',{willReadFrequently:true});
  drawFieldImage(cx,img,MOT_W,MOT_H);
  const d=cx.getImageData(0,0,MOT_W,MOT_H).data;
  const out={vx:new Float32Array(MOT_W*MOT_H),vy:new Float32Array(MOT_W*MOT_H),
             cf:new Float32Array(MOT_W*MOT_H)};
  for(let k=0;k<MOT_W*MOT_H;k++){
    out.vx[k]=(d[k*4]/255*2-1)*MOT_RANGE;
    out.vy[k]=(d[k*4+1]/255*2-1)*MOT_RANGE;
    out.cf[k]=d[k*4+2]/255;
  }
  MOTDATA.set(i,out);
  if(MOTDATA.size>40){for(const k of MOTDATA.keys()){if(k!==i){MOTDATA.delete(k);break;}}}
  return out;
}
function motionAt(fld,lon,lat){
  const c=Math.min(MOT_W-1,Math.max(0,Math.floor((lon+180)/360*MOT_W)));
  const r=Math.min(MOT_H-1,Math.max(0,Math.floor((90-lat)/180*MOT_H)));
  const k=r*MOT_W+c;
  return {vx:fld.vx[k],vy:fld.vy[k],cf:fld.cf[k]};
}
/* Labels are authored at approximate positions, but the world moves under
   them: an ocean name can end up sitting on a continent a few frames later.
   Decode the elevation field per keyframe and nudge each label to the nearest
   cell of the right kind, so seas stay on water and landmasses on land. */
const ELEV_W=256, ELEV_H=128, ELEV_RANGE=8000;
const ELEVDATA=new Map();
const _elevPending=new Set();
function _elevStore(i,src){
  const c=document.createElement('canvas');c.width=ELEV_W;c.height=ELEV_H;
  const cx=c.getContext('2d',{willReadFrequently:true});
  drawFieldImage(cx,src,ELEV_W,ELEV_H);
  const d=cx.getImageData(0,0,ELEV_W,ELEV_H).data;
  const z=new Float32Array(ELEV_W*ELEV_H);
  for(let k=0;k<z.length;k++){
    const e=d[k*4]/255*2-1;                 // signed-sqrt decode
    z[k]=Math.sign(e)*e*e*ELEV_RANGE;
  }
  ELEVDATA.set(i,z);
  if(ELEVDATA.size>30){for(const k of ELEVDATA.keys()){if(k!==i){ELEVDATA.delete(k);break;}}}
  return z;
}
/* The 256x128 CPU elevation raster the labels snap to. It used to be drawn
   from the keyframe's full 4096x2048 bitmap into the small canvas on the
   spot: a GPU-to-CPU read-back of 33 MB on the main thread, 150-390 ms once
   per keyframe -- the crossing hitch playback carried at every keyframe
   (round 2's storm test: a crossing with no uploads at all cost 316-387 ms,
   and one frame in twenty of sheet-path playback was that size). Now the
   raster is built OFF the main thread from a resized decode of the same
   bytes (the broker's cache or the browser's), and readers get null until
   it lands, as they always did while the elevation was in flight: a label
   rides its plate position for a moment, then snaps. The pair ahead is
   asked for at the crossing, so the raster is usually there in time. */
function elevField(i){
  if(ELEVDATA.has(i))return ELEVDATA.get(i);
  if(!_BITMAPS){const img=fieldImage('e',i);return img?_elevStore(i,img):null;}
  if(_elevPending.has(i)||_bmMissing.has('e'+i))return null;
  _elevPending.add(i);
  fieldBlob(i,'e',12)
    .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none',
      resizeWidth:ELEV_W,resizeHeight:ELEV_H,resizeQuality:'high'}))
    .then(bm=>{_elevPending.delete(i);if(!ELEVDATA.has(i))_elevStore(i,bm);bm.close&&bm.close();})
    .catch(err=>{_elevPending.delete(i);if(!(err&&err.superseded))_fieldFailed('e'+i,err);});
  return null;
}
function elevAtLL(z,lon,lat){
  const c=((Math.round((lon+180)/360*ELEV_W)%ELEV_W)+ELEV_W)%ELEV_W;
  const r=Math.min(ELEV_H-1,Math.max(0,Math.round((90-lat)/180*ELEV_H)));
  return z[r*ELEV_W+c];
}
/* Where a name is drawn: its baked track at the displayed age, and nothing else.
   Until 3.24 this searched the elevation raster for "matching" ground as it drew
   (14 degrees for a tracked name, 90 for an untracked one) and moved over half
   the names by more than two degrees at some age, out of sight of every audit.
   build/label_place.py now settles that choice, once, for a name's whole life;
   build/audit_label_home.py checks it. Do not add a nudge here. */
function labelPos(l){return trackPos(l.tr,l.lon,l.lat);}
function hotspotsNow(){
  const a=state.age;
  return DATA.hotspots.filter(h=>a>=Math.min(h.a0,h.a1)&&a<=Math.max(h.a0,h.a1));
}
/* Where a feature sits at the displayed age. Craters and large igneous
   provinces carry a `tr` track — their position along their plate's real
   rotation (Merdith 2021), sampled every 5 Myr — so they ride the plate
   continuously instead of freezing at one spot. Plumes have no track: they are
   mantle-anchored and stay put while the crust slides past. h.lon/h.lat is the
   present-day position and the fallback. */
// Interpolate a Merdith track [[age,lon,lat],...] at the current age. Shared by
// craters/LIPs (featurePos) and now labels (labelPos), so both ride their plate.
function trackPos(tr,lon,lat){
  if(!tr||tr.length<2)return [lon,lat];
  // NOT Math.max(0, ...). That clamp made every future age read the age-0
  // position, so a label could not move in the future even once its track had
  // points there -- and it was invisible, because when no track went past the
  // present the clamp and the a<=tr[0][0] branch below returned the same thing.
  // Tracks that still stop at the present are unaffected: a negative age falls
  // into that same first branch and returns exactly what it did before.
  const a=state.age;
  if(a<=tr[0][0])return [tr[0][1],tr[0][2]];
  const last=tr[tr.length-1];
  if(a>=last[0])return [last[1],last[2]];
  for(let i=0;i<tr.length-1;i++){
    if(a>=tr[i][0]&&a<=tr[i+1][0]){
      const t=(a-tr[i][0])/(tr[i+1][0]-tr[i][0]||1);
      /* Along the great circle. Interpolating longitude and latitude separately
         swung a name near a pole through half the map between two keyframes. */
      const v=[0,0,0];
      for(const [q,w] of [[tr[i],1-t],[tr[i+1],t]]){
        const c=Math.cos(q[2]*DEG);
        v[0]+=w*c*Math.cos(q[1]*DEG); v[1]+=w*c*Math.sin(q[1]*DEG); v[2]+=w*Math.sin(q[2]*DEG);
      }
      return [Math.atan2(v[1],v[0])/DEG, Math.atan2(v[2],Math.hypot(v[0],v[1]))/DEG];
    }
  }
  return [lon,lat];
}
function featurePos(h){ return trackPos(h.tr, h.lon, h.lat); }
function buildHotspots(){
  clearGroup(overlay.hotspots);
  const geo=new THREE.SphereGeometry(.008,8,8);
  const mm=new THREE.MeshBasicMaterial({color:0xff7d3a});
  const lipm=new THREE.MeshBasicMaterial({color:0xffd257});
  for(const h of hotspotsNow()){
    const isLip=h.k==='lip', isImp=h.k==='impact';
    const[flon,flat]=featurePos(h);   // rides its plate if it has a track
    // a large igneous province erupts in a geological instant; flag the pulse
    const erupting=(isLip||isImp)&&h.peak!==undefined&&Math.abs(state.age-h.peak)<6;
    if(isImp){
      /* A crater is a scar, not an event: bright at the moment of impact, then
         a ring that fades as it is buried and eroded. How long that takes runs
         over two orders of magnitude, so it is per-crater rather than a flat
         rate — Chicxulub was buried within about two million years, while
         Manicouagan is 215 Myr old and still unmistakable from orbit. Once the
         scar is gone, a structure that left a global signature stays on as a
         small dim mark: the hole has closed but the record has not. */
      const p=ll2v(flon,flat,1.012);
      let rr=Math.max(.014,Math.min(.05,(h.d||30)/180*.05));
      const since=Math.max(0,h.peak-state.age);        // Myr since the impact
      const sl=h.sl||90;
      const gone=since>sl;
      const fresh=Math.exp(-since/Math.max(2,sl));
      const col=erupting?0xffe9a8:gone?0x8792a6:0xc9d6e8;
      if(gone)rr*=0.45;
      const ring=new THREE.Mesh(new THREE.RingGeometry(rr*(erupting?.3:.62),rr,24),
        new THREE.MeshBasicMaterial({color:col,transparent:true,
          opacity:erupting?.85:gone?.17:.20+.40*fresh,side:THREE.DoubleSide}));
      ring.position.copy(p);ring.lookAt(p.clone().multiplyScalar(2));
      overlay.hotspots.add(ring);
      if(erupting){
        const flash=new THREE.Mesh(geo,new THREE.MeshBasicMaterial({color:0xfff4d0}));
        flash.position.copy(p);flash.scale.setScalar(2.2);overlay.hotspots.add(flash);
      }
      continue;
    }
    /* Three states, not two. A plume is a live centre; a province mid-eruption
       is the loudest thing on the map; and a province that erupted long ago is
       still a landform — a basalt plateau, muted and fading as erosion strips
       it — which is why its window now runs far past its eruption. */
    const standing=isLip&&!erupting;
    const col=erupting?0xffd257:standing?0xb08968:0xff7d3a;
    const p=ll2v(flon,flat,1.012);
    const sp=new THREE.Mesh(geo,new THREE.MeshBasicMaterial({color:col,
      transparent:true,opacity:standing?.55:1}));
    sp.position.copy(p);
    if(erupting)sp.scale.setScalar(1.9); else if(isLip)sp.scale.setScalar(1.15);
    overlay.hotspots.add(sp);
    const rr=erupting?.034:isLip?.026:.02;
    // fade the ring over the province's life as a landform
    let fade=1;
    if(standing&&h.peak!==undefined){
      const span=Math.max(12,h.peak-(h.vu!==undefined?h.vu:0));
      fade=Math.max(.25,1-(h.peak-state.age)/span);
    }
    const ring=new THREE.Mesh(new THREE.RingGeometry(rr*0.6,rr,20),
      new THREE.MeshBasicMaterial({color:col,transparent:true,
        opacity:(erupting?.55:.32)*fade,side:THREE.DoubleSide}));
    ring.position.copy(p);ring.lookAt(p.clone().multiplyScalar(2));overlay.hotspots.add(ring);
  }
}
// motion vectors: sample grid, assign plate by point-in-poly, compute velocity
function pointInRings(lon,lat,rings){
  let inside=false;
  for(const ring of rings){
    for(let i=0,j=ring.length-1;i<ring.length;j=i++){
      const xi=ring[i][0],yi=ring[i][1],xj=ring[j][0],yj=ring[j][1];
      if(((yi>lat)!=(yj>lat))&&(lon<(xj-xi)*(lat-yi)/(yj-yi)+xi))inside=!inside;
    }
  }
  return inside;
}
function velocityAt(lon,lat,motion){
  // omega vector along euler pole, magnitude deg/Myr
  const pole=ll2v(motion.lon,motion.lat,1).normalize();
  const w=motion.w*DEG; // rad/Myr
  const omega=pole.multiplyScalar(w);
  const p=ll2v(lon,lat,1).normalize();
  const v=new THREE.Vector3().crossVectors(omega,p); // rad/Myr tangent
  const speed=v.length()*6371; // mm/yr  (rad/Myr * km  ~ mm/yr)
  return {v,speed};
}
function buildVectors(){
  clearGroup(overlay.vectors);
  const fld=motionField(curFrame().i); if(!fld)return;
  const arr=[];const heads=[];
  for(let lat=-78;lat<=78;lat+=9){
    for(let lon=-180;lon<180;lon+=9){
      const m=motionAt(fld,lon,lat);
      if(m.cf<0.30)continue;                       // no structure -> no claim
      const speed=Math.hypot(m.vx,m.vy);
      if(speed<6)continue;
      const base=ll2v(lon,lat,1.008);
      // east/north components -> a tangent vector on the sphere
      const north=new THREE.Vector3(0,1,0);
      const n=base.clone().normalize();
      const e=new THREE.Vector3().crossVectors(north,n).normalize();
      const nn=new THREE.Vector3().crossVectors(n,e).normalize();
      const dir=e.multiplyScalar(m.vx).add(nn.multiplyScalar(m.vy)).normalize();
      const len=Math.min(.085,.016+speed*.0007);
      const tip=base.clone().add(dir.multiplyScalar(len));
      arr.push(base.x,base.y,base.z,tip.x,tip.y,tip.z);
      // arrowhead
      const back=tip.clone().sub(base).normalize().multiplyScalar(len*.4);
      const side=new THREE.Vector3().crossVectors(tip.clone().normalize(),back).multiplyScalar(.4);
      const h1=tip.clone().sub(back).add(side),h2=tip.clone().sub(back).sub(side);
      heads.push(tip.x,tip.y,tip.z,h1.x,h1.y,h1.z, tip.x,tip.y,tip.z,h2.x,h2.y,h2.z);
    }
  }
  const g=new THREE.BufferGeometry();g.setAttribute('position',new THREE.Float32BufferAttribute(arr,3));
  overlay.vectors.add(new THREE.LineSegments(g,new THREE.LineBasicMaterial({color:0xffffff,transparent:true,opacity:.8})));
  const g2=new THREE.BufferGeometry();g2.setAttribute('position',new THREE.Float32BufferAttribute(heads,3));
  overlay.vectors.add(new THREE.LineSegments(g2,new THREE.LineBasicMaterial({color:0xffffff,transparent:true,opacity:.8})));
}

function pickGlobe(e){
  const rect=$('#gl').getBoundingClientRect();
  const mx=((e.clientX-rect.left)/rect.width)*2-1;
  const my=-((e.clientY-rect.top)/rect.height)*2+1;
  const ray=new THREE.Raycaster();ray.setFromCamera({x:mx,y:my},cam);
  const hit=ray.intersectObject(globe,false);
  if(!hit.length){closeInfo();return;}
  const lp=globe.worldToLocal(hit[0].point.clone()).normalize();
  const lat=Math.asin(THREE.MathUtils.clamp(lp.y,-1,1))/DEG;
  let lon=Math.atan2(lp.z,-lp.x)/DEG-180; // invert ll2v
  lon=((lon+540)%360)-180;
  selectAt(lon,lat,e);
}

/* ================= 2D map ================= */
const mcv=$('#map2d'),mctx=mcv.getContext('2d');
const DPR=Math.min(devicePixelRatio,2);
let mapView={dx:0,dy:0,dw:0,dh:0};
/* The map is drawn by the same terrain shader on a plane; this positions that
   plane and then paints only the vector overlays onto a transparent canvas
   stacked above it. */
function layoutMap(){
  const W=innerWidth,H=innerHeight;
  const topR=90, botR=150, avail=Math.max(120,H-topR-botR);
  let dw=W*0.98, dh=dw/2;
  if(dh>avail){dh=avail;dw=dh*2;}
  const dx=(W-dw)/2, dy=topR+(avail-dh)/2;
  mapView={dx,dy,dw,dh};
  orthoCam.left=-W/2; orthoCam.right=W/2; orthoCam.top=H/2; orthoCam.bottom=-H/2;
  orthoCam.updateProjectionMatrix();
  mapMesh.scale.set(dw,dh,1);
  mapMesh.position.set(dx+dw/2-W/2, H/2-(dy+dh/2), 0);
  if(mapClouds){mapClouds.scale.copy(mapMesh.scale);mapClouds.position.copy(mapMesh.position);mapClouds.position.z=0.01;}
}
function drawMapOverlays(){
  mctx.clearRect(0,0,mcv.width,mcv.height);
  const {dx,dy,dw,dh}=mapView;
  const X=dx*DPR,Y=dy*DPR,Wd=dw*DPR,Hd=dh*DPR;
  const fade=presentFade();
  if(state.layers.boundaries&&fade>0)drawBoundariesMap(X,Y,Wd,Hd,fade);
  const dfade=Math.min(1,Math.max(0,1-fade*1.25));
  if(state.layers.boundaries&&dfade>0)drawDerivedBoundsMap(X,Y,Wd,Hd,dfade);
  if(state.layers.hotspots)drawHotspotsMap(X,Y,Wd,Hd,1);
  if(state.layers.vectors)drawVectorsMap(X,Y,Wd,Hd,1);
}
/* Mollweide, matching the shader. Equal-area, so the flat map keeps polar
   regions in something close to their true proportion instead of smearing
   them across the full width as equirectangular does. */
function mollFwd(lon,lat){
  const ph=lat*DEG, la=lon*DEG;
  let th=ph;                                  // solve 2th+sin2th = pi*sin(phi)
  if(Math.abs(Math.abs(ph)-Math.PI/2)<1e-6){ th=ph; }
  else{ for(let k=0;k<6;k++){
      const dv=(2*th+Math.sin(2*th)-Math.PI*Math.sin(ph))/(2+2*Math.cos(2*th));
      th-=dv; if(Math.abs(dv)<1e-8)break; } }
  return [ (2/Math.PI)*la*Math.cos(th), Math.sin(th) ];   // x -2..2, y -1..1
}
function mollInv(xn,yn){
  if(xn*xn*0.25+yn*yn>1) return null;
  const th=Math.asin(Math.max(-1,Math.min(1,yn)));
  const lat=Math.asin(Math.max(-1,Math.min(1,(2*th+Math.sin(2*th))/Math.PI)))/DEG;
  const c=Math.cos(th); if(Math.abs(c)<1e-6) return null;
  const lon=(Math.PI*xn/(2*c))/DEG;
  if(Math.abs(lon)>180) return null;
  return [lon,lat];
}
function ll2map(lon,lat,dx,dy,dw,dh){
  /* THE PAN HAS TO HAPPEN HERE, and only here. The shader shifts the central
     meridian when it samples the terrain, but every overlay -- labels, plate
     boundaries, hotspots, click targets -- reaches the screen through this one
     function, so without the matching shift the map slid underneath a layer of
     labels that stayed where they were and floated over the wrong continents.
     One funnel, one correction: a feature at world longitude L is drawn at map
     longitude L - mapLon, wrapped, which is the exact inverse of what the
     fragment shader does to find which pixel shows that feature. */
  const ml=((lon-(state.mapLon||0))%360+540)%360-180;
  const [xn,yn]=mollFwd(ml,lat);
  return [dx+(xn/4+0.5)*dw, dy+(0.5-yn/2)*dh];
}
function drawBoundariesMap(dx,dy,dw,dh,fade){
  const draw=(list,color)=>{mctx.strokeStyle=color;mctx.globalAlpha=fade*.95;mctx.lineWidth=1.4;mctx.beginPath();
    for(const s of list){const[a,b]=ll2map(s[0],s[1],dx,dy,dw,dh);const[c,d]=ll2map(s[2],s[3],dx,dy,dw,dh);if(Math.abs(s[0]-s[2])>180)continue;mctx.moveTo(a,b);mctx.lineTo(c,d);}mctx.stroke();};
  draw(DATA.boundaries.ridge,'#e8534e');draw(DATA.boundaries.trench,'#59b0d6');draw(DATA.boundaries.transform,'#e0b23a');
  mctx.globalAlpha=1;
}
const BND_CSS={ridge:'#e8534e',trench:'#59b0d6',transform:'#e0b23a'};
function drawDerivedBoundsMap(dx,dy,dw,dh,fade){
  mctx.globalAlpha=fade*0.92; mctx.lineWidth=1.7*DPR;
  mctx.lineJoin='round'; mctx.lineCap='round';
  for(const b of eraPlates().b){
    mctx.strokeStyle=BND_CSS[b.c]||'#fff';
    mctx.beginPath();
    let pen=false, prev=null;
    for(const q of b.p){
      if(prev&&Math.abs(q[0]-prev[0])>180)pen=false;
      const a=ll2map(q[0],q[1],dx,dy,dw,dh);
      if(!pen){mctx.moveTo(a[0],a[1]);pen=true;}else mctx.lineTo(a[0],a[1]);
      prev=q;
    }
    mctx.stroke();
  }
  mctx.globalAlpha=1;
}
function drawHotspotsMap(dx,dy,dw,dh,fade){
  mctx.globalAlpha=fade;
  for(const h of hotspotsNow()){
    const fp=featurePos(h);
    const[x,y]=ll2map(fp[0],fp[1],dx,dy,dw,dh);
    const erupting=h.peak!==undefined&&Math.abs(state.age-h.peak)<6;
    if(h.k==='impact'){
      const R=Math.max(4,Math.min(11,(h.d||30)/180*11));
      const fresh=Math.exp(-Math.max(0,h.peak-state.age)/90);
      mctx.strokeStyle=erupting?'rgba(255,244,208,.9)':`rgba(201,214,232,${(.25+.4*fresh).toFixed(2)})`;
      mctx.lineWidth=(erupting?2.2:1.4)*DPR;
      mctx.beginPath();mctx.arc(x,y,R*DPR,0,6.28);mctx.stroke();
      if(erupting){mctx.fillStyle='rgba(255,244,208,.5)';mctx.beginPath();
        mctx.arc(x,y,R*.45*DPR,0,6.28);mctx.fill();}
      continue;
    }
    const R=erupting?9:h.k==='lip'?6.5:5, col=erupting?'255,210,87':'255,125,58';
    mctx.fillStyle=`rgba(${col},.32)`;mctx.beginPath();mctx.arc(x,y,R*DPR,0,6.28);mctx.fill();
    mctx.fillStyle=`rgb(${col})`;mctx.beginPath();mctx.arc(x,y,(erupting?3.4:2.2)*DPR,0,6.28);mctx.fill();
  }
  mctx.globalAlpha=1;
}
function drawVectorsMap(dx,dy,dw,dh,fade){
  const fld=motionField(curFrame().i); if(!fld)return;
  mctx.globalAlpha=fade*.85;mctx.strokeStyle='#fff';mctx.lineWidth=1.2*DPR;
  for(let lat=-78;lat<=78;lat+=9)for(let lon=-180;lon<180;lon+=9){
    const m=motionAt(fld,lon,lat);
    if(m.cf<0.30)continue;
    const speed=Math.hypot(m.vx,m.vy); if(speed<6)continue;
    // step a short way along the motion and project both ends
    const dlat=lat+m.vy*0.045, dlon=lon+m.vx*0.045/Math.max(0.25,Math.cos(lat*DEG));
    if(Math.abs(dlat)>88||Math.abs(dlon-lon)>60)continue;
    const a=ll2map(lon,lat,dx,dy,dw,dh), b=ll2map(dlon,dlat,dx,dy,dw,dh);
    const ang=Math.atan2(b[1]-a[1],b[0]-a[0]);
    const L=Math.min(17,5+speed*.16)*DPR;
    const ex=a[0]+Math.cos(ang)*L, ey=a[1]+Math.sin(ang)*L;
    mctx.beginPath();mctx.moveTo(a[0],a[1]);mctx.lineTo(ex,ey);
    mctx.lineTo(ex-Math.cos(ang-.4)*4*DPR,ey-Math.sin(ang-.4)*4*DPR);
    mctx.moveTo(ex,ey);mctx.lineTo(ex-Math.cos(ang+.4)*4*DPR,ey-Math.sin(ang+.4)*4*DPR);
    mctx.stroke();
  }
  mctx.globalAlpha=1;
}
function mapPick(e){
  const rect=mcv.getBoundingClientRect();const x=(e.clientX-rect.left),y=(e.clientY-rect.top);
  const{dx,dy,dw,dh}=mapView;
  const ll=mollInv(((x-dx)/dw-0.5)*4, (0.5-(y-dy)/dh)*2);
  if(!ll){closeInfo();return;}
  selectAt(ll[0],ll[1],e);
}
mcv.addEventListener('click',mapPick);

/* ================= selection / info ================= */
/* One projection for both views, so hit-testing and label layout can work in
   screen pixels. Testing in degrees was wrong at any zoom other than the
   default: a 7-degree radius is a handful of pixels zoomed out and half the
   window zoomed in. */
function projectLL(lon,lat,r){
  if(state.view==='globe'){
    const p=ll2v(lon,lat,r||1.02), wp=p.clone().applyMatrix4(globe.matrixWorld);
    const cp=wp.clone().project(cam);
    const nrm=p.clone().applyQuaternion(globe.quaternion).normalize();
    const toCam=cam.position.clone().sub(wp).normalize();
    const vis=!(cp.z>1||nrm.dot(toCam)<0.12);
    return {x:(cp.x*.5+.5)*innerWidth, y:(-cp.y*.5+.5)*innerHeight, vis};
  }
  const{dx,dy,dw,dh}=mapView||{};
  if(!dw)return{x:0,y:0,vis:false};
  const c=ll2map(lon,lat,dx,dy,dw,dh);
  return {x:c[0], y:c[1], vis:true};
}

/* Click priority. This used to lead with the present-day plate lookup gated on
   presentFade()>0.4, which is true all the way out to 24.75 Ma — and because
   PB2002 tiles the whole globe, EVERY click inside that window returned a
   plate and returned early. Craters, erupting provinces and era labels were
   unreachable for the first 25 Myr of the record. Small precise targets now go
   first, and the plate is the fallback for clicks that hit nothing specific. */
function selectAt(lon,lat,ev){
  const px=ev?{x:ev.clientX,y:ev.clientY}:projectLL(lon,lat);
  const fi=curFrame().i, z=elevField(fi);
  // 1. volcanism and impacts: small, precise, and the most interesting thing
  //    on the map when they are there
  if(state.layers.hotspots){
    let he=null,hd=1e9;
    for(const h of hotspotsNow()){
      const fp=featurePos(h);
      const p=projectLL(fp[0],fp[1]); if(!p.vis)continue;
      const d=Math.hypot(p.x-px.x,p.y-px.y);
      if(d<hd){hd=d;he=h;}
    }
    if(he&&hd<18){showEvent(he);return;}
  }
  // 2. a label the click effectively landed on
  const vis=DATA.labels.filter(l=>labelVisible(l));
  const spos=new Map();
  for(const l of vis){
    const sp=labelPos(l);
    const p=projectLL(sp[0],sp[1]); if(!p.vis)continue;
    spos.set(l,p);
  }
  let best=null,bd=1e9;
  for(const[l,p]of spos){const d=Math.hypot(p.x-px.x,p.y-px.y); if(d<bd){bd=d;best=l;}}
  if(best&&bd<26){showFeature(best,lon,lat);return;}
  // 3. present-day plate, while the present-day layer is still legible
  if(presentFade()>0.4){
    for(const p of DATA.plates){if(pointInRings(lon,lat,p.rings)){showPlate(p,lon,lat);return;}}
  }
  // 4. nearest label of the right kind: clicking water should name the ocean,
  //    not the continent beside it
  const onLand=z?elevAtLL(z,lon,lat)>0:true;
  const LANDY=new Set(['continent','orogen','desert','forest','grassland','tundra','basin','plateau','rift','ice','region']);
  const wanted=[...spos.keys()].filter(l=>LANDY.has(l.t)===onLand);
  const pool=wanted.length?wanted:[...spos.keys()];
  best=null;bd=1e9;
  for(const l of pool){const p=spos.get(l);const d=Math.hypot(p.x-px.x,p.y-px.y); if(d<bd){bd=d;best=l;}}
  if(best&&bd<Math.min(innerWidth,innerHeight)*0.42)showFeature(best,lon,lat);else closeInfo();
}
function showPlate(p,lon,lat){
  state.selPlate=p.code;
  const rows=[];
  if(p.motion){const{speed}=velocityAt(lon,lat,p.motion);
    rows.push(['Motion here',`${speed.toFixed(0)} mm/yr`]);
    rows.push(['Euler pole',`${p.motion.lat.toFixed(1)}°, ${p.motion.lon.toFixed(1)}°`]);
    rows.push(['Rotation rate',`${p.motion.w.toFixed(3)}°/Myr`]);
  }
  const zf=elevField(curFrame().i);
  if(zf){const e=elevAtLL(zf,lon,lat);
    rows.push([e>=0?'Elevation':'Depth', `${Math.abs(Math.round(e)).toLocaleString()} m`]);}
  rows.push(['Clicked','~'+Math.abs(lat).toFixed(0)+'°'+(lat>=0?'N':'S')+' '+Math.abs(lon).toFixed(0)+'°'+(lon>=0?'E':'W')]);
  const reg=regionalAt(p.name,state.age);
  const extra=reg?`<div class="ihead">Fossil record here</div><p class="desc">${esc(reg)}</p>`:'';
  /* The plate polygons are surveyed present-day PB2002. They stay legible for
     the first few tens of millions of years, but the outline is today's — say
     so rather than implying it was measured for the displayed age. */
  openInfo({name:p.name,
    tag:'Tectonic plate · '+(Math.abs(state.age)<1?'present day':'present-day outline'),
    rows,desc:plateDesc(p.name),extra,wide:!!extra});
}
function showEvent(h){
  const rows=[];
  const kind=h.k==='impact'?'Impact structure':h.k==='lip'?'Large igneous province':'Mantle plume';
  let tag, extra='';
  if(h.k==='impact'){
    const since=Math.max(0,h.peak-state.age);
    const sl=h.sl||90, gone=since>sl;
    tag=kind+' · '+(since<1?'just struck':gone?'eroded away':'visible scar');
    rows.push(['Rim diameter',`${h.d} km`]);
    /* Say how well the age is actually known. A quarter of the catalogue has
       no radiometric age at all, and presenting those with the same authority
       as a U-Pb date is the kind of quiet overclaim this app should not make. */
    rows.push(['Impact age',`${h.peak} Ma`+(h.cf&&h.cf!=='precise'?` (${h.cf})`:'')]);
    if(h.cfu)rows.push(['Age constraint',h.cfu]);
    rows.push([since<1?'Status':'Age of scar',
      since<1?'just struck':`${Math.round(since)} Myr old`]);
    rows.push(['Stayed visible',sl>=500?'to the present':`~${sl} Myr`]);
    if(h.slw)extra+=`<div class="ihead">Why that long</div><p class="desc">${esc(h.slw)}</p>`;
    if(h.ge)extra+=`<div class="ihead">${gone?'What outlasted it':'Global signature'}</div>`+
      `<p class="desc">${esc(h.ge)}</p>`;
  }else{
    const e0=Math.min(h.e0!==undefined?h.e0:h.a0,h.e1!==undefined?h.e1:h.a1);
    const e1=Math.max(h.e0!==undefined?h.e0:h.a0,h.e1!==undefined?h.e1:h.a1);
    /* A flood basalt is an eruption for a moment and a landform for a very
       long time. Say which of the two you are looking at. A plume is never
       "erupting" in this sense — it is simply active for its whole life. */
    const erupting=h.k==='lip'&&state.age>=e0-1&&state.age<=e1+1;
    tag=kind+' · '+(h.k==='plume'?'active':erupting?'erupting':'standing');
    if(h.k==='lip'){
      rows.push(['Erupted',`${e1}–${e0} Ma`]);
      if(h.peak!==undefined)rows.push(['Peak',`${h.peak} Ma`]);
      if(h.vu!==undefined){
        rows.push(['A landform until',h.vu===0?'the present day':`${h.vu} Ma`]);
        if(!erupting)rows.push(['Age of province',`${Math.round(h.peak-state.age)} Myr`]);
      }
      if(h.vw)extra+=`<div class="ihead">As a landform</div><p class="desc">${esc(h.vw)}</p>`;
    }else{
      rows.push(['Active',`${Math.max(h.a0,h.a1)}–${Math.min(h.a0,h.a1)} Ma`]);
    }
  }
  const[hlon,hlat]=featurePos(h);   // where it sits at the displayed age
  rows.push(['Position','~'+Math.abs(hlat).toFixed(0)+'°'+(hlat>=0?'N':'S')+' '+
    Math.abs(hlon).toFixed(0)+'°'+(hlon>=0?'E':'W')]);
  if(h.k==='plume')extra+=`<div class="ihead">On position</div><p class="desc">`+
    `Plumes are anchored in the mantle while plates slide over them, so this marker `+
    `stays put and the crust moves past it. That is an approximation: Hawaii is known `+
    `to have drifted about 15° south between 81 and 47 Ma.</p>`;
  openInfo({name:h.n,tag,rows,desc:h.d1||'',extra,wide:!!extra,
    art:artFor(h.k==='impact'?'crater':h.k==='lip'?'volcanism':'plume')});
}
const COMPASS=['north','north-east','east','south-east','south','south-west','west','north-west'];
function bearingName(vx,vy){
  const b=(Math.atan2(vx,vy)*180/Math.PI+360)%360;
  return COMPASS[Math.round(b/45)%8];
}
function showFeature(l,lon,lat){
  const at=labelPos(l);
  const useLon=(lon===undefined?at[0]:lon), useLat=(lat===undefined?at[1]:lat);
  $('#infoName').textContent=l.n;
  /* Every type needs an entry. Only four were listed, so the other ten drew the
     card header as "UNDEFINED · 5 MA" — clicking any rift, lake, desert or
     crater in the app hit it. */
  const kind={continent:'Landmass',ocean:'Ocean basin',sea:'Epeiric sea',
    orogen:'Mountain belt',rift:'Rift',lake:'Lake',desert:'Desert',
    island:'Island',ice:'Ice sheet',basin:'Basin',forest:'Forest',tundra:'Tundra',
    region:'Region',plateau:'Plateau',grassland:'Grassland'}[l.t]||'Feature';
  $('#infoTag').textContent=kind+' · '+fmtAge(Math.round(state.age));
  const rows=[];
  // live measurement from the derived motion field, so the panel describes
  // this feature at THIS moment rather than quoting a fixed fact
  const fld=motionField(curFrame().i);
  if(fld){
    const m=motionAt(fld,useLon,useLat);
    if(m.cf>0.22){
      const sp=Math.hypot(m.vx,m.vy);
      rows.push(['Moving',`${sp.toFixed(0)} mm/yr ${bearingName(m.vx,m.vy)}`]);
    }
  }
  const z=elevField(curFrame().i);
  if(z){
    const e=elevAtLL(z,useLon,useLat);
    rows.push([e>=0?'Elevation':'Depth', `${Math.abs(Math.round(e)).toLocaleString()} m`]);
  }
  const span=[Math.min(l.a0,l.a1),Math.max(l.a0,l.a1)];
  rows.push(['On the map',`${fmtAge(span[1])} – ${fmtAge(span[0])}`]);
  rows.push(['Position',`${Math.abs(useLat).toFixed(0)}°${useLat>=0?'N':'S'} ${Math.abs(useLon).toFixed(0)}°${useLon>=0?'E':'W'}`]);
  const m2=nearestMeta();
  rows.push(['World then',`${m2.gmst.toFixed(1)}°C · ${m2.sealevel>=0?'+':''}${m2.sealevel} m seas`]);
  /* Prefer the description written for THIS moment in the feature's life; the
     timeless one is the fallback, not the default. */
  const ph=phaseDesc(l,state.age);
  let extra='';
  if(ph&&l.d)extra+=`<div class="ihead">In general</div><p class="desc">${esc(l.d)}</p>`;
  // What the rocks of this landmass, at this age, actually preserve.
  const reg=regionalAt(l.n,state.age);
  if(reg)extra+=`<div class="ihead">Fossil record here</div><p class="desc">${esc(reg)}</p>`;
  /* Life of the age, for anything big enough to host a biota.

     WIDENED with the province layer. The list used to stop at the biome-ish and
     basin-ish types, so 133 labels -- 40% of them, every mountain belt, basin,
     rift, desert and plateau -- showed no biota at all. That was the right call
     while the only thing on offer was one global interval list: better silence
     than the world's fauna printed under "Ural Mountains". It is the wrong call
     now that the model can name the province 126 of those 133 sat in.

     Still excluded: `ice`, `volcano` and `impact`. An ice sheet is not a habitat
     and a crater is a point, and for those the honest answer is the one the card
     already gives. */
  const BIG=new Set(['continent','ocean','sea','forest','grassland','tundra','island',
                     'region','lake','orogen','basin','rift','desert','plateau',
                     'craton','terrane']);
  if(BIG.has(l.t))extra+=lifeSection(l);
  openInfo({name:l.n,
    tag:kind+' · '+fmtAge(Math.round(state.age)),
    rows, desc:ph||l.d||featureDesc(l.n), extra, wide:!!extra,
    art:artFor(l.t,undefined,l.n)});
}
function closeInfo(){$('#info').classList.remove('show');state.selPlate=null;}
$('#infoClose').onclick=closeInfo;
function plateDesc(n){const d={
  'Pacific':'The largest plate, shrinking as subduction consumes its margins around the Ring of Fire.',
  'North America':'Carries the continent plus the western Atlantic seafloor; diverging from Eurasia at the Mid-Atlantic Ridge.',
  'Africa':'Splitting along the East African Rift, where the Somalia plate is peeling away.',
  'Eurasia':'The largest continental plate; colliding with India and Arabia to raise the Himalaya and Zagros.',
  'India':'Sprinted north from Gondwana and still drives into Asia at ~50 mm/yr.',
  'Antarctica':'Nearly ringed by spreading ridges, leaving it almost stationary over the South Pole.',
  'Australia':'The fastest-moving major continental plate, migrating north toward Asia.',
  'Nazca':'Young oceanic plate subducting beneath South America to build the Andes.',
  'South America':'Drifting west, overriding the Nazca plate along its Pacific margin.'};
  return d[n]||'One of Earth’s present-day lithospheric plates. Toggle motion vectors to see its velocity field.';}
/* ============ intervals, supercontinents, life ============ */
function esc(s){return String(s==null?'':s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));}
function fmtSpan(a0,a1){
  const lo=Math.min(a0,a1), hi=Math.max(a0,a1);
  if(hi<=0)return `+${-hi}–${-lo} Myr`;
  if(lo<0)return `+${-lo} Myr – ${hi} Ma`;
  return `${hi}–${lo} Ma`;
}
/* The present is a boundary case: the projected "Near Future" runs (-30, 0]
   and the Quaternary runs [0, 2.58), so age 0 satisfies both. Split on sign
   first — at or after the present you want the real interval, not the
   projection that happens to end there. */
function intervalAt(age){
  const proj=age<0;
  return (DATA.eras.intervals||[]).find(i=>
    (i.rank==='projected')===proj &&
    age>=Math.min(i.a0,i.a1) && age<=Math.max(i.a0,i.a1))||null;
}
function lifeAt(age){
  return (DATA.life.life||[]).find(e=>age>=Math.min(e.a0,e.a1)&&age<=Math.max(e.a0,e.a1))||null;
}
function biomesAt(age){
  const B=DATA.life.biomes||[]; if(!B.length)return [];
  let best=B[0],bd=1e9;
  for(const b of B){const d=Math.abs(b.age-age); if(d<bd){bd=d;best=b;}}
  return best.biomes||[];
}
function regionalAt(name,age){
  const R=(DATA.life.regional||{})[name]; if(!R)return null;
  const hit=R.find(r=>age>=Math.min(r.a0,r.a1)&&age<=Math.max(r.a0,r.a1));
  return hit?hit.text:null;
}
/* A feature that lives for 300 Myr is not doing the same thing throughout, so
   long-lived entries carry a description per phase; fall back to the timeless
   one when nothing matches. */
function phaseDesc(l,age){
  if(l.ph)for(const p of l.ph){
    if(age>=Math.min(p.a0,p.a1)&&age<=Math.max(p.a0,p.a1))return p.d;
  }
  return null;
}
/* A taxon may carry its own age window w=[old,young], tighter than the
   interval it sits in -- Homo sapiens inside the Quaternary, say. Hide it when
   the slider is outside that window, so a species does not appear before it
   evolved or after it died. */
function taxonNow(t){
  if(!t.w) return true;
  return state.age<=t.w[0]+0.001 && state.age>=t.w[1]-0.001;
}
/* How big something was, in the unit a reader would use for it: a 2.5 m
   Arthropleura, a 70 cm Meganeura wingspan, a 3 mm ostracod. Fixed units make
   one of those three unreadable whichever unit is chosen. */
function sizeStr(m){
  if(!(m>0))return '';
  if(m>=1)return (m>=10?Math.round(m):Math.round(m*10)/10)+' m';
  if(m>=0.01)return Math.round(m*100)+' cm';
  return (Math.round(m*10000)/10)+' mm';
}
function lifeHTML(taxa,limit){
  taxa=taxa.filter(taxonNow);
  const I=DATA.life.icons||{};
  return '<div class="life">'+taxa.slice(0,limit||99).map(t=>{
    /* B4. The drawing was always right and the text never said how big the
       animal was or what it ate. Only the fields taxa_db actually has are
       printed, so a taxon it does not cover keeps exactly its old card
       instead of gaining a row of blanks. */
    const bits=[];
    const sz=sizeStr(t.sz); if(sz)bits.push(sz);
    if(t.dt)bits.push(esc(t.dt));
    if(t.hb)bits.push(esc(t.hb));
    const attr=bits.length?`<div class="lattr">${bits.join(' · ')}</div>`:'';
    return `<div class="lifeitem"><div class="lifeicon ${esc(t.realm)}">`+
    `<svg viewBox="0 0 64 40">${I[t.ic]||''}</svg></div>`+
    `<div class="lifetxt"><div class="ln2">${esc(t.n)}</div>`+
    `<div class="lr">${esc(t.r)} · ${esc(t.realm)}</div>`+
    `<div class="lnote">${esc(t.note)}</div>${attr}</div></div>`;
  }).join('')+'</div>';
}
/* Which organisms to show for a clicked feature.

   THE CARD IS COMPOSED AT BUILD TIME (build/biota.py), not here. Every organism
   the app can show is declared once in a registry -- what it is, when it lived,
   where it lived -- and each label's card is assembled from that per age:
   the label's curated occurrences first, then its province's markers, then
   whatever else the registry places on this crust at this moment; all of it
   filtered by age and by place, and balanced between fauna and flora on
   purpose. It ships as runs over whole-Myr ages:

       cards[label] = {r: [[a_lo, a_hi, tier, provinceId, groups, shared?, curatedIds?], ...],
                       n: {taxonId: a note local to this label}}
       groups       = [[key, [taxon ids]], ...]   key: fauna | flora | other,
                      or the same three prefixed "shelf-" -- the seas that lay
                      across a land label (every sea before there was life on
                      land; only what a curated list names after that) -- or
                      "shore-": curated land and air life on a sea card (what fell
                      into the Solnhofen lagoon) -- or "sea-": a label typed for
                      its tectonics (an oceanic plateau, a flooded rift) whose
                      surface is water at this age.
       tier         x  a curated EXCEPTION locality, atypical for its province
                    c  curated taxa plus what the model adds around them
                    p  no curated list: the province and the registry
                    r  no named province either: the registry, for this crust

   What used to live here -- three tiers with three data shapes, a realm filter
   that was a guess about the locality, a province tuple held constant for sixty
   million years -- was the source of Bison at 60 Ma and moose in Patagonia.
   build/audit_biota.py replays every one of these runs against the registry
   and fails the build on an anachronism, a misplacement, or a land card that
   shows animals and no plants or plants and no animals. */
const MARINE_T=new Set(['ocean','sea']);
function cardAt(name,age){
  const C=(DATA.life.cards||{})[name], R=C&&C.r; if(!R||!R.length)return null;
  const a=Math.round(Math.max(0,age));
  let best=null,bd=1e9;
  for(const r of R){
    if(a>=r[0]&&a<=r[1])return r;
    const d=Math.min(Math.abs(a-r[0]),Math.abs(a-r[1]));
    if(d<bd){bd=d;best=r;}
  }
  /* A label stays on the map a little past its window (labelVisible's slack),
     so its card does too; further than that and the run is about another time. */
  return bd<=1.5?best:null;
}
function sparseAt(name,age){
  const S=(DATA.life.sparse||{})[name]; if(!S)return null;
  const h=S.find(r=>age>=Math.min(r.a0,r.a1)&&age<=Math.max(r.a0,r.a1));
  return h?h.why:null;
}
function groupTitle(key,taxa,marine){
  if(key==='fauna')return 'Fauna';
  if(key==='flora')return marine?'Flora and algae':'Flora';
  if(taxa.length&&taxa.every(t=>t.kd==='deposit'))return 'In the rock';
  return marine?'Plankton and microbes':'Microbial life';
}
function lifeSection(l){
  const age=state.age, when=fmtAge(Math.round(age)), marine=MARINE_T.has(l.t);
  const run=age>-0.5?cardAt(l.n,age):null;
  if(run){
    const [,,tier,pid,groups,shared,cur]=run;
    const T=DATA.life.taxa||[], notes=((DATA.life.cards||{})[l.n]||{}).n;
    const prov=(pid!==null&&pid!==undefined)?(DATA.life.provinces||{})[pid]:null;
    const named=prov&&tier!=='x';
    let h=`<div class="ihead">${named?esc(prov.n)+' · '+when:'Life here at '+when}</div>`;
    if(named&&prov.note)h+=`<p class="desc">${esc(prov.note)}</p>`;
    /* Before the Silurian a land card has almost nothing of its own to show,
       and saying so is the interesting half of the answer. */
    /* Where the honest list is short the build says why (life.sparse), and the
       reason belongs on the card it explains -- not only where there is no card. */
    const thin=sparseAt(l.n,age); if(thin)h+=`<p class="desc">${esc(thin)}</p>`;
    const seaRun=groups.some(g=>g[0].startsWith('sea-'));
    if(!marine&&!seaRun&&age>430)h+=`<p class="desc">The land itself is bare rock, sand and `+
      `microbial crust — vascular plants do not spread until the Silurian. What lived `+
      `here lived in the seas that lay across it.</p>`;
    let shelfHead=false, shoreHead=false;
    for(const [key,ids] of groups){
      const shelf=key.startsWith('shelf-'), sea=key.startsWith('sea-'), shore=key.startsWith('shore-'),
            k=shelf?key.slice(6):sea?key.slice(4):shore?key.slice(6):key;
      /* a label's local note belongs to the runs in which that taxon is CURATED
         here (run[6]); the same taxon arriving as fill at another age keeps the
         registry's own, place-neutral note */
      const taxa=ids.map(i=>{const t=T[i]||{}; const ln=notes&&cur&&cur.includes(i)&&notes[i];
                             return ln?Object.assign({},t,{note:ln}):t;});
      if(!taxa.length)continue;
      if(shelf&&!shelfHead){h+=`<div class="ihead">In the seas across it</div>`;shelfHead=true;}
      if(shore&&!shoreHead){h+=`<div class="ihead">On its shores and in the air above it</div>`;shoreHead=true;}
      h+=`<div class="lsub">${groupTitle(k,taxa,(marine||shelf||sea)&&!shore)}</div>`+lifeHTML(taxa);
    }
    if(tier==='x')h+=`<p class="desc">A locality that does not fit its region`+
      (prov?`: the surrounding ${esc(prov.n)} looked nothing like this`:``)+
      `. It is catalogued in its own right rather than taken from the province around it.</p>`;
    if(shared)h+=`<p class="desc">${esc(shared)}</p>`;
    if(named&&prov.c==='moderate'&&tier==='p')h+=`<p class="desc">The province is modelled `+
      `from palaeolatitude and the block this sat on; treat its boundary as a gradient, `+
      `not a line.</p>`;
    return h;
  }
  /* NO COMPOSED CARD. That is the projected future, a label the build could not
     give a home crust, or an age at which the registry places nothing here. The
     interval-wide list is the honest remainder, under a heading that says it is
     interval-wide -- never a claim that these lived at this spot. */
  const why=sparseAt(l.n,age);
  if(why)return `<div class="ihead">Fossil record here</div><p class="desc">${esc(why)}</p>`;
  const L=lifeAt(age);
  if(!L||!L.taxa||!L.taxa.length)return '';
  const want=marine?['sea']:(l.t==='lake'?['fresh','land','air']:['land','air','fresh']);
  const reg=l.rg||null;
  const pick=L.taxa.filter(t=>{
    if(!want.includes(t.realm))return false;
    if(reg&&t.en&&!t.en.some(r=>reg.includes(r)))return false;
    return true;
  });
  if(pick.length){
    const head=marine?`Worldwide in the sea at ${when}`:`Worldwide on land at ${when}`;
    return `<div class="ihead">${head}</div>`+lifeGroupsHTML(pick,6,marine)+
      `<p class="desc">This is the GLOBAL list for the interval — nothing is catalogued `+
      `for this spot. Not a claim that these lived here.</p>`;
  }
  if(marine)return '';
  return `<div class="ihead">On land at ${when}</div><p class="desc">`+
    (age>430
      ? `Essentially nothing. Land is bare rock, sand and microbial crust — `+
        `vascular plants do not spread until the Silurian.`
      : `No land group is catalogued for this interval yet.`)+`</p>`;
}
/* A flat list sorted into its fauna, its flora and the rest, each under its own
   sub-heading, for the lists that do not come pre-grouped (the interval cards
   and the global fallback). `k` is bound from the registry at build time. */
function lifeGroupsHTML(taxa,limit,marine){
  taxa=taxa.filter(taxonNow);
  const by={fauna:[],flora:[],other:[]};
  for(const t of taxa)(by[t.k]||by.other).push(t);
  if(!by.fauna.length||!by.flora.length)return lifeHTML(taxa,limit);
  const n=limit||99, nf=Math.min(by.fauna.length,Math.ceil(n/2)),
        nl=Math.min(by.flora.length,n-nf);
  let h=`<div class="lsub">Fauna</div>`+lifeHTML(by.fauna,Math.max(nf,n-nl-Math.min(by.other.length,1)));
  h+=`<div class="lsub">${marine?'Flora and algae':'Flora'}</div>`+lifeHTML(by.flora,nl);
  return h;
}
function listHTML(title,items){
  if(!items||!items.length)return '';
  return `<div class="ihead">${esc(title)}</div><ul class="evlist">`+
    items.map(x=>`<li>${esc(x)}</li>`).join('')+'</ul>';
}
/* A schematic for a card that has no organism to draw.

   `kind` is a feature type ("rift", "crater", "supercontinent", ...). Returns
   null when nothing is mapped, and the caller simply gets no figure — better a
   text-only card than a picture of the wrong thing. The caption is deliberately
   generic in its wording ("a rift, in cross-section") because that is what the
   drawing is: nobody surveyed THIS rift for it. */
const ART_NOTE='Generic diagram of this kind of feature, not a survey of this one.';
function artFor(kind,note,name){
  const A=DATA.art||{};
  // A named override wins: an Andean arc and a continental collision are both
  // "orogen" but are built by different mechanisms, and the generic diagram
  // would be wrong for one of them.
  const id=(name&&(A.byName||{})[name])||(A.byType||{})[kind];
  const a=id&&(A.art||{})[id];
  if(!a)return null;
  return {svg:a.svg, caption:a.caption+' '+(note===undefined?ART_NOTE:note)};
}
/* A real photograph for this feature, if one exists under a licence this
   project will ship. photos.py fetches from Wikimedia Commons and accepts only
   public domain, CC0 and plain CC-BY -- share-alike is refused for the same
   reason it is for the silhouettes. */
function photoHTML(name){
  const p=(DATA.photos||{})[name];
  if(!p)return '';
  const by=p.artist&&p.artist!=='(unattributed)'?esc(p.artist):'unattributed';
  const link=p.page?`<a href="${esc(p.page)}" target="_blank" rel="noopener">Wikimedia Commons</a>`:'Wikimedia Commons';
  return `<figure class="cardphoto zoomfig" tabindex="0" role="button"`
    +` aria-label="Enlarge photograph: ${esc(p.title)}" title="Click to enlarge">`
    +`<img src="${esc(p.file)}" alt="${esc(p.title)}" loading="lazy">`
    +`<figcaption>${esc(p.caption)}`
    +`<span class="cred">${by} · ${esc(p.licence)} · ${link}</span>`
    +`</figcaption></figure>`;
}
/* MODEL-GENERATED FIGURES.

   Distinct from the schematics in feature_art.py, and the difference is the
   point. A schematic is a drawing of what a KIND of thing looks like; these are
   drawn by "Deep Research/diagrams and illustrations/make_diagrams.py" FROM the
   app's own tables -- the oxygen panel plots climate.py's O2 column, the
   atoll/guyot panel plots the same subsidence law seamounts.py stamps into the
   sea floor -- so they cannot drift away from what the model actually does. If
   the table changes and the figure is not regenerated, the figure is wrong and
   regenerating it is one command.

   Keyed on card name. A card can carry both: the schematic says what this kind
   of thing IS, the figure says what our numbers SAY about it. */
const FIGURES={
  'Emperor Seamounts':['09-atoll-guyot-subsidence.svg',
    'Darwin’s subsidence sequence, drawn from the same half-space law the sea floor uses: island, atoll, guyot.'],
  'Sea of Japan':['10-back-arc-rollback.svg',
    'Slab roll-back opening a back-arc basin behind a subduction zone.'],
  'Glossopteris Flora':['11-glossopteris-gondwana.svg',
    'The five-continent Glossopteris distribution — the evidence Suess used in 1885 to name Gondwana.'],
  'Ontong Java Plateau':['04-lip-to-extinction-cascade.svg',
    'How a large igneous province becomes an ocean anoxic event.'],
  'Caribbean LIP':['04-lip-to-extinction-cascade.svg',
    'How a large igneous province becomes an ocean anoxic event.'],
  'Siberian Traps':['04-lip-to-extinction-cascade.svg',
    'How a large igneous province becomes a mass extinction.'],
  'Oceanic Anoxic Event 1a':['04-lip-to-extinction-cascade.svg',
    'Ontong Java to OAE 1a: the cascade, step by step.'],
  'Oceanic Anoxic Event 2':['04-lip-to-extinction-cascade.svg',
    'The Caribbean plateau to OAE 2: the cascade, step by step.'],
  'Palaeocene–Eocene Thermal Maximum':['07-cenozoic-climate-events.svg',
    'Cenozoic climate events on one axis: warmings above the line, drawdowns below.'],
  'Azolla Event':['07-cenozoic-climate-events.svg',
    'Cenozoic climate events on one axis: warmings above the line, drawdowns below.'],
  'Early Eocene Climatic Optimum':['07-cenozoic-climate-events.svg',
    'Cenozoic climate events on one axis: warmings above the line, drawdowns below.'],
  /* The only climate-event card that had no graphic at all. It also needs one
     more than the others do: every other mass extinction here has a single
     killer, and this one has two running in opposite directions -- a world
     freezing and draining, then the same world thawing and drowning in anoxic
     water. A bar on a timeline cannot say that. */
  'Hirnantian Anoxia':['13-hirnantian-two-pulses.svg',
    'The End-Ordovician in two pulses: ice grows and the shelf seas drain, then the ice melts and anoxic water floods back in.'],
  'Great Oxidation Event':['08-oxygen-through-time.svg',
    'Oxygen through time, with the Lomagundi overshoot and the crash that followed.'],
  'Guadalupian':['08-oxygen-through-time.svg',
    'Oxygen through time. The Permo-Carboniferous peak is near 30%, not 35%.'],
  'Pennsylvanian':['08-oxygen-through-time.svg',
    'Oxygen through time, from this app’s own climate table.']
};
function modelFigHTML(name){
  const f=FIGURES[name]; if(!f)return '';
  /* NOT loading="lazy". These are 5-6 KB and the element is only created when
     a card opens, so deferring buys nothing -- and a lazy image inside a panel
     that has just been written to the DOM does not always get an intersection
     callback, which showed up here as a figure that never appeared. */
  /* CLICKABLE, like the schematic above it. These are CHARTS -- an oxygen
     curve, a Cenozoic event axis -- drawn at card width, which is about 210px
     in the climate-event card. That is wide enough to see there is a graph and
     too narrow to read one, which is exactly the case the zoom overlay exists
     for. It was only ever wired to figHTML's inline SVG, so every model figure
     looked identical to a clickable schematic and did nothing. */
  return `<figure class="modelfig zoomfig" tabindex="0" role="button"`
    +` aria-label="Enlarge chart: ${esc(f[1])}" title="Click to enlarge">`
    +`<img src="figures/${f[0]}" alt="${esc(f[1])}">`
    +`<figcaption>${esc(f[1])}<span class="cred">Generated from this model’s own tables, `
    +`so it cannot disagree with the map.</span></figcaption></figure>`;
}
function figHTML(a){
  if(!a||!a.svg)return '';
  /* "slice" so that anywhere the figure is given a fixed height (the extinction
     card's dropdown is only ~158px tall in total) it crops to a banner instead
     of squashing the drawing. Where height is left to the width, the aspect
     matches the viewBox exactly and slice and meet are the same thing. */
  /* CLICKABLE. In the climate-event dropdown the figure is cropped to a ~50px
     banner, which is enough to say "there is a diagram here" and far too small
     to read one. The same markup now opens full size in an overlay, so the
     small version can stay small without the drawing being wasted. */
  return `<figure class="cardfig zoomfig" tabindex="0" role="button"`+
    ` aria-label="Enlarge: ${esc(a.caption)}" title="Click to enlarge">`+
    `<svg viewBox="0 0 300 118" role="img"`+
    ` preserveAspectRatio="xMidYMid slice" aria-hidden="true">`+
    `${a.svg}</svg><figcaption>${esc(a.caption)}</figcaption></figure>`;
}
function openInfo(o){
  $('#infoName').textContent=o.name;
  $('#infoTag').textContent=o.tag||'';
  $('#infoRows').innerHTML=(o.rows||[]).map(r=>`<div class="row">${r[0]}<b>${r[1]}</b></div>`).join('');
  const fig=$('#infoArt');
  fig.innerHTML=figHTML(o.art)+photoHTML(o.name)+modelFigHTML(o.name);
  fig.hidden=!fig.innerHTML;
  $('#infoDesc').textContent=o.desc||'';
  $('#infoExtra').innerHTML=o.extra||'';
  $('#info').classList.toggle('wide',!!o.wide);
  $('#info').scrollTop=0;
  $('#info').classList.add('show');
}
function jumpTo(age){
  state.age=Math.max(-250,Math.min(1000,age));
  state.playing=false;syncPlay();syncSlider();
  ageStep();                                   // before the new age's maps are bound: the ground on screen still has to note where its crust was (3.45.1)
  bindTextures();buildBoundaries();buildHotspots();buildVectors();updateReadout();
  markSidebarCurrent();markGlaciationList();markClimateEventList();markInterchangeList();
}
function showInterval(i){
  const mid=(i.a0+i.a1)/2;
  const L=lifeAt(mid), bio=biomesAt(mid);
  let extra='';
  extra+=listHTML('Key events',i.key_events);
  if(bio.length)extra+=`<div class="ihead">Biomes</div><ul class="evlist">`+
    bio.map(b=>`<li><b style="color:#c6d0dd">${esc(b.name)}</b> — ${esc(b.note)}</li>`).join('')+'</ul>';
  if(L&&L.taxa&&L.taxa.length)extra+=`<div class="ihead">Life</div>`+lifeGroupsHTML(L.taxa,8,false);
  openInfo({name:i.name,
    tag:(i.rank==='projected'?'Projected interval · ':'')+fmtSpan(i.a0,i.a1),
    rows:[['Span',fmtSpan(i.a0,i.a1)],['Part of',`${i.era}`]],
    desc:i.summary, extra, wide:true});
  jumpTo(mid);
}
function showSupercontinent(s){
  const rows=[['Assembly',fmtSpan(s.assembly[0],s.assembly[1])],
              ['Coherent',fmtSpan(s.peak[0],s.peak[1])],
              ['Break-up',fmtSpan(s.breakup[0],s.breakup[1])]];
  let extra='';
  if(s.life)extra+=`<div class="ihead">Life it carried</div><p class="desc">${esc(s.life)}</p>`;
  if(s.fate)extra+=`<div class="ihead">What happened to it</div><p class="desc">${esc(s.fate)}</p>`;
  /* Say WHAT is disputed, the way the glaciation cards do. All five of these
     used to print one identical sentence, which told a reader nothing about the
     difference between a supercontinent that may never have assembled and four
     rival forecasts of the next one. */
  if(s.contested)extra+=`<div class="ihead">Still argued over</div><p class="desc">${esc(s.contested)}</p>`;
  else if(s.disputed)extra+=`<div class="ihead">Contested</div><p class="desc">`+
    `This one is not settled. It is shown because it is in the published literature, `+
    `not because the reconstruction is agreed.</p>`;
  openInfo({name:s.name,tag:(s.disputed?'Disputed · ':'')+'Supercontinent',
            rows,desc:s.summary,extra,wide:true,
            art:artFor('supercontinent',
              'Schematic, not a reconstruction — for the real shape of '+
              s.name+', use the map.')});
  jumpTo(s.jump_age);
}
function buildEraList(){
  const iv=(DATA.eras.intervals||[]).slice();
  if(!iv.length)return;
  // far future -> present -> far past, which is how the timeline reads
  iv.sort((a,b)=>((a.a0+a.a1)/2)-((b.a0+b.a1)/2));
  let html='',group=null;
  for(const i of iv){
    if(i.era!==group){group=i.era;html+=`<div class="gh">${esc(group)}</div>`;}
    html+=`<div class="erow${i.rank==='projected'?' proj':''}" data-era="${esc(i.name)}">`+
      `<span class="en">${esc(i.name)}</span><span class="ea">${fmtSpan(i.a0,i.a1)}</span></div>`;
  }
  const box=$('#eraList'); box.innerHTML=html;
  box.querySelectorAll('.erow').forEach(el=>{
    el.onclick=()=>{const i=iv.find(x=>x.name===el.dataset.era); if(i)showInterval(i);};
  });
}
function buildScList(){
  const sc=(DATA.eras.supercontinents||[]).slice();
  if(!sc.length)return;
  sc.sort((a,b)=>a.jump_age-b.jump_age);
  const box=$('#scList');
  box.innerHTML=sc.map(s=>
    `<div class="srow" data-sc="${esc(s.name)}"><div class="sn">${esc(s.name)}</div>`+
    `<div class="sa">${fmtSpan(Math.min(...s.breakup),Math.max(...s.assembly))}</div>`+
    (s.disputed?'<div class="sd">Disputed</div>':'')+`</div>`).join('');
  box.querySelectorAll('.srow').forEach(el=>{
    el.onclick=()=>{const s=sc.find(x=>x.name===el.dataset.sc); if(s)showSupercontinent(s);};
  });
}
let _curEra=null;
function markSidebarCurrent(){
  const i=intervalAt(state.age), n=i?i.name:null;
  if(n===_curEra)return; _curEra=n;
  document.querySelectorAll('.erow').forEach(el=>
    el.classList.toggle('cur',el.dataset.era===n));
  document.querySelectorAll('.srow').forEach(el=>{
    const s=(DATA.eras.supercontinents||[]).find(x=>x.name===el.dataset.sc);
    el.classList.toggle('cur',!!s&&state.age>=Math.min(...s.breakup)&&state.age<=Math.max(...s.assembly));
  });
}
document.querySelectorAll('.panel .ph').forEach(h=>{
  h.onclick=()=>h.parentElement.classList.toggle('open');
});
function showEraPlate(d){
  const p=DATA.plates.find(x=>x.name===d.n);
  if(p&&presentFade()>0.4){showPlate(p,d.lon,d.lat);return;}
  /* The past's plates are Merdith et al. (2021) resolved with pyGPlates
     (build_plates_gplates.py); the future's are the future engine's own
     (build_plates_future.py), where plates that have stopped moving against
     each other are one plate, listed in d.m. */
  const fut=state.age<0, rows=[];
  if(d.a)rows.push(['Area',`${d.a>=10?d.a.toFixed(0):d.a.toFixed(1)} million km²`]);
  else if(d.s>2)rows.push(['Relative size',`${d.s}`]);
  rows.push(['Position',`${Math.abs(d.lat).toFixed(0)}°${d.lat>=0?'N':'S'} ${Math.abs(d.lon).toFixed(0)}°${d.lon>=0?'E':'W'}`]);
  if(fut&&d.m&&d.m.length>1)rows.push(['Moving as one',d.m.join(', ')]);
  openInfo({name:d.n,tag:'Plate · '+fmtAge(Math.round(state.age)),rows,
    desc:fut?'A plate in this projection of the future: today\'s plates carried on today\'s '+
         'measured motions for the first 25 million years, then along the stages of '+
         'Scotese\'s Pangaea Proxima. Where continents have collided and stopped moving '+
         'against each other they ride one plate, so there are fewer plates the further '+
         'ahead you go. Boundaries are classed by how the plates move across them: '+
         'opening (ridge), closing (trench) or sliding past (transform).'
        :'A plate in Merdith et al. (2021)\'s full-plate model of the last billion years, '+
         'resolved at this age: its boundaries are the model\'s own ridges, subduction '+
         'zones and transforms, carried on its rotations.'});
}

function featureDesc(n){const d={
  'Pangaea':'The last supercontinent, assembled ~320 Ma; its arid interior spawned vast red-bed deserts.',
  'Pangaea Proxima':'A projected future supercontinent forming as the Atlantic closes and continents re-fuse around Africa.',
  'Rodinia':'A Precambrian supercontinent (~1000 Ma) at the heart of the Neoproterozoic world.',
  'Gondwana':'The southern supercontinent (South America, Africa, India, Australia, Antarctica) that drifted across the South Pole.',
  'Laurasia':'The northern half of Pangaea (North America + Eurasia) after the Tethys and Atlantic began to open.',
  'Panthalassa':'The world-ocean that surrounded Pangaea — ancestor of the Pacific.',
  'Tethys Ocean':'The tropical seaway between Gondwana and Laurasia, cradle of vast carbonate platforms.',
  'Iapetus Ocean':'The early-Paleozoic ocean that closed to build the Caledonian and Appalachian mountains.',
  'Neo-Panthalassa':'The projected future world-ocean on the far side of Pangaea Proxima.'};
  return d[n]||'An era-specific paleogeographic feature, reconstructed from PALEOMAP data.';}

/* ================= labels =================
   Anchoring every name straight onto its feature reads fine when features are
   spread out and turns into an unreadable pile when they are not: at 325 Ma the
   Appalachian, Alleghanian, Ouachita and Antler belts are four names inside one
   corner of Pangaea. So placement is a layout problem, not a projection
   problem. Names are sorted by importance and placed greedily, each taking the
   nearest free slot to its anchor; a name pushed more than a few pixels gets a
   leader line back to the feature, and one that cannot fit anywhere near its
   anchor is dropped rather than drawn on top of something else. */
const labelEls=new Map();
const plateEls=[];
const PRI={continent:100,ocean:90,sea:72,region:66,orogen:60,ice:58,desert:56,
           forest:55,tundra:53,grassland:52,plateau:50,basin:48,rift:47,island:44,plate:30};
/* A little slack either side stops names strobing on and off as the slider
   crosses a window edge, but 6 Myr was enough to float future-only features
   like Baja Island over the present-day map. Keyframes are 5 Myr apart, so
   half that is all the smoothing this needs -- EXCEPT for the recent lakes,
   whose windows are only thousands of years: a flat 2.5 Myr slack floated
   Pleistocene lakes (Agassiz, Bonneville) onto the present-day map, so cap the
   slack at half the window for anything shorter than 5 Myr. */
/* The slack keeps a name from flickering on and off as the age crosses its
   window edge during playback. It used to be 2.5 Myr, which is half a keyframe
   — long enough for a label to outlive the thing it names: the Western Interior
   Seaway drains out of the terrain by 70 Ma and the name hung on to 67.5.
   0.8 Myr still covers the jitter without claiming a feature exists after the
   map has stopped drawing it. */
function labelVisible(l){const a=state.age,t=Math.min(0.8,Math.abs(l.a1-l.a0)*0.5);
  return a>=Math.min(l.a0,l.a1)-t&&a<=Math.max(l.a0,l.a1)+t;}
function ensureLabels(){
  const box=$('#labels');
  for(const l of DATA.labels){
    if(labelEls.has(l))continue;
    const e=document.createElement('div');
    e.className='plabel '+l.t; e.textContent=l.n;
    e.title=l.n;
    e.addEventListener('click',ev=>{ev.stopPropagation();showFeature(l);});
    box.appendChild(e); labelEls.set(l,e);
  }
}
function measureEl(e){
  const key=e.innerHTML;
  if(e._mk===key)return;
  e._mk=key; e._mw=e.offsetWidth||42; e._mh=e.offsetHeight||14;
}
/* Candidate offsets from the anchor: on it first, then progressively further,
   vertical before horizontal because a name reads best directly above or below
   the thing it names. Horizontal steps are stretched since labels are wide. */
const RINGS=(()=>{
  const o=[[0,0]];
  for(const r of [16,29,44,62,82])
    for(const a of [90,270,50,130,230,310,0,180])
      o.push([Math.cos(a*DEG)*r*1.45, -Math.sin(a*DEG)*r]);
  return o;
})();
/* Panels are opaque, so a name underneath one is simply lost. Read their real
   rects so this stays right as panels collapse, open and resize -- but not
   EVERY frame: layoutLabels writes label styles each frame, so a same-frame
   getBoundingClientRect forces a synchronous reflow against dirty layout.
   Panels move on user actions, not per frame; a 200 ms-stale rect is
   indistinguishable on screen and the forced reflow goes away. */
let _uiRects=null,_uiRectsAt=-1e9;
addEventListener('resize',()=>{_uiRectsAt=-1e9;});
function uiRects(){
  const now=performance.now();
  if(_uiRects&&now-_uiRectsAt<200)return _uiRects;
  const out=[];
  /* Use #title and #readout rather than #topbar: the bar spans the full width
     and stands 210px tall to fit the readout, but it is transparent in
     between, and excluding the whole band cost the upper third of the globe. */
  for(const sel of ['#leftrail','#controls','#title','#readout','#bottom','#info']){
    const el=$(sel); if(!el)continue;
    const cs=getComputedStyle(el);
    if(cs.display==='none'||+cs.opacity<0.05)continue;
    const r=el.getBoundingClientRect();
    if(r.width>0&&r.height>0)out.push(r);
  }
  _uiRects=out;_uiRectsAt=now;
  return out;
}
let _leadStr='';
function drawLeaders(list){
  const s=$('#leaders');
  const str=list.map(l=>`<line x1="${l[0].toFixed(1)}" y1="${l[1].toFixed(1)}" x2="${l[2].toFixed(1)}" y2="${l[3].toFixed(1)}"/>`).join('');
  if(str===_leadStr)return;
  _leadStr=str;
  s.setAttribute('width',innerWidth); s.setAttribute('height',innerHeight);
  s.setAttribute('viewBox',`0 0 ${innerWidth} ${innerHeight}`);
  s.innerHTML=str;
}
function layoutLabels(){
  const fi=curFrame().i;
  const cands=[];
  if(state.layers.labels){
    for(const[l,e]of labelEls){
      if(!labelVisible(l)){e.classList.remove('show');continue;}
      const sp=labelPos(l);
      const p=projectLL(sp[0],sp[1]);
      if(!p.vis){e.classList.remove('show');continue;}
      cands.push({e,x:p.x,y:p.y,pri:(PRI[l.t]||40)+(l.w||0)});
    }
  }else for(const[,e]of labelEls)e.classList.remove('show');
  /* Don't print a plate name the era-label layer is already showing —
     "NORTH AMERICA" stacked on "North America" is just noise. */
  const shown=new Set();
  for(const[l,e]of labelEls)if(e.classList.contains('show')||cands.some(c=>c.e===e))shown.add(l.n.toLowerCase());
  const plist=state.layers.boundaries?eraPlates().p.filter(d=>!shown.has(d.n.toLowerCase())):[];
  const box=$('#labels');
  while(plateEls.length<plist.length){
    const e=document.createElement('div'); e.className='plabel plate';
    e.addEventListener('click',ev=>{ev.stopPropagation();if(e._pd)showEraPlate(e._pd);});
    box.appendChild(e); plateEls.push(e);
  }
  for(let i=0;i<plateEls.length;i++){
    const e=plateEls[i], d=plist[i];
    if(!d){e.classList.remove('show');e._pd=null;continue;}
    e._pd=d;
    const html=d.n+(d.s>2?` <span class="sp">${d.s}</span>`:'');
    if(e.innerHTML!==html)e.innerHTML=html;
    const p=projectLL(d.lon,d.lat);
    if(!p.vis){e.classList.remove('show');continue;}
    cands.push({e,x:p.x,y:p.y,pri:PRI.plate});
  }

  cands.sort((a,b)=>b.pri-a.pri);
  /* NO ZOOM DECLUTTER (user round, 2026-08-02). A tiering by zoom shipped on
     2026-08-01 -- only high-priority names survived far out -- and it made the
     map unreadable in a different way: a name that is present at one distance
     and gone at another cannot be checked for, so it became impossible to tell
     a label the model LACKS from one the view is withholding. Everything that
     can be placed is now placed at every zoom, and collision avoidance below is
     the only thing that ever hides a name. */
  const minPri=0, cap=Infinity;
  const panels=uiRects(), placed=[], leaders=[];
  const GAP=3;
  let nplaced=0;
  for(const c of cands){
    if(c.pri<minPri||nplaced>=cap){c.e.classList.remove('show');continue;}
    const e=c.e; measureEl(e);
    const w=e._mw+GAP*2, h=e._mh+GAP*2;
    let put=null;
    for(const[ox,oy]of RINGS){
      const x=c.x+ox, y=c.y+oy;
      if(x-w/2<4||x+w/2>innerWidth-4||y-h/2<4||y+h/2>innerHeight-4)continue;
      let hit=false;
      for(const r of placed)
        if(Math.abs(x-r.x)<(w+r.w)/2+2&&Math.abs(y-r.y)<(h+r.h)/2+2){hit=true;break;}
      if(!hit)for(const r of panels)
        if(x+w/2>r.left-2&&x-w/2<r.right+2&&y+h/2>r.top-2&&y-h/2<r.bottom+2){hit=true;break;}
      if(!hit){put={x,y};break;}
    }
    if(!put){e.classList.remove('show');continue;}
    placed.push({x:put.x,y:put.y,w,h});
    nplaced++;
    e.style.left=put.x+'px'; e.style.top=put.y+'px'; e.classList.add('show');
    if(Math.hypot(put.x-c.x,put.y-c.y)>17)leaders.push([c.x,c.y,put.x,put.y]);
  }
  drawLeaders(leaders);
}

/* ================= time & environment ================= */
function fmtAge(a){if(a===0)return'Present';return a>0?`${a} Ma`:`+${-a} Myr`;}
/* THE TEMPERATURE GRAPH (the Atlas port, 2026-09-07). The timeline's gmst
   column -- the same modelled global mean the readout prints -- drawn once
   across the whole span, 1000 Ma at the left edge, the present 80% across,
   +250 Myr at the right, on a fixed -50..+40 C scale that widens rather than
   clips should a future table exceed it (TectonicPolicy.chartScale). A
   polyline through the 251 records, never a spline: a smooth curve would
   invent overshoot between samples. Only the marker, the value and the
   description move with the age, and only when the age changes, so weather
   frames never touch the graph. The values are the inherited model's, not
   observations; the readout's own caveats stand. */
const GMST_W=272,GMST_TOP=10,GMST_BOT=62;
let _gmstScale=null,_gmstLastAge=null;
function buildGmstChart(){
  const fig=$('#gmstChart'); if(!fig||!DATA.timeline||!DATA.timeline.length)return;
  _gmstScale=TectonicPolicy.chartScale(DATA.timeline);
  const pts=[];
  for(const rec of DATA.timeline){
    if(!rec||!Number.isFinite(rec.age)||!Number.isFinite(rec.gmst))continue;
    pts.push([TectonicPolicy.chartX(rec.age,GMST_W),TectonicPolicy.chartY(rec.gmst,_gmstScale,GMST_TOP,GMST_BOT)]);
  }
  if(pts.length<2){fig.hidden=true;_gmstScale=null;return;}
  pts.sort((a,b)=>a[0]-b[0]);   // left to right; the timeline itself is never reordered
  $('#gmstPath').setAttribute('d',pts.map((q,i)=>(i?'L':'M')+q[0].toFixed(1)+','+q[1].toFixed(1)).join(' '));
  const y0=TectonicPolicy.chartY(0,_gmstScale,GMST_TOP,GMST_BOT).toFixed(1);
  const z=$('#gmstZero'); z.setAttribute('y1',y0); z.setAttribute('y2',y0);
  fig.hidden=false; _gmstLastAge=null;
}
function updateGmstChart(age,gmst){
  if(!_gmstScale||!Number.isFinite(gmst)||age===_gmstLastAge)return;
  _gmstLastAge=age;
  const x=TectonicPolicy.chartX(age,GMST_W).toFixed(1), y=TectonicPolicy.chartY(gmst,_gmstScale,GMST_TOP,GMST_BOT).toFixed(1);
  const l=$('#gmstAgeLine'); l.setAttribute('x1',x); l.setAttribute('x2',x);
  const d=$('#gmstDot'); d.setAttribute('cx',x); d.setAttribute('cy',y);
  $('#gmstSel').textContent='Global mean '+gmst.toFixed(1)+'\u00b0C';
  $('#gmstDesc').textContent='Modelled global mean temperature from 1,000 million years ago to 250 million years ahead, '+
    'on a scale of '+_gmstScale.lo+' to '+_gmstScale.hi+' degrees Celsius. At '+fmtAge(Math.round(age))+' it is '+gmst.toFixed(1)+' degrees Celsius.';
}
function presentFade(){const a=state.age;// present-day layers fade out into deep time / future
  if(a<=0)return a<-30?0:1+ a/30*0; // future: fade fast
  return Math.max(0,1-a/45);}
function curFrame(){return frameAt(state.age);}
function nearestMeta(){const A=ages();let bi=0,bd=1e9;A.forEach((v,i)=>{const d=Math.abs(v-state.age);if(d<bd){bd=d;bi=i;}});return DATA.timeline[bi];}
function updateReadout(){
  const m=nearestMeta(); const cf=curFrame();
  $('#age').textContent=fmtAge(Math.round(state.age));
  let epoch=m.epoch,period=m.period;
  if(state.age<-5){ // future: no geologic period
    period='Future projection';
    epoch = state.age<=-170?'Pangaea Proxima':state.age<=-60?'Atlantic closing':'Near future';
  }
  $('#eraName').textContent=epoch;$('#periodName').textContent=period;
  /* What the map DRAWS, not what the table intends. This used to read the
     threshold -- anything warmer than the ice-free sentinel counted as polar
     caps -- and announced ice caps at 41 keyframes that drew none, because an
     interpolated ice line at 88 degrees is a cap five degrees across that
     nothing can render. iceLand/iceSea are measured per keyframe by
     refresh_manifest and describe the picture in front of you. */
  const iceL=m.iceLand||0, iceS=m.iceSea||0;
  const iceWord = iceL>0.06 ? 'continental sheets'
                : iceL>0.01 ? 'polar caps'
                : (iceL>0.002||iceS>0.02) ? 'small polar ice'
                : iceS>0.002 ? 'sea ice only' : 'ice-free';
  /* The climate STATE is named from the same number the readout prints, on
     PhanDA's own thresholds (Judd et al. 2024): icehouse below 18 C, cool
     greenhouse to 24, warm greenhouse to 30, hothouse above.

     It used to be named from `temp`, the -1..+1 anomaly proxy the shader uses,
     which is a different quantity with different breakpoints -- so at 250 Ma the
     readout said "28.5 C" and "Hothouse" side by side, when 28.5 C is a warm
     greenhouse in the scheme being invoked. Naming the state from the
     temperature makes the two halves of the same line agree. */
  /* The vegetation label describes extent, but direction matters: in the past
     a partly-vegetated world is greening, in the projected future it is a
     biosphere in RETREAT as the supercontinent and brightening Sun push life
     to the margins — "spreading forests" would read exactly backwards there. */
  const veg = state.age<0
    ? (m.veg<0.05?'Barren land':m.veg<0.35?'Refugia only':m.veg<0.6?'Retreating to margins':m.veg<0.85?'Thinning, drylands spreading':'Vegetated')
    : (m.veg<0.05?'Barren land':m.veg<0.4?'Sparse land plants':m.veg<0.85?'Spreading forests':'Vegetated');
  const L=(k)=>{const A=DATA.timeline[cf.i],B=DATA.timeline[cf.j];return A[k]+(B[k]-A[k])*cf.t;};
  const gmst=L('gmst'), co2=L('co2'), o2=L('o2'), sol=L('sol');
  updateGmstChart(state.age,gmst);   // the same interpolated value the line below prints
  const tw = gmst>30 ? 'Hothouse' : gmst>24 ? 'Warm greenhouse'
           : gmst>18 ? 'Cool greenhouse' : 'Icehouse';
  /* Solar luminosity, from the standard solar model — the faint young Sun in
     the deep past (about 8% dimmer at 1000 Ma) brightening to a few percent
     above today in the far future. Only shown once it is large enough to
     matter, so the present sits without a near-zero "+0.0%". */
  const sunStr = (sol===undefined||Math.abs(sol)<0.2) ? ''
    : ` &nbsp;·&nbsp; <b>Sun</b> ${sol>0?'+':''}${sol.toFixed(1)}%`;
  /* Be honest about what is measured and what is not. Proxy CO2 runs out in
     the Ordovician and there is NO published eustatic sea-level curve at all
     before 541 Ma — the standard compilations start at the Cambrian base. Any
     number shown deeper than that is model output with an uncertainty span of
     roughly an order of magnitude, and the readout should say so rather than
     present it with the same authority as a Cenozoic value. The future is
     projection by the same token. */
  const modelled = state.age>540 || state.age<0;
  const tag = modelled
    ? `<span style="color:#7a8494">&nbsp;· ${state.age<0?'projected':'modelled'}</span>` : '';
  /* Biomes are what the world would actually look like to stand in, which the
     scalar readouts above never convey. Names are era-appropriate: there is no
     grassland before the Cenozoic and no land biome at all worth the word
     before plants, so this reads "microbial crust" in the Precambrian rather
     than dressing bare rock up as tundra. */
  const bio=biomesAt(state.age).slice(0,3).map(b=>b.name);
  /* Background extinction rate (extinctions per million species-years), spiking
     when the timeline crosses a mass extinction. Deep-time values are estimates,
     hence the "~". */
  const xr=extinctionInfo(state.age);
  const xrStr=xr.rate<10?xr.rate.toFixed(1):Math.round(xr.rate).toLocaleString();
  $('#env').innerHTML=
     `<b>Avg temp</b> ${gmst.toFixed(1)}&deg;C &nbsp;·&nbsp; <b>Sea level</b> ${m.sealevel>=0?'+':''}${m.sealevel} m<br>`
    +`<b>CO<sub>2</sub></b> ${Math.round(co2).toLocaleString()} ppm &nbsp;·&nbsp; <b>O<sub>2</sub></b> ${o2.toFixed(1)}%${tag}<br>`
    +`<b>Climate</b> ${tw} &nbsp;·&nbsp; <b>Ice</b> ${iceWord}${sunStr}<br>`
    +`<b>Extinction rate</b> ~${xrStr} E/MSY <span style="color:#8790a0">(${xr.label})</span><br>`
    +`<b>Biosphere</b> ${veg}`
    +(bio.length?`<br><b>Biomes</b> ${bio.map(esc).join(' · ')}`:'');
  /* The controls panel is fixed at 220 px from the top, which the readout
     used to clear; with the temperature graph it no longer always does, so
     the panel follows the readout's real bottom (desktop layout only: on a
     phone the panel is a drawer with its own rule). The extinction and
     context boxes already follow the panel. */
  if(!matchMedia('(max-width:720px),(max-height:560px)').matches){
    const rb=$('#readout').getBoundingClientRect(), ctl=$('#controls');
    if(rb.bottom>60&&innerHeight>0){const top=Math.max(220,Math.round(rb.bottom+14))+'px';
      if(ctl.style.top!==top)ctl.style.top=top;}
  }
  /* The picture's own state, beside the age it claims: a preview or a
     neighbouring still is 'Loading terrain', a bound pair whose other fields
     are still landing is 'Refining detail', a settled pair says nothing. */
  const st=$('#surfStatus');
  if(st){const m=_surface.mode;
    const txt=(m==='preview'||m==='still'||m==='stale'||m==='sheets')?'Loading terrain\u2026':(m==='full'&&_surface.refining)?'Refining detail\u2026':'';
    if(st.textContent!==txt)st.textContent=txt;
    st.hidden=!txt;}
  markSidebarCurrent();
  updateExtinction();updateContextCards();
}

/* Mass-extinction events. Each has phases keyed to age windows: the extinction
   itself plus ~5 Myr (title = the event), then one or more "Aftermath" phases
   that run for as long as the crisis kept reshaping the planet. A phase is
   active when lo <= age <= hi (age decreases toward the present, so a phase's
   younger edge is `lo`). Content: causes, effects, the die-off, and the legacy. */
const MASS_EXTINCTIONS=[
 {name:"End-Ordovician", phases:[
   {hi:445,lo:440,t:"End-Ordovician Mass Extinction",b:`The second-largest extinction of the Phanerozoic, and the only great one driven by <b>cold</b>. As Gondwana drifted over the South Pole, a short, sharp ice age locked water into ice sheets and dropped sea level by roughly 100 m, draining the shallow tropical shelves where almost all life then lived. A few hundred thousand years later the glaciers melted, seas rose, and oxygen-poor water spread back over the shelves — a lethal one-two punch. About <b>85% of marine species</b> vanished: graptolites, brachiopods, trilobites, conodonts and the first reef-builders. Life was still almost wholly marine, so the land came through largely untouched.`},
   {hi:440,lo:432,t:"Aftermath: Silurian Recovery",b:`Recovery was relatively quick. The cold-tolerant survivors — the "<i>Hirnantia</i>" fauna — gave way as warm shelf seas returned and diversity rebuilt through the Early Silurian. But the reef ecosystems took millions of years to reassemble, and the graptolites never recovered their former reach. The event reshuffled which groups would dominate the Silurian seas.`},
 ]},
 {name:"Late Devonian", phases:[
   {hi:372,lo:367,t:"Late Devonian Mass Extinction",b:`A drawn-out crisis of pulses rather than a single blow, centred on the Frasnian–Famennian boundary. Widespread <b>ocean anoxia</b> — recorded in black "Kellwasser" shales — repeatedly starved the seas of oxygen, amplified by cooling and, many argue, by the spread of the first forests: deep-rooted land plants weathered rock and flushed nutrients into the oceans, triggering algal blooms and dead zones. Around <b>75% of species</b> were lost. The great stromatoporoid–coral reefs — the largest the world had yet built — collapsed, and armoured placoderm fish were nearly wiped out.`},
   {hi:367,lo:358,t:"Aftermath: The Reef Gap",b:`The oceans fell into a prolonged "reef gap": metazoan reefs stayed rare through the rest of the Devonian and deep into the Carboniferous, more than 100 million years passing before reef systems of comparable scale returned. A final pulse near the period's end (the Hangenberg event) struck again. On land, the earliest tetrapods kept taking shape, and the survivors set the stage for the coming coal forests.`},
 ]},
 {name:"End-Permian", phases:[
   {hi:252,lo:247,t:"End-Permian Mass Extinction — “The Great Dying”",b:`The largest extinction in Earth's history — the closest complex life has come to ending. The <b>Siberian Traps</b>, one of the greatest volcanic outpourings ever, erupted through coal and salt beds and pumped vast volumes of CO₂, methane and sulphur into the air over tens of thousands of years. Temperatures soared, the oceans acidified, lost their oxygen and turned <b>euxinic</b> — poisoned with hydrogen sulphide — while the land baked and dried. About <b>96% of marine species</b> and some 70% of land-vertebrate families died. Reefs, trilobites and the entire dominant Permian order of life were annihilated.`},
   {hi:247,lo:243,t:"Aftermath: The Dead Zone",b:`For millions of years the Early Triassic was a hot, impoverished dead zone. Coal vanishes from the rock record — a "coal gap" — reefs are absent, and a handful of disaster taxa like the clam <i>Claraia</i> and the burrowing, pig-snouted <i>Lystrosaurus</i> dominated near-empty ecosystems. Repeated pulses of extreme warming kept knocking any recovery back down.`},
   {hi:243,lo:237,t:"Aftermath: The Long Recovery",b:`Full recovery took around <b>8–10 million years</b> — far longer than any other extinction. Only once the climate finally steadied did new groups radiate into the emptied world: the first archosaurs and, from them, the ancestors of the dinosaurs, alongside the earliest marine reptiles and the first modern-style reefs. The Permian world did not return; a new one was built on its ruins.`},
 ]},
 {name:"End-Triassic", phases:[
   {hi:201,lo:196,t:"End-Triassic Mass Extinction",b:`As Pangaea began to tear apart, the <b>Central Atlantic Magmatic Province</b> flooded a region the size of a continent with lava, releasing CO₂ that spiked global warming and acidified the oceans. About <b>76% of species</b> vanished, including many large amphibians, most of the conodonts, and the crurotarsan archosaurs — crocodile-line reptiles that until then had rivalled the early dinosaurs. The event emptied ecological niches on land and at sea alike.`},
   {hi:196,lo:189,t:"Aftermath: The Age of Dinosaurs Begins",b:`With their chief competitors gone, the <b>dinosaurs radiated</b> to dominate terrestrial ecosystems for the next 135 million years. The Jurassic opened with new marine reptiles — ichthyosaurs and plesiosaurs — and fresh ammonoid faunas filling the emptied seas, and with the first truly giant dinosaurs beginning to appear.`},
 ]},
 {name:"End-Cretaceous", phases:[
   {hi:66,lo:61,t:"End-Cretaceous (K–Pg) Mass Extinction",b:`A <b>10-km asteroid</b> struck Chicxulub, in what is now the Yucatán, with the energy of billions of atomic bombs — while the Deccan Traps were already erupting in India. The impact threw a global veil of dust and sulphate aerosols into the sky that blocked sunlight for months to years, collapsing photosynthesis on land and in the surface ocean; wildfires, tsunamis and a brief pulse of searing heat followed. About <b>76% of species</b> died, including <b>all non-avian dinosaurs</b>, the ammonites, the great marine reptiles, and much of the plankton at the base of ocean food webs.`},
   {hi:61,lo:56,t:"Aftermath: The Empty World",b:`The earliest Paleocene was a stunned, low-diversity world. "Disaster" ferns and hardy weeds recolonised scorched ground first; ocean productivity stayed depressed for tens to hundreds of thousands of years — a "Strangelove ocean" nearly emptied of surface life. The survivors were mostly small, generalist and burrowing animals that could shelter and scavenge through the dark.`},
   {hi:56,lo:50,t:"Aftermath: The Rise of Mammals",b:`With the dinosaurs gone, <b>mammals</b> — until then small and nocturnal — radiated explosively into the empty niches, growing larger and more varied within a few million years. Birds (the last surviving dinosaurs) and flowering plants diversified alongside them, assembling the recognisably modern world. A sharp warming spike, the PETM, would soon test that new order.`},
 ]},
 {name:"Holocene (Sixth) Extinction", proposed:true, phases:[
   {hi:0.06,lo:-0.6,t:"Holocene / Anthropocene Extinction (in progress)",b:`A proposed <b>sixth mass extinction</b> — unfolding now, and unique in being driven by a single species. Since the late Pleistocene, habitat loss, overexploitation, invasive species, pollution and rapid climate change have pushed extinction rates to an estimated <b>100–1,000× the natural background</b>. The megafauna went first (mammoths, giant ground sloths, moas); amphibians, reef corals, freshwater life and insects are in steep decline now. <b>The debate:</b> rates are unambiguously and sharply elevated, but cumulative losses so far — a few percent of assessed species — have not yet reached the ~75% threshold that defines the Big Five. Whether Earth has entered a true mass extinction, or is on a trajectory toward one within centuries if trends hold, is genuinely contested (Barnosky et al. 2011, <i>Nature</i>; Ceballos et al. 2015; IUCN Red List). Unlike the ancient events, its scale is still ours to decide.`},
   {hi:-0.6,lo:-8,t:"Aftermath: Projected Recovery",b:`<b>Projection, not record.</b> Should a full sixth extinction run its course, the Big Five suggest what follows: reefs and large-bodied animals lost first, ecosystems simplified and run by weedy generalists, and a rebuilding of biodiversity measured not in human lifetimes but in <b>millions of years</b> — the seas took ~10 Myr to recover after the End-Permian. What actually happens along this stretch of the timeline is unwritten, and depends on choices made now.`},
 ]},
];
let extinctExpanded=false, extinctKey=null, extinctShown=false;
function extinctPhaseAt(age){
  for(const ev of MASS_EXTINCTIONS)for(let i=0;i<ev.phases.length;i++){
    const p=ev.phases[i];
    if(age<=p.hi && age>=p.lo) return {ev,p,i};
  }
  return null;
}
function positionExtinct(){
  const box=$('#extinctBox'); if(!box||box.classList.contains('hidden')) return;
  // Sit just under the controls panel. The CSS top is a good static default;
  // refine it from the panel's real height only when the layout is valid (the
  // in-app preview pane can report a collapsed 0-size layout).
  const c=$('#controls').getBoundingClientRect();
  if(c.bottom>80 && innerHeight>0) box.style.top=(c.bottom+12)+'px';
}
// Called every frame; only touches the DOM when the active phase actually
// changes, so it is cheap to poll.
function updateExtinction(){
  const box=$('#extinctBox'); if(!box) return;
  const cur=extinctPhaseAt(state.age);
  if(!cur){ if(extinctShown){box.classList.add('hidden');extinctShown=false;extinctKey=null;markExtinctList(null);positionContext();} return; }
  const key=cur.ev.name+'|'+cur.p.t;
  if(key!==extinctKey){
    extinctKey=key;
    const after=cur.p.t.indexOf('Aftermath')===0;
    const eb=$('#extinctEyebrow');
    eb.textContent=after?'Aftermath':(cur.ev.proposed?'Proposed Extinction':'Mass Extinction');
    eb.className=after?'after':'';
    $('#extinctTitle').textContent=cur.p.t.replace(/^Aftermath: /,'');
    // The figure goes in the collapsible body, so it costs nothing until the
    // card is opened. Aftermath phases describe recovery, not the boundary
    // itself, so they get no figure rather than a misleading one.
    // Shorter note than ART_NOTE: this card is 210px wide, and the standard
    // three-line disclaimer would outweigh the figure it qualifies.
    const xa=after?null:artFor('extinction',
      cur.ev.proposed
        ? 'This one has no boundary layer yet — it is measured in living '+
          'populations, not read from rock.'
        : 'Generic diagram, not this event’s own section.');
    $('#extinctBody').innerHTML=(xa?figHTML(xa):'')+cur.p.b;
    box.classList.toggle('open', extinctExpanded);
    markExtinctList(cur);
  }
  if(!extinctShown){ box.classList.remove('hidden'); extinctShown=true; positionExtinct(); positionContext(); }
}
$('#extinctHead').addEventListener('click',()=>{
  extinctExpanded=!extinctExpanded;
  $('#extinctBox').classList.toggle('open', extinctExpanded);
});
// Peak extinction rate during each event's main pulse, as a multiple of the
// contemporary background (very rough — these are order-of-magnitude estimates).
const EX_SEV={"End-Ordovician":120,"Late Devonian":70,"End-Permian":500,
              "End-Triassic":90,"End-Cretaceous":250,"Holocene (Sixth) Extinction":300};
function bgRate(age){
  // Background genus extinction rate in E/MSY (extinctions per million
  // species-years). The Phanerozoic background DECLINED — high and volatile in
  // the early Paleozoic, lower and steadier by the Cenozoic (Raup & Sepkoski;
  // Alroy). ~0.3 today rising to ~2 in the early Paleozoic. Shown with "~".
  return 0.3 + 1.7*Math.min(1, Math.max(0,age)/470);
}
function extinctionInfo(age){
  const bg=bgRate(age), cur=extinctPhaseAt(age);
  if(!cur) return {rate:bg, label:'background'};
  if(cur.p.t.indexOf('Aftermath')===0) return {rate:bg*5, label:'elevated · recovering'};
  return {rate:bg*(EX_SEV[cur.ev.name]||60),
          label: cur.ev.proposed?'proposed 6th extinction' : 'mass extinction'};
}
// Jump the timeline to a phase (from the Mass-extinctions panel) and open the card.
function jumpToExtinction(evName, phase){
  const ev=MASS_EXTINCTIONS.find(e=>e.name===evName); if(!ev) return;
  const p=ev.phases[phase]; if(!p) return;
  extinctExpanded=true;
  jumpTo((p.hi+p.lo)/2);
}
function buildExtinctionList(){
  const box=$('#exList'); if(!box) return;
  const evs=MASS_EXTINCTIONS.slice().sort((a,b)=>a.phases[0].hi-b.phases[0].hi); // recent -> deep past
  let html='';
  for(const ev of evs){
    const m=ev.phases[0];
    const date=m.hi<0.1?'now':fmtAge(Math.round(m.hi));
    html+=`<div class="exrow${ev.proposed?' proj':''}" data-ev="${esc(ev.name)}" data-ph="0">`
        +`<span class="exn">${esc(ev.name.replace(' (Sixth) Extinction',''))}`
        +`${ev.proposed?' <span class="exq">proposed</span>':''}</span>`
        +`<span class="exd">${date}</span></div>`;
    for(let k=1;k<ev.phases.length;k++){
      html+=`<div class="exsub" data-ev="${esc(ev.name)}" data-ph="${k}">`
          +`${esc(ev.phases[k].t.replace(/^Aftermath: /,'↳ '))}</div>`;
    }
  }
  box.innerHTML=html;
  box.querySelectorAll('[data-ev]').forEach(el=>{ el.onclick=()=>jumpToExtinction(el.dataset.ev, +el.dataset.ph); });
}
/* Glaciations: the third navigable structure in the left rail, after the
   intervals and the supercontinents. It is deliberately NOT a list of
   intervals -- an ice age cuts across the timescale's divisions -- and not a
   list of features either, because it is a state of the whole system rather
   than a place. Data comes from eras.json; the card reuses openInfo so it
   gets the ice-sheet figure and the same layout as everything else. */
function glaciationsList(){
  return ((DATA.eras&&DATA.eras.glaciations)||[]).slice()
    .sort((a,b)=>a.a1-b.a1);   // recent first, matching the extinctions above
}
function buildGlaciationList(){
  const box=$('#glList'); if(!box) return;
  const gs=glaciationsList();
  box.innerHTML=gs.map((g,i)=>{
    const snow=/snowball/i.test(g.kind||'');
    return `<div class="glrow${snow?' snow':''}" data-gl="${i}">`
      +`<span class="gn">${esc(g.name)}<span class="gk">${esc(g.kind||'')}</span></span>`
      +`<span class="gd">${esc(fmtSpan(g.a0,g.a1))}</span></div>`;
  }).join('');
  box.querySelectorAll('[data-gl]').forEach(el=>{
    el.onclick=()=>{ const g=glaciationsList()[+el.dataset.gl]; if(g) showGlaciation(g); };
  });
}
function glaciationAt(age){
  return glaciationsList().find(g=>age>=Math.min(g.a0,g.a1)&&age<=Math.max(g.a0,g.a1))||null;
}
function markGlaciationList(){
  const cur=glaciationAt(state.age), gs=glaciationsList();
  document.querySelectorAll('#glList [data-gl]').forEach(el=>
    el.classList.toggle('cur', !!cur && gs[+el.dataset.gl]===cur));
}
/* Climate events: the FIFTH navigable structure, and the one whose contents can
   never be drawn. A hyperthermal or an ocean anoxic event lasts between 200,000
   years and about a million; the keyframes are 5 Myr apart, so no field the app
   could ship would resolve one. The card is the only place they can live, and
   without it the app was silent about the PETM — the single best-documented
   rapid warming in the record — while drawing the world it happened in.

   The Great Oxidation Event carries `offmap`: at 2.46–2.06 Ga it is a billion
   years before this map's oldest frame. It is listed, described, and never
   jumped to; saying "off the edge of this map" beats omitting the largest
   change in the history of Earth's surface. */
function climateEventsList(){
  return ((DATA.eras&&DATA.eras.climateEvents)||[]).slice()
    .sort((a,b)=>a.a1-b.a1);
}
function buildClimateEventList(){
  const box=$('#ceList'); if(!box) return;
  const es=climateEventsList();
  box.innerHTML=es.map((e,i)=>
    `<div class="glrow ce${e.offmap?' offmap':''}" data-ce="${i}">`
    +`<span class="gn">${esc(e.short||e.name)}<span class="gk">${esc(e.kind||'')}</span></span>`
    +`<span class="gd">${esc(e.offmap?'before this map':fmtSpan(e.a0,e.a1))}</span></div>`).join('');
  box.querySelectorAll('[data-ce]').forEach(el=>{
    el.onclick=()=>{ const e=climateEventsList()[+el.dataset.ce]; if(e) showClimateEvent(e); };
  });
}
/* BIOTIC INTERCHANGES — the sixth panel, and it exists for the same reason the
   fifth does: the map cannot show this. A land bridge is a few tens of km of
   ground, and Panama and the Bering Strait are both far under what a 20 km grid
   resolves, so the globe can draw two continents approaching and never draw the
   moment they touch — which is the only moment that matters. */
function interchangeList(){
  return ((DATA.eras&&DATA.eras.interchanges)||[]).slice().sort((a,b)=>a.a1-b.a1);
}
function buildInterchangeList(){
  const box=$('#biList'); if(!box) return;
  box.innerHTML=interchangeList().map((e,i)=>
    `<div class="glrow ce" data-bi="${i}">`
    +`<span class="gn">${esc(e.short||e.name)}<span class="gk">${esc(e.kind||'')}</span></span>`
    +`<span class="gd">${esc(fmtSpan(e.a0,e.a1))}</span></div>`).join('');
  box.querySelectorAll('[data-bi]').forEach(el=>{
    el.onclick=()=>{ const e=interchangeList()[+el.dataset.bi]; if(e) showInterchange(e); };
  });
}
function interchangeAt(age){
  return interchangeList().find(e=>
    age>=Math.min(e.a0,e.a1)-2.5 && age<=Math.max(e.a0,e.a1)+2.5)||null;
}
function markInterchangeList(){
  const cur=interchangeAt(state.age), es=interchangeList();
  document.querySelectorAll('#biList [data-bi]').forEach(el=>
    el.classList.toggle('cur', !!cur && es[+el.dataset.bi]===cur));
}
function showInterchange(e){
  const rows=[['Span',fmtSpan(e.a0,e.a1)],['Kind',e.kind||'Biotic interchange']];
  if(e.peak!=null){
    const A=ages(); let bi=0,bd=1e9;
    A.forEach((v,i)=>{const d=Math.abs(v-e.peak);if(d<bd){bd=d;bi=i;}});
    rows.push(['Connection formed',`${fmtAge(e.peak)} — narrower than this map can draw`]);
  }
  let extra='';
  if(e.driver)extra+=`<div class="ihead">What opened the route</div><p class="desc">${esc(e.driver)}</p>`;
  if(e.result)extra+=`<div class="ihead">Who crossed, and who won</div><p class="desc">${esc(e.result)}</p>`;
  if(e.contested)extra+=`<div class="ihead">Still argued over</div><p class="desc">${esc(e.contested)}</p>`;
  openInfo({name:e.name, tag:(e.kind||'Biotic interchange')+' · '+fmtSpan(e.a0,e.a1),
            rows, desc:e.summary, extra, wide:true,
            art:artFor('interchange',undefined,e.name)});
  if(e.jump_age!=null)jumpTo(e.jump_age);
  markInterchangeList();
}
function climateEventAt(age){
  /* Widened to +/- half a keyframe. An event 200 kyr long sits BETWEEN two
     keyframes far more often than on one, so an exact containment test would
     make the card essentially unreachable by scrubbing — which is the same
     resolution problem that put these on cards in the first place. */
  return climateEventsList().find(e=>!e.offmap &&
    age>=Math.min(e.a0,e.a1)-2.5 && age<=Math.max(e.a0,e.a1)+2.5)||null;
}
function markClimateEventList(){
  const cur=climateEventAt(state.age), es=climateEventsList();
  document.querySelectorAll('#ceList [data-ce]').forEach(el=>
    el.classList.toggle('cur', !!cur && es[+el.dataset.ce]===cur));
}
function showClimateEvent(e){
  const rows=[['Span', e.offmap?'2.46–2.06 Ga — before this map begins'
                               :fmtSpan(e.a0,e.a1)],
              ['Kind', e.kind||'Climate event']];
  if(!e.offmap){
    const A=ages(); let bi=0,bd=1e9;
    A.forEach((v,i)=>{const d=Math.abs(v-(e.peak!=null?e.peak:e.a0));if(d<bd){bd=d;bi=i;}});
    const m=DATA.timeline[bi];
    if(m){
      rows.push(['Nearest keyframe',`${fmtAge(A[bi])} — ${m.gmst.toFixed(1)}°C · ${m.co2} ppm CO₂`]);
      rows.push(['Shorter than',`the 5 Myr between keyframes — this cannot be drawn`]);
    }
  }
  let extra='';
  if(e.cause)extra+=`<div class="ihead">What caused it</div><p class="desc">${esc(e.cause)}</p>`;
  if(e.end)extra+=`<div class="ihead">How it ended</div><p class="desc">${esc(e.end)}</p>`;
  if(e.life)extra+=`<div class="ihead">What it did to life</div><p class="desc">${esc(e.life)}</p>`;
  if(e.contested)extra+=`<div class="ihead">Still argued over</div><p class="desc">${esc(e.contested)}</p>`;
  openInfo({name:e.name, tag:(e.kind||'Climate event')
              +' · '+(e.offmap?'2.46–2.06 Ga':fmtSpan(e.a0,e.a1)),
            rows, desc:e.summary, extra, wide:true,
            art:artFor('climate-event',undefined,e.name)});
  if(!e.offmap&&e.jump_age!=null)jumpTo(e.jump_age);
  markClimateEventList();
}
function showGlaciation(g){
  const rows=[['Span',fmtSpan(g.a0,g.a1)],['Kind',g.kind||'Glaciation']];
  /* The measured ice, not the claim: iceLand/iceSea come from the manifest and
     say how much of this world the app actually draws under ice. */
  const A=ages(); let bi=0,bd=1e9;
  A.forEach((v,i)=>{const d=Math.abs(v-g.peak);if(d<bd){bd=d;bi=i;}});
  const m=DATA.timeline[bi];
  if(m){
    rows.push(['Ice at peak',`${((m.iceLand||0)*100).toFixed(0)}% of land`]);
    rows.push(['Sea ice',`${((m.iceSea||0)*100).toFixed(0)}% of ocean`]);
    rows.push(['World then',`${m.gmst.toFixed(1)}°C · ${m.co2} ppm CO₂`]);
  }
  let extra='';
  if(g.cause)extra+=`<div class="ihead">What caused it</div><p class="desc">${esc(g.cause)}</p>`;
  if(g.end)extra+=`<div class="ihead">How it ended</div><p class="desc">${esc(g.end)}</p>`;
  if(g.life)extra+=`<div class="ihead">What it did to life</div><p class="desc">${esc(g.life)}</p>`;
  if(g.contested)extra+=`<div class="ihead">Still argued over</div><p class="desc">${esc(g.contested)}</p>`;
  openInfo({name:g.name, tag:(g.kind||'Glaciation')+' · '+fmtSpan(g.a0,g.a1),
            rows, desc:g.summary, extra, wide:true,
            art:artFor('ice',undefined,g.name)});
  jumpTo(g.jump_age);
  markGlaciationList();
}
/* One template, three kinds of context. Rebuilt only when the SET of things
   true at this age changes -- scrubbing inside one interval touches no DOM --
   and each card remembers whether it was left open, so opening the interval
   card once keeps it open as you travel through the Jurassic. */
const ctxOpen={};
let ctxKey=null;
function ctxItems(){
  const age=state.age, out=[];
  const iv=intervalAt(age);
  if(iv)out.push({k:'interval',cls:'ctx-interval',
    eyebrow:(iv.rank==='projected'?'Projected interval':'Geological interval'),
    title:iv.name, sub:fmtSpan(iv.a0,iv.a1)+' · '+iv.era,
    body:iv.summary, open:()=>showInterval(iv)});
  const sc=(DATA.eras.supercontinents||[]).find(x=>{
    const lo=Math.min(x.assembly[0],x.assembly[1],x.peak[0],x.peak[1],x.breakup[0],x.breakup[1]);
    const hi=Math.max(x.assembly[0],x.assembly[1],x.peak[0],x.peak[1],x.breakup[0],x.breakup[1]);
    return age>=lo&&age<=hi;});
  if(sc){
    const inPeak=age>=Math.min(sc.peak[0],sc.peak[1])&&age<=Math.max(sc.peak[0],sc.peak[1]);
    const assembling=age>Math.max(sc.peak[0],sc.peak[1]);
    out.push({k:'super',cls:'ctx-super',
      eyebrow:(sc.disputed?'Disputed supercontinent':'Supercontinent'),
      title:sc.name, sub:(inPeak?'Coherent':assembling?'Assembling':'Breaking up')
        +' · '+fmtSpan(sc.peak[0],sc.peak[1]),
      body:sc.summary, open:()=>showSupercontinent(sc)});
  }
  const g=glaciationAt(age);
  if(g)out.push({k:'glacial',cls:'ctx-glacial',eyebrow:g.kind||'Glaciation',
    title:g.name, sub:fmtSpan(g.a0,g.a1), body:g.summary, open:()=>showGlaciation(g)});
  /* A climate event is shorter than the gap between keyframes, so the card is
     the ONLY way it can appear. Marked as such in the sub-line rather than
     letting a reader assume the globe behind it is showing the event. */
  const ce=climateEventAt(age);
  if(ce)out.push({k:'climate',cls:'ctx-climate',eyebrow:ce.kind||'Climate event',
    title:ce.short||ce.name, sub:fmtSpan(ce.a0,ce.a1)+' · shorter than a keyframe',
    body:ce.summary, open:()=>showClimateEvent(ce)});
  return out;
}
function updateContextCards(){
  const box=$('#ctxStack'); if(!box||!DATA.eras)return;
  const items=ctxItems();
  const key=items.map(i=>i.k+':'+i.title).join('|');
  if(key===ctxKey){
    // same set: only the sub-line can change (phase of a supercontinent)
    items.forEach((it,n)=>{const el=box.children[n];
      if(el)el.querySelector('.cs').textContent=it.sub;});
    return;
  }
  ctxKey=key;
  box.innerHTML=items.map(it=>
    `<div class="ctxCard ${it.cls}${ctxOpen[it.k]?' open':''}" data-k="${it.k}">`
    +`<div class="ch"><div class="ceb">${esc(it.eyebrow)}</div>`
    +`<div class="ct">${esc(it.title)}</div><div class="cs">${esc(it.sub)}</div>`
    +`<span class="cv">▾</span></div>`
    +`<div class="cb"><p style="margin:0">${esc(it.body||'')}</p>`
    +`<span class="cmore">Full card →</span></div></div>`).join('');
  [...box.children].forEach((el,n)=>{
    const it=items[n];
    el.querySelector('.ch').onclick=()=>{
      ctxOpen[it.k]=!ctxOpen[it.k]; el.classList.toggle('open',ctxOpen[it.k]);
    };
    el.querySelector('.cmore').onclick=e=>{e.stopPropagation(); it.open();};
  });
  positionContext();
}
/* Sit below whatever the extinction card is doing -- it appears and vanishes on
   its own schedule, and two fixed elements at the same top would overlap. */
function positionContext(){
  const box=$('#ctxStack'); if(!box)return;
  const eb=$('#extinctBox');
  const vis=eb&&!eb.classList.contains('hidden');
  const r=vis?eb.getBoundingClientRect():null;
  box.style.top=(vis&&r.bottom>80?r.bottom+10:($('#controls').getBoundingClientRect().bottom+12))+'px';
}
function markExtinctList(cur){
  document.querySelectorAll('#exList [data-ev]').forEach(el=>
    el.classList.toggle('cur', !!cur && el.dataset.ev===cur.ev.name && (+el.dataset.ph)===cur.i));
}

/* ================= render loop ================= */
/* A JUMP MUST NOT PAY EVERY UPLOAD IN ONE FRAME (perf audit P1/P3, WP-09 F4).
   Binding a cold pair used to create ~15 GPU textures inside one bindTextures
   call -- a 150-260 ms freeze. The per-kind gates below already define what a
   partially-arrived frame looks like (they were built for the network case,
   where kinds trickle in), so a cold jump now uses the SAME contract: the two
   kinds that carry the frame's identity -- elevation and rainfall -- upload
   immediately, and the refinement kinds take the queue, one per frame, front
   of the line. Visually identical to loading the age over the network, minus
   the freeze. */
let _texMakeBudget=2;
/* WHAT IS ON SCREEN, against what the age asks for (APP.surface()). The
   requested age is the one authority (state.age); this is the separate
   account of what the picture currently shows, so a late completion can
   never roll the request back and the readout can say when the picture is
   still on its way. mode: 'full' the requested pair at full detail (other
   kinds may still be refining); 'sheets' the pair's world sheets with the
   height field still arriving; 'still' a resident keyframe within
   STILL_RADIUS of the request, bound as one coherent still (the scrub
   stepping of 2026-07-31, now also for a short jump); 'preview' the
   requested age from the thumbnail atlas; 'stale' nothing better yet, the
   previous binding stays. */
const STILL_RADIUS=2;
const _surface={mode:'stale',req:[-1,-1],shown:[-1,-1],preview:false,refining:false,since:0};
/* THE CORE OF A PAIR (round 2, 2026-09-07): the kinds without which the
   picture is not one world -- elevation, rainfall, lakes, surface process
   and ocean structure of both keyframes, and the interval's displacement
   and plate slots from the younger one. The first round switched from the
   preview to the terrain shader on elevation alone, and the other kinds
   landed behind it over the next second: a new coastline over the previous
   age's lakes, drainage and abyssal fabric, which reads as an unfinished
   frame. Now the preview (or a near still) stays until the core is here,
   and playback WAITS for the next pair's core the way it waits for a late
   sheet. A kind the keyframe lacks (a 404) is not waited on; the small-field
   stack, the motion field and the noise of detail still refine behind. */
function coreKinds(f){
  const out=[['e',f.i],['r',f.i],['w',f.i],['d',f.i],['o',f.i],['p',f.i],['i',f.i]];
  if(f.j!==f.i)out.push(['i',f.j],['e',f.j],['r',f.j],['w',f.j],['d',f.j],['o',f.j],['v',f.i]);
  return out;
}
function coreResident(f){
  for(const [k,i] of coreKinds(f)){
    const key=k+i; if(_bmMissing.has(key))continue;
    const e=TEXCACHE.get(key); if(!(e&&e.bm)&&!_inStack(k,i))return false;
  }
  return true;
}
/* A small map lives on in its age's stack after its own picture has been let go. Waiting for the picture again, which
   nobody had asked for, a step back to an age seen before stood on a still for six seconds (3.45.1). */
function _inStack(k,i){ if(!(k in STK_BANDS))return false; const S=TEXCACHE.get('s'+i); return !!(S&&S.have&&S.have.has(k)); }
let _fieldHolds=0;   // frames playback waited for the next pair's core (the terrain path's _liteHolds)
let _bakesStarted=0; // in-app sheet bakes begun (a shipped site should count none)
const HOLD_MS=3000;  // the longest time waits for a pair's core or a sheet; 1.5 s let a slow machine advance into a still
const MAX_STEP_MYR=1.5; // the most one frame may move time (0.3 of an interval), whatever the speed and the frame's length
/* A core that never completes (a server answering 5xx for one kind, a
   decode that keeps failing) must not leave the preview up for good: after
   CORE_PATIENCE the pair binds progressively, as it did before the round. */
const CORE_PATIENCE=6000;
let _coreWaitKey='',_coreWaitAt=0;
function coreReadyOrTired(f){
  if(coreResident(f)){_coreWaitKey='';return true;}
  const key=f.i+':'+f.j;
  if(key!==_coreWaitKey){_coreWaitKey=key;_coreWaitAt=performance.now();}
  return performance.now()-_coreWaitAt>CORE_PATIENCE;
}
const _bound={eA:-1,eB:-1,rA:-1,rB:-1,p:-1};   // the keyframe each essential sampler holds
function _surfaceSet(mode,f,shown){
  if(mode!==_surface.mode||shown[0]!==_surface.shown[0]||shown[1]!==_surface.shown[1])_surface.since=performance.now();
  _surface.mode=mode; _surface.req[0]=f.i; _surface.req[1]=f.j;
  _surface.shown[0]=shown[0]; _surface.shown[1]=shown[1]; _surface.preview=(mode==='preview');
  let refining=(mode!=='full');
  if(!refining)for(const i of (f.i===f.j?[f.i]:[f.i,f.j]))for(const k of KIND_PRIORITY){
    const key=k+i; if(_bmMissing.has(key))continue;
    const e=TEXCACHE.get(key); if(!(e&&e.bm)&&!_inStack(k,i)){refining=true;break;}}
  _surface.refining=refining;
}
function bindTex(kind,i,essential){
  const key=kind+i;
  const e=TEXCACHE.get(key);
  if(e&&e.t){_cacheTouch(e);_boundAt.set(key,_frameNo);return e.t;}
  if(_BITMAPS&&(!e||!e.bm)){
    // Not decoded yet: start the off-thread decode now (idempotent) and keep
    // the previous binding this frame -- the same contract a slow network has
    // always had. Essential kinds kick immediately; the rest wait their turn
    // in the queue unless there is budget to spare. The pending caps matter
    // during a fast scrub: every age the slider sweeps past kicks its own
    // essentials, and an unbounded backlog is what delays the age the user
    // actually stopped on.
    if((essential&&_bmPending.size<(_scrubbing?3:10))||(!essential&&_texMakeBudget>0&&_bmPending.size<5))ensureBitmap(kind,i);
    if(!essential&&!_upQ.some(q=>q.k===kind&&q.i===i))_upQ.unshift({k:kind,i});
    return null;
  }
  if(!essential&&_texMakeBudget<=0){
    if(!_upQ.some(q=>q.k===kind&&q.i===i))_upQ.unshift({k:kind,i});
    return null;
  }
  _texMakeBudget--;
  const t=getTex(kind,i);
  if(t)_boundAt.set(key,_frameNo);
  return t;
}
function bindTextures(){
  const f=curFrame();
  /* A drag of the slider is drawn from the small pictures (3.33), and asks for
     no fields at all, so the age it stops on has the line to itself. */
  if(_scrubbing&&_mo.pic&&liteMode==='auto'){bindClimate(f);_surfaceSet('sheets',f,[f.i,f.j]);return {i:f.i,j:f.j,t:f.t,preview:true};}
  /* Ask for whatever this age needs, every frame. loadField is a no-op once a
     file has settled or is already in flight, so the steady-state cost is a
     dozen Map lookups -- and putting it here rather than on each of the many
     paths that can change state.age means none of them can be forgotten. */
  if(!frameSettled(f.i)||!frameSettled(f.j)){ensureFrames(state.age);pumpPrefetch();}
  /* SCRUB STEPPING (2026-07-31). While the slider is being dragged the exact
     pair usually is not decoded yet, and the old behaviour -- keep the last
     bound pair -- froze the crust while the climate tint kept sweeping: the
     user saw colours travel through time over a fossilised world. Instead the
     globe now shows the NEAREST RESIDENT elevation keyframe to wherever the
     slider is, stepping through intermediate states as elevation-only decodes
     land behind the drag (they cannot be cancelled, so they are capped and
     lag-tolerant). One coherent WORLD per step: every per-frame field that is
     resident for that keyframe binds with it, and the interval machinery
     (mixf blending, uWarp) stands down -- a stepped world is a still, not an
     interval. On release the exact pair binds and everything resolves. */
  const pairResident=coreReadyOrTired(f);
  if(!pairResident)for(const [k,i] of coreKinds(f))if(!_inStack(k,i))ensureBitmap(k,i,true);      // also while a neighbour stands in: a map let go since was never asked for again (3.45.1)
  /* A pair whose core is not here yet. Within STILL_RADIUS keyframes, a
     resident neighbour is the better stand-in (detailed, and at most 10 Myr
     off); farther, the preview is (exact age, coarse); with no preview
     loaded a scrub still steps through whatever is resident, as it always
     has, and a jump keeps the previous world. */
  const bi=pairResident?-1:nearestResidentE(f.i);
  const near=bi>=0&&Math.min(Math.abs(bi-f.i),Math.abs(bi-f.j))<=STILL_RADIUS;
  const stepping=bi>=0&&(near||(_scrubbing&&!_previewReady));
  if(_scrubbing){
    /* Aim the elevation decodes AHEAD of the drag: a decode takes longer than
       a frame, so one kicked at the slider's position lands behind it. Kicked
       a few keyframes along its direction of travel, it lands on time. */
    const v=f.i-(bindTextures._si===undefined?f.i:bindTextures._si);
    if(v)ensureBitmap('e',Math.max(0,Math.min(DATA.timeline.length-1,f.i+2*Math.sign(v)+3*v)));
  }
  bindTextures._si=f.i;
  const ea=bindTex('e',f.i,true), eb=bindTex('e',f.j,true);
  const ra=bindTex('r',f.i,true), rb=bindTex('r',f.j,true);
  // Outside the Holocene window, the present frame contributes its long-lived
  // lakes only — otherwise the Great Lakes bleed several Myr into the past.
  const P=presentIndex(), swap=youngLakeWeight(state.age)<0.5 && oldLakeTex();
  if(stepping){
    const gT=(k)=>{const e=TEXCACHE.get(k+bi);
      if(!(e&&e.bm))return null;
      const t=getTex(k,bi); if(t)_boundAt.set(k+bi,_frameNo); return t;};
    const es=gT('e');
    if(es){mat.uniforms.elevA.value=es;mat.uniforms.elevB.value=es;_lastBoundE=bi;}
    const rs=gT('r');
    if(rs){mat.uniforms.rainA.value=rs;mat.uniforms.rainB.value=rs;}
    const ws=(swap&&bi===P)?oldLakeTex():gT('w');
    if(ws){mat.uniforms.waterA.value=ws;mat.uniforms.waterB.value=ws;}
    const ds=gT('d');
    if(ds){mat.uniforms.surfA.value=ds;mat.uniforms.surfB.value=ds;}
    const os=gT('o');
    if(os){mat.uniforms.oceanA.value=os;mat.uniforms.oceanB.value=os;}
    mat.uniforms.uWarp.value=0.0;                    // a still, not an interval
    const ps=gT('p'), pr=DATA.platerot&&DATA.platerot.rot[String(DATA.timeline[bi].age)];
    if(ps&&pr){
      mat.uniforms.plateA.value=ps; _bound.p=bi;
      const Q=mat.uniforms.uPlateQ.value;
      for(let k=0;k<Q.length;k++){const q=pr[k]||[0,0,1,0];Q[k].set(q[0],-q[2],q[1],q[3]);}
      mat.uniforms.uMat.value=1.0;
    } else mat.uniforms.uMat.value=0.0;
    const S=stackFill(bi,gT);                       // _t _f _q _x: one texture, a still
    bindStacks(mat.uniforms,S,S);
    mat.uniforms.mixf.value=mat.uniforms.uIceM.value=0.0;
    bindClimate(f);
    if(es){_bound.eA=_bound.eB=bi;} if(rs){_bound.rA=_bound.rB=bi;}
    _surfaceSet('still',f,[bi,bi]);
    return f;
  }
  if(!pairResident){
    // the remaining core kinds, at their essential priority, while the preview stands in
    for(const [k,i] of coreKinds(f))ensureBitmap(k,i,true);
    if(_previewReady){bindClimate(f);_surfaceSet('preview',f,[-1,-1]);return {i:f.i,j:f.j,t:f.t,preview:true};}
    _surfaceSet('stale',f,[_bound.eA,_bound.eB]);
  }
  const wa=(swap&&f.i===P)?oldLakeTex():bindTex('w',f.i);
  const wb=(swap&&f.j===P)?oldLakeTex():bindTex('w',f.j);
  if(ea){mat.uniforms.elevA.value=ea;_bound.eA=f.i;}
  if(eb||ea){mat.uniforms.elevB.value=eb||ea;_bound.eB=eb?f.j:f.i;}
  if(ea)_lastBoundE=f.i;
  if(ra){mat.uniforms.rainA.value=ra;_bound.rA=f.i;}
  if(rb||ra){mat.uniforms.rainB.value=rb||ra;_bound.rB=rb?f.j:f.i;}
  // Lake-depth field, interpolated like elevation so lakes fill and drain smoothly.
  if(wa)mat.uniforms.waterA.value=wa;
  if(wb||wa)mat.uniforms.waterB.value=wb||wa;
  const sa=bindTex('d',f.i), sb=bindTex('d',f.j);
  if(sa)mat.uniforms.surfA.value=sa;
  if(sb||sa)mat.uniforms.surfB.value=sb||sa;
  // Ocean-structure field (crustal age + spreading direction), interpolated
  // like elevation so the abyssal-hill grain drifts and re-orients with the plates.
  const oa=bindTex('o',f.i), ob=bindTex('o',f.j);
  if(oa)mat.uniforms.oceanA.value=oa;
  if(ob||oa)mat.uniforms.oceanB.value=ob||oa;
  /* Displacement, which makes the crust SLIDE between keyframes instead of
     cross-fading. It belongs to the INTERVAL, and is stored on the younger of
     the pair, so only f.i is ever bound. uWarp is the honest gate: the future
     keyframes and the oldest one have no _v, and without it a missing texture
     would read as black -- which decodes to a full-scale displacement to the
     south-west rather than to none. Falls back to the old cross-fade, which is
     exactly what those intervals did before. */
  /* ESSENTIAL, like elevation (coherence fix, 2026-07-31): without _v the
     interval renders as the plain cross-fade H1 replaced, and without _p the
     terrain texture stops riding its plate -- measured 33% / 45% of playback
     frames in that degraded state at 8 fps with these trickled. A late lake
     or surface field is an invisible 0.1-0.4 s; a late motion model is the
     whole look of time passing. */
  const va=(f.i!==f.j)?motionStep(f):null;               // the crust under every point at this moment (3.40)
  if(va)mat.uniforms.dispA.value=va;
  mat.uniforms.uWarp.value=va?1.0:0.0;
  /* Material coordinates. The slot raster and the rotation table must come
     from the SAME keyframe or the texture rides crust it does not belong to,
     so both are taken from f.i and uMat is off unless both are present. */
  /* THE AXIS IS MAPPED INTO THE SHADER'S FRAME (the mountain round, 2026-09).
     platerot.json is written by build_platefield.py in z-up geography,
     (cos lat cos lon, cos lat sin lon, sin lat); the shader's dirFromUv is
     y-up with latitude mirrored, (cos lat cos lon, -sin lat, cos lat sin lon).
     The map between them is the proper rotation (x, y, z) -> (x, -z, y), and a
     rotation about axis a in one frame is a rotation about the mapped axis in
     the other. Passed through unmapped, every keyframe's material coordinate
     was a rotation about the wrong axis, so no two keyframes agreed on where a
     piece of crust was: all crust-keyed texture jumped at every keyframe, by
     up to hundreds of kilometres in deep time -- the mountains' pop-in. */
  const pa=bindTex('p',f.i,true), prot=DATA.platerot&&DATA.platerot.rot[String(DATA.timeline[f.i].age)];
  if(pa&&prot){
    mat.uniforms.plateA.value=pa; _bound.p=f.i;
    const Q=mat.uniforms.uPlateQ.value;
    for(let k=0;k<Q.length;k++){const q=prot[k]||[0,0,1,0];Q[k].set(q[0],-q[2],q[1],q[3]);}
    mat.uniforms.uMat.value=1.0;
  } else mat.uniforms.uMat.value=0.0;
  /* Tectonic state: shortening + fold axis, from the same keyframe as the warp.

     FALL BACK TO THE OTHER KEYFRAME OF THE PAIR. Binding from f.i alone means
     one missing file switches the whole fold fabric off, and that is exactly
     what happened at the PRESENT DAY: age 0 interpolates frames 49 and 50, and
     frame 49 is fut_0005, one of only two keyframes in the series that had no
     _t at all. So uTect was 0, gFold was the zero vector, and every attempt to
     comb a mountain range in iterations 51-53 was steering by a direction that
     did not exist. The files are baked now; this makes the binding robust so a
     single gap can never silence the feature again. The fabric changes slowly,
     so the neighbour is a good answer rather than a fudge. */
  /* The tectonic state, the foreland (the moat in front of a belt), and the
     fold and drainage coordinates (interpolated between the pair like the
     terrain itself) ride the small-field stack: one texture per keyframe of
     the pair, and bindStacks() keeps that fallback per band. */
  const SA=stackFill(f.i,k=>bindTex(k,f.i)), SB=(f.j!==f.i)?stackFill(f.j,k=>bindTex(k,f.j)):SA;
  bindStacks(mat.uniforms,SA,SB);
  // Linear in t: the shader interpolates the height field, so this drives the
  // coastline's position. Easing it would make continents accelerate and stall
  // at every keyframe instead of drifting at a steady rate.
  mat.uniforms.mixf.value=f.t; mat.uniforms.uIceM.value=iceClock(_iceBend,f.i,f.t);
  bindClimate(f);
  if(ea&&eb&&pairResident)_surfaceSet('full',f,[f.i,f.j]);
  return f;
}
/* The climate/appearance uniforms interpolate straight from the timeline
   table, so they track the slider continuously whatever textures are bound --
   which is why a scrub keeps its sweeping seasons even while the crust steps. */
function bindClimate(f,ageOv,dryOv){
  /* ageOv/dryOv exist for the sheet bake, which binds one keyframe at its own
     age with the Messinian drawdown held off (a sheet is blended across ten
     million years; a basin drained for two of them must not fade in and out). */
  const age=(ageOv===undefined)?state.age:ageOv;
  /* The Messinian lasted 5.97-5.33 Ma: 640 kyr, an eighth of one keyframe gap.
     Gate it to a two-frame window around 5 Ma rather than let a 5 Myr keyframe
     imply the Mediterranean spent ten million years as a desert. */
  const dryNow=(DATA.timeline[f.i].age===0&&age<2.5)?2:(DATA.timeline[f.j].age===0&&age>-2.5)?3:0;   // today's dry depressions, Qattara and the Danakil (3.28)
  mat.uniforms.uDry.value=dryNow||((dryOv!==undefined)?dryOv:((age>=4.4&&age<=6.6)?1.0:0.0));
  const A=DATA.timeline[f.i], B=DATA.timeline[f.j], t=f.t;
  const L=(k)=>A[k]+(B[k]-A[k])*t;
  mat.uniforms.uTemp.value=L('temp');
  /* iceT is -30 in an ice-free age and above about -13 when sheets stand on land */
  {const k=Math.min(1,Math.max(0,(L('iceT')+24)/11)); mat.uniforms.uDrown.value.z=k*k*(3-2*k);}
  mat.uniforms.uVeg.value=L('veg');
  /* Grasses: present from the Late Cretaceous, ecologically minor until about
     40 Ma, open grassland through the Oligocene and Miocene, C4 savanna from 8.
     Ramped rather than switched, because that is how it happened. The future
     keeps grass, so negative ages clamp to 1. */
  {const a=Math.max(age,0);
   mat.uniforms.uGrass.value = a<=8 ? 1.0
     : a<=40 ? 1.0-0.45*(a-8)/32.0
     : a<=70 ? 0.55*(1.0-(a-40)/30.0)
     : 0.0;}
  mat.uniforms.uIceT.value=L('iceT');
  mat.uniforms.uIceNow.value=Math.max(0,1-Math.abs(age)/5);
  mat.uniforms.uSeaT.value=L('seaT');
  // Snowball intensity (render.snowball_at): 1 when the era's ice line reaches
  // the equator. Gates the Cryogenian refugia — nothing else in the record does.
  // today's waterline is surveyed (present_coast.py): it wanders a quarter as far as a reconstructed one
  mat.uniforms.uCoast.value.y=COAST_KM*(0.25+0.75*Math.min(1,Math.abs(age)/2));
  mat.uniforms.uSnowball.value=(A.snowball||0)+(((B.snowball||0)-(A.snowball||0))*t);
  mat.uniforms.uSchem.value=state.shade==='schem'?0.92:0;
  /* Sea colour slides from an ancient green ocean toward the modern blue. The
     research places the shift with the mid-Mesozoic rise of coccolithophores
     and the deep-sea carbonate sink, so blue is fully established by ~150 Ma
     and the sea greens going back into the Palaeozoic and Precambrian. Future
     and recent ages are the modern blue. */
  const ag=age;
  mat.uniforms.uSeaTint.value = ag<=150 ? 1.0 : ag>=680 ? 0.12
     : 1.0 - 0.88*Math.pow((ag-150.0)/530.0,1.5);   // the turn comes late: Palaeozoic seas are blue with a green cast, Tonian ones green (3.23)
  mat.uniforms.uEpoch.value.set(age,...epochOf(age));
  /* THE RELIEF THAT WAS MODELLED IS SHADED MORE GENTLY (3.23). Before about
     70 Ma and past +70 Myr the ranges come from relief.py's erosion model on a
     10 km grid, whose finest band is rows of short parallel gullies one texel
     apart; shaded as hard as the surveyed present, they read as a maze. So the
     finest band is mostly handed over to the shader's own erosion relief, the
     big slopes are compressed harder and the shadows lifted, easing in between
     60 and 160 Myr from today. A ?hsC= ?hsF= ?shF= ?ero= in the address wins. */
  {const k=Math.min(1,Math.max(0,(Math.abs(age)-60)/100)),t=k*k*(3-2*k),U=mat.uniforms,
     L2=(n,a,b)=>+(_sq.get(n)??(a+(b-a)*t));
   U.uHsK.value.x=L2('hsC',220,150); U.uHsK.value.y=L2('hsF',0.8,0.25);
   U.uShadeK.value.x=L2('shF',0.3,0.42); U.uEroK.value.x=L2('ero',1,1.7);}
  mat.uniforms.uBounds.value=0;   // boundaries are drawn as lines, not shaded
  mat.uniforms.uMapProj.value=state.view==='map'?1:0;
}
/* WHAT AN AGE GREW IN ITS SHALLOW SEAS (3.23), as [age, strength] knots read
   linearly. Banks: none near the surveyed present, whose real depths already
   draw them, rising into the ages whose shelves are modelled. Reefs: the broad
   history of reef building -- microbial mounds in the Precambrian, the great
   Silurian and Devonian reefs, the gaps after the extinctions at 372, 252, 201
   and 66 Ma, the Triassic, Jurassic and mid-Cretaceous returns. Relative and
   illustrative, not a reef-volume curve. */
const EPOCH_BANK=[[-250,0.5],[-30,0.5],[0,0],[15,0],[60,0.75],[100,1],[250,0.9],[540,1],[650,0.8],[1000,0.75]];
const EPOCH_REEF=[[-250,0.4],[-10,0.5],[0,0.6],[30,0.6],[55,0.25],[66,0.15],[70,0.6],[100,0.85],[145,0.7],[160,0.9],[190,0.35],[200,0.1],[205,0.85],[235,0.5],[245,0],[252,0.1],[258,0.9],[300,0.55],[350,0.2],[368,0.1],[376,1],[420,1],[440,0.45],[470,0.6],[505,0.1],[520,0.4],[545,0.1],[600,0.35],[1000,0.45]];
function knots(t,a){
  if(a<=t[0][0])return t[0][1];
  for(let k=1;k<t.length;k++)if(a<=t[k][0]){const [x0,y0]=t[k-1],[x1,y1]=t[k];return y0+(y1-y0)*(a-x0)/(x1-x0);}
  return t[t.length-1][1];
}
const epochOf=age=>[knots(EPOCH_BANK,age),knots(EPOCH_REEF,age),Math.min(1,Math.max(0,(Math.abs(age)-5)/45))];
/* THE ERA'S AIR (3.23), read by every lit surface through uAir (_air.glsl).
   A warmer world holds more water vapour and sea spray, so its air is a little
   thicker; a snowball's is dry and frozen out, the clearest of the record. The
   Mesoproterozoic and Tonian air is drawn hazier and faintly dun, standing for
   dust off continents with no plants to hold it and for the thin organic haze
   some models allow. That last is illustrative, not a retrieved optical depth
   (MODEL-GAPS). The day side's falloff eases as a close view leans over, where
   a sun fixed to the screen would put the ground ahead in evening, and the
   sea's reflection weakens close in so the sea floor stays readable. */
function airFor(near,lean){
  const f=curFrame(), A=DATA.timeline&&DATA.timeline[f.i], B=DATA.timeline&&DATA.timeline[f.j];
  const a=mat.uniforms.uAir.value;
  if(A&&B){
    const g=A.gmst+(B.gmst-A.gmst)*f.t, sn=mat.uniforms.uSnowball.value;
    const o=Math.min(1,Math.max(0,(state.age-650)/250)), old=o*o*(3-2*o);
    a.x=Math.max(0.45,(1+0.012*(g-14.4)+0.35*old)*(1-0.30*sn));
    a.w=0.6*old*(1-sn);
  }
  a.y=1-0.60*near*lean; a.z=1-0.55*near;
}
/* ===================== WORLD SHEETS (WP-10, plan A) =====================
   A sheet is one keyframe's whole shaded world, rendered once by the terrain
   shader into an equirect render target (FRAG with uMapProj 2). The lite
   material draws the globe and the map from two sheets per frame at a few
   texture reads a pixel, so the terrain shader runs once per KEYFRAME instead
   of once per PIXEL PER FRAME. Sheets are baked in strips across several
   frames so a bake never lands as one hitch, the current pair plus the next
   keyframe in the playback direction are kept warm, and a small pool of
   render targets is recycled. ?sheet=N sets the width (2048..8192; default
   4096, 2048 on low-memory devices), ?lite=1|0 forces the path on or off
   (default auto: on once a screen pixel covers most of a sheet texel), and
   ?bakefull=1 renders a whole sheet in one frame (verification only). */
const _sq=new URLSearchParams(location.search);
const COAST_KM=+(_sq.get('coastkm')??6);   // how far a reconstructed waterline wanders from the field's own
const SHEET_W=(()=>{const v=+_sq.get('sheet');if(v>=256&&v<=8192)return v;
  return (MACHINE.mem<8)?2048:4096;})();
const SHEET_H=SHEET_W/2;
const SHEET_STRIPS=16, SHEET_STRIPS_PER_FRAME=_sq.has('bakefull')?16:4;
let SHEET_KEEP=8;                   // sheets held: the pair, up to four ahead, the neighbours behind, a spare (6 with the 4096 set: 76 MB each)
const SHEET_TEXEL_KM=40030/SHEET_W; // at the equator
let liteMode=_sq.get('lite')==='1'?'on':_sq.get('lite')==='0'?'off':'auto';
const SHEETS=new Map();             // keyframe index -> {rt|null, tex, w, ready, u}
const _rtPool=[]; let _bakeJob=null, _sheetClock=0, _liteOn=false, _liteFrames=0, _liteHolds=0;   // _liteHolds: frames playback waited for a sheet
/* SHIPPED SHEETS. build/bake_sheets.py renders every keyframe's sheet on a
   real GPU and encodes it into web/sheets/ with a manifest; when the manifest
   is present the app decodes those instead of baking, which is what makes
   playback free at any speed and what the ambient build runs on. A shipped
   sheet may be any width; the LOD rule reads the width of the sheets in use.
   ?noshipped=1 ignores the manifest (the bake script itself needs that). */
const SHEET_V='20270102-357';
let SHEET_MANIFEST=null, SHEET_DIR='sheets/';
const _shippedPending=new Set(), _shippedMissing=new Set(), _sheetRetryAt=new Map();
/* LARGE PICTURES, AND WHEN NOT (3.51). A picture of 8192 is 2.5 MB to fetch, 0.2 s to decode and 134 MB until its
   last strip is packed, so one is decoded at a time (_bigTurn). Where the line is too slow for the speed of playback
   the 4096 set is drawn, and at rest the large one comes in beside it (_sheetIn) and takes its place when whole. An
   age whose large picture cannot be had keeps the smaller (_bigOff). */
let SHEET_SMALL=null, _bigMs=0, _lineSeen=false, _bigBusy=false; const _bigWait=[], _bigOff=new Set(), _sheetIn=new Map();
const _isBig=()=>!!(SHEET_MANIFEST&&SHEET_MANIFEST.w>4096);
/* Before the first large picture has been timed: what the page has loaded so far says how fast the line is. From the
   browser's own store nothing counts as loaded, and then the line does not matter. */
function _lineSlow(){ let B=0,t0=1e12,t1=0; for(const r of performance.getEntriesByType('resource'))if(r.transferSize>5e4){B+=r.transferSize;t0=Math.min(t0,r.startTime);t1=Math.max(t1,r.responseEnd);} return B>1.5e6&&B*8/1000/(t1-t0)<40; }
function _bigLate(i){ if(!_lineSeen){_lineSeen=true; if(!_bigMs&&_lineSlow())_bigMs=2000;} if(!_bigMs)return false; if(!state.playing)return _bigMs>900&&!sheetReady(i);      // a jump on a slow line: the smaller one first
  const k=Math.min(4,Math.max(1,Math.ceil(state.speed*2/5))); return _bigMs>700*k*5/Math.max(0.1,state.speed); }
async function _bigTurn(i){ while(_bigBusy)await new Promise(r=>_bigWait.push(r)); if(!_sheetWanted(curFrame()).includes(i)){const r=_bigWait.shift(); if(r)r(); throw {superseded:true};} _bigBusy=true; }
function _bigDone(s){ if(!s.turn)return; s.turn=false; _bigFree(); }
function _bigFree(){ _bigBusy=false; const r=_bigWait.shift(); if(r)r(); }
const _sheetLive=(i,s)=>SHEETS.get(i)===s||_sheetIn.get(i)===s;
function _shippedSheet(i){
  if(_sq.has('noshipped')||!SHEET_MANIFEST||!SHEET_MANIFEST.files||_shippedMissing.has(i))return false;
  const big=_isBig()&&!(SHEET_SMALL&&(_bigOff.has(i)||_bigLate(i))), M=_isBig()&&!big?SHEET_SMALL:SHEET_MANIFEST, dir=M===SHEET_SMALL?'sheets/':SHEET_DIR;
  const file=M.files[String(DATA.timeline[i].age)];
  if(!file){_shippedMissing.add(i);return false;}
  if(_shippedPending.has(i))return true;
  const s0=SHEETS.get(i); if(s0&&s0.src)return true;   // arriving, strip by strip
  /* A shipped sheet whose fetch or strip failed is tried again in a while,
     and until then it is still "on its way": returning false here made
     pumpBakes bake it in the app meanwhile -- four strips of an 8-megapixel
     terrain render a frame, 1.8 s frames in the round-2 playback test. A
     site that ships its sheets never bakes one. */
  if((_sheetRetryAt.get(i)||0)>performance.now())return true;
  _shippedPending.add(i); const t0=performance.now(); let turn=false;
  LOADER.get(((big?SHEET_BIG_BASE:SHEET_BASE)||SHEET_ROOT+dir)+file+'?v='+SHEET_V,25,i)
    .then(async b=>{ if(big){ const dt=performance.now()-t0+350; _bigMs=_bigMs?_bigMs*0.6+dt*0.4:dt; await _bigTurn(i); turn=true; } return b; })
    .then(b=>createImageBitmap(b,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none'}))
    .then(bm=>{
      /* THE STRIP UPLOAD (round 2, 2026-09-07). A 4096 sheet is 32 MB of
         pixels and a mip chain; uploaded whole at its first draw it cost the
         crossing frame ~70 ms (the storm gate: 78 ms against 6 with the
         2048 set). So the texture is allocated empty now and filled in
         sixteen strips over the following frames -- the same way the bakes
         render and the small-field stack fills -- with the mip chain built
         once on the last strip; the sheet reports ready only then, and
         playback waits for it as for any late sheet. The decoded bitmap is
         closed once copied, so a shipped sheet resident costs its texture
         alone (44 MB) instead of texture plus bitmap. */
      const pk=bm.width>4096?_packer():null;
      if(pk){ const gl=renderer.getContext(), h=pk.begin(bm.width,bm.height,Math.min(4,renderer.capabilities.getMaxAnisotropy())); renderer.resetState();
        const t=new THREE.Texture(); t.version=0; const q=renderer.properties.get(t); q.__webglTexture=h; q.__webglInit=true;
        const n={rt:null,tex:t,packed:h,w:bm.width,ready:false,u:++_sheetClock,src:bm,launched:0,done:0,inflight:0,strips:16,turn}; turn=false;
        const old=SHEETS.get(i); if(old&&old.ready){ const o=_sheetIn.get(i); if(o)_sheetFree(o); _sheetIn.set(i,n); } else { _sheetDrop(i); SHEETS.set(i,n); } _shippedPending.delete(i); return; }
      if(turn){turn=false;_bigFree();}
      const t=new THREE.DataTexture(null,bm.width,bm.height,THREE.RGBAFormat,THREE.UnsignedByteType);
      t.flipY=false; t.premultiplyAlpha=false; t.colorSpace=THREE.NoColorSpace;
      t.minFilter=THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=true;
      t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping;
      t.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy()); t.needsUpdate=true;
      renderer.initTexture(t);      // the storage, allocated in this frame; the pixels follow a strip at a time
      t.generateMipmaps=false;      // the last strip turns it back on for one generateMipmap
      _sheetDrop(i); SHEETS.set(i,{rt:null,tex:t,w:bm.width,ready:false,u:++_sheetClock,src:bm,launched:0,done:0,inflight:0,strips:16});
      _shippedPending.delete(i);
    })
    .catch(err=>{_shippedPending.delete(i); if(turn){turn=false;_bigFree();}
      // Missing (404) is for good; a superseded request is nothing; anything
      // else is tried again in a while rather than baked over for ever.
      if(err&&err.superseded)return;
      if(big&&SHEET_SMALL){_bigOff.add(i);return;}
      if(!TectonicLoader.retryable(err))_shippedMissing.add(i);
      else _sheetRetryAt.set(i,performance.now()+3000);});
  return true;
}
/* A card that says it can pack and then cannot: the pictures of 4096 from here on. */
async function _smallSheets(){ try{ const m=await (await fetch('sheets/manifest.json?v='+SHEET_V)).json(); if(m&&m.files){SHEET_MANIFEST=m;SHEET_DIR='sheets/';_shippedMissing.clear();} }catch(e){} }
/* The packer of large pictures (web/bc7.js), made once for a context; null where the card cannot. */
let _pack, _packGl=null;
function _packer(){
  if(!renderer||typeof TectonicPack==='undefined'||_sq.get('big')==='0')return null; const gl=renderer.getContext(); if(gl.isContextLost())return null;
  if(_pack===undefined||_packGl!==gl){ _packGl=gl; _pack=TectonicPack.make(gl); } return _pack&&_pack.ok?_pack:null;
}
function _sheetDrop(i){ const s=SHEETS.get(i); if(!s)return; SHEETS.delete(i); _sheetFree(s); }
function _sheetInDrop(keep){ for(const [i,s] of [..._sheetIn])if(!(keep&&keep.includes(i))){_sheetIn.delete(i);_sheetFree(s);} }
function _sheetFree(s){
  if(s.src&&s.src.close){s.src.close();s.src=null;} _bigDone(s);
  if(s.packed){ const q=renderer.properties.get(s.tex); q.__webglTexture=undefined; renderer.properties.remove(s.tex); if(!renderer.getContext().isContextLost())renderer.getContext().deleteTexture(s.packed); return; }
  if(s.rt)_rtPool.push(s.rt); else if(s.tex){if(s.tex.image&&s.tex.image.close)s.tex.image.close();s.tex.dispose();}
}
/* Strips of one arriving shipped sheet: crop each off the decoded bitmap
   (off the main thread), copy it into the allocated texture. HOW MANY A
   FRAME FOLLOWS THE FRAME: one strip per 16 ms of the last interval, so a
   60 fps loop pays a strip a frame and a 300 ms terrain frame pays eight
   (a few ms more on a frame that long) -- without that, a wide view on a
   slow GPU filled its sheets at three frames a second, five seconds a
   sheet, and stayed on the terrain shader that made the frames slow in
   the first place. Strips complete in any order; the mip chain is built
   with the last copy. */
function pumpSheetStrips(rawMs,urgent){
  /* Strips a frame. Two while the picture has its sheets (a 4096 strip is
     2 MB of texSubImage2D; sixteen land in eight frames): the first rule,
     round(rawMs/16), fed on itself -- a slow frame allowed five strips,
     which kept it slow, 83 ms at 3 Myr/s on the sheet path. Up to eight,
     by the frame's length, while the picture is WAITING for a sheet: the
     terrain path at 350 ms a frame needs the sheet in two frames, and one
     strip a frame there was five seconds of crawl. */
  const per=urgent?Math.max(2,Math.min(8,Math.round((rawMs||16)/16))):2;
  for(const [i,s] of [...SHEETS,..._sheetIn]){
    if(!s.src)continue;
    while(s.inflight<per&&s.launched<s.strips){
      const row=s.launched++, H=s.src.height, y0=Math.floor(row*H/s.strips), y1=Math.floor((row+1)*H/s.strips);
      s.inflight++;
      createImageBitmap(s.src,0,y0,s.src.width,y1-y0,{premultiplyAlpha:'none',colorSpaceConversion:'none'})
        .then(strip=>{
          s.inflight--;
          if(!_sheetLive(i,s)||renderer.getContext().isContextLost()){strip.close();return;}          // dropped while the strip was cut; or the card is away, and its return empties them all
          const last=(s.done===s.strips-1);
          if(s.packed){ const pk=_packer(), ok=pk&&pk.strip(s.packed,strip,y0); renderer.resetState(); strip.close(); if(!ok){ SHEET_MANIFEST=null; _sheetInDrop(); if(SHEETS.get(i)===s)_sheetDrop(i); _smallSheets(); return; }
            s.done++; if(last){s.src.close();s.src=null;_bigDone(s);s.ready=true;s.u=++_sheetClock; if(_sheetIn.get(i)===s){_sheetIn.delete(i);_sheetDrop(i);SHEETS.set(i,s);}} return; }
          s.tex.generateMipmaps=last;
          const gl=renderer.getContext(); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE);
          renderer.copyTextureToTexture(_stkPos.set(0,y0),{image:strip},s.tex);
          strip.close(); s.done++;
          if(last){s.src.close();s.src=null;s.ready=true;s.u=++_sheetClock;}
        })
        .catch(()=>{s.inflight--;if(_sheetIn.get(i)===s){_sheetIn.delete(i);_sheetFree(s);_bigOff.add(i);} else if(SHEETS.get(i)===s){_sheetDrop(i);_sheetRetryAt.set(i,performance.now()+3000);}});
    }
    return;   // one sheet at a time
  }
}
/* A slot for keyframe i's sheet, evicting the least recently used one that is
   not in `want` when the pool is full. Returns null if nothing can be freed. */
function _sheetSlot(i,want){
  let s=SHEETS.get(i); if(s)return s;
  if(SHEETS.size>=SHEET_KEEP){
    let vi=-1,vu=1e18;
    for(const [k,v] of SHEETS)if(!want.includes(k)&&v.u<vu){vu=v.u;vi=k;}
    if(vi<0)return null;
    _sheetDrop(vi);
  }
  const rt=_sheetRT();
  s={rt:rt,tex:rt.texture,w:SHEET_W,ready:false,u:++_sheetClock}; SHEETS.set(i,s); return s;
}
function _sheetRT(){
  if(_rtPool.length)return _rtPool.pop();
  const rt=new THREE.WebGLRenderTarget(SHEET_W,SHEET_H,{depthBuffer:false,stencilBuffer:false});
  const t=rt.texture;
  t.minFilter=THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter;
  t.generateMipmaps=false; t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping;
  t.colorSpace=THREE.NoColorSpace;
  t.anisotropy=Math.min(4,renderer.capabilities.getMaxAnisotropy());
  return rt;
}
function sheetReady(i){const s=SHEETS.get(i);return !!(s&&s.ready);}
/* Every field kind of keyframe i decoded (or known absent) -- the bake binds
   the keyframe as a still and must not wait on a texture mid-strip. */
function _sheetKindsResident(i){
  let ok=true;
  for(const [k] of FIELD_KINDS){
    const key=k+i, e=TEXCACHE.get(key);
    /* A kind the timeline DECLARES absent (timeline[i].no -- the oldest keyframe has
       no _v) is settled too: ensureBitmap returns at once for it without marking it
       missing, so waiting on it here stalled the bake of 1000 Ma for its full
       timeout, and bake_sheets.py for its whole deadline after that (2026-09-25). */
    if(!(e&&e.bm)&&!_bmMissing.has(key)&&!fieldAbsent(i,k)&&!_inStack(k,i)){ok=false;ensureBitmap(k,i,true);}
  }
  return ok;
}
/* Bind keyframe i into the terrain material as a still: both taps of every
   pair read the same keyframe, mixf 0, no warp, climate at the keyframe's own
   age. The same contract the scrub-stepping branch of bindTextures uses. */
function bindStill(i){
  const u=mat.uniforms;
  const T=(k)=>{const e=TEXCACHE.get(k+i);if(!(e&&e.bm))return null;
    const t=getTex(k,i);if(t)_boundAt.set(k+i,_frameNo);return t;};
  const es=T('e'); if(es){u.elevA.value=es;u.elevB.value=es;}
  const rs=T('r'); if(rs){u.rainA.value=rs;u.rainB.value=rs;}
  const ws=T('w'); if(ws){u.waterA.value=ws;u.waterB.value=ws;}
  const ds=T('d'); if(ds){u.surfA.value=ds;u.surfB.value=ds;}
  const os=T('o'); if(os){u.oceanA.value=os;u.oceanB.value=os;}
  u.uWarp.value=0.0;
  const ps=T('p'), pr=DATA.platerot&&DATA.platerot.rot[String(DATA.timeline[i].age)];
  if(ps&&pr){u.plateA.value=ps;_bound.p=i;const Q=u.uPlateQ.value;
    for(let k=0;k<Q.length;k++){const q=pr[k]||[0,0,1,0];Q[k].set(q[0],-q[2],q[1],q[3]);}
    u.uMat.value=1.0;} else u.uMat.value=0.0;
  const S=stackFill(i,T); bindStacks(u,S,S,DATA.timeline[i].age);      // _t _f _q _x: one texture, a still
  u.mixf.value=u.uIceM.value=0.0;
  bindClimate({i:i,j:i,t:0},DATA.timeline[i].age,0.0);
}
/* Render the next few strips of the current bake job. Binds the job's
   keyframe into the terrain material, draws the map quad into the sheet's
   render target with the scissor on a band of rows, and leaves the material
   for bindTextures() to rebind for the live frame -- which is why this runs
   BEFORE bindTextures in loop(). Mipmaps are generated on the last strip only. */
function _bakeStrips(){
  const j=_bakeJob, rt=j.rt, u=mat.uniforms;
  bindStill(j.i);
  u.uMapProj.value=2.0; u.uTime.value=777.0; u.uSchem.value=0.0; u.uDisp.value=0.0;
  const vis=[globe.visible,atmo.visible,starfield.visible,clouds.visible,mapMesh.visible,mapClouds.visible];
  globe.visible=false;atmo.visible=false;starfield.visible=false;clouds.visible=false;mapClouds.visible=false;mapMesh.visible=true;
  const prevMat=mapMesh.material; mapMesh.material=mat;
  orthoCam.left=-0.5;orthoCam.right=0.5;orthoCam.top=0.5;orthoCam.bottom=-0.5;orthoCam.updateProjectionMatrix();
  mapMesh.scale.set(1,1,1);mapMesh.position.set(0,0,0);
  const prevRT=renderer.getRenderTarget();
  orthoCam.layers.enableAll();
  const n=Math.min(SHEET_STRIPS_PER_FRAME,SHEET_STRIPS-j.row);
  for(let k=0;k<n;k++){
    const y0=Math.floor(j.row*SHEET_H/SHEET_STRIPS), y1=Math.floor((j.row+1)*SHEET_H/SHEET_STRIPS);
    rt.scissorTest=true; rt.scissor.set(0,y0,SHEET_W,y1-y0); rt.viewport.set(0,0,SHEET_W,SHEET_H);
    rt.texture.generateMipmaps=(j.row===SHEET_STRIPS-1);
    renderer.setRenderTarget(rt); renderer.render(scene,orthoCam);
    j.row++;
  }
  renderer.setRenderTarget(prevRT);
  rt.scissorTest=false;
  mapMesh.material=prevMat;
  [globe.visible,atmo.visible,starfield.visible,clouds.visible,mapMesh.visible,mapClouds.visible]=vis;
  u.uMapProj.value=state.view==='map'?1:0;
  if(j.row>=SHEET_STRIPS){const s=SHEETS.get(j.i);s.ready=true;s.u=++_sheetClock;_bakeJob=null;}
}
/* THE WORLD FROM FINISHED GROUND (3.45). A sheet used to be the terrain shader run once over a flat picture: no cut valleys,
   none of the real ground or sea floor that a close view has, so the globe changed its face when the tiles came. Now every
   tile of the first level is made for the keyframe as for a view, and they are laid side by side; the globe before loading
   and after is the same one, and loading only sharpens it. For build/bake_sheets.py, with the page's own loop stopped. */
let _joinMat=null;
async function sheetFromGround(i){
  if(_pyr.warm===undefined)pyrWarm(); if(!_sheetKindsResident(i))return {pending:true}; if(!_pyr.warm||_groundTex===null||_floorTex===null||!_iceTex||!_sandTex)return {pending:true,warm:_pyr.warm,ground:!!_groundTex,floor:!!_floorTex,ice:!!_iceTex,sand:!!_sandTex};
  if(!_stack&&!_stackInit())return {error:'no stack'}; if(_stack.cap<pyrLattice(1).length)return {error:'the stack holds '+_stack.cap+' tiles and a planet is '+pyrLattice(1).length}; const T=TectonicCarve, age=DATA.timeline[i].age, old=SHEETS.get(i); if(old&&!old.rt)_sheetDrop(i); const s=SHEETS.get(i)||_sheetSlot(i,[i]); if(!s)return {error:'no slot'};
  _pyr.sheet=true; _refOld(); for(const r of _refs)_refFree(r); _refs.length=0; const R=_refNew({k:i,age,key:'sheet'+i}), want=pyrLattice(1).slice(), st=_pyr.stamp=(_pyr.stamp||0)+1; for(const t of want)t.nd=st; _pyr.want=want;
  const t0=performance.now(); for(;;){
    bindStill(i); _finePump(); _pyrHarvest(16); _pyr.px=2.2e6; _pyr.finer=true; _pyr.mark=_pyr.clock+1; _pyrWork(want,performance.now()); await new Promise(r=>setTimeout(r,0));
    if(!want.some(q=>{const t=_pyr.tiles.get(q.id);return !t||!t.img||t.plain;}))break; if(performance.now()-t0>18e5){_pyr.sheet=false;return {error:'ground never finished',left:_pyr.left};} }
  if(!_joinMat)_joinMat=new THREE.ShaderMaterial({glslVersion:THREE.GLSL3,depthTest:false,depthWrite:false,uniforms:{tiles:{value:null},r:{value:new THREE.Vector4()},q:{value:new THREE.Vector4()},d:{value:new THREE.Vector2()}},
    vertexShader:'uniform vec4 r;out vec2 v;void main(){v=uv;gl_Position=vec4((r.xy+uv*r.zw)*2.0-1.0,0.0,1.0);}',
    fragmentShader:'precision highp float;precision highp sampler2DArray;uniform sampler2DArray tiles;uniform vec4 q;uniform vec2 d;in vec2 v;out vec4 o;void main(){vec2 p=q.x+v*(1.0-2.0*q.x),e=d*0.25;float l=q.z;o=0.25*(textureLod(tiles,vec3(p+e,q.y),l)+textureLod(tiles,vec3(p-e,q.y),l)+textureLod(tiles,vec3(p+vec2(e.x,-e.y),q.y),l)+textureLod(tiles,vec3(p+vec2(-e.x,e.y),q.y),l));}'});
  const u=_joinMat.uniforms, rt=s.rt, prev=renderer.getRenderTarget(), ac=renderer.autoClear; u.tiles.value=_stack.tex; renderer.autoClear=false; rt.texture.generateMipmaps=false;
  want.forEach((q,n)=>{ const t=_pyr.tiles.get(q.id), nc=T.cols(1,t.r), nr=T.rows(1), px=T.CORE*nc/SHEET_W, py=T.CORE*nr/SHEET_H;      // tile cells under a pixel of the sheet, each way
    u.r.value.set(t.c/nc,t.r/nr,1/nc,1/nr); u.q.value.set(T.PAD/T.N,t.img-1,Math.max(0,Math.log2(Math.max(px,py))-1),0); u.d.value.set(px/T.N,py/T.N); rt.texture.generateMipmaps=n===want.length-1; _flat(_joinMat,rt,0,0,SHEET_W,SHEET_H); });
  u.tiles.value=null; renderer.setRenderTarget(prev); renderer.autoClear=ac; _refFree(R); _pyr.ref=null; _pyr.tiles=new Map(); _pyr.sheet=false; s.ready=true; s.u=++_sheetClock; return {ready:true,i,ms:Math.round(performance.now()-t0),tiles:want.length};
}
function _sheetWanted(f){
  const n=DATA.timeline.length, w=[f.i,f.j];
  /* Playback: LOOK AHEAD BY SPEED (2026-09-03). One keyframe ahead was
     0.28 s of slack at 18 Myr/s, less than a sheet's fetch, decode and
     mipmapped upload on an M1, so playback zoomed out kept dropping to the
     terrain shader at crossings. Want about two seconds of sheets ahead:
     two keyframes at 3 Myr/s, four at 10. Paused: both neighbours, so a
     scrub either way lands warm. */
  if(state.playing){
    const k=Math.min(4,Math.max(1,Math.ceil(state.speed*2/5)));
    for(let a=1;a<=k;a++)w.push(state.dir<0?f.i-a:f.j+a);
    if(_mo.next>=0&&Math.abs(_mo.next-f.i)<8)w.push(_mo.next);      // and the age the close ground is being made for (3.45.1)
  }else{w.push(f.i-1,f.j+1);}
  return [...new Set(w.filter(i=>i>=0&&i<n))];
}
function pumpBakes(f,rawMs){
  if(liteMode==='off'||!DATA.timeline||!renderer)return;
  /* Waiting for a sheet: the pair's own is not ready, or playback reaches
     the next keyframe within a second and its sheet is not ready either. */
  let urgent=!(sheetReady(f.i)&&sheetReady(f.j));
  if(!urgent&&state.playing){
    const nx=state.dir<0?f.i-1:f.j+1, A=ages();
    if(nx>=0&&nx<A.length&&!sheetReady(nx)){
      const edge=state.dir<0?A[f.i]:A[f.j];
      urgent=Math.abs(state.age-edge)/Math.max(0.1,state.speed)<1.0;
    }
  }
  pumpSheetStrips(rawMs,urgent);
  if(_bakeJob){_bakeStrips();return;}
  if(_scrubbing&&_mo.pic)return;                      // a drag passes these by
  const want=_sheetWanted(f); if(_sheetIn.size)_sheetInDrop(want);
  /* Shipped sheets used to accumulate for every keyframe visited -- 11 MB of
     GPU texture each, 2.7 GB for one pass of the timeline -- because only the
     bake slots were bounded. Hold SHEET_KEEP of either kind, dropping the
     least recently drawn that playback does not want next. */
  while(SHEETS.size>SHEET_KEEP){
    let vi=-1,vu=1e18;
    for(const [k,v] of SHEETS)if(!want.includes(k)&&v.u<vu){vu=v.u;vi=k;}
    if(vi<0)break;
    _sheetDrop(vi);
  }
  for(const i of want){
    if(sheetReady(i)){ if(!state.playing&&SHEET_SMALL&&_isBig()&&(i===f.i||i===f.j)&&!_sheetIn.size&&!_bigOff.has(i)&&!SHEETS.get(i).rt&&SHEETS.get(i).w<=4096)_shippedSheet(i); continue; }
    if(_shippedSheet(i))continue;       // a shipped sheet is on its way
    if(!_sheetKindsResident(i))continue;
    const s=_sheetSlot(i,want); if(!s)return;   // everything held is wanted; next frame
    _bakeJob={i:i,rt:s.rt,row:0}; _bakesStarted++; _bakeStrips(); return;
  }
}
/* Kilometres per screen pixel at the view centre, the LOD measure. */
function footprintKm(){
  const H=(renderer.domElement.height||innerHeight)||1;
  if(state.view==='map'){const dw=((mapView&&mapView.dw)||innerWidth)*renderer.getPixelRatio();return 40030/dw;}
  return 2*(state.zoom-1)*Math.tan(19*DEG)*6371/H;
}
/* Draw from sheets this frame? Auto switches on once a screen pixel covers
   about half a sheet texel (a 2x magnification the eye forgives at wide zoom,
   where the live path is spending its detail on aliasing anyway) and back off
   with hysteresis, so the threshold never flaps. A scrub keeps the live path:
   its stepping binds one keyframe as a still and the sheets would not match. */
function useLite(f){
  if(liteMode==='off')return false;
  /* Close in, and wherever the timeline is moving: the pictures, with the ground
     pyramid over them or the detail carried from the last one (3.32, 3.33). */
  if(liteMode==='auto'&&(pyrHere()||timeMoving()))return !!_mo.pic;
  if(_scrubbing||liteMode==='auto'&&state.quality==='full')return false;
  if(!(sheetReady(f.i)&&sheetReady(f.j)))return liteMode==='auto'&&f.preview&&!!_mo.pic;
  if(liteMode==='on')return true;
  const texel=40030/Math.min(SHEETS.get(f.i).w,SHEETS.get(f.j).w);
  const r=footprintKm()/texel;
  /* EAGER ON A SLOW GPU (round 2, 2026-09-07). Once the governor has had to
     step the render scale down -- or the quality is pinned below Full --
     the sheets engage from a quarter of a texel per pixel instead of half:
     a pre-shaded sheet magnified up to four times is sharper than the live
     shader at half resolution, and a tenth of its cost, which is what makes
     wide-zoom playback smooth on the M1's 5K display. At full scale the
     old half-texel rule stands. */
  const eager=(state.quality==='auto'&&_autoScale!=='full')||state.quality==='balanced'||state.quality==='perf';
  const on=eager?0.25:0.45, off=on*0.78;
  _liteOn = _liteOn ? r>off : r>on;
  return _liteOn;
}
/* ================= THE GROUND CACHE (the Atlas port, 2026-09-07) =========
   Paused with the weather moving, the only thing that changes between one
   frame and the next is the cloud layer -- and the terrain shader was being
   run over every pixel of the planet 24 times a second to redraw a ground
   that had not moved. Measured on the M1 (build/verify old_timing_orb): a
   2560x1440 terrain frame is ~350 ms, so weather at 24 a second was weather
   at three. Section 5 of the port brief proposes exactly this: keep the
   fully rendered ground at the SAME visual resolution and composite the
   clouds over it while it remains valid.

   The ground is everything but the cloud shells and the map cloud plane
   (those live on CLOUD_LAYER). It is rendered into one render target of the
   canvas's own size the first time the cache is used or whenever anything
   that draws it changes -- groundSig() lists it all: the age and the camera,
   the view, the path (terrain or sheets), every sampler the terrain material
   holds and every uniform bound with them, the overlays, the quality, the
   viewport -- and then re-rendered in STRIPS, one sixteenth of the image per
   weather frame with the scissor on, so the sea-surface sheen (uTime, the
   one animated ground term) keeps moving at about 1.5 sweeps a second while
   no single frame pays for the whole planet. Each weather frame is then one
   blit of the cached image and the cloud passes. Nothing is drawn at a
   lower resolution, and with the clouds off or anything else in motion the
   cache stands down and the frame is rendered exactly as before, which is
   what keeps the cloud-off picture bit-identical (verify_diff.py, the
   terrain-preservation check).

   Bounded: a target larger than GROUND_MAX_BYTES (a 5K canvas at pixel
   ratio 2 is 59 MB and fits; multisampling is taken only where four samples
   still fit) means no cache and direct rendering. ?groundcache=0 disables
   it; APP.ground() reports it; the perf HUD shows it. */
const CLOUD_LAYER=1;
const GROUND_ON=_sq.get('groundcache')!=='0';
const GROUND_STRIPS=16, GROUND_MAX_BYTES=96*1048576;
/* SHARPEN AT REST (3.23). A wide view is drawn from the pair's sheets, whose
   texel is 9.8 km, and on a dense screen a pixel is 3 to 8: the middle zooms
   were a picture magnified, soft beside the close ones. The live shader has the
   detail and costs too much to run while anything moves. So once the view has
   been still for REFINE_MS the cached ground is redrawn by the live shader, one
   strip of thirty-two a frame, over the sheet picture it was baked from; the
   colours are the same, so all that shows is the detail arriving. When the last
   strip is in the ground costs nothing until something moves. It applies while a
   pixel covers less than REFINE_TEXELS of a sheet texel (wider than that the
   sheet already holds all a pixel can show). ?refine=0 turns it off. */
const REFINE_ON=_sq.get('refine')!=='0', REFINE_MS=450, REFINE_STRIPS=32, REFINE_TEXELS=1.25;
let _refineBusy=false;
function refineWanted(){
  if(!REFINE_ON||!GROUND_ON||pyrWanted()||globe.material!==liteMat||_surface.mode!=='full')return false;
  if(state.playing||dragging||_scrubbing||_bakeJob!==null||liteMode==='on')return false;
  if(performance.now()-(loop._sigAt||0)<REFINE_MS)return false;
  const f=curFrame(), a=SHEETS.get(f.i), b=SHEETS.get(f.j);
  return !!a&&!!b&&footprintKm()*Math.min(a.w,b.w)/40030<REFINE_TEXELS;
}
let _ground=null;   // {rt,w,h,samples,sig,row,full,strips,at}
const _groundQuadCam=new THREE.OrthographicCamera(-1,1,1,-1,0,1);
let _groundQuad=null;
/* What the ground IS, whatever the camera does: the tile below lives as long
   as this does, the ground cache as long as this and the camera hold still. */
function contentSig(){return groundKey()+'|w'+(globe.material===liteMat?_pyr.n:0);}
function groundKey(){
  const u=mat.uniforms, L=liteMat.uniforms;
  const tex=[u.elevA,u.elevB,u.rainA,u.rainB,u.waterA,u.waterB,u.surfA,u.surfB,u.oceanA,u.oceanB,
             u.dispA,u.plateA,u.stkA,u.stkB,u.uAtlas,L.sheetA,L.sheetB].map(x=>x.value?x.value.id:-1).join(',');
  return [state.age,state.shade,tex,_picKey(),
          u.uWarp.value,u.uMat.value,u.uTect.value,u.uFore.value,u.uFoldOn.value,u.uDrainOn.value,
          u.uStkSel.value.x,u.uStkSel.value.y,u.uStkSel.value.z,u.uStkSel.value.w,u.uStkSelB.value.x,u.uStkSelB.value.y,u.uStkMem.value,u.uStkRock.value.x,u.uStkRock.value.y,
          u.mixf.value,u.uDisp.value,u.uAtlasOn.value,u.uTemp.value,u.uVeg.value,u.uIceT.value,u.uSeaT.value,
          u.uSnowball.value,u.uSeaTint.value,u.uDry.value,u.uGrass.value,u.uSchem.value,u.uDetail.value,u.uEpoch.value.x].join('|');
}
function groundSig(){
  const u=mat.uniforms;
  return [contentSig(),state.rot,state.tilt,state.zoom,state.gtilt,state.head,state.view,state.mapLon,
          renderer.getPixelRatio(),innerWidth,innerHeight,globe.material===liteMat?'L':'T',
          lastOverlayFrame,state.layers.boundaries,state.layers.vectors,state.layers.hotspots,state.selPlate,
          u.uAir.value.x,u.uAir.value.y,u.uAir.value.z,u.uAir.value.w].join('|');
}
function _groundTarget(W,H){
  if(_ground&&_ground.w===W&&_ground.h===H)return _ground;
  if(_ground){_ground.rt.dispose();_ground=null;}
  if(W*H*4>GROUND_MAX_BYTES)return null;
  const samples=(renderer.capabilities.isWebGL2&&W*H*4*5<=GROUND_MAX_BYTES)?4:0;
  const rt=new THREE.WebGLRenderTarget(W,H,{depthBuffer:true,stencilBuffer:false,samples:samples});
  rt.texture.minFilter=THREE.NearestFilter; rt.texture.magFilter=THREE.NearestFilter;
  rt.texture.generateMipmaps=false; rt.texture.colorSpace=THREE.NoColorSpace;
  if(!_groundQuad){
    _groundQuad=new THREE.Mesh(new THREE.PlaneGeometry(2,2),new THREE.ShaderMaterial({depthTest:false,depthWrite:false,
      uniforms:{tex:{value:null}},
      vertexShader:'varying vec2 vUv;void main(){vUv=uv;gl_Position=vec4(position.xy,0.0,1.0);}',
      fragmentShader:'precision highp float;uniform sampler2D tex;varying vec2 vUv;void main(){gl_FragColor=texture2D(tex,vUv);}'}));
    _groundQuad.frustumCulled=false;
  }
  _ground={rt,w:W,h:H,samples,sig:'',row:0,fine:0,full:0,strips:0,at:0};
  return _ground;
}
/* ================= THE GROUND PYRAMID (3.32) =================
   Close ground is kept as finished pictures, one to a tile, on the carving's
   own lattice: level 1 tiles are 1,250 km across, each level after it half
   that. A tile is cut by running water in a worker (carve.js), drawn once by
   the terrain shader, and stays in the graphics card's memory. Nothing about
   it depends on the camera, so a drag or a zoom throws nothing away.

   What the globe shows close in is the WINDOW: a flat picture of the ground in
   view, seen from straight above its middle, laid from the world sheets with
   every finished tile over them, coarse under fine. The sheet material reads it
   whether the view is moving or still, so the picture never changes hands. A
   finished tile fades in over a third of a second, and the window is laid again
   when the view nears its edge or the zoom outgrows it, which takes a few
   milliseconds, since it only copies.

   Tiles are cut and drawn while the globe moves, coarse ones first and nearest
   the middle of the view first, with as much drawing in each frame as the
   frame rate allows. ?tile=0 goes back to the live shader at every rest, ?carve=0
   leaves out the running water. */
const TILE_ON=_sq.get('tile')!=='0'&&_sq.get('sheets')!=='0';
const CARVE_ON=_sq.get('carve')!=='0'&&typeof TectonicCarve!=='undefined'&&typeof Worker!=='undefined', CARVE_V='20270102-357';   // bump it with carve.js
const _cores=MACHINE.cores; let _bigGpu=MACHINE.mem>=8&&_cores>=8;
let _workers=Math.max(1,Math.min(30,_cores<=4?_cores-1:_cores-2));
const PYR_FAR=12;                                       // km a pixel: wider than this the sheets hold all it can show
const PYR_FADE=360; let PYR_CAP,PYR_PARS,PYR_LAG,PYR_PER,PYR_DEEP,PYR_IDLE;
/* What a strong card and a modest one are asked for: tiles held, parents' ground kept, how late the card may run, pixels a cell. */
function _pyrTune(){ const top=_bigGpu&&MACHINE.top; PYR_CAP=top?1600:_bigGpu?1050:300; PYR_PARS=_bigGpu?400:120; PYR_LAG=_bigGpu?45:30; PYR_PER=top?1.06:_bigGpu?1.3:1.8; PYR_DEEP=_bigGpu?90:24; PYR_IDLE=_bigGpu?90:30; }
_pyrTune();
/* WHERE CUTTING IS SLOW (3.42.1). A browser can be told to run without its compiler, by an employer's policy or a lockdown
   mode: WebAssembly is then missing altogether, and a tile takes a worker ten seconds in place of a tenth of one. The
   ground used to wait for that, so a view filled in over minutes, a square here and there. There every tile is drawn at
   once without its cut valleys, with everything else a tile has, and while the view rests half the workers cut on and the
   valleys fade in. The same if cutting turns out that slow for any other reason. ?slow=1 shows it. */
const SLOW_WHY=_sq.has('slow')?'asked':typeof WebAssembly==='undefined'?'no WebAssembly':'';
/* THE VALLEYS CUT BY THE GRAPHICS CARD (3.49). Such a browser still has WebGPU as a rule, and web/carvegpu.js is the whole of
   carve.c as WebGPU compute: the same valleys, some milliseconds a tile. It takes the place of the workers and looks like one
   of them to the page. Until it stands the ground is drawn uncut as above; when it is ready the view is cut and fades over.
   No WebGPU, or its device lost three times, and the slow way stays. ?gpucut=1 uses it anywhere, ?gpucut=0 never. */
const _cg={want:_sq.get('gpucut')==='1'||!!SLOW_WHY&&_sq.get('gpucut')!=='0',G:null,tries:0,why:'',n:0};
async function _cgInit(){
  if(!_cg.want||_cg.G||_cg.tries>=3)return; _cg.tries++;
  try{
    if(!navigator.gpu||typeof TectonicCarveGPU==='undefined')throw new Error('no WebGPU'); const a=await navigator.gpu.requestAdapter({powerPreference:'high-performance'}); if(!a)throw new Error('no adapter');
    const d=await a.requestDevice(), t0=performance.now(), G=await TectonicCarveGPU.make(d); _cg.ms=Math.round(performance.now()-t0); _cg.G=G; _cg.why='';
    d.lost.then(()=>{ if(_cg.G===G){_cgOff('device lost');setTimeout(_cgInit,3000);} });
    _cg.was=_cg.was||_workers; for(const w of _pyr.pool)if(!w.load)w.terminate(); _pyr.pool.length=0; _workers=1; _pyr.pool.push(_pyrWorker()); _pyr.slow=false; _pyr.dirty=true; _cgProf();
  }catch(e){ const none=/^no /.test(e.message); _cg.why=e.message; console.info('ground is not cut on the card:',e.message); if(!none)setTimeout(_cgInit,3000); }
}
function _cgProf(){ for(let l=1;l<=6;l++)delete _prof['cut'+l]; }                       // the times of the one way say nothing about the other
/* Back to the workers. Their count of falls begins anew: it was the card that fell. */
function _cgOff(why){ _cg.G=null; _cg.why=why; for(const w of [..._pyr.pool])if(w.gpu)w.onerror({message:why}); _pyr.fell=0; _pyr.slow=!!SLOW_WHY; _workersSet(_cg.was); _cgProf(); _pyr.dirty=true; }
/* What stands in for a worker: two tiles in hand, so that the card has the next one when it is done with one. A tile that failed
   is asked for again; three in a row, and the workers take over. */
let _armFell=0;                                          // the outlets' own worker fell this often; after three, no outlets (3.57)
function _cgWorker(G){
  // Even with GPU carving, keep the outlet pass off the page (3.57).
  let worker;
  function finish(m,ms){
    const data={id:m.id,ms,slab:m.slab,par:m.level<TectonicCarve.LEVELS};
    if(!m.lines){w.onmessage({data});return;}
    const fall=e=>{_armFell++; w.onerror(e);};           // counted apart: tiles without an arm go on succeeding in between (3.57)
    try{ if(!worker){worker=new Worker('carve.js?v='+CARVE_V); worker.onmessage=w.onmessage; worker.onerror=fall;}
      worker.postMessage({...m,...data,gpu:true},[m.slab]); }catch(e){fall(e);}
  }
  const q=[], w={load:0,gpu:true,postMessage:m=>{q.push(m);go();},terminate:()=>{q.length=0;if(worker)worker.terminate();}}; let busy=0, end=0, bad=0;
  const go=()=>{ while(busy<2&&q.length&&!w.gone){ const m=q.shift(), t0=performance.now(); busy++; G.carve(m.level,m.row,m.col,m.slab,m.par).then(()=>{ busy--; if(w.gone)return; bad=0; const now=performance.now(), ms=now-Math.max(t0,end); end=now; _cg.n++; finish(m,ms); go(); },e=>{ busy--; if(w.gone)return; if(++bad>2){_cg.tries=3;_cgOff(String(e&&e.message||e));return;} const t=_pyr.jobs.get(m.id); _pyr.jobs.delete(m.id); w.load--; _pyr.flight=Math.max(0,_pyr.flight-1); _slabBack(m.slab); if(t){t.state=0;t.wk=null;_pyr.dirty=true;} go(); }); } };
  return w;
}
const _pyr={pass:0,slow:!!SLOW_WHY,tiles:new Map(),n:0,busy:false,clock:0,failed:false,px:6e5,last:0,seen:null,want:[],
            jobs:new Map(),jobN:0,pool:[],flight:0,reads:[],pbos:[],dirty:false,laid:0,cut:0,drawn:0,t0:0,ms:0,ref:null,left:0};
const _tv=new THREE.Vector3(), _to=new THREE.Vector3();
/* Is the ground pyramid the picture for this view? */
function pyrHere(){
  return TILE_ON&&typeof TectonicCarve!=='undefined'&&liteMode==='auto'&&state.view==='globe'&&
    state.shade!=='schem'&&renderer.capabilities.isWebGL2&&footprintKm()<PYR_FAR;
}
/* Is every map that a tile of this pair is drawn from here, or known not to exist? */
const PAIR_WAIT=2500;
function pairWhole(f){
  for(const i of f.i===f.j?[f.i]:[f.i,f.j])for(const k in STK_BANDS){ if(_bmMissing.has(k+i)||fieldAbsent(i,k))continue; const S=TEXCACHE.get('s'+i); if(!S||!S.have.has(k))return false; }
  if(f.i===f.j)return true;                               // between two ages the drift before and after counts too
  const n=DATA.timeline.length; return [f.i-1,f.i+1].every((k,a)=>k<0||k>n-2||_mv.have[a]>0||['v','e'].some(q=>_bmMissing.has(q+k)||fieldAbsent(k,q)));
}
function pyrWanted(){return pyrHere()&&!timeMoving();}
/* What the ground is, whatever the camera does. */
function pyrKey(){
  const u=mat.uniforms;
  const tex=[u.elevA,u.elevB,u.rainA,u.rainB,u.waterA,u.waterB,u.surfA,u.surfB,u.oceanA,u.oceanB,
             u.dispA,u.plateA,u.stkA,u.stkB,u.uAtlas].map(x=>x.value?x.value.id:-1).join(',');
  return [state.age,state.shade,tex,(_groundTex?1:0)+(_iceBend?2:0)+(_floorTex?4:0),_mv.have[0]+2*_mv.have[1],
          u.uWarp.value,u.uMat.value,u.uTect.value,u.uFore.value,u.uFoldOn.value,u.uDrainOn.value,
          u.uStkSel.value.x,u.uStkSel.value.y,u.uStkSel.value.z,u.uStkSel.value.w,u.uStkSelB.value.x,u.uStkSelB.value.y,u.uStkMem.value,u.uStkRock.value.x,u.uStkRock.value.y,
          u.mixf.value,u.uAtlasOn.value,u.uTemp.value,u.uVeg.value,u.uIceT.value,u.uSeaT.value,
          u.uSnowball.value,u.uSeaTint.value,u.uDry.value,u.uGrass.value,u.uDetail.value,u.uEpoch.value.x].join('|');
}
/* The part of the planet on screen: the middle C, two directions E and N across
   it, the points a 9 x 9 grid of rays meets, and the box round them in (E, N). */
function pyrView(){
  if(!cam)return null;
  const at=(x,y,o)=>{
    _to.setFromMatrixPosition(cam.matrixWorld); _tv.set(x,y,0.5).unproject(cam).sub(_to).normalize();
    const b=_to.dot(_tv), q=b*b-_to.lengthSq()+1, miss=q<0;
    _tv.multiplyScalar(-b-(miss?0:Math.sqrt(q))).add(_to); globe.worldToLocal(_tv).normalize(); o.set(_tv.x,_tv.y,_tv.z); return !miss;
  };
  const C=new THREE.Vector3(); if(!at(0,0,C))return null;
  const E=new THREE.Vector3(0,1,0); if(Math.abs(C.y)>0.999)E.set(1,0,0);
  E.cross(C).normalize(); const N=new THREE.Vector3().crossVectors(C,E);
  const v={C,E,N,pts:[],x0:0,x1:0,y0:0,y1:0,px:footprintKm(),P:globe.worldToLocal(new THREE.Vector3().setFromMatrixPosition(cam.matrixWorld))};
  for(let i=-4;i<=4;i++)for(let j=-4;j<=4;j++){
    const p=new THREE.Vector3(), hit=at(i/4,j/4,p), x=p.dot(E), y=p.dot(N); if(p.dot(C)<0.05)continue;
    if(hit)v.pts.push(p); v.x0=Math.min(v.x0,x); v.x1=Math.max(v.x1,x); v.y0=Math.min(v.y0,y); v.y1=Math.max(v.y1,y);
  }
  return v;
}
/* Every tile of a level with its middle and its reach, worked out once. */
const _lattice=[];
/* A tile's place on the sphere. To level 5 all of a level's are made at once; the levels after it have 330,000 and 1.3 million,
   so those are made as they are asked for (3.45.1). */
function _latMake(L,r,c,R,nc){
  const la=((r+0.5)/R-0.5)*Math.PI, cl=Math.cos(la), ce=Math.cos(Math.max(0,Math.abs(la)-Math.PI/R/2)), lo=(c+0.5)/nc*2*Math.PI;
  return {L,r,c,id:L+'_'+r+'_'+c,x:-cl*Math.cos(lo),y:Math.sin(la),z:cl*Math.sin(lo),rad:1.15*Math.min(1,Math.hypot(ce*Math.PI/nc,Math.PI/R/2))};
}
function pyrLattice(L){
  if(_lattice[L])return _lattice[L];
  const T=TectonicCarve, out=[], R=T.rows(L);
  out.at=[]; out.nc=[]; let n=0; for(let r=0;r<R;r++){ out.at.push(n); const nc=T.cols(L,r); out.nc.push(nc); n+=nc; if(L<5)for(let c=0;c<nc;c++)out.push(_latMake(L,r,c,R,nc)); }
  if(L>4)out.lazy=new Map();
  return _lattice[L]=out;
}
function latAt(L,r,c){
  const l=pyrLattice(L), i=l.at[r]+c; if(!l.lazy)return l[i]; let t=l.lazy.get(i); if(!t)l.lazy.set(i,t=_latMake(L,r,c,l.at.length,l.nc[r])); return t;
}
/* The tiles of a level that touch a box round C, grown by g of its size, nearest the middle first. */
function pyrIn(L,v,b,g){
  const mx=(b.x1-b.x0)*g, my=(b.y1-b.y0)*g, out=[], C=v.C,E=v.E,N=v.N, lat=pyrLattice(L), R=lat.at.length, TAU=2*Math.PI;
  const far=Math.hypot(Math.max(Math.abs(b.x0-mx),Math.abs(b.x1+mx)),Math.max(Math.abs(b.y0-my),Math.abs(b.y1+my)))+(L<6?0.12/L:0.16/(1<<(L-1))), ang=far>=0.99?2:Math.asin(far), ph=Math.asin(Math.max(-1,Math.min(1,C.y))), la=ph/Math.PI+0.5;      // only the rows that can touch it (3.41)
  const r0=Math.max(0,Math.min(R-1,Math.floor((la-ang/Math.PI)*R))), r1=Math.min(R,Math.ceil((la+ang/Math.PI)*R)+1), lo=Math.atan2(C.z,-C.x)/TAU+1, hw=ang+Math.abs(ph)>1.5?1:Math.asin(Math.min(1,Math.sin(ang)/Math.cos(ph)))/TAU;      // and only the columns (3.45.1)
  for(let r=r0;r<r1;r++){ const nc=lat.nc[r], all=hw*2*nc+3>=nc, c0=all?0:Math.floor((lo-hw)*nc)-1, c1=all?nc:Math.ceil((lo+hw)*nc)+2;
   for(let c=c0;c<c1;c++){
    const t=latAt(L,r,c%nc); if(t.x*C.x+t.y*C.y+t.z*C.z<0.02)continue;
    const x=t.x*E.x+t.y*E.y+t.z*E.z, y=t.x*N.x+t.y*N.y+t.z*N.z;
    if(x+t.rad<b.x0-mx||x-t.rad>b.x1+mx||y+t.rad<b.y0-my||y-t.rad>b.y1+my)continue;
    out.push([x*x+y*y,t]);
  } }
  return out.sort((a,b)=>a[0]-b[0]).map(q=>q[1]);
}
/* The finest level the picture can show. Its cells are about as wide as a pixel. Level 5 has no carving of its own: it
   is the terrain shader at 300 m a pixel over its parent's ground (3.41; till then a level 4 tile was drawn twice as
   large there, which did not fit a stack of equal pages). */
const PYR_TOP=6, PYR_CUT=6, ZOOM_IN=1.05;     // the nearest the camera goes: 1.05 is about 320 km up (3.46). Levels 5 and 6 are carved like the rest, and wait for the close pieces
/* A LEVEL COMES WITH THE ZOOM (3.50). The next finer level used to be wanted from one step of the wheel to the next, and faded in by
   the clock: for a moment the view was soft, then it sharpened on its own. Its tiles are wanted a fifth of a zoom sooner now, and how much
   of them shows follows the size of a pixel over that stretch (pyrLevelW). In and out are the same picture, and nothing moves at rest. */
const PYR_EASE=_sq.get('ease')==='0'?1:1.2;
function pyrFine(px){return 1+Math.log2(4.886*PYR_EASE/(PYR_PER*px))-1e-6;}
function pyrTop(){return _closeTex?PYR_TOP:_lean||_closeTex===undefined?5:4;}
function pyrLevel(px){return Math.max(1,Math.min(pyrTop(),Math.ceil(pyrFine(px))));}
function pyrLevelW(px,L){ return L<2||PYR_EASE===1?1:_sm(0,Math.log2(PYR_EASE),pyrFine(px)-L+1); }
/* THE STACK (3.41). Every finished tile is a page of one array texture, taken once at the start and used again and
   again. A texture of its own for each, made and thrown away by the hundred, was half of the freezes of a second in a
   zoom; and a stack can be drawn in one call however many tiles there are. */
/* No card, no planet: say so, where the page would otherwise stand still at 0% or turn white. */
var _goneShown=false; function cardGone(t){ const l=$('#load'); if(!l)return; _goneShown=true; l.classList.remove('done'); const a=l.querySelector('.ring'), b=l.querySelector('.lt'), c=l.querySelector('.lp'); if(a)a.style.display='none'; if(b)b.textContent='No graphics card'; if(c)c.textContent=t; }
let _stack=null;
function _stackInit(){
  if(_stack)return _stack; const gl=renderer.getContext(), n=TectonicCarve.N; if(gl.isContextLost())return null;      // not now is not never: asked for while the card was away, the stack was given up and close ground stayed away until a reload (3.47)
  const st=renderer.state; let cap=Math.min(PYR_CAP,gl.getParameter(gl.MAX_ARRAY_TEXTURE_LAYERS)), h=null;
  for(let i=0;i<20&&gl.getError();i++);
  for(;cap>=60;cap>>=1){ h=gl.createTexture(); st.activeTexture(gl.TEXTURE0); st.bindTexture(gl.TEXTURE_2D_ARRAY,h); gl.texStorage3D(gl.TEXTURE_2D_ARRAY,5,gl.RGBA8,n,n,cap); if(!gl.getError())break; st.unbindTexture(); gl.deleteTexture(h); h=null; }
  if(!h){_pyr.failed=_pyr.noRoom=true;return null;}
  const P=(k,v)=>gl.texParameteri(gl.TEXTURE_2D_ARRAY,k,v); P(gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR); P(gl.TEXTURE_MAG_FILTER,gl.LINEAR); P(gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE); P(gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
  const an=gl.getExtension('EXT_texture_filter_anisotropic'); if(an)P(an.TEXTURE_MAX_ANISOTROPY_EXT,_bigGpu?4:1);
  const tex=new THREE.DataArrayTexture(null,n,n,cap); tex.version=0; const q=renderer.properties.get(tex); q.__webglTexture=h; q.__webglInit=true;
  const free=[]; for(let i=cap;i>0;i--)free.push(i);
  return _stack={tex,h,cap,free,fb:[]};
}
/* A free page; when there is none, of the tiles nobody is looking at: first those of the ages gone by, the finest first,
   then the ones the view has left behind, and last of all what an older age still shows. */
function _page(){ if(!_stack)return 0; if(!_stack.free.length)_pageFree(32); return _stack.free.pop()||0; }
function _pageFree(n){
  const c=[], seen=_pyr.drawnAt||0, st=_pyr.stamp;
  const A=_pyr.ref, C=_pyr.view&&_pyr.view.C, top=A&&A.stay&&C?_refs.find(r=>r.id===A.stay):null, near=t=>{const q=_latOf(t);return q.x*C.x+q.y*C.y+q.z*C.z;};      // of the ground that stays, the farthest from the view goes first (3.56)
  _refs.forEach((r,i)=>{ for(const t of r.tiles.values())c.push([(r===top?2e9+near(t)*100:t.seen>=seen?1e9+i*10:i)+(PYR_TOP-t.L)*0.1+(t.seen>=seen?0:(PYR_TOP-t.L)*10),t,r]); });
  for(const t of _pyr.tiles.values())if(t.img&&!t.deep){ const q=_latOf(t); if(q.nd!==st&&q.sp!==st)c.push([1e3+t.used*1e-3,t,null]); }
  c.sort((a,b)=>a[0]-b[0]); for(const [,t,r] of c.slice(0,n)){ _pyrDrop(t); if(r){if(r===top&&near(t)>=_pyr.edge)_stayEnd();r.tiles.delete(t.id);r.n++;} else{ t.a=0;t.k=null; if(t.state===3){_pxDrop(t);_parDrop(t);_pyr.tiles.delete(t.id);} } }
  if(c.length)_pyr.dirty=true;
}
const _latOf=t=>latAt(t.L,t.r,t.c);
function _ghostDrop(t){ if(t.gh){_stack.free.push(t.gh.img); t.gh=null;} }
function _pyrDrop(t){ _ghostDrop(t); if(t.img){_stack.free.push(t.img); t.img=0;} }
function _refFree(r){ for(const t of r.tiles.values()){_pyrDrop(t);_pxDrop(t);_parDrop(t);} r.tiles.clear(); if(r.low)_lows.push(r.low); if(r.T)_mv.pool.push(r.T.rt); if(r.fwd)_mv.pool.push(r.fwd); r.low=r.T=r.fwd=null; }
/* Everything goes: the graphics card has lost it. */
function pyrLost(){
  _pyr.flight=Math.max(0,_pyr.flight-_pyr.reads.length);      // those will never come back, and counted for good they stopped the cutting (3.44)
  _refs.length=0; _pyr.ref=null; _pyr.tiles=new Map(); _pyr.jobs.clear(); for(const q of _pyr.reads)if(q.g.wg&&!q.g.dead){q.g.dead=true;if(q.g.got)_wgDone(q.g);} _wg.pend=_wg.prog=null; _pyr.reads.length=0; _pyr.pbos.length=0; _pyrQ.length=0; _stack=null; _lows.length=0; _mv.pool.length=0; _gs.scene=_gs.rt=_gs.now.low=_air2.rt=null; _gs.nowKey=''; _gs.g=[]; _gs.key=''; _gs.any=false; _pyr.dirty=true;
  for(const e of SLOTS.values())if(e.tex)e.tex.needsUpdate=true; for(const m of MINIS.values())m.tex=null;
}
/* How long each stage takes, for APP.pyramid().prof: [times, mean ms, longest ms]. */
const _prof={}; function _pt(k,ms){const p=_prof[k]||(_prof[k]=[0,0,0]); p[0]++; p[1]+=(ms-p[1])/Math.min(p[0],60); if(ms>p[2])p[2]=ms;}
/* Buffers that go round (3.41): the parcels between the page and the workers, and the parents' ground. */
const _slabs=[], _pars=[], _pxs=[];
/* A parcel is 3.4 MB. A tile that was cut kept its whole parcel until it was drawn, and every parcel ever made was kept
   for the next: when drawing fell behind the cutting there were 340 of them, more than a gigabyte, for as long as the page
   was open. Now the tile keeps the 1.2 MB it will be drawn from, the parcel goes straight back, and both stores have a
   limit (3.42.1). */
/* How many parcels are out at once: three a worker, but thirty workers with ninety between them had 300 MB on the move, and the
   browser stopped the page for a quarter of a second every second or two to look through it. The card draws a hundred tiles a
   second, the workers cut three hundred, so a few more than there are workers is enough (3.42.1). */
const _afloat=()=>_cg.G?24:Math.min(3*_workers,Math.max(24,MACHINE.top?2*_workers:_workers+10));      // on a strong machine the workers stood idle between parcels (3.45)
function _slabBack(b){ if(_slabs.length<_afloat())_slabs.push(b); }
function _pxDrop(t){ if(t.px&&t.px!==_flatPx&&_pxs.length<48)_pxs.push(t.px); t.px=null; }
function _parDrop(t){ if(t.par){ if(_pars.length<48)_pars.push(t.par); t.par=null; } }
/* HOW MANY WORKERS PAY (3.41.1). A report of eight cores or fewer may be a browser's cap, so the cores are counted by
   work: one worker does a fixed sum alone, then twelve do it at once, each timing itself. Twelve that are each as fast as
   the one stand on twelve cores; on two cores they take six times as long. Slow cores count for their share. */
const POOL_TRY=12; let _poolN=null;
function _poolCount(){
  if(_cg.G||SLOW_WHY)return;
  _poolN={one:0,got:[]}; while(_pyr.pool.length<POOL_TRY)_pyr.pool.push(_pyrWorker()); _pyr.pool[0].postMessage({probe:1});
}
function _poolProbe(ms){
  const p=_poolN; if(!p.one){ p.one=ms; if(ms<8){_workersSet(_workers);return;} for(const w of _pyr.pool.slice(0,POOL_TRY))w.postMessage({probe:1}); return; }      // a clock too coarse to tell
  p.got.push(p.one/ms); if(p.got.length===POOL_TRY){ p.cores=+p.got.reduce((a,b)=>a+Math.min(1,b),0).toFixed(1); _workersSet(Math.max(_workers,Math.round(p.cores)-1)); }
}
function _workersSet(n){ if(_cg.G){_cg.was=n;return;} _workers=n; for(let i=_pyr.pool.length-1;i>=0&&_pyr.pool.length>n;i--)if(!_pyr.pool[i].load){_pyr.pool[i].terminate();_pyr.pool.splice(i,1);} }
/* The field's optional outlet lines (3.57). Keep the decoded alpha for
   drainage, including the parent tiles. A fork must never divert the trunk. */
async function riverArms(blob,age){
  const b=await blob.arrayBuffer(), v=new DataView(b);
  if(b.byteLength<12||v.getUint32(0)!==0x52494646||v.getUint32(8)!==0x57454250||v.getUint32(4,true)!==b.byteLength-8)return;
  let arms;
  for(let i=12;i<b.byteLength;){
    if(i+8>b.byteLength)return;
    const n=v.getUint32(i+4,true), end=i+8+n;
    if(end+(n&1)>b.byteLength)return;
    if(v.getUint32(i)===0x41524d53){ // ARMS
      if(arms||!n||n>131072)return;
      arms=[];
      let j=i+8, points=0;
      const word=()=>{ j+=2; return v.getInt16(j-2,true); };
      while(j<end){
        if(j+8>end)return;
        const rank=word(), count=word();
        let x=word(), y=word();
        if(count<2||j+4*count>end||rank<0||rank>3||(points+=count)>16384||arms.length>=512)return;
        if(x<0||x>2048||y<0||y>=1024)return;
        const line=new Float32Array(2*count);
        let l=Infinity, r=-Infinity, top=Infinity, bottom=-Infinity;
        for(let k=0;k<count;k++){
          const dx=word()/1024, dy=word()/1024;
          // Only the first pair is relative to a cell. Steps may cross the date line (3.57).
          if(!k&&(dx<0||dx>=1||dy<0||dy>=1))return;
          x+=dx; y+=dy;
          if(y<0.5||y>=1023.5||(!k&&x>2048))return;
          if(k&&(Math.abs(x-line[0])>1024||Math.abs(dy)>.5||Math.abs(dx)*Math.max(.03,Math.sin(y*Math.PI/1024))>.5))return;
          line[2*k]=x; line[2*k+1]=y;
          l=Math.min(l,x); r=Math.max(r,x); top=Math.min(top,y); bottom=Math.max(bottom,y);
        }
        // Include both possible fork offsets and the bank in the bounds (3.57).
        const m=25/19.54, pad=m/Math.max(.03,Math.sin(Math.PI*Math.min(top,1024-bottom)/1024));
        const row=Math.floor((1-line[1]/1024)*TectonicCarve.rows(4)), col=Math.floor(line[0]%2048/2048*TectonicCarve.cols(4,row));
        const owner={L:4,r:row,c:col,id:[4,row,col].join('_')};
        arms.push({line,owner,id:age+'_'+arms.length,hw:[.30,.46,.77,1.2][rank],x:(l+r)/2,y:(top+bottom)/2,w:(r-l)/2+pad,h:(bottom-top)/2+m});
      }
    }
    i=end+(n&1);
  }
  return arms;
}
/* Only the tile containing the fork chooses its join. Wait as for
   a parent, and retain even a rejection if that tile is evicted (3.57). */
function tileArms(u,t,win){
  if(t.L<4||_armFell>2||Math.min(u.mixf.value,1-u.mixf.value)>=.48)return;
  const src=(u.mixf.value<0.5?u.surfA:u.surfB).value;
  if(!src||!src.arms)return;
  const T=TectonicCarve, x=(win.u+win.du/2)*2048, y=(1-win.v-win.dv/2)*1024;
  const joins=_pyr.ref.joins||(_pyr.ref.joins=new Map());
  let lines;
  for(const a of src.arms){
    if(Math.abs(y-a.y)>a.h+512*win.dv)continue;
    const dx=x-a.x;
    if(Math.abs(dx-2048*Math.round(dx/2048))>a.w+1024*win.du)continue;
    let path=joins.has(a.id)?joins.get(a.id):a;
    if(!path)continue;
    if(path.owner){
      const owner=path.owner;
      if(t.L<owner.L)continue;
      if(t.L===owner.L){
        if(t.id!==owner.id)continue;
      }else{
        const o=_pyrTile(owner);
        if(o.sea||o.state===3){joins.set(a.id,null);continue;}
        return o;
      }
    }else if(T.cellKm(t.L)>path.hw||t.L===4)continue;
    (lines||(lines=[])).push(path);
  }
  return lines;
}
function _pyrWorker(){
  const w=_cg.G?_cgWorker(_cg.G):new Worker('carve.js?v='+CARVE_V); w.load=0;
  w.onmessage=e=>{ if(e.data.probe){_poolProbe(e.data.ms);return;} w.load--; _pyr.flight--; _pyr.fell=0; const q=e.data, t=_pyr.jobs.get(q.id), B=TectonicCarve.SLAB, NN=TectonicCarve.N**2; _pyr.jobs.delete(q.id); if(!t){_slabBack(q.slab);return;} _pt('cut'+t.L,q.ms); if(!_pyr.slow&&!w.gpu&&!_cg.G&&_prof.cut1&&_prof.cut1[0]>=6&&_prof.cut1[1]>1500)_pyr.slow=true; _pt('wait',performance.now()-t.sent-q.ms);
    if(q.joins)for(const [id,path] of q.joins)t.joins.set(id,path);
    _parDrop(t); if(q.par){ t.par=_pars.pop()||new Uint8Array(NN*5); t.par.set(new Uint8Array(q.slab,B.par,NN*5)); }
    _pxDrop(t); if(t.img&&!t.deep&&!t.plain&&!t.re)_slabBack(q.slab); else{ t.px=_pxs.pop()||new Uint8Array(NN*12); t.px.set(new Uint8Array(q.slab,B.px,NN*12)); _slabBack(q.slab); } t.state=3; _pyr.cut++; };
  /* One that falls over is replaced and its tiles are asked for again; only four in a row without a tile between them
     mean that carving does not work here (3.48). Until then the first fall ended it for good. */
  w.onerror=e=>{ console.warn('carve worker',e&&e.message); if(w.gone)return; w.gone=true; w.terminate(); const i=_pyr.pool.indexOf(w); if(i>=0)_pyr.pool.splice(i,1);
    for(const [id,t] of [..._pyr.jobs])if(t.wk===w){ _pyr.jobs.delete(id); t.state=0; t.wk=null; _pyr.dirty=true; } _pyr.flight=Math.max(0,_pyr.flight-w.load);
    _pyr.fell=(_pyr.fell||0)+1; if(_pyr.fell>=4)_pyr.failed=true; };
  return w;
}
/* ---- a tile's inputs, read back without waiting for the graphics card ---- */
let _carveRT=null;
function _carveDraw(win,w,h,km,k){
  if(!_carveRT||_carveRT.width!==w||_carveRT.height!==h){
    if(_carveRT)_carveRT.dispose();
    _carveRT=new THREE.WebGLRenderTarget(w,h,{type:THREE.FloatType,minFilter:THREE.NearestFilter,magFilter:THREE.NearestFilter,depthBuffer:false,stencilBuffer:false});
  }
  const u=mat.uniforms; u.uCarveKm.value=km; u.uCarveIn.value=k; drawWindow(_carveRT,win,null,false); u.uCarveIn.value=0;
}
/* The same at once, for the checks: 8 floats a cell in two planes. */
function carveInputs(win,w,h,km){
  const out=new Float32Array(w*h*8);
  for(const k of [1,2]){ _carveDraw(win,w,h,km,k); renderer.readRenderTargetPixels(_carveRT,0,0,w,h,out.subarray((k-1)*w*h*4,k*w*h*4)); }
  return out;
}
/* SEVERAL AT ONCE (3.38). The card takes about a millisecond for a pass of the
   terrain shader however small the picture, because each pass waits for the one
   before it: twelve pieces drawn in one pass cost 1.3 ms where twelve passes
   cost 11. So a frame's work is gathered here and drawn together at its end, in
   three passes over one picture of 4 by 4 cells: what the real ground needs to
   know, the ground laid from it, then the tiles themselves with the inputs of
   the next ones to be cut beside them. */
const READ_N=8, _stage=[]; const BATCH=16, _bq={draw:[],read:[],cells:0,full:false};
let _flatPx=null,_bRT=null,_bGr=null,_bOut=null,_winScene=null,_winMesh=null,_cellMat=null; const _bSlot=[], _bCam=new THREE.OrthographicCamera(-1,1,1,-1,-10,10);
/* One window of the ground through the terrain shader, into a part of the batch's picture. */
function _winCell(win,x,y,s){
  if(!_winScene){_winScene=new THREE.Scene();_winMesh=new THREE.Mesh(new THREE.PlaneGeometry(1,1),mat);_winMesh.frustumCulled=false;_winMesh.position.z=0;_winScene.add(_winMesh);}
  _bCam.left=win.u-0.5;_bCam.right=win.u+win.du-0.5;_bCam.bottom=win.v-0.5;_bCam.top=win.v+win.dv-0.5;_bCam.updateProjectionMatrix();
  _bRT.viewport.set(x,y,s,s); _bRT.scissorTest=true; _bRT.scissor.set(x,y,s,s); renderer.setRenderTarget(_bRT);
  for(const k of [-1,0,1])if(win.u<k+1&&win.u+win.du>k){_winMesh.position.x=k;renderer.render(_winScene,_bCam);}      // the window may cross the date line
}
function _bClear(rt){ rt.scissorTest=false; rt.viewport.set(0,0,rt.width,rt.height); renderer.setRenderTarget(rt); renderer.clear(); }
/* READING WITHOUT WAITING (3.49). The ground is drawn on the card and its heights read back for the valleys to be cut, and in
   Chrome up to 160 getBufferSubData() stands still for everything the card has in hand, though the answer has long been here:
   5 to 20 ms a read in playback, 30 with the card full, and the long freezes (README 5.46). WebGPU hands the same bytes over
   with no wait. So where that wait is measured and the browser has WebGPU, the tiles' numbers are packed as bytes into a corner
   of this page's own canvas just before the frame is drawn over it, copied from there, and mapped when they come, some
   100 ms on. The first parcel is read both ways and compared; one wrong bit, a lost device or a canvas too small, and the
   plain way is taken. ?gpuread=0 never, ?gpuread=1 at once. */
const _wg={on:false,off:_sq.get('gpuread')==='0'||!navigator.gpu,asked:false,sure:false,d:null,tx:null,tw:0,th:0,pool:[],pend:null,gl:null,prog:null,waits:[],n:0,bad:0};
function _wgWaited(ms){
  if(_wg.off||_wg.asked)return; const W=_wg.waits; W.push(ms); if(W.filter(x=>x>20).length>1){_wgInit();return;} if(W.length<24)return; const m=W.sort((a,b)=>a-b)[12]; W.length=0; if(m>2.5)_wgInit();      // two long ones are enough: with the card full the other 22 took half a minute to come
}
async function _wgInit(){
  if(_wg.off||_wg.asked)return; _wg.asked=true;
  try{
    const gl=renderer.getContext(), at=gl.getContextAttributes(); if(!at||!at.premultipliedAlpha||!at.alpha||(gl.drawingBufferColorSpace||'srgb')!=='srgb')throw new Error('canvas');
    const a=await navigator.gpu.requestAdapter(); if(!a)throw new Error('no adapter'); const d=await a.requestDevice(); _wg.d=d; _wg.on=true;
    d.lost.then(()=>_wgStop('device lost'));
  }catch(e){ _wgStop(e.message); }
}
function _wgStop(why){ if(!_wg.off)console.info('ground is read the plain way:',why); _wg.on=false; _wg.off=true; _wg.d=null; _wg.tx=null; _wg.pool.length=0; }
/* How many tiles the corner holds: each is four times as wide as it is high. */
function _wgRoom(){ const gl=renderer.getContext(), n=TectonicCarve.N; return Math.min(3,Math.floor(gl.drawingBufferWidth/(4*n)))*Math.min(5,Math.floor(gl.drawingBufferHeight/n)); }
function _wgProg(gl){
  if(_wg.gl===gl&&_wg.prog)return; const sh=(t,x)=>{const o=gl.createShader(t);gl.shaderSource(o,x);gl.compileShader(o);return o;}, p=gl.createProgram();
  gl.attachShader(p,sh(gl.VERTEX_SHADER,`#version 300 es
void main(){ gl_Position=vec4(gl_VertexID==1?3.0:-1.0,gl_VertexID==2?3.0:-1.0,0.0,1.0); }`));
  gl.attachShader(p,sh(gl.FRAGMENT_SHADER,`#version 300 es
precision highp float; precision highp int; precision highp sampler2D;
uniform sampler2D tile; uniform ivec2 org,from; out vec4 o;
void main(){ ivec2 q=ivec2(gl_FragCoord.xy)-org; uint b=floatBitsToUint(texelFetch(tile,from+ivec2(q.x>>2,q.y),0)[q.x&3]);
  o=vec4(float(b&255u),float((b>>8)&255u),float((b>>16)&255u),float(b>>24))/255.0; }`));
  gl.linkProgram(p); if(!gl.getProgramParameter(p,gl.LINK_STATUS))throw new Error('packing shader');
  _wg.gl=gl; _wg.prog=p; _wg.vao=gl.createVertexArray(); _wg.u={tile:gl.getUniformLocation(p,'tile'),org:gl.getUniformLocation(p,'org'),from:gl.getUniformLocation(p,'from')};
}
/* Just before the frame is drawn: it covers the corner again in the same task, so nobody sees it. */
function _wgPack(){
  const g=_wg.pend; _wg.pend=null; if(!g)return; if(!_wg.on||!_bRT||_wgRoom()<g.n){_wgPlain(g);renderer.resetState();return;}
  const gl=renderer.getContext(), n=TectonicCarve.N, d=_wg.d, tall=Math.min(5,Math.floor(gl.drawingBufferHeight/n)), cols=Math.ceil(g.n/tall), rows=Math.min(tall,g.n), W=cols*4*n, H=rows*n, size=n*n*16;
  try{
    _wgProg(gl); renderer.setRenderTarget(null); gl.bindFramebuffer(gl.FRAMEBUFFER,null);
    for(const c of [gl.BLEND,gl.DEPTH_TEST,gl.DITHER,gl.SCISSOR_TEST,gl.STENCIL_TEST,gl.CULL_FACE])gl.disable(c); gl.colorMask(true,true,true,true); gl.depthMask(false);
    gl.useProgram(_wg.prog); gl.bindVertexArray(_wg.vao); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D,renderer.properties.get(_bRT.texture).__webglTexture); gl.bindSampler(0,null); gl.uniform1i(_wg.u.tile,0);
    g.es.forEach((e,i)=>{ const x=Math.floor(i/tall)*4*n, y=(i%tall)*n; gl.viewport(x,y,4*n,n); gl.uniform2i(_wg.u.org,x,y); gl.uniform2i(_wg.u.from,e.at[0],e.at[1]); gl.drawArrays(gl.TRIANGLES,0,3); });
    gl.bindVertexArray(null); gl.depthMask(true); gl.enable(gl.DITHER);
    if(!_wg.tx||_wg.tw<W||_wg.th<H){ if(_wg.tx)_wg.tx.destroy(); _wg.tw=Math.max(W,_wg.tw); _wg.th=Math.max(H,_wg.th); _wg.tx=d.createTexture({size:[_wg.tw,_wg.th],format:'rgba8unorm',usage:GPUTextureUsage.COPY_SRC|GPUTextureUsage.COPY_DST|GPUTextureUsage.RENDER_ATTACHMENT}); }
    d.queue.copyExternalImageToTexture({source:gl.canvas,origin:[0,gl.drawingBufferHeight-H],flipY:true},{texture:_wg.tx,premultipliedAlpha:true,colorSpace:'srgb'},[W,H]);
    const at=_wg.pool.findIndex(b=>b.size>=g.n*size), b=at<0?d.createBuffer({size:g.n*size,usage:GPUBufferUsage.COPY_DST|GPUBufferUsage.MAP_READ}):_wg.pool.splice(at,1)[0], c=d.createCommandEncoder();
    /* a tile to a stretch of the buffer, so that each is whole in itself: flipped, the texture's first row is the corner's lowest */
    for(let i=0;i<g.n;i++)c.copyTextureToBuffer({texture:_wg.tx,origin:[Math.floor(i/tall)*4*n,(i%tall)*n]},{buffer:b,offset:i*size,bytesPerRow:16*n,rowsPerImage:n},[4*n,n]);
    d.queue.submit([c.finish()]); g.wb=b; g.sent=performance.now();
    if(!_wg.sure){ const f=new Float32Array(n*n*4), e=g.es[g.n-1]; renderer.setRenderTarget(_bRT); gl.readPixels(e.at[0],e.at[1],n,n,gl.RGBA,gl.FLOAT,f); g.chk=new Uint32Array(f.buffer); }
    b.mapAsync(GPUMapMode.READ,0,g.n*size).then(()=>{
      if(g.dead){b.unmap();_wg.pool.push(b);return;} const got=new Float32Array(b.getMappedRange(0,g.n*size)); _pt('handed',performance.now()-g.sent); _wg.n++;
      if(g.chk){ const u=new Uint32Array(got.buffer,(g.n-1)*size,n*n*4); let bad=0; for(let i=0;i<u.length;i++)if(u[i]!==g.chk[i])bad++; g.chk=null; if(bad){_wg.bad=bad; g.err=true; b.unmap(); _wgStop(bad+' wrong numbers'); return;} _wg.sure=true; }
      g.got=got;
    }).catch(e=>{ g.err=true; if(!g.dead)_wgStop(e.message); });
  }catch(e){ g.err=true; _wgStop(e.message); }
  renderer.resetState();
}
/* No frame came between, or the way is shut: the plain one. */
function _wgPlain(g){
  const gl=renderer.getContext(), n=TectonicCarve.N; if(!_bRT){g.err=true;return;} const prev=renderer.getRenderTarget(); renderer.setRenderTarget(_bRT);
  g.b=gl.createBuffer(); if(!g.b){g.err=true;renderer.setRenderTarget(prev);return;} g.b.size_=g.n*n*n*16; gl.bindBuffer(gl.PIXEL_PACK_BUFFER,g.b); gl.bufferData(gl.PIXEL_PACK_BUFFER,g.b.size_,gl.STREAM_READ);
  g.es.forEach((e,i)=>gl.readPixels(e.at[0],e.at[1],n,n,gl.RGBA,gl.FLOAT,i*n*n*16)); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null);
  const f=gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE,0); g.es.forEach((e,i)=>{e.s=f;e.last=i===g.n-1;}); g.wg=false; g.odd=true; gl.flush(); renderer.setRenderTarget(prev);
}
function _wgDone(g){ if(g.wb){ if(g.got)g.wb.unmap(); if(_wg.on&&!g.err&&_wg.pool.length<12)_wg.pool.push(g.wb); else g.wb.destroy(); } g.got=null; g.wb=null; }
function _batchRun(){
  const D=_bq.draw, R=_bq.read; _bq.draw=[]; _bq.read=[]; _bq.cells=0; _bq.full=false; if(!D.length&&!R.length)return;
  if(_wg.pend){ const g=_wg.pend; _wg.pend=null; _wgPlain(g); }
  const T=TectonicCarve, n=T.N, h=n/2, gn=_bGr?_bGr.width/4:_bigGpu?n:h, u=mat.uniforms, gl=renderer.getContext(), prev=renderer.getRenderTarget(), ac=renderer.autoClear, now=performance.now();
  const flat8=(w,hh)=>{const r=new THREE.WebGLRenderTarget(w,hh,{depthBuffer:false,stencilBuffer:false}),x=r.texture;x.minFilter=x.magFilter=THREE.LinearFilter;x.generateMipmaps=false;x.colorSpace=THREE.NoColorSpace;return r;};
  if(!_bRT){
    _bRT=new THREE.WebGLRenderTarget(4*n,4*n,{type:THREE.FloatType,minFilter:THREE.NearestFilter,magFilter:THREE.NearestFilter,depthBuffer:false,stencilBuffer:false}); _bGr=flat8(4*gn,4*gn);
    _cellMat=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,uniforms:{tex:{value:null},r:{value:new THREE.Vector4()},pad:{value:0},yl:{value:new THREE.Vector2(0,1)}},vertexShader:FLAT_VERT,
      fragmentShader:'precision highp float;uniform sampler2D tex;uniform vec4 r;uniform float pad;uniform vec2 yl;varying vec2 vUv;void main(){vec2 q=vec2(vUv.x,clamp(vUv.y,yl.x,yl.y));gl_FragColor=texture2D(tex,r.xy+clamp(q*r.zw,vec2(pad),r.zw-pad));}'});
  }
  const cell=(rt,x,y,w,hh,tex,rx,ry,rs,W)=>{ _cellMat.uniforms.tex.value=tex; _cellMat.uniforms.r.value.set(rx/W,ry/W,rs/W,rs/W); _cellMat.uniforms.pad.value=0.5/W; _flat(_cellMat,rt,x,y,w,hh); };
  const keep=[u.uMapProj.value,u.uDisp.value,u.uTime.value,u.uAtlas.value,u.uAtlasOn.value,u.uCarveOn.value,u.uCarveIn.value];
  u.uMapProj.value=2.0; u.uDisp.value=0.0; u.uTime.value=777.0; u.uAtlasOn.value=0; u.uCarveOn.value=0; renderer.autoClear=false;
  /* the ground each tile stands on: its own, or the parent's under level 5, which serves all of its children at once */
  const C=[], own=new Map();
  for(const q of D){ const o=q.t.on||q.t; let g=own.get(o); if(!g){ g={t:o,plain:q.plain,win:o===q.t?q.win:T.tileWin(o.L,o.r,o.c),px:o.px,i:-1}; own.set(o,g);
      if(_groundTex&&!g.px&&o.sea&&(_floorTex||icySea(g.win))||_groundTex&&!g.px&&q.plain)g.px=_flatPx||(_flatPx=new Uint8Array(n*3*n*4));       // no ground there: only the fourth plane counts (3.39)
      if(g.px){g.i=C.length;C.push(g);} } q.g=g; }
  /* never a land tile without its ground: it waits for the next frame (3.42.2) */
  if(CARVE_ON)for(let i=D.length-1;i>=0;i--){ const q=D[i]; if(q.g.i<0&&!q.plain&&!q.t.sea&&!q.g.t.sea){ if(q.page!==q.t.img)_stack.free.push(q.page); D.splice(i,1); _pyr.bare=(_pyr.bare||0)+1; } }
  u.uFloor.value.w=_floorTex?1:0;
  if(_groundTex&&C.length){
    /* the real ground of 3.32: three facts about each place, at half the tile's
       size, then the pieces of real land laid by them, then spread over the tile */
    _bClear(_bRT); C.forEach(q=>{ for(let k=0;k<3;k++){ const j=q.i*3+k; u.uCarveIn.value=3+k; _winCell(q.win,j%8*h,(j>>3)*h,h); } }); u.uCarveIn.value=0;
    if(!_grMat)_grMat=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,uniforms:{uLib:{value:null},uIce:{value:null},uSand:{value:null},uClose:{value:null},uCl:{value:0},uClod:{value:0},uFlE:{value:null},uFlN:{value:null},uFlib:{value:null},uOc0:{value:null},uFlod:{value:0},uFine:{value:null},uFs:{value:Array.from({length:8},()=>new THREE.Vector3(0,0,-1))},uAgeMa:{value:0},uKm:{value:1},uHave:{value:0},uP0:{value:null},uCell:{value:[0,1,2].map(()=>new THREE.Vector2())},uCs:{value:1/8},uVegG:{value:1},uLod:{value:0}},vertexShader:FLAT_VERT,fragmentShader:SHADERS.GRFRAG});
    const g=_grMat.uniforms; g.uLib.value=_groundTex; g.uIce.value=_iceTex; g.uSand.value=_sandTex; g.uClose.value=_closeTex||_sandTex; g.uP0.value=_bRT.texture; g.uVegG.value=u.uVeg.value;
    if(_floorTex){ [g.uFlE.value,g.uFlN.value,g.uFlib.value,g.uOc0.value]=_floorTex; g.uHave.value=h; g.uAgeMa.value=_groundAge(); }
    for(const q of C){ for(let k=0;k<3;k++){const j=q.i*3+k; g.uCell.value[k].set((j%8)/8,(j>>3)/8);} g.uKm.value=q.win.dv*20015/h; g.uCl.value=_closeTex&&q.t.L>4?1:0; g.uClod.value=Math.max(0,Math.log2(q.win.dv*20015/gn/0.06)-0.4); g.uLod.value=Math.max(0,Math.log2(q.win.dv*20015/gn/0.667)-0.5); g.uFlod.value=Math.log2(q.win.dv*20015/gn/4.886)-0.3; if(_floorTex){ const S=_fine?_fineOf(q.t):null; g.uFine.value=_fine&&_fine.tex; for(let i=0;i<8;i++){ const s=S&&S[i], e=s&&_fine&&_fine.on.get(s.id); g.uFs.value[i].set(s?s.c:0,s?s.r:0,e&&e.ok?e.at*2:-1); } }
      _flat(_grMat,_bGr,q.i%4*gn,(q.i>>2)*gn,gn,gn); }
  }
  for(const q of C){
    let s=_bSlot[q.i]; if(!s){ const x=new THREE.DataTexture(q.px,n,3*n,THREE.RGBAFormat); x.minFilter=x.magFilter=THREE.NearestFilter; s=_bSlot[q.i]={rt:flat8(n,4*n),px:x}; }
    if(q.px===_flatPx){ const cc=renderer.getClearColor(new THREE.Color()), ca=renderer.getClearAlpha(); s.rt.scissorTest=true; s.rt.scissor.set(0,0,n,3*n); renderer.setRenderTarget(s.rt); renderer.setClearColor(0,0); renderer.clear(); s.rt.scissorTest=false; renderer.setClearColor(cc,ca); }     // open sea has no carving: nothing to send over (3.42)
    else{ s.px.image.data=q.px; s.px.needsUpdate=true; _pyrCopy(s.px); _flat(_copyMat,s.rt,0,0,n,3*n); }
    if(_groundTex)cell(s.rt,0,3*n,n,n,_bGr.texture,q.i%4*gn,(q.i>>2)*gn,gn,4*gn);
    else{ const cc=renderer.getClearColor(new THREE.Color()), ca=renderer.getClearAlpha(); s.rt.scissorTest=true; s.rt.scissor.set(0,3*n,n,n); renderer.setRenderTarget(s.rt); renderer.setClearColor(new THREE.Color().setRGB(0.577,0.577,0.577),1); renderer.clear(); s.rt.scissorTest=false; renderer.setClearColor(cc,ca); }
  }
  /* the tiles, the finer pictures first in blocks of 2 by 2 cells, and the inputs of the next */
  let at=0; const put=()=>{ const i=at++; return [(i&3)*n,(i>>2)*n]; };
  _bClear(_bRT);
  for(const q of D){
    q.at=put(); const g=q.g, on=g.i>=0; if(on){u.uAtlas.value=_bSlot[g.i].rt.texture; u.uCarveWin.value.set(g.win.u,g.win.v,g.win.du,g.win.dv);} u.uCarveOn.value=on?g.plain?2:1:0;
    _winCell(q.win,q.at[0],q.at[1],n);
  }
  u.uAtlas.value=keep[3]; u.uCarveOn.value=0; u.uCarveIn.value=2.25;
  for(const q of R){ q.at=put(); u.uCarveKm.value=T.cellKm(q.t.L); _winCell(q.win,q.at[0],q.at[1],n); }
  [u.uMapProj.value,u.uDisp.value,u.uTime.value,u.uAtlas.value,u.uAtlasOn.value,u.uCarveOn.value,u.uCarveIn.value]=keep; _bRT.scissorTest=false;
  /* Eight to a buffer (3.46). Every fetch from the card makes the page wait for it, half a millisecond and more while it is busy, and that wait,
     tile by tile, was all that held the ground of playback back. Eight at once cost hardly more than one. */
  const G=[], wn=_wg.on&&!_pyr.sheet?Math.min(R.length,_wgRoom()):0; if(R.length>wn)renderer.setRenderTarget(_bRT);
  if(wn){ const g={wg:true,n:wn,got:null,left:wn,es:[]}; for(let i=0;i<wn;i++){R[i].g=g;R[i].k=i;} _wg.pend=g; }
  const per=_pace.n?Math.max(2,Math.min(3,Math.ceil(_pace.n))):READ_N, room=n*n*16*per;      // in playback as many as one frame takes over: one short wait a frame (_pyrHarvest)
  for(let i=wn;i<R.length;i+=per){
    const at=_pyr.pbos.findIndex(b=>b.size_===room), g={b:at<0?gl.createBuffer():_pyr.pbos.splice(at,1)[0],n:Math.min(per,R.length-i),got:null,left:0}; g.left=g.n; G.push(g); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,g.b); if(!g.b.size_){g.b.size_=room;gl.bufferData(gl.PIXEL_PACK_BUFFER,g.b.size_,gl.STREAM_READ);}
    for(let k=0;k<g.n;k++){ const q=R[i+k]; gl.readPixels(q.at[0],q.at[1],n,n,gl.RGBA,gl.FLOAT,k*n*n*16); q.g=g; q.k=k; }
    gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null);
  }
  /* onto their pages, with four smaller copies each: all in one picture first, made smaller once, then page by page */
  if(D.length){
    if(!_bOut){ _bOut=flat8(4*n,4*n); _bOut.texture.minFilter=THREE.LinearMipmapLinearFilter; }
    D.forEach((q,i)=>{
      /* A tile at a pole reaches past it, where nothing is drawn: its last row is
         carried on, or the smaller copies mix the black in and the pole is a dark spot (3.38). */
      const e=0.6/n; _cellMat.uniforms.yl.value.set(Math.max(0,-q.win.v/q.win.dv+(q.win.v<0?e:0)),Math.min(1,(1-q.win.v)/q.win.dv-(q.win.v+q.win.dv>1?e:0)));
      _bOut.texture.generateMipmaps=i===D.length-1; cell(_bOut,q.at[0],q.at[1],n,n,_bRT.texture,q.at[0],q.at[1],n,4*n); });
    const S=_stack, h=renderer.properties.get(_bOut.texture).__webglTexture;
    for(let l=0;l<5;l++){
      let fb=S.fb[l]; if(fb)gl.bindFramebuffer(gl.READ_FRAMEBUFFER,fb); else{ fb=S.fb[l]=gl.createFramebuffer(); gl.bindFramebuffer(gl.READ_FRAMEBUFFER,fb); gl.framebufferTexture2D(gl.READ_FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,h,l); }
      const w=n>>l; gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER,S.to||(S.to=gl.createFramebuffer()));
      for(const q of D){ const x=q.at[0]>>l, y=q.at[1]>>l; gl.framebufferTextureLayer(gl.DRAW_FRAMEBUFFER,gl.COLOR_ATTACHMENT0,S.h,l,q.page-1); gl.blitFramebuffer(x,y,x+w,y+w,0,0,w,w,gl.COLOR_BUFFER_BIT,gl.NEAREST); }      // a copy into the stack took the card 5 ms however small; a blit does not (3.45)
    }
    renderer.resetState();
    /* a tile drawn once more, with more in it than before, rises over the one it replaces (3.42.1) */
    for(const q of D){ const t=q.t; if(t.re){t.re=false;t.red=true;} if(t.img===q.page){ t.plain=q.plain; if(!t.deep)_pxDrop(t); _pyr.drawn++; _pyr.dirty=true; continue; } _ghostDrop(t); if(t.img&&t.a>0.5&&t.k)t.gh={img:t.img,k:t.k.slice(),w:t.w}; else _pyrDrop(t); t.img=q.page; t.plain=q.plain; _pyr.drawn++; if(!t.deep)_pxDrop(t); if(!q.plain)t.state=3; t.a=0; t.k=null; t.born=now; _pyr.dirty=true; }
  }
  _cellMat.uniforms.yl.value.set(0,1);
  if(R.length){ const s=R.length>wn?gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE,0):null; R.forEach((q,i)=>{ const e={t:q.t,lines:q.lines,g:q.g,k:q.k,s:i<wn?null:s,last:i>=wn&&i===R.length-1,at:q.at}; if(i<wn)q.g.es.push(e); _pyr.reads.push(e); }); gl.flush(); }
  renderer.setRenderTarget(prev); renderer.autoClear=ac;
}
function _pyrRead(t,win,lines){
  if(_bq.cells+1>BATCH){_bq.full=true;return;}
  _bq.cells++; _bq.read.push({t,win,lines}); t.state=1; t.asked=performance.now(); _pyr.flight++;
}
/* Taking one tile's inputs over and handing it to a worker is about a millisecond
   of the page's time, so how many a frame may take is what limits a zoom on a
   machine with many cores: more where frames come at full rate (3.38). */
function _pyrHarvest(rawMs){
  const T=TectonicCarve, n=T.N, gl=renderer.getContext(), t0=performance.now();
  const most=!_bigGpu?rawMs<26?5:3:!state.playing&&t0-(loop._sigAt||0)>250?14:state.playing?rawMs<19?5:3:rawMs<19?8:5;      // while the view rests the page has time for more (3.41)
  /* A fetch waits for all the card has in hand, so one in every frame of playback waits a little each time; one in every third waited for three frames' work at once (3.46). */
  for(let took=0,fetched=0;_pyr.reads.length&&performance.now()-t0<most&&!(_pace.n&&took>=1+_pace.n);took++){
    const q=_pyr.reads[0];
    if(q.g.wg){ if(q.g.err){ _pyr.reads.shift(); q.t.state=0; _pyr.flight--; _pyr.dirty=true; if(--q.g.left===0)_wgDone(q.g); continue; } if(!q.g.got)return; }      // not here yet; or it never will be, and the tile is asked for again
    else{ const s=gl.clientWaitSync(q.s,0,0); if(s===gl.TIMEOUT_EXPIRED)return; }
    if(!q.g.got&&_pyr.tiles.get(q.t.id)===q.t&&_pace.n&&fetched++)return;
    _pyr.reads.shift(); if(q.last)gl.deleteSync(q.s); const t=q.t, live=_pyr.tiles.get(t.id)===t;
    const g=q.g; if(live&&!g.got){ g.got=g.odd?new Float32Array(g.n*n*n*4):_stage.pop()||new Float32Array(READ_N*n*n*4); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,g.b); const w0=performance.now(); gl.getBufferSubData(gl.PIXEL_PACK_BUFFER,0,g.got,0,g.n*n*n*4); { const ms=performance.now()-w0; _pt('read back',ms); if(timeMoving()||performance.now()-(loop._sigAt||0)<250)_wgWaited(ms); } gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null); }
    let last=null; const own=live?g.got.subarray(q.k*n*n*4,(q.k+1)*n*n*4):null; if(--g.left===0){ if(g.wg)last=g; else if(g.odd)gl.deleteBuffer(g.b); else{ _pyr.pbos.push(g.b); if(g.got)_stage.push(g.got); } }
    if(!live){_pyr.flight--;if(last)_wgDone(last);continue;}
    const slab=_slabs.pop()||new ArrayBuffer(T.SLAB.size), inp=new Float32Array(slab,0,n*n*4); inp.set(own); if(last)_wgDone(last);
    let land=false; for(let i=0;i<n*n*4;i+=4)if(inp[i]>0){land=true;break;}
    const p=T.parentOf(t.L,t.r,t.c), pt=p&&_pyr.tiles.get(p.join('_')), par=pt&&pt.par;
    if(!land||(p&&!par)){ t.sea=!land; t.state=land?0:3; _pyr.flight--; _slabBack(slab); continue; }      // open sea; or the parent's ground was let go meanwhile
    let w=_pyr.pool[0]; if(_pyr.pool.length<_workers&&(!w||w.load>0)){w=_pyrWorker();_pyr.pool.push(w);} else for(const o of _pyr.pool)if(o.load<w.load)w=o;
    w.load++; t.state=2; t.sent=performance.now(); _pt('read',t.sent-t.asked); const id=++_pyr.jobN; t.wk=w; _pyr.jobs.set(id,t);
    if(par)new Uint8Array(slab,T.SLAB.par,n*n*5).set(par); w.postMessage({id,level:t.L,row:t.r,col:t.c,lines:q.lines,slab,par:!!par},[slab]);
  }
}
function _pyrTile(q){
  let t=_pyr.tiles.get(q.id);
  if(!t){t={id:q.id,L:q.L,r:q.r,c:q.c,state:0,used:0,img:0,a:0,born:0,seen:0,px:null,par:null,sea:false,deep:false,on:null};_pyr.tiles.set(q.id,t);}
  return t;
}
/* Get a tile's ground cut, or its parent's first: 0 waiting to be cut, 1 being read, 2 in a worker, 3 done. */
function _pyrCut(t){
  if(t.state===1||t.state===2)return 0;
  const T=TectonicCarve, p=T.parentOf(t.L,t.r,t.c);
  if(p){
    const pt=_pyrTile({id:p.join('_'),L:p[0],r:p[1],c:p[2]}); pt.used=++_pyr.clock;
    if(!(pt.state===3&&(pt.par||pt.sea)))return _pyrCut(pt);
    if(pt.sea){t.sea=true;t.state=3;return 1;}
  }
  if(_pyr.flight>=(_pyr.slow?Math.max(2,_workers>>1):_afloat()))return 0;
  // Playback can bind another age before the read returns (3.57).
  const win=T.tileWin(t.L,t.r,t.c), lines=tileArms(mat.uniforms,t,win);
  if(lines&&lines.L)return _pyrCut(lines);
  if(lines)t.joins=_pyr.ref.joins;
  _pyrRead(t,win,lines); return _bq.full?0:T.N*T.N*0.25;            // reading costs the card a sixth of what drawing does, and the whole chain of cuts hangs on it (3.45)
}
/* How much ground the parents of level 5 may keep, for a view that lingers there. */
const _deep=[];
/* Room for one more parent: the oldest that no tile has asked for in this pass goes. Taken by age alone, a parent
   could be let go in the very frame its children were waiting to be drawn, and they came out bare: pale squares
   with no ground on them and no valleys (3.42.2). `ask` is the last time a child still to be drawn wanted it. */
function _deepRoom(){
  const i=_deep.findIndex(x=>x.ask<=_pyr.pass); if(i<0)return false;
  const x=_deep.splice(i,1)[0]; x.deep=false; if(x.img)_pxDrop(x); return true;
}
/* Move one tile along. Returns the pixels it had drawn, 0 if it has to wait, -1 when it is finished. */
function _pyrStep(q){
  const t=_pyrTile(q); t.used=++_pyr.clock;
  if(t.img&&!t.plain&&!t.re){ const o=t.on||t; if(!(t.rough&&_fineRest()&&!_floorWait(o)&&!_fineBad(o)))return -1; if(t.sea)return _pyrDraw(t);      // the sea's finer floor has come: once more with it (3.42.1)
    if(t.red||_pyr.left>0||_pyr.slow||_pyr.failed||!CARVE_ON)return -1; t.re=true; }      // a coast's ground was let go: it is cut again, once, when the view has all it needs (3.45)
  if(_pyr.slow&&!t.sea&&CARVE_ON&&!_pyr.failed){ if(!t.img)return _pyrDraw(t,true); if(!_pyr.finer)return -1; }
  if(_pyr.failed&&CARVE_ON&&!t.sea)return t.img?-1:_pyrDraw(t,true);      // no workers: ground without its cut valleys, in its own colours (3.42.2)
  if(!CARVE_ON||t.sea)return _pyrDraw(t);
  if(t.L>PYR_CUT){
    const T=TectonicCarve, p=T.parentOf(t.L,t.r,t.c), o=_pyrTile({id:p.join('_'),L:p[0],r:p[1],c:p[2]}); o.used=++_pyr.clock;
    if(o.sea){t.sea=true;return _pyrDraw(t);}
    if(!o.deep){ if(_deep.length>=PYR_DEEP&&!_deepRoom())return 0; o.deep=true; _deep.push(o); } o.ask=++_pyr.clock;
    if(!o.px)return _pyrCut(o);
    t.on=o; return _pyrDraw(t);
  }
  if(!(t.state===3&&t.px))return _pyrCut(t);
  return _pyrDraw(t);
}
/* ---- a tile's picture ---- */
/* THE CRUST IN MOTION (3.40, index__MVFRAG). For the pair f and the moment between them: which crust is under each point
   of the globe, and where it was and will be at the two keyframes. W holds the evened drift of the keyframes in use,
   one pass each; two passes a frame while time moves make the rest. The drift before and after the interval sets how
   fast the crust goes through its two ends; it eases in if it comes late, and at rest it is in or out. */
const MV_W=_lean?512:1024, _mv={W:new Map(),pool:[],mom:'',m:null,step:null,map:null,key:'',have:[0,0],k:-1,at:0};
function _mvTarget(near){ const t=new THREE.WebGLRenderTarget(MV_W,MV_W/2,{type:_mv.type,depthBuffer:false,stencilBuffer:false}),x=t.texture; x.minFilter=x.magFilter=near?THREE.NearestFilter:THREE.LinearFilter; x.generateMipmaps=false; x.wrapS=THREE.RepeatWrapping; x.colorSpace=THREE.NoColorSpace; return t; }
function _mvDrift(k,wait){                    // the evened drift from keyframe k to the next older one, or null while its files are on their way
  const n=DATA.timeline.length; if(k<0||k>n-2)return null; const w=_mv.W.get(k); if(w){w.u=_frameNo;return w.rt;}
  if(wait){                               // a neighbour of the pair: only once its maps are on the card, which the upload queue does when there is room. Drawn from here they stopped the picture for up to a third of a second.
    let there=true; for(const kind of ['v','e']){ const q=TEXCACHE.get(kind+k); if(!q||!q.t){there=false; if(!_scrubbing){ if(!q||!q.bm)ensureBitmap(kind,k); else if(!_upQ.some(x=>x.k===kind&&x.i===k))_upQ.push({k:kind,i:k}); }} } if(!there)return null; }
  const v=bindTex('v',k,true), e=bindTex('e',k,true); if(!v||!e)return null;
  let rt=null; if(_mv.W.size>5){ const o=[..._mv.W.entries()].sort((a,b)=>a[1].u-b[1].u)[0]; if(o[1].u<_frameNo){_mv.W.delete(o[0]);rt=o[1].rt;} }
  rt=rt||_mvTarget(false); const u=_mv.m.uniforms; u.drift.value=v; u.elevA.value=e; u.uPass.value=0; u.wP.value=u.wC.value=u.wN.value=u.stepT.value=null;
  const prev=renderer.getRenderTarget(), ac=renderer.autoClear; renderer.autoClear=false; _flat(_mv.m,rt,0,0,MV_W,MV_W/2); renderer.setRenderTarget(prev); renderer.autoClear=ac; _mv.W.set(k,{rt,u:_frameNo}); return rt;
}
/* How far each place is from the shore of keyframe k (3.56, index__MVFRAG, passes 7 to 10): twelve passes of 512 x 256, once. */
const SH_W=512, _sh={W:new Map(),a:null,b:null,c:null};
function _shoreOf(k,ahead){
  if(_mv.type!==THREE.FloatType)return null; const w=_sh.W.get(k); if(w){w.u=_frameNo;return w.rt;} const e=TEXCACHE.get('e'+k); if(!(e&&e.t&&(!ahead||e.bm&&e.bm.gone)))return null;
  const mk=near=>{ const t=new THREE.WebGLRenderTarget(SH_W,SH_W/2,{type:_mv.type,depthBuffer:false,stencilBuffer:false}),x=t.texture; x.minFilter=x.magFilter=near?THREE.NearestFilter:THREE.LinearFilter; x.generateMipmaps=false; x.wrapS=THREE.RepeatWrapping; x.colorSpace=THREE.NoColorSpace; return t; };
  if(!_sh.a){_sh.a=mk(true);_sh.b=mk(true);_sh.c=mk(true);}
  let rt=null; if(_sh.W.size>7){ const o=[..._sh.W.entries()].sort((a,b)=>a[1].u-b[1].u)[0]; if(o[1].u<_frameNo){_sh.W.delete(o[0]);rt=o[1].rt;} } rt=rt||mk(false);
  const u=_mv.m.uniforms, go=(pass,to,from)=>{ u.uPass.value=pass; u.trace.value=from?from.texture:null; _flat(_mv.m,to,0,0,SH_W,SH_W/2); };
  u.drift.value=u.wP.value=u.wC.value=u.wN.value=u.stepT.value=u.shA.value=u.shB.value=null; u.elevA.value=e.t; go(7,_sh.c,null); u.elevA.value=null; go(8,_sh.a,_sh.c); let a=_sh.a, b=_sh.b;
  for(let s=SH_W/4;s>=1;s/=2){ u.uM.value=s; go(9,b,a); [a,b]=[b,a]; } u.shA.value=_sh.c.texture; go(10,rt,a); u.shA.value=u.trace.value=null; _sh.W.set(k,{rt,u:_frameNo}); return rt;
}
function _mvInit(){
  if(_mv.m)return;
    const x=renderer.extensions; _mv.type=x.has('EXT_color_buffer_float')&&x.has('OES_texture_float_linear')?THREE.FloatType:THREE.HalfFloatType;
    _mv.m=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,vertexShader:FLAT_VERT,fragmentShader:SHADERS.MVFRAG,uniforms:{drift:{value:null},elevA:{value:null},wP:{value:null},wC:{value:null},wN:{value:null},stepT:{value:null},shA:{value:null},shB:{value:null},uShore:{value:0},uPass:{value:0},uM:{value:0},uHalf:{value:_mv.type===THREE.FloatType?0:1},uHave:{value:new THREE.Vector2()},trace:{value:null},uTurn:{value:Array.from({length:48},()=>new THREE.Vector4(0,0,0,2))}}});
    _mv.step=_mvTarget(false); _mv.map=_mvTarget(true);
}
function motionStep(f){
  _mvInit();
  const prev=renderer.getRenderTarget(), ac=renderer.autoClear, u=_mv.m.uniforms, now=performance.now(), dt=Math.min(100,now-_mv.at); _mv.at=now; renderer.autoClear=false;
  const c=_mvDrift(f.i); let out=null;
  if(c){
    const b=_mvDrift(f.i-1,timeMoving()), n=_mvDrift(f.i+1,timeMoving()), H=_mv.have, ease=timeMoving()&&_mv.k===f.i;
    [b,n].forEach((t,i)=>{H[i]=!t?0:ease?Math.min(1,H[i]+dt/500):1;}); _mv.k=f.i;
    const sA=_shoreOf(f.i), sB=f.j!==f.i?_shoreOf(f.j):sA, sh=sA&&sB?1:0; if(timeMoving()&&_frameNo%4===0)_shoreOf(state.playing&&state.dir<0?f.i-1:f.j+1,true);      // the next one ahead of its time
    const key=[f.i,f.t,H[0],H[1],sh].join();
    if(key!==_mv.key){ _mv.key=key;
      u.drift.value=u.elevA.value=null; u.wC.value=c.texture; u.wP.value=(b||c).texture; u.wN.value=(n||c).texture; u.uHave.value.set(H[0],H[1]); u.uM.value=f.t;
      u.stepT.value=null; u.uPass.value=1; _flat(_mv.m,_mv.step,0,0,MV_W,MV_W/2); u.stepT.value=_mv.step.texture; u.shA.value=sh?sA.texture:null; u.shB.value=sh?sB.texture:null; u.uShore.value=sh; u.uPass.value=2; _flat(_mv.m,_mv.map,0,0,MV_W,MV_W/2); u.stepT.value=u.shA.value=u.shB.value=null; u.uShore.value=0; }
    out=_mv.map.texture; _mv.mom=f.i+':'+f.t;
  }
  renderer.setRenderTarget(prev); renderer.autoClear=ac; return out;
}
/* What the ground does to the air (3.40, index__SKYFRAG): gathered on a 512 x 256 grid whenever the pair or the
   moment between them has changed, and read by the clouds in place of the ground itself. */
let _sky=null;
function skyStep(cu){
  const U=mat.uniforms, id=x=>x.value?x.value.id:-1, key=[id(U.elevA),id(U.elevB),id(U.rainA),id(U.rainB),Math.round(U.mixf.value*100)].join();
  const now=performance.now(), dt=_sky?Math.min(200,now-_sky.at):0;
  if(_sky){ _sky.at=now; if(_sky.key===key&&_sky.gap<0.004)return; }
  if(!_sky){ const rt=()=>{const r=new THREE.WebGLRenderTarget(512,256,{type:THREE.HalfFloatType,depthBuffer:false,stencilBuffer:false}),x=r.texture; x.minFilter=x.magFilter=THREE.LinearFilter; x.generateMipmaps=false; x.wrapS=THREE.RepeatWrapping; x.colorSpace=THREE.NoColorSpace; return r;};
    _sky={a:rt(),b:rt(),c:rt(),d:rt(),at:now,gap:0,m:new THREE.ShaderMaterial({depthTest:false,depthWrite:false,vertexShader:FLAT_VERT,fragmentShader:SHADERS.SKYFRAG,uniforms:{elevA:U.elevA,elevB:U.elevB,rainA:U.rainA,rainB:U.rainB,mixf:U.mixf,sky:{value:null},was:{value:null},uK:{value:1},uPass:{value:0}}})}; }
  const prev=renderer.getRenderTarget(), ac=renderer.autoClear, u=_sky.m.uniforms; renderer.autoClear=false;
  if(_sky.key!==key){ _sky.gap=_sky.key?1:0; _sky.key=key; u.was.value=u.sky.value=null; u.uPass.value=0; _flat(_sky.m,_sky.a,0,0,512,256); u.sky.value=_sky.a.texture; u.uPass.value=1; _flat(_sky.m,_sky.b,0,0,512,256); }
  /* THE SKY FOLLOWS (3.42.1). When another age's maps came in, the clouds were rearranged from one frame to the next, and
     to hide it they were thinned to under half and brought back: that was the flicker. They pass over to it in about half a second now. */
  const k=_sky.gap>0?1-Math.exp(-dt/260):1; _sky.gap*=1-k; [_sky.c,_sky.d]=[_sky.d,_sky.c]; u.sky.value=_sky.b.texture; u.was.value=_sky.d.texture; u.uK.value=k; u.uPass.value=2; _flat(_sky.m,_sky.c,0,0,512,256); u.sky.value=u.was.value=null;
  renderer.setRenderTarget(prev); renderer.autoClear=ac; cu.uSky.value=_sky.c.texture;
}
let _copyMat=null,_flatScene=null,_flatQuad=null,_flatCam=null;
function _flat(m,rt,x,y,w,h){          // one quad of material m over a part of rt
  if(!_flatScene){_flatScene=new THREE.Scene();_flatQuad=new THREE.Mesh(new THREE.PlaneGeometry(2,2),m);_flatQuad.frustumCulled=false;_flatScene.add(_flatQuad);_flatCam=new THREE.OrthographicCamera(-1,1,1,-1,0,1);}
  _flatQuad.material=m; rt.scissorTest=false; rt.viewport.set(x,y,w,h); renderer.setRenderTarget(rt); renderer.render(_flatScene,_flatCam);
}
const FLAT_VERT='varying vec2 vUv;void main(){vUv=uv;gl_Position=vec4(position.xy,0.0,1.0);}';
function _pyrCopy(tex){
  if(!_copyMat)_copyMat=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,uniforms:{tex:{value:null}},vertexShader:FLAT_VERT,
    fragmentShader:'precision highp float;uniform sampler2D tex;varying vec2 vUv;void main(){gl_FragColor=texture2D(tex,vUv);}'});
  _copyMat.uniforms.tex.value=tex;
}
/* Have the terrain shader built off to the side before the first tile wants it. */
function pyrWarm(){
  setTimeout(floorLoad,_groundTex?0:1500);
  if(!TILE_ON||_pyr.warm!==undefined||!renderer.capabilities.isWebGL2||!renderer.compileAsync){_pyr.warm=1;return;}
  _pyr.warm=0; _cgInit(); const t0=performance.now(), rt=new THREE.WebGLRenderTarget(8,8,{type:THREE.FloatType,depthBuffer:false}), prev=renderer.getRenderTarget(), one=new THREE.Scene();
  one.add(new THREE.Mesh(mapMesh.geometry,mat)); renderer.setRenderTarget(rt);
  renderer.compileAsync(one,orthoCam,scene).catch(()=>{}).then(()=>{_pyr.warmMs=Math.round(performance.now()-t0);rt.dispose(); if(!_bigGpu)_cardProbe(); if(_stackInit())_warmDraws(); _pyr.warm=1;
    if(CARVE_ON&&MACHINE.said.cores<=8)setTimeout(_poolCount,50);
    let n=0; const more=()=>{ if(CARVE_ON&&_pyr.pool.length<(_pyr.slow?_workers>>1:_workers)){_pyr.pool.push(_pyrWorker());} if(_slabs.length<_afloat()&&n<_afloat()){_slabs.push(new ArrayBuffer(TectonicCarve.SLAB.size));} if(++n<Math.max(_workers,_afloat()))setTimeout(more,25); }; more(); });      // the workers and their parcels one by one, before the first zoom wants them all in one frame (3.41)
  renderer.setRenderTarget(prev);
}
/* How long the card takes over the terrain shader, for a machine that reports little: a strong one is treated as strong. */
function _cardProbe(){
  const gl=renderer.getContext(), rt=new THREE.WebGLRenderTarget(512,512,{type:THREE.FloatType,minFilter:THREE.NearestFilter,magFilter:THREE.NearestFilter,depthBuffer:false,stencilBuffer:false}), prev=renderer.getRenderTarget(), px=new Float32Array(4); let ms=1e9;
  for(let i=0;i<4;i++){ const t0=performance.now(); drawWindow(rt,{u:0.1+0.2*i,v:0.4,du:0.1,dv:0.2},null,false); renderer.readRenderTargetPixels(rt,0,0,1,1,px); if(i)ms=Math.min(ms,performance.now()-t0); }
  renderer.setRenderTarget(prev); rt.dispose(); _pyr.card=+ms.toFixed(1); if(ms<9&&!/Mali|Adreno|PowerVR|SwiftShader|llvmpipe/i.test(MACHINE.gpu)&&!(navigator.maxTouchPoints>1)){ _bigGpu=true; _pyrTune(); }
}
function _pyrDraw(t,plain){           // asks for it: _batchRun() draws it with the frame's others
  if(_bq.cells+1>BATCH){_bq.full=true;return 0;}
  t.rough=!!_floorTex&&(_floorWait(t.on||t)||_fineBad(t.on||t)); if(t.rough&&!t.sea&&!plain&&!_pyr.slow&&_fineRest()&&!t.re&&performance.now()-((t.on||t).fw||0)<700)return 0;
  const page=_page()||(t.img&&t.plain?t.img:0); if(!page){_bq.full=true;_pyr.spent=true;return 0;}      // no page left: in its own place
  const T=TectonicCarve; _bq.cells++; if(plain)t.on=null; _bq.draw.push({t,page,plain:!!plain,win:T.tileWin(t.L,t.r,t.c)}); return T.N*T.N*(t.px?1.3:1);
}
/* A tile cut for a view that has been left keeps 1.2 MB and is never drawn: 634 MB after 24 s of turning. The oldest go
   beyond a few that a turn back may want (3.48). */
function _pyrIdle(want){
  let idle=[]; for(const t of _pyr.tiles.values())if(t.px&&t.px!==_flatPx&&!t.img&&!t.deep&&t.state===3)idle.push(t); if(idle.length<=PYR_IDLE)return;
  const in_=new Set(want.map(q=>q.id)); idle=idle.filter(t=>!in_.has(t.id)); if(idle.length<=PYR_IDLE)return;
  idle.sort((a,b)=>a.used-b.used); for(const t of idle.slice(0,idle.length-PYR_IDLE))_pxDrop(t);
}
function _pyrTrim(want=_pyr.want){
  _pyrIdle(want);
  /* Which parents' ground to let go: what no tile still to be cut is waiting
     for, then what the last in line wait for. By age or level alone, a busy
     background let go of the very ones the view needed, and it was never
     finished (3.38). */
  const ps=[..._pyr.tiles.values()].filter(t=>t.par); if(ps.length<=PYR_PARS+20)return;
  const T=TectonicCarve, rank=new Map(); let k=0;
  for(const q of want){ const t=_pyr.tiles.get(q.id); if(q.L<2||(t&&(t.img||t.px||t.sea)))continue; let p=T.parentOf(q.L,q.r,q.c); while(p){ const id=p.join('_'); if(rank.has(id))break; rank.set(id,k++); p=T.parentOf(p[0],p[1],p[2]); } }
  const at=t=>rank.has(t.id)?rank.get(t.id):1e9; for(const t of ps.sort((a,b)=>at(b)-at(a)||b.L-a.L||a.used-b.used).slice(0,ps.length-PYR_PARS))_parDrop(t);
}
/* LOOKING AHEAD (3.37). A view takes a few hundred tiles, and even compiled the
   workers cut a few hundred a second, so a tile asked for once it is in view
   is always late. The ground is asked for where the view will be: _pyrAhead()
   follows how fast the zoom and the middle of the view move and gives the box
   half a second on, and how much closer it will be by then. While the view
   rests, _pyrSpare() goes on to what the next move could show: a margin, the
   middle at one and two levels finer, and a wide ring of the coarser levels. */
const _ah={t:0,px:0,C:new THREE.Vector3(),z:0,V:new THREE.Vector3(),q:1,box:null}, _hv=new THREE.Vector3();
function _pyrAhead(v,now){
  const dt=(now-_ah.t)/1000;
  if(dt>0.3||!_ah.px){_ah.z=0;_ah.V.set(0,0,0);}
  else if(dt>0.001){ const k=1-Math.exp(-dt/0.09); _ah.z+=(Math.log(v.px/_ah.px)/dt-_ah.z)*k; _hv.copy(v.C).sub(_ah.C).multiplyScalar(1/dt); _ah.V.lerp(_hv,k); }
  _ah.t=now; _ah.px=v.px; _ah.C.copy(v.C);
  let q=Math.exp(_ah.z*(PYR_EASE===1?0.55:0.75)); if(_glide.zoom!==null)q=Math.min(q,1)*Math.max(q,1)*((_glide.zoom-1)/(state.zoom-1)); q=Math.max(0.2,Math.min(2.2,q)); if(Math.abs(q-1)<0.06)q=1;
  const w=v.x1-v.x0, h=v.y1-v.y0, cap=(x,m)=>Math.abs(x)<0.02*m?0:Math.max(-0.8*m,Math.min(0.8*m,x)), sx=cap(_ah.V.dot(v.E)*0.6,w), sy=cap(_ah.V.dot(v.N)*0.6,h);
  _ah.q=q; _ah.sx=sx; _ah.sy=sy; _ah.on=q!==1||sx!==0||sy!==0;
  _ah.box={x0:v.x0*q+sx,x1:v.x1*q+sx,y0:v.y0*q+sy,y1:v.y1*q+sy}; return _ah;
}
function _pyrSpare(v,L,room){
  const out=[], add=(l,g,n)=>{ if(l>=1&&l<=PYR_TOP&&out.length<room)for(const t of pyrIn(l,v,v,g).slice(0,n||9999))if(out.length<room&&t.nd!==_pyr.stamp&&t.sp!==_pyr.stamp){t.sp=_pyr.stamp;out.push(t);} };
  const round=l=>{ if(out.length>=room)return; const C=v.C; for(const t of pyrLattice(l).slice().sort((a,b)=>(b.x-a.x)*C.x+(b.y-a.y)*C.y+(b.z-a.z)*C.z))if(out.length<room&&t.nd!==_pyr.stamp&&t.sp!==_pyr.stamp){t.sp=_pyr.stamp;out.push(t);} };
  /* a margin, then the whole planet at the coarsest level, so that however the globe is turned there is ground of this
     age (3.41), then closer and wider */
  // a tile past the room is left unmarked: marked as wanted, it kept its page for good and the globe never came to rest (3.45)
  add(L,0.12); round(1); add(L-1,0.5); add(L+1,-0.25); add(L,0.35); add(L-1,1.2); add(L+2,-0.36); if(L>2)add(L-2,2.5); if(L===2)round(2); add(L,0.8);
  return out.slice(0,room);
}
/* What the view needs, coarse levels first and the middle first. Toward the limb the ground is farther off and seen
   aslant, and takes a coarser level. More than cap, and the finest level stops short of the edges. */
function _pyrNeed(v,L,b,cap){
  const P=v.P, d0=Math.max(0.05,P.distanceTo(v.C)), out=[];
  for(let l=1;l<=L;l++)for(const t of pyrIn(l,v,b||v,0)){
    if(l>1&&!b){ const x=P.x-t.x, y=P.y-t.y, z=P.z-t.z, d=Math.sqrt(x*x+y*y+z*z), c=(t.x*x+t.y*y+t.z*z)/d; if(c<-t.rad)continue; if(pyrLevel(v.px*Math.max(0.05,d-t.rad)/d0/Math.sqrt(Math.min(1,Math.max(0.12,c+t.rad))))<l)continue; }
    if(out.length>=cap)return out; out.push(t);
  }
  return out;
}
/* How far behind the card is: the age of the oldest work it has not finished.
   Handed more than it can draw between two frames, it holds the page up
   and every tile comes later too (3.37). */
const _pyrQ=[];
function _pyrBehind(now){
  const gl=renderer.getContext(); while(_pyrQ.length&&gl.clientWaitSync(_pyrQ[0].s,0,0)!==gl.TIMEOUT_EXPIRED)gl.deleteSync(_pyrQ.shift().s);
  const ms=_pyrQ.length?now-_pyrQ[0].at:0; if(ms)_pt('behind',ms); return ms;
}
function _pyrFence(now){ const gl=renderer.getContext(); _pyrQ.push({s:gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE,0),at:now}); gl.flush(); }
/* After a frame: gather what the workers and the card have finished, and hand out the next work. */
function pumpPyramid(rawMs){
  _pyr.busy=false; if(_pyr.sheet)return;                 // a world map is being made (sheetFromGround)
  if(!_pyr.warm){ if(_pyr.warm===undefined)pyrWarm(); if(!_pyr.warm){_pyr.busy=pyrWanted();return;} }
  if(_pyr.failed&&!_stack)return;
  if(state.playing&&pyrHere()&&_bakeJob===null){pumpRoll(rawMs);return;}
  const v=_pyr.view, A=_pyr.ref; if(!A&&_pyr.wait&&pyrWanted())_pyr.busy=true; if(!pyrHere())_pyrIdle([]); if(!pyrWanted()||_bakeJob!==null||_surface.mode!=='full'||!v||!A)return;
  _pyrPace(rawMs); if(!_wg.asked&&_sq.get('gpuread')==='1')_wgInit();
  _finePump(); const p0=performance.now(); _pyrHarvest(rawMs);
  const now=performance.now(); _pt('harvest',now-p0); const L=pyrLevel(v.px), rest=now-(loop._sigAt||0)>400, H=_pyrAhead(v,now); _pyr.mark=_pyr.clock+1; _pyr.level=L;
  const sig=[A.id,L,v.px.toFixed(4),v.x0.toFixed(3),v.y1.toFixed(3),v.C.x.toFixed(5),v.C.y.toFixed(5),v.C.z.toFixed(5),rest,H.on].join();
  let want=_pyr.want;
  if(sig!==_pyr.sig||H.on){
    let keep=0; if(A.stay)for(const r of _refs)if(r.id===A.stay)for(const t of r.tiles.values())if(t.seen>=(_pyr.drawnAt||0))keep++;      // the carried ground in view keeps its pages while it stays (3.56)
    _pyr.sig=sig; _pyr.stamp=(_pyr.stamp||0)+1; const st=_pyr.stamp, need=_pyrNeed(v,L,null,Math.floor(_stack.cap*0.74)); _pyr.edge=1; for(const t of need){t.nd=st; if(A.stay)_pyr.edge=Math.min(_pyr.edge,t.x*v.C.x+t.y*v.C.y+t.z*v.C.z);} _pyr.need=need.length;
    if(H.on){
      /* first the coarsest level under all of it, then what will still be in view, each level from the middle of that view */
      want=[]; const La=Math.max(1,pyrLevel(v.px*H.q)), put=t=>{ if(t.sp!==st){t.sp=st;want.push(t);} }, X=H.sx||0, Y=H.sy||0;
      const mid=(T)=>T.map(t=>{const x=t.x*v.E.x+t.y*v.E.y+t.z*v.E.z-X, y=t.x*v.N.x+t.y*v.N.y+t.z*v.N.z-Y; return [x*x+y*y,t];}).sort((a,b)=>a[0]-b[0]).map(q=>q[1]);
      for(const t of need)if(t.L===1)put(t);
      for(let l=1;l<=Math.max(L,La);l++){ mid(l<=La?pyrIn(l,v,H.box,0):[]).forEach(put); if(H.q>0.8)mid(need.filter(t=>t.L===l)).forEach(put); }
      need.forEach(put); const most=Math.floor(_stack.cap*0.8); for(let k=most;k<want.length;k++)want[k].sp=0; if(want.length>most)want.length=most;      // one that is not asked for has no claim on a page (3.48)
    }else want=rest?need.concat(_pyrSpare(v,L,Math.max(0,Math.floor(_stack.cap*0.9)-need.length-keep))):need;
    /* RIGHT AFTER THE TIMELINE STOPS (3.41) the view still shows the ground of the age before, carried along, and looks whole.
       What it lacks is the ground round about, which a turn of the globe brings in: that goes first, then the coarsest level
       of the whole planet, and only then the same view over again at its own age.
       From 3.45 the same view comes second: the older ground stands until all of the new is there (_pyrRaise), and the far
       side of the planet held it up by seconds. */
    if(_refs.length&&want.length){ const [bare,rest]=_bareFirst(want.filter(t=>t.nd===st||H.on),A.age);
      if(rest.length){ const seen=new Set(bare), C=v.C, one=pyrLattice(1).filter(t=>!seen.has(t)).sort((a,b)=>(b.x-a.x)*C.x+(b.y-a.y)*C.y+(b.z-a.z)*C.z); for(const t of one)if(t.nd!==st)t.sp=st;      // asked for, or _pageFree() takes them as fast as they come
        want=[...new Set(bare.concat(rest,one,want))];
        /* No more than there are pages for. The ring of the coarsest level came on top of the spare ones, the last few never got a page, and since the work was never
           done the older ages never went, which kept the ring: the globe drew itself sixty times a second for good after every playback (3.49). */
        const most=Math.max(need.length,Math.floor(_stack.cap*0.9)-keep); for(let k=most;k<want.length;k++)if(want[k].nd!==st)want[k].sp=0; if(want.length>most)want.length=most; } }
    _pyr.want=want;
  }
  /* The sea floor's sheets under the whole view are sent for at once. Each parent asked when its own turn came, ninety at a
     time, and every ninety waited for theirs (3.45). */
  if(A.pf!==_pyr.stamp&&_fineRest()){ A.pf=_pyr.stamp; for(const q of want){ if(q.nd!==_pyr.stamp)break; if(q.L>1&&q.L<=PYR_CUT)_floorWait(_pyrTile(q)); } }
  const full=_pyrBehind(now)>PYR_LAG, p1=performance.now(); _pt('list',p1-now);
  _pyr.finer=_pyr.slow&&_pyr.left===0&&_fineRest();
  _pyr.spent=false; let left=full?1:_pyrWork(want,now); if(_pyr.spent&&_pyr.left===0)left=0;      // the view is whole and every page is taken: that is all there is room for
  A.done=_pyr.left===0; _pyrRaise(A,now);
  _pyr.busy=left>0||_pyr.dirty||!!_fine&&_fine.fly+_fine.up.length>0; if(_pyr.busy)_refineBusy=true; else if(rest&&_refs.length&&A.done&&!A.stay&&!A.rise){ for(const r of _refs)_refFree(r); _refs.length=0; _pyr.n++; }       // the whole planet is of this age now: the older ground can go
  const p2=performance.now(); _pt('steps',p2-p1); _pyrTrim(); _pt('trim',performance.now()-p2);
}
/* ALL AT ONCE (3.45). The tiles of a new age were shown as each was finished, so for seconds the picture was a patchwork of
   two ages, or of sharp squares in a blurred planet. Now they are held back. Where older ground stands over the view, it
   stands until the last needed tile is there, and then one dissolves into the other. Where there is none, the view sharpens
   evenly, a level at a time, each when all of it has come. What a pan brings in from outside the older ground is shown at
   once, and so is everything once the view has been whole. */
/* WHEN TIME STOPS THE PICTURE STAYS (3.56). Between two keyframes the resting globe is drawn from heights halfway between
   theirs, and a second after playback had stopped the mountains, lakes and snow of the moving picture were exchanged for
   others. So long as the view stands where it stood, the ground that was carried here stays on top, and the ground of the exact
   age lies under it and shows only where the other has gaps. Once the view has moved and that ground is whole, it rises. */
const _pose=()=>{ const c=renderer.domElement; return [...cam.matrixWorld.elements,...globe.matrixWorld.elements,...cam.projectionMatrix.elements,c.width,c.height,state.zoom,state.age]; };
function _stayEnd(){ const A=_pyr.ref; if(!A||!A.stay)return; A.stay=false; if(A.done){A.up=true;A.rise=performance.now();} _pyr.dirty=true; }
function _pyrStays(A,moving,Lv){
  if(moving){_mo.pose=_pose();return;} if(!A||A.k>=0)return;
  const q=_mo.pose, now=_pose(), same=!!q&&now.every((x,i)=>Math.abs(x-q[i])<2e-5);
  if(A.stay===undefined){ let r=null; for(const o of _refs)if(!o.below&&_refW(o)>0.01)r=o; const d=r?Math.abs(r.age-A.age):9;      // the ground on top, if it is no more than two keyframes (10 Myr) from its own age and as fine as the view
    A.stay=same&&!A.up&&!!r&&r.k>=0&&d<10.5&&d>1e-6&&r.w>=0.97*(r.up1||1)&&[...r.tiles.values()].some(t=>t.L>=Lv)&&r.id; }
  else if(A.stay&&!same){ A.seenWhole=A.done?(A.seenWhole||0)+1:0; if(A.seenWhole>2)_stayEnd(); }      // A.done is of the frame before: the view has just moved, so three in a row
}
function _pyrHolds(t,A){
  if(!A||A.up||A.stay)return false; if(A.k>=0)return false; if(A.cover)return _latOf(t).bv===true; return t.L>(A.lvS||0);      // ground made in playback shows at once, under the older (3.45.1)
}
function _pyrRaise(A,now){
  if(!A||A.k>=0||A.up||A.stay)return; A.cover=_refs.some(r=>r.w>0.85*(r.up1||1)); let lv=A.lvS||0, up=_pyr.left===0;
  if(now-A.born>(_pyr.slow?2500:7000))up=true;                                        // a slow machine shows what it has
  else if(!up&&!A.cover){ let m=99; for(const q of _pyr.want)if(q.nd===_pyr.stamp&&q.L<m){ const t=_pyr.tiles.get(q.id); if(!t||!t.img)m=q.L; } lv=Math.max(lv,m-1); }
  if(!up&&lv===(A.lvS||0))return;
  for(const t of A.tiles.values())if(t.img&&!(t.a>0)&&(up||t.L<=lv))t.born=now; A.lvS=lv; A.up=up; _pyr.dirty=true;
}
/* How many pixels a frame may draw. About 15 ms of the card on the Mac: a bigger burst in one frame is a hitch, and _pyrBehind() keeps it fed. */
const _pace={ms:20,n:0};
function _pyrPace(rawMs){
  const still=!state.playing&&performance.now()-(loop._sigAt||0)>250, m=_bigGpu?still?MACHINE.top?1.5e6:1e6:state.playing?6e5:4e5:1.5e5;      // nothing moves but the weather: a frame may take longer, and the ground is there sooner (3.41)
  if(rawMs>(still?55:30))_pyr.px=_pyr.px*0.75; else if(rawMs<(still?36:20))_pyr.px=_pyr.px*1.12; _pyr.px=Math.max(m,Math.min(still&&MACHINE.top?2.2e6:1.6e6,_pyr.px));
  /* In playback there is a date: the ground has to be whole half way to its age, where new crust comes into view. So much a frame as that takes and a quarter more, and
     never more than four tiles' worth, or six where no older ground stands under it; done as fast as the card could, it was ready ten million years early and every
     fifth frame took twice as long (3.46). */
  const R=_pyr.ref; if(state.playing&&R&&R.k>=0&&R.cover){ const one=TectonicCarve.N*TectonicCarve.N*1.3, due=R.first?3:Math.max(0.4,((DATA.timeline[R.k].age-state.age)*(state.dir<0?-1:1)-0.45*(R.far||0))/state.speed);
    _pace.ms+=(Math.min(60,Math.max(8,rawMs))-_pace.ms)*0.05; _pace.n=Math.max(1.3,Math.min(R.bare>3?6:4,(R.bare>3?2:1.25)*_pyr.left*_pace.ms/1000/due)); _pyr.px=Math.min(_pyr.px,one*_pace.n); } else _pace.n=0;
}
/* Go down the list as far as this frame allows. Returns how many are still to come; _pyr.left counts those the view needs. */
function _pyrWork(want,now){
  const st=_pyr.stamp; let room=_pyr.px, left=0, n=0, first=0; _pyr.pass=_pyr.clock;
  for(const q of want){
    const k=_pyrStep(q); n++; if(k<0)continue; left++; const nd=q.nd===st&&!_pyr.tiles.get(q.id).re; if(nd){ if(!_pyr.slow)first++; else{ const t=_pyr.tiles.get(q.id); if(!t||!t.img)first++; } }
    if(k>0){room-=k; if(room<=0)break;} if(_bq.full)break;
  }
  _batchRun();
  for(;n<want.length;n++)if(want[n].nd===st){ const t=_pyr.tiles.get(want[n].id); if(!t||!t.img)first++; }      // stopped short of them
  _pyr.left=first; if(first&&!_pyr.t0)_pyr.t0=now; if(!first&&_pyr.t0){_pyr.ms=now-_pyr.t0;_pyr.t0=0;}
  if(room<_pyr.px)_pyrFence(now); return left;
}
/* ================= THE CLOSE GROUND ON THE SCREEN (3.41) =================
   Until now finished tiles were laid into a window, a flat picture of the
   ground round the view, which the globe then read. The window was capped at
   16 million pixels and had margins, so on a large screen a pixel of it covered
   one and a half of the screen's; it was laid afresh, in a frame of its own,
   each time the view outran it; and for a moving timeline a difference picture
   of it was carried along, which covered only what had been in view.

   Now the tiles themselves are drawn, all in a few calls, straight into a
   picture the size of the screen (index__TVERT, index__TFRAG), every time the
   view or the tiles change. The globe's shader takes that picture pixel by pixel.

   Tiles belong to an age, a "ref". The one being made is _pyr.ref; when the age
   changes, all of its tiles, those outside the view too, go to _refs and are
   drawn where their crust has moved since, under the new ones. So the globe can
   be turned while time runs, and right after, and there is close ground all over. */
let _baseMat=null, _refN=0; const _refs=[], _lows=[], _gs={rt:null,scene:null,g:[],key:'',depth:null,cam:new THREE.Vector3(),top:new THREE.Vector2(0,1),mag:1,on:false,now:{low:null},nowKey:''};
function _refNew(o){ _pyr.tiles=new Map(); _pyr.sig=''; _pyr.want=[]; _pyr.left=1; return _pyr.ref=Object.assign({id:++_refN,tiles:_pyr.tiles,key:'',age:state.age,k:-1,T:null,fwd:null,low:null,lowKey:'',mk:'',it:0,n:0,done:false,snow:mat.uniforms.uSnowball.value,born:performance.now()},o); }
/* The ref in the making becomes one of the older ones, with every tile it has. */
function _refOld(){
  const A=_pyr.ref; if(!A)return; _pyr.ref=null; _pyr.jobs.clear(); _deep.length=0;
  const part=!A.up&&(A.k<0||A.cover);                            // left before its view was whole: what was held back stays unseen, or step after step laid loose squares over the ground that stood (3.45)
  A.below=part&&(A.k>=0||!!A.stay);                                         // and ground of playback that was not whole stays where it was, under the others
  for(const t of [...A.tiles.values()]){ _ghostDrop(t); _pxDrop(t); _parDrop(t); if(t.img&&part&&(!(t.a>0)||A.k<0&&A.cover&&_latOf(t).bv!==false))_pyrDrop(t); if(!t.img)A.tiles.delete(t.id); }
  if(!A.tiles.size||!CARRY_ON||!A.low){_refFree(A);}
  else{
    const T=TectonicCarve;                            // a corner counts where the tiles that meet there are all present
    for(const t of A.tiles.values()){ const R=T.rows(t.L), nc=T.cols(t.L,t.r); t.k=[1,1,1,1]; t.a=1;
      for(let j=0;j<4;j++){ const lo=(t.c+(j&1))/nc, r1=t.r+(j>>1); for(let i=0;i<4;i++){ const r=r1-(i>>1); if(r<0||r>=R)continue; const n=T.cols(t.L,r), c=((Math.floor(lo*n+(i&1?-1e-4:1e-4))%n)+n)%n; if(!A.tiles.has(t.L+'_'+r+'_'+c)){t.k[j]=0;break;} } } }
    for(let i=_refs.length-1;i>=0;i--)if(!_refs[i].tiles.size)_refFree(_refs.splice(i,1)[0]);      // one whose last tile has gone is not one of the four
    _refs.push(A); while(_refs.length>4)_refFree(_refs.shift()); _mo.took++;
  }
  _pyr.tiles=new Map(); _pyr.n++;
}
/* The broad tone of the world picture as it is bound now, to be kept with the ground drawn over it. */
function _lowBake(r){
  if(!_baseMat)_baseMat=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,extensions:{derivatives:true},uniforms:{...liteMat.uniforms,tile:{value:null},tileL:{value:null},uTileOn:{value:0},uWinDraw:{value:1}},
    vertexShader:'varying vec2 vUv;varying vec3 vVN;varying vec3 vVP;void main(){vUv=uv;vVN=vec3(0.0,0.0,1.0);vVP=vec3(0.0,0.0,-1.0);gl_Position=vec4(position.xy,0.0,1.0);}',fragmentShader:liteMat.fragmentShader});
  if(!r.low){ r.low=_lows.pop(); if(!r.low){ r.low=new THREE.WebGLRenderTarget(1024,512,{depthBuffer:false,stencilBuffer:false}); const x=r.low.texture; x.minFilter=x.magFilter=THREE.LinearFilter; x.generateMipmaps=false; x.wrapS=THREE.RepeatWrapping; x.colorSpace=THREE.NoColorSpace; } }
  const prev=renderer.getRenderTarget(), ac=renderer.autoClear; renderer.autoClear=false; _flat(_baseMat,r.low,0,0,1024,512); renderer.setRenderTarget(prev); renderer.autoClear=ac;
}
/* NO SQUARES (3.40). A tile used to fade in whole, so a pan met the edge of the
   ground already cut as a row of large squares, each one lit at its own moment.
   Now every corner has its own share, and it rises only when all the tiles that
   meet there have come: the front of the finer ground is a slope one tile wide,
   and a single tile among coarser ones never shows its outline. A neighbour
   outside the view counts as there once the view rests, since nothing waits
   for it. A share only ever rises. */
const _pyrTo=(t,now)=>{const A=_pyr.ref, k=Math.min(1,(now-t.born)/(A&&A.k>=0&&A.cover?1100:PYR_FADE)); return k*k*(3-2*k);};
function _pyrCorners(t,now,rest){
  const T=TectonicCarve, R=T.rows(t.L), nc=T.cols(t.L,t.r), me=_pyrTo(t,now); let all=true;
  if(!t.k)t.k=[0,0,0,0];
  for(let j=0;j<4;j++){
    let m=me; const lo=(t.c+(j&1))/nc, r1=t.r+(j>>1);
    if(m>t.k[j])for(let i=0;i<4&&m>0;i++){ const r=r1-(i>>1); if(r<0||r>=R)continue; const n=T.cols(t.L,r), c=((Math.floor(lo*n+(i&1?-1e-4:1e-4))%n)+n)%n; if(r===t.r&&c===t.c)continue;
      const q=latAt(t.L,r,c), o=_pyr.tiles.get(q.id); if(o&&o.img&&(o.a>0||!_pyrHolds(o,_pyr.ref)))m=Math.min(m,_pyrTo(o,now)); else if(!rest||q.nd===_pyr.stamp)m=0; }
    if(m>t.k[j])t.k[j]=m;
    if(t.k[j]<1)all=false;
  }
  t.a=all?1:Math.min(0.999,Math.max(t.k[0],t.k[1],t.k[2],t.k[3])); if(all)_ghostDrop(t);
}
function _gsInit(){
  _gs.scene=new THREE.Scene(); _gs.scene.matrixWorldAutoUpdate=false; const U=liteMat.uniforms;
  _gs.depth=new THREE.Mesh(globe.geometry,new THREE.ShaderMaterial({glslVersion:THREE.GLSL3,colorWrite:false,uniforms:{elevA:U.elevA,elevB:U.elevB,dispA:U.dispA,mixf:U.mixf,uDisp:U.uDisp,uMapProj:U.uMapProj,uWarp:U.uWarp},vertexShader:VERT,
    fragmentShader:'layout(location=0) out highp vec4 a;layout(location=1) out highp vec4 b;void main(){a=b=vec4(0.0);}'}));
  _gs.depth.frustumCulled=false; _gs.depth.matrixAutoUpdate=false; _gs.depth.renderOrder=-1; _gs.scene.add(_gs.depth);
  for(let i=0;i<12;i++){
    const G=new THREE.InstancedBufferGeometry(), P=new THREE.PlaneGeometry(1,1,16,16), A=(n,k)=>{const a=new THREE.InstancedBufferAttribute(new Float32Array(_stack.cap*k),k); a.setUsage(THREE.DynamicDrawUsage); G.setAttribute(n,a); return a;};
    G.setIndex(P.index); G.setAttribute('position',P.attributes.position); G.setAttribute('uv',P.attributes.uv); const a=[A('aRect',4),A('aK',4),A('aLay',1)]; G.instanceCount=0;
    const m=new THREE.ShaderMaterial({glslVersion:THREE.GLSL3,depthWrite:false,transparent:true,side:THREE.DoubleSide,blending:THREE.CustomBlending,blendEquation:THREE.AddEquation,blendSrc:THREE.SrcAlphaFactor,blendDst:THREE.OneMinusSrcAlphaFactor,blendSrcAlpha:THREE.OneFactor,blendDstAlpha:THREE.OneMinusSrcAlphaFactor,
      extensions:{derivatives:true},vertexShader:SHADERS.TVERT,fragmentShader:SHADERS.TFRAG,uniforms:{tiles:{value:_stack.tex},low:{value:null},lowN:{value:null},trc:{value:null},fwd:{value:null},elevA:U.elevA,elevB:U.elevB,dispA:U.dispA,mixf:U.mixf,uDisp:U.uDisp,uWarp:U.uWarp,uPair:U.uPair,uMov:{value:0},uStrict:{value:0},uW:{value:1},uMag:{value:1},uLoose:{value:0},trcO:{value:null},uOver:{value:0},uCamP:{value:_gs.cam},uTop:{value:_gs.top}}});
    const M=new THREE.Mesh(G,m); M.frustumCulled=false; M.matrixAutoUpdate=false; M.renderOrder=i; _gs.scene.add(M); _gs.g.push({M,G,a,m,key:''});
  }
}
/* One group of tiles, ready to be drawn. pick(t) says how a tile counts: 0 not at all. */
function _gsFill(i,ref,key,tiles,loose=0,share=1,over=null){
  const g=_gs.g[i], u=g.m.uniforms; g.M.visible=true;
  if(key===''||g.key!==key){ g.key=key; const T=TectonicCarve, [R,K,Y]=g.a; let n=0;
    for(const t of tiles()){ const w=t.w||(t.w=T.tileWin(t.L,t.r,t.c)); R.array.set([w.u,w.v,w.du,w.dv],n*4); K.array.set(t.k,n*4); Y.array[n]=(t.img-1)*(loose===2&&t.bv?-1:1)-(loose===2&&t.bv?1:0); n++; }
    g.G.instanceCount=n; for(const a of g.a){a.clearUpdateRanges();a.addUpdateRange(0,n*a.itemSize);a.needsUpdate=true;} }
  if(!g.G.instanceCount){g.M.visible=false;return;}
  const mv=ref.mov; u.uMov.value=mv?1:0; u.uW.value=ref.w*share; u.uLoose.value=loose; u.uOver.value=over&&over.mov&&over.T&&over.w>0.97?1:0; u.trcO.value=u.uOver.value?over.T.rt.texture:null; u.uMag.value=_gs.mag; u.uStrict.value=mv?ref.st:0; u.low.value=ref.low.texture; u.lowN.value=mv?_gs.now.low.texture:null; u.trc.value=mv?ref.T.rt.texture:null; u.fwd.value=mv?ref.fwd.texture:null;
}
/* A tile under four finer ones that all show is not drawn. */
function _under(tiles,t,top){
  if(t.L>=top)return false; const L=t.L+1, r=t.r*2, c=t.c*2;
  for(let i=0;i<4;i++){ const o=tiles.get(L+'_'+(r+(i>>1))+'_'+(c+(i&1))); if(!o||!o.img||o.a<1||(o.k&&(o.k[0]+o.k[1]+o.k[2]+o.k[3]<4)))return false; } return true;
}
const _sm=(a,b,x)=>{x=Math.min(1,Math.max(0,(x-a)/(b-a)));return x*x*(3-2*x);};
let _fwm=null;
function _fwMat(){ return _fwm||(_fwm=new THREE.ShaderMaterial({depthTest:false,depthWrite:false,vertexShader:FLAT_VERT,fragmentShader:SHADERS.FWFRAG,uniforms:{was:{value:null},trace:{value:null},drift:{value:null},uHave:{value:new THREE.Vector2()},uM:{value:0}}})); }
/* THE FIRST TIME (3.41). A shader is only half built when three.js has compiled it: the card finishes it at its first
   draw into each kind of picture, and stands still for that. The ones a first move in time would meet are drawn once
   here, a few pixels each, while the page is still starting. */
function _warmDraws(){
  const now=performance.now(), prev=renderer.getRenderTarget(), ac=renderer.autoClear; renderer.autoClear=false; _mvInit();
  const a=_traceRt(), b=_traceRt(); _flat(_mv.m,a,0,0,4,2); _flat(_fwMat(),b,0,0,4,2); _mv.pool.push(a,b); if(!_gs.scene)_gsInit();
  const rt=_gsTarget(64,64), g=_gs.g[0]; g.M.visible=true; g.G.instanceCount=1; g.m.uniforms.uMov.value=0; renderer.setRenderTarget(rt); renderer.render(_gs.scene,cam); rt.dispose(); g.G.instanceCount=0; g.key='';
  if(liteMat.uniforms.sheetA.value)_lowBake(_gs.now); _gs.nowKey='';
  renderer.setRenderTarget(prev); renderer.autoClear=ac; _pyr.warmDraws=Math.round(performance.now()-now);
}
function _gsTarget(W,H){
  const rt=new THREE.WebGLMultipleRenderTargets(W,H,2,{depthBuffer:true,stencilBuffer:false}), hf=renderer.extensions.has('EXT_color_buffer_float');
  rt.texture.forEach((x,i)=>{x.minFilter=x.magFilter=THREE.NearestFilter;x.generateMipmaps=false;x.colorSpace=THREE.NoColorSpace;x.type=i||!hf?THREE.UnsignedByteType:THREE.HalfFloatType;x.format=i?THREE.RGFormat:THREE.RGBAFormat;}); return rt;
}
/* ONE GROUND AT A TIME (3.42.1). While time runs, up to four older ages of ground lay in the stack besides the one being
   made, and all of them were drawn on every frame, each over the last: at the size of a large screen that was 24 to 47 ms of
   the card, for ground that nobody saw. A tile is left out now when newer ground, whole and at full strength, lies over the
   place its crust has gone to. The test goes by the plate under the tile, at five points of it, and is made once: when
   the older ground, the newer ground or the level of the view has changed. */
const _cq=new THREE.Quaternion();
function _tileSlots(r){                       // the plate under every tile of a ref, at the keyframe nearest to its age
  let k=r.k; if(k<0){ const f=frameAt(r.age); k=f.t<0.5?f.i:f.j; } r.sk=k; if(!_slotPxs.has(k)){ const e=TEXCACHE.get('p'+k); if(!(e&&e.bm))return false; }
  for(const t of r.tiles.values())if(t.sl===undefined){ _fv.copy(_latOf(t)); t.sl=_slotUnder(k,_fv); } return true;
}
function _tileOver(r,N,Lv){                   // the tiles of r that no ground of N hides
  if(!N.length)return null; if(!_tileSlots(r))return null;
  const G=TectonicCarve, Q=new Map(), out=new Set(), turn=(s,n)=>{ const id=s*8+N.indexOf(n); let q=Q.get(id); if(q===undefined){ const a=new THREE.Quaternion(); q=_crustTurn(r.sk,s,n.age,a)&&_crustTurn(r.sk,s,r.age,_cq)?a.multiply(_cq.invert()):null; Q.set(id,q); } return q; };
  const hid=(n,v)=>{ const y=Math.asin(Math.max(-1,Math.min(1,v.y)))/Math.PI+0.5, x=(Math.atan2(v.z,-v.x)/(2*Math.PI)+1)%1;
    for(let L=1;L<=Lv;L++){ const R=G.rows(L), a=Math.min(R-1,Math.floor(y*R)), nc=G.cols(L,a), t=n.tiles.get(L+'_'+a+'_'+Math.min(nc-1,Math.floor(x*nc))); if(t&&t.img&&t.k&&t.k[0]+t.k[1]+t.k[2]+t.k[3]>3.999)return true; } return false; };
  for(const t of r.tiles.values()){ if(!t.img||t.L>Lv)continue; let all=t.sl>=0; const nc=G.cols(t.L,t.r), R=G.rows(t.L);
    for(let i=0;i<5&&all;i++){ const lo=(t.c+[0.5,0.04,0.96,0.04,0.96][i])/nc*2*Math.PI, la=((t.r+[0.5,0.04,0.04,0.96,0.96][i])/R-0.5)*Math.PI, cl=Math.cos(la); let h=false;
      for(const n of N){ const q=turn(t.sl,n); if(!q)continue; _fv.set(-cl*Math.cos(lo),Math.sin(la),cl*Math.sin(lo)).applyQuaternion(q); if(hid(n,_fv)){h=true;break;} } all=h; }
    if(all)out.add(t); }
  return out;
}
function _refW(r){ const up=r.rise?Math.max(0.011,_sm(0,1100,performance.now()-r.rise)):1; r.up1=up; if(up>=1)r.rise=0; return r.w=up*(1-_sm(0.02,0.35,Math.abs(r.snow-mat.uniforms.uSnowball.value)))*Math.max(1-_sm(25,70,Math.abs(r.age-state.age)),0.6*(1-_sm(60,140,Math.abs(r.age-state.age))))*(state.playing&&r.T&&r.T.rough?1-_sm(8,16,Math.abs(r.age-state.age)):1); }      // a frozen sea's cracks are not the open sea's, and after a long jump today's Great Lakes are not Pangaea's (3.42.1; it was 150 to 600)
/* The older ground that still has something to show, oldest first. */
function _oldRefs(Lv,top){
  const out=[], N=top&&top.w>0.97?[top]:[], now=state.age, ord=[..._refs];
  /* of the ages on one side of the clock the nearest lies on top: played a second time, the folds of 15 Ma lay over the sea of 48 Ma (3.45.1) */
  for(const d of [-1,1]){ const at=[]; ord.forEach((r,i)=>{if((r.age<now?-1:1)===d)at.push(i);}); const q=at.map(i=>ord[i]).sort((a,b)=>Math.abs(b.age-now)-Math.abs(a.age-now)); at.forEach((i,k)=>{ord[i]=q[k];}); }
  for(let i=ord.length-1;i>=0;i--){ const r=ord[i]; if(_refW(r)<0.01||!r.low)continue;
    /* Ground made for an age that is still ahead has gaps, where its shore or its folds have yet to come, and the ground from
       behind fills them. Newer ground hides older only once the clock has reached it, or where both lie on one side (3.45.1;
       a whole region lost its detail in one frame when the ground ahead was done). */
    const H=N.filter(n=>Math.abs(n.age-now)<0.3||(r.age-now)*(n.age-now)>0&&Math.abs(n.age-now)<Math.abs(r.age-now));
    const key=r.n+':'+Lv+':'+H.map(n=>n.id).join(); if(r.hk!==key){ r.hk=key; r.hid=_tileOver(r,H,Lv); if(H.length&&!r.hid)r.hk=''; r.left=0; for(const t of r.tiles.values())if(t.img&&t.L<=Lv&&!(r.hid&&r.hid.has(t)))r.left++; }
    if(!r.left||!_refPlace(r))continue; out.unshift(r); if(r.w>0.97&&!r.below)N.push(r); }
  return out.sort((a,b)=>(b.below?1:0)-(a.below?1:0));
}
/* Where a ref's crust is now, and how much its ground still counts. False: nothing to draw. */
function _refPlace(r){
  const d=Math.abs(r.age-state.age); r.mov=!(d<1e-6&&_mo.pic.own); _refW(r);
  if(r.w<0.01||!r.low)return false; if(!r.mov){r.w=1;r.mk='';return true;}
  r.st=Math.max(0.001,_sm(1,6,d)); if(!_traceTo(r,_mo.pic.i))return false;
  const U=liteMat.uniforms, pair=U.uWarp.value>0.5?U.uPair.value:0, key=[_mo.pic.i,pair,_mv.mom,_mv.have[0],_mv.have[1],r.T.rough].join('|');
  if(key!==r.mk){r.mk=key;r.it=0;} if(r.it>=12)return true;
  /* the way forward is found from where it was a frame ago (index__FWFRAG), so a few more frames after time has stopped make it exact */
  const to=_traceRt(), m=_fwMat(), w=m.uniforms, prev=renderer.getRenderTarget(), ac=renderer.autoClear; w.uHave.value.set(pair,r.fwd?1:0); w.uM.value=(_frameNo%97)*2.399; w.was.value=r.fwd?r.fwd.texture:null; w.drift.value=pair>0?U.dispA.value:null; w.trace.value=r.T.rt.texture;
  renderer.autoClear=false; _flat(m,to,0,0,MV_W,MV_W/2); w.was.value=w.trace.value=null; renderer.setRenderTarget(prev); renderer.autoClear=ac;
  if(r.fwd)_mv.pool.push(r.fwd); r.fwd=to; r.it++; return true;
}
/* Before a frame: draw the tiles there are into the screen's own picture, if anything about them or the view has changed. */
function pyrWindow(){
  const U=liteMat.uniforms; U.uTileOn.value=0; _pyr.view=null; _gs.on=false;
  if(!pyrHere()||!_mo.pic||!_pyr.warm||globe.material!==liteMat||_pyr.sheet)return;
  if(!_stack){ if(_pyr.failed||!_stackInit())return; }
  if(!_gs.scene)_gsInit();
  cam.updateMatrixWorld(); globe.updateMatrixWorld();
  const v=pyrView(); if(!v)return; _pyr.view=v; const moving=timeMoving(), now=performance.now();
  if(!moving&&_surface.mode==='full'&&_bakeJob===null&&_mo.pic.own){ const k=pyrKey(), R=_pyr.ref; if(!R||R.key!==k){ const W=_pyr.wait||(_pyr.wait={age:null,at:0}); if(W.age!==state.age){W.age=state.age;W.at=now;}
    /* ONE START, NOT FIVE (3.41.1). Each small map of an age that landed after the first ones changed what a tile is, and all
       the ground made so far was begun again. It is begun once they are all here, or after a while with what there is, and
       then once more when the rest has come. Until then the ground of the age before stands in, where its crust has gone. */
    if(pairWhole(curFrame())||(now-W.at>PAIR_WAIT&&!(R&&R.k<0&&R.age===state.age))){ _refOld(); _refNew({key:k}); }
    else if(R&&!(R.k<0&&R.age===state.age)){ _refOld(); _pyr.left=1; } else if(!R)_pyr.left=1; } }
  const A=_pyr.ref;
  if(A&&A.k<0&&!moving){ const k=_picKey(); if(A.lowKey!==k){A.lowKey=k;_lowBake(A);A.n++;_pyr.dirty=true;} }
  /* A tile finer than this view calls for, cut ahead for a zoom that may come,
     is held back until the view gets there. Laid as they came they sharpened
     the middle of a resting picture a second after it had been finished (3.38).
     One already shown stays while the view draws back. */
  /* THE SHARE AT REST. Two levels half and half are softer than either, so once the zoom stands still the finer one takes over
     within half a second; when it moves out again the share glides back to what the zoom calls for; on the way in it never falls. A level that is being left goes
     only when its share has run out. */
  let Lv=pyrLevel(v.px), Lw=pyrLevelW(v.px,Lv), gliding=false;
  if(PYR_EASE!==1){ const d=Math.min(0.1,Math.max(0,now-(_gs.lt||now))/1000), was=_gs.L; _gs.lt=now;
    if(!(Math.abs(v.px-(_gs.lpx||0))<v.px*2e-4)){_gs.inw=v.px<_gs.lpx;_gs.lpx=v.px;_gs.lat=now;}
    const still=now-_gs.lat>200&&_glide.zoom===null; let to=still?1:_gs.inw&&was===Lv?Math.max(Lw,_gs.sh):Lw;
    if(was===Lv+1&&_gs.sh>0.03){ Lv=was; to=0; } else if(was!==Lv)_gs.sh=Lw;
    const r=d/(still?0.5:0.35); _gs.sh=still||_gs.sh>to?_gs.sh+Math.max(-r,Math.min(r,to-_gs.sh)):to; Lw=_gs.sh; gliding=Math.abs(to-Lw)>1e-3; }
  const Lu=Lw<1?Lv-1:Lv; _gs.top.set(TectonicCarve.tileWin(Lv,0,0).dv*1.3,Lw); if(_gs.L!==Lv){ for(const t of _pyr.tiles.values())if(t.img&&!(t.a>0)&&t.L>(_gs.L||0)&&t.L<=Lv)t.born=Lw<0.35?now-2000:now; _gs.L=Lv; _pyr.dirty=true; }      // the zoom itself brings them in, unless it jumped
  const held=t=>t.L>Lv&&!(PYR_EASE===1&&t.a>0&&t.L===Lv+1)||!(t.a>0)&&_pyrHolds(t,A);
  _pyrStays(A,moving,Lv); const stay=!!A&&A.k<0&&!!A.stay&&!moving, lift=!!A&&A.k<0&&!!A.rise;
  let more=_refs.some(r=>r.rise)||lift; const live=A&&_pyr.tiles.size&&A.low&&_refPlace(A), rest=now-(loop._sigAt||0)>120;
  if(_pyr.dirty&&live){ for(const t of _pyr.tiles.values())if(t.img&&t.a<1&&!held(t)){ _pyrCorners(t,now,rest); if(t.a<1)more=true; } }
  /* FROM BELOW (3.45.1). Ground in the making used to wait unseen until it was whole. It lies under the older ground now from
     its first tile on, so it shows only where the older has nothing left to say, and when it is whole it rises over it in a second. */
  const below=live&&(stay||A.k>=0&&!A.up&&A.cover), rise=!live?1:below?0:A.k<0?(lift?A.up1:1):A.up1; if(live&&rise<1&&!below)more=true;
  const whole=live&&A.done&&!more&&!_pyr.left&&!stay, old=_refs.length&&!(whole&&!A.mov)?_oldRefs(Lv,whole?A:null):[];
  if(gliding)more=true;
  /* anything new? */
  const W=renderer.domElement.width, H=renderer.domElement.height, e=[...cam.matrixWorld.elements,...globe.matrixWorld.elements,cam.fov,cam.aspect,W,H,U.uDisp.value], lean=U.uDisp.value>0&&state.gtilt>3;
  const step=_pyr.dirty&&now-(_pyr.laidAt||0)>14||old.some(r=>r.mov&&r.it<12)||(live&&A.mov&&A.it<12), pk=e.join()+'|'+old.map(r=>r.id+':'+r.n+':'+r.w.toFixed(3)+':'+r.mk).join()+'|'+(A&&live?A.id+':'+A.mk+':'+A.w+':'+rise:'')+'|'+U.mixf.value+'|'+(old.length||A&&A.mov?_picKey():'')+'|'+Lw.toFixed(3);
  if(step||pk!==_gs.key){
    if(step)_pyr.n++; if(_pyr.dirty)_pyr.laidAt=now; _pyr.dirty=more; _gs.key=pk; const st=++_pyr.laid; _pyr.drawnAt=st;
    if(!_gs.rt||_gs.rt.width!==W||_gs.rt.height!==H){ if(_gs.rt)_gs.rt.dispose(); _gs.rt=_gsTarget(W,H); }
    if(old.some(r=>r.mov)||live&&A.mov){ const k=_picKey()+_mv.mom; if(k!==_gs.nowKey){_gs.nowKey=k;_lowBake(_gs.now);} }
    for(const g of _gs.g)g.M.visible=false; let n=0; _gs.cam.copy(v.P); _gs.mag=Math.max(1,0.305/v.px/1.6);      // as close as the globe goes, even the finest level is magnified
    const sorted=T=>T.sort((a,b)=>a.L-b.L), base=Math.min(Lv,A&&A.L||Lv);
    /* Under a leaning camera the far ground needs a coarser level than the near. A tile is on top of the older ages as soon as
       it is as fine as the view asks for in ITS place: none of its four children is wanted. */
    const fine=t=>{ if(t.L>=base)return true; if(t.fs===_pyr.stamp)return t.fv; const q=_pyr.stamp, nn=(i,j)=>latAt(t.L+1,t.r*2+i,t.c*2+j).nd!==q; t.fs=q; return t.fv=A.k<0&&_latOf(t).nd===q&&nn(0,0)&&nn(0,1)&&nn(1,0)&&nn(1,1); };
    const act=top=>()=>{ const o=[]; for(const t of _pyr.tiles.values())if(t.img&&t.k&&(t.a>0.003||t.gh)&&!held(t)&&(top===null||fine(t)===top)&&!_under(_pyr.tiles,t,Lu)){t.seen=st; if(t.gh)o.push({L:t.L-0.5,r:t.r,c:t.c,w:t.gh.w||t.w,k:t.gh.k,img:t.gh.img}); o.push(t);} return sorted(o); };
    const lo=old.length?old[old.length-1]:null, far=r=>r.mov&&Math.abs(r.age-state.age)>3;
    if(lo&&far(lo))_gsFill(n++,lo,'l'+lo.id+':'+lo.hk+Lu,()=>sorted([...lo.tiles.values()].filter(t=>t.L<=Lv&&!(lo.hid&&lo.hid.has(t))&&!_under(lo.tiles,t,Lu))),1);
    for(const r of old)if(r.up1<1)_gsFill(n++,r,'u'+r.id+':'+r.hk+Lu,()=>sorted([...r.tiles.values()].filter(t=>t.L<=Lv&&!_under(r.tiles,t,Lu))),2,1/r.up1);
    if(live&&A.k<0&&rise<1)_gsFill(n++,A,'',act(null));
    if(live&&A.k>=0){ if(rise<1)_gsFill(n++,A,'',act(null),2,below?1:1/rise,lo); else if(far(A))_gsFill(n++,A,'',act(null),1); }
    if(live&&!below&&!lift)_gsFill(n++,A,'',old.length?act(false):act(null));
    for(const r of old){ for(const t of r.tiles.values())if(t.L<=Lv)t.seen=st; _gsFill(n++,r,'o'+r.id+':'+r.hk+Lu,()=>sorted([...r.tiles.values()].filter(t=>t.L<=Lv&&!(r.hid&&r.hid.has(t))&&!_under(r.tiles,t,Lu)))); }
    if(live&&old.length&&!below)_gsFill(n++,A,'',act(true),0,lift?rise:1);
    for(const o of _gs.scene.children){o.matrix.copy(globe.matrixWorld);o.matrixWorld.copy(globe.matrixWorld);} _gs.depth.visible=lean; for(const g of _gs.g)g.m.depthTest=lean;
    const prev=renderer.getRenderTarget(), ac=renderer.autoClear, cc=renderer.getClearColor(new THREE.Color()), ca=renderer.getClearAlpha(), ly=cam.layers.mask; cam.layers.enableAll(); renderer.setClearColor(0,0); renderer.autoClear=true; renderer.setRenderTarget(_gs.rt); renderer.render(_gs.scene,cam);
    renderer.setRenderTarget(prev); renderer.autoClear=ac; renderer.setClearColor(cc,ca); cam.layers.mask=ly; _gs.any=n>0;
  }
  if(!_gs.any)return;
  U.tile.value=_gs.rt.texture[0]; U.tileL.value=_gs.rt.texture[1]; U.uTileOn.value=1; _gs.on=true;
}
/* ================= THE TIMELINE IN MOTION (3.33) =================
   Two things used to happen the moment the age changed. The close ground was
   thrown away, since it belongs to one age, and came back over seconds once
   time stood still. And a drag of the slider, whose ages go by faster than
   their pictures load, was drawn from thumbnails 256 texels wide.

   Now the sheet material draws the globe whenever time moves, from three
   things. The world sheets, where the pair's are here. Until then the same
   pictures a quarter as wide (sheets1024/, about 60 KB each), which are fetched
   for every age in the background after the opening, nearest first, kept as
   files and decoded as the slider reaches them; a full sheet takes over from
   its small one in a quarter of a second. And THE CARRIED GROUND: what the last
   finished close view had over its world sheets, kept as a difference and laid
   over the moving picture where its plates have taken it (web/platetrack.json
   says which slot of one keyframe is which of the next). It fades over some
   tens of millions of years, as the ground it was drawn from goes out of date,
   and lies under the new tiles until they have come.

   In playback the ground ahead is cut and drawn while the globe moves, for a
   keyframe the clock has yet to reach, and takes over from the last in a slow
   blend, so close detail never runs out. ?carry=0 and ?roll=0 turn these off. */
const miniKeep=()=>_bigGpu&&!_lean?90:20, CARRY_ON=_sq.get('carry')!=='0', ROLL_ON=_sq.get('roll')!=='0';
const MINIS=new Map(); let _miniFiles=null, _miniBusy=0, _miniDec=0, _miniClock=0;
const _mo={at:-1e9,age:null,pic:null,lvl:new Map(),pk:1,busy:false,li:0,rollS:3,wait:0,log:[],took:0,rolled:0};
function timeMoving(){return state.playing||_scrubbing||performance.now()-_mo.at<160;}
async function loadMinis(){
  if(_sq.has('nominis')||!_BITMAPS)return;
  try{const m=await grab(MINI_BASE+'manifest.json?v='+SHEET_V,'json'); _miniFiles=m&&m.files||null; setTimeout(pumpMinis,1500);}catch(e){}
}
function pumpMinis(){
  if(!_miniFiles||document.hidden)return;                 // a hidden tab fetches nothing; visibilitychange takes it up again
  const n=DATA.timeline.length, lim=_lean||navigator.connection&&navigator.connection.saveData?20:n;
  while(_miniBusy<(_pairIn()?4:1)){                      // one at a time while the age on screen still waits for its own files (3.41.1)
    const c=curFrame().i; let i=-1;
    for(let d=0;d<lim&&i<0;d++)for(const k of [c+d,c-d])if(k>=0&&k<n&&!MINIS.has(k)&&_miniFiles[String(DATA.timeline[k].age)]){i=k;break;}
    if(i<0){ if(lim<n)setTimeout(pumpMinis,2000); return; }
    const m={blob:null,tex:null,busy:false,u:0}; MINIS.set(i,m); _miniBusy++;
    fetch(MINI_BASE+_miniFiles[String(DATA.timeline[i].age)]+'?v='+SHEET_V,{priority:'low'}).then(r=>{if(!r.ok)throw r.status;return r.blob();})
      .then(b=>{m.blob=b;_miniBusy--;pumpMinis();}).catch(()=>{_miniBusy--; setTimeout(()=>{MINIS.delete(i);pumpMinis();},8000);});
  }
}
/* The plate slots of every keyframe, 512 wide, 666 KB in all (build/build_slotpack.py): a drag passes ages whose own raster never comes. */
const SLOTS=new Map(); let _slotPack=null, _slotDec=0;
/* Every age's ice in one small picture (3.39, build/build_icefront.py), for the edge that travels between two ages. */
let _iceFront=null, _iceBend=null;
function iceClock(B,i,t){ const q=B&&B[i]; if(!q)return t; const x=Math.min(15.999,Math.max(0,t*16)), k=Math.floor(x), a=k?q[k-1]:0, b=k<15?q[k]:1; return a+(b-a)*(x-k); }
async function loadIceFront(){
  if(_sq.get('front')==='0'||!_BITMAPS)return;
  try{ const [r,j]=await Promise.all([grab('icefront.webp?v='+DATA_V,'blob'),grab('icefront.json?v='+DATA_V,'json')]); _iceBend=j; const bm=await createImageBitmap(r,{colorSpaceConversion:'none',premultiplyAlpha:'none',imageOrientation:'flipY'});
    const t=new THREE.Texture(bm,undefined,undefined,undefined,undefined,undefined,THREE.RedFormat); t.flipY=false; t.colorSpace=THREE.NoColorSpace; t.generateMipmaps=false; t.minFilter=t.magFilter=THREE.LinearFilter; t.unpackAlignment=1; t.needsUpdate=true;
    const c=document.createElement('canvas'); c.width=1024; c.height=512; const x=c.getContext('2d',{willReadFrequently:true}); x.drawImage(bm,0,0,1024,512); _iceCells=x.getImageData(0,0,1024,512).data; _iceFront=t; }catch(e){}
}
/* Is there ice on this window's sea at the age shown? Open sea has no ground to cut, but pack has its picture. */
let _iceCells=null;
function icySea(w){
  if(!_iceCells)return false; const f=curFrame();
  for(const n of f.i===f.j?[f.i]:[f.i,f.j])for(let a=0;a<=4;a++)for(let b=0;b<=4;b++){
    const u=((w.u+w.du*a/4)%1+1)%1, v=Math.min(0.999,Math.max(0,w.v+w.dv*b/4)), x=(n%16)*64+Math.floor(u*63.9), y=(15-(n>>4))*32+Math.floor(v*31.9);      // bm lies upside down
    if(_iceCells[(y*1024+x)*4]>78)return true; }      // a cell is five degrees wide and mean, so a coast can hide the pack beside it
  return false;
}
async function loadSlots(){
  if(typeof DecompressionStream==='undefined')return;
  try{ const r=await fetch(SLOT_URL+'?v='+DATA_V); if(!r.ok)return; const b=await r.arrayBuffer(), n=new DataView(b).getUint32(0,true); _slotPack={b,o:4+n,...JSON.parse(new TextDecoder().decode(new Uint8Array(b,4,n)))}; }catch(e){}
}
function slotAsk(i){                     // the texture, or null and it is unpacked for a later frame
  const s=SLOTS.get(i); if(s)return s.tex||null; const P=_slotPack, a=P&&P.at[String(DATA.timeline[i].age)]; if(!a||_slotDec>5)return null;
  const e={tex:null,px:null}; SLOTS.set(i,e); _slotDec++;
  new Response(new Blob([new Uint8Array(P.b,P.o+a[0],a[1])]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer().then(b=>{
    e.px=new Uint8Array(b); const t=new THREE.DataTexture(e.px,P.w,P.h,THREE.RedFormat,THREE.UnsignedByteType); t.minFilter=t.magFilter=THREE.NearestFilter; t.wrapS=THREE.RepeatWrapping; t.generateMipmaps=false; t.unpackAlignment=1; t.needsUpdate=true; e.tex=t;
    if(SLOTS.size>40){const f=curFrame(); for(const [k,v] of SLOTS)if(v.tex&&k!==f.i&&k!==i){v.tex.dispose();SLOTS.delete(k);break;}}
  }).catch(()=>{}).finally(()=>{_slotDec--;});
  return null;
}
function miniTex(i){const m=MINIS.get(i); return m&&m.tex||null;}
function miniAsk(i){
  const m=MINIS.get(i); if(!m)return; m.u=++_miniClock;
  if(!m.blob||m.tex||m.busy||_miniDec>=4)return;
  m.busy=true; _miniDec++;
  createImageBitmap(m.blob,{imageOrientation:'flipY',premultiplyAlpha:'none',colorSpaceConversion:'none'}).then(bm=>{
    const t=new THREE.Texture(bm); t.flipY=false; t.premultiplyAlpha=false; t.colorSpace=THREE.NoColorSpace; t.generateMipmaps=false;
    t.minFilter=t.magFilter=THREE.LinearFilter; t.wrapS=THREE.RepeatWrapping; t.wrapT=THREE.ClampToEdgeWrapping; t.needsUpdate=true;
    if(renderer.getContext().isContextLost()){bm.close();return;}      // nothing to hold it: asked for again when the card is back
    renderer.initTexture(t); bm.close(); m.tex=t;
    const held=[...MINIS.entries()].filter(e=>e[1].tex); if(held.length>miniKeep()){ const p=_mo.pic;
      const v=held.filter(e=>!(p&&(e[0]===p.i||e[0]===p.j))).sort((a,b)=>a[1].u-b[1].u)[0]; if(v){v[1].tex.dispose();v[1].tex=null;} }
  }).catch(()=>{m.blob=null;}).finally(()=>{m.busy=false;_miniDec--; if(!_miniDec)setTimeout(miniAhead,20);});
}
/* At rest a strong card unpacks the small pictures of forty keyframes either way, 2 MB each, so that a pull on the slider finds
   every age it passes and the land does not stand still and jump (3.42.1). */
function miniAhead(){
  if(!_bigGpu||_lean||_miniDec||timeMoving())return; const c=curFrame().i;
  for(let d=1;d<=40;d++)for(const k of [c-d,c+d]){ const m=MINIS.get(k); if(m&&m.blob&&!m.tex&&!m.busy){miniAsk(k);return;} }
}
/* Which pictures can stand for this age now: its own pair, or while the slider
   outruns them the nearest one held, within three keyframes. */
function choosePicture(f,rawMs){
  const n=DATA.timeline.length, has=i=>sheetReady(i)||!!miniTex(i);
  miniAsk(f.i); miniAsk(f.j);
  const v=f.i-_mo.li; _mo.li=f.i; slotAsk(f.i); if(v)slotAsk(Math.max(0,Math.min(n-1,f.i+v)));
  if(v||state.playing){ const s=state.playing?(state.dir<0?-1:1):Math.sign(v), far=Math.min(6,Math.max(1,Math.abs(v)));
    for(const k of [f.i+s*far,f.i+s*(far+1),f.i+s*2*far])if(k>=0&&k<n)miniAsk(k); }
  else { miniAsk(Math.max(0,f.i-1)); miniAsk(Math.min(n-1,f.j+1)); miniAhead(); }
  if(has(f.i)&&has(f.j)){_mo.wait=0;_mo.pic={i:f.i,j:f.j,t:f.t,own:true};return;}
  let b=-1,bd=4; for(const k of [...SHEETS.keys(),...MINIS.keys()])if(has(k)){const d=Math.min(Math.abs(k-f.i),Math.abs(k-f.j)); if(d<bd){bd=d;b=k;}}
  /* A jump to an age whose small picture is here but not yet unpacked: the last
     picture stays for the frame or two that takes. */
  const m=MINIS.get(f.i), t=performance.now();
  if(b<0&&_mo.pic&&m&&m.blob&&(!_mo.wait||t-_mo.wait<250)){_mo.wait=_mo.wait||t; _mo.pic={..._mo.pic,own:false,hold:true}; return;}
  _mo.wait=0; _mo.pic=b<0?null:{i:b,j:b,t:0,own:false};
}
function showPicture(f,rawMs){
  const L=liteMat.uniforms, p=_mo.pic||{i:f.i,j:f.j,t:f.t,own:true}, lv=new Map(), dt=Math.min(rawMs||16,60); let busy=false;
  for(const i of [p.i,p.j]){
    if(lv.has(i))continue; let v=1;
    if(!sheetReady(i))v=0; else if(miniTex(i)){ const o=_mo.lvl.get(i); v=o===undefined?1:Math.min(1,o+dt/260); }
    if(sheetReady(i)&&v<1)busy=true; lv.set(i,v);
    const S=SHEETS.get(i); if(S)S.u=++_sheetClock;
  }
  _mo.lvl=lv;
  const a=SHEETS.get(p.i), b=SHEETS.get(p.j), ra=sheetReady(p.i), rb=sheetReady(p.j);
  L.sheetA.value=ra?a.tex:null; L.sheetB.value=rb?b.tex:null; L.miniA.value=miniTex(p.i); L.miniB.value=miniTex(p.j); L.uFull.value.set(lv.get(p.i),lv.get(p.j));
  const sw=_sq.get('bicubic')==='0'?0:Math.min(ra?a.w:8192,rb?b.w:8192); L.uSheetPx.value.set(sw,sw/2);   // ?bicubic=0: plain bilinear (A/B)
  L.mixf.value=p.t; L.iceTex.value=_iceFront; L.uIceN.value.set(_iceFront&&p.i!==p.j?p.i:-1,p.j); L.uIceM.value=iceClock(_iceBend,p.i,p.t);
  const own=p.own&&_surface.mode==='full'&&_bound.eA===f.i&&_bound.eB===f.j;
  _mo.pk=own?Math.min(1,_mo.pk+dt/300):0; if(own&&_mo.pk<1)busy=true; L.uPair.value=_mo.pk;
  if(p.hold)busy=true;
  _mo.busy=busy;
}
function _picKey(){ const L=liteMat.uniforms, id=x=>x.value?x.value.id:-1;
  return [id(L.sheetA),id(L.sheetB),id(L.miniA),id(L.miniB),L.uFull.value.x,L.uFull.value.y,L.uPair.value,L.mixf.value,id(L.iceTex)].join(','); }
/* ---- where a plate's crust was ---- */
/* The turn that takes today's place of the crust to its place at keyframe k, in the sheets' own frame. */
function _slotTurn(k,s,q){ const r=((DATA.platerot.rot[String(DATA.timeline[k].age)]||[])[s])||[0,0,1,0], h=-r[3]/2, l=Math.hypot(r[0],r[1],r[2])||1, n=Math.sin(h)/l; return q.set(r[0]*n,r[2]*n,-r[1]*n,Math.cos(h)); }
/* The same for the crust that is in slot s at keyframe k, at any age. */
const _q1=new THREE.Quaternion(), _q2=new THREE.Quaternion();
function _crustTurn(k,s,age,out){
  const g=frameAt(age), T=DATA.platetrack, A=DATA.timeline; let c=k, d=s;
  while(c<g.i&&d>=0){d=(T.older[String(A[c].age)]||[])[d]??-1;c++;}
  while(c>g.j&&d>=0){d=(T.younger[String(A[c].age)]||[])[d]??-1;c--;}
  if(d<0)return false;
  _slotTurn(c,d,out); if(g.i===g.j)return true;
  const o=c===g.i?g.j:g.i, e=(T[c===g.i?'older':'younger'][String(A[c].age)]||[])[d]??-1; if(e<0)return true;
  out.slerp(_slotTurn(o,e,_q2),c===g.i?g.t:1-g.t); return true;
}
/* THE TRACE of a piece of carried ground (3.40): T.rt says, for every point of keyframe T.k, where its crust was at the
   age c.age when the ground was drawn. It is taken from keyframe to keyframe on the same drift the picture moves on. */
function _traceRt(){ return _mv.pool.pop()||_mvTarget(true); }
function _tracePass(n,to){ const u=_mv.m.uniforms, prev=renderer.getRenderTarget(), ac=renderer.autoClear; renderer.autoClear=false; u.uPass.value=n; _flat(_mv.m,to,0,0,MV_W,MV_W/2); u.drift.value=u.trace.value=u.wC.value=u.stepT.value=null; renderer.setRenderTarget(prev); renderer.autoClear=ac; }
function _traceStart(age){               // for ground drawn at `age`, before anything of a new age is bound
  _mvInit(); const g=frameAt(age), u=_mv.m.uniforms;
  if(g.i!==g.j&&_mv.mom!==g.i+':'+g.t)return null;                        // no drift was here for it: the plates' rotations will have to do
  const rt=_traceRt(); u.stepT.value=g.i===g.j?null:_mv.step.texture; u.uM.value=g.i===g.j?-1:1; _tracePass(3,rt); return {k:g.i,rt};
}
function _traceSlots(c,i){               // straight from the rotations, for keyframe i
  const tex=_bound.p===i?mat.uniforms.plateA.value:slotAsk(i); if(!tex||!DATA.platetrack.older)return false;
  const a=new THREE.Quaternion(), u=_mv.m.uniforms, Q=u.uTurn.value;
  for(let s=0;s<48;s++){ if(_crustTurn(i,s,c.age,a)){a.multiply(_slotTurn(i,s,_q1).invert());Q[s].set(a.x,a.y,a.z,Math.min(1,a.w));} else Q[s].set(0,0,0,2); }
  const rt=c.T?c.T.rt:_traceRt(); u.drift.value=tex; _tracePass(6,rt); c.T={k:i,rt,rough:true}; return true;
}
function _traceTo(c,i){
  _mvInit(); let T=c.T; if(T&&T.k===i)return true;
  if(!T||Math.abs(T.k-i)>5)return _traceSlots(c,i);
  const u=_mv.m.uniforms;
  while(T.k!==i){
    const up=T.k<i, w=_mvDrift(up?T.k:T.k-1); if(!w)return _traceSlots(c,i)||false;
    const rt=_traceRt();
    if(up){ const map=_traceRt(), z=u.uHave.value, prev=renderer.getRenderTarget(), ac=renderer.autoClear; renderer.autoClear=false;      // where each point of the older keyframe was at this one
      u.drift.value=u.elevA.value=u.stepT.value=null; u.wP.value=u.wC.value=u.wN.value=w.texture; z.set(0,0); u.uM.value=1; u.uPass.value=2; u.stepT.value=w.texture; _flat(_mv.m,map,0,0,MV_W,MV_W/2);
      renderer.setRenderTarget(prev); renderer.autoClear=ac; u.stepT.value=null; u.drift.value=map.texture; u.trace.value=T.rt.texture; _tracePass(4,rt); _mv.pool.push(map); }
    else { u.wC.value=w.texture; u.trace.value=T.rt.texture; _tracePass(5,rt); }
    _mv.pool.push(T.rt); T=c.T={k:T.k+(up?1:-1),rt,rough:T.rough}; _mv.key='';
  }
  return true;
}
/* The age is about to leave where it stood: the ground drawn for it goes along. Runs before anything of the new age is bound. */
function ageStep(){
  if(state.age===_mo.age)return;
  const first=_mo.age===null, was=_mo.age; _mo.age=state.age; _mo.at=first?-1e9:performance.now(); if(first)return;
  const A=_pyr.ref; for(const r of A?[A,..._refs]:_refs)if(!r.T&&Math.abs(r.age-was)<1e-6)r.T=_traceStart(r.age);
  if(A&&A.k<0)_refOld();
}
/* ---- the ground ahead, in playback ---- */
const _slotCv=document.createElement('canvas'), _slotPxs=new Map();      // a few keyframes at a time: the ground of several ages asks in turn, and one picture was read again for each (3.42.1)
function _slotUnder(k,p){              // the plate slot under p at keyframe k, read once a keyframe
  let px=_slotPxs.get(k);
  if(!px){ const e=TEXCACHE.get('p'+k); if(!(e&&e.bm))return -1; _slotCv.width=512; _slotCv.height=256; const g=_slotCv.getContext('2d',{willReadFrequently:true}); g.imageSmoothingEnabled=false; g.drawImage(e.bm,0,0,512,256); px=g.getImageData(0,0,512,256).data; _slotPxs.set(k,px); if(_slotPxs.size>10)_slotPxs.delete(_slotPxs.keys().next().value); }
  const u=(Math.atan2(p.z,-p.x)/(2*Math.PI)+1)%1, v=Math.asin(Math.max(-1,Math.min(1,p.y)))/Math.PI+0.5;
  return px[(Math.min(255,Math.floor(v*256))*512+Math.min(511,Math.floor(u*512)))*4];      // the bitmap is decoded south row first, as the texture is
}
/* One ref after another, each for a keyframe the clock has yet to reach, as far ahead as making one takes. The one in
   the making follows the view as it is turned, and is drawn from its first tile on. */
const _hq=new THREE.Quaternion();
/* Ground for every keyframe was a dissolve every 1.7 s at 3 Myr a second, each one drawn in haste a level or two coarser than
   the view at rest. A picture of the ground holds for 25 Myr, so a new one comes every ten or more, as fine as at rest, whole
   or not at all (3.45.1). */
const ROLL_MYR=10;
/* WHAT CRUST WILL PASS UNDER THE VIEW (3.45.1). Ground made for an age is looked at for some fifteen million years after it,
   and in that time India goes a whole screen north: made for what lay under the view when it was begun, it ran out half way
   and the picture went soft from 43 Ma on. So points across the view are asked which crust will be there, and the tiles that
   crust lies on at the age of the ground are the ones made. First the crust that is there a moment from now, where the ground in
   the making shows already, from below; then what comes at the age of the ground itself, and at five and ten million years on.
   Crust is found without the later maps: of every plate in the ground's own map, would its point lie on that plate? The
   plate of the point before is asked first. Each of the four goes from coarse to fine. Null while that map is not at hand. */
const _rollQ={key:'',slots:[],Q:[]}, ROLL_ON4=[-1,0,5,10];
function _rollNeed(v,k,L,dir){
  const T=DATA.timeline, G=TectonicCarve, K=T[k].age, n=T.length-1, top=Math.max(T[0].age,T[n].age), bot=Math.min(T[0].age,T[n].age); if(_slotUnder(k,v.C)<0)return null;
  let soon=state.age+dir*state.speed*0.8; if((K-soon)*dir<0)soon=K; soon=Math.round(soon); const key=k+' '+dir+' '+soon, c=_rollQ;
  if(c.key!==key){
    if(c.k!==k){ const px=_slotPxs.get(k), seen=new Set(); for(let i=0;i<px.length;i+=28)seen.add(px[i]); c.k=k; c.slots=[...seen]; c.own=c.slots.map(s=>{const q=new THREE.Quaternion();return _crustTurn(k,s,K,q)?q:null;}); }
    c.key=key; c.Q=ROLL_ON4.map(d=>{ const a=Math.max(bot,Math.min(top,d<0?soon:K+dir*d)); return c.slots.map((s,i)=>c.own[i]&&_crustTurn(k,s,a,_q1)?c.own[i].clone().multiply(_q1.invert()):null); }); }
  const step=0.45*Math.PI/G.rows(L), nx=Math.min(40,Math.max(4,Math.ceil((v.x1-v.x0)/step))), ny=Math.min(30,Math.max(4,Math.ceil((v.y1-v.y0)/step))), d0=Math.max(0.05,v.P.distanceTo(v.C)), pts=[], out=[], has=new Set();
  for(let j=0;j<=ny;j++)for(let i=0;i<=nx;i++){ const x=v.x0+(v.x1-v.x0)*i/nx, y=v.y0+(v.y1-v.y0)*j/ny, r=x*x+y*y; if(r>0.96)continue;
    const p=v.C.clone().multiplyScalar(Math.sqrt(1-r)).addScaledVector(v.E,x).addScaledVector(v.N,y); _tv.subVectors(v.P,p); const d=_tv.length(), up=p.dot(_tv)/d; if(up<-0.05)continue;
    pts.push([p,Math.min(L,pyrLevel(v.px*PYR_EASE*d/d0/Math.sqrt(Math.min(1,Math.max(0.12,up))))),r]); }
  let was=0; const N=c.slots.length;
  for(const Q of c.Q){ const lists=Array.from({length:L+1},()=>[]);
    for(const [p,l0,r0] of pts)for(let m=-1;m<N;m++){ const n=m<0?was:m; if(m===was||!Q[n])continue; _tv.copy(p).applyQuaternion(Q[n]); if(_slotUnder(k,_tv)!==c.slots[n])continue;
      was=n; const yy=Math.asin(Math.max(-1,Math.min(1,_tv.y)))/Math.PI+0.5, xx=(Math.atan2(_tv.z,-_tv.x)/(2*Math.PI)+1)%1;
      for(let l=l0;l>0;l--){ const nr=G.rows(l), r=Math.min(nr-1,Math.floor(yy*nr)), nc=G.cols(l,r), q=Math.min(nc-1,Math.floor(xx*nc)), id=l*1e8+r*2e4+q; if(has.has(id))break; has.add(id); lists[l].push([r0,latAt(l,r,q)]); }
      break; }
    for(const q of lists)out.push(...q.sort((a,b)=>a[0]-b[0]).map(x=>x[1])); if(out.soon===undefined)out.soon=out.length; }
  return out;
}
function pumpRoll(rawMs){
  if(!ROLL_ON||!CARRY_ON||!_mo.pic||!_stack||state.speed>30)return;
  const n=DATA.timeline.length, dir=state.dir<0?-1:1, now=performance.now(), T=DATA.timeline, v=_pyr.view; if(!v)return;
  _finePump(); _pyrPace(rawMs); _pyrHarvest(rawMs);
  let R=_pyr.ref; const f=curFrame(), e=dir>0?f.j:f.i, ahead=Math.max(1,Math.min(state.speed>5?4:6,Math.round(state.speed*_mo.rollS/5))), at=k=>Math.max(0,Math.min(n-1,k));
  let plan=at(e+dir*ahead); if(R&&R.k>=0)while(plan!==e&&(T[plan].age-T[R.k].age)*dir>Math.max(15,state.speed*5)&&(T[plan-dir].age-state.age)*dir>0)plan-=dir; let next=plan; _mo.next=plan; if(!(_sheetKindsResident(plan)&&sheetReady(plan)))for(let a=ahead-1;a>=0;a--){ const k=at(e+dir*a); if(_sheetKindsResident(k)&&sheetReady(k)){next=k;break;} }      // or the furthest one whose maps are here
  if(R&&R.k>=0&&!R.first&&(T[R.k].age-state.age)*dir<-8-state.speed*(_pyr.left<_pyr.need*0.5?3:0.8)){ _mo.log.push([T[R.k].age,'late',_pyr.left,Math.round(now-R.born)]); _mo.rollS=Math.min(12,_mo.rollS+1.5); _mo.free0=now; _refOld(); R=null; }      // the clock has passed it by
  if(R&&R.k>=0&&(T[R.k].age-T[plan].age)*dir>30){ _refOld(); R=null; _mo.free0=now; }      // the clock was moved back from it: the old goal counted as still ahead, and the ground stayed soft all the way there (3.46)
  if(!R||R.k<0||(R.first&&now-R.first>60&&(T[next].age-T[R.k].age)*dir>=ROLL_MYR)){           // the last one goes on rising among the older (_refW)
    if(!_sheetKindsResident(next)||!sheetReady(next)||_refs.some(r=>Math.abs(r.age-T[next].age)<1&&_pyr.left===0))return;
    if(next!==plan&&(T[next].age-state.age)*dir<Math.min(16,state.speed*2.5)&&now-Math.max(_mo.play0||0,_mo.free0||0,R&&R.first||0)<1500)return;      // ground for an age that will have gone by when it is done is not worth starting; the maps of the one it is planned for are on their way
    if(R)_refOld(); R=_refNew({k:next,age:T[next].age,key:'roll'+next,T:_traceStart(T[next].age),far:Math.abs(T[next].age-state.age)});
    const U=liteMat.uniforms, S=SHEETS.get(next); bindStill(next); R.snow=mat.uniforms.uSnowball.value;
    U.sheetA.value=U.sheetB.value=S.tex; U.uSheetPx.value.set(S.w,S.w/2); U.uFull.value.set(1,1); U.uPair.value=1; _lowBake(R);              // showPicture() puts the pair on screen back before the next frame
  }
  if(_pyrBehind(now)>PYR_LAG)return;
  if(!R.want||now-R.at>70){
    /* the view, where its crust is at that age */
    const s=_bound.p>=0?_slotUnder(_bound.p,v.C):-1, w={...v,C:v.C.clone(),E:v.E.clone(),N:v.N.clone(),P:v.P.clone()};
    if(s>=0&&_crustTurn(_bound.p,s,T[R.k].age,_hq)&&_crustTurn(_bound.p,s,state.age,_q1)){ _hq.multiply(_q1.invert()); for(const x of [w.C,w.E,w.N,w.P])x.applyQuaternion(_hq); }
    const m=0.08, gx=(v.x1-v.x0)*m, gy=(v.y1-v.y0)*m; w.x0-=gx; w.x1+=gx; w.y0-=gy; w.y1+=gy;
    /* as fine as there is time and room for: two of these are in the stack at once */
    const cap=Math.floor(Math.min(_stack.cap*0.42,Math.max(_bigGpu?260:90,(_mo.rate||100)*(state.speed>5?4:5)))); let L=pyrLevel(v.px*PYR_EASE); const lv=L, set=R.Lv===lv; if(set)L=Math.min(L,R.Lc);
    /* asked again only when the view or the clock has gone on a little: the asking is a millisecond */
    const qk=[L,lv,Math.round(state.age),R.id].join()+[v.C.x,v.C.y,v.C.z,v.x0,v.y1].map(x=>Math.round(x*400)).join(), ask=()=>_rollNeed(v,R.k,L,dir)||_pyrNeed(w,L,null,9999); let need;
    if(R.nk===qk&&R.nl)need=R.nl; else { need=ask(); while(!set&&L>1&&need.length>cap*1.15){L--;need=ask();} if(need.length>cap)need.length=cap; R.nk=qk; R.nl=need; } R.Lv=lv; R.Lc=L;      // chosen once for a ground: with the pace of the moment it went to and fro between two levels and made both (3.45.1)
    const st=_pyr.stamp=(_pyr.stamp||0)+1; for(const t of need)t.nd=st; R.L=_pyr.level=L; R.at=now; _pyr.need=need.length;
    /* and first of all what no older ground shows: where the view has been turned to */
    const all=_bareFirst(need,T[R.k].age), ns=need.soon??need.length, head=new Set(need.slice(0,ns)), bare=all[0].filter(t=>head.has(t)), rest=all[1].filter(t=>head.has(t)).concat(need.slice(ns));
    R.bare=bare.length; R.want=bare.concat(rest,_pyrSpare(w,L,Math.max(0,cap-need.length)));
  }
  if(!R.want.some(q=>{const t=_pyr.tiles.get(q.id);return !t||!t.img;})){_pyr.left=0;R.done=true;}
  else{ const d0=_pyr.drawn; bindStill(R.k); _pyr.mark=_pyr.clock+1; _pyr.finer=false; _pyrWork(R.want,now); _pyrTrim(R.want); const r=(_pyr.drawn-d0)*1000/Math.max(8,rawMs); if(!_pace.n||_pace.n>=4||r>_mo.rate||_pyr.flight>=_afloat()-1)_mo.rate=(_mo.rate||100)+(r-(_mo.rate||100))*0.02; /* what the card can do, so not while it is held back */ R.done=_pyr.left===0; }                                                         // bindTextures() puts the pair on screen back before the next frame
  if(!R.up){ R.cover=_refs.some(r=>r.w>0.85*(r.up1||1)); if(_pyr.left===0||!R.cover){ R.up=true; if(R.cover)R.rise=now; for(const t of R.tiles.values())if(t.img&&!(t.a>0))t.born=now; _pyr.dirty=true; } }
  if(R.done&&!R.first){ R.first=now; _mo.rolled++; _mo.rollS=Math.max(1.2,Math.min(12,Math.min((now-R.born)/1000,1.4*_pyr.need/Math.max(40,_mo.rate||100))+1.6));      /* the time it would have taken in haste */ _mo.log.push([T[R.k].age,_pyr.need,R.L,Math.round(now-R.born),+state.age.toFixed(1)]); if(_mo.log.length>30)_mo.log.shift(); }
}
/* Two lists: the tiles whose place no older ground shows, and those it does. The older ground is looked up where this
   crust lay at its age, by the plate under the middle of the view; the answer is kept with the tile (3.41). */
function _bareFirst(list,age){
  const v=_pyr.view, s=_bound.p>=0&&v?_slotUnder(_bound.p,v.C):-1; if(s<0||!_refs.length)return [list,[]];
  const G=TectonicCarve, key=[_pyr.ref?_pyr.ref.id:0,_bound.p,s].concat(_refs.filter(r=>r.w>0.85*(r.up1||1)).map(r=>r.id)).join(), bare=[], rest=[]; let Qs=null;
  for(const t of list){
    if(t.bk!==key){
      if(!Qs)Qs=_refs.filter(r=>r.w>0.85*(r.up1||1)).map(r=>{const q=new THREE.Quaternion(); return _crustTurn(_bound.p,s,r.age,q)&&_crustTurn(_bound.p,s,age,_q1)?[r,q.multiply(_q1.invert())]:null;}).filter(x=>x);
      let has=false; for(const [r,q] of Qs){ _tv.set(t.x,t.y,t.z).applyQuaternion(q); const nr=G.rows(t.L), y=Math.min(nr-1,Math.floor((Math.asin(Math.max(-1,Math.min(1,_tv.y)))/Math.PI+0.5)*nr)), nc=G.cols(t.L,y), x=Math.min(nc-1,Math.floor(((Math.atan2(_tv.z,-_tv.x)/(2*Math.PI)+1)%1)*nc)); if(r.tiles.has(t.L+'_'+y+'_'+x)){has=true;break;} }
      t.bk=key; t.bv=has;
    }
    (t.bv?rest:bare).push(t);
  }
  return [bare,rest];
}
/* The fourth plane: the real ground of 3.32, laid over the same window by the
   terrain shader itself (uCarveIn 3 to 5), which has the pieces on the atlas's
   unit for that one draw. Without them the plane says "no change". */
let _groundTex=null, _iceTex=null, _sandTex=null, _floorTex=null, _closeTex=null;
if(+(_sq.get('ground')??1)>0){
  // and the real ice of 3.39, on a unit of its own; the plane waits for both
  const lib=f=>grab('imagery/'+f+'?v='+IMAGERY_V,'blob')
    .then(b=>createImageBitmap(b,{colorSpaceConversion:'none',premultiplyAlpha:'none',imageOrientation:'flipY'})).then(bm=>{
      const t=new THREE.Texture(bm); t.flipY=false; t.colorSpace=THREE.NoColorSpace; t.wrapS=t.wrapT=THREE.ClampToEdgeWrapping;
      t.minFilter=THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=true; t.needsUpdate=true; return t; });
  Promise.all([lib('ground.webp'),lib('ice.webp'),lib('desert.webp')]).then(t=>{[_groundTex,_iceTex,_sandTex]=t; return _lean?null:lib('close.webp');}).then(t=>{ if(t){renderer.initTexture(t);_closeTex=t;} })
    .catch(e=>{ if(_sandTex)_closeTex=undefined; console.warn('ground pieces',e.message); });      // without them the finest level is 5
}
/* The real sea floor (3.42): two maps of how today's floor slopes, the library of pieces for crust that is gone, and
   how old the crust is today. Grey pictures, one byte a pixel on the card. About 11 MB, asked for after the rest. */
function floorLoad(){
  if(floorLoad.on||!(mat.uniforms.uFloor.value.x>0)||_lean)return; const me=floorLoad.on={};
  const big=renderer.capabilities.maxTextureSize>=8192, one=(src,o,wrap)=>grab(src,'blob').then(b=>createImageBitmap(b,Object.assign({colorSpaceConversion:'none',premultiplyAlpha:'none',imageOrientation:'flipY'},o))).then(bm=>{
    const t=new THREE.Texture(bm); t.flipY=false; t.colorSpace=THREE.NoColorSpace; if(!wrap[1])t.format=THREE.RedFormat; t.wrapS=wrap[0]?THREE.RepeatWrapping:THREE.ClampToEdgeWrapping; t.wrapT=THREE.ClampToEdgeWrapping;
    t.minFilter=wrap[1]?THREE.LinearFilter:THREE.LinearMipmapLinearFilter; t.magFilter=THREE.LinearFilter; t.generateMipmaps=!wrap[1]; t.unpackAlignment=1; t.onUpdate=()=>{bm.close&&bm.close();}; t.needsUpdate=true; return t; });
  const q=f=>'imagery/'+f+'?v='+IMAGERY_V, s=big?{}:{resizeWidth:4096,resizeHeight:2048,resizeQuality:'high'};
  Promise.all([one(q('floor_e.webp'),s,[1,0]),one(q('floor_n.webp'),s,[1,0]),one(q('floorlib.webp'),{},[0,0]),one(fieldSrc('phan_0000_o.webp'),{},[1,1])]).then(t=>{ if(floorLoad.on!==me){for(const x of t)if(x.image.close)x.image.close();return;} for(const x of t)renderer.initTexture(x); _floorTex=t; }).catch(e=>console.warn('sea floor',e.message));      // the card was lost meanwhile and they are on their way again
}
/* The floor at one minute (3.42), web/floor/: 124 sheets of 22.5 degrees, about 340 KB each, fetched as the view comes near
   the crust they belong to, at any age that still has it. Twenty-four stay on the card, each on two pages. A tile waits for its
   sheets a few seconds at most, with the coarser ground on the screen, and is drawn from the 4.9 km map if they do not come. */
let _fine=null; const FINE_N=24, FINE_W=1360;
function _fineInit(){
  if(_fine)return _fine; const gl=renderer.getContext(), h=gl.createTexture(), st=renderer.state; st.activeTexture(gl.TEXTURE0); st.bindTexture(gl.TEXTURE_2D_ARRAY,h);
  gl.texStorage3D(gl.TEXTURE_2D_ARRAY,1,gl.R8,FINE_W,FINE_W,FINE_N*2); for(const [k,v] of [[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D_ARRAY,k,v); st.unbindTexture();
  const tex=new THREE.DataArrayTexture(null,FINE_W,FINE_W,FINE_N*2); tex.version=0; const q=renderer.properties.get(tex); q.__webglTexture=h; q.__webglInit=true;
  _fine={tex,h,on:new Map(),free:Array.from({length:FINE_N},(_,i)=>i),got:null,up:[],n:0,fly:0};
  const F=_fine; grab('floor/index.json?v='+IMAGERY_V,'json').then(j=>{F.got=new Set(j.have);}).catch(e=>{F.got=new Set();console.warn('sea floor sheets',e.message);}); return F;
}
/* The sheets under a tile: where its crust is today, at nine points of it. */
const _fq=new THREE.Quaternion(), _fv=new THREE.Vector3();
const _groundAge=()=>_pyr.ref?_pyr.ref.age:state.age;                // in playback the ground is made for a keyframe ahead of the clock (3.42.1)
function _fineOf(t){
  if(t.L<2)return null; const A=_groundAge(), f=frameAt(A), key=A; if(Math.abs(A)>220)return null; if(t.fk===key)return t.fS;     // none of today's floor is left that far off: no sheets to fetch (3.44)
   const T=TectonicCarve, nc=T.cols(t.L,t.r), R=T.rows(t.L), S=new Map();
  for(let j=0;j<3;j++)for(let i=0;i<3;i++){
    const lo=(t.c+i/2)/nc*2*Math.PI, la=((t.r+j/2)/R-0.5)*Math.PI*0.9999; _fv.set(-Math.cos(la)*Math.cos(lo),Math.sin(la),Math.cos(la)*Math.sin(lo));
    if(Math.abs(A)>0.5){ const s=_slotUnder(f.i,_fv); if(s<0||!_crustTurn(f.i,s,A,_fq))continue; _fv.applyQuaternion(_fq.conjugate()); }
    const u=(Math.atan2(_fv.z,-_fv.x)/(2*Math.PI)+1)%1, v=Math.asin(Math.max(-1,Math.min(1,_fv.y)))/Math.PI+0.5, c=Math.min(15,Math.floor(u*16)), r=Math.min(7,Math.floor((1-v)*8)); S.set(r+'_'+c,{id:r+'_'+c,r,c});
  }
  t.fk=key; return t.fS=[...S.values()].slice(0,8);
}
function _fineReady(t){
  const S=_fineOf(t); if(!S||!S.length)return true; const F=_fineInit(), now=performance.now(); if(!t.fw)t.fw=now; let all=true; if(!F.got)return false;
  for(const s of S){ if(!F.got.has(s.id))continue; let e=F.on.get(s.id); if(e&&e.bad&&now-e.when>30000){F.on.delete(s.id);e=null;}
    if(!e){ if(!F.free.length){ let o=null; for(const [id,x] of F.on)if(x.ok&&(!o||x.used<F.on.get(o).used))o=id; if(!o||now-F.on.get(o).used<400){all=false;continue;} F.free.push(F.on.get(o).at); F.on.delete(o); }
      e={ok:false,bad:false,at:F.free.pop(),used:now}; F.on.set(s.id,e); const cut=(b,x)=>createImageBitmap(b,x,0,FINE_W,FINE_W,{colorSpaceConversion:'none',premultiplyAlpha:'none',imageOrientation:'flipY'}), me=e;
      F.fly++; fetch('floor/'+s.id+'.webp?v='+IMAGERY_V).then(r=>{if(!r.ok)throw new Error(r.status);return r.blob();}).then(b=>Promise.all([cut(b,0),cut(b,FINE_W)])).then(bm=>{F.up.push([me,bm]);}).catch(()=>{me.bad=true;me.when=performance.now();F.free.push(me.at);}).finally(()=>{F.fly--;}); }      // a sheet that failed gives its place back and is asked for again after a while (3.44)
    e.used=now; if(!e.ok&&!e.bad)all=false; }
  return all;
}
/* NOTHING WAITS FOR THE SEA'S FLOOR (3.42.1). Every tile used to stand by for its sheets, up to five seconds, and while time
   ran new ones were called for at every age: the ground came late and the cut tiles piled up in memory. Now a tile is drawn
   with the floor there is. While nothing moves the finer sheets are fetched, and open sea is drawn once more with them;
   only a tile with a coast in it, whose ground is let go once drawn, waits, and for under a second. */
const _fineRest=()=>!timeMoving()&&performance.now()-(loop._sigAt||0)>250;
function _floorWait(t){                       // true: sheets this tile should have are not on the card yet
  if(!_fineRest()){ const S=_fineOf(t); if(!S||!S.length)return false; if(!_fine)return true; const now=performance.now(); let w=false; for(const s of S){ const e=_fine.on.get(s.id); if(e){e.used=now; if(!e.ok&&!e.bad)w=true;} else if(!_fine.got||_fine.got.has(s.id))w=true; } return w; }
  return !_fineReady(t);
}
function _fineBad(t){ const S=_fine&&_fineOf(t); return !!S&&S.some(s=>{const e=_fine.on.get(s.id);return !!e&&e.bad;}); }      // one of its sheets failed: the tile stays rough, and is drawn again once a later try succeeds (3.44)
/* One sheet a frame onto the card. */
function _finePump(){
  const F=_fine; if(!F||!F.up.length)return; const [e,bm]=F.up.shift(), gl=renderer.getContext(), st=renderer.state; st.activeTexture(gl.TEXTURE0); st.bindTexture(gl.TEXTURE_2D_ARRAY,F.h);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL,false); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,false); gl.pixelStorei(gl.UNPACK_ALIGNMENT,1); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE);
  bm.forEach((b,i)=>{ gl.texSubImage3D(gl.TEXTURE_2D_ARRAY,0,0,0,e.at*2+i,FINE_W,FINE_W,1,gl.RED,gl.UNSIGNED_BYTE,b); b.close&&b.close(); }); st.unbindTexture(); e.ok=true; F.n++;
}
let _grMat=null;
/* Draw the ground of an equirect window through the terrain material, flat and
   unlit by the globe, into `rt`: the pyramid's tiles and the carving's inputs
   both come from here. `scissor` is [y0,rows] or null for all of it. */
function drawWindow(rt,W,scissor,last){
  const u=mat.uniforms, keep=[u.uMapProj.value,u.uDisp.value,u.uTime.value];
  u.uMapProj.value=2.0; u.uDisp.value=0.0; u.uTime.value=777.0;
  const kids=[globe,atmo,starfield,clouds,mapClouds,mapMesh], vis=kids.map(o=>o.visible);
  for(const o of kids)o.visible=false; mapMesh.visible=true;
  const pm=mapMesh.material, ps=mapMesh.scale.clone(), pp=mapMesh.position.clone(); mapMesh.material=mat; mapMesh.scale.set(1,1,1);
  orthoCam.left=W.u-0.5;orthoCam.right=W.u+W.du-0.5;orthoCam.bottom=W.v-0.5;orthoCam.top=W.v+W.dv-0.5;orthoCam.updateProjectionMatrix();
  orthoCam.layers.enableAll();
  const prev=renderer.getRenderTarget(), ac=renderer.autoClear;
  rt.scissorTest=!!scissor; if(scissor)rt.scissor.set(0,scissor[0],rt.width,scissor[1]); rt.viewport.set(0,0,rt.width,rt.height);
  renderer.setRenderTarget(rt); renderer.autoClear=false; renderer.clear();
  const wraps=[-1,0,1].filter(k=>W.u<k+1&&W.u+W.du>k);      // the window may cross the date line
  wraps.forEach((k,i)=>{rt.texture.generateMipmaps=!!last&&i===wraps.length-1; mapMesh.position.set(k,0,0); renderer.render(scene,orthoCam);});
  rt.scissorTest=false; renderer.setRenderTarget(prev); renderer.autoClear=ac;
  mapMesh.material=pm; mapMesh.scale.copy(ps); mapMesh.position.copy(pp); kids.forEach((o,i)=>{o.visible=vis[i];});
  u.uMapProj.value=keep[0]; u.uDisp.value=keep[1]; u.uTime.value=keep[2];
}
/* Draw the scene with `camera`: through the cache when it applies, directly
   otherwise. `weather` is loop()'s weatherMoving. */
/* THE CLOUDS ON A LARGE SCREEN (3.41). On 17 million pixels the two cloud shells took 16 ms of the 19 a frame cost, on
   every frame of a pan or a zoom, and left the card no time to make ground. Clouds have no edge finer than two pixels
   of such a screen, so they are drawn at half its width and laid over the planet; and while the view rests, every
   second frame, since the weather moves slowly. */
const _air2={rt:null,q:null,key:'',n:0};
/* ONE WAY TO DRAW THEM (3.42.1). While the view moved they were drawn at half width, and full width again the moment it
   rested: at each start and stop of a drag every cloud changed its grain. _cloudsApart() now lays them over the kept
   ground too. */
function _cloudsApart(camera,W,H,kept){
  if(W*H<5e6||!(clouds.visible||mapClouds.visible||cloudShadow.visible))return false;
  const q=state.playing&&W*H>1e7?3:2, w=Math.ceil(W/q), h=Math.ceil(H/q);      // drawn anew in every frame of playback, they were what filled the card (3.46)
  if(!_air2.rt||_air2.rt.width!==w||_air2.rt.height!==h){ if(_air2.rt)_air2.rt.dispose(); const t=_air2.rt=new THREE.WebGLRenderTarget(w,h,{depthBuffer:false,stencilBuffer:false}), x=t.texture; x.minFilter=x.magFilter=THREE.LinearFilter; x.generateMipmaps=false; x.colorSpace=THREE.NoColorSpace; _air2.key=''; }
  if(!_air2.q)_air2.q=new THREE.Mesh(new THREE.PlaneGeometry(2,2),new THREE.ShaderMaterial({depthTest:false,depthWrite:false,transparent:true,blending:THREE.CustomBlending,blendSrc:THREE.OneFactor,blendDst:THREE.OneMinusSrcAlphaFactor,uniforms:{tex:{value:null}},vertexShader:FLAT_VERT,
    fragmentShader:'precision highp float;uniform sampler2D tex;varying vec2 vUv;void main(){gl_FragColor=texture2D(tex,vUv);if(gl_FragColor.a<0.002)discard;}'}));
  const e=[...camera.matrixWorld.elements,...camera.projectionMatrix.elements,...clouds.matrixWorld.elements,clouds.visible,mapClouds.visible,clouds.material.uniforms.uCloud.value,state.age].join(), ac=renderer.autoClear;
  if(e!==_air2.key||++_air2.n%(_pyr.busy?4:2)===0){
    _air2.key=e; const cc=renderer.getClearColor(new THREE.Color()), ca=renderer.getClearAlpha(); renderer.setClearColor(0,0); renderer.autoClear=true;
    camera.layers.set(CLOUD_LAYER); renderer.setRenderTarget(_air2.rt); renderer.render(scene,camera); renderer.setClearColor(cc,ca);
  }
  renderer.setRenderTarget(null); if(!kept){ renderer.autoClear=true; camera.layers.set(0); renderer.render(scene,camera); }
  _air2.q.material.uniforms.tex.value=_air2.rt.texture; renderer.autoClear=false; renderer.render(_air2.q,_groundQuadCam); renderer.autoClear=ac; camera.layers.enableAll(); return true;
}
function drawScene(camera,weather){
  const fine=refineWanted(); _refineBusy=false;
  const cacheable=GROUND_ON&&(weather||fine)&&!state.playing&&!dragging&&!_scrubbing&&_bakeJob===null&&
                  !(state.layers.rotate&&state.spin>0)&&globe.material!==previewMat;
  const W=renderer.domElement.width,H=renderer.domElement.height;
  const g=cacheable?_groundTarget(W,H):null;
  if(!g){
    if(_ground){_ground.active=false;}
    if(!_cloudsApart(camera,W,H)){ camera.layers.enableAll(); renderer.render(scene,camera); }
    return false;
  }
  const sig=groundSig(), rt=g.rt;
  camera.layers.set(0);
  if(sig!==g.sig){
    rt.scissorTest=false;
    renderer.setRenderTarget(rt); renderer.render(scene,camera);
    g.sig=sig; g.row=0; g.fine=0; g.full++; g.at=performance.now(); _refineBusy=fine;
  }else if(g.fine>=REFINE_STRIPS){
    // sharpened, and nothing in it moves
  }else if(fine){
    const y0=Math.floor(g.fine*H/REFINE_STRIPS), y1=Math.floor((g.fine+1)*H/REFINE_STRIPS), y=H-y1;   // from the top down
    globe.material=mat; mapMesh.material=mat;
    rt.scissorTest=true; rt.scissor.set(0,y,W,y1-y0); rt.viewport.set(0,0,W,H);
    renderer.setRenderTarget(rt); renderer.render(scene,camera);
    rt.scissorTest=false; globe.material=liteMat; mapMesh.material=liteMat;
    g.fine++; g.strips++; _refineBusy=g.fine<REFINE_STRIPS;
  }else if(!weather){
    // only the close tile is being drawn: the picture stands
  }else{
    // one strip of sixteen a frame: the sheen keeps moving, no frame pays for the planet
    const y0=Math.floor(g.row*H/GROUND_STRIPS), y1=Math.floor((g.row+1)*H/GROUND_STRIPS);
    rt.scissorTest=true; rt.scissor.set(0,y0,W,y1-y0); rt.viewport.set(0,0,W,H);
    renderer.setRenderTarget(rt); renderer.render(scene,camera);
    rt.scissorTest=false; g.row=(g.row+1)%GROUND_STRIPS; g.strips++;
  }
  renderer.setRenderTarget(null);
  _groundQuad.material.uniforms.tex.value=rt.texture;
  renderer.render(_groundQuad,_groundQuadCam);
  if(!_cloudsApart(camera,W,H,true)){ camera.layers.set(CLOUD_LAYER);
    renderer.autoClear=false;
    renderer.render(scene,camera);
    renderer.autoClear=true;
    camera.layers.enableAll(); }
  g.active=true;
  return true;
}
/* Quality scale: what setPixelRatio actually gets. Auto starts at full and
   is stepped by the governor in loop(); a pinned choice bypasses it. */
let _autoScale='full';
const QSCALE={full:()=>Math.min(devicePixelRatio||1,2),
              balanced:()=>Math.min(devicePixelRatio||1,1.5),
              perf:()=>1};
function renderScale(){
  const q=state.quality==='auto'?_autoScale:state.quality;
  return (QSCALE[q]||QSCALE.full)();
}
function applyQuality(){
  if(!renderer)return;
  renderer.setPixelRatio(renderScale());
  renderer.setSize(innerWidth,innerHeight);
  const b=$('#qualBtn');
  if(b){const q=state.quality;
    b.textContent = q==='auto' ? ('Auto'+(_autoScale==='full'?'':' \u2193'))
      : q==='full' ? 'Full' : q==='balanced' ? 'Balanced' : 'Perf';}
}
function cycleQuality(){
  const order=['auto','full','balanced','perf'];
  state.quality=order[(order.indexOf(state.quality)+1)%order.length];
  if(state.quality==='auto')_autoScale='full';   // re-measure from the top
  try{localStorage.setItem('te_quality',state.quality);}catch(e){}
  applyQuality();
}
/* The governor: a real-interval EMA (pre-clamp, so a 300 ms frame reads as
   300), stepped with hysteresis so it never flaps. Only ever active in
   'auto'; a pinned quality is exactly what it says. */
let _fEMA=16,_fBad=0,_fGood=0,_fSince=0;
function qualityGovernor(rawMs){
  // Time-based warm-up, NOT frame-based: at 3 fps a 180-frame warm-up is a
  // full minute of slideshow before the governor is even allowed to help.
  if(!_fSince)_fSince=performance.now();
  if(performance.now()-_fSince<8000)return;
  _fEMA=_fEMA*0.95+Math.min(rawMs,150)*0.05;        // one long frame is a hitch, and not a slow machine (3.41): two of them took the whole picture down to three quarters of its sharpness for minutes
  if(state.quality!=='auto')return;
  if(_fEMA>95){_fGood=0;_fBad++;}
  else if(_fEMA<28){_fBad=0;_fGood++;}
  else{_fBad=0;_fGood=0;}
  if(_fBad>25){
    _fBad=0;
    if(_autoScale==='full'){_autoScale='balanced';applyQuality();_fEMA=60;}
    else if(_autoScale==='balanced'){_autoScale='perf';applyQuality();_fEMA=60;}
  }
  if(_fGood>420){
    _fGood=0;
    if(_autoScale==='perf'){_autoScale='balanced';applyQuality();_fEMA=45;}
    else if(_autoScale==='balanced'){_autoScale='full';applyQuality();_fEMA=45;}
  }
}
/* ?perf=1 -- a tiny live meter (perf audit P9). Frame interval measured from
   the loop's own timestamps, so a stall shows as itself rather than being
   clamped away like dt is; upload-queue depth and texture-cache occupancy are
   the two numbers that explain almost every hitch this audit found. */
const PERFHUD=new URLSearchParams(location.search).has('perf');
let _phPrev=0,_phN=0,_phSum=0,_phMax=0,_phEl=null,_phLast='';
function perfHud(now){
  if(!PERFHUD)return;
  if(_phPrev){const iv=now-_phPrev;_phN++;_phSum+=iv;if(iv>_phMax)_phMax=iv;}
  _phPrev=now;
  if(_phN<30)return;
  if(!_phEl){_phEl=document.createElement('div');_phEl.id='perfhud';
    _phEl.style.cssText='position:fixed;left:8px;bottom:112px;z-index:99;font:10px/1.5 ui-monospace,monospace;color:#8fd18f;background:rgba(10,14,18,.72);padding:5px 8px;border-radius:6px;cursor:pointer;white-space:pre'; _phEl.onclick=()=>{ if(navigator.clipboard)navigator.clipboard.writeText(_phLast).then(()=>{_phEl.style.color='#fff';setTimeout(()=>_phEl.style.color='#8fd18f',400);}).catch(()=>{}); };
    document.body.appendChild(_phEl);}
  const ms=_phSum/_phN;
  const txt='frame '+ms.toFixed(1)+' ms ('+(1000/ms).toFixed(0)+' fps)  worst '+_phMax.toFixed(0)+' ms'+
    String.fromCharCode(10)+'uploads q '+_upQ.length+'   tex '+TEXCACHE.size+' / '+Math.round(_texBytes/1048576)+' MB'+
    String.fromCharCode(10)+'scale '+renderScale().toFixed(2)+' ('+(state.quality==='auto'?'auto:'+_autoScale:state.quality)+')'+
    '   warp '+(mat.uniforms.uWarp.value>0.5?'on':'OFF')+'  mat '+(mat.uniforms.uMat.value>0.5?'on':'OFF')+
    String.fromCharCode(10)+'path '+(globe.material===liteMat?'SHEETS':globe.material===previewMat?'PREVIEW':'terrain')+
    (_ground&&_ground.active?('  ground cache '+_ground.w+'x'+_ground.h+(_ground.samples?' msaa':'')+' full '+_ground.full+' strips '+_ground.strips):'')+
    '  clouds '+(clouds.visible||mapClouds.visible?(clouds.material.uniforms.uWeatherTime.value.toFixed(0)+'s'):'off')+
    '  sheets '+[...SHEETS].filter(([i,s])=>s.ready).map(([i])=>i).join(',')+
    (_bakeJob?('  baking '+_bakeJob.i+' '+_bakeJob.row+'/'+SHEET_STRIPS):'')+'  '+footprintKm().toFixed(1)+' km/px'+
    String.fromCharCode(10)+'close ground level '+(_pyr.level||0)+'  to come '+_pyr.left+' of '+(_pyr.need||0)+'  drawn '+_pyr.drawn+'  begun '+_refN+' times  last view '+(_pyr.ms/1000).toFixed(1)+' s'+(_pyr.failed?'  FAILED':'')+'  held '+(_stack?_stack.cap-_stack.free.length+'/'+_stack.cap:'-')+
    String.fromCharCode(10)+'machine '+MACHINE.gpu+'  browser says '+(MACHINE.said.cores||'?')+' cores '+(MACHINE.said.mem||'?')+' GB  workers '+_pyr.pool.length+'  a tile '+(_prof.cut1?_prof.cut1[1].toFixed(0):'-')+' ms'+(_cg.G?' (cut on the card)':_pyr.slow?' SLOW'+(SLOW_WHY?' ('+SLOW_WHY+(_cg.why?', '+_cg.why:'')+')':''):'')+'  build '+((_pyr.warmMs||0)/1000).toFixed(1)+' s'+(_pyr.card?'  card '+_pyr.card+' ms':'')+'  '+innerWidth+'x'+innerHeight+'@'+devicePixelRatio+
    String.fromCharCode(10)+'network '+(LOADER.stats.bytes/1048576).toFixed(0)+' MB  a file '+Math.round(LOADER.stats.msEMA)+' ms  failed '+LOADER.stats.failed+'  waiting '+(LOADER.active+LOADER.queue.length)+'  open '+Math.round((window.__readyAt||0)/100)/10+' s  '+(/Firefox\/\d+|Edg\/\d+|Chrome\/\d+|Version\/[\d.]+(?= Safari)/.exec(navigator.userAgent)||['?'])[0]+
    String.fromCharCode(10)+'(click to copy)';
  if(txt!==_phLast){_phEl.textContent=txt;_phLast=txt;}
  _phN=0;_phSum=0;_phMax=0;
}
let last=performance.now();
const _camC=new THREE.Vector3(),_camUp=new THREE.Vector3(),_camN=new THREE.Vector3(),
      _camE=new THREE.Vector3(),_camH=new THREE.Vector3();
function loop(now,force){
  /* Never negative: a forced step (APP.step) stamps `last` with
     performance.now(), and the next animation-frame timestamp can predate it
     under load, which once ran the cloud fade to -3. */
  const rawMs=Math.max(0,now-last);
  /* TWO CLOCKS (WP-10, A5.1). dt is the per-frame step the camera and the
     drag use, clamped at 50 ms so a stall never throws the view. Time itself
     must not be clamped that way: at 3 fps the "18 Myr/s" slider was advancing
     2.7 Myr/s, unevenly, because a 333 ms frame counted as 50. dtT is real
     elapsed time, capped at half a second so a tab that was hidden resumes
     where it was rather than leaping. */
  const dt=Math.min(.05,rawMs/1000), dtT=Math.min(.5,rawMs/1000);last=now;
  if(_ambientFrame){requestAnimationFrame(loop);return;}   // the ambient page is up: idle beneath it
  /* No card, no frame (3.47): every copy would go into nothing and be ticked off as done, and the planet came back grey. */
  if(renderer.getContext().isContextLost()){ if(!force)requestAnimationFrame(loop); return; }
  _frameNo++;
  /* THE WEATHER CLOCK (the Atlas port): a third clock, apart from the age and
     from the sea-sheen's uTime. It runs while the app is paused with clouds
     shown and their animation on, in real time clamped to a tenth of a
     second a tick so a tab coming back does not leap through weather phases,
     and it stands still while hidden, while playing, and when the animation
     is off (reduced motion starts it off). */
  const weatherMoving=!!clouds&&TectonicPolicy.weatherActive(state,document.hidden)&&(_surface.mode==='full'||!!_mo.pic);      // and while time moves (3.46): a sky that stood still then looked pasted on
  if(clouds)clouds.material.uniforms.uWeatherTime.value+=TectonicPolicy.weatherStep(rawMs,weatherMoving);
  /* IDLE THROTTLE (WP-10, A5.6). requestAnimationFrame used to redraw the
     whole planet sixty times a second while nothing on it changed -- a paused
     app on a laptop is most of what this app is, and it was drawing the same
     frame at full cost. When nothing is moving and no texture is on its way,
     redraw five times a second; the picture is a still, and the sea sheen is
     the only thing that notices. Any input, playback, drag, rotation, scrub,
     resize, or a decode landing puts the loop straight back to full rate, and
     APP.step() always renders (the verification harness depends on it). */
  const idleSig=[state.age,state.rot,state.tilt,state.zoom,state.gtilt,state.head,
                 state.view,state.shade,state.mapLon,state.quality,_autoScale,
                 innerWidth,innerHeight,TEXCACHE.size,_texBytes,_upQ.length,_bmPending.size,
                 _surface.mode,_surface.shown[0],_surface.shown[1],_previewReady,state.layers.clouds,state.layers.weather,
                 state.layers.boundaries,state.layers.vectors,state.layers.hotspots,
                 state.layers.labels,state.selPlate].join('|');
  const cloudFading=!!clouds&&TectonicPolicy.cloudsVisible(state)&&_surface.mode==='full'&&
    ((loop._cloudFade||0)<1||(_cloudTex&&clouds.material.uniforms.uCloudDetailBlend.value<1)||(_stormTex&&clouds.material.uniforms.uStormN.value.y<1));
  const moving=state.playing||dragging||_glide.on||_glide.zoom!==null||_scrubbing||_bakeJob!==null||cloudFading||
               (state.layers.rotate&&state.spin>0)||_pyr.busy||_mo.busy||timeMoving()||_upQ.length>0||_bmPending.size>0;
  if(idleSig!==loop._sig){loop._sig=idleSig;loop._sigAt=now;}
  const idle=!force&&!moving&&(now-loop._sigAt)>1000;
  /* Idle draws at the sea-sheen's five a second as before; with the weather
     moving it draws at the weather's own cadence, 24 a second (15 in the
     efficient quality), which is deliberate scheduling and not a bottleneck
     -- so the quality governor is fed by interaction and playback only,
     never by a weather frame (the brief, section 5). */
  const weatherCadence=((state.quality==='auto'?_autoScale:state.quality)==='perf')?1000/15:1000/24;
  if(idle&&(now-(loop._drawn||0))<(_refineBusy?33:weatherMoving?weatherCadence:200)){requestAnimationFrame(loop);return;}
  if(!(idle&&(weatherMoving||_refineBusy)))qualityGovernor(rawMs);
  loop._drawn=now;
  // A scrub moves more than a keyframe per frame; the speculative queue is
  // then aimed at ages already behind the slider. Drop it, it re-fills.
  if(loop._la===undefined)loop._la=state.age;
  const _ad=Math.abs(state.age-loop._la);
  if(_ad>6)_upQ.length=0;
  _scrubN=_ad>6?_scrubN+1:0;
  _scrubbing=_scrubN>=2;
  loop._la=state.age;
  if(!(_frameNo%20)&&!_prefetchBusy)pumpPrefetch();
  _texMakeBudget=2;   // cold-texture creations this frame; jumps defer the rest
  // Sheet bakes render through the terrain material and leave it bound to a
  // still; bindTextures() below rebinds the live pair, so bakes go first.
  ageStep();
  if(DATA.timeline){const f0=curFrame();if(!(_scrubbing&&_mo.pic))retargetLoads(f0);pumpBakes(f0,rawMs);}
  if(state.playing!==loop._pl){loop._pl=state.playing;_mo.play0=now;loop._v=undefined;}
  if(state.playing){
    /* THE LONGEST STEP (the port's second round). dtT keeps the slider's
       Myr/s honest against the wall clock, but at 10 Myr/s a 300 ms frame
       moved time 3 Myr -- more than half an interval, a continent leaping
       14 texels -- which is what "the continents jump" looked like. No frame
       moves time by more than MAX_STEP_MYR: at the default 3 Myr/s the half-
       second cap already held it there, so only fast playback on slow frames
       slows below the slider, and smoothly. */
    /* AN EVEN CLOCK (3.45.1). Time used to stand still while it waited for the next pair's files and then go on at full
       speed, and after a slow frame it leapt the whole of it: stop, leap, stop, leap is the stutter of playback close in.
       It now brakes ahead of an edge whose files are not here and picks up speed again after, and a frame slower than
       its neighbours counts as one of them. */
    const fm=loop._fm=(loop._fm||rawMs)+(Math.min(rawMs,400)-(loop._fm||rawMs))*0.08, dtE=Math.min(rawMs,1.35*fm+6)/1000;
    { const A=DATA.timeline, d=state.dir<0?-1:1, f=curFrame(), out=i=>i<0||i>=A.length, rdy=i=>out(i)||(sheetReady(i)||globe.material!==liteMat);
      let go=1; for(let a=0;a<2&&go===1;a++){ const e=d<0?f.i-a:f.j+a, x=e+d; if(out(e)||out(x))break; if(!rdy(x)||!coreResident(d<0?{i:x,j:e}:{i:e,j:x})){ const t=Math.abs(A[e].age-state.age)/Math.max(0.1,state.speed); go=Math.min(1,0.12+t/0.9); } }
      const v=loop._v===undefined?0.3:loop._v; loop._v=v+(go-v)*(1-Math.exp(-dtE/(go<v?0.16:0.45))); }
    const step=state.dir*Math.min(state.speed*dtE*loop._v,MAX_STEP_MYR);
    /* HOLD FOR THE SHEETS (2026-09-03). Zoomed out the globe draws from the
       sheets, and the path decision used to drop to the terrain shader --
       at full pixel ratio, 30-100 ms a frame on an M1 -- whenever the next
       keyframe's sheet had not landed by the crossing: smooth, then a burst
       of lag, then smooth. Time now waits for the sheets, as ambient.html
       does: the picture stays on the ready pair, the pump keeps fetching,
       and the age resumes when both sheets of the next pair are there.
       Capped at 1.5 s, so a sheet that never comes (no manifest entry, the
       fields for a bake not resident) cannot stop the clock; past the cap
       the old fallback applies. Only on the sheet path: close in, the
       terrain shader is the picture and there is nothing to wait for. */
    let hold=false;
    const nf=frameAt(state.age+step);
    if(globe.material===liteMat&&!(sheetReady(nf.i)&&sheetReady(nf.j))){
      if(!loop._holdAt)loop._holdAt=now;
      hold=(now-loop._holdAt)<(miniTex(nf.i)&&miniTex(nf.j)?500:HOLD_MS);
      if(hold)_liteHolds++;
    }
    if(!hold&&!coreResident(nf)){
      /* TIME WAITS FOR THE FIELDS TOO (round 2, 2026-09-07), on both paths.
         Time used to advance into a pair whose fields were still arriving,
         and the picture snapped -- to a still of the last keyframe, or to
         the previous pair under a new age -- and snapped again when the
         fields landed: continents that jump instead of drifting, and on the
         sheet path a coastline mask and a warp from the wrong keyframe (at
         10 Myr/s the first cut spent four frames in five on a still, and
         the clouds flickered with them). Time now waits for the next pair's
         core, capped at HOLD_MS so a field that never comes cannot stop the
         clock; the decodes are asked for at essential priority meanwhile. */
      for(const [k,i] of coreKinds(nf))ensureBitmap(k,i,true);
      if(!loop._holdAt)loop._holdAt=now;
      hold=(now-loop._holdAt)<(globe.material===liteMat?200:HOLD_MS);      // the moving globe can do without them for a moment (uPair)
      if(hold)_fieldHolds++;
    }
    if(!hold){
      loop._holdAt=0;
      state.age+=step;
      if(state.age>1000){state.age=1000;state.playing=false;syncPlay();}
      if(state.age<-250){state.age=-250;state.playing=false;syncPlay();}
      syncSlider();
    }
  }
  // state.spin scales the auto-rotate (the ambient view is its own page since 2026-09-08).
  if(!(force&&!_glide.on&&_glide.zoom===null))glide(dt);
  if(state.layers.rotate&&!dragging)state.rot+=dtT*0.05*state.spin;
  updateExtinction();   // show/update the mass-extinction card as time scrubs past an event
  updateContextCards(); // and the interval / supercontinent / glaciation cards
  // Drives only the sea-surface sheen; nothing about world state depends on it,
  // so scrubbing time and this clock stay independent.
  mat.uniforms.uTime.value=now*0.001;
  ageStep();
  const f=bindTextures();
  choosePicture(f,rawMs);
  queueUploads(f);   // warm the next keyframe's textures, one upload a frame
  /* THE PATH DECISION (WP-10, A4). Sheets for the bound pair and a footprint
     wide enough -> the lite material; otherwise the terrain shader as before.
     While the requested pair's height field is still arriving, the pair's
     sheets are the better stand-in where the footprint allows them (their
     colour is the requested keyframes; the stale height can at worst turn a
     coastline pixel into a plain blend), and the preview atlas elsewhere. */
  const lite=useLite(f);
  const wantMat=(f.preview&&!lite)?previewMat:(lite?liteMat:mat);
  if(globe.material!==wantMat){globe.material=wantMat;mapMesh.material=wantMat;}
  if(f.preview){
    previewMat.uniforms.uFrames.value.set(f.i,f.j);
    previewMat.uniforms.mixf.value=f.t;
    if(lite){mat.uniforms.mixf.value=f.t;mat.uniforms.uIceM.value=iceClock(_iceBend,f.i,f.t);mat.uniforms.uWarp.value=0.0;_surfaceSet('sheets',f,[f.i,f.j]);}
  }
  if(lite){
    showPicture(f,rawMs); _liteFrames++;
  }
  // overlays visibility & fade
  const fade=presentFade();
  // Hotspots and motion vectors are era-specific, so rebuild them whenever the
  // keyframe changes rather than only once at load.
  if(f.i!==lastOverlayFrame||state.layers.vectors!==lastVecOn||state.layers.hotspots!==lastHotOn
     ||state.layers.boundaries!==lastBndOn){
    lastOverlayFrame=f.i; lastVecOn=state.layers.vectors; lastHotOn=state.layers.hotspots;
    lastBndOn=state.layers.boundaries;
    if(state.layers.hotspots)buildHotspots();
    if(state.layers.vectors)buildVectors();
    if(state.layers.boundaries)buildDerivedBounds();
  }
  const g=state.view==='globe';
  // Only the surveyed present-day boundary set fades out; its derived
  // counterpart in the shader covers the rest of the timeline.
  overlay.boundaries.visible=state.layers.boundaries&&fade>0.02&&g;
  const dfade=Math.min(1,Math.max(0,1-fade*1.25));
  overlay.derived.visible=state.layers.boundaries&&dfade>0.02&&g;
  setOpacity(overlay.derived,dfade);
  overlay.vectors.visible=state.layers.vectors&&g;
  overlay.hotspots.visible=state.layers.hotspots&&g;
  setOpacity(overlay.boundaries,fade);setOpacity(overlay.vectors,0.9);setOpacity(overlay.hotspots,1);
  const isGlobe=state.view==='globe';
  globe.visible=isGlobe; atmo.visible=isGlobe; starfield.visible=isGlobe;
  /* CLOUDS (the Atlas port, round 2). Wanted whenever the layer is on and
     the requested pair is bound at full detail -- playing or paused: since
     the second round the deck rides the running timeline, its transport on
     the weather clock and its arrangement following the era's land, rain
     and ice, and playback WAITS for a pair's core (above) so the clouds
     never see a half-arrived world. They fade over 1.4 s on the switch and
     whenever a preview or a still stands in; the image itself fades in from
     the noise fallback as it lands. uRainReady is 1 only while the rainfall
     bound matches the elevation bound. */
  /* NO POP (3.17). The deck used to leave the instant a preview or a still
     stood in -- every scrub, every jump, every interval playback outran its
     fields -- and fade back over 1.4 s: clouds popping in and out. The deck
     does not need the requested pair, only SOME pair for its land and rain
     (uRainReady says whether the rain matches), so it stays once any pair is
     bound, and leaves as smoothly as it arrives when it does go. */
  /* A FAST DRAG KEEPS ITS CLOUDS (3.33), and at their full strength (3.42.1): skyStep() carries them over to the new land. */
  const cloudsMay=TectonicPolicy.cloudsVisible(state)&&_bound.eA>=0, cloudsFull=_surface.mode==='full', cloudsWanted=cloudsMay&&(cloudsFull||!!_mo.pic&&loop._cloudFade>0);
  const cloudGoal=cloudsWanted?1:0, cf0=loop._cloudFade||0, cfd=Math.min(rawMs,100);
  if(cloudsWanted){loadCloudImage();loadStorms();}
  const cu=clouds.material.uniforms;
  if(_stormTex&&cu.uStormN.value.y<1)cu.uStormN.value.y=Math.min(1,cu.uStormN.value.y+Math.min(rawMs,100)/2500);
  /* THE DECK WAITS FOR ITS PICTURE (3.23). Until the image lands the shader has
     only its broad bodies, which drew the opening view under smooth white slabs.
     So the first fade starts when the image is here, already blended in, or
     when it is known not to be coming (a failed fetch, no bitmap support). */
  const cloudHold=!_cloudTex&&_cloudPending&&!_cloudRetryAt&&!(loop._cloudFade>0);
  if(_cloudTex)cu.uCloudDetailBlend.value=!(loop._cloudFade>0)?1:Math.min(1,cu.uCloudDetailBlend.value+Math.min(rawMs,100)/1400);
  loop._cloudFade=cloudHold?0:cf0<cloudGoal?Math.min(cloudGoal,cf0+cfd/1400):Math.max(cloudGoal,cf0-cfd/900);
  cu.uEra.value=state.age; if(weatherMoving||!stormStep.on)stormStep(cu);
  cu.uRainReady.value=(_bound.eA>=0&&_bound.rA===_bound.eA&&_bound.rB===_bound.eB)?1:0;
  if(cloudsMay&&loop._cloudFade>0.001)skyStep(cu);
  const cloudsOn=cloudsMay&&loop._cloudFade>0.001;
  clouds.visible=cloudsOn&&isGlobe; cloudShadow.visible=clouds.visible;
  mapClouds.visible=cloudsOn&&!isGlobe;
  mapClouds.material.uniforms.uCloud.value=loop._cloudFade;
  mapMesh.visible=!isGlobe;
  if(isGlobe){
    globe.rotation.y=state.rot;overlay.boundaries.rotation.y=0;
    /* Back the camera off so the globe always fits. Two separate squeezes:
       a NARROW viewport (the original case, aspect below 1.15), and a SHORT
       one. The second was missing, and a phone in landscape is the short case
       -- 780x360, where the vertical field at the default zoom is 2.10 against
       a globe 2.00 across, so it filled the frame edge to edge and then ran
       under the control bar. The bar owns about a quarter of the height there,
       so give the globe the rest. */
    const short=innerHeight<560?1.34:1.0;
    const d=state.zoom*Math.max(1,1.15/cam.aspect)*short;
    /* ORBIT ABOUT A POINT ON THE SURFACE, not about the centre of the Earth.
       The old line put the camera on the YZ plane looking at the origin, which
       can express "where on the globe am I above" and nothing else -- there is
       no way to lean over and look at the horizon, which is what tilt means.

       The globe has already been rotated by state.rot, so the point under the
       camera sits on the +Z meridian at latitude state.tilt. Build the local
       frame there and orbit within it:

         up    = the surface normal at C
         north = the tangent pointing at the pole
         east  = north x up
         horiz = the compass direction we are looking TOWARD (heading)

       The camera leans off `up` by gtilt toward the OPPOSITE of horiz -- you
       stand south of a thing to look north at it -- and screenUp is built
       analytically as the perpendicular of the view direction in that same
       plane. That last part matters: the obvious `cam.up = up` degenerates at
       gtilt 0, where up is parallel to the view direction and lookAt has no
       basis to work from. Deriving screenUp instead means tilt 0 is an ordinary
       point on the range rather than a special case that has to be clamped. */
    /* TERRAIN EXAGGERATION, and why it is not a constant.

       Earth's relief is 0.14% of its radius: Everest against 6,371 km is a
       rounding error, and at 1x on a globe that fills the screen it is under a
       pixel. Every 3D globe therefore exaggerates. But exaggeration that is
       always on would deform the one framing this whole model has been verified
       at -- the untilted, zoomed-out globe -- so it ramps from ZERO there and
       only arrives when the user has both come close and leaned over, which is
       the only time relief is visible anyway.

       ZOOM_NEAR/FAR: state.zoom is camera distance, so SMALLER is closer. */
    const ZF=3.05, ZN=1.05;
    const near=Math.min(1,Math.max(0,(ZF-state.zoom)/(ZF-ZN)));
    const lean=Math.min(1,state.gtilt/45);
    const exag=(15.0-10.5*near*near)*near*(0.40+0.60*lean);     // 15 times from afar, 4.5 close in, where the carved ground has slopes of its own (3.35)
    mat.uniforms.uDisp.value=exag/6371000.0;
    /* The shells have to clear the mountains. Clouds sat at 1.014 and the
       atmosphere at 1.03; a 15x Everest reaches 1.019, so peaks would have
       erupted through the cloud deck and into the haze. Rather than hard-code
       new radii -- which would thicken the atmosphere on the untilted globe
       where none of this applies -- both shells ride on top of whatever the
       current exaggeration actually needs. */
    const lift=1.0+8000.0*exag/6371000.0;
    clouds.scale.setScalar(lift); atmo.scale.setScalar(lift);
    airFor(near,lean);
    /* Clouds THIN as the camera drops rather than retiring (the Atlas port).
       The old procedural shell was taken away by 60% of the way in because,
       looked along from low orbit, it became one white wall across the
       terrain; the satellite field has real clear sectors and thin fringes
       and stays readable close in, so it keeps 55% at the closest zoom,
       times the visibility fade. The shadow shell rides the same lift as the
       clouds, just beneath them and above the highest displaced peak. The
       map plane has its own uCloud without this attenuation. */
    /* From 1,900 km up down to 450 they part (3.46): a cloud field with a point every 10 km is a blur over ground of 150 m. */
    const cf=(1.0-0.45*near)*(loop._cloudFade||0)*_sm(0.07,0.30,state.zoom-1);
    cu.uCloud.value=cf;
    clouds.visible=clouds.visible&&cf>0.01; cloudShadow.visible=clouds.visible;
    cloudShadow.scale.setScalar(lift*SHADOW_RATIO);
    const t=state.gtilt*Math.PI/180, hd=state.head*Math.PI/180;
    const cp=Math.cos(state.tilt), sp=Math.sin(state.tilt);
    // scratch vectors, allocated once -- this block runs every frame
    const C  =_camC.set(0,sp,cp);                      // surface point, r=1
    const up =_camUp.copy(C);
    const north=_camN.set(0,cp,-sp);
    const east=_camE.crossVectors(north,up);
    const horiz=_camH.copy(north).multiplyScalar(Math.cos(hd))
                     .addScaledVector(east,Math.sin(hd));
    // d is measured from the Earth's centre at tilt 0, so the orbit radius is
    // d-1; without that subtraction every view would jump backwards by one
    // Earth radius the moment this code replaced the old two-liner.
    const orb=Math.max(0.05,d-1.0);
    cam.position.copy(C)
       .addScaledVector(up,   orb*Math.cos(t))
       .addScaledVector(horiz,-orb*Math.sin(t));
    cam.up.copy(up).multiplyScalar(Math.sin(t)).addScaledVector(horiz,Math.cos(t));
    cam.lookAt(C);
    globe.rotation.x=0;atmo.rotation.copy(globe.rotation);
    { const w0=performance.now(); pyrWindow(); _pt('window',performance.now()-w0); } if(_wg.pend)_wgPack(); drawScene(cam,weatherMoving); pumpPyramid(rawMs);
  }else{
    layoutMap();
    liteMat.uniforms.uTileOn.value=0;                   // the globe's window is not the map's
    drawScene(orthoCam,weatherMoving); _pyrIdle([]); _pyr.busy=false;      // only pumpPyramid() clears it, and the map drew itself sixty times a second for good (3.56)
    drawMapOverlays();
  }
  layoutLabels();
  perfHud(now);
  requestAnimationFrame(loop);
}
function setOpacity(grp,o){grp.traverse(c=>{if(c.material&&c.material.opacity!==undefined){c.material.opacity=(c.userData.baseOp||0.88)*o;}});}

/* ================= UI wiring ================= */
function syncSlider(){$('#slider').value=Math.round(1000-state.age);}
function sliderToAge(v){return 1000-(+v);}
$('#slider').addEventListener('input',e=>{state.age=sliderToAge(e.target.value);updateReadout();});
/* THE ERA ROWS SEEK TOO (the Atlas port). The named markers already jump on a
   click; the scale and the space between markers did nothing, and the
   4-pixel thumb was the only thing to grab. A press anywhere on the marker
   or scale row seeks to that x and captures the pointer, so a drag that
   starts on the era names scrubs exactly as one on the slider does. The
   slider itself keeps its native keyboard handling (arrows step a million
   years, Home/End are the ends) and native pointer capture. */
{const rows=[$('#markrow'),$('#scalerow')].filter(Boolean);
 const ageAtX=x=>{const r=$('#track').getBoundingClientRect();
   return 1000-1250*Math.max(0,Math.min(1,(x-r.left)/Math.max(1,r.width)));};
 const seek=x=>{state.age=Math.round(ageAtX(x));state.playing=false;syncPlay();syncSlider();updateReadout();};
 for(const row of rows){
   row.addEventListener('pointerdown',e=>{
     if(e.target.classList.contains('mark')||e.button!==0)return;   // a named marker has its own jump
     e.preventDefault();seek(e.clientX);
     try{row.setPointerCapture(e.pointerId);}catch(_){}
     row._seeking=true;});
   row.addEventListener('pointermove',e=>{if(row._seeking)seek(e.clientX);});
   const done=e=>{if(!row._seeking)return;row._seeking=false;
     try{row.releasePointerCapture(e.pointerId);}catch(_){}};
   row.addEventListener('pointerup',done);row.addEventListener('pointercancel',done);
 }}
function syncPlay(){const p=state.playing;$('#playIcon').innerHTML=p?'<path d="M6 5h4v14H6zM14 5h4v14h-4z"/>':'<path d="M8 5v14l11-7z"/>';}
$('#playBtn').onclick=()=>{state.playing=!state.playing;syncPlay();};
/* The arrow points the way the playhead travels along the timeline, which runs
   1000 Ma on the left to +250 Myr on the right. dir<0 counts the age down, so
   that is rightward — the unflipped icon. It used to be the other way round,
   which meant the arrow contradicted the scrubber underneath it. */
function syncDir(){$('#dirIcon').style.transform=state.dir>0?'scaleX(-1)':'none';}
$('#dir').onclick=()=>{state.dir*=-1;syncDir();};
/* Step exactly one million years. jumpTo pauses playback, clamps to the ends of
   the timeline and rebuilds every derived layer, which is what a single step
   needs — scrubbing the slider cannot resolve 1 Myr, since it spans 1250 Myr in
   about as many pixels. Age DECREASES going forward in time. */
function stepAge(d){ jumpTo(Math.round(state.age)+d); }
$('#stepBack').onclick=()=>stepAge(1);
$('#stepFwd').onclick=()=>stepAge(-1);
syncDir();
$('#speed').addEventListener('input',e=>{state.speed=+e.target.value;$('#speedVal').textContent=state.speed+' Myr/s';});

/* ---- spin speed, camera tilt/heading, and map longitude ---- */
// The slider is 0..100 but the RATE is exponential, because a linear speed
// control spends most of its travel in a range that all looks the same. This
// maps to 0.1x .. 10x with 1x at the quarter mark, so slow-and-stately and
// spinning-like-a-top are both reachable without hunting.
function spinRate(v){ return v<=0?0:Math.pow(10,(v-25)/37.5); }
$('#spin').addEventListener('input',e=>{
  state.spin=spinRate(+e.target.value);
  $('#spinVal').textContent=state.spin<0.005?'off'
    :(state.spin<1?state.spin.toFixed(2):state.spin.toFixed(1))+'×';});
function camSync(){
  $('#tiltVal').textContent=Math.round(state.gtilt)+'°';
  $('#headVal').textContent=Math.round(state.head)+'°';
  $('#tiltR').value=state.gtilt; $('#headR').value=state.head;
  /* Heading works at EVERY tilt, including zero. The old reasoning -- that
     looking straight down, every heading shows the same disc -- is wrong about
     what the control is for: it rotates the axis you are viewing along, so at
     tilt 0 it spins the globe's north away from screen-up, which is exactly
     what "shift the axis to align" asks for. The camera already does this
     correctly, because screenUp is built from the heading; the slider was
     disabled for a reason that never applied. */
  $('#headR').disabled=false;
  $('#headR').style.opacity=1;
}
$('#tiltR').addEventListener('input',e=>{state.gtilt=+e.target.value;camSync();});
$('#headR').addEventListener('input',e=>{state.head=+e.target.value;camSync();});
$('#resetNorth').addEventListener('click',()=>{
  // Google Earth resets BOTH -- it is "put the camera back the way it was",
  // not "set one number to zero" -- and it animates, because snapping gives no
  // sense of which way you were facing.
  const t0=state.gtilt,h0=state.head,t=performance.now();
  const h1=state.head>180?360:0;          // unwind the short way round
  (function ease(){
    const k=Math.min(1,(performance.now()-t)/420), s=k*k*(3-2*k);
    state.gtilt=t0*(1-s); state.head=(h0+(h1-h0)*s)%360; camSync();
    if(k<1) requestAnimationFrame(ease); else {state.gtilt=0;state.head=0;camSync();}
  })();
});
function mapLonSync(){
  const v=((state.mapLon%360)+540)%360-180;
  $('#mapLonLbl').textContent=(v>0?'+':'')+Math.round(v)+'°';
  mat.uniforms.uMapLon.value=state.mapLon*Math.PI/180;
}
$('#mapW').addEventListener('click',()=>{state.mapLon-=30;mapLonSync();});
$('#mapE').addEventListener('click',()=>{state.mapLon+=30;mapLonSync();});
document.querySelectorAll('#viewSeg button').forEach(b=>b.onclick=()=>{
  document.querySelectorAll('#viewSeg button').forEach(x=>x.classList.remove('on'));b.classList.add('on');
  state.view=b.dataset.v;const map=state.view==='map';
  // Tilt and heading do not exist on a flat projection, and longitude arrows
  // do not exist on a globe you can already drag. Swap the cluster rather than
  // leave either set present but inert.
  $('#camGlobe').hidden=map; $('#camMap').hidden=!map;
  // #gl draws terrain in BOTH views now; #map2d is a transparent overlay
  $('#map2d').style.display=map?'block':'none';
  $('#hint').textContent=map?'Click a plate or landmass for details':'Drag to rotate · scroll to zoom · click a plate for details';
  resize();
});
document.querySelectorAll('.tog').forEach(t=>t.onclick=()=>{
  const k=t.dataset.layer;state.layers[k]=!state.layers[k];t.classList.toggle('on',state.layers[k]);
});
// One drawer at a time: opening either closes the other, so the globe is never
// sandwiched between two panels on a screen that has no room for one.
// Clicks the real toggle rather than setting state itself: two controls for one
// boolean is how they drift apart, and the drawer's switch has to stay right.
/* Delegated, because cards are rebuilt constantly and binding per figure would
   miss every one drawn after load. Escape and a click on the backdrop both
   close it -- an overlay you can only leave by hitting a small x is a trap. */
function closeFigZoom(){ $('#figZoom').hidden=true; $('#figZoomArt').innerHTML=''; }
document.addEventListener('click',e=>{
  // A credit line can carry a link (CC-BY requires attribution and the licence
  // link is part of it). Swallowing that click to open a lightbox would break
  // the one piece of a photo caption that legally has to work.
  if(e.target.closest && e.target.closest('a')) return;
  const f=e.target.closest && e.target.closest('.zoomfig');
  if(f){
    /* svg OR img. The schematics are inline SVG; the model charts and the
       photographs are <img>, and requiring an <svg> is why they silently did
       nothing -- they carried the cursor and the focus ring and then returned. */
    const gfx=f.querySelector('svg,img'); if(!gfx) return;
    const big=gfx.cloneNode(true);
    big.removeAttribute('aria-hidden');
    big.removeAttribute('loading');          // it is on screen NOW
    // meet, not slice: the point of the overlay is to see ALL of it
    if(big.tagName.toLowerCase()==='svg') big.setAttribute('preserveAspectRatio','xMidYMid meet');
    $('#figZoomArt').innerHTML=''; $('#figZoomArt').appendChild(big);
    const cap=f.querySelector('figcaption');
    // innerHTML, not textContent: keeps the attribution link live in the overlay
    $('#figZoomCap').innerHTML=cap?cap.innerHTML:'';
    $('#figZoom').hidden=false; $('#figZoomX').focus(); return; }
  if(e.target.id==='figZoom'||e.target.id==='figZoomX') closeFigZoom();
});
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'&&!$('#figZoom').hidden) closeFigZoom();
  else if((e.key==='Enter'||e.key===' ')&&document.activeElement
          &&document.activeElement.classList.contains('zoomfig')){
    e.preventDefault(); document.activeElement.click(); }
});
$('#rotBtn').onclick=()=>{
  state.layers.rotate=!state.layers.rotate;
  $('#rotBtn').classList.toggle('on',state.layers.rotate);
  $('#rotBtn').setAttribute('aria-pressed',state.layers.rotate?'true':'false');
  $('#spinwrap').hidden=!state.layers.rotate;};
$('#mLabels').onclick=()=>{
  document.querySelector('.tog[data-layer="labels"]').click();
  $('#mLabels').classList.toggle('on',!!state.layers.labels);};
$('#mLeft').onclick=()=>{document.body.classList.remove('m-right');
  document.body.classList.toggle('m-left');};
$('#mRight').onclick=()=>{document.body.classList.remove('m-left');
  document.body.classList.toggle('m-right');};
$('#stage').addEventListener('pointerdown',()=>{
  document.body.classList.remove('m-left','m-right');});
$('#ambientBtn').onclick=openAmbient;
$('#aboutBtn').onclick=()=>{$('#updatelog').classList.remove('show');
  $('#about').classList.toggle('show');};
/* The update log. Content is DATA (build/updatelog.json), not markup, so adding a
   release is one edit to one file and never a change to the app. Built once, on
   first open -- it is a few dozen entries and nobody needs it before they ask. */
let ulBuilt=false;
async function buildUpdateLog(){
  const box=$('#ulBody'); if(!box) return;
  /* Fetched on FIRST OPEN, not at startup. The loader's whole design is that a
     file is fetched when it is wanted (see loadAll), and nobody needs release
     notes before they ask for them -- so this costs nothing until it is used. */
  if(!DATA.updatelog){
    box.innerHTML='<p class="ulsum">Loading…</p>';
    try{ DATA.updatelog=await fetch('updatelog.json?v='+DATA_V).then(r=>r.json()); }
    catch(e){ box.innerHTML='<p class="ulsum">Could not load the update log.</p>'; return; }
  }
  const rel=(DATA.updatelog&&DATA.updatelog.releases)||[];
  if(!rel.length){ box.innerHTML='<p class="ulsum">No entries yet.</p>'; return; }
  box.innerHTML=rel.map(r=>
    `<div class="ulrel"><div class="ulhead">`
    +`<span class="ulver">v${esc(r.version)}</span>`
    +`<span class="uldate">${esc(r.date)}</span>`
    +`<span class="ultitle">${esc(r.title)}</span></div>`
    +(r.summary?`<p class="ulsum">${esc(r.summary)}</p>`:'')
    +(r.sections||[]).map(sec=>
       (sec.name?`<div class="ulsec">${esc(sec.name)}</div>`:'')
       +(sec.items||[]).map(t=>`<div class="ulitem">${esc(t)}</div>`).join('')
     ).join('')
    +`</div>`).join('');
}
$('#logBtn').onclick=()=>{
  if(!ulBuilt){ulBuilt=true;buildUpdateLog();}
  $('#about').classList.remove('show');
  $('#updatelog').classList.toggle('show');
};
$('#ulClose').onclick=()=>$('#updatelog').classList.remove('show');
$('#aboutClose').onclick=()=>$('#about').classList.remove('show');

/* Full one-pager About overlay. Images are lazy: their src is swapped in from
   data-src on first open, so the viewer's initial load never fetches them. */
const aboutPage=$('#aboutPage');
let aboutImgsLoaded=false, silCreditsBuilt=false;
/* Attribution for the traced silhouettes. Generated from the icon manifest that
   actually shipped, so it can never credit an artist whose image was dropped or
   omit one that was added. CC-BY images require this; CC0 ones do not, but a
   contributor who gave the work away still gets named. */
function buildSilhouetteCredits(){
  const el=$('#apSilhouettes'), C=(DATA.life||{}).credits||{};
  if(!el)return;
  const by=new Map();
  Object.values(C).forEach(c=>{
    const who=(c.attribution||'').trim()||'unattributed';
    if(!by.has(who))by.set(who,new Set());
    by.get(who).add(c.licence||'');
  });
  if(!by.size){el.textContent='No traced silhouettes in this build.';return;}
  const names=[...by.keys()].sort((a,b)=>a.localeCompare(b));
  el.innerHTML=`<span style="width:100%">${Object.keys(C).length} silhouettes `+
    `from ${names.length} contributors:</span>`+
    names.map(n=>`<b>${esc(n)}</b> <span>(${esc([...by.get(n)].join(', '))})</span>`)
      .join('<span>·</span>');
}
function openAboutPage(){
  if(!aboutImgsLoaded){
    aboutPage.querySelectorAll('img[data-src]').forEach(im=>{im.src=im.getAttribute('data-src');});
    aboutImgsLoaded=true;
  }
  if(!silCreditsBuilt){buildSilhouetteCredits();silCreditsBuilt=true;}
  $('#about').classList.remove('show');           // close the little info panel if open
  aboutPage.classList.add('show');
  aboutPage.setAttribute('aria-hidden','false');
  aboutPage.querySelector('.ap-inner').scrollTop=0;
}
function closeAboutPage(){
  aboutPage.classList.remove('show');
  aboutPage.setAttribute('aria-hidden','true');
}
$('#aboutPageBtn').onclick=openAboutPage;
$('#aboutPageClose').onclick=closeAboutPage;
aboutPage.addEventListener('click',e=>{ if(e.target===aboutPage) closeAboutPage(); });   // click backdrop
aboutPage.querySelectorAll('[data-ap-close]').forEach(b=>b.onclick=closeAboutPage);
document.addEventListener('keydown',e=>{ if(e.key==='Escape'&&aboutPage.classList.contains('show')) closeAboutPage(); });
/* AMBIENT (2026-09-08): the lite page, ambient.html, over the app. It was an
   in-app mode (this view with the chrome hidden, and a link to the lite page);
   now the Ambient button opens the lite page itself in a frame that covers the
   window, starting at the current age and play state, and the app's loop idles
   beneath it. The page's own Close button (or Escape) posts back with the age
   and play state it reached, which the app takes up. Full screen is the page's
   own button. */
let _ambientFrame=null;
function openAmbient(){
  if(_ambientFrame)return;
  const host=document.createElement('div'); host.id='ambientHost';
  const f=document.createElement('iframe'); f.id='ambientFrame'; f.title='Ambient view';
  f.allowFullscreen=true; f.setAttribute('allow','fullscreen');
  f.src='ambient.html?embedded=1&age='+state.age.toFixed(2)+(state.playing?'':'&paused=1');
  host.appendChild(f); document.body.appendChild(host); _ambientFrame=host;
  state.playing=false; syncPlay();
}
function closeAmbient(m){
  if(!_ambientFrame)return;
  _ambientFrame.remove(); _ambientFrame=null;
  if(m&&Number.isFinite(m.age))jumpTo(Math.max(-250,Math.min(1000,m.age)));
  if(m&&typeof m.playing==='boolean'){state.playing=m.playing;syncPlay();}
  last=performance.now();
}
addEventListener('message',e=>{
  if(e.origin!==location.origin)return;
  const m=e.data; if(!m||m.tectonic!=='ambient')return;
  if(m.action==='close')closeAmbient(m);
});
document.addEventListener('keydown',e=>{if(_ambientFrame)return;   // the ambient page has the keys while it is up
  if(e.key===' '){e.preventDefault();state.playing=!state.playing;syncPlay();}
  // Arrow keys step one million years. Right is rightward on the timeline,
  // which is FORWARD in time and therefore a DECREASE in age. Ignored while a
  // text field or the range input has focus so it cannot fight them.
  if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
    const t=e.target&&e.target.tagName;
    if(t==='INPUT'||t==='TEXTAREA'||t==='SELECT')return;
    e.preventDefault();
    stepAge(e.key==='ArrowRight'?-1:1);
  }});

/* ---- markers ---- */
const MARKERS=[[1000,'Rodinia'],[720,'Cryogenian'],[541,'Cambrian'],[445,'Ordovician'],[300,'Pangaea'],[252,'End-Permian'],[66,'K–Pg'],[0,'Now'],[-250,'+250 Myr']];
function buildMarkers(){
  // numeric scale, so the era names sit against an absolute time axis
  const srow=$('#scalerow');
  const ticks=[1000,900,800,700,600,500,400,300,200,100,0,-100,-250];
  ticks.forEach(age=>{
    const e=document.createElement('div');
    e.className='tick'+(age===0?' zero':'');
    e.style.left=((1000-age)/1250*100)+'%';
    e.textContent = age>0?age : age===0?'0' : '+'+(-age);
    srow.appendChild(e);
  });
  const u=document.createElement('div');
  u.className='tick'; u.style.left='0%'; u.style.transform='translateX(0)';
  u.style.top='-13px'; u.style.color='#4d5663'; u.textContent='Ma';
  srow.appendChild(u);
  const row=$('#markrow');
  MARKERS.forEach(([age,name])=>{
    const e=document.createElement('div');e.className='mark'+(age===0?' now':'');
    e.style.left=((1000-age)/1250*100)+'%';e.textContent=name;
    e.onclick=()=>{state.age=age;syncSlider();updateReadout();};
    row.appendChild(e);
  });
  // gradient hint on track (deep time warm -> present blue -> future warm)
  $('#trackgrad').style.background='linear-gradient(90deg,#5a3a2a,#7a5a3a 18%,#3a5a6a 55%,#2a4a6a 80%,#5a3a3a)';
}

function resize(){
  renderer.setPixelRatio(renderScale());
  renderer.setSize(innerWidth,innerHeight);cam.aspect=innerWidth/innerHeight;cam.updateProjectionMatrix();
  const dpr=Math.min(devicePixelRatio,2);mcv.width=innerWidth*dpr;mcv.height=innerHeight*dpr;mcv.style.width=innerWidth+'px';mcv.style.height=innerHeight+'px';
  positionExtinct();
}
addEventListener('resize',resize);

function buildLegend(){
  $('#legend').innerHTML=`<div class="li"><span class="ln" style="background:#e8534e"></span>Ridge (spreading)</div>
  <div class="li"><span class="ln" style="background:#59b0d6"></span>Trench (converging)</div>
  <div class="li"><span class="ln" style="background:#e0b23a"></span>Transform fault<span style="color:#5c6675"> · today</span></div>
  <div class="li"><span class="dt" style="background:#ff7d3a"></span>Hotspot / plume</div>
  <div class="li"><span class="dt" style="background:#ffd257"></span>Erupting province</div>
  <div class="li"><span class="dt" style="background:#b08968"></span>Basalt province standing</div>
  <div class="li"><span class="dt" style="background:#c9d6e8"></span>Impact crater</div>
  <div class="li"><span class="dt" style="background:#8792a6"></span>Crater eroded, record remains</div>
  <div class="li" style="margin-top:5px;color:#5c6675;font-size:9.5px;max-width:150px;line-height:1.45">Boundaries and vectors in deep time are derived from the reconstruction's own motion.</div>`;
}

/* ================= boot ================= */
(async function(){
  initGL();
  await loadAll();
  ensureLabels();buildBoundaries();buildHotspots();buildVectors();buildMarkers();buildLegend();buildGmstChart();
  buildEraList();buildScList();buildExtinctionList();buildGlaciationList();buildClimateEventList();buildInterchangeList();markSidebarCurrent();
  /* A handle on the internals. Everything here is derived — label positions
     ride baked tracks, feature coordinates are back-advected —
     so when something does not appear on screen the only way to find out which
     stage dropped it is to be able to call that stage directly. */
  window.APP={state,DATA,mat,TEXCACHE,labelPos,projectLL,curFrame,elevField,elevAtLL,   // mat/TEXCACHE: the harness reads uniforms and residency
              loader:()=>({pending:[..._bmPending.keys()],upQ:_upQ.map(q=>q.k+q.i),missing:[..._bmMissing],frame:_frameNo,
                           mb:Math.round(_texBytes/1048576),hidden:document.hidden,scrubbing:_scrubbing,
                           queued:LOADER.queue.length,active:LOADER.active,stats:{...LOADER.stats},
                           decodeMs:Math.round(_decodeEMA),wanted:wantedFrames(),retry:_fieldRetryAt.size}),   // the decode/upload queues and the broker, for the harness
              labelVisible,layoutLabels,hotspotsNow,intervalAt,lifeAt,biomesAt,
              selectAt,showFeature,showEvent,jumpTo,featurePos,
              /* step() drives one frame by hand. Needed because a headless or
                 backgrounded tab reports document.hidden, and the browser then
                 never fires requestAnimationFrame — the app looks frozen when
                 it is simply not being asked to draw. */
              step(){loop(performance.now(),true);},
              /* ---- VISUAL-VERIFICATION HARNESS ----------------------------
                 Every "I checked it on screen" claim in this project runs
                 through here, because doing it by hand went wrong in three
                 separate ways and each one produced confident, wrong reports:

                 1. STALE FRAMES. A backgrounded tab gets no requestAnimationFrame,
                    so setting state changed nothing on screen and a screenshot
                    returned the previous frame. step() already existed for this
                    and was simply never used.
                 2. THE CAMERA WAS AIMED BY GUESS. rot was assumed to be minus
                    the centre longitude. It is not: ll2v puts the XZ angle at
                    lon+90, so centre longitude = -rot - 90. Ninety degrees out,
                    which is why asking for the Mediterranean gave the Appalachians.
                 3. NOTHING EVER CHECKED. There was no step between "aim" and
                    "screenshot" that could fail, so a mis-aimed camera was
                    indistinguishable from a correct one until a human looked.

                 lookAt derives the rotation instead of assuming it, forces a
                 frame, and then PROJECTS THE TARGET BACK and reports where it
                 actually landed. If offCentre is not small, the view is wrong
                 and the screenshot must not be believed. */
              lookAt(lon, lat, o){
                o = o || {};
                // exact inverse of ll2v's XZ angle; no assumption involved
                state.rot = -((lon + 90) * DEG);
                state.tilt = lat * DEG;
                /* CLAMP TO WHAT THE UI CAN REACH. The wheel and pinch handlers
                   both clamp to [ZOOM_IN, 5]; this path wrote state.zoom raw, so a
                   verification shot could render a camera no user can get to.
                   At 1.0 the terrain smears into long radial spikes,
                   and a whole round was spent measuring "whole-globe interiors"
                   from shots taken at zoom 1.0 -- which were not globes at all
                   but streaked close-ups. An instrument that can reach states
                   the app cannot will keep reporting defects that do not exist. */
                if (o.zoom != null) state.zoom = Math.max(ZOOM_IN, Math.min(5, o.zoom));
                if (o.gtilt != null) state.gtilt = o.gtilt;
                if (o.head != null) state.head = o.head;
                if (o.age != null) jumpTo(o.age);
                // A HIDDEN PANE HAS A 0x0 VIEWPORT. innerWidth and innerHeight go
                // to zero, the camera aspect goes to NaN, and projectLL -- which
                // scales NDC by innerWidth -- returns null. That single fact is
                // behind every unreliable visual check in this project: the page
                // was not frozen, it had no size. Give it one explicitly.
                const W = o.w || 1200, H = o.h || 900;
                if (!innerWidth || !innerHeight || o.w) {
                  renderer.setSize(W, H, false);
                  cam.aspect = W / H; cam.updateProjectionMatrix();
                }
                // twice: the first pass updates matrices the projection reads
                loop(performance.now()); loop(performance.now());
                // Measured in NDC, not pixels, so the answer does not depend on
                // a viewport that may not exist. Centre is (0,0); z<1 is in front.
                const v = ll2v(lon, lat, 1.02).applyMatrix4(globe.matrixWorld).project(cam);
                const off = Math.hypot(v.x, v.y);
                return {ok: v.z < 1 && off < 0.10,
                        offNDC: +off.toFixed(4),
                        px: Math.round(off * W / 2),
                        centreLon: -(state.rot / DEG) - 90, centreLat: state.tilt / DEG,
                        viewport: W + 'x' + H, age: state.age};
              },
              /* Full-resolution crop, rendered on demand. The browser pane
                 downsamples to 800x450, which is below the scale of several
                 artefacts this project has chased -- so eyeballing the pane is
                 not a check, it is a vibe. */
              snap(w, h, cx, cy, opts){
                /* FORCED, since the port round: the loop's idle cadence would
                   otherwise skip this draw, and a read-back in a task other than
                   the one that drew is empty without a preserved buffer. */
                loop(performance.now(), true);
                const c = renderer.domElement, gl = renderer.getContext();
                w = w || 480; h = h || 480;
                const x0 = Math.max(0, Math.round((cx != null ? cx : c.width / 2) - w / 2));
                const y0 = Math.max(0, Math.round((cy != null ? cy : c.height / 2) - h / 2));
                const px = new Uint8Array(w * h * 4);
                gl.readPixels(x0, y0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, px);
                let sum = 0; for (let i = 0; i < px.length; i += 4) sum += px[i] + px[i+1] + px[i+2];
                if (sum === 0) return {error: 'empty framebuffer -- nothing was drawn'};
                const cv = document.createElement('canvas'); cv.width = w; cv.height = h;
                const ctx = cv.getContext('2d'), im = ctx.createImageData(w, h);
                for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
                  const s = ((h - 1 - y) * w + x) * 4, d = (y * w + x) * 4;
                  im.data[d] = px[s]; im.data[d+1] = px[s+1];
                  im.data[d+2] = px[s+2]; im.data[d+3] = 255;
                }
                ctx.putImageData(im, 0, 0);
                /* LABELS, DRAWN IN. They live in a DOM overlay, so a readPixels
                   capture of the WebGL canvas never contained them -- which meant
                   every label bug had to be verified numerically and taken on
                   trust. The DOM positions are no use either: layoutLabels sizes
                   from innerWidth, which is 0 in a hidden pane, so every element
                   reports a rect at the origin.

                   So project them here instead, with the same camera the frame
                   was rendered with. No DOM, no viewport, works headless.

                   Crop mapping: readPixels takes y0 from the BOTTOM, and the loop
                   above flips into a top-down image, so the crop's top edge in
                   top-down canvas coordinates is height - y0 - h. */
                if (opts && opts.labels) {
                  const topY = c.height - y0 - h;
                  const fi = curFrame().i;
                  ctx.font = '600 13px system-ui, sans-serif';
                  ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
                  ctx.lineJoin = 'round';
                  let drawn = 0;
                  /* Mirror layoutLabels' zoom declutter (2026-08-01): this
                     capture path projects labels itself, so without the same
                     tiering every verification frame carried dozens of names
                     the LIVE page no longer shows -- the instrument must
                     match the instrumented. */
                  /* ...AND MIRROR ITS PLACEMENT TOO, which for a long time this
                     did not. The sort above was carried across from
                     layoutLabels; the greedy ring placement and the collision
                     test below it were not, so this path drew every name onto
                     its bare anchor and stacked whatever landed together. It
                     produced "TibTibetan Plateaudra" in a Himalaya shot and got
                     reported as a label bug, when the live page at the same
                     framing draws 63 names with zero overlapping pairs (probed
                     via evalq). An instrument that reimplements half a rule
                     reports the half it left out as a defect in the subject. */
                  const placedS=[], leadS=[];
                  const minPriS=0, capS=Infinity;
                  const cand=[];
                  for (const L of (DATA.labels || [])) {
                    if ((PRI[L.t]||40)+(L.w||0) < minPriS) continue;
                    cand.push(L);
                  }
                  cand.sort((a,b)=>((PRI[b.t]||40)+(b.w||0))-((PRI[a.t]||40)+(a.w||0)));
                  for (const L of cand) {
                    if (drawn >= capS) break;
                    if (!labelVisible(L)) continue;
                    const sp = labelPos(L);
                    /* OCCLUSION IS A NORMAL TEST, NOT A DEPTH TEST. z < 1 only
                       says "inside the far plane", which every point on the far
                       side of the globe also satisfies -- so the first version
                       of this drew Yilgarn Craton and Lachlan Orogen across
                       North America. The globe is opaque: a label is visible
                       only where its own surface normal faces the camera, which
                       is the test projectLL already uses. */
                    const lp = ll2v(sp[0], sp[1], 1.02);
                    const wp = lp.clone().applyMatrix4(globe.matrixWorld);
                    const nrm = lp.clone().applyQuaternion(globe.quaternion).normalize();
                    const toCam = cam.position.clone().sub(wp).normalize();
                    if (nrm.dot(toCam) < 0.12) continue;    // over the horizon
                    const v = wp.clone().project(cam);
                    if (v.z >= 1) continue;
                    const px = (v.x * 0.5 + 0.5) * c.width - x0;
                    const py = (1 - (v.y * 0.5 + 0.5)) * c.height - topY;
                    if (px < -60 || py < -20 || px > w + 60 || py > h + 20) continue;
                    /* Same RINGS, same test, same give-up-and-drop as the live
                       placer. Widths come from measureText rather than a DOM
                       rect, which is the whole reason this path exists. */
                    const tw = ctx.measureText(L.n).width + 6, th = 15;
                    let put = null;
                    for (const [ox, oy] of RINGS) {
                      const x = px + ox, y = py + oy;
                      if (x - tw/2 < 2 || x + tw/2 > w - 2 ||
                          y - th/2 < 2 || y + th/2 > h - 2) continue;
                      let hit = false;
                      for (const r of placedS)
                        if (Math.abs(x - r.x) < (tw + r.w)/2 + 2 &&
                            Math.abs(y - r.y) < (th + r.h)/2 + 2) { hit = true; break; }
                      if (!hit) { put = {x: x, y: y}; break; }
                    }
                    if (!put) continue;              // no room: drop it, as the app does
                    placedS.push({x: put.x, y: put.y, w: tw, h: th});
                    if (Math.hypot(put.x - px, put.y - py) > 17)
                      leadS.push([px, py, put.x, put.y]);
                    ctx.strokeStyle = 'rgba(0,0,0,0.85)'; ctx.lineWidth = 3.5;
                    ctx.strokeText(L.n, put.x, put.y);
                    ctx.fillStyle = (L.t === 'ocean' || L.t === 'sea')
                                    ? '#bcd8ee' : '#ffffff';
                    ctx.fillText(L.n, put.x, put.y);
                    drawn++;
                  }
                  /* A pushed name points at the wrong ground without one. */
                  if (leadS.length) {
                    ctx.strokeStyle = 'rgba(255,255,255,0.38)'; ctx.lineWidth = 1;
                    ctx.beginPath();
                    for (const ld of leadS) { ctx.moveTo(ld[0], ld[1]); ctx.lineTo(ld[2], ld[3]); }
                    ctx.stroke();
                  }
                  return {png: cv.toDataURL('image/png').slice(22), w: w, h: h,
                          labelsDrawn: drawn};
                }
                return {png: cv.toDataURL('image/png').slice(22), w: w, h: h};
              },
              /* Render and POST the pixels to build/verify_server.py, which
                 writes them to build/verify/. This is the only route that works
                 with the pane hidden: an anchor-click download needs a visible
                 document and silently does nothing without one. */
              async shoot(name, size, cx, cy, opts){
                const s = APP.snap(size || 600, size || 600, cx, cy,
                                   opts || {labels: true});
                if (s.error) return s;
                try{
                  const r = await fetch('http://127.0.0.1:8901/' + (name || 'shot'),
                                        {method: 'POST', body: s.png});
                  return {saved: await r.text(), bytes: s.png.length};
                }catch(e){ return {error: 'receiver not running? ' + e.message}; }
              },
              /* WORLD SHEETS (WP-10). status() lists what is baked; bake(i)
                 finishes keyframe i's sheet synchronously (all strips now);
                 png(i) reads a finished sheet back as RGBA (alpha = ocean
                 mask, 0.5 water / 1 land -- see the FRAG note on why not 0)
                 for verification and for build/bake_sheets.py. */
              sheets:{
                status(){return {mode:liteMode,w:SHEET_W,h:SHEET_H,lite:globe.material===liteMat,frames:_liteFrames,holds:_liteHolds,fieldHolds:_fieldHolds,bakes:_bakesStarted,held:SHEETS.size,keep:SHEET_KEEP,dir:SHEET_DIR,shippedW:SHEET_MANIFEST&&SHEET_MANIFEST.w,
                  job:_bakeJob?{i:_bakeJob.i,row:_bakeJob.row}:null,
                  ready:[...SHEETS].filter(([i,s])=>s.ready).map(([i])=>i)};},
                bake(i){
                  if(!_sheetKindsResident(i))return {pending:true};
                  let s=SHEETS.get(i);
                  if(s&&!s.rt){_sheetDrop(i);s=null;}          // re-bake over a shipped one
                  if(!s){s=_sheetSlot(i,[i]);if(!s)return {error:'no slot'};}
                  _bakeJob={i:i,rt:s.rt,row:0};
                  while(_bakeJob)_bakeStrips();
                  return {ready:true,i:i};
                },
                ground(i){return sheetFromGround(i);},
                png(i){
                  const s=SHEETS.get(i); if(!(s&&s.ready&&s.rt))return {error:'sheet '+i+' not baked here'};
                  const w=SHEET_W,h=SHEET_H,px=new Uint8Array(w*h*4);
                  renderer.readRenderTargetPixels(s.rt,0,0,w,h,px);
                  const cv=document.createElement('canvas');cv.width=w;cv.height=h;
                  const ctx=cv.getContext('2d'),im=ctx.createImageData(w,h);
                  // readback row 0 is the bottom of the target (uv.y 0, the south pole); a PNG wants north on top
                  for(let y=0;y<h;y++){im.data.set(px.subarray((h-1-y)*w*4,(h-y)*w*4),y*w*4);}
                  ctx.putImageData(im,0,0);
                  return {png:cv.toDataURL('image/png').slice(22),w:w,h:h};
                }},
              /* The picture against the request: mode, the pair asked for,
                 the pair shown, whether detail is still arriving, and for
                 how long the current state has been showing. */
              surface(){return {mode:_surface.mode,req:[..._surface.req],shown:[..._surface.shown],preview:_surface.preview,
                                refining:_surface.refining,ms:Math.round(performance.now()-_surface.since),
                                bound:{..._bound},previewReady:_previewReady};},
              /* The cloud layer's own account: what is visible, the fade, the
                 clock, whether the image has landed and the rain is coherent. */
              weather(){const cu=clouds.material.uniforms;
                return {globe:clouds.visible,shadow:cloudShadow.visible,map:mapClouds.visible,
                        fade:+(loop._cloudFade||0).toFixed(3),uCloud:+cu.uCloud.value.toFixed(3),
                        animated:TectonicPolicy.weatherActive(state,document.hidden)&&_surface.mode==='full',
                        time:+cu.uWeatherTime.value.toFixed(2),image:!!_cloudTex,storms:cu.uStormN.value.x*(cu.uStormN.value.y>0),blend:+cu.uCloudDetailBlend.value.toFixed(3),
                        rainReady:cu.uRainReady.value,era:cu.uEra.value,mapCloud:+mapClouds.material.uniforms.uCloud.value.toFixed(3),
                        ground:_ground?{active:!!_ground.active,full:_ground.full,strips:_ground.strips}:null,
                        layers:{clouds:state.layers.clouds!==false,weather:state.layers.weather!==false},
                        extraMB:Math.round(_extraBytes/1048576)};},
              carveInputs,
              /* The timeline in motion: which pictures stand for the age, the carried ground, and what is held. */
              motion(){const p=_mo.pic,L=liteMat.uniforms; return {s:[_surface.mode,p?A5(p.i)+'/'+A5(p.j)+(p.own?'':'!'):'-',L.uFull.value.x.toFixed(1)+L.uFull.value.y.toFixed(1),'p'+L.uPair.value.toFixed(1)].join(' '),
                minis:[MINIS.size,[...MINIS.values()].filter(m=>m.blob).length,[...MINIS.values()].filter(m=>m.tex).length],files:_miniFiles?Object.keys(_miniFiles).length:0,sheets:[...SHEETS.keys()].filter(sheetReady).map(A5),log:_mo.log,took:_mo.took,rolled:_mo.rolled,rollS:+_mo.rollS.toFixed(1),
                refs:[...(_pyr.ref?[_pyr.ref]:[]),..._refs].map(r=>({age:r.age,k:r.k,n:r.tiles.size,w:r.w,mov:r.mov,done:r.done,it:r.it})),mode:_surface.mode,tracks:!!DATA.platetrack.older,p:_bound.p<0?null:A5(_bound.p)}; function A5(k){return DATA.timeline[k].age;} },
              /* The ground pyramid: what the view needs, what it has, and how the window stands. */
              /* What keeps the ground from coming to rest: the tiles that have not risen, with their corners and what stands at them. */
              pyrStuck(){ const A=_pyr.ref, o=[]; for(const t of _pyr.tiles.values())if(t.img&&t.a<1&&o.length<6){ const T=TectonicCarve, nc=T.cols(t.L,t.r), nb=[]; for(let j=0;j<4;j++){ const lo=(t.c+(j&1))/nc, r1=t.r+(j>>1); for(let i=0;i<4;i++){ const r=r1-(i>>1); if(r<0||r>=T.rows(t.L))continue; const n=T.cols(t.L,r), c=((Math.floor(lo*n+(i&1?-1e-4:1e-4))%n)+n)%n, q=latAt(t.L,r,c), x=_pyr.tiles.get(q.id); nb.push([j,q.id,q.nd===_pyr.stamp?'wanted':'',x?(x.img?'drawn':'no picture')+' state '+x.state+(x.sea?' sea':''):'none',x&&_pyrHolds(x,A)?'held':''].join(' ')); } }
                  o.push({id:t.id,a:t.a,k:t.k,held:_pyrHolds(t,A),since:Math.round(performance.now()-t.born),nb:nb.filter(x=>!/drawn state \d( sea)? $/.test(x))}); }
                return {dirty:_pyr.dirty,busy:_pyr.busy,left:_pyr.left,level:[_pyr.level,_gs.L],ref:A&&{k:A.k,up:A.up,up1:A.up1,cover:A.cover,done:A.done,low:!!A.low,lvS:A.lvS},refs:_refs.map(r=>({age:r.age,rise:r.rise,w:r.w,n:r.tiles.size})),since:Math.round(performance.now()-(loop._sigAt||0)),laid:_pyr.laid,drawn:_pyr.drawn,tiles:o}; },
              pyramid(){const v=_pyr.view, L=_pyr.level||0; let fine=0,any=0; if(v&&L)for(const p of v.pts){ let b=0; for(let l=L;l>0&&!b;l--){ const g=pyrLattice(l), R=g.at.length, r=Math.min(R-1,Math.floor((Math.asin(p.y)/Math.PI+0.5)*R)), c=Math.floor((Math.atan2(p.z,-p.x)/(2*Math.PI)+1)*g.nc[r])%g.nc[r], T=_pyr.tiles.get(l+'_'+r+'_'+c); if(T&&T.img)b=l; } if(b===L)fine++; if(b)any++; }
                return {gpucut:{on:!!_cg.G,n:_cg.n,built:_cg.ms,why:_cg.why},gpuread:{on:_wg.on,off:_wg.off,sure:_wg.sure,n:_wg.n,bad:_wg.bad},prof:Object.fromEntries(Object.entries(_prof).map(([k,p])=>[k,[p[0],+p[1].toFixed(1),+p[2].toFixed(0)]])),on:pyrWanted(),busy:_pyr.busy,failed:_pyr.failed,level:L,left:_pyr.left,need:_pyr.need,fine:v?fine/v.pts.length:0,any:v?any/v.pts.length:0,tiles:_pyr.tiles.size,stack:_stack?[_stack.cap,_stack.free.length]:null,refs:_refs.length,
                        cut:_pyr.cut,drawn:_pyr.drawn,laid:_pyr.laid,flight:_pyr.flight,workers:_pyr.pool.length,most:_workers,count:_poolN,card:_pyr.card,machine:MACHINE,budget:Math.round(_pyr.px),ms:Math.round(_pyr.ms),warm:_pyr.warmMs,win:_gs.rt?[_gs.rt.width,_gs.rt.height]:null};},
              ground(){return _ground?{active:!!_ground.active,w:_ground.w,h:_ground.h,samples:_ground.samples,full:_ground.full,strips:_ground.strips,
                                        MB:Math.round(_ground.w*_ground.h*4*(1+_ground.samples)/1048576),on:GROUND_ON}:{active:false,on:GROUND_ON};},
              gl:{mat,scene,globe,atmo,clouds,renderer,cam,
                  materials:{terrain:mat,lite:liteMat,preview:previewMat,clouds:clouds.material,shadow:cloudShadow.material,mapClouds:mapClouds.material}}};
  // Do NOT reset the age here — the opening age is a deliberate choice made in
  // `state`, and hard-coding 0 quietly overrode it.
  syncSlider();updateReadout();syncPlay();syncDir();
  document.querySelectorAll('.tog[data-layer]').forEach(t=>t.classList.toggle('on',!!state.layers[t.dataset.layer]));
  const qb=$('#qualBtn'); if(qb){qb.addEventListener('click',cycleQuality);applyQuality();}
  setInterval(updateReadout,120);
  $('#load').classList.add('done');
  // When the globe first became usable, measured inside the page. The number
  // that matters for this app is not DOMContentLoaded but this: how long until
  // there is an Earth to look at.
  window.__readyAt=performance.now();
  requestAnimationFrame(loop);
  // The globe is on screen and interactive by here; the rest of the timeline
  // fills in behind it, nearest-to-the-viewer first.
  startPrefetch();
  loadPreview();
})();
