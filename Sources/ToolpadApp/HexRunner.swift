import AppKit
import Security

/// Sends commands to Hex without blocking the input loop: over its socket for Hex 4 (Blood Hex), or by
/// running the `hex` command for Hex 3.
///
/// Commands start in order. A command that hangs holds the next one up for a moment only, so
/// "stop dictation" always gets through.
final class HexRunner {
    var bloodHex = BloodHexClient()
    /// Replaced in tests, so they never touch a real Hex.
    var findCLI: () -> URL? = { HexRunner.hexURL }
    var findApp: () -> URL? = { BloodHexClient.appURL }
    var openApp: (URL) -> Void = { app in
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: quietly)
    }

    private let queue = DispatchQueue(label: "ai.buildx.toolpad.hex", qos: .userInitiated)
    private var previous: DispatchGroup?
    private let quitLock = NSLock()
    private var quitting = false
    private static let patience: TimeInterval = 2
    private static let timeLimit: TimeInterval = 120
    private static let errorLimit = 4096

    /// Whatever Toolpad launches can act with its Accessibility permission, so only the signed Hex runs.
    private static let requirement = "identifier \"anomaly.hex\" and anchor apple generic and certificate leaf[subject.OU] = \"5NZ4Q7NXJ4\""
    private static let trustLock = NSLock()
    private static var trusted: [String: Bool] = [:]

    /// Looked up each time, so installing Hex later needs only a config reload.
    private static var hexURL: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent(".local/bin/hex"),
            URL(fileURLWithPath: "/opt/homebrew/bin/hex"),
            URL(fileURLWithPath: "/usr/local/bin/hex"),
        ]
        return candidates.lazy
            .map { $0.resolvingSymlinksInPath() }
            // Hex 4's program takes other arguments, and started without them it opens a second app.
            .first { $0.lastPathComponent != "blood-hex" && FileManager.default.isExecutableFile(atPath: $0.path) && isHex($0) }
    }

    static var isInstalled: Bool { hexURL != nil || BloodHexClient.appURL != nil }
    var isAvailable: Bool { Self.isInstalled }
    var executablePath: String? { Self.hexURL?.path ?? BloodHexClient.appURL?.path }

    static func isHex(_ url: URL) -> Bool {
        // Checking takes up to half a second, so the answer is kept until the file changes. Unlike the
        // modification date, the change time cannot be set back.
        var info = stat()
        guard stat(url.path, &info) == 0 else { return false }
        let key = "\(url.path)|\(info.st_dev)|\(info.st_ino)|\(info.st_size)|\(info.st_ctimespec.tv_sec).\(info.st_ctimespec.tv_nsec)"
        trustLock.lock()
        defer { trustLock.unlock() }
        if let known = trusted[key] { return known }

        var code: SecStaticCode?
        var rule: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources | kSecCSCheckAllArchitectures)
        let valid = SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess
            && SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess
            && code != nil && rule != nil
            && SecStaticCodeCheckValidity(code!, flags, rule) == errSecSuccess
        trusted[key] = valid
        return valid
    }

    /// Waits until queued commands have at least started (used on quit so a held dictation still stops).
    func waitForPending(timeout: TimeInterval = patience + 1) {
        quitLock.withLock { quitting = true }
        let done = DispatchSemaphore(value: 0)
        queue.async { done.signal() }
        _ = done.wait(timeout: .now() + timeout)
    }

    /// Runs `hex <args>`. Completion is called on the main queue, and so is `pressKeys` when Hex 4 has only a
    /// shortcut for it.
    func run(args: [String], pressKeys: @escaping (KeyStroke) -> Void = { _ in }, completion: @escaping (Int32, String?) -> Void) {
        queue.async { [self] in
            let result: (status: Int32, error: String?)
            if let answer = askBloodHex(args, pressKeys: pressKeys) {
                result = answer
            } else if let hexURL = findCLI() {
                run(hexURL, args: args, completion: completion)
                return
            } else if let app = findApp() {
                if BloodHexRequest(args: args)?.opensHex == true && !isQuitting {
                    openApp(app)
                    result = (-1, "Hex is not answering. Opening it now; try again in a moment")
                } else {
                    result = (-1, "Hex is not running")
                }
            } else {
                result = (-1, "Hex not found")
            }
            DispatchQueue.main.async { completion(result.status, result.error) }
        }
    }

    private var isQuitting: Bool { quitLock.withLock { quitting } }

    /// Nil when Hex 4 is not listening.
    private func askBloodHex(_ args: [String], pressKeys: @escaping (KeyStroke) -> Void) -> (status: Int32, error: String?)? {
        func send(_ command: String) -> (ok: Bool, text: String)? { bloodHex.send(command, hurry: { self.isQuitting }) }

        guard let request = BloodHexRequest(args: args) else {
            guard send("state") != nil else { return nil }
            return (2, "Hex 4 has no \"\(args.joined(separator: " "))\" command")
        }
        switch request {
        case .command(let command):
            guard let reply = send(command) else { return nil }
            return reply.ok ? (0, nil) : (1, String(reply.text.prefix(240)))
        case .pasteLast:
            guard let reply = send("get paste_last_hotkey") else { return nil }
            guard reply.ok else { return (1, String(reply.text.prefix(240))) }
            guard BloodHexRequest.pasteLastSettings.contains(reply.text) else {
                return (1, "Hex's Paste last shortcut is not ⌥⇧V. Set this button to your shortcut instead")
            }
            DispatchQueue.main.async { pressKeys(BloodHexRequest.pasteLastStroke) }
            return (0, nil)
        case .hideWindow:
            guard send("state") != nil else { return nil }
            DispatchQueue.main.async {
                NSRunningApplication.runningApplications(withBundleIdentifier: BloodHexClient.bundleID).forEach { $0.hide() }
            }
            return (0, nil)
        }
    }

    /// Runs a program and reports its exit status and the start of its error output.
    func launch(_ url: URL, args: [String], completion: @escaping (Int32, String?) -> Void) {
        queue.async { [self] in run(url, args: args, completion: completion) }
    }

    private func run(_ url: URL, args: [String], completion: @escaping (Int32, String?) -> Void) {
        _ = previous?.wait(timeout: .now() + (isQuitting ? 0.2 : Self.patience))

        let process = Process()
        process.executableURL = url
        process.arguments = args
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe

        var environment = ProcessInfo.processInfo.environment
        let homeBin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
        let basePath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = [homeBin, "/opt/homebrew/bin", "/usr/local/bin", basePath].joined(separator: ":")
        process.environment = environment

        // Keep reading so a chatty command cannot fill the pipe and stall, but keep only the start.
        let output = ErrorOutput(limit: Self.errorLimit)
        let reader = errorPipe.fileHandleForReading
        let descriptor = reader.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        reader.readabilityHandler = { handle in
            if !output.drain(handle.fileDescriptor) { handle.readabilityHandler = nil }
        }

        let running = DispatchGroup()
        running.enter()
        process.terminationHandler = { process in
            reader.readabilityHandler = nil
            _ = output.drain(descriptor)
            running.leave()
            let status = process.terminationStatus
            let text = output.text
            DispatchQueue.main.async {
                completion(status, status == 0 ? nil : text.isEmpty ? "hex exited \(status)" : String(text.prefix(240)))
            }
        }

        do {
            try process.run()
        } catch {
            reader.readabilityHandler = nil
            running.leave()
            DispatchQueue.main.async { completion(-1, "Could not launch hex: \(error.localizedDescription)") }
            return
        }
        previous = running

        // Transcribing a meeting can take a while; nothing else should.
        if args.first != "meetings" {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.timeLimit) {
                guard process.isRunning else { return }
                process.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
        }
    }
}

private final class ErrorOutput {
    private let limit: Int
    private let lock = NSLock()
    private var data = Data()

    init(limit: Int) { self.limit = limit }

    /// Reads whatever is there without waiting. Returns false once the other end has closed.
    func drain(_ descriptor: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { return false }
            if count < 0 { return errno == EAGAIN || errno == EINTR }
            data.append(contentsOf: buffer[0..<min(count, max(0, limit - data.count))])
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
