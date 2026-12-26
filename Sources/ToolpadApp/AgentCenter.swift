import AppKit

/// Reads what the OpenCode plugin reports and asks it to switch tabs.
///
/// The plugin writes `agents/state-<pid>.json`; Toolpad answers with `agents/focus-<pid>.json`.
/// Both stay in a folder only this user can open.
final class AgentCenter {
    static let directory = RuntimeStatus.supportDirectory.appendingPathComponent("agents", isDirectory: true)

    /// Everything that happened since the last look, most urgent first.
    var onAlerts: (([AgentAlert]) -> Void)?
    var onWaitingChange: (() -> Void)?
    var onOpened: ((String) -> Void)?
    var waiting: [WaitingAgent] { tracker.waiting }

    private struct FocusRequest: Encodable {
        let sessionID: String
    }

    private var tracker = AgentTracker()
    private var feeds: [AgentFeed] = []
    private var lastPoll: TimeInterval = 0

    func start() {
        try? FileManager.default.createDirectory(at: Self.directory,
                                                 withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
    }

    func poll(now: TimeInterval) {
        guard now - lastPoll >= 0.3 else { return }
        lastPoll = now
        feeds = Self.readFeeds()
        let before = tracker.waiting
        let alerts = tracker.update(feeds: feeds, at: now)
        if tracker.waiting != before { onWaitingChange?() }
        if !alerts.isEmpty { onAlerts?(alerts.sorted { $0.kind.urgency > $1.kind.urgency }) }
    }

    /// Jumps to the next waiting agent. Returns a short description for the log.
    func jumpToNext(now: TimeInterval) -> String {
        guard let target = tracker.nextTarget(at: now) else { return "No agents waiting" }
        return jump(to: target.sessionID) ? target.title : "Could not reach \(target.title)"
    }

    @discardableResult
    func jump(to sessionID: String) -> Bool {
        // OpenCode windows can share tabs, so prefer the window already showing this one.
        guard let feed = feeds.first(where: { $0.tabs.contains { $0.sessionID == sessionID && $0.active } })
                ?? feeds.first(where: { $0.tabs.contains { $0.sessionID == sessionID } }),
              let data = try? JSONEncoder().encode(FocusRequest(sessionID: sessionID)) else { return false }
        // Find the window first: its title changes as soon as the plugin switches tabs.
        let window = feed.bundleID.flatMap {
            WindowCycler.findWindow(bundleID: $0, titleHint: feed.tabs.first(where: \.active)?.title)
        }
        let url = Self.directory.appendingPathComponent("focus-\(feed.pid).json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
        if let window { WindowCycler.bringToFront(window) }
        onOpened?(sessionID)
        return true
    }

    static func readFeeds(in directory: URL = AgentCenter.directory) -> [AgentFeed] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        for url in files where url.lastPathComponent.hasPrefix("focus-") {
            if let written = modified(url), Date().timeIntervalSince(written) > 10 { try? fm.removeItem(at: url) }
        }
        return files.filter { $0.lastPathComponent.hasPrefix("state-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                // Anything but a small regular file did not come from the plugin.
                guard let attributes = try? fm.attributesOfItem(atPath: url.path),
                      attributes[.type] as? FileAttributeType == .typeRegular,
                      (attributes[.size] as? Int ?? .max) <= 1_000_000 else { return nil }
                guard let data = try? Data(contentsOf: url),
                      var feed = try? JSONDecoder().decode(AgentFeed.self, from: data),
                      feed.pid > 0, url.lastPathComponent == "state-\(feed.pid).json" else {
                    if let written = modified(url), Date().timeIntervalSince(written) > 10 { try? fm.removeItem(at: url) }
                    return nil
                }
                feed.bundleID = feed.bundleID?.plainText()
                for index in feed.tabs.indices { feed.tabs[index].title = feed.tabs[index].title.plainText() }
                // A process that started after the file was written only inherited the number.
                let started = processStart(feed.pid)
                if started == nil || started! > (modified(url) ?? .distantPast).addingTimeInterval(1) {
                    try? fm.removeItem(at: url)
                    return nil
                }
                return feed
            }
    }

    private static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private static func processStart(_ pid: Int32) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
