import Foundation

public enum ExtractionQuality: String, Codable, Sendable {
    case good
    case lowMyanmar
    case unreadable

    public var title: String {
        switch self {
        case .good: "Readable"
        case .lowMyanmar: "Mostly non-Myanmar"
        case .unreadable: "Unreadable extraction"
        }
    }

    public var warning: String? {
        switch self {
        case .good: nil
        case .lowMyanmar:
            "This file is mostly non-Myanmar text. Search may miss Burmese questions if the PDF used a legacy font encoding."
        case .unreadable:
            "Extracted text looks unreadable. This often happens with scanned PDFs or legacy Myanmar fonts that store Burmese as Latin letters."
        }
    }
}

public enum TextRepair {
    /// Myanmar blocks used by Unicode Burmese text.
    public static func isMyanmar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1000...0x109F, 0xA9E0...0xA9FF, 0xAA60...0xAA7F: true
        default: false
        }
    }

    /// Combining marks that PDFKit often splits away from their consonant.
    private static func isMyanmarMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x102B...0x103E, 0x1056...0x1059, 0x105E...0x1060, 0x1062...0x1064,
             0x1067...0x106D, 0x1071...0x1074, 0x1082...0x108D, 0x108F,
             0x109A...0x109D, 0xAA7B...0xAA7D: true
        default: false
        }
    }

    /// Join Myanmar letters that PDFKit split with spaces or newlines, before normalization.
    public static func repairExtractedText(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            let current = scalars[i]
            if CharacterSet.whitespacesAndNewlines.contains(current) {
                var j = i
                var sawParagraphBreak = false
                var newlineCount = 0
                while j < scalars.count, CharacterSet.whitespacesAndNewlines.contains(scalars[j]) {
                    if scalars[j] == "\n" || scalars[j] == "\r" {
                        newlineCount += 1
                        if newlineCount >= 2 { sawParagraphBreak = true }
                    } else if scalars[j] != "\r" {
                        newlineCount = 0
                    }
                    j += 1
                }
                let previous = out.last
                let next = j < scalars.count ? scalars[j] : nil
                if let previous, let next, shouldJoin(previous, next) {
                    if sawParagraphBreak { out.append("\n") }
                    i = j
                    continue
                }
            }
            out.append(current)
            i += 1
        }
        return String(out)
    }

    private static func shouldJoin(_ previous: Unicode.Scalar, _ next: Unicode.Scalar) -> Bool {
        if isMyanmar(previous) && isMyanmar(next) { return true }
        if isMyanmar(previous) && isMyanmarMark(next) { return true }
        if isMyanmarMark(previous) && isMyanmar(next) { return true }
        return false
    }
}

public enum TextQuality {
    public static func myanmarRatio(_ text: String) -> Double {
        var myanmar = 0
        var counted = 0
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            counted += 1
            if TextRepair.isMyanmar(scalar) { myanmar += 1 }
        }
        return counted == 0 ? 0 : Double(myanmar) / Double(counted)
    }

    public static func assess(_ text: String, name: String = "") -> ExtractionQuality {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .unreadable }

        var counted = 0
        var suspicious = 0
        var myanmar = 0
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            counted += 1
            if TextRepair.isMyanmar(scalar) { myanmar += 1 }
            let value = scalar.value
            if value == 0xFFFD || (0xE000...0xF8FF).contains(value) || (0xF0000...0xFFFFD).contains(value)
                || CharacterSet.controlCharacters.contains(scalar) {
                suspicious += 1
            }
        }
        if counted < 12 { return .unreadable }
        if Double(suspicious) / Double(counted) > 0.2 { return .unreadable }

        let ratio = counted == 0 ? 0 : Double(myanmar) / Double(counted)
        let nameLooksBurmese = name.unicodeScalars.contains(where: TextRepair.isMyanmar)
        if looksLikeLegacyAsciiMyanmar(trimmed) { return .unreadable }
        if nameLooksBurmese && ratio < 0.2 { return .unreadable }
        if ratio < 0.35 { return .lowMyanmar }
        return .good
    }

    /// Win / Win Innwa / similar fonts store Burmese as Latin keys, so PDFKit extracts
    /// strings such as `vdkufajymwm[m r½dk;bl;As?`. Zawgyi conversion never sees them
    /// because there are no Myanmar code points.
    public static func looksLikeLegacyAsciiMyanmar(_ text: String) -> Bool {
        var counted = 0
        var myanmar = 0
        var letters = 0
        var gluedMarks = 0
        var latin1 = 0
        var previousLetter = false
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                previousLetter = false
                continue
            }
            counted += 1
            if TextRepair.isMyanmar(scalar) { myanmar += 1 }
            let value = scalar.value
            let isAsciiLetter = (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value)
            if isAsciiLetter { letters += 1 }
            if previousLetter && (scalar == ";" || scalar == "[" || scalar == "]" || scalar == "{" || scalar == "}") {
                gluedMarks += 1
            }
            if (0x80...0xFF).contains(value) { latin1 += 1 }
            previousLetter = isAsciiLetter
        }
        guard counted >= 24 else { return false }
        let myanmarRatio = Double(myanmar) / Double(counted)
        let letterRatio = Double(letters) / Double(counted)
        guard myanmarRatio < 0.15, letterRatio > 0.45 else { return false }
        let gluedRatio = Double(gluedMarks) / Double(counted)
        return gluedRatio >= 0.02 || (latin1 >= 2 && gluedMarks >= 2)
    }
}
