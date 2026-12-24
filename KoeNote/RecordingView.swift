import SwiftUI

struct RecordingView: View {
    let onFinish: (Memo?) -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = Recorder()
    @State private var started = false
    @State private var confirmingCancel = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider()
                transcript
                if !recorder.bookmarks.isEmpty {
                    Divider()
                    bookmarkBar
                }
                Divider()
                controls
            }
            .navigationTitle("録音")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("キャンセル") { confirmingCancel = true }
                }
            }
            .confirmationDialog(
                "録音を破棄しますか？",
                isPresented: $confirmingCancel,
                titleVisibility: .visible
            ) {
                Button("破棄する", role: .destructive) {
                    recorder.cancel(store: store)
                    onFinish(nil)
                    dismiss()
                }
                Button("録音を続ける", role: .cancel) {}
            } message: {
                Text("この録音は保存されません。保存する場合は「停止して保存」を押してください。")
            }
            .task {
                guard !started else { return }
                started = true
                await recorder.start(store: store)
            }
        }
        .interactiveDismissDisabled()
    }

    private var header: some View {
        VStack(spacing: 10) {
            Text(Format.time(recorder.elapsed))
                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
            HStack(spacing: 6) {
                Circle()
                    .fill(recorder.isPaused ? Color.gray : Color.red)
                    .frame(width: 9, height: 9)
                Text(recorder.isPaused ? "一時停止中" : "録音中")
                    .font(.subheadline.weight(.medium))
                if recorder.isSilent && !recorder.isPaused {
                    Text("・ 無音を検知しています")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            levelMeter
            if recorder.freeBytes < 2_000_000_000 {
                Label(
                    "空き容量が少なくなっています（残り約\(Format.bytes(recorder.freeBytes))）。録音時間に固定の上限はありませんが、端末の容量が制約になります。",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(Color.accentOrange)
                .multilineTextAlignment(.center)
            }
            if let message = recorder.errorMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var levelMeter: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("入力レベル")
                .font(.caption)
                .foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.subtleBackground)
                    Capsule()
                        .fill(recorder.isSilent ? Color.gray : Color.accentOrange)
                        .frame(width: proxy.size.width * CGFloat(min(max(recorder.level, 0), 1)))
                }
            }
            .frame(height: 8)
            .animation(.linear(duration: 0.1), value: recorder.level)
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if recorder.confirmed.isEmpty && recorder.provisional.isEmpty {
                        Text("話すそばから、ここに文字が表示されます。薄い文字は確定前の内容です。")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(recorder.confirmed) { segment in
                        segmentRow(segment, provisional: false)
                    }
                    ForEach(recorder.provisional) { segment in
                        segmentRow(segment, provisional: true)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(20)
            }
            .onChange(of: recorder.confirmed.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: recorder.provisional.last?.text) { _, _ in scrollToBottom(proxy) }
        }
    }

    private func segmentRow(_ segment: Segment, provisional: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Format.time(segment.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
            Text(segment.text)
                .font(.body)
                .foregroundStyle(provisional ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    private var bookmarkBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recorder.bookmarks) { bookmark in
                    Label(Format.time(bookmark.time), systemImage: "bookmark.fill")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.subtleBackground, in: Capsule())
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    recorder.addBookmark()
                } label: {
                    Label("ブックマーク", systemImage: "bookmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(recorder.isPaused)

                if recorder.isPaused {
                    Button {
                        recorder.resume()
                    } label: {
                        Label("再開", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        recorder.pause()
                    } label: {
                        Label("一時停止", systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Button {
                let memo = recorder.stop(store: store)
                onFinish(memo)
                dismiss()
            } label: {
                Label("停止して保存", systemImage: "stop.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.accentOrange, in: RoundedRectangle(cornerRadius: 12))
            }
            Text("一時停止は録音を続けられます。停止して保存すると、録音全体から最終的なメモが作られます。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(.bar)
    }
}
