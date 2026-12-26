import BurmeseRAGCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newKey = ""
    @State private var models: [String] = []
    @State private var loading = false

    private static let privacyPolicyURL = URL(string: "https://aungthuhein.vercel.app/burmese-rag/privacy")!
    private static let supportURL = URL(string: "https://aungthuhein.vercel.app/burmese-rag/support")!

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker("Answer with", selection: $model.offline) {
                        Text("Online (API key)").tag(false)
                        Text("On this iPhone").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.isWorking)
                } header: {
                    Text("Answer with")
                }
                if model.offline {
                    OfflineModelSection()
                } else {
                Section("AI service") {
                    Picker("Provider", selection: $model.provider) {
                        ForEach(Provider.allCases) { Text($0.title).tag($0) }
                    }
                    if model.provider == .custom {
                        TextField("https://server/v1", text: $model.baseURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Section {
                    SecureField(model.apiKey.isEmpty ? "Paste your API key" : "Key saved. Paste to replace", text: $newKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Save key") { model.saveKey(newKey); newKey = "" }.disabled(newKey.isEmpty)
                    if !model.apiKey.isEmpty {
                        Button("Remove key", role: .destructive) { model.saveKey("") }
                    }
                } header: {
                    Text("API key")
                } footer: {
                    Text("Stored in the iPhone Keychain. Your provider may charge you for each question.")
                }
                Section("Model") {
                    TextField("Model name", text: $model.modelName)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(loading ? "Loading…" : "Load model list") { loadModels() }
                        .disabled(model.apiKey.isEmpty || loading)
                    if !models.isEmpty {
                        Picker("Choose", selection: $model.modelName) {
                            if !models.contains(model.modelName) { Text(model.modelName).tag(model.modelName) }
                            ForEach(models, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                }
                }
                Section {
                    Link(destination: Self.privacyPolicyURL) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: Self.supportURL) {
                        Label("Support", systemImage: "questionmark.circle")
                    }
                } header: {
                    Text("Privacy & Support")
                }
            }
            .navigationTitle("Settings")
            .onChange(of: model.provider) { models = []; newKey = "" }
            .errorAlert()
        }
    }

    private func loadModels() {
        loading = true
        let client = model.client
        Task {
            defer { loading = false }
            do { models = try await client.models() } catch { model.errorMessage = error.localizedDescription }
        }
    }
}
