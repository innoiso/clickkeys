import CoreGraphics

public enum HintPlacement {
    public static func badge(at pointer: CGPoint, size: CGSize, visible: CGRect,
                             position: ConfirmationSettings.Position) -> CGRect {
        if position == .topRight {
            let width = min(size.width, max(0, visible.width - 32))
            let height = min(size.height, max(0, visible.height - 28))
            return CGRect(x: (visible.maxX - width - 16).rounded(),
                          y: (visible.maxY - height - 14).rounded(), width: width, height: height)
        }
        return frame(at: pointer, size: size, visible: visible, centered: position == .bottom)
    }

    public static func screenPoint(_ quartz: CGPoint, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: quartz.x, y: primaryTop - quartz.y)
    }

    public static func frame(at click: CGPoint, size: CGSize, visible: CGRect, centered: Bool) -> CGRect {
        let bounds = visible.insetBy(dx: 12, dy: 12)
        let width = min(size.width, bounds.width)
        let height = min(size.height, bounds.height)
        var x = centered ? bounds.midX - width/2 : click.x + 16
        var y = centered ? bounds.minY + 52 : click.y - height - 19
        if !centered && x + width > bounds.maxX { x = click.x - width - 16 }
        if !centered && y < bounds.minY { y = click.y + 19 }
        return CGRect(x: min(max(x, bounds.minX), bounds.maxX - width).rounded(),
                      y: min(max(y, bounds.minY), bounds.maxY - height).rounded(),
                      width: width, height: height)
    }
}
