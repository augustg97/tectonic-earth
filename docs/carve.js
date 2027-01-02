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
const CORE=256, PAD=32, N=CORE+2*PAD, ROWS=16, LEVELS=6;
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
const RIV=1500, ARM=60;                       // water that makes a river, in km2 of well-watered ground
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
const P={K:[0.022,0.027,0.05,0.05,0.05,0.045], it:[24,9,7,6,5,4], noise:[0.1,0.2,0.25,0.3,0.22,0.14], lift:[0.2,0.1,0.1,0.1,0.08,0.06], up:[0.035,0.065,0.09,0.08,0.05,0.03], creep:[0.24,0.1,0.08,0.08,0.12,0.2], un:[2,3,3,3,3,3], kn:[1.5,1.5,1.5,1.5,1.5,1.5], wander:[2.5,1.5,0.5,0,0,0], bend:[0,3,8,8,8,8], fk:[1.6,2.2,2.4,2.2,1.6,1.2], fu:[1.4,2,2.4,2,1.4,1], sk:[0,1.4,2,2,2,1.6], fill:[0,1,1,1,0,0], plain:[0,1,1,1,1,1], ter:[0,0.35,0.7,0.8,0.5,0.3]};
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
  { const r0=8.2/km, r=Math.min(16,Math.max(1,Math.round(r0))), wide=Math.max(1,r0/16);      /* a tile's rim is 32 cells, so a mean may reach no farther (3.46): the spread within a narrower circle is that much less */ blur(z,r,t1,lo); blur(A,r,t1,ltz); blur(K0,r,t1,un);
    /* Measured against Copernicus heights at 16 places (relief in 5 km, metres): a plain is laid down, not cut, and holds 1 to 10 m (Ganges 1, Amazon 3, Kalahari 1);
       a high plateau has less than its height says (Tibet 51); worn folds have more (Appalachians 48). */
    for(let i=0;i<NN;i++){ const sd=wide*Math.sqrt(Math.max(ltz[i]-lo[i]*lo[i],0)), dl=wd[i]*(1-ease(15,60,sd)), w=(1-wd[i])*ease(4,30,z[i]);
      const fl=0.18+0.82*ease(6,26,sd), zc=z[i]>1500?z[i]-0.8*(1-ease(90,220,sd))*(z[i]-1500):z[i];
      lr[i]=(reliefOf(zc,sd)*(1-0.75*dl)+w*(30*ease(0.45,0.80,inp[i*4+1])+170*un[i]*ease(20,150,z[i])))*fl; K[i]*=0.1+0.9*fl; lr[i]*=1-0.65*kd[i]; K[i]*=1-0.85*dl; gf[i]*=1-0.45*ease(450,900,lr[i]); un[i]=inp[half+i*4+3]; }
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
  const zs=F(); blur(zt,Math.min(16,Math.max(1,Math.round(3.4/km))),t1,zs);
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
  /* STEPS (3.43). Flat-lying beds wear back as cliffs with level ground between them, one above the other: mesas and the
     walls of canyons. A step is the same height everywhere, so the next tile and the next zoom find it again. */
  if(o.ter[L]>0&&o.plain[L]>0)for(let i=0;i<NN;i++){ const a=kd[i]*o.ter[L]; if(a<0.02||fix[i]||hold[i]||A[i]>=RIV||z[i]<60)continue;
      const q=z[i]/170, f=Math.floor(q), v=170*(f+0.15*(q-f)+0.85*ease(0.55,0.92,q-f)), y=z[i]+a*(v-z[i]); z[i]=y>lo[i]?y:Math.min(z[i],lo[i]); }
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
/* ARMS OF THE SEA (3.54). A glaciated shore has an arm in every valley, and plane 1 knows only rivers of RIV and more. The third
   plane's alpha says how far a place lies from the shore of the water that would stand over the lesser streams, were they drowned:
   km, less the half width such a stream's valley gets, 0 to 254 for -4 to +4, 255 where there is none. The shader decides where.
   Lesser streams are routed anew in every tile, so they are the PARENT's: its four children agree on them. */
const armD=new Float32Array(NN), armS=new Int32Array(NN), armW=new Float32Array(NN), armX=new Float32Array(N), armA=new Float32Array(NN), armR=new Int32Array(NN);
function arms(out,A,rec,level,row,col){       // A, rec: of the parent (level-1)
  const pl=level-1, pr=row>>1, km=cellKm(pl), W=tileWin(pl,pr,0), nc=cols(pl,pr), T=Math.max(ARM,6*km*km), c=NN*8+3, x0=(col&1)*CORE/2+PAD/2, y0=(row&1)*CORE/2+PAD/2, m=Math.ceil(7/km),
    mx=Math.ceil(7/km/Math.max(0.2,Math.cos((Math.abs(W.v+(pr*2<rows(pl)?0:1)*W.dv-0.5))*Math.PI)*KMU/(nc*CORE)/km));      // a cell is narrower toward the pole, so the same 7 km are more of them
  const X0=Math.max(1,x0-mx), Y0=Math.max(1,y0-m), Y1=Math.min(N-1,y0+N/2+m); let any=false;
  for(let y=0;y<N;y++){ const lat=(W.v+(y+0.5)/N*W.dv-0.5)*Math.PI; armX[y]=Math.max(0.2,KMU*Math.cos(lat)/(nc*CORE)/km); }
  const X1=Math.min(N-1,x0+N/2+mx);
  for(let i=0;i<NN;i++){ armS[i]=-1; armD[i]=1e9; if(A[i]>=T&&rec[i]!==i){ const q=Math.min(1,Math.log10(A[i]/T)/1.5), w=0.35+1.75*q*q*(3-2*q)+0.5*q; armS[i]=i; armW[i]=w; armD[i]=-w; any=true; } }
  if(!any)return;
  const look=(i,j)=>{ const k=armS[j]; if(k<0)return; const w=armX[(i/N)|0], r=rec[k], cx=(k%N)*w, cy=(k/N)|0, ex=(r%N)*w-cx, ey=((r/N)|0)-cy, px=(i%N)*w-cx, py=((i/N)|0)-cy, l=ex*ex+ey*ey;
    let t=l>0?(px*ex+py*ey)/l:0; t=t<0?0:t>1?1:t; const ax=px-t*ex, ay=py-t*ey, d=Math.sqrt(ax*ax+ay*ay)*km-armW[k]; if(d<armD[i]){armD[i]=d;armS[i]=k;} };
  for(let y=Y0;y<Y1;y++){ for(let x=X0;x<X1;x++){const i=y*N+x; look(i,i-1);look(i,i-N-1);look(i,i-N);look(i,i-N+1);} for(let x=X1-1;x>=X0;x--){const i=y*N+x; look(i,i+1);} }
  for(let y=Y1-1;y>=Y0;y--){ for(let x=X1-1;x>=X0;x--){const i=y*N+x; look(i,i+1);look(i,i+N-1);look(i,i+N);look(i,i+N+1);} for(let x=X0;x<X1;x++){const i=y*N+x; look(i,i-1);} }
  for(let y=0;y<N;y++){ const v=y0+y*0.5-0.25, yi=Math.min(N-2,Math.max(0,Math.floor(v))), fy=v-yi; for(let x=0;x<N;x++){ const u=x0+x*0.5-0.25, xi=Math.min(N-2,Math.max(0,Math.floor(u))), fx=u-xi, k=yi*N+xi;
    const d=(Math.min(9,armD[k])*(1-fx)+Math.min(9,armD[k+1])*fx)*(1-fy)+(Math.min(9,armD[k+N])*(1-fx)+Math.min(9,armD[k+N+1])*fx)*fy; out[c+(y*N+x)*4]=d>=4?255:Math.max(0,Math.round((d+4)*31.75)); } }
}
const lowLand=z=>{ for(let i=0;i<NN;i++)if(z[i]>0&&z[i]<600)return true; return false; };     // an arm stands at most 560 m up its valley
/* THE SAME, COMPILED (3.37): build/carve.c as WebAssembly, three to four times
   as fast. fast() gives what carve() and pack() give together, or null where
   the browser has no WebAssembly with 128-bit arithmetic: then the JavaScript
   above does the work. build/build_carve_wasm.py writes the text below. */
const WASM=/*WASM*/'AGFzbQEAAAABFgRgAAF/YAR/f39/AGADf39/AGABfwADDg0AAAAAAAAAAAABAgADBAUBcAEBAQUEAQCXBAYJAX8BQeDW2hALB0YLBm1lbW9yeQIAA2lucAAABHBhcmQAAQRwYXJBAAIGcGFyUmVjAAMCcHgABAFkAAUBQQAGA3JlYwAHAXoACAVjYXJ2ZQAJCvzkAQ0IAEGAjICAAAsIAEGAjMiBAAsIAEGAjOGBAAsIAEGAjPqBAAsIAEGAjJOCAAsIAEGAjN6CAAsIAEGAjPeCAAsIAEGAjJCDAAsIAEGAjKmDAAvvpwENAn8CfAd7AX8BfRJ7A30Zewd/An0Efwh9An8CQEEALQCAjMKDAA0AQYetywAhBEGAgGchBQNAIAVBkJb+iABqIARB7ZyZjgRsQbngAGoiBEH/////B3G3IgZEAAAgAAAAAD6iIgcgB6IgBkTNzMyZmZm5PaKiRC1DHOviNio/oLY4AgAgBUGUlv6IAGogBEHtnJmOBGxBueAAakH/////B3EiBLciBkQAACAAAAAAPqIiByAHoiAGRM3MzJmZmbk9oqJELUMc6+I2Kj+gtjgCACAFQQhqIgUNAAv9DAAAAAABAAAAAgAAAAMAAAAhCEGAgGchBQNAIAVBkJaXiQBqIAj9DLF5N56xeTeesXk3nrF5N54iCf21ASAJ/a4BIglBDf2tASAJ/VH9DJVkNV+VZDVflWQ1X5VkNV8iCv21ASILQQj9rQH9DP8DAAD/AwAA/wMAAP8DAAAiCf1O/fsB/QwLQC46C0AuOgtALjoLQC46Igz95gH9DMP1KD/D9Sg/w/UoP8P1KD8iDf3kAf0LBAAgBUGQlrCJAGogC0EN/a0BIAv9USAK/bUB/QwBAAAAAQAAAAEAAAABAAAA/a4BIgtBCP2tASAJ/U79+wEgDP3mASAN/eQB/QsEACAFQZCWyYkAaiALQQ39rQEgC/1RIAr9tQH9DAIAAAACAAAAAgAAAAIAAAD9rgEiC0EI/a0BIAn9Tv37ASAM/eYBIA395AH9CwQAIAVBkJbiiQBqIAtBDf2tASAL/VEgCv21Af0MAwAAAAMAAAADAAAAAwAAAP2uASILQQj9rQEgCf1O/fsBIAz95gEgDf3kAf0LBAAgBUGQlvuJAGogC0EN/a0BIAv9USAK/bUB/QwEAAAABAAAAAQAAAAEAAAAIg79rgEiC0EI/a0BIAn9Tv37ASAM/eYBIA395AH9CwQAIAVBkJaUigBqIAtBDf2tASAL/VEgCv21Af0MBQAAAAUAAAAFAAAABQAAAP2uASILQQj9rQEgCf1O/fsBIAz95gEgDf3kAf0LBAAgBUGQlq2KAGogC0EN/a0BIAv9USAK/bUB/QwGAAAABgAAAAYAAAAGAAAA/a4BIgpBCP2tASAJ/U79+wEgDP3mASAN/eQB/QsEACAFQZCWxooAaiAKQQ39rQEgCv1R/QyVZAEAlWQBAJVkAQCVZAEA/bUB/QwHAAAABwAAAAcAAAAHAAAA/a4BQQj9rQEgCf1O/fsBIAz95gEgDf3kAf0LBAAgCCAO/a4BIQggBUEQaiIFDQALQQBBAToAgIzCgwALQZCMwoMAQQBBgKAG/AsAQZCsyIMAQQBBgKAG/AsAQZDMzoMAQQBBgKAG/AsAQZDs1IMAQQBBgKAG/AsAQZCM24MAQQBBgIAZ/AsARAAAAAAAAPA/RClcj8LFi9NAQYAgIABBf2oiD3S3o7YiELtEAAAAAAAAcECiIAEgD3W3RBgtRFT7Ick/okRH6v+e24/3v6AiBiAGmqIiBkQAAAAAAADgP6IiB0QAAAAAAADwP6AgBkRVVVVVVVW1P6IgB6IiB6AgBkQRERERERGhP6IgB6IiB6AgBkSSJEmSJEmSP6IgB6IiB6AgBkQXbMEWbMGGP6IgB6IiB6AgBkQIH3zwwQd/P6IgB6IiB6AgBkQXaIEWaIF2P6IgB6IiB6AgBkQRERERERFxP6IgB6IiB6AgBkQbcMUacMVqP6IgB6IiB6AgBkTtWIEw0o5lP6IgB6IiB6AgBkQp7UZASrthP6IgB6IiB6AgBkTbgbl2YK5dP6IgB6IiB6AgBkTmLJt/xjRZP6IgB6KgRAAAAAAAAEBAokQAAAAAAADgP6Cc/AIiBUEEIAVBBEobIA90t6Kj/RQhCkQAAAAAAADwP0EQIA90t6P9FCEIIAG3/RQhC/0MAAAAAAEAAAACAAAAAwAAACEMQYB2IQUDQCAFQZCW9IMAav0MmpmZmZmZyT+amZmZmZnJPyINIAz9/gH9DAAAAAAAAHA/AAAAAAAAcD8iDv3yASAL/fAB/QwYLURU+yEJQBgtRFT7IQlAIhH98gH9DGQc82Zzvdi/ZBzzZnO92L8iEv3wASAI/fIB/QwYLURU+yH5vxgtRFT7Ifm/IhP98AEiCSAJ/e0B/fIBIgn9DAAAAAAAAOA/AAAAAAAA4D8iFP3yASIV/QwAAAAAAADwPwAAAAAAAPA/Ihb98AEgCf0MVVVVVVVVtT9VVVVVVVW1PyIX/fIBIBX98gEiFf3wASAJ/QwRERERERGhPxEREREREaE/Ihj98gEgFf3yASIV/fABIAn9DJIkSZIkSZI/kiRJkiRJkj8iGf3yASAV/fIBIhX98AEgCf0MF2zBFmzBhj8XbMEWbMGGPyIa/fIBIBX98gEiFf3wASAJ/QwIH3zwwQd/PwgffPDBB38/Ihv98gEgFf3yASIV/fABIAn9DBdogRZogXY/F2iBFmiBdj8iHP3yASAV/fIBIhX98AEgCf0MERERERERcT8RERERERFxPyId/fIBIBX98gEiFf3wASAJ/QwbcMUacMVqPxtwxRpwxWo/Ih798gEgFf3yASIV/fABIAn9DO1YgTDSjmU/7ViBMNKOZT8iH/3yASAV/fIBIhX98AEgCf0MKe1GQEq7YT8p7UZASrthPyIg/fIBIBX98gEiFf3wASAJ/Qzbgbl2YK5dP9uBuXZgrl0/IiH98gEgFf3yASIV/fABIAn9DOYsm3/GNFk/5iybf8Y0WT8iIv3yASAV/fIB/fAB/QwK16NwxYvjQArXo3DFi+NAIhX98gEgCv3yASIJIAkgDf1J/VIiCf0hALb9EyAJ/SEBtv0gASANIAwgCf0NCAkKCwwNDg8AAQIDAAECA/3+ASAO/fIBIAv98AEgEf3yASAS/fABIAj98gEgE/3wASIJIAn97QH98gEiCSAU/fIBIg4gFv3wASAJIBf98gEgDv3yASIO/fABIAkgGP3yASAO/fIBIg798AEgCSAZ/fIBIA798gEiDv3wASAJIBr98gEgDv3yASIO/fABIAkgG/3yASAO/fIBIg798AEgCSAc/fIBIA798gEiDv3wASAJIB398gEgDv3yASIO/fABIAkgHv3yASAO/fIBIg798AEgCSAf/fIBIA798gEiDv3wASAJICD98gEgDv3yASIO/fABIAkgIf3yASAO/fIBIg798AEgCSAi/fIBIA798gH98AEgFf3yASAK/fIBIgkgCSAN/Un9UiIJ/SEAtv0gAiAJ/SEBtv0gA/0LBAAgDP0MBAAAAAQAAAAEAAAABAAAACIR/a4BIQwgBUEQaiIFDQALIA9BAnRBgIiAgABq/QkCACEVIBAgEJQhI/0MAAAAAAEAAAACAAAAAwAAACEKQYDgeSEEQQAhBQNAIAVBkJb0gwBqIApBAv2rASIJ/RsAQQJ0QYCMgIAAav0JAgAgCf0bAUECdEGAjICAAGoqAgD9IAEgCf0bAkECdEGAjICAAGoqAgD9IAIgCf0bA0ECdEGAjICAAGoqAgD9IAMiDP0LBAAgBUGAjKmDAGogDP0MAAAAAAAAAAAAAAAAAAAAACII/ekBIg39CwQAIAVBgIz3ggBqIA0gDf3mAf0LBABBkKzIgwD9EUGQjMKDAP0RIAwgCP1EIAn9DAMAAAADAAAAAwAAAAMAAAAiE/1QIg39GwBBAnRBgIyAgABq/QkCACAN/RsBQQJ0QYCMgIAAaioCAP0gASAN/RsCQQJ0QYCMgIAAaioCAP0gAiAN/RsDQQJ0QYCMgIAAaioCAP0gA/0MAADgQAAA4EAAAOBAAADgQP1E/U4iDv1SIQsgCf0MAgAAAAIAAAACAAAAAgAAACIS/VAiDf0bAEECdEGAjICAAGr9CQIAIA39GwFBAnRBgIyAgABqKgIA/SABIRQgDf0bAkECdEGAjICAAGoqAgAhJCAN/RsDQQJ0QYCMgIAAaioCACElAkAgDiAMIAj9Rf1QIgz9GwBBAXFFDQAgC/0bACAEakGAoAZqQQE6AAALIBQgJP0gAiENAkAgDP0bAUEBcUUNACAL/RsBIARqQYGgBmpBAToAAAsgDSAl/SADIQ0CQCAM/RsCQQFxRQ0AIAv9GwIgBGpBgqAGakEBOgAACyANIAj96QEhDQJAIAz9GwNBAXFFDQAgC/0bAyAEakGDoAZqQQE6AAALIAVBkJaNhABqIARBgKAGakHAAm5BAnRBkIz0gwBqKgIAICOU/RMgDf0MzczMP83MzD/NzMw/zczMP/3mAf0MzcxMPc3MTD3NzEw9zcxMPSId/eQBIgz95gH9CwQAIAVBkJamhABqIBUgDCAM/QwAAEA/AABAPwAAQD8AAEA//eYB/Qx7FK4+exSuPnsUrj57FK4+/eQB/ekBIAz95wH94wH95gEgCf0MAQAAAAEAAAABAAAAAQAAACIi/VAiCf0bAEECdEGAjICAAGr9CQIAIAn9GwFBAnRBgIyAgABqKgIA/SABIAn9GwJBAnRBgIyAgABqKgIA/SACIAn9GwNBAnRBgIyAgABqKgIA/SAD/QwzMzO/MzMzvzMzM78zMzO//eYB/QzNzKw/zcysP83MrD/NzKw//eQB/eYB/QsEACAFQRBqIQUgCiAR/a4BIQogBEEEaiIEDQAL/QwAAAAAAQAAAAIAAAADAAAAIQxBgIBnIQUDQCAFQZCWioUAaiAMQQL9qwEgEv1QIgn9GwBBAnRBgIzkgABq/QkCACAJ/RsBQQJ0QYCM5IAAaioCAP0gASAJ/RsCQQJ0QYCM5IAAaioCAP0gAiAJ/RsDQQJ0QYCM5IAAaioCAP0gA/34ASIJ/QwPAAAADwAAAA8AAAAPAAAAIg39Tv36Af0MiYiIPYmIiD2JiIg9iYiIPSIK/eYB/QsEACAFQZCW8YQAaiAJQQT9rQEgDf1O/foBIAr95gH9CwQAIAVBkJbYhABqIAggCUEI/awB/foB/QwhCAI9IQgCPSEIAj0hCAI9/eYB/QwAAIC/AACAvwAAgL8AAIC/IiH95AEiCSAJ/eAB/QwK16M8CtejPArXozwK16M8Iib9Q/1SIgn9CwQAIAVBkJajhQBqIAn94AH9CwQAIAwgEf2uASEMIAVBEGoiBQ0AC0GAjKmDAEMzMwNBIBCVIiRDAAAAP5KO/AAiBUEBIAVBAUobIgVBECAFQRBIGyIFQZCWvIUAEIqAgIAAQYCM94IAIAVBkJbVhQAQioCAgABBkJaKhQAgBUGQlu6FABCKgICAACAkQwAAgD2UQwAAgD+X/RMhJ/0MAAAAAAEAAAACAAAAAwAAACESQYCAZyEFA0AgBUGQlr+EAGoiBCAE/QAEAP0MAACAPwAAgD8AAIA/AACAPyIMIAVBkJbuhQBq/QAEACAFQZCW1YUAav0ABAAiCSAJ/eYB/eUBIAj96QH94wEgJ/3mASIOIB395gH9DJqZmb6amZm+mpmZvpqZmb795AEiCSAJIAz9RP1SIAj96QEiCSAJ/eYB/QyF61E/hetRP4XrUT+F61E//eYB/QwAAEBAAABAQAAAQEAAAEBAIiggCSAJ/eQB/eUB/eYB/QzsUTg+7FE4PuxROD7sUTg+/eQBIh79DGZmZj9mZmY/ZmZmP2ZmZj/95gH9DM3MzD3NzMw9zczMPc3MzD395AH95gEgDCAO/QxhC7Y8YQu2PGELtjxhC7Y8/eYB/Qyrqqq+q6qqvquqqr6rqqq+/eQBIgkgCSAM/UT9UiAI/ekBIgkgCf3mASAJIAn95AEgKP3lAf3mASAM/eQBIAVBkJaKhQBq/QAEACIf/eYBIiD9DJqZWb+amVm/mplZv5qZWb/95gEgDP3kAf3mAf0LBAAgBUGQlqCGAGr9DAAArEIAAKxCAACsQgAArEIiCv0Mgf///4H///+B////gf///yIp/QyC////gv///4L///+C////IiogDv0MAAAAQQAAAEEAAABBAAAAQf3kASIN/Qz//38A//9/AP//fwD//38AIiv9Tv0MAAAAPwAAAD8AAAA/AAAAPyIs/VAiCf0M8wQ1P/MENT/zBDU/8wQ1PyIt/UMiC/1SIA1BF/2tAf0M/wAAAP8AAAD/AAAA/wAAACIu/U79rgH9+gH9DBhyMT8YcjE/GHIxPxhyMT8iL/3mASAJICH95AEgCf0MAAAAgAAAAIAAAACAAAAAgCIwIAv9Uv3kASIJ/eQBIAkgCf3mASAJ/Qy7IZA9uyGQPbshkD27IZA9IjH95gH9DLjR67240eu9uNHrvbjR670iMv3kASAJ/eYB/QwaJe89GiXvPRol7z0aJe89IjP95AEgCf3mAf0MT13+vU9d/r1PXf69T13+vSI0/eQBIAn95gH9DL/pET6/6RE+v+kRPr/pET4iNf3kASAJ/eYB/QxQriq+UK4qvlCuKr5Qriq+Ijb95AEgCf3mAf0MrM5MPqzOTD6szkw+rM5MPiI3/eQBIAn95gH9DPz/f778/3++/P9/vvz/f74iOP3kASAJ/eYB/Qyqqqo+qqqqPqqqqj6qqqo+Ijn95AEgCf3mAf0MAAAAvwAAAL8AAAC/AAAAvyI6/eQB/eYB/eQB/QzRIhs/0SIbP9EiGz/RIhs//eYBIgkgCSAK/UT9Uv0MAACswgAArMIAAKzCAACswiIU/ekBIgv9DDuquD87qrg/O6q4PzuquD8iFf3mAf0MAAAAPwAAAD8AAAA/AAAAPyIN/eQB/WgiCf34AUEX/asB/QwAAIA/AACAPwAAgD8AAIA/Ihb9rgH9DArXIz8K1yM/CtcjPwrXIz/95gEgCyAJ/QwAgDE/AIAxPwCAMT8AgDE/Ijv95gH95QEgCf0Mg4BeOYOAXjmDgF45g4BeOSIX/eYB/eQBIgkgDP3kASAJIAn95gEgCf0MZ2lQOWdpUDlnaVA5Z2lQOSIY/eYB/QzOQ7c6zkO3Os5DtzrOQ7c6Ihn95AEgCf3mAf0MCIkIPAiJCDwIiQg8CIkIPCIa/eQBIAn95gH9DMGpKj3BqSo9wakqPcGpKj0iG/3kASAJ/eYB/Qyqqio+qqoqPqqqKj6qqio+Ihz95AEgCf3mASAN/eQB/eYB/eQB/eYBIAogKSAqIAVBgIzCgwBq/QAEACILIAggDCAO/QzBD/w7wQ/8O8EP/DvBD/w7Ijz95gH9DBQ7Mb8UOzG/FDsxvxQ7Mb/95AEiCSAJIAz9RP1SIAj96QEiCSAJ/eYB/QzNzEw/zcxMP83MTD/NzEw/Ig795gEgCSAJ/eQBICj95QH95gEgDv3kASAL/QwAgLvEAIC7xACAu8QAgLvE/eQB/eYBIAv9DACAu0QAgLtEAIC7RACAu0QiPf1F/VL95QH9DAAAoEEAAKBBAACgQQAAoEH95AEiDiAr/U4gLP1QIgkgLf1DIj79UiAOQRf9rQEgLv1O/a4B/foBIC/95gEgCSAh/eQBIAkgMCA+/VL95AEiCf3kASAJIAn95gEgCSAx/eYBIDL95AEgCf3mASAz/eQBIAn95gEgNP3kASAJ/eYBIDX95AEgCf3mASA2/eQBIAn95gEgN/3kASAJ/eYBIDj95AEgCf3mASA5/eQBIAn95gEgOv3kAf3mAf3kAf0M7FH4PuxR+D7sUfg+7FH4Pv3mASIJIAkgCv1E/VIgFP3pASIOIBX95gEgDf3kAf1oIgn9+AFBF/2rASAW/a4B/eYBIA4gCSA7/eYB/eUBIAkgF/3mAf3kASIJIAz95AEgCSAJ/eYBIAkgGP3mASAZ/eQBIAn95gEgGv3kASAJ/eYBIBv95AEgCf3mASAc/eQBIAn95gEgDf3kAf3mAf3kAf3mASIJIAn95gEiDiAg/QwAAEC/AABAvwAAQL8AAEC//eYBIAz95AH95gEgDv0MvTeGNb03hjW9N4Y1vTeGNf3mASAM/eQB/eMBIAn9DAAAcEIAAHBCAABwQgAAcEIiO/3kAf3mAf3nASAMIAv9DNmJHT3ZiR092YkdPdmJHT395gH9DNmJHb7ZiR2+2YkdvtmJHb4iDv3kASIJIAkgDP1E/VIgCP3pASIJIAn95gEgDCAf/eUB/eYBICggCSAJ/eQB/eUB/eYBIAwgEkEC/asBIh8gIv1QIgn9GwBBAnRBgIyAgABq/QkCACAJ/RsBQQJ0QYCMgIAAaioCAP0gASAJ/RsCQQJ0QYCMgIAAaioCAP0gAiAJ/RsDQQJ0QYCMgIAAaioCAP0gA/0Mbds2QG3bNkBt2zZAbds2QP3mAf0MSJKkv0iSpL9IkqS/SJKkv/3kASIJIAkgDP1E/VIgCP3pASIJIAn95gH9DAAA8EEAAPBBAADwQQAA8EH95gEgKCAJIAn95AH95QH95gEgDCALIDz95gEgDv3kASIJIAkgDP1E/VIgCP3pASIJIAn95gH9DAAAKkMAACpDAAAqQwAAKkMiPP3mASAoIAkgCf3kAf3lAf3mASAFQZCWh4YAaiIE/QAEAP3mAf3kAf3mAf3kASAe/eYBIAVBkJbxhABq/QAEAP0MZmYmv2ZmJr9mZia/ZmYmv/3mASAM/eQB/eYBIgn9CwQAIAVBkJbYhABqIj8gDCAJ/Qy0ohE7tKIRO7SiETu0ohE7/eYBICH95AEiCSAJIAz9RP1SIAj96QEiCSAJ/eYB/QxmZua+ZmbmvmZm5r5mZua+/eYBICggCSAJ/eQB/eUB/eYBIAz95AEgP/0ABAD95gH9CwQAIAQgHyAT/VAiCf0bAEECdEGAjOSAAGr9CQIAIAn9GwFBAnRBgIzkgABqKgIA/SABIAn9GwJBAnRBgIzkgABqKgIA/SACIAn9GwNBAnRBgIzkgABqKgIA/SAD/QsEACASIBH9rgEhEiAFQRBqIgUNAAtBkJbuhQBBBkEEIAMbQZCW1YUAEIqAgIAAQYCAZyEFA0AgBUGQlrmGAGogBUGQloeGAGr9AAQAIAVBkJbuhQBq/QAEAP3lAf0LBAAgBUGglrmGAGogBUGgloeGAGr9AAQAIAVBoJbuhQBq/QAEAP3lAf0LBAAgBUEgaiIFDQALIA9BAnQiBUHgiICAAGr9CQIAIR4gBUGgiICAAGr9CQIAIR8gBUHAiICAAGoqAgBDAACgQJT9EyEgQQAhP0EAIUADQCBAQQcgQEEHShtBwAJsQctuav0RIRP9DAAAAAABAAAAAgAAAAMAAAAhC0EAIQQDQCA/IARqIgVBkJbuhQBqIAVBkJa/hABq/QAEACIO/eAB/QyamRm/mpkZv5qZGb+amRm//eYBIAz95AEiEiAg/eYBIAVBkJaghgBq/QAEAP3mASAM/eQBIB4gDv3mAf3kASAI/ekB/QsEACAFQZCWpoQAaiIFIAX9AAQAIAogEyAL/Qw0AQAANAEAADQBAAA0AQAA/bYB/a4BIgn9GwBBAnRBkJaghgBq/QkCACAJ/RsBQQJ0QZCWoIYAaioCAP0gASAJ/RsCQQJ0QZCWoIYAaioCAP0gAiAJ/RsDQQJ0QZCWoIYAaioCAP0gA/0MAADwQAAA8EAAAPBAAADwQP3mASAS/eYBIB8gDv3mAf3lASIJIAkgCv1E/VIgFP3pASIOIBX95gEgDf3kAf1oIgn9+AFBF/2rASAW/a4B/eYBIA4gCf0MAIAxvwCAMb8AgDG/AIAxvyId/eYB/eQBIAkgF/3mAf3kASIJIAz95AEgCSAJ/eYBIAkgGP3mASAZ/eQBIAn95gEgGv3kASAJ/eYBIBv95AEgCf3mASAc/eQBIAn95gEgDf3kAf3mAf3kAf3mAf0LBAAgCyAR/a4BIQsgBEEQaiIEQYAKRw0ACyA/QYAKaiE/IEBBAWoiQEHAAkcNAAsCQCADRQ0AIA9BAnRBgImAgABq/QkCACEOQQAhP0EAIUADQCBAQRMgQEETShtBwAJsQdFQav0RIRL9DAAAAAABAAAAAgAAAAMAAAAhC0EAIQUDQCA/IAVqIgRBkJa5hgBqIARBkJbVhQBq/QAEACAO/eYB/QsEACAEQZCW0oYAaiASIAv9DC4BAAAuAQAALgEAAC4BAAD9tgH9rgEiCf0bAEECdEGQltWFAGr9CQIAIAn9GwFBAnRBkJbVhQBqKgIA/SABIAn9GwJBAnRBkJbVhQBqKgIA/SACIAn9GwNBAnRBkJbVhQBqKgIA/SADIA795gH9CwQAIAsgEf2uASELIAVBEGoiBUGACkcNAAsgP0GACmohPyBAQQFqIkBBwAJHDQALC0GQlvSDAEOamVlAIBCVQwAAAD+SjvwAIgVBASAFQQFKGyIFQRAgBUEQSBtBkJbrhgAQioCAgAAgAUEHdEGAAXEiQUEQciFCIAJBB3RBgAFxIkNBEHIhRAJAAkAgA0UNACBCskMAAIC+kiEkIESyQwAAgL6S/RMhIEEAIT9BACFAA0AgJCBAskMAAAA/lJL9EyEf/QwAAAAAAQAAAAIAAAADAAAAIQ5BACEFA0AgPyAFaiIEQZCWhIcAaiAMICAgDv36ASAN/eYB/eQBIARBkJa5hgBq/QAEAP3kASAI/ekB/Qzff59D33+fQ99/n0Pff59DIgv96AEiCSAJ/Wn95QEiEv3lASIeIB8gBEGQltKGAGr9AAQA/eQBIAj96QEgC/3oASIT/fgB/QxAAQAAQAEAAEABAABAAQAAIgv9tQEgCf34Af2uASIJIAv9rgEiC/0bAEECdEGAjMiBAGr9CQIAIAv9GwFBAnRBgIzIgQBqKgIA/SABIAv9GwJBAnRBgIzIgQBqKgIA/SACIAv9GwNBAnRBgIzIgQBqKgIA/SAD/eYBIBIgCf0MQQEAAEEBAABBAQAAQQEAAP2uASIL/RsAQQJ0QYCMyIEAav0JAgAgC/0bAUECdEGAjMiBAGoqAgD9IAEgC/0bAkECdEGAjMiBAGoqAgD9IAIgC/0bA0ECdEGAjMiBAGoqAgD9IAP95gH95AEgHiAJ/RsAQQJ0QYCMyIEAav0JAgAgCf0bAUECdEGAjMiBAGoqAgD9IAEgCf0bAkECdEGAjMiBAGoqAgD9IAIgCf0bA0ECdEGAjMiBAGoqAgD9IAP95gEgEiAJICL9rgEiCf0bAEECdEGAjMiBAGr9CQIAIAn9GwFBAnRBgIzIgQBqKgIA/SABIAn9GwJBAnRBgIzIgQBqKgIA/SACIAn9GwNBAnRBgIzIgQBqKgIA/SAD/eYB/eQBIgn95QEgEyAT/Wn95QH95gEgCf3kAf0LBAAgDiAR/a4BIQ4gBUEQaiIFQYAKRw0ACyA/QYAKaiE/IEBBAWoiQEHAAkcNAAwCCwtBkJaEhwBBAEGAgBn8CwALIA9BAnRBoImAgABqIUVBACEEQYCAZyEFQYSM5IAAIT8DQAJAAkACQCAEQZCMwoMAai0AAA0AIARBkKzIgwBqLQAARQ0BCyAFQYCMwoMAaiAFQZCWjYQAaioCADgCAAwBCyAFQYCMwoMAaiJAIAVBkJadhwBqKgIAIAVBkJaEhwBqKgIAkiAFQZCWoIYAaioCACAFQZCWuYYAaioCAJQgRSoCAJSSIAVBkJaNhABqKgIAIiVDAAAAP5aXIkY4AgAgAw0AID9BfGoqAgAiJEMAANBBYA0AIEAgRiAkQ9mJHb2UQwAAgD+SIkcgR5QgPyoCACJHQwAAgEGUQwAAYEGSlCBHQwAAkEGUQwAAgEGSICRDAAAAvpRDAACAP5JDAAAAAJeUkiAlQzMzMz+UlpM4AgALID9BEGohPyAEQQFqIQQgBUEEaiIFDQALQZCMwoMAIQVBgOB5IQQDQAJAIAUtAAANACAFQQI6AAALAkAgBUHAnQZqIj8tAAANACA/QQI6AAALAkAgBEGQrMiDAGoiPy0AAA0AID9BAjoAAAsCQCAEQc+uyIMAaiI/LQAADQAgP0ECOgAACyAFQQFqIQUgBEHAAmoiBA0ACwJAAkAgA0UNACABQQFxIgVBgIAKbCACQQFxQQl0ckG8lgFqIQMgQUGwAWohSCBDQQ9yIUkgBUGAwAJsIENyQc8laiFKIEFBD3IiSyECA0AgAiBCa0EBdLIiTEMAAIA/kiJNjvwAIgVBACAFQQBKGyIFQb8CIAVBvwJIG0HAAmwhASBMQwAAAD+SIUZBfiE/IEohBEEAIQUDQAJAIAMgBWoiQEGAjOGBAGoqAgAiJEMAgDtFXQ0AIAQgQEGAjPqBAGooAgAiQEYNACA/siJHQwAAAD+SISUgQEHAAm0iRSBCa0EBdLIiTiBMkyJPQwAAgD6UIVAgQCBFQcACbGsgRGtBAXSyIlEgR5MiUkMAAIA+lCFTAkAgR0MAAIA/kiJHIAEgR478ACJAQQAgQEEAShsiQEG/AiBAQb8CSBtqQQJ0IkBBkJa5hgBqKgIAIkcgR5KTjvwAIkVBvwJLDQAgTSBAQZCW0oYAaioCACJHIEeSk478ACJAQQBIDQAgQEG/AkoNACBAQcACbCBFaiJAQZDMzoMAakEBOgAAICQgQEECdEGQjNuDAGoiQCoCAF8NACBAICQ4AgALAkAgJSBTkkMAAAA/kiJHIEYgUJJDAAAAP5IiUI78ACJAQQAgQEEAShsiQEG/AiBAQb8CSBtBwAJsIEeO/AAiQEEAIEBBAEobIkBBvwIgQEG/AkgbakECdCJAQZCWuYYAaioCACJHIEeSk478ACJFQb8CSw0AIFAgQEGQltKGAGoqAgAiRyBHkpOO/AAiQEEASA0AIEBBvwJKDQAgQEHAAmwgRWoiQEGQzM6DAGpBAToAACAkIEBBAnRBkIzbgwBqIkAqAgBfDQAgQCAkOAIACwJAICUgUkMAAAA/lJJDAAAAP5IiRyBGIE9DAAAAP5SSQwAAAD+SIlCO/AAiQEEAIEBBAEobIkBBvwIgQEG/AkgbQcACbCBHjvwAIkBBACBAQQBKGyJAQb8CIEBBvwJIG2pBAnQiQEGQlrmGAGoqAgAiRyBHkpOO/AAiRUG/AksNACBQIEBBkJbShgBqKgIAIkcgR5KTjvwAIkBBAEgNACBAQb8CSg0AIEBBwAJsIEVqIkBBkMzOgwBqQQE6AAAgJCBAQQJ0QZCM24MAaiJAKgIAXw0AIEAgJDgCAAsCQCAlIFJDAABAP5SSQwAAAD+SIiUgRiBPQwAAQD+UkkMAAAA/kiJHjvwAIkBBACBAQQBKGyJAQb8CIEBBvwJIG0HAAmwgJY78ACJAQQAgQEEAShsiQEG/AiBAQb8CSBtqQQJ0IkBBkJa5hgBqKgIAIiUgJZKTjvwAIkVBvwJLDQAgRyBAQZCW0oYAaioCACIlICWSk478ACJAQQBIDQAgQEG/AkoNACBAQcACbCBFaiJAQZDMzoMAakEBOgAAICQgQEECdEGQjNuDAGoiQCoCAF8NACBAICQ4AgALIFFDAACAP5IiJSBOQwAAgD+SIkeO/AAiQEEAIEBBAEobIkBBvwIgQEG/AkgbQcACbCAljvwAIkBBACBAQQBKGyJAQb8CIEBBvwJIG2pBAnQiQEGQlrmGAGoqAgAiJSAlkpOO/AAiRUG/AksNACBHIEBBkJbShgBqKgIAIiUgJZKTjvwAIkBBAEgNACBAQb8CSg0AIEBBwAJsIEVqIkBBkMzOgwBqQQE6AAAgJCBAQQJ0QZCM24MAaiJAKgIAXw0AIEAgJDgCAAsgBEEBaiEEID9BAmohPyAFQQRqIgVBiAVHDQALIANBgApqIQMgSkHAAmohSiACIEhGIQUgAkEBaiECIAVFDQALICNDAACAQJQhJSBDQbABaiECIEFBsAFqIUhBACFUA0AgVCBCaiFBIFQgRGohSkEAIT8DQCBKIEkgAiA/QQJGGyA/QQJJGyEEIEshBQJAAkACQCA/DgICAAELIEghBQwBCyBBIQULIAVBwAJsIARqIkBBAnQiA0GAjPqBAGooAgAiBUHAAm0hBAJAIAUgQEYNACAEIEJIDQAgBSAEQcACbGsiBSBESA0AIAIgBUwNACBIIARMDQAgA0GAjOGBAGoqAgAiJCAlXQ0AIAUgRGtBAXQiRUEBciIFQQEgBUEBShsiBUG+AiAFQb4CSBsiBSAEIEJrQQF0IgFBAXIiBEEBIARBAUobIgRBvgIgBEG+AkgbQcACbCIEaiJAIEVBASBFQQFKGyIDQb4CIANBvgJIGyIDIARqIgQgBSABQQEgAUEBShsiQ0G+AiBDQb4CSBtBwAJsIkNqIgUgAyBDaiIDQX8gA0ECdEGAjKmDAGoqAgAiRkMoa25OXSIDGyAFQQJ0QYCMqYMAaioCACJHIEZDKGtuTiADGyJGXSIFGyAEQQJ0QYCMqYMAaioCACJPIEcgRiAFGyJGXSIFGyBAQQJ0QYCMqYMAaioCACBPIEYgBRtdGyIFQQBIDQAgBUECdEGQlo2EAGoiBSAFKgIAICSSOAIAICRDAIA7RV0NAEEAIQVBv6JtIUADQCAFIQQCQCAFQcACSQ0AAkAgBUH/BEsNACAFQYCbBmohBAwBCyBAIQQgBUG/B0sNACAFQcACbEGAwHNqIQQLAkAgBCAEQcACbiIDQcACbGsgRWuyIiQgJJQgAyABa7IiJCAklJJDAACiQWANACAEQZCMwoMAaiIEQQFBAyAELQAAQQFGGzoAAAsgQEHAAmohQCAFQQFqIgVBgApHDQALCyA/QQFqIj9BBEcNAAsgVEEBaiJUQaABRw0AC0EGIUIMAQtBkJadhwBBAEGAgBn8CwAgEEMAAEA/lCElQYDgeSEEQZCM24MAIT9BhIzkgAAhBQNAAkAgBUF8aioCACAlYA0AIARBkKzIgwBqLQAAQQFGDQAgBEGQ7NSDAGpBAToAACA/QwAArEIgBSoCAEMAAAAAl0OVE/k/lCIkICRDAACsQl4bQwAArMKXIkZDO6q4P5RDAAAAP5KOIiT8AEEXdEGAgID8A2q+QwAASEWUIEYgJEMAgDG/lJIgJEODgF45lJIiJEMAAIA/kiAkICSUICRDZ2lQOZRDzkO3OpIgJJRDCIkIPJIgJJRDwakqPZIgJJRDqqoqPpIgJJRDAAAAP5KUkpQ4AgALIAVBEGohBSA/QQRqIT8gBEEBaiIEDQALQQAhQUEAIUMDQAJAIENBkMzOgwBqLQAARQ0AIENBAnRBkJadhwBqIgUoAgANAEEAIUBBACBDNgKQlraHAEEBIUUgBSBBQQFqIkE2AgBBkJa2hwAhA0EAIQFBACFCA0AgAygCACIFQcACbyEEAkAgBUGQjMKDAGotAABBAkcNACABQQJ0QZCWz4cAaiAFNgIAIAFBAWohAQsgBEF/aiE/IARBAWohBAJAIAVBv31qIgJB/58GSw0AIAJBwAJwIkQgBEoNACBEID9IDQBBASBAIAJBkIzCgwBqLQAAQQFGGyFAIAJBkMzOgwBqLQAARQ0AIAJBAnRBkJadhwBqIkQoAgANACBEIEE2AgAgRUECdEGQlraHAGogAjYCACBFQQFqIUULAkAgBUHAfWoiAkH/nwZLDQAgAkHAAnAiRCAESg0AIEQgP0gNAEEBIEAgAkGQjMKDAGotAABBAUYbIUAgAkGQzM6DAGotAABFDQAgAkECdEGQlp2HAGoiRCgCAA0AIEQgQTYCACBFQQJ0QZCWtocAaiACNgIAIEVBAWohRQsCQCAFQcF9aiICQf+fBksNACACQcACcCJEIARKDQAgRCA/SA0AQQEgQCACQZCMwoMAai0AAEEBRhshQCACQZDMzoMAai0AAEUNACACQQJ0QZCWnYcAaiJEKAIADQAgRCBBNgIAIEVBAnRBkJa2hwBqIAI2AgAgRUEBaiFFCwJAIAVBf2oiAkH/nwZLDQAgAkHAAnAiRCAESg0AIEQgP0gNAEEBIEAgAkGQjMKDAGotAABBAUYbIUAgAkGQzM6DAGotAABFDQAgAkECdEGQlp2HAGoiRCgCAA0AIEQgQTYCACBFQQJ0QZCWtocAaiACNgIAIEVBAWohRQsCQCAFQQFqIgJB/58GSw0AIAJBwAJwIkQgBEoNACBEID9IDQBBASBAIAJBkIzCgwBqLQAAQQFGGyFAIAJBkMzOgwBqLQAARQ0AIAJBAnRBkJadhwBqIkQoAgANACBEIEE2AgAgRUECdEGQlraHAGogAjYCACBFQQFqIUULAkAgBUG/AmoiAkH/nwZLDQAgAkHAAnAiRCAESg0AIEQgP0gNAEEBIEAgAkGQjMKDAGotAABBAUYbIUAgAkGQzM6DAGotAABFDQAgAkECdEGQlp2HAGoiRCgCAA0AIEQgQTYCACBFQQJ0QZCWtocAaiACNgIAIEVBAWohRQsCQCAFQcACaiICQf+fBksNACACQcACcCJEIARKDQAgRCA/SA0AQQEgQCACQZCMwoMAai0AAEEBRhshQCACQZDMzoMAai0AAEUNACACQQJ0QZCWnYcAaiJEKAIADQAgRCBBNgIAIEVBAnRBkJa2hwBqIAI2AgAgRUEBaiFFCwJAIAVBwQJqIgVB/58GSw0AIAVBwAJwIgIgBEoNACACID9IDQBBASBAIAVBkIzCgwBqLQAAQQFGGyFAIAVBkMzOgwBqLQAARQ0AIAVBAnRBkJadhwBqIgQoAgANACAEIEE2AgAgRUECdEGQlraHAGogBTYCACBFQQFqIUULIANBBGohAyBCQQFqIkIgRUgNAAsCQCABQQJIDQBBASEDQQIhRUGQls+HACECA0AgA0ECdEGQls+HAGooAgAiQkECdEGQlvSDAGoqAgAhJCACIQUgRSEEAkACQANAIAUoAgAiP0ECdEGQlvSDAGoqAgAgJF8NASAFQQRqID82AgAgBUF8aiEFIARBf2oiBEEBSg0AC0EAIQUMAQsgBEF/aiEFCyAFQQJ0QZCWz4cAaiBCNgIAIAJBBGohAiBFQQFqIUUgA0EBaiIDIAFHDQALCyABQQFIDQBBACFKQX9BACgCkJbPhwAgQBsiSSBJQcACbiJUQcACbGshVQNAIEpBAnRBkJbPhwBqKAIAIgIgAkHAAm0iQkHAAmxrIUQCQAJAIElBAEgNACBEIFVrIgUgBWwgQiBUayIFIAVsakEQSQ0BCyACQZCMwoMAakEDOgAAQQEhBCBEQQEgREEBShsiBUG+AiAFQb4CSBshSyBCQQEgQkEBShsiBUG+AiAFQb4CSBshSEGQls+HACE/A0AgPygCACIFQcB9bSEDIAVBwAJvIUVBACFAAkAgBSACRg0AIAVBkOzUgwBqLQAARQ0AIEQgRWsiBSAFbCADIEJqIgUgBWxqQRlJIUALAkAgBCABTg0AID9BBGohPyAEQQFqIQQgQEUNAQsLIEANACACQZDs1IMAakEBOgAAIEhBwAJsIEtqIgVBAnRBkJaNhABqIgRDAACsQiAFQQR0QYSM5IAAaioCAEMAAAAAl0OVE/k/lCIkICRDAACsQl4bQwAArMKXIiVDO6q4P5RDAAAAP5KOIiT8AEEXdEGAgID8A2q+QwAASEWUICUgJEMAgDG/lJIgJEODgF45lJIiJEMAAIA/kiAkICSUICRDZ2lQOZRDzkO3OpIgJJRDCIkIPJIgJJRDwakqPZIgJJRDqqoqPpIgJJRDAAAAP5KUkpQgBCoCAJI4AgALIEpBAWoiSiABRw0ACwsgQ0EBaiJDQYCgBkcNAAtBCSFCC0GAjKmDACBCQZCW1YUAEIqAgIAAIA9BAnQiBUHAioCAAGooAgAiBEEBIARBAUobIUQgBUHgioCAAGohSiAFQeCLgIAAav0JAgAhEyAFQaCKgIAAaioCACElIAVBgIqAgABqKgIAIUcgBUHgiYCAAGoqAgAhTyAQ/RMhEUEAIQEDQAJAAkAgD0ECSw0AQQAhBUGA4HkhBANAIAVBkJaBiABqIAggBUGQlqCGAGr9AAQAIBP95gEgBUGQloeGAGr9AAQAIA395gEgO/3kAf3mASAEQZCsyIMAav1cAgAiC/0MAAAAAAAAAAAAAAAAAAAAACIJ/SQgCyAJ/SMgBEGQzM6DAGr9XAIAIAn9JP1O/VD9hwH9pwH9UiAFQYCMqYMAav0ABAD95AH9CwQAIAVBEGohBSAEQQRqIgQNAAwCCwtBkJaBiABBgIypgwBBgIAZ/AoAAAsQi4CAgAAiPxCMgICAAEGAjKmDACBCQZCWvIUAEIqAgIAAQQAhBUGAgGchBANAAkAgBUGQjMKDAGotAAANACAFQZCsyIMAai0AAA0AIARBgIzCgwBqIkAgBEGQlqCGAGoqAgAgR5QgBEGQloeGAGoqAgCUIARBkJbuhQBqKgIAIARBkJbVhQBqKgIAkyBPlJJDAACgwZcgQCoCAJIiJDgCACAEQZCWgYgAaioCACAEQZCWmogAaioCAJMiRkMAAAAAXw0AIAVBkMzOgwBqLQAADQAgQCBGQ5qZGT+UICSSOAIACyAFQQFqIQUgBEEEaiIEDQALAkAgP0EBSCICDQAgP0EBaiFAID9BAnRBjJaaiABqIQUDQAJAIAUoAgAiBEECdCJFQYCMkIMAaigCACIDIARGDQAgBEGQzM6DAGotAABFDQAgA0GQzM6DAGotAABFDQAgA0GQrMiDAGotAAANACADQZCMwoMAai0AAA0AIANBAnRBgIypgwBqIgQqAgAgRUGAjKmDAGoqAgAiJF8NACAEICQ4AgALIAVBfGohBSBAQX9qIkBBAUsNAAsLQYCAZyEFA0AgBUGQluWIAGogBUGQlr+EAGr9AAQA/QwdWpxAHVqcQB1anEAdWpxA/eYBIAVBgIyQgwBq/QAEAP3jAf3mASAFQZCWzIgAav0ABAAgEf3mAf3nAf0LBAAgBUEQaiIFDQALAkAgD0UNACBK/QkCACESQYCAZyEFA0AgBUGQluWIAGoiBP0ABAAgCiAh/QxmZuY+ZmbmPmZm5j5mZuY+IAVBgIzCgwBq/QAEAP0MwcDAO8HAwDvBwMA7wcDAO/3mASIJIAn9aP3lAf0MmpmZPpqZmT6amZk+mpmZPv1D/VIgEiAFQZCW8YQAav0ABAD95gEiDv3mASIJIAkgCv1E/VIgFP3pASILIBX95gEgDf3kAf1oIgn9+AFBF/2rASAW/a4B/eYBIAsgCSAd/eYB/eQBIAkgF/3mAf3kASIJIAz95AEgCSAJ/eYBIAkgGP3mASAZ/eQBIAn95gEgGv3kASAJ/eYBIBv95AEgCf3mASAc/eQBIAn95gEgDf3kAf3mAf3kAf3mASELAkAgDiAm/UYiCf0bAEEBcUUNACAEIAv9HwA4AgALAkAgCf0bAUEBcUUNACAFQZSW5YgAaiAL/R8BOAIACwJAIAn9GwJBAXFFDQAgBUGYluWIAGogC/0fAjgCAAsCQCAJ/RsDQQFxRQ0AIAVBnJbliABqIAv9HwM4AgALIAVBEGoiBQ0ACwsCQCACDQBBkJaaiAAhBQNAAkAgBSgCACIEQQJ0IkBBgIyQgwBqKAIAIgMgBEYNACAEQZCsyIMAai0AAA0AIANBAnRBgIypgwBqKgIAIEBBkJbMiABqKgIAIiSUIEBBgIypgwBqIgQqAgAiRpIgJEMAAIA/kpUiJCBGYA0AIAQgJDgCAAsgBUEEaiEFID9Bf2oiPw0ACwtBkJajhQBBgIypgwBBgIAZ/AoAAEEBIUVBACFAQcECIQMDQEGIdiE/IAMhBQNAIEAgP2oiBEGMqqOFAGoqAgAhJAJAIAVBkKzIgwBqLQAAIAVBkIzCgwBqLQAAcg0AIARBkKqjhQBqKgIAIARBiKqjhQBqKgIAkiAEQYygo4UAaioCAJIgBEGMtKOFAGoqAgCSQwAAgD6UICSTICWUICSSISQLIARB/J+pgwBqICQ4AgAgBUEBaiEFID9BBGoiPw0ACyADQcACaiEDIEBBgApqIUAgRUEBaiJFQb8CRw0ACyABQQFqIgEgREcNAAsCQCAAQX5qQQNPDQAgD0ECdEGAi4CAAGohQEMAAPBAIBCVQwAAAD+SjvwAIQRBgIBnIQUDQCAFQZCWnYcAaiAFQYCMwoMAav0ABAAiCSAJ/eYB/QsEACAFQaCWnYcAaiAFQZCMwoMAav0ABAAiCSAJ/eYB/QsEACAFQbCWnYcAaiAFQaCMwoMAav0ABAAiCSAJ/eYB/QsEACAFQcCWnYcAaiAFQbCMwoMAav0ABAAiCSAJ/eYB/QsEACAFQcAAaiIFDQALQYCMqYMAIARBASAEQQFKGyIFQZCWvIUAEIqAgIAAQZCWhIcAIAVBkJaKhQAQioCAgABBACEEQYDgeSEFA0ACQCAFQZCsyIMAai0AAA0AIAVBkMzOgwBqLQAADQAgBEGQlryFAGoqAgAiJCAEQZCWioUAaioCACAkICSUk0MAAAAAl5FDPQrXvpSSIiUgBEGAjKmDAGoiPyoCACIkXw0AID8gQCoCACAlICSTlCAEQZCW8YQAaioCAJQgJJI4AgALIARBBGohBCAFQQFqIgUNAAsLAkACQCAPQQJLDQAgD0ECdEHgi4CAAGr9CQIAIQtBACEFQYDgeSEEA0AgBUGQloGIAGogCCAFQZCWoIYAav0ABAAgC/3mASAFQZCWh4YAav0ABAAgDf3mASA7/eQB/eYBIARBkKzIgwBq/VwCACIK/QwAAAAAAAAAAAAAAAAAAAAAIgn9JCAKIAn9IyAEQZDMzoMAav1cAgAgCf0k/U79UP2HAf2nAf1SIAVBgIypgwBq/QAEAP3kAf0LBAAgBUEQaiEFIARBBGoiBA0ADAILC0GQloGIAEGAjKmDAEGAgBn8CgAACxCLgICAACJCEIyAgIAAAkAgD0UNAAJAIEJBAUgNACAPQQJ0QaCLgIAAaiFEQZCWmogAIT8gQiEDA0AgPygCACJAQZCMwoMAai0AACEEAkACQAJAIEBBAnQiBUGAjPeCAGoqAgAiRkMAgLtEYCJFDQAgBEH/AXFBAUcNASAFQZCWvIUAaiAFQYCMqYMAaioCACIlOAIAQQEhBEMAAABAISQMAgsgBUGQlryFAGogBUGAjKmDAGoqAgAiJTgCAEMAAABAISQCQCAEQf8BcUEBRw0AQQEhBAwCC0MAAKxCQYF/QYJ/IEZDPsMuOpS8IgFB////A3FBgICA+ANyviIkQ/MENT9dIgIbIAFBF3ZB/wFxarJDGHIxP5QgJEMAAIC/kiAkQwAAAIAgAhuSIiSSICQgJJQgJEO7IZA9lEO40eu9kiAklEMaJe89kiAklENPXf69kiAklEO/6RE+kiAklENQriq+kiAklEOszkw+kiAklEP8/3++kiAklEOqqqo+kiAklEMAAAC/kpSSQ+xRuD6UIiQgJEMAAKxCXhtDAACswpciRkM7qrg/lEMAAAA/ko4iJPwAQRd0QYCAgPwDar5DAACAQJQgRiAkQwCAMb+UkiAkQ4OAXjmUkiIkQwAAgD+SICQgJJQgJENnaVA5lEPOQ7c6kiAklEMIiQg8kiAklEPBqSo9kiAklEOqqio+kiAklEMAAAA/kpSSlCEkDAELIAVBkJa8hQBqIQECQCAFQYCMkIMAaigCACICIEBHDQAgASAFQYCMqYMAaioCACIlOAIAQwAAAAAhJAwBCyABIAJBAnQiAkGQlryFAGoqAgAiJTgCACACQZCW1YUAaioCACEkCyAFQZCW1YUAaiAkOAIAAkAgBEH/AXENACBFDQAgQEGQrMiDAGotAABB/wFxDQAgBUGAjKmDAGoiBSoCACAlkyJGQwAAAABfDQAgRiBEKgIAICSUIiRDzczMP5RgDQACQAJAIEYgJGANACBGQ4/C9T2UISQMAQsgRiAkk0Pe3R1AlCAkQ4/C9T2UkiEkCyAFICQgJZI4AgALID9BBGohPyADQX9qIgMNAAsLIA9BAnRBwIuAgABq/QkCACERQQAhBEGAgGchBQNAIAVBgIzCgwBqIj/9AAQAIgn9DMHAwDvBwMA7wcDAO8HAwDv95gEiDSAN/WgiDf3lASIK/QyamRk+mpkZPpqZGT6amRk+/eYBIA395AEgDCAK/QwV+SxAFfksQBX5LEAV+SxA/eYB/QwxRb6/MUW+vzFFvr8xRb6//eQBIg0gDSAM/UT9UiAI/ekBIg0gDf3mAf0MmplZP5qZWT+amVk/mplZP/3mASAoIA0gDf3kAf3lAf3mAf3kASA8/eYBIAn95QEgESAFQZCW8YQAav0ABAD95gEiDv3mASAJ/eQBIQ0gCSAFQZCW1YUAav0ABAAiCv3oASELAkAgBEGQjMKDAGooAgAgBEGQrMiDAGooAgBy/RH9DAAAAAAAAAAAAAAAAAAAAAD9I/2HAf2nASAOICb9Rv1OIAVBgIyQgwBq/QAEACA9/UP9TiAJIDv9Rv1OIgn9GwBBAXFFDQAgPyAN/R8AIAv9HwAgDSAK/UT9GwBBAXEbOAIACwJAIAn9GwFBAXFFDQAgBUGEjMKDAGogDf0fASAL/R8BIA0gCv1E/RsBQQFxGzgCAAsCQCAJ/RsCQQFxRQ0AIAVBiIzCgwBqIA39HwIgC/0fAiANIAr9RP0bAkEBcRs4AgALAkAgCf0bA0EBcUUNACAFQYyMwoMAaiAN/R8DIAv9HwMgDSAK/UT9GwNBAXEbOAIACyAEQQRqIQQgBUEQaiIFDQALCwJAIEJBAUgNACBCQQFqIQQgQkECdEGMlpqIAGohBQNAAkAgBSgCACI/QQJ0IkBBgIyQgwBqKAIAIgMgP0YNACBAQYCM94IAaioCAEMAgLtEXw0AIANBkKzIgwBqLQAADQAgA0GQjMKDAGotAAANACADQQJ0QYCMqYMAaiI/KgIAIEBBgIypgwBqKgIAIiRfDQAgPyAkOAIACyAFQXxqIQUgBEF/aiIEQQFLDQALC0GAgGchBUGQjMKDACEEA0BDAAAAACEkAkAgBC0AAEEBRg0AIAVBkJaNhABqKgIAISQCQCAFQYCMwoMAaiI/KgIAIiVDAAAAP2ANACA/ICRDzcxMPZdDAAAAP5YiJTgCAAsgJSAkkyEkCyAFQYCM94IAaiAkOAIAIARBAWohBCAFQQRqIgUNAAtBgOB5IT9BACEFQQAhBANAIAVB4NanjwBqIkBBqNa58wQ2AgAgBUHg1o6PAGoiA0F/NgIAIARBwAJuIUUCQCAFQYCM94IAaioCAEMAgLtEXQ0AID9BkKzIgwBqLQAAQQFGDQAgQEEANgIAIAMgP0GAoAZqIkA2AgAgBUHg1tmPAGogQEHAAm4iQLIiJDgCACAFQeDWwI8AaiBAQQJ0QZCM9IMAaioCACIlIAQgRUHAAmxrspQiRjgCACAFQeDWi5AAaiAFQYCMkIMAaigCACJAQcACbSIDsiAkkyIkOAIAIAVB4NbyjwBqICUgQCADQcACbGuylCBGkyIlOAIAIAVB4NakkABqQwAAgD8gJSAllCAkICSUkiIklUMAAAAAICRDAAAAAF4bOAIACyA/QQFqIT8gBEEBaiEEIAVBBGoiBUGAgBlHDQALQQEhQgNAQQAhRUEBIQIDQCACQQJ0QZCM9IMAaioCACFGIAKyISVBASEEQQAhPwNAIEYgBLKUISQCQCBFID9qIgVB4OCOjwBqKAIAIkBBAEgNACBAIAVB5OCOjwBqIgEoAgBGDQAgJCBAQQJ0IgNB4NbAjwBqKgIAkyJHQwAAgD8gA0Hg1ouQAGoqAgAiTyAlIANB4NbZjwBqKgIAkyJSlCBHIANB4NbyjwBqKgIAIk6UkiADQeDWpJAAaioCAJQiRyBHQwAAgD9eG0MAAAAAlyJHIE6UkyJOIE6UIFIgRyBPlJMiRyBHlJIiRyAFQeTgp48AaiIDKgIAYA0AIAEgQDYCACADIEc4AgALAkAgBUHg1o6PAGooAgAiQEEASA0AIEAgBUHk4I6PAGoiASgCAEYNACAkIEBBAnQiA0Hg1sCPAGoqAgCTIkdDAACAPyADQeDWi5AAaioCACJPICUgA0Hg1tmPAGoqAgCTIlKUIEcgA0Hg1vKPAGoqAgAiTpSSIANB4NakkABqKgIAlCJHIEdDAACAP14bQwAAAACXIkcgTpSTIk4gTpQgUiBHIE+UkyJHIEeUkiJHIAVB5OCnjwBqIgMqAgBgDQAgASBANgIAIAMgRzgCAAsCQCAFQeTWjo8AaigCACJAQQBIDQAgQCAFQeTgjo8AaiIBKAIARg0AICQgQEECdCIDQeDWwI8AaioCAJMiR0MAAIA/IANB4NaLkABqKgIAIk8gJSADQeDW2Y8AaioCAJMiUpQgRyADQeDW8o8AaioCACJOlJIgA0Hg1qSQAGoqAgCUIkcgR0MAAIA/XhtDAAAAAJciRyBOlJMiTiBOlCBSIEcgT5STIkcgR5SSIkcgBUHk4KePAGoiAyoCAGANACABIEA2AgAgAyBHOAIACwJAIAVB6NaOjwBqKAIAIkBBAEgNACBAIAVB5OCOjwBqIgEoAgBGDQAgJCBAQQJ0IgNB4NbAjwBqKgIAkyIkQwAAgD8gA0Hg1ouQAGoqAgAiRyAlIANB4NbZjwBqKgIAkyJPlCAkIANB4NbyjwBqKgIAIlKUkiADQeDWpJAAaioCAJQiJCAkQwAAgD9eG0MAAAAAlyIkIFKUkyJSIFKUIE8gJCBHlJMiJCAklJIiJCAFQeTgp48AaiIFKgIAYA0AIAEgQDYCACAFICQ4AgALIARBAWohBCA/QQRqIj9B+AlHDQALQb8CIQQgRSEFA0AgBEF/aiEEAkAgBUHc6o6PAGooAgAiP0EASA0AID8gBUHY6o6PAGoiAygCAEYNACBGIASylCA/QQJ0IkBB4NbAjwBqKgIAkyIkQwAAgD8gQEHg1ouQAGoqAgAiRyAlIEBB4NbZjwBqKgIAkyJPlCAkIEBB4NbyjwBqKgIAIlKUkiBAQeDWpJAAaioCAJQiJCAkQwAAgD9eG0MAAAAAlyIkIFKUkyJSIFKUIE8gJCBHlJMiJCAklJIiJCAFQdjqp48AaiJAKgIAYA0AIAMgPzYCACBAICQ4AgALIAVBfGohBSAEQQFLDQALIEVBgApqIUUgAkEBaiICQcACRw0AC0G+AiEFQQAhRQNAIAUiAUECdEGQjPSDAGoqAgAhRiABsiElQb8CIQQgRSEFA0AgRiAEQX9qIgSylCEkAkAgBUHczKePAGooAgAiP0EASA0AID8gBUHYzKePAGoiAygCAEYNACAkID9BAnQiQEHg1sCPAGoqAgCTIkdDAACAPyBAQeDWi5AAaioCACJPICUgQEHg1tmPAGoqAgCTIlKUIEcgQEHg1vKPAGoqAgAiTpSSIEBB4NakkABqKgIAlCJHIEdDAACAP14bQwAAAACXIkcgTpSTIk4gTpQgUiBHIE+UkyJHIEeUkiJHIAVB2MzAjwBqIkAqAgBgDQAgAyA/NgIAIEAgRzgCAAsCQCAFQdTWp48AaigCACI/QQBIDQAgPyAFQdjMp48AaiIDKAIARg0AICQgP0ECdCJAQeDWwI8AaioCAJMiR0MAAIA/IEBB4NaLkABqKgIAIk8gJSBAQeDW2Y8AaioCAJMiUpQgRyBAQeDW8o8AaioCACJOlJIgQEHg1qSQAGoqAgCUIkcgR0MAAIA/XhtDAAAAAJciRyBOlJMiTiBOlCBSIEcgT5STIkcgR5SSIkcgBUHYzMCPAGoiQCoCAGANACADID82AgAgQCBHOAIACwJAIAVB2NanjwBqKAIAIj9BAEgNACA/IAVB2MynjwBqIgMoAgBGDQAgJCA/QQJ0IkBB4NbAjwBqKgIAkyJHQwAAgD8gQEHg1ouQAGoqAgAiTyAlIEBB4NbZjwBqKgIAkyJSlCBHIEBB4NbyjwBqKgIAIk6UkiBAQeDWpJAAaioCAJQiRyBHQwAAgD9eG0MAAAAAlyJHIE6UkyJOIE6UIFIgRyBPlJMiRyBHlJIiRyAFQdjMwI8AaiJAKgIAYA0AIAMgPzYCACBAIEc4AgALAkAgBUHc1qePAGooAgAiP0EASA0AID8gBUHYzKePAGoiAygCAEYNACAkID9BAnQiQEHg1sCPAGoqAgCTIiRDAACAPyBAQeDWi5AAaioCACJHICUgQEHg1tmPAGoqAgCTIk+UICQgQEHg1vKPAGoqAgAiUpSSIEBB4NakkABqKgIAlCIkICRDAACAP14bQwAAAACXIiQgUpSTIlIgUpQgTyAkIEeUkyIkICSUkiIkIAVB2MzAjwBqIkAqAgBgDQAgAyA/NgIAIEAgJDgCAAsgBUF8aiEFIARBAUsNAAtBASEEIEUhBQNAAkAgBUHgwqePAGooAgAiP0EASA0AID8gBUHkwqePAGoiAygCAEYNACBGIASylCA/QQJ0IkBB4NbAjwBqKgIAkyIkQwAAgD8gQEHg1ouQAGoqAgAiRyAlIEBB4NbZjwBqKgIAkyJPlCAkIEBB4NbyjwBqKgIAIlKUkiBAQeDWpJAAaioCAJQiJCAkQwAAgD9eG0MAAAAAlyIkIFKUkyJSIFKUIE8gJCBHlJMiJCAklJIiJCAFQeTCwI8AaiJAKgIAYA0AIAMgPzYCACBAICQ4AgALIAVBBGohBSAEQQFqIgRBvwJHDQALIEVBgHZqIUUgAUF/aiEFIAENAAsgQkEBcSEFQQAhQiAFDQALQYCMqYMAQQVBkJa8hQAQioCAgABBkIzCgwAhBEGAgGchBQNAIAVB4NbWkABqIAggKSAqIAVBgIyQgwBq/QAEACAM/eQBIg0gK/1OICz9UCIJIC39QyIK/VIgDUEX/a0BIC79Tv2uAf36ASAv/eYBIAkgIf3kASAJIDAgCv1S/eQBIgn95AEgCSAJ/eYBIAkgMf3mASAy/eQBIAn95gEgM/3kASAJ/eYBIDT95AEgCf3mASA1/eQBIAn95gEgNv3kASAJ/eYBIDf95AEgCf3mASA4/eQBIAn95gEgOf3kASAJ/eYBIDr95AH95gH95AH9DBDWiD0Q1og9ENaIPRDWiD395gEgBP1cAgD9DAEBAQEBAQEBAQEBAQEBAQH9I/2HAf2nAf1S/QsEACAEQQRqIQQgBUEQaiIFDQALIBBDAAB/QZQhTiAQQwAAekSUIUdBACFIQQAhQUEAIUUDQCBFQcACbCFLIEVBAnRBkIz0gwBqKgIAIEeUIU8gQSE/QQAhBANAIEggBGoiQCBAQcACaiBFQb8CRhsiBUECdCIBQYCMqYMAaioCACBAQcB9aiAEIEUbIgNBAnQiAkGAjKmDAGoqAgCTIEcgBSADa0HAAm2ylJUhJSBAIARBvwJHIgVqQQJ0IkJBgIypgwBqKgIAIEBBf2ogSyAEG0ECdCJEQYCMqYMAaioCAJMgTyAEIAVqIARBASAEQQFLG2tBAWqylJUhRiA/IQUCQAJAAkAgQEGQjMKDAGotAABBAUYNACBAQZCsyIMAai0AAEEBRw0BIAQgS2pBAnQhBQtBgAEhAyAFQYGMk4IAakGAAToAACAFQYCMk4IAakGAAToAAEEBIUoMAQsgP0GBjJOCAGogJYtDAACAP5aRIiSMICQgJUMAAAAAXRtDAAD/QpRDAAAAQ5KO/AA6AAAgP0GAjJOCAGogRotDAACAP5aRIiSMICQgRkMAAAAAXRtDAAD/QpRDAAAAQ5KO/AA6AAAgP0GAjKmDAGoqAgAgP0GQlvSDAGoqAgCTIiSLQz7DLjqUQwAAgD+WkSJSjCBSICRDAAAAAF0bQwAA/0KUQwAAAEOSjvwAIQNBACFKID8hBQtB/wEhQCAFQYOMxYIAakH/AToAACAFQYKMk4IAaiADOgAAIAVBg4ysggBqQf8BOgAAIAVBg4yTggBqQf8BOgAAQQAhAwJAAkAgP0Hg1o6PAGooAgAiSUEATg0AQf8BIUkMAQtBgX9Bgn8gSUECdCJJQYCM94IAaioCAEMAAIA/krwiQEH///8DcUGAgID4A3K+IiRD8wQ1P10iAxsgQEEXdkH/AXFqskMYcjE/lCAkQwAAgL+SICRDAAAAgCADG5IiJJIgJCAklCAkQ7shkD2UQ7jR672SICSUQxol7z2SICSUQ09d/r2SICSUQ7/pET6SICSUQ1CuKr6SICSUQ6zOTD6SICSUQ/z/f76SICSUQ6qqqj6SICSUQwAAAL+SlJJDOk2IQZRDAAAAP5KO/AAiQEH/ASBAQf8BSBshAyBOID9B4NanjwBqKgIAkZRDAAAAP5KO/AAiQEH/ASBAQf8BSBshQCA/QYCMqYMAaioCACBJQYCMqYMAaioCAJNDAAAAAJdDDnTaOpRDAACAP5aRQwAAf0OUQwAAAD+SjvwAQf8BcSFJCyAFQYKMrIIAaiBJOgAAIAVBgYysggBqIAM6AAAgBUGAjKyCAGogQDoAACAFQYCMxYIAaiA/QeDWvZAAaioCACBCQeDWvZAAaioCACBEQeDWvZAAaioCAJJDZmbmPpQgAUHg1r2QAGoqAgAgAkHg1r2QAGoqAgCSQ2Zm5j6Ul5dDAAB/Q5RDAAAAP5KO/AAiQEH/ASBAQf8BSBs6AABBgAEhQAJAIEoNACA/QYCMqYMAaioCACA/QZCWvIUAaioCAJMiJItDbxIDO5RDAACAP5aRIlKMIFIgJEMAAAAAXRtDAAD/QpRDAAAAQ5KO/AAhQAsgBUGBjMWCAGogQDoAACAFQYKMxYIAaiAlICWUIEYgRpSSkUMAAIA/lpFDAAB/Q5RDAAAAP5KO/AA6AAAgP0EEaiE/IARBAWoiBEHAAkcNAAsgSEHAAmohSCBBQYAKaiFBIEVBAWoiRUHAAkcNAAsLgRoMAn8DewF/AX0DfwF8AX8DewN/AXsDfwF7I4CAgIAAQYAKayIDJICAgIAAQQAgAWsiBP0RIgX9DAAAAAABAAAAAAAAAAAAAAAiBv2uASEHQwAAgD8gAUEBdCIIQQFyspUhCUGQlqOFACEKQQAhCwNAIAAgC0GACmxqIQwCQAJAIAFBAE4NAEQAAAAAAAAAACENDAELAkACQCAIDQBEAAAAAAAAAAAhDSAEIQ4MAQv9DAAAAAAAAAAAAAAAAAAAAAAhDyAIIQ4gByEQA0AgDyAMIBD9DAAAAAAAAAAAAAAAAAAAAAD9uAEiEf0bAEECdGoqAgC7/RQgDCAR/RsBQQJ0aioCALv9IgH98AEhDyAQ/QwCAAAAAgAAAAIAAAACAAAA/a4BIRAgDkF+aiIODQALIA8gDyAQ/Q0ICQoLDA0ODwABAgMEBQYH/fAB/SEAIQ0gASEOCyANIAwgDkEAIA5BAEobQQJ0aioCALugIQ0LIAxBBGohEkEAIQ4gCiETA0AgEyAJIA22lDgCACANIBIgASAOaiIUQb4CIBRBvgJIG0ECdGoqAgC7oCAMIAQgDmoiFEEAIBRBAEobQQJ0aioCALuhIQ0gE0EEaiETIA5BAWoiDkHAAkcNAAsgCkGACmohCiALQQFqIgtBwAJHDQALIAP9DAAAAAAAAAAAAAAAAAAAAAAiFf0LBPAJIAMgFf0LBOAJIAMgFf0LBNAJIAMgFf0LBMAJIAMgFf0LBLAJIAMgFf0LBKAJIAMgFf0LBJAJIAMgFf0LBIAJIAMgFf0LBPAIIAMgFf0LBOAIIAMgFf0LBNAIIAMgFf0LBMAIIAMgFf0LBLAIIAMgFf0LBKAIIAMgFf0LBJAIIAMgFf0LBIAIIAMgFf0LBPAHIAMgFf0LBOAHIAMgFf0LBNAHIAMgFf0LBMAHIAMgFf0LBLAHIAMgFf0LBKAHIAMgFf0LBJAHIAMgFf0LBIAHIAMgFf0LBPAGIAMgFf0LBOAGIAMgFf0LBNAGIAMgFf0LBMAGIAMgFf0LBLAGIAMgFf0LBKAGIAMgFf0LBJAGIAMgFf0LBIAGIAMgFf0LBPAFIAMgFf0LBOAFIAMgFf0LBNAFIAMgFf0LBMAFIAMgFf0LBLAFIAMgFf0LBKAFIAMgFf0LBJAFIAMgFf0LBIAFIAMgFf0LBPAEIAMgFf0LBOAEIAMgFf0LBNAEIAMgFf0LBMAEIAMgFf0LBLAEIAMgFf0LBKAEIAMgFf0LBJAEIAMgFf0LBIAEIAMgFf0LBPADIAMgFf0LBOADIAMgFf0LBNADIAMgFf0LBMADIAMgFf0LBLADIAMgFf0LBKADIAMgFf0LBJADIAMgFf0LBIADIAMgFf0LBPACIAMgFf0LBOACIAMgFf0LBNACIAMgFf0LBMACIAMgFf0LBLACIAMgFf0LBKACIAMgFf0LBJACIAMgFf0LBIACIAMgFf0LBPABIAMgFf0LBOABIAMgFf0LBNABIAMgFf0LBMABIAMgFf0LBLABIAMgFf0LBKABIAMgFf0LBJABIAMgFf0LBIABIAMgFf0LBHAgAyAV/QsEYCADIBX9CwRQIAMgFf0LBEAgAyAV/QsEMCADIBX9CwQgIAMgFf0LBBAgAyAV/QsEAAJAIAFBAEgNACAEIQoDQCAKQQAgCkEAShtBgApsQZCWo4UAaiESQYB2IQ4DQCADIA5qIhNBgApqIhQgFP0ABAAgEiAOaiIUQYAKav0ABAD95AH9CwQAIBNBkApqIgwgDP0ABAAgFEGQCmr9AAQA/eQB/QsEACATQaAKaiIMIAz9AAQAIBRBoApq/QAEAP3kAf0LBAAgE0GwCmoiEyAT/QAEACAUQbAKav0ABAD95AH9CwQAIA5BwABqIg4NAAsgCiABRiEOIApBAWohCiAORQ0ACwsgCf0TIRAgBCEWIAEhFyACIQtBACEYA0AgFkEAIBZBAEobQYAKbEGQlqOFAGohCCAXQb4CIBdBvgJIG0GACmxBkJajhQBqIQBBgHYhDgNAIAsgDmoiE0GACmogAyAOaiIUQYAKaiIM/QAEACIPIBD95gH9CwIAIAggDmoiEkGACmr9AAQAIREgACAOaiIKQYAUav0ABAAhByATQZAKaiAUQZAKaiIT/QAEACIZIBD95gH9CwIAIAwgByAP/eQBIBH95QH9CwQAIBMgGSAKQZAUav0ABAD95AEgEkGQCmr9AAQA/eUB/QsEACAOQSBqIg4NAAsgFkEBaiEWIBdBAWohFyALQYAKaiELIBhBAWoiGEHAAkcNAAsgAUEBdCEIIAUgBv2uASEZQZCWo4UAIQpBACELA0AgAiALQYAKbGohDAJAAkAgAUEATg0ARAAAAAAAAAAAIQ0MAQsCQAJAIAgNAEQAAAAAAAAAACENIAQhDgwBC/0MAAAAAAAAAAAAAAAAAAAAACERIAghDiAZIQ8DQCARIAwgD/0MAAAAAAAAAAAAAAAAAAAAAP24ASIH/RsAQQJ0aioCALv9FCAMIAf9GwFBAnRqKgIAu/0iAf3wASERIA/9DAIAAAACAAAAAgAAAAIAAAD9rgEhDyAOQX5qIg4NAAsgESARIBD9DQgJCgsMDQ4PAAECAwQFBgf98AH9IQAhDSABIQ4LIA0gDCAOQQAgDkEAShtBAnRqKgIAu6AhDQsgDEEEaiESQQAhDiAKIRMDQCATIAkgDbaUOAIAIA0gEiABIA5qIhRBvgIgFEG+AkgbQQJ0aioCALugIAwgBCAOaiIUQQAgFEEAShtBAnRqKgIAu6EhDSATQQRqIRMgDkEBaiIOQcACRw0ACyAKQYAKaiEKIAtBAWoiC0HAAkcNAAsgAyAV/QsE8AkgAyAV/QsE4AkgAyAV/QsE0AkgAyAV/QsEwAkgAyAV/QsEsAkgAyAV/QsEoAkgAyAV/QsEkAkgAyAV/QsEgAkgAyAV/QsE8AggAyAV/QsE4AggAyAV/QsE0AggAyAV/QsEwAggAyAV/QsEsAggAyAV/QsEoAggAyAV/QsEkAggAyAV/QsEgAggAyAV/QsE8AcgAyAV/QsE4AcgAyAV/QsE0AcgAyAV/QsEwAcgAyAV/QsEsAcgAyAV/QsEoAcgAyAV/QsEkAcgAyAV/QsEgAcgAyAV/QsE8AYgAyAV/QsE4AYgAyAV/QsE0AYgAyAV/QsEwAYgAyAV/QsEsAYgAyAV/QsEoAYgAyAV/QsEkAYgAyAV/QsEgAYgAyAV/QsE8AUgAyAV/QsE4AUgAyAV/QsE0AUgAyAV/QsEwAUgAyAV/QsEsAUgAyAV/QsEoAUgAyAV/QsEkAUgAyAV/QsEgAUgAyAV/QsE8AQgAyAV/QsE4AQgAyAV/QsE0AQgAyAV/QsEwAQgAyAV/QsEsAQgAyAV/QsEoAQgAyAV/QsEkAQgAyAV/QsEgAQgAyAV/QsE8AMgAyAV/QsE4AMgAyAV/QsE0AMgAyAV/QsEwAMgAyAV/QsEsAMgAyAV/QsEoAMgAyAV/QsEkAMgAyAV/QsEgAMgAyAV/QsE8AIgAyAV/QsE4AIgAyAV/QsE0AIgAyAV/QsEwAIgAyAV/QsEsAIgAyAV/QsEoAIgAyAV/QsEkAIgAyAV/QsEgAIgAyAV/QsE8AEgAyAV/QsE4AEgAyAV/QsE0AEgAyAV/QsEwAEgAyAV/QsEsAEgAyAV/QsEoAEgAyAV/QsEkAEgAyAV/QsEgAEgAyAV/QsEcCADIBX9CwRgIAMgFf0LBFAgAyAV/QsEQCADIBX9CwQwIAMgFf0LBCAgAyAV/QsEECADIBX9CwQAAkAgAUEASA0AA0AgBEEAIARBAEobQYAKbEGQlqOFAGohEkGAdiEOA0AgAyAOaiITQYAKaiIUIBT9AAQAIBIgDmoiFEGACmr9AAQA/eQB/QsEACATQZAKaiIMIAz9AAQAIBRBkApq/QAEAP3kAf0LBAAgE0GgCmoiDCAM/QAEACAUQaAKav0ABAD95AH9CwQAIBNBsApqIhMgE/0ABAAgFEGwCmr9AAQA/eQB/QsEACAOQcAAaiIODQALIAQgAUchDiAEQQFqIQQgDg0ACwtBACABayEIQQAhAANAIAhBACAIQQBKG0GACmxBkJajhQBqIQogAUG+AiABQb4CSBtBgApsQZCWo4UAaiELQYB2IQ4DQCACIA5qIhNBgApqIAMgDmoiFEGACmoiBP0ABAAiDyAQ/eYB/QsCACAKIA5qIgxBgApq/QAEACERIAsgDmoiEkGAFGr9AAQAIQcgE0GQCmogFEGQCmoiE/0ABAAiGSAQ/eYB/QsCACAEIAcgD/3kASAR/eUB/QsEACATIBkgEkGQFGr9AAQA/eQBIAxBkApq/QAEAP3lAf0LBAAgDkEgaiIODQALIAhBAWohCCABQQFqIQEgAkGACmohAiAAQQFqIgBBwAJHDQALIANBgApqJICAgIAAC+4YDgR/An0HfwF+Bn8CfQJ7BH8BfQF/AX0CfwJ7AX0jgICAgABBwBRrIgAkgICAgABBkJbGigBBAEGAoAb8CwBBACEBA0ACQAJAAkAgAUGQjMKDAGotAAAOBAIBAQABCyABQZCWxooAakEBOgAAIAFBAnQiAkGAjJCDAGogATYCACACQZCW6IcAakGAyNDLBDYCACACQZC2zIoAakGAoAY2AgAMAQsgAUGQlsaKAGpBAToAACABQQJ0IgNBgIyQgwBqIAE2AgAgA0GQluiHAGogA0GQloGIAGoqAgBDAADIQ0MAAAAAIAFBkMzOgwBqLQAAG5MiBDgCAAJAAkAgBEMAAABDlEMAAFJHkiIFQ/j//0kgBUP4//9JXRtDAAAAAJf8ACICQQAgAkEAShsiBkECdEGQtuWKAGoiBygCACIIRQ0AIAJBAUgNACAIQX9qIgZBAnRBkJbohwBqKgIAIARgDQFBKCEHAkADQAJAIAZBAnRBkLbljgBqKAIAIgINAEEAIQIgBiEIDAILIAYhCCACQX9qIgZBAnQiCUGQluiHAGoqAgAgBF1FDQECQCAJQZC25Y4AaigCACICDQBBACECIAYhCAwCCyAGIQggAkF/aiIGQQJ0IglBkJbohwBqKgIAIARgDQEgB0F+aiIHDQALIAlBkLbljgBqKAIAIQIgBiEICyADQZC25Y4AaiACNgIAIAhBAnRBkLbljgBqIAFBAWo2AgAMAgsgByABQQFqNgIAIANBkLbljgBqIAg2AgAgCA0BIAZBBnYiAkEDdEGQtv6OAGoiAyADKQMAQgEgBkE/ca2GhDcDACAGQQx2IgNBA3RBkLaOjwBqIgggCCkDAEIBIAJBP3GthoQ3AwAgBkEPdkH4/wdxQZDWjo8AaiICIAIpAwBCASADQT9xrYaENwMADAELIAcgAUEBajYCACADQZC25Y4AaiAINgIACyABQQFqIgFBgKAGRw0AC0EAIQpBACELA38CQAJAAkAgCkECdEGQtuWKAGooAgAiDA0AAkACQCAKQQZ1IgFBA3RBkLb+jgBqKQMAIApBP3GtiCINUA0AIA16IQ0MAQsCQAJAIAFBAWoiAUE/cSICRQ0AIAFBBnVBA3RBkLaOjwBqKQMAIAKtiCINUA0AIA16IQ0MAQsgCkEMdSIBQf4DSg0DIAFBAWohAQNAAkAgAUEGdUEDdEGQ1o6PAGopAwAgAUE/ca2IIg1QDQAgASANeqdqIgJBBnQhASACQQN0QZC2jo8AaikDAHohDQwCCyABQUBxQcAAaiIBQYAESA0ADAQLCyABIA2naiIBQQZ0IQogAUEDdEGQtv6OAGopAwB6IQ0LIAogDadqIgpBAnRBkLbligBqKAIAIQwLIApBAnRBkLbligBqIAxBf2oiBkECdCICQZC25Y4AaigCACIBNgIAAkAgAQ0AIApBBnUiA0EDdEGQtv6OAGoiASABKQMAQn4gCq2JgyINNwMAIA1CAFINACAKQQx1IghBA3RBkLaOjwBqIgEgASkDAEJ+IAOtiYMiDTcDACANQgBSDQAgCkESdUEDdEGQ1o6PAGoiASABKQMAQn4gCK2JgzcDAAsgBkF/Sg0BCyAAQQRyIQ4gAEGACmpBBHIhD0GECiEHQZSg/ogAIRBBwQIhEUG/fSESQQEhEwNAIBNBAnRBkIz0gwBqKgIAIRQgAEGAgID8AzYCuBQgAEMAAIA/IBSVIgQ4ArAUIAAgBDgCrBQgAEGAgID8AzYCpBQgAEMAAIA/IBQgFJRDAACAP5KRIhWVIgQ4ArwUIAAgBDgCtBQgACAEOAKoFCAAIAQ4AqAUIAAgFTgCnBQgAEGAgID8AzYCmBQgACAVOAKUFCAAIBQ4ApAUIAAgFDgCjBQgACAVOAKIFCAAQYCAgPwDNgKEFCAAIBU4AoAUQQAhAQJAA0AgACABaiICQQRq/Qz/////////////////////Ihb9CwIAIABBgApqIAFqIgZBBGr9DAAAAAAAAAAAAAAAAAAAAAAiF/0LAgAgBkEUaiAX/QsCACACQRRqIBb9CwIAIAZBJGogF/0LAgAgAkEkaiAW/QsCACABQcAJRg0BIAJBNGogFv0LAgAgBkE0aiAX/QsCACABQcAAaiEBDAALCyAAQgA3AvQTIABCfzcC9AkgE0GACmwiAUGQtsyKAGohGCABQZCW/ogAaiEZIAFBkJbohwBqIRogAUGIwMyKAGooAgAhGyABQYig6IcAaioCACEcIAFBhMDMigBqKAIAIR0gAUGEoOiHAGoqAgAhHkEAIR8gECEIA0AgGSAfQYCAGWxqIQogByAfQQJ0IgJBwImAgABqKAIAQQJ0IgFqIQkgGCABaiEMIBogAWohICAAQaAUaiACaioCACIE/RMhISAf/REhIkGQdiEBA0AgDyABakHwCWoiAiAHIAFqIgZBgKDohwBq/QACACAJIAFqIgNBgKDohwBq/QACAP3lASAh/eYBIAggAWpB8Alq/QACAP3mASIWIAL9AAIAIhcgFiAX/UQgA0GAwMyKAGr9AAIAIAZBgMDMigBq/QACAP05/U4iFv1S/QsCACAOIAFqQfAJaiICICIgAv0AAgAgFv1S/QsCACABQRBqIgENAAsgACAeICAqAvQJkyAElCAKKgL0CZQiBSAAKgL0EyIjIAUgI14gDCgC9AkgHUhxIgEbOAL0EyAAIB8gACgC9AkgARs2AvQJIAAgHCAgKgL4CZMgBJQgCioC+AmUIgQgACoC+BMiBSAEIAVeIAwoAvgJIBtIcSIBGzgC+BMgACAfIAAoAvgJIAEbNgL4CSAIQYCAGWohCCAfQQFqIh9BCEcNAAtBiHYhAiASIQYgESEBA0ACQCABQZCMwoMAai0AAA0AAkACQCAOIAJqQfgJaigCACIDQQBIDQAgByACakH4lZCDAGogASADQQJ0IgNBwImAgABqKAIAajYCACAAQYAUaiADaioCACEEDAELIBRDAACAPyAVIAYgByACakH4lZCDAGooAgBqIgMgA0EfdSIDcyADayIDQcACRhsgA0EBRhshBAsgByACakGIoLOIAGogBDgCAAsgBkF/aiEGIAFBAWohASACQQRqIgINAAsgEkHAfWohEiARQcACaiERIBBBgApqIRAgB0GACmohByATQQFqIhNBvwJHDQALIABBwBRqJICAgIAAIAsPCyACQZC2zIoAaiALNgIAIAtBAnRBkJaaiABqIAY2AgAgBkHAAnAhASACQZCW6IcAaiECQQEhCQJAIAZBwAJJDQBBASEJIAFFDQBBASEJIAFBvwJGDQAgBkG/nQZLIQkLIAtBAWohCyACKgIAISMgAUF/aiEYIAFBAWohIEEAIQEDfyABQQJ0QcCJgIAAaigCACIIIAZqIQICQAJAIAlFDQAgAkH/nwZLDQEgAkHAAnAiAyAgSw0BIAMgGEgNAQsgAkGQlsaKAGoiAy0AAA0AIANBAToAACACQQJ0IgdBgIyQgwBqIAY2AgAgB0GQluiHAGogB0GQloGIAGoqAgAiBEMAAMjDkiAEIAJBkMzOgwBqLQAAGyAHQZCW5YgAaioCACAjkpciBDgCAAJAAkAgCiAEQwAAAEOUQwAAUkeSIgVD+P//SSAFQ/j//0ldG0MAAAAAl/wAIgIgCiACShsiA0ECdEGQtuWKAGoiDigCACICRQ0AIANFDQAgAkF/aiIDQQJ0QZCW6IcAaioCACAEYA0BQSghDwJAA0ACQCADQQJ0QZC25Y4AaigCACICDQBBACECIAMhDgwCCyADIQ4gAkF/aiIDQQJ0Ih9BkJbohwBqKgIAIARdRQ0BAkAgH0GQtuWOAGooAgAiAg0AQQAhAiADIQ4MAgsgAyEOIAJBf2oiA0ECdCIfQZCW6IcAaioCACAEYA0BIA9BfmoiDw0ACyAfQZC25Y4AaigCACECIAMhDgsgB0GQtuWOAGogAjYCACAOQQJ0QZC25Y4AaiAIIAxqNgIADAILIA4gCCAMajYCACAHQZC25Y4AaiACNgIAIAINASADQQZ1IgJBA3RBkLb+jgBqIgggCCkDAEIBIANBP3GthoQ3AwAgA0EMdSIIQQN0QZC2jo8AaiIHIAcpAwBCASACQT9xrYaENwMAIANBEnVBA3RBkNaOjwBqIgIgAikDAEIBIAhBP3GthoQ3AwAMAQsgDiAIIAxqNgIAIAdBkLbljgBqIAI2AgALIAFBAWoiAUEIRg0BDAALCwvDCQMHfwJ9AX9BgIz3ggBBkJaNhABBgIAZ/AoAAAJAIABBAUgNACAAIQECQCAAQQFxRQ0AIABBf2oiAUECdEGQlpqIAGooAgAiAkECdCIDQYCMkIMAaigCACIEIAJGDQAgBEECdEGAjPeCAGoiAiACKgIAIANBgIz3ggBqKgIAkjgCAAsgAEEBRg0AIAFBAWohAiABQQJ0QYiWmogAaiEAA0ACQCAAQQRqKAIAIgFBAnQiA0GAjJCDAGooAgAiBCABRg0AIARBAnRBgIz3ggBqIgEgASoCACADQYCM94IAaioCAJI4AgALAkAgACgCACIBQQJ0IgNBgIyQgwBqKAIAIgQgAUYNACAEQQJ0QYCM94IAaiIBIAEqAgAgA0GAjPeCAGoqAgCSOAIACyAAQXhqIQAgAkF+aiICQQFLDQALC0GQlsyIAEEAQYCAGfwLAEEBIQVBwAIhBgJAA0AgBkECdCEHQQAhASAGIQACQAJAA0AgAEHAAm4hAwJAIAcgAWoiAkGQjNuDAGoqAgAiCCACQYCM94IAaioCACIJXw0AIAAgA0HAfWxqQcF9akHCfUkNACAAIAJBgIyQgwBqKAIAIgNGDQAgA0ECdEGAjJCDAGohBAJAIABBv31qIgYgA0YNACAGIAQoAgBGDQAgAkGMgtuDAGoqAgBDAAAAAFsNACACQfyB94IAaioCACAJXw0AIAAgAkH8gZCDAGooAgBHDQELAkAgAEHAfWoiBiADRg0AIAYgBCgCAEYNACACQZCC24MAaioCAEMAAAAAWw0AIAJBgIL3ggBqKgIAIAlfDQAgACACQYCCkIMAaigCAEcNAQsCQCAAQcF9aiIGIANGDQAgBiAEKAIARg0AIAJBlILbgwBqKgIAQwAAAABbDQAgAkGEgveCAGoqAgAgCV8NACAAIAJBhIKQgwBqKAIARw0BCwJAIABBf2oiBiADRg0AIAYgBCgCAEYNACACQYyM24MAaioCAEMAAAAAWw0AIAJB/Iv3ggBqKgIAIAlfDQAgACACQfyLkIMAaigCAEcNAQsCQCAAQQFqIgYgA0YNACAGIAQoAgBGDQAgAkGUjNuDAGoqAgBDAAAAAFsNACACQYSM94IAaioCACAJXw0AIAAgAkGEjJCDAGooAgBHDQELAkAgAEG/AmoiCiADRg0AIAogBCgCAEYNACACQYyW24MAaioCAEMAAAAAWw0AIAJB/JX3ggBqKgIAIAlfDQAgACACQfyVkIMAaigCAEcNAQsCQCAAQcACaiIKIANGDQAgCiAEKAIARg0AIAJBkJbbgwBqKgIAQwAAAABbDQAgAkGAlveCAGoqAgAgCV8NACAAIAJBgJaQgwBqKAIARw0BCyAAQcECaiIKIANGDQIgCiAEKAIARg0CIAJBlJbbgwBqKgIAQwAAAABbDQIgAkGElveCAGoqAgAgCV8NAiAAIAJBhJaQgwBqKAIARg0CCyABQQRqIQEgAEEBaiIAQcCdBkcNAAsgBUEBcQ0DDAELIAJBkJbMiABqIAg4AgBBACEFIABBv50GRw0BCwtBgIBnIQADQCAAQYCMkIMAaiICIAL9AAQAIABBkJbliABq/QAEAP3pAf0LBAAgAEEQaiIADQALCwsLgAQBAEGACAv4A1g5tDwbL908zcxMPc3MTD3NzEw97FE4PQAAAAAAAAAAzczMP83MDECamRlAzcwMQM3MzD+amZk/AAAAAAAAAAAAAABAAABAQAAAQEAAAEBAAABAQAAAQEAAAAAAAAAAADMzsz8AAABAmpkZQAAAAEAzM7M/AACAPwAAAAAAAAAAAAAAAAAAQEAAAABBAAAAQQAAAEEAAABBAAAAAAAAAADNzMw9zcxMPgAAgD6amZk+rkdhPilcDz4AAAAAAAAAAL/+///A/v//wf7///////8BAAAAPwEAAEABAABBAQAAzcxMPs3MzD3NzMw9zczMPQrXoz2PwnU9AAAAAAAAAAApXA89uB6FPexRuD0K16M9zcxMPY/C9TwAAAAAAAAAAI/CdT7NzMw9CtejPQrXoz2PwvU9zcxMPgAAAAAAAAAAGAAAAAkAAAAHAAAABgAAAAUAAAAEAAAAAAAAAAAAAAAAAAAAMzOzPwAAAEAAAABAAAAAQM3MzD8AAAAAAAAAAAAAAAAAAIA/AACAPwAAgD8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAgD8AAIA/AACAPwAAgD8AAIA/AAAAAAAAAAAAAAAAMzOzPjMzMz/NzEw/AAAAP5qZmT4AAAAAAAAAAAAAIEAAAMA/AAAAPwAAAAAAAAAAAAAAAA=='/*WASM*/;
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
/* On the tile that owns the fork, find a through channel. Walk each
   connected bed just once, so a pool at the tip cannot win (3.57). */
function joinArms(q,px,lines){
  const {level,row,col}=q, nc=cols(level,row), sx=CORE*nc/2048, sy=CORE*rows(level)/1024, km=cellKm(level);
  const seen=new Uint8Array(NN), cells=new Int32Array(NN), joins=new Map();
  function through(x,y){
    const i=y*N+x;
    if(seen[i])return seen[i]===2;
    let n=1, left=x, right=x, top=y, bottom=y;
    seen[i]=1; cells[0]=i;
    for(let k=0;k<n;k++){
      const c=cells[k], u=c%N, v=(c/N)|0;
      left=Math.min(left,u); right=Math.max(right,u); top=Math.max(top,v); bottom=Math.min(bottom,v);
      if(!u||!v||u===N-1||v===N-1)continue;
      for(const off of OFF){
        const h=c+off, p=4*(NN+h);
        if(!seen[h]&&px[p]<=1&&px[p+1]>=130){seen[h]=1;cells[n++]=h;}
      }
    }
    const wx=KMU/(CORE*nc)*Math.max(.03,Math.sin(Math.PI*(row*CORE-PAD+(top+bottom+1)/2)/(CORE*rows(level))));
    if(Math.hypot((right-left)*wx,(top-bottom)*km)<15)return false;
    for(let k=0;k<n;k++)seen[cells[k]]=2;
    return true;
  }
  for(const a of lines){
    const {line,hw}=a, wx=KMU/(CORE*nc)*Math.max(.03,Math.sin(Math.PI*line[1]/1024));
    const x0=((line[0]+2048)%2048)*sx-col*CORE+PAD-.5, y0=(1024-line[1])*sy-row*CORE+PAD-.5;
    const j=Math.min(12,line.length-2), tx=(line[j]-line[0])*sx*wx, ty=(line[1]-line[j+1])*sy*km;
    const bias=hw>.3 ? .65/Math.max(.01,Math.hypot(tx,ty)) : 0, radius=level===4?18:3;
    let best=Infinity, dx=0, dy=0;
    for(let y=Math.max(1,PAD-row*CORE,Math.ceil(y0-radius/km));y<=Math.min(N-2,CORE*(rows(level)-row)+PAD-1,y0+radius/km);y++)   // no bed beyond a pole
      for(let x=Math.max(1,Math.ceil(x0-radius/wx));x<=Math.min(N-2,x0+radius/wx);x++){
        const i=y*N+x, b=4*(NN+i);
        if(px[b]>1||px[b+1]<130)continue;
        const ex=(x-x0)*wx, ey=(y-y0)*km, d=Math.hypot(ex,ey), flow=px[b+1]*6.5/255;
        const cost=d+bias*(ex*tx+ey*ty)+radius*Math.max(0,(hw>.3?5.25:4.8)-flow);
        if(d<=radius&&cost<best&&through(x,y)){best=cost;dx=(x-x0)/sx;dy=(y0-y)/sy;}
      }
    a.owner=null;
    if(!isFinite(best)){joins.set(a.id,level===4?null:a);continue;}
    // Keep the final shore point fixed (3.57).
    const len=Math.min(1.5*radius,Math.hypot((line[line.length-2]-line[0])*sx*wx,(line[line.length-1]-line[1])*sy*km));
    for(let k=line.length-2;k>=0;k-=2){
      const f=Math.min(1,Math.hypot((line[k]-line[0])*sx*wx,(line[k+1]-line[1])*sy*km)/Math.max(.01,len)), w=1-f*f*(3-2*f);
      line[k]+=w*dx; line[k+1]+=w*dy;
    }
    // The narrowest arms first show at level six. Follow the last
    // bend of the bed in the finer parent before drawing them (3.57).
    if(level===4&&hw<cellKm(5)){
      const r=Math.floor((1-line[1]/1024)*rows(5)), c=Math.floor(((line[0]+2048)%2048)/2048*cols(5,r));
      a.owner={L:5,r,c,id:[5,r,c].join('_')};
    }
    joins.set(a.id,a);
  }
  return joins;
}
/* Measure the same segments on both sides of every tile edge. Only the
   picture's spare alpha changes, after saving the parent drainage (3.57). */
function drawArms(q,px){
  const {level,row,col}=q, nc=cols(level,row), sx=CORE*nc/2048, sy=CORE*rows(level)/1024, km=cellKm(level);
  for(const {line,hw,x,owner} of q.lines){
    if(owner)continue;
    const wrap=2048*Math.round(((col+.5)/nc)-x/2048), m=hw+1.6;
    const X=i=>(line[i]+wrap)*sx-col*CORE+PAD-.5, Y=i=>(1024-line[i+1])*sy-row*CORE+PAD-.5;
    let a=X(0), b=Y(0);
    for(let j=2;j<line.length;j+=2){
      const wx=KMU/(CORE*nc)*Math.max(.03,Math.sin(Math.PI*(line[j-1]+line[j+1])/2048));
      const f=X(j), g=Y(j), dx=(f-a)*wx, dy=(g-b)*km, l=Math.max(1e-9,dx*dx+dy*dy);
      const left=Math.max(0,Math.ceil(Math.min(a,f)-m/wx)), right=Math.min(N-1,Math.floor(Math.max(a,f)+m/wx));
      const bottom=Math.max(0,Math.ceil(Math.min(b,g)-m/km)), top=Math.min(N-1,Math.floor(Math.max(b,g)+m/km));
      for(let y=bottom;y<=top;y++)for(let x=left;x<=right;x++){
        const ex=(x-a)*wx, ey=(y-b)*km, k=Math.max(0,Math.min(1,(ex*dx+ey*dy)/l));
        const i=4*(NN+y*N+x)+3, d=Math.sqrt((ex-k*dx)**2+(ey-k*dy)**2);
        px[i]=Math.min(px[i],Math.round(128+80*(d-hw)));
      }
      a=f;b=g;
    }
  }
}
/* The worker: one tile a message, its parent's ground with it. The finest tiles have no children, so their ground stays here. */
if(typeof WorkerGlobalScope!=='undefined'&&root instanceof WorkerGlobalScope){
  root.onmessage=e=>{ if(e.data.probe){ const t=performance.now(); let x=0.5; for(let i=0;i<4e7;i++)x=x*0.9999+1.0/(1.0+x); root.postMessage({probe:x||1,ms:performance.now()-t}); return; }
    const q=e.data, t0=performance.now(), b=q.slab, w=!q.gpu&&wasm(), top=q.level===LEVELS, inp=new Float32Array(b,SLAB.inp,NN*4), out=new Uint8Array(b,SLAB.px,NN*12);
    if(w){ const m=w.memory.buffer, F=(p,n)=>new Float32Array(m,p,n);
      unpack(inp,F(w.inp(),NN*8)); if(q.par)readPar(slabPar(b,SLAB.par),{d:F(w.pard(),NN),A:F(w.parA(),NN),rec:new Int32Array(m,w.parRec(),NN)});
      w.carve(q.level,q.row,q.col,q.par?1:0);
      out.set(new Uint8Array(w.memory.buffer,w.px(),NN*12)); if(q.par&&lowLand(new Float32Array(w.memory.buffer,w.z(),NN))){ readPar(slabPar(b,SLAB.par),{d:armD,A:armA,rec:armR}); arms(out,armA,armR,q.level,q.row,q.col); } if(!top){ const n=w.memory.buffer; keepPar({d:new Float32Array(n,w.d(),NN),A:new Float32Array(n,w.A(),NN),rec:new Int32Array(n,w.rec(),NN)},slabPar(b,SLAB.par)); } }
    else if(!q.gpu){ const c=carve(q.level,q.row,q.col,unpack(inp),q.par?readPar(slabPar(b,SLAB.par)):null); out.set(pack(c)); if(q.par&&lowLand(c.z)){ readPar(slabPar(b,SLAB.par),{d:armD,A:armA,rec:armR}); arms(out,armA,armR,q.level,q.row,q.col); } if(!top)keepPar({d:c.d,A:c.A,rec:c.rec},slabPar(b,SLAB.par)); }
    let joins;
    if(q.lines){
      if(q.level>4)drawArms(q,out);
      const forks=q.lines.filter(a=>a.owner);
      if(forks.length)joins=joinArms(q,out,forks);
    }
    root.postMessage({id:q.id,joins,ms:(q.ms||0)+performance.now()-t0,slab:b,par:!top},[b]); };
}
const api={SLAB,arms,pack,fast,unpack,keepPar,readPar,reliefOf,CORE,PAD,N,ROWS,LEVELS,cols,rows,cellKm,tileWin,parentOf,carve,P};
root.TectonicCarve=api;
if(typeof module!=='undefined'&&module.exports)module.exports=api;
})(typeof self!=='undefined'?self:globalThis);
