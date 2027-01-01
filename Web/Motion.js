// Local WebView2 hardware encoder. This document has no network, navigation,
// microphone, audio or input bridge. Only one read-only picture can be pending.
(() => {
  'use strict';
  const view=window.chrome?.webview;
  if(!view||window!==top||location.href!=='https://encoder.remoterium.invalid/')return;
  let encoder=null,timestamp=0,rate=0,lastW=0,lastH=0,pending=false,failed=false;
  function stop(){
    if(failed)return;
    failed=true;pending=false;
    try{encoder?.close()}catch{}
    view.postMessage('unavailable')
  }
  function output(chunk){
    if(!pending||failed)return;
    try{
      if(chunk.timestamp!==timestamp||chunk.byteLength<6||chunk.byteLength>4194286)throw Error('size');
      const data=new Uint8Array(chunk.byteLength);
      chunk.copyTo(data);
      let base64='';
      if(data.toBase64)base64=data.toBase64();
      else{
        let binary='';
        for(let at=0;at<data.length;at+=24576)binary+=String.fromCharCode(...data.subarray(at,at+24576));
        base64=btoa(binary)
      }
      pending=false;view.postMessage((chunk.type==='key'?'K':'D')+base64)
    }catch{stop()}
  }
  view.addEventListener('sharedbufferreceived',async e=>{
    let memory=null,frame=null;
    try{
      memory=e.getBuffer();
      const {width,height,refresh,reduced}=e.additionalData;
      if(failed||pending||!Number.isInteger(width)||!Number.isInteger(height)||(width|height)&1||
         Math.min(width,height)<64||Math.max(width,height)>4096||Math.min(width,height)>2400||
         memory.byteLength!==width*height*4)throw Error('frame');
      pending=true;
      const bitrate=Math.max(2500000,Math.min(50000000,width*height*(reduced?2:6)));
      const configure=!encoder||rate!==bitrate||lastW!==width||lastH!==height;
      if(configure){
        const options={codec:width*height>2073600?'avc1.640034':'avc1.64002a',
          avc:{format:'annexb'},width,height,bitrate,framerate:60,
          hardwareAcceleration:'prefer-hardware',latencyMode:'realtime'};
        if(!encoder){
          if(!(await VideoEncoder.isConfigSupported(options)).supported)throw Error('codec');
          encoder=new VideoEncoder({output,error:stop})
        }
        encoder.configure(options);rate=bitrate;lastW=width;lastH=height
      }
      timestamp+=16667;
      frame=new VideoFrame(new Uint8Array(memory),{format:'BGRX',codedWidth:width,codedHeight:height,timestamp});
      encoder.encode(frame,{keyFrame:refresh||configure});
    }catch{stop()}
    finally{frame?.close();if(memory)view.releaseBuffer(memory)}
  });
  window.addEventListener('pagehide',()=>{failed=true;try{encoder?.close()}catch{}});
  if(typeof VideoEncoder==='function'&&typeof VideoFrame==='function')view.postMessage('ready');
  else stop()
})();
