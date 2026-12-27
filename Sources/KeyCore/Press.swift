import Foundation
import CoreGraphics

/// Transient state for exactly one physical press. Hints are never emitted
/// on mouse-down, for an ordinary drag, or for a keyboard menu selection.
public struct Press {
    public private(set) var start: CGPoint
    public private(set) var end: CGPoint?
    public private(set) var started: TimeInterval
    public private(set) var ended: TimeInterval?
    public private(set) var consumed = false
    private let delayedControls: Set<String>
    public init(at point: CGPoint, time: TimeInterval,
                delayedControls: Set<String> = [ChatGPTBindings.bundleID]) {
        self.delayedControls = delayedControls
        start = point
        started = time
    }
    public mutating func release(at point: CGPoint, time: TimeInterval) {
        if ended == nil, time >= started {
            end = point
            ended = time
        }
    }
    public var isClick: Bool {
        guard let end else { return false }
        return hypot(end.x-start.x, end.y-start.y) <= 7
    }
    /// A Chromium accessibility hit can initially be the web container.
    /// Only recheck a short, completed, unconsumed click in a supported app.
    public func canRecheckControl(in appID: String, now: TimeInterval) -> Bool {
        guard delayedControls.contains(appID), !consumed, isClick, let ended else { return false }
        return ended - started < 1.5 && now >= ended && now - ended < 0.38
    }
    public func canResolveBeforeRelease(in appID: String, now: TimeInterval) -> Bool {
        delayedControls.contains(appID) && !consumed && ended == nil &&
        now >= started && now - started < 0.2
    }
    public mutating func accept(now: TimeInterval, menu: Bool, frame: CGRect? = nil) -> Bool {
        guard !consumed, let end, let ended, now - ended <= 0.65,
              now >= ended, ended - started < (menu ? 45 : 1.5),
              isClick || (menu && frame != nil) else { return false }
        if let frame, !frame.insetBy(dx: -1, dy: -1).contains(end) { return false }
        consumed = true
        return true
    }
}
