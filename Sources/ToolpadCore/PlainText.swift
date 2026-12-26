import Foundation

extension String {
    /// Titles come from other programs. Without this, one could fake a log line, send codes to a
    /// terminal or flip the direction of the text around it.
    func plainText(limit: Int = 200) -> String {
        var out = String.UnicodeScalarView()
        // One visible character can carry any number of marks, so cap those too.
        for scalar in unicodeScalars.prefix(limit * 4) {
            switch scalar.value {
            case 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: continue
            case 0x2028, 0x2029: out.append(" ")
            default: out.append(scalar.properties.generalCategory == .control ? " " : scalar)
            }
        }
        return String(String(out).prefix(limit))
    }
}
