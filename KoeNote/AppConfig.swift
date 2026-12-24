import Foundation

enum AppConfig {
    static let repositoryURL = "https://github.com/moko-work/koe-note"
    static let discordURL = ""
    static let references: [(name: String, note: String, url: String)] = [
        (
            name: "WhisperKit",
            note: "端末内での音声文字起こしに利用しています。",
            url: "https://github.com/argmaxinc/argmax-oss-swift"
        ),
        (
            name: "SpeakerKit",
            note: "話者の識別に利用しています。",
            url: "https://github.com/argmaxinc/argmax-oss-swift"
        ),
        (
            name: "chibi-tts",
            note: "読み上げの音声合成に利用しています。",
            url: "https://github.com/simulacra-inc/chibi-tts"
        ),
        (
            name: "chibi-yomi",
            note: "読み上げの読みとアクセントに利用しています。",
            url: "https://github.com/simulacra-inc/chibi-yomi"
        ),
        (
            name: "chibi-runtime",
            note: "読み上げモデルの実行環境に利用しています。",
            url: "https://github.com/simulacra-inc/chibi-runtime"
        )
    ]
}
