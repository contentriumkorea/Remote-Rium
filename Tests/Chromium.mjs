// Standalone, headless test process with a fresh disposable profile. It opens only
// about:blank and intercepted app documents, without user cookies, devices, clipboard or a live tailnet.
import {spawn} from 'node:child_process';
import {readFileSync, mkdtempSync,existsSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {createInterface} from 'node:readline';
import assert from 'node:assert/strict';
const [engine,out]=process.argv.slice(2), profile=mkdtempSync(join(out,'chrome-'));
const app=spawn('dotnet',[engine,'--events'],{stdio:['pipe','pipe','inherit']});
const lines=createInterface({input:app.stdout})[Symbol.asyncIterator]();
const browser=spawn('chromium',[
  '--headless=new','--no-first-run','--no-default-browser-check','--disable-background-networking',
  '--disable-sync','--disable-extensions','--disable-component-update','--no-pings',
  '--host-resolver-rules=MAP *.remoterium.invalid ~NOTFOUND','--user-data-dir='+profile,'--remote-debugging-pipe','about:blank'
],{stdio:['ignore','ignore','pipe','pipe','pipe']});
let err='',buf='',seq=0,sid,count=0,serve=null;
browser.stderr.on('data',str=>err=(err+str.toString()).slice(-1600));
const requests=new Map();
browser.stdio[4].setEncoding('utf8');
browser.stdio[4].on('data',str=>{
  buf+=str;
  while(buf.includes('\0')){
    const split=buf.indexOf('\0'),part=buf.slice(0,split);buf=buf.slice(split+1);
    if(!part)continue;
    const m=JSON.parse(part);
    if(m.method==='Fetch.requestPaused'&&serve){void serve(m.params);continue}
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
const watchdog=setTimeout(()=>{console.error('Test timeout',err);browser.kill();app.kill();process.exit(3)},59000);
const read=p=>readFileSync(p,'utf8');
const adapter=read('Windows/WindowsInput.js').replace('##RIUM_TOKEN##','test').replace('##RIUM_LOCK##','false').replace('/* ##RIUM_BRIDGE## */',read('Web/Bridge.js').replace('/* ##RIUM_DISPLAY## */',()=>read('Web/Display.js')));
const stub='window.errors=[];window.addEventListener("error",e=>errors.push(e.message));window.queue=[];window.chrome=window.chrome||{};window.chrome.webview=Object.assign(new EventTarget(),{postMessage(m){queue.push(m)}});';
let frames=[],sent=[],homeSent=[];
async function pump(){
  for(let i=0;i<6;i++){
    const messages=await js('queue.splice(0)');
    if(!messages.length)return;
    for(const m of messages){
      if(m.tag!=='test'){homeSent.push(m);continue}
      sent.push(m);
      app.stdin.write(JSON.stringify(m)+'\n');
      const answer=await lines.next();if(answer.done)throw Error('Engine stopped');
      const reply=JSON.parse(answer.value);
      if(reply.frames.length){
        frames.push(...reply.frames);
        await js('window.chrome.webview.dispatchEvent(new MessageEvent("message",{data:'+answer.value+'}))')
      }
    }
  }
}
async function key(code,vk,down=true,modifiers=0,autoRepeat=false) {
  await send('Input.dispatchKeyEvent',{type:down?'rawKeyDown':'keyUp',code,key:code,
      windowsVirtualKeyCode:vk,modifiers,autoRepeat});
  await pump()
}
async function toggle(repeat=false){
  await key('KeyI',73,true,10);
  if(repeat)await key('KeyI',73,true,10,true);
  await key('KeyI',73,false,10)
}
async function mouse(type,extra={}) {
  await send('Input.dispatchMouseEvent',{type,x:190,y:150,...extra});await hold(24);await pump()
}
const text=id=>'document.getElementById("'+id+'").textContent';
async function page(html,session=true) {
  await send('Page.navigate',{url:'about:blank'});
  await hold(80);
  const tree=await send('Page.getFrameTree');
  // A new test document, identical code to the controller's document-start script.
  html=html.replace('<head>','<head><script>'+stub+(session?adapter:'')+'</script>');
  await send('Page.setDocumentContent',{html,frameId:tree.frameTree.frame.id});
  await waitFor('document.readyState==="complete"');
  assert.deepEqual(await js('errors'),[]);
}
// Serve the two app-embedded pages from memory just as WebResourceRequested
// does. All other requests are denied. Never open a real HTTPS endpoint.
async function quality(){
  const viewer='https://viewer.remoterium.invalid/',encoder='https://encoder.remoterium.invalid/';
  const load=async(url,script)=>{
    const {identifier}=await send('Page.addScriptToEvaluateOnNewDocument',{source:stub+script});
    await send('Page.navigate',{url});
    await waitFor('location.href==='+JSON.stringify(url)+' && document.readyState==="complete" && typeof queue!=="undefined"');
    await send('Page.removeScriptToEvaluateOnNewDocument',{identifier});
    check(await js('isSecureContext && !errors.length'),url===viewer?'Private viewer origin':'Local encoder origin')
  };
  serve=async e=>{
    const url=e.request.url;
    if(e.resourceType!=='Document'||(url!==viewer&&url!==encoder)){
      await send('Fetch.failRequest',{requestId:e.requestId,errorReason:'AccessDenied'});return
    }
    await send('Fetch.fulfillRequest',{requestId:e.requestId,responseCode:200,
      responseHeaders:[{name:'Content-Type',value:'text/html; charset=utf-8'},
        {name:'Content-Security-Policy',value:"default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"}],
      body:Buffer.from(url===viewer?read('Web/Viewer.html'):'<!doctype html>').toString('base64')})
  };
  await send('Fetch.enable',{patterns:[{urlPattern:'*'}]});
  const rrd=name=>readFileSync(join(out,name+'.rrd'));
  const picture=async frame=>{
    const encoded=frame.toString('base64');
    await js('queue.length=0;window.chrome.webview.dispatchEvent(new MessageEvent("message",{data:{jpeg:'+JSON.stringify(encoded)+'}}));true');
    await waitFor('queue.some(m=>m.op==="displayed")');
    return js('queue.some(m=>m.op==="displayed"&&m.ok) && !queue.some(m=>m.videoMode==="image")')
  };
  const scan='Array.from(document.getElementById("screen").getContext("2d").getImageData(96,80,32,32).data).join()';
  for(const mode of ['avc','both']){
    await load(viewer,adapter);
    check(await picture(rrd('native'))&&await js('document.getElementById("screen").width===3840 && document.getElementById("screen").height===2160'),
      '4K native desktop in Windows viewer '+mode);
    const before=await js(scan);
    await hold(160);
    const choice=await js('queue.find(m=>m.videoMode)?.videoMode||""');
    if(mode==='avc'){
      const msg=obj=>js('window.chrome.webview.dispatchEvent(new MessageEvent("message",{data:'+JSON.stringify(obj)+'}));true');
      const box=()=>js(`(()=>{const c=document.getElementById("screen"),r=c.getBoundingClientRect();
        return {w:r.width,h:r.height,x:r.left,y:r.top,source:c.width,style:c.style.width,screen:innerWidth}})()`);
      const set=viewScale=>msg({viewScale});
      const edges=(...frames)=>msg({frames});
      const move=(x,y)=>({kind:'mousemove',x,y,buttons:0,mods:0});
      const payload=()=>js('queue.flatMap(m=>m.wire||[])');
      const viewExample=async name=>{
        await js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(true))))');
        const {data}=await send('Page.captureScreenshot',{format:'png'});
        writeFileSync(join(out,'view-'+name+'.png'),Buffer.from(data,'base64'))
      };
      const fitBox=await box();
      await viewExample('fit');
      await set(1);
      let current=await box();
      check(current.w===fitBox.screen*1.5&&current.source===3840&&current.x<0,'Viewer menu enlarges the displayed rectangle only');
      await set(2);await set(17);current=await box();
      check(current.w===fitBox.screen*2&&!(await payload()).length,'Scale choices preserve 4K pixels and generate no remote input');
      await set(3);current=await box();
      check(current.w===3840&&current.h===2160&&current.x===Math.round((fitBox.screen-3840)/2),'Original size renders the entire source at 1 to 1 CSS scale');
      await viewExample('original');
      await send('Emulation.setDeviceMetricsOverride',{width:731,height:469,deviceScaleFactor:1.5,mobile:false});
      await waitFor('innerWidth===731&&Math.abs(document.getElementById("screen").getBoundingClientRect().x+1920-innerWidth/2)<=1');
      const resized=await box();
      check(resized.w===3840&&resized.h===2160&&Math.abs(resized.y+1080-469/2)<=1,'Original size keeps its center after a display scale change');
      await send('Emulation.setDeviceMetricsOverride',{width:920,height:654,deviceScaleFactor:1,mobile:false});
      await waitFor('innerWidth===920&&Math.abs(document.getElementById("screen").getBoundingClientRect().x+1920-innerWidth/2)<=1');
      current=await box();
      await edges({kind:'begin',commandID:992,basic:true,lock:false},move(.25,.5),
          {kind:'mousedown',x:.25,y:.5,button:0,buttons:1},{kind:'wheel',x:.25,y:.5,dx:10,dy:-6});
      const mapped=await payload(),targetX=(.25*(current.screen-1)-current.x)/(current.w-1);
      check(mapped.length===4&&mapped.slice(1).every(o=>Math.abs(o.x-targetX)<.00001&&Math.abs(o.y-.5)<.001),
        'Mouse, drag start and scroll target the same pixel at original size');
      await set(0);
      check((await box()).w===3840,'A menu selection cannot change the origin during a drag');
      await edges({kind:'mouseup',x:.25,y:.5,button:0,buttons:0},move(.998,.5));
      await waitFor('document.getElementById("screen").getBoundingClientRect().left<'+(current.x-4));
      await edges(move(.52,.5));
      const stopped=await box();await hold(70);
      check(stopped.x<current.x&&(await box()).x===stopped.x&&(await payload()).at(-1).x>.5,
        'Edge hover pans without a click and stops in the interior');
      await edges(move(.001,.5));await edges({kind:'end'});
      const detached=await box(),count=(await payload()).length;await hold(70);
      check((await box()).x===detached.x&&(await payload()).length===count,'Detaching cancels edge motion and further input');
      await edges({kind:'begin',commandID:993,basic:false,lock:true},move(1,1));
      current=await box();
      check(current.x===current.screen-3840&&(await payload()).at(-1).x===1&&(await payload()).at(-1).y===1,
        'Locked cursor reaches and reveals the last desktop pixel');
      await edges(move(0,0));current=await box();
      check(current.x===0&&current.y===0&&(await payload()).at(-1).x===0,'Locked cursor reaches the first desktop pixel');
      await edges({kind:'end'});await set(0);
      check((await box()).style===''&&await js('queue.some(m=>m.op==="viewScale"&&m.value===0)&&!errors.length'),
        'Fit request acknowledged and local layout fully restored');
    }
    check(await picture(rrd('pointer'))&&before!==await js(scan),'4K lossless tile affects the intended region '+mode);
    const near=await js(scan);
    check(await picture(rrd('sparse-1'))&&near===await js(scan)&&await js(`(()=>{
      const p=document.getElementById("screen").getContext("2d").getImageData(3798,2116,1,1).data;
      return p[0]>225&&p[1]>165&&p[1]<205&&p[2]<25
    })()`),'Distant 4K change keeps the earlier patch '+mode);
    let painted=await picture(rrd('native'));
    for(let i=0;i<4;i++)painted=(await picture(rrd('four-'+i)))&&painted;
    check(painted,'Windows compositor decodes four sparse patches '+mode);
    check(await js(`(()=>{
      const canvas=document.getElementById("screen");
      const ctx=canvas.getContext('2d');
      const gold=(x,y)=>{const p=ctx.getImageData(x,y,1,1).data;
        return p[0]>225&&p[1]>165&&p[1]<205&&p[2]<25};
      const green=ctx.getImageData(110,100,1,1).data;
      return green[0]<30&&green[1]>160&&green[2]<65&&gold(1924,134)&&gold(226,2096)&&gold(3798,2116)
    })()`),'Windows compositor keeps all four marks in their exact locations '+mode);
    if(!existsSync(join(out,mode+'-0.rrd'))||!choice||(mode==='both'&&choice!=='both'))continue;
    for(let i=0;i<3;i++){
      const old=await js(scan);
      check(await picture(rrd(mode+'-'+i))&&old!==await js(scan),'Windows compositor decodes '+mode+' '+i)
    }
    if(existsSync(join(out,'pane-'+mode+'-0.rrd'))){
      const outside=await js(scan);
      const inner='Array.from(document.getElementById("screen").getContext("2d").getImageData(1280,256,180,90).data).join()';
      for(const key of ['0','1','2','stop']){
        const last=await js(inner);
        check(await picture(rrd('pane-'+mode+'-'+key)) && last!==await js(inner) && outside===await js(scan) &&
          await js('document.getElementById("screen").width===3840'),'Clipped video preserves adjacent 4K text '+mode+' '+key)
      }
      const priorStill=await js(inner);
      check(await picture(rrd('pane-'+mode+'-0'))&&priorStill!==await js(inner)&&outside===await js(scan),
        'Distinct movie frame before testing the first still '+mode);
      check(await picture(rrd('start-'+mode))&&priorStill===await js(inner)&&outside===await js(scan),
        'First movie still preserves desktop text despite three initial marks '+mode);
      const illuminated=`(()=>{const p=document.getElementById("screen").getContext("2d").getImageData(3360,1650,1,1).data;
        return Math.abs(p[0]-162)<4&&Math.abs(p[1]-222)<4&&Math.abs(p[2]-121)<4})()`;
      check(await picture(rrd('pane-'+mode+'-0'))&&!await js(illuminated),'New cropped burst '+mode);
      const beforeNotice=await js(inner);
      check(await picture(rrd('mark-'+mode+'-1')) && await js(illuminated) && beforeNotice===await js(inner),
        'Notification keeps current frame '+mode);
      check(await picture(rrd('pane-'+mode+'-1')) && await js(illuminated) && beforeNotice!==await js(inner),
        'Video continues under the adjacent PNG '+mode);
      check(await picture(rrd('mark-'+mode+'-2'))&&!await js(illuminated),'Notification removed '+mode);
      const markBits=`[[88,52],[3360,1650],[308,1940]].reduce((mask,[x,y],i)=>{
        const p=document.getElementById('screen').getContext('2d').getImageData(x,y,1,1).data;
        return Math.abs(p[0]-162)<4&&Math.abs(p[1]-222)<4&&Math.abs(p[2]-121)<4?mask|1<<i:mask
      },0)`;
      check(await js(markBits)===0,'Three clear locations beside movie '+mode);
      for(const wave of [1,2]){
        for(const [index,x] of [80,3344,304].entries()){
          const on=(1<<(index+1))-1,mask=wave===1?on:7^on,old=await js(inner);
          check(await picture(rrd('multi-'+mode+'-'+wave+'-'+x))&&await js(markBits)===mask&&old===await js(inner),
            'Independent mark beside movie '+mode+' '+wave+' '+x)
        }
        if(wave===1){
          const old=await js(inner);
          check(await picture(rrd('pane-'+mode+'-2'))&&old!==await js(inner)&&await js(markBits)===7,
            'Movie continues under three separate PNGs '+mode)
        }
      }
      check(await picture(rrd('repair-'+mode+'-wide')),'Temporary desktop-wide repaint '+mode);
      check(await picture(rrd('repair-'+mode+'-return')),'Full-frame video returns to original text '+mode);
      const duringScroll=await js(scan),duringMovie=await js(inner);
      check(await picture(rrd('repair-'+mode+'-crop'))&&duringMovie!==await js(inner)&&duringScroll===await js(scan),
        'Reacquired key frame only changes the movie '+mode);
      const restoredMovie=await js(inner);
      check(await picture(rrd('repair-'+mode+'-piece'))&&duringScroll!==await js(scan)&&restoredMovie===await js(inner),
        'Background repair does not overwrite live movie pixels '+mode);
      const sharp=await js(scan);
      check(await picture(rrd('repair-'+mode+'-delta'))&&sharp===await js(scan)&&restoredMovie!==await js(inner),
        'Delta frame continues while background stays sharp '+mode);
      const beforeBottom=await js(inner);
      check(await picture(rrd('repair-'+mode+'-bottom'))&&beforeBottom===await js(inner),
        'Background text on last row is independent from movie '+mode);
      const ref=readFileSync(join(out,'text-source.rgba')).toString('base64');
      check(await js(`(()=>{
        const a=Uint8Array.from(atob('${ref}'),ch=>ch.charCodeAt(0));
        const b=document.getElementById('screen').getContext('2d').getImageData(0,2032,640,128).data;
        return a.length===b.length&&a.every((v,i)=>v===b[i])
      })()`),'Every restored text byte matches the reference '+mode);
      check(await picture(rrd(mode+'-0')),'Full motion after clip '+mode)
    }
    const bad=rrd(mode+'-1');bad[18]=70;
    check(!await picture(bad)&&await js('queue.filter(m=>m.videoMode==="image").length===1'),
      'Desktop decoder requests exactly one recovery frame '+mode);
    check(await picture(rrd('native')),'Decode recovers without closing viewer '+mode)
  }
  const shared=`
    window.freed=0;window.chrome.webview.releaseBuffer=()=>freed++;
    window.deliver=n=>{
      const width=n===3?720:n===4?960:1280,height=n===3?1280:n===4?544:720;
      const memory=new ArrayBuffer(width*height*4);
      const p=new Uint32Array(memory);p.fill(0xff4181e4);p.fill(0xff9e1074,width*(n+8),width*(n+20));
      const e=new Event('sharedbufferreceived');
      e.getBuffer=()=>memory;e.additionalData={width,height,refresh:n===0,reduced:false};
      window.chrome.webview.dispatchEvent(e);return true
    };`;
  await load(encoder,shared+read('Web/Motion.js'));
  if(await js('queue.shift()==="ready"')){
    for(let n=0;n<6;n++){
      await js('deliver('+n+')');await waitFor('queue.length>0');
      const result=await js('queue.shift()');
      check(await js('freed==='+String(n+1)),'Read-only video sample released '+n);
      if(result==='unavailable'){
        check(n===0,'No hardware codec keeps image transport available');break
      }
      const data=Buffer.from(result.slice(1),'base64');
      const box={width:n===3?720:n===4?960:1280,height:n===3?1280:n===4?544:720,codec:3,key:result[0]==='K'};
      const validated=Function(read('Web/Display.js')+';return rrAccess') ;
      validated()(data,box);
      check(((n>0&&n<3)||box.key)&&data.length<=4194286,'Chromium H.264 access unit passes real compositor validation '+n)
    }
  }else check(true,'No VideoEncoder leaves normal image transport available');
  assert.deepEqual(await js('errors'),[]);
  await send('Page.navigate',{url:'about:blank'});
  await send('Fetch.disable');serve=null
}
try {
  const info=(await send('Target.getTargets')).targetInfos.find(v=>v.type==='page');
  sid=(await send('Target.attachToTarget',{targetId:info.targetId,flatten:true})).sessionId;
  await send('Page.enable');await send('Runtime.enable');
  await send('Emulation.setFocusEmulationEnabled',{enabled:true});
  await send('Emulation.setDeviceMetricsOverride',{width:920,height:654,deviceScaleFactor:1,mobile:false});
  await page(read('Web/Home.html'),false);
  check((await js('queue[0].op'))==='ready','Windows home ready, no login');
  const example={id:'t',name:'편집실 1',os:'Windows',computer:true,host:'edit.example.ts.net',ips:['100.80.32.11'],open:true,ok:true,online:true,status:'연결 가능'};
  const cards=Array.from({length:90},(_,i)=>({...example,id:'x'+i,name:'컴퓨터 '+i,host:'edit'+i+'.example.ts.net',ips:[]}));
  const model={devices:[example,...cards],running:true,network:'Tailscale 연결됨',self:{...example,id:'me',host:'local.example.ts.net'},lockPointer:false,extraButtons:true,rightLang:true,f18Lang:true,koreanReady:true};
  const setupDemo={...model,setup:{show:true,installed:false,idle:true,version:"0.7.0",tailscale:true},
    sharing:{possible:true,enabled:false},update:{ready:false,automatic:true,idle:true}};
  await js('window.fixture='+JSON.stringify(setupDemo)+';render(fixture);true');
  check(await js("$('setup').open && $('setupGo').textContent==='설치하고 시작' && !document.querySelector('.hero') && !!$('setup').querySelector('.setupIcon svg')"),'Windows installer uses the compact setup sheet');
  await js("$('setupLater').click()");await pump();
  check(homeSent.at(-1)?.op==='cancelInstall' && await js("$('setup').open && $('setupLater').textContent==='취소'"),'A downloaded EXE cannot proceed to a portable viewer');
  await js("$('setupGo').click()");await pump();
  check(homeSent.at(-1)?.op==='installApp'&&homeSent.at(-1).receive===true&&homeSent.at(-1).login===true&&
    !homeSent.find(m=>m.op==='host'),'Both options travel with the fresh install and never arm the portable copy');
  await js("$('initialLogin').click();render(fixture);$('setupGo').click();true");await pump();
  check(homeSent.at(-1)?.receive===true&&homeSent.at(-1)?.login===false,'Opt out of login without losing reception on render');
  await js("$('initialReceive').click();$('initialLogin').click();render(fixture);$('setupGo').click();true");await pump();
  check(homeSent.at(-1)?.receive===false&&homeSent.at(-1)?.login===true&&
    await js("$('setupInfo').textContent.includes('접속만')"),'Opt out of receiving while keeping login');
  await js("$('initialLogin').click();render(fixture);$('setupGo').click();true");await pump();
  check(homeSent.at(-1)?.receive===false&&homeSent.at(-1)?.login===false,'Both Windows install choices can be off');
  check(await js("render({...fixture,setup:{...fixture.setup,preserveSettings:true}});$('setupDefaults').hidden && $('setupText').textContent.includes('유지')"),
    'Windows setup preserves settings when upgrading');
  await js("render(fixture);$('initialReceive').click();$('initialLogin').click();true");
  for (const [width,height,deviceScaleFactor] of [[445,386,1],[620,456,1.5],[1920,1080,2],[1536,864,2.5]]) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor,mobile:false});
    check(await js("$('setupGo').getBoundingClientRect().bottom<=innerHeight && $('setup').scrollWidth<=$('setup').clientWidth && $('initialLogin').getBoundingClientRect().right<innerWidth"),
      'Installer fits '+width+'x'+height+' at '+deviceScaleFactor+'x');
  }
  await send('Emulation.setDeviceMetricsOverride',{width:538,height:408,deviceScaleFactor:1,mobile:false});
  check(await js("$('setup').scrollWidth<=$('setup').clientWidth && $('setupGo').getBoundingClientRect().bottom<=innerHeight && $('setupInfo').textContent.includes('공유')"),'Windows installer states the Tailscale access scope on a small display');
  await js("render({...fixture,setup:{...fixture.setup,show:false,installed:true,login:true},sharing:{pending:true,possible:false,enabled:false}});showSharing();true");
  check(await js("$('hostToggle').checked && !$('hostToggle').disabled && $('login').checked && $('hostHint').textContent.includes('Tailscale')"),
    'A pending Windows host can be paused even before the VPN is online');
  await js("$('hostToggle').click();$('shareClose').click();true");await pump();
  check(homeSent.at(-1)?.op==='host'&&homeSent.at(-1)?.value===false,'Cancel a pending connection before login');
  await js("fixture.setup.installed=true;fixture.sharing={...fixture.sharing,enabled:true,ready:true};render(fixture);true");
  check(await js("!$('setup').open && !$('tips').open && $('count').innerText==='91' && $('receiveState').innerText.includes('접속 대기 중')"),'Installed Windows app opens the list with an accurate online count');
  await js("render({...model,update:{checking:true,progress:35,checkedAt:'오늘'}});showPreferences('updates');true");
  check(await js("!$('updateTransfer').hidden&&$('downloadProgress').value===35&&$('downloadValue').textContent==='35%'&&!$('cancelUpdate').hidden&&$('checkUpdate').disabled&&!$('lastChecked').hidden"),
    'Transfer progress and cancel action reflect the current download');
  await js("$('cancelUpdate').click();true");await pump();
  check(homeSent.at(-1)?.op==='cancelUpdate','Cancel sends one request without applying an update');
  await js("render({...model,update:{checking:false,progress:35}});true");
  check(await js("$('updateTransfer').hidden&&$('cancelUpdate').hidden&&!$('checkUpdate').disabled"),
    'Cancelled downloads do not leave old progress or a disabled retry');
  await js("$('shareClose').click();render(fixture);true");
  const requestsBeforeMenu=homeSent.filter(m=>m.op==='checkUpdate').length;
  await js("homeShortcut('updates');true");await pump();
  check(await js("$('tips').open&&!$('updates').hidden")&&homeSent.filter(m=>m.op==='checkUpdate').length===requestsBeforeMenu+1,
    'Tray menu opens Updates and requests one user-initiated check when idle');
  await js("render({...model,update:{ready:true,idle:false}});homeShortcut('updates');true");await pump();
  check(await js("$('help').classList.contains('available')&&$('applyUpdate').disabled")&&
    homeSent.filter(m=>m.op==='checkUpdate').length===requestsBeforeMenu+1&&!homeSent.some(m=>m.op==='applyUpdate'),
    'Prepared update stays visible without starting a restart or second download');
  await js("$('shareClose').click();render(fixture);$('help').click();$('login').click();true");await pump();
  check(homeSent.at(-1)?.op==='launchAtLogin'&&homeSent.at(-1)?.value===true, 'User controls the Windows login item');
  await js("$('updateTab').click();render({...fixture,setup:{...fixture.setup,show:false},update:{automatic:true,ready:true,idle:false}});true");
  check(await js("!$('setup').open && $('applyUpdate').disabled"),'Pending update is blocked while a connection is active');
  await js("$('automaticUpdates').click()");await pump();
  check(homeSent.at(-1)?.op==='automaticUpdates'&&homeSent.at(-1)?.value===false,'Automatic updates can be disabled');
  await js("$('shareClose').click();render(fixture);$('shareButton').click();true");await pump();
  check(homeSent.at(-1)?.op==='host'&&homeSent.at(-1)?.id==='me'&&!homeSent.at(-1)?.value,'The dashboard pauses receiving directly');
  await js("render({...fixture,sharing:{...fixture.sharing,ready:false,enabled:false,paused:true}});$('shareButton').click();true");await pump();
  check(homeSent.at(-1)?.op==='host'&&homeSent.at(-1)?.value===true,'The same host can resume a saved pause');
  await send('Emulation.setDeviceMetricsOverride',{width:920,height:654,deviceScaleFactor:1,mobile:false});
  await js('render('+JSON.stringify(model)+')');
  await js("render({...model,devices:[{...model.devices[0],inboundOnly:true,open:false}]});true");
  check(await js("$('devices').querySelector('.device').disabled&&$('devices').firstChild.textContent.includes('수신 전용')&&!$('devices').querySelector('.cta')"),'Inbound-only peers are visible without a connection button');
  const sharedOps=homeSent.length;
  check(await js(`$('readyPeers').click();
     $('devices').querySelector('.empty p').textContent.includes('수신 전용')&&
     !$('routeHelp').open&&!!$('devices').querySelector('.primary')`),'No eligible computers shows the sharing direction and next steps');
  await js("$('devices').querySelector('.primary').click();$('routeDocs').click()");await pump();
  check(await js("$('routeHelp').open&&$('routeTitle').textContent.includes('PC')")&&homeSent.at(-1)?.op==='sharingHelp'&&!homeSent.at(-1)?.id,'Only the fixed official guide can be opened');
  await js("$('routeRefresh').click()");await pump();
  check(homeSent.at(-1)?.op==='refresh'&&!homeSent.slice(sharedOps).some(x=>x.op==='open'||x.op==='host'),'Refresh on a one-way share never changes access');
  await js(`render({...model,devices:[{...model.devices[0],open:true,inboundOnly:false,ok:true}]});$('routeRefresh').click();true`);await pump();
  check(await js("scope==='readyPeers'&&current.length===1&&!$('routeHelp').open")&&!homeSent.slice(sharedOps).some(x=>x.op==='open'),'Sharing change reveals a selectable computer without connecting');
  await js(`$('allPeers').click();render({...model,devices:[{...model.devices[0],inboundOnly:true,open:false}]});
    $('query').value='http://100.80.32.11';filter();$('query').focus()`);
  await key('Enter',13);
  check(await js("$('routeHelp').open&&current.length===1")&&!homeSent.slice(sharedOps).some(x=>x.op==='open'),'A portless incoming address opens local sharing help only');
  await js("$('routeClose').click();$('listButton').click();document.querySelector('.more').click();$('peerRoute').click();true");
  check(await js("$('details').open&&$('routeHelp').open&&$('peerNote').textContent.includes('공유')"),'Connection help is available from the alias sheet');
  await js("$('routeClose').click();$('infoClose').click();true");
  await js('render('+JSON.stringify(model)+')');
  check(await js('document.querySelectorAll("#devices .device").length===91 && document.querySelector("footer").getBoundingClientRect().bottom<=innerHeight'),'91-device list scrolls independently');
  await js('document.getElementById("query").value="https://edit.example.ts.net:7443/";filter();document.getElementById("query").focus()');
  await key('Enter',13);
  check((await js('current.length===1'))&&homeSent.at(-1)?.op==='open'&&homeSent.at(-1)?.id==='t','Exact address opens only the matching peer');
  await js('$("query").value="http://100.80.32.11:47831/";filter();$("query").focus()');
  await key('Enter',13);
  check(await js('current.length===1')&&homeSent.at(-1)?.op==='open'&&homeSent.at(-1)?.id==='t','Pasted mobile URL opens a known computer in the native viewer');
  for(const address of ['http://100.80.32.11','http://100.80.32.11:80/','https://edit.example.ts.net/','http://100.80.32.11:47831/#confirm']){
    const previous=homeSent.length;
    await js("$('query').value="+JSON.stringify(address)+";filter();$('query').focus()");
    await key('Enter',13);
    check(homeSent.length===previous+1&&homeSent.at(-1)?.op==='open'&&homeSent.at(-1)?.id==='t','Explicit known address opens the correct device '+address)
  }
  const opened=homeSent.filter(m=>m.op==='open').length;
  for(const q of ['http://unlisted.invalid:47831/','http://100.80.32.11:123/','http://100.80.32.011/','http://100.80.32.11/?redirect=1','http://100.80.32.11.evil/','http://100.80.32.11/#notconfirm','http://100.80.32.11:47831/../','http://100.80.32.11:47831/session','https://','https://unlisted.example.ts.net:7443/','https://edit.example.ts.net:9443/','https://bad@edit.example.ts.net:7443/']){
    await js('document.getElementById("query").value='+JSON.stringify(q)+';filter()');
    await key('Enter',13);
  }
  check(homeSent.filter(m=>m.op==='open').length===opened,'Unlisted addresses and credentials cannot open a peer');
  await js("render({...model,devices:[{...model.devices[0],alias:'100.80.32.1'}]});$('query').focus()");
  for(const q of ['100','100.','100.80','100.80.32.1']){
    await js("$('query').value="+JSON.stringify(q)+";filter()");
    await key('Enter',13);
  }
  check(await js('current.length===1')&&homeSent.filter(m=>m.op==='open').length===opened,'A partial IP cannot open a longer address or a numeric alias');
  await js("render({...model,devices:[{...model.devices[0],name:'편집실 1'},{...model.devices[0],name:'편집실 2',id:'other',open:false,online:false}]});$('query').value='ㅍㅈㅅ';filter();$('query').focus()");
  await key('Enter',13);
  check(await js('current.length===2')&&homeSent.filter(m=>m.op==='open').length===opened,'Ambiguous Korean initials never pick one machine implicitly');
  await js("$('query').value='ㅍㅈㅅ1';filter();$('query').focus()");
  await key('Enter',13);
  check(homeSent.filter(m=>m.op==='open').length===opened+1&&homeSent.at(-1).id==='t','Korean initials plus a number open the exact displayed machine');
  await js("$('listButton').click();render(fixture);document.querySelectorAll('.more')[1].click();$('pinPeer').click();$('saveAlias').click();true");await pump();
  check(homeSent.at(-1)?.op==='alias'&&homeSent.at(-1).localID==='me'&&homeSent.at(-1).id==='x0'&&homeSent.at(-1).pinned,'Save an owner-scoped favorite from device details');
  check(await js(`render({...model,devices:[model.devices[0],{...model.devices[1],pinned:true,open:false,inboundOnly:true}]});
    current[0].id==='t'&&current[1].id==='x0'&&document.querySelector('.device.pinned').disabled&&!document.querySelector('.device.pinned .cta')`),'Pinned incoming shares stay read-only and show no connect action');
  check(await js(`document.querySelector('.inbound .more').click();const checkedPin=$('pinPeer').checked;
    render({...model,self:{...model.self,id:'different'}});checkedPin&&!$('details').open`),'Account change closes the previous computer details');
  check(await js(`render(fixture);const retained=document.querySelector('.device');retained.focus();
    render({...model,devices:[...model.devices.slice(0,-1),{...model.devices.at(-1),ok:false}]});
    document.activeElement===retained&&retained===document.querySelector('.device')&&current.length===91`),'A probe for another computer preserves the selected row in a 91-device list');
  await js("render(fixture);true");
  for(const [width,height,deviceScaleFactor] of [[1920,1080,2],[1440,810,1.5],[620,456,1],[540,408,1.75],[445,386,1],[784,692,1.25],[1280,720,3],[3840,2160,1]]){
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor,mobile:false});
    check(await js('document.documentElement.scrollWidth<=innerWidth && document.querySelector("header").getBoundingClientRect().width<=innerWidth && document.querySelector("footer").getBoundingClientRect().bottom<=innerHeight+1'),'Responsive list '+width+' at '+deviceScaleFactor+'x')
  }
  await send('Emulation.setDeviceMetricsOverride',{width:920,height:654,deviceScaleFactor:1,mobile:false});
  await js('$("listButton").click();$("mobileButton").click()');
  check(await js('$("mobile").open && !$("qr").hidden && $("linkValue").textContent==="http://100.80.32.11:47831/"'),'Local QR and numeric mobile address available from the device screen');
  await js('$("copyLink").click();$("mobileClose").click()');await pump();
  check(homeSent.at(-1)?.op==='copyLink'&&homeSent.at(-1)?.id==='me','Native app owns link copying without an address from JavaScript');
  await js('render({...model,devices:[{...model.devices[0],id:"off",online:false,open:false,ok:false},model.devices[0],{...model.devices[1],open:false,ok:false}]})');
  check(await js('document.querySelector(".device").dataset.key==="t" && document.querySelector(".cta").textContent==="연결"'),'Ready computers and a named Connect action appear first');
  await js("$('listButton').click();homeShortcut('find');true");
  await key('ArrowDown',40);await key('ArrowDown',40,false);
  check(await js("document.activeElement.dataset.key==='t'"),'Down from search selects the first usable computer');
  await key('ArrowDown',40);await key('ArrowDown',40,false);
  check(await js("document.activeElement.dataset.key==='x0'"),'Keyboard selection follows the displayed order');
  await key('ArrowUp',38);await key('ArrowUp',38,false);
  const beforeReturn=homeSent.length;
  await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Enter',code:'Enter',text:'\r',windowsVirtualKeyCode:13});
  await key('Enter',13,false);
  check(homeSent.length===beforeReturn+1&&homeSent.at(-1)?.op==='open'&&homeSent.at(-1)?.id==='t','Return on a selected row opens only that device');
  await js("homeShortcut('find');true");
  await key('ArrowUp',38);await key('ArrowUp',38,false);
  check(await js("document.activeElement.classList.contains('more')&&document.activeElement.dataset.key==='off'"),
    'Non-connectable computers offer information via arrow navigation');
  await key('Escape',27);await key('Escape',27,false);
  check(await js("document.activeElement===$('query')"),'Escape returns row focus to the search field');
  await js('$("onlinePeers").click()');check(await js('current.length===2'),'Online filter keeps unready computers visible');
  await js('$("readyPeers").click()');check(await js('current.length===1 && current[0].id==="t"'),'Ready filter selects immediately available computers only');
  await js('$("allPeers").click();true');
  await js('render('+JSON.stringify(model)+')');
  const host={enabled:false,ready:false,viewer:'',possible:true,screen:true,control:true,others:[{id:'guest',account:'guest@88',name:'다른 계정',address:'100.88.42.10',online:true,checked:false}]};
  async function setSharing(m){await js('render({...model,sharing:'+JSON.stringify(m)+'})')}
  await setSharing(host);
  await js('$("query").value="";filter();$("shareButton").click()');
  check(await js('$("tips").open&&!$("hostToggle").checked&&!$("grants")'),'An existing pause is shown without a grant list');
  await js('$("hostToggle").click()');await pump();
  check(homeSent.at(-1)?.op==='host'&&homeSent.at(-1)?.value===true&&homeSent.at(-1)?.id==='me','Single owner-scoped host toggle');
  await setSharing({...host,enabled:true,ready:true});
  check(await js('!$("sound")&&!$("soundOpt")&&$("shareIntro").textContent.includes("재생 소리")'),'Receiving explains automatic playback and offers no sound switch');
  await setSharing({...host,enabled:true,ready:true,sound:false});
  check(await js('!$("sound")&&!$("soundOpt")')&&!homeSent.some(m=>m.op==='sound'),'A stale audio preference cannot disable the stream');
  check(await js('!$("grants")&&!$("guests")&&$("shareIntro").textContent.includes("별도 승인 없이")'), 'Tailscale scope is shown with no guest approval list');
  await js('$("shareClose").click();document.querySelector(".more").click();$("aliasName").value="원격 PC";$("saveAlias").click();true');await pump();
  check(homeSent.at(-1)?.op==='alias'&&homeSent.at(-1)?.id==='t'&&homeSent.at(-1)?.value==='원격 PC','Local alias targets the selected node only');
  await js('render({...model,devices:[{...model.devices[0],alias:"원격 PC"}]});$("query").value="원격 PC";filter();$("query").focus()');
  await key('Enter',13);
  check(homeSent.at(-1)?.op==='open'&&homeSent.at(-1)?.id==='t','Alias search opens the unique machine');
  await js('$("listButton").click()');
  await setSharing({...host,enabled:true,ready:true,viewer:'Test client'});
  check(await js('!document.querySelector("#devices .device:not(:disabled)") && $("shareButton").innerText==="연결 중지"'),'Incoming connection visible, recursive sessions disabled');
  await js('$("shareButton").click()');await pump();
  check(homeSent.at(-1)?.op==='host'&&homeSent.at(-1)?.value===false,'One click disables sharing');
  await js('$("keyButton").click();true');
  check(await js('$("rightLang").checked && $("f18Lang").checked && !$("capsLang").checked && !$("shiftLang").checked && getComputedStyle($("controlAccess")).display==="none"'), 'Windows shows language defaults and hides Mac permissions');
  await js('$("shiftLang").click();true');await pump();
  check(homeSent.at(-1)?.op==='option'&&homeSent.at(-1)?.id==='shiftLang'&&homeSent.at(-1)?.value===true,'Windows keyboard preference sent to native settings');
  await page(read('Web/Lab.html'));
  await waitFor('queue.some(x=>x.ready)');await pump();
  await key('KeyK',75);
  check(!sent.some(m=>m.op==='input'),'OFF suppresses keys');
  await toggle(true);
  check(frames.filter(f=>f.kind==='begin').length===1 && await js('document.documentElement.textContent.includes("커맨드 모드 ON")'),'Ctrl Shift I once, repeat ignored');
  await key('ControlRight',17,true,2);await key('KeyC',67,true,2);
  check(await js(text('pressed')+'==="R Control + C"'),'Right Control + C');
  await mouse('mousePressed',{button:'left',buttons:1,clickCount:1});
  await mouse('mousePressed',{button:'right',buttons:3,clickCount:1});
  await mouse('mouseMoved',{button:'left',buttons:3,x:250,y:240});
  check(await js(text('buttonsCount')+'==="2개"'),'Two buttons and drag');
  await mouse('mouseWheel',{deltaX:18,deltaY:-36,buttons:3});
  check(await js(text('scroll')+'.includes("18.0") && '+text('scroll')+'.includes("-36.0")'),'Horizontal and vertical wheel');
  await toggle();
  check(await js(text('buttonsCount')+'==="0개" && '+text('keysCount')+'==="0개"'),'All inputs up on OFF');
  await mouse('mouseReleased',{button:'left',buttons:2});await mouse('mouseReleased',{button:'right',buttons:0});
  await key('ControlRight',17,false);await key('KeyC',67,false);
  check(!frames.find(e=>e.code==='KeyI'),'Mode toggle never delivered to the viewer');
  await toggle();
  await mouse('mouseWheel',{deltaX:0,deltaY:-24,modifiers:2});
  check(frames.at(-1)?.pinch===true&&await js(text('pinch')+'==="핀치 확대"'),'Windows lab labels touchpad zoom in');
  await mouse('mouseWheel',{deltaX:0,deltaY:12,modifiers:2});
  check(frames.at(-1)?.pinch===true&&await js(text('pinch')+'==="핀치 축소"'),'Windows lab labels touchpad zoom out');
  await key('ControlLeft',17,true,2);
  await mouse('mouseWheel',{deltaX:0,deltaY:-48,modifiers:2});
  check(frames.at(-1)?.pinch===false&&await js(text('scroll')+'.includes("-48.0")'),'Physical Ctrl plus wheel remains a wheel');
  await key('ControlLeft',17,false);
  await mouse('mousePressed',{button:'back',buttons:8,clickCount:1});
  await mouse('mousePressed',{button:'forward',buttons:24,clickCount:1});
  check(frames.at(-1)?.buttons===24,'Side buttons preserve both bits');
  await mouse('mouseReleased',{button:'forward',buttons:8});
  await mouse('mouseReleased',{button:'back',buttons:0});
  await toggle();
  await hold(1490);
  check(await js('!Array.from(document.documentElement.children).some(x=>x.getAttribute("role")==="status")'),'Temporary notice removed');
  await js("document.getElementById('backToList').click();true");await pump();
  check(sent.some(m=>m.labDone===true),'Lab back button returns to the Windows list');
  await page(read('Tests/Loopback.html'));
  await pump();await toggle();
  check(!frames.at(-1) || frames.at(-1).kind==='end','No input before video is live');
  await waitFor('window.working && queue.some(m=>m.ready)',190);await pump();
  await toggle();await key('MetaLeft',91,true,4);await key('KeyZ',90,true,4);
  await waitFor('received.some(e=>e.code==="KeyZ"&&e.metaKey)');
  check(true,'Local WebRTC video plus shortcut over a data channel');
  await js('document.getElementById("connection").hidden=false');
  await waitFor('received.some(e=>e.kind==="keyup"&&e.code==="MetaLeft")');
  await pump();
  check(frames.at(-1)?.kind==='end','Connection overlay releases held keys');
  await js('document.getElementById("connection").hidden=true');
  await waitFor('queue.some(m=>m.ready)');await pump();
  const before=frames.length;await key('KeyA',65,true,0);
  check(before===frames.length,'No automatic capture after recovery');
  assert.deepEqual(await js('errors'),[]);
  await page(read('Web/Viewer.html'));
  await waitFor('queue.some(m=>m.viewer)');
  await pump();
  const trace=sent.length;
  await js(`window.audioFixture={opened:0,starts:0};window.AudioContext=class {
    state='suspended';currentTime=1;
    constructor(){audioFixture.opened++}
    async resume(){audioFixture.resumed=true;this.state='running'}
    async close(){audioFixture.closed=true}
    createBuffer(c,n,rate){
      audioFixture.format=[c,n,rate];const channels=[new Float32Array(n),new Float32Array(n)];
      return {getChannelData(i){audioFixture[i]=channels[i];return channels[i]}}
    }
    createBufferSource(){return {connect(){},start(t){audioFixture.start=t;audioFixture.starts++}}}
  };window.packet=a=>window.chrome.webview.dispatchEvent(new MessageEvent('message',{data:{audio:a}}));
  packet(btoa(String.fromCharCode(0,64,0,192)))`);
  check(await js('audioFixture.opened===0'),'Audio waits for the first picture with no hardware access');
  await toggle();await key('KeyC',67);await key('KeyC',67,false);
  check(!sent.slice(trace).some(m=>m.wire?.length),'No network input before a live remote image');
  await js('(()=>{const p=document.createElement("canvas");p.width=320;p.height=180;p.getContext("2d").fillRect(0,0,320,180);window.chrome.webview.dispatchEvent(new MessageEvent("message",{data:{jpeg:p.toDataURL("image/jpeg").split(",")[1]}}))})()');
  await waitFor('queue.some(m=>m.op==="displayed"&&m.ok) && queue.some(m=>m.ready)');
  await pump();
  check(await js('document.getElementById("screen").width===320 && document.getElementById("connection").hidden'),'Local viewer decodes a bounded JPEG and acknowledges it');
  check(await js('audioFixture.resumed&&audioFixture.format.join(",")==="2,1,48000" && audioFixture[0][0]===.5 && audioFixture[1][0]===-.5 && audioFixture.start>1'),'First picture starts stereo playback even from a suspended context');
  await js('packet("QQ==");packet("x".repeat(65537));packet("??")');
  check(await js('audioFixture.starts===1&&audioFixture.opened===1'),'Malformed and oversized audio are ignored');
  await js('packet(btoa(String.fromCharCode(0,32,0,0)))');
  check(await js('audioFixture.starts===2&&audioFixture.opened===1')&&!sent.slice(trace).some(m=>m.audio),'Playback continues without a reverse stream or command mode');
  const basicStart=sent.length;
  await mouse('mouseMoved',{x:460,y:327});
  await mouse('mousePressed',{x:460,y:327,button:'left',buttons:1,clickCount:1});
  await mouse('mouseMoved',{x:513,y:360,button:'left',buttons:1});
  await mouse('mouseReleased',{x:513,y:360,button:'left',buttons:0});
  await mouse('mouseWheel',{x:513,y:360,deltaX:4,deltaY:15});
  await key('KeyA',65);await key('KeyA',65,false);
  const basic=sent.slice(basicStart).flatMap(e=>e.wire||[]);
  check(basic.map(e=>e.kind).join(' ')==='begin mousemove mousedown mousemove mouseup wheel keydown keyup'&&
    basic[3].buttons===1&&basic.at(-1).code==='KeyA'&&basic[5].dy===15&&
    await js('!document.querySelector("[role=status]")?.textContent?.includes("커맨드 모드")&&!document.pointerLockElement'),
    'Hover, drag, scroll and typing before the first toggle, without a toast or lock');
  {
    // Chromium emits pixels for DevTools wheels. Supply the other browser
    // unit tags on this isolated test document, leaving the native path intact.
    await js('window.wheelDescriptor=Object.getOwnPropertyDescriptor(WheelEvent.prototype,"deltaMode");true');
    const mode=async n=>js('Object.defineProperty(WheelEvent.prototype,"deltaMode",{configurable:true,get:()=>'+n+'});true');
    const delta=async(n,x,y)=>{
      const start=sent.length;
      await mode(n);await mouse('mouseWheel',{x:460,y:327,deltaX:x,deltaY:y});
      return sent.slice(start).flatMap(m=>m.wire||[]).filter(e=>e.kind==="wheel")
    };
    try{
      const px=await delta(0,-.25,.5),line=await delta(1,-1,2),page=await delta(2,-1,1);
      const size=await js('[Math.round(Math.min(innerWidth,innerHeight*16/9)),Math.round(Math.min(innerHeight,innerWidth*9/16))]');
      check(px.length===1&&!px[0].lines&&px[0].dx===-.25&&px[0].dy===.5,'Fractional wheel pixels survive WebView and .NET without rounding');
      check(line.length===1&&line[0].lines&&line[0].dx===-32&&line[0].dy===64,'Discrete Windows scroll matches the Mac line unit on both axes');
      check(page.length===1&&!page[0].lines&&page[0].dx===-size[0]&&page[0].dy===size[1],'Page wheel width and height exclude desktop margins')
    }finally{
      await js('Object.defineProperty(WheelEvent.prototype,"deltaMode",wheelDescriptor);delete window.wheelDescriptor;true')
    }
  }
  const borderStart=sent.length;
  await mouse('mouseMoved',{x:300,y:12});
  await mouse('mousePressed',{x:300,y:12,button:'left',buttons:1,clickCount:1});
  await mouse('mouseReleased',{x:300,y:12,button:'left',buttons:0});
  const borderEvents=sent.slice(borderStart).flatMap(m=>m.wire||[]);
  check(borderEvents.length===0,'Black bar hover and button-up cannot move the remote cursor or release an unmatched button');
  const dragStart=sent.length;
  const bottomPixel=await js('Math.ceil((innerHeight+innerWidth*9/16)/2)-1');
  await mouse('mousePressed',{x:380,y:bottomPixel,button:'left',buttons:1,clickCount:1});
  await mouse('mouseMoved',{x:461,y:14,button:'left',buttons:1});
  await mouse('mouseReleased',{x:461,y:14,button:'left',buttons:0});
  const dragOut=sent.slice(dragStart).flatMap(m=>m.wire||[]);
  check(dragOut.map(f=>f.kind).join(' ')==='mousedown mousemove mouseup'&&dragOut[0].y>.99&&dragOut[1].buttons===1&&dragOut[2].y===0,
    'Last fractional content pixel is clickable and drags release over the letterbox');
  const pulseStart=sent.length;
  await key('Lang1',21);await key('Lang1',21);await key('Lang1',21,false);
  await key('Lang2',25);await key('Lang2',25,true,0,true);await key('Lang2',25);await key('Lang2',25,false);
  const pulses=sent.slice(pulseStart).flatMap(m=>m.wire||[]);
  check(pulses.filter(f=>f.code==='Lang1'&&f.korean).map(f=>f.kind).join(' ')==='keydown keyup keydown keyup',
    'Windows ordinary Korean key works twice even if the first keyup is missing');
  check(pulses.filter(f=>f.code==='Lang2').map(f=>f.kind).join(' ')==='keydown keyup keydown keyup',
    'Windows ordinary Hanja key ignores auto-repeat and a late keyup');
  const elevated=sent.length;
  await toggle();
  await key('ControlRight',17,true,2);await key('KeyC',67,true,2);
  await mouse('mousePressed',{x:300,y:12,button:'left',buttons:1,clickCount:1});
  await mouse('mouseReleased',{x:300,y:12,button:'left',buttons:0});
  await mouse('mousePressed',{x:459,y:327,button:'left',buttons:1,clickCount:1});
  await toggle();
  const wire=sent.slice(elevated).flatMap(m=>m.wire||[]).filter((e,i)=>i||e.kind!=="end");
  check(wire.filter(e=>e.kind==='mousedown').length===1 && Math.abs(wire.find(e=>e.kind==='mousedown').y-.5)<.01,'Black bars ignored and click mapped to desktop centre');
  check(wire[0].kind==='begin'&&wire.at(-1).kind==='end'&&wire.some(e=>e.code==='ControlRight')&&wire.some(e=>e.code==='KeyC')&&!wire.some(e=>e.code==='KeyI'),'Only active session shortcuts go onto the native transport');
  assert.deepEqual(await js('errors'),[]);
  const from = index=>sent.slice(index).flatMap(e=>e.wire||[]);
  const edges = seq=>seq.filter(e=>e.code).map(e=>e.kind+' '+e.code);
  const event = (code,down=true,mods=0)=>({kind:down?'keydown':'keyup',code,mods});
  const inject = async fr=>{
    await js('window.chrome.webview.dispatchEvent(new MessageEvent("message",{data:{frames:'+JSON.stringify(fr)+'}}))');
    await pump();
  };
  let mark=sent.length;
  await mouse('mouseMoved',{x:460,y:327});await key('KeyB',66);await key('KeyB',66,false);
  check(from(mark).map(e=>e.kind).join(' ')==='begin mousemove keydown keyup'&&
    await js('document.documentElement.textContent.includes("커맨드 모드 OFF")'),
    'Ordinary input resumes after OFF without claiming the keyboard or showing ON');
  for(const [action,vk] of [['BrowserBack',166],['BrowserForward',167],['BrowserRefresh',168],['BrowserStop',169]]){
    mark=sent.length;
    await key(action,vk);await key(action,vk,false);
    check(edges(from(mark)).join(' ')==='keydown '+action+' keyup '+action,'Dedicated Windows shortcut '+action);
    mark=sent.length;
    for(const type of ['rawKeyDown','keyUp']){
      await send('Input.dispatchKeyEvent',{type,code:'Unidentified',key:action,windowsVirtualKeyCode:vk});
      await pump()
    }
    check(edges(from(mark)).join(' ')==='keydown '+action+' keyup '+action,'Browser action without driver code '+action)
  }
  mark=sent.length;
  await toggle();
  await key('AltRight',165,true,1);await key('AltRight',165,false);
  await key('F18',129,true);await key('F18',129,false);
  const korean=from(mark).filter(e=>e.korean);
  check(korean.length===4 && korean.every(e=>e.code==='Lang1') &&
     edges(korean).join(' ')==='keydown Lang1 keyup Lang1 keydown Lang1 keyup Lang1',
     'Windows right Alt or F18 each creates a single Korean pulse');
  mark=sent.length;
  await key('AltRight',165,true,1);await key('Tab',9,true,1);await key('Tab',9,false,1);await key('AltRight',165,false);
  check(edges(from(mark)).join(' ')==='keydown AltRight keydown Tab keyup Tab keyup AltRight',
      'Windows AltRight Tab does not switch the input language');
  mark=sent.length;
  await key('AltRight',165,true,1);
  await mouse('mousePressed',{x:459,y:327,button:'left',buttons:1,clickCount:1});
  await mouse('mouseReleased',{x:459,y:327,button:'left',buttons:0});
  await key('AltRight',165,false);
  check(from(mark).filter(f=>f.kind!=='mousemove').map(f=>f.kind).join(' ')==='keydown mousedown mouseup keyup' &&
      !from(mark).some(e=>e.korean),'Windows Alt click preserves the modifier on both mouse edges');
  await toggle();
  mark=sent.length;
  await inject([{kind:'begin',languageKeys:15},event('CapsLock'),{...event('CapsLock'),repeat:true},event('CapsLock'),event('CapsLock',false),
    event('ShiftLeft',true,1),event('Space',true,1),{...event('Space',true,1),repeat:true},
    event('Space',false,1),event('ShiftLeft',false)]);
  check(edges(from(mark)).join(' ')==='keydown Lang1 keyup Lang1 keydown ShiftLeft keyup ShiftLeft keydown Lang1 keyup Lang1 keydown ShiftLeft keyup ShiftLeft',
      'Caps Lock and Shift Space switch once when enabled and restore held Shift');
  await inject([{kind:'end'}]);
  mark=sent.length;
  await inject([{kind:'begin',languageKeys:0},event('AltRight',true,4),event('AltRight',false),event('F18'),event('F18',false),event('CapsLock'),event('CapsLock',false)]);
  check(edges(from(mark)).join(' ')==='keydown AltRight keyup AltRight keydown F18 keyup F18 keydown CapsLock keyup CapsLock',
      'Disabled remapping leaves Alt, F18 and Caps Lock intact');
  mark=sent.length;
  await inject([event('CapsLock',false),{...event('CapsLock'),repeat:true},event('CapsLock'),event('CapsLock'),
    {...event('CapsLock'),repeat:true},event('KeyA'),{...event('KeyA'),repeat:true},event('KeyA',false),
    event('CapsLock',false),event('CapsLock',false)]);
  check(edges(from(mark)).join(' ')==='keydown CapsLock keydown KeyA keydown KeyA keyup KeyA keyup CapsLock'&&
     from(mark).filter(f=>f.repeat).every(f=>f.code==='KeyA'),'Caps Lock presses coalesce without losing letter repeats');
  await inject([{kind:'end'}]);
  mark=sent.length;
  await inject([{kind:'begin',languageKeys:3},event('AltRight',true,4)]);
  await inject([{kind:'end'}]);await hold(340);await pump();
  check(edges(from(mark)).length===0,'Canceling a pending tap cannot send input after OFF');
  mark=sent.length;
  await inject([{kind:'begin',languageKeys:3,commandID:501},event('ControlLeft',true,2),event('ShiftLeft',true,3)]);
  await inject([{kind:'end'}]);await hold(240);await pump();
  check(!from(mark).some(f=>f.code==='ShiftLeft'||f.code==='ControlLeft') && sent.slice(mark).filter(m=>m.wire).every(m=>m.commandID===501),
    'Quick OFF keeps both Ctrl and Shift local and tags callbacks');
  mark=sent.length;
  await inject([{kind:'begin',languageKeys:3,commandID:502},event('ControlLeft',true,2),event('ShiftLeft',true,3),
    event('Escape',true,3),event('Escape',false,3),event('ControlLeft',false,1),event('ShiftLeft',false)]);
  check(edges(from(mark)).join(' ')==='keydown ControlLeft keydown ShiftLeft keydown Escape keyup Escape keyup ControlLeft keyup ShiftLeft' &&
    sent.slice(mark).filter(m=>m.wire).every(m=>m.commandID===502),'Real Ctrl Shift Esc is complete in the next generation');
  await inject([{kind:'end'}]);
  assert.deepEqual(await js('errors'),[]);
  await quality();
  console.log('OK',count,'headless Chromium checks')
}catch(e){
  console.error('Test error',e.message,'browser:',err.slice(-250));
  try{console.error('diagnostic',await js('JSON.stringify({errors,ready:document.readyState,focus:document.hasFocus(),queue:queue.slice(-2),rtc:window.rtcState})'),sent.slice(-2),frames.slice(-2))}catch{}
  process.exitCode=2
}finally{
  clearTimeout(watchdog);app.stdin.end();browser.kill();app.kill()
}
