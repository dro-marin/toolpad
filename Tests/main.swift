import Foundation

var failures = 0
var checks = 0

func check(_ condition: Bool, _ message: String, line: UInt = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL [line \(line)] \(message)")
    }
}

func equal<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: UInt = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL [line \(line)] \(message): expected \(expected), got \(actual)")
    }
}

// MARK: - Key parsing

let leader = KeyParser.defaultLeader
equal(leader.display, "⌃X", "default leader display")

do {
    let stroke = KeyParser.parseStroke("cmd+shift+t")
    check(stroke != nil, "cmd+shift+t parses")
    equal(stroke?.keyCode, 17, "t key code")
    equal(stroke?.display, "⇧⌘T", "modifier display order")
    check(stroke?.flags.contains(.maskCommand) == true && stroke?.flags.contains(.maskShift) == true, "flags")
}

equal(KeyParser.parseStroke("alt+up")?.keyCode, 126, "alt+up key code")
equal(KeyParser.parseStroke("cmd+shift+[")?.keyCode, 33, "cmd+shift+[ key code")
equal(KeyParser.parseStroke("cmd+space")?.display, "⌘␣", "space display")
equal(KeyParser.parseStroke("return")?.display, "↩", "return display")
check(KeyParser.parseStroke("hyper+a") == nil, "unknown modifier rejected")
check(KeyParser.parseStroke("cmd+nope") == nil, "unknown key rejected")

do {
    let strokes = KeyParser.parseSequence("<leader>n", leader: leader)
    equal(strokes?.count, 2, "<leader>n expands to two strokes")
    equal(strokes?[0].display, "⌃X", "leader first")
    equal(strokes?[1].keyName, "n", "leader payload")
    let strokes2 = KeyParser.parseSequence("leader+return", leader: leader)
    equal(strokes2?.count, 2, "leader+return expands")
    equal(strokes2?[1].keyCode, 36, "leader+return key")
    let spaced = KeyParser.parseSequence("<leader> left", leader: leader)
    equal(spaced?.count, 2, "<leader> left expands")
    equal(spaced?[1].keyCode, 123, "left key")
}

// MARK: - Action parsing

do {
    equal(Action.parse("hex:dictation toggle", leader: leader), .hex(args: ["dictation", "toggle"]), "hex action")
    equal(Action.parse("hex:dictation start", leader: leader), .hex(args: ["dictation", "start"]), "hex start")
    equal(Action.parse("click:left", leader: leader), .clickLeft, "click left")
    equal(Action.parse("click:right", leader: leader), .clickRight, "click right")
    equal(Action.parse("click:middle", leader: leader), .clickMiddle, "click middle")
    equal(Action.parse("none", leader: leader), Action.none, "none action")
    check(Action.parse("key:notakey", leader: leader) == nil, "invalid key token rejected")
    if case .key(let stroke) = Action.parse("cmd+return", leader: leader) {
        equal(stroke.keyCode, 36, "cmd+return")
    } else {
        check(false, "cmd+return should be a key")
    }
    if case .sequence(let strokes) = Action.parse("<leader>n", leader: leader) {
        equal(strokes.count, 2, "leader action becomes a sequence")
    } else {
        check(false, "<leader>n should be a sequence")
    }
    equal(Action.parse("window:next", leader: leader), .windowNext, "window next action")
    equal(Action.parse("window:prev", leader: leader), .windowPrevious, "window prev action")
    equal(Action.parse("app:next", leader: leader), .appNext, "app next action")
    equal(Action.parse("app:previous", leader: leader), .appPrevious, "app previous action")
    check(Action.parse("window:sideways", leader: leader) == nil, "invalid window action rejected")
    check(Action.parse("app:sideways", leader: leader) == nil, "invalid app action rejected")
    equal(Action.windowNext.autoLabel, "Next window", "window next label")
    equal(Action.appPrevious.autoLabel, "Previous app", "app previous label")
}

// MARK: - Default config

let defaults = ResolvedConfig.defaults()
equal(defaults.warnings.count, 0, "defaults have no warnings")
check(defaults.enabled, "defaults enabled")
equal(defaults.leader.display, "⌃X", "defaults leader")

equal(defaults.binding(.base, .x).press, .hex(args: ["dictation", "toggle"]), "base X dictates")
equal(defaults.binding(.base, .a).press, .clickLeft, "base A left clicks")
equal(defaults.binding(.base, .b).press, .clickRight, "base B right clicks")
equal(defaults.binding(.base, .dpadUp).press, .key(KeyParser.parseStroke("up")!), "base dpad up is arrow")
check(defaults.binding(.base, .dpadUp).repeatOnHold, "base dpad repeats")
equal(defaults.binding(.hex, .a).press, .hex(args: ["dictation", "start"]), "hex A starts dictation")
equal(defaults.binding(.hex, .a).release, .hex(args: ["dictation", "stop"]), "hex A release stops dictation")
if case .sequence(let strokes) = defaults.binding(.opencode, .a).press {
    equal(strokes.count, 2, "opencode A new session is leader sequence")
    equal(strokes[0].keyCode, 7, "opencode leader is ctrl+x")
    equal(strokes[1].keyCode, 45, "opencode new session payload n")
} else {
    check(false, "opencode A new session should be <leader>n")
}
if case .sequence(let strokes) = defaults.binding(.opencode, .x).press {
    equal(strokes[1].keyCode, 11, "opencode sidebar payload b")
} else {
    check(false, "opencode X sidebar should be leader sequence")
}
equal(defaults.binding(.opencode, .y).press, .key(KeyParser.parseStroke("ctrl+p")!), "opencode Y command palette")
equal(defaults.binding(.opencode, .b).press, .key(KeyParser.parseStroke("escape")!), "opencode B interrupt")
if case .sequence(let strokes) = defaults.binding(.opencode, .menu).press {
    equal(strokes[1].keyCode, 37, "opencode menu list sessions payload l")
} else {
    check(false, "opencode menu should be leader sequence")
}
if case .sequence(let strokes) = defaults.binding(.opencode, .view).press {
    equal(strokes[1].keyCode, 3, "opencode view find payload f")
} else {
    check(false, "opencode view should be leader sequence")
}
equal(defaults.binding(.opencode, .dpadLeft).press, .key(KeyParser.parseStroke("alt+up")!), "opencode dpad left previous tab")
equal(defaults.binding(.opencode, .dpadRight).press, .key(KeyParser.parseStroke("alt+down")!), "opencode dpad right next tab")
equal(defaults.binding(.opencode, .l3).press, .windowPrevious, "opencode L3 previous window")
equal(defaults.binding(.opencode, .r3).press, .agentNext, "opencode R3 jumps to the waiting agent")
equal(defaults.binding(.system, .menu).press, .key(KeyParser.parseStroke("cmd+space")!), "system menu spotlight")
equal(defaults.binding(.system, .a).press, .appNext, "system A next app")
equal(defaults.binding(.system, .y).press, .appPrevious, "system Y previous app")
equal(defaults.binding(.system, .dpadLeft).press, .windowPrevious, "system dpad left previous window")
equal(defaults.binding(.system, .dpadRight).press, .windowNext, "system dpad right next window")
equal(defaults.binding(.system, .l3).press, .windowPrevious, "system L3 previous window")
equal(defaults.binding(.system, .r3).press, .windowNext, "system R3 next window")
equal(defaults.binding(.system, .b).press, .key(KeyParser.parseStroke("cmd+w")!), "system B close tab")
equal(defaults.binding(.system, .x).press, .key(KeyParser.parseStroke("cmd+t")!), "system X new tab")
equal(defaults.binding(.system, .dpadUp).press, .key(KeyParser.parseStroke("ctrl+up")!), "system dpad up mission control")
equal(defaults.binding(.system, .dpadDown).press, .key(KeyParser.parseStroke("ctrl+down")!), "system dpad down app expose")
equal(defaults.binding(.edit, .a).press, .key(KeyParser.parseStroke("cmd+c")!), "edit A copy")
equal(defaults.binding(.edit, .l3).press, .key(KeyParser.parseStroke("home")!), "edit L3 line start")
equal(defaults.binding(.edit, .r3).press, .key(KeyParser.parseStroke("end")!), "edit R3 line end")
equal(defaults.binding(.edit, .dpadLeft).press, .key(KeyParser.parseStroke("alt+left")!), "edit dpad left word left")
equal(defaults.binding(.edit, .dpadRight).press, .key(KeyParser.parseStroke("alt+right")!), "edit dpad right word right")
check(defaults.binding(.edit, .dpadDown).repeatOnHold, "edit dpad down repeats backspace")
equal(defaults.binding(.base, .l3).press, .hex(args: ["dictation", "start"]), "base L3 starts dictation")
equal(defaults.binding(.base, .l3).release, .hex(args: ["dictation", "stop"]), "base L3 release stops dictation")
equal(defaults.binding(.hex, .l3).press, .hex(args: ["dictation", "start"]), "hex L3 starts dictation")
equal(defaults.binding(.hex, .l3).release, .hex(args: ["dictation", "stop"]), "hex L3 release stops dictation")
equal(defaults.binding(.hex, .r3).press, .key(KeyParser.parseStroke("ctrl+c")!), "hex R3 sends Control-C")
equal(defaults.binding(.base, .share).press, .hex(args: ["dictation", "toggle"]), "share dictates")

// Every layer has a share binding and modifier buttons are never bound.
for layer in Layer.allCases {
    equal(defaults.binding(layer, .share).press, .hex(args: ["dictation", "toggle"]), "share in \(layer)")
    for modifier in PadButton.modifiers {
        check(defaults.binding(layer, modifier).press == .none, "\(modifier) not bound in \(layer)")
    }
}

// MARK: - Config JSON

do {
    let json = """
    {
      "pointer": { "speed": 2000 },
      "opencodeLeader": "ctrl+space",
      "layers": {
        "base": {
          "x": "click:middle",
          "a": { "press": "hex:dictation cancel", "label": "Cancel" }
        },
        "opencode": { "a": "<leader>l" },
        "bogusLayer": { "a": "click:left" }
      }
    }
    """
    let parsed = ResolvedConfig.parse(jsonData: Data(json.utf8))
    check(parsed.config != nil, "partial config parses")
    if let cfg = parsed.config {
        equal(cfg.pointer.speed, 2000, "speed override")
        equal(cfg.pointer.deadzone, PointerConfig().deadzone, "deadzone keeps default")
        equal(cfg.leader.display, "⌃␣", "leader override")
        equal(cfg.binding(.base, .x).press, .clickMiddle, "base X override")
        equal(cfg.binding(.base, .a).press, .hex(args: ["dictation", "cancel"]), "detail press")
        equal(cfg.binding(.base, .a).label, "Cancel", "detail label")
        equal(cfg.binding(.base, .b).press, .clickRight, "untouched binding keeps default")
        equal(cfg.binding(.opencode, .a).press, .sequence([KeyParser.parseStroke("ctrl+space")!, KeyParser.parseStroke("l")!]), "leader applied to payload")
        check(parsed.warnings.contains(where: { $0.contains("bogusLayer") }), "unknown layer warns")
        equal(parsed.warnings.filter { !$0.contains("bogusLayer") }.count, 0, "only the unknown layer warns")
    }
}

do {
    let json = """
    { "layers": { "base": { "x": "key:notakey", "dpadUp": { "press": "key:up", "repeat": true } } } }
    """
    let parsed = ResolvedConfig.parse(jsonData: Data(json.utf8))
    check(parsed.config != nil, "config with bad binding still loads")
    check(parsed.warnings.contains(where: { $0.contains("base.x") }), "bad binding warns")
    equal(parsed.config?.binding(.base, .x).press, .hex(args: ["dictation", "toggle"]), "bad binding falls back to default")
    check(parsed.config?.binding(.base, .dpadUp).repeatOnHold == true, "repeat flag parses")
}

do {
    let parsed = ResolvedConfig.parse(jsonData: Data("{ not json".utf8))
    check(parsed.config == nil, "broken JSON yields nil")
    check(!parsed.warnings.isEmpty, "broken JSON warns")
}

do {
    let json = """
    { "layers": { "base": { "lb": "click:left", "nope": "click:left" } } }
    """
    let parsed = ResolvedConfig.parse(jsonData: Data(json.utf8))
    check(parsed.warnings.contains(where: { $0.contains("switches layers") }), "modifier binding rejected")
    check(parsed.warnings.contains(where: { $0.contains("nope") }), "unknown button warns")
}

do {
    // Default file round-trips exactly.
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try! encoder.encode(ResolvedConfig.defaultConfigFile())
    let parsed = ResolvedConfig.parse(jsonData: data)
    check(parsed.config != nil, "default file parses")
    equal(parsed.warnings.count, 0, "default file has no warnings")
    if let cfg = parsed.config {
        equal(cfg.pointer, defaults.pointer, "default pointer round-trips")
        for layer in Layer.allCases {
            for button in PadButton.allCases {
                equal(cfg.binding(layer, button), defaults.binding(layer, button), "binding \(layer).\(button) round-trips")
            }
        }
    }
    check(parsed.config == defaults.withWarningsCleared(), "full default round-trip equality")
}

do {
    // Disk load writes default on first run, then reads it back.
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("toolpad-tests-\(UUID().uuidString)")
    let url = dir.appendingPathComponent("config.json")
    defer { try? FileManager.default.removeItem(at: dir) }
    let first = ResolvedConfig.loadOrCreate(at: url)
    check(FileManager.default.fileExists(atPath: url.path), "default config written")
    equal(first.warnings.count, 0, "first load clean")
    let second = ResolvedConfig.loadOrCreate(at: url)
    equal(second.binding(.hex, .a).press, defaults.binding(.hex, .a).press, "second load matches")
}

// MARK: - Engine: clicks and layers

func press(_ state: inout PadState, _ button: PadButton) { state.pressed.insert(button) }
func release(_ state: inout PadState, _ button: PadButton) { state.pressed.remove(button) }

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    var out = engine.tick(state: state, at: 0)
    equal(out.layer, .base, "starts on base")
    check(!out.layerChanged, "no initial layer change")

    press(&state, .a)
    out = engine.tick(state: state, at: 1.0 / 60.0)
    equal(out.actions.count, 1, "A press emits one action")
    equal(out.actions.first?.action, .clickLeft, "A left click press")
    equal(out.actions.first?.phase, .press, "A press phase")

    // Repeating the same state emits nothing.
    out = engine.tick(state: state, at: 2.0 / 60.0)
    equal(out.actions.count, 0, "held A does not repeat")

    release(&state, .a)
    out = engine.tick(state: state, at: 3.0 / 60.0)
    equal(out.actions.count, 1, "A release emits one action")
    equal(out.actions.first?.action, .clickLeft, "A left click release")
    equal(out.actions.first?.phase, .release, "A release phase")
}

do {
    // Holding LB and tapping A uses the Hex binding; releasing A stops dictation.
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)

    press(&state, .lb)
    var out = engine.tick(state: state, at: 0.02)
    equal(out.layer, .hex, "LB enters hex layer")
    check(out.layerChanged, "layer change reported")
    check(out.actions.isEmpty, "layer key emits no action")

    out = engine.tick(state: state, at: 0.03)
    check(!out.layerChanged, "no repeated layer change")

    press(&state, .a)
    out = engine.tick(state: state, at: 0.04)
    equal(out.actions.first?.action, .hex(args: ["dictation", "start"]), "LB+A starts dictation")
    equal(out.actions.first?.phase, .press, "start is a press")

    release(&state, .a)
    out = engine.tick(state: state, at: 0.05)
    equal(out.actions.first?.action, .hex(args: ["dictation", "stop"]), "releasing A stops dictation")
    equal(out.actions.first?.phase, .release, "stop is a release")

    release(&state, .lb)
    out = engine.tick(state: state, at: 0.06)
    equal(out.layer, .base, "LB release returns to base")
}

do {
    // Releasing the layer key before A still emits A's release action once.
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .lb)
    press(&state, .a)
    var out = engine.tick(state: state, at: 0.02)
    equal(out.actions.first?.action, .hex(args: ["dictation", "start"]), "start dictation")

    release(&state, .lb)
    out = engine.tick(state: state, at: 0.03)
    equal(out.layer, .base, "back on base while A held")
    equal(out.actions.count, 0, "releasing LB emits nothing")

    release(&state, .a)
    out = engine.tick(state: state, at: 0.04)
    equal(out.actions.count, 1, "held A still releases its hex binding")
    equal(out.actions.first?.action, .hex(args: ["dictation", "stop"]), "dictation stopped after LB released")
    equal(out.actions.first?.layer, .hex, "release carries original layer")
}

do {
    // Base A held, then LB pressed, then A released: release belongs to the base click.
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .a)
    _ = engine.tick(state: state, at: 0.01)
    press(&state, .lb)
    _ = engine.tick(state: state, at: 0.02)
    release(&state, .a)
    let out = engine.tick(state: state, at: 0.03)
    equal(out.actions.count, 1, "one release")
    equal(out.actions.first?.action, .clickLeft, "base click released")
    equal(out.actions.first?.phase, .release, "release phase")
    equal(out.actions.first?.layer, .base, "release keeps base layer")
}

do {
    // Layer priority and other layers.
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .rb)
    var out = engine.tick(state: state, at: 0.01)
    equal(out.layer, .opencode, "RB enters OpenCode")
    press(&state, .a)
    out = engine.tick(state: state, at: 0.02)
    equal(out.actions.first?.action, .sequence([leader, KeyParser.parseStroke("n")!]), "RB+A new session")
    release(&state, .a)
    _ = engine.tick(state: state, at: 0.025)
    press(&state, .dpadRight)
    out = engine.tick(state: state, at: 0.028)
    equal(out.actions.first?.action, .key(KeyParser.parseStroke("alt+down")!), "RB+dpadRight next tab")
    release(&state, .dpadRight)
    press(&state, .r3)
    out = engine.tick(state: state, at: 0.029)
    equal(out.actions.first?.action, .agentNext, "RB+R3 jumps to the waiting agent")
    release(&state, .r3)
    _ = engine.tick(state: state, at: 0.03)
    release(&state, .rb)
    press(&state, .lt)
    out = engine.tick(state: state, at: 0.04)
    equal(out.layer, .system, "LT enters system")
    release(&state, .lt)
    press(&state, .rt)
    out = engine.tick(state: state, at: 0.05)
    equal(out.layer, .edit, "RT enters edit")
    press(&state, .a)
    out = engine.tick(state: state, at: 0.06)
    equal(out.actions.last?.action, .key(KeyParser.parseStroke("cmd+c")!), "RT+A copies")
    press(&state, .lb)
    out = engine.tick(state: state, at: 0.07)
    equal(out.layer, .hex, "LB outranks RT")
}

// MARK: - Engine: repeat, reset, disable

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .dpadUp)
    var out = engine.tick(state: state, at: 0.10)
    equal(out.actions.count, 1, "dpad up initial press")
    equal(out.actions.first?.action, .key(KeyParser.parseStroke("up")!), "dpad up sends up arrow")
    out = engine.tick(state: state, at: 0.40)
    equal(out.actions.count, 0, "no repeat before delay")
    out = engine.tick(state: state, at: 0.46)
    equal(out.actions.count, 1, "repeat after delay")
    equal(out.actions.first?.action, .key(KeyParser.parseStroke("up")!), "repeat sends up arrow")
    out = engine.tick(state: state, at: 0.50)
    equal(out.actions.count, 0, "no repeat inside interval")
    out = engine.tick(state: state, at: 0.54)
    equal(out.actions.count, 1, "second repeat")
    release(&state, .dpadUp)
    out = engine.tick(state: state, at: 0.60)
    equal(out.actions.count, 0, "release of repeat binding emits no action")
    out = engine.tick(state: state, at: 0.80)
    equal(out.actions.count, 0, "repeat stops after release")
}

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .a)
    _ = engine.tick(state: state, at: 0.01)
    let released = engine.reset()
    equal(released.count, 1, "reset releases held click")
    equal(released.first?.action, .clickLeft, "reset click action")
    equal(released.first?.phase, .release, "reset release phase")
    equal(engine.layer, .base, "reset returns to base")
    var out = engine.tick(state: state, at: 0.02)
    equal(out.actions.count, 0, "after reset, still-held A does not fire")
    release(&state, .a)
    _ = engine.tick(state: state, at: 0.03)
    press(&state, .a)
    out = engine.tick(state: state, at: 0.04)
    equal(out.actions.count, 1, "fresh press fires after reset")
}

do {
    var config = defaults
    config.enabled = false
    var engine = Engine(config: config)
    var state = PadState()
    state.leftX = 1
    press(&state, .a)
    var out = engine.tick(state: state, at: 0)
    equal(out.actions.count, 0, "disabled emits no actions")
    equal(out.pointerDX, 0, "disabled does not move pointer")

    // Re-enable while A is still held: no spurious press.
    engine.config.enabled = true
    out = engine.tick(state: state, at: 0.02)
    equal(out.actions.count, 0, "enabling while held does not fire")

    // Disabling while A is held releases the mouse button.
    release(&state, .a)
    _ = engine.tick(state: state, at: 0.025)
    press(&state, .lb)
    _ = engine.tick(state: state, at: 0.03)
    press(&state, .a)
    out = engine.tick(state: state, at: 0.04)
    equal(out.actions.first?.action, .hex(args: ["dictation", "start"]), "dictation starts before disable")
    engine.config.enabled = false
    out = engine.tick(state: state, at: 0.05)
    equal(out.actions.first?.action, .hex(args: ["dictation", "stop"]), "disabling releases push-to-talk")
    equal(out.layer, .base, "disabled layer is base")
}

// MARK: - Engine: pointer and scroll

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)

    state.leftX = 1
    var sumX = 0.0, sumY = 0.0
    for i in 1...60 {
        let out = engine.tick(state: state, at: Double(i) / 60.0)
        sumX += out.pointerDX
        sumY += out.pointerDY
    }
    check(abs(sumX - defaults.pointer.speed) < 1.0, "full right stick moves speed per second (got \(sumX))")
    check(abs(sumY) < 0.001, "no vertical drift")

    state.leftX = 0
    state.leftY = 1
    sumY = 0
    for i in 61...120 {
        let out = engine.tick(state: state, at: Double(i) / 60.0)
        sumY += out.pointerDY
    }
    check(abs(sumY + defaults.pointer.speed) < 1.0, "stick up moves pointer up (got \(sumY))")

    // Inside deadzone: nothing.
    state.leftX = 0
    state.leftY = 0.1
    let idleOut = engine.tick(state: state, at: 121.0 / 60.0)
    equal(idleOut.pointerDX, 0, "deadzone x")
    equal(idleOut.pointerDY, 0, "deadzone y")

    // Half deflection is slower than full deflection.
    state.leftY = 0
    state.leftX = 0.5
    let halfOut = engine.tick(state: state, at: 122.0 / 60.0)
    check(halfOut.pointerDX > 0 && halfOut.pointerDX < defaults.pointer.speed / 60.0, "curve slows half tilt")

    // Non-base layers suppress pointer and scroll.
    state.leftX = 1
    state.rightY = 1
    press(&state, .lb)
    let layerOut = engine.tick(state: state, at: 123.0 / 60.0)
    equal(layerOut.pointerDX, 0, "no pointer on hex layer")
    equal(layerOut.scrollDY, 0, "no scroll on hex layer")
}

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    state.rightY = 1
    var sumY = 0
    for i in 1...60 {
        sumY += engine.tick(state: state, at: Double(i) / 60.0).scrollDY
    }
    check(abs(Double(sumY) - defaults.pointer.scrollSpeed) < 20.0, "full right stick scrolls up at scrollSpeed (got \(sumY))")

    state.rightY = 0
    state.rightX = 1
    var sumX = 0
    for i in 61...120 {
        sumX += engine.tick(state: state, at: Double(i) / 60.0).scrollDX
    }
    check(abs(Double(sumX) - defaults.pointer.scrollSpeed) < 20.0, "full right scroll scrolls right (got \(sumX))")

    state.rightX = 0.1
    let dead = engine.tick(state: state, at: 121.0 / 60.0)
    equal(dead.scrollDX, 0, "scroll deadzone")
}

// MARK: - PlayStation names

equal(PadButton.a.glyph(for: .playstation), "✕", "Cross sits where A does")
equal(PadButton.x.glyph(for: .playstation), "□", "Square sits where X does")
equal(Layer.opencode.holdGlyph(for: .playstation), "R1", "RB is R1")
equal(Layer.opencode.holdGlyph(for: .xbox), "RB", "Xbox keeps RB")
equal(PadButton.l3.glyph(for: .playstation), "L3", "shared names stay the same")
equal(Set(PadButton.allCases.map { $0.glyph(for: .playstation) }).count, PadButton.allCases.count, "PlayStation names are unique")

// MARK: - App profiles

do {
    let chrome = "com.google.Chrome"
    equal(defaults.binding(.opencode, .b, app: chrome).press, .key(KeyParser.parseStroke("cmd+[")!), "RB+B goes back in Chrome")
    equal(defaults.binding(.opencode, .b, app: "com.googlecode.iterm2").press, .key(KeyParser.parseStroke("escape")!), "terminal keeps OpenCode")
    equal(defaults.binding(.opencode, .share, app: chrome).press, .hex(args: ["dictation", "toggle"]), "unlisted buttons fall through")
    equal(defaults.binding(.edit, .a, app: chrome), defaults.binding(.edit, .a), "other layers never change")
    for profile in defaults.profiles {
        equal(profile.bindings.count, 12, "\(profile.id) binds every main button")
        equal(profile.bindings[.r3]?.press, .agentNext, "\(profile.id) keeps the jump button")
    }

    var engine = Engine(config: defaults)
    engine.frontApp = chrome
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .rb)
    press(&state, .a)
    let out = engine.tick(state: state, at: 0.02)
    equal(out.actions.first?.action, .key(KeyParser.parseStroke("cmd+l")!), "engine uses the app in front")

    let json = """
    { "guide": { "enabled": false }, "alerts": { "finished": false },
      "apps": { "browser": { "buttons": { "a": "cmd+t", "lb": "cmd+a" } },
                "notes": { "bundleIDs": ["com.apple.Notes"], "buttons": { "a": "cmd+n" } },
                "broken": { "buttons": { "a": "cmd+n" } } } }
    """
    let parsed = ResolvedConfig.parse(jsonData: Data(json.utf8))
    equal(parsed.config?.binding(.opencode, .a, app: chrome).press, .key(KeyParser.parseStroke("cmd+t")!), "one browser button changes")
    equal(parsed.config?.binding(.opencode, .x, app: chrome).press, .key(KeyParser.parseStroke("cmd+r")!), "the rest of the browser stays")
    equal(parsed.config?.binding(.opencode, .a, app: "com.apple.Notes").press, .key(KeyParser.parseStroke("cmd+n")!), "new app profile")
    equal(parsed.config?.guide.enabled, false, "guide can be turned off")
    equal(parsed.config?.alerts.needsAnswer, true, "alerts left out stay on")
    equal(parsed.config?.alerts.finished, false, "finished buzz can be turned off")
    equal(parsed.config?.alerts.allows(.finished), false, "a finished agent stays quiet")
    equal(parsed.config?.alerts.allows(.failed), true, "an error still buzzes")
    equal(parsed.warnings.count, 2, "layer button and missing bundleIDs warn")
}

// MARK: - Which alert to announce

do {
    func alert(_ kind: AgentAlert.Kind, _ id: String) -> AgentAlert { AgentAlert(kind: kind, sessionID: id, title: id) }
    let all = AlertConfig()

    var gate = AlertGate()
    equal(gate.offer([alert(.attention, "q")], settings: all, at: 0)?.sessionID, "q", "a question is announced at once")
    equal(gate.offer([alert(.finished, "a")], settings: all, at: 1), nil, "a result waits for the question")
    equal(gate.offer([alert(.failed, "b")], settings: all, at: 2), nil, "so does an error")
    equal(gate.offer([alert(.finished, "c")], settings: all, at: 3), nil, "and a later result")
    equal(gate.due(at: 4), nil, "nothing during the question's time")
    equal(gate.due(at: 5)?.sessionID, "b", "then the most urgent one is said")
    equal(gate.due(at: 6), nil, "once")

    gate = AlertGate()
    _ = gate.offer([alert(.attention, "q")], settings: all, at: 0)
    _ = gate.offer([alert(.finished, "x")], settings: all, at: 1)
    equal(gate.offer([alert(.attention, "x")], settings: all, at: 2)?.kind, .attention, "the same session then asks a question")
    equal(gate.due(at: 20), nil, "so its old result is never announced")

    gate = AlertGate()
    _ = gate.offer([alert(.attention, "q")], settings: all, at: 0)
    _ = gate.offer([alert(.finished, "x")], settings: all, at: 1)
    gate.opened("x")
    equal(gate.due(at: 20), nil, "opening a session answers its held alert")

    var quiet = AlertConfig()
    quiet.finished = false
    gate = AlertGate()
    equal(gate.offer([alert(.finished, "a")], settings: quiet, at: 0), nil, "finished can be off")
    equal(gate.offer([alert(.failed, "a")], settings: quiet, at: 0)?.kind, .failed, "while errors stay on")
    let noErrors = ResolvedConfig.parse(jsonData: Data(#"{"alerts":{"failed":false}}"#.utf8)).config!.alerts
    equal(gate.offer([alert(.failed, "a")], settings: noErrors, at: 0), nil, "errors can be off")
}

// MARK: - Text from other programs

do {
    equal("Fix login — ünï 👩‍💻".plainText(), "Fix login — ünï 👩‍💻", "ordinary titles are untouched")
    equal("a\nb\u{1B}[31m\u{202E}c\u{2028}d".plainText(), "a b [31mc d", "line breaks, terminal codes and direction marks go")
    equal(String(repeating: "x", count: 500).plainText().count, 200, "long titles are cut")
    check(("a" + String(repeating: "\u{0301}", count: 5000)).plainText().unicodeScalars.count <= 800, "stacked marks are cut too")
}

// MARK: - Hex 4

do {
    for layer in Layer.allCases {
        for button in PadButton.allCases {
            let binding = defaults.binding(layer, button)
            for action in [binding.press, binding.release] {
                if case .hex(let args) = action { check(BloodHexRequest(args: args) != nil, "Hex 4 can do \(args)") }
            }
        }
    }
    equal(BloodHexRequest(args: ["dictation", "start"]), .command("start"), "Hex 4 dictation")
    equal(BloodHexRequest(args: ["screenshot", "--pick"]), .command("capture area"), "Hex 4 area screenshot")
    check(BloodHexRequest(args: ["dictation", "start\nquit"]) == nil, "nothing extra slips into a command")
    check(BloodHexRequest(args: []) == nil, "an empty command is refused")
    check(BloodHexRequest.parse(reply: "ok\nok starting\n")! == (true, "ok starting"), "Hex 4 reply")
    check(BloodHexRequest.parse(reply: "err\nerr busy\n")! == (false, "busy"), "Hex 4 refusal")
    check(BloodHexRequest.parse(reply: "") == nil && BloodHexRequest.parse(reply: "okay") == nil, "not a Hex 4 reply")
    equal(BloodHexRequest.pasteLastStroke.display, "⌥⇧V", "Hex 4 paste last shortcut")
    for args in [["dictation", "stop"], ["dictation", "cancel"], ["meetings", "stop"], ["window", "hide"]] {
        equal(BloodHexRequest(args: args)?.opensHex, false, "\(args) never opens a closed Hex")
    }
    equal(BloodHexRequest(args: ["dictation", "start"])?.opensHex, true, "starting opens a closed Hex")
}

// MARK: - Without Hex

do {
    equal(defaults.adapted(hexAvailable: true), defaults, "with Hex nothing changes")
    let bare = defaults.adapted(hexAvailable: false)
    var hexBindings = 0
    for layer in Layer.allCases {
        for button in PadButton.allCases {
            let old = defaults.binding(layer, button), new = bare.binding(layer, button)
            if old.press.usesHex || old.release.usesHex {
                hexBindings += 1
                if layer == .base && button == .x { continue }
                check(!new.hasAction && new.release == .none, "\(layer) \(button) is off without Hex")
            } else {
                equal(new, old, "\(layer) \(button) is unchanged without Hex")
            }
        }
    }
    check(hexBindings > 10, "the defaults use Hex")
    equal(bare.binding(.base, .x).press, Action.parse("key:space", leader: KeyParser.defaultLeader)!, "X becomes Space")
    equal(bare.title(for: .hex, app: nil), "Hex is not installed", "the Hex layer says why it is empty")
    check(bare.hexMissing, "and the menu can say so")
    let rebound = ResolvedConfig.parse(jsonData: Data(#"{"layers":{"hex":{"a":"cmd+k"}}}"#.utf8)).config!.adapted(hexAvailable: false)
    equal(rebound.title(for: .hex, app: nil), "Hex", "unless you gave that layer buttons of your own")
    var none = defaults
    for layer in Layer.allCases {
        for button in PadButton.allCases where none.binding(layer, button).press.usesHex { none.bindings[layer]?[button] = Binding() }
    }
    check(!none.adapted(hexAvailable: false).hexMissing, "a config that never uses Hex does not miss it")
    let custom = ResolvedConfig.parse(jsonData: Data(#"{"layers":{"base":{"x":"cmd+k"}},"apps":{"notes":{"bundleIDs":["com.apple.Notes"],"buttons":{"a":"hex:paste-last"}}}}"#.utf8)).config!.adapted(hexAvailable: false)
    equal(custom.binding(.base, .x).press, .key(KeyParser.parseStroke("cmd+k")!), "your own X stays")
    check(!custom.binding(.opencode, .a, app: "com.apple.Notes").hasAction, "app buttons that use Hex are off too")
}

// MARK: - Agent alerts

func tab(_ id: String, active: Bool = false, busy: Bool = false, attention: Bool = false, unread: String? = nil) -> AgentTab {
    AgentTab(sessionID: id, title: id, active: active, busy: busy, attention: attention, unread: unread)
}
func feed(_ tabs: [AgentTab], pid: Int32 = 1) -> [AgentFeed] { [AgentFeed(pid: pid, bundleID: nil, tabs: tabs)] }

do {
    var tracker = AgentTracker()
    equal(tracker.update(feeds: feed([tab("a", attention: true)]), at: 0), [], "starting up never buzzes")
    equal(tracker.waiting.map(\.sessionID), ["a"], "but the agent is listed")
    equal(tracker.update(feeds: feed([tab("a", busy: true)]), at: 1), [], "answering is quiet")
    equal(tracker.update(feeds: feed([tab("a", busy: true, attention: true)]), at: 2).map(\.kind), [.attention], "a new question buzzes")
    equal(tracker.update(feeds: feed([tab("a", busy: true, attention: true)]), at: 3), [], "only once")
}

do {
    var tracker = AgentTracker()
    _ = tracker.update(feeds: feed([tab("a", busy: true)]), at: 0)
    equal(tracker.update(feeds: feed([tab("a")]), at: 1), [], "waits for the agent to settle")
    equal(tracker.update(feeds: feed([tab("a", busy: true)]), at: 2), [], "a pause between steps is not finished")
    equal(tracker.update(feeds: feed([tab("a")]), at: 3), [], "settling again")
    equal(tracker.update(feeds: feed([tab("a", unread: "activity")]), at: 5.1).map(\.kind), [.finished], "finished buzzes")
    equal(tracker.update(feeds: feed([tab("a", unread: "activity")]), at: 8), [], "only once")
    _ = tracker.update(feeds: feed([tab("a", busy: true)]), at: 9)
    _ = tracker.update(feeds: feed([tab("a", unread: "error")]), at: 10)
    equal(tracker.update(feeds: feed([tab("a", unread: "error")]), at: 12.5).map(\.kind), [.failed], "errors have their own buzz")
    _ = tracker.update(feeds: feed([tab("a", busy: true)]), at: 13)
    _ = tracker.update(feeds: feed([tab("a")]), at: 14)
    _ = tracker.update(feeds: feed([tab("a", busy: true)]), at: 17)
    var stopped = tab("a")
    stopped.outcome = "interrupted"
    _ = tracker.update(feeds: feed([stopped]), at: 18)
    equal(tracker.update(feeds: feed([stopped]), at: 20.5), [], "stopping an agent yourself is quiet")
    equal(tracker.update(feeds: [], at: 21), [], "closing a tab is quiet")
    equal(tracker.waiting, [], "and clears the list")
}

do {
    var tracker = AgentTracker()
    var failed = tab("a", active: true)
    failed.outcome = "failed"
    _ = tracker.update(feeds: feed([tab("a", active: true, busy: true)]), at: 0)
    _ = tracker.update(feeds: feed([failed]), at: 1)
    equal(tracker.update(feeds: feed([failed]), at: 3.5).map(\.kind), [.failed], "a failure on the open tab is not called finished")

    _ = tracker.update(feeds: feed([tab("b", attention: true)]), at: 4)
    _ = tracker.update(feeds: [], at: 4.3)
    equal(tracker.update(feeds: feed([tab("b", attention: true)]), at: 4.6), [], "a gap in reporting does not buzz twice")
    _ = tracker.update(feeds: feed([tab("b", busy: true)]), at: 5)
    _ = tracker.update(feeds: feed([tab("b")]), at: 6)
    _ = tracker.update(feeds: [], at: 6.3)
    equal(tracker.update(feeds: feed([tab("b")]), at: 8.5).map(\.kind), [.finished], "a gap does not lose a finish")
    _ = tracker.update(feeds: [], at: 20)
    equal(tracker.update(feeds: feed([tab("b", attention: true)]), at: 21).map(\.kind), [.attention], "a tab gone for good starts fresh")
}

do {
    var engine = Engine(config: defaults)
    var state = PadState()
    _ = engine.tick(state: state, at: 0)
    press(&state, .dpadDown)
    _ = engine.tick(state: state, at: 0.01)
    engine.frontApp = "com.apple.Notes"
    equal(engine.tick(state: state, at: 1).actions.count, 0, "a held key stops repeating when the app changes")
}

do {
    var tracker = AgentTracker()
    check(tracker.nextTarget(at: 0) == nil, "nothing to jump to")
    _ = tracker.update(feeds: feed([tab("a", unread: "activity")]), at: 0)
    _ = tracker.update(feeds: feed([tab("a", unread: "activity"), tab("b", attention: true), tab("c", active: true)]), at: 1)
    equal(tracker.waiting.map(\.sessionID), ["b", "a"], "blocked agents come first")
    equal(tracker.nextTarget(at: 2)?.sessionID, "b", "first press")
    equal(tracker.nextTarget(at: 3)?.sessionID, "a", "second press moves on")
    equal(tracker.nextTarget(at: 4)?.sessionID, "b", "then wraps")
    equal(tracker.nextTarget(at: 30)?.sessionID, "b", "a later press starts over")

    // Opening a finished agent clears it; the next press must carry on, not start over.
    var walk = AgentTracker()
    let blocked = tab("q", attention: true)
    _ = walk.update(feeds: feed([blocked, tab("x", unread: "activity"), tab("y", unread: "activity")]), at: 0)
    equal(walk.nextTarget(at: 1)?.sessionID, "q", "walk starts with the question")
    equal(walk.nextTarget(at: 2)?.sessionID, "x", "then the first finished agent")
    _ = walk.update(feeds: feed([blocked, tab("x", active: true), tab("y", unread: "activity")]), at: 2.3)
    equal(walk.nextTarget(at: 3)?.sessionID, "y", "then the second, not the question again")
    _ = walk.update(feeds: feed([blocked, tab("x"), tab("y", active: true)]), at: 3.3)
    equal(walk.nextTarget(at: 4)?.sessionID, "q", "and back to what still needs an answer")

    let two = feed([tab("a", busy: true)]) + feed([tab("a", attention: true)], pid: 2)
    let merged = AgentTracker.merge(two)
    equal(merged.count, 1, "the same session in two windows counts once")
    check(merged[0].busy && merged[0].attention, "and keeps the urgent state")
}

// MARK: - Result

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)

// MARK: - Helpers

extension ResolvedConfig {
    func withWarningsCleared() -> ResolvedConfig {
        var copy = self
        copy.warnings = []
        return copy
    }
}
