// Hex 4 checks against a stand-in socket, so a real Hex is never started, stopped or typed into.
import AppKit

// The client can hang up before the stand-in has answered.
signal(SIGPIPE, SIG_IGN)

var checks = 0, failures = 0
func check(_ condition: Bool, _ message: String, line: UInt = #line) {
    checks += 1
    if !condition { failures += 1; print("FAIL line \(line): \(message)") }
}

/// Answers each connection with the reply for its command and remembers what was asked.
final class StandIn {
    let path = NSTemporaryDirectory() + "tp-\(getpid())-\(UInt32.random(in: 0...9999)).sock"
    private let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    private let lock = NSLock()
    private var asked: [String] = []
    var heard: [String] { lock.withLock { asked } }

    private let gate = DispatchSemaphore(value: 0)
    func thaw() { gate.signal() }

    init(replies: [String: String], fallback: String = "err\nerr unknown command\n", stall: Bool = false) {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        precondition(bound == 0 && listen(descriptor, 8) == 0, "stand-in socket")
        Thread.detachNewThread { [self] in
            if stall { gate.wait() }
            while true {
                let client = accept(descriptor, nil, nil)
                if client < 0 { return }
                var buffer = [UInt8](repeating: 0, count: 1024)
                let count = read(client, &buffer, buffer.count)
                let line = String(decoding: buffer[0..<max(0, count)], as: UTF8.self)
                lock.withLock { asked.append(line) }
                let reply = Array((replies[line.trimmingCharacters(in: .newlines)] ?? fallback).utf8)
                // In two halves, because a reply can arrive in pieces.
                _ = write(client, reply, reply.count / 2)
                usleep(20_000)
                _ = Array(reply[(reply.count / 2)...]).withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
                close(client)
            }
        }
    }

    func stop() { thaw(); close(descriptor); unlink(path) }
}

var pressed: [String] = []

func finish(_ runner: HexRunner, _ args: [String]) -> (Int32, String?) {
    var result: (Int32, String?)?
    runner.run(args: args, pressKeys: { pressed.append($0.display) }) { result = ($0, $1) }
    let deadline = Date().addingTimeInterval(8)
    while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    return result ?? (-99, "timed out")
}

/// A runner that can reach only the stand-in.
func makeRunner(_ path: String) -> HexRunner {
    let runner = HexRunner()
    runner.bloodHex.socketPath = path
    runner.findCLI = { nil }
    runner.findApp = { nil }
    runner.openApp = { _ in }
    return runner
}

do {
    let hex = StandIn(replies: [
        "framed start": "ok\nok starting\n", "framed stop": "ok\nok stopping\n", "framed cancel": "err\nerr not recording\n",
        "framed state": "ok\nmode=hidden\n", "framed get paste_last_hotkey": "ok\ncustom:tap:opt+shift+V\n",
    ])
    let runner = makeRunner(hex.path)
    check(finish(runner, ["dictation", "start"]) == (0, nil), "start is accepted")
    check(finish(runner, ["dictation", "stop"]) == (0, nil), "stop is accepted")
    check(hex.heard == ["framed start\n", "framed stop\n"], "commands arrive in order: \(hex.heard)")
    check(finish(runner, ["dictation", "cancel"]) == (1, "not recording"), "Hex's reason is passed on")
    let unknown = finish(runner, ["model", "list"])
    check(unknown.0 == 2 && unknown.1?.contains("model list") == true, "a command Hex 4 lacks is named")
    check(!hex.heard.contains("framed model list\n"), "and never sent")
    check(finish(runner, ["paste-last"]) == (0, nil) && pressed == ["⌥⇧V"], "paste last presses Hex's shortcut: \(pressed)")
    hex.stop()
}

do {
    pressed = []
    let hex = StandIn(replies: ["framed get paste_last_hotkey": "ok\ncustom:opt+shift+V\n"])
    check(finish(makeRunner(hex.path), ["paste-last"]) == (0, nil) && pressed == ["⌥⇧V"], "the same shortcut without its mode works too")
    hex.stop()
}

// Any program can change Hex's settings, so Hex's answer never chooses the keys.
for setting in ["none", "custom:cmd+Q", "custom:tap:cmd+Q", "custom:ropt+shift+V"] {
    pressed = []
    let hex = StandIn(replies: ["framed get paste_last_hotkey": "ok\n\(setting)\n"])
    check(finish(makeRunner(hex.path), ["paste-last"]).0 == 1 && pressed.isEmpty, "\(setting) presses nothing")
    hex.stop()
}

// Which Hex gets the command.
do {
    let closed = NSTemporaryDirectory() + "tp-none.sock"
    let runner = makeRunner(closed)
    var opened = 0
    runner.openApp = { _ in opened += 1 }
    check(finish(runner, ["dictation", "start"]) == (-1, "Hex not found"), "no Hex at all")
    runner.findApp = { URL(fileURLWithPath: "/nonexistent.app") }
    check(finish(runner, ["dictation", "stop"]).0 == -1 && opened == 0, "stopping does not open a closed Hex")
    check(finish(runner, ["dictation", "start"]).0 == -1 && opened == 1, "starting opens it")
    runner.findCLI = { URL(fileURLWithPath: "/usr/bin/true") }
    check(finish(runner, ["dictation", "start"]) == (0, nil) && opened == 1, "Hex 3 runs when Hex 4 is closed")
    let hex = StandIn(replies: ["framed start": "ok\nok starting\n"])
    runner.bloodHex.socketPath = hex.path
    runner.findCLI = { URL(fileURLWithPath: "/usr/bin/false") }
    check(finish(runner, ["dictation", "start"]) == (0, nil), "a running Hex 4 comes first")
    hex.stop()
}

// Quitting while Hex is frozen: every command still reaches it, in order, so a held dictation ends.
do {
    let frozen = StandIn(replies: [:], fallback: "", stall: true)
    let runner = makeRunner(frozen.path)
    for command in ["cancel", "start", "stop"] { runner.run(args: ["dictation", command]) { _, _ in } }
    let began = Date()
    runner.waitForPending()
    check(Date().timeIntervalSince(began) < 1, "quitting does not wait for a frozen Hex")
    frozen.thaw()
    let deadline = Date().addingTimeInterval(3)
    while frozen.heard.count < 3 && Date() < deadline { usleep(10_000) }
    check(frozen.heard == ["framed cancel\n", "framed start\n", "framed stop\n"], "stop still arrives last: \(frozen.heard)")
    frozen.stop()
}

do {
    let frozen = StandIn(replies: [:], fallback: "", stall: true)
    let began = Date()
    check(BloodHexClient(socketPath: frozen.path).send("start", timeout: 0.5)?.ok == false, "no answer is a failure")
    check(Date().timeIntervalSince(began) < 1, "and the time limit holds")
    frozen.stop()
    check(BloodHexClient(socketPath: frozen.path).send("start") == nil, "a closed Hex reads as not running")
    check(BloodHexClient(socketPath: String(repeating: "x", count: 300)).send("start") == nil, "an overlong path is refused")
}

print("\(checks - failures)/\(checks) Hex checks passed")
exit(failures == 0 ? 0 : 1)
