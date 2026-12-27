import AppKit

/// Talks to a running Hex 4 (Blood Hex) over the socket in its home folder.
struct BloodHexClient {
    static let bundleID = "anomaly.hex"
    private static let replyLimit = 65_536

    var socketPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".blood-hex/ctl.sock").path

    /// The signed app, wherever it was installed. Copies in the Trash do not count.
    static var appURL: URL? {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).first {
            let program = $0.appendingPathComponent("Contents/MacOS/blood-hex")
            return !$0.path.contains("/.Trash/") && FileManager.default.isExecutableFile(atPath: program.path) && HexRunner.isHex(program)
        }
    }

    /// Sends one command. Nil when Hex 4 is not listening, which means the command was not sent.
    ///
    /// Once `hurry` is true the command is still delivered, but its reply is no longer waited for.
    func send(_ command: String, timeout: TimeInterval = 2, hurry: () -> Bool = { false }) -> (ok: Bool, text: String)? {
        let deadline = DispatchTime.now() + timeout
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }

        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)

        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return nil }

        // One short line always fits in the empty buffer of a new connection.
        let line = Array("framed \(command)\n".utf8)
        guard write(descriptor, line, line.count) == line.count else { return (false, "Hex did not answer") }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < Self.replyLimit && DispatchTime.now() < deadline {
            if hurry() { return (true, "") }
            var waiting = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 50) > 0 else { continue }
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { break }
            if count < 0 {
                if errno == EAGAIN || errno == EINTR { continue }
                break
            }
            data.append(contentsOf: buffer[0..<count])
        }
        return BloodHexRequest.parse(reply: String(decoding: data, as: UTF8.self)) ?? (false, "Hex did not answer")
    }
}
