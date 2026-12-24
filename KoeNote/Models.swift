import Foundation

struct Speaker: Codable, Identifiable, Hashable {
    var id: Int
    var name: String

    init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

struct Segment: Codable, Identifiable, Hashable {
    var id: UUID
    var start: Double
    var end: Double
    var speakerID: Int?
    var text: String

    init(id: UUID = UUID(), start: Double, end: Double, speakerID: Int? = nil, text: String) {
        self.id = id
        self.start = start
        self.end = end
        self.speakerID = speakerID
        self.text = text
    }
}

struct Bookmark: Codable, Identifiable, Hashable {
    var id: UUID
    var time: Double
    var label: String

    init(id: UUID = UUID(), time: Double, label: String) {
        self.id = id
        self.time = time
        self.label = label
    }
}

enum MemoState: String, Codable {
    case recording
    case queued
    case processing
    case done
    case failed
}

struct Memo: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var duration: Double
    var audioFileName: String
    var language: String?
    var speakers: [Speaker]
    var segments: [Segment]
    var bookmarks: [Bookmark]
    var state: MemoState
    var errorMessage: String?

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        duration: Double = 0,
        audioFileName: String = "audio.m4a",
        language: String? = nil,
        speakers: [Speaker] = [],
        segments: [Segment] = [],
        bookmarks: [Bookmark] = [],
        state: MemoState = .queued,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.duration = duration
        self.audioFileName = audioFileName
        self.language = language
        self.speakers = speakers
        self.segments = segments
        self.bookmarks = bookmarks
        self.state = state
        self.errorMessage = errorMessage
    }

    var preview: String {
        segments.first(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.text ?? ""
    }

    func speakerName(_ id: Int?) -> String {
        guard let id else { return "" }
        if let speaker = speakers.first(where: { $0.id == id }) {
            return speaker.name
        }
        return "話者\(id + 1)"
    }
}

struct Job: Identifiable, Hashable {
    var id: UUID
    var memoID: UUID
    var title: String
    var progress: Double
    var stage: String

    init(id: UUID = UUID(), memoID: UUID, title: String, progress: Double = 0, stage: String = "待機中") {
        self.id = id
        self.memoID = memoID
        self.title = title
        self.progress = progress
        self.stage = stage
    }
}

struct ReadItem: Codable, Identifiable, Hashable {
    var id: UUID
    var text: String
    var voice: String
    var createdAt: Date
    var audioFileName: String?

    init(id: UUID = UUID(), text: String, voice: String, createdAt: Date = Date(), audioFileName: String? = nil) {
        self.id = id
        self.text = text
        self.voice = voice
        self.createdAt = createdAt
        self.audioFileName = audioFileName
    }
}

enum WhisperModel: String, CaseIterable, Identifiable {
    case tiny
    case base
    case small
    case large

    var id: String { rawValue }

    var variant: String {
        switch self {
        case .tiny: return "tiny"
        case .base: return "base"
        case .small: return "small_216MB"
        case .large: return "large-v3-v20240930_626MB"
        }
    }

    var displayName: String {
        switch self {
        case .tiny: return "Tiny"
        case .base: return "Base"
        case .small: return "Small（推奨）"
        case .large: return "Large v3"
        }
    }

    var sizeMB: Int {
        switch self {
        case .tiny: return 75
        case .base: return 145
        case .small: return 216
        case .large: return 626
        }
    }

    var languages: Int { 100 }

    var note: String {
        switch self {
        case .tiny: return "最も軽く高速です。精度は低めです。"
        case .base: return "軽く高速です。短いメモに向いています。"
        case .small: return "精度と速度のバランスが良い標準モデルです。"
        case .large: return "最も高精度です。容量と処理時間が大きくなります。"
        }
    }
}
