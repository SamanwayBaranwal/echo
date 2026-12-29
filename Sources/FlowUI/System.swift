import AppKit
import ApplicationServices
import FlowCore

/// Listens for the dictation key everywhere. Needs the Accessibility permission.
@MainActor final class HotkeyMonitor {
    var choice: HotkeyChoice = .fn
    var logic = HotkeyLogic()
    var onAction: ((HotkeyLogic.Action) -> Void)?
    var onPasteLast: (() -> Void)?
    var isBusy: () -> Bool = { false }          // Esc also cancels while text is being prepared
    private var tap: CFMachPort?
    private var isDown = false
    var tail = TypedTail()
    private var clicks: Any?

    var running: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() -> Bool {
        if running { return true }
        if let tap { CFMachPortInvalidate(tap) }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: CGEventMask(mask), callback: { _, type, event, me in
            let m = Unmanaged<HotkeyMonitor>.fromOpaque(me!).takeUnretainedValue()
            return MainActor.assumeIsolated { m.handle(type, event) } ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // A click may move the cursor. Clicks on Echo's own bar are not reported here.
        if clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.tail.forget() }
            }
        }
        return true
    }

    /// Follows typing after a dictation, so the next one still knows what it continues. Nothing is stored or logged.
    private func follow(_ code: Int64, _ e: CGEvent) {
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        guard tail.before(app: app) != nil, code != 53 else { return }
        if e.flags.contains(.maskCommand), code == 48 { return }                     // switching apps leaves the cursor alone
        if !e.flags.intersection([.maskCommand, .maskControl]).isEmpty { return tail.key(nil, app: app) }
        switch code {
        case 51: tail.key(e.flags.contains(.maskAlternate) ? nil : "\u{8}", app: app)
        case 36, 76: tail.key("\n", app: app)
        default:
            var n = 0, u = [UniChar](repeating: 0, count: 4)
            e.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &n, unicodeString: &u)
            let c = String(utf16CodeUnits: u, count: n).first
            tail.key(c.flatMap { $0.unicodeScalars.first!.value >= 32 && !(0xF700...0xF8FF).contains($0.unicodeScalars.first!.value) && $0 != "\u{7F}" ? $0 : nil }, app: app)
        }
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let code = e.getIntegerValueField(.keyboardEventKeycode), flags = e.flags
        if e.getIntegerValueField(.eventSourceUserData) == TextTarget.mark { return false }     // typed by Echo itself
        if type == .flagsChanged {
            let (key, bit): (Int64, UInt64) = switch choice {
            case .fn: (63, CGEventFlags.maskSecondaryFn.rawValue)
            case .rightOption: (61, 0x40)
            case .rightCommand: (54, 0x10)
            }
            if code == key {
                let down = flags.rawValue & bit != 0
                guard down != isDown else { return false }
                isDown = down
                return send(down ? .down(control: flags.contains(.maskControl)) : .up)
            }
            if (code == 59 || code == 62), flags.contains(.maskControl) { return send(.control) }
            return false
        }
        if code == 9, flags.contains(.maskControl), flags.contains(.maskCommand) {
            if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { onPasteLast?() }
            return true
        }
        if code == 53, isBusy() { logic.reset(); onAction?(.cancel); return true }
        if send(.key(code)) { return true }
        follow(code, e)
        return false
    }

    private func send(_ event: HotkeyLogic.Event) -> Bool {
        let (action, swallow) = logic.handle(event, at: ProcessInfo.processInfo.systemUptime)
        if action != .none { onAction?(action) }
        if logic.awaitingSecondTap {
            DispatchQueue.main.asyncAfter(deadline: .now() + HotkeyLogic.tapWindow + 0.02) { [weak self] in _ = self?.send(.tick) }
        }
        return swallow
    }
}

/// Reads from and writes to whatever text field has focus.
@MainActor enum TextTarget {
    private static func focused() -> AXUIElement? {
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.3)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &v) == .success, let v else { return nil }
        let el = v as! AXUIElement
        AXUIElementSetMessagingTimeout(el, 0.3)
        return el
    }

    static let mark: Int64 = 0x4D75726D

    /// The text around the cursor, when the app shares it.
    static func context() -> (before: String, after: String)? {
        guard let el = focused() else { return nil }
        var v: CFTypeRef?, range = CFRange()
        guard AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &v) == .success, let v,
              AXValueGetValue(v as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        func text(_ location: Int, _ length: Int) -> String? {
            guard length > 0 else { return "" }
            var r = CFRange(location: location, length: length), s: CFTypeRef?
            guard let p = AXValueCreate(.cfRange, &r),
                  AXUIElementCopyParameterizedAttributeValue(el, kAXStringForRangeParameterizedAttribute as CFString, p, &s) == .success
            else { return nil }
            return s as? String
        }
        let n = min(200, range.location)
        guard let before = text(range.location - n, n) else { return nil }
        var total: CFTypeRef?
        AXUIElementCopyAttributeValue(el, kAXNumberOfCharactersAttribute as CFString, &total)
        let end = range.location + range.length, left = ((total as? Int) ?? end) - end
        return (before, text(end, min(40, max(0, left))) ?? "")
    }

    static func selection() async -> String? {
        var v: CFTypeRef?
        if let el = focused(), AXUIElementCopyAttributeValue(el, kAXSelectedTextAttribute as CFString, &v) == .success,
           let s = v as? String, !s.isEmpty { return s }
        // Apps that don't report it: copy, then put the clipboard back.
        let pb = NSPasteboard.general, saved = snapshot(pb), before = pb.changeCount
        press(8)
        for _ in 0..<12 where pb.changeCount == before { try? await Task.sleep(for: .milliseconds(25)) }
        guard pb.changeCount != before else { return nil }
        let s = pb.string(forType: .string)
        restore(pb, saved)
        return s?.isEmpty == false ? s : nil
    }

    static func paste(_ text: String, deleting: Int = 0) async {
        for _ in 0..<deleting { press(51, []) }
        let pb = NSPasteboard.general, saved = snapshot(pb)
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: .init("org.nspasteboard.TransientType"))   // clipboard managers skip it
        pb.writeObjects([item])
        let mine = pb.changeCount
        press(9)
        try? await Task.sleep(for: .milliseconds(500))
        if pb.changeCount == mine { restore(pb, saved) }
    }

    private static func press(_ key: CGKeyCode, _ flags: CGEventFlags = .maskCommand) {
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
            e?.flags = flags
            e?.setIntegerValueField(.eventSourceUserData, value: mark)
            e?.post(tap: .cgSessionEventTap)
        }
    }
    private static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { old in
            let new = NSPasteboardItem()
            for t in old.types { if let d = old.data(forType: t) { new.setData(d, forType: t) } }
            return new
        }
    }
    private static func restore(_ pb: NSPasteboard, _ items: [NSPasteboardItem]) {
        pb.clearContents()
        if !items.isEmpty { pb.writeObjects(items) }
    }
}
