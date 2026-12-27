import AppKit
import ApplicationServices
import KeyCore

/// This object and its callbacks live on the main thread. It only subscribes
/// to left mouse presses/releases in other processes. It cannot block them.
final class ClickWatcher {
    private struct Candidate {
        let pid: pid_t
        let appID: String
        let target: ClickTarget
        var frame: CGRect?
    }
    private let reader = DispatchQueue(label: "ClickKeys.hit", qos: .userInitiated)
    private var monitor: Any?
    private var observer: MenuObserver?
    private var serial: UInt64 = 0
    private var press: Press?
    private var releaseDeadline: Timer?
    private var pending: Candidate?
    private var blocked = Set<String>()
    private let configuration: LocalConfiguration
    init(configuration: LocalConfiguration) { self.configuration = configuration }
    var index: ((String) -> AppIndex?)?
    var show: ((String, Command, CGPoint) -> Void)?
    var discovered: ((String, [Command]) -> Void)?
    var running: Bool { monitor != nil }

    @discardableResult func start(excluding ids: Set<String>) -> Bool {
        blocked = ids
        guard monitor == nil, AXIsProcessTrusted() else { return running }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) {
            [weak self] event in self?.handle(event)
        }
        return running
    }

    func focus(_ app: NSRunningApplication?) {
        if let app, observer?.pid == app.processIdentifier { return }
        observer?.stop()
        observer = nil
        guard running, let app, app.activationPolicy == .regular, let id = app.bundleIdentifier,
              !blocked.contains(id), !AppPolicy.isPrivate(id) else { return }
        let listener = MenuObserver(pid: app.processIdentifier, id: id)
        observer = listener
        listener.hasGesture = { [weak self] in self?.press != nil }
        listener.selected = { [weak self, weak listener] row in
            guard let self, let listener, self.press != nil else { return }
            self.offer(Candidate(pid: listener.pid, appID: id, target: row.target, frame: row.frame))
        }
        listener.discovered = { [weak self] rows in self?.discovered?(id, rows) }
        listener.start()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observer?.stop()
        observer = nil
        reset()
    }

    private func reset() {
        serial &+= 1
        releaseDeadline?.invalidate()
        releaseDeadline = nil
        press = nil
        pending = nil
    }
    private func expire(after interval: TimeInterval) {
        releaseDeadline?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.reset() }
        releaseDeadline = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func handle(_ event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let point = event.cgEvent?.location, running else { return }
        if event.type == .leftMouseDown {
            reset()
            // Modified clicks often perform a different action (e.g. Option + close).
            guard event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty,
                  event.clickCount <= 1, AXIsProcessTrusted() else { return }
            press = Press(at: point, time: now, delayedControls: configuration.delayedControls)
            let sequence = serial
            expire(after: 45)
            read(at: point, sequence: sequence)
            // Warm the asynchronous Electron hit test while the button is
            // still down. Back and Forward may disable on the final step.
            if let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
               configuration.delayedControls.contains(id), !blocked.contains(id) {
                let pid = app.processIdentifier
                DispatchQueue.main.asyncAfter(deadline:.now()+0.019) { [weak self] in
                    guard let self, self.running, self.serial == sequence, self.pending == nil,
                          self.press?.canResolveBeforeRelease(in:id,now:ProcessInfo.processInfo.systemUptime) == true,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    self.read(at:point, sequence:sequence, retryPID:pid)
                }
            }
        } else {
            guard let gesture = press, gesture.ended == nil else { return }
            press?.release(at: point, time: now)
            if let listener = observer, let row = listener.hit(at: point) {
                offer(Candidate(pid: listener.pid, appID: listener.id, target: row.target, frame: row.frame))
            } else {
                presentIfReady()
            }
            if press != nil {
                expire(after: 0.68)
                recheckControl(at: point, sequence: serial)
            }
        }
    }

    /// Electron may answer the first hit with a broad AXGroup and populate
    /// its row cache asynchronously. Check again after release. The serial
    /// invalidates both attempts as soon as a hint shows or another click starts.
    private func recheckControl(at point: CGPoint, sequence: UInt64) {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
              !blocked.contains(id), pending?.frame == nil,
              press?.canRecheckControl(in:id, now:ProcessInfo.processInfo.systemUptime) == true else { return }
        let pid = app.processIdentifier
        for delay in [0.012, 0.095] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                guard let self, self.running, self.serial == sequence, self.pending?.frame == nil,
                      self.press?.canRecheckControl(in:id, now:ProcessInfo.processInfo.systemUptime) == true,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                self.read(at:point, sequence:sequence, retryPID:pid)
            }
        }
    }

    private func read(at point: CGPoint, sequence: UInt64, retryPID: pid_t? = nil) {
        let exclusions = blocked
        let configuration = self.configuration
        let requested = ProcessInfo.processInfo.systemUptime
        reader.async { [weak self] in
            guard ProcessInfo.processInfo.systemUptime - requested < 0.20,
                  let element = AX.hit(point), let pid = AX.pid(element),
                  retryPID == nil || retryPID == pid,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let id = app.bundleIdentifier, !AppPolicy.isPrivate(id), !exclusions.contains(id),
                  retryPID == nil || configuration.delayedControls.contains(id),
                  let target = HitReader.target(element, appID:id, at:point, retry:retryPID != nil,
                                                configuration:configuration) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.serial == sequence else { return }
                if retryPID != nil, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { return }
                self.offer(Candidate(pid: pid, appID: id, target: target))
            }
        }
    }

    private func offer(_ candidate: Candidate) {
        guard let press, !press.consumed, !blocked.contains(candidate.appID) else { return }
        if let frame = candidate.frame, let end = press.end, !frame.insetBy(dx: -1, dy: -1).contains(end) {
            return
        }
        if pending?.frame != nil && candidate.frame == nil { return }
        pending = candidate
        presentIfReady()
    }

    private func presentIfReady() {
        guard running, let candidate = pending, let point = press?.end,
              let app = index?(candidate.appID) ?? temporaryIndex(candidate),
              let command = Matcher.match(candidate.target, app: app, configuration: configuration),
              press?.accept(now: ProcessInfo.processInfo.systemUptime,
                            menu: candidate.target.role == kAXMenuItemRole, frame: candidate.frame) == true
        else { return }
        pending = nil
        show?(candidate.appID, command, point)
        reset()
    }

    private func temporaryIndex(_ candidate: Candidate) -> AppIndex? {
        guard let app = NSRunningApplication(processIdentifier: candidate.pid), app.bundleIdentifier == candidate.appID
        else { return nil }
        return AppIndex(id: candidate.appID, name: app.localizedName ?? candidate.appID, commands: [])
    }
}
