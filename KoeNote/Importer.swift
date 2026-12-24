import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum ImportError: LocalizedError {
    case unsupported
    case copyFailed
    case extractFailed

    var errorDescription: String? {
        switch self {
        case .unsupported:
            return "対応していないファイル形式です。音声または動画ファイルを選んでください。"
        case .copyFailed:
            return "ファイルを読み込めませんでした。もう一度お試しください。"
        case .extractFailed:
            return "動画から音声を取り出せませんでした。別のファイルでお試しください。"
        }
    }
}

enum Importer {
    struct Result {
        var fileName: String
        var duration: Double
        var title: String
    }

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "3gp"]
    private static let audioExtensions: Set<String> = ["m4a", "mp3", "wav", "aac", "caf", "aiff", "aif", "flac", "ogg", "opus", "amr", "wma"]

    static func duration(of url: URL) -> Double {
        let asset = AVURLAsset(url: url)
        let seconds = asset.duration.seconds
        return seconds.isFinite && seconds > 0 ? seconds : 0
    }

    static func importFile(_ source: URL, into directory: URL) async throws -> Result {
        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                source.stopAccessingSecurityScopedResource()
            }
        }
        let ext = source.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)
        let isVideo = videoExtensions.contains(ext)
            || (type?.conforms(to: .movie) ?? false)
            || (type?.conforms(to: .video) ?? false)
        let isAudio = audioExtensions.contains(ext)
            || (type?.conforms(to: .audio) ?? false)
        guard isVideo || isAudio else {
            throw ImportError.unsupported
        }
        let title = source.deletingPathExtension().lastPathComponent
        let duration = duration(of: source)
        let destination = directory.appendingPathComponent("audio.m4a")

        if isAudio && !isVideo {
            let name = "audio.\(ext.isEmpty ? "m4a" : ext)"
            let target = directory.appendingPathComponent(name)
            do {
                if FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.removeItem(at: target)
                }
                try FileManager.default.copyItem(at: source, to: target)
                return Result(
                    fileName: name,
                    duration: duration,
                    title: title.isEmpty ? "読み込みメモ" : title
                )
            } catch {
                throw ImportError.copyFailed
            }
        }
        if await exportM4A(from: source, to: destination) {
            let exportedDuration = self.duration(of: destination)
            return Result(
                fileName: "audio.m4a",
                duration: exportedDuration > 0 ? exportedDuration : duration,
                title: title.isEmpty ? "読み込みメモ" : title
            )
        }
        if isVideo {
            throw ImportError.extractFailed
        }
        let fallbackName = "audio.\(ext.isEmpty ? "m4a" : ext)"
        let fallback = directory.appendingPathComponent(fallbackName)
        do {
            if FileManager.default.fileExists(atPath: fallback.path) {
                try FileManager.default.removeItem(at: fallback)
            }
            try FileManager.default.copyItem(at: source, to: fallback)
        } catch {
            throw ImportError.copyFailed
        }
        return Result(
            fileName: fallbackName,
            duration: duration,
            title: title.isEmpty ? "読み込みメモ" : title
        )
    }

    private static func exportM4A(from source: URL, to destination: URL) async -> Bool {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            return false
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        session.outputURL = destination
        session.outputFileType = .m4a
        session.shouldOptimizeForNetworkUse = false
        return await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume(returning: session.status == .completed)
            }
        }
    }
}
