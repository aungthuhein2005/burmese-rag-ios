import SwiftUI

struct OfflineModelSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        let store = model.models
        Section {
            switch store.state {
            case .missing:
                Button("Download \(ModelStore.name) (3.1 GB)") { confirming = true }
            case .downloading(let fraction):
                ProgressView(value: fraction) { Text("Downloading… \(Int(fraction * 100))%") }
                Button("Cancel download", role: .cancel) { store.cancel() }
            case .verifying:
                ProgressView("Checking the download…")
            case .ready:
                Label("\(ModelStore.name) is ready", systemImage: "checkmark.circle.fill")
                Button("Delete model", role: .destructive) { model.deleteModel() }.disabled(model.isWorking)
            }
            if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
        } header: {
            Text("Offline model")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if store.deviceIsLikelyTooSmall {
                    Text("This iPhone may not have enough memory for the offline model. Online answers are recommended.")
                        .foregroundStyle(.orange)
                }
                Text("Answering offline sends nothing from your chats or documents. If you later ask an online question in the same chat, up to three recent questions and answers are sent too. Offline answers are slower and can be wrong. Gemma 4 by Google, Apache 2.0 license.")
            }
        }
        .confirmationDialog("Download 3.1 GB?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Download on Wi-Fi") { store.download() }
        } message: {
            Text("The model is downloaded once from huggingface.co.")
        }
    }
}
