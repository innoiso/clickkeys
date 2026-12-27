import AppKit
import KeyCore

final class Banner: NSView {
    let title = UI.label("", size:14, weight:.semibold)
    let note = NSTextField(wrappingLabelWithString:"")
    let icon = NSImageView()
    let action = NSButton(title:"", target:nil, action:nil)
    var callback: (() -> Void)?
    override var isFlipped: Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        [title,note,icon,action].forEach { addSubview($0) }
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize:12.5)
        icon.contentTintColor = .controlAccentColor
        action.target = self
        action.action = #selector(tap)
        action.bezelStyle = .rounded
        action.bezelColor = .controlAccentColor
        action.controlSize = .regular
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func tap() { callback?() }
    func set(_ heading:String, body:String, image:String, button:String, onClick:@escaping ()->Void) {
        title.stringValue = heading
        note.stringValue = body
        icon.image = UI.symbol(image, heading, size:20, weight:.semibold)
        action.title = button
        callback = onClick
        needsLayout = true
    }
    override func draw(_ dirtyRect:NSRect) {
        let path = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:13,yRadius:13)
        NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.16).setStroke()
        path.stroke()
    }
    override func layout() {
        super.layout()
        let buttonWidth = max(106,action.fittingSize.width+5)
        icon.frame = NSRect(x:13,y:13,width:28,height:24)
        let width = bounds.width - buttonWidth - 74
        title.frame = NSRect(x:48,y:12,width:width,height:20)
        note.frame = NSRect(x:48,y:35,width:width,height:50)
        action.frame = NSRect(x:bounds.width-buttonWidth-11,y:bounds.midY-17,width:buttonWidth,height:34)
    }
}

final class Dashboard: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private unowned let app: AppDelegate
    private let sidebar = NSVisualEffectView()
    private let appIcon = NSImageView()
    private let brand = UI.label("ClickKeys", size:17, weight:.bold)
    private let state = UI.label("", size:11.5, weight:.medium, color:.secondaryLabelColor)
    private let indicator = NSImageView()
    private let sideTable = NSTableView()
    private lazy var sideScroll = UI.scroll(sideTable,sidebar:true)
    private let appsLabel = UI.label("Applications",size:11.5,weight:.semibold,color:.secondaryLabelColor)
    private let divider = Separator()
    private let sideFooter = Separator()
    private lazy var prefs = UI.button("Settings…",icon:"gearshape",target:self,#selector(openSettings))
    private lazy var pause = UI.iconButton("pause.circle","Pause hints",target:self,#selector(toggle))
    private let heading = UI.label("All shortcuts",size:25,weight:.bold)
    private let detail = UI.label("",size:12.5,color:.secondaryLabelColor)
    private let banner = Banner()
    private let search = NSSearchField()
    private lazy var demo = UI.button("Try a hint",icon:"cursorarrow.click",target:self,#selector(showDemo))
    private lazy var mute = UI.button("Mute",icon:"speaker.slash",target:self,#selector(toggleMute))
    private lazy var refresh = UI.iconButton("arrow.clockwise","Refresh running apps",target:self,#selector(reload))
    private let rowsTable = ShortcutTable()
    private lazy var rowsScroll = UI.scroll(rowsTable,sidebar:false)
    private let instruction = UI.label("Select a shortcut to preview its hint",size:11.5,weight:.medium,color:.secondaryLabelColor)
    private let matches = UI.label("",size:11.5,weight:.medium,color:.secondaryLabelColor)
    private let rule = Separator()
    private let legend = UI.label("⌘  Command       ⇧  Shift       ⌥  Option       ⌃  Control",size:12,weight:.medium,color:.secondaryLabelColor)
    private let emptyTitle = UI.label("",size:16,weight:.semibold)
    private let emptyText = UI.label("",size:13,color:.secondaryLabelColor)
    private var icons: [String:NSImage] = [:]
    private var apps: [AppIndex] = []
    private var all: [SearchRow] = []
    private var results: [SearchRow] = []
    private var filterID: String?
    private var refreshing = false
    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    init(app:AppDelegate) {
        self.app = app
        super.init(frame:NSRect(x:0,y:0,width:900,height:668))
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .active
        addSubview(sidebar)
        for item in [appIcon,brand,state,indicator,appsLabel,sideScroll,sideFooter,prefs,pause,divider,
                     heading,detail,banner,search,demo,mute,refresh,rowsScroll,instruction,matches,
                     rule,legend,emptyTitle,emptyText] as [NSView] { addSubview(item) }
        appIcon.image = NSApp.applicationIconImage
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        indicator.image = UI.symbol("circle.fill","Status",size:8)
        indicator.imageScaling = .scaleProportionallyUpOrDown
        for table in [sideTable,rowsTable] {
            table.dataSource = self
            table.delegate = self
        }
        sideTable.setAccessibilityLabel("Applications")
        rowsTable.setAccessibilityLabel("Shortcuts")
        rowsTable.target = self
        rowsTable.action = #selector(previewRow)
        rowsTable.onReturn = { [weak self] in self?.previewSelection() }
        prefs.isBordered = false
        prefs.alignment = .left
        pause.imageScaling = .scaleProportionallyUpOrDown
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.controlSize = .large
        search.placeholderString = "Search actions, apps, or keys"
        search.setAccessibilityLabel("Search shortcuts")
        matches.alignment = .right
        emptyTitle.alignment = .center
        emptyText.alignment = .center
        update()
    }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.controlBackgroundColor.setFill()
        bounds.fill()
    }

    func focusSearch() {
        window?.makeFirstResponder(search)
        search.selectText(nil)
    }

    func update() {
        refreshing = true
        apps = app.library.apps.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let first = ["new chat", "new tab", "new window", "new thread", "new session", "new finder window", "new mail"]
        all = apps.flatMap { index in
            // Keep the application's own menu order, promoting familiar starting actions.
            let rows = index.commands.map { SearchRow(app:index, command:$0) }
            let primary = rows.filter { first.contains(Text.normalized($0.command.title)) }
            return primary + rows.filter { !first.contains(Text.normalized($0.command.title)) }
        }
        if !apps.contains(where:{ $0.id == filterID }) { filterID = nil }
        let selected = apps.firstIndex(where:{ $0.id == filterID }).map { $0+1 } ?? 0
        sideTable.reloadData()
        sideTable.selectRowIndexes(IndexSet(integer:selected), byExtendingSelection:false)
        refreshing = false
        updateControls()
        filter(resetPosition:false)
    }

    private func updateControls() {
        let selected = apps.first { $0.id == filterID }
        state.stringValue = app.shortState
        indicator.contentTintColor = app.listening ? .systemGreen : .systemOrange
        heading.stringValue = selected?.name ?? "All shortcuts"
        let count = apps.filter { $0.live }.count
        var subtitle = "\(all.count) shortcuts across \(apps.count) apps"
        if let selected {
            let id = selected.id
            let status: String
            if app.muted.contains(id) { status = "Hints muted" }
            else if app.library.unavailable.contains(id) { status = "Menu unavailable · last known shortcuts" }
            else if app.library.partial.contains(id) { status = "Partial menu scan" }
            else if selected.live { status = "From this Mac" }
            else { status = app.library.scanning ? "Reading menus…" : "Bundled shortcuts" }
            subtitle = "\(selected.commands.count) shortcuts  ·  \(status)"
        } else if app.library.scanning { subtitle += "  ·  Reading menus…" }
        else if count > 0 { subtitle += "  ·  \(count) scanned" }
        detail.stringValue = subtitle
        heading.toolTip = selected?.name
        mute.isHidden = selected == nil
        if let selected {
            let silent = app.muted.contains(selected.id)
            mute.title = silent ? "Unmute" : "Mute"
            mute.image = UI.symbol(silent ? "speaker.wave.2" : "speaker.slash",mute.title,size:13)
            mute.toolTip = (silent ? "Resume hints in " : "Stop hints and scans in ") + selected.name
        }
        if !app.trusted {
            banner.set("Enable click hints",
                       body:"Allow ClickKeys in Privacy & Security → Accessibility for click hints and shortcut confirmations. No input history is saved.",
                       image:"hand.raised", button:"Open Settings…") { [weak app] in app?.requestPermission() }
        } else if app.paused {
            banner.set("Hints are paused",
                       body:"Click hints, keyboard confirmations and menu scans are paused. You can still browse shortcuts and preview a hint.",
                       image:"pause.circle",button:"Resume") { [weak app] in app?.togglePause() }
        } else if !app.listening {
            banner.set("Click monitoring is unavailable",
                       body:"Check that Accessibility is enabled for this copy of ClickKeys, then retry.",
                       image:"exclamationmark.circle",button:"Retry") { [weak app] in app?.restart() }
        } else if let problem = app.library.configurationError {
            banner.set("Using built-in shortcuts", body:problem + " Fix config.json and reopen ClickKeys.",
                       image:"exclamationmark.triangle",button:"Show Folder") { [weak app] in app?.showConfiguration() }
        }
        banner.isHidden = app.listening && app.library.configurationError == nil
        pause.isHidden = !app.trusted
        pause.toolTip = app.paused ? "Resume hints" : "Pause hints"
        pause.setAccessibilityLabel(pause.toolTip)
        pause.image = UI.symbol(app.paused ? "play.circle" : "pause.circle", pause.toolTip ?? "", size:18)
        refresh.isHidden = !app.listening
        refresh.isEnabled = !app.library.scanning
        needsLayout = true
    }

    private func filter(resetPosition:Bool) {
        let terms = SearchRow.terms(search.stringValue)
        results = all.filter { (filterID == nil || $0.appID == filterID) && $0.matches(terms) }
        rowsTable.deselectAll(nil)
        rowsTable.reloadData()
        if resetPosition && !results.isEmpty { rowsTable.scrollRowToVisible(0) }
        let noRows = results.isEmpty
        emptyTitle.isHidden = !noRows
        emptyText.isHidden = !noRows
        instruction.isHidden = noRows
        if noRows {
            emptyTitle.stringValue = terms.isEmpty ? "No shortcuts available" : "No matching shortcuts"
            emptyText.stringValue = terms.isEmpty ? "Open this app and refresh its menus." : "Try another action, app, or key combination."
        }
        matches.stringValue = terms.isEmpty ? "" : "\(results.count) " + (results.count == 1 ? "match" : "matches")
    }

    private func icon(for id: String) -> NSImage? {
        if let cached = icons[id] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else {
            return UI.symbol("app", "Application")
        }
        let image = NSWorkspace.shared.icon(forFile:url.path)
        image.size = NSSize(width:32,height:32)
        icons[id] = image
        return image
    }

    func numberOfRows(in tableView:NSTableView) -> Int {
        tableView === sideTable ? apps.count + 1 : results.count
    }
    func tableView(_ tableView:NSTableView, rowViewForRow row:Int) -> NSTableRowView? {
        let name = NSUserInterfaceItemIdentifier(tableView === sideTable ? "appRow" : "commandRow")
        let view = tableView.makeView(withIdentifier:name, owner:self) as? NSTableRowView
            ?? (tableView === sideTable ? SidebarRow() : CommandRow())
        view.identifier = name
        return view
    }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        if tableView === sideTable {
            let ident = NSUserInterfaceItemIdentifier("sidebar")
            let cell = tableView.makeView(withIdentifier:ident, owner:self) as? AppCell ?? AppCell()
            cell.identifier = ident
            if row == 0 {
                cell.set(title:"All apps",image:UI.symbol("square.grid.2x2.fill","All apps",size:16),
                         total:all.count,muted:false,all:true)
            } else if apps.indices.contains(row-1) {
                let item = apps[row-1]
                cell.set(title:item.name,image:icon(for:item.id),total:item.commands.count,
                         muted:app.muted.contains(item.id),all:false)
            }
            return cell
        }
        guard results.indices.contains(row) else { return nil }
        let ident = NSUserInterfaceItemIdentifier("command")
        let cell = tableView.makeView(withIdentifier:ident,owner:self) as? ShortcutCell ?? ShortcutCell()
        cell.identifier = ident
        let result = results[row]
        cell.set(result,image:icon(for:result.appID),all:filterID == nil)
        return cell
    }
    func tableViewSelectionDidChange(_ notification:Notification) {
        guard !refreshing, notification.object as? NSTableView === sideTable else { return }
        let row = sideTable.selectedRow
        guard row >= 0 else { return }
        filterID = apps.indices.contains(row-1) ? apps[row-1].id : nil
        updateControls()
        filter(resetPosition:true)
    }
    func controlTextDidChange(_ obj:Notification) { filter(resetPosition:true) }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)), !results.isEmpty {
            window?.makeFirstResponder(rowsTable)
            rowsTable.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            rowsTable.scrollRowToVisible(0)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)), let first = results.first {
            app.preview(first.command)
            return true
        }
        return false
    }
    @objc private func previewRow() {
        let row = rowsTable.clickedRow
        if results.indices.contains(row) { app.preview(results[row].command) }
    }
    private func previewSelection() {
        let row = rowsTable.selectedRow
        if results.indices.contains(row) { app.preview(results[row].command) }
    }
    @objc private func openSettings() { app.showSettings() }
    @objc private func showDemo() { app.demo() }
    @objc private func toggle() { app.togglePause() }
    @objc private func toggleMute() { if let filterID { app.toggleMute(filterID) } }
    @objc private func reload() { app.library.refresh() }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height, side:CGFloat = 231, pad:CGFloat = 25
        let x = side+pad, span = w-side-pad*2
        sidebar.frame = NSRect(x:0,y:0,width:side,height:h)
        divider.frame = NSRect(x:side-0.5,y:0,width:0.5,height:h)
        appIcon.frame = NSRect(x:15,y:42,width:48,height:48)
        brand.frame = NSRect(x:69,y:46,width:side-78,height:22)
        indicator.frame = NSRect(x:71,y:73,width:8,height:8)
        state.frame = NSRect(x:84,y:69,width:side-89,height:17)
        appsLabel.frame = NSRect(x:20,y:108,width:side-40,height:17)
        sideScroll.frame = NSRect(x:10,y:132,width:side-20,height:h-190)
        sideFooter.frame = NSRect(x:16,y:h-52,width:side-32,height:0.5)
        prefs.frame = NSRect(x:15,y:h-42,width:112,height:30)
        pause.frame = NSRect(x:side-48,y:h-39,width:24,height:24)

        let extra:CGFloat = mute.isHidden ? 0 : 99
        let offset:CGFloat = banner.isHidden ? 0 : 106
        heading.frame = NSRect(x:x,y:36,width:span-125-extra,height:33)
        detail.frame = NSRect(x:x+1,y:73,width:span,height:19)
        demo.frame = NSRect(x:w-pad-111,y:39,width:115,height:34)
        mute.frame = NSRect(x:w-pad-210,y:39,width:98,height:34)
        banner.frame = NSRect(x:x,y:104,width:span,height:90)
        search.frame = NSRect(x:x,y:105+offset,width:span-(refresh.isHidden ? 0 : 39),height:32)
        refresh.frame = NSRect(x:w-pad-30,y:109+offset,width:26,height:25)
        instruction.frame = NSRect(x:x+2,y:151+offset,width:span-110,height:17)
        matches.frame = NSRect(x:w-pad-110,y:151+offset,width:108,height:17)
        rowsScroll.frame = NSRect(x:x,y:176+offset,width:span,height:h-226-offset)
        rule.frame = NSRect(x:x,y:h-48,width:span,height:0.5)
        legend.frame = NSRect(x:x+4,y:h-34,width:span-6,height:20)
        emptyTitle.frame = NSRect(x:x,y:rowsScroll.frame.midY-25,width:span,height:23)
        emptyText.frame = NSRect(x:x,y:rowsScroll.frame.midY+6,width:span,height:21)
    }
}
