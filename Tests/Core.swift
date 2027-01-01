import AppKit
import Carbon
import Foundation

@main
struct Verify {
    static var tests = 0
    static func check(_ good: Bool, _ name: String) {
        if !good {
            print("FAIL " + name)
            exit(1)
        }
        print("PASS " + name)
        tests += 1
    }
    static func main() throws {
        let install = InstallPreferences()
        check(install.receive && install.login, "Fresh Mac install enables receiving and login")
        check(InstallPreferences.parse(["receive":true]) == nil &&
            InstallPreferences.parse(["receive":"yes","login":true]) == nil, "Reject incomplete installation intent")
        for receive in [false,true] {
            for login in [false,true] {
                let selection = InstallPreferences(receive:receive,login:login)
                let message: [String:Any] = ["receive":receive,"login":login]
                check(InstallPreferences.parse(message) == selection, "Mac setup choice receive=\(receive) login=\(login)")
            }
        }
        check(InstallPreferences.offerDefaults(installed:true,automatic:false,configured:false) &&
            !InstallPreferences.offerDefaults(installed:false,automatic:false,configured:false) &&
            !InstallPreferences.offerDefaults(installed:true,automatic:true,configured:false) &&
            !InstallPreferences.offerDefaults(installed:true,automatic:false,configured:true),
            "Only the first interactive installed Mac launch offers defaults")
        let instanceParent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:instanceParent, withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:instanceParent) }
        let lock = MacInstance.acquire(in:instanceParent)
        check(lock >= 0 && (0..<14).allSatisfy { _ in MacInstance.acquire(in:instanceParent) == -1 },
              "Rapid launch attempts reuse one per-user process")
        close(lock)
        let restored = MacInstance.acquire(in:instanceParent)
        check(restored >= 0, "An exited Mac process never strands an instance lock")
        close(restored)
        let defaultsName = "RemoteRium.Test." + UUID().uuidString
        let defaults = UserDefaults(suiteName:defaultsName)!
        defer { defaults.removePersistentDomain(forName:defaultsName) }
        check(!InstallPreferences.knownUser(defaults), "A new Finder copy can offer install defaults")
        for key in ["setupCompleteV2","setupCompleteV1","accessV2","accessV3","receiveAfterSetup"] {
            defaults.set(false,forKey:key)
            check(InstallPreferences.knownUser(defaults), "Preserve existing Mac state for " + key)
            defaults.removeObject(forKey:key)
        }
        let loginEvent = NSAppleEventDescriptor(eventClass:kCoreEventClass, eventID:kAEOpenApplication,
            targetDescriptor:nil, returnID:AEReturnID(kAutoGenerateReturnID),transactionID:AETransactionID(kAnyTransactionID))
        check(!InstallPreferences.loginEvent(loginEvent) && !InstallPreferences.loginEvent(nil),
            "Ordinary Finder launch is visible")
        loginEvent.setParam(NSAppleEventDescriptor(enumCode:keyAELaunchedAsLogInItem), forKeyword:keyAEPropData)
        check(InstallPreferences.loginEvent(loginEvent) &&
            InstallPreferences.background(installed:true,loginEvent:true,args:[]), "Mac login event starts menu only")
        check(!InstallPreferences.background(installed:false,loginEvent:true,args:["--background"]) &&
            !InstallPreferences.background(installed:true,loginEvent:false,args:[]) &&
            InstallPreferences.background(installed:true,loginEvent:false,args:["--background"]),
            "Background mode only on an installed Mac, interactive launch opens normally")
        let waiting = Access(owner:"me@42")
        check(waiting.waitingForNetwork(nil) && !waiting.enabled(nil) &&
            !Access(owner:"me@42",paused:true).waitingForNetwork(nil) && !Access().waitingForNetwork(nil),
            "Offline Mac reception can be paused, but offline intent never permits access")
        let raw = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
        let inv = try Inventory.decode(Data(raw.utf8))
        check(
            inv.running && inv.dns && inv.me?.canOpen == false && inv.me?.canCheck == true,
            "Local machine never opens itself")
        check(
            inv.sharees == 1 && inv.peers.count == 7 && inv.peers.filter { $0.canOpen }.count == 1,
            "Sharing direction, aliases, duplicates")
        check(
            inv.peers.first?.name == "편집실"
                && inv.peers.first?.host == "edit01.example.ts.net"
                && inv.peers.first?.ips.count == 2, "MagicDNS, IPv4 and IPv6")
        check(
            inv.peers.first { $0.id == "phone" }?.canCheck == false
                && inv.peers.first { $0.id == "missing" }?.name == "title",
            "Show but never contact phones or unnamed hosts")
        check(
            inv.peers.first { $0.id == "expired" }?.online == false
                && inv.peers.first { $0.id == "bad" }?.host == nil, "No expired or invalid target")
        let stopped = try Inventory.decode(Data(raw.replacingOccurrences(of: "Running", with: "Stopped").utf8))
        check(!stopped.running && stopped.peers.isEmpty, "Stop clears peers")
        let missing = try Inventory.decode(
            Data(raw.replacingOccurrences(of: "\"Self\"", with: "\"Other\"").utf8))
        check(missing.me == nil && missing.peers.isEmpty, "No self, no outbound connection")
        check((try? Inventory.decode(Data("{}".utf8))) == nil, "Malformed status rejected")
        check(
            [
                "", "file:///", "127.0.0.1", "a.b.ts.net/", "a.b.ts.net@c.d.ts.net", "a.b.ts.net:7443",
                "a.b.ts.net.foo", "x.K.ts.net", "x.y.ts.net\u{0}",
            ].allSatisfy { Inventory.hostname($0) == nil }, "No arbitrary URL or credentials")
        let me = inv.me!
        let other = inv.peers.first!
        let phone = inv.candidate("100.80.32.12")!
        check(phone.id=="phone" && !phone.canCheck && !phone.canOpen && !phone.computer,
              "Mobile peer can request the browser page but cannot be probed as a host")
        let guest = inv.candidate("100.82.42.102")!
        check(inv.peers.contains(guest) && !guest.canCheck && me.routes(to:guest).isEmpty,
              "Share recipients appear in the device list without a reverse route or probe")
        check(
            inv.incoming.count == 3 && guest.inboundOnly && !guest.canOpen,
            "Inbound-only guest never opens in reverse")
        let noDNS = try Inventory.decode(
            Data(
                raw.replacingOccurrences(of: "EDIT01.EXAMPLE.ts.net.", with: "").replacingOccurrences(
                    of: "edit01.example.ts.net.", with: ""
                ).utf8))
        check(noDNS.peers.first?.canOpen == true && noDNS.peers.first?.host == nil, "Direct peer route without DNS")
        var both = other
        both.ips.append("fd7a:115c:a1e0::42")
        check(
            me.routes(to: both).count == 2 && me.routes(to: both).last?.1 == "fd7a:115c:a1e0::42",
            "Dual stack, no non-Tailscale route")
        var history = PeerChecks()
        history.record(other.id, .ready, at: 100)
        let more = Machine(id:"more", name:"More", os:other.os, host:nil, online:true, local:false,
                           ips:["100.80.32.44"], user:other.user)
        func updated(_ peers: [Machine], local: Machine = me) -> Inventory {
            Inventory(running:true, state:"Running", dns:true, me:local, peers:peers)
        }
        let next = history.refresh(updated([other, more, guest, phone]), previous:inv)
        check(next.map(\.id) == [more.id, other.id] && history.status(other.id, now:110) == .ready,
              "Keep a verified row during refresh and schedule unseen hosts before slow repeats")
        check(history.status(other.id, now:130) == nil, "Never display a 30 second old probe")
        history.record(more.id, .busy, at:125)
        let pair = updated([other, more])
        check(history.refresh(pair, previous:pair).map(\.id) == [other.id, more.id],
              "Probe the least recently checked computer first")
        _ = history.refresh(updated([both]), previous:inv)
        check(history.status(other.id, now:111) == nil, "An address change invalidates the previous result")
        var changedMe = me
        changedMe.user += 1
        history.record(other.id, .ready, at:100)
        _ = history.refresh(updated([other], local:changedMe), previous:inv)
        check(history.status(other.id, now:110) == nil, "Changing the local account clears readiness")
        var oneWay = other
        oneWay.inboundOnly = true
        history.record(other.id, .ready, at:100)
        let restricted = history.refresh(updated([oneWay]), previous:inv)
        check(restricted.isEmpty && history.status(other.id, now:110) == nil,
              "Never retain an outbound state after a one-way share change")
        let identity = Data(#"{"Node":{"User":10,"StableID":"target","Addresses":["100.80.32.11/32"]}}"#.utf8)
        check(
            Network.identity(other, address: "100.80.32.11", data: identity)
                && !Network.identity(guest, address: "100.82.42.102", data: identity),
            "Whois binds source, node ID and owner")
        let oldData = Data(#"{"owner":"me@42","paused":true,"sound":false}"#.utf8)
        let previous = try JSONDecoder().decode(Access.self, from: oldData)
        let rewritten = try JSONEncoder().encode(previous)
        check(previous == Access(owner:"me@42",paused:true) && !String(decoding:rewritten,as:UTF8.self).contains("sound"),
            "Mac retains previous reception choice and drops obsolete audio setting")
        var access = Access()
        check(!access.allows(me, other, verified: true), "Global pause disables all peers")
        access.owner = me.account
        check(access.allows(me, other, verified: true) && access.allows(me, guest, verified: true),
              "Verified Tailscale peers connect without a device grant")
        var tagged = guest
        tagged.tagged = true
        check(access.allows(me, tagged, verified: true) && !access.allows(me, guest, verified: false),
            "Tagged peer and verified incoming identity")
        var changed = me
        changed.user = 26
        check(!access.allows(changed, guest, verified: true) && !changed.matches(me),
              "Switching local identity stops the listener")
        let redacted = raw.replacingOccurrences(of: #""DNSName": "shared.example.ts.net.""#,
            with: #""HostName":"device-of-shared-to-user","DNSName":"""#)
            .replacingOccurrences(of: #""Peer": {"#, with: #""User":{"90":{"DisplayName":"디자인팀"}},"Peer":{"#)
        let hidden = try Inventory.decode(Data(redacted.utf8)).candidate("100.82.42.102")
        check(hidden?.name == "디자인팀 · 42.102" && hidden?.hiddenName == true && hidden?.canOpen == false,
            "Redacted name uses display name and address without creating a route")
        let fallback = try Inventory.decode(Data(redacted.replacingOccurrences(of:"디자인팀", with:"test@example.com").utf8))
        check(fallback.candidate("100.82.42.102")?.name == "공유 기기 · 42.102", "Hide login addresses in labels")
        check(
            Network.address("100.64.4.12") != nil && Network.address("fd7a:115c:a1e0::abcd:1") != nil
                && Network.address("127.0.0.1") == nil && Network.address("0.0.0.0") == nil
                && Network.address("100.100.100.100") == nil, "No localhost, wildcard or DNS proxy")
        check(
            Physical.codes[34] == "KeyI" && Physical.codes[61] == "AltRight" && Physical.codes[63] == "Fn"
                && Physical.codes[79] == "F18", "Mac physical key table")
        check((1...20).allSatisfy { Physical.codes.values.contains("F" + String($0)) }, "F1–F20 on Mac")
        check(
            Physical.hotkey(34, [.control, .shift]) != nil && Physical.hotkey(34, [.command, .shift]) == nil
                && Physical.hotkey(34, [.control, .shift, .function]) == nil, "Exact native shortcut")
        let leftAndRight = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.control.rawValue | 0x2001)
        let onlyRight = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.control.rawValue | 0x2000)
        check(
            Physical.sideIsDown(59, leftAndRight, held: false)
                && Physical.sideIsDown(62, leftAndRight, held: false)
                && !Physical.sideIsDown(59, onlyRight, held: true)
                && Physical.sideIsDown(62, onlyRight, held: true), "Simultaneous left and right Control")
        check((0...4).map(Physical.browserButton) == [0, 2, 1, 3, 4], "Native to DOM mouse numbering")
        var input = InputState()
        check(
            input.key("KeyK", down: true).isEmpty && input.button(1, down: true).isEmpty,
            "Inactive input blocked")
        for initial in [false,true] {
            input.begin(capsLock:initial)
            let newMask=initial ? 0:16
            check(input.receiveLock(down:true,repeated:true).isEmpty && input.receiveLock(down:false,repeated:false).isEmpty &&
                  input.mods==16-newMask,"Late Caps Lock events are ignored from either initial state")
            let edge=input.receiveLock(down:true,repeated:false)
            check(edge.count==1 && edge[0]["mods"] as? Int==newMask && input.held(57) &&
                  input.receiveLock(down:true,repeated:true).isEmpty && input.receiveLock(down:true,repeated:false).isEmpty &&
                  input.mods==newMask,"Remote Caps Lock holds one logical key across duplicates")
            check(input.receiveLock(down:false,repeated:false).count==1 && input.mods==newMask && !input.held(57) &&
                  input.receiveLock(down:true,repeated:false).count==1 && input.mods==16-newMask &&
                  input.end().compactMap{$0["kind"] as? String}==["keyup","end"] && !input.held(57),
                  "Second press reverses the lock and detach closes it exactly once")
        }
        input.begin(capsLock: false)
        for k in ["ShiftLeft", "AltRight", "ControlRight", "MetaLeft", "Fn", "KeyF"] {
            _ = input.key(k, down: true)
        }
        check(input.mods == 15 && input.keys.count == 6, "Modifier combination")
        check(
            input.key("KeyF", down: true).isEmpty
                && input.key("KeyF", down: true, repeated: true).first?["repeat"] as? Bool == true,
            "Repeat distinguished from duplicate press")
        check(
            input.lock(true).count == 2 && input.mods == 31 && input.lock(true).isEmpty,
            "Caps Lock state change")
        for i in 0...4 { _ = input.button(i, down: true) }
        check(
            input.buttons.count == 5 && input.mask == 31 && input.button(9, down: true).isEmpty,
            "Multiple held buttons")
        _ = input.move(-5, 8)
        check(
            input.x == 0 && input.y == 1 && input.move(.nan, 0).isEmpty
                && input.scroll(dx: .infinity, dy: 0, precise: false).isEmpty, "Pointer limits")
        let wheel = input.scroll(dx: 1, dy: -2, precise: false)
        check(
            wheel.first?["dx"] as? Double == -32 && wheel.first?["dy"] as? Double == 64, "Wheel axes and units")
        _ = input.key("F13", down: true, source: 5)
        check(
            input.key("F13", down: true).isEmpty && input.key("F13", down: false, source: 5).isEmpty
                && input.keys.contains("F13"), "Shared mouse and keyboard mapping")
        let end = input.end()
        check(
            end.count == 13 && end.first?["button"] as? Int == 4 && end[5]["code"] as? String == "F13"
                && end.last?["kind"] as? String == "end", "Mouse then keyboard release order")
        check(
            !input.active && input.keys.isEmpty && input.buttons.isEmpty && input.mods == 0
                && input.end().isEmpty, "Release idempotence")
        print("OK", tests, "Swift checks")
    }
}
