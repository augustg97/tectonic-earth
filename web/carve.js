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

   The same file is the worker, the page's lattice arithmetic, and a module for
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
/* The worker: one tile a message, its parent's ground with it. */
if(typeof WorkerGlobalScope!=='undefined'&&root instanceof WorkerGlobalScope){
  root.onmessage=e=>{ const q=e.data, o=carve(q.level,q.row,q.col,q.inp,q.par,q.opt), px=pack(o);
    root.postMessage({id:q.id,px,d:o.d,A:o.A,rec:o.rec},[px.buffer,o.d.buffer,o.A.buffer,o.rec.buffer]); };
}
const api={pack,reliefOf,CORE,PAD,N,ROWS,LEVELS,cols,rows,cellKm,tileWin,parentOf,carve,P};
root.TectonicCarve=api;
if(typeof module!=='undefined'&&module.exports)module.exports=api;
})(typeof self!=='undefined'?self:globalThis);
