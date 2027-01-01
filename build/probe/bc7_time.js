/* Paste after bc7.js into a page of its own on the Mac: how long a picture of 8192 x 4096 takes from the decoded bitmap to a BC7 texture,
   a strip a frame, and how long the page stands still for it. bc7Time(url of a sheet) -> numbers. */
async function bc7Time(url,strips=16){
  const src=await createImageBitmap(await (await fetch(url)).blob(),{premultiplyAlpha:'none',colorSpaceConversion:'none'}), cv=document.createElement('canvas'); cv.width=1600; cv.height=900; document.body.appendChild(cv);
  const gl=cv.getContext('webgl2'), e=bc7(gl), W=8192, H=4096, SH=H/strips, out={F:e.F,page:[],gpu:[],frame:[]}; if(!e.F)return 'no BPTC';
  const big=await createImageBitmap(src,{resizeWidth:W,resizeHeight:H,premultiplyAlpha:'none',colorSpaceConversion:'none'});
  const s=gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D,s); gl.texStorage2D(gl.TEXTURE_2D,3,gl.RGBA8,W,SH); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE);
  const d=gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D,d); gl.texStorage2D(gl.TEXTURE_2D,3,e.F,W,H);
  let last=performance.now();
  for(let k=0;k<strips*3;k++){ const i=k%strips, st=await createImageBitmap(big,0,i*SH,W,SH,{premultiplyAlpha:'none',colorSpaceConversion:'none'});
    await new Promise(requestAnimationFrame); const t=performance.now(); out.frame.push(t-last); last=t;
    gl.bindTexture(gl.TEXTURE_2D,s); gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,gl.RGBA,gl.UNSIGNED_BYTE,st); gl.generateMipmap(gl.TEXTURE_2D); for(let l=0;l<3;l++)e.put(s,l,W>>l,SH>>l,d,l,(i*SH)>>l); st.close();
    gl.flush(); out.page.push(performance.now()-t); const f=gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE,0), t1=performance.now(); while(gl.clientWaitSync(f,0,0)===gl.TIMEOUT_EXPIRED)await new Promise(r=>setTimeout(r,1)); out.gpu.push(performance.now()-t1); }
  const q=a=>{a=a.slice().sort((x,y)=>x-y);return [a[a.length>>1],a[Math.floor(a.length*0.95)],a[a.length-1]].map(x=>+x.toFixed(1));}; out.err=gl.getError(); for(const k of ['page','gpu','frame'])out[k]=q(out[k]); return out;
}
