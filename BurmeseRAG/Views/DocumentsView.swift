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
                ForEach(model.documents) { document in
                    VStack(alignment: .leading) {
                        Text(document.name)
                        Text("\(document.passages.count) parts").font(.caption).foregroundStyle(.secondary)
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
