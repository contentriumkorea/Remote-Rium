import AppKit
import WebKit

extension Client {
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !testMode, loaded, destination == nil else { return }
        if access.enabled(inventory?.me) { reconcileHost() }
        renderHome()
        if !loading && opening == nil && Wire.now - lastRefresh > 1 { refresh() }
    }
    func setupHosting() {
        if let data = UserDefaults.standard.data(forKey: "accessV2"),
            let saved = try? JSONDecoder().decode(Access.self, from: data)
        {
            access = saved
        }
        hostService.changed = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.sharingNotice()
                self.renderHome()
            }
        }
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
    func sharingNotice() {
        if let name = hostService.name {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.title = "● 원격 접속 중"
                statusItem = item
            }
            let menu = NSMenu()
            menu.addItem(withTitle: name + " 연결 중", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "원격 접속 차단", action: #selector(disableHost), keyEquivalent: "").target = self
            statusItem?.menu = menu
            statusItem?.button?.toolTip = name + "에서 이 Mac을 제어할 수 있습니다."
            if destination == nil { window.title = "Remote Rium   ·   " + name + " 원격 접속 중" }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
            if destination == nil { window.title = "Remote Rium" }
        }
    }
    @objc func disableHost() {
        access = Access()
        saveAccess()
    }
    func saveAccess() {
        if !testMode, let data = try? JSONEncoder().encode(access) {
            UserDefaults.standard.set(data, forKey: "accessV2")
        }
        reconcileHost()
        renderHome()
    }
    func handleHost(_ d: [String: Any]) {
        guard let op = d["op"] as? String, !testMode else { return }
        if op == "host", d["value"] as? Bool == false {
            disableHost()
            return
        }
        guard let me = inventory?.me, opening == nil, hostService.name == nil else { return }
        switch op {
        case "host":
            guard me.accessible, d["value"] as? Bool == true, d["id"] as? String == me.id else { return }
            if !access.enabled(me) { access = Access(owner: me.account) }
            saveAccess()
        case "sound":
            guard access.enabled(me), d["id"] as? String == me.id, let value = d["value"] as? Bool else { return }
            access.sound = value
            saveAccess()
        case "grant":
            guard access.enabled(me), let id = d["id"] as? String,
                let peer = inventory?.incoming.first(where: { $0.id == id }),
                d["account"] as? String == peer.account,
                let yes = d["value"] as? Bool
            else { return }
            if yes { access.guests.insert(peer.account) } else { access.guests.remove(peer.account) }
            saveAccess()
        case "screen": if access.enabled(me) { MacDesktop.requestScreen() }
        case "control": if access.enabled(me) { MacDesktop.requestControl() }
        default: break
        }
    }
    func reconcileHost() {
        guard !testMode else { return }
        let allow =
            access.enabled(inventory?.me) && !distribution.installing && !sleeping && !screenLocked && destination == nil
            && opening == nil && MacDesktop.permitted
        hostService.reconcile(inventory, access: access, allowed: allow)
    }
    func hostModel() -> [String: Any] {
        let me = inventory?.me
        let enabled = access.enabled(me)
        let observing = enabled && !testMode
        let guests: [[String: Any]] = (inventory?.incoming ?? []).compactMap { peer in
            guard let me, peer.user != me.user || peer.inboundOnly || peer.tagged || me.tagged else { return nil }
            return [
                "id": peer.id, "name": peer.name, "address": peer.address ?? "", "account": peer.account,
                "checked": enabled && access.guests.contains(peer.account), "online": peer.online,
            ]
        }
        return [
            "enabled": enabled, "sound": enabled && access.sound, "ready": hostService.running,
            "viewer": hostService.name ?? "",
            "possible": me?.accessible == true, "screen": !observing || CGPreflightScreenCaptureAccess(),
            "control": !observing || AXIsProcessTrusted(), "others": guests,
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
