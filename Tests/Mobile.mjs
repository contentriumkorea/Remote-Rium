// An isolated Chromium profile talks to both native test hosts over loopback.
// No live tailnet, user cookies, real input, display capture or speaker output.
import {spawn} from 'node:child_process';
import {existsSync,mkdtempSync,readFileSync,unlinkSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import assert from 'node:assert/strict';
const [mac,pc,out]=process.argv.slice(2),profile=mkdtempSync(join(out,'mobile-chrome-'));
const browser=spawn('chromium',[
  '--headless=new','--mute-audio','--no-proxy-server','--no-first-run','--no-default-browser-check','--disable-background-networking',
  '--disable-sync','--disable-extensions','--disable-component-update','--no-pings',
  '--user-data-dir='+profile,'--remote-debugging-pipe','about:blank'
],{stdio:['ignore','ignore','pipe','pipe','pipe']});
let err='',buf='',seq=0,sid,count=0;
browser.stderr.on('data',str=>err=(err+str.toString()).slice(-1600));
const requests=new Map();
browser.stdio[4].setEncoding('utf8');
browser.stdio[4].on('data',str=>{
  buf+=str;
  while(buf.includes('\0')){
    const split=buf.indexOf('\0'),part=buf.slice(0,split);buf=buf.slice(split+1);
    if(!part)continue;
    const m=JSON.parse(part);
    if(!m.id)continue;
    const c=requests.get(m.id);if(!c)continue;
    requests.delete(m.id);
    if(m.error)c.reject(Error(m.error.message));else c.resolve(m.result)
  }
});
function send(method,params={},sessionId=sid){
  const id=++seq;
  return new Promise((resolve,reject)=>{
    requests.set(id,{resolve,reject});
    browser.stdio[3].write(JSON.stringify({method,params,id,sessionId})+'\0')
  })
}
async function js(expression) {
  const value=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
  if(value.exceptionDetails)throw Error(value.exceptionDetails.exception?.description||value.exceptionDetails.text);
  return value.result?.value
}
function check(truth,name){assert.ok(truth,name);count++;console.log('PASS',name)}
const hold=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function waitFor(expression,n=70) {
  for(let i=0;i<n;i++){if(await js(expression))return;await hold(50)}
  throw Error('Timed out on '+expression)
}
const screen=async (width,height)=>{
  await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:true});
  await js('new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve(true))))');
};
const snapshot=async name=>{
  const {data}=await send('Page.captureScreenshot',{format:'png'});
  writeFileSync(join(out,name+'.png'),Buffer.from(data,'base64'))
};
const click=async selector=>{
  const p=await js('(()=>{const b=document.querySelector('+JSON.stringify(selector)+').getBoundingClientRect();return {x:b.x+b.width/2,y:b.y+b.height/2}})()');
  await send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[p]});
  await send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]})
};
async function mobile(label,exe,args){
  const marker=join(out,'mobile-port');
  if(existsSync(marker))unlinkSync(marker);
  const host=spawn(exe,[...args,'mobile',out],{stdio:['ignore','inherit','inherit']});
  const done=new Promise(resolve=>host.on('exit',resolve));
  try {
    for(let i=0;i<160&&!existsSync(marker)&&host.exitCode==null;i++)await hold(35);
    assert(existsSync(marker),label+' did not start');
    const port=Number(readFileSync(marker,'utf8'));unlinkSync(marker);
    assert(port>1023&&port<=65535);
    const url='http://127.0.0.1:'+port+'/';
    // Fetching the page, including a phone's link preview, must not claim the desktop.
    const request=await fetch(url,{redirect:'error',headers:{Purpose:'prefetch'}});
    const page=await request.text();
    check(request.ok&&page.includes('data-entry="manual"')&&page.includes('연결하기')&&!page.includes('##DEVICE##')&&!page.includes('##NONCE##'),label+' self-contained mobile page');
    check(request.headers.get('content-security-policy').includes("frame-ancestors 'none'")&&
      request.headers.get('cache-control')==='no-store'&&request.headers.get('permissions-policy').includes('microphone=()'),label+' private page has anti-framing, no caching, no microphone');
    await screen(390,844);
    await send('Page.navigate',{url:url+'#confirm'});
    await waitFor('location.href==='+JSON.stringify(url+'#confirm')+' && !!document.getElementById("connect") && document.readyState==="complete"');
    await screen(390,844);
    check(await js('document.getElementById("remote").hidden && !socket && document.getElementById("machine").textContent.length>0'),label+' link opens without starting capture');
    if(label==='Mac')await snapshot('mobile');
    for(const [w,h] of [[320,568],[844,390],[390,844]]){
      await screen(w,h);
      check(await js('document.documentElement.scrollWidth<=innerWidth && $("connect").getBoundingClientRect().bottom<=innerHeight && $("connect").getBoundingClientRect().top>0'),label+' mobile connect fits '+w+'x'+h)
    }
    check(await js('!socket&&!pendingEntry&&$("action").textContent==="연결하기"'),label+' preview and explicit confirmation URL do not open a session');
    await send('Page.navigate',{url:'about:blank'});
    await waitFor('location.href==="about:blank"');
    let hidden;
    if(label==='Mac')hidden=await send('Page.addScriptToEvaluateOnNewDocument',{source:
      'window.testHidden=true;Object.defineProperty(document,"hidden",{get:()=>window.testHidden});'});
    await send('Page.navigate',{url});
    await waitFor('location.href==='+JSON.stringify(url)+' && document.readyState==="complete" && typeof ready!=="undefined"');
    if(hidden){
      await send('Page.removeScriptToEvaluateOnNewDocument',hidden);
      check(await js('pendingEntry && !socket && !begun && !context'),label+' background tab waits before using the host');
      await js('window.testHidden=false;document.dispatchEvent(new Event("visibilitychange"));true')
    }
    await waitFor('ready || !$("connect").disabled && $("action").textContent==="다시 연결"',115);
    if(!await js('ready'))throw Error(label+' connection failed '+await js('$("message").textContent'));
    check(await js('ready&&negotiated&&canvas.width===320&&canvas.height===180&&!$("remote").hidden'),label+' browser over real WebSocket decodes host desktop');
    check(await js('!begun && document.body.dataset.entry==="direct" && socket.protocol==="remote-rium.v1"'),label+' direct navigation displays video without a click or remote input');
    await click('#fit');
    await waitFor('context.state==="running"');
    await click('#fit');
    await waitFor('nextSound>0');
    check(await js('context.state==="running"&&nextSound>0'),label+' first local gesture permits host audio');
    check(await js('pad && $("pointMode").getAttribute("aria-pressed")==="true" && $("pointer").getBoundingClientRect().width>0 && !begun'),label+' cursor starts visible without injecting remote input');
    if(label==='Mac')await snapshot('mobile-session');
    await screen(844,390);
    check(await js('stage.clientWidth>500 && $("leave").getBoundingClientRect().right<=innerWidth && $("tools").getBoundingClientRect().bottom<=innerHeight+1'),label+' landscape controller fits');
    const pt=await js('(()=>{let r=canvas.getBoundingClientRect();return {x:r.left+r.width/2,y:r.top+r.height/2}})()');
    const touch=async(type,...arr)=>send('Input.dispatchTouchEvent',{type,touchPoints:arr.map((p,id)=>({x:pt.x+p[0],y:pt.y+p[1],id:id+1}))});
    // Inspect only the synthetic test page. All packets still traverse the real test socket.
    await js(`window.ops=[];const transmit=WebSocket.prototype.send;
      WebSocket.prototype.send=function(bytes){
        if(bytes[0]===kind.input)ops.push(...JSON.parse(new TextDecoder().decode(bytes.subarray(1))));
        return transmit.call(this,bytes)
      };true`);
    const clear=async()=>js('ops.length=0');
    await touch('touchStart',[-90,0]);await touch('touchEnd');
    check(await js('ops[1]?.kind==="mousedown" && ops[1].button===0 && ops[1].x===.5 && ops[2].kind==="mouseup"'),label+' tap clicks at cursor, not at finger');
    await touch('touchStart',[20,0]);await touch('touchEnd');
    check(await js('ops.at(-1).clicks===2'),label+' double tap preserves click count');
    await clear();
    check(await js('document.activeElement===stage && $("composer").hidden'),label+' valid tap moves focus from controls to the screen');
    // Close from a real touch, without a synthetic stage.focus() or an extra
    // click on the remote desktop. The first key below should work immediately.
    await click('#keyboard');await waitFor('document.activeElement===$("text")');
    await click('#keyboard');await waitFor('$("composer").hidden');
    check(await js('document.activeElement===stage&&!ops.length'),label+' closing empty keyboard restores screen focus without a click');
    const stageKeys=['Backspace','Delete','ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home','End','PageUp','PageDown','Enter','NumpadEnter'];
    const stageVks=[8,46,37,39,38,40,36,35,33,34,13,13];
    const stroke=(code,action='down',modifiers=0)=>send('Input.dispatchKeyEvent',{
      type:action==='up'?'keyUp':'rawKeyDown',code,key:code==='NumpadEnter'?'Enter':code,
      windowsVirtualKeyCode:stageVks[stageKeys.indexOf(code)],autoRepeat:action==='repeat',modifiers});
    for(const code of stageKeys){
      await stroke(code);
      if(code.endsWith('Enter')){await stroke(code,'repeat');await stroke(code,'repeat')}
      await stroke(code,'up')
    }
    const wanted=stageKeys.flatMap(c=>{const k=c.endsWith('Enter')?'Enter':c;return ['keydown '+k,'keyup '+k]}).join(',');
    check(await js('ops.map(f=>f.kind+" "+f.code).join()')===wanted && await js('!editOwners.size&&$("composer").hidden'),
      label+' focused screen delivers ten edit keys and one action per held return');
    await clear();
    await stroke('ArrowDown');await stroke('ArrowDown','repeat');
    await js('$("fit").focus();stage.focus();true');
    await stroke('ArrowDown','repeat');await stroke('ArrowDown','up');
    check(await js('ops.length===4&&ops.every(f=>f.code==="ArrowDown")&&!editOwners.size'),
      label+' leaving screen focus cancels held repetitions');
    await clear();
    await stroke('Enter','down',2);await stroke('Enter','up',2);
    await stroke('Delete','repeat');await stroke('Delete','up');
    const hideDraft=()=>js('showKeys(false);stage.focus({preventScroll:true});true');
    const clearDraft=()=>js('$("text").value="";showKeys(false);stage.focus({preventScroll:true});true');
    const letter=async(code,key,vk,mods=0,repeat=false)=>{
      await send('Input.dispatchKeyEvent',{type:'keyDown',code,key,text:key,windowsVirtualKeyCode:vk,modifiers:mods,autoRepeat:repeat});
      await send('Input.dispatchKeyEvent',{type:'keyUp',code,key,windowsVirtualKeyCode:vk,modifiers:mods})
    };
    await letter('KeyA','a',65);
    await send('Input.insertText',{text:'한글'});
    check(await js('!$("composer").hidden&&document.activeElement===$("text")&&$("text").value==="a한글"&&!ops.length'),
      label+' first hardware letter and subsequent Hangul stay together locally');
    await click('#keyboard');await waitFor('$("composer").hidden');
    check(await js('document.activeElement===stage&&!ops.length'),label+' closing a real draft returns to the screen and sends nothing');
    check(await js('$("keyboard").classList.contains("hasDraft")&&$("keyboardLabel").textContent==="초안"&&$("keyboard").getAttribute("aria-label").includes("초안")&&$("composeInfo").hidden'),
      label+' closed composer shows draft status without its contents');
    await stroke('Backspace');await stroke('Backspace','repeat');await stroke('Backspace','up');
    check(await js('!ops.length&&$("text").value==="a한글"&&document.activeElement===$("text")'),
      label+' holding Backspace to reveal a draft cannot delete it');
    await hideDraft();await stroke('Enter');await stroke('Enter','repeat');await stroke('Enter','up');
    check(await js('!ops.length&&$("text").value==="a한글"&&document.activeElement===$("text")'),
      label+' holding Enter to resume never sends the local draft');
    const escape=async(modifiers=0,autoRepeat=false)=>{
      await send('Input.dispatchKeyEvent',{type:'rawKeyDown',code:'Escape',key:'Escape',windowsVirtualKeyCode:27,modifiers,autoRepeat});
      await send('Input.dispatchKeyEvent',{type:'keyUp',code:'Escape',key:'Escape',windowsVirtualKeyCode:27,modifiers})
    };
    await js('$("text").setSelectionRange(1,1);$("text").dispatchEvent(new KeyboardEvent("keydown",{key:"Escape"}));true');
    await escape(8);await escape(0,true);
    check(await js('document.activeElement===$("text")&&!$("composer").hidden&&!ops.length'),
      label+' Shift, repeats and scripted Esc do not close the field');
    await js('immersive=true');await escape();await js('immersive=false');
    check(await js('document.activeElement===$("text")&&!$("composer").hidden&&!ops.length'),
      label+' browser fullscreen exit takes priority over dismissing the field');
    await js('$("text").dispatchEvent(new CompositionEvent("compositionstart"));true');
    await escape();
    const imeOpen=await js('composing&&document.activeElement===$("text")&&!$("composer").hidden');
    await js('$("text").dispatchEvent(new CompositionEvent("compositionend"));true');
    await escape();
    check(imeOpen&&await js('!$("composer").hidden&&!ops.length'),label+' IME cancellation and just-ended composition stay in the field');
    await hold(90);await escape();
    check(await js('document.activeElement===stage&&$("composer").hidden&&$("keyboardLabel").textContent==="초안"&&!ops.length'),
      label+' hardware Esc dismisses a draft locally without a remote Escape');
    await letter('KeyX','x',88);await click('#keyboard');await waitFor('$("composer").hidden');
    await letter('KeyY','y',89);
    check(await js('$("text").value==="axy한글"&&$("text").selectionStart===3&&!ops.length'),
      label+' typing after Escape and touch resumes at the exact caret without a second screen tap');
    await js('$("text").setRangeText("",1,3,"start");$("keyboard").focus();true');
    // Buttons activate on the printable Return event in Chromium. A raw
    // keydown alone never exercises the button's built-in activation.
    for(const autoRepeat of [false,true]){
      await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Enter',code:'Enter',windowsVirtualKeyCode:13,text:'\r',autoRepeat})
    }
    await stroke('Enter','up');
    check(await js('document.activeElement===stage&&$("composer").hidden&&!editOwners.size&&!ops.length'),
      label+' Enter on the keyboard button closes once without leaking a held Return to the host');
    await letter('KeyB','B',66,8);
    check(await js('$("text").value==="aB한글"&&$("text").selectionStart===2&&!ops.length'),
      label+' Shift letter inserts once at the previous caret');
    await clearDraft();
    await send('Input.dispatchKeyEvent',{type:'rawKeyDown',code:'KeyC',key:'c',modifiers:2,windowsVirtualKeyCode:67});
    await send('Input.dispatchKeyEvent',{type:'keyUp',code:'KeyC',key:'c',modifiers:2,windowsVirtualKeyCode:67});
    await letter('KeyA','a',65,0,true);
    await js('stage.dispatchEvent(new KeyboardEvent("keydown",{key:"b",code:"KeyB"}));true');
    check(await js('$("composer").hidden&&!$("keyboard").classList.contains("hasDraft")&&!$("text").value&&!ops.length'),
      label+' modifier, old repeat and untrusted input cannot start typing');
    await send('Input.dispatchKeyEvent',{type:'rawKeyDown',code:'KeyG',key:'Process',windowsVirtualKeyCode:229});
    await send('Input.imeSetComposition',{text:'ㅎ',selectionStart:1,selectionEnd:1});
    const editingHere=await js('composing&&$("text").value==="ㅎ"&&!ops.length');
    await send('Input.insertText',{text:'한'});
    await send('Input.dispatchKeyEvent',{type:'keyUp',code:'KeyG',key:'Process',windowsVirtualKeyCode:229});
    await hold(85);
    check(editingHere&&await js('!composing&&$("text").value==="한"&&!ops.length'),
      label+' IME opens the local draft and commits Hangul without a stray Process key');
    await clearDraft();
    await js('stage.dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",code:"Enter"}));true');
    check(await js('!ops.length&&!editOwners.size&&document.activeElement===stage'),
      label+' no remote shortcuts, orphan edits, draft deletion or scripted Enter');
    await send('Input.dispatchKeyEvent',{type:'rawKeyDown',code:'Tab',key:'Tab',windowsVirtualKeyCode:9});
    await send('Input.dispatchKeyEvent',{type:'keyUp',code:'Tab',key:'Tab',windowsVirtualKeyCode:9});
    check(await js('document.activeElement!==stage&&!ops.length'),label+' Tab can always leave the remote screen');
    await clear();
    // Real Chromium pointer delivery, including button edges that are reported
    // on pointermove. All events go to the same isolated socket as finger input.
    const mouse=async(type,button,buttons,clickCount=1,x=0,y=0)=>{
      await send('Input.dispatchMouseEvent',{type,button,buttons,clickCount,x:pt.x+x,y:pt.y+y})
    };
    const edges=()=>js('ops.filter(o=>o.kind==="mousedown"||o.kind==="mouseup").map(o=>(o.kind==="mousedown"?"+":"-")+o.button+"x"+o.clicks).join(" ")');
    await mouse('mousePressed','left',1);await mouse('mousePressed','right',3);
    check(await js('document.activeElement===stage'),label+' mouse click restores keyboard focus to the screen');
    await mouse('mouseMoved','right',3,0,12,2);
    await mouse('mouseReleased','left',2,1,12,2);await mouse('mouseReleased','right',0,1,12,2);
    check(await edges()==='+0x1 +2x1 -0x1 -2x1'&&await js('ops.some(o=>o.kind==="mousemove"&&o.x>.5)&&!devicePointer'),
          label+' real mouse releases only the changed button in a two-button drag');
    await clear();
    for(const n of [1,2]){
      await mouse('mousePressed','left',1,n);await mouse('mouseReleased','left',0,n)
    }
    check(await edges()==='+0x1 -0x1 +0x2 -0x2',label+' mouse double-click carries the second count on both edges');
    await clear();
    await mouse('mousePressed','left',1,1,45);await mouse('mouseReleased','left',0,1,45);
    check(await edges()==='+0x1 -0x1',label+' click at another location starts a new sequence');
    await clear();
    await mouse('mousePressed','middle',4);await mouse('mousePressed','back',12);await mouse('mousePressed','forward',28);
    await mouse('mouseReleased','back',20);await mouse('mouseReleased','middle',16);await mouse('mouseReleased','forward',0);
    check(await edges()==='+1x1 +3x1 +4x1 -3x1 -1x1 -4x1',label+' middle and both side buttons are independent');
    await clear();
    await mouse('mousePressed','left',1);await mouse('mousePressed','right',3);
    await js('$("right").click();true');
    check(await edges()==='+0x1 +2x1',label+' touch toolbar cannot release an external mouse button');
    await js('window.dispatchEvent(new Event("blur"));true');
    await mouse('mouseReleased','left',2);await mouse('mouseReleased','right',0);
    check(await edges()==='+0x1 +2x1 -2x1 -0x1'&&await js('ops.at(-1).kind==="end"&&!devicePointer&&!begun'),
          label+' blur releases the mouse chord once in reverse order');
    await clear();
    await mouse('mousePressed','left',1);await mouse('mouseMoved','left',1,0,-pt.x+3,0);
    await mouse('mouseReleased','left',0,1,-pt.x+3,0);
    check(await edges()==='+0x1 -0x1'&&await js('ops.at(-1).x===0'),label+' mouse release in side margin clamps to the last pixel');
    await clear();
    await mouse('mousePressed','left',1,1,-pt.x+2,0);
    await mouse('mouseMoved','left',1,0,15,0);await mouse('mouseReleased','left',0,1,15,0);
    check(await js('!ops.length&&!devicePointer'),label+' mouse drag that starts in the margin stays outside');
    await clear();
    await mouse('mousePressed','left',1);await mouse('mousePressed','right',3);
    await js('stage.releasePointerCapture(devicePointer.id);true');
    await mouse('mouseMoved','right',3,0,15,0);
    await mouse('mouseReleased','left',2);await mouse('mouseReleased','right',0);
    check(await edges()==='+0x1 +2x1 -2x1 -0x1'&&await js('!devicePointer'),label+' lost pointer capture releases all held buttons');
    await clear();
    await js('lastPoint={x:.5,y:.5};true');
    // Reproduce an asymmetric pinch that used to put the hot spot
    // 178 CSS pixels to the left of the interactive area.
    const visibleArrow='(()=>{const r=stage.getBoundingClientRect(),b=$("pointer").getBoundingClientRect();return b.width===20&&b.height===24&&b.left>=r.left-1&&b.right<=r.right+1&&b.top>=r.top-1&&b.bottom<=r.bottom+1})()';
    const onTarget='ops.length>0&&ops.every(o=>Math.abs(o.x-lastPoint.x)<.00001&&Math.abs(o.y-lastPoint.y)<.00001)';
    for(const sign of [1,-1]){
      await touch('touchStart',[sign*176,0],[sign*224,0]);
      await touch('touchMove',[sign*109,0],[sign*291,0]);await touch('touchEnd');
      check(await js(visibleArrow+'&&scale>3.7&&scale<3.9&&!ops.length&&'+sign+'*(lastPoint.x-.5)>.15&&Math.abs(shown.x+shown.w*lastPoint.x-stage.clientWidth/2)<1'),
            label+' off-center pinch keeps the view and restores a visible hot spot '+sign);
      await touch('touchStart',[0,0]);await touch('touchEnd');
      check(await js(onTarget+'&&ops.length===2&&ops[0].kind==="mousedown"&&ops[1].kind==="mouseup"&&ops[0].clicks===1'),
            label+' first tap selects only the visible target '+sign);
      await clear();
      await touch('touchStart',[-45,0],[45,0]);await touch('touchEnd');
      await click('#right');
      check(await js(onTarget+'&&ops.length===4&&ops.every(o=>o.button===2)'),label+' two-finger and toolbar clicks use visible target '+sign);
      await clear();
      await touch('touchStart',[-45,0],[45,0]);await touch('touchMove',[-45,-31],[45,-31]);await touch('touchEnd');
      await js('stopGlide();true');
      check(await js(onTarget+'&&ops.every(o=>o.kind==="wheel")'),label+' post-pinch scrolling stays in view '+sign);
      await clear();
      await touch('touchStart',[0,0]);await hold(530);await touch('touchEnd');
      check(await js(onTarget+'&&ops.map(o=>o.kind).join()==="mousemove,mousedown,mouseup"'),label+' drag starts and ends at the visible pointer '+sign);
      await click('#fit');await waitFor('scale===1');
      await js('lastPoint={x:.5,y:.5};cursor();true');
      await clear();
    }
    await touch('touchStart',[-45,0],[45,0]);await touch('touchMove',[-105,0],[105,0]);await touch('touchEnd');
    await js('window.originalHotSpot=lastPoint.x;true');
    await touch('touchStart',[-80,-35],[20,0],[100,35]);
    await touch('touchMove',[-146,-35],[-46,0],[34,35]);await touch('touchEnd');
    check(await js(visibleArrow+'&&lastPoint.x===originalHotSpot&&panX< -45&&!ops.length'),label+' short three-finger pan preserves a visible pointer');
    for(let i=0;i<2;i++){
      await touch('touchStart',[30,-30],[120,0],[205,30]);
      await touch('touchMove',[-265,-30],[-175,0],[-90,30]);await touch('touchEnd')
    }
    check(await js(visibleArrow+'&&lastPoint.x>.6&&panX< -380&&!ops.length'),label+' long three-finger pan restores only a clipped pointer');
    await click('#fit');await waitFor('scale===1');
    await js('follow({x:1,y:1});true');
    check(await js(visibleArrow+'&&lastPoint.x===1&&lastPoint.y===1&&!ops.length'),label+' pointer graphic stays visible on final source pixel');
    await js('lastPoint={x:.5,y:.5};cursor();true');
    {
      const report=await js(`(()=>{
        let count=0,preserved=0,returned=0,failed=0;
        const verify=(x,y)=>{
          const inside=(p)=>{
            const ax=shown.x+p.x*shown.w,ay=shown.y+p.y*shown.h;
            return ax>=-.00001&&ax<=stage.clientWidth+.00001&&ay>=-.00001&&ay<=stage.clientHeight+.00001
          };
          const before={x,y};lastPoint=before;cursor();
          const v=inside(before);
          const box=stage.getBoundingClientRect(),icon=$("pointer").getBoundingClientRect();
          const within=icon.width===20&&icon.height===24&&icon.left>=box.left-1&&icon.top>=box.top-1&&icon.right<=box.right+1&&icon.bottom<=box.bottom+1;
          const kept=lastPoint.x===x&&lastPoint.y===y;
          count++;if(kept)preserved++;else returned++;
          if(!inside(lastPoint)||kept!==v||!within)failed++
        };
        showCursor=true;
        for(const z of [1,1.5,2,3.91,5])for(const hx of [-8000,-73,0,135,8000])for(const hy of [-8000,0,8000]){
          scale=z;panX=hx;panY=hy;layout();
          for(const px of [0,.001,.25,.5,.999,1])for(const py of [0,.01,.5,.99,1])verify(px,py)
        }
        lastPoint={x:.5,y:.5};scale=1;panX=panY=0;layout();
        return JSON.stringify({count,preserved,returned,failed,actions:ops.length})
      })()`);
      const result=JSON.parse(report);
      check(result.count===2250&&result.preserved>0&&result.returned>0&&!result.failed&&!result.actions,
            label+' visible pointer and local repositioning over 2250 zoom, pan and edge positions '+report);
    }
    // DOM wheel modes are independent of resolution and the device name.
    const wheelAt=async(mode,x,y,atCenter=true)=>js(`(()=>{
      const box=stage.getBoundingClientRect(),ev=new WheelEvent("wheel",{cancelable:true,bubbles:true,
        clientX:box.left+${atCenter?'box.width/2':'1'},clientY:box.top+box.height/2,
        deltaX:${x},deltaY:${y},deltaMode:${mode}});
      stage.dispatchEvent(ev);return ev.defaultPrevented
    })()`);
    await wheelAt(0,-.25,.5);await wheelAt(1,-1,2);await wheelAt(2,-1,1);
    check(await js('ops.length===3&&ops.every(o=>o.kind==="wheel")&&!ops[0].lines&&ops[0].dx===-.25&&ops[0].dy===.5'),
          label+' pixel wheel keeps fractional horizontal and vertical deltas');
    check(await js('ops[1].lines&&ops[1].dx===-32&&ops[1].dy===64'),label+' line wheel matches Mac discrete scrolling');
    check(await js('!ops[2].lines&&ops[2].dx===-693&&ops[2].dy===390'),label+' page wheel omits side bars and respects independent axes');
    await clear();
    await wheelAt(0,13,7,false);await wheelAt(1,0,0);await wheelAt(3,1,1);
    check(await js('!ops.length'),label+' unused wheel mode, letterbox and empty input are ignored');
    await click('#fit');await waitFor('scale===2');await wheelAt(2,-1,1);
    check(await js('ops.length===1&&ops[0].dx===-760&&ops[0].dy===390'),label+' magnified page wheel uses visible image only');
    await click('#fit');await waitFor('scale===1');await clear();
    await touch('touchStart',[-110,0]);await touch('touchMove',[-86,8]);await touch('touchEnd');
    check(await js('ops.length>0 && ops.every(o=>o.kind==="mousemove") && lastPoint.x>.5 && lastPoint.y>.5'),label+' one finger moves the cursor without dragging');
    await clear();
    await touch('touchStart',[-50,0],[50,0]);await touch('touchEnd');
    check(await js('ops.length===2 && ops[0].kind==="mousedown" && ops[1].kind==="mouseup" && ops[0].button===2 && ops[0].x===lastPoint.x'),label+' two fingers right-click');
    await clear();
    await touch('touchStart',[0,0]);await hold(530);await touch('touchMove',[28,0]);await touch('touchEnd');
    check(await js('ops.map(o=>o.kind).join()==="mousemove,mousedown,mousemove,mouseup" && ops[1].x<ops.at(-1).x && ops[1].button===0'),label+' hold and move drags with left button');
    await clear();
    await touch('touchStart',[0,0]);await hold(530);await touch('touchCancel');
    check(await js('ops.at(-1)?.kind==="mouseup" && !single && !touches.size'),label+' cancelled drag releases held button');
    await clear();
    await touch('touchStart',[-50,0],[50,0]);await touch('touchMove',[-50,-24],[50,-24]);await touch('touchEnd');
    check(await js('ops.length && ops.every(o=>o.kind==="wheel") && ops[0].dy>0 && scale===1'),label+' two fingers scroll vertically without zoom');
    await touch('touchStart',[-50,0],[50,0]);await clear();
    await touch('touchMove',[-27,0],[73,0]);await touch('touchEnd');
    check(await js('ops.length && ops.every(o=>o.kind==="wheel") && ops[0].dx<0 && scale===1'),label+' horizontal scroll stays horizontal');
    await touch('touchStart',[-50,0],[50,0]);await clear();
    await touch('touchMove',[-78,0],[78,0]);await touch('touchEnd');
    check(await js('scale>1.5 && scale<1.6 && !ops.length'),label+' pinch zoom stays entirely local');
    await click('#fit');
    await click('#pointMode');
    await waitFor('!pad');
    check(await js('ops.length===1&&ops[0].kind==="video"&&ops[0].mode==="direct"'),label+' direct touch asks host for one cursor');
    await clear();
    await touch('touchStart',[-112,0]);await touch('touchEnd');
    check(await js('ops[0].x<.4 && ops[0].button===0 && $("pointer").getBoundingClientRect().width===0'),label+' direct touch uses finger location and hides cursor');
    await click('#fit');await waitFor('scale===2');
    await clear();
    await touch('touchStart',[0,0]);await touch('touchMove',[-42,0]);await touch('touchEnd');
    check(await js('panX<=-40&&!ops.length'),label+' magnified direct touch pans locally');
    await touch('touchStart',[0,0]);await hold(420);await touch('touchMove',[366,0]);await hold(125);
    check(await js('single?.down&&panX< -58 && ops.filter(o=>o.kind==="mousemove").length>2'),label+' held direct drag reveals the magnified screen edge');
    await touch('touchEnd');await hold(45);
    check(await js('!edgeMotion&&!glide&&ops.at(-1).kind==="mouseup"'),label+' edge pan stops exactly at drag release');
    await click('#fit');await waitFor('scale===1');
    await click('#pointMode');await waitFor('pad');
    check(await js('ops.at(-1).mode==="local"'),label+' cursor mode stops duplicate host pointer');
    await click('#right');
    await click('#fit');await waitFor('scale>1');
    check(await js('scale===2 && $("fit").textContent==="맞춤"'),label+' local zoom without a host command');
    await click('#fit');
    await clear();
    // Changing viewport size while holding must end a drag only once.
    await touch('touchStart',[0,0]);await hold(540);
    await waitFor('single?.down');
    await screen(390,844);await touch('touchEnd');
    check(await js('ops.filter(o=>o.kind==="mouseup").length===1&&!single&&!touches.size&&!edgeMotion'),label+' rotation safely ends an active drag');
    await clear();
    await js('follow({x:.9375,y:.16});true');
    await click('#fit');await waitFor('scale===2');
    const inView='(()=>{const r=stage.getBoundingClientRect(),p=$("pointer").getBoundingClientRect();return p.width>0&&p.left>=r.left-1&&p.left<r.right&&p.top>=r.top-1&&p.top<r.bottom&&lastPoint.x===.9375&&lastPoint.y===.16})()';
    check(await js(inView+'&&!ops.length'),label+' zoom button keeps off-center cursor and sends no input');
    await click('#keyboard');
    await waitFor('!$("composer").hidden');
    await send('Input.insertText',{text:'안녕 Remote Rium'});
    await click('#commit');await click('[data-key="Enter"]');
    await waitFor('$("text").value===""');
    check(await js('begun && !$("keys").hidden && $("composer").getBoundingClientRect().right<=innerWidth'),label+' committed Korean text and editing keys');
    await clear();await click('#commit');
    await js('$("text").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter"}));true');
    check(await js('!ops.length&&$("commit").disabled'),label+' empty send and soft return never insert remote Enter');
    const editKeys=["Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown"];
    const specials=[8,46,37,39,38,40,36,35,33,34];
    const editing=(key,action='down',modifiers=0)=>send('Input.dispatchKeyEvent',
      {type:action==='up'?'keyUp':'rawKeyDown',key,code:key,windowsVirtualKeyCode:specials[editKeys.indexOf(key)],
       autoRepeat:action==='repeat',modifiers});
    await js('$("text").focus();true');
    await send('Input.insertText',{text:'한'});
    await editing('Backspace');await hold(90);
    await editing('Backspace','repeat');await editing('Backspace','repeat');await editing('Backspace','up');
    check(await js('!ops.length&&!$("text").value&&!editOwners.size'),label+' holding Backspace after clearing a local draft never deletes remotely');
    await send('Input.insertText',{text:'가나'});
    await editing('ArrowLeft');await editing('ArrowLeft','up');
    check(await js('!ops.length&&$("text").selectionStart===1'),label+' arrows stay inside a draft');
    await js('$("text").setSelectionRange(0,2);true');
    await editing('Delete');await editing('Delete','repeat');await editing('Delete','up');
    check(await js('!ops.length&&!$("text").value'),label+' holding forward delete after selection removal stays local');
    await editing('Backspace','repeat');await editing('Backspace','up');
    await editing('Delete','down',2);await editing('Delete','up',2);
    await editing('ArrowLeft','down',8);await editing('ArrowLeft','up',8);
    check(await js('!ops.length'),label+' modifiers and orphan repeats are not forwarded as remote edits');
    for(const code of editKeys){await editing(code);await editing(code,'up')}
    const expected=editKeys.flatMap(k=>['keydown '+k,'keyup '+k]).join(',');
    check(await js('ops.map(e=>e.kind+" "+e.code).join()')===expected,
      label+' empty mobile composer forwards ten fresh editing keys as exact pairs');
    await clear();
    await editing('ArrowRight');await editing('ArrowRight','repeat');
    await js('$("text").blur();$("text").focus();true');
    await editing('ArrowRight','repeat');await editing('ArrowRight','up');
    check(await js('ops.length===4&&ops.every(e=>e.code==="ArrowRight")&&!editOwners.size'),label+' blur ends external key repetition without a held key');
    await clear();
    await js('$("text").dispatchEvent(new CompositionEvent("compositionstart"));true');
    await editing('ArrowDown');
    await js('$("text").dispatchEvent(new CompositionEvent("compositionend"));true');
    await hold(85);await editing('ArrowDown','repeat');await editing('ArrowDown','up');
    check(await js('!ops.length&&!editOwners.size'),label+' IME key stays local even past the end of composition');
    await js(`$("text").focus();$("text").dispatchEvent(new CompositionEvent('compositionstart'));
      $("text").value="ㅎ";$("text").dispatchEvent(new Event("input"));
      $("text").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",isComposing:true}));true`);
    await click('#commit');
    check(await js('!ops.length&&$("text").value==="ㅎ"'),label+' incomplete Hangul stays local');
    await js(`$("text").value="한";$("text").dispatchEvent(new CompositionEvent("compositionend"));
      $("text").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter"}));true`);
    check(await js('!ops.length&&$("text").value==="한"'),label+' composing return never sends a second action');
    check(await js(`(()=>{
      const data=new DataTransfer();data.setData('text/plain','가\\n나');
      const paste=new ClipboardEvent('paste',{clipboardData:data,cancelable:true});
      $('text').dispatchEvent(paste);
      return paste.defaultPrevented&&$('text').value==='한'&&!$('composeInfo').hidden&&!ops.length
    })()`),label+' multiline paste is not converted to remote commands');
    await js('$("text").value="";$("text").focus();true');
    const whole='가'.repeat(127)+'👩‍💻'+'나'.repeat(889)+'🙂끝';
    await send('Input.insertText',{text:whole+'더'});await click('#commit');
    check(await js('$("text").value.length===1025&&$("text").value.endsWith("끝더")&&$("commit").disabled&&!ops.length'),
      label+' overlong text stays editable without truncation');
    await js('$("text").value=$("text").value.slice(0,-1);$("text").dispatchEvent(new Event("input"));true');
    const low='Object.defineProperty(socket,"bufferedAmount",{configurable:true,value:200000});true';
    await js(low);await click('#commit');
    check(await js('!ops.length&&$("text").value.endsWith("끝")&&!$("composeInfo").hidden'),
      label+' pending network data leaves the entire draft intact');
    await js('delete socket.bufferedAmount;true');
    await click('#commit');await waitFor('$("text").value===""');
    const chunks=await js('ops.map(o=>o.kind==="text"?o.text:"!invalid")');
    check(chunks.length>1&&chunks.every(t=>t.length>0&&t.length<=128&&!/[\ud800-\udfff]/u.test(t))&&
      chunks.join('')===whole&&chunks.some(t=>t.includes('👩‍💻')),label+' Korean and emoji arrive in order across 128-unit boundaries');
    await clear();await click('#commit');
    check(await js('!ops.length&&$("commit").disabled&&$("composeInfo").hidden'),label+' a second tap cannot duplicate a commit');
    const controls=`(()=>{
      const rect=stage.getBoundingClientRect(),limit=$('app').getBoundingClientRect();
      const targets=[...document.querySelectorAll('#remote button,#remote input')].filter(b=>b.getClientRects().length);
      const good=targets.every(b=>{
        const r=b.getBoundingClientRect(),hit=document.elementFromPoint(r.left+r.width/2,r.top+r.height/2);
        const overlap=t=>r.left<t.right-.5&&t.left<r.right-.5&&r.top<t.bottom-.5&&t.top<r.bottom-.5;
        return b.contains(hit)&&r.height>=34&&r.width>=32&&r.left>=limit.left-1&&r.right<=limit.right+1&&
          r.top>=limit.top-1&&r.bottom<=limit.bottom+1&&!overlap(rect)&&
          targets.every(t=>t===b||!overlap(t.getBoundingClientRect()))
      });
      return good&&rect.width>=Math.min(260,limit.width*.48)&&rect.height>=55&&
        ['leave','keyboard','text','commit'].every(id=>targets.includes($(id)))
    })()`;
    await clear();await send('Input.insertText',{text:'가로로 돌리기'});
    for(const [width,height] of [[320,568],[390,290],[844,430],[844,340],[740,290],[640,245],[760,182],[568,145]]){
      await screen(width,height);
      check(await js(controls+'&&'+inView+'&&$("text").value==="가로로 돌리기"&&!ops.length'),
        label+' keyboard, exit, draft and zoomed pointer stay reachable '+width+'x'+height)
    }
    await screen(844,390);
    // In Safari the visual viewport can shrink while the CSS viewport stays unchanged.
    await js('$("app").style.height="164px";$("app").style.padding="0 28px 14px";placeControls();layout();true');
    check(await js(controls+'&&'+inView+'&&!ops.length'),label+' live controls respect a shorter viewport and safe insets');
    await js('$("app").style.padding="";$("text").value="";$("text").dispatchEvent(new Event("input"));viewport();true');
    await screen(390,844);await click('#fit');await waitFor('scale===1');
    await js('$("text").focus();true');
    if(label==='Mac')await snapshot('mobile-keyboard');
    await screen(740,290);
    if(label==='Mac')await snapshot('mobile-landscape');
    await js(`for(const mask of [1,17]){
      const box=canvas.getBoundingClientRect();
      stage.dispatchEvent(new PointerEvent(mask===1?"pointerdown":"pointermove",
        {pointerId:77,pointerType:"mouse",buttons:mask,clientX:box.x+box.width/2,clientY:box.y+box.height/2}))
    }`);
    check(await js("devicePointer?.held.size===2"),label+' two mouse buttons held when disconnecting');
    await click('#leave');
    await waitFor('!socket&&!ready&&$("remote").hidden');
    check(await js('!context && !devicePointer && canvas.width===1 && $("text").value==="" && errors.length===0'),label+' mobile disconnect releases canvas, audio and typed text');
    await js('document.dispatchEvent(new Event("visibilitychange"));window.dispatchEvent(new PageTransitionEvent("pageshow",{persisted:true}));true');
    check(await js('!pendingEntry&&!socket&&!ready&&$("action").textContent==="다시 연결"'),label+' returning to a closed tab does not take the host again');
    assert.equal(await done,0,label+' host event checks');
  }finally{if(host.exitCode==null)host.kill()}
}
const watchdog=setTimeout(()=>{console.error('mobile test timeout');browser.kill();process.exit(3)},53000);
try {
  const info=(await send('Target.getTargets')).targetInfos.find(v=>v.type==='page');
  sid=(await send('Target.attachToTarget',{targetId:info.targetId,flatten:true})).sessionId;
  await send('Page.enable');await send('Runtime.enable');
  await send('Page.addScriptToEvaluateOnNewDocument',{source:'window.errors=[];window.addEventListener("error",e=>errors.push(e.message));'});
  await send('Emulation.setFocusEmulationEnabled',{enabled:true});
  await send('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:5});
  await mobile('Mac',mac,[]);
  await mobile('Windows','dotnet',[pc,'--interop']);
  console.log('OK',count,'mobile browser checks with Swift and .NET hosts')
}catch(e){
  console.error(e.stack);
  try{console.error(await js('JSON.stringify({errors:window.errors,message:document.getElementById("message")?.textContent,stage:document.getElementById("stage")?.getBoundingClientRect(),status:document.getElementById("action")?.textContent})'))}catch{}
  process.exitCode=2
}finally{clearTimeout(watchdog);browser.kill()}
