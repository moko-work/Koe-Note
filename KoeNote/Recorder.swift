import AVFoundation
import Foundation

private final class RecorderCore: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var audioFile: AVAudioFile?
    private var fileConverter: AVAudioConverter?
    private var liveConverter: AVAudioConverter?
    private var inputSampleRate: Double = 48000
    private let lock = NSLock()
    private var samples: [Float] = []
    private var sampleStartTime: Double = 0
    private var framesWritten: Int64 = 0
    private var currentLevel: Float = 0
    private var lastLoudTime: Double = 0
    private var writeFailed = false

    var elapsed: Double {
        lock.lock()
        defer { lock.unlock() }
        return inputSampleRate > 0 ? Double(framesWritten) / inputSampleRate : 0
    }

    var level: Float {
        lock.lock()
        defer { lock.unlock() }
        return currentLevel
    }

    var silentSince: Double {
        lock.lock()
        defer { lock.unlock() }
        return lastLoudTime
    }

    var hasWriteFailure: Bool {
        lock.lock()
        defer { lock.unlock() }
        return writeFailed
    }

    func start(url: URL) throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "KoeNoteRecorder", code: 1)
        }
        inputSampleRate = inputFormat.sampleRate
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: inputFormat.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        audioFile = file
        fileConverter = AVAudioConverter(from: inputFormat, to: file.processingFormat)
        if let liveFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) {
            liveConverter = AVAudioConverter(from: inputFormat, to: liveFormat)
        }
        lock.lock()
        samples = []
        sampleStartTime = 0
        framesWritten = 0
        currentLevel = 0
        lastLoudTime = 0
        writeFailed = false
        lock.unlock()

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func pause() {
        engine.pause()
    }

    func resume() throws {
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        audioFile = nil
        fileConverter = nil
        liveConverter = nil
    }

    func snapshot(from startTime: Double) -> (samples: [Float], startTime: Double, elapsed: Double) {
        lock.lock()
        defer { lock.unlock() }
        let currentElapsed = inputSampleRate > 0 ? Double(framesWritten) / inputSampleRate : 0
        let offset = Int(((startTime - sampleStartTime) * 16000).rounded())
        let index = min(max(offset, 0), samples.count)
        let actualStart = sampleStartTime + Double(index) / 16000.0
        return (samples: Array(samples[index...]), startTime: actualStart, elapsed: currentElapsed)
    }

    func trim(before time: Double) {
        lock.lock()
        defer { lock.unlock() }
        let offset = Int(((time - sampleStartTime) * 16000).rounded())
        let index = min(max(offset, 0), samples.count)
        if index > 0 {
            samples.removeFirst(index)
            sampleStartTime += Double(index) / 16000.0
        }
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        if let fileConverter, let audioFile,
           let converted = convert(buffer, using: fileConverter, to: audioFile.processingFormat) {
            do {
                try audioFile.write(from: converted)
            } catch {
                lock.lock()
                writeFailed = true
                lock.unlock()
            }
        }
        var liveSamples: [Float] = []
        if let liveConverter,
           let converted = convert(buffer, using: liveConverter, to: liveConverter.outputFormat),
           let channel = converted.floatChannelData?[0] {
            liveSamples = Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
        }
        lock.lock()
        framesWritten += Int64(buffer.frameLength)
        let currentElapsed = inputSampleRate > 0 ? Double(framesWritten) / inputSampleRate : 0
        if !liveSamples.isEmpty {
            samples.append(contentsOf: liveSamples)
            var sum: Float = 0
            for sample in liveSamples {
                sum += sample * sample
            }
            let rms = sqrt(sum / Float(liveSamples.count))
            let decibels = 20 * log10(max(rms, 0.0000001))
            currentLevel = min(max((decibels + 60) / 60, 0), 1)
            if decibels > -45 {
                lastLoudTime = currentElapsed
            }
        }
        lock.unlock()
    }

    private func convert(
        _ buffer: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        to format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            return nil
        }
        var provided = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            outStatus.pointee = .haveData
            return buffer
        }
        if status == .error || output.frameLength == 0 {
            return nil
        }
        return output
    }
}

@MainActor
final class Recorder: ObservableObject {
    @Published var isRecording = false
    @Published var isPaused = false
    @Published var elapsed: Double = 0
    @Published var level: Float = 0
    @Published var levelHistory: [Float] = []
    @Published var isSilent = false
    @Published var confirmed: [Segment] = []
    @Published var provisional: [Segment] = []
    @Published var bookmarks: [Bookmark] = []
    @Published var errorMessage: String?

    private let core = RecorderCore()
    private weak var activeStore: Store?
    private var currentMemoID: UUID?
    private var tickTask: Task<Void, Never>?
    private var liveTask: Task<Void, Never>?
    private var isTranscribingLive = false
    private var generation = 0
    private var wasInterrupted = false
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                self?.handleInterruption(typeValue: typeValue, optionsValue: optionsValue)
            }
        }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                guard let self, self.isRecording, !self.isPaused,
                      let reasonValue,
                      AVAudioSession.RouteChangeReason(rawValue: reasonValue) == .oldDeviceUnavailable else {
                    return
                }
                self.pause()
            }
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
    }

    var freeBytes: Int64 {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let values = try? documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    func start(store: Store) async {
        guard !isRecording else { return }
        errorMessage = nil
        let granted = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        guard granted else {
            errorMessage = "マイクの使用が許可されていません。設定から許可してください。"
            return
        }
        if freeBytes > 0 && freeBytes < 10 * 1024 * 1024 {
            errorMessage = "空き容量が不足しているため録音できません。不要なメモを削除してください。"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            errorMessage = "録音を開始できませんでした。もう一度お試しください。"
            return
        }

        generation += 1
        confirmed = []
        provisional = []
        bookmarks = []
        elapsed = 0
        level = 0
        levelHistory = []
        isSilent = false
        isPaused = false
        wasInterrupted = false
        activeStore = store

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        let memo = Memo(
            title: "録音 \(formatter.string(from: Date()))",
            duration: 0,
            audioFileName: "audio.m4a",
            state: .recording
        )
        currentMemoID = memo.id
        store.addMemo(memo)

        do {
            try core.start(url: store.audioURL(memo))
        } catch {
            store.deleteMemo(memo.id)
            currentMemoID = nil
            activeStore = nil
            errorMessage = "録音を開始できませんでした。マイクの許可を確認してください。"
            return
        }

        isRecording = true
        if freeBytes > 0 && freeBytes < 200 * 1024 * 1024 {
            errorMessage = "空き容量が少なくなっています。長時間の録音は途中で止まる可能性があります。"
        }
        saveSnapshot(store: store)
        startTicking()
    }

    func pause() {
        guard isRecording, !isPaused else { return }
        core.pause()
        isPaused = true
        isSilent = false
        level = 0
        if let activeStore {
            saveSnapshot(store: activeStore)
        }
    }

    func resume() {
        guard isRecording, isPaused else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            try core.resume()
            isPaused = false
            wasInterrupted = false
        } catch {
            errorMessage = "録音を再開できませんでした。もう一度お試しください。"
        }
    }

    func stop(store: Store) -> Memo? {
        guard isRecording, let memoID = currentMemoID else { return nil }
        generation += 1
        tickTask?.cancel()
        tickTask = nil
        liveTask?.cancel()
        liveTask = nil
        isTranscribingLive = false
        core.stop()
        elapsed = core.elapsed
        isRecording = false
        isPaused = false
        isSilent = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        guard var memo = store.memo(memoID) else {
            currentMemoID = nil
            activeStore = nil
            return nil
        }
        memo.duration = elapsed
        memo.bookmarks = bookmarks
        memo.segments = (confirmed + provisional).sorted { $0.start < $1.start }
        memo.state = .queued
        memo.errorMessage = core.hasWriteFailure
            ? "録音データの一部を保存できませんでした。空き容量を確認してください。"
            : nil
        store.updateMemo(memo)
        currentMemoID = nil
        activeStore = nil
        store.enqueueTranscription(memoID: memo.id)
        return store.memo(memo.id) ?? memo
    }

    func cancel(store: Store) {
        generation += 1
        tickTask?.cancel()
        tickTask = nil
        liveTask?.cancel()
        liveTask = nil
        isTranscribingLive = false
        if isRecording {
            core.stop()
        }
        if let currentMemoID {
            store.deleteMemo(currentMemoID)
        }
        currentMemoID = nil
        activeStore = nil
        isRecording = false
        isPaused = false
        elapsed = 0
        level = 0
        isSilent = false
        confirmed = []
        provisional = []
        bookmarks = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startTicking() {
        tickTask?.cancel()
        let currentGeneration = generation
        tickTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.generation == currentGeneration, self.isRecording else { return }
                tick += 1
                if !self.isPaused {
                    self.elapsed = self.core.elapsed
                    self.level = max(self.core.level, self.level * 0.65)
                    self.levelHistory.append(self.level)
                    if self.levelHistory.count > 56 {
                        self.levelHistory.removeFirst(self.levelHistory.count - 56)
                    }
                    self.isSilent = self.elapsed > 3 && self.elapsed - self.core.silentSince > 5
                    if tick % 16 == 0 {
                        self.transcribeLiveWindow()
                    }
                }
                if tick % 20 == 0, let store = self.activeStore {
                    self.saveSnapshot(store: store)
                }
            }
        }
    }

    private func transcribeLiveWindow() {
        guard isRecording, !isPaused, !isTranscribingLive else { return }
        let confirmedEnd = confirmed.last?.end ?? 0
        let windowStart = max(confirmedEnd, elapsed - 30)
        guard elapsed - windowStart >= 2 else { return }
        let snapshot = core.snapshot(from: windowStart)
        guard snapshot.samples.count >= 32000 else { return }
        isTranscribingLive = true
        let currentGeneration = generation
        let languageValue = UserDefaults.standard.string(forKey: "language") ?? "auto"
        let language = languageValue == "auto" || languageValue.isEmpty ? nil : languageValue

        liveTask = Task { [weak self] in
            guard let self else { return }
            do {
                let segments = try await TranscriptionService.shared.transcribeLive(
                    samples: snapshot.samples,
                    language: language
                )
                guard self.generation == currentGeneration, self.isRecording else {
                    self.isTranscribingLive = false
                    return
                }
                let offsetSegments = segments.map { segment in
                    Segment(
                        start: segment.start + snapshot.startTime,
                        end: min(segment.end + snapshot.startTime, snapshot.elapsed),
                        speakerID: nil,
                        text: segment.text
                    )
                }.filter { $0.start >= confirmedEnd - 0.5 && $0.end > $0.start }
                let cutoff = snapshot.elapsed - 2
                let newlyConfirmed = offsetSegments.filter { $0.end <= cutoff }
                let stillProvisional = offsetSegments.filter { $0.end > cutoff }
                for segment in newlyConfirmed where segment.start >= (self.confirmed.last?.end ?? 0) - 0.5 {
                    self.confirmed.append(segment)
                }
                self.confirmed.sort { $0.start < $1.start }
                self.provisional = stillProvisional
                let newConfirmedEnd = self.confirmed.last?.end ?? 0
                self.core.trim(before: max(newConfirmedEnd - 5, self.elapsed - 35))
                if self.errorMessage != nil && !(self.freeBytes > 0 && self.freeBytes < 200 * 1024 * 1024) {
                    self.errorMessage = nil
                }
                if let store = self.activeStore {
                    self.saveSnapshot(store: store)
                }
            } catch {
                guard self.generation == currentGeneration, self.isRecording else {
                    self.isTranscribingLive = false
                    return
                }
                self.errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? "リアルタイム文字起こしに失敗しました。録音は継続しています。"
            }
            self.isTranscribingLive = false
        }
    }

    private func saveSnapshot(store: Store) {
        guard let currentMemoID, var memo = store.memo(currentMemoID) else { return }
        memo.duration = elapsed
        memo.bookmarks = bookmarks
        memo.segments = (confirmed + provisional).sorted { $0.start < $1.start }
        memo.state = .recording
        store.updateMemo(memo)
    }

    private func handleInterruption(typeValue: UInt?, optionsValue: UInt?) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            if isRecording && !isPaused {
                wasInterrupted = true
                pause()
            }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
            if wasInterrupted && options.contains(.shouldResume) {
                resume()
            }
            wasInterrupted = false
        @unknown default:
            break
        }
    }
}
