import AppKit
import Carbon

// Only the active foreground session window can submit physical input.
// Physical identifiers are kept separate from text, keyboard layout, and IME state.
enum Physical {
    static let names: [UInt32: String] = {
        precondition(rr_version() == 13)
        return Dictionary(
            uniqueKeysWithValues: (UInt32(0)..<200).compactMap { id -> (UInt32, String)? in
                guard let p = rr_code(id) else { return nil }
                return (id, String(cString: p))
            })
    }()
    static let ids = Dictionary(uniqueKeysWithValues: names.map { ($1, $0) })
    static let codes: [UInt16: String] = Dictionary(
        uniqueKeysWithValues: names.filter { $0.key < 127 }.map { (UInt16($0.key), $0.value) })
    static let sides: [UInt16: (UInt, NSEvent.ModifierFlags)] = [
        59: (1, .control), 62: (0x2000, .control), 56: (2, .shift), 60: (4, .shift),
        55: (8, .command), 54: (16, .command), 58: (32, .option), 61: (64, .option),
        63: (NSEvent.ModifierFlags.function.rawValue, .function),
    ]
    static func sideIsDown(_ key: UInt16, _ flags: NSEvent.ModifierFlags, held: Bool) -> Bool {
        guard let (side, group) = sides[key], flags.contains(group) else { return false }
        let groupBits = sides.values.reduce(UInt(0)) { $1.1 == group ? $0 | $1.0 : $0 }
        return (flags.rawValue & groupBits) == 0 ? !held : flags.rawValue & side != 0
    }
    static func browserButton(_ number: Int) -> Int {
        switch number {
        case 1: return 2
        case 2: return 1
        default: return number
        }
    }
    // Dedicated PC browser keys have no matching Carbon virtual key. The
    // receiver handles these only as standalone commands in a supported browser.
    static let browserKeys: [String: CGKeyCode] = [
        "BrowserBack": CGKeyCode(kVK_ANSI_LeftBracket), "BrowserForward": CGKeyCode(kVK_ANSI_RightBracket),
        "BrowserRefresh": CGKeyCode(kVK_ANSI_R), "BrowserStop": CGKeyCode(kVK_Escape)
    ]
    static let media: [Int: String] = [
        0: "AudioVolumeUp", 1: "AudioVolumeDown", 7: "AudioVolumeMute", 16: "MediaPlayPause",
        17: "MediaTrackNext", 18: "MediaTrackPrevious",
    ]
    static func hotkey(_ id: UInt16, _ f: NSEvent.ModifierFlags) -> Shortcut? {
        var bits: UInt32 = 0
        for (flag, value) in [
            (NSEvent.ModifierFlags.shift, 1), (.control, 2), (.option, 4), (.command, 8), (.capsLock, 16),
            (.function, 32),
        ] where f.contains(flag) {
            bits |= UInt32(value)
        }
        return rr_hotkey(UInt32(id), bits) == 1 ? .toggle : nil
    }
    enum Shortcut { case toggle }
}

typealias Frame = [String: Any]
struct InputState {
    private var buffer = [UInt32](repeating: 0, count: Int(rr_words()))
    var active: Bool { rr_active(buffer) != 0 }
    var keys: [String] { Physical.names.compactMap { rr_held(buffer, $0.key) == 1 ? $0.value : nil } }
    func held(_ id: UInt16) -> Bool { rr_held(buffer, UInt32(id)) == 1 }
    var buttons: [Int] { (0...4).filter { rr_held(buffer, 200 + UInt32($0)) == 1 } }
    var mods: Int { Int(rr_mods(buffer)) }
    var mask: Int { Int(rr_mask(buffer)) }
    var x = 0.5, y = 0.5
    mutating func begin(capsLock: Bool) {
        x = 0.5
        y = 0.5
        rr_begin(&buffer, capsLock ? 1 : 0)
    }
    mutating func key(_ code: String, down: Bool, repeated: Bool = false, source: Int = 0) -> [Frame] {
        guard let id = Physical.ids[code], (0...31).contains(source) else { return [] }
        let flags: UInt32 = (down ? 4 : 0) | (repeated ? 2 : 0)
        let edge = rr_event(&buffer, id, flags, UInt32(source))
        guard edge != 0 else { return [] }
        return [["kind": down ? "keydown" : "keyup", "code": code, "mods": mods, "repeat": edge & 2 != 0]]
    }
    mutating func lock(_ value: Bool) -> [Frame] {
        guard rr_caps(&buffer, value ? 1 : 0) == 1 else { return [] }
        return key("CapsLock", down: true) + key("CapsLock", down: false)
    }
    // A remote Windows keyboard can hold Caps Lock down for many packets.
    // Keep that press in the same ledger as ordinary keys until up or detach.
    // Local AppKit flagsChanged, in contrast, still uses lock(_:) above.
    mutating func receiveLock(down: Bool, repeated: Bool) -> [Frame] {
        if down && !repeated && !held(57) {
            let next: UInt32 = mods & 16 == 0 ? 1 : 0
            _ = rr_caps(&buffer, next)
        }
        return key("CapsLock", down: down, repeated: down && repeated)
    }
    func point(_ kind: String) -> Frame {
        ["kind": kind, "x": x, "y": y, "mods": mods, "buttons": mask]
    }
    mutating func button(_ b: Int, down: Bool, clicks: Int = 1) -> [Frame] {
        guard (0...4).contains(b), rr_event(&buffer, 200 + UInt32(b), down ? 4 : 0, 0) != 0 else { return [] }
        var f = point(down ? "mousedown" : "mouseup")
        f["button"] = b
        f["clicks"] = max(1, clicks)
        return [f]
    }
    mutating func move(_ u: Double, _ v: Double) -> [Frame] {
        guard active, u.isFinite, v.isFinite else { return [] }
        x = min(1, max(0, u))
        y = min(1, max(0, v))
        return [point("mousemove")]
    }
    func scroll(dx: Double, dy: Double, precise: Bool) -> [Frame] {
        guard active, dx.isFinite, dy.isFinite else { return [] }
        var f = point("wheel")
        f["lines"] = !precise
        f["dx"] = -dx * (precise ? 1 : 32)
        f["dy"] = -dy * (precise ? 1 : 32)
        return [f]
    }
    mutating func end() -> [Frame] {
        guard active else { return [] }
        var frames = [Frame]()
        while true {
            let id = rr_release(&buffer)
            if id == 255 { break }
            if id >= 200 {
                var f = point("mouseup")
                f["button"] = Int(id - 200)
                f["clicks"] = 1
                frames.append(f)
            } else if let code = Physical.names[id] {
                frames.append(["kind": "keyup", "code": code, "mods": mods, "repeat": false])
            }
        }
        frames.append(["kind": "end"])
        return frames
    }
}

// The tap lives only for an active, foreground command session. It handles
// supported physical shortcuts before AppKit or a local system action consumes them.
final class LocalCapture {
    private var token: UnsafeMutableRawPointer?
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var take: ((CGEventType, CGEvent) -> Bool)?
    private var lost: (() -> Void)?
    private(set) var mouseLocked = false
    var available: Bool { port != nil }

    func start(lock: Bool, trusted: Bool, take: @escaping (CGEventType, CGEvent) -> Bool,
               lost: @escaping () -> Void) {
        stop()
        guard NSApp.isActive && !IsSecureEventInputEnabled() else { return }
        if trusted {
            self.take = take
            self.lost = lost
            let mask = [CGEventType.keyDown, .keyUp, .flagsChanged]
                .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
            let callback: CGEventTapCallBack = { _, type, event, ref in
                guard let ref else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<LocalCapture>.fromOpaque(ref).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.lost?()
                } else if owner.take?(type, event) == true {
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }
            if let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                    options: .defaultTap, eventsOfInterest: mask, callback: callback,
                    userInfo: Unmanaged.passUnretained(self).toOpaque()),
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) {
                self.port = port
                self.source = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: port, enable: true)
            }
            token = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabledExceptUniversalAccess))
        }
        if lock && CGAssociateMouseAndMouseCursorPosition(0) == .success {
            mouseLocked = true
            NSCursor.hide()
        }
    }
    func stop() {
        take = nil
        lost = nil
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
        if let token = token {
            PopSymbolicHotKeyMode(token)
            self.token = nil
        }
        if mouseLocked {
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
            mouseLocked = false
        }
    }
    deinit { stop() }
}
