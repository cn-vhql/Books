import Foundation

/// A chapter of a plain-text book.
struct TextChapter: Identifiable, Equatable {
    let index: Int
    let title: String
    let body: String

    var id: Int { index }

    var wordCount: Int { body.count }
}

/// Parsed plain-text book: an ordered list of chapters plus bookkeeping.
struct TextBook: Equatable {
    let chapters: [TextChapter]
    let encodingName: String

    var totalCharacters: Int {
        chapters.reduce(0) { $0 + $1.body.count }
    }
}

// MARK: - Parsing

enum TextBookParser {
    /// Roughly how many characters a synthetic chapter holds when the file has no headings.
    private static let chunkSize = 4000

    static func parse(url: URL) throws -> TextBook {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return parse(data: data)
    }

    static func parse(data: Data) -> TextBook {
        let (text, encodingName) = decode(data)
        let normalized = normalize(text)
        let chapters = split(text: normalized)
        return TextBook(chapters: chapters, encodingName: encodingName)
    }

    // MARK: Encoding

    static func decode(_ data: Data) -> (String, String) {
        // BOM sniffing first.
        if data.starts(with: [0xEF, 0xBB, 0xBF]), let text = String(data: data.dropFirst(3), encoding: .utf8) {
            return (text, "UTF-8")
        }
        if data.starts(with: [0xFF, 0xFE]), let text = String(data: data, encoding: .utf16LittleEndian) {
            return (text, "UTF-16LE")
        }
        if data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16BigEndian) {
            return (text, "UTF-16BE")
        }
        if let text = String(data: data, encoding: .utf8) {
            return (text, "UTF-8")
        }
        // Chinese books are usually GB18030 when they are not UTF-8.
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let text = String(data: data, encoding: String.Encoding(rawValue: gb)) {
            return (text, "GB18030")
        }
        let big5 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            )
        )
        for encoding in [big5, String.Encoding.utf16, .isoLatin1] {
            if let text = String(data: data, encoding: encoding) {
                return (text, "\(encoding)")
            }
        }
        return (String(decoding: data, as: UTF8.self), "UTF-8(容错)")
    }

    // MARK: Normalization

    private static func normalize(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "\r\n", with: "\n")
        result = result.replacingOccurrences(of: "\r", with: "\n")
        result = result.replacingOccurrences(of: "\t", with: "    ")
        result = result.replacingOccurrences(of: "\u{3000}", with: "  ")
        // Collapse runs of 3+ blank lines.
        while result.contains("\n\n\n\n") {
            result = result.replacingOccurrences(of: "\n\n\n\n", with: "\n\n\n")
        }
        return result
    }

    // MARK: Chapters

    private static let headingRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[ \t\u{3000}]{0,6}(第[0-9零〇一二三四五六七八九十百千两]{1,10}[章节回卷篇折幕集部][^\n]{0,40}|序章[^\n]{0,30}|楔子[^\n]{0,30}|尾声[^\n]{0,30}|后记[^\n]{0,30}|番外[^\n]{0,30}|(?:Chapter|CHAPTER|chapter)[ \t]+[0-9IVXLCivxlc]+[^\n]{0,40})[ \t\u{3000}]*$"#,
        options: [.anchorsMatchLines]
    )

    private static func split(text: String) -> [TextChapter] {
        var chapters: [TextChapter] = []
        var currentTitle = "开始"
        var currentLines: [String] = []

        func flush() {
            let body = currentLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                chapters.append(TextChapter(index: chapters.count, title: currentTitle, body: body))
            }
            currentLines.removeAll(keepingCapacity: true)
        }

        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        var lastEnd = 0
        var headings: [(location: Int, title: String)] = []

        if let regex = headingRegex {
            regex.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
                guard let match else { return }
                headings.append((match.range.location, ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)))
            }
        }

        if headings.count < 2 {
            // No usable structure — chunk evenly instead.
            return chunk(text: text)
        }

        for heading in headings {
            let segment = ns.substring(with: NSRange(location: lastEnd, length: heading.location - lastEnd))
            currentLines = [segment]
            flush()
            currentTitle = heading.title
            lastEnd = heading.location
        }
        let tail = ns.substring(from: lastEnd)
        currentLines = [tail]
        flush()

        // Merge a leading empty "开始" chapter into the first real one.
        if chapters.count > 1, let first = chapters.first, first.body.count < 20 {
            chapters.removeFirst()
            chapters = chapters.enumerated().map { TextChapter(index: $0.offset, title: $0.element.title, body: $0.element.body) }
        }
        return chapters
    }

    private static func chunk(text: String) -> [TextChapter] {
        let characters = Array(text)
        guard !characters.isEmpty else {
            return [TextChapter(index: 0, title: "正文", body: "")]
        }
        var chapters: [TextChapter] = []
        var start = 0
        var number = 1
        while start < characters.count {
            let end = min(start + chunkSize, characters.count)
            // Try to cut at a paragraph boundary near the end of the chunk.
            var cut = end
            if end < characters.count {
                var probe = end
                let floor = max(start + chunkSize / 2, start)
                while probe > floor {
                    if characters[probe - 1] == "\n" {
                        cut = probe
                        break
                    }
                    probe -= 1
                }
            }
            let body = String(characters[start ..< cut]).trimmingCharacters(in: .whitespacesAndNewlines)
            chapters.append(TextChapter(index: chapters.count, title: "第\(number)节", body: body))
            number += 1
            start = cut
        }
        return chapters
    }
}

// MARK: - Markdown / HTML helpers

enum MarkdownStripper {
    /// Removes the most common inline markup so imported Markdown stays readable.
    static func plain(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            (#"!\[[^\]]*\]\([^)]*\)"#, ""),
            (#"\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"^\s{0,3}#{1,6}\s*"#, ""),
            (#"(\*\*|__)(.*?)\1"#, "$2"),
            (#"(\*|_)(.*?)\1"#, "$2"),
            ("`{1,3}", ""),
            (#"^\s{0,3}>\s?"#, ""),
            (#"^\s{0,3}[-*+]\s+"#, "· "),
        ]
        for (pattern, template) in replacements {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { continue }
            let range = NSRange(location: 0, length: (result as NSString).length)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }
        return result
    }
}
