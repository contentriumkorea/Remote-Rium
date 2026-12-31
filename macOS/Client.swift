import AppKit
import ApplicationServices
import WebKit
import Carbon

final class RemoteApplication: NSApplication {
    weak var controller: Client?
    override func sendEvent(_ event: NSEvent) {
        if controller?.consume(event) == true { return }
        super.sendEvent(event)
    }
}

struct Destination {
    let peer: Machine?
    var lab: Bool { peer == nil }
    var name: String { peer?.name ?? "입력 테스트" }
}

final class Sink: NSObject, WKScriptMessageHandler {
    weak var owner: Client?
    init(_ owner: Client) { self.owner = owner }
    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        owner?.receive(message)
    }
}

final class Client: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate {
    var window: NSWindow!
    var home: WKWebView!
    var web: WKWebView?
    var inventory: Inventory?
    var checks = PeerChecks()
    var destination: Destination?
    var opening: String?
    var openGeneration = 0
    var homeError = ""
    var loaded = false, loading = false
    var serial = 0
    var timer: Timer?
    var fetching: Task<Void, Never>?
    var probeTask: Task<Void, Never>?
    var heartbeat = ProcessInfo.processInfo.systemUptime
    var sessionStarted = ProcessInfo.processInfo.systemUptime
    var ready = false
    var initialCommand = false
    var commandMode = false
    var viewScale = 0
    var listFrame: NSRect?
    var input = InputState()
    let capture = LocalCapture()
    static let languageOptions = ["rightLang", "f18Lang", "capsLang", "shiftLang"]
    var languageKeys: Int {
        #if TESTING
            if testMode { return 3 }
        #endif
        return Self.languageOptions.enumerated().reduce(0) { value, option in
            UserDefaults.standard.bool(forKey: option.element) ? value | (1 << option.offset) : value
        }
    }
    var commandID = 0
    var shortcutFallback = false
    var heldLocal = Set<UInt16>()
    var extra = Set<Int>()
    var toast: Notice?
    var toastWork: DispatchWorkItem?
    var parent: NSView!
    var batch = [Frame]()
    var batchBusy = false
    var epoch = 0
    var closing = false
    var testMode = false
    let distribution = DistributionState()
    let hostService = HostService(create: { MacDesktop() })
    var access = Access()
    var sleeping = false, screenLocked = false, viewerStarted = false
    var statusItem: NSStatusItem?
    var pendingReceive = false
    var aliases: [String:String] = [:]
    var favorites = Set<String>()
    var loginLaunch = false
    func applicationWillFinishLaunching(_ notification: Notification) {
        if !testMode { loginLaunch = InstallPreferences.loginEvent(NSAppleEventManager.shared().currentAppleEvent) }
    }
    var link: ViewerLink?
    #if TESTING
        var tester: Harness?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["extraButtons": true, "rightLang": true, "f18Lang": true])
        let app = NSApp as! RemoteApplication
        app.controller = self
        setupMenu()
        let area = NSScreen.main?.visibleFrame.size ?? NSSize(width: 880, height: 650)
        let size = NSSize(width: min(880, area.width), height: min(606, max(386, area.height - 54)))
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Remote Rium"
        window.contentMinSize = NSSize(width: 445, height: 386)
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Follow the user's effective appearance, including changes while open.
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .textBackgroundColor
        window.acceptsMouseMovedEvents = true
        parent = window.contentView!
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .nonPersistent()
        conf.userContentController.add(Sink(self), name: "home")
        home = WKWebView(frame: parent.bounds, configuration: conf)
        home.autoresizingMask = [.width, .height]
        home.navigationDelegate = self
        home.underPageBackgroundColor = window.backgroundColor
        parent.addSubview(home)
        if let html = resource("Home", "html") {
            home.loadHTMLString(html, baseURL: nil)
        } else {
            fatalError("Home.html missing")
        }
        window.center()
        #if TESTING
            if testMode {
                tester = Harness(self)
                tester?.start()
                return
            }
        #endif
        loginLaunch = InstallPreferences.background(installed:MacDistribution.installed,
            loginEvent:loginLaunch || InstallPreferences.loginEvent(NSAppleEventManager.shared().currentAppleEvent),
            args:CommandLine.arguments)
        distribution.configure()
        setupHosting()
        configureFirstLaunch()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(restoreInstalledWindow(_:)), name: MacInstance.reopen, object: nil)
        if !loginLaunch {
            _ = app.setActivationPolicy(.regular)
            if CommandLine.arguments.contains("--background-open") { window.orderBack(nil) }
            else {
                window.makeKeyAndOrderFront(nil)
                app.activate(ignoringOtherApps: true)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(asleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(asleep), name: NSWorkspace.sessionDidResignActiveNotification, object: nil
        )
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        refresh()
    }
    func resource(_ name: String, _ ext: String) -> String? {
        guard let u = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return try? String(contentsOf: u, encoding: .utf8)
    }
    func setupMenu() {
        let menu = NSMenu()
        let root = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Remote Rium 정보", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        appMenu.addItem(.separator())
        let preferences = appMenu.addItem(withTitle: "설정…", action: #selector(homeAction(_:)), keyEquivalent: ",")
        preferences.representedObject = "settings"
        preferences.target = self
        let updates = appMenu.addItem(withTitle: "업데이트 확인…", action: #selector(homeAction(_:)), keyEquivalent: "")
        updates.representedObject = "updates"
        updates.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Remote Rium 가리기", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(
            withTitle: "Remote Rium 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        root.submenu = appMenu
        menu.addItem(root)
        let editRoot = NSMenuItem()
        let edit = NSMenu(title: "편집")
        for (name, action, key) in [
            ("실행 취소", "undo:", "z"), ("오려두기", "cut:", "x"), ("복사", "copy:", "c"), ("붙여넣기", "paste:", "v"),
            ("전체 선택", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        edit.addItem(.separator())
        let find = edit.addItem(withTitle: "컴퓨터 검색", action: #selector(homeAction(_:)), keyEquivalent: "f")
        find.representedObject = "find"
        find.target = self
        editRoot.submenu = edit
        menu.addItem(editRoot)
        let viewRoot = NSMenuItem()
        let view = NSMenu(title: "보기")
        let refreshList = view.addItem(withTitle: "새로고침", action: #selector(homeAction(_:)), keyEquivalent: "r")
        refreshList.representedObject = "refresh"
        refreshList.target = self
        let side = view.addItem(withTitle: "사이드바 전환", action: #selector(homeAction(_:)), keyEquivalent: "s")
        side.keyEquivalentModifierMask = [.command, .option]
        side.representedObject = "sidebar"
        side.target = self
        view.addItem(.separator())
        let scale = view.addItem(withTitle: "원격 화면 배율", action: nil, keyEquivalent: "")
        scale.submenu = scaleMenu()
        viewRoot.submenu = view
        menu.addItem(viewRoot)
        let wr = NSMenuItem()
        let win = NSMenu(title: "윈도우")
        win.addItem(withTitle: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "전체 화면 전환", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.control, .command]
        win.addItem(withTitle: "닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        wr.submenu = win
        menu.addItem(wr)
        NSApp.mainMenu = menu
    }
    // AppKit can ask after orderOut even when windowShouldClose vetoed the close.
    // Only an explicit quit, update or system termination ends the menu-bar host.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @objc func restoreInstalledWindow(_ note: Notification) {
        guard !testMode, !distribution.didClose, !sleeping, !screenLocked, !distribution.installing else { return }
        openWindow()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window != nil { openWindow() }
        return false
    }
    func applicationWillResignActive(_ notification: Notification) {
        initialCommand = false
        detach()
    }
    func windowDidResignKey(_ notification: Notification) {
        initialCommand = false
        detach()
    }
    func windowWillMiniaturize(_ notification: Notification) {
        initialCommand = false
        detach()
    }
    func windowWillEnterFullScreen(_ notification: Notification) { detach() }
    func windowWillExitFullScreen(_ notification: Notification) { detach() }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if destination != nil {
            finish("")
            return false
        }
        if !distribution.didClose && statusItem != nil {
            if distribution.installing { return false }
            openGeneration += 1
            opening = nil
            detach()
            probeTask?.cancel()
            sender.orderOut(nil)
            if !testMode { _ = NSApp.setActivationPolicy(.accessory) }
            reconcileHost()
            return false
        }
        return true
    }
    func windowWillClose(_ notification: Notification) {
        // NSWindow.close() bypasses windowShouldClose. The retained window can
        // reopen and only applicationWillTerminate should stop a listening host.
        guard !distribution.didClose else { return }
        if destination != nil { finish(""); return }
        openGeneration += 1
        opening = nil
        probeTask?.cancel()
        detach()
        if !testMode { _ = NSApp.setActivationPolicy(.accessory) }
        reconcileHost()
    }
    func applicationWillTerminate(_ notification: Notification) {
        detach()
        closeDistribution()
        stopNetwork()
    }
    @objc func asleep() {
        sleeping = true
        hostService.stop()
        sharingNotice()
        if destination?.peer != nil { finish("이 Mac이 잠겨 원격 연결을 종료했습니다.") }
        initialCommand = false
        detach()
    }
    func stopNetwork() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        hostService.stopAndDrain()
        link?.stop()
        timer?.invalidate()
        fetching?.cancel()
        probeTask?.cancel()
    }
    var lastRefresh: TimeInterval = 0
    func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        tickDistribution(now)
        if let dest = destination {
            if input.active && !testMode && (!NSApp.isActive || !window.isKeyWindow ||
                window.attachedSheet != nil || IsSecureEventInputEnabled()) { detach() }
            if now - heartbeat > 3 && (ready || input.active) {
                ready = false
                sessionStarted = now
                detach()
            }
            if dest.lab { return }
            if !ready && now - sessionStarted > 55 && !closing {
                finish("화면 응답이 없습니다. 대상의 화면 기록 권한과 Tailscale 연결을 확인하세요.")
            }
            if now - lastRefresh > 8 && !loading && !closing { refresh() }
        } else if now - lastRefresh > (hostService.name != nil ? 4 : 10) && !loading && opening == nil {
            refresh()
        }
    }
    func receive(_ msg: WKScriptMessage) {
        guard msg.frameInfo.isMainFrame, let d = msg.body as? [String: Any] else { return }
        if msg.webView === home, msg.name == "home", destination == nil, let op = d["op"] as? String {
            if distributionMessage(op, d) { return }
            guard !distribution.installing, !distribution.setup || op == "ready" else { return }
            switch op {
            case "ready":
                loaded = true
                renderHome()
            case "host", "screen", "control", "mobileHTTPS": handleHost(d)
            case "alias": rename(d)
            case "refresh": if opening == nil { refresh() }
            case "sharingHelp":
                if !testMode, NSApp.isActive, window.isKeyWindow,
                   let url = URL(string:"https://tailscale.com/docs/features/sharing") {
                    NSWorkspace.shared.open(url)
                }
            case "open": if let id = d["id"] as? String { openPeer(id) }
            case "lab": if opening == nil && hostService.name == nil { startSession(Destination(peer: nil)) }
            case "inputAccess":
                if !testMode && shortcutFallback && AXIsProcessTrusted() && window.isKeyWindow && NSApp.isActive {
                    MacDesktop.reviewInput()
                }
            case "controlAccess":
                if !testMode && window.isKeyWindow && NSApp.isActive { MacDesktop.requestControl() }
            case "option":
                if let k = d["id"] as? String, (["lockPointer", "extraButtons", "autoCommand"] + Self.languageOptions).contains(k),
                    let enabled = d["value"] as? Bool, !testMode
                {
                    UserDefaults.standard.set(enabled, forKey: k)
                }
            case "copyLink":
                if !testMode, NSApp.isActive, window.isKeyWindow, let me = inventory?.me,
                   me.id == d["id"] as? String, let addr = hostService.mobileAddress(me) {
                    NSPasteboard.general.clearContents()
                    let done = NSPasteboard.general.setString(hostService.webLink(me) ?? BrowserRequest.link(addr), forType:.string)
                    home.evaluateJavaScript(done ? "linkCopied(true)" : "linkCopied(false)")
                }
            case "copy":
                if let addr = inventory?.me?.address {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(addr, forType: .string)
                    home.evaluateJavaScript("note('이 컴퓨터의 Tailscale 주소를 복사했습니다.')")
                }
            default: break
            }
        } else if msg.webView === web, msg.name == "session", destination != nil, !closing {
            if d["labDone"] as? Bool == true, destination?.lab == true, !input.active {
                finish("")
                return
            }
            if d["detached"] as? Bool == true {
                initialCommand = false
                detach()
            }
            if d["viewer"] as? Bool == true, let web { startViewer(web) }
            if let mode=d["videoMode"] as? String, destination?.peer != nil,
               let option=VideoChannel.option(mode) { link?.send(option) }
            if let events = d["wire"] as? [Frame], d["commandID"] as? Int == commandID {
                sendToPeer(events)
            }
            if let ok = d["ready"] as? Bool {
                heartbeat = ProcessInfo.processInfo.systemUptime
                if d["waitingForUser"] as? Bool == true || ready != ok { sessionStarted = heartbeat }
                if ready != ok {
                    ready = ok
                    if !ready { detach() }
                    if ready && initialCommand {
                        initialCommand = false
                        if !input.active { toggle() }
                    }
                }
            }
        }
    }
    func renderHome() {
        guard loaded, destination == nil else { return }
        let inv = inventory
        var state = "Tailscale 확인 중"
        var heading = "컴퓨터를 찾고 있습니다"
        var detail = "Tailscale 기기 목록을 확인하고 있습니다."
        if let inv {
            if inv.running {
                state = "Tailscale 연결됨"
                heading = "아직 연결할 컴퓨터가 없습니다"
                detail = "다른 컴퓨터에서 Tailscale과 Remote Rium을 열면 목록에 나타납니다."
                if inv.sharees > 0 {
                    detail =
                        "이 컴퓨터를 공유받은 기기 \(inv.sharees)대는 반대 방향으로 접속할 수 없습니다. 대상 컴퓨터를 이쪽에 공유하거나 같은 Tailscale 네트워크에 연결하세요."
                }

            } else {
                state = "Tailscale 연결 필요"
                heading = "Tailscale을 먼저 연결하세요"
                detail =
                    inv.state == "NeedsLogin"
                    ? "Tailscale 앱에서 로그인하면 여기에 컴퓨터가 나타납니다." : "Tailscale 앱에서 연결을 켜면 목록이 자동으로 갱신됩니다."
            }
        } else if !loading {
            state = "연결 확인 필요"
            heading = "Tailscale 상태를 확인하세요"
            detail = "Tailscale에서 연결한 후 새로고침하세요."
        }
        func card(_ p: Machine) -> [String: Any] {
            let check = checks.status(p.id)
            let title =
                !p.online
                ? "오프라인" : !p.computer ? "온라인 · 원격 미지원" : !p.accessible ? "주소 확인 필요" : (check?.rawValue ?? "온라인")
            return [
                "id": p.id, "name": p.name, "alias": alias(p) ?? "", "pinned": isFavorite(p), "os": p.platform,
                "host": p.hiddenName ? "" : (p.host ?? ""), "hiddenName": p.hiddenName,
                "ips": p.ips, "online": p.online, "computer": p.computer,
                "open": inv?.me?.route(to: p) != nil && hostService.name == nil,
                "ok": !p.inboundOnly && p.online && check == .ready, "status": title, "inboundOnly":p.inboundOnly,
            ]
        }
        var d: [String: Any] = [
            "lockPointer": UserDefaults.standard.bool(forKey: "lockPointer"),
            "extraButtons": UserDefaults.standard.bool(forKey: "extraButtons"), "trusted": testMode || AXIsProcessTrusted(),
            "running": inv?.running ?? false, "loading": loading, "heading": heading, "detail": detail,
            "network": state,
            "devices": inv?.peers.map(card) ?? [], "opening": opening ?? "", "error": homeError,
        ]
        for (bit, name) in Self.languageOptions.enumerated() { d[name] = (languageKeys & (1 << bit)) != 0 }
        d["koreanReady"] = testMode || KoreanInput.configured()
        d["shortcutFallback"] = shortcutFallback
        d["sharing"] = hostModel()
        d["setup"] = setupModel()
        d["update"] = updateModel()
        d["autoCommand"] = UserDefaults.standard.bool(forKey: "autoCommand")
        if let me = inv?.me { d["self"] = card(me) }
        home.callAsyncJavaScript(
            "render(data)", arguments: ["data": d], in: nil, in: .page, completionHandler: nil)
    }
    func refresh() {
        guard !loading, !testMode else { return }
        lastRefresh = ProcessInfo.processInfo.systemUptime
        loading = true
        serial += 1
        let generation = serial
        probeTask?.cancel()
        if destination == nil { renderHome() }
        fetching = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Result { try Network.inventory() } }
                .value
            guard let self, !Task.isCancelled, self.serial == generation else { return }
            self.loading = false
            switch result {
            case .success(let inv):
                let old = self.inventory
                self.inventory = inv
                self.reconcileHost()
                let targets = self.checks.refresh(inv, previous: old)
                if old == nil || old?.state != inv.state { self.homeError = "" }
                if let p = self.destination?.peer {
                    if !inv.running || old?.me.map({ inv.me?.matches($0) == true }) != true
                        || !inv.peers.contains(where: { $0.matches(p) && $0.canOpen })
                    {
                        self.finish("Tailscale 연결 또는 대상 기기 상태가 변경되어 접속을 종료했습니다.")
                    }
                } else if self.destination == nil && self.opening == nil && inv.running && self.window.isVisible && !self.window.isMiniaturized {
                    self.startChecks(inv, generation, targets)
                }
            case .failure(let e):
                self.inventory = nil
                self.checks = PeerChecks()
                self.hostService.stop()
                self.sharingNotice()
                self.homeError = e.localizedDescription
                if self.destination?.peer != nil { self.finish("Tailscale 상태를 확인하지 못해 접속을 종료했습니다.") }
            }
            self.renderHome()
        }
    }
    func startChecks(_ inv: Inventory, _ generation: Int, _ candidates: [Machine]) {
        guard let me = inv.me, !candidates.isEmpty else { return }
        probeTask = Task { @MainActor [weak self] in
            // Refill each slot as it completes. Don't wait for the slowest host in a batch.
            await withTaskGroup(of: (String, Network.Check).self) { group in
                var next = 0
                var lastDraw = -1.0
                var completed = 0
                while !Task.isCancelled {
                    while next < candidates.count && next - completed < 6 {
                        let peer = candidates[next]
                        next += 1
                        group.addTask { (peer.id, await Wire.probe(me, peer)) }
                    }
                    guard let (id, status) = await group.next() else { return }
                    guard let self, !Task.isCancelled, self.serial == generation, self.destination == nil,
                          self.opening == nil else { group.cancelAll(); return }
                    completed += 1
                    self.checks.record(id, status)
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - lastDraw >= 0.12 || completed == candidates.count {
                        lastDraw = now
                        self.renderHome()
                    }
                }
                group.cancelAll()
            }
        }
    }
    func openPeer(_ id: String) {
        guard !testMode, opening == nil, destination == nil, hostService.name == nil,
            let me = inventory?.me, let peer = inventory?.peers.first(where: { $0.id == id }),
            me.route(to: peer) != nil
        else { return }
        openGeneration += 1
        let request = openGeneration
        opening = id
        homeError = ""
        probeTask?.cancel()
        reconcileHost()
        renderHome()
        Task { @MainActor [weak self] in
            let result = await Task.detached { () -> (Network.Check, Wire?) in
                guard let inv = try? Network.inventory(), inv.running, let fresh = inv.me, me.matches(fresh),
                    let p = inv.peers.first(where: { $0.matches(peer) && $0.canOpen })
                else { return (.denied, nil) }
                return (try? Wire.dial(fresh, p, probe: false)) ?? (.unavailable, nil)
            }.value
            guard let self, self.openGeneration == request, self.opening == id, self.destination == nil else {
                result.1?.stop()
                return
            }
            self.opening = nil
            guard let wire = result.1, !self.sleeping, !self.screenLocked, self.inventory?.me?.matches(me) == true,
                self.inventory?.peers.contains(where: { $0.matches(peer) && $0.canOpen }) == true
            else {
                result.1?.stop()
                if self.inventory?.me?.matches(me) == true,
                   self.inventory?.peers.contains(where: { $0.matches(peer) && $0.canOpen }) == true, result.0 != .ready {
                    self.checks.record(id, result.0)
                }
                self.homeError = self.label(peer) + " · " + result.0.reason
                self.reconcileHost()
                self.renderHome()
                return
            }
            self.link = ViewerLink(wire)
            self.startSession(Destination(peer: peer))
        }
    }
}

// Keep list key equivalents inactive during remote control and first-run setup.
extension Client: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(selectScale(_:)) {
            item.state = item.tag == viewScale ? .on : .off
            return destination?.peer != nil && web != nil && ready && !closing && !sleeping && !screenLocked
        }
        guard item.action == #selector(homeAction(_:)) else { return true }
        guard loaded, destination == nil, !distribution.setup, !distribution.installing, window.isKeyWindow,
              !sleeping, !screenLocked else { return false }
        return item.representedObject as? String != "sidebar" || home.bounds.width > 700
    }
    @objc func homeAction(_ sender: NSMenuItem) {
        guard validateMenuItem(sender), let action = sender.representedObject as? String else { return }
        if action == "find" { window.makeFirstResponder(home) }
        home.callAsyncJavaScript("homeShortcut(action)", arguments: ["action": action], in: nil, in: .page, completionHandler: nil)
    }
}
