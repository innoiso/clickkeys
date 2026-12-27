import AppKit
import KeyCore

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 255)/255,
                  green: CGFloat((rgb >> 8) & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: alpha)
    }
}
enum Drawing {
    static func measure(_ label: String, font: NSFont) -> CGFloat {
        ceil((label as NSString).size(withAttributes: [.font:font]).width)
    }
    static func text(_ value: String, in rect: NSRect, font: NSFont, color: NSColor,
                     alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(in: rect, withAttributes: [.font:font, .foregroundColor:color, .paragraphStyle:style])
    }

    static func capFont(_ label: String, big: Bool) -> NSFont {
        let complex = label.count > 1
        return .systemFont(ofSize: big ? (complex ? 14 : 19) : (complex ? 11.5 : 14),
                           weight: complex ? .medium : .semibold)
    }
    static func capWidth(_ label: String, big: Bool) -> CGFloat {
        max(big ? 35 : 25, measure(label, font: capFont(label, big: big)) + (big ? 17 : 13))
    }
    static func keysWidth(_ keys: Shortcut, big: Bool) -> CGFloat {
        keys.caps.reduce(CGFloat(0)) { $0 + capWidth($1, big: big) } + CGFloat(keys.caps.count - 1) * (big ? 5 : 4)
    }
    static func caps(_ keys: Shortcut, right: CGFloat, midY: CGFloat, big: Bool) {
        let height: CGFloat = big ? 35 : 25
        let radius: CGFloat = big ? 8 : 6
        var x = right - keysWidth(keys, big: big)
        for label in keys.caps {
            let width = capWidth(label, big: big)
            let rect = NSRect(x: x, y: (midY - height/2).rounded(), width: width, height: height)
            let shadow = NSBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: -1.5), xRadius: radius, yRadius: radius)
            (big ? NSColor(rgb: 0x8291aa) : NSColor.labelColor.withAlphaComponent(0.14)).setFill()
            shadow.fill()
            let face = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            (big ? NSColor(rgb: 0xf6f8ff) : NSColor.controlBackgroundColor).setFill()
            face.fill()
            (big ? NSColor.white.withAlphaComponent(0.8) : NSColor.labelColor.withAlphaComponent(0.18)).setStroke()
            face.lineWidth = 0.8
            face.stroke()
            let font = capFont(label, big: big)
            let lineHeight = ceil(font.ascender - font.descender + font.leading)
            let baseline = (rect.midY - lineHeight/2).rounded()
            text(label, in: NSRect(x: x, y: baseline-1, width:width, height:lineHeight+1),
                 font: font, color: big ? NSColor(rgb: 0x1b2945) : NSColor.labelColor, alignment: .center)
            x += width + (big ? 5 : 4)
        }
    }
}

final class HintCard: NSView {
    private let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    private let detailFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private var command: Command?
    private let badgeFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    private var confirmation = false
    var keysWidth: CGFloat = 0
    var textWidth: CGFloat = 0

    func set(_ command: Command, confirmation: Bool = false) -> NSSize {
        self.command = command
        self.confirmation = confirmation
        keysWidth = Drawing.keysWidth(command.shortcut, big:true)
        textWidth = min(250, max(78, Drawing.measure(command.title, font:titleFont),
                                 Drawing.measure(command.shortcut.spoken, font:detailFont))) + 2
        let size = confirmation
            ? NSSize(width: 42 + Drawing.measure(command.shortcut.symbols, font:badgeFont), height: 28)
            : NSSize(width: 16 + textWidth + 18 + keysWidth + 14, height: 65)
        setFrameSize(size)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel((confirmation ? "Shortcut detected, " : "") + command.accessibilityLabel)
        needsDisplay = true
        return size
    }
    private func drawBadge(_ shortcut: Shortcut) {
        let shape = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5), xRadius:14, yRadius:14)
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        NSColor(rgb:0x20242d, alpha:opaque ? 1 : 0.88).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        shape.lineWidth = 0.75
        shape.stroke()
        let check = NSBezierPath()
        check.move(to:NSPoint(x:11,y:14))
        check.line(to:NSPoint(x:14.5,y:10.5))
        check.line(to:NSPoint(x:21,y:18))
        check.lineWidth = 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor(rgb:0x92e7c4).setStroke()
        check.stroke()
        Drawing.text(shortcut.symbols, in:NSRect(x:28,y:5,width:bounds.width-38,height:18),
                     font:badgeFont,color:.white)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let command else { return }
        if confirmation { drawBadge(command.shortcut); return }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 15, yRadius: 15)
        NSGradient(starting:NSColor(rgb:0x152036, alpha:0.99),
                   ending:NSColor(rgb:0x25334f, alpha:0.99))?.draw(in: shape, angle: 75)
        NSColor.white.withAlphaComponent(0.23).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        Drawing.text(command.title, in: NSRect(x:16,y:32,width:textWidth,height:20),
                     font:titleFont,color:.white)
        Drawing.text(command.shortcut.spoken, in:NSRect(x:16,y:12,width:textWidth,height:17),
                     font:detailFont,color:NSColor(rgb:0xbacdf7))
        Drawing.caps(command.shortcut, right:bounds.width-14, midY:bounds.midY, big:true)
    }
}

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class HintPresenter {
    private let card = HintCard()
    private lazy var panel: NSPanel = {
        let panel = PassivePanel(contentRect:.zero, styleMask:[.borderless, .nonactivatingPanel],
                                 backing:.buffered, defer:true)
        panel.contentView = card
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        return panel
    }()
    private var generation: UInt64 = 0
    private var timeout: DispatchWorkItem?

    func show(_ command: Command, quartzPoint: CGPoint?, centered: Bool, duration: TimeInterval,
              confirmation: ConfirmationSettings.Position? = nil) {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return }
        let cursor = quartzPoint.map { HintPlacement.screenPoint($0, primaryTop: primary.frame.maxY) } ?? NSEvent.mouseLocation
        let pointerScreen = screens.first { NSMouseInRect(cursor, $0.frame, false) }
        let useMain = confirmation != nil && confirmation != .pointer
        let screen = (useMain ? NSScreen.main : pointerScreen) ?? pointerScreen ?? primary
        generation &+= 1
        let current = generation
        timeout?.cancel()
        let window = panel
        let size = card.set(command, confirmation:confirmation != nil)
        let frame = confirmation.map {
            HintPlacement.badge(at:cursor, size:size, visible:screen.visibleFrame, position:$0)
        } ?? HintPlacement.frame(at:cursor, size:size, visible:screen.visibleFrame, centered:centered)
        window.hasShadow = confirmation == nil
        window.setFrame(frame, display:true)
        window.invalidateShadow()
        window.alphaValue = 1
        window.orderFrontRegardless()

        let close = DispatchWorkItem { [weak self] in
            guard let self, self.generation == current else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.dismiss()
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.14
                    self.panel.animator().alphaValue = 0
                } completionHandler: { [weak self] in
                    guard let self, self.generation == current else { return }
                    self.panel.orderOut(nil)
                }
            }
        }
        timeout = close
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: close)
    }

    func dismiss() {
        generation &+= 1
        timeout?.cancel()
        timeout = nil
        panel.orderOut(nil)
    }
}
