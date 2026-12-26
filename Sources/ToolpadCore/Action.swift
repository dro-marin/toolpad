import Foundation
import CoreGraphics

/// One key press with its modifier flags.
struct KeyStroke: Equatable {
    let keyCode: CGKeyCode
    let flags: CGEventFlags
    let keyName: String
    let display: String
}

/// Parses shortcut strings such as `cmd+shift+t`, `alt+up`, `<leader>n` and `leader+return`.
enum KeyParser {

    static let modifierAliases: [(String, CGEventFlags)] = [
        ("cmd", .maskCommand), ("command", .maskCommand), ("super", .maskCommand), ("meta", .maskCommand), ("⌘", .maskCommand),
        ("shift", .maskShift), ("⇧", .maskShift),
        ("alt", .maskAlternate), ("opt", .maskAlternate), ("option", .maskAlternate), ("⌥", .maskAlternate),
        ("ctrl", .maskControl), ("control", .maskControl), ("ctl", .maskControl), ("⌃", .maskControl),
        ("fn", .maskSecondaryFn), ("function", .maskSecondaryFn),
    ]

    static let keys: [String: (CGKeyCode, String)] = [
        "a": (0, "A"), "s": (1, "S"), "d": (2, "D"), "f": (3, "F"), "h": (4, "H"),
        "g": (5, "G"), "z": (6, "Z"), "x": (7, "X"), "c": (8, "C"), "v": (9, "V"),
        "b": (11, "B"), "q": (12, "Q"), "w": (13, "W"), "e": (14, "E"), "r": (15, "R"),
        "y": (16, "Y"), "t": (17, "T"),
        "1": (18, "1"), "2": (19, "2"), "3": (20, "3"), "4": (21, "4"), "6": (22, "6"),
        "5": (23, "5"), "=": (24, "="), "equal": (24, "="), "9": (25, "9"), "7": (26, "7"),
        "-": (27, "-"), "minus": (27, "-"), "8": (28, "8"), "0": (29, "0"),
        "]": (30, "]"), "rightbracket": (30, "]"), "o": (31, "O"), "u": (32, "U"),
        "[": (33, "["), "leftbracket": (33, "["), "i": (34, "I"), "p": (35, "P"),
        "return": (36, "↩"), "enter": (36, "↩"), "l": (37, "L"), "j": (38, "J"),
        "'": (39, "'"), "quote": (39, "'"), "k": (40, "K"), ";": (41, ";"), "semicolon": (41, ";"),
        "\\": (42, "\\"), "backslash": (42, "\\"), ",": (43, ","), "comma": (43, ","),
        "/": (44, "/"), "slash": (44, "/"), "n": (45, "N"), "m": (46, "M"),
        ".": (47, "."), "period": (47, "."), "tab": (48, "⇥"), "space": (49, "␣"),
        "`": (50, "`"), "backtick": (50, "`"), "backspace": (51, "⌫"),
        "escape": (53, "⎋"), "esc": (53, "⎋"),
        "f1": (122, "F1"), "f2": (120, "F2"), "f3": (99, "F3"), "f4": (118, "F4"),
        "f5": (96, "F5"), "f6": (97, "F6"), "f7": (98, "F7"), "f8": (100, "F8"),
        "f9": (101, "F9"), "f10": (109, "F10"), "f11": (103, "F11"), "f12": (111, "F12"),
        "home": (115, "↖"), "pageup": (116, "⇞"), "pgup": (116, "⇞"),
        "delete": (117, "⌦"), "del": (117, "⌦"), "forwarddelete": (117, "⌦"),
        "end": (119, "↘"), "pagedown": (121, "⇟"), "pgdn": (121, "⇟"),
        "left": (123, "←"), "right": (124, "→"), "down": (125, "↓"), "up": (126, "↑"),
    ]

    /// Friendly names for unmodified special keys.
    static let plainKeyNames: [String: String] = [
        "return": "Enter", "enter": "Enter",
        "escape": "Escape", "esc": "Escape",
        "tab": "Tab",
        "backspace": "Backspace",
        "delete": "Forward delete", "del": "Forward delete", "forwarddelete": "Forward delete",
        "space": "Space",
        "up": "Up", "down": "Down", "left": "Left", "right": "Right",
        "pageup": "Page Up", "pgup": "Page Up", "pagedown": "Page Down", "pgdn": "Page Down",
        "home": "Home", "end": "End",
    ]

    static let defaultLeader = KeyStroke(keyCode: 7, flags: .maskControl, keyName: "x", display: "⌃X")

    static func modifierSymbols(_ flags: CGEventFlags) -> String {
        var out = ""
        if flags.contains(.maskControl) { out += "⌃" }
        if flags.contains(.maskAlternate) { out += "⌥" }
        if flags.contains(.maskShift) { out += "⇧" }
        if flags.contains(.maskCommand) { out += "⌘" }
        if flags.contains(.maskSecondaryFn) { out += "fn " }
        return out
    }

    /// Parses a single stroke like `cmd+shift+t` or `alt+up`.
    static func parseStroke(_ raw: String) -> KeyStroke? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: "+", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard let keyToken = parts.last, !keyToken.isEmpty else { return nil }
        var flags: CGEventFlags = []
        for modifier in parts.dropLast() {
            guard let match = modifierAliases.first(where: { $0.0 == modifier }) else { return nil }
            flags.insert(match.1)
        }
        guard let (code, glyph) = keys[keyToken] else { return nil }
        let display = modifierSymbols(flags) + glyph
        return KeyStroke(keyCode: code, flags: flags, keyName: keyToken, display: display)
    }

    /// Parses one or more whitespace-separated strokes. Leader prefixes expand to the leader key.
    static func parseSequence(_ spec: String, leader: KeyStroke) -> [KeyStroke]? {
        let tokens = spec.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map { String($0).lowercased() }
        guard !tokens.isEmpty else { return nil }
        var strokes: [KeyStroke] = []
        for token in tokens {
            if token == "<leader>" || token == "leader" {
                strokes.append(leader)
                continue
            }
            if token.hasPrefix("<leader>") {
                strokes.append(leader)
                var rest = String(token.dropFirst("<leader>".count))
                if rest.hasPrefix("+") { rest.removeFirst() }
                if rest.isEmpty { continue }
                guard let stroke = parseStroke(rest) else { return nil }
                strokes.append(stroke)
                continue
            }
            if token.hasPrefix("leader+") {
                strokes.append(leader)
                let rest = String(token.dropFirst("leader+".count))
                guard let stroke = parseStroke(rest) else { return nil }
                strokes.append(stroke)
                continue
            }
            guard let stroke = parseStroke(token) else { return nil }
            strokes.append(stroke)
        }
        return strokes.isEmpty ? nil : strokes
    }
}

/// What a binding does.
enum Action: Equatable {
    case none
    /// Left mouse down on press, up on release. Double-clicks are detected by the executor.
    case clickLeft
    case clickRight
    case clickMiddle
    case key(KeyStroke)
    case sequence([KeyStroke])
    case hex(args: [String])
    /// Native window switching across all visible windows (no shortcut needed).
    case windowNext
    case windowPrevious
    /// Native switching to the next/previous app's front window.
    case appNext
    case appPrevious
    /// Opens the OpenCode tab that is waiting for an answer or has just finished.
    case agentNext

    var shortLabel: String {
        switch self {
        case .none: return ""
        case .clickLeft: return "Click"
        case .clickRight: return "Right click"
        case .clickMiddle: return "Middle click"
        case .key(let stroke): return stroke.display
        case .sequence(let strokes): return strokes.map(\.display).joined(separator: " ")
        case .hex(let args): return Action.hexShortLabel(args)
        case .windowNext: return "NEXT WIN"
        case .windowPrevious: return "PREV WIN"
        case .appNext: return "NEXT APP"
        case .appPrevious: return "PREV APP"
        case .agentNext: return "NEXT AGENT"
        }
    }

    /// Label for the cheat sheet when the binding has no custom label.
    var autoLabel: String {
        switch self {
        case .none: return "—"
        case .clickLeft: return "Left click"
        case .clickRight: return "Right click"
        case .clickMiddle: return "Middle click"
        case .key(let stroke):
            if stroke.flags.isEmpty, let name = KeyParser.plainKeyNames[stroke.keyName] { return name }
            return stroke.display
        case .sequence(let strokes):
            return strokes.map(\.display).joined(separator: " → ")
        case .hex(let args):
            return Action.hexFriendlyLabel(args)
        case .windowNext: return "Next window"
        case .windowPrevious: return "Previous window"
        case .appNext: return "Next app"
        case .appPrevious: return "Previous app"
        case .agentNext: return "Jump to waiting agent"
        }
    }

    var usesHex: Bool {
        if case .hex = self { return true }
        return false
    }

    static func hexShortLabel(_ args: [String]) -> String {
        let joined = args.joined(separator: " ")
        if joined.hasPrefix("dictation toggle") { return "DICTATE" }
        if joined.hasPrefix("dictation start") { return "TALK" }
        if joined.hasPrefix("dictation stop") { return "FINISH" }
        if joined.hasPrefix("dictation cancel") { return "CANCEL" }
        if joined == "paste-last" { return "PASTE LAST" }
        if joined.hasPrefix("annotate toggle") { return "ANNOTATE" }
        if joined.hasPrefix("screenshot") && args.contains("--pick") { return "SCREEN PICK" }
        if joined.hasPrefix("screenshot") { return "SCREENSHOT" }
        if joined.hasPrefix("meetings record") { return "REC MEETING" }
        if joined.hasPrefix("meetings stop") { return "STOP MEETING" }
        if joined.hasPrefix("window show") { return "SHOW HEX" }
        if joined.hasPrefix("window hide") { return "HIDE HEX" }
        return "HEX"
    }

    static func hexFriendlyLabel(_ args: [String]) -> String {
        let joined = args.joined(separator: " ")
        if joined.hasPrefix("dictation toggle") { return "Dictate with Hex" }
        if joined.hasPrefix("dictation start") { return "Dictation on (hold to talk)" }
        if joined.hasPrefix("dictation stop") { return "Finish dictation" }
        if joined.hasPrefix("dictation cancel") { return "Cancel dictation" }
        if joined == "paste-last" { return "Paste last dictation" }
        if joined.hasPrefix("annotate toggle") { return "Annotate the screen" }
        if joined.hasPrefix("screenshot") && args.contains("--pick") { return "Screenshot: pick area or window" }
        if joined.hasPrefix("screenshot") { return "Screenshot display under pointer" }
        if joined.hasPrefix("meetings record") { return "Record a meeting" }
        if joined.hasPrefix("meetings stop") { return "Stop meeting and transcribe" }
        if joined.hasPrefix("window show") { return "Show Hex window" }
        if joined.hasPrefix("window hide") { return "Hide Hex window" }
        return "Hex: \(joined)"
    }

    /// Parses the string form used in config.json.
    static func parse(_ spec: String, leader: KeyStroke) -> Action? {
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower == "none" || lower == "off" { return Action.none }
        if lower.hasPrefix("key:") {
            let rest = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            guard let strokes = KeyParser.parseSequence(rest, leader: leader) else { return nil }
            if strokes.count == 1 { return .key(strokes[0]) }
            return .sequence(strokes)
        }
        if lower.hasPrefix("window:") {
            let name = String(lower.dropFirst("window:".count)).trimmingCharacters(in: .whitespaces)
            switch name {
            case "next": return .windowNext
            case "prev", "previous": return .windowPrevious
            default: return nil
            }
        }
        if lower.hasPrefix("app:") {
            let name = String(lower.dropFirst("app:".count)).trimmingCharacters(in: .whitespaces)
            switch name {
            case "next": return .appNext
            case "prev", "previous": return .appPrevious
            default: return nil
            }
        }
        if lower == "agent:next" { return .agentNext }
        if lower.hasPrefix("hex:") || lower.hasPrefix("hex ") {
            let rest = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            let args = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard !args.isEmpty else { return nil }
            return .hex(args: args)
        }
        if lower.hasPrefix("click:") || lower.hasPrefix("mouse:") {
            let name = String(lower.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            switch name {
            case "left": return .clickLeft
            case "right": return .clickRight
            case "middle": return .clickMiddle
            default: return nil
            }
        }
        guard let strokes = KeyParser.parseSequence(trimmed, leader: leader) else { return nil }
        if strokes.count == 1 { return .key(strokes[0]) }
        return .sequence(strokes)
    }
}
