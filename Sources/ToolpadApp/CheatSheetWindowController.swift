import AppKit
import SwiftUI

final class CheatSheetWindowController: NSWindowController {
    init(model: CheatSheetModel) {
        let size = CheatSheetView.preferredSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Toolpad Cheat Sheet"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 1040, height: 620)
        window.contentView = NSHostingView(rootView: CheatSheetView(model: model))
        window.setContentSize(size)
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func present() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }
}
