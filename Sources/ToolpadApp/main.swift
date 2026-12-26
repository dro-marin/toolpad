import AppKit
import SwiftUI
import Darwin

// MARK: Diagnostic modes that never start the status bar app

@MainActor
func render(_ kind: String, to path: String, appearanceName: NSAppearance.Name, family: ControllerFamily, bundleID: String?) {
    FontRegistrar.register()
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let appearance = NSAppearance(named: appearanceName) ?? NSAppearance(named: .aqua)!
    app.appearance = appearance

    var output: (png: Data, width: Int, height: Int)?
    appearance.performAsCurrentDrawingAppearance {
        let config = ResolvedConfig.defaults()
        let model = CheatSheetModel(config: config)
        model.connected = true
        model.controllerName = family == .playstation ? "DualSense Wireless Controller" : "Xbox Wireless Controller"
        model.family = family
        model.batteryPercent = 100
        model.axTrusted = true
        model.enabled = true
        model.layer = .base

        let size = CheatSheetView.preferredSize
        let scheme: ColorScheme = appearanceName == .darkAqua ? .dark : .light
        let view: AnyView
        switch kind {
        case "guide":
            view = AnyView(GuideView(layer: .opencode, config: config, bundleID: bundleID, family: family))
        case "alert":
            let keys = [PadButton.rb.glyph(for: family), "R3"]
            view = AnyView(VStack(spacing: 10) {
                AlertView(alert: AgentAlert(kind: .attention, sessionID: "1", title: "Fix the login page"), keys: keys)
                AlertView(alert: AgentAlert(kind: .finished, sessionID: "2", title: "Update the docs, with a very long session title that runs on"), keys: keys)
                AlertView(alert: AgentAlert(kind: .failed, sessionID: "3", title: "Speed up search"), keys: keys)
            })
        default:
            view = AnyView(CheatSheetView(model: model).frame(width: size.width, height: size.height))
        }
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
        renderer.scale = 2

        if let image = renderer.nsImage,
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            output = (png: png, width: rep.pixelsWide, height: rep.pixelsHigh)
        }
    }

    guard let output else {
        fputs("Could not render the \(kind)\n", stderr)
        exit(1)
    }
    do {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try output.png.write(to: url)
        print("wrote \(path) \(output.width)x\(output.height)")
        exit(0)
    } catch {
        fputs("Could not write \(path): \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

// MARK: Entry

let arguments = CommandLine.arguments

if arguments.contains("--version") {
    print("Toolpad \(AppDelegate.version)")
    exit(0)
}

for kind in ["cheatsheet", "guide", "alert"] {
    guard let index = arguments.firstIndex(of: "--render-\(kind)"), index + 1 < arguments.count else { continue }
    var appearance = NSAppearance.Name.darkAqua
    if let appearanceIndex = arguments.firstIndex(of: "--appearance"), appearanceIndex + 1 < arguments.count {
        appearance = arguments[appearanceIndex + 1] == "light" ? .aqua : .darkAqua
    }
    let family: ControllerFamily = arguments.contains("--playstation") ? .playstation : .xbox
    let app = arguments.firstIndex(of: "--app").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    MainActor.assumeIsolated {
        render(kind, to: arguments[index + 1], appearanceName: appearance, family: family, bundleID: app)
    }
}

if arguments.contains("--rumble") {
    exit(runRumbleProbe())
}

if arguments.contains("--agents") {
    runAgentsProbe()
    exit(0)
}

if arguments.contains("--windows") {
    runWindowsProbe()
    exit(0)
}

if arguments.contains("--selftest") {
    exit(runSelfTest())
}

if arguments.contains("--probe") {
    var seconds = 4.0
    if let index = arguments.firstIndex(of: "--probe"), index + 1 < arguments.count, let value = Double(arguments[index + 1]) {
        seconds = min(max(value, 0.5), 120)
    }
    runProbe(seconds: seconds)
    exit(0)
}

if arguments.contains("--buttons") {
    var seconds = 30.0
    if let index = arguments.firstIndex(of: "--buttons"), index + 1 < arguments.count, let value = Double(arguments[index + 1]) {
        seconds = min(max(value, 1), 300)
    }
    runButtonProbe(seconds: seconds)
    exit(0)
}

if arguments.contains("--dryrun") {
    var seconds = 30.0
    if let index = arguments.firstIndex(of: "--dryrun"), index + 1 < arguments.count, let value = Double(arguments[index + 1]) {
        seconds = min(max(value, 1), 300)
    }
    runDryRun(seconds: seconds)
    exit(0)
}

// MARK: Single-instance lock

let fm = FileManager.default
try? fm.createDirectory(at: RuntimeStatus.supportDirectory, withIntermediateDirectories: true)
let lockURL = RuntimeStatus.supportDirectory.appendingPathComponent("toolpad.lock")
let lockFD = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
if lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
    close(lockFD)
    fputs("Toolpad is already running.\n", stderr)
    exit(0)
}
if lockFD >= 0 {
    let pidText = "\(getpid())\n"
    _ = ftruncate(lockFD, 0)
    pidText.withCString { pointer in
        _ = write(lockFD, pointer, strlen(pointer))
    }
}

// MARK: Menu bar app

FontRegistrar.register()
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
