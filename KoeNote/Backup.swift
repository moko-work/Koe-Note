import Foundation

enum BackupError: LocalizedError {
    case createFailed
    case invalidFile
    case restoreFailed

    var errorDescription: String? {
        switch self {
        case .createFailed:
            return "バックアップを作成できませんでした。空き容量を確認してください。"
        case .invalidFile:
            return "KoeNoteのバックアップファイルではありません。"
        case .restoreFailed:
            return "バックアップを復元できませんでした。ファイルが壊れている可能性があります。"
        }
    }
}

enum Backup {
    private static let magic = Data("KOENOTE1\n".utf8)

    private struct Manifest: Codable {
        var version: Int
        var createdAt: Date
        var memos: [Memo]
        var readHistory: [ReadItem]
        var files: [Entry]
    }

    private struct Entry: Codable {
        var path: String
        var size: Int64
    }

    @MainActor
    static func create(store: Store) throws -> URL {
        let fileManager = FileManager.default
        var entries: [Entry] = []
        var sources: [(path: String, url: URL)] = []

        for memo in store.memos {
            let url = store.audioURL(memo)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            let path = "Memos/\(memo.id.uuidString)/\(memo.audioFileName)"
            let size = fileSize(url)
            entries.append(Entry(path: path, size: size))
            sources.append((path: path, url: url))
        }
        for item in store.readHistory {
            guard let fileName = item.audioFileName, !fileName.isEmpty else { continue }
            let url = Store.readAloudURL.appendingPathComponent(fileName)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            if sources.contains(where: { $0.path == "読み上げ/\(fileName)" }) { continue }
            let path = "読み上げ/\(fileName)"
            entries.append(Entry(path: path, size: fileSize(url)))
            sources.append((path: path, url: url))
        }

        let manifest = Manifest(
            version: 1,
            createdAt: Date(),
            memos: store.memos,
            readHistory: store.readHistory,
            files: entries
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let manifestData = try? encoder.encode(manifest) else {
            throw BackupError.createFailed
        }

        try? fileManager.createDirectory(at: Store.exportsURL, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        var destination = Store.exportsURL
            .appendingPathComponent("KoeNote-バックアップ-\(formatter.string(from: Date())).koenote")
        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = Store.exportsURL
                .appendingPathComponent("KoeNote-バックアップ-\(formatter.string(from: Date()))-\(counter).koenote")
            counter += 1
        }

        guard fileManager.createFile(atPath: destination.path, contents: nil),
              let output = try? FileHandle(forWritingTo: destination) else {
            throw BackupError.createFailed
        }
        do {
            try output.write(contentsOf: magic)
            var length = UInt32(manifestData.count).bigEndian
            try output.write(contentsOf: Data(bytes: &length, count: 4))
            try output.write(contentsOf: manifestData)
            for source in sources {
                let input = try FileHandle(forReadingFrom: source.url)
                while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
                try input.close()
            }
            try output.close()
        } catch {
            try? output.close()
            try? fileManager.removeItem(at: destination)
            throw BackupError.createFailed
        }
        return destination
    }

    @MainActor
    static func restore(from url: URL, store: Store) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let fileManager = FileManager.default
        guard let input = try? FileHandle(forReadingFrom: url) else {
            throw BackupError.invalidFile
        }
        defer { try? input.close() }

        do {
            guard let header = try input.read(upToCount: magic.count), header == magic else {
                throw BackupError.invalidFile
            }
            guard let lengthData = try input.read(upToCount: 4), lengthData.count == 4 else {
                throw BackupError.invalidFile
            }
            let manifestLength = (UInt32(lengthData[0]) << 24)
                | (UInt32(lengthData[1]) << 16)
                | (UInt32(lengthData[2]) << 8)
                | UInt32(lengthData[3])
            guard manifestLength > 0, manifestLength <= 100 * 1024 * 1024,
                  let manifestData = try input.read(upToCount: Int(manifestLength)),
                  manifestData.count == Int(manifestLength) else {
                throw BackupError.invalidFile
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let manifest = try decoder.decode(Manifest.self, from: manifestData)
            guard manifest.version == 1 else {
                throw BackupError.invalidFile
            }

            var memoIDMap: [UUID: UUID] = [:]
            for memo in manifest.memos {
                memoIDMap[memo.id] = UUID()
            }
            var readFileNameMap: [String: String] = [:]
            var createdURLs: [URL] = []

            do {
                for entry in manifest.files {
                    guard entry.size >= 0 else { throw BackupError.invalidFile }
                    let destination = try destinationURL(
                        for: entry.path,
                        memoIDMap: memoIDMap,
                        readFileNameMap: &readFileNameMap
                    )
                    if let destination {
                        try fileManager.createDirectory(
                            at: destination.deletingLastPathComponent(),
                            withIntermediateDirectories: true
                        )
                        if fileManager.fileExists(atPath: destination.path) {
                            try fileManager.removeItem(at: destination)
                        }
                        guard fileManager.createFile(atPath: destination.path, contents: nil) else {
                            throw BackupError.restoreFailed
                        }
                        createdURLs.append(destination)
                        let output = try FileHandle(forWritingTo: destination)
                        var remaining = entry.size
                        while remaining > 0 {
                            let count = Int(min(remaining, 1024 * 1024))
                            guard let chunk = try input.read(upToCount: count), !chunk.isEmpty else {
                                try? output.close()
                                throw BackupError.invalidFile
                            }
                            try output.write(contentsOf: chunk)
                            remaining -= Int64(chunk.count)
                        }
                        try output.close()
                    } else {
                        let offset = try input.offset()
                        try input.seek(toOffset: offset + UInt64(entry.size))
                    }
                }
            } catch {
                for created in createdURLs {
                    try? fileManager.removeItem(at: created)
                }
                for newID in memoIDMap.values {
                    try? fileManager.removeItem(
                        at: Store.memosURL.appendingPathComponent(newID.uuidString, isDirectory: true)
                    )
                }
                throw error
            }

            var enqueueIDs: [UUID] = []
            for memo in manifest.memos {
                guard let newID = memoIDMap[memo.id] else { continue }
                var restored = memo
                restored.id = newID
                restored.updatedAt = Date()
                switch restored.state {
                case .recording, .queued, .processing:
                    restored.state = .queued
                    restored.errorMessage = nil
                    enqueueIDs.append(newID)
                case .done, .failed:
                    break
                }
                store.addMemo(restored)
            }
            for item in manifest.readHistory {
                var restored = item
                restored.id = UUID()
                if let fileName = item.audioFileName, let mapped = readFileNameMap[fileName] {
                    restored.audioFileName = mapped
                }
                store.addReadItem(restored)
            }
            for id in enqueueIDs {
                store.enqueueTranscription(memoID: id)
            }
        } catch let error as BackupError {
            throw error
        } catch {
            throw BackupError.restoreFailed
        }
    }

    private static func destinationURL(
        for path: String,
        memoIDMap: [UUID: UUID],
        readFileNameMap: inout [String: String]
    ) throws -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.contains(".."), !parts.contains("") else {
            throw BackupError.invalidFile
        }
        if parts.count == 3, parts[0] == "Memos",
           let oldID = UUID(uuidString: parts[1]),
           let newID = memoIDMap[oldID] {
            let fileName = parts[2]
            guard !fileName.contains("/") else { throw BackupError.invalidFile }
            return Store.memosURL
                .appendingPathComponent(newID.uuidString, isDirectory: true)
                .appendingPathComponent(fileName)
        }
        if parts.count == 2, parts[0] == "読み上げ" {
            let fileName = parts[1]
            if let mapped = readFileNameMap[fileName] {
                return Store.readAloudURL.appendingPathComponent(mapped)
            }
            var candidate = fileName
            if FileManager.default.fileExists(
                atPath: Store.readAloudURL.appendingPathComponent(candidate).path
            ) {
                candidate = "\(UUID().uuidString)-\(fileName)"
            }
            readFileNameMap[fileName] = candidate
            return Store.readAloudURL.appendingPathComponent(candidate)
        }
        return nil
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}
