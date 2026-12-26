import AppKit
import ApplicationServices
import CoreGraphics

/// Cycles the frontmost visible window across apps (or the frontmost window of each app)
/// using CoreGraphics window order plus Accessibility to raise the chosen window.
///
/// This works regardless of how many windows the current app has or which app shortcuts it
/// ignores, so "next window" always moves to the next real on-screen window.
final class WindowCycler {
    struct Target {
        let windowID: CGWindowID
        let pid: pid_t
        let appName: String
        let bounds: CGRect
    }

    static let shared = WindowCycler()

    /// Optional pid restriction for isolated tests; unset in normal use.
    static var pidFilter: Set<pid_t>?

    private static var latestTarget: CGWindowID?
    private var order: [Target] = []
    private var index = 0
    private var lastAppsOnly = false
    private var lastStep: TimeInterval = 0
    private let sessionGap: TimeInterval = 4.0

    private func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    /// Moves to the next (direction > 0) or previous (direction < 0) window.
    /// Returns a short description of the chosen window.
    @discardableResult
    func cycle(direction: Int, appsOnly: Bool) -> String {
        let step = direction >= 0 ? 1 : -1
        let all = Self.visibleWindows()
        guard !all.isEmpty else { return "No windows" }

        let targets: [Target]
        if appsOnly {
            var seen = Set<pid_t>()
            targets = all.filter { seen.insert($0.pid).inserted }
        } else {
            targets = all
        }
        guard targets.count > 1 else {
            return appsOnly ? "Only one app" : "Only one window"
        }

        let liveIDs = Set(all.map(\.windowID))
        let t = now()
        let reusable = t - lastStep <= sessionGap
            && lastAppsOnly == appsOnly
            && order.count >= 2
            && order.allSatisfy { liveIDs.contains($0.windowID) }

        let list: [Target]
        let nextIndex: Int
        if reusable {
            list = order
            nextIndex = (index + step + list.count) % list.count
        } else {
            list = targets
            index = 0
            nextIndex = (step + list.count) % list.count
        }

        let target = list[nextIndex]
        let label = Self.raise(target)
        Self.latestTarget = target.windowID
        order = list
        index = nextIndex
        lastAppsOnly = appsOnly
        lastStep = t
        return label
    }

    // MARK: Window enumeration

    static func visibleWindows() -> [Target] {
        // optionAll includes windows on other Spaces and minimized windows, so cycling
        // still works when the current Space has only one window (e.g. a lone terminal).
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = getpid()
        var onScreen: [Target] = []
        var offScreen: [Target] = []
        for info in raw {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pidNumber = info[kCGWindowOwnerPID as String] as? NSNumber,
                  let windowNumber = info[kCGWindowNumber as String] as? NSNumber,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            let pid = pid_t(pidNumber.int32Value)
            if pid == ownPID { continue }
            if let pidFilter, !pidFilter.contains(pid) { continue }
            if bounds.width < 450 || bounds.height < 300 { continue }
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            if alpha <= 0.01 { continue }
            guard let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular else { continue }
            let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false
            // Apps keep never-shown placeholder windows that belong to no Space. Landing on
            // one would look like a dead button press.
            if !isOnScreen && !belongsToSpace(windowNumber) { continue }
            let owner = (info[kCGWindowOwnerName as String] as? String) ?? app.localizedName ?? "Window"
            let target = Target(windowID: CGWindowID(windowNumber.uint32Value),
                                pid: pid,
                                appName: owner,
                                bounds: bounds)
            if isOnScreen { onScreen.append(target) } else { offScreen.append(target) }
        }
        // Keep on-screen z-order first; off-screen windows (other Spaces or minimized)
        // follow largest-first so full app windows come before small helper windows.
        offScreen.sort { lhs, rhs in
            let la = lhs.bounds.width * lhs.bounds.height
            let ra = rhs.bounds.width * rhs.bounds.height
            if la != ra { return la > ra }
            return lhs.windowID < rhs.windowID
        }
        return onScreen + offScreen
    }

    private static func belongsToSpace(_ windowNumber: NSNumber) -> Bool {
        let allSpaces: Int32 = 7
        guard let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), allSpaces, [windowNumber] as CFArray)?
            .takeRetainedValue() else { return true }
        return CFArrayGetCount(spaces) > 0
    }

    // MARK: Raising

    /// One app's window, preferring the one whose title contains `titleHint`.
    static func findWindow(bundleID: String, titleHint: String?) -> Target? {
        let windows = visibleWindows().filter {
            NSRunningApplication(processIdentifier: $0.pid)?.bundleIdentifier == bundleID
        }
        // Terminals shorten long titles, so the start is enough to tell windows apart.
        let hint = String((titleHint ?? "").prefix(24))
        guard windows.count > 1, !hint.isEmpty else { return windows.first }
        var titled = Set<CGWindowID>()
        for pid in Set(windows.map(\.pid)) {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.4)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
                  let elements = value as? [AXUIElement] else { continue }
            for element in elements {
                AXUIElementSetMessagingTimeout(element, 0.2)
                var id: CGWindowID = 0
                if AXUIElementGetWindowID(element, &id) == .success,
                   axString(element, kAXTitleAttribute as CFString)?.contains(hint) == true {
                    titled.insert(id)
                }
            }
        }
        return windows.first { titled.contains($0.windowID) } ?? windows.first
    }

    static func bringToFront(_ target: Target) {
        latestTarget = target.windowID
        raise(target)
    }

    @discardableResult
    private static func raise(_ target: Target) -> String {
        let axApp = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(axApp, 0.4)
        let immediate = matchingAXWindow(pid: target.pid, windowID: target.windowID, bounds: target.bounds)
        let wasActive = NSRunningApplication(processIdentifier: target.pid)?.isActive ?? false
        if !wasActive, let app = NSRunningApplication(processIdentifier: target.pid) {
            app.activate(options: [.activateAllWindows])
        }
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        if let immediate, wasActive {
            bringForward(immediate)
        }
        // Activating an app on another Space (or unminimizing) takes a beat before its
        // AX windows are reachable; raise the exact window once it has arrived.
        let delay: TimeInterval = wasActive ? 0.02 : 0.22
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if let window = matchingAXWindow(pid: target.pid, windowID: target.windowID, bounds: target.bounds) {
                bringForward(window)
            }
        }
        // Space changes animate, so check the outcome once they settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            logOutcome(of: target)
        }
        // The log keeps app names only: window titles hold email subjects and page names.
        return target.appName
    }

    private static func logOutcome(of target: Target) {
        // A newer press has already moved on, so this one has no outcome to judge.
        guard latestTarget == target.windowID else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let frontPID = front?.processIdentifier ?? 0
        let frontWindow = visibleWindows().first { $0.pid == frontPID }?.windowID ?? 0
        let result = frontWindow == target.windowID ? "ok" : "MISSED"
        EventLog.write("window switch \(result): wanted \(target.appName) id=\(target.windowID), front \(front?.localizedName ?? "none") id=\(frontWindow)")
    }

    private static func bringForward(_ window: AXUIElement) {
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }

    static func matchingAXWindow(pid: pid_t, windowID: CGWindowID, bounds: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        var best: (AXUIElement, CGFloat)?
        for window in windows {
            AXUIElementSetMessagingTimeout(window, 0.2)
            var wid: CGWindowID = 0
            if AXUIElementGetWindowID(window, &wid) == .success, wid == windowID {
                return window
            }
            guard let rect = axRect(window) else { continue }
            let score = abs(rect.minX - bounds.minX)
                + abs(rect.minY - bounds.minY)
                + abs(rect.width - bounds.width)
                + abs(rect.height - bounds.height)
            if best == nil || score < best!.1 { best = (window, score) }
        }
        guard let best, best.1 <= 140 else { return nil }
        return best.0
    }

    private static func axRect(_ element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(positionValue, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(sizeValue, to: AXValue.self), .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func axString(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    // MARK: Diagnostics (read-only)

    static func probeLines() -> [String] {
        let windows = visibleWindows()
        if windows.isEmpty { return ["No visible regular-app windows"] }
        return windows.enumerated().map { offset, target in
            let ax = matchingAXWindow(pid: target.pid, windowID: target.windowID, bounds: target.bounds)
            let title = ax.flatMap { axString($0, kAXTitleAttribute as CFString) } ?? ""
            let matched = ax == nil ? "none" : "match"
            return "\(offset) \(target.appName) pid=\(target.pid) id=\(target.windowID) \(Int(target.bounds.width))x\(Int(target.bounds.height)) ax=\(matched) title=\(title.plainText())"
        }
    }
}

@_silgen_name("_AXUIElementGetWindow")
private func AXUIElementGetWindowID(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> Int32

@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ windows: CFArray) -> Unmanaged<CFArray>?
