import Foundation

/// Decides which alert to announce now. A question gets a few seconds to itself; a result that
/// arrives meanwhile is held and said afterwards, unless it is out of date by then.
struct AlertGate {
    var questionTime: TimeInterval = 5

    private(set) var held: AgentAlert?
    private var quietUntil: TimeInterval = -.infinity

    /// `alerts` come most urgent first. One is announced at a time; the menu lists the rest.
    mutating func offer(_ alerts: [AgentAlert], settings: AlertConfig, at time: TimeInterval) -> AgentAlert? {
        if let held, alerts.contains(where: { $0.sessionID == held.sessionID }) { self.held = nil }
        guard let alert = alerts.first(where: { settings.allows($0.kind) }) else { return nil }
        if alert.kind == .attention {
            quietUntil = time + questionTime
            return alert
        }
        if time < quietUntil {
            if alert.kind.urgency >= held?.kind.urgency ?? 0 { held = alert }
            return nil
        }
        return alert
    }

    /// The held alert, once the question has had its time.
    mutating func due(at time: TimeInterval) -> AgentAlert? {
        guard time >= quietUntil, let alert = held else { return nil }
        held = nil
        return alert
    }

    /// Opening a session answers its alert.
    mutating func opened(_ sessionID: String) {
        if held?.sessionID == sessionID { held = nil }
        quietUntil = -.infinity
    }

    mutating func clear() {
        held = nil
        quietUntil = -.infinity
    }
}
