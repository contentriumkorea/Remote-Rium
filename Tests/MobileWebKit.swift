// Run only on loopback with Interop's synthetic host. No window, sound or OS input.
import AppKit
import WebKit

@main
enum PhoneWebKit {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        guard CommandLine.arguments.count == 2, let port = UInt16(CommandLine.arguments[1]), port >= 1024,
              let url = URL(string:"http://127.0.0.1:\(port)/") else { exit(2) }
        DispatchQueue.main.asyncAfter(deadline:.now()+17) { print("FAIL WebKit mobile timeout"); exit(3) }
        Task { @MainActor in
            do { try await run(url); exit(0) }
            catch { print("FAIL WebKit mobile",error); exit(1) }
        }
        app.run()
    }
    @MainActor static func run(_ url: URL) async throws {
        let options = WKWebViewConfiguration()
        options.websiteDataStore = .nonPersistent()
        // An offscreen web view has no display or speaker. Retain the native network,
        // image decoder and JS engine while substituting a recording playback sink.
        let stub = """
            Object.defineProperty(document,"hidden",{value:false});
            window.starts=0;
            window.AudioContext=class {
              constructor(){this.state="running";this.currentTime=0}
              createBuffer(n,len){return {getChannelData:()=>new Float32Array(len)}}
              createBufferSource(){return {connect(){},start(){window.starts++}}}
              async resume(){} async close(){}
            };
            """
        options.userContentController.addUserScript(WKUserScript(source:stub, injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let view = WKWebView(frame:.init(x:0,y:0,width:390,height:844),configuration:options)
        func verify(_ script:String,_ title:String, attempts:Int=1) async throws {
            for _ in 0..<attempts {
                do {
                    if try await view.evaluateJavaScript(script) as? Bool == true {
                        print("PASS WebKit mobile",title)
                        return
                    }
                } catch {
                    // Keep transient startup retries. On a single-shot test,
                    // distinguish a bad script from a failed application assertion.
                    if attempts==1 {print("WebKit test script failed",title);throw error}
                }
                try await Task.sleep(nanoseconds:60_000_000)
            }
            print("FAIL WebKit mobile",title)
            if let message = try? await view.evaluateJavaScript("document.querySelector('#message')?.textContent") {
                print(message)
            }
            exit(1)
        }
        view.load(URLRequest(url:url))
        try await verify("typeof connect==='function' && document.querySelector('#connect')!==null",
                         "page loads over native HTTP",attempts:90)
        try await verify("""
          document.documentElement.scrollWidth<=innerWidth &&
          document.body.dataset.entry==="direct" && !begun
          ""","portrait view prepares direct entry without remote input",attempts:10)
        try await verify("ready && negotiated && canvas.width===320 && canvas.height===180 && !$('remote').hidden",
                         "native WebSocket decodes detail frame without a click",attempts:105)
        try await verify("""
            $("pointMode").click(); const direct=!pad && $("pointer").hasAttribute("hidden");
            $("pointMode").click(); direct && pad && $("pointer").getBoundingClientRect().width>0 && !begun
            ""","cursor and touch mode changes do not synthesize a click")
        try await verify("window.starts>=1 && nextSound>0","schedules host audio in test sink",attempts:32)
        try await verify("""
            scale=4;panX=-500;layout();
            const aimX=shown.x+shown.w*lastPoint.x;
            const aimY=shown.y+shown.h*lastPoint.y;
            lastPoint.x>.7 && Math.abs(aimX-stage.clientWidth/2)<1 &&
              Math.abs(aimY-stage.clientHeight/2)<1 && !begun && panX===-500
            ""","off-screen cursor returns to visible image without moving the host or camera")
        try await verify("""
            const kept=lastPoint.x;panX+=32;layout();
            lastPoint.x===kept && !begun && targetVisible(lastPoint)
            ""","a visible cursor survives a small camera adjustment")
        try await verify("""
            $("pointMode").click();panX=500;layout();
            const stale=!targetVisible(lastPoint);
            $("right").click();
            stale && !begun && !$("hint").hidden && $("hint").textContent.includes("두 손가락")
            ""","direct mode rejects toolbar clicks outside the panned view")
        try await verify("""
            $("pointMode").click();
            const recovered=targetVisible(lastPoint) && lastPoint.x<.3 && !begun;
            $("fit").click();follow({x:1,y:1});
            const outer=stage.getBoundingClientRect(),inner=$("pointer").getBoundingClientRect();
            const inside=inner.width>0 && inner.left>=outer.left-1 && inner.right<=outer.right+1 &&
                 inner.top>=outer.top-1 && inner.bottom<=outer.bottom+1;
            follow({x:.5,y:.5});recovered && inside && !begun && scale===1
            ""","return to cursor mode and final-pixel visibility need no remote action")
        try await verify("""
            window.wheelAt=(mode,x,y)=>{
                const box=stage.getBoundingClientRect(),e=new WheelEvent('wheel',{bubbles:true,cancelable:true,
                        deltaMode:mode,deltaX:x,deltaY:y,clientX:box.left+box.width/2,clientY:box.top+box.height/2});
                stage.dispatchEvent(e);return e.defaultPrevented
            };
            wheelAt(0,-.25,.5) && wheelAt(1,-1,2) && wheelAt(2,-1,1) && begun
            ""","portrait pixel, two-axis discrete and single page wheel over the live test socket")
        try await verify("""
            const geometry=()=>{throw Error('unnecessary geometry read')};
            const pixel=rrWheel({deltaMode:0,deltaX:-.25,deltaY:.5},geometry);
            const line=rrWheel({deltaMode:1,deltaX:-1,deltaY:2},geometry);
            const page=rrWheel({deltaMode:2,deltaX:-1,deltaY:1},()=>({width:shown.w,height:shown.h}));
            pixel.dx===-.25 && pixel.dy===.5 && line.lines && line.dx===-32 && line.dy===64 &&
              page.dx===-390 && page.dy===219 && !page.lines
            ""","different units never share a scale or consume letterboxed space")
        try await verify("""
            window.testPointer=(name,mask,type='mouse',id=73,offset=0)=>{
              const box=canvas.getBoundingClientRect();
              stage.dispatchEvent(new PointerEvent(name,{pointerId:id,pointerType:type,buttons:mask,
                clientX:box.left+box.width/2+offset,clientY:box.top+box.height/2,bubbles:true,cancelable:true}))
            };
            testPointer('pointerdown',1);testPointer('pointermove',3);
            testPointer('pointermove',3,'mouse',73,12);
            testPointer('pointermove',2,'mouse',73,12);testPointer('pointerup',0,'mouse',73,12);
            !devicePointer && !touches.size && !previousClick
            ""","chorded mouse drag completes independently of touch")
        try await verify("""
            for(const n of [1,2]){testPointer('pointerdown',1);testPointer('pointerup',0)}
            previousClick?.count===2 && !devicePointer
            ""","physical double-click count preserved")
        try await verify("""
            testPointer('pointerdown',1,'pen');testPointer('pointermove',3,'pen');
            testPointer('pointerdown',1,'touch',77);testPointer('pointerup',0,'touch',77);
            const heldPair=devicePointer?.held.size===2;
            testPointer('pointercancel',0,'pen');
            heldPair && !devicePointer && !previousClick && !touches.size
            ""","pen cancellation releases both buttons and ignores palm contact")
        try await verify("""
            testPointer('pointerdown',32,'pen');testPointer('pointerup',0,'pen');
            !devicePointer && !previousClick && !touches.size
            ""","unassigned eraser is never a left click")
        try await verify("""
            {
            window.stageStroke=(key,action='down',extra={})=>{
              const e=new KeyboardEvent(action==='up'?'keyup':'keydown',
                {key,code:key,cancelable:true,repeat:action==='repeat',...extra});
              if(action==='up')stage.dispatchEvent(e);else stageKey(e);
              return e.defaultPrevented
            };
            const here=document.activeElement===stage;
            const accepted=Array.from(editKeys).every(k=>{let x=stageStroke(k);stageStroke(k,'up');return x});
            here && accepted && !editOwners.size && $('composer').hidden
            }
            ""","focused screen accepts the ten editing keys after a mouse click")
        try await verify("""
            {
            ['Enter','NumpadEnter'].every(code=>{
              const a=stageStroke('Enter','down',{code})&&stageStroke('Enter','repeat',{code});
              stageStroke('Enter','up',{code});return a
            }) && !editOwners.size
            }
            ""","main and keypad Return are consumed just once per press")
        try await verify("""
            {
            const sent=stageStroke('ArrowDown')&&stageStroke('ArrowDown','repeat');
            stage.dispatchEvent(new FocusEvent('blur'));
            const late=!stageStroke('ArrowDown','repeat');stageStroke('ArrowDown','up');
            const local=!stageStroke('Delete','down',{shiftKey:true});stageStroke('Delete','up');
            $('text').value='안전';
            const draft=stageStroke('Backspace')&&document.activeElement===$('text')&&$('text').value==='안전';
            $('text').value='';showKeys(false);focusStage();
            const compose=!stageStroke('Enter','down',{isComposing:true});stageStroke('Enter','up');
            sent && late && local && draft && compose && !stageStroke('Tab') && !editOwners.size
            }
            ""","focus loss, modifiers, unfinished text and Tab stay local")
        try await verify("""
            {
            const ignored=!stageStroke('c','down',{ctrlKey:true})&&!stageStroke('x','repeat');
            const accepted=stageStroke('R','down',{shiftKey:true});
            const first=document.activeElement===$('text')&&$('text').value==='R';
            showKeys(false);focusStage();
            ignored&&accepted&&first&&$('keyboardLabel').textContent==='초안'&&$('keyboard').classList.contains('hasDraft')
            }
            ""","a printable key opens a visible local draft once; no modifier or old repeat")
        try await verify("""
            {
            const restored=stageStroke('Enter')&&document.activeElement===$('text');
            const retry=new KeyboardEvent('keydown',{key:'Enter',code:'Enter',cancelable:true,repeat:true});
            $('text').dispatchEvent(retry);
            const retained=retry.defaultPrevented&&$('text').value==='R';
            $('text').value='';showKeys(false);focusStage();
            restored&&retained&&!$('keyboard').classList.contains('hasDraft')
            }
            ""","held Return opens a hidden draft without sending the text")
        try await verify("""
            {
            const opened=!stageStroke('Process')&&document.activeElement===$('text')&&!$('text').value;
            showKeys(false);focusStage();
            stageStroke('🙂');const scalar=$('text').value==='🙂'&&$('text').selectionStart===2;
            $('text').value='';showKeys(false);focusStage();
            opened&&scalar
            }
            ""","composition starts in the field and a supplementary character stays intact")
        try await verify("""
            {
            $('keyboard').click();$('text').value='글자';$('text').setSelectionRange(1,1);
            $('keyboard').focus();$('keyboard').click();
            const closed=$('composer').hidden&&document.activeElement===stage&&$('keyboardLabel').textContent==='초안';
            const continued=stageStroke('X')&&document.activeElement===$('text')&&$('text').value==='글X자';
            $('text').value='';$('keyboard').click();
            closed&&continued&&document.activeElement===stage&&!$('keyboard').classList.contains('hasDraft')
            }
            ""","keyboard close restores focused screen and caret for a subsequent hardware key")
        try await verify("""
            {
            $('keyboard').click();
            $('text').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',code:'Escape'}));
            const kept=document.activeElement===$('text')&&!$('composer').hidden;
            $('keyboard').focus();showKeys(false);
            const stayed=document.activeElement===$('keyboard');
            focusStage();kept&&stayed&&document.activeElement===stage
            }
            ""","scripted Escape and noninteractive hide do not choose the remote target")
        try await verify("""
            tap({x:.5,y:.5},0); $("right").click();
            events({kind:'wheel',x:.5,y:.5,dx:0,dy:10});
            $("keyboard").click(); $("text").value='안녕 Remote Rium'; $("text").dispatchEvent(new Event('input')); $("commit").click();
            document.querySelector('[data-key="Enter"]').click(); begun && $("text").value===""
            ""","tap, secondary click, scroll and Korean composition")
        try await verify("""
            window.testEdit=(key,action='down',mods={})=>{
              const e=new KeyboardEvent(action==='up'?'keyup':'keydown',
                {key,code:key,cancelable:true,repeat:action==='repeat',...mods});
              $('text').dispatchEvent(e);return e.defaultPrevented
            };
            $('text').focus();$('text').value='가';testEdit('Backspace');
            $('text').value='';$('text').dispatchEvent(new Event('input'));
            const ignored=!testEdit('Backspace','repeat');
            testEdit('Backspace','up');ignored && editOwners.size===0
            ""","draft deletion stays local when a repeat arrives after clearing")
        try await verify("""
            const orphan=!testEdit('Delete','repeat');testEdit('Delete','up');
            const chord=!testEdit('ArrowDown','down',{shiftKey:true});testEdit('ArrowDown','up');
            orphan && chord && editOwners.size===0
            ""","orphan repeat and Shift selection do not issue editing keys")
        try await verify("""
            ["Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown"].every(code=>{
               const handled=testEdit(code);testEdit(code,'up');return handled
            }) && editOwners.size===0
            ""","ten fresh editing keys work with an empty focused composer")
        try await verify("""
            const sent=testEdit('ArrowRight')&&testEdit('ArrowRight','repeat');
            // This offscreen view never owns system focus. Deliver the element's blur explicitly.
            $('text').blur();$('text').dispatchEvent(new FocusEvent('blur'));$('text').focus();
            const paused=!testEdit('ArrowRight','repeat');
            testEdit('ArrowRight','up');sent && paused && editOwners.size===0
            ""","composer blur rejects old repeat input")
        try await verify("""
            $('commit').click(); $('text').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter'}));
            $('text').dispatchEvent(new CompositionEvent('compositionstart'));
            $('text').value='ㅎ'; $('text').dispatchEvent(new Event('input')); $('commit').click();
            $('text').value==='ㅎ'
            ""","empty commits and unfinished Hangul never submit")
        try await verify("""
            $('text').value='가'.repeat(127)+'👩‍💻'+'나'.repeat(889)+'🙂끝';
            $('text').dispatchEvent(new CompositionEvent('compositionend'));
            $('text').dispatchEvent(new Event('input'));
            $('text').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter'}));
            const preserved=$('text').value.length===1024;
            $('commit').click(); preserved && $('text').value==='' && $('commit').disabled
            ""","the IME return key confirms composition and a deliberate tap sends 1024 units")
        try await verify("""
            $('text').value='글'.repeat(1025); $('text').dispatchEvent(new Event('input')); $('commit').click();
            const warning=!$('composeInfo').hidden && $('commit').disabled && $('text').value.length===1025;
            $('text').value=''; $('text').dispatchEvent(new Event('input'));
            warning && $('composeInfo').hidden
            ""","oversized text remains editable and sends no partial input")
        try await verify("""
            $('app').style.cssText='width:568px;height:145px';
            placeControls();layout();
            const touchable=id=>{
              const node=$(id),r=node.getBoundingClientRect();
              return r.left>=0 && r.right<=568 && r.top>=0 && r.bottom<=145 && r.height>=38 &&
                node.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2))
            };
            stage.clientWidth>300 && stage.clientHeight>60 && touchable('text') && touchable('keyboard')
            ""","compact controls leave room for remote screen and keyboard")
        try await verify("""
            $('app').style.cssText='width:390px;height:230px';
            placeControls();layout();
            ['keyboard','leave','text','commit'].every(id=>{
              const node=$(id),r=node.getBoundingClientRect();
              return r.bottom<=230 && node.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2))
            })
            ""","all primary buttons can be pressed above the software keyboard")
        try await Task.sleep(nanoseconds:180_000_000)
        try await verify("""
          testPointer('pointerdown',1);testPointer('pointermove',17);
          const stillHeld=devicePointer?.held.size===2;
          $("leave").click(); stillHeld && !devicePointer && !socket && !context && !ready && canvas.width===1 && $("remote").hidden
          ""","disconnect clears the remote screen and input")
    }
}
