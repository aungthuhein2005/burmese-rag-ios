import BurmeseRAGCore
import SwiftUI

struct DocumentsView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                if model.documents.isEmpty {
                    ContentUnavailableView("No documents", systemImage: "doc.badge.plus",
                                           description: Text("Add a PDF, text, Markdown or web page file."))
                    Button("Try a sample") { model.addSample() }
                }
                if let warning = model.importWarning {
                    Section {
                        Text(warning).foregroundStyle(.orange)
                    }
                }
                ForEach(model.documents) { document in
                    NavigationLink {
                        DocumentDetailView(document: document)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(document.name)
                            Text("\(document.passages.count) parts · \(document.myanmarPercent)% Myanmar")
                                .font(.caption).foregroundStyle(.secondary)
                            if document.quality != .good {
                                Text(document.quality.title).font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .onDelete { model.delete(at: $0) }
                if model.isWorking { ProgressView() }
            }
            .navigationTitle("Documents")
            .toolbar {
                Button("Add", systemImage: "plus") { picking = true }.disabled(model.isWorking)
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: TextLoader.types) { result in
                if case .success(let url) = result { Task { await model.importFile(url) } }
            }
            .errorAlert()
        }
    }
}

struct DocumentDetailView: View {
    let document: Document

    var body: some View {
        List {
            Section("Extraction quality") {
                LabeledContent("Chunks", value: "\(document.passages.count)")
                LabeledContent("Myanmar characters", value: "\(document.myanmarPercent)%")
                LabeledContent("Status", value: document.quality.title)
                if let warning = document.quality.warning {
                    Text(warning).foregroundStyle(.orange)
                }
            }
            Section("First extracted passages") {
                if document.previewPassages.isEmpty {
                    Text("No extracted passages.").foregroundStyle(.secondary)
                }
                ForEach(Array(document.previewPassages.enumerated()), id: \.offset) { index, passage in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Passage \(index + 1)").font(.caption.bold()).foregroundStyle(.secondary)
                        Text(passage).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle(document.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
