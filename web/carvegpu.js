/* CARVED GROUND ON THE GRAPHICS CARD (3.49, README 5.46). Some browsers have no compiler (README 7.135): a tile that web/carve.js cuts in a tenth
   of a second takes ten there, and the planet stayed without its valleys. This is the same carving for WebGPU, which needs no compiler.
   carve.js says what each step is for and build/carve.c is the fast copy of it; this one follows them step by step. Where they walk the
   land cell after cell from the outlets up, the card takes all cells at once:
   - the flood settles in blocks of 16 x 16 cells that pass their rim on to each other, in whole numbers of 2^-18 m, since the steps that
     keep a lake's water moving are smaller than a float can tell apart on a mountain;
   - what adds up or is handed on along a stream goes in leaps, each twice as long as the last (pointer doubling), thirteen for 8192 cells;
   - the nearest stream is found by jump flooding.
   The same tile always comes out the same. It differs from the others' in the last bits and on level ground (build/carvegpu_test.js). */
(function(root){
'use strict';
const C=root.TectonicCarve||(typeof require!=='undefined'&&require('./carve.js')), N=C.N, NN=N*N, CORE=C.CORE, PAD=C.PAD, ROWS=C.ROWS, RIV=1500;
const Fs='zt z run A lr K t1 lo ltz zs pz ns un wX wY gf kd wd sq rd rs pd pA rz dst spine a0 b0 c0 a1 b1 c1 wt'.split(' '), Xs='fz hi lw zm kn rim'.split(' '), Us='fix hold rec p0 p1 prec s0 s1'.split(' ');
const defs=(a,n)=>a.map((k,i)=>'const '+n+k+'='+(i*NN)+'u;').join('');
const LEAPS=13, FLOOD=40, MORE=10, GATE=Xs.length*NN;      // forty passes of the flood, then up to ten times eight more while any cell still changes
const WGSL=`
const N=${N}; const NU=${N}u; const NN=${NN}u; const NONE=0xffffffffu; const INF=0xffffffffu; const RIV=${RIV}.0; const FX=262144.0;
${defs(Fs,'f_')} ${defs(Xs,'x_')} ${defs(Us,'u_')}
struct T{ km:f32, K:f32, noise:f32, lift:f32, up:f32, creep:f32, un:f32, kn:f32, wander:f32, bend:f32, fk:f32, fu:f32, sk:f32, fill:f32, plain:f32, ter:f32, px:i32, py:i32, par:u32, nfix:u32, wx:array<vec4f,${N/4}> };
struct D{ a:u32, b:u32, r:i32, s:u32 };
@group(0) @binding(0) var<storage,read_write> F:array<f32>;
@group(0) @binding(1) var<storage,read_write> X:array<atomic<u32>>;
@group(0) @binding(2) var<storage,read_write> U:array<u32>;
@group(0) @binding(3) var<storage,read> tie:array<u32>;
@group(0) @binding(4) var<uniform> t:T;
@group(0) @binding(5) var<storage,read> I:array<u32>;
@group(0) @binding(6) var<storage,read_write> O:array<u32>;
@group(1) @binding(0) var<uniform> d:D;
fn wx(y:u32)->f32{ return t.wx[y/4u][y%4u]; }
fn ease(a:f32,b:f32,v:f32)->f32{ return smoothstep(a,b,v); }
fn relief(h:f32,sd:f32)->f32{ let q=0.64*pow(h+20.0,0.485)*pow(sd+8.0,0.606); return q*q/(q+60.0)/sqrt(1.0+q*q/1.0e6); }
fn carries(s:f32)->f32{ return 3200.0*pow(7.0,max(s,0.0)); }
fn toF(z:f32)->u32{ return u32(clamp(z+820.0,0.0,15000.0)*FX); }
fn ofF(v:u32)->f32{ return f32(v>>18u)+f32(v&262143u)/FX-820.0; }
fn off(q:u32)->vec2i{ let k=i32(select(q,q+1u,q>3u)); return vec2i(k%3-1,k/3-1); }
fn log10_(v:f32)->f32{ return log(v)*0.4342944819; }
fn ix(x:i32,y:i32)->u32{ return u32(clamp(y,0,N-1)*N+clamp(x,0,N-1)); }
fn sg(v:f32,m:f32)->u32{ let q=sqrt(min(abs(v)/m,1.0)); return u32(floor(128.0+127.5*select(q,-q,v<0.0))); }
fn rnd8(v:f32)->u32{ return u32(clamp(floor(v+0.5),0.0,255.0)); }

// ---- the inputs (unpack() and readPar() of carve.js)
@compute @workgroup_size(256) fn start(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let y=i/NU;
  var a=bitcast<f32>(I[i*4u]); var k=floor(a/32.0); let zi=k/32.0; let hard=(a-k*32.0)/31.0;
  a=bitcast<f32>(I[i*4u+1u]); k=floor(a/1024.0); let bits=u32(k); let nz=(a-k*1024.0)*(2.2/1023.0)-1.1;
  a=bitcast<f32>(I[i*4u+2u]); k=floor(a/1024.0); F[f_rd+i]=k*(256.0/16383.0)-128.0; F[f_rs+i]=(a-k*1024.0)*(3.0/1023.0);
  a=bitcast<f32>(I[i*4u+3u]); k=floor(a/4096.0); let w=k/4095.0; let lake=w*w*2600.0; let rain=max((a-k*4096.0)*(2.0/4095.0),0.0);
  let zp=max(zi,0.0); F[f_zt+i]=zi; F[f_z+i]=zp; F[f_A+i]=zp*zp; U[u_fix+i]=select(0u,1u,zi<=0.0); U[u_hold+i]=select(0u,1u,zi>0.0&&lake>7.0);
  let rw=0.05+1.6*rain; F[f_run+i]=t.km*t.km*wx(y)*rw; F[f_K+i]=t.K*(1.35-0.7*hard)*sqrt(max(rw,0.34+0.75*rw)/rw);
  var gr=f32(bits>>8u)/31.5-1.0; if(abs(gr)<0.02){gr=0.0;} F[f_gf+i]=gr; F[f_kd+i]=f32((bits>>4u)&15u)/15.0; F[f_wd+i]=f32(bits&15u)/15.0; F[f_sq+i]=abs(gr);
  F[f_spine+i]=hard; F[f_zs+i]=nz; atomicStore(&X[x_kn+i],0u); atomicStore(&X[x_rim+i],0u); atomicStore(&X[x_hi+i],0u); atomicStore(&X[x_lw+i],0u);
  let P=NN*4u; if(t.par>0u){ let h=(I[P+i/2u]>>((i&1u)*16u))&65535u; F[f_pd+i]=f32((i32(h)<<16u)>>16u)*0.25; let q=(I[P+NN/2u+i/2u]>>((i&1u)*16u))&65535u; F[f_pA+i]=exp2(f32(q)/2048.0)-1.0;
    let r=(I[P+NN+i/4u]>>((i&3u)*8u))&255u; if(r<8u){let o=off(r); U[u_prec+i]=u32(i32(i)+o.y*N+o.x);}else{U[u_prec+i]=i;} }
}
@compute @workgroup_size(256) fn bh(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let b=i/NU*NU; let x=i32(i%NU); var s=0.0; for(var k=-d.r;k<=d.r;k++){ s+=F[d.a+b+u32(clamp(x+k,0,N-1))]; } F[d.b+i]=s/f32(2*d.r+1); }
@compute @workgroup_size(256) fn bv(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i%NU; let y=i32(i/NU); var s=0.0; for(var k=-d.r;k<=d.r;k++){ s+=F[d.a+u32(clamp(y+k,0,N-1))*NU+x]; } F[d.b+i]=s/f32(2*d.r+1); }
@compute @workgroup_size(256) fn relf(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;}
  let wide=max(1.0,8.2/t.km/16.0); let z=F[f_z+i]; let lo=F[f_lo+i]; let wd=F[f_wd+i];
  let sd=wide*sqrt(max(F[f_ltz+i]-lo*lo,0.0)); let dl=wd*(1.0-ease(15.0,60.0,sd)); let w=(1.0-wd)*ease(4.0,30.0,z); let fl=0.18+0.82*ease(6.0,26.0,sd);
  let zc=select(z,z-0.8*(1.0-ease(90.0,220.0,sd))*(z-1500.0),z>1500.0);
  var lr=(relief(zc,sd)*(1.0-0.75*dl)+w*(30.0*ease(0.45,0.80,F[f_spine+i])+170.0*F[f_un+i]*ease(20.0,150.0,z)))*fl; F[f_K+i]*=(0.1+0.9*fl)*(1.0-0.85*dl);
  lr*=1.0-0.65*F[f_kd+i]; F[f_lr+i]=lr; F[f_gf+i]*=1.0-0.45*ease(450.0,900.0,lr); F[f_un+i]=F[f_zs+i]; }
@compute @workgroup_size(256) fn noise(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_ns+i]=F[f_un+i]-F[f_ltz+i]; }
@compute @workgroup_size(256) fn rock(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i32(i%NU); let y=i32(i/NU); let gf=F[f_gf+i]; let q=1.0-0.6*abs(gf);
  F[f_K+i]*=exp(5.0*t.kn*F[f_ns+ix(x+11,y-7)]*q-t.fk*gf); F[f_un+i]=max(0.0,1.0+5.0*t.un*F[f_ns+i]*q+t.fu*gf);
  if(t.par>0u){ F[f_wX+i]=t.bend*F[f_ltz+i]; F[f_wY+i]=t.bend*F[f_ltz+ix(x+17,y-19)]; } }
@compute @workgroup_size(256) fn land(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i32(i%NU); let y=i32(i/NU); let zt=F[f_zt+i]; var pz=0.0;
  if(t.par>0u){ let gy=clamp(f32(t.py)+(f32(y)+0.5)*0.5-0.5+F[f_wY+i],0.0,f32(N)-1.001); let gx=clamp(f32(t.px)+(f32(x)+0.5)*0.5-0.5+F[f_wX+i],0.0,f32(N)-1.001); let y0=u32(gy); let x0=u32(gx); let b=f_pd+y0*NU+x0; let fy=gy-f32(y0); let fx=gx-f32(x0);
    pz=mix(mix(F[b],F[b+1u],fx),mix(F[b+NU],F[b+NU+1u],fx),fy); }
  let rim=x==0||y==0||x==N-1||y==N-1;
  if(U[u_fix+i]!=0u||U[u_hold+i]!=0u){ F[f_z+i]=zt; }
  else{ var z=max(F[f_zs+i]+pz+F[f_ns+i]*F[f_lr+i]*t.noise,min(zt,0.5)); let rd=F[f_rd+i]; let rs=F[f_rs+i];
    if(t.par==0u&&rd<26.0){ let q=1.0-rd/26.0; let h=max(0.0,1.0-rd/8.0); z-=min((14.0+16.0*rs)*q*q+(16.0+18.0*rs)*h,0.7*zt); } F[f_z+i]=z; }
  if(t.par==0u&&rd_(i)<0.75*t.km&&U[u_fix+i]!=1u){ atomicStore(&X[x_kn+i],bitcast<u32>(carries(F[f_rs+i]))); }
  if(rim&&U[u_fix+i]==0u){ U[u_fix+i]=2u; } }
fn rd_(i:u32)->f32{ return F[f_rd+i]; }
fn water(i:u32,v:f32){ let h=floor(v/4096.0); let l=u32((v-h*4096.0)*1048576.0); let o=atomicAdd(&X[x_lw+i],l); atomicAdd(&X[x_hi+i],u32(h)+select(0u,1u,o+l<o)); }
// the parent's rivers, and the water that comes in over its rim
@compute @workgroup_size(256) fn rivers(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let M=N/2; let x=i32(i%NU); let y=i32(i/NU); let r=U[u_prec+i]; let pA=F[f_pA+i]; if(r==i){return;} let rx=i32(r%NU); let ry=i32(r/NU);
  if(pA>=2.0*RIV&&y>=t.py-1&&y<t.py+M+1&&x>=t.px-1&&x<t.px+M+1){
    let a=vec2f(f32(x-t.px),f32(y-t.py))*2.0+0.5; let b=vec2f(f32(rx-t.px),f32(ry-t.py))*2.0+0.5;
    for(var k=0;k<=4;k++){ let p=a+(b-a)*f32(k)/4.0; let j=ix(i32(floor(p.x+0.5)),i32(floor(p.y+0.5))); let q=vec2i(floor(p-2.0*vec2f(F[f_wX+j],F[f_wY+j])+0.5)); if(q.x>=0&&q.y>=0&&q.x<N&&q.y<N){ atomicMax(&X[x_kn+u32(q.y*N+q.x)],bitcast<u32>(pA)); } } }
  let inY=y>=t.py&&y<t.py+M; let inX=x>=t.px&&x<t.px+M; let ring=((y==t.py-1||y==t.py+M)&&inX)||((x==t.px-1||x==t.px+M)&&inY);
  if(ring&&rx>=t.px&&rx<t.px+M&&ry>=t.py&&ry<t.py+M&&pA>=4.0*t.km*t.km){ let c=vec2i(rx-t.px,ry-t.py)*2; var bz=1e9; var b=0u;
    for(var k=0;k<4;k++){ let j=u32(clamp(c.y+k/2,1,N-2)*N+clamp(c.x+k%2,1,N-2)); if(F[f_z+j]<bz){bz=F[f_z+j];b=j;} } water(b,pA);
    if(pA>=2.0*RIV){ for(var v=-4;v<=4;v++){ for(var u=-4;u<=4;u++){ let p=c+vec2i(u,v); if(u*u+v*v>20||p.x<0||p.y<0||p.x>=N||p.y>=N||!(p.x==0||p.y==0||p.x==N-1||p.y==N-1)){continue;} atomicStore(&X[x_rim+u32(p.y*N+p.x)],1u); } } } } }
@compute @workgroup_size(256) fn feed(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;}
  if(atomicLoad(&X[x_rim+i])==1u&&U[u_fix+i]!=1u){U[u_fix+i]=3u;} F[f_run+i]+=f32(atomicLoad(&X[x_hi+i]))*4096.0+f32(atomicLoad(&X[x_lw+i]))/1048576.0; }
// level 1: where mapped rivers come in over the rim was worked out by the page (ends() below), after I's ground: cell, or cell + 2^20 with water
@compute @workgroup_size(1) fn mouths(){ for(var k=0u;k<t.nfix;k++){ let v=I[NN*4u+k]; let i=v&1048575u; if(v>=2097152u){ F[f_run+i]+=carries(F[f_rs+i]); } else { U[u_fix+i]=3u; } } }

// ---- where the water goes
@compute @workgroup_size(256) fn lay(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let fx=U[u_fix+i]; let wan=select(t.wander*F[f_ns+i]*(60.0+0.5*F[f_lr+i]),0.0,fx!=0u||U[u_hold+i]!=0u); let z=F[f_z+i]+wan; F[f_rz+i]=z;
  let zc=z-select(0.0,400.0,atomicLoad(&X[x_kn+i])>0u); U[u_p1+i]=toF(zc); atomicStore(&X[x_fz+i],select(INF,toF(zc),fx==1u||fx==2u)); }
var<workgroup> W:array<array<u32,324>,2>; var<workgroup> go:atomic<u32>;
@compute @workgroup_size(16,16) fn flood(@builtin(workgroup_id) w:vec3u,@builtin(local_invocation_id) l:vec3u){
  let o=vec2i(w.xy)*16-d.r; let c=vec2i(l.xy); let p=o+c; let me=u32((c.y+1)*18+c.x+1); let inb=p.x>=0&&p.y>=0&&p.x<N&&p.y<N; let i=u32(p.y*N+p.x);
  let was=select(INF,atomicLoad(&X[x_fz+select(0u,i,inb)]),inb); W[0][me]=was; W[1][me]=was;
  if(c.x==0||c.y==0||c.x==15||c.y==15){ for(var v=-1;v<=1;v++){ for(var u=-1;u<=1;u++){ let q=c+vec2i(u,v); if(q.x>=0&&q.y>=0&&q.x<16&&q.y<16){continue;} if(any(clamp(q,vec2i(0),vec2i(15))!=c)){continue;} let s=o+q; var h=INF; if(s.x>=0&&s.y>=0&&s.x<N&&s.y<N){ h=atomicLoad(&X[x_fz+u32(s.y*N+s.x)]); } let k=u32((q.y+1)*18+q.x+1); W[0][k]=h; W[1][k]=h; } } }
  var free=false; var zi=0u; var ti=0u; if(inb){ free=U[u_fix+i]==0u; zi=U[u_p1+i]; ti=tie[i]; }
  var now=was; var k=0u;
  for(var it=0u;it<18u;it++){
    workgroupBarrier();
    if(free){ var m=INF; for(var q=0u;q<8u;q++){ let e=off(q); m=min(m,W[k][u32(i32(me)+e.y*18+e.x)]); } if(m<INF-ti){ now=min(now,max(zi,m+ti)); } }
    k=1u-k; W[k][me]=now;
    if(it==0u){ if(now!=was){atomicStore(&go,1u);} workgroupBarrier(); let any=workgroupUniformLoad(&go); if(any==0u){return;} }
  }
  if(now!=was){ atomicStore(&X[x_fz+i],now); atomicStore(&X[${GATE}u],1u); } }
fn scat8(i:u32)->array<f32,8>{ var h=(i+1u)*2654435761u; var o:array<f32,8>; for(var q=0u;q<8u;q++){ h=(h^(h>>13u))*1597334677u+q; o[q]=0.66+0.68*f32((h>>8u)&1023u)/1023.0; } return o; }
@compute @workgroup_size(256) fn way(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_dst+i]=1.0; U[u_rec+i]=i; U[u_p0+i]=NONE; let w=wx(i/NU);
  if(U[u_fix+i]==0u){ let me=atomicLoad(&X[x_fz+i]); if(me!=INF){ let dl=sqrt(1.0+w*w); var sc=scat8(i); var best=0.0; var b=NONE;
    for(var q=0u;q<8u;q++){ let e=off(q); let j=u32(i32(i)+e.y*N+e.x); let h=atomicLoad(&X[x_fz+j]); if(h>=me){continue;} let len=select(select(dl,1.0,e.x==0),w,e.y==0); let s=f32(me-h)/FX/len*sc[q]; if(s>best){best=s;b=q;} }
    if(b!=NONE){ let e=off(b); let j=u32(i32(i)+e.y*N+e.x); U[u_rec+i]=j; U[u_p0+i]=j; F[f_dst+i]=select(select(dl,1.0,e.x==0),w,e.y==0); } } }
  let v=F[f_run+i]; let h=floor(v/4096.0); atomicStore(&X[x_hi+i],u32(h)); atomicStore(&X[x_lw+i],u32((v-h*4096.0)*1048576.0)); }
// the flood goes on only while something changed since the last look
@group(2) @binding(0) var<storage,read_write> go_on:array<u32,6>;
@compute @workgroup_size(1) fn gate(){ let c=atomicExchange(&X[${GATE}u],0u); go_on[0]=select(0u,20u,c!=0u); go_on[1]=20u; go_on[2]=1u; go_on[3]=select(0u,21u,c!=0u); go_on[4]=21u; go_on[5]=1u; }
// every cell hands what it has gathered to the one 2^k steps down; d.a, d.b say which of the two lists of pointers is read and which written
@compute @workgroup_size(256) fn snap(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_A+i]=f32(atomicLoad(&X[x_hi+i]))*4096.0+f32(atomicLoad(&X[x_lw+i]))/1048576.0; }
@compute @workgroup_size(256) fn leapA(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let p=U[d.a+i]; if(p==NONE){U[d.b+i]=NONE;return;} water(p,F[f_A+i]); U[d.b+i]=U[d.a+p]; }
fn kn(i:u32)->f32{ return bitcast<f32>(atomicLoad(&X[x_kn+i])); }
@compute @workgroup_size(256) fn spine(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_spine+i]=0.0; let x=i%NU; let y=i/NU; let r=U[u_rec+i]; let k=kn(i); let a=F[f_A+i]; if(!(k>a)||x<1u||y<1u||x>NU-2u||y>NU-2u||r==i){return;}
  for(var q=0u;q<8u;q++){ let e=off(q); let j=u32(i32(i)+e.y*N+e.x); if(j==r||j==U[u_rec+r]||atomicLoad(&X[x_kn+j])==0u){continue;} if(F[f_A+j]>a&&U[u_rec+j]!=i){return;} } F[f_spine+i]=k; }
@compute @workgroup_size(256) fn lift(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_A+i]=max(F[f_A+i],F[f_spine+i]); }
@compute @workgroup_size(256) fn rise(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let cor=atomicLoad(&X[x_kn+i])>0u; let r=U[u_rec+i];
  if(U[u_fix+i]==0u&&U[u_hold+i]==0u){ var z=F[f_z+i]; let u=t.lift*(F[f_ltz+i]-F[f_lo+i])+t.up*F[f_lr+i]*F[f_un+i]; z+=max(u,-20.0); let fz=atomicLoad(&X[x_fz+i]); let f=ofF(fz)-F[f_rz+i]; if(f>0.0&&!cor&&fz!=INF){ z+=0.6*f; } F[f_z+i]=z; }
  atomicStore(&X[x_zm+i],toF(F[f_z+i])); U[u_p0+i]=select(NONE,r,r!=i&&cor&&atomicLoad(&X[x_kn+r])>0u&&U[u_hold+r]==0u&&U[u_fix+r]==0u); }
@compute @workgroup_size(256) fn leapMin(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let p=U[d.a+i]; if(p==NONE){U[d.b+i]=NONE;return;} atomicMin(&X[x_zm+p],atomicLoad(&X[x_zm+i])); U[d.b+i]=U[d.a+p]; }
// the cut: z = min(c, a z' + b) with z' the height below, and two such steps are one of the same kind
@compute @workgroup_size(256) fn cutA(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let m=atomicLoad(&X[x_zm+i]); var z=F[f_z+i]; if(m<toF(z)){ z=ofF(m); } let r=U[u_rec+i];
  var f=F[f_K+i]*sqrt(F[f_A+i])*4.886/(F[f_dst+i]*t.km); let a=F[f_kd+i]*t.sk; if(a>=0.02){ let q=fract(z/170.0); f*=exp(a*select(0.45,-1.0,q<0.30)); }
  let still=r==i||U[u_hold+i]!=0u; F[f_c0+i]=z; F[f_a0+i]=select(f/(1.0+f),0.0,still); F[f_b0+i]=select(z/(1.0+f),z,still); U[u_p0+i]=r; }
@compute @workgroup_size(256) fn leapCut(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let p=U[d.a+i]; let e=d.r==1; 
  let A=select(f_a0,f_a1,e); let B=select(f_b0,f_b1,e); let Q=select(f_c0,f_c1,e); let A2=select(f_a1,f_a0,e); let B2=select(f_b1,f_b0,e); let Q2=select(f_c1,f_c0,e);
  let a=F[A+i]; let b=F[B+i]; let c=F[Q+i]; if(a==0.0||p==i){ F[A2+i]=a; F[B2+i]=b; F[Q2+i]=c; U[d.b+i]=p; return; }
  F[Q2+i]=min(c,a*F[Q+p]+b); F[A2+i]=a*F[A+p]; F[B2+i]=a*F[B+p]+b; U[d.b+i]=U[d.a+p]; }
@compute @workgroup_size(256) fn cutB(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let e=d.r==1; let a=F[select(f_a0,f_a1,e)+i]; let b=F[select(f_b0,f_b1,e)+i]; let c=F[select(f_c0,f_c1,e)+i]; let p=U[d.a+i]; F[f_t1+i]=min(c,a*F[select(f_c0,f_c1,e)+p]+b); }
@compute @workgroup_size(256) fn creep(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i%NU; let y=i/NU; let a=F[f_t1+i]; if(x<1u||y<1u||x>NU-2u||y>NU-2u||U[u_fix+i]!=0u||U[u_hold+i]!=0u){F[f_z+i]=a;return;} let b=f_t1+i; F[f_z+i]=a+t.creep*(0.25*(F[b-1u]+F[b+1u]+F[b-NU]+F[b+NU])-a); }

// ---- basins, plains, steps, and rivers that never climb
@compute @workgroup_size(256) fn sqz(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} F[f_pz+i]=F[f_z+i]*F[f_z+i]; }
@compute @workgroup_size(256) fn fill(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} if(U[u_fix+i]!=0u||U[u_hold+i]!=0u){return;} let lo=F[f_lo+i]; let b=lo-0.42*sqrt(max(F[f_sq+i]-lo*lo,0.0)); let z=F[f_z+i]; if(b>z){F[f_z+i]=z+t.fill*F[f_wd+i]*(b-z);} }
@compute @workgroup_size(256) fn endsAt(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} U[u_p0+i]=select(U[u_rec+i],i,F[f_A+i]>=RIV||U[u_fix+i]==1u); F[f_t1+i]=F[f_z+i]; }
@compute @workgroup_size(256) fn leapTo(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} U[d.b+i]=U[d.a+U[d.a+i]]; }
@compute @workgroup_size(256) fn plains(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let e=U[d.a+i]; let lo=F[f_t1+e]; var H=0.0; if(U[u_fix+e]==1u){H=2.0;}else if(F[f_A+e]>=RIV){H=4.0*pow(F[f_A+e]/RIV,0.36);} H*=t.plain; var z=F[f_z+i];
  let fr=U[u_fix+i]==0u&&U[u_hold+i]==0u&&F[f_A+i]<RIV;
  if(t.plain>0.0&&fr){ let h=z-lo; if(h>0.0&&h<1.6*H){ z=lo+select(0.12*H+(h-H)*(1.6-0.12)/0.6,0.12*h,h<H); } }
  let a=F[f_kd+i]*t.ter; if(t.plain>0.0&&a>=0.02&&fr&&z>=60.0){ let q=z/170.0; let f=floor(q); let v=170.0*(f+0.15*(q-f)+0.85*ease(0.55,0.92,q-f)); let y=z+a*(v-z); if(y>lo){z=y;}else{z=min(z,lo);} }
  F[f_z+i]=z; atomicStore(&X[x_zm+i],toF(z)); let r=U[u_rec+i]; U[u_p0+i]=select(NONE,r,r!=i&&F[f_A+i]>RIV&&U[u_hold+r]==0u&&U[u_fix+r]==0u); }
@compute @workgroup_size(256) fn done(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let m=atomicLoad(&X[x_zm+i]); var z=F[f_z+i]; if(m<toF(z)){z=ofF(m);} let zt=F[f_zt+i]; if(U[u_fix+i]!=1u&&z<0.5){z=min(0.5,max(zt,0.05));} F[f_z+i]=z;
  U[u_s0+i]=select(NONE,i,F[f_A+i]>=RIV&&U[u_fix+i]!=1u); F[f_wt+i]=select(log10_(1.0+F[f_A+i])/6.5,0.0,U[u_fix+i]==1u); }

// ---- the picture channels
fn dist2(i:u32,c:u32)->f32{ let w=wx(i/NU); let p=vec2f(f32(i%NU)*w,f32(i/NU)); let a=vec2f(f32(c%NU)*w,f32(c/NU)); let r=U[u_rec+c]; let e=vec2f(f32(r%NU)*w,f32(r/NU))-a; let l=dot(e,e); let s=select(0.0,clamp(dot(p-a,e)/l,0.0,1.0),l>0.0); let q=p-a-s*e; return dot(q,q); }
@compute @workgroup_size(256) fn jump(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i32(i%NU); let y=i32(i/NU); var c=U[d.a+i]; var b=1e9; if(c!=NONE){b=select(dist2(i,c),0.0,c==i);}
  for(var q=0u;q<8u;q++){ let e=off(q)*d.r; if(x+e.x<0||y+e.y<0||x+e.x>=N||y+e.y>=N){continue;} let o=U[d.a+u32((y+e.y)*N+x+e.x)]; if(o==NONE||o==c){continue;} let v=dist2(i,o); if(v<b){b=v;c=o;} } U[d.b+i]=c; }
@compute @workgroup_size(256) fn paint(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i%NU; let y=i/NU; let xl=select(i,i-1u,x>0u); let xr=select(i,i+1u,x<NU-1u); let yl=select(i,i-NU,y>0u); let yr=select(i,i+NU,y<NU-1u); let m=1000.0*t.km;
  let e=(F[f_z+xr]-F[f_z+xl])/(f32(xr-xl)*wx(y)*m); let n=(F[f_z+yr]-F[f_z+yl])/(f32((yr-yl)/NU)*m); let wet=U[u_fix+i]==1u||U[u_hold+i]==1u; let z=F[f_z+i];
  O[i]=select(sg(e,1.0)|(sg(n,1.0)<<8u)|(sg(z-F[f_zt+i],1500.0)<<16u),0x808080u,wet)|0xff000000u;
  let s=U[d.a+i]; var v=0xffu; var k=0.0; if(s==NONE){ O[NN+i]=rnd8(16.0/16.0*255.0)|0xffff0000u; } else { let dk=sqrt(select(dist2(i,s),0.0,s==i))*t.km; O[NN+i]=rnd8(dk/16.0*255.0)|(rnd8(log10_(1.0+F[f_A+s])/6.5*255.0)<<8u)|(rnd8(255.0*sqrt(min(max(z-F[f_z+s],0.0)/600.0,1.0)))<<16u)|0xff000000u; }
  O[2u*NN+i]=rnd8(255.0*max(F[f_wt+i],max(0.45*(F[f_wt+xl]+F[f_wt+xr]),0.45*(F[f_wt+yl]+F[f_wt+yr]))))|(select(sg(z-F[f_lo+i],500.0),128u,wet)<<8u)|(rnd8(255.0*sqrt(min(length(vec2f(e,n)),1.0)))<<16u)|0xff000000u; }
// ---- arms of the sea (3.54): arms() of carve.js. How far a place lies from the water that would stand over the parent's lesser streams
fn wxP(y:f32)->f32{ return wx(u32(clamp((y-f32(t.py))*2.0+0.5,0.0,f32(N-1)))); }
fn armT()->f32{ let k=2.0*t.km; return max(60.0,6.0*k*k); }
fn armD(i:u32,c:u32)->f32{ let w=wxP(f32(i/NU)); let a=vec2f(f32(c%NU)*w,f32(c/NU)); let p=vec2f(f32(i%NU)*w,f32(i/NU))-a; let r=U[u_prec+c]; let e=vec2f(f32(r%NU)*w,f32(r/NU))-a; let l=dot(e,e); let s=select(0.0,clamp(dot(p,e)/l,0.0,1.0),l>0.0); let q=p-s*e;
  let k=min(1.0,log10_(F[f_pA+c]/armT())/1.5); return length(q)*2.0*t.km-(0.35+1.75*k*k*(3.0-2.0*k)+0.5*k); }
@compute @workgroup_size(256) fn armSeed(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} U[u_s0+i]=select(NONE,i,F[f_pA+i]>=armT()&&U[u_prec+i]!=i); }
@compute @workgroup_size(256) fn armJump(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let x=i32(i%NU); let y=i32(i/NU); var c=U[d.a+i]; var b=1e9; if(c!=NONE){b=armD(i,c);}
  for(var q=0u;q<8u;q++){ let e=off(q)*d.r; if(x+e.x<0||y+e.y<0||x+e.x>=N||y+e.y>=N){continue;} let o=U[d.a+u32((y+e.y)*N+x+e.x)]; if(o==NONE||o==c){continue;} let v=armD(i,o); if(v<b){b=v;c=o;} } U[d.b+i]=c; }
fn armAt(x:i32,y:i32)->f32{ let i=ix(x,y); let c=U[d.a+i]; if(c==NONE){return 9.0;} return min(9.0,armD(i,c)); }
@compute @workgroup_size(256) fn armPaint(@builtin(global_invocation_id) g:vec3u){ let i=g.x; if(i>=NN){return;} let u=f32(t.px)+f32(i%NU)*0.5-0.25; let v=f32(t.py)+f32(i/NU)*0.5-0.25; let x=i32(floor(u)); let y=i32(floor(v)); let fx=u-f32(x); let fy=v-f32(y);
  let m=mix(mix(armAt(x,y),armAt(x+1,y),fx),mix(armAt(x,y+1),armAt(x+1,y+1),fx),fy); O[2u*NN+i]=(O[2u*NN+i]&0xffffffu)|(select(rnd8((m+4.0)*31.75),255u,m>=4.0)<<24u); }
fn kd(i:u32)->u32{ let v=select(F[f_z+i]-F[f_zt+i],0.0,U[u_fix+i]==1u); return u32(i32(clamp(floor(v*4.0+0.5),-32767.0,32767.0)))&65535u; }
fn kA(i:u32)->u32{ return u32(min(65535.0,floor(log2(1.0+max(0.0,F[f_A+i]))*2048.0+0.5))); }
fn kr(i:u32)->u32{ let r=i32(U[u_rec+i])-i32(i); if(r==0){return 8u;} let v=(r+N+1); let o=vec2i(v%N,v/N); let k=u32(o.y*3+o.x); return select(k,k-1u,k>4u); }
@compute @workgroup_size(256) fn keep(@builtin(global_invocation_id) g:vec3u){ let q=g.x; if(q>=NN/4u){return;} let i=q*4u; let B=3u*NN; O[B+q*2u]=kd(i)|(kd(i+1u)<<16u); O[B+q*2u+1u]=kd(i+2u)|(kd(i+3u)<<16u); O[B+NN/2u+q*2u]=kA(i)|(kA(i+1u)<<16u); O[B+NN/2u+q*2u+1u]=kA(i+2u)|(kA(i+3u)<<16u); O[B+NN+q]=kr(i)|(kr(i+1u)<<8u)|(kr(i+2u)<<16u)|(kr(i+3u)<<24u); }
`;
/* What a tile of a level is put through, in order: [step, a, b, r, groups]. */
function plan(level,par,P){
  const L=level-1, km=C.cellKm(level), f=k=>Fs.indexOf(k)*NN, u=k=>Us.indexOf(k)*NN, out=[], go=(k,a=0,b=0,r=0)=>out.push([k,a,b,r]), cl=(a,b,x)=>Math.min(b,Math.max(a,x));
  const blur=(a,o,r)=>{ go('bh',f(a),f('t1'),r); go('bv',f('t1'),f(o),r); go('bh',f(o),f('t1'),r); go('bv',f('t1'),f(o),r); };
  const leaps=(k,n=LEAPS)=>{ for(let i=0;i<n;i++)go(k,u(i&1?'p1':'p0'),u(i&1?'p0':'p1'),i&1); return n&1; };
  const flow=()=>{ go('lay'); for(let i=0;i<FLOOD;i++){ if(i===FLOOD-8)go('gate'); go('flood',0,0,i&1?8:0); } for(let k=0;k<MORE;k++){ go('gate'); for(let i=0;i<8;i++)go('flood',0,1,i&1?8:0); } go('way'); for(let i=0;i<LEAPS;i++){go('snap');go('leapA',u(i&1?'p1':'p0'),u(i&1?'p0':'p1'));} go('snap'); go('spine'); go('lift'); };
  go('start'); const r=cl(1,16,Math.round(8.2/km)); blur('z','lo',r); blur('A','ltz',r); blur('sq','un',r); go('relf'); blur('un','ltz',par?6:4); go('noise'); go('rock'); blur('zt','zs',cl(1,16,Math.round(3.4/km))); go('land');
  if(par){go('rivers');go('feed');}else go('mouths');
  const R=par?6:9; blur('z','ltz',R);
  for(let i=0;i<P.it[L];i++){ flow(); blur('z','lo',R); go('rise'); leaps('leapMin'); go('cutA'); const e=leaps('leapCut'); go('cutB',u(e?'p1':'p0'),0,e); go('creep'); }
  if(P.fill[L]>0){ const q=Math.max(1,Math.round(7.5/km)); go('sqz'); blur('z','lo',q); blur('pz','sq',q); go('fill'); }
  flow(); go('endsAt'); { const e=leaps('leapTo'); go('plains',u(e?'p1':'p0')); } leaps('leapMin'); go('done'); blur('z','lo',5);
  let s=0; for(let j=256;j>=1;j>>=1){go('jump',u(s?'s1':'s0'),u(s?'s0':'s1'),j);s^=1;} go('jump',u(s?'s1':'s0'),u(s?'s0':'s1'),1); s^=1; go('paint',u(s?'s1':'s0')); if(par){ go('armSeed'); let e=0; for(const j of [32,16,8,4,2,1,1]){go('armJump',u(e?'s1':'s0'),u(e?'s0':'s1'),j);e^=1;} go('armPaint',u(e?'s1':'s0')); } if(level<C.LEVELS)go('keep');
  return out;
}
/* Where mapped rivers come in over the rim of a tile of level 1: a list of cells, +2^21 for those that bring water. */
const OFF=[-N-1,-N,-N+1,-1,1,N-1,N,N+1];
function ends(q,km){
  const out=[], near=new Set(), lim=0.75*km, z=i=>Math.floor(q[i*4]/32)/32; for(let i=0,j=2;i<NN;i++,j+=4){ if(Math.floor(q[j]/1024)*(256/16383)-128<lim&&q[j-2]>=32&&z(i)>0)near.add(i); }
  const seen=new Set(); for(const i0 of near){ if(seen.has(i0))continue; const st=[i0], ne=[]; let sea=false; seen.add(i0);
    for(let k=0;k<st.length;k++){ const i=st[k], x=i%N; if(x===0||x===N-1||i<N||i>=NN-N)ne.push(i); for(const o of OFF){ const j=i+o; if(j<0||j>=NN||Math.abs(j%N-x)>1)continue; if(!(z(j)>0))sea=true; if(near.has(j)&&!seen.has(j)){seen.add(j);st.push(j);} } }
    ne.sort((a,b)=>z(a)-z(b)); const keep=sea||!ne.length?-1:ne[0], fed=[], d2=(a,b)=>{const x=a%N-b%N, y=Math.floor(a/N)-Math.floor(b/N); return x*x+y*y;};
    for(const e of ne){ if(keep>=0&&d2(e,keep)<16)continue; out.push(e); if(!fed.some(f=>d2(e,f)<25)){ fed.push(e); const x=e%N, y=Math.floor(e/N); out.push(2097152+Math.min(N-2,Math.max(1,y))*N+Math.min(N-2,Math.max(1,x))); } } }
  return out;
}
const SIZE_IN=NN*21, SIZE_OUT=NN*17;
async function make(dev){
  const B=GPUBufferUsage, buf=(size,usage)=>dev.createBuffer({size,usage}), S=GPUShaderStage.COMPUTE, P=C.P;
  const g0=dev.createBindGroupLayout({entries:[0,1,2,3,4,5,6].map(b=>({binding:b,visibility:S,buffer:{type:b===4?'uniform':b===3||b===5?'read-only-storage':'storage'}}))}), g1=dev.createBindGroupLayout({entries:[{binding:0,visibility:S,buffer:{type:'uniform',hasDynamicOffset:true,minBindingSize:16}}]});
  const g2=dev.createBindGroupLayout({entries:[{binding:0,visibility:S,buffer:{type:'storage'}}]}), ON=buf(24,B.STORAGE|B.INDIRECT), on=dev.createBindGroup({layout:g2,entries:[{binding:0,resource:{buffer:ON}}]}), layout=dev.createPipelineLayout({bindGroupLayouts:[g0,g1]}), layoutG=dev.createPipelineLayout({bindGroupLayouts:[g0,g1,g2]}), mod=dev.createShaderModule({code:WGSL}), info=mod.getCompilationInfo?await mod.getCompilationInfo():{messages:[]}, bad=info.messages.filter(m=>m.type==='error'); if(bad.length)throw new Error(bad.slice(0,6).map(m=>m.lineNum+': '+m.message).join('\n'));
  const names=[...new Set([...plan(1,false,P),...plan(2,true,P)].map(o=>o[0]))], pipe={}; await Promise.all(names.map(async k=>{pipe[k]=await dev.createComputePipelineAsync({layout:k==='gate'?layoutG:layout,compute:{module:mod,entryPoint:k}});}));
  const F=buf(Fs.length*NN*4,B.STORAGE|B.COPY_SRC), X=buf(Xs.length*NN*4+16,B.STORAGE|B.COPY_SRC), U=buf(Us.length*NN*4,B.STORAGE|B.COPY_SRC), tie=buf(NN*4,B.STORAGE|B.COPY_DST);
  { const a=new Uint32Array(NN); let s=1234567; for(let i=0;i<NN;i++){ s=(Math.imul(s,1103515245)+12345)&0x7fffffff; const r=s/0x7fffffff; a[i]=Math.max(1,Math.round((2e-4+0.05*r*r*r)*262144)); } dev.queue.writeBuffer(tie,0,a); }
  const plans=new Map(), sets=[];
  const planOf=(level,par)=>{ const k=level*2+(par?1:0); let p=plans.get(k); if(p)return p; const ops=plan(level,par,P), seen=new Map(), at=[], a=[]; for(const o of ops){ const id=o.slice(1).join(); if(!seen.has(id)){seen.set(id,a.length);a.push(o);} at.push(seen.get(id)*256); }
    const q=new Uint8Array(a.length*256), v=new DataView(q.buffer); a.forEach((o,i)=>{v.setUint32(i*256,o[1],true);v.setUint32(i*256+4,o[2],true);v.setInt32(i*256+8,o[3],true);}); const b=buf(q.length,B.UNIFORM|B.COPY_DST); dev.queue.writeBuffer(b,0,q);
    p={ops,at,bg:dev.createBindGroup({layout:g1,entries:[{binding:0,resource:{buffer:b,size:16}}]})}; plans.set(k,p); return p; };
  const take=()=>{ const s=sets.pop(); if(s)return s; const t=buf(80+N*4,B.UNIFORM|B.COPY_DST), I=buf(SIZE_IN,B.STORAGE|B.COPY_DST), O=buf(SIZE_OUT,B.STORAGE|B.COPY_SRC), R=buf(SIZE_OUT,B.COPY_DST|B.MAP_READ);
    return {t,I,O,R,bg:dev.createBindGroup({layout:g0,entries:[F,X,U,tie,t,I,O].map((b,i)=>({binding:i,resource:{buffer:b}}))})}; };
  /* One tile. slab: a parcel as the workers take it (carve.js), and the answer is laid into it the same way. */
  async function carve(level,row,col,slab,par){
    const L=level-1, km=C.cellKm(level), s=take(), T=new ArrayBuffer(80+N*4), f=new Float32Array(T), u=new Uint32Array(T), q=new Float32Array(slab,C.SLAB.inp,NN*4), M=par?[]:ends(q,km);
    ['K','noise','lift','up','creep','un','kn','wander','bend','fk','fu','sk','fill','plain','ter'].forEach((k,i)=>{f[i+1]=P[k][L];}); f[0]=km; u[16]=(col&1)*CORE/2+PAD-PAD/2; u[17]=(row&1)*CORE/2+PAD-PAD/2; u[18]=par?1:0; u[19]=M.length;
    const nc=C.cols(level,row), dv=1/C.rows(level), v0=(row-PAD/CORE)*dv, vh=dv*(1+2*PAD/CORE); for(let y=0;y<N;y++)f[20+y]=Math.max(0.2,40030.17*Math.cos((v0+(y+0.5)/N*vh-0.5)*Math.PI)/(nc*CORE)/km);
    dev.queue.writeBuffer(s.t,0,T); dev.queue.writeBuffer(s.I,0,slab,C.SLAB.inp,NN*16); if(par)dev.queue.writeBuffer(s.I,NN*16,slab,C.SLAB.par,NN*5); else if(M.length)dev.queue.writeBuffer(s.I,NN*16,new Uint32Array(M));
    const p=planOf(level,!!par); let e=dev.createCommandEncoder(), c=e.beginComputePass(); c.setBindGroup(0,s.bg);
    for(let i=0;i<p.ops.length;i++){ const k=p.ops[i][0]; c.setPipeline(pipe[k]); c.setBindGroup(1,p.bg,[p.at[i]]); if(k==='flood'){const n=p.ops[i][3]?21:20; if(p.ops[i][2])c.dispatchWorkgroupsIndirect(ON,n>20?12:0); else c.dispatchWorkgroups(n,n);} else if(k==='gate'){c.setBindGroup(2,on);c.dispatchWorkgroups(1);} else if(k==='mouths')c.dispatchWorkgroups(1); else c.dispatchWorkgroups(NN/256); }
    c.end(); const top=level===C.LEVELS, size=top?NN*12:SIZE_OUT; e.copyBufferToBuffer(s.O,0,s.R,0,size); dev.queue.submit([e.finish()]);
    await s.R.mapAsync(GPUMapMode.READ,0,size); const o=s.R.getMappedRange(0,size); new Uint8Array(slab,C.SLAB.px,NN*12).set(new Uint8Array(o,0,NN*12)); if(!top)new Uint8Array(slab,C.SLAB.par,NN*5).set(new Uint8Array(o,NN*12,NN*5)); s.R.unmap(); sets.push(s);
  }
  async function peek(kind,name){ const [b,l]={F:[F,Fs],X:[X,Xs],U:[U,Us]}[kind], R=buf(NN*4,B.COPY_DST|B.MAP_READ), e=dev.createCommandEncoder(); e.copyBufferToBuffer(b,l.indexOf(name)*NN*4,R,0,NN*4); dev.queue.submit([e.finish()]); await R.mapAsync(GPUMapMode.READ); const o=R.getMappedRange().slice(0); R.destroy(); return o; }      // for the test
  return {carve,peek};
}
const api={make,plan,ends,WGSL}; root.TectonicCarveGPU=api; if(typeof module!=='undefined'&&module.exports)module.exports=api;
})(typeof self!=='undefined'?self:globalThis);
