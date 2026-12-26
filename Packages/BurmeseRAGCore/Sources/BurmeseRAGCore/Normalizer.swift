import Foundation

public enum Normalizer {
    static let zawgyiThreshold = 0.95
    private static let zeroWidth: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}"]

    /// ICU's Zawgyi-to-Unicode transform. Returns nil if this OS does not provide it.
    public static func zawgyiToUnicode(_ text: String) -> String? {
        let buffer = NSMutableString(string: text)
        let ok = CFStringTransform(buffer as CFMutableString, nil, "Zawgyi-my" as CFString, false)
        return ok ? buffer as String : nil
    }

    /// Zawgyi -> Unicode (per paragraph), NFC, strip zero-width characters, tidy spaces.
    public static func normalize(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n")
        let paragraphs = unified.components(separatedBy: "\n").map { paragraph -> String in
            guard ZawgyiDetector.shared.probability(paragraph) > zawgyiThreshold else { return paragraph }
            return zawgyiToUnicode(paragraph) ?? paragraph
        }
        let composed = paragraphs.joined(separator: "\n").precomposedStringWithCanonicalMapping
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: composed.unicodeScalars.filter { !zeroWidth.contains($0) })
        return String(scalars)
            .replacingOccurrences(of: "[ \\t\u{00A0}]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
