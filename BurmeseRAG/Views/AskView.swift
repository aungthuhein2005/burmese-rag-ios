import BurmeseRAGCore
import SwiftUI

struct AskView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var askingConsent = false
    @State private var showingHistory = false
    @State private var task: Task<Void, Never>?
    @FocusState private var questionFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var canSend: Bool {
        model.isReady && !model.documents.isEmpty && !model.isWorking
            && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                if model.exchanges.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "Ask your documents",
                            systemImage: "text.magnifyingglass",
                            description: Text(model.documents.isEmpty ? "Start with the sample below, or add a file in the Documents tab."
                                              : model.isReady ? "Ask in Burmese or English."
                                              : model.offline ? "Download the offline model below."
                                              : "No API key? Use “On this iPhone” below, or add your API key in Settings."))
                    }
                    if !model.isReady || model.documents.isEmpty {
                        if model.documents.isEmpty || !model.offline { GettingStartedSection() }
                        if model.offline { OfflineModelSection() }
                    }
                }
                ForEach(model.exchanges) { exchange in
                    Section(exchange.question) {
                        AnswerText(markdown: exchange.answer)
                        DisclosureGroup("Sources") {
                            ForEach(Array(exchange.sources.enumerated()), id: \.offset) { index, passage in
                                SourcePassageView(index: index, passage: passage)
                            }
                        }
                    }
                }
                if model.isWorking {
                    if !model.draft.isEmpty { AnswerText(markdown: model.draft) }
                    HStack {
                        ProgressView()
                        if model.offline { Text("Answering on this iPhone…").foregroundStyle(.secondary) }
                        Spacer()
                        Button("Stop") { task?.cancel() }.buttonStyle(.borderless)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
            .navigationTitle("Burmese RAG")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("History", systemImage: "clock.arrow.circlepath") { showingHistory = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Chat", systemImage: "square.and.pencil") { model.newChat() }
                        .disabled(model.isWorking)
                }
            }
            .sheet(isPresented: $showingHistory) { ChatHistoryView() }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Your question", text: $question, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                        .focused($questionFocused)
                    Button("Send", systemImage: "arrow.up.circle.fill") {
                        dismissKeyboard()
                        if model.needsConsent { askingConsent = true } else { send() }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .disabled(!canSend)
                }
                .padding()
                .background(.bar)
            }
            .alert("Send to \(model.host)?", isPresented: $askingConsent) {
                Button("Allow") { model.grantConsent(); send() }
                Button("Don't Allow", role: .cancel) {}
            } message: {
                Text("Your question and the matching parts of your documents will be sent to \(model.host) (\(model.provider.title)) using your API key, to write the answer. If this chat already has questions and answers, up to three of the most recent ones will also be sent, including any answered offline.")
            }
            // iOS does not allow this much work in the background.
            .onChange(of: scenePhase) { if scenePhase == .background && model.offline { task?.cancel() } }
            .onChange(of: model.isWorking) { _, working in
                if working { dismissKeyboard() }
            }
            .errorAlert()
        }
    }

    private func send() {
        dismissKeyboard()
        let text = question
        task = Task { if await model.ask(text) { question = "" } }
    }

    private func dismissKeyboard() {
        questionFocused = false
    }
}

/// Renders stored or streaming answer Markdown. The saved answer string is left unchanged.
private struct AnswerText: View {
    let markdown: String

    var body: some View {
        Text(attributedAnswer(markdown))
            .textSelection(.enabled)
    }
}

private func attributedAnswer(_ markdown: String) -> AttributedString {
    let blocks = AnswerMarkdown.parse(markdown)
    var result = AttributedString()
    for (offset, block) in blocks.enumerated() {
        if offset > 0 {
            result += AttributedString(AnswerMarkdown.separator(between: blocks[offset - 1], and: block))
        }
        result += AttributedString(AnswerMarkdown.prefix(for: block.kind))
        for span in block.spans {
            var piece = AttributedString(span.text)
            if span.isBold {
                piece.inlinePresentationIntent = .stronglyEmphasized
            }
            result += piece
        }
    }
    return result
}

private struct SourcePassageView: View {
    let index: Int
    let passage: Passage
    @State private var expanded = false

    var body: some View {
        let quality = TextQuality.assess(passage.text, name: passage.source)
        VStack(alignment: .leading, spacing: 6) {
            Text("[\(index + 1)] \(passage.source)").font(.caption.bold())
            if quality != .good, let warning = quality.warning {
                Text(warning).font(.caption2).foregroundStyle(.orange)
            }
            Text(expanded ? passage.text : PassagePreview.collapsed(passage.text))
                .font(.caption)
                .lineLimit(expanded ? nil : 3)
                .textSelection(.enabled)
            if PassagePreview.needsExpansion(passage.text) {
                Button(expanded ? "Show less" : "Show more") { expanded.toggle() }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
        }
    }
}
