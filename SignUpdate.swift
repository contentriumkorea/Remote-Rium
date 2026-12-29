// Release workstation only. No key export or signing logic is built into either app.
// swift SignUpdate.swift init OWNER/REPOSITORY
// swift SignUpdate.swift sign VERSION ZIP EXE NEW_MANIFEST
import Foundation
import CryptoKit
import Security

enum Failure: Error { case usage, badKey, unsafeOutput, badRelease, keychain(OSStatus) }
func signingKey(_ channel: String, create: Bool) throws -> P256.Signing.PrivateKey {
    let identity: [String:Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrAccount as String: channel,
        kSecAttrService as String: "Remote Rium · Release signing v1"
    ]
    var q = identity
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &result)
    if status == errSecSuccess, let d = result as? Data {
        return try P256.Signing.PrivateKey(rawRepresentation: d)
    }
    guard create, status == errSecItemNotFound else { throw Failure.keychain(status) }
    let key = P256.Signing.PrivateKey()
    var item = identity
    item[kSecValueData as String] = key.rawRepresentation
    item[kSecAttrSynchronizable as String] = false
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let added = SecItemAdd(item as CFDictionary, nil)
    guard added == errSecSuccess else { throw Failure.keychain(added) }
    return key
}
func fileInfo(_ path: String, maxBytes: Int) throws -> String {
    let url = URL(fileURLWithPath: path)
    let props = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
    guard props.isRegularFile == true, props.isSymbolicLink != true, let n = props.fileSize,
          (1...maxBytes).contains(n) else { throw Failure.badRelease }
    let d = try Data(contentsOf:url, options:.mappedIfSafe)
    guard d.count == n else { throw Failure.badRelease }
    return "\(n)\n" + SHA256.hash(data:d).map { String(format:"%02x",$0) }.joined()
}
func run() throws {
    let args=Array(CommandLine.arguments.dropFirst())
    let url=URL(fileURLWithPath:"Core/UpdateChannel.txt")
    if args.count == 2 && args[0] == "init" {
        guard !FileManager.default.fileExists(atPath:url.path),
              args[1].range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$"#,
                            options:.regularExpression) != nil, !args[1].contains("\n") else { throw Failure.unsafeOutput }
        let key=try signingKey(args[1],create:true)
        let contents=args[1]+"\n"+key.publicKey.derRepresentation.base64EncodedString()+"\n"
        try Data(contents.utf8).write(to:url,options:.withoutOverwriting)
        print("Created public update channel. Private key stored in the local login keychain.")
        return
    }
    let channel=try String(contentsOf:url,encoding:.utf8).split(separator:"\n").map(String.init)
    guard channel.count==2 else { throw Failure.badKey }
    let key=try signingKey(channel[0],create:false)
    guard key.publicKey.derRepresentation.base64EncodedString()==channel[1] else { throw Failure.badKey }
    if args==["check"] { print("Update identity matches the public channel."); return }
    guard args.count==5 && args[0]=="sign" else { throw Failure.usage }
    let version=args[1], components=version.split(separator:".",omittingEmptySubsequences:false)
    guard components.count==3 && components.allSatisfy({ part in
        if let n=UInt16(part) { return n < 65535 && String(n)==part }
        return false
    }) else { throw Failure.badRelease }
    let mac=try fileInfo(args[2],maxBytes:128*1024*1024)
    let win=try fileInfo(args[3],maxBytes:256*1024*1024)
    let body=Data("RemoteRium-stable-1\n\(channel[0])\n\(version)\n\(mac)\n\(win)\n".utf8)
    let sig=try key.signature(for:body)
    guard key.publicKey.isValidSignature(sig,for:body) else { throw Failure.badKey }
    let output = ["payload":body.base64EncodedString(),"signature":sig.derRepresentation.base64EncodedString()]
    let data=try JSONSerialization.data(withJSONObject:output,options:[.sortedKeys,.withoutEscapingSlashes])
    try data.write(to:URL(fileURLWithPath:args[4]),options:.withoutOverwriting)
    print("Signed and verified both assets for \(version).")
}
do { try run() } catch {
    FileHandle.standardError.write(Data("Signing failed. Check the version, local keychain, assets and new output path. \(error)\n".utf8))
    exit(1)
}
