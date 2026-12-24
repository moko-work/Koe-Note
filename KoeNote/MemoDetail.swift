import SwiftUI
import UIKit

struct MemoDetail: View {
    let memoID: UUID
    @EnvironmentObject private var store: Store
    @StateObject private var player = Player()
    @State private var searchText = ""
    @State private var showingSearch = false
    @State private var editingSegment: Segment?
    @State private var showingSpeakers = false
    @State private var showingExport = false
    @State private var renaming = false
    @State private var renameText = ""

    private var memo: Memo? { store.memo(memoID) }

    var body: some View {
        Group {
            if let memo {
                content(memo)
            } else {
                ContentUnavailableView(
                    "メモが見つかりません",
                    systemImage: "note.text",
                    description: Text("削除された可能性があります")
                )
            }
        }
        .navigationTitle(memo?.title ?? "メモ")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let memo { player.load(store.audioURL(memo)) }
        }
        .onDisappear { player.stop() }
    }

    private func content(_ memo: Memo) -> some View {
        VStack(spacing: 0) {
            if showingSearch {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("メモ内を検索", text: $searchText)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                    }
                    Text("\(filteredSegments(memo).count)件")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.subtleBackground)
                Divider()
            }
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(memo.title).font(.title3.weight(.semibold))
                        Text(metaText(memo))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    stateBanner(memo)
                }
                if !memo.bookmarks.isEmpty {
                    Section("ブックマーク") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(memo.bookmarks) { bookmark in
                                    Button {
                                        player.play(from: bookmark.time)
                                    } label: {
                                        Label(
                                            bookmark.label.isEmpty
                                                ? Format.time(bookmark.time)
                                                : "\(Format.time(bookmark.time)) \(bookmark.label)",
                                            systemImage: "bookmark.fill"
                                        )
                                        .font(.caption.monospacedDigit())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.subtleBackground, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            deleteBookmark(memo, bookmark)
                                        } label: { Label("削除", systemImage: "trash") }
                                    }
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
                Section("文字起こし") {
                    if memo.segments.isEmpty {
                        Text(emptyText(memo)).foregroundStyle(.secondary)
                    } else if filteredSegments(memo).isEmpty {
                        Text("検索条件に合う文はありません").foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredSegments(memo)) { segment in
                            segmentRow(memo, segment)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.bottom, 16, for: .scrollContent)
        }
        .safeAreaInset(edge: .bottom) { playerBar(memo) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingSearch.toggle()
                    if !showingSearch { searchText = "" }
                } label: {
                    Label("メモ内検索", systemImage: "magnifyingglass")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingExport = true
                } label: {
                    Label("書き出し", systemImage: "square.and.arrow.up")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        renameText = memo.title
                        renaming = true
                    } label: { Label("名前を変更", systemImage: "pencil") }
                    Button {
                        showingSpeakers = true
                    } label: { Label("話者名を変更", systemImage: "person.2") }
                    .disabled(memo.speakers.isEmpty)
                    Button {
                        store.enqueueTranscription(memoID: memo.id)
                    } label: { Label("再文字起こし", systemImage: "arrow.clockwise") }
                    .disabled(memo.state == .processing || memo.state == .queued)
                } label: {
                    Label("その他", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $editingSegment) { segment in
            SegmentEditView(segment: segment) { text in
                updateSegment(memo, segmentID: segment.id) { $0.text = text }
            }
        }
        .sheet(isPresented: $showingSpeakers) {
            SpeakerRenameView(memo: memo) { names in
                var updated = memo
                updated.speakers = updated.speakers.map {
                    Speaker(id: $0.id, name: names[$0.id] ?? $0.name)
                }
                updated.updatedAt = Date()
                store.updateMemo(updated)
            }
        }
        .sheet(isPresented: $showingExport) {
            ExportView(memo: memo)
        }
        .alert("名前を変更", isPresented: $renaming) {
            TextField("メモの名前", text: $renameText)
            Button("保存") {
                let title = renameText.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { store.renameMemo(memo.id, title: title) }
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private func metaText(_ memo: Memo) -> String {
        var parts = [Format.date(memo.createdAt), Format.duration(memo.duration)]
        if !memo.speakers.isEmpty { parts.append("話者\(memo.speakers.count)人") }
        if let language = memo.language { parts.append(Format.languageName(language)) }
        return parts.joined(separator: " ・ ")
    }

    @ViewBuilder
    private func stateBanner(_ memo: Memo) -> some View {
        switch memo.state {
        case .queued, .processing:
            HStack(spacing: 8) {
                ProgressView()
                Text(memo.state == .queued ? "処理待ち" : "文字起こし中")
                    .font(.subheadline)
            }
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                Text(memo.errorMessage ?? "文字起こしに失敗しました。")
                    .font(.subheadline)
                    .foregroundStyle(.red)
                Button("再文字起こし") { store.enqueueTranscription(memoID: memo.id) }
                    .buttonStyle(.bordered)
            }
        case .recording:
            Text("録音中").font(.subheadline).foregroundStyle(.secondary)
        case .done:
            EmptyView()
        }
    }

    private func emptyText(_ memo: Memo) -> String {
        switch memo.state {
        case .queued, .processing: return "文字起こし中…"
        case .failed: return "文字起こしの結果がありません"
        default: return "文字起こしの結果がありません"
        }
    }

    private func filteredSegments(_ memo: Memo) -> [Segment] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard showingSearch, !query.isEmpty else { return memo.segments }
        return memo.segments.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    private func isCurrent(_ segment: Segment) -> Bool {
        player.currentTime >= segment.start && player.currentTime < segment.end
    }

    private func segmentRow(_ memo: Memo, _ segment: Segment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Rectangle()
                .fill(isCurrent(segment) ? Color.themeAccent : Color.clear)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if segment.speakerID != nil || !memo.speakers.isEmpty {
                        Button {
                            showingSpeakers = true
                        } label: {
                            Text(memo.speakerName(segment.speakerID))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.themeAccent)
                        }
                        .buttonStyle(.plain)
                        .disabled(memo.speakers.isEmpty)
                    }
                    Button {
                        player.play(from: segment.start)
                    } label: {
                        Text(Format.time(segment.start))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Text(segment.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { editingSegment = segment }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(isCurrent(segment) ? Color.subtleBackground : Color.pageBackground)
        .contextMenu {
            Button {
                UIPasteboard.general.string = segment.text
            } label: { Label("コピー", systemImage: "doc.on.doc") }
            Button {
                editingSegment = segment
            } label: { Label("編集", systemImage: "pencil") }
            Button {
                addBookmark(memo, time: segment.start)
            } label: { Label("ブックマークを追加", systemImage: "bookmark") }
            Menu {
                ForEach(memo.speakers) { speaker in
                    Button(speaker.name) {
                        updateSegment(memo, segmentID: segment.id) { $0.speakerID = speaker.id }
                    }
                }
                Button("新しい話者") { addSpeaker(memo, segmentID: segment.id) }
                Button("話者なし") {
                    updateSegment(memo, segmentID: segment.id) { $0.speakerID = nil }
                }
            } label: { Label("話者を変更", systemImage: "person") }
        }
    }

    private func updateSegment(_ memo: Memo, segmentID: UUID, change: (inout Segment) -> Void) {
        var updated = memo
        guard let index = updated.segments.firstIndex(where: { $0.id == segmentID }) else { return }
        change(&updated.segments[index])
        updated.updatedAt = Date()
        store.updateMemo(updated)
    }

    private func addSpeaker(_ memo: Memo, segmentID: UUID) {
        var updated = memo
        let newID = (updated.speakers.map(\.id).max() ?? -1) + 1
        updated.speakers.append(Speaker(id: newID, name: "話者\(newID + 1)"))
        if let index = updated.segments.firstIndex(where: { $0.id == segmentID }) {
            updated.segments[index].speakerID = newID
        }
        updated.updatedAt = Date()
        store.updateMemo(updated)
    }

    private func playerBar(_ memo: Memo) -> some View {
        let total = player.duration > 0 ? player.duration : memo.duration
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(Format.time(player.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { min(player.currentTime, max(total, 0.01)) },
                        set: { player.seek($0) }
                    ),
                    in: 0...max(total, 0.01)
                )
                .tint(.themeAccent)
                Text("-\(Format.time(max(total - player.currentTime, 0)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack {
                Menu {
                    ForEach([Float(0.5), 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                        Button {
                            player.setRate(rate)
                        } label: {
                            if player.rate == rate {
                                Label(rateLabel(rate), systemImage: "checkmark")
                            } else {
                                Text(rateLabel(rate))
                            }
                        }
                    }
                } label: {
                    Text(rateLabel(player.rate))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .frame(width: 56)
                }
                Spacer()
                Button {
                    player.seek(max(player.currentTime - 10, 0))
                } label: {
                    Image(systemName: "gobackward.10").font(.title2)
                }
                Button {
                    if player.isPlaying {
                        player.pause()
                    } else {
                        player.play(from: nil)
                    }
                } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.themeAccent)
                }
                .accessibilityLabel(player.isPlaying ? "一時停止" : "再生")
                Button {
                    player.seek(min(player.currentTime + 10, total))
                } label: {
                    Image(systemName: "goforward.10").font(.title2)
                }
                Spacer()
                Button {
                    addBookmark(memo, time: player.currentTime)
                } label: {
                    Image(systemName: "bookmark").font(.title3)
                        .frame(width: 56)
                }
                .accessibilityLabel("ブックマークを追加")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.bar)
    }

    private func addBookmark(_ memo: Memo, time: Double) {
        var updated = memo
        updated.bookmarks.append(
            Bookmark(time: time, label: "ブックマーク \(updated.bookmarks.count + 1)")
        )
        updated.bookmarks.sort { $0.time < $1.time }
        updated.updatedAt = Date()
        store.updateMemo(updated)
    }

    private func deleteBookmark(_ memo: Memo, _ bookmark: Bookmark) {
        var updated = memo
        updated.bookmarks.removeAll { $0.id == bookmark.id }
        updated.updatedAt = Date()
        store.updateMemo(updated)
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "1.0×" : String(format: "%.2g×", rate)
    }
}

private struct SegmentEditView: View {
    let segment: Segment
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(segment: Segment, onSave: @escaping (String) -> Void) {
        self.segment = segment
        self.onSave = onSave
        _text = State(initialValue: segment.text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(Format.time(segment.start)) からの文")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.separatorColor)
                    )
            }
            .padding(20)
            .navigationTitle("文を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct SpeakerRenameView: View {
    let memo: Memo
    let onSave: ([Int: String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var names: [Int: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(memo.speakers) { speaker in
                        HStack {
                            Text("話者\(speaker.id + 1)")
                                .foregroundStyle(.secondary)
                            TextField("名前", text: Binding(
                                get: { names[speaker.id] ?? speaker.name },
                                set: { names[speaker.id] = $0 }
                            ))
                            .multilineTextAlignment(.trailing)
                        }
                    }
                } footer: {
                    Text("同じ話者の名前は、すべての文でまとめて変わります。")
                }
            }
            .navigationTitle("話者名を変更")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var result: [Int: String] = [:]
                        for speaker in memo.speakers {
                            let name = (names[speaker.id] ?? speaker.name)
                                .trimmingCharacters(in: .whitespaces)
                            result[speaker.id] = name.isEmpty ? speaker.name : name
                        }
                        onSave(result)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ExportView: View {
    let memo: Memo
    @Environment(\.dismiss) private var dismiss
    @State private var format = "txt"
    @State private var timestamps = true
    @State private var speakers = true
    @State private var shareURL: URL?
    @State private var errorText: String?
    @State private var copied = false

    private var preview: String {
        switch format {
        case "markdown":
            return Exporter.markdown(memo, timestamps: timestamps, speakers: speakers)
        case "srt":
            return Exporter.srt(memo, speakers: speakers)
        default:
            return Exporter.text(memo, timestamps: timestamps, speakers: speakers)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("形式") {
                    Picker("形式", selection: $format) {
                        Text("テキスト").tag("txt")
                        Text("Markdown").tag("markdown")
                        Text("SRT字幕").tag("srt")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section {
                    Toggle("タイムスタンプを含める", isOn: $timestamps)
                        .disabled(format == "srt")
                    Toggle("話者ラベルを含める", isOn: $speakers)
                } footer: {
                    if format == "srt" {
                        Text("SRT字幕には時刻が常に入ります。")
                    }
                }
                Section("プレビュー") {
                    Text(preview.isEmpty ? "書き出す内容がありません" : preview)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(12)
                }
                Section {
                    Button {
                        UIPasteboard.general.string = preview
                        copied = true
                    } label: {
                        Label(copied ? "コピーしました" : "コピー", systemImage: "doc.on.doc")
                    }
                    Button {
                        do {
                            shareURL = try Exporter.write(
                                memo, format: format, timestamps: timestamps, speakers: speakers
                            )
                        } catch {
                            errorText = "ファイルを書き出せませんでした。空き容量を確認してください。"
                        }
                    } label: {
                        Label("保存・共有", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("書き出し")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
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
    }
}
