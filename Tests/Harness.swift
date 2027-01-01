import AppKit
import WebKit
import CoreImage

// Built into an isolated, non-activating QA app only. No real peers are opened.
final class Harness {
    unowned let client: Client
    let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    var tests = 0
    var wireEvents = [Frame]()
    init(_ c: Client) { client = c }
    func expect(_ truth: Bool, _ name: String) {
        print(truth ? "PASS" : "FAIL", name)
        fflush(stdout)
        if !truth { exit(2) }
        tests += 1
    }
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) {
            print("timeout")
            exit(3)
        }
        Task { @MainActor in
            do { try await self.run() } catch {
                print("error", error)
                exit(1)
            }
        }
    }
    @MainActor func wait(_ ms: Int = 280) async throws {
        try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }
    @MainActor func key(
        _ code: UInt16 = 34, _ type: NSEvent.EventType = .keyDown,
        _ mods: NSEvent.ModifierFlags = [.control, .shift], again: Bool = false
    ) -> Bool {
        let e = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: mods, timestamp: 0,
            windowNumber: client.window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: again, keyCode: code)!
        return client.consume(e)
    }
    @MainActor func snap(_ w: WKWebView, _ name: String) async throws {
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        let im = try await w.takeSnapshot(configuration: config)
        let data = NSBitmapImageRep(data: im.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        try data.write(to: dir.appendingPathComponent(name + ".png"))
    }
    @MainActor func run() async throws {
        let c = client
        for _ in 0..<50 {
            if c.loaded { break }
            try await wait(100)
        }
        expect(c.loaded, "Home isolated page loaded")
        expect(!NSApp.isActive && !c.window.isVisible, "Test application stays in background")
        let host = Machine(
            id: "self", name: "Studio Mac mini", os: "macOS", host: Inventory.hostname("local.example.ts.net"),
            online: true, local: true, ips: ["100.80.32.10"], user: 10)
        c.inventory = Inventory(running: true, state: "Running", dns: true, me: host, peers: [])
        c.checks.record("self", .ready)
        c.renderHome()
        try await wait()
        let initial = try await c.home.evaluateJavaScript("document.body.innerText")
        expect((initial as? String)?.contains("아직 연결할 컴퓨터가 없습니다") == true, "Empty list and no sign-in form")
        try await snap(c.home, "empty")
        let peers = [
            Machine(
                id: "edit", name: "편집실 01", os: "windows", host: Inventory.hostname("edit01.example.ts.net"),
                online: true, local: false, ips: ["100.80.32.11"], user: 10),
            Machine(
                id: "studio", name: "스튜디오 Mac Studio", os: "macOS",
                host: Inventory.hostname("studio.example.ts.net"), online: true, local: false,
                ips: ["100.80.32.12"], user: 10),
            Machine(
                id: "fx", name: "그래픽 워크스테이션", os: "windows", host: Inventory.hostname("fx.example.ts.net"),
                online: false, local: false, ips: ["100.80.32.13"], user: 10),
        ]
        c.inventory = Inventory(running: true, state: "Running", dns: true, me: host, peers: peers)
        c.checks.record("studio", .ready)
        c.checks.record("edit", .ready)
        c.renderHome()
        try await wait()
        let count = try await c.home.evaluateJavaScript(
            "document.querySelectorAll('#devices .device:not(:disabled)').length")
        expect(count as? Int == 2, "Online, offline, this Mac")
        _ = try await c.home.evaluateJavaScript("""
            const extra={...model.devices[1],name:"촬영용 MacBook Pro",id:"camera",ips:["100.80.32.14"],host:"camera.example.ts.net"};
            render({...model,devices:[...model.devices.slice(0,2),extra,model.devices[2]],sharing:{...model.sharing,enabled:true,ready:true}});
            true
            """)
        try await wait(710)
        // Drive appearance within the invisible fixture only. Never change the Mac setting.
        let original = c.window.appearance
        for (theme, label) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            c.window.appearance = NSAppearance(named:theme)
            try await wait(320)
            let painted = try await c.home.evaluateJavaScript("""
                (()=>{const names=Array.from(document.querySelectorAll('.device .name'));
                return matchMedia('(prefers-color-scheme: \(label))').matches &&
                  names.length===4 && names.every(el=>el.scrollWidth<=el.clientWidth+1) &&
                  $('sidebar').getBoundingClientRect().right<$('devices').getBoundingClientRect().left &&
                  document.querySelectorAll('.device .art use').length===4 &&
                  getComputedStyle($('devices')).overflowY==='auto'})()
                """)
            expect(painted as? Bool == true,"Native appearance and list layout: "+label)
            try await snap(c.home, label == "light" ? "devices" : "devices-dark")
        }
        c.window.appearance = original
        try await wait(280)
        let fold = try await c.home.evaluateJavaScript("""
            homeShortcut('sidebar');
            const folded=$('sidebar').getBoundingClientRect().width===0 &&
              $('sidebarToggle').getAttribute('aria-expanded')==='false';
            homeShortcut('sidebar');homeShortcut('find');
            folded && document.activeElement===$('query') && $('sidebar').getBoundingClientRect().width>100
            """)
        expect(fold as? Bool == true,"Sidebar collapses and search receives focus within the home view")
        let nav = try await c.home.evaluateJavaScript("""
            (()=>{
              const press=(key,isComposing=false)=>document.activeElement.dispatchEvent(
                new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true,isComposing}));
              press('ArrowDown',true);
              if(document.activeElement!==$('query'))return false;
              press('ArrowDown');press('ArrowDown');
              const second=document.activeElement;
              render({...model,loading:true});
              if(document.activeElement!==second||second.dataset.key!=='studio')return false;
              press('ArrowUp');
              if(document.activeElement.dataset.key!=='edit')return false;
              press('Escape');
              if(document.activeElement!==$('query'))return false;
              $('query').blur();render({...model,loading:false});return true
            })()
            """)
        expect(nav as? Bool == true,"Search navigation respects IME composition and retains selection on refresh")
        let qrCheck = try await c.home.evaluateJavaScript("""
            $('mobileButton').click();
            $('mobile').open && !$('qr').hidden &&
              $('linkValue').textContent==='http://100.80.32.10:47831/' && !$('copyLink').disabled
            """)
        expect(qrCheck as? Bool == true, "Local mobile link uses only the current Tailscale IP and port")
        let secureQR = try await c.home.evaluateJavaScript("""
            (() => {
                const share = { ...model.sharing, httpsAvailable:true, httpsEnabled:true, webStatus:'both',
                    mobileLink:'https://other.example.ts.net/' };
                render({...model,sharing:share});
                if (!$('mobile').open || mobileURL().startsWith('https:')) return false;
                render({...model,sharing:{...share,mobileLink:'https://local.example.ts.net/'}});
                return $('mobile').open && $('mobileHTTPS').checked && !$('mobileHTTPS').disabled &&
                  $('linkValue').textContent==='https://local.example.ts.net/' &&
                  $('shortAddress').textContent.includes('http://100.80.32.10/') &&
                  !$('qr').hidden && $('copyLink').getBoundingClientRect().bottom<=innerHeight
            })()
            """)
        expect(secureQR as? Bool == true,"Live mobile dialog uses only its own HTTPS name and shows an active port-free address")
        try await wait(640)
        let switchReady = try await c.home.evaluateJavaScript("""
            getComputedStyle($('mobileHTTPS')).backgroundColor===getComputedStyle($('copyLink')).backgroundColor
            """)
        expect(switchReady as? Bool==true,"HTTPS switch visually agrees with the active address")
        try await snap(c.home, "link")
        let six = try await c.home.evaluateJavaScript("""
            (()=>{
                const saved=model;
                render({...model,sharing:{...model.sharing,mobileAddress:'fd7a:115c:a1e0::1'}});
                const allowed=mobileURL()==='https://local.example.ts.net/'&&!$('shortAddress').textContent;
                render(saved);return allowed
            })()
            """)
        expect(six as? Bool == true,"IPv6-only address keeps the HTTPS link without promising a port-80 redirect")
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        for target in ["100.80.32.10","100.127.255.254","fd7a:115c:a1e0::12",
                       "fd7a:115c:a1e0:abcd:1234:1234:1234:abcd","https://local.example.ts.net/",
                       "https://"+String(repeating:"a",count:63)+".example.ts.net/",
                       "https://"+String(repeating:"b",count:63)+"."+String(repeating:"studio.",count:23)+"example.ts.net/"] {
            let url = target.hasPrefix("https://") ? target : BrowserRequest.link(target)
            let result = try await c.home.evaluateJavaScript(
                "drawLink('"+url+"') && $('qr').toDataURL().split(',')[1]")
            guard let encoded=result as? String, let bytes=Data(base64Encoded:encoded),
                  let image=CIImage(data:bytes) else { throw LookupError.invalid }
            let text=(detector?.features(in:image).first as? CIQRCodeFeature)?.messageString
            expect(text==url,"System QR decoder verifies a mobile connection URL")
        }
        _ = try await c.home.evaluateJavaScript("$('mobileClose').click();true")
        let grid = try await c.home.evaluateJavaScript("""
            $('devices').getBoundingClientRect().top < $('self').getBoundingClientRect().top &&
              $('devices').querySelector('.cta')?.textContent==='연결' && !$('dial')
            """)
        expect(grid as? Bool == true, "Computer rows and direct actions precede local status")
        _ = try await c.home.evaluateJavaScript("""
            window.demo=JSON.parse(JSON.stringify(model));
            window.wizard=(opts={},share={},other={})=>{
              render({...demo,setup:{...demo.setup,show:true,...opts},sharing:{...demo.sharing,...share},...other});
              return $('setupTitle').textContent
            };
            wizard({installed:true,directSetup:true},{screen:false,control:false});
            """)
        try await wait()
        let canInstall = try await c.home.evaluateJavaScript("""
            $('setup').open && !$('checklist').hidden && !$('setupScreen').disabled && !$('setupControl').disabled &&
            $('setupTail').disabled && $('setupLater').hidden &&
            !document.querySelector('#setup .hero') && document.querySelector('#setup .setupIcon svg')!==null
            """)
        expect(canInstall as? Bool == true, "First launch checks Tailscale and both Mac permissions in the compact setup sheet")
        try await snap(c.home, "install")
        let selected = try await c.home.evaluateJavaScript("""
            $('initialReceive').checked&&$('initialLogin').checked&&!$('setupDefaults').hidden&&
            $('setupInfo').textContent.includes('공유') && $('setupDefaults').textContent.includes('백그라운드')
            """)
        expect(selected as? Bool == true, "Fresh Mac setup discloses access with both options on")
        let retained = try await c.home.evaluateJavaScript("""
            $('initialReceive').click(); wizard({installed:true,directSetup:true},{screen:false,control:false});
            !$('initialReceive').checked && $('initialLogin').checked && $('setupScreen').parentElement.hidden && $('setupInfo').textContent.includes('접속만')
            """)
        expect(retained as? Bool == true, "Mac refresh preserves a viewer-only selection")
        let preserve = try await c.home.evaluateJavaScript("""
            wizard({installed:true,preserveSettings:true},{screen:true,control:false});
            $('setupDefaults').hidden && $('setupInfo').textContent.includes('유지') &&
            $('setupScreen').disabled && !$('setupControl').disabled
            """)
        expect(preserve as? Bool == true, "Mac installer explains settings preservation on upgrade")
        let finder = try await c.home.evaluateJavaScript("""
            render(demo);wizard({installed:true,directSetup:true});
            $('setup').open && $('initialReceive').checked && $('initialLogin').checked &&
            $('setupGo').textContent==='시작하기' && $('setupScreen').disabled && $('setupControl').disabled
            """)
        expect(finder as? Bool == true, "Finder copy offers the same visible defaults before enrollment")
        let pending = try await c.home.evaluateJavaScript("""
            wizard({installed:true,login:true},{possible:false,enabled:false,pending:true,ready:false});
            showSharing();
            $('hostToggle').checked && !$('hostToggle').disabled && $('login').checked &&
            $('hostHint').textContent.includes('Tailscale')
            """)
        expect(pending as? Bool == true, "Waiting for Tailscale stays visible and can be cancelled")
        _ = try await c.home.evaluateJavaScript("$('shareClose').click();true")
        let disconnected = try await c.home.evaluateJavaScript("""
            wizard({tailscale:false},{},{running:false,loading:false,devices:[]});
            !$('setup').open && $('devices').textContent.includes('Tailscale 다운로드')
            """)
        expect(disconnected as? Bool == true, "Missing Tailscale offers the download from the list")
        let prompt = try await c.home.evaluateJavaScript("""
            wizard({},{enabled:false,possible:true,ready:false},{trusted:false});
            !$('setup').open && !$('tips').open && !$('self').hidden && !model.sharing.enabled
            """)
        expect(prompt as? Bool == true, "Installed copy starts directly at the list even without permissions")
        let onlyViewer = try await c.home.evaluateJavaScript("""
            showPreferences('keys');
            !$('controlAccess').hidden&&!model.sharing.enabled&&!$('screenButton')
            """)
        expect(onlyViewer as? Bool == true, "Viewer does not need screen capture")
        let screen = try await c.home.evaluateJavaScript("""
            wizard({},{enabled:true,ready:false,possible:true,screen:false,control:false},{trusted:false});
            showSharing();
            !!$('screenButton') && !!$('controlButton') && $('hostToggle').checked
            """)
        expect(screen as? Bool == true, "System permissions are available together and receiving can be paused")
        try await wait()
        try await snap(c.home,"permission")
        let accessibility = try await c.home.evaluateJavaScript("""
            $('screenButton').click();
            const retryAvailable=!$('restart').hidden;
            wizard({},{enabled:true,ready:false,screen:true,control:false},{trusted:false});
            retryAvailable && !$('screenButton') && !!$('controlButton')
            """)
        expect(accessibility as? Bool == true, "Restart and resume from next ungranted permission")
        let complete = try await c.home.evaluateJavaScript("""
            wizard({},{enabled:true,ready:true,screen:true,control:true});
            $('receiveState').innerText.includes('접속 대기') && !$('screenButton') && !$('controlButton') && !$('grants')
            """)
        expect(complete as? Bool == true, "No per-device prompts after Mac permissions")
        try await wait()
        try await snap(c.home,"sharing")
        let direction = try await c.home.evaluateJavaScript("""
            $('shareClose').click();
            const sharee={...demo.devices[0],id:'incoming',name:'디자인팀 · 32.75',os:'기기',ips:['100.80.32.75'],host:'',online:true,open:false,inboundOnly:true,hiddenName:true};
            render({...demo,devices:[sharee]});
            $('direction').textContent.includes('공유') && $('devices').querySelector('.device').disabled &&
                $('devices').textContent.includes('수신 전용') && !$('devices').querySelector('.cta') && $('count').textContent==='1'
            """)
        expect(direction as? Bool == true, "One-way shares display separately and have no open action")
        let incomingList = try await c.home.evaluateJavaScript("""
            window.sharedList=Array.from({length:7},(_,i)=>({...sharee,id:'guest'+i,
             ips:['100.80.32.'+(75+i)],name:['디자인팀','촬영팀','공유 기기','편집팀','편집팀','공유 기기','디자인팀'][i]+' · 32.'+(75+i), online:i<5,ok:false}));
            render({...demo,devices:sharedList});
            $('incomingPeers').click();
            $('direction').textContent.includes('공유')&&$('incomingCount').textContent==='7'&&
              $('devices').querySelectorAll('.more').length===7&&!$('devices').querySelector('.device:enabled')
            """)
        expect(incomingList as? Bool == true,"Seven shared devices can be inspected without offering an outbound connection")
        try await wait(240)
        try await snap(c.home,"incoming")
        let sharingHelp = try await c.home.evaluateJavaScript("""
            $('routeButton').click();
            $('routeHelp').open&&$('routeSummary').textContent.includes('7대')&&
            $('routeTitle').textContent.includes('Mac')&&$('routeRefresh').textContent==='다시 확인'
            """)
        expect(sharingHelp as? Bool == true, "Local sharing help explains direction without modifying the tailnet")
        try await wait(150)
        try await snap(c.home,"connection-help")
        let routeReady = try await c.home.evaluateJavaScript("""
            render({...demo,devices:[...sharedList,...demo.devices]});
            const visible=$('routeState').textContent.includes('3대');
            $('routeRefresh').click();
            visible && !$('routeHelp').open && current.length===3 && current.every(eligible)
            """)
        expect(routeReady as? Bool == true, "Newly available computers can be selected without opening a session by surprise")
        let routeOnly = try await c.home.evaluateJavaScript("""
            render({...demo,devices:sharedList});
            const reason=$('devices').textContent.includes('7대')&&!!$('devices').querySelector('.primary');
            $('devices').querySelector('.primary')?.click();
            const shown=$('routeHelp').open;$('routeClose').click();$('allPeers').click();
            render({...demo,devices:[{...sharedList[0],pinned:true},...demo.devices,...sharedList.slice(1)]});
            reason&&shown&&current[0].id==='edit'&&current[4].id==='guest0'&&
            !$('devices').querySelector('.inbound .cta')&&$('direction').hidden
            """)
        expect(routeOnly as? Bool == true,"One-way shares are grouped below computers even when pinned")
        try await wait(150)
        try await snap(c.home,"mixed-devices")
        let changed = try await c.home.evaluateJavaScript("""
            $('allPeers').click();render({...demo,devices:[...demo.devices,...sharedList]});
            $('readyPeers').click();const readyOnly=current.length===3;
            $('incomingPeers').click();const incomingOnly=current.length===7;
            $('onlinePeers').click();const onlineOnly=current.length===8;
            $('allPeers').click();render({...demo,devices:[sharee]});
            readyOnly && incomingOnly && onlineOnly && current.length===1
            """)
        expect(changed as? Bool == true,"Ready, incoming and online filters track connection direction")
        let info = try await c.home.evaluateJavaScript("""
            $('devices').querySelector('.more').click();
            $('details').open&&$('peerNote').textContent.includes('기기 이름')&&$('peerInfo').textContent.includes('32.75')
            """)
        expect(info as? Bool == true, "Redacted peer explains the local alias action")
        _ = try await c.home.evaluateJavaScript("$('infoClose').click();render(demo);true")
        try await wait()
        let saved = try await c.home.evaluateJavaScript("""
            $('devices').querySelector('.more').click();$('aliasName').value='회의실 PC';$('saveAlias').click();true
            """)
        try await wait()
        let nativeName = try await c.home.evaluateJavaScript("$('query').value='회의실 PC';filter();current.length===1&&current[0].id==='edit'")
        expect(saved as? Bool == true && nativeName as? Bool == true && c.label(peers[0]) == "회의실 PC",
            "Native alias round trip and search")
        let initials = try await c.home.evaluateJavaScript("""
            $('query').value='ㅎㅇㅅ';filter();
            current.length===1 && current[0].id==='edit'
            """)
        expect(initials as? Bool == true, "Korean initials find a saved local alias")
        c.rename(["id":"edit","value":""])
        _ = try await c.home.evaluateJavaScript("""
            $('listButton').click();$('devices').querySelectorAll('.more')[1].click();
            $('pinPeer').click();$('saveAlias').click();true
            """)
        try await wait()
        let pinned = try await c.home.evaluateJavaScript("""
            current[0].id==='studio' && $('devices').querySelector('.device').classList.contains('pinned')
            """)
        expect(pinned as? Bool == true && c.isFavorite(peers[1]), "Persist local pin and move it to the top")
        try await wait()
        try await snap(c.home, "pinned")
        let pinInfo = try await c.home.evaluateJavaScript("""
            $('devices').querySelector('.more').click();
            $('pinPeer').checked && $('saveAlias').getBoundingClientRect().bottom<=innerHeight
            """)
        expect(pinInfo as? Bool == true, "Device sheet reflects the pin without losing access to Save")
        try await wait(260)
        try await snap(c.home, "device-details")
        _ = try await c.home.evaluateJavaScript("$('infoClose').click();true")
        var switched = host
        switched.user += 1
        c.inventory = Inventory(running:true, state:"Running", dns:true, me:switched, peers:peers)
        expect(!c.isFavorite(peers[1]), "A pin never crosses local Tailscale accounts")
        c.inventory = Inventory(running:true, state:"Running", dns:true, me:host, peers:peers)
        c.rename(["id":"studio","value":"","pinned":false])
        expect(!c.isFavorite(peers[1]), "Unpin restores normal ordering")
        let transfer = try await c.home.evaluateJavaScript("""
            $('query').value='';
            render({...demo,setup:{...demo.setup,installed:true,show:false},update:{automatic:true,checking:true,
                progress:65,status:'새 버전을 내려받고 있습니다.',checkedAt:'오늘 오후 3:10'}});
            showPreferences('updates');
            !$('updateTransfer').hidden && $('downloadProgress').value===65 && $('downloadValue').textContent==='65%' &&
              !$('cancelUpdate').hidden && $('checkUpdate').disabled && $('applyUpdate').hidden &&
              $('lastChecked').textContent.includes('오후 3:10')
            """)
        expect(transfer as? Bool == true,"Update progress matches the signed length and exposes only a cancel action")
        try await wait(400)
        try await snap(c.home,"updates")
        let noTransfer = try await c.home.evaluateJavaScript("""
            render({...demo,update:{automatic:true,checking:false,progress:65}});
            $('updateTransfer').hidden && $('cancelUpdate').hidden && !$('checkUpdate').disabled &&
              !$('checkUpdate').hidden && $('downloadProgress').value===0
            """)
        expect(noTransfer as? Bool == true,"Cancelling or finishing a check clears visual progress before rechecking")
        let update = try await c.home.evaluateJavaScript("""
            $('query').value='';render({...demo,update:{automatic:true,ready:true,idle:false}});showPreferences('updates');
            !$('applyUpdate').hidden&&$('applyUpdate').disabled&&$('automaticUpdates').checked
            """)
        expect(update as? Bool == true, "Updating is deferred during a remote session")
        let updateShortcut = try await c.home.evaluateJavaScript("""
            $('shareClose').click();render({...demo, setup:{...demo.setup,installed:true,show:false},update:{ready:true,idle:true}});
            homeShortcut('updates');
            $('help').classList.contains('available') && $('tips').open && !$('updates').hidden &&
              !$('applyUpdate').hidden && !$('applyUpdate').disabled
            """)
        expect(updateShortcut as? Bool == true, "Mac app and status menus open staged update details without applying it")
        _ = try await c.home.evaluateJavaScript("$('shareClose').click();render(demo);true")
        try await wait()
        try await snap(c.home, "setup")
        let malicious = try await c.home.evaluateJavaScript("""
            render({...demo,devices:[{...demo.devices[0],name:'<img onerror=alert(1)>',alias:'<b>작업실</b>'}]});
            !$('devices').querySelector('img,b')&&$('devices').textContent.includes('<b>')
            """)
        expect(malicious as? Bool == true, "Device names and aliases are text only")
        _ = try await c.home.evaluateJavaScript("render(demo);true")
        for q in [
            "편집실", "ㅍㅈㅅ", "ᄑᄌᄉ", "ㅍㅈㅅ01", "100.80.32.11", "https://edit01.example.ts.net:7443/",
            "https://edit01.example.ts.net:7443/display/main",
            "http://100.80.32.11", "http://100.80.32.11:80/", "https://edit01.example.ts.net/",
            "http://100.80.32.11:47831/#confirm",
        ] {
            let filtered = try await c.home.callAsyncJavaScript(
                "document.getElementById('query').value=q;filter();return current.map(x=>x.id)",
                arguments: ["q": q], in: nil, contentWorld: .page)
            expect(filtered as? [String] == ["edit"], "Search by name/IP/URL")
        }
        _ = try await c.home.evaluateJavaScript("document.getElementById('query').value='';filter();")
        c.window.setContentSize(NSSize(width: 620, height: 456))
        c.parent.layoutSubtreeIfNeeded()
        try await wait()
        let wide = try await c.home.evaluateJavaScript("document.documentElement.scrollWidth <= innerWidth")
        expect(wide as? Bool == true, "Narrow width")
        try await snap(c.home, "narrow")
        c.window.setContentSize(NSSize(width: 445,height:386))
        c.parent.layoutSubtreeIfNeeded()
        try await wait()
        let minimum = try await c.home.evaluateJavaScript("""
            document.documentElement.scrollWidth <= innerWidth && document.querySelector('footer').getBoundingClientRect().bottom <= innerHeight + 1
            """)
        expect(minimum as? Bool == true, "Footer and search fit at minimum Mac window size")
        let compactHelp = try await c.home.evaluateJavaScript("""
            render({...demo,devices:sharedList});
            const bar=$('direction');
            const fits=bar.scrollWidth<=bar.clientWidth+1&&$('notices').scrollHeight<=$('notices').clientHeight+1;
            $('devices').querySelector('.row').click();
            const how=$('routeHelp');
            how.scrollTop=how.scrollHeight;
            const button=$('routeRefresh').getBoundingClientRect(),box=how.getBoundingClientRect();
            const active=how.open && how.scrollWidth<=how.clientWidth+1 &&
              button.bottom<=box.bottom+1 && button.top>box.top && $('allTitle').textContent==='모든 기기';
            $('routeClose').click();
            fits&&active
            """)
        expect(compactHelp as? Bool == true,"A one-way row reveals reachable help even in the smallest window")
        let many = try await c.home.evaluateJavaScript("""
            const longTitle='색 보정 작업실 외부 디스플레이 '.repeat(6);
            render({...demo,devices:[{...demo.devices[0],name:longTitle,host:'',ips:['fd7a:115c:a1e0:abcd:1234:1234:1234:abcd']},...sharedList]});
            const first=document.querySelector('.device .meta');
            const elements=[first,$('filters'),$('devices'),$('self'),$('sidebar')];
            elements.every(n=>n.scrollWidth<=n.clientWidth+1) &&
              $('filters').getBoundingClientRect().right<=$('tools').getBoundingClientRect().left &&
              first.getBoundingClientRect().right < document.querySelector('.device .state').getBoundingClientRect().left &&
              $('devices').scrollHeight>$('devices').clientHeight
            """)
        expect(many as? Bool == true,"Long names, IPv6 and four filters fit a small window")
        try await wait(140)
        try await snap(c.home,"long-name")
        _ = try await c.home.evaluateJavaScript("render(demo);true")
        let compact = try await c.home.evaluateJavaScript("""
            wizard({installed:true,directSetup:true},{enabled:false,possible:true,screen:false,control:false},{trusted:false});
            $('setup').scrollWidth <= $('setup').clientWidth && $('setupGo').getBoundingClientRect().bottom<=innerHeight &&
            $('setup').scrollHeight <= $('setup').clientHeight+1
            """)
        try await snap(c.home,"setup-minimum")
        expect(compact as? Bool == true, "First-run permissions and primary action fit 445 by 386")
        c.window.setContentSize(NSSize(width:620,height:456)); c.parent.layoutSubtreeIfNeeded()
        try await wait()
        let small = try await c.home.evaluateJavaScript("""
            wizard({installed:true,directSetup:true},{enabled:false,possible:true,screen:false,control:false},{trusted:false});
            $('setup').scrollWidth<=$('setup').clientWidth &&
            $('setupGo').getBoundingClientRect().bottom<=innerHeight && $('setup').scrollHeight <= $('setup').clientHeight+1
            """)
        expect(small as? Bool == true, "Onboarding primary action fits 620 by 456")
        try await wait()
        try await snap(c.home,"setup-narrow")
        _ = try await c.home.evaluateJavaScript("render(demo)")
        let options = try await c.home.evaluateJavaScript("""
            document.getElementById('keyButton').click();
            ['rightLang','f18Lang','capsLang','shiftLang'].map(id=>document.getElementById(id).checked)
            """) as? [Bool]
        expect(options == [true,true,false,false], "Right Option and F18 defaults preserve Caps Lock and Shift + Space")
        try await wait()
        let fits = try await c.home.evaluateJavaScript("document.documentElement.scrollWidth<=innerWidth")
        expect(fits as? Bool == true, "Keyboard settings fit the narrow window")
        c.window.setContentSize(NSSize(width: 920, height: 654))
        c.parent.layoutSubtreeIfNeeded()
        try await wait()
        _ = try await c.home.evaluateJavaScript("document.getElementById('tips').scrollIntoView({block:'end'});true")
        try await wait()
        let permissionHidden = try await c.home.evaluateJavaScript(
            "getComputedStyle(document.getElementById('controlAccess')).display==='none'")
        expect(permissionHidden as? Bool == true, "No permission prompt when already authorized")
        try await snap(c.home, "keyboard")
        _ = try await c.home.evaluateJavaScript("document.getElementById('help').click();window.scrollTo(0,0);true")
        c.startSession(Destination(peer: nil))
        try await wait(900)
        guard let w = c.web else { throw LookupError.invalid }
        let title = try await w.evaluateJavaScript(
            "document.title+' '+document.visibilityState+' '+location.protocol")
        print("lab:", title ?? "-")
        expect(c.ready, "Lab readiness")
        expect(!c.input.active && !c.initialCommand, "Local tests never auto-arm")
        expect(
            !key(34, .keyDown, [.command, .shift]) && !key(34, .keyDown, [.control, .shift, .option]),
            "Only Ctrl Shift I enters command mode")
        expect(
            key() && key(34, .keyDown, [.shift, .control], again: true) && key(34, .keyUp),
            "Local hotkey and repeat handling")
        try await wait()
        expect(c.input.active && c.toast?.stringValue == "커맨드 모드 ON", "Command mode ON")
        if let f = c.toast?.frame {
            let gap = c.parent.isFlipped ? f.minY : c.parent.bounds.height - f.maxY
            expect(abs(gap - 22) < 1 && abs(f.midX - c.parent.bounds.midX) < 1, "Centered at the top")
        }
        expect(key(55, .flagsChanged, [.command]) && key(8, .keyDown, [.command]), "AppKit command shortcut")
        try await wait()
        let combo = try await w.evaluateJavaScript("document.getElementById('pressed').textContent") as? String
        expect(combo == "L Cmd + C", "Command C reached the viewer once")
        _ = key(8, .keyUp, [.command])
        _ = key(55, .flagsChanged, [])
        _ = key(57, .flagsChanged, [.capsLock])
        try await wait()
        let lock = try await w.evaluateJavaScript("document.getElementById('caps').textContent") as? String
        expect(lock == "Caps Lock · ON", "Caps Lock state reaches the page")
        _ = key(57, .flagsChanged, [])
        var gesture = c.input.point("gesturechange")
        gesture["amount"] = 0.25
        c.send([c.input.point("gesturestart"), gesture, c.input.point("gestureend")])
        try await wait()
        let pinch = try await w.evaluateJavaScript("document.getElementById('pinch').textContent") as? String
        print("pinch", pinch ?? "-")
        expect(pinch == "핀치 ×1.25", "Pinch scale delivered across content worlds")
        var frames = [Frame]()
        for k in ["ControlRight", "AltLeft", "Fn", "F18", "KeyK"] { frames += c.input.key(k, down: true) }
        frames += c.input.move(0.4, 0.25)
        for b in [0, 2, 3] { frames += c.input.button(b, down: true) }
        frames += c.input.scroll(dx: 24, dy: -8, precise: true)
        c.send(frames)
        try await wait()
        let counts =
            "['keysCount','buttonsCount','scroll','pressed'].map(n=>document.getElementById(n).textContent)"
        let out = try await w.evaluateJavaScript(counts) as? [String] ?? []
        print("test fixture", out)
        expect(
            out.count == 4 && out[0] == "5개" && out[1] == "3개" && out[2].contains("-24.0")
                && out[3].contains("F18"), "Physical keys, three held buttons, two scroll axes")
        try await snap(w, "input")
        expect(key() && key(34, .keyUp), "Same shortcut exits command mode")
        try await wait()
        let up = try await w.evaluateJavaScript(counts) as? [String] ?? []
        expect(
            !c.input.active && up.count == 4 && up[0] == "0개" && up[1] == "0개"
                && c.toast?.stringValue == "커맨드 모드 OFF", "Toggle releases all")
        try await wait(1250)
        expect(c.toast?.isHidden == true, "Toast dismissed")
        c.toggle()
        c.send(c.input.key("ShiftRight", down: true))
        try await wait()
        c.applicationWillResignActive(Notification(name: NSApplication.willResignActiveNotification))
        try await wait()
        expect(!c.input.active && c.input.keys.isEmpty, "Focus loss disarms")
        c.toggle()
        c.send(c.input.key("MetaRight", down: true))
        try await wait()
        c.heartbeat = ProcessInfo.processInfo.systemUptime - 5
        c.tick()
        expect(!c.input.active && !c.ready && c.input.keys.isEmpty, "Unresponsive viewer disarms")
        _ = try await w.evaluateJavaScript("document.getElementById('backToList').click();true")
        try await wait(550)
        expect(c.destination == nil && c.web == nil && !c.home.isHidden, "Lab back button returns to list")
        c.startSession(Destination(peer: peers[0]))
        try await wait(550)
        guard let remote = c.web else { throw LookupError.invalid }
        func pointer(_ type: NSEvent.EventType, x: Double = 0.5, y: Double = 0.5) -> Bool {
            let p = remote.convert(NSPoint(x: remote.bounds.width*x, y: remote.bounds.height*y), to:nil)
            let event = NSEvent.mouseEvent(with:type, location:p, modifierFlags:[], timestamp:0,
                windowNumber:c.window.windowNumber, context:nil, eventNumber:1, clickCount:1, pressure:0)!
            return c.consume(event)
        }
        expect(!pointer(.mouseMoved) && !key(0, .keyDown, []) && !c.input.active,
               "No ordinary key or pointer before a picture")
        let before = try await remote.evaluateJavaScript("document.getElementById('connection').hidden")
        expect(!c.ready && before as? Bool == false, "No command mode before a remote image")
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        memset(image.bitmapData, 61, image.bytesPerRow * image.pixelsHigh)
        let jpg = image.representation(using: .jpeg, properties: [:])!.base64EncodedString()
        let presented = try await remote.callAsyncJavaScript(
            """
            // This QA window is intentionally never shown or focused.
            Object.defineProperty(document,'hidden',{get:()=>false,configurable:true});
            // Use a silent test double in the same private world as the bridge.
            window.fixture={created:0};
            window.AudioContext=class {
                constructor(){this.state='running';this.currentTime=1;fixture.created++}
                createBuffer(c,n,r){
                    fixture.format=[c,n,r].join(',');
                    return {getChannelData(i){return fixture[i]=new Float32Array(n)}}
                }
                createBufferSource(){return {connect(){},start(t){fixture.start=t}}}
                async close(){}
            };
            window.rrAudio(btoa(String.fromCharCode(0,64,0,192)));
            fixture.deferred=fixture.created===0;
            return await window.rrDisplay(frame)
            """, arguments: ["frame": jpg], in: nil, contentWorld: .defaultClient)
        try await wait()
        expect(
            presented as? Bool == true && c.ready, "WKWebView displays and acknowledges a synthetic desktop frame")
        let automatic = try await remote.callAsyncJavaScript(
            """
            return fixture.deferred && fixture.created===1 && fixture.format==='2,1,48000' &&
                   fixture[0][0]===0.5 && fixture[1][0]===-0.5 && fixture.start>1
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        expect(automatic as? Bool == true && !c.input.active,
               "WKWebView schedules host stereo on the first picture without user input or command mode")
        func sequence(_ list: [Frame]) -> [String] {
            list.map { frame in
                (frame["kind"] as? String ?? "") + ((frame["code"] as? String).map { " " + $0 } ?? "")
            }
        }
        func tap(_ code: String) {
            c.send(c.input.key(code, down: true) + c.input.key(code, down: false))
        }
        func chord(_ modifier: String, _ code: String) {
            c.send(c.input.key(modifier, down: true))
            tap(code)
            c.send(c.input.key(modifier, down: false))
        }
        let scaleChoices = c.scaleMenu().items
        let viewMark = wireEvents.count
        expect(scaleChoices.count == 4 && scaleChoices.allSatisfy { c.validateMenuItem($0) && $0.keyEquivalent.isEmpty }
               && scaleChoices[0].state == .on, "Mac view scale menu defaults to fit without a hotkey")
        c.selectScale(scaleChoices[3])
        try await wait(140)
        let originalSize = try await remote.callAsyncJavaScript(
            """
            const v=document.getElementById("screen"),b=v.getBoundingClientRect();
            return b.width===320&&b.height===180&&v.width===320&&v.height===180&&
              Math.abs(b.left+160-innerWidth/2)<1&&Math.abs(b.top+90-innerHeight/2)<1
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        expect(c.viewScale == 3 && originalSize as? Bool == true && wireEvents.count == viewMark,
               "Original size centers the received pixels without remote input")
        c.selectScale(scaleChoices[2])
        try await wait(140)
        let zoomed = try await remote.callAsyncJavaScript(
            """
            const v=document.getElementById('screen'),b=v.getBoundingClientRect();
            return Math.abs(b.width-2*Math.min(innerWidth,innerHeight*320/180))<=1&&
              v.width===320&&v.height===180&&!window.rrSetView(-1)
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        expect(c.viewScale == 2 && zoomed as? Bool == true && wireEvents.count == viewMark,
               "Local double scale preserves the canvas and ignores an invalid choice")
        expect(pointer(.mouseMoved,x:0.25) && pointer(.leftMouseDown,x:0.25),
               "Ordinary input stays active at double scale")
        try await wait(180)
        c.selectScale(scaleChoices[0])
        try await wait(140)
        let scaledMove = wireEvents.last { $0["kind"] as? String == "mousedown" }
        let ratio = min(remote.bounds.width,remote.bounds.height*320/180)*2
        let wanted = 0.5 - 0.25*remote.bounds.width/ratio
        expect(c.viewScale == 2 && abs((scaledMove?["x"] as? Double ?? 0) - wanted) < 0.01 &&
               pointer(.leftMouseUp,x:0.25),"Click maps to the enlarged image and scale is held during drag")
        try await wait(180)
        c.detach()
        try await wait(140)
        c.selectScale(scaleChoices[0])
        try await wait(140)
        let restoredFit = try await remote.callAsyncJavaScript(
            "return document.getElementById('screen').style.width==='' && !document.hidden",
            arguments: [:], in:nil, contentWorld:.defaultClient)
        expect(c.viewScale == 0 && restoredFit as? Bool == true && !c.input.active,
               "Fit removes zoom without starting remote control")
        let firstLock = wireEvents.count
        expect(key(57,.flagsChanged,[.capsLock]) && key(57,.flagsChanged,[.capsLock]) &&
               key(57,.flagsChanged,[]) && key(57,.flagsChanged,[]), "First ordinary Caps Lock edge captured")
        try await wait()
        expect(sequence(Array(wireEvents.dropFirst(firstLock))) ==
               ["begin","keydown CapsLock","keyup CapsLock","keydown CapsLock","keyup CapsLock"],
               "Initial ordinary Caps Lock changes are complete")
        let lockFrames=Array(wireEvents.dropFirst(firstLock))
        expect(lockFrames.first?["caps"] as? Bool == false &&
               lockFrames.compactMap{$0["mods"] as? Int} == [16,16,0,0],
               "Duplicate AppKit lock flags keep one press per transition, including the first input")
        c.detach()
        try await wait()
        let basicStart = wireEvents.count
        expect(pointer(.mouseMoved, x:0.37) && pointer(.leftMouseDown) &&
            pointer(.leftMouseDragged, x:0.62) && pointer(.leftMouseUp, x:0.62) &&
            key(0, .keyDown, []) && key(0, .keyUp, []),
            "First hover, drag, click and key are accepted without a shortcut")
        try await wait()
        let ordinary = Array(wireEvents.dropFirst(basicStart))
        expect(sequence(ordinary) == ["begin","mousemove","mousedown","mousemove","mouseup","keydown KeyA","keyup KeyA"]
            && abs((ordinary[1]["x"] as? Double ?? 0) - 0.37) < 0.01
            && !c.commandMode && !c.capture.mouseLocked && c.toast?.isHidden == true,
            "Ordinary input reaches the remote wire silently in order")
        expect(!key(13, .keyDown, [.command]) && !c.input.active,
               "Ordinary mode leaves the local close-window shortcut alone")
        try await wait()
        expect(pointer(.mouseMoved), "Hover resumes after a detached ordinary stream")
        try await wait()
        expect(key() && key(34, .keyUp) && c.commandMode, "One toggle upgrades ordinary input to command mode")
        try await wait()
        let start = wireEvents.count
        _ = c.physicalKey(61, .flagsChanged, [.option], repeated: false)
        _ = c.physicalKey(61, .flagsChanged, [], repeated: false)
        try await wait(150)
        let pulse = Array(wireEvents.dropFirst(start))
        expect(sequence(pulse) == ["keydown Lang1", "keyup Lang1"] && pulse.allSatisfy { $0["korean"] as? Bool == true },
            "Right Option tap emits exactly one Korean switch")
        // Only a known, synthetic test gesture is exported to the private test directory.
        try JSONSerialization.data(withJSONObject: pulse).write(to: dir.appendingPathComponent("language-fixture.json"))
        var mark = wireEvents.count
        tap("F18")
        chord("AltRight", "KeyE")
        chord("MetaLeft", "Tab")
        chord("ControlLeft", "Space")
        chord("MetaRight", "Space")
        chord("ShiftLeft", "F18")
        try await wait()
        expect(sequence(Array(wireEvents.dropFirst(mark))) == [
            "keydown Lang1", "keyup Lang1",
            "keydown AltRight", "keydown KeyE", "keyup KeyE", "keyup AltRight",
            "keydown MetaLeft", "keydown Tab", "keyup Tab", "keyup MetaLeft",
            "keydown ControlLeft", "keydown Space", "keyup Space", "keyup ControlLeft",
            "keydown MetaRight", "keydown Space", "keyup Space", "keyup MetaRight",
            "keydown ShiftLeft", "keydown F18", "keyup F18", "keyup ShiftLeft"
        ], "F18 tap, Option chord, system switching, input source and Spotlight retain order")
        mark = wireEvents.count
        c.send(c.input.key("AltRight", down: true))
        c.send(c.input.button(0, down: true) + c.input.button(0, down: false))
        c.send(c.input.key("AltRight", down: false))
        try await wait()
        expect(sequence(Array(wireEvents.dropFirst(mark))) ==
            ["keydown AltRight", "mousedown", "mouseup", "keyup AltRight"], "Option click remains a chord")
        mark = wireEvents.count
        c.send(c.input.key("AltRight", down: true))
        try await wait(430)
        c.send(c.input.key("AltRight", down: false))
        try await wait()
        expect(sequence(Array(wireEvents.dropFirst(mark))) ==
            ["keydown AltRight", "keyup AltRight"], "Held Option remains a modifier")
        mark = wireEvents.count
        c.send(c.input.key("AltRight", down: true))
        try await wait(45)
        c.detach()
        try await wait(400)
        expect(sequence(Array(wireEvents.dropFirst(mark))) == ["end"], "OFF discards unfinished tap and its timer")
        let stale = c.commandID - 1
        wireEvents.removeAll()
        c.toggle()
        try await wait()
        _ = try await remote.callAsyncJavaScript(
            "window.webkit.messageHandlers.session.postMessage({commandID:old,wire:[{kind:'keydown',code:'KeyG'}]});return true",
            arguments: ["old": stale], in: nil, contentWorld: .defaultClient)
        try await wait(100)
        expect(!wireEvents.contains { $0["code"] as? String == "KeyG" }, "Discard stale keys after rapid OFF and ON")
        c.send(c.input.key("MetaLeft", down: true) + c.input.key("KeyC", down: true))
        c.send(c.input.move(0.5, 0.5) + c.input.button(4, down: true))
        try await wait()
        c.detach()
        try await wait()
        let clicks = wireEvents.filter { $0["kind"] as? String == "mousedown" }
        expect(
            wireEvents.first?["kind"] as? String == "begin" && wireEvents.last?["kind"] as? String == "end"
                && wireEvents.contains(where: { $0["code"] as? String == "KeyC" }) && clicks.count == 1,
            "Native session passes commands, button and release to the wire")
        expect(
            abs((clicks.first?["y"] as? Double ?? 0) - 0.5) < 0.005 && clicks.first?["button"] as? Int == 4,
            "Native session applies letterbox geometry")
        let resumed = wireEvents.count
        expect(pointer(.mouseMoved) && key(11,.keyDown,[]) && key(11,.keyUp,[]) && !c.commandMode,
               "OFF immediately restores ordinary control")
        try await wait()
        expect(sequence(Array(wireEvents.dropFirst(resumed))) == ["begin","mousemove","keydown KeyB","keyup KeyB"],
               "OFF no longer leaves a live session view-only")
        c.windowDidResignKey(Notification(name:NSWindow.didResignKeyNotification))
        expect(!c.input.active && !c.commandMode && c.input.buttons.isEmpty, "Ordinary focus loss releases the ledger")
        c.finish("")
        try await wait(520)
        expect(
            !c.input.active && c.web == nil && !c.hostService.running,
            "Close cleans up without any external network listener")
        expect(!c.applicationShouldTerminateAfterLastWindowClosed(NSApp),
               "Closing the last window never requests termination of the menu-bar host")
        let item = NSStatusBar.system.statusItem(withLength:0)
        item.isVisible = false
        c.statusItem = item
        c.opening = "fixture"
        let generation = c.openGeneration
        c.window.performClose(nil)
        try await wait(150)
        expect(c.opening == nil && c.openGeneration > generation && !c.window.isVisible
            && !c.distribution.didClose && c.statusItem === item,
            "Closing the computer list cancels a pending dial and keeps the menu available")
        c.window.close()
        try await wait(150)
        expect(!c.distribution.didClose && c.statusItem === item && c.window.delegate === c,
               "A direct AppKit close keeps the window reusable and does not shut down distribution")
        c.stopNetwork()
        expect(c.statusItem == nil, "Explicit shutdown still removes the menu item")
        print("OK", tests, "WebKit checks")
        exit(0)
    }
}
