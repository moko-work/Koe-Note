import Foundation

@MainActor
final class Store: ObservableObject {
    @Published var memos: [Memo] = []
    @Published var jobs: [Job] = []
    @Published var readHistory: [ReadItem] = []
    @Published var recoveryMemo: Memo?

    private var isProcessingQueue = false
    private var queueTask: Task<Void, Never>?

    nonisolated static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    nonisolated static var memosURL: URL {
        documentsURL.appendingPathComponent("Memos", isDirectory: true)
    }

    nonisolated static var readAloudURL: URL {
        documentsURL.appendingPathComponent("読み上げ", isDirectory: true)
    }

    nonisolated static var exportsURL: URL {
        documentsURL.appendingPathComponent("書き出し", isDirectory: true)
    }

    private nonisolated static var readHistoryURL: URL {
        documentsURL.appendingPathComponent("read-history.json")
    }

    init() {
        let fileManager = FileManager.default
        for directory in [Self.memosURL, Self.readAloudURL, Self.exportsURL] {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        memos = Self.loadMemos()
        readHistory = Self.loadReadHistory()
        recoveryMemo = memos.first(where: { $0.state == .recording })

        var resumeIDs: [UUID] = []
        for index in memos.indices where memos[index].state == .queued || memos[index].state == .processing {
            memos[index].state = .queued
            memos[index].errorMessage = nil
            saveMemo(memos[index])
            resumeIDs.append(memos[index].id)
        }
        for id in resumeIDs {
            enqueueTranscription(memoID: id)
        }
    }

    func memo(_ id: UUID) -> Memo? {
        memos.first(where: { $0.id == id })
    }

    func audioURL(_ memo: Memo) -> URL {
        Self.memosURL
            .appendingPathComponent(memo.id.uuidString, isDirectory: true)
            .appendingPathComponent(memo.audioFileName)
    }

    func addMemo(_ memo: Memo) {
        if let index = memos.firstIndex(where: { $0.id == memo.id }) {
            memos[index] = memo
        } else {
            memos.insert(memo, at: 0)
        }
        saveMemo(memo)
    }

    func updateMemo(_ memo: Memo) {
        var updated = memo
        updated.updatedAt = Date()
        if let index = memos.firstIndex(where: { $0.id == updated.id }) {
            memos[index] = updated
        } else {
            memos.insert(updated, at: 0)
        }
        saveMemo(updated)
        if recoveryMemo?.id == updated.id && updated.state != .recording {
            recoveryMemo = nil
        }
    }

    func deleteMemo(_ id: UUID) {
        memos.removeAll(where: { $0.id == id })
        jobs.removeAll(where: { $0.memoID == id })
        if recoveryMemo?.id == id {
            recoveryMemo = nil
        }
        let directory = Self.memosURL.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
    }

    func renameMemo(_ id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var memo = memo(id) else { return }
        memo.title = trimmed
        updateMemo(memo)
        if let index = jobs.firstIndex(where: { $0.memoID == id }) {
            jobs[index].title = trimmed
        }
    }

    func enqueueTranscription(memoID: UUID) {
        guard let memo = memo(memoID) else { return }
        guard !jobs.contains(where: { $0.memoID == memoID }) else { return }
        var queued = memo
        queued.state = .queued
        queued.errorMessage = nil
        if let index = memos.firstIndex(where: { $0.id == memoID }) {
            memos[index] = queued
        }
        saveMemo(queued)
        jobs.append(Job(memoID: memoID, title: queued.title))
        startQueueIfNeeded()
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            var importedIDs: [UUID] = []
            for url in urls {
                let id = UUID()
                let directory = Self.memosURL.appendingPathComponent(id.uuidString, isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let result = try await Importer.importFile(url, into: directory)
                    let memo = Memo(
                        id: id,
                        title: result.title,
                        duration: result.duration,
                        audioFileName: result.fileName,
                        state: .queued
                    )
                    self.addMemo(memo)
                    importedIDs.append(id)
                } catch {
                    let title = url.deletingPathExtension().lastPathComponent
                    let message = (error as? LocalizedError)?.errorDescription
                        ?? "ファイルを読み込めませんでした。対応していない形式の可能性があります。"
                    let memo = Memo(
                        id: id,
                        title: title.isEmpty ? "読み込みメモ" : title,
                        state: .failed,
                        errorMessage: message
                    )
                    self.addMemo(memo)
                }
            }
            for id in importedIDs {
                self.enqueueTranscription(memoID: id)
            }
        }
    }

    func acceptRecovery() {
        guard var memo = recoveryMemo else { return }
        recoveryMemo = nil
        if memo.duration <= 0 {
            memo.duration = Importer.duration(of: audioURL(memo))
        }
        memo.state = .queued
        memo.errorMessage = nil
        updateMemo(memo)
        enqueueTranscription(memoID: memo.id)
    }

    func discardRecovery() {
        guard let memo = recoveryMemo else { return }
        recoveryMemo = nil
        deleteMemo(memo.id)
    }

    func addReadItem(_ item: ReadItem) {
        try? FileManager.default.createDirectory(at: Self.readAloudURL, withIntermediateDirectories: true)
        if let index = readHistory.firstIndex(where: { $0.id == item.id }) {
            readHistory[index] = item
        } else {
            readHistory.insert(item, at: 0)
        }
        saveReadHistory()
    }

    func deleteReadItem(_ id: UUID) {
        if let item = readHistory.first(where: { $0.id == id }),
           let fileName = item.audioFileName, !fileName.isEmpty {
            try? FileManager.default.removeItem(at: Self.readAloudURL.appendingPathComponent(fileName))
        }
        readHistory.removeAll(where: { $0.id == id })
        saveReadHistory()
    }

    func deleteAllMemos() {
        memos = []
        jobs = []
        recoveryMemo = nil
        try? FileManager.default.removeItem(at: Self.memosURL)
        try? FileManager.default.createDirectory(at: Self.memosURL, withIntermediateDirectories: true)
    }

    var totalBytes: Int64 {
        Self.folderBytes(Self.memosURL) + Self.folderBytes(Self.readAloudURL)
    }

    private func startQueueIfNeeded() {
        guard !isProcessingQueue else { return }
        isProcessingQueue = true
        queueTask = Task { [weak self] in
            guard let self else { return }
            while let job = self.jobs.first {
                await self.run(job)
                self.jobs.removeAll(where: { $0.id == job.id })
            }
            self.isProcessingQueue = false
            self.queueTask = nil
        }
    }

    private func run(_ job: Job) async {
        guard var memo = memo(job.memoID) else { return }
        memo.state = .processing
        memo.errorMessage = nil
        if let index = memos.firstIndex(where: { $0.id == memo.id }) {
            memos[index] = memo
        }
        saveMemo(memo)
        updateJob(job.id, progress: 0.01, stage: "準備中")

        let defaults = UserDefaults.standard
        let languageValue = defaults.string(forKey: "language") ?? "auto"
        let language = languageValue == "auto" || languageValue.isEmpty ? nil : languageValue
        let diarize = defaults.object(forKey: "diarize") as? Bool ?? true
        let url = audioURL(memo)
        let jobID = job.id

        do {
            let result = try await TranscriptionService.shared.transcribeFile(
                at: url,
                language: language,
                diarize: diarize
            ) { [weak self] progress, stage in
                Task { @MainActor in
                    self?.updateJob(jobID, progress: progress, stage: stage)
                }
            }
            guard var latest = self.memo(job.memoID) else { return }
            latest.segments = result.segments
            latest.speakers = result.speakers
            latest.language = result.language
            let fileDuration = Importer.duration(of: url)
            if fileDuration > 0 {
                latest.duration = fileDuration
            } else if let last = result.segments.last {
                latest.duration = max(latest.duration, last.end)
            }
            latest.state = .done
            latest.errorMessage = nil
            updateMemo(latest)
        } catch {
            guard var latest = self.memo(job.memoID) else { return }
            latest.state = .failed
            latest.errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "文字起こしに失敗しました。もう一度お試しください。"
            updateMemo(latest)
        }
    }

    private func updateJob(_ id: UUID, progress: Double, stage: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].progress = min(max(progress, 0), 1)
        jobs[index].stage = stage
    }

    private func saveMemo(_ memo: Memo) {
        let directory = Self.memosURL.appendingPathComponent(memo.id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(memo) else { return }
        try? data.write(to: directory.appendingPathComponent("memo.json"), options: .atomic)
    }

    private func saveReadHistory() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(readHistory) else { return }
        try? data.write(to: Self.readHistoryURL, options: .atomic)
    }

    private nonisolated static func loadMemos() -> [Memo] {
        let fileManager = FileManager.default
        guard let directories = try? fileManager.contentsOfDirectory(
            at: memosURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var loaded: [Memo] = []
        for directory in directories {
            let file = directory.appendingPathComponent("memo.json")
            guard let data = try? Data(contentsOf: file),
                  let memo = try? decoder.decode(Memo.self, from: data) else {
                continue
            }
            loaded.append(memo)
        }
        return loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private nonisolated static func loadReadHistory() -> [ReadItem] {
        guard let data = try? Data(contentsOf: readHistoryURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = (try? decoder.decode([ReadItem].self, from: data)) ?? []
        return items.sorted { $0.createdAt > $1.createdAt }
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
}
