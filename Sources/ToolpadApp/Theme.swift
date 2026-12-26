import SwiftUI
import AppKit
import CoreText

/// BuildX brand colours, light and dark.
enum BrandColor {
    static let bg = dynamic(light: 0xf3f4f1, dark: 0x0b1215)
    static let surface = dynamic(light: 0xffffff, dark: 0x121b1f)
    static let panel = dynamic(light: 0xf7f8f6, dark: 0x0f171a)
    static let border = dynamic(light: 0xe3e6e1, dark: 0x1f2c31)
    static let ink = dynamic(light: 0x0b1215, dark: 0xe6edef)
    static let body = dynamic(light: 0x2b3a3f, dark: 0xcfd9dc)
    static let muted = dynamic(light: 0x5b6b70, dark: 0x93a4aa)
    static let accent = dynamic(light: 0x0f766e, dark: 0x2dd4bf)
    static let onAccent = dynamic(light: 0xffffff, dark: 0x06201d)
    static let success = dynamic(light: 0x15803d, dark: 0x4ade80)
    static let warning = dynamic(light: 0xb45309, dark: 0xfbbf24)
    static let danger = dynamic(light: 0xb91c1c, dark: 0xf87171)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: dynamicNSColor(light: light, dark: dark))
    }

    static func dynamicNSColor(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return solid(match == .darkAqua ? dark : light)
        }
    }

    private static func solid(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xff) / 255.0,
                green: CGFloat((value >> 8) & 0xff) / 255.0,
                blue: CGFloat(value & 0xff) / 255.0,
                alpha: 1.0)
    }
}

/// The same accent and warning values as AppKit colours, for the menu bar.
enum BrandNS {
    static let accent = BrandColor.dynamicNSColor(light: 0x0f766e, dark: 0x2dd4bf)
    static let warning = BrandColor.dynamicNSColor(light: 0xb45309, dark: 0xfbbf24)
    static let ink = BrandColor.dynamicNSColor(light: 0x0b1215, dark: 0xe6edef)
    static let muted = BrandColor.dynamicNSColor(light: 0x5b6b70, dark: 0x93a4aa)

    static func openMono(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let name: String
        switch weight {
        case .medium: name = "OpenMono-Medium"
        case .semibold: name = "OpenMono-SemiBold"
        case .bold: name = "OpenMono-Bold"
        default: name = "OpenMono-Regular"
        }
        return NSFont(name: name, size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func inter(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let name: String
        switch weight {
        case .medium: name = "Inter-Regular_Medium"
        case .semibold: name = "Inter-Regular_SemiBold"
        case .bold: name = "Inter-Regular_Bold"
        default: name = "Inter-Regular"
        }
        return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
    }
}

enum BrandFont {
    enum InterWeight { case regular, medium, semibold, bold }
    enum MonoWeight { case regular, medium, semibold }

    static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
        let name: String
        switch weight {
        case .regular: name = "Inter-Regular"
        case .medium: name = "Inter-Regular_Medium"
        case .semibold: name = "Inter-Regular_SemiBold"
        case .bold: name = "Inter-Regular_Bold"
        }
        return Font.custom(name, fixedSize: size)
    }

    static func mono(_ size: CGFloat, _ weight: MonoWeight = .regular) -> Font {
        let name: String
        switch weight {
        case .regular: name = "OpenMono-Regular"
        case .medium: name = "OpenMono-Medium"
        case .semibold: name = "OpenMono-SemiBold"
        }
        return Font.custom(name, fixedSize: size)
    }
}

/// Registers the bundled Inter and Open Mono files for this process.
enum FontRegistrar {
    private static var done = false

    static func register() {
        guard !done else { return }
        done = true
        var directories: [URL] = []
        if let resources = Bundle.main.resourceURL {
            directories.append(resources.appendingPathComponent("Fonts", isDirectory: true))
        }
        directories.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Fonts", isDirectory: true))
        if let env = ProcessInfo.processInfo.environment["TOOLPAD_FONTS"] {
            directories.append(URL(fileURLWithPath: env, isDirectory: true))
        }

        let files = ["InterVariable.ttf", "OpenMono-Regular.ttf", "OpenMono-Medium.ttf", "OpenMono-SemiBold.ttf", "OpenMono-Bold.ttf"]
        for dir in directories {
            for file in files {
                let url = dir.appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: url.path) {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
            }
        }
    }
}
