/* CARVED GROUND, compiled (3.37). The same carving as web/carve.js, whose
   comments say what each step is for, in C for WebAssembly: about a sixth of
   the time a tile takes in JavaScript. build/build_carve_wasm.py compiles it
   and puts it into web/carve.js; build/carve_test.js holds the two together.
   Change one and change the other.

   Where it differs from the JavaScript, for speed:
   - the flood's queue is a list for every 8 mm of height, since what comes out
     never goes down. A list is kept in order (for the first forty, which is all
     of it but for a drowned plain), and a cell may only send its water to one
     taken out before it, so every path still runs to an outlet.
   - the fixed scatter that judges the eight neighbours is worked out once.
   - arithmetic is in 32-bit floats, four at a time where the compiler can. */
typedef unsigned char u8; typedef unsigned int u32; typedef int i32; typedef float f32; typedef double f64;
#define CORE 256
#define PAD 32
#define N 320
#define NN (N*N)
#define ROWS 16
#define EXPORT(n) __attribute__((export_name(n)))
#define RIV 1500.0f
static const f64 PI=3.14159265358979323846, KMV=20015.09, KMU=40030.17;
static inline f32 fsqrt(f32 x){return __builtin_sqrtf(x);} static inline f32 fabs_(f32 x){return __builtin_fabsf(x);}
static inline f32 fmaxx(f32 a,f32 b){return a>b?a:b;} static inline f32 fminn(f32 a,f32 b){return a<b?a:b;}
static inline i32 imax(i32 a,i32 b){return a>b?a:b;} static inline i32 imin(i32 a,i32 b){return a<b?a:b;}
static inline i32 rnd(f32 x){return (i32)__builtin_floorf(x+0.5f);}
void *memset(void *d,int c,unsigned long n){u8 *p=d; while(n--)*p++=(u8)c; return d;}
void *memcpy(void *d,const void *s,unsigned long n){u8 *p=d; const u8 *q=s; while(n--)*p++=*q++; return d;}
#define ZERO(a) __builtin_memset(a,0,sizeof(a))
#define COPY(d,s) __builtin_memcpy(d,s,sizeof(d))
/* exp, log and cos to about 1 part in 10^6 */
static inline f32 expf_(f32 x){ x=x<-86?-86:x>86?86:x; f32 k=__builtin_floorf(x*1.44269504f+0.5f); x-=k*0.693359375f; x+=k*2.12194440e-4f;
  f32 p=((((1.9875691500e-4f*x+1.3981999507e-3f)*x+8.3334519073e-3f)*x+4.1665795894e-2f)*x+1.6666665459e-1f)*x+5.0000001201e-1f; p=p*x*x+x+1.0f;
  union{i32 i;f32 f;}u; u.i=((i32)k+127)<<23; return p*u.f; }
static inline f32 logf_(f32 x){ union{f32 f;i32 i;}u; u.f=x; i32 e=((u.i>>23)&255)-126; u.i=(u.i&0x7fffff)|0x3f000000; f32 m=u.f;
  if(m<0.707106781f){e--;m=m+m-1.0f;}else m-=1.0f; f32 z=m*m;
  f32 y=((((((((7.0376836292e-2f*m-1.1514610310e-1f)*m+1.1676998740e-1f)*m-1.2420140846e-1f)*m+1.4249322787e-1f)*m-1.6668057665e-1f)*m+2.0000714765e-1f)*m-2.4999993993e-1f)*m+3.3333331174e-1f)*m*z;
  f32 fe=(f32)e; y+=fe*-2.12194440e-4f; y-=0.5f*z; return m+y+fe*0.693359375f; }
static inline f32 powf_(f32 a,f32 b){return expf_(b*logf_(a));}
static inline f32 log10_(f32 x){return logf_(x)*0.4342944819f;}
static f64 cos_(f64 x){ f64 q=x*x,t=1,s=1; for(i32 k=1;k<14;k++){t*=-q/((2*k-1)*(2*k));s+=t;} return s; }      // |x| under 2

static const f32 pK[6]={0.022f,0.027f,0.05f,0.05f,0.05f,0.045f},
  pNoise[6]={0.1f,0.2f,0.25f,0.3f,0.22f,0.14f},
  pLift[6]={0.2f,0.1f,0.1f,0.1f,0.08f,0.06f},
  pUp[6]={0.035f,0.065f,0.09f,0.08f,0.05f,0.03f},
  pCreep[6]={0.24f,0.1f,0.08f,0.08f,0.12f,0.2f},
  pUn[6]={2,3,3,3,3,3},
  pKn[6]={1.5f,1.5f,1.5f,1.5f,1.5f,1.5f},
  pWander[6]={2.5f,1.5f,0.5f,0,0,0},
  pBend[6]={0,3,8,8,8,8},
  pFk[6]={1.6f,2.2f,2.4f,2.2f,1.6f,1.2f},
  pFu[6]={1.4f,2,2.4f,2,1.4f,1},
  pSk[6]={0,1.4f,2,2,2,1.6f},
  pFill[6]={0,1,1,1,0,0},
  pPlain[6]={0,1,1,1,1,1},
  pTer[6]={0,0.35f,0.7f,0.8f,0.5f,0.3f};
static const i32 pIt[6]={24,9,7,6,5,4};
static const i32 OFF[8]={-N-1,-N,-N+1,-1,1,N-1,N,N+1};

static f32 inp[NN*8], pard[NN], parA[NN]; static i32 parRec[NN]; static u8 px_[NN*12];
static f32 zt[NN],z[NN],run_[NN],A[NN],lr[NN],K[NN],t1[NN],lo[NN],ltz[NN],zs[NN],pz[NN],ns[NN],un[NN],wX[NN],wY[NN],gf[NN],kd[NN],wd[NN],sq[NN],known[NN],spine[NN],rz[NN],fz[NN],dst[NN],d_[NN],wx[N];
static i32 rec[NN],order[NN],lab[NN],st[NN],nxt[NN],src[NN],ends[NN];
static u8 fix[NN],hold[NN],corr[NN],fed[NN],done[NN];
static f32 tie[NN], scat[8][NN]; static i32 ready=0;

EXPORT("inp") f32 *e_inp(void){return inp;} EXPORT("pard") f32 *e_pd(void){return pard;} EXPORT("parA") f32 *e_pA(void){return parA;} EXPORT("parRec") i32 *e_pr(void){return parRec;}
EXPORT("px") u8 *e_px(void){return px_;} EXPORT("d") f32 *e_d(void){return d_;} EXPORT("A") f32 *e_A(void){return A;} EXPORT("rec") i32 *e_r(void){return rec;} EXPORT("z") f32 *e_z(void){return z;}

static void init(void){
  i32 s=1234567; for(i32 i=0;i<NN;i++){ s=(i32)(((u32)s*1103515245u+12345u)&0x7fffffffu); f64 r=(f64)s/0x7fffffff; tie[i]=(f32)(2e-4+0.05*r*r*r); }
  for(i32 i=0;i<NN;i++){ u32 h=(u32)(i+1)*2654435761u; for(i32 q=0;q<8;q++){ h=(h^(h>>13))*1597334677u+(u32)q; scat[q][i]=0.66f+0.68f*(f32)((h>>8)&1023)/1023.0f; } }
  ready=1;
}
static i32 cols(i32 level,i32 row){ i32 r1=row>>(level-1); f64 lat=((r1+0.5)/ROWS*180-90)*PI/180; i32 c=(i32)__builtin_floor(2*ROWS*cos_(lat)+0.5); return (c<4?4:c)<<(level-1); }

/* ---- where the water goes ---- */
/* The queue: a list for every 1/STEP metre from -420 up, and which lists hold
   anything, 64 to a word in three storeys. Empty again at the end of a flood. */
#define STEP 128
#define NB (1<<21)
typedef unsigned long long u64;
static i32 head[NB]; static u64 b0[NB>>6], b1[NB>>12], b2[(NB>>18)+1]; static i32 pos[NN]; static i32 at_;
static inline void push(i32 i,f32 v){ f32 f=(v+420.0f)*STEP; i32 b=f<0?0:f>NB-1?NB-1:(i32)f; if(b<at_)b=at_;
  i32 h=head[b]; if(h&&b&&fz[h-1]<v){ i32 p=h-1; for(i32 k=0;k<40;k++){ i32 q=nxt[p]; if(!q||fz[q-1]>=v)break; p=q-1; } nxt[i]=nxt[p]; nxt[p]=i+1; return; }
  nxt[i]=h; head[b]=i+1; if(!h){ b0[b>>6]|=1ull<<(b&63); b1[b>>12]|=1ull<<((b>>6)&63); b2[b>>18]|=1ull<<((b>>12)&63); } }
static inline i32 pop(void){
  i32 b=at_, h=head[b];
  if(!h){ u64 w=b0[b>>6]>>(b&63);
    if(w)b+=__builtin_ctzll(w);
    else{ i32 c=(b>>6)+1; w=c&63?b1[c>>6]>>(c&63):0;
      if(w)c+=__builtin_ctzll(w);
      else{ i32 e=(b>>12)+1; for(;;){ if(e>=(NB>>12))return -1; w=b2[e>>6]>>(e&63); if(w){e+=__builtin_ctzll(w);break;} e=((e>>6)+1)<<6; } c=(e<<6)+__builtin_ctzll(b1[e]); }
      b=(c<<6)+__builtin_ctzll(b0[c]); }
    at_=b; h=head[b]; }
  i32 i=h-1; head[b]=nxt[i];
  if(!nxt[i]){ if(!(b0[b>>6]&=~(1ull<<(b&63))))if(!(b1[b>>12]&=~(1ull<<((b>>6)&63))))b2[b>>18]&=~(1ull<<((b>>12)&63)); }
  return i;
}
static i32 route(const f32 *Z){
  ZERO(done); at_=0; i32 k=0;
  for(i32 i=0;i<NN;i++) if(fix[i]==3){ fz[i]=1e6f; rec[i]=i; done[i]=1; pos[i]=NN; } else if(fix[i]){ fz[i]=Z[i]-(corr[i]?400.0f:0.0f); rec[i]=i; done[i]=1; push(i,fz[i]); }
  for(i32 i;(i=pop())>=0;){
    f32 zi=fz[i]; i32 x=i%N; pos[i]=k; order[k++]=i; i32 rim=x==0||x==N-1||i<N||i>=NN-N;
    for(i32 q=0;q<8;q++){ i32 j=i+OFF[q];
      if(rim){ if(j<0||j>=NN)continue; i32 jx=j%N; if(jx-x>1||x-jx>1)continue; }
      if(done[j])continue;
      f32 lip=zi+tie[j], zj=corr[j]?Z[j]-400.0f:Z[j];
      f32 v=zj>lip?zj:lip; fz[j]=v; rec[j]=i; done[j]=1; push(j,v); } }
  for(i32 y=1;y<N-1;y++){ f32 w=wx[y], dg=1/fsqrt(1+w*w), iw=1/w, dl=fsqrt(1+w*w), g[8]={dg,1,dg,iw,iw,dg,1,dg}, D[8]={dl,1,dl,w,w,dl,1,dl}; f32 best[N]; i32 bi[N];
    const i32 b0=y*N; for(i32 x=1;x<N-1;x++){best[x]=0;bi[x]=-1;}
    for(i32 q=0;q<8;q++){ const f32 *a=fz+b0, *b=fz+b0+OFF[q], *c=scat[q]+b0; const i32 *pa=pos+b0, *pb=pos+b0+OFF[q]; f32 gq=g[q];
      for(i32 x=1;x<N-1;x++){ f32 s=(a[x]-b[x])*gq*c[x]; i32 m=(s>best[x])&(pb[x]<pa[x]); best[x]=m?s:best[x]; bi[x]=m?q:bi[x]; } }
    for(i32 x=1;x<N-1;x++){ i32 i=b0+x; if(fix[i])continue; i32 q=bi[x];
      if(q>=0){rec[i]=i+OFF[q];dst[i]=D[q];}
      else{ i32 e=rec[i]-i; e=e<0?-e:e; dst[i]=e==1?w:e==N?1:dl; } } }
  return k;
}
static void blur(const f32 *a,i32 r,f32 *t,f32 *o){
  f32 iw=1.0f/(2*r+1); f32 s[N];
  for(i32 p=0;p<2;p++){ const f32 *S=p?o:a;
    for(i32 y=0;y<N;y++){ const f32 *b=S+y*N; f32 *T=t+y*N; f64 q=0; for(i32 x=-r;x<=r;x++)q+=b[x<0?0:x];
      for(i32 x=0;x<N;x++){ T[x]=(f32)q*iw; q+=(f64)b[imin(N-1,x+r+1)]-b[imax(0,x-r)]; } }
    for(i32 x=0;x<N;x++)s[x]=0; for(i32 y=-r;y<=r;y++){ const f32 *b=t+(y<0?0:y)*N; for(i32 x=0;x<N;x++)s[x]+=b[x]; }
    for(i32 y=0;y<N;y++){ f32 *O=o+y*N; const f32 *u=t+imin(N-1,y+r+1)*N, *v=t+imax(0,y-r)*N; for(i32 x=0;x<N;x++){ O[x]=s[x]*iw; s[x]+=u[x]-v[x]; } } }
}
static inline f32 reliefOf(f32 h,f32 sd){ f32 T=0.64f*powf_(h+20,0.485f)*powf_(sd+8,0.606f); return T*T/(T+60)/fsqrt(1+T*T/1.0e6f); }
static inline f32 carries(f32 s){ return 3200*powf_(7,fmaxx(s,0)); }
static void gather(i32 n){
  COPY(A,run_); for(i32 q=n-1;q>=0;q--){ i32 i=order[q], r=rec[i]; if(r!=i)A[r]+=A[i]; }
  ZERO(spine); i32 any=0;
  for(i32 i=N;i<NN-N;i++){ if(!(known[i]>A[i]))continue; i32 r=rec[i], x=i%N; if(x<1||x>N-2||r==i)continue; i32 top=1;
    for(i32 k=0;k<8;k++){ i32 j=i+OFF[k]; if(j==r||j==rec[r]||!known[j])continue; if(A[j]>A[i]&&rec[j]!=i){top=0;break;} } if(top){spine[i]=known[i];any=1;} }
  if(any)for(i32 i=0;i<NN;i++)A[i]=fmaxx(A[i],spine[i]);
}
static i32 flow(i32 L){ f32 wan=pWander[L]; if(!wan){COPY(rz,z);return route(rz);} for(i32 i=0;i<NN;i++)rz[i]=z[i]+(fix[i]||hold[i]?0:ns[i]*wan*(60+0.5f*lr[i])); return route(rz); }
static inline i32 inside(i32 x,i32 y,i32 px,i32 py){return x>=px&&x<px+N/2&&y>=py&&y<py+N/2;}

/* ---- the picture channels ---- */
static f32 wt[NN], dd[NN], cxS[NN], cyS[NN], exS[NN], eyS[NN], ilS[NN];
static inline u8 sg(f32 v,f32 m){ f32 q=fsqrt(fminn(fabs_(v)/m,1)); return (u8)rnd(127.5f+127.5f*(v<0?-q:q)); }
static inline void look(i32 i,i32 j,f32 X,f32 Y){ i32 c=src[j]; if(c<0||c==src[i])return; f32 px=X-cxS[c], py=Y-cyS[c], ex=exS[c], ey=eyS[c], t=(px*ex+py*ey)*ilS[c]; t=t<0?0:t>1?1:t; f32 ax=px-t*ex, ay=py-t*ey, q=ax*ax+ay*ay; if(q<dd[i]){dd[i]=q;src[i]=c;} }
static void pack(f32 km){
  f32 m=1000*km; u8 *out=px_;
  for(i32 i=0;i<NN;i++){ src[i]=-1; dd[i]=1e9f; if(A[i]>=RIV&&fix[i]!=1){ src[i]=i; dd[i]=0; i32 r=rec[i]; f32 w=wx[i/N]; cxS[i]=(i%N)*w; cyS[i]=i/N; exS[i]=(r%N)*w-cxS[i]; eyS[i]=(f32)(r/N)-cyS[i]; f32 l=exS[i]*exS[i]+eyS[i]*eyS[i]; ilS[i]=l>0?1/l:0; } }
  for(i32 p=0;p<2;p++){
    for(i32 y=1;y<N;y++){ f32 w=wx[y],Y=y; for(i32 x=1;x<N-1;x++){ i32 i=y*N+x; f32 X=x*w; look(i,i-1,X,Y);look(i,i-N-1,X,Y);look(i,i-N,X,Y);look(i,i-N+1,X,Y); } for(i32 x=N-2;x>0;x--){ i32 i=y*N+x; look(i,i+1,x*w,Y); } }
    for(i32 y=N-2;y>=0;y--){ f32 w=wx[y],Y=y; for(i32 x=N-2;x>0;x--){ i32 i=y*N+x; f32 X=x*w; look(i,i+1,X,Y);look(i,i+N-1,X,Y);look(i,i+N,X,Y);look(i,i+N+1,X,Y); } for(i32 x=1;x<N-1;x++){ i32 i=y*N+x; look(i,i-1,x*w,Y); } }
  }
  blur(z,5,t1,lo);
  for(i32 i=0;i<NN;i++)wt[i]=fix[i]==1?0:log10_(1+A[i])/6.5f;
  for(i32 y=0;y<N;y++)for(i32 x=0;x<N;x++){
    i32 i=y*N+x, xl=x>0?i-1:i, xr=x<N-1?i+1:i, yl=y>0?i-N:i, yr=y<N-1?i+N:i; f32 ie=1/((xr-xl)*wx[y]*m), iN=1/(((yr-yl)/N)*m);
    f32 e=(z[xr]-z[xl])*ie, nn=(z[yr]-z[yl])*iN; i32 wet=fix[i]==1||hold[i]==1, a=i*4, b=a+NN*4, c=b+NN*4;
    out[a]=wet?128:sg(e,1); out[a+1]=wet?128:sg(nn,1); out[a+2]=wet?128:sg(z[i]-zt[i],1500); out[a+3]=out[b+3]=out[c+3]=255;
    i32 s=src[i]; f32 dk=s<0?16:fsqrt(dd[i])*km;
    out[b]=(u8)imin(255,rnd(dk/16*255)); out[b+1]=s<0?0:(u8)imin(255,rnd(log10_(1+A[s])/6.5f*255));
    out[b+2]=s<0?255:(u8)rnd(255*fsqrt(fminn(fmaxx(z[i]-z[s],0)/600,1)));
    out[c]=(u8)imin(255,rnd(255*fmaxx(wt[i],fmaxx(0.45f*(wt[xl]+wt[xr]),0.45f*(wt[yl]+wt[yr]))))); out[c+1]=wet?128:sg(z[i]-lo[i],500);
    out[c+2]=(u8)rnd(255*fsqrt(fminn(fsqrt(e*e+nn*nn),1)));
  }
}

static inline f32 ease(f32 a,f32 b,f32 x){ x=(x-a)/(b-a); x=x<0?0:x>1?1:x; return x*x*(3-2*x); }
EXPORT("carve") void carve(i32 level,i32 row,i32 col,i32 par){
  if(!ready)init();
  const i32 L=level-1; const f32 km=(f32)(KMV/((ROWS<<L)*CORE)), cellA=km*km; const f32 *I2=inp+NN*4;
  ZERO(fix); ZERO(hold); ZERO(corr); ZERO(fed); ZERO(known);
  { i32 nc=cols(level,row); f64 dv=1.0/(ROWS<<L), v0=(row-(f64)PAD/CORE)*dv, vh=dv*(1+2.0*PAD/CORE);
    for(i32 y=0;y<N;y++){ f64 w=KMU*cos_((v0+(y+0.5)/N*vh-0.5)*PI)/((f64)nc*CORE)/km; wx[y]=(f32)(w<0.2?0.2:w); } }
  for(i32 i=0;i<NN;i++){ f32 zi=inp[i*4], rain=fmaxx(inp[i*4+2],0), lake=inp[i*4+3], zp=fmaxx(zi,0); zt[i]=zi; z[i]=zp; A[i]=zp*zp;
    if(zi<=0)fix[i]=1; else if(lake>7)hold[i]=1;
    f32 rw=0.05f+1.6f*rain; run_[i]=cellA*wx[i/N]*rw; K[i]=pK[L]*(1.35f-0.7f*inp[i*4+1])*fsqrt(fmaxx(rw,0.34f+0.75f*rw)/rw); }
  for(i32 i=0;i<NN;i++){ i32 q=(i32)I2[i*4+2]; f32 g=(q>>8)/31.5f-1; if(fabs_(g)<0.02f)g=0; gf[i]=g; kd[i]=((q>>4)&15)/15.0f; wd[i]=(q&15)/15.0f; sq[i]=fabs_(g); }
  { const f32 r0=8.2f/km, wide=fmaxx(1,r0/16); i32 r=imin(16,imax(1,rnd(r0))); blur(z,r,t1,lo); blur(A,r,t1,ltz); blur(sq,r,t1,un);
    for(i32 i=0;i<NN;i++){ f32 sd=wide*fsqrt(fmaxx(ltz[i]-lo[i]*lo[i],0)), dl=wd[i]*(1-ease(15,60,sd)), w=(1-wd[i])*ease(4,30,z[i]);
      const f32 fl=0.18f+0.82f*ease(6,26,sd), zc=z[i]>1500?z[i]-0.8f*(1-ease(90,220,sd))*(z[i]-1500):z[i];
      lr[i]=(reliefOf(zc,sd)*(1-0.75f*dl)+w*(30*ease(0.45f,0.80f,inp[i*4+1])+170*un[i]*ease(20,150,z[i])))*fl; K[i]*=0.1f+0.9f*fl; lr[i]*=1-0.65f*kd[i]; K[i]*=1-0.85f*dl; gf[i]*=1-0.45f*ease(450,900,lr[i]); un[i]=I2[i*4+3]; }
    blur(un,par?6:4,t1,ltz); for(i32 i=0;i<NN;i++)ns[i]=un[i]-ltz[i];
    for(i32 y=0;y<N;y++)for(i32 x=0;x<N;x++){ i32 i=y*N+x, j=imax(0,y-7)*N+imin(N-1,x+11); f32 q=1-0.6f*fabs_(gf[i]); K[i]*=expf_(5*pKn[L]*ns[j]*q-pFk[L]*gf[i]); un[i]=fmaxx(0,1+5*pUn[L]*ns[i]*q+pFu[L]*gf[i]); }
    if(par)for(i32 y=0;y<N;y++)for(i32 x=0;x<N;x++){ i32 i=y*N+x; wX[i]=pBend[L]*ltz[i]; wY[i]=pBend[L]*ltz[imax(0,y-19)*N+imin(N-1,x+17)]; } }
  blur(zt,imin(16,imax(1,rnd(3.4f/km))),t1,zs);
  const i32 px=(col&1)*CORE/2+PAD-PAD/2, py=(row&1)*CORE/2+PAD-PAD/2, M=N/2;
  if(par){ for(i32 y=0;y<N;y++)for(i32 x=0;x<N;x++){ i32 i=y*N+x; f32 gy=py+(y+0.5f)*0.5f-0.5f+wY[i], gx=px+(x+0.5f)*0.5f-0.5f+wX[i]; gy=fminn(fmaxx(gy,0),N-1.001f); gx=fminn(fmaxx(gx,0),N-1.001f);
      i32 y0=(i32)gy, x0=(i32)gx, b=y0*N+x0; f32 fy=gy-y0, fx=gx-x0; pz[i]=(pard[b]*(1-fx)+pard[b+1]*fx)*(1-fy)+(pard[b+N]*(1-fx)+pard[b+N+1]*fx)*fy; } }
  else ZERO(pz);
  for(i32 i=0;i<NN;i++){ if(fix[i]||hold[i]){z[i]=zt[i];continue;}
    z[i]=fmaxx(zs[i]+pz[i]+ns[i]*lr[i]*pNoise[L],fminn(zt[i],0.5f));
    f32 rd=I2[i*4], rs=I2[i*4+1]; if(!par&&rd<26){ f32 g=1-rd/26, h=fmaxx(0,1-rd/8); z[i]-=fminn((14+16*rs)*g*g+(16+18*rs)*h,0.7f*zt[i]); } }
  for(i32 x=0;x<N;x++){ i32 e[4]={x,(N-1)*N+x,x*N,x*N+N-1}; for(i32 k=0;k<4;k++)if(!fix[e[k]])fix[e[k]]=2; }
  if(par){
    for(i32 y=imax(0,py-1);y<py+M+1&&y<N;y++)for(i32 x=imax(0,px-1);x<px+M+1&&x<N;x++){ i32 i=y*N+x, r=parRec[i]; if(parA[i]<2*RIV||r==i)continue;
      f32 ax=(x-px)*2+0.5f, ay=(y-py)*2+0.5f, bx=((r%N)-px)*2+0.5f, by=((r/N)-py)*2+0.5f;
      for(i32 k=0;k<=4;k++){ i32 X=rnd(ax+(bx-ax)*k/4), Y=rnd(ay+(by-ay)*k/4), j=imin(N-1,imax(0,Y))*N+imin(N-1,imax(0,X)); X=rnd(ax+(bx-ax)*k/4-2*wX[j]); Y=rnd(ay+(by-ay)*k/4-2*wY[j]);
        if(X>=0&&Y>=0&&X<N&&Y<N){ corr[Y*N+X]=1; if(parA[i]>known[Y*N+X])known[Y*N+X]=parA[i]; } } }
    for(i32 k=0;k<M;k++)for(i32 s=0;s<4;s++){ i32 x=s<2?px+k:s==2?px-1:px+M, y=s==0?py-1:s==1?py+M:py+k; if(x<0||y<0||x>=N||y>=N)continue;
      i32 i=y*N+x, r=parRec[i], rx=r%N, ry=r/N; if(r==i||!inside(rx,ry,px,py)||parA[i]<4*cellA)continue;
      i32 b=-1; f32 bz=1e9f; i32 cx=(rx-px)*2, cy=(ry-py)*2;
      for(i32 dy=0;dy<2;dy++)for(i32 dx=0;dx<2;dx++){ i32 j=imin(N-2,imax(1,cy+dy))*N+imin(N-2,imax(1,cx+dx)); if(z[j]<bz){bz=z[j];b=j;} }
      if(b<0)continue; run_[b]+=parA[i];
      if(parA[i]>=2*RIV)for(i32 q=0;q<4*N;q++){ i32 e=q<N?q:q<2*N?(N-1)*N+q-N:q<3*N?(q-2*N)*N:(q-3*N)*N+N-1; f32 ex=e%N-cx, ey=e/N-cy; if(ex*ex+ey*ey<20.25f)fix[e]=fix[e]==1?1:3; } }
  }else{
    ZERO(lab); i32 nl=0; for(i32 i=0;i<NN;i++)if(I2[i*4]<0.75f*km&&fix[i]!=1){corr[i]=1;known[i]=carries(I2[i*4+1]);}
    for(i32 i0=0;i0<NN;i0++){ if(!corr[i0]||lab[i0])continue; i32 h=0,sea=0,ne=0; lab[i0]=++nl; st[h++]=i0;
      for(i32 q=0;q<h;q++){ i32 i=st[q], x=i%N; if(fix[i]==2)ends[ne++]=i;
        for(i32 k=0;k<8;k++){ i32 j=i+OFF[k]; if(j<0||j>=NN)continue; i32 jx=j%N; if(jx-x>1||x-jx>1)continue; if(fix[j]==1)sea=1; if(corr[j]&&!lab[j]){lab[j]=nl;st[h++]=j;} } }
      for(i32 a=1;a<ne;a++){ i32 v=ends[a], b=a; while(b>0&&zt[ends[b-1]]>zt[v]){ends[b]=ends[b-1];b--;} ends[b]=v; }
      i32 keep=sea||!ne?-1:ends[0];
      for(i32 a=0;a<ne;a++){ i32 e=ends[a], x=e%N, y=e/N; if(keep>=0){ i32 dx=x-keep%N, dy=y-keep/N; if(dx*dx+dy*dy<16)continue; }
        i32 inn=imin(N-2,imax(1,y))*N+imin(N-2,imax(1,x)), near=0; fix[e]=3;
        for(i32 b=0;b<ne&&!near;b++){ i32 f=ends[b], dx=x-f%N, dy=y-f/N; if(f!=e&&fed[f]&&dx*dx+dy*dy<25)near=1; }
        if(!near){fed[e]=1;run_[inn]+=carries(I2[inn*4+1]);} } }
  }
  const i32 R=par?6:9; blur(z,R,t1,ltz); i32 n=0;
  const f32 lift=pLift[L], up=pUp[L], cr=pCreep[L];
  for(i32 it=0;it<pIt[L];it++){
    n=flow(L); gather(n); blur(z,R,t1,lo);
    for(i32 i=0;i<NN;i++){ if(fix[i]||hold[i])continue; f32 u=lift*(ltz[i]-lo[i])+up*lr[i]*un[i]; z[i]+=u>-20?u:-20; f32 f=fz[i]-rz[i]; if(f>0&&!corr[i])z[i]+=0.6f*f; }
    for(i32 q=n-1;q>=0;q--){ i32 i=order[q], r=rec[i]; if(r!=i&&corr[i]&&corr[r]&&!hold[r]&&!fix[r]&&z[r]>z[i])z[r]=z[i]; }
    for(i32 i=0;i<NN;i++)spine[i]=K[i]*fsqrt(A[i])*4.886f/(dst[i]*km);
    if(pSk[L]>0)for(i32 i=0;i<NN;i++){ f32 a=kd[i]*pSk[L]; if(a<0.02f)continue; f32 q=z[i]*(1/170.0f); q-=__builtin_floorf(q); spine[i]*=expf_(a*(q<0.30f?-1:0.45f)); }
    for(i32 q=0;q<n;q++){ i32 i=order[q], r=rec[i]; if(r==i||hold[i])continue; f32 f=spine[i], zn=(z[i]+f*z[r])/(1+f); if(zn<z[i])z[i]=zn; }
    COPY(t1,z); for(i32 y=1;y<N-1;y++){ const f32 *a=t1+y*N, *b=a-N, *c=a+N; f32 *o=z+y*N; const u8 *f=fix+y*N, *g=hold+y*N; for(i32 x=1;x<N-1;x++){ f32 v=a[x]+cr*(0.25f*(a[x-1]+a[x+1]+b[x]+c[x])-a[x]); o[x]=(f[x]|g[x])?a[x]:v; } }
  }
  if(pFill[L]>0){ i32 r=imax(1,rnd(7.5f/km)); for(i32 i=0;i<NN;i++)pz[i]=z[i]*z[i]; blur(z,r,t1,lo); blur(pz,r,t1,sq);
    for(i32 i=0;i<NN;i++){ if(fix[i]||hold[i])continue; f32 sd=fsqrt(fmaxx(sq[i]-lo[i]*lo[i],0)), b=lo[i]-0.42f*sd; if(b>z[i])z[i]+=pFill[L]*wd[i]*(b-z[i]); } }
  n=flow(L); gather(n);
  if(pPlain[L]>0)for(i32 q=0;q<n;q++){ i32 i=order[q], r=rec[i]; if(A[i]>=RIV||fix[i]==1){lo[i]=z[i]; ltz[i]=fix[i]==1?2:4*powf_(A[i]/RIV,0.36f);} else if(r==i){lo[i]=z[i];ltz[i]=0;} else {lo[i]=lo[r];ltz[i]=ltz[r];}
      if(fix[i]||hold[i]||A[i]>=RIV)continue; f32 d=z[i]-lo[i], H=ltz[i]*pPlain[L]; if(d>0&&d<1.6f*H)z[i]=lo[i]+(d<H?0.12f*d:0.12f*H+(d-H)*(1.6f-0.12f)/0.6f); }
  if(pTer[L]>0&&pPlain[L]>0)for(i32 i=0;i<NN;i++){ f32 a=kd[i]*pTer[L]; if(a<0.02f||fix[i]||hold[i]||A[i]>=RIV||z[i]<60)continue;
      f32 q=z[i]*(1/170.0f), f=__builtin_floorf(q), v=170*(f+0.15f*(q-f)+0.85f*ease(0.55f,0.92f,q-f)), y=z[i]+a*(v-z[i]); z[i]=y>lo[i]?y:(z[i]<lo[i]?z[i]:lo[i]); }
  for(i32 q=n-1;q>=0;q--){ i32 i=order[q], r=rec[i]; if(r!=i&&A[i]>RIV&&!hold[r]&&!fix[r]&&z[r]>z[i])z[r]=z[i]; }
  for(i32 i=0;i<NN;i++){ if(fix[i]!=1&&z[i]<0.5f)z[i]=fminn(0.5f,fmaxx(zt[i],0.05f)); d_[i]=fix[i]==1?0:z[i]-zt[i]; }
  pack(km);
}
