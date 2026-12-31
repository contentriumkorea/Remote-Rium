import Foundation

struct Machine: Identifiable, Equatable {
    let id: String, name: String, os: String
    let host: String?
    let online: Bool
    let local: Bool
    var ips: [String] = []
    var user: UInt64 = 0
    var inboundOnly = false, tagged = false
    var hiddenName = false
    var account: String { "\(id)@\(user)" }
    var addresses: [String] { ips.compactMap(Network.address) }
    var address: String? { addresses.first { !$0.contains(":") } ?? addresses.first }
    var accessible: Bool { online && user > 0 && address != nil }
    func matches(_ other: Machine) -> Bool {
        account == other.account && Set(addresses) == Set(other.addresses) && tagged == other.tagged
            && inboundOnly == other.inboundOnly && accessible && other.accessible
    }
    func route(to peer: Machine) -> (String, String)? { routes(to: peer).first }
    func routes(to peer: Machine) -> [(String, String)] {
        guard local, accessible, peer.canOpen, peer.id != id else { return [] }
        return [false, true].compactMap { ipv6 -> (String, String)? in
            guard let a = addresses.first(where: { $0.contains(":") == ipv6 }),
                let b = peer.addresses.first(where: { $0.contains(":") == ipv6 }), a != b
            else { return nil }
            return (a, b)
        }
    }
    var platform: String {
        switch os.lowercased() {
        case "macos", "darwin", "mac": return "macOS"
        case "windows": return "Windows"
        case "linux": return "Linux"
        case "ios": return "iOS"
        case "android": return "Android"
        case "tvos": return "tvOS"
        default: return os.isEmpty ? "기기" : os
        }
    }
    private var flags: UInt32 {
        Inventory.classify(
            os, local: local, sharee: false, online: online, expired: false, running: true,
            hasAddress: accessible)
    }
    var computer: Bool { flags & UInt32(RR_COMPUTER) != 0 }
    var canCheck: Bool { !inboundOnly && flags & UInt32(RR_PROBE) != 0 }
    var canOpen: Bool { !inboundOnly && flags & UInt32(RR_OPEN) != 0 }
}

struct Inventory {
    let running: Bool
    let state: String
    let dns: Bool
    let me: Machine?
    let peers: [Machine]
    var sharees: Int = 0
    var incoming: [Machine] = []
    var httpsName: String? = nil
    func candidate(_ address: String) -> Machine? {
        guard running, let me, me.accessible, !me.addresses.contains(address) else { return nil }
        let hits = incoming.filter { $0.accessible && $0.addresses.contains(address) }
        return hits.count == 1 ? hits.first : nil
    }
    // MagicDNS is a searchable label. Network destinations come only from TailscaleIPs.
    static func hostname(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count <= 254 else { return nil }
        let length = rr_hostname(raw, UInt32(raw.utf8.count))
        guard length > 0 else { return nil }
        let name = raw.prefix(Int(length)).lowercased()
        return name
    }
    static func classify(
        _ os: String, local: Bool, sharee: Bool, online: Bool, expired: Bool, running: Bool, hasAddress: Bool,
        alias: Bool = false, noSelf: Bool = false
    ) -> UInt32 {
        var flags: UInt32 = 0
        for (enabled, bit) in [
            (local, RR_LOCAL), (sharee, RR_SHAREE), (online, RR_CONNECTED), (expired, RR_EXPIRED),
            (running, RR_RUNNING), (hasAddress, RR_ADDRESS), (alias, RR_SELF_ALIAS), (noSelf, RR_NO_SELF),
        ] where enabled {
            flags |= UInt32(bit)
        }
        return rr_device(os, UInt32(os.utf8.count), flags)
    }
    static func clean(_ s: String?) -> String {
        let stripped = (s ?? "").unicodeScalars.filter {
            !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0)
        }
        return String(
            String(String.UnicodeScalarView(stripped)).trimmingCharacters(in: .whitespacesAndNewlines).prefix(
                96))
    }
    static func decode(_ data: Data) throws -> Inventory {
        typealias Obj = [String: Any]
        guard let j = try JSONSerialization.jsonObject(with: data) as? Obj,
            let state = j["BackendState"] as? String
        else { throw LookupError.invalid }
        let dns = ((j["CurrentTailnet"] as? Obj)?["MagicDNSEnabled"] as? Bool) == true
        let running = state == "Running"
        let rawSelf = j["Self"] as? Obj
        let users = j["User"] as? Obj ?? [:]
        func machine(_ p: Obj, local: Bool, selfNode: Machine? = nil) -> Machine? {
            guard let id = p["ID"] as? String, !id.isEmpty, id.utf8.count <= 256 else { return nil }
            let os = clean(p["OS"] as? String)
            let url = hostname(p["DNSName"] as? String)
            let ips = p["TailscaleIPs"] as? [String] ?? []
            let restricted = p["ShareeNode"] as? Bool == true
            let user = Network.number(p["UserID"])
            let alias = id == selfNode?.id || (url != nil && url == selfNode?.host)
            let f = classify(
                os, local: local, sharee: false,
                online: p["Online"] as? Bool == true,
                expired: p["Expired"] as? Bool == true, running: running,
                hasAddress: ips.contains { Network.address($0) != nil }, alias: alias,
                noSelf: selfNode == nil)
            guard f & UInt32(RR_SHOW) != 0 else { return nil }
            let host = clean(p["HostName"] as? String)
            let short = url?.components(separatedBy: ".").first ?? ""
            let placeholder = "device-of-shared-to-user"
            let realName = [host, short].first { !$0.isEmpty && $0.lowercased() != placeholder }
            let display: String
            if let realName {
                display = realName
            } else {
                let label = clean((users[String(user)] as? Obj)?["DisplayName"] as? String)
                let title = !label.isEmpty && !label.contains("@") ? label : (restricted ? "공유 기기" : "기기")
                let address = ips.compactMap(Network.address).first { !$0.contains(":") } ?? ips.compactMap(Network.address).first
                let suffix = address.map { ip in
                    ip.contains(":") ? String(ip.suffix(9)) : ip.split(separator: ".").suffix(2).joined(separator: ".")
                }
                display = title + " · " + (suffix ?? String(id.suffix(6)))
            }
            return Machine(
                id: id, name: display, os: os, host: url,
                online: f & UInt32(RR_ONLINE) != 0, local: local, ips: ips, user: user, inboundOnly: restricted,
                tagged: !((p["Tags"] as? [String]) ?? []).isEmpty, hiddenName: realName == nil)
        }
        let me = rawSelf.flatMap { machine($0, local: true) }
        var unique = Set<String>()
        let raw = ((j["Peer"] as? Obj) ?? [:]).values.compactMap { $0 as? Obj }
        let candidates = raw.compactMap { machine($0, local: false, selfNode: me) }
        let all = candidates.filter {
            return unique.insert($0.id).inserted && ($0.ips.isEmpty || Set($0.ips).isDisjoint(with: me?.ips ?? []))
        }.sorted {
            if $0.canOpen != $1.canOpen { return $0.canOpen }
            if $0.online != $1.online { return $0.online }
            if $0.computer != $1.computer { return $0.computer }
            let cmp = $0.name.localizedStandardCompare($1.name)
            return cmp == .orderedSame ? $0.id < $1.id : cmp == .orderedAscending
        }
        return Inventory(
            running: running, state: state, dns: dns, me: me, peers: all,
            sharees: raw.filter { $0["ShareeNode"] as? Bool == true }.count,
            incoming: all.filter { $0.address != nil && $0.user != 0 },
            httpsName: dns ? me?.host.flatMap { name in
                (j["CertDomains"] as? [String] ?? []).contains(where:{hostname($0)==name}) ? name : nil
            } : nil)
    }
}

enum LookupError: Error, LocalizedError {
    case missing, invalid, timeout, unavailable
    var errorDescription: String? {
        switch self {
        case .missing: return "Tailscale을 응용 프로그램 폴더에 설치해 주세요."
        case .invalid: return "Tailscale 상태를 해석하지 못했습니다. 앱 버전을 확인해 주세요."
        case .timeout: return "Tailscale 응답이 지연되고 있습니다. 잠시 후 다시 시도해 주세요."
        case .unavailable: return "Tailscale 앱이 실행 중인지 확인해 주세요."
        }
    }
}

enum Network {
    static let binaries = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/Applications/Tailscale.localized/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale",
    ]
    static func number(_ raw: Any?) -> UInt64 {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return 0 }
        return UInt64(n.stringValue) ?? 0
    }
    static func address(_ value: String) -> String? {
        guard value.utf8.count <= 45, !value.utf8.contains(0) else { return nil }
        let six = value.contains(":")
        let family = six ? AF_INET6 : AF_INET
        var bytes = [UInt8](repeating: 0, count: six ? 16 : 4)
        guard inet_pton(family, value, &bytes) == 1, rr_address(bytes, UInt32(bytes.count)) != 0 else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(family, bytes, &text, socklen_t(text.count)) != nil else { return nil }
        return String(cString: text)
    }
    static func inventory() throws -> Inventory {
        try Inventory.decode(cli(["status", "--json"]))
    }
    static func identity(_ machine: Machine, address ip: String, data: Data) -> Bool {
        guard machine.accessible, machine.addresses.contains(ip),
            let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let node = row["Node"] as? [String: Any],
            node["StableID"] as? String == machine.id,
            number(node["User"]) == machine.user,
            node["Expired"] as? Bool != true,
            let addresses = node["Addresses"] as? [String]
        else { return false }
        return addresses.contains { cidr in
            let parts = cidr.split(separator: "/", omittingEmptySubsequences: false)
            return parts.count == 2 && parts[1] == (ip.contains(":") ? "128" : "32")
                && address(String(parts[0])) == ip
        }
    }
    static func verify(_ device: Machine, _ ip: String) -> Bool {
        guard address(ip) == ip, let data = try? cli(["whois", "--json", ip]) else { return false }
        return identity(device, address: ip, data: data)
    }
    static func cli(_ args: [String]) throws -> Data {
        guard let exe = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw LookupError.missing
        }
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8",
            "TERM": "dumb", "TAILSCALE_BE_CLI": "1",
        ]
        do { try p.run() } catch { throw LookupError.unavailable }
        let deadline = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: deadline)
        defer { deadline.cancel() }
        var data = Data()
        while true {
            let chunk = try pipe.fileHandleForReading.read(upToCount: 65536) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
            if data.count > 32 * 1024 * 1024 {
                p.terminate()
                throw LookupError.invalid
            }
        }
        p.waitUntilExit()
        if p.terminationReason == .uncaughtSignal { throw LookupError.timeout }
        guard p.terminationStatus == 0 else { throw LookupError.unavailable }
        return data
    }

    enum Check: String {
        case ready = "연결 가능"
        case denied = "연결 확인"
        case busy = "사용 중"
        case notHost = "준비 필요"
        case unavailable = "응답 없음"
        var reason: String {
            switch self {
            case .ready: return "연결 준비가 됐습니다."
            case .denied: return "양쪽의 Tailscale 연결과 Remote Rium 버전을 확인하세요."
            case .busy: return "다른 연결이 진행 중입니다. 종료 후 다시 시도하세요."
            case .notHost: return "상대 컴퓨터에서 화면 및 입력 권한과 Remote Rium 버전을 확인하세요."
            case .unavailable:
                return "상대 컴퓨터에서 Remote Rium이 접속 대기 중인지 확인하세요. Tailscale과 방화벽에서 TCP 47831로 연결할 수 있어야 합니다."
            }
        }
    }
}

// Presentation only. Opening a session still requires a fresh inventory and identity check.
// Keep the scheduling timestamp even after a label expires so a slow first group
// cannot starve later devices when the next inventory refresh interrupts a scan.
struct PeerChecks {
    private var entries = [String: (result: Network.Check, at: TimeInterval)]()
    mutating func record(_ id: String, _ result: Network.Check, at: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        entries[id] = (result, at)
    }
    func status(_ id: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Network.Check? {
        guard let entry = entries[id], now >= entry.at, now - entry.at < 30 else { return nil }
        return entry.result
    }
    mutating func refresh(_ current: Inventory, previous: Inventory?) -> [Machine] {
        guard current.running, let me = current.me, me.accessible else { entries.removeAll(); return [] }
        let targets = current.peers.filter { me.route(to: $0) != nil }
        if let previous, previous.running, previous.me?.matches(me) == true {
            let prior = Dictionary(previous.peers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var retained = [String: (result: Network.Check, at: TimeInterval)]()
            for p in targets {
                if let before = prior[p.id], p.matches(before), p.platform == before.platform, before.canOpen,
                   let record = entries[p.id] { retained[p.id] = record }
            }
            entries = retained
        } else { entries.removeAll() }
        return targets.sorted { (entries[$0.id]?.at ?? -1) < (entries[$1.id]?.at ?? -1) }
    }
}

struct Access: Codable, Equatable {
    var owner = ""
    var paused = false
    var mobileHTTPS: Bool? = nil
    func enabled(_ me: Machine?) -> Bool {
        guard let me else { return false }
        return !paused && me.local && me.user != 0 && owner == me.account
    }
    // Display-only intent. Never use it to listen or to authorize a peer.
    func waitingForNetwork(_ me: Machine?) -> Bool {
        me == nil && !paused && !owner.isEmpty
    }
    func allows(_ me: Machine, _ peer: Machine, verified: Bool) -> Bool {
        guard me.accessible, peer.accessible, me.id != peer.id, !peer.local else { return false }
        let bits: UInt32 = (enabled(me) ? 1 : 0) | (verified ? 8 : 0)
        return rr_authorize(me.user, peer.user, bits) != 0
    }
}
