import Foundation

enum ExportError: LocalizedError {
    case writeFailed
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .writeFailed: return "書き出しに失敗しました。空き容量を確認してください。"
        case .unsupportedFormat: return "対応していない書き出し形式です。"
        }
    }
}

enum Exporter {
    static func text(_ memo: Memo, timestamps: Bool, speakers: Bool) -> String {
        var lines: [String] = [memo.title, ""]
        for segment in sortedSegments(memo) {
            lines.append(line(memo, segment, timestamps: timestamps, speakers: speakers))
        }
        if !memo.bookmarks.isEmpty {
            lines.append("")
            lines.append("ブックマーク")
            for bookmark in memo.bookmarks.sorted(by: { $0.time < $1.time }) {
                lines.append("[\(clock(bookmark.time))] \(bookmark.label)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func markdown(_ memo: Memo, timestamps: Bool, speakers: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        var lines: [String] = [
            "# \(memo.title)",
            "",
            "- 作成日時: \(formatter.string(from: memo.createdAt))",
            "- 長さ: \(clock(memo.duration))"
        ]
        if let language = memo.language, !language.isEmpty {
            lines.append("- 言語: \(language)")
        }
        lines.append("")
        for segment in sortedSegments(memo) {
            var prefix = ""
            if timestamps {
                prefix += "**[\(clock(segment.start))]** "
            }
            if speakers {
                let name = memo.speakerName(segment.speakerID)
                if !name.isEmpty {
                    prefix += "**\(name)**: "
                }
            }
            lines.append(prefix + segment.text.trimmingCharacters(in: .whitespacesAndNewlines))
            lines.append("")
        }
        if !memo.bookmarks.isEmpty {
            lines.append("## ブックマーク")
            lines.append("")
            for bookmark in memo.bookmarks.sorted(by: { $0.time < $1.time }) {
                lines.append("- [\(clock(bookmark.time))] \(bookmark.label)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    static func srt(_ memo: Memo, speakers: Bool) -> String {
        var blocks: [String] = []
        for (index, segment) in sortedSegments(memo).enumerated() {
            let end = max(segment.end, segment.start + 0.5)
            var body = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if speakers {
                let name = memo.speakerName(segment.speakerID)
                if !name.isEmpty {
                    body = "\(name): \(body)"
                }
            }
            blocks.append("\(index + 1)\n\(srtClock(segment.start)) --> \(srtClock(end))\n\(body)")
        }
        if blocks.isEmpty { return "" }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    static func write(_ memo: Memo, format: String, timestamps: Bool, speakers: Bool) throws -> URL {
        let normalized = format.lowercased().trimmingCharacters(in: .whitespaces)
        let content: String
        let ext: String
        switch normalized {
        case "txt", "text":
            content = text(memo, timestamps: timestamps, speakers: speakers)
            ext = "txt"
        case "md", "markdown":
            content = markdown(memo, timestamps: timestamps, speakers: speakers)
            ext = "md"
        case "srt":
            content = srt(memo, speakers: speakers)
            ext = "srt"
        default:
            throw ExportError.unsupportedFormat
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("書き出し", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let base = sanitizedFileName(memo.title)
            var url = directory.appendingPathComponent("\(base).\(ext)")
            var counter = 2
            while FileManager.default.fileExists(atPath: url.path) {
                url = directory.appendingPathComponent("\(base)-\(counter).\(ext)")
                counter += 1
            }
            try content.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch let error as ExportError {
            throw error
        } catch {
            throw ExportError.writeFailed
        }
    }

    static func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "メモ" : cleaned
    }

    private static func sortedSegments(_ memo: Memo) -> [Segment] {
        memo.segments
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.start < $1.start }
    }

    private static func line(_ memo: Memo, _ segment: Segment, timestamps: Bool, speakers: Bool) -> String {
        var prefix = ""
        if timestamps {
            prefix += "[\(clock(segment.start))] "
        }
        if speakers {
            let name = memo.speakerName(segment.speakerID)
            if !name.isEmpty {
                prefix += "\(name): "
            }
        }
        return prefix + segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func clock(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    private static func srtClock(_ seconds: Double) -> String {
        let clamped = max(seconds, 0)
        let totalMilliseconds = Int((clamped * 1000).rounded())
        let hours = totalMilliseconds / 3_600_000
        let minutes = (totalMilliseconds % 3_600_000) / 60_000
        let secs = (totalMilliseconds % 60_000) / 1000
        let milliseconds = totalMilliseconds % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, milliseconds)
    }
}
