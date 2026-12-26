import Foundation
import AppKit
import ApplicationServices
import IOKit.hid

/// Process permissions needed to read the controller in the background and post input events.
enum Permissions {
    static var axTrusted: Bool {
        AXIsProcessTrusted()
    }

    static var inputMonitoring: String {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: return "granted"
        case kIOHIDAccessTypeDenied: return "denied"
        default: return "unknown"
        }
    }

    /// Asks macOS to show its Accessibility prompt for Toolpad.
    static func promptAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openInputMonitoringSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    private static func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Local state file the app updates so status can be inspected without guessing.
struct RuntimeStatus: Codable {
    var pid: Int32
    var version: String
    var axTrusted: Bool
    var inputMonitoring: String
    var controllerConnected: Bool
    var controllerName: String?
    var controllerFamily: String?
    var batteryPercent: Int?
    var layer: String
    var enabled: Bool
    var lastAction: String?
    var lastHexError: String?
    var hexAvailable: Bool
    var configPath: String
    var configWarnings: [String]
    var launchAtLogin: Bool
    var frontApp: String?
    var waitingAgents: Int

    static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Toolpad", isDirectory: true)
    }

    static var fileURL: URL {
        supportDirectory.appendingPathComponent("runtime.json")
    }

    /// Asking macOS about permissions and writing to disk can both stall, so neither runs on the input loop.
    private static let queue = DispatchQueue(label: "toolpad.status", qos: .utility)

    static func write(_ status: RuntimeStatus) {
        queue.async {
            var status = status
            status.inputMonitoring = Permissions.inputMonitoring
            status.launchAtLogin = LaunchAtLogin.isEnabled
            status.hexAvailable = HexRunner.isInstalled
            save(status)
        }
    }

    private static func save(_ status: RuntimeStatus) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var data = try encoder.encode(status)
            data.append(0x0A)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // A status write failing must never affect input handling.
        }
    }

    static func remove() {
        queue.sync { try? FileManager.default.removeItem(at: fileURL) }
    }
}

