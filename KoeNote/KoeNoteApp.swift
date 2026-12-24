import SwiftUI

@main
struct KoeNoteApp: App {
    @StateObject private var store = Store()
    @StateObject private var speech = SpeechEngine()
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("themeColor") private var themeColor = "orange"

    var body: some Scene {
        WindowGroup {
            TabView {
                MemoList()
                    .tabItem { Label("メモ", systemImage: "note.text") }
                ReadAloudView()
                    .tabItem { Label("読み上げ", systemImage: "speaker.wave.2") }
                SettingsView()
                    .tabItem { Label("設定", systemImage: "gearshape") }
            }
            .tint((ThemeColor(rawValue: themeColor) ?? .orange).color)
            .preferredColorScheme(Appearance.colorScheme(appearance))
            .environmentObject(store)
            .environmentObject(speech)
            .onAppear { speech.start() }
            .alert("録音を復旧しますか？", isPresented: recoveryPresented) {
                Button("復旧する") { store.acceptRecovery() }
                Button("破棄する", role: .destructive) { store.discardRecovery() }
            } message: {
                Text("保存が終わる前に終了した録音があります。")
            }
        }
    }

    private var recoveryPresented: Binding<Bool> {
        Binding(
            get: { store.recoveryMemo != nil },
            set: { _ in }
        )
    }
}
