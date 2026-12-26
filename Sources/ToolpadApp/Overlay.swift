import AppKit
import SwiftUI

// The pop-ups use the sizes, colors, shadows and springs of Hex's capture capsule and shortcut keys.
// Values are adapted from github.com/anomalyco/hex and github.com/anomalyco/rune under the MIT license;
// see Resources/Licenses.

/// Hex draws its floating surfaces dark in both system appearances, and so do these.
private enum HexStyle {
    static let base = rgb(0x161616)
    static let selected = rgb(0x242424)
    static let textBase = rgb(0xfafafa)
    static let textMuted = rgb(0xaeaeae)
    static let hairline = Color.white.opacity(0.1)
    static let warning = rgb(0xf2cf76)
    static let danger = rgb(0xf17471)
    static let success = rgb(0x6bd586)

    static let keyTop = rgb(0x464646)
    static let keyBottom = rgb(0x080808)
    static let keyFace = rgb(0x1e1e1e)
    static let keyInk = rgb(0xe8e8e8)
    static let trayBottom = rgb(0x202020)

    static func rgb(_ value: UInt32) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xff) / 255,
              green: Double((value >> 8) & 0xff) / 255,
              blue: Double(value & 0xff) / 255)
    }
}

/// A low, flat key whose face sinks into its skirt while the real button is down.
private struct Keycap: View {
    static let height: CGFloat = 22

    let glyph: String
    var width: CGFloat?
    var pressed = false

    private static let rim: CGFloat = 0.5
    private static let skirt: CGFloat = 1.5

    var body: some View {
        let travel = pressed ? Self.skirt - Self.rim : 0
        let cap = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        legend
            .foregroundStyle(HexStyle.keyInk)
            .padding(.horizontal, width == nil ? 6 : 0)
            .frame(minWidth: Self.height - 2 * Self.rim)
            .frame(width: width.map { $0 - 2 * Self.rim }, height: Self.height - Self.rim - Self.skirt)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(HexStyle.keyFace)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(pressed ? 0 : 0.03), .black.opacity(pressed ? 0.08 : 0.02)],
                                                 startPoint: .top, endPoint: .bottom))
                    )
            )
            .padding(.horizontal, Self.rim)
            .padding(.top, Self.rim)
            .padding(.bottom, Self.skirt - travel)
            .background(
                cap.fill(LinearGradient(colors: [HexStyle.keyTop, HexStyle.keyBottom], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.8), radius: 0.25, y: 0.5)
                    .shadow(color: .black.opacity(pressed ? 0 : 0.5), radius: 1.5, y: Self.skirt)
            )
            .padding(.top, travel)
            .animation(.spring(duration: pressed ? 0.08 : 0.18, bounce: 0), value: pressed)
    }

    /// Shapes are drawn as symbols: Inter has no matching set, and a fallback font would show.
    @ViewBuilder private var legend: some View {
        switch glyph {
        case "✕": symbol("xmark")
        case "○": symbol("circle")
        case "□": symbol("square")
        case "△": symbol("triangle")
        case "☰": symbol("line.3.horizontal")
        case "⧉": symbol("square.on.square")
        case "↑": symbol("arrow.up")
        case "↓": symbol("arrow.down")
        case "←": symbol("arrow.left")
        case "→": symbol("arrow.right")
        default: Text(glyph).font(BrandFont.inter(11)).lineLimit(1).fixedSize()
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 9.5, weight: .medium))
    }
}

/// The keys of one shortcut, sitting in a shallow well.
private struct KeyTray: View {
    let keys: [String]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { Keycap(glyph: $0) }
        }
        .padding(3)
        .background(
            shape.fill(LinearGradient(colors: [HexStyle.keyBottom, HexStyle.trayBottom], startPoint: .top, endPoint: .bottom)
                .shadow(.inner(color: .black.opacity(0.6), radius: 1.25, y: 1)))
        )
        .overlay(shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
    }
}

/// Hex's "floating" elevation: a half-point light ring over two short drops.
private struct Floating: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let ring = RoundedRectangle(cornerRadius: radius + 0.5, style: .continuous)
        content.background(
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(HexStyle.base)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 4)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 8)
                ring.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5).padding(-0.5).offset(y: -0.5)
                ring.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5).padding(-0.5)
            }
        )
    }
}

private extension PadButton {
    /// Short enough for a keycap.
    func capGlyph(for family: ControllerFamily) -> String {
        switch self {
        case .dpadUp: return "↑"
        case .dpadDown: return "↓"
        case .dpadLeft: return "←"
        case .dpadRight: return "→"
        case .menu where family == .xbox: return "☰"
        case .view where family == .xbox: return "⧉"
        default: return glyph(for: family)
        }
    }
}

/// What the held layer does right now, shown at the bottom of the screen.
/// Only buttons that do something are listed.
struct GuideView: View {
    private struct Item: Identifiable {
        let button: PadButton
        let label: String
        var id: PadButton { button }
    }

    private struct Column: Identifiable {
        let id: Int
        let capWidth: CGFloat
        let items: [Item]
    }

    private let title: String
    private let holdGlyph: String
    private let family: ControllerFamily
    private let columns: [Column]
    private let pressed: Set<PadButton>

    init(layer: Layer, config: ResolvedConfig, bundleID: String?, family: ControllerFamily, pressed: Set<PadButton> = []) {
        title = config.title(for: layer, app: bundleID)
        holdGlyph = layer.holdButton?.glyph(for: family) ?? ""
        self.family = family
        self.pressed = pressed
        let groups: [[PadButton]] = [
            [.dpadUp, .dpadDown, .dpadLeft, .dpadRight],
            [.a, .b, .x, .y],
            [.menu, .view, .l3, .r3],
        ]
        columns = groups.enumerated().compactMap { index, buttons in
            let items = buttons.compactMap { button -> Item? in
                let binding = config.binding(layer, button, app: bundleID)
                guard binding.hasAction else { return nil }
                // "Hold to talk · release to finish" explains itself in its first half here.
                let label = binding.displayLabel.components(separatedBy: " · ").first ?? binding.displayLabel
                return Item(button: button, label: label)
            }
            guard !items.isEmpty else { return nil }
            let capWidth: CGFloat = index < 2 ? Keycap.height : family == .playstation ? 54 : 27
            return Column(id: index, capWidth: capWidth, items: items)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                if columns.isEmpty {
                    Text("No buttons set here")
                        .font(BrandFont.inter(13))
                        .foregroundStyle(HexStyle.textMuted)
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                }
                ForEach(columns) { column in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(column.items) { row($0, capWidth: column.capWidth) }
                    }
                    .fixedSize()
                }
            }
            .padding(4)

            HexStyle.hairline.frame(height: 0.5)

            HStack(spacing: 8) {
                Keycap(glyph: holdGlyph, pressed: true)
                Text(title)
                    .font(BrandFont.inter(12, .medium))
                    .foregroundStyle(HexStyle.textMuted)
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
        }
        .fixedSize()
        .modifier(Floating(radius: 14))
        .padding(OverlayPanel.shadowMargin)
    }

    private func row(_ item: Item, capWidth: CGFloat) -> some View {
        let isPressed = pressed.contains(item.button)
        return HStack(spacing: 9) {
            Keycap(glyph: item.button.capGlyph(for: family), width: capWidth, pressed: isPressed)
            Text(item.label)
                .font(BrandFont.inter(13, .medium))
                .foregroundStyle(HexStyle.textBase)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 180, alignment: .leading)
        }
        .padding(.leading, 7)
        .padding(.trailing, 12)
        .frame(height: 30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(HexStyle.selected)
                .opacity(isPressed ? 1 : 0)
                .animation(.spring(duration: isPressed ? 0.08 : 0.25, bounce: 0), value: isPressed)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.button.glyph(for: family)): \(item.label)")
    }
}

struct AlertView: View {
    let alert: AgentAlert
    /// The buttons that open this agent, held one first.
    let keys: [String]

    private var status: String {
        switch alert.kind {
        case .attention: return "needs your answer"
        case .finished: return "finished"
        case .failed: return "stopped with an error"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            mark
                .frame(width: 14)
                .padding(.trailing, 8)
            Text(alert.title.isEmpty ? "OpenCode session" : alert.title)
                .font(BrandFont.inter(13, .semibold))
                .foregroundStyle(HexStyle.textBase)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 260, alignment: .leading)
            Text(status)
                .font(BrandFont.inter(13))
                .foregroundStyle(HexStyle.textMuted)
                .fixedSize()
                .padding(.leading, 6)
            if !keys.isEmpty {
                KeyTray(keys: keys)
                    .fixedSize()
                    .padding(.leading, 14)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, keys.isEmpty ? 16 : 7)
        .frame(height: 40)
        .fixedSize()
        .modifier(Floating(radius: 20))
        .padding(OverlayPanel.shadowMargin)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var mark: some View {
        switch alert.kind {
        case .attention:
            Circle().fill(HexStyle.warning).frame(width: 10, height: 10)
        case .finished:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(HexStyle.success)
        case .failed:
            Image(systemName: "xmark.circle").font(.system(size: 13, weight: .medium)).foregroundStyle(HexStyle.danger)
        }
    }
}

private final class OverlayState: ObservableObject {
    @Published var content = AnyView(EmptyView())
    @Published var shown = false
}

/// Hex's reveal: the shell scales with a little bounce while opacity and softness settle without any.
private struct OverlayRoot: View {
    @ObservedObject var state: OverlayState
    let anchor: UnitPoint

    var body: some View {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        state.content
            .blur(radius: state.shown || still ? 0 : 3)
            .opacity(state.shown ? 1 : 0)
            .animation(.spring(duration: still ? 0.16 : state.shown ? 0.3 : 0.24, bounce: 0), value: state.shown)
            .scaleEffect(state.shown || still ? 1 : 0.92, anchor: anchor)
            .animation(.spring(duration: state.shown ? 0.3 : 0.24, bounce: state.shown ? 0.15 : 0), value: state.shown)
            .environment(\.colorScheme, .dark)
    }
}

/// A click-through panel that never takes focus from the app being controlled.
final class OverlayPanel {
    enum Edge { case top, bottom }

    /// Clear space around the content so its shadow is not cut off by the window.
    static let shadowMargin: CGFloat = 28

    private let edge: Edge
    private let state = OverlayState()
    private let host: NSHostingView<OverlayRoot>
    private var hideWork: DispatchWorkItem?
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }()

    init(edge: Edge) {
        self.edge = edge
        // One hosting view for the panel's lifetime: building one per use stalls the input loop.
        host = NSHostingView(rootView: OverlayRoot(state: state, anchor: edge == .top ? .top : .bottom))
    }

    /// Lays the content out without showing it, so the first real use is quick.
    func prepare<Content: View>(_ content: Content) {
        state.content = AnyView(content)
        host.layoutSubtreeIfNeeded()
        panel.setContentSize(host.fittingSize)
    }

    /// Changes what is on screen without moving or animating the panel.
    func update<Content: View>(_ content: Content) {
        state.content = AnyView(content)
    }

    func show<Content: View>(_ content: Content, for duration: TimeInterval? = nil) {
        hideWork?.cancel()
        hideWork = nil
        state.content = AnyView(content)
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let y = edge == .top
            ? area.maxY - size.height + Self.shadowMargin - 14
            : area.minY - Self.shadowMargin + 32
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: y, width: size.width, height: size.height), display: false)
        panel.orderFrontRegardless()
        state.shown = true
        if let duration {
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        }
    }

    func hide() {
        guard state.shown else { return }
        hideWork?.cancel()
        state.shown = false
        let work = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
}
