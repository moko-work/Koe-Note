import SwiftUI

struct VoiceSettingsView: View {
    @EnvironmentObject private var engine: SpeechEngine
    @StateObject private var controller = ReadAloudController()
    @AppStorage("voiceName") private var voice = "mio"
    @AppStorage("voiceSpeed") private var speed = 1.0
    @AppStorage("voicePitch") private var pitch = 0.0

    var body: some View {
        NavigationStack {
            List {
                Section("声") {
                    Picker("声", selection: $voice) {
                        Text("ミオ").tag("mio")
                        Text("ヤマト").tag("yamato")
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("速さ").lineLimit(1)
                        Slider(value: $speed, in: 0.6...1.6, step: 0.05)
                        Text(String(format: "%.2f倍", speed))
                            .font(.footnote.monospacedDigit())
                            .lineLimit(1)
                            .frame(width: 56, alignment: .trailing)
                    }
                    HStack {
                        Text("高さ").lineLimit(1)
                        Slider(value: $pitch, in: -6...6, step: 1)
                        Text(pitch >= 0 ? "+\(Int(pitch))" : "\(Int(pitch))")
                            .font(.footnote.monospacedDigit())
                            .lineLimit(1)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                Section {
                    Button {
                        if controller.phase == .previewing {
                            controller.stop()
                        } else {
                            controller.preview(
                                engine: engine, voice: voice, speed: speed, pitch: pitch
                            )
                        }
                    } label: {
                        Label(
                            controller.phase == .previewing ? "停止" : "試聴",
                            systemImage: controller.phase == .previewing
                                ? "stop.fill" : "play.circle"
                        )
                        .lineLimit(1)
                    }
                    .disabled(controller.phase != .idle && controller.phase != .previewing)
                    if !engine.isReady {
                        HStack {
                            Text(engine.statusMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            if engine.statusMessage.hasPrefix("失敗") {
                                Button("再試行") { engine.restart() }
                                    .font(.footnote)
                            }
                        }
                    }
                    if let message = controller.errorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button("初期値に戻す") {
                        voice = "mio"
                        speed = 1.0
                        pitch = 0.0
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.bottom, TabBarLayout.contentBottomMargin, for: .scrollContent)
            .navigationTitle("ボイス設定")
        }
        .onAppear { engine.start() }
    }
}
