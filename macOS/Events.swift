import AppKit
import WebKit
import Carbon

extension Client {
    func takeCommandKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard commandMode, input.active, ready, !closing, !sleeping, !screenLocked, destination != nil,
              web != nil, NSApp.isActive, window.isKeyWindow, window.attachedSheet == nil,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
              !IsSecureEventInputEnabled(), ProcessInfo.processInfo.systemUptime - heartbeat < 3 else {
            if input.active { detach() }
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard let id = UInt16(exactly: code), Physical.codes[id] != nil else { return false }
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        return physicalKey(id, type == .flagsChanged ? .flagsChanged : type == .keyDown ? .keyDown : .keyUp,
                           flags, repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }
    func physicalKey(_ id: UInt16, _ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags,
                     repeated: Bool) -> Bool {
        if type != .flagsChanged {
            if heldLocal.contains(id) {
                if type == .keyUp { heldLocal.remove(id) }
                return true
            }
            if type == .keyDown, Physical.hotkey(id, flags) != nil {
                if !repeated {
                    toggle()
                    heldLocal.insert(id)
                }
                return true
            }
        }
        guard input.active, ready, let code = Physical.codes[id] else { return false }
        if type == .flagsChanged {
            if id == 57 {
                send(input.lock(flags.contains(.capsLock)))
            } else if Physical.sides[id] != nil {
                let pressed = Physical.sideIsDown(id, flags, held: input.held(id))
                send(input.key(code, down: pressed))
            } else {
                return false
            }
        } else {
            send(input.key(code, down: type == .keyDown, repeated: type == .keyDown && repeated))
        }
        return true
    }
    func consume(_ e: NSEvent) -> Bool {
        guard destination != nil, let w = web, !closing else { return false }
        #if TESTING
            guard testMode || (window.isKeyWindow && NSApp.isActive) else {
                return false
            }
        #else
            guard window.isKeyWindow, NSApp.isActive else { return false }
        #endif
        guard e.window == nil || e.window === window else { return false }
        guard ready, !sleeping, !screenLocked, window.attachedSheet == nil,
              ProcessInfo.processInfo.systemUptime - heartbeat < 3,
              testMode || !IsSecureEventInputEnabled() else {
            if input.active { detach() }
            return false
        }
        if e.type == .keyDown || e.type == .keyUp || e.type == .flagsChanged {
            let id = e.keyCode
            if !commandMode && destination?.peer != nil && !heldLocal.contains(id) {
                // Let the Mac handle window management and local app switching in ordinary mode.
                if e.type != .flagsChanged, e.modifierFlags.contains(.command),
                   [12, 13, 4, 46, 48, 49, 50].contains(id) || (id == 3 && e.modifierFlags.contains(.control)) {
                    if input.active { detach() }
                    return false
                }
                if !input.active && e.type != .keyUp && Physical.codes[id] != nil
                    && Physical.hotkey(id, e.modifierFlags) == nil {
                    beginOrdinaryInput(previousCaps: id == 57 ? !e.modifierFlags.contains(.capsLock) : nil)
                }
            }
            return physicalKey(id, e.type, e.modifierFlags, repeated: e.type == .keyDown && e.isARepeat)
        }
        switch e.type {
        case .systemDefined:
            if commandMode && input.active, e.subtype.rawValue == 8, let code = Physical.media[(e.data1 >> 16) & 65535] {
                let phase = (e.data1 >> 8) & 255
                if phase == 10 || phase == 11 {
                    send(input.key(code, down: phase == 10, repeated: e.data1 & 1 != 0))
                    return true
                }
            }
            return false
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved, .magnify, .scrollWheel:
            return pointer(e, w)
        default: return false
        }
    }
    func pointer(_ e: NSEvent, _ w: WKWebView) -> Bool {
        let p = w.convert(e.locationInWindow, from: nil)
        let isMove = [NSEvent.EventType.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            .contains(e.type)
        let down = [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(e.type)
        let up = [NSEvent.EventType.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(e.type)
        let lock = capture.mouseLocked
        if !lock && !w.bounds.contains(p) {
            if down {
                if !input.keys.isEmpty || !input.buttons.isEmpty { detach() }
                return false
            }
            if input.buttons.isEmpty && extra.isEmpty { return false }
        }
        if !input.active && !up { beginOrdinaryInput() }
        guard input.active else { return false }
        let width = max(1, w.bounds.width - 1)
        let height = max(1, w.bounds.height - 1)
        var frames = [Frame]()
        if lock {
            if isMove { frames = input.move(input.x + e.deltaX / width, input.y + e.deltaY / height) }
        } else {
            let y = w.isFlipped ? p.y : w.bounds.height - p.y
            let position = input.move(p.x / width, y / height)
            if isMove { frames = position }
        }
        if down || up {
            let button = Physical.browserButton(e.buttonNumber)
            if button < 5 {
                frames += input.button(button, down: down, clicks: e.clickCount)
            } else if (5...9).contains(button)
                && (UserDefaults.standard.bool(forKey: "extraButtons") || extra.contains(button))
            {
                if down { extra.insert(button) } else { extra.remove(button) }
                frames += input.key("F" + String(button + 8), down: down, source: button)
            }
        } else if e.type == .scrollWheel {
            frames += input.scroll(
                dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas)
        } else if e.type == .magnify {
            if e.phase.contains(.began) { frames.append(input.point("gesturestart")) }
            if e.magnification != 0 {
                var frame = input.point("gesturechange")
                frame["amount"] = e.magnification
                frames.append(frame)
            }
            if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                frames.append(input.point("gestureend"))
            }
        }
        send(frames)
        return true
    }
}
