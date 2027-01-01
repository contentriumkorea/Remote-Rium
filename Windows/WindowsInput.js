/* One private closure per WebView2 session. Only use input directed at this foreground page. */
(() => {
  'use strict';
  if (window !== window.top || !window.chrome?.webview) return;
  const view=window.chrome.webview, notify=view.postMessage.bind(view);
  const send=event=>notify({...event,tag:'##RIUM_TOKEN##'});
  let accepting=false, command=false, toggling=false, ready=false, haveLock=false, deliver, wheelDelta, display, audio, setView, message, timer;
  const preferLock=!!##RIUM_LOCK##;
  const rrWindowsClient={
    status:{postMessage(m){
      if(typeof m.ready==='boolean')ready=m.ready;
      if(m.detached||m.ready===false)disarm();
      send({op:'state',...m})
    }},
    bind(f,delta){deliver=f;wheelDelta=delta},display(f,sound,zoom){display=f;audio=sound;setView=zoom}
  };
  const stop=e=>{e.preventDefault();e.stopImmediatePropagation()};
  const awake=()=>document.hasFocus()&&!document.hidden;
  // The lab remains opt-in. The live viewer accepts focused ordinary input as
  // soon as the first picture is visible, including mouse movement before a press.
  const directsInput=()=>ready&&awake()&&(accepting||document.body?.id==='rrPeer');
  function disarm(){
    accepting=false;
    command=false;
    haveLock=false;
    if(document.pointerLockElement)document.exitPointerLock();
  }
  function toast(on){
    clearTimeout(timer);
    if(!message) {
      message=document.createElement('div');
      message.setAttribute('role','status');
      message.style.cssText='pointer-events:none;position:fixed;z-index:2147483647;top:22px;left:50%;transform:translateX(-50%);background:#151517ec;border-radius:20px;width:164px;height:36px;text-align:center;font:600 14px/36px "Segoe UI",sans-serif;';
    }
    message.style.color=on?'#80ccff':'#fff';
    message.textContent=on?'커맨드 모드 ON':'커맨드 모드 OFF';
    document.documentElement.appendChild(message);
    timer=setTimeout(()=>message.remove(),1350)
  }
  view.addEventListener('message',e=>{
    if(setView && Number.isInteger(e.data?.viewScale)){
      if(setView(e.data.viewScale))send({op:'viewScale',value:e.data.viewScale});
      return
    }
    if(audio && typeof e.data?.audio==='string'){audio(e.data.audio);return}
    if(display && typeof e.data?.jpeg==='string'){
      display(e.data.jpeg).then(ok=>send({op:'displayed',ok}));return
    }
    if(!deliver||!Array.isArray(e.data?.frames))return;
    const frames=e.data.frames, wasCommand=command;
    const begins=frames.some(f=>f.kind==='begin'),ends=frames.some(f=>f.kind==='end');
    if(begins && !awake()){disarm();send({op:'state',detached:true});return}
    let live=false;
    try{live=deliver(frames)}catch{disarm();send({op:'state',detached:true});return}
    if(!live){
      disarm();
      if(!ends)send({op:'state',detached:true});
    }else if(begins){
      accepting=true;
      command=!frames.find(f=>f.kind==='begin').basic;
      haveLock=!!document.pointerLockElement;
    }
    if(begins&&live&&command)toast(true);
    if(ends){if(wasCommand)toast(false);send({op:'released'})}
  });
  async function toggle(e) {
    const mods=(e.shiftKey?1:0)|(e.ctrlKey?2:0)|(e.altKey?4:0)|(e.metaKey?8:0)|
      (e.getModifierState('CapsLock')?16:0)|(e.getModifierState('Fn')?32:0);
    if(!command && preferLock && ready && document.body.id!=='rrLab' && document.getElementById('stage')?.requestPointerLock){
      try{await document.getElementById('stage').requestPointerLock()}catch{}
    }
    if (!awake() || !ready) {disarm();return}
    send({op:'toggle',mods,locked:!!document.pointerLockElement})
  }
  // Canceling pointerdown suppresses Chromium's mousedown compatibility events.
  // Keep them available to this listener but out of the viewer's own pointer handlers.
  for(const t of ['pointerdown','pointermove','pointerup'])window.addEventListener(t,e=>{
    if(!e.isTrusted||!directsInput())return;
    if(t==='pointerdown' && e.pointerType==='mouse'){
      try{document.getElementById('stage')?.setPointerCapture(e.pointerId)}catch{}
    }
    e.stopImmediatePropagation()
  },true);
  for(const type of ['keydown','keyup']){
    window.addEventListener(type,e=>{
      if(!e.isTrusted || !awake())return;
      if(e.code==='KeyI' && (toggling || (e.ctrlKey&&e.shiftKey&&!e.metaKey&&!e.altKey&&!e.getModifierState('Fn')))){
        stop(e);
        if(type==='keyup')toggling=false;
        else if(!toggling&&!e.repeat){toggling=true;void toggle(e)}
        return;
      }
      if(!directsInput())return;
      stop(e);
      // Some keyboard and mouse drivers deliver a named browser action
      // without a physical code. Leave ordinary mouse button events separate.
      const browserKey=(!e.code||e.code==='Unidentified')&&/^Browser(Back|Forward|Refresh|Stop)$/.test(e.key);
      const code=e.key==='HangulMode'?'Lang1':e.key==='HanjaMode'?'Lang2':browserKey?e.key:e.code;
      if(!code)return;
      const event={op:'input',basic:!command,kind:type,code,repeat:e.repeat,caps:e.getModifierState('CapsLock')};
      // IME drivers may supply only a keydown for 한/영 and 한자. Mirror the
      // native command handler: one complete pulse, with no lingering owner.
      if(code==='Lang1'||code==='Lang2'){
        if(type==='keydown'&&!e.repeat){send(event);send({...event,kind:'keyup'})}
        return
      }
      send(event)
    },true);
  }
  for(const type of ['mousedown','mouseup','mousemove','wheel']){
    window.addEventListener(type,e=>{
      if(!e.isTrusted||!directsInput())return;
      stop(e);
      const w=Math.max(innerWidth-1,1),h=Math.max(innerHeight-1,1);
      const delta=type==='wheel'?wheelDelta?.(e):{dx:0,dy:0};
      if(!delta)return;
      send({op:'input',basic:!command,kind:type,x:e.clientX/w,y:e.clientY/h,rx:e.movementX/w,ry:e.movementY/h,
            button:e.button,clicks:e.detail,...delta,
            pinch:type==='wheel'&&e.ctrlKey})
    },{capture:true,passive:false})
  }
  window.addEventListener('blur',e=>{if(e.target===window && e.isTrusted)toggling=false},true);
  document.addEventListener('pointerlockchange',()=>{
    if(haveLock && !document.pointerLockElement){
      disarm();send({op:'state',detached:true})
    }
  });
  document.addEventListener('DOMContentLoaded',()=>{
    /* ##RIUM_BRIDGE## */
  },{once:true})
})();
