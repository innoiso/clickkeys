import AppKit
import Carbon.HIToolbox
import KeyCore

extension ConfirmationKeys {
    /// Resolve the current layout once, before listening. Physical F-keys,
    /// arrows and other special keys also work when no layout is available.
    static func currentLayout() -> ConfirmationKeys {
        var result = ConfirmationKeys()
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return result }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return result }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())
        func key(_ code: UInt16, shift: Bool) -> String {
            var state: UInt32 = 0
            var length = 0
            var buffer = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay),
                shift ? UInt32(shiftKey >> 8) : 0, keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &state, buffer.count, &length, &buffer)
            guard status == noErr && length > 0 else { return "" }
            return String(decoding: buffer.prefix(length), as: UTF16.self)
        }
        withExtendedLifetime(source) {
            for code in UInt16(0)...127 {
                result.add(code: code, normal: key(code, shift: false), shifted: key(code, shift: true))
            }
        }
        return result
    }
}

/// An event tap scoped to the one eligible foreground process. The pass-through
/// callback never requests text, consumes a key or synthesizes an event.
final class ConfirmationWatcher {
    var detected: ((Command) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var app: NSRunningApplication?
    private var table: ConfirmationTable?
    private var cachedKeys: ConfirmationKeys?
    var keys: ConfirmationKeys {
        if let cachedKeys { return cachedKeys }
        let current = ConfirmationKeys.currentLayout()
        cachedKeys = current
        return current
    }

    var running: Bool { tap.map(CFMachPortIsValid) == true }
    func resetLayout() { cachedKeys = nil }
    func terminated(_ process: NSRunningApplication) {
        if process.processIdentifier == app?.processIdentifier { stop() }
    }

    func focus(_ target: NSRunningApplication?, index: AppIndex?,
               settings: ConfirmationSettings, muted: Set<String>) {
        guard let target, target.activationPolicy == .regular, !target.isTerminated,
              let index, index.id == target.bundleIdentifier, settings.enabled(in: index.id, muted: muted) else {
            stop()
            return
        }
        let bindings = ConfirmationTable(app: index, settings: settings, keys: keys, muted: muted)
        guard !bindings.isEmpty else { stop(); return }
        if target.processIdentifier == app?.processIdentifier, running {
            table = bindings
            return
        }
        stop()
        let mask: CGEventMask = 1 << CGEventType.keyDown.rawValue
        guard let tap = CGEvent.tapCreateForPid(pid: target.processIdentifier, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
                if let info {
                    let watcher = Unmanaged<ConfirmationWatcher>.fromOpaque(info).takeUnretainedValue()
                    if type == .keyDown { watcher.received(event) }
                    if type == .tapDisabledByTimeout, let tap = watcher.tap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        self.tap = tap
        self.source = source
        app = target
        table = bindings
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func received(_ event: CGEvent) {
        guard let table, let app else { return }
        let flags = event.flags
        // With the default selection this returns before inspecting any
        // key code unless Command is down with no other primary modifiers.
        guard table.accepts(flags), !IsSecureEventInputEnabled(),
              let code = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)),
              let command = table.match(code: code, flags: flags,
                                        isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                        fnHeld: CGEventSource.keyState(.combinedSessionState,key:UInt16(kVK_Function))),
              app.isActive, !app.isTerminated else { return }
        detected?(command)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        table = nil
        app = nil
    }
    deinit { stop() }
}
