import Foundation
import CryptoKit
import Security
import Darwin

enum UpdateIssue: Error {
    case invalid, unavailable, older, location, changed, busy, installation
}

// Only messages verified against the compiled release channel reach the shared Rust policy.
struct MacRelease {
    private struct Envelope: Decodable { let payload, signature: Data }
    static let channel = String(cString: rr_update_channel()).split(separator: "\n").map(String.init)
    static var base: String { "https://github.com/" + channel[0] + "/releases/" }
    static var latest: String { base + "latest/download/RemoteRium-Update.json" }
    let version: String
    let bytes: Int
    let hash: String
    var asset: String { Self.base + "download/v" + version + "/RemoteRium-macOS.zip" }

    static func verify(_ data: Data, current: String) throws -> MacRelease? {
        guard data.count <= 4096, channel.count == 2, let der = Data(base64Encoded: channel[1]) else {
            throw UpdateIssue.invalid
        }
        return try verify(data, current: current, der: der)
    }
    // Internal overload also permits a throwaway verification key in offline unit tests.
    static func verify(_ data: Data, current: String, der: Data) throws -> MacRelease? {
        guard data.count <= 4096, let e = try? JSONDecoder().decode(Envelope.self, from: data),
            let key = try? P256.Signing.PublicKey(derRepresentation: der),
            let signature = try? P256.Signing.ECDSASignature(derRepresentation: e.signature),
            key.isValidSignature(signature, for: e.payload)
        else { throw UpdateIssue.invalid }
        let local = Array(current.utf8)
        let decision = e.payload.withUnsafeBytes {
            rr_update_decide($0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count), local, UInt32(local.count))
        }
        if decision == 1 { return nil }
        if decision == 3 { throw UpdateIssue.older }
        guard decision == 2 else { throw UpdateIssue.invalid }
        let f = String(decoding: e.payload, as: UTF8.self).components(separatedBy: "\n")
        guard f.count == 8, let n = Int(f[3]) else { throw UpdateIssue.invalid }
        return MacRelease(version: f[2], bytes: n, hash: f[4])
    }
    func authenticate(_ zip: Data) throws {
        guard bytes == zip.count,
              SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() == hash
        else { throw UpdateIssue.invalid }
    }
}

final class ReleaseTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static func trusted(_ u: URL?) -> Bool {
        guard let u, u.scheme == "https", u.host != nil, u.port == nil || u.port == 443,
            u.user == nil, u.password == nil, u.fragment == nil
        else { return false }
        switch u.host?.lowercased() {
        case "github.com": return u.path.hasPrefix("/" + MacRelease.channel[0] + "/releases/")
        case "release-assets.githubusercontent.com", "objects.githubusercontent.com": return true
        default: return false
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.trusted(request.url) && request.httpMethod == "GET" ? request : nil)
    }
    static func get(_ address: String, limit: Int) async throws -> Data {
        guard let url = URL(string:address), trusted(url) else { throw UpdateIssue.invalid }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 180
        let session = URLSession(configuration:cfg, delegate: ReleaseTransport(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url, cachePolicy:.reloadIgnoringLocalCacheData)
        request.setValue("application/octet-stream", forHTTPHeaderField:"Accept")
        request.setValue("RemoteRium-Update", forHTTPHeaderField:"User-Agent")
        let (stream,response) = try await session.bytes(for:request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, trusted(http.url),
            response.expectedContentLength <= Int64(limit) else { throw UpdateIssue.unavailable }
        var result = Data()
        result.reserveCapacity(min(limit, 2_000_000))
        for try await b in stream {
            if result.count >= limit { throw UpdateIssue.invalid }
            if result.count & 0x3fff == 0 { try Task.checkCancellation() }
            result.append(b)
        }
        return result
    }
}

// Neither a URL nor a filesystem destination is accepted from a remote peer or web page.
enum MacDistribution {
    static let name = "Remote Rium.app"
    static let bundleID = "com.contentrium.remoterium"
    static let running = Bundle.main.bundleURL.standardizedFileURL
    static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.0.0"
    static let fm = FileManager.default
    static var directories: [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory:true)]
    }
    static func supported(_ app: URL) -> Bool {
        app.lastPathComponent == name && directories.contains {
            $0.standardizedFileURL.path == app.deletingLastPathComponent().standardizedFileURL.path &&
            app.resolvingSymlinksInPath().path == $0.resolvingSymlinksInPath().appendingPathComponent(name).path
        }
    }
    static var installed: Bool { supported(running) }
    static func process(_ path: String, _ args: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath:path)
        task.arguments = args
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw UpdateIssue.invalid }
    }
    static func info(_ app: URL) throws -> String {
        let url = app.appendingPathComponent("Contents/Info.plist")
        let dict = try PropertyListSerialization.propertyList(from: Data(contentsOf:url), options:[], format:nil)
        guard let info = dict as? [String:Any], info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleExecutable"] as? String == "RemoteRium",
              let v = info["CFBundleShortVersionString"] as? String else { throw UpdateIssue.invalid }
        return v
    }
    static func signed(_ app: URL, version: String, gatekeeper: Bool) throws {
        guard try info(app) == version,
              (try app.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true,
              fm.isExecutableFile(atPath:app.appendingPathComponent("Contents/MacOS/RemoteRium").path)
        else { throw UpdateIssue.invalid }
        var own: SecCode?
        var reference: SecStaticCode?
        var required: SecRequirement?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own,
              SecCodeCopyStaticCode(own, [], &reference) == errSecSuccess, let reference,
              SecCodeCopyDesignatedRequirement(reference, [], &required) == errSecSuccess, let required else {
            throw UpdateIssue.invalid
        }
        var target: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &target) == errSecSuccess, let target,
              SecStaticCodeCheckValidity(target, SecCSFlags(rawValue:kSecCSCheckAllArchitectures), required) == errSecSuccess
        else { throw UpdateIssue.invalid }
        try process("/usr/bin/codesign", ["--verify","--deep","--strict","--all-architectures",
            "-R=anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists",app.path])
        if gatekeeper { try process("/usr/sbin/spctl", ["--assess","--type","execute",app.path]) }
    }
    static func swap(_ a: URL, _ b: URL) throws {
        guard renamex_np(a.path,b.path,UInt32(RENAME_SWAP)) == 0 else { throw UpdateIssue.installation }
    }
    static func promote(_ app:URL, to target:URL, validate: (URL)throws->Void) throws {
        try validate(app)
        try swap(app,target)
        do { try validate(target) }
        catch {
            // If atomic rollback fails leave both copies in place for recovery.
            do { try swap(app,target) } catch { throw UpdateIssue.changed }
            throw UpdateIssue.invalid
        }
    }
    static var existing: URL? {
        directories.map { $0.appendingPathComponent(name, isDirectory:true) }.first { fm.fileExists(atPath:$0.path) }
    }
    static func installCopy() throws -> (app: URL, fresh: Bool) {
        guard !installed else { return (running, false) }
        try signed(running,version:version,gatekeeper:true)
        let existing = Self.existing
        var previous: String?
        if let existing {
            guard supported(existing) else { throw UpdateIssue.location }
            let found = try info(existing)
            try signed(existing,version:found,gatekeeper:true)
            if found.compare(version,options:.numeric) != .orderedAscending { return (existing, false) }
            previous = found
        }
        let dir = existing?.deletingLastPathComponent() ??
            directories.first(where: { fm.isWritableFile(atPath:$0.path) }) ?? directories[1]
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let dest=dir.appendingPathComponent(name,isDirectory:true)
        let stage=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:dir,create:true)
        var cleanup = true
        defer { if cleanup { try? fm.removeItem(at:stage) } }
        let copy=stage.appendingPathComponent(name,isDirectory:true)
        try fm.copyItem(at:running,to:copy)
        try signed(copy,version:version,gatekeeper:true)
        if let previous {
            try signed(dest,version:previous,gatekeeper:false)
            do {
                try promote(copy,to:dest) { try signed($0,version:version,gatekeeper:false) }
            } catch UpdateIssue.changed {
                cleanup = false
                throw UpdateIssue.changed
            }
        } else {
            guard renamex_np(copy.path,dest.path,UInt32(RENAME_EXCL)) == 0 else { throw UpdateIssue.changed }
        }
        return (dest, previous == nil)
    }
}

struct StagedMac {
    let folder:URL
    let release:MacRelease
    var app:URL { folder.appendingPathComponent(MacDistribution.name,isDirectory:true) }
    func discard() { try? FileManager.default.removeItem(at:folder) }
    static func prepare(_ plan:MacRelease, data:Data, verifyingOnly:Bool = false) throws -> StagedMac {
        try plan.authenticate(data)
        guard verifyingOnly || MacDistribution.installed else { throw UpdateIssue.location }
        let fm=FileManager.default
        let tmp=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,
                           appropriateFor:verifyingOnly ? fm.temporaryDirectory : MacDistribution.running,create:true)
        let pending=StagedMac(folder:tmp,release:plan)
        do {
            let zip=tmp.appendingPathComponent("verified.zip")
            try data.write(to:zip,options:.withoutOverwriting)
            try MacDistribution.process("/usr/bin/ditto",["-x","-k",zip.path,tmp.path])
            try MacDistribution.signed(pending.app,version:plan.version,gatekeeper:true)
            return pending
        } catch { pending.discard(); throw error }
    }
    func install() throws {
        let target=MacDistribution.running
        guard MacDistribution.installed, try MacDistribution.info(target) == MacDistribution.version else {
            throw UpdateIssue.changed
        }
        try MacDistribution.signed(target,version:MacDistribution.version,gatekeeper:false)
        try MacDistribution.promote(app,to:target) { candidate in
            try MacDistribution.signed(candidate,version:release.version,gatekeeper:false)
        }
        discard()
    }
}
