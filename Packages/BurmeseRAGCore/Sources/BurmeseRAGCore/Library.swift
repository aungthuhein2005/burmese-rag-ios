import Foundation

public struct Passage: Codable, Equatable, Sendable {
    public let text: String
    public let source: String

    public init(text: String, source: String) {
        self.text = text
        self.source = source
    }
}

public struct Document: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let passages: [String]
    public let myanmarRatio: Double
    public let quality: ExtractionQuality

    public init(id: UUID, name: String, passages: [String], myanmarRatio: Double, quality: ExtractionQuality) {
        self.id = id
        self.name = name
        self.passages = passages
        self.myanmarRatio = myanmarRatio
        self.quality = quality
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        passages = try container.decode([String].self, forKey: .passages)
        let joined = passages.joined(separator: "\n")
        // Always re-score saved libraries so older imports pick up quality fixes.
        myanmarRatio = TextQuality.myanmarRatio(joined)
        quality = TextQuality.assess(joined, name: name)
    }

    public var previewPassages: [String] { Array(passages.prefix(5)) }
    public var myanmarPercent: Int { Int((myanmarRatio * 100).rounded()) }

    public var readablePassages: [String] {
        passages.filter { TextQuality.assess($0, name: name) != .unreadable }
    }

    public func reassessed() -> Document {
        let joined = passages.joined(separator: "\n")
        return Document(id: id, name: name, passages: passages,
                        myanmarRatio: TextQuality.myanmarRatio(joined),
                        quality: TextQuality.assess(joined, name: name))
    }
}

public struct BM25: Sendable {
    private let frequencies: [[String: Int]]
    private let lengths: [Int]
    private let averageLength: Double
    private let idf: [String: Double]
    private let k1 = 1.5, b = 0.75

    public init(_ documents: [[String]]) {
        frequencies = documents.map { $0.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
        lengths = documents.map(\.count)
        averageLength = documents.isEmpty ? 0 : Double(lengths.reduce(0, +)) / Double(documents.count)
        let df: [String: Int] = frequencies.reduce(into: [:]) { counts, doc in
            for key in doc.keys { counts[key, default: 0] += 1 }
        }
        let n = Double(documents.count)
        idf = df.mapValues { log(1 + (n - Double($0) + 0.5) / (Double($0) + 0.5)) }
    }

    public func scores(_ query: [String]) -> [Double] {
        zip(frequencies, lengths).map { counts, length in
            query.reduce(0.0) { total, token in
                guard let f = counts[token].map(Double.init), let weight = idf[token] else { return total }
                let denominator = f + k1 * (1 - b + b * Double(length) / (averageLength == 0 ? 1 : averageLength))
                return total + weight * f * (k1 + 1) / denominator
            }
        }
    }
}

public enum Retriever {
    public static func makeDocument(name: String, text: String) -> Document? {
        let repaired = TextRepair.repairExtractedText(text)
        let normalized = Normalizer.normalize(repaired)
        let passages = Segmenter.chunks(normalized).map(\.text)
        guard !passages.isEmpty else { return nil }
        let ratio = TextQuality.myanmarRatio(normalized)
        let quality = TextQuality.assess(normalized, name: name)
        return Document(id: UUID(), name: name, passages: passages, myanmarRatio: ratio, quality: quality)
    }

    /// Keyword search over syllables, titles, exact substrings and syllable bigrams.
    public static func search(_ question: String, in documents: [Document], limit: Int = 5,
                              history: [ChatTurn] = []) -> [Passage] {
        let query = retrievalQuery(question, history: history)
        let normalizedQuery = Normalizer.normalize(query)
        let querySyllables = contentSyllables(normalizedQuery)
        guard !querySyllables.isEmpty else { return [] }

        struct Hit {
            let passage: Passage
            let score: Double
        }

        let indexed = documents.flatMap { doc -> [(Passage, String, String)] in
            let title = searchableTitle(doc.name)
            return doc.readablePassages.map { (Passage(text: $0, source: doc.name), $0, title) }
        }
        guard !indexed.isEmpty else { return [] }

        let index = BM25(indexed.map { Segmenter.tokens($0.2 + " " + $0.1) })
        let bm25 = index.scores(Segmenter.tokens(normalizedQuery))
        let compactQuery = compact(normalizedQuery)
        let queryBigrams = Set(bigrams(querySyllables))

        var hits: [Hit] = []
        for (offset, item) in indexed.enumerated() {
            let passage = item.0
            let title = item.2
            let haystack = title + " " + passage.text
            let haystackSyllables = Set(contentSyllables(haystack))
            let matched = querySyllables.filter { haystackSyllables.contains($0) }
            let uniqueMatched = Set(matched)
            let passageBigrams = Set(bigrams(contentSyllables(haystack)))
            let bigramHits = queryBigrams.intersection(passageBigrams).count
            let exact = !compactQuery.isEmpty && (compact(passage.text).contains(compactQuery) || compact(title).contains(compactQuery))

            // A multi-syllable question must not ride on one stray shared syllable such as ပု.
            if querySyllables.count >= 2 && uniqueMatched.count <= 1 && !exact && bigramHits == 0 {
                continue
            }

            var score = bm25[offset]
            if exact { score += 12 }
            score += Double(bigramHits) * 3
            score += Double(uniqueMatched.count) * 0.4
            if compact(title).contains(compactQuery), !compactQuery.isEmpty { score += 4 }

            let strongEnough = exact || bigramHits > 0 || uniqueMatched.count >= min(2, querySyllables.count)
            guard strongEnough, score > 0 else { continue }
            hits.append(Hit(passage: passage, score: score))
        }

        return hits.sorted { $0.score > $1.score }.prefix(limit).map(\.passage)
    }

    public static func retrievalQuery(_ question: String, history: [ChatTurn]) -> String {
        let asked = Normalizer.normalize(question)
        guard isFollowUp(asked), let last = history.last else { return asked }
        let previous = Normalizer.normalize(last.question + " " + String(last.answer.prefix(240)))
        return previous + " " + asked
    }

    public static func isFollowUp(_ question: String) -> Bool {
        let asked = Normalizer.normalize(question)
        let lowered = asked.lowercased()
        let markers = ["သူက", "သူ ", "သူ့", "ဒါ", "အဲဒါ", "၎င်း", "he ", "she ", " it", "they", "that", "this"]
        if markers.contains(where: { lowered.contains($0) }) { return true }
        let syllables = contentSyllables(asked)
        let questionLike = asked.contains("လဲ") || asked.contains("လား") || asked.contains("နည်း")
            || lowered.contains("who") || lowered.contains("what") || lowered.contains("where") || asked.contains("?")
        return syllables.count <= 6 && questionLike
    }

    public static func noMatchMessage(in documents: [Document]) -> String {
        let names = documents.map(\.name)
        let searched = names.isEmpty ? "no documents" : names.joined(separator: ", ")
        var message = "Nothing in your documents matches this question. Searched: \(searched)."
        let weak = documents.filter { $0.quality != .good }
        if !weak.isEmpty {
            let listed = weak.map(\.name).joined(separator: ", ")
            message += " \(listed) looks like it has low-quality extracted text. Open it in Documents to preview the extracted passages."
        }
        let unreadable = documents.filter { $0.quality == .unreadable || $0.readablePassages.isEmpty }
        if !unreadable.isEmpty {
            let listed = unreadable.map(\.name).joined(separator: ", ")
            message += " Unreadable passages from \(listed) were left out of search."
        }
        return message
    }

    static func searchableTitle(_ name: String) -> String {
        var title = name
        if let dot = title.lastIndex(of: "."), title.distance(from: dot, to: title.endIndex) <= 5 {
            title = String(title[..<dot])
        }
        return title.replacingOccurrences(of: "_", with: "")
    }

    private static func contentSyllables(_ text: String) -> [String] {
        Segmenter.syllables(text).filter { syllable in
            syllable.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) || TextRepair.isMyanmar($0) }
        }.map { $0.lowercased() }
    }

    private static func bigrams(_ syllables: [String]) -> [String] {
        zip(syllables, syllables.dropFirst()).map { $0 + $1 }
    }

    private static func compact(_ text: String) -> String {
        Normalizer.normalize(text).unicodeScalars
            .filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(String.init)
            .joined()
            .lowercased()
    }
}
