import Foundation

/// Pointer and scroll tuning, optionally overridden field-by-field in config.json.
struct PointerConfig: Codable, Equatable {
    /// Pointer speed in points per second at full stick deflection.
    var speed: Double = 1350
    /// Stick magnitude (0...1) below which the pointer does not move.
    var deadzone: Double = 0.16
    /// Response curve exponent applied after the deadzone. Higher is finer near center.
    var curve: Double = 1.7
    /// Scroll speed in pixels per second at full deflection.
    var scrollSpeed: Double = 1300
    /// Right-stick deadzone for scrolling.
    var scrollDeadzone: Double = 0.22

    init() {}

    init(speed: Double, deadzone: Double, curve: Double, scrollSpeed: Double, scrollDeadzone: Double) {
        self.speed = speed
        self.deadzone = deadzone
        self.curve = curve
        self.scrollSpeed = scrollSpeed
        self.scrollDeadzone = scrollDeadzone
    }

    enum CodingKeys: String, CodingKey {
        case speed, deadzone, curve, scrollSpeed, scrollDeadzone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = PointerConfig()
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? fallback.speed
        deadzone = try c.decodeIfPresent(Double.self, forKey: .deadzone) ?? fallback.deadzone
        curve = try c.decodeIfPresent(Double.self, forKey: .curve) ?? fallback.curve
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? fallback.scrollSpeed
        scrollDeadzone = try c.decodeIfPresent(Double.self, forKey: .scrollDeadzone) ?? fallback.scrollDeadzone
        // Keep values usable even if the file has odd numbers.
        speed = min(max(speed, 100), 6000)
        deadzone = min(max(deadzone, 0.02), 0.8)
        curve = min(max(curve, 0.5), 4.0)
        scrollSpeed = min(max(scrollSpeed, 100), 8000)
        scrollDeadzone = min(max(scrollDeadzone, 0.02), 0.8)
    }
}

/// A resolved button binding.
struct Binding: Equatable {
    var press: Action = .none
    var release: Action = .none
    /// Optional human label shown in the cheat sheet instead of the action's auto label.
    var label: String? = nil
    var repeatOnHold: Bool = false

    var hasAction: Bool { press != .none }

    var displayLabel: String {
        if let label, !label.isEmpty { return label }
        return press.autoLabel
    }

    /// Short key text shown at the right edge of the row when the label is a sentence.
    var keyHint: String? {
        switch press {
        case .key(let stroke):
            if displayLabel != stroke.display { return stroke.display }
            return nil
        case .sequence(let strokes):
            if let label, !label.isEmpty { return strokes.map(\.display).joined(separator: " → ") }
            return nil
        default:
            return nil
        }
    }
}

/// JSON form of a binding: either a single action string, or an object.
enum BindingSpec: Codable, Equatable {
    case single(String)
    case detail(press: String?, release: String?, label: String?, repeatOnHold: Bool?)

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(), let string = try? container.decode(String.self) {
            self = .single(string)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self = .detail(
            press: try c.decodeIfPresent(String.self, forKey: .press),
            release: try c.decodeIfPresent(String.self, forKey: .release),
            label: try c.decodeIfPresent(String.self, forKey: .label),
            repeatOnHold: try c.decodeIfPresent(Bool.self, forKey: .repeatOnHold)
        )
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .single(let string):
            var c = encoder.singleValueContainer()
            try c.encode(string)
        case .detail(let press, let release, let label, let repeatOnHold):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(press, forKey: .press)
            try c.encodeIfPresent(release, forKey: .release)
            try c.encodeIfPresent(label, forKey: .label)
            try c.encodeIfPresent(repeatOnHold, forKey: .repeatOnHold)
        }
    }

    enum CodingKeys: String, CodingKey {
        case press, release, label
        case repeatOnHold = "repeat"
    }
}

/// When the controller buzzes and a notice appears.
struct AlertConfig: Codable, Equatable {
    var needsAnswer = true
    var finished = true
    var failed = true

    func allows(_ kind: AgentAlert.Kind) -> Bool {
        switch kind {
        case .attention: return needsAnswer
        case .finished: return finished
        case .failed: return failed
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        needsAnswer = try c.decodeIfPresent(Bool.self, forKey: .needsAnswer) ?? true
        finished = try c.decodeIfPresent(Bool.self, forKey: .finished) ?? true
        failed = try c.decodeIfPresent(Bool.self, forKey: .failed) ?? true
    }
}

/// The on-screen button guide shown while a layer button is held.
struct GuideConfig: Codable, Equatable {
    var enabled = true
    /// Seconds a layer must be held first, so quick presses stay uncluttered.
    var delay: Double = 0.45

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        delay = min(max(try c.decodeIfPresent(Double.self, forKey: .delay) ?? 0.45, 0), 5)
    }
}

/// Raw config.json shape. Every key is optional so a partial file overrides only what it names.
struct ConfigFile: Codable {
    var enabled: Bool?
    var opencodeLeader: String?
    var pointer: PointerConfig?
    var layers: [String: [String: BindingSpec]]?
    var alerts: AlertConfig? = nil
    var guide: GuideConfig? = nil
    var apps: [String: AppProfileSpec]? = nil
}

/// Fully resolved configuration used by the engine, UI and tests.
struct ResolvedConfig: Equatable {
    var enabled: Bool
    var pointer: PointerConfig
    var leader: KeyStroke
    var bindings: [Layer: [PadButton: Binding]]
    var warnings: [String]
    var alerts = AlertConfig()
    var guide = GuideConfig()
    var profiles: [AppProfile] = []
    /// Layers that lost a button because Hex is not installed.
    private(set) var layersWithoutHex: Set<Layer> = []
    var hexMissing: Bool { !layersWithoutHex.isEmpty }

    init(enabled: Bool = true,
         pointer: PointerConfig = PointerConfig(),
         leader: KeyStroke = KeyParser.defaultLeader,
         bindings: [Layer: [PadButton: Binding]] = [:],
         warnings: [String] = []) {
        self.enabled = enabled
        self.pointer = pointer
        self.leader = leader
        self.bindings = bindings
        self.warnings = warnings
    }

    func binding(_ layer: Layer, _ button: PadButton) -> Binding {
        bindings[layer]?[button] ?? Binding()
    }

    func profile(for layer: Layer, app bundleID: String?) -> AppProfile? {
        guard layer == .opencode, let bundleID else { return nil }
        return profiles.first { $0.matches(bundleID) }
    }

    /// The binding while `bundleID` is in front. Buttons a profile leaves out keep the layer's own.
    func binding(_ layer: Layer, _ button: PadButton, app bundleID: String?) -> Binding {
        profile(for: layer, app: bundleID)?.bindings[button] ?? binding(layer, button)
    }

    func title(for layer: Layer, app bundleID: String?) -> String {
        if layer == .hex && layersWithoutHex.contains(.hex) && !PadButton.displayOrder.contains(where: { $0 != .r3 && binding(.hex, $0).hasAction }) { return "Hex is not installed" }
        return profile(for: layer, app: bundleID)?.title ?? layer.title
    }

    /// Without Hex, buttons that would run it do nothing, except X on the base layer, which becomes Space.
    func adapted(hexAvailable: Bool) -> ResolvedConfig {
        guard !hexAvailable else { return self }
        var copy = self
        func strip(_ bindings: [PadButton: Binding], on layer: Layer) -> [PadButton: Binding] {
            bindings.mapValues { binding in
                guard binding.press.usesHex || binding.release.usesHex else { return binding }
                copy.layersWithoutHex.insert(layer)
                return Binding()
            }
        }
        for (layer, buttons) in bindings { copy.bindings[layer] = strip(buttons, on: layer) }
        for index in profiles.indices { copy.profiles[index].bindings = strip(profiles[index].bindings, on: .opencode) }
        if binding(.base, .x).press.usesHex, let space = Action.parse("key:space", leader: leader) {
            copy.bindings[.base]?[.x] = Binding(press: space)
        }
        return copy
    }

    static let configURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/toolpad/config.json")

    // MARK: Defaults

    private static func s(_ action: String) -> BindingSpec { .single(action) }

    private static func d(_ press: String,
                          release: String? = nil,
                          label: String? = nil,
                          repeating: Bool? = nil) -> BindingSpec {
        .detail(press: press, release: release, label: label, repeatOnHold: repeating)
    }

    private static func off() -> BindingSpec { .single("none") }

    static func defaultLayerSpecs() -> [String: [String: BindingSpec]] {
        func dict(_ pairs: [(PadButton, BindingSpec)]) -> [String: BindingSpec] {
            var out: [String: BindingSpec] = [:]
            for (button, spec) in pairs { out[button.rawValue] = spec }
            return out
        }

        return [
            Layer.base.configKey: dict([
                (.a, s("click:left")),
                (.b, s("click:right")),
                (.x, s("hex:dictation toggle")),
                (.y, s("key:return")),
                (.dpadUp, d("key:up", repeating: true)),
                (.dpadDown, d("key:down", repeating: true)),
                (.dpadLeft, d("key:left", repeating: true)),
                (.dpadRight, d("key:right", repeating: true)),
                (.menu, d("key:backspace", repeating: true)),
                (.view, s("key:escape")),
                (.r3, s("key:tab")),
                (.l3, d("hex:dictation start", release: "hex:dictation stop", label: "Hold to talk · release to finish")),
                (.share, s("hex:dictation toggle")),
                (.home, off()),
            ]),
            Layer.hex.configKey: dict([
                (.a, d("hex:dictation start", release: "hex:dictation stop", label: "Hold to talk · release to finish")),
                (.b, d("hex:dictation cancel", label: "Cancel dictation")),
                (.x, d("hex:paste-last", label: "Paste last dictation")),
                (.y, d("hex:annotate toggle", label: "Annotate screen")),
                (.dpadUp, d("hex:screenshot --pick", label: "Screenshot picker")),
                (.dpadDown, d("hex:screenshot", label: "Screenshot display")),
                (.dpadLeft, d("hex:meetings record", label: "Record meeting")),
                (.dpadRight, d("hex:meetings stop", label: "Stop meeting")),
                (.menu, d("hex:window show", label: "Show Hex window")),
                (.view, d("hex:window hide", label: "Hide Hex window")),
                (.l3, d("hex:dictation start", release: "hex:dictation stop", label: "Hold to talk · release to finish")),
                (.r3, d("ctrl+c", label: "Control-C")),
                (.share, s("hex:dictation toggle")),
                (.home, off()),
            ]),
            // OpenCode TUI (runs inside iTerm2): TUI keymap chords only. Apple menu
            // shortcuts like ⌘N or ⌘K are swallowed by the terminal and never reach the TUI.
            Layer.opencode.configKey: dict([
                (.a, d("<leader>n", label: "New session")),
                (.b, d("key:escape", label: "Interrupt / close modal")),
                (.x, d("<leader>b", label: "Toggle sidebar")),
                (.y, d("ctrl+p", label: "Command palette")),
                (.dpadUp, d("key:up", repeating: true)),
                (.dpadDown, d("key:down", repeating: true)),
                (.dpadLeft, d("alt+up", label: "Previous tab")),
                (.dpadRight, d("alt+down", label: "Next tab")),
                (.menu, d("<leader>l", label: "List sessions")),
                (.view, d("<leader>f", label: "Find")),
                (.l3, d("window:prev", label: "Previous window")),
                (.r3, d("agent:next", label: "Jump to waiting agent")),
                (.share, s("hex:dictation toggle")),
                (.home, off()),
            ]),
            // Everyday macOS: native window/app switching that works regardless of the
            // frontmost app, plus standard system chords.
            Layer.system.configKey: dict([
                (.a, d("app:next", label: "Next app")),
                (.b, d("cmd+w", label: "Close tab / window")),
                (.x, d("cmd+t", label: "New tab")),
                (.y, d("app:prev", label: "Previous app")),
                (.dpadUp, d("ctrl+up", label: "Mission Control")),
                (.dpadDown, d("ctrl+down", label: "App Exposé")),
                (.dpadLeft, d("window:prev", label: "Previous window")),
                (.dpadRight, d("window:next", label: "Next window")),
                (.menu, d("cmd+space", label: "Spotlight")),
                (.view, d("cmd+shift+t", label: "Reopen closed tab")),
                (.l3, d("window:prev", label: "Previous window")),
                (.r3, d("window:next", label: "Next window")),
                (.share, s("hex:dictation toggle")),
                (.home, off()),
            ]),
            Layer.edit.configKey: dict([
                (.a, d("cmd+c", label: "Copy")),
                (.b, d("cmd+v", label: "Paste")),
                (.x, d("cmd+x", label: "Cut")),
                (.y, d("cmd+z", label: "Undo")),
                (.dpadUp, d("cmd+a", label: "Select all")),
                (.dpadDown, d("key:backspace", repeating: true)),
                (.dpadLeft, d("alt+left", label: "Word left", repeating: true)),
                (.dpadRight, d("alt+right", label: "Word right", repeating: true)),
                (.menu, d("cmd+f", label: "Find")),
                (.view, d("cmd+shift+z", label: "Redo")),
                (.l3, d("key:home", label: "Line start")),
                (.r3, d("key:end", label: "Line end")),
                (.share, s("hex:dictation toggle")),
                (.home, off()),
            ]),
        ]
    }

    static func defaultConfigFile() -> ConfigFile {
        ConfigFile(enabled: true,
                   opencodeLeader: "ctrl+x",
                   pointer: PointerConfig(),
                   layers: defaultLayerSpecs(),
                   alerts: AlertConfig(),
                   guide: GuideConfig())
    }

    static func defaults() -> ResolvedConfig {
        build(file: defaultConfigFile()).config
    }

    // MARK: Parsing

    private static func normalizeButtonKey(_ raw: String) -> PadButton? {
        let normalized = raw.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
        for button in PadButton.allCases where button.rawValue.lowercased() == normalized {
            return button
        }
        return nil
    }

    private static func parseBinding(_ spec: BindingSpec,
                                     leader: KeyStroke,
                                     context: String,
                                     warnings: inout [String]) -> Binding? {
        switch spec {
        case .single(let string):
            guard let action = Action.parse(string, leader: leader) else {
                warnings.append("\(context): cannot parse action \"\(string)\"")
                return nil
            }
            return Binding(press: action)
        case .detail(let pressSpec, let releaseSpec, let label, let repeatOnHold):
            if pressSpec == nil && releaseSpec == nil {
                warnings.append("\(context): needs press or release")
                return nil
            }
            var press: Action = .none
            if let pressSpec {
                guard let action = Action.parse(pressSpec, leader: leader) else {
                    warnings.append("\(context): cannot parse press \"\(pressSpec)\"")
                    return nil
                }
                press = action
            }
            var release: Action = .none
            if let releaseSpec {
                guard let action = Action.parse(releaseSpec, leader: leader) else {
                    warnings.append("\(context): cannot parse release \"\(releaseSpec)\"")
                    return nil
                }
                release = action
            }
            return Binding(press: press, release: release, label: label, repeatOnHold: repeatOnHold ?? false)
        }
    }

    static func build(file: ConfigFile) -> (config: ResolvedConfig, warnings: [String]) {
        var warnings: [String] = []

        let leaderString = file.opencodeLeader ?? "ctrl+x"
        let leader: KeyStroke
        if let parsed = KeyParser.parseStroke(leaderString) {
            leader = parsed
        } else {
            warnings.append("opencodeLeader \"\(leaderString)\" is not a key combo; using ctrl+x")
            leader = KeyParser.defaultLeader
        }

        var bindings: [Layer: [PadButton: Binding]] = [:]
        let defaultSpecs = defaultLayerSpecs()
        for layer in Layer.allCases {
            bindings[layer] = [:]
            guard let specs = defaultSpecs[layer.configKey] else { continue }
            for (buttonKey, spec) in specs {
                guard let button = normalizeButtonKey(buttonKey) else { continue }
                var ignored: [String] = []
                if let binding = parseBinding(spec, leader: leader, context: "default \(layer.configKey).\(buttonKey)", warnings: &ignored) {
                    bindings[layer]![button] = binding
                }
            }
        }

        if let layers = file.layers {
            for (layerKey, specs) in layers {
                guard let layer = Layer.fromConfigKey(layerKey) else {
                    warnings.append("Unknown layer \"\(layerKey)\" ignored")
                    continue
                }
                for (buttonKey, spec) in specs {
                    guard let button = normalizeButtonKey(buttonKey) else {
                        warnings.append("Unknown button \"\(buttonKey)\" in layer \"\(layerKey)\" ignored")
                        continue
                    }
                    if PadButton.modifiers.contains(button) {
                        warnings.append("\"\(buttonKey)\" switches layers and cannot be bound in \"\(layerKey)\"")
                        continue
                    }
                    if let binding = parseBinding(spec, leader: leader, context: "\(layerKey).\(buttonKey)", warnings: &warnings) {
                        bindings[layer]![button] = binding
                    }
                    // Invalid entries keep the default binding for that button.
                }
            }
        }

        let pointer = file.pointer ?? PointerConfig()
        let profiles = buildProfiles(overrides: file.apps ?? [:], leader: leader, warnings: &warnings)
        var config = ResolvedConfig(enabled: file.enabled ?? true,
                                    pointer: pointer,
                                    leader: leader,
                                    bindings: bindings,
                                    warnings: warnings)
        config.alerts = file.alerts ?? AlertConfig()
        config.guide = file.guide ?? GuideConfig()
        config.profiles = profiles
        return (config, warnings)
    }

    private static func buildProfiles(overrides: [String: AppProfileSpec],
                                      leader: KeyStroke,
                                      warnings: inout [String]) -> [AppProfile] {
        let builtIn = AppProfile.defaultSpecs
        // The file's own profiles come first so they win when two name the same app.
        let ids = overrides.keys.sorted() + builtIn.keys.sorted().filter { overrides[$0] == nil }
        return ids.compactMap { id in
            let base = builtIn[id], custom = overrides[id]
            let bundleIDs = custom?.bundleIDs ?? base?.bundleIDs ?? []
            if base == nil && bundleIDs.isEmpty {
                warnings.append("apps.\(id): needs bundleIDs")
                return nil
            }
            var bindings: [PadButton: Binding] = [:]
            for specs in [base?.buttons, custom?.buttons].compactMap({ $0 }) {
                for (key, spec) in specs {
                    guard let button = normalizeButtonKey(key), !PadButton.modifiers.contains(button) else {
                        warnings.append("apps.\(id): \"\(key)\" is not a button you can set")
                        continue
                    }
                    if let binding = parseBinding(spec, leader: leader, context: "apps.\(id).\(key)", warnings: &warnings) {
                        bindings[button] = binding
                    }
                }
            }
            return AppProfile(id: id, title: custom?.title ?? base?.title ?? id, bundleIDs: bundleIDs, bindings: bindings)
        }
    }

    static func parse(jsonData: Data) -> (config: ResolvedConfig?, warnings: [String]) {
        do {
            let file = try JSONDecoder().decode(ConfigFile.self, from: jsonData)
            let built = build(file: file)
            return (built.config, built.warnings)
        } catch {
            return (nil, ["config.json did not parse: \(error.localizedDescription)"])
        }
    }

    static func writeDefault(to url: URL = configURL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(defaultConfigFile())
        data.append(0x0A)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    /// Loads config.json, writing the default file on first run. Never throws.
    static func loadOrCreate(at url: URL = configURL) -> ResolvedConfig {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            do {
                try writeDefault(to: url)
                return defaults()
            } catch {
                var fallback = defaults()
                fallback.warnings = ["Could not write default config.json: \(error.localizedDescription)"]
                return fallback
            }
        }
        do {
            let data = try Data(contentsOf: url)
            let parsed = parse(jsonData: data)
            if let config = parsed.config {
                return config
            }
            var fallback = defaults()
            fallback.warnings = parsed.warnings
            return fallback
        } catch {
            var fallback = defaults()
            fallback.warnings = ["Could not read config.json: \(error.localizedDescription)"]
            return fallback
        }
    }

    /// Re-reads config.json. Returns nil (keeping the caller's current config) when the file is unreadable.
    static func reload(at url: URL = configURL) -> (config: ResolvedConfig?, warnings: [String]) {
        guard let data = try? Data(contentsOf: url) else {
            return (nil, ["Could not read config.json"])
        }
        return parse(jsonData: data)
    }
}
