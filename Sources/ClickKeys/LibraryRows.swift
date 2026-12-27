import AppKit
import KeyCore

enum UI {
    static func symbol(_ name: String, _ description: String, size: CGFloat = 15,
                       weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }
    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                      color: NSColor = .labelColor) -> NSTextField {
        let value = NSTextField(labelWithString: text)
        value.font = .systemFont(ofSize: size, weight: weight)
        value.lineBreakMode = .byTruncatingTail
        value.textColor = color
        value.isSelectable = false
        return value
    }
    static func button(_ title: String, icon: String? = nil, target: AnyObject, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: 13, weight: .medium)
        if let icon {
            button.image = symbol(icon, title, size: 13)
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
        }
        return button
    }
    static func iconButton(_ name: String, _ help: String, target: AnyObject, _ action: Selector) -> NSButton {
        let button = NSButton(image: symbol(name, help, size: 15) ?? NSImage(), target: target, action: action)
        button.isBordered = false
        button.bezelStyle = .accessoryBarAction
        button.toolTip = help
        button.setAccessibilityLabel(help)
        button.contentTintColor = .secondaryLabelColor
        return button
    }
    static func scroll(_ table: NSTableView, sidebar: Bool) -> NSScrollView {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 100
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.headerView = nil
        table.focusRingType = .none
        table.allowsColumnReordering = false
        table.allowsColumnResizing = false
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = !sidebar
        table.backgroundColor = .clear
        table.style = .plain
        table.intercellSpacing = NSSize(width: 0, height: sidebar ? 3 : 0)
        table.rowHeight = sidebar ? 35 : 55
        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = table
        return scroll
    }
}

final class Separator: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }
}

final class SidebarRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 0), xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        shape.fill()
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

final class AppCell: NSTableCellView {
    private let icon = NSImageView()
    private let name = UI.label("", size:13, weight:.medium)
    private let count = UI.label("", size:11.5, weight:.medium, color:.secondaryLabelColor)
    private let mute = NSImageView()
    override init(frame: NSRect) {
        super.init(frame:frame)
        [icon,name,count,mute].forEach { addSubview($0) }
        icon.imageScaling = .scaleProportionallyUpOrDown
        mute.image = UI.symbol("speaker.slash.fill", "Muted", size: 11)
        mute.contentTintColor = .secondaryLabelColor
        count.alignment = .right
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(title: String, image: NSImage?, total: Int, muted: Bool, all: Bool) {
        name.stringValue = title
        count.stringValue = String(total)
        name.font = .systemFont(ofSize: 13, weight: all ? .semibold : .medium)
        icon.image = image
        icon.contentTintColor = all ? .controlAccentColor : nil
        mute.isHidden = !muted
        count.isHidden = muted
        toolTip = muted ? title + " · Hints muted" : title
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        setAccessibilityLabel("\(title), \(total) shortcuts" + (muted ? ", muted" : ""))
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let width = bounds.width
        icon.frame = NSRect(x:9,y:bounds.midY-11,width:22,height:22)
        name.frame = NSRect(x:38,y:bounds.midY-9,width:max(10,width-81),height:18)
        count.frame = NSRect(x:width-43,y:bounds.midY-8,width:33,height:16)
        mute.frame = NSRect(x:width-29,y:bounds.midY-8,width:18,height:16)
    }
}

final class KeycapStrip: NSView {
    var shortcut: Shortcut? { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        if let shortcut { Drawing.caps(shortcut, right:bounds.maxX-2, midY:bounds.midY, big:false) }
    }
}
final class ShortcutCell: NSTableCellView {
    private let icon = NSImageView()
    private let name = UI.label("", size:14, weight:.medium)
    private let detail = UI.label("", size:11.5, color:.secondaryLabelColor)
    private let strip = KeycapStrip()
    private let rule = Separator()
    private var capsWidth: CGFloat = 0
    override init(frame:NSRect) {
        super.init(frame:frame)
        [icon,name,detail,strip,rule].forEach { addSubview($0) }
        icon.imageScaling = .scaleProportionallyUpOrDown
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ row: SearchRow, image: NSImage?, all: Bool) {
        let item = row.command
        icon.image = image
        icon.isHidden = !all
        name.stringValue = item.title
        let path = all && item.menu == row.appName ? "App menu" : item.menu
        let source = item.origin == .standard ? "Default" : (item.origin == .configured ? "Configured" : "")
        detail.stringValue = [all ? row.appName : "", path, source]
            .filter { !$0.isEmpty }.joined(separator: "  ·  ")
        strip.shortcut = item.shortcut
        capsWidth = Drawing.keysWidth(item.shortcut,big:false) + 4
        toolTip = "\(row.appName) · \(item.menu) · \(item.origin.rawValue)\n\(item.shortcut.spoken)"
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
        setAccessibilityLabel(row.appName + ", " + item.accessibilityLabel + ", " + item.menu)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let x: CGFloat = icon.isHidden ? 5 : 44
        let width = max(20, bounds.width-x-capsWidth-20)
        icon.frame = NSRect(x:4,y:bounds.midY-14,width:28,height:28)
        name.frame = NSRect(x:x,y:bounds.midY,width:width,height:19)
        detail.frame = NSRect(x:x,y:bounds.midY-18,width:width,height:17)
        strip.frame = NSRect(x:bounds.width-6-capsWidth,y:0,width:capsWidth,height:bounds.height)
        rule.frame = NSRect(x:x+1,y:0,width:max(0,bounds.width-x-6),height:0.5)
    }
}

final class ShortcutTable: NSTableView {
    var onReturn: (() -> Void)?
    var allowsSpaceToggle = false
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 || (allowsSpaceToggle && event.keyCode == 49) { onReturn?() }
        else { super.keyDown(with:event) }
    }
}
final class CommandRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:0,dy:1), xRadius:8,yRadius:8).fill()
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}
