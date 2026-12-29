import AppKit
import Carbon
import Foundation
import Darwin

enum MacInstance {
    static let reopen = Notification.Name("com.contentrium.remoterium.reopen")
    // The OS releases this directory lock on every exit, including a crash.
    static func acquire(in parent:URL = FileManager.default.temporaryDirectory) -> Int32 {
        let dir = parent.appendingPathComponent("com.contentrium.remoterium.instance", isDirectory:true)
        if mkdir(dir.path, 0o700) != 0 && errno != EEXIST { return -2 }
        let fd = open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return -2 }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid() else { close(fd); return -2 }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
        let busy = errno == EWOULDBLOCK
        close(fd)
        return busy ? -1 : -2
    }
}

/// The first interactive launch owns the choice. Updates and login launches
/// must never apply first-install defaults to an existing user.
struct InstallPreferences: Equatable {
    var receive = true
    var login = true

    static func parse(_ d: [String: Any]) -> Self? {
        guard let receive = d["receive"] as? Bool, let login = d["login"] as? Bool else { return nil }
        return Self(receive: receive, login: login)
    }

    static func offerDefaults(installed: Bool, automatic: Bool, configured: Bool) -> Bool {
        installed && !automatic && !configured
    }

    static func knownUser(_ prefs: UserDefaults) -> Bool {
        ["setupCompleteV2", "setupCompleteV1", "accessV2", "accessV3", "receiveAfterSetup"].contains {
            prefs.object(forKey: $0) != nil
        }
    }

    static func loginEvent(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue == true
    }

    static func background(installed: Bool, loginEvent: Bool, args: [String]) -> Bool {
        installed && (loginEvent || args.contains("--background"))
    }
}
