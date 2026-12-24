import Foundation
import WebKit

enum SpeechEngineError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

// アプリ内のファイルを koe:// スキームでWebViewへ渡す
final class SpeechEngineSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(SpeechEngineError.failed("読み込みに失敗しました"))
            return
        }
        let path = url.path
        let fileURL: URL?
        if path.hasPrefix("/models/") || path.hasPrefix("/engine/") {
            fileURL = Self.bundleFile(String(path.dropFirst()))
        } else {
            fileURL = nil
        }
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else {
            task.didFailWithError(SpeechEngineError.failed("ファイルが見つかりませんでした"))
            return
        }
        let response = URLResponse(
            url: url,
            mimeType: Self.mimeType(for: path),
            expectedContentLength: data.count,
            textEncodingName: nil
        )
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private static func bundleFile(_ relativePath: String) -> URL? {
        let parts = relativePath.split(separator: "/").map(String.init)
        guard let file = parts.last, !parts.contains("..") else { return nil }
        let directory = parts.dropLast().joined(separator: "/")
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: directory)
    }

    private static func mimeType(for path: String) -> String {
        if path.hasSuffix(".html") { return "text/html" }
        if path.hasSuffix(".mjs") || path.hasSuffix(".js") { return "text/javascript" }
        if path.hasSuffix(".wasm") { return "application/wasm" }
        if path.hasSuffix(".tsv") { return "text/tab-separated-values" }
        if path.hasSuffix(".json") { return "application/json" }
        if path.hasSuffix(".txt") { return "text/plain" }
        return "application/octet-stream"
    }
}

// WebView側の保持で循環しないよう弱参照で受ける
private final class SpeechEngineMessageProxy: NSObject, WKScriptMessageHandler {
    weak var engine: SpeechEngine?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        let engine = self.engine
        Task { @MainActor [weak engine] in
            engine?.handleMessage(body)
        }
    }
}

@MainActor
final class SpeechEngine: NSObject, ObservableObject {
    @Published var isReady = false
    @Published var statusMessage = "準備中"

    private var webView: WKWebView?
    private var proxy: SpeechEngineMessageProxy?
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var booted = false
    private var bootWaiters: [CheckedContinuation<Void, Error>] = []
    private var generation = 0

    func start() {
        guard webView == nil else { return }
        generation += 1
        statusMessage = "準備中"
        isReady = false
        booted = false
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(SpeechEngineSchemeHandler(), forURLScheme: "koe")
        let proxy = SpeechEngineMessageProxy()
        proxy.engine = self
        self.proxy = proxy
        config.userContentController.add(proxy, name: "koe")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        view.isHidden = true
        webView = view
        if let url = URL(string: "koe://app/engine/index.html") {
            view.load(URLRequest(url: url))
        }
        Task { await initialize() }
    }

    func restart() {
        failAll(SpeechEngineError.failed("音声エンジンを起動できませんでした"))
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "koe")
        webView = nil
        proxy = nil
        start()
    }

    func speak(text: String, voice: String, speed: Double, pitch: Double) async throws -> (wav: Data, seconds: Double) {
        let payload: [String: Any] = [
            "type": "speak",
            "text": text,
            "voice": ["yamato", "mio"].contains(voice) ? voice : "mio",
            "speed": speed,
            "pitch": pitch,
        ]
        let result = try await command(payload)
        guard let base64 = result["wav"] as? String,
              let wav = Data(base64Encoded: base64) else {
            throw SpeechEngineError.failed("音声の生成に失敗しました")
        }
        isReady = true
        statusMessage = "準備完了"
        return (wav, result["seconds"] as? Double ?? 0)
    }

    private func initialize() async {
        do {
            _ = try await command(["type": "init"])
            isReady = true
            statusMessage = "準備完了"
        } catch {
            isReady = false
            statusMessage = "失敗（\(error.localizedDescription)）"
        }
    }

    private func failAll(_ error: Error) {
        let waiters = bootWaiters
        bootWaiters = []
        waiters.forEach { $0.resume(throwing: error) }
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: error) }
    }

    private func command(_ payload: [String: Any]) async throws -> [String: Any] {
        if webView == nil { start() }
        if !booted {
            let current = generation
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                bootWaiters.append(cont)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    guard let self, self.generation == current, !self.booted else { return }
                    let waiters = self.bootWaiters
                    self.bootWaiters = []
                    waiters.forEach {
                        $0.resume(throwing: SpeechEngineError.failed("エンジンの読み込みに失敗しました"))
                    }
                }
            }
        }
        let id = UUID().uuidString
        var body = payload
        body["id"] = id
        let json = try JSONSerialization.data(withJSONObject: body)
        let base64 = json.base64EncodedString()
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            webView?.evaluateJavaScript("window.koeCommand('\(base64)')") { [weak self] _, error in
                guard error != nil else { return }
                Task { @MainActor in
                    if let waiting = self?.pending.removeValue(forKey: id) {
                        waiting.resume(throwing: SpeechEngineError.failed("エンジンの読み込みに失敗しました"))
                    }
                }
            }
        }
    }

    fileprivate func handleMessage(_ rawBody: Any) {
        guard let body = rawBody as? [String: Any],
              let type = body["type"] as? String else { return }
        if type == "boot" {
            booted = true
            let waiters = bootWaiters
            bootWaiters = []
            waiters.forEach { $0.resume() }
            return
        }
        if type == "bootError" {
            let stage = body["stage"] as? String ?? "エンジンの読み込み"
            if !booted {
                let waiters = bootWaiters
                bootWaiters = []
                waiters.forEach {
                    $0.resume(throwing: SpeechEngineError.failed("\(stage)に失敗しました"))
                }
            }
            if !isReady {
                statusMessage = "失敗（\(stage)に失敗しました）"
            }
            return
        }
        guard let id = body["id"] as? String,
              let cont = pending.removeValue(forKey: id) else { return }
        if type == "error" {
            let message = body["message"] as? String ?? "音声の生成に失敗しました"
            if !isReady {
                statusMessage = "失敗（\(message)）"
            }
            cont.resume(throwing: SpeechEngineError.failed(message))
        } else {
            cont.resume(returning: body)
        }
    }
}
