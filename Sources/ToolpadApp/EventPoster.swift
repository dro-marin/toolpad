import Foundation
import CoreGraphics
import AppKit

/// Posts keyboard, mouse and scroll events through the HID event tap.
final class EventPoster {
    private let source: CGEventSource?
    private var lastLeftDownTime: CFAbsoluteTime = 0
    private var lastLeftDownLocation: CGPoint = .zero
    private var leftClickState: Int64 = 1
    private(set) var isLeftDown = false

    /// When set, every event carries this user-data tag so tests can recognize and swallow it.
    var debugTag: Int64?
    /// Test hook: when set, built events go here instead of being posted.
    var postSink: ((CGEvent) -> Void)?

    init() {
        source = CGEventSource(stateID: .hidSystemState)
    }

    private func post(_ event: CGEvent?) {
        guard let event else { return }
        if let debugTag {
            event.setIntegerValueField(.eventSourceUserData, value: debugTag)
        }
        if let postSink {
            postSink(event)
            return
        }
        event.post(tap: .cghidEventTap)
    }

    // MARK: Keyboard

    private struct ModifierKey {
        let keyCode: CGKeyCode
        let flag: CGEventFlags
        /// Left-hand device bit (NX_DEVICEL…KEYMASK) that a real key press also carries.
        let deviceFlag: CGEventFlags

        var allFlags: CGEventFlags { flag.union(deviceFlag) }
    }

    /// Hardware modifier order, so chords look like real keys to menus, panels and system shortcuts.
    private static let modifierKeys: [ModifierKey] = [
        ModifierKey(keyCode: 59, flag: .maskControl, deviceFlag: CGEventFlags(rawValue: 0x01)),
        ModifierKey(keyCode: 58, flag: .maskAlternate, deviceFlag: CGEventFlags(rawValue: 0x20)),
        ModifierKey(keyCode: 56, flag: .maskShift, deviceFlag: CGEventFlags(rawValue: 0x02)),
        ModifierKey(keyCode: 55, flag: .maskCommand, deviceFlag: CGEventFlags(rawValue: 0x08)),
    ]

    /// Worked out from the key, not read from a new event: those inherit the bits of the last
    /// arrow pressed, which would turn the next shortcut into a different one.
    private static func hardwareFlags(for keyCode: CGKeyCode) -> CGEventFlags {
        switch keyCode {
        case 123...126: // arrows
            return [.maskNumericPad, .maskSecondaryFn]
        case 115, 116, 117, 119, 121, // home, page up, forward delete, end, page down
             96, 97, 98, 99, 100, 101, 103, 109, 111, 118, 120, 122: // F1 to F12
            return .maskSecondaryFn
        default:
            return []
        }
    }

    private func flagsChanged(keyCode: CGKeyCode, down: Bool, flags: CGEventFlags) -> CGEvent? {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return nil }
        event.type = .flagsChanged
        event.flags = flags
        return event
    }

    /// Posts one key press with real modifier key down/up events around the key, the way a
    /// keyboard reports it. Flags-only key events work in many apps but system shortcuts
    /// (Cmd+Tab, Cmd+Space, Cmd+`) and some Electron menus only react to actual modifier state.
    func tap(_ stroke: KeyStroke) {
        let active = Self.modifierKeys.filter { stroke.flags.contains($0.flag) }
        var pressed: [ModifierKey] = []
        var modifierFlags: CGEventFlags = []
        defer {
            while let modifier = pressed.popLast() {
                modifierFlags.remove(modifier.allFlags)
                if let event = flagsChanged(keyCode: modifier.keyCode, down: false, flags: modifierFlags) {
                    post(event)
                }
            }
        }

        for modifier in active {
            modifierFlags.insert(modifier.allFlags)
            guard let event = flagsChanged(keyCode: modifier.keyCode, down: true, flags: modifierFlags) else { continue }
            post(event)
            pressed.append(modifier)
            usleep(1500)
        }

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: false) else {
            return
        }
        // Match a hardware event exactly: set the keypad/function bits real arrows carry, and
        // the left-hand modifier bits. iTerm2's Kitty keyboard mode reads Option only from the
        // latter, so without them alt+down reaches a TUI as a bare down arrow.
        let flags = stroke.flags.union(modifierFlags).union(Self.hardwareFlags(for: stroke.keyCode))
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
        post(down)
        post(up)
        if !active.isEmpty { usleep(1200) }
    }

    // MARK: Pointer

    private func cursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func activeBounds() -> CGRect {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return .null }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return .null }
        var rect = CGRect.null
        for id in ids.prefix(Int(count)) {
            rect = rect.union(CGDisplayBounds(id))
        }
        return rect
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        let bounds = activeBounds()
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0 else { return point }
        return CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX - 0.5),
                       y: min(max(point.y, bounds.minY), bounds.maxY - 0.5))
    }

    /// Moves the pointer by a delta in points, posting a drag event while the left button is held.
    func movePointer(dx: Double, dy: Double) {
        guard dx != 0 || dy != 0 else { return }
        let current = cursorLocation()
        let target = clamped(CGPoint(x: current.x + dx, y: current.y + dy))
        let type: CGEventType = isLeftDown ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: target, mouseButton: .left) else { return }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        post(event)
    }

    // MARK: Clicks

    /// Left mouse down. Consecutive presses in the same spot within the double-click interval
    /// raise the click state so double and triple clicks reach the app.
    func leftMouseDown() {
        guard !isLeftDown else { return }
        let location = cursorLocation()
        let now = CFAbsoluteTimeGetCurrent()
        let moved = hypot(location.x - lastLeftDownLocation.x, location.y - lastLeftDownLocation.y)
        if now - lastLeftDownTime < NSEvent.doubleClickInterval && moved <= 4 {
            leftClickState = leftClickState >= 3 ? 1 : leftClickState + 1
        } else {
            leftClickState = 1
        }
        lastLeftDownTime = now
        lastLeftDownLocation = location
        isLeftDown = true

        let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: location, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: leftClickState)
        post(event)
    }

    func leftMouseUp() {
        guard isLeftDown else { return }
        isLeftDown = false
        let location = cursorLocation()
        let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: location, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: leftClickState)
        post(event)
    }

    /// Lets go of a button this run did not press, left down by a run that crashed.
    func releaseStuckLeftButton() {
        isLeftDown = true
        leftMouseUp()
    }

    func clickRight() {
        click(button: .right, down: .rightMouseDown, up: .rightMouseUp)
    }

    func clickMiddle() {
        click(button: .center, down: .otherMouseDown, up: .otherMouseUp)
    }

    private func click(button: CGMouseButton, down: CGEventType, up: CGEventType) {
        let location = cursorLocation()
        guard let downEvent = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: location, mouseButton: button),
              let upEvent = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: location, mouseButton: button) else {
            return
        }
        downEvent.setIntegerValueField(.mouseEventClickState, value: 1)
        upEvent.setIntegerValueField(.mouseEventClickState, value: 1)
        if button == .center {
            downEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
            upEvent.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
        }
        post(downEvent)
        post(upEvent)
    }

    // MARK: Scroll

    func scroll(dx: Int, dy: Int) {
        guard dx != 0 || dy != 0 else { return }
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(clamping: dy), wheel2: Int32(clamping: dx), wheel3: 0) else {
            return
        }
        post(event)
    }
}
