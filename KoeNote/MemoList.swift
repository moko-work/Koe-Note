import SwiftUI
import UniformTypeIdentifiers

struct MemoList: View {
    @EnvironmentObject private var store: Store
    @AppStorage("sortOrder") private var sortOrder = "updated"
    @State private var path: [UUID] = []
    @State private var searchText = ""
    @State private var showingRecorder = false
    @State private var showingImporter = false
    @State private var pendingDelete: Memo?
    @State private var renaming: Memo?
    @State private var renameText = ""
    @State private var shareURL: URL?
    @State private var finishedMemoID: UUID?
    @State private var errorText: String?

    private var memos: [Memo] {
        let sorted = store.memos.sorted {
            sortOrder == "created" ? $0.createdAt > $1.createdAt : $0.updatedAt > $1.updatedAt
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return sorted }
        return sorted.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.segments.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if memos.isEmpty && store.jobs.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "メモがありません" : "見つかりませんでした",
                        systemImage: "note.text",
                        description: Text(searchText.isEmpty
                            ? "マイクを押して録音"
                            : "検索条件に合うメモはありません")
                    )
                } else {
                    List {
                        if !store.jobs.isEmpty {
                            Section("処理待ち \(store.jobs.count)件") {
                                ForEach(store.jobs) { job in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(job.title).lineLimit(1)
                                            Spacer()
                                            Text("\(Int(job.progress * 100))%")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        ProgressView(value: min(max(job.progress, 0), 1))
                                            .tint(.themeAccent)
                                        Text(job.stage)
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                        Section {
                            ForEach(memos) { memo in
                                NavigationLink(value: memo.id) { row(memo) }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            pendingDelete = memo
                                        } label: { Label("削除", systemImage: "trash") }
                                    }
                                    .swipeActions(edge: .leading) {
                                        Button {
                                            renameText = memo.title
                                            renaming = memo
                                        } label: { Label("名前変更", systemImage: "pencil") }
                                        .tint(.gray)
                                        Button { share(memo) } label: {
                                            Label("共有", systemImage: "square.and.arrow.up")
                                        }
                                        .tint(.themeAccent)
                                    }
                                    .contextMenu {
                                        Button {
                                            renameText = memo.title
                                            renaming = memo
                                        } label: { Label("名前を変更", systemImage: "pencil") }
                                        Button { share(memo) } label: {
                                            Label("共有", systemImage: "square.and.arrow.up")
                                        }
                                        Button(role: .destructive) { pendingDelete = memo } label: {
                                            Label("削除", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("メモ")
            .searchable(text: $searchText, prompt: "メモを検索")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("並び替え", selection: $sortOrder) {
                            Text("更新日時の新しい順").tag("updated")
                            Text("作成日時の新しい順").tag("created")
                        }
                    } label: {
                        Label("並び替え", systemImage: "arrow.up.arrow.down")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationDestination(for: UUID.self) { id in
                MemoDetail(memoID: id)
            }
        }
        .fullScreenCover(isPresented: $showingRecorder, onDismiss: {
            if let id = finishedMemoID {
                finishedMemoID = nil
                path = [id]
            }
        }) {
            RecordingView { memo in finishedMemoID = memo?.id }
                .environmentObject(store)
        }
        .sheet(isPresented: $showingImporter) {
            DocumentPicker(
                contentTypes: [.audio, .movie, .video, .mpeg4Movie, .quickTimeMovie, .data],
                allowsMultipleSelection: true,
                onPick: { urls in
                    showingImporter = false
                    store.importFiles(urls)
                },
                onError: {
                    showingImporter = false
                    errorText = "ファイルを読み込めませんでした。もう一度お試しください。"
                }
            )
            .ignoresSafeArea()
        }
        .confirmationDialog(
            "メモを削除しますか？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) {
                if let memo = pendingDelete { store.deleteMemo(memo.id) }
                pendingDelete = nil
            }
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("音声と文字起こしが削除されます。取り消せません。")
        }
        .alert("名前を変更", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        )) {
            TextField("メモの名前", text: $renameText)
            Button("保存") {
                let title = renameText.trimmingCharacters(in: .whitespaces)
                if let memo = renaming, !title.isEmpty {
                    store.renameMemo(memo.id, title: title)
                }
                renaming = nil
            }
            Button("キャンセル", role: .cancel) { renaming = nil }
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
    }

    private func row(_ memo: Memo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(memo.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(Format.time(memo.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Text(Format.date(sortOrder == "created" ? memo.createdAt : memo.updatedAt))
                if !memo.speakers.isEmpty {
                    Text("・ 話者\(memo.speakers.count)人")
                }
                stateLabel(memo)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            if !memo.preview.isEmpty {
                Text(memo.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func stateLabel(_ memo: Memo) -> some View {
        switch memo.state {
        case .done:
            EmptyView()
        case .recording:
            Text("・ 録音中").foregroundStyle(.red)
        case .queued:
            Text("・ 処理待ち").foregroundStyle(Color.themeAccent)
        case .processing:
            Text("・ 文字起こし中").foregroundStyle(Color.themeAccent)
        case .failed:
            Text("・ 失敗").foregroundStyle(.red)
        }
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            Button {
                showingImporter = true
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.title3)
                    .frame(width: 52, height: 52)
            }
            .accessibilityLabel("ファイルを読み込む")
            Spacer()
            Button {
                showingRecorder = true
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Color.themeAccent, in: Circle())
                    .shadow(color: Color.themeAccent.opacity(0.35), radius: 10, y: 4)
            }
            .accessibilityLabel("録音を開始")
            Spacer()
            Color.clear.frame(width: 52, height: 52)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func share(_ memo: Memo) {
        do {
            shareURL = try Exporter.write(memo, format: "txt", timestamps: true, speakers: true)
        } catch {
            errorText = "共有用のファイルを作成できませんでした。"
        }
    }
}
