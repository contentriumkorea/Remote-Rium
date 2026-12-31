import AppKit
import WebKit

extension Client {
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !testMode, loaded, destination == nil else { return }
        if access.enabled(inventory?.me) { reconcileHost() }
        renderHome()
        if !loading && opening == nil && Wire.now - lastRefresh > 1 { refresh() }
    }
    func label(_ peer: Machine) -> String {
        alias(peer) ?? peer.name
    }
    func alias(_ peer: Machine) -> String? {
        guard !peer.local, let me = inventory?.me else { return nil }
        return aliases[me.account + "/" + peer.account]
    }
    func isFavorite(_ peer: Machine) -> Bool {
        guard !peer.local, let me = inventory?.me else { return false }
        return favorites.contains(me.account + "/" + peer.account)
    }
    func rename(_ d: [String: Any]) {
        guard let me = inventory?.me, let p = inventory?.peers.first(where: { $0.id == d["id"] as? String }),
            (d["localID"] as? String ?? me.id) == me.id,
            let value = d["value"] as? String, value.utf8.count < 1024 else { return }
        let name = String(Inventory.clean(value).prefix(48))
        let key = me.account + "/" + p.account
        let pin = d["pinned"] as? Bool ?? favorites.contains(key)
        if (!name.isEmpty && aliases.count >= 1024 && aliases[key] == nil)
            || (pin && favorites.count >= 1024 && !favorites.contains(key)) {
            homeError = "저장할 수 있는 기기 수를 초과했습니다."
            renderHome()
            return
        }
        if name.isEmpty { aliases.removeValue(forKey: key) } else { aliases[key] = name }
        if pin { favorites.insert(key) } else { favorites.remove(key) }
        if !testMode {
            UserDefaults.standard.set(aliases, forKey:"deviceAliases")
            UserDefaults.standard.set(favorites.sorted(), forKey:"pinnedDevices")
        }
        sharingNotice()
        renderHome()
    }
    func setupHosting() {
        let prefs = UserDefaults.standard
        aliases = prefs.dictionary(forKey:"deviceAliases") as? [String:String] ?? [:]
        favorites = Set((prefs.stringArray(forKey:"pinnedDevices") ?? []).prefix(1024))
        if MacDistribution.installed {
            if let data = prefs.data(forKey:"accessV3") {
                if let saved = try? JSONDecoder().decode(Access.self, from:data) { access = saved }
            } else {
                pendingReceive = prefs.bool(forKey:"receiveAfterSetup")
            }
        }
        hostService.changed = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.sharingNotice()
                self.renderHome()
            }
        }
        sharingNotice()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(awake), name: name, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(
            self, selector: #selector(lockedScreen), name: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil)
        distributed.addObserver(
            self, selector: #selector(unlockedScreen), name: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil)
    }
    @objc func lockedScreen() {
        screenLocked = true
        asleep()
    }
    @objc func unlockedScreen() {
        screenLocked = false
        awake()
    }
    @objc func awake() {
        sleeping = false
        if !loading { refresh() }
    }
    @objc func openWindow() {
        guard !testMode, !distribution.didClose else { return }
        if NSApp.activationPolicy() != .regular { _ = NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if !loading, opening == nil, destination == nil { refresh() }
    }
    @objc func openMenuPeer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, destination == nil,
            hostService.name == nil, !distribution.installing, !screenLocked, !sleeping else { return }
        openWindow()
        openPeer(id)
    }
    @objc func openPreferences() {
        openWindow()
        if loaded && destination == nil { home.evaluateJavaScript("showPreferences()") }
    }
    @objc func openUpdates() {
        guard loaded, !distribution.setup, !distribution.installing, !sleeping, !screenLocked,
              destination == nil, opening == nil else { return }
        openWindow()
        home.evaluateJavaScript("homeShortcut('updates')")
    }
    private var waitingToReceive: Bool { pendingReceive || access.waitingForNetwork(inventory?.me) }
    @objc func toggleReceive() {
        if access.enabled(inventory?.me) || waitingToReceive || hostService.name != nil { disableHost() }
        else if let me = inventory?.me, me.accessible, destination == nil, opening == nil {
            if !MacDesktop.permitted || access.owner != me.account {
                openWindow()
                home.evaluateJavaScript("showSharing()")
            } else { access.paused = false; saveAccess() }
        }
    }
    func sharingNotice() {
        guard !testMode, !distribution.didClose else { return }
        let viewer = hostService.name
        let receiving = access.enabled(inventory?.me) || waitingToReceive
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
            let item = menu.addItem(withTitle:title, action:action, keyEquivalent:"")
            item.target = self
            item.isEnabled = action != nil
            return item
        }
        let summary: String
        if let viewer { summary = viewer + " 접속 중" }
        else if !((inventory?.running) ?? false) { summary = "Tailscale 연결 대기" }
        else if destination != nil || opening != nil { summary = "원격 화면 사용 중" }
        else if hostService.running { summary = "접속 대기 중" }
        else if !receiving { summary = "수신 일시 중지" }
        else if !MacDesktop.permitted { summary = "Mac 권한 설정 필요" }
        else { summary = "연결 확인 중" }
        add(summary)
        menu.addItem(.separator())
        add("Remote Rium 열기", #selector(openWindow))
        if destination?.peer != nil {
            let scale = add("원격 화면 배율")
            scale.isEnabled = true
            scale.submenu = scaleMenu()
        }
        let targets = (inventory?.peers ?? []).filter { inventory?.me?.route(to:$0) != nil }
            .sorted { isFavorite($0) && !isFavorite($1) }
        if !targets.isEmpty && destination == nil && opening == nil && viewer == nil {
            let section = NSMenu()
            for peer in targets.prefix(10) {
                let item = section.addItem(withTitle:(isFavorite(peer) ? "★ " : "") + label(peer) + "   " + (peer.address ?? ""),
                    action:#selector(openMenuPeer(_:)), keyEquivalent:"")
                item.target = self
                item.representedObject = peer.id
            }
            let quick = add("컴퓨터에 연결")
            quick.isEnabled = true
            quick.submenu = section
        }
        let pause = add(receiving ? "수신 일시 중지" : "수신 시작", #selector(toggleReceive))
        pause.isEnabled = receiving || (inventory?.me?.accessible == true && destination == nil && opening == nil)
        add("설정…", #selector(openPreferences)).isEnabled = destination == nil
        add(distribution.pending == nil ? "업데이트 확인…" : "새 버전 준비 완료…", #selector(openUpdates)).isEnabled =
            loaded && destination == nil && opening == nil && !distribution.installing && !distribution.setup
        menu.addItem(.separator())
        add("Remote Rium 종료", #selector(quitRium))
        statusItem?.menu = menu
        if let button = statusItem?.button {
            let symbol = viewer == nil ? "display" : "rectangle.connected.to.line.below"
            button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:"Remote Rium")
            button.image?.isTemplate = true
            button.title = viewer != nil ? " 접속 중" : button.image == nil ? "RR" : ""
            button.toolTip = "Remote Rium · " + summary
        }
        if destination == nil { window.title = viewer.map { "Remote Rium   ·   " + $0 + " 접속 중" } ?? "Remote Rium" }
    }
    @objc func quitRium() { NSApp.terminate(nil) }
    @objc func disableHost() {
        access.paused = true
        pendingReceive = false
        hostService.stop()
        saveAccess()
    }
    func persistAccess() {
        if !testMode, MacDistribution.installed, let data = try? JSONEncoder().encode(access) {
            UserDefaults.standard.set(data, forKey:"accessV3")
            UserDefaults.standard.removeObject(forKey:"receiveAfterSetup")
        }
    }
    func saveAccess() {
        pendingReceive = false
        persistAccess()
        reconcileHost()
        renderHome()
    }
    func handleHost(_ d: [String: Any]) {
        guard let op = d["op"] as? String, !testMode, NSApp.isActive, window.isKeyWindow else { return }
        if op == "host", d["value"] as? Bool == false { disableHost(); return }
        guard let me = inventory?.me, opening == nil, hostService.name == nil else { return }
        switch op {
        case "host":
            guard me.accessible, d["value"] as? Bool == true, d["id"] as? String == me.id else { return }
            if access.owner != me.account { access = Access(owner: me.account) }
            access.paused = false
            saveAccess()
        case "mobileHTTPS":
            guard access.enabled(me), me.id == d["id"] as? String, let value = d["value"] as? Bool,
                  !value || inventory?.httpsName != nil else { return }
            access.mobileHTTPS = value
            saveAccess()
        case "screen": if access.enabled(me) { MacDesktop.requestScreen() }
        case "control": if access.enabled(me) { MacDesktop.requestControl() }
        default: break
        }
    }
    func reconcileHost() {
        guard !testMode, !distribution.didClose else { return }
        if pendingReceive, let me = inventory?.me, me.accessible, inventory?.running == true {
            access = Access(owner: me.account)
            pendingReceive = false
            persistAccess()
        }
        let allow =
            access.enabled(inventory?.me) && !distribution.installing && !sleeping && !screenLocked && destination == nil
            && opening == nil && MacDesktop.permitted
        hostService.reconcile(inventory, access: access, allowed: allow)
        sharingNotice()
    }
    func hostModel() -> [String: Any] {
        let me = inventory?.me
        let enabled = access.enabled(me)
        return [
            "enabled": enabled, "pending": waitingToReceive, "paused": access.paused && me?.account == access.owner, "ready": hostService.running,
            "viewer": hostService.name ?? "", "mobileAddress": hostService.mobileAddress(me) ?? "",
            "mobileLink": hostService.webLink(me) ?? "", "webStatus": hostService.webStatus,
            "httpsEnabled": enabled && access.mobileHTTPS == true, "httpsAvailable": inventory?.httpsName != nil,
            "possible": me?.accessible == true, "screen": testMode || CGPreflightScreenCaptureAccess(),
            "control": testMode || AXIsProcessTrusted()
        ]
    }
    func startViewer(_ view: WKWebView) {
        guard let link, !viewerStarted else { return }
        viewerStarted = true
        link.start(
            present: { [weak self, weak view, weak link] data, done in
                guard let self, let view, self.web === view, self.link === link, !self.closing else {
                    done(false)
                    return
                }
                view.callAsyncJavaScript(
                    "return await window.rrDisplay(jpeg)", arguments: ["jpeg": data.base64EncodedString()], in: nil,
                    in: .defaultClient
                ) { result in
                    done((try? result.get() as? Bool) == true)
                }
            },
            audio: { [weak self, weak view] data in
                guard let self, let view, self.web === view, !self.closing else { return }
                view.callAsyncJavaScript(
                    "window.rrAudio?.(packet)", arguments: ["packet": data.base64EncodedString()], in: nil,
                    in: .defaultClient, completionHandler: nil)
            },
            disconnected: { [weak self, weak view] in
                guard let self, let view, self.web === view, !self.closing else { return }
                self.finish("원격 연결이 종료되었습니다. 상대 컴퓨터의 접속 허용과 화면 권한을 확인하세요.")
            })
    }
    func sendToPeer(_ frames: [Frame]) {
        #if TESTING
            if testMode {
                tester?.wireEvents += frames
                return
            }
        #endif
        guard let link, !frames.isEmpty else { return }
        let release = frames.contains { $0["kind"] as? String == "end" }
        if !release && !(input.active && ready && NSApp.isActive && window.isKeyWindow) { return }
        guard let data = try? JSONSerialization.data(withJSONObject: frames), data.count <= 65536 else {
            link.stop()
            return
        }
        link.send(data)
    }
}
