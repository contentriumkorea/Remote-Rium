import Foundation
import CryptoKit

@main
struct UpdateChecks {
    static func reject(_ name:String,_ body:()throws->Void) {
        do { try body(); fatalError("accepted " + name) }
        catch { print("PASS Mac rejected " + name) }
    }
    static func main() throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
        let key = P256.Signing.PrivateKey()
        let der = key.publicKey.derRepresentation
        let mac = Data("example zip bytes".utf8)
        let win = Data("example signed exe bytes".utf8)
        func item(_ d:Data) -> String {
            "\(d.count)\n" + SHA256.hash(data:d).map { String(format:"%02x",$0) }.joined()
        }
        let payload = "RemoteRium-stable-1\n\(MacRelease.channel[0])\n1.2.10\n\(item(mac))\n\(item(win))\n"
        func manifest(_ text:String,edited:Bool=false) throws -> Data {
            let data = Data(text.utf8)
            let signature = try key.signature(for:data)
            let input = edited ? Data((text+"1").utf8) : data
            return try JSONSerialization.data(withJSONObject:["payload":input.base64EncodedString(),
                "signature":signature.derRepresentation.base64EncodedString()])
        }
        let feed = try manifest(payload)
        try der.write(to:out.appendingPathComponent("test.der"))
        try feed.write(to:out.appendingPathComponent("signed.json"))
        try win.write(to:out.appendingPathComponent("sample.exe"))
        try manifest(payload,edited:true).write(to:out.appendingPathComponent("edited.json"))
        let wrong = try manifest(payload.replacingOccurrences(of:MacRelease.channel[0],with:"example/other"))
        try wrong.write(to:out.appendingPathComponent("wrong.json"))
        let release = try MacRelease.verify(feed,current:"1.2.9",der:der)!
        precondition(release.version=="1.2.10" && release.bytes==mac.count)
        try release.authenticate(mac)
        let same = try MacRelease.verify(feed,current:"1.2.10",der:der)
        precondition(same == nil)
        print("PASS Mac accepts a newer signed release only and validates its exact bytes")
        reject("a foreign signing key") { _ = try MacRelease.verify(feed,current:"1.2.9") }
        reject("a signed wrong project") { _ = try MacRelease.verify(wrong,current:"1.0.0",der:der) }
        reject("a modified signature payload") { _ = try MacRelease.verify(manifest(payload,edited:true),current:"1.2.9",der:der) }
        reject("a rollback") { _ = try MacRelease.verify(feed,current:"2.0.0",der:der) }
        reject("an oversized response") { _ = try MacRelease.verify(feed + Data(repeating:32,count:4097),current:"1.0.0",der:der) }
        reject("truncated ZIP") { try release.authenticate(mac.dropLast()) }
        reject("same-size changed ZIP") { try release.authenticate(Data(repeating:1,count:mac.count)) }
        for uri in [release.asset,MacRelease.latest,"https://release-assets.githubusercontent.com/file",
                    "https://objects.githubusercontent.com/download"] {
            precondition(ReleaseTransport.trusted(URL(string:uri)))
        }
        for uri in ["http://github.com/test","https://github.com:444/path","https://github.com/user/other/releases/x",
                    "https://release-assets.githubusercontent.com.example.com/asset","https://user@objects.githubusercontent.com/file",
                    "file:///tmp/x","https://github.com.evil.invalid/x","https://github.com/\(MacRelease.channel[0])/issues"] {
            precondition(!ReleaseTransport.trusted(URL(string:uri)))
        }
        print("PASS Mac update host, HTTPS, port and repository policy")
        let a = out.appendingPathComponent("candidate"), b = out.appendingPathComponent("target")
        try mac.write(to:a); try win.write(to:b)
        reject("post-swap validation failure") {
            try MacDistribution.promote(a,to:b) { app in
                if app==b { throw UpdateIssue.invalid }
            }
        }
        let old = try Data(contentsOf:b), new = try Data(contentsOf:a)
        precondition(old==win && new==mac)
        try MacDistribution.promote(a,to:b) { app in
            guard try Data(contentsOf:app)==mac else { throw UpdateIssue.invalid }
        }
        let committed = try Data(contentsOf:b)
        precondition(committed==mac)
        print("PASS Mac atomic replacement and recovery of the prior bytes")
    }
}
