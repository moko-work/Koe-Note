import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var service = TranscriptionService.shared
    @AppStorage("appearance") private var appearance = "system"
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
            .navigationTitle("設定")
        }
        .fileImporter(
            isPresented: $showingRestore,
            allowedContentTypes: [UTType(filenameExtension: "zip") ?? .data, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                pendingRestoreURL = urls.first
            case .failure:
                errorText = "バックアップファイルを選べませんでした。"
            }
        }
        .confirmationDialog(
            "バックアップから復元しますか？",
            isPresented: Binding(get: { pendingRestoreURL != nil }, set: { if !$0 { pendingRestoreURL = nil } }),
            titleVisibility: .visible
        ) {
            Button("復元する") { restore() }
            Button("キャンセル", role: .cancel) { pendingRestoreURL = nil }
        } message: {
            Text("現在のメモに、バックアップの内容が反映されます。大事なメモは先にバックアップを作成してください。")
        }
        .confirmationDialog(
            "すべてのメモを削除しますか？",
            isPresented: $confirmingDeleteAll,
            titleVisibility: .visible
        ) {
            Button("すべて削除", role: .destructive) { store.deleteAllMemos() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("すべての音声と文字起こしが端末から削除されます。この操作は取り消せません。大事なメモは先に書き出すか、バックアップを作成してください。")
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
            Text("削除しても、メモは消えません。使うときに再びダウンロードできます。")
        }
        .confirmationDialog(
            "話者識別モデルを削除しますか？",
            isPresented: $confirmingDeleteSpeaker,
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) { service.deleteSpeakerModel() }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("削除しても、メモは消えません。使うときに再びダウンロードできます。")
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
                VStack(alignment: .leading, spacing: 6) {
                    Text("選んだモデルはまだダウンロードされていません。初回だけ通信が必要です。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("「\(selectedModel.displayName)」をダウンロード") {
                        Task { await service.downloadModel(selectedModel) }
                    }
                    .disabled(downloading)
                }
            }
            if diarize && !service.isSpeakerDownloaded {
                VStack(alignment: .leading, spacing: 6) {
                    Text("話者識別モデルはまだダウンロードされていません。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("話者識別モデルをダウンロード") {
                        Task { await service.downloadSpeakerModel() }
                    }
                    .disabled(downloading)
                }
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
            Text("この端末のメモリは約\(String(format: "%.0f", memoryGB))GBです。おすすめは「\(recommendedModel.displayName)」です。大きなモデルほど正確ですが、容量と処理時間が増えます。")
        }
    }

    private func modelRow(_ model: WhisperModel) -> some View {
        let downloaded = service.isModelDownloaded(model)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.displayName).font(.body.weight(.medium))
                if model == recommendedModel {
                    Text("推奨")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentOrange, in: Capsule())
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
                    .foregroundStyle(Color.accentOrange)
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
            LabeledContent("保存先", value: "端末内のみ")
            Button {
                do {
                    shareURL = try Backup.create(store: store)
                } catch {
                    errorText = "バックアップを作成できませんでした。空き容量を確認してください。"
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("バックアップを作成")
                    Text("メモと音声を1つのファイルに書き出します")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
            LabeledContent("テーマカラー", value: "オレンジ")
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text("リポジトリ").foregroundStyle(.primary)
                            Text("KoeNote の開発ページを開きます")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Discord").foregroundStyle(.primary)
                            Text("要望や不具合の連絡先です")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
            Section("録音と文字起こし") {
                Text("メモ画面の下にある録音ボタンを押すと録音が始まります。話すそばから文字が表示され、薄い文字は確定前の内容です。「一時停止」は録音を続けられます。「停止して保存」を押すと、録音全体から最終的なメモが作られます。")
                Text("ブックマークを押すと、その時刻に目印が付きます。メモを開いてブックマークをタップすると、その位置から再生できます。")
            }
            Section("読み込み") {
                Text("音声ファイルや動画ファイルは、複数をまとめて読み込めます。読み込んだ順に処理待ちへ入り、順番に文字起こしされます。")
            }
            Section("メモの編集と再生") {
                Text("文やタイムスタンプをタップすると、その位置から再生できます。本文をタップすると言葉を修正できます。長押しすると、コピーや話者の変更ができます。")
                Text("話者の名前をタップすると名前を変更でき、同じ話者の名前はまとめて変わります。")
            }
            Section("書き出しと保存") {
                Text("メモはテキスト、Markdown、SRT字幕で書き出せます。タイムスタンプや話者ラベルを含めるかどうかを選べます。")
                Text("録音も文字起こしも端末の中だけに保存されます。アプリを削除するとメモも消えるため、大事なものは書き出すか、設定からバックアップを作成してください。")
            }
            Section("モデル") {
                Text("文字起こしモデルは初回だけダウンロードが必要です。大きなモデルほど正確ですが、容量と処理時間が増えます。設定のモデル管理で、端末に合った推奨モデルを確認できます。")
            }
        }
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
        .navigationTitle("ライセンス")
        .navigationBarTitleDisplayMode(.inline)
    }
}
