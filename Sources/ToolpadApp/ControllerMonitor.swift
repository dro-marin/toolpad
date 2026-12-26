import Foundation
import GameController

/// Wraps GameController discovery and turns the Xbox or PlayStation pad in use into PadState snapshots.
final class ControllerMonitor {
    private(set) var controller: GCController?
    var onChange: ((GCController?) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var lastScan: TimeInterval = 0
    /// A second controller that was touched while buttons were held on the first.
    private var pendingSwitch: GCController?
    private var configuredController: ObjectIdentifier?

    var isReady: Bool {
        guard let c = controller else { return false }
        return c.extendedGamepad != nil
    }

    var name: String? {
        guard let c = controller else { return nil }
        let vendor = (c.vendorName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return vendor.isEmpty ? "Game controller" : vendor
    }

    var family: ControllerFamily {
        guard let c = controller else { return .xbox }
        if c.extendedGamepad is GCDualSenseGamepad || c.extendedGamepad is GCDualShockGamepad { return .playstation }
        let known = [GCProductCategoryDualSense, GCProductCategoryDualShock4]
        return known.contains(c.productCategory) ? .playstation : .xbox
    }

    /// Lights the bar on a PlayStation controller. Xbox controllers have none.
    func setLight(waiting: Bool) {
        controller?.light?.color = waiting
            ? GCColor(red: 1, green: 0.45, blue: 0)
            : GCColor(red: 0, green: 0.45, blue: 0.4)
    }

    /// Xbox controllers often report state `.unknown` with level 0; hide the percentage then.
    var batteryPercent: Int? {
        guard let battery = controller?.battery,
              battery.batteryState != .unknown,
              battery.batteryLevel >= 0 else { return nil }
        return Int((min(max(battery.batteryLevel, 0), 1) * 100).rounded())
    }

    func start() {
        guard !started else { return }
        started = true
        // Without this, GameController stops forwarding input while Toolpad is not frontmost.
        GCController.shouldMonitorBackgroundEvents = true

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let self, let c = note.object as? GCController else { return }
            if self.isReady { return }
            self.attach(c)
        })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            guard let self, let c = note.object as? GCController else { return }
            if c === self.pendingSwitch { self.pendingSwitch = nil }
            guard c === self.controller else { return }
            self.detach()
        })

        // With two controllers on, follow whichever one was touched last.
        observers.append(nc.addObserver(forName: .GCControllerDidBecomeCurrent, object: nil, queue: .main) { [weak self] note in
            guard let self, let c = note.object as? GCController, c.extendedGamepad != nil else { return }
            self.pendingSwitch = c === self.controller ? nil : c
        })

        let candidates = GCController.controllers()
        if let existing = candidates.first(where: { $0.extendedGamepad != nil }) ?? candidates.first {
            attach(existing)
        }
    }

    /// GameController can deliver a controller a moment after launch; poll gently if none arrived yet.
    func scanIfNeeded(now: TimeInterval) {
        // Wait until the first controller is let go, so a bump cannot end a drag.
        if let next = pendingSwitch, snapshot()?.pressed.isEmpty ?? true {
            pendingSwitch = nil
            attach(next)
        }
        guard controller == nil || controller?.extendedGamepad == nil, now - lastScan >= 1.0 else { return }
        lastScan = now
        let candidates = GCController.controllers()
        if let existing = candidates.first(where: { $0.extendedGamepad != nil }) ?? candidates.first {
            attach(existing)
        }
    }

    private func attach(_ c: GCController) {
        let changed = controller !== c
        controller = c
        c.playerIndex = .index1
        configureSystemGestures(c)
        if changed { onChange?(c) }
    }

    private func detach() {
        controller = nil
        configuredController = nil
        onChange?(nil)
    }

    /// The system otherwise keeps Share, Home and the Options long-press gestures for itself.
    private func configureSystemGestures(_ c: GCController) {
        guard let pad = c.extendedGamepad else { return }
        pad.buttonMenu.preferredSystemGestureState = .disabled
        pad.buttonOptions?.preferredSystemGestureState = .disabled
        pad.buttonHome?.preferredSystemGestureState = .disabled
        if let xbox = pad as? GCXboxGamepad {
            xbox.buttonShare?.preferredSystemGestureState = .disabled
        }
        // Also clear the gesture flag on the physical buttons: some Xbox firmware exposes
        // Share/Menu/View there even when the optional pad properties miss them.
        let physical = c.physicalInputProfile.buttons
        for key in ["Button Menu", "Button Options", "Button Home", "Button Share", "Touchpad Button"] {
            physical[key]?.preferredSystemGestureState = .disabled
        }
        configuredController = ObjectIdentifier(c)
    }

    /// Reads the controller into a PadState. Returns nil when no extended gamepad is connected.
    func snapshot() -> PadState? {
        guard let c = controller, let pad = c.extendedGamepad else { return nil }
        if configuredController != ObjectIdentifier(c) {
            configureSystemGestures(c)
        }

        // Read the named physical buttons too: a few Xbox firmware revisions only update
        // Share/Menu/View (and occasionally face buttons) through the physical profile.
        let physical = c.physicalInputProfile.buttons
        func pressed(_ direct: Bool, _ keys: String...) -> Bool {
            if direct { return true }
            for key in keys where physical[key]?.isPressed == true { return true }
            return false
        }

        var s = PadState()
        if pressed(pad.buttonA.isPressed, "Button A") { s.pressed.insert(.a) }
        if pressed(pad.buttonB.isPressed, "Button B") { s.pressed.insert(.b) }
        if pressed(pad.buttonX.isPressed, "Button X") { s.pressed.insert(.x) }
        if pressed(pad.buttonY.isPressed, "Button Y") { s.pressed.insert(.y) }
        if pressed(pad.leftShoulder.isPressed, "Left Shoulder") { s.pressed.insert(.lb) }
        if pressed(pad.rightShoulder.isPressed, "Right Shoulder") { s.pressed.insert(.rb) }
        let leftTrigger = max(Double(pad.leftTrigger.value), Double(physical["Left Trigger"]?.value ?? 0))
        let rightTrigger = max(Double(pad.rightTrigger.value), Double(physical["Right Trigger"]?.value ?? 0))
        if leftTrigger > 0.45 { s.pressed.insert(.lt) }
        if rightTrigger > 0.45 { s.pressed.insert(.rt) }
        if pressed(pad.dpad.up.isPressed, "Direction Pad Up") { s.pressed.insert(.dpadUp) }
        if pressed(pad.dpad.down.isPressed, "Direction Pad Down") { s.pressed.insert(.dpadDown) }
        if pressed(pad.dpad.left.isPressed, "Direction Pad Left") { s.pressed.insert(.dpadLeft) }
        if pressed(pad.dpad.right.isPressed, "Direction Pad Right") { s.pressed.insert(.dpadRight) }
        if pressed(pad.buttonMenu.isPressed, "Button Menu") { s.pressed.insert(.menu) }
        if pressed(pad.buttonOptions?.isPressed == true, "Button Options") { s.pressed.insert(.view) }
        if pressed(pad.leftThumbstickButton?.isPressed == true, "Left Thumbstick Button") { s.pressed.insert(.l3) }
        if pressed(pad.rightThumbstickButton?.isPressed == true, "Right Thumbstick Button") { s.pressed.insert(.r3) }
        let xboxShare = (pad as? GCXboxGamepad)?.buttonShare?.isPressed == true
        let touchpad = (pad as? GCDualSenseGamepad)?.touchpadButton.isPressed
            ?? (pad as? GCDualShockGamepad)?.touchpadButton.isPressed ?? false
        if pressed(xboxShare || touchpad, "Button Share", "Touchpad Button") { s.pressed.insert(.share) }
        if pressed(pad.buttonHome?.isPressed == true, "Button Home") { s.pressed.insert(.home) }

        s.leftX = Double(pad.leftThumbstick.xAxis.value)
        s.leftY = Double(pad.leftThumbstick.yAxis.value)
        s.rightX = Double(pad.rightThumbstick.xAxis.value)
        s.rightY = Double(pad.rightThumbstick.yAxis.value)
        return s
    }
}
