import CoreHaptics
import GameController

/// Plays short buzz patterns on whichever controller is in use.
///
/// Starting a haptic engine blocks, so all of it happens off the main thread that reads input.
final class Rumbler {
    private let queue = DispatchQueue(label: "ai.buildx.toolpad.rumble", qos: .userInitiated)
    private var engine: CHHapticEngine?
    private var owner: ObjectIdentifier?

    /// `completion` runs on the main queue with nil, or the reason the controller did not buzz.
    func play(_ kind: AgentAlert.Kind, on controller: GCController?, completion: ((String?) -> Void)? = nil) {
        queue.async { [self] in
            var problem = attempt(kind, on: controller)
            if problem != nil && controller?.haptics != nil {
                // The engine may have shut down since the last buzz; a new one usually works.
                engine = nil
                problem = attempt(kind, on: controller)
            }
            DispatchQueue.main.async { completion?(problem) }
        }
    }

    private func attempt(_ kind: AgentAlert.Kind, on controller: GCController?) -> String? {
        guard let controller else { return "No controller is connected." }
        guard let haptics = controller.haptics else { return "This controller cannot buzz." }
        do {
            let id = ObjectIdentifier(controller)
            if engine == nil || owner != id {
                guard let created = haptics.createEngine(withLocality: .default) else {
                    return "macOS did not provide a haptic engine."
                }
                created.playsHapticsOnly = true
                created.isAutoShutdownEnabled = true
                created.stoppedHandler = { [weak self, weak created] reason in
                    // An idle engine restarts on the next buzz, so it is worth keeping.
                    if reason != .idleTimeout { self?.discard(created) }
                }
                created.resetHandler = { [weak self, weak created] in self?.discard(created) }
                engine = created
                owner = id
            }
            guard let engine else { return "macOS did not provide a haptic engine." }
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: Self.events(for: kind), parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Late callbacks from an old engine must not drop the one now in use.
    private func discard(_ stopped: CHHapticEngine?) {
        queue.async { [self] in
            if let stopped, stopped === engine { engine = nil }
        }
    }

    /// Two strong pulses: needs an answer. One soft pulse: finished. Three short pulses: failed.
    private static func events(for kind: AgentAlert.Kind) -> [CHHapticEvent] {
        let pulses: [(start: TimeInterval, length: TimeInterval, strength: Float)]
        switch kind {
        case .attention: pulses = [(0, 0.22, 1), (0.36, 0.22, 1)]
        case .finished: pulses = [(0, 0.28, 0.55)]
        case .failed: pulses = [(0, 0.1, 0.9), (0.2, 0.1, 0.9), (0.4, 0.1, 0.9)]
        }
        return pulses.map { pulse in
            CHHapticEvent(eventType: .hapticContinuous,
                          parameters: [
                              CHHapticEventParameter(parameterID: .hapticIntensity, value: pulse.strength),
                              CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4),
                          ],
                          relativeTime: pulse.start,
                          duration: pulse.length)
        }
    }
}
