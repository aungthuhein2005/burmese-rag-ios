import Foundation

public struct ChatTurn: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var question: String
    public var answer: String
    public var sources: [Passage]

    public init(id: UUID = UUID(), question: String, answer: String, sources: [Passage]) {
        self.id = id
        self.question = question
        self.answer = answer
        self.sources = sources
    }
}

public struct ChatThread: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var turns: [ChatTurn]

    public init(id: UUID = UUID(), title: String, createdAt: Date = Date(), updatedAt: Date = Date(), turns: [ChatTurn] = []) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.turns = turns
    }

    public static func title(from question: String) -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "New chat" }
        if trimmed.count <= 42 { return trimmed }
        return String(trimmed.prefix(42)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

public enum ChatStore {
    public static func load(from url: URL) -> [ChatThread] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ChatThread].self, from: data)) ?? []
    }

    public static func save(_ threads: [ChatThread], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(threads)
        try data.write(to: url, options: writingOptions)
    }

    public static func renaming(_ threads: [ChatThread], id: UUID, title: String) -> [ChatThread] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return threads }
        return threads.map { thread in
            guard thread.id == id else { return thread }
            var copy = thread
            copy.title = trimmed
            copy.updatedAt = Date()
            return copy
        }
    }

    public static func deleting(_ threads: [ChatThread], id: UUID) -> [ChatThread] {
        threads.filter { $0.id != id }
    }

    public static func sortedNewestFirst(_ threads: [ChatThread]) -> [ChatThread] {
        threads.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Keep a short window so follow-up questions still fit the model context.
    public static func recentTurns(_ turns: [ChatTurn], limit: Int = 3) -> [ChatTurn] {
        Array(turns.suffix(limit))
    }

    private static var writingOptions: Data.WritingOptions {
        #if canImport(Darwin)
        [.atomic, .completeFileProtection]
        #else
        [.atomic]
        #endif
    }
}
