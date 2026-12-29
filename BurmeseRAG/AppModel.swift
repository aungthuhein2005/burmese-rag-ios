import BurmeseRAGCore
import Foundation
import LocalLLM
import Observation

@MainActor @Observable
final class AppModel {
    private(set) var documents: [Document] = []
    private(set) var threads: [ChatThread] = []
    private(set) var activeThreadID: UUID?
    var isWorking = false
    var errorMessage: String?
    var importWarning: String?
    let models = ModelStore()
    var offline: Bool { didSet { defaults.set(offline, forKey: "offline"); if !offline { localModel = nil } } }
    /// Text of the offline answer while it is being written.
    private(set) var draft = ""
    private var localModel: LocalModel?

    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider"); loadProvider() } }
    var baseURL = "" { didSet { defaults.set(baseURL, forKey: "baseURL.\(provider.rawValue)"); apiKey = Keychain.read(keyAccount) } }
    var modelName = "" { didSet { defaults.set(modelName, forKey: "model.\(provider.rawValue)") } }
    private(set) var apiKey = ""

    private let defaults = UserDefaults.standard
    private let libraryURL = URL.applicationSupportDirectory.appending(path: "library.json")
    private let chatsURL = URL.applicationSupportDirectory.appending(path: "chats.json")

    var exchanges: [ChatTurn] { activeThread?.turns ?? [] }
    var sortedThreads: [ChatThread] { ChatStore.sortedNewestFirst(threads) }
    private var activeThread: ChatThread? { threads.first { $0.id == activeThreadID } }

    init() {
        provider = Provider(rawValue: UserDefaults.standard.string(forKey: "provider") ?? "") ?? .openAI
        offline = UserDefaults.standard.bool(forKey: "offline")
        loadProvider()
        var loadedDocuments: [Document] = []
        if let data = try? Data(contentsOf: libraryURL) {
            loadedDocuments = (try? JSONDecoder().decode([Document].self, from: data)) ?? []
            documents = loadedDocuments.map { $0.reassessed() }
        }
        threads = ChatStore.load(from: chatsURL)
        if let saved = defaults.string(forKey: "activeThreadID"), let id = UUID(uuidString: saved),
           threads.contains(where: { $0.id == id }) {
            activeThreadID = id
        } else {
            activeThreadID = ChatStore.sortedNewestFirst(threads).first?.id
        }
        if documents != loadedDocuments { persist() }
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
    var isReady: Bool { offline ? models.state == .ready : !apiKey.isEmpty && !modelName.isEmpty }
    var needsConsent: Bool { !offline && !OnlineConsent.isGranted(forHost: host, in: defaults) }
    func grantConsent() { OnlineConsent.grant(forHost: host, in: defaults) }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if Keychain.save(trimmed, account: keyAccount) {
            apiKey = trimmed
        } else {
            errorMessage = "Could not save the key."
        }
    }

    // MARK: Offline model

    func deleteModel() {
        localModel = nil
        models.delete()
    }

    private func answerOffline(_ question: String, _ passages: [Passage], history: [ChatTurn]) async throws -> (String, [Passage]) {
        let model: LocalModel
        if let localModel {
            model = localModel
        } else {
            let path = ModelStore.file.path
            model = try await Task.detached { try LocalModel(path: path) }.value
            localModel = model
        }
        // Drop the weakest passages until the prompt fits.
        var used = Array(passages.prefix(4))
        var recent = ChatStore.recentTurns(history)
        while used.count > 1, !(await model.fits(system: Prompt.system, user: Prompt.user(question: question, passages: used, history: recent))) {
            used.removeLast()
        }
        while !recent.isEmpty, !(await model.fits(system: Prompt.system, user: Prompt.user(question: question, passages: used, history: recent))) {
            recent.removeFirst()
        }
        defer { draft = "" }
        let answer = try await model.generate(system: Prompt.system, user: Prompt.user(question: question, passages: used, history: recent)) { text in
            Task { @MainActor [weak self] in if self?.isWorking == true { self?.draft = text } }
        }
        return (answer, used)
    }

    // MARK: Documents

    func importFile(_ url: URL) async {
        isWorking = true
        defer { isWorking = false }
        importWarning = nil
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
            if let warning = document.quality.warning {
                importWarning = "\(document.name): \(warning) Myanmar characters: \(document.myanmarPercent)%."
            }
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

    // MARK: Chats

    func newChat() {
        if let current = activeThread, current.turns.isEmpty { return }
        let thread = ChatThread(title: "New chat")
        threads.append(thread)
        activeThreadID = thread.id
        persistChats()
    }

    func selectThread(_ id: UUID) {
        guard threads.contains(where: { $0.id == id }) else { return }
        activeThreadID = id
        defaults.set(id.uuidString, forKey: "activeThreadID")
    }

    func renameThread(_ id: UUID, title: String) {
        threads = ChatStore.renaming(threads, id: id, title: title)
        persistChats()
    }

    func deleteThread(_ id: UUID) {
        threads = ChatStore.deleting(threads, id: id)
        if activeThreadID == id {
            activeThreadID = ChatStore.sortedNewestFirst(threads).first?.id
        }
        persistChats()
    }

    func deleteThreads(at offsets: IndexSet) {
        let ordered = sortedThreads
        for index in offsets { deleteThread(ordered[index].id) }
    }

    private func persistChats() {
        do {
            try ChatStore.save(threads, to: chatsURL)
            if let activeThreadID {
                defaults.set(activeThreadID.uuidString, forKey: "activeThreadID")
            } else {
                defaults.removeObject(forKey: "activeThreadID")
            }
        } catch {
            errorMessage = "Could not save your chats."
        }
    }

    private func ensureThread(for question: String) -> Int {
        if let activeThreadID, let index = threads.firstIndex(where: { $0.id == activeThreadID }) {
            if threads[index].turns.isEmpty {
                threads[index].title = ChatThread.title(from: question)
            }
            return index
        }
        let thread = ChatThread(title: ChatThread.title(from: question))
        threads.append(thread)
        activeThreadID = thread.id
        return threads.count - 1
    }

    // MARK: Asking

    /// Returns true when the question was answered, so the caller can clear the field.
    func ask(_ question: String) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        let documents = documents
        let history = ChatStore.recentTurns(exchanges)
        let passages = await Task.detached { Retriever.search(question, in: documents, history: history) }.value
        guard !passages.isEmpty else {
            errorMessage = Retriever.noMatchMessage(in: documents)
            return false
        }
        do {
            let answer: String
            var used = passages
            if offline {
                (answer, used) = try await answerOffline(question, passages, history: history)
            } else {
                answer = try await client.answer(model: modelName, question: question, passages: passages, history: history)
            }
            let index = ensureThread(for: question)
            threads[index].turns.append(ChatTurn(question: question, answer: answer, sources: used))
            threads[index].updatedAt = Date()
            persistChats()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

