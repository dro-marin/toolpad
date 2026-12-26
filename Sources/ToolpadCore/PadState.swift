import Foundation

/// Which button names to show. Bindings use positions, so one config fits both.
enum ControllerFamily: String {
    case xbox, playstation
}

/// Every physical control the app reads. Names follow Xbox; on PlayStation the same positions
/// apply (Cross is `a`, Create is `view`, Options is `menu`) and a touchpad press is `share`.
enum PadButton: String, CaseIterable, Codable, Hashable {
    case a, b, x, y
    case lb, rb, lt, rt
    case dpadUp, dpadDown, dpadLeft, dpadRight
    case menu, view, l3, r3, share, home

    /// Buttons that switch layers instead of firing actions.
    static let modifiers: [PadButton] = [.lb, .rb, .lt, .rt]
    static let bindable: [PadButton] = allCases.filter { !modifiers.contains($0) }

    /// Left-to-right, top-to-bottom order used by the cheat sheet.
    static let displayOrder: [PadButton] = [
        .a, .b, .x, .y,
        .dpadUp, .dpadDown, .dpadLeft, .dpadRight,
        .menu, .view, .l3, .r3,
    ]

    /// Order used by the cheat sheet: face buttons, D-pad, middle controls, triggers-click, Share, Xbox.
    static let sheetOrder: [PadButton] = [
        .a, .b, .x, .y,
        .dpadUp, .dpadDown, .dpadLeft, .dpadRight,
        .menu, .view, .l3, .r3,
        .share, .home,
    ]

    func glyph(for family: ControllerFamily) -> String {
        guard family == .playstation else { return glyph }
        switch self {
        case .a: return "✕"
        case .b: return "○"
        case .x: return "□"
        case .y: return "△"
        case .lb: return "L1"
        case .rb: return "R1"
        case .lt: return "L2"
        case .rt: return "R2"
        case .menu: return "Options"
        case .view: return "Create"
        case .share: return "Touchpad"
        case .home: return "PS"
        default: return glyph
        }
    }

    var glyph: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .x: return "X"
        case .y: return "Y"
        case .lb: return "LB"
        case .rb: return "RB"
        case .lt: return "LT"
        case .rt: return "RT"
        case .dpadUp: return "D-pad ↑"
        case .dpadDown: return "D-pad ↓"
        case .dpadLeft: return "D-pad ←"
        case .dpadRight: return "D-pad →"
        case .menu: return "☰ Menu"
        case .view: return "⧉ View"
        case .l3: return "L3"
        case .r3: return "R3"
        case .share: return "Share"
        case .home: return "Xbox"
        }
    }
}

/// A snapshot of the controller, produced at ~60 Hz.
struct PadState: Equatable {
    var pressed: Set<PadButton> = []
    /// GameController stick axes: x is right-positive, y is up-positive, range -1...1.
    var leftX: Double = 0
    var leftY: Double = 0
    var rightX: Double = 0
    var rightY: Double = 0

    static let idle = PadState()
}

/// Modifier layers. Hold the matching trigger or bumper to enter one.
enum Layer: String, CaseIterable, Codable {
    case base, hex, opencode, system, edit

    var configKey: String {
        switch self {
        case .base: return "base"
        case .hex: return "hex"
        case .opencode: return "opencode"
        case .system: return "system"
        case .edit: return "edit"
        }
    }

    /// Short text shown in the menu bar while the layer is held.
    var badge: String {
        switch self {
        case .base: return "PAD"
        case .hex: return "HEX"
        case .opencode: return "CODE"
        case .system: return "SYS"
        case .edit: return "EDIT"
        }
    }

    var title: String {
        switch self {
        case .base: return "Move"
        case .hex: return "Hex"
        case .opencode: return "OpenCode"
        case .system: return "System"
        case .edit: return "Edit"
        }
    }

    var subtitle: String {
        switch self {
        case .base: return "Pointer, clicks and keys"
        case .hex: return "Voice dictation and desktop capture"
        case .opencode: return "Sessions, models and agents"
        case .system: return "Apps, windows and tabs"
        case .edit: return "Clipboard and text editing"
        }
    }

    var holdButton: PadButton? {
        switch self {
        case .base: return nil
        case .hex: return .lb
        case .opencode: return .rb
        case .system: return .lt
        case .edit: return .rt
        }
    }

    func holdGlyph(for family: ControllerFamily) -> String? { holdButton?.glyph(for: family) }

    /// Priority when more than one layer key is held.
    static func resolve(from pressed: Set<PadButton>) -> Layer {
        if pressed.contains(.lb) { return .hex }
        if pressed.contains(.rb) { return .opencode }
        if pressed.contains(.lt) { return .system }
        if pressed.contains(.rt) { return .edit }
        return .base
    }

    static func fromConfigKey(_ key: String) -> Layer? {
        let normalized = key.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
        for layer in Layer.allCases where layer.configKey.lowercased() == normalized {
            return layer
        }
        return nil
    }
}
