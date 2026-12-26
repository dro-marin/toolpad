import Foundation

/// One action leaving the engine, with enough context for feedback and logging.
struct EmittedAction: Equatable {
    enum Phase: Equatable { case press, release }
    let action: Action
    let phase: Phase
    let button: PadButton
    let layer: Layer
    let label: String?
}

/// Everything one engine tick produces.
struct EngineOutput: Equatable {
    var actions: [EmittedAction] = []
    var pointerDX: Double = 0
    var pointerDY: Double = 0
    var scrollDX: Int = 0
    var scrollDY: Int = 0
    var layer: Layer = .base
    var layerChanged: Bool = false
}

/// Pure input state machine: PadState + time -> discrete actions, pointer and scroll deltas.
struct Engine {
    var config: ResolvedConfig
    /// Bundle ID of the app in front, which can change what the RB / R1 layer does.
    var frontApp: String? {
        didSet {
            // A key held to repeat in one app must not keep typing into the next one.
            if frontApp != oldValue { repeatDue.removeAll() }
        }
    }

    private(set) var layer: Layer = .base
    private var previousPressed: Set<PadButton> = []
    private var held: [PadButton: (binding: Binding, layer: Layer)] = [:]
    private var repeatDue: [PadButton: TimeInterval] = [:]
    private var lastTick: TimeInterval?
    /// Set by reset(): the next tick adopts the current pressed set without firing presses.
    private var needsResync = false
    private var scrollRemainderX: Double = 0
    private var scrollRemainderY: Double = 0

    var repeatDelay: TimeInterval = 0.34
    var repeatInterval: TimeInterval = 0.068

    init(config: ResolvedConfig) {
        self.config = config
    }

    mutating func tick(state: PadState, at time: TimeInterval) -> EngineOutput {
        var out = EngineOutput()
        var dt: Double = 0
        if let last = lastTick {
            dt = min(max(time - last, 0), 0.05)
        }
        lastTick = time

        if !config.enabled {
            if !held.isEmpty || !previousPressed.isEmpty {
                out.actions = reset()
            }
            previousPressed = state.pressed
            lastTick = time
            layer = .base
            out.layer = .base
            return out
        }

        if needsResync {
            // After a reset (pause, disconnect, config swap), buttons still held are
            // adopted silently so they only fire once pressed again.
            needsResync = false
            previousPressed = state.pressed
            held.removeAll()
            repeatDue.removeAll()
            out.layer = .base
            return out
        }

        let newLayer = Layer.resolve(from: state.pressed)
        if newLayer != layer {
            layer = newLayer
            out.layerChanged = true
        }
        out.layer = layer

        let current = state.pressed
        let modifiers = Set(PadButton.modifiers)

        // Releases use the binding that fired on press, even if the layer changed since.
        for button in previousPressed.subtracting(current) where !modifiers.contains(button) {
            guard let entry = held.removeValue(forKey: button) else { continue }
            repeatDue.removeValue(forKey: button)
            if entry.binding.release != .none {
                out.actions.append(EmittedAction(action: entry.binding.release,
                                                 phase: .release,
                                                 button: button,
                                                 layer: entry.layer,
                                                 label: entry.binding.label))
            } else if entry.binding.press == .clickLeft {
                out.actions.append(EmittedAction(action: .clickLeft,
                                                 phase: .release,
                                                 button: button,
                                                 layer: entry.layer,
                                                 label: nil))
            }
        }

        // Presses
        for button in current.subtracting(previousPressed) where !modifiers.contains(button) {
            let binding = config.binding(layer, button, app: frontApp)
            guard binding.hasAction else { continue }
            held[button] = (binding, layer)
            out.actions.append(EmittedAction(action: binding.press,
                                             phase: .press,
                                             button: button,
                                             layer: layer,
                                             label: binding.label))
            if binding.repeatOnHold {
                repeatDue[button] = time + repeatDelay
            }
        }

        // Auto-repeat for held navigation keys
        if !repeatDue.isEmpty {
            for (button, due) in repeatDue where current.contains(button) {
                guard time >= due else { continue }
                if let entry = held[button], entry.binding.repeatOnHold, entry.binding.press != .none {
                    out.actions.append(EmittedAction(action: entry.binding.press,
                                                     phase: .press,
                                                     button: button,
                                                     layer: entry.layer,
                                                     label: nil))
                    repeatDue[button] = time + repeatInterval
                } else {
                    repeatDue.removeValue(forKey: button)
                }
            }
        }

        previousPressed = current

        // Pointer and scroll live on the base layer only.
        if layer == .base {
            let pointer = config.pointer

            let lx = Double(state.leftX)
            let ly = Double(state.leftY)
            let magnitude = (lx * lx + ly * ly).squareRoot()
            if magnitude > pointer.deadzone && dt > 0 {
                let normalized = min(1.0, (magnitude - pointer.deadzone) / max(0.0001, 1 - pointer.deadzone))
                let shaped = pow(normalized, max(0.1, pointer.curve))
                let velocity = pointer.speed * shaped
                out.pointerDX = (lx / magnitude) * velocity * dt
                out.pointerDY = -(ly / magnitude) * velocity * dt
            }

            let rx = Double(state.rightX)
            let ry = Double(state.rightY)
            let rightMagnitude = (rx * rx + ry * ry).squareRoot()
            if rightMagnitude > pointer.scrollDeadzone && dt > 0 {
                let normalized = min(1.0, (rightMagnitude - pointer.scrollDeadzone) / max(0.0001, 1 - pointer.scrollDeadzone))
                let shaped = pow(normalized, 1.4)
                let velocity = pointer.scrollSpeed * shaped
                scrollRemainderX += (rx / rightMagnitude) * velocity * dt
                scrollRemainderY += (ry / rightMagnitude) * velocity * dt
            }

            let scrollX = scrollRemainderX.rounded(.towardZero)
            let scrollY = scrollRemainderY.rounded(.towardZero)
            if scrollX != 0 || scrollY != 0 {
                out.scrollDX = Int(scrollX)
                out.scrollDY = Int(scrollY)
                scrollRemainderX -= scrollX
                scrollRemainderY -= scrollY
            }
        } else {
            scrollRemainderX = 0
            scrollRemainderY = 0
        }

        return out
    }

    /// Releases everything currently held. Used on controller disconnect, pause and config swaps.
    mutating func reset() -> [EmittedAction] {
        var actions: [EmittedAction] = []
        for (button, entry) in held {
            if entry.binding.release != .none {
                actions.append(EmittedAction(action: entry.binding.release,
                                             phase: .release,
                                             button: button,
                                             layer: entry.layer,
                                             label: entry.binding.label))
            } else if entry.binding.press == .clickLeft {
                actions.append(EmittedAction(action: .clickLeft,
                                             phase: .release,
                                             button: button,
                                             layer: entry.layer,
                                             label: nil))
            }
        }
        held.removeAll()
        repeatDue.removeAll()
        previousPressed = []
        scrollRemainderX = 0
        scrollRemainderY = 0
        lastTick = nil
        layer = .base
        needsResync = true
        return actions
    }
}
