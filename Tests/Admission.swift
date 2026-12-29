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
    static func admission(_ frame: Data) throws {
        let inv = try Inventory.decode(Data(contentsOf: URL(fileURLWithPath: "Tests/inventory.json")))
        FixtureEnvironment.status = inv
        let access = Access(owner: inv.me!.account)
        let desktop = TestDesktop(frame)
        let host = HostService(create: { _ in desktop })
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
        let guest = try request(.probe)
        let answer = try guest.receive([.denied])
        check(answer.0 == .denied && host.name == nil, "Swift unauthorized inbound-only peer denied before capture")
        FixtureEnvironment.ip = "100.80.32.11"
        FixtureEnvironment.identity = Data(
            #"{"Node":{"StableID":"target","User":10,"Addresses":["100.80.32.11/32"]}}"#.utf8)
        let probe = try request(.probe)
        _ = try probe.receive([.ready])
        check(host.name == nil && !desktop.stopped, "Swift status probe creates no desktop")
        let session = try request(.connect)
        _ = try session.receive([.accepted])
        _ = try session.receive([.audio])
        _ = try session.receive([.picture])
        try session.send(.ack)
        try session.send(.input, Data(contentsOf: URL(fileURLWithPath: "Tests/events.json")))
        let busy = try request(.connect)
        _ = try busy.receive([.busy])
        check(host.name == "편집실", "Swift blocks a second viewer and names the first")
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
    }
}
