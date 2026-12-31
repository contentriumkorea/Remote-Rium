import CryptoKit
import Foundation

/// HTTP and WebSocket handshake for this app's private Tailscale socket only.
/// A GET of the page never starts a desktop, even when a link is previewed.
struct BrowserRequest {
    let authority: String
    let key: String?
    static let terminator = Data([13,10,13,10])

    static func authority(_ address: String) -> String {
        let host = address.contains(":") ? "[\(address)]" : address
        return "\(host):\(Wire.port)"
    }
    static func link(_ address: String) -> String { "http://\(authority(address))/" }

    init(_ data: Data, authority: String) throws {
        let bytes = Array(authority.utf8)
        let value = data.withUnsafeBytes { raw in
            rr_web_request(raw.bindMemory(to: UInt8.self).baseAddress, UInt32(raw.count), bytes, UInt32(bytes.count))
        }
        guard value > 0 else { throw WireFailure.protocolError }
        self.authority = authority
        if value == 1 { key = nil; return }
        let offset = Int(value) - 2
        guard offset >= 0, offset+24 <= data.count else { throw WireFailure.protocolError }
        key = String(decoding: data[offset..<offset+24], as: UTF8.self)
    }

    func response(name: String) throws -> Data {
        if let key {
            // RFC 6455 section 4.2.2. Authentication has already happened via Tailscale.
            let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
            let accept = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
            return Data(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                + "Sec-WebSocket-Protocol: remote-rium.v1\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n").utf8)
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
            .replacingOccurrences(of:"##NONCE##",with:nonce).replacingOccurrences(of:"##DEVICE##",with:label)
        let body = Data(html.utf8)
        let policy = "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; "
            + "connect-src ws://\(authority); img-src blob: data:; object-src 'none'; base-uri 'none'; "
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
