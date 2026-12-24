import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct ReadAloudView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var engine: SpeechEngine
    @StateObject private var controller = ReadAloudController()
    @State private var text = ""
    @State private var voice = "mio"
    @State private var speed = 1.0
    @State private var pitch = 0.0
    @State private var importing = false
    @State private var shareItem: ReadAloudShareItem?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    inputSection
                    voiceSection
                    playbackSection
                    if !controller.sentences.isEmpty, controller.phase != .idle {
                        sentencesSection
                    }
                    saveSection
                    historySection
                }
                .listStyle(.plain)
                .onChange(of: controller.currentSentence) { _, index in
                    guard index >= 0 else { return }
                    withAnimation { proxy.scrollTo("sentence-\(index)", anchor: .center) }
                }
            }
            .navigationTitle("読み上げ")
        }
        .onAppear { engine.start() }
        .onChange(of: text) { _, _ in
            if controller.phase == .idle { controller.clearResult() }
        }
        .sheet(isPresented: $importing) {
            DocumentPicker(
                contentTypes: [.plainText, .text, .data],
                allowsMultipleSelection: false,
                onPick: { urls in
                    importing = false
                    importText(.success(urls))
                },
                onError: {
                    importing = false
                    controller.errorMessage = "ファイルの読み込みに失敗しました"
                }
            )
            .ignoresSafeArea()
        }
        .sheet(item: $shareItem) { item in
            ReadAloudShareSheet(url: item.url)
        }
    }

    private var inputSection: some View {
        Section("文章") {
            TextEditor(text: $text)
                .frame(minHeight: 150)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("読み上げる文章を入力してください")
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Button {
                    importing = true
                } label: {
                    Label("読み込む", systemImage: "doc.text").lineLimit(1)
                }
                if !text.isEmpty {
                    Button("消去", role: .destructive) { text = "" }
                }
                Spacer()
                Text("\(text.count)文字")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var voiceSection: some View {
        Section("声") {
            Picker("声", selection: $voice) {
                Text("ミオ").tag("mio")
                Text("ヤマト").tag("yamato")
            }
            .pickerStyle(.segmented)
            HStack {
                Text("速さ")
                Slider(value: $speed, in: 0.6...1.6, step: 0.05)
                Text(String(format: "%.2f倍", speed))
                    .font(.footnote)
                    .frame(width: 56, alignment: .trailing)
            }
            HStack {
                Text("高さ")
                Slider(value: $pitch, in: -6...6, step: 1)
                Text(pitch >= 0 ? "+\(Int(pitch))" : "\(Int(pitch))")
                    .font(.footnote)
                    .frame(width: 56, alignment: .trailing)
            }
            Button {
                if controller.phase == .previewing {
                    controller.stop()
                } else {
                    controller.preview(engine: engine, voice: voice, speed: speed, pitch: pitch)
                }
            } label: {
                Label(
                    controller.phase == .previewing ? "停止" : "試聴",
                    systemImage: controller.phase == .previewing ? "stop.fill" : "play.circle"
                )
            }
            .disabled(controller.phase != .idle && controller.phase != .previewing)
            if !engine.isReady {
                HStack {
                    Text(engine.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if engine.statusMessage.hasPrefix("失敗") {
                        Button("再試行") { engine.restart() }
                            .font(.footnote)
                    }
                }
            }
        }
    }

    private var playbackSection: some View {
        Section {
            if controller.phase == .generating {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(
                        value: Double(controller.generatedCount),
                        total: Double(max(controller.sentences.count, 1))
                    )
                    Text("生成中 \(controller.generatedCount)／\(controller.sentences.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Button {
                    controller.generateAndPlay(
                        engine: engine, store: store,
                        text: text, voice: voice, speed: speed, pitch: pitch
                    )
                } label: {
                    Label("読み上げ", systemImage: "play.fill").lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || controller.phase != .idle)
                Button {
                    controller.togglePause()
                } label: {
                    Image(systemName: controller.phase == .paused ? "play.fill" : "pause.fill")
                        .frame(width: 28)
                }
                .accessibilityLabel(controller.phase == .paused ? "再開" : "一時停止")
                .buttonStyle(.bordered)
                .disabled(controller.phase != .playing && controller.phase != .paused)
                Button {
                    controller.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 28)
                }
                .accessibilityLabel("停止")
                .buttonStyle(.bordered)
                .disabled(controller.phase == .idle)
            }
            if let message = controller.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            if let message = controller.noticeMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var sentencesSection: some View {
        Section("読み上げ中") {
            ForEach(Array(controller.sentences.enumerated()), id: \.offset) { index, sentence in
                Text(sentence)
                    .foregroundStyle(index == controller.currentSentence ? .primary : .secondary)
                    .listRowBackground(
                        index == controller.currentSentence
                            ? Color.themeAccent.opacity(0.18)
                            : Color.clear
                    )
                    .id("sentence-\(index)")
            }
        }
    }

    private var saveSection: some View {
        Section("保存") {
            HStack(spacing: 12) {
                Button {
                    if let url = controller.savedWAV {
                        controller.noticeMessage = "ファイルに保存しました"
                        shareItem = ReadAloudShareItem(url: url)
                    }
                } label: {
                    Label("WAV", systemImage: "square.and.arrow.down").lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(controller.savedWAV == nil || controller.phase == .generating)
                Button {
                    Task {
                        if let url = await controller.convertToM4A() {
                            shareItem = ReadAloudShareItem(url: url)
                        }
                    }
                } label: {
                    Label(controller.isConverting ? "変換中" : "M4A", systemImage: "square.and.arrow.down").lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(controller.savedWAV == nil || controller.isConverting
                    || controller.phase == .generating)
            }
        }
    }

    private var historySection: some View {
        Section("履歴") {
            if store.readHistory.isEmpty {
                Text("まだ履歴がありません")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.readHistory) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            text = item.text
                            voice = ["yamato", "mio"].contains(item.voice) ? item.voice : "mio"
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.text)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text("\(voiceName(item.voice))・\(item.createdAt.formatted(.dateTime.year().month().day().hour().minute()))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        Button {
                            if !controller.replay(item) {
                                text = item.text
                                voice = ["yamato", "mio"].contains(item.voice) ? item.voice : "mio"
                            }
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color.themeAccent)
                        }
                        .buttonStyle(.borderless)
                        .disabled(controller.phase != .idle)
                        .accessibilityLabel("再生")
                    }
                    .swipeActions(edge: .trailing) {
                        Button("削除", role: .destructive) {
                            ReadAloudController.deleteAudioFile(named: item.audioFileName)
                            store.deleteReadItem(item.id)
                        }
                    }
                }
            }
        }
    }

    private func voiceName(_ voice: String) -> String {
        voice == "yamato" ? "ヤマト" : "ミオ"
    }

    private func importText(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure = result {
                controller.errorMessage = "ファイルの読み込みに失敗しました"
            }
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            controller.errorMessage = "ファイルの読み込みに失敗しました"
            return
        }
        for encoding in [String.Encoding.utf8, .shiftJIS, .japaneseEUC] {
            if let decoded = String(data: data, encoding: encoding) {
                text = decoded
                controller.errorMessage = nil
                return
            }
        }
        controller.errorMessage = "文字コードを読み取れませんでした"
    }
}

private struct ReadAloudShareItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct ReadAloudShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor
final class ReadAloudController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Phase {
        case idle, generating, playing, paused, previewing
    }

    @Published var phase: Phase = .idle
    @Published var sentences: [String] = []
    @Published var currentSentence = -1
    @Published var generatedCount = 0
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published var savedWAV: URL?
    @Published var isConverting = false

    private var clips: [Data] = []
    private var playingIndex = -1
    private var highlightsSentences = true
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?
    private var sessionID = UUID()

    func clearResult() {
        sentences = []
        currentSentence = -1
        generatedCount = 0
        savedWAV = nil
        clips = []
    }

    func preview(engine: SpeechEngine, voice: String, speed: Double, pitch: Double) {
        guard phase == .idle else { return }
        let session = UUID()
        sessionID = session
        phase = .previewing
        errorMessage = nil
        task = Task { [weak self] in
            do {
                let result = try await engine.speak(
                    text: "こんにちは。これは試聴です。",
                    voice: voice, speed: speed, pitch: pitch
                )
                guard let self, self.sessionID == session, !Task.isCancelled else { return }
                self.clips = [result.wav]
                self.highlightsSentences = false
                self.playClip(at: 0)
            } catch is CancellationError {
                guard let self, self.sessionID == session else { return }
                self.phase = .idle
            } catch {
                guard let self, self.sessionID == session else { return }
                self.phase = .idle
                self.errorMessage = Self.japanese(error)
            }
        }
    }

    func generateAndPlay(
        engine: SpeechEngine, store: Store,
        text: String, voice: String, speed: Double, pitch: Double
    ) {
        guard phase == .idle else { return }
        let parts = Self.split(text)
        guard !parts.isEmpty else {
            errorMessage = "読み上げる文章が空でした"
            return
        }
        let session = UUID()
        sessionID = session
        sentences = parts
        generatedCount = 0
        currentSentence = -1
        savedWAV = nil
        clips = []
        errorMessage = nil
        noticeMessage = nil
        phase = .generating
        task = Task { [weak self] in
            var generated: [Data] = []
            do {
                for part in parts {
                    if Task.isCancelled { throw CancellationError() }
                    let result = try await engine.speak(
                        text: part, voice: voice, speed: speed, pitch: pitch
                    )
                    if Task.isCancelled { throw CancellationError() }
                    generated.append(result.wav)
                    if let self, self.sessionID == session {
                        self.generatedCount = generated.count
                    }
                }
                guard let self, self.sessionID == session else { return }
                guard let combined = ReadAloudWav.combine(generated) else {
                    throw SpeechEngineError.failed("音声の生成に失敗しました")
                }
                let url = try Self.saveWAV(combined)
                self.savedWAV = url
                self.clips = generated
                self.highlightsSentences = true
                store.addReadItem(ReadItem(
                    id: UUID(), text: text, voice: voice,
                    createdAt: Date(), audioFileName: url.lastPathComponent
                ))
                self.noticeMessage = "ファイルに保存しました"
                self.playClip(at: 0)
            } catch is CancellationError {
                guard let self, self.sessionID == session else { return }
                self.phase = .idle
                self.currentSentence = -1
                self.generatedCount = 0
            } catch {
                guard let self, self.sessionID == session else { return }
                self.phase = .idle
                self.currentSentence = -1
                self.errorMessage = Self.japanese(error)
            }
        }
    }

    func replay(_ item: ReadItem) -> Bool {
        guard phase == .idle else { return true }
        guard let name = item.audioFileName,
              let url = Self.audioURL(named: name),
              let data = try? Data(contentsOf: url) else {
            errorMessage = "音声ファイルが見つかりませんでした。文章を読み込んだので、もう一度生成してください"
            return false
        }
        sessionID = UUID()
        sentences = Self.split(item.text)
        clips = [data]
        savedWAV = url
        highlightsSentences = false
        errorMessage = nil
        noticeMessage = nil
        playClip(at: 0)
        return true
    }

    func togglePause() {
        if phase == .playing {
            player?.pause()
            phase = .paused
        } else if phase == .paused {
            player?.play()
            phase = .playing
        }
    }

    func stop() {
        sessionID = UUID()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        phase = .idle
        currentSentence = -1
        playingIndex = -1
        generatedCount = 0
    }

    func convertToM4A() async -> URL? {
        guard let wav = savedWAV, !isConverting else { return nil }
        let m4a = wav.deletingPathExtension().appendingPathExtension("m4a")
        if FileManager.default.fileExists(atPath: m4a.path) {
            noticeMessage = "ファイルに保存しました"
            return m4a
        }
        isConverting = true
        defer { isConverting = false }
        let asset = AVURLAsset(url: wav)
        guard let session = AVAssetExportSession(
            asset: asset, presetName: AVAssetExportPresetAppleM4A
        ) else {
            errorMessage = "M4Aへの変換に失敗しました"
            return nil
        }
        session.outputURL = m4a
        session.outputFileType = .m4a
        let succeeded = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            session.exportAsynchronously {
                cont.resume(returning: session.status == .completed)
            }
        }
        guard succeeded else {
            try? FileManager.default.removeItem(at: m4a)
            errorMessage = "M4Aへの変換に失敗しました"
            return nil
        }
        noticeMessage = "ファイルに保存しました"
        return m4a
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            if self.phase == .previewing || !self.highlightsSentences {
                self.phase = .idle
                self.currentSentence = -1
                self.playingIndex = -1
                self.player = nil
            } else if self.phase == .playing {
                self.playClip(at: self.playingIndex + 1)
            }
        }
    }

    private func playClip(at index: Int) {
        guard clips.indices.contains(index) else {
            phase = .idle
            currentSentence = -1
            playingIndex = -1
            player = nil
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(data: clips[index])
            next.delegate = self
            player = next
            playingIndex = index
            currentSentence = highlightsSentences ? index : -1
            if phase != .previewing { phase = .playing }
            next.play()
        } catch {
            phase = .idle
            currentSentence = -1
            errorMessage = "再生に失敗しました"
        }
    }

    static func split(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) {
                parts.append(trimmed)
            }
            current = ""
        }
        for character in text {
            if character == "\n" {
                flush()
                continue
            }
            current.append(character)
            if "。！？!?".contains(character) { flush() }
        }
        flush()
        return parts.flatMap { part -> [String] in
            var chunks: [String] = []
            var rest = part
            while rest.count > 140 {
                let head = String(rest.prefix(140))
                if let cut = head.lastIndex(of: "、"), head.distance(from: head.startIndex, to: cut) > 40 {
                    chunks.append(String(head[...cut]))
                    rest = String(rest[rest.index(after: cut)...])
                } else {
                    chunks.append(head)
                    rest = String(rest.dropFirst(140))
                }
            }
            if !rest.isEmpty { chunks.append(rest) }
            return chunks
        }
    }

    static func audioURL(named name: String) -> URL? {
        let fileName = (name as NSString).lastPathComponent
        guard !fileName.isEmpty else { return nil }
        return readAloudDirectory().appendingPathComponent(fileName)
    }

    static func deleteAudioFile(named name: String?) {
        guard let name, let url = audioURL(named: name) else { return }
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(
            at: url.deletingPathExtension().appendingPathExtension("m4a")
        )
    }

    private static func readAloudDirectory() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("読み上げ", isDirectory: true)
    }

    private static func saveWAV(_ data: Data) throws -> URL {
        let directory = readAloudDirectory()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            var url = directory.appendingPathComponent("読み上げ-\(formatter.string(from: Date())).wav")
            var suffix = 2
            while FileManager.default.fileExists(atPath: url.path) {
                url = directory.appendingPathComponent(
                    "読み上げ-\(formatter.string(from: Date()))-\(suffix).wav"
                )
                suffix += 1
            }
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            throw SpeechEngineError.failed("音声ファイルの保存に失敗しました")
        }
    }

    private static func japanese(_ error: Error) -> String {
        if let engineError = error as? SpeechEngineError {
            return engineError.localizedDescription
        }
        return "音声の生成に失敗しました"
    }
}

// 生成したWAV（16bitモノラル）の結合
private enum ReadAloudWav {
    static func combine(_ clips: [Data]) -> Data? {
        var pcm = Data()
        var sampleRate = 24000
        for clip in clips {
            guard let parsed = parse(clip) else { return nil }
            sampleRate = parsed.sampleRate
            pcm.append(parsed.pcm)
            pcm.append(Data(count: sampleRate / 5 * 2))
        }
        guard !pcm.isEmpty else { return nil }
        return wavData(pcm: pcm, sampleRate: sampleRate)
    }

    private static func parse(_ data: Data) -> (pcm: Data, sampleRate: Int)? {
        guard data.count > 44,
              String(decoding: data[0..<4], as: UTF8.self) == "RIFF",
              String(decoding: data[8..<12], as: UTF8.self) == "WAVE" else { return nil }
        var sampleRate = 24000
        var offset = 12
        while offset + 8 <= data.count {
            let chunkID = String(decoding: data[offset..<(offset + 4)], as: UTF8.self)
            let size = Int(readUInt32(data, offset + 4))
            let body = offset + 8
            if chunkID == "fmt ", body + 16 <= data.count {
                sampleRate = Int(readUInt32(data, body + 4))
            } else if chunkID == "data" {
                let end = min(body + size, data.count)
                guard end > body else { return nil }
                return (Data(data[body..<end]), sampleRate)
            }
            offset = body + size + (size % 2)
        }
        return nil
    }

    private static func wavData(pcm: Data, sampleRate: Int) -> Data {
        var data = Data()
        func text(_ value: String) { data.append(Data(value.utf8)) }
        func uint32(_ value: UInt32) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        func uint16(_ value: UInt16) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        text("RIFF")
        uint32(UInt32(36 + pcm.count))
        text("WAVEfmt ")
        uint32(16)
        uint16(1)
        uint16(1)
        uint32(UInt32(sampleRate))
        uint32(UInt32(sampleRate * 2))
        uint16(2)
        uint16(16)
        text("data")
        uint32(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }
}
