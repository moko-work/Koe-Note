import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ThemeColor: String, CaseIterable, Identifiable {
    case orange, blue, green
    var id: String { rawValue }
    var label: String {
        switch self {
        case .orange: return "オレンジ"
        case .blue: return "ブルー"
        case .green: return "グリーン"
        }
    }
    var color: Color {
        switch self {
        case .orange:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 1.0, green: 0.624, blue: 0.039, alpha: 1)
                    : UIColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1)
            })
        case .blue:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0.039, green: 0.518, blue: 1.0, alpha: 1)
                    : UIColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1)
            })
        case .green:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0.188, green: 0.82, blue: 0.345, alpha: 1)
                    : UIColor(red: 0.204, green: 0.78, blue: 0.349, alpha: 1)
            })
        }
    }
    static var current: ThemeColor {
        ThemeColor(rawValue: UserDefaults.standard.string(forKey: "themeColor") ?? "") ?? .orange
    }
}

extension Color {
    static var themeAccent: Color { ThemeColor.current.color }
    static let pageBackground = Color(uiColor: .systemBackground)
    static let groupedBackground = Color(uiColor: .systemGroupedBackground)
    static let subtleBackground = Color(uiColor: .secondarySystemBackground)
    static let separatorColor = Color(uiColor: .separator)
}

enum Appearance {
    static func colorScheme(_ value: String) -> ColorScheme? {
        switch value {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
    static func label(_ value: String) -> String {
        switch value {
        case "light": return "ライト"
        case "dark": return "ダーク"
        default: return "システム"
        }
    }
}

enum Format {
    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total >= 3600 { return "\(total / 3600)時間\((total % 3600) / 60)分" }
        if total >= 60 { return "\(total / 60)分\(total % 60)秒" }
        return "\(total)秒"
    }

    static func date(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "今日 HH:mm"
        } else if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "昨日 HH:mm"
        } else if calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
            formatter.dateFormat = "M月d日 HH:mm"
        } else {
            formatter.dateFormat = "yyyy年M月d日 HH:mm"
        }
        return formatter.string(from: date)
    }

    static func bytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let units = ["バイト", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        if unit == 0 { return "\(bytes) バイト" }
        let text = value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
        return "\(text.hasSuffix(".0") ? String(text.dropLast(2)) : text) \(units[unit])"
    }

    static func languageName(_ code: String?) -> String {
        switch code {
        case "ja": return "日本語"
        case "en": return "英語"
        case "zh": return "中国語"
        case "ko": return "韓国語"
        case "fr": return "フランス語"
        case "de": return "ドイツ語"
        case "es": return "スペイン語"
        case nil, "auto": return "自動判定"
        case let other?: return other
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let onPick: ([URL]) -> Void
    let onError: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onError: onError)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onError: () -> Void

        init(onPick: @escaping ([URL]) -> Void, onError: @escaping () -> Void) {
            self.onPick = onPick
            self.onError = onError
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            var copies: [URL] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("koenote-import-\(UUID().uuidString)", isDirectory: true)
                let destination = directory.appendingPathComponent(url.lastPathComponent)
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: url, to: destination)
                    copies.append(destination)
                } catch {
                    continue
                }
            }
            if copies.isEmpty {
                onError()
            } else {
                onPick(copies)
            }
        }
    }
}
