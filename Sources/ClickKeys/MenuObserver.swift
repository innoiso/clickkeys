import ApplicationServices
import AppKit
import KeyCore

struct MenuHit {
    let frame: CGRect
    let target: ClickTarget
}

private func menuCallback(_ observer: AXObserver, _ element: AXUIElement,
                          _ notification: CFString, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let listener = Unmanaged<MenuObserver>.fromOpaque(context).takeUnretainedValue()
    listener.receive(element, notification as String)
}

/// NSMenu can disappear before a hit test completes. When supported, capture
/// only the shortcut-bearing rows of an open menu and their screen geometry.
final class MenuObserver {
    let pid: pid_t
    let id: String
    private var observer: AXObserver?
    private let reader = DispatchQueue(label: "ClickKeys.menu", qos: .userInitiated)
    private var visible = [CFHashCode: [MenuHit]]()
    private var revisions = [CFHashCode: Int]()
    private var version = 0
    private var active = true
    var hasGesture: (() -> Bool)?
    var selected: ((MenuHit) -> Void)?
    var discovered: (([Command]) -> Void)?

    init(pid: pid_t, id: String) {
        self.pid = pid
        self.id = id
    }

    func start() {
        let cookie = Unmanaged.passUnretained(self).toOpaque()
        let pid = self.pid
        reader.async { [self] in
            var observer: AXObserver?
            guard AXObserverCreate(pid, menuCallback, &observer) == .success, let obs = observer else { return }
            let app = AXUIElementCreateApplication(pid)
            for note in [kAXMenuOpenedNotification, kAXMenuClosedNotification, kAXMenuItemSelectedNotification] {
                AXObserverAddNotification(obs, app, note as CFString, cookie)
            }
            DispatchQueue.main.async { [self] in
                guard active else { return }
                self.observer = obs
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
            }
        }
    }

    func stop() {
        active = false
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        visible.removeAll()
        revisions.removeAll()
    }

    func hit(at point: CGPoint) -> MenuHit? {
        visible.keys.sorted { (revisions[$0] ?? 0) > (revisions[$1] ?? 0) }
            .lazy.compactMap { [self] in visible[$0]?.first { $0.frame.contains(point) } }.first
    }

    fileprivate func receive(_ element: AXUIElement, _ notification: String) {
        guard active else { return }
        let token = CFHash(element)
        if notification == kAXMenuClosedNotification {
            let last = revisions[token]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                guard let self, self.revisions[token] == last else { return }
                self.visible[token] = nil
                self.revisions[token] = nil
            }
            return
        }
        if notification == kAXMenuItemSelectedNotification {
            // The mouse gate must also match the bounds of the selected item.
            guard hasGesture?() == true else { return }
            reader.async { [weak self] in
                guard let row = Self.menuRow(element) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.active else { return }
                    self.selected?(row)
                }
            }
            return
        }
        guard notification == kAXMenuOpenedNotification else { return }
        version += 1
        let revision = version
        revisions[token] = revision
        if revisions.count > 12, let oldest = revisions.min(by: { $0.value < $1.value })?.key {
            revisions[oldest] = nil
            visible[oldest] = nil
        }
        reader.async { [weak self] in
            guard let items = AX.get(element, kAXChildrenAttribute) as? [AXUIElement] else { return }
            let until = ProcessInfo.processInfo.systemUptime + 0.32
            var matches = [MenuHit]()
            for item in items.prefix(140) {
                if ProcessInfo.processInfo.systemUptime > until { break }
                if let row = Self.menuRow(item) { matches.append(row) }
            }
            let rows = matches
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active, self.revisions[token] == revision else { return }
                self.visible[token] = rows
                let entries = rows.compactMap { row -> Command? in
                    guard let keys = row.target.direct, let raw = row.target.labels.first,
                          let name = Text.commandTitle(raw, path: ["Window"]), Int(keys.key) == nil else { return nil }
                    return Command(name, "Open menu", keys)
                }
                if !entries.isEmpty { self.discovered?(entries) }
            }
        }
        // Some cross-platform apps omit AXMenuClosed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.revisions[token] == revision else { return }
            self.revisions[token] = nil
            self.visible[token] = nil
        }
    }

    private static func menuRow(_ element: AXUIElement) -> MenuHit? {
        guard let fields = AX.read(element, HitReader.menuKeys + HitReader.geometryKeys),
              (fields[1] as? Bool) != false,
              let keys = AX.shortcut(fields, at: 2),
              let frame = AX.frame(fields[6], fields[7]) else { return nil }
        let title = Text.commandTitle(fields[0] as? String ?? "", path: ["Window"]) ?? "Menu command"
        return MenuHit(frame: frame, target: ClickTarget(kAXMenuItemRole, labels: [title], direct: keys))
    }
}
