import AppKit
import ApplicationServices
import KeyCore

/// All cross-process reads occur off the UI thread. Never ask for AXValue,
/// selected text, URLs, a window's title, screen pixels, or keyboard events.
enum AX {
    static let system = AXUIElementCreateSystemWide()
    static func configure() {
        AXUIElementSetMessagingTimeout(system, 0.16)
    }
    static func element(_ raw: AnyObject?) -> AXUIElement? {
        guard let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    static func get(_ el: AXUIElement, _ name: String) -> AnyObject? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &result) == .success else { return nil }
        return result
    }

    static func read(_ el: AXUIElement, _ names: [String]) -> [AnyObject]? {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, names as CFArray, [], &result) == .success,
              let output = result as? [AnyObject], output.count == names.count else { return nil }
        return output
    }

    static func hit(_ point: CGPoint) -> AXUIElement? {
        var result: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &result) == .success
        else { return nil }
        return result
    }

    static func pid(_ element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    static let menuKeys = [
        kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdGlyphAttribute,
        kAXMenuItemCmdVirtualKeyAttribute
    ]
    static func shortcut(_ fields: [AnyObject], at offset: Int) -> Shortcut? {
        Shortcut.menu(character: fields[offset] as? String, modifiers: fields[offset+1] as? Int,
                      glyph: fields[offset+2] as? Int, virtualKey: fields[offset+3] as? Int)
    }

    static func frame(_ position: AnyObject, _ size: AnyObject) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: point, size: dimensions)
    }
}

struct MenuScan {
    let commands: [Command]
    let complete: Bool
}

/// A single bounded pass over menu branches. Dynamic submenus that are built
/// only when opened are handled separately by MenuObserver.
final class MenuScanner {
    private let deadline: TimeInterval
    private let cancelled: () -> Bool
    private var count = 0
    private var commands = [Command]()
    private var failed = 0
    private var truncated = false
    private static let attributes = [kAXRoleAttribute, kAXTitleAttribute, kAXChildrenAttribute] + AX.menuKeys
    init(timeout: TimeInterval = 3.5, cancelled: @escaping () -> Bool = { false }) {
        deadline = ProcessInfo.processInfo.systemUptime + timeout
        self.cancelled = cancelled
    }

    func scan(_ pid: pid_t) -> MenuScan? {
        let app = AXUIElementCreateApplication(pid)
        guard !cancelled(), let bar = AX.element(AX.get(app, kAXMenuBarAttribute)),
              let top = AX.get(bar, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        // The first menu bar item on macOS is the system Apple menu.
        for item in top.dropFirst() {
            if overBudget { break }
            visit(item, path: [], depth: 0)
        }
        guard !cancelled(), !commands.isEmpty else { return nil }
        return MenuScan(commands: commands, complete: !truncated && failed < 4)
    }

    private var overBudget: Bool {
        if count >= 2600 || failed >= 6 || ProcessInfo.processInfo.systemUptime > deadline || cancelled() {
            truncated = true
            return true
        }
        return false
    }

    private func visit(_ item: AXUIElement, path: [String], depth: Int) {
        guard depth < 13, !overBudget else { return }
        count += 1
        guard let props = AX.read(item, Self.attributes) else { failed += 1; return }
        let role = props[0] as? String ?? ""
        let raw = props[1] as? String ?? ""
        let children = props[2] as? [AXUIElement] ?? []
        var next = path
        if role != kAXMenuRole {
            guard let title = Text.commandTitle(raw, path: path) else { return }
            if role == kAXMenuItemRole, let keys = AX.shortcut(props, at: 3) {
                // Numeric Window entries usually point to named documents or terminal sessions.
                let windowItem = path.count == 1 && path[0] == "Window" && Int(keys.key) != nil
                    && !["Reminders", "Calendar", "Mail", "Downloads", "Contacts"].contains(title)
                if !windowItem { commands.append(Command(title, path.joined(separator: " › "), keys)) }
            }
            if children.isEmpty || Text.excludedBranches.contains(Text.normalized(title)) { return }
            next.append(title)
        }
        // Bound large browser histories and generated lists without opening them.
        let limit = ["history", "bookmarks", "window"].contains(next.last?.lowercased() ?? "") ? 75 : 180
        for child in children.prefix(limit) {
            if overBudget { break }
            visit(child, path: next, depth: depth + 1)
        }
    }
}

enum HitReader {
    static let detailKeys = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute,
                             "AXKeyShortcutsValue", kAXEnabledAttribute]
    static let menuKeys = [kAXTitleAttribute, kAXEnabledAttribute] + AX.menuKeys
    static let geometryKeys = [kAXPositionAttribute, kAXSizeAttribute]

    static func menuTarget(_ element: AXUIElement) -> ClickTarget? {
        guard let v = AX.read(element, menuKeys) else { return nil }
        return ClickTarget(kAXMenuItemRole, labels: [v[0] as? String ?? ""],
                           direct: AX.shortcut(v, at: 2), enabled: v[1] as? Bool ?? true)
    }

    static func target(_ element: AXUIElement, appID: String, at point: CGPoint? = nil,
                       retry: Bool = false, configuration: LocalConfiguration) -> ClickTarget? {
        let until = ProcessInfo.processInfo.systemUptime + 0.22
        var current: AXUIElement? = element
        for _ in 0..<7 {
            guard ProcessInfo.processInfo.systemUptime < until, let item = current,
                  let props = AX.read(item, [kAXRoleAttribute, kAXSubroleAttribute, kAXParentAttribute]),
                  let role = props[0] as? String else { return nil }
            let subrole = props[1] as? String ?? ""
            let parent = AX.element(props[2])
            if subrole == kAXSecureTextFieldSubrole { return nil }
            if role == kAXMenuItemRole { return retry ? nil : menuTarget(item) }
            if [kAXWindowRole, kAXApplicationRole, kAXMenuBarItemRole, kAXTextAreaRole,
                kAXMenuRole, "AXWebArea", "AXDocument", "AXTable", "AXList", "AXOutline"].contains(role) {
                return nil
            }
            if Matcher.buttons.contains(role) || Matcher.fields.contains(role) || role == "AXLink" {
                if configuration.delayedControls.contains(appID), let point {
                    guard let bounds = AX.read(item, geometryKeys),
                          let frame = AX.frame(bounds[0], bounds[1]), frame.contains(point) else { return nil }
                }
                let chatClasses = appID == ChatGPTBindings.bundleID
                    ? AX.get(item, "AXDOMClassList") as? [String] ?? [] : []
                if ChatSidebar.isThread(role, classes: chatClasses) {
                    // A thread name can itself look like a menu item or a
                    // shortcut. Resolve by position before reading any labels.
                    guard AX.get(item, kAXEnabledAttribute) as? Bool != false,
                          let number = ChatGPTReader.number(for: item, parent: parent, until: until)
                    else { return nil }
                    return ClickTarget(role, chatNumber: number)
                }
                // A nested button ends the walk even if its enclosing chat
                // has a number. Never climb past a pin or archive action.
                if retry && !configuration.delayedControls.contains(appID) { return nil }
                guard let attr = AX.read(item, detailKeys) else { return nil }
                let labels = attr.prefix(3).compactMap { $0 as? String }.filter { !$0.isEmpty && $0.count <= 160 }
                if appID == ChatGPTBindings.bundleID, role == kAXButtonRole, chatClasses.contains("sidebar-item"),
                   attr.prefix(3).allSatisfy({ ($0 as? String ?? "").isEmpty }),
                   ChatGPTReader.isDotLauncher(parent:parent, until:until) {
                    return ClickTarget(role, enabled:attr[4] as? Bool ?? true, chatAction:.dot)
                }
                if appID == ChatGPTBindings.bundleID,
                   let action = ChatGPTBindings.action(labels:labels, role:role, classes:chatClasses,
                                                       dotNames:configuration.dotNames) {
                    return ClickTarget(role, enabled:attr[4] as? Bool ?? true, chatAction:action)
                }
                if retry, appID == ChatGPTBindings.bundleID { return nil }
                var web = false
                var number: Int?
                if AppPolicy.browsers.contains(appID) {
                    // Fail closed on ambiguous ancestry. A web page button called
                    // "Print" must not be mapped to the browser's Print command.
                    web = true
                    var ancestor = parent
                    for _ in 0..<20 {
                        guard let a = ancestor, ProcessInfo.processInfo.systemUptime < until,
                              let props = AX.read(a, [kAXRoleAttribute, kAXParentAttribute]),
                              let parentRole = props[0] as? String else { break }
                        if parentRole == "AXWebArea" { break }
                        if parentRole == kAXTabGroupRole && ["AXRadioButton", "AXTab"].contains(role),
                           let children = AX.get(a, kAXChildrenAttribute) as? [AXUIElement] {
                            let tabs = children.prefix(16).filter { AX.get($0, kAXRoleAttribute) as? String == role }
                            if let i = tabs.firstIndex(where: { CFEqual($0, item) }) { number = i + 1 }
                        }
                        if [kAXWindowRole, kAXApplicationRole].contains(parentRole) {
                            web = false
                            break
                        }
                        ancestor = AX.element(props[1])
                    }
                }
                return ClickTarget(role, subrole: subrole, labels: labels,
                                   keyShortcuts: attr[3] as? String, insideWeb: web,
                                   enabled: attr[4] as? Bool ?? true, tabNumber: number)
            }
            current = parent
        }
        return nil
    }
}
