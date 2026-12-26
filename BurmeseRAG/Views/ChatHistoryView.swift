import BurmeseRAGCore
import SwiftUI

struct ChatHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: ChatThread?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                if model.sortedThreads.isEmpty {
                    ContentUnavailableView("No chats yet", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Ask a question to start a chat."))
                }
                ForEach(model.sortedThreads) { thread in
                    Button {
                        model.selectThread(thread.id)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(thread.title).foregroundStyle(.primary)
                            Text(thread.updatedAt, format: .dateTime.month().day().year().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete", role: .destructive) { model.deleteThread(thread.id) }
                        Button("Rename") {
                            renaming = thread
                            renameText = thread.title
                        }
                        .tint(.indigo)
                    }
                }
                .onDelete { model.deleteThreads(at: $0) }
            }
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Chat") {
                        model.newChat()
                        dismiss()
                    }
                }
            }
            .alert("Rename chat", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("Title", text: $renameText)
                Button("Save") {
                    if let renaming { model.renameThread(renaming.id, title: renameText) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
        }
    }
}
