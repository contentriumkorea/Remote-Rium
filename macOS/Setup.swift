import AppKit
import ApplicationServices
import ServiceManagement

final class DistributionState {
    var setup = false, installing = false, didClose = false
    var directSetup = false, preserveSettings = false
    var automatic = true, checking = false
    var setupError = "", status = "", nextVersion = ""
    var due = Double.infinity, poll = 0.0
    var pending: StagedMac?
    var request: Task<Void,Never>?
    var serial = 0

    func configure() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["automaticUpdates":true])
        automatic = defaults.bool(forKey:"automaticUpdates")
        setup = !MacDistribution.installed
        preserveSettings = setup && (MacDistribution.existing != nil || InstallPreferences.knownUser(defaults))
        due = ProcessInfo.processInfo.systemUptime + 8
    }
    func cancel() {
        serial += 1
        request?.cancel()
        request = nil
        checking = false
        nextVersion = ""
        pending?.discard()
        pending = nil
    }
}

extension Client {
    func configureFirstLaunch() {
        guard MacDistribution.installed, !testMode, !loginLaunch else { return }
        let prefs = UserDefaults.standard
        let configured = InstallPreferences.knownUser(prefs)
        if let selection = InstallPreferences.selection(CommandLine.arguments, installed:true, configured:configured) {
            completeFirstLaunch(selection)
        } else if !configured && SMAppService.mainApp.status == .notRegistered {
            // Finder copies do not pass through our installer. Explain the scope before receiving.
            distribution.directSetup = true
            distribution.setup = true
        }
    }
    private func completeFirstLaunch(_ selection:InstallPreferences) {
        let prefs = UserDefaults.standard
        guard MacDistribution.installed, !testMode, !InstallPreferences.knownUser(prefs) else { return }
        prefs.set(true, forKey:"setupCompleteV2")
        pendingReceive = selection.receive
        prefs.set(pendingReceive, forKey:"receiveAfterSetup")
        guard selection.login else { return }
        let service = SMAppService.mainApp
        do {
            if service.status == .notRegistered { try service.register() }
        } catch {
            distribution.setupError = "로그인 시 자동 실행을 등록하지 못했습니다. 설정 → 일반에서 다시 시도하세요."
        }
        // Respect a previously denied login item. Never open System Settings on an unattended launch.
        if service.status == .requiresApproval {
            distribution.setupError = "시스템 설정의 로그인 항목에서 Remote Rium을 허용하세요."
        }
    }

    var canReplace: Bool {
        destination == nil && opening == nil && hostService.name == nil && !sleeping && !screenLocked &&
        !distribution.installing && !closing
    }
    func setupModel() -> [String:Any] {
        let s = distribution
        let installed = testMode || MacDistribution.installed
        let status = installed && !testMode ? SMAppService.mainApp.status : .notRegistered
        return [
            "show":s.setup, "installed":installed, "directSetup":s.directSetup, "preserveSettings":s.preserveSettings, "busy":s.installing, "error":s.setupError,
            "tailscale":testMode || Network.binaries.prefix(2).contains(where:FileManager.default.isExecutableFile(atPath:)),
            "idle":canReplace, "version":MacDistribution.version,
            "login":status == .enabled, "reviewLogin":status == .requiresApproval
        ]
    }
    func updateModel() -> [String:Any] {
        let s = distribution
        return ["automatic":s.automatic, "checking":s.checking, "ready":s.pending != nil,
                "status":s.status, "next":s.nextVersion, "idle":canReplace]
    }
    func tickDistribution(_ now:Double) {
        let s = distribution
        guard !testMode, loaded, !s.didClose, !s.installing, !sleeping, !screenLocked else { return }
        let checkingPermissions = access.enabled(inventory?.me) && !hostService.running
        if (s.setup || checkingPermissions) && window.isVisible && destination == nil && now >= s.poll {
            s.poll = now + 1.5
            if access.enabled(inventory?.me) { reconcileHost() }
            renderHome()
        }
        if s.automatic && MacDistribution.installed && now >= s.due && canReplace && !s.checking &&
            s.pending == nil { checkRelease() }
    }
    func distributionMessage(_ op:String, _ d:[String:Any]) -> Bool {
        guard !testMode else { return false }
        let s = distribution
        guard !s.didClose, !s.installing else { return true }
        switch op {
        case "launchAtLogin":
            guard NSApp.isActive, window.isKeyWindow, MacDistribution.installed,
                let value = d["value"] as? Bool else { return true }
            do {
                let service = SMAppService.mainApp
                if value {
                    if service.status != .enabled && service.status != .requiresApproval { try service.register() }
                    if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                } else if service.status != .notRegistered { try service.unregister() }
                s.setupError = ""
            } catch { s.setupError = "시스템 설정의 로그인 항목에서 Remote Rium을 확인하세요." }
        case "reopenSetup":
            s.setupError = ""
            s.setup = true
        case "finishSetup":
            if s.directSetup {
                guard NSApp.isActive, window.isKeyWindow else { return true }
                completeFirstLaunch(InstallPreferences(receive:false, login:false))
                s.directSetup = false
            }
            s.setup = false
        case "setupRefresh":
            s.setupError = ""
            reconcileHost()
            if !loading && opening == nil { refresh() }
        case "installApp":
            guard s.setup, canReplace, window.isKeyWindow, NSApp.isActive,
                  let selection = InstallPreferences.parse(d) else { return true }
            if s.directSetup && MacDistribution.installed {
                s.setup = false
                s.directSetup = false
                completeFirstLaunch(selection)
                reconcileHost()
            } else if !MacDistribution.installed { installThisMac(selection) }
        case "startTailscale":
            guard NSApp.isActive && window.isKeyWindow else { return true }
            if let binary = Network.binaries.prefix(2).first(where:FileManager.default.isExecutableFile(atPath:)) {
                let app = URL(fileURLWithPath:binary).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                NSWorkspace.shared.open(app)
            } else if let url = URL(string:"https://tailscale.com/download/mac") {
                NSWorkspace.shared.open(url)
            }
        case "setupRestart":
            guard MacDistribution.installed, canReplace, NSApp.isActive && window.isKeyWindow else { return true }
            relaunch(MacDistribution.running)
        case "automaticUpdates":
            guard let enabled = d["value"] as? Bool else { return true }
            s.automatic = enabled
            UserDefaults.standard.set(enabled,forKey:"automaticUpdates")
            if !enabled {
                s.cancel()
                s.status = "자동 업데이트가 꺼져 있습니다."
            } else {
                s.status = ""
                s.due = 0
            }
        case "checkUpdate":
            guard !s.checking && s.pending == nil else { return true }
            checkRelease()
        case "applyUpdate":
            guard s.pending != nil, canReplace, NSApp.isActive && window.isKeyWindow else { return true }
            applyOnMac(restart:true)
        default: return false
        }
        renderHome()
        return true
    }
    func relaunch(_ app:URL, initial:InstallPreferences? = nil) {
        let s = distribution
        s.installing = true
        hostService.stopAndDrain()
        do {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:"/usr/bin/open")
            task.arguments = ["-n", app.path] + (initial.map { ["--args"] + $0.arguments } ?? [])
            try task.run()
            NSApp.terminate(nil)
        } catch {
            s.installing = false
            s.setupError = "응용 프로그램에서 Remote Rium을 다시 열어 주세요."
            s.status = s.setupError
            reconcileHost()
            renderHome()
        }
    }
    func installThisMac(_ selection:InstallPreferences) {
        let s = distribution
        s.setupError = ""
        s.installing = true
        hostService.stopAndDrain()
        Task { @MainActor in
            do {
                // Do not replace an installed copy that is currently accepting connections.
                let copies = NSRunningApplication.runningApplications(withBundleIdentifier:MacDistribution.bundleID)
                if let other = copies.first(where:{ $0.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                    $0.bundleURL.map(MacDistribution.supported) == true }) {
                    s.installing = false
                    s.setupError = "이미 실행 중인 Remote Rium을 종료한 뒤 다시 설치하세요."
                    _ = other.activate(options:[])
                    reconcileHost()
                    renderHome()
                    return
                }
                let result = try await Task.detached(priority:.userInitiated) { try MacDistribution.installCopy() }.value
                if !s.didClose {
                    relaunch(result.app, initial:result.fresh && !s.preserveSettings ? selection : nil)
                }
            } catch {
                s.setupError = "설치를 완료하지 못했습니다. 정식 배포본과 응용 프로그램 폴더의 쓰기 권한을 확인하세요."
                s.installing = false
                reconcileHost()
                renderHome()
            }
        }
    }
    func checkRelease() {
        let s = distribution
        guard !testMode, !s.didClose, !s.checking && s.pending == nil else { return }
        s.checking = true
        s.due = ProcessInfo.processInfo.systemUptime + 21600
        s.nextVersion = ""
        s.status = "새 버전을 확인하고 있습니다."
        let generation = s.serial
        renderHome()
        s.request = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if generation == s.serial {
                    s.checking = false
                    s.request = nil
                    self.renderHome()
                }
            }
            do {
                let manifest = try await ReleaseTransport.get(MacRelease.latest,limit:4096)
                guard generation == s.serial else { return }
                guard let plan = try MacRelease.verify(manifest,current:MacDistribution.version) else {
                    s.status = "최신 버전입니다."
                    return
                }
                s.nextVersion = plan.version
                guard MacDistribution.installed else {
                    s.status = "응용 프로그램에 설치하면 \(plan.version) 버전으로 업데이트할 수 있습니다."
                    return
                }
                s.status = "\(plan.version) 버전을 내려받고 있습니다."
                self.renderHome()
                let zip = try await ReleaseTransport.get(plan.asset,limit:plan.bytes)
                guard generation == s.serial else { return }
                s.status = "파일과 Apple 개발자 서명을 확인하고 있습니다."
                self.renderHome()
                let candidate = try await Task.detached(priority:.utility) { try StagedMac.prepare(plan,data:zip) }.value
                guard generation == s.serial && !s.didClose else { candidate.discard(); return }
                s.pending = candidate
                s.status = "\(plan.version) 준비 완료 · 원격 연결이 없을 때 앱을 종료하면 적용됩니다."
            } catch {
                guard generation == s.serial else { return }
                switch error {
                case UpdateIssue.invalid, UpdateIssue.older:
                    s.status = "버전 또는 서명을 확인하지 못해 업데이트를 중단했습니다."
                default:
                    s.status = "업데이트를 확인하지 못했습니다. 연결을 확인하고 다시 시도하세요."
                }
                s.due = ProcessInfo.processInfo.systemUptime + 3600
            }
        }
    }
    func applyOnMac(restart:Bool) {
        let s = distribution
        guard canReplace, let candidate = s.pending else { return }
        s.installing = true
        s.pending = nil
        hostService.stopAndDrain()
        do {
            try candidate.install()
            if restart { relaunch(MacDistribution.running) }
        } catch {
            if case UpdateIssue.changed = error { /* Keep both copies for recovery. */ }
            else { candidate.discard() }
            s.installing = false
            s.status = "업데이트를 적용하지 못했습니다. 설치 위치와 쓰기 권한을 확인하세요."
            if !s.didClose { reconcileHost() }
        }
    }
    func closeDistribution() {
        let s = distribution
        guard !s.didClose && !testMode else { return }
        s.didClose = true
        if canReplace { applyOnMac(restart:false) }
        s.cancel()
    }
}
