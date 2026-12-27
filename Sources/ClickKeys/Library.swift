import AppKit
import KeyCore

/// Menu reads run serially at utility priority, separately from hit testing.
/// A pause, a permission change, or a process exit invalidates in-flight work.
final class Library {
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .utility
        q.name = "ClickKeys.inventory"
        return q
    }()
    private let starter: StarterLibrary
    let configuration: LocalConfiguration
    let configurationError: String?
    private var generation = 0
    private var scheduled: [String: pid_t] = [:]
    private var latest: [String: (pid_t, TimeInterval)] = [:]
    private var muted = Set<String>()
    private(set) var chatMode = ChatGPTBindings.Preset(
        rawValue: UserDefaults.standard.string(forKey:"chatNumberPreset") ?? "") ?? .automatic
    private(set) var chatBindings = ChatGPTBindings()
    private(set) var chatBindingsReady = false
    private var preferencesRead = 0
    private(set) var apps: [String: AppIndex]
    private(set) var partial = Set<String>()
    private(set) var unavailable = Set<String>()
    private(set) var running = false
    var scanning: Bool { !scheduled.isEmpty }
    var onUpdate: (() -> Void)?
    var onCommandsChanged: ((String) -> Void)?
    private var refreshWork: DispatchWorkItem?

    init() {
        do {
            configuration = try LocalConfiguration.load()
            configurationError = nil
        } catch {
            configuration = LocalConfiguration()
            configurationError = error.localizedDescription
        }
        let url = Bundle.main.url(forResource: "Shortcuts", withExtension: "tsv")
            ?? URL(fileURLWithPath: "Resources/Shortcuts.tsv")
        let source = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        starter = StarterLibrary(contents: source, configuration: configuration)
        apps = starter.apps
    }

    func start(excluding muted: Set<String>) {
        self.muted = muted
        running = true
        refresh()
    }

    func stop(clearLive: Bool = false) {
        running = false
        generation += 1
        queue.cancelAllOperations()
        latest.removeAll()
        scheduled.removeAll()
        if clearLive {
            apps = starter.apps
            chatBindings = ChatGPTBindings(mode:chatMode)
            chatBindingsReady = false
            updateNumbers()
            partial.removeAll()
            unavailable.removeAll()
        }
        changed()
    }

    func refresh() {
        guard running else { return }
        readNumbers()
        if let front = NSWorkspace.shared.frontmostApplication {
            schedule(front, immediate:true, force:true)
        }
        for app in NSWorkspace.shared.runningApplications {
            schedule(app, immediate:true, force:true)
        }
    }

    func focused(_ app: NSRunningApplication) {
        if app.bundleIdentifier == ChatGPTBindings.bundleID { readNumbers() }
        schedule(app, immediate:false, force:false)
    }

    func setChatMode(_ mode: ChatGPTBindings.Preset) {
        guard mode != chatMode else { return }
        chatMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey:"chatNumberPreset")
        if running && !muted.contains(ChatGPTBindings.bundleID) {
            readNumbers()
        } else {
            chatBindings = ChatGPTBindings(mode:mode)
            updateNumbers()
            changed()
        }
    }

    private func readNumbers() {
        guard running, !muted.contains(ChatGPTBindings.bundleID) else { return }
        preferencesRead += 1
        let ticket = preferencesRead
        let mode = chatMode
        let serial = generation
        let operation = BlockOperation { [weak self] in
            let value = ChatGPTReader.preferences(mode:mode)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.generation == serial, self.preferencesRead == ticket,
                      !self.muted.contains(ChatGPTBindings.bundleID) else { return }
                self.chatBindings = value
                self.chatBindingsReady = true
                self.updateNumbers()
                self.onCommandsChanged?(ChatGPTBindings.bundleID)
                self.changed()
            }
        }
        operation.queuePriority = .veryHigh
        queue.addOperation(operation)
    }

    private func updateNumbers() {
        let id = ChatGPTBindings.bundleID
        guard let current = apps[id], let original = starter.apps[id] else { return }
        apps[id] = chatBindings.applying(to: current, defaults: original)
    }

    func terminated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return }
        if scheduled[id] == app.processIdentifier { scheduled[id] = nil }
        if latest[id]?.0 == app.processIdentifier { latest[id] = nil }
        changed()
    }

    func setMuted(_ id: String) {
        apps[id] = starter.apps[id] ?? AppIndex(id:id, name:apps[id]?.name ?? id, commands:[])
        if id == ChatGPTBindings.bundleID {
            chatBindingsReady = false
            chatBindings = ChatGPTBindings(mode:chatMode)
            updateNumbers()
        }
        partial.remove(id)
        unavailable.remove(id)
        changed()
    }

    func discovered(_ id: String, commands: [Command]) {
        guard running, !muted.contains(id), let current = apps[id], current.live else { return }
        let existing = Set(current.commands.map { Text.normalized($0.title) + "\t" + $0.shortcut.symbols })
        let extra = commands.filter { !existing.contains(Text.normalized($0.title) + "\t" + $0.shortcut.symbols) }
        if !extra.isEmpty && current.commands.count < 2800 {
            apps[id] = AppIndex(id:id, name:current.name, commands:current.commands+extra, live:true)
            onCommandsChanged?(id)
            changed()
        }
    }

    private func schedule(_ app: NSRunningApplication, immediate: Bool, force: Bool) {
        guard running, app.activationPolicy == .regular, !app.isTerminated,
              let id = app.bundleIdentifier, !AppPolicy.isPrivate(id), !muted.contains(id) else { return }
        let name = app.localizedName ?? id
        let pid = app.processIdentifier
        if scheduled[id] == pid { return }
        if !force, let last = latest[id], last.0 == pid, ProcessInfo.processInfo.systemUptime - last.1 < 45 { return }
        let serial = generation
        scheduled[id] = pid
        if apps[id] == nil { apps[id] = AppIndex(id:id, name:name, commands:[]) }
        changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediate ? 0.02 : 0.36)) { [weak self] in
            guard let self, self.generation == serial, self.scheduled[id] == pid else { return }
            let operation = BlockOperation()
            operation.queuePriority = app.isActive ? .high : .normal
            let starter = self.starter
            operation.addExecutionBlock { [weak self, weak operation] in
                guard let operation, !operation.isCancelled else { return }
                let valid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == id
                let result = valid ? MenuScanner(cancelled: { operation.isCancelled }).scan(pid) : nil
                let newIndex = result.map { starter.refreshed(id:id, name:name, menu:$0.commands) }
                let complete = result?.complete ?? false
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == serial, self.scheduled[id] == pid else { return }
                    self.scheduled[id] = nil
                    self.latest[id] = (pid, ProcessInfo.processInfo.systemUptime)
                    if let newIndex {
                        self.unavailable.remove(id)
                        if complete { self.partial.remove(id) } else { self.partial.insert(id) }
                        let current = self.apps[id]
                        if complete || current?.live != true || (current?.commands.count ?? 0) < newIndex.commands.count {
                            self.apps[id] = newIndex
                            if id == ChatGPTBindings.bundleID { self.updateNumbers() }
                            self.onCommandsChanged?(id)
                        }
                    } else { self.unavailable.insert(id) }
                    self.changed()
                }
            }
            self.queue.addOperation(operation)
        }
    }

    private func changed() {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onUpdate?() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.16, execute:work)
    }
}
