import AppKit
import SwiftUI
import ApplicationServices
import QuartzCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"

    private let monitor = ControllerMonitor()
    private let executor = ActionExecutor()
    private let agents = AgentCenter()
    private let rumbler = Rumbler()
    private let guide = OverlayPanel(edge: .bottom)
    private let notice = OverlayPanel(edge: .top)
    private var engine = Engine(config: .defaults())

    private var model: CheatSheetModel!
    private var windowController: CheatSheetWindowController?
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?

    private var connected = false
    private var currentLayer: Layer = .base
    private var lastPressed: Set<PadButton> = []
    private var lastAction: String?
    private var lastHexError: String?
    private var axTrusted = false
    private var configWarnings: [String] = []
    private var stateDirty = true
    private var lastStatusWrite: TimeInterval = 0
    private var permissionCounter = 0
    private var controllerSwitched = false
    private var layerSince: TimeInterval = 0
    private var guideKey: String?
    private var guidePressed: Set<PadButton> = []
    private var alertGate = AlertGate()
    private var locked = false
    private var lockNotice: TimeInterval = -.infinity
    private var signalSources: [DispatchSourceSignal] = []

    private let speedOptions: [(String, Double)] = [
        ("Slow · 850 pt/s", 850),
        ("Normal · 1350 pt/s", 1350),
        ("Fast · 1900 pt/s", 1900),
        ("Very fast · 2600 pt/s", 2600),
    ]

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        FontRegistrar.register()

        let loaded = ResolvedConfig.loadOrCreate().adapted(hexAvailable: executor.hex.isAvailable)
        engine = Engine(config: loaded)
        configWarnings = loaded.warnings
        axTrusted = Permissions.axTrusted

        model = CheatSheetModel(config: loaded)
        model.enabled = loaded.enabled
        model.axTrusted = axTrusted
        model.warnings = configWarnings
        model.onGrant = { [weak self] in self?.grantAccessibility() }

        windowController = CheatSheetWindowController(model: model)

        executor.onLastAction = { [weak self] text in
            self?.noteAction(text)
        }
        executor.onHexResult = { [weak self] args, status, error in
            self?.hexFinished(args: args, status: status, error: error)
        }

        executor.onAgentNext = { [weak self] in
            guard let self else { return }
            let result = self.agents.jumpToNext(now: CACurrentMediaTime())
            EventLog.write("agent next -> \(result)")
        }
        agents.onOpened = { [weak self] sessionID in
            self?.alertGate.opened(sessionID)
            self?.notice.hide()
        }
        agents.onAlerts = { [weak self] alerts in self?.announce(alerts) }
        agents.onWaitingChange = { [weak self] in
            guard let self else { return }
            self.updateLight()
            self.refreshStatusItem()
            self.stateDirty = true
        }
        agents.start()
        notice.prepare(AlertView(alert: AgentAlert(kind: .finished, sessionID: "", title: "Toolpad"), keys: ["RB", "R3"]))
        guide.prepare(GuideView(layer: .opencode, config: loaded, bundleID: nil, family: .xbox))

        releaseMouseAfterCrash()
        watchForLock()
        quitOnSignals()

        engine.frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.engine.frontApp = app?.bundleIdentifier
        }

        setupStatusItem()
        monitor.onChange = { [weak self] _ in self?.controllerSwitched = true }
        monitor.start()

        // First launch without Accessibility: ask macOS to show its prompt once.
        // Later launches stay quiet; the menu and SETUP badge keep the request visible.
        if !axTrusted && !UserDefaults.standard.bool(forKey: "didPromptAccessibility") {
            UserDefaults.standard.set(true, forKey: "didPromptAccessibility")
            Permissions.promptAccessibility()
        }

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        refreshStatusItem()
        writeStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        let released = engine.reset()
        if !released.isEmpty {
            executor.execute(actions: released)
        }
        executor.hex.waitForPending()
        RuntimeStatus.remove()
    }

    /// `kill` and logout end the app the same way Quit does, so nothing stays held down.
    private func quitOnSignals() {
        signalSources = [SIGTERM, SIGINT].map { number in
            // An empty handler rather than "ignore", which Hex would inherit.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }
    }

    /// The status file outlives the app only if it did not quit cleanly, maybe in the middle of a drag.
    private func releaseMouseAfterCrash() {
        guard FileManager.default.fileExists(atPath: RuntimeStatus.fileURL.path),
              CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
        executor.poster.releaseStuckLeftButton()
        EventLog.write("released the mouse button after an unclean exit")
    }

    // MARK: Lock screen

    private static var sessionLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        return session["CGSSessionScreenIsLocked"] as? Bool == true || session[kCGSessionOnConsoleKey as String] as? Bool == false
    }

    private func watchForLock() {
        let distributed = DistributedNotificationCenter.default(), workspace = NSWorkspace.shared.notificationCenter
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.noticeLock() }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.setLocked(Self.sessionLocked) }
        workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.noticeLock() }
        workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.setLocked(Self.sessionLocked) }
        setLocked(Self.sessionLocked)
    }

    private func noticeLock() {
        lockNotice = CACurrentMediaTime()
        setLocked(true)
    }

    /// Nobody can see what the controller does on a locked Mac, so it does nothing.
    private func setLocked(_ value: Bool) {
        guard value != locked else { return }
        locked = value
        EventLog.write(value ? "screen locked, input off" : "screen unlocked, input on")
        if value { letGo() }
        stateDirty = true
        refreshStatusItem()
    }

    /// Releases everything held and forgets keys still to be sent.
    private func letGo() {
        executor.cancelSequences()
        let released = engine.reset()
        if !released.isEmpty { executor.execute(actions: released) }
        lastPressed = []
        model.pressed = []
        currentLayer = .base
        model.layer = .base
    }

    // MARK: Input loop

    private func tick() {
        let now = CACurrentMediaTime()
        var steps: [String] = []
        var stepStart = now
        func mark(_ name: String) {
            let time = CACurrentMediaTime()
            if time - stepStart > 0.01 { steps.append("\(name) \(Int((time - stepStart) * 1000))") }
            stepStart = time
        }
        defer {
            let took = CACurrentMediaTime() - now
            if took > 0.05 {
                mark("rest")
                EventLog.write("slow tick: \(Int(took * 1000)) ms (\(steps.joined(separator: ", ")))")
            }
        }
        monitor.scanIfNeeded(now: now)

        agents.poll(now: now)
        mark("agents")
        if let held = alertGate.due(at: now) { announce([held]) }

        if controllerSwitched {
            controllerSwitched = false
            if connected && monitor.isReady {
                // Anything held on the old controller must be let go before the new one takes over.
                let released = engine.reset()
                logEmitted(released)
                executor.execute(actions: released)
                model.controllerName = monitor.name
                model.batteryPercent = monitor.batteryPercent
                EventLog.write("controller switched: \(monitor.name ?? "unknown")")
            }
            model.family = monitor.family
            updateLight()
            refreshStatusItem()
            stateDirty = true
        }

        let ready = monitor.isReady
        if ready != connected {
            connected = ready
            EventLog.write(connected ? "controller connected: \(monitor.name ?? "unknown")" : "controller disconnected")
            if !connected {
                lastPressed = []
                model.pressed = []
                currentLayer = .base
                model.layer = .base
                let released = engine.reset()
                if !released.isEmpty {
                    logEmitted(released)
                    executor.execute(actions: released)
                }
            }
            model.connected = connected
            model.controllerName = connected ? monitor.name : nil
            model.batteryPercent = connected ? monitor.batteryPercent : nil
            refreshStatusItem()
            stateDirty = true
        }

        // Notices can be missed or arrive a moment before macOS updates its own record.
        if permissionCounter == 0 && now - lockNotice > 2 { setLocked(Self.sessionLocked) }
        if connected && !locked {
            if let state = monitor.snapshot() {
                let output = engine.tick(state: state, at: now)

                if output.layer != currentLayer {
                    currentLayer = output.layer
                    model.layer = output.layer
                    layerSince = now
                    EventLog.write("layer \(output.layer.rawValue)")
                    refreshStatusItem()
                    stateDirty = true
                }
                if state.pressed != lastPressed {
                    let added = state.pressed.subtracting(lastPressed).map(\.rawValue).sorted()
                    let removed = lastPressed.subtracting(state.pressed).map(\.rawValue).sorted()
                    if !added.isEmpty { EventLog.write("raw press \(added.joined(separator: "+"))") }
                    if !removed.isEmpty { EventLog.write("raw release \(removed.joined(separator: "+"))") }
                    lastPressed = state.pressed
                    model.pressed = state.pressed
                }
                if !output.actions.isEmpty {
                    logEmitted(output.actions)
                    executor.execute(actions: output.actions)
                }
                if output.pointerDX != 0 || output.pointerDY != 0 {
                    executor.movePointer(dx: output.pointerDX, dy: output.pointerDY)
                }
                if output.scrollDX != 0 || output.scrollDY != 0 {
                    executor.scroll(dx: output.scrollDX, dy: output.scrollDY)
                }
            }
        }

        mark("input")
        updateGuide(now: now)
        mark("guide")

        permissionCounter += 1
        if permissionCounter >= 30 {
            permissionCounter = 0
            let trusted = Permissions.axTrusted
            if trusted != axTrusted {
                axTrusted = trusted
                model.axTrusted = trusted
                EventLog.write("accessibility trusted: \(trusted)")
                refreshStatusItem()
                stateDirty = true
            }
        }

        mark("access")
        if stateDirty || now - lastStatusWrite >= 1.0 {
            writeStatus()
        }
    }

    // MARK: Agents and guide

    private func announce(_ alerts: [AgentAlert]) {
        guard engine.config.enabled else { return alertGate.clear() }
        guard let alert = alertGate.offer(alerts, settings: engine.config.alerts, at: CACurrentMediaTime()) else { return }
        rumbler.play(alert.kind, on: monitor.controller) { problem in
            EventLog.write("agent alert \(alert.kind): \(alert.title) (\(problem ?? "buzzed"))")
        }
        notice.show(AlertView(alert: alert, keys: jumpKeys), for: 5)
    }

    /// The buttons that jump to a waiting agent, as they are set right now.
    private var jumpKeys: [String] {
        guard connected else { return [] }
        let family = monitor.family
        for layer in Layer.allCases {
            for button in PadButton.displayOrder where engine.config.binding(layer, button, app: engine.frontApp).press == .agentNext {
                return [layer.holdGlyph(for: family), button.glyph(for: family)].compactMap { $0 }
            }
        }
        return []
    }

    private func updateLight() {
        monitor.setLight(waiting: agents.waiting.contains { $0.kind == .attention })
    }

    private func updateGuide(now: TimeInterval) {
        let config = engine.config
        guard connected, config.enabled, config.guide.enabled, currentLayer != .base,
              now - layerSince >= config.guide.delay else {
            if guideKey != nil {
                guideKey = nil
                guide.hide()
            }
            return
        }
        let key = "\(currentLayer.rawValue)/\(config.profile(for: currentLayer, app: engine.frontApp)?.id ?? "")/\(monitor.family.rawValue)"
        guard key != guideKey || lastPressed != guidePressed else { return }
        let view = GuideView(layer: currentLayer, config: config, bundleID: engine.frontApp, family: monitor.family, pressed: lastPressed)
        if key == guideKey { guide.update(view) } else { guide.show(view) }
        guideKey = key
        guidePressed = lastPressed
    }

    private func noteAction(_ text: String) {
        lastAction = text
        stateDirty = true
    }

    private func logEmitted(_ actions: [EmittedAction]) {
        for item in actions {
            let phase = item.phase == .press ? "press" : "release"
            let label = item.action.shortLabel
            let name = item.label.map { " (\($0))" } ?? ""
            EventLog.write("action \(phase) \(item.button.rawValue) @ \(item.layer.rawValue) -> \(label)\(name)")
        }
    }

    private func hexFinished(args: [String], status: Int32, error: String?) {
        let message = error ?? (status == 0 ? "ok" : "exit \(status)")
        // Releasing push-to-talk without speaking is normal: Hex discards the silent clip and exits 1.
        let silentStop = args.count >= 2 && args[0] == "dictation" && args[1] == "stop"
            && (message.localizedCaseInsensitiveContains("silent") || message.localizedCaseInsensitiveContains("nothing to transcribe"))
        let ok = status == 0 || silentStop
        EventLog.write("hex \(args.joined(separator: " ")) -> \(ok ? "ok" : "error \(status)"): \(message)")
        if ok {
            if lastHexError != nil {
                lastHexError = nil
                stateDirty = true
            }
        } else {
            lastHexError = "hex \(args.joined(separator: " ")): \(error ?? "exit \(status)")"
            stateDirty = true
        }
    }

    // MARK: Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "Toolpad")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        menu.delegate = self
        menu.autoenablesItems = true
        statusItem.menu = menu
        rebuildMenu()
    }

    private var statusBadge: (text: String, color: NSColor) {
        if !axTrusted { return ("SETUP", BrandNS.warning) }
        let enabled = engine.config.enabled
        if !enabled { return ("OFF", .secondaryLabelColor) }
        if !connected { return ("NO PAD", .secondaryLabelColor) }
        if currentLayer == .base, !agents.waiting.isEmpty {
            return ("\(agents.waiting.count) WAITING", BrandNS.warning)
        }
        switch currentLayer {
        case .base: return ("PAD", .labelColor)
        case .hex: return ("HEX", BrandNS.accent)
        case .opencode: return ("CODE", BrandNS.accent)
        case .system: return ("SYS", BrandNS.accent)
        case .edit: return ("EDIT", BrandNS.accent)
        }
    }

    private func refreshStatusItem() {
        guard statusItem != nil else { return }
        let badge = statusBadge
        let attributes: [NSAttributedString.Key: Any] = [
            .font: BrandNS.openMono(size: 11, weight: .medium),
            .foregroundColor: badge.color,
        ]
        statusItem.button?.attributedTitle = NSAttributedString(string: badge.text, attributes: attributes)

        var tip: String
        if !axTrusted {
            tip = "Toolpad — Accessibility permission needed. Open this menu to grant it."
        } else if !engine.config.enabled {
            tip = "Toolpad — paused"
        } else if !connected {
            tip = "Toolpad — waiting for a controller. Press the Xbox or PS button to wake it."
        } else {
            let name = monitor.name ?? "Controller"
            if currentLayer == .base {
                tip = "Toolpad — \(name)"
            } else {
                let hold = currentLayer.holdGlyph(for: monitor.family).map { " (hold \($0))" } ?? ""
                tip = "Toolpad — \(name) · \(currentLayer.title) layer\(hold)"
            }
        }
        if !axTrusted {
            tip += " · Accessibility permission needed"
        }
        statusItem.button?.toolTip = tip
        statusItem.button?.setAccessibilityLabel("Toolpad, \(tip)")
    }

    private func writeStatus() {
        let status = RuntimeStatus(
            pid: getpid(),
            version: Self.version,
            axTrusted: axTrusted,
            inputMonitoring: "",
            controllerConnected: connected,
            controllerName: connected ? monitor.name : nil,
            controllerFamily: connected ? monitor.family.rawValue : nil,
            batteryPercent: connected ? monitor.batteryPercent : nil,
            layer: engine.config.enabled ? currentLayer.rawValue : "base",
            enabled: engine.config.enabled,
            lastAction: lastAction,
            lastHexError: lastHexError,
            hexAvailable: false,
            configPath: ResolvedConfig.configURL.path,
            configWarnings: configWarnings,
            launchAtLogin: false,
            frontApp: engine.frontApp,
            waitingAgents: agents.waiting.count
        )
        RuntimeStatus.write(status)
        stateDirty = false
        lastStatusWrite = CACurrentMediaTime()
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func addDisabled(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @discardableResult
    private func addAction(_ menu: NSMenu, _ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        // Header
        if connected {
            let battery = monitor.batteryPercent.map { " · \($0)%" } ?? ""
            addDisabled(menu, "\(monitor.name ?? "Controller")\(battery)")
            if engine.config.enabled {
                let hold = currentLayer.holdGlyph(for: monitor.family).map { " · hold \($0)" } ?? ""
                addDisabled(menu, "Layer: \(currentLayer.title)\(hold)")
            } else {
                addDisabled(menu, "Paused")
            }
        } else {
            addDisabled(menu, "No controller connected")
            addDisabled(menu, "Turn the controller on; it connects over Bluetooth.")
        }
        if let lastAction {
            addDisabled(menu, "Last: \(lastAction)")
        }
        if engine.config.hexMissing {
            addDisabled(menu, "Hex not found. Its buttons are off.")
        } else if let lastHexError {
            addDisabled(menu, "Hex error: \(String(lastHexError.prefix(90)))")
        }

        if !axTrusted {
            menu.addItem(.separator())
            let warning = NSMenuItem(title: "Grant Accessibility Permission…", action: #selector(grantAccessibility), keyEquivalent: "")
            warning.target = self
            warning.attributedTitle = NSAttributedString(
                string: "Grant Accessibility Permission…",
                attributes: [
                    .font: NSFont.menuFont(ofSize: 0),
                    .foregroundColor: BrandNS.warning,
                ]
            )
            menu.addItem(warning)
        }

        if !agents.waiting.isEmpty {
            menu.addItem(.separator())
            addDisabled(menu, "Waiting for you")
            for agent in agents.waiting.prefix(8) {
                let state = agent.kind == .attention ? "needs an answer" : agent.kind == .failed ? "stopped with an error" : "finished"
                let item = addAction(menu, "\(String(agent.title.prefix(50))) · \(state)", action: #selector(openAgent(_:)))
                item.representedObject = agent.sessionID
            }
        }

        menu.addItem(.separator())
        addAction(menu, "Cheat Sheet…", action: #selector(showCheatSheet))
        addAction(menu, engine.config.enabled ? "Pause Toolpad" : "Resume Toolpad", action: #selector(toggleEnabled))
        if connected { addAction(menu, "Test Buzz", action: #selector(testBuzz)) }
        addAction(menu, "Reload Config", action: #selector(reloadConfig))
        addAction(menu, "Open config.json", action: #selector(openConfig))
        if !configWarnings.isEmpty {
            addAction(menu, "Config Issues (\(configWarnings.count))…", action: #selector(showConfigWarnings))
        }

        menu.addItem(.separator())

        // Pointer speed
        let pointerItem = NSMenuItem(title: "Pointer Speed", action: nil, keyEquivalent: "")
        let pointerMenu = NSMenu()
        for (label, speed) in speedOptions {
            let item = NSMenuItem(title: label, action: #selector(setPointerSpeed(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: speed)
            item.state = abs(engine.config.pointer.speed - speed) < 1 ? .on : .off
            pointerMenu.addItem(item)
        }
        pointerItem.submenu = pointerMenu
        menu.addItem(pointerItem)

        // Launch at login
        let loginItem = addAction(menu, "Launch at Login", action: #selector(toggleLaunchAtLogin))
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off

        // Permissions submenu
        let permissionsItem = NSMenuItem(title: "Permissions", action: nil, keyEquivalent: "")
        let permissionsMenu = NSMenu()
        let axItem = NSMenuItem(title: "Accessibility: \(axTrusted ? "Granted" : "Not granted")", action: nil, keyEquivalent: "")
        axItem.isEnabled = false
        permissionsMenu.addItem(axItem)
        let inputItem = NSMenuItem(title: "Input Monitoring: \(Permissions.inputMonitoring)", action: nil, keyEquivalent: "")
        inputItem.isEnabled = false
        permissionsMenu.addItem(inputItem)
        permissionsMenu.addItem(.separator())
        let openAX = NSMenuItem(title: "Open Accessibility Settings…", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        openAX.target = self
        permissionsMenu.addItem(openAX)
        let openInput = NSMenuItem(title: "Open Input Monitoring Settings…", action: #selector(openInputMonitoringSettings), keyEquivalent: "")
        openInput.target = self
        permissionsMenu.addItem(openInput)
        permissionsItem.submenu = permissionsMenu
        menu.addItem(permissionsItem)

        menu.addItem(.separator())
        addAction(menu, "Quit Toolpad", action: #selector(quit), key: "q")
    }

    // MARK: Actions

    @objc private func openAgent(_ sender: NSMenuItem) {
        guard let sessionID = sender.representedObject as? String else { return }
        if !agents.jump(to: sessionID) {
            presentAlert(title: "Could not open that session", text: "Its OpenCode window may have closed.")
        }
    }

    @objc private func testBuzz() {
        rumbler.play(.attention, on: monitor.controller) { [weak self] problem in
            guard let problem else { return }
            // Opening it straight from the main queue would hold up everything else queued there.
            RunLoop.main.perform { self?.presentAlert(title: "The controller did not buzz", text: problem) }
        }
    }

    @objc private func showCheatSheet() {
        windowController?.present()
    }

    @objc private func toggleEnabled() {
        let newValue = !engine.config.enabled
        engine.config.enabled = newValue
        model.enabled = newValue
        if !newValue {
            letGo()
            lastAction = "Paused"
        } else {
            lastAction = "Resumed"
        }
        model.config = engine.config
        stateDirty = true
        refreshStatusItem()
    }

    @objc private func reloadConfig() {
        if !FileManager.default.fileExists(atPath: ResolvedConfig.configURL.path) {
            try? ResolvedConfig.writeDefault()
        }
        let result = ResolvedConfig.reload()
        guard let newConfig = result.config?.adapted(hexAvailable: executor.hex.isAvailable) else {
            configWarnings = result.warnings
            model.warnings = configWarnings
            stateDirty = true
            presentAlert(title: "config.json could not be loaded",
                         text: (result.warnings.isEmpty ? ["Unknown error"] : result.warnings).joined(separator: "\n") + "\n\nKeeping the previous configuration.")
            return
        }

        letGo()
        let frontApp = engine.frontApp
        engine = Engine(config: newConfig)
        // Buttons still down from before the reload must not fire again.
        _ = engine.reset()
        engine.frontApp = frontApp
        configWarnings = result.warnings
        model.config = newConfig
        model.enabled = newConfig.enabled
        model.warnings = configWarnings
        model.axTrusted = axTrusted
        lastHexError = nil
        lastAction = "Config reloaded"
        stateDirty = true
        refreshStatusItem()

        if !result.warnings.isEmpty {
            presentAlert(title: "config.json has issues",
                         text: result.warnings.joined(separator: "\n") + "\n\nDefaults are used for anything invalid.")
        }
    }

    @objc private func openConfig() {
        if !FileManager.default.fileExists(atPath: ResolvedConfig.configURL.path) {
            try? ResolvedConfig.writeDefault()
        }
        NSWorkspace.shared.open(ResolvedConfig.configURL)
    }

    @objc private func showConfigWarnings() {
        presentAlert(title: "config.json has issues",
                     text: configWarnings.isEmpty ? "No issues recorded." : configWarnings.joined(separator: "\n"))
    }

    @objc private func grantAccessibility() {
        Permissions.promptAccessibility()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, !self.axTrusted else { return }
            Permissions.openAccessibilitySettings()
        }
    }

    @objc private func openAccessibilitySettings() {
        Permissions.openAccessibilitySettings()
    }

    @objc private func openInputMonitoringSettings() {
        Permissions.openInputMonitoringSettings()
    }

    @objc private func setPointerSpeed(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        engine.config.pointer.speed = number.doubleValue
        model.config = engine.config
        stateDirty = true
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if LaunchAtLogin.isEnabled {
                try LaunchAtLogin.disable()
            } else {
                try LaunchAtLogin.enable()
            }
            stateDirty = true
        } catch {
            presentAlert(title: "Could not change Launch at Login", text: error.localizedDescription)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func presentAlert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
