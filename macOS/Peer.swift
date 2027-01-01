import Foundation

// No input is executed before an authorized, visible sharing session begins.
// Both local and remote input state use the same Rust key and button ledger.
final class InputReceiver {
    private var input = InputState()
    private let emit: (Frame) -> Void
    private let browser: Bool
    init(_ emit: @escaping (Frame) -> Void, browser: Bool = false) {
        self.emit = emit
        self.browser = browser
    }
    private static let browserKeys: Set<String> = [
        "Backspace","Enter","Tab","Escape","Delete","ArrowLeft","ArrowUp","ArrowRight","ArrowDown","Home","End","PageUp","PageDown"
    ]
    var active: Bool { input.active }
    func reset() {
        for f in input.end() { emit(f) }
    }
    func accept(_ data: Data) throws {
        guard let frames = try JSONSerialization.jsonObject(with: data) as? [Frame],
            (1...512).contains(frames.count)
        else { throw WireFailure.protocolError }
        for f in frames {
            guard let kind = f["kind"] as? String else { throw WireFailure.protocolError }
            if kind == "end" {
                reset()
                continue
            }
            if kind == "begin" {
                reset()
                input.begin(capsLock: f["caps"] as? Bool == true)
                continue
            }
            if !input.active && (kind == "keyup" || kind == "mouseup") { continue }
            guard input.active else { throw WireFailure.protocolError }
            func number(_ k: String, _ range: ClosedRange<Double>) throws -> Double {
                guard let n = f[k] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
                    range.contains(n.doubleValue)
                else { throw WireFailure.protocolError }
                return n.doubleValue
            }
            if kind == "text" {
                guard browser, frames.count == 1, let value = f["text"] as? String,
                      (1...128).contains(value.utf16.count),
                      value.unicodeScalars.allSatisfy({ $0.value >= 32 && !(127...159).contains($0.value) })
                else { throw WireFailure.protocolError }
                emit(["kind":"text","text":value])
                continue
            }
            if kind == "keydown" || kind == "keyup" {
                guard let code = f["code"] as? String, Physical.ids[code] != nil,
                      !browser || Self.browserKeys.contains(code) else {
                    throw WireFailure.protocolError
                }
                if code == "Lang1", f["korean"] as? Bool == true, input.mods & 15 == 0 {
                    if kind == "keydown", f["repeat"] as? Bool != true { emit(["kind": "language"]) }
                    continue
                }
                if Physical.browserKeys[code] != nil {
                    // Consume a chord without converting it into an unrelated shortcut.
                    // Keep the edge in the ledger so an auto-repeat cannot turn a
                    // blocked press into a new action after the other key goes up.
                    let alone = input.keys.isEmpty && input.buttons.isEmpty
                    let edges = input.key(code, down: kind == "keydown", repeated: f["repeat"] as? Bool == true)
                    if alone && kind == "keydown" { edges.forEach(emit) }
                    continue
                }
                if code == "CapsLock" {
                    input.receiveLock(down: kind == "keydown", repeated: f["repeat"] as? Bool == true).forEach(emit)
                } else {
                    // Carbon calls key 0x72 Help and key 0x47 KeypadClear. A PC can
                    // report each under two names. Keep both owners until the last release.
                    let key = code == "Help" ? "Insert" : code == "NumpadClear" ? "NumLock" : code
                    for edge in input.key(key, down: kind == "keydown", repeated: f["repeat"] as? Bool == true,
                                          source: key == code ? 0 : 1) {
                        emit(edge)
                    }
                }
                continue
            }
            let moved = input.move(try number("x", 0...1), try number("y", 0...1))
            switch kind {
            case "mousemove": moved.forEach(emit)
            case "mousedown", "mouseup":
                let b = try number("button", 0...4)
                guard b.rounded() == b else { throw WireFailure.protocolError }
                input.button(Int(b), down: kind == "mousedown", clicks: min(8, max(1, f["clicks"] as? Int ?? 1)))
                    .forEach(emit)
            case "wheel":
                var event = input.point("wheel")
                event["dx"] = try number("dx", -16384...16384)
                event["dy"] = try number("dy", -16384...16384)
                event["pinch"] = f["pinch"] as? Bool == true
                event["lines"] = f["lines"] as? Bool == true
                emit(event)
            case "gesturechange":
                var event = input.point("gesturechange")
                event["amount"] = try number("amount", -10...10)
                emit(event)
            case "gesturestart", "gestureend": emit(input.point(kind))
            default: throw WireFailure.protocolError
            }
        }
    }
}

// Sent only after admission and before any real input. Legacy receivers
// see the existing idle "end" message, which has no effect on a new session.
final class VideoChannel {
    static let request = Data(#"[{"kind":"end","video":"detail1"}]"#.utf8)
    private let lock = NSLock()
    // A second idle "end" arrives immediately after detail1, before
    // a viewer can send real keys. Older receivers just reset an empty ledger.
    static let clipRequest = Data(#"[{"kind":"end","video":"clip1"}]"#.utf8)
    private var canClip = false
    var clips: Bool { lock.withLock { canClip } }
    private var requested = false
    var detail: Bool { lock.withLock { requested } }
    func enable() { lock.withLock { requested = true } }
    // Negotiate only fixed display options. There is one upgrade and at most one
    // fallback, independent of the input ledger and the command-mode shortcut.
    private var selected: UInt32 = 0
    private var directTouch = false
    var showCursor: Bool { lock.withLock { !requested || directTouch } }
    private static let options: [String:Data] = [
        "local":Data(#"[{"kind":"video","mode":"local"}]"#.utf8),
        "direct":Data(#"[{"kind":"video","mode":"direct"}]"#.utf8),
        "avc":Data(#"[{"kind":"video","mode":"avc"}]"#.utf8),
        "both":Data(#"[{"kind":"video","mode":"both"}]"#.utf8),
        "image":Data(#"[{"kind":"video","mode":"image"}]"#.utf8)
    ]
    static func option(_ mode:String) -> Data? { options[mode] }
    var codec: UInt32 { lock.withLock { selected } }
    func negotiate(_ data: Data) -> Bool {
        guard data.count < 64 else { return false }
        return lock.withLock {
            guard requested else { return false }
            if data == Self.clipRequest && selected==0 && !canClip { canClip=true;return true }
            if data == Self.options["local"] { directTouch=false;return true }
            if data == Self.options["direct"] { directTouch=true;return true }
            if selected == 0 {
                if data == Self.options["both"] { selected=4;return true }
                if data == Self.options["avc"] { selected=3;return true }
            } else if selected >= 3 && data == Self.options["image"] {
                selected=1;return true
            }
            return false
        }
    }
    // Only accessed by the capture/sender thread.
    var delay: UInt32 = 0
    static func milliseconds(_ seconds:Double) -> UInt32 {
        UInt32(clamping:Int(max(0,seconds)*1000))
    }
}

protocol SharedDesktop: AnyObject {
    var video: VideoChannel? { get }
    func start() throws
    func audio() -> Data?
    func latest() throws -> Data?
    func perform(_ event: Frame)
    func stop()
}

extension SharedDesktop {
    var video: VideoChannel? { nil }
    func audio() -> Data? { nil }
}

private final class Credits {
    private var pending = 0
    private var cancelled = false
    private let lock = NSCondition()
    func take() throws {
        lock.lock()
        defer { lock.unlock() }
        let deadline = Date().addingTimeInterval(5)
        while !cancelled && pending >= 2 {
            guard lock.wait(until: deadline) else { throw WireFailure.timeout }
        }
        if cancelled { throw WireFailure.transport }
        pending += 1
    }
    func acknowledge() throws {
        try lock.withLock {
            guard pending > 0 else { throw WireFailure.protocolError }
            pending -= 1
            lock.signal()
        }
    }
    func cancel() {
        lock.withLock {
            cancelled = true
            lock.broadcast()
        }
    }
}

// One reader owns the input state. Only the latest picture is encoded for a slow viewer.
enum Exchange {
    static func serve(_ wire: Wire, _ desktop: SharedDesktop) throws {
        defer {
            wire.stop()
            desktop.stop()
        }
        let receiver = InputReceiver(desktop.perform, browser:wire.browserRequest)
        do { try desktop.start() } catch {
            try? wire.send(.unavailable)
            throw error
        }
        guard wire.live else { return }
        try wire.send(.accepted)
        let video = desktop.video
        let credits = Credits()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            defer {
                wire.stop()
                drained.signal()
            }
            do {
                var last = Wire.now
                var lastPicture: Double?
                // Leave a short window for the viewer's capability message.
                // Avoid sending two large first pictures across a slow link.
                while let video, !video.detail, wire.live, Wire.now-last<0.065 {
                    Thread.sleep(forTimeInterval:0.003)
                }
                var sendTime=0.0
                while wire.live {
                    let start=Wire.now
                    try credits.take()
                    video?.delay=VideoChannel.milliseconds(sendTime + Wire.now-start)
                    while wire.live {
                        if let sound = desktop.audio() { try wire.send(.audio, sound) }
                        let frame = try autoreleasepool { try desktop.latest() }
                        if let frame {
                            let sentAt=Wire.now
                            try wire.send(.picture, frame)
                            last = Wire.now
                            sendTime=last-sentAt
                            lastPicture = last
                            break
                        }
                        if Wire.now - last >= 0.8 {
                            if lastPicture == nil && Wire.now - last >= 6 { return }
                            if lastPicture != nil {
                                sendTime=0
                                try wire.send(.idle)
                                last = Wire.now
                                break
                            }
                        }
                        Thread.sleep(forTimeInterval: 0.008)
                    }
                }
            } catch { return }
        }
        defer {
            wire.stop()
            receiver.reset()
            credits.cancel()
            _ = drained.wait(timeout: .now() + 0.6)
        }
        var lastAck = Wire.now
        var firstInput=true
        while wire.live {
            let (kind, data) = try wire.receive([.ack, .input, .close], timeout: 6)
            if !wire.live || kind == .close { break }
            if kind == .ack {
                try credits.acknowledge()
                lastAck = Wire.now
            } else {
                guard Wire.now - lastAck < 4 else { throw WireFailure.timeout }
                if firstInput && data == VideoChannel.request { video?.enable() }
                else if video?.negotiate(data) != true { try receiver.accept(data) }
                firstInput=false
            }
        }
    }
}

#if RIUM_TESTWIRE
    private typealias HostEnvironment = FixtureEnvironment
#else
    private enum HostEnvironment {
        static func listener(_ ip: String) throws -> Wire { try Wire.listen(on: ip) }
        static func source(_ ip: String) -> String { ip }
        static func fresh() throws -> Inventory { try Network.inventory() }
        static func verified(_ peer: Machine, _ source: String) -> Bool { Network.verify(peer, source) }
    }
#endif

final class HostService {
    private let lock = NSLock()
    private let gate = DispatchSemaphore(value: 6)
    private let sessions = DispatchGroup()
    private var listeners = [String: Wire]()
    private var mobile: MobileServe?
    var webStatus:String {lock.withLock {mobile?.status ?? "off"}}
    func webLink(_ me:Machine?)->String? {
        lock.withLock {
            guard let mobile, mobile.ready, me?.host==mobile.name else {return nil}
            return "https://"+mobile.name+"/"
        }
    }
    private func matches(_ listener:Wire?,_ local:String,_ route:MobileServe?)->Bool {
        if let route {return mobile === route && route.ready && !listeners.isEmpty}
        guard let listener else {return false}
        return listeners[local] === listener
    }
    private var control: Wire?
    private var user: Machine?
    private var address = ""
    private var current: Inventory?
    private var grants = Access()
    private var available = false
    private let create: () -> SharedDesktop
    var changed: (() -> Void)?
    init(create: @escaping () -> SharedDesktop) { self.create = create }
    var name: String? { lock.withLock { user?.name } }
    var running: Bool { lock.withLock { !listeners.isEmpty } }
    func mobileAddress(_ me: Machine?) -> String? {
        guard let me else { return nil }
        return lock.withLock {
            let bound = me.addresses.filter { listeners[$0]?.live == true }
            return bound.first(where: { !$0.contains(":") }) ?? bound.first ?? me.address
        }
    }
    func stopAndDrain() {
        stop()
        _ = sessions.wait(timeout: .now() + 1.2)
    }
    func stop() { reconcile(nil, access: Access(), allowed: false) }
    func reconcile(_ inventory: Inventory?, access: Access, allowed: Bool) {
        lock.withLock {
            let me = inventory?.me
            let active = allowed && inventory?.running == true && me?.accessible == true && access.enabled(me)
            let keep = active && me.map({ current?.me?.matches($0) == true }) == true
            if !keep || access.mobileHTTPS != true || inventory?.httpsName != mobile?.name || mobile?.retry == true {
                mobile?.stop()
                mobile=nil
            }
            if !keep {
                for l in listeners.values { l.stop() }
                listeners.removeAll()
                control?.stop()
            } else if let user, let me {
                if inventory?.candidate(address).map({ user.matches($0) && access.allows(me, $0, verified: true) })
                    != true
                {
                    control?.stop()
                }
            }
            current = inventory
            grants = access
            available = active
            guard active, let me else { return }
            for ip in me.addresses where listeners[ip] == nil {
                guard let l = try? HostEnvironment.listener(ip) else { continue }
                listeners[ip] = l
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    while l.live {
                        do {
                            let (peer, remote) = try l.accept()
                            guard let self, l.live else {
                                peer.stop()
                                return
                            }
                            guard self.gate.wait(timeout: .now()) == .success else {
                                peer.stop()
                                continue
                            }
                            DispatchQueue.global(qos: .userInitiated).async {
                                defer {
                                    peer.stop()
                                    self.gate.signal()
                                }
                                try? self.handle(
                                    peer, remote: HostEnvironment.source(remote), listener: l, local: ip)
                            }
                        } catch WireFailure.timeout { continue } catch { break }
                    }
                    self?.ended(l, ip)
                }
            }
            if mobile==nil, !listeners.isEmpty, access.mobileHTTPS==true, let dns=inventory?.httpsName {
                let service=MobileServe(dns,me.addresses)
                mobile=service
                service.start({[weak self] in self?.changed?()}) { [weak self] route,wire,ip in
                    try self?.handle(wire,remote:ip,listener:nil,local:"",route:route)
                }
            }
        }
    }
    private func ended(_ listener: Wire, _ ip: String) {
        lock.withLock {
            if listeners[ip] === listener { listeners[ip]=nil }
            if listeners.isEmpty {mobile?.stop();mobile=nil}
        }
        changed?()
    }
    private func handle(_ wire: Wire, remote: String, listener: Wire?, local: String, route:MobileServe?=nil) throws {
        guard Network.address(remote) == remote,
            let (me, peer, dns) = lock.withLock({ () -> (Machine, Machine, String?)? in
                guard matches(listener,local,route), available, let me = current?.me,
                    let p = current?.candidate(remote)
                else { return nil }
                return (me, p, current?.dns == true ? me.host : nil)
            })
        else { return }
        let kind:Packet = try route == nil ? wire.opening(local:local, target:me.id, dns:dns) : .probe
        guard peer.computer || wire.browserRequest else { return }
        let result: Packet = lock.withLock {
            guard matches(listener,local,route), available, grants.allows(me, peer, verified: true) else {
                return .denied
            }
            return control == nil ? .ready : .busy
        }
        if result == .denied || (!wire.browserRequest && (result != .ready || kind == .probe)) {
            if !wire.browserRequest { try wire.send(result) }
            return
        }
        // Recheck both the inventory and the actual source address at connection time.
        guard let live = try? HostEnvironment.fresh(), live.running, let selfNow = live.me, me.matches(selfNow),
            let peerNow = live.candidate(remote), peer.matches(peerNow),
            HostEnvironment.verified(peerNow, remote)
        else {
            if !wire.browserRequest { try wire.send(.denied) }
            return
        }
        if wire.browserRequest {
            if let route,live.httpsName != route.name {return}
            if wire.browserRedirect && (!live.dns || dns == nil || selfNow.host != dns) { return }
            let stillAllowed = lock.withLock {
                available && matches(listener,local,route) && grants.allows(me,peer,verified:true)
                    && current?.candidate(remote)?.matches(peer) == true
            }
            guard stillAllowed, try wire.respondToBrowser(name: selfNow.name) else { return }
        }
        let admission: Packet = lock.withLock {
            guard available, matches(listener,local,route), grants.allows(me, peer, verified: true),
                current?.candidate(remote)?.matches(peer) == true
            else { return .denied }
            guard control == nil else { return .busy }
            sessions.enter()
            control = wire
            user = peer
            address = remote
            return .accepted
        }
        guard admission == .accepted else {
            try wire.send(admission)
            return
        }
        changed?()
        defer {
            lock.withLock {
                control = nil
                user = nil
                address = ""
            }
            sessions.leave()
            changed?()
        }
        try Exchange.serve(wire, create())
    }
}

// The same foreground input ledger handles ordinary input and command mode.
final class ViewerLink {
    private let wire: Wire
    private let queue = DispatchQueue(label: "com.contentrium.remoterium.input", qos: .userInteractive)
    private let permits = DispatchSemaphore(value: 128)
    init(_ wire: Wire) { self.wire = wire }
    func stop() { wire.stop() }
    func send(_ data: Data) {
        guard wire.live, permits.wait(timeout: .now()) == .success else {
            stop()
            return
        }
        queue.async { [wire, permits] in
            defer { permits.signal() }
            do { try wire.send(.input, data) } catch { wire.stop() }
        }
    }
    func start(
        present: @escaping (Data, @escaping (Bool) -> Void) -> Void, audio: @escaping (Data) -> Void,
        disconnected: @escaping () -> Void
    ) {
        let audioSlots = DispatchSemaphore(value: 4)
        DispatchQueue.global(qos: .userInitiated).async { [wire] in
            defer {
                wire.stop()
                DispatchQueue.main.async { disconnected() }
            }
            do {
                while wire.live {
                    let (kind, data) = try wire.receive([.picture, .idle, .close, .audio], timeout: 9)
                    if kind == .close { return }
                    if kind == .audio {
                        if audioSlots.wait(timeout: .now()) == .success {
                            DispatchQueue.main.async {
                                defer { audioSlots.signal() }
                                if wire.live { audio(data) }
                            }
                        }
                        continue
                    }
                    if kind == .picture {
                        let decoded = DispatchSemaphore(value: 0)
                        DispatchQueue.main.async {
                            guard wire.live else {
                                decoded.signal()
                                return
                            }
                            present(data) { ok in
                                if !ok { wire.stop() }
                                decoded.signal()
                            }
                        }
                        guard decoded.wait(timeout: .now() + 5) == .success else { return }
                    }
                    try wire.send(.ack)
                }
            } catch { return }
        }
    }
}
