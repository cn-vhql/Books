import SwiftUI
import UIKit

// MARK: - Reading theme

enum ReaderTheme: String, CaseIterable, Identifiable, Codable {
    case light
    case dark
    case sepia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "白天"
        case .dark: return "夜间"
        case .sepia: return "护眼"
        }
    }

    /// Background colour behind the text.
    var backgroundColor: Color {
        switch self {
        case .light: return Color(hex: "#FFFFFF")
        case .dark: return Color(hex: "#1B1B1D")
        case .sepia: return Color(hex: "#F5EBDC")
        }
    }

    var textColor: Color {
        switch self {
        case .light: return Color(hex: "#1F1F21")
        case .dark: return Color(hex: "#B8B8BC")
        case .sepia: return Color(hex: "#3B2F24")
        }
    }

    var secondaryColor: Color {
        switch self {
        case .light: return Color(hex: "#8A8A8E")
        case .dark: return Color(hex: "#6E6E73")
        case .sepia: return Color(hex: "#8A7A63")
        }
    }

    /// Colour of the chrome (bars, sheets) around the reading page.
    var chromeColor: Color {
        switch self {
        case .light: return Color(hex: "#FFFFFF")
        case .dark: return Color(hex: "#111112")
        case .sepia: return Color(hex: "#EFE3D1")
        }
    }

    var uiStyle: UIUserInterfaceStyle {
        switch self {
        case .dark: return .dark
        default: return .light
        }
    }
}

// MARK: - Highlight palette

enum HighlightColor: String, CaseIterable, Identifiable, Codable {
    case yellow, blue, green, pink, purple

    var id: String { rawValue }

    /// Koodo colour string, e.g. `background-#FEF3CD`.
    var koodoValue: String { "background-\(hex)" }

    var hex: String {
        switch self {
        case .yellow: return "#FEF3CD"
        case .blue: return "#D6E4FF"
        case .green: return "#D8F3DC"
        case .pink: return "#FFE0E6"
        case .purple: return "#EADCF8"
        }
    }

    /// Tint used by the Readium decoration.
    var tint: UIColor {
        switch self {
        case .yellow: return UIColor(hex: "#F7E7A6")
        case .blue: return UIColor(hex: "#BBD3FA")
        case .green: return UIColor(hex: "#BDE8C6")
        case .pink: return UIColor(hex: "#FBC9D4")
        case .purple: return UIColor(hex: "#D9C2F0")
        }
    }

    static func from(koodoValue: String) -> HighlightColor {
        let hex = koodoValue.split(separator: "-", maxSplits: 1).last.map(String.init) ?? ""
        return allCases.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame } ?? .yellow
    }
}

// MARK: - Reading preferences

struct ReadingSettings: Codable, Equatable {
    var theme: ReaderTheme = .light
    var fontSize: Double = 19
    var lineHeight: Double = 1.75
    var fontFamilyKey: String = "system"
    var pageTurnStyle: PageTurnStyle = .curl
    var textAlignment: TextAlignOption = .justify
    var letterSpacing: Double = 0
    var paragraphSpacing: Double = 0.8
    var darkModeFollow: Bool = true
    var lastHighlightColor: HighlightColor = .yellow

    static let defaultFontSizes: [Double] = [14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 26, 28, 30, 32]

    /// `fontSize` is stored in points for the plain-text reader, but Readium
    /// expects a multiplier where 1.0 means 100% of the publisher's base size.
    /// Passing points straight through produced `--USER__fontSize: 1900%` and
    /// a blank page.
    static let fontSizeBaseline: Double = 19

    var readiumFontSize: Double {
        fontSize / Self.fontSizeBaseline
    }
}

enum PageTurnStyle: String, CaseIterable, Identifiable, Codable {
    case curl      // 仿真
    case slide     // 平移
    case none      // 无动画
    case scroll    // 滚动

    var id: String { rawValue }

    var title: String {
        switch self {
        case .curl: return "仿真"
        case .slide: return "平移"
        case .none: return "无动画"
        case .scroll: return "滚动"
        }
    }
}

enum TextAlignOption: String, CaseIterable, Identifiable, Codable {
    case justify
    case left

    var id: String { rawValue }

    var title: String {
        switch self {
        case .justify: return "两端对齐"
        case .left: return "左对齐"
        }
    }
}

/// A font choice mapped onto Readium's `FontFamily` and a system fallback.
struct FontChoice: Identifiable, Hashable {
    let key: String
    let title: String
    let readiumName: String?
    let systemName: String?

    var id: String { key }

    static let all: [FontChoice] = [
        FontChoice(key: "system", title: "系统", readiumName: nil, systemName: nil),
        FontChoice(key: "serif", title: "宋体", readiumName: "serif", systemName: "Songti SC"),
        FontChoice(key: "sans", title: "黑体", readiumName: "sans-serif", systemName: "PingFang SC"),
        FontChoice(key: "kai", title: "楷体", readiumName: nil, systemName: "Kaiti SC"),
        FontChoice(key: "georgia", title: "Georgia", readiumName: "Georgia", systemName: "Georgia"),
        FontChoice(key: "palatino", title: "Palatino", readiumName: "Palatino", systemName: "Palatino"),
    ]

    static func choice(for key: String) -> FontChoice {
        all.first { $0.key == key } ?? all[0]
    }
}

// MARK: - UIKit colour helper

extension UIColor {
    convenience init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: text).scanHexInt64(&value)
        let r, g, b, a: Double
        switch text.count {
        case 8:
            a = Double((value >> 24) & 0xFF) / 255
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        default:
            a = 1
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        }
        self.init(red: r, green: g, blue: b, alpha: a)
    }
}

extension Color {
    init(hex: String) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// The app accent, matching WeRead's warm green.
    static let brand = Color(hex: "#2C8C6A")
    static let brandSoft = Color(hex: "#E8F4EF")
}

// MARK: - Time formatting

enum RelativeTime {
    static func text(fromJSONDate raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let year = object["year"] as? Int,
              let month = object["month"] as? Int,
              let day = object["day"] as? Int
        else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        let calendar = Calendar.current
        guard let date = calendar.date(from: components) else { return nil }
        return format(date)
    }

    static func text(fromMilliseconds value: Int64?) -> String? {
        guard let value, value > 0 else { return nil }
        // Tolerate both second and millisecond timestamps.
        let seconds = value > 100_000_000_000 ? Double(value) / 1000 : Double(value)
        return format(Date(timeIntervalSince1970: seconds))
    }

    static func format(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
            return "今天 " + formatter.string(from: date)
        }
        if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "HH:mm"
            return "昨天 " + formatter.string(from: date)
        }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            formatter.dateFormat = "M月d日"
        } else {
            formatter.dateFormat = "yyyy年M月d日"
        }
        return formatter.string(from: date)
    }
}

extension Int64 {
    var fileSizeText: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: self)
    }
}
