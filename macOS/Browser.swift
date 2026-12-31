import CryptoKit
import Foundation

/// HTTP and WebSocket handshake for this app's private Tailscale socket only.
/// A GET of the page never starts a desktop, even when a link is previewed.
struct BrowserRequest {
    let authority: String
    let key: String?
    let redirect: Bool
    let manual: Bool
    let secure: Bool
    let source: String?
    static let terminator = Data([13,10,13,10])

    static func authority(_ address: String) -> String {
        let host = address.contains(":") ? "[\(address)]" : address
        return "\(host):\(Wire.port)"
    }
    static func link(_ address: String) -> String { "http://\(authority(address))/" }

    init(_ data: Data, authority: String, dns: String?, prefix: String? = nil) throws {
        let bytes = Array(authority.utf8), name = Array((dns ?? "").utf8)
        var peer = [UInt8](repeating:0,count:46)
        let value:UInt32 = data.withUnsafeBytes { raw in
            let p=raw.bindMemory(to:UInt8.self).baseAddress
            if let prefix {
                let token=Array(prefix.utf8)
                guard token.count==32 else {return 0}
                return rr_web_serve(p,UInt32(raw.count),name,UInt32(name.count),token,&peer)
            }
            return rr_web_request(p,UInt32(raw.count),bytes,UInt32(bytes.count),name,UInt32(name.count))
        }
        secure=prefix != nil
        if secure {
            let ip=String(decoding:peer.prefix(while:{$0 != 0}),as:UTF8.self)
            guard value != 2, value != 4, Network.address(ip)==ip, authority==dns else {throw WireFailure.protocolError}
            source=ip
        } else {source=nil}
        guard value > 0 else { throw WireFailure.protocolError }
        self.authority = authority
        redirect = value == 2 || value == 4
        manual = value == 3 || value == 4
        if value <= 4 { key = nil; return }
        let offset = Int(value) - 2
        guard offset >= 0, offset+24 <= data.count else { throw WireFailure.protocolError }
        key = String(decoding: data[offset..<offset+24], as: UTF8.self)
    }

    static func shortcut(_ data:Data, dns:String, addresses:[String]) throws -> Data {
        let name = Array(dns.utf8)
        guard Inventory.hostname(dns)==dns else {throw WireFailure.inaccessible}
        for address in addresses where Network.address(address)==address {
            let ip=Array((address.contains(":") ? "[\(address)]" : address).utf8)
            let result=data.withUnsafeBytes { raw in
                rr_web_shortcut(raw.bindMemory(to:UInt8.self).baseAddress,UInt32(raw.count),ip,UInt32(ip.count),name,UInt32(name.count))
            }
            if result==2 || result==4 {
                return location("https://\(dns)/" + (result == 4 ? "#confirm" : ""))
            }
        }
        throw WireFailure.protocolError
    }

    private static func location(_ destination:String)->Data {
        Data(("HTTP/1.1 302 Found\r\nLocation: \(destination)\r\nCache-Control: no-store\r\n"
              + "Referrer-Policy: no-referrer\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").utf8)
    }

    func response(name: String) throws -> Data {
        if let key {
            // RFC 6455 section 4.2.2. Authentication has already happened via Tailscale.
            let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
            let accept = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
            return Data(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Protocol: remote-rium.v1\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n").utf8)
        }
        if redirect {
            // Never interpolate a request header. The session still uses the bound IP and port.
            let destination = "http://\(authority)/" + (manual ? "#confirm" : "")
            return Self.location(destination)
        }
        #if RIUM_TESTWIRE
        let file = URL(fileURLWithPath: "Web/Mobile.html")
        #else
        guard let file = Bundle.main.url(forResource:"Mobile", withExtension:"html") else { throw WireFailure.inaccessible }
        #endif
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let label = name.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
        let display=try String(contentsOf:file.deletingLastPathComponent().appendingPathComponent("Display.js"),encoding:.utf8)
        let html = try String(contentsOf:file, encoding:.utf8)
            .replacingOccurrences(of:"/* ##RIUM_DISPLAY## */",with:display)
            .replacingOccurrences(of:"##ENTRY##",with:manual ? "manual" : "direct")
            .replacingOccurrences(of:"##NONCE##",with:nonce).replacingOccurrences(of:"##DEVICE##",with:label)
        let body = Data(html.utf8)
        let scheme = secure ? "wss" : "ws"
        let policy = "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; "
            + "connect-src \(scheme)://\(authority); img-src blob: data:; object-src 'none'; base-uri 'none'; "
            + "form-action 'none'; frame-ancestors 'none'"
        var result = Data(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\n"
            + "Connection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n"
            + "X-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nCross-Origin-Resource-Policy: same-origin\r\n"
            + "Permissions-Policy: microphone=(), camera=(), geolocation=()\r\nContent-Security-Policy: \(policy)\r\n\r\n").utf8)
        result.append(body)
        return result
    }
    static func header(_ kind: Packet, count: Int) -> Data {
        let length = count + 1
        var result = Data([0x82])
        if length < 126 { result.append(UInt8(length)) }
        else if length <= 65535 {
            result.append(126)
            withUnsafeBytes(of: UInt16(length).bigEndian) { result.append(contentsOf: $0) }
        } else {
            result.append(127)
            withUnsafeBytes(of: UInt64(length).bigEndian) { result.append(contentsOf: $0) }
        }
        result.append(kind.rawValue)
        return result
    }
}
