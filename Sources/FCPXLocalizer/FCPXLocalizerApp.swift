import SwiftUI

@main
struct FCPXLocalizerApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup("FCPX 汉化") {
            RootView()
                .environmentObject(store)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("汉化") {
                Button("重新扫描") { store.scan() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(store.isBusy)
                Button("AI 翻译") { store.translate() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(store.isBusy)
                Divider()
                Button("AI 设置") { store.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
