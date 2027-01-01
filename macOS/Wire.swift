import Darwin
import Foundation

enum WireFailure: Error { case transport, protocolError, inaccessible, timeout }
enum Packet: UInt8 {
    case probe = 1
    case connect, ready, denied, busy, unavailable, accepted, picture, input, ack, idle, close, audio
    var result: Network.Check {
        switch self {
        case .ready, .accepted: return .ready
        case .denied: return .denied
        case .busy: return .busy
        default: return .notHost
        }
    }
    func check(_ size: Int) throws {
        guard size >= 0, size <= Int(UInt32.max), rr_size_ok(UInt32(rawValue), UInt32(size)) == 1
        else { throw WireFailure.protocolError }
    }
}

// Numeric endpoints only. Bind both halves to the address and interface of tailscaled.
// A failed Tailscale route is never retried via DNS, a LAN interface, or a proxy.
private struct Endpoint {
    let ip: String
    let family: Int32
    let port: UInt16
    init(_ ip: String, _ port: UInt16) throws {
        #if RIUM_TESTWIRE
            guard Network.address(ip) == ip || ip == "127.0.0.1" || ip == "::1" else {
                throw WireFailure.inaccessible
            }
        #else
            guard Network.address(ip) == ip else { throw WireFailure.inaccessible }
        #endif
        self.ip = ip
        self.family = ip.contains(":") ? AF_INET6 : AF_INET
        self.port = port
    }
    func withAddress<T>(_ action: (UnsafePointer<sockaddr>, socklen_t) throws -> T) throws -> T {
        if family == AF_INET {
            var a = sockaddr_in()
            a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = port.bigEndian
            guard inet_pton(AF_INET, ip, &a.sin_addr) == 1 else { throw WireFailure.inaccessible }
            return try withUnsafePointer(to: &a) { p in
                try p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    try action($0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        var a = sockaddr_in6()
        a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        a.sin6_family = sa_family_t(AF_INET6)
        a.sin6_port = port.bigEndian
        guard inet_pton(AF_INET6, ip, &a.sin6_addr) == 1 else { throw WireFailure.inaccessible }
        return try withUnsafePointer(to: &a) { p in
            try p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                try action($0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
    }
    static func address(_ a: UnsafePointer<sockaddr>) -> String? {
        var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(a, socklen_t(a.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0
        else { return nil }
        return String(cString: buf)
    }
    func interface() throws -> UInt32 {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { throw WireFailure.inaccessible }
        defer { freeifaddrs(head) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = item.pointee
            guard let addr = i.ifa_addr, addr.pointee.sa_family == family,
                i.ifa_flags & UInt32(IFF_UP) != 0, Self.address(addr) == ip
            else { continue }
            let name = String(cString: i.ifa_name)
            #if RIUM_TESTWIRE
                if name == "lo0" { return if_nametoindex(i.ifa_name) }
            #endif
            guard name.hasPrefix("utun") || name.hasPrefix("tun") else { continue }
            let index = if_nametoindex(i.ifa_name)
            if index != 0 { return index }
        }
        throw WireFailure.inaccessible
    }
}

final class Wire {
    static let port: UInt16 = 47831
    private let fd: Int32
    private let life = NSLock()
    private let output = NSLock()
    private var stopped = false
    var live: Bool { life.withLock { !stopped } }
    private init(_ descriptor: Int32) throws {
        guard descriptor >= 0 else { throw WireFailure.transport }
        fd = descriptor
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        do {
            try option(SOL_SOCKET, SO_NOSIGPIPE, 1)
            try option(IPPROTO_TCP, TCP_NODELAY, 1)
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw WireFailure.transport }
        } catch {
            stop()
            throw error
        }
    }
    deinit { Darwin.close(fd) }
    func stop() {
        life.withLock {
            if !stopped {
                stopped = true
                Darwin.shutdown(fd, SHUT_RDWR)
            }
        }
    }
    private func option(_ level: Int32, _ name: Int32, _ value: UInt32) throws {
        var v = value
        guard setsockopt(fd, level, name, &v, socklen_t(MemoryLayout.size(ofValue: v))) == 0 else {
            throw WireFailure.transport
        }
    }
    private static func bound(_ local: Endpoint) throws -> Wire {
        let index = try local.interface()
        let wire = try Wire(socket(local.family, SOCK_STREAM, 0))
        if local.family == AF_INET6 {
            try wire.option(IPPROTO_IPV6, IPV6_V6ONLY, 1)
            try wire.option(IPPROTO_IPV6, IPV6_BOUND_IF, index)
        } else {
            try wire.option(IPPROTO_IP, IP_BOUND_IF, index)
        }
        if local.port != 0 { try wire.option(SOL_SOCKET, SO_REUSEADDR, 1) }
        guard try local.withAddress({ Darwin.bind(wire.fd, $0, $1) }) == 0 else { throw WireFailure.inaccessible }
        return wire
    }
    // The diagnostic binds a temporary client socket and never calls listen or connect.
    static func canBind(_ ip: String) -> Bool {
        guard let endpoint = try? Endpoint(ip, 0), let w = try? bound(endpoint) else { return false }
        w.stop()
        return true
    }
    static func listen(on ip: String, port: UInt16 = Wire.port) throws -> Wire {
        let w = try bound(Endpoint(ip, port))
        guard Darwin.listen(w.fd, 8) == 0 else { throw WireFailure.transport }
        return w
    }
    // A distinct loopback-only listener for a foreground Tailscale Serve process.
    // Connections accepted here may never enter the native desktop handshake.
    static func proxyListener() throws -> Wire {
        let w=try Wire(socket(AF_INET,SOCK_STREAM,0))
        var address=sockaddr_in()
        address.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family=sa_family_t(AF_INET)
        address.sin_addr.s_addr=INADDR_LOOPBACK.bigEndian
        let result=withUnsafePointer(to:&address) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
                Darwin.bind(w.fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result==0, Darwin.listen(w.fd,8)==0 else {throw WireFailure.inaccessible}
        return w
    }
    var ephemeralPort: UInt16 {
            var info = sockaddr_in()
            var size = socklen_t(MemoryLayout.size(ofValue: info))
            let result = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &size) }
            }
            precondition(result == 0)
            return UInt16(bigEndian: info.sin_port)
        }
    func accept() throws -> (Wire, String) {
        try wait(Int16(POLLIN), until: Self.now + 0.6)
        var addr = sockaddr_storage()
        var n = socklen_t(MemoryLayout.size(ofValue: addr))
        return try withUnsafeMutablePointer(to: &addr) { a in
            try a.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
                let w = try Wire(Darwin.accept(fd, p, &n))
                guard let ip = Endpoint.address(p) else { throw WireFailure.inaccessible }
                return (w, ip)
            }
        }
    }
    static func connect(from source: String, to dest: String, port: UInt16 = Wire.port, timeout: Double = 4) throws
        -> Wire
    {
        let remote = try Endpoint(dest, port)
        let wire = try bound(Endpoint(source, 0))
        let rc = try remote.withAddress { Darwin.connect(wire.fd, $0, $1) }
        if rc != 0 {
            guard errno == EINPROGRESS else { throw WireFailure.transport }
            try wire.wait(Int16(POLLOUT), until: Self.now + timeout)
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout.size(ofValue: err))
            guard getsockopt(wire.fd, SOL_SOCKET, SO_ERROR, &err, &len) == 0, err == 0 else {
                throw WireFailure.transport
            }
        }
        return wire
    }
    static var now: Double { ProcessInfo.processInfo.systemUptime }
    private func wait(_ event: Int16, until deadline: Double) throws {
        while live {
            let left = deadline - Self.now
            if left <= 0 { throw WireFailure.timeout }
            var p = pollfd(fd: fd, events: event, revents: 0)
            let n = poll(&p, 1, max(1, min(500, Int32(left * 1000))))
            if n == 0 || (n < 0 && errno == EINTR) { continue }
            guard n > 0, p.revents & event != 0, live else { throw WireFailure.transport }
            return
        }
        throw WireFailure.transport
    }
    private func read(_ size: Int, until deadline: Double) throws -> Data {
        var data = Data(count: size)
        if size == 0 { return data }
        try data.withUnsafeMutableBytes { buf in
            var offset = 0
            while offset < size {
                try wait(Int16(POLLIN), until: deadline)
                let n = recv(fd, buf.baseAddress!.advanced(by: offset), size - offset, 0)
                if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                guard n > 0 else { throw WireFailure.transport }
                offset += n
            }
        }
        return data
    }
    // The first eight bytes distinguish a native RR handshake from a browser GET.
    // Browser requests are processed only after this peer passes HostService checks.
    private var browser: BrowserRequest?
    var browserRequest: Bool { browser != nil }
    private var upgraded = false

    var browserRedirect: Bool { browser?.redirect == true }

    private func readHead(_ first:Data,until deadline:Double) throws -> Data {
        var head=first
        guard head.starts(with:[71,69,84,32]) else {throw WireFailure.protocolError}
        while !head.suffix(4).elementsEqual(BrowserRequest.terminator) {
            guard head.count < 8192 else { throw WireFailure.protocolError }
            try wait(Int16(POLLIN), until: deadline)
            var bytes = [UInt8](repeating: 0, count: min(2048,8192-head.count))
            let n = recv(fd, &bytes, bytes.count, 0)
            if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            guard n > 0 else { throw WireFailure.transport }
            head.append(contentsOf:bytes.prefix(n))
        }
        return head
    }
    func serveOpening(dns:String,prefix:String?,addresses:[String]) throws -> String? {
        let deadline = Self.now + 3
        let data=try readHead(read(8,until:deadline),until:deadline)
        guard let prefix else {
            try write([BrowserRequest.shortcut(data,dns:dns,addresses:addresses)])
            return nil
        }
        let request=try BrowserRequest(data,authority:dns,dns:dns,prefix:prefix)
        browser=request
        return request.source
    }
    func opening(local: String, target: String, dns: String?) throws -> Packet {
        let deadline = Self.now + 3
        let head = try read(8, until: deadline)
        if head.starts(with: [71,69,84,32]) {
            let requestData = try readHead(head,until:deadline)
            #if RIUM_TESTWIRE
            let endpoint = "127.0.0.1:\(ephemeralPort)"
            #else
            let endpoint = BrowserRequest.authority(local)
            #endif
            let request = try BrowserRequest(requestData, authority:endpoint, dns:dns)
            browser = request
            return request.key == nil ? .probe : .connect
        }
        let (kind,body) = try native(head, allowed:[.probe,.connect], until:deadline)
        guard body == Data(target.utf8) else { throw WireFailure.protocolError }
        return kind
    }
    func respondToBrowser(name: String) throws -> Bool {
        guard let browser else { return true }
        try write([browser.response(name:name)])
        upgraded = browser.key != nil
        return upgraded
    }
    private func webMessage(_ allowed: Set<Packet>, until deadline: Double) throws -> (Packet, Data) {
        for _ in 0..<16 {
            let head = try read(2, until: deadline)
            var count = Int(head[1] & 127)
            if count == 126 { count = try read(2, until: deadline).reduce(0) { ($0 << 8) | Int($1) } }
            let type = rr_web_frame(UInt32(head[0]), UInt32(head[1]), UInt32(count))
            guard type != 0 else { throw WireFailure.protocolError }
            let mask = Array(try read(4, until: deadline))
            var body = try read(count, until: deadline)
            body.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                for i in bytes.indices { bytes[i] ^= mask[i & 3] }
            }
            switch type {
            case 8: try? write([Data([0x88,0])]); return (.close,Data())
            case 9: try write([Data([0x8a,UInt8(count)]),body]); continue
            case 10: continue
            default:
                guard let raw = body.first, let kind = Packet(rawValue:raw),
                      allowed.contains(kind), kind == .input || kind == .ack || kind == .close
                else { throw WireFailure.protocolError }
                try kind.check(count-1)
                return (kind, Data(body.dropFirst()))
            }
        }
        throw WireFailure.protocolError
    }
    func receive(_ allowed: Set<Packet>, timeout: Double = 6) throws -> (Packet, Data) {
        let deadline = Self.now + timeout
        if upgraded { return try webMessage(allowed, until:deadline) }
        return try native(read(8, until:deadline), allowed:allowed, until:deadline)
    }
    private func native(_ a: Data, allowed: Set<Packet>, until deadline: Double) throws -> (Packet, Data) {
        guard a[0] == 82, a[1] == 82, a[2] == 2, let kind = Packet(rawValue: a[3]), allowed.contains(kind) else {
            throw WireFailure.protocolError
        }
        let length = a.suffix(4).reduce(0) { ($0 << 8) | Int($1) }
        try kind.check(length)
        let data = try read(length, until: deadline)
        if kind == .picture {
            let ok = data.withUnsafeBytes { rr_picture($0.bindMemory(to: UInt8.self).baseAddress, UInt32(length)) }
            guard ok == 1 else { throw WireFailure.protocolError }
        }
        return (kind, data)
    }
    func send(_ kind: Packet, _ body: Data = Data()) throws {
        try kind.check(body.count)
        if upgraded {
            try write([BrowserRequest.header(kind,count:body.count),body])
            return
        }
        var len = UInt32(body.count).bigEndian
        var header = Data([82, 82, 2, kind.rawValue])
        withUnsafeBytes(of: &len) { header.append(contentsOf: $0) }
        try write([header,body])
    }
    private func write(_ segments: [Data]) throws {
        try output.withLock {
            let deadline = Self.now + 5
            for data in segments where !data.isEmpty {
                try data.withUnsafeBytes { buf in
                    var offset = 0
                    while offset < data.count {
                        try wait(Int16(POLLOUT), until: deadline)
                        let n = Darwin.send(fd, buf.baseAddress!.advanced(by: offset), data.count - offset, 0)
                        if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                        guard n > 0 else { throw WireFailure.transport }
                        offset += n
                    }
                }
            }
        }
    }
    static func dial(_ me: Machine, _ peer: Machine, probe: Bool) throws -> (Network.Check, Wire?) {
        // Only retry a transport failure. Never retry an identity or admission refusal.
        var connected: Wire?
        for (local, remote) in me.routes(to: peer) {
            if !probe && !Network.verify(peer, remote) { return (.denied, nil) }
            if let w = try? connect(from: local, to: remote, timeout: probe ? 1.8 : 3.5) {
                connected = w
                break
            }
        }
        guard let wire = connected else { throw WireFailure.transport }
        try wire.send(probe ? .probe : .connect, Data(peer.id.utf8))
        let (kind, _) = try wire.receive(
            probe ? [.ready, .denied, .busy, .unavailable] : [.accepted, .denied, .busy, .unavailable],
            timeout: probe ? 3 : 14)
        if kind == .accepted {
            try wire.send(.input,VideoChannel.request)
            try wire.send(.input,VideoChannel.clipRequest)
        }
        return (kind.result, kind == .accepted ? wire : nil)
    }
    static func probe(_ me: Machine, _ peer: Machine) async -> Network.Check {
        await Task.detached { (try? dial(me, peer, probe: true).0) ?? .unavailable }.value
    }
}
