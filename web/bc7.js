/* THE WORLD PICTURE PACKED ON THE CARD (3.51, README §5.48). A picture of 8192 x 4096 is 179 MB on the card as plain RGBA with
   its smaller copies, four times today's. BC7 holds it in 45. Nothing has to be packed beforehand and no file grows: the page
   decodes the AVIF as always and hands it over a strip at a time; a shader works out the 16 bytes of every 4 x 4 block (mode 6:
   one line through the colours, sixteen steps) into an integer target, a pixel buffer carries them into the compressed
   texture, and nothing is read by the page. Mean error 0.5 of 255. */
(function(root){
'use strict';
const VS='#version 300 es\nvoid main(){gl_Position=vec4(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.,0,1);}';
const FS=`#version 300 es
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
const LEVELS=7;      // down to 128 x 64, a strip's smallest copy being one row of blocks; the globe is never smaller than that
function make(gl){
  const E=gl.getExtension('EXT_texture_compression_bptc'); if(!E||gl.getParameter(gl.MAX_TEXTURE_SIZE)<8192)return null;
  const F=E.COMPRESSED_RGBA_BPTC_UNORM_EXT, sh=(t,s)=>{const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);return x;};
  const P=gl.createProgram(), v=sh(gl.VERTEX_SHADER,VS), f=sh(gl.FRAGMENT_SHADER,FS); gl.attachShader(P,v); gl.attachShader(P,f); gl.linkProgram(P); gl.deleteShader(v); gl.deleteShader(f);
  let U=null, src=null, sw=0, shh=0, rt=null, fb=null, buf=null, vao=null, bad=false;
  const near=()=>{gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST);};
  function room(w,h){
    if(!U){ if(!gl.getProgramParameter(P,gl.LINK_STATUS)){bad=true;return false;} U={src:gl.getUniformLocation(P,'src'),lev:gl.getUniformLocation(P,'lev'),off:gl.getUniformLocation(P,'off')}; }
    if(src&&sw===w&&shh===h)return true; free(true);
    sw=w; shh=h; vao=gl.createVertexArray(); fb=gl.createFramebuffer(); buf=gl.createBuffer(); gl.activeTexture(gl.TEXTURE0);
    src=gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D,src); gl.texStorage2D(gl.TEXTURE_2D,LEVELS,gl.RGBA8,w,h);
    rt=gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D,rt); gl.texStorage2D(gl.TEXTURE_2D,1,gl.RGBA32UI,w>>2,h>>2); near();
    gl.bindFramebuffer(gl.FRAMEBUFFER,fb); gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,rt,0);
    bad=gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE; gl.bindFramebuffer(gl.FRAMEBUFFER,null);
    gl.bindBuffer(gl.PIXEL_PACK_BUFFER,buf); gl.bufferData(gl.PIXEL_PACK_BUFFER,w*h,gl.STREAM_COPY); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null);
    return !bad;
  }
  function free(keep){ if(src){gl.deleteTexture(src);gl.deleteTexture(rt);gl.deleteFramebuffer(fb);gl.deleteBuffer(buf);gl.deleteVertexArray(vao);src=null;} if(!keep)gl.deleteProgram(P); }
  return {
    /* the strips can be packed when this is asked first; the program links meanwhile without holding the page */
    get ok(){return !bad;},
    begin(w,h,aniso){ const t=gl.createTexture(); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D,t); gl.texStorage2D(gl.TEXTURE_2D,LEVELS,F,w,h);
      const p=(k,x)=>gl.texParameteri(gl.TEXTURE_2D,k,x); p(gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR); p(gl.TEXTURE_MAG_FILTER,gl.LINEAR); p(gl.TEXTURE_WRAP_S,gl.REPEAT); p(gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE); p(gl.TEXTURE_MAX_LEVEL,LEVELS-1);
      const A=gl.getExtension('EXT_texture_filter_anisotropic'); if(A)gl.texParameterf(gl.TEXTURE_2D,A.TEXTURE_MAX_ANISOTROPY_EXT,aniso||1); return t; },
    /* one strip of the picture, its rows from y0 on; the strip's height a power of two and at least 256. The caller resets three.js after. */
    strip(t,bm,y0){ const w=bm.width, h=bm.height; if(!room(w,h))return false;
      gl.activeTexture(gl.TEXTURE0); gl.bindSampler(0,null); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL,false); gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,false); gl.pixelStorei(gl.UNPACK_ALIGNMENT,4); gl.pixelStorei(gl.PACK_ALIGNMENT,4);
      gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER,null); gl.bindTexture(gl.TEXTURE_2D,src); gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,gl.RGBA,gl.UNSIGNED_BYTE,bm); gl.generateMipmap(gl.TEXTURE_2D);
      gl.disable(gl.BLEND); gl.disable(gl.DEPTH_TEST); gl.disable(gl.SCISSOR_TEST); gl.disable(gl.CULL_FACE); gl.disable(gl.STENCIL_TEST); gl.colorMask(true,true,true,true); gl.useProgram(P); gl.bindVertexArray(vao); gl.uniform1i(U.src,0); gl.uniform2i(U.off,0,0);
      for(let l=0;l<LEVELS;l++){ const lw=w>>l, lh=h>>l, bw=lw>>2, bh=lh>>2, n=bw*bh*16;
        gl.bindFramebuffer(gl.FRAMEBUFFER,fb); gl.viewport(0,0,bw,bh); gl.bindTexture(gl.TEXTURE_2D,src); gl.uniform1i(U.lev,l); gl.drawArrays(gl.TRIANGLES,0,3);
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER,buf); gl.readPixels(0,0,bw,bh,gl.RGBA_INTEGER,gl.UNSIGNED_INT,0); gl.bindBuffer(gl.PIXEL_PACK_BUFFER,null); gl.bindFramebuffer(gl.FRAMEBUFFER,null);
        gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER,buf); gl.bindTexture(gl.TEXTURE_2D,t); gl.compressedTexSubImage2D(gl.TEXTURE_2D,l,0,y0>>l,lw,lh,F,n,0); gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER,null); }
      gl.bindVertexArray(null); return true; },
    drop(t){gl.deleteTexture(t);}, free:()=>free(false)
  };
}
root.TectonicPack={make,LEVELS}; if(typeof module!=='undefined')module.exports={make,LEVELS};
})(typeof window!=='undefined'?window:globalThis);
