import SwiftUI

struct AskView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var askingConsent = false

    private var canSend: Bool {
        model.isReady && !model.documents.isEmpty && !model.isWorking
            && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                if model.exchanges.isEmpty {
                    ContentUnavailableView(
                        "Ask your documents",
                        systemImage: "text.magnifyingglass",
                        description: Text(model.documents.isEmpty ? "First add a document in the Documents tab."
                                          : model.isReady ? "Ask in Burmese or English."
                                          : "Add your API key and pick a model in Settings."))
                }
                ForEach(model.exchanges) { exchange in
                    Section(exchange.question) {
                        Text(exchange.answer).textSelection(.enabled)
                        DisclosureGroup("Sources") {
                            ForEach(Array(exchange.sources.enumerated()), id: \.offset) { index, passage in
                                VStack(alignment: .leading) {
                                    Text("[\(index + 1)] \(passage.source)").font(.caption.bold())
                                    Text(passage.text).font(.caption)
                                }
                            }
                        }
                    }
                }
                if model.isWorking { ProgressView() }
            }
            .navigationTitle("Burmese RAG")
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Your question", text: $question, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button("Send", systemImage: "arrow.up.circle.fill") {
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
                Text("Your question and the matching parts of your documents will be sent to \(model.host) (\(model.provider.title)) using your API key, to write the answer.")
            }
            .errorAlert()
        }
    }

    private func send() {
        let text = question
        Task { if await model.ask(text) { question = "" } }
    }
}
