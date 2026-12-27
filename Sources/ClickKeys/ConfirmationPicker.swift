import AppKit
import KeyCore

/// A snapshot of the same shortcuts the listener can actually match. A
/// background menu refresh must not move rows under the user's pointer.
final class ConfirmationPicker: NSWindow, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private struct Option {
        let id: String
        let row: SearchRow
    }
    private let search = NSSearchField()
    private let selectedOnly = NSButton(checkboxWithTitle:"Selected only", target:nil, action:nil)
    private let count = UI.label("",size:12.5,weight:.medium,color:.secondaryLabelColor)
    private let empty = UI.label("No matching shortcuts",size:14,weight:.medium,color:.secondaryLabelColor)
    private let table = ShortcutTable()
    private var entries: [Option] = []
    private var results: [Option] = []
    private var icons: [String: NSImage] = [:]
    private(set) var choices: Set<String>

    init(app: AppDelegate) {
        choices = app.confirmations.selected
        super.init(contentRect:NSRect(x:0,y:0,width:610,height:515),styleMask:[.titled],backing:.buffered,defer:false)
        title = "Choose shortcuts"
        isReleasedWhenClosed = false
        let view = contentView!
        func place(_ child: NSView, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            child.frame = NSRect(x:x,y:y,width:w,height:h)
            view.addSubview(child)
        }
        place(UI.label("Choose shortcuts to confirm",size:17,weight:.semibold),22,469,560,25)
        place(UI.label("Each checkmark applies only in the listed app. Muted apps stay silent.",
                       size:12.5,color:.secondaryLabelColor),22,446,564,20)
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.placeholderString = "Search actions, apps, or keys"
        search.setAccessibilityLabel("Search shortcuts to confirm")
        search.controlSize = .large
        place(search,22,400,417,32)
        selectedOnly.target = self
        selectedOnly.action = #selector(filterChanged)
        place(selectedOnly,461,404,132,24)
        let scroll = UI.scroll(table,sidebar:false)
        place(scroll,18,65,574,318)
        let check = NSTableColumn(identifier:.init("choice"))
        check.minWidth = 30
        check.width = 30
        check.maxWidth = 30
        check.resizingMask = []
        table.addTableColumn(check)
        table.moveColumn(1,toColumn:0)
        table.setAccessibilityLabel("Shortcuts to confirm")
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(tappedRow)
        table.onReturn = { [weak self] in
            if let self { self.toggle(self.table.selectedRow) }
        }
        table.allowsSpaceToggle = true
        table.sizeLastColumnToFit()
        place(Separator(),22,388,566,1)
        place(Separator(),22,61,566,1)
        empty.alignment = .center
        place(empty,22,215,566,23)
        place(count,22,20,206,20)
        let reset = UI.button("My Dot only",target:self,#selector(resetSelection))
        reset.toolTip = "Restore the default selection"
        place(reset,227,13,133,34)
        let cancel = UI.button("Cancel",target:self,#selector(cancelSelection))
        cancel.keyEquivalent = "\u{1b}"
        place(cancel,385,13,104,34)
        let done = UI.button("Done",target:self,#selector(saveSelection))
        done.keyEquivalent = "\r"
        place(done,491,13,102,34)

        var available = ConfirmationSettings()
        available.scope = .all
        let keys = app.confirmationKeys
        var seen = Set<String>()
        for index in app.library.apps.values {
            let commands = ConfirmationTable(app:index, settings:available, keys:keys).commands
            for command in commands {
                let id = ConfirmationSettings.actionID(appID:index.id,command:command)
                if seen.insert(id).inserted {
                    entries.append(Option(id:id, row:SearchRow(app:index,command:command)))
                }
            }
        }
        let saved = choices
        entries.sort {
            let a = saved.contains($0.id), b = saved.contains($1.id)
            if a != b { return a }
            if $0.row.appName != $1.row.appName {
                return $0.row.appName.localizedCaseInsensitiveCompare($1.row.appName) == .orderedAscending
            }
            return $0.row.command.signature.localizedStandardCompare($1.row.command.signature) == .orderedAscending
        }
        filterChanged()
    }

    func focusSearch() { makeFirstResponder(search) }
    func controlTextDidChange(_ obj:Notification) { filterChanged() }
    @objc private func filterChanged() {
        let terms = SearchRow.terms(search.stringValue)
        results = entries.filter { (selectedOnly.state == .off || choices.contains($0.id)) && $0.row.matches(terms) }
        table.deselectAll(nil)
        table.reloadData()
        if !results.isEmpty { table.scrollRowToVisible(0) }
        empty.isHidden = !results.isEmpty
        empty.stringValue = selectedOnly.state == .on && choices.isEmpty
            ? "Uncheck Selected only to choose shortcuts." : "No matching shortcuts"
        updateCount()
    }
    private func updateCount() {
        let missing = choices.subtracting(entries.map(\.id)).count
        count.stringValue = "\(choices.count) selected" + (missing == 0 ? "" : " · \(missing) unavailable")
    }
    @objc private func resetSelection() {
        choices = [ConfirmationSettings.myDot]
        search.stringValue = ""
        selectedOnly.state = .on
        filterChanged()
    }
    @objc private func cancelSelection() { sheetParent?.endSheet(self,returnCode:.cancel) }
    @objc private func saveSelection() { sheetParent?.endSheet(self,returnCode:.OK) }
    func numberOfRows(in tableView:NSTableView) -> Int { results.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard results.indices.contains(row), let column = tableColumn else { return nil }
        let entry = results[row]
        let result = entry.row
        let ident = column.identifier
        if ident.rawValue == "choice" {
            let check = table.makeView(withIdentifier:ident,owner:self) as? NSButton
                ?? NSButton(checkboxWithTitle:"",target:self,action:#selector(checkAction(_:)))
            check.identifier = ident
            check.setAccessibilityLabel("Confirm " + result.appName + ", " + result.command.accessibilityLabel)
            check.state = choices.contains(entry.id) ? .on : .off
            return check
        }
        let cell = table.makeView(withIdentifier:ident,owner:self) as? ShortcutCell ?? ShortcutCell()
        cell.identifier = ident
        if icons[result.appID] == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:result.appID) {
            let image = NSWorkspace.shared.icon(forFile:url.path)
            image.size = NSSize(width:32,height:32)
            icons[result.appID] = image
        }
        cell.set(result,image:icons[result.appID],all:true)
        return cell
    }
    @objc private func checkAction(_ sender:NSButton) { toggle(table.row(for:sender)) }
    @objc private func tappedRow() {
        if table.clickedColumn == 1 { toggle(table.clickedRow) }
    }
    private func toggle(_ row: Int) {
        guard results.indices.contains(row) else { return }
        let id = results[row].id
        if !choices.insert(id).inserted { choices.remove(id) }
        if selectedOnly.state == .on {
            results.remove(at:row)
            table.reloadData()
            empty.isHidden = !results.isEmpty
            if !results.isEmpty { table.selectRowIndexes(IndexSet(integer:min(row,results.count-1)),byExtendingSelection:false) }
        } else {
            table.reloadData(forRowIndexes:IndexSet(integer:row),columnIndexes:IndexSet(integer:0))
        }
        updateCount()
    }
}
