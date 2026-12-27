import Foundation
import CoreGraphics
import CryptoKit

/// Choices identify library entries, never a history of keys pressed.
/// Don't put live menu labels in UserDefaults.
public struct ConfirmationSettings: Equatable {
    public enum Scope: String, CaseIterable {
        case off, selected, chatGPT, all
        public var label: String {
            switch self {
            case .off: return "Off"
            case .selected: return "Selected shortcuts"
            case .chatGPT: return "All ChatGPT shortcuts"
            case .all: return "All supported apps"
            }
        }
    }

    public enum Position: String, CaseIterable {
        case topRight, bottom, pointer
        public var label: String {
            switch self {
            case .topRight: return "Top right"
            case .bottom: return "Bottom center"
            case .pointer: return "Near the pointer"
            }
        }
    }
    public static let durations: [TimeInterval] = [0.5, 0.7, 1.2, 2]
    public static let myDot = identifier(ChatGPTBindings.bundleID, Text.normalized(ChatGPTBindings.Action.dot.rawValue))
    public var scope: Scope = .selected
    public var selected: Set<String> = [myDot]
    public var duration: TimeInterval = 0.7
    public var position: Position = .topRight

    public init() {}
    public init(defaults: UserDefaults) {
        if let name = defaults.string(forKey: "confirmationScope") {
            scope = Scope(rawValue: name) ?? .off
        }
        if let choices = defaults.stringArray(forKey: "confirmationActions") { selected = Set(choices) }
        let stored = defaults.double(forKey: "confirmationDuration")
        if Self.durations.contains(stored) { duration = stored }
        position = Position(rawValue: defaults.string(forKey: "confirmationPosition") ?? "") ?? .topRight
    }
    public func save(to defaults: UserDefaults) {
        defaults.set(scope.rawValue, forKey: "confirmationScope")
        defaults.set(selected.sorted(), forKey: "confirmationActions")
        defaults.set(duration, forKey: "confirmationDuration")
        defaults.set(position.rawValue, forKey: "confirmationPosition")
    }

    private static func identifier(_ app: String, _ action: String) -> String {
        app + "\t" + Data(SHA256.hash(data: Data(action.utf8))).base64EncodedString()
    }
    public static func actionID(appID: String, command: Command) -> String {
        let title = Text.normalized(displayCommand(command, in: appID).title)
        // These ChatGPT actions have stable, known identities even when the
        // user changes a key or swaps the numbered chat and tab shortcuts.
        if appID == ChatGPTBindings.bundleID &&
            (["open my dot","show or hide tabs"].contains(title) || title.hasPrefix("go to chat ") ||
             title.hasPrefix("go to recent chat ") || title.hasPrefix("focus tab ")) {
            return identifier(appID, title)
        }
        return identifier(appID, title + "\t" + command.shortcut.symbols)
    }

    public func enabled(in id: String, muted: Set<String> = []) -> Bool {
        guard !muted.contains(id), !AppPolicy.isPrivate(id) else { return false }
        switch scope {
        case .off: return false
        case .selected: return selected.contains { $0.hasPrefix(id + "\t") }
        case .chatGPT: return id == ChatGPTBindings.bundleID
        case .all: return true
        }
    }

    public static func displayCommand(_ command: Command, in appID: String) -> Command {
        guard appID == ChatGPTBindings.bundleID, ["Show Tabs", "Hide Tabs"].contains(command.title)
        else { return command }
        return Command("Show or Hide Tabs", command.menu, command.shortcut, origin: command.origin)
    }
}

/// Precompute a reverse map from advertised shortcuts to hardware codes with
/// the current keyboard layout. No character translation on incoming events.
public struct ConfirmationKeys {
    private struct Position: Hashable {
        let code: UInt16
        let shifted: Bool
    }
    private var positions: [String: Set<Position>] = [:]
    private static let flags: [String: CGEventFlags] = [
        "⌘": .maskCommand, "⌃": .maskControl, "⌥": .maskAlternate,
        "⇧": .maskShift, "fn": .maskSecondaryFn
    ]
    public init() {
        for (code, name) in Shortcut.virtualKeys {
            positions[name] = [Position(code: UInt16(code), shifted: false)]
        }
        positions["⇤"] = [Position(code: 48, shifted: true)]
    }
    public mutating func add(code: UInt16, normal: String, shifted: String) {
        guard Shortcut.virtualKeys[Int(code)] == nil else { return }
        for (key, shift) in [(normal, false), (shifted, true)] where Shortcut.isPrintable(key) {
            let name = key.uppercased().count == 1 ? key.uppercased() : key
            if shift && name == normal.uppercased() { continue }
            positions[name, default: []].insert(Position(code: code, shifted: shift))
        }
    }

    fileprivate struct Chord: Hashable {
        let code: UInt16
        let bits: UInt64
        init(_ code: UInt16, _ flags: CGEventFlags) {
            // macOS may add the Fn bit to normal function and navigation keys.
            // Caps Lock, keypad and device-specific flags are not part of a chord.
            var relevant = Self.modifiers
            if Self.implicitFn.contains(code) { relevant.remove(.maskSecondaryFn) }
            self.code = code
            bits = flags.intersection(relevant).rawValue
        }
        static let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
        static let arrows: ClosedRange<UInt16> = 123...126
        static let implicitFn: Set<UInt16> = Set(Shortcut.virtualKeys.compactMap { code, key in
            key.hasPrefix("F") || ["↖","↘","⇞","⇟","⌦","Help"].contains(key) ? UInt16(code) : nil
        })
    }

    fileprivate func chords(_ keys: Shortcut) -> [Chord] {
        guard let codes = positions[keys.key] else { return [] }
        var flags = CGEventFlags()
        for label in keys.modifiers {
            guard let flag = Self.flags[label] else { return [] }
            flags.insert(flag)
        }
        // Never make an unmodified or Shift-only printable key into a shortcut.
        let functionKey = keys.key.hasPrefix("F") && Int(keys.key.dropFirst()) != nil
        guard functionKey || !flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty
        else { return [] }
        return codes.map { Chord($0.code, $0.shifted ? flags.union(.maskShift) : flags) }
    }
}

public struct ConfirmationTable {
    private var bindings: [ConfirmationKeys.Chord: Command] = [:]
    private var prefixes = Set<UInt64>()
    public var isEmpty: Bool { bindings.isEmpty }
    public var commands: Set<Command> { Set(bindings.values) }
    public init(app: AppIndex, settings: ConfirmationSettings, keys: ConfirmationKeys, muted: Set<String> = []) {
        guard settings.enabled(in: app.id, muted: muted) else { return }
        var conflicts = Set<ConfirmationKeys.Chord>()
        for item in app.commands {
            let command = ConfirmationSettings.displayCommand(item, in: app.id)
            for chord in keys.chords(item.shortcut) {
                if let other = bindings[chord], Text.normalized(other.title) != Text.normalized(command.title) {
                    conflicts.insert(chord)
                } else {
                    bindings[chord] = command
                }
            }
        }
        // Multiple menu contexts may bind the same keys. Don't guess which
        // command will run or ask the target app to resolve it on the hot path.
        for chord in conflicts { bindings.removeValue(forKey: chord) }
        if settings.scope == .selected {
            bindings = bindings.filter {
                settings.selected.contains(ConfirmationSettings.actionID(appID: app.id, command: $0.value))
            }
        }
        for chord in bindings.keys {
            prefixes.insert(chord.bits)
            if ConfirmationKeys.Chord.implicitFn.contains(chord.code) || ConfirmationKeys.Chord.arrows.contains(chord.code) {
                prefixes.insert(chord.bits | CGEventFlags.maskSecondaryFn.rawValue)
            }
        }
    }

    public func accepts(_ flags: CGEventFlags) -> Bool {
        prefixes.contains(flags.intersection(ConfirmationKeys.Chord.modifiers).rawValue)
    }

    public func match(code: UInt16, flags: CGEventFlags, isRepeat: Bool,
                      fnHeld: @autoclosure () -> Bool = false) -> Command? {
        guard !isRepeat else { return nil }
        var effective = flags
        // Arrow events can carry a synthetic Fn bit. Only check the actual
        // modifier for arrows, where Fn+Control+Right differs from Control+Right.
        if ConfirmationKeys.Chord.arrows.contains(code), flags.contains(.maskSecondaryFn), !fnHeld() {
            effective.remove(.maskSecondaryFn)
        }
        return bindings[ConfirmationKeys.Chord(code, effective)]
    }
}
