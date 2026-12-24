import AVFoundation
import Foundation
import SpeakerKit
import WhisperKit

enum TranscriptionError: LocalizedError {
    case modelFailed
    case speakerModelFailed
    case transcriptionFailed
    case diarizationFailed
    case audioLoadFailed

    var errorDescription: String? {
        switch self {
        case .modelFailed:
            return "文字起こしモデルの準備に失敗しました。通信環境と空き容量を確認してください。"
        case .speakerModelFailed:
            return "話者識別モデルの準備に失敗しました。通信環境と空き容量を確認してください。"
        case .transcriptionFailed:
            return "文字起こしに失敗しました。もう一度お試しください。"
        case .diarizationFailed:
            return "話者の識別に失敗しました。話者識別をオフにして再度お試しください。"
        case .audioLoadFailed:
            return "音声ファイルを読み込めませんでした。対応していない形式の可能性があります。"
        }
    }
}

@MainActor
final class TranscriptionService: ObservableObject {
    static let shared = TranscriptionService()

    @Published var modelState: String
    @Published var speakerState: String

    private var whisperKit: WhisperKit?
    private var loadedVariant: String?
    private var isLoadingWhisper = false
    private var speakerKit: SpeakerKit?
    private var isLoadingSpeaker = false

    private init() {
        let selected = WhisperModel(rawValue: UserDefaults.standard.string(forKey: "whisperModel") ?? "") ?? .small
        modelState = Self.folderHasFiles(Self.modelFolder(selected)) ? "準備完了" : "未ダウンロード"
        speakerState = Self.folderHasFiles(Self.speakerFolder) ? "準備完了" : "未ダウンロード"
    }

    nonisolated static var downloadBase: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("KoeNote", isDirectory: true)
    }

    private nonisolated static var speakerFolder: URL {
        downloadBase
            .appendingPathComponent("models/argmaxinc/speakerkit-coreml", isDirectory: true)
    }

    private nonisolated static func modelFolder(_ model: WhisperModel) -> URL {
        downloadBase
            .appendingPathComponent("models/argmaxinc/whisperkit-coreml/openai_whisper-\(model.variant)", isDirectory: true)
    }

    private nonisolated static func folderHasFiles(_ url: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }
        for case let file as URL in enumerator {
            if (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                return true
            }
        }
        return false
    }

    private nonisolated static func folderBytes(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    func isModelDownloaded(_ model: WhisperModel) -> Bool {
        Self.folderHasFiles(Self.modelFolder(model))
    }

    func modelBytes(_ model: WhisperModel) -> Int64 {
        Self.folderBytes(Self.modelFolder(model))
    }

    func downloadModel(_ model: WhisperModel) async {
        if isModelDownloaded(model) && loadedVariant == model.variant {
            modelState = "準備完了"
            return
        }
        modelState = "ダウンロード中"
        do {
            _ = try await ensureWhisper(model)
            modelState = "準備完了"
        } catch {
            modelState = "失敗"
        }
    }

    func deleteModel(_ model: WhisperModel) {
        try? FileManager.default.removeItem(at: Self.modelFolder(model))
        if loadedVariant == model.variant {
            whisperKit = nil
            loadedVariant = nil
        }
        let selected = WhisperModel(rawValue: UserDefaults.standard.string(forKey: "whisperModel") ?? "") ?? .small
        if selected == model {
            modelState = "未ダウンロード"
        }
    }

    var isSpeakerDownloaded: Bool {
        Self.folderHasFiles(Self.speakerFolder)
    }

    var speakerBytes: Int64 {
        Self.folderBytes(Self.speakerFolder)
    }

    func downloadSpeakerModel() async {
        speakerState = "ダウンロード中"
        do {
            _ = try await ensureSpeaker()
            speakerState = "準備完了"
        } catch {
            speakerState = "失敗"
        }
    }

    func deleteSpeakerModel() {
        try? FileManager.default.removeItem(at: Self.speakerFolder)
        speakerKit = nil
        speakerState = "未ダウンロード"
    }

    func transcribeFile(
        at url: URL,
        language: String?,
        diarize: Bool,
        progress: @escaping (Double, String) -> Void
    ) async throws -> (segments: [Segment], speakers: [Speaker], language: String?) {
        let model = WhisperModel(rawValue: UserDefaults.standard.string(forKey: "whisperModel") ?? "") ?? .small
        progress(0.02, "モデルを準備中")
        let kit: WhisperKit
        do {
            kit = try await ensureWhisper(model)
            modelState = "準備完了"
        } catch {
            modelState = "失敗"
            throw TranscriptionError.modelFailed
        }

        let duration = await Self.audioDuration(url)
        progress(0.05, "文字起こし中")
        let options = DecodingOptions(
            task: .transcribe,
            language: language,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            wordTimestamps: true,
            chunkingStrategy: .vad
        )
        let overallProgress = kit.progress
        let results: [TranscriptionResult]
        do {
            results = try await kit.transcribe(
                audioPath: url.path,
                decodeOptions: options,
                callback: { _ in
                    let fraction = 0.05 + min(max(overallProgress.fractionCompleted, 0), 1) * (diarize ? 0.7 : 0.9)
                    Task { @MainActor in
                        progress(fraction, "文字起こし中")
                    }
                    return true
                }
            )
        } catch {
            throw TranscriptionError.transcriptionFailed
        }

        let detectedLanguage = results.first?.language ?? language
        var segments = Self.plainSegments(results, duration: duration)
        var speakers: [Speaker] = []

        if diarize {
            progress(0.78, "話者を識別中")
            let samples: [Float]
            do {
                let path = url.path
                samples = try await Task.detached(priority: .userInitiated) {
                    try AudioProcessor.loadAudioAsFloatArray(fromPath: path)
                }.value
            } catch {
                throw TranscriptionError.audioLoadFailed
            }
            do {
                let speaker = try await ensureSpeaker()
                speakerState = "準備完了"
                let diarization = try await speaker.diarize(audioArray: samples)
                let speakerSegments = diarization.addSpeakerInfo(to: results)
                let converted = Self.speakerSegments(speakerSegments, duration: duration)
                if !converted.segments.isEmpty {
                    segments = converted.segments
                    speakers = converted.speakers
                }
            } catch let error as TranscriptionError {
                throw error
            } catch {
                if !isSpeakerDownloaded {
                    speakerState = "失敗"
                    throw TranscriptionError.speakerModelFailed
                }
                throw TranscriptionError.diarizationFailed
            }
        }

        progress(1.0, "完了")
        return (segments: segments, speakers: speakers, language: detectedLanguage)
    }

    func transcribeLive(samples: [Float], language: String?) async throws -> [Segment] {
        guard samples.count >= 8000 else { return [] }
        let model = WhisperModel(rawValue: UserDefaults.standard.string(forKey: "whisperModel") ?? "") ?? .small
        let kit: WhisperKit
        do {
            kit = try await ensureWhisper(model)
            modelState = "準備完了"
        } catch {
            modelState = "失敗"
            throw TranscriptionError.modelFailed
        }
        let options = DecodingOptions(
            task: .transcribe,
            language: language,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            wordTimestamps: false
        )
        do {
            let results = try await kit.transcribe(audioArray: samples, decodeOptions: options)
            let duration = Double(samples.count) / 16000.0
            return Self.plainSegments(results, duration: duration)
        } catch {
            throw TranscriptionError.transcriptionFailed
        }
    }

    private func ensureWhisper(_ model: WhisperModel) async throws -> WhisperKit {
        while isLoadingWhisper {
            try await Task.sleep(nanoseconds: 200_000_000)
            if let whisperKit, loadedVariant == model.variant {
                return whisperKit
            }
        }
        if let whisperKit, loadedVariant == model.variant {
            return whisperKit
        }
        isLoadingWhisper = true
        defer { isLoadingWhisper = false }
        try FileManager.default.createDirectory(at: Self.downloadBase, withIntermediateDirectories: true)
        let config = WhisperKitConfig(
            model: model.variant,
            downloadBase: Self.downloadBase,
            verbose: false,
            download: true
        )
        let kit = try await WhisperKit(config)
        whisperKit = kit
        loadedVariant = model.variant
        return kit
    }

    private func ensureSpeaker() async throws -> SpeakerKit {
        while isLoadingSpeaker {
            try await Task.sleep(nanoseconds: 200_000_000)
            if let speakerKit {
                return speakerKit
            }
        }
        if let speakerKit {
            return speakerKit
        }
        isLoadingSpeaker = true
        defer { isLoadingSpeaker = false }
        try FileManager.default.createDirectory(at: Self.downloadBase, withIntermediateDirectories: true)
        let kit = try await SpeakerKit(PyannoteConfig(downloadBase: Self.downloadBase.path))
        speakerKit = kit
        return kit
    }

    private nonisolated static func audioDuration(_ url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = duration.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    private nonisolated static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func plainSegments(_ results: [TranscriptionResult], duration: Double?) -> [Segment] {
        var segments: [Segment] = []
        for result in results {
            for segment in result.segments {
                let text = cleaned(segment.text)
                let start = Double(segment.start)
                var end = Double(segment.end)
                if text.isEmpty || start < 0 { continue }
                if let duration, start >= duration { continue }
                if let duration { end = min(end, duration) }
                if end < start { end = start }
                segments.append(Segment(start: start, end: end, speakerID: nil, text: text))
            }
        }
        return segments.sorted { $0.start < $1.start }
    }

    private nonisolated static func speakerSegments(
        _ speakerSegments: [[SpeakerSegment]],
        duration: Double?
    ) -> (segments: [Segment], speakers: [Speaker]) {
        var segments: [Segment] = []
        var speakerIDs = Set<Int>()
        for group in speakerSegments {
            for segment in group {
                let text = cleaned(segment.text)
                let start = Double(segment.startTime)
                var end = Double(segment.endTime)
                if text.isEmpty || start < 0 { continue }
                if let duration, start >= duration { continue }
                if let duration { end = min(end, duration) }
                if end < start { end = start }
                var speakerID: Int?
                if case .speakerId(let id) = segment.speaker {
                    speakerID = id
                    speakerIDs.insert(id)
                }
                segments.append(Segment(start: start, end: end, speakerID: speakerID, text: text))
            }
        }
        segments.sort { $0.start < $1.start }
        let speakers = speakerIDs.sorted().map { Speaker(id: $0, name: "話者\($0 + 1)") }
        return (segments: segments, speakers: speakers)
    }
}
