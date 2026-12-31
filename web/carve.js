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
         up:[0.035,0.065,0.090,0.080], creep:[0.24,0.10,0.08,0.08], un:[2,3,3,3], kn:[1.5,1.5,1.5,1.5], wander:[2.5,1.5,0.5,0], bend:[0,3,8,8]};
/* The relief a 5 km stretch of ground has, metres, from what a 10 km map shows
   there: its height over the water and how much heights spread within 12 km.
   Fitted to 10,000 places in the same six ranges (correlation 0.84). Near a
   coast and on a plain it falls to nearly nothing, so narrow land keeps its
   plains and its hills stay hills. */
const reliefOf=(h,sd)=>{ const T=0.64*Math.pow(h+20,0.485)*Math.pow(sd+8,0.606); return T*T/(T+60)/Math.sqrt(1+T*T/1.0e6); };
/* inp: 8 floats a cell in two planes, from carveInputs(): height over the
   water, hardness, rain, lake depth | km to a mapped river, its size, the
   shader's own guess at the relief (unused since 3.35), noise. par: {out of the parent, level, row, col}.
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
  const ns=F(), un=F(); let wX=null, wY=null;
  { const r=Math.max(1,Math.round(8.2/km)); blur(z,r,t1,lo); blur(A,r,t1,ltz);
    for(let i=0;i<NN;i++){ lr[i]=reliefOf(z[i],Math.sqrt(Math.max(ltz[i]-lo[i]*lo[i],0))); un[i]=inp[half+i*4+3]; }
    blur(un,par?6:4,t1,ltz); for(let i=0;i<NN;i++)ns[i]=un[i]-ltz[i];
    for(let y=0;y<N;y++)for(let x=0;x<N;x++){ const i=y*N+x, j=Math.max(0,y-7)*N+Math.min(N-1,x+11);
      K[i]*=Math.exp(5*o.kn[L]*ns[j]); un[i]=Math.max(0,1+5*o.un[L]*ns[i]); }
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
    if(corr)for(let q=n-1;q>=0;q--){ const i=order[q], r=rec[i]; if(r!==i&&corr[i]&&corr[r]&&!hold[r]&&!fix[r]&&z[r]>z[i])z[r]=z[i]; }   // the river has sawn through its humps
    for(let q=0;q<n;q++){ const i=order[q], r=rec[i]; if(r===i||hold[i])continue;
      const f=K[i]*Math.sqrt(A[i])*4.886/(dst[i]*km), zn=(z[i]+f*z[r])/(1+f); if(zn<z[i])z[i]=zn; }
    const c=o.creep[L]; t1.set(z);
    for(let y=1;y<N-1;y++)for(let x=1;x<N-1;x++){ const i=y*N+x; if(fix[i]||hold[i])continue; z[i]=t1[i]+c*(0.25*(t1[i-1]+t1[i+1]+t1[i-N]+t1[i+N])-t1[i]); }
  }
  n=flow(); gather();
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
const WASM=/*WASM*/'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AAIAAAACAAAAAgAAAP2uASEPIA5BfmoiDg0ACyARIBEgEP0NCAkKCwwNDg8AAQIDBAUGB/3wAf0hACENIAEhDgsgDSAMIA5BACAOQQBKG0ECdGoqAgC7oCENCyAMQQRqIRJBACEOIAohEwNAIBMgCSANtpQ4AgAgDSASIAEgDmoiFEG+AiAUQb4CSBtBAnRqKgIAu6AgDCAEIA5qIhRBACAUQQBKG0ECdGoqAgC7oSENIBNBBGohEyAOQQFqIg5BwAJHDQALIApBgApqIQogC0EBaiILQcACRw0ACyADIBX9CwTwCSADIBX9CwTgCSADIBX9CwTQCSADIBX9CwTACSADIBX9CwSwCSADIBX9CwSgCSADIBX9CwSQCSADIBX9CwSACSADIBX9CwTwCCADIBX9CwTgCCADIBX9CwTQCCADIBX9CwTACCADIBX9CwSwCCADIBX9CwSgCCADIBX9CwSQCCADIBX9CwSACCADIBX9CwTwByADIBX9CwTgByADIBX9CwTQByADIBX9CwTAByADIBX9CwSwByADIBX9CwSgByADIBX9CwSQByADIBX9CwSAByADIBX9CwTwBiADIBX9CwTgBiADIBX9CwTQBiADIBX9CwTABiADIBX9CwSwBiADIBX9CwSgBiADIBX9CwSQBiADIBX9CwSABiADIBX9CwTwBSADIBX9CwTgBSADIBX9CwTQBSADIBX9CwTABSADIBX9CwSwBSADIBX9CwSgBSADIBX9CwSQBSADIBX9CwSABSADIBX9CwTwBCADIBX9CwTgBCADIBX9CwTQBCADIBX9CwTABCADIBX9CwSwBCADIBX9CwSgBCADIBX9CwSQBCADIBX9CwSABCADIBX9CwTwAyADIBX9CwTgAyADIBX9CwTQAyADIBX9CwTAAyADIBX9CwSwAyADIBX9CwSgAyADIBX9CwSQAyADIBX9CwSAAyADIBX9CwTwAiADIBX9CwTgAiADIBX9CwTQAiADIBX9CwTAAiADIBX9CwSwAiADIBX9CwSgAiADIBX9CwSQAiADIBX9CwSAAiADIBX9CwTwASADIBX9CwTgASADIBX9CwTQASADIBX9CwTAASADIBX9CwSwASADIBX9CwSgASADIBX9CwSQASADIBX9CwSAASADIBX9CwRwIAMgFf0LBGAgAyAV/QsEUCADIBX9CwRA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'/*WASM*/;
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
    a=q[i+1]; k=Math.floor(a/1024); o[h+i+2]=k*(8191/16383); o[h+i+3]=(a-k*1024)*(2.2/1023)-1.1;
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
