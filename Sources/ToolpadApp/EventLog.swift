import Foundation

/// Small appending diagnostics log for live controller checks (raw presses, layers and emitted actions).
/// One file, cleared when it grows past 512 KB; the input loop never waits on disk.
enum EventLog {
    private static let queue = DispatchQueue(label: "ai.buildx.toolpad.eventlog", qos: .utility)

    static var fileURL: URL {
        RuntimeStatus.supportDirectory.appendingPathComponent("events.log")
    }

    static func write(_ message: String) {
        let message = message.plainText(limit: 600)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let line = "\(formatter.string(from: Date())) \(message)\n"
        let data = Data(line.utf8)
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: RuntimeStatus.supportDirectory, withIntermediateDirectories: true)
            let url = fileURL
            if let attributes = try? fm.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber, size.intValue > 512_000 {
                try? fm.removeItem(at: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }
}
