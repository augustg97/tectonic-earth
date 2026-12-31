/* CARVED GROUND (3.31): valleys cut by running water, worked out where you look.

   The maps hold height every 10 km. This cuts the ground between those points
   the way rain does. Each cell passes its water to the lowest neighbour, the
   water adds up downstream, and a cell is lowered by how much runs over it and
   how steeply: the stream-power law, with slopes creeping downhill and the
   land pushed back up toward the height the map gives. Ridges, side valleys,
   dry washes and flat valley floors come out of that by themselves.

   It runs on a fixed lattice of tiles in three sizes, each starting from the
   ground its parent has already carved, so a valley seen from far is the same
   valley from near, and moving the view never changes it. A tile is 256 cells
   with 32 more on every side, which it shares with its neighbours and is faded
   across. Plain arithmetic, no randomness beyond the noise in its inputs.

   The same file, with the compiled copy of itself, is the worker, the page's lattice arithmetic, and a module for
   node (build/carve_test.js). README 5.26. */
(function(root){
'use strict';
const CORE=256, PAD=32, N=CORE+2*PAD, ROWS=16, LEVELS=4;
const D2R=Math.PI/180, KMV=20015.09, KMU=40030.17;      // half and whole way round
/* Level 1 has 16 rows of tiles pole to pole (a cell is 4.9 km), each level
   after it twice as many. A band's tiles are as wide as they are tall at the
   latitude of its middle, and a child nests exactly in its parent. */
function cols(level,row){
  const r1=row>>(level-1), lat=(r1+0.5)/ROWS*180-90;
  return Math.max(4,Math.round(2*ROWS*Math.cos(lat*D2R)))<<(level-1);
}
function rows(level){return ROWS<<(level-1);}
function cellKm(level){return KMV/(rows(level)*CORE);}
/* The window a tile's N x N cells cover, in sheet coordinates (u east from the date line, v north from the south pole). */
function tileWin(level,row,col){
  const du=1/cols(level,row), dv=1/rows(level), p=PAD/CORE;
  return {u:(col-p)*du,v:(row-p)*dv,du:du*(1+2*p),dv:dv*(1+2*p)};
}
const parentOf=(level,row,col)=>level>1?[level-1,row>>1,col>>1]:null;

/* ---------- the carving ---------- */
const NN=N*N;
const _heapK=new Float64Array(NN+4), _heapI=new Int32Array(NN+4); let _hn=0;
function hpush(k,i){ let c=_hn++; while(c>0){const p=(c-1)>>1; if(_heapK[p]<=k)break; _heapK[c]=_heapK[p];_heapI[c]=_heapI[p];c=p;} _heapK[c]=k;_heapI[c]=i; }
function hpop(){ const r=_heapI[0], k=_heapK[--_hn], i=_heapI[_hn]; let p=0;
  for(;;){ let c=2*p+1; if(c>=_hn)break; if(c+1<_hn&&_heapK[c+1]<_heapK[c])c++; if(_heapK[c]>=k)break; _heapK[p]=_heapK[c];_heapI[p]=_heapI[c];p=c; }
  _heapK[p]=k;_heapI[p]=i; return r; }
/* A fixed scatter in 0..1 by cell, to break the ties on flat ground: a flat
   crossed by even steps drains in ruler-straight lines. */
const _tie=new Float32Array(NN);
{ let s=1234567; for(let i=0;i<NN;i++){ s=(Math.imul(s,1103515245)+12345)&0x7fffffff; const r=s/0x7fffffff; _tie[i]=2e-4+0.05*r*r*r; } }
const OFF=[-N-1,-N,-N+1,-1,1,N-1,N,N+1];

/* Where every cell sends its water: from the outlets inward (a priority
   flood, so a hollow fills to its lip and spills), then to the steepest
   neighbour of the filled surface. order runs from the outlets up. */
function route(z,fix,wx,S,corr){
  const {fz,rec,order,done,dst}=S; done.fill(0); _hn=0; let k=0;
  for(let i=0;i<NN;i++) if(fix[i]===3){ fz[i]=1e6; rec[i]=i; done[i]=1; } else if(fix[i]){ fz[i]=z[i]-(corr&&corr[i]?400:0); rec[i]=i; done[i]=1; hpush(fz[i],i); }
  while(_hn>0){
    const i=hpop(), zi=fz[i], x=i%N; order[k++]=i;
    for(let q=0;q<8;q++){
      const j=i+OFF[q]; if(j<0||j>=NN||done[j])continue; const jx=j%N; if(jx-x>1||x-jx>1)continue;
      const lip=zi+_tie[j]; const zj=corr&&corr[j]?z[j]-400:z[j]; fz[j]=zj>lip?zj:lip; rec[j]=i; done[j]=1; hpush(fz[j],j);
    }
  }
  for(let i=0;i<NN;i++){
    if(rec[i]===i)continue;
    const w=wx[(i/N)|0], dg=1/Math.sqrt(1+w*w), iw=1/w, zi=fz[i]; let b=0,bj=rec[i];
    /* The steepest neighbour, each judged with a fixed scatter of a third
       either way (Fairfield and Leymarie's rho8): eight compass directions
       comb every even slope into parallel gullies north, east and between. */
    let h=Math.imul(i+1,2654435761)>>>0;
    for(let q=0;q<8;q++){
      const j=i+OFF[q]; let s=zi-fz[j]; h=(Math.imul(h^(h>>>13),1597334677)+q)>>>0;
      if(s<=0)continue;
      s*=(q===3||q===4?iw:q===1||q===6?1:dg)*(0.66+0.68*((h>>>8)&1023)/1023);
      if(s>b){b=s;bj=j;}
    }
    rec[i]=bj; const d=Math.abs(bj-i); dst[i]=d===1?w:d===N?1:Math.sqrt(1+w*w);
  }
  return k;
}
function area(rec,order,n,run,A){ A.set(run); for(let q=n-1;q>=0;q--){const i=order[q], r=rec[i]; if(r!==i)A[r]+=A[i];} }
/* Two passes of a running mean, r cells each way: near enough a bell. */
function blur(a,r,t,o){
  const w=2*r+1;
  for(let p=0;p<2;p++){
    const src=p?o:a;
    for(let y=0;y<N;y++){ const b=y*N; let s=0; for(let x=-r;x<=r;x++)s+=src[b+(x<0?0:x)];
      for(let x=0;x<N;x++){ t[b+x]=s/w; const a1=x+r+1, a0=x-r; s+=src[b+(a1>N-1?N-1:a1)]-src[b+(a0<0?0:a0)]; } }
    for(let x=0;x<N;x++){ let s=0; for(let y=-r;y<=r;y++)s+=t[(y<0?0:y)*N+x];
      for(let y=0;y<N;y++){ o[y*N+x]=s/w; const a1=y+r+1, a0=y-r; s+=t[(a1>N-1?N-1:a1)*N+x]-t[(a0<0?0:a0)*N+x]; } }
  }
  return o;
}
const RIV=1500;                       // water that makes a river, in km2 of well-watered ground
/* The least a mapped river of size 0 to 3 carries. Kept above 2 RIV, so every
   mapped river is handed down to the finer tiles: the Rio Grande is a small
   river through dry country and was lost when only the great ones were. */
const carries=s=>3200*Math.pow(7,Math.max(s,0));
/* TO SCALE (3.35). These numbers were fitted to the Copernicus heights of six
   ranges (build/carve_scale.py): for each size of tile, how steep the ground is
   at every width of ridge from 1.2 to 80 km. Before, ridges 10 to 40 km apart
   were up to 1.7 times too tall and those 1 to 5 km apart a quarter to two
   thirds as steep as real ones. K cutting, up the uplift that keeps slopes
   steep, lift the hold on the map's own shape, creep the rounding of crests,
   un and kn how unevenly the land rises and resists: even ground cuts into
   long parallel combs, uneven ground into the short crooked ridges real ranges have. */
const P={K:[0.022,0.027,0.050,0.050], it:[24,9,7,6], noise:[0.10,0.20,0.25,0.30], lift:[0.20,0.10,0.10,0.10],
         up:[0.035,0.065,0.090,0.080], creep:[0.24,0.10,0.08,0.08], un:[2,3,3,3], kn:[1.5,1.5,1.5,1.5], wander:[2.5,1.5,0.5,0], bend:[0,3,8,8],
         fk:[1.6,2.2,2.4,2.2], fu:[1.4,2.0,2.4,2.0], sk:[0,1.4,2.0,2.0], fill:[0,1,1,1], plain:[0,1,1,1]};
/* The relief a 5 km stretch of ground has, metres, from what a 10 km map shows
   there: its height over the water and how much heights spread within 12 km.
   Fitted to 10,000 places in the same six ranges (correlation 0.84). Near a
   coast and on a plain it falls to nearly nothing, so narrow land keeps its
   plains and its hills stay hills. */
/* FLAT-LYING ROCK (3.43): beds of hard and soft stone one on another. Water works
   fast down through the soft ones and is held up by the hard, so slopes grow
   steps, and what is left between the valleys is tables. */
const ease=(a,b,x)=>{ x=(x-a)/(b-a); x=x<0?0:x>1?1:x; return x*x*(3-2*x); };
const strata=(z,a)=>{ if(a<0.02)return 1; const q=z/170, s=q-Math.floor(q); return Math.exp(a*(s<0.30?-1:0.45)); };
const reliefOf=(h,sd)=>{ const T=0.64*Math.pow(h+20,0.485)*Math.pow(sd+8,0.606); return T*T/(T+60)/Math.sqrt(1+T*T/1.0e6); };
/* inp: 8 floats a cell in two planes, from carveInputs(): height over the
   water, hardness, rain, lake depth | km to a mapped river, its size, three
   small numbers in one (grain of the folds 6 bits, layered rock 4, dryness 4), noise. par: {out of the parent, level, row, col}.
   Returns {z, A} as well as the picture channels, for the children. */
function carve(level,row,col,inp,par,opt){
  const o=Object.assign({},P,opt||{}), L=level-1, km=cellKm(level), half=NN*4;
  const F=()=>new Float32Array(NN);
  const zt=F(), z=F(), run=F(), A=F(), lr=F(), K=F(), wx=new Float64Array(N), t1=F(), lo=F(), ltz=F();
  const fix=new Uint8Array(NN), hold=new Uint8Array(NN);
  const S={fz:F(),rec:new Int32Array(NN),order:new Int32Array(NN),done:new Uint8Array(NN),dst:F()};
  const nc=cols(level,row), W=tileWin(level,row,col);
  for(let y=0;y<N;y++){ const lat=(W.v+(y+0.5)/N*W.dv-0.5)*Math.PI; wx[y]=Math.max(0.2,KMU*Math.cos(lat)/(nc*CORE)/km); }
  const cellA=km*km;
  for(let i=0;i<NN;i++){
    const zi=inp[i*4], rain=inp[i*4+2], lake=inp[i*4+3], zp0=Math.max(zi,0);
    zt[i]=zi; z[i]=zp0; A[i]=zp0*zp0;
    if(zi<=0)fix[i]=1; else if(lake>7)hold[i]=1;       // a lake keeps its level and passes its water on
    run[i]=cellA*wx[(i/N)|0]*(0.05+1.6*Math.max(rain,0));
    /* Dry mountains are as cut up as wet ones: the rain is rare, but nothing
       holds the slope when it comes. So the cutting falls off with the rain
       much more slowly than the water does. */
    const rw=0.05+1.6*Math.max(rain,0);
    K[i]=o.K[L]*(1.35-0.7*inp[i*4+1])*Math.sqrt(Math.max(rw,0.34+0.75*rw)/rw);
  }
  /* How much relief this ground has, and how unevenly it rises and resists: ns
     is the input noise less its own broad swells, which would only add hills
     the map does not have. */
  const ns=F(), un=F(), gf=F(), kd=F(), wd=F(), K0=F(); let wX=null, wY=null;
  for(let i=0;i<NN;i++){ const q=inp[half+i*4+2]|0; gf[i]=(q>>8)/31.5-1; if(Math.abs(gf[i])<0.02)gf[i]=0; kd[i]=((q>>4)&15)/15; wd[i]=(q&15)/15; K0[i]=Math.abs(gf[i]); }
  { const r=Math.max(1,Math.round(8.2/km)); blur(z,r,t1,lo); blur(A,r,t1,ltz); blur(K0,r,t1,un);
    /* Measured against Copernicus heights at 16 places (relief in 5 km, metres): a plain is laid down, not cut, and holds 1 to 10 m (Ganges 1, Amazon 3, Kalahari 1);
       a high plateau has less than its height says (Tibet 51); worn folds have more (Appalachians 48). */
    for(let i=0;i<NN;i++){ const sd=Math.sqrt(Math.max(ltz[i]-lo[i]*lo[i],0)), dl=wd[i]*(1-ease(15,60,sd)), w=(1-wd[i])*ease(4,30,z[i]);
      const fl=0.18+0.82*ease(6,26,sd), zc=z[i]>1500?z[i]-0.8*(1-ease(90,220,sd))*(z[i]-1500):z[i];
      lr[i]=(reliefOf(zc,sd)*(1-0.75*dl)+w*(30*ease(0.45,0.80,inp[i*4+1])+170*un[i]*ease(20,150,z[i])))*fl; K[i]*=0.1+0.9*fl; K[i]*=1-0.85*dl; gf[i]*=1-0.45*ease(450,900,lr[i]); un[i]=inp[half+i*4+3]; }
    blur(un,par?6:4,t1,ltz); for(let i=0;i<NN;i++)ns[i]=un[i]-ltz[i];
    for(let y=0;y<N;y++)for(let x=0;x<N;x++){ const i=y*N+x, j=Math.max(0,y-7)*N+Math.min(N-1,x+11);
      K[i]*=Math.exp(5*o.kn[L]*ns[j]*(1-0.6*Math.abs(gf[i]))-o.fk[L]*gf[i]); un[i]=Math.max(0,1+5*o.un[L]*ns[i]*(1-0.6*Math.abs(gf[i]))+o.fu[L]*gf[i]); }
    /* The parent's ground is read a cell or so to one side, by the slow part of
       the same noise. A river of the parent's runs from cell to cell in eight
       directions, and copied as it stands an 80 km reach stayed ruler-straight
       however finely it was cut. */
    if(par){ wX=F(); wY=F(); for(let y=0;y<N;y++)for(let x=0;x<N;x++){ const i=y*N+x; wX[i]=o.bend[L]*ltz[i]; wY[i]=o.bend[L]*ltz[Math.max(0,y-19)*N+Math.min(N-1,x+17)]; } } }
  /* The map's own shape without the creases along its 10 km grid: they drew as
     ruled north-south and east-west lines once the light fell on the true slope. */
  const zs=F(); blur(zt,Math.max(1,Math.round(3.4/km)),t1,zs);
  // the starting surface: the parent's ground, or the map's own, roughened
  let pz=null;
  if(par){
    pz=F(); const o0=par.col===undefined?0:0, px=(col&1)*CORE/2+PAD-PAD/2, py=(row&1)*CORE/2+PAD-PAD/2;
    for(let y=0;y<N;y++){ for(let x=0;x<N;x++){
        const i=y*N+x, gy=py+(y+0.5)*0.5-0.5+wY[i], y0=Math.floor(gy), fy=gy-y0, gx=px+(x+0.5)*0.5-0.5+wX[i], x0=Math.floor(gx), fx=gx-x0, b=y0*N+x0;
        pz[y*N+x]=(par.d[b]*(1-fx)+par.d[b+1]*fx)*(1-fy)+(par.d[b+N]*(1-fx)+par.d[b+N+1]*fx)*fy; } }
  }
  for(let i=0;i<NN;i++){
    if(fix[i]||hold[i]){z[i]=zt[i]; continue;}
    z[i]=Math.max(zs[i]+(pz?pz[i]:0)+ns[i]*lr[i]*o.noise[L], Math.min(zt[i],0.5));
    // the mapped rivers have already cut their beds
    const rd=inp[half+i*4], rs=inp[half+i*4+1];
    if(!pz&&rd<26){ const g=1-rd/26, h=Math.max(0,1-rd/8); z[i]-=Math.min((14+16*rs)*g*g+(16+18*rs)*h,0.7*zt[i]); }
  }
  let corr=null, known=null; const fed=new Uint8Array(NN);
  // the rim drains out, and what the parent sends in across it comes in
  for(let x=0;x<N;x++){ for(const i of [x,(N-1)*N+x,x*N,x*N+N-1])fix[i]=fix[i]||2; }
  if(par){ const px=(col&1)*CORE/2+PAD-PAD/2, py=(row&1)*CORE/2+PAD-PAD/2, M=N/2;
    /* The rivers the parent found are the same rivers here: their cells are a
       trough in this tile's routing too, so no river changes its mind between
       two sizes of tile, or between two tiles side by side. */
    corr=new Uint8Array(NN); known=F();
    for(let y=Math.max(0,py-1);y<py+M+1&&y<N;y++)for(let x=Math.max(0,px-1);x<px+M+1&&x<N;x++){ const i=y*N+x, r=par.rec[i]; if(par.A[i]<2*RIV||r===i)continue;
      const ax=(x-px)*2+0.5, ay=(y-py)*2+0.5, bx=((r%N)-px)*2+0.5, by=(((r/N)|0)-py)*2+0.5;
      for(let k=0;k<=4;k++){ let X=Math.round(ax+(bx-ax)*k/4), Y=Math.round(ay+(by-ay)*k/4); const j=Math.min(N-1,Math.max(0,Y))*N+Math.min(N-1,Math.max(0,X)); X=Math.round(ax+(bx-ax)*k/4-2*wX[j]); Y=Math.round(ay+(by-ay)*k/4-2*wY[j]); if(X>=0&&Y>=0&&X<N&&Y<N){corr[Y*N+X]=1;if(par.A[i]>known[Y*N+X])known[Y*N+X]=par.A[i];} } }
    const inside=(x,y)=>x>=px&&x<px+M&&y>=py&&y<py+M;
    for(let k=0;k<M;k++)for(const [x,y] of [[px+k,py-1],[px+k,py+M],[px-1,py+k],[px+M,py+k]]){
      if(x<0||y<0||x>=N||y>=N)continue; const i=y*N+x, r=par.rec[i], rx=r%N, ry=(r/N)|0;
      if(r===i||!inside(rx,ry)||par.A[i]<4*cellA)continue;
      let b=-1,bz=1e9; const cx=(rx-px)*2, cy=(ry-py)*2;
      for(let dy=0;dy<2;dy++)for(let dx=0;dx<2;dx++){ const j=Math.min(N-2,Math.max(1,cy+dy))*N+Math.min(N-2,Math.max(1,cx+dx)); if(z[j]<bz){bz=z[j];b=j;} }
      run[b]+=par.A[i];
      if(par.A[i]>=2*RIV)for(let q=0;q<4*N;q++){ const e=q<N?q:q<2*N?(N-1)*N+q-N:q<3*N?(q-2*N)*N:(q-3*N)*N+N-1; if(Math.hypot(e%N-cx,((e/N)|0)-cy)<4.5)fix[e]=fix[e]===1?1:3; }   // it comes in here, so it cannot leave here
    }
  }else{   // the coarsest tiles have no parent: a mapped river brings its own water
    /* The mapped rivers are known, the ground under them only every 10 km, with
       humps no river would climb. So a river's cells are a trough in the
       routing, each connected river leaves by the sea or by its lowest end at
       the rim, and its other ends bring water in instead of letting it out. */
    const lab=new Int32Array(NN), st=new Int32Array(NN), rd=i=>inp[half+i*4]; let nl=0;
    corr=new Uint8Array(NN); known=F(); for(let i=0;i<NN;i++) if(rd(i)<0.75*km&&fix[i]!==1){corr[i]=1; known[i]=carries(inp[half+i*4+1]);}
    for(let i0=0;i0<NN;i0++){ if(!corr[i0]||lab[i0])continue; let h=0,sea=false; lab[i0]=++nl; st[h++]=i0; const ends=[];
      for(let q=0;q<h;q++){ const i=st[q], x=i%N; if(fix[i]===2)ends.push(i);
        for(let k=0;k<8;k++){ const j=i+OFF[k]; if(j<0||j>=NN)continue; const jx=j%N; if(jx-x>1||x-jx>1)continue; if(fix[j]===1)sea=true; if(corr[j]&&!lab[j]){lab[j]=nl;st[h++]=j;} } }
      ends.sort((a,b)=>zt[a]-zt[b]); let keep=sea?-1:ends[0], last=-1e9;
      for(const e of ends){ const x=e%N,y=(e/N)|0; if(keep>=0&&Math.hypot(x-keep%N,y-((keep/N)|0))<4)continue;
        const inn=Math.min(N-2,Math.max(1,y))*N+Math.min(N-2,Math.max(1,x)); fix[e]=3; if(!ends.some(f=>f!==e&&fed[f]&&Math.hypot(x-f%N,y-((f/N)|0))<5)){fed[e]=1;run[inn]+=carries(inp[half+inn*4+1]);} }
    }
  }
  // the long shape the uplift holds the land to
  // a known river carries at least what it is known to carry, also where it leaves this tile for a while and comes back
  const spine=known?F():null;
  const gather=()=>{ area(S.rec,S.order,n,run,A); if(!known)return;
    /* only on the thread of it: of a river's cells side by side, the one that already carries the most */
    spine.fill(0); for(let i=N;i<NN-N;i++){ if(!(known[i]>A[i]))continue; const r=S.rec[i], x=i%N; if(x<1||x>N-2||r===i)continue; let top=true;
      for(let k=0;k<8;k++){ const j=i+OFF[k]; if(j===r||j===S.rec[r]||!known[j])continue; if(A[j]>A[i]&&S.rec[j]!==i){top=false;break;} }
      if(top)spine[i]=known[i]; }
    for(let i=0;i<NN;i++)if(spine[i]>A[i])A[i]=spine[i]; };
  const R=par?6:9, base=F(); for(let i=0;i<NN;i++)base[i]=z[i]; blur(base,R,t1,ltz);
  const its=o.it[L]; let n=0;
  /* Water finds its way over rougher ground than is drawn: on the coarse tiles
     the even slopes between two heights of the map sent whole rivers ruler-
     straight along the grid for 100 km, and every finer tile cut them deeper. */
  const rz=F(), wan=o.wander[L], flow=()=>{ if(!wan){ rz.set(z); return route(z,fix,wx,S,corr); } for(let i=0;i<NN;i++)rz[i]=z[i]+(fix[i]||hold[i]?0:ns[i]*wan*(60+0.5*lr[i])); return route(rz,fix,wx,S,corr); };
  for(let it=0;it<its;it++){
    n=flow(); gather();
    blur(z,R,t1,lo);
    for(let i=0;i<NN;i++){ if(fix[i]||hold[i])continue;
      const u=o.lift[L]*(ltz[i]-lo[i])+o.up[L]*lr[i]*un[i]; z[i]+=u>-20?u:-20;
      // silt: a hollow the water has to fill is filled most of the way
      const f=S.fz[i]-rz[i]; if(f>0&&!(corr&&corr[i]))z[i]+=0.6*f;
    }
    const {rec,order,dst}=S;
    if(o.sk[L]>0)for(let i=0;i<NN;i++)K0[i]=K[i]*strata(z[i],kd[i]*o.sk[L]); else K0.set(K);
    if(corr)for(let q=n-1;q>=0;q--){ const i=order[q], r=rec[i]; if(r!==i&&corr[i]&&corr[r]&&!hold[r]&&!fix[r]&&z[r]>z[i])z[r]=z[i]; }   // the river has sawn through its humps
    for(let q=0;q<n;q++){ const i=order[q], r=rec[i]; if(r===i||hold[i])continue;
      const f=K0[i]*Math.sqrt(A[i])*4.886/(dst[i]*km), zn=(z[i]+f*z[r])/(1+f); if(zn<z[i])z[i]=zn; }
    const c=o.creep[L]; t1.set(z);
    for(let y=1;y<N-1;y++)for(let x=1;x<N-1;x++){ const i=y*N+x; if(fix[i]||hold[i])continue; z[i]=t1[i]+c*(0.25*(t1[i-1]+t1[i+1]+t1[i-N]+t1[i+N])-t1[i]); }
  }
  /* LEVEL FLOORS (3.43). Between dry ranges the waste of the mountains stays: every hollow is filled to one gentle surface
     and the ranges stand out of it with sharp feet, as in Tibet, the Zagros and Nevada. */
  if(o.fill[L]>0){ const r=Math.max(1,Math.round(7.5/km)); for(let i=0;i<NN;i++)t1[i]=z[i]*z[i]; const t2=F(), sq=F(); blur(z,r,t2,lo); blur(t1,r,t2,sq);
    for(let i=0;i<NN;i++){ if(fix[i]||hold[i])continue; const sd=Math.sqrt(Math.max(sq[i]-lo[i]*lo[i],0)), b=lo[i]-0.42*sd, w=o.fill[L]*wd[i]; if(b>z[i])z[i]+=w*(b-z[i]); } }
  n=flow(); gather();
  /* FLOODPLAINS. What stands less than a few metres over a river has been laid down by it, and is level with it; higher ground ends in a bluff. */
  if(o.plain[L]>0){ const lv=lo, hh=ltz; for(let q=0;q<n;q++){ const i=S.order[q], r=S.rec[i]; if(A[i]>=RIV||fix[i]===1){lv[i]=z[i]; hh[i]=fix[i]===1?2:4*Math.pow(A[i]/RIV,0.36);} else if(r===i){lv[i]=z[i];hh[i]=0;} else {lv[i]=lv[r];hh[i]=hh[r];}
      if(fix[i]||hold[i]||A[i]>=RIV)continue; const d=z[i]-lv[i], H=hh[i]*o.plain[L]; if(d>0&&d<1.6*H)z[i]=lv[i]+(d<H?0.12*d:0.12*H+(d-H)*(1.6-0.12)/0.6); } }
  for(let q=n-1;q>=0;q--){ const i=S.order[q], r=S.rec[i]; if(r!==i&&A[i]>RIV&&!hold[r]&&!fix[r]&&z[r]>z[i])z[r]=z[i]; }   // the last rounding of the crests put lips in the river beds
  const d=F(); for(let i=0;i<NN;i++){ if(fix[i]!==1&&z[i]<0.5)z[i]=Math.min(0.5,Math.max(zt[i],0.05)); d[i]=fix[i]===1?0:z[i]-zt[i]; }   // no valley is cut below the sea
  return {level,row,col,z,zt,d,A,rec:S.rec,order:S.order,n,fix,hold,fz:S.fz,wx,km,inp};
}
/* THE PICTURE CHANNELS: three RGBA planes of N x N, alpha full.
   0  slope of the cut ground, east and north, and its height less the map's: signed square roots over 1 m/m and 1500 m
   1  the nearest river that carries RIV or more: km to it (over 16), its
      water (log10 over 6.5), and how far this ground stands above it (root over 600 m)
   2  the water of this cell's own channel (as above), how far it stands
      above or below its surroundings (root over 500 m), and the full slope */
const sg=(v,m)=>{ const q=Math.sqrt(Math.min(Math.abs(v)/m,1)); return Math.round(127.5+127.5*(v<0?-q:q)); };
function pack(o){
  const {z,zt,A,rec,order,n,fix,wx,km}=o, out=new Uint8Array(NN*12).fill(255), m=1000*km;
  // nearest river, carried cell to cell in two sweeps
  const src=new Int32Array(NN).fill(-1), dd=new Float32Array(NN).fill(1e9);
  for(let i=0;i<NN;i++) if(A[i]>=RIV&&fix[i]!==1){src[i]=i;dd[i]=0;}
  const seg=(i,c)=>{ // squared cells from cell i to the reach that leaves c
    const w=wx[(i/N)|0], r=rec[c], cx=(c%N)*w, cy=(c/N)|0, ex=((r%N)*w-cx), ey=((r/N)|0)-cy, px=(i%N)*w-cx, py=((i/N)|0)-cy, l=ex*ex+ey*ey;
    let t=l>0?(px*ex+py*ey)/l:0; t=t<0?0:t>1?1:t; const ax=px-t*ex, ay=py-t*ey; return ax*ax+ay*ay; };
  const look=(i,j)=>{ const c=src[j]; if(c<0)return; const q=seg(i,c); if(q<dd[i]){dd[i]=q;src[i]=c;} };
  for(let p=0;p<2;p++){
    for(let y=1;y<N;y++){ for(let x=1;x<N-1;x++){const i=y*N+x; look(i,i-1);look(i,i-N-1);look(i,i-N);look(i,i-N+1);} for(let x=N-2;x>0;x--){const i=y*N+x; look(i,i+1);} }
    for(let y=N-2;y>=0;y--){ for(let x=N-2;x>0;x--){const i=y*N+x; look(i,i+1);look(i,i+N-1);look(i,i+N);look(i,i+N+1);} for(let x=1;x<N-1;x++){const i=y*N+x; look(i,i-1);} }
  }
  const t=new Float32Array(NN), lo=new Float32Array(NN), wt=new Float32Array(NN); blur(z,5,t,lo);
  for(let i=0;i<NN;i++)wt[i]=fix[i]===1?0:Math.log10(1+A[i])/6.5;
  for(let y=0;y<N;y++)for(let x=0;x<N;x++){
    const i=y*N+x, xl=x>0?i-1:i, xr=x<N-1?i+1:i, yl=y>0?i-N:i, yr=y<N-1?i+N:i, ie=1/((xr-xl)*wx[y]*m), iN=1/(((yr-yl)/N)*m);
    const e=(z[xr]-z[xl])*ie, nn=(z[yr]-z[yl])*iN;
    const wet=fix[i]===1||o.hold[i]===1, a=i*4, b=a+NN*4, c=b+NN*4;
    out[a]=wet?128:sg(e,1); out[a+1]=wet?128:sg(nn,1); out[a+2]=wet?128:sg(z[i]-zt[i],1500);
    const s=src[i], dk=s<0?16:Math.sqrt(dd[i])*km;
    out[b]=Math.min(255,Math.round(dk/16*255)); out[b+1]=s<0?0:Math.min(255,Math.round(Math.log10(1+A[s])/6.5*255));
    out[b+2]=s<0?255:Math.round(255*Math.sqrt(Math.min(Math.max(z[i]-z[s],0)/600,1)));
    out[c]=Math.min(255,Math.round(255*Math.max(wt[i],0.5*(wt[xl]+wt[xr])*0.9,0.5*(wt[yl]+wt[yr])*0.9))); out[c+1]=wet?128:sg(z[i]-lo[i],500);
    out[c+2]=Math.round(255*Math.sqrt(Math.min(Math.hypot(e,nn),1)));
  }
  return out;
}
/* THE SAME, COMPILED (3.37): build/carve.c as WebAssembly, three to four times
   as fast. fast() gives what carve() and pack() give together, or null where
   the browser has no WebAssembly with 128-bit arithmetic: then the JavaScript
   above does the work. build/build_carve_wasm.py writes the text below. */
const WASM=/*WASM*/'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'/*WASM*/;
let _w=null, _wTried=false;
function wasm(){
  if(_wTried)return _w; _wTried=true;
  try{ const t=atob(WASM), b=new Uint8Array(t.length); for(let i=0;i<b.length;i++)b[i]=t.charCodeAt(i); if(b.length)_w=new WebAssembly.Instance(new WebAssembly.Module(b)).exports; }catch(e){ _w=null; }
  return _w;
}
/* The inputs as the card packs them, 4 floats a cell (uCarveIn 2.25 in the terrain shader), as carve() takes them, 8 floats a cell. */
function unpack(q,o){
  o=o||new Float32Array(NN*8); const h=NN*4;
  for(let i=0;i<h;i+=4){
    let a=q[i], k=Math.floor(a/32); o[i]=k/32; o[i+1]=(a-k*32)/31;
    a=q[i+1]; k=Math.floor(a/1024); o[h+i+2]=k; o[h+i+3]=(a-k*1024)*(2.2/1023)-1.1;
    a=q[i+2]; k=Math.floor(a/1024); o[h+i]=k*(256/16383)-128; o[h+i+1]=(a-k*1024)*(3/1023);
    a=q[i+3]; k=Math.floor(a/4096); const w=k/4095; o[i+3]=w*w*2600; o[i+2]=(a-k*4096)*(2/4095);
  }
  return o;
}
function fast(level,row,col,inp,par){
  const w=wasm(); if(!w)return null; const m=w.memory.buffer, F=(p,n)=>new Float32Array(m,p,n);
  F(w.inp(),NN*8).set(inp); if(par){ F(w.pard(),NN).set(par.d); F(w.parA(),NN).set(par.A); new Int32Array(m,w.parRec(),NN).set(par.rec); }
  w.carve(level,row,col,par?1:0);
  return {px:new Uint8Array(m,w.px(),NN*12).slice(),d:F(w.d(),NN).slice(),A:F(w.A(),NN).slice(),rec:new Int32Array(m,w.rec(),NN).slice(),z:()=>F(w.z(),NN).slice()};
}
/* A parent's ground as its children need it, 5 bytes a cell where the arrays
   take 12, so that more than twice as many are at hand (3.38): the change in
   height to a quarter metre, the water to 1 part in 3,000, the way it runs. */
const ROFF=[-N-1,-N,-N+1,-1,1,N-1,N,N+1];
function keepPar(o,to){
  const d=to?to.d:new Int16Array(NN), A=to?to.A:new Uint16Array(NN), r=to?to.r:new Uint8Array(NN), at=new Map(ROFF.map((v,k)=>[v,k]));
  for(let i=0;i<NN;i++){ d[i]=Math.max(-32767,Math.min(32767,Math.round(o.d[i]*4))); A[i]=Math.min(65535,Math.round(Math.log2(1+Math.max(0,o.A[i]))*2048)); const k=at.get(o.rec[i]-i); r[i]=k===undefined?8:k; }
  return {d,A,r};
}
function readPar(p,to){
  const d=to?to.d:new Float32Array(NN), A=to?to.A:new Float32Array(NN), rec=to?to.rec:new Int32Array(NN);
  for(let i=0;i<NN;i++){ d[i]=p.d[i]*0.25; A[i]=Math.pow(2,p.A[i]/2048)-1; const k=p.r[i]; rec[i]=k<8?i+ROFF[k]:i; }
  return {d,A,rec};
}
/* ONE PARCEL A TILE (3.41). A tile's inputs, its parent's ground, its own ground and its picture come to 2.2 MB. Made
   anew for each of a few hundred tiles a second they had the browser clearing up after itself, and it stops the whole
   page to do that: a third of a second to a second at a time, at any moment of a zoom. Now one buffer goes to the worker
   with the inputs in it, comes back with the results in it, and is used again. */
const SLAB={inp:0,par:NN*16,px:0,size:NN*21};      // the picture lies over the inputs, which are read by then (3.42.1)
const slabPar=(b,o)=>({d:new Int16Array(b,o,NN),A:new Uint16Array(b,o+NN*2,NN),r:new Uint8Array(b,o+NN*4,NN)});
/* The worker: one tile a message, its parent's ground with it. The finest tiles have no children, so their ground stays here. */
if(typeof WorkerGlobalScope!=='undefined'&&root instanceof WorkerGlobalScope){
  root.onmessage=e=>{ if(e.data.probe){ const t=performance.now(); let x=0.5; for(let i=0;i<4e7;i++)x=x*0.9999+1.0/(1.0+x); root.postMessage({probe:x||1,ms:performance.now()-t}); return; }
    const q=e.data, t0=performance.now(), b=q.slab, w=wasm(), top=q.level===LEVELS, inp=new Float32Array(b,SLAB.inp,NN*4), out=new Uint8Array(b,SLAB.px,NN*12);
    if(w){ const m=w.memory.buffer, F=(p,n)=>new Float32Array(m,p,n);
      unpack(inp,F(w.inp(),NN*8)); if(q.par)readPar(slabPar(b,SLAB.par),{d:F(w.pard(),NN),A:F(w.parA(),NN),rec:new Int32Array(m,w.parRec(),NN)});
      w.carve(q.level,q.row,q.col,q.par?1:0);
      out.set(new Uint8Array(w.memory.buffer,w.px(),NN*12)); if(!top){ const n=w.memory.buffer; keepPar({d:new Float32Array(n,w.d(),NN),A:new Float32Array(n,w.A(),NN),rec:new Int32Array(n,w.rec(),NN)},slabPar(b,SLAB.par)); } }
    else{ const c=carve(q.level,q.row,q.col,unpack(inp),q.par?readPar(slabPar(b,SLAB.par)):null); out.set(pack(c)); if(!top)keepPar({d:c.d,A:c.A,rec:c.rec},slabPar(b,SLAB.par)); }
    root.postMessage({id:q.id,ms:performance.now()-t0,slab:b,par:!top},[b]); };
}
const api={SLAB,pack,fast,unpack,keepPar,readPar,reliefOf,CORE,PAD,N,ROWS,LEVELS,cols,rows,cellKm,tileWin,parentOf,carve,P};
root.TectonicCarve=api;
if(typeof module!=='undefined'&&module.exports)module.exports=api;
})(typeof self!=='undefined'?self:globalThis);
