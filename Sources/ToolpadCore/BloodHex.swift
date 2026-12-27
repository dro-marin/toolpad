import Foundation

/// What to ask Hex 4 (Blood Hex) for. It has no `hex` command to run; the open app answers on a local socket instead.
enum BloodHexRequest: Equatable {
    case command(String)
    /// Hex 4 has no command for this, so its shortcut is pressed.
    case pasteLast
    case hideWindow

    /// Translates the arguments of a `hex:` action. Nil when Hex 4 has nothing like it.
    init?(args: [String]) {
        switch args {
        case ["dictation", "start"]: self = .command("start")
        case ["dictation", "stop"]: self = .command("stop")
        case ["dictation", "toggle"]: self = .command("toggle")
        case ["dictation", "cancel"]: self = .command("cancel")
        case ["paste-last"]: self = .pasteLast
        case ["screenshot"]: self = .command("capture screen")
        case ["screenshot", "--pick"]: self = .command("capture area")
        case ["annotate", "toggle"]: self = .command("capture annotate")
        case ["meetings", "record"]: self = .command("meeting start")
        case ["meetings", "stop"]: self = .command("meeting stop")
        case ["window", "show"]: self = .command("window")
        case ["window", "hide"]: self = .hideWindow
        default: return nil
        }
    }

    /// Splits a framed reply: `ok` or `err` on the first line, then the text.
    static func parse(reply: String) -> (ok: Bool, text: String)? {
        let lines = reply.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let head = lines.first, head == "ok" || head == "err" else { return nil }
        var text = lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if head == "err", text.hasPrefix("err ") { text.removeFirst(4) }
        return (head == "ok", text)
    }

    /// Hex 4's usual Paste last shortcut, and how Hex reports it. Toolpad presses only this one: any program can
    /// change Hex's settings, so the keys must not come from Hex.
    static let pasteLastStroke = KeyParser.parseStroke("alt+shift+v")!
    static let pasteLastSettings = ["custom:tap:opt+shift+V", "custom:opt+shift+V"]

    /// Whether a closed Hex should be opened for this. Stopping or hiding something never needs that.
    var opensHex: Bool {
        switch self {
        case .command(let command): return !["stop", "cancel", "meeting stop"].contains(command)
        case .pasteLast: return true
        case .hideWindow: return false
        }
    }
}
