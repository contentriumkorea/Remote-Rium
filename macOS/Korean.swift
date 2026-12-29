import Carbon
import Foundation

// Select only an input source already enabled by the host user. No preference
// files, shortcut assignments, pasted text or clipboard access are involved.
struct KeyboardSource: Equatable {
    let id: String
    let languages: [String]
    let ascii: Bool
    var korean: Bool {
        languages.contains { $0 == "ko" || $0.hasPrefix("ko-") } ||
            id.hasPrefix("com.apple.inputmethod.Korean.")
    }
    var english: Bool {
        !korean && (languages.contains { $0 == "en" || $0.hasPrefix("en-") } ||
            id == "com.apple.keylayout.ABC" || id == "com.apple.keylayout.US")
    }
}

struct InputSourcePair {
    private var lastKorean = "", lastLatin = ""
    mutating func next(_ source: KeyboardSource, among list: [KeyboardSource]) -> KeyboardSource? {
        let korean = list.filter(\.korean)
        let latin = list.filter { !$0.korean && ($0.english || $0.ascii) }
        guard !korean.isEmpty, !latin.isEmpty else { return nil }
        if source.korean {
            lastKorean = source.id
            return latin.first { $0.id == lastLatin } ?? latin.first(where: \.english) ?? latin.first
        }
        if source.english || source.ascii { lastLatin = source.id }
        return korean.first { $0.id == lastKorean }
            ?? korean.first { $0.id.hasSuffix(".2SetKorean") } ?? korean.first
    }
}

final class KoreanInput {
    private var pair = InputSourcePair()
    private static func describe(_ source: TISInputSource) -> KeyboardSource? {
        func property(_ name: CFString) -> AnyObject? {
            guard let ref = TISGetInputSourceProperty(source, name) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(ref).takeUnretainedValue()
        }
        guard let id = property(kTISPropertyInputSourceID) as? String else { return nil }
        return KeyboardSource(
            id: id, languages: property(kTISPropertyInputSourceLanguages) as? [String] ?? [],
            ascii: (property(kTISPropertyInputSourceIsASCIICapable) as? Bool) == true)
    }
    private static func enabled() -> [(TISInputSource, KeyboardSource)] {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
            kTISPropertyInputSourceIsEnabled as String: true,
        ]
        guard let sources = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue()
            as? [TISInputSource] else { return [] }
        return sources.compactMap { source in
            guard let info = describe(source) else { return nil }
            return (source, info)
        }
    }
    static func configured() -> Bool {
        let values = enabled().map { $0.1 }
        return values.contains(where: \.korean) && values.contains { !$0.korean && ($0.english || $0.ascii) }
    }
    func toggle() {
        let expires = ProcessInfo.processInfo.systemUptime + 0.4
        let action = { [self] in
            guard ProcessInfo.processInfo.systemUptime < expires, !IsSecureEventInputEnabled(),
                let active = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
                let current = Self.describe(active)
            else { return }
            let choices = Self.enabled()
            guard let target = self.pair.next(current, among: choices.map { $0.1 }),
                let source = choices.first(where: { $0.1.id == target.id })?.0
            else { return }
            _ = TISSelectInputSource(source)
        }
        // HIToolbox runs on the main thread. Keep the input sequence ordered.
        if Thread.isMainThread { action() } else { DispatchQueue.main.sync(execute: action) }
    }
}
