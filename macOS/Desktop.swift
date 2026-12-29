import AppKit
import ApplicationServices
import CoreImage
import CoreMedia
import CoreVideo
import ScreenCaptureKit

// ScreenCaptureKit only starts for a verified viewer after the owner has enabled sharing.
final class MacDesktop: NSObject, SharedDesktop, SCStreamOutput, SCStreamDelegate {
    private var samples = Data()
    // Called only by a desktop admitted for viewing. No capture while listening or probing.
    static func streamConfiguration() -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        config.excludesCurrentProcessAudio = true
        return config
    }
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.contentrium.remoterium.capture", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private var stream: SCStream?
    private var pixel: CVPixelBuffer?
    private var stopped = false
    private var display: CGDirectDisplayID = 0
    private var bounds = CGRect.zero
    private var pointer: MacPointer?
    private var lastPermissionCheck: Double = 0
    static var permitted: Bool { CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() }
    private static var askedControl = false
    static func requestScreen() {
        if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() { settings("ScreenCapture") }
    }
    static func requestControl() {
        guard !AXIsProcessTrusted() else { return }
        if askedControl { settings("Accessibility"); return }
        askedControl = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
    static func reviewInput() { settings("ListenEvent") }
    private static func settings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }
    func start() throws {
        guard Self.permitted else { throw WireFailure.inaccessible }
        display = CGMainDisplayID()
        bounds = CGDisplayBounds(display)
        guard bounds.width > 1, bounds.height > 1 else { throw WireFailure.inaccessible }
        let language = KoreanInput()
        pointer = MacPointer(bounds: bounds, language: language.toggle)
        let ready = DispatchSemaphore(value: 0)
        Task {
            do {
                let info = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let screen = info.displays.first(where: { $0.displayID == self.display }) else {
                    throw WireFailure.inaccessible
                }
                let filter = SCContentFilter(display: screen, excludingWindows: [])
                let c = Self.streamConfiguration()
                // CGDisplayBounds is the input coordinate space, not the Retina bitmap.
                var width = screen.width, height = screen.height
                if #available(macOS 14.0, *) {
                    width = Int((filter.contentRect.width * CGFloat(filter.pointPixelScale)).rounded())
                    height = Int((filter.contentRect.height * CGFloat(filter.pointPixelScale)).rounded())
                } else if let mode = CGDisplayCopyDisplayMode(display) {
                    let rotated = (bounds.width < bounds.height) != (mode.pixelWidth < mode.pixelHeight)
                    width = rotated ? mode.pixelHeight : mode.pixelWidth
                    height = rotated ? mode.pixelWidth : mode.pixelHeight
                }
                let size = rr_capture_size(UInt32(clamping: width), UInt32(clamping: height))
                guard size != 0 else { throw WireFailure.inaccessible }
                c.width = Int(size >> 16)
                c.height = Int(size & 0xffff)
                c.pixelFormat = kCVPixelFormatType_32BGRA
                c.queueDepth = 3
                c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                c.showsCursor = true
                let source = SCStream(filter: filter, configuration: c, delegate: self)
                try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                // A missing audio endpoint must not prevent video and input.
                try? source.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                guard !lock.withLock({ self.stopped }) else { throw WireFailure.transport }
                try await source.startCapture()
                let cancelled = lock.withLock {
                    if !stopped { self.stream = source }
                    return stopped
                }
                if cancelled { try? await source.stopCapture() }
            } catch { lock.withLock { stopped = true } }
            ready.signal()
        }
        guard ready.wait(timeout: .now() + 7) == .success, lock.withLock({ !stopped && stream != nil }) else {
            throw WireFailure.inaccessible
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock {
            stopped = true
            pixel = nil
        }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType)
    {
        if type == .audio {
            if let audio = SystemAudio.stereo(sampleBuffer) {
                lock.withLock {
                    guard !stopped else { return }
                    samples.append(audio)
                    if samples.count > 49152 { samples = Data(samples.suffix(49152)) }
                }
            }
            return
        }
        guard type == .screen, sampleBuffer.isValid,
            let items = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = items.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
        else { return }
        if status == .blank || status == .suspended || status == .stopped {
            lock.withLock {
                stopped = true
                pixel = nil
            }
            return
        }
        guard status == .complete, let image = sampleBuffer.imageBuffer else { return }
        lock.withLock { if !stopped { pixel = image } }
    }
    func audio() -> Data? {
        return lock.withLock {
            guard !stopped, samples.count >= 3840 else { return nil }
            defer { samples = Data() }
            return samples
        }
    }
    func latest() throws -> Data? {
        let now = Wire.now
        if now - lastPermissionCheck > 1 {
            guard Self.permitted, display == CGMainDisplayID(), bounds == CGDisplayBounds(display) else {
                throw WireFailure.inaccessible
            }
            lastPermissionCheck = now
        }
        let buffer = try lock.withLock { () throws -> CVPixelBuffer? in
            if stopped { throw WireFailure.inaccessible }
            defer { pixel = nil }
            return pixel
        }
        guard let buffer else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        return try encode(image)
    }
    func encode(_ image: CIImage) throws -> Data {
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        for value in [0.93, 0.85, 0.74, 0.60, 0.45] {
            if let data = context.jpegRepresentation(of: image, colorSpace: color, options: [quality: value]),
               rr_size_ok(8, UInt32(clamping: data.count)) == 1 { return data }
        }
        throw WireFailure.transport
    }
    func perform(_ event: Frame) { pointer?.accept(event) }
    func stop() {
        let source = lock.withLock {
            stopped = true
            pixel = nil
            samples = Data()
            defer { stream = nil }
            return stream
        }
        source?.stopCapture(completionHandler: { _ in })
        pointer = nil
    }
}

// This object has no keyboard monitor. Its only input is the validated session ledger.
final class MacPointer {
    private let source = CGEventSource(stateID: .privateState)
    private let bounds: CGRect
    private let post: (CGEvent) -> Void
    private let language: () -> Void
    // Device bits distinguish a held right modifier from its left counterpart.
    private var sideFlags = UInt(0)
    private var wheelX = 0.0, wheelY = 0.0, pinch = 0.0
    init(bounds: CGRect, language: @escaping () -> Void = {}, post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.bounds = bounds
        self.language = language
        self.post = post
    }
    func accept(_ f: Frame) {
        guard let kind = f["kind"] as? String else { return }
        if kind == "language" { language(); return }
        if kind == "text", let text = f["text"] as? String {
            // Send the mobile IME's committed scalars without touching the clipboard.
            for scalar in text.unicodeScalars {
                let units = Array(String(scalar).utf16)
                for down in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
                    event.flags = []
                    event.keyboardSetUnicodeString(stringLength:units.count, unicodeString:units)
                    post(event)
                }
            }
            return
        }
        if kind == "end" {
            sideFlags = 0
            wheelX = 0
            wheelY = 0
            pinch = 0
            return
        }
        let mods = f["mods"] as? Int ?? 0
        var flags = CGEventFlags()
        if mods & 1 != 0 { flags.insert(.maskShift) }
        if mods & 2 != 0 { flags.insert(.maskControl) }
        if mods & 4 != 0 { flags.insert(.maskAlternate) }
        if mods & 8 != 0 { flags.insert(.maskCommand) }
        if mods & 16 != 0 { flags.insert(.maskAlphaShift) }
        if let code = f["code"] as? String, let id = Physical.ids[code],
            let (bit, _) = Physical.sides[UInt16(id)] {
            if kind == "keydown" { sideFlags |= bit }
            else if kind == "keyup" { sideFlags &= ~bit }
        }
        flags.formUnion(CGEventFlags(rawValue: UInt64(sideFlags)))
        func send(_ event: CGEvent?) {
            guard let event else { return }
            event.flags = flags
            post(event)
        }
        if let code = f["code"] as? String, let n = Physical.ids[code] {
            let down = kind == "keydown"
            if let key = Physical.media.first(where: { $0.value == code })?.key {
                let state = (down ? 0xa00 : 0xb00) | ((f["repeat"] as? Bool == true) ? 1 : 0)
                let e = NSEvent.otherEvent(
                    with: .systemDefined, location: .zero,
                    modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)), timestamp: Wire.now,
                    windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | state, data2: -1)
                if let event = e?.cgEvent { post(event) }
                return
            }
            guard n < 127 else { return }
            let key = CGKeyCode(n)
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            if Physical.sides[key] != nil || key == 57 { e?.type = .flagsChanged }
            if f["repeat"] as? Bool == true { e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
            send(e)
            return
        }
        guard let x = f["x"] as? Double, let y = f["y"] as? Double else { return }
        let point = CGPoint(x: bounds.minX + x * (bounds.width - 1), y: bounds.minY + y * (bounds.height - 1))
        if kind == "gesturechange" || f["pinch"] as? Bool == true {
            pinch += (f["amount"] as? Double) ?? -(f["dy"] as? Double ?? 0) / 120.0
            if abs(pinch) >= 0.08 {
                flags.insert(.maskCommand)
                let key: CGKeyCode = pinch > 0 ? 24 : 27
                send(CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true))
                send(CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false))
                pinch = 0
            }
            return
        }
        if kind == "wheel" {
            wheelX -= f["dx"] as? Double ?? 0
            wheelY -= f["dy"] as? Double ?? 0
            let h = Int32(wheelX)
            let v = Int32(wheelY)
            wheelX -= Double(h)
            wheelY -= Double(v)
            if h == 0 && v == 0 { return }
            let e = CGEvent(
                scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: v, wheel2: h, wheel3: 0)
            e?.location = point
            send(e)
            return
        }
        let held = f["buttons"] as? Int ?? 0
        let dragged = held & 1 != 0 ? 0 : held & 2 != 0 ? 2 : held & 4 != 0 ? 1 : held & 8 != 0 ? 3 : 4
        let b = Physical.browserButton(f["button"] as? Int ?? (held == 0 ? 0 : dragged))
        guard let button = CGMouseButton(rawValue: UInt32(b)) else { return }
        let type: CGEventType
        switch kind {
        case "mousedown": type = b == 0 ? .leftMouseDown : b == 1 ? .rightMouseDown : .otherMouseDown
        case "mouseup": type = b == 0 ? .leftMouseUp : b == 1 ? .rightMouseUp : .otherMouseUp
        case "mousemove":
            type =
                held == 0
                ? .mouseMoved : b == 0 ? .leftMouseDragged : b == 1 ? .rightMouseDragged : .otherMouseDragged
        default: return
        }
        let event = CGEvent(
            mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(b))
        if let clicks = f["clicks"] as? Int {
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        }
        send(event)
    }
}
