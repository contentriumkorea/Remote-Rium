// One compositor for WKWebView, WebView2 and the private mobile page.
// The backing store always has host pixel dimensions. A transient, scaled
// motion frame never changes the mouse or touch coordinate system.
// WheelEvent deltas belong to the displayed surface. Read the mode before
// either delta. A native discrete line is 32 wire units (InputState.scroll);
// page units follow the visible image, excluding letterboxing and hidden pixels.
// A geometry read is only needed for pages, never for a high-rate trackpad.
function rrWheel(event,visibleSize){
  const mode=event.deltaMode,dx=event.deltaX,dy=event.deltaY;
  if((mode!==0&&mode!==1&&mode!==2)||!Number.isFinite(dx)||!Number.isFinite(dy)||(!dx&&!dy))return null;
  let w=1,h=1;
  if(mode===1)w=h=32;
  if(mode===2){
    const size=visibleSize();
    if(!Number.isFinite(size.width)||!Number.isFinite(size.height)||size.width<=0||size.height<=0)return null;
    w=Math.max(1,Math.round(size.width));h=Math.max(1,Math.round(size.height))
  }
  // Keep the same small-event limit; admit a full page on a 4K display.
  const limit=mode===2?4096:2000;
  const scaled=(delta,unit)=>Math.min(limit,Math.max(-limit,delta*unit));
  return {dx:scaled(dx,w),dy:scaled(dy,h),lines:mode===1}
}

function rrBox(bytes) {
  if(bytes[0]===255&&bytes[1]===216)return null;
  if(bytes.length<18||bytes[0]!==82||bytes[1]!==82||bytes[2]!==68||bytes[3]!==1)throw Error('frame');
  const u=i=>bytes[i]*256+bytes[i+1];
  const width=u(4),height=u(6),x=u(8),y=u(10),w=u(12),h=u(14),codec=bytes[16],scaled=bytes[17];
  const full=w===width&&h===height;
  if(Math.min(width,height)<2||Math.max(width,height)>4096||Math.min(width,height)>2400||
    !w||!h||x+w>width||y+h>height||![1,2,3,4].includes(codec)||scaled>3||
    (codec===2&&(scaled||w*h>524288))||(codec===1&&(scaled>1||scaled&&!full))||
    (codec>=3&&((width|height|x|y|w|h)&1||Math.min(w,h)<64||
     (full?scaled>1:scaled<2||Math.min(w,h)<128||w*h>width*height/2))))throw Error('bounds');
  return {width,height,x,y,w,h,codec,scaled:codec===1&&!!scaled,key:codec>=3&&!!(scaled&1),full}
}
function rrCheckSource(bytes,box){
  // Browser sessions lack the native Rust preflight, so also cap decoded
  // dimensions before invoking the browser's image decoder.
  const u=i=>bytes[i]*256+bytes[i+1];
  if(box?.codec===2){
    if(bytes.length<57||u(0)!==0x8950||u(2)!==0x4e47||u(4)!==0x0d0a||u(6)!==0x1a0a||
       u(8)!==0||u(10)!==13||u(12)!==0x4948||u(14)!==0x4452||
       u(16)!==0||u(18)!==box.w||u(20)!==0||u(22)!==box.h||bytes[24]!==8||
       ![2,6].includes(bytes[25])||bytes[28]!==0)throw Error('png');
    return
  }
  if(bytes.length<32||u(0)!==0xffd8||u(bytes.length-2)!==0xffd9)throw Error('jpeg');
  for(let i=2;i+10<bytes.length&&i<65536;){
    if(bytes[i]!==255)break;
    const m=bytes[i+1];
    if(m===255){i++;continue}
    const n=u(i+2);
    if(n<2||i+2+n>bytes.length)break;
    if(m>=192&&m<=194){
      if(n<8||bytes[i+4]!==8)break;
      rrDimensions(box,u(i+7),u(i+5));return
    }
    if(!(m>=224&&m<=239)&&![219,196,221,254].includes(m))break;
    i+=2+n
  }
  throw Error('jpeg size')
}
function rrDimensions(box,w,h){
  if(!w||!h||w>4096||h>4096)throw Error('size');
  if(box?.scaled){
    const ratio=Math.min(1,2560/Math.max(box.w,box.h),1600/Math.min(box.w,box.h));
    if(Math.abs(w-box.w*ratio)>.501||Math.abs(h-box.h*ratio)>.501)throw Error('preview')
  }else if(box?(w!==box.w||h!==box.h):w*h>4194304)throw Error('dimensions')
}
function rrPaint(canvas,image,box){
  const w=image.naturalWidth||image.width,h=image.naturalHeight||image.height;
  rrDimensions(box,w,h);
  const width=box?.width||w,height=box?.height||h;
  if(canvas.width!==width||canvas.height!==height){
    if(box&&!box.full)throw Error('missing base frame');
    canvas.width=width;canvas.height=height
  }
  const ctx=canvas.getContext('2d',{alpha:false});
  if(!ctx)throw Error('surface');
  if(box?.scaled){ctx.imageSmoothingEnabled=true;ctx.imageSmoothingQuality='high'}
  if(box)ctx.drawImage(image,box.x,box.y,box.w,box.h);
  else ctx.drawImage(image,0,0)
}
// Annex B with no frame reordering. Reject out-of-bounds sequence headers before
// passing compressed data to WebCodecs, including on a browser-only connection.
function rrSequence(nal,box){
  if(nal.length>4096)throw Error('sps');
  const hevc=box.codec===4;
  const data=new Uint8Array(nal.length);
  let size=0,at=0;
  for(let i=hevc?2:1;i<nal.length;i++){
    if(i>=2&&nal[i]===3&&!nal[i-1]&&!nal[i-2])continue;
    data[size++]=nal[i]
  }
  const bits=n=>{
    if(at+n>size*8)throw Error('truncated sps');
    let value=0;
    while(n-->0){value=value*2+((data[at>>3]>>(7-(at&7)))&1);at++}
    return value
  };
  const ue=()=>{
    let n=0;
    while(!bits(1)){if(++n>24)throw Error('range')}
    return (1<<n)-1+bits(n)
  };
  let width,height;
  if(hevc){
    bits(4);const layers=bits(3);bits(1);
    bits(3);const profile=bits(5);at+=88;
    if(layers||profile!==1||ue()>15||ue()!==1)throw Error('hevc profile');
    width=ue();height=ue()
  }else{
    const profile=bits(8);at+=16;
    if(![66,77,100].includes(profile)||ue()>31)throw Error('avc profile');
    if(profile===100){
      if(ue()!==1||ue()!==0||ue()!==0||bits(1)||bits(1))throw Error('avc format')
    }
    ue();const order=ue();
    if(order===0)ue();
    else if(order===1){bits(1);ue();ue();const n=ue();if(n>64)throw Error('order');for(let i=0;i<n;i++)ue()}
    else if(order!==2)throw Error('order');
    if(ue()>16)throw Error('buffers');
    bits(1);width=(ue()+1)*16;height=(ue()+1)*16;
    if(!bits(1))throw Error('interlaced');
    bits(1)
  }
  if(width>box.width+63||height>box.height+63)throw Error('coded size');
  if(bits(1)){width-=2*(ue()+ue());height-=2*(ue()+ue())}
  if(width!==box.width||height!==box.height)throw Error('video size')
}
function rrAccess(data,box){
  let i=0,n=0,vps=false,sps=false,pps=false,frame=false;
  const h=box.codec===4;
  function start(at){
    if(data[at]||data[at+1])return 0;
    if(data[at+2]===1)return 3;
    return !data[at+2]&&data[at+3]===1?4:0
  }
  while(i<data.length){
    const prefix=start(i);
    if(!prefix||++n>256)throw Error('unit');
    const a=i+prefix;
    if(a+(h?2:1)>=data.length||data[a]&128||(h&&!(data[a+1]&7)))throw Error('nal');
    const type=h?data[a]>>1:data[a]&31;
    i=a+1;
    while(i<data.length&&(data[i]!==0||!start(i)))i++;
    if(h&&type===32){if(vps||frame||!box.key||i-a>4096)throw Error('vps');vps=true}
    else if(type===(h?33:7)){
      if(sps||frame||!box.key)throw Error('sequence');
      rrSequence(data.subarray(a,i),box);sps=true
    }else if(type===(h?34:8)){
      if(pps||frame||!box.key||i-a>4096)throw Error('picture set');
      pps=true
    }else if(h?(type<=9||type>=16&&type<=21):(type===1||type===5)){
      if(box.key!==(h?type>=16:type===5))throw Error('sync');
      frame=true
    }else if(!(h?[35,39,40]:[6,9]).includes(type))throw Error('unit type')
  }
  if(!frame||(box.key&&(!sps||!pps||(h&&!vps))))throw Error('keyframe')
}
const rrSessions=new WeakMap();
function rrStop(canvas){
  const state=rrSessions.get(canvas);
  if(!state)return;
  rrSessions.delete(canvas);
  state.pending?.(false);
  try{state.decoder?.close()}catch{}
}
function rrConfig(box,id){
  const large=box.width*box.height>2073600;
  return {codec:id===4?'hvc1.1.6.L153.B0':large?'avc1.640034':'avc1.64002a',
    codedWidth:box.width,codedHeight:box.height,optimizeForLatency:true}
}
async function rrPropose(canvas,box,alive,choose){
  if(!choose||!box?.full||box.width%2||box.height%2||Math.min(box.width,box.height)<64||
     rrSessions.has(canvas)||typeof VideoDecoder!=='function'||typeof EncodedVideoChunk!=='function')return;
  const state={mode:'',stamp:0};
  rrSessions.set(canvas,state);
  const supports=async id=>{
    try{return (await VideoDecoder.isConfigSupported(rrConfig(box,id))).supported}catch{return false}
  };
  const [avc,hevc]=await Promise.all([supports(3),supports(4)]);
  if(avc&&alive()&&rrSessions.get(canvas)===state){
    state.mode=hevc?'both':'avc';choose(state.mode)
  }
}
function rrUnpack(text){
  if(Uint8Array.fromBase64)return Uint8Array.fromBase64(text);
  const raw=atob(text),bytes=new Uint8Array(raw.length);
  for(let i=0;i<raw.length;i++)bytes[i]=raw.charCodeAt(i);
  return bytes
}
async function rrVideo(canvas,box,data,alive,choose){
  const state=rrSessions.get(canvas);
  if(!state?.mode||state.mode==='avc'&&box.codec!==3)throw Error('unnegotiated');
  if(state.mode==='image')return alive(); // second picture may already be in flight
  const current=()=>alive()&&rrSessions.get(canvas)===state;
  const fail=()=>{
    if(!current()||state.mode==='image')return;
    state.mode='image';
    try{state.decoder?.close()}catch{}
    state.pending?.(false);
    choose('image')
  };
  try{
    if(canvas.width!==box.width||canvas.height!==box.height)throw Error('canvas');
    // Decoder dimensions describe the bitstream, not the desktop. The
    // compositor keeps the original canvas and all pointer coordinates.
    const coded={...box,width:box.w,height:box.h};
    rrAccess(data,coded);
    if(state.codec!==box.codec||!state.decoder||state.x!==box.x||state.y!==box.y||
       state.w!==box.w||state.h!==box.h){
      if(!box.key)throw Error('missing keyframe');
      const token={};state.decoderToken=token;
      state.decoder?.close();
      Object.assign(state,{codec:box.codec,x:box.x,y:box.y,w:box.w,h:box.h});
      state.decoder=new VideoDecoder({
        output(frame){
          try{
            if(!current()||state.mode==='image'||state.decoderToken!==token)return;
            const w=frame.displayWidth,h=frame.displayHeight;
            if(frame.timestamp!==state.stamp||w!==state.w||h!==state.h||
               state.x+w>canvas.width||state.y+h>canvas.height||
               frame.codedWidth>w+63||frame.codedHeight>h+63)throw Error('video');
            canvas.getContext('2d',{alpha:false}).drawImage(frame,state.x,state.y,w,h);
            state.pending?.(true)
          }catch{fail()}finally{frame.close()}
        },error(){if(state.decoderToken===token)fail()}
      });
      state.decoder.configure(rrConfig(coded,box.codec))
    }
    const ok=await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>state.pending?.(false),box.key?1500:750);
      state.pending=decoded=>{clearTimeout(timer);state.pending=null;resolve(decoded)};
      try{
        state.stamp+=16667;
        state.decoder.decode(new EncodedVideoChunk({type:box.key?'key':'delta',timestamp:state.stamp,data}))
      }catch(e){clearTimeout(timer);state.pending=null;reject(e)}
    });
    if(!ok)fail()
  }catch{fail()}
  return current()
}
async function rrDraw(canvas,packet,alive,choose) {
  const encoded=typeof packet==='string';
  if(!packet.length||packet.length>(encoded?5592408:4194304))throw Error('length');
  const first=encoded?Uint8Array.from(atob(packet.slice(0,24)),ch=>ch.charCodeAt(0)):packet;
  const box=rrBox(first);
  if(box?.codec>=3){
    const data=encoded?rrUnpack(packet.slice(24)):packet.subarray(18);
    return rrVideo(canvas,box,data,alive,choose)
  }
  const mime=box?.codec===2?'image/png':'image/jpeg';
  let image;
  if(encoded){
    // Native clients already validated the image header in the Rust adapter.
    image=new Image();image.src='data:'+mime+';base64,'+(box?packet.slice(24):packet);
    await image.decode()
  }else{
    const data=box?packet.subarray(18):packet;
    rrCheckSource(data,box);
    const blob=new Blob([data],{type:mime});
    if(window.createImageBitmap)image=await createImageBitmap(blob);
    else{
      const url=URL.createObjectURL(blob);
      try{image=new Image();image.src=url;await image.decode()}finally{URL.revokeObjectURL(url)}
    }
  }
  try{
    if(!alive())return false;
    rrPaint(canvas,image,box);
    rrPropose(canvas,box,alive,choose).catch(()=>{});
    return true
  }finally{image.close?.()}
}
