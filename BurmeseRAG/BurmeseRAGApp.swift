import SwiftUI

@main
struct BurmeseRAGApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                AskView().tabItem { Label("Ask", systemImage: "bubble.left.and.text.bubble.right") }
                DocumentsView().tabItem { Label("Documents", systemImage: "doc.text") }
                SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .environment(model)
        }
    }
}
