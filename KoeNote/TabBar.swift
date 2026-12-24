import SwiftUI

// タブバーの高さと、中央マイクの突出分まで含めた下部余白
enum TabBarLayout {
    static let barHeight: CGFloat = 64
    static let contentBottomMargin: CGFloat = 140
}

enum AppTab: String, CaseIterable {
    case readAloud
    case voice
    case memo
    case settings

    var label: String {
        switch self {
        case .readAloud: return "読み上げ"
        case .voice: return "ボイス設定"
        case .memo: return "メモ"
        case .settings: return "設定"
        }
    }

    var icon: String {
        switch self {
        case .readAloud: return "speaker.wave.2"
        case .voice: return "waveform"
        case .memo: return "note.text"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @StateObject private var recorder = Recorder()
    @State private var tab: AppTab = .memo
    @State private var memoPath: [UUID] = []
    @State private var showingRecorder = false
    @State private var finishedMemoID: UUID?

    var body: some View {
        ZStack {
            page(.readAloud) { ReadAloudView() }
            page(.voice) { VoiceSettingsView() }
            page(.memo) { MemoList(path: $memoPath) }
            page(.settings) { SettingsView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if memoPath.isEmpty {
                tabBar
            }
        }
        .animation(.easeInOut(duration: 0.2), value: memoPath.isEmpty)
        .fullScreenCover(isPresented: $showingRecorder, onDismiss: {
            if let id = finishedMemoID {
                finishedMemoID = nil
                tab = .memo
                memoPath = [id]
            }
        }) {
            RecordingView(recorder: recorder) { memo in finishedMemoID = memo?.id }
                .environmentObject(store)
        }
    }

    private func page<Content: View>(
        _ pageTab: AppTab, @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .opacity(tab == pageTab ? 1 : 0)
            .allowsHitTesting(tab == pageTab)
            .accessibilityHidden(tab != pageTab)
            .zIndex(tab == pageTab ? 1 : 0)
    }

    private var tabBar: some View {
        HStack(alignment: .bottom, spacing: 0) {
            tabButton(.readAloud)
            tabButton(.voice)
            Color.clear.frame(width: 92, height: 1)
            tabButton(.memo)
            tabButton(.settings)
        }
        .padding(.horizontal, 8)
        .padding(.top, 36)
        .padding(.bottom, 4)
        .background(alignment: .bottom) {
            NotchedBarShape(notchRadius: 46)
                .fill(.bar)
                .overlay {
                    NotchedBarShape(notchRadius: 46)
                        .stroke(Color.separatorColor, lineWidth: 0.5)
                }
                .frame(height: 60)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { recordButton.offset(y: -6) }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func tabButton(_ target: AppTab) -> some View {
        Button {
            tab = target
        } label: {
            VStack(spacing: 3) {
                Image(systemName: target.icon)
                    .font(.system(size: 21))
                Text(target.label)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .foregroundStyle(tab == target ? Color.themeAccent : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(target.label)
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }

    private var recordButton: some View {
        Button {
            showingRecorder = true
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(recorder.isRecording ? Color.red : Color.themeAccent)
                        .frame(width: 72, height: 72)
                        .overlay {
                            Circle().stroke(Color.pageBackground, lineWidth: 5)
                        }
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    Image(systemName: recorder.isPaused ? "pause.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(recorder.isRecording ? Format.time(recorder.elapsed) : "録音")
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(recorder.isRecording ? Color.red : Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.pageBackground.opacity(0.85), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recorder.isRecording ? "録音画面を開く" : "録音を開始")
    }
}

// 中央に半円の切り欠きがあるタブバーの形
private struct NotchedBarShape: Shape {
    let notchRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let centerX = rect.midX
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: centerX - notchRadius, y: rect.minY))
        path.addArc(
            center: CGPoint(x: centerX, y: rect.minY),
            radius: notchRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
