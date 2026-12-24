import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var service = TranscriptionService.shared
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("themeColor") private var themeColor = "orange"
    @AppStorage("whisperModel") private var whisperModel = WhisperModel.small.rawValue
    @AppStorage("language") private var language = "auto"
    @AppStorage("diarize") private var diarize = true
    @State private var confirmingDeleteAll = false
    @State private var showingRestore = false
    @State private var pendingRestoreURL: URL?
    @State private var shareURL: URL?
    @State private var errorText: String?
    @State private var noticeText: String?
    @State private var deletingModel: WhisperModel?
    @State private var confirmingDeleteSpeaker = false

    private var selectedModel: WhisperModel {
        WhisperModel(rawValue: whisperModel) ?? .small
    }

    private var memoryGB: Double {
        Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    }

    private var recommendedModel: WhisperModel {
        if memoryGB >= 7 { return .large }
        if memoryGB >= 3.5 { return .small }
        if memoryGB >= 2.5 { return .base }
        return .tiny
    }

    private var downloading: Bool {
        service.modelState.contains("ダウンロード中") || service.speakerState.contains("ダウンロード中")
    }

    var body: some View {
        NavigationStack {
            Form {
                transcriptionSection
                modelSection
                dataSection
                appearanceSection
                aboutSection
            }
            .contentMargins(.bottom, TabBarLayout.contentBottomMargin, for: .scrollContent)
            .navigationTitle("設定")
        }
        .sheet(isPresented: $showingRestore) {
            DocumentPicker(
                contentTypes: [.data],
                allowsMultipleSelection: false,
                onPick: { urls in
                    showingRestore = false
                    pendingRestoreURL = urls.first
                },
                onError: {
                    showingRestore = false
                    errorText = "バックアップファイルを選べませんでした。"
                }
            )
            .ignoresSafeArea()
        }
        .confirmationDialog(
            "バックアップから復元しますか？",
            isPresented: Binding(get: { pendingRestoreURL != nil }, set: { if !$0 { pendingRestoreURL = nil } }),
            titleVisibility: .visible
        ) {
            Button("復元する") { restore() }
            Button("キャンセル", role: .cancel) { pendingRestoreURL = nil }
        } message: {
            Text("バックアップのメモが追加されます。")
        }
        .confirmationDialog(
            "すべてのメモを削除しますか？",
            isPresented: $confirmingDeleteAll,
            titleVisibility: .visible
        ) {
            Button("すべて削除", role: .destructive) { store.deleteAllMemos() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("すべての音声と文字起こしが削除されます。取り消せません。")
        }
        .confirmationDialog(
            "モデルを削除しますか？",
            isPresented: Binding(get: { deletingModel != nil }, set: { if !$0 { deletingModel = nil } }),
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) {
                if let model = deletingModel { service.deleteModel(model) }
                deletingModel = nil
            }
            Button("キャンセル", role: .cancel) { deletingModel = nil }
        } message: {
            Text("メモは消えません。")
        }
        .confirmationDialog(
            "話者識別モデルを削除しますか？",
            isPresented: $confirmingDeleteSpeaker,
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) { service.deleteSpeakerModel() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("メモは消えません。")
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL { ShareSheet(items: [shareURL]) }
        }
        .alert("エラー", isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) {
            Button("閉じる", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .alert("完了", isPresented: Binding(
            get: { noticeText != nil }, set: { if !$0 { noticeText = nil } }
        )) {
            Button("閉じる", role: .cancel) { noticeText = nil }
        } message: {
            Text(noticeText ?? "")
        }
    }

    private var transcriptionSection: some View {
        Section("文字起こし") {
            Picker("モデル", selection: $whisperModel) {
                ForEach(WhisperModel.allCases) { model in
                    Text(model.displayName).tag(model.rawValue)
                }
            }
            Picker("認識言語", selection: $language) {
                Text("自動判定").tag("auto")
                Text("日本語").tag("ja")
                Text("英語").tag("en")
                Text("中国語").tag("zh")
                Text("韓国語").tag("ko")
                Text("フランス語").tag("fr")
                Text("ドイツ語").tag("de")
                Text("スペイン語").tag("es")
            }
            Toggle("話者識別", isOn: $diarize)
            if !service.isModelDownloaded(selectedModel) {
                Button {
                    Task { await service.downloadModel(selectedModel) }
                } label: {
                    Label("\(selectedModel.displayName)をダウンロード", systemImage: "arrow.down.circle")
                        .lineLimit(1)
                }
                .disabled(downloading)
            }
            if diarize && !service.isSpeakerDownloaded {
                Button {
                    Task { await service.downloadSpeakerModel() }
                } label: {
                    Label("話者識別モデルをダウンロード", systemImage: "arrow.down.circle")
                        .lineLimit(1)
                }
                .disabled(downloading)
            }
        }
    }

    private var modelSection: some View {
        Section {
            ForEach(WhisperModel.allCases) { model in
                modelRow(model)
            }
            speakerRow
        } header: {
            Text("モデル管理")
        } footer: {
            Text("メモリ約\(String(format: "%.0f", memoryGB))GB。おすすめは「\(recommendedModel.displayName)」。")
        }
    }

    private func modelRow(_ model: WhisperModel) -> some View {
        let downloaded = service.isModelDownloaded(model)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.displayName).font(.body.weight(.medium)).lineLimit(1)
                if model == recommendedModel {
                    Text("推奨")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.themeAccent, in: Capsule())
                }
                Spacer()
                if downloaded {
                    Button("削除", role: .destructive) { deletingModel = model }
                        .font(.subheadline)
                } else {
                    Button("入手") {
                        Task { await service.downloadModel(model) }
                    }
                    .font(.subheadline)
                    .disabled(downloading)
                }
            }
            Text("\(model.languages)言語対応 ・ 約\(model.sizeMB)MB ・ \(downloaded ? "ダウンロード済み（\(Format.bytes(service.modelBytes(model)))）" : "未ダウンロード")")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.note.isEmpty {
                Text(model.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if service.modelState.contains("ダウンロード中") {
                Text(service.modelState)
                    .font(.caption)
                    .foregroundStyle(Color.themeAccent)
            }
        }
        .padding(.vertical, 2)
    }

    private var speakerRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("話者識別モデル").font(.body.weight(.medium))
                Spacer()
                if service.isSpeakerDownloaded {
                    Button("削除", role: .destructive) { confirmingDeleteSpeaker = true }
                        .font(.subheadline)
                } else {
                    Button("入手") {
                        Task { await service.downloadSpeakerModel() }
                    }
                    .font(.subheadline)
                    .disabled(downloading)
                }
            }
            Text(service.isSpeakerDownloaded
                ? "ダウンロード済み（\(Format.bytes(service.speakerBytes))）"
                : "未ダウンロード")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(service.speakerState)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var dataSection: some View {
        Section("保存とデータ") {
            LabeledContent("使用中の容量", value: Format.bytes(store.totalBytes))
            LabeledContent("保存先", value: "このiPhone内")
            Button {
                do {
                    shareURL = try Backup.create(store: store)
                } catch {
                    errorText = "バックアップを作成できませんでした。空き容量を確認してください。"
                }
            } label: {
                Text("バックアップを作成")
            }
            Button("バックアップから復元") { showingRestore = true }
            Button("すべてのメモを削除", role: .destructive) {
                confirmingDeleteAll = true
            }
            .disabled(store.memos.isEmpty)
        }
    }

    private var appearanceSection: some View {
        Section("外観") {
            Picker("外観", selection: $appearance) {
                Text("システム").tag("system")
                Text("ライト").tag("light")
                Text("ダーク").tag("dark")
            }
            .pickerStyle(.segmented)
                        Picker("テーマカラー", selection: $themeColor) {
                ForEach(ThemeColor.allCases) { theme in
                    Label {
                        Text(theme.label)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .foregroundStyle(theme.color)
                    }
                    .tag(theme.rawValue)
                }
            }
        }
    }

    private var aboutSection: some View {
        Section("アプリ情報") {
            NavigationLink("使い方") { HelpView() }
            if let url = URL(string: AppConfig.repositoryURL), !AppConfig.repositoryURL.isEmpty {
                Link(destination: url) {
                    HStack {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .foregroundStyle(.secondary)
Text("リポジトリ").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let url = URL(string: AppConfig.discordURL), !AppConfig.discordURL.isEmpty {
                Link(destination: url) {
                    HStack {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .foregroundStyle(.secondary)
Text("Discord").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            NavigationLink("参考リポジトリ") { ReferencesView() }
            NavigationLink("ライセンス") { LicenseView() }
            LabeledContent("バージョン", value: versionText)
        }
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return version
    }

    private func restore() {
        guard let url = pendingRestoreURL else { return }
        pendingRestoreURL = nil
        do {
            try Backup.restore(from: url, store: store)
            noticeText = "バックアップから復元しました。"
        } catch {
            errorText = "復元できませんでした。KoeNoteのバックアップファイルか確認してください。"
        }
    }
}

private struct HelpView: View {
    var body: some View {
        List {
            Label("マイクを押して録音。話すと文字が出ます", systemImage: "mic.fill")
            Label("文をタップで、その位置から再生", systemImage: "play.circle")
            Label("本文をタップで修正、長押しでコピー", systemImage: "pencil")
            Label("再生中にしおりでブックマーク", systemImage: "bookmark")
            Label("音声・動画ファイルも読み込めます", systemImage: "square.and.arrow.down")
            Label("モデルは初回だけダウンロード", systemImage: "arrow.down.circle")
            Label("大事なメモは書き出し・バックアップを", systemImage: "square.and.arrow.up")
        }
        .contentMargins(.bottom, TabBarLayout.contentBottomMargin, for: .scrollContent)
        .navigationTitle("使い方")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReferencesView: View {
    var body: some View {
        List {
            ForEach(Array(AppConfig.references.enumerated()), id: \.offset) { _, reference in
                if let url = URL(string: reference.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reference.name).foregroundStyle(.primary)
                            if !reference.note.isEmpty {
                                Text(reference.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reference.name)
                        if !reference.note.isEmpty {
                            Text(reference.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .contentMargins(.bottom, TabBarLayout.contentBottomMargin, for: .scrollContent)
        .navigationTitle("参考リポジトリ")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseView: View {
    var body: some View {
        List {
            Section("KoeNote") {
                Text("KoeNote の利用条件は、配布ページのライセンス表記に従います。再配布は認められていません。")
            }
            Section("使用しているもの") {
                Text("文字起こしと話者識別には WhisperKit / SpeakerKit、読み上げには chibi-tts を使用しています。各ライブラリとモデルのライセンスは、それぞれの配布元の表記に従います。")
                Text("文字起こしモデルの重みは OpenAI Whisper のモデルを変換したものです。")
            }
        }
        .contentMargins(.bottom, TabBarLayout.contentBottomMargin, for: .scrollContent)
        .navigationTitle("ライセンス")
        .navigationBarTitleDisplayMode(.inline)
    }
}
