import AppKit
import Carbon
import Foundation

/// The installer owns the choice. An update, a portable launch or a login launch
/// must never apply first-install defaults to an existing user.
struct InstallPreferences: Equatable {
    var receive = true
    var login = true

    static func parse(_ d: [String: Any]) -> Self? {
        guard let receive = d["receive"] as? Bool, let login = d["login"] as? Bool else { return nil }
        return Self(receive: receive, login: login)
    }

    var arguments: [String] {
        ["--just-installed"] + (receive ? ["--receive"] : []) + (login ? ["--login-at-start"] : [])
    }

    static func selection(_ args: [String], installed: Bool, configured: Bool) -> Self? {
        guard installed, !configured, args.contains("--just-installed") else { return nil }
        return Self(receive: args.contains("--receive"), login: args.contains("--login-at-start"))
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
