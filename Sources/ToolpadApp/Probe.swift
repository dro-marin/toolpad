import Foundation
import AppKit
import GameController
import ApplicationServices

/// `Toolpad --probe [seconds]`: read-only diagnostics for permissions and controller input.
func runProbe(seconds: Double) {
    print("Toolpad probe")
    print("AX trusted: \(AXIsProcessTrusted())")
    print("Post event access: \(CGPreflightPostEventAccess())")
    print("Listen event access: \(CGPreflightListenEventAccess())")
    print("Input monitoring: \(Permissions.inputMonitoring)")
    print("hex CLI: \(HexRunner().executablePath ?? "not found")")
    print("config: \(ResolvedConfig.configURL.path)")

    let monitor = ControllerMonitor()
    monitor.onChange = { controller in
        let name = controller?.vendorName ?? "nil"
        print("controller changed: \(name) ready=\(monitor.isReady)")
    }
    monitor.start()
    print("GCController count at start: \(GCController.controllers().count)")

    var last = PadState()
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60.0))
        monitor.scanIfNeeded(now: ProcessInfo.processInfo.systemUptime)
        if let state = monitor.snapshot() {
            if state != last {
                let sticks = String(format: "L(%.2f,%.2f) R(%.2f,%.2f)", state.leftX, state.leftY, state.rightX, state.rightY)
                let pressed = state.pressed.map(\.rawValue).sorted().joined(separator: ",")
                print("state pressed=[\(pressed)] \(sticks)")
                last = state
                fflush(stdout)
            }
        } else if last != PadState() {
            last = PadState()
        }
    }
    print("final ready=\(monitor.isReady) name=\(monitor.name ?? "none") family=\(monitor.family.rawValue) battery=\(monitor.batteryPercent.map(String.init) ?? "?")")
    print("GCController count at end: \(GCController.controllers().count)")
}

/// `Toolpad --buttons [seconds]`: prints only button press/release edges, for mapping checks.
func runButtonProbe(seconds: Double) {
    print("Toolpad button probe — press and release each control slowly")
    let monitor = ControllerMonitor()
    monitor.start()
    print("controller ready: \(monitor.isReady) name: \(monitor.name ?? "none")")
    fflush(stdout)
    var previous: Set<PadButton> = []
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60.0))
        monitor.scanIfNeeded(now: ProcessInfo.processInfo.systemUptime)
        guard let state = monitor.snapshot() else { continue }
        if state.pressed != previous {
            let added = state.pressed.subtracting(previous).map(\.rawValue).sorted()
            let removed = previous.subtracting(state.pressed).map(\.rawValue).sorted()
            if !added.isEmpty { print("PRESS   \(added.joined(separator: " + "))") }
            if !removed.isEmpty { print("release \(removed.joined(separator: " + "))") }
            previous = state.pressed
            fflush(stdout)
        }
    }
}

private func describeAction(_ action: Action) -> String {
    switch action {
    case .none: return "none"
    case .clickLeft: return "click:left"
    case .clickRight: return "click:right"
    case .clickMiddle: return "click:middle"
    case .key(let stroke): return "key:\(KeyParser.modifierSymbols(stroke.flags))\(stroke.display)"
    case .sequence(let strokes): return "sequence:" + strokes.map(\.display).joined(separator: " ")
    case .hex(let args): return "hex:" + args.joined(separator: " ")
    case .windowNext: return "window:next"
    case .windowPrevious: return "window:prev"
    case .appNext: return "app:next"
    case .appPrevious: return "app:prev"
    case .agentNext: return "agent:next"
    }
}

/// `Toolpad --windows`: read-only list of cycleable windows and their Accessibility match.
func runWindowsProbe() {
    for line in WindowCycler.probeLines() { print(line) }
}

/// `Toolpad --dryrun [seconds]`: runs the real controller -> Engine pipeline and logs what the app
/// would do, without posting a single event. Used to verify the whole input path undisturbed.
func runDryRun(seconds: Double) {
    print("Toolpad dry run — logs actions, posts nothing")
    let loaded = ResolvedConfig.loadOrCreate().adapted(hexAvailable: HexRunner().isAvailable)
    if !loaded.warnings.isEmpty { print("config warnings: \(loaded.warnings.joined(separator: " | "))") }
    var engine = Engine(config: loaded)
    let monitor = ControllerMonitor()
    monitor.onChange = { controller in
        print("controller changed: \(controller?.vendorName ?? "nil") ready=\(monitor.isReady)")
        fflush(stdout)
    }
    monitor.start()
    print("controller ready: \(monitor.isReady) name: \(monitor.name ?? "none")")
    fflush(stdout)

    var lastPressed: Set<PadButton> = []
    var lastLayer: Layer = .base
    var dx = 0.0, dy = 0.0
    var sx = 0, sy = 0
    var lastReport = Date()
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60.0))
        monitor.scanIfNeeded(now: ProcessInfo.processInfo.systemUptime)
        guard let state = monitor.snapshot() else { continue }
        let out = engine.tick(state: state, at: ProcessInfo.processInfo.systemUptime)
        if out.layer != lastLayer {
            print("layer: \(lastLayer.rawValue) -> \(out.layer.rawValue)")
            lastLayer = out.layer
        }
        if state.pressed != lastPressed {
            lastPressed = state.pressed
            let names = lastPressed.map(\.rawValue).sorted().joined(separator: "+")
            print("pressed: [\(names)]")
        }
        for emitted in out.actions {
            let phase = emitted.phase == .press ? "press" : "release"
            let label = emitted.label.map { " [\($0)]" } ?? ""
            print("action: \(phase) \(emitted.button.rawValue) on \(emitted.layer.rawValue) -> \(describeAction(emitted.action))\(label)")
        }
        dx += out.pointerDX
        dy += out.pointerDY
        sx += out.scrollDX
        sy += out.scrollDY
        if Date().timeIntervalSince(lastReport) >= 0.4 {
            if abs(dx) >= 0.5 || abs(dy) >= 0.5 || sx != 0 || sy != 0 {
                print(String(format: "delta: pointer (%.1f, %.1f) scroll (%d, %d)", dx, dy, sx, sy))
                dx = 0; dy = 0; sx = 0; sy = 0
            }
            lastReport = Date()
        }
        fflush(stdout)
    }
    print("dry run complete; final layer \(engine.layer.rawValue)")
}

/// `Toolpad --rumble`: plays the three alert patterns on the connected controller.
func runRumbleProbe() -> Int32 {
    let monitor = ControllerMonitor()
    monitor.start()
    RunLoop.main.run(until: Date().addingTimeInterval(2))
    let rumbler = Rumbler()
    var failed = false
    for (name, kind) in [("needs answer", AgentAlert.Kind.attention), ("finished", .finished), ("failed", .failed)] {
        monitor.scanIfNeeded(now: ProcessInfo.processInfo.systemUptime)
        rumbler.play(kind, on: monitor.controller) { problem in
            print("\(name): \(problem ?? "sent")")
            failed = failed || problem != nil
        }
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
    }
    return failed ? 1 : 0
}

/// `Toolpad --agents`: read-only list of what the OpenCode plugin reports.
func runAgentsProbe() {
    let feeds = AgentCenter.readFeeds()
    if feeds.isEmpty { print("No OpenCode window is reporting") }
    for feed in feeds {
        print("pid \(feed.pid) in \(feed.bundleID ?? "unknown app"), \(feed.tabs.count) tabs")
        for tab in feed.tabs {
            print("  active=\(tab.active) busy=\(tab.busy) attention=\(tab.attention) unread=\(tab.unread ?? "-") outcome=\(tab.outcome ?? "-") \(tab.title)")
        }
    }
}
