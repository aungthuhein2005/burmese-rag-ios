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
        let passages = Segmenter.chunks(Normalizer.normalize(text)).map(\.text)
        return passages.isEmpty ? nil : Document(id: UUID(), name: name, passages: passages)
    }

    /// Keyword search over syllables. Only passages sharing something with the question are returned.
    public static func search(_ question: String, in documents: [Document], limit: Int = 5) -> [Passage] {
        let all = documents.flatMap { doc in doc.passages.map { Passage(text: $0, source: doc.name) } }
        let index = BM25(all.map { Segmenter.tokens($0.text) })
        let scores = index.scores(Segmenter.tokens(Normalizer.normalize(question)))
        return zip(all, scores)
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }
}
