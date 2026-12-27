import AppKit
import ApplicationServices
import KeyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let library = Library()
    private lazy var watcher = ClickWatcher(configuration: library.configuration)
    private let keyboard = ConfirmationWatcher()
    private(set) var confirmations = ConfirmationSettings(defaults: .standard)
    var confirmationKeys: ConfirmationKeys { keyboard.keys }
    private let hints = HintPresenter()
    private var status: NSStatusItem!
    private var dashboard: NSWindow?
    private var settings: SettingsPanel?
    private var permissionTimer: Timer?
    private var lastActive: String?
    private var lastShown: (key:Int, time:TimeInterval)?
    private var hasPrompted = false
    private let defaults = UserDefaults.standard
    private(set) var muted = Set(UserDefaults.standard.stringArray(forKey:"muted") ?? [])
    private(set) var paused = UserDefaults.standard.bool(forKey:"paused")
    private(set) var trusted = false
    var listening: Bool { watcher.running && trusted && !paused }
    var shortState: String {
        if !trusted { return "Needs Accessibility" }
        if paused { return "Hints paused" }
        if !watcher.running { return "Check permissions" }
        return "Listening for clicks"
    }
    var centered: Bool {
        get { defaults.bool(forKey:"centered") }
        set { defaults.set(newValue, forKey:"centered") }
    }
    var duration: TimeInterval {
        get {
            let stored = defaults.double(forKey:"duration")
            return [1.3, 2.4, 4.0, 6.0].contains(stored) ? stored : 2.4
        }
        set { defaults.set(newValue, forKey:"duration") }
    }
    var quiet: Bool {
        get { defaults.bool(forKey:"quiet") }
        set { defaults.set(newValue, forKey:"quiet") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AX.configure()
        installMainMenu()
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        status.button?.setAccessibilityLabel("ClickKeys")
        watcher.index = { [weak self] id in self?.library.apps[id] }
        watcher.show = { [weak self] id, command, point in self?.matched(id, command, point) }
        watcher.discovered = { [weak self] id, rows in self?.library.discovered(id, commands:rows) }
        keyboard.detected = { [weak self] command in self?.showConfirmation(command) }
        library.onCommandsChanged = { [weak self] id in
            let front = NSWorkspace.shared.frontmostApplication
            if id == front?.bundleIdentifier { self?.updateKeyboard(front) }
        }
        library.onUpdate = { [weak self] in self?.updateWindow() }
        NotificationCenter.default.addObserver(self,selector:#selector(layoutChanged),
            name:NSTextInputContext.keyboardSelectionDidChangeNotification,object:nil)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(activated(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(terminated(_:)),name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        center.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        center.addObserver(self,selector:#selector(wake),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        center.addObserver(self,selector:#selector(suspend),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        center.addObserver(self,selector:#selector(suspend),name:NSWorkspace.willSleepNotification,object:nil)
        restart()
        if !trusted || !defaults.bool(forKey:"introduced") || library.configurationError != nil {
            defaults.set(true, forKey:"introduced")
            showLibrary()
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        showLibrary()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification:Notification) {
        permissionTimer?.invalidate()
        keyboard.stop()
        watcher.stop()
        library.stop()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let status { NSStatusBar.system.removeStatusItem(status) }
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        if status != nil { checkPermission() }
    }
    @objc private func suspend() {
        permissionTimer?.invalidate()
        keyboard.stop()
        watcher.stop()
        library.stop()
        hints.dismiss()
    }
    @objc private func wake() { restart() }
    @objc private func activated(_ note:Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if let id = app.bundleIdentifier, id != AppPolicy.bundleID {
            lastActive = AppPolicy.isPrivate(id) || app.activationPolicy != .regular ? nil : id
        }
        guard listening else { return }
        updateKeyboard(app)
        watcher.focus(app)
        library.focused(app)
    }
    @objc private func terminated(_ note:Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        keyboard.terminated(app)
        library.terminated(app)
    }

    func restart() {
        keyboard.stop()
        watcher.stop()
        trusted = AXIsProcessTrusted()
        library.stop(clearLive:!trusted)
        lastShown = nil
        if trusted && !paused && watcher.start(excluding:muted) {
            let current = NSWorkspace.shared.frontmostApplication
            if let id = current?.bundleIdentifier, !AppPolicy.isPrivate(id) { lastActive = id }
            watcher.focus(current)
            library.start(excluding:muted)
            updateKeyboard(current)
        } else {
            hints.dismiss()
        }
        refreshState()
        schedulePermissionCheck()
    }

    @objc private func layoutChanged() {
        keyboard.resetLayout()
        updateKeyboard(NSWorkspace.shared.frontmostApplication)
    }
    private func updateKeyboard(_ target: NSRunningApplication?) {
        guard listening, let id = target?.bundleIdentifier,
              id != ChatGPTBindings.bundleID || library.chatBindingsReady else {
            keyboard.stop()
            return
        }
        keyboard.focus(target,index:library.apps[id],settings:confirmations,muted:muted)
    }
    func setConfirmations(_ value: ConfirmationSettings) {
        guard value != confirmations else { return }
        confirmations = value
        confirmations.save(to: defaults)
        updateKeyboard(NSWorkspace.shared.frontmostApplication)
        settings?.refreshConfirmations()
    }
    func showConfirmation(_ command: Command) {
        hints.show(command,quartzPoint:nil,centered:false,
                   duration:confirmations.duration,confirmation:confirmations.position)
    }
    private func schedulePermissionCheck() {
        permissionTimer?.invalidate()
        let seconds: TimeInterval = !trusted && dashboard?.isVisible == true ? 1.1 : 12
        let timer = Timer(timeInterval:seconds, repeats:true) { [weak self] _ in self?.checkPermission() }
        timer.tolerance = seconds < 2 ? 0.18 : 2
        RunLoop.main.add(timer,forMode:.common)
        permissionTimer = timer
    }
    private func checkPermission() {
        if AXIsProcessTrusted() != trusted { restart() }
    }
    @objc func requestPermission() {
        checkPermission()
        if trusted { return }
        if !hasPrompted {
            hasPrompted = true
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([prompt:true] as CFDictionary)
        }
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc func togglePause() {
        paused.toggle()
        defaults.set(paused, forKey:"paused")
        restart()
    }
    func toggleMute(_ id:String) {
        if muted.contains(id) { muted.remove(id) }
        else { muted.insert(id); library.setMuted(id) }
        defaults.set(muted.sorted(),forKey:"muted")
        hints.dismiss()
        restart()
    }
    @objc private func muteFront(_ sender:NSMenuItem) {
        if let id = sender.representedObject as? String { toggleMute(id) }
    }
    @objc private func refreshMenus() { library.refresh() }
    @objc func showConfiguration() {
        let file = LocalConfiguration.location
        let directory = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at:directory, withIntermediateDirectories:true,
                                                     attributes:[.posixPermissions:0o700])
            if FileManager.default.fileExists(atPath:file.path) {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } else {
                NSWorkspace.shared.open(directory)
            }
        } catch {
            NSAlert(error:error).runModal()
        }
    }
    private func refreshState() {
        let symbol = listening ? "command.square" : (paused && trusted ? "pause.circle" : "exclamationmark.square")
        let image = UI.symbol(symbol,"ClickKeys",size:16,weight:.semibold)
        image?.isTemplate = true
        status.button?.image = image
        status.button?.title = image == nil ? "⌘" : ""
        status.button?.toolTip = "ClickKeys · " + shortState
        updateWindow()
    }
    private func updateWindow() {
        if settings?.isVisible == true { settings?.refreshChatKeys() }
        if let window = dashboard, window.isVisible { (window.contentView as? Dashboard)?.update() }
    }

    private func matched(_ id:String, _ command:Command, _ point:CGPoint) {
        guard listening, !muted.contains(id) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let key = (id + "\t" + command.title + "\t" + command.shortcut.symbols).hashValue
        if let last = lastShown, last.key == key,
           now-last.time < (quiet ? 45 : 0.65) { return }
        lastShown = (key, now)
        hints.show(command,quartzPoint:point,centered:centered,duration:duration)
    }
    func preview(_ command:Command) {
        hints.show(command,quartzPoint:nil,centered:centered,duration:duration)
    }
    @objc func demo() {
        if let tab = library.apps["com.google.Chrome"]?.lookup("New Tab")
            ?? library.apps["com.apple.finder"]?.lookup("New Tab") {
            preview(tab)
        } else if let shortcut = Shortcut.parse("⌘T") { preview(Command("New Tab", "File", shortcut)) }
    }

    @objc func showLibrary() {
        if dashboard == nil {
            let content = Dashboard(app:self)
            let window = NSWindow(contentRect:content.bounds,
                                  styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                                  backing:.buffered,defer:false)
            window.title = "ClickKeys"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width:815,height:560)
            window.contentView = content
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("ClickKeys Shortcuts")
            dashboard = window
        }
        NSApp.activate(ignoringOtherApps:true)
        dashboard?.makeKeyAndOrderFront(nil)
        dashboard?.makeFirstResponder(dashboard?.contentView)
        schedulePermissionCheck()
        updateWindow()
    }
    @objc private func find() {
        showLibrary()
        (dashboard?.contentView as? Dashboard)?.focusSearch()
    }
    @objc func showSettings() {
        if settings == nil { settings = SettingsPanel(app:self) }
        NSApp.activate(ignoringOtherApps:true)
        settings?.refresh()
        settings?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification) {
        if notification.object as? NSWindow === dashboard {
            dashboard = nil
            schedulePermissionCheck()
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    func menuNeedsUpdate(_ menu:NSMenu) {
        checkPermission()
        menu.removeAllItems()
        menu.autoenablesItems = false
        let top = menu.addItem(withTitle:"ClickKeys  ·  " + shortState, action:nil, keyEquivalent:"")
        top.isEnabled = false
        menu.addItem(.separator())
        if !trusted { add(menu, "Enable Accessibility…", #selector(requestPermission), icon:"hand.raised") }
        add(menu, "Shortcut Library…", #selector(showLibrary), icon:"rectangle.grid.1x2")
        add(menu, "Try a Hint", #selector(demo), icon:"cursorarrow.click")
        if trusted {
            menu.addItem(.separator())
            add(menu, paused ? "Resume Hints" : "Pause Hints", #selector(togglePause), icon:paused ? "play" : "pause")
            if let id = lastActive, let active = library.apps[id] {
                let silent = muted.contains(id)
                let title = (silent ? "Unmute " : "Mute ") + active.name
                let item = add(menu,title,#selector(muteFront(_:)),icon:silent ? "speaker.wave.2" : "speaker.slash")
                item.representedObject = id
            }
            if listening {
                add(menu,"Refresh Shortcuts",#selector(refreshMenus),icon:"arrow.clockwise").isEnabled = !library.scanning
            }
        }
        menu.addItem(.separator())
        add(menu,"Settings…",#selector(showSettings),key:",",icon:"gearshape")
        add(menu,"Show Configuration Folder…",#selector(showConfiguration),icon:"folder")
        add(menu,"Quit ClickKeys",#selector(quit),key:"q",icon:"power")
    }

    @discardableResult
    private func add(_ menu:NSMenu,_ title:String,_ action:Selector,key:String = "",icon:String? = nil) -> NSMenuItem {
        let item = menu.addItem(withTitle:title,action:action,keyEquivalent:key)
        item.target = self
        if let icon { item.image = UI.symbol(icon,title,size:14) }
        return item
    }
    private func installMainMenu() {
        let menu = NSMenu()
        let application = NSMenu(title:"ClickKeys")
        menu.addItem(withTitle:"ClickKeys",action:nil,keyEquivalent:"").submenu = application
        add(application,"Settings…",#selector(showSettings),key:",")
        add(application,"Quit ClickKeys",#selector(quit),key:"q")
        let file = NSMenu(title:"File")
        menu.addItem(withTitle:"File",action:nil,keyEquivalent:"").submenu = file
        file.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = NSMenu(title:"Edit")
        menu.addItem(withTitle:"Edit",action:nil,keyEquivalent:"").submenu = edit
        for (name,selector,key) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),
                                    ("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        add(edit,"Find Shortcut",#selector(find),key:"f")
        add(edit,"Refresh",#selector(refreshMenus),key:"r")
        NSApp.mainMenu = menu
    }
}
