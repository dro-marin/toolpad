import Foundation
import CoreGraphics
import AppKit
import SwiftUI

/// Tap probe used by `Toolpad --selftest`: records and swallows only events posted by this
/// process during the test, leaving real keyboard and mouse input untouched.
private final class TapProbe {
    static let magic: Int64 = 0x5450_4144 // "TPAD"

    struct Captured {
        let type: CGEventType
        let keyCode: Int64
        let flags: CGEventFlags
        let location: CGPoint
        let dx: Int64
        let dy: Int64
        let clickState: Int64
        let buttonNumber: Int64
        let scrollVertical: Int64
        let scrollHorizontal: Int64
        let pointVertical: Int64
        let pointHorizontal: Int64
        let fixedVertical: Double
        let fixedHorizontal: Double
        let at: CFAbsoluteTime
    }

    private(set) var events: [Captured] = []
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() -> Bool {
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .scrollWheel,
        ]
        var mask: CGEventMask = 0
        for type in types {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let probe = Unmanaged<TapProbe>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                probe.reenable()
                return Unmanaged.passUnretained(event)
            }
            let tag = event.getIntegerValueField(.eventSourceUserData)
            let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
            guard tag == TapProbe.magic || pid == Int64(getpid()) else {
                return Unmanaged.passUnretained(event)
            }
            probe.record(type: type, event: event)
            return nil
        }

        let ref = Unmanaged.passUnretained(self).toOpaque()
        let tap = CGEvent.tapCreate(tap: .cghidEventTap,
                                    place: .headInsertEventTap,
                                    options: .defaultTap,
                                    eventsOfInterest: mask,
                                    callback: callback,
                                    userInfo: ref)
            ?? CGEvent.tapCreate(tap: .cgSessionEventTap,
                                 place: .headInsertEventTap,
                                 options: .defaultTap,
                                 eventsOfInterest: mask,
                                 callback: callback,
                                 userInfo: ref)
        guard let tap else {
            return false
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        tap = nil
        source = nil
    }

    func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    func clear() { events.removeAll() }

    private func record(type: CGEventType, event: CGEvent) {
        events.append(TapProbe.snapshot(type: type, event: event))
    }

    static func snapshot(type: CGEventType, event: CGEvent) -> Captured {
        Captured(
            type: type,
            keyCode: event.getIntegerValueField(.keyboardEventKeycode),
            flags: event.flags,
            location: event.location,
            dx: event.getIntegerValueField(.mouseEventDeltaX),
            dy: event.getIntegerValueField(.mouseEventDeltaY),
            clickState: event.getIntegerValueField(.mouseEventClickState),
            buttonNumber: event.getIntegerValueField(.mouseEventButtonNumber),
            scrollVertical: event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            scrollHorizontal: event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            pointVertical: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            pointHorizontal: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2),
            fixedVertical: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            fixedHorizontal: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            at: CFAbsoluteTimeGetCurrent())
    }
}

private func pump(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Headless verification of the CGEvent pipeline, sequence timing and the Hex launcher.
/// Every test event is swallowed by the tap so nothing reaches apps or moves the cursor.
func runSelfTest() -> Int32 {
    var checks = 0
    var failures = 0
    func check(_ condition: Bool, _ message: String) {
        checks += 1
        if !condition {
            failures += 1
            print("FAIL  \(message)")
        }
    }

    print("Toolpad self test")
    let axTrusted = AXIsProcessTrusted()
    let postAccess = CGPreflightPostEventAccess()
    print("AX trusted: \(axTrusted), post event access: \(postAccess)")
    guard axTrusted && postAccess else {
        print("Cannot run: this process is not allowed to post events.")
        return 1
    }

    let probe = TapProbe()
    guard probe.start() else {
        print("Cannot run: event tap could not be created.")
        return 1
    }
    pump(0.1)

    let executor = ActionExecutor()
    executor.poster.debugTag = TapProbe.magic

    // 1. A modified key stroke arrives with its key code and flags.
    let combo = KeyParser.parseStroke("cmd+shift+t")!
    executor.execute(actions: [EmittedAction(action: .key(combo), phase: .press, button: .y, layer: .system, label: nil)])
    pump(0.12)
    do {
        let keys = probe.events.filter { $0.type == .keyDown || $0.type == .keyUp }
        check(keys.count == 2, "key tap posts keyDown and keyUp (got \(keys.count))")
        check(keys.first?.type == .keyDown && keys.last?.type == .keyUp, "keyDown comes before keyUp")
        check(keys.allSatisfy { $0.keyCode == 17 }, "key code is T (17)")
        check(keys.allSatisfy { $0.flags.contains(.maskCommand) && $0.flags.contains(.maskShift) }, "cmd+shift flags set")

        // Modifier keys go down before the key and come back up after it, like a real keyboard.
        let flagsEvents = probe.events.filter { $0.type == .flagsChanged }
        check(flagsEvents.count == 4, "modifier keys post four flagsChanged events (got \(flagsEvents.count))")
        if flagsEvents.count == 4, let keyDown = keys.first, let keyUp = keys.last {
            check(flagsEvents.map(\.keyCode) == [56, 55, 55, 56], "shift down, command down, command up, shift up")
            check(flagsEvents[0].flags.contains(.maskShift) && !flagsEvents[0].flags.contains(.maskCommand)
                  && flagsEvents[1].flags.contains(.maskShift) && flagsEvents[1].flags.contains(.maskCommand),
                  "modifier flags build up shift then command")
            check(flagsEvents[0].at <= flagsEvents[1].at && flagsEvents[1].at <= keyDown.at
                  && keyUp.at <= flagsEvents[2].at && flagsEvents[2].at <= flagsEvents[3].at,
                  "modifiers wrap the key press in order")
            check(!flagsEvents[2].flags.contains(.maskCommand) && flagsEvents[2].flags.contains(.maskShift)
                  && !flagsEvents[3].flags.contains(.maskShift) && !flagsEvents[3].flags.contains(.maskCommand),
                  "modifier flags clear on release")
        }
    }

    // 2. Leader sequences keep their order and the gap between the two strokes.
    probe.clear()
    let leader = KeyParser.defaultLeader
    let payload = KeyParser.parseStroke("n")!
    executor.execute(actions: [EmittedAction(action: .sequence([leader, payload]), phase: .press, button: .a, layer: .opencode, label: "New session")])
    pump(0.3)
    do {
        let keys = probe.events.filter { $0.type == .keyDown || $0.type == .keyUp }
        check(keys.count == 4, "leader sequence posts four key events (got \(keys.count))")
        if keys.count == 4 {
            check(keys[0].type == .keyDown && keys[0].keyCode == 7 && keys[0].flags.contains(.maskControl), "leader down is ctrl+x")
            check(keys[1].type == .keyUp && keys[1].keyCode == 7, "leader up is ctrl+x")
            let modifiers: CGEventFlags = [.maskControl, .maskShift, .maskAlternate, .maskCommand]
            check(keys[2].type == .keyDown && keys[2].keyCode == 45 && keys[2].flags.intersection(modifiers).isEmpty, "payload down is plain n")
            check(keys[3].type == .keyUp && keys[3].keyCode == 45, "payload up is plain n")
            check(keys[2].at - keys[1].at >= 0.045, "beat between leader and payload (got \(keys[2].at - keys[1].at)s)")
        }
    }

    // 3. Mouse events are built with the right deltas and click states. They go into a sink
    //    rather than the system so the owner's pointer never moves during the test.
    var sink: [TapProbe.Captured] = []
    executor.poster.postSink = { sink.append(TapProbe.snapshot(type: $0.type, event: $0)) }

    // Shortcuts carry the same flags as a hardware key press: generic modifier, left-hand device
    // bit, and the keypad/function bits on arrows. iTerm2 drops Option from alt+down otherwise.
    let hardwareFlags: [(String, UInt64)] = [
        ("alt+down", 0xA80020), ("alt+up", 0xA80020), ("ctrl+p", 0x040001),
        ("ctrl+up", 0xA40001), ("cmd+shift+t", 0x12000A), ("down", 0xA00000),
    ]
    for (combo, expected) in hardwareFlags {
        sink.removeAll()
        executor.poster.tap(KeyParser.parseStroke(combo)!)
        let relevant: UInt64 = 0xFE002B
        let got = sink.filter { $0.type == .keyDown || $0.type == .keyUp }.map { $0.flags.rawValue & relevant }
        check(got == [expected, expected],
              "\(combo) matches hardware flags (got \(got.map { String($0, radix: 16) }))")
    }

    let beforeMove = CGEvent(source: nil)?.location ?? .zero
    sink.removeAll()
    executor.movePointer(dx: 9, dy: -6)
    do {
        check(sink.count == 1 && sink[0].type == .mouseMoved, "pointer move builds one mouseMoved event")
        if let move = sink.first {
            check(move.dx == 9 && move.dy == -6, "pointer delta is (9, -6)")
            check(abs(move.location.x - (beforeMove.x + 9)) < 1.5 && abs(move.location.y - (beforeMove.y - 6)) < 1.5,
                  "pointer target follows the delta")
        }
    }

    sink.removeAll()
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .press, button: .a, layer: .base, label: nil)])
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .release, button: .a, layer: .base, label: nil)])
    do {
        check(sink.map(\.type) == [.leftMouseDown, .leftMouseUp], "left click builds down then up")
        check(sink.allSatisfy { $0.clickState == 1 }, "first click has click state 1")
    }
    sink.removeAll()
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .press, button: .a, layer: .base, label: nil)])
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .release, button: .a, layer: .base, label: nil)])
    do {
        check(sink.map(\.type) == [.leftMouseDown, .leftMouseUp], "second click builds down then up")
        check(sink.allSatisfy { $0.clickState == 2 }, "second quick click has click state 2")
    }
    sink.removeAll()
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .press, button: .a, layer: .base, label: nil)])
    executor.movePointer(dx: 5, dy: -3)
    executor.execute(actions: [EmittedAction(action: .clickLeft, phase: .release, button: .a, layer: .base, label: nil)])
    do {
        let types = sink.map(\.type)
        check(types == [.leftMouseDown, .leftMouseDragged, .leftMouseUp], "A held and moved builds down, drag, up (got \(types))")
        check(sink.count == 3 && sink[1].dx == 5 && sink[1].dy == -3, "drag carries the pointer delta")
    }
    sink.removeAll()
    executor.execute(actions: [EmittedAction(action: .clickRight, phase: .press, button: .b, layer: .base, label: nil)])
    executor.execute(actions: [EmittedAction(action: .clickMiddle, phase: .press, button: .l3, layer: .base, label: nil)])
    do {
        check(sink.map(\.type) == [.rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp],
              "right and middle clicks build mouse events (got \(sink.map(\.type)))")
        check(sink.first(where: { $0.type == .otherMouseDown })?.buttonNumber == 2, "middle click uses button number 2")
    }
    sink.removeAll()
    executor.scroll(dx: 5, dy: 20)
    do {
        check(sink.count == 1 && sink[0].type == .scrollWheel, "scroll builds one scrollWheel event")
        if let scroll = sink.first {
            check(scroll.pointVertical == 20 && scroll.pointHorizontal == 5,
                  "scroll deltas are vertical 20, horizontal 5 (got \(scroll.pointVertical), \(scroll.pointHorizontal))")
        }
        executor.poster.postSink = nil
    }

    // 4. Live scroll and key events pass through the tap and are swallowed there.
    probe.clear()
    executor.scroll(dx: 4, dy: 15)
    pump(0.1)
    do {
        let scrolls = probe.events.filter { $0.type == .scrollWheel }
        check(scrolls.count == 1, "live scroll arrives at the tap (got \(scrolls.count))")
        if let scroll = scrolls.first {
            check(scroll.pointVertical == 15 && scroll.pointHorizontal == 4, "live scroll keeps its deltas")
        }
    }

    // 5. A tagged pointer move posted live reaches the tap and carries its delta. It is posted
    //    at the current cursor position: WindowServer updates the pointer position from a
    //    synthesized move before the tap can swallow it, so posting a far target would move
    //    the pointer even though apps never receive the event.
    probe.clear()
    let nowCursor = CGEvent(source: nil)?.location ?? .zero
    if let liveMove = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: nowCursor, mouseButton: .left) {
        liveMove.setIntegerValueField(.eventSourceUserData, value: TapProbe.magic)
        liveMove.setIntegerValueField(.mouseEventDeltaX, value: 13)
        liveMove.setIntegerValueField(.mouseEventDeltaY, value: 7)
        liveMove.post(tap: .cghidEventTap)
    }
    pump(0.15)
    do {
        let moves = probe.events.filter { $0.type == .mouseMoved }
        check(moves.count == 1 && moves[0].dx == 13 && moves[0].dy == 7,
              "live pointer move reaches the tap with its delta (got \(moves.count))")
    }

    probe.stop()

    // 6. If Hex is installed, its CLI launches from the app and reports its exit status.
    if let path = executor.hex.executablePath, !path.hasSuffix(".app"), executor.hex.bloodHex.send("state") == nil {
        let semaphore = DispatchSemaphore(value: 0)
        var hexStatus: Int32 = -99
        executor.hex.run(args: ["--help"]) { status, error in
            hexStatus = status
            if let error { print("hex error: \(error)") }
            semaphore.signal()
        }
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if semaphore.wait(timeout: .now() + 0.02) == .success { break }
            pump(0.02)
        }
        check(hexStatus == 0, "hex CLI ran with exit status 0 (got \(hexStatus))")
    }

    // 7. A stuck or chatty command cannot hold up the next one, and only the real Hex is trusted.
    do {
        let runner = HexRunner(), shell = URL(fileURLWithPath: "/bin/sh")
        var results: [String: (status: Int32, error: String?, at: TimeInterval)] = [:]
        let began = Date()
        func launch(_ name: String, _ script: String) {
            runner.launch(shell, args: ["-c", script]) { status, error in
                results[name] = (status, error, Date().timeIntervalSince(began))
            }
        }
        launch("chatty", "head -c 300000 /dev/zero | tr '\\0' x >&2; exit 3")
        launch("stuck", "sleep 6")
        launch("stop", "echo stopped >&2; exit 4")
        while results.count < 2 && Date().timeIntervalSince(began) < 5 { pump(0.02) }
        check(results["chatty"]?.status == 3 && results["chatty"]?.error?.count == 240, "300 KB of errors does not stall a command")
        check(results["stop"]?.status == 4 && results["stop"]?.error == "stopped", "the command after a stuck one still runs")
        check((results["stop"]?.at ?? 99) < 4 && results["stuck"] == nil, "without waiting for it to end")
        runner.launch(URL(fileURLWithPath: "/nonexistent"), args: []) { status, _ in results["missing"] = (status, nil, 0) }
        launch("after", "exit 5")
        let resumed = Date()
        while results["after"] == nil && Date().timeIntervalSince(resumed) < 6 { pump(0.02) }
        check(results["missing"]?.status == -1 && results["after"]?.status == 5, "a failed launch is reported and the next command runs")
        check(!HexRunner.isHex(shell), "a program that is not Hex is refused")
    }

    // 8. The pop-ups measure what they should: a 40 pt notice that hugs its title, and a compact guide.
    MainActor.assumeIsolated {
        FontRegistrar.register()
        let margin = 2 * OverlayPanel.shadowMargin
        func size<Content: View>(_ view: Content) -> CGSize {
            let fitting = NSHostingView(rootView: view).fittingSize
            return CGSize(width: fitting.width - margin, height: fitting.height - margin)
        }
        func notice(_ title: String) -> CGSize {
            size(AlertView(alert: AgentAlert(kind: .attention, sessionID: "", title: title), keys: ["RB", "R3"]))
        }
        let short = notice("Fix login"), long = notice(String(repeating: "Long title ", count: 5)), longer = notice(String(repeating: "Long title ", count: 20))
        check(abs(short.height - 40) < 1 && abs(longer.height - 40) < 1, "notices are 40 pt tall (got \(short.height), \(longer.height))")
        check(short.width + 60 < long.width, "a notice hugs a short title (\(short.width) vs \(long.width))")
        check(abs(long.width - longer.width) < 1 && longer.width < 560, "long titles stop at the same width (\(long.width), \(longer.width))")
        for family in [ControllerFamily.xbox, .playstation] {
            for layer in Layer.allCases where layer != .base {
                let guide = size(GuideView(layer: layer, config: ResolvedConfig.defaults(), bundleID: nil, family: family))
                check(guide.width > 250 && guide.width < 660 && guide.height < 170,
                      "\(family.rawValue) \(layer.rawValue) guide is compact (\(Int(guide.width)) x \(Int(guide.height)))")
            }
        }
    }

    print("\(checks - failures)/\(checks) self test checks passed")
    return failures == 0 ? 0 : 1
}
