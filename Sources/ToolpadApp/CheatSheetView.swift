import SwiftUI
import Combine
import AppKit

/// Live state the cheat sheet reads while the engine runs.
final class CheatSheetModel: ObservableObject {
    @Published var config: ResolvedConfig
    @Published var layer: Layer = .base
    @Published var pressed: Set<PadButton> = []
    @Published var connected: Bool = false
    @Published var controllerName: String? = nil
    @Published var family: ControllerFamily = .xbox
    @Published var batteryPercent: Int? = nil
    @Published var enabled: Bool = true
    @Published var axTrusted: Bool = true
    @Published var warnings: [String] = []

    /// Set by the app delegate so the permission banner's button can request access.
    var onGrant: (() -> Void)?

    init(config: ResolvedConfig) {
        self.config = config
        self.warnings = config.warnings
    }
}

struct CheatSheetView: View {
    @ObservedObject var model: CheatSheetModel

    static let layers: [Layer] = [.base, .hex, .opencode, .system, .edit]
    static let preferredSize = CGSize(width: 1220, height: 700)

    var body: some View {
        VStack(spacing: 0) {
            header
            if let warning = model.warnings.first {
                let extra = model.warnings.count > 1 ? " (+\(model.warnings.count - 1) more in config.json)" : ""
                banner(text: "config.json: \(warning)\(extra)", tone: BrandColor.warning, buttonTitle: nil, action: nil)
            }
            if !model.axTrusted {
                banner(text: "Accessibility permission is off. Clicks and keys stay inside Toolpad until you grant it in System Settings.",
                       tone: BrandColor.warning,
                       buttonTitle: "Grant…") { [weak model] in model?.onGrant?() }
            }
            cards
            footer
        }
        .background(BrandColor.bg)
        .frame(minWidth: 1040, minHeight: 600)
    }

    // MARK: Header

    private var statusText: String {
        if !model.enabled { return "Paused" }
        if !model.connected { return "No controller" }
        let name = model.controllerName ?? "Controller"
        if let battery = model.batteryPercent { return "\(name) · \(battery)%" }
        return name
    }

    private var statusDot: Color {
        if !model.enabled { return BrandColor.warning }
        return model.connected ? BrandColor.success : BrandColor.muted
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Toolpad")
                    .font(BrandFont.inter(24, .semibold))
                    .foregroundStyle(BrandColor.ink)
                Text("Xbox or PlayStation controller for macOS, Hex and OpenCode")
                    .font(BrandFont.inter(13))
                    .foregroundStyle(BrandColor.muted)
            }
            Spacer(minLength: 12)
            HStack(spacing: 7) {
                Circle()
                    .fill(statusDot)
                    .frame(width: 7, height: 7)
                Text(statusText)
                    .font(BrandFont.mono(11, .medium))
                    .foregroundStyle(BrandColor.body)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(BrandColor.surface)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(BrandColor.border, lineWidth: 1)
            )
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    // MARK: Banners

    private func banner(text: String, tone: Color, buttonTitle: String?, action: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tone)
                .frame(width: 6, height: 6)
            Text(text)
                .font(BrandFont.inter(12))
                .foregroundStyle(BrandColor.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(BrandFont.inter(12, .semibold))
                        .foregroundStyle(BrandColor.onAccent)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(BrandColor.accent)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Grant Accessibility permission")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(tone.opacity(0.11))
        .overlay(alignment: .top) {
            Rectangle().fill(tone.opacity(0.30)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(tone.opacity(0.30)).frame(height: 1)
        }
        .padding(.bottom, 10)
    }

    // MARK: Cards

    private var cards: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Self.layers, id: \.self) { layer in
                LayerCard(layer: layer,
                          config: model.config,
                          family: model.family,
                          isActive: model.enabled && model.layer == layer,
                          pressed: model.pressed)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 2)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Footer

    private var pressedText: String {
        let glyphs = PadButton.sheetOrder.filter { model.pressed.contains($0) }.map { $0.glyph(for: model.family) }
        return glyphs.isEmpty ? "" : "Pressed  \(glyphs.joined(separator: " · "))"
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Left stick moves the pointer · Right stick scrolls · Hold \(PadButton.a.glyph(for: model.family)) and move to drag · \(PadButton.rb.glyph(for: model.family)) changes to fit browsers and Final Cut Pro")
                .font(BrandFont.inter(11.5))
                .foregroundStyle(BrandColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Text(pressedText)
                .font(BrandFont.mono(10.5, .medium))
                .foregroundStyle(BrandColor.body)
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .background(BrandColor.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(BrandColor.border).frame(height: 1)
        }
    }
}

private struct LayerCard: View {
    let layer: Layer
    let config: ResolvedConfig
    let family: ControllerFamily
    let isActive: Bool
    let pressed: Set<PadButton>

    private var holdText: String {
        if let glyph = layer.holdGlyph(for: family) { return "HOLD \(glyph)" }
        return "DEFAULT"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Text(layer.title)
                    .font(BrandFont.inter(15, .semibold))
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(holdText)
                    .font(BrandFont.mono(9.5, .medium))
                    .foregroundStyle(isActive ? BrandColor.onAccent : BrandColor.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isActive ? BrandColor.accent : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(isActive ? Color.clear : BrandColor.border, lineWidth: 1)
                    )
            }
            Text(layer.subtitle)
                .font(BrandFont.inter(11))
                .foregroundStyle(BrandColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 2)

            Rectangle()
                .fill(BrandColor.border)
                .frame(height: 1)
                .padding(.top, 10)
                .padding(.bottom, 6)

            VStack(alignment: .leading, spacing: 1) {
                ForEach(PadButton.sheetOrder, id: \.self) { button in
                    BindingRow(button: button,
                               family: family,
                               binding: config.binding(layer, button),
                               isPressed: isActive && pressed.contains(button))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BrandColor.surface)
        )
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? BrandColor.accent.opacity(0.07) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isActive ? BrandColor.accent : BrandColor.border, lineWidth: isActive ? 1.5 : 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(layer.title) layer")
    }
}

private struct BindingRow: View {
    let button: PadButton
    let family: ControllerFamily
    let binding: Binding
    let isPressed: Bool

    var body: some View {
        let unbound = binding.press == .none
        let label = unbound ? "Not bound" : binding.displayLabel
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(button.glyph(for: family))
                .font(BrandFont.mono(10, .medium))
                .foregroundStyle(isPressed ? BrandColor.accent : (unbound ? BrandColor.muted : BrandColor.body))
                .frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(BrandFont.inter(12))
                    .foregroundStyle(unbound ? BrandColor.muted : BrandColor.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !unbound, let hint = binding.keyHint {
                    Text(hint)
                        .font(BrandFont.mono(9.5))
                        .foregroundStyle(BrandColor.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isPressed ? BrandColor.accent.opacity(0.17) : Color.clear)
        )
        .frame(minHeight: 27, alignment: .leading)
    }
}
