import AppKit

// Optional command-line equivalent of the installer. It only creates a new installation.
if Array(CommandLine.arguments.dropFirst()) == ["--install"] {
    do {
        guard !MacDistribution.installed,
              !MacDistribution.directories.contains(where:{ FileManager.default.fileExists(
                atPath:$0.appendingPathComponent(MacDistribution.name).path) }) else { throw UpdateIssue.changed }
        let installed = try MacDistribution.installCopy()
        guard installed.fresh else { throw UpdateIssue.changed }
        try MacDistribution.signed(installed.app,version:MacDistribution.version,gatekeeper:true)
        try MacDistribution.process("/usr/bin/open",["-g","-n",installed.app.path,"--args","--background-open"] + InstallPreferences().arguments)
        print("Installed and launched Remote Rium \(MacDistribution.version)")
        exit(0)
    } catch { print("Installation unavailable. Check signing, existing apps and folder access."); exit(1) }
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
