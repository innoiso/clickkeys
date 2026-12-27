import Foundation

/// The installed ChatGPT build uses a preset for the two numbered groups,
/// independently of per-command overrides. It defaults to Command for tabs.
public struct ChatGPTBindings: Sendable {
    public static let bundleID = "com.openai.codex"
    public enum Preset: String, CaseIterable, Sendable {
        case automatic, tabs, sidebar
    }
    public enum Action: String, Sendable {
        case dot = "Open My Dot"
        case tabs = "Show Tabs"
        case hideTabs = "Hide Tabs"
        case back = "Back"
        case forward = "Forward"
    }

    /// Custom names require sidebar context. Don't match conversation titles.
    public static func action(labels: [String], role: String, classes: [String],
                              dotNames: [String] = []) -> Action? {
        guard role == "AXLink" || Matcher.buttons.contains(role), !ChatSidebar.isThread(role, classes:classes)
        else { return nil }
        let sidebar = classes.contains("sidebar-item") || classes.contains { $0.lowercased().contains("orbit") }
        for raw in labels {
            let key = Text.normalized(Shortcut.annotation(raw)?.label ?? raw)
            switch key {
            case "open my dot", "open your dot", "your dot", "my dot": return .dot
            case "show tabs": return .tabs
            case "hide tabs": return .hideTabs
            case "back", "go back", "navigate back": if role != "AXLink" { return .back }
            case "forward", "go forward", "navigate forward": if role != "AXLink" { return .forward }
            case "enter split view" where classes.contains("shell-header-controls"): return .tabs
            default: break
            }
            if sidebar {
                if ["dot","open dot"].contains(key) { return .dot }
                for rawName in dotNames {
                    let name = Text.normalized(rawName)
                    if key == name || key == "open " + name || key.hasPrefix(name + ", ") ||
                        key.hasPrefix(name + " · ") || key.hasPrefix(name + " (") { return .dot }
                }
            }
            for (label,action) in [("show tabs",Action.tabs),("hide tabs",Action.hideTabs)] {
                if key.hasPrefix(label + ", ") || key.hasPrefix(label + " (") { return action }
            }
        }
        return nil
    }

    public let effective: Preset
    private let overrides: [String: Shortcut]
    private let changed: Set<String>
    private let claimed: Set<Shortcut>
    private static let ids: [String: String] = {
        var result = ["Open My Dot":"openOrbit", "Show Tabs":"stepWorkspaceLayout", "Hide Tabs":"stepWorkspaceLayout"]
        for slot in 1...9 {
            result["Go to Chat \(slot)"] = "thread\(slot)"
            result["Focus Tab \(slot)"] = "focusTab\(slot)"
            if slot <= 6 { result["Go to Recent Chat \(slot)"] = "recentThread\(slot)" }
        }
        return result
    }()

    // Read just the setting of interest. Ignore identically named keys in
    // project, plugin and other configuration sections.
    private static func configuredPreset(_ text: String) -> Preset? {
        var section = ""
        let name = "primary-number-shortcut-target"
        let quotes = CharacterSet(charactersIn: "\"'")
        for line in text.split(whereSeparator: \.isNewline) {
            let value = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("[") {
                section = value
                continue
            }
            guard value.contains(name), let equals = value.firstIndex(of: "=") else { continue }
            let key = value[..<equals].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: quotes)
            guard (section == "[desktop]" && key == name) ||
                  (section.isEmpty && key == "desktop." + name) else { continue }
            let raw = value[value.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if raw == "\"sidebar\"" || raw == "'sidebar'" { return .sidebar }
            if raw == "\"tabs\"" || raw == "'tabs'" { return .tabs }
        }
        return nil
    }

    public init(mode: Preset = .automatic, desktopConfig: String = "", keybindings: Data? = nil) {
        effective = mode == .automatic ? Self.configuredPreset(desktopConfig) ?? .tabs : mode
        let ids = Set(Self.ids.values)
        var changed = Set<String>()
        var blocked = Set<String>()
        var replacements = [String: Shortcut]()
        var claimed = Set<Shortcut>()
        if let data = keybindings, let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
            for row in rows {
                guard let id = row["command"] as? String, let value = row["key"] else { continue }
                if ids.contains(id) { changed.insert(id) }
                if value is NSNull { blocked.insert(id); continue }
                guard let raw = value as? String else { continue }
                let spelling = raw.lowercased()
                    .replacingOccurrences(of: "cmdorctrl+", with: "command+")
                    .replacingOccurrences(of: "commandorcontrol+", with: "command+")
                guard let key = Shortcut.parse(spelling, allowBareKey: true) else { continue }
                claimed.insert(key)
                if ids.contains(id), replacements[id] == nil { replacements[id] = key }
            }
        }
        self.claimed = claimed
        self.changed = changed
        self.overrides = replacements.filter { !blocked.contains($0.key) }
    }

    /// Rebuild the non-menu actions. Preserve live menu bindings
    /// and restore unbound slots when the user resets a ChatGPT preference.
    public func applying(to app: AppIndex, defaults: AppIndex) -> AppIndex {
        guard app.id == Self.bundleID, defaults.id == app.id else { return app }
        var list = app.commands.filter { command in
            Self.ids[command.title] == nil || (command.origin != .standard && command.origin != .configured)
        }
        let fromMenu = Set(list.map { Text.normalized($0.title) })
        for row in defaults.commands {
            guard row.origin == .standard, let id = Self.ids[row.title],
                  !fromMenu.contains(Text.normalized(row.title)) else { continue }
            let key: Shortcut
            if changed.contains(id) {
                // A null override disables the action. Unsupported key chords
                // also suppress the default instead of showing stale advice.
                guard let custom = overrides[id] else { continue }
                key = custom
            } else {
                if effective == .sidebar, id.hasPrefix("thread") || id.hasPrefix("focusTab") {
                    key = Shortcut(modifiers: [id.hasPrefix("thread") ? "⌘" : "⌃"], key: row.shortcut.key)
                } else {
                    key = row.shortcut
                }
                guard !claimed.contains(key) else { continue }
            }
            let origin: Origin = changed.contains(id) || row.shortcut != key ? .configured : .standard
            list.append(Command(row.title, row.menu, key, origin: origin))
        }
        return AppIndex(id: app.id, name: app.name, commands: list, live: app.live)
    }
}

/// A title-free view of the sidebar. The accessibility tree includes clipped
/// rows above the scroll position. They keep their numbers while scrolling.
public enum ChatSidebar {
    /// ChatGPT also renders the personal Dot as an unnamed launcher in the
    /// header's single-item list. Chat rows live in deeper section lists.
    public static func isDotLauncher(parents: [String], listItems: Int) -> Bool {
        listItems == 1 && parents == ["AXGroup", "AXList", "AXGroup", "AXLandmarkNavigation"]
    }

    public static func isThread(_ role: String, classes: [String]) -> Bool {
        (role == "AXButton" || role == "AXLink") &&
        classes.contains("sidebar-item") &&
        classes.contains { $0.contains("app-action-sidebar-thread-selected") }
    }

    public enum Node<Item> {
        case container([Item]), thread, other
    }

    /// Follow accessible document order across expanded sections. The first
    /// nine rows are numbered. Never descend into a row's own action buttons.
    public static func number<Item>(of wanted: Item, in root: Item,
                                    equal: (Item, Item) -> Bool,
                                    describe: (Item) -> Node<Item>?) -> Int? {
        var stack: [(Item, Int)] = [(root, 0)]
        var seen: [Item] = []
        var visited = 0
        while let (item, depth) = stack.popLast() {
            visited += 1
            guard visited <= 240, depth < 22, let node = describe(item) else { return nil }
            switch node {
            case .thread:
                if seen.contains(where: { equal($0, item) }) { continue }
                seen.append(item)
                if equal(item, wanted) { return seen.count }
                if seen.count == 9 { return nil }
            case .container(let children):
                for child in children.prefix(240).reversed() { stack.append((child, depth + 1)) }
            case .other:
                break
            }
        }
        return nil
    }
}
