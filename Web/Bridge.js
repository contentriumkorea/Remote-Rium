/* Installed only in the session WebView. A private WKContentWorld on macOS,
   a closure bound to the foreground WebView2 controller on Windows. */
(() => {
  'use strict';
  const win=typeof rrWindowsClient==='undefined'?null:rrWindowsClient;
  if (window !== top || (!win && window.rrSession)) return;
  const status = win?.status || window.webkit?.messageHandlers?.session;
  if (!status) return;
  const $ = id => document.getElementById(id);
  const lab = location.protocol === 'about:' && !!$('rrLab');
  const native = (location.protocol === 'about:' ||
                  (win && location.href === 'https://viewer.remoterium.invalid/')) && !!$('rrPeer');
  /* ##RIUM_DISPLAY## */
  let painted = false;
  async function displayPicture(encoded) {
    if (!native || typeof encoded!=='string' || encoded.length>5592408) return false;
    try {
      if(!await rrDraw($('screen'),encoded,()=>!disposed,videoMode=>status.postMessage({videoMode})))return false;
      $('connection').hidden=true;
      if(!painted){
        painted=true;report(true);
        // A host can deliver its first audio packet just before the first picture.
        const first=firstSound;firstSound=null;
        if(first)audio(first)
      }
      layoutView();
      return true
    } catch {return false}
  }
  // Session-local playback from the host. There is no microphone, output capture or
  // reverse media channel here. Keep only one packet until a picture is visible.
  let soundContext,nextSound=0,firstSound=null,resuming=false,disposed=false;
  function resumePlayback(){
    const ctx=soundContext;
    if(disposed||!ctx||resuming||!['interrupted','suspended'].includes(ctx.state))return;
    resuming=true;
    try{Promise.resolve(ctx.resume()).catch(()=>{}).finally(()=>{resuming=false})}
    catch{resuming=false}
  }
  function audio(packet) {
    if(!native||disposed||typeof packet!=='string'||!packet.length||packet.length>65536)return;
    if(!painted){firstSound=packet;return}
    try {
      const s=atob(packet), frames=s.length/4;
      if(!Number.isInteger(frames)||frames<1)return;
      const context=soundContext ||= new AudioContext({latencyHint:'interactive',sampleRate:48000});
      if(context.state==='closed'){soundContext=null;nextSound=0;return}
      // Schedule the first packet even while the device wakes. The clock does
      // not advance while suspended, so the same bounded queue also applies.
      resumePlayback();
      const now=context.currentTime;
      if(nextSound>now+0.24)return;
      const buffer=context.createBuffer(2,frames,48000);
      for(let ch=0;ch<2;ch++){
        const samples=buffer.getChannelData(ch);
        for(let i=0;i<frames;i++){
          const k=i*4+ch*2,n=s.charCodeAt(k)|(s.charCodeAt(k+1)<<8);
          samples[i]=(n>32767?n-65536:n)/32768;
        }
      }
      const src=context.createBufferSource();
      src.buffer=buffer;src.connect(context.destination);
      if(nextSound<now+.005)nextSound=now+.065;
      src.start(nextSound);nextSound+=frames/48000
    }catch{/* Keep viewing when this machine has no working output device. */}
  }
  if(native) {
    document.addEventListener('visibilitychange',resumePlayback);
    window.addEventListener('pagehide',()=>{
      disposed=true;firstSound=null;rrStop($('screen'));
      const context=soundContext;soundContext=null;
      if(context)context.close().catch(()=>{})
    },{once:true});
    if(win)win.display(displayPicture,audio,setView);
    else {window.rrDisplay=displayPicture;window.rrAudio=audio}
    status.postMessage({viewer:true})
  }
  let sending = false, locked = false, pointer, lastReady, lastPost = 0, down = new Set(), buttons = new Set();
  let lastXY = {clientX:0,clientY:0}, cumulativeScale = 1, pinching = false;
  const bits = [1,4,2,8,16];
  const isReady = () => {
    if (!$('stage')) return false;
    if (lab) return true;
    if (native) return painted && !document.hidden;
    if (document.hidden || $('panel')?.open) return false;
    const v = $('screen');
    return !!(v && $('connection')?.hidden && v.videoWidth > 0 && v.readyState >= 2 && !v.paused && !v.ended);
  };
  const display = () => {
    const r = $('stage').getBoundingClientRect(), v = $('screen');
    const width=native?v?.width:v?.videoWidth, height=native?v?.height:v?.videoHeight;
    if (lab || !width || !height) return r;
    const p = v.getBoundingClientRect(), aspect = width / height;
    if (p.width < 1 || p.height < 1) return r;
    const fit=getComputedStyle(v).objectFit;
    const w = fit==='contain' ? Math.min(p.width,p.height*aspect) : p.width;
    const h = fit==='contain' ? Math.min(p.height,p.width/aspect) : p.height;
    return {left:p.left+(p.width-w)/2,top:p.top+(p.height-h)/2,width:w,height:h};
  };
  // Zoom is presentation-only. Keep the canvas backing pixels, video size and
  // input protocol untouched. Modes 0..3 are fit, 1.5x fit, 2x fit and 1:1 CSS.
  let zoom=0, viewWidth=0, viewHeight=0, sourceWidth=0, sourceHeight=0;
  let panFrame=0, edgeAt=0, focusX=.5, focusY=.5;
  const bound=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
  function stopPan(){if(panFrame)cancelAnimationFrame(panFrame);panFrame=0}
  function placeView(x,y,w,h,remember=true){
    const v=$('screen');
    const offset=(pos,size,span)=>size<=span?(span-size)/2:bound(pos,span-size,0);
    const left=offset(x,w,viewWidth),top=offset(y,h,viewHeight);
    if(remember){
      focusX=(viewWidth/2-left)/w;focusY=(viewHeight/2-top)/h
    }
    v.style.left=Math.round(left)+'px';
    v.style.top=Math.round(top)+'px';
  }
  function layoutView(force=false){
    if(!native||!painted||disposed)return;
    const v=$('screen'), stage=$('stage');
    if(!force&&v.width===sourceWidth&&v.height===sourceHeight)return;
    const w=stage.clientWidth,h=stage.clientHeight;
    if(w<1||h<1)return;
    stopPan();
    // Keep the unrounded focus across changes. Reconstructing it from the
    // last rounded CSS rectangle would drift when switching scale or display.
    viewWidth=w;viewHeight=h;sourceWidth=v.width;sourceHeight=v.height;
    if(zoom===0){
      focusX=focusY=.5;
      for(const key of ['width','height','left','top','objectFit','position'])v.style[key]='';
    }else{
      const ratio=zoom===3?1:Math.min(w/v.width,h/v.height)*(zoom===1?1.5:2);
      const dw=Math.max(1,Math.round(v.width*ratio)),dh=Math.max(1,Math.round(v.height*ratio));
      Object.assign(v.style,{position:'absolute',objectFit:'fill',width:dw+'px',height:dh+'px'});
      placeView(w/2-focusX*dw,h/2-focusY*dh,dw,dh,false)
    }
    if(pointer&&locked)coords(lastLocked)
  }
  function setView(value){
    if(!native||!painted||disposed||!Number.isInteger(value)||value<0||value>3||pressedButtons.size)return false;
    zoom=value;layoutView(true);return true
  }
  if(native){
    window.addEventListener('resize',()=>layoutView(true));
    window.addEventListener('pagehide',stopPan);
    document.documentElement.addEventListener('mouseleave',stopPan);
    if(!win)window.rrSetView=setView
  }
  // Move only within the image. Keep the fixed pointer visible, including
  // when the user resizes a magnified window while pointer lock is active.
  let lastLocked={x:.5,y:.5};
  function revealPoint(f,r){
    const shift=(q,start,span,room)=>{
      if(span<=room)return start;
      const at=start+q*(span-1),pad=Math.min(28,room/4);
      return start+bound(at,pad,room-1-pad)-at
    };
    placeView(shift(f.x,r.left,r.width,viewWidth),shift(f.y,r.top,r.height,viewHeight),r.width,r.height);
    return display()
  }
  // Panning follows the active foreground viewer's own pointer. A mode
  // change, focus loss or leaving the stage cancels movement immediately.
  function followEdge(f){
    if(!native||!zoom||locked)return;
    if(f.kind!=='mousemove'){stopPan();return}
    if(panFrame)return;
    const speed=(p,span)=>bound((26-p)/26,0,1)-bound((p-span+27)/26,0,1);
    edgeAt=performance.now();
    const tick=now=>{
      panFrame=0;
      if(!sending||!zoom||locked||disposed||!isReady()||!document.hasFocus())return;
      const {clientX:x,clientY:y}=lastXY;
      const r=display(),vx=speed(x,viewWidth),vy=speed(y,viewHeight);
      if((!vx&&!vy)||x<r.left||x>=r.left+r.width||y<r.top||y>=r.top+r.height)return;
      const dt=bound(now-edgeAt,4,36);edgeAt=now;
      const distance=dt*1.3;
      placeView(r.left+vx*distance,r.top+vy*distance,r.width,r.height);
      const a=display();
      if(r.left===a.left&&r.top===a.top)return;
      status.postMessage({commandID,wire:[{kind:'mousemove',
        x:bound((x-a.left)/Math.max(1,a.width-1),0,1),
        y:bound((y-a.top)/Math.max(1,a.height-1),0,1)}]});
      panFrame=requestAnimationFrame(tick)
    };
    panFrame=requestAnimationFrame(tick)
  }
  function report(force=false) {
    const ready = isReady(), now = performance.now();
    if (!ready && sending) release();
    if (force || ready !== lastReady || now-lastPost > 1000) {
      lastReady = ready;lastPost=now;
      const needsCode=!!(!lab && $('authForm') && !$('authForm').hidden && !$('connection')?.hidden);
      status.postMessage({ready,sending,needsCode,waitingForUser:!!($('panel')?.open || document.hidden || (!$('connection')?.hidden && $('connection')?.classList.contains('failed')))});
    }
  }
  function opts(mods) {
    return {bubbles:true,cancelable:true,view:window,composed:true,
      shiftKey:!!(mods&1),ctrlKey:!!(mods&2),altKey:!!(mods&4),metaKey:!!(mods&8),
      modifierCapsLock:!!(mods&16),modifierFn:down.has('Fn')};
  }
  function key(f) {
    const name=f.code, on=f.kind==='keydown';
    if (on) down.add(name); else down.delete(name);
    const modifier=name.match(/^(Shift|Control|Meta|Alt)(Right|Left)$/);
    const k = modifier ? modifier[1] : name==='Space' ? ' ' :
      /^Key[A-Z]$/.test(name) ? name.slice(3).toLowerCase() :
      /^Digit[0-9]$/.test(name) ? name.slice(5) : name;
    const init={...opts(f.mods),key:k,code:name,repeat:!!f.repeat,
       location:modifier ? (modifier[2]==='Right'?2:1) : name.startsWith('Numpad') ? 3:0};
    const event = new KeyboardEvent(f.kind,init);
    // WebKit versions vary in support for the nonstandard lock/Fn init fields.
    if (event.getModifierState('CapsLock') !== !!(f.mods&16)) {
      const get = event.getModifierState.bind(event);
      Object.defineProperty(event,'getModifierState',{value:mod=>mod==='CapsLock'?!!(f.mods&16):get(mod)});
    }
    $('stage')?.dispatchEvent(event);
  }
  function coords(f) {
    if (!Number.isFinite(f.x)||!Number.isFinite(f.y)) return lastXY;
    let r=locked?display():{left:0,top:0,width:innerWidth,height:innerHeight};
    if(native&&locked){
      lastLocked={x:f.x,y:f.y};
      if(zoom)r=revealPoint(f,r)
    }
    lastXY = {clientX:Math.max(0,Math.min(innerWidth-1,r.left+f.x*Math.max(0,r.width-1))),
              clientY:Math.max(0,Math.min(innerHeight-1,r.top+f.y*Math.max(0,r.height-1)))};
    if (pointer) pointer.style.transform='translate3d('+lastXY.clientX+'px,'+lastXY.clientY+'px,0)';
    return lastXY;
  }
  function mouse(f) {
    if (f.kind==='mousedown') buttons.add(f.button);
    if (f.kind==='mouseup') buttons.delete(f.button);
    const o={...opts(f.mods),...coords(f),buttons:f.buttons||0,button:f.button||0,detail:f.clicks||0};
    let e;
    if(f.kind==='wheel') {
      e=new WheelEvent('wheel',{...o,deltaMode:0,deltaX:f.dx,deltaY:f.dy});
      // Only the Windows input lab needs the native distinction between a
      // touchpad's synthetic Ctrl+wheel and a physically held Control key.
      if(win&&lab&&f.pinch)Object.defineProperty(e,'rrPinch',{value:true});
    } else if(f.kind.startsWith('gesture')) {
      pinching=f.kind!=='gestureend';
      cumulativeScale=f.kind==='gesturestart'?1:Math.min(1000,Math.max(.01,cumulativeScale*(1+(f.amount||0))));
      e=new MouseEvent(f.kind,{...o,detail:Math.round(cumulativeScale*1000000)});
      if(win)Object.defineProperty(e,'scale',{value:cumulativeScale});
    } else e=new MouseEvent(f.kind,o);
    $('stage')?.dispatchEvent(e);
  }
  // Keep the physical stream intact except for a user-selected, unmodified
  // language tap. A mouse chord or second key commits the pending modifier first.
  // Tag every trip through the asynchronous view, including timer callbacks.
  // An OFF -> ON transition must not revive a queued key from the previous mode.
  let commandID=0, languageKeys=0, delayed, tapTimer=0, prefixTimer=0;
  const prefix=[];
  const physical=new Set(), pressedButtons=new Set(), translated=new Set();
  function clearKeyboard(){
    clearTimeout(tapTimer);clearTimeout(prefixTimer);prefix.length=0;
    delayed=null;languageKeys=0;
    physical.clear();pressedButtons.clear();translated.clear()
  }
  function commitTap(out) {
    if(prefix.length){clearTimeout(prefixTimer);out.push(...prefix.splice(0))}
    if(!delayed)return;
    clearTimeout(tapTimer);
    out.push(delayed);delayed=null
  }
  function language(out,shift=[]) {
    for(const code of shift)out.push({kind:'keyup',code});
    out.push({kind:'keydown',code:'Lang1',korean:true},{kind:'keyup',code:'Lang1',korean:true});
    for(const code of shift)out.push({kind:'keydown',code});
  }
  function route(f,out) {
    const name=f.code,press=f.kind==='keydown',up=f.kind==='keyup';
    if(name==='CapsLock' && ((press && (f.repeat||physical.has(name))) || (up&&!physical.has(name))))return;
    if(delayed && up && name===delayed.code && (name==='AltRight'||name==='F18')) {
      clearTimeout(tapTimer);delayed=null;
      physical.delete(name);language(out);return
    }
    // Briefly keep the exact local toggle prefix together. A real chord, mouse
    // press or release flushes it immediately, in the original physical order.
    if(press&&!f.repeat&&!physical.has(name)&&!pressedButtons.size&&
       /^(Shift|Control)(Left|Right)$/.test(name)&&
       (!physical.size||physical.size===1&&(f.mods&15)===3&&
         [...physical].every(k=>/^(Shift|Control)(Left|Right)$/.test(k)))){
      physical.add(name);prefix.push(f);clearTimeout(prefixTimer);
      prefixTimer=setTimeout(()=>{
        const held=prefix.splice(0);
        if(held.length&&sending&&isReady())status.postMessage({commandID,wire:held})
      },physical.size===2?180:95);
      return
    }
    if(press||up||f.kind==='mousedown'||f.kind==='mouseup'||f.kind==='wheel'||
       f.kind.startsWith('gesture')||(f.kind==='mousemove'&&f.buttons))commitTap(out);
    if(f.kind==='mousedown')pressedButtons.add(f.button);
    if(f.kind==='mouseup')pressedButtons.delete(f.button);
    if(!press&&!up){out.push(f);return}
    if(translated.has(name)){
      if(up){translated.delete(name);physical.delete(name)}
      return
    }
    const first=press&&!f.repeat&&!physical.has(name);
    const alone=first&&!physical.size&&!pressedButtons.size;
    if(press)physical.add(name);else physical.delete(name);
    // Korean dedicated keys can arrive without a matching keyup on Windows.
    if(name==='Lang1' && (win || languageKeys!==0) && (f.mods&15)===0){
      if(press&&!f.repeat)language(out);
      physical.delete(name);return
    }
    if(alone&&((name==='AltRight'&&(languageKeys&1))||(name==='F18'&&(languageKeys&2)))){
      delayed=f;
      tapTimer=setTimeout(()=>{
        if(!delayed)return;
        const held=delayed;delayed=null;
        if(sending&&isReady())status.postMessage({commandID,wire:[held]})
      },280);
      return
    }
    if(first && !pressedButtons.size){
      if(alone && name==='CapsLock' && (languageKeys&4)) {
        translated.add(name);language(out);return
      }
      if(name==='Space' && (languageKeys&8) && (f.mods&15)===1 &&
         [...physical].every(k=>k==='Space'||k==='ShiftLeft'||k==='ShiftRight')) {
        translated.add(name);
        language(out,[...physical].filter(k=>k!=='Space'));return
      }
    }
    out.push(f)
  }
  function release() {
    stopPan();clearKeyboard();
    if(!sending)return;
    sending=false;
    if(native)status.postMessage({commandID,wire:[{kind:'end'}]});
    if(pinching)mouse({kind:'gestureend',mods:0});
    for(const b of [...buttons].reverse()) {
      const mask=[...buttons].reduce((a,n)=>a|(bits[n]||0),0)&~bits[b];
      mouse({kind:'mouseup',button:b,buttons:mask,mods:0});
    }
    for(const code of [...down].reverse()) key({kind:'keyup',code,mods:0});
    buttons.clear();down.clear();
    locked=false;pointer?.remove();pointer=null;
    document.getElementById('rrHideTools')?.remove();
    window.dispatchEvent(new Event('blur'));
  }
  function begin(lock) {
    if(!isReady()) return false;
    release();
    sending=true;locked=lock;
    if (!lab) {
      const sheet=document.createElement('style');sheet.id='rrHideTools';
      sheet.textContent='#toolbar,#revealBar{visibility:hidden!important;pointer-events:none!important}';
      document.documentElement.appendChild(sheet);
    }
    $('stage').focus({preventScroll:true});
    if (locked) {
      pointer=document.createElement('div');
      pointer.setAttribute('aria-hidden','true');
      pointer.style.cssText='pointer-events:none;position:fixed;left:0;top:0;width:13px;height:13px;z-index:2147483646;border:2px solid #9ff4d3;background:#0e282888;box-shadow:0 0 0 1.5px #132c2b;border-radius:50%;margin:-7px;';
      document.documentElement.appendChild(pointer);coords({x:.5,y:.5});
    }
    return true;
  }
  function remote(frames) {
    if(frames.some(e=>e.kind==='end') && !frames.some(e=>e.kind==='begin')){
      release();return false
    }
    const pending=[];
    function flush(){while(pending.length)status.postMessage({commandID,wire:pending.splice(0,128)})}
    let area=display();
    const clamp=n=>Math.min(1,Math.max(0,n));
    for(const f of frames) {
      if(f.kind==='end'){flush();release();continue}
      if(f.kind==='begin'){
        flush();if(!begin(f.lock))break;
        commandID=Number.isSafeInteger(f.commandID)?f.commandID:0;
        languageKeys=(f.languageKeys|0)&15;
        pending.push({kind:'begin',caps:!!f.caps&&!(languageKeys&4)});continue
      }
      if(!sending||!isReady()){flush();release();break}
      if(Number.isFinite(f.x)&&Number.isFinite(f.y)){
        const {clientX,clientY}=coords(f);
        if(zoom){
          if(locked)area=display();else followEdge(f)
        }
        const x=(clientX-area.left)/Math.max(1,area.width-1),y=(clientY-area.top)/Math.max(1,area.height-1);
        // Test the painted rectangle before normalizing to the last addressable
        // pixel. At fractional scales a valid last row can normalize past 1.
        const outside=clientX<area.left||clientX>=area.left+area.width||
                      clientY<area.top||clientY>=area.top+area.height;
        if(f.kind==='mouseup'&&!pressedButtons.has(f.button))continue;
        if(outside&&(f.kind==='mousedown'||f.kind==='wheel'||f.kind==='gesturechange'||
           (f.kind==='mousemove'&&!pressedButtons.size)))continue;
        route({...f,x:clamp(x),y:clamp(y)},pending)
      }else route(f,pending)
    }
    flush();
    return sending
  }
  const accept = frames => {
    if(native)return remote(frames);
    for(const f of frames){
      if(f.kind==='end'){release();continue}
      if(f.kind==='begin'){if(!begin(f.lock)) break;continue}
      if(!sending||!isReady()){release();break}
      if(f.kind==='keydown'||f.kind==='keyup')key(f);
      else if(f.kind==='mousemove'||f.kind==='mousedown'||f.kind==='mouseup'||f.kind==='wheel'||/^gesture(start|change|end)$/.test(f.kind))mouse(f);
    }
    return sending;
  };
  if(win)win.bind(accept,e=>rrWheel(e,()=>{
    const image=display(),stage=$('stage');
    return {width:Math.min(stage.clientWidth,image.width),height:Math.min(stage.clientHeight,image.height)}
  }));else window.rrSession=accept;
  if(lab)$('backToList')?.addEventListener('click',()=>{
    if(!sending)status.postMessage({labDone:true})
  });
  // Only the native adapter forwards trusted viewer events. Suppress duplicate DOM actions.
  const stop=e=>{e.preventDefault();e.stopImmediatePropagation()};
  for(const t of ['keydown','keyup','keypress','paste','copy','cut']){
    window.addEventListener(t,e=>{
      if(!e.isTrusted)return;
      if(lab && !sending && (e.target?.id==='backToList' || e.key==='Tab'))return;
      if(e.target?.matches?.('input,textarea,select,[contenteditable=true]') && !sending && e.target.id!=='softKeyboard')return;
      if($('stage')) stop(e);
    },true);
  }
  for(const t of ['mousedown','mouseup','mousemove','pointerdown','pointermove','pointerup','wheel','contextmenu','dragenter','dragover','drop','gesturestart','gesturechange','gestureend']){
    window.addEventListener(t,e=>{
      if(!e.isTrusted||!$('stage'))return;
      if(lab && !sending && e.target?.id==='backToList')return;
      if(sending || $('stage').contains(e.target) || (t==='mouseup' && !sending) || t==='drop')stop(e);
    },{capture:true,passive:false});
  }
  window.addEventListener('blur',e=>{if(e.isTrusted && e.target===window){release();status.postMessage({detached:true})}},true);
  window.addEventListener('pagehide',()=>{release();status.postMessage({detached:true,ready:false})});
  document.addEventListener('visibilitychange',()=>report(true));
  setInterval(()=>report(),220);
  report(true);
})();
