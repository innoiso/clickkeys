import Foundation

/// The key string is what the application advertises, even on a non-US layout.
/// Only physical keys with a layout-independent name use a virtual key fallback.
public struct Shortcut: Hashable, Sendable {
    public let modifiers: [String]
    public let key: String

    public var caps: [String] { modifiers + [key] }
    public var symbols: String { caps.joined() }
    public var spoken: String { caps.map { Self.names[$0] ?? $0 }.joined(separator: " + ") }

    static let names = [
        "⌘": "Command", "⇧": "Shift", "⌥": "Option", "⌃": "Control", "fn": "Globe",
        "⌫": "Delete", "⌦": "Forward Delete", "⇥": "Tab", "⇤": "Backtab",
        "↩": "Return", "⌤": "Enter", "⎋": "Escape", "⌧": "Clear", "↑": "Up",
        "↓": "Down", "→": "Right", "←": "Left", "↖": "Home", "↘": "End",
        "⇞": "Page Up", "⇟": "Page Down", "🎤": "Dictation"
    ]
    static let order = ["fn", "⌃", "⌥", "⇧", "⌘"]
    static let characterNames: [UInt32: String] = [
        3: "⌤", 8: "⌫", 9: "⇥", 13: "↩", 25: "⇤", 27: "⎋", 28: "←", 29: "→",
        30: "↑", 31: "↓", 32: "Space", 127: "⌫",
        0xf700: "↑", 0xf701: "↓", 0xf702: "←", 0xf703: "→", 0xf727: "Insert",
        0xf728: "⌦", 0xf729: "↖", 0xf72b: "↘", 0xf72c: "⇞", 0xf72d: "⇟",
        0xf739: "⌧", 0xf746: "Help"
    ]
    static let glyphNames = [
        2: "⇥", 3: "⇤", 4: "⌤", 9: "Space", 10: "⌦", 11: "↩", 12: "↩",
        13: "↩", 23: "⌫", 27: "⎋", 28: "⌧", 98: "⇞", 100: "←", 101: "→",
        102: "↖", 103: "Help", 104: "↑", 105: "↘", 106: "↓", 107: "⇟"
    ]
    static let virtualKeys = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 71: "⌧", 76: "⌤",
        114: "Help", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20"
    ]

    public static func menu(character: String?, modifiers: Int?, glyph: Int? = nil,
                            virtualKey: Int? = nil) -> Shortcut? {
        guard let flags = modifiers, flags >= 0, flags & ~31 == 0 else { return nil }
        var parts: [String] = []
        if flags & 16 != 0 { parts.append("fn") }
        if flags & 4 != 0 { parts.append("⌃") }
        if flags & 2 != 0 { parts.append("⌥") }
        if flags & 1 != 0 { parts.append("⇧") }
        // In AXMenuItemCmdModifiers the command flag is inverted.
        if flags & 8 == 0 { parts.append("⌘") }
        var name: String?
        if let g = glyph {
            name = glyphNames[g]
            if (111...122).contains(g) { name = "F\(g - 110)" }
            if (135...137).contains(g) { name = "F\(g - 122)" }
            if (143...146).contains(g) { name = "F\(g - 127)" }
        }
        if name == nil, let c = character, c.count == 1, let first = c.unicodeScalars.first {
            name = characterNames[first.value]
            if (0xf704...0xf726).contains(first.value) { name = "F\(first.value - 0xf703)" }
            if name == nil, isPrintable(c) { name = c.uppercased().count == 1 ? c.uppercased() : c }
        }
        if name == nil, let v = virtualKey { name = virtualKeys[v] }
        guard let name, !order.contains(name) else { return nil }
        return Shortcut(modifiers: parts, key: name)
    }

    static func isPrintable(_ string: String) -> Bool {
        string.count == 1 && !string.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .unassigned, .privateUse, .surrogate: return true
            default: return CharacterSet.whitespacesAndNewlines.contains(scalar)
            }
        }
    }

    static let textualModifiers = [
        "meta": "⌘", "command": "⌘", "cmd": "⌘", "super": "⌘", "control": "⌃",
        "ctrl": "⌃", "option": "⌥", "alt": "⌥", "shift": "⇧", "fn": "fn", "globe": "fn"
    ]
    static let textualKeys = [
        "space": "Space", "spacebar": "Space", "esc": "⎋", "escape": "⎋",
        "return": "↩", "enter": "↩", "backspace": "⌫", "delete": "⌦", "tab": "⇥",
        "left": "←", "arrowleft": "←", "right": "→", "arrowright": "→",
        "arrowup": "↑", "up": "↑", "arrowdown": "↓", "down": "↓",
        "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟", "plus": "+",
        "minus": "-", "comma": ",", "period": ".", "insert": "Insert", "help": "Help"
    ]
    public static func parse(_ raw: String, allowBareKey: Bool = false) -> Shortcut? {
        guard raw.count <= 60 else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var mods = Set<String>()
        while !s.isEmpty {
            if let symbol = order.first(where: { s.hasPrefix($0) && $0 != "fn" }) {
                guard mods.insert(symbol).inserted else { return nil }
                s.removeFirst()
            } else if let word = s.split(whereSeparator: { $0 == "+" || $0 == "-" || $0 == " " }).first,
                      s.hasPrefix(word), let symbol = textualModifiers[String(word)], s.count > word.count {
                guard mods.insert(symbol).inserted else { return nil }
                s.removeFirst(word.count)
            } else if s.hasPrefix("fn"), s.count > 2 {
                guard mods.insert("fn").inserted else { return nil }
                s.removeFirst(2)
            } else { break }
            s = s.trimmingCharacters(in: .whitespaces)
            if s.count > 1 && (s.first == "+" || s.first == "-") {
                s.removeFirst()
                s = s.trimmingCharacters(in: .whitespaces)
            }
        }
        let key: String
        if let special = textualKeys[s] { key = special }
        else if s.hasPrefix("f"), let number = Int(s.dropFirst()), (1...35).contains(number) {
            key = "F\(number)"
        } else if isPrintable(s), !order.contains(s) { key = s.uppercased().count == 1 ? s.uppercased() : s }
        else { return nil }
        guard allowBareKey || !mods.isEmpty || (key.first == "F" && key.count > 1) else { return nil }
        return Shortcut(modifiers: order.filter(mods.contains), key: key)
    }

    /// Accept only a discrete shortcut in a help string, never an arbitrary substring of a label.
    public static func annotation(_ raw: String) -> (label: String, shortcut: Shortcut)? {
        guard raw.count <= 160 else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.last == ")", let left = s.lastIndex(of: "("),
           let keys = parse(String(s[s.index(after: left)..<s.index(before: s.endIndex)])) {
            return (String(s[..<left]).trimmingCharacters(in: .whitespaces), keys)
        }
        if let start = s.firstIndex(where: { "⌘⌃⌥⇧".contains($0) }),
           let keys = parse(String(s[start...])) {
            return (String(s[..<start]).trimmingCharacters(in: .whitespaces), keys)
        }
        if let shortcut = parse(s) { return ("", shortcut) }
        return nil
    }
}
