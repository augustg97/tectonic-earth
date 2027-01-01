/* The carving's own checks (README 5.26). node build/carve_test.js
   A made-up range beside a sea, run as six levels of tiles: every cell drains
   to the sea or the rim, rivers never climb, the same tile comes out the same
   twice, and the packed picture says what the arrays say. */
const C=require('../web/carve.js'), assert=require('assert');
const N=C.N, NN=N*N, hash=(x,y)=>{const s=Math.sin(x*127.1+y*311.7)*43758.5453; return s-Math.floor(s);};
const noise=(x,y)=>{const i=Math.floor(x),j=Math.floor(y),f=x-i,g=y-j,u=f*f*(3-2*f),v=g*g*(3-2*g);
  return (hash(i,j)*(1-u)+hash(i+1,j)*u)*(1-v)+(hash(i,j+1)*(1-u)+hash(i+1,j+1)*u)*v;};
function inputs(level,r,c){   // also stripes of folds, flat beds and dry ground (3.43)
  const w=C.tileWin(level,r,c), a=new Float32Array(NN*8);
  for(let y=0;y<N;y++)for(let x=0;x<N;x++){ const i=(y*N+x)*4, X=(w.u+(x+0.5)/N*w.du)*40030, Y=(w.v+(y+0.5)/N*w.dv)*20015, dx=X-20400;
    a[i]=dx<-300?-2000:(dx+300)*0.4+2600*Math.exp(-dx*dx/40000)+260*noise(X/60,Y/60); a[i+1]=0.5; a[i+2]=0.6; a[i+3]=0;
    a[NN*4+i]=99; a[NN*4+i+1]=0; a[NN*4+i+2]=Math.floor((Math.max(-1,Math.min(1,3*noise(X/9,Y/90)-1.5))*0.5*(Y%600<300?1:0)+0.5)*63+0.5)*256+(X%500<250?15:0)*16+(Y%900<450?15:0); a[NN*4+i+3]=noise(X/4,Y/4); }
  return a;
}
let par=null, at=[1,8,16];
for(let L=1;L<=C.LEVELS;L++){
  const [,r,c]=at, inp=inputs(L,r,c), t0=Date.now(), o=C.carve(L,r,c,inp,par), ms=Date.now()-t0, p=C.carve(L,r,c,inp,par);
  let bad=0,climb=0,land=0; for(let i=0;i<NN;i++){ assert(isFinite(o.z[i])&&isFinite(o.A[i]),'a hole in the ground');
    if(o.z[i]!==p.z[i])bad++; if(inp[i*4]<=0)continue; land++; const q=o.rec[i]; if(q!==i&&o.A[i]>1500&&o.z[q]>o.z[i]+5)climb++; }
  assert.strictEqual(bad,0,'not the same twice'); assert(climb<land*0.002,'rivers climb at '+climb+' cells');
  const px=C.pack(o); assert.strictEqual(px.length,NN*12);
  // the compiled copy (build/carve.c) cuts the same ground; on the level ground of the finest tiles which way a cell drains hangs on the last bits
  const t1=Date.now(), q=C.fast(L,r,c,inp,par), msw=Date.now()-t1; assert(q,'no compiled copy: python3 build/build_carve_wasm.py');
  let same=0, off=0; const qz=q.z(); for(let i=0;i<NN;i++){ if(inp[i*4]<=0)continue; same+=q.rec[i]===o.rec[i]; off+=Math.abs(qz[i]-o.z[i]); } let pd=0; for(let i=0;i<NN*12;i++)pd+=Math.abs(px[i]-q.px[i]);
  assert(same>(L<5?0.75:0.35)*land&&off/land<40&&pd/NN/12<5,'the compiled copy differs: '+[same/land,off/land,pd/NN/12]);
  let amax=0; for(let i=0;i<NN;i++)amax=Math.max(amax,o.A[i]); assert(amax>(L<5?300:L<6?40:4),'nothing gathers');
  console.log('level',L,'land',land,'largest catchment',Math.round(amax),'climbing',climb,ms+' ms, compiled '+msw+' ms, mean difference '+(off/land).toFixed(1)+' m');
  const kp=C.readPar(C.keepPar(o)); for(let i=0;i<NN;i++)assert(Math.abs(kp.d[i]-o.d[i])<0.13&&Math.abs(kp.A[i]-o.A[i])<=0.0004*o.A[i]+0.01&&kp.rec[i]===o.rec[i],'the kept ground differs at '+i);
  par=kp; at=[L+1,r*2,c*2+(L>3?1:0)];
  const R=C.rows(L+1||1); if(L<C.LEVELS){ const k=C.parentOf(L+1,at[1],at[2]); at[2]+=0; assert(k[1]===r,'the child is in another row'); if(k[2]!==c)at[2]+=(c-k[2])*Math.round(C.cols(L+1,at[1])/C.cols(L,r)); }
}
console.log('carving checks pass');
