import BurmeseRAGCore
import Observation
import PDFKit

struct Exchange: Identifiable {
    let id = UUID()
    let question: String
    let answer: String
    let sources: [Passage]
}

@MainActor @Observable
final class AppModel {
    private(set) var documents: [Document] = []
    private(set) var exchanges: [Exchange] = []
    var isWorking = false
    var errorMessage: String?

    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider"); loadProvider() } }
    var baseURL = "" { didSet { defaults.set(baseURL, forKey: "baseURL.\(provider.rawValue)"); apiKey = Keychain.read(keyAccount) } }
    var modelName = "" { didSet { defaults.set(modelName, forKey: "model.\(provider.rawValue)") } }
    private(set) var apiKey = ""

    private let defaults = UserDefaults.standard
    private let libraryURL = URL.applicationSupportDirectory.appending(path: "library.json")

    init() {
        provider = Provider(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .openAI
        loadProvider()
        if let data = try? Data(contentsOf: libraryURL) {
            documents = (try? JSONDecoder().decode([Document].self, from: data)) ?? []
        }
    }

    private func loadProvider() {
        baseURL = defaults.string(forKey: "baseURL.\(provider.rawValue)") ?? provider.defaultBaseURL
        modelName = defaults.string(forKey: "model.\(provider.rawValue)") ?? ""
    }

    // MARK: API key and consent

    var host: String { URL(string: baseURL)?.host() ?? "" }
    /// A key belongs to one server, so changing the address never sends it somewhere else.
    private var keyAccount: String { "\(provider.rawValue)@\(host)" }
    var client: LLMClient { LLMClient(provider: provider, baseURL: baseURL, apiKey: apiKey) }
    var isReady: Bool { !apiKey.isEmpty && !modelName.isEmpty }
    var needsConsent: Bool { !defaults.bool(forKey: "consent.\(host)") }
    func grantConsent() { defaults.set(true, forKey: "consent.\(host)") }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if Keychain.save(trimmed, account: keyAccount) {
            apiKey = trimmed
        } else {
            errorMessage = "Could not save the key."
        }
    }

    // MARK: Documents

    func importFile(_ url: URL) async {
        isWorking = true
        defer { isWorking = false }
        let name = url.lastPathComponent
        let document = await Task.detached { () -> Document? in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let text = TextLoader.load(url) else { return nil }
            return Retriever.makeDocument(name: name, text: text)
        }.value
        if let document {
            documents.append(document)
            persist()
        } else {
            errorMessage = "No readable text in \(name). Scanned pages are not supported yet."
        }
    }

    func addSample() {
        let text = "ဧရာဝတီမြစ်သည် မြန်မာနိုင်ငံ၏ အရှည်ဆုံး မြစ်ဖြစ်သည်။ ပုဂံကို ၂၀၁၉ ခုနှစ်တွင် ကမ္ဘာ့အမွေအနှစ်စာရင်းသို့ ထည့်သွင်းခဲ့သည်။"
        if let document = Retriever.makeDocument(name: "Sample", text: text) {
            documents.append(document)
            persist()
        }
    }

    func delete(at offsets: IndexSet) {
        documents.remove(atOffsets: offsets)
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(documents).write(to: libraryURL, options: [.atomic, .completeFileProtection])
        } catch {
            errorMessage = "Could not save your documents."
        }
    }

    // MARK: Asking

    /// Returns true when the question was answered, so the caller can clear the field.
    func ask(_ question: String) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        let documents = documents
        let passages = await Task.detached { Retriever.search(question, in: documents) }.value
        guard !passages.isEmpty else {
            errorMessage = "Nothing in your documents matches this question. Try other words."
            return false
        }
        do {
            let answer = try await client.answer(model: modelName, question: question, passages: passages)
            exchanges.append(Exchange(question: question, answer: answer, sources: passages))
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
