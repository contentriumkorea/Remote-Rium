import Foundation

// Replace *only* the external OS boundary with an isolated loopback socket, status and whois records.
enum FixtureEnvironment {
    static var port: UInt16 = 0
    static var ip = "100.80.32.11"
    static var status: Inventory!
    static var identity = Data()
    static func listener(_ local: String) throws -> Wire {
        guard local == "100.80.32.10" else { throw WireFailure.inaccessible }
        let socket = try Wire.listen(on: "127.0.0.1", port: 0)
        port = socket.ephemeralPort
        return socket
    }
    static func source(_ remote: String) -> String { remote == "127.0.0.1" ? ip : "" }
    static func fresh() throws -> Inventory { status }
    static func verified(_ peer: Machine, _ source: String) -> Bool {
        Network.identity(peer, address: source, data: identity)
    }
}
extension Interop {
    // The actual HTTP, WebSocket, admission and input paths are exercised on loopback.
    static func mobile(_ dir: URL, _ frame: Data) throws {
        let inv = try Inventory.decode(Data(contentsOf: URL(fileURLWithPath:"Tests/inventory.json")))
        FixtureEnvironment.status = inv
        FixtureEnvironment.ip = "100.80.32.12"
        FixtureEnvironment.identity = Data(#"{"Node":{"StableID":"phone","User":10,"Addresses":["100.80.32.12/32"]}}"#.utf8)
        let plan=RRVideoPlan(x:0,y:0,width:320,height:180,mode:1)
        guard let packet=MacDesktop.packet(frame,canvas:(320,180),part:plan,codec:1,preview:false) else {
            throw WireFailure.transport
        }
        let desktop = TestDesktop(packet)
        desktop.streamSound = true
        let host = HostService(create: { desktop })
        defer { host.stopAndDrain() }
        host.reconcile(inv,access:Access(owner:inv.me!.account),allowed:true)
        guard host.running else { throw WireFailure.inaccessible }
        try Data(String(FixtureEnvironment.port).utf8).write(to:dir.appendingPathComponent("mobile-port"),options:.atomic)
        let finish = Wire.now+23
        while host.name == nil && Wire.now<finish { Thread.sleep(forTimeInterval:0.01) }
        while host.name != nil && Wire.now<finish { Thread.sleep(forTimeInterval:0.01) }
        guard desktop.stopped, desktop.video?.detail==true, desktop.video?.showCursor==false else { throw WireFailure.timeout }
        check(desktop.history.contains("mousedown 0") && desktop.history.contains("mousedown 2")
            && desktop.history.contains("wheel") && desktop.history.contains("text") && desktop.history.contains("keydown Enter")
            && desktop.history.last=="end", "Mobile Swift fixture receives touch, scroll, text and final release")
        let whole = "안녕 Remote Rium" + String(repeating:"가", count:127) + "👩‍💻" + String(repeating:"나", count:889) + "🙂끝"
        check(desktop.testMouse.joined(separator:" ").contains("+0x1 +2x1 -0x1 -2x1 +0x1 -0x1 +0x2 -0x2"),
              "Mobile Swift host receives both button transitions and double-click counts")
        check(Array(desktop.history.suffix(5)) == ["mousedown 0","mousedown 4","mouseup 4","mouseup 0","end"],
              "Mobile Swift host releases the side and main buttons when the browser closes")
        check(desktop.testWheels.contains([-0.25,0.5,0]) && desktop.testWheels.contains([-32,64,1]) &&
              (desktop.testWheels.contains([-390,219,0]) || desktop.testWheels.contains([-693,390,0])),
              "Swift host receives pixel, line and page wheel travel without losing either axis")
        let editKeys = ["Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown","Enter","Enter","ArrowDown","ArrowDown",
                        "Enter","Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown",
                        "Home","End","PageUp","PageDown","ArrowRight","ArrowRight"]
        let edits = desktop.history.filter { $0.hasPrefix("keydown ") || $0.hasPrefix("keyup ") }
        check(edits == editKeys.flatMap { ["keydown " + $0,"keyup " + $0] },
              "Swift host receives only the intended editing pulses from the focused screen and composer")
        check(desktop.syntheticText.utf16.elementsEqual(whole.utf16)
              && desktop.history.filter { $0 == "keydown Enter" }.count == 3,
              "Swift host receives the complete mobile IME sequence and three separate Return presses")
    }
    static func admission(_ frame: Data) throws {
        let inv = try Inventory.decode(Data(contentsOf: URL(fileURLWithPath: "Tests/inventory.json")))
        FixtureEnvironment.status = inv
        let access = Access(owner: inv.me!.account)
        let desktop = TestDesktop(frame)
        let host = HostService(create: { desktop })
        defer { host.stop() }
        host.reconcile(inv, access: Access(), allowed: true)
        check(!host.running, "Swift no listener while disabled")
        host.reconcile(inv, access: access, allowed: false)
        check(!host.running, "Swift permissions gate")
        host.reconcile(inv, access: access, allowed: true)
        check(host.running, "Swift test host opens only its loopback socket")
        func request(_ op: Packet, _ id: String = "me") throws -> Wire {
            let w = try Wire.connect(from: loop, to: loop, port: FixtureEnvironment.port)
            try w.send(op, Data(id.utf8))
            return w
        }
        let denied = try request(.connect)
        let result = try denied.receive([.denied])
        check(
            result.0 == .denied && !desktop.stopped && host.name == nil,
            "Swift rejects missing whois on an owned peer")
        let wrong = try request(.connect, "not-this-host")
        check((try? wrong.receive([.accepted, .ready, .denied])) == nil, "Swift rejects mismatched destination")
        FixtureEnvironment.ip = "100.82.42.102"
        let guest = try request(.connect)
        let answer = try guest.receive([.denied])
        check(answer.0 == .denied && host.name == nil, "Swift denies shared source without whois")
        FixtureEnvironment.identity = Data(
            #"{"Node":{"StableID":"share","User":90,"Addresses":["100.82.42.102/32"]}}"#.utf8)
        let probe = try request(.probe)
        _ = try probe.receive([.ready])
        check(host.name == nil && !desktop.stopped, "Swift status probe creates no desktop")
        let session = try request(.connect)
        _ = try session.receive([.accepted])
        let (_, playback) = try session.receive([.audio])
        check(playback == Data(repeating: 0x42, count: 3840), "Swift host sends playback at acceptance without an audio setting")
        _ = try session.receive([.picture])
        try session.send(.ack)
        try session.send(.input, Data(contentsOf: URL(fileURLWithPath: "Tests/events.json")))
        let busy = try request(.connect)
        _ = try busy.receive([.busy])
        check(host.name == "shared", "Swift accepts a verified different account directly and blocks a second viewer")
        _ = try session.receive([.picture])
        try session.send(.ack)
        _ = try session.receive([.picture])
        try session.send(.ack)
        _ = try session.receive([.idle])
        host.reconcile(inv, access: Access(), allowed: true)
        let end = Wire.now + 3
        while host.name != nil && Wire.now < end { Thread.sleep(forTimeInterval: 0.02) }
        check(
            !host.running && host.name == nil && desktop.stopped && desktop.history.last == "end",
            "Swift revocation closes the live socket and releases held keys")

        let fixture = TestDesktop(frame)
        let separate = HostService(create: { fixture })
        defer { separate.stop() }
        separate.reconcile(inv, access: access, allowed: true)
        let reverse = try request(.connect)
        _ = try reverse.receive([.accepted])
        _ = try reverse.receive([.audio])
        _ = try reverse.receive([.picture])
        try reverse.send(.audio, playback)
        let cutoff = Wire.now + 2
        while separate.name != nil && Wire.now < cutoff { Thread.sleep(forTimeInterval: 0.015) }
        check(separate.name == nil && fixture.stopped && fixture.history.isEmpty,
              "Swift host refuses viewer-to-host audio and stops the test session")
    }
}
