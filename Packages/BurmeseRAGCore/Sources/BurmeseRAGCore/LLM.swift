import Foundation

public enum Provider: String, CaseIterable, Identifiable, Codable, Sendable {
    case openAI, gemini, openRouter, claude, custom

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .openAI: "OpenAI"
        case .gemini: "Google Gemini"
        case .openRouter: "OpenRouter"
        case .claude: "Claude (Anthropic)"
        case .custom: "Custom (OpenAI-compatible)"
        }
    }
    public var defaultBaseURL: String {
        switch self {
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .claude: "https://api.anthropic.com/v1"
        case .custom: ""
        }
    }
}

public struct LLMError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
}

public enum Prompt {
    public static let system = """
    You are a helpful assistant that answers questions using only the provided context.
    The context and questions are usually in Burmese (Myanmar language).

    Rules:
    - Answer in the same language as the question, even if the context is in another language. \
    If the question is in Burmese, answer in natural, standard Burmese (Unicode).
    - Use only facts from the context. If the context does not contain the answer, say so plainly \
    (in Burmese: "ပေးထားသော စာရွက်စာတမ်းများတွင် ဤမေးခွန်း၏ အဖြေ မပါဝင်ပါ။").
    - Cite the sources you used with their bracket numbers, e.g. [1] or [2][3].
    """

    public static func user(question: String, passages: [Passage], history: [ChatTurn] = []) -> String {
        let context = passages.enumerated()
            .map { "[\($0.offset + 1)] (source: \($0.element.source))\n\($0.element.text)" }
            .joined(separator: "\n\n")
        let asked = Normalizer.normalize(question)
        // Small models follow the language of the context unless told otherwise right after the question.
        let burmese = asked.unicodeScalars.contains { (0x1000...0x109F).contains($0.value) }
        let reminder = burmese ? "" : "\n\nThe question is in English letters. Write your whole answer in English, translating from the context."
        let recent = ChatStore.recentTurns(history)
        let conversation: String
        if recent.isEmpty {
            conversation = ""
        } else {
            let lines = recent.map { turn in
                "Q: \(Normalizer.normalize(turn.question))\nA: \(turn.answer)"
            }.joined(separator: "\n\n")
            conversation = "Previous conversation:\n\(lines)\n\n"
        }
        return "\(conversation)Context:\n\(context)\n\nQuestion: \(asked)\(reminder)"
    }
}

public struct LLMClient: Sendable {
    public let provider: Provider
    public let baseURL: String
    public let apiKey: String

    public init(provider: Provider, baseURL: String, apiKey: String) {
        self.provider = provider
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func request(path: String, body: [String: Any]? = nil) throws -> URLRequest {
        let base = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        // Keys and document text must never travel unencrypted.
        guard let url = URL(string: base + path), url.scheme == "https" else {
            throw LLMError("The server address must start with https://")
        }
        guard !apiKey.isEmpty else { throw LLMError("Add your API key in Settings first.") }
        var request = URLRequest(url: url, timeoutInterval: 120)
        if provider == .claude {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            switch status {
            case 401, 403: throw LLMError("The API key was rejected. Check it in Settings.")
            case 429: throw LLMError("Rate limit or quota reached. Try again later.")
            default: throw LLMError("The AI service returned error \(status).")
            }
        }
        return data
    }

    func chatRequest(model: String, system: String, user: String) throws -> URLRequest {
        let userMessage: [String: Any] = ["role": "user", "content": user]
        if provider == .claude {
            return try request(path: "/messages", body: [
                "model": model, "max_tokens": 4096, "system": system, "messages": [userMessage],
            ])
        }
        return try request(path: "/chat/completions", body: [
            "model": model, "messages": [["role": "system", "content": system], userMessage],
        ])
    }

    static func parseReply(_ data: Data, provider: Provider) throws -> String {
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        var text: String?
        if provider == .claude {
            if json?["stop_reason"] as? String == "refusal" { throw LLMError("The model declined to answer.") }
            let blocks = json?["content"] as? [[String: Any]] ?? []
            text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        } else {
            let choices = json?["choices"] as? [[String: Any]]
            text = (choices?.first?["message"] as? [String: Any])?["content"] as? String
        }
        // Some reasoning models put their thoughts inline before </think>.
        if let end = text?.range(of: "</think>", options: .backwards) { text = String(text![end.upperBound...]) }
        let answer = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw LLMError("The AI service returned an empty answer.") }
        return answer
    }

    public func answer(model: String, question: String, passages: [Passage], history: [ChatTurn] = []) async throws -> String {
        let request = try chatRequest(model: model, system: Prompt.system,
                                      user: Prompt.user(question: question, passages: passages, history: history))
        return try Self.parseReply(try await send(request), provider: provider)
    }

    public func models() async throws -> [String] {
        let data = try await send(try request(path: provider == .claude ? "/models?limit=100" : "/models"))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = json?["data"] as? [[String: Any]] ?? []
        return list.compactMap { $0["id"] as? String }.sorted()
    }
}
