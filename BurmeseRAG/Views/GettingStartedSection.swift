import SwiftUI

/// Shown on the Ask tab until the app can answer, so someone without an API key
/// can find the sample document and the offline "On this iPhone" option right away.
struct GettingStartedSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            if model.documents.isEmpty {
                Button {
                    model.addSample()
                } label: {
                    Label("Try a sample", systemImage: "doc.text")
                }
                .disabled(model.isWorking)
            }
            if !model.offline {
                Button {
                    model.offline = true
                } label: {
                    Label("Use “On this iPhone” (offline, no API key)", systemImage: "iphone")
                }
                .disabled(model.isWorking)
                Text("Answers are written on this iPhone by a model you download once. No account or API key needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Get started")
        }
    }
}
