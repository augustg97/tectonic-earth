// BC7 mode 6 on the card: RGBA picture -> blocks in an RGBA32UI target -> a pixel buffer -> the compressed texture. No trip through the page.
const BC7FS=`#version 300 es
precision highp float; precision highp int; precision highp sampler2D; uniform sampler2D src; uniform ivec2 off; uniform int lev; out uvec4 o;
uint pk(uint v,int at,int w,int word){ int s=at-word*32; if(s<=-w||s>=32) return 0u; return s>=0?v<<uint(s):v>>uint(-s); }
void main(){
  ivec2 b=ivec2(gl_FragCoord.xy)*4+off, sz=textureSize(src,lev)-1; vec4 p[16]; vec4 m=vec4(0.0), lo=vec4(1.0), hi=vec4(0.0);
  for(int i=0;i<16;i++){ p[i]=texelFetch(src,min(b+ivec2(i&3,i>>2),sz),lev); m+=p[i]; lo=min(lo,p[i]); hi=max(hi,p[i]); } m/=16.0;
  mat4 C=mat4(0.0); for(int i=0;i<16;i++){ vec4 d=p[i]-m; C+=outerProduct(d,d); }
  vec4 ax=hi-lo; int k=0; float best=-1.0; for(int i=0;i<4;i++) if(C[i][i]>best){best=C[i][i];k=i;} ax=C[k]; 
  for(int i=0;i<5;i++){ ax=C*ax; float n=max(max(abs(ax.x),abs(ax.y)),max(abs(ax.z),abs(ax.w))); if(n<1e-9){ax=vec4(0.0);break;} ax/=n; }
  float L=dot(ax,ax), t0=0.0, t1=0.0; if(L>1e-9){ ax/=sqrt(L); t0=1e9; t1=-1e9; for(int i=0;i<16;i++){ float t=dot(p[i]-m,ax); t0=min(t0,t); t1=max(t1,t);} }
  vec4 e0=clamp(m+ax*t0,0.0,1.0)*255.0, e1=clamp(m+ax*t1,0.0,1.0)*255.0;
  vec4 a0=clamp(round(e0*0.5),0.0,127.0), a1=clamp(round((e0-1.0)*0.5),0.0,127.0), b0=clamp(round(e1*0.5),0.0,127.0), b1=clamp(round((e1-1.0)*0.5),0.0,127.0);
  vec4 x=a0*2.0-e0, y=a1*2.0+1.0-e0; uint P0=dot(x,x)<=dot(y,y)?0u:1u; x=b0*2.0-e1; y=b1*2.0+1.0-e1; uint P1=dot(x,x)<=dot(y,y)?0u:1u;
  vec4 q0=P0==0u?a0:a1, q1=P1==0u?b0:b1, r0=q0*2.0+float(P0), d=q1*2.0+float(P1)-r0; float D=dot(d,d); uint id[16];
  for(int i=0;i<16;i++) id[i]=D>0.0?uint(clamp(round(dot(p[i]*255.0-r0,d)/D*15.0),0.0,15.0)):0u;
  if(id[0]>7u){ vec4 t=q0;q0=q1;q1=t; uint u=P0;P0=P1;P1=u; for(int i=0;i<16;i++) id[i]=15u-id[i]; }
  uvec4 c0=uvec4(q0), c1=uvec4(q1); uvec4 z=uvec4(64u,0u,0u,0u);
  for(int w=0;w<4;w++){ uint v=0u; for(int c=0;c<4;c++){ v|=pk(c0[c],7+c*14,7,w)|pk(c1[c],14+c*14,7,w); } v|=pk(P0,63,1,w)|pk(P1,64,1,w); v|=pk(id[0],65,3,w); for(int i=1;i<16;i++) v|=pk(id[i],64+i*4,4,w); z[w]|=v; } o=z;
}`;
function bc7(gl){
  const sh=(t,s)=>{const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))throw gl.getShaderInfoLog(x);return x;};
  const P=gl.createProgram(); gl.attachShader(P,sh(gl.VERTEX_SHADER,'#version 300 es\nvoid main(){gl_Position=vec4(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.,0,1);}')); gl.attachShader(P,sh(gl.FRAGMENT_SHADER,BC7FS)); gl.linkProgram(P); if(!gl.getProgramParameter(P,gl.LINK_STATUS))throw gl.getProgramInfoLog(P);
  const E=gl.getExtension('EXT_texture_compression_bptc'), F=E&&E.COMPRESSED_RGBA_BPTC_UNORM_EXT, fb=gl.createFramebuffer(), rt=gl.createTexture(), buf=gl.createBuffer(), u=n=>gl.getUniformLocation(P,n); let RW=0,RH=0,BS=0;
  return {F, put(src,lev,w,h,dst,dl,dy){            // src level lev, w x h texels, into dst level dl at row dy
    const bw=Math.ceil(w/4), bh=Math.ceil(h/4);
    if(RW<bw||RH<bh){RW=Math.max(RW,bw);RH=Math.max(RH,bh);gl.bindTexture(gl.TEXTURE_2D,rt);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA32UI,RW,RH,0,gl.RGBA_INTEGER,gl.UNSIGNED_INT,null);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST);}
    gl.bindFramebuffer(gl.FRAMEBUFFER,fb); gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,rt,0); gl.viewport(0,0,bw,bh); gl.disable(gl.BLEND); gl.useProgram(P); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D,src); gl.uniform1i(u('src'),0); gl.uniform1i(u('lev'),lev); gl.uniform2i(u('off'),0,0); gl.drawArrays(gl.TRIANGLES,0,3);
    const n=bw*bh*16; gl.bindBuffer(gl.PIXEL_PACK_BUFFER,buf); if(BS<n){BS=n;gl.bufferData(gl.PIXEL_PACK_BUFFER,n,gl.DYNAMIC_COPY);} gl.readPixels(0,0,bw,bh,gl.RGBA_INTEGER,gl.UNSIGNED_INT,0); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null);
    gl.bindFramebuffer(gl.FRAMEBUFFER,null); gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER,buf); gl.bindTexture(gl.TEXTURE_2D,dst); gl.compressedTexSubImage2D(gl.TEXTURE_2D,dl,0,dy,w,h,F,n,0); gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER,null);
  }};
}
if(typeof module!=='undefined')module.exports={bc7};
