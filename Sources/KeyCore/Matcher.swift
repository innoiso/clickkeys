import Foundation

public struct ClickTarget: Sendable {
    public var role: String
    public var subrole: String
    public var labels: [String]
    public var keyShortcuts: String?
    public var direct: Shortcut?
    public var insideWeb: Bool
    public var enabled: Bool
    public var tabNumber: Int?
    public var chatNumber: Int?
    public var chatAction: ChatGPTBindings.Action?

    public init(_ role: String, subrole: String = "", labels: [String] = [],
                keyShortcuts: String? = nil, direct: Shortcut? = nil,
                insideWeb: Bool = false, enabled: Bool = true, tabNumber: Int? = nil,
                chatNumber: Int? = nil, chatAction: ChatGPTBindings.Action? = nil) {
        self.role = role
        self.subrole = subrole
        self.labels = labels
        self.keyShortcuts = keyShortcuts
        self.direct = direct
        self.insideWeb = insideWeb
        self.enabled = enabled
        self.tabNumber = tabNumber
        self.chatNumber = chatNumber
        self.chatAction = chatAction
    }
}

public enum Matcher {
    public static let buttons: Set<String> = [
        "AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton",
        "AXToolbarItem", "AXSwitch", "AXDisclosureTriangle", "AXTab", "AXToggle"
    ]
    public static let fields: Set<String> = ["AXTextField", "AXComboBox", "AXSearchField"]
    static let generic: Set<String> = [
        "close", "left", "right", "top", "bottom", "center", "size", "name", "date",
        "text", "kind", "tags", "line", "note", "hidden", "up", "down", "next", "previous",
        "zoom", "stop", "start", "more", "open", "show", "hide", "clear", "view", "edit"
    ]
    static let commonAliases = [
        "go back": ["Back"], "go forward": ["Forward"], "navigate back": ["Back"],
        "navigate forward": ["Forward"], "add tab": ["New Tab"], "open a new tab": ["New Tab"],
        "open new tab": ["New Tab"], "open a new window": ["New Window"],
        "go to settings": ["Settings", "Preferences"], "preferences": ["Settings"],
        "show sidebar": ["Toggle Sidebar", "Show or Hide Sidebar"],
        "hide sidebar": ["Toggle Sidebar", "Show or Hide Sidebar"],
        "toggle sidebar": ["Show Sidebar", "Hide Sidebar", "Show or Hide Sidebar"],
        "expand sidebar": ["Show Sidebar", "Toggle Sidebar"],
        "collapse sidebar": ["Hide Sidebar", "Toggle Sidebar"],
        "show bookmarks bar": ["Always Show Bookmarks Bar"],
        "hide bookmarks bar": ["Always Show Bookmarks Bar"],
        "show downloads": ["Downloads"], "show history": ["Show Full History", "History"],
        "show tab overview": ["Show All Tabs"], "tab overview": ["Show All Tabs"],
        "enter full screen": ["Toggle Full Screen"], "exit full screen": ["Toggle Full Screen"],
        "show inspector": ["Get Info"], "show info": ["Get Info"],
        "print document": ["Print"], "save document": ["Save"]
    ]
    static let browserAliases = [
        "address and search bar": ["Open Location", "Focus Address Bar"],
        "search or enter website name": ["Open Location"],
        "address and search": ["Open Location"], "smart search field": ["Open Location"],
        "address bar": ["Open Location", "Focus Address Bar"], "location bar": ["Open Location"],
        "reload": ["Reload This Page", "Reload Page"], "reload page": ["Reload This Page", "Reload"],
        "reload this page": ["Reload Page", "Reload"],
        "refresh": ["Reload This Page", "Reload Page", "Reload"],
        "bookmark this tab": ["Bookmark This Page", "Add Bookmark"],
        "bookmark this page": ["Bookmark This Tab", "Add Bookmark"],
        "go to homepage": ["Home", "Go to Home Page"], "new tab": ["Open New Tab"],
        "tab search": ["Search Tabs"], "show tab search": ["Search Tabs"]
    ]
    static let scoped: [String: [String: [String]]] = [
        "com.apple.finder": [
            "search": ["Find"], "search finder": ["Find"], "icon view": ["as Icons"],
            "list view": ["as List"], "column view": ["as Columns"], "gallery view": ["as Gallery"],
            "as icons": ["as Icons"], "icon": ["as Icons"], "icons": ["as Icons"],
            "list": ["as List"], "columns": ["as Columns"], "gallery": ["as Gallery"],
            "view as icons": ["as Icons"], "view as list": ["as List"],
            "view as columns": ["as Columns"], "view as gallery": ["as Gallery"],
            "new window": ["New Finder Window"]
        ],
        "com.apple.Preview": [
            "search": ["Find"], "show markup toolbar": ["Hide Markup Toolbar"],
            "hide markup toolbar": ["Show Markup Toolbar"], "rotate counterclockwise": ["Rotate Left"],
            "rotate clockwise": ["Rotate Right"]
        ],
        "com.openai.codex": [
            "new thread": ["New Chat"], "start a new chat": ["New Chat"], "new conversation": ["New Chat"],
            "toggle terminal": ["Open Terminal"], "show terminal": ["Open Terminal"],
            "show navigation panel": ["Toggle navigation panel"], "hide navigation panel": ["Toggle navigation panel"],
            "reload": ["Reload Browser Page"], "reload page": ["Reload Browser Page"]
        ],
        "com.anthropic.claudefordesktop": [
            "new chat": ["New Session"], "new conversation": ["New Session"],
            "search chats": ["Search"], "search sessions": ["Search"],
            "show sidebar": ["Hide Sidebar"], "hide sidebar": ["Show Sidebar"]
        ],
        "com.microsoft.teams2": [
            "new message": ["New Chat"], "start a new chat": ["New Chat"],
            "search messages, files, and more": ["Search"], "filter": ["Open Filter"],
            "mute": ["Toggle Mute"], "unmute": ["Toggle Mute"], "turn mic off": ["Toggle Mute"],
            "turn mic on": ["Toggle Mute"], "turn camera on": ["Toggle Camera"],
            "turn camera off": ["Toggle Camera"], "raise hand": ["Raise or Lower Hand"],
            "lower hand": ["Raise or Lower Hand"], "leave": ["Leave Call"]
        ],
        "com.microsoft.Outlook": [
            "new email": ["New Mail", "New Message"], "new message": ["New Mail"],
            "search": ["Search Current Folder"], "archive this item": ["Archive"],
            "delete this item": ["Delete"], "show sidebar": ["Sidebar"], "hide sidebar": ["Sidebar"],
            "attach": ["Attach File"], "new appointment": ["New Event"]
        ],
        "com.microsoft.VSCode": [
            "explorer": ["Explorer", "Show Explorer"], "source control": ["Source Control"],
            "extensions": ["Extensions"], "run and debug": ["Run and Debug"],
            "toggle primary side bar": ["Appearance › Primary Side Bar", "Primary Side Bar"],
            "toggle panel": ["Panel"]
        ]
    ]

    static func aliases(_ label: String, app: String, profile: LocalConfiguration.Profile?) -> [String] {
        if let command = profile?.aliases[label] { return [command] }
        if let result = scoped[app]?[label] { return result }
        if AppPolicy.browsers.contains(app) {
            if label.hasPrefix("click to go back") || label.hasPrefix("back, click to") { return ["Back"] }
            if label.hasPrefix("click to go forward") || label.hasPrefix("forward, click to") { return ["Forward"] }
            if let result = browserAliases[label] { return result }
        }
        return commonAliases[label] ?? []
    }

    public static func match(_ target: ClickTarget, app: AppIndex,
                             configuration: LocalConfiguration = LocalConfiguration()) -> Command? {
        guard target.enabled, !AppPolicy.isPrivate(app.id), target.subrole != "AXSecureTextField" else { return nil }
        if let slot = target.chatNumber {
            guard app.id == ChatGPTBindings.bundleID, (1...9).contains(slot),
                  target.role == "AXButton" || target.role == "AXLink" else { return nil }
            return app.lookup("Go to Chat \(slot)")
        }
        if let action = target.chatAction {
            guard app.id == ChatGPTBindings.bundleID,
                  buttons.contains(target.role) || target.role == "AXLink",
                  let result = app.lookup(action.rawValue) else { return nil }
            // The button can flip labels between press and release. The
            // command toggles the same right panel in either direction.
            if action == .tabs || action == .hideTabs {
                return Command("Show or Hide Tabs",result.menu,result.shortcut,origin:result.origin)
            }
            return result
        }
        let isMenu = target.role == "AXMenuItem"
        let isField = fields.contains(target.role)
        guard isMenu || isField || buttons.contains(target.role) || target.role == "AXLink" else { return nil }
        let isPage = target.insideWeb && AppPolicy.browsers.contains(app.id)
        let labels = target.labels.filter { !$0.isEmpty && $0.count <= 160 }
        let annotations = labels.compactMap(Shortcut.annotation)
        let label = annotations.first?.label.nonEmpty ?? labels.compactMap { Text.commandTitle($0) }.first
        if let direct = target.direct, isMenu {
            let title = label ?? "Menu command"
            return Command(title, "Menu", direct)
        }
        // ARIA may contain alternative bindings. A bare "Delete" on a tab,
        // for example, is not the action triggered by clicking the tab.
        if !isField {
            let keys = target.keyShortcuts?.split(whereSeparator: \.isWhitespace)
                .compactMap { Shortcut.parse(String($0)) }.first ?? annotations.first?.shortcut
            if let keys {
                let name = label.flatMap { Text.commandTitle($0) }.flatMap { $0.count <= 48 ? $0 : nil }
                return Command(name ?? "Keyboard shortcut", "Control", keys, origin: .control)
            }
        }
        // Never map an arbitrary website's "Back" or "Save" to a browser menu.
        let profile = configuration.profiles[app.id]
        if !isPage, let profile, target.role == "AXLink" {
            for raw in labels {
                let key = Text.normalized(raw)
                if profile.linkLabels.contains(key),
                   let match = app.resolving([key] + aliases(key, app:app.id, profile:profile)) { return match }
            }
        }
        guard !isPage, target.role != "AXLink" else { return nil }
        if target.subrole == "AXCloseButton" {
            return app.resolving(["Close Window", "Close"])
        }
        if target.subrole == "AXMinimizeButton" { return app.resolving(["Minimize", "Minimize Window"]) }
        if target.subrole == "AXFullScreenButton" {
            return app.resolving(["Toggle Full Screen", "Enter Full Screen", "Exit Full Screen"])
        }
        if let number = target.tabNumber, app.id == "com.google.Chrome" {
            return (1...8).contains(number) ? app.lookup("Select Tab \(number)") : nil
        }

        for raw in labels {
            let key = Text.normalized(raw)
            if key.isEmpty { continue }
            if isMenu, let title = Text.commandTitle(raw) { return app.lookup(title) }
            if isField {
                if AppPolicy.browsers.contains(app.id), let values = browserAliases[key],
                   values.first == "Open Location" { return app.resolving(values) }
                let builtIn = ["com.apple.finder", "com.apple.Preview", "com.microsoft.Outlook",
                               "com.microsoft.teams2"].contains(app.id) &&
                    ["search", "search chats", "search messages, files, and more"].contains(key)
                if builtIn || profile?.searchFields.contains(key) == true {
                    return app.resolving([key] + aliases(key, app:app.id, profile:profile))
                }
                continue
            }
            guard !generic.contains(key) else { continue }
            if let result = app.resolving([key] + aliases(key, app:app.id, profile:profile)) {
                // Short labels in the system tiling submenu are particularly ambiguous.
                if !result.menu.contains("Move & Resize") { return result }
            }
        }
        return nil
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
