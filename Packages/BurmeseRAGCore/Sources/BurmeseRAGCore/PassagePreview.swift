import Foundation

/// Display helpers for source passages. Retrieval and saved chats keep the full text.
public enum PassagePreview {
    /// About three caption lines on a phone.
    public static let collapsedSyllableLimit = 36

    public static func needsExpansion(_ text: String, limit: Int = collapsedSyllableLimit) -> Bool {
        Segmenter.syllables(text).count > limit
    }

    /// Short preview cut on Burmese syllable boundaries, never inside a syllable.
    public static func collapsed(_ text: String, limit: Int = collapsedSyllableLimit) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ranges = syllableUTF16Ranges(trimmed)
        guard ranges.count > limit else { return trimmed }
        let end = NSMaxRange(ranges[limit - 1])
        let ns = trimmed as NSString
        let preview = ns.substring(to: end).trimmingCharacters(in: .whitespacesAndNewlines)
        return preview + "…"
    }

    /// UTF-16 ranges of syllables in `text`, matching `Segmenter.syllables`.
    static func syllableUTF16Ranges(_ text: String) -> [NSRange] {
        let ns = text as NSString
        var ranges: [NSRange] = []
        var pieceStart = 0
        while pieceStart < ns.length {
            while pieceStart < ns.length, isWhitespace(ns.character(at: pieceStart)) {
                pieceStart += 1
            }
            guard pieceStart < ns.length else { break }
            var pieceEnd = pieceStart
            while pieceEnd < ns.length, !isWhitespace(ns.character(at: pieceEnd)) {
                pieceEnd += 1
            }
            let piece = ns.substring(with: NSRange(location: pieceStart, length: pieceEnd - pieceStart))
            let pieceNS = piece as NSString
            var start = 0
            for match in Segmenter.syllableStartMatches(in: piece) {
                let at = match.range.location
                if at > start {
                    ranges.append(NSRange(location: pieceStart + start, length: at - start))
                }
                start = at
            }
            if start < pieceNS.length {
                ranges.append(NSRange(location: pieceStart + start, length: pieceNS.length - start))
            }
            pieceStart = pieceEnd
        }
        return ranges
    }

    private static func isWhitespace(_ utf16: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(utf16) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }
}
