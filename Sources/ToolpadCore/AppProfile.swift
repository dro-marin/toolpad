import Foundation

/// Buttons that replace the RB / R1 layer while one of `bundleIDs` is in front.
struct AppProfile: Equatable {
    var id: String
    var title: String
    var bundleIDs: [String]
    var bindings: [PadButton: Binding]

    func matches(_ bundleID: String) -> Bool {
        bundleIDs.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }
}

/// JSON form. Naming a built-in profile overrides only the fields and buttons it lists.
struct AppProfileSpec: Codable, Equatable {
    var title: String?
    var bundleIDs: [String]?
    var buttons: [String: BindingSpec]?
}

extension AppProfile {
    private static func d(_ press: String, _ label: String, repeating: Bool? = nil) -> BindingSpec {
        .detail(press: press, release: nil, label: label, repeatOnHold: repeating)
    }

    static let defaultSpecs: [String: AppProfileSpec] = [
        "browser": AppProfileSpec(
            title: "Browser",
            bundleIDs: [
                "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
                "com.brave.Browser", "com.microsoft.edgemac", "org.mozilla.firefox",
            ],
            buttons: [
                "a": d("cmd+l", "Address bar"),
                "b": d("cmd+[", "Back"),
                "x": d("cmd+r", "Reload"),
                "y": d("cmd+]", "Forward"),
                "dpadUp": d("cmd+up", "Top of page"),
                "dpadDown": d("cmd+down", "Bottom of page"),
                "dpadLeft": d("ctrl+shift+tab", "Previous tab"),
                "dpadRight": d("ctrl+tab", "Next tab"),
                "menu": d("cmd+t", "New tab"),
                "view": d("cmd+shift+t", "Reopen closed tab"),
                "l3": d("cmd+f", "Find"),
                "r3": d("agent:next", "Jump to waiting agent"),
            ]),
        "finalcut": AppProfileSpec(
            title: "Final Cut Pro",
            bundleIDs: ["com.apple.FinalCut"],
            buttons: [
                "a": d("space", "Play / pause"),
                "b": d("cmd+z", "Undo"),
                "x": d("cmd+b", "Cut at playhead"),
                "y": d("cmd+shift+z", "Redo"),
                "dpadUp": d("key:up", "Previous edit"),
                "dpadDown": d("key:down", "Next edit"),
                "dpadLeft": d("key:left", "Back one frame", repeating: true),
                "dpadRight": d("key:right", "Forward one frame", repeating: true),
                "menu": d("cmd+=", "Zoom in"),
                "view": d("cmd+-", "Zoom out"),
                "l3": d("m", "Add marker"),
                "r3": d("agent:next", "Jump to waiting agent"),
            ]),
    ]
}
