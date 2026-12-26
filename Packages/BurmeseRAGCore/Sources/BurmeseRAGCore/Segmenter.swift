import Foundation

public struct Chunk: Equatable, Sendable {
    public let text: String
    public let syllableCount: Int
}

/// Rule-based Burmese syllable breaking, sentence splitting and chunking.
/// Works on UTF-16 offsets, never on Swift `Character`s, which would merge Burmese marks.
public enum Segmenter {
    private static let syllableStart = try! NSRegularExpression(pattern:
        "(?<!\\u1039)[\\u1000-\\u1021](?![\\u103A\\u1039])"
        + "|[\\u1023-\\u102A\\u103F\\u104A-\\u104F]"
        + "|(?<![\\u1040-\\u1049])[\\u1040-\\u1049]"
        + "|(?<![A-Za-z0-9])[A-Za-z0-9]")
    private static let sentenceEnd = try! NSRegularExpression(pattern: "(?<=[\\u104B!?])\\s*|\\n+")
    private static let afterComma = try! NSRegularExpression(pattern: "(?<=\\u104A)")
    private static let punctuation: Set<String> = Set(
        ["\u{104A}", "\u{104B}", "\u{104C}", "\u{104D}", "\u{104F}", "!", "?", ".", ",", ";", ":", "(", ")", "[", "]", "{", "}",
         "\"", "'", "\u{00AB}", "\u{00BB}", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "-", "\u{2013}", "\u{2014}"])

    private static func split(_ text: String, _ regex: NSRegularExpression) -> [String] {
        let ns = text as NSString
        var parts: [String] = []
        var start = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: start, length: match.range.location - start)))
            start = NSMaxRange(match.range)
        }
        parts.append(ns.substring(from: start))
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static func syllableStartMatches(in piece: String) -> [NSTextCheckingResult] {
        let ns = piece as NSString
        return syllableStart.matches(in: piece, range: NSRange(location: 0, length: ns.length))
    }

    public static func syllables(_ text: String) -> [String] {
        var out: [String] = []
        for piece in text.components(separatedBy: .whitespacesAndNewlines) where !piece.isEmpty {
            let ns = piece as NSString
            var start = 0
            for match in syllableStart.matches(in: piece, range: NSRange(location: 0, length: ns.length)) {
                let at = match.range.location
                if at > start { out.append(ns.substring(with: NSRange(location: start, length: at - start))) }
                start = at
            }
            out.append(ns.substring(from: start))
        }
        return out
    }

    public static func sentences(_ text: String) -> [String] { split(text, sentenceEnd) }

    /// Search tokens: syllable unigrams and bigrams, punctuation removed.
    public static func tokens(_ text: String) -> [String] {
        let words = syllables(text).filter { !punctuation.contains($0) }.map { $0.lowercased() }
        return words + zip(words, words.dropFirst()).map { $0 + $1 }
    }

    private static func splitLong(_ sentence: String, limit: Int) -> [String] {
        split(sentence, afterComma).flatMap { part -> [String] in
            let parts = syllables(part)
            if parts.count <= limit { return [part] }
            return stride(from: 0, to: parts.count, by: limit).map {
                parts[$0..<min($0 + limit, parts.count)].joined()
            }
        }
    }

    public static func chunks(_ text: String, maxSyllables: Int = 220, overlap: Int = 40) -> [Chunk] {
        var units: [(text: String, count: Int)] = []
        for sentence in sentences(text) {
            for piece in splitLong(sentence, limit: maxSyllables) {
                units.append((piece, syllables(piece).count))
            }
        }
        var result: [Chunk] = []
        var current: [(text: String, count: Int)] = []
        var size = 0
        func emit() {
            result.append(Chunk(text: current.map(\.text).joined(separator: " "), syllableCount: size))
        }
        for unit in units {
            if !current.isEmpty && size + unit.count > maxSyllables {
                emit()
                var tail: [(text: String, count: Int)] = []
                var tailSize = 0
                for item in current.reversed() {
                    if tailSize + item.count > overlap { break }
                    tail.insert(item, at: 0)
                    tailSize += item.count
                }
                current = tail
                size = tailSize
            }
            current.append(unit)
            size += unit.count
        }
        if !current.isEmpty { emit() }
        return result
    }
}
