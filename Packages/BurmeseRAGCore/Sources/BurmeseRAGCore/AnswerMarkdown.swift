import Foundation

/// One run of answer text after Markdown markers are removed.
public struct AnswerSpan: Equatable, Sendable {
    public var text: String
    public var isBold: Bool

    public init(text: String, isBold: Bool) {
        self.text = text
        self.isBold = isBold
    }
}

/// A paragraph or list item in a rendered answer.
public struct AnswerBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph
        case bullet(level: Int)
        case numbered(level: Int, number: Int)
    }

    public var kind: Kind
    public var spans: [AnswerSpan]

    public init(kind: Kind, spans: [AnswerSpan]) {
        self.kind = kind
        self.spans = spans
    }

    public var plainText: String { spans.map(\.text).joined() }

    public var isListItem: Bool {
        switch kind {
        case .paragraph: false
        case .bullet, .numbered: true
        }
    }
}

/// Turns model Markdown into display blocks. Stored answers stay unchanged.
/// Bold uses paired `**` markers and does not apply CommonMark flanking rules,
/// so Burmese letters and punctuation next to `**` still close the span.
public enum AnswerMarkdown {
    public static func parse(_ source: String) -> [AnswerBlock] {
        let lines = normalizeNewlines(source).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [AnswerBlock] = []
        var index = 0
        while index < lines.count {
            if isBlank(lines[index]) {
                index += 1
                continue
            }
            if listMarker(in: lines[index]) != nil {
                let (items, next) = collectList(lines, from: index)
                blocks.append(contentsOf: items)
                index = next
                continue
            }
            var paragraph = [lines[index]]
            index += 1
            while index < lines.count, !isBlank(lines[index]), listMarker(in: lines[index]) == nil {
                paragraph.append(lines[index])
                index += 1
            }
            blocks.append(AnswerBlock(kind: .paragraph, spans: parseInline(paragraph.joined(separator: "\n"))))
        }
        return blocks
    }

    /// Visible text with list markers turned into bullets or numbers. Balanced `**` is removed.
    public static func displayText(_ source: String) -> String {
        let blocks = parse(source)
        var result = ""
        for (offset, block) in blocks.enumerated() {
            if offset > 0 {
                result += separator(between: blocks[offset - 1], and: block)
            }
            result += plainLine(for: block)
        }
        return result
    }

    /// Bullet, number, or empty prefix for a parsed block.
    public static func prefix(for kind: AnswerBlock.Kind) -> String {
        switch kind {
        case .paragraph:
            return ""
        case .bullet(let level):
            return String(repeating: "    ", count: level) + "• "
        case .numbered(let level, let number):
            return String(repeating: "    ", count: level) + "\(number). "
        }
    }

    public static func separator(between previous: AnswerBlock, and next: AnswerBlock) -> String {
        previous.isListItem && next.isListItem ? "\n" : "\n\n"
    }

    // MARK: Blocks

    private static func collectList(_ lines: [String], from start: Int) -> ([AnswerBlock], Int) {
        var rawItems: [(indent: Int, kind: ListKind, lines: [String])] = []
        var index = start
        while index < lines.count {
            if isBlank(lines[index]) { break }
            if let marker = listMarker(in: lines[index]) {
                rawItems.append((marker.indent, marker.kind, [marker.content]))
                index += 1
                continue
            }
            guard !rawItems.isEmpty else { break }
            rawItems[rawItems.count - 1].lines.append(lines[index])
            index += 1
        }

        var indentStack: [Int] = []
        let blocks = rawItems.map { item -> AnswerBlock in
            while let last = indentStack.last, item.indent < last {
                indentStack.removeLast()
            }
            if indentStack.last != item.indent {
                indentStack.append(item.indent)
            }
            let level = max(0, indentStack.count - 1)
            let kind: AnswerBlock.Kind
            switch item.kind {
            case .bullet: kind = .bullet(level: level)
            case .numbered(let number): kind = .numbered(level: level, number: number)
            }
            return AnswerBlock(kind: kind, spans: parseInline(item.lines.joined(separator: "\n")))
        }
        return (blocks, index)
    }

    private enum ListKind {
        case bullet
        case numbered(Int)
    }

    private static func listMarker(in line: String) -> (indent: Int, kind: ListKind, content: String)? {
        var index = line.startIndex
        var indent = 0
        while index < line.endIndex {
            let character = line[index]
            if character == " " {
                indent += 1
            } else if character == "\t" {
                indent += 4
            } else {
                break
            }
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }
        let rest = line[index...]

        if let first = rest.first, first == "*" || first == "-" || first == "+" {
            let afterMarker = rest.index(after: rest.startIndex)
            guard afterMarker < rest.endIndex, isSpace(rest[afterMarker]) else { return nil }
            return (indent, .bullet, String(skipSpaces(rest[afterMarker...])))
        }

        var digitsEnd = rest.startIndex
        while digitsEnd < rest.endIndex, isASCIIDigit(rest[digitsEnd]) {
            digitsEnd = rest.index(after: digitsEnd)
        }
        guard digitsEnd > rest.startIndex, digitsEnd < rest.endIndex else { return nil }
        let punctuation = rest[digitsEnd]
        guard punctuation == "." || punctuation == ")" else { return nil }
        let afterPunctuation = rest.index(after: digitsEnd)
        guard afterPunctuation < rest.endIndex, isSpace(rest[afterPunctuation]) else { return nil }
        let number = Int(rest[rest.startIndex..<digitsEnd]) ?? 1
        return (indent, .numbered(number), String(skipSpaces(rest[afterPunctuation...])))
    }

    // MARK: Inline bold

    /// Pair `**` without CommonMark flanking. An unmatched opener stays in the text.
    static func parseInline(_ text: String) -> [AnswerSpan] {
        var spans: [AnswerSpan] = []
        var cursor = text.startIndex
        var bold = false
        var buffer = ""

        func flush() {
            guard !buffer.isEmpty else { return }
            if let last = spans.indices.last, spans[last].isBold == bold {
                spans[last].text += buffer
            } else {
                spans.append(AnswerSpan(text: buffer, isBold: bold))
            }
            buffer = ""
        }

        while cursor < text.endIndex {
            if text[cursor...].hasPrefix("**") {
                let afterMarker = text.index(cursor, offsetBy: 2)
                if bold {
                    flush()
                    bold = false
                    cursor = afterMarker
                    continue
                }
                if closingMarker(in: text, from: afterMarker) != nil {
                    flush()
                    bold = true
                    cursor = afterMarker
                    continue
                }
                buffer += "**"
                cursor = afterMarker
                continue
            }
            buffer.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        flush()
        return spans
    }

    private static func closingMarker(in text: String, from start: String.Index) -> String.Index? {
        text.range(of: "**", range: start..<text.endIndex)?.lowerBound
    }

    // MARK: Rendering

    private static func plainLine(for block: AnswerBlock) -> String {
        prefix(for: block.kind) + block.plainText
    }

    // MARK: Helpers

    private static func normalizeNewlines(_ source: String) -> String {
        source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isSpace(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        character >= "0" && character <= "9"
    }

    private static func skipSpaces(_ text: Substring) -> Substring {
        var index = text.startIndex
        while index < text.endIndex, isSpace(text[index]) {
            index = text.index(after: index)
        }
        return text[index...]
    }
}
