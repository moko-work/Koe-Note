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
        VStack(spacing: 8) {
            Text(Format.time(recorder.elapsed))
                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
            HStack(spacing: 6) {
                Circle()
                    .fill(recorder.isPaused ? Color.gray : Color.red)
                    .frame(width: 9, height: 9)
                Text(recorder.isPaused ? "一時停止中" : "録音中")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if recorder.isSilent && !recorder.isPaused {
                    Text("無音")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            waveform
            if recorder.freeBytes > 0 && recorder.freeBytes < 2_000_000_000 {
                Label("空き容量 残り約\(Format.bytes(recorder.freeBytes))", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color.themeAccent)
                    .lineLimit(1)
            }
            if let message = recorder.errorMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var waveform: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<56, id: \.self) { index in
                let value = index < recorder.levelHistory.count
                    ? recorder.levelHistory[recorder.levelHistory.count - 1 - index]
                    : 0
                Capsule()
                    .fill(recorder.isPaused ? Color.gray.opacity(0.5) : Color.themeAccent)
                    .frame(width: 3, height: 4 + CGFloat(min(max(value, 0), 1)) * 36)
            }
        }
        .frame(height: 44)
        .animation(.linear(duration: 0.15), value: recorder.levelHistory.count)
        .accessibilityHidden(true)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if recorder.confirmed.isEmpty && recorder.provisional.isEmpty {
                        Text("話すと、ここに文字が出ます")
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
                .lineLimit(1)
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

    private var controls: some View {
        HStack(alignment: .center) {
            Button {
                if recorder.isPaused {
                    recorder.resume()
                } else {
                    recorder.pause()
                }
            } label: {
                Image(systemName: recorder.isPaused ? "play.fill" : "pause.fill")
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(Color.subtleBackground, in: Circle())
            }
            .accessibilityLabel(recorder.isPaused ? "再開" : "一時停止")

            Spacer()

            Button {
                finish()
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.red, lineWidth: 4)
                        .frame(width: 84, height: 84)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.red)
                        .frame(width: 32, height: 32)
                }
            }
            .accessibilityLabel("完了")

            Spacer()

            Button {
                finish()
            } label: {
                Image(systemName: "checkmark")
                    .font(.title2.weight(.semibold))
                    .frame(width: 56, height: 56)
                    .background(Color.subtleBackground, in: Circle())
            }
            .accessibilityLabel("完了")
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 16)
        .background(.bar)
    }

    private func finish() {
        let memo = recorder.stop(store: store)
        onFinish(memo)
        dismiss()
    }
}
