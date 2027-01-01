import AppKit
import ApplicationServices
import CoreImage
import CoreMedia
import CoreVideo
import ScreenCaptureKit

// ScreenCaptureKit only starts for a verified viewer after the owner has enabled sharing.
final class MacDesktop: NSObject, SharedDesktop, SCStreamOutput, SCStreamDelegate {
    private let channel = VideoChannel()
    var video: VideoChannel? { channel }
    private var state = RRVideoState()
    private var encoder: MotionEncoder?
    private var videoFailed=false, hasFallback=false
    private var lastVideo: UInt32?
    private var videoOrigin: (UInt32,UInt32) = (0,0)
    private var lastSurface: CVPixelBuffer?
    private var shadow = Data()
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
    private var config: SCStreamConfiguration?
    private var changingCursor = false
    private var lastCursorChange = 0.0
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
                let size = rr_detail_size(UInt32(clamping: width), UInt32(clamping: height))
                guard size != 0 else { throw WireFailure.inaccessible }
                c.width = Int(size >> 16)
                c.height = Int(size & 0xffff)
                c.pixelFormat = kCVPixelFormatType_32BGRA
                c.queueDepth = 4
                c.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                c.showsCursor = false
                let source = SCStream(filter: filter, configuration: c, delegate: self)
                try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                // A missing audio endpoint must not prevent video and input.
                try? source.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                guard !lock.withLock({ self.stopped }) else { throw WireFailure.transport }
                try await source.startCapture()
                let cancelled = lock.withLock {
                    if !stopped { self.stream = source; self.config=c; self.lastCursorChange=Wire.now }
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
    // Desktop and trackpad viewers already have a local pointer. The old
    // viewer and direct touch request a cursor composited by the host.
    private func syncCursor(_ now: Double) {
        let show = channel.showCursor
        guard let (source,options) = lock.withLock({ () -> (SCStream,SCStreamConfiguration)? in
            guard !stopped, !changingCursor, now-lastCursorChange >= 0.18,
                let stream, let config, config.showsCursor != show else { return nil }
            changingCursor=true
            lastCursorChange=now
            config.showsCursor=show
            return (stream,config)
        }) else { return }
        source.updateConfiguration(options) { [weak self] error in
            guard let self else { return }
            self.lock.withLock {
                self.changingCursor=false
                if error != nil {
                    self.config?.showsCursor = !show
                    self.lastCursorChange = Wire.now+1.5
                }
            }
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
        syncCursor(now)
        let tick=UInt32(truncatingIfNeeded:UInt64(now*1000))
        // This call already owns a normal picture credit. A new sample stays
        // in the capture slot while a previous, already transmitted patch is
        // refined. A resize, stream stop or delayed credit takes priority.
        if state.followup_at != 0 {
            let sameSize = try lock.withLock { () throws -> Bool in
                if stopped { throw WireFailure.inaccessible }
                guard let pixel else { return true }
                return CVPixelBufferGetWidth(pixel) == Int(state.width) &&
                       CVPixelBufferGetHeight(pixel) == Int(state.height)
            }
            if sameSize, let frame=try spareFrame(now:tick) { return frame }
        }
        let buffer = try lock.withLock { () throws -> CVPixelBuffer? in
            if stopped { throw WireFailure.inaccessible }
            defer { pixel = nil }
            return pixel
        }
        return try nextFrame(buffer,now:tick)
    }
    func spareFrame(now:UInt32) throws -> Data? {
        guard channel.detail, channel.codec != 1 || hasFallback,
              rr_video_followup(&state,now,channel.delay)==1 else { return nil }
        return try nextFrame(nil,now:now)
    }
    private func scaled(_ image: CIImage, _ width: Int, _ height: Int) -> CIImage {
        let size = rr_capture_size(UInt32(width), UInt32(height))
        let w = Int(size >> 16), h = Int(size & 0xffff)
        if w==width && h==height { return image }
        let sx=Double(w)/Double(width), sy=Double(h)/Double(height)
        return image.applyingFilter("CILanczosScaleTransform",parameters:[
            kCIInputScaleKey:sy,kCIInputAspectRatioKey:sx/sy
        ]).cropped(to:CGRect(x:0,y:0,width:w,height:h))
    }
    // The screen buffer is immutable while locked. Shadow has no row padding.
    private func changed(_ buffer: CVPixelBuffer, _ w: Int, _ h: Int) throws -> UInt64 {
        guard CVPixelBufferGetPixelFormatType(buffer)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer,.readOnly)==kCVReturnSuccess else { throw WireFailure.inaccessible }
        defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw WireFailure.inaccessible }
        if shadow.count != w*h*4 { shadow=Data(count:w*h*4) }
        return shadow.withUnsafeMutableBytes { bytes in
            rr_regions(base.assumingMemoryBound(to:UInt8.self),UInt32(clamping:CVPixelBufferGetDataSize(buffer)),
                       UInt32(clamping:CVPixelBufferGetBytesPerRow(buffer)),UInt32(w),UInt32(h),
                       bytes.bindMemory(to:UInt8.self).baseAddress,UInt32(bytes.count),&state)
        }
    }
    // Copy only the negotiated rows. The shadow is already the newest tightly
    // packed BGRA image and belongs to this sender, never to the display thread.
    private func movieSurface(_ source:CVPixelBuffer,_ plan:RRVideoPlan)->CVPixelBuffer? {
        let w=CVPixelBufferGetWidth(source),h=CVPixelBufferGetHeight(source)
        let x=Int(plan.x),y=Int(plan.y),dx=Int(plan.width),dy=Int(plan.height)
        if dx==w && dy==h {return source}
        guard x+dx<=w,y+dy<=h,shadow.count==w*h*4 else {return nil}
        var sample:CVPixelBuffer?
        let attrs=[kCVPixelBufferIOSurfacePropertiesKey:[:] as [String:Any]] as CFDictionary
        guard CVPixelBufferCreate(kCFAllocatorDefault,dx,dy,kCVPixelFormatType_32BGRA,attrs,&sample)==kCVReturnSuccess,
              let sample,CVPixelBufferLockBaseAddress(sample,[])==kCVReturnSuccess else {return nil}
        defer {CVPixelBufferUnlockBaseAddress(sample,[])}
        let pitch=CVPixelBufferGetBytesPerRow(sample)
        guard let base=CVPixelBufferGetBaseAddress(sample),pitch>=dx*4 else {return nil}
        shadow.withUnsafeBytes { bytes in
            for row in 0..<dy {
                base.advanced(by:row*pitch).copyMemory(from:bytes.baseAddress!.advanced(by:((y+row)*w+x)*4),byteCount:dx*4)
            }
        }
        return sample
    }
    // Also used by the offline, synthetic capture tests. No OS permissions involved.
    func nextFrame(_ buffer: CVPixelBuffer?, now: UInt32) throws -> Data? {
        let detail=channel.detail
        if let buffer { lastSurface=buffer }
        guard let surface=lastSurface else { return nil }
        let width=CVPixelBufferGetWidth(surface), height=CVPixelBufferGetHeight(surface)
        guard (2...4096).contains(width), (2...4096).contains(height), min(width,height)<=2400 else {
            throw WireFailure.inaccessible
        }
        if !detail {
            guard buffer != nil else { return nil }
            return try encode(scaled(CIImage(cvPixelBuffer:surface),width,height))
        }
        let w=UInt32(width),h=UInt32(height)
        let choice=channel.codec
        if choice==1 && !hasFallback {
            // A decoder failed after accepting video. Repaint even if the host is now idle.
            state=RRVideoState()
            encoder=nil; lastVideo=nil; hasFallback=true
        }
        if let lastVideo, now &- lastVideo > 3000 { encoder=nil;self.lastVideo=nil }
        state.codec=videoFailed ? 0 : choice | (channel.clips ? 0x100 : 0)
        let delta = buffer != nil || state.width==0 ? try changed(surface,width,height) : 0
        var plan=RRVideoPlan()
        let delay=channel.delay; channel.delay=0
        guard rr_video_step(&state,w,h,delta,now,delay,&plan)==1 else { throw WireFailure.transport }
        if plan.mode==0 { return nil }
        if plan.mode==5 {
            let dx=Int(plan.width),dy=Int(plan.height)
            let refresh = encoder == nil || encoder?.width != dx || encoder?.height != dy
            if refresh {
                encoder=nil
                encoder=MotionEncoder(width:dx,height:dy,codec:UInt8(choice))
                if choice==4 && encoder==nil { encoder=MotionEncoder(width:dx,height:dy,codec:3) }
            }
            let sync=refresh || videoOrigin != (plan.x,plan.y) || lastVideo.map { now &- $0 > 500 } != false
            videoOrigin=(plan.x,plan.y)
            if let encoder, let sample=movieSurface(surface,plan),
               let encoded=encoder.frame(sample,reduced:state.throttled != 0,refresh:sync),
               let frame=Self.packet(encoded.bytes,canvas:(w,h),part:plan,codec:encoder.codec,preview:encoded.key) {
                lastVideo=now
                return frame
            }
            // Never wait indefinitely for a busy or unsupported hardware encoder.
            videoFailed=true; encoder=nil; plan.mode=1; state.preview=0; state.clip=0
        }
        let image=CIImage(cvPixelBuffer:surface)
        var segment=image
        let preview = plan.mode==4
        if preview { segment=scaled(image,width,height) }
        else if plan.width != w || plan.height != h {
            // Core Image's origin is at the lower left; the wire is top-left.
            let rect=CGRect(x:Int(plan.x),y:Int(h-plan.y-plan.height),
                            width:Int(plan.width),height:Int(plan.height))
            segment=image.cropped(to:rect).transformed(by:CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
        }
        if plan.mode==2 || plan.mode==3 {
            let png=context.pngRepresentation(of:segment,format:.RGBA8,colorSpace:color)
            let bytes=UInt32(clamping:png?.count ?? 0)
            let send = plan.mode == 3 ? rr_video_polish(&state,&plan,bytes) == 1 : bytes <= 512*1024
            if send, let png,
               let frame=Self.packet(png,canvas:(w,h),part:plan,codec:2,preview:false) { return frame }
            if plan.mode==3 { return nil }
        }
        let jpg=try encode(segment,header:18,preview:preview)
        guard let frame=Self.packet(jpg,canvas:(w,h),part:plan,codec:1,preview:preview) else {
            throw WireFailure.transport
        }
        return frame
    }
    static func packet(_ data: Data, canvas: (UInt32,UInt32), part: RRVideoPlan,
                       codec: UInt8, preview: Bool) -> Data? {
        var frame=Data([82,82,68,1])
        frame.reserveCapacity(18+data.count)
        for word in [canvas.0,canvas.1,part.x,part.y,part.width,part.height] {
            guard word<=65535 else { return nil }
            frame.append(UInt8(word>>8));frame.append(UInt8(word&255))
        }
        let clip=codec>=3 && (part.width != canvas.0 || part.height != canvas.1)
        frame.append(codec);frame.append((preview ? 1 : 0) | (clip ? 2 : 0))
        frame.append(data)
        let count=UInt32(clamping:frame.count)
        let valid=frame.withUnsafeBytes { rr_picture($0.bindMemory(to:UInt8.self).baseAddress,count) }
        return valid==1 ? frame : nil
    }
    func encode(_ image: CIImage, header:Int = 0, preview:Bool = false) throws -> Data {
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        let levels = preview ? [0.92,0.85,0.74,0.60,0.45] : [0.96,0.93,0.88,0.80,0.70,0.58,0.45,0.32,0.22]
        for value in levels {
            if let data = context.jpegRepresentation(of: image, colorSpace: color, options: [quality: value]),
               rr_size_ok(8, UInt32(clamping: data.count+header)) == 1 { return data }
        }
        throw WireFailure.transport
    }
    func perform(_ event: Frame) { pointer?.accept(event) }
    func stop() {
        let source = lock.withLock {
            stopped = true
            pixel = nil
            samples = Data()
            defer { stream = nil; config = nil }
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
    private let frontApp: () -> String?
    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "org.mozilla.firefox"
    ]
    // Device bits distinguish a held right modifier from its left counterpart.
    private var sideFlags = UInt(0)
    private var wheelX = 0.0, wheelY = 0.0
    private var pinch = RRPinch()
    private var heldZoomKeys = Set<CGKeyCode>()
    init(bounds: CGRect, language: @escaping () -> Void = {},
         frontApp: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
         post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.frontApp = frontApp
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
            pinch = RRPinch()
            heldZoomKeys.removeAll()
            return
        }
        if kind == "gesturestart" || kind == "gestureend" { pinch = RRPinch(); return }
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
            if let action = Physical.browserKeys[code] {
                // Look up the local foreground bundle only for a new browser
                // action. Never report it to the viewer or keep it in session state.
                guard down, f["repeat"] as? Bool != true, sideFlags == 0, mods & 15 == 0,
                      let id = frontApp(), Self.browsers.contains(id),
                      let press = CGEvent(keyboardEventSource:source,virtualKey:action,keyDown:true),
                      let release = CGEvent(keyboardEventSource:source,virtualKey:action,keyDown:false) else { return }
                // Both edges travel together. No virtual Command key remains held
                // if the window changes or the network drops before physical up.
                if code != "BrowserStop" { flags.insert(.maskCommand) }
                send(press)
                send(release)
                return
            }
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
            if key == 24 || key == 27 {
                if down { heldZoomKeys.insert(key) } else { heldZoomKeys.remove(key) }
            }
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            if Physical.sides[key] != nil || key == 57 { e?.type = .flagsChanged }
            if f["repeat"] as? Bool == true { e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
            send(e)
            return
        }
        guard let x = f["x"] as? Double, let y = f["y"] as? Double else { return }
        let point = CGPoint(x: bounds.minX + x * (bounds.width - 1), y: bounds.minY + y * (bounds.height - 1))
        if kind == "gesturechange" || f["pinch"] as? Bool == true {
            let amount = (f["amount"] as? Double) ?? -(f["dy"] as? Double ?? 0) / 120.0
            guard amount.isFinite, abs(amount) < 140 else { return }
            let delta = Int32((amount * 1_000_000).rounded())
            let now = UInt32(truncatingIfNeeded:UInt64(Wire.now * 1000))
            let steps = rr_pinch_step(&pinch,kind == "gesturechange" ? 1 : 2,delta,now)
            let key: CGKeyCode = steps > 0 ? 24 : 27
            // A synthesized key-up must never release an actual held = or -.
            guard steps != 0, !heldZoomKeys.contains(key) else { return }
            flags.insert(.maskCommand)
            for _ in 0..<Int(abs(steps)) {
                send(CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true))
                send(CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false))
            }
            return
        }
        if kind == "wheel" {
            pinch = RRPinch()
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
