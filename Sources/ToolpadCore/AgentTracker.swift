import Foundation

/// One OpenCode tab as reported by the Toolpad plugin.
struct AgentTab: Codable, Equatable {
    var sessionID: String
    var title: String
    var active: Bool
    var busy: Bool
    /// Waiting on a permission or a question.
    var attention: Bool
    /// "activity" or "error" when the tab has a result nobody has looked at.
    var unread: String?
    /// How the last run ended: "succeeded", "failed" or "interrupted".
    var outcome: String? = nil

    var failed: Bool { outcome == "failed" || unread == "error" }
}

/// Everything one OpenCode window reports. `pid` is the OpenCode process.
struct AgentFeed: Codable, Equatable {
    var pid: Int32
    var bundleID: String?
    var tabs: [AgentTab]
}

struct AgentAlert: Equatable {
    enum Kind: Equatable {
        case attention, finished, failed

        var urgency: Int {
            switch self {
            case .attention: return 2
            case .failed: return 1
            case .finished: return 0
            }
        }
    }
    let kind: Kind
    let sessionID: String
    let title: String
}

struct WaitingAgent: Equatable {
    let sessionID: String
    let title: String
    let kind: AgentAlert.Kind
}

/// Turns tab snapshots into one-time alerts and an ordered list of agents to visit.
struct AgentTracker {
    /// An agent must stay idle this long to count as finished, so pauses between steps stay quiet.
    var settleTime: TimeInterval = 2.0
    /// Presses closer together than this walk the waiting list instead of restarting it.
    var walkGap: TimeInterval = 6.0

    /// A tab missing for less than this is a gap in reporting, not a closed tab.
    var missingGrace: TimeInterval = 5.0

    private(set) var waiting: [WaitingAgent] = []

    private var tabs: [String: AgentTab] = [:]
    private var lastSeen: [String: TimeInterval] = [:]
    private var idleSince: [String: TimeInterval] = [:]
    private var waitingSince: [String: TimeInterval] = [:]
    private var primed = false
    /// Agents already opened in this walk. Opening a finished one takes it off the list, so a
    /// position in the list would not survive.
    private var visited: Set<String> = []
    private var lastJump: TimeInterval = -.infinity

    /// Two OpenCode windows can show the same session; the most urgent report wins.
    static func merge(_ feeds: [AgentFeed]) -> [AgentTab] {
        var merged: [String: AgentTab] = [:]
        for tab in feeds.flatMap(\.tabs) {
            guard let seen = merged[tab.sessionID] else {
                merged[tab.sessionID] = tab
                continue
            }
            merged[tab.sessionID] = AgentTab(sessionID: tab.sessionID,
                                             title: seen.title.isEmpty ? tab.title : seen.title,
                                             active: seen.active || tab.active,
                                             busy: seen.busy || tab.busy,
                                             attention: seen.attention || tab.attention,
                                             unread: seen.unread ?? tab.unread,
                                             outcome: seen.outcome ?? tab.outcome)
        }
        return merged.values.sorted { $0.sessionID < $1.sessionID }
    }

    mutating func update(feeds: [AgentFeed], at time: TimeInterval) -> [AgentAlert] {
        let current = Self.merge(feeds)
        var alerts: [AgentAlert] = []

        for tab in current {
            let before = tabs[tab.sessionID]
            if tab.attention {
                idleSince[tab.sessionID] = nil
                if primed && before?.attention != true {
                    alerts.append(AgentAlert(kind: .attention, sessionID: tab.sessionID, title: tab.title))
                }
            } else if tab.busy {
                idleSince[tab.sessionID] = nil
            } else if before?.busy == true {
                idleSince[tab.sessionID] = time
            }
            if let since = idleSince[tab.sessionID], time - since >= settleTime {
                idleSince[tab.sessionID] = nil
                // Stopping an agent yourself is not news.
                if tab.outcome != "interrupted" {
                    alerts.append(AgentAlert(kind: tab.failed ? .failed : .finished,
                                             sessionID: tab.sessionID,
                                             title: tab.title))
                }
            }
        }

        for tab in current {
            tabs[tab.sessionID] = tab
            lastSeen[tab.sessionID] = time
        }
        lastSeen = lastSeen.filter { time - $0.value < missingGrace }
        tabs = tabs.filter { lastSeen[$0.key] != nil }
        idleSince = idleSince.filter { lastSeen[$0.key] != nil }

        let open = current.compactMap { tab -> WaitingAgent? in
            if tab.attention { return WaitingAgent(sessionID: tab.sessionID, title: tab.title, kind: .attention) }
            guard !tab.busy, tab.unread != nil else { return nil }
            return WaitingAgent(sessionID: tab.sessionID, title: tab.title, kind: tab.failed ? .failed : .finished)
        }
        let openIDs = Set(open.map(\.sessionID))
        let listed = Set(current.map(\.sessionID))
        waitingSince = waitingSince.filter { id, _ in
            openIDs.contains(id) || (!listed.contains(id) && lastSeen[id] != nil)
        }
        for agent in open where waitingSince[agent.sessionID] == nil {
            waitingSince[agent.sessionID] = time
        }
        // Agents that are blocked on an answer come first, then whoever has waited longest.
        waiting = open.sorted { lhs, rhs in
            if (lhs.kind == .attention) != (rhs.kind == .attention) { return lhs.kind == .attention }
            let l = waitingSince[lhs.sessionID] ?? 0, r = waitingSince[rhs.sessionID] ?? 0
            return l != r ? l < r : lhs.sessionID < rhs.sessionID
        }
        primed = true
        return alerts
    }

    /// The agent a jump should land on. Quick repeat presses move down the list.
    mutating func nextTarget(at time: TimeInterval) -> WaitingAgent? {
        guard !waiting.isEmpty else { return nil }
        if time - lastJump > walkGap || waiting.allSatisfy({ visited.contains($0.sessionID) }) {
            visited.removeAll()
        }
        let target = waiting.first { !visited.contains($0.sessionID) }
        lastJump = time
        if let target { visited.insert(target.sessionID) }
        return target
    }
}
