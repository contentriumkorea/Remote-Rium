import AppKit

// A disk image or a downloaded archive is never a working copy of the client.
if CommandLine.arguments.contains("--install") {
    print("Remote Rium을 응용 프로그램 폴더에 드래그한 뒤 설치한 앱을 여세요.")
    exit(2)
}
// Read-only release self-test. Never accepts a destination path or installs a package.
if CommandLine.arguments.dropFirst().first == "--verify-update" {
    let args = CommandLine.arguments
    do {
        guard args.count == 4 else { throw UpdateIssue.invalid }
        let payload = try Data(contentsOf:URL(fileURLWithPath:args[2]))
        guard let plan = try MacRelease.verify(payload,current:"0.0.0"),
              try MacRelease.verify(payload,current:plan.version) == nil else { throw UpdateIssue.invalid }
        let asset = try Data(contentsOf:URL(fileURLWithPath:args[3]))
        let staged = try StagedMac.prepare(plan,data:asset,verifyingOnly:true)
        staged.discard()
        print("PASS Signed Mac update \(plan.version), exact bytes, Apple designated requirement and Gatekeeper")
        exit(0)
    } catch { print("Rejected update"); exit(1) }
}
#if !TESTING
    if !MacDistribution.installed {
        if !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) {
            _ = RemoteApplication.shared
            _ = NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Remote Rium을 응용 프로그램에 설치하세요"
            alert.informativeText = "앱 아이콘을 응용 프로그램 폴더로 드래그하세요. 복사가 끝나면 그 폴더에서 Remote Rium을 여세요."
            alert.addButton(withTitle: "확인")
            alert.addButton(withTitle: "응용 프로그램 열기")
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.open(MacDistribution.directories[0])
            }
        }
        exit(2)
    }
#endif
if CommandLine.arguments.contains("--check") {
    Task.detached {
        do {
            let inv = try Network.inventory()
            let checked = inv.me.map { me in me.address.map { Network.verify(me, $0) } ?? false } ?? false
            let bindable = inv.me?.addresses.filter(Wire.canBind).count ?? 0
            print(
                "Tailscale=\(inv.state) boundAddresses=\(bindable) verifiedSelf=\(checked) outbound=\(inv.peers.filter{$0.canOpen}.count) inboundCandidates=\(inv.incoming.count) sharees=\(inv.sharees) listed=\(inv.peers.count)"
            )
            exit(inv.running && checked && bindable > 0 ? 0 : 2)
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
    dispatchMain()
}
#if !TESTING
    // Launch Services reuses the app in normal use. Also serialize simultaneous
    // launches (including two installed paths) without leaving a stale PID file.
    let instanceLock = MacInstance.acquire()
    if instanceLock == -1 {
        if !CommandLine.arguments.contains("--background") {
            DistributedNotificationCenter.default().postNotificationName(
                MacInstance.reopen, object:nil, userInfo:nil, deliverImmediately:true)
        }
        exit(0)
    }
    if instanceLock < 0 {
        _ = RemoteApplication.shared
        let alert = NSAlert()
        alert.messageText = "Remote Rium을 시작할 수 없습니다"
        alert.informativeText = "사용자 임시 폴더에 쓰기 권한이 있는지 확인하세요."
        if !CommandLine.arguments.contains("--background") { alert.runModal() }
        exit(1)
    }
#endif
let application = RemoteApplication.shared
let client = Client()
#if TESTING
    client.testMode = true
    _ = application.setActivationPolicy(.prohibited)
#else
    // Wait for the launch Apple event before deciding whether a Dock icon is needed.
    _ = application.setActivationPolicy(MacDistribution.installed ? .accessory : .regular)
#endif
application.delegate = client
application.run()
