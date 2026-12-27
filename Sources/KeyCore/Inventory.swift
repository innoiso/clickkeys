import Foundation

public enum Origin: String, Sendable {
    case menu = "App menu"
    case bundled = "Bundled menu"
    case standard = "Default binding"
    case configured = "Shortcut settings"
    case control = "On this control"
}

public struct Command: Hashable, Sendable {
    public let title: String
    public let menu: String
    public let shortcut: Shortcut
    public let origin: Origin

    public init(_ title: String, _ menu: String, _ shortcut: Shortcut, origin: Origin = .menu) {
        self.title = title
        self.menu = menu
        self.shortcut = shortcut
        self.origin = origin
    }

    public var signature: String { title + "\t" + menu + "\t" + shortcut.symbols }
    public var accessibilityLabel: String { title + ", " + shortcut.spoken }
}

public enum AppPolicy {
    public static let bundleID = "local.clickkeys.mac"
    public static let browsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "com.openai.atlas"
    ]
    public static func isPrivate(_ id: String) -> Bool {
        let key = id.lowercased()
        if key.isEmpty || key == bundleID || key.hasPrefix("com.google.chrome.app.") { return true }
        let privateIDs = [
            "com.apple.passwords", "com.apple.keychainaccess", "com.apple.loginwindow",
            "com.apple.securityagent", "com.apple.securityui", "com.apple.systemsettings",
            "com.apple.systempreferences", "com.apple.systemuiserver", "com.apple.controlcenter",
            "com.apple.dock", "com.apple.notificationcenterui", "com.apple.screencaptureui",
            "com.apple.wifi.wifipasspoint", "com.apple.authorizationhost", "com.apple.coreauthui"
        ]
        if privateIDs.contains(key) { return true }
        return ["1password", "onepassword", "bitwarden", "keepass", "agilebits", "lastpass",
                "protonpass", "proton.pass", "dashlane", "enpass", "keepersecurity", "passwordmanager",
                "authenticator", "keepassium"].contains { key.contains($0) }
    }
}

public enum Text {
    public static func normalized(_ label: String) -> String {
        let s = label.replacingOccurrences(of: "…", with: "...")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = s.hasSuffix("...") ? String(s.dropLast(3)) : s
        return cleaned.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // Personal data often appears in undo labels, profiles, and the Window menu.
    // Only stable titles go into the list. The app never persists a live scan.
    public static func commandTitle(_ label: String, path: [String] = []) -> String? {
        let s = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lower = s.lowercased()
        if lower == "undo send" || lower == "undo send…" { return s }
        if lower.hasPrefix("undo ") { return "Undo" }
        if lower.hasPrefix("redo ") { return "Redo" }
        if lower.hasPrefix("new window with profile") { return "New Window" }
        if lower.hasPrefix("new tab with profile") { return "New Tab" }
        if lower.hasPrefix("new folder with “") { return "New Folder with Selection" }
        if lower.hasPrefix("copy “"), lower.hasSuffix(" as pathname") { return "Copy as Pathname" }
        if lower.hasPrefix("slideshow “") { return "Slideshow" }
        if lower.hasPrefix("copy “") { return "Copy" }
        if lower.hasPrefix("quick look “") { return "Quick Look" }
        if lower.hasPrefix("move “"), lower.hasSuffix(" to trash") { return "Move to Trash" }
        if lower.hasPrefix("compress “") { return "Compress" }
        guard s.count <= 80, !s.contains("://"), !s.contains("/Users/"),
              !s.contains("/Volumes/"), !s.contains("@"), !s.hasPrefix("/"),
              !s.hasPrefix("~/"), s.rangeOfCharacter(from: .controlCharacters) == nil,
              s.rangeOfCharacter(from: CharacterSet(charactersIn: "“”«»\"")) == nil else { return nil }
        if path.first?.lowercased() == "window" && path.count == 1 {
            guard !s.contains(" — "), !s.contains(" - "), !s.contains("×"),
                  !s.contains(" – "), !s.contains(" | ") else { return nil }
        }
        return s
    }

    public static let excludedBranches: Set<String> = [
        "apple", "services", "share", "share with", "recent", "recent files", "recent items",
        "open recent", "open recent file", "open with", "recent documents", "open recent project",
        "profiles", "people", "recent folders", "recently closed", "recent tabs", "send to",
        "scripts", "extensions", "favorites bar", "other bookmarks", "recently visited",
        "recently closed tabs", "reading list", "spaces", "devices", "accounts"
    ]
}

public struct AppIndex: Sendable {
    public let id: String
    public let name: String
    public let commands: [Command]
    private let byName: [String: [Command]]
    public let live: Bool

    public init(id: String, name: String, commands: [Command], live: Bool = false) {
        self.id = id
        self.name = name
        self.live = live
        var seen = Set<String>()
        self.commands = commands.filter { seen.insert($0.signature).inserted }
        byName = Dictionary(grouping: self.commands, by: { Text.normalized($0.title) })
    }

    public func lookup(_ label: String) -> Command? {
        let key = Text.normalized(label)
        guard let options = byName[key], let first = options.first else { return nil }
        if options.allSatisfy({ $0.shortcut == first.shortcut }) { return first }
        // Some menus list the same command with and without Option. Avoid
        // guessing between unrelated actions that happen to have one name.
        if Set(options.map(\.menu)).count == 1 {
            let simplest = options.filter { $0.shortcut.modifiers.count == 1 && $0.shortcut.modifiers[0] == "⌘" }
            if simplest.count == 1 && options.allSatisfy({ $0.shortcut.key == simplest[0].shortcut.key }) {
                return simplest[0]
            }
        }
        return nil
    }

    public func resolving(_ labels: [String]) -> Command? {
        for label in labels {
            if let match = lookup(label) { return match }
        }
        return nil
    }
}

public struct StarterLibrary: Sendable {
    public let apps: [String: AppIndex]
    public init(contents: String, configuration: LocalConfiguration = LocalConfiguration()) {
        var groups = [String: [Command]]()
        var names = [String: String]()
        for line in contents.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let row = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard row.count == 6, !AppPolicy.isPrivate(row[0]),
                  let keys = Shortcut.parse(row[4], allowBareKey: true),
                  let title = Text.commandTitle(row[3]) else { continue }
            var menu = row[2]
            if row[0] == ChatGPTBindings.bundleID, title == ChatGPTBindings.Action.dot.rawValue,
               let name = configuration.dotNames.first {
                menu = name + " · " + menu
            }
            groups[row[0], default: []].append(Command(title, menu, keys,
                                                       origin: row[5] == "default" ? .standard : .bundled))
            names[row[0]] = row[1]
        }
        for (id, profile) in configuration.profiles {
            let replaced = Set(profile.commands.map { Text.normalized($0.title) })
            let rest = (groups[id] ?? []).filter { !replaced.contains(Text.normalized($0.title)) }
            groups[id] = rest + profile.commands
            names[id] = profile.name
        }
        apps = Dictionary(uniqueKeysWithValues: groups.map {
            ($0.key, AppIndex(id: $0.key, name: names[$0.key] ?? $0.key, commands: $0.value))
        })
    }
    public func refreshed(id: String, name: String, menu: [Command]) -> AppIndex {
        // A fresh menu replaces the reference list. Keep documented non-menu actions,
        // except where a live command of that name overrides the default.
        let liveNames = Set(menu.map { Text.normalized($0.title) })
        let fallback = apps[id]
        let extras = fallback?.commands.filter {
            $0.origin == .standard && !liveNames.contains(Text.normalized($0.title))
        } ?? []
        return AppIndex(id: id, name: name, commands: menu + extras, live: true)
    }
}

public struct SearchRow {
    public let appID: String
    public let appName: String
    public let command: Command
    public let searchable: String

    public init(app: AppIndex, command: Command) {
        appID = app.id
        appName = app.name
        self.command = command
        let keys = command.shortcut
        searchable = [appName, command.title, command.menu, keys.symbols, keys.spoken,
                      keys.spoken.replacingOccurrences(of: " + ", with: "")].joined(separator: " ").lowercased()
    }
    public static func terms(_ search: String) -> [String] {
        search.lowercased().replacingOccurrences(of: "cmd", with: "command")
            .replacingOccurrences(of: "ctrl", with: "control")
            .replacingOccurrences(of: "alt+", with: "option+")
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }
    public func matches(_ terms: [String]) -> Bool {
        terms.allSatisfy { term in
            if searchable.contains(term) { return true }
            guard let shortcut = Shortcut.parse(term) else { return false }
            return command.shortcut == shortcut
        }
    }
}
