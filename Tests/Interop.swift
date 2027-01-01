// Tests never start screen capture or post physical input. It uses the shipping wire format
// and exchange logic with an in-memory desktop and a test-only loopback address.
import AppKit
import Carbon
import CoreImage
import Foundation

final class TestDesktop: SharedDesktop {
    let payload: Data
    let video: VideoChannel? = VideoChannel()
    var pictures=[Data]()
    private let lock = NSLock()
    private var sent = 0
    var history = [String]()
    // The only sender is the isolated mobile fixture. Keep synthetic input in memory.
    var syntheticText = ""
    var testMouse: [String] = []
    var testWheels: [[Double]] = []
    var streamSound = false
    private var nextAudio:Double = 0
    private var soundReady = true
    var stopped = false
    init(_ data: Data) { payload = data }
    func start() throws {}
    func audio() -> Data? {
        guard soundReady || (streamSound && Wire.now >= nextAudio) else { return nil }
        nextAudio = Wire.now+0.08
        soundReady = false
        return Data(repeating: 0x42, count: 3840)
    }
    func latest() throws -> Data? {
        lock.withLock {
            if sent < 3 { sent += 1; return payload }
            let index=sent-3
            guard index < pictures.count, let video, video.detail else { return nil }
            if index==pictures.count-1 && video.codec != 1 {return nil}
            if index>=2 && index<pictures.count-1 && video.codec<3 {return nil}
            sent+=1
            return pictures[index]
        }
    }
    func perform(_ e: Frame) {
        var name = e["kind"] as! String
        if let k = e["code"] as? String { name += " " + k }
        if let b = e["button"] as? Int {
            name += " \(b)"
            let sign = name.hasPrefix("mousedown") ? "+" : "-"
            testMouse.append("\(sign)\(b)x\(e["clicks"] as? Int ?? 0)")
        }
        if name == "text", let value = e["text"] as? String { syntheticText += value }
        if name == "wheel", let dx=e["dx"] as? Double, let dy=e["dy"] as? Double {
            testWheels.append([dx,dy,(e["lines"] as? Bool)==true ? 1 : 0])
        }
        history.append(name)
    }
    func stop() { stopped = true }
}
@main
enum Interop {
    static let loop = "127.0.0.1"
    static func check(_ test: Bool, _ name: String) {
        if !test {
            print("FAIL", name)
            exit(1)
        }
        print("PASS", name)
        fflush(stdout)
    }
    static func trackpad() throws {
        var output=[CGEvent]()
        let target=MacPointer(bounds:.init(x:0,y:0,width:161,height:100),post:{output.append($0)})
        let receiver=InputReceiver(target.accept)
        func accept(_ events:[Frame]) throws { try receiver.accept(JSONSerialization.data(withJSONObject:events)) }
        func pinch(_ values:[Double]) throws {
            let start:Frame=["kind":"gesturestart","x":0.3,"y":0.7]
            let end:Frame=["kind":"gestureend","x":0.3,"y":0.7]
            try accept([start]+values.map { ["kind":"gesturechange","amount":$0,"x":0.3,"y":0.7] as Frame }+[end])
        }
        try accept([["kind":"begin"]])
        try pinch([0.05]); try pinch([0.05])
        check(output.isEmpty, "Mac separate sub-threshold pinches produce no input")
        try pinch([0.05,0.03,0.17,-0.08])
        let presses=output.filter{$0.type == .keyDown}
        check(presses.map{$0.getIntegerValueField(.keyboardEventKeycode)} == [24,24,24,27] &&
            output.count==8 && output.allSatisfy{$0.flags.contains(.maskCommand)},
            "Mac pinch steps keep the remainder and switch direction without drift")
        output.removeAll()
        try accept([["kind":"keydown","code":"MetaRight"],["kind":"keydown","code":"Equal"],
                    ["kind":"mousedown","button":3,"x":0.3,"y":0.7]])
        let held=output.count
        try pinch([0.2])
        try accept([["kind":"mousemove","x":0.6,"y":0.6]])
        check(held==3 && output.count==held+1 && output.last?.type == .otherMouseDragged &&
              output.last?.flags.contains(.maskCommand)==true,
              "Pinching never releases a held zoom key or the simultaneous mouse button")
        receiver.reset()
        check(output.filter{$0.type == .keyUp}.count==1 && output.filter{$0.type == .otherMouseUp}.count==1,
              "Mac mixed input releases physical owners once")
        output.removeAll()
        try accept([["kind":"begin"],["kind":"wheel","pinch":true,"dx":0,"dy":-6,"x":0.4,"y":0.5],
             ["kind":"wheel","dx":15,"dy":4,"x":0.4,"y":0.5],
             ["kind":"wheel","pinch":true,"dx":0,"dy":-6,"x":0.4,"y":0.5]])
        check(output.count==1 && output[0].type == .scrollWheel,
              "Mac ordinary horizontal wheel separates two small touchpad zoom events")
        receiver.reset()
        output.removeAll()
        var client=InputState()
        client.begin(capsLock:false)
        let impulse=client.scroll(dx:1,dy:-2,precise:false)
        check(impulse.first?["lines"] as? Bool == true && impulse.first?["dx"] as? Double == -32 &&
              impulse.first?["dy"] as? Double == 64,"Mac discrete wheel uses 32 units per line in both directions")
        try accept([["kind":"begin"]]+impulse)
        func deltas(_ v:Int64,_ h:Int64)->Bool {
            output.count==1 && output[0].type == .scrollWheel &&
            output[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis1)==v &&
            output[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis2)==h
        }
        check(deltas(-64,32),"Mac receives a two-axis line wheel at the intended size and sign")
        output.removeAll()
        try accept([["kind":"wheel","dx":-693,"dy":390,"x":0.5,"y":0.5,"lines":false]])
        check(deltas(-390,693),"Mac page travel preserves width and height independently")
        output.removeAll()
        let precise=client.scroll(dx:0.25,dy:-0.5,precise:true)
        try accept(precise+precise+precise+precise)
        check(output.count==2 && output[0].getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -1 &&
              output[1].getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 1,
              "Mac fractional movement accumulates per axis without dropping the remainder")
        receiver.reset()
    }
    static func fixture() throws -> Data {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<180 {
            for x in 0..<320 {
                let p = image.bitmapData!.advanced(by: y * image.bytesPerRow + x * 3)
                p[0] = UInt8(x * 200 / 320)
                p[1] = UInt8(y)
                p[2] = 110
            }
        }
        return image.representation(using: .jpeg, properties: [.compressionFactor: 0.78])!
    }
    static func main() throws {
        let args = CommandLine.arguments
        if args[1] == "--key-map" {
            // Exercise the production input ledger and the host's real CGEvent builder.
            // No event is posted. Input-source switching is outside this raw-key check.
            for (id, code) in Physical.names.sorted(by: { $0.key < $1.key }) {
                var sent = InputState()
                sent.begin(capsLock: false)
                var events: [Frame] = [["kind":"begin"]]
                events += sent.key(code, down: true)
                events += sent.key(code, down: false)
                events += sent.end()
                guard events.count == 4, !sent.active else { throw WireFailure.protocolError }
                var output = [CGEvent]()
                let receiver = MacPointer(bounds: .init(x: 0, y: 0, width: 1, height: 1),
                    frontApp: { "com.google.Chrome" }, post: { output.append($0) })
                let target = InputReceiver(receiver.accept)
                try target.accept(JSONSerialization.data(withJSONObject: events))
                let media = Physical.media.first(where: { $0.value == code })?.key
                let source = id < 127 || media != nil
                let nativeKey = code == "Help" ? Int64(kVK_Help)
                    : code == "NumpadClear" ? Int64(kVK_ANSI_KeypadClear)
                    : Int64(Physical.browserKeys[code] ?? UInt16(id))
                let supported = nativeKey < 127 || media != nil
                guard !target.active, output.count == (supported ? 2 : 0) else { throw WireFailure.protocolError }
                if let media {
                    for i in 0..<2 {
                        guard let native = NSEvent(cgEvent: output[i]), native.type == .systemDefined,
                              native.data1 >> 16 == media, (native.data1 >> 8) & 255 == 10 + i
                        else { throw WireFailure.protocolError }
                    }
                } else if supported {
                    let modifier = Physical.sides[UInt16(id)] != nil || id == 57
                    guard output[0].type == (modifier ? .flagsChanged : .keyDown),
                          output[1].type == (modifier ? .flagsChanged : .keyUp),
                          output.allSatisfy({ $0.getIntegerValueField(.keyboardEventKeycode) == nativeKey })
                    else { throw WireFailure.protocolError }
                }
                print("\(id)\t\(code)\t\(source ? 1 : 0)\t\(output.count / 2)")
            }
            return
        }
        let dir = URL(fileURLWithPath: args[2])
        let jpeg = dir.appendingPathComponent("fixture.jpg")
        if args[1] == "mobile" { try Self.mobile(dir, Data(contentsOf:jpeg)); return }
        if args[1] == "fixture" {
            let local="local.example.ts.net"
            let routes=try ServeConfig(Data(#"{"TCP":{"7443":{"HTTPS":true}},"Foreground":{"a":{"TCP":{"443":{"HTTPS":true}},"Web":{"local.example.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:52500/test"}}}}},"b":{"TCP":{"80":{"TCPForward":"127.0.0.1:52501"}}}}}"#.utf8))
            check(!routes.free(7443) && !routes.free(443) && !routes.free(80) && routes.free(8443),
                  "Swift Serve preserves pre-existing foreground and background ports")
            check(routes.owns(443,local,"http://127.0.0.1:52500/test") && routes.owns(80,local,"127.0.0.1:52501")
                && !routes.owns(443,local,"http://127.0.0.1:52500/other"),"Swift Serve requires both the current name and private route")
            let exposed=try ServeConfig(Data(#"{"AllowFunnel":{"local.example.ts.net:443":true}}"#.utf8))
            check(!exposed.free(443) && exposed.free(80),"Swift Serve fails closed on a public port")
            check(
                SystemAudio.pcm(5) == 32767 && SystemAudio.pcm(-1) == -32767 && SystemAudio.pcm(.nan) == 0
                    && SystemAudio.pcm(0.5) == 16384, "macOS signed PCM saturation and rounding")
            let config = MacDesktop.streamConfiguration()
            check(config.capturesAudio && config.excludesCurrentProcessAudio && config.sampleRate == 48000
                && config.channelCount == 2, "Mac captures stereo output for the accepted desktop only, excluding this process")
            try trackpad()
            var phoneEvents = [CGEvent]()
            let phonePointer = MacPointer(bounds:.init(x:0,y:0,width:1,height:1),post:{phoneEvents.append($0)})
            let phone = InputReceiver(phonePointer.accept, browser:true)
            try phone.accept(Data(#"[{"kind":"begin"}]"#.utf8))
            let sample = "한글🙂"
            try phone.accept(JSONSerialization.data(withJSONObject:[["kind":"text", "text":sample]]))
            var decoded = ""
            for (i,e) in phoneEvents.enumerated() {
                guard e.type == (i % 2 == 0 ? .keyDown : .keyUp) else { throw WireFailure.protocolError }
                var units = [UniChar](repeating:0,count:8)
                var n = 0
                e.keyboardGetUnicodeString(maxStringLength:8,actualStringLength:&n,unicodeString:&units)
                if i % 2 == 0 { decoded += String(decoding:units.prefix(n),as:UTF16.self) }
            }
            check(decoded == sample && phoneEvents.count == 6, "Mac mobile text preserves Korean and supplementary Unicode without clipboard events")
            for invalid in [["kind":"keydown","code":"MetaLeft"],["kind":"keydown","code":"BrowserBack"], ["kind":"text","text":"A\nB"],
                ["kind":"text","text":String(repeating:"A",count:129)]] {
                let bytes = try JSONSerialization.data(withJSONObject:[invalid])
                guard (try? phone.accept(bytes)) == nil else { throw WireFailure.protocolError }
            }
            check(phoneEvents.count == 6,"Swift browser input rejects desktop modifiers, control characters and oversized text")
            phoneEvents.removeAll()
            // Intercept the exact events before posting to macOS. Never type into a real app.
            let packets = [String(repeating:"가",count:127), "👩‍💻"+String(repeating:"나",count:123)]
                + Array(repeating:String(repeating:"나",count:128),count:5)
                + [String(repeating:"나",count:126)+"🙂","끝"]
            for part in packets {
                try phone.accept(JSONSerialization.data(withJSONObject:[["kind":"text","text":part]]))
            }
            var longs = [UniChar]()
            for (i,event) in phoneEvents.enumerated() {
                guard event.type == (i % 2 == 0 ? .keyDown : .keyUp) else { throw WireFailure.protocolError }
                var units = [UniChar](repeating:0,count:8), n=0
                event.keyboardGetUnicodeString(maxStringLength:8,actualStringLength:&n,unicodeString:&units)
                if i % 2 == 0 { longs.append(contentsOf:units.prefix(n)) }
            }
            check(longs.count == 1024 && longs.elementsEqual(packets.joined().utf16),
                  "Mac 1024-unit mobile draft reaches the event boundary once in order")
            phone.reset()
            try video(dir)
            let high = CIImage(color:CIColor(red:0.08, green:0.16, blue:0.2))
                .cropped(to:CGRect(x:0, y:0, width:2560, height:1600))
            let quality = try MacDesktop().encode(high)
            guard let decoded = NSBitmapImageRep(data:quality) else { throw WireFailure.protocolError }
            check(decoded.pixelsWide == 2560 && decoded.pixelsHigh == 1600 &&
                quality.withUnsafeBytes { rr_jpeg($0.bindMemory(to:UInt8.self).baseAddress,UInt32(quality.count)) } == 1,
                "Full 2560 by 1600 capture encodes and decodes within the existing limits")
            let data = try fixture()
            try data.write(to: jpeg)
            check(
                data.withUnsafeBytes { rr_jpeg($0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)) }
                    == 1, "Decode limits accept native JPEG")
            try admission(data)
            let drawer = TestDesktop(data)
            let receiver = InputReceiver(drawer.perform)
            for invalid in [
                "[]", #"[{"kind":"keydown","code":"KeyA"}]"#,
                #"[{"kind":"begin"},{"kind":"mousedown","button":1,"x":1.2,"y":0}]"#,
                #"[{"kind":"begin"},{"kind":"mousemove","x":true,"y":0}]"#,
                #"[{"kind":"begin"},{"kind":"keydown","code":"UnknownKey"}]"#,
            ] {
                check((try? receiver.accept(Data(invalid.utf8))) == nil, "Swift rejects invalid or disarmed input")
                receiver.reset()
            }
            var synthetic = [CGEvent]()
            let pointer = MacPointer(
                bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), post: { synthetic.append($0) })
            let route = InputReceiver(pointer.accept)
            try route.accept(
                Data(
                    #"[{"kind":"begin"},{"kind":"keydown","code":"ControlLeft"},{"kind":"keydown","code":"Fn"},{"kind":"keydown","code":"F18"},{"kind":"mousedown","button":0,"x":1,"y":0},{"kind":"mousedown","button":3,"x":1,"y":0},{"kind":"mousedown","button":4,"x":1,"y":0},{"kind":"mousemove","x":0,"y":1},{"kind":"wheel","x":0,"y":1,"dx":-24,"dy":12}]"#
                        .utf8))
            check(
                synthetic.count == 8 && synthetic[2].flags.contains([.maskControl, .maskSecondaryFn]),
                "macOS simultaneous Fn, Control and F18")
            check(
                synthetic.filter({ $0.type == .otherMouseDown }).count == 2,
                "macOS back and forward mouse button events")
            check(
                synthetic[6].type == .leftMouseDragged && synthetic[6].location == CGPoint(x: 0, y: 1079),
                "macOS translated drag at edge")
            route.reset()
            check(synthetic.count == 14 && !route.active, "macOS synthetic releases never posted to a real desktop")
            var toggles = 0
            synthetic.removeAll()
            let mac = MacPointer(bounds: .init(x: 0, y: 0, width: 1280, height: 720),
                language: { toggles += 1 }, post: { synthetic.append($0) })
            let keys = InputReceiver(mac.accept)
            try keys.accept(Data(contentsOf: URL(fileURLWithPath:"Tests/keyboard-events.json")))
            check(toggles == 1 && !keys.active, "One authorized semantic Korean switch without desktop input")
            let types = synthetic.filter { $0.type == .keyDown }
            check(types.map { $0.getIntegerValueField(.keyboardEventKeycode) } ==
                [48,48,49,49,2,14,53,126,21], "macOS physical Tab, Space, D, E, Escape, Up and 4 keycodes")
            let flags: [CGEventFlags] = [.maskCommand,.maskAlternate,.maskCommand,.maskControl,
                .maskCommand,.maskAlternate,[.maskControl,.maskShift],.maskSecondaryFn,[.maskCommand,.maskShift]]
            check(zip(types,flags).allSatisfy { $0.flags.contains($1) },
                "Mac host reconstructs system modifiers in the exact order")
            let sides: [UInt64] = [8,32,8,1,16,64,0x2002,0,12]
            check(zip(types, sides).allSatisfy { $0.flags.rawValue & 0x207f == $1 },
                "Left and right Mac modifier bits accompany each chord")
            synthetic.removeAll()
            try keys.accept(Data("""
                [{"kind":"begin"},{"kind":"keydown","code":"ShiftLeft"},{"kind":"keydown","code":"ShiftRight"},
                 {"kind":"keyup","code":"ShiftLeft"},{"kind":"mousedown","button":0,"x":0.3,"y":0.2},
                 {"kind":"end"},{"kind":"begin"},{"kind":"keydown","code":"KeyZ"},{"kind":"end"}]
                """.utf8))
            check(synthetic.count == 8 && synthetic[2].flags.contains(.maskShift) &&
                  synthetic[3].flags.rawValue & 6 == 4 && synthetic[3].type == .leftMouseDown &&
                  synthetic[6].flags.rawValue & 0x207f == 0 && !synthetic[6].flags.contains(.maskShift),
                "Release one Shift, retain the other for click, then reset all sides on disconnect")
            let browserActions=["BrowserBack":kVK_ANSI_LeftBracket,"BrowserForward":kVK_ANSI_RightBracket,
                                "BrowserRefresh":kVK_ANSI_R,"BrowserStop":kVK_Escape]
            for bundle in ["com.apple.Safari","com.google.Chrome","com.microsoft.edgemac","org.mozilla.firefox",
                           "com.apple.TextEdit","com.google.Chrome.Helper",""] {
                var count=0
                let adapter=MacPointer(bounds:.init(x:0,y:0,width:112,height:78),
                    frontApp:{ count+=1;return bundle.isEmpty ? nil:bundle },post:{synthetic.append($0)})
                let remote=InputReceiver(adapter.accept)
                func deliver(_ events:[Frame]) throws {
                    try remote.accept(JSONSerialization.data(withJSONObject:events))
                }
                let allowed=["com.apple.Safari","com.google.Chrome","com.microsoft.edgemac","org.mozilla.firefox"].contains(bundle)
                for (action,key) in browserActions {
                    synthetic.removeAll()
                    let start:Frame=["kind":"begin","caps":true]
                    let down:Frame=["kind":"keydown","code":action]
                    let auto:Frame=["kind":"keydown","code":action,"repeat":true]
                    let up:Frame=["kind":"keyup","code":action]
                    let before=count
                    try deliver([start,down,auto,down,auto])
                    try deliver([up,up,["kind":"end"]])
                    check(!remote.active && count==before+1 && (allowed ?
                          synthetic.map{$0.type} == [.keyDown,.keyUp] && synthetic.allSatisfy{
                             $0.getIntegerValueField(.keyboardEventKeycode)==Int64(key) &&
                             $0.flags.contains(.maskCommand)==(action != "BrowserStop") && $0.flags.contains(.maskAlphaShift)
                          } : synthetic.isEmpty),
                          "Browser action is bounded to one supported foreground pair "+bundle+" "+action)
                    synthetic.removeAll()
                    try deliver([start,["kind":"keydown","code":"Fn"],down,["kind":"keyup","code":"Fn"],auto,up,
                                 ["kind":"keydown","code":"ShiftLeft"],down,up,["kind":"keyup","code":"ShiftLeft"],
                                 ["kind":"mousedown","x":0.1,"y":0.2,"button":4],down,up,["kind":"mouseup","x":0.1,"y":0.2,"button":4],
                                 ["kind":"keydown","code":"KeyR"],down,up,["kind":"end"]])
                    check(count==before+1 && synthetic.count==8 && !remote.active,
                          "No foreground lookup or conversion during a held modifier, button or letter "+action)
                }
            }
            for initial in [false,true] {
                for repeats in [0,1,2,15] {
                    synthetic.removeAll()
                    let lock:Frame = ["kind":"keydown","code":"CapsLock"]
                    let auto:Frame = ["kind":"keydown","code":"CapsLock","repeat":true]
                    var frames:[Frame]=[["kind":"begin","caps":initial],auto,["kind":"keydown","code":"ControlRight"],lock,lock]
                    frames+=Array(repeating:auto,count:repeats)
                    frames += [["kind":"keyup","code":"CapsLock"],auto,["kind":"keydown","code":"KeyA"],
                               ["kind":"keydown","code":"KeyA","repeat":true],["kind":"keyup","code":"KeyA"],
                               ["kind":"keyup","code":"ControlRight"],lock]
                    try keys.accept(JSONSerialization.data(withJSONObject:frames))
                    keys.reset()
                    let letters=synthetic.filter{$0.type == .keyDown}
                    let locks=synthetic.filter{$0.type == .flagsChanged && $0.getIntegerValueField(.keyboardEventKeycode)==57}
                    check(letters.count==2 && letters.allSatisfy{$0.flags.contains(.maskControl) &&
                          $0.flags.contains(.maskAlphaShift) != initial} &&
                          letters[1].getIntegerValueField(.keyboardEventAutorepeat)==1 &&
                          locks.map{$0.flags.contains(.maskAlphaShift)}==[!initial,!initial,initial,initial] && !keys.active,
                          "Mac lock flags, repeated letter, and final release initial=\(initial) repeats=\(repeats)")
                }
            }
            for (alias, primary, native) in [("NumpadClear","NumLock",kVK_ANSI_KeypadClear),("Help","Insert",kVK_Help)] {
                synthetic.removeAll()
                let both: [Frame] = [
                    ["kind":"begin"], ["kind":"keydown","code":alias], ["kind":"keydown","code":primary],
                    ["kind":"keyup","code":alias]
                ]
                try keys.accept(JSONSerialization.data(withJSONObject: both))
                check(synthetic.count == 1 && synthetic[0].type == .keyDown &&
                    synthetic[0].getIntegerValueField(.keyboardEventKeycode) == Int64(native),
                    "One Mac keyDown for overlapping " + alias + " and " + primary)
                keys.reset()
                check(synthetic.count == 2 && synthetic[1].type == .keyUp &&
                    synthetic[1].getIntegerValueField(.keyboardEventKeycode) == Int64(native),
                    "Disconnect releases the final owner of Mac " + alias)
            }
            let kr = KeyboardSource(id:"com.apple.inputmethod.Korean.2SetKorean", languages:["ko"], ascii:false)
            let other = KeyboardSource(id:"com.apple.inputmethod.Korean.3SetKorean", languages:["ko"], ascii:false)
            let abc = KeyboardSource(id:"com.apple.keylayout.ABC", languages:["en"], ascii:true)
            let uk = KeyboardSource(id:"uk", languages:["en-GB"], ascii:true)
            var pair = InputSourcePair()
            check(pair.next(uk, among:[other,kr,abc,uk]) == kr && pair.next(kr, among:[other,kr,abc,uk]) == uk,
                "Korean two-set preferred and original Latin layout restored")
            check(pair.next(other, among:[other,kr,abc]) == abc && pair.next(abc, among:[other,kr,abc]) == other,
                "Preserve the user's selected Korean layout")
            check(pair.next(kr, among:[kr]) == nil && pair.next(abc, among:[abc]) == nil,
                "No switch when required input sources are missing")
            return
        }
        let frame = try Data(contentsOf: jpeg)
        let moving = FileManager.default.fileExists(atPath:dir.appendingPathComponent("avc-0.rrd").path)
        let clipped=FileManager.default.fileExists(atPath:dir.appendingPathComponent("pane-avc-0.rrd").path)
        let names = ["native","pointer"] + (moving ? ["avc-0","avc-1","avc-2"] : [])
            + (clipped ? ["pane-avc-0","pane-avc-1","pane-avc-stop"] : []) + ["native"]
        let pictures = try names.map {try Data(contentsOf:dir.appendingPathComponent($0+".rrd"))}
        if args[1] == "server" {
            let listener = try Wire.listen(on: loop, port: 0)
            try String(listener.ephemeralPort).write(
                to: dir.appendingPathComponent("port"), atomically: true, encoding: .utf8)
            let until = Wire.now + 14
            var client: Wire?
            repeat { client = try? listener.accept().0 } while client == nil && Wire.now < until
            guard let wire = client else { throw WireFailure.timeout }
            let (_, target) = try wire.receive([.connect])
            check(target == Data("test-host".utf8), "Swift sees the selected target")
            let desktop = TestDesktop(frame)
            desktop.pictures=pictures
            do { try Exchange.serve(wire, desktop) } catch { if !desktop.stopped { throw error } }
            let requested = [
                "language", "keydown MetaLeft", "keydown Tab", "keyup Tab",
                "keyup MetaLeft", "keydown AltLeft", "keydown Tab", "keyup Tab",
                "keyup AltLeft", "keydown MetaLeft", "keydown Space", "keyup Space",
                "keyup MetaLeft", "keydown ControlLeft", "keydown Space", "keyup Space",
                "keyup ControlLeft", "keydown MetaRight", "keydown KeyD", "keyup KeyD",
                "keyup MetaRight", "keydown AltRight", "keydown KeyE", "keyup KeyE",
                "keyup AltRight", "keydown ControlRight", "keydown ShiftLeft", "keydown Escape",
                "keyup Escape", "keyup ShiftLeft", "keyup ControlRight", "keydown Fn",
                "keydown ArrowUp", "keyup ArrowUp", "keyup Fn", "keydown MetaLeft",
                "keydown ShiftRight", "keydown Digit4", "keyup Digit4", "keyup ShiftRight",
                "keyup MetaLeft", "end"
            ]
            check(desktop.video?.codec==1 && desktop.video?.clips==true && desktop.video?.showCursor==false,
                  "Swift keeps one cursor and negotiated fallback alongside held inputs")
            check(desktop.history.starts(with: requested), "Swift host receives one Korean switch and all nine system chords")
            check(
                Array(desktop.history.dropFirst(requested.count)) == [
                    "keydown MetaLeft", "keydown KeyC", "mousedown 0", "mousedown 4", "wheel", "mouseup 4",
                    "mouseup 0", "keyup KeyC", "keyup MetaLeft", "end",
                ], "Swift host reverse-order cleanup after abrupt disconnect")
            listener.stop()
        } else {
            let port = UInt16(args[3])!
            let wire = try Wire.connect(from: loop, to: loop, port: port)
            try wire.send(.connect, Data("test-host".utf8))
            _ = try wire.receive([.accepted])
            try wire.send(.input,VideoChannel.request)
            try wire.send(.input,VideoChannel.clipRequest)
            let (_, sound) = try wire.receive([.audio])
            check(sound == Data(repeating: 0x42, count: 3840), "Swift receives exact stereo PCM packet")
            for i in 1...3 {
                let (_, body) = try wire.receive([.picture])
                check(body == frame, "Swift viewer receives exact JPEG \(i)")
                try wire.send(.ack)
            }
            try wire.send(.input, Data(contentsOf: URL(fileURLWithPath: "Tests/keyboard-events.json")))
            let input = try Data(contentsOf: URL(fileURLWithPath: "Tests/events.json"))
            try wire.send(.input, input)
            for (i,expected) in pictures.enumerated() {
                if i==2 { try wire.send(.input,VideoChannel.option("avc")!) }
                if i==pictures.count-1 { try wire.send(.input,VideoChannel.option("image")!) }
                let (_,body) = try wire.receive([.picture])
                check(body==expected,"Swift full-resolution packet "+names[i]+" during held keys and mouse")
                try wire.send(.ack)
            }
            _ = try wire.receive([.idle])
            wire.stop()
            print("PASS Swift sends held inputs and closes while connected")
        }
    }
}
