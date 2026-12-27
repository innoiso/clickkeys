import ApplicationServices
import Foundation
import KeyCore

enum ChatGPTReader {
    static let ancestorKeys = [kAXRoleAttribute, kAXSubroleAttribute, kAXParentAttribute, "AXDOMClassList"]
    static let rowKeys = [kAXRoleAttribute, kAXChildrenAttribute, "AXDOMClassList"]
    static let containers: Set<String> = [
        "AXGroup", "AXList", "AXSection", "AXScrollArea", "AXListItem", "AXOutline", "AXRow", "AXGeneric"
    ]

    /// Resolve the unlabeled My Dot item without using the account name,
    /// the conversation title, a screen coordinate or an absolute row index.
    static func isDotLauncher(parent: AXUIElement?, until deadline: TimeInterval) -> Bool {
        var node = parent
        var ancestry = [String]()
        var listCount = 0
        for _ in 0..<4 {
            guard ProcessInfo.processInfo.systemUptime < deadline, let current = node,
                  let attrs = AX.read(current, ancestorKeys), let role = attrs[0] as? String else { return false }
            if attrs[1] as? String == "AXLandmarkNavigation" {
                guard let classes = attrs[3] as? [String], classes.contains("sidebar-foreground") else { return false }
                ancestry.append("AXLandmarkNavigation")
                break
            }
            if role == "AXList" {
                listCount = (AX.get(current, kAXChildrenAttribute) as? [AXUIElement])?.count ?? 0
            }
            ancestry.append(role)
            node = AX.element(attrs[2])
        }
        return ChatSidebar.isDotLauncher(parents:ancestry, listItems:listCount)
    }

    /// This only runs after a hit on a ChatGPT conversation row. Stop at the
    /// sidebar landmark so that the message pane is never traversed.
    static func number(for button: AXUIElement, parent: AXUIElement?, until deadline: TimeInterval) -> Int? {
        var current = parent
        for _ in 0..<20 {
            guard ProcessInfo.processInfo.systemUptime < deadline, let node = current,
                  let attrs = AX.read(node, ancestorKeys), let role = attrs[0] as? String,
                  role != "AXWebArea", role != kAXWindowRole, role != kAXApplicationRole else { return nil }
            if attrs[1] as? String == "AXLandmarkNavigation" {
                guard let classes = attrs[3] as? [String], classes.contains("sidebar-foreground") else { return nil }
                return ChatSidebar.number(of: button, in: node, equal: { CFEqual($0, $1) }) { item in
                    guard ProcessInfo.processInfo.systemUptime < deadline,
                          let values = AX.read(item, rowKeys), let role = values[0] as? String else { return nil }
                    if ChatSidebar.isThread(role, classes: values[2] as? [String] ?? []) { return .thread }
                    if containers.contains(role) {
                        return .container(values[1] as? [AXUIElement] ?? [])
                    }
                    return .other
                }
            }
            current = AX.element(attrs[2])
        }
        return nil
    }

    /// Read the local preset and control overrides on refresh, never on a
    /// mouse event. Ignore large or non-regular files. No writes to ChatGPT.
    static func preferences(mode: ChatGPTBindings.Preset) -> ChatGPTBindings {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        func bounded(_ name: String) -> Data? {
            let url = root.appendingPathComponent(name)
            let limit = 512 * 1024
            guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true,
                  (info.fileSize ?? Int.max) <= limit,
                  let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: limit+1), data.count <= limit else { return nil }
            return data
        }
        let config = mode == .automatic ? bounded("config.toml").flatMap { String(data: $0, encoding: .utf8) } : nil
        return ChatGPTBindings(mode: mode, desktopConfig: config ?? "", keybindings: bounded("keybindings.json"))
    }
}
