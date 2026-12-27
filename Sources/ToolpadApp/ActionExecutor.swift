import Foundation

/// Turns Engine output into real input events and Hex commands.
final class ActionExecutor {
    let poster = EventPoster()
    let hex = HexRunner()

    /// Called on the main queue whenever an action fires, with a human-readable label.
    var onLastAction: ((String) -> Void)?
    /// Called on the main queue after a Hex command finishes: (args, exit status, error text).
    var onHexResult: (([String], Int32, String?) -> Void)?

    /// Called when a button asks for the next waiting agent.
    var onAgentNext: (() -> Void)?

    private let sequenceGap: TimeInterval = 0.06
    private var sequenceRun = 0

    /// Drops the keys a shortcut has not sent yet.
    func cancelSequences() { sequenceRun += 1 }

    func execute(actions: [EmittedAction]) {
        for item in actions {
            perform(item)
        }
    }

    func movePointer(dx: Double, dy: Double) {
        poster.movePointer(dx: dx, dy: dy)
    }

    func scroll(dx: Int, dy: Int) {
        poster.scroll(dx: dx, dy: dy)
    }

    private func displayLabel(for item: EmittedAction) -> String {
        if let label = item.label, !label.isEmpty { return label }
        return item.action.autoLabel
    }

    private func perform(_ item: EmittedAction) {
        switch item.action {
        case .none:
            break

        case .clickLeft:
            if item.phase == .press {
                poster.leftMouseDown()
            } else {
                poster.leftMouseUp()
            }
            onLastAction?(displayLabel(for: item))

        case .clickRight:
            if item.phase == .press {
                poster.clickRight()
                onLastAction?(displayLabel(for: item))
            }

        case .clickMiddle:
            if item.phase == .press {
                poster.clickMiddle()
                onLastAction?(displayLabel(for: item))
            }

        case .key(let stroke):
            poster.tap(stroke)
            onLastAction?(displayLabel(for: item))

        case .sequence(let strokes):
            play(strokes: strokes, index: 0)
            onLastAction?(displayLabel(for: item))

        case .hex(let args):
            let run = sequenceRun
            hex.run(args: args, pressKeys: { [weak self] stroke in
                guard let self, self.sequenceRun == run else { return }
                self.poster.tap(stroke)
            }) { [weak self] status, error in
                self?.onHexResult?(args, status, error)
            }
            onLastAction?(displayLabel(for: item))

        case .agentNext:
            if item.phase == .press {
                onAgentNext?()
                onLastAction?(displayLabel(for: item))
            }

        case .windowNext:
            if item.phase == .press {
                let target = WindowCycler.shared.cycle(direction: 1, appsOnly: false)
                EventLog.write("window next -> \(target)")
                onLastAction?(displayLabel(for: item))
            }

        case .windowPrevious:
            if item.phase == .press {
                let target = WindowCycler.shared.cycle(direction: -1, appsOnly: false)
                EventLog.write("window previous -> \(target)")
                onLastAction?(displayLabel(for: item))
            }

        case .appNext:
            if item.phase == .press {
                let target = WindowCycler.shared.cycle(direction: 1, appsOnly: true)
                EventLog.write("app next -> \(target)")
                onLastAction?(displayLabel(for: item))
            }

        case .appPrevious:
            if item.phase == .press {
                let target = WindowCycler.shared.cycle(direction: -1, appsOnly: true)
                EventLog.write("app previous -> \(target)")
                onLastAction?(displayLabel(for: item))
            }
        }
    }

    /// Leader sequences need a beat between the leader chord and the payload so the TUI handles both.
    private func play(strokes: [KeyStroke], index: Int) {
        guard index < strokes.count else { return }
        poster.tap(strokes[index])
        if index + 1 < strokes.count {
            let next = index + 1, run = sequenceRun
            DispatchQueue.main.asyncAfter(deadline: .now() + sequenceGap) { [weak self] in
                guard let self, self.sequenceRun == run else { return }
                self.play(strokes: strokes, index: next)
            }
        }
    }
}
