import AppKit
import ApplicationServices
import WebKit
import Carbon

final class Notice: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.07, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: textColor ?? NSColor.white,
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
        ]
        let str = stringValue as NSString
        let size = str.size(withAttributes: attrs)
        str.draw(
            at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
            withAttributes: attrs)
    }
}

extension Client {
    func scaleMenu() -> NSMenu {
        let menu = NSMenu(title: "원격 화면 배율")
        for (index, title) in ["창에 맞춤", "1.5배", "2배", "원본 크기"].enumerated() {
            let option = menu.addItem(withTitle: title, action: #selector(selectScale(_:)), keyEquivalent: "")
            option.target = self
            option.tag = index
            option.state = index == viewScale ? .on : .off
        }
        return menu
    }
    @objc func selectScale(_ sender: NSMenuItem) {
        let level = sender.tag
        guard (0...3).contains(level), validateMenuItem(sender), let w = web else { return }
        let generation = epoch
        w.callAsyncJavaScript(
            "return window.rrSetView?.(level)", arguments: ["level": level], in: nil, in: .defaultClient
        ) { [weak self, weak w] result in
            guard let self, let w, self.epoch == generation, self.web === w, !self.closing,
                  (try? result.get() as? Bool) == true else { return }
            self.viewScale = level
        }
    }
    func startSession(_ dest: Destination) {
        guard destination == nil, !closing, let bridge = resource("Bridge", "js"),
            let displayCode = resource("Display","js"),
            let gesture = resource("Gesture", "js")
        else { return }
        let code=bridge.replacingOccurrences(of:"/* ##RIUM_DISPLAY## */",with:displayCode)
        destination = dest
        viewScale = 0
        reconcileHost()
        viewerStarted = false
        probeTask?.cancel()
        epoch += 1
        initialCommand =
            !dest.lab && NSApp.isActive && window.isKeyWindow
            && UserDefaults.standard.bool(forKey: "autoCommand")
        sessionStarted = ProcessInfo.processInfo.systemUptime
        heartbeat = sessionStarted
        ready = false
        home.isHidden = true
        if dest.peer != nil, !testMode, !window.styleMask.contains(.fullScreen),
           let area = window.screen?.visibleFrame {
            let old = window.frame
            let width = min(area.width, max(old.width, (area.width * 0.94).rounded()))
            let height = min(area.height, max(old.height, (area.height * 0.94).rounded()))
            if width > old.width || height > old.height {
                listFrame = old
                window.setFrame(NSRect(x: (area.midX - width/2).rounded(), y: (area.midY - height/2).rounded(),
                                       width: width, height: height), display: true)
            }
        }
        window.title = "Remote Rium   ·   " + (dest.peer.map { label($0) } ?? dest.name)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.add(Sink(self), contentWorld: .defaultClient, name: "session")
        config.userContentController.addUserScript(
            WKUserScript(source: gesture, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        config.userContentController.addUserScript(
            WKUserScript(
                source: code, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let w = WKWebView(frame: .zero, configuration: config)
        web = w
        w.navigationDelegate = self
        w.allowsBackForwardNavigationGestures = false
        w.allowsMagnification = false
        w.underPageBackgroundColor = window.backgroundColor
        parent.addSubview(w)
        w.frame = parent.bounds
        w.autoresizingMask = [.width, .height]
        let message = Notice(labelWithString: "")
        message.isEditable = false
        message.isSelectable = false
        message.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(message)
        toast = message
        message.isHidden = true
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            message.topAnchor.constraint(equalTo: parent.topAnchor, constant: 22),
            message.heightAnchor.constraint(equalToConstant: 36),
            message.widthAnchor.constraint(equalToConstant: 164),
        ])
        parent.layoutSubtreeIfNeeded()
        if dest.lab {
            if let html = resource("Lab", "html") { w.loadHTMLString(html, baseURL: nil) }
        } else if let html = resource("Viewer", "html") {
            w.loadHTMLString(html, baseURL: nil)
        }
        window.makeFirstResponder(w)
    }

    func showMode(_ on: Bool) {
        guard let notice = toast, !closing else { return }
        toastWork?.cancel()
        notice.stringValue = on ? "커맨드 모드 ON" : "커맨드 모드 OFF"
        notice.textColor = on ? NSColor(srgbRed: 0.50, green: 0.80, blue: 1, alpha: 1) : .white
        notice.needsDisplay = true
        notice.isHidden = false
        let task = DispatchWorkItem { [weak notice] in notice?.isHidden = true }
        toastWork = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35, execute: task)
    }
    // Ordinary input uses only events delivered to the focused viewer by AppKit.
    // It never requests an event tap, locks the pointer or shows a mode notice.
    func beginOrdinaryInput(previousCaps: Bool? = nil) {
        guard !input.active, !commandMode, destination?.peer != nil, ready, !closing,
              !sleeping, !screenLocked, window.attachedSheet == nil,
              ProcessInfo.processInfo.systemUptime - heartbeat < 3,
              testMode || (NSApp.isActive && window.isKeyWindow && !IsSecureEventInputEnabled()) else { return }
        commandID += 1
        input.begin(capsLock: previousCaps ?? (!testMode && NSEvent.modifierFlags.contains(.capsLock)))
        send([["kind": "begin", "lock": false, "caps": (input.mods & 16) != 0,
               "languageKeys": languageKeys, "commandID": commandID]])
    }
    @objc func toggle() {
        if commandMode {
            detach()
            return
        }
        guard !closing, ready, let w = web, destination != nil,
            testMode || (NSApp.isActive && window.isKeyWindow)
        else { return }
        if input.active { detach() }
        window.makeFirstResponder(w)
        let lock = UserDefaults.standard.bool(forKey: "lockPointer")
        if !testMode {
            guard !IsSecureEventInputEnabled() && !sleeping && !screenLocked && window.attachedSheet == nil else { return }
            capture.start(lock: lock, trusted: AXIsProcessTrusted(), take: { [weak self] type, event in
                self?.takeCommandKey(type, event) ?? false
            }, lost: { [weak self] in self?.detach() })
        }
        commandID += 1
        commandMode = true
        if !testMode { shortcutFallback = !capture.available }
        input.begin(capsLock: !testMode && NSEvent.modifierFlags.contains(.capsLock))
        send([["kind": "begin", "lock": capture.mouseLocked, "caps": (input.mods & 16) != 0,
               "languageKeys": languageKeys, "commandID": commandID]])
        showMode(true)
    }
    func detach() {
        let announce = commandMode
        commandMode = false
        capture.stop()
        if input.active, destination?.peer != nil { sendToPeer([["kind":"end"]]) }
        heldLocal.removeAll()
        extra.removeAll()
        if input.active {
            let release = input.end()
            // Invalidate the view generation immediately. The explicit end above
            // releases the host even if the view never responds.
            commandID += 1
            // Do not replay a backlog of old presses after local control has been requested.
            batch.removeAll()
            send(release)
            if announce { showMode(false) }
        }
    }

    func finish(_ error: String) {
        guard !closing, let w = web else { return }
        closing = true
        ready = false
        detach()
        // Give the live viewer a chance to release all inputs before removing it.
        w.callAsyncJavaScript(
            "return window.rrSession?.([{kind:'end'}])", arguments: [:], in: nil, in: .defaultClient
        ) { [weak self, weak w] _ in
            guard let self, let w, self.web === w else { return }
            self.removeSession(error)
        }
        let generation = epoch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if let self, self.epoch == generation, self.closing { self.removeSession(error) }
        }
    }
    func removeSession(_ error: String) {
        epoch += 1
        link?.stop()
        link = nil
        batchBusy = false
        batch.removeAll()
        web?.configuration.userContentController.removeScriptMessageHandler(
            forName: "session", contentWorld: .defaultClient)
        web?.navigationDelegate = nil
        web?.stopLoading()
        web?.removeFromSuperview()
        web = nil
        toastWork?.cancel()
        toast?.removeFromSuperview()
        toast = nil
        destination = nil
        opening = nil
        closing = false
        initialCommand = false
        viewScale = 0
        window.title = "Remote Rium"
        if let frame = listFrame, !window.styleMask.contains(.fullScreen) {
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true)
        }
        listFrame = nil
        home.isHidden = false
        window.makeFirstResponder(home)
        homeError = error
        reconcileHost()
        renderHome()
        if !loading { refresh() }
    }
    func send(_ frames: [Frame]) {
        guard !frames.isEmpty, web != nil else { return }
        for frame in frames {
            let kind = frame["kind"] as? String
            if kind == "mousemove" && batch.last?["kind"] as? String == "mousemove" {
                batch[batch.count - 1] = frame
            } else {
                batch.append(frame)
            }
        }
        if batch.count > 512 {
            batch.removeAll()
            detach()
            return
        }
        drain()
    }
    func drain() {
        guard !batchBusy, !batch.isEmpty, let w = web else { return }
        let events = batch
        batch.removeAll(keepingCapacity: true)
        batchBusy = true
        let target = epoch
        w.callAsyncJavaScript(
            "return window.rrSession(events)", arguments: ["events": events], in: nil, in: .defaultClient
        ) { [weak self] result in
            guard let self, self.epoch == target else { return }
            self.batchBusy = false
            let nextStart = self.batch.contains { $0["kind"] as? String == "begin" }
            if self.input.active && !nextStart && (try? result.get() as? Bool) != true {
                self.detach()
            }
            self.drain()
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url else {
            decisionHandler(.cancel)
            return
        }
        let allowed = (webView === home || webView === web) && url.absoluteString == "about:blank"
        if allowed && webView === web {
            ready = false
            detach()
        }
        decisionHandler(allowed ? .allow : .cancel)
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if w === web && (error as NSError).code != NSURLErrorCancelled {
            finish("원격 화면을 열지 못했습니다. Tailscale 연결을 확인하세요.")
        }
    }
    func webView(_ w: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.webView(w, didFailProvisionalNavigation: navigation, withError: error)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        if w === web {
            finish("뷰어가 종료되어 로컬 입력으로 복귀했습니다.")
        } else if w === home, let html = resource("Home", "html") {
            loaded = false
            home.loadHTMLString(html, baseURL: nil)
        }
    }
}
